import Foundation
import Testing
@testable import RightHandCore

@Suite("Copy Path formats")
struct PathFormatterTests {
    let home = "/Users/sam"
    let file = PathItem(path: "/Users/sam/Documents/Plan v2's.txt", isFolder: false)
    let folder = PathItem(path: "/Users/sam/Projects/", isFolder: true)

    @Test func posixKeepsThePathAndDropsTrailingSlash() {
        #expect(PathFormatter.string(for: file, as: .posix, home: home) == "/Users/sam/Documents/Plan v2's.txt")
        #expect(PathFormatter.string(for: folder, as: .posix, home: home) == "/Users/sam/Projects")
        #expect(PathFormatter.string(for: PathItem(path: "/", isFolder: true), as: .posix, home: home) == "/")
    }

    @Test func tildeOnlyReplacesTheWholeHomeFolder() {
        #expect(PathFormatter.string(for: file, as: .tilde, home: home) == "~/Documents/Plan v2's.txt")
        #expect(PathFormatter.string(for: PathItem(path: "/Users/sam", isFolder: true), as: .tilde, home: home) == "~")
        // A sibling whose name starts with the home folder's name is not inside it.
        #expect(PathFormatter.string(for: PathItem(path: "/Users/samantha/a", isFolder: false), as: .tilde, home: home) == "/Users/samantha/a")
    }

    @Test func fileURLsArePercentEncodedAndFoldersEndInSlash() {
        #expect(PathFormatter.string(for: file, as: .fileURL, home: home) == "file:///Users/sam/Documents/Plan%20v2's.txt")
        #expect(PathFormatter.string(for: folder, as: .fileURL, home: home) == "file:///Users/sam/Projects/")
    }

    @Test func shellEscapingSurvivesQuotesAndSpaces() {
        #expect(PathFormatter.shellQuoted("/usr/local/bin") == "/usr/local/bin")
        #expect(PathFormatter.shellQuoted("/a b") == "'/a b'")
        #expect(PathFormatter.string(for: file, as: .shellEscaped, home: home) == "'/Users/sam/Documents/Plan v2'\\''s.txt'")
        #expect(PathFormatter.shellQuoted("") == "''")
        #expect(PathFormatter.shellQuoted("$HOME") == "'$HOME'")
    }

    @Test func shellEscapedRoundTripsThroughARealShell() throws {
        let weird = "/tmp/a b/it's \"quoted\" $x `y` \\z ✓"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", "-c", "printf %s " + PathFormatter.shellQuoted(weird)]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(output == weird)
    }

    @Test func severalItemsJoinPerForm() {
        let items = [file, folder]
        #expect(PathFormatter.format(items, as: .name, home: home) == "Plan v2's.txt\nProjects")
        #expect(PathFormatter.format(items, as: .shellEscaped, home: home) == "'/Users/sam/Documents/Plan v2'\\''s.txt' /Users/sam/Projects")
    }
}

@Suite("Menu layout editing")
struct MenuLayoutTests {
    func ids(_ layout: MenuLayout) -> [String] {
        layout.entries.map { entry in
            switch entry.kind {
            case let .command(c): c.rawValue
            case .divider: "—"
            case let .group(name): "[\(name): " + entry.children.compactMap { $0.command?.rawValue }.joined(separator: ",") + "]"
            case .custom: "custom"
            }
        }
    }

    func id(_ layout: MenuLayout, _ command: Command) -> UUID {
        layout.flattened.first { $0.command == command }!.id
    }

    @Test func standardLayoutHasEveryCommandOnce() {
        let commands = MenuLayout.standard.flattened.compactMap(\.command)
        #expect(Set(commands) == Set(Command.allCases))
        #expect(commands.count == Command.allCases.count)
    }

