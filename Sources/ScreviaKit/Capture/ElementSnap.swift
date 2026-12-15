@preconcurrency import ApplicationServices
import CoreGraphics
import Foundation
import os

/// Pure coordinate conversions between AppKit's bottom-left screen/view space
/// and the top-left global Quartz/Accessibility coordinate space.
nonisolated enum ElementSnapGeometry {
    /// Converts a point in a screen's local AppKit view coordinates (origin at
    /// bottom-left of `screenFrame`) into global top-left Quartz/AX coordinates.
    static func axPoint(
        fromViewPoint point: CGPoint,
        screenFrame: CGRect,
        primaryScreenHeight: CGFloat
    ) -> CGPoint {
        let globalX = screenFrame.minX + point.x
        let globalY = screenFrame.minY + point.y
        return CGPoint(x: globalX, y: primaryScreenHeight - globalY)
    }

    /// Converts a global top-left Quartz/AX rect into a screen's local AppKit
    /// view coordinates (origin at bottom-left of `screenFrame`).
    static func viewRect(
        fromAXRect rect: CGRect,
        screenFrame: CGRect,
        primaryScreenHeight: CGFloat
    ) -> CGRect {
        let globalMinX = rect.minX
        let globalMinY = primaryScreenHeight - rect.maxY
        return CGRect(
            x: globalMinX - screenFrame.minX,
            y: globalMinY - screenFrame.minY,
            width: rect.width,
            height: rect.height
        )
    }
}

/// Minimal abstraction over an AXUIElement node so filtering and parent-walk
/// rules can be tested without live Accessibility IPC.
nonisolated protocol AccessibilityNode: AnyObject {
    var processID: pid_t? { get }
    var frame: CGRect? { get }
    var role: String? { get }
    var childCount: Int? { get }
    func parent() -> Self?
    func isSameElement(as other: Self) -> Bool
}

nonisolated struct ElementSnapCandidate: Equatable, Sendable {
    let frame: CGRect
    let role: String?
    let isStructural: Bool
}

nonisolated enum ElementSnapResolver {
    static let minimumSize = CGSize(width: 8, height: 8)
    static let frameTolerance: CGFloat = 1
    static let maxHierarchyDepth = 32
    static let structuralRoles: Set<String> = [
        "AXGroup",
        "AXScrollArea",
        "AXSplitGroup",
        "AXLayoutArea",
        "AXLayoutItem",
        "AXGenericElement",
        "AXUnknown"
    ]

    static func framesApproximatelyEqual(
        _ lhs: CGRect,
        _ rhs: CGRect,
        tolerance: CGFloat = frameTolerance
    ) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }

    /// Walks up the accessibility parent chain from `leaf`, converting frames
    /// to view-local coordinates, clipping to the screen, filtering out our own
    /// process, tiny elements, whole-screen elements, and redundant structural
    /// wrappers whose frame matches their child's.
    static func candidates<Node: AccessibilityNode>(
        startingFrom leaf: Node,
        screenFrame: CGRect,
        primaryScreenHeight: CGFloat,
        ownProcessID: pid_t,
        deadline: ContinuousClock.Instant? = nil
    ) -> [ElementSnapCandidate] {
        let viewBounds = CGRect(origin: .zero, size: screenFrame.size)
        guard viewBounds.width > 0, viewBounds.height > 0 else {
            return []
        }

        var visited: [Node] = []
        var result: [ElementSnapCandidate] = []
        var current: Node? = leaf

        while let node = current, visited.count < maxHierarchyDepth {
            if let deadline, ContinuousClock.now >= deadline {
                break
            }
            if visited.contains(where: { $0.isSameElement(as: node) }) {
                break
            }
            visited.append(node)

            if node.processID == ownProcessID {
                return []
            }

            if let rawFrame = node.frame, isValidAXFrame(rawFrame) {
                let viewFrame = ElementSnapGeometry.viewRect(
                    fromAXRect: rawFrame,
                    screenFrame: screenFrame,
                    primaryScreenHeight: primaryScreenHeight
                )
                let clipped = viewFrame.intersection(viewBounds)
                let isLargeEnough = !clipped.isNull
                    && clipped.width >= minimumSize.width
                    && clipped.height >= minimumSize.height
                let coversWholeScreen = clipped.width >= viewBounds.width - frameTolerance
                    && clipped.height >= viewBounds.height - frameTolerance

                if isLargeEnough && !coversWholeScreen {
                    let role = node.role
                    let isStructural = role.map { structuralRoles.contains($0) } ?? true

                    if let last = result.last, framesApproximatelyEqual(clipped, last.frame) {
                        // Skip purely structural single-child wrappers (and any
                        // equal-frame ancestor that would create a no-op scroll
                        // step), while preferring a semantic parent over a
                        // structural child of the same size.
                        if isStructural && node.childCount == 1 {
                            current = node.parent()
                            continue
                        }
                        if !isStructural && last.isStructural {
                            result[result.count - 1] = ElementSnapCandidate(
                                frame: clipped,
                                role: role,
                                isStructural: false
                            )
                        }
                    } else {
                        result.append(ElementSnapCandidate(
                            frame: clipped,
                            role: role,
                            isStructural: isStructural
                        ))
                    }
                }
            }

            current = node.parent()
        }

        return result
    }

    private static func isValidAXFrame(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.size.width.isFinite
            && rect.size.height.isFinite
            && rect.size.width > 0
            && rect.size.height > 0
    }
}

