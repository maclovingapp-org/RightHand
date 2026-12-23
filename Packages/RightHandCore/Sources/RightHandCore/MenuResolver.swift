import Foundation

/// What was right-clicked.
public struct SelectionContext: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// One or more files or folders.
        case items
        /// The empty space of a folder window (or the toolbar button with nothing selected).
        case background
    }

    public var kind: Kind
    public var items: [PathItem]
    /// The folder the menu was opened in.
    public var folder: String

    public init(kind: Kind, items: [PathItem], folder: String) {
        self.kind = kind
        self.items = items
        self.folder = folder
    }

    public static func background(_ folder: String) -> SelectionContext {
        SelectionContext(kind: .background, items: [], folder: folder)
    }

    public static func items(_ items: [PathItem], in folder: String) -> SelectionContext {
        SelectionContext(kind: .items, items: items, folder: folder)
    }

    public var hasFiles: Bool { items.contains { !$0.isFolder } }
    public var hasFolders: Bool { items.contains { $0.isFolder } }

    /// Whether an entry with these contexts may show here: on the background it needs `.background`; on items,
    /// files need `.files` and folders need `.folders`.
    public func allows(_ contexts: ContextSet) -> Bool {
        switch kind {
        case .background:
            return contexts.contains(.background)
        case .items:
            guard !items.isEmpty else { return false }
            if hasFiles, !contexts.contains(.files) { return false }
            if hasFolders, !contexts.contains(.folders) { return false }
            return true
        }
    }

    /// The folder commands like New File and Open In work in: the selected folder, the folder holding the
    /// selected file, or the window's folder.
    public var workingFolder: String {
        if kind == .items, items.count == 1, let item = items.first {
            return item.isFolder ? item.path : (item.path as NSString).deletingLastPathComponent
        }
        return folder
    }
}

/// What a menu item does when chosen. Sent from the extension to the host inside an `ActionRequest`.
public enum ActionPayload: Codable, Hashable, Sendable {
    case newFile(templateID: String)
    case openTemplatesFolder
    case copyPath(PathFormat)
    case openIn(appID: String, appPath: String)
    case moveTo(path: String)
    case copyTo(path: String)
    case moveToChoose
    case copyToChoose
    case cut
    case paste
    case newFolderWithSelection
    case makeSymlink
    case copySHA256
    case toggleHiddenFiles
    case openSettings
    case custom(UUID)
}

/// A menu item ready to draw: in Finder (the extension) or in the editor's preview.
public struct ResolvedItem: Hashable, Sendable {
    public enum Role: Hashable, Sendable {
        case action(ActionPayload)
        case submenu([ResolvedItem])
        case divider
        /// A line of text that can't be chosen (e.g. "No favourites yet").
        case note
    }

    public var title: String
    public var glyph: GlyphName?
    public var role: Role

    public init(title: String, glyph: GlyphName? = nil, role: Role) {
        self.title = title
        self.glyph = glyph
        self.role = role
    }

    public static let divider = ResolvedItem(title: "", role: .divider)

    public var payload: ActionPayload? { if case let .action(payload) = role { payload } else { nil } }
    public var children: [ResolvedItem]? { if case let .submenu(children) = role { children } else { nil } }
    public var isDivider: Bool { role == .divider }
}

/// Turns the snapshot and the selection into the menu. Pure and fast: no file system access.
public enum MenuResolver {
    public static func resolve(_ snapshot: MenuSnapshot, for context: SelectionContext) -> [ResolvedItem] {
        var result: [ResolvedItem] = []
        for entry in snapshot.layout.entries where !entry.isHidden {
            if entry.isGroup {
                guard context.allows(entry.contexts) else { continue }
                let children = tidy(entry.children.filter { !$0.isHidden }.compactMap { resolve($0, snapshot, context) })
                guard !children.isEmpty else { continue }
                result.append(ResolvedItem(title: entry.groupName ?? "", glyph: .pouch, role: .submenu(children)))
            } else if let item = resolve(entry, snapshot, context) {
                result.append(item)
            }
        }
        return tidy(result)
    }

    /// Drops dividers at the ends and doubled dividers left by hidden entries.
    static func tidy(_ items: [ResolvedItem]) -> [ResolvedItem] {
        var result: [ResolvedItem] = []
        for item in items {
            if item.isDivider, result.last?.isDivider ?? true { continue }
            result.append(item)
        }
        while result.last?.isDivider == true { result.removeLast() }
        return result
    }

