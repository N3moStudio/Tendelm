import XCTest

/// Import tests cross the real local Files provider. The fixture screen only exports the inputs.
final class NativeFilesImportUITests: TendelmUITestCase {
    private let pickerBar = "FullDocumentManagerViewControllerNavigationBar"
    private let browseBar = "DOC.browsingModeTabBar"

    @MainActor
    func testBackupFromFilesReviewsPersistsAndRejectsMalformedInput() {
        let fixtures = launchFixtureExporter()
        let backup = exportFixture("backup", in: fixtures)
        let malformed = exportFixture("malformed", in: fixtures)
        fixtures.terminate()

        var app = launchApp()
        openImportSettings(in: app)
        let choose = app.buttons["backup.importFile"]
        scrollTo(choose, in: app)
        let confirm = app.buttons["backup.review.confirm"]
        importFixture(backup, with: choose, in: app, until: confirm)
        XCTAssertTrue(app.navigationBars["Review backup"].exists)
        capture(app, "files-backup-review")
        confirm.tap()
        dismissAlert("Import complete", in: app)

        app.terminate()
        app = launchApp(resetState: false)
        tapTab(.timeSince, in: app)
        XCTAssertTrue(app.staticTexts["Files backup tracker"].waitForExistence(timeout: 10))

        openImportSettings(in: app)
        let reopenedChoose = app.buttons["backup.importFile"]
        scrollTo(reopenedChoose, in: app)
        cancelPicker(openedWith: reopenedChoose, in: app)
        XCTAssertFalse(app.buttons["backup.review.confirm"].exists)

        let rejection = app.alerts["Not a Tendelm backup"]
        importFixture(malformed, with: reopenedChoose, in: app, until: rejection)
        capture(app, "files-backup-malformed")
        dismissAlert("Not a Tendelm backup", in: app)
        XCTAssertFalse(app.buttons["backup.review.confirm"].exists)

        tapTab(.timeSince, in: app)
        XCTAssertTrue(app.staticTexts["Files backup tracker"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testHistoryFromFilesCancelsReopensRejectsOversizeAndPersists() {
        let fixtures = launchFixtureExporter()
        let history = exportFixture("history", in: fixtures)
        let oversized = exportFixture("oversized", in: fixtures)
        fixtures.terminate()

        var app = launchApp()
        openHistory(in: app)
        let choose = app.buttons["externalImport.choose"]
        cancelPicker(openedWith: choose, in: app)

        let rejection = app.alerts["Couldn't import"]
        importFixture(oversized, with: choose, in: app, until: rejection)
        XCTAssertTrue(rejection.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "up to 8 MB")).firstMatch.exists)
        capture(app, "files-history-oversized")
        dismissAlert("Couldn't import", in: app)
        XCTAssertFalse(app.buttons["externalImport.confirm"].exists)

        let preview = historyPreview(in: app)
        importFixture(history, with: choose, in: app, until: preview)
        let confirm = app.buttons["externalImport.confirm"]
        scrollTo(confirm, in: app)
        capture(app, "files-history-review")
        confirm.tap()
        dismissAlert("History imported", in: app)

        app.terminate()
        app = launchApp(resetState: false)
        openHistory(in: app)
        importFixture(history, with: app.buttons["externalImport.choose"], in: app, until: historyPreview(in: app))
        let alreadyImported = app.staticTexts["This history is already in Tendelm."]
        scrollTo(alreadyImported, in: app)
        XCTAssertFalse(app.buttons["externalImport.confirm"].exists)
    }

    @MainActor
    private func launchFixtureExporter() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestRun", "-uiTestExportFilesFixtures",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()

        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.activate()
        let browse = files.tabBars[browseBar].buttons["Browse"]
        XCTAssertTrue(browse.waitForExistence(timeout: 60), "Files did not finish launching")
        browse.tap()
        browse.tap()
        let local = localStorageName(in: files)
        openLocalLocation(named: local, in: files)
        XCTAssertTrue(localStorageTitle(named: local, in: files.navigationBars.firstMatch).waitForExistence(timeout: 30))
        app.activate()
        XCTAssertTrue(app.buttons["nativeFiles.export.backup"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor
    private func exportFixture(_ name: String, in app: XCUIApplication) -> String {
        app.buttons["nativeFiles.export.\(name)"].tap()
        openLocalStorage(in: app)

        let navigation = app.navigationBars[pickerBar]
        let save = navigation.buttons.matching(NSPredicate(format: "label IN %@", ["Export", "Save", "Copy"])).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), app.debugDescription)
        save.tap()

        let status = app.staticTexts["nativeFiles.exported"]
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        let filename = status.label
        XCTAssertTrue(filename.hasPrefix("QA-\(name)-"))
        XCTAssertTrue((filename as NSString).pathExtension.isEmpty, "Expected a format without a recognized extension")
        return filename
    }

    @MainActor
    private func openHistory(in app: XCUIApplication) {
        openImportSettings(in: app)
        let entry = app.buttons["externalImport.open"]
        scrollTo(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.buttons["externalImport.choose"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func historyPreview(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "externalImport.newDays").firstMatch
    }

    @MainActor
    private func cancelPicker(openedWith choose: XCUIElement, in app: XCUIApplication) {
        choose.tap()
        let navigation = app.navigationBars[pickerBar]
        let cancel = navigation.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 25), app.debugDescription)
        cancel.tap()
        XCTAssertTrue(navigation.waitForNonExistence(timeout: 10))
        XCTAssertTrue(choose.isEnabled)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    private func importFixture(_ filename: String, with choose: XCUIElement, in app: XCUIApplication, until result: XCUIElement) {
        XCTAssertTrue(choose.isHittable)
        choose.tap()
        openLocalStorage(in: app)
        let stem = (filename as NSString).deletingPathExtension
        let file = app.cells.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR label == %@ OR label BEGINSWITH %@",
            filename, "\(filename),", stem, "\(stem),")).firstMatch
        if !file.waitForExistence(timeout: 5) || !file.isHittable {
            scrollTo(file, in: app)
        }
        XCTAssertTrue(file.isEnabled, "\(filename) is disabled in Files")

        let thumbnail = file.images.firstMatch
        if thumbnail.exists && thumbnail.isHittable {
            thumbnail.tap()
        } else {
            file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        }

        // Some Files versions immediately deliver the URL, while others require Open.
        let open = app.navigationBars[pickerBar].buttons["Open"].firstMatch
        let next = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            result.exists || (open.exists && open.isEnabled)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [next], timeout: 25), .completed, app.debugDescription)
        if !result.exists { open.tap() }
        XCTAssertTrue(result.waitForExistence(timeout: 25), app.debugDescription)
    }

    @MainActor
    private func openLocalStorage(in app: XCUIApplication) {
        let navigation = app.navigationBars[pickerBar]
        XCTAssertTrue(navigation.waitForExistence(timeout: 25), "Native Files did not finish presenting")
        let name = localStorageName(in: app)
        let title = localStorageTitle(named: name, in: navigation)
        if title.waitForExistence(timeout: 3) { return }

        let back = navigation.buttons["BackButton"].firstMatch
        if back.exists && back.isHittable && back.label == name {
            back.tap()
            if title.waitForExistence(timeout: 3) { return }
        }

        let browse = app.tabBars[browseBar].buttons["Browse"]
        if browse.exists && browse.isHittable {
            browse.tap()
            browse.tap()
        } else if back.exists && back.isHittable {
            back.tap()
        }
        openLocalLocation(named: name, in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 20), "Files did not open \(name)")
    }

    @MainActor
    private func localStorageName(in app: XCUIApplication) -> String {
        app.frame.width > 600 ? "On My iPad" : "On My iPhone"
    }

    @MainActor
    private func localStorageTitle(named name: String, in navigation: XCUIElement) -> XCUIElement {
        navigation.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier != 'BackButton' AND (label == %@ OR label BEGINSWITH %@)", name, "\(name),"))
            .firstMatch
    }

    @MainActor
    private func openLocalLocation(named name: String, in app: XCUIApplication) {
        let location = app.staticTexts[name].firstMatch
        XCTAssertTrue(location.waitForExistence(timeout: 25), app.debugDescription)
        let row = app.cells.containing(.staticText, identifier: name).firstMatch
        if row.exists && row.isHittable { row.tap() } else { location.tap() }
    }

    @MainActor
    private func dismissAlert(_ title: String, in app: XCUIApplication) {
        let alert = app.alerts[title]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), app.debugDescription)
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
    }
}
