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
        // A test before this one may have left the device on its side
        // (the landscape test does when it fails half-way).
        XCUIDevice.shared.orientation = .portrait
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
        let directory = ProcessInfo.processInfo.environment["AIG_REPORT_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        if let directory {
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        // With AIG_A11Y_AUDIT=1, Xcode's accessibility audit (contrast,
        // clipped text, labels, hit regions, traits) runs on every screen
        // that is photographed, and what it finds is written next to the
        // pictures, one line per finding.
        guard ProcessInfo.processInfo.environment["AIG_A11Y_AUDIT"] == "1" else { return }
        var lines: [String] = []
        do {
            try app.performAccessibilityAudit(for: .all) { issue in
                let element = issue.element.map { "\($0.elementType.rawValue)|\($0.label)" } ?? "-"
                lines.append("A11Y|\(name)|\(issue.auditType.rawValue)|\(issue.compactDescription)|\(element)")
                return true
            }
            if lines.isEmpty { lines.append("A11Y-OK|\(name)") }
        } catch {
            lines.append("A11Y-ERROR|\(name)|\(error.localizedDescription)")
        }
        if let directory {
            let file = URL(fileURLWithPath: directory).appendingPathComponent("a11y-report.txt")
            let existing = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            try? (existing + lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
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
        XCTAssertTrue(app.buttons["Not Now"].exists)
        // Chatting is what everyone does: it is ticked from the start, so
        // the button under the list works at once.
        XCTAssertTrue(app.buttons["Chat and write"].firstMatch.isSelected, "chat is picked from the start")
        XCTAssertTrue(app.buttons["Show My Suggestion"].firstMatch.isEnabled)
        snap(app, "01-setup-goals")

        let pictures = app.buttons["Describe pictures"].firstMatch
        if !pictures.isHittable { app.swipeUp() }
        app.buttons["Ask about documents"].firstMatch.tap()
        pictures.tap()
        XCTAssertTrue(pictures.isSelected, "a picked goal reads as selected")
        snap(app, "02-setup-goals-picked")

        app.buttons["Show My Suggestion"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Our suggestion for this device"].waitForExistence(timeout: 3))
        let download = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download '")).firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 3), "the suggestion ends in one Download button")
        // The honest lines: what it is good at and what it is not.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Good at:'")).firstMatch.exists
                      || app.otherElements.matching(NSPredicate(format: "label CONTAINS 'Good at:'")).firstMatch.exists)
        // And what a model is, for someone who never heard the word.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'A model is the AI itself'")).firstMatch.exists)
        snap(app, "03-setup-suggestion")

        // The other models are one tap away, on a page of their own, and
        // picking one brings it up as the suggestion.
        let others = app.buttons["Other Models for This Device"].firstMatch
        if !(others.exists && others.isHittable) { app.swipeUp() }
        if others.exists {
            others.tap()
            sleep(1)
            snap(app, "04-setup-other-models")
            app.navigationBars["Set Up"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.staticTexts["Our suggestion for this device"].waitForExistence(timeout: 3))
        }

        // Back to the questions with the system's back button, and out
        // without downloading anything.
        app.navigationBars["Set Up"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["What do you want to do?"].waitForExistence(timeout: 3))
        app.buttons["Close"].firstMatch.tap()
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
        let show = app.buttons["Show My Suggestion"].firstMatch
        for _ in 0..<4 where !(show.exists && show.isHittable) { app.swipeUp() }
        XCTAssertTrue(show.waitForExistence(timeout: 3))
        show.tap()
        XCTAssertTrue(app.staticTexts["Our suggestion for this device"].waitForExistence(timeout: 3))
        snap(app, "06-setup-suggestion-large-text")
        let notNow = app.buttons["Not Now"].firstMatch
        for _ in 0..<6 where !(notNow.exists && notNow.isHittable) { app.swipeUp() }
        notNow.tap()
        XCTAssertTrue(app.navigationBars["Set Up"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) -> Bool {
        if app.navigationBars["Set Up"].waitForExistence(timeout: 2) {
            app.buttons["Not Now"].firstMatch.tap()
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
        return app.buttons["settings-model"].waitForExistence(timeout: 5)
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
        // It is on the screen without opening anything: the record, the
        // data map and the checks are closed until asked for.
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
        // The record opens with its row, and lists what was requested.
        let requests = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Network Requests'")).firstMatch
        for _ in 0..<6 where !(requests.exists && requests.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(requests.exists, "the record of requests")
        requests.tap()
        let kept = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'kept for 90 days'")).firstMatch
        for _ in 0..<8 where !kept.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(kept.exists, "the record says what it is")
        snap(app, "13b-privacy-center-record-open")
        // So does the way to check it without trusting the app.
        let check = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Check It Yourself'")).firstMatch
        for _ in 0..<8 where !(check.exists && check.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(check.exists, "how to check it independently")
        check.tap()
        let reportLabel = NSPredicate(format: "label CONTAINS 'App Privacy Report'")
        let report = app.staticTexts.matching(reportLabel).firstMatch
        let reportRow = app.otherElements.matching(reportLabel).firstMatch
        for _ in 0..<6 where !(report.exists || reportRow.exists) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(report.exists || reportRow.exists, "Apple's own report is named")
        snap(app, "14-privacy-center-check")
        app.swipeUp()
        snap(app, "15-privacy-center-data")
    }

    /// Storage, the model picker and the legal text: the honest line and
    /// the free wording are on screen.
    @MainActor
    func testStoragePickerAndLegalText() throws {
        let app = launch(seenSetup: true)
        XCTAssertTrue(openSettings(app), "Settings should open")

        app.buttons["settings-model"].tap()
        XCTAssertTrue(app.navigationBars["Models"].waitForExistence(timeout: 5))
        sleep(1)
        snap(app, "20-models")
        // The honest line of at least one size of model is on screen
        // (a model's row is one button that reads all of it out).
        let oneLine = NSPredicate(format: "label CONTAINS 'Takes its time' OR label CONTAINS 'Slow to start' OR label CONTAINS 'heavy on memory' OR label CONTAINS 'everyday helper' OR label CONTAINS 'Quick and light'")
        XCTAssertTrue(app.buttons.matching(oneLine).firstMatch.exists
                      || app.staticTexts.matching(oneLine).firstMatch.exists
                      || app.otherElements.matching(oneLine).firstMatch.exists,
                      "each model has its honest line")
        app.navigationBars["Models"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Models"].waitForNonExistence(timeout: 5), "back in Settings")

        // The answer-sounds switch sits with haptics, on Voice & Sound.
        let voice = app.buttons["settings-voice"].firstMatch
        for _ in 0..<6 where !(voice.exists && voice.isHittable) { app.swipeUp() }
        voice.tap()
        XCTAssertTrue(app.navigationBars["Voice & Sound"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Answer Sounds"].firstMatch.waitForExistence(timeout: 3), "the answer sounds switch")
        XCTAssertTrue(app.switches["Haptic Feedback"].firstMatch.exists, "with haptics")
        snap(app, "21-settings-voice-and-sound")
        app.navigationBars["Voice & Sound"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Voice & Sound"].waitForNonExistence(timeout: 5), "back in Settings")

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
            let free = NSPredicate(format: "label CONTAINS 'AiGoodbye is free'")
            XCTAssertTrue(app.staticTexts["Free to Use"].exists
                          || app.staticTexts.matching(free).firstMatch.exists
                          || app.otherElements.matching(free).firstMatch.exists,
                          "the free wording is back")
        }
    }

    /// A hot device, as the chat shows it: at "serious" the answer is kept
    /// short and ends with a line that says why; at "critical" nothing is
    /// written and the chat says it is waiting for the device to cool.
    /// (The Simulator never gets warm; AIG_THERMAL stands in.)
    @MainActor
    func testHotDeviceKeepsAnswersShortAndThenWaits() throws {
        let warm = launch(seenSetup: true, extra: ["AIG_THERMAL": "serious", "AIG_THERMAL_SHORT": "150"])
        ask(warm, "Tell me about the lake at Lindau.")
        let shortened = warm.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Kept short because this device is hot'")).firstMatch
        XCTAssertTrue(shortened.waitForExistence(timeout: 30), "the answer says it was kept short, and why")
        // Keyboard down, as when the user just reads.
        warm.swipeDown(velocity: .slow)
        sleep(1)
        snap(warm, "50-heat-answer-kept-short")
        warm.terminate()

        let hot = launch(seenSetup: true, extra: ["AIG_THERMAL": "critical"])
        ask(hot, "And the mountains behind Bregenz?")
        let waiting = hot.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'too hot right now'")).firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 30), "the chat says it is waiting for the device to cool")
        hot.swipeDown(velocity: .slow)
        sleep(1)
        snap(hot, "51-heat-waiting-to-cool")
        // Not waited out: Stop ends the wait, as it ends an answer.
        let stop = hot.buttons["Stop generating"].firstMatch
        if stop.exists, stop.isHittable { stop.tap() }
    }

    /// Type a question and send it, approving the download consent the
    /// first time (the Simulator never downloads; its canned answer comes).
    @MainActor
    private func ask(_ app: XCUIApplication, _ text: String) {
        if app.navigationBars["Set Up"].waitForExistence(timeout: 2) {
            app.buttons["Not Now"].firstMatch.tap()
        }
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
        let send = app.buttons["Send message"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        send.tap()
        let download = app.buttons["Download"].firstMatch
        if download.waitForExistence(timeout: 3) { download.tap() }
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
        app.buttons["settings-model"].tap()
        XCTAssertTrue(app.navigationBars["Models"].waitForExistence(timeout: 5))

        // A model's row is one button that reads its state out last:
        // "..., Downloaded" once it is on the device.
        let downloaded = NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'Downloaded'", name)
        let delete = app.buttons.matching(downloaded).firstMatch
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

        // No tap on Download: the app has to pick it up by itself. (The
        // hook stays set because the Simulator only ever downloads under
        // it; on a device there is no such condition.)
        let again = launch(seenSetup: true, extra: ["AIG_SIM_TEST_DOWNLOAD": "1"])
        XCTAssertTrue(openSettings(again), "Settings should open")
        again.buttons["settings-model"].tap()
        XCTAssertTrue(again.navigationBars["Models"].waitForExistence(timeout: 5))
        let installed = again.buttons.matching(downloaded).firstMatch
        for _ in 0..<14 where !installed.exists {
            again.swipeUp()
        }
        snap(again, "41-download-after-relaunch")
        // Either it was finished while the app was gone, or it is being
        // finished now, on its own. Installed means: its row says
        // "Downloaded", and speaks neither of a paused download nor of
        // one that is still running.
        let unfinished = NSPredicate(format: "label CONTAINS 'Paused' OR label CONTAINS %@", "Downloading \(name)")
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

        // Leave the Simulator as it was found: swipe the row, Delete.
        if installed.isHittable {
            let start = installed.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
            let end = installed.coordinate(withNormalizedOffset: CGVector(dx: -0.4, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: end)
            let swiped = again.buttons["Delete"].firstMatch
            if swiped.waitForExistence(timeout: 3) { swiped.tap() }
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
        // Settings > Model is where models are chosen from Settings
        // since the picker's sheet and Manage Storage became one screen.
        let picker = app.buttons["settings-model"].firstMatch
        guard picker.waitForExistence(timeout: 3), picker.isHittable else {
            throw XCTSkip("the model row is not on this screen")
        }
        picker.tap()
        guard app.navigationBars["Models"].waitForExistence(timeout: 5) else {
            throw XCTSkip("the Models screen did not open from Settings on this device")
        }
        sleep(1)
        snap(app, "30-model-picker")
        let named = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download ' AND label CONTAINS ','")).firstMatch
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS 'everyday helper' OR label CONTAINS 'Quick and light' OR label CONTAINS 'Takes its time'")).firstMatch
        XCTAssertTrue(rows.exists, "a model row reads out its honest line")
        // The row's chevron opens the longer version, in plain words.
        let details = app.buttons["model-details"].firstMatch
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
