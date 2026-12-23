import Foundation

/// Where a menu entry may appear: on files, on folders, or on a folder's background (the empty space in a
/// window, or the toolbar button with nothing selected).
public struct ContextSet: OptionSet, Hashable, Sendable, Codable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let files = ContextSet(rawValue: 1 << 0)
    public static let folders = ContextSet(rawValue: 1 << 1)
    public static let background = ContextSet(rawValue: 1 << 2)
    public static let all: ContextSet = [.files, .folders, .background]
    public static let items: ContextSet = [.files, .folders]

    // Stored as readable names so the settings file stays easy to inspect.
    private static let names: [(ContextSet, String)] = [(.files, "files"), (.folders, "folders"), (.background, "background")]

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let values = try container.decode([String].self)
        var set: ContextSet = []
        for (option, name) in Self.names where values.contains(name) { set.insert(option) }
        self = set
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.names.filter { contains($0.0) }.map(\.1))
    }
}

/// RightHand's built-in commands. Each is one tool on the roll.
public enum Command: String, CaseIterable, Codable, Sendable, Hashable {
    case newFile
    case copyPath
    case openIn
    case moveTo
    case copyTo
    case cut
    case paste
    case newFolderWithSelection
    case makeSymlink
    case copySHA256
    case toggleHiddenFiles
    case openSettings

    /// The title in Finder's menu and on the roll.
    public var title: String {
        switch self {
        case .newFile: "New File"
        case .copyPath: "Copy Path"
        case .openIn: "Open In"
        case .moveTo: "Move To"
        case .copyTo: "Copy To"
        case .cut: "Cut"
        case .paste: "Paste Here"
        case .newFolderWithSelection: "New Folder with Selection"
        case .makeSymlink: "Make Symbolic Link"
        case .copySHA256: "Copy SHA-256"
        case .toggleHiddenFiles: "Show or Hide Hidden Files"
        case .openSettings: "RightHand Settings…"
        }
    }

    /// One plain sentence for the editor.
    public var summary: String {
        switch self {
        case .newFile: "Creates a file from a template and selects it for renaming."
        case .copyPath: "Copies the path of the selection in the form you pick."
        case .openIn: "Opens the folder in a terminal or editor."
        case .moveTo: "Moves the selection to a favourite or recent folder."
        case .copyTo: "Copies the selection to a favourite or recent folder."
        case .cut: "Marks the selection to be moved with Paste Here."
        case .paste: "Moves the cut items into this folder. Shows only after Cut."
        case .newFolderWithSelection: "Puts the selected items into a new folder."
        case .makeSymlink: "Makes a symbolic link next to each selected item."
        case .copySHA256: "Copies the SHA-256 checksum of each selected file."
        case .toggleHiddenFiles: "Shows or hides hidden files in Finder."
        case .openSettings: "Opens RightHand to edit this menu."
        }
    }

    /// Where the command makes sense at all. The editor never offers other contexts.
    public var possibleContexts: ContextSet {
        switch self {
        case .newFile: .all
        case .copyPath: .all
        case .openIn: .all
        case .moveTo, .copyTo, .cut: .items
        case .paste: [.folders, .background]
        case .newFolderWithSelection, .makeSymlink: .items
        case .copySHA256: .files
        case .toggleHiddenFiles: .all
        case .openSettings: .all
        }
    }

    /// Where it shows by default.
    public var defaultContexts: ContextSet {
        switch self {
        case .newFile: [.folders, .background]
        case .copyPath: .all
        case .openIn: .all
        case .moveTo, .copyTo, .cut: .items
        case .paste: [.folders, .background]
        case .newFolderWithSelection, .makeSymlink: .items
        case .copySHA256: .files
        case .toggleHiddenFiles: .background
        case .openSettings: .background
        }
    }

    /// Commands that open a submenu of choices.
    public var hasSubmenu: Bool {
        switch self {
        case .newFile, .copyPath, .openIn, .moveTo, .copyTo: true
        default: false
        }
    }

    /// The glyph drawn for the command.
    public var glyph: GlyphName {
        switch self {
        case .newFile: .newFile
        case .copyPath: .tape
        case .openIn: .prompt
        case .moveTo: .moveTo
        case .copyTo: .copyTo
        case .cut: .scissors
        case .paste: .clipboard
        case .newFolderWithSelection: .folderPlus
        case .makeSymlink: .link
        case .copySHA256: .hash
        case .toggleHiddenFiles: .eye
        case .openSettings: .roll
        }
    }
}

