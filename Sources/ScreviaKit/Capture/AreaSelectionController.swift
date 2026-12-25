import AppKit

final class AreaSelectionController {
    private var windows: [SelectionWindow] = []
    private var completion: ((CGRect, NSScreen) -> Void)?
    private var onCancel: (() -> Void)?
    private var onSwitchToWindow: (() -> Void)?
    private var snapEngine: ElementSnapEngine?
    private var primaryScreenHeight: CGFloat = 0

    /// `hint` is shown at the top of each screen. With `snapsToElements`,
    /// hovering highlights the UI element under the pointer (when Accessibility
    /// is already granted; never prompts) so a click captures it and scrolling
    /// walks to parent/child elements. With `selectsScreenOnClick`, a click
    /// without a drag selects the whole screen it is on instead of cancelling
    /// (and snapping stays off). A screen with a still in `stills` shows that
    /// still under the overlay instead of what is live on it, so the selection
    /// is made on the screen as it was. With `onSwitchToWindow`, Space takes
    /// the overlay down and calls it instead of `onCancel`, as in ⌘⇧4.
    func start(
        showsLoupe: Bool = true,
        snapsToElements: Bool = false,
        appearance: SelectionAppearance = .standard,
        hint: String? = nil,
        selectsScreenOnClick: Bool = false,
        stills: [CGDirectDisplayID: CGImage] = [:],
        onSwitchToWindow: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        completion: @escaping (CGRect, NSScreen) -> Void
    ) {
        guard !NSScreen.screens.isEmpty else {
            onCancel?()
            return
        }

        self.completion = completion
        self.onCancel = onCancel
        self.onSwitchToWindow = onSwitchToWindow
        primaryScreenHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.screens.first?.frame.height
            ?? 0

        // Never prompt for Accessibility during area selection; without trust,
        // snapping stays silently off. Recordings use click-to-select-screen,
        // so snapping is also disabled whenever `selectsScreenOnClick` is set.
        let isSnappingActive = snapsToElements && !selectsScreenOnClick && ElementSnapEngine.isAvailable
        snapEngine = isSnappingActive ? ElementSnapEngine() : nil
        let hints = [
            hint ?? (isSnappingActive ? L10n.text("selection.elementSnapHint") : nil),
            onSwitchToWindow == nil ? nil : L10n.text("selection.switchToWindowHint")
        ].compactMap { $0 }
        let resolvedHint = hints.isEmpty ? nil : hints.joined(separator: "  ·  ")

        var initialLookup: (point: CGPoint, screen: NSScreen, view: AreaSelectionView)?

        windows = NSScreen.screens.map { screen in
            let selectionView = AreaSelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            selectionView.hint = resolvedHint
            selectionView.overlayStyle = appearance
            selectionView.selectsScreenOnClick = selectsScreenOnClick
            selectionView.setAccessibilityElement(false)
            let still = ScreenUtilities.displayID(for: screen).flatMap { stills[$0] }
            if let still, showsLoupe {
                selectionView.loupe = SelectionLoupe(screenImage: still, screenSize: screen.frame.size)
            }
            // So the crosshair and loupe show before the pointer first moves.
            let mouse = NSEvent.mouseLocation
            if screen.frame.contains(mouse) {
                let localPoint = CGPoint(x: mouse.x - screen.frame.minX, y: mouse.y - screen.frame.minY)
                selectionView.showPointer(at: localPoint)
                if isSnappingActive {
                    initialLookup = (localPoint, screen, selectionView)
                }
            }
            if isSnappingActive {
                selectionView.onPointerMoved = { [weak self, weak selectionView] point in
                    guard let self, let selectionView else {
                        return
                    }
                    self.lookupElement(at: point, on: screen, in: selectionView)
                }
            }
            selectionView.onSelection = { [weak self] selection in
                self?.finish(selection: selection, on: screen)
            }
            selectionView.onCancel = { [weak self] in
                self?.cancel()
            }
            selectionView.onSpace = { [weak self] in
                self?.switchToWindow()
            }

            let selectionWindow = SelectionWindow(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            selectionWindow.backgroundColor = .clear
            selectionWindow.isOpaque = false
            selectionWindow.hasShadow = false
            selectionWindow.level = .screenSaver
            selectionWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            selectionWindow.contentView = still.map { Self.frozenBackground($0, under: selectionView) } ?? selectionView
            selectionWindow.isReleasedWhenClosed = false
            selectionWindow.setAccessibilityElement(false)
            // A panel's default; it would hide the overlay whenever Screvia
            // is not the active app, which is now most of the time.
            selectionWindow.hidesOnDeactivate = false
            return selectionWindow
        }

        // Not activating Screvia leaves the app underneath active, so a
        // menu bar app's popover stays open to be captured; it closes
        // as soon as its app resigns active.
        windows.forEach { $0.orderFrontRegardless() }
        if let activeWindow = windows.first(where: { window in
            window.frame.contains(NSEvent.mouseLocation)
        }) ?? windows.first {
            activeWindow.makeKeyAndOrderFront(nil)
            activeWindow.makeFirstResponder(Self.selectionView(in: activeWindow))
        }
        if let initialLookup {
            lookupElement(at: initialLookup.point, on: initialLookup.screen, in: initialLookup.view)
        }
        if showsLoupe {
            loadLoupes()
        }
    }

    /// Queries the Accessibility element under `point` on `screen`.
    ///
    /// Note: `frozenBackground` displays a still taken before the overlay
    /// appeared, whereas Accessibility reports live UI geometry. If an app's
    /// live layout moved or an open menu dismissed since the still was captured,
    /// we accept AX's live frame as-is — the highlight shows the exact area a
    /// click would capture, and dragging always lets the user pick manually.
    private func lookupElement(at point: CGPoint, on screen: NSScreen, in view: AreaSelectionView) {
        for window in windows {
            if let other = Self.selectionView(in: window), other !== view {
                other.clearSnap()
            }
        }
        snapEngine?.lookup(
            viewPoint: point,
            screenFrame: screen.frame,
            primaryScreenHeight: primaryScreenHeight
        ) { [weak view] candidates in
            view?.updateSnapCandidates(candidates)
        }
    }

    /// Gives each screen's overlay a still of that screen for the loupe,
    /// taken without the overlays, which would darken it. It arrives a
    /// moment after the overlay; until then the crosshair shows alone.
    private func loadLoupes() {
        // Without permission, asking now would interrupt the selection.
        guard CGPreflightScreenCaptureAccess() else {
            return
        }
        let overlays = windows.map(\.windowNumber)
        for window in windows {
            guard
                let view = Self.selectionView(in: window),
                view.loupe == nil,
                let screen = window.screen,
                let displayID = ScreenUtilities.displayID(for: screen)
            else {
                continue
            }
            let screenSize = screen.frame.size
            Task {
                guard let image = try? await CaptureService.screenImage(displayID: displayID, excludingWindows: overlays) else {
                    return
                }
                view.loupe = SelectionLoupe(screenImage: image, screenSize: screenSize)
                view.needsDisplay = true
            }
        }
    }

    /// A view showing `still` with `selectionView` over it. The selection
    /// view clears the selected area to show what is under it, here the
    /// still rather than the live screen.
    private static func frozenBackground(_ still: CGImage, under selectionView: AreaSelectionView) -> NSView {
        let background = NSView(frame: selectionView.frame)
        background.wantsLayer = true
        background.layer?.contents = still
        background.layer?.contentsGravity = .resize
        selectionView.autoresizingMask = [.width, .height]
        background.addSubview(selectionView)
        return background
    }

    private static func selectionView(in window: NSWindow) -> AreaSelectionView? {
        window.contentView as? AreaSelectionView
            ?? window.contentView?.subviews.lazy.compactMap { $0 as? AreaSelectionView }.first
    }

    private func finish(selection: CGRect, on screen: NSScreen) {
        guard let completion else {
            cancel()
            return
        }

        snapEngine?.invalidate()
        snapEngine = nil
        windows.forEach { $0.orderOut(nil) }
        windows = []
        self.completion = nil
        onCancel = nil
        onSwitchToWindow = nil
        completion(selection, screen)
    }

    private func switchToWindow() {
        guard let onSwitchToWindow else {
            return
        }
        // The capture goes on in the other overlay, so it is not cancelled.
        onCancel = nil
        cancel()
        onSwitchToWindow()
    }

    func cancel() {
        snapEngine?.invalidate()
        snapEngine = nil
        windows.forEach { $0.orderOut(nil) }
        windows = []
        completion = nil
        onSwitchToWindow = nil
        let onCancel = onCancel
        self.onCancel = nil
        onCancel?()
    }
}

private final class SelectionWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class AreaSelectionView: NSView {
    var onSelection: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    var onSpace: (() -> Void)?
    var onPointerMoved: ((CGPoint) -> Void)?
    var loupe: SelectionLoupe?
    var hint: String?
    var selectsScreenOnClick = false
    var overlayStyle = SelectionAppearance.standard

