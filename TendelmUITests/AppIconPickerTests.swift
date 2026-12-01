import XCTest

final class AppIconPickerTests: TendelmUITestCase {
    @MainActor
    func testPersonalAppearanceKeepsAlternateIconsAndPurchaseControlsHidden() {
        let app = launchApp()
        openSettingsPage(AccessibilityID.Settings.appearanceRow, in: app)
        XCTAssertTrue(app.segmentedControls["appearance.display"].waitForExistence(timeout: 5))

        let sage = app.buttons[AccessibilityID.Settings.habitThemeRow("monochromeSage")].firstMatch
        scrollTo(sage, in: app)
        XCTAssertFalse(app.staticTexts["App icon"].exists)
        for icon in ["kado", "ura", "sakura", "momiji", "yuyake", "umi", "hotaru", "fuji"] {
            XCTAssertFalse(app.descendants(matching: .any)
                .matching(identifier: AccessibilityID.Settings.appIconRow(icon)).firstMatch.exists)
        }
        XCTAssertFalse(app.buttons[AccessibilityID.SupporterPack.restoreButton].exists)
    }
}
