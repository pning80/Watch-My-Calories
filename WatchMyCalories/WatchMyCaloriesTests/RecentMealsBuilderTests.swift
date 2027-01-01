import XCTest
import SwiftData
import UIKit
@testable import WatchMyCalories

final class RecentMealsBuilderTests: XCTestCase {

    private var createdImageIDs: [UUID] = []

    override func tearDownWithError() throws {
        for id in createdImageIDs {
            ImageStorage.shared.delete(id: id)
        }
        createdImageIDs.removeAll()
    }

    private func makeInMemoryContext() throws -> ModelContext {
        let schema = Schema([UserProfile.self, FoodEntry.self, MenuScan.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func makeSampleJPEGData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let img = renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return img.jpegData(compressionQuality: 0.8)!
    }

    // MARK: - Grouping & Order Independence

    func testNilImageIDEntriesStayStandalone() {
        let now = Date()
        let e1 = FoodEntry(name: "Apple", calories: 95, quantity: "1 medium", timestamp: now, imageID: nil, mealType: .snack)
        let e2 = FoodEntry(name: "Banana", calories: 105, quantity: "1 medium", timestamp: now.addingTimeInterval(5), imageID: nil, mealType: .snack)

        let templates = RecentMealsBuilder.build(from: [e1, e2], now: now)
        XCTAssertEqual(templates.count, 2)
        XCTAssertEqual(Set(templates.map(\.title)), ["Apple", "Banana"])
        XCTAssertTrue(templates.allSatisfy { $0.items.count == 1 })
    }

    func testSharedImageIDGroupsByDayAndMealTypeIndependentlyOfInputOrder() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 13, minute: 0))!
        let imageID = UUID()

        let rice = FoodEntry(name: "Brown Rice", calories: 220, quantity: "1 cup", timestamp: now, imageID: imageID, mealName: "Bento Box", mealType: .lunch)
        let chicken = FoodEntry(name: "Teriyaki Chicken", calories: 350, quantity: "5 oz", timestamp: now.addingTimeInterval(1), imageID: imageID, mealName: "Bento Box", mealType: .lunch)
        let edamame = FoodEntry(name: "Edamame", calories: 120, quantity: "1 cup", timestamp: now.addingTimeInterval(2), imageID: imageID, mealName: "Bento Box", mealType: .lunch)

        let ascending = RecentMealsBuilder.build(from: [rice, chicken, edamame], now: now, calendar: calendar)
        let descending = RecentMealsBuilder.build(from: [edamame, chicken, rice], now: now, calendar: calendar)

