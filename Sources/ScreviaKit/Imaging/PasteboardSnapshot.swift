import AppKit
import Foundation

/// Captures every item and representation on an `NSPasteboard` so a copy can
/// be undone without losing rich data (RTF, HTML, images, multiple items, or
/// custom app types).
nonisolated struct PasteboardSnapshot: Equatable {
    struct Representation: Equatable {
        let type: NSPasteboard.PasteboardType
        let data: Data
    }

    struct Item: Equatable {
        let representations: [Representation]
    }

    let items: [Item]

    static func capture(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let capturedItems: [Item] = (pasteboard.pasteboardItems ?? []).compactMap { item in
            let representations: [Representation] = item.types.compactMap { type in
                guard let data = item.data(forType: type) else {
                    return nil
                }
                return Representation(type: type, data: data)
            }
            return representations.isEmpty ? nil : Item(representations: representations)
        }
        return PasteboardSnapshot(items: capturedItems)
    }

    func write(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else {
            return
        }
        let pasteboardItems = items.map { item -> NSPasteboardItem in
            let pasteboardItem = NSPasteboardItem()
            for representation in item.representations {
                pasteboardItem.setData(representation.data, forType: representation.type)
            }
            return pasteboardItem
        }
        pasteboard.writeObjects(pasteboardItems)
    }
}

/// Restores a `PasteboardSnapshot` only while `NSPasteboard.changeCount`
/// still matches the write this record came from.
nonisolated struct ClipboardUndo: Equatable {
    let snapshot: PasteboardSnapshot
    let expectedChangeCount: Int

    func shouldRestore(currentChangeCount: Int) -> Bool {
        currentChangeCount == expectedChangeCount
    }

    @discardableResult
    func restore(to pasteboard: NSPasteboard) -> Bool {
        guard shouldRestore(currentChangeCount: pasteboard.changeCount) else {
            return false
        }
        snapshot.write(to: pasteboard)
        return true
    }
}
