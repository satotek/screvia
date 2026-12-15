import AppKit
import XCTest

@testable import ScreviaKit

final class PasteboardSnapshotTests: XCTestCase {
    private var store = ImageStore()
    private var pasteboard: NSPasteboard!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let name = NSPasteboard.Name("PasteboardSnapshotTests-\(UUID().uuidString)")
        store.pasteboardName = name
        pasteboard = NSPasteboard(name: name)
        addTeardownBlock { NSPasteboard(name: name).releaseGlobally() }
    }

    override func tearDownWithError() throws {
        pasteboard = nil
        try super.tearDownWithError()
    }

    func testShouldRestoreMatchesOnlyExpectedChangeCount() {
        let undo = ClipboardUndo(snapshot: PasteboardSnapshot(items: []), expectedChangeCount: 42)

        XCTAssertTrue(undo.shouldRestore(currentChangeCount: 42))
        XCTAssertFalse(undo.shouldRestore(currentChangeCount: 41))
        XCTAssertFalse(undo.shouldRestore(currentChangeCount: 43))
    }

    func testRestoresAllRepresentationsOfASingleItem() throws {
        let customType = NSPasteboard.PasteboardType("dev.satotek.screvia.test-custom")
        let htmlData = Data("<b>hello</b>".utf8)
        let customData = Data([0x01, 0x02, 0x03, 0x04])

        let original = NSPasteboardItem()
        original.setString("before", forType: .string)
        original.setData(htmlData, forType: .html)
        original.setData(customData, forType: customType)
        pasteboard.clearContents()
        pasteboard.writeObjects([original])

        let undo = store.copyToClipboard(text: "OCR result")
        XCTAssertEqual(pasteboard.string(forType: .string), "OCR result")

        XCTAssertTrue(store.restoreClipboard(undo))
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].string(forType: .string), "before")
        XCTAssertEqual(items[0].data(forType: .html), htmlData)
        XCTAssertEqual(items[0].data(forType: customType), customData)
    }

    func testRestoresMultipleItemsInOrder() throws {
        let first = NSPasteboardItem()
        first.setString("first", forType: .string)
        let second = NSPasteboardItem()
        second.setString("second", forType: .string)
        let secondCustom = Data("extra".utf8)
        let customType = NSPasteboard.PasteboardType("dev.satotek.screvia.test-second")
        second.setData(secondCustom, forType: customType)

        pasteboard.clearContents()
        pasteboard.writeObjects([first, second])

        let undo = store.copyToClipboard(text: "OCR result")
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)

        XCTAssertTrue(store.restoreClipboard(undo))
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].string(forType: .string), "first")
        XCTAssertEqual(items[1].string(forType: .string), "second")
        XCTAssertEqual(items[1].data(forType: customType), secondCustom)
    }

    func testRestoresEmptyClipboardWhenNothingWasCopiedBefore() {
        pasteboard.clearContents()

        let undo = store.copyToClipboard(text: "OCR result")
        XCTAssertEqual(pasteboard.string(forType: .string), "OCR result")

        XCTAssertTrue(store.restoreClipboard(undo))
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertTrue(pasteboard.pasteboardItems?.isEmpty ?? true)
    }

    func testDoesNotRestoreAfterAnotherWriteChangesChangeCount() {
        pasteboard.clearContents()
        pasteboard.setString("original", forType: .string)

        let undo = store.copyToClipboard(text: "OCR result")

        // Another app copies something else before the user clicks Undo.
        pasteboard.clearContents()
        pasteboard.setString("newer copy", forType: .string)

        XCTAssertFalse(store.restoreClipboard(undo))
        XCTAssertEqual(pasteboard.string(forType: .string), "newer copy")
    }

    func testSecondRestoreDoesNothingBecauseChangeCountMoved() {
        pasteboard.clearContents()
        pasteboard.setString("original", forType: .string)

        let undo = store.copyToClipboard(text: "OCR result")

        XCTAssertTrue(store.restoreClipboard(undo))
        XCTAssertFalse(store.restoreClipboard(undo))
    }
}
