//
//  AIGoodbyeNarrowLargeTextTests.swift
//  AIGoodbyeUITests
//
//  Every screen at 320 points wide with the largest ordinary text size, in
//  German: an iPhone SE with Display Zoom set to Larger Text and a large
//  Dynamic Type size, which is how people with weak eyesight use it and
//  how 4.0 was never looked at. A tester's first four pictures of 4.0
//  showed cards whose titles were broken into syllables, a title bar that
//  read "Neuer C...", a button that said "Diesen Chat be...", a row title
//  "Netzwerkanfr..." and text behind a sheet's title.
//
//  The Simulator has no Display Zoom and no 320 point device for iOS 26,
//  so the app's window is made that size (`AIG_TEST_WIDTH`, see
//  Views/Common/TestScreenSize.swift).
//
//  Each stop photographs the screen, reads the picture back
//  (NarrowScreenReader.swift) and fails when a line ends in an ellipsis
//  the app's own text does not have, when a word is in three pieces, or
//  when a control it names cannot be hit or is under 44 points.
//
//  From the test runner's environment (TEST_RUNNER_ in front for
//  xcodebuild):
//      AIG_NARROW_DIR=/tmp/aig/401-layout   also save the pictures there
//      AIG_NARROW_TAG=after                 file name prefix (default "narrow")
//      AIG_NARROW_SIZE=UICTContentSizeCategoryAccessibilityM
//      AIG_NARROW_LANG=ru                   another language: pictures only,
//                                           the reading is checked in German
//      AIG_NARROW_WIDTH=375                 another width; "0" for the device's own
//

import XCTest

final class AIGoodbyeNarrowLargeTextTests: XCTestCase {

    private let sunday = "D0000000-0000-4000-8000-000000000001"
    private let noChat = "D0000000-0000-4000-8000-0000000000FF"
    private let sourcesChat = "C0000000-0000-4000-8000-000000000001"

    private var environment: [String: String] { ProcessInfo.processInfo.environment }
    private var language: String { environment["AIG_NARROW_LANG"].flatMap { $0.isEmpty ? nil : $0 } ?? "de" }
    private var textSize: String {
        environment["AIG_NARROW_SIZE"].flatMap { $0.isEmpty ? nil : $0 } ?? "UICTContentSizeCategoryXXXL"
    }
    private var width: String { environment["AIG_NARROW_WIDTH"].flatMap { $0.isEmpty ? nil : $0 } ?? "320" }
    private var tag: String { environment["AIG_NARROW_TAG"].flatMap { $0.isEmpty ? nil : $0 } ?? "narrow" }
    /// What is read from the screen is compared with German labels.
    private var checksReading: Bool { language == "de" }

    override func setUpWithError() throws {
        // A walk: one screen's finding must not hide the next screen's.
        continueAfterFailure = true
    }

    // MARK: - Launching, looking, asking

    @MainActor
    private func launch(
        demo: Bool = true, chat: String? = nil, firstRun: Bool = false,
        environment extra: [String: String] = [:], arguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        if width != "0" { app.launchEnvironment["AIG_TEST_WIDTH"] = width }
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        if demo {
            app.launchEnvironment["AIG_DEMO"] = "1"
            app.launchEnvironment["AIG_DEMO_LANG"] = language
        }
        for (key, value) in extra { app.launchEnvironment[key] = value }
        app.launchArguments += [
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language.replacingOccurrences(of: "-", with: "_"),
            "-UIPreferredContentSizeCategoryName", textSize,
            // The tester's model: its name is the longest of the small ones.
            "-selectedModelId", "qwen3.5-0.8b-8bit",
        ]
        if !firstRun { app.launchArguments += ["-hasAcceptedTerms", "YES", "-hasSeenSetup", "YES"] }
        if let chat { app.launchArguments += ["-lastConversationId", chat] }
        app.launchArguments += arguments
        app.launch()
        return app
    }

