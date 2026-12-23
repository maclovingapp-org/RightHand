import AppKit
import FinderSync
import MaclovingKit
import Observation
import os
import RightHandCore
import ServiceManagement

nonisolated let appLog = Logger(subsystem: RightHandIdentity.bundleID, category: "app")

/// The host's state: the settings (saved as a versioned file), what it has resolved for the menu (templates,
/// installed apps), and the system status the editor shows. Every change to the settings republishes the
/// snapshot the Finder extension reads.
@MainActor
@Observable
final class AppModel {
    let locations: RightHandLocations
    let isFixtureMode: Bool
    @ObservationIgnored let macloving: Macloving
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let snapshotStore: SnapshotStore
    @ObservationIgnored let undoManager = UndoManager()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var templatesWatcher: FolderWatcher?

    /// What happened when the settings file was read, if it needs telling.
    enum LoadNotice: Equatable {
        case damaged(URL)
        case tooNew(Int)
    }

    private(set) var loadNotice: LoadNotice?
    /// Settings from a newer RightHand are shown but never written over.
    var isReadOnly: Bool { if case .tooNew = loadNotice { true } else { false } }

    private(set) var settings: RightHandSettings
    private(set) var templates: [TemplateInfo] = []
    private(set) var resolvedApps: [ResolvedApp] = []
    private(set) var extensionEnabled = false
    private(set) var loginItemStatus: SMAppService.Status = .notRegistered
    private(set) var accessibilityAllowed = false
    private(set) var lastSnapshotError: String?
    var textScale: TextScale {
        didSet { UserDefaults.standard.set(textScale.rawValue, forKey: TextScale.defaultsKey) }
    }

    init(locations: RightHandLocations, fixtureMode: Bool = false) {
        self.locations = locations
        self.isFixtureMode = fixtureMode
        store = SettingsStore(file: locations.settingsFile)
        snapshotStore = SnapshotStore(file: locations.snapshotFile)
        macloving = Macloving(appSlug: RightHandIdentity.slug)
        textScale = TextScale(rawValue: UserDefaults.standard.double(forKey: TextScale.defaultsKey)) ?? .standard
        let result = store.load()
        settings = result.settings
        switch result {
        case let .damaged(_, aside): loadNotice = .damaged(aside)
        case let .tooNew(_, format): loadNotice = .tooNew(format)
        default: loadNotice = nil
        }
        if case .fresh = result { try? store.save(settings) }
        refreshTemplates()
        refreshApps()
        refreshStatus()
        watchTemplates()
        publishSnapshot()
    }

    // MARK: Editing

    /// Changes the settings as one undoable step named `actionName` (Edit › Undo <name>).
    func edit(_ actionName: String, _ change: (inout RightHandSettings) -> Void) {
        guard !isReadOnly else { return }
        let before = settings
        var after = settings
        change(&after)
        after.normalize()
        guard after != before else { return }
        apply(after)
        registerUndo(actionName, restoring: before)
    }

    private func registerUndo(_ actionName: String, restoring previous: RightHandSettings) {
        undoManager.registerUndo(withTarget: self) { model in
            let current = model.settings
            model.apply(previous)
            model.registerUndo(actionName, restoring: current)
        }
        undoManager.setActionName(actionName)
    }

    /// Changes that aren't the person's editing (recents, the cut list, approvals) and so aren't undoable.
    func record(_ change: (inout RightHandSettings) -> Void) {
        guard !isReadOnly else { return }
        var after = settings
        change(&after)
        after.normalize()
        guard after != settings else { return }
        apply(after)
    }

    private func apply(_ new: RightHandSettings) {
        let templatesFolderChanged = new.templatesFolder != settings.templatesFolder
        settings = new
        if templatesFolderChanged {
            refreshTemplates()
            watchTemplates()
        }
        refreshApps()
        publishSnapshot()
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = settings
        let store = store
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            do { try store.save(snapshot) } catch {
                appLog.error("Couldn't save settings: \(error.localizedDescription, privacy: .private)")
                self?.lastSnapshotError = error.localizedDescription
            }
        }
    }

    /// Writes any pending change now (before quitting).
    func flush() {
        saveTask?.cancel()
        guard !isReadOnly else { return }
        try? store.save(settings)
    }

    // MARK: Snapshot

    var snapshot: MenuSnapshot {
        MenuSnapshot(settings: settings, templates: templates, apps: resolvedApps)
    }

    /// Writes the snapshot for the Finder extension and tells it.
    func publishSnapshot() {
        do {
            try snapshotStore.write(snapshot)
            lastSnapshotError = nil
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name(RightHandIdentity.snapshotChangedNotification), object: nil, userInfo: nil, deliverImmediately: true)
        } catch {
            lastSnapshotError = error.localizedDescription
            appLog.error("Couldn't write the menu snapshot: \(error.localizedDescription, privacy: .private)")
        }
    }

    // MARK: Templates

    var templatesFolder: URL {
        settings.templatesFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? locations.defaultTemplatesFolder
    }

    /// Every template the menu offers, built-ins first.
    var allTemplates: [TemplateInfo] { snapshot.templates }

    func refreshTemplates() {
        let folder = templatesFolder
        if settings.templatesFolder == nil {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        templates = TemplateInfo.scan(folder: folder)
    }

    private func watchTemplates() {
        templatesWatcher = FolderWatcher(url: templatesFolder) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let before = self.templates
                self.refreshTemplates()
                if before != self.templates { self.publishSnapshot() }
            }
        }
    }

    // MARK: Apps

    /// Resolves the enabled Open In apps to installed copies.
    func refreshApps() {
        let resolved = settings.apps.filter(\.isEnabled).compactMap { choice -> ResolvedApp? in
            guard let url = installedURL(for: choice) else { return nil }
            return ResolvedApp(id: choice.id, name: choice.name, path: url.path)
        }
        if resolved != resolvedApps { resolvedApps = resolved }
    }

    func installedURL(for choice: AppChoice) -> URL? {
        if let path = choice.path {
            return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        guard let bundleID = choice.bundleID else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    // MARK: System status

    /// Reads the extension, login item and Accessibility status. Cheap; called when windows appear and the app
    /// becomes active, and once a second only while a status is on screen.
    func refreshStatus() {
        let enabled = FIFinderSyncController.isExtensionEnabled
        if enabled != extensionEnabled { extensionEnabled = enabled }
        let status = SMAppService.mainApp.status
        if status != loginItemStatus { loginItemStatus = status }
        let trusted = AXIsProcessTrusted()
        if trusted != accessibilityAllowed { accessibilityAllowed = trusted }
    }

    var opensAtLogin: Bool { loginItemStatus == .enabled || loginItemStatus == .requiresApproval }

    func setOpensAtLogin(_ on: Bool) {
        guard !isFixtureMode else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            appLog.error("Login item change failed: \(error.localizedDescription, privacy: .private)")
        }
        refreshStatus()
    }

    /// Adds RightHand to the Accessibility list (without the system alert) and opens that pane.
    func openAccessibilitySettings() {
        let options = ["AXTrustedCheckOptionPrompt": false] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }
}

/// Calls back when a folder's contents change (event driven, no polling).
nonisolated final class FolderWatcher: @unchecked Sendable {
    private var source: DispatchSourceFileSystemObject?

    init?(url: URL, onChange: @escaping @Sendable () -> Void) {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend],
                                                               queue: .global(qos: .utility))
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    deinit { source?.cancel() }
}
