import AppKit
import SwiftUI

/// The shelf window's content view, which takes files dropped anywhere on it
/// AND supports smooth in-shelf drag-to-reorder when dragging items from this same shelf.
final class ShelfDropView: NSView {
    private let shelf: Shelf

    init(shelf: Shelf) {
        self.shelf = shelf
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL] + PromisedFiles.promiseTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var isInternalReorderDrag: Bool {
        Shelf.activeDragSource === shelf && shelf.isExpanded && !Shelf.activeDraggedItemIDs.isEmpty
    }

    private func topLeftWindowPoint(from info: any NSDraggingInfo) -> CGPoint {
        let loc = info.draggingLocation
        let height = window?.contentView?.bounds.height ?? bounds.height
        return CGPoint(x: loc.x, y: height - loc.y)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if isInternalReorderDrag {
            shelf.isDropTargeted = false
            shelf.reorderInsertion = shelf.reorderTarget(
                at: topLeftWindowPoint(from: sender),
                excluding: Shelf.activeDraggedItemIDs
            )
            return .move
        }
        let canDrop = !fileURLs(in: sender).isEmpty
        shelf.isDropTargeted = canDrop
        return canDrop ? .copy : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if isInternalReorderDrag {
            shelf.reorderInsertion = shelf.reorderTarget(
                at: topLeftWindowPoint(from: sender),
                excluding: Shelf.activeDraggedItemIDs
            )
            return .move
        }
        return shelf.isDropTargeted ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        shelf.isDropTargeted = false
        shelf.reorderInsertion = nil
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        shelf.isDropTargeted = false
        shelf.reorderInsertion = nil
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        shelf.isDropTargeted = false
        if isInternalReorderDrag {
            let target = shelf.reorderInsertion ?? shelf.reorderTarget(
                at: topLeftWindowPoint(from: sender),
                excluding: Shelf.activeDraggedItemIDs
            )
            shelf.reorderInsertion = nil
            shelf.didPerformInternalReorder = true
            if let target {
                withAnimation(.snappy) {
                    shelf.moveItems(Shelf.activeDraggedItemIDs, relativeTo: target.itemID, after: target.after)
                }
            }
            return true
        }

        let urls = fileURLs(in: sender)
        guard !urls.isEmpty else { return false }
        guard PromisedFiles.arePlaceholders(urls) else {
            withAnimation(.snappy) { shelf.add(urls) }
            return true
        }
        PromisedFiles.shared.receive(from: sender.draggingPasteboard)
        PromisedFiles.shared.deliver(urls, near: NSEvent.mouseLocation) { [shelf] received in
            let kept = PromisedFiles.shared.keep(received)
            withAnimation(.snappy) { shelf.add(kept) }
        }
        return true
    }

    /// The dragged files' URLs, or placeholders for promised files.
    private func fileURLs(in info: any NSDraggingInfo) -> [URL] {
        PromisedFiles.draggedFiles(on: info.draggingPasteboard)
    }
}