    /// The label in the run's language, from the app's own catalog.
    private func words(_ english: String) -> String {
        TourStrings.localized(english, language: language)
    }

    /// How much larger than a point of the app a point of the screen is:
    /// the test window is enlarged to fill the screen, as Display Zoom
    /// does.
    @MainActor
    private func zoom(_ app: XCUIApplication) -> CGFloat {
        guard let asked = Double(width), asked > 0 else { return 1 }
        let screen = XCUIScreen.main.screenshot().image.size.width
        return max(1, screen / CGFloat(asked))
    }

    /// Photographs the screen, saves the picture and checks what it
    /// shows. `allowing` names text that may be cut on this screen.
    @MainActor
    @discardableResult
    private func look(_ app: XCUIApplication, _ name: String, allowing: [String] = []) -> SeenScreen {
        usleep(900_000)
        let seen = app.seenScreen()
        let fileName = "\(tag)-\(name).png"
        if let directory = environment["AIG_NARROW_DIR"], !directory.isEmpty {
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try? seen.screenshot.pngRepresentation.write(
                to: URL(fileURLWithPath: directory).appendingPathComponent(fileName))
        }
        let attachment = XCTAttachment(screenshot: seen.screenshot)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
        guard checksReading else { return seen }
        for finding in seen.cutOffLines(allowing: allowing) {
            XCTFail("\(name): \(finding)")
        }
        for finding in seen.wordsInThreePieces() {
            XCTFail("\(name): a word is in three pieces: \(finding)")
        }
        return seen
    }

    /// The same screen further down, a page at a time.
    @MainActor
    private func lookScrolling(_ app: XCUIApplication, _ name: String, pages: Int, allowing: [String] = []) {
        look(app, name, allowing: allowing)
        guard pages > 1 else { return }
        for page in 2...pages {
            app.swipeUp()
            look(app, "\(name)-\(page)", allowing: allowing)
        }
    }

