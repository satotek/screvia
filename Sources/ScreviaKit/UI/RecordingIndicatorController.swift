import AppKit
import Combine
import SwiftUI

/// Owns the floating recording pill shown at the MacBook notch (or centred
/// below the menu bar on displays without a notch) while a recording runs.
final class RecordingIndicatorController {
    private final class Model: ObservableObject {
        @Published var elapsed: String = RecordingMath.elapsedLabel(0)
    }

    private struct HostView: View {
        @ObservedObject var model: Model
        let style: RecordingIndicatorStyle
        let onStop: () -> Void

        var body: some View {
            RecordingIndicatorView(
                elapsed: model.elapsed,
                style: style,
                onStop: onStop
            )
        }
    }

    private var panel: RecordingIndicatorPanel?
    private var hostingView: NSHostingView<HostView>?
    private var model: Model?
    private var screenMetrics: ScreenNotchMetrics?
    private var style: RecordingIndicatorStyle?
    private var timer: Timer?
    private var lastElapsedCount = 0

    /// Shows the pill on `screen` and returns its window number so
    /// `ScreenRecorder` can exclude it from the captured stream.
    @discardableResult
    func show(on screen: NSScreen, onStop: @escaping () -> Void) -> Int? {
        hide()

        let metrics = ScreenNotchMetrics(screen: screen)
        let model = Model()
        let wingWidth = Self.measuredNotchWingWidth()
        let floatingSize = Self.measuredFloatingSize(elapsed: "00:00", onStop: onStop)
        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: wingWidth,
            floatingSize: floatingSize
        )

        let hosting = NSHostingView(
            rootView: HostView(model: model, style: placement.style, onStop: onStop)
        )
        // Measured once here (as in ToastController) so SwiftUI updates to the
        // elapsed time never trigger AppKit auto-resize feedback loops.
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: placement.frame.size)

        let panel = RecordingIndicatorPanel(
            contentRect: placement.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The floating capsule casts a native shadow; the notch pill fuses
        // flat with the physical bezel.
        panel.hasShadow = placement.style == .floating
        // One level above the menu bar so the pill sits cleanly over the top
        // bar area without obscuring pop-up menus or alerts.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // NSPanel defaults to hiding when the app deactivates; the pill must
        // stay visible while the user records other apps.
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = hosting
        panel.setFrame(placement.frame, display: true)
        panel.orderFrontRegardless()

        self.panel = panel
        self.hostingView = hosting
        self.model = model
        self.screenMetrics = metrics
        self.style = placement.style
        self.lastElapsedCount = model.elapsed.count

        return panel.windowNumber > 0 ? panel.windowNumber : nil
    }

    /// Updates the elapsed time label every second starting from `startDate`.
    func startTimer(since startDate: Date) {
        timer?.invalidate()
        updateElapsed(since: startDate)

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateElapsed(since: startDate)
            }
        }
        // `.common` keeps the clock advancing while tracking menus or dragging.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        model = nil
        screenMetrics = nil
        style = nil
        lastElapsedCount = 0
    }

    private func updateElapsed(since startDate: Date) {
        guard let model else {
            return
        }
        let label = RecordingMath.elapsedLabel(Date().timeIntervalSince(startDate))
        model.elapsed = label

        // If a floating capsule grows past 59:59 into h:mm:ss, widen and
        // re-centre it once so the digits never truncate.
        if style == .floating,
           label.count > lastElapsedCount,
           let panel,
           let hostingView,
           let metrics = screenMetrics {
            let needed = hostingView.fittingSize
            if needed.width > panel.frame.width {
                let placement = RecordingIndicatorLayout.placement(
                    for: metrics,
                    notchWingWidth: 0,
                    floatingSize: needed
                )
                hostingView.frame = NSRect(origin: .zero, size: placement.frame.size)
                panel.setFrame(placement.frame, display: true)
                panel.invalidateShadow()
            }
        }
        lastElapsedCount = label.count
    }

    private static func measuredNotchWingWidth() -> CGFloat {
        // Reserve width for an hour-scale timestamp and the localised stop
        // button so the notch wings stay symmetric and never resize.
        let leftHost = NSHostingView(rootView: RecordingIndicatorView.statusReadout(elapsed: "0:00:00"))
        leftHost.sizingOptions = []
        let rightHost = NSHostingView(rootView: RecordingIndicatorView.stopButton(onStop: {}))
        rightHost.sizingOptions = []

        let contentWidth = max(leftHost.fittingSize.width, rightHost.fittingSize.width)
        let chromePadding = RecordingIndicatorView.topEarRadius
            + RecordingIndicatorView.wingOuterPadding
            + RecordingIndicatorView.wingInnerPadding
        return ceil(contentWidth + chromePadding)
    }

    private static func measuredFloatingSize(elapsed: String, onStop: @escaping () -> Void) -> CGSize {
        let host = NSHostingView(
            rootView: RecordingIndicatorView(elapsed: elapsed, style: .floating, onStop: onStop)
        )
        host.sizingOptions = []
        let size = host.fittingSize
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }
}

/// Borderless panel that allows positioning flush with the top of the screen
/// across the menu bar / notch area without AppKit clamping it to `visibleFrame`.
private final class RecordingIndicatorPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
