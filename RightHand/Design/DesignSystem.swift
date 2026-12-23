import AppKit
import SwiftUI

// RightHand's design roles. The look is native macOS (docs/design-system.md): system colours and the person's
// accent colour, the system font in four sizes, a translucent window frame with one opaque rounded container,
// and Liquid Glass only on the top bar's controls. Views use these roles and never colour or size literals.

// MARK: - Colour

/// Colour roles, all system colours, so Dark Mode, Increase Contrast and the accent colour follow System Settings.
enum Tone {
    static let label = Color(nsColor: .labelColor)
    static let secondary = Color(nsColor: .secondaryLabelColor)
    static let tertiary = Color(nsColor: .tertiaryLabelColor)
    /// Hover fills and bar tracks.
    static let hover = Color(nsColor: .quaternaryLabelColor)
    static let separator = Color(nsColor: .separatorColor)
    /// The opaque container that holds every screen.
    static let container = Color(nsColor: .controlBackgroundColor)
    /// Selection and progress.
    static let accent = Color(nsColor: .controlAccentColor)
    /// The flat fill of the inspector panel.
    static let panel = Color(nsColor: .quaternaryLabelColor).opacity(0.6)
    static let good = Color(nsColor: .systemGreen)
    static let waiting = Color(nsColor: .systemOrange)
    static let bad = Color(nsColor: .systemRed)
}

// MARK: - Type

/// The four sizes of the system font RightHand uses. They grow with the person's text size choice
/// (View › Larger Text). Code in custom actions is the person's content and keeps the monospaced font.
enum TypeRole: Sendable {
    /// 11 pt: secondary text, captions, section headings.
    case subheadline
    /// 13 pt: almost everything.
    case body
    /// 13 pt semibold.
    case headline
    /// 15 pt: section and inspector titles.
    case title3
    /// 22 pt: used rarely.
    case title

    var size: CGFloat {
        switch self {
        case .subheadline: 11
        case .body, .headline: 13
        case .title3: 15
        case .title: 22
        }
    }

    var weight: Font.Weight {
        switch self {
        case .subheadline, .body: .regular
        case .headline, .title3: .semibold
        case .title: .bold
        }
    }
}

/// The person's text size (View › Larger Text and Smaller Text).
enum TextScale: Double, CaseIterable, Sendable {
    case standard = 1.0, larger = 1.15, largest = 1.3

    var title: String {
        switch self {
        case .standard: "Standard"
        case .larger: "Larger"
        case .largest: "Largest"
        }
    }

    static let defaultsKey = "textScale"
}

private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: TextScale = .standard
}

extension EnvironmentValues {
    var textScale: TextScale {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

private struct RoleFont: ViewModifier {
    @Environment(\.textScale) private var scale
    let role: TypeRole
    let weight: Font.Weight?

    func body(content: Content) -> some View {
        content.font(.system(size: (role.size * scale.rawValue).rounded(), weight: weight ?? role.weight))
    }
}

extension View {
    /// Sets text in the system font at one of the four roles.
    func type(_ role: TypeRole, weight: Font.Weight? = nil) -> some View {
        modifier(RoleFont(role: role, weight: weight))
    }
}

// MARK: - Space, shape, motion

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
}

enum Metrics {
    // The window frame (the Macloving main-window profile).
    static let sidebarWidth: CGFloat = 228
    static let containerMargin: CGFloat = 12
    static let containerRadius: CGFloat = 12
    static let trafficLightsInset: CGFloat = 46

    // The top bar inside the container.
    static let barControlHeight: CGFloat = 36
    static let barSpacing: CGFloat = 10
    static let barTop: CGFloat = 14
    static let barSide: CGFloat = 14
    static let barBottom: CGFloat = 10

    // Sidebar rows (the compact Macloving scale).
    static let sidebarRowHeight: CGFloat = 28
    static let sidebarRowRadius: CGFloat = 8
    static let sidebarInset: CGFloat = 12
    static let sidebarIcon: CGFloat = 14
    static let sidebarIconColumn: CGFloat = 18
    static let sidebarIconGap: CGFloat = 8

    // Content lists.
    static let rowHeight: CGFloat = 30
    static let rowRadius: CGFloat = 8
    static let childIndent: CGFloat = 22

    // The inspector: an inset, rounded, flat panel.
    static let inspectorWidth: CGFloat = 300
    static let inspectorRadius: CGFloat = 18
    static let inspectorPadding: CGFloat = 16

    static let windowMinimum = CGSize(width: 960, height: 640)
    static let windowDefault = CGSize(width: 1120, height: 760)
}

enum Motion {
    /// Moving a tool in the list.
    static let settle = Animation.spring(response: 0.28, dampingFraction: 0.86)

    /// The animation to use, or none when Reduce Motion is on.
    static func animation(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}
