import AppKit
import SwiftUI

/// Builds and reads ordered AppKit drag payloads so outbound `NSDraggingItem`
/// and pasteboard file URL order strictly matches shelf display & selection order.
@MainActor
enum DragPayloadBuilder {
    static func draggingItems(for items: [ShelfItem], bounds: CGRect) -> [NSDraggingItem] {
        let side = min(bounds.width, bounds.height, 64)
        let origin = NSPoint(x: bounds.midX - side / 2, y: bounds.midY - side / 2)
        return items.enumerated().map { index, item in
            let draggingItem = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let offset = CGFloat(min(index, 4)) * 3
            draggingItem.setDraggingFrame(
                NSRect(x: origin.x + offset, y: origin.y - offset, width: side, height: side),
                contents: item.thumbnail
            )
            return draggingItem
        }
    }

    /// Writes `urls` to `pasteboard` in exact array order using `NSURL` pasteboard writers,
    /// mirroring how `NSDraggingSession` populates the dragging pasteboard.
    static func writeToPasteboard(_ urls: [URL], pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
    }

    /// Reads file URLs from `pasteboard` in exact item order (preserving index 0..N-1).
    static func readFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        if let items = pasteboard.pasteboardItems, !items.isEmpty {
            let extracted: [URL] = items.compactMap { item in
                guard let raw = item.string(forType: .fileURL),
                      let url = URL(string: raw),
                      url.isFileURL
                else { return nil }
                return url.standardizedFileURL
            }
            if !extracted.isEmpty { return extracted }
        }
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.map(\.standardizedFileURL)
    }
}

/// A transparent AppKit layer that turns clicks into selection changes and drags
/// into a multi-file drag session. SwiftUI's `onDrag` can only carry one item,
/// so shelf items use this instead.
struct DragSourceArea: NSViewRepresentable {
    var isSelected: () -> Bool
    var dragItems: () -> [ShelfItem]
    var onSelect: (NSEvent.ModifierFlags) -> Void
    var onDoubleClick: () -> Void
    var menu: (NSView) -> NSMenu?
    var onDragEnded: ([ShelfItem], NSDragOperation) -> Void
    /// Called right as a drag of this shelf's items begins. No-op by default.
    var onDragBegan: () -> Void = {}

    func makeNSView(context: Context) -> DragSourceView {
        let view = DragSourceView()
        view.configuration = self
        return view
    }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.configuration = self
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var configuration: DragSourceArea?

    private var mouseDownEvent: NSEvent?
    /// Clicking an already-selected item keeps the selection until mouse-up, so the
    /// whole selection can still be dragged.
    private var selectsOnMouseUp = false
    private var draggedItems: [ShelfItem] = []

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let configuration else { return }
        window?.makeKey()
        if event.clickCount == 2 {
            mouseDownEvent = nil
            configuration.onDoubleClick()
            return
        }
        mouseDownEvent = event
        let modifiers = event.modifierFlags.intersection(TriggerKey.relevantFlags)
        selectsOnMouseUp = configuration.isSelected() && modifiers.isDisjoint(with: [.command, .shift])
        if !selectsOnMouseUp {
            configuration.onSelect(modifiers)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent else { return }
        let distance = hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y)
        guard distance > 4 else { return }
        mouseDownEvent = nil
        selectsOnMouseUp = false
        beginDrag(with: start)
    }

    override func mouseUp(with event: NSEvent) {
        if selectsOnMouseUp {
            configuration?.onSelect([])
        }
        selectsOnMouseUp = false
        mouseDownEvent = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let configuration else { return nil }
        if !configuration.isSelected() {
            configuration.onSelect([])
        }
        return configuration.menu(self)
    }

    private func beginDrag(with event: NSEvent) {
        guard let items = configuration?.dragItems(), !items.isEmpty else { return }
        draggedItems = items
        Shelf.activeDraggedItemIDs = Set(items.map(\.id))
        configuration?.onDragBegan()

        let draggingItems = DragPayloadBuilder.draggingItems(for: items, bounds: bounds)
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = items.count > 1 ? .pile : .none
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Outside the app, let the destination apply its usual rules (Finder moves
        // within a volume and copies across volumes); between shelves, just copy.
        context == .outsideApplication ? [.copy, .move, .link, .generic] : .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let items = draggedItems
        draggedItems = []
        Shelf.activeDragSource = nil
        Shelf.activeDraggedItemIDs = []
        configuration?.onDragEnded(items, operation)
    }
}
