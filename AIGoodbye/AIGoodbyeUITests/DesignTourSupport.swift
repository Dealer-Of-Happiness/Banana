//
//  DesignTourSupport.swift
//  AIGoodbyeUITests
//
//  The shared pieces of the design tour (AIGoodbyeDesignTour.swift): how a
//  run is configured, how the app is launched for it, how a label is found
//  in whatever language the run is in, and where a screenshot goes.
//
//  A run is configured from the test runner's environment. With xcodebuild
//  a variable reaches the runner when its name starts with TEST_RUNNER_:
//
//      TEST_RUNNER_AIG_DESIGN_TOUR=1          opt in (the tour is skipped without it)
//      TEST_RUNNER_AIG_TOUR_TAG=dark          file name prefix of this run
//      TEST_RUNNER_AIG_TOUR_DIR=/tmp/aig/design/before
//      TEST_RUNNER_AIG_TOUR_APPEARANCE=dark   light (default) or dark
//      TEST_RUNNER_AIG_TOUR_LANGUAGE=de       any of the app's language codes
//      TEST_RUNNER_AIG_TOUR_CONTENT_SIZE=UICTContentSizeCategoryAccessibilityXXXL
//
//  `docs-internal/tools/design-tour.sh` runs the usual combinations.
//

import XCTest

/// One run of the tour: its look, its language and where its pictures go.
struct DesignTourConfig {
    let tag: String
    let directory: URL
    let language: String
    let contentSize: String?
    let isDark: Bool

    static let current: DesignTourConfig = {
        let environment = ProcessInfo.processInfo.environment
        let language = environment["AIG_TOUR_LANGUAGE"].flatMap { $0.isEmpty ? nil : $0 } ?? "en"
        let appearance = environment["AIG_TOUR_APPEARANCE"] ?? "light"
        let size = environment["AIG_TOUR_CONTENT_SIZE"].flatMap { $0.isEmpty ? nil : $0 }
        let tag = environment["AIG_TOUR_TAG"].flatMap { $0.isEmpty ? nil : $0 } ?? appearance
        let directory = environment["AIG_TOUR_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? "/tmp/aig/design/before"
        return DesignTourConfig(
            tag: tag,
            directory: URL(fileURLWithPath: directory, isDirectory: true),
            language: language,
            contentSize: size,
            isDark: appearance == "dark"
        )
    }()

    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["AIG_DESIGN_TOUR"] == "1"
    }
}

