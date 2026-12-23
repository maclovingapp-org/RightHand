import AppKit
import Combine
import RightHandCore
import SwiftUI

/// The Finder extension, starting at login, the two things that need Accessibility, and how the menu and text
/// look. One grouped native form.
struct GeneralTab: View {
    let model: AppModel
    @Bindable var editor: EditorState
    /// Status is read once a second only while this screen is open.
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            TopBar {
                BarTitle(title: "General", subtitle: "The Finder extension, login and accessibility")
                Spacer(minLength: Space.s)
            }
            Form {
                ExtensionSection(model: model)
                StartupSection(model: model)
                FinderHelpSection(model: model)
                LookSection(model: model, editor: editor)
                CloudSection()
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onReceive(ticker) { _ in model.refreshStatus() }
        .onAppear { model.refreshStatus() }
    }
}

/// Where Finder extensions are turned on. Checked on macOS 26 (14 Nov 2026): the settings link opens Login Items &
/// Extensions with the "File Providers" sheet, which lists Finder extensions alongside file providers.
enum ExtensionSettingsPath {
    static let steps = ["System Settings", "General", "Login Items & Extensions", "File Providers"]
    static var text: String { steps.joined(separator: " › ") }
}

struct ExtensionSection: View {
    let model: AppModel

    var body: some View {
        Section {
            LabeledContent("Finder extension") {
                StatusBadge(kind: model.extensionEnabled ? .good : .bad, text: model.extensionEnabled ? "On" : "Off")
            }
            if model.extensionEnabled {
                Text("RightHand’s commands are in Finder’s right-click menu and in the RightHand toolbar button. To add the button, Control-click Finder’s toolbar, choose Customize Toolbar, and drag RightHand in.")
                    .foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .top) {
                    Text("Finder shows RightHand’s menu only after you turn the extension on. In \(ExtensionSettingsPath.text), switch on RightHand.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Open System Settings") { model.openExtensionSettings() }
                        .buttonStyle(.borderedProminent)
                }
            }
            if let error = model.lastSnapshotError {
                Label("RightHand couldn’t update the menu: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tone.bad)
            }
        } header: {
            Text("Finder Extension")
        }
    }
}

struct CloudSection: View {
    var body: some View {
        Section {
            Label {
                Text("Finder doesn’t show extension menus in iCloud Drive, or in folders kept by Dropbox, Google Drive, OneDrive and similar apps. RightHand’s commands don’t appear there. Everywhere else, on this Mac and on external and network disks, they do.")
                    .foregroundStyle(Tone.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "info.circle").foregroundStyle(Tone.secondary)
            }
        } header: {
            Text("iCloud Drive and Synced Folders")
        }
    }
}

struct StartupSection: View {
    let model: AppModel

    var body: some View {
        Section {
            Toggle("Open RightHand at login", isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                .disabled(model.isFixtureMode)
            if model.loginItemStatus == .requiresApproval {
                HStack {
                    StatusBadge(kind: .waiting, text: "Waiting for your OK in System Settings")
                    Spacer()
                    Button("Open Login Items") { SMAppServiceSettings.open() }
                }
            }
        } header: {
            Text("Start at Login")
        } footer: {
            Text("RightHand does the work behind the Finder menu. It starts by itself when you first use the menu; starting at login makes that first command instant. It stays in the background and uses no power while idle.")
        }
    }
}

enum SMAppServiceSettings {
    @MainActor static func open() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
    }
}

struct FinderHelpSection: View {
    let model: AppModel

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { model.settings.renamesNewFiles }, set: { on in
                model.edit(on ? "Rename New Files" : "Don’t Rename New Files") { $0.renamesNewFiles = on }
                if on, !model.accessibilityAllowed { model.openAccessibilitySettings() }
            })) {
                Text("Start renaming new files right away")
                Text("Without this, a new file is selected and you press Return to rename it.")
            }
            LabeledContent("Accessibility") {
                HStack(spacing: Space.m) {
                    StatusBadge(kind: model.accessibilityAllowed ? .good : .bad, text: model.accessibilityAllowed ? "Allowed" : "Not allowed")
                    if !model.accessibilityAllowed {
                        Button("Open Accessibility Settings") { model.openAccessibilitySettings() }
                    }
                }
            }
        } header: {
            Text("Renaming and Hidden Files")
        } footer: {
            Text("Accessibility lets RightHand press Return in Finder to start renaming, and press ⌘⇧. to show or hide hidden files without restarting Finder. RightHand presses nothing else. Without it, renaming waits for you and hidden files need a Finder restart, which RightHand asks about first.")
        }
    }
}

struct LookSection: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        Section {
            Toggle("Show icons in Finder’s menu", isOn: Binding(get: { model.settings.showsIcons }, set: { on in model.edit("Change Icons") { $0.showsIcons = on } }))
            Picker("Text size", selection: Binding(get: { model.textScale }, set: { model.textScale = $0 })) {
                ForEach(TextScale.allCases, id: \.self) { scale in Text(scale.title).tag(scale) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            HStack(spacing: Space.s) {
                Spacer()
                Button("Show Welcome Again") { (NSApp.delegate as? AppDelegate)?.showOnboarding() }
                Button("Reset Menu to Standard…") { confirmReset() }
            }
        } header: {
            Text("Menu and Text")
        }
        .disabled(model.isReadOnly)
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "Reset the menu to the standard layout?"
        alert.informativeText = "Built-in items go back to their places and submenus you made are emptied. Your custom actions stay, at the end. You can undo this."
        alert.addButton(withTitle: "Reset Menu")
        alert.addButton(withTitle: "Cancel")
        guard Prompt.run(alert) == .alertFirstButtonReturn else { return }
        model.edit("Reset Menu") { $0.layout = .standard }
        editor.selectedEntry = nil
    }
}
