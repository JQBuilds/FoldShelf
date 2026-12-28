import AppKit
import ImageIO

/// Called only for newly completed files in the explicitly watched screenshot directory.
@MainActor
final class ScreenshotClipboard {
    private var last: (date: Date, name: String)?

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

    /// Clipboard has one image, not a file URL or an array of all shelf items.
    /// A late-arriving older screenshot never replaces a newer one.
    @discardableResult
    func copyLatest(from urls: [URL], to pasteboard: NSPasteboard = .general) -> URL? {
        let candidates = urls.compactMap { url -> (url: URL, date: Date)? in
            guard CaptureTimestampResolver.parseScreenshotFilenameDate(url.lastPathComponent) != nil,
                  let date = CaptureTimestampResolver.resolve(for: url)?.date else { return nil }
            return (url, date)
        }.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return CaptureTimestampResolver.naturalFileNameCompare($0.url.lastPathComponent, $1.url.lastPathComponent) == .orderedDescending
        }
        for candidate in candidates {
            let name = candidate.url.lastPathComponent
            if let last, candidate.date < last.date ||
                (candidate.date == last.date && CaptureTimestampResolver.naturalFileNameCompare(name, last.name) != .orderedDescending) {
                continue
            }
            let ext = candidate.url.pathExtension.lowercased()
            if ["png", "jpg", "jpeg"].contains(ext), !Self.isCompleteScreenshot(at: candidate.url) { continue }
            guard let data = try? Data(contentsOf: candidate.url),
                  let bitmap = NSBitmapImageRep(data: data), bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 else { continue }
            let item = NSPasteboardItem()
            if candidate.url.pathExtension.lowercased() == "png" {
                item.setData(data, forType: .png)
            }
            if let tiff = bitmap.tiffRepresentation { item.setData(tiff, forType: .tiff) }
            guard !item.types.isEmpty else { continue }
            pasteboard.clearContents()
            guard pasteboard.writeObjects([item]) else { return nil }
            last = (candidate.date, name)
            return candidate.url
        }
        return nil
    }
}