        XCTAssertEqual(ascending.count, 1)
        XCTAssertEqual(descending.count, 1)
        XCTAssertEqual(ascending[0].title, "Bento Box")
        XCTAssertEqual(ascending[0].totalCalories, 690)
        XCTAssertEqual(ascending[0].items.map(\.name), ["Brown Rice", "Teriyaki Chicken", "Edamame"])
        XCTAssertEqual(descending[0].items.map(\.name), ascending[0].items.map(\.name))
    }

    func testSkipsMalformedEmptyOrZeroCalorieEntries() {
        let now = Date()
        let emptyName = FoodEntry(name: "   ", calories: 200, quantity: "1 serving", timestamp: now, mealType: .snack)
        let zeroCal = FoodEntry(name: "Water", calories: 0, quantity: "1 cup", timestamp: now, mealType: .snack)
        let valid = FoodEntry(name: "Yogurt", calories: 150, quantity: "1 cup", timestamp: now, mealType: .breakfast)

        let templates = RecentMealsBuilder.build(from: [emptyName, zeroCal, valid], now: now)
        XCTAssertEqual(templates.map(\.title), ["Yogurt"])
    }

    // MARK: - Deduplication & Ranking

    func testDeduplicatesByNormalizedTitleAndRoundedCalories() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12))!
        let older = calendar.date(byAdding: .day, value: -2, to: now)!

        let first = FoodEntry(name: "Oatmeal ", calories: 300.2, quantity: "1 bowl", timestamp: older, mealType: .breakfast)
        let second = FoodEntry(name: " oatmeal", calories: 299.8, quantity: "1 bowl", timestamp: now, mealType: .breakfast)
        let larger = FoodEntry(name: "Oatmeal", calories: 520, quantity: "2 bowls", timestamp: older, mealType: .breakfast)

        let templates = RecentMealsBuilder.build(from: [first, second, larger], now: now, calendar: calendar)
        XCTAssertEqual(templates.count, 2)
        XCTAssertEqual(templates[0].frequencyCount, 2)
        XCTAssertEqual(templates[0].lastLoggedDate, now)
        XCTAssertEqual(templates[1].totalCalories, 520)
    }

    func testRanksByFrequencyAndRecencyWithDeterministicTieBreaking() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now)!
        let fortyDaysAgo = calendar.date(byAdding: .day, value: -40, to: now)!

        // Recent + frequent (count 2, <=7d -> 2*2 + 3 = 7)
        let fav1 = FoodEntry(name: "Greek Yogurt", calories: 180, quantity: "1 cup", timestamp: twoDaysAgo, mealType: .breakfast)
        let fav2 = FoodEntry(name: "Greek Yogurt", calories: 180, quantity: "1 cup", timestamp: now, mealType: .breakfast)

        // Two tied recent singletons (count 1, <=7d -> 1*2 + 3 = 5, same date -> alphabetical tiebreak)
        let tieB = FoodEntry(name: "Blueberry Muffin", calories: 350, quantity: "1 muffin", timestamp: twoDaysAgo, mealType: .breakfast)
        let tieA = FoodEntry(name: "Avocado Toast", calories: 320, quantity: "1 slice", timestamp: twoDaysAgo, mealType: .breakfast)

        // Old singleton (count 1, >30d -> 1*2 + 0 = 2)
        let old = FoodEntry(name: "Old Ramen", calories: 500, quantity: "1 bowl", timestamp: fortyDaysAgo, mealType: .dinner)

        let templates = RecentMealsBuilder.build(from: [old, tieB, fav1, tieA, fav2], now: now, calendar: calendar)
        XCTAssertEqual(templates.map(\.title), ["Greek Yogurt", "Avocado Toast", "Blueberry Muffin", "Old Ramen"])
    }

    // MARK: - Sub-item Re-log Metadata & Safe Duplication

    func testTemplateFromSubItemWithPreserveGroupMetadataFalseClearsMealNameAndImageID() {
        let imageID = UUID()
        let subItem = FoodEntry(
            name: "Brown Rice",
            calories: 220,
            quantity: "1 cup",
            timestamp: Date(),
            imageID: imageID,
            mealName: "Mock Bento Box",
            mealType: .lunch
        )

        let preserved = RecentMealsBuilder.template(from: [subItem], preserveGroupMetadata: true)
        XCTAssertEqual(preserved?.title, "Mock Bento Box")
        XCTAssertEqual(preserved?.mealName, "Mock Bento Box")
        XCTAssertEqual(preserved?.sourceImageID, imageID)

        let detached = RecentMealsBuilder.template(from: [subItem], preserveGroupMetadata: false)
        XCTAssertEqual(detached?.title, "Brown Rice")
        XCTAssertNil(detached?.mealName)
        XCTAssertNil(detached?.sourceImageID)
    }

    @MainActor
    func testDuplicateCreatesFreshIsolatedImageCopyAndDeterministicOffsets() throws {
        let context = try makeInMemoryContext()
        let sourceID = UUID()
        createdImageIDs.append(sourceID)
        XCTAssertTrue(ImageStorage.shared.save(makeSampleJPEGData(), id: sourceID))

        let baseDate = Date()
        let rice = FoodEntry(name: "Brown Rice", calories: 220, quantity: "1 cup", timestamp: baseDate, imageID: sourceID, mealName: "Bento", mealType: .lunch)
        let chicken = FoodEntry(name: "Chicken", calories: 350, quantity: "5 oz", timestamp: baseDate.addingTimeInterval(1), imageID: sourceID, mealName: "Bento", mealType: .lunch)

        let template = try XCTUnwrap(RecentMealsBuilder.template(from: [rice, chicken], preserveGroupMetadata: true))
        let targetDate = baseDate.addingTimeInterval(3600)
        let cloned = RecentMealsBuilder.duplicate(template: template, into: context, mealType: .dinner, date: targetDate)

        XCTAssertEqual(cloned.count, 2)
        let clonedImageID = try XCTUnwrap(cloned[0].imageID)
        createdImageIDs.append(clonedImageID)

        XCTAssertNotEqual(clonedImageID, sourceID, "Cloned meal must receive a fresh isolated imageID")
        XCTAssertEqual(cloned[0].imageID, cloned[1].imageID, "Multi-item clone must share its new imageID")
        XCTAssertNotNil(ImageStorage.shared.load(id: clonedImageID), "Cloned JPEG must exist on disk")
        XCTAssertEqual(cloned[0].mealType, .dinner)
        XCTAssertEqual(cloned[1].mealType, .dinner)
        XCTAssertLessThan(cloned[0].timestamp, cloned[1].timestamp, "Sub-items should preserve ascending timestamp order")

        // Deleting cloned image must leave source image intact
        XCTAssertTrue(ImageStorage.shared.delete(id: clonedImageID))
        XCTAssertNotNil(ImageStorage.shared.load(id: sourceID))
    }
}
