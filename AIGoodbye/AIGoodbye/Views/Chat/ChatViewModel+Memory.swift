//
//  ChatViewModel+Memory.swift
//  AIGoodbye
//
//  What a chat knows beyond its own messages: the project it belongs to,
//  the app's memory (commands, suggestions, what an answer used), the
//  summary of its older turns, and exchanges from earlier chats.
//

import SwiftUI

extension ChatViewModel {

    // MARK: - The chat's project and window

    /// The folder (project) a conversation is in, if any.
    func folder(of conversation: Conversation?) -> (id: UUID, name: String)? {
        guard let appState, let id = conversation?.folderId,
              let folder = appState.conversationManager.folders.first(where: { $0.id == id }) else { return nil }
        return (id, folder.name)
    }

    /// The window the model really gets. Apple Intelligence works in
    /// 4,096 tokens for instructions, transcript and answer together; a
    /// downloaded model in the Settings value, capped by what its cache
    /// may cost on this device.
    func windowTokens(for model: AIModel) -> Int {
        model.backend == .appleIntelligence
            ? AppleIntelligenceService.contextWindowTokens
            : MLXService.effectiveContextWindow(for: model, requested: appState?.settings.contextWindow ?? 8192)
    }

    // MARK: - Memory commands

    /// The app's memory for a memory command in this chat (see
    /// `AnswerPipeline.memory`). In a project's chat, facts are saved to
    /// the project and looked for in it as well.
    func memoryActions(folder: (id: UUID, name: String)?) -> AnswerContext.Memory {
        Self.memoryActions(folder: folder, memory: .shared)
    }

    /// The same on a given store (tests pass their own).
    static func memoryActions(folder: (id: UUID, name: String)?, memory: MemoryStore) -> AnswerContext.Memory {
        let projectId = folder?.id
        return AnswerContext.Memory(
            isEnabled: memory.isEnabled,
            projectName: folder?.name,
            save: { text, toProject in
                await MainActor.run {
                    // A project's fact is a fact with the project's id
                    // (`ProjectStore.remember` saves it the same way).
                    memory.remember(text, source: .chat, projectId: toProject ? projectId : nil)
                }
            },
            matches: { query in
                await MainActor.run { memory.matches(for: query, inProject: projectId) }
            },
            forget: { query in
                await MainActor.run { memory.forget(matching: query, inProject: projectId) }
            },
            facts: {
                await MainActor.run {
                    (memory.facts(inProject: nil), projectId.map { memory.facts(inProject: $0) } ?? [])
                }
            },
            forgetAll: {
                await MainActor.run { memory.deleteAll(inProject: nil).count }
            }
        )
    }

    // MARK: - Suggestions

    /// Something in an ordinary message that is worth remembering ("Ich
    /// wohne in Lindau"): offered under the message, saved at once, or
    /// left alone, as the user chose in Settings. Never for an incognito
    /// chat, and never with memory switched off.
    func offerMemory(from text: String, for message: Message, in conversation: Conversation) {
        guard let appState, MemoryStore.shared.isEnabled, !conversation.isIncognito else { return }
        let mode = appState.settings.memorySuggestions
        // A command ("Remember that ...") is acted on by the app itself.
        guard mode != .never, MemoryExtractor.command(in: text) == nil else { return }
        let found = MemoryExtractor.suggestions(in: text, known: MemoryStore.shared.facts.map(\.text))
        guard !found.isEmpty else { return }
        switch mode {
        case .ask:
            memorySuggestions[message.id] = found
        case .automatic:
            let saved = found.filter { save($0) }.map(\.text)
            // Never store something about the user silently: say what was
            // saved; the Memory screen is where to remove it.
            if !saved.isEmpty {
                memoryNotice = L10n.text("Saved to memory: \(saved.joined(separator: "; "))")
            }
        case .never:
            break
        }
    }

    /// "Save" on a suggestion.
    func acceptSuggestion(_ suggestion: MemoryExtractor.Suggestion, for messageId: UUID) {
        if save(suggestion) {
            memoryNotice = L10n.text("Saved to memory: \(suggestion.text)")
        }
        dismissSuggestion(suggestion, for: messageId)
    }

    /// "Not now" on a suggestion: it goes, and is not offered again for
    /// this message.
    func dismissSuggestion(_ suggestion: MemoryExtractor.Suggestion, for messageId: UUID) {
        guard var remaining = memorySuggestions[messageId] else { return }
        remaining.removeAll { $0.id == suggestion.id }
        memorySuggestions[messageId] = remaining.isEmpty ? nil : remaining
    }

    /// True when the fact is in memory afterwards as something new.
    private func save(_ suggestion: MemoryExtractor.Suggestion) -> Bool {
        switch MemoryStore.shared.remember(suggestion.text, category: suggestion.category, source: .suggested) {
        case .added, .replaced: return true
        case .alreadyKnown, .rejected: return false
        }
    }

    // MARK: - What an answer used

