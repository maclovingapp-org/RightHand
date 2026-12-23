#if DEBUG
import AppKit
import MaclovingOnboarding
import RightHandCore
import SwiftUI

/// Debug-only hooks for headless checks and screenshots, driven by `script/rh-debug`. Each command is a
/// distributed notification `com.macloving.righthand.debug` with `cmd=…` and a `reply` path; the answer is
/// written there as JSON. Nothing here exists in Release builds.
@MainActor
final class DebugAutomation {
    static let shared = DebugAutomation()
    private weak var delegate: AppDelegate?

    func start(delegate: AppDelegate) {
        self.delegate = delegate
        if delegate.model.isFixtureMode {
            FinderBridge.isQuiet = true
            Prompt.isQuiet = true
            Clipboard.board = NSPasteboard(name: NSPasteboard.Name("com.macloving.righthand.fixtures"))
            Feedback.shared.isQuiet = true
        }
        appLog.info("Debug automation listening")
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.macloving.righthand.debug"), object: nil, queue: .main) { note in
            var info: [String: String] = [:]
            for (key, value) in note.userInfo ?? [:] { info["\(key)"] = "\(value)" }
            appLog.info("Debug command \(info["cmd"] ?? "?", privacy: .public)")
            MainActor.assumeIsolated { DebugAutomation.shared.handle(info) }
        }
    }

    /// `righthand://debug?cmd=…&reply=…` (opened with `open -g`, so nothing comes to the front).
    func handle(url: URL) {
        var info: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] { info[item.name] = item.value ?? "" }
        handle(info)
    }

    private func handle(_ info: [String: String]) {
        guard let delegate, let replyPath = info["reply"] else { return }
        let model = delegate.model
        var reply: [String: Any] = ["ok": true]
        switch info["cmd"] ?? "" {
        case "state":
            model.refreshStatus()
            reply["extensionEnabled"] = model.extensionEnabled
            reply["fixtures"] = model.isFixtureMode
            reply["settingsFile"] = model.locations.settingsFile.path
            reply["snapshotFile"] = model.locations.snapshotFile.path
            reply["requestsFolder"] = model.locations.requestsFolder.path
            reply["entries"] = model.settings.layout.flattened.count
            reply["apps"] = model.resolvedApps.map(\.name)
            reply["templates"] = model.allTemplates.map(\.title)
            reply["cut"] = model.settings.cutItems
            reply["recents"] = model.settings.recents.map(\.path)
            reply["loginItem"] = String(describing: model.loginItemStatus)
            reply["accessibility"] = model.accessibilityAllowed
            reply["memoryMB"] = Self.residentMemoryMB()
            reply["lastNote"] = Feedback.shared.lastNote
            reply["lastAlert"] = Prompt.lastAlert
            reply["lastOutcome"] = delegate.performer.lastOutcome
            reply["lastRevealed"] = FinderBridge.lastRevealed
            reply["clipboard"] = Clipboard.board.string(forType: .string) ?? ""
            reply["pendingRequests"] = RequestQueue(folder: model.locations.requestsFolder).pending().count
        case "resolve":
            let context = Self.context(info)
            reply["menu"] = Self.describe(MenuResolver.resolve(model.snapshot, for: context))
        case "enqueue":
            // Writes a request exactly as the extension does and opens the same link, so the whole channel runs.
            guard let data = info["payload"]?.data(using: .utf8),
                  let payload = try? JSONDecoder().decode(ActionPayload.self, from: data) else { reply["ok"] = false; break }
            let request = ActionRequest(payload: payload, context: Self.context(info))
            do {
                try RequestQueue(folder: model.locations.requestsFolder).write(request)
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                NSWorkspace.shared.open(RightHandIdentity.performURL(requestID: request.id), configuration: configuration)
                reply["id"] = request.id.uuidString
            } catch { reply["ok"] = false; reply["error"] = error.localizedDescription }
        case "edit":
            // Small layout edits for the journeys: hide/show/move a command by name.
            let layout = model.settings.layout
            guard let command = info["command"].flatMap(Command.init(rawValue:)),
                  let entry = layout.flattened.first(where: { $0.command == command }) else { reply["ok"] = false; break }
            switch info["op"] {
            case "hide": model.edit("Hide") { $0.layout.setHidden(entry.id, true) }
            case "show": model.edit("Show") { $0.layout.setHidden(entry.id, false) }
            case "top": model.edit("Move") { _ = $0.layout.move(entry.id, toParent: nil, at: 0) }
            default: reply["ok"] = false
            }
        case "addAction":
            let action = CustomAction(name: info["name"] ?? "Test Action", glyph: .image, runner: .script(info["script"] ?? "true"),
                                      conditions: ActionConditions(contexts: .files, kinds: (info["kinds"] ?? "").split(separator: ",").compactMap { FileKind(rawValue: String($0)) }))
            model.edit("Add Action") { $0.customActions.append(action) }
            if info["approve"] == "1" { model.record { $0.approvedRuns[action.id.uuidString] = action.fingerprint } }
            reply["id"] = action.id.uuidString
        case "answer":
            // How quiet alerts answer: first, second or third button.
            Prompt.quietAnswer = NSApplication.ModalResponse(rawValue: 1000 + (Int(info["button"] ?? "0") ?? 0))
        case "undo":
            model.undoManager.undo()
        case "editor":
            delegate.showEditor()
        case "extensionSettings":
            model.openExtensionSettings()
        case "window":
            // Renders the editor window off screen to a PNG: appearance, size, tab, selection, preview.
            let editor = EditorState()
            editor.tab = EditorState.Tab(rawValue: info["tab"] ?? "menu") ?? .menu
            editor.previewContext = EditorState.PreviewContext(rawValue: info["preview"] ?? "file") ?? .file
            if let name = info["select"] {
                editor.selectedEntry = model.settings.layout.flattened.first { $0.command?.rawValue == name || $0.groupName == name }?.id
            }
            editor.selectedAction = model.settings.customActions.first?.id
            let size = CGSize(width: Double(info["width"] ?? "") ?? Metrics.windowDefault.width,
                              height: Double(info["height"] ?? "") ?? Metrics.windowDefault.height)
            let scale = info["scale"].flatMap(Double.init).flatMap(TextScale.init(rawValue:))
            let saved = model.textScale
            if let scale { model.textScale = scale }
            let ok = Self.render(EditorRoot(model: model, editor: editor), size: size, dark: info["appearance"] == "dark",
                                 highContrast: info["contrast"] == "high", to: info["out"] ?? "/tmp/righthand.png")
            model.textScale = saved
            reply["ok"] = ok
        case "feedback":
            Feedback.shared.isQuiet = false
            defer { Feedback.shared.isQuiet = model.isFixtureMode }
            if info["progress"] == "1" {
                Feedback.shared.progress("Calculating SHA-256…", fraction: 0.42) {}
            } else {
                Feedback.shared.note(info["text"] ?? "Moved 3 items to Archive", glyph: .moveTo)
            }
        case "onboarding":
            let directory = URL(fileURLWithPath: info["out"] ?? "/tmp/righthand-onboarding")
            do {
                let files = try MaclovingOnboarding.writeSnapshots(style: OnboardingContent.style, to: directory) {
                    OnboardingContent.pages(model: model)
                }
                reply["files"] = files.map(\.path)
            } catch { reply["ok"] = false; reply["error"] = error.localizedDescription }
        default:
            reply["ok"] = false
            reply["error"] = "unknown command"
        }
        if let data = try? JSONSerialization.data(withJSONObject: reply, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: replyPath))
        }
    }

    static func context(_ info: [String: String]) -> SelectionContext {
        let folder = info["folder"] ?? NSHomeDirectory()
        if info["background"] == "1" { return .background(folder) }
        let items = (info["items"] ?? "").split(separator: "\n").map { path -> PathItem in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: String(path), isDirectory: &isDirectory)
            return PathItem(path: String(path), isFolder: isDirectory.boolValue)
        }
        return .items(items, in: folder)
    }

    static func describe(_ items: [ResolvedItem]) -> [Any] {
        items.map { item -> Any in
            if item.isDivider { return "—" }
            if let children = item.children { return [item.title: describe(children)] }
            return item.title
        }
    }

    static func render<V: View>(_ view: V, size: CGSize, dark: Bool, highContrast: Bool, to path: String) -> Bool {
        let window = EditorWindowController.makeWindow(size: size)
        let name: NSAppearance.Name = highContrast ? (dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua) : (dark ? .darkAqua : .aqua)
        window.appearance = NSAppearance(named: name)
        window.contentView = NSHostingView(rootView: view)
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        defer { window.orderOut(nil) }
        guard let frameView = window.contentView?.superview else { return false }
        frameView.layoutSubtreeIfNeeded()
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return false }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }

    /// Physical footprint (what Activity Monitor shows as Memory), in MB.
    static func residentMemoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
}
#endif