    private var startPoint: CGPoint?
    private var currentPoint: CGPoint?
    private var cursorPoint: CGPoint?
    private var snapHierarchy = ElementSnapHierarchy()
    private var scrollAccumulator = ScrollStepAccumulator()

    override var acceptsFirstResponder: Bool { true }

    // Screvia is not active while selecting, and the first click is the
    // selection's first corner.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        super.updateTrackingAreas()
    }

    func updateSnapCandidates(_ candidates: [ElementSnapCandidate]) {
        guard startPoint == nil else {
            return
        }
        let previous = snapHierarchy.currentFrame
        snapHierarchy.update(candidates: candidates)
        if snapHierarchy.currentFrame != previous {
            needsDisplay = true
        }
    }

    func clearSnap() {
        guard snapHierarchy.currentFrame != nil else {
            return
        }
        snapHierarchy.reset()
        scrollAccumulator.reset()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        NSColor.black.withAlphaComponent(overlayStyle.dimming.opacity).setFill()
        bounds.fill()

        if isDragging, let selection = selectionRect {
            NSColor.clear.setFill()
            NSGraphicsContext.current?.compositingOperation = .clear
            selection.fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver

            // The accent over a white halo, as in the editor, so the frame
            // shows on light and dark content and carries the chosen colour.
            let border = NSBezierPath(rect: selection)
            NSColor.white.withAlphaComponent(0.85).setStroke()
            border.lineWidth = 3.5
            border.stroke()
            overlayStyle.accent.setStroke()
            border.lineWidth = 1.75
            border.stroke()

            drawSizeLabel(for: selection)
            drawHint()
            drawLoupe(selectionSize: selection.size)
            return
        }

        if let snapped = snapHierarchy.currentFrame {
            drawSnapHighlight(for: snapped)
        }
        drawHint()
        drawCrosshair(at: cursorPoint)
        drawLoupe(selectionSize: nil)
    }

