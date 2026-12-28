import AppKit
import Testing
@testable import OpenShelf

@MainActor
struct ScreenshotAnchorTests {
    @Test func rightTopFrameRespectsMenuBarAndSecondaryDisplay() {
        let visible = CGRect(x: -1920, y: 25, width: 1920, height: 1015)
        let collapsed = ShelfLayout.screenshotFrame(size: ShelfLayout.collapsedSize, in: visible)
        let expanded = ShelfLayout.screenshotFrame(size: CGSize(width: 320, height: 480), in: visible)
        #expect(visible.contains(collapsed))
        #expect(visible.contains(expanded))
        #expect(collapsed.maxX == visible.maxX - 12 && collapsed.maxY == visible.maxY - 12)
        #expect(expanded.maxX == collapsed.maxX && expanded.maxY == collapsed.maxY)
    }

    @Test func actualScreenshotShelfAnchorsAndRetainsManualMove() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = folder.appendingPathComponent("shelves.json")
        let manager = ShelfManager(storeURL: store)
        defer { manager.closeAll(); manager.saveNow(); try? FileManager.default.removeItem(at: folder) }
        let id = UUID()
        let a = folder.appendingPathComponent("Screenshot 2026-12-28 at 10.00.01.png")
        let b = folder.appendingPathComponent("Screenshot 2026-12-28 at 10.00.02.png")
        try Data("one".utf8).write(to: a)
        try Data("two".utf8).write(to: b)
        let shelf = manager.addArrivals([a], fromWatchedFolder: id, folderName: "Screenshots", isScreenshots: true)
        let controller = try #require(NSApp.windows.compactMap { $0.windowController as? ShelfWindowController }.first { $0.shelf === shelf })
        let panel = try #require(controller.window)
        let visible = try #require(panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame)
        let first = try #require(controller.frameShown)
        #expect(abs(first.maxX - (visible.maxX - 12)) < 2)
        #expect(abs(first.maxY - (visible.maxY - 12)) < 2)
        #expect(shelf.dockedEdge == nil)
        #expect(controller.snapshot?.screenshotTopRight == true)
        #expect(manager.addArrivals([b], fromWatchedFolder: id, folderName: "Screenshots", isScreenshots: true) === shelf)
        shelf.isExpanded = true
        // Wait for the expanded layout animation to finish completely even under heavy parallel test load.
        for _ in 0..<80 {
            if !controller.isAnimatingFrame,
               let current = controller.frameShown,
               abs(current.width - ShelfLayout.expandedWidth) < 2 {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        let expanded = try #require(controller.frameShown)
        #expect(abs(expanded.width - ShelfLayout.expandedWidth) < 2)
        #expect(abs(expanded.maxX - first.maxX) < 2)
        #expect(abs(expanded.maxY - first.maxY) < 2)
        #expect(shelf.dockedEdge == nil)
        #expect(shelf.anchorsTopRight == true)
        let moved = CGPoint(x: visible.midX - expanded.width / 2, y: visible.midY - expanded.height / 2)
        panel.setFrameOrigin(moved)
        controller.windowDidMove(Notification(name: NSWindow.didMoveNotification, object: panel))
        try await Task.sleep(for: .milliseconds(250))
        #expect(controller.snapshot?.screenshotTopRight == false)
        #expect(shelf.anchorsTopRight == false)
        #expect(abs((controller.frameShown?.minX ?? 0) - moved.x) < 2)
    }
}
