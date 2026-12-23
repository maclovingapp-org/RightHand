import AppKit
import ApplicationServices
import RightHandCore

/// The small things RightHand asks of Finder after doing the work: show and select a result, start renaming it,
/// and show or hide hidden files.
@MainActor
enum FinderBridge {
    static let finderBundleID = "com.apple.finder"
    /// Debug fixture runs never touch Finder; they record what would have been revealed instead.
    static var isQuiet = false
    static var lastRevealed: [String] = []

    static var finder: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: finderBundleID).first
    }

    /// Selects the items in Finder. With `rename` and Accessibility allowed, presses Return in Finder so the
    /// first one's name is ready to type.
    static func reveal(_ paths: [String], rename: Bool) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        guard !urls.isEmpty else { return }
        lastRevealed = paths
        if isQuiet { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
        guard rename, AXIsProcessTrusted() else { return }
        Task {
            // Give Finder a moment to show and select the new item.
            try? await Task.sleep(for: .milliseconds(450))
            guard let finder, finder.isActive else { return }
            press(key: 0x24, flags: [], in: finder) // Return
        }
    }

    /// Finder's own key for hidden files is ⌘⇧. — pressing it needs Accessibility. Without it, RightHand changes
    /// Finder's setting and, after asking, restarts Finder so it takes effect.
    static func toggleHiddenFiles() {
        if AXIsProcessTrusted(), let finder {
            finder.activate()
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                press(key: 0x2F, flags: [.maskCommand, .maskShift], in: finder) // ⌘⇧.
            }
            return
        }
        let key = "AppleShowAllFiles" as CFString
        let domain = finderBundleID as CFString
        let current = (CFPreferencesCopyAppValue(key, domain) as? Bool)
            ?? ((CFPreferencesCopyAppValue(key, domain) as? String).map { ["1", "yes", "true"].contains($0.lowercased()) } ?? false)
        let alert = NSAlert()
        alert.messageText = current ? "Hide hidden files?" : "Show hidden files?"
        alert.informativeText = "Finder needs to restart for this. Its windows open again where they were.\n\nTo switch without a restart, allow RightHand in Accessibility (RightHand › General)."
        alert.addButton(withTitle: "Restart Finder")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard Prompt.run(alert) == .alertFirstButtonReturn else { return }
        CFPreferencesSetAppValue(key, !current as CFBoolean, domain)
        CFPreferencesAppSynchronize(domain)
        relaunchFinder()
    }

    private static func relaunchFinder() {
        guard let finder else { return }
        finder.terminate()
        Task {
            for _ in 0..<40 where !finder.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: finderBundleID) {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            }
        }
    }

    private static func press(key: CGKeyCode, flags: CGEventFlags, in app: NSRunningApplication) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.postToPid(app.processIdentifier)
        }
    }
}
