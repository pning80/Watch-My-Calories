import XCTest
import SwiftData
import UIKit
@testable import WatchMyCalories

final class ImageStorageTests: XCTestCase {

    private let storage = ImageStorage.shared
    private var testIDs: [UUID] = []

    override func tearDownWithError() throws {
        // Clean up any files created during tests
        for id in testIDs {
            storage.delete(id: id)
        }
        testIDs.removeAll()
    }

    private func makeTestID() -> UUID {
        let id = UUID()
        testIDs.append(id)
        return id
    }

    private func makeTestImageData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10))
        let image = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        return image.jpegData(compressionQuality: 0.8)!
    }

    // MARK: - Save

    func testSaveReturnsTrueOnSuccess() {
        let id = makeTestID()
        let data = makeTestImageData()
        XCTAssertTrue(storage.save(data, id: id))
    }

    // MARK: - Load

    func testSaveAndLoadRoundTrip() {
        let id = makeTestID()
        let data = makeTestImageData()
        let saved = storage.save(data, id: id)
        XCTAssertTrue(saved)

        let loaded = storage.load(id: id)
        XCTAssertNotNil(loaded)
        XCTAssertGreaterThan(loaded!.size.width, 0)
    }

    func testLoadNonExistentReturnsNil() {
        let id = UUID() // not saved, not tracked for cleanup
        XCTAssertNil(storage.load(id: id))
    }

    // MARK: - Delete

    func testDeleteRemovesFile() {
        let id = makeTestID()
        let data = makeTestImageData()
        let _ = storage.save(data, id: id)

        let deleted = storage.delete(id: id)
        XCTAssertTrue(deleted)
        XCTAssertNil(storage.load(id: id))
    }

    func testDeleteNonExistentReturnsFalse() {
        let id = UUID() // never saved
        XCTAssertFalse(storage.delete(id: id))
    }

    func testDeleteReturnsTrueOnSuccess() {
        let id = makeTestID()
        let _ = storage.save(makeTestImageData(), id: id)
        XCTAssertTrue(storage.delete(id: id))
    }

    // MARK: - Copy & Reference-Safe Cleanup

    func testCopyCreatesIndependentFile() {
        let srcID = makeTestID()
        let dstID = makeTestID()
        XCTAssertTrue(storage.save(makeTestImageData(), id: srcID))

        XCTAssertTrue(storage.copy(from: srcID, to: dstID))
        XCTAssertNotNil(storage.load(id: dstID))

        // Deleting destination leaves source intact
        XCTAssertTrue(storage.delete(id: dstID))
        XCTAssertNil(storage.load(id: dstID))
        XCTAssertNotNil(storage.load(id: srcID))
    }

    func testCopyFromNonExistentReturnsFalse() {
        let missingID = UUID()
        let dstID = makeTestID()
        XCTAssertFalse(storage.copy(from: missingID, to: dstID))
        XCTAssertNil(storage.load(id: dstID))
    }

    @MainActor
    func testDeleteIfUnreferencedPreservesImageWhileAnotherEntryReferencesIt() throws {
        let schema = Schema([UserProfile.self, FoodEntry.self, MenuScan.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let imageID = makeTestID()
        XCTAssertTrue(storage.save(makeTestImageData(), id: imageID))

        let entryA = FoodEntry(name: "Item A", calories: 200, quantity: "1 cup", imageID: imageID, mealType: .lunch)
        let entryB = FoodEntry(name: "Item B", calories: 300, quantity: "1 cup", imageID: imageID, mealType: .dinner)
        context.insert(entryA)
        context.insert(entryB)
        try context.save()

        // Excluding only entryA leaves entryB referencing imageID -> image must remain
        storage.deleteIfUnreferenced(imageID: imageID, excluding: [entryA.id], in: context)
        XCTAssertNotNil(storage.load(id: imageID))

        // Excluding both entryA and entryB -> image is unreferenced and must be deleted
        storage.deleteIfUnreferenced(imageID: imageID, excluding: [entryA.id, entryB.id], in: context)
        XCTAssertNil(storage.load(id: imageID))
    }
}
