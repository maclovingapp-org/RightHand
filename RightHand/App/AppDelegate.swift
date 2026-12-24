import AppKit
import MaclovingOnboarding
import RightHandCore
import SwiftUI

/// Runs RightHand as a light background agent: no Dock icon and no windows until the person opens the editor,
/// receiving requests from the Finder extension through `righthand://` links.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    let editor = EditorState()
    private(set) lazy var performer = Performer(model: model)
    private var editorWindow: EditorWindowController?
    private var activationObserver: NSObjectProtocol?

    override init() {
        #if DEBUG
        if let fixtures = Fixtures.locationsIfRequested() {
            model = AppModel(locations: fixtures, fixtureMode: true)
            super.init()
            return
        }
        #endif
        // As the unit tests' host, never read or write the person's settings or the shared folder.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("RightHandTests-\(UUID().uuidString)", isDirectory: true)
            model = AppModel(locations: RightHandLocations(shared: scratch, support: scratch), fixtureMode: true)
            super.init()
            return
        }
        guard let locations = RightHandLocations.standard() else {
            // Without the App Group the extension can't be reached; keep running so the editor can say so.
            let fallback = FileManager.default.temporaryDirectory.appendingPathComponent("RightHand", isDirectory: true)
            model = AppModel(locations: RightHandLocations(shared: fallback, support: fallback))
            super.init()
            return
        }
        model = AppModel(locations: locations)
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        registerURLHandler()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // As the unit tests' host, stay silent: no windows, and no pending Finder requests performed.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        // SwiftUI may install its own handler while launching; RightHand's must win.
        registerURLHandler()
        performer.showEditor = { [weak self] in self?.showEditor() }
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refreshStatus() }
        }
        performer.drainQueue()

        #if DEBUG
        DebugAutomation.shared.start(delegate: self)
        if Fixtures.isRequested { return }
        #endif

        let isDefaultLaunch = (notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool) ?? true
        if isDefaultLaunch, !launchedAsLoginItem {
            showEditor()
            showOnboardingIfNeeded()
        }
    }

    /// Opening RightHand again (from Finder or Launchpad) shows the editor.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showEditor()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        model.flush()
    }

    private var launchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == kAEOpenApplication,
              let property = event.paramDescriptor(forKeyword: keyAEPropData)
        else { return false }
        return property.enumCodeValue == keyAELaunchedAsLogInItem
    }

    // MARK: Links from the extension

    private func registerURLHandler() {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURL(_:withReply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: text) else { return }
        performer.handle(url)
    }

    // MARK: Windows

    func showEditor() {
        let controller = editorWindow ?? EditorWindowController(model: model, editor: editor, delegate: self)
        editorWindow = controller
        NSApp.setActivationPolicy(.regular)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        model.refreshApps()
        model.refreshStatus()
    }

    /// Back to a background agent once the editor closes.
    func editorDidClose() {
        model.flush()
        if !MaclovingOnboarding.isShowing { NSApp.setActivationPolicy(.accessory) }
    }

    func showOnboarding() {
        NSApp.setActivationPolicy(.regular)
        MaclovingOnboarding.show(style: OnboardingContent.style, pages: { OnboardingContent.pages(model: self.model) })
    }

    private func showOnboardingIfNeeded() {
        MaclovingOnboarding.showIfNeeded(style: OnboardingContent.style, pages: { OnboardingContent.pages(model: self.model) })
    }
}

/// The editor window: RightHand's own look in a standard Mac window (traffic lights, resizing, full screen,
/// size and position remembered).
@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private weak var appDelegate: AppDelegate?
    private let model: AppModel

    init(model: AppModel, editor: EditorState, delegate: AppDelegate) {
        self.model = model
        self.appDelegate = delegate
        let window = Self.makeWindow(size: Metrics.windowDefault)
        window.contentView = NSHostingView(rootView: EditorRoot(model: model, editor: editor))
        window.center()
        window.setFrameAutosaveName("RightHandEditor")
        super.init(window: window)
        window.delegate = self
    }

    /// The editor's window: a titled window with a hidden, transparent title bar and no toolbar, so the
    /// translucent frame runs to the top edge and the window buttons sit over the sidebar. The window moves from
    /// the strip along its top edge; never `isMovableByWindowBackground`, which would steal drags from the list.
    static func makeWindow(size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = RightHandIdentity.name
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = Metrics.windowMinimum
        window.collectionBehavior = [.fullScreenPrimary]
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        return window
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func windowWillClose(_ notification: Notification) {
        appDelegate?.editorDidClose()
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { model.undoManager }
}
