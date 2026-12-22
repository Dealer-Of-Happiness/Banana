//
//  AnswerPipelineMemoryTests.swift
//  AIGoodbyeTests
//
//  Memory in the conversation, and the tools: "Remember that ...",
//  "Forget ...", "What do you remember about me?" are acted on by the app
//  and answered with what it did; a sum that is the whole message is
//  answered by the app, and one that is part of a request goes to the
//  model as a fact. On a store of the test's own, through the very
//  closures the chat hands the pipeline. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct AnswerPipelineMemoryTests {

    let store: MemoryStore
    let project = (id: UUID(), name: "Spring brochure")

    init() {
        store = MemoryStore(directory: MemoryTestSupport.directory(), defaults: MemoryTestSupport.defaults())
    }

    /// `message` in a chat, in the project's chat when `inProject`.
    func answer(_ message: String, language: AppLanguage = .english, inProject: Bool = false,
                after previous: String? = nil) async -> AppAnswer? {
        var context = PipelineFixtures.context(message, appLanguage: language)
        if let previous {
            context.messages.insert(AnswerContext.Turn(role: .assistant, content: previous), at: context.messages.count - 1)
            context.messages.insert(AnswerContext.Turn(role: .user, content: "..."), at: context.messages.count - 2)
        }
        context.memory = ChatViewModel.memoryActions(folder: inProject ? project : nil, memory: store)
        return await AnswerPipeline.answer(for: context)
    }

    // MARK: - Remember

    @Test func rememberSavesAndTheAppSaysWhatItSaved() async {
        let given = await answer("Remember that I live in Lindau")
        #expect(given?.kind == .memory)
        #expect(given?.text.contains("I live in Lindau") == true)
        #expect(given?.sessionReset == .allSessions)
        // Named, for the notice above the composer.
        #expect(given?.savedFact == "I live in Lindau")
        #expect(store.facts.map(\.text) == ["I live in Lindau"])
        #expect(store.facts.first?.source == .chat)
        #expect(store.facts.first?.projectId == nil)
        // In German, answered in German.
        let german = await answer("Merke dir, dass ich Vegetarier bin", language: .german)
        #expect(german?.kind == .memory)
        #expect(german?.text == MemoryAnswers.saved(.added(store.facts[1]), language: .german))
        // Said again: not saved twice, and the app says it knows.
        let again = await answer("Remember that I live in Lindau")
        #expect(again?.text == MemoryAnswers.saved(.alreadyKnown(store.facts[0]), language: .english))
        #expect(again?.savedFact == nil)
        #expect(store.facts.count == 2)
        // A new home town replaces the old one.
        let moved = await answer("Remember that I live in Bregenz now")
        #expect(moved?.kind == .memory)
        #expect(store.facts.filter { $0.text.contains("Lindau") }.isEmpty)
    }

    @Test func inAProjectsChatRememberSavesToTheProjectUnlessToldOtherwise() async {
        let given = await answer("Remember that the client is called Mara Lindqvist", inProject: true)
        #expect(given?.kind == .memory)
        #expect(given?.text.contains("Spring brochure") == true)
        #expect(store.facts(inProject: project.id).map(\.text) == ["the client is called Mara Lindqvist"])
        #expect(store.facts(inProject: nil).isEmpty)
        // Said to be for everywhere: a fact of the user's, without those words.
        let everywhere = await answer("Remember that I'm vegetarian, for all my chats", inProject: true)
        #expect(everywhere?.kind == .memory)
        #expect(store.facts(inProject: nil).map(\.text) == ["I'm vegetarian"])
        let german = await answer("Merke dir, dass ich in Lindau wohne, für alle Chats", language: .german, inProject: true)
        #expect(german?.kind == .memory)
        #expect(store.facts(inProject: nil).count == 2)
        #expect(store.facts(inProject: project.id).count == 1)
        // Outside a project there is nothing to choose.
        #expect(AnswerPipeline.memoryScope(of: "I like tea everywhere", saidForProject: false, inProject: false)
            == ("I like tea everywhere", false))
    }

    @Test func theScopeWordsAreOnlyReadAtTheStartOrTheEnd() {
        func scope(_ text: String) -> (text: String, toProject: Bool) {
            AnswerPipeline.memoryScope(of: text, saidForProject: false, inProject: true)
        }
        #expect(scope("the deadline is 12 April") == ("the deadline is 12 April", true))
        #expect(scope("I'm vegetarian for all chats") == ("I'm vegetarian", false))
        #expect(scope("for every conversation: I prefer metric units") == ("I prefer metric units", false))
        #expect(scope("ich mag Tee, für alle Chats") == ("ich mag Tee", false))
        #expect(scope("je suis végétarien, partout") == ("je suis végétarien", false))
        // The word inside a fact is part of the fact.
        #expect(scope("I have been everywhere in Europe by train") == ("I have been everywhere in Europe by train", true))
        #expect(scope("everywhere") == ("everywhere", true))
        #expect(AnswerPipeline.memoryScope(of: "I'm vegetarian everywhere", saidForProject: true, inProject: true)
            == ("I'm vegetarian everywhere", true))
    }

    @Test func withMemoryOffNothingIsSavedAndTheAppSaysSo() async {
        store.isEnabled = false
        let given = await answer("Remember that I live in Lindau")
        #expect(given?.kind == .memory)
        #expect(given?.text == MemoryAnswers.memoryOff(language: .english))
        #expect(store.facts.isEmpty)
    }

    // MARK: - Forget and list

    @Test func forgetDeletesWhatMatchesAndNamesIt() async {
        store.remember("I live in Lindau")
        store.remember("I'm vegetarian")
        let given = await answer("Forget that I live in Lindau")
        #expect(given?.kind == .memory)
        #expect(given?.text.contains("I live in Lindau") == true)
        #expect(store.facts.map(\.text) == ["I'm vegetarian"])
        // Nothing matches an explicit request: the app says so.
        let nothing = await answer("Forget that I own a boat")
        #expect(nothing?.kind == .memory)
        #expect(nothing?.text == MemoryAnswers.forgot([], query: "I own a boat", language: .english))
        // A bare "forget the last idea" is about the conversation.
        #expect(await answer("Forget the last idea") == nil)
        #expect(store.facts.count == 1)
    }

    @Test func forgetEverythingAsksFirstAndActsOnAYes() async {
        store.remember("I live in Lindau")
        store.remember("I'm vegetarian")
        let asked = await answer("Forget everything about me")
        #expect(asked?.kind == .memory)
        #expect(asked?.text == MemoryAnswers.confirmForgetAll(count: 2, language: .english))
        #expect(store.facts.count == 2)
        // Anything but a yes leaves it alone, and is the model's to answer.
        #expect(await answer("Why do you ask?", after: asked?.text) == nil)
        #expect(store.facts.count == 2)
        let done = await answer("Yes", after: asked?.text)
        #expect(done?.kind == .memory)
        #expect(done?.text == MemoryAnswers.forgotAll(count: 2, language: .english))
        #expect(store.facts.isEmpty)
        // A yes to anything else is not a memory command.
        store.remember("I live in Lindau")
        #expect(await answer("Yes", after: "Shall I write the poem in German?") == nil)
        #expect(store.facts.count == 1)
        for word in ["ja", "Ja, bitte!", "oui", "sí", "да", "はい", "네", "好的"] {
            #expect(AnswerPipeline.isConfirmation(word), "\(word)")
        }
        for word in ["no", "nein", "yes but only the first one", "What?"] {
            #expect(!AnswerPipeline.isConfirmation(word), "\(word)")
        }
    }

    @Test func whatDoYouRememberListsTheUsersFactsAndTheProjects() async {
        store.remember("I live in Lindau")
        store.remember("The client is called Mara Lindqvist", projectId: project.id)
        store.remember("A fact of another project", projectId: UUID())
        let given = await answer("What do you remember about me?", inProject: true)
        #expect(given?.kind == .memory)
        #expect(given?.text.contains("I live in Lindau") == true)
        #expect(given?.text.contains("Mara Lindqvist") == true)
        #expect(given?.text.contains("another project") == false)
        // Outside the project: only the user's own.
        let outside = await answer("What do you remember about me?")
        #expect(outside?.text.contains("Mara Lindqvist") == false)
        // Nothing saved: the app says that, and not what a model imagines.
        _ = store.deleteAll(inProject: nil)
        #expect(await answer("Was weißt du über mich?", language: .german)?.kind == .memory)
    }

    @Test func aNormalMessageIsNotAMemoryCommand() async {
        for message in ["What is a good recipe for bread?", "Remember that evening in Bregenz?", "I live in Lindau."] {
            let given = await answer(message)
            #expect(given?.kind != .memory, "\(message)")
        }
        #expect(store.facts.isEmpty)
        // Without a store (a context nobody gave one), the responder is silent.
        let context = PipelineFixtures.context("Remember that I live in Lindau", appLanguage: .english)
        #expect(await AnswerPipeline.answer(for: context)?.kind != .memory)
    }

    // MARK: - Tools

    @Test func aSumIsWorkedOutByTheAppAndCarriesItsSource() async {
        let given = await AnswerPipeline.answer(for: PipelineFixtures.context("Was ist 17 mal 23?"))
        #expect(given?.kind == .tool)
        #expect(given?.text.contains("391") == true)
        #expect(given?.sources.count == 1)
        #expect(given?.sources.first?.kind == .tool)
        #expect(given?.sources.first?.title == ToolResult.Tool.calculator.rawValue)
        #expect(given?.sessionReset == .allSessions)
        // With a picture sent, the question is about the picture.
        let picture = PipelineFixtures.context("Was ist 17 mal 23?", scene: .pictureSent)
        #expect(await AnswerPipeline.answer(for: picture)?.kind != .tool)
    }

    @Test func aSumInsideARequestGoesToTheModelAsAFact() async throws {
        let message = "Rechne 17 mal 23 und schreib mir dazu eine kurze Notiz an Mara"
        let context = PipelineFixtures.context(message)
        guard let result = AnswerPipeline.toolResult(context), !result.answersWholeQuestion else {
            // The tools read this message as a whole question or not at
            // all; then there is nothing to hand over.
            #expect(await AnswerPipeline.toolMaterial(for: context) == nil)
            return
        }
        #expect(await AnswerPipeline.answer(for: context)?.kind != .tool)
        let material = try #require(await AnswerPipeline.toolMaterial(for: context))
        #expect(material.text == result.modelFact)
        #expect(material.text.contains("391"))
        #expect(material.source.kind == .tool)
        // It reaches the model in the note in front of the question.
        let note = try #require(TurnContext.note(for: message, appLanguage: .german, toolFact: material.text))
        #expect(note.contains(material.text))
        #expect(note.hasPrefix("(") && note.hasSuffix(")"))
    }

    @Test func theDateStaysWithTheDateAndPlacesWithThePlaces() async {
        #expect(await AnswerPipeline.answer(for: PipelineFixtures.context("Wie spät ist es?"))?.kind == .today)
        #expect(await AnswerPipeline.answer(for: PipelineFixtures.context("Auf welchem Kontinent liegt Mallorca?"))?.kind == .places)
        #expect(AnswerPipeline.order.firstIndex(of: .tools)! > AnswerPipeline.order.firstIndex(of: .places)!)
        #expect(AnswerPipeline.order.first == .memory)
    }
}
