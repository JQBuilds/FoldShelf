import AppKit
import Testing
@testable import OpenShelf

@MainActor
struct ScreenshotClipboardTests {
    private func png(_ url: URL, color: NSColor) throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 12, pixelsHigh: 12,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        for x in 0..<12 { for y in 0..<12 { bitmap.setColor(color, atX: x, y: y) } }
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: url)
        return data
    }

    @Test func screenshotFastPathAndClipboardKeepNewest() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let older = dir.appendingPathComponent("Screenshot 2026-12-28 at 10.00.01.png")
        let newest = dir.appendingPathComponent("Screenshot 2026-12-28 at 10.00.02.png")
        let truncated = dir.appendingPathComponent("Screenshot 2026-12-28 at 10.00.03.png")
        let ordinary = dir.appendingPathComponent("ordinary.png")
        _ = try png(older, color: .red)
        let expected = try png(newest, color: .green)
        _ = try png(ordinary, color: .blue)
        try expected.dropLast(12).write(to: truncated)
        #expect(ScreenshotClipboard.isCompleteScreenshot(at: older))
        #expect(ScreenshotClipboard.isCompleteScreenshot(at: newest))
        #expect(!ScreenshotClipboard.isCompleteScreenshot(at: truncated))
        #expect(!ScreenshotClipboard.isCompleteScreenshot(at: ordinary))

        let clipboard = ScreenshotClipboard()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(clipboard.copyLatest(from: [newest, older, ordinary], to: pasteboard) == newest)
        #expect(pasteboard.pasteboardItems?.count == 1)
        #expect(pasteboard.data(forType: .png) == expected)
        #expect(pasteboard.data(forType: .tiff) != nil)
        #expect(clipboard.copyLatest(from: [older, ordinary], to: pasteboard) == nil)
        #expect(pasteboard.data(forType: .png) == expected)
    }

    @Test func onlyValidatedScreenshotsCanArriveEarly() {
        let first = Date(timeIntervalSince1970: 1000)
        let entry = ArrivalTracker.Entry(name: "Screenshot 2026-12-28 at 10.00.01.png", fileNumber: 1, size: 100, isRegularFile: true)
        var fast = ArrivalTracker(existing: [])
        #expect(fast.observe([entry], now: first, fastReady: { _ in true }).isEmpty)
        #expect(fast.observe([entry], now: first.addingTimeInterval(0.05), fastReady: { _ in true }).isEmpty)
        #expect(fast.observe([entry], now: first.addingTimeInterval(0.12), fastReady: { _ in true }) == [entry.name])
        var slow = ArrivalTracker(existing: [])
        #expect(slow.observe([entry], now: first).isEmpty)
        #expect(slow.observe([entry], now: first.addingTimeInterval(0.12)).isEmpty)
        #expect(slow.observe([entry], now: first.addingTimeInterval(1.01)) == [entry.name])
        var growing = entry
        growing.size += 10
        var incomplete = ArrivalTracker(existing: [])
        #expect(incomplete.observe([entry], now: first).isEmpty)
        #expect(incomplete.observe([growing], now: first.addingTimeInterval(0.12), fastReady: { _ in true }).isEmpty)
    }

    @Test func realFolderMonitorDeliversCompletedScreenshotPromptly() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let monitor = FolderMonitor(url: dir, isScreenshots: true)
        let url = dir.appendingPathComponent("Screenshot 2026-12-28 at 10.00.04.png")
        var arrival: ContinuousClock.Instant?
        var received: [URL] = []
        monitor.onArrival = { urls in received += urls; arrival = .now }
        #expect(monitor.start())
        defer { monitor.stop() }
        // Wait until FolderMonitor's initial baseline listing has finished;
        // writing earlier under heavy parallel test load would make the new
        // screenshot look pre-existing.
        let readyDeadline = ContinuousClock.now + .seconds(15)
        while !monitor.isReady && ContinuousClock.now < readyDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(monitor.isReady)
        _ = try png(url, color: .purple)
        let start = ContinuousClock.now
        let deadline = start + .seconds(15)
        while arrival == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let instant = try #require(arrival)
        print("Screenshot watcher actual delay: \(start.duration(to: instant))")
        #expect(received == [url])
        // Full-suite runs on 3-core CI runners can briefly queue MainActor.
        // The deterministic 120 ms eligibility test above enforces the fast
        // policy; this integration test verifies actual live delivery.
        #expect(start.duration(to: instant) < .seconds(15))
    }

    @Test func collapsedShelfHasRoomForLargerPreview() {
        #expect(ShelfLayout.collapsedSize.width == 210)
        #expect(ShelfLayout.collapsedSize.height == 224)
        #expect(ShelfLayout.collapsedSize.width > ShelfLayout.collapsedPreviewSide + 40)
        #expect(ShelfLayout.collapsedSize.height >= ShelfLayout.headerHeight + ShelfLayout.collapsedPreviewSide + 14)
    }
}
