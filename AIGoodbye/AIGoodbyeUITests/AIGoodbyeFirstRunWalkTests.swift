//
//  AIGoodbyeFirstRunWalkTests.swift
//  AIGoodbyeUITests
//
//  A new user's first quarter of an hour, on a new install: the terms,
//  the setup with its one suggested model, the first question while that
//  model is still downloading, the first answer, a project with a note, a
//  private chat, and Settings. Each step is checked and photographed
//  (attached to the result; also written to AIG_REPORT_DIR when given, as
//  TEST_RUNNER_AIG_REPORT_DIR on the command line), so the walk can be
//  looked at on the smallest iPhone and on an iPad after every change.
//
//  It needs a new install (the terms are shown once) and skips itself on
//  anything else. The download is the real pipeline
//  (AIG_SIM_TEST_DOWNLOAD) and is stopped after a few seconds; the answer
//  comes from the Simulator's canned engine.
//

import XCTest

final class AIGoodbyeFirstRunWalkTests: XCTestCase {

    private var step = 0

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        step += 1
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let directory = ProcessInfo.processInfo.environment["AIG_REPORT_DIR"], !directory.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let file = URL(fileURLWithPath: directory).appendingPathComponent(String(format: "%02d-%@.png", step, name))
        try? shot.pngRepresentation.write(to: file)
    }

    @MainActor
    private func makeApp(download: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        // No Apple Intelligence: the path of every device without it,
        // and the same on every Simulator. A phone's memory, so the
        // suggestion is a phone's and not this Mac's.
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_MEMORY_LIMIT_GB"] = "8"
        if download { app.launchEnvironment["AIG_SIM_TEST_DOWNLOAD"] = "1" }
        return app
    }

    @MainActor
    private func openList(_ app: XCUIApplication) {
        let newChat = app.listNewChatButton
        if newChat.exists, newChat.isHittable, newChat.frame.minX >= 0 { return }
        app.buttons["Chats menu"].firstMatch.tap()
        XCTAssertTrue(newChat.waitForExistence(timeout: 10), "The chat list opens")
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

    @MainActor
    func testANewUsersFirstQuarterOfAnHour() throws {
        var app = makeApp(download: true)
        app.launch()

        // 1. The terms.
        let agree = app.buttons["Agree and Continue"].firstMatch
        // A first launch can take a while on a busy Mac; a chat on
        // screen instead says at once that this is no new install.
        let chat = app.buttons["Chats menu"].firstMatch
        for _ in 0..<120 where !agree.exists && !chat.exists { usleep(500_000) }
        guard agree.waitForExistence(timeout: 2) else {
            throw XCTSkip("not a new install: delete the app from this Simulator to walk the first run")
        }
        XCTAssertTrue(agree.isHittable, "The way on is on the first screen, without scrolling")
        snap(app, "terms")
        agree.tap()

        // 2. Setup: what for, then one suggestion.
        XCTAssertTrue(app.navigationBars["Set Up"].waitForExistence(timeout: 8), "Setup follows the terms")
        XCTAssertTrue(app.staticTexts["What do you want to do?"].exists)
        let suggest = app.buttons["Show My Suggestion"].firstMatch
        XCTAssertTrue(suggest.exists && suggest.isHittable, "The way on is on screen without scrolling")
        snap(app, "setup-goals")
        suggest.tap()
        XCTAssertTrue(app.staticTexts["Our suggestion for this device"].waitForExistence(timeout: 5))
        let download = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download '")).firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 5), "The suggestion ends in one Download button")
        snap(app, "setup-suggestion")
        if !download.isHittable { app.swipeUp() }
        snap(app, "setup-suggestion-download")
        download.tap()
        XCTAssertTrue(app.navigationBars["Set Up"].waitForNonExistence(timeout: 8), "Setup closes when the download starts")

        // 3. The chat, with the model on its way.
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "The chat is there to type into at once")
        let chip = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Downloading")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 30), "The chat says the model is downloading")
        snap(app, "chat-while-downloading")

        // 4. The first question, asked before the model is there.
        field.tap()
        field.typeText("What can you help me with?")
        snap(app, "first-question-typed")
        app.buttons["Send message"].firstMatch.tap()
        let asked = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "You said: What can you help me with")).firstMatch
        XCTAssertTrue(asked.waitForExistence(timeout: 10), "The question is in the chat while the model downloads")
        // The download was agreed to in setup: it is not asked again.
        XCTAssertFalse(app.buttons["Download"].waitForExistence(timeout: 3), "Setup's yes covers the first message")
        sleep(2)
        snap(app, "first-question-waiting")
        if app.keyboards.firstMatch.exists { app.swipeDown(velocity: .slow) }
        sleep(1)
        snap(app, "first-question-waiting-keyboard-down")

        // 5. The first answer. The Simulator cannot run the model, so
        // the download is stopped here and the canned engine answers.
        let stop = app.buttons["Stop generating"].firstMatch
        if stop.exists { stop.tap() }
        sleep(1)
        snap(app, "download-stopped")
        app.terminate()
        app = makeApp(download: false)
        app.launch()
        XCTAssertTrue(app.buttons["Chats menu"].waitForExistence(timeout: 15), "A second launch opens on the chat, not on the terms")
        XCTAssertFalse(app.buttons["Agree and Continue"].exists)
        snap(app, "second-launch")
        let composer = app.textFields.firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("Give me three tips for a calm morning.")
        app.buttons["Send message"].firstMatch.tap()
        let consent = app.buttons["Download"].firstMatch
        if consent.waitForExistence(timeout: 3) { consent.tap() }
        let answer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Assistant said:", "calm morning")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 60), "The first answer arrives")
        XCTAssertTrue(app.buttons["Stop generating"].waitForNonExistence(timeout: 60))
        if app.keyboards.firstMatch.exists { app.swipeDown(velocity: .slow) }
        sleep(1)
        snap(app, "first-answer")

        // 6. A project, and a note in it.
        openList(app)
        snap(app, "chat-list")
        let newProject = app.buttons["New Project"].firstMatch
        XCTAssertTrue(newProject.waitForExistence(timeout: 5), "The list offers a new project")
        newProject.tap()
        let name = app.textFields["Project name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "A new project asks for its name")
        name.typeText("Trip to Lindau")
        snap(app, "project-name")
        app.buttons["Create"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Trip to Lindau"].waitForExistence(timeout: 8), "The new project's screen opens")
        snap(app, "project-new")
        let note = app.descendants(matching: .any).matching(identifier: "memory-add-field").firstMatch
        for _ in 0..<5 where !(note.exists && note.isHittable) { app.swipeUp() }
        XCTAssertTrue(note.exists, "A project has a field for notes")
        snap(app, "project-note-field")
        note.tap()
        note.typeText("We travel by train and arrive on a Friday")
        app.buttons["Add memory"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["We travel by train and arrive on a Friday"].firstMatch.waitForExistence(timeout: 5), "The note is listed")
        if app.keyboards.firstMatch.exists { app.swipeDown(velocity: .slow) }
        snap(app, "project-note-added")
        app.sheetCloseButton.tap()
        sleep(1)

        // 7. A private chat.
        openList(app)
        let privateChat = app.buttons["new-private-chat"].firstMatch
        XCTAssertTrue(privateChat.waitForExistence(timeout: 5), "A private chat is offered beside New Chat")
        privateChat.tap()
        sleep(1)
        closeListIfDrawer(app)
        let header = app.descendants(matching: .any).matching(identifier: "private-chat-header").firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 10), "A private chat says that it is one")
        snap(app, "private-chat")

        // 8. Settings.
        openList(app)
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.buttons["settings-model"].waitForExistence(timeout: 8), "Settings opens")
        let feedback = app.buttons["settings-feedback"].firstMatch
        XCTAssertTrue(feedback.exists && feedback.isHittable, "Send Feedback is on the first screen of Settings")
        snap(app, "settings")
        app.swipeUp()
        snap(app, "settings-end")
        app.swipeDown()
        app.buttons["settings-model"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Models"].waitForExistence(timeout: 8), "The model row opens Models")
        sleep(1)
        snap(app, "settings-models")
    }
}
