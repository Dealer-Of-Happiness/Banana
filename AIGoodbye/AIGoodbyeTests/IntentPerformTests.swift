//
//  IntentPerformTests.swift
//  AIGoodbyeTests
//
//  The intents themselves, run end to end on the Simulator: an intent is
//  created as Shortcuts creates it, its parameters are set, `perform()` is
//  called, and what it returns and what it left in the stores is checked.
//  Where an answer is asked for, the Simulator's canned engine gives it
//  (the same one the app's chat uses there), so the whole path runs: the
//  question's size limit, the project's prompt, the engine's exclusive
//  use, the answer.
//
//  The intents read the app's content through `SystemContent.current()`.
//  Each test puts its own stores there, so nothing the host app has saved
//  on the Simulator is read or changed; and because that is one shared
//  place, the tests run one after the other.
//

import AppIntents
import Foundation
import Testing
@testable import AIGoodbye

@MainActor
@Suite(.serialized)
struct IntentPerformTests {

    /// Runs `body` with the intents looking at a fresh set of stores.
    private func withIntents(
        _ exposure: SystemExposure = .open, _ body: (SystemHarness) async throws -> Void
    ) async rethrows {
        let harness = await SystemHarness()
        // Whatever the canned engine is asked for answers; a model that
        // is not Apple Intelligence keeps the real one out of it on a Mac
        // that has it.
        harness.models = [.qwen35_2B]
        SystemContent.override = harness.content(exposure)
        defer {
            SystemContent.override = nil
            harness.cleanUp()
        }
        try await body(harness)
    }

    private var cannedModel: ModelEntity {
        ModelEntity(id: AIModel.qwen35_2B.id, name: AIModel.qwen35_2B.name)
    }

    // MARK: Entity queries, as the system calls them

    @Test func theChatQueryFindsSuggestsAndResolves() async throws {
        try await withIntents { system in
            let lease = system.addChat("Mietvertrag Lindau")
            system.addChat("Geschenk für Mara", incognito: true)
            let query = ChatEntity.defaultQuery

            let suggested = try await query.suggestedEntities()
            let matching = try await query.entities(matching: "mietvertrag")
            let resolved = try await query.entities(for: [lease.id])
            #expect(suggested.map(\.id) == [lease.id])
            #expect(matching.map(\.id) == [lease.id])
            #expect(resolved.first?.title == "Mietvertrag Lindau")
        }
    }

    @Test func theOtherQueriesReadTheSameStores() async throws {
        try await withIntents { system in
            let folder = system.manager.createFolder(name: "Reise an den Bodensee")
            let recording = system.addRecording("Vorstandssitzung")
            let document = try await system.library.add(name: "Satzung.pdf", fullText: "Sitz in Lindau.")

            let projects = try await ProjectEntity.defaultQuery.entities(matching: "Reise")
            let recordings = try await RecordingEntity.defaultQuery.suggestedEntities()
            let documents = try await LibraryDocumentEntity.defaultQuery.entities(for: [document.id])
            let personas = try await PersonaEntity.defaultQuery.suggestedEntities()
            let models = try await ModelEntity.defaultQuery.suggestedEntities()
            #expect(projects.map(\.id) == [folder.id])
            #expect(recordings.map(\.id) == [recording.id])
            #expect(documents.first?.name == "Satzung.pdf")
            #expect(personas.count == Persona.builtIns.count)
            #expect(models.map(\.id) == [AIModel.qwen35_2B.id])
        }
    }

    // MARK: Search

    @Test func searchChatsReturnsTheChatsThatMention() async throws {
        try await withIntents { system in
            let ferry = system.addChat("Wochenende", question: "Wann fährt die Fähre?", answer: "Die Fähre nach Konstanz fährt um 10:15 Uhr.")
            system.addChat("Einkauf", question: "Was brauche ich?", answer: "Mehl und Eier.")
            system.addChat("Geheim", question: "Die Fähre als Überraschung", answer: "Gute Idee.", incognito: true)

            let intent = SearchChatsIntent()
            intent.query = "Fähre"
            let found = try #require(try await intent.perform().value)
            #expect(found.map(\.id) == [ferry.id])
        }
    }

    @Test func searchIsRefusedWhileTheAppIsLocked() async {
        await withIntents(.locked) { system in
            system.addChat("Fahrplan")
            let intent = SearchChatsIntent()
            intent.query = "Fahrplan"
            await #expect(throws: IntentFailure.locked) { _ = try await intent.perform() }
        }
    }

    // MARK: Notes

    @Test func addNoteSavesToMemoryAndToAProject() async throws {
        try await withIntents { system in
            let folder = system.manager.createFolder(name: "Reise an den Bodensee")

            let global = AddNoteIntent()
            global.note = "Mein Hausarzt ist in Lindau."
            let saved = try await global.perform().value
            #expect(saved == "Mein Hausarzt ist in Lindau.")

            let scoped = AddNoteIntent()
            scoped.note = "Die Fähre fährt um 10:15 Uhr."
            scoped.project = IntentLookup.projects([folder.id], in: system.content()).first
            _ = try await scoped.perform()

            #expect(system.memory.facts(inProject: nil).map(\.text) == ["Mein Hausarzt ist in Lindau."])
            #expect(system.projects.facts(for: folder.id).map(\.text) == ["Die Fähre fährt um 10:15 Uhr."])
        }
    }

    // MARK: Recordings

