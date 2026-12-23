import Foundation
import Observation
import RightHandCore

/// What the editor window is showing and what is selected, plus the editing commands the menu bar and the
/// list share.
@MainActor
@Observable
final class EditorState {
    enum Tab: String, CaseIterable, Identifiable {
        case menu, actions, places, general
        var id: String { rawValue }
        var title: String {
            switch self {
            case .menu: "Menu"
            case .actions: "Actions"
            case .places: "Places"
            case .general: "General"
            }
        }
        /// The SF Symbol beside the section in the sidebar.
        var symbol: String {
            switch self {
            case .menu: "contextualmenu.and.cursorarrow"
            case .actions: "hammer"
            case .places: "folder"
            case .general: "gearshape"
            }
        }
        var key: KeyEquivalentValue {
            switch self {
            case .menu: "1"
            case .actions: "2"
            case .places: "3"
            case .general: "4"
            }
        }
    }

    /// What the live preview pretends was right-clicked.
    enum PreviewContext: String, CaseIterable, Identifiable {
        case file, folder, several, picture, background
        var id: String { rawValue }
        var title: String {
            switch self {
            case .file: "A file"
            case .folder: "A folder"
            case .several: "Several"
            case .picture: "A picture"
            case .background: "Background"
            }
        }

        var selection: SelectionContext {
            let home = NSHomeDirectory()
            let docs = home + "/Documents"
            switch self {
            case .file: return .items([PathItem(path: docs + "/Notes.txt", isFolder: false)], in: docs)
            case .folder: return .items([PathItem(path: docs + "/Projects", isFolder: true)], in: docs)
            case .several: return .items([PathItem(path: docs + "/Notes.txt", isFolder: false), PathItem(path: docs + "/Plan.pdf", isFolder: false)], in: docs)
            case .picture: return .items([PathItem(path: home + "/Pictures/Harbour.jpg", isFolder: false)], in: home + "/Pictures")
            case .background: return .background(docs)
            }
        }
    }

    var tab: Tab = .menu
    var selectedEntry: UUID?
    var selectedAction: UUID?
    var previewContext: PreviewContext = .file

    // MARK: Selection helpers

    func entry(_ model: AppModel) -> MenuEntry? { selectedEntry.flatMap { model.settings.layout.entry($0) } }

    func canEditSelection(_ model: AppModel) -> Bool { tab == .menu && entry(model) != nil && !model.isReadOnly }
    func selectionIsHidden(_ model: AppModel) -> Bool { entry(model)?.isHidden ?? false }
    func selectionIsGroup(_ model: AppModel) -> Bool { canEditSelection(model) && entry(model)?.isGroup == true }
    func canGroupSelection(_ model: AppModel) -> Bool {
        guard canEditSelection(model), let entry = entry(model) else { return false }
        return !entry.isGroup && model.settings.layout.parent(of: entry.id) == nil
    }
    /// Built-in commands are hidden, never removed.
    func canRemoveSelection(_ model: AppModel) -> Bool {
        guard canEditSelection(model), let entry = entry(model) else { return false }
        return entry.command == nil
    }

    // MARK: Editing

    func nudgeSelection(_ offset: Int, model: AppModel) {
        guard let id = selectedEntry else { return }
        model.edit(offset < 0 ? "Move Up" : "Move Down") { _ = $0.layout.nudge(id, by: offset) }
    }

    func toggleHidden(model: AppModel) {
        guard let entry = entry(model) else { return }
        model.edit(entry.isHidden ? "Show in Menu" : "Hide from Menu") {
            if entry.isHidden {
                // Back at the end of the menu, at the top level.
                $0.layout.setHidden(entry.id, false)
                _ = $0.layout.move(entry.id, toParent: nil, at: $0.layout.entries.count)
            } else {
                $0.layout.setHidden(entry.id, true)
            }
        }
    }

    func groupSelection(model: AppModel) {
        guard let id = selectedEntry else { return }
        var newID: UUID?
        model.edit("Put in New Submenu") { newID = $0.layout.group([id], name: "Submenu") }
        if let newID { selectedEntry = newID }
    }

    func ungroupSelection(model: AppModel) {
        guard let id = selectedEntry else { return }
        model.edit("Empty Submenu") { $0.layout.ungroup(id) }
        selectedEntry = nil
    }

    func removeSelection(model: AppModel) {
        guard let entry = entry(model), entry.command == nil else { return }
        if let customID = entry.customID {
            removeAction(customID, model: model)
            return
        }
        model.edit(entry.isGroup ? "Remove Submenu" : "Remove Divider") { settings in
            if entry.isGroup {
                // A submenu's tools go back to the top level; nothing is lost.
                settings.layout.ungroup(entry.id)
            } else {
                settings.layout.remove(entry.id)
            }
        }
        selectedEntry = nil
    }

    func newPouch(model: AppModel) {
        tab = .menu
        let pouch = MenuEntry.group("Submenu", [])
        model.edit("New Submenu") { $0.layout.entries.append(pouch) }
        selectedEntry = pouch.id
    }

    func addDivider(model: AppModel) {
        tab = .menu
        let divider = MenuEntry.divider()
        let index = selectedEntry.flatMap { model.settings.layout.position(of: $0) }.flatMap { $0.parent == nil ? $0.index + 1 : nil }
        model.edit("Add Divider") { $0.layout.entries.insert(divider, at: min(index ?? $0.layout.entries.count, $0.layout.entries.count)) }
        selectedEntry = divider.id
    }

    func newAction(model: AppModel, from template: CustomAction? = nil) {
        tab = .actions
        let action = template ?? CustomAction(name: "New Action", glyph: .screwdriver, runner: .script("# The selected paths are \"$@\".\nfor f in \"$@\"; do\n  echo \"$f\"\ndone\n"))
        model.edit("New Action") { $0.customActions.append(action) }
        selectedAction = action.id
    }

    func removeAction(_ id: UUID, model: AppModel) {
        model.edit("Remove Action") { settings in
            settings.customActions.removeAll { $0.id == id }
        }
        if selectedAction == id { selectedAction = model.settings.customActions.first?.id }
        if selectedEntry.flatMap({ model.settings.layout.entry($0) }) == nil { selectedEntry = nil }
    }
}

typealias KeyEquivalentValue = Character
