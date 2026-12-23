//
//  IntegrationTruthTests.swift
//  AIGoodbyeTests
//
//  Sentences that went stale when the 4.0 branches came together, each
//  held to what the app does now: the legal text named model sizes the
//  catalog had outgrown, the app's own answer sent people to a Send
//  Feedback in the side menu after it had moved to Settings, and the unit
//  tests read a word list left on the Simulator by a UI test.
//

import Testing
import Foundation
@testable import AIGoodbye

@MainActor
struct IntegrationTruthTests {

    @Test func theLegalTextNamesNoModelSizes() throws {
        // "About 1 to 6 GB" was true for two years and then for nobody:
        // an iPad's catalog reaches past it and a Mac's far past it.
        let downloads = try #require(LegalText.onboardingSections.first { $0.title == L10n.text("Model Downloads") })
        #expect(!downloads.body.contains("GB"), "\(downloads.body)")
        #expect(downloads.body.range(of: #"\d"#, options: .regularExpression) == nil, "a figure that can go stale: \(downloads.body)")
        // What it says instead is checked where it can be: the size is
        // on every row of the catalog.
        for model in AIModel.allModels where model.backend == .mlx {
            #expect(!model.size.isEmpty, "\(model.name) shows no size")
        }
    }

    @Test func greetingsForTheDeveloperPointToWhereSendFeedbackIs() {
        // In Settings since the side menu became the list of chats.
        let english = DeveloperAnswers.Phrases.for(.english).greetings
        #expect(english.contains("in Settings"))
        #expect(!english.localizedCaseInsensitiveContains("side menu"))
        let german = DeveloperAnswers.Phrases.for(.german).greetings
        #expect(german.contains("in den Einstellungen"))
        #expect(!german.contains("Seitenmenü"))
        // Every language names the command; none of them a menu.
        let menus = ["menu latéral", "menú lateral", "menu laterale", "menu lateral", "боковом меню", "бічному меню",
                     "πλαϊνό μενού", "サイドメニュー", "사이드 메뉴", "侧边菜单", "側邊選單"]
        for (language, phrases) in DeveloperAnswers.phrases {
            for menu in menus {
                #expect(!phrases.greetings.contains(menu), "\(language): \(phrases.greetings)")
            }
        }
        #expect(DeveloperAnswers.phrases.count == 13)
    }

    /// The string catalog as it is in the repository (the tests run in a
    /// Simulator, which reads the Mac's files).
    private static func catalogStrings() throws -> [String: Any] {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AIGoodbye/Localizable.xcstrings")
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        return try #require(root["strings"] as? [String: Any])
    }

    /// A string with a wording of its own for the Mac ("Click to talk",
    /// "Managed by macOS") keeps its own wording everywhere else: in
    /// English that is the key itself. The catalog of the merged 4.0 has
    /// the Mac's wording in both places for all fifteen such strings, so
    /// an iPhone in English says "Click to talk" and "Managed by macOS -
    /// uses no app storage". (Every other language is right.)
    ///
    /// Known and reported: the catalog belongs to the translations branch
    /// (fix/l10n-final), where each of these needs
    /// `localizations.en.variations.device.other` set back to its key.
    /// When that is merged this test says the known issue is gone; take
    /// `withKnownIssue` away then and it guards the catalog from there.
    @Test func englishOffTheMacKeepsItsOwnWording() throws {
        let strings = try Self.catalogStrings()
        var wrong: [String] = []
        for (key, entry) in strings {
            guard let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any],
                  let english = localizations["en"] as? [String: Any],
                  let device = (english["variations"] as? [String: Any])?["device"] as? [String: Any],
                  let other = ((device["other"] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
            else { continue }
            if other != key { wrong.append("\(key) -> \(other)") }
        }
        withKnownIssue("English shows the Mac's wording on iPhone and iPad; to be fixed in the catalog on fix/l10n-final") {
            #expect(wrong.isEmpty, "\(wrong.count) strings: \(wrong.sorted().joined(separator: " | "))")
        }
    }

    @Test func aWordListOnTheSimulatorDoesNotReachTheTests() {
        // The tests run inside the app, on whatever its copy on this
        // Simulator holds. The UI test that restores a backup leaves a
        // word list there, and its names went into the prompts other
        // tests compare.
        let defaults = UserDefaults.standard
        let before = defaults.stringArray(forKey: RecordingStore.vocabularyKey)
        defer { defaults.set(before, forKey: RecordingStore.vocabularyKey) }
        defaults.set(["Jonas von Halden", "Igel-the-Lotti-Rocker"], forKey: RecordingStore.vocabularyKey)
        #expect(NameHints.savedVocabulary().isEmpty)
    }
}
