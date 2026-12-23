//
//  AIGoodbyeHandoverLayoutTests.swift
//  AIGoodbyeUITests
//
//  Layout faults that were found by looking at pictures of the 4.0 design
//  pass in other languages and at the largest text size, each with what
//  can be measured about it, so that it is not found by looking again:
//  "Settings" broken in the middle of the word in the side menu, the
//  search field lying across the notes on the Memory screen, a name cut
//  off in the detail control of Describe Surroundings in Greek, and the
//  last row of the chat's menu in Russian.
//
//  Every screen is also photographed (attached; written to AIG_REPORT_DIR
//  when given, TEST_RUNNER_AIG_REPORT_DIR on the command line): what
//  cannot be measured, a placeholder cut off with "...", still has to be
//  looked at.
//

import XCTest

final class AIGoodbyeHandoverLayoutTests: XCTestCase {

    /// `DemoContent.sundayId`: a sample chat with an answer in it.
    private static let sundayChat = "D0000000-0000-4000-8000-000000000001"
    private static let largestText = "UICTContentSizeCategoryAccessibilityXXXL"

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    private func launch(
        language: String = "en", textSize: String? = nil, environment: [String: String] = [:]
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_DEMO"] = "1"
        app.launchEnvironment["AIG_DEMO_LANG"] = language
        // In every launch: the sample content is written once, by
        // whichever test of this class runs first on the install.
        app.launchEnvironment["AIG_DEMO_MANY_NOTES"] = "1"
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchArguments += [
            "-hasAcceptedTerms", "YES", "-hasSeenSetup", "YES",
            "-lastConversationId", Self.sundayChat,
            "-AppleLanguages", "(\(language))", "-AppleLocale", language.replacingOccurrences(of: "-", with: "_"),
        ]
        if let textSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        app.launch()
        return app
    }

