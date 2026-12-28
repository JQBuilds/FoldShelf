import Foundation

/// Safe, non-destructive ordered export: writes zero-padded numbered copies (`01_...`, `02_...`)
/// into a temporary staging folder or user-chosen folder, preserving exact shelf order
/// without ever renaming, modifying, or deleting original files.
///
/// Useful when an external target (e.g., a web uploader or chat app) sorts uploaded files
/// alphabetically or reorders concurrent uploads by completion time.
struct OrderedExportResult: Equatable, Sendable {
    var directory: URL
    var exportedURLs: [URL]
    var sourceCount: Int
}

enum OrderedExportError: LocalizedError, Equatable {
    case noFiles
    case missingSource(String)

    var errorDescription: String? {
        switch self {
        case .noFiles: "No files to export."
        case .missingSource(let name): "The original file “\(name)” is no longer available."
        }
    }
}

enum OrderedExporter {
    /// Default root under the system temporary directory for staged ordered copies.
    static var defaultStagingRoot: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenShelf-OrderedExport", isDirectory: true)
    }

    /// Formats a 1-based zero-padded prefix such as `"01_"`, `"10_"`, or `"001_"`.
    static func prefix(index: Int, total: Int) -> String {
        let width = max(2, String(max(total, 1)).count)
        return String(format: "%0*d_", width, index)
    }

    /// Exports numbered copies of `urls` in exact input order into `destination`.
    /// Original files are never modified, renamed, or moved.
    static func exportCopies(
        _ urls: [URL],
        into destination: URL,
        fileManager: FileManager = .default
    ) throws -> OrderedExportResult {
        guard !urls.isEmpty else { throw OrderedExportError.noFiles }
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        var exported: [URL] = []
        exported.reserveCapacity(urls.count)

        for (offset, source) in urls.enumerated() {
            guard fileManager.fileExists(atPath: source.path) else {
                throw OrderedExportError.missingSource(source.lastPathComponent)
            }
            let tag = prefix(index: offset + 1, total: urls.count)
            let ext = source.pathExtension.isEmpty ? nil : source.pathExtension
            let rawStem = OutputNaming.visibleName(source.deletingPathExtension().lastPathComponent)
            let extensionBytes = ext.map { $0.utf8.count + 1 } ?? 0
            let maxStemBytes = max(16, OutputNaming.maxNameBytes - tag.utf8.count - extensionBytes - 8)
            let safeStem = OutputNaming.truncated(rawStem, toBytes: maxStemBytes)
            let target = OutputNaming.uniqueURL(
                in: destination,
                baseName: tag + safeStem,
                pathExtension: ext,
                keepsLeadingDots: true,
                fileManager: fileManager
            )
            try fileManager.copyItem(at: source, to: target)
            exported.append(target)
        }

        return OrderedExportResult(directory: destination, exportedURLs: exported, sourceCount: urls.count)
    }

    /// Creates a fresh temporary staging folder and writes numbered copies in exact order.
    static func exportToTemporaryStaging(
        _ urls: [URL],
        label: String? = nil,
        root: URL = defaultStagingRoot,
        fileManager: FileManager = .default
    ) throws -> OrderedExportResult {
        guard !urls.isEmpty else { throw OrderedExportError.noFiles }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let shortID = UUID().uuidString.prefix(6)
        let cleanLabel = label?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let folderName: String
        if let cleanLabel, !cleanLabel.isEmpty {
            folderName = "\(OutputNaming.truncated(cleanLabel, toBytes: 40))-\(stamp)-\(shortID)"
        } else {
            folderName = "Ordered-\(stamp)-\(shortID)"
        }
        let destination = root.appendingPathComponent(folderName, isDirectory: true)
        return try exportCopies(urls, into: destination, fileManager: fileManager)
    }
}
