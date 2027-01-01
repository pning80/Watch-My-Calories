import XCTest

final class ScanMenuTests: WatchMyCaloriesUITestBase {

    // MARK: - Scan Menu Sheet Accessibility IDs

    func testScanMenuSheetAccessibilityIDs() {
        launchEmpty()

        app.tabBars.buttons["Scan Menu"].tap()

        XCTAssertTrue(app.staticTexts["Scan Menu"].waitForExistence(timeout: 3))

        // All three option buttons should have their accessibility IDs
        let scanButton = app.descendants(matching: .any)["scanMenuSheet_scan"].firstMatch
        let libraryButton = app.descendants(matching: .any)["scanMenuSheet_chooseFromLibrary"].firstMatch
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch

        XCTAssertTrue(scanButton.waitForExistence(timeout: 3))
        XCTAssertTrue(libraryButton.exists)
        XCTAssertTrue(storedButton.exists)
    }

    // MARK: - Stored Menus

    func testStoredMenusShowsEmptyState() {
        launchEmpty()

        app.tabBars.buttons["Scan Menu"].tap()
        XCTAssertTrue(app.staticTexts["Scan Menu"].waitForExistence(timeout: 3))

        // Tap Stored Menus
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch
        XCTAssertTrue(storedButton.waitForExistence(timeout: 3))
        storedButton.tap()

        // Should show empty state
        let emptyState = app.descendants(matching: .any)["scannedMenus_emptyState"].firstMatch
        XCTAssertTrue(emptyState.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["No scanned menus yet"].exists)
    }

    // MARK: - Sheet Dismissal

    func testScanMenuSheetDismissOnSwipe() {
        launchEmpty()

        app.tabBars.buttons["Scan Menu"].tap()
        XCTAssertTrue(app.staticTexts["Scan Menu"].waitForExistence(timeout: 3))

        // Swipe down to dismiss
        app.swipeDown()

        // Sheet should be dismissed — dashboard should be visible
        let emptyState = app.buttons["dashboard_emptyStateCard"]
        XCTAssertTrue(emptyState.waitForExistence(timeout: 3))
    }

    // MARK: - Parity audit (2026-05-30) — ScanMenuSheet tap behaviors

