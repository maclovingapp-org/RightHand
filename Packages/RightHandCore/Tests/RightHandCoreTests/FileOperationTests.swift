import Foundation
import Testing
@testable import RightHandCore
import AppKit

@Suite("File operations never overwrite or delete")
struct FileOperationTests {
    let ops = FileOperations()

    @Test func uniqueNamesCountUp() {
        let taken: Set<String> = ["/f/untitled.txt", "/f/untitled 2.txt", "/f/Draft 2.md", "/f/Folder"]
        let exists = { (path: String) in taken.contains(path) }
        #expect(FileOperations.uniqueName("new.txt", in: "/f", exists: exists) == "new.txt")
        #expect(FileOperations.uniqueName("untitled.txt", in: "/f", exists: exists) == "untitled 3.txt")
        #expect(FileOperations.uniqueName("Draft 2.md", in: "/f", exists: exists) == "Draft 3.md")
        #expect(FileOperations.uniqueName("Folder", in: "/f", exists: exists) == "Folder 2")
    }

    @Test func newFileFromBuiltInAndFromTemplatesFolder() throws {
        let temp = TempFolder()
        let work = temp.folder("work")
        let first = try ops.createFile(from: .plainText, in: work)
        let second = try ops.createFile(from: .plainText, in: work)
        #expect((first as NSString).lastPathComponent == "untitled.txt")
        #expect((second as NSString).lastPathComponent == "untitled 2.txt")
        let templates = temp.folder("Templates")
        temp.file("Templates/Invoice.rtf", "{\\rtf1 invoice}")
        temp.file("Templates/.DS_Store", "x")
        let scanned = TemplateInfo.scan(folder: URL(fileURLWithPath: templates))
        #expect(scanned.map(\.title) == ["Invoice"])
        let made = try ops.createFile(from: scanned[0], in: work)
        #expect(temp.read(made) == "{\\rtf1 invoice}")
        #expect(throws: FileOperations.OperationError.self) { try ops.createFile(from: .markdown, in: first) }
    }

    @Test func moveWithConflictsKeepsBothOrSkips() throws {
        let temp = TempFolder()
        let a = temp.file("src/a.txt", "new a")
        let b = temp.file("src/b.txt", "new b")
        temp.file("dst/a.txt", "old a")
        let dst = temp.url.appendingPathComponent("dst").path
        #expect(ops.conflicts([a, b], in: dst) == [a])

        let skipped = ops.transfer([a, b], to: dst, mode: .move, conflicts: .skip)
        #expect(skipped.skipped == [a])
        #expect(skipped.done.map { ($0 as NSString).lastPathComponent } == ["b.txt"])
        #expect(temp.read(dst + "/a.txt") == "old a")
        #expect(temp.read(a) == "new a")

        let kept = ops.transfer([a], to: dst, mode: .move, conflicts: .keepBoth)
        #expect(kept.done.map { ($0 as NSString).lastPathComponent } == ["a 2.txt"])
        #expect(temp.read(dst + "/a.txt") == "old a")
        #expect(temp.read(dst + "/a 2.txt") == "new a")
        #expect(!FileManager.default.fileExists(atPath: a))
    }

    @Test func copyLeavesTheOriginalAndDuplicatesInPlace() {
        let temp = TempFolder()
        let a = temp.file("src/a.txt", "a")
        let src = temp.url.appendingPathComponent("src").path
        let result = ops.transfer([a], to: src, mode: .copy, conflicts: .skip)
        #expect(result.done.map { ($0 as NSString).lastPathComponent } == ["a 2.txt"])
        #expect(temp.read(a) == "a")
        // Moving into the folder it is already in does nothing.
        let move = ops.transfer([a], to: src, mode: .move, conflicts: .keepBoth)
        #expect(move.skipped == [a])
        #expect(temp.contents(src) == ["a 2.txt", "a.txt"])
    }

    @Test func aFolderCannotGoInsideItself() {
        let temp = TempFolder()
        let outer = temp.folder("outer")
        let inner = temp.folder("outer/inner")
        let result = ops.transfer([outer], to: inner, mode: .move, conflicts: .keepBoth)
        #expect(result.failures == [.intoItself(outer)])
        #expect(FileManager.default.fileExists(atPath: inner))
    }

