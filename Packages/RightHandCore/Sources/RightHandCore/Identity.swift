import Foundation

/// RightHand's name and identifiers in one place. `Config/Base.xcconfig` holds the same values for the build;
/// `IdentityTests` checks that the built Info.plist files agree.
public enum RightHandIdentity {
    public static let name = "RightHand"
    public static let slug = "righthand"
    public static let bundleID = "com.macloving.righthand"
    public static let extensionBundleID = "com.macloving.righthand.findersync"
    /// Team-prefixed, so macOS authorizes it from the code signature (see docs/DECISIONS.md).
    public static let appGroup = "YOURTEAMID.com.macloving.righthand"
    public static let urlScheme = "righthand"
    /// Posted (without a payload) by the host after it publishes a new menu snapshot.
    public static let snapshotChangedNotification = "com.macloving.righthand.snapshotChanged"

    /// `righthand://perform?id=<uuid>`: the extension asks the host to perform a queued request.
    public static func performURL(requestID: UUID) -> URL {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "perform"
        components.queryItems = [URLQueryItem(name: "id", value: requestID.uuidString)]
        return components.url!
    }

    /// `righthand://settings`: opens the menu editor.
    public static let settingsURL = URL(string: "\(urlScheme)://settings")!

    /// Reads the request ID from a `righthand://perform` URL.
    public static func requestID(from url: URL) -> UUID? {
        guard url.scheme == urlScheme, url.host == "perform",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value
        else { return nil }
        return UUID(uuidString: value)
    }
}

/// Where RightHand keeps its files.
public struct RightHandLocations: Sendable {
    /// The App Group container shared with the Finder extension.
    public let shared: URL
    /// The host's own support folder (settings, templates).
    public let support: URL

    public init(shared: URL, support: URL) {
        self.shared = shared
        self.support = support
    }

    /// The menu snapshot the extension builds its menus from.
    public var snapshotFolder: URL { shared.appendingPathComponent("Menu", isDirectory: true) }
    public var snapshotFile: URL { snapshotFolder.appendingPathComponent("menu-snapshot.json") }
    /// Requests from the extension waiting for the host.
    public var requestsFolder: URL { shared.appendingPathComponent("Requests", isDirectory: true) }
    public var settingsFile: URL { support.appendingPathComponent("Settings.json") }
    public var defaultTemplatesFolder: URL { support.appendingPathComponent("Templates", isDirectory: true) }

    /// The real locations: the App Group container and ~/Library/Application Support/RightHand.
    public static func standard(fileManager: FileManager = .default) -> RightHandLocations? {
        guard let shared = fileManager.containerURL(forSecurityApplicationGroupIdentifier: RightHandIdentity.appGroup)
        else { return nil }
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(RightHandIdentity.name, isDirectory: true)
        return RightHandLocations(shared: shared, support: support)
    }
}
