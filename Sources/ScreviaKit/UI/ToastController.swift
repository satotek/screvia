import AppKit
import SwiftUI

struct ToastAction: Identifiable {
    static let maxCount = 2

    let id: UUID
    let title: String
    let systemImage: String?
    let accessibilityLabel: String
    let handler: () -> Void

    init(
        id: UUID = UUID(),
        title: String,
        systemImage: String? = nil,
        accessibilityLabel: String? = nil,
        handler: @escaping () -> Void
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel ?? title
        self.handler = handler
    }

    static func clamped(_ actions: [ToastAction]) -> [ToastAction] {
        Array(actions.prefix(maxCount))
    }
}

nonisolated enum ToastTiming {
    static let passiveDuration: Duration = .seconds(1.6)
    static let actionableDuration: Duration = .seconds(4)
    static let hoverExitGraceDuration: Duration = .seconds(1.2)

    static func initialDuration(hasActions: Bool) -> Duration {
        hasActions ? actionableDuration : passiveDuration
    }
}

/// A brief message near the top of the screen under the pointer, optionally
/// carrying up to two inline actions without stealing focus from the
/// frontmost app.
final class ToastController {
    private var panel: NSPanel?
    private var hosting: ToastHostingView?
    private var dismissTask: Task<Void, Never>?
    private var currentSymbol = ""
    private var currentActions: [ToastAction] = []
    private var isHovered = false

    func show(_ message: String, symbol: String, actions: [ToastAction] = []) {
        dismiss()

        let actions = ToastAction.clamped(actions)
        let hasActions = !actions.isEmpty
        let hosting = ToastHostingView(
            rootView: ToastView(message: message, symbol: symbol, actions: actions)
        )
        // Measured once here. Left to size the panel itself, the hosting
        // view kept re-measuring while toasts replaced each other, as Tab
        // pressed over several colours does, until AppKit aborted with too
        // many constraint passes.
        hosting.sizingOptions = []
        let size = hosting.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = !hasActions
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hosting

        if hasActions {
            hosting.onHoverChanged = { [weak self] hovering in
                self?.handleHoverChanged(hovering)
            }
        }

        if let screen = ScreenUtilities.screenAtMouse() ?? NSScreen.main {
            panel.setFrameOrigin(Self.origin(for: size, on: screen))
        }
        panel.orderFrontRegardless()

        self.panel = panel
        self.hosting = hosting
        currentSymbol = symbol
        currentActions = actions
        announce(message)
        scheduleDismiss(after: ToastTiming.initialDuration(hasActions: hasActions))
    }

    /// Replaces the visible toast's content in place so an inline action can
    /// cycle its output without flashing a new panel.
    func update(_ message: String, symbol: String? = nil, actions: [ToastAction]? = nil) {
        guard let panel, let hosting else {
            if let symbol {
                show(message, symbol: symbol, actions: actions ?? [])
            }
            return
        }

        let nextSymbol = symbol ?? currentSymbol
        let nextActions = actions.map(ToastAction.clamped) ?? currentActions
        let hasActions = !nextActions.isEmpty

        currentSymbol = nextSymbol
        currentActions = nextActions
        hosting.rootView = ToastView(message: message, symbol: nextSymbol, actions: nextActions)
        let size = hosting.fittingSize

        panel.ignoresMouseEvents = !hasActions
        hosting.onHoverChanged = hasActions
            ? { [weak self] hovering in
                self?.handleHoverChanged(hovering)
            }
            : nil

        if let screen = panel.screen ?? ScreenUtilities.screenAtMouse() ?? NSScreen.main {
            let frame = NSRect(origin: Self.origin(for: size, on: screen), size: size)
            panel.setFrame(frame, display: true)
        } else {
            panel.setContentSize(size)
        }

        announce(message)
        if !hasActions {
            isHovered = false
            scheduleDismiss(after: ToastTiming.passiveDuration)
        } else if !isHovered {
            scheduleDismiss(after: ToastTiming.actionableDuration)
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        isHovered = false
        hosting?.onHoverChanged = nil
        panel?.orderOut(nil)
        panel = nil
        hosting = nil
        currentActions = []
    }

    func announce(_ message: String) {
        guard let app = NSApp else {
            return
        }
        NSAccessibility.post(
            element: app,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    private func handleHoverChanged(_ hovering: Bool) {
        guard !currentActions.isEmpty else {
            return
        }
        isHovered = hovering
        if hovering {
            dismissTask?.cancel()
            dismissTask = nil
        } else {
            scheduleDismiss(after: ToastTiming.hoverExitGraceDuration)
        }
    }

    private func scheduleDismiss(after duration: Duration) {
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else {
                return
            }
            self?.dismiss()
        }
    }

    private static func origin(for size: NSSize, on screen: NSScreen) -> NSPoint {
        let frame = screen.visibleFrame
        let centeredX = frame.midX - size.width / 2
        let clampedX = min(max(centeredX, frame.minX), max(frame.minX, frame.maxX - size.width))
        return NSPoint(x: clampedX, y: frame.maxY - size.height - 24)
    }
}

/// Tracks hover even while another app is active so hovering an actionable
/// toast pauses dismissal without activating Screvia, and accepts the first
/// click directly without requiring an activating click first.
private final class ToastHostingView: NSHostingView<ToastView> {
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        onHoverChanged != nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if hoverTrackingArea == nil {
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            hoverTrackingArea = area
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChanged?(false)
    }
}

struct ToastView: View {
    let message: String
    let symbol: String
    let actions: [ToastAction]

    init(message: String, symbol: String, actions: [ToastAction] = []) {
        self.message = message
        self.symbol = symbol
        self.actions = ToastAction.clamped(actions)
    }

    var body: some View {
        HStack(spacing: 10) {
            Label(message, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .fixedSize()

            if !actions.isEmpty {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 1, height: 16)
                    .accessibilityHidden(true)

                HStack(spacing: 6) {
                    ForEach(actions) { action in
                        ToastActionButton(action: action)
                    }
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, actions.isEmpty ? 16 : 8)
        .padding(.vertical, actions.isEmpty ? 10 : 6)
        .background(.regularMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        }
        .padding(12)
    }
}

private struct ToastActionButton: View {
    let action: ToastAction
    @State private var isHovering = false

    var body: some View {
        Button(action: action.handler) {
            HStack(spacing: 4) {
                if let systemImage = action.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(action.title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                isHovering ? Color.primary.opacity(0.14) : Color.primary.opacity(0.07),
                in: Capsule()
            )
            .overlay {
                Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(action.accessibilityLabel)
        .onHover { isHovering = $0 }
    }
}

#if DEBUG
#Preview("Toast — no actions") {
    ToastView(message: "Copied to clipboard", symbol: "doc.on.doc.fill")
}

#Preview("Toast — 1 action") {
    ToastView(
        message: "Copied #117BFB",
        symbol: "eyedropper",
        actions: [
            ToastAction(
                title: "CSS",
                systemImage: "arrow.triangle.2.circlepath",
                accessibilityLabel: "Copy as CSS",
                handler: {}
            )
        ]
    )
}

#Preview("Toast — 2 actions") {
    ToastView(
        message: "Copied 42 characters",
        symbol: "text.viewfinder",
        actions: [
            ToastAction(
                title: "Undo",
                systemImage: "arrow.uturn.backward",
                accessibilityLabel: "Undo copy",
                handler: {}
            ),
            ToastAction(
                title: "Edit",
                systemImage: "pencil",
                accessibilityLabel: "Edit copied text",
                handler: {}
            )
        ]
    )
}
#endif