/// The app's own translations, read from the string catalog in the source
/// tree, so the tour can tap "Einstellungen" in a German run without a
/// second copy of every label here. A label that has no translation yet
/// (strings waiting in l10n-pending) is on screen in English, and the
/// lookups below try the English text as well.
enum TourStrings {
    private static let table: [String: [String: String]] = {
        // AIGoodbyeUITests/DesignTourSupport.swift -> AIGoodbye/Localizable.xcstrings.
        // The Simulator's test runner reads the Mac's file system.
        let catalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("AIGoodbye/Localizable.xcstrings")
        guard let data = try? Data(contentsOf: catalog),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = root["strings"] as? [String: Any] else { return [:] }
        var result: [String: [String: String]] = [:]
        for (key, entry) in strings {
            guard let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any] else { continue }
            var values: [String: String] = [:]
            for (language, unit) in localizations {
                if let value = ((unit as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String {
                    values[language] = value
                } else if let devices = ((unit as? [String: Any])?["variations"] as? [String: Any])?["device"] as? [String: Any],
                          let value = ((devices["other"] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String {
                    // A string with a wording of its own for the Mac: the
                    // iPhone and the iPad show "other".
                    values[language] = value
                }
            }
            result[key] = values
        }
        return result
    }()

    /// The label as the app shows it in this run's language.
    static func localized(_ english: String, language: String = DesignTourConfig.current.language) -> String {
        guard language != "en" else { return english }
        // The run's language may be a device language ("zh-Hant-TW"), the
        // catalog has the localization it gets ("zh-Hant").
        var parts = language.split(separator: "-").map(String.init)
        while !parts.isEmpty {
            if let value = table[english]?[parts.joined(separator: "-")] { return value }
            parts.removeLast()
        }
        return english
    }

    /// What to look for on screen: the translation first, then English.
    static func candidates(_ english: String) -> [String] {
        let translated = localized(english)
        return translated == english ? [english] : [translated, english]
    }
}

extension XCUIApplication {
    /// The first control or text on screen with this (English) label, in
    /// the run's language. Buttons first: a row that is a button and also
    /// contains a text of the same name should be tapped as the button.
    func tourElement(_ english: String) -> XCUIElement? {
        for label in TourStrings.candidates(english) {
            let queries: [XCUIElementQuery] = [buttons, links, switches, staticTexts, cells, images, otherElements]
            for query in queries {
                let element = query[label].firstMatch
                if element.exists { return element }
            }
        }
        return nil
    }

    /// Waits for the label, then returns its element.
    func tourElement(_ english: String, timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let element = tourElement(english) { return element }
            usleep(250_000)
        } while Date() < deadline
        return nil
    }

    /// Taps the label if it is there. False when it is not: the tour then
    /// skips what depended on it and carries on with the next screen.
    /// With `scroll`, a label further down a form is looked for by
    /// swiping up a page at a time: rows of a `Form` that are off screen
    /// do not exist yet.
    @discardableResult
    func tourTap(_ english: String, timeout: TimeInterval = 4, scroll: Bool = false) -> Bool {
        var element = tourElement(english, timeout: timeout)
        if scroll {
            var swipes = 0
            while swipes < 8, element == nil || element?.isHittable == false {
                swipeUp()
                usleep(500_000)
                swipes += 1
                element = tourElement(english)
            }
        }
        // Never tap what cannot be hit: XCTest ends the whole test on a
        // tap it cannot deliver, and the remaining screens with it.
        guard let element, element.isHittable else { return false }
        element.tap()
        return true
    }
}

extension XCTestCase {
    /// Launches the app for one stop of the tour. Past the terms and the
    /// setup sheet unless `firstRun`; with the sample content unless
    /// `demo` is false (the empty states).
    @MainActor
    func tourLaunch(
        demo: Bool = true,
        conversation: String? = nil,
        firstRun: Bool = false,
        environment: [String: String] = [:],
        arguments: [String] = []
    ) -> XCUIApplication {
        let config = DesignTourConfig.current
        // Dark is asked for here as well as by the script (`simctl ui
        // appearance`), which is what reliably switches a Simulator.
        // Light is never forced: that would undo the script's setting.
        if config.isDark { XCUIDevice.shared.appearance = .dark }
        let app = XCUIApplication()
        if demo {
            app.launchEnvironment["AIG_DEMO"] = "1"
            app.launchEnvironment["AIG_DEMO_LANG"] = config.language
        }
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchArguments += [
            "-AppleLanguages", "(\(config.language))",
            "-AppleLocale", config.language.replacingOccurrences(of: "-", with: "_"),
        ]
        if !firstRun {
            app.launchArguments += ["-hasAcceptedTerms", "YES", "-hasSeenSetup", "YES"]
        }
        if let size = config.contentSize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        if let conversation {
            app.launchArguments += ["-lastConversationId", conversation]
        }
        app.launchArguments += arguments
        app.launch()
        return app
    }

    /// Saves the screen as `<tag>-<name>.png` in the run's folder and
    /// attaches it to the test, so the result bundle has it too. The whole
    /// screen, not the app's first window: menus, alerts and the keyboard
    /// live in windows of their own.
    @MainActor
    func tourSnap(_ name: String) {
        let config = DesignTourConfig.current
        let shot = XCUIScreen.main.screenshot()
        let fileName = "\(config.tag)-\(name).png"
        try? FileManager.default.createDirectory(at: config.directory, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: config.directory.appendingPathComponent(fileName))
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The same screen further down: `name-2`, `name-3`, as many as `pages`.
    @MainActor
    func tourSnapScrolling(_ app: XCUIApplication, _ name: String, pages: Int) {
        tourSnap(name)
        guard pages > 1 else { return }
        for page in 2...pages {
            app.swipeUp()
            usleep(700_000)
            tourSnap("\(name)-\(page)")
        }
    }
}
