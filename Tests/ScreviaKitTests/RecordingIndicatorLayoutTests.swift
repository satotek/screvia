import CoreGraphics
import XCTest

@testable import ScreviaKit

final class RecordingIndicatorLayoutTests: XCTestCase {
    func testNotchedScreenPlacesPillFlushAtTopCentredOnNotch() {
        // 14-inch MacBook Pro at default scaled resolution (1512 × 982) with a
        // 180 × 32 pt notch centred horizontally.
        let metrics = ScreenNotchMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 666, height: 32),
            auxiliaryTopRightArea: CGRect(x: 846, y: 950, width: 666, height: 32)
        )

        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: 92,
            floatingSize: CGSize(width: 170, height: 32)
        )

        XCTAssertEqual(placement.style, .notch(notchWidth: 180, wingWidth: 92))
        XCTAssertEqual(placement.frame.maxY, metrics.frame.maxY)
        XCTAssertEqual(placement.frame.midX, 756)
        XCTAssertEqual(placement.frame.width, 180 + 92 * 2)
        XCTAssertEqual(placement.frame.height, 32)
        XCTAssertEqual(placement.frame, CGRect(x: 574, y: 950, width: 364, height: 32))
    }

    func testNotchedSecondaryDisplayUsesGlobalCoordinates() {
        let metrics = ScreenNotchMetrics(
            frame: CGRect(x: 2560, y: 100, width: 1512, height: 982),
            visibleFrame: CGRect(x: 2560, y: 100, width: 1512, height: 945),
            safeAreaTop: 37,
            auxiliaryTopLeftArea: CGRect(x: 2560, y: 1045, width: 660, height: 37),
            auxiliaryTopRightArea: CGRect(x: 3412, y: 1045, width: 660, height: 37)
        )

        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: 90,
            floatingSize: CGSize(width: 170, height: 32)
        )

        XCTAssertEqual(placement.style, .notch(notchWidth: 192, wingWidth: 90))
        XCTAssertEqual(placement.frame.maxY, 1082)
        XCTAssertEqual(placement.frame.midX, 3316)
        XCTAssertEqual(placement.frame.width, 372)
        XCTAssertEqual(placement.frame.height, 37)
    }

    func testNotchWingsClampToAvailableAuxiliarySpace() {
        let metrics = ScreenNotchMetrics(
            frame: CGRect(x: 0, y: 0, width: 300, height: 200),
            visibleFrame: CGRect(x: 0, y: 0, width: 300, height: 168),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 168, width: 50, height: 32),
            auxiliaryTopRightArea: CGRect(x: 240, y: 168, width: 60, height: 32)
        )

        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: 90,
            floatingSize: CGSize(width: 170, height: 32)
        )

        // Clamped symmetrically to the narrower auxiliary side (50 pt) so the
        // pill never spills off the display edge.
        XCTAssertEqual(placement.style, .notch(notchWidth: 190, wingWidth: 50))
        XCTAssertEqual(placement.frame.minX, 0)
        XCTAssertEqual(placement.frame.width, 290)
    }

    func testShortNotchStillGivesControlsMinimumHeight() {
        let metrics = ScreenNotchMetrics(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 876),
            safeAreaTop: 24,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 876, width: 620, height: 24),
            auxiliaryTopRightArea: CGRect(x: 820, y: 876, width: 620, height: 24)
        )

        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: 90,
            floatingSize: CGSize(width: 170, height: 32)
        )

        XCTAssertEqual(placement.frame.height, RecordingIndicatorLayout.minimumNotchHeight)
        XCTAssertEqual(placement.frame.maxY, metrics.frame.maxY)
    }

    func testScreenWithoutNotchPlacesFloatingCapsuleBelowMenuBar() {
        let metrics = ScreenNotchMetrics(
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055),
            safeAreaTop: 0,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil
        )

        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: 90,
            floatingSize: CGSize(width: 170, height: 32)
        )

        XCTAssertEqual(placement.style, .floating)
        XCTAssertEqual(placement.frame.midX, 960)
        XCTAssertEqual(
            placement.frame.maxY,
            metrics.visibleFrame.maxY - RecordingIndicatorLayout.floatingTopGap
        )
        XCTAssertEqual(placement.frame.size, CGSize(width: 170, height: 32))
    }

    func testNonNotchedSecondaryDisplayWithAutoHiddenMenuBar() {
        let metrics = ScreenNotchMetrics(
            frame: CGRect(x: 1512, y: 200, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1512, y: 200, width: 1920, height: 1080),
            safeAreaTop: 0,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil
        )

        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: 90,
            floatingSize: CGSize(width: 160, height: 32)
        )

        XCTAssertEqual(placement.style, .floating)
        XCTAssertEqual(placement.frame.midX, 2472)
        XCTAssertEqual(
            placement.frame.maxY,
            1280 - RecordingIndicatorLayout.floatingTopGap
        )
    }

    func testSafeAreaWithoutAuxiliaryNotchGapFallsBackToFloating() {
        // Safe area top > 0 without an actual gap between auxiliary areas must
        // not synthesize a zero-width notch.
        let metrics = ScreenNotchMetrics(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 868),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 868, width: 720, height: 32),
            auxiliaryTopRightArea: CGRect(x: 720, y: 868, width: 720, height: 32)
        )

        let placement = RecordingIndicatorLayout.placement(
            for: metrics,
            notchWingWidth: 90,
            floatingSize: CGSize(width: 170, height: 32)
        )

        XCTAssertEqual(placement.style, .floating)
        XCTAssertEqual(placement.frame.midX, 720)
    }
}
