import Foundation

/// Everything the person sets up in RightHand. Saved by the host as a versioned JSON file.
public struct RightHandSettings: Codable, Hashable, Sendable {
    /// Bump when the file changes in a way older versions can't read. Files with a higher number are refused.
    public static let currentFormat = 1

    public var format: Int
    public var layout: MenuLayout
    public var customActions: [CustomAction]
    public var apps: [AppChoice]
    public var favourites: [FolderTarget]
    public var recents: [FolderTarget]
    /// Copy Path forms in menu order, with whether each shows.
    public var pathFormats: [PathFormatChoice]
    /// nil uses ~/Library/Application Support/RightHand/Templates.
    public var templatesFolder: String?
    public var showsPlainTextTemplate: Bool
    public var showsMarkdownTemplate: Bool
    /// Draw RightHand's glyphs next to the items in Finder's menu.
    public var showsIcons: Bool
    /// Start renaming a new file right away (needs Accessibility, to press Return in Finder).
    public var renamesNewFiles: Bool
    /// Custom action fingerprints the person has seen and allowed to run.
    public var approvedRuns: [String: String]
    /// Items marked with Cut, waiting for Paste Here.
    public var cutItems: [String]
    /// How many recent destinations Move To and Copy To remember.
    public var recentLimit: Int

    public init(
        format: Int = RightHandSettings.currentFormat,
        layout: MenuLayout = .standard,
        customActions: [CustomAction] = [],
        apps: [AppChoice] = AppChoice.known,
        favourites: [FolderTarget] = [],
        recents: [FolderTarget] = [],
        pathFormats: [PathFormatChoice] = PathFormat.allCases.map { PathFormatChoice(format: $0, isEnabled: true) },
        templatesFolder: String? = nil,
        showsPlainTextTemplate: Bool = true,
        showsMarkdownTemplate: Bool = true,
        showsIcons: Bool = true,
        renamesNewFiles: Bool = false,
        approvedRuns: [String: String] = [:],
        cutItems: [String] = [],
        recentLimit: Int = 5
    ) {
        self.format = format
        self.layout = layout
        self.customActions = customActions
        self.apps = apps
        self.favourites = favourites
        self.recents = recents
        self.pathFormats = pathFormats
        self.templatesFolder = templatesFolder
        self.showsPlainTextTemplate = showsPlainTextTemplate
        self.showsMarkdownTemplate = showsMarkdownTemplate
        self.showsIcons = showsIcons
        self.renamesNewFiles = renamesNewFiles
        self.approvedRuns = approvedRuns
        self.cutItems = cutItems
        self.recentLimit = recentLimit
    }

    /// Fixes anything an older version, a hand edit or a removed action left behind.
    public mutating func normalize() {
        layout.normalize(customActionIDs: Set(customActions.map(\.id)))
        for known in AppChoice.known where !apps.contains(where: { $0.id == known.id }) { apps.append(known) }
        for format in PathFormat.allCases where !pathFormats.contains(where: { $0.format == format }) {
            pathFormats.append(PathFormatChoice(format: format, isEnabled: false))
        }
        var seenFormats = Set<PathFormat>()
        pathFormats = pathFormats.filter { seenFormats.insert($0.format).inserted }
        recentLimit = max(0, min(recentLimit, 10))
        if recents.count > recentLimit { recents = Array(recents.prefix(recentLimit)) }
        let validIDs = Set(customActions.map { $0.id.uuidString })
        approvedRuns = approvedRuns.filter { validIDs.contains($0.key) }
    }

    /// Puts a destination at the top of the recents.
    public mutating func noteRecent(_ folder: FolderTarget) {
        recents.removeAll { $0.path == folder.path }
        recents.insert(folder, at: 0)
        if recents.count > recentLimit { recents = Array(recents.prefix(recentLimit)) }
    }

    public func customAction(_ id: UUID) -> CustomAction? { customActions.first { $0.id == id } }

    public func isApproved(_ action: CustomAction) -> Bool {
        approvedRuns[action.id.uuidString] == action.fingerprint
    }
}

public struct PathFormatChoice: Codable, Hashable, Sendable, Identifiable {
    public var format: PathFormat
    public var isEnabled: Bool
    public var id: PathFormat { format }

    public init(format: PathFormat, isEnabled: Bool) {
        self.format = format
        self.isEnabled = isEnabled
    }
}
