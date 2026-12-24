import Foundation

/// A chosen menu item and the selection it applies to, written by the extension for the host to perform.
public struct ActionRequest: Codable, Hashable, Sendable, Identifiable {
    public static let currentFormat = 1

    public var format: Int
    public var id: UUID
    public var createdAt: Date
    public var payload: ActionPayload
    public var items: [PathItem]
    /// The folder the menu was opened in.
    public var folder: String
    public var isBackground: Bool

    public init(id: UUID = UUID(), createdAt: Date = Date(), payload: ActionPayload, context: SelectionContext) {
        self.format = Self.currentFormat
        self.id = id
        self.createdAt = createdAt
        self.payload = payload
        self.items = context.items
        self.folder = context.folder
        self.isBackground = context.kind == .background
    }

    public var context: SelectionContext {
        SelectionContext(kind: isBackground ? .background : .items, items: items, folder: folder)
    }
}

extension PathItem: Codable {
    enum CodingKeys: String, CodingKey { case path, isFolder }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(path: try container.decode(String.self, forKey: .path),
                  isFolder: try container.decode(Bool.self, forKey: .isFolder))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(isFolder, forKey: .isFolder)
    }
}

/// The folder of waiting requests in the App Group container. The extension writes one file per request and
/// then opens `righthand://perform?id=…`; the host reads it, removes it and performs it.
public struct RequestQueue: Sendable {
    public let folder: URL
    /// Requests older than this are dropped instead of performed, so nothing surprising happens long after
    /// the click (for example when the host was not running and is started much later).
    public static let maximumAge: TimeInterval = 120

    public init(folder: URL) { self.folder = folder }

    public func url(for id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    public func write(_ request: ActionRequest) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONCoding.encoder.encode(request).write(to: url(for: request.id), options: .atomic)
    }

    public enum TakeError: Error, Equatable {
        case missing
        case unreadable
        case tooNew(Int)
        case expired
    }

    /// Reads a request and removes its file. Old, damaged or newer-format requests are removed and reported.
    public func take(_ id: UUID, now: Date = Date()) -> Result<ActionRequest, TakeError> {
        let file = url(for: id)
        guard let data = try? Data(contentsOf: file) else { return .failure(.missing) }
        try? FileManager.default.removeItem(at: file)
        if let format = JSONCoding.format(of: data), format > ActionRequest.currentFormat { return .failure(.tooNew(format)) }
        guard let request = try? JSONCoding.decoder.decode(ActionRequest.self, from: data) else { return .failure(.unreadable) }
        guard abs(now.timeIntervalSince(request.createdAt)) <= Self.maximumAge else { return .failure(.expired) }
        return .success(request)
    }

    /// The IDs of every waiting request, oldest first.
    public func pending() -> [UUID] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .sorted { lhs, rhs in
                let l = (try? lhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let r = (try? rhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return l < r
            }
            .compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }
    }
}

/// Shared JSON settings for every file RightHand writes: sorted keys and ISO dates, so files are stable and
/// readable.
public enum JSONCoding {
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private struct FormatProbe: Decodable { var format: Int }

    /// The `format` number of a RightHand file, if it has one.
    public static func format(of data: Data) -> Int? {
        try? JSONDecoder().decode(FormatProbe.self, from: data).format
    }
}