    private func drawSnapHighlight(for rect: CGRect) {
        let accent = overlayStyle.accent

        NSColor.clear.setFill()
        NSGraphicsContext.current?.compositingOperation = .clear
        rect.fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver

        accent.withAlphaComponent(0.16).setFill()
        rect.fill()

        accent.setStroke()
        let border = NSBezierPath(rect: rect.insetBy(dx: 0.75, dy: 0.75))
        border.lineWidth = 1.5
        border.stroke()

        drawSizeLabel(for: rect)
    }

    private func drawSizeLabel(for rect: CGRect) {
        let dimensions = L10n.format(
            "selection.size",
            Int(rect.width.rounded()),
            Int(rect.height.rounded())
        )
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
            .shadow: Self.textShadow
        ]
        let labelSize = dimensions.size(withAttributes: attributes)
        let clampedX = min(
            max(rect.midX - labelSize.width / 2, bounds.minX + 8),
            max(bounds.minX + 8, bounds.maxX - labelSize.width - 8)
        )
        let labelY: CGFloat
        if rect.maxY + labelSize.height + 10 < bounds.maxY {
            labelY = rect.maxY + 8
        } else if rect.minY - labelSize.height - 10 > bounds.minY {
            labelY = rect.minY - labelSize.height - 8
        } else {
            labelY = rect.maxY - labelSize.height - 8
        }
        dimensions.draw(at: CGPoint(x: clampedX, y: labelY), withAttributes: attributes)
    }

    private func drawHint() {
        guard let hint else {
            return
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92),
            .shadow: Self.textShadow
        ]
        let size = hint.size(withAttributes: attributes)
        hint.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.maxY - 64), withAttributes: attributes)
    }

    private static var textShadow: NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.65)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        return shadow
    }

    private func drawLoupe(selectionSize: CGSize?) {
        guard let loupe, let cursorPoint else {
            return
        }
        loupe.draw(at: cursorPoint, in: bounds, selectionSize: selectionSize)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursorPoint = point
        startPoint = point
        currentPoint = point
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursorPoint = point
        currentPoint = point
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursorPoint = point
        currentPoint = point
        let dragged = isDragging
        guard let selection = selectionRect, selection.width > 2, selection.height > 2 else {
            if selectsScreenOnClick {
                onSelection?(bounds)
            } else if !dragged, let snapped = snapHierarchy.currentFrame, snapped.width > 2, snapped.height > 2 {
                onSelection?(snapped)
            } else {
                onCancel?()
            }
            return
        }
        onSelection?(selection)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
            return
        }
        if event.keyCode == 49,
           event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) {
            // Holding Space repeats it, which would flip between the
            // overlays; mid-drag it would throw away the selection.
            if !event.isARepeat, startPoint == nil {
                onSpace?()
            }
            return
        }
        super.keyDown(with: event)
    }

    func showPointer(at point: CGPoint) {
        cursorPoint = point
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursorPoint = point
        onPointerMoved?(point)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        guard startPoint == nil else {
            return
        }
        cursorPoint = nil
        snapHierarchy.reset()
        scrollAccumulator.reset()
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard startPoint == nil, !snapHierarchy.candidates.isEmpty else {
            return
        }
        if event.phase == .began || event.phase == .ended || event.phase == .cancelled {
            scrollAccumulator.reset()
        }
        // Ignore inertial coasting after fingers lift so a flick does not zoom
        // all the way to the outermost ancestor.
        guard event.momentumPhase.isEmpty else {
            return
        }
        let steps = scrollAccumulator.consume(
            deltaY: event.scrollingDeltaY,
            isPrecise: event.hasPreciseScrollingDeltas
        )
        guard steps != 0 else {
            return
        }

        var changed = false
        if steps > 0 {
            for _ in 0..<steps {
                changed = snapHierarchy.walkToParent() || changed
            }
        } else {
            for _ in 0..<(-steps) {
                changed = snapHierarchy.walkToChild() || changed
            }
        }
        if changed {
            needsDisplay = true
        }
    }

    private var isDragging: Bool {
        guard let selection = selectionRect else {
            return false
        }
        return selection.width > 2 || selection.height > 2
    }

    private var selectionRect: CGRect? {
        guard let startPoint, let currentPoint else {
            return nil
        }

        return CGRect(
            x: min(startPoint.x, currentPoint.x),
            y: min(startPoint.y, currentPoint.y),
            width: abs(currentPoint.x - startPoint.x),
            height: abs(currentPoint.y - startPoint.y)
        )
    }

    private func drawCrosshair(at point: CGPoint?) {
        guard let point else {
            return
        }

        // Faint guides across the whole screen, to line the first corner up
        // with what is on it, then the pointer's own cross.
        if overlayStyle.showsGuides {
            drawGuides(through: point)
        }

        let path = NSBezierPath()
        path.move(to: CGPoint(x: point.x - 12, y: point.y))
        path.line(to: CGPoint(x: point.x + 12, y: point.y))
        path.move(to: CGPoint(x: point.x, y: point.y - 12))
        path.line(to: CGPoint(x: point.x, y: point.y + 12))
        NSColor.white.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func drawGuides(through point: CGPoint) {
        let guides = NSBezierPath()
        guides.move(to: CGPoint(x: bounds.minX, y: point.y))
        guides.line(to: CGPoint(x: bounds.maxX, y: point.y))
        guides.move(to: CGPoint(x: point.x, y: bounds.minY))
        guides.line(to: CGPoint(x: point.x, y: bounds.maxY))
        NSColor.white.withAlphaComponent(0.28).setStroke()
        guides.lineWidth = 1
        guides.stroke()
    }
}
