import Foundation
import Testing
@testable import RightHandCore

/// A fresh temporary folder per test, removed afterwards.
final class TempFolder {
    let url: URL
    var path: String { url.path }

    init() {
        let made = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightHandTests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        // The real path (/private/var/…), as a shell's pwd reports it.
        url = URL(fileURLWithPath: realpath(made.path, nil).map { String(cString: $0) } ?? made.path, isDirectory: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func file(_ name: String, _ text: String = "") -> String {
        let path = url.appendingPathComponent(name).path
        try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
        return path
    }

    @discardableResult
    func folder(_ name: String) -> String {
        let path = url.appendingPathComponent(name).path
        try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    func read(_ path: String) -> String? {
        FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
    }

    func contents(_ folder: String? = nil) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder ?? path)) ?? []).sorted()
    }
}

@Suite("Settings and snapshot files")
struct SettingsStoreTests {
    @Test func firstRunGivesDefaults() {
        let temp = TempFolder()
        let store = SettingsStore(file: temp.url.appendingPathComponent("Settings.json"))
        guard case let .fresh(settings) = store.load() else { Issue.record("expected fresh"); return }
        #expect(settings.layout.flattened.compactMap(\.command).count == Command.allCases.count)
    }

    @Test func roundTrip() throws {
        let temp = TempFolder()
        let store = SettingsStore(file: temp.url.appendingPathComponent("Settings.json"))
        var settings = SettingsStore.defaults()
        settings.customActions = [CustomAction(name: "Zip", runner: .script("zip -r out.zip \"$@\""))]
        settings.normalize()
        settings.favourites = [FolderTarget(path: "/tmp", name: "Temp")]
        try store.save(settings)
        #expect(store.load() == .loaded(settings))
    }

    @Test func damagedFileIsSetAsideNotDiscarded() throws {
        let temp = TempFolder()
        let file = temp.url.appendingPathComponent("Settings.json")
        try Data("{ not json".utf8).write(to: file)
        let store = SettingsStore(file: file)
        guard case let .damaged(_, aside) = store.load() else { Issue.record("expected damaged"); return }
        #expect(temp.read(aside.path) == "{ not json")
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func newerFormatIsRefusedAndLeftAlone() throws {
        let temp = TempFolder()
        let file = temp.url.appendingPathComponent("Settings.json")
        let future = #"{"format": 99, "somethingNew": true}"#
        try Data(future.utf8).write(to: file)
        guard case let .tooNew(_, format) = SettingsStore(file: file).load() else { Issue.record("expected tooNew"); return }
        #expect(format == 99)
        #expect(temp.read(file.path) == future)
    }

    @Test func snapshotSkipsIdenticalWritesAndRefusesNewerFormats() throws {
        let temp = TempFolder()
        let store = SnapshotStore(file: temp.url.appendingPathComponent("Menu/menu-snapshot.json"))
        let snapshot = MenuSnapshot(settings: SettingsStore.defaults(), templates: [], apps: [])
        try store.write(snapshot)
        let first = try FileManager.default.attributesOfItem(atPath: store.file.path)[.modificationDate] as? Date
        Thread.sleep(forTimeInterval: 0.05)
        try store.write(snapshot)
        let second = try FileManager.default.attributesOfItem(atPath: store.file.path)[.modificationDate] as? Date
        #expect(first == second)
        #expect(store.read() == snapshot)
        try Data(#"{"format": 2}"#.utf8).write(to: store.file)
        #expect(store.read() == nil)
    }
}

@Suite("Requests from the extension")
struct RequestQueueTests {
    @Test func writeThenTakeOnce() throws {
        let temp = TempFolder()
        let queue = RequestQueue(folder: temp.url.appendingPathComponent("Requests"))
        let context = SelectionContext.items([PathItem(path: "/a b/c.txt", isFolder: false)], in: "/a b")
        let request = ActionRequest(payload: .copyTo(path: "/dest"), context: context)
        try queue.write(request)
        #expect(queue.pending() == [request.id])
        let taken = queue.take(request.id)
        #expect(try taken.get().payload == .copyTo(path: "/dest"))
        #expect(try taken.get().context == context)
        #expect(queue.take(request.id) == .failure(.missing))
        #expect(queue.pending().isEmpty)
    }

    @Test func oldRequestsAreDroppedNotPerformed() throws {
        let temp = TempFolder()
        let queue = RequestQueue(folder: temp.url)
        let request = ActionRequest(createdAt: Date(timeIntervalSinceNow: -600), payload: .cut, context: .background("/"))
        try queue.write(request)
        #expect(queue.take(request.id) == .failure(.expired))
        #expect(queue.pending().isEmpty)
    }

    @Test func damagedAndNewerRequestsAreRejected() throws {
        let temp = TempFolder()
        let queue = RequestQueue(folder: temp.url)
        let broken = UUID()
        try Data("nope".utf8).write(to: queue.url(for: broken))
        #expect(queue.take(broken) == .failure(.unreadable))
        let future = UUID()
        try Data(#"{"format": 7}"#.utf8).write(to: queue.url(for: future))
        #expect(queue.take(future) == .failure(.tooNew(7)))
    }

    @Test func performURLRoundTrips() {
        let id = UUID()
        let url = RightHandIdentity.performURL(requestID: id)
        #expect(url.absoluteString == "righthand://perform?id=\(id.uuidString)")
        #expect(RightHandIdentity.requestID(from: url) == id)
        #expect(RightHandIdentity.requestID(from: URL(string: "righthand://perform?id=nope")!) == nil)
        #expect(RightHandIdentity.requestID(from: URL(string: "other://perform?id=\(id.uuidString)")!) == nil)
    }
}
