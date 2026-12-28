import Foundation

/// User-selected interface language (System / Simplified Chinese / English).
enum AppLanguage: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case system
    case zhHans = "zh-Hans"
    case en

    var id: String { rawValue }

    /// Resolves `.system` against preferred language identifiers (e.g. `Locale.preferredLanguages`).
    func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLanguage {
        switch self {
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        case .system:
            if let first = preferredLanguages.first?.lowercased(), first.hasPrefix("zh") {
                return .zhHans
            }
            return .en
        }
    }
}

enum ResolvedLanguage: Equatable, Sendable {
    case zhHans
    case en
}

/// A saved favorite destination folder for quick Copy-to / Move-to from a shelf.
struct FavoriteDestination: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var path: String
    var bookmark: Data?

    init(url: URL, name: String? = nil) {
        let standardized = url.standardizedFileURL
        self.path = standardized.path
        self.name = name ?? standardized.lastPathComponent
        self.bookmark = try? standardized.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    func resolve(fileManager: FileManager = .default) -> URL? {
        func isFolder(_ url: URL) -> Bool {
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }
        if let bookmark {
            var isStale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale),
               isFolder(url) {
                return url
            }
        }
        let fallback = URL(fileURLWithPath: path)
        return isFolder(fallback) ? fallback : nil
    }
}
