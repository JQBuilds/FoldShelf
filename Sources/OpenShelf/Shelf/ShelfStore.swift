import Foundation

/// A shelf as saved between launches (Schema v2, backward-compatible with v1 snapshots).
struct ShelfSnapshot: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable {
        var id: UUID? = nil
        var path: String
        /// Finds the file again if it was moved or renamed while OpenShelf was closed.
        var bookmark: Data? = nil
        var captureDate: Date? = nil
        var captureDateSource: CaptureTimestampSource? = nil
        var addedAt: Date? = nil
        var addedSequence: Int64? = nil
        var manualOrder: Int? = nil

        init(
            id: UUID? = nil,
            path: String,
            bookmark: Data? = nil,
            captureDate: Date? = nil,
            captureDateSource: CaptureTimestampSource? = nil,
            addedAt: Date? = nil,
            addedSequence: Int64? = nil,
            manualOrder: Int? = nil
        ) {
            self.id = id
            self.path = path
            self.bookmark = bookmark
            self.captureDate = captureDate
            self.captureDateSource = captureDateSource
            self.addedAt = addedAt
            self.addedSequence = addedSequence
            self.manualOrder = manualOrder
        }

        private enum CodingKeys: String, CodingKey {
            case id, path, bookmark, captureDate, captureDateSource, addedAt, addedSequence, manualOrder
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decodeIfPresent(UUID.self, forKey: .id)
            path = try container.decode(String.self, forKey: .path)
            bookmark = try container.decodeIfPresent(Data.self, forKey: .bookmark)
            captureDate = try container.decodeIfPresent(Date.self, forKey: .captureDate)
            captureDateSource = try container.decodeIfPresent(CaptureTimestampSource.self, forKey: .captureDateSource)
            addedAt = try container.decodeIfPresent(Date.self, forKey: .addedAt)
            addedSequence = try container.decodeIfPresent(Int64.self, forKey: .addedSequence)
            manualOrder = try container.decodeIfPresent(Int.self, forKey: .manualOrder)
        }
    }

    var id: UUID? = nil
    var items: [Item]
    /// The shelf's on-screen frame (where it shows when not hidden at the edge).
    var frame: CGRect
    var dockedEdge: ShelfEdge?
    var isExpanded: Bool
    var viewMode: ShelfViewMode
    var sortMode: ShelfSortMode = .captureTime
    var sortDirection: ShelfSortDirection = .ascending
    var customTitle: String? = nil
    var colorTag: ShelfColorTag = .none
    var isPinned: Bool = false
    var watchedFolderID: UUID? = nil
    var watchedFolderName: String? = nil
    /// Nil in older snapshots; true for a screenshot shelf at its default anchor.
    var screenshotTopRight: Bool? = nil

    init(
        id: UUID? = nil,
        items: [Item],
        frame: CGRect,
        dockedEdge: ShelfEdge?,
        isExpanded: Bool,
        viewMode: ShelfViewMode,
        sortMode: ShelfSortMode = .captureTime,
        sortDirection: ShelfSortDirection = .ascending,
        customTitle: String? = nil,
        colorTag: ShelfColorTag = .none,
        isPinned: Bool = false,
        watchedFolderID: UUID? = nil,
        watchedFolderName: String? = nil,
        screenshotTopRight: Bool? = nil
    ) {
        self.id = id
        self.items = items
        self.frame = frame
        self.dockedEdge = dockedEdge
        self.isExpanded = isExpanded
        self.viewMode = viewMode
        self.sortMode = sortMode
        self.sortDirection = sortDirection
        self.customTitle = customTitle
        self.colorTag = colorTag
        self.isPinned = isPinned
        self.watchedFolderID = watchedFolderID
        self.watchedFolderName = watchedFolderName
        self.screenshotTopRight = screenshotTopRight
    }

    private enum CodingKeys: String, CodingKey {
        case id, items, frame, dockedEdge, isExpanded, viewMode
        case sortMode, sortDirection, customTitle, colorTag, isPinned
        case watchedFolderID, watchedFolderName, screenshotTopRight
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id)
        items = try container.decode([Item].self, forKey: .items)
        frame = try container.decode(CGRect.self, forKey: .frame)
        dockedEdge = try container.decodeIfPresent(ShelfEdge.self, forKey: .dockedEdge)
        isExpanded = try container.decode(Bool.self, forKey: .isExpanded)
        viewMode = try container.decode(ShelfViewMode.self, forKey: .viewMode)
        sortMode = try container.decodeIfPresent(ShelfSortMode.self, forKey: .sortMode) ?? .captureTime
        sortDirection = try container.decodeIfPresent(ShelfSortDirection.self, forKey: .sortDirection) ?? .ascending
        customTitle = try container.decodeIfPresent(String.self, forKey: .customTitle)
        colorTag = try container.decodeIfPresent(ShelfColorTag.self, forKey: .colorTag) ?? .none
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        watchedFolderID = try container.decodeIfPresent(UUID.self, forKey: .watchedFolderID)
        watchedFolderName = try container.decodeIfPresent(String.self, forKey: .watchedFolderName)
        screenshotTopRight = try container.decodeIfPresent(Bool.self, forKey: .screenshotTopRight)
    }

    /// Short human-readable label for menus (e.g., recently closed shelves).
    var displayTitle: String {
        if let custom = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return "\(custom) (\(items.count))"
        }
        if let watched = watchedFolderName?.trimmingCharacters(in: .whitespacesAndNewlines), !watched.isEmpty {
            return "\(watched) (\(items.count))"
        }
        guard let first = items.first else { return "Empty shelf" }
        let name = URL(fileURLWithPath: first.path).lastPathComponent
        return items.count == 1 ? name : "\(name) + \(items.count - 1)"
    }
}