/// Tracks the resolved element hierarchy under the pointer and the user's
/// current parent/child walk depth.
nonisolated struct ElementSnapHierarchy: Equatable, Sendable {
    private(set) var candidates: [ElementSnapCandidate] = []
    private(set) var selectedIndex: Int = 0

    var currentFrame: CGRect? {
        guard candidates.indices.contains(selectedIndex) else {
            return nil
        }
        return candidates[selectedIndex].frame
    }

    /// Replaces the candidate stack. If the innermost element is unchanged,
    /// preserves the user's widened parent depth so minor pointer jitter before
    /// clicking does not snap back to the leaf.
    mutating func update(candidates newCandidates: [ElementSnapCandidate]) {
        guard let newLeaf = newCandidates.first?.frame else {
            reset()
            return
        }
        if let currentLeaf = candidates.first?.frame,
           ElementSnapResolver.framesApproximatelyEqual(currentLeaf, newLeaf) {
            candidates = newCandidates
            selectedIndex = min(selectedIndex, newCandidates.count - 1)
        } else {
            candidates = newCandidates
            selectedIndex = 0
        }
    }

    @discardableResult
    mutating func walkToParent() -> Bool {
        guard selectedIndex + 1 < candidates.count else {
            return false
        }
        selectedIndex += 1
        return true
    }

    @discardableResult
    mutating func walkToChild() -> Bool {
        guard selectedIndex > 0 else {
            return false
        }
        selectedIndex -= 1
        return true
    }

    mutating func reset() {
        candidates = []
        selectedIndex = 0
    }
}

/// Converts discrete mouse-wheel ticks and continuous trackpad scroll deltas
/// into integer parent (+1) / child (-1) steps.
nonisolated struct ScrollStepAccumulator: Sendable {
    static let preciseThreshold: CGFloat = 24
    private var accumulatedDelta: CGFloat = 0

    mutating func consume(deltaY: CGFloat, isPrecise: Bool) -> Int {
        guard deltaY != 0 else {
            return 0
        }
        if !isPrecise {
            accumulatedDelta = 0
            return deltaY > 0 ? 1 : -1
        }
        if (deltaY > 0 && accumulatedDelta < 0) || (deltaY < 0 && accumulatedDelta > 0) {
            accumulatedDelta = 0
        }
        accumulatedDelta += deltaY
        let steps = Int(accumulatedDelta / Self.preciseThreshold)
        if steps != 0 {
            accumulatedDelta -= CGFloat(steps) * Self.preciseThreshold
        }
        return steps
    }

    mutating func reset() {
        accumulatedDelta = 0
    }
}

// MARK: - Live Accessibility Lookup

