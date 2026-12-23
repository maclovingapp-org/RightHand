import AppKit
import RightHandCore
import SwiftUI

/// What the submenus offer: apps for Open In, folders for Move To and Copy To, the forms of Copy Path, and
/// templates for New File. One grouped native form.
struct PlacesTab: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            TopBar {
                BarTitle(title: "Places", subtitle: "What Open In, Move To, Copy Path and New File offer")
                Spacer(minLength: Space.s)
            }
            Form {
                OpenInSection(model: model)
                FoldersSection(model: model)
                PathFormsSection(model: model)
                TemplatesSection(model: model)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(model.isReadOnly)
        .onAppear { model.refreshApps(); model.refreshTemplates() }
    }
}

/// A small borderless icon button for list rows (reorder, remove).
struct RowIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }
            .buttonStyle(.borderless)
            .help(label)
            .accessibilityLabel(label)
    }
}

struct OpenInSection: View {
    let model: AppModel

    var body: some View {
        Section {
            ForEach(model.settings.apps) { app in
                let url = model.installedURL(for: app)
                let installed = url != nil
                HStack(spacing: Space.s) {
                    if let url {
                        // The app's own icon: its content, not an interface symbol.
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                    } else {
                        Image(systemName: "app.dashed").font(.system(size: 15)).foregroundStyle(Tone.tertiary).frame(width: 20)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.name).foregroundStyle(installed ? Tone.label : Tone.secondary)
                        if !installed { Text("Not installed").type(.subheadline).foregroundStyle(Tone.secondary) }
                    }
                    Spacer()
                    if !app.isBuiltIn {
                        RowIconButton(symbol: "minus.circle", label: "Remove \(app.name)") {
                            model.edit("Remove App") { $0.apps.removeAll { $0.id == app.id } }
                        }
                    }
                    Toggle("Show \(app.name) in Open In", isOn: Binding(get: { app.isEnabled }, set: { on in
                        model.edit(on ? "Show App" : "Hide App") { settings in
                            if let index = settings.apps.firstIndex(where: { $0.id == app.id }) { settings.apps[index].isEnabled = on }
                        }
                    }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(!installed)
                    .help(installed ? "" : "\(app.name) isn’t installed on this Mac.")
                }
            }
            HStack {
                Spacer()
                Button("Add App…", action: addApp)
            }
        } header: {
            Text("Open In")
        } footer: {
            Text("Apps that open the folder you right-clicked, or the folder holding the file. Only installed apps show in the menu.")
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        panel.message = "Choose an app that can open folders."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        let bundleID = Bundle(url: url)?.bundleIdentifier
        if let bundleID, model.settings.apps.contains(where: { $0.bundleID == bundleID }) {
            model.edit("Show App") { settings in
                if let index = settings.apps.firstIndex(where: { $0.bundleID == bundleID }) { settings.apps[index].isEnabled = true }
            }
            return
        }
        model.edit("Add App") { $0.apps.append(AppChoice(id: url.path, name: name, bundleID: bundleID, path: url.path)) }
    }
}

struct FoldersSection: View {
    let model: AppModel

    var body: some View {
        Section {
            if model.settings.favourites.isEmpty {
                Text("No favourite folders yet. Add one, or drag folders here.").foregroundStyle(Tone.secondary)
            }
            ForEach(Array(model.settings.favourites.enumerated()), id: \.element.id) { index, folder in
                HStack(spacing: Space.s) {
                    Image(systemName: "folder").foregroundStyle(Tone.accent).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(folder.name)
                        Text(PathFormatter.abbreviatingHome(folder.path, home: NSHomeDirectory()))
                            .type(.subheadline).foregroundStyle(Tone.secondary).lineLimit(1).truncationMode(.middle)
                            .help(folder.path)
                    }
                    Spacer()
                    RowIconButton(symbol: "arrow.up", label: "Move \(folder.name) up") { move(index, -1) }.disabled(index == 0)
                    RowIconButton(symbol: "arrow.down", label: "Move \(folder.name) down") { move(index, 1) }
                        .disabled(index == model.settings.favourites.count - 1)
                    RowIconButton(symbol: "minus.circle", label: "Remove \(folder.name) from favourites") {
                        model.edit("Remove Favourite") { $0.favourites.removeAll { $0.path == folder.path } }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Add Folder…", action: chooseFolder)
            }
            Stepper(value: Binding(get: { model.settings.recentLimit }, set: { value in model.edit("Change Recents") { $0.recentLimit = value } }), in: 0...10) {
                LabeledContent("Recent folders to remember") { Text("\(model.settings.recentLimit)").monospacedDigit() }
            }
            if !model.settings.recents.isEmpty {
                HStack {
                    Text("Now: " + model.settings.recents.map(\.name).joined(separator: ", "))
                        .type(.subheadline).foregroundStyle(Tone.secondary).lineLimit(2)
                    Spacer()
                    Button("Clear Recent Folders") { model.edit("Clear Recents") { $0.recents = [] } }
                }
            }
        } header: {
            Text("Move To and Copy To")
        } footer: {
            Text("Your favourite folders come first, then the folders you used last. Choose… picks any other folder.")
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return }
                    Task { @MainActor in addFavourite(url) }
                }
            }
            return true
        }
    }

