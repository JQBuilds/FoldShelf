import AppKit
import Foundation
import Testing
@testable import OpenShelf

@MainActor
struct MultiShelfAndUITests {
    private func makeTempDir(_ prefix: String = "openshelf-p1") throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func touch(_ name: String, content: String = "data", in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(content.utf8).write(to: url)
        return url
    }

    @Test func pinnedShelvesSortFirstResistCloseUnpinnedAndSurviveEmptying() throws {
        _ = NSApplication.shared
        let dir = try makeTempDir("openshelf-pin")
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = try touch("a.txt", in: dir)
        let b = try touch("b.txt", in: dir)

        let manager = ShelfManager(storeURL: dir.appendingPathComponent("shelves.json"))
        defer { manager.closeAll(includingPinned: true) }

        let pinned = manager.newShelf(with: [a], near: NSPoint(x: 240, y: 300), title: "Research Inbox")
        pinned.isPinned = true
        pinned.colorTag = .teal
        let regular = manager.newShelf(with: [b], near: NSPoint(x: 520, y: 300))

        // Pinned shelf always appears ahead of regular shelves in menu order.
        #expect(manager.openShelves.first === pinned)
        #expect(pinned.summary == "Research Inbox (1)")

        // Close unpinned leaves pinned shelf open.
        manager.closeAll(includingPinned: false)
        #expect(manager.openShelves.count == 1 && manager.openShelves.first === pinned)
        #expect(regular.items.count == 1)

        // Removing the last item from a pinned shelf keeps it open.
        pinned.remove(Set(pinned.items.map(\.id)))
        #expect(pinned.items.isEmpty)
        #expect(manager.openShelves.contains(where: { $0 === pinned }))
    }

    @Test func recentlyClosedShelvesPersistAndReopenWithMetadataAndOrder() throws {
        _ = NSApplication.shared
        let dir = try makeTempDir("openshelf-recent")
        defer { try? FileManager.default.removeItem(at: dir) }
        let f1 = try touch("01.txt", in: dir)
        let f2 = try touch("02.txt", in: dir)
        let storeURL = dir.appendingPathComponent("shelves.json")

        let manager = ShelfManager(storeURL: storeURL)
        defer { manager.closeAll(includingPinned: true) }

        let shelf = manager.newShelf(with: [f1, f2], near: NSPoint(x: 320, y: 320), title: "Paper Figs")
        shelf.colorTag = .violet
        shelf.moveItemsToFront([shelf.items[1].id]) // manual order: [02.txt, 01.txt]
        #expect(shelf.items.map(\.name) == ["02.txt", "01.txt"])

        manager.closeAll(includingPinned: true)
        #expect(manager.openShelves.isEmpty)
        #expect(manager.recentlyClosed.count == 1)
        #expect(manager.recentlyClosed.first?.snapshot.customTitle == "Paper Figs")

        // Reload into a fresh manager to confirm persistence across restarts.
        let reloaded = ShelfManager(storeURL: storeURL)
        defer { reloaded.closeAll(includingPinned: true) }
        #expect(reloaded.recentlyClosed.count == 1)

        let reopened = try #require(reloaded.reopenLastClosed())
        #expect(reopened.customTitle == "Paper Figs")
        #expect(reopened.colorTag == .violet)
        #expect(reopened.sortMode == .manual)
        #expect(reopened.items.map(\.name) == ["02.txt", "01.txt"])
        #expect(reloaded.recentlyClosed.isEmpty)
    }

    @Test func internalReorderTargetAndDidDragOutGuardPreserveItems() throws {
        let dir = try makeTempDir("openshelf-reorder")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try ["a.png", "b.png", "c.png"].map { try touch($0, in: dir) }

        let shelf = Shelf()
        shelf.viewMode = .list
        shelf.add(files)
        shelf.itemWindowFrames = [
            shelf.items[0].id: CGRect(x: 0, y: 0, width: 200, height: 36),
            shelf.items[1].id: CGRect(x: 0, y: 40, width: 200, height: 36),
            shelf.items[2].id: CGRect(x: 0, y: 80, width: 200, height: 36),
        ]

        // Dragging item 0 over bottom half of item 2 targets `after: true` on item 2.
        let target = try #require(shelf.reorderTarget(at: CGPoint(x: 100, y: 110), excluding: [shelf.items[0].id]))
        #expect(target == Shelf.ReorderInsertion(itemID: shelf.items[2].id, after: true))

        shelf.moveItems([shelf.items[0].id], relativeTo: target.itemID, after: target.after)
        #expect(shelf.sortMode == .manual)
        #expect(shelf.items.map(\.name) == ["b.png", "c.png", "a.png"])

        // When internal reorder finishes, didDragOut must NOT remove items even when removeDragged is true.
        shelf.didPerformInternalReorder = true
        shelf.didDragOut([shelf.items[2]], operation: .move, removeDragged: true)
        #expect(shelf.items.count == 3)
    }

    @Test func favoriteDestinationCopyLeavesOriginalsUntouched() throws {
        let dir = try makeTempDir("openshelf-fav")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("Target", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let orig = try touch("figure.png", content: "pixels", in: dir)

        let fav = FavoriteDestination(url: dest)
        let resolved = try #require(fav.resolve())
        let result = FileActions.copy([orig], into: resolved)
        #expect(result.failures.isEmpty)
        #expect(result.copied.count == 1)
        #expect(FileManager.default.fileExists(atPath: orig.path))
        #expect(FileManager.default.fileExists(atPath: result.copied[0].path))
    }

    @Test func languageResolutionAndLocalizationPreserveProductNames() {
        #expect(AppLanguage.system.resolved(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["en-US"]) == .en)
        #expect(AppLanguage.zhHans.resolved(preferredLanguages: ["en-US"]) == .zhHans)
        #expect(AppLanguage.en.resolved(preferredLanguages: ["zh-Hans-CN"]) == .en)

        let previous = Preferences.shared.language
        defer { Preferences.shared.language = previous }

        Preferences.shared.language = .zhHans
        #expect(L10n.sortModeTitle(.captureTime) == "拍摄时间")
        #expect(L10n.tr("Show in Finder", "在 Finder 中显示").contains("Finder"))

        Preferences.shared.language = .en
        #expect(L10n.sortModeTitle(.captureTime) == "Capture Time")
    }
}
