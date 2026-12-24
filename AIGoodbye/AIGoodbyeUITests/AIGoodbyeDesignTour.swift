//
//  AIGoodbyeDesignTour.swift
//  AIGoodbyeUITests
//
//  Every screen and state of the app, as pictures, for the design audit
//  (docs-internal/DESIGN_AUDIT.md) and for checking each fix against it:
//  first run, the chat in its states, the composer, the side menu and
//  projects, Settings with all its screens, and the features (voice,
//  translate, recorder, recordings, the camera screens, the model picker).
//
//  Opt-in (TEST_RUNNER_AIG_DESIGN_TOUR=1) and configured from the
//  environment, see DesignTourSupport.swift. Each test is one area and
//  launches the app fresh for every stop, so a stop that cannot be reached
//  (a label that changed, a sheet that did not open) costs that picture
//  and no other. Nothing here asserts on layout: the pictures are the
//  result, and a person looks at them.
//
//  The first two tests want a fresh install (first run, empty states);
//  docs-internal/tools/design-tour.sh uninstalls the app before them.
//  `test09Essentials` is the short tour, about thirty main screens, for
//  the runs in another appearance, text size, language or device.
//

import XCTest

final class AIGoodbyeDesignTour: XCTestCase {

    private let sunday = "D0000000-0000-4000-8000-000000000001"
    private let japanese = "D0000000-0000-4000-8000-000000000002"
    private let lease = "D0000000-0000-4000-8000-000000000003"
    /// No chat has this id, so the app opens on an empty chat.
    private let noChat = "D0000000-0000-4000-8000-0000000000FF"

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard DesignTourConfig.isEnabled else {
            throw XCTSkip("the design tour is opt-in")
        }
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: - 1. First run

