import AppKit
import Observation
import QuickLookThumbnailing

/// A file reference held by a shelf, carrying stable chronological & sequence metadata.
@MainActor
@Observable
final class ShelfItem: Identifiable {
    let id: UUID
    let url: URL
    let captureTimestamp: CaptureTimestamp?
    let addedAt: Date
    var addedSequence: Int64
    var manualOrder: Int
    private(set) var thumbnail: NSImage
    @ObservationIgnored private var didRequestThumbnail = false
    @ObservationIgnored private var cachedBookmark: Data?

    init(
        url: URL,
        id: UUID = UUID(),
        captureTimestamp: CaptureTimestamp? = nil,
        resolveTimestamp: Bool = true,
        addedAt: Date = .now,
        addedSequence: Int64 = 0,
        manualOrder: Int = 0,
        bookmark: Data? = nil
    ) {
        self.id = id
        self.url = url.standardizedFileURL
        if let captureTimestamp {
            self.captureTimestamp = captureTimestamp
        } else if resolveTimestamp {
            self.captureTimestamp = CaptureTimestampResolver.resolve(for: self.url)
        } else {
            self.captureTimestamp = nil
        }
        self.addedAt = addedAt
        self.addedSequence = addedSequence
        self.manualOrder = manualOrder
        self.cachedBookmark = bookmark
        thumbnail = NSWorkspace.shared.icon(forFile: self.url.path)
    }

    var name: String { url.lastPathComponent }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    var captureDate: Date? { captureTimestamp?.date }

    var orderKey: ShelfOrderKey {
        ShelfOrderKey(
            captureDate: captureTimestamp?.date,
            addedAt: addedAt,
            addedSequence: addedSequence,
            manualOrder: manualOrder,
            name: name,
            standardizedPath: url.standardizedFileURL.path
        )
    }

    /// Compact local time string (`HH:mm:ss`) for subtle list-row inspection.
    var formattedCaptureTime: String? {
        guard let date = captureTimestamp?.date else { return nil }
        return Self.timeFormatter.string(from: date)
    }

    /// Bookmark data for finding the file again after a move, created once.
    var bookmark: Data? {
        if cachedBookmark == nil {
            cachedBookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        return cachedBookmark
    }

    /// Replaces the Finder icon with a Quick Look thumbnail, once.
    func loadThumbnail(side: CGFloat, scale: CGFloat) {
        guard !didRequestThumbnail else { return }
        didRequestThumbnail = true
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: side, height: side),
            scale: scale,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let cgImage = representation?.cgImage else { return }
            Task { @MainActor in
                self?.thumbnail = NSImage(cgImage: cgImage, size: .zero)
            }
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}
