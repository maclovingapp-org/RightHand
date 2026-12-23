import RightHandCore
import SwiftUI
import UniformTypeIdentifiers

/// The menu editor: the menu's items in Finder's order on the left, the selected item and the live preview in
/// the inspector on the right.
struct MenuTab: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        VStack(spacing: 0) {
            TopBar {
                BarTitle(title: "Menu", subtitle: "Top to bottom, as Finder shows it")
                Spacer(minLength: Space.s)
                BarGroup {
                    Button { editor.nudgeSelection(-1, model: model) } label: { Label("Move Up", systemImage: "arrow.up") }
                        .help("Move Up (⌥⌘↑)")
                    Button { editor.nudgeSelection(1, model: model) } label: { Label("Move Down", systemImage: "arrow.down") }
                        .help("Move Down (⌥⌘↓)")
                }
                .buttonStyle(BarButtonStyle())
                .disabled(!editor.canEditSelection(model))
                BarGroup {
                    Button { editor.newPouch(model: model) } label: { Label("New Submenu", systemImage: "rectangle.stack.badge.plus") }
                        .help("New Submenu (⇧⌘N)")
                    Button { editor.addDivider(model: model) } label: { Label("Add Divider", systemImage: "minus") }
                        .help("Add Divider")
                    Button { editor.newAction(model: model) } label: { Label("New Action", systemImage: "hammer") }
                        .help("New Action (⌘N)")
                }
                .buttonStyle(BarButtonStyle())
                .disabled(model.isReadOnly)
            }
            HStack(alignment: .top, spacing: Metrics.containerMargin) {
                ToolList(model: model, editor: editor)
                    .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                MenuInspector(model: model, editor: editor)
                    .frame(width: Metrics.inspectorWidth)
                    .frame(maxHeight: .infinity)
            }
            .padding([.trailing, .bottom], Metrics.containerMargin)
        }
    }
}

// MARK: - The list

/// The menu's items in order. Submenus hold several items; dividers are lines; hidden items wait below the menu.
struct ToolList: View {
    let model: AppModel
    @Bindable var editor: EditorState
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: MenuLayout { model.settings.layout }
    private var visible: [MenuEntry] { layout.entries.filter { !$0.isHidden } }
    private var hidden: [MenuEntry] { layout.entries.filter(\.isHidden) + layout.entries.flatMap { $0.children.filter(\.isHidden) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                SectionHeading(title: "In the Menu")
                    .padding(.horizontal, Space.s)
                    .padding(.bottom, Space.xs)
                ForEach(visible) { entry in
                    if entry.isGroup {
                        SubmenuBlock(model: model, editor: editor, group: entry)
                    } else if entry.isDivider {
                        DividerRow(model: model, editor: editor, entry: entry)
                    } else {
                        ToolRow(model: model, editor: editor, entry: entry)
                    }
                }
                EndOfListDrop(model: model, editor: editor)
                HiddenSection(model: model, editor: editor, entries: hidden)
                    .padding(.top, Space.l)
            }
            .padding(.leading, Metrics.barSide - Space.s)
            .padding(.trailing, Space.xs)
            .padding(.bottom, Space.l)
            .animation(Motion.animation(Motion.settle, reduceMotion: reduceMotion), value: layout)
        }
        .scrollIndicators(.automatic)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.upArrow) { step(-1); return .handled }
        .onKeyPress(.downArrow) { step(1); return .handled }
        .onKeyPress(.space) { if editor.entry(model) != nil { editor.toggleHidden(model: model) }; return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Menu items. Use the arrow keys to choose an item, Command-Option-arrows to move it.")
    }

    /// Arrow keys walk the visible items, then the hidden ones.
    private func step(_ offset: Int) {
        let order = visible.flatMap { [$0] + $0.children.filter { !$0.isHidden } } + hidden
        guard !order.isEmpty else { return }
        let current = editor.selectedEntry.flatMap { id in order.firstIndex { $0.id == id } }
        let next = current.map { max(0, min(order.count - 1, $0 + offset)) } ?? 0
        editor.selectedEntry = order[next].id
    }
}

// MARK: - Dragging

/// The payload of a dragged item: its entry ID as text.
enum ToolDrag {
    static func provider(_ id: UUID) -> NSItemProvider { NSItemProvider(object: id.uuidString as NSString) }

    /// Loads the dragged ID and runs `perform` on the main actor.
    static func receive(_ providers: [NSItemProvider], perform: @escaping @MainActor (UUID) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? NSString, let id = UUID(uuidString: text as String) else { return }
            Task { @MainActor in perform(id) }
        }
        return true
    }
}

