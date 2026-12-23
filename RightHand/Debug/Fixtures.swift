#if DEBUG
import Foundation
import RightHandCore

/// Debug-only sample data for tests and screenshots: a throwaway folder in the temporary directory with its own
/// settings, templates and sample files. It never reads or writes the person's real settings or files.
/// Start with `-RightHandFixtures YES`.
enum Fixtures {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "RightHandFixtures") }

    static var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("RightHandFixtures", isDirectory: true)
    }

    static func locationsIfRequested() -> RightHandLocations? {
        guard isRequested else { return nil }
        let locations = RightHandLocations(shared: root.appendingPathComponent("Shared", isDirectory: true),
                                           support: root.appendingPathComponent("Support", isDirectory: true))
        // -RightHandFixturesKeep YES reuses the folder from the last run (to test requests left while quit).
        if !UserDefaults.standard.bool(forKey: "RightHandFixturesKeep") || !FileManager.default.fileExists(atPath: locations.settingsFile.path) {
            build(locations)
        }
        return locations
    }

    /// Writes the sample settings, templates and files (fresh each launch).
    static func build(_ locations: RightHandLocations) {
        let fm = FileManager.default
        try? fm.removeItem(at: root)
        let work = root.appendingPathComponent("Work", isDirectory: true)
        for folder in ["Projects", "Archive", "Clients", "Pictures"] {
            try? fm.createDirectory(at: work.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        fm.createFile(atPath: work.appendingPathComponent("Notes.txt").path, contents: Data("Sample notes\n".utf8))
        try? fm.createDirectory(at: locations.defaultTemplatesFolder, withIntermediateDirectories: true)
        for name in ["Invoice.rtf", "Meeting Notes.md", "Script.sh"] {
            fm.createFile(atPath: locations.defaultTemplatesFolder.appendingPathComponent(name).path, contents: Data("sample\n".utf8))
        }

        var settings = SettingsStore.defaults()
        let resize = CustomAction(name: "Resize to 1600 px", glyph: .image,
                                  runner: .script("for f in \"$@\"; do\n  sips --resampleHeightWidthMax 1600 \"$f\" --out \"${f%.*} 1600.${f##*.}\"\ndone\n"),
                                  conditions: ActionConditions(contexts: .files, kinds: [.images]))
        let zip = CustomAction(name: "Compress to Zip", glyph: .archive, runner: .script("ditto -c -k --keepParent \"$1\" \"$1.zip\"\n"),
                               conditions: ActionConditions(contexts: .items, allowsMultiple: false))
        let pdf = CustomAction(name: "Make PDF", glyph: .document, runner: .shortcut(name: "Make PDF"),
                               conditions: ActionConditions(contexts: .files, kinds: [.images, .text]))
        settings.customActions = [resize, zip, pdf]
        settings.normalize()
        // Put the actions in a pouch of their own, as a person might.
        let ids = settings.layout.flattened.compactMap(\.customID).compactMap { id in settings.layout.flattened.first { $0.customID == id }?.id }
        if let first = ids.first {
            _ = settings.layout.group([first], name: "Images")
            for id in ids.dropFirst() { _ = settings.layout.move(id, toParent: nil, at: settings.layout.entries.count) }
        }
        settings.favourites = [
            FolderTarget(path: work.appendingPathComponent("Archive").path, name: "Archive"),
            FolderTarget(path: work.appendingPathComponent("Clients").path, name: "Clients"),
        ]
        settings.recents = [FolderTarget(path: work.appendingPathComponent("Projects").path, name: "Projects")]
        try? SettingsStore(file: locations.settingsFile).save(settings)
    }
}
#endif
