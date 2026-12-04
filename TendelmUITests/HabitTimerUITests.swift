import XCTest

final class HabitTimerUITests: TendelmUITestCase {
    @MainActor
    func testRunningAndStoppedTimerSurviveRelaunchAndCorrectedTimeAddsOnce() throws {
        let initial = launchApp(devMode: true)
        tapTab(.today, in: initial)
        waitForTodayRows(in: initial)
        let id = try XCTUnwrap(openTimerHabitDetail(in: initial))

        // Give today's timer a total through the existing manual path.
        initial.buttons[AccessibilityID.HabitDetail.logSessionButton].tap()
        let manual = initial.textFields[AccessibilityID.LogSheet.timerField]
        XCTAssertTrue(manual.waitForExistence(timeout: 10))
        replacePrefill(in: manual, with: "5")
        initial.buttons[AccessibilityID.LogSheet.saveButton].tap()
        XCTAssertTrue(manual.waitForNonExistence(timeout: 5))

        let start = initial.buttons[AccessibilityID.HabitTimer.start]
        XCTAssertTrue(start.isHittable)
        start.tap()
        XCTAssertTrue(initial.buttons[AccessibilityID.HabitTimer.stop].waitForExistence(timeout: 5))
        let elapsed = initial.descendants(matching: .any).matching(identifier: AccessibilityID.HabitTimer.elapsed).firstMatch
        XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
        initial.terminate()

        let running = launchApp(devMode: true, resetState: false)
        openTimer(id, in: running)
        let stop = running.buttons[AccessibilityID.HabitTimer.stop]
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "The running timer should survive a relaunch.")
        let resumed = running.descendants(matching: .any).matching(identifier: AccessibilityID.HabitTimer.elapsed).firstMatch
        XCTAssertTrue(resumed.waitForExistence(timeout: 5))
        let firstValue = try XCTUnwrap(resumed.value as? String)
        let ticking = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", firstValue), object: resumed)
        XCTAssertEqual(XCTWaiter.wait(for: [ticking], timeout: 5), .completed)
        stop.tap()
        XCTAssertTrue(running.textFields[AccessibilityID.HabitTimer.minutes].waitForExistence(timeout: 5))
        running.terminate()

        let reviewing = launchApp(devMode: true, resetState: false)
        openTimer(id, in: reviewing)
        let review = reviewing.buttons[AccessibilityID.HabitTimer.review]
        XCTAssertTrue(review.waitForExistence(timeout: 5), "The stopped session should still be available to review.")
        review.tap()
        replacePrefill(in: reviewing.textFields[AccessibilityID.HabitTimer.minutes], with: "2")
        replacePrefill(in: reviewing.textFields[AccessibilityID.HabitTimer.seconds], with: "0")
        let save = reviewing.buttons[AccessibilityID.HabitTimer.save]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertTrue(reviewing.buttons[AccessibilityID.HabitTimer.start].waitForExistence(timeout: 5))

        leaveHabitDetail(in: reviewing)
        assertTimer(id, shows: "7 of 30 minutes", in: reviewing)
    }

    @MainActor
    func testDiscardingStoppedSessionDoesNotLogIt() throws {
        let app = launchApp(devMode: true)
        tapTab(.today, in: app)
        waitForTodayRows(in: app)
        let id = try XCTUnwrap(openTimerHabitDetail(in: app))
        app.buttons[AccessibilityID.HabitTimer.start].tap()
        XCTAssertTrue(app.buttons[AccessibilityID.HabitTimer.stop].waitForExistence(timeout: 5))
        app.buttons[AccessibilityID.HabitTimer.stop].tap()
        let discard = app.buttons[AccessibilityID.HabitTimer.discard]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons[AccessibilityID.HabitTimer.start].waitForExistence(timeout: 5))

        leaveHabitDetail(in: app)
        assertTimer(id, shows: "0 of 30 minutes", in: app)
    }

    @MainActor
    private func openTimer(_ id: UUID, in app: XCUIApplication) {
        tapTab(.today, in: app)
        waitForTodayRows(in: app)
        tapTodayRowDetail(app.descendants(matching: .any).matching(identifier: AccessibilityID.Today.row(id)).firstMatch, in: app)
    }

    @MainActor
    private func assertTimer(_ id: UUID, shows value: String, in app: XCUIApplication) {
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND value BEGINSWITH %@", AccessibilityID.Today.row(id), value))
            .firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
    }

    @MainActor
    private func replacePrefill(in field: XCUIElement, with text: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if (field.value as? String) != text {
            field.tap()
            field.typeText(text)
        }
        XCTAssertEqual(field.value as? String, text)
    }
}
