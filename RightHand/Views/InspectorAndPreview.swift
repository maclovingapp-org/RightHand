import RightHandCore
import SwiftUI

// MARK: - Inspector

/// The inspector beside the list: the selected item (what it does, where it shows, whether it is in the menu)
/// and, below, the menu as Finder will show it. One inset rounded panel; its content scrolls inside it.
struct MenuInspector: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if let entry = editor.entry(model) {
                    ItemDetails(model: model, editor: editor, entry: entry)
                        .id(entry.id)
                } else {
                    VStack(spacing: Space.s) {
                        Image(systemName: "cursorarrow.click.2").font(.system(size: 22)).foregroundStyle(Tone.secondary)
                        Text("No Item Selected").type(.headline)
                        Text("Choose an item to see what it does and where it shows.")
                            .type(.subheadline).foregroundStyle(Tone.secondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.xl)
                }
                Divider()
                MenuPreview(model: model, editor: editor)
            }
            .padding(Metrics.inspectorPadding)
        }
        .scrollIndicators(.automatic)
        .inspectorPanel()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inspector")
    }
}

/// The selected item.
struct ItemDetails: View {
    let model: AppModel
    @Bindable var editor: EditorState
    let entry: MenuEntry

    var body: some View {
        let label = ToolLabel(entry, model: model)
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top, spacing: Space.s) {
                GlyphView(name: label.glyph, size: 17, color: Tone.accent)
                    .frame(width: 24, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    if entry.isGroup {
                        PouchNameField(model: model, entry: entry)
                    } else {
                        Text(label.title).type(.title3).accessibilityAddTraits(.isHeader)
                    }
                    Text(summary(entry)).type(.subheadline).foregroundStyle(Tone.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !entry.isDivider {
                VStack(alignment: .leading, spacing: Space.s) {
                    SectionHeading(title: "Shows On")
                    if let id = entry.customID {
                        Text("Where it shows is part of the action.").type(.subheadline).foregroundStyle(Tone.secondary)
                        Button("Edit Action…") { editor.selectedAction = id; editor.tab = .actions }
                    } else {
                        ContextToggles(model: model, entry: entry)
                    }
                }
                Toggle(isOn: Binding(get: { !entry.isHidden }, set: { _ in editor.selectedEntry = entry.id; editor.toggleHidden(model: model) })) {
                    Text("In Finder’s menu").type(.body)
                }
                .toggleStyle(.switch)
            }

            let buttons = actions(entry)
            if !buttons.isEmpty {
                HStack(spacing: Space.s) {
                    ForEach(buttons, id: \.title) { button in
                        Button(button.title, role: button.destructive ? .destructive : nil, action: button.run)
                    }
                }
            }
        }
        .disabled(model.isReadOnly)
    }

    private struct InspectorAction {
        let title: String
        var destructive = false
        let run: () -> Void
    }

    private func actions(_ entry: MenuEntry) -> [InspectorAction] {
        var result: [InspectorAction] = []
        if let command = entry.command, let title = setupTitle(command) {
            result.append(InspectorAction(title: title) { editor.tab = .places })
        }
        if entry.isGroup { result.append(InspectorAction(title: "Empty Submenu") { editor.ungroupSelection(model: model) }) }
        if entry.isDivider { result.append(InspectorAction(title: "Remove Divider", destructive: true) { editor.removeSelection(model: model) }) }
        return result
    }

    private func summary(_ entry: MenuEntry) -> String {
        switch entry.kind {
        case let .command(command): command.summary
        case .custom: "Your own action. It runs only when you choose it."
        case .group: "A submenu. Its items show inside it."
        case .divider: "A line between groups of items in the menu."
        }
    }

    private func setupTitle(_ command: Command) -> String? {
        switch command {
        case .newFile: "Templates…"
        case .openIn: "Choose Apps…"
        case .moveTo, .copyTo: "Favourite Folders…"
        case .copyPath: "Path Forms…"
        default: nil
        }
    }
}

/// Files, Folders and Folder Background as checkboxes; a context an item can't use is disabled and says why.
struct ContextToggles: View {
    let model: AppModel
    let entry: MenuEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            toggle(.files, "Files")
            toggle(.folders, "Folders")
            toggle(.background, "Folder background")
        }
    }

    private func toggle(_ context: ContextSet, _ title: String) -> some View {
        let possible = entry.possibleContexts.contains(context)
        return Toggle(isOn: Binding(
            get: { entry.contexts.contains(context) },
            set: { on in
                var contexts = entry.contexts
                if on { contexts.insert(context) } else { contexts.remove(context) }
                model.edit("Change Where It Shows") { $0.layout.setContexts(entry.id, contexts) }
            }
        )) { Text(title).type(.body) }
        .toggleStyle(.checkbox)
        .disabled(!possible)
        .help(possible ? "" : "\(ToolLabel(entry, model: model).title) doesn’t work on \(title.lowercased()).")
    }
}

