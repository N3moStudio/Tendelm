import Dispatch
import Foundation
import XCTest

final class OverviewNativePerformanceTests: TendelmUITestCase {
    @MainActor
    func testProfileOverview() throws {
        let firstHabit = UUID(uuidString: "F70A56A4-5F08-4C13-8D75-695E87660663")!
        let cellID = AccessibilityID.Overview.cell(firstHabit, daysAgo: 0)
        var samples: [String: [Double]] = [:]
        for _ in 0..<3 {
            let app = XCUIApplication()
            app.launchArguments = [
                "-uiTestRun", "-uiTestResetState", "-uiTestSeedProduction", "-uiTestSeedOverviewPerformance",
                "-uiTestDevMode", "0", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            ]
            app.launch()
            waitForTodayRows(in: app, timeout: 120)
            let cell = app.buttons[cellID].firstMatch
            let tabs = app.tabBars.firstMatch
            XCTAssertTrue(tabs.waitForExistence(timeout: 15))
            let overviewTab = tabs.buttons.element(boundBy: AccessibilityID.Tab.overview.rawValue)

            let initialOpen = DispatchTime.now().uptimeNanoseconds
            overviewTab.tap()
            XCTAssertTrue(cell.waitForExistence(timeout: 60))
            XCTAssertTrue(cell.isHittable, "Today's profile cell should accept a tap.")
            samples["open_overview_ms", default: []].append(milliseconds(since: initialOpen))

            // Time Since leaves Overview without introducing Today's
            // habit-score calculation into this measured interval.
            tapTab(.timeSince, in: app)
            XCTAssertTrue(cell.waitForNonExistence(timeout: 30))
            let reentry = DispatchTime.now().uptimeNanoseconds
            overviewTab.tap()
            XCTAssertTrue(cell.waitForExistence(timeout: 60))
            XCTAssertTrue(cell.isHittable)
            samples["switch_to_overview_ms", default: []].append(milliseconds(since: reentry))

            cell.tap()
            let value = app.staticTexts[AccessibilityID.DayEdit.value].firstMatch
            XCTAssertTrue(value.waitForExistence(timeout: 30))
            XCTAssertTrue(waited(for: value, toRead: "1", timeout: 30))
            let increment = app.buttons[AccessibilityID.DayEdit.increment].firstMatch
            XCTAssertTrue(increment.waitForExistence(timeout: 15))
            let log = DispatchTime.now().uptimeNanoseconds
            increment.tap()
            XCTAssertTrue(waited(for: value, toRead: "2", timeout: 60))
            samples["log_overview_entry_ms", default: []].append(milliseconds(since: log))
            app.terminate()
        }
        let data = try JSONEncoder().encode(samples)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "overview-native-performance.json"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("TENDELM_OVERVIEW_NATIVE \(String(decoding: data, as: UTF8.self))")
    }

    private func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
}
