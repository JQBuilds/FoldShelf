import AppKit
import CoreText
import CryptoKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import OpenShelf

/// Generates visibly numbered synthetic PNG screenshots with optional EXIF capture metadata
/// and controlled filesystem timestamps, using thread-safe CoreGraphics + CoreText (no AppKit
/// calls off MainActor), used to test P0 ordering end to end.
private enum SyntheticScreenshots {
    static func makeNumberedPNG(
        number: Int,
        at url: URL,
        exifDateTimeOriginal: String? = nil,
        exifSubsec: String? = nil,
        creationDate: Date? = nil,
        modificationDate: Date? = nil
    ) throws {
        let width = 160
        let height = 100
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "SyntheticScreenshots", code: 1)
        }
        // Distinct pastel tint per index using pure CoreGraphics (100% thread-safe).
        let palette: [(CGFloat, CGFloat, CGFloat)] = [
            (0.96, 0.78, 0.78), (0.96, 0.87, 0.74), (0.94, 0.95, 0.74), (0.80, 0.95, 0.76), (0.75, 0.94, 0.86),
            (0.76, 0.93, 0.96), (0.78, 0.85, 0.96), (0.86, 0.80, 0.96), (0.95, 0.79, 0.93), (0.96, 0.78, 0.85),
        ]
        let c = palette[(number - 1) % palette.count]
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [c.0, c.1, c.2, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.2, 0.2, 0.2, 0.4])!)
        ctx.setLineWidth(2)
        ctx.stroke(CGRect(x: 4, y: 4, width: width - 8, height: height - 8))

        let label = String(format: "%02d", number)
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 44, nil)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(colorSpace: colorSpace, components: [0.1, 0.1, 0.1, 1.0])!,
        ]
        let attrStr = CFAttributedStringCreate(nil, label as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, [])
        ctx.textPosition = CGPoint(
            x: (CGFloat(width) - bounds.width) / 2 - bounds.origin.x,
            y: (CGFloat(height) - bounds.height) / 2 - bounds.origin.y
        )
        CTLineDraw(line, ctx)

        guard let cgImage = ctx.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else {
            throw NSError(domain: "SyntheticScreenshots", code: 2)
        }
        var properties: [CFString: Any] = [:]
        if let exifDateTimeOriginal {
            var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: exifDateTimeOriginal]
            if let exifSubsec { exif[kCGImagePropertyExifSubsecTimeOriginal] = exifSubsec }
            properties[kCGImagePropertyExifDictionary] = exif
        }
        CGImageDestinationAddImage(destination, cgImage, properties.isEmpty ? nil : properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "SyntheticScreenshots", code: 3)
        }

        var attrsToSet: [FileAttributeKey: Any] = [:]
        if let creationDate { attrsToSet[.creationDate] = creationDate }
        if let modificationDate { attrsToSet[.modificationDate] = modificationDate }
        if !attrsToSet.isEmpty {
            try FileManager.default.setAttributes(attrsToSet, ofItemAtPath: url.path)
        }
    }

    static func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

