//
//  IntentLogicTests.swift
//  AIGoodbyeTests
//
//  What the intents decide before and after the model's part: which engine
//  may answer outside the app, what a question in a project is asked with,
//  what happens to text that is too long (it is cut at a sentence, and the
//  user is told), what is refused behind the lock, and what the recorder
//  is asked to do from outside. Stores in memory and on temporary folders;
//  invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct IntentLogicTests {

    // MARK: Which engine answers

    private func snapshot(
        appleIntelligence: Bool = false, loaded: String? = nil, selected: String = "qwen-2b",
        downloaded: [String] = [], appIsRunning: Bool = false, isSimulator: Bool = false
    ) -> IntentAnswering.EngineSnapshot {
        IntentAnswering.EngineSnapshot(
            appleIntelligenceId: "apple", appleIntelligenceAvailable: appleIntelligence, loadedModelId: loaded,
            selectedModelId: selected, downloadedModelIds: downloaded, appIsRunning: appIsRunning, isSimulator: isSimulator
        )
    }

    @Test func appleIntelligenceAnswersWhenItIsThere() {
        let choice = IntentAnswering.choose(
            preferred: nil, in: snapshot(appleIntelligence: true, loaded: "qwen-2b", downloaded: ["qwen-2b"], appIsRunning: true)
        )
        #expect(choice == .use("apple"))
    }

    @Test func aModelAlreadyInMemoryAnswersWithoutTheApp() {
        #expect(IntentAnswering.choose(preferred: nil, in: snapshot(loaded: "qwen-4b", downloaded: ["qwen-2b", "qwen-4b"])) == .use("qwen-4b"))
    }

    @Test func aDownloadedModelNeedsTheOpenApp() {
        #expect(IntentAnswering.choose(preferred: nil, in: snapshot(downloaded: ["qwen-2b"])) == .needsApp)
        #expect(IntentAnswering.choose(preferred: nil, in: snapshot(downloaded: ["qwen-2b"], appIsRunning: true)) == .use("qwen-2b"))
    }

    @Test func theChatsModelIsPreferredAmongTheDownloaded() {
        let both = ["qwen-08b", "qwen-4b"]
        #expect(IntentAnswering.choose(preferred: nil, in: snapshot(selected: "qwen-4b", downloaded: both, appIsRunning: true)) == .use("qwen-4b"))
        // The chat is set to a model that is not on the device: the first that is.
        #expect(IntentAnswering.choose(preferred: nil, in: snapshot(selected: "qwen-9b", downloaded: both, appIsRunning: true)) == .use("qwen-08b"))
    }

    @Test func withNoModelAtAllThatIsWhatIsSaid() {
        #expect(IntentAnswering.choose(preferred: nil, in: snapshot()) == .noEngine)
    }

    @Test func aNamedModelAnswersOrNothingDoes() {
        // Named and in memory.
        #expect(IntentAnswering.choose(preferred: "qwen-4b", in: snapshot(appleIntelligence: true, loaded: "qwen-4b")) == .use("qwen-4b"))
        // Named and on disk: only in the open app, even with Apple Intelligence there.
        #expect(IntentAnswering.choose(preferred: "qwen-4b", in: snapshot(appleIntelligence: true, downloaded: ["qwen-4b"])) == .needsApp)
        #expect(IntentAnswering.choose(preferred: "qwen-4b", in: snapshot(downloaded: ["qwen-4b"], appIsRunning: true)) == .use("qwen-4b"))
        // Named and gone: never answered by another model without a word.
        #expect(IntentAnswering.choose(preferred: "qwen-4b", in: snapshot(appleIntelligence: true, downloaded: ["qwen-2b"], appIsRunning: true)) == .notReady("qwen-4b"))
        #expect(IntentAnswering.choose(preferred: "apple", in: snapshot(downloaded: ["qwen-2b"], appIsRunning: true)) == .notReady("apple"))
        #expect(IntentAnswering.choose(preferred: "apple", in: snapshot(appleIntelligence: true)) == .use("apple"))
    }

    @Test func theSimulatorsCannedEngineAnswersForAnyModel() {
        #expect(IntentAnswering.choose(preferred: nil, in: snapshot(selected: "qwen-2b", isSimulator: true)) == .use("qwen-2b"))
        #expect(IntentAnswering.choose(preferred: "qwen-9b", in: snapshot(isSimulator: true)) == .use("qwen-9b"))
    }

    // MARK: Asking in a project, with a persona

    @Test func aPlainQuestionBringsNoPromptOfItsOwn() async throws {
        try await withSystem { system in
            let setup = try AskSetup.make(question: "Wie spät ist es?", project: nil, persona: nil, model: nil, in: system.content(.locked))
            #expect(setup.isPlain)
            #expect(setup.instructions == nil)
        }
    }

    @Test func aQuestionInAProjectIsAskedWithItsInstructionsAndNotes() async throws {
        try await withSystem { system in
            let folder = system.manager.createFolder(name: "Reise an den Bodensee")
            try system.projects.setInstructions("Antworte knapp und nenne immer die Abfahrtszeit.", for: folder.id)
            system.projects.remember("Die Fähre nach Konstanz fährt um 10:15 Uhr.", in: folder.id)
            // Known to the app, but not part of the project.
            system.memory.remember("Ich wohne in Bregenz.")

            let setup = try AskSetup.make(
                question: "Wann fährt die Fähre?", project: folder.id, persona: nil, model: nil, in: system.content()
            )
            // Wherever the builder puts them for this model: in the
            // session's instructions or in the note with the question.
            let prompt = try #require(setup.instructions) + "\n" + setup.prompt(for: "Wann fährt die Fähre?")
            #expect(setup.folderId == folder.id)
            #expect(!setup.isPlain)
            #expect(prompt.contains("Antworte knapp und nenne immer die Abfahrtszeit."))
            #expect(prompt.contains("Die Fähre nach Konstanz fährt um 10:15 Uhr."))
            #expect(!prompt.contains("Bregenz"))
        }
    }

    @Test func thePersonaAskedForWinsOverTheProjectsOwn() async throws {
        try await withSystem { system in
            let own = Persona(name: "Reiseplaner", instructions: "Plane kurze Wege und nenne Fahrzeiten.", symbol: "map")
            let other = Persona(name: "Lektor", instructions: "Korrigiere jeden Satz behutsam.", symbol: "pencil")
            system.personas.add(own)
            system.personas.add(other)
            // Selected in the app: never used outside it.
            system.personas.selectedId = other.id
            let folder = system.manager.createFolder(name: "Reise")
            try system.projects.setDefaultPersona(own.id, for: folder.id)
            let content = system.content()

            let withProjectPersona = try AskSetup.make(question: "Plan?", project: folder.id, persona: nil, model: nil, in: content)
            #expect(withProjectPersona.instructions?.contains("Plane kurze Wege") == true)
            #expect(withProjectPersona.instructions?.contains("Korrigiere jeden Satz") == false)
            #expect(withProjectPersona.prompt(for: "Plan?").hasSuffix("Plan?"))

            let asked = try AskSetup.make(question: "Plan?", project: folder.id, persona: other.id, model: nil, in: content)
            #expect(asked.personaId == other.id)
            #expect(asked.instructions?.contains("Korrigiere jeden Satz behutsam.") == true)
            #expect(asked.instructions?.contains("Plane kurze Wege") == false)

            let personaOnly = try AskSetup.make(question: "Plan?", project: nil, persona: own.id, model: nil, in: content)
            #expect(personaOnly.instructions?.contains("Plane kurze Wege") == true)
        }
    }

    @Test func aProjectIsNotReadBehindTheLockAndAMissingOneIsReported() async {
        await withSystem { system in
            let folder = system.manager.createFolder(name: "Steuer 2026")
            #expect(throws: IntentFailure.locked) {
                try AskSetup.make(question: "Frist?", project: folder.id, persona: nil, model: nil, in: system.content(.locked))
            }
            #expect(throws: IntentFailure.projectNotFound) {
                try AskSetup.make(question: "Frist?", project: UUID(), persona: nil, model: nil, in: system.content())
            }
        }
    }

    @Test func aModelThatCannotAnswerIsRefusedByName() async {
        await withSystem { system in
            let gone = ModelEntity(id: AIModel.qwen35_4B.id, name: AIModel.qwen35_4B.name)
            #expect(throws: IntentFailure.modelNotReady(AIModel.qwen35_4B.name)) {
                try AskSetup.make(question: "Hallo", project: nil, persona: nil, model: gone, in: system.content())
            }
            let ready = ModelEntity(id: AIModel.qwen35_2B.id, name: AIModel.qwen35_2B.name)
            let setup = try? AskSetup.make(question: "Hallo", project: nil, persona: nil, model: ready, in: system.content())
            #expect(setup?.modelId == AIModel.qwen35_2B.id)
            // A model alone changes who answers, not what it is told.
            #expect(setup?.instructions == nil)
        }
    }

    @Test func aQuestionThatWasCutSaysHowMuchWasRead() {
        let long = String(repeating: "Wie weit ist es von Lindau nach Bregenz? ", count: 120)
        let cut = Limits.cut(long, to: Limits.sharedTextCharacters)
        #expect(cut.wasCut)
        #expect(cut.text.hasSuffix("?"))
        let note = AskSetup.cutNote(cut)
        #expect(note?.contains(cut.keptCount.formatted(.number.locale(L10n.locale))) == true)
        #expect(note?.contains(cut.originalCount.formatted(.number.locale(L10n.locale))) == true)
        #expect(AskSetup.cutNote(Limits.cut("Kurz.", to: Limits.sharedTextCharacters)) == nil)
    }

    // MARK: Starting a chat

    @Test func aChatStartsWithThePromptInItsProjectWithItsPersonaAndModel() async throws {
        try await withSystem { system in
            let folder = system.manager.createFolder(name: "Reise")
            let persona = Persona.builtIns[1]
            let model = ModelEntity(id: AIModel.qwen35_2B.id, name: AIModel.qwen35_2B.name)
            let plan = try StartChatPlan.make(
                prompt: "  Plane einen Tag in Konstanz.  ", project: folder.id, persona: persona.id,
                model: model, sends: true, in: system.content()
            )
            #expect(plan.request == StartChatRequest(
                prompt: "Plane einen Tag in Konstanz.", folderId: folder.id, personaId: persona.id,
                modelId: AIModel.qwen35_2B.id, sends: true
            ))
            #expect(plan.message == L10n.text("Your chat is open in AiGoodbye."))
        }
    }

    @Test func aPromptThatIsTooLongIsCutAtASentenceAndTheUserIsTold() async throws {
        try await withSystem { system in
            let long = String(repeating: "Bitte fasse den Fahrplan der Fähre zusammen. ", count: 100)
            let plan = try StartChatPlan.make(prompt: long, project: nil, persona: nil, model: nil, sends: false, in: system.content())
            #expect(plan.request.prompt.count <= Limits.sharedTextCharacters)
            #expect(plan.request.prompt.hasSuffix("zusammen."))
            #expect(plan.request.sends == false)
            #expect(plan.message.contains(L10n.text("Your message is ready in AiGoodbye. Tap Send to ask it.")))
            #expect(plan.message.contains(plan.request.prompt.count.formatted(.number.locale(L10n.locale))))
        }
    }

    @Test func behindTheLockAChatIsPromisedForAfterTheUnlock() async throws {
        try await withSystem { system in
            let folder = system.manager.createFolder(name: "Reise")
            let plan = try StartChatPlan.make(prompt: "Hallo", project: folder.id, persona: nil, model: nil, sends: true, in: system.content(.locked))
            #expect(plan.request.folderId == folder.id)
            #expect(plan.message == L10n.text("AiGoodbye is locked. Your chat starts as soon as you unlock it."))
        }
    }

    @Test func aChatInAProjectThatIsGoneStartsOutsideAndSaysSo() async throws {
        try await withSystem { system in
            let plan = try StartChatPlan.make(prompt: "Hallo", project: UUID(), persona: nil, model: nil, sends: true, in: system.content())
            #expect(plan.request.folderId == nil)
            #expect(plan.message.contains(L10n.text("That project is no longer there, so the chat is outside any project.")))
        }
    }

    @Test func anEmptyPromptAndAnUnreadyModelAreRefused() async {
        await withSystem { system in
            #expect(throws: IntentFailure.emptyText) {
                try StartChatPlan.make(prompt: " \n ", project: nil, persona: nil, model: nil, sends: true, in: system.content())
            }
            #expect(throws: IntentFailure.notSetUp) {
                try StartChatPlan.make(prompt: "Hallo", project: nil, persona: nil, model: nil, sends: true, in: system.content(.beforeTerms))
            }
            let gone = ModelEntity(id: AIModel.qwen35_4B.id, name: AIModel.qwen35_4B.name)
            #expect(throws: IntentFailure.modelNotReady(AIModel.qwen35_4B.name)) {
                try StartChatPlan.make(prompt: "Hallo", project: nil, persona: nil, model: gone, sends: true, in: system.content())
            }
        }
    }

    // MARK: Searching

    @Test func searchSaysHowManyChatsAndNamesTheNewest() async throws {
        try await withSystem { system in
            system.addChat("Fahrplan Mai", question: "Wann fährt die Fähre?", answer: "Um 10:15 Uhr.")
            system.addChat("Fahrplan Juni", question: "Und im Juni?", answer: "Um 9:45 Uhr.")
            let content = system.content()

            let two = try await ChatSearchAnswer.search("Fahrplan", in: content)
            #expect(two.count == 2)
            #expect(ChatSearchAnswer.message(for: two, query: " Fahrplan ") == L10n.text("\(2) chats mention \"\("Fahrplan")\". The most recent is \("Fahrplan Juni")."))

            let one = try await ChatSearchAnswer.search("9:45", in: content)
            #expect(ChatSearchAnswer.message(for: one, query: "9:45") == L10n.text("One chat mentions \"\("9:45")\": \("Fahrplan Juni")."))

            let none = try await ChatSearchAnswer.search("Zeppelin", in: content)
            #expect(ChatSearchAnswer.message(for: none, query: "Zeppelin") == L10n.text("No chat mentions \"\("Zeppelin")\"."))
        }
    }

    @Test func searchIsRefusedBehindTheLockAndWithoutText() async {
        await withSystem { system in
            system.addChat("Fahrplan")
            await #expect(throws: IntentFailure.locked) { try await ChatSearchAnswer.search("Fahrplan", in: system.content(.locked)) }
            await #expect(throws: IntentFailure.emptyText) { try await ChatSearchAnswer.search("  ", in: system.content()) }
            await #expect(throws: IntentFailure.notSetUp) { try await ChatSearchAnswer.search("Fahrplan", in: system.content(.beforeTerms)) }
        }
    }

    // MARK: Notes

    @Test func aNoteIsSavedToMemory() async throws {
        try await withSystem { system in
            let saved = try NoteSaving.save("Mein Hausarzt ist in Lindau.\n", project: nil, in: system.content())
            #expect(saved.text == "Mein Hausarzt ist in Lindau.")
            #expect(saved.message == L10n.text("Saved to memory."))
            #expect(!saved.wasCut)
            #expect(system.memory.facts(inProject: nil).map(\.text) == ["Mein Hausarzt ist in Lindau."])
        }
    }

    @Test func aNoteIsSavedToAProjectAndNotToEveryChat() async throws {
        try await withSystem { system in
            let folder = system.manager.createFolder(name: "Reise an den Bodensee")
            let saved = try NoteSaving.save("Die Fähre fährt um 10:15 Uhr.", project: folder.id, in: system.content())
            #expect(saved.message == L10n.text("Saved to the notes of \("Reise an den Bodensee")."))
            #expect(system.projects.facts(for: folder.id).map(\.text) == ["Die Fähre fährt um 10:15 Uhr."])
            #expect(system.memory.facts(inProject: nil).isEmpty)
        }
    }

    @Test func aNoteThatIsTooLongIsCutAtASentenceAndTheUserIsTold() async throws {
        try await withSystem { system in
            let long = String(repeating: "Der Verein trifft sich jeden Montag in Lindau. ", count: 12)
            let saved = try NoteSaving.save(long, project: nil, in: system.content())
            #expect(saved.wasCut)
            #expect(saved.text.count <= MemoryStore.maxCharacters)
            #expect(saved.text.hasSuffix("Lindau."))
            #expect(saved.message.contains("\(MemoryStore.maxCharacters)"))
            #expect(saved.message.contains("\(saved.text.count)"))
            // What was said was saved, to the character.
            #expect(system.memory.facts(inProject: nil).map(\.text) == [saved.text])
        }
    }

    @Test func savingTheSameNoteTwiceSaysSoAndWithMemoryOffThatIsSaid() async throws {
        try await withSystem { system in
            _ = try NoteSaving.save("Mara Lindqvist hat am 3. Mai Geburtstag.", project: nil, in: system.content())
            let again = try NoteSaving.save("Mara Lindqvist hat am 3. Mai Geburtstag.", project: nil, in: system.content())
            #expect(again.message == L10n.text("That was already saved."))
            #expect(system.memory.facts.count == 1)

            system.memory.isEnabled = false
            let off = try NoteSaving.save("Der Schlüssel liegt beim Nachbarn.", project: nil, in: system.content())
            #expect(off.message.contains(L10n.text("Memory is switched off in AiGoodbye, so chats do not use it until you switch it on.")))
        }
    }

    @Test func noNoteIsSavedBehindTheLockOrWithoutText() async {
        await withSystem { system in
            #expect(throws: IntentFailure.locked) { try NoteSaving.save("Falsche Angabe.", project: nil, in: system.content(.locked)) }
            #expect(throws: IntentFailure.emptyText) { try NoteSaving.save(" \n ", project: nil, in: system.content()) }
            #expect(throws: IntentFailure.projectNotFound) { try NoteSaving.save("Notiz.", project: UUID(), in: system.content()) }
            #expect(system.memory.facts.isEmpty)
        }
    }

    // MARK: A recording's summary

    private static let meeting = String(
        repeating: "Jonas von Halden eröffnet die Sitzung in Lindau und begrüßt alle Mitglieder. Mara Lindqvist berichtet über den neuen Fahrplan der Fähre nach Konstanz. ",
        count: 4
    )

    @Test func theSummaryARecordingHasIsReturnedAsItIs() async throws {
        try await withSystem { system in
            let recording = system.addRecording("Vorstandssitzung", transcript: Self.meeting, summary: "## Beschlüsse\n- Fahrplan ab Mai.")
            let summary = try await RecordingAnswers.summary(of: recording, in: system.content()) { _ in
                Issue.record("A stored summary must not be made again.")
                return .init(title: "", summary: "")
            }
            #expect(summary == "## Beschlüsse\n- Fahrplan ab Mai.")
        }
    }

    @Test func aShortRecordingWithoutASummaryGetsOneAndKeepsIt() async throws {
        try await withSystem { system in
            #expect(RecordingSummarizer.isWorthSummarizing(Self.meeting))
            let recording = system.addRecording(
                RecordingSummarizer.fallbackTitle(from: Self.meeting), transcript: Self.meeting
            )
            let summary = try await RecordingAnswers.summary(of: recording, in: system.content()) { asked in
                #expect(asked.id == recording.id)
                return .init(title: "Vorstandssitzung Fahrplan", summary: " - Neuer Fahrplan ab Mai. \n")
            }
            #expect(summary == "- Neuer Fahrplan ab Mai.")
            let stored = try #require(system.recordings.recordings.first { $0.id == recording.id })
            #expect(stored.summary == "- Neuer Fahrplan ab Mai.")
            // The automatic title is replaced, as the recorder screen does.
            #expect(stored.title == "Vorstandssitzung Fahrplan")
        }
    }

    @Test func aTitleTheUserChoseIsKept() async throws {
        try await withSystem { system in
            let recording = system.addRecording("Mein Titel", transcript: Self.meeting)
            _ = try await RecordingAnswers.summary(of: recording, in: system.content()) { _ in
                .init(title: "Anderer Titel", summary: "- Punkt.")
            }
            #expect(system.recordings.recordings.first { $0.id == recording.id }?.title == "Mein Titel")
        }
    }

    @Test func aLongRecordingIsNotSummarizedFromItsFirstPage() async {
        await withSystem { system in
            let long = String(repeating: Self.meeting, count: 10)
            #expect(long.count > Limits.summarizeCharacters)
            let recording = system.addRecording("Mitgliederversammlung", transcript: long)
            await #expect(throws: IntentFailure.summaryNeedsApp) {
                try await RecordingAnswers.summary(of: recording, in: system.content()) { _ in
                    Issue.record("A long recording must not be summarized here.")
                    return .init(title: "", summary: "")
                }
            }
            #expect(system.recordings.recordings.first?.summary == nil)
        }
    }

    @Test func aFewSentencesAreTheirOwnSummaryAndSilenceHasNone() async throws {
        try await withSystem { system in
            let brief = system.addRecording("Notiz", transcript: "Milch kaufen.")
            let words = try await RecordingAnswers.summary(of: brief, in: system.content()) { _ in
                Issue.record("A few words are not summarized.")
                return .init(title: "", summary: "")
            }
            #expect(words == "Milch kaufen.")

            let silent = system.addRecording("Stille", transcript: "  ")
            await #expect(throws: IntentFailure.noTranscript) {
                try await RecordingAnswers.summary(of: silent, in: system.content()) { _ in .init(title: "", summary: "") }
            }
        }
    }
}

