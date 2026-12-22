//
//  AIGoodbyeChatUIShots.swift
//  AIGoodbyeUITests
//
//  A walk through every new state of the chat screen that saves a picture
//  of each, for looking at: in the appearance the Simulator is in, and
//  at the largest text size. Not a test of behaviour (AIGoodbyeChatUITests is); it fails only
//  when a state cannot be reached at all.
//
//  Opt-in: it runs only with AIG_SHOTS_DIR in the test runner's
//  environment, and the pictures go to that folder (the Simulator shares
//  the Mac's file system). Run on an iPhone and on an iPad.
//

import XCTest
import UIKit

final class AIGoodbyeChatUIShots: XCTestCase {

    static let sourcesChat = "C0000000-0000-4000-8000-000000000001"
    static let longChat = "C0000000-0000-4000-8000-000000000002"
    static let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    private var mode = "light"

    override func setUpWithError() throws {
        continueAfterFailure = true
        // Opt-in, like the other screenshot walks:
        // TEST_RUNNER_AIG_SHOTS_DIR=/some/folder xcodebuild test-without-building ...
        guard ProcessInfo.processInfo.environment["AIG_SHOTS_DIR"] != nil else {
            throw XCTSkip("screenshots are opt-in")
        }
    }

    // MARK: - Helpers

    private var folder: URL {
        let path = ProcessInfo.processInfo.environment["AIG_SHOTS_DIR"] ?? NSTemporaryDirectory()
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func snap(_ name: String) {
        usleep(700_000)
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        let url = folder.appendingPathComponent("\(device)-\(mode)-\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }

    @MainActor
    private func launch(
        chat: String? = nil, environment: [String: String] = [:], arguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_TEST_CHAT_UI"] = "1"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        // The app darkens its own windows: the Simulator's appearance
        // switch does not reach apps on this runtime.
        if mode.hasPrefix("dark") { app.launchEnvironment["AIG_TEST_CHAT_UI_DARK"] = "1" }
        app.launchArguments += ["-lastConversationId", chat ?? UUID().uuidString] + arguments
        app.launch()
        let agree = app.buttons["Agree and Continue"]
        if agree.waitForExistence(timeout: 4) { agree.tap() }
        if app.navigationBars["Set Up"].waitForExistence(timeout: 3) {
            for label in ["Not now", "Done"] where app.buttons[label].firstMatch.exists {
                app.buttons[label].firstMatch.tap()
                break
            }
        }
        XCTAssertTrue(app.buttons["Conversations menu"].waitForExistence(timeout: 20))
        sleep(1)
        return app
    }

    @MainActor
    private func bubble(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "(label BEGINSWITH 'You said:' OR label BEGINSWITH 'Assistant said:') AND label CONTAINS %@", text))
            .firstMatch
    }

    @MainActor
    private func scrollUp(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            app.swipeDown()
            usleep(400_000)
        }
    }

    @MainActor
    private func done(_ app: XCUIApplication) {
        let button = app.buttons["Done"].firstMatch
        if button.waitForExistence(timeout: 5) { button.tap() }
        usleep(700_000)
    }

    /// Closes a context menu by tapping beside it.
    @MainActor
    private func dismissMenu(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
        usleep(900_000)
    }

    @MainActor
    private func send(_ app: XCUIApplication, _ text: String, button: String = "Send message") {
        let field = app.textFields.firstMatch
        guard field.waitForExistence(timeout: 10) else { return }
        field.tap()
        field.typeText(text)
        app.buttons[button].firstMatch.tap()
        let download = app.buttons["Download"]
        if download.waitForExistence(timeout: 2) { download.tap() }
        let stop = app.buttons["Stop generating"]
        _ = stop.waitForExistence(timeout: 10)
        _ = stop.waitForNonExistence(timeout: 60)
    }

    @MainActor
    private func openList(_ app: XCUIApplication) {
        let newChat = app.buttons["New Chat"].firstMatch
        if newChat.exists && newChat.frame.minX >= 0 { return }
        app.buttons["Conversations menu"].firstMatch.tap()
        _ = newChat.waitForExistence(timeout: 5)
        sleep(1)
    }

    @MainActor
    private func closeListIfDrawer(_ app: XCUIApplication) {
        let close = app.buttons["Close menu"].firstMatch
        if close.exists && close.isHittable {
            close.tap()
            sleep(1)
        }
    }

    // MARK: - The walk

