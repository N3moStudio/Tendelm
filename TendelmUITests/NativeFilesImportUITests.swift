import XCTest

/// Import tests cross the real local Files provider via Tendelm's embedded system picker.
final class NativeFilesImportUITests: TendelmUITestCase {
    private let pickerBar = "FullDocumentManagerViewControllerNavigationBar"
    private let browseBar = "DOC.browsingModeTabBar"

    @MainActor
    func testBackupFromFilesReviewsPersistsAndRejectsMalformedInput() {
        let folder = fixtureFolder()
        var app = launchApp(nativeFilesFixtureFolder: folder)
        openImportSettings(in: app)
        let choose = app.buttons["backup.importFile"]
        scrollTo(choose, in: app)
        let confirm = app.buttons["backup.review.confirm"]
        importFixture(fixtureFilename("backup", in: folder), from: folder, with: choose, in: app, until: confirm)
        XCTAssertTrue(app.navigationBars["Review backup"].exists)
        capture(app, "files-backup-review")
        confirm.tap()
        dismissAlert("Import complete", in: app)

        app.terminate()
        app = launchApp(resetState: false, nativeFilesFixtureFolder: folder)
        tapTab(.timeSince, in: app)
        XCTAssertTrue(app.staticTexts["Files backup tracker"].waitForExistence(timeout: 10))

        openImportSettings(in: app)
        let reopenedChoose = app.buttons["backup.importFile"]
        scrollTo(reopenedChoose, in: app)
        cancelPicker(openedWith: reopenedChoose, in: app)
        XCTAssertFalse(app.buttons["backup.review.confirm"].exists)

        let rejection = app.alerts["Not a Tendelm backup"].firstMatch
        importFixture(fixtureFilename("malformed", in: folder), from: folder, with: reopenedChoose, in: app, until: rejection)
        capture(app, "files-backup-malformed")
        dismissAlert("Not a Tendelm backup", in: app)
        XCTAssertFalse(app.buttons["backup.review.confirm"].exists)

        tapTab(.timeSince, in: app)
        XCTAssertTrue(app.staticTexts["Files backup tracker"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testHistoryFromFilesCancelsReopensRejectsOversizeAndPersists() {
        let folder = fixtureFolder()
        var app = launchApp(nativeFilesFixtureFolder: folder)
        openHistory(in: app)
        let choose = app.buttons["externalImport.choose"]
        cancelPicker(openedWith: choose, in: app)

        let rejection = app.alerts["Couldn't import"].firstMatch
        importFixture(fixtureFilename("oversized", in: folder), from: folder, with: choose, in: app, until: rejection)
        XCTAssertTrue(rejection.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "up to 8 MB")).firstMatch.exists)
        capture(app, "files-history-oversized")
        dismissAlert("Couldn't import", in: app)
        XCTAssertFalse(app.buttons["externalImport.confirm"].exists)

        let preview = historyPreview(in: app)
        importFixture(fixtureFilename("history", in: folder), from: folder, with: choose, in: app, until: preview)
        let confirm = app.buttons["externalImport.confirm"]
        scrollTo(confirm, in: app)
        capture(app, "files-history-review")
        confirm.tap()
        dismissAlert("History imported", in: app)

        app.terminate()
        app = launchApp(resetState: false, nativeFilesFixtureFolder: folder)
        openHistory(in: app)
        importFixture(fixtureFilename("history", in: folder), from: folder, with: app.buttons["externalImport.choose"], in: app, until: historyPreview(in: app))
        let alreadyImported = app.staticTexts["This history is already in Tendelm."]
        scrollTo(alreadyImported, in: app)
        XCTAssertFalse(app.buttons["externalImport.confirm"].exists)
    }

    private func fixtureFolder() -> String {
        "QA-Files-\(UUID().uuidString.prefix(8))"
    }

    private func fixtureFilename(_ name: String, in folder: String) -> String {
        "QA-\(name)-\(folder.suffix(8))"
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
        // The iPad picker puts Cancel in its sidebar, separate from the file content.
        let cancel = app.navigationBars.matching(NSPredicate(
            format: "identifier IN %@", [pickerBar, "DOCSidebarView"]
        )).buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 25), app.debugDescription)
        cancel.tap()
        XCTAssertTrue(navigation.waitForNonExistence(timeout: 10))
        XCTAssertTrue(choose.isEnabled)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    private func importFixture(_ filename: String, from folder: String, with choose: XCUIElement,
                               in app: XCUIApplication, until result: XCUIElement) {
        XCTAssertTrue(choose.isHittable)
        choose.tap()
        let navigation = app.navigationBars[pickerBar]
        XCTAssertTrue(navigation.waitForExistence(timeout: 25), "Native Files did not finish presenting. \(app.debugDescription)")
        let file = filesCell(filename, in: app)
        if !file.waitForExistence(timeout: 12) {
            openFixtureFolder(folder, in: app)
        }
        if !file.waitForExistence(timeout: 10) || !file.isHittable {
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
        let open = app.navigationBars.matching(NSPredicate(
            format: "identifier IN %@", [pickerBar, "DOCSidebarView"]
        )).buttons["Open"].firstMatch
        // Keep XCTest's accessibility queries on the UI test's main actor.
        let deadline = ProcessInfo.processInfo.systemUptime + 45
        repeat {
            if result.waitForExistence(timeout: 1) { return }
            if open.exists && open.isEnabled {
                open.tap()
                XCTAssertTrue(result.waitForExistence(timeout: 45), app.debugDescription)
                return
            }
        } while ProcessInfo.processInfo.systemUptime < deadline
        XCTFail("Files neither offered Open nor produced the expected result. \(app.debugDescription)")
    }

    @MainActor
    private func filesCell(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.cells.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, "\(name),")).firstMatch
    }

    @MainActor
    private func openFixtureFolder(_ folder: String, in app: XCUIApplication) {
        let directory = filesCell(folder, in: app)
        if !directory.isHittable {
            let tendelm = filesCell("Tendelm", in: app)
            if !tendelm.isHittable { openLocalStorage(in: app) }
            XCTAssertTrue(tendelm.waitForExistence(timeout: 15), "Files cannot see Tendelm's simulator Documents folder. \(app.debugDescription)")
            tendelm.tap()
        }
        XCTAssertTrue(directory.waitForExistence(timeout: 15), app.debugDescription)
        directory.tap()
    }

    @MainActor
    private func openLocalStorage(in app: XCUIApplication) {
        let navigation = app.navigationBars[pickerBar]
        let name = app.frame.width > 600 ? "On My iPad" : "On My iPhone"
        let title = navigation.descendants(matching: .any).matching(NSPredicate(
            format: "identifier != 'BackButton' AND (label == %@ OR label BEGINSWITH %@)", name, "\(name),"
        )).firstMatch
        let location = app.staticTexts[name].firstMatch
        let browseTab = app.tabBars[browseBar].buttons["Browse"]
        let locationRow = app.cells["DOC.sidebar.item.\(name)"].firstMatch

        for attempt in 0..<5 {
            if title.exists || filesCell("Tendelm", in: app).exists { return }
            if locationRow.isHittable {
                locationRow.tap()
                return
            }
            if location.isHittable {
                location.tap()
                return
            }
            if attempt == 0 && browseTab.isHittable {
                browseTab.tap()
                if !locationRow.waitForExistence(timeout: 12) && browseTab.isHittable {
                    browseTab.tap()
                }
            } else if navigation.buttons["BackButton"].firstMatch.isHittable {
                navigation.buttons["BackButton"].firstMatch.tap()
            } else {
                let sidebar = app.buttons.matching(NSPredicate(
                    format: "label IN %@", ["Show Sidebar", "Browse"]
                )).firstMatch
                if sidebar.isHittable { sidebar.tap() }
            }
        }
        XCTFail("Files did not reach \(name). \(app.debugDescription)")
    }

    @MainActor
    private func dismissAlert(_ title: String, in app: XCUIApplication) {
        let alert = app.alerts[title].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), app.debugDescription)
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
    }
}