extension AppModel {
    /// Drops an item before `target` (or at the end of `parent` when target is nil), taking it out of the hidden
    /// items if it was there.
    func drop(_ id: UUID, before target: UUID?, inParent parent: UUID?) {
        guard id != target else { return }
        edit("Move Item") { settings in
            var layout = settings.layout
            guard let moving = layout.entry(id) else { return }
            if parent != nil, moving.isGroup { return }
            layout.setHidden(id, false)
            let index: Int
            if let target, let position = layout.position(of: target) {
                index = position.index
            } else if let parent, let group = layout.entries.first(where: { $0.id == parent }) {
                index = group.children.count
            } else {
                index = layout.entries.count
            }
            _ = layout.move(id, toParent: parent, at: index)
            settings.layout = layout
        }
    }

    func hideTool(_ id: UUID) {
        edit("Hide from Menu") { $0.layout.setHidden(id, true) }
    }
}

// MARK: - Rows

/// What an item is called and wears, for any entry.
struct ToolLabel {
    let title: String
    let glyph: GlyphName
    let subtitle: String?

    @MainActor init(_ entry: MenuEntry, model: AppModel) {
        switch entry.kind {
        case let .command(command):
            title = command.title
            glyph = command.glyph
            subtitle = nil
        case let .custom(id):
            let action = model.settings.customAction(id)
            title = action?.name ?? "Missing action"
            glyph = action?.glyph ?? .screwdriver
            subtitle = action.map { action in
                switch action.runner {
                case .script: "Your script"
                case .shortcut: "Your Shortcut"
                }
            }
        case let .group(name):
            title = name
            glyph = .pouch
            subtitle = nil
        case .divider:
            title = "Divider"
            glyph = .seam
            subtitle = nil
        }
    }
}

/// One item: its icon, name, where it shows, and a chevron when it opens a submenu.
struct ToolRow: View {
    let model: AppModel
    @Bindable var editor: EditorState
    let entry: MenuEntry
    var indented = false
    var dimmed = false
    @State private var isHovered = false
    @State private var dropTargeted = false
    @Environment(\.controlActiveState) private var activeState

    private var isSelected: Bool { editor.selectedEntry == entry.id }

    var body: some View {
        let label = ToolLabel(entry, model: model)
        let ink = RowInk(isSelected: isSelected, activeState: activeState)
        HStack(spacing: Space.s) {
            GlyphView(name: label.glyph, size: 13, color: ink.primary)
                .frame(width: Metrics.sidebarIconColumn)
            Text(label.title).type(.body).foregroundStyle(ink.primary).lineLimit(1)
            if let subtitle = label.subtitle {
                Text(subtitle).type(.subheadline).foregroundStyle(ink.secondary).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            ContextMarks(contexts: contexts, possible: entry.possibleContexts, color: ink.secondary)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ink.secondary)
                .opacity(entry.command?.hasSubmenu == true ? 1 : 0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Space.s)
        .frame(height: Metrics.rowHeight)
        .background(RowBackground(isSelected: isSelected, isHovered: isHovered))
        .overlay(alignment: .top) {
            if dropTargeted {
                Capsule().fill(Tone.accent).frame(height: 2).offset(y: -1).accessibilityHidden(true)
            }
        }
        .padding(.leading, indented ? Metrics.childIndent : 0)
        .opacity(dimmed && !isSelected ? 0.6 : 1)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { editor.selectedEntry = entry.id }
        .onDrag { editor.selectedEntry = entry.id; return ToolDrag.provider(entry.id) }
        .onDrop(of: [UTType.text], isTargeted: $dropTargeted) { providers in
            ToolDrag.receive(providers) { id in
                let parent = model.settings.layout.parent(of: entry.id)
                if entry.isHidden { model.hideTool(id) } else { model.drop(id, before: entry.id, inParent: parent) }
                editor.selectedEntry = id
            }
        }
        .contextMenu { ToolContextMenu(model: model, editor: editor, entry: entry) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.title)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { editor.selectedEntry = entry.id }
        .accessibilityAction(named: "Move Up") { editor.selectedEntry = entry.id; editor.nudgeSelection(-1, model: model) }
        .accessibilityAction(named: "Move Down") { editor.selectedEntry = entry.id; editor.nudgeSelection(1, model: model) }
        .accessibilityAction(named: entry.isHidden ? "Show in Menu" : "Hide from Menu") {
            editor.selectedEntry = entry.id; editor.toggleHidden(model: model)
        }
    }

    private var contexts: ContextSet {
        if let id = entry.customID { return model.settings.customAction(id)?.conditions.contexts ?? [] }
        return entry.contexts
    }

    private var accessibilityValue: String {
        var parts: [String] = []
        if entry.isHidden { parts.append("Hidden, not in the menu") }
        let names = [(ContextSet.files, "files"), (.folders, "folders"), (.background, "folder background")]
            .filter { contexts.contains($0.0) }.map(\.1)
        parts.append(names.isEmpty ? "Shows nowhere" : "Shows on " + names.joined(separator: ", "))
        if entry.command?.hasSubmenu == true { parts.append("Opens a submenu") }
        return parts.joined(separator: ". ")
    }
}

/// Three small marks for files, folders and the folder background; the ones that apply are solid.
struct ContextMarks: View {
    let contexts: ContextSet
    let possible: ContextSet
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            mark(.files, on: "doc.fill", off: "doc")
            mark(.folders, on: "folder.fill", off: "folder")
            mark(.background, on: "macwindow", off: "macwindow")
        }
        .accessibilityHidden(true)
    }

    private func mark(_ context: ContextSet, on onSymbol: String, off offSymbol: String) -> some View {
        let on = contexts.contains(context)
        return Image(systemName: on ? onSymbol : offSymbol)
            .font(.system(size: 10))
            .foregroundStyle(color.opacity(on ? 1 : 0.35))
            .frame(width: 14)
            .opacity(possible.contains(context) ? 1 : 0)
    }
}