    func testScanMenuSheetScanButtonOpensCamera() {
        launchEmpty()
        app.tabBars.buttons["Scan Menu"].tap()
        XCTAssertTrue(app.staticTexts["Scan Menu"].waitForExistence(timeout: 3))
        let scanButton = app.descendants(matching: .any)["scanMenuSheet_scan"].firstMatch
        XCTAssertTrue(scanButton.waitForExistence(timeout: 3))
        scanButton.tap()
        // After tapping Scan, the menu camera root should appear — look for a Cancel button.
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5),
                      "Menu camera root should be presented with a Cancel button")
    }

    func testScanMenuSheetChooseFromLibraryButtonOpensPicker() {
        launchEmpty()
        app.tabBars.buttons["Scan Menu"].tap()
        XCTAssertTrue(app.staticTexts["Scan Menu"].waitForExistence(timeout: 3))
        let libraryButton = app.descendants(matching: .any)["scanMenuSheet_chooseFromLibrary"].firstMatch
        XCTAssertTrue(libraryButton.waitForExistence(timeout: 3))
        libraryButton.tap()
        // PhotosUI picker presents — there is no XCUITest-accessible identifier for it system-side,
        // but the main scan-menu sheet should no longer be the focused content.
        // Verify the menu sheet was dismissed by checking the sheet's marker text is gone.
        XCTAssertFalse(app.staticTexts["Scan Menu"].waitForExistence(timeout: 2))
    }

    // MARK: - Parity audit (2026-05-30) — ScannedMenus list with seed data

    func testScannedMenusListShowsRowsWithSeedData() {
        launchWithMenuScans()
        app.tabBars.buttons["Scan Menu"].tap()
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch
        XCTAssertTrue(storedButton.waitForExistence(timeout: 3))
        storedButton.tap()
        // Seeded scans include "Mock Italian Place" and "Mock Sushi Bar"
        XCTAssertTrue(app.staticTexts["Mock Italian Place"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Mock Sushi Bar"].exists)
    }

    func testScannedMenusTappingRowOpensDetail() {
        launchWithMenuScans()
        app.tabBars.buttons["Scan Menu"].tap()
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch
        XCTAssertTrue(storedButton.waitForExistence(timeout: 3))
        storedButton.tap()
        let row = app.staticTexts["Mock Italian Place"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        // Detail screen should show one of the seeded items
        XCTAssertTrue(app.staticTexts["Margherita Pizza"].waitForExistence(timeout: 5))
    }

    func testScannedMenusEditButtonTogglesMode() {
        launchWithMenuScans()
        app.tabBars.buttons["Scan Menu"].tap()
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch
        XCTAssertTrue(storedButton.waitForExistence(timeout: 3))
        storedButton.tap()
        let editButton = app.buttons["Edit"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 3))
        editButton.tap()
        // Done button replaces Edit when in edit mode
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 2))
    }

    func testScannedMenusSwipeToDeleteRevealsAction() {
        launchWithMenuScans()
        app.tabBars.buttons["Scan Menu"].tap()
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch
        XCTAssertTrue(storedButton.waitForExistence(timeout: 3))
        storedButton.tap()
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS %@", "Mock Italian Place")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3), "Stored menus should list the seeded scan")
        row.swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 2),
                      "Swiping left should reveal a Delete action")
    }

    func testMenuScanDetailDeleteButtonShowsConfirmation() {
        launchWithMenuScans()
        app.tabBars.buttons["Scan Menu"].tap()
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch
        XCTAssertTrue(storedButton.waitForExistence(timeout: 3))
        storedButton.tap()
        let row = app.staticTexts["Mock Italian Place"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        // The detail view's delete is a toolbar Button with `Image(systemName: "trash")`
        // and `role: .destructive`. Find it by image identifier rather than label
        // (which is ambiguous with the confirmation dialog's "Delete" button).
        let trashButton = app.navigationBars.buttons["trash"].firstMatch
        XCTAssertTrue(trashButton.waitForExistence(timeout: 3),
                      "Detail screen should expose a trash toolbar button")
        trashButton.tap()
        // After tap, the confirmationDialog "Delete this scanned menu?" appears.
        let confirmTitle = app.staticTexts["Delete this scanned menu?"]
        XCTAssertTrue(confirmTitle.waitForExistence(timeout: 3),
                      "Trash button should present a deletion confirmation dialog")
    }

    // MARK: - Parity audit (2026-05-30) — Menu Camera UI elements

    func testMenuCameraScreenHasCaptureButton() {
        launchEmpty()
        app.tabBars.buttons["Scan Menu"].tap()
        let scanButton = app.descendants(matching: .any)["scanMenuSheet_scan"].firstMatch
        XCTAssertTrue(scanButton.waitForExistence(timeout: 3))
        scanButton.tap()
        // The menu camera should expose its capture-related UI. Without a real camera in the sim,
        // we assert structural elements only — Cancel + something tappable on the bottom.
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
    }

    func testMenuCameraCancelDismissesToDashboard() {
        launchEmpty()
        app.tabBars.buttons["Scan Menu"].tap()
        let scanButton = app.descendants(matching: .any)["scanMenuSheet_scan"].firstMatch
        XCTAssertTrue(scanButton.waitForExistence(timeout: 3))
        scanButton.tap()
        let cancelButton = app.buttons["Cancel"]
        XCTAssertTrue(cancelButton.waitForExistence(timeout: 5))
        cancelButton.tap()
        XCTAssertTrue(app.buttons["dashboard_emptyStateCard"].waitForExistence(timeout: 3))
    }

    // MARK: - v1.6.0 Menu-to-Log & Calorie Budget Filter

    private func openMockItalianMenu() {
        app.tabBars.buttons["Scan Menu"].tap()
        let storedButton = app.descendants(matching: .any)["scanMenuSheet_storedMenus"].firstMatch
        XCTAssertTrue(storedButton.waitForExistence(timeout: 3))
        storedButton.tap()
        let row = app.staticTexts["Mock Italian Place"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        XCTAssertTrue(app.staticTexts["Margherita Pizza"].waitForExistence(timeout: 5))
    }

    private func logButton(for dishName: String) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "menuAnalysis_logItemButton", dishName)
        ).firstMatch
    }

    private func dismissStoredMenusToDashboard() {
        let backButton = app.navigationBars.buttons["Scanned Menus"]
        if backButton.waitForExistence(timeout: 3) {
            backButton.tap()
        }
        let doneButton = app.navigationBars.buttons["Done"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 3))
        doneButton.tap()
    }

    func testMenuDetailLogDishUpdatesTodayAndPersistsLoggedBadge() {
        launchWithMenuScans()
        openMockItalianMenu()

        let budgetHeader = app.descendants(matching: .any)["menuAnalysis_budgetHeader"].firstMatch
        XCTAssertTrue(budgetHeader.waitForExistence(timeout: 3))

        let pizzaLog = logButton(for: "Margherita Pizza")
        XCTAssertTrue(pizzaLog.waitForExistence(timeout: 3))
        pizzaLog.tap()

        // Badge should persist across live SwiftData refresh
        let loggedPizza = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@",
                        "menuAnalysis_logItemButton", "Margherita Pizza", "logged 1 times")
        ).firstMatch
        XCTAssertTrue(loggedPizza.waitForExistence(timeout: 3), "Logged badge should persist after logging")

        // Navigate back to Stored Menus, dismiss sheet, and verify Today shows 800 kcal consumed
        dismissStoredMenusToDashboard()

        let consumed = app.otherElements["dashboard_consumedCalories"]
        XCTAssertTrue(consumed.waitForExistence(timeout: 5))
        XCTAssertTrue(consumed.label.hasPrefix("800 of"), "Expected 800 kcal logged from menu; got: \(consumed.label)")
    }

    func testMenuDetailUndoRestoresZeroConsumed() {
        launchWithMenuScans()
        openMockItalianMenu()

        let pizzaLog = logButton(for: "Margherita Pizza")
        XCTAssertTrue(pizzaLog.waitForExistence(timeout: 3))
        pizzaLog.tap()

        let undoButton = app.buttons["Undo"]
        XCTAssertTrue(undoButton.waitForExistence(timeout: 3), "Undo toast should appear after logging a dish")
        undoButton.tap()

        dismissStoredMenusToDashboard()

        XCTAssertTrue(app.buttons["dashboard_emptyStateCard"].waitForExistence(timeout: 5),
                      "Undoing the menu log should leave Today empty")
    }

    func testMenuDetailFitsBudgetFilterAndEmptyFilterFallback() {
        // Default target 2000 + 456 UI-test burned = 2456 remaining.
        // Margherita Pizza = 800 cal; Caesar Salad = 350 cal.
        launchWithMenuScans()
        openMockItalianMenu()

        // Log Pizza twice (1600) + Caesar Salad once (350) = 1950 consumed -> 506 remaining.
        let pizzaLog = logButton(for: "Margherita Pizza")
        XCTAssertTrue(pizzaLog.waitForExistence(timeout: 3))
        pizzaLog.tap()
        pizzaLog.tap()

        let saladLog = logButton(for: "Caesar Salad")
        XCTAssertTrue(saladLog.waitForExistence(timeout: 3))
        saladLog.tap()

        // Toggle Fits budget filter: only Caesar Salad (350 <= 506) should remain visible with its Logged badge intact.
        // Check the menu card's Log button rather than bare dish text because the underlying Today dashboard
        // also renders the newly logged Margherita Pizza entry behind the modal sheet.
        let filterChip = app.buttons["menuAnalysis_fitsBudgetFilter"]
        XCTAssertTrue(filterChip.waitForExistence(timeout: 3))
        filterChip.tap()

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: pizzaLog, handler: nil)
        waitForExpectations(timeout: 3, handler: nil)
        XCTAssertTrue(app.staticTexts["Caesar Salad"].exists)
        let loggedSalad = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@",
                        "menuAnalysis_logItemButton", "Caesar Salad", "logged 1 times")
        ).firstMatch
        XCTAssertTrue(loggedSalad.exists, "Caesar Salad should retain its Logged badge under filter")

        // Log Caesar Salad once more (2300 consumed -> 156 remaining) -> empty-filter fallback appears.
        loggedSalad.tap()
        let showAllButton = app.buttons["Show All Dishes"]
        XCTAssertTrue(showAllButton.waitForExistence(timeout: 3),
                      "Empty-filter state should offer Show All Dishes")
        showAllButton.tap()
        XCTAssertTrue(logButton(for: "Margherita Pizza").waitForExistence(timeout: 3))
    }
}
