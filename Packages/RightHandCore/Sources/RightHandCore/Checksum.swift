import CryptoKit
import Foundation

public enum SHA256Hex {
    public static func of(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Streams files through SHA-256 in 1 MB chunks, off the main actor, with progress and cancellation.
public enum Checksum {
    public enum ChecksumError: LocalizedError {
        case unreadable(String)
        case notAFile(String)

        public var errorDescription: String? {
            switch self {
            case let .unreadable(path): "“\((path as NSString).lastPathComponent)” couldn’t be read."
            case let .notAFile(path): "“\((path as NSString).lastPathComponent)” is a folder."
            }
        }
    }

    /// The SHA-256 of one file as lowercase hex. `progress` gets the bytes read so far.
    public static func sha256(of path: String, chunkSize: Int = 1 << 20,
                              progress: @Sendable (Int64) -> Void = { _ in }) async throws -> String {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
            throw ChecksumError.notAFile(path)
        }
        guard let handle = FileHandle(forReadingAtPath: path) else { throw ChecksumError.unreadable(path) }
        defer { try? handle.close() }
        var hasher = SHA256()
        var total: Int64 = 0
        while true {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            total += Int64(chunk.count)
            progress(total)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// What Copy SHA-256 puts on the clipboard: the bare checksum for one file, or `shasum`-style lines
    /// ("<checksum>  <name>") for several.
    public static func clipboardText(_ results: [(path: String, checksum: String)]) -> String {
        if results.count == 1 { return results[0].checksum }
        return results.map { "\($0.checksum)  \(($0.path as NSString).lastPathComponent)" }.joined(separator: "\n")
    }
}
