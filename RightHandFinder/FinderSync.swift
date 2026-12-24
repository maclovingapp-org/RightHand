import AppKit
import FinderSync
import os
import RightHandCore

/// RightHand's Finder Sync extension. It watches the root of every mounted volume so the menu appears
/// everywhere Finder allows, builds the menu from the snapshot the host prepared (kept in memory, reloaded only
/// when the file changes), and hands each chosen item to the host, which performs it. Copy Path is the one
/// exception: it only writes to the clipboard, so it happens here at once.
/// Finder calls it on the main thread; its own state is behind locks.
final class FinderSync: FIFinderSync, @unchecked Sendable {
    private let log = Logger(subsystem: RightHandIdentity.extensionBundleID, category: "finder")
    private let snapshots = SnapshotCache()
    /// Menu items carry only a tag (Finder copies items and drops anything else); this maps tags to payloads.
    private let table = OSAllocatedUnfairLock<MenuTable>(initialState: MenuTable())
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        snapshots.start()
        watchVolumes()
        log.info("RightHand Finder extension started")
    }

    deinit {
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    // MARK: Watched folders

    private func watchVolumes() {
        updateDirectories()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateDirectories()
            })
        }
    }

    /// The root of every mounted volume, so the menu shows on local folders, external disks and network shares.
    private func updateDirectories() {
        var roots: Set<URL> = [URL(fileURLWithPath: "/")]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        roots.formUnion(volumes)
        FIFinderSyncController.default().directoryURLs = roots
    }

    // MARK: Toolbar button

    override var toolbarItemName: String { RightHandIdentity.name }
    override var toolbarItemToolTip: String { "RightHand commands for the selection or this folder" }
    override var toolbarItemImage: NSImage { GlyphName.roll.menuImage }

    // MARK: Menu

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let context = currentContext(for: menuKind)
        let snapshot = snapshots.current
        let items = MenuResolver.resolve(snapshot, for: context)
        var payloads: [Int: ActionPayload] = [:]
        var nextTag = 1
        let menu = NSMenu(title: RightHandIdentity.name)
        build(items, into: menu, icons: snapshot.showsIcons, payloads: &payloads, nextTag: &nextTag)
        let finished = MenuTable(payloads: payloads, context: context)
        table.withLock { $0 = finished }
        return menu
    }

    private func build(_ items: [ResolvedItem], into menu: NSMenu, icons: Bool, payloads: inout [Int: ActionPayload], nextTag: inout Int) {
        for item in items {
            switch item.role {
            case .divider:
                menu.addItem(.separator())
            case .note:
                let note = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
                note.isEnabled = false
                menu.addItem(note)
            case let .action(payload):
                let menuItem = NSMenuItem(title: item.title, action: #selector(performItem(_:)), keyEquivalent: "")
                menuItem.target = self
                menuItem.tag = nextTag
                payloads[nextTag] = payload
                nextTag += 1
                if icons, let glyph = item.glyph { menuItem.image = glyph.menuImage }
                menu.addItem(menuItem)
            case let .submenu(children):
                let parent = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
                if icons, let glyph = item.glyph { parent.image = glyph.menuImage }
                let submenu = NSMenu(title: item.title)
                build(children, into: submenu, icons: icons, payloads: &payloads, nextTag: &nextTag)
                parent.submenu = submenu
                menu.addItem(parent)
            }
        }
    }

    /// What was clicked, worked out without touching the disk where possible: Finder hands folders over as
    /// directory URLs; anything else is checked with one cached metadata lookup, skipped for huge selections.
    private func currentContext(for kind: FIMenuKind) -> SelectionContext {
        let controller = FIFinderSyncController.default()
        let folder = controller.targetedURL()?.path ?? PathFormatter.home
        let selected = controller.selectedItemURLs() ?? []
        let useItems: Bool
        switch kind {
        case .contextualMenuForContainer: useItems = false
        case .toolbarItemMenu: useItems = !selected.isEmpty
        default: useItems = !selected.isEmpty
        }
        guard useItems else { return .background(folder) }
        let checkDisk = selected.count <= 200
        let items = selected.map { url -> PathItem in
            guard checkDisk else { return PathItem(path: url.path, isFolder: url.hasDirectoryPath && url.pathExtension.isEmpty) }
            if url.hasDirectoryPath { return PathItem(path: url.path, isFolder: !isPackage(url)) }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return PathItem(path: url.path, isFolder: (values?.isDirectory ?? false) && !(values?.isPackage ?? false))
        }
        return .items(items, in: folder)
    }

    private func isPackage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
    }

    // MARK: Performing

    @objc private func performItem(_ sender: NSMenuItem) {
        // The selection as it was when the menu opened.
        let tag = sender.tag
        let entry = table.withLock { ($0.payloads[tag], $0.context) }
        guard let payload = entry.0, let context = entry.1 else { return }
        if case let .copyPath(format) = payload {
            let text = PathFormatter.format(context.kind == .background ? [PathItem(path: context.folder, isFolder: true)] : context.items, as: format)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            return
        }
        sendToHost(ActionRequest(payload: payload, context: context))
    }

    /// Writes the request to the shared folder and asks the host to perform it. Opening the link starts the host
    /// if it isn't running, so the menu works even after the host quit or Finder restarted.
    private func sendToHost(_ request: ActionRequest) {
        guard let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RightHandIdentity.appGroup) else {
            log.error("App Group container unavailable")
            return
        }
        let queue = RequestQueue(folder: RightHandLocations(shared: shared, support: shared).requestsFolder)
        do {
            try queue.write(request)
        } catch {
            log.error("Couldn't queue request: \(error.localizedDescription, privacy: .private)")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open(RightHandIdentity.performURL(requestID: request.id), configuration: configuration) { [log] _, error in
            if let error { log.error("Couldn't reach RightHand: \(error.localizedDescription, privacy: .private)") }
        }
    }
}

/// The payloads behind the open menu's items, and the selection it was opened for.
struct MenuTable: Sendable {
    var payloads: [Int: ActionPayload] = [:]
    var context: SelectionContext?
}

/// The menu snapshot, read once and again only when the host rewrites it. The menu always reads the copy in
/// memory, so opening it never waits for the disk.
final class SnapshotCache: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock<MenuSnapshot>(initialState: .fallback)
    private let queue = DispatchQueue(label: "com.macloving.righthand.findersync.snapshot", qos: .userInitiated)
    private var source: DispatchSourceFileSystemObject?
    private var store: SnapshotStore?

    var current: MenuSnapshot { state.withLock { $0 } }

    func start() {
        guard let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RightHandIdentity.appGroup) else { return }
        let locations = RightHandLocations(shared: shared, support: shared)
        store = SnapshotStore(file: locations.snapshotFile)
        try? FileManager.default.createDirectory(at: locations.snapshotFolder, withIntermediateDirectories: true)
        queue.async { [self] in
            reload()
            watch(locations.snapshotFolder)
        }
        // The host also says when it has written a new snapshot, as a second, cheap wake-up.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(RightHandIdentity.snapshotChangedNotification), object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.reload() }
        }
    }

    private func reload() {
        guard let snapshot = store?.read() else { return }
        state.withLock { $0 = snapshot }
    }

    /// The host replaces the file atomically, which changes the folder, so watch the folder.
    private func watch(_ folder: URL) {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: queue)
        source.setEventHandler { [weak self] in self?.reload() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }
}

extension GlyphName {
    /// The system's own symbol for this icon, as Finder draws menu images (a template that follows the menu's
    /// colours and selection).
    var menuImage: NSImage {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityName) ?? NSImage()
        image.isTemplate = true
        return image
    }
}
