import XCTest

final class SettingsPresentationUITests: TendelmUITestCase {
    @MainActor
    func testAboutShowsReleaseVersionAndBuild() throws {
        let app = launchApp()
        openSettingsPage("settings.about", in: app)
        XCTAssertTrue(app.navigationBars["About Tendelm"].waitForExistence(timeout: 5))

        // All targets share the release numbers. Read the test bundle independently
        // so the expected values follow future builds without hard-coded fixtures.
        let release = Bundle(for: SettingsPresentationUITests.self)
        let fields = [("about.version", "Version", "CFBundleShortVersionString"),
                      ("about.build", "Build", "CFBundleVersion")]
        for (identifier, label, key) in fields {
            let expected = try XCTUnwrap(release.object(forInfoDictionaryKey: key) as? String)
            let row = app.descendants(matching: .any)[identifier].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertEqual(row.label, label)
            XCTAssertEqual(row.value as? String, expected)
        }
        capture(app, "about-version-and-build")
    }

    @MainActor
    func testCancelingBackupSharePreservesLastExport() {
        let app = launchApp()
        openImportSettings(in: app)

        let export = app.buttons["backup.export"]
        scrollTo(export, in: app)
        let lastExport = app.staticTexts["backup.lastExport"]
        let previousStatus = lastExport.exists ? lastExport.label : nil
        export.tap()
        let json = app.buttons["JSON"]
        XCTAssertTrue(json.waitForExistence(timeout: 5))
        json.tap()

        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Cancel"])).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), app.debugDescription)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: export)
        wait(for: [ready], timeout: 5)
        XCTAssertEqual(lastExport.exists ? lastExport.label : nil, previousStatus)
    }

    @MainActor
    func testAppearanceChoicesPreserveNavigationAndPersist() {
        var app = launchApp(seedProduction: true)
        tapTab(.settings, in: app)
        capture(app, "settings-kit-overview")
        openSettingsPage(AccessibilityID.Settings.appearanceRow, in: app)
        let muted = app.buttons[AccessibilityID.Settings.habitThemeRow("muted")].firstMatch
        scrollTo(muted, in: app)
        muted.tap()
        XCTAssertTrue(muted.isSelected)
        XCTAssertTrue(app.navigationBars["Appearance"].exists)
        capture(app, "settings-muted")
        tapTab(.today, in: app)
        waitForTodayRows(in: app)
        capture(app, "today-muted")
        tapTab(.settings, in: app)
        XCTAssertTrue(app.navigationBars["Appearance"].exists, "Palette changes must keep the navigation stack.")
        XCTAssertTrue(muted.isSelected)
        let sage = app.buttons[AccessibilityID.Settings.habitThemeRow("monochromeSage")].firstMatch
        scrollTo(sage, in: app)
        sage.tap()
        XCTAssertFalse(app.buttons["appearance.surface.solid"].exists)
        capture(app, "settings-sage")
        app.terminate()
        app = launchApp(resetState: false)
        openSettingsPage(AccessibilityID.Settings.appearanceRow, in: app)
        let savedSage = app.buttons[AccessibilityID.Settings.habitThemeRow("monochromeSage")].firstMatch
        scrollTo(savedSage, in: app)
        XCTAssertTrue(savedSage.isSelected)
        goBack(in: app)
        XCTAssertTrue(app.navigationBars["Settings"].exists)
        openSettingsPage("settings.importExport", in: app)
        XCTAssertTrue(app.buttons["backup.paste"].exists)
        capture(app, "settings-kit-import")
    }

    @MainActor
    func testRetiredPaletteOpensAsTendelmWithoutExtraChoices() {
        let app = launchApp(habitTheme: "vivid")
        openSettingsPage(AccessibilityID.Settings.appearanceRow, in: app)
        let tendelm = app.buttons[AccessibilityID.Settings.habitThemeRow("kado")].firstMatch
        scrollTo(tendelm, in: app)
        XCTAssertTrue(tendelm.isSelected)
        XCTAssertFalse(app.buttons[AccessibilityID.Settings.habitThemeRow("vivid")].exists)
        XCTAssertFalse(app.buttons[AccessibilityID.Settings.habitThemeRow("classic")].exists)
    }
}
