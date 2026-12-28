import AppKit
import Observation

/// Creates shelves, keeps track of which one was used most recently, manages
/// recently closed shelves, and saves them so they come back after a relaunch.
@MainActor
@Observable
final class ShelfManager {
    /// Active app-level shelf manager for menu actions (e.g. relocate / ordered staging).
    static weak var active: ShelfManager?

    private static let maxRecentlyClosed = 15

    /// Ordered from least to most recently used.
    private var controllers: [ShelfWindowController] = []
    /// Most recently closed non-empty shelves first, persisted between launches.
    private(set) var recentlyClosed: [RecentlyClosedShelf] = []
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let storeURL: URL
    @ObservationIgnored private let recentlyClosedURL: URL
    @ObservationIgnored private let isScreenshotFolder: (WatchedFolder.ID) -> Bool
    @ObservationIgnored private var isSaving = true
    /// The shelf each watched folder's new files go on, while it's open.
    @ObservationIgnored private var watchedFolderShelves: [WatchedFolder.ID: Shelf.ID] = [:]

    /// Whether Hide Shelves has put every shelf out of sight. They stay open,
    /// with their files and places, until Show Shelves; a relaunch shows them.
    private(set) var areHidden = false

    init(
        storeURL: URL = ShelfStore.defaultURL,
        recentlyClosedURL: URL? = nil,
        isScreenshotFolder: ((WatchedFolder.ID) -> Bool)? = nil
    ) {
        self.storeURL = storeURL
        self.recentlyClosedURL = recentlyClosedURL
            ?? storeURL.deletingLastPathComponent().appendingPathComponent("recently-closed-shelves.json")
        self.isScreenshotFolder = isScreenshotFolder ?? { id in
            WatchedFolders.shared.folders.contains { $0.id == id && $0.isScreenshots }
        }
        self.recentlyClosed = ShelfStore.loadRecentlyClosed(from: self.recentlyClosedURL)
    }

    var hasShelves: Bool { !controllers.isEmpty }

    /// Open shelves, pinned first then most recently used first, for the menu-bar menu.
    var openShelves: [Shelf] {
        let mru = controllers.reversed().map(\.shelf)
        let pinned = mru.filter(\.isPinned)
        let regular = mru.filter { !$0.isPinned }
        return pinned + regular
    }

    /// The selected files of the shelf that has keyboard focus, or nil when none has.
    var keyShelfSelection: [URL]? {
        keyShelf?.selectedItems.map(\.url)
    }

    /// The selected files of the most recently used shelf. None while shelves
    /// are hidden, so the wheel shortcut doesn't act on files out of sight.
    var recentShelfSelection: [URL] {
        guard !areHidden else { return [] }
        return controllers.last?.shelf.selectedItems.map(\.url) ?? []
    }

    /// The shelf with keyboard focus, or nil when none has one (always nil
    /// while shelves are hidden).
    var keyShelf: Shelf? {
        guard !areHidden else { return nil }
        return controllers.first { $0.window?.isKeyWindow == true }?.shelf
    }

    /// The most recently used shelf, or nil when none is open.
    var recentShelf: Shelf? { controllers.last?.shelf }

    /// Whether `point` (in screen coordinates) is already inside any visible shelf panel.
    func hasVisibleShelf(containing point: NSPoint) -> Bool {
        guard !areHidden else { return false }
        return controllers.contains { controller in
            controller.isPanelVisible && (controller.frameShown?.insetBy(dx: -12, dy: -12).contains(point) ?? false)
        }
    }

    /// Puts every shelf out of sight, edge tabs too, keeping each as it is.
    func hideAll() {
        guard hasShelves else { return }
        areHidden = true
        for controller in controllers {
            controller.setUserHidden(true)
        }
    }

    /// Brings hidden shelves back as they were: where they were, and those
    /// tucked behind an edge still tucked there, as their tabs.
    func unhideAll() {
        guard areHidden else { return }
        areHidden = false
        for controller in controllers {
            controller.setUserHidden(false)
        }
    }

    /// The menu's single Hide Shelves / Show Shelves item.
    func toggleHidden() {
        areHidden ? unhideAll() : hideAll()
    }

    /// Showing one shelf, from the menu, brings the others back too.
    func show(_ shelf: Shelf) {
        unhideAll()
        controllers.first { $0.shelf === shelf }?.bringForward(focus: true)
    }

