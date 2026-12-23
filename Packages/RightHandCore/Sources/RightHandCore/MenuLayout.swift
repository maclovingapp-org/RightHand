import Foundation

/// One entry of the RightHand menu: a built-in command, a custom action, a group (a submenu of its own), or a
/// divider. On the roll, entries are tools in pockets, groups are pouches and dividers are seams.
public struct MenuEntry: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: Codable, Hashable, Sendable {
        case command(Command)
        case custom(UUID)
        case group(name: String)
        case divider
    }

    public var id: UUID
    public var kind: Kind
    public var isHidden: Bool
    public var contexts: ContextSet
    /// Only groups have children. Groups are one level deep.
    public var children: [MenuEntry]

    public init(id: UUID = UUID(), kind: Kind, isHidden: Bool = false, contexts: ContextSet = .all, children: [MenuEntry] = []) {
        self.id = id
        self.kind = kind
        self.isHidden = isHidden
        self.contexts = contexts
        self.children = children
    }

    public static func command(_ command: Command, hidden: Bool = false) -> MenuEntry {
        MenuEntry(kind: .command(command), isHidden: hidden, contexts: command.defaultContexts)
    }

    public static func group(_ name: String, contexts: ContextSet = .all, _ children: [MenuEntry]) -> MenuEntry {
        MenuEntry(kind: .group(name: name), contexts: contexts, children: children)
    }

    public static func divider() -> MenuEntry { MenuEntry(kind: .divider) }

    public var isGroup: Bool { if case .group = kind { true } else { false } }
    public var isDivider: Bool { if case .divider = kind { true } else { false } }
    public var command: Command? { if case let .command(command) = kind { command } else { nil } }
    public var customID: UUID? { if case let .custom(id) = kind { id } else { nil } }
    public var groupName: String? { if case let .group(name) = kind { name } else { nil } }

    /// The contexts this entry can ever use (a command's own limits; everything for the rest).
    public var possibleContexts: ContextSet { command?.possibleContexts ?? .all }
}

/// The ordered menu, with editing operations. Everything the editor does to the roll goes through here, so it
/// can be tested and undone as a whole value.
public struct MenuLayout: Codable, Hashable, Sendable {
    public var entries: [MenuEntry]

    public init(entries: [MenuEntry]) { self.entries = entries }

    /// The menu a new person starts with.
    public static var standard: MenuLayout {
        MenuLayout(entries: [
            .command(.newFile),
            .command(.copyPath),
            .command(.openIn),
            .divider(),
            .command(.moveTo),
            .command(.copyTo),
            .command(.cut),
            .command(.paste),
            .command(.newFolderWithSelection),
            .command(.makeSymlink),
            .divider(),
            .group("More", [.command(.copySHA256), .command(.toggleHiddenFiles)]),
            .command(.openSettings),
        ])
    }

    // MARK: Looking things up

    /// Every entry, groups and their children, in menu order.
    public var flattened: [MenuEntry] {
        entries.flatMap { [$0] + $0.children }
    }

    public func entry(_ id: UUID) -> MenuEntry? { flattened.first { $0.id == id } }

    /// The group holding an entry, or nil when it sits at the top level (or doesn't exist).
    public func parent(of id: UUID) -> UUID? {
        entries.first { $0.children.contains { $0.id == id } }?.id
    }

    /// Where an entry sits: its parent group (nil for the top level) and its index there.
    public func position(of id: UUID) -> (parent: UUID?, index: Int)? {
        if let index = entries.firstIndex(where: { $0.id == id }) { return (nil, index) }
        for group in entries {
            if let index = group.children.firstIndex(where: { $0.id == id }) { return (group.id, index) }
        }
        return nil
    }

    // MARK: Editing

    /// Moves an entry to `index` in `parent` (nil for the top level). Groups can't go inside groups.
    /// `index` counts positions in the destination before the move. Returns false when nothing changed.
    @discardableResult
    public mutating func move(_ id: UUID, toParent parent: UUID?, at index: Int) -> Bool {
        guard let from = position(of: id), let moving = entry(id) else { return false }
        if parent != nil, moving.isGroup { return false }
        if let parent, entries.first(where: { $0.id == parent })?.isGroup != true { return false }
        var target = index
        if from.parent == parent, from.index < index { target -= 1 }
        if from.parent == parent, from.index == target { return false }
        remove(id)
        if let parent, let groupIndex = entries.firstIndex(where: { $0.id == parent }) {
            let clamped = max(0, min(target, entries[groupIndex].children.count))
            entries[groupIndex].children.insert(moving, at: clamped)
        } else {
            let clamped = max(0, min(target, entries.count))
            entries.insert(moving, at: clamped)
        }
        return true
    }