/// The icons RightHand uses, by role. Each maps to an SF Symbol (`symbolName`), so Finder's menu and RightHand's
/// windows use the system's own icons. The raw values are stored in settings: never rename a case.
public enum GlyphName: String, CaseIterable, Codable, Sendable, Hashable {
    // Commands
    case newFile, tape, prompt, moveTo, copyTo, scissors, clipboard, folderPlus, link, hash, eye, roll
    // Tools a custom action can wear
    case screwdriver, hammer, wrench, pencil, brush, bolt, gear, star, image, document, archive, play, terminal
    // Interface
    case pouch, plus, minus, chevronRight, chevronDown, check, close, grip, warning, info, folder, app, trash, seam
    case magnifier, arrowUp, arrowDown, file, background

    /// Glyphs offered for custom actions.
    public static let actionChoices: [GlyphName] = [
        .screwdriver, .hammer, .wrench, .pencil, .brush, .bolt, .gear, .star,
        .image, .document, .archive, .play, .terminal, .tape, .scissors, .link,
    ]

    /// The SF Symbol drawn for this icon, in menus and in RightHand's windows.
    public var symbolName: String {
        switch self {
        case .newFile: "doc.badge.plus"
        case .tape: "doc.on.doc"
        case .prompt: "apple.terminal"
        case .moveTo: "arrowshape.forward"
        case .copyTo: "plus.rectangle.on.folder"
        case .scissors: "scissors"
        case .clipboard: "clipboard"
        case .folderPlus: "folder.badge.plus"
        case .link: "link"
        case .hash: "number"
        case .eye: "eye"
        case .roll: "contextualmenu.and.cursorarrow"
        case .screwdriver: "screwdriver"
        case .hammer: "hammer"
        case .wrench: "wrench.adjustable"
        case .pencil: "pencil"
        case .brush: "paintbrush"
        case .bolt: "bolt"
        case .gear: "gearshape"
        case .star: "star"
        case .image: "photo"
        case .document: "doc.text"
        case .archive: "archivebox"
        case .play: "play"
        case .terminal: "terminal"
        case .pouch: "rectangle.stack"
        case .plus: "plus"
        case .minus: "minus"
        case .chevronRight: "chevron.right"
        case .chevronDown: "chevron.down"
        case .check: "checkmark"
        case .close: "xmark"
        case .grip: "line.3.horizontal"
        case .warning: "exclamationmark.triangle"
        case .info: "info.circle"
        case .folder: "folder"
        case .app: "app"
        case .trash: "trash"
        case .seam: "minus"
        case .magnifier: "magnifyingglass"
        case .arrowUp: "arrow.up"
        case .arrowDown: "arrow.down"
        case .file: "doc"
        case .background: "macwindow"
        }
    }

    /// A readable name for VoiceOver and the picker.
    public var accessibilityName: String {
        switch self {
        case .newFile: "New file"
        case .tape: "Tape measure"
        case .prompt: "Prompt"
        case .moveTo: "Move"
        case .copyTo: "Copy"
        case .scissors: "Scissors"
        case .clipboard: "Clipboard"
        case .folderPlus: "New folder"
        case .link: "Link"
        case .hash: "Hash"
        case .eye: "Eye"
        case .roll: "RightHand"
        case .screwdriver: "Screwdriver"
        case .hammer: "Hammer"
        case .wrench: "Wrench"
        case .pencil: "Pencil"
        case .brush: "Brush"
        case .bolt: "Bolt"
        case .gear: "Gear"
        case .star: "Star"
        case .image: "Picture"
        case .document: "Document"
        case .archive: "Archive"
        case .play: "Play"
        case .terminal: "Terminal"
        case .pouch: "Submenu"
        case .plus: "Add"
        case .minus: "Remove"
        case .chevronRight: "Opens a submenu"
        case .chevronDown: "Expanded"
        case .check: "Check"
        case .close: "Close"
        case .grip: "Drag handle"
        case .warning: "Warning"
        case .info: "Information"
        case .folder: "Folder"
        case .app: "App"
        case .trash: "Remove"
        case .seam: "Divider"
        case .magnifier: "Search"
        case .arrowUp: "Up"
        case .arrowDown: "Down"
        case .file: "File"
        case .background: "Folder background"
        }
    }
}