    /// A new shelf while shelves are hidden brings them all back with it.
    @discardableResult
    func newShelf(
        with urls: [URL] = [],
        near location: NSPoint = NSEvent.mouseLocation,
        title: String? = nil,
        isTransientShake: Bool = false
    ) -> Shelf {
        unhideAll()
        return makeShelf(with: urls, near: location, title: title, isTransientShake: isTransientShake)
    }

    /// Opens a shelf without changing whether shelves are hidden: while they
    /// are, it joins them out of sight.
    private func makeShelf(
        with urls: [URL],
        near location: NSPoint,
        title: String? = nil,
        isTransientShake: Bool = false
    ) -> Shelf {
        let shelf = Shelf()
        shelf.customTitle = title
        shelf.isTransientShakeShelf = isTransientShake && urls.isEmpty
        shelf.add(urls)
        open(ShelfWindowController(shelf: shelf, near: location))
        return shelf
    }

    /// Dismisses any shake-summoned shelf that never received a drop.
    func dismissEmptyTransientShakeShelves() {
        let stale = controllers.filter { $0.shelf.isTransientShakeShelf && $0.shelf.items.isEmpty && !$0.shelf.isPinned }
        for controller in stale {
            controller.dismiss()
        }
    }

    /// Adding files while shelves are hidden brings them all back, so the
    /// files land somewhere they can be seen.
    func addToRecentShelf(_ urls: [URL], near fallbackLocation: NSPoint = NSEvent.mouseLocation) {
        guard let recent = controllers.last else {
            newShelf(with: urls, near: fallbackLocation)
            return
        }
        unhideAll()
        recent.shelf.add(urls)
        recent.present()
        scheduleSave()
    }

    /// Puts files that just arrived in a watched folder on that folder's
    /// shelf, sliding it out if it's hidden at an edge, or on a new shelf
    /// when the folder doesn't have one open (yet, or any more).
    /// Arrivals don't undo Hide Shelves: while shelves are hidden the files
    /// go on the folder's shelf, or a new one, out of sight with the rest.
    @discardableResult
    func addArrivals(
        _ urls: [URL],
        fromWatchedFolder folderID: WatchedFolder.ID,
        folderName: String? = nil,
        isScreenshots: Bool = false
    ) -> Shelf {
        if let shelfID = watchedFolderShelves[folderID],
           let controller = controllers.first(where: { $0.shelf.id == shelfID }) {
            controller.shelf.add(urls)
            controller.present()
            scheduleSave()
            return controller.shelf
        }
        let shelf = Shelf()
        shelf.watchedFolderID = folderID
        shelf.watchedFolderName = folderName
        shelf.add(urls)
        open(ShelfWindowController(shelf: shelf, near: NSEvent.mouseLocation, screenshotTopRight: isScreenshots))
        watchedFolderShelves[folderID] = shelf.id
        return shelf
    }

    /// Adds the files a conversion or tool wrote back to the shelf the
    /// operation was started from, when Settings → Shelves allows it and
    /// that shelf is still open. Does nothing otherwise — including when the
    /// shelf was closed or removed while the operation ran, which is never
    /// treated as a reason to reopen it.
    /// - Parameter isEnabled: nil reads Settings → Shelves' toggle; tests
    ///   pass an explicit value instead.
    func addConversionResults(_ urls: [URL], sourceShelfID: Shelf.ID?, isEnabled: Bool? = nil) {
        let isEnabled = isEnabled ?? Preferences.shared.addsConversionResultsToShelf
        guard !urls.isEmpty,
              let shelf = ShelfConversionTarget.resolve(sourceShelfID: sourceShelfID, isEnabled: isEnabled, openShelves: openShelves)
        else { return }
        shelf.add(urls)
        scheduleSave()
    }

    /// Updates every open reference after files move through the Actions wheel.
    func relocate(_ moves: [URL: URL]) {
        guard !moves.isEmpty else { return }
        for controller in controllers { controller.shelf.relocate(moves) }
        scheduleSave()
    }

    func closeAll(includingPinned: Bool = true) {
        let targets = includingPinned ? controllers : controllers.filter { !$0.shelf.isPinned }
        for controller in targets {
            controller.dismiss()
        }
    }

    // MARK: Recently closed shelves

    /// Reopens a recently closed shelf by ID, restoring its files, ordering, and metadata.
    @discardableResult
    func reopenRecentlyClosed(_ id: UUID) -> Shelf? {
        guard let index = recentlyClosed.firstIndex(where: { $0.id == id }) else { return nil }
        let entry = recentlyClosed.remove(at: index)
        saveRecentlyClosedNow()
        return restore(snapshot: entry.snapshot, unhide: true)
    }

