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
