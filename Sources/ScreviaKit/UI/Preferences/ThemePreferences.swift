import SwiftUI

struct ThemePreferences: View {
    @ObservedObject var settings: ScreviaSettings

    var body: some View {
        PreferencesRow(L10n.text("preferences.accentColor")) {
            AccentSwatches(selection: $settings.accentChoice)
            PreferencesHint(L10n.text("preferences.accentColorHint"))
        }

        PreferencesSeparator()

        PreferencesRow(L10n.text("preferences.selectionOverlay")) {
            Picker(L10n.text("preferences.selectionDimming"), selection: $settings.selectionDimming) {
                ForEach(SelectionDimming.allCases) { dimming in
                    Text(dimming.displayName).tag(dimming)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()

            Toggle(L10n.text("preferences.showsSelectionGuides"), isOn: $settings.showsSelectionGuides)
        }

        PreferencesRow(L10n.text("preferences.themePreview")) {
            SelectionOverlayPreview(
                accent: settings.accentChoice.color,
                dimming: settings.selectionDimming,
                showsGuides: settings.showsSelectionGuides
            )
        }
    }
}

/// A row of colour dots, as phones' theme pickers have: the colour is the
/// choice, so it is shown rather than named, with the name under the
/// chosen one.
private struct AccentSwatches: View {
    @Binding var selection: AccentChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ForEach(AccentChoice.allCases) { choice in
                    Button {
                        selection = choice
                    } label: {
                        swatch(for: choice)
                    }
                    .buttonStyle(.plain)
                    .help(choice.displayName)
                    .accessibilityLabel(choice.displayName)
                    .accessibilityAddTraits(selection == choice ? .isSelected : [])
                }
            }

            Text(selection.displayName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func swatch(for choice: AccentChoice) -> some View {
        let isSelected = selection == choice
        return ZStack {
            Circle()
                .fill(choice.color)
            if choice == .system {
                // System follows whatever is set in System Settings, which a
                // single dot cannot show; the half-moon marks it as "auto".
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            if isSelected, choice != .system {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 1)
            }
        }
        .frame(width: 22, height: 22)
        .padding(3)
        .overlay {
            Circle()
                .strokeBorder(isSelected ? choice.color : .clear, lineWidth: 2)
        }
        .contentShape(Circle())
    }
}

/// What area selection will look like: a dimmed "screen" with a clear,
/// framed selection and, if on, the guides through its corner.
struct SelectionOverlayPreview: View {
    let accent: Color
    let dimming: SelectionDimming
    let showsGuides: Bool

    var body: some View {
        Canvas { context, size in
            let screen = CGRect(origin: .zero, size: size)
            context.fill(
                Path(screen),
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.85), Color(white: 0.62)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)
                )
            )
            // Stand-ins for windows on the screen, so the dimming has
            // something to dim.
            for (index, window) in [
                CGRect(x: 0.08, y: 0.12, width: 0.46, height: 0.5),
                CGRect(x: 0.42, y: 0.38, width: 0.5, height: 0.5)
            ].enumerated() {
                let rect = CGRect(
                    x: window.minX * size.width,
                    y: window.minY * size.height,
                    width: window.width * size.width,
                    height: window.height * size.height
                )
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 5),
                    with: .color(index == 0 ? Color(white: 0.98) : Color(white: 0.3))
                )
            }

            let selection = CGRect(
                x: size.width * 0.3,
                y: size.height * 0.24,
                width: size.width * 0.38,
                height: size.height * 0.42
            )
            var outside = Path(screen)
            outside.addRect(selection)
            context.fill(outside, with: .color(.black.opacity(dimming.opacity)), style: FillStyle(eoFill: true))

            if showsGuides {
                var guides = Path()
                guides.move(to: CGPoint(x: 0, y: selection.minY))
                guides.addLine(to: CGPoint(x: size.width, y: selection.minY))
                guides.move(to: CGPoint(x: selection.minX, y: 0))
                guides.addLine(to: CGPoint(x: selection.minX, y: size.height))
                context.stroke(guides, with: .color(.white.opacity(0.35)), lineWidth: 0.75)
            }

            let frame = Path(selection)
            context.stroke(frame, with: .color(.white.opacity(0.85)), lineWidth: 3)
            context.stroke(frame, with: .color(accent), lineWidth: 1.5)
        }
        .frame(width: 220, height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(ScreviaTheme.hairline, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Theme") {
    PreferencesGrid {
        ThemePreferences(settings: ScreviaSettings(defaults: UserDefaults(suiteName: "ThemePreview")!))
    }
    .padding(24)
}

#Preview("Selection preview — dark, coral") {
    SelectionOverlayPreview(accent: AccentChoice.coral.color, dimming: .dark, showsGuides: false)
        .padding()
}
#endif
