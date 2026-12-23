//
//  AIGoodbyeStoreShots.swift
//  AIGoodbyeUITests
//
//  Captures the raw screens behind the App Store screenshots, with the
//  sample content from DemoContent (AIG_DEMO=1) instead of placeholder
//  data. Each shot is its own launch so nothing depends on the step before.
//  Opt-in with AIG_STORE_SHOTS=1; run on the device whose screenshots you
//  need (an iPhone Duo in the open pose for the inner display) and export
//  the attachments from the result bundle at full size.
//

import XCTest

final class AIGoodbyeStoreShots: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard ProcessInfo.processInfo.environment["AIG_STORE_SHOTS"] == "1" else {
            throw XCTSkip("store shots are opt-in")
        }
    }

    private let sunday = "D0000000-0000-4000-8000-000000000001"
    private let japanese = "D0000000-0000-4000-8000-000000000002"
    private let lease = "D0000000-0000-4000-8000-000000000003"
    /// The 4.0 scenes: the answer with its memory chip, and the project
    /// chat with a picture and two documents.
    private let dinner = "D0000000-0000-4000-8000-000000000020"
    private let move = "D0000000-0000-4000-8000-000000000021"

    @MainActor
    func testStoreShots() throws {
        // 1. The hero: sidebar beside a rich chat.
        var app = launch(conversation: sunday)
        showStart(app)
        snap(app, "01-sunday")

        // 2. Any language in, same language out.
        app = launch(conversation: japanese)
        showStart(app)
        snap(app, "02-japanese")

        // 3. A finished voice turn.
        app = launch(conversation: sunday, extraEnvironment: ["AIG_DEMO_VOICE": "1"])
        let voiceButton = app.buttons["Start a voice conversation"]
        if voiceButton.waitForExistence(timeout: 5) {
            voiceButton.tap()
            _ = app.buttons["Close voice mode"].waitForExistence(timeout: 5)
            sleep(2)
            snap(app, "03-voice")
        }

        // 4. A recording with its on-device summary.
        app = launch(conversation: sunday)
        // A Label inside a NavigationLink: a static text, not a button.
        let recordings = app.staticTexts["Recordings"].firstMatch
        if recordings.waitForExistence(timeout: 5) {
            recordings.tap()
            let row = app.staticTexts["Product sync - Thursday"].firstMatch
            if row.waitForExistence(timeout: 5) {
                row.tap()
                _ = app.staticTexts["Summary"].firstMatch.waitForExistence(timeout: 5)
                sleep(1)
                snap(app, "04-recording")
            }
        }

        // 5. A document question.
        app = launch(conversation: lease)
        showStart(app)
        snap(app, "05-lease")

        // 6. The model picker.
        app = launch(conversation: sunday)
        if app.openModelPicker() {
            sleep(2)
            snap(app, "06-models")
        }
    }

    /// Just the model picker, for refreshing that one store screenshot when
    /// the catalog changes without re-shooting the rest.
    @MainActor
    func testModelPickerShot() throws {
        // The Simulator has the Mac's memory; shoot the picker as a 12 GB
        // iPhone sees it (about 6.3 GB for the app) unless told otherwise.
        let limit = ProcessInfo.processInfo.environment["AIG_MEMORY_LIMIT_GB"] ?? "6.3"
        let app = launch(conversation: sunday, extraEnvironment: ["AIG_MEMORY_LIMIT_GB": limit])
        // The first item of the chat's menu.
        XCTAssertTrue(app.openModelPicker())
        sleep(2)
        snap(app, "06-models")
        // The rest of the list, to check which models are offered.
        for page in 1...3 {
            app.swipeUp()
            sleep(1)
            snap(app, "06-models-more-\(page)")
        }
    }

    /// The main screen in another language, upright and on its side, with
    /// no element lookups (labels are translated). For checking a language
    /// and orientation together, and the start of localized store shots:
    /// AIG_SHOT_LANGUAGE=ru (any of the app's language codes).
    @MainActor
    func testLanguageShot() throws {
        let language = ProcessInfo.processInfo.environment["AIG_SHOT_LANGUAGE"] ?? "ru"
        let app = XCUIApplication()
        app.launchEnvironment["AIG_DEMO"] = "1"
        app.launchEnvironment["AIG_DEMO_TOP"] = "1"
        app.launchArguments += [
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language,
            "-hasAcceptedTerms", "YES",
            "-hasSeenSetup", "YES",
            "-showSidebar", "YES",
            "-lastConversationId", sunday,
        ]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        sleep(4)
        snap(app, "lang-\(language)-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        snap(app, "lang-\(language)-landscape")
        XCUIDevice.shared.orientation = .portrait
    }

    /// The 4.0 store set in any of the app's languages, with sample content
    /// in that language (DemoContentStrings, DemoContentScenes) and no
    /// element lookups, since every label is translated. Each screen is
    /// named at launch through the app's debug switches. Uninstall the app
    /// between languages so the sample content is seeded again:
    /// AIG_SHOT_LANGUAGE=de (default en).
    ///
    /// `docs-internal/tools/store/shots400.sh` takes the same pictures
    /// without a test runner, which is how the 4.0 sets were made; this
    /// test is the same list for whoever wants them as attachments.
    @MainActor
    func testLocalizedStoreShots() throws {
        let language = ProcessInfo.processInfo.environment["AIG_SHOT_LANGUAGE"] ?? "en"
        let memory = ProcessInfo.processInfo.environment["AIG_MEMORY_LIMIT_GB"] ?? "6.3"
        let shots: [(String, String, [String: String])] = [
            ("01-chat", dinner, [:]),
            ("02-project", dinner, ["AIG_MENU_OPEN": "project"]),
            ("03-memory", dinner, ["AIG_MENU_OPEN": "settings", "AIG_SETTINGS_SCREEN": "memory"]),
            ("04-voice", dinner, ["AIG_DEMO_OPEN": "voice", "AIG_DEMO_VOICE": "1"]),
            ("05-recording", dinner, ["AIG_DEMO_OPEN": "recording"]),
            ("06-documents", move, [:]),
            ("07-models", dinner, ["AIG_DEMO_OPEN": "models", "AIG_DEMO_MAC": "1", "AIG_MEMORY_LIMIT_GB": memory]),
            ("08-privacy", dinner, ["AIG_MENU_OPEN": "settings", "AIG_SETTINGS_SCREEN": "privacy", "AIG_DEMO_MAC": "1"]),
        ]
        for (name, conversation, environment) in shots {
            let app = XCUIApplication()
            app.launchEnvironment["AIG_DEMO"] = "1"
            app.launchEnvironment["AIG_DEMO_TOP"] = "1"
            app.launchEnvironment["AIG_DEMO_LANG"] = language
            for (key, value) in environment { app.launchEnvironment[key] = value }
            app.launchArguments += [
                "-AppleLanguages", "(\(language))",
                "-AppleLocale", language.replacingOccurrences(of: "-", with: "_"),
                "-hasAcceptedTerms", "YES",
                "-hasSeenSetup", "YES",
                "-showSidebar", "YES",
                "-lastConversationId", conversation,
            ]
            app.launch()
            sleep(environment.isEmpty ? 5 : 7)
            snap(app, "\(language)-\(name)")
            app.terminate()
        }
    }

    /// The App Store preview video, in English: a typed question with its
    /// streamed answer, voice, the chat list and a meeting summary. Record
    /// the Simulator screen around this test (`simctl io recordVideo`) and
    /// cut the clip from the recording.
    @MainActor
    func testPreviewVideo() throws {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_DEMO"] = "1"
        app.launchEnvironment["AIG_DEMO_OPEN"] = "newchat"
        app.launchEnvironment["AIG_DEMO_VOICE"] = "1"
        app.launchArguments += [
            "-hasAcceptedTerms", "YES",
            "-hasSeenSetup", "YES",
            "-showSidebar", "YES",
            "-lastConversationId", sunday,
        ]
        app.launch()
        sleep(4)
        // 1. Ask, letter by letter, and watch the answer stream in.
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        sleep(1)
        for word in "What can I cook tonight with eggs, spinach and feta?".split(separator: " ") {
            field.typeText(String(word) + " ")
            usleep(140_000)
        }
        sleep(1)
        app.buttons["Send message"].tap()
        sleep(8)
        // 2. Voice.
        let voice = app.buttons["Start a voice conversation"]
        if voice.waitForExistence(timeout: 5) {
            voice.tap()
            sleep(4)
            app.buttons["Close voice mode"].tap()
            sleep(1)
        }
        // 3. The chats, then a meeting with its summary.
        let menu = app.buttons["Chats menu"]
        if menu.waitForExistence(timeout: 5) {
            menu.tap()
            sleep(3)
            let recordings = app.staticTexts["Recordings"].firstMatch
            if recordings.waitForExistence(timeout: 5) {
                recordings.tap()
                sleep(1)
                let row = app.staticTexts["Product sync - Thursday"].firstMatch
                if row.waitForExistence(timeout: 5) {
                    row.tap()
                    sleep(4)
                }
            }
        }
        sleep(2)
    }

    @MainActor
    private func launch(conversation: String, extraEnvironment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_DEMO"] = "1"
        app.launchEnvironment["AIG_DEMO_TOP"] = "1"
        for (key, value) in extraEnvironment { app.launchEnvironment[key] = value }
        app.launchArguments += [
            "-hasAcceptedTerms", "YES",
            "-hasSeenSetup", "YES",
            "-showSidebar", "YES",
            "-lastConversationId", conversation,
        ]
        app.launch()
        XCTAssertTrue(app.buttons["Chats menu"].waitForExistence(timeout: 10))
        sleep(2)
        return app
    }

    /// Chats open at the newest message; the shot wants the question at the
    /// top. Swiping is unreliable on the iPhone Duo runner (its coordinate
    /// space is a quarter turn from the inner display), so the app is asked
    /// to open at the top instead - see AIG_DEMO_TOP in ChatView.
    @MainActor
    private func showStart(_ app: XCUIApplication) {
        sleep(1)
    }

    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        // The app's own window, not XCUIScreen.main: on an iPhone Duo the
        // main screen is the dark outer display while the phone is open.
        let shot = app.windows.firstMatch.exists
            ? app.windows.firstMatch.screenshot()
            : app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
