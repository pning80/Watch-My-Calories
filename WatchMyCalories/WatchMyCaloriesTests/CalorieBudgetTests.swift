import XCTest
@testable import WatchMyCalories

final class CalorieBudgetTests: XCTestCase {

    // MARK: - activeTarget(from:)

    func testActiveTargetReturnsDefaultWhenNoProfiles() {
        XCTAssertEqual(CalorieBudget.activeTarget(from: []), CalorieBudget.defaultTarget)
    }

    func testActiveTargetReturnsProfileTargetWhenPositive() {
        let profile = UserProfile(
            height: 175, weight: 70, age: 30,
            gender: .male, activityLevel: .moderatelyActive,
            targetCalories: 2350
        )
        XCTAssertEqual(CalorieBudget.activeTarget(from: [profile]), 2350)
    }

    func testActiveTargetFallsBackToDefaultWhenProfileTargetIsZeroOrNegative() {
        let zeroProfile = UserProfile(
            height: 175, weight: 70, age: 30,
            gender: .male, activityLevel: .sedentary,
            targetCalories: 0
        )
        let negativeProfile = UserProfile(
            height: 175, weight: 70, age: 30,
            gender: .female, activityLevel: .sedentary,
            targetCalories: -100
        )
        XCTAssertEqual(CalorieBudget.activeTarget(from: [zeroProfile]), CalorieBudget.defaultTarget)
        XCTAssertEqual(CalorieBudget.activeTarget(from: [negativeProfile]), CalorieBudget.defaultTarget)
    }

    // MARK: - Budget Math

    func testEffectiveGoalIncludesBurnedCalories() {
        let budget = CalorieBudget(targetCalories: 2000, burnedCalories: 456, consumedCalories: 750)
        XCTAssertEqual(budget.effectiveGoal, 2456)
        XCTAssertEqual(budget.remaining, 1706)
        XCTAssertFalse(budget.isOver)
        XCTAssertEqual(budget.progress, 750.0 / 2456.0, accuracy: 0.0001)
    }

    func testOverGoalState() {
        let budget = CalorieBudget(targetCalories: 1200, burnedCalories: 456, consumedCalories: 2000)
        XCTAssertEqual(budget.effectiveGoal, 1656)
        XCTAssertEqual(budget.remaining, -344)
        XCTAssertTrue(budget.isOver)
        XCTAssertEqual(budget.progress, 1.0)
    }

    func testZeroGoalSafety() {
        let budget = CalorieBudget(targetCalories: 0, burnedCalories: 0, consumedCalories: 500)
        XCTAssertEqual(budget.effectiveGoal, 0)
        XCTAssertFalse(budget.isOver)
        XCTAssertEqual(budget.progress, 0)
        XCTAssertFalse(budget.fits(0))
        XCTAssertFalse(budget.fits(100))
    }

    // MARK: - fits(_:)

    func testFitsBoundaryExactRemaining() {
        let budget = CalorieBudget(targetCalories: 2000, burnedCalories: 0, consumedCalories: 1500)
        XCTAssertEqual(budget.remaining, 500)
        XCTAssertTrue(budget.fits(500))
        XCTAssertTrue(budget.fits(499))
        XCTAssertTrue(budget.fits(0))
        XCTAssertFalse(budget.fits(501))
    }

    func testFitsReturnsFalseWhenRemainingIsZeroOrNegative() {
        let exact = CalorieBudget(targetCalories: 2000, burnedCalories: 0, consumedCalories: 2000)
        XCTAssertFalse(exact.fits(0))
        XCTAssertFalse(exact.fits(100))

        let over = CalorieBudget(targetCalories: 2000, burnedCalories: 0, consumedCalories: 2300)
        XCTAssertFalse(over.fits(0))
        XCTAssertFalse(over.fits(100))
    }
}
