import Foundation
import Testing
@testable import RightHandCore

@Suite("Menu resolution")
struct MenuResolverTests {
    let photo = PathItem(path: "/Users/sam/Pictures/beach.HEIC", isFolder: false)
    let png = PathItem(path: "/Users/sam/Pictures/logo.png", isFolder: false)
    let doc = PathItem(path: "/Users/sam/Documents/notes.txt", isFolder: false)
    let folder = PathItem(path: "/Users/sam/Projects", isFolder: true)

    func snapshot(_ settings: RightHandSettings = RightHandSettings(), apps: [ResolvedApp] = [
        ResolvedApp(id: "com.apple.Terminal", name: "Terminal", path: "/System/Applications/Utilities/Terminal.app"),
    ]) -> MenuSnapshot {
        var settings = settings
        settings.normalize()
        return MenuSnapshot(settings: settings, templates: [], apps: apps)
    }

    func titles(_ items: [ResolvedItem]) -> [String] { items.map { $0.isDivider ? "—" : $0.title } }

    @Test func fileMenuHasItemCommandsButNotBackgroundOnes() {
        let menu = MenuResolver.resolve(snapshot(), for: .items([doc], in: "/Users/sam/Documents"))
        let names = titles(menu)
        #expect(names.contains("Copy Path"))
        #expect(names.contains("Move To"))
        #expect(names.contains("Cut"))
        #expect(!names.contains("New File"))
        #expect(!names.contains("Paste 1 Item Here"))
        #expect(!names.contains(Command.openSettings.title))
        #expect(menu.first { $0.title == "More" }?.children.map(titles) == ["Copy SHA-256"])
    }

    @Test func backgroundMenuHasNewFileAndSettings() {
        let names = titles(MenuResolver.resolve(snapshot(), for: .background("/Users/sam")))
        #expect(names.first == "New File")
        #expect(names.contains(Command.openSettings.title))
        #expect(!names.contains("Cut"))
        #expect(!names.contains("Move To"))
    }

    @Test func folderMenuSkipsFileOnlyCommands() {
        let menu = MenuResolver.resolve(snapshot(), for: .items([folder], in: "/Users/sam"))
        let more = menu.first { $0.title == "More" }
        // Copy SHA-256 is files only, and Show or Hide Hidden Files is background only, so "More" is empty and gone.
        #expect(more == nil)
        #expect(titles(menu).contains("New File"))
    }

    @Test func mixedSelectionNeedsBothFilesAndFolders() {
        let context = SelectionContext.items([doc, folder], in: "/Users/sam")
        #expect(context.allows(.items))
        #expect(!context.allows(.files))
        #expect(!context.allows(.folders))
        let names = titles(MenuResolver.resolve(snapshot(), for: context))
        #expect(names.contains("Copy Paths"))
        #expect(!names.contains("Copy SHA-256"))
    }

    @Test func pasteShowsOnlyAfterCut() {
        var settings = RightHandSettings()
        settings.cutItems = ["/a", "/b", "/c"]
        let names = titles(MenuResolver.resolve(snapshot(settings), for: .background("/Users/sam")))
        #expect(names.contains("Paste 3 Items Here"))
    }

    @Test func imageOnlyActionShowsOnlyForImages() {
        var settings = RightHandSettings()
        let action = CustomAction(name: "Shrink", glyph: .image, runner: .script("sips -Z 1024 \"$@\""),
                                  conditions: ActionConditions(contexts: .files, kinds: [.images]))
        settings.customActions = [action]
        let snap = snapshot(settings)
        #expect(titles(MenuResolver.resolve(snap, for: .items([photo], in: "/p"))).contains("Shrink"))
        #expect(titles(MenuResolver.resolve(snap, for: .items([photo, png], in: "/p"))).contains("Shrink"))
        #expect(!titles(MenuResolver.resolve(snap, for: .items([photo, doc], in: "/p"))).contains("Shrink"))
        #expect(!titles(MenuResolver.resolve(snap, for: .items([doc], in: "/p"))).contains("Shrink"))
        #expect(!titles(MenuResolver.resolve(snap, for: .items([folder], in: "/p"))).contains("Shrink"))
        #expect(!titles(MenuResolver.resolve(snap, for: .background("/p"))).contains("Shrink"))
        let item = MenuResolver.resolve(snap, for: .items([photo], in: "/p")).first { $0.title == "Shrink" }
        #expect(item?.payload == .custom(action.id))
    }

