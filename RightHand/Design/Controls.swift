import AppKit
import RightHandCore
import SwiftUI

// RightHand's shared building blocks: the window frame, the top bar, the inspector panel and list rows. They
// use native controls and roles; one component owns each inset so screens never invent their own.

// MARK: - Icons

/// An icon as its SF Symbol, sized like text. The colour is the current foreground style unless one is given.
struct GlyphView: View {
    let name: GlyphName
    var size: CGFloat = 13
    var color: Color? = nil

    var body: some View {
        Image(systemName: name.symbolName)
            .font(.system(size: size))
            .foregroundStyle(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.foreground))
            .accessibilityHidden(true)
    }
}

// MARK: - Window frame

/// The translucent surface behind the sidebar and around the container.
struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The opaque rounded container that holds a screen.
struct ContainerSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.containerRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Tone.container, in: shape)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.02), radius: 5, y: 1)
    }
}

// MARK: - Top bar

/// Drawn first inside each screen: the title on the leading side, grouped glass controls on the trailing side.
struct TopBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GlassEffectContainer(spacing: Metrics.barSpacing) {
            HStack(spacing: Metrics.barSpacing) { content }
        }
        .padding(.horizontal, Metrics.barSide)
        .padding(.top, Metrics.barTop)
        .padding(.bottom, Metrics.barBottom)
        .frame(maxWidth: .infinity)
    }
}

/// A screen's title with a one-line subtitle under it.
struct BarTitle: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).type(.headline).foregroundStyle(Tone.label).accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).type(.subheadline).foregroundStyle(Tone.secondary).lineLimit(1)
            }
        }
        .layoutPriority(1)
    }
}

/// Related bar buttons in one glass capsule.
struct BarGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .padding(.horizontal, 3)
            .frame(height: Metrics.barControlHeight)
            .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// A button inside a bar group: an icon (and sometimes a word) on a capsule that lights on hover.
struct BarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(.body, weight: .medium)
            .labelStyle(.iconOnly)
            .padding(.horizontal, 8)
            .frame(minWidth: 32, minHeight: Metrics.barControlHeight - 6)
            .opacity(isEnabled ? 1 : 0.35)
            .background(isHovered && isEnabled ? Tone.hover : .clear, in: Capsule())
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }
}

/// The same button with its word showing beside the icon.
struct BarLabeledButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(.body, weight: .medium)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 10)
            .frame(minHeight: Metrics.barControlHeight - 6)
            .opacity(isEnabled ? 1 : 0.35)
            .background(isHovered && isEnabled ? Tone.hover : .clear, in: Capsule())
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }
}

// MARK: - Inspector

extension View {
    /// The Macloving inspector: an inset, rounded, flat panel (no glass, no border, no shadow).
    func inspectorPanel() -> some View {
        background(Tone.panel, in: RoundedRectangle(cornerRadius: Metrics.inspectorRadius, style: .continuous))
    }
}

// MARK: - Lists

/// The background of a selectable row: the accent selection while the window is key, the quieter unemphasized
/// selection when it isn't, and a light fill on hover.
struct RowBackground: View {
    let isSelected: Bool
    let isHovered: Bool
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
            .fill(fill)
    }

    private var fill: Color {
        if isSelected {
            return Color(nsColor: activeState == .inactive ? .unemphasizedSelectedContentBackgroundColor : .selectedContentBackgroundColor)
        }
        return isHovered ? Tone.hover.opacity(0.5) : .clear
    }
}

/// Text and icon colours on a row, so a selected row stays legible in both window states.
struct RowInk {
    let isSelected: Bool
    let activeState: ControlActiveState

    var primary: Color {
        isSelected && activeState != .inactive ? Color(nsColor: .alternateSelectedControlTextColor) : Tone.label
    }

    var secondary: Color {
        isSelected && activeState != .inactive ? Color(nsColor: .alternateSelectedControlTextColor).opacity(0.8) : Tone.secondary
    }
}

/// A small heading over a group in a list or the inspector.
struct SectionHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .type(.subheadline, weight: .semibold)
            .foregroundStyle(Tone.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Small pieces

/// A status dot with its word, so state never depends on colour alone.
struct StatusBadge: View {
    enum Kind { case good, bad, waiting }
    let kind: Kind
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: kind == .good ? "circle.fill" : kind == .bad ? "circle" : "circle.dashed")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(color)
            Text(text).type(.body)
                .foregroundStyle(Tone.label)
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch kind {
        case .good: Tone.good
        case .bad: Tone.bad
        case .waiting: Tone.waiting
        }
    }
}

/// Lays small controls out in rows that wrap.
struct FlowRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
