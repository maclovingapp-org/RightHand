import AppKit
import MaclovingKit
import MaclovingOnboarding
import RightHandCore
import SwiftUI

@main
struct RightHandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // RightHand's windows are AppKit windows (see EditorWindowController). This empty Settings scene only
        // gives the menu bar a home; Settings… opens the editor instead.
        Settings { EmptyView() }
            .commands {
                MaclovingCommands(macloving: delegate.model.macloving)
                RightHandCommands(delegate: delegate)
            }
    }
}

/// Every command in the menu bar, with its shortcut.
struct RightHandCommands: Commands {
    let delegate: AppDelegate

    private var editor: EditorState { delegate.editor }
    private var model: AppModel { delegate.model }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { delegate.showEditor() }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
            Button("New Custom Action") { delegate.showEditor(); editor.newAction(model: model) }
                .keyboardShortcut("n")
            Button("New Submenu") { delegate.showEditor(); editor.newPouch(model: model) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Add Divider") { delegate.showEditor(); editor.addDivider(model: model) }
            Divider()
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("w")
        }
        CommandGroup(replacing: .undoRedo) {
            Button(model.undoManager.canUndo ? "Undo \(model.undoManager.undoActionName)" : "Undo") { model.undoManager.undo() }
                .keyboardShortcut("z")
                .disabled(!model.undoManager.canUndo)
            Button(model.undoManager.canRedo ? "Redo \(model.undoManager.redoActionName)" : "Redo") { model.undoManager.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.undoManager.canRedo)
        }
        CommandMenu("Item") {
            Button("Move Up") { editor.nudgeSelection(-1, model: model) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(!editor.canEditSelection(model))
            Button("Move Down") { editor.nudgeSelection(1, model: model) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(!editor.canEditSelection(model))
            Divider()
            Button(editor.selectionIsHidden(model) ? "Show in Menu" : "Hide from Menu") { editor.toggleHidden(model: model) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(!editor.canEditSelection(model))
            Button("Put in New Submenu") { editor.groupSelection(model: model) }
                .keyboardShortcut("g")
                .disabled(!editor.canGroupSelection(model))
            Button("Empty Submenu") { editor.ungroupSelection(model: model) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!editor.selectionIsGroup(model))
            Button("Remove") { editor.removeSelection(model: model) }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(!editor.canRemoveSelection(model))
        }
        // The sidebar is always visible: no Show or Hide Sidebar.
        CommandGroup(replacing: .sidebar) {
            ForEach(EditorState.Tab.allCases) { tab in
                Button("Show \(tab.title)") { delegate.showEditor(); editor.tab = tab }
                    .keyboardShortcut(KeyEquivalent(tab.key))
            }
            Divider()
            Menu("Preview For") {
                ForEach(EditorState.PreviewContext.allCases) { context in
                    Button(context.title) { editor.previewContext = context }
                }
            }
            Divider()
            Button("Larger Text") { model.textScale = model.textScale.larger }
                .keyboardShortcut("+")
                .disabled(model.textScale == .largest)
            Button("Smaller Text") { model.textScale = model.textScale.smaller }
                .keyboardShortcut("-")
                .disabled(model.textScale == .standard)
            Button("Actual Size") { model.textScale = .standard }
                .keyboardShortcut("0")
        }
        CommandGroup(replacing: .help) {
            Button(MaclovingOnboarding.welcomeTitle) { delegate.showOnboarding() }
            Button("Turn On the Finder Extension…") { model.openExtensionSettings() }
            Button("Open Templates Folder") {
                try? FileManager.default.createDirectory(at: model.templatesFolder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(model.templatesFolder)
            }
        }
    }
}

extension TextScale {
    var larger: TextScale { self == .standard ? .larger : .largest }
    var smaller: TextScale { self == .largest ? .larger : .standard }
}
