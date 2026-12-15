import CoreGraphics
import Foundation
import XCTest

@testable import ScreviaKit

private final class FakeAccessibilityNode: AccessibilityNode {
    let processID: pid_t?
    let frame: CGRect?
    let role: String?
    let childCount: Int?
    var parentNode: FakeAccessibilityNode?

    init(
        processID: pid_t? = 42,
        frame: CGRect?,
        role: String? = "AXButton",
        childCount: Int? = 0,
        parent: FakeAccessibilityNode? = nil
    ) {
        self.processID = processID
        self.frame = frame
        self.role = role
        self.childCount = childCount
        self.parentNode = parent
    }

    func parent() -> FakeAccessibilityNode? {
        parentNode
    }

    func isSameElement(as other: FakeAccessibilityNode) -> Bool {
        self === other
    }
}

final class ElementSnapTests: XCTestCase {
    // MARK: - Coordinate Conversion

    func testPrimaryDisplayPointAndRectRoundTrip() {
        let primaryFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let primaryHeight: CGFloat = 1080

        // Top-left of primary view (y = 1080 in AppKit) maps to (0, 0) in AX.
        let topLeftAX = ElementSnapGeometry.axPoint(
            fromViewPoint: CGPoint(x: 100, y: 1000),
            screenFrame: primaryFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(topLeftAX, CGPoint(x: 100, y: 80))

        // AX rect at (100, 80, 200, 50) sits 80pt below top of primary display.
        let viewRect = ElementSnapGeometry.viewRect(
            fromAXRect: CGRect(x: 100, y: 80, width: 200, height: 50),
            screenFrame: primaryFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(viewRect, CGRect(x: 100, y: 950, width: 200, height: 50))
    }

    func testSecondaryDisplayToTheRightBottomAligned() {
        let primaryHeight: CGFloat = 1080
        // 1440x900 display placed to the right, bottom-aligned with primary.
        let secondaryFrame = CGRect(x: 1920, y: 0, width: 1440, height: 900)

        // Top-left of secondary screen is (0, 900) in local view coordinates,
        // which is (1920, 180) in AX coordinates.
        let axPoint = ElementSnapGeometry.axPoint(
            fromViewPoint: CGPoint(x: 0, y: 900),
            screenFrame: secondaryFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(axPoint, CGPoint(x: 1920, y: 180))

        let viewRect = ElementSnapGeometry.viewRect(
            fromAXRect: CGRect(x: 1920, y: 180, width: 100, height: 40),
            screenFrame: secondaryFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(viewRect, CGRect(x: 0, y: 860, width: 100, height: 40))
    }

    func testSecondaryDisplayAbovePrimary() {
        let primaryHeight: CGFloat = 1080
        // Display stacked directly above the primary display.
        let upperFrame = CGRect(x: 0, y: 1080, width: 1440, height: 900)

        // In AX coordinates, the upper display spans y = -900 ... 0.
        let axPoint = ElementSnapGeometry.axPoint(
            fromViewPoint: CGPoint(x: 50, y: 850),
            screenFrame: upperFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(axPoint, CGPoint(x: 50, y: -850))

        let viewRect = ElementSnapGeometry.viewRect(
            fromAXRect: CGRect(x: 50, y: -900, width: 120, height: 40),
            screenFrame: upperFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(viewRect, CGRect(x: 50, y: 860, width: 120, height: 40))
    }

    func testSecondaryDisplayToTheLeftAndOffsetVertically() {
        let primaryHeight: CGFloat = 1080
        let leftFrame = CGRect(x: -1440, y: -200, width: 1440, height: 900)

        // Top of left display in AppKit is y = 700 -> AX y = 380.
        // 20pt below top -> AX y = 400, local AppKit y = 880.
        let axPoint = ElementSnapGeometry.axPoint(
            fromViewPoint: CGPoint(x: 40, y: 880),
            screenFrame: leftFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(axPoint, CGPoint(x: -1400, y: 400))

        let viewRect = ElementSnapGeometry.viewRect(
            fromAXRect: CGRect(x: -1400, y: 400, width: 200, height: 50),
            screenFrame: leftFrame,
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(viewRect, CGRect(x: 40, y: 830, width: 200, height: 50))
    }

    // MARK: - Element Filtering

    func testIgnoresOwnProcessElements() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let ownNode = FakeAccessibilityNode(
            processID: 999,
            frame: CGRect(x: 100, y: 100, width: 200, height: 60),
            role: "AXButton"
        )

        let candidates = ElementSnapResolver.candidates(
            startingFrom: ownNode,
            screenFrame: screenFrame,
            primaryScreenHeight: 900,
            ownProcessID: 999
        )

        XCTAssertTrue(candidates.isEmpty)
    }

    func testIgnoresElementsSmallerThanMinimumAndWholeScreenElements() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let fullScreen = FakeAccessibilityNode(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            role: "AXWindow",
            childCount: 1
        )
        let toolbar = FakeAccessibilityNode(
            frame: CGRect(x: 0, y: 28, width: 800, height: 44),
            role: "AXToolbar",
            childCount: 4,
            parent: fullScreen
        )
        let button = FakeAccessibilityNode(
            frame: CGRect(x: 20, y: 36, width: 32, height: 28),
            role: "AXButton",
            childCount: 1,
            parent: toolbar
        )
        let tinyIcon = FakeAccessibilityNode(
            frame: CGRect(x: 32, y: 46, width: 6, height: 6),
            role: "AXImage",
            childCount: 0,
            parent: button
        )

        let candidates = ElementSnapResolver.candidates(
            startingFrom: tinyIcon,
            screenFrame: screenFrame,
            primaryScreenHeight: 900,
            ownProcessID: 999
        )

        XCTAssertEqual(candidates.map(\.role), ["AXButton", "AXToolbar"])
        XCTAssertEqual(candidates[0].frame, CGRect(x: 20, y: 836, width: 32, height: 28))
        XCTAssertEqual(candidates[1].frame, CGRect(x: 0, y: 828, width: 800, height: 44))
    }

    func testSkipsPurelyStructuralSingleChildWrapperWithSameFrame() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let window = FakeAccessibilityNode(
            frame: CGRect(x: 100, y: 100, width: 800, height: 600),
            role: "AXWindow",
            childCount: 2
        )
        let cardGroup = FakeAccessibilityNode(
            frame: CGRect(x: 120, y: 140, width: 300, height: 200),
            role: "AXGroup",
            childCount: 3,
            parent: window
        )
        let wrapperGroup = FakeAccessibilityNode(
            frame: CGRect(x: 140, y: 160, width: 100, height: 32),
            role: "AXGroup",
            childCount: 1,
            parent: cardGroup
        )
        let button = FakeAccessibilityNode(
            frame: CGRect(x: 140, y: 160, width: 100, height: 32),
            role: "AXButton",
            childCount: 0,
            parent: wrapperGroup
        )

        let candidates = ElementSnapResolver.candidates(
            startingFrom: button,
            screenFrame: screenFrame,
            primaryScreenHeight: 900,
            ownProcessID: 999
        )

        XCTAssertEqual(candidates.map(\.role), ["AXButton", "AXGroup", "AXWindow"])
        XCTAssertEqual(candidates.count, 3)
    }

    func testPrefersSemanticParentOverStructuralChildWithSameFrame() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let button = FakeAccessibilityNode(
            frame: CGRect(x: 140, y: 160, width: 100, height: 32),
            role: "AXButton",
            childCount: 1
        )
        let innerGroup = FakeAccessibilityNode(
            frame: CGRect(x: 140, y: 160, width: 100, height: 32),
            role: "AXGroup",
            childCount: 1,
            parent: button
        )

        let candidates = ElementSnapResolver.candidates(
            startingFrom: innerGroup,
            screenFrame: screenFrame,
            primaryScreenHeight: 900,
            ownProcessID: 999
        )

        XCTAssertEqual(candidates.map(\.role), ["AXButton"])
    }

    func testClipsPartiallyOffScreenElementsToViewBounds() throws {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let partialWindow = FakeAccessibilityNode(
            frame: CGRect(x: -100, y: 100, width: 400, height: 300),
            role: "AXWindow",
            childCount: 1
        )

        let candidates = ElementSnapResolver.candidates(
            startingFrom: partialWindow,
            screenFrame: screenFrame,
            primaryScreenHeight: 900,
            ownProcessID: 999
        )

        XCTAssertEqual(candidates.count, 1)
        let first = try XCTUnwrap(candidates.first)
        XCTAssertEqual(first.frame, CGRect(x: 0, y: 500, width: 300, height: 300))
    }

    func testSkipsNodesWithoutValidFramesAndContinuesToParent() throws {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let toolbar = FakeAccessibilityNode(
            frame: CGRect(x: 40, y: 60, width: 500, height: 44),
            role: "AXToolbar",
            childCount: 3
        )
        let missingFrame = FakeAccessibilityNode(
            frame: nil,
            role: "AXGroup",
            childCount: 1,
            parent: toolbar
        )
        let nanFrame = FakeAccessibilityNode(
            frame: CGRect(x: CGFloat.nan, y: 10, width: 50, height: 50),
            role: "AXStaticText",
            childCount: 0,
            parent: missingFrame
        )

        let candidates = ElementSnapResolver.candidates(
            startingFrom: nanFrame,
            screenFrame: screenFrame,
            primaryScreenHeight: 900,
            ownProcessID: 999
        )

        XCTAssertEqual(candidates.map(\.role), ["AXToolbar"])
        XCTAssertEqual(try XCTUnwrap(candidates.first).frame, CGRect(x: 40, y: 796, width: 500, height: 44))
    }

    func testHandlesCyclesInParentChainWithoutHanging() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let nodeA = FakeAccessibilityNode(frame: CGRect(x: 20, y: 20, width: 80, height: 30), role: "AXButton")
        let nodeB = FakeAccessibilityNode(frame: CGRect(x: 10, y: 10, width: 200, height: 80), role: "AXToolbar", parent: nodeA)
        nodeA.parentNode = nodeB

        let candidates = ElementSnapResolver.candidates(
            startingFrom: nodeA,
            screenFrame: screenFrame,
            primaryScreenHeight: 900,
            ownProcessID: 999
        )

        XCTAssertEqual(candidates.map(\.role), ["AXButton", "AXToolbar"])
    }

    // MARK: - Parent / Child Hierarchy Walk

    func testHierarchyWalksToParentAndBackToChildWithinBounds() {
        var hierarchy = ElementSnapHierarchy()
        let items = [
            ElementSnapCandidate(frame: CGRect(x: 10, y: 10, width: 40, height: 24), role: "AXButton", isStructural: false),
            ElementSnapCandidate(frame: CGRect(x: 0, y: 0, width: 300, height: 44), role: "AXToolbar", isStructural: false),
            ElementSnapCandidate(frame: CGRect(x: 0, y: 0, width: 800, height: 600), role: "AXWindow", isStructural: false)
        ]

        hierarchy.update(candidates: items)
        XCTAssertEqual(hierarchy.currentFrame, items[0].frame)
        XCTAssertFalse(hierarchy.walkToChild())

        XCTAssertTrue(hierarchy.walkToParent())
        XCTAssertEqual(hierarchy.currentFrame, items[1].frame)

        XCTAssertTrue(hierarchy.walkToParent())
        XCTAssertEqual(hierarchy.currentFrame, items[2].frame)
        XCTAssertFalse(hierarchy.walkToParent())

        XCTAssertTrue(hierarchy.walkToChild())
        XCTAssertEqual(hierarchy.currentFrame, items[1].frame)
    }

    func testHierarchyPreservesDepthOnSameLeafAndResetsOnNewLeaf() {
        var hierarchy = ElementSnapHierarchy()
        let firstSet = [
            ElementSnapCandidate(frame: CGRect(x: 10, y: 10, width: 40, height: 24), role: "AXButton", isStructural: false),
            ElementSnapCandidate(frame: CGRect(x: 0, y: 0, width: 300, height: 44), role: "AXToolbar", isStructural: false)
        ]
        hierarchy.update(candidates: firstSet)
        hierarchy.walkToParent()
        XCTAssertEqual(hierarchy.currentFrame, firstSet[1].frame)

        // Small pointer jitter on the same leaf keeps the widened parent selection.
        hierarchy.update(candidates: firstSet)
        XCTAssertEqual(hierarchy.currentFrame, firstSet[1].frame)

        // Moving to a different leaf resets back to the innermost element.
        let secondSet = [
            ElementSnapCandidate(frame: CGRect(x: 80, y: 10, width: 50, height: 24), role: "AXButton", isStructural: false),
            ElementSnapCandidate(frame: CGRect(x: 0, y: 0, width: 300, height: 44), role: "AXToolbar", isStructural: false)
        ]
        hierarchy.update(candidates: secondSet)
        XCTAssertEqual(hierarchy.currentFrame, secondSet[0].frame)
    }

    // MARK: - Scroll Step Accumulation

    func testScrollAccumulatorStepsImmediatelyForMouseWheelAndAccumulatesForTrackpad() {
        var accumulator = ScrollStepAccumulator()

        // Discrete mouse wheel steps immediately.
        XCTAssertEqual(accumulator.consume(deltaY: 1, isPrecise: false), 1)
        XCTAssertEqual(accumulator.consume(deltaY: -1, isPrecise: false), -1)

        // Trackpad accumulates until threshold is met.
        XCTAssertEqual(accumulator.consume(deltaY: 10, isPrecise: true), 0)
        XCTAssertEqual(accumulator.consume(deltaY: 10, isPrecise: true), 0)
        XCTAssertEqual(accumulator.consume(deltaY: 8, isPrecise: true), 1)

        // Reversing direction clears leftover momentum in the opposite sign.
        XCTAssertEqual(accumulator.consume(deltaY: -12, isPrecise: true), 0)
        XCTAssertEqual(accumulator.consume(deltaY: -14, isPrecise: true), -1)
    }
}
