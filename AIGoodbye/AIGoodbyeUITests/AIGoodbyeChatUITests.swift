//
//  AIGoodbyeChatUITests.swift
//  AIGoodbyeUITests
//
//  The chat screen's 4.0 features, the way a person uses them: several
//  attachments in one message, editing a message and flipping between
//  its versions, the versions of an answer, the chips for an answer's
//  sources, the details sheet and the answer speed, a private chat, and
//  the memory offer, the used-memories chip, the summary marker and the
//  context meter that came a wave earlier without a test.
//
//  Runs against the Simulator's echo engine. The sample chats are made by
//  the app itself at launch (AIG_TEST_CHAT_UI=1, see ChatUITestContent),
//  fresh every time, so a test may delete or edit what it finds.
//

import XCTest

final class AIGoodbyeChatUITests: XCTestCase {

    /// `ChatUITestContent.sourcesChatId` and `.longChatId`.
    static let sourcesChat = "C0000000-0000-4000-8000-000000000001"
    static let longChat = "C0000000-0000-4000-8000-000000000002"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Helpers

    /// Launches on the chat with this id; without one, on a blank chat (an
    /// id nothing has is what "no chat to restore" looks like).
    @MainActor
    private func launch(
        chat: String? = nil, environment: [String: String] = [:], arguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_TEST_CHAT_UI"] = "1"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        // For looking into the transcript (see `TranscriptProbe` in the
        // app): the lazy stack, and a log that says when the main thread
        // stops answering. Set on the test runner, as
        // TEST_RUNNER_AIG_TEST_CHAT_UI_LAZY=1 and so on.
        for key in ["AIG_TEST_CHAT_UI_LAZY", "AIG_TEST_CHAT_UI_LOG"] {
            if let value = ProcessInfo.processInfo.environment[key] { app.launchEnvironment[key] = value }
        }
        app.launchArguments += ["-lastConversationId", chat ?? UUID().uuidString] + arguments
        app.launch()
        let agree = app.buttons["Agree and Continue"]
        if agree.waitForExistence(timeout: 4) { agree.tap() }
        if app.navigationBars["Set Up"].waitForExistence(timeout: 3) {
            for label in ["Not Now", "Close"] where app.buttons[label].firstMatch.exists {
                app.buttons[label].firstMatch.tap()
                break
            }
            _ = app.navigationBars["Set Up"].waitForNonExistence(timeout: 5)
        }
        XCTAssertTrue(app.buttons["Chats menu"].waitForExistence(timeout: 15))
        return app
    }

    /// Anything on screen with this accessibility identifier.
    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// A message bubble by how its spoken label begins ("You said: ...",
    /// "Assistant said: ..."). Not by type: a bubble with a code block is a
    /// button, one without is plain text.
    @MainActor
    private func bubble(_ app: XCUIApplication, beginning: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", beginning)).firstMatch
    }