    @Test func theTranscriptOfTheNewestRecordingComesBackWhenNoneIsNamed() async throws {
        try await withIntents { system in
            system.addRecording("Montagsrunde", transcript: "Alte Runde.", createdAt: Date(timeIntervalSince1970: 1_780_000_000))
            system.addRecording("Freitagsrunde", transcript: "Mara Lindqvist berichtet aus Bregenz.", createdAt: Date(timeIntervalSince1970: 1_780_400_000))

            let newest = try await GetRecordingTranscriptIntent().perform().value
            #expect(newest == "Mara Lindqvist berichtet aus Bregenz.")

            let named = GetRecordingTranscriptIntent()
            named.recording = try await RecordingEntity.defaultQuery.entities(matching: "Montagsrunde").first
            let older = try await named.perform().value
            #expect(older == "Alte Runde.")
        }
    }

    @Test func summarizeRecordingReturnsTheStoredSummary() async throws {
        try await withIntents { system in
            system.addRecording("Vorstandssitzung", summary: "## Beschlüsse\n- Fahrplan ab Mai.")
            let summary = try await SummarizeRecordingIntent().perform().value
            #expect(summary == "## Beschlüsse\n- Fahrplan ab Mai.")
        }
    }

    @Test func withNoRecordingsBothSaySo() async {
        await withIntents { _ in
            await #expect(throws: IntentFailure.noRecordings) { _ = try await GetRecordingTranscriptIntent().perform() }
            await #expect(throws: IntentFailure.noRecordings) { _ = try await SummarizeRecordingIntent().perform() }
        }
    }

    @Test func stopRecordingAsksTheRecorderOnScreen() async throws {
        try await withIntents { system in
            let remote = RecordingRemote.shared
            defer { remote.detachForTesting() }
            var stopped = false
            remote.attachForTesting(phase: .recording) { _ in stopped = true }
            _ = try await StopRecordingIntent().perform()
            #expect(stopped)

            // With no recorder open it reports that, and throws nothing.
            remote.detachForTesting()
            _ = try await StopRecordingIntent().perform()
            #expect(system.recordings.recordings.isEmpty)
        }
    }

    // MARK: Library

    @Test func aLibraryDocumentsTextComesBack() async throws {
        try await withIntents { system in
            let document = try await system.library.add(name: "Satzung.pdf", fullText: "Der Verein hat seinen Sitz in Lindau.")
            let intent = GetLibraryDocumentTextIntent()
            intent.document = try #require(IntentLookup.documents([document.id], in: system.content()).first)
            let text = try await intent.perform().value
            #expect(text == "Der Verein hat seinen Sitz in Lindau.")
        }
    }

    // MARK: Ask

    #if targetEnvironment(simulator)
    @Test func askAnswersThroughTheEngine() async throws {
        try await withIntents { _ in
            let intent = AskAiGoodbyeIntent()
            intent.question = "Wie weit ist es von Lindau nach Bregenz?"
            intent.model = cannedModel
            let answer = try #require(try await intent.perform().value)
            // The canned engine quotes what it was asked.
            #expect(answer.contains("Wie weit ist es von Lindau nach Bregenz?"))
            // The engine is free again for the chat.
            #expect(EngineHost.shared.engine.claimUtility())
            EngineHost.shared.engine.releaseUtility()
        }
    }

    @Test func askInAProjectSendsTheProjectsPromptAndTheQuestion() async throws {
        try await withIntents { system in
            let folder = system.manager.createFolder(name: "Reise an den Bodensee")
            try system.projects.setInstructions("Nenne immer die Abfahrtszeit.", for: folder.id)

            let intent = AskAiGoodbyeIntent()
            intent.question = "Wann fährt die Fähre?"
            intent.project = IntentLookup.projects([folder.id], in: system.content()).first
            intent.model = cannedModel
            let answer = try #require(try await intent.perform().value)
            #expect(answer.contains("Wann fährt die Fähre?"))
            // What the model was sent ends with the question itself.
            #expect(EngineHost.shared.engine.lastSimulatorPrompt?.hasSuffix("Wann fährt die Fähre?") == true)
        }
    }

    @Test func aQuestionThatIsTooLongIsCutAndTheAnswerSaysSo() async throws {
        try await withIntents { _ in
            let long = String(repeating: "Wie weit ist es von Lindau nach Bregenz? ", count: 120)
            let intent = AskAiGoodbyeIntent()
            intent.question = long
            intent.model = cannedModel
            let answer = try #require(try await intent.perform().value)
            let sent = try #require(EngineHost.shared.engine.lastSimulatorPrompt)
            #expect(sent.count <= Limits.sharedTextCharacters)
            #expect(sent.hasSuffix("Bregenz?"))
            #expect(answer.contains(sent.count.formatted(.number.locale(L10n.locale))))
            #expect(answer.contains(long.count.formatted(.number.locale(L10n.locale))))
        }
    }

    @Test func askRefusesAModelThatIsNotOnTheDevice() async {
        await withIntents { _ in
            let intent = AskAiGoodbyeIntent()
            intent.question = "Hallo"
            intent.model = ModelEntity(id: AIModel.qwen35_4B.id, name: AIModel.qwen35_4B.name)
            await #expect(throws: IntentFailure.modelNotReady(AIModel.qwen35_4B.name)) { _ = try await intent.perform() }
        }
    }

    @Test func theEngineAnswersAPromptOnItsOwn() async throws {
        let answer = try await IntentAnswering.generate(prompt: "Sag Hallo nach Konstanz.", model: .qwen35_2B)
        #expect(answer.contains("Sag Hallo nach Konstanz."))
    }

    @Test func anAnswerThatTakesTooLongIsGivenUpAndTheEngineIsFreed() async {
        await #expect(throws: IntentAnsweringError.self) {
            _ = try await IntentAnswering.generate(prompt: "Hallo", model: .qwen35_2B, timeout: .milliseconds(50))
        }
        #expect(EngineHost.shared.engine.claimUtility())
        EngineHost.shared.engine.releaseUtility()
    }
    #endif
}