/// Live `AXUIElement` wrapper used only on `ElementSnapEngine`'s serial worker
/// queue. Every element gets a short IPC timeout so sluggish apps cannot stall
/// hover tracking.
private nonisolated final class SystemAccessibilityNode: AccessibilityNode {
    static let messagingTimeout: Float = 0.05

    private let element: AXUIElement

    init(_ element: AXUIElement) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
    }

    var processID: pid_t? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else {
            return nil
        }
        return pid
    }

    var frame: CGRect? {
        guard
            let origin = Self.pointAttribute(kAXPositionAttribute, of: element),
            let size = Self.sizeAttribute(kAXSizeAttribute, of: element)
        else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    var role: String? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &raw) == .success else {
            return nil
        }
        return raw as? String
    }

    var childCount: Int? {
        var count: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(element, kAXChildrenAttribute as CFString, &count) == .success else {
            return nil
        }
        return Int(count)
    }

    func parent() -> SystemAccessibilityNode? {
        var raw: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &raw) == .success,
            let value = raw,
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }
        let parentElement = unsafeDowncast(value, to: AXUIElement.self)
        return SystemAccessibilityNode(parentElement)
    }

    func isSameElement(as other: SystemAccessibilityNode) -> Bool {
        CFEqual(element, other.element)
    }

    private static func pointAttribute(_ attribute: String, of element: AXUIElement) -> CGPoint? {
        var raw: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success,
            let value = raw,
            CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        let axValue = unsafeDowncast(value, to: AXValue.self)
        guard AXValueGetType(axValue) == .cgPoint else {
            return nil
        }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else {
            return nil
        }
        return point
    }

    private static func sizeAttribute(_ attribute: String, of element: AXUIElement) -> CGSize? {
        var raw: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success,
            let value = raw,
            CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        let axValue = unsafeDowncast(value, to: AXValue.self)
        guard AXValueGetType(axValue) == .cgSize else {
            return nil
        }
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else {
            return nil
        }
        return size
    }
}

