import Foundation

/// An app that "Open In" can open a folder with.
public struct AppChoice: Codable, Identifiable, Hashable, Sendable {
    /// The bundle identifier for known apps, or the app's path for apps the person added.
    public var id: String
    public var name: String
    public var bundleID: String?
    /// Set for apps the person added by choosing them.
    public var path: String?
    public var isEnabled: Bool

    public init(id: String, name: String, bundleID: String?, path: String? = nil, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.path = path
        self.isEnabled = isEnabled
    }

    public var isBuiltIn: Bool { path == nil }

    /// Terminals and editors RightHand knows about. They show in the menu when installed.
    public static let known: [AppChoice] = [
        AppChoice(id: "com.apple.Terminal", name: "Terminal", bundleID: "com.apple.Terminal"),
        AppChoice(id: "com.googlecode.iterm2", name: "iTerm", bundleID: "com.googlecode.iterm2"),
        AppChoice(id: "com.mitchellh.ghostty", name: "Ghostty", bundleID: "com.mitchellh.ghostty"),
        AppChoice(id: "dev.warp.Warp-Stable", name: "Warp", bundleID: "dev.warp.Warp-Stable"),
        AppChoice(id: "com.microsoft.VSCode", name: "VS Code", bundleID: "com.microsoft.VSCode"),
        AppChoice(id: "com.apple.dt.Xcode", name: "Xcode", bundleID: "com.apple.dt.Xcode"),
    ]

    /// How RightHand hands a folder to this app.
    public var openMethod: OpenMethod {
        switch bundleID {
        case "dev.warp.Warp-Stable": .warpURL
        default: .openWithApp
        }
    }

    public enum OpenMethod: Sendable {
        /// `NSWorkspace.open([folder], withApplicationAt:)`
        case openWithApp
        /// Warp opens folders through its `warp://action/new_window?path=` link.
        case warpURL
    }
}

/// An installed app as the menu sees it: resolved by the host, so the extension never looks anything up.
public struct ResolvedApp: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var path: String

    public init(id: String, name: String, path: String) {
        self.id = id
        self.name = name
        self.path = path
    }
}

/// A folder in Move To and Copy To.
public struct FolderTarget: Codable, Identifiable, Hashable, Sendable {
    public var path: String
    /// The name shown in the menu (the folder's name unless the person renamed it).
    public var name: String
    public var id: String { path }

    public init(path: String, name: String? = nil) {
        self.path = PathFormatter.normalized(path)
        self.name = name ?? FileManager.default.displayName(atPath: path)
    }
}

/// A template for New File. The two built-ins create empty files; the rest are copies of files in the
/// Templates folder.
public struct TemplateInfo: Codable, Identifiable, Hashable, Sendable {
    public enum Source: Codable, Hashable, Sendable {
        case empty(fileExtension: String)
        case file(path: String)
    }

    public var id: String
    public var title: String
    /// The name the new file gets before it is made unique ("untitled.txt", "Invoice.docx").
    public var fileName: String
    public var source: Source

    public init(id: String, title: String, fileName: String, source: Source) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.source = source
    }

    public static let plainText = TemplateInfo(id: "builtin.txt", title: "Text File", fileName: "untitled.txt",
                                               source: .empty(fileExtension: "txt"))
    public static let markdown = TemplateInfo(id: "builtin.md", title: "Markdown File", fileName: "untitled.md",
                                              source: .empty(fileExtension: "md"))

    /// Templates from the files in a folder (hidden files skipped), sorted by name.
    public static func scan(folder: URL, fileManager: FileManager = .default) -> [TemplateInfo] {
        guard let names = try? fileManager.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { name in
                let path = folder.appendingPathComponent(name).path
                let title = (name as NSString).deletingPathExtension
                return TemplateInfo(id: "file:" + path, title: title.isEmpty ? name : title, fileName: name, source: .file(path: path))
            }
    }
}