struct CaptureTimestampTests {
    @Test func parsesEXIFWithSubsecondsAndTimezone() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let a = CaptureTimestampResolver.parseEXIFDate("2026:12:28 11:42:47", subsec: "120", offset: "+00:00", timeZone: utc)
        let b = CaptureTimestampResolver.parseEXIFDate("2026:12:28 11:42:47", subsec: "850", offset: "+00:00", timeZone: utc)
        #expect(a != nil && b != nil)
        #expect(a! < b!)
        #expect(abs((b!.timeIntervalSince(a!)) - 0.73) < 0.001)
    }

    @Test func parsesEnglishAndChineseScreenshotFilenamesIncluding12HourAMPM() {
        let tz = TimeZone(secondsFromGMT: 0)!
        let noon59 = CaptureTimestampResolver.parseScreenshotFilenameDate("Screenshot 2026-12-28 at 12.59.01 PM.png", timeZone: tz)
        let one00 = CaptureTimestampResolver.parseScreenshotFilenameDate("Screenshot 2026-12-28 at 1.00.01 PM.png", timeZone: tz)
        #expect(noon59 != nil && one00 != nil)
        // Crucial: lexicographical filename sort puts "1.00.01 PM" before "12.59.01 PM",
        // but chronological parsing correctly orders 12:59 PM before 1:00 PM!
        #expect(noon59! < one00!)

        let zhAM = CaptureTimestampResolver.parseScreenshotFilenameDate("截屏2026-12-28 上午11.42.47.png", timeZone: tz)
        let zhPM = CaptureTimestampResolver.parseScreenshotFilenameDate("截屏2026-12-28 下午1.05.03.png", timeZone: tz)
        #expect(zhAM != nil && zhPM != nil)
        #expect(zhAM! < zhPM!)

        let zh24 = CaptureTimestampResolver.parseScreenshotFilenameDate("屏幕快照 2026-12-28 14.00.00.png", timeZone: tz)
        #expect(zh24 != nil && zhPM! < zh24!)
    }

    @Test func naturalFileNameCompareOrdersStemBeforeExtension() {
        // Space (ASCII 32) comes before '.' (ASCII 46) in full-string compare,
        // so stem-first comparison is required to keep "Shot.png" before "Shot (2).png".
        #expect(CaptureTimestampResolver.naturalFileNameCompare("Screenshot 10.00.01.png", "Screenshot 10.00.01 (2).png") == .orderedAscending)
        #expect(CaptureTimestampResolver.naturalFileNameCompare("Shot 2.png", "Shot 10.png") == .orderedAscending)
        #expect(CaptureTimestampResolver.naturalFileNameCompare("Shot.png", "Shot 2.png") == .orderedAscending)
    }

    @Test func prefersEXIFOriginalOverLaterFileCreationAndModificationDates() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("openshelf-exif-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = Date()
        let shot1 = dir.appendingPathComponent("z_slow_shot.png")
        let shot2 = dir.appendingPathComponent("a_fast_shot.png")
        // shot1 was captured earlier in EXIF, even though its file was written/created later and has name starting with 'z'.
        try SyntheticScreenshots.makeNumberedPNG(
            number: 1, at: shot1,
            exifDateTimeOriginal: "2026:12:28 10:00:01",
            creationDate: now.addingTimeInterval(5),
            modificationDate: now.addingTimeInterval(10)
        )
        try SyntheticScreenshots.makeNumberedPNG(
            number: 2, at: shot2,
            exifDateTimeOriginal: "2026:12:28 10:00:02",
            creationDate: now.addingTimeInterval(1),
            modificationDate: now.addingTimeInterval(1)
        )

        let ts1 = try #require(CaptureTimestampResolver.resolve(for: shot1))
        let ts2 = try #require(CaptureTimestampResolver.resolve(for: shot2))
        #expect(ts1.source == .exifOriginal)
        #expect(ts2.source == .exifOriginal)
        #expect(ts1.date < ts2.date)
    }
}

@MainActor
struct ScreenshotOrderingTests {
    private func makeTempDir(_ prefix: String = "openshelf-order") throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Creates 10 visibly numbered synthetic PNG screenshots (01..10) with chronological
    /// capture timestamps (`10:00:01`..`10:00:10`), intentionally scrambled names and write completion times.
    private func makeTenSyntheticScreenshots(in dir: URL) throws -> [URL] {
        // Deliberately non-alphabetical stems so any accidental filename sort would fail immediately!
        let scrambledStems = [
            "shot_j_01", "shot_i_02", "shot_h_03", "shot_g_04", "shot_f_05",
            "shot_e_06", "shot_d_07", "shot_c_08", "shot_b_09", "shot_a_10",
        ]
        let base = Date(timeIntervalSince1970: 1_798_452_000) // 2026-12-28
        var urls: [URL] = []
        for idx in 1...10 {
            let url = dir.appendingPathComponent("\(scrambledStems[idx - 1]).png")
            // Deliberately invert modificationDate (slow writes finish later for earlier captures!)
            let captureDate = base.addingTimeInterval(TimeInterval(idx))
            let finishDate = base.addingTimeInterval(TimeInterval(30 - idx))
            let exif = String(format: "2026:12:28 10:00:%02d", idx)
            try SyntheticScreenshots.makeNumberedPNG(
                number: idx,
                at: url,
                exifDateTimeOriginal: exif,
                creationDate: captureDate,
                modificationDate: finishDate
            )
            urls.append(url)
        }
        return urls
    }