    /// A control that has to be there, on the screen, hittable and at
    /// least 44 by 44 points of the app.
    @MainActor
    @discardableResult
    private func expectControl(_ element: XCUIElement, _ what: String, in app: XCUIApplication, timeout: TimeInterval = 6) -> Bool {
        guard element.waitForExistence(timeout: timeout) else {
            XCTFail("\(what): not on screen")
            return false
        }
        XCTAssertTrue(element.isHittable, "\(what): cannot be hit")
        let scale = zoom(app)
        let frame = element.frame
        XCTAssertGreaterThanOrEqual(frame.width / scale, 43.5, "\(what): \(frame.width / scale) pt wide")
        XCTAssertGreaterThanOrEqual(frame.height / scale, 43.5, "\(what): \(frame.height / scale) pt tall")
        let screen = CGRect(origin: .zero, size: XCUIScreen.main.screenshot().image.size)
        XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(frame), "\(what): off the screen at \(frame)")
        return true
    }

    @MainActor
    private func button(_ app: XCUIApplication, id: String, or english: String? = nil) -> XCUIElement {
        let label = english.map(words) ?? ""
        return app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", id, label)).firstMatch
    }

    /// Nothing but the bar's own title and buttons is drawn in the bar:
    /// the strip above the title is one plain colour. Text that had
    /// scrolled under a glass bar showed there, blurred.
    @MainActor
    private func expectPlainBar(_ app: XCUIApplication, _ name: String, seen: SeenScreen) {
        let bar = app.navigationBars.firstMatch
        guard bar.exists else { return }
        let title = bar.staticTexts.firstMatch
        guard title.exists else { return }
        let strip = CGRect(
            x: title.frame.minX, y: bar.frame.minY + 2,
            width: title.frame.width, height: max(0, title.frame.minY - bar.frame.minY - 4))
        guard strip.height >= 3 else { return }
        XCTAssertLessThan(seen.colourRange(in: strip), 24, "\(name): something shows through the bar above its title")
    }

    // MARK: - First run

    @MainActor
    func test01FirstRun() {
        var app = launch(demo: false, firstRun: true, arguments: ["-hasAcceptedTerms", "NO", "-hasSeenSetup", "NO"])
        let agree = app.buttons[words("Agree and Continue")].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 30), "no terms screen")
        look(app, "first-01-terms")
        // The agreement is the last thing on the page here, not pinned
        // over it: pinned, it left the terms two lines of the screen.
        for _ in 0..<8 where !agree.isHittable { app.swipeUp() }
        expectControl(agree, "Agree and Continue", in: app)
        look(app, "first-02-terms-end")
        app.terminate()

        let setup = ["-hasAcceptedTerms", "YES", "-hasSeenSetup", "NO", "-lastConversationId", noChat]
        for (step, name) in [("", "first-03-setup"), ("suggestion", "first-04-suggestion"), ("models", "first-05-models")] {
            var extra = ["AIG_MEMORY_LIMIT_GB": "3.5"]
            if !step.isEmpty { extra["AIG_SETUP_STEP"] = step }
            app = launch(demo: false, firstRun: true, environment: extra, arguments: setup)
            _ = app.navigationBars.firstMatch.waitForExistence(timeout: 20)
            lookScrolling(app, name, pages: 2)
            app.terminate()
        }
    }

    // MARK: - The empty chat, its bar and its menu

    @MainActor
    func test02EmptyChatBarAndMenu() {
        let app = launch(demo: false, chat: noChat)
        let menu = button(app, id: "chats-menu")
        expectControl(menu, "Chats menu", in: app, timeout: 30)
        let seen = look(app, "chat-01-empty")
        if checksReading {
            // The bar gives its words room: the title and the model whole.
            XCTAssertTrue(seen.shows("Neuer Chat"), "the title bar does not show \"Neuer Chat\" whole")
            XCTAssertTrue(seen.shows("0.8B"), "the model's name is cut before \"0.8B\"")
        }
        // One card to a row, at the row's full width.
        let scale = zoom(app)
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words("Talk Out Loud"))).firstMatch
        if expectControl(card, "the Talk Out Loud card", in: app) {
            XCTAssertGreaterThan(card.frame.width / scale, 250, "the cards are side by side: \(card.frame.width / scale) pt")
        }
        if checksReading {
            for title in ["Umgebung beschreiben", "Ein Gespräch übersetzen", "Bild analysieren", "Dokument lesen", "Meeting aufnehmen"] {
                for word in title.split(separator: " ") where word.count > 6 {
                    // On screen whole or not at all (below the fold, or a
                    // card the Simulator has no camera for).
                    let piece = String(word.prefix(4))
                    let broken = seen.lines.contains { $0.text.hasSuffix("-") && $0.text.contains(piece) && !$0.text.contains(String(word)) }
                    XCTAssertFalse(broken, "\"\(word)\" is hyphenated in a card's title")
                }
            }
        }
        app.swipeUp()
        look(app, "chat-02-empty-cards")

        // New Chat is the menu's first item where the bar has no room.
        let options = app.buttons.matching(NSPredicate(
            format: "label IN %@", ["More", words("Chat options"), words("Chat Options"), "Chat options"])).firstMatch
        guard expectControl(options, "the chat's menu button", in: app) else { return }
        XCTAssertFalse(app.buttons["chat-new-chat"].exists, "New Chat still has a button in a bar this narrow")
        options.tap()
        let newChat = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "chat-new-chat", words("New Chat"))).firstMatch
        XCTAssertTrue(newChat.waitForExistence(timeout: 5), "New Chat is neither in the bar nor in the menu")
        look(app, "chat-03-menu")
    }

    // MARK: - A private chat

    @MainActor
    func test03PrivateChat() {
        let app = launch(demo: false, chat: noChat)
        let options = app.buttons.matching(NSPredicate(
            format: "label IN %@", ["More", words("Chat options"), words("Chat Options"), "Chat options"])).firstMatch
        guard options.waitForExistence(timeout: 30) else { return XCTFail("no chat menu") }
        options.tap()
        let start = app.buttons[words("New Private Chat")].firstMatch
        guard start.waitForExistence(timeout: 5) else { return XCTFail("no New Private Chat in the menu") }
        start.tap()
        let header = app.descendants(matching: .any).matching(identifier: "private-chat-header").firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 8), "no private chat header")
        // The keyboard comes up with a new chat; the picture is of the screen.
        if app.keyboards.firstMatch.exists { app.swipeDown() }
        let seen = look(app, "private-01")
        let keep = app.buttons[words("Keep This Chat")].firstMatch
        expectControl(keep, "Keep This Chat", in: app)
        if checksReading {
            XCTAssertTrue(seen.shows("Diesen Chat behalten"), "the button does not show \"Diesen Chat behalten\" whole")
            XCTAssertTrue(seen.shows("Privater Chat"), "the title bar does not show \"Privater Chat\" whole")
        }
    }

    // MARK: - A chat with answers

    @MainActor
    func test04ChatWithAnswers() {
        var app = launch(demo: false, chat: sourcesChat, environment: ["AIG_TEST_CHAT_UI": "1"])
        let menu = button(app, id: "chats-menu")
        guard expectControl(menu, "Chats menu", in: app, timeout: 40) else { return }
        // Sample chats' titles are the user's words: one line in the bar.
        let titles = ["When do", "Plan me", "Summari", "Drei Tage", "Three days"]
        look(app, "answers-01-end", allowing: titles)
        // Nothing is wider than the screen: three pictures side by side
        // once pushed the transcript and the composer out of both edges.
        let screen = XCUIScreen.main.screenshot().image.size
        let composer = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        if composer.waitForExistence(timeout: 5) {
            XCTAssertGreaterThanOrEqual(composer.frame.minX, 0, "the composer starts off the screen")
            XCTAssertLessThanOrEqual(composer.frame.maxX, screen.width + 1, "the composer ends off the screen")
        }
        let add = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "composer-tools", words("Add"))).firstMatch
        if add.exists {
            XCTAssertGreaterThanOrEqual(add.frame.minX, 0, "the composer's menu is off the screen")
        }
        for page in 2...4 {
            app.swipeDown()
            look(app, "answers-0\(page)", allowing: titles)
        }
        app.terminate()

        app = launch(chat: sunday)
        guard button(app, id: "chats-menu").waitForExistence(timeout: 30) else { return XCTFail("no chat") }
        look(app, "answers-05-text", allowing: titles)
        let copy = app.buttons.matching(NSPredicate(format: "label == %@", words("Copy"))).firstMatch
        if copy.exists { expectControl(copy, "Copy under the answer", in: app) }
    }

    // MARK: - The side menu and a project

    @MainActor
    func test05SideMenuAndProject() {
        var app = launch(chat: sunday, environment: ["AIG_OPEN_MENU": "1"], arguments: ["-showSidebar", "YES"])
        let settings = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "menu-settings", words("Settings"))).firstMatch
        _ = settings.waitForExistence(timeout: 30)
        // A chat's title and preview are one line each in the list: the
        // user's words, cut where the row ends.
        let rows = ["When do", "Plan me", "Summari", "Drei Tage", "Three days", "3 ×", "Heres", "Here", "A cozy", "Sure"]
        look(app, "menu-01", allowing: rows)
        expectControl(app.buttons[words("New Chat")].firstMatch, "New Chat in the list", in: app)
        app.swipeUp()
        look(app, "menu-02-end", allowing: rows)
        app.terminate()

        for (target, extra, name, pages) in [
            ("search", [:], "menu-03-search", 1),
            ("move", [:], "menu-04-move", 1),
            ("new-project", [:], "project-01-new", 1),
            ("project", [:], "project-02", 4),
            ("project", ["AIG_PROJECT_OPEN": "preview"], "project-03-preview", 2),
            ("project", ["AIG_PROJECT_OPEN": "instructions"], "project-04-instructions", 1),
            ("recordings", [:], "recordings-01", 2),
        ] as [(String, [String: String], String, Int)] {
            var environment = ["AIG_OPEN_MENU": "1", "AIG_MENU_OPEN": target]
            for (key, value) in extra { environment[key] = value }
            app = launch(chat: sunday, environment: environment)
            _ = app.navigationBars.firstMatch.waitForExistence(timeout: 30)
            sleep(3)
            // Sample notes, instructions and recordings are English
            // content in a German run; a field's hint may be one line.
            lookScrolling(app, name, pages: pages, allowing: rows + ["Tippe eine Frage", "Aufnahmen", "Chats durch", "Product sync"])
            app.terminate()
        }
    }

    // MARK: - Settings and every screen of it

    @MainActor
    func test06Settings() {
        var app = launch(chat: sunday, environment: ["AIG_OPEN_MENU": "1", "AIG_MENU_OPEN": "settings"])
        XCTAssertTrue(app.navigationBars[words("Settings")].waitForExistence(timeout: 30), "Settings did not open")
        sleep(1)
        let first = look(app, "settings-00")
        expectPlainBar(app, "settings-00", seen: first)
        for page in 2...4 {
            app.swipeUp()
            let seen = look(app, "settings-00-\(page)")
            expectPlainBar(app, "settings-00-\(page)", seen: seen)
        }
        app.terminate()

        let screens: [(String, Int)] = [
            ("models", 3), ("devices", 3), ("personas", 2), ("memory", 3), ("library", 1), ("voice", 3),
            ("siri", 2), ("advanced", 3), ("data", 4), ("about", 4),
        ]
        for (screen, pages) in screens {
            app = launch(
                chat: sunday,
                environment: [
                    "AIG_OPEN_MENU": "1", "AIG_MENU_OPEN": "settings", "AIG_SETTINGS_SCREEN": screen,
                    "AIG_MEMORY_LIMIT_GB": "3.5",
                ])
            _ = app.navigationBars.firstMatch.waitForExistence(timeout: 30)
            sleep(4)
            for page in 1...pages {
                if page > 1 { app.swipeUp() }
                let name = page == 1 ? "settings-\(screen)" : "settings-\(screen)-\(page)"
                // A model's repository and a file's name are one line.
                let seen = look(app, name, allowing: ["mlx-community", "huggingface"])
                if page > 1 { expectPlainBar(app, name, seen: seen) }
            }
            app.terminate()
        }
    }

    // MARK: - The Privacy Center, everything open

    @MainActor
    func test07PrivacyCenter() {
        // As on the tester's phone: 22 requests counted by the versions
        // before 4.0, and a list that began with the update.
        let app = launch(
            chat: sunday,
            environment: ["AIG_OPEN_MENU": "1", "AIG_MENU_OPEN": "settings", "AIG_SETTINGS_SCREEN": "privacy"],
            arguments: ["-network_audit_total", "22", "-network_audit_before_record", "unset"])
        XCTAssertTrue(app.navigationBars[words("Privacy Center")].waitForExistence(timeout: 40), "the Privacy Center did not open")
        sleep(1)
        look(app, "privacy-01")

        /// Scrolls until the row is on screen, and returns it.
        func row(_ english: String) -> XCUIElement? {
            let label = words(english)
            let element = app.descendants(matching: .any).matching(NSPredicate(
                format: "(label == %@ OR label BEGINSWITH %@) AND (elementType == %d OR elementType == %d OR elementType == %d)",
                label, label + ",",
                XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.staticText.rawValue,
                XCUIElement.ElementType.other.rawValue)).firstMatch
            for _ in 0..<10 where !(element.exists && element.isHittable) {
                app.swipeUp(velocity: .slow)
            }
            return element.exists && element.isHittable ? element : nil
        }

        // The record: the number is the list's, and the list says where
        // the 22 are.
        if let requests = row("Network Requests") {
            let seen = look(app, "privacy-02-requests-closed")
            expectPlainBar(app, "privacy-02-requests-closed", seen: seen)
            if checksReading {
                XCTAssertTrue(seen.shows("Netzwerkanfragen"), "the row's title is cut")
                XCTAssertFalse(seen.lines.contains { $0.text.trimmingCharacters(in: .whitespaces) == "22" },
                               "the row shows the count since install over a list that begins today")
            }
            requests.tap()
            app.swipeUp(velocity: .slow)
            let open = look(app, "privacy-03-requests-open")
            expectPlainBar(app, "privacy-03-requests-open", seen: open)
            app.swipeUp(velocity: .slow)
            let more = look(app, "privacy-04-requests-note")
            if checksReading {
                XCTAssertTrue(open.shows("22") || more.shows("22"), "nothing says where the 22 counted requests are")
            }
        } else {
            XCTFail("no Network Requests row")
        }
        for (english, name, pages) in [
            ("Where Your Data Goes", "privacy-05-data", 4), ("Check It Yourself", "privacy-06-check", 3),
        ] {
            guard let disclosure = row(english) else {
                XCTFail("no \(english) row")
                continue
            }
            disclosure.tap()
            for page in 1...pages {
                app.swipeUp(velocity: .slow)
                let seen = look(app, "\(name)-\(page)")
                expectPlainBar(app, "\(name)-\(page)", seen: seen)
            }
        }
        // Back to the top: the optional connections and what is sent.
        for _ in 0..<14 { app.swipeDown(velocity: .fast) }
        if let sent = row("What Is Sent") {
            sent.tap()
            app.swipeUp(velocity: .slow)
            let seen = look(app, "privacy-07-what-is-sent")
            expectPlainBar(app, "privacy-07-what-is-sent", seen: seen)
        }
        if let devices = row("Your Own Devices") {
            let seen = look(app, "privacy-08-own-devices")
            // The row's tile stands at the row's first line, with the
            // title, not in the middle of seven lines.
            let scale = zoom(app)
            XCTAssertGreaterThanOrEqual(devices.frame.height / scale, 43.5)
            expectPlainBar(app, "privacy-08-own-devices", seen: seen)
        }
    }

    // MARK: - Models, voice, translate, recorder, recordings, the camera

    @MainActor
    func test08Features() {
        let stops: [(String, [String: String], Int, [String])] = [
            ("models-01-picker", ["AIG_DEMO_OPEN": "models", "AIG_MEMORY_LIMIT_GB": "3.5"], 3, []),
            ("voice-01", ["AIG_DEMO_OPEN": "voice", "AIG_DEMO_VOICE": "1"], 1, []),
            ("translate-01", ["AIG_ROUTE": "translate"], 1, []),
            ("recorder-01", ["AIG_ROUTE": "recorder"], 1, []),
            ("recording-01-summary", ["AIG_DEMO_OPEN": "recording"], 3, ["Product sync"]),
            ("describe-01", ["AIG_ROUTE": "describe"], 1, []),
        ]
        for (name, extra, pages, allowing) in stops {
            let app = launch(chat: sunday, environment: extra)
            _ = app.navigationBars.firstMatch.waitForExistence(timeout: 30)
            sleep(5)
            // The system asks for the microphone on a new install.
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            for label in ["Allow", "Erlauben", "OK"] where springboard.buttons[label].exists {
                springboard.buttons[label].tap()
            }
            lookScrolling(app, name, pages: pages, allowing: allowing)
            app.terminate()
        }
    }
}
