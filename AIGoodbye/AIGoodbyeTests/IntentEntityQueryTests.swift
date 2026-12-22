//
//  IntentEntityQueryTests.swift
//  AIGoodbyeTests
//
//  How Siri and Shortcuts find the app's content: chats, projects,
//  recordings, personas, library documents and models, by id, by name and
//  as suggestions. And what they are not given: a private chat ever, a
//  title while the app is locked, a suggestion the system would keep while
//  the lock or the Spotlight setting says no. Stores in memory and on
//  temporary folders; invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct IntentEntityQueryTests {

    // MARK: Chats

    @Test func chatsComeBackByIdInTheOrderAsked() async {
        await withSystem { system in
            let lease = system.addChat("Mietvertrag Lindau")
            let trip = system.addChat("Ausflug nach Bregenz")
            let found = IntentLookup.chats([trip.id, UUID(), lease.id], in: system.content())
            #expect(found.map(\.id) == [trip.id, lease.id])
            #expect(found.first?.title == "Ausflug nach Bregenz")
            #expect(found.first?.preview == "Etwa neun Kilometer am See entlang.")
        }
    }

    @Test func aChatCarriesItsProjectName() async {
        await withSystem { system in
            let folder = system.manager.createFolder(name: "Reise an den Bodensee")
            let chat = system.addChat("Fähre nach Konstanz", folder: folder)
            let entity = IntentLookup.chats([chat.id], in: system.content()).first
            #expect(entity?.projectName == "Reise an den Bodensee")
        }
    }

    @Test func anUntitledChatIsNamedAsTheAppNamesIt() async {
        await withSystem { system in
            let chat = system.manager.createConversation()
            let entity = IntentLookup.chats([chat.id], in: system.content()).first
            #expect(entity?.title == L10n.text("New Chat"))
        }
    }

    @Test func aPrivateChatIsInNoAnswer() async {
        await withSystem { system in
            let secret = system.addChat("Geschenk für Mara", question: "Was schenke ich Mara Lindqvist?", incognito: true)
            system.addChat("Fahrplan")
            let content = system.content()
            #expect(IntentLookup.chats([secret.id], in: content).isEmpty)
            #expect(!IntentLookup.suggestedChats(in: content).contains { $0.id == secret.id })
            #expect(await IntentLookup.searchChats("Geschenk", in: content).isEmpty)
            #expect(await IntentLookup.searchChats("Mara Lindqvist", in: content).isEmpty)
            #expect(throws: IntentFailure.chatNotFound) { try IntentLookup.conversation(secret.id, in: content) }
        }
    }

    @Test func suggestionsAreTheNewestChatsWithSomethingInThem() async {
        await withSystem { system in
            let older = system.addChat("Älterer Chat")
            _ = system.manager.createConversation()
            let newer = system.addChat("Neuerer Chat")
            let suggested = IntentLookup.suggestedChats(in: system.content())
            #expect(suggested.map(\.id) == [newer.id, older.id])
        }
    }

    @Test func suggestionsStopAtTheLimit() async {
        await withSystem { system in
            for number in 0..<(IntentLookup.suggestionLimit + 5) { system.addChat("Chat \(number)") }
            #expect(IntentLookup.suggestedChats(in: system.content()).count == IntentLookup.suggestionLimit)
        }
    }

    @Test(arguments: [SystemExposure.locked, .unlockedWithLock, .hidden, .beforeTerms])
    func nothingIsSuggestedWhenTitlesMayNotBePublished(exposure: SystemExposure) async {
        await withSystem { system in
            let folder = system.manager.createFolder(name: "Verein")
            system.addChat("Protokoll", folder: folder)
            system.addRecording("Vorstandssitzung")
            _ = try? await system.library.add(name: "Satzung.pdf", fullText: "Der Verein hat seinen Sitz in Lindau.")
            let content = system.content(exposure)
            #expect(IntentLookup.suggestedChats(in: content).isEmpty)
            #expect(IntentLookup.suggestedProjects(in: content).isEmpty)
            #expect(IntentLookup.suggestedRecordings(in: content).isEmpty)
            #expect(IntentLookup.suggestedDocuments(in: content).isEmpty)
        }
    }

    @Test func behindTheLockAnEntityKeepsItsIdAndLosesItsTitle() async {
        await withSystem { system in
            let folder = system.manager.createFolder(name: "Steuer 2026")
            let chat = system.addChat("Brief ans Finanzamt", folder: folder)
            let recording = system.addRecording("Termin beim Steuerberater", summary: "Unterlagen bis Freitag.")
            let document = try? await system.library.add(name: "Bescheid.pdf", fullText: "Bescheid für 2025.")
            let content = system.content(.locked)

            let chatEntity = IntentLookup.chats([chat.id], in: content).first
            #expect(chatEntity?.id == chat.id)
            #expect(chatEntity?.title == L10n.text("Chat (AiGoodbye is locked)"))
            #expect(chatEntity?.preview == "")
            #expect(chatEntity?.projectName == nil)

            let projectEntity = IntentLookup.projects([folder.id], in: content).first
            #expect(projectEntity?.id == folder.id)
            #expect(projectEntity?.name == L10n.text("Project (AiGoodbye is locked)"))

            let recordingEntity = IntentLookup.recordings([recording.id], in: content).first
            #expect(recordingEntity?.id == recording.id)
            #expect(recordingEntity?.title == L10n.text("Recording (AiGoodbye is locked)"))
            #expect(recordingEntity?.excerpt == "")
            #expect(recordingEntity?.hasSummary == false)

            let documentEntity = IntentLookup.documents([document?.id ?? UUID()], in: content).first
            #expect(documentEntity?.name == L10n.text("Document (AiGoodbye is locked)"))
        }
    }

    @Test func behindTheLockNothingIsFoundByText() async {
        await withSystem { system in
            let folder = system.manager.createFolder(name: "Steuer 2026")
            system.addChat("Brief ans Finanzamt", folder: folder)
            system.addRecording("Termin beim Steuerberater")
            let content = system.content(.locked)
            #expect(await IntentLookup.searchChats("Finanzamt", in: content).isEmpty)
            #expect(IntentLookup.projects(matching: "Steuer", in: content).isEmpty)
            #expect(IntentLookup.recordings(matching: "Termin", in: content).isEmpty)
            #expect(throws: IntentFailure.locked) { try IntentLookup.recording(nil, in: content) }
            #expect(throws: IntentFailure.locked) { try IntentLookup.folder(folder.id, in: content) }
        }
    }

    @Test func beforeTheTermsNothingExists() async {
        await withSystem { system in
            let chat = system.addChat("Fahrplan")
            let content = system.content(.beforeTerms)
            #expect(IntentLookup.chats([chat.id], in: content).isEmpty)
            #expect(throws: IntentFailure.notSetUp) { try IntentLookup.conversation(chat.id, in: content) }
        }
    }

    // MARK: Searching chats

    @Test func aChatIsFoundByItsTitle() async {
        await withSystem { system in
            let lease = system.addChat("Mietvertrag Lindau")
            system.addChat("Ausflug nach Bregenz")
            let hits = await IntentLookup.searchChats("mietvertrag", in: system.content())
            #expect(hits.map(\.chat.id) == [lease.id])
            // A title match shows the chat's last line.
            #expect(hits.first?.snippet == "Etwa neun Kilometer am See entlang.")
        }
    }

    @Test func aChatIsFoundByWhatWasSaidInIt() async {
        await withSystem { system in
            let chat = system.addChat(
                "Wochenende", question: "Wann fährt das Schiff nach Konstanz?",
                answer: "Das Schiff nach Konstanz fährt um 10:15 Uhr ab Hafen Lindau."
            )
            system.addChat("Einkauf", question: "Was brauche ich für Käsespätzle?", answer: "Mehl, Eier, Bergkäse.")
            let hits = await IntentLookup.searchChats("Hafen", in: system.content())
            #expect(hits.map(\.chat.id) == [chat.id])
            #expect(hits.first?.snippet.contains("Hafen Lindau") == true)
        }
    }

    @Test func searchIgnoresCaseAndAccents() async {
        await withSystem { system in
            let chat = system.addChat("Übungsplan für Mara")
            let hits = await IntentLookup.searchChats("ubungsplan", in: system.content())
            #expect(hits.map(\.chat.id) == [chat.id])
        }
    }

    @Test func aSpokenPhraseFindsTheChatWhoseTitleSharesItsWords() async {
        await withSystem { system in
            let lease = system.addChat("Mietvertrag Wohnung Lindau", question: "Bitte prüfen.", answer: "Gern.")
            system.addChat("Rezept Käsespätzle", question: "Wie lange?", answer: "Zwanzig Minuten.")
            // Not in any title or message as a phrase.
            let hits = await IntentLookup.searchChats("Mietvertrag für die Wohnung", in: system.content())
            #expect(hits.map(\.chat.id) == [lease.id])
        }
    }

    @Test func anEmptySearchFindsNothing() async {
        await withSystem { system in
            system.addChat("Fahrplan")
            #expect(await IntentLookup.searchChats("   ", in: system.content()).isEmpty)
        }
    }

    // MARK: Projects

    @Test func projectsAreFoundByIdAndByName() async {
        await withSystem { system in
            let trip = system.manager.createFolder(name: "Reise an den Bodensee")
            let tax = system.manager.createFolder(name: "Steuer 2026")
            system.addChat("Fähre", folder: trip)
            system.addChat("Hotel", folder: trip)
            let content = system.content()

            let byId = IntentLookup.projects([tax.id, trip.id], in: content)
            #expect(byId.map(\.name) == ["Steuer 2026", "Reise an den Bodensee"])
            #expect(byId.last?.chatCount == 2)
            #expect(IntentLookup.projects(matching: "bodensee", in: content).map(\.id) == [trip.id])
            #expect(IntentLookup.projects(matching: "Garten", in: content).isEmpty)
            #expect(Set(IntentLookup.suggestedProjects(in: content).map(\.id)) == [trip.id, tax.id])
        }
    }

    @Test func aDeletedProjectIsReportedAsGone() async {
        await withSystem { system in
            let folder = system.manager.createFolder(name: "Umzug")
            system.manager.deleteFolder(folder)
            #expect(throws: IntentFailure.projectNotFound) { try IntentLookup.folder(folder.id, in: system.content()) }
        }
    }

    // MARK: Recordings

    @Test func withoutARecordingNamedTheNewestIsMeant() async throws {
        try await withSystem { system in
            system.addRecording("Montagsrunde", createdAt: Date(timeIntervalSince1970: 1_780_000_000))
            let newest = system.addRecording("Freitagsrunde", createdAt: Date(timeIntervalSince1970: 1_780_400_000))
            system.addRecording("Mittwochsrunde", createdAt: Date(timeIntervalSince1970: 1_780_200_000))
            let meant = try IntentLookup.recording(nil, in: system.content())
            #expect(meant.id == newest.id)
        }
    }

    @Test func withNoRecordingsThatIsSaid() async {
        await withSystem { system in
            #expect(throws: IntentFailure.noRecordings) { try IntentLookup.recording(nil, in: system.content()) }
            #expect(throws: IntentFailure.recordingNotFound) { try IntentLookup.recording(UUID(), in: system.content()) }
        }
    }

    @Test func recordingsAreFoundByTitleFirstThenByWhatWasSaid() async {
        await withSystem { system in
            let said = system.addRecording(
                "Vorstandssitzung", transcript: "Wir sprechen über den Fahrplan der Fähre nach Konstanz."
            )
            let titled = system.addRecording("Fahrplan Besprechung", transcript: "Kurze Runde ohne Ergebnis.")
            system.addRecording("Arzttermin", transcript: "Bitte nüchtern erscheinen.")
            let found = IntentLookup.recordings(matching: "Fahrplan", in: system.content())
            #expect(found.map(\.id) == [titled.id, said.id])
        }
    }

    @Test func aRecordingEntityShowsTheBeginningOfItsSummary() async {
        await withSystem { system in
            let recording = system.addRecording(
                "Vorstandssitzung", summary: "## Beschlüsse\n- **Fahrplan** wird im Mai geändert.\n- Kasse geprüft."
            )
            let entity = IntentLookup.recordings([recording.id], in: system.content()).first
            #expect(entity?.hasSummary == true)
            #expect(entity?.duration == 754)
            // Plain text, not Markdown.
            #expect(entity?.excerpt.hasPrefix("Beschlüsse Fahrplan wird im Mai geändert.") == true)
        }
    }

    // MARK: Personas, documents, models

    @Test func personasAreFoundAndTheUsersOwnAreHeldBackBehindTheLock() async {
        await withSystem { system in
            let own = Persona(name: "Reiseplaner", instructions: "Plane kurze Wege.", symbol: "map")
            system.personas.add(own)
            let open = system.content()
            #expect(IntentLookup.personas(matching: "reise", in: open).map(\.id) == [own.id])
            #expect(IntentLookup.suggestedPersonas(in: open).count == Persona.builtIns.count + 1)
            #expect(IntentLookup.personas([own.id], in: open).first?.symbol == "map")

            let locked = system.content(.locked)
            #expect(IntentLookup.personas([own.id], in: locked).isEmpty)
            #expect(IntentLookup.suggestedPersonas(in: locked).count == Persona.builtIns.count)
            #expect(IntentLookup.persona(own.id, in: locked) == nil)
        }
    }

    @Test func libraryDocumentsAreFoundByIdAndByName() async throws {
        try await withSystem { system in
            let rules = try await system.library.add(name: "Satzung Verein.pdf", fullText: "Der Verein hat seinen Sitz in Lindau.")
            let plan = try await system.library.add(name: "Fahrplan 2026.pdf", fullText: "Abfahrt 10:15 Uhr.")
            let content = system.content()
            #expect(IntentLookup.documents([plan.id], in: content).first?.name == "Fahrplan 2026.pdf")
            #expect(IntentLookup.documents(matching: "satzung", in: content).map(\.id) == [rules.id])
            #expect(Set(IntentLookup.suggestedDocuments(in: content).map(\.id)) == [rules.id, plan.id])
            let found = try IntentLookup.document(rules.id, in: content)
            #expect(found.characterCount == 37)
            #expect(await content.documentText(rules.id) == "Der Verein hat seinen Sitz in Lindau.")
            #expect(throws: IntentFailure.documentNotFound) { try IntentLookup.document(UUID(), in: content) }
        }
    }

    @Test func modelsAreTheOnesThatCanAnswerAndAnOldIdStillHasItsName() async {
        await withSystem { system in
            let content = system.content()
            #expect(IntentLookup.models(in: content).map(\.id) == [AIModel.appleIntelligence.id, AIModel.qwen35_2B.id])
            #expect(IntentLookup.models(matching: "qwen", in: content).map(\.id) == [AIModel.qwen35_2B.id])
            // Not usable now, but a saved shortcut still shows what it named.
            let old = IntentLookup.models([AIModel.qwen35_4B.id, "no-such-model"], in: content)
            #expect(old.map(\.name) == [AIModel.qwen35_4B.name])
        }
    }

    // MARK: Matching what was said to a name

    @Test func aNameContainingThePhraseComesFirstAndAPrefixBeforeThat() {
        let names: [(id: Int, name: String)] = [
            (1, "Altes Protokoll Verein"), (2, "Verein Lindau"), (3, "Vereinsfest"), (4, "Garten")
        ]
        #expect(IntentText.rank(names, for: "verein") == [2, 3, 1])
    }

    @Test func halfOfTheWordsAreEnoughAndFewerAreNot() {
        let names: [(id: Int, name: String)] = [
            (1, "Mietvertrag Wohnung Lindau"), (2, "Wohnung streichen"), (3, "Rezept")
        ]
        // Three of four words, then one of four (not enough).
        #expect(IntentText.rank(names, for: "Mietvertrag Wohnung Lindau Kaution") == [1])
        // One of two.
        #expect(IntentText.rank(names, for: "Wohnung kaufen") == [1, 2])
    }

    @Test func rankingKeepsTheOrderOfEqualMatchesAndIgnoresAnEmptyQuery() {
        let names: [(id: Int, name: String)] = [(7, "Fahrplan Mai"), (8, "Fahrplan Juni")]
        #expect(IntentText.rank(names, for: "Fahrplan") == [7, 8])
        #expect(IntentText.rank(names, for: "  ").isEmpty)
    }

    @Test func wordsAreFoldedAndSingleLettersDropped() {
        #expect(IntentText.words(of: "Die Übung, a b: Café!") == ["die", "ubung", "cafe"])
        // A single character is a word where there are no spaces.
        #expect(IntentText.words(of: "茶 と 水").contains("茶"))
    }
}
