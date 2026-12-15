import XCTest

@testable import ScreviaKit

@MainActor
final class ToastTimingTests: XCTestCase {
    func testPassiveToastUsesShortDuration() {
        XCTAssertEqual(ToastTiming.initialDuration(hasActions: false), .seconds(1.6))
    }

    func testActionableToastUsesLongerDurationAndGracePeriod() {
        XCTAssertEqual(ToastTiming.initialDuration(hasActions: true), .seconds(4))
        XCTAssertGreaterThan(ToastTiming.hoverExitGraceDuration, .zero)
        XCTAssertLessThan(ToastTiming.hoverExitGraceDuration, ToastTiming.actionableDuration)
    }

    func testActionsAreClampedToTwo() {
        let actions = [
            ToastAction(title: "One", systemImage: "1.circle", handler: {}),
            ToastAction(title: "Two", systemImage: "2.circle", handler: {}),
            ToastAction(title: "Three", systemImage: "3.circle", handler: {})
        ]

        let clamped = ToastAction.clamped(actions)

        XCTAssertEqual(clamped.map(\.title), ["One", "Two"])
    }
}
