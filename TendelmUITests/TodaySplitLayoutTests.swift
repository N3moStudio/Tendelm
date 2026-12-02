import XCTest

/// Today in a regular-width window — the iPad, and the iPhone Duo's
/// inner display — shows the list and the selected habit's detail side
/// by side (issue #140).
///
/// Skipped where Today is compact, which includes `make e2e`'s iPhone:
/// run it against an iPad, or a Duo unfolded by hand in Device Hub.
/// It exists for the two things the split could break without a unit
/// test noticing: that picking a row drives the detail column at all,
/// and that a row's own `+` still logs inside a list that now selects
/// rows on tap.
final class TodaySplitLayoutTests: TendelmUITestCase {

    @MainActor
    func testPickingARowShowsItsDetailBesideTheList() throws {
        let app = launchApp(seedProduction: true, seedForScreenshots: true)
        waitForTodayRows(in: app)
        let scoreCard = app.buttons[AccessibilityID.HabitDetail.scoreCard]
        try XCTSkipUnless(
            scoreCard.waitForExistence(timeout: 5),
            "Today is compact here, so its detail is pushed rather than shown beside the list."
        )

        // Which habit the detail shows, told by a control only a
        // counter's detail has: the first row is a yes/no habit, and
        // Drink water is the seed's counter. Not by name — the row's own
        // name is a static text too.
        let counterDetail = app.buttons[AccessibilityID.HabitDetail.quickLogIncrement]
        let water = row(named: "Drink water", in: app)
        XCTAssertFalse(
            counterDetail.exists,
            "The detail should open on the first row, not on Drink water."
        )
        // Toward the leading edge: the trailing side of this row is its
        // own − 5 + stepper.
        water.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        XCTAssertTrue(
            counterDetail.waitForExistence(timeout: 10),
            "Picking a row should show that habit in the detail column."
        )
        XCTAssertTrue(water.isHittable, "The list should stay on screen beside the detail.")

        // VoiceOver combines the header and its controls. Locate the separate
        // drag handle and tap the middle of the 44-point + immediately left
        // of it in this English layout. A percentage of the combined row
        // can land on the drag handle itself.
        let habitID = try XCTUnwrap(UUID(uuidString: String(water.identifier.dropFirst("today.row.".count))))
        let grip = app.descendants(matching: .any).matching(identifier: "reorder.habit.\(habitID)").firstMatch
        XCTAssertTrue(grip.waitForExistence(timeout: 5))
        let rowFrame = water.frame
        let increment = CGPoint(x: grip.frame.minX - 22, y: rowFrame.midY)
        XCTAssertTrue(rowFrame.contains(increment), "The row's increment should be beside its reorder handle.")
        XCTAssertTrue((water.value as? String)?.hasPrefix("5 of 8") == true)
        water.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: increment.x - rowFrame.minX, dy: increment.y - rowFrame.minY))
            .tap()

        let updated = expectation(for: NSPredicate(format: "value BEGINSWITH %@", "6 of 8"), evaluatedWith: water)
        wait(for: [updated], timeout: 10)
        XCTAssertTrue(counterDetail.exists, "Quick logging should keep the selected detail open.")
    }

    @MainActor
    private func row(named name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "today.row.", name
            ))
            .firstMatch
    }

}
