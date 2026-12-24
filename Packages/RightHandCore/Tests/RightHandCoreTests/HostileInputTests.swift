import Foundation
import Testing
@testable import RightHandCore

/// Odd names, odd files and long runs. Everything happens in temporary folders.
@Suite("Odd names, files and scripts", .serialized)
struct HostileInputTests {
    let ops = FileOperations()
    let env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    static let names = ["plain.txt", "two words.txt", "it's.txt", "\"quoted\".txt", "$HOME `id` $(id).txt", "-rf", "--input-path", "new\nline.txt",
                        "tab\there", "semi;colon & pipe|.txt", "back\\slash", "*?[a].txt", "é e\u{301} 日本 😀.txt", "=ls", "!!", "~", "#hash", " lead", "trail "]

    private func memory() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Int(info.phys_footprint) >> 20
    }

    @Test(arguments: ["/bin/zsh", "/bin/bash"])
    func scriptsGetEveryNameExactly(shell: String) async {
        let paths = Self.names.map { "/tmp/x/" + $0 }
        let action = CustomAction(name: "t", runner: .script("printf '%s\\0' \"$@\""))
        let context = SelectionContext.items(paths.map { PathItem(path: $0, isFolder: false) }, in: "/tmp")
        var command = RunCommand.make(for: action, context: context, shell: shell)
        command.workingDirectory = "/tmp"
        let result = await ScriptRunner.run(command, environment: env)
        #expect(result.output.split(separator: "\0").map(String.init).suffix(paths.count) == paths[...])
    }

    /// "Path for Terminal" and the command shown before the first run: pasted into a shell, both mean the same path.
    @Test(arguments: ["/bin/zsh", "/bin/bash"])
    func quotedPathsSurviveAShell(shell: String) async {
        for name in Self.names {
            let quoted = PathFormatter.shellQuoted("/x/" + name)
            let command = RunCommand(executable: shell, arguments: ["-c", "printf '%s' " + quoted], workingDirectory: "/tmp", timeout: 10)
            #expect(await ScriptRunner.run(command, environment: env).output == "/x/" + name)
        }
    }

    @Test func fileWorkKeepsOddNames() throws {
        let temp = TempFolder()
        let destination = temp.folder("dst")
        let sources = Self.names.map { temp.file("src/" + $0, $0) }
        let copied = ops.transfer(sources, to: destination, mode: .copy, conflicts: .keepBoth)
        #expect(copied.failures.isEmpty)
        let again = ops.transfer(sources, to: destination, mode: .move, conflicts: .keepBoth)
        #expect(again.failures.isEmpty)
        for (index, name) in Self.names.enumerated() {
            #expect(temp.read(copied.done[index]) == name)
            #expect(temp.read(again.done[index]) == name)
        }
        #expect(ops.makeSymlinks(for: copied.done).1.isEmpty)
    }

    /// /tmp is a link to /private/tmp, and most Macs ignore capitals: the same folder has many spellings.
    @Test func aFolderNeverGoesInsideItselfUnderAnotherName() throws {
        let temp = TempFolder()
        let folder = temp.folder("Outer")
        temp.folder("Outer/inner")
        temp.file("Outer/a.txt", "a")
        let link = temp.url.appendingPathComponent("link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: folder)
        for destination in [link, link + "/inner", temp.url.path + "/OUTER/inner"] where FileOperations.exists(destination) {
            let result = ops.transfer([folder], to: destination, mode: .copy, conflicts: .keepBoth)
            #expect(result.done.isEmpty)
            #expect(result.failures == [.intoItself(folder)])
        }
        // Moving something to the folder it is already in, by another name, changes nothing.
        let file = folder + "/a.txt"
        #expect(ops.conflicts([file], in: link).isEmpty)
        #expect(ops.transfer([file], to: link, mode: .move, conflicts: .keepBoth).skipped == [file])
        #expect(FileOperations.exists(file))
        // The link itself can still be moved into the folder it points to.
        #expect(ops.transfer([link], to: folder + "/inner", mode: .move, conflicts: .keepBoth).failures.isEmpty)
    }

    @Test func yearsAreNotCounters() {
        #expect(FileOperations.uniqueName("Budget 2026.xlsx", in: "/f") { $0 == "/f/Budget 2026.xlsx" } == "Budget 2026 2.xlsx")
    }

    @Test func manyFilesAtOnceNeverShareAName() async throws {
        let temp = TempFolder()
        let folder = temp.folder("work")
        let made = await withTaskGroup(of: String?.self) { group in
            for _ in 0..<200 { group.addTask { try? FileOperations().createFile(from: .plainText, in: folder) } }
            return await group.reduce(into: [String]()) { if let path = $1 { $0.append(path) } }
        }
        #expect(Set(made).count == made.count)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).count == made.count)
    }

    /// "Stops after N seconds" has to include what the script started, even if that ignores a polite request.
    @Test func aTimeoutStopsEverythingTheScriptStarted() async throws {
        let temp = TempFolder()
        let pidFile = temp.url.appendingPathComponent("pid").path
        let body = "trap '' TERM; sleep 300 & echo $! > \"$1\"; wait; wait"
        let command = RunCommand(executable: "/bin/bash", arguments: ["-c", body, "RightHand", pidFile], workingDirectory: "/tmp", timeout: 1)
        let result = await ScriptRunner.run(command, environment: env)
        #expect(result.timedOut)
        let written = try #require(temp.read(pidFile))
        let pid = try #require(pid_t(written.trimmingCharacters(in: .whitespacesAndNewlines)))
        for _ in 0..<50 where kill(pid, 0) == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(kill(pid, 0) != 0)
        if kill(pid, 0) == 0 { kill(pid, SIGKILL) }
    }

    @Test func aRunCancelledBeforeItStartsIsStopped() async {
        let started = Date()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await ScriptRunner.run(RunCommand(executable: "/bin/sleep", arguments: ["20"], workingDirectory: "/tmp", timeout: 30), environment: [:])
        }
        #expect(await task.value.cancelled)
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test func aBigFileIsNotReadIntoMemory() async throws {
        let temp = TempFolder()
        let file = temp.file("big.bin", "")
        #expect(truncate(file, 1 << 30) == 0) // 1 GB, sparse: takes no space.
        let before = memory()
        let peak = Peak()
        let sum = try await Checksum.sha256(of: file) { if $0 % (64 << 20) == 0 { peak.note(memory()) } }
        print("⏱ SHA-256 of 1 GB: \(peak.value - before) MB more memory at most")
        #expect(sum == "49bc20df15e412a64472421e13fe86ff1c5165e18b2afccf160d4dc19fe68a14")
        #expect(peak.value - before < 100)
    }

    @Test func aPipeHasNoChecksum() async {
        let temp = TempFolder()
        let pipe = temp.url.appendingPathComponent("pipe").path
        #expect(mkfifo(pipe, 0o600) == 0)
        await #expect(throws: Checksum.ChecksumError.self) { try await Checksum.sha256(of: pipe) }
    }

    /// The extension is sandboxed, where NSHomeDirectory() is its container and "~" was never used.
    @Test func homeIsTheRealHome() throws {
        let entry = try #require(getpwuid(getuid()))
        #expect(PathFormatter.home == String(cString: entry.pointee.pw_dir))
        #expect(!PathFormatter.home.contains("/Containers/"))
        #expect(PathFormatter.format([PathItem(path: PathFormatter.home + "/a", isFolder: false)], as: .tilde) == "~/a")
    }

    @Test func unreadableSettingsAreKept() throws {
        let temp = TempFolder()
        let file = URL(fileURLWithPath: temp.file("Settings.json", "precious"))
        chmod(file.path, 0)
        guard case let .damaged(_, aside) = SettingsStore(file: file).load() else { Issue.record("treated as a first run"); return }
        chmod(aside.path, 0o600)
        #expect(temp.read(aside.path) == "precious")
    }
}

private final class Peak: @unchecked Sendable {
    private let lock = NSLock()
    private var highest = 0
    func note(_ value: Int) { lock.withLock { highest = max(highest, value) } }
    var value: Int { lock.withLock { highest } }
}
