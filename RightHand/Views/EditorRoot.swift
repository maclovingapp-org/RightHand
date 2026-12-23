import MaclovingKit
import RightHandCore
import SwiftUI

/// The editor window: a translucent frame with the always-visible sidebar on the left, and the chosen screen in
/// one opaque rounded container. Each screen draws its own top bar inside the container.
struct EditorRoot: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, editor: editor)
                .frame(width: Metrics.sidebarWidth)
            Group {
                switch editor.tab {
                case .menu: MenuTab(model: model, editor: editor)
                case .actions: ActionsTab(model: model, editor: editor)
                case .places: PlacesTab(model: model)
                case .general: GeneralTab(model: model, editor: editor)
                }
            }
            .modifier(ContainerSurface())
            .padding([.top, .trailing, .bottom], Metrics.containerMargin)
        }
        .background(WindowMaterial().ignoresSafeArea())
        .ignoresSafeArea()
        .environment(\.textScale, model.textScale)
        .font(.system(size: (13 * model.textScale.rawValue).rounded()))
        .frame(minWidth: Metrics.windowMinimum.width, minHeight: Metrics.windowMinimum.height)
    }
}

// MARK: - Sidebar

/// The four sections, then the Finder extension's status pinned at the bottom. Drawn directly, so it shares the
/// window's translucent surface with no divider.
struct SidebarView: View {
    let model: AppModel
    @Bindable var editor: EditorState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(EditorState.Tab.allCases) { tab in
                    SidebarRow(title: tab.title, symbol: tab.symbol, count: count(tab), isSelected: editor.tab == tab) {
                        editor.tab = tab
                    }
                    .help(tab.title + " (⌘" + String(tab.key) + ")")
                }
            }
            .padding(.horizontal, Metrics.sidebarInset)
            .padding(.top, Metrics.trafficLightsInset)
            .padding(.bottom, Space.m)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sections")
        }
        .scrollIndicators(.never)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Space.s) {
                if let notice = model.loadNotice { LoadNoticeCard(notice: notice) }
                ExtensionStatusCard(model: model) { editor.tab = .general }
            }
            .padding(Metrics.sidebarInset)
        }
    }

    private func count(_ tab: EditorState.Tab) -> Int? {
        switch tab {
        case .menu: model.settings.layout.entries.flatMap { [$0] + $0.children }.filter { !$0.isHidden && !$0.isDivider && !$0.isGroup }.count
        case .actions: model.settings.customActions.count
        case .places, .general: nil
        }
    }
}

/// One sidebar row at the compact Macloving scale: a 14 pt symbol in an 18 pt column, a 13 pt label, a count.
struct SidebarRow: View {
    let title: String
    let symbol: String
    var count: Int? = nil
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Metrics.sidebarIconGap) {
                Image(systemName: symbol)
                    .font(.system(size: Metrics.sidebarIcon))
                    .foregroundStyle(isSelected ? Tone.accent : Tone.secondary)
                    .frame(width: Metrics.sidebarIconColumn)
                Text(title)
                    .type(.body, weight: isSelected ? .semibold : .regular)
                    .foregroundStyle(Tone.label)
                    .lineLimit(1)
                Spacer(minLength: Space.s)
                if let count {
                    Text("\(count)").type(.subheadline, weight: .semibold).foregroundStyle(Tone.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, Space.s)
            .frame(height: Metrics.sidebarRowHeight)
            .background {
                if isSelected {
                    Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.sidebarRowRadius, style: .continuous))
                } else if isHovered {
                    RoundedRectangle(cornerRadius: Metrics.sidebarRowRadius, style: .continuous).fill(Tone.hover.opacity(0.5))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(count.map { "\($0)" } ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Whether Finder shows RightHand's menu, always in view. Clicking it opens General.
struct ExtensionStatusCard: View {
    let model: AppModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                StatusBadge(kind: model.extensionEnabled ? .good : .bad,
                            text: model.extensionEnabled ? "Finder menu on" : "Finder menu off")
                Text(model.extensionEnabled ? "Right-click in Finder to use it." : "Turn on the extension in General.")
                    .type(.subheadline).foregroundStyle(Tone.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.m)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.containerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.extensionEnabled ? "The RightHand Finder extension is on." : "Shows how to turn on the RightHand Finder extension.")
        .accessibilityHint("Shows the Finder extension settings")
    }
}

/// The settings file couldn't be read, or was saved by a newer RightHand.
struct LoadNoticeCard: View {
    let notice: AppModel.LoadNotice

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label {
                switch notice {
                case let .damaged(url):
                    Text("RightHand’s settings file couldn’t be read, so it started fresh. The old file is kept as “\(url.lastPathComponent)”.")
                case let .tooNew(format):
                    Text("These settings were saved by a newer RightHand (format \(format)). This version shows the standard menu and won’t change the file. Update RightHand to edit them.")
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.waiting)
            }
            .type(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            if case let .damaged(url) = notice {
                Button("Show File") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.containerRadius, style: .continuous))
    }
}
