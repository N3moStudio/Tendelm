import XCTest

/// Drives the real completion control and observes the celebration that
/// follows the saved change.
final class DayCompletionCelebrationTests: TendelmUITestCase {

    @MainActor
    func testCompletingTheOnlyDueHabitShowsTheCelebration() {
        let app = launchApp(seedProduction: false, holdDayCompletionCelebration: true)

        let caption = completeOnlyDueHabit(in: app)
        XCTAssertTrue(
            caption.waitForExistence(timeout: 10),
            "Completing the only habit due today should show the “All done for today” caption."
        )
        capture(app, "day-completion-celebration")
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testTheCelebrationLetsTouchesThrough() {
        let app = launchApp(seedProduction: false, holdDayCompletionCelebration: true)

        let caption = completeOnlyDueHabit(in: app)
        XCTAssertTrue(caption.waitForExistence(timeout: 10))

        // With the celebration visible, the toolbar must still open the form.
        app.buttons[AccessibilityID.Today.newHabitButton].firstMatch.tap()
        XCTAssertTrue(
            app.textFields[AccessibilityID.NewHabit.nameField].waitForExistence(timeout: 10),
            "A tap through the celebration overlay should reach the toolbar."
        )
    }

    @MainActor
    private func completeOnlyDueHabit(in app: XCUIApplication) -> XCUIElement {
        tapTab(.today, in: app)
        createHabit(named: "Stretch", in: app)
        waitForTodayRows(in: app)

        let rows = todayRows(in: app)
        // SwiftUI can expose both the List cell and the combined row
        // under the same identifier. Count habits by identity.
        let habitIDs = Set(rows.allElementsBoundByIndex.map(\.identifier))
        XCTAssertEqual(habitIDs.count, 1, "The fixture should contain exactly one habit.")
        let rowID = rows.firstMatch.identifier
        let row = rows.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", rowID, "Stretch, not done")
        ).firstMatch
        let caption = app.descendants(matching: .any)[AccessibilityID.Celebration.caption]
        XCTAssertFalse(caption.exists, "Creating the incomplete habit should not celebrate.")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The habit should start incomplete.")

        // The completion button belongs to the combined row. Its touch
        // target immediately precedes the separately accessible reorder
        // grip, which has the same width as the button.
        let grip = elements(withIdentifierPrefix: "reorder.habit.", in: app).firstMatch
        XCTAssertTrue(grip.waitForExistence(timeout: 10))
        let gripFrame = grip.frame
        let rowFrame = row.frame
        let checkmarkX = gripFrame.minX - gripFrame.width / 2
        XCTAssertTrue(rowFrame.contains(CGPoint(x: checkmarkX, y: rowFrame.midY)))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: checkmarkX - rowFrame.minX, dy: 0))
            .tap()

        let done = rows.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", rowID, "Stretch, done")
        ).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "The checkmark should complete the same habit.")
        return caption
    }
}