    /// The transcript opens at its end and is lazy: what is above only
    /// exists once scrolled to.
    @MainActor
    private func scrollUp(_ app: XCUIApplication, to element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        // A short way at a time, until it stands between the title bar
        // and the composer. The transcript scrolls under the composer's
        // glass, and XCUITest calls what lies under it hittable: a tap
        // there lands on the composer. (A swipe would fling a short chat
        // to its top and leave the element under that glass.)
        let field = app.textFields.firstMatch
        for _ in 0..<12 {
            guard element.exists else {
                app.swipeDown()
                usleep(400_000)
                continue
            }
            let composerTop = field.exists ? field.frame.minY - 90 : app.frame.maxY
            if element.isHittable, element.frame.minY > 150, element.frame.maxY < composerTop { break }
            let isUnderTheComposer = element.frame.maxY >= composerTop
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: isUnderTheComposer ? 0.2 : 0.5))
            from.press(forDuration: 0.1, thenDragTo: to)
            usleep(400_000)
        }
        XCTAssertTrue(element.waitForExistence(timeout: 12), "Should be reachable by scrolling up", file: file, line: line)
    }

    /// Scrolls back until `element` is clear of the title bar: the
    /// transcript follows a finished answer to its end, and what stands
    /// under the question (the offer to remember) is then above the
    /// screen's top. A tap there would land on the bar.
    @MainActor
    private func bringDown(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<6 where !element.exists || element.frame.minY < 150 {
            app.swipeDown()
            usleep(500_000)
        }
    }

    @MainActor
    private func scrollDown(_ app: XCUIApplication, to element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<8 where !(element.exists && element.isHittable) {
            app.swipeUp()
            usleep(400_000)
        }
        XCTAssertTrue(element.waitForExistence(timeout: 12), "Should be reachable by scrolling down", file: file, line: line)
    }

    /// Settings is left by the system's close button since the design
    /// pass (it used to be a "Done" checkmark).
    @MainActor
    private func closeSettings(_ app: XCUIApplication) {
        // From a screen inside Settings, back to its list first: the
        // close button is in the list's bar.
        let back = app.navigationBars["Advanced"].buttons.element(boundBy: 0)
        if back.exists {
            back.tap()
            usleep(600_000)
        }
        let button = app.buttons["Close"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        usleep(600_000)
    }

    @MainActor
    private func done(_ app: XCUIApplication) {
        let button = app.sheetCloseButton
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        usleep(600_000)
    }

    /// Type and send, and wait for the answer to this message (the echo
    /// quotes it). The first message to a model asks for its download
    /// once (the Simulator never downloads; the echo engine answers).
    @MainActor
    private func sendAndWait(
        _ app: XCUIApplication, _ text: String, button: String = "Send message", expecting: String? = nil
    ) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
        let sendButton = app.buttons[button]
        XCTAssertTrue(sendButton.waitForExistence(timeout: 12))
        sendButton.tap()
        let download = app.buttons["Download"]
        if download.waitForExistence(timeout: 4) { download.tap() }
        // Not the Stop button: on a busy Mac the answer can be complete
        // before the look for "Download" has timed out.
        // (What the app answers itself quotes nothing: `expecting` then
        // says what its answer contains.)
        let quoted = expecting ?? String(text.trimmingCharacters(in: .whitespaces).suffix(28))
        let answer = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@", "Assistant said:", quoted)).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 90), "The answer should quote the message")
        XCTAssertTrue(app.buttons["Stop generating"].waitForNonExistence(timeout: 60), "Generation should finish")
    }

    /// A SwiftUI Toggle in a Form is a row with the switch inside it.
    @MainActor
    private func flip(_ toggle: XCUIElement) {
        let knob = toggle.switches.firstMatch
        if knob.exists {
            knob.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        usleep(500_000)
    }

    @MainActor
    private func listIsOpen(_ app: XCUIApplication) -> Bool {
        let newChat = app.listNewChatButton
        return newChat.exists && newChat.frame.minX >= 0
    }

    @MainActor
    private func openList(_ app: XCUIApplication) {
        if listIsOpen(app) { return }
        app.buttons["Chats menu"].firstMatch.tap()
        XCTAssertTrue(app.listNewChatButton.waitForExistence(timeout: 20))
        sleep(1)
        XCTAssertTrue(listIsOpen(app), "The list should be open")
    }

    @MainActor
    private func closeListIfDrawer(_ app: XCUIApplication) {
        let close = app.buttons["Close menu"].firstMatch
        if close.exists && close.isHittable {
            close.tap()
            sleep(1)
        }
    }

    /// A chat row in the list that mentions `text` (the chat behind the
    /// drawer has the same text, off to the right).
    @MainActor
    private func listRow(_ app: XCUIApplication, containing text: String) -> XCUIElement? {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let candidates = app.buttons.matching(predicate).allElementsBoundByIndex
            + app.staticTexts.matching(predicate).allElementsBoundByIndex
        return candidates.first { $0.exists && $0.isHittable && $0.frame.minX >= 0 && $0.frame.minX < 120 }
    }

    @MainActor
    private func startPrivateChat(_ app: XCUIApplication) {
        openList(app)
        // The button beside New Chat (the same is in New Chat's menu on
        // a touch and hold).
        let item = app.buttons["new-private-chat"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 20), "A private chat is offered beside New Chat")
        item.tap()
        sleep(1)
        closeListIfDrawer(app)
        XCTAssertTrue(element(app, "private-chat-header").waitForExistence(timeout: 20), "A private chat is marked")
    }

    // MARK: - Sources

    @MainActor
    func testSourceChipsOpenWhatTheAnswerRestsOn() throws {
        let app = launch(chat: Self.sourcesChat)

        // The calculation the app did itself.
        let tool = app.buttons["source-chip-tool"].firstMatch
        XCTAssertTrue(tool.waitForExistence(timeout: 10), "The app's own answer names its tool")
        XCTAssertTrue(tool.label.contains("Calculator"))
        tool.tap()
        XCTAssertTrue(app.navigationBars["Worked Out by the App"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["3 × 890"].waitForExistence(timeout: 12), "The sheet shows what was calculated")
        XCTAssertTrue(app.staticTexts["3 × 890 = 2,670."].exists, "And the result")
        done(app)

        // The document, opened at the quoted passage.
        let document = app.buttons["source-chip-document"].firstMatch
        scrollUp(app, to: document)
        XCTAssertTrue(document.label.contains("Lease Lindau.pdf"))
        XCTAssertTrue(document.label.contains("Page 2"), "The chip says where the quote stands")
        document.tap()
        XCTAssertTrue(app.navigationBars["Lease Lindau.pdf"].waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "document-passage-found").waitForExistence(timeout: 20),
                      "The quoted passage was found in the stored text")
        let text = app.textViews["document-passage-text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        XCTAssertTrue((text.value as? String)?.contains("ends on 28 February 2029") == true,
                      "The viewer shows the document's own text")
        done(app)

        // The memories, together.
        let memory = app.buttons["source-chip-memory"].firstMatch
        XCTAssertTrue(memory.waitForExistence(timeout: 20))
        XCTAssertTrue(memory.label.contains("Used 2 memories"))
        memory.tap()
        XCTAssertTrue(app.navigationBars["Memories Used"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["I prefer short answers."].exists)
        XCTAssertTrue(app.staticTexts["I am moving to Lindau in March 2027."].exists)
        done(app)

        // The first version of this answer also had the project's
        // instructions and a web page: its sources come back with it.
        app.buttons["answer-version-previous"].firstMatch.tap()
        let project = app.buttons["source-chip-project"].firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 20))
        project.tap()
        XCTAssertTrue(app.navigationBars["Project"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Answer briefly")).firstMatch
            .waitForExistence(timeout: 12), "The project's instructions are shown")
        done(app)

        // The web page has a chip of its own (opening it goes online).
        let web = app.buttons["source-chip-web"].firstMatch
        XCTAssertTrue(web.exists)
        XCTAssertTrue(web.label.contains("Lindau (Wikipedia)"))
    }

    // MARK: - Versions of an answer

    /// The first version of the sample answer (its label keeps the
    /// Markdown while VoiceOver is off, so it is found by what follows).
    @MainActor
    private func firstVersion(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@", "Assistant said: The lease", "It began on 1 March 2027")).firstMatch
    }

    @MainActor
    func testAnswerVersionsFlipAndOneCanBeDeleted() throws {
        let app = launch(chat: Self.sourcesChat)
        let position = app.staticTexts["answer-version"].firstMatch
        scrollUp(app, to: position)
        XCTAssertEqual(position.label, "Version 2 of 2")
        XCTAssertTrue(bubble(app, beginning: "Assistant said: According to the lease").exists)
        XCTAssertFalse(app.buttons["answer-version-next"].firstMatch.isEnabled, "Nothing after the last version")

        app.buttons["answer-version-previous"].firstMatch.tap()
        XCTAssertTrue(firstVersion(app).waitForExistence(timeout: 20), "The earlier answer is shown again")
        XCTAssertEqual(app.staticTexts["answer-version"].firstMatch.label, "Version 1 of 2")
        // Its own sources came back with it: the second version had no web page.
        XCTAssertTrue(app.buttons["source-chip-web"].firstMatch.waitForExistence(timeout: 12))

        app.buttons["answer-version-next"].firstMatch.tap()
        XCTAssertTrue(bubble(app, beginning: "Assistant said: According to the lease").waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["source-chip-web"].firstMatch.waitForNonExistence(timeout: 12))

        // Delete the version on screen: the other one stays, with no control.
        app.buttons["answer-version-options"].firstMatch.tap()
        let delete = app.buttons["Delete This Version"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 20))
        delete.tap()
        let confirm = app.buttons["Delete This Version"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 20), "Deleting asks first")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["answer-version"].firstMatch.waitForNonExistence(timeout: 20))
        XCTAssertTrue(firstVersion(app).waitForExistence(timeout: 20))
    }

    // MARK: - Edit and resend

    @MainActor
    func testEditingAMessageStartsAVersionAndTheVersionsFlip() throws {
        let app = launch(chat: Self.sourcesChat)
        let position = app.staticTexts["message-version"].firstMatch
        XCTAssertTrue(position.waitForExistence(timeout: 10), "An edited message shows its versions")
        XCTAssertEqual(position.label, "Version 2 of 2")
        XCTAssertTrue(bubble(app, beginning: "You said: How much is the deposit").exists)

        // The first wording, with its own answer.
        app.buttons["message-version-previous"].firstMatch.tap()
        XCTAssertTrue(bubble(app, beginning: "You said: How much is one month of rent?").waitForExistence(timeout: 20))
        XCTAssertTrue(bubble(app, beginning: "Assistant said: One month of rent is 890 euros.").exists,
                      "The answers of that version came back with it")
        XCTAssertEqual(app.staticTexts["message-version"].firstMatch.label, "Version 1 of 2")

        // Open it in the composer and back out again.
        bubble(app, beginning: "You said: How much is one month of rent?").press(forDuration: 1.2)
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 20), "A message of the user's can be edited")
        edit.tap()
        XCTAssertTrue(element(app, "editing-bar").waitForExistence(timeout: 20))
        let field = app.textFields.firstMatch
        XCTAssertEqual(field.value as? String, "How much is one month of rent?")
        app.buttons["Cancel editing"].firstMatch.tap()
        XCTAssertTrue(element(app, "editing-bar").waitForNonExistence(timeout: 20))
        XCTAssertNotEqual(field.value as? String, "How much is one month of rent?", "The composer is emptied again")

        // Edit and send: a third version, answered.
        bubble(app, beginning: "You said: How much is one month of rent?").press(forDuration: 1.2)
        XCTAssertTrue(edit.waitForExistence(timeout: 20))
        edit.tap()
        XCTAssertTrue(element(app, "editing-bar").waitForExistence(timeout: 20))
        // (With the lease attached the echo quotes its passages: the
        // answer is waited for by what it always begins with.)
        sendAndWait(app, " And two months?", button: "Send edited message", expecting: "Simulator test mode")
        XCTAssertTrue(bubble(app, beginning: "You said: How much is one month of rent? And two months?").waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "editing-bar").waitForNonExistence(timeout: 12))
        let after = app.staticTexts["message-version"].firstMatch
        scrollUp(app, to: after)
        XCTAssertEqual(after.label, "Version 3 of 3", "Nothing was lost: the two earlier versions are still there")

        // And the one before is exactly as it was.
        app.buttons["message-version-previous"].firstMatch.tap()
        XCTAssertTrue(bubble(app, beginning: "You said: How much is the deposit").waitForExistence(timeout: 20))
        XCTAssertTrue(bubble(app, beginning: "Assistant said: 3 × 890 = 2,670.").waitForExistence(timeout: 20))
    }

    // MARK: - Details and speed

    @MainActor
    func testMessageDetailsSayWhoAnsweredAndHowFast() throws {
        let app = launch(chat: Self.sourcesChat, environment: ["AIG_TEST_CHAT_UI_SPEED": "1"])

        // The app's own answer.
        let byApp = bubble(app, beginning: "Assistant said: 3 × 890 = 2,670.")
        XCTAssertTrue(byApp.waitForExistence(timeout: 10))
        byApp.press(forDuration: 1.2)
        let details = app.buttons["Details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 20))
        details.tap()
        XCTAssertTrue(app.navigationBars["Answer Details"].waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "details-author").label.contains("The app's calculator"),
                      "The sheet says which part of the app answered")
        done(app)

        // The model's answer: its model, its speed, the wait for the first word.
        let byModel = bubble(app, beginning: "Assistant said: According to the lease")
        scrollUp(app, to: byModel)
        XCTAssertTrue((byModel.value as? String)?.contains("tok/s") == true,
                      "With the setting on, the speed stands beside the time")
        byModel.press(forDuration: 1.2)
        XCTAssertTrue(details.waitForExistence(timeout: 20))
        details.tap()
        XCTAssertTrue(app.navigationBars["Answer Details"].waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "details-author").label.contains("Qwen3.5 4B"))
        XCTAssertTrue(element(app, "details-speed").label.contains("tokens per second"))
        // The sheet opens at half height; the rest of the list is below.
        let firstWord = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Time to first word")).firstMatch
        let copy = app.buttons["details-copy-markdown"].firstMatch
        for _ in 0..<4 where !(firstWord.exists && copy.exists && copy.isHittable) {
            app.swipeUp()
            usleep(500_000)
        }
        XCTAssertTrue(firstWord.exists, "The wait for the first word is shown when it was measured")
        XCTAssertTrue(copy.exists)
        copy.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "Copied")).firstMatch.waitForExistence(timeout: 12),
                      "Copying is confirmed")
        done(app)
    }

    @MainActor
    func testAnswerSpeedIsOffByDefaultAndSwitchedOnInSettings() throws {
        let app = launch(chat: Self.sourcesChat)
        let answer = bubble(app, beginning: "Assistant said: 3 × 890 = 2,670.")
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        let byModel = bubble(app, beginning: "Assistant said: According to the lease")
        scrollUp(app, to: byModel)
        XCTAssertFalse((byModel.value as? String)?.contains("tok/s") == true, "No speed unless asked for")

        openList(app)
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        XCTAssertTrue(app.buttons["settings-model"].waitForExistence(timeout: 20), "Settings should open")
        // The switch is on Settings > Advanced since the list was regrouped.
        let advanced = app.buttons["settings-advanced"].firstMatch
        scrollDown(app, to: advanced)
        advanced.tap()
        let toggle = app.switches["Show Answer Speed"].firstMatch
        scrollDown(app, to: toggle)
        // A run that stopped half way can leave the switch showing on while
        // the launch has reset the stored value: off first, then on, so the
        // switch and the stored value agree.
        if (toggle.value as? String) == "1" { flip(toggle) }
        flip(toggle)
        XCTAssertEqual(toggle.value as? String, "1")
        closeSettings(app)
        closeListIfDrawer(app)

        XCTAssertTrue(byModel.waitForExistence(timeout: 20))
        XCTAssertTrue((byModel.value as? String)?.contains("tok/s") == true, "The speed appears beside the time")

        // Back off, as it was found.
        openList(app)
        settings.tap()
        XCTAssertTrue(app.buttons["settings-model"].waitForExistence(timeout: 20))
        scrollDown(app, to: advanced)
        advanced.tap()
        scrollDown(app, to: toggle)
        flip(toggle)
        XCTAssertEqual(toggle.value as? String, "0")
        closeSettings(app)
    }

    // MARK: - Several attachments

    @MainActor
    func testSeveralAttachmentsWaitInTheComposerAndGoOutWithTheMessage() throws {
        let app = launch(environment: ["AIG_TEST_CHAT_UI_ATTACH": "3,2"])
        XCTAssertTrue(element(app, "composer-attachments").waitForExistence(timeout: 15), "The strip shows what is attached")
        XCTAssertTrue(app.buttons["Attached image 1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Attached image 3"].exists)
        XCTAssertTrue(element(app, "composer-attachments").descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Attached document: House rules.txt")).firstMatch
            .waitForExistence(timeout: 10), "Files are named")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "The model looks at the first picture")).firstMatch.exists,
                      "The composer says which picture the model will see")
        // Send is there for attachments alone.
        XCTAssertTrue(app.buttons["Send message"].exists)

        // Each has its own remove button.
        app.buttons["Remove attached image 3"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Attached image 3"].waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Attached image 2"].exists)

        sendAndWait(app, "What do these show?")
        XCTAssertTrue(element(app, "composer-attachments").waitForNonExistence(timeout: 20), "The composer is empty again")
        let sent = bubble(app, beginning: "You said: What do these show?")
        scrollUp(app, to: sent)
        XCTAssertTrue(sent.label.contains("with 4 attachments"), "The message carries all of them: \(sent.label)")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "An image was attached")).firstMatch.exists
            || bubble(app, beginning: "Assistant said:").label.contains("An image was attached"),
                      "The model was handed the first picture")
    }

    @MainActor
    func testTheAttachmentLimitIsSaid() throws {
        let app = launch(environment: ["AIG_TEST_CHAT_UI_ATTACH": "8,0"])
        XCTAssertTrue(app.buttons["Attached image 6"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Attached image 7"].exists, "No more than six")
        let notice = element(app, "composer-notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 20), "What was left out is said")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "up to 6 attachments")).firstMatch.exists)
    }

    // MARK: - Private chat

    @MainActor
    func testAPrivateChatIsMarkedAndGoneWhenLeft() throws {
        let app = launch()
        startPrivateChat(app)
        XCTAssertTrue(app.navigationBars["Private Chat"].exists, "The title says so too")

        sendAndWait(app, "I live in Bregenzerwald-Unterdorf and I need a packing list for a hike.")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Remember:")).firstMatch.exists,
                       "Nothing from a private chat is offered to memory")

        // Not listed while it is open...
        openList(app)
        XCTAssertNil(listRow(app, containing: "Bregenzerwald-Unterdorf"), "A private chat is not in the list")
        // ...and gone once it is left.
        app.listNewChatButton.tap()
        sleep(1)
        closeListIfDrawer(app)
        XCTAssertTrue(element(app, "private-chat-header").waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Start a Chat"].waitForExistence(timeout: 20))
        openList(app)
        XCTAssertNil(listRow(app, containing: "Bregenzerwald-Unterdorf"))
        closeListIfDrawer(app)
    }

    @MainActor
    func testAPrivateChatCanBeKept() throws {
        let app = launch()
        startPrivateChat(app)
        let marker = "Tell me about Konstanz \(Int.random(in: 1000...9999))"
        sendAndWait(app, marker)

        app.buttons["Keep This Chat"].firstMatch.tap()
        XCTAssertTrue(element(app, "private-chat-header").waitForNonExistence(timeout: 20), "It is an ordinary chat now")
        XCTAssertTrue(app.staticTexts["This chat is now kept like any other."].waitForExistence(timeout: 20))

        openList(app)
        XCTAssertNotNil(listRow(app, containing: marker), "A kept chat is listed like any other")
        app.listNewChatButton.tap()
        sleep(1)
        openList(app)
        XCTAssertNotNil(listRow(app, containing: marker), "And it stays after it is left")
        closeListIfDrawer(app)
    }

    // MARK: - Memory in the chat

    @MainActor
    func testAMemoryIsOfferedSavedAndThenNamedUnderTheAnswerThatUsedIt() throws {
        let app = launch()
        let town = "Unterdorf\(Int.random(in: 1000...9999))"
        sendAndWait(app, "I live in \(town) and I need a packing list for a hike.")

        // The offer, with both ways out.
        let offer = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Remember:", town)).firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 20), "Something worth remembering is offered under the message")
        let save = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Save to memory:")).firstMatch
        XCTAssertTrue(save.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Don't remember:")).firstMatch.exists)
        XCTAssertGreaterThanOrEqual(save.frame.height, 44, "Save is a full-size target")

        bringDown(app, save)
        save.tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout: 20), "The offer goes once it is taken")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Saved to memory:", town)).firstMatch
            .waitForExistence(timeout: 20), "And the app says what it saved")

        // The next answer that uses it says so.
        sendAndWait(app, "What do you know about \(town), where I live?")
        let chip = app.buttons["source-chip-memory"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 20), "The answer names the memory it was given")
        XCTAssertTrue(chip.label.contains("Used 1 memory") || chip.label.contains("memories"))
        chip.tap()
        XCTAssertTrue(app.navigationBars["Memories Used"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", town)).firstMatch.exists)
        done(app)

        // Forget it again: the app's own memory command.
        sendAndWait(app, "Forget that I live in \(town)", expecting: town)
    }

    @MainActor
    func testADismissedMemoryOfferSavesNothing() throws {
        let app = launch()
        let town = "Oberdorf\(Int.random(in: 1000...9999))"
        sendAndWait(app, "I live in \(town) and I need a packing list for a hike.")
        let offer = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Remember:", town)).firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 20))
        let dismiss = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Don't remember:")).firstMatch
        bringDown(app, dismiss)
        dismiss.tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Saved to memory:")).firstMatch.exists)
    }

    // MARK: - A long chat

    @MainActor
    func testALongChatShowsWhereItsSummaryEndsAndHowFullTheWindowIs() throws {
        let app = launch(chat: Self.longChat)
        let newest = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Assistant said:", "Week 7")).firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 10))
        // On screen, not merely in the chat: every row of the transcript
        // exists whether or not it is scrolled to.
        XCTAssertTrue(newest.isHittable, "The chat opens at its newest message")

        // The marker stands in front of the first message still read word
        // for word, somewhere above.
        let marker = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Earlier messages summarized")).firstMatch
        for _ in 0..<14 where !(marker.exists && marker.isHittable) {
            app.swipeDown()
            usleep(300_000)
        }
        XCTAssertTrue(marker.exists, "The marker shows where the summary ends")
        // The messages above it are still in the chat for the user.
        app.swipeDown()
        app.swipeDown()
        XCTAssertTrue(bubble(app, beginning: "You said: Part").exists, "Nothing is hidden from the user")

        // The context meter, from the chat's menu.
        let options = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@ OR label == %@", "More", "Chat options", "Chat Options")).firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 20))
        options.tap()
        let context = app.buttons["Chat Length"].firstMatch
        XCTAssertTrue(context.waitForExistence(timeout: 20))
        context.tap()
        XCTAssertTrue(app.navigationBars["Chat Length"].waitForExistence(timeout: 20))
        let used = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "tokens used")).firstMatch
        XCTAssertTrue(used.waitForExistence(timeout: 12), "The meter says how much of the window is used")
        XCTAssertFalse(used.label.hasPrefix("0 of"), "A chat with messages uses some of it: \(used.label)")
        XCTAssertTrue(app.staticTexts["Earlier messages summarized"].exists, "And that older messages are summarized")
        done(app)

        // Rename, from the same menu, opens on the chat's present name.
        options.tap()
        let rename = app.buttons["Rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 20))
        rename.tap()
        XCTAssertTrue(app.navigationBars["Rename Chat"].waitForExistence(timeout: 20))
        let name = app.textFields["Chat name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 12))
        XCTAssertTrue((name.value as? String)?.hasPrefix("Part 1 of the plan") == true,
                      "The field holds the chat's name: \(String(describing: name.value))")
        // A sheet that edits is left by the close button since 4.0; it
        // was the word Cancel.
        done(app)
    }

    @MainActor
    func testAVeryLongChatShowsItsNewestMessagesAndTheEarlierOnesOnRequest() throws {
        // A page of six instead of eighty, so the sample chat is "very long".
        let app = launch(chat: Self.longChat, environment: ["AIG_TEST_CHAT_UI_PAGE": "6"])
        let newest = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Assistant said:", "Week 7")).firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 10))
        XCTAssertTrue(newest.isHittable, "The chat still opens at its newest message")
        let oldest = bubble(app, beginning: "You said: Part 1 of the plan")
        XCTAssertFalse(oldest.exists, "The oldest messages are not built until asked for")

        let earlier = app.buttons["show-earlier-messages"].firstMatch
        XCTAssertTrue(earlier.exists, "There is a way to the earlier messages")
        // A page at a time, until there is nothing earlier left: by
        // scrolling back, which brings the page before by itself, and
        // by the button wherever it is in reach.
        for _ in 0..<16 where earlier.exists {
            if earlier.isHittable { earlier.tap() } else { app.swipeDown() }
            usleep(700_000)
        }
        XCTAssertFalse(earlier.exists, "The button goes when everything is shown")
        XCTAssertTrue(oldest.waitForExistence(timeout: 12), "Every message of the chat can be reached")
        // The newest are still there, and a new message still lands at the end.
        XCTAssertTrue(newest.exists)
    }

    // MARK: - After an accessibility scroll

    /// The steps that hung the app while the transcript was a lazy stack
    /// (see `ChatView.scrollToEnd`): the transcript is scrolled through
    /// accessibility, which is what XCUITest does to tap a row that is
    /// off screen, and then a message is sent.
    @MainActor
    func testSendingAfterTheTranscriptWasScrolledThroughAccessibilityStillAnswers() throws {
        let app = launch()
        sendAndWait(app, "Tell me about Lindau")
        // The question is above the screen now: tapping it makes
        // XCUITest scroll to it first. (The tap itself does nothing.)
        let question = bubble(app, beginning: "You said: Tell me about Lindau")
        XCTAssertTrue(question.exists)
        question.tap()
        sendAndWait(app, "And about the town of Bregenz across the lake?")
        question.tap()
        sendAndWait(app, "And about Konstanz?")
        XCTAssertTrue(app.textFields.firstMatch.isHittable, "The app is still answering to touch")
    }

    // MARK: - What can go wrong

    @MainActor
    func testAModelThatDidNotFitOffersTheSmallerOneAndAnUnreadDocumentIsSaid() throws {
        let app = launch(chat: Self.sourcesChat, environment: ["AIG_TEST_CHAT_UI_WARNING": "1"])
        let smaller = app.buttons["use-smaller-model"].firstMatch
        XCTAssertTrue(smaller.waitForExistence(timeout: 15), "The error offers the next smaller model")
        XCTAssertTrue(smaller.label.hasPrefix("Use "), smaller.label)
        XCTAssertGreaterThanOrEqual(smaller.frame.height, 44)
        let warning = element(app, "document-warning")
        XCTAssertTrue(warning.exists, "A document the answer could not use is named")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Lease Lindau.pdf")).firstMatch.exists)
        // It can be put away.
        warning.buttons["Dismiss"].firstMatch.tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 20))
    }
}
