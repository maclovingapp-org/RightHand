import AppKit
import RightHandCore

/// Performs what the Finder menu asked for. File work runs off the main actor; anything that needs the person
/// (a folder to choose, names already in use, a script's first run, a failure) uses the system's own panels and
/// alerts. Nothing here deletes or silently replaces a file.
@MainActor
final class Performer {
    private unowned let model: AppModel
    private let operations = FileOperations()
    private var environment: [String: String]?
    /// Opens the editor (set by the app delegate).
    var showEditor: () -> Void = {}

    init(model: AppModel) { self.model = model }

    // MARK: Requests

    /// Handles `righthand://perform?id=…` and `righthand://settings`.
    func handle(_ url: URL) {
        if url.host == "settings" { showEditor(); return }
        #if DEBUG
        if url.host == "debug" { DebugAutomation.shared.handle(url: url); return }
        #endif
        guard let id = RightHandIdentity.requestID(from: url) else { return }
        take(id)
    }

    /// Performs any requests that arrived while RightHand wasn't running (recent ones only).
    func drainQueue() {
        for id in queue.pending() { take(id) }
    }

    private var queue: RequestQueue { RequestQueue(folder: model.locations.requestsFolder) }

    /// What happened to the last request (for Debug checks and diagnostics).
    private(set) var lastOutcome = ""

    private func take(_ id: UUID) {
        let result = queue.take(id)
        lastOutcome = String(describing: result)
        switch result {
        case let .success(request):
            Task { await perform(request) }
        case .failure(.missing):
            break // Already handled (the queue is drained on launch and the link may arrive too).
        case .failure(.expired):
            appLog.info("Dropped an old request")
        case let .failure(error):
            appLog.error("Couldn't read a request: \(String(describing: error), privacy: .public)")
            Feedback.shared.note("RightHand couldn’t read that command. Try again.", tone: .problem)
        }
    }

    // MARK: Performing

