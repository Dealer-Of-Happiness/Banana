//
//  MemoryAnswersTests.swift
//  AIGoodbyeTests
//
//  The app's own answers about its memory: saved, replaced, forgotten,
//  listed, nothing found. In every app language. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct MemoryAnswersTests {

    static let languages = AppLanguage.allCases.filter { $0 != .automatic }

    static func fact(_ text: String, category: MemoryFact.Category? = nil, pinned: Bool = false, project: UUID? = nil,
                     at seconds: TimeInterval = 0) -> MemoryFact {
        MemoryFact(text: text, category: category, projectId: project, isPinned: pinned, createdAt: MemoryTestSupport.date(seconds))
    }

    @Test func everyLanguageHasEveryPhraseWithItsPlaceholders() {
        #expect(Set(MemoryAnswers.phrases.keys) == Set(Self.languages))
        for language in Self.languages {
            let phrases = MemoryAnswers.Phrases.for(language)
            let expected: [(String, [String])] = [
                (phrases.saved, ["{fact}"]), (phrases.savedToProject, ["{fact}", "{project}"]),
                (phrases.replaced, ["{old}", "{fact}"]), (phrases.alreadyKnown, ["{fact}"]),
                (phrases.nothingToSave, []), (phrases.memoryOff, []), (phrases.whereToFind, []),
                (phrases.forgotOne, ["{fact}"]), (phrases.forgotMany, ["{count}"]), (phrases.forgotAll, ["{count}"]),
                (phrases.forgetAllQuestion, ["{count}"]), (phrases.nothingFound, ["{query}"]),
                (phrases.listGlobal, []), (phrases.listProject, ["{project}"]), (phrases.listEmpty, []),
                (phrases.pinned, []), (phrases.andMore, ["{count}"]), (phrases.fromApp, []),
            ]
            for (text, keys) in expected {
                #expect(!text.isEmpty, "\(language)")
                for key in keys { #expect(text.contains(key), "\(language): \(text) lacks \(key)") }
                // No placeholder that nothing fills, and no dashes.
                let braces = text.components(separatedBy: "{").count - 1
                #expect(braces == keys.count, "\(language): \(text)")
                #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "\(language): \(text)")
            }
        }
        // Automatic reads the language the app is shown in, and never fails.
        #expect(!MemoryAnswers.Phrases.for(.automatic).saved.isEmpty)
    }

    @Test func savingIsConfirmedWithWhatWasSavedAndWhereToFindIt() {
        let fact = Self.fact("I live in Lindau")
        let english = MemoryAnswers.saved(.added(fact), language: .english)
        #expect(english == "Saved to memory: “I live in Lindau”.\n\nYou can see, change and delete what is remembered in Settings under Memory.")
        let german = MemoryAnswers.saved(.added(Self.fact("Ich wohne in Lindau")), language: .german)
        #expect(german.hasPrefix("Im Gedächtnis gespeichert: „Ich wohne in Lindau“."))
        #expect(german.contains("Einstellungen unter „Gedächtnis“"))

        let project = UUID()
        let own = Self.fact("The client is called Mara Lindqvist", project: project)
        #expect(MemoryAnswers.saved(.added(own), projectName: "Spring brochure", language: .english)
            .hasPrefix("Saved to the memory of the project “Spring brochure”: “The client is called Mara Lindqvist”."))
        // A global fact saved from inside a project is not said to be the project's.
        #expect(MemoryAnswers.saved(.added(fact), projectName: "Spring brochure", language: .english).hasPrefix("Saved to memory:"))

        let replaced = MemoryAnswers.saved(.replaced(previous: fact, fact: Self.fact("I live in Bregenz")), language: .english)
        #expect(replaced.hasPrefix("Updated in memory: “I live in Lindau” is now “I live in Bregenz”."))
        #expect(MemoryAnswers.saved(.alreadyKnown(fact), language: .english) == "That is already in memory: “I live in Lindau”.")
        #expect(MemoryAnswers.saved(.rejected, language: .german).hasPrefix("Es gab nichts zu speichern."))
        #expect(MemoryAnswers.memoryOff(language: .german).contains("ausgeschaltet"))

        for language in Self.languages {
            for outcome in [MemorySaveOutcome.added(fact), .replaced(previous: fact, fact: own), .alreadyKnown(fact), .rejected] {
                let answer = MemoryAnswers.saved(outcome, projectName: "P", language: language)
                #expect(!answer.contains("{"), "\(language): \(answer)")
                if outcome != .rejected { #expect(answer.contains(outcome.fact!.text), "\(language)") }
            }
        }
    }

    @Test func forgettingNamesWhatWentOrSaysThatNothingMatched() {
        let one = [Self.fact("I live in Lindau")]
        #expect(MemoryAnswers.forgot(one, query: "I live in Lindau", language: .english) == "Forgotten: “I live in Lindau”.")
        let two = one + [Self.fact("I was born in Lindau")]
        #expect(MemoryAnswers.forgot(two, query: "Lindau", language: .german)
            == "Vergessen (2):\n• I live in Lindau\n• I was born in Lindau")
        #expect(MemoryAnswers.forgot([], query: "my address", language: .english) == "Nothing in memory matches “my address”.")
        #expect(MemoryAnswers.forgot([], query: "meine Adresse", language: .german) == "Im Gedächtnis steht nichts, das zu „meine Adresse“ passt.")
        #expect(MemoryAnswers.confirmForgetAll(count: 12, language: .english) == "Delete everything in memory, 12 entries in all? This cannot be undone.")
        #expect(MemoryAnswers.confirmForgetAll(count: 0, language: .english).hasPrefix("Nothing is saved in memory yet."))
        #expect(MemoryAnswers.forgotAll(count: 12, language: .german) == "Das Gedächtnis ist jetzt leer. 12 Einträge wurden gelöscht.")
        for language in Self.languages {
            for answer in [MemoryAnswers.forgot(two, query: "Lindau", language: language),
                           MemoryAnswers.forgot([], query: "Lindau", language: language),
                           MemoryAnswers.confirmForgetAll(count: 3, language: language),
                           MemoryAnswers.forgotAll(count: 3, language: language)] {
                #expect(!answer.contains("{"), "\(language): \(answer)")
                #expect(answer.contains("Lindau") || answer.contains("3"), "\(language): \(answer)")
            }
        }
    }

    @Test func theListShowsWhatIsStoredGlobalAndForTheProject() {
        let project = UUID()
        let global = [
            Self.fact("The spare key is under the mat", at: 0),
            Self.fact("I work as a nurse", at: 1),
            Self.fact("I live in Lindau", at: 2),
            Self.fact("My name is Jonas von Halden", pinned: true, at: 3),
            Self.fact("I prefer short answers", at: 4),
        ]
        let own = [Self.fact("The client is called Mara Lindqvist", project: project)]
        let answer = MemoryAnswers.list(global: global, project: own, projectName: "Spring brochure", language: .english)
        #expect(answer == """
            This is what is remembered about you:
            • My name is Jonas von Halden (pinned)
            • I live in Lindau
            • I prefer short answers
            • I work as a nurse
            • The spare key is under the mat

            For the project “Spring brochure”:
            • The client is called Mara Lindqvist

            This list comes straight from the app's memory, not from the language model. You can see, change and delete what is remembered in Settings under Memory.
            """)

        let german = MemoryAnswers.list(global: global, language: .german)
        #expect(german.hasPrefix("Das ist über dich gemerkt:\n• My name is Jonas von Halden (angeheftet)"))
        #expect(!german.contains("Projekt"))
        #expect(german.contains("nicht vom Sprachmodell"))

        #expect(MemoryAnswers.list(global: [], language: .english) == "Nothing is saved in memory yet. Write “Remember that ...” and it will be.")
        // Only the project has facts: its heading, no empty global one.
        let onlyProject = MemoryAnswers.list(global: [], project: own, projectName: "Spring brochure", language: .english)
        #expect(onlyProject.hasPrefix("For the project “Spring brochure”:\n• The client"))

        let many = (0..<50).map { Self.fact("Fact number \($0)", category: .other, at: Double($0)) }
        let long = MemoryAnswers.list(global: many, language: .english, limit: 40)
        #expect(long.contains("• Fact number 39\nand 10 more"))
        #expect(!long.contains("Fact number 40"))

        for language in Self.languages {
            let text = MemoryAnswers.list(global: global, project: own, projectName: "Spring brochure", language: language)
            #expect(!text.contains("{"), "\(language): \(text)")
            #expect(text.contains("Spring brochure") && text.contains("• I live in Lindau"), "\(language)")
            #expect(text.contains(MemoryAnswers.Phrases.for(language).pinned))
        }
    }

    @Test func categoriesAndSourcesHaveTitlesForTheMemoryScreen() {
        #expect(MemoryFact.Category.allCases.count == 5)
        #expect(Set(MemoryFact.Category.allCases.map(\.title)).count == 5)
        #expect(Set(MemoryFact.Source.allCases.map(\.title)).count == 3)
        #expect(!ProjectError.tooManyDocuments.errorDescription!.isEmpty)
    }
}
