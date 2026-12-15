import SwiftUI

/// Silhouette of the notch-hugging pill: flat along the top edge with small
/// concave flares that meet the display bezel, and rounded bottom corners.
nonisolated struct NotchPillShape: Shape {
    var topEarRadius: CGFloat = 6
    var bottomCornerRadius: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let ear = min(topEarRadius, rect.height / 2, rect.width / 4)
        let bottom = min(bottomCornerRadius, rect.height - ear, max(0, (rect.width - 2 * ear) / 2))

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + ear, y: rect.minY + ear),
            control: CGPoint(x: rect.minX + ear, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + ear, y: rect.maxY - bottom))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + ear + bottom, y: rect.maxY),
            control: CGPoint(x: rect.minX + ear, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - ear - bottom, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - ear, y: rect.maxY - bottom),
            control: CGPoint(x: rect.maxX - ear, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - ear, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

/// Recording status pill shown while a screen recording is in progress.
struct RecordingIndicatorView: View {
    static let topEarRadius: CGFloat = 6
    static let wingOuterPadding: CGFloat = 10
    static let wingInnerPadding: CGFloat = 8

    let elapsed: String
    let style: RecordingIndicatorStyle
    let onStop: () -> Void

    var body: some View {
        switch style {
        case .notch(let notchWidth, let wingWidth):
            notchBody(notchWidth: notchWidth, wingWidth: wingWidth)
        case .floating:
            floatingBody
        }
    }

    private func notchBody(notchWidth: CGFloat, wingWidth: CGFloat) -> some View {
        let shape = NotchPillShape(topEarRadius: Self.topEarRadius, bottomCornerRadius: 12)
        return HStack(spacing: 0) {
            Self.statusReadout(elapsed: elapsed)
                .padding(.leading, Self.topEarRadius + Self.wingOuterPadding)
                .padding(.trailing, Self.wingInnerPadding)
                .frame(width: wingWidth, alignment: .leading)

            Color.clear
                .frame(width: notchWidth)

            Self.stopButton(onStop: onStop)
                .padding(.leading, Self.wingInnerPadding)
                .padding(.trailing, Self.topEarRadius + Self.wingOuterPadding)
                .frame(width: wingWidth, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
        .background(Color.black, in: shape)
        .overlay {
            // Keep the top bezel junction pure black; only outline the lower
            // sides and bottom so the pill stays legible against dark full-screen apps.
            shape
                .stroke(.white.opacity(0.08), lineWidth: 1)
                .clipShape(shape)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .white, location: 0.35)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
    }

    private var floatingBody: some View {
        HStack(spacing: 10) {
            Self.statusReadout(elapsed: elapsed, reserveFiveDigitWidth: true)
            Self.stopButton(onStop: onStop)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background(ScreviaTheme.ink.opacity(0.94), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .fixedSize()
    }

    @ViewBuilder
    static func statusReadout(elapsed: String, reserveFiveDigitWidth: Bool = false) -> some View {
        HStack(spacing: 6) {
            RecordingPulseDot()
            if reserveFiveDigitWidth {
                ZStack(alignment: .leading) {
                    Text("00:00")
                        .hidden()
                    Text(elapsed)
                }
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
            } else {
                Text(elapsed)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    static func stopButton(onStop: @escaping () -> Void) -> some View {
        RecordingStopButton(onStop: onStop)
    }
}

private struct RecordingPulseDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        Circle()
            .fill(ScreviaTheme.signal)
            .frame(width: 8, height: 8)
            .opacity(dimmed ? 0.35 : 1)
            .onAppear {
                guard !reduceMotion else {
                    return
                }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    dimmed = true
                }
            }
    }
}

private struct RecordingStopButton: View {
    let onStop: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onStop) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(.white)
                    .frame(width: 8, height: 8)
                Text(L10n.text("recording.stopShort"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(
                ScreviaTheme.signal.opacity(isHovering ? 1 : 0.86),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(L10n.text("recording.stop"))
        .accessibilityLabel(L10n.text("recording.stop"))
    }
}

#if DEBUG
#Preview("Notch") {
    ZStack(alignment: .top) {
        LinearGradient(
            colors: [Color(red: 0.16, green: 0.24, blue: 0.38), Color(red: 0.08, green: 0.12, blue: 0.2)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        RecordingIndicatorView(
            elapsed: "0:42",
            style: .notch(notchWidth: 180, wingWidth: 94),
            onStop: {}
        )
        .frame(width: 180 + 94 * 2, height: 32)
    }
    .frame(width: 480, height: 120)
}

#Preview("No notch") {
    ZStack(alignment: .top) {
        LinearGradient(
            colors: [Color(red: 0.85, green: 0.89, blue: 0.95), Color(red: 0.72, green: 0.78, blue: 0.88)],
            startPoint: .top,
            endPoint: .bottom
        )
        RecordingIndicatorView(
            elapsed: "12:08",
            style: .floating,
            onStop: {}
        )
        .padding(.top, 24)
    }
    .frame(width: 320, height: 100)
}
#endif