struct PouchNameField: View {
    let model: AppModel
    let entry: MenuEntry
    @State private var name = ""

    var body: some View {
        TextField("Submenu name", text: $name)
            .textFieldStyle(.roundedBorder)
            .onAppear { name = entry.groupName ?? "" }
            .onChange(of: entry.id) { name = entry.groupName ?? "" }
            .onSubmit { commit() }
            .onChange(of: name) { commit() }
            .accessibilityLabel("Submenu name")
    }

    private func commit() {
        guard name != entry.groupName, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.edit("Rename Submenu") { $0.layout.rename(group: entry.id, to: name) }
    }
}

// MARK: - Preview

/// The menu as Finder will show it for the chosen kind of selection, live.
struct MenuPreview: View {
    let model: AppModel
    @Bindable var editor: EditorState
    @State private var openSubmenu: Int?

    var body: some View {
        let items = MenuResolver.resolve(model.snapshot, for: editor.previewContext.selection)
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                SectionHeading(title: "In Finder")
                Spacer()
                Picker("Preview for", selection: $editor.previewContext) {
                    ForEach(EditorState.PreviewContext.allCases) { context in
                        Text(context.title).tag(context)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityLabel("Preview for")
            }
            if items.isEmpty {
                Text("Nothing shows for this selection.").type(.subheadline).foregroundStyle(Tone.secondary)
            } else {
                MenuSketch(items: items, showsIcons: model.settings.showsIcons, openIndex: $openSubmenu)
                if let index = openSubmenu, index < items.count, let children = items[index].children {
                    MenuSketch(items: children, showsIcons: model.settings.showsIcons, openIndex: .constant(nil))
                        .padding(.leading, Space.xl)
                }
            }
        }
        .onChange(of: editor.previewContext) { openSubmenu = nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview of the Finder menu")
    }
}

/// A drawing of a context menu in the system's style. Clicking a submenu row opens it below.
struct MenuSketch: View {
    let items: [ResolvedItem]
    let showsIcons: Bool
    @Binding var openIndex: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                switch item.role {
                case .divider:
                    Divider().padding(.vertical, 4).padding(.horizontal, Space.s)
                case .note:
                    Text(item.title).type(.subheadline, weight: .semibold).foregroundStyle(Tone.secondary)
                        .padding(.horizontal, Space.m).frame(height: 20)
                default:
                    row(item, index: index)
                }
            }
        }
        .padding(5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Tone.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
    }

    private func row(_ item: ResolvedItem, index: Int) -> some View {
        let isOpen = openIndex == index
        let ink = isOpen ? Color(nsColor: .alternateSelectedControlTextColor) : Tone.label
        return Button {
            if item.children != nil { openIndex = isOpen ? nil : index }
        } label: {
            HStack(spacing: 6) {
                if showsIcons {
                    if let glyph = item.glyph { GlyphView(name: glyph, size: 12, color: ink).frame(width: 16) }
                    else { Color.clear.frame(width: 16, height: 14) }
                }
                Text(item.title).type(.body).foregroundStyle(ink).lineLimit(1)
                Spacer(minLength: Space.s)
                if item.children != nil {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(ink)
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(isOpen ? Tone.accent : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityHint(item.children != nil ? "Shows the submenu" : "")
    }
}
