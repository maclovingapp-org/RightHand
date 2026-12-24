import Foundation

/// Loads and saves RightHand's settings file: atomic writes, damaged files set aside (never silently
/// discarded), and files from a newer RightHand refused rather than overwritten.
public struct SettingsStore: Sendable {
    public let file: URL

    public init(file: URL) { self.file = file }

    public enum LoadResult: Equatable, Sendable {
        /// No file yet: a first run.
        case fresh(RightHandSettings)
        case loaded(RightHandSettings)
        /// The file couldn't be read. It was moved to `setAside` and defaults are used.
        case damaged(RightHandSettings, setAside: URL)
        /// Written by a newer RightHand. Defaults are used, and the file must not be overwritten.
        case tooNew(RightHandSettings, format: Int)

        public var settings: RightHandSettings {
            switch self {
            case let .fresh(s), let .loaded(s), let .damaged(s, _), let .tooNew(s, _): s
            }
        }
    }

    public func load(now: Date = Date()) -> LoadResult {
        guard let data = try? Data(contentsOf: file) else {
            // Only a missing file is a first run. One that is there but can't be read must not be written over.
            return FileOperations.exists(file.path) ? setAside(now: now) : .fresh(Self.defaults())
        }
        if let format = JSONCoding.format(of: data), format > RightHandSettings.currentFormat {
            return .tooNew(Self.defaults(), format: format)
        }
        do {
            var settings = try JSONCoding.decoder.decode(RightHandSettings.self, from: data)
            settings.normalize()
            return .loaded(settings)
        } catch {
            return setAside(now: now)
        }
    }

    private func setAside(now: Date) -> LoadResult {
        let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")
        let aside = file.deletingLastPathComponent()
            .appendingPathComponent("Settings (damaged \(stamp)).json")
        try? FileManager.default.moveItem(at: file, to: aside)
        return .damaged(Self.defaults(), setAside: aside)
    }

    public func save(_ settings: RightHandSettings) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONCoding.encoder.encode(settings).write(to: file, options: .atomic)
    }

    public static func defaults() -> RightHandSettings {
        var settings = RightHandSettings()
        settings.normalize()
        return settings
    }
}

/// Writes and reads the menu snapshot in the App Group container.
public struct SnapshotStore: Sendable {
    public let file: URL

    public init(file: URL) { self.file = file }

    public func write(_ snapshot: MenuSnapshot) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONCoding.encoder.encode(snapshot)
        // Skip identical writes, so the extension isn't woken for nothing.
        if let existing = try? Data(contentsOf: file), existing == data { return }
        try data.write(to: file, options: .atomic)
    }

    /// The snapshot, or nil when it is missing, damaged or newer than this build understands.
    public func read() -> MenuSnapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        if let format = JSONCoding.format(of: data), format > MenuSnapshot.currentFormat { return nil }
        return try? JSONCoding.decoder.decode(MenuSnapshot.self, from: data)
    }
}