    @MainActor
    func test01FirstRun() throws {
        // As a 12 GB iPhone without Apple Intelligence: the Simulator has
        // the Mac's memory and would be offered the Mac's models.
        let app = tourLaunch(
            demo: false,
            firstRun: true,
            environment: ["AIG_FORCE_NO_AI": "1", "AIG_MEMORY_LIMIT_GB": "6.3"]
        )
        guard let agree = app.tourElement("Agree and Continue", timeout: 8) else {
            throw XCTSkip("not a first run: uninstall the app to see the terms")
        }
        tourSnap("first-01-terms")
        app.swipeUp()
        usleep(600_000)
        tourSnap("first-02-terms-end")
        agree.tap()

        if app.navigationBars[TourStrings.localized("Set Up")].waitForExistence(timeout: 8)
            || app.navigationBars["Set Up"].exists {
            sleep(1)
            tourSnapScrolling(app, "first-03-setup", pages: 2)
            if app.tourTap("Show My Suggestion") {
                sleep(1)
                tourSnapScrolling(app, "first-05-setup-suggestion", pages: 2)
                if app.tourTap("Other Models for This Device", scroll: true) {
                    sleep(1)
                    tourSnapScrolling(app, "first-07-setup-other-models", pages: 2)
                    // The list is a page of its own: back to the suggestion,
                    // where the way out is.
                    app.navigationBars.buttons.element(boundBy: 0).tap()
                    sleep(1)
                }
            }
            if !app.tourTap("Not Now", timeout: 2) { app.tourTap("Close", timeout: 2) }
        }
        sleep(1)
        // What a new user sees next: the chat, and the chip that says a
        // model is still needed.
        tourSnap("first-09-chat-needs-setup")
        let field = app.textFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            field.typeText("Hello")
            if app.tourTap("Send message") {
                if app.tourElement("Download", timeout: 8) != nil {
                    sleep(1)
                    tourSnap("first-10-download-consent")
                }
            }
        }
    }

    // MARK: - 2. Empty states

    @MainActor
    func test02EmptyStates() throws {
        var app = tourLaunch(demo: false, conversation: noChat)
        waitForChat(app)
        tourSnapScrolling(app, "empty-01-chat", pages: 2)

        app = tourLaunch(demo: false, conversation: noChat, environment: ["AIG_OPEN_MENU": "1"])
        sleep(2)
        tourSnap("empty-02-menu")
        if app.tourTap("Search chats") {
            sleep(1)
            tourSnap("empty-03-search")
        }

        app = tourLaunch(demo: false, conversation: noChat, environment: ["AIG_OPEN_MENU": "1"])
        if app.tourTap("Recordings") {
            sleep(1)
            tourSnap("empty-04-recordings")
        }

        for (row, name) in [("Memory", "empty-05-memory"), ("Knowledge Library", "empty-06-library"),
                            ("Personas", "empty-07-personas"), ("Privacy Center", "empty-08-privacy")] {
            app = openSettings(demo: false)
            if app.tourTap(row, scroll: true) {
                sleep(1)
                tourSnap(name)
            }
        }
    }

    // MARK: - 3. Chat

    @MainActor
    func test03Chat() throws {
        // A chat from its first message, and from its last.
        var app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_TOP": "1"])
        waitForChat(app)
        tourSnap("chat-01-text-top")
        app = tourLaunch(conversation: sunday)
        waitForChat(app)
        tourSnap("chat-02-text-end")

        app = tourLaunch(conversation: lease, environment: ["AIG_DEMO_TOP": "1"])
        waitForChat(app)
        tourSnap("chat-03-document")

        app = tourLaunch(conversation: japanese, environment: ["AIG_DEMO_TOP": "1"])
        waitForChat(app)
        tourSnap("chat-04-other-language")

        // The chat's menu, its persona list and the context meter.
        app = tourLaunch(conversation: sunday)
        waitForChat(app)
        if openChatMenu(app) {
            sleep(1)
            tourSnap("chat-05-title-menu")
            // The item's label goes on with the persona in use
            // ("Persona, General Assistant"): found by how it begins.
            let persona = TourStrings.candidates("Persona").lazy
                .map { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", $0)).firstMatch }
                .first { $0.waitForExistence(timeout: 1) && $0.isHittable }
            if let persona {
                persona.tap()
                sleep(1)
                tourSnap("chat-06-persona-menu")
            }
        }
        app = tourLaunch(conversation: sunday)
        waitForChat(app)
        if openChatMenu(app), app.tourTap("Chat Length", timeout: 2) {
            sleep(1)
            tourSnap("chat-07-context-meter")
        }

        // An answer while it streams, and when it is done: the canned
        // Simulator answer has bold, a list, inline code and a code block.
        app = tourLaunch(environment: ["AIG_DEMO_OPEN": "newchat", "AIG_SIM_SLOW_ECHO": "1"])
        waitForChat(app)
        sleep(2)
        if send(app, "Hello there") {
            sleep(3)
            tourSnap("chat-08-streaming")
            waitForAnswer(app)
            tourSnap("chat-09-answer")
            // The long-press menu of a message: by position, since a
            // bubble is one accessibility element whose frame XCTest
            // sometimes cannot scroll to.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.42)).press(forDuration: 1.2)
            sleep(1)
            tourSnap("chat-10-message-menu")
        }

        // "Remember: ...? Save / Not now", and the notice once it is saved.
        app = tourLaunch(environment: ["AIG_DEMO_OPEN": "newchat"])
        waitForChat(app)
        sleep(2)
        if send(app, "I live in Lindau and I work as a carpenter.") {
            waitForAnswer(app)
            sleep(1)
            tourSnap("chat-11-memory-suggestion")
            // The button reads "Save to memory: <the fact>" to VoiceOver.
            let save = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Save to memory")).firstMatch
            if save.waitForExistence(timeout: 2), save.isHittable {
                save.tap()
                sleep(1)
                tourSnap("chat-12-memory-saved")
            }
        }
    }

    // MARK: - 4. Composer

    @MainActor
    func test04Composer() throws {
        var app = tourLaunch(conversation: sunday)
        waitForChat(app)
        let field = app.textFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            tourSnap("composer-01-idle")
            field.tap()
            field.typeText("What should I cook on Sunday?")
            usleep(500_000)
            tourSnap("composer-02-typed")
            field.typeText(" It has to be vegetarian, ready in under an hour, and there are six of us including two children who will not eat mushrooms, olives or anything that looks like spinach. We have an oven and a small grill.")
            usleep(500_000)
            tourSnap("composer-03-long-text")
        }

        app = tourLaunch(conversation: sunday)
        waitForChat(app)
        if app.tourTap("Tools and attachments") {
            sleep(1)
            tourSnap("composer-04-tools-menu")
        }

        // "Look Up Online" for one message: its switch in the tools
        // menu, and the chip in the composer once it is on.
        app = tourLaunch(conversation: sunday, arguments: ["-online_lookup_enabled", "YES"])
        waitForChat(app)
        if app.tourTap("Tools and attachments") {
            sleep(1)
            tourSnap("composer-05-lookup-off")
            if app.tourTap("Look Up Online", timeout: 2) {
                sleep(1)
                tourSnap("composer-06-lookup-on")
            }
        }

        // A document waiting in the composer, then its question answered.
        app = tourLaunch(environment: ["AIG_TEST_TABLE_CV": "1"])
        waitForChat(app)
        sleep(4)
        tourSnap("composer-07-document")
        if send(app, "What is the email address?") {
            waitForAnswer(app)
            sleep(1)
            tourSnap("chat-14-document-answer")
        }

        // A photo from the library waiting in the composer, then sent.
        app = tourLaunch(environment: ["AIG_DEMO_OPEN": "newchat"])
        waitForChat(app)
        sleep(2)
        if app.tourTap("Tools and attachments"), app.tourTap("Photo Library", timeout: 3) {
            // The system's picker takes a while to show its grid.
            sleep(9)
            tourSnap("composer-08-photo-picker")
            // The first photo, by position: the picker runs in another
            // process and its cells are not always in the app's tree.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.32)).tap()
            sleep(4)
            if app.tourElement("Remove attached image") != nil {
                tourSnap("composer-09-photo")
                if send(app, "What is in this picture?") {
                    sleep(3)
                    // Without a vision model this is the consent sheet.
                    tourSnap("chat-15-picture-sent")
                }
            }
        }

        // A model downloading under the chat, then paused.
        app = tourLaunch(demo: false, conversation: noChat, environment: ["AIG_FORCE_NO_AI": "1", "AIG_SIM_TEST_DOWNLOAD": "1"])
        waitForChat(app)
        if send(app, "Hello") {
            // A simulator that agreed to this download in an earlier run
            // is not asked again: the download starts by itself.
            app.tourTap("Download", timeout: 6)
            if app.tourElement("Pause", timeout: 10) != nil {
                sleep(3)
                tourSnap("chat-16-download-chip")
                if app.tourTap("Pause", timeout: 3) {
                    sleep(2)
                    tourSnap("chat-17-download-paused")
                }
            }
        }
    }

    // MARK: - 5. Side menu, search, projects

    @MainActor
    func test05MenuAndProjects() throws {
        var app = openMenu()
        tourSnap("menu-01")
        app.swipeUp()
        usleep(700_000)
        tourSnap("menu-02-scrolled")

        // Long-press menus of a chat and of a project.
        app = openMenu()
        let travel = DemoNames.travel
        if let chat = firstChatRow(app) {
            chat.press(forDuration: 1.2)
            sleep(1)
            tourSnap("menu-03-chat-menu")
            if app.tourTap("Move to Project", timeout: 2) {
                sleep(1)
                tourSnap("menu-04-move-to-project")
            }
        }
        app = openMenu()
        let project = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", travel)).firstMatch
        if project.waitForExistence(timeout: 4) {
            project.press(forDuration: 1.2)
            sleep(1)
            tourSnap("menu-05-project-menu")
        }
        app = openMenu()
        if let chat = firstChatRow(app) {
            chat.press(forDuration: 1.2)
            if app.tourTap("Delete", timeout: 2) {
                sleep(1)
                tourSnap("menu-06-delete-alert")
            }
        }

        // Search: before typing, with results, with none.
        app = openMenu()
        if app.tourTap("Search chats") {
            sleep(1)
            tourSnap("search-01-start")
            let field = app.searchFields.firstMatch
            if field.waitForExistence(timeout: 3) {
                field.tap()
                field.typeText(DemoNames.searchWord)
                sleep(2)
                tourSnap("search-02-results")
                field.typeText("zzqqx")
                sleep(2)
                tourSnap("search-03-no-results")
            }
        }

        // A new project's name sheet.
        app = openMenu()
        if app.tourTap("New Project") {
            sleep(1)
            tourSnap("project-01-new")
        }

        // A project: its sections, its instructions, what the AI reads.
        app = openMenu()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", travel)).firstMatch
        if row.waitForExistence(timeout: 4) {
            row.tap()
            sleep(2)
            tourSnapScrolling(app, "project-02", pages: 3)
            if app.tourTap("Preview What the AI Reads", timeout: 2) {
                sleep(1)
                tourSnapScrolling(app, "project-05-preview", pages: 2)
            }
            // Renaming and deleting: the menu in the project's bar.
            let options = app.buttons["project-options"].firstMatch
            if options.exists, options.isHittable {
                options.tap()
                sleep(1)
                tourSnap("project-08-options-menu")
            }
        }
        app = openMenu()
        let again = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", travel)).firstMatch
        if again.waitForExistence(timeout: 4) {
            again.tap()
            sleep(2)
            if app.tourTap("Add Instructions", timeout: 3) {
                sleep(1)
                tourSnap("project-07-instructions")
            }
        }
    }

    // MARK: - 6. Settings and its screens

    @MainActor
    func test06Settings() throws {
        // The rows of the list are reached by their identifiers: their
        // labels carry a value ("Model, Qwen3 Vision 2B") and change
        // with the language.
        var app = openSettings()
        tourSnapScrolling(app, "settings-01", pages: 3)

        app = openSettings()
        if app.tourTap("settings-model", scroll: true) {
            sleep(2)
            tourSnapScrolling(app, "settings-08-storage", pages: 4)
            if app.tourTap("Add a Model from Hugging Face", timeout: 2, scroll: true) {
                sleep(1)
                tourSnap("settings-11-add-model")
            }
        }

        app = openSettings()
        if app.tourTap("settings-devices", scroll: true) {
            sleep(1)
            tourSnapScrolling(app, "settings-09-devices", pages: 2)
        }

        app = openSettings()
        if app.tourTap("settings-personas", scroll: true) {
            sleep(1)
            tourSnapScrolling(app, "settings-12-personas", pages: 2)
            if app.tourTap("Create Persona", timeout: 2) {
                sleep(1)
                tourSnap("settings-14-persona-editor")
            }
        }

        app = openSettings()
        if app.tourTap("settings-memory", scroll: true) {
            sleep(1)
            tourSnapScrolling(app, "settings-15-memory", pages: 2)
        }

        app = openSettings()
        if app.tourTap("settings-library", scroll: true) {
            sleep(1)
            tourSnap("settings-17-library")
        }

        app = openSettings()
        if app.tourTap("settings-language", scroll: true) {
            sleep(1)
            tourSnap("settings-18-language")
        }

        app = openSettings()
        if app.tourTap("settings-voice", scroll: true) {
            sleep(1)
            tourSnap("settings-18b-voice-and-sound")
        }

        app = openSettings()
        if app.tourTap("settings-siri", scroll: true) {
            sleep(1)
            tourSnap("settings-18c-siri-and-search")
        }

        app = openSettings()
        if app.tourTap("settings-advanced", scroll: true) {
            sleep(1)
            tourSnapScrolling(app, "settings-18d-advanced", pages: 2)
        }

        app = openSettings()
        if app.tourTap("settings-your-data", scroll: true) {
            sleep(2)
            tourSnapScrolling(app, "settings-19-your-data", pages: 2)
            app.swipeDown()
            app.swipeDown()
            if app.tourTap("Back Up Now", timeout: 2) {
                sleep(1)
                tourSnap("settings-21-backup")
            }
        }
        app = openSettings()
        if app.tourTap("settings-your-data", scroll: true), app.tourTap("Delete All Chats", timeout: 3, scroll: true) {
            sleep(1)
            tourSnap("settings-30-clear-dialog")
        }

        app = openSettings()
        if app.tourTap("settings-privacy", scroll: true) {
            sleep(1)
            tourSnap("settings-23-privacy")
            // The three parts that are closed until asked for, opened.
            for (row, name) in [("Check It Yourself", "settings-26-privacy-check"),
                                ("Where Your Data Goes", "settings-25-privacy-data"),
                                ("Network Requests", "settings-24-privacy-requests")] {
                let disclosure = app.buttons.matching(NSPredicate(
                    format: "label BEGINSWITH %@", TourStrings.localized(row))).firstMatch
                var swipes = 0
                while swipes < 4, !(disclosure.exists && disclosure.isHittable) {
                    app.swipeUp()
                    swipes += 1
                }
                guard disclosure.exists, disclosure.isHittable else { continue }
                disclosure.tap()
                sleep(1)
                tourSnapScrolling(app, name, pages: 2)
                for _ in 0..<4 { app.swipeDown() }
                if disclosure.exists, disclosure.isHittable { disclosure.tap() }
            }
        }

        app = openSettings()
        if app.tourTap("settings-about", scroll: true) {
            sleep(1)
            tourSnapScrolling(app, "settings-27-about", pages: 3)
        }
    }

    // MARK: - 7. Voice, translate, recorder, camera, models

    @MainActor
    func test07Features() throws {
        grantPermissionsIfAsked()

        var app = tourLaunch(conversation: sunday)
        waitForChat(app)
        if app.tourTap("Start a voice conversation") {
            sleep(3)
            tourSnap("voice-01-idle")
        }
        app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_OPEN": "voice", "AIG_DEMO_VOICE": "1"])
        sleep(8)
        tourSnap("voice-02-answer")

        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "translate"])
        sleep(4)
        tourSnap("translate-01")
        // The first language button opens the language list.
        let languageButton = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "English", "Englisch")).firstMatch
        if languageButton.exists, languageButton.isHittable {
            languageButton.tap()
            sleep(1)
            tourSnap("translate-02-language-list")
        }

        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "recorder"])
        sleep(4)
        tourSnap("recorder-01-ready")
        if app.tourTap("Start Recording", timeout: 3) {
            sleep(5)
            tourSnap("recorder-02-recording")
            if app.tourTap("Stop and Save", timeout: 3) {
                sleep(3)
                tourSnap("recorder-03-after-stop")
            }
        }

        app = openMenu()
        if app.tourTap("Recordings") {
            sleep(2)
            tourSnap("recordings-01-list")
            if let row = app.tourElement(DemoNames.recordingTitle, timeout: 3) {
                row.tap()
                sleep(2)
                tourSnapScrolling(app, "recordings-02-detail", pages: 3)
                app.swipeDown()
                app.swipeDown()
                if app.tourTap("Export", timeout: 2) {
                    sleep(1)
                    tourSnap("recordings-05-export-menu")
                }
            }
        }
        app = openMenu()
        if app.tourTap("Recordings"), app.tourTap("Ask Your Recordings", timeout: 3, scroll: true) {
            sleep(1)
            tourSnap("recordings-06-ask")
        }
        app = openMenu()
        if app.tourTap("Recordings"), app.tourTap("Names and Words", timeout: 3, scroll: true) {
            sleep(1)
            tourSnap("recordings-07-word-list")
        }

        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "describe"])
        sleep(4)
        tourSnap("camera-01-describe")
        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "camera"])
        sleep(4)
        tourSnap("camera-02-live")
        // The Simulator has no camera: a stand-in scene, so the panels and
        // buttons that sit over the picture are photographed too.
        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "describe", "AIG_DEMO_CAMERA": "1"])
        sleep(4)
        tourSnap("camera-03-describe-scene")
        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "camera", "AIG_DEMO_CAMERA": "1"])
        sleep(4)
        tourSnap("camera-04-live-scene")

        // The picker as a 12 GB iPhone sees it, not as this Mac does.
        app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_OPEN": "models", "AIG_MEMORY_LIMIT_GB": "6.3"])
        sleep(6)
        tourSnapScrolling(app, "models-01-picker", pages: 4)
        app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_OPEN": "models", "AIG_MEMORY_LIMIT_GB": "6.3"])
        sleep(6)
        // The chevron of the first row opens its details.
        let details = app.buttons["model-details"].firstMatch
        if details.waitForExistence(timeout: 3), details.isHittable {
            details.tap()
            sleep(1)
            tourSnap("models-05-details")
        }
    }

    // MARK: - 8. On its side

    @MainActor
    func test08Landscape() throws {
        var app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_TOP": "1"], arguments: ["-showSidebar", "YES"])
        waitForChat(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tourSnap("landscape-01-chat")

        app = tourLaunch(conversation: noChat, arguments: ["-showSidebar", "YES"])
        waitForChat(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tourSnap("landscape-02-empty-chat")

        app = openMenu()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tourSnap("landscape-03-menu")

        app = openSettings()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tourSnap("landscape-04-settings")

        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "translate"])
        sleep(3)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tourSnap("landscape-05-translate")

        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "recorder"])
        sleep(3)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tourSnap("landscape-06-recorder")
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: - 9. The main screens only

    /// About thirty pictures instead of a hundred and twenty: one or two
    /// of every area, under the same names as the full tour. For the runs
    /// that repeat everything in another look (dark, the largest text, a
    /// long language, a script without spaces, an iPad), where the question
    /// is "does it hold" and not "what does each state look like".
    @MainActor
    func test09Essentials() throws {
        grantPermissionsIfAsked()

        // Chat: a long answer from its start and its end, and the menu.
        var app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_TOP": "1"])
        waitForChat(app)
        tourSnap("chat-01-text-top")
        app = tourLaunch(conversation: sunday)
        waitForChat(app)
        tourSnap("chat-02-text-end")
        if openChatMenu(app) {
            sleep(1)
            tourSnap("chat-05-title-menu")
        }
        app = tourLaunch(conversation: lease, environment: ["AIG_DEMO_TOP": "1"])
        waitForChat(app)
        tourSnap("chat-03-document")

        // Empty chat, then the composer with text and its tools menu.
        app = tourLaunch(conversation: noChat)
        waitForChat(app)
        tourSnapScrolling(app, "empty-01-chat", pages: 2)
        app = tourLaunch(conversation: sunday)
        waitForChat(app)
        let field = app.textFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            field.typeText("What should I cook on Sunday? It has to be vegetarian and ready in under an hour.")
            usleep(600_000)
            tourSnap("composer-02-typed")
        }
        app = tourLaunch(conversation: sunday)
        waitForChat(app)
        if app.tourTap("Tools and attachments") {
            sleep(1)
            tourSnap("composer-04-tools-menu")
        }

        // Side menu, search, a project.
        app = openMenu()
        tourSnap("menu-01")
        if app.tourTap("Search chats") {
            sleep(1)
            let search = app.searchFields.firstMatch
            if search.waitForExistence(timeout: 3) {
                search.tap()
                search.typeText(DemoNames.searchWord)
                sleep(2)
                tourSnap("search-02-results")
            }
        }
        app = openMenu()
        let project = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", DemoNames.travel)).firstMatch
        if project.waitForExistence(timeout: 4), project.isHittable {
            project.tap()
            sleep(2)
            tourSnapScrolling(app, "project-02", pages: 2)
        }

        // Settings and the screens under it that carry the most.
        app = openSettings()
        tourSnapScrolling(app, "settings-01", pages: 3)
        let screens: [(String, String, Int)] = [
            ("settings-model", "settings-08-storage", 1),
            ("settings-personas", "settings-12-personas", 1),
            ("settings-memory", "settings-15-memory", 2),
            ("settings-library", "settings-17-library", 1),
            ("settings-voice", "settings-18b-voice-and-sound", 1),
            ("settings-advanced", "settings-18d-advanced", 1),
            ("settings-your-data", "settings-19-your-data", 2),
            ("settings-privacy", "settings-23-privacy", 2),
            ("settings-about", "settings-27-about", 1),
        ]
        for (row, name, pages) in screens {
            app = openSettings()
            if app.tourTap(row, scroll: true) {
                sleep(2)
                tourSnapScrolling(app, name, pages: pages)
            }
        }

        // The modes.
        app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_OPEN": "models", "AIG_MEMORY_LIMIT_GB": "6.3"])
        sleep(6)
        tourSnapScrolling(app, "models-01-picker", pages: 2)
        app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_OPEN": "voice", "AIG_DEMO_VOICE": "1"])
        sleep(8)
        tourSnap("voice-02-answer")
        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "translate"])
        sleep(4)
        tourSnap("translate-01")
        app = tourLaunch(conversation: sunday, environment: ["AIG_ROUTE": "recorder"])
        sleep(4)
        tourSnap("recorder-01-ready")
        app = tourLaunch(conversation: sunday, environment: ["AIG_DEMO_OPEN": "recording"])
        sleep(7)
        tourSnapScrolling(app, "recordings-02-detail", pages: 2)
        app = openMenu()
        if app.tourTap("Recordings") {
            sleep(2)
            tourSnap("recordings-01-list")
        }
    }

    // MARK: - Steps

    /// The chat is on screen and has settled.
    @MainActor
    private func waitForChat(_ app: XCUIApplication) {
        _ = app.textFields.firstMatch.waitForExistence(timeout: 12)
        sleep(2)
    }

    /// Types into the composer and sends. False when the composer or the
    /// Send button is not there.
    @MainActor
    private func send(_ app: XCUIApplication, _ text: String) -> Bool {
        let field = app.textFields.firstMatch
        guard field.waitForExistence(timeout: 8) else { return false }
        field.tap()
        field.typeText(text)
        return app.tourTap("Send message")
    }

    /// Until the Stop button has gone, which is when an answer is complete.
    @MainActor
    private func waitForAnswer(_ app: XCUIApplication) {
        sleep(2)
        let stop = app.buttons[TourStrings.localized("Stop generating")]
        _ = stop.waitForNonExistence(timeout: 90)
        sleep(1)
    }

    /// The chat's menu: the app's own ellipsis before iOS 27, the system's
    /// overflow button (the last one in the bar) from iOS 27.
    @MainActor
    private func openChatMenu(_ app: XCUIApplication) -> Bool {
        if app.tourTap("Chat options", timeout: 1) { return true }
        let buttons = app.navigationBars.firstMatch.buttons
        guard buttons.count > 1 else { return false }
        let last = buttons.element(boundBy: buttons.count - 1)
        guard last.exists, last.isHittable else { return false }
        last.tap()
        return true
    }

    /// The app with the conversation list showing: the drawer on a phone,
    /// the sidebar on an iPad.
    @MainActor
    private func openMenu(demo: Bool = true) -> XCUIApplication {
        let app = tourLaunch(
            demo: demo,
            conversation: sunday,
            environment: ["AIG_OPEN_MENU": "1"],
            arguments: ["-showSidebar", "YES"]
        )
        _ = app.tourElement("New Chat", timeout: 10)
        sleep(2)
        return app
    }

    @MainActor
    private func openSettings(demo: Bool = true) -> XCUIApplication {
        let app = openMenu(demo: demo)
        // At the largest text sizes Settings is below the fold of the
        // menu: without scrolling to it, every picture of this area in
        // that run was a picture of the menu.
        app.tourTap("Settings", scroll: true)
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 5)
        sleep(1)
        return app
    }

    /// The newest chat's row in the list: the sample chat about Sunday.
    @MainActor
    private func firstChatRow(_ app: XCUIApplication) -> XCUIElement? {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", DemoNames.chatWord)).firstMatch
        return row.waitForExistence(timeout: 4) ? row : nil
    }

    /// Microphone, speech and camera prompts belong to the system, not to
    /// the app: answer them when they come up, so the screens behind them
    /// can be photographed.
    @MainActor
    private func grantPermissionsIfAsked() {
        addUIInterruptionMonitor(withDescription: "Permissions") { alert in
            for label in ["Allow", "OK", "Allow While Using App", "Erlauben", "許可"] {
                let button = alert.buttons[label]
                if button.exists { button.tap(); return true }
            }
            return false
        }
    }
}

