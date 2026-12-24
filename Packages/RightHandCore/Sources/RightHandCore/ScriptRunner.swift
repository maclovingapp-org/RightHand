import Foundation

/// Exactly what a custom action will run: the program, its arguments and the folder it runs in.
public struct RunCommand: Sendable, Equatable {
    public var executable: String
    public var arguments: [String]
    public var workingDirectory: String
    public var timeout: TimeInterval

    public init(executable: String, arguments: [String], workingDirectory: String, timeout: TimeInterval) {
        self.executable = executable
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.timeout = timeout
    }

    /// The command as a person would type it in Terminal, for the confirmation shown before the first run.
    public var displayText: String {
        ([executable] + arguments).map(PathFormatter.shellQuoted).joined(separator: " ")
    }

    /// Builds the command for a custom action and a selection.
    /// - A script runs as `<shell> -l -c <script> RightHand <paths…>`, so the paths are "$1", "$2"… and "$@".
    /// - A Shortcut runs as `shortcuts run <name> --input-path <path>…`.
    public static func make(for action: CustomAction, context: SelectionContext, shell: String) -> RunCommand {
        let paths = context.kind == .background ? [context.folder] : context.items.map(\.path)
        switch action.runner {
        case let .script(body):
            return RunCommand(executable: shell, arguments: ["-l", "-c", body, RightHandIdentity.name] + paths,
                              workingDirectory: context.workingFolder, timeout: TimeInterval(action.timeout))
        case let .shortcut(name):
            return RunCommand(executable: "/usr/bin/shortcuts",
                              arguments: ["run", name] + paths.flatMap { ["--input-path", $0] },
                              workingDirectory: context.workingFolder, timeout: TimeInterval(action.timeout))
        }
    }
}

/// The result of a run, with its output kept for showing on failure.
public struct RunResult: Sendable, Equatable {
    public var status: Int32
    public var output: String
    public var errorOutput: String
    public var timedOut: Bool
    public var cancelled: Bool

    public var succeeded: Bool { status == 0 && !timedOut && !cancelled }

    /// Output and errors together, trimmed to a readable length (the end is kept, where errors usually are).
    public var combinedOutput: String {
        let joined = [output, errorOutput].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        let limit = 8000
        return joined.count > limit ? "…" + joined.suffix(limit) : joined
    }
}

/// Runs a command with a timeout, capturing its output. On timeout or cancellation it is asked to stop
/// (SIGTERM), then stopped (SIGKILL) two seconds later.
public enum ScriptRunner {
    public static func run(_ command: RunCommand, environment: [String: String]) async -> RunResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        process.currentDirectoryURL = URL(fileURLWithPath: command.workingDirectory)
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let output = OutputCollector()
        let errors = OutputCollector()
        // Read both pipes to the end on their own threads, so nothing is lost and a chatty process never blocks.
        let readers = DispatchGroup()
        for (handle, collector) in [(outPipe.fileHandleForReading, output), (errPipe.fileHandleForReading, errors)] {
            readers.enter()
            DispatchQueue.global(qos: .utility).async {
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    collector.append(chunk)
                }
                readers.leave()
            }
        }

        let state = RunState()
        let status: Int32 = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
                do {
                    try process.run()
                } catch {
                    errors.append(Data("Couldn’t start \(command.executable): \(error.localizedDescription)".utf8))
                    process.terminationHandler = nil
                    continuation.resume(returning: 127)
                    return
                }
                let pid = process.processIdentifier
                // Stopped before it had started: there was nothing to stop then.
                if state.cancelled { stop(pid: pid, process: process) }
                DispatchQueue.global().asyncAfter(deadline: .now() + command.timeout) {
                    guard process.isRunning else { return }
                    state.markTimedOut()
                    stop(pid: pid, process: process)
                }
            }
        } onCancel: {
            state.markCancelled()
            if process.isRunning { stop(pid: process.processIdentifier, process: process) }
        }
        // Our ends of the pipes close here; a background child that kept them open can delay EOF, so wait briefly.
        try? outPipe.fileHandleForWriting.close()
        try? errPipe.fileHandleForWriting.close()
        _ = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global().async { done.resume(returning: readers.wait(timeout: .now() + 2) == .success) }
        }
        return RunResult(status: status, output: output.text, errorOutput: errors.text,
                         timedOut: state.timedOut, cancelled: state.cancelled)
    }

    /// Stops the script and everything it started. `Process` makes the shell the leader of its own process group,
    /// so the group is exactly that; stopping only the shell would leave a long command running on its own.
    private static func stop(pid: pid_t, process: Process) {
        guard pid > 1 else { return }
        if kill(-pid, SIGTERM) != 0 { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if kill(-pid, SIGKILL) != 0, process.isRunning { kill(pid, SIGKILL) }
        }
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit = 1 << 20

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.withLock {
            data.append(chunk)
            if data.count > limit { data = data.suffix(limit) }
        }
    }

    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
}

private final class RunState: @unchecked Sendable {
    private let lock = NSLock()
    private var _timedOut = false
    private var _cancelled = false
    func markTimedOut() { lock.withLock { _timedOut = true } }
    func markCancelled() { lock.withLock { _cancelled = true } }
    var timedOut: Bool { lock.withLock { _timedOut } }
    var cancelled: Bool { lock.withLock { _cancelled } }
}

/// The person's own shell and its environment, read once from a login shell (which loads their profile,
/// so PATH includes Homebrew and the like) and cached.
public enum ShellEnvironment {
    /// The login shell from the user database, falling back to $SHELL and then zsh.
    public static var loginShell: String {
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
            let value = String(cString: shell)
            if !value.isEmpty, FileManager.default.isExecutableFile(atPath: value) { return value }
        }
        if let shell = ProcessInfo.processInfo.environment["SHELL"], FileManager.default.isExecutableFile(atPath: shell) {
            return shell
        }
        return "/bin/zsh"
    }

    static let marker = "__RIGHTHAND_ENV__"

    /// Reads the environment of an interactive login shell, so settings from .zprofile and .zshrc both apply.
    /// Falls back to this process's environment if the shell is slow or fails.
    public static func capture(shell: String = loginShell, timeout: TimeInterval = 5) async -> [String: String] {
        let command = RunCommand(executable: shell, arguments: ["-l", "-i", "-c", "printf '\\n\(marker)\\n'; /usr/bin/env -0"],
                                 workingDirectory: NSHomeDirectory(), timeout: timeout)
        var base = ProcessInfo.processInfo.environment
        base["TERM"] = base["TERM"] ?? "dumb"
        let result = await ScriptRunner.run(command, environment: base)
        guard result.succeeded, let parsed = parse(result.output) else { return ProcessInfo.processInfo.environment }
        return parsed
    }

    /// Parses `env -0` output that follows the marker line.
    public static func parse(_ output: String) -> [String: String]? {
        guard let range = output.range(of: marker + "\n") else { return nil }
        var environment: [String: String] = [:]
        for entry in output[range.upperBound...].split(separator: "\0") {
            guard let equals = entry.firstIndex(of: "=") else { continue }
            let key = String(entry[..<equals])
            guard !key.isEmpty, !key.contains("\n") else { continue }
            environment[key] = String(entry[entry.index(after: equals)...])
        }
        // Values from the shell's own session that shouldn't leak into scripts.
        for key in ["SHLVL", "_", "OLDPWD", "PWD"] { environment.removeValue(forKey: key) }
        return environment.isEmpty ? nil : environment
    }
}