    func perform(_ request: ActionRequest) async {
        lastOutcome = "performing \(request.payload)"
        defer { lastOutcome += " → done" }
        let context = request.context
        switch request.payload {
        case let .newFile(templateID):
            await newFile(templateID, context)
        case .openTemplatesFolder:
            try? FileManager.default.createDirectory(at: model.templatesFolder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(model.templatesFolder)
        case let .copyPath(format):
            let items = context.kind == .background ? [PathItem(path: context.folder, isFolder: true)] : context.items
            copyToClipboard(PathFormatter.format(items, as: format))
            Feedback.shared.note(items.count == 1 ? "Path copied" : "\(items.count) paths copied")
        case let .openIn(appID, appPath):
            openIn(appID: appID, appPath: appPath, folder: context.workingFolder)
        case let .moveTo(path):
            await transfer(context, to: path, mode: .move)
        case let .copyTo(path):
            await transfer(context, to: path, mode: .copy)
        case .moveToChoose:
            if let path = chooseFolder(prompt: "Move Here", context: context) { await transfer(context, to: path, mode: .move) }
        case .copyToChoose:
            if let path = chooseFolder(prompt: "Copy Here", context: context) { await transfer(context, to: path, mode: .copy) }
        case .cut:
            let paths = context.items.map(\.path)
            model.record { $0.cutItems = paths }
            Feedback.shared.note(paths.count == 1 ? "Cut 1 item. Right-click a folder and choose Paste Here."
                                                  : "Cut \(paths.count) items. Right-click a folder and choose Paste Here.", glyph: .scissors)
        case .paste:
            await paste(into: context.kind == .background ? context.folder : context.workingFolder)
        case .newFolderWithSelection:
            await newFolder(context)
        case .makeSymlink:
            let paths = context.items.map(\.path)
            let ops = operations
            let (made, failures) = await Task.detached { ops.makeSymlinks(for: paths) }.value
            if !made.isEmpty {
                FinderBridge.reveal(made, rename: false)
                Feedback.shared.note(made.count == 1 ? "Made a symbolic link" : "Made \(made.count) symbolic links", glyph: .link)
            }
            report(failures.map(\.localizedDescription), title: "Some links couldn’t be made")
        case .copySHA256:
            await checksums(context.items.filter { !$0.isFolder }.map(\.path))
        case .toggleHiddenFiles:
            FinderBridge.toggleHiddenFiles()
        case .openSettings:
            showEditor()
        case let .custom(id):
            await runCustom(id, context)
        }
    }

    // MARK: New File, New Folder

    private func newFile(_ templateID: String, _ context: SelectionContext) async {
        guard let template = model.allTemplates.first(where: { $0.id == templateID }) else {
            Feedback.shared.note("That template is no longer in the Templates folder.", tone: .problem)
            return
        }
        let folder = context.kind == .background ? context.folder : context.workingFolder
        let ops = operations
        do {
            let path = try await Task.detached { try ops.createFile(from: template, in: folder) }.value
            FinderBridge.reveal([path], rename: model.settings.renamesNewFiles)
        } catch {
            report([error.localizedDescription], title: "The file couldn’t be created")
        }
    }

    private func newFolder(_ context: SelectionContext) async {
        let paths = context.items.map(\.path)
        let parent = FileOperations.commonParent(paths) ?? context.folder
        let ops = operations
        do {
            let (folder, result) = try await Task.detached { try ops.newFolder(with: paths, in: parent) }.value
            FinderBridge.reveal([folder], rename: model.settings.renamesNewFiles)
            report(result.failures.map(\.localizedDescription), title: "Some items stayed where they were")
        } catch {
            report([error.localizedDescription], title: "The folder couldn’t be made")
        }
    }

    // MARK: Move, Copy, Paste

    private func chooseFolder(prompt: String, context: SelectionContext) -> String? {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = prompt == "Move Here" ? "Choose where to move the selection." : "Choose where to copy the selection."
        panel.directoryURL = URL(fileURLWithPath: context.folder)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }

    private func transfer(_ context: SelectionContext, to destination: String, mode: FileOperations.TransferMode) async {
        let items = context.items.map(\.path)
        guard !items.isEmpty else { return }
        let outcome = await moveOrCopy(items, to: destination, mode: mode)
        guard let outcome else { return }
        model.record { $0.noteRecent(FolderTarget(path: destination)) }
        summarize(outcome, verb: mode == .move ? "Moved" : "Copied", destination: destination)
    }

    private func paste(into folder: String) async {
        let items = model.settings.cutItems.filter { FileManager.default.fileExists(atPath: $0) }
        let missing = model.settings.cutItems.count - items.count
        guard !items.isEmpty else {
            model.record { $0.cutItems = [] }
            Feedback.shared.note("The cut items are no longer there.", tone: .problem)
            return
        }
        guard let outcome = await moveOrCopy(items, to: folder, mode: .move) else { return }
        model.record { $0.cutItems = [] }
        summarize(outcome, verb: "Moved", destination: folder)
        if missing > 0 { Feedback.shared.note("Moved what was left. \(missing) cut item\(missing == 1 ? " was" : "s were") gone.", tone: .problem) }
    }

    /// Asks about names already in use, then moves or copies with progress. Returns nil if cancelled.
    private func moveOrCopy(_ items: [String], to destination: String, mode: FileOperations.TransferMode) async -> FileOperations.TransferResult? {
        let ops = operations
        let conflicts = await Task.detached { ops.conflicts(items, in: destination) }.value
        var choice = FileOperations.ConflictChoice.keepBoth
        if !conflicts.isEmpty {
            NSApp.activate()
            let alert = NSAlert()
            let folderName = FileManager.default.displayName(atPath: destination)
            alert.messageText = conflicts.count == 1
                ? "“\((conflicts[0] as NSString).lastPathComponent)” is already in \(folderName)."
                : "\(conflicts.count) items with these names are already in \(folderName)."
            alert.informativeText = "RightHand never replaces files. Keep both to add a number to the new names, or skip these items."
            alert.addButton(withTitle: "Keep Both")
            alert.addButton(withTitle: conflicts.count == items.count ? "Cancel" : "Skip These")
            alert.addButton(withTitle: "Cancel")
            switch Prompt.run(alert) {
            case .alertFirstButtonReturn: choice = .keepBoth
            case .alertSecondButtonReturn where conflicts.count != items.count: choice = .skip
            default: return nil
            }
        }
        let cancelled = CancelFlag()
        let total = items.count
        let verb = mode == .move ? "Moving" : "Copying"
        let showProgress = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            Feedback.shared.progress("\(verb) \(total) item\(total == 1 ? "" : "s")…", fraction: 0) { cancelled.set() }
        }
        let progress = ProgressRelay { done in
            Task { @MainActor in
                if Feedback.shared.isShowingProgress { Feedback.shared.progress("\(verb) \(done) of \(total)…", fraction: Double(done) / Double(total)) { cancelled.set() } }
            }
        }
        let result = await Task.detached {
            ops.transfer(items, to: destination, mode: mode, conflicts: choice,
                         progress: { progress.send($0) }, isCancelled: { cancelled.isSet })
        }.value
        showProgress.cancel()
        Feedback.shared.clearProgress()
        return result
    }