    static func resolve(_ entry: MenuEntry, _ snapshot: MenuSnapshot, _ context: SelectionContext) -> ResolvedItem? {
        switch entry.kind {
        case .divider:
            return .divider
        case .group:
            return nil
        case let .custom(id):
            guard let action = snapshot.customActions.first(where: { $0.id == id }),
                  matches(action.conditions, context) else { return nil }
            return ResolvedItem(title: action.name, glyph: action.glyph, role: .action(.custom(id)))
        case let .command(command):
            guard context.allows(entry.contexts) else { return nil }
            return resolve(command, snapshot, context)
        }
    }

    public static func matches(_ conditions: ActionConditions, _ context: SelectionContext) -> Bool {
        guard context.allows(conditions.contexts) else { return false }
        if context.kind == .items {
            if !conditions.allowsMultiple, context.items.count > 1 { return false }
            for item in context.items where !item.isFolder {
                if !conditions.accepts(fileNamed: (item.path as NSString).lastPathComponent) { return false }
            }
        }
        return true
    }

    static func resolve(_ command: Command, _ snapshot: MenuSnapshot, _ context: SelectionContext) -> ResolvedItem? {
        let glyph = command.glyph
        func submenu(_ title: String, _ children: [ResolvedItem]) -> ResolvedItem? {
            children.isEmpty ? nil : ResolvedItem(title: title, glyph: glyph, role: .submenu(children))
        }
        switch command {
        case .newFile:
            var children = snapshot.templates.map { template in
                ResolvedItem(title: template.title, glyph: .file, role: .action(.newFile(templateID: template.id)))
            }
            if !children.isEmpty { children.append(.divider) }
            children.append(ResolvedItem(title: "Open Templates Folder", glyph: .folder, role: .action(.openTemplatesFolder)))
            return submenu(command.title, children)
        case .copyPath:
            let multiple = context.items.count > 1
            let children = snapshot.pathFormats.map { format in
                ResolvedItem(title: multiple ? plural(format) : format.title, role: .action(.copyPath(format)))
            }
            return submenu(multiple ? "Copy Paths" : command.title, children)
        case .openIn:
            let children = snapshot.apps.map { app in
                ResolvedItem(title: app.name, glyph: .app, role: .action(.openIn(appID: app.id, appPath: app.path)))
            }
            return submenu(command.title, children)
        case .moveTo, .copyTo:
            let isMove = command == .moveTo
            let folder = context.workingFolder
            func target(_ item: FolderTarget) -> ResolvedItem {
                ResolvedItem(title: item.name, glyph: .folder,
                             role: .action(isMove ? .moveTo(path: item.path) : .copyTo(path: item.path)))
            }
            let favourites = snapshot.favourites.filter { $0.path != folder }.map(target)
            let recents = snapshot.recents.filter { $0.path != folder }.map(target)
            var children: [ResolvedItem] = favourites
            if !recents.isEmpty {
                if !children.isEmpty { children.append(.divider) }
                children.append(ResolvedItem(title: "Recent", role: .note))
                children += recents
            }
            if !children.isEmpty { children.append(.divider) }
            children.append(ResolvedItem(title: "Choose…", glyph: .magnifier, role: .action(isMove ? .moveToChoose : .copyToChoose)))
            return submenu(command.title, children)
        case .cut:
            return ResolvedItem(title: command.title, glyph: glyph, role: .action(.cut))
        case .paste:
            guard snapshot.cutCount > 0 else { return nil }
            let title = snapshot.cutCount == 1 ? "Paste 1 Item Here" : "Paste \(snapshot.cutCount) Items Here"
            return ResolvedItem(title: title, glyph: glyph, role: .action(.paste))
        case .newFolderWithSelection:
            return ResolvedItem(title: command.title, glyph: glyph, role: .action(.newFolderWithSelection))
        case .makeSymlink:
            let title = context.items.count > 1 ? "Make Symbolic Links" : command.title
            return ResolvedItem(title: title, glyph: glyph, role: .action(.makeSymlink))
        case .copySHA256:
            return ResolvedItem(title: command.title, glyph: glyph, role: .action(.copySHA256))
        case .toggleHiddenFiles:
            return ResolvedItem(title: command.title, glyph: glyph, role: .action(.toggleHiddenFiles))
        case .openSettings:
            return ResolvedItem(title: command.title, glyph: glyph, role: .action(.openSettings))
        }
    }

    static func plural(_ format: PathFormat) -> String {
        switch format {
        case .posix: "Paths"
        case .tilde: "Paths with ~"
        case .fileURL: "File URLs"
        case .shellEscaped: "Paths for Terminal"
        case .name: "Names"
        }
    }
}
