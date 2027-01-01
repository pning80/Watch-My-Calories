import XCTest
@testable import WatchMyCalories

final class PortionScalerTests: XCTestCase {

    // MARK: - Presets

    func testAllPresetsHaveExpectedMultipliersAndLabels() {
        XCTAssertEqual(PortionPreset.allCases.map(\.rawValue), [0.5, 0.75, 1.0, 1.5, 2.0])
        XCTAssertEqual(PortionPreset.half.label, "0.5×")
        XCTAssertEqual(PortionPreset.threeQuarters.label, "0.75×")
        XCTAssertEqual(PortionPreset.standard.label, "1×")
        XCTAssertEqual(PortionPreset.oneAndHalf.label, "1.5×")
        XCTAssertEqual(PortionPreset.double.label, "2×")
        XCTAssertEqual(PortionPreset.half.accessibilityLabel, "0.5× portion")
    }

    // MARK: - Calories & Macros

    func testScaleCaloriesRoundsAndClampsAtZero() {
        XCTAssertEqual(PortionScaler.scaleCalories(450, by: 0.5), 225)
        XCTAssertEqual(PortionScaler.scaleCalories(333, by: 0.75), 250)
        XCTAssertEqual(PortionScaler.scaleCalories(450, by: 1.0), 450)
        XCTAssertEqual(PortionScaler.scaleCalories(450, by: 1.5), 675)
        XCTAssertEqual(PortionScaler.scaleCalories(450, by: 2.0), 900)
        XCTAssertEqual(PortionScaler.scaleCalories(-10, by: 0.5), 0)
    }

    func testScaleMacroPreservesNilAndRoundsToTenth() {
        XCTAssertNil(PortionScaler.scaleMacro(nil, by: 0.5))
        XCTAssertEqual(PortionScaler.scaleMacro(35.0, by: 0.5), 17.5)
        XCTAssertEqual(PortionScaler.scaleMacro(10.0, by: 0.75), 7.5)
        XCTAssertEqual(PortionScaler.scaleMacro(12.3, by: 1.5), 18.5)
    }

    func testLosslessRoundTripFromBaseValues() {
        let baseCalories = 333.0
        let baseProtein: Double? = 27.3
        let halfCals = PortionScaler.scaleCalories(baseCalories, by: PortionPreset.half.rawValue)
        XCTAssertEqual(halfCals, 167)
        // Re-scaling from base returns exact original value without compounding rounding drift.
        XCTAssertEqual(PortionScaler.scaleCalories(baseCalories, by: PortionPreset.standard.rawValue), 333)
        XCTAssertEqual(PortionScaler.scaleMacro(baseProtein, by: PortionPreset.standard.rawValue), 27.3)
    }

    // MARK: - Quantity Scaling

    func testStandardMultiplierPassesThroughUnchanged() {
        XCTAssertEqual(PortionScaler.scaleQuantity("200 g", by: 1.0), "200 g")
        XCTAssertEqual(PortionScaler.scaleQuantity("1/2 cup", by: 1.0), "1/2 cup")
        XCTAssertEqual(PortionScaler.scaleQuantity("a handful", by: 1.0), "a handful")
    }

    func testStandardNumericQuantitiesScaleAndKeepUnitToken() {
        XCTAssertEqual(PortionScaler.scaleQuantity("200 g", by: 0.5), "100 g")
        XCTAssertEqual(PortionScaler.scaleQuantity("1.5 cups", by: 0.5), "0.75 cups")
        XCTAssertEqual(PortionScaler.scaleQuantity("200ml", by: 1.5), "300ml")
        XCTAssertEqual(PortionScaler.scaleQuantity("1 serving", by: 0.5), "0.5 servings")
        XCTAssertEqual(PortionScaler.scaleQuantity("1 serving", by: 2.0), "2 servings")
        XCTAssertEqual(PortionScaler.scaleQuantity("2 servings", by: 0.5), "1 serving")
    }

    func testFractionsAndMixedFractionsScaleWithoutCorruptSlashes() {
        XCTAssertEqual(PortionScaler.scaleQuantity("1/2 cup", by: 0.5), "0.25 cup")
        XCTAssertEqual(PortionScaler.scaleQuantity("1/2 cup", by: 2.0), "1 cup")
        XCTAssertEqual(PortionScaler.scaleQuantity("3/4 oz", by: 2.0), "1.5 oz")
        XCTAssertEqual(PortionScaler.scaleQuantity("1 1/2 cups", by: 2.0), "3 cups")
    }

    func testRangesScaleBothEndpoints() {
        XCTAssertEqual(PortionScaler.scaleQuantity("100-150 g", by: 0.5), "50-75 g")
        XCTAssertEqual(PortionScaler.scaleQuantity("1–2 cups", by: 2.0), "2–4 cups")
    }

    func testNonNumericQuantitiesAppendMultiplierAndNormalizeBack() {
        let scaled = PortionScaler.scaleQuantity("a handful", by: 0.5)
        XCTAssertEqual(scaled, "a handful (0.5×)")
        XCTAssertEqual(PortionScaler.normalizeQuantity(scaled, fromMultiplier: 0.5), "a handful")
    }

    func testPosixFormattingOmitsThousandsCommasAndStaysCompatibleWithUnitConversion() {
        let scaled = PortionScaler.scaleQuantity("1000 ml", by: 2.0)
        XCTAssertEqual(scaled, "2000 ml")
        XCTAssertFalse(scaled.contains(","), "Scaled quantities must not include locale grouping commas")

        // Verify UnitSystem.convertQuantity continues to parse and convert scaled values cleanly.
        let scaledGrams = PortionScaler.scaleQuantity("200 g", by: 0.5)
        XCTAssertEqual(scaledGrams, "100 g")
        let convertedUS = UnitSystem.us.convertQuantity(scaledGrams)
        XCTAssertTrue(convertedUS.hasSuffix("oz"), "Expected oz conversion, got: \(convertedUS)")
    }

    func testNormalizeNumericQuantityRoundTrips() {
        let scaled = PortionScaler.scaleQuantity("200 g", by: 0.5)
        XCTAssertEqual(scaled, "100 g")
        XCTAssertEqual(PortionScaler.normalizeQuantity(scaled, fromMultiplier: 0.5), "200 g")
    }
}
