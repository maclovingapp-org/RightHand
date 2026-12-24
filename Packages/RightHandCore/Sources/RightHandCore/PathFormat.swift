import Foundation

/// The forms Copy Path can copy.
public enum PathFormat: String, CaseIterable, Codable, Sendable, Hashable {
    case posix, tilde, fileURL, shellEscaped, name

    public var title: String {
        switch self {
        case .posix: "Path"
        case .tilde: "Path with ~"
        case .fileURL: "File URL"
        case .shellEscaped: "Path for Terminal"
        case .name: "Name"
        }
    }

    /// An example of the result, for the editor.
    public var example: String {
        switch self {
        case .posix: "/Users/you/Documents/Plan v2.txt"
        case .tilde: "~/Documents/Plan v2.txt"
        case .fileURL: "file:///Users/you/Documents/Plan%20v2.txt"
        case .shellEscaped: "'/Users/you/Documents/Plan v2.txt'"
        case .name: "Plan v2.txt"
        }
    }
}

/// One item to format: its path and whether it is a folder (file URLs of folders end in a slash).
public struct PathItem: Sendable, Hashable {
    public let path: String
    public let isFolder: Bool

    public init(path: String, isFolder: Bool) {
        self.path = path
        self.isFolder = isFolder
    }
}

public enum PathFormatter {
    /// The person's home folder. `NSHomeDirectory()` is the sandbox container inside the Finder extension.
    public static let home: String = {
        guard let entry = getpwuid(getuid()), let folder = entry.pointee.pw_dir else { return NSHomeDirectory() }
        return String(cString: folder)
    }()

    /// Formats the items. Several paths for Terminal are joined with spaces, ready to paste into a command;
    /// every other form puts one item per line.
    public static func format(_ items: [PathItem], as format: PathFormat, home: String = PathFormatter.home) -> String {
        let parts = items.map { string(for: $0, as: format, home: home) }
        return parts.joined(separator: format == .shellEscaped ? " " : "\n")
    }

    public static func string(for item: PathItem, as format: PathFormat, home: String = PathFormatter.home) -> String {
        let path = normalized(item.path)
        switch format {
        case .posix:
            return path
        case .tilde:
            return abbreviatingHome(path, home: home)
        case .fileURL:
            return URL(fileURLWithPath: path, isDirectory: item.isFolder).absoluteString
        case .shellEscaped:
            return shellQuoted(path)
        case .name:
            return path == "/" ? "/" : (path as NSString).lastPathComponent
        }
    }

    /// Removes a trailing slash (except for the root).
    static func normalized(_ path: String) -> String {
        guard path.count > 1, path.hasSuffix("/") else { return path }
        return String(path.dropLast())
    }

    public static func abbreviatingHome(_ path: String, home: String) -> String {
        let home = normalized(home)
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    /// Quotes a path for zsh and bash: left alone when it only has safe characters, otherwise wrapped in single
    /// quotes with any single quote written as '\''.
    public static func shellQuoted(_ value: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789@%+=:,./-_")
        if !value.isEmpty, value.unicodeScalars.allSatisfy({ safe.contains($0) }) { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
