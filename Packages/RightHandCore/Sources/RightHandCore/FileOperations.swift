import Foundation

/// The file work behind RightHand's commands. Nothing here deletes anything, and nothing overwrites an existing
/// item: a name already in use gets " 2", " 3"… or the item is skipped, as the caller decides.
public struct FileOperations: Sendable {
    public init() {}

    public enum OperationError: LocalizedError, Equatable {
        case notAFolder(String)
        case intoItself(String)
        case missing(String)
        case failed(String, String)

        public var errorDescription: String? {
            switch self {
            case let .notAFolder(path): "“\(Self.name(path))” isn’t a folder."
            case let .intoItself(path): "“\(Self.name(path))” can’t go inside itself."
            case let .missing(path): "“\(Self.name(path))” is no longer there."
            case let .failed(path, reason): "“\(Self.name(path))”: \(reason)"
            }
        }

        static func name(_ path: String) -> String { (path as NSString).lastPathComponent }
    }

    // MARK: Names

    /// A name not yet used in `folder`: "untitled.txt", then "untitled 2.txt", "untitled 3.txt"…
    /// A name that already ends in a number continues from it ("Draft 2.txt" → "Draft 3.txt"), unless it looks like
    /// a year ("Budget 2026.xlsx" → "Budget 2026 2.xlsx", not "Budget 2027.xlsx").
    public static func uniqueName(_ name: String, in folder: String, exists: (String) -> Bool) -> String {
        let candidate = (folder as NSString).appendingPathComponent(name)
        if !exists(candidate) { return name }
        let ext = (name as NSString).pathExtension
        var base = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        var number = 2
        if let space = base.lastIndex(of: " "), let existing = Int(base[base.index(after: space)...]), existing >= 1, existing < 1_000 {
            base = String(base[..<space])
            number = existing + 1
        }
        while true {
            let next = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            if !exists((folder as NSString).appendingPathComponent(next)) { return next }
            number += 1
        }
    }

    public static func exists(_ path: String) -> Bool {
        // lstat, so a dangling symbolic link still counts as taken.
        var info = stat()
        return lstat(path, &info) == 0
    }

    // MARK: New File

    /// Creates a file from a template in `folder` and returns its path.
    public func createFile(from template: TemplateInfo, in folder: String) throws -> String {
        try requireFolder(folder)
        let name = Self.uniqueName(template.fileName, in: folder, exists: Self.exists)
        let destination = (folder as NSString).appendingPathComponent(name)
        switch template.source {
        case .empty:
            // O_EXCL: if a file with this name has appeared since the check, fail instead of emptying it.
            let descriptor = open(destination, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o666)
            guard descriptor >= 0 else { throw OperationError.failed(destination, "couldn’t be created here.") }
            close(descriptor)
        case let .file(path):
            guard Self.exists(path) else { throw OperationError.missing(path) }
            do { try FileManager.default.copyItem(atPath: path, toPath: destination) }
            catch { throw OperationError.failed(destination, error.localizedDescription) }
        }
        return destination
    }

    // MARK: Move and Copy

    public enum TransferMode: Sendable { case move, copy }

    /// How to treat an item whose name already exists at the destination.
    public enum ConflictChoice: Sendable { case keepBoth, skip }

    public struct TransferResult: Sendable, Equatable {
        public var done: [String] = []
        public var skipped: [String] = []
        public var failures: [OperationError] = []
        public init() {}
    }

    /// Items whose name is already taken in `destination` (and that aren't already there).
    public func conflicts(_ items: [String], in destination: String) -> [String] {
        items.filter { item in
            let target = (destination as NSString).appendingPathComponent((item as NSString).lastPathComponent)
            return !isSameFolder(parent(of: item), PathFormatterNormalized(destination)) && Self.exists(target)
        }
    }