/// Runs synchronous Accessibility hit-testing off the main actor on a dedicated
/// serial queue, coalescing rapid pointer updates so stale requests are dropped,
/// and caching resolved element hierarchies per quantized position for the
/// duration of one area-selection session.
nonisolated final class ElementSnapEngine: Sendable {
    private static let cacheGridPoints: CGFloat = 2
    private static let maxCacheEntries = 256
    private static let lookupBudget: Duration = .milliseconds(80)
    private static let maxFallbackPIDs = 4

    private struct CacheKey: Hashable, Sendable {
        let gridX: Int
        let gridY: Int
        let screenMinX: Int
        let screenMinY: Int
        let screenWidth: Int
        let screenHeight: Int
    }

    private struct LookupRequest: Sendable {
        let axPoint: CGPoint
        let screenFrame: CGRect
        let primaryScreenHeight: CGFloat
        let generation: UInt64
        let completion: @MainActor @Sendable ([ElementSnapCandidate]) -> Void
    }

    private struct State: Sendable {
        var generation: UInt64 = 0
        var isDraining = false
        var pending: LookupRequest?
        var cache: [CacheKey: [ElementSnapCandidate]] = [:]
    }

    private let queue = DispatchQueue(
        label: "dev.satotek.screvia.element-snap",
        qos: .userInteractive
    )
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let ownProcessID: pid_t

    init(ownProcessID: pid_t = ProcessInfo.processInfo.processIdentifier) {
        self.ownProcessID = ownProcessID
    }

    /// Checks Accessibility trust without ever prompting the user.
    static var isAvailable: Bool {
        AXIsProcessTrusted()
    }

    /// Cancels pending lookups and clears cached entries when selection ends.
    func invalidate() {
        state.withLock { state in
            state.generation &+= 1
            state.pending = nil
            state.cache.removeAll()
        }
    }

    /// Enqueues an off-main lookup for `viewPoint` on `screenFrame`, dropping
    /// any previously queued (not yet started) request.
    func lookup(
        viewPoint: CGPoint,
        screenFrame: CGRect,
        primaryScreenHeight: CGFloat,
        completion: @escaping @MainActor @Sendable ([ElementSnapCandidate]) -> Void
    ) {
        let axPoint = ElementSnapGeometry.axPoint(
            fromViewPoint: viewPoint,
            screenFrame: screenFrame,
            primaryScreenHeight: primaryScreenHeight
        )
        let key = Self.cacheKey(for: axPoint, screenFrame: screenFrame)

        enum Action {
            case cached([ElementSnapCandidate])
            case scheduleDrain
            case coalesced
        }

        let action: Action = state.withLock { state in
            state.generation &+= 1
            if let cached = state.cache[key] {
                // Drop any older queued request now that a newer position hit cache.
                state.pending = nil
                return .cached(cached)
            }
            state.pending = LookupRequest(
                axPoint: axPoint,
                screenFrame: screenFrame,
                primaryScreenHeight: primaryScreenHeight,
                generation: state.generation,
                completion: completion
            )
            if state.isDraining {
                return .coalesced
            }
            state.isDraining = true
            return .scheduleDrain
        }

        switch action {
        case .cached(let candidates):
            Task { @MainActor in
                completion(candidates)
            }
        case .scheduleDrain:
            queue.async { [weak self] in
                self?.drainPending()
            }
        case .coalesced:
            break
        }
    }

    private func drainPending() {
        while true {
            let next: LookupRequest? = state.withLock { state in
                guard let request = state.pending else {
                    state.isDraining = false
                    return nil
                }
                state.pending = nil
                return request
            }
            guard let request = next else {
                return
            }

            let key = Self.cacheKey(for: request.axPoint, screenFrame: request.screenFrame)
            let result = performLookup(request)

            let shouldDeliver: Bool = state.withLock { state in
                if !result.timedOut {
                    if state.cache.count >= Self.maxCacheEntries {
                        state.cache.removeAll(keepingCapacity: true)
                    }
                    state.cache[key] = result.candidates
                }
                return state.generation == request.generation
            }

            if shouldDeliver {
                let candidates = result.candidates
                let completion = request.completion
                Task { @MainActor in
                    completion(candidates)
                }
            }
        }
    }

    private func performLookup(_ request: LookupRequest) -> (candidates: [ElementSnapCandidate], timedOut: Bool) {
        let deadline = ContinuousClock.now.advanced(by: Self.lookupBudget)

        // Try the system-wide element first; if our own overlay window intercepts
        // global hit-testing (the common case while the selection panel is up),
        // fall through to querying the frontmost non-Screvia windows directly.
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, SystemAccessibilityNode.messagingTimeout)

        var rawElement: AXUIElement?
        let systemError = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(request.axPoint.x),
            Float(request.axPoint.y),
            &rawElement
        )
        if systemError == .success, let element = rawElement {
            let node = SystemAccessibilityNode(element)
            if node.processID != ownProcessID {
                let candidates = ElementSnapResolver.candidates(
                    startingFrom: node,
                    screenFrame: request.screenFrame,
                    primaryScreenHeight: request.primaryScreenHeight,
                    ownProcessID: ownProcessID,
                    deadline: deadline
                )
                if !candidates.isEmpty {
                    return (candidates, ContinuousClock.now >= deadline)
                }
            }
        } else if systemError != .noValue && systemError != .cannotComplete {
            Log.capture.debug("AX system-wide lookup error: \(systemError.rawValue, privacy: .public)")
        }

        let pids = Self.candidateProcessIDs(
            at: request.axPoint,
            excluding: ownProcessID,
            limit: Self.maxFallbackPIDs
        )
        for pid in pids {
            if ContinuousClock.now >= deadline {
                return ([], true)
            }
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, SystemAccessibilityNode.messagingTimeout)

            var appHit: AXUIElement?
            let err = AXUIElementCopyElementAtPosition(
                appElement,
                Float(request.axPoint.x),
                Float(request.axPoint.y),
                &appHit
            )
            guard err == .success, let element = appHit else {
                continue
            }

            let candidates = ElementSnapResolver.candidates(
                startingFrom: SystemAccessibilityNode(element),
                screenFrame: request.screenFrame,
                primaryScreenHeight: request.primaryScreenHeight,
                ownProcessID: ownProcessID,
                deadline: deadline
            )
            if !candidates.isEmpty {
                return (candidates, ContinuousClock.now >= deadline)
            }
        }

        return ([], ContinuousClock.now >= deadline)
    }

    private static func candidateProcessIDs(
        at axPoint: CGPoint,
        excluding ownProcessID: pid_t,
        limit: Int
    ) -> [pid_t] {
        guard let windowInfos = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var pids: [pid_t] = []
        for info in windowInfos {
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            let isOnScreen = (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false
            guard layer >= 0, alpha > 0.01, isOnScreen else {
                continue
            }

            guard
                let ownerPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                ownerPID != ownProcessID,
                let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                bounds.contains(axPoint)
            else {
                continue
            }

            if !pids.contains(ownerPID) {
                pids.append(ownerPID)
                if pids.count >= limit {
                    break
                }
            }
        }
        return pids
    }

    private static func cacheKey(for axPoint: CGPoint, screenFrame: CGRect) -> CacheKey {
        CacheKey(
            gridX: Int((axPoint.x / cacheGridPoints).rounded()),
            gridY: Int((axPoint.y / cacheGridPoints).rounded()),
            screenMinX: Int(screenFrame.minX.rounded()),
            screenMinY: Int(screenFrame.minY.rounded()),
            screenWidth: Int(screenFrame.width.rounded()),
            screenHeight: Int(screenFrame.height.rounded())
        )
    }
}