    /// Moves an entry one place up or down within its pocket, stepping into or out of groups at the edges the
    /// way a keyboard user expects.
    @discardableResult
    public mutating func nudge(_ id: UUID, by offset: Int) -> Bool {
        guard let pos = position(of: id), let moving = entry(id) else { return false }
        if let parent = pos.parent, let groupIndex = entries.firstIndex(where: { $0.id == parent }) {
            let count = entries[groupIndex].children.count
            let target = pos.index + offset
            if target < 0 { return move(id, toParent: nil, at: groupIndex) }
            if target >= count { return move(id, toParent: nil, at: groupIndex + 1) }
            return move(id, toParent: parent, at: offset > 0 ? target + 1 : target)
        }
        let target = pos.index + offset
        guard target >= 0, target < entries.count else { return false }
        // Stepping onto a group puts a non-group entry inside it, at the near end.
        let neighbour = entries[target]
        if neighbour.isGroup, !moving.isGroup {
            return move(id, toParent: neighbour.id, at: offset > 0 ? 0 : neighbour.children.count)
        }
        return move(id, toParent: nil, at: offset > 0 ? target + 1 : target)
    }

    /// Removes an entry (and, for a group, everything in it). Built-in commands are hidden instead by the editor;
    /// this is for custom actions, dividers and groups.
    @discardableResult
    public mutating func remove(_ id: UUID) -> MenuEntry? {
        if let index = entries.firstIndex(where: { $0.id == id }) { return entries.remove(at: index) }
        for groupIndex in entries.indices {
            if let index = entries[groupIndex].children.firstIndex(where: { $0.id == id }) {
                return entries[groupIndex].children.remove(at: index)
            }
        }
        return nil
    }

    /// Puts the given entries into a new group at the place of the first one. Returns the group's ID.
    @discardableResult
    public mutating func group(_ ids: [UUID], name: String) -> UUID? {
        let ordered = flattened.filter { ids.contains($0.id) && !$0.isGroup }
        guard let first = ordered.first, let firstPosition = position(of: first.id) else { return nil }
        var insertAt = firstPosition.parent.flatMap { parent in entries.firstIndex { $0.id == parent }.map { $0 + 1 } }
            ?? firstPosition.index
        for entry in ordered {
            if let pos = position(of: entry.id), pos.parent == nil, pos.index < insertAt { insertAt -= 1 }
            remove(entry.id)
        }
        let group = MenuEntry.group(name, ordered)
        entries.insert(group, at: max(0, min(insertAt, entries.count)))
        return group.id
    }

    /// Takes everything out of a group, in place, and removes the group.
    public mutating func ungroup(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].isGroup else { return }
        let children = entries[index].children
        entries.remove(at: index)
        entries.insert(contentsOf: children, at: index)
    }

    public mutating func update(_ id: UUID, _ change: (inout MenuEntry) -> Void) {
        if let index = entries.firstIndex(where: { $0.id == id }) {
            change(&entries[index])
            return
        }
        for groupIndex in entries.indices {
            if let index = entries[groupIndex].children.firstIndex(where: { $0.id == id }) {
                change(&entries[groupIndex].children[index])
                return
            }
        }
    }

    public mutating func setHidden(_ id: UUID, _ hidden: Bool) {
        update(id) { $0.isHidden = hidden }
    }

    /// Sets where an entry shows, limited to where it can show.
    public mutating func setContexts(_ id: UUID, _ contexts: ContextSet) {
        update(id) { $0.contexts = contexts.intersection($0.possibleContexts) }
    }

    public mutating func rename(group id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update(id) { entry in if entry.isGroup { entry.kind = .group(name: trimmed) } }
    }

    /// Brings an older or edited layout in line with what this version knows: every built-in command appears
    /// exactly once (missing ones are added, hidden, at the end), custom actions that no longer exist are dropped,
    /// groups inside groups are flattened, and contexts are limited to what each command allows.
    public mutating func normalize(customActionIDs: Set<UUID>) {
        var seenCommands = Set<Command>()
        var seenCustom = Set<UUID>()
        func keep(_ entry: MenuEntry) -> MenuEntry? {
            var entry = entry
            switch entry.kind {
            case let .command(command):
                guard seenCommands.insert(command).inserted else { return nil }
                entry.contexts = entry.contexts.intersection(command.possibleContexts)
            case let .custom(id):
                guard customActionIDs.contains(id), seenCustom.insert(id).inserted else { return nil }
            case .group, .divider:
                break
            }
            return entry
        }
        var result: [MenuEntry] = []
        for entry in entries {
            if entry.isGroup {
                var group = entry
                group.children = entry.children.flatMap { $0.isGroup ? $0.children : [$0] }.compactMap(keep)
                result.append(group)
            } else if let kept = keep(entry) {
                result.append(kept)
            }
        }
        for command in Command.allCases where !seenCommands.contains(command) {
            result.append(.command(command, hidden: true))
        }
        for id in customActionIDs.sorted(by: { $0.uuidString < $1.uuidString }) where !seenCustom.contains(id) {
            result.append(MenuEntry(kind: .custom(id)))
        }
        entries = result
    }
}