    @Test func tenScreenshotsOutOfOrderAsyncBatchesSortOldestCaptureFirst() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shots = try makeTenSyntheticScreenshots(in: dir)
        let originalHashes = try Dictionary(uniqueKeysWithValues: shots.map { ($0, try SyntheticScreenshots.sha256(of: $0)) })

        let shelf = Shelf()
        // Simulate asynchronous arrival across 3 out-of-order batches (fast smaller later shots settle before slow earlier shots).
        shelf.add([shots[9], shots[4], shots[1]])       // 10, 05, 02
        shelf.add([shots[7], shots[0], shots[6], shots[2]]) // 08, 01, 07, 03
        shelf.add([shots[8], shots[5], shots[3]])       // 09, 06, 04
        // Re-adding duplicates must not duplicate or disturb order.
        shelf.add([shots[9], shots[0]])

        let expectedNames = shots.map(\.lastPathComponent)
        // Grid / List canonical order:
        #expect(shelf.orderedItems.map(\.name) == expectedNames)
        // Collapsed stack preview (first 3, index 0 on top):
        #expect(shelf.collapsedPreviewItems.map(\.name) == Array(expectedNames.prefix(3)))
        // Outbound collapsed stack drag order:
        #expect(shelf.outboundDragItems().map(\.name) == expectedNames)