    /// Everything about an answer and its sources, in the sample chat.
    @MainActor
    private func sourcesAndVersions(arguments: [String] = [], prefix: String = "") {
        let app = launch(chat: Self.sourcesChat, environment: ["AIG_TEST_CHAT_UI_SPEED": "1"], arguments: arguments)
        snap(prefix + "01-chat-end-versions-and-tool-chip")

        // The app's own answer: its chip, its details.
        let tool = app.buttons["source-chip-tool"].firstMatch
        if tool.waitForExistence(timeout: 5) {
            tool.tap()
            _ = app.navigationBars["Worked out by the app"].waitForExistence(timeout: 5)
            snap(prefix + "02-tool-note")
            done(app)
        }
        let byApp = bubble(app, containing: "3 × 890")
        if byApp.exists {
            byApp.press(forDuration: 1.2)
            snap(prefix + "03-answer-menu")
            let details = app.buttons["Details"].firstMatch
            if details.waitForExistence(timeout: 5) {
                details.tap()
                _ = app.navigationBars["Answer details"].waitForExistence(timeout: 5)
                snap(prefix + "04-details-app-answer")
                done(app)
            } else {
                dismissMenu(app)
            }
        }

        // The edited message: its menu, and the composer while editing.
        let mine = bubble(app, containing: "How much is the deposit")
        if mine.exists {
            mine.press(forDuration: 1.2)
            snap(prefix + "05-message-menu")
            let edit = app.buttons["Edit"].firstMatch
            if edit.waitForExistence(timeout: 5) {
                edit.tap()
                sleep(1)
                snap(prefix + "06-editing")
                app.buttons["Cancel editing"].firstMatch.tap()
                // Put the keyboard away again.
                app.swipeDown()
            } else {
                dismissMenu(app)
            }
        }

        // The answer with every kind of source and two versions.
        let document = app.buttons["source-chip-document"].firstMatch
        scrollUp(app, to: document)
        snap(prefix + "07-answer-sources-and-versions")
        if document.exists {
            document.tap()
            _ = app.navigationBars["Lease Lindau.pdf"].waitForExistence(timeout: 5)
            sleep(1)
            snap(prefix + "08-document-passage")
            done(app)
        }
        let memory = app.buttons["source-chip-memory"].firstMatch
        if memory.exists {
            memory.tap()
            _ = app.navigationBars["Memories used"].waitForExistence(timeout: 5)
            snap(prefix + "09-memories-used")
            done(app)
        }
        // The first version of the answer also had the project and a web page.
        let previous = app.buttons["answer-version-previous"].firstMatch
        if previous.exists {
            previous.tap()
            sleep(1)
            snap(prefix + "10-answer-first-version-all-sources")
            let project = app.buttons["source-chip-project"].firstMatch
            if project.waitForExistence(timeout: 5) {
                project.tap()
                _ = app.navigationBars["Project"].waitForExistence(timeout: 5)
                snap(prefix + "10-project-note")
                done(app)
            }
            app.buttons["answer-version-next"].firstMatch.tap()
            sleep(1)
        }
        let byModel = bubble(app, containing: "According to the lease")
        if byModel.exists {
            byModel.press(forDuration: 1.2)
            let details = app.buttons["Details"].firstMatch
            if details.waitForExistence(timeout: 5) {
                details.tap()
                _ = app.navigationBars["Answer details"].waitForExistence(timeout: 5)
                snap(prefix + "11-details-model-answer")
                done(app)
            } else {
                dismissMenu(app)
            }
        }
        let options = app.buttons["answer-version-options"].firstMatch
        if options.exists {
            options.tap()
            let delete = app.buttons["Delete this version"].firstMatch
            if delete.waitForExistence(timeout: 5) {
                delete.tap()
                sleep(1)
                snap(prefix + "12-delete-version-question")
                let cancel = app.buttons["Cancel"].firstMatch
                if cancel.exists { cancel.tap() } else { dismissMenu(app) }
                // At the largest text sizes the question fills the screen
                // down from the status bar; its free edge is at the side.
                if app.buttons["Delete this version"].firstMatch.exists {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
                    usleep(900_000)
                }
            }
        }

        // The message with several pictures and files.
        let sent = bubble(app, containing: "When does the lease end")
        scrollUp(app, to: sent)
        app.swipeDown()
        snap(prefix + "13-message-with-attachments")
        app.terminate()
    }

    @MainActor
    private func composer(arguments: [String] = [], prefix: String = "") {
        var app = launch(environment: ["AIG_TEST_CHAT_UI_ATTACH": "3,2"], arguments: arguments)
        _ = app.buttons["Attached image 1"].waitForExistence(timeout: 20)
        sleep(2)
        snap(prefix + "20-composer-attachments")
        app.textFields.firstMatch.tap()
        app.textFields.firstMatch.typeText("What do these show?")
        snap(prefix + "21-composer-attachments-keyboard")
        app.terminate()

        app = launch(environment: ["AIG_TEST_CHAT_UI_ATTACH": "8,0"], arguments: arguments)
        _ = app.buttons["Attached image 6"].waitForExistence(timeout: 20)
        sleep(1)
        snap(prefix + "22-composer-limit")
        app.terminate()

        app = launch(chat: Self.sourcesChat, environment: ["AIG_TEST_CHAT_UI_WARNING": "1"], arguments: arguments)
        _ = app.buttons["use-smaller-model"].waitForExistence(timeout: 20)
        snap(prefix + "23-smaller-model-and-document-warning")
        app.terminate()
    }

