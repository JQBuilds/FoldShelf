import Foundation

/// Names a watched folder never reacts to: hidden files (including
/// .DS_Store and the dot-prefixed files Screenshot writes before the real
/// one), unfinished downloads and other temporary files.
enum ArrivalFilter {
    /// Extensions of files still being written by a browser, Screenshot or
    /// a download tool; the finished file is renamed without them.
    static let partialExtensions: Set<String> = [
        "download", "crdownload", "part", "partial", "opdownload", "tmp", "temp", "screenshot",
    ]

    static func isIgnored(_ name: String) -> Bool {
        // "~$Report.docx" is Office's lock file; "Icon\r" holds a folder's custom icon.
        if name.hasPrefix(".") || name.hasPrefix("~$") || name == "Icon\r" { return true }
        let ext = (name as NSString).pathExtension.lowercased()
        return partialExtensions.contains(ext)
    }
}

/// Decides which files in a watched folder are new and finished, from
/// repeated listings of it. Pure state, so the rules can be tested without
/// touching the disk:
///
/// - Files present at the first listing are never reported.
/// - A file renamed inside the folder (same file number, new name) and a
///   file replaced in place under the same name (as apps do when saving)
///   aren't new.
/// - A new file is reported once its size has stayed the same for
///   `settleInterval` (an empty file waits `emptySettleInterval`, in case
///   it's about to be filled), and never while Finder marks it as still
///   being copied.
struct ArrivalTracker {
    /// One file in a listing of the folder.
    struct Entry: Equatable, Sendable {
        var name: String
        /// Identifies the file across renames (its inode); nil when unknown.
        var fileNumber: UInt64?
        var size: Int64
        var isRegularFile: Bool
        /// Finder is still copying it.
        var isBusy = false
        /// Credible filesystem creation timestamp, if known.
        var creationDate: Date? = nil
        /// Filesystem modification timestamp, if known.
        var modificationDate: Date? = nil
        /// Pre-computed off the main thread during folder scanning: true when a
        /// screenshot file already has a complete image terminator & valid headers.
        var isCompleteScreenshot = false
    }

    private struct Candidate {
        var fileNumber: UInt64?
        var size: Int64
        var isBusy: Bool
        var unchangedSince: Date
        var firstSeenAt: Date
        var creationDate: Date?
        var modificationDate: Date?
    }

    private struct ReadyItem {
        var name: String
        var creationDate: Date?
        var firstSeenAt: Date
    }

    static let settleInterval: TimeInterval = 1
    static let screenshotSettleInterval: TimeInterval = 0.10
    static let emptySettleInterval: TimeInterval = 5

    /// Files already accounted for, by name. (Updated with `updateValue`,
    /// since assigning a nil file number would remove the name.)
    private var known: [String: UInt64?] = [:]
    private var pending: [String: Candidate] = [:]

    /// - Parameter existing: The folder's contents when watching starts.
    init(existing: [Entry]) {
        for entry in existing where Self.isEligible(entry) {
            known.updateValue(entry.fileNumber, forKey: entry.name)
        }
    }

    /// Whether some new file is still being written, so the folder needs
    /// listing again shortly even if nothing else changes in it.
    var hasPending: Bool { !pending.isEmpty }

    /// Takes a fresh listing and returns the names of new files that have
    /// finished arriving since the last one, sorted.
    mutating func observe(_ entries: [Entry], now: Date, fastReady: (Entry) -> Bool = { _ in false }) -> [String] {
        let eligible = entries.filter(Self.isEligible)
        let present = Set(eligible.map(\.name))
        // Taken before forgetting names that went away, which renamed files' old names did.
        let knownNumbers = Set(known.values.compactMap { $0 })
        // Forget files that went away, so a later file with the same name counts.
        known = known.filter { present.contains($0.key) }
        pending = pending.filter { present.contains($0.key) }

        var ready: [ReadyItem] = []
        for entry in eligible {
            if let number = known[entry.name] {
                // Same file, or one saved over it in place: not new either way.
                if number != entry.fileNumber { known.updateValue(entry.fileNumber, forKey: entry.name) }
                continue
            }
            if let number = entry.fileNumber, knownNumbers.contains(number) {
                // Renamed inside the folder.
                known.updateValue(number, forKey: entry.name)
                pending[entry.name] = nil
                continue
            }
            guard let candidate = pending[entry.name],
                  candidate.size == entry.size, candidate.isBusy == entry.isBusy, candidate.fileNumber == entry.fileNumber,
                  candidate.modificationDate == entry.modificationDate
            else {
                // Just appeared, or changed since the last listing: start waiting again,
                // while preserving the earliest firstSeenAt and credible creationDate.
                let previous = pending[entry.name]
                let firstSeen = previous?.firstSeenAt ?? now
                let creation = entry.creationDate ?? previous?.creationDate
                pending[entry.name] = Candidate(
                    fileNumber: entry.fileNumber,
                    size: entry.size,
                    isBusy: entry.isBusy,
                    unchangedSince: now,
                    firstSeenAt: firstSeen,
                    creationDate: creation,
                    modificationDate: entry.modificationDate ?? previous?.modificationDate
                )
                continue
            }
            let wait = entry.size > 0 ? Self.settleInterval : Self.emptySettleInterval
            let elapsed = now.timeIntervalSince(candidate.unchangedSince)
            guard !entry.isBusy else { continue }
            let fast = entry.size > 0 && elapsed >= Self.screenshotSettleInterval && elapsed < wait && fastReady(entry)
            guard fast || elapsed >= wait else { continue }
            pending[entry.name] = nil
            known.updateValue(entry.fileNumber, forKey: entry.name)
            ready.append(ReadyItem(
                name: entry.name,
                creationDate: entry.creationDate ?? candidate.creationDate,
                firstSeenAt: candidate.firstSeenAt
            ))
        }
        return ready.sorted { lhs, rhs in
            if let a = lhs.creationDate, let b = rhs.creationDate, abs(a.timeIntervalSince(b)) > 1e-6 {
                return a < b
            }
            if (lhs.creationDate != nil) != (rhs.creationDate != nil) {
                return lhs.creationDate != nil
            }
            let nameOrder = CaptureTimestampResolver.naturalFileNameCompare(lhs.name, rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            if lhs.firstSeenAt != rhs.firstSeenAt {
                return lhs.firstSeenAt < rhs.firstSeenAt
            }
            return lhs.name < rhs.name
        }.map(\.name)
    }

    private static func isEligible(_ entry: Entry) -> Bool {
        entry.isRegularFile && !ArrivalFilter.isIgnored(entry.name)
    }
}