/// The few names from the sample content (DemoContentStrings.swift) the
/// tour needs to find a row by: the project, the recording, and a word
/// that is in a chat's title and in the search results.
private enum DemoNames {
    static var travel: String {
        switch DesignTourConfig.current.language {
        case "de": return "Reisen"
        case "ja": return "旅行"
        case "zh-Hant", "zh-Hant-TW": return "旅行"
        default: return "Travel"
        }
    }

    static var recordingTitle: String {
        switch DesignTourConfig.current.language {
        case "de": return "Produkt-Sync - Donnerstag"
        case "ja": return "プロダクト定例（木曜）"
        case "zh-Hant", "zh-Hant-TW": return "產品同步會（週四）"
        default: return "Product sync - Thursday"
        }
    }

    static var searchWord: String {
        switch DesignTourConfig.current.language {
        case "de": return "Lissabon"
        case "ja": return "リスボン"
        case "zh-Hant", "zh-Hant-TW": return "里斯本"
        default: return "Lisbon"
        }
    }

    /// In the title or preview of the newest sample chat.
    static var chatWord: String {
        switch DesignTourConfig.current.language {
        case "de": return "Sonntag"
        case "ja": return "日曜"
        case "zh-Hant", "zh-Hant-TW": return "週日"
        default: return "Sunday"
        }
    }
}
