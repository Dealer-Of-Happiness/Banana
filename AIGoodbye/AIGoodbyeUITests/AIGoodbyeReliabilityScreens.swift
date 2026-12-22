//
//  AIGoodbyeReliabilityScreens.swift
//  AIGoodbyeUITests
//
//  The screens of the 4.0 reliability work, walked the way a new user
//  meets them: the first run that asks what the app is for and answers
//  with one model, the Privacy Center with its headline, its record and
//  the online lookup switch, the storage screen, the model picker and the
//  legal text.
//
//  Set AIG_REPORT_DIR (TEST_RUNNER_AIG_REPORT_DIR=/tmp/aig/wt3-shots on the
//  xcodebuild command line) to have each screen written there as a PNG,
//  for looking at them one by one.
//

import XCTest

final class AIGoodbyeReliabilityScreens: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    private func launch(seenSetup: Bool, extra: [String: String] = [:], largeText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-hasAcceptedTerms", "YES", "-hasSeenSetup", seenSetup ? "YES" : "NO"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        // No Apple Intelligence: the path every device without it takes,
        // and the same on every Simulator.
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        for (key, value) in extra { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }

    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = app.windows.firstMatch.exists ? app.windows.firstMatch.screenshot() : app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["AIG_REPORT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// The first run asks what the app is for, then names one model with
    /// what it is good at, what not, its size and how long it takes.
    @MainActor
    func testFirstRunAsksWhatForAndSuggestsOneModel() throws {
        let app = launch(seenSetup: false)
        guard app.navigationBars["Set Up"].waitForExistence(timeout: 8) else {
            // A model is already on this Simulator, so the app has nothing
            // to set up. Nothing to check here then.
            throw XCTSkip("the setup sheet is not shown when a model is already installed")
        }
        XCTAssertTrue(app.staticTexts["What do you want to do?"].exists, "the first question")
        // Every purpose is a control VoiceOver can name.
        for goal in ["Chat and write", "Ask about documents", "Talk out loud", "Translate", "Record meetings", "Describe pictures"] {
            XCTAssertTrue(app.buttons[goal].exists, "goal button: \(goal)")
        }
        XCTAssertTrue(app.buttons["Not now"].exists)
        snap(app, "01-setup-goals")

        app.buttons["Ask about documents"].firstMatch.tap()
        app.buttons["Describe pictures"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Describe pictures"].firstMatch.isSelected, "a picked goal reads as selected")
        snap(app, "02-setup-goals-picked")

        app.buttons["Show my suggestion"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Our suggestion for this device"].waitForExistence(timeout: 3))
        let download = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download '")).firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 3), "the suggestion ends in one Download button")
        // The honest lines: what it is good at and what it is not.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Good at:'")).firstMatch.exists
                      || app.otherElements.matching(NSPredicate(format: "label CONTAINS 'Good at:'")).firstMatch.exists)
        snap(app, "03-setup-suggestion")

        // The other models are one tap away, and picking one brings it up.
        let others = app.buttons["Other models for this device"].firstMatch
        if others.exists {
            others.tap()
            sleep(1)
            snap(app, "04-setup-other-models")
        }

        // Back to the questions, and out without downloading anything.
        app.swipeUp()
        let change = app.buttons["Change what I want to do"].firstMatch
        if change.waitForExistence(timeout: 2), change.isHittable {
            change.tap()
            XCTAssertTrue(app.staticTexts["What do you want to do?"].waitForExistence(timeout: 3))
        }
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Set Up"].waitForNonExistence(timeout: 5))
    }

    /// The same first run at an accessibility text size: nothing clipped,
    /// every goal still reachable.
    @MainActor
    func testFirstRunAtLargeText() throws {
        let app = launch(seenSetup: false, largeText: true)
        guard app.navigationBars["Set Up"].waitForExistence(timeout: 8) else {
            throw XCTSkip("the setup sheet is not shown when a model is already installed")
        }
        snap(app, "05-setup-goals-large-text")
        let last = app.buttons["Describe pictures"].firstMatch
        if !(last.exists && last.isHittable) { app.swipeUp() }
        XCTAssertTrue(last.exists)
        let show = app.buttons["Show my suggestion"].firstMatch
        if !(show.exists && show.isHittable) { app.swipeUp() }
        XCTAssertTrue(show.waitForExistence(timeout: 3))
        show.tap()
        XCTAssertTrue(app.staticTexts["Our suggestion for this device"].waitForExistence(timeout: 3))
        snap(app, "06-setup-suggestion-large-text")
        app.buttons["Done"].firstMatch.tap()
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) -> Bool {
        if app.navigationBars["Set Up"].waitForExistence(timeout: 2) {
            app.buttons["Done"].firstMatch.tap()
            _ = app.navigationBars["Set Up"].waitForNonExistence(timeout: 5)
        }
        var settings = app.buttons["Settings"].firstMatch
        if !(settings.exists && settings.isHittable) {
            // Compact width: Settings is in the drawer.
            let menu = app.buttons["Conversations menu"].firstMatch
            if menu.waitForExistence(timeout: 5) { menu.tap() }
            settings = app.buttons["Settings"].firstMatch
        }
        guard settings.waitForExistence(timeout: 5), settings.isHittable else { return false }
        settings.tap()
        return app.buttons["Manage Storage"].waitForExistence(timeout: 5)
    }

    /// The Privacy Center: a headline made from the record, the record,
    /// the online lookup switch (off), and how to check it in iOS itself.
    @MainActor
    func testPrivacyCenterShowsTheRecordAndTheLookupSwitch() throws {
        let app = launch(seenSetup: true)
        XCTAssertTrue(openSettings(app), "Settings should open")
        snap(app, "10-settings")

        // Further down a lazy list: scroll until it is there to tap.
        let privacy = app.buttons["Privacy Center"].firstMatch
        for _ in 0..<8 where !(privacy.exists && privacy.isHittable) { app.swipeUp() }
        XCTAssertTrue(privacy.waitForExistence(timeout: 3))
        privacy.tap()
        XCTAssertTrue(app.navigationBars["Privacy Center"].waitForExistence(timeout: 5))
        snap(app, "11-privacy-center-top")

        // The headline is one of the sentences the record can support.
        let headline = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS 'left this device' OR label CONTAINS 'model downloads' OR label CONTAINS 'online lookup requests' OR label CONTAINS 'need a look'"
        )).firstMatch
        let combined = app.otherElements.matching(NSPredicate(
            format: "label CONTAINS 'left this device' OR label CONTAINS 'model downloads' OR label CONTAINS 'online lookup requests' OR label CONTAINS 'need a look'"
        )).firstMatch
        XCTAssertTrue(headline.exists || combined.exists, "a headline worked out from the record")

        // The switch is there, named, and off until the user turns it on.
        let lookup = app.switches["Online lookup"].firstMatch
        XCTAssertTrue(lookup.waitForExistence(timeout: 3), "the online lookup switch")
        let wasOn = (lookup.value as? String) == "1"
        if !wasOn {
            lookup.switches.firstMatch.exists ? lookup.switches.firstMatch.tap() : lookup.tap()
            XCTAssertEqual(lookup.value as? String, "1", "the switch turns on")
            snap(app, "12-privacy-center-lookup-on")
        }
        // Left as it was found: off.
        if (lookup.value as? String) == "1" {
            lookup.switches.firstMatch.exists ? lookup.switches.firstMatch.tap() : lookup.tap()
        }
        XCTAssertEqual(lookup.value as? String, "0", "the switch is off again")

        app.swipeUp()
        snap(app, "13-privacy-center-record")
        app.swipeUp()
        snap(app, "14-privacy-center-check")
        XCTAssertTrue(app.staticTexts["Apple's App Privacy Report"].exists
                      || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'App Privacy Report'")).firstMatch.exists,
                      "how to check it independently")
        app.swipeUp()
        snap(app, "15-privacy-center-data")
    }

    /// Storage, the model picker and the legal text: the honest line and
    /// the free wording are on screen.
    @MainActor
    func testStoragePickerAndLegalText() throws {
        let app = launch(seenSetup: true)
        XCTAssertTrue(openSettings(app), "Settings should open")

        app.buttons["Manage Storage"].tap()
        XCTAssertTrue(app.navigationBars["Manage Storage"].waitForExistence(timeout: 5))
        sleep(1)
        snap(app, "20-manage-storage")
        // The honest line of at least one size of model is on screen.
        let oneLine = NSPredicate(format: "label CONTAINS 'Takes its time' OR label CONTAINS 'Slow to start' OR label CONTAINS 'heavy on memory' OR label CONTAINS 'everyday helper' OR label CONTAINS 'Quick and light'")
        XCTAssertTrue(app.staticTexts.matching(oneLine).firstMatch.exists
                      || app.otherElements.matching(oneLine).firstMatch.exists,
                      "each model has its honest line")
        app.navigationBars["Manage Storage"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Manage Storage"].waitForNonExistence(timeout: 5), "back in Settings")

        // The answer-sounds switch sits with haptics.
        let sounds = app.switches["Answer sounds"].firstMatch
        for _ in 0..<6 where !sounds.exists { app.swipeUp() }
        XCTAssertTrue(sounds.exists, "the answer sounds switch")
        snap(app, "21-settings-feedback")

        let about = app.buttons["About & Legal"].firstMatch
        for _ in 0..<4 where !(about.exists && about.isHittable) { app.swipeUp() }
        if about.exists, about.isHittable {
            about.tap()
            sleep(1)
            snap(app, "22-about-legal-top")
            XCTAssertFalse(app.staticTexts["One-Time Purchase"].exists, "the paid wording is gone")
            app.swipeUp()
            snap(app, "23-about-legal-middle")
            app.swipeUp()
            snap(app, "24-about-legal-end")
            XCTAssertTrue(app.staticTexts["Free to Use"].exists
                          || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'AiGoodbye is free'")).firstMatch.exists
                          || app.otherElements.matching(NSPredicate(format: "label CONTAINS 'AiGoodbye is free'")).firstMatch.exists,
                          "the free wording is back")
        }
    }

    /// A model download that the app is ended in the middle of: the system
    /// carries on with the transfer, and the next launch takes it over by
    /// itself, with no second tap on Download.
    ///
    /// Opt-in (AIG_NETWORK_TESTS_FULL=1): it fetches the smallest model,
    /// about 650 MB, for real, through the simulated-download hook.
    @MainActor
    func testDownloadIsPickedUpAfterTheAppWasEnded() throws {
        guard ProcessInfo.processInfo.environment["AIG_NETWORK_TESTS_FULL"] == "1" else {
            throw XCTSkip("downloads 650 MB; opt in with AIG_NETWORK_TESTS_FULL=1")
        }
        let name = "Qwen3.5 Vision 0.8B Lite"
        let app = launch(seenSetup: true, extra: ["AIG_SIM_TEST_DOWNLOAD": "1"])
        XCTAssertTrue(openSettings(app), "Settings should open")
        app.buttons["Manage Storage"].tap()
        XCTAssertTrue(app.navigationBars["Manage Storage"].waitForExistence(timeout: 5))

        let delete = app.buttons["Delete \(name)"].firstMatch
        let download = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Download \(name),")).firstMatch
        for _ in 0..<14 where !(download.exists && download.isHittable) && !delete.exists { app.swipeUp() }
        guard !delete.exists else {
            throw XCTSkip("\(name) is already on this Simulator; delete it first")
        }
        XCTAssertTrue(download.exists && download.isHittable, "the model's own Download button")
        download.tap()

        // Bytes are moving: the small files are done in a second or two,
        // so a few seconds on, it is the weights file that is in transit.
        let progress = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS ' of '", "Downloading \(name)")
        let moving = app.otherElements.matching(progress).firstMatch.waitForExistence(timeout: 60)
            || app.staticTexts.matching(progress).firstMatch.waitForExistence(timeout: 5)
        XCTAssertTrue(moving, "the download shows its bytes")
        sleep(6)
        snap(app, "40-download-running")

        // Ended mid-transfer, as iOS ends a suspended app for memory.
        app.terminate()
        // The system goes on alone for a while.
        sleep(30)

        // No download hook, no tap: the app has to pick it up by itself.
        let again = launch(seenSetup: true)
        XCTAssertTrue(openSettings(again), "Settings should open")
        again.buttons["Manage Storage"].tap()
        XCTAssertTrue(again.navigationBars["Manage Storage"].waitForExistence(timeout: 5))
        let installed = again.buttons["Delete \(name)"].firstMatch
        for _ in 0..<14 where !installed.exists {
            again.swipeUp()
        }
        snap(again, "41-download-after-relaunch")
        // Either it was finished while the app was gone, or it is being
        // finished now, on its own. Installed means: it can be deleted,
        // and its row speaks neither of a partial download nor of one
        // that is still running (a partial one has a Remove button too).
        let unfinished = NSPredicate(format: "label CONTAINS 'Partial download' OR label CONTAINS %@", "Downloading \(name)")
        // Generous: on a slow line 650 MB takes a quarter of an hour.
        let deadline = Date().addingTimeInterval(900)
        var isInstalled = false
        while Date() < deadline, !isInstalled {
            let stillComing = again.staticTexts.matching(unfinished).firstMatch.exists
                || again.otherElements.matching(unfinished).firstMatch.exists
            isInstalled = installed.exists && !stillComing
            if !isInstalled { sleep(3) }
        }
        XCTAssertTrue(isInstalled, "\(name) is installed without a second tap on Download")
        snap(again, "42-download-picked-up")

        // Leave the Simulator as it was found.
        if installed.isHittable {
            installed.tap()
            let confirm = again.alerts.buttons["Delete"].firstMatch
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
        }
    }

    /// The model picker: every row carries the honest line, and the
    /// Download buttons say which model they fetch.
    @MainActor
    func testModelPickerRowsExplainThemselves() throws {
        let app = launch(seenSetup: true)
        XCTAssertTrue(openSettings(app), "Settings should open")
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Current AI model'")).firstMatch
        guard picker.waitForExistence(timeout: 3), picker.isHittable else {
            throw XCTSkip("the model row is not on this screen")
        }
        picker.tap()
        guard app.navigationBars["Choose AI Model"].waitForExistence(timeout: 5) else {
            throw XCTSkip("the picker did not open from Settings on this device")
        }
        sleep(1)
        snap(app, "30-model-picker")
        let named = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download ' AND label CONTAINS ','")).firstMatch
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS 'everyday helper' OR label CONTAINS 'Quick and light' OR label CONTAINS 'Takes its time'")).firstMatch
        XCTAssertTrue(rows.exists, "a model row reads out its honest line")
        // The info button opens the longer version, in plain words.
        let details = app.buttons["Details"].firstMatch
        if details.exists, details.isHittable {
            details.tap()
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Good at:'")).firstMatch.waitForExistence(timeout: 3))
            snap(app, "30b-model-picker-details")
        }
        XCTAssertTrue(named.exists || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Downloaded'")).firstMatch.exists,
                      "Download buttons name their model")
        app.swipeUp()
        snap(app, "31-model-picker-more")
    }
}
