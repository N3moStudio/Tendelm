import XCTest

/// Today's announcement leads to Appearance and can be dismissed permanently.
final class TodayCardSlotTests: TendelmUITestCase {

    private func openButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons[AccessibilityID.Today.appearanceAnnouncementOpenButton].firstMatch
    }

    private func tipButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons[AccessibilityID.Today.tipNudgeTipButton].firstMatch
    }

    @MainActor
    func testAnnouncementTakesTheSlotAndOpensAppearance() {
        let app = launchApp(seedProduction: true, appearanceAnnouncement: true, tipNudgeReady: true)
        waitForTodayRows(in: app)

        let open = openButton(in: app)
        scrollTo(open, in: app)
        scrollClearOfTabBar(open, in: app)
        XCTAssertFalse(tipButton(in: app).exists, "The personal edition should hide the tip nudge.")
        capture(app, "today-appearance-announcement")

        open.tap()
        let display = app.segmentedControls["appearance.display"]
        XCTAssertTrue(
            display.waitForExistence(timeout: 10),
            "Open Appearance should open the Appearance screen."
        )
        capture(app, "today-appearance-sheet")

        app.buttons["Close"].firstMatch.tap()
        waitForTodayRows(in: app)
        XCTAssertFalse(openButton(in: app).exists, "Opening Appearance should retire the card.")
        XCTAssertFalse(tipButton(in: app).exists, "The personal edition should hide the tip nudge.")
    }

    @MainActor
    func testNotNowRetiresTheAppearanceAnnouncement() {
        let app = launchApp(seedProduction: true, appearanceAnnouncement: true, tipNudgeReady: true)
        waitForTodayRows(in: app)

        let hide = app.buttons[AccessibilityID.Today.appearanceAnnouncementHideButton].firstMatch
        scrollTo(hide, in: app)
        scrollClearOfTabBar(hide, in: app)
        hide.tap()

        XCTAssertTrue(
            hide.waitForNonExistence(timeout: 5), "Not now should take the card away."
        )
        XCTAssertFalse(tipButton(in: app).exists, "The personal edition should hide the tip nudge.")
    }

    @MainActor
    func testRetiredAppearanceAnnouncementLeavesNoTipCard() {
        let app = launchApp(seedProduction: true, tipNudgeReady: true)
        waitForTodayRows(in: app)
        for _ in 0..<3 { app.swipeUp(velocity: .slow) }
        XCTAssertFalse(openButton(in: app).exists)
        XCTAssertFalse(tipButton(in: app).exists, "Even a due tip must stay hidden in the personal edition.")
    }
}
