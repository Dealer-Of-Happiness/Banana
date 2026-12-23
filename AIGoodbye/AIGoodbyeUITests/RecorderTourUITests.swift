//
//  RecorderTourUITests.swift
//  AIGoodbyeUITests
//
//  A walk through the recordings screens with a screenshot at each stop:
//  the list with "Ask Your Recordings", a search with the passage it found,
//  a recording whose transcription failed ("Try Again"), the export menu,
//  and a question asked across all transcripts.
//
//  The recordings are seeded by the app itself (`RecorderTourContent`,
//  AIG_TEST_RECORDINGS=1; titles below, invented): the Simulator cannot
//  record speech, and for as long as the tour needed a library filled by
//  hand it skipped itself everywhere. It runs in a normal test run now.
//  The pictures are attached to the result, and also written to a folder
//  when one is given:
//
//      TEST_RUNNER_AIG_SHOTS_DIR=/tmp/shots xcodebuild test-without-building ... \
//          -only-testing:AIGoodbyeUITests/RecorderTourUITests
//

import XCTest

final class RecorderTourUITests: XCTestCase {

    private var shotsDirectory: URL?
    private var counter = 0

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let path = ProcessInfo.processInfo.environment["AIG_SHOTS_DIR"], !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        shotsDirectory = url
    }

    @MainActor
    private func shot(_ name: String) {
        counter += 1
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let shotsDirectory else { return }
        let file = shotsDirectory.appendingPathComponent(String(format: "%02d-%@.png", counter, name))
        try? screenshot.pngRepresentation.write(to: file)
    }

    /// Tap a field until the keyboard is up.
    @MainActor
    private func focus(_ field: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<3 where !app.keyboards.firstMatch.exists {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 2)
        }
    }

    /// Back to the list: the bar's back button under whichever name it
    /// has, else the place it is drawn.
    @MainActor
    private func goBack(_ app: XCUIApplication) {
        let candidates = ["Back", "Recordings", "BackButton"].map { app.navigationBars.buttons[$0].firstMatch }
        if let back = candidates.first(where: { $0.exists && $0.isHittable }) {
            back.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.115)).tap()
        }
        sleep(1)
    }

    @MainActor
    func testRecorderTour() throws {
        let app = XCUIApplication()
        // Without Apple Intelligence the Simulator's engine answers with its
        // canned echo, which is enough to see an answer with its sources.
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_TEST_RECORDINGS"] = "1"
        if let language = ProcessInfo.processInfo.environment["AIG_TOUR_LANGUAGE"], !language.isEmpty {
            app.launchArguments += ["-AppleLanguages", "(\(language))"]
        }
        app.launch()
        let agree = app.buttons["Agree and Continue"].firstMatch
        if agree.waitForExistence(timeout: 4) {
            agree.tap()
            // "Not Now" since the 4.0 wording pass; it was "Not now".
            let notNow = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Not now")).firstMatch
            if notNow.waitForExistence(timeout: 5) { notNow.tap() }
        }
        let menu = app.buttons["Chats menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        menu.tap()
        // The drawer slides in; its buttons exist before they can be tapped.
        _ = app.listNewChatButton.waitForExistence(timeout: 5)
        sleep(1)
        // "Recordings" alone, or "Recordings, 3" once there are some.
        let recordings = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recordings'")).firstMatch
        guard recordings.waitForExistence(timeout: 8) else {
            shot("no-recordings-button")
            return XCTFail("The menu should list Recordings")
        }
        recordings.tap()

        let move = app.staticTexts["Umzug nach Lindau"].firstMatch
        guard move.waitForExistence(timeout: 8) else {
            shot("no-seeded-recordings")
            return XCTFail("The seeded recordings are listed")
        }
        shot("list")

        // Search: every word, and the passage that was found.
        let search = app.searchFields.firstMatch
        if search.waitForExistence(timeout: 3) {
            search.tap()
            search.typeText("kaution samstag")
            sleep(1)
            shot("search")
            // Leave the search: its close button, under whichever name
            // this system gives it, else the place it is drawn.
            let closers = ["Cancel", "Close", "Dismiss", "close"].map { app.buttons[$0].firstMatch }
            if let closer = closers.first(where: { $0.exists && $0.isHittable }) {
                closer.tap()
            } else {
                let frame = search.frame
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: frame.maxX + 40, dy: frame.midY)).tap()
            }
            sleep(1)
        }

        // A recording with audio and no words.
        let interview = app.staticTexts["Interview im Hafen"].firstMatch
        if interview.waitForExistence(timeout: 3) {
            interview.tap()
            XCTAssertTrue(app.buttons["Try Again"].firstMatch.waitForExistence(timeout: 5), "A failed transcription offers Try again")
            shot("transcription-failed")
            app.buttons["Try Again"].firstMatch.tap()
            sleep(4)
            shot("transcription-retried")
            goBack(app)
        }

        // Export.
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.tap()
        sleep(1)
        shot("detail")
        let export = app.buttons["Export"].firstMatch
        for _ in 0..<4 where !export.isHittable { app.swipeUp() }
        if export.waitForExistence(timeout: 3) {
            export.tap()
            XCTAssertTrue(app.buttons["Word document"].firstMatch.waitForExistence(timeout: 3), "The export menu lists Word")
            XCTAssertTrue(app.buttons["Subtitles (SRT)"].firstMatch.exists, "The export menu lists subtitles")
            shot("export-menu")
            app.buttons["Word document"].firstMatch.tap()
            let sheet = app.otherElements["ActivityListView"].firstMatch
            _ = sheet.waitForExistence(timeout: 8)
            shot("export-share-sheet")
            let close = app.buttons["Close"].firstMatch
            if close.waitForExistence(timeout: 3) { close.tap() } else { app.swipeDown(velocity: .fast) }
        }
        goBack(app)

        // Ask across all transcripts.
        // Under the recordings now, with the word list.
        let ask = app.staticTexts["Ask Your Recordings"].firstMatch
        for _ in 0..<4 where !(ask.exists && ask.isHittable) { app.swipeUp() }
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "The list offers Ask your recordings")
        ask.tap()
        // By its label: the chat's own message field is still there,
        // underneath the sheet, and is the first text field of the app.
        sleep(1)
        let named = NSPredicate(format: "label == 'Your question'")
        let asTextView = app.textViews.matching(named).firstMatch
        let field = asTextView.exists ? asTextView : app.textFields.matching(named).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        shot("ask-empty")
        focus(field, in: app)
        app.typeText("Wie hoch ist die Kaution?")
        app.buttons["Ask"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Sources"].firstMatch.waitForExistence(timeout: 40)
                      || app.staticTexts["SOURCES"].firstMatch.waitForExistence(timeout: 2),
                      "An answer comes with its sources")
        sleep(1)
        shot("ask-answer")
        app.swipeUp()
        shot("ask-sources")
        focus(field, in: app)
        app.typeText("Flughafen Parkplatz Zürich?")
        app.buttons["Ask"].firstMatch.tap()
        sleep(3)
        shot("ask-nothing-found")
    }
}
