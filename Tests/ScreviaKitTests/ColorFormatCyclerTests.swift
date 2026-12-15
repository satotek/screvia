import XCTest

@testable import ScreviaKit

final class ColorFormatCyclerTests: XCTestCase {
    private let sampleColor = AnnotationColor(red: 17 / 255, green: 123 / 255, blue: 251 / 255)

    func testCyclesHexToCssToSwiftAndBackToHex() {
        var cycler = ColorFormatCycler(color: sampleColor, initialFormat: .hex)

        XCTAssertEqual(cycler.format, .hex)
        XCTAssertEqual(cycler.currentCode, "#117BFB")
        XCTAssertEqual(cycler.nextFormat, .cssRGB)
        XCTAssertEqual(cycler.nextLabelKey, "toast.colorFormat.css")

        XCTAssertEqual(cycler.cycle(), "rgb(17, 123, 251)")
        XCTAssertEqual(cycler.format, .cssRGB)
        XCTAssertEqual(cycler.nextFormat, .swiftUI)
        XCTAssertEqual(cycler.nextLabelKey, "toast.colorFormat.swift")

        XCTAssertEqual(cycler.cycle(), "Color(red: 0.07, green: 0.48, blue: 0.98)")
        XCTAssertEqual(cycler.format, .swiftUI)
        XCTAssertEqual(cycler.nextFormat, .hex)
        XCTAssertEqual(cycler.nextLabelKey, "toast.colorFormat.hex")

        XCTAssertEqual(cycler.cycle(), "#117BFB")
        XCTAssertEqual(cycler.format, .hex)
        XCTAssertEqual(cycler.nextFormat, .cssRGB)
    }

    func testStartingFromCssOrSwiftFollowsTheSameCycle() {
        var fromCSS = ColorFormatCycler(color: sampleColor, initialFormat: .cssRGB)
        XCTAssertEqual(fromCSS.cycle(), ColorCodeFormat.swiftUI.code(for: sampleColor))
        XCTAssertEqual(fromCSS.cycle(), ColorCodeFormat.hex.code(for: sampleColor))
        XCTAssertEqual(fromCSS.cycle(), ColorCodeFormat.cssRGB.code(for: sampleColor))

        var fromSwift = ColorFormatCycler(color: sampleColor, initialFormat: .swiftUI)
        XCTAssertEqual(fromSwift.cycle(), ColorCodeFormat.hex.code(for: sampleColor))
        XCTAssertEqual(fromSwift.cycle(), ColorCodeFormat.cssRGB.code(for: sampleColor))
        XCTAssertEqual(fromSwift.cycle(), ColorCodeFormat.swiftUI.code(for: sampleColor))
    }

    func testFormatVariantsAdvanceToTheNextFamily() {
        var fromHexNoHash = ColorFormatCycler(color: sampleColor, initialFormat: .hexWithoutHash)
        XCTAssertEqual(fromHexNoHash.currentCode, "117BFB")
        XCTAssertEqual(fromHexNoHash.nextFormat, .cssRGB)
        XCTAssertEqual(fromHexNoHash.cycle(), "rgb(17, 123, 251)")

        var fromHSL = ColorFormatCycler(color: sampleColor, initialFormat: .cssHSL)
        XCTAssertEqual(fromHSL.currentCode, "hsl(213, 97%, 53%)")
        XCTAssertEqual(fromHSL.nextFormat, .swiftUI)
        XCTAssertEqual(fromHSL.cycle(), "Color(red: 0.07, green: 0.48, blue: 0.98)")

        var fromUIColor = ColorFormatCycler(color: sampleColor, initialFormat: .uiColor)
        XCTAssertEqual(fromUIColor.currentCode, "UIColor(red: 0.07, green: 0.48, blue: 0.98, alpha: 1)")
        XCTAssertEqual(fromUIColor.nextFormat, .hex)
        XCTAssertEqual(fromUIColor.cycle(), "#117BFB")
    }
}
