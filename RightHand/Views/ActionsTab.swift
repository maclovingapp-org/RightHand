import RightHandCore
import SwiftUI

/// Custom actions: the person's own scripts and Shortcuts, with a name, an icon and the conditions for when they
/// show. The list is on the left; the chosen action is edited in a native form on the right.
struct ActionsTab: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        VStack(spacing: 0) {
            TopBar {
                BarTitle(title: "Actions", subtitle: "Your own scripts and Shortcuts in Finder’s menu")
                Spacer(minLength: Space.s)
                Button { editor.newAction(model: model) } label: { Label("New Action", systemImage: "plus") }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .help("New Action (⌘N)")
                    .disabled(model.isReadOnly)
            }
            if model.settings.customActions.isEmpty {
                ActionsEmptyState(model: model, editor: editor)
            } else {
                HStack(spacing: 0) {
                    ActionList(model: model, editor: editor)
                        .frame(width: 250)
                    Divider()
                    Group {
                        if let id = editor.selectedAction, let action = model.settings.customAction(id) {
                            ActionEditor(model: model, editor: editor, action: action)
                                .id(action.id)
                        } else {
                            VStack(spacing: Space.s) {
                                Text("No Action Selected").type(.headline)
                                Text("Choose an action to edit it.").type(.subheadline).foregroundStyle(Tone.secondary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .disabled(model.isReadOnly)
        .onAppear {
            if editor.selectedAction == nil { editor.selectedAction = model.settings.customActions.first?.id }
        }
    }
}

struct ActionList: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                SectionHeading(title: "Your Actions")
                    .padding(.horizontal, Space.s)
                    .padding(.bottom, Space.xs)
                ForEach(model.settings.customActions) { action in
                    ActionRow(action: action, isSelected: editor.selectedAction == action.id) {
                        editor.selectedAction = action.id
                    }
                }
            }
            .padding(.leading, Metrics.barSide - Space.s)
            .padding(.trailing, Space.s)
            .padding(.bottom, Space.l)
        }
    }
}

struct ActionRow: View {
    let action: CustomAction
    let isSelected: Bool
    let select: () -> Void
    @State private var isHovered = false
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        let ink = RowInk(isSelected: isSelected, activeState: activeState)
        Button(action: select) {
            HStack(spacing: Space.s) {
                GlyphView(name: action.glyph, size: 13, color: ink.primary).frame(width: Metrics.sidebarIconColumn)
                VStack(alignment: .leading, spacing: 1) {
                    Text(action.name).type(.body).foregroundStyle(ink.primary).lineLimit(1)
                    Text(kindLine).type(.subheadline).foregroundStyle(ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.s)
            .padding(.vertical, 5)
            .background(RowBackground(isSelected: isSelected, isHovered: isHovered))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var kindLine: String {
        let runner = switch action.runner {
        case .script: "Script"
        case let .shortcut(name): "Shortcut “\(name)”"
        }
        let kinds = action.conditions.kinds.map(\.title) + action.conditions.extensions.map { "." + $0 }
        return kinds.isEmpty ? runner : "\(runner) · \(kinds.joined(separator: ", "))"
    }
}

/// No actions yet: what they are, and three starting points that work as they are.
struct ActionsEmptyState: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                VStack(spacing: Space.s) {
                    Image(systemName: "hammer").font(.system(size: 28)).foregroundStyle(Tone.secondary)
                    Text("No Actions Yet").type(.title3)
                    Text("A custom action runs a shell script or a Shortcut with the selected files. Choose when it shows, for example only for images. RightHand shows exactly what will run before the first run.")
                        .type(.body).foregroundStyle(Tone.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Form {
                    Section("Start From an Example") {
                        ForEach(ActionExamples.all, id: \.name) { example in
                            HStack(spacing: Space.m) {
                                GlyphView(name: example.glyph, size: 15, color: Tone.accent).frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(example.name).type(.body)
                                    Text(ActionExamples.detail(example)).type(.subheadline).foregroundStyle(Tone.secondary)
                                }
                                Spacer()
                                Button("Add") { editor.newAction(model: model, from: ActionExamples.fresh(example)) }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .frame(height: 220)
            }
            .frame(maxWidth: 520)
            .padding(.top, 40)
            .frame(maxWidth: .infinity)
        }
    }
}

enum ActionExamples {
    static let all: [CustomAction] = [
        CustomAction(name: "Resize to 1600 px", glyph: .image,
                     runner: .script("for f in \"$@\"; do\n  sips --resampleHeightWidthMax 1600 \"$f\" --out \"${f%.*} 1600.${f##*.}\"\ndone\n"),
                     conditions: ActionConditions(contexts: .files, kinds: [.images])),
        CustomAction(name: "Compress to Zip", glyph: .archive,
                     runner: .script("ditto -c -k --sequesterRsrc --keepParent \"$1\" \"$1.zip\"\n"),
                     conditions: ActionConditions(contexts: .items, allowsMultiple: false)),
        CustomAction(name: "Copy Line Counts", glyph: .hash,
                     runner: .script("wc -l \"$@\" | pbcopy\n"),
                     conditions: ActionConditions(contexts: .files, kinds: [.text, .sourceCode])),
    ]

    static func detail(_ action: CustomAction) -> String {
        switch action.name {
        case "Resize to 1600 px": "Makes a smaller copy of each image next to it. Shows only for images."
        case "Compress to Zip": "Makes a .zip of one file or folder next to it."
        default: "Copies the number of lines in each text or code file. Shows only for those files."
        }
    }

    /// A copy with a new identity, so the same example can be added twice.
    static func fresh(_ action: CustomAction) -> CustomAction {
        CustomAction(name: action.name, glyph: action.glyph, runner: action.runner, conditions: action.conditions, timeout: action.timeout)
    }
}

/// Editing one action. Every change is saved as you go and can be undone.
struct ActionEditor: View {
    let model: AppModel
    @Bindable var editor: EditorState
    let action: CustomAction
    @State private var name = ""
    @State private var script = ""
    @State private var shortcutName = ""
    @State private var extensionsText = ""
    @State private var shortcuts: [String]?
    @State private var confirmRemove = false

    private var isScript: Bool { if case .script = action.runner { true } else { false } }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name, prompt: Text("Name in the menu"))
                    .onChange(of: name) {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        if !trimmed.isEmpty { change("Rename Action") { $0.name = trimmed } }
                    }
                LabeledContent("Icon") { iconPicker }
            }

            Section {
                Picker("Runs", selection: Binding(get: { isScript }, set: { wantsScript in
                    guard wantsScript != isScript else { return }
                    change("Change What Runs") { $0.runner = wantsScript ? .script(script) : .shortcut(name: shortcutName) }
                })) {
                    Text("Shell script").tag(true)
                    Text("Shortcut").tag(false)
                }
                .pickerStyle(.segmented)
                if isScript {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Runs with \(ShellEnvironment.loginShell) as a login shell, with your own settings. The selected paths are \"$1\", \"$2\"… and \"$@\"; it runs in the folder you right-clicked.")
                            .type(.subheadline).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true)
                        TextEditor(text: $script)
                            .font(.system(size: 12 * model.textScale.rawValue, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(minHeight: 140)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Tone.separator, lineWidth: 1))
                            .onChange(of: script) { change("Edit Script") { $0.runner = .script(script) } }
                            .accessibilityLabel("Script")
                    }
                } else {
                    HStack {
                        TextField("Shortcut", text: $shortcutName, prompt: Text("Shortcut name"))
                            .onChange(of: shortcutName) {
                                let trimmed = shortcutName.trimmingCharacters(in: .whitespaces)
                                if !trimmed.isEmpty { change("Change Shortcut") { $0.runner = .shortcut(name: trimmed) } }
                            }
                        if let shortcuts, !shortcuts.isEmpty {
                            Menu("Choose") {
                                ForEach(shortcuts, id: \.self) { item in Button(item) { shortcutName = item } }
                            }
                            .fixedSize()
                        }
                    }
                    if shortcuts?.isEmpty == true {
                        Text("No Shortcuts found. Make one in the Shortcuts app first.").type(.subheadline).foregroundStyle(Tone.secondary)
                    }
                }
                Stepper(value: Binding(get: { action.timeout }, set: { value in change("Change Time Limit") { $0.timeout = value } }),
                        in: CustomAction.timeoutRange, step: action.timeout < 60 ? 5 : 30) {
                    LabeledContent("Stop after") { Text("\(action.timeout) seconds").monospacedDigit() }
                }
            } header: {
                Text("What Runs")
            } footer: {
                if !isScript {
                    Text("Runs the Shortcut with each selected file as input, as `shortcuts run` does.")
                }
            }

