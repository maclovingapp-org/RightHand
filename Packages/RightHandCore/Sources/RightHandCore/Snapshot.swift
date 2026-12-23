import Foundation

/// What the Finder extension needs to build its menus, prepared by the host so the extension never looks
/// anything up while Finder waits: the layout, resolved apps, template names, folders and the cut list size.
public struct MenuSnapshot: Codable, Hashable, Sendable {
    public static let currentFormat = 1

    public var format: Int
    public var layout: MenuLayout
    public var customActions: [CustomActionSummary]
    public var templates: [TemplateInfo]
    public var apps: [ResolvedApp]
    public var favourites: [FolderTarget]
    public var recents: [FolderTarget]
    public var pathFormats: [PathFormat]
    public var cutCount: Int
    public var showsIcons: Bool

    public init(format: Int = MenuSnapshot.currentFormat, layout: MenuLayout, customActions: [CustomActionSummary],
                templates: [TemplateInfo], apps: [ResolvedApp], favourites: [FolderTarget], recents: [FolderTarget],
                pathFormats: [PathFormat], cutCount: Int, showsIcons: Bool) {
        self.format = format
        self.layout = layout
        self.customActions = customActions
        self.templates = templates
        self.apps = apps
        self.favourites = favourites
        self.recents = recents
        self.pathFormats = pathFormats
        self.cutCount = cutCount
        self.showsIcons = showsIcons
    }

    /// Builds the snapshot from the settings and what the host has resolved.
    public init(settings: RightHandSettings, templates: [TemplateInfo], apps: [ResolvedApp]) {
        var allTemplates: [TemplateInfo] = []
        if settings.showsPlainTextTemplate { allTemplates.append(.plainText) }
        if settings.showsMarkdownTemplate { allTemplates.append(.markdown) }
        allTemplates += templates
        self.init(
            layout: settings.layout,
            customActions: settings.customActions.map(CustomActionSummary.init),
            templates: allTemplates,
            apps: apps,
            favourites: settings.favourites,
            recents: settings.recents.filter { recent in !settings.favourites.contains { $0.path == recent.path } },
            pathFormats: settings.pathFormats.filter(\.isEnabled).map(\.format),
            cutCount: settings.cutItems.count,
            showsIcons: settings.showsIcons
        )
    }

    /// Shown until the host has written a snapshot (or when it can't be read): just a way to open RightHand.
    public static let fallback = MenuSnapshot(
        layout: MenuLayout(entries: [MenuEntry(kind: .command(.openSettings), contexts: .all)]),
        customActions: [], templates: [.plainText, .markdown], apps: [], favourites: [], recents: [],
        pathFormats: PathFormat.allCases, cutCount: 0, showsIcons: true
    )
}

/// The parts of a custom action the menu needs (never the script itself).
public struct CustomActionSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var glyph: GlyphName
    public var conditions: ActionConditions

    public init(id: UUID, name: String, glyph: GlyphName, conditions: ActionConditions) {
        self.id = id
        self.name = name
        self.glyph = glyph
        self.conditions = conditions
    }

    public init(_ action: CustomAction) {
        self.init(id: action.id, name: action.name, glyph: action.glyph, conditions: action.conditions)
    }
}