/// A submenu: its own row, then its items indented under it, with a place to drop more.
struct SubmenuBlock: View {
    let model: AppModel
    @Bindable var editor: EditorState
    let group: MenuEntry
    @State private var isHovered = false
    @State private var headerTargeted = false
    @State private var endTargeted = false
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        let isSelected = editor.selectedEntry == group.id
        let ink = RowInk(isSelected: isSelected, activeState: activeState)
        let children = group.children.filter { !$0.isHidden }
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Space.s) {
                GlyphView(name: .pouch, size: 13, color: ink.primary).frame(width: Metrics.sidebarIconColumn)
                Text(group.groupName ?? "Submenu").type(.body, weight: .medium).foregroundStyle(ink.primary).lineLimit(1)
                Text("Submenu").type(.subheadline).foregroundStyle(ink.secondary)
                Spacer(minLength: Space.s)
                ContextMarks(contexts: group.contexts, possible: .all, color: ink.secondary)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(ink.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Space.s)
            .frame(height: Metrics.rowHeight)
            .background(RowBackground(isSelected: isSelected, isHovered: isHovered))
            .overlay(alignment: .top) {
                if headerTargeted { Capsule().fill(Tone.accent).frame(height: 2).offset(y: -1) }
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture { editor.selectedEntry = group.id }
            .onDrag { editor.selectedEntry = group.id; return ToolDrag.provider(group.id) }
            .onDrop(of: [UTType.text], isTargeted: $headerTargeted) { providers in
                ToolDrag.receive(providers) { id in
                    // Onto the submenu's row: an item goes in at the top; another submenu goes before this one.
                    if model.settings.layout.entry(id)?.isGroup == true {
                        model.drop(id, before: group.id, inParent: nil)
                    } else {
                        model.drop(id, before: children.first?.id, inParent: group.id)
                    }
                    editor.selectedEntry = id
                }
            }
            .contextMenu { ToolContextMenu(model: model, editor: editor, entry: group) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Submenu \(group.groupName ?? "")")
            .accessibilityValue("\(children.count) items")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { editor.selectedEntry = group.id }

            if children.isEmpty {
                Text("Empty. Drag items here.").type(.subheadline).foregroundStyle(Tone.secondary)
                    .padding(.leading, Metrics.childIndent + Space.s + Metrics.sidebarIconColumn + Space.s)
                    .frame(height: Metrics.rowHeight)
            }
            ForEach(children) { child in
                ToolRow(model: model, editor: editor, entry: child, indented: true)
            }
            Color.clear
                .frame(height: 6)
                .overlay(alignment: .top) {
                    if endTargeted { Capsule().fill(Tone.accent).frame(height: 2).padding(.leading, Metrics.childIndent) }
                }
                .onDrop(of: [UTType.text], isTargeted: $endTargeted) { providers in
                    ToolDrag.receive(providers) { id in model.drop(id, before: nil, inParent: group.id); editor.selectedEntry = id }
                }
        }
    }
}

