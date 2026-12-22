//
//  AIGoodbyeUITests.swift
//  AIGoodbyeUITests
//
//  Smoke test plus regression tests for the 3.0.1 field bugs:
//  - Settings > model picker must open (not dismiss Settings) on devices
//    without Apple Intelligence
//  - model downloads must show live byte progress and be cancellable
//

import XCTest

final class AIGoodbyeUITests: XCTestCase {

    @MainActor
    func testAppLaunches() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.state == .runningForeground)
    }

    /// Launch pretending Apple Intelligence is unavailable (iPhone 13-class),
    /// then walk: side menu > Settings > Model. The Models screen must
    /// open inside Settings and show the unavailable explanation, and
    /// choosing a model must leave Settings where it is (it once threw
    /// the user back to the chat).
    @MainActor
    func testModelPickerFromSettingsWithoutAppleIntelligence() throws {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launch()

        acceptTermsIfNeeded(app)

        // Open the conversation list (a drawer on a phone, a sidebar that
        // may already be showing on a wide window) and Settings.
        let menuButton = app.buttons["Chats menu"]
        XCTAssertTrue(menuButton.waitForExistence(timeout: 10), "Chat screen should show")
        let settingsButton = app.buttons["Settings"].firstMatch
        if !(settingsButton.exists && settingsButton.isHittable) {
            menuButton.tap()
        }
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()

        XCTAssertTrue(app.buttons["settings-model"].waitForExistence(timeout: 5),
                      "Settings sheet should be presented")

        // Tap the model row.
        let modelRow = app.buttons["settings-model"].firstMatch
        XCTAssertTrue(modelRow.waitForExistence(timeout: 5))
        modelRow.tap()

        // The Models screen must open, with Apple Intelligence marked
        // unavailable (its row is one button that reads the reason out).
        XCTAssertTrue(app.navigationBars["Models"].waitForExistence(timeout: 5),
                      "The Models screen should open instead of dismissing Settings")
        let appleIntelligence = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Apple Intelligence")
        ).firstMatch
        XCTAssertTrue(appleIntelligence.waitForExistence(timeout: 5))
        XCTAssertFalse(appleIntelligence.label.contains("Currently selected"), "an unavailable model is not the one in use")

        // Choose a model: the screen stays, and so does Settings behind it.
        let modelChoice = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Qwen3 Vision 2B' AND label CONTAINS '1.8 GB'")
        ).firstMatch
        for _ in 0..<8 where !(modelChoice.exists && modelChoice.isHittable) { app.swipeUp() }
        XCTAssertTrue(modelChoice.waitForExistence(timeout: 5))
        modelChoice.tap()
        let chosen = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Qwen3 Vision 2B' AND label CONTAINS 'Currently selected'")
        ).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 5), "the tapped model is the one in use")
        XCTAssertTrue(app.navigationBars["Models"].exists, "choosing a model does not leave the screen")

        app.navigationBars["Models"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["settings-model"].waitForExistence(timeout: 5),
                      "Settings must remain presented after choosing a model")
    }

    /// Send a message with no model downloaded: the consent sheet must appear,
    /// approving must start a real download whose byte progress visibly moves,
    /// and Stop must cancel it without an error banner or crash.
    @MainActor
    func testDownloadShowsLiveProgressAndCancels() throws {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_SIM_TEST_DOWNLOAD"] = "1"
        app.launch()

        acceptTermsIfNeeded(app)

        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Hello")
        app.buttons["Send message"].tap()

        // Consent sheet. Asked once per model and install: when another
        // test of this run has already said yes on this Simulator (the
        // document test does), the download starts without asking, and
        // that is right too. This test failed "after a long run" for
        // exactly that reason and passed on a new install. (Nothing here
        // can tell which of the two it is on: the terms come up in both,
        // because the other tests get past them with a launch argument.)
        let downloadButton = app.buttons["Download"]
        if downloadButton.waitForExistence(timeout: 10) {
            downloadButton.tap()
        }

        // Progress chip should appear and its label should change as bytes
        // arrive (this fails if the UI freezes like it did in 3.0.0).
        // The chip as VoiceOver reads it: one element whose label carries
        // the model's name and the figures (its texts are separate lines).
        let chip = app.otherElements.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Downloading")
        ).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 20), "Progress chip should appear")

        let first = chip.label
        var moved = false
        for _ in 0..<30 {
            usleep(1_000_000)
            if chip.exists, chip.label != first, chip.label.contains("MB") {
                moved = true
                break
            }
            if !chip.exists { break } // tiny files finished before we sampled
        }
        XCTAssertTrue(moved || !chip.exists,
                      "Progress must move (was frozen in 3.0.0); chip reads \"\(chip.exists ? chip.label : "")\"")

        // Stop must cancel cleanly: no error banner, composer usable again
        // (an empty composer shows the voice conversation button).
        let stop = app.buttons["Stop generating"]
        if stop.exists {
            stop.tap()
            XCTAssertTrue(app.buttons["Start a voice conversation"].waitForExistence(timeout: 15),
                          "Composer should return after cancelling")
        }
        XCTAssertFalse(app.staticTexts["Try Again"].exists,
                       "Cancelling must not show an error banner")
    }

    /// Voice mode must open from the composer, show its UI, and close
    /// cleanly (handling the system mic/speech permission alerts).
    @MainActor
    func testVoiceModeOpensAndCloses() throws {
        let app = XCUIApplication()
        app.launch()

        acceptTermsIfNeeded(app)

        addUIInterruptionMonitor(withDescription: "Permissions") { alert in
            for label in ["OK", "Allow", "Allow While Using App"] {
                let button = alert.buttons[label]
                if button.exists { button.tap(); return true }
            }
            return false
        }

        let voiceButton = app.buttons["Start a voice conversation"]
        XCTAssertTrue(voiceButton.waitForExistence(timeout: 10))
        voiceButton.tap()

        // Permission alerts appear asynchronously; interruption monitors only
        // fire on interactions, so poke the app until the cover is visible.
        let title = app.staticTexts["Voice Conversation"]
        var presented = false
        for _ in 0..<10 {
            if title.exists { presented = true; break }
            app.swipeUp() // harmless interaction that triggers the monitor
            usleep(700_000)
        }
        XCTAssertTrue(presented || title.waitForExistence(timeout: 5),
                      "Voice mode should present")
        allowPermissionAlerts()

        // Opened from inside the app it waits for a tap: the microphone is
        // not live, so there is nothing to stop yet.
        let talk = app.buttons["Tap to Talk"]
        XCTAssertTrue(talk.waitForExistence(timeout: 5), "Voice mode waits for Tap to talk")
        XCTAssertTrue(talk.isEnabled)
        XCTAssertFalse(app.buttons["Stop"].exists, "Nothing is listening when the screen opens")

        // Keep listening is there, and off unless chosen: after an answer
        // the screen waits for the next tap.
        let keepListening = app.buttons["Keep Listening"].firstMatch
        let keepListeningSwitch = app.switches["Keep Listening"].firstMatch
        let toggle = keepListening.exists ? keepListening : keepListeningSwitch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "Keep listening toggle is on the screen")
        XCTAssertFalse(toggle.isSelected || (toggle.value as? String) == "1",
                       "Keep listening is off by default")

        let close = app.buttons["Close voice mode"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()

        XCTAssertTrue(voiceButton.waitForExistence(timeout: 10),
                      "Chat should return after closing voice mode")
    }

    /// The app now rotates on iPhone (it has to: an iPhone Duo is held and
    /// stood up in every orientation). Every control a user needs must stay
    /// on screen in a short, wide window: the chat's composer and menu, and
    /// voice mode's only button, which the old stacked layout pushed off the
    /// bottom of a landscape phone.
    @MainActor
    func testLandscapeKeepsControlsOnScreen() throws {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launch()
        acceptTermsIfNeeded(app)

        addUIInterruptionMonitor(withDescription: "Permissions") { alert in
            for label in ["OK", "Allow", "Allow While Using App"] {
                let button = alert.buttons[label]
                if button.exists { button.tap(); return true }
            }
            return false
        }

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let menuButton = app.buttons["Chats menu"]
        XCTAssertTrue(menuButton.waitForExistence(timeout: 10), "Chat toolbar should show in landscape")
        XCTAssertTrue(menuButton.isHittable, "Menu button must be tappable in landscape")

        let voiceButton = app.buttons["Start a voice conversation"]
        XCTAssertTrue(voiceButton.waitForExistence(timeout: 5))
        XCTAssertTrue(voiceButton.isHittable, "Composer must be on screen in landscape")

        // The list still opens in a landscape window: a drawer on a phone,
        // a sidebar on a wide one (where it may already be showing).
        let settings = app.buttons["Settings"].firstMatch
        if !(settings.exists && settings.isHittable) {
            menuButton.tap()
        }
        XCTAssertTrue(settings.waitForExistence(timeout: 5), "List should open in landscape")
        // A landscape phone is too short for a pinned header and Settings
        // row plus a usable chat list, so the whole menu scrolls as one
        // (see SideMenuView.scrollsAsOne): Settings is at its end.
        // Up to ten swipes: earlier tests in the same run leave many chats.
        // Something in the menu to swipe on: a button by name, or a chat row
        // (their labels are "title, preview, time").
        func menuHandle(_ names: [String]) -> XCUIElement? {
            names.map { app.buttons[$0].firstMatch }.first { $0.exists && $0.isHittable }
                ?? app.buttons.matching(NSPredicate(format: "label CONTAINS ','")).allElementsBoundByIndex
                    .first { $0.isHittable }
        }
        for _ in 0..<10 where !settings.isHittable {
            // Not "New Chat": the chat's bar has a button of that name too.
            guard let handle = menuHandle(["New Project", "Recordings", "Send Feedback"]) else { break }
            handle.swipeUp()
            usleep(500_000)
        }
        XCTAssertTrue(settings.isHittable, "Settings must be reachable in landscape")
        let closeMenu = app.buttons["Close menu"].firstMatch
        for _ in 0..<10 where closeMenu.exists && !closeMenu.isHittable {
            guard let handle = menuHandle(["Settings", "Send Feedback"]) else { break }
            handle.swipeDown()
            usleep(500_000)
        }
        if closeMenu.exists && closeMenu.isHittable {
            closeMenu.tap()
        }

        // Voice mode: its one control must be reachable.
        XCTAssertTrue(voiceButton.waitForExistence(timeout: 5))
        voiceButton.tap()
        let talk = app.buttons["Tap to Talk"]
        var presented = false
        for _ in 0..<10 {
            if talk.exists { presented = true; break }
            app.swipeUp()
            usleep(700_000)
        }
        XCTAssertTrue(presented || talk.waitForExistence(timeout: 5), "Voice mode should present in landscape")
        allowPermissionAlerts()
        XCTAssertTrue(talk.isHittable, "Tap to talk must be on screen in landscape")

        let close = app.buttons["Close voice mode"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(close.isHittable, "Close must be on screen in landscape")
        close.tap()
        XCTAssertTrue(voiceButton.waitForExistence(timeout: 10))
    }

    /// A CV laid out as a table, attached as a PDF: the app answers when and
    /// where, ages and the birthday from the document itself, with no model
    /// downloaded. The person, places and dates are made up.
    @MainActor
    func testDocumentQuestionsAreAnsweredFromTheDocument() throws {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_SIM_TEST_DOWNLOAD"] = "1"
        app.launchEnvironment["AIG_TEST_TABLE_CV"] = "1"
        app.launchArguments += [
            "-hasAcceptedTerms", "YES",
            "-hasSeenSetup", "YES",
            "-selectedModelId", "qwen3.5-0.8b-8bit",
            "-AppleLanguages", "(de)",
            "-AppleLocale", "de_DE",
        ]
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        func ask(_ question: String, expect fragment: String, _ message: String) {
            field.tap()
            field.typeText(question)
            app.buttons["Nachricht senden"].tap()
            // With no model on the phone yet, the first question asks to
            // download one; the app's own answers need none of it.
            let download = app.buttons.matching(NSPredicate(format: "label IN {'Herunterladen', 'Laden'}")).firstMatch
            if download.waitForExistence(timeout: 3) { download.tap() }
            let answer = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 10), message)
        }
        ask("In welchem Jahr war ich in den U.S.A.?", expect: "1993 - 1994: Harbor Point Middle School",
            "the U.S.A. entries with their own years")
        ask("Wie alt war ich da?", expect: "Von 1992 bis 1994: 10 bis 13 Jahre", "the age for those years")
        ask("In welchem Monat habe ich Geburtstag?", expect: "14. März 1981", "the birth date from the document")
        ask("Was habe ich 2027 gemacht?", expect: "2027 liegt in der Zukunft", "no entry for a future year")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "document-answers"
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: - Helpers

    /// System permission alerts (microphone, speech) belong to SpringBoard,
    /// not the app, and an interruption monitor only fires on interactions -
    /// `isHittable` is not one. Dismiss them explicitly before asserting.
    @MainActor
    private func allowPermissionAlerts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 2) else { return }
            for label in ["Allow While Using App", "Allow", "OK"] {
                let button = alert.buttons[label]
                if button.exists { button.tap(); break }
            }
            usleep(500_000)
        }
    }

    @MainActor
    private func acceptTermsIfNeeded(_ app: XCUIApplication) {
        let agree = app.buttons["Agree and Continue"]
        if agree.waitForExistence(timeout: 5) {
            agree.tap()
        }
        dismissSetupIfNeeded(app)
    }

    /// The first-run setup sheet covers the whole screen on a fresh install,
    /// so every test that touches the chat has to get past it first.
    ///
    /// `hasSeenSetup` is `@AppStorage`, so this only fires for whichever test
    /// happens to run first against a fresh container - which is exactly the
    /// kind of order dependence that makes a suite flaky, so it is checked
    /// unconditionally rather than in one place.
    @MainActor
    private func dismissSetupIfNeeded(_ app: XCUIApplication) {
        guard app.navigationBars["Set Up"].waitForExistence(timeout: 5) else { return }
        for label in ["Not Now", "Close"] {
            let button = app.buttons[label].firstMatch
            if button.exists {
                button.tap()
                break
            }
        }
        // The sheet dismissal is animated; the next tap must not land on it.
        XCTAssertTrue(
            app.navigationBars["Set Up"].waitForNonExistence(timeout: 5),
            "Setup sheet should close"
        )
    }
}
