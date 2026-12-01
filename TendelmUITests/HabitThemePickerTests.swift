import XCTest
import UIKit

/// Exercises the independent habit colors, app palette, and Display controls.
final class HabitThemePickerTests: TendelmUITestCase {

    private func themeRow(_ rawValue: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons[AccessibilityID.Settings.habitThemeRow(rawValue)].firstMatch
    }

    private func appThemeRow(_ rawValue: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["settings.appPalette.\(rawValue)"]
    }

    /// Settings → Appearance, where the picker lives.
    @MainActor
    private func openAppearance(in app: XCUIApplication) {
        tapTab(.settings, in: app)
        let row = app.descendants(matching: .any)[AccessibilityID.Settings.appearanceRow].firstMatch
        scrollTo(row, in: app)
        capture(app, "settings-appearance-row")
        row.tap()
        XCTAssertFalse(app.buttons["appearance.surface.solid"].exists)
        XCTAssertFalse(app.buttons["appearance.surface.liquidGlass"].exists)
        XCTAssertFalse(app.staticTexts["Liquid Glass"].exists)
    }

    @MainActor
    func testChoosingMutedRecoloursTheAppWithoutARelaunch() throws {
        let app = launchApp(seedProduction: true, seedForScreenshots: true)
        waitForTodayRows(in: app)
        let rowID = todayRows(in: app).firstMatch.identifier
        let row = app.descendants(matching: .any)[rowID].firstMatch
        let before = try badgePixels(for: row)

        openAppearance(in: app)
        let kado = themeRow("kado", in: app)
        let muted = themeRow("muted", in: app)
        scrollTo(muted, in: app)
        XCTAssertTrue(kado.isSelected, "Tendelm should be the theme a fresh install starts on.")

        muted.tap()
        let selected = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: muted)
        wait(for: [selected], timeout: 5)
        XCTAssertFalse(kado.isSelected, "Choosing Muted should deselect Tendelm.")

        tapTab(.overview, in: app)
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 10),
                      "Overview should open after changing habit colors.")
        tapTab(.today, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let after = try badgePixels(for: row)
        XCTAssertNotEqual(before, after, "The habit's painted badge must change in the running app.")
    }

    @MainActor
    private func badgePixels(for row: XCUIElement) throws -> Data {
        let image = row.screenshot().image
        let pixels = try XCTUnwrap(image.cgImage)
        // Only the leading badge: excludes text, counts, clocks and controls.
        let crop = CGRect(x: 0, y: 4 * image.scale, width: 38 * image.scale, height: 38 * image.scale)
        let badge = try XCTUnwrap(pixels.cropping(to: crop))
        let data = try XCTUnwrap(UIImage(cgImage: badge).pngData())
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = "habit-badge"
        attachment.lifetime = .keepAlways
        add(attachment)
        return data
    }

    @MainActor
    func testAppearanceAndPaletteSurviveRelaunch() {
        var app = launchApp(seedProduction: true, seedForScreenshots: true)
        openAppearance(in: app)
        let display = app.segmentedControls["appearance.display"]
        XCTAssertTrue(display.waitForExistence(timeout: 5))
        display.buttons["Light"].tap()
        let light = pagePixel(in: app)
        display.buttons["Dark"].tap()
        let dark = pagePixel(in: app)
        XCTAssertNotEqual(light, dark, "The page itself must change when Display changes.")
        let autumn = appThemeRow("autumn", in: app)
        scrollTo(autumn, in: app)
        autumn.tap()
        XCTAssertTrue(autumn.isSelected)
        capture(app, "appearance-dark-autumn")
        app.terminate()
        app = launchApp(resetState: false)
        openAppearance(in: app)
        XCTAssertTrue(app.segmentedControls["appearance.display"].buttons["Dark"].isSelected)
        XCTAssertTrue(appThemeRow("autumn", in: app).isSelected)
        XCTAssertNotEqual(dark, pagePixel(in: app), "Autumn changes the page color as well as the habit swatches.")
        app.segmentedControls["appearance.display"].buttons["Light"].tap()
        capture(app, "appearance-light-autumn")
        app.segmentedControls["appearance.display"].buttons["System"].tap()
        XCTAssertTrue(app.segmentedControls["appearance.display"].buttons["System"].isSelected)
    }

    @MainActor
    private func pagePixel(in app: XCUIApplication) -> Data? {
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let image = app.screenshot().image
        guard let cg = image.cgImage,
              let pixel = cg.cropping(to: CGRect(x: image.scale * 4, y: CGFloat(cg.height) / 2, width: 1, height: 1))
        else { return nil }
        return pixel.dataProvider?.data as Data?
    }

    /// Every app palette should be selectable and repaint the visible page.
    @MainActor
    func testEveryPaletteIsSelectableInPersonalEdition() {
        let app = launchApp(seedProduction: true, seedForScreenshots: true)
        openAppearance(in: app)
        var paintedPages = Set<Data>()
        for theme in ["muted", "autumn", "monochromeSage", "kado"] {
            let row = appThemeRow(theme, in: app)
            scrollTo(row, in: app)
            scrollClearOfTabBar(row, in: app)
            row.tap()
            let selected = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: row)
            wait(for: [selected], timeout: 5)
            let pixels = pagePixel(in: app)
            XCTAssertNotNil(pixels)
            if let pixels { paintedPages.insert(pixels) }
            capture(app, "palette-page-\(theme)")
            tapTab(.overview, in: app)
            capture(app, "palette-overview-\(theme)")
            tapTab(.settings, in: app)
        }
        XCTAssertEqual(paintedPages.count, 4, "Every palette must visibly recolor the page.")
        XCTAssertFalse(themeRow("classic", in: app).exists)
        XCTAssertFalse(themeRow("vivid", in: app).exists)
        XCTAssertFalse(app.buttons["appearance.surface.solid"].exists)
        capture(app, "habit-theme-all-palettes-available")
    }
}

/// Photographs the alternate palettes for the PR record: Today,
/// Overview and the medium widget, in whichever appearance the
/// simulator is in — `simctl ui <udid> appearance dark` between two
/// runs gives both. Asserts only that each screen was reached, so
/// `make e2e` skips it, as it does `ScreenshotTests`.
final class HabitPaletteCaptureTests: TendelmUITestCase {

    private let alternateThemes = ["muted", "autumn", "monochromeSage"]

    @MainActor
    func testCaptureEveryPaidPalette() {
        for theme in alternateThemes {
            let app = launchApp(
                seedProduction: true, seedForScreenshots: true,
                supporter: true, habitTheme: theme
            )
            waitForTodayRows(in: app)
            capture(app, "palette-\(theme)-today")
            tapTab(.overview, in: app)
            Thread.sleep(forTimeInterval: 1.0)
            capture(app, "palette-\(theme)-overview")
            app.terminate()

            let gallery = launchApp(
                seedProduction: true, seedForScreenshots: true, widgetGallery: true,
                supporter: true, habitTheme: theme
            )
            let medium = gallery.otherElements[AccessibilityID.Screenshot.widgetMedium]
            XCTAssertTrue(medium.waitForExistence(timeout: 30), "No widget gallery for \(theme).")
            Thread.sleep(forTimeInterval: 1.0)
            let attachment = XCTAttachment(screenshot: medium.screenshot())
            attachment.name = "palette-\(theme)-widget"
            attachment.lifetime = .keepAlways
            add(attachment)
            gallery.terminate()
        }
    }
}