    /// Moves or copies items into a folder, one by one. Reports progress after each item and stops early when
    /// cancelled. An item already in the destination folder is skipped for a move and duplicated for a copy.
    public func transfer(_ items: [String], to destination: String, mode: TransferMode, conflicts choice: ConflictChoice,
                         progress: (Int) -> Void = { _ in }, isCancelled: () -> Bool = { false }) -> TransferResult {
        var result = TransferResult()
        do { try requireFolder(destination) } catch let error as OperationError {
            result.failures.append(error)
            return result
        } catch { return result }
        let destination = PathFormatterNormalized(destination)
        for (index, item) in items.enumerated() {
            if isCancelled() { break }
            defer { progress(index + 1) }
            guard Self.exists(item) else { result.failures.append(.missing(item)); continue }
            if destination == item || destination.hasPrefix(item + "/") || isInside(destination, item) {
                result.failures.append(.intoItself(item))
                continue
            }
            let name = (item as NSString).lastPathComponent
            let sameFolder = isSameFolder(parent(of: item), destination)
            if sameFolder, mode == .move { result.skipped.append(item); continue }
            var target = (destination as NSString).appendingPathComponent(name)
            if Self.exists(target) {
                if choice == .skip, !sameFolder { result.skipped.append(item); continue }
                target = (destination as NSString).appendingPathComponent(Self.uniqueName(name, in: destination, exists: Self.exists))
            }
            do {
                switch mode {
                case .move: try FileManager.default.moveItem(atPath: item, toPath: target)
                case .copy: try FileManager.default.copyItem(atPath: item, toPath: target)
                }
                result.done.append(target)
            } catch {
                result.failures.append(.failed(item, error.localizedDescription))
            }
        }
        return result
    }

    // MARK: New Folder with Selection

    /// Makes a new folder in `parent` and moves the items into it. Returns the folder's path and the result.
    public func newFolder(with items: [String], in parent: String, name: String = "New Folder With Items") throws -> (String, TransferResult) {
        try requireFolder(parent)
        let folderName = Self.uniqueName(name, in: parent, exists: Self.exists)
        let folder = (parent as NSString).appendingPathComponent(folderName)
        do { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false) }
        catch { throw OperationError.failed(folder, error.localizedDescription) }
        let result = transfer(items, to: folder, mode: .move, conflicts: .keepBoth)
        return (folder, result)
    }

    // MARK: Symbolic links

    /// Makes "name link.ext" next to each item, pointing at it. Returns the links made.
    public func makeSymlinks(for items: [String]) -> ([String], [OperationError]) {
        var made: [String] = []
        var failures: [OperationError] = []
        for item in items {
            guard Self.exists(item) else { failures.append(.missing(item)); continue }
            let folder = parent(of: item)
            let name = (item as NSString).lastPathComponent
            let ext = (name as NSString).pathExtension
            let base = ext.isEmpty ? name : (name as NSString).deletingPathExtension
            let linkName = Self.uniqueName(ext.isEmpty ? "\(base) link" : "\(base) link.\(ext)", in: folder, exists: Self.exists)
            let link = (folder as NSString).appendingPathComponent(linkName)
            do {
                try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: item)
                made.append(link)
            } catch {
                failures.append(.failed(item, error.localizedDescription))
            }
        }
        return (made, failures)
    }

    // MARK: Helpers

    /// Whether two paths are the same folder on disk, however they are written (a link, /tmp and /private/tmp, or
    /// different capitals).
    func isSameFolder(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        var first = stat(), second = stat()
        return stat(a, &first) == 0 && stat(b, &second) == 0 && first.st_dev == second.st_dev && first.st_ino == second.st_ino
    }

    /// Whether `folder` is `item` or somewhere inside it, on disk. Copying a folder into itself would never end.
    func isInside(_ folder: String, _ item: String) -> Bool {
        var target = stat()
        guard lstat(item, &target) == 0, target.st_mode & S_IFMT == S_IFDIR, let real = realpath(folder, nil) else { return false }
        defer { free(real) }
        var path = String(cString: real)
        while true {
            var info = stat()
            if stat(path, &info) == 0, info.st_dev == target.st_dev, info.st_ino == target.st_ino { return true }
            if path == "/" || path.isEmpty { return false }
            path = (path as NSString).deletingLastPathComponent
        }
    }

    func parent(of path: String) -> String {
        PathFormatterNormalized((PathFormatterNormalized(path) as NSString).deletingLastPathComponent)
    }

    func requireFolder(_ path: String) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { throw OperationError.missing(path) }
        guard isDirectory.boolValue else { throw OperationError.notAFolder(path) }
    }

    /// The parent folder all the items share, or nil when they are in different folders.
    public static func commonParent(_ items: [String]) -> String? {
        let parents = Set(items.map { (PathFormatterNormalized($0) as NSString).deletingLastPathComponent })
        return parents.count == 1 ? parents.first : nil
    }
}

func PathFormatterNormalized(_ path: String) -> String { PathFormatter.normalized(path) }
