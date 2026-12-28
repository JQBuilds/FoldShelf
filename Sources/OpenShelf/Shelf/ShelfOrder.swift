import SwiftUI

/// Explicit sort modes for items on a shelf.
enum ShelfSortMode: String, Codable, CaseIterable, Equatable, Sendable {
    /// Chronological by credible capture timestamp (oldest first when ascending).
    case captureTime
    /// Order in which items were added to the shelf.
    case addedTime
    /// Natural filename order (stem before extension, numeric aware).
    case name
    /// User-defined manual order.
    case manual
}

/// Explicit sort direction.
enum ShelfSortDirection: String, Codable, CaseIterable, Equatable, Sendable {
    case ascending
    case descending

    mutating func toggle() {
        self = self == .ascending ? .descending : .ascending
    }
}

/// Optional restrained accent color tag for organizing multiple shelves.
enum ShelfColorTag: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case none
    case slate
    case blue
    case teal
    case green
    case amber
    case rose
    case violet

    var id: String { rawValue }

    /// Restrained native tint color; `nil` for `.none`.
    var tintColor: Color? {
        switch self {
        case .none: nil
        case .slate: Color(nsColor: .systemGray)
        case .blue: Color(nsColor: .systemBlue)
        case .teal: Color(nsColor: .systemTeal)
        case .green: Color(nsColor: .systemGreen)
        case .amber: Color(nsColor: .systemOrange)
        case .rose: Color(nsColor: .systemPink)
        case .violet: Color(nsColor: .systemIndigo)
        }
    }
}

/// Pure, immutable sorting key for a shelf item so ordering logic can be tested deterministically.
struct ShelfOrderKey: Equatable, Sendable {
    var captureDate: Date?
    var addedAt: Date
    var addedSequence: Int64
    var manualOrder: Int
    var name: String
    var standardizedPath: String
}

/// Single source of truth for ordering shelf items across watched folders,
/// shelf display (grid/list/collapsed stack), selection, and outbound drag payloads.
enum ShelfOrder {
    /// Timestamp epsilon (1 microsecond) to absorb JSON double round-trip noise.
    private static let timestampEpsilon: TimeInterval = 1e-6

    /// Strict weak ordering comparator for shelf items. Never depends on directory enumeration order.
    static func precedes(
        _ lhs: ShelfOrderKey,
        _ rhs: ShelfOrderKey,
        mode: ShelfSortMode,
        direction: ShelfSortDirection
    ) -> Bool {
        switch mode {
        case .captureTime:
            if let comparison = compareOptionalDates(lhs.captureDate, rhs.captureDate, direction: direction) {
                return comparison
            }
            if lhs.addedSequence != rhs.addedSequence {
                return direction == .ascending
                    ? lhs.addedSequence < rhs.addedSequence
                    : lhs.addedSequence > rhs.addedSequence
            }
            return tieBreakNameAndPath(lhs, rhs, direction: direction)

        case .addedTime:
            if lhs.addedSequence != rhs.addedSequence {
                return direction == .ascending
                    ? lhs.addedSequence < rhs.addedSequence
                    : lhs.addedSequence > rhs.addedSequence
            }
            if abs(lhs.addedAt.timeIntervalSince(rhs.addedAt)) > timestampEpsilon {
                return direction == .ascending ? lhs.addedAt < rhs.addedAt : lhs.addedAt > rhs.addedAt
            }
            return tieBreakNameAndPath(lhs, rhs, direction: direction)

        case .name:
            let nameOrder = CaptureTimestampResolver.naturalFileNameCompare(lhs.name, rhs.name)
            if nameOrder != .orderedSame {
                return direction == .ascending ? nameOrder == .orderedAscending : nameOrder == .orderedDescending
            }
            if let comparison = compareOptionalDates(lhs.captureDate, rhs.captureDate, direction: direction) {
                return comparison
            }
            if lhs.addedSequence != rhs.addedSequence {
                return direction == .ascending
                    ? lhs.addedSequence < rhs.addedSequence
                    : lhs.addedSequence > rhs.addedSequence
            }
            return direction == .ascending
                ? lhs.standardizedPath < rhs.standardizedPath
                : lhs.standardizedPath > rhs.standardizedPath

        case .manual:
            if lhs.manualOrder != rhs.manualOrder {
                return lhs.manualOrder < rhs.manualOrder
            }
            if lhs.addedSequence != rhs.addedSequence {
                return lhs.addedSequence < rhs.addedSequence
            }
            return tieBreakNameAndPath(lhs, rhs, direction: .ascending)
        }
    }

    /// Deterministically orders a simultaneously arriving batch before assigning `addedSequence`.
    /// When files have no timestamps (e.g., virtual/nonexistent URLs), preserves incoming order.
    static func sortIncomingBatch(
        _ entries: [(url: URL, capture: CaptureTimestamp?)]
    ) -> [(url: URL, capture: CaptureTimestamp?)] {
        guard entries.count > 1, entries.contains(where: { $0.capture != nil }) else {
            return entries
        }
        return entries.enumerated().sorted { lhs, rhs in
            if let dateDecision = compareOptionalDates(lhs.element.capture?.date, rhs.element.capture?.date, direction: .ascending) {
                return dateDecision
            }
            let nameOrder = CaptureTimestampResolver.naturalFileNameCompare(
                lhs.element.url.lastPathComponent,
                rhs.element.url.lastPathComponent
            )
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            let lp = lhs.element.url.standardizedFileURL.path
            let rp = rhs.element.url.standardizedFileURL.path
            if lp != rp { return lp < rp }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func compareOptionalDates(
        _ lhs: Date?,
        _ rhs: Date?,
        direction: ShelfSortDirection
    ) -> Bool? {
        switch (lhs, rhs) {
        case let (a?, b?):
            let diff = a.timeIntervalSince(b)
            if abs(diff) > timestampEpsilon {
                return direction == .ascending ? diff < 0 : diff > 0
            }
            return nil
        case (.some, .none):
            // Timestamped items always sort before items lacking timestamps.
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            return nil
        }
    }

    private static func tieBreakNameAndPath(
        _ lhs: ShelfOrderKey,
        _ rhs: ShelfOrderKey,
        direction: ShelfSortDirection
    ) -> Bool {
        let nameOrder = CaptureTimestampResolver.naturalFileNameCompare(lhs.name, rhs.name)
        if nameOrder != .orderedSame {
            return direction == .ascending ? nameOrder == .orderedAscending : nameOrder == .orderedDescending
        }
        if lhs.standardizedPath != rhs.standardizedPath {
            return direction == .ascending
                ? lhs.standardizedPath < rhs.standardizedPath
                : lhs.standardizedPath > rhs.standardizedPath
        }
        return false
    }
}
