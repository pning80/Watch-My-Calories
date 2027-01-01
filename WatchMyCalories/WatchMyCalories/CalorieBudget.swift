import Foundation

/// Pure daily calorie budget calculations shared by the Dashboard Hero Card,
/// History, and Menu-to-Log screens.
struct CalorieBudget: Equatable {
    static let defaultTarget: Double = 2000

    let targetCalories: Double
    let burnedCalories: Double
    let consumedCalories: Double

    static func activeTarget(from profiles: [UserProfile]) -> Double {
        if let profile = profiles.first, profile.targetCalories > 0 {
            return profile.targetCalories
        }
        return defaultTarget
    }

    /// Earned-calories model: active energy burned extends the day's calorie budget.
    var effectiveGoal: Double {
        max(targetCalories + burnedCalories, 0)
    }

    /// Signed remaining calories — negative once the user is over the effective goal.
    var remaining: Double {
        effectiveGoal - consumedCalories
    }

    var isOver: Bool {
        effectiveGoal > 0 && consumedCalories > effectiveGoal
    }

    var progress: Double {
        guard effectiveGoal > 0 else { return 0 }
        return min(consumedCalories / effectiveGoal, 1.0)
    }

    /// True when the user has positive remaining calories and `itemCalories` fits within them.
    func fits(_ itemCalories: Double) -> Bool {
        effectiveGoal > 0 && remaining > 0 && itemCalories <= remaining
    }
}
