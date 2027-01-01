import Foundation
import ImageIO

/// Parses EXIF photo creation timestamps safely across all iOS calendars and regional formats (QA1480),
/// rejecting stale (> 365 days) or far-future dates and clamping mild clock skew to `now`.
enum ExifDateParser {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let futureSkewToleranceSeconds: TimeInterval = 300

    static func extractCreationDate(
        from imageData: Data,
        now: Date = Date(),
        maxAgeDays: Int = 365,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> Date? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
        else {
            return nil
        }

        let dateStr = (exif[kCGImagePropertyExifDateTimeOriginal as String] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized as String] as? String)
        guard let dateStr else { return nil }

        return parseExifDate(
            dateStr,
            now: now,
            maxAgeDays: maxAgeDays,
            calendar: calendar,
            timeZone: timeZone
        )
    }

    static func parseExifDate(
        _ exifString: String,
        now: Date = Date(),
        maxAgeDays: Int = 365,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> Date? {
        let trimmed = exifString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formatter = DateFormatter()
        formatter.locale = posixLocale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.isLenient = false
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"

        guard let parsed = formatter.date(from: trimmed) else { return nil }

        // Reject far-future timestamps; clamp mild clock skew (0–5 min ahead) to `now`
        // so the resulting date is always valid for `...Date()` pickers.
        if parsed > now.addingTimeInterval(futureSkewToleranceSeconds) {
            return nil
        }
        let clamped = min(parsed, now)

        // Reject very old camera-roll throwback photos so they default safely to Today.
        if let oldestAllowed = calendar.date(byAdding: .day, value: -maxAgeDays, to: now),
           clamped < oldestAllowed {
            return nil
        }

        return clamped
    }
}