// MARK: - The recorder from outside

/// These share the one `RecordingRemote` and the App Group's defaults, so
/// they run one after the other.
@MainActor
@Suite(.serialized)
struct RecordingRemoteTests {

    @Test func aStartRequestIsHonouredOnceAndOnlyWhileFresh() {
        let remote = RecordingRemote.shared
        let now = Date()
        _ = remote.consumeStartRequest(now: now)

        #expect(!remote.consumeStartRequest(now: now))
        remote.requestStart(now: now)
        #expect(remote.consumeStartRequest(now: now.addingTimeInterval(5)))
        #expect(!remote.consumeStartRequest(now: now.addingTimeInterval(6)))

        // Left waiting behind a lock nobody opened: not sprung on the
        // user the next day.
        remote.requestStart(now: now)
        #expect(!remote.consumeStartRequest(now: now.addingTimeInterval(RecordingRemote.startRequestLifetime + 1)))
        // And gone, not kept for a later look.
        #expect(!remote.consumeStartRequest(now: now.addingTimeInterval(10)))
    }

    @Test func stoppingWithNoRecorderOpenSaysSo() async {
        RecordingRemote.shared.detachForTesting()
        #expect(await RecordingRemote.shared.stop() == .notRecording)
    }

    @Test func stoppingAsksTheScreenAndReportsWhatItSaved() async {
        await withSystem { system in
            let remote = RecordingRemote.shared
            defer { remote.detachForTesting() }
            var asked = 0
            remote.attachForTesting(phase: .recording) { _ in
                asked += 1
                system.addRecording("Vorstandssitzung")
            }
            let outcome = await remote.stop(store: system.recordings)
            #expect(asked == 1)
            guard case .stopped(let saved) = outcome else {
                Issue.record("The recording was not stopped.")
                return
            }
            #expect(saved?.title == "Vorstandssitzung")
        }
    }

    @Test func aRecordingOfSilenceIsStoppedWithNothingSavedAndAnIdleRecorderIsLeftAlone() async {
        await withSystem { system in
            let remote = RecordingRemote.shared
            defer { remote.detachForTesting() }
            remote.attachForTesting(phase: .paused) { _ in }
            #expect(await remote.stop(store: system.recordings) == .stopped(saved: nil))

            var asked = false
            remote.attachForTesting(phase: .idle) { _ in asked = true }
            #expect(await remote.stop(store: system.recordings) == .notRecording)
            remote.attachForTesting(phase: .finishing) { _ in asked = true }
            #expect(await remote.stop(store: system.recordings) == .notRecording)
            #expect(!asked)
        }
    }
}