    private func summarize(_ result: FileOperations.TransferResult, verb: String, destination: String) {
        let name = FileManager.default.displayName(atPath: destination)
        if !result.done.isEmpty {
            let count = result.done.count
            Feedback.shared.note("\(verb) \(count) item\(count == 1 ? "" : "s") to \(name)", glyph: verb == "Moved" ? .moveTo : .copyTo)
        } else if !result.skipped.isEmpty, result.failures.isEmpty {
            Feedback.shared.note("Nothing to do: the items are already there.")
        }
        report(result.failures.map(\.localizedDescription), title: "Some items couldn’t be \(verb.lowercased())")
    }

    // MARK: Open In

    private func openIn(appID: String, appPath: String, folder: String) {
        let folderURL = URL(fileURLWithPath: folder, isDirectory: true)
        let choice = model.settings.apps.first { $0.id == appID }
        if choice?.openMethod == .warpURL {
            var components = URLComponents()
            components.scheme = "warp"
            components.host = "action"
            components.path = "/new_window"
            components.queryItems = [URLQueryItem(name: "path", value: folder)]
            if let url = components.url { NSWorkspace.shared.open(url) }
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([folderURL], withApplicationAt: URL(fileURLWithPath: appPath), configuration: configuration) { _, error in
            if let error {
                Task { @MainActor in
                    self.report([error.localizedDescription], title: "\(choice?.name ?? "The app") couldn’t open the folder")
                }
            }
        }
    }

    // MARK: Checksums

    private func checksums(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        let sizes = paths.map { ((try? FileManager.default.attributesOfItem(atPath: $0)[.size]) as? NSNumber)?.int64Value ?? 0 }
        let total = max(sizes.reduce(0, +), 1)
        let done = ByteCounter()
        let work = Task.detached { () throws -> [(path: String, checksum: String)] in
            var results: [(path: String, checksum: String)] = []
            for path in paths {
                let base = done.value
                let sum = try await Checksum.sha256(of: path) { done.set(base + $0) }
                done.set(base + (sizes[results.count]))
                results.append((path, sum))
            }
            return results
        }
        // Show progress only when it takes a while; update it a few times a second.
        let monitor = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            while !Task.isCancelled {
                Feedback.shared.progress("Calculating SHA-256…", fraction: Double(done.value) / Double(total)) { work.cancel() }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        do {
            let results = try await work.value
            monitor.cancel()
            Feedback.shared.clearProgress()
            copyToClipboard(Checksum.clipboardText(results))
            Feedback.shared.note(results.count == 1 ? "SHA-256 copied" : "\(results.count) SHA-256 checksums copied", glyph: .hash)
        } catch is CancellationError {
            monitor.cancel()
            Feedback.shared.clearProgress()
        } catch {
            monitor.cancel()
            Feedback.shared.clearProgress()
            report([error.localizedDescription], title: "The checksum couldn’t be calculated")
        }
    }

    // MARK: Custom actions

    private func runCustom(_ id: UUID, _ context: SelectionContext) async {
        guard let action = model.settings.customAction(id) else { return }
        let shell = ShellEnvironment.loginShell
        let command = RunCommand.make(for: action, context: context, shell: shell)
        if !model.settings.isApproved(action) {
            guard confirmFirstRun(action, command) else { return }
            model.record { $0.approvedRuns[action.id.uuidString] = action.fingerprint }
        }
        if environment == nil { environment = await ShellEnvironment.capture(shell: shell) }
        let started = Date()
        let task = Task.detached { [environment] in await ScriptRunner.run(command, environment: environment ?? [:]) }
        let monitor = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            while !Task.isCancelled {
                let seconds = Int(Date().timeIntervalSince(started))
                Feedback.shared.progress("Running “\(action.name)”…", fraction: nil, detail: "\(seconds) s of \(action.timeout) s") { task.cancel() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        let result = await task.value
        monitor.cancel()
        Feedback.shared.clearProgress()
        if result.succeeded {
            Feedback.shared.note("“\(action.name)” finished", glyph: action.glyph)
        } else if result.cancelled {
            Feedback.shared.note("“\(action.name)” was stopped")
        } else {
            showFailure(action, result)
        }
    }

    /// Shows exactly what will run before an action's first run (and after its script changes).
    private func confirmFirstRun(_ action: CustomAction, _ command: RunCommand) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Run “\(action.name)” for the first time?"
        alert.informativeText = "This is exactly what will run, in \(command.workingDirectory). It runs as you, with your shell’s settings, and stops after \(action.timeout) seconds. RightHand asks again if you change it."
        alert.accessoryView = CodeAccessory.make(command.displayText)
        alert.addButton(withTitle: "Run")
        alert.addButton(withTitle: "Cancel")
        return Prompt.run(alert) == .alertFirstButtonReturn
    }

    private func showFailure(_ action: CustomAction, _ result: RunResult) {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = result.timedOut ? "“\(action.name)” took longer than \(action.timeout) seconds and was stopped."
                                            : "“\(action.name)” failed (exit status \(result.status))."
        let output = result.combinedOutput
        alert.informativeText = output.isEmpty ? "It printed nothing." : "Its output:"
        if !output.isEmpty { alert.accessoryView = CodeAccessory.make(output) }
        alert.addButton(withTitle: "OK")
        if !output.isEmpty { alert.addButton(withTitle: "Copy Output") }
        if Prompt.run(alert) == .alertSecondButtonReturn { copyToClipboard(output) }
    }

    // MARK: Helpers

    private func copyToClipboard(_ text: String) {
        Clipboard.board.clearContents()
        Clipboard.board.setString(text, forType: .string)
    }

    private func report(_ problems: [String], title: String) {
        guard !problems.isEmpty else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = problems.prefix(8).joined(separator: "\n") + (problems.count > 8 ? "\n…and \(problems.count - 8) more." : "")
        Prompt.run(alert)
    }
}

/// The pasteboard RightHand copies to: the general one, or a private one for Debug fixture runs so tests never
/// touch the person's clipboard.
@MainActor
enum Clipboard {
    static var board: NSPasteboard = .general
}

/// A scrolling, selectable code block for alerts.
enum CodeAccessory {
    @MainActor static func make(_ text: String) -> NSView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.string = text
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.autoresizingMask = [.width]
        textView.setAccessibilityLabel("Command")
        scroll.documentView = textView
        return scroll
    }
}

nonisolated final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

nonisolated final class ByteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    func set(_ value: Int64) { lock.withLock { bytes = value } }
    var value: Int64 { lock.withLock { bytes } }
}

/// Forwards progress from background work at most ten times a second.
nonisolated final class ProgressRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date.distantPast
    private let handler: @Sendable (Int) -> Void

    init(_ handler: @escaping @Sendable (Int) -> Void) { self.handler = handler }

    func send(_ value: Int) {
        let now = Date()
        let shouldSend = lock.withLock { () -> Bool in
            guard now.timeIntervalSince(last) > 0.1 else { return false }
            last = now
            return true
        }
        if shouldSend { handler(value) }
    }
}
