import AppKit
import Observation

enum ShelfEdge: String, Codable {
    case left, right
}

enum ShelfViewMode: String, Codable {
    case grid, list

    mutating func toggle() {
        self = self == .grid ? .list : .grid
    }
}

/// The contents, chronological ordering, organization metadata, and UI state of one shelf.
@MainActor
@Observable
final class Shelf: Identifiable {
    /// The shelf whose own drag source began the system drag currently in
    /// progress, if any. Set for the lifetime of that one drag, so a
    /// conversion or tool it leads to can add its results back here, and
    /// internal drops on the same shelf perform manual reordering. Never
    /// set for drags that didn't start on a shelf (Finder, other apps).
    static weak var activeDragSource: Shelf?
    /// The items currently being dragged from `activeDragSource`.
    static var activeDraggedItemIDs: Set<ShelfItem.ID> = []

    let id: UUID
    private(set) var items: [ShelfItem] = []
    var selection: Set<ShelfItem.ID> = []
    var isExpanded = false
    var viewMode = ShelfViewMode.grid
    var dockedEdge: ShelfEdge?
    /// True while this shelf is anchored to the display's upper-right corner (not edge-docked).
    var anchorsTopRight = false
    /// Explicit sort mode (default: chronological capture time, oldest first).
    private(set) var sortMode: ShelfSortMode = .captureTime
    /// Explicit sort direction (default: ascending / oldest first).
    private(set) var sortDirection: ShelfSortDirection = .ascending
    /// Optional user-assigned shelf title.
    var customTitle: String?
    /// Optional restrained color tag for distinguishing multiple shelves.
    var colorTag: ShelfColorTag = .none
    /// Pinned shelves stay open when emptied, resist edge auto-hiding, and appear first in menus.
    var isPinned = false
    /// Associated watched folder ID when this shelf collects watched folder arrivals.
    var watchedFolderID: WatchedFolder.ID?
    /// Display name of the associated watched folder, if any.
    var watchedFolderName: String?
    /// True while a shelf was summoned via shake-while-dragging and has not yet received any files.
    @ObservationIgnored var isTransientShakeShelf = false
    /// Active in-shelf drag-to-reorder insertion target, if dragging items within this shelf.
    struct ReorderInsertion: Equatable {
        var itemID: ShelfItem.ID
        var after: Bool
    }

    /// Live insertion indicator while reordering items inside an expanded shelf.
    var reorderInsertion: ReorderInsertion?
    /// Tracks whether the current drag ended as an internal reorder (so `didDragOut` won't remove items).
    @ObservationIgnored var didPerformInternalReorder = false
    /// Item frames in top-left window coordinates for hit-testing in-shelf drag reorder.
    @ObservationIgnored var itemWindowFrames: [ShelfItem.ID: CGRect] = [:]

    /// Computes the nearest reorder insertion point for a window-space top-left point.
    func reorderTarget(at windowPoint: CGPoint, excluding draggedIDs: Set<ShelfItem.ID>) -> ReorderInsertion? {
        let candidates = items.compactMap { item -> (ShelfItem.ID, CGRect)? in
            guard !draggedIDs.contains(item.id), let frame = itemWindowFrames[item.id] else { return nil }
            return (item.id, frame)
        }
        guard !candidates.isEmpty else { return nil }
        let nearest = candidates.min { lhs, rhs in
            let dl = hypot(windowPoint.x - lhs.1.midX, windowPoint.y - lhs.1.midY)
            let dr = hypot(windowPoint.x - rhs.1.midX, windowPoint.y - rhs.1.midY)
            return dl < dr
        }
        guard let (id, frame) = nearest else { return nil }
        let after = (viewMode == .list) ? (windowPoint.y > frame.midY) : (windowPoint.x > frame.midX)
        return ReorderInsertion(itemID: id, after: after)
    }

    /// An item the expanded view should scroll into view, e.g. after type-select.
    var scrollTarget: ShelfItem.ID?
    /// Whether files are being dragged over the shelf, for the drop highlight.
    var isDropTargeted = false
    /// Whether the shelf has ever held items, so an emptied unpinned shelf can close itself
    /// while a freshly created empty one stays open.
    private(set) var hasHadItems = false
    @ObservationIgnored private var selectionAnchor: ShelfItem.ID?
    @ObservationIgnored private var nextAddedSequence: Int64 = 1

