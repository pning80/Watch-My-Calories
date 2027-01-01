import Foundation
import SwiftData

struct RecentMealItem: Equatable, Hashable {
    let name: String
    let calories: Double
    let quantity: String
    let protein: Double?
    let carbs: Double?
    let fat: Double?
}

struct RecentMealTemplate: Identifiable, Equatable {
    let id: String
    let title: String
    let mealName: String?
    let items: [RecentMealItem]
    let sourceImageID: UUID?
    let frequencyCount: Int
    let lastLoggedDate: Date

    var totalCalories: Double {
        items.reduce(0) { $0 + $1.calories }
    }

    var totalProtein: Double {
        items.compactMap(\.protein).reduce(0, +)
    }

    var totalCarbs: Double {
        items.compactMap(\.carbs).reduce(0, +)
    }

    var totalFat: Double {
        items.compactMap(\.fat).reduce(0, +)
    }

    var hasMacroData: Bool {
        totalProtein > 0 || totalCarbs > 0 || totalFat > 0
    }

    func subtitle(unitSystem: UnitSystem) -> String {
        if items.count > 1 {
            let preview = items.prefix(3).map(\.name).joined(separator: ", ")
            return "\(items.count) items · \(preview)"
        }
        guard let first = items.first else { return "" }
        return unitSystem.convertQuantity(first.quantity)
    }
}

/// Derives deduplicated, frequency- and recency-ranked meal templates from local SwiftData entries,
/// and clones templates into Today with isolated fresh `imageID` copies.
enum RecentMealsBuilder {

    private enum GroupKey: Hashable {
        case standalone(UUID)
        case photoGroup(day: Date, mealTypeRaw: String, imageID: UUID)
    }

    private struct CandidateMeal {
        let dedupKey: String
        let title: String
        let mealName: String?
        let items: [RecentMealItem]
        let sourceImageID: UUID?
        let lastLoggedDate: Date
    }

