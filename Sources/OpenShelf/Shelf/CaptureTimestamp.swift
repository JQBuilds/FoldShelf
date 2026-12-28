import Foundation
import ImageIO

/// Where a file's chronological capture timestamp came from, in priority order.
enum CaptureTimestampSource: String, Codable, Equatable, Sendable {
    /// Embedded EXIF `DateTimeOriginal` or `DateTimeDigitized` (with subsecond/offset when present).
    case exifOriginal
    /// Embedded PNG `Creation Time` or TIFF `DateTime`.
    case imageMetadata
    /// Timestamp parsed from a macOS screenshot filename when the file was copied later.
    case screenshotFilename
    /// Filesystem creation timestamp (`st_birthtimespec`, sub-second precision on APFS).
    case fileCreation
    /// Filesystem modification timestamp fallback.
    case fileModification
    /// Shelf addition time fallback when file metadata is unavailable.
    case addedTime
}

/// A credible capture timestamp with its provenance for deterministic sorting and inspection.
struct CaptureTimestamp: Codable, Equatable, Sendable {
    var date: Date
    var source: CaptureTimestampSource
}

/// Read-only resolver for credible chronological capture timestamps and deterministic filename ordering.
/// Never modifies or writes to original files.
enum CaptureTimestampResolver {
    /// Finder's sentinel creation date while a file is still being copied (1984-01-24).
    static let finderBusyCreationDate = Date(timeIntervalSince1970: 443_779_200)
    /// Dates on or before 1970-01-02 are treated as uninitialized/invalid filesystem epochs.
    static let earliestPlausibleDate = Date(timeIntervalSince1970: 86_400)
    /// If a file's filesystem creation date is more than this many seconds after its
    /// macOS screenshot filename timestamp, the file was likely copied later.
    static let copiedScreenshotThreshold: TimeInterval = 60

