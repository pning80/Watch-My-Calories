import XCTest
import ImageIO
import UIKit
import UniformTypeIdentifiers
@testable import WatchMyCalories

final class ExifDateParserTests: XCTestCase {

    private let utc = TimeZone(secondsFromGMT: 0)!
    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int = 0) -> Date {
        gregorianUTC.date(from: DateComponents(
            timeZone: utc,
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second
        ))!
    }

    private func makeJPEGData(exifDictionary: [String: Any]?) -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let image = renderer.image { ctx in
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil),
              let cgImage = image.cgImage else {
            return Data()
        }
        var properties: [String: Any] = [:]
        if let exifDictionary {
            properties[kCGImagePropertyExifDictionary as String] = exifDictionary
        }
        CGImageDestinationAddImage(dest, cgImage, properties as CFDictionary)
        CGImageDestinationFinalize(dest)
        return mutableData as Data
    }

    // MARK: - String Parsing

    func testValidPastDateParsesInGivenTimeZone() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0)
        let parsed = ExifDateParser.parseExifDate(
            "2026:06:14 19:15:30",
            now: now,
            calendar: gregorianUTC,
            timeZone: utc
        )
        XCTAssertEqual(parsed, makeDate(year: 2026, month: 6, day: 14, hour: 19, minute: 15, second: 30))
    }

    func testMildFutureClockSkewClampsToNow() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0, second: 0)
        // 2 minutes ahead (within 300s skew tolerance) -> clamps to `now`
        let parsed = ExifDateParser.parseExifDate(
            "2026:06:15 14:02:00",
            now: now,
            calendar: gregorianUTC,
            timeZone: utc
        )
        XCTAssertEqual(parsed, now)
    }

    func testFarFutureDateIsRejected() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0, second: 0)
        // 10 minutes ahead (> 300s tolerance) -> rejected
        let parsed = ExifDateParser.parseExifDate(
            "2026:06:15 14:10:00",
            now: now,
            calendar: gregorianUTC,
            timeZone: utc
        )
        XCTAssertNil(parsed)
    }

    func testDateOlderThanMaxAgeDaysIsRejected() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0)
        let tooOld = ExifDateParser.parseExifDate(
            "2025:06:10 12:00:00",
            now: now,
            maxAgeDays: 365,
            calendar: gregorianUTC,
            timeZone: utc
        )
        XCTAssertNil(tooOld)
    }

    func testNonGregorianCalendarDoesNotBreakParsing() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = utc
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0)

        let parsed = ExifDateParser.parseExifDate(
            "2026:06:14 08:30:00",
            now: now,
            calendar: buddhist,
            timeZone: utc
        )
        XCTAssertEqual(parsed, makeDate(year: 2026, month: 6, day: 14, hour: 8, minute: 30))
    }

    func testMalformedStringReturnsNil() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0)
        XCTAssertNil(ExifDateParser.parseExifDate("", now: now, calendar: gregorianUTC, timeZone: utc))
        XCTAssertNil(ExifDateParser.parseExifDate("not-a-date", now: now, calendar: gregorianUTC, timeZone: utc))
        XCTAssertNil(ExifDateParser.parseExifDate("2026:13:45 99:99:99", now: now, calendar: gregorianUTC, timeZone: utc))
    }

    // MARK: - Image EXIF Extraction

    func testExtractCreationDatePrefersDateTimeOriginalOverDigitized() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0)
        let data = makeJPEGData(exifDictionary: [
            kCGImagePropertyExifDateTimeOriginal as String: "2026:06:14 12:30:00",
            kCGImagePropertyExifDateTimeDigitized as String: "2026:06:13 09:00:00"
        ])

        let extracted = ExifDateParser.extractCreationDate(
            from: data,
            now: now,
            calendar: gregorianUTC,
            timeZone: utc
        )
        XCTAssertEqual(extracted, makeDate(year: 2026, month: 6, day: 14, hour: 12, minute: 30))
    }

    func testExtractCreationDateFallsBackToDateTimeDigitized() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0)
        let data = makeJPEGData(exifDictionary: [
            kCGImagePropertyExifDateTimeDigitized as String: "2026:06:13 09:00:00"
        ])

        let extracted = ExifDateParser.extractCreationDate(
            from: data,
            now: now,
            calendar: gregorianUTC,
            timeZone: utc
        )
        XCTAssertEqual(extracted, makeDate(year: 2026, month: 6, day: 13, hour: 9, minute: 0))
    }

    func testExtractCreationDateReturnsNilWhenExifMissing() {
        let now = makeDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0)
        let data = makeJPEGData(exifDictionary: nil)
        XCTAssertNil(ExifDateParser.extractCreationDate(from: data, now: now, calendar: gregorianUTC, timeZone: utc))
    }
}