    @MainActor
    private func privateChatAndLongChat(arguments: [String] = [], prefix: String = "") {
        var app = launch(arguments: arguments)
        openList(app)
        app.buttons["New Chat"].firstMatch.press(forDuration: 1.2)
        let item = app.buttons["New Private Chat"].firstMatch
        if item.waitForExistence(timeout: 5) {
            snap(prefix + "30-new-chat-menu")
            item.tap()
            sleep(1)
        }
        closeListIfDrawer(app)
        snap(prefix + "31-private-chat-empty")
        send(app, "I live in Bregenz and I need a packing list for a hike.")
        app.swipeDown()
        snap(prefix + "32-private-chat")
        let keep = app.buttons["Keep this chat"].firstMatch
        if keep.exists {
            keep.tap()
            snap(prefix + "33-private-chat-kept")
        }
        app.terminate()

        app = launch(chat: Self.longChat, arguments: arguments)
        snap(prefix + "40-long-chat-end")
        let marker = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Earlier messages summarized")).firstMatch
        for _ in 0..<16 where !(marker.exists && marker.isHittable) {
            app.swipeDown()
            usleep(300_000)
        }
        snap(prefix + "41-summary-marker")
        let options = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@ OR label == %@", "More", "Chat options", "Chat Options")).firstMatch
        if options.waitForExistence(timeout: 5) {
            options.tap()
            sleep(1)
            snap(prefix + "42-chat-menu")
            let context = app.buttons["Context"].firstMatch
            if context.waitForExistence(timeout: 5) {
                context.tap()
                _ = app.navigationBars["Context"].waitForExistence(timeout: 5)
                snap(prefix + "43-context-meter")
                done(app)
            }
        }
        app.terminate()

        app = launch(chat: Self.longChat, environment: ["AIG_TEST_CHAT_UI_PAGE": "6"], arguments: arguments)
        let earlier = app.buttons["show-earlier-messages"].firstMatch
        // At the largest text size six messages are many screens long.
        for _ in 0..<(arguments.isEmpty ? 10 : 45) where !(earlier.exists && earlier.isHittable) {
            app.swipeDown()
            usleep(300_000)
        }
        snap(prefix + "44-show-earlier-messages")
        app.terminate()
    }

    @MainActor
    private func memoryOffer(arguments: [String] = [], prefix: String = "") {
        let app = launch(arguments: arguments)
        send(app, "I live in Unterdorf\(Int.random(in: 1000...9999)) and I need a packing list for a hike.")
        // With the largest text the bar that offers a model sits where
        // the Send button was a moment before, and the tap can open it.
        let setUp = app.navigationBars["Set Up"]
        if setUp.waitForExistence(timeout: 2) {
            for label in ["Not now", "Done"] where app.buttons[label].firstMatch.exists {
                app.buttons[label].firstMatch.tap()
                break
            }
            sleep(1)
        }
        // The offer sits under the question, above an answer that is
        // several screens long at the largest text size.
        let dismiss = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Don't remember:")).firstMatch
        app.swipeDown()
        for _ in 0..<(arguments.isEmpty ? 0 : 12) where !(dismiss.exists && dismiss.isHittable) {
            app.swipeDown()
            usleep(300_000)
        }
        snap(prefix + "50-memory-offer")
        if dismiss.exists, dismiss.isHittable { dismiss.tap() }
        app.terminate()
    }

    // MARK: - Runs

    /// The whole walk, light or dark as AIG_SHOTS_MODE says ("light",
    /// "dark"); the mode is also part of each file's name.
    @MainActor
    func testWalk() throws {
        mode = ProcessInfo.processInfo.environment["AIG_SHOTS_MODE"] ?? "light"
        sourcesAndVersions()
        composer()
        privateChatAndLongChat()
        memoryOffer()
    }

    /// The largest accessibility text size: the composer with its strip,
    /// a long message, the sheets.
    @MainActor
    func testLargestText() throws {
        mode = (ProcessInfo.processInfo.environment["AIG_SHOTS_MODE"] ?? "light") + "-largetext"
        sourcesAndVersions(arguments: Self.largestText)
        composer(arguments: Self.largestText)
        privateChatAndLongChat(arguments: Self.largestText)
        memoryOffer(arguments: Self.largestText)
    }

    /// The offer to remember alone, at the largest text size: the row
    /// with the most on one line.
    @MainActor
    func testLargestTextMemoryOffer() throws {
        mode = (ProcessInfo.processInfo.environment["AIG_SHOTS_MODE"] ?? "light") + "-largetext"
        memoryOffer(arguments: Self.largestText)
    }
}
