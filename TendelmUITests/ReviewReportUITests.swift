import XCTest

final class ReviewReportUITests: TendelmUITestCase {
    @MainActor
    private func openWeek(_ app: XCUIApplication) {
        tapTab(.overview, in: app)
        let review = app.buttons["overview.weeklyReview"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        review.tap()
        XCTAssertTrue(app.buttons["weeklyReview.done"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testReviewOpensHabitAndTrackerEvidence() {
        let app = launchApp(seedProduction: true, seedForScreenshots: true, seedTimeSince: true)
        openWeek(app)
        for kind in ["habit", "tracker"] {
            let row = elements(withIdentifierPrefix: "weeklyReview.\(kind).", in: app).firstMatch
            scrollTo(row, in: app)
            row.tap()
            let detail = app.descendants(matching: .any)["weeklyReview.\(kind)Detail"].firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 10))
            goBack(in: app)
        }
        app.buttons["weeklyReview.done"].tap()
        XCTAssertTrue(app.buttons["overview.weeklyReview"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testReportSelectionPrivacyAndShareSheet() {
        let app = launchApp(seedProduction: true, seedForScreenshots: true, seedTimeSince: true)
        openWeek(app)
        let report = app.buttons["weeklyReview.shareReport"]
        scrollTo(report, in: app)
        report.tap()
        let share = app.buttons["report.export"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        XCTAssertFalse(share.isEnabled)
        let notes = app.switches["report.includeNotes"].firstMatch
        XCTAssertEqual(notes.value as? String, "0")
        app.buttons["30 days"].tap()
        app.buttons["90 days"].tap()
        app.buttons["report.selectAll"].tap()
        XCTAssertTrue(share.isEnabled)
        share.tap()
        let activity = app.otherElements["ActivityListView"].firstMatch
        let copy = app.buttons["Copy"].firstMatch
        let files = app.buttons["Save to Files"].firstMatch
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if activity.exists || copy.exists || files.exists { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTFail("The native share sheet did not appear.")
    }

    @MainActor
    func testEmptyReviewCanOpenReportWithoutSharingAnything() {
        let app = launchApp()
        openWeek(app)
        app.buttons["weeklyReview.shareReport"].tap()
        let share = app.buttons["report.export"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        XCTAssertFalse(share.isEnabled)
    }
}