    @Test func moveDownAndUpAtTopLevel() {
        var layout = MenuLayout(entries: [.command(.cut), .command(.paste), .command(.makeSymlink)])
        do { let changed = layout.move(id(layout, .cut), toParent: nil, at: 3); #expect(changed) }
        #expect(ids(layout) == ["paste", "makeSymlink", "cut"])
        do { let changed = layout.move(id(layout, .cut), toParent: nil, at: 0); #expect(changed) }
        #expect(ids(layout) == ["cut", "paste", "makeSymlink"])
        // Dropping an entry where it already is changes nothing.
        do { let changed = layout.move(id(layout, .paste), toParent: nil, at: 1); #expect(!changed) }
        do { let changed = layout.move(id(layout, .paste), toParent: nil, at: 2); #expect(!changed) }
    }

    @Test func moveIntoAndOutOfAGroup() {
        var layout = MenuLayout(entries: [.command(.cut), .group("More", [.command(.copySHA256)])])
        let group = layout.entries[1].id
        do { let changed = layout.move(id(layout, .cut), toParent: group, at: 1); #expect(changed) }
        #expect(ids(layout) == ["[More: copySHA256,cut]"])
        #expect(layout.parent(of: id(layout, .cut)) == group)
        do { let changed = layout.move(id(layout, .copySHA256), toParent: nil, at: 0); #expect(changed) }
        #expect(ids(layout) == ["copySHA256", "[More: cut]"])
    }

    @Test func groupsCannotNest() {
        var layout = MenuLayout(entries: [.group("A", []), .group("B", [])])
        do { let changed = layout.move(layout.entries[0].id, toParent: layout.entries[1].id, at: 0); #expect(!changed) }
    }

    @Test func nudgeStepsIntoAndOutOfGroups() {
        var layout = MenuLayout(entries: [.command(.cut), .group("More", [.command(.copySHA256)]), .command(.paste)])
        let cut = id(layout, .cut)
        do { let changed = layout.nudge(cut, by: 1); #expect(changed) }
        #expect(ids(layout) == ["[More: cut,copySHA256]", "paste"])
        do { let changed = layout.nudge(cut, by: -1); #expect(changed) }
        #expect(ids(layout) == ["cut", "[More: copySHA256]", "paste"])
        let paste = id(layout, .paste)
        do { let changed = layout.nudge(paste, by: -1); #expect(changed) }
        #expect(ids(layout) == ["cut", "[More: copySHA256,paste]"])
        do { let changed = layout.nudge(paste, by: 1); #expect(changed) }
        #expect(ids(layout) == ["cut", "[More: copySHA256]", "paste"])
        do { let changed = layout.nudge(paste, by: 1); #expect(!changed) }
    }

    @Test func groupAndUngroupKeepOrderAndPlace() {
        var layout = MenuLayout(entries: [.command(.newFile), .command(.cut), .command(.paste), .command(.makeSymlink)])
        let ids2 = [id(layout, .paste), id(layout, .cut)]
        let group = layout.group(ids2, name: "Clipboard")
        #expect(group != nil)
        #expect(ids(layout) == ["newFile", "[Clipboard: cut,paste]", "makeSymlink"])
        layout.ungroup(group!)
        #expect(ids(layout) == ["newFile", "cut", "paste", "makeSymlink"])
    }

    @Test func contextsAreLimitedToWhatACommandAllows() {
        var layout = MenuLayout(entries: [.command(.copySHA256)])
        layout.setContexts(layout.entries[0].id, .all)
        #expect(layout.entries[0].contexts == .files)
    }

    @Test func normalizeRepairsAnOddLayout() {
        let custom = UUID()
        let gone = UUID()
        var layout = MenuLayout(entries: [
            .command(.cut), .command(.cut),
            MenuEntry(kind: .custom(gone)),
            .group("Outer", [.group("Inner", [.command(.paste)])]),
        ])
        layout.normalize(customActionIDs: [custom])
        let commands = layout.flattened.compactMap(\.command)
        #expect(commands.filter { $0 == .cut }.count == 1)
        #expect(Set(commands) == Set(Command.allCases))
        #expect(layout.flattened.contains { $0.customID == custom })
        #expect(!layout.flattened.contains { $0.customID == gone })
        // The inner group's child moved up into the outer group.
        #expect(layout.entries.first { $0.groupName == "Outer" }?.children.first?.command == .paste)
        // Commands this layout didn't have are added hidden.
        #expect(layout.flattened.first { $0.command == .newFile }?.isHidden == true)
    }

    @Test func layoutSurvivesJSON() throws {
        let layout = MenuLayout.standard
        let data = try JSONCoding.encoder.encode(layout)
        #expect(try JSONCoding.decoder.decode(MenuLayout.self, from: data) == layout)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"background\""))
    }
}
