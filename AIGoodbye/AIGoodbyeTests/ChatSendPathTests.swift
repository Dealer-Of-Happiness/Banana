//
//  ChatSendPathTests.swift
//  AIGoodbyeTests
//
//  A chat sent through the view model, end to end, with the Simulator's
//  echo engine in place of a model: what the session is told, what the
//  model is sent, what the app answers itself, and what is kept with each
//  answer. The chats are in a store in memory; memory and projects are the
//  host app's own stores, so every test removes what it saved.
//  Invented names.
//

#if targetEnvironment(simulator)

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
@Suite(.serialized)
struct ChatSendPathTests {

    /// An app state of the test's own: chats in memory, a downloadable
    /// model selected (the echo engine answers for it), and the settings
    /// the tests touch put back afterwards by `restore`.
    @MainActor
    final class Chat {
        let appState = AppState()
        var viewModel: ChatViewModel { appState.chatViewModel }
        let model = AIModel.qwen35_2B
        private let previousModel: AIModel
        private let previousConversation: String?
        private let previousSuggestions: SettingsManager.MemorySuggestions
        private let previousEarlierChats: Bool?
        private let memoryWasEnabled: Bool
        private var savedFacts: [String] = []
        private var folders: [UUID] = []

        init() async {
            previousConversation = UserDefaults.standard.string(forKey: "lastConversationId")
            previousModel = appState.engine.selectedModel
            previousSuggestions = appState.settings.memorySuggestions
            previousEarlierChats = appState.settings.useEarlierChats
            memoryWasEnabled = MemoryStore.shared.isEnabled
            await appState.conversationManager.initialize(inMemory: true)
            appState.engine.approveDownload(for: model)
            appState.engine.select(model)
            appState.settings.memorySuggestions = .ask
            appState.settings.useEarlierChats = false
            MemoryStore.shared.isEnabled = true
            viewModel.appState = appState
        }

        /// Type `text` and send it; returns when the answer is saved.
        func send(_ text: String) async {
            viewModel.inputText = text
            await viewModel.sendMessage()
        }

        /// A new chat, in a project with `instructions` when given.
        func newChat(project instructions: String? = nil) throws {
            var folderId: UUID?
            if let instructions {
                let folder = appState.conversationManager.createFolder(name: "Test project Bregenz")
                try ProjectStore.shared.setInstructions(instructions, for: folder.id)
                folders.append(folder.id)
                folderId = folder.id
            }
            let conversation = appState.conversationManager.createConversation(folderId: folderId)
            appState.currentConversation = conversation
            viewModel.loadConversation(conversation)
        }

        /// A fact this test expects to be saved, to be removed afterwards.
        func willSave(_ fact: String) { savedFacts.append(fact) }

        func restore() {
            for fact in savedFacts { MemoryStore.shared.forget(matching: fact) }
            for folder in folders {
                ProjectStore.shared.deleteProject(folder)
                _ = MemoryStore.shared.deleteAll(inProject: folder)
            }
            MemoryStore.shared.isEnabled = memoryWasEnabled
            appState.settings.memorySuggestions = previousSuggestions
            appState.settings.useEarlierChats = previousEarlierChats
            appState.engine.select(previousModel)
            if let previousConversation {
                UserDefaults.standard.set(previousConversation, forKey: "lastConversationId")
            }
        }

        var answers: [Message] { viewModel.messages.filter { $0.role == .assistant } }
    }

    // MARK: - A plain chat

    @Test func aModelAnswerIsSentWithTheBuildersPromptsAndKeepsItsDetails() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        await chat.send("What is the capital of France?")

