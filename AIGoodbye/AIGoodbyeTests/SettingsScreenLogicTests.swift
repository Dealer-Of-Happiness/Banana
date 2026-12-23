//
//  SettingsScreenLogicTests.swift
//  AIGoodbyeTests
//
//  The rules behind Settings and its screens that can be checked without
//  a screen: what the list's one footer and the Privacy Center say for
//  every combination of iCloud sync, Online lookup and the link to the
//  user's own devices; how the Memory screen groups notes; where About
//  cuts a paragraph; what a persona's row says about it.
//
//  The sentences are compared in the language the tests run in (English).
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct SettingsTruthTests {

    /// Every combination of the four switches (lookup, sync, using other
    /// devices, sharing this one's models).
    private static let states = AppTruth.Settings.allCombinations

    /// "Everything stays on this device" is said only while nothing is
    /// switched on that sends something off it, and each switch that is
    /// on is named with where to turn it off.
    @Test func theSettingsFooterNamesEverySwitchThatIsOn() {
        #expect(Self.states.count == 16)
        for state in Self.states {
            let footer = ScreenTruth.settingsFooter(state)
            #expect(footer.contains("Everything stays on this device") == (state == .defaults), "\(state): \(footer)")
            #expect(footer.contains(ScreenTruth.lookupIsOn()) == state.onlineLookup)
            #expect(footer.contains(ScreenTruth.syncIsOn()) == state.iCloudSync)
            #expect(footer.contains(ScreenTruth.usingDevicesIsOn()) == state.usesOtherDevices)
            #expect(footer.contains(ScreenTruth.sharingIsOn()) == state.sharesModels)
        }
        #expect(ScreenTruth.syncIsOn().contains("Your Data"), "the screen's name as its title has it")
        #expect(ScreenTruth.usingDevicesIsOn().contains("Devices"))
        #expect(ScreenTruth.sharingIsOn().contains("Devices"))
        // Two facts, two sentences: sharing sends nothing of this device's.
        #expect(ScreenTruth.usingDevicesIsOn() != ScreenTruth.sharingIsOn())
        #expect(ScreenTruth.usingDevicesIsOn().contains("memory notes and document passages"))
        #expect(!ScreenTruth.sharingIsOn().contains("memory notes"))
    }

    /// The Privacy Center's sentence about what the app is built to do.
    /// With "Use models from my other devices" on, "a model running on
    /// this device" and "never sent anywhere" are not said; with iCloud
    /// sync on as well, the sync is still named (it was dropped).
    @Test func thePrivacyCenterStaysTrueWithDevicesAndSyncOn() {
        for state in Self.states {
            let text = ScreenTruth.connections(state)
            #expect(text.contains("another device of yours") == state.usesOtherDevices, "\(state): \(text)")
            #expect(text.contains("Every answer is produced by a model running on this device.") == !state.usesOtherDevices)
            #expect(text.contains("iCloud sync is on") == state.iCloudSync, "\(state): \(text)")
            #expect(text.contains(ScreenTruth.sharingIsOn()) == state.sharesModels, "\(state): \(text)")
            #expect(text.contains("never sent anywhere") == (!state.usesOtherDevices && !state.iCloudSync), "\(state): \(text)")
            // Nothing is promised about staying put while a copy is in iCloud.
            if state.iCloudSync { #expect(!text.contains("never sent")) }
        }
    }

    /// The Knowledge Library says "on this device only" while that is so:
    /// not with a copy in iCloud, and not while its passages may go to a
    /// model on another device.
    @Test func theLibrarySaysWhereItsDocumentsAre() {
        for state in Self.states {
            let text = ScreenTruth.library(state)
            #expect(text.contains("on this device only") == state.keptOnlyHere, "\(state): \(text)")
            #expect(text.contains("iCloud") == state.iCloudSync)
            #expect(text.contains(ScreenTruth.usingDevicesIsOn()) == state.usesOtherDevices)
            #expect(text.contains("every chat"))
        }
    }

    /// One name for the thing: the chat's own word, "private".
    @Test func nothingInTheseSentencesSaysIncognito() {
        var texts = [ScreenTruth.lookupIsOn(), ScreenTruth.syncIsOn(), ScreenTruth.usingDevicesIsOn(), ScreenTruth.sharingIsOn(),
                     ScreenTruth.spotlight()]
        for state in Self.states {
            texts.append(ScreenTruth.settingsFooter(state))
            texts.append(ScreenTruth.connections(state))
            texts.append(ScreenTruth.library(state))
        }
        for text in texts {
            #expect(!text.localizedCaseInsensitiveContains("incognito"), "\(text)")
        }
    }

    /// "Managed by iOS" was shown on the Mac too.
    @Test func appleIntelligenceDoesNotNameASystemItMayNotRunOn() {
        let model = AIModel.appleIntelligence
        #expect(!model.memoryRequired.contains("iOS"))
        #expect(!model.fullDescription.contains("iOS"))
    }
}

struct MemoryScreenLayoutTests {

    private func fact(_ text: String, _ category: MemoryFact.Category, project: UUID? = nil) -> MemoryFact {
        var fact = MemoryFact(text: text, category: category)
        fact.projectId = project
        return fact
    }

    private func sections(_ facts: [MemoryFact], projects: [(id: UUID, name: String)] = []) -> [MemoryList.Section] {
        MemoryList.sections(of: facts, projects: projects, unnamedProject: "Project")
    }

    /// One note per category, as most people have at first: one list
    /// without headings, where there used to be a heading over each card.
    @Test func singleNotesStandTogetherWithoutHeadings() {
        let categories = Array(MemoryFact.Category.allCases.prefix(3))
        let facts = categories.enumerated().map { fact("Notiz \($0.offset)", $0.element) }
        let layout = MemoryScreenLayout.layout(sections(facts))
        #expect(layout.sections.isEmpty)
        #expect(Set(layout.loose.map(\.id)) == Set(facts.map(\.id)))
        // In the categories' own order.
        #expect(layout.loose.map(\.category) == categories)
    }

    @Test func aCategoryWithSeveralNotesKeepsItsHeading() throws {
        let categories = MemoryFact.Category.allCases
        let busy = try #require(categories.first)
        let quiet = try #require(categories.last)
        try #require(busy != quiet)
        let facts = [fact("Ich heiße Jonas von Halden", busy), fact("Ich wohne in Lindau", busy), fact("Mein Igel heißt Igel-the-Lotti-Rocker", quiet)]
        let layout = MemoryScreenLayout.layout(sections(facts))
        #expect(layout.loose.map(\.text) == ["Mein Igel heißt Igel-the-Lotti-Rocker"])
        #expect(layout.sections.count == 1)
        #expect(layout.sections.first?.kind == .category(busy))
        #expect(layout.sections.first?.facts.count == 2)
    }

    /// A project's notes keep the project's name over them, however few:
    /// the name says where they apply.
    @Test func aProjectsSingleNoteKeepsTheProjectsName() throws {
        let project = UUID()
        let category = try #require(MemoryFact.Category.allCases.first)
        let facts = [fact("Mara Lindqvist reist mit", category, project: project), fact("Ich trinke Tee", category)]
        let layout = MemoryScreenLayout.layout(sections(facts, projects: [(id: project, name: "Reise an den Bodensee")]))
        #expect(layout.loose.map(\.text) == ["Ich trinke Tee"])
        #expect(layout.sections.map(\.title) == ["Reise an den Bodensee"])
        #expect(layout.sections.first?.kind == .project(project))
    }

    @Test func nothingIsLostOrShownTwice() {
        let project = UUID()
        var facts: [MemoryFact] = []
        for (index, category) in MemoryFact.Category.allCases.enumerated() {
            for copy in 0...(index % 3) { facts.append(fact("Notiz \(index)-\(copy)", category)) }
        }
        facts.append(fact("Im Projekt", MemoryFact.Category.allCases[0], project: project))
        let layout = MemoryScreenLayout.layout(sections(facts, projects: [(id: project, name: "Küche")]))
        let shown = layout.loose.map(\.id) + layout.sections.flatMap { $0.facts.map(\.id) }
        #expect(shown.count == facts.count)
        #expect(Set(shown) == Set(facts.map(\.id)))
    }

    @Test func emptyIsEmpty() {
        let layout = MemoryScreenLayout.layout([])
        #expect(layout.loose.isEmpty && layout.sections.isEmpty)
        #expect(MemoryScreenLayout.searchThreshold == 8)
    }
}

struct AboutTextTests {

    @Test func theFirstSentenceIsCutAtItsFullStop() {
        let parts = AboutText.split("AiGoodbye is free. There are no subscriptions, no in-app purchases and no ads.")
        #expect(parts.first == "AiGoodbye is free.")
        #expect(parts.rest == "There are no subscriptions, no in-app purchases and no ads.")
    }

    /// A full stop inside a name or a number does not end the sentence.
    @Test func addressesAndVersionNumbersDoNotEndASentence() {
        let parts = AboutText.split("Visit aigoodbye.ai or email marketing@dealerofhappiness.com for Qwen3.5 questions. We would love to hear from you.")
        #expect(parts.first == "Visit aigoodbye.ai or email marketing@dealerofhappiness.com for Qwen3.5 questions.")
        #expect(parts.rest == "We would love to hear from you.")
    }

    @Test func oneSentenceHasNothingBehindReadMore() {
        let parts = AboutText.split("  Everything works offline.  ")
        #expect(parts.first == "Everything works offline.")
        #expect(parts.rest.isEmpty)
        #expect(AboutText.split("").first.isEmpty)
        #expect(AboutText.split("No full stop at all").rest.isEmpty)
    }

    @Test func questionsAndExclamationsCount() {
        #expect(AboutText.split("Questions or ideas? Visit aigoodbye.ai.").first == "Questions or ideas?")
        #expect(AboutText.split("Kostenlos! Keine Abos.").first == "Kostenlos!")
    }

    /// Chinese and Japanese end a sentence without a space after it.
    @Test func japaneseAndChineseSentencesAreCutToo() {
        let japanese = AboutText.split("AIはすべてこのデバイス上で動作します。サーバーもアカウントもありません。")
        #expect(japanese.first == "AIはすべてこのデバイス上で動作します。")
        #expect(japanese.rest == "サーバーもアカウントもありません。")
        let chinese = AboutText.split("AiGoodbye 免费。没有订阅，没有广告。")
        #expect(chinese.first == "AiGoodbye 免费。")
        #expect(chinese.rest == "没有订阅，没有广告。")
    }

    /// Every card of About, as shipped: the two parts put together are the
    /// whole text again, and the first is never the empty string.
    @MainActor
    @Test func everyCardOfAboutSplitsWithoutLosingText() {
        for section in LegalText.sections {
            let parts = AboutText.split(section.body)
            #expect(!parts.first.isEmpty, "\(section.title)")
            let joined = parts.rest.isEmpty ? parts.first : parts.first + " " + parts.rest
            #expect(joined == section.body.trimmingCharacters(in: .whitespacesAndNewlines), "\(section.title)")
        }
    }
}

@MainActor
struct PersonaSummaryTests {

    /// A built-in persona is described for the person choosing it, not
    /// by the first words of its prompt.
    @Test func builtInPersonasHaveALineForPeople() {
        for persona in Persona.builtIns {
            let line = PersonaSummary.line(for: persona)
            #expect(line != nil, "\(persona.name)")
            #expect(line?.hasPrefix("Act as") == false, "\(persona.name): \(line ?? "")")
            if !persona.instructions.isEmpty {
                #expect(line != persona.instructions)
            }
        }
        #expect(Set(Persona.builtIns.compactMap { PersonaSummary.line(for: $0) }).count == Persona.builtIns.count,
                "each has a line of its own")
    }

    @Test func aPersonaOfTheUsersShowsTheFirstLineOfItsInstructions() {
        let pirate = Persona(name: "Pirat", instructions: "  Sprich wie ein Seeräuber vom Bodensee.  \nNenne jeden Hafen beim Namen.", symbol: "star")
        #expect(PersonaSummary.line(for: pirate) == "Sprich wie ein Seeräuber vom Bodensee.")
        let empty = Persona(name: "Leer", instructions: "", symbol: "star")
        #expect(PersonaSummary.line(for: empty) == nil)
        let blank = Persona(name: "Leer", instructions: "\n  \n", symbol: "star")
        #expect(PersonaSummary.line(for: blank) == nil)
    }
}