    /// The remembered facts an answer was given, for the "used N
    /// memories" line under it. Read from the answer's sources, so it is
    /// still there after a relaunch.
    static func memoriesUsed(by message: Message) -> [String] {
        guard message.role == .assistant, message.sourcesData != nil else { return [] }
        return message.sources.filter { $0.kind == .memory }.map(\.title)
    }

    // MARK: - Long chats

    /// The chat's user and assistant messages before the question being
    /// asked: trailing user messages are pending questions (the one asked
    /// now, or one that got no answer) and go to the model as the prompt.
    func spokenBeforeQuestion() -> [Message] {
        var spoken = messages.filter { $0.role == .user || $0.role == .assistant }
        while spoken.last?.role == .user { spoken.removeLast() }
        return spoken
    }

    static func turns(of messages: [Message]) -> [PromptBuilder.Turn] {
        messages.map { PromptBuilder.Turn(id: $0.id, role: $0.role, text: $0.modelFacingContent) }
    }

    /// Puts the "earlier messages summarized" marker in front of the
    /// first message the model still reads word for word.
    ///
    /// - Parameter covered: how many of the chat's user and assistant
    ///   messages the summary stands for (`ChatContextStore.State`).
    func showSummaryMarker(covered: Int) {
        let spoken = messages.filter { $0.role == .user || $0.role == .assistant }
        summaryMarkerMessageId = covered > 0 && covered < spoken.count ? spoken[covered].id : nil
    }

    /// The marker for a chat as it is opened, from the summary stored for
    /// it. Nothing is summarised here: the model may not even be loaded.
    func restoreSummaryMarker() {
        guard let appState, let id = currentConversationId, !messages.isEmpty else {
            summaryMarkerMessageId = nil
            return
        }
        let state = ChatContextStore.shared.state(
            for: id, turns: Self.turns(of: spokenBeforeQuestion()),
            windowTokens: windowTokens(for: appState.engine.selectedModel))
        showSummaryMarker(covered: state.coveredCount)
    }

    /// How full the model's window is with this chat: the system prompt,
    /// the summary, the messages still read word for word and what is
    /// being typed.
    func contextMeter() -> ContextMeter {
        guard let appState else { return ContextMeter(used: 0, available: 0) }
        let model = appState.engine.selectedModel
        let window = windowTokens(for: model)
        let turns = Self.turns(of: messages.filter { $0.role == .user || $0.role == .assistant })
        var summary: String?
        var verbatimFrom = 0
        if let id = currentConversationId {
            let state = ChatContextStore.shared.state(for: id, turns: turns, windowTokens: window)
            summary = state.summary
            verbatimFrom = state.verbatimFrom
        }
        let built = PromptBuilder.build(PromptBuilder.liveInput(
            question: inputText, appLanguage: appState.settings.appLanguage, model: model, windowTokens: window,
            folder: folder(of: appState.currentConversation), summary: summary))
        // The summary is part of the system prompt here, so it is not
        // counted a second time.
        return ChatContextStore.meter(
            systemTokens: built.systemTokens + built.turnNoteTokens, summary: nil,
            turns: Array(turns.dropFirst(verbatimFrom)), draft: inputText, windowTokens: window)
    }

    // MARK: - Earlier chats

    /// Exchanges from earlier chats that have to do with `question` (see
    /// `ChatRecall`), when the user lets the app use them. Never from an
    /// incognito chat and never from the chat being answered.
    ///
    /// The index over the stored chats is built once and kept until a
    /// chat other than the open one changes; building it reads every
    /// message of the newest chats, off the main actor.
    func recalledExchanges(
        for question: String,
        excluding conversationId: UUID?,
        folderId: UUID?,
        tier: PromptBuilder.Tier
    ) async -> [ChatRecall.Exchange] {
        guard let appState, appState.settings.usesEarlierChats(with: tier) else { return [] }
        let candidates = appState.conversationManager.conversations
            .filter { !$0.isIncognito && $0.id != conversationId && $0.messageCount > 0 }
            .prefix(Self.recalledChatLimit)
        var hasher = Hasher()
        for conversation in candidates {
            hasher.combine(conversation.id)
            hasher.combine(conversation.updatedAt)
            hasher.combine(conversation.messageCount)
        }
        let fingerprint = hasher.finalize()
        if recallIndex == nil || recallFingerprint != fingerprint {
            let past: [ChatRecall.PastMessage] = candidates.flatMap { conversation in
                conversation.messages
                    .filter { $0.role == .user || $0.role == .assistant }
                    .map {
                        ChatRecall.PastMessage(
                            conversationId: conversation.id, title: conversation.displayTitle, date: $0.timestamp,
                            role: $0.role, text: $0.content, isIncognito: false, folderId: conversation.folderId)
                    }
            }
            recallIndex = await Task.detached(priority: .userInitiated) { ChatRecall.Index(messages: past) }.value
            recallFingerprint = fingerprint
        }
        return recallIndex?.search(question, excluding: conversationId, inFolder: folderId, limit: 3) ?? []
    }

    /// How many of the newest chats are searched.
    static let recalledChatLimit = 300
}
