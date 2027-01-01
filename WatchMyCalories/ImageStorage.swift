import Foundation
import SwiftData
import UIKit
import os

struct ImageStorage {
    static let shared = ImageStorage()
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "WatchMyCalories", category: "ImageStorage")

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    func save(_ data: Data, id: UUID) -> Bool {
        let url = documentsDirectory.appendingPathComponent("\(id).jpg")
        do {
            try data.write(to: url)
            return true
        } catch {
            Self.logger.error("Failed to save image \(id): \(error.localizedDescription)")
            return false
        }
    }

    func load(id: UUID) -> UIImage? {
        let url = documentsDirectory.appendingPathComponent("\(id).jpg")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            return UIImage(data: data)
        } catch {
            Self.logger.error("Failed to load image \(id): \(error.localizedDescription)")
            return nil
        }
    }

    @discardableResult
    func copy(from sourceID: UUID, to destinationID: UUID) -> Bool {
        let src = documentsDirectory.appendingPathComponent("\(sourceID).jpg")
        let dst = documentsDirectory.appendingPathComponent("\(destinationID).jpg")
        guard FileManager.default.fileExists(atPath: src.path) else { return false }
        do {
            if FileManager.default.fileExists(atPath: dst.path) {
                try FileManager.default.removeItem(at: dst)
            }
            try FileManager.default.copyItem(at: src, to: dst)
            return true
        } catch {
            Self.logger.error("Failed to copy image \(sourceID) to \(destinationID): \(error.localizedDescription)")
            return false
        }
    }

    /// Deletes `{imageID}.jpg` only if a successful SwiftData fetch confirms no other
    /// `FoodEntry` in `context` references `imageID` (fail-safe: never deletes on fetch error).
    func deleteIfUnreferenced(imageID: UUID, excluding excludingIDs: Set<UUID>, in context: ModelContext) {
        let descriptor = FetchDescriptor<FoodEntry>(
            predicate: #Predicate { $0.imageID == imageID }
        )
        guard let matches = try? context.fetch(descriptor) else { return }
        if matches.allSatisfy({ excludingIDs.contains($0.id) }) {
            delete(id: imageID)
        }
    }

    @discardableResult
    func delete(id: UUID) -> Bool {
        let url = documentsDirectory.appendingPathComponent("\(id).jpg")
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            Self.logger.error("Failed to delete image \(id): \(error.localizedDescription)")
            return false
        }
    }
}