/// A recently closed shelf kept for quick reopening.
struct RecentlyClosedShelf: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var closedAt: Date
    var snapshot: ShelfSnapshot
}

/// Reads and writes open shelves and recently closed shelves to Application Support.
enum ShelfStore {
    static let currentSchemaVersion = 2

    private struct File: Codable {
        var version = ShelfStore.currentSchemaVersion
        var shelves: [ShelfSnapshot]
    }

    private struct RecentlyClosedFile: Codable {
        var version = 1
        var closed: [RecentlyClosedShelf]
    }

    static var defaultURL: URL {
        AppEnvironment.supportDirectory.appendingPathComponent("shelves.json")
    }

    static var defaultRecentlyClosedURL: URL {
        AppEnvironment.supportDirectory.appendingPathComponent("recently-closed-shelves.json")
    }

    static func save(_ shelves: [ShelfSnapshot], to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(File(version: currentSchemaVersion, shelves: shelves)).write(to: url, options: .atomic)
    }

    /// Saved shelves (migrating v1 snapshots seamlessly), or none when missing/unreadable.
    static func load(from url: URL = defaultURL) -> [ShelfSnapshot] {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data),
              (1...currentSchemaVersion).contains(file.version)
        else { return [] }
        return file.shelves
    }

    static func saveRecentlyClosed(_ entries: [RecentlyClosedShelf], to url: URL = defaultRecentlyClosedURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(RecentlyClosedFile(closed: entries)).write(to: url, options: .atomic)
    }

    static func loadRecentlyClosed(from url: URL = defaultRecentlyClosedURL) -> [RecentlyClosedShelf] {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(RecentlyClosedFile.self, from: data)
        else { return [] }
        return file.closed
    }

    /// The file's current location: the bookmark first, so moved files are
    /// found, then the saved path. Nil when the file is gone.
    static func resolve(_ item: ShelfSnapshot.Item, fileManager: FileManager = .default) -> URL? {
        if let bookmark = item.bookmark {
            var isStale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale),
               fileManager.fileExists(atPath: url.path) {
                return url
            }
        }
        return fileManager.fileExists(atPath: item.path) ? URL(fileURLWithPath: item.path) : nil
    }
}