    @Test func missingItemsAreReported() {
        let temp = TempFolder()
        let dst = temp.folder("dst")
        let result = ops.transfer([temp.path + "/ghost.txt"], to: dst, mode: .copy, conflicts: .skip)
        #expect(result.failures == [.missing(temp.path + "/ghost.txt")])
    }

    @Test func progressAndCancellation() {
        let temp = TempFolder()
        let items = (1...5).map { temp.file("src/\($0).txt", "\($0)") }
        let dst = temp.folder("dst")
        var seen: [Int] = []
        let result = ops.transfer(items, to: dst, mode: .copy, conflicts: .skip,
                                  progress: { seen.append($0) }, isCancelled: { seen.count >= 2 })
        #expect(seen == [1, 2])
        #expect(result.done.count == 2)
    }

    @Test func newFolderWithSelection() throws {
        let temp = TempFolder()
        let a = temp.file("a.txt", "a")
        let b = temp.file("b.txt", "b")
        let (folder, result) = try ops.newFolder(with: [a, b], in: temp.path)
        #expect((folder as NSString).lastPathComponent == "New Folder With Items")
        #expect(result.done.count == 2)
        #expect(temp.contents(folder) == ["a.txt", "b.txt"])
        let (second, _) = try ops.newFolder(with: [], in: temp.path)
        #expect((second as NSString).lastPathComponent == "New Folder With Items 2")
        #expect(FileOperations.commonParent([folder + "/a.txt", folder + "/b.txt"]) == folder)
        #expect(FileOperations.commonParent(["/x/a", "/y/b"]) == nil)
    }

    @Test func symbolicLinksPointAtTheOriginal() throws {
        let temp = TempFolder()
        let report = temp.file("report.pdf", "%PDF")
        let folder = temp.folder("Folder")
        let (made, failures) = ops.makeSymlinks(for: [report, folder, report])
        #expect(failures.isEmpty)
        #expect(made.map { ($0 as NSString).lastPathComponent } == ["report link.pdf", "Folder link", "report link 2.pdf"])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: made[0]) == report)
        #expect(temp.read(made[0]) == "%PDF")
    }
}

@Suite("Checksums")
struct ChecksumTests {
    @Test func knownVectors() async throws {
        let temp = TempFolder()
        let abc = temp.file("abc.txt", "abc")
        let empty = temp.file("empty", "")
        #expect(try await Checksum.sha256(of: abc) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(try await Checksum.sha256(of: empty) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    @Test func chunkedMatchesOneShotAndReportsProgress() async throws {
        let temp = TempFolder()
        let bytes = Data((0..<300_000).map { UInt8($0 % 251) })
        let path = temp.url.appendingPathComponent("big.bin").path
        FileManager.default.createFile(atPath: path, contents: bytes)
        let progress = ProgressBox()
        let streamed = try await Checksum.sha256(of: path, chunkSize: 65_536) { progress.set($0) }
        #expect(streamed == SHA256Hex.of(bytes))
        #expect(progress.value == 300_000)
    }

    @Test func foldersAndMissingFilesFail() async {
        let temp = TempFolder()
        await #expect(throws: Checksum.ChecksumError.self) { try await Checksum.sha256(of: temp.path) }
        await #expect(throws: Checksum.ChecksumError.self) { try await Checksum.sha256(of: temp.path + "/none") }
    }

    @Test func clipboardFormat() {
        #expect(Checksum.clipboardText([("/a/x.txt", "aa")]) == "aa")
        #expect(Checksum.clipboardText([("/a/x.txt", "aa"), ("/b/y.txt", "bb")]) == "aa  x.txt\nbb  y.txt")
    }
}

final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Int64 = 0
    func set(_ value: Int64) { lock.withLock { _value = value } }
    var value: Int64 { lock.withLock { _value } }
}