            Section("When It Shows") {
                LabeledContent("Shows on") {
                    HStack(spacing: Space.m) {
                        contextToggle(.files, "Files")
                        contextToggle(.folders, "Folders")
                        contextToggle(.background, "Folder background")
                    }
                }
                LabeledContent("File kinds") {
                    VStack(alignment: .trailing, spacing: 4) {
                        FlowRow(spacing: Space.m) {
                            ForEach(FileKind.allCases, id: \.self) { kind in
                                Toggle(kind.title, isOn: Binding(
                                    get: { action.conditions.kinds.contains(kind) },
                                    set: { on in change("Change File Kinds") { action in
                                        if on { action.conditions.kinds.append(kind) } else { action.conditions.kinds.removeAll { $0 == kind } }
                                    } }
                                ))
                                .toggleStyle(.checkbox)
                            }
                        }
                        .disabled(!action.conditions.contexts.contains(.files))
                        Text(action.conditions.contexts.contains(.files) ? "None chosen means any file." : "Turn on Files first.")
                            .type(.subheadline).foregroundStyle(Tone.secondary)
                    }
                }
                TextField("Also these extensions", text: $extensionsText, prompt: Text("e.g. heic, log"))
                    .onSubmit(saveExtensions)
                    .onChange(of: extensionsText) { saveExtensions() }
                Toggle("Shows when several items are selected", isOn: Binding(
                    get: { action.conditions.allowsMultiple },
                    set: { value in change("Change Several Items") { $0.conditions.allowsMultiple = value } }
                ))
            }

