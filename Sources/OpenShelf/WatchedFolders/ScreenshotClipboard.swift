import AppKit
import ImageIO

/// Called only for newly completed files in the explicitly watched screenshot directory.
@MainActor
final class ScreenshotClipboard {
    private struct Candidate: Sendable {
        var url: URL
        var date: Date
        var name: String
    }

    private struct PreparedPayload: Sendable {
        var candidate: Candidate
        var pngData: Data?
        var tiffData: Data?
    }

    private var last: (date: Date, name: String)?
    private var pendingTask: Task<Void, Never>?

    /// The complete PNG/JPEG terminator plus a recognizable screenshot filename
    /// enables the fast path without admitting partial writes or ordinary files.
    nonisolated static func isCompleteScreenshot(at url: URL) -> Bool {
        guard CaptureTimestampResolver.parseScreenshotFilenameDate(url.lastPathComponent) != nil,
              let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        let endMarker: Data
        switch url.pathExtension.lowercased() {
        case "png": endMarker = Data([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
        case "jpg", "jpeg": endMarker = Data([255, 217])
        default: return false
        }
        guard let size = try? file.seekToEnd(), size >= UInt64(endMarker.count),
              (try? file.seek(toOffset: size - UInt64(endMarker.count))) != nil,
              let tail = try? file.read(upToCount: endMarker.count), tail == endMarker else { return false }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        return CGImageSourceGetCount(source) > 0 && CGImageSourceGetStatus(source) == .statusComplete
    }

    /// Synchronous path (used by tests): copies the newest valid screenshot to `pasteboard`.
    /// Clipboard has one image, not a file URL or an array of all shelf items.
    /// A late-arriving older screenshot never replaces a newer one.
    @discardableResult
    func copyLatest(from urls: [URL], to pasteboard: NSPasteboard = .general) -> URL? {
        guard let prepared = Self.prepareNewest(from: urls, newerThan: last) else { return nil }
        return commit(prepared, to: pasteboard)
    }

    /// Background-encoded path for live runtime: performs file reads and TIFF encoding
    /// off the main thread, then verifies recency on `@MainActor` before writing to `pasteboard`.
    func copyLatestInBackground(from urls: [URL], to pasteboard: NSPasteboard = .general) {
        guard !urls.isEmpty else { return }
        let baseline = last
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.prepareNewest(from: urls, newerThan: baseline)
            }.value
            guard !Task.isCancelled, let self, let prepared else { return }
            _ = self.commit(prepared, to: pasteboard)
        }
    }

    private func commit(_ prepared: PreparedPayload, to pasteboard: NSPasteboard) -> URL? {
        guard Self.isNewer(prepared.candidate, than: last) else { return nil }
        let item = NSPasteboardItem()
        if let png = prepared.pngData { item.setData(png, forType: .png) }
        if let tiff = prepared.tiffData { item.setData(tiff, forType: .tiff) }
        guard !item.types.isEmpty else { return nil }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { return nil }
        last = (prepared.candidate.date, prepared.candidate.name)
        return prepared.candidate.url
    }

    private nonisolated static func isNewer(_ candidate: Candidate, than previous: (date: Date, name: String)?) -> Bool {
        guard let previous else { return true }
        if candidate.date != previous.date { return candidate.date > previous.date }
        return CaptureTimestampResolver.naturalFileNameCompare(candidate.name, previous.name) == .orderedDescending
    }

    private nonisolated static func prepareNewest(from urls: [URL], newerThan previous: (date: Date, name: String)?) -> PreparedPayload? {
        let candidates = urls.compactMap { url -> Candidate? in
            let name = url.lastPathComponent
            guard CaptureTimestampResolver.parseScreenshotFilenameDate(name) != nil,
                  let date = CaptureTimestampResolver.resolve(for: url)?.date else { return nil }
            return Candidate(url: url, date: date, name: name)
        }.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return CaptureTimestampResolver.naturalFileNameCompare($0.name, $1.name) == .orderedDescending
        }

        for candidate in candidates {
            guard isNewer(candidate, than: previous) else { continue }
            let ext = candidate.url.pathExtension.lowercased()
            if ["png", "jpg", "jpeg"].contains(ext), !isCompleteScreenshot(at: candidate.url) { continue }
            guard let data = try? Data(contentsOf: candidate.url),
                  let bitmap = NSBitmapImageRep(data: data),
                  bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 else { continue }
            let pngData = (ext == "png") ? data : nil
            let tiffData = bitmap.tiffRepresentation
            guard pngData != nil || tiffData != nil else { continue }
            return PreparedPayload(candidate: candidate, pngData: pngData, tiffData: tiffData)
        }
        return nil
    }
}
