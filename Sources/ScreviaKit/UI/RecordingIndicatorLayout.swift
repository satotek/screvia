import AppKit
import CoreGraphics

/// Display dimensions needed to place the recording pill without depending
/// directly on `NSScreen`, so the geometry can be tested.
nonisolated struct ScreenNotchMetrics: Equatable {
    let frame: CGRect
    let visibleFrame: CGRect
    let safeAreaTop: CGFloat
    let auxiliaryTopLeftArea: CGRect?
    let auxiliaryTopRightArea: CGRect?

    @MainActor
    init(screen: NSScreen) {
        self.frame = screen.frame
        self.visibleFrame = screen.visibleFrame
        self.safeAreaTop = screen.safeAreaInsets.top
        self.auxiliaryTopLeftArea = screen.auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = screen.auxiliaryTopRightArea
    }

    init(
        frame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeftArea: CGRect?,
        auxiliaryTopRightArea: CGRect?
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
    }
}

nonisolated enum RecordingIndicatorStyle: Equatable {
    /// Hugs the hardware camera housing: flush with the screen's top edge,
    /// with equal wings on either side of the notch cutout.
    case notch(notchWidth: CGFloat, wingWidth: CGFloat)
    /// Floating capsule centred horizontally just below the menu bar.
    case floating
}

nonisolated struct RecordingIndicatorPlacement: Equatable {
    let frame: CGRect
    let style: RecordingIndicatorStyle
}

/// Computes the global AppKit frame and presentation style for the recording
/// pill on a display with or without a hardware notch.
nonisolated enum RecordingIndicatorLayout {
    static let minimumNotchHeight: CGFloat = 32
    static let floatingTopGap: CGFloat = 10

    /// The camera housing rectangle in AppKit global screen coordinates, or
    /// nil when the display has no notch.
    static func notchRect(in metrics: ScreenNotchMetrics) -> CGRect? {
        guard
            metrics.safeAreaTop > 0,
            let topLeft = metrics.auxiliaryTopLeftArea,
            let topRight = metrics.auxiliaryTopRightArea,
            topLeft.width > 0,
            topRight.width > 0,
            topRight.minX > topLeft.maxX
        else {
            return nil
        }
        return CGRect(
            x: topLeft.maxX,
            y: metrics.frame.maxY - metrics.safeAreaTop,
            width: topRight.minX - topLeft.maxX,
            height: metrics.safeAreaTop
        )
    }

    static func placement(
        for metrics: ScreenNotchMetrics,
        notchWingWidth: CGFloat,
        floatingSize: CGSize
    ) -> RecordingIndicatorPlacement {
        if let notch = notchRect(in: metrics) {
            let maxLeftWing = max(0, notch.minX - metrics.frame.minX)
            let maxRightWing = max(0, metrics.frame.maxX - notch.maxX)
            let wingWidth = min(max(0, notchWingWidth), min(maxLeftWing, maxRightWing)).rounded()
            let totalWidth = (notch.width + wingWidth * 2).rounded()
            let height = max(notch.height, minimumNotchHeight).rounded()
            let x = (notch.midX - totalWidth / 2).rounded()
            let y = (metrics.frame.maxY - height).rounded()
            return RecordingIndicatorPlacement(
                frame: CGRect(x: x, y: y, width: totalWidth, height: height),
                style: .notch(notchWidth: notch.width, wingWidth: wingWidth)
            )
        }

        let width = min(floatingSize.width, metrics.frame.width).rounded()
        let height = floatingSize.height.rounded()
        let x = (metrics.frame.midX - width / 2).rounded()
        let y = (metrics.visibleFrame.maxY - height - floatingTopGap).rounded()
        return RecordingIndicatorPlacement(
            frame: CGRect(x: x, y: y, width: width, height: height),
            style: .floating
        )
    }
}