@Suite("Custom actions run")
struct ScriptRunnerTests {
    let env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()]

    @Test func scriptsGetTheSelectedPathsAsArguments() async {
        let temp = TempFolder()
        let a = temp.file("one two.txt")
        let b = temp.file("it's.png")
        let action = CustomAction(name: "List", runner: .script(#"for f in "$@"; do printf '[%s]\n' "$f"; done; pwd"#))
        let command = RunCommand.make(for: action, context: .items([PathItem(path: a, isFolder: false), PathItem(path: b, isFolder: false)], in: temp.path), shell: "/bin/zsh")
        #expect(command.arguments.prefix(3) == ["-l", "-c", #"for f in "$@"; do printf '[%s]\n' "$f"; done; pwd"#])
        let result = await ScriptRunner.run(command, environment: env)
        #expect(result.succeeded)
        #expect(result.output == "[\(a)]\n[\(b)]\n\(temp.path)\n")
    }

    @Test func failuresKeepTheirOutput() async {
        let action = CustomAction(name: "Fail", runner: .script("echo working; echo 'no such tool' >&2; exit 3"))
        let result = await ScriptRunner.run(RunCommand.make(for: action, context: .background("/tmp"), shell: "/bin/zsh"), environment: env)
        #expect(!result.succeeded)
        #expect(result.status == 3)
        #expect(result.combinedOutput == "working\nno such tool")
    }

    @Test func timeoutStopsTheRun() async {
        let action = CustomAction(name: "Slow", runner: .script("sleep 30"), timeout: 1)
        let started = Date()
        let result = await ScriptRunner.run(RunCommand.make(for: action, context: .background("/tmp"), shell: "/bin/zsh"), environment: env)
        #expect(result.timedOut)
        #expect(!result.succeeded)
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test func cancellationStopsTheRun() async {
        let action = CustomAction(name: "Slow", runner: .script("sleep 30"), timeout: 60)
        let task = Task { await ScriptRunner.run(RunCommand.make(for: action, context: .background("/tmp"), shell: "/bin/zsh"), environment: env) }
        try? await Task.sleep(for: .milliseconds(300))
        task.cancel()
        let result = await task.value
        #expect(result.cancelled)
    }

    @Test func shortcutCommandAndPreview() {
        let action = CustomAction(name: "Resize", runner: .shortcut(name: "Resize Images"))
        let command = RunCommand.make(for: action, context: .items([PathItem(path: "/p/a b.jpg", isFolder: false)], in: "/p"), shell: "/bin/zsh")
        #expect(command.executable == "/usr/bin/shortcuts")
        #expect(command.arguments == ["run", "Resize Images", "--input-path", "/p/a b.jpg"])
        #expect(command.displayText == "/usr/bin/shortcuts run 'Resize Images' --input-path '/p/a b.jpg'")
    }

    @Test func backgroundRunsGetTheFolder() {
        let action = CustomAction(name: "Here", runner: .script("ls"), conditions: ActionConditions(contexts: .background))
        let command = RunCommand.make(for: action, context: .background("/Users/sam/Desktop"), shell: "/bin/bash")
        #expect(command.arguments.last == "/Users/sam/Desktop")
        #expect(command.workingDirectory == "/Users/sam/Desktop")
    }

    @Test func fingerprintChangesWithTheScript() {
        var action = CustomAction(name: "A", runner: .script("echo 1"))
        let before = action.fingerprint
        action.name = "Renamed"
        #expect(action.fingerprint == before)
        action.runner = .script("echo 2")
        #expect(action.fingerprint != before)
    }

    @Test func shellEnvironmentParsing() {
        let output = "Welcome!\n__RIGHTHAND_ENV__\nPATH=/opt/homebrew/bin:/usr/bin\0HOME=/Users/sam\0SHLVL=2\0MULTI=a=b\0"
        let parsed = ShellEnvironment.parse(output)
        #expect(parsed?["PATH"] == "/opt/homebrew/bin:/usr/bin")
        #expect(parsed?["MULTI"] == "a=b")
        #expect(parsed?["SHLVL"] == nil)
        #expect(ShellEnvironment.parse("no marker") == nil)
    }

    @Test func realLoginShellEnvironmentHasAPath() async {
        let environment = await ShellEnvironment.capture()
        #expect(environment["PATH"]?.contains("/usr/bin") == true)
    }
}

@Suite("Icons")
struct IconTests {
    @Test func everyIconIsAnSFSymbolOnThisSystem() {
        for name in GlyphName.allCases {
            #expect(NSImage(systemSymbolName: name.symbolName, accessibilityDescription: nil) != nil, "\(name) → \(name.symbolName) is missing")
            #expect(!name.accessibilityName.isEmpty)
        }
    }

    @Test func everyCommandAndActionChoiceHasItsOwnIcon() {
        #expect(Set(Command.allCases.map(\.glyph.symbolName)).count == Command.allCases.count)
        #expect(Set(GlyphName.actionChoices.map(\.symbolName)).count == GlyphName.actionChoices.count)
    }
}