        #expect(chat.viewModel.messages.count == 2)
        let answer = try #require(chat.answers.last)
        #expect(answer.content.contains("Simulator test mode"))
        // The echo quotes the question, not the note in front of it.
        #expect(answer.content.contains("You said: *What is the capital of France?*"))
        // The session's instructions are the builder's, for this tier.
        let instructions = try #require(chat.appState.engine.lastSessionInstructions)
        #expect(instructions.hasPrefix(AssistantPrompt.standard))
        #expect(!instructions.contains("aigoodbye.ai"))
        // What the model was sent: the short note, then the question.
        #expect(chat.appState.engine.lastSimulatorPrompt?.hasSuffix("What is the capital of France?") == true)
        #expect(chat.appState.engine.lastSimulatorPrompt?.hasPrefix("(Answer in English.)") == true)
        // Kept with the answer.
        #expect(answer.modelName == chat.model.name)
        #expect(answer.answeredBy == nil)
        #expect(answer.generationStats?.unit == .characters)
        #expect((answer.generationStats?.count ?? 0) > 100)
        #expect(!chat.viewModel.isGenerating && chat.viewModel.streamingText == nil)
    }

    @Test func regenerateKeepsTheOldAnswerAsAVariant() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        await chat.send("Tell me about Lindau")
        let first = try #require(chat.answers.last)
        let id = first.id
        #expect(first.variantCount == 1)

        chat.viewModel.regenerateLastResponse()
        // Regenerate runs in a task of its own.
        for _ in 0..<200 where first.variantCount < 2 || chat.viewModel.isGenerating {
            try await Task.sleep(for: .milliseconds(100))
        }
        // The same message, now with two versions, the new one shown.
        #expect(chat.answers.count == 1)
        #expect(chat.answers.last?.id == id)
        #expect(first.variantCount == 2)
        #expect(first.shownVariantIndex == 1)
        #expect(first.variants.allSatisfy { $0.modelName == chat.model.name })
        #expect(chat.viewModel.messages.count == 2)
        // And the earlier one can be shown again.
        #expect(chat.appState.conversationManager.selectVariant(0, of: first))
        #expect(first.shownVariantIndex == 0)
    }

    // MARK: - The app's own answers

    @Test func aSumIsAnsweredByTheAppAndSaysSo() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        await chat.send("What is 17 times 23?")
        let answer = try #require(chat.answers.last)
        #expect(answer.content.contains("391"))
        #expect(!answer.content.contains("Simulator test mode"))
        #expect(answer.answeredBy == AppAnswer.Kind.tool.rawValue)
        #expect(answer.modelName == nil)
        #expect(answer.sources.map(\.kind) == [.tool])
        #expect(answer.generationStats == nil)
    }

    @Test func rememberIsAnsweredByTheAppAndTheNextAnswerUsesTheFact() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        let fact = "my rowing boat is called Glasreiher"
        chat.willSave(fact)
        await chat.send("Remember that \(fact)")

        let saved = try #require(chat.answers.last)
        #expect(saved.answeredBy == AppAnswer.Kind.memory.rawValue)
        #expect(saved.content.contains(fact))
        // Said above the composer too (and to VoiceOver).
        #expect(chat.viewModel.memoryNotice == "Saved to memory: \(fact)")
        #expect(MemoryStore.shared.facts.contains { $0.text == fact && $0.source == .chat && $0.projectId == nil })
        // A command is acted on; it is not offered as a suggestion too.
        #expect(chat.viewModel.memorySuggestions.isEmpty)

        await chat.send("What is my rowing boat called?")
        let answer = try #require(chat.answers.last)
        #expect(answer.answeredBy == nil)
        // The session was started again with the fact in its instructions...
        #expect(chat.appState.engine.lastSessionInstructions?.contains("- " + fact) == true
            || chat.appState.engine.lastSimulatorPrompt?.contains(fact) == true)
        // ...and the answer says which memory it was given.
        #expect(ChatViewModel.memoriesUsed(by: answer).contains(fact))
        #expect(MemoryStore.shared.facts.first { $0.text == fact }?.lastUsedAt != nil)
        // An answer that has nothing to do with it names none.
        await chat.send("What is the boiling point of water?")
        #expect(!ChatViewModel.memoriesUsed(by: try #require(chat.answers.last)).contains(fact))
    }

    @Test func somethingWorthRememberingIsOfferedAndSavedOnlyWhenAccepted() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        let before = MemoryStore.shared.facts.count
        await chat.send("I live in Bregenzerwald-Unterdorf and I need a packing list for a hike.")
        let question = try #require(chat.viewModel.messages.first { $0.role == .user })
        let offers = chat.viewModel.memorySuggestions[question.id] ?? []
        // Offered, not saved.
        #expect(MemoryStore.shared.facts.count == before)
        guard let offer = offers.first else {
            Issue.record("Nothing was offered for a message that says where the user lives")
            return
        }
        #expect(offer.text.contains("Bregenzerwald-Unterdorf"))
        // "Not now" removes the offer and saves nothing.
        chat.viewModel.dismissSuggestion(offer, for: question.id)
        #expect(chat.viewModel.memorySuggestions[question.id] == nil)
        #expect(MemoryStore.shared.facts.count == before)

        // "Save" saves it.
        try chat.newChat()
        await chat.send("I live in Bregenzerwald-Unterdorf and I need a packing list for a hike.")
        let again = try #require(chat.viewModel.messages.first { $0.role == .user })
        let second = try #require(chat.viewModel.memorySuggestions[again.id]?.first)
        chat.willSave(second.text)
        chat.viewModel.acceptSuggestion(second, for: again.id)
        #expect(MemoryStore.shared.facts.contains { $0.text == second.text && $0.source == .suggested })
        #expect(chat.viewModel.memorySuggestions[again.id] == nil)
        #expect(chat.viewModel.memoryNotice?.contains(second.text) == true)

        // With the setting on "never", nothing is offered.
        chat.appState.settings.memorySuggestions = .never
        try chat.newChat()
        await chat.send("I work as a carpenter in Bregenzerwald-Oberdorf.")
        #expect(chat.viewModel.memorySuggestions.isEmpty)
    }

    // MARK: - A project's chat

    @Test func aProjectsInstructionsReachTheSessionAndEveryQuestion() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        let rule = "Antworte immer auf Deutsch und unterschreibe mit Mara."
        try chat.newChat(project: rule)
        await chat.send("What is a good way to learn to swim?")

        // In the system prompt, as a paragraph of its own.
        let instructions = try #require(chat.appState.engine.lastSessionInstructions)
        #expect(instructions.contains("\n\n" + rule))
        // In front of the question, and no "Answer in English." against it.
        let prompt = try #require(chat.appState.engine.lastSimulatorPrompt)
        #expect(prompt == "[Project instructions, follow them in this answer: \(rule)]\n\nWhat is a good way to learn to swim?")
        // Again on the second turn.
        await chat.send("And to ride a bike?")
        #expect(chat.appState.engine.lastSimulatorPrompt?.hasPrefix("[Project instructions, follow them in this answer: \(rule)]") == true)
        let answer = try #require(chat.answers.last)
        #expect(answer.sources.contains { $0.kind == .project && $0.title == "Test project Bregenz" })

        // "Remember" in a project's chat saves to the project.
        let fact = "the test client is called Mara Lindqvist"
        await chat.send("Remember that \(fact)")
        let folderId = try #require(chat.appState.currentConversation?.folderId)
        #expect(MemoryStore.shared.facts(inProject: folderId).map(\.text) == [fact])
        #expect(!MemoryStore.shared.facts(inProject: nil).contains { $0.text == fact })
        // A chat outside the project is told nothing of it.
        try chat.newChat()
        await chat.send("What is a good way to learn to swim?")
        #expect(chat.appState.engine.lastSessionInstructions?.contains(rule) == false)
        #expect(chat.appState.engine.lastSessionInstructions?.contains(fact) == false)
        #expect(chat.appState.engine.lastSimulatorPrompt?.hasPrefix("(Answer in English.)") == true)
    }

    // MARK: - Clearing

    @Test func clearChatForgetsItsSummaryAndItsOffers() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        await chat.send("Tell me about Lindau")
        let conversation = try #require(chat.appState.currentConversation)
        // A summary as a long chat would have one.
        let turns = ChatViewModel.turns(of: chat.viewModel.messages)
        _ = await ChatContextStore.shared.prepare(
            conversationId: conversation.id, turns: Array(repeating: turns, count: 8).flatMap { $0 }, windowTokens: 2048,
            language: .english, tier: .standard, persist: true
        ) { _ in "The user asked about Lindau." }
        chat.viewModel.clearConversation()
        for _ in 0..<100 where !chat.viewModel.messages.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(chat.viewModel.messages.isEmpty)
        #expect(ChatContextStore.shared.record(for: conversation.id) == nil)
        #expect(chat.viewModel.summaryMarkerMessageId == nil)
        #expect(chat.viewModel.memorySuggestions.isEmpty)
    }
}

#endif
