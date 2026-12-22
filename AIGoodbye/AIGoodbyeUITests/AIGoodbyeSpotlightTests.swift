//
//  AIGoodbyeSpotlightTests.swift
//  AIGoodbyeUITests
//
//  A chat found in the system's search opens in the app: a chat is made,
//  another one is put in front of it, the app is left, the first chat's
//  title is typed into the Home Screen's search, its result is tapped, and
//  the app comes back with that chat on screen.
//
//  Runs against the Simulator's echo engine. The chat's title has a
//  random part, so an earlier run's chats never match.
//

import XCTest

final class AIGoodbyeSpotlightTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchArguments += ["-hasAcceptedTerms", "YES", "-hasSeenSetup", "YES", "-show_in_spotlight", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Conversations menu"].waitForExistence(timeout: 15))
        return app
    }

    @MainActor
    private func startNewChat(_ app: XCUIApplication) {
        let newChat = app.buttons["New Chat"].firstMatch
        if !(newChat.exists && newChat.frame.minX >= 0 && newChat.isHittable) {
            app.buttons["Conversations menu"].firstMatch.tap()
        }
        XCTAssertTrue(newChat.waitForExistence(timeout: 5))
        newChat.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    private func sendAndWait(_ app: XCUIApplication, _ text: String) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
        let sendButton = app.buttons["Send message"]
        XCTAssertTrue(sendButton.waitForExistence(timeout: 3))
        sendButton.tap()
        let download = app.buttons["Download"]
        if download.waitForExistence(timeout: 3) { download.tap() }
        // The answer, not the Stop button: the echo engine can be done
        // before the button was ever seen.
        XCTAssertTrue(answer(app, quoting: text).waitForExistence(timeout: 40), "The answer quotes the question")
        XCTAssertTrue(app.buttons["Stop generating"].waitForNonExistence(timeout: 40), "Generation should finish")
    }

    /// The answer that quotes `text` (the echo engine quotes the
    /// question). Not any element containing it: the chat's row in the
    /// conversation list does too, whichever chat is open.
    @MainActor
    private func answer(_ app: XCUIApplication, quoting text: String) -> XCUIElement {
        app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Assistant said:", text)).firstMatch
    }

    @MainActor
    func testAChatFoundInSystemSearchOpensInTheApp() throws {
        let app = launch()
        let word = "Quitte" + String(UUID().uuidString.prefix(6)).lowercased()
        let question = "\(word) mit Zimt einkochen"

        startNewChat(app)
        sendAndWait(app, question)
        // Another chat in front, so that finding the first one on screen
        // afterwards can only be the search result's doing.
        startNewChat(app)
        XCTAssertFalse(answer(app, quoting: question).exists, "The first chat is no longer on screen")

        // The index is written a moment after the last change.
        sleep(6)
        XCUIDevice.shared.press(.home)

        // The Home Screen's search is an app of its own.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let spotlight = XCUIApplication(bundleIdentifier: "com.apple.Spotlight")
        springboard.swipeDown()
        let search = spotlight.textFields["SpotlightSearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "The Home Screen's search opens")

        // The system takes a new entry into its search after a while of
        // its own (seconds on a phone, up to a minute or two on a busy
        // Simulator), and a result list on screen is not refreshed. So
        // the word is typed again until the chat is among the results.
        let result = spotlight.cells
            .matching(NSPredicate(format: "label CONTAINS[c] %@", question)).firstMatch
        var found = false
        for _ in 0..<10 where !found {
            search.typeText(word)
            found = result.waitForExistence(timeout: 12)
            if !found {
                let clear = spotlight.buttons["Clear text"]
                if clear.exists { clear.tap() }
            }
        }
        guard found else {
            XCTFail("The chat is not among the search results:\n\(spotlight.debugDescription)")
            return
        }
        result.tap()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "The app comes forward")
        XCTAssertTrue(answer(app, quoting: question).waitForExistence(timeout: 10), "The chat from the search result is on screen")
    }
}