    @Test func extensionsAndSingleItemConditions() {
        let conditions = ActionConditions(contexts: .files, kinds: [], extensions: ["log"], allowsMultiple: false)
        let log = PathItem(path: "/var/app.LOG", isFolder: false)
        #expect(MenuResolver.matches(conditions, .items([log], in: "/var")))
        #expect(!MenuResolver.matches(conditions, .items([log, log], in: "/var")))
        #expect(!MenuResolver.matches(conditions, .items([doc], in: "/var")))
        #expect(ActionConditions.cleanExtensions(".PNG, jpg  .jpg\nheic") == ["png", "jpg", "heic"])
    }

    @Test func hiddenEntriesAndStrayDividersDisappear() {
        var settings = RightHandSettings()
        settings.layout = MenuLayout(entries: [.divider(), .command(.cut), .divider(), .divider(), .command(.paste), .divider()])
        settings.layout.setHidden(settings.layout.entries[1].id, true)
        let menu = MenuResolver.resolve(snapshot(settings), for: .items([doc], in: "/d"))
        #expect(!menu.contains { $0.isDivider && menu.first == $0 })
        #expect(menu.last?.isDivider != true)
        #expect(!titles(menu).contains("Cut"))
    }

    @Test func moveToSkipsTheCurrentFolderAndListsRecentsAfterFavourites() {
        var settings = RightHandSettings()
        settings.favourites = [FolderTarget(path: "/Users/sam/Archive", name: "Archive"), FolderTarget(path: "/Users/sam/Documents", name: "Documents")]
        settings.recents = [FolderTarget(path: "/Volumes/Backup", name: "Backup")]
        let menu = MenuResolver.resolve(snapshot(settings), for: .items([doc], in: "/Users/sam/Documents"))
        let move = menu.first { $0.title == "Move To" }?.children ?? []
        #expect(titles(move) == ["Archive", "—", "Recent", "Backup", "—", "Choose…"])
        #expect(move[0].payload == .moveTo(path: "/Users/sam/Archive"))
        #expect(move.last?.payload == .moveToChoose)
    }

    @Test func openInListsResolvedAppsAndHidesWhenThereAreNone() {
        let menu = MenuResolver.resolve(snapshot(), for: .items([folder], in: "/Users/sam"))
        #expect(menu.first { $0.title == "Open In" }?.children?.first?.title == "Terminal")
        let none = MenuResolver.resolve(snapshot(apps: []), for: .items([folder], in: "/Users/sam"))
        #expect(!titles(none).contains("Open In"))
    }

    @Test func workingFolderFollowsTheSelection() {
        #expect(SelectionContext.items([doc], in: "/x").workingFolder == "/Users/sam/Documents")
        #expect(SelectionContext.items([folder], in: "/x").workingFolder == "/Users/sam/Projects")
        #expect(SelectionContext.items([doc, folder], in: "/x").workingFolder == "/x")
        #expect(SelectionContext.background("/y").workingFolder == "/y")
    }

    @Test func snapshotLeavesOutRecentsThatAreFavouritesAndDisabledFormats() {
        var settings = RightHandSettings()
        settings.favourites = [FolderTarget(path: "/a", name: "a")]
        settings.recents = [FolderTarget(path: "/a", name: "a"), FolderTarget(path: "/b", name: "b")]
        settings.pathFormats[1].isEnabled = false
        settings.showsMarkdownTemplate = false
        let snap = MenuSnapshot(settings: settings, templates: [], apps: [])
        #expect(snap.recents.map(\.path) == ["/b"])
        #expect(!snap.pathFormats.contains(settings.pathFormats[1].format))
        #expect(snap.templates == [.plainText])
        // The snapshot never carries the script itself.
        settings.customActions = [CustomAction(name: "Secret", runner: .script("echo hunter2"))]
        let data = try! JSONCoding.encoder.encode(MenuSnapshot(settings: settings, templates: [], apps: []))
        #expect(!String(decoding: data, as: UTF8.self).contains("hunter2"))
    }
}
