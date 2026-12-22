//
//  AIGoodbyeYourDataTests.swift
//  AIGoodbyeUITests
//
//  The "Your data" screen in the running app: it is reachable from
//  Settings, iCloud sync is off and says why it cannot be turned on where
//  there is no iCloud account, a backup needs a passphrase typed twice and
//  is written, and nothing is deleted without being asked.
//
//  With AIG_YOUR_DATA_SHOTS=<folder> (TEST_RUNNER_AIG_YOUR_DATA_SHOTS on
//  the command line) every step is also saved as a picture in that folder.
//  With AIG_YOUR_DATA_BACKUP=<file> a backup made by the unit tests is
//  restored through the screen into the app's real stores.
//

import XCTest

final class AIGoodbyeYourDataTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testYourDataScreen() throws {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        // AIG_CONTENT_SIZE=UICTContentSizeCategoryAccessibilityXL (and the
        // like) runs the screen at that text size.
        if let size = ProcessInfo.processInfo.environment["AIG_CONTENT_SIZE"], !size.isEmpty {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        app.launch()
        acceptTermsIfNeeded(app)
        openYourData(app)
        snap(app, "01-your-data")

        // At a large text size the rows are several screens apart; there
        // the run is for looking at: every part of the screen and of the
        // backup sheet, as pictures.
        if app.launchArguments.contains("-UIPreferredContentSizeCategoryName") {
            for page in 2...7 {
                app.swipeUp()
                snap(app, "01-your-data-page-\(page)")
            }
            for _ in 0..<8 { app.swipeDown() }
            let backUp = app.buttons["Back Up Now"]
            XCTAssertTrue(backUp.waitForExistence(timeout: 5))
            backUp.tap()
            XCTAssertTrue(app.navigationBars["Backup"].waitForExistence(timeout: 5))
            snap(app, "05-backup-sheet")
            for page in 2...4 {
                app.swipeUp()
                snap(app, "05-backup-sheet-page-\(page)")
            }
            return
        }

        // Sync is off, and without an iCloud account it says why.
        let toggle = app.switches["iCloud Sync"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0", "iCloud sync must be off unless the user turned it on")
        let explanation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'sync can' AND label CONTAINS 'be turned on'")).firstMatch
        if explanation.waitForExistence(timeout: 3) {
            XCTAssertFalse(toggle.isEnabled, "the switch must not offer what cannot work")
        }
        XCTAssertTrue(app.buttons["Back Up Now"].exists)
        XCTAssertTrue(app.buttons["Restore from a Backup"].exists)

        // Storage per kind, further down.
        app.swipeUp()
        snap(app, "02-your-data-storage")
        XCTAssertTrue(app.staticTexts["Storage on This Device"].waitForExistence(timeout: 3)
                      || app.staticTexts["STORAGE ON THIS DEVICE"].exists)
        app.swipeUp()
        snap(app, "03-your-data-delete")

        // Delete everything asks first, and Cancel deletes nothing.
        // Deleting the chats alone is here too, above it (it was on the
        // Settings list, as "Clear All Conversations").
        XCTAssertTrue(app.buttons["Delete All Chats"].firstMatch.waitForExistence(timeout: 3))
        let delete = app.buttons["Delete Everything"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        XCTAssertTrue(app.staticTexts["Delete Everything?"].waitForExistence(timeout: 3))
        snap(app, "04-delete-confirmation")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists { cancel.tap() } else { app.tap() }

        // A backup: the passphrase has to be long enough and typed twice.
        app.swipeDown()
        app.swipeDown()
        app.buttons["Back Up Now"].tap()
        let create = app.buttons["Create Backup"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled)
        snap(app, "05-backup-sheet")
        let first = app.secureTextFields["Passphrase"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        first.tap()
        first.typeText("kurz")
        XCTAssertTrue(app.staticTexts["Use a passphrase of at least 8 characters."].waitForExistence(timeout: 3))
        snap(app, "06-backup-passphrase-too-short")
        first.typeText(" und lang genug")
        let second = app.secureTextFields["Repeat the passphrase"]
        second.tap()
        second.typeText("kurz und lang genuk")
        XCTAssertTrue(app.staticTexts["The two passphrases are not the same."].waitForExistence(timeout: 3))
        second.typeText(XCUIKeyboardKey.delete.rawValue + "g")
        XCTAssertTrue(app.staticTexts["The two passphrases are not the same."].waitForNonExistence(timeout: 3))
        // The button is a row of the form under the fields, behind the
        // keyboard while typing: scrolling to it puts the keyboard away.
        app.swipeUp()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertTrue(create.isEnabled)
        snap(app, "07-backup-ready")

        // Written, then the system asks where to save it.
        create.tap()
        let save = app.buttons["Save"].firstMatch
        let move = app.buttons["Move"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 30) || move.exists,
                      "the backup should be written and the save dialog shown")
        sleep(1)
        snap(app, "08-backup-save-dialog")
        (save.exists ? save : move).tap()
        // A backup of the same name from an earlier run of this test.
        let replace = app.buttons["Replace"].firstMatch
        if replace.waitForExistence(timeout: 3) { replace.tap() }
        XCTAssertTrue(app.staticTexts["Backup saved."].waitForExistence(timeout: 20))
        snap(app, "09-backup-saved")
        app.buttons["Close"].firstMatch.tap()
        // The screen now says when the last backup was made: one line,
        // read as one ("Last backup, 22 Dec 2026 at 09:41").
        let lastBackup = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Last backup'")).firstMatch
        XCTAssertTrue(lastBackup.waitForExistence(timeout: 5))
        let never = NSPredicate(format: "NOT (label CONTAINS 'Never')")
        expectation(for: never, evaluatedWith: lastBackup)
        waitForExpectations(timeout: 5)
        snap(app, "09b-your-data-after-backup")
    }

    /// The whole of sync on this device, with a plain folder standing in
    /// for iCloud (AIG_YOUR_DATA_SYNC_FOLDER): switched on, everything is
    /// sealed and written to the folder.
    @MainActor
    func testSyncThroughAFolderIsSwitchedOnAndUploads() throws {
        guard let folder = ProcessInfo.processInfo.environment["AIG_YOUR_DATA_SYNC_FOLDER"], !folder.isEmpty else {
            throw XCTSkip("needs a folder to sync through (AIG_YOUR_DATA_SYNC_FOLDER)")
        }
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_SYNC_FOLDER"] = folder
        app.launch()
        acceptTermsIfNeeded(app)
        openYourData(app)

        let toggle = app.switches["iCloud Sync"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.isEnabled)
        if toggle.value as? String == "0" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        let upToDate = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Up to date'")).firstMatch
        XCTAssertTrue(upToDate.waitForExistence(timeout: 90), "the first sync should finish")
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.buttons["Sync Now"].exists)
        snap(app, "20-sync-on")
    }

    /// After another device wrote to the folder: its chat shows up here.
    /// Then sync is switched off, and everything is still here.
    @MainActor
    func testSyncThroughAFolderBringsAnotherDevicesChat() throws {
        guard let folder = ProcessInfo.processInfo.environment["AIG_YOUR_DATA_SYNC_FOLDER"], !folder.isEmpty else {
            throw XCTSkip("needs a folder to sync through (AIG_YOUR_DATA_SYNC_FOLDER)")
        }
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_SYNC_FOLDER"] = folder
        app.launch()
        acceptTermsIfNeeded(app)
        openYourData(app)

        let toggle = app.switches["iCloud Sync"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1", "sync should still be on after a relaunch")
        let syncNow = app.buttons["Sync Now"]
        XCTAssertTrue(syncNow.waitForExistence(timeout: 5))
        syncNow.tap()
        let upToDate = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Up to date'")).firstMatch
        XCTAssertTrue(upToDate.waitForExistence(timeout: 90))
        snap(app, "21-sync-after-the-other-device")

        // Off, keeping the copy.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Turn off iCloud sync?"].waitForExistence(timeout: 5))
        snap(app, "22-sync-turn-off")
        app.buttons["Keep the copy in iCloud"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Sync Now"].waitForNonExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")

        // The other device's chat is in the list, next to what was here.
        app.terminate()
        app.launchEnvironment["AIG_SYNC_FOLDER"] = ""
        app.launch()
        let menu = app.buttons["Conversations menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        if !app.buttons["Settings"].firstMatch.isHittable { menu.tap() }
        let theirs = app.staticTexts["Gruß aus Konstanz"].firstMatch
        XCTAssertTrue(theirs.waitForExistence(timeout: 5)
                      || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Gruß aus Konstanz'")).firstMatch.exists,
                      "the chat written on the other device should be listed")
        XCTAssertTrue(app.staticTexts["Reise an den Bodensee"].firstMatch.exists
                      || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Reise an den Bodensee'")).firstMatch.exists)
        snap(app, "23-the-other-devices-chat")
    }

    /// Restores a backup made by the unit tests through the screen, into
    /// the app's real stores, and finds its chat in the conversation list.
    @MainActor
    func testRestoringABackupBringsItsChatsIntoTheApp() throws {
        guard let file = ProcessInfo.processInfo.environment["AIG_YOUR_DATA_BACKUP"], !file.isEmpty else {
            throw XCTSkip("needs a backup file (AIG_YOUR_DATA_BACKUP)")
        }
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_RESTORE_FILE"] = file
        app.launch()
        acceptTermsIfNeeded(app)
        openYourData(app)

        let field = app.secureTextFields["Passphrase"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the restore sheet should open on the given file")
        snap(app, "10-restore-passphrase")

        // A wrong passphrase is told as that.
        field.tap()
        field.typeText("Hafen mit Loewe 1857")
        app.buttons["Open Backup"].tap()
        XCTAssertTrue(app.staticTexts["That passphrase doesn't open this backup. Check for typos and try again."].waitForExistence(timeout: 20))
        snap(app, "11-restore-wrong-passphrase")

        field.tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + "6")
        app.buttons["Open Backup"].tap()
        XCTAssertTrue(app.staticTexts["In this backup"].waitForExistence(timeout: 30)
                      || app.staticTexts["IN THIS BACKUP"].exists)
        snap(app, "12-restore-contents")
        app.swipeUp()
        snap(app, "13-restore-choices")

        let merge = app.buttons["Merge with What Is Here"]
        XCTAssertTrue(merge.waitForExistence(timeout: 5))
        merge.tap()
        XCTAssertTrue(app.staticTexts["Restore finished."].waitForExistence(timeout: 60))
        snap(app, "14-restore-finished")
        app.buttons["Close"].firstMatch.tap()

        // A second time: everything is already there.
        app.terminate()
        app.launch()
        openYourData(app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Hafen mit Loewe 1856")
        app.buttons["Open Backup"].tap()
        XCTAssertTrue(merge.waitForExistence(timeout: 30) || { app.swipeUp(); return merge.waitForExistence(timeout: 5) }())
        if !merge.isHittable { app.swipeUp() }
        merge.tap()
        XCTAssertTrue(app.staticTexts["Restore finished."].waitForExistence(timeout: 60))
        let added = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Added'")).firstMatch
        XCTAssertTrue(added.exists)
        XCTAssertTrue(added.label.hasSuffix("0"), "a second merge must add nothing, got: \(added.label)")
        snap(app, "15-restore-second-time")
        app.buttons["Close"].firstMatch.tap()

        // The restored project and its chat are in the conversation list.
        app.terminate()
        app.launchEnvironment["AIG_RESTORE_FILE"] = ""
        app.launch()
        let menu = app.buttons["Conversations menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        if !app.buttons["Settings"].firstMatch.isHittable { menu.tap() }
        let project = app.staticTexts["Reise an den Bodensee"].firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 5) || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Reise an den Bodensee'")).firstMatch.exists,
                      "the restored project should be listed")
        snap(app, "16-restored-in-the-list")
    }

    // MARK: - Helpers

    @MainActor
    private func openYourData(_ app: XCUIApplication) {
        let menu = app.buttons["Conversations menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the chat screen should show")
        let settings = app.buttons["Settings"].firstMatch
        if !(settings.exists && settings.isHittable) { menu.tap() }
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.buttons["settings-model"].waitForExistence(timeout: 5), "Settings should open")
        let row = app.buttons["settings-your-data"].firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.exists, "Settings should have a Your Data row")
        row.tap()
        XCTAssertTrue(app.navigationBars["Your Data"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func acceptTermsIfNeeded(_ app: XCUIApplication) {
        let agree = app.buttons["Agree and Continue"]
        if agree.waitForExistence(timeout: 4) { agree.tap() }
        if app.navigationBars["Set Up"].waitForExistence(timeout: 4) {
            for label in ["Not Now", "Close"] where app.buttons[label].firstMatch.exists {
                app.buttons[label].firstMatch.tap()
                break
            }
            _ = app.navigationBars["Set Up"].waitForNonExistence(timeout: 5)
        }
    }

    /// Attach a screenshot, and save it as a file when a folder was named.
    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["AIG_YOUR_DATA_SHOTS"], !folder.isEmpty else { return }
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: url.appendingPathComponent(name + ".png"))
    }
}