/// A divider: a line across the list, selectable like any item.
struct DividerRow: View {
    let model: AppModel
    @Bindable var editor: EditorState
    let entry: MenuEntry
    @State private var isHovered = false
    @State private var targeted = false

    var body: some View {
        let isSelected = editor.selectedEntry == entry.id
        HStack(spacing: Space.s) {
            Rectangle().fill(Tone.separator).frame(height: 1)
            Text("Divider").type(.subheadline).foregroundStyle(Tone.tertiary)
            Rectangle().fill(Tone.separator).frame(height: 1)
        }
        .padding(.horizontal, Space.s)
        .frame(height: 18)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).strokeBorder(Tone.accent, lineWidth: 2)
            } else if isHovered {
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).fill(Tone.hover.opacity(0.5))
            }
        }
        .overlay(alignment: .top) { if targeted { Capsule().fill(Tone.accent).frame(height: 2) } }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { editor.selectedEntry = entry.id }
        .onDrag { editor.selectedEntry = entry.id; return ToolDrag.provider(entry.id) }
        .onDrop(of: [UTType.text], isTargeted: $targeted) { providers in
            ToolDrag.receive(providers) { id in model.drop(id, before: entry.id, inParent: nil); editor.selectedEntry = id }
        }
        .contextMenu { ToolContextMenu(model: model, editor: editor, entry: entry) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Divider")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { editor.selectedEntry = entry.id }
    }
}

/// The drop zone after the last item.
struct EndOfListDrop: View {
    let model: AppModel
    @Bindable var editor: EditorState
    @State private var targeted = false

    var body: some View {
        Color.clear
            .frame(height: 16)
            .overlay(alignment: .top) { if targeted { Capsule().fill(Tone.accent).frame(height: 2) } }
            .contentShape(Rectangle())
            .onDrop(of: [UTType.text], isTargeted: $targeted) { providers in
                ToolDrag.receive(providers) { id in model.drop(id, before: nil, inParent: nil); editor.selectedEntry = id }
            }
            .accessibilityHidden(true)
    }
}

/// Items taken out of the menu wait here, ready to be put back.
struct HiddenSection: View {
    let model: AppModel
    @Bindable var editor: EditorState
    let entries: [MenuEntry]
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionHeading(title: "Not in the Menu")
                .padding(.horizontal, Space.s)
                .padding(.bottom, Space.xs)
            if entries.isEmpty {
                Text("Drag an item here to take it out of the menu.")
                    .type(.subheadline).foregroundStyle(Tone.secondary)
                    .padding(.horizontal, Space.s)
                    .frame(height: Metrics.rowHeight)
            }
            ForEach(entries) { entry in
                ToolRow(model: model, editor: editor, entry: entry, dimmed: true)
            }
        }
        .padding(.vertical, Space.xs)
        .background {
            if targeted {
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).strokeBorder(Tone.accent, lineWidth: 2)
            }
        }
        .onDrop(of: [UTType.text], isTargeted: $targeted) { providers in
            ToolDrag.receive(providers) { id in model.hideTool(id); editor.selectedEntry = id }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Items not in the menu")
    }
}

/// Right-click on an item.
struct ToolContextMenu: View {
    let model: AppModel
    @Bindable var editor: EditorState
    let entry: MenuEntry

    var body: some View {
        Button("Move Up") { editor.selectedEntry = entry.id; editor.nudgeSelection(-1, model: model) }
        Button("Move Down") { editor.selectedEntry = entry.id; editor.nudgeSelection(1, model: model) }
        Divider()
        Button(entry.isHidden ? "Show in Menu" : "Hide from Menu") { editor.selectedEntry = entry.id; editor.toggleHidden(model: model) }
        if !entry.isGroup, model.settings.layout.parent(of: entry.id) == nil {
            Button("Put in New Submenu") { editor.selectedEntry = entry.id; editor.groupSelection(model: model) }
        }
        if entry.isGroup {
            Button("Empty Submenu") { editor.selectedEntry = entry.id; editor.ungroupSelection(model: model) }
        }
        if let id = entry.customID {
            Button("Edit Action…") { editor.selectedAction = id; editor.tab = .actions }
        }
        if entry.command == nil, entry.customID == nil {
            Divider()
            Button(entry.isGroup ? "Remove Submenu" : "Remove Divider") { editor.selectedEntry = entry.id; editor.removeSelection(model: model) }
        }
    }
}
