import AppKit
import RightHandCore
import SwiftUI

/// RightHand's quiet feedback while Finder stays in front: a short note at the bottom of the screen ("Moved 3
/// items to Archive"), or a progress strip with Cancel for long work (checksums, big copies, scripts).
@MainActor
final class Feedback {
    static let shared = Feedback()

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?
    private let state = FeedbackState()
    /// Debug fixture runs keep notes off the screen and remember the last one.
    var isQuiet = false
    private(set) var lastNote = ""

    /// Shows a short note for a couple of seconds.
    func note(_ text: String, glyph: GlyphName = .check, tone: FeedbackState.Tone = .normal) {
        lastNote = text
        if isQuiet { return }
        state.text = text
        state.glyph = glyph
        state.tone = tone
        state.progress = nil
        state.onCancel = nil
        show()
        scheduleHide(after: tone == .problem ? 4 : 2.4)
    }

    /// Shows progress (nil fraction for work that can't be measured, with elapsed time) and a Cancel button.
    func progress(_ text: String, fraction: Double?, detail: String? = nil, onCancel: @escaping () -> Void) {
        if isQuiet { return }
        hideTask?.cancel()
        state.text = text
        state.glyph = .gear
        state.tone = .normal
        state.progress = fraction ?? -1
        state.detail = detail
        state.onCancel = onCancel
        show()
    }

    /// Whether a progress strip is on screen now.
    var isShowingProgress: Bool { state.progress != nil && panel?.isVisible == true }

    func clearProgress() {
        state.onCancel = nil
        state.progress = nil
        hide()
    }

    private func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.contentView?.fittingSize ?? CGSize(width: 360, height: 52)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + 48, width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: state.text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    private func scheduleHide(after seconds: Double) {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 52),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let host = NSHostingView(rootView: FeedbackView(state: state))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        return panel
    }
}

@MainActor
@Observable
final class FeedbackState {
    enum Tone { case normal, problem }
    var text = ""
    var detail: String?
    var glyph: GlyphName = .check
    var tone: Tone = .normal
    /// nil: a note. -1: busy without a measure. 0…1: measured.
    var progress: Double?
    var onCancel: (() -> Void)?
}

/// The note itself: a small floating glass capsule with an icon, the text and, for long work, a native progress
/// bar and Cancel.
struct FeedbackView: View {
    let state: FeedbackState
    @AppStorage(TextScale.defaultsKey) private var scaleValue = TextScale.standard.rawValue

    var body: some View {
        HStack(spacing: Space.m) {
            GlyphView(name: state.tone == .problem ? .warning : state.glyph, size: 15,
                      color: state.tone == .problem ? Tone.waiting : Tone.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.text).type(.headline).foregroundStyle(Tone.label).lineLimit(2)
                if let progress = state.progress {
                    if progress >= 0 {
                        ProgressView(value: min(max(progress, 0), 1))
                            .progressViewStyle(.linear)
                            .frame(width: 220)
                            .accessibilityLabel("Progress")
                    } else if let detail = state.detail {
                        Text(detail).type(.subheadline).foregroundStyle(Tone.secondary)
                    }
                }
            }
            if let cancel = state.onCancel {
                Button("Cancel", action: cancel)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(minWidth: 260, maxWidth: 520)
        .glassEffect(.regular, in: .capsule)
        .padding(Space.l)
        .environment(\.textScale, TextScale(rawValue: scaleValue) ?? .standard)
        .accessibilityElement(children: .combine)
    }
}

/// Shows a system alert. Debug fixture runs never put alerts on screen: they record the text and answer with
/// `quietAnswer`, so headless checks can see what would have been asked.
@MainActor
enum Prompt {
    static var isQuiet = false
    static var quietAnswer: NSApplication.ModalResponse = .alertFirstButtonReturn
    private(set) static var lastAlert = ""

    @discardableResult
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        lastAlert = [alert.messageText, alert.informativeText].joined(separator: " | ")
        if isQuiet { return quietAnswer }
        return alert.runModal()
    }
}