            Section {
                HStack {
                    Text("Before the first run, and after any change to what runs, RightHand shows the exact command and asks.")
                        .type(.subheadline).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Remove Action…", role: .destructive) { confirmRemove = true }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear(perform: load)
        .task(id: isScript) {
            guard !isScript, shortcuts == nil else { return }
            shortcuts = await ShortcutsList.load()
        }
        .confirmationDialog("Remove “\(action.name)”?", isPresented: $confirmRemove) {
            Button("Remove Action", role: .destructive) { editor.removeAction(action.id, model: model) }
        } message: {
            Text("It leaves the menu. Your files are not touched. You can undo this.")
        }
    }

    private var iconPicker: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 8), alignment: .trailing, spacing: 4) {
            ForEach(GlyphName.actionChoices, id: \.self) { glyph in
                let chosen = action.glyph == glyph
                Button { change("Change Icon") { $0.glyph = glyph } } label: {
                    GlyphView(name: glyph, size: 13, color: chosen ? Color(nsColor: .alternateSelectedControlTextColor) : Tone.label)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(chosen ? Tone.accent : Tone.hover.opacity(0.4)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(glyph.accessibilityName)
                .accessibilityLabel(glyph.accessibilityName)
                .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
            }
        }
        .frame(width: 8 * 28 + 7 * 4)
    }

    private func load() {
        name = action.name
        switch action.runner {
        case let .script(body): script = body
        case let .shortcut(value): shortcutName = value
        }
        extensionsText = action.conditions.extensions.joined(separator: ", ")
    }

    private func change(_ title: String, _ update: @escaping (inout CustomAction) -> Void) {
        model.edit(title) { settings in
            guard let index = settings.customActions.firstIndex(where: { $0.id == action.id }) else { return }
            update(&settings.customActions[index])
        }
    }

    private func saveExtensions() {
        let cleaned = ActionConditions.cleanExtensions(extensionsText)
        if cleaned != action.conditions.extensions { change("Change Extensions") { $0.conditions.extensions = cleaned } }
    }

    private func contextToggle(_ context: ContextSet, _ title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { action.conditions.contexts.contains(context) },
            set: { on in change("Change Where It Shows") { action in
                if on { action.conditions.contexts.insert(context) } else { action.conditions.contexts.remove(context) }
            } }
        ))
        .toggleStyle(.checkbox)
    }
}

/// The person's Shortcuts, from `shortcuts list`.
enum ShortcutsList {
    static func load() async -> [String] {
        let command = RunCommand(executable: "/usr/bin/shortcuts", arguments: ["list"], workingDirectory: NSHomeDirectory(), timeout: 10)
        let result = await ScriptRunner.run(command, environment: ProcessInfo.processInfo.environment)
        guard result.succeeded else { return [] }
        return result.output.split(separator: "\n").map { String($0) }.filter { !$0.isEmpty }.sorted()
    }
}
