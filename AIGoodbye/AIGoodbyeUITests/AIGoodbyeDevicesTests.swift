//
//  AIGoodbyeDevicesTests.swift
//  AIGoodbyeUITests
//
//  The Devices screen, as someone meets it: both switches off, what
//  sharing shows once it is on (the name, what is offered, the pairing
//  code, the way to stop), what the other switch shows, and where the
//  model picker points to it.
//
//  One Simulator cannot pair with itself here; pairing and an answer over
//  the link are in the unit tests and in docs/device-link.
//
//  Set AIG_REPORT_DIR (TEST_RUNNER_AIG_REPORT_DIR=/tmp/aig/wt4-shots on the
//  xcodebuild command line) to have each screen written there as a PNG.
//

import XCTest

final class AIGoodbyeDevicesTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    private func launch(largeText: Bool = false) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-hasAcceptedTerms", "YES", "-hasSeenSetup", "YES"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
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
            // At the largest text sizes Settings is below the fold of
            // the drawer.
            _ = settings.waitForExistence(timeout: 5)
            for _ in 0..<8 where !(settings.exists && settings.isHittable) { app.swipeUp() }
        }
        guard settings.waitForExistence(timeout: 5), settings.isHittable else { return false }
        settings.tap()
        return app.buttons["settings-model"].waitForExistence(timeout: 5)
    }

    /// Settings > Devices: the row sits in the first group, under Model.
    /// (The way through the Privacy Center has a test of its own.)
    @MainActor
    private func openDevices(_ app: XCUIApplication) -> Bool {
        guard openSettings(app) else { return false }
        let devices = app.buttons["settings-devices"].firstMatch
        // Lazy list, and several times as long at the largest text.
        for _ in 0..<8 where !isOnScreen(devices, in: app) { app.swipeUp(velocity: .slow) }
        guard devices.waitForExistence(timeout: 5) else { return false }
        devices.tap()
        return app.navigationBars["Devices"].waitForExistence(timeout: 10)
    }

    @MainActor
    private func flip(_ toggle: XCUIElement) {
        let knob = toggle.switches.firstMatch
        if knob.exists, !knob.frame.isEmpty {
            knob.tap()
        } else if knob.exists {
            // At the largest text sizes the switch sits under its label, at
            // the leading edge, and is one element with it for VoiceOver:
            // the inner switch then has no frame of its own to tap.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1))
                .withOffset(CGVector(dx: 30, dy: -16)).tap()
        } else {
            toggle.tap()
        }
    }

    @MainActor
    private func bring(_ element: XCUIElement, into app: XCUIApplication, swipes: Int = 6) {
        for _ in 0..<swipes where !isOnScreen(element, in: app) { app.swipeUp(velocity: .slow) }
    }

    /// Whether the middle of the element is inside the window. Not
    /// `isHittable`: asked of a text that exists below the fold of a
    /// list, that records a failure ("Activation point invalid")
    /// instead of answering no.
    @MainActor
    private func isOnScreen(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard !frame.isEmpty else { return false }
        return app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    @MainActor
    func testThePrivacyCenterSaysWhatTheLinkDoesAndThatItIsOff() throws {
        let app = launch()
        XCTAssertTrue(openSettings(app), "Settings should open")
        let privacy = app.buttons["Privacy Center"].firstMatch
        for _ in 0..<8 where !(privacy.exists && privacy.isHittable) { app.swipeUp() }
        privacy.tap()
        XCTAssertTrue(app.navigationBars["Privacy Center"].waitForExistence(timeout: 5))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Your own devices'")).firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists, "the link has its place in the Privacy Center")
        XCTAssertTrue(row.label.contains("Off"), "and is off until switched on: \(row.label)")
        snap(app, "50-privacy-center-own-devices")
        // What travels is said in plain words on the screen the row
        // leads to (the Privacy Center used to repeat all of it).
        row.tap()
        XCTAssertTrue(app.navigationBars["Devices"].waitForExistence(timeout: 5))
        let travels = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'What travels between the two devices'")).firstMatch
        for _ in 0..<8 where !travels.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(travels.exists, "what travels is said in plain words")
    }

    @MainActor
    func testDevicesScreenSharesShowsACodeAndStops() throws {
        let app = launch()
        XCTAssertTrue(openDevices(app), "the Devices screen should open")

        let share = app.switches["Share this device's models with my other devices"].firstMatch
        let ask = app.switches["Use models from my other devices"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5), "the sharing switch")
        XCTAssertTrue(ask.exists, "the asking switch")
        // Whatever an earlier run left behind is put right first.
        if (share.value as? String) == "1" { flip(share) }
        if (ask.value as? String) == "1" { flip(ask) }
        XCTAssertEqual(share.value as? String, "0", "sharing is off until switched on")
        XCTAssertEqual(ask.value as? String, "0", "asking is off until switched on")
        XCTAssertFalse(app.buttons["Pair a Device"].exists, "nothing to pair while sharing is off")
        snap(app, "51-devices-both-off")

        // Sharing on: the name, what is offered, who is connected.
        flip(share)
        XCTAssertEqual(share.value as? String, "1")
        XCTAssertTrue(app.staticTexts["Models on offer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Name of this device"].exists, "the name it goes by can be changed")
        XCTAssertTrue(app.staticTexts["No device is connected right now"].exists)
        snap(app, "52-devices-sharing-on")

        // A code to type on the other device, read out digit by digit.
        let pair = app.buttons["Pair a Device"].firstMatch
        bring(pair, into: app)
        XCTAssertTrue(pair.waitForExistence(timeout: 12), "pairing is offered once the device is listening")
        let enabled = NSPredicate(format: "isEnabled == true")
        wait(for: [expectation(for: enabled, evaluatedWith: pair)], timeout: 15)
        pair.tap()
        let code = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Pairing code: '")).firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 5), "the code is on screen")
        let digits = code.label.replacingOccurrences(of: "Pairing code: ", with: "").split(separator: " ")
        XCTAssertEqual(digits.count, 6, "six digits, spoken one by one: \(code.label)")
        XCTAssertTrue(digits.allSatisfy { $0.count == 1 && $0.first?.isNumber == true })
        snap(app, "53-devices-pairing-code")

        let close = app.buttons["Close Pairing"].firstMatch
        bring(close, into: app, swipes: 3)
        close.tap()
        XCTAssertTrue(code.waitForNonExistence(timeout: 5), "the code goes away when pairing is closed")

        // The way to stop is a button of its own.
        let stop = app.buttons["Stop Sharing"].firstMatch
        bring(stop, into: app)
        XCTAssertTrue(stop.exists)
        stop.tap()
        app.swipeDown()
        XCTAssertEqual(share.value as? String, "0", "Stop Sharing switches sharing off")
        XCTAssertFalse(app.buttons["Pair a Device"].exists)
    }

    @MainActor
    func testAskingSideLooksForDevicesAndExplainsWhatTravels() throws {
        let app = launch()
        XCTAssertTrue(openDevices(app), "the Devices screen should open")
        let ask = app.switches["Use models from my other devices"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        if (ask.value as? String) == "1" { flip(ask) }

        flip(ask)
        XCTAssertEqual(ask.value as? String, "1")
        let looking = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Looking for a device that is sharing'")).firstMatch
        XCTAssertTrue(looking.waitForExistence(timeout: 5), "it says it is looking, and what to do on the other device")
        snap(app, "54-devices-asking-on")

        let travels = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'encrypted with a key only your paired devices hold'")).firstMatch
        bring(travels, into: app)
        XCTAssertTrue(travels.exists, "what travels, on the screen that switches it on")
        snap(app, "55-devices-what-travels")

        for _ in 0..<4 where !(ask.exists && ask.isHittable) { app.swipeDown() }
        flip(ask)
        XCTAssertEqual(ask.value as? String, "0", "left as it was found: off")
    }

    @MainActor
    func testDevicesScreenAtTheLargestTextSize() throws {
        let app = launch(largeText: true)
        XCTAssertTrue(openDevices(app), "the Devices screen should open")
        let share = app.switches["Share this device's models with my other devices"].firstMatch
        // At this size the introduction fills the screen, and a row of
        // a list that is off screen either does not exist yet or exists
        // without a place (an empty frame, which cannot be tapped).
        bring(share, into: app, swipes: 10)
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        snap(app, "56-devices-large-text")
        if (share.value as? String) == "0" { flip(share) }
        let pair = app.buttons["Pair a Device"].firstMatch
        bring(pair, into: app, swipes: 10)
        if pair.waitForExistence(timeout: 12), pair.isEnabled {
            pair.tap()
            let code = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Pairing code: '")).firstMatch
            XCTAssertTrue(code.waitForExistence(timeout: 5))
            bring(code, into: app, swipes: 3)
            snap(app, "57-devices-large-text-code")
        }
        let stop = app.buttons["Stop Sharing"].firstMatch
        bring(stop, into: app, swipes: 10)
        if stop.exists { stop.tap() }
    }

    /// Settings has a row of its own for the link, right under the model
    /// (it used to be found only through the Privacy Center and the
    /// model picker), and the row says whether the link is on.
    @MainActor
    func testSettingsHasADevicesRowThatSaysItIsOff() throws {
        let app = launch()
        XCTAssertTrue(openSettings(app), "Settings should open")
        let row = app.buttons["settings-devices"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Settings has a Devices row")
        XCTAssertTrue(row.label.contains("Devices") && row.label.contains("Off"), "and it is off until switched on: \(row.label)")
        snap(app, "58-settings-devices-row")
        row.tap()
        XCTAssertTrue(app.navigationBars["Devices"].waitForExistence(timeout: 5), "and leads to its switches")
    }
}
