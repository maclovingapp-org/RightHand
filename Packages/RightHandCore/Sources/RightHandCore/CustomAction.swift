import Foundation
import UniformTypeIdentifiers

/// A person's own action: a shell script or a Shortcut that receives the selected paths.
public struct CustomAction: Codable, Identifiable, Hashable, Sendable {
    public enum Runner: Codable, Hashable, Sendable {
        /// Runs with the person's login shell and environment. The selected paths are the arguments ("$@").
        case script(String)
        /// Runs a Shortcut with `shortcuts run`, passing each selected path as input.
        case shortcut(name: String)
    }

    public var id: UUID
    public var name: String
    public var glyph: GlyphName
    public var runner: Runner
    public var conditions: ActionConditions
    /// Seconds before the run is stopped.
    public var timeout: Int

    public init(id: UUID = UUID(), name: String, glyph: GlyphName = .screwdriver, runner: Runner,
                conditions: ActionConditions = ActionConditions(), timeout: Int = 30) {
        self.id = id
        self.name = name
        self.glyph = glyph
        self.runner = runner
        self.conditions = conditions
        self.timeout = timeout
    }

    /// Changes whenever what would run changes, so a changed script is shown again before it runs.
    public var fingerprint: String {
        switch runner {
        case let .script(body): "script:" + SHA256Hex.of(Data(body.utf8))
        case let .shortcut(name): "shortcut:" + SHA256Hex.of(Data(name.utf8))
        }
    }

    public static let timeoutRange = 1...3600
}

/// When a custom action shows in the menu.
public struct ActionConditions: Codable, Hashable, Sendable {
    /// Files, folders, the folder background.
    public var contexts: ContextSet
    /// Kinds of file it accepts. Empty means any file. Folders are governed by `contexts` alone.
    public var kinds: [FileKind]
    /// Extra file name extensions it accepts, lowercased, without the dot (e.g. "heic").
    public var extensions: [String]
    /// Whether it shows when more than one item is selected.
    public var allowsMultiple: Bool

    public init(contexts: ContextSet = .items, kinds: [FileKind] = [], extensions: [String] = [], allowsMultiple: Bool = true) {
        self.contexts = contexts
        self.kinds = kinds
        self.extensions = extensions
        self.allowsMultiple = allowsMultiple
    }

    /// True when any file is accepted.
    public var acceptsAnyFile: Bool { kinds.isEmpty && extensions.isEmpty }

    /// Whether one file (not a folder) with this name is accepted.
    public func accepts(fileNamed name: String) -> Bool {
        if acceptsAnyFile { return true }
        let ext = (name as NSString).pathExtension.lowercased()
        if !ext.isEmpty, extensions.contains(ext) { return true }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return kinds.contains { type.conforms(to: $0.type) }
    }

    /// Normalises typed extensions: lowercased, no dots or spaces, no duplicates.
    public static func cleanExtensions(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

/// Families of file types a custom action can be limited to.
public enum FileKind: String, CaseIterable, Codable, Sendable, Hashable {
    case images, movies, audio, pdf, text, sourceCode, archives

    public var title: String {
        switch self {
        case .images: "Images"
        case .movies: "Movies"
        case .audio: "Audio"
        case .pdf: "PDFs"
        case .text: "Text"
        case .sourceCode: "Code"
        case .archives: "Archives"
        }
    }

    public var type: UTType {
        switch self {
        case .images: .image
        case .movies: .movie
        case .audio: .audio
        case .pdf: .pdf
        case .text: .text
        case .sourceCode: .sourceCode
        case .archives: .archive
        }
    }
}