    /// Builds deduplicated meal templates ranked by recency-weighted frequency.
    /// Order-independent: works identically regardless of whether `entries` is sorted ascending or descending.
    static func build(
        from entries: [FoodEntry],
        now: Date = Date(),
        limit: Int? = nil,
        calendar: Calendar = .current
    ) -> [RecentMealTemplate] {
        guard !entries.isEmpty else { return [] }

        // 1. Group entries: nil imageID is always standalone; non-nil imageID groups within (day, mealType, imageID).
        var grouped: [GroupKey: [FoodEntry]] = [:]
        for entry in entries {
            let key: GroupKey
            if let imageID = entry.imageID {
                key = .photoGroup(
                    day: calendar.startOfDay(for: entry.timestamp),
                    mealTypeRaw: entry.mealTypeRaw,
                    imageID: imageID
                )
            } else {
                key = .standalone(entry.id)
            }
            grouped[key, default: []].append(entry)
        }

        // 2. Convert groups into normalized candidates.
        var candidates: [CandidateMeal] = []
        candidates.reserveCapacity(grouped.count)

        for groupEntries in grouped.values {
            let sorted = sortEntriesDeterministically(groupEntries)
            guard let candidate = makeCandidate(from: sorted, preserveGroupMetadata: true) else {
                continue
            }
            candidates.append(candidate)
        }

        // 3. Deduplicate by normalized title + rounded total calories, keeping the latest occurrence's details.
        struct Bucket {
            var latest: CandidateMeal
            var count: Int
        }

        var buckets: [String: Bucket] = [:]
        for candidate in candidates {
            if var existing = buckets[candidate.dedupKey] {
                existing.count += 1
                if candidate.lastLoggedDate > existing.latest.lastLoggedDate {
                    existing.latest = candidate
                }
                buckets[candidate.dedupKey] = existing
            } else {
                buckets[candidate.dedupKey] = Bucket(latest: candidate, count: 1)
            }
        }

        // 4. Score and sort deterministically.
        let todayStart = calendar.startOfDay(for: now)

        func score(for template: RecentMealTemplate) -> Double {
            let entryDay = calendar.startOfDay(for: template.lastLoggedDate)
            let daysAgo = max(0, calendar.dateComponents([.day], from: entryDay, to: todayStart).day ?? 0)
            let recencyBonus: Double
            if daysAgo <= 7 {
                recencyBonus = 3.0
            } else if daysAgo <= 30 {
                recencyBonus = 1.0
            } else {
                recencyBonus = 0.0
            }
            return Double(template.frequencyCount) * 2.0 + recencyBonus
        }

        let templates = buckets.values.map { bucket in
            RecentMealTemplate(
                id: bucket.latest.dedupKey,
                title: bucket.latest.title,
                mealName: bucket.latest.mealName,
                items: bucket.latest.items,
                sourceImageID: bucket.latest.sourceImageID,
                frequencyCount: bucket.count,
                lastLoggedDate: bucket.latest.lastLoggedDate
            )
        }
        .sorted { lhs, rhs in
            let lhsScore = score(for: lhs)
            let rhsScore = score(for: rhs)
            if lhsScore != rhsScore {
                return lhsScore > rhsScore
            }
            if lhs.lastLoggedDate != rhs.lastLoggedDate {
                return lhs.lastLoggedDate > rhs.lastLoggedDate
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        if let limit {
            return Array(templates.prefix(max(0, limit)))
        }
        return templates
    }

    /// Creates a one-off template from a single entry or meal group (for "Log Again Today").
    /// Pass `preserveGroupMetadata: false` when re-logging an individual sub-item from inside
    /// an expanded multi-item meal group so the group's name and photo aren't attached to it.
    static func template(
        from entries: [FoodEntry],
        preserveGroupMetadata: Bool = true
    ) -> RecentMealTemplate? {
        guard !entries.isEmpty else { return nil }
        let sorted = sortEntriesDeterministically(entries)
        guard let candidate = makeCandidate(from: sorted, preserveGroupMetadata: preserveGroupMetadata) else {
            return nil
        }
        return RecentMealTemplate(
            id: UUID().uuidString,
            title: candidate.title,
            mealName: candidate.mealName,
            items: candidate.items,
            sourceImageID: candidate.sourceImageID,
            frequencyCount: 1,
            lastLoggedDate: candidate.lastLoggedDate
        )
    }

    /// Inserts cloned `FoodEntry` records into `context` with isolated fresh `imageID` copies
    /// and a 1 ms per-item timestamp offset for deterministic sub-item ordering.
    @discardableResult
    static func duplicate(
        template: RecentMealTemplate,
        into context: ModelContext,
        mealType: MealType,
        date: Date = Date(),
        imageStorage: ImageStorage = .shared
    ) -> [FoodEntry] {
        guard !template.items.isEmpty else { return [] }

        let clonedImageID: UUID?
        if template.items.count > 1 {
            // Keep a shared fresh UUID so multi-item meals stay grouped on Today and History,
            // even if the source JPEG is no longer on disk.
            let freshGroupID = UUID()
            if let sourceID = template.sourceImageID {
                _ = imageStorage.copy(from: sourceID, to: freshGroupID)
            }
            clonedImageID = freshGroupID
        } else if let sourceID = template.sourceImageID {
            let freshID = UUID()
            clonedImageID = imageStorage.copy(from: sourceID, to: freshID) ? freshID : nil
        } else {
            clonedImageID = nil
        }

        var inserted: [FoodEntry] = []
        inserted.reserveCapacity(template.items.count)

        for (index, item) in template.items.enumerated() {
            let entry = FoodEntry(
                name: item.name,
                calories: item.calories,
                quantity: item.quantity,
                timestamp: date.addingTimeInterval(Double(index) * 0.001),
                protein: item.protein,
                carbs: item.carbs,
                fat: item.fat,
                imageID: clonedImageID,
                mealName: template.mealName,
                mealType: mealType
            )
            context.insert(entry)
            inserted.append(entry)
        }

        return inserted
    }

    // MARK: - Helpers

    private static func sortEntriesDeterministically(_ entries: [FoodEntry]) -> [FoodEntry] {
        entries.sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp < rhs.timestamp
            }
            if lhs.name != rhs.name {
                return lhs.name < rhs.name
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private static func makeCandidate(
        from sortedEntries: [FoodEntry],
        preserveGroupMetadata: Bool
    ) -> CandidateMeal? {
        guard let first = sortedEntries.first else { return nil }

        let totalCalories = sortedEntries.reduce(0) { $0 + $1.calories }
        guard totalCalories > 0 else { return nil }

        let mealName: String?
        let sourceImageID: UUID?
        if preserveGroupMetadata {
            mealName = sortedEntries
                .compactMap { $0.mealName?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            sourceImageID = sortedEntries.first(where: { $0.imageID != nil })?.imageID
        } else {
            mealName = nil
            sourceImageID = nil
        }

        let title: String
        if let mealName, !mealName.isEmpty {
            title = mealName
        } else if sortedEntries.count == 1 {
            title = first.name.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let firstName = first.name.trimmingCharacters(in: .whitespacesAndNewlines)
            title = firstName.isEmpty ? "" : "\(firstName) + \(sortedEntries.count - 1) more"
        }

        guard !title.isEmpty else { return nil }

        let items = sortedEntries.map { entry in
            RecentMealItem(
                name: entry.name,
                calories: entry.calories,
                quantity: entry.quantity,
                protein: entry.protein,
                carbs: entry.carbs,
                fat: entry.fat
            )
        }

        let lastDate = sortedEntries.map(\.timestamp).max() ?? first.timestamp
        let dedupKey = "\(title.lowercased())|\(Int(totalCalories.rounded()))"

        return CandidateMeal(
            dedupKey: dedupKey,
            title: title,
            mealName: mealName,
            items: items,
            sourceImageID: sourceImageID,
            lastLoggedDate: lastDate
        )
    }
}