    /// Resolves the most credible capture timestamp for `url` without modifying the file.
    /// Returns `nil` when the file does not exist or has no credible timestamp metadata.
    static func resolve(for url: URL, fileManager: FileManager = .default) -> CaptureTimestamp? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }

        // 1. Embedded image capture metadata (EXIF DateTimeOriginal/Digitized, PNG/TIFF creation time).
        if let embedded = readImageMetadataTimestamp(at: url) {
            return embedded
        }

        // 2. Filesystem creation date (APFS nanosecond birth time) & screenshot filename cross-check.
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let creationDate = validFileDate(values?.creationDate)
        let modificationDate = validFileDate(values?.contentModificationDate)
        let filenameDate = parseScreenshotFilenameDate(url.lastPathComponent)

        if let filenameDate {
            if let creationDate {
                // Keep APFS sub-second creationDate when it agrees with the screenshot name
                // (so burst screenshots within the same second retain sub-second capture order).
                // Use the filename timestamp if the file was clearly copied/recreated later.
                if creationDate.timeIntervalSince(filenameDate) > copiedScreenshotThreshold {
                    return CaptureTimestamp(date: filenameDate, source: .screenshotFilename)
                }
                return CaptureTimestamp(date: creationDate, source: .fileCreation)
            }
            return CaptureTimestamp(date: filenameDate, source: .screenshotFilename)
        }

        if let creationDate {
            return CaptureTimestamp(date: creationDate, source: .fileCreation)
        }
        if let modificationDate {
            return CaptureTimestamp(date: modificationDate, source: .fileModification)
        }
        return nil
    }

    static func validFileDate(_ date: Date?) -> Date? {
        guard let date else { return nil }
        guard date > earliestPlausibleDate, date != finderBusyCreationDate else { return nil }
        return date
    }

    /// Reads header-only image properties via ImageIO without decoding pixel data.
    static func readImageMetadataTimestamp(at url: URL) -> CaptureTimestamp? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }

        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String,
               let date = parseEXIFDate(
                   raw,
                   subsec: exif[kCGImagePropertyExifSubsecTimeOriginal] as? String,
                   offset: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String
               ) {
                return CaptureTimestamp(date: date, source: .exifOriginal)
            }
            if let raw = exif[kCGImagePropertyExifDateTimeDigitized] as? String,
               let date = parseEXIFDate(
                   raw,
                   subsec: exif[kCGImagePropertyExifSubsecTimeDigitized] as? String,
                   offset: exif[kCGImagePropertyExifOffsetTimeDigitized] as? String
               ) {
                return CaptureTimestamp(date: date, source: .exifOriginal)
            }
        }

        if let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any],
           let raw = png[kCGImagePropertyPNGCreationTime] as? String,
           let date = parseFlexibleDate(raw) {
            return CaptureTimestamp(date: date, source: .imageMetadata)
        }

        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let raw = tiff[kCGImagePropertyTIFFDateTime] as? String,
           let date = parseEXIFDate(raw) {
            return CaptureTimestamp(date: date, source: .imageMetadata)
        }

        return nil
    }

    /// Parses EXIF timestamp format `YYYY:MM:DD HH:MM:SS` with optional subsecond digits and timezone offset (`+08:00`, `-05:00`, `Z`).
    static func parseEXIFDate(
        _ raw: String,
        subsec: String? = nil,
        offset: String? = nil,
        timeZone: TimeZone = .current
    ) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 19 else { return nil }
        let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "T" })
        guard parts.count >= 2 else { return nil }
        let dateFields = parts[0].split(whereSeparator: { $0 == ":" || $0 == "-" })
        let timeFields = parts[1].split(separator: ":")
        guard dateFields.count == 3, timeFields.count == 3,
              let year = Int(dateFields[0]), year >= 1971, year <= 2200,
              let month = Int(dateFields[1]), (1...12).contains(month),
              let day = Int(dateFields[2]), (1...31).contains(day),
              let hour = Int(timeFields[0]), (0...23).contains(hour),
              let minute = Int(timeFields[1]), (0...59).contains(minute),
              let second = Int(timeFields[2].prefix(2)), (0...60).contains(second)
        else { return nil }

        let resolvedZone = offset.flatMap(parseOffsetTimeZone) ?? timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = resolvedZone
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = resolvedZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        guard let base = calendar.date(from: components) else { return nil }

        if let subsec = subsec?.trimmingCharacters(in: .whitespacesAndNewlines),
           !subsec.isEmpty,
           subsec.allSatisfy(\.isNumber) {
            let fraction = Double("0." + subsec) ?? 0
            return base.addingTimeInterval(fraction)
        }
        return base
    }

    /// Parses common macOS screenshot filenames in English and Chinese, including 24-hour and 12-hour AM/PM formats:
    /// - `Screenshot 2026-12-28 at 11.42.47.png`
    /// - `Screenshot 2026-12-28 at 1.05.03 PM.png`
    /// - `Screen Shot 2026-12-28 at 12.59.01 PM (2).png`
    /// - `截屏2026-12-28 11.42.47.png`
    /// - `截屏2026-12-28 下午1.05.03.png`
    /// - `屏幕快照 2026-12-28 11.42.47.png`
    static func parseScreenshotFilenameDate(_ fileName: String, timeZone: TimeZone = .current) -> Date? {
        let stem = (fileName as NSString).deletingPathExtension
        let lower = stem.lowercased()
        let isScreenshotName = lower.hasPrefix("screenshot")
            || lower.hasPrefix("screen shot")
            || stem.hasPrefix("截屏")
            || stem.hasPrefix("屏幕快照")
            || stem.hasPrefix("螢幕截圖")
        guard isScreenshotName else { return nil }

        // Match YYYY-MM-DD followed by optional separator / "at" / Chinese meridiem, then HH.MM.SS or HH:MM:SS, optional AM/PM.
        let pattern = #"(\d{4})[-./](\d{1,2})[-./](\d{1,2})(?:\s*(?:at|_| )?\s*)(上午|下午)?\s*(\d{1,2})[.:-](\d{2})[.:-](\d{2})(?:\s*(AM|PM|am|pm))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: stem, range: NSRange(stem.startIndex..., in: stem))
        else { return nil }

        func group(_ idx: Int) -> String? {
            let range = match.range(at: idx)
            guard range.location != NSNotFound, let swiftRange = Range(range, in: stem) else { return nil }
            return String(stem[swiftRange])
        }

        guard let yStr = group(1), let year = Int(yStr), (1971...2200).contains(year),
              let mStr = group(2), let month = Int(mStr), (1...12).contains(month),
              let dStr = group(3), let day = Int(dStr), (1...31).contains(day),
              let hStr = group(5), var hour = Int(hStr),
              let minStr = group(6), let minute = Int(minStr), (0...59).contains(minute),
              let secStr = group(7), let second = Int(secStr), (0...59).contains(second)
        else { return nil }

        let zhMeridiem = group(4)
        let enMeridiem = group(8)?.uppercased()
        if zhMeridiem == "下午" || enMeridiem == "PM" {
            if hour >= 1 && hour <= 11 { hour += 12 }
        } else if zhMeridiem == "上午" || enMeridiem == "AM" {
            if hour == 12 { hour = 0 }
        }
        guard (0...23).contains(hour) else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return calendar.date(from: components)
    }

    /// Compares two filenames deterministically by natural stem first, then extension.
    /// Ensures `Shot.png` sorts before `Shot (2).png` and `Shot 2.png` sorts before `Shot 10.png`.
    static func naturalFileNameCompare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let lhsStem = (lhs as NSString).deletingPathExtension
        let rhsStem = (rhs as NSString).deletingPathExtension
        let stemOrder = lhsStem.localizedStandardCompare(rhsStem)
        if stemOrder != .orderedSame { return stemOrder }

        let lhsExt = (lhs as NSString).pathExtension
        let rhsExt = (rhs as NSString).pathExtension
        let extOrder = lhsExt.localizedStandardCompare(rhsExt)
        if extOrder != .orderedSame { return extOrder }

        return lhs.compare(rhs, options: [.literal])
    }

    private static func parseFlexibleDate(_ raw: String) -> Date? {
        if let exif = parseEXIFDate(raw) { return exif }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: raw) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: raw)
    }

    private static func parseOffsetTimeZone(_ raw: String) -> TimeZone? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "Z" || trimmed == "z" { return TimeZone(secondsFromGMT: 0) }
        guard trimmed.count == 6 || trimmed.count == 5 else { return nil }
        let sign: Int
        if trimmed.hasPrefix("+") { sign = 1 }
        else if trimmed.hasPrefix("-") { sign = -1 }
        else { return nil }
        let rest = trimmed.dropFirst().replacingOccurrences(of: ":", with: "")
        guard rest.count == 4,
              let hours = Int(rest.prefix(2)),
              let minutes = Int(rest.suffix(2))
        else { return nil }
        return TimeZone(secondsFromGMT: sign * (hours * 3600 + minutes * 60))
    }
}