        // Original files must remain 100% untouched.
        for shot in shots {
            #expect(try SyntheticScreenshots.sha256(of: shot) == originalHashes[shot])
        }
    }

    @Test func arrivalTrackerOrdersByCreationDateEvenWhenSlowShotSettlesLater() throws {
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        // S1 captured at t0+1 (takes longer to write), S2 captured at t0+2 (finishes fast).
        let s1Growing = ArrivalTracker.Entry(name: "z_shot_01.png", fileNumber: 101, size: 500, isRegularFile: true, creationDate: t0.addingTimeInterval(1))
        let s1Done = ArrivalTracker.Entry(name: "z_shot_01.png", fileNumber: 101, size: 4000, isRegularFile: true, creationDate: t0.addingTimeInterval(1))
        let s2Done = ArrivalTracker.Entry(name: "a_shot_02.png", fileNumber: 102, size: 1000, isRegularFile: true, creationDate: t0.addingTimeInterval(2))

        // Case A: Both settle in the same poll tick despite non-alphabetical names -> S1 before S2!
        var sameTick = ArrivalTracker(existing: [])
        _ = sameTick.observe([s2Done, s1Done], now: t0)
        let readySameTick = sameTick.observe([s2Done, s1Done], now: t0.addingTimeInterval(1.5))
        #expect(readySameTick == ["z_shot_01.png", "a_shot_02.png"])

        // Case B: S2 settles first, S1 settles later -> when delivered to Shelf, Shelf STILL orders [S1, S2]!
        var staggered = ArrivalTracker(existing: [])
        _ = staggered.observe([s1Growing, s2Done], now: t0)
        let tick1 = staggered.observe([s1Done, s2Done], now: t0.addingTimeInterval(1.2))
        #expect(tick1 == ["a_shot_02.png"]) // S1 grew, so S2 arrived first
        let tick2 = staggered.observe([s1Done, s2Done], now: t0.addingTimeInterval(2.5))
        #expect(tick2 == ["z_shot_01.png"]) // S1 settled second

        let dir = try makeTempDir("openshelf-staggered")
        defer { try? FileManager.default.removeItem(at: dir) }
        let u1 = dir.appendingPathComponent("z_shot_01.png")
        let u2 = dir.appendingPathComponent("a_shot_02.png")
        try SyntheticScreenshots.makeNumberedPNG(number: 1, at: u1, creationDate: t0.addingTimeInterval(1), modificationDate: t0.addingTimeInterval(2.5))
        try SyntheticScreenshots.makeNumberedPNG(number: 2, at: u2, creationDate: t0.addingTimeInterval(2), modificationDate: t0.addingTimeInterval(1.2))

        let shelf = Shelf()
        shelf.add([u2]) // S2 arrived first
        shelf.add([u1]) // S1 arrived second
        #expect(shelf.items.map(\.name) == ["z_shot_01.png", "a_shot_02.png"])
    }

    @Test func partialSelectionAndLocalPasteboardReceiverPreserveExactOrder() throws {
        let dir = try makeTempDir("openshelf-pasteboard")
        defer { try? FileManager.default.removeItem(at: dir) }
        let shots = try makeTenSyntheticScreenshots(in: dir)

        let shelf = Shelf()
        shelf.add(shots.reversed()) // Added completely backwards; shelf sorts oldest first (01..10).

        // User selects #7, then Cmd-clicks #2, then Cmd-clicks #4 (arbitrary click order!).
        shelf.select(shelf.items[6], modifiers: [])
        shelf.select(shelf.items[1], modifiers: .command)
        shelf.select(shelf.items[3], modifiers: .command)

        let selected = shelf.selectedItems
        #expect(selected.map(\.name) == [shots[1].lastPathComponent, shots[3].lastPathComponent, shots[6].lastPathComponent])
        #expect(shelf.outboundDragItems(for: shelf.items[6]).map(\.name) == selected.map(\.name))

        // Verify actual AppKit NSDraggingItem + NSPasteboard payload order in a local receiver!
        let dragItems = DragPayloadBuilder.draggingItems(for: selected, bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
        #expect(dragItems.count == 3)

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        DragPayloadBuilder.writeToPasteboard(selected.map(\.url), pasteboard: pasteboard)

        let receivedViaItems = DragPayloadBuilder.readFileURLs(from: pasteboard)
        let receivedViaPromised = PromisedFiles.draggedFiles(on: pasteboard)
        #expect(receivedViaItems.map(\.lastPathComponent) == selected.map(\.name))
        #expect(receivedViaPromised.map(\.lastPathComponent) == selected.map(\.name))

        // Repeated full-shelf drags remain identical across 5 rounds.
        for _ in 1...5 {
            let fullPB = NSPasteboard.withUniqueName()
            defer { fullPB.releaseGlobally() }
            let outbound = shelf.outboundDragItems()
            DragPayloadBuilder.writeToPasteboard(outbound.map(\.url), pasteboard: fullPB)
            #expect(DragPayloadBuilder.readFileURLs(from: fullPB).map(\.lastPathComponent) == shots.map(\.lastPathComponent))
        }
    }

    @Test func sameTimestampsAndDuplicateBasenamesUseDeterministicTieBreaks() throws {
        let dir = try makeTempDir("openshelf-same-ts")
        defer { try? FileManager.default.removeItem(at: dir) }
        let subA = dir.appendingPathComponent("A", isDirectory: true)
        let subB = dir.appendingPathComponent("B", isDirectory: true)
        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)

        let sameDate = Date(timeIntervalSince1970: 1_798_452_100)
        let baseShot = dir.appendingPathComponent("Screenshot 2026-12-28 at 10.00.01.png")
        let dupShot = dir.appendingPathComponent("Screenshot 2026-12-28 at 10.00.01 (2).png")
        let sameNameA = subA.appendingPathComponent("dup.png")
        let sameNameB = subB.appendingPathComponent("dup.png")

        try SyntheticScreenshots.makeNumberedPNG(number: 1, at: baseShot, exifDateTimeOriginal: "2026:12:28 10:00:01", creationDate: sameDate)
        try SyntheticScreenshots.makeNumberedPNG(number: 2, at: dupShot, exifDateTimeOriginal: "2026:12:28 10:00:01", creationDate: sameDate)
        try SyntheticScreenshots.makeNumberedPNG(number: 3, at: sameNameA, exifDateTimeOriginal: "2026:12:28 10:00:01", creationDate: sameDate)
        try SyntheticScreenshots.makeNumberedPNG(number: 4, at: sameNameB, exifDateTimeOriginal: "2026:12:28 10:00:01", creationDate: sameDate)

        // Pass in scrambled order; deterministic batch tie-break puts baseShot before dupShot, and subA/dup.png before subB/dup.png.
        let shelf = Shelf()
        shelf.add([dupShot, sameNameB, baseShot, sameNameA])
        #expect(shelf.items.map(\.url.path) == [
            sameNameA.standardizedFileURL.path,
            sameNameB.standardizedFileURL.path,
            baseShot.standardizedFileURL.path,
            dupShot.standardizedFileURL.path,
        ])
    }

    @Test func explicitSortModesManualReorderRenameAndRestartPersistence() throws {
        _ = NSApplication.shared
        let dir = try makeTempDir("openshelf-persist")
        defer { try? FileManager.default.removeItem(at: dir) }
        let shots = try makeTenSyntheticScreenshots(in: dir)
        let storeURL = dir.appendingPathComponent("shelves.json")

        let manager = ShelfManager(storeURL: storeURL)
        defer { manager.closeAll() }
        let shelf = manager.newShelf(with: [shots[2], shots[0], shots[1]], near: NSPoint(x: 300, y: 300))
        shelf.customTitle = "Experiment Figures"
        shelf.colorTag = .blue
        shelf.isPinned = true

        // Default: captureTime ascending -> [01, 02, 03]
        #expect(shelf.items.map(\.name) == [shots[0].lastPathComponent, shots[1].lastPathComponent, shots[2].lastPathComponent])

        // Descending captureTime -> [03, 02, 01]
        shelf.toggleSortDirection()
        #expect(shelf.items.map(\.name) == [shots[2].lastPathComponent, shots[1].lastPathComponent, shots[0].lastPathComponent])

        // Name ascending -> scrambled stems are shot_h_03, shot_i_02, shot_j_01
        shelf.setSort(mode: .name, direction: .ascending)
        #expect(shelf.items.map(\.name) == [shots[2].lastPathComponent, shots[1].lastPathComponent, shots[0].lastPathComponent])

        // Back to captureTime ascending -> [01, 02, 03], then manually move 03 to front -> [03, 01, 02]
        shelf.setSort(mode: .captureTime, direction: .ascending)
        shelf.moveItemsToFront([shelf.items[2].id])
        #expect(shelf.sortMode == .manual)
        #expect(shelf.items.map(\.name) == [shots[2].lastPathComponent, shots[0].lastPathComponent, shots[1].lastPathComponent])

        // Rename shot 03 on disk and relocate -> manual order & capture timestamp preserved!
        let renamed03 = dir.appendingPathComponent("zzz_renamed_03.png")
        try FileManager.default.moveItem(at: shots[2], to: renamed03)
        shelf.relocate([shots[2].standardizedFileURL: renamed03.standardizedFileURL])
        #expect(shelf.items.map(\.name) == ["zzz_renamed_03.png", shots[0].lastPathComponent, shots[1].lastPathComponent])

        // Persist and restart into a brand new ShelfManager!
        manager.saveNow()
        manager.closeAll()

        let restarted = ShelfManager(storeURL: storeURL)
        defer { restarted.closeAll() }
        restarted.restoreSavedShelves()
        let restored = try #require(restarted.openShelves.first)
        #expect(restored.sortMode == .manual)
        #expect(restored.customTitle == "Experiment Figures")
        #expect(restored.colorTag == .blue)
        #expect(restored.isPinned == true)
        #expect(restored.items.map(\.name) == ["zzz_renamed_03.png", shots[0].lastPathComponent, shots[1].lastPathComponent])
    }

    @Test func migratesLegacyV1SnapshotJSONWithoutDataLoss() throws {
        _ = NSApplication.shared
        let dir = try makeTempDir("openshelf-v1-migration")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file1 = dir.appendingPathComponent("alpha.png")
        let file2 = dir.appendingPathComponent("beta.png")
        let base = Date(timeIntervalSince1970: 1_798_452_000)
        try SyntheticScreenshots.makeNumberedPNG(number: 1, at: file1, creationDate: base.addingTimeInterval(1))
        try SyntheticScreenshots.makeNumberedPNG(number: 2, at: file2, creationDate: base.addingTimeInterval(2))

        // Hand-crafted OpenShelf v1.11.0 schema version 1 JSON (no sortMode, no addedSequence, no customTitle/colorTag/isPinned).
        let v1JSON = """
        {
          "version": 1,
          "shelves": [
            {
              "dockedEdge": "right",
              "frame": [[100, 200], [284, 352]],
              "isExpanded": true,
              "items": [
                { "path": "\(file2.path)" },
                { "path": "\(file1.path)" }
              ],
              "viewMode": "list"
            }
          ]
        }
        """
        let storeURL = dir.appendingPathComponent("shelves.json")
        try Data(v1JSON.utf8).write(to: storeURL)

        let loaded = ShelfStore.load(from: storeURL)
        #expect(loaded.count == 1)
        let snap = try #require(loaded.first)
        #expect(snap.dockedEdge == .right)
        #expect(snap.isExpanded == true)
        #expect(snap.viewMode == .list)
        #expect(snap.sortMode == .captureTime)
        #expect(snap.sortDirection == .ascending)
        #expect(snap.colorTag == .none)
        #expect(snap.isPinned == false)

        let manager = ShelfManager(storeURL: storeURL)
        defer { manager.closeAll() }
        manager.restoreSavedShelves()
        let shelf = try #require(manager.openShelves.first)
        // Restored under chronological captureTime ascending -> alpha (t+1) before beta (t+2).
        #expect(shelf.items.map(\.name) == ["alpha.png", "beta.png"])
    }

    @Test func promiseCollectorPreservesSourceSlotOrderUnderOutOfOrderCompletion() async throws {
        let collector = PromiseCollector(quietPeriod: .milliseconds(50), stallTimeout: .seconds(2))
        collector.expect(5)
        // Deliberately deliver slots out of order: 4, 2, 0, 3, 1.
        collector.reader(forSlot: 4)(URL(fileURLWithPath: "/tmp/p4.png"), nil)
        collector.reader(forSlot: 2)(URL(fileURLWithPath: "/tmp/p2.png"), nil)
        collector.reader(forSlot: 0)(URL(fileURLWithPath: "/tmp/p0.png"), nil)
        collector.reader(forSlot: 3)(URL(fileURLWithPath: "/tmp/p3.png"), nil)
        collector.reader(forSlot: 1)(URL(fileURLWithPath: "/tmp/p1.png"), nil)

        let delivery = try await collector.result()
        #expect(delivery.missing == 0)
        #expect(delivery.urls.map(\.lastPathComponent) == ["p0.png", "p1.png", "p2.png", "p3.png", "p4.png"])
    }

    @Test func orderedExporterWritesNumberedCopiesWithoutModifyingOriginals() throws {
        let dir = try makeTempDir("openshelf-export")
        defer { try? FileManager.default.removeItem(at: dir) }
        let shots = try makeTenSyntheticScreenshots(in: dir)
        let originalHashes = try shots.map { try SyntheticScreenshots.sha256(of: $0) }

        let stagingRoot = dir.appendingPathComponent("Staging", isDirectory: true)
        let result = try OrderedExporter.exportToTemporaryStaging(shots, label: "Batch", root: stagingRoot)
        #expect(result.sourceCount == 10)
        #expect(result.exportedURLs.count == 10)
        #expect(result.exportedURLs.first?.lastPathComponent.hasPrefix("01_") == true)
        #expect(result.exportedURLs.last?.lastPathComponent.hasPrefix("10_") == true)

        // Alphabetical sorting of exported filenames strictly matches 01..10 capture order!
        let alphabeticallySorted = result.exportedURLs.map(\.lastPathComponent).sorted()
        #expect(alphabeticallySorted == result.exportedURLs.map(\.lastPathComponent))

        // Every exported copy is byte-identical to its original, and every original is untouched.
        for (idx, shot) in shots.enumerated() {
            #expect(FileManager.default.fileExists(atPath: shot.path))
            #expect(try SyntheticScreenshots.sha256(of: shot) == originalHashes[idx])
            #expect(try SyntheticScreenshots.sha256(of: result.exportedURLs[idx]) == originalHashes[idx])
        }
    }
}