    init(id: UUID = UUID()) {
        self.id = id
    }

    /// Adds file URLs, skipping ones already on the shelf, assigning deterministic
    /// chronological timestamps and monotonic persisted sequence numbers.
    func add(_ urls: [URL], addedAt: Date = .now) {
        let existing = Set(items.map { $0.url.standardizedFileURL })
        var seen = existing
        var candidates: [(url: URL, capture: CaptureTimestamp?)] = []
        for url in urls where url.isFileURL {
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized).inserted else { continue }
            candidates.append((standardized, CaptureTimestampResolver.resolve(for: standardized)))
        }
        guard !candidates.isEmpty else { return }

        let orderedBatch = (sortMode == .captureTime) ? ShelfOrder.sortIncomingBatch(candidates) : candidates
        let baseManualOrder = (items.map(\.manualOrder).max() ?? -1) + 1
        for (offset, entry) in orderedBatch.enumerated() {
            let seq = nextAddedSequence
            nextAddedSequence += 1
            let item = ShelfItem(
                url: entry.url,
                captureTimestamp: entry.capture,
                resolveTimestamp: false,
                addedAt: addedAt,
                addedSequence: seq,
                manualOrder: baseManualOrder + offset
            )
            items.append(item)
        }
        hasHadItems = true
        isTransientShakeShelf = false
        applySort()
    }

    /// Restores shelf contents, ordering, and metadata from a persisted snapshot.
    func restore(from snapshot: ShelfSnapshot, resolvedItems: [(url: URL, item: ShelfSnapshot.Item)]) {
        customTitle = snapshot.customTitle
        colorTag = snapshot.colorTag
        isPinned = snapshot.isPinned
        watchedFolderID = snapshot.watchedFolderID
        watchedFolderName = snapshot.watchedFolderName
        isExpanded = snapshot.isExpanded
        viewMode = snapshot.viewMode
        dockedEdge = snapshot.dockedEdge
        sortMode = snapshot.sortMode
        sortDirection = snapshot.sortDirection

        var seen: Set<URL> = []
        var restored: [ShelfItem] = []
        var maxSequence: Int64 = 0

        for (index, entry) in resolvedItems.enumerated() {
            let standardized = entry.url.standardizedFileURL
            guard seen.insert(standardized).inserted else { continue }
            let saved = entry.item
            let capture: CaptureTimestamp?
            if let date = saved.captureDate {
                capture = CaptureTimestamp(date: date, source: saved.captureDateSource ?? .fileCreation)
            } else {
                capture = CaptureTimestampResolver.resolve(for: standardized)
            }
            let seq = saved.addedSequence ?? Int64(index + 1)
            maxSequence = max(maxSequence, seq)
            let manual = saved.manualOrder ?? index
            let item = ShelfItem(
                url: standardized,
                id: saved.id ?? UUID(),
                captureTimestamp: capture,
                resolveTimestamp: false,
                addedAt: saved.addedAt ?? .now,
                addedSequence: seq,
                manualOrder: manual,
                bookmark: saved.bookmark
            )
            restored.append(item)
        }

        items = restored
        nextAddedSequence = maxSequence + 1
        if !items.isEmpty { hasHadItems = true }
        applySort()
    }

    func remove(_ ids: Set<ShelfItem.ID>) {
        guard !ids.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        if sortMode == .manual {
            reindexManualOrder()
        }
    }

    /// Updates explicit sort mode and optional direction, immediately re-sorting items.
    func setSort(mode: ShelfSortMode, direction: ShelfSortDirection? = nil) {
        if mode == .manual && sortMode != .manual {
            reindexManualOrder()
        }
        sortMode = mode
        if let direction {
            sortDirection = direction
        }
        applySort()
    }

    func toggleSortDirection() {
        if sortMode == .manual {
            // Reversing manual order reverses items explicitly so the button always has clear effect.
            items.reverse()
            reindexManualOrder()
            return
        }
        sortDirection.toggle()
        applySort()
    }

    /// Moves the items in `ids` (preserving their relative order) to `destinationIndex`
    /// in the final array, switching the shelf to `.manual` sort mode.
    func moveItems(_ ids: Set<ShelfItem.ID>, toIndex destinationIndex: Int) {
        guard !ids.isEmpty else { return }
        if sortMode != .manual {
            reindexManualOrder()
            sortMode = .manual
        }
        let moving = items.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return }
        var remaining = items.filter { !ids.contains($0.id) }
        let clamped = max(0, min(destinationIndex, remaining.count))
        remaining.insert(contentsOf: moving, at: clamped)
        items = remaining
        reindexManualOrder()
    }

    /// Moves `ids` before `targetID` (or after `targetID` when `after == true`).
    func moveItems(_ ids: Set<ShelfItem.ID>, relativeTo targetID: ShelfItem.ID, after: Bool = false) {
        guard !ids.isEmpty, !ids.contains(targetID) else { return }
        if sortMode != .manual {
            reindexManualOrder()
            sortMode = .manual
        }
        let moving = items.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return }
        var remaining = items.filter { !ids.contains($0.id) }
        guard let targetIndex = remaining.firstIndex(where: { $0.id == targetID }) else { return }
        let insertionIndex = after ? targetIndex + 1 : targetIndex
        remaining.insert(contentsOf: moving, at: insertionIndex)
        items = remaining
        reindexManualOrder()
    }

    /// Moves `ids` by `-1` (earlier) or `+1` (later) in manual order.
    @discardableResult
    func stepItems(_ ids: Set<ShelfItem.ID>, delta: Int) -> Bool {
        guard !ids.isEmpty, delta != 0 else { return false }
        if sortMode != .manual {
            reindexManualOrder()
            sortMode = .manual
        }
        var updated = items
        var didMove = false
        if delta < 0 {
            for index in 1..<updated.count {
                if ids.contains(updated[index].id) && !ids.contains(updated[index - 1].id) {
                    updated.swapAt(index, index - 1)
                    didMove = true
                }
            }
        } else {
            for index in stride(from: updated.count - 2, through: 0, by: -1) {
                if ids.contains(updated[index].id) && !ids.contains(updated[index + 1].id) {
                    updated.swapAt(index, index + 1)
                    didMove = true
                }
            }
        }
        if didMove {
            items = updated
            reindexManualOrder()
        }
        return didMove
    }

    func moveItemsToFront(_ ids: Set<ShelfItem.ID>) {
        moveItems(ids, toIndex: 0)
    }

    func moveItemsToEnd(_ ids: Set<ShelfItem.ID>) {
        moveItems(ids, toIndex: items.count)
    }

    /// Follows files moved by the Actions wheel, retaining chronological metadata,
    /// persisted sequence, order, and selection.
    func relocate(_ moves: [URL: URL]) {
        var movedTo: [URL: ShelfItem] = [:]
        var replaced: [ShelfItem.ID: ShelfItem.ID] = [:]
        for item in items {
            guard let target = moves[item.url.standardizedFileURL]?.standardizedFileURL else { continue }
            let moved = movedTo[target] ?? ShelfItem(
                url: target,
                id: item.id,
                captureTimestamp: item.captureTimestamp,
                resolveTimestamp: false,
                addedAt: item.addedAt,
                addedSequence: item.addedSequence,
                manualOrder: item.manualOrder
            )
            movedTo[target] = moved
            replaced[item.id] = moved.id
        }
        var kept: [ShelfItem] = []
        var placed: Set<ShelfItem.ID> = []
        for item in items {
            if let target = moves[item.url.standardizedFileURL]?.standardizedFileURL, let moved = movedTo[target] {
                if placed.insert(moved.id).inserted { kept.append(moved) }
            } else if let moved = movedTo[item.url.standardizedFileURL] {
                replaced[item.id] = moved.id
            } else {
                kept.append(item)
            }
        }
        items = kept
        selection = Set(selection.map { replaced[$0] ?? $0 })
        if let anchor = selectionAnchor { selectionAnchor = replaced[anchor] ?? anchor }
        if let target = scrollTarget { scrollTarget = replaced[target] ?? target }
        applySort()
    }

    func removeMissingFiles() {
        remove(Set(items.filter { !$0.exists }.map(\.id)))
    }

    /// Cleans up after files were dragged off the shelf: drops items whose file was
    /// moved away, and optionally every dragged item. Skips removal when the drag
    /// was an internal reorder inside this same shelf.
    func didDragOut(_ dragged: [ShelfItem], operation: NSDragOperation, removeDragged: Bool) {
        if didPerformInternalReorder {
            didPerformInternalReorder = false
            return
        }
        guard !operation.isEmpty else { return }
        if removeDragged {
            remove(Set(dragged.map(\.id)))
        }
        removeMissingFiles()
        // The destination may finish moving the files after the drag session ends.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.removeMissingFiles()
        }
    }

    /// The canonical ordered items used identically by Grid, List, Collapsed Preview,
    /// Selection, and Outbound Drag payload construction.
    var orderedItems: [ShelfItem] { items }

    /// The first three items in canonical order for collapsed stack preview (index 0 on top).
    var collapsedPreviewItems: [ShelfItem] { Array(items.prefix(3)) }

    /// Selected items, strictly in canonical shelf order (never click order).
    var selectedItems: [ShelfItem] {
        items.filter { selection.contains($0.id) }
    }

    /// The items an action on `item` applies to: the whole selection (in canonical order)
    /// if `item` is part of it, otherwise just `item`.
    func targets(for item: ShelfItem) -> [ShelfItem] {
        selection.contains(item.id) ? selectedItems : [item]
    }

    /// Outbound drag items in exact canonical order: all items when dragging the collapsed stack,
    /// or `targets(for:)` when dragging from an expanded item.
    func outboundDragItems(for anchorItem: ShelfItem? = nil) -> [ShelfItem] {
        guard let anchorItem else { return items }
        return targets(for: anchorItem)
    }

    /// The selection (in canonical order), or every item when nothing is selected.
    var selectionOrAll: [ShelfItem] {
        selection.isEmpty ? items : selectedItems
    }

    /// Updates the selection for a click, following Finder's ⌘/⇧ conventions.
    func select(_ item: ShelfItem, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selection.remove(item.id) == nil { selection.insert(item.id) }
            selectionAnchor = item.id
        } else if modifiers.contains(.shift),
                  let anchor = selectionAnchor,
                  let from = items.firstIndex(where: { $0.id == anchor }),
                  let to = items.firstIndex(where: { $0.id == item.id }) {
            selection = Set(items[min(from, to)...max(from, to)].map(\.id))
        } else {
            selection = [item.id]
            selectionAnchor = item.id
        }
    }

    func selectAll() {
        selection = Set(items.map(\.id))
    }

    /// Effective display name: custom title, else watched folder name, else nil.
    var effectiveTitle: String? {
        if let custom = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        if let watched = watchedFolderName?.trimmingCharacters(in: .whitespacesAndNewlines), !watched.isEmpty {
            return watched
        }
        return nil
    }

    /// A short name for menus: custom title (if set), else the first file, and count.
    var summary: String {
        if let title = effectiveTitle {
            return items.isEmpty ? title : "\(title) (\(items.count))"
        }
        guard let first = items.first else { return "Empty shelf" }
        return items.count == 1 ? first.name : "\(first.name) + \(items.count - 1) more"
    }

    /// Selects the first item whose name starts with `prefix` and scrolls to it.
    @discardableResult
    func typeSelect(_ prefix: String) -> Bool {
        guard let index = TypeSelect.match(prefix, in: items.map(\.name)) else { return false }
        select(items[index], modifiers: [])
        scrollTarget = items[index].id
        return true
    }

    /// Applies the current sort mode and direction deterministically.
    func applySort() {
        let mode = sortMode
        let direction = sortDirection
        items.sort { ShelfOrder.precedes($0.orderKey, $1.orderKey, mode: mode, direction: direction) }
    }

    private func reindexManualOrder() {
        for (index, item) in items.enumerated() {
            item.manualOrder = index
        }
    }
}