    private func move(_ index: Int, _ offset: Int) {
        model.edit("Reorder Favourites") { settings in
            let target = index + offset
            guard settings.favourites.indices.contains(target) else { return }
            settings.favourites.swapAt(index, target)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addFavourite(url) }
    }

    private func addFavourite(_ url: URL) {
        let folder = FolderTarget(path: url.path)
        model.edit("Add Favourite") { settings in
            if !settings.favourites.contains(where: { $0.path == folder.path }) { settings.favourites.append(folder) }
        }
    }
}

struct PathFormsSection: View {
    let model: AppModel

    var body: some View {
        Section {
            ForEach(Array(model.settings.pathFormats.enumerated()), id: \.element.id) { index, choice in
                HStack(spacing: Space.s) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(choice.format.title)
                        Text(choice.format.example).font(.system(size: 11, design: .monospaced)).foregroundStyle(Tone.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    RowIconButton(symbol: "arrow.up", label: "Move \(choice.format.title) up") { move(index, -1) }.disabled(index == 0)
                    RowIconButton(symbol: "arrow.down", label: "Move \(choice.format.title) down") { move(index, 1) }
                        .disabled(index == model.settings.pathFormats.count - 1)
                    Toggle("Show \(choice.format.title)", isOn: Binding(get: { choice.isEnabled }, set: { on in
                        model.edit("Change Path Forms") { $0.pathFormats[index].isEnabled = on }
                    }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
        } header: {
            Text("Copy Path")
        } footer: {
            Text("The forms Copy Path offers, in this order. Several paths for Terminal are joined with spaces; the others go one per line.")
        }
    }

    private func move(_ index: Int, _ offset: Int) {
        model.edit("Reorder Path Forms") { settings in
            let target = index + offset
            guard settings.pathFormats.indices.contains(target) else { return }
            settings.pathFormats.swapAt(index, target)
        }
    }
}

struct TemplatesSection: View {
    let model: AppModel

    var body: some View {
        Section {
            Toggle("Text File (.txt)", isOn: Binding(get: { model.settings.showsPlainTextTemplate }, set: { on in model.edit("Change Templates") { $0.showsPlainTextTemplate = on } }))
            Toggle("Markdown File (.md)", isOn: Binding(get: { model.settings.showsMarkdownTemplate }, set: { on in model.edit("Change Templates") { $0.showsMarkdownTemplate = on } }))
            LabeledContent("Templates folder") {
                Text(PathFormatter.abbreviatingHome(model.templatesFolder.path, home: NSHomeDirectory()))
                    .foregroundStyle(Tone.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    .help(model.templatesFolder.path)
            }
            if model.templates.isEmpty {
                Text("The folder is empty.").foregroundStyle(Tone.secondary)
            } else {
                ForEach(model.templates) { template in
                    HStack(spacing: Space.s) {
                        Image(systemName: "doc").foregroundStyle(Tone.secondary).frame(width: 20)
                        Text(template.title)
                        Spacer()
                        Text((template.fileName as NSString).pathExtension.uppercased()).type(.subheadline).foregroundStyle(Tone.secondary)
                    }
                }
            }
            HStack(spacing: Space.s) {
                Spacer()
                if model.settings.templatesFolder != nil {
                    Button("Use the Standard Folder") { model.edit("Change Templates Folder") { $0.templatesFolder = nil } }
                }
                Button("Use Another Folder…", action: chooseFolder)
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: model.templatesFolder, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(model.templatesFolder)
                }
            }
        } header: {
            Text("New File")
        } footer: {
            Text("Put any file in the Templates folder (a Word or Pages document, a script) and it shows in New File. The new file is a copy, selected and ready to rename.")
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.edit("Change Templates Folder") { $0.templatesFolder = url.path }
    }
}