    @MainActor
    private func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let directory = ProcessInfo.processInfo.environment["AIG_REPORT_DIR"], !directory.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }

    // MARK: - The side menu at the largest text size

    @MainActor
    func testSettingsAndRecordingsStayWholeWordsInTheMenuAtTheLargestTextSize() throws {
        let app = launch(textSize: Self.largestText, environment: ["AIG_OPEN_MENU": "1"])
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), "The menu has Settings")
        // At this size the menu scrolls as one; its footer is at the end.
        for _ in 0..<8 where !settings.isHittable {
            app.swipeUp()
            usleep(400_000)
        }
        snap("menu-footer-largest-text")
        XCTAssertTrue(settings.isHittable, "Settings can be scrolled to")
        let recordings = app.buttons["Recordings"].firstMatch
        XCTAssertTrue(recordings.exists)
        // One line of this text is about 64 pt tall, two are about 128:
        // a word broken in the middle is a second line.
        XCTAssertLessThan(settings.frame.height, 100, "\"Settings\" is on one line (\(settings.frame.height) pt)")
        XCTAssertLessThan(recordings.frame.height, 100, "\"Recordings\" is on one line (\(recordings.frame.height) pt)")
    }

    // MARK: - Memory

    @MainActor
    func testTheMemoryScreensSearchFieldDoesNotLieAcrossTheNotes() throws {
        let app = launch(
            language: "de",
            environment: ["AIG_OPEN_MENU": "1", "AIG_MENU_OPEN": "settings", "AIG_SETTINGS_SCREEN": "memory"])
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20), "Above eight notes the Memory screen has a search field")
        sleep(1)
        snap("memory-search-de")
        // Above the list, not over it: everything in the list starts
        // under the field.
        let firstSwitch = app.switches.firstMatch
        XCTAssertTrue(firstSwitch.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(search.frame.maxY, firstSwitch.frame.minY + 1, "The search field stands above the list")
        // And nothing at the end of the list is under anything: its
        // last row can be scrolled to and tapped.
        let forget = app.buttons.matching(NSPredicate(format: "label == %@", TourStrings.localized("Forget Everything", language: "de"))).firstMatch
        for _ in 0..<10 where !(forget.exists && forget.isHittable) {
            app.swipeUp()
            usleep(300_000)
        }
        snap("memory-end-de")
        XCTAssertTrue(forget.exists && forget.isHittable, "The last row of the list can be reached")
        XCTAssertLessThan(forget.frame.maxY, app.frame.maxY - 20, "And is clear of the screen's lower edge")
    }

    // MARK: - Describe Surroundings

    @MainActor
    func testDescribeSurroundingsShowsEveryDetailNameInFull() throws {
        // English: three short names, side by side.
        var app = launch(environment: ["AIG_ROUTE": "describe", "AIG_DEMO_CAMERA": "1"])
        let segments = app.segmentedControls.firstMatch
        XCTAssertTrue(segments.waitForExistence(timeout: 20), "In English the three levels of detail are segments")
        XCTAssertEqual(segments.buttons.count, 3)
        snap("describe-detail-en")

        // Greek: the third name is wider than a third of an iPhone. A
        // menu, whose label is as wide as it needs, instead of segments
        // that cut it off.
        app.terminate()
        app = launch(language: "el", environment: ["AIG_ROUTE": "describe", "AIG_DEMO_CAMERA": "1"])
        // The menu reads as "Detail" with the chosen level as its value.
        let quick = TourStrings.localized("Quick", language: "el")
        let chosen = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@ OR value CONTAINS %@", quick, quick)).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 20), "The level of detail is on screen in Greek")
        snap("describe-detail-el")
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertFalse(app.segmentedControls.firstMatch.exists, "Names that do not fit their segments are offered as a menu")
        }
    }

    // MARK: - The chat's menu, and a project, in Russian

    /// The menu was taller than the system lets a menu be once a few
    /// titles took two lines, and its last row was cut off at the edge.
    /// Russian and Greek are the languages in which they do.
    @MainActor
    func testTheChatMenusLastRowIsWholeInLongLanguages() throws {
        for language in ["ru", "el"] {
            let app = launch(language: language)
            XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 20))
            // The menu's button is the last of the bar, whatever the
            // system calls it in this language.
            let buttons = app.navigationBars.firstMatch.buttons
            XCTAssertGreaterThan(buttons.count, 1)
            buttons.element(boundBy: buttons.count - 1).tap()
            // Its last row opens on the two commands that delete.
            let last = app.buttons.matching(NSPredicate(
                format: "identifier == %@ OR label == %@", "chat-menu-delete", TourStrings.localized("Delete", language: language))).firstMatch
            XCTAssertTrue(last.waitForExistence(timeout: 10), "\(language): the chat's menu ends with Delete")
            sleep(1)
            snap("chat-menu-\(language)")
            XCTAssertTrue(last.isHittable, language)
            XCTAssertGreaterThanOrEqual(last.frame.height, 40, "\(language): the last row is as tall as a row, not cut off")
            // And ends inside the menu: a row's frame is reported whole
            // even where the menu's edge cuts it, so it is compared with
            // the list it is a row of (the smallest one around it).
            let lists = app.collectionViews.allElementsBoundByIndex + app.scrollViews.allElementsBoundByIndex
                + app.tables.allElementsBoundByIndex
            let menu = lists
                .filter { $0.exists && $0.frame.contains(CGPoint(x: last.frame.midX, y: last.frame.minY + 2)) }
                .min { $0.frame.height < $1.frame.height }
            if let menu {
                XCTAssertLessThanOrEqual(last.frame.maxY, menu.frame.maxY + 1, "\(language): the last row ends inside the menu")
            }
            last.tap()
            XCTAssertTrue(app.buttons[TourStrings.localized("Clear Chat", language: language)].firstMatch.waitForExistence(timeout: 5), language)
            XCTAssertTrue(app.buttons[TourStrings.localized("Delete Chat", language: language)].firstMatch.exists, language)
            snap("chat-menu-delete-\(language)")
            app.terminate()
        }
    }

    /// For the eye: the note field's placeholder is a sentence in Russian
    /// and used to end in "...". Nothing here can measure that.
    @MainActor
    func testAProjectInRussianIsPhotographed() throws {
        let app = launch(language: "ru", environment: ["AIG_OPEN_MENU": "1", "AIG_MENU_OPEN": "project"])
        let field = app.descendants(matching: .any).matching(identifier: "memory-add-field").firstMatch
        for _ in 0..<6 where !(field.exists && field.isHittable) {
            if !field.exists { sleep(1) }
            app.swipeUp()
            usleep(400_000)
        }
        XCTAssertTrue(field.exists, "A project has a field for notes")
        snap("project-notes-ru")
    }
}