    /// Reopens the most recently closed shelf, if any.
    @discardableResult
    func reopenLastClosed() -> Shelf? {
        guard let first = recentlyClosed.first else { return nil }
        return reopenRecentlyClosed(first.id)
    }

    func clearRecentlyClosed() {
        recentlyClosed.removeAll()
        saveRecentlyClosedNow()
    }

    private func recordRecentlyClosed(_ snapshot: ShelfSnapshot) {
        guard !snapshot.items.isEmpty else { return }
        let keyPaths = snapshot.items.map(\.path)
        recentlyClosed.removeAll { $0.snapshot.items.map(\.path) == keyPaths && $0.snapshot.customTitle == snapshot.customTitle }
        recentlyClosed.insert(RecentlyClosedShelf(closedAt: .now, snapshot: snapshot), at: 0)
        if recentlyClosed.count > Self.maxRecentlyClosed {
            recentlyClosed.removeLast(recentlyClosed.count - Self.maxRecentlyClosed)
        }
        saveRecentlyClosedNow()
    }

    private func saveRecentlyClosedNow() {
        guard isSaving else { return }
        try? ShelfStore.saveRecentlyClosed(recentlyClosed, to: recentlyClosedURL)
    }

    // MARK: Saving and restoring

    /// Reopens the shelves saved at the end of the last session. Files that no
    /// longer exist are skipped, and unpinned shelves left with nothing aren't reopened.
    func restoreSavedShelves() {
        for snapshot in ShelfStore.load(from: storeURL) {
            _ = restore(snapshot: snapshot, unhide: false)
        }
        scheduleSave()
    }

    @discardableResult
    private func restore(snapshot: ShelfSnapshot, unhide: Bool) -> Shelf? {
        let resolved: [(url: URL, item: ShelfSnapshot.Item)] = snapshot.items.compactMap { item in
            guard let url = ShelfStore.resolve(item) else { return nil }
            return (url, item)
        }
        guard !resolved.isEmpty || snapshot.isPinned else { return nil }
        if unhide { unhideAll() }
        let shelf = Shelf(id: snapshot.id ?? UUID())
        shelf.restore(from: snapshot, resolvedItems: resolved)
        if let folderID = shelf.watchedFolderID {
            watchedFolderShelves[folderID] = shelf.id
        }
        // Existing screenshot shelves from older builds migrate once. A user-moved
        // shelf persists false and returns to that manual position on later launches.
        let wasScreenshotFolder = snapshot.watchedFolderID.map(isScreenshotFolder) ?? false
        let anchor = snapshot.screenshotTopRight ?? wasScreenshotFolder
        open(ShelfWindowController(shelf: shelf, near: NSEvent.mouseLocation, restoringFrame: snapshot.frame, screenshotTopRight: anchor))
        return shelf
    }

    /// Writes every open shelf to disk right away, e.g. when quitting.
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard isSaving else { return }
        try? ShelfStore.save(controllers.compactMap(\.snapshot), to: storeURL)
        try? ShelfStore.saveRecentlyClosed(recentlyClosed, to: recentlyClosedURL)
    }

    /// Stops writing shelves to disk, for quitting after Settings → Storage →
    /// Remove All, so the saved shelves it removed don't come back.
    func stopSaving() {
        saveTask?.cancel()
        saveTask = nil
        isSaving = false
    }

    /// Coalesces bursts of changes (resizing, moving, adding files) into one write.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func open(_ controller: ShelfWindowController) {
        controller.onClose = { [weak self] closed in
            guard let self else { return }
            if let snapshot = closed.snapshot, !snapshot.items.isEmpty {
                recordRecentlyClosed(snapshot)
            }
            if let folderID = closed.shelf.watchedFolderID, watchedFolderShelves[folderID] == closed.shelf.id {
                watchedFolderShelves[folderID] = nil
            }
            controllers.removeAll { $0 === closed }
            // Closing the last hidden shelf (Close All) leaves nothing hidden.
            if controllers.isEmpty { areHidden = false }
            scheduleSave()
        }
        controller.onBecomeKey = { [weak self] active in
            self?.markRecentlyUsed(active)
        }
        controller.onStateChange = { [weak self] in
            self?.scheduleSave()
        }
        controllers.append(controller)
        if areHidden {
            controller.setUserHidden(true)
        } else {
            controller.present()
        }
        scheduleSave()
    }

    private func markRecentlyUsed(_ controller: ShelfWindowController) {
        guard let index = controllers.firstIndex(where: { $0 === controller }) else { return }
        controllers.append(controllers.remove(at: index))
    }
}
