import AppKit
import SwiftUI

/// The colour Screvia's own interface is tinted with: selection frames,
/// the capture hub, the permission guide, the editor's selection.
nonisolated enum AccentChoice: String, CaseIterable, Identifiable {
    case screvia
    case system
    case mint
    case coral
    case purple
    case pink
    case graphite

    /// UserDefaults key, shared by ScreviaSettings and the @AppStorage that
    /// carries the choice into every SwiftUI root.
    static let defaultsKey = "accentChoice"

    var id: String { rawValue }

    var displayName: String {
        L10n.text("accent.\(rawValue)")
    }

    var nsColor: NSColor {
        switch self {
        case .screvia: NSColor(srgbRed: 0.26, green: 0.56, blue: 0.98, alpha: 1)
        // Resolved when drawn, so it follows a change in System Settings.
        case .system: .controlAccentColor
        case .mint: NSColor(srgbRed: 0.20, green: 0.72, blue: 0.55, alpha: 1)
        case .coral: NSColor(srgbRed: 1.0, green: 0.43, blue: 0.28, alpha: 1)
        case .purple: NSColor(srgbRed: 0.58, green: 0.42, blue: 0.95, alpha: 1)
        case .pink: NSColor(srgbRed: 0.95, green: 0.38, blue: 0.62, alpha: 1)
        case .graphite: NSColor(srgbRed: 0.50, green: 0.53, blue: 0.58, alpha: 1)
        }
    }

    var color: Color {
        Color(nsColor: nsColor)
    }
}

private struct ScreviaAccentKey: EnvironmentKey {
    static let defaultValue = AccentChoice.screvia.color
}

extension EnvironmentValues {
    /// Read by views instead of a fixed colour, so previews get the default
    /// and the app gets whatever the user chose.
    var screviaAccent: Color {
        get { self[ScreviaAccentKey.self] }
        set { self[ScreviaAccentKey.self] = newValue }
    }
}

/// Reads the choice straight from UserDefaults, so every window picks up a
/// change from Settings at once without being handed ScreviaSettings.
private struct ScreviaAccentRoot: ViewModifier {
    @AppStorage(AccentChoice.defaultsKey) private var choice = AccentChoice.screvia.rawValue

    func body(content: Content) -> some View {
        let accent = (AccentChoice(rawValue: choice) ?? .screvia).color
        // Only the environment value, not .tint: tinted bordered buttons
        // draw their title in the accent on a faint fill, so standard push
        // buttons such as Settings' "Check Now" read as links instead.
        content
            .environment(\.screviaAccent, accent)
    }
}

extension View {
    /// Apply once at the root of each SwiftUI hierarchy Screvia hosts.
    func screviaAccented() -> some View {
        modifier(ScreviaAccentRoot())
    }
}

/// How the area and window selection overlays look. AppKit views draw it,
/// so it is passed in as a value rather than read from the environment.
nonisolated struct SelectionAppearance {
    var accent: NSColor
    var dimming: SelectionDimming
    var showsGuides: Bool

    static let standard = SelectionAppearance(
        accent: AccentChoice.screvia.nsColor,
        dimming: .standard,
        showsGuides: true
    )
}

nonisolated enum SelectionDimming: String, CaseIterable, Identifiable {
    case light
    case standard
    case dark

    var id: String { rawValue }

    var displayName: String {
        L10n.text("selectionDimming.\(rawValue)")
    }

    /// How much of the screen is shaded outside the selection.
    var opacity: CGFloat {
        switch self {
        case .light: 0.22
        case .standard: 0.42
        case .dark: 0.62
        }
    }
}
