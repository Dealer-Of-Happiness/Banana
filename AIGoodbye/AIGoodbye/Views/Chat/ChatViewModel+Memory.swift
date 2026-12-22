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
    /// may cost on this device. A model on another of the user's devices
    /// works in the window that device said it gives it: this device's
    /// Settings value and memory say nothing about a Mac's.
    func windowTokens(for model: AIModel) -> Int {
        if model.backend == .deviceLink {
            return appState?.engine.link.client.contextWindow(for: model) ?? 8192
        }
        return LiveTurn.windowTokens(for: model, requested: appState?.settings.contextWindow ?? 8192)
    }

    /// The history the model's session really holds word for word, when
    /// it is less than half the window: Apple Intelligence's, whose
    /// session is seeded with what its instructions leave of 2,000
    /// tokens. Nil for a downloaded model (`ChatContextStore.historyTokens`).
    func historyTokens(for model: AIModel) -> Int? {
        guard model.backend == .appleIntelligence else { return nil }
        let window = windowTokens(for: model)
        // The longest the system prompt gets: the opening and everything
        // the builder may add to it in this window.
        let ceiling = MemoryText.tokenCost(AssistantPrompt.standard) + 40
            + PromptBuilder.budget(for: PromptBuilder.Tier.tier(for: model), windowTokens: window).systemTotal
        return AppleIntelligenceService.seededHistoryTokens(instructionCeiling: ceiling)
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
        // Offered before the chat was made incognito: no longer to be
        // saved, whatever is tapped.
        if appState?.currentConversation?.isIncognito == true {
            memorySuggestions.removeAll()
            return
        }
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

    /// The source for an exchange from an earlier chat that was in the
    /// answer's prompt: the chat by its name and id, and what was asked
    /// there. Kept with the answer, so that its chip says where a fact
    /// came from that is in no document and no memory, and opens the
    /// chat.
    static func recallSources(for used: [UUID], among recalled: [ChatRecall.Exchange]) -> [SourceReference] {
        var seen = Set<UUID>()
        return used.compactMap { id -> SourceReference? in
            guard seen.insert(id).inserted, let exchange = recalled.first(where: { $0.conversationId == id }) else { return nil }
            return SourceReference(
                kind: .chat, title: exchange.title,
                quote: MemoryText.clip(ChatRecall.plain(exchange.question), toTokens: 48).text,
                conversationId: id)
        }
    }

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
        let model = appState.engine.selectedModel
        let state = ChatContextStore.shared.state(
            for: id, turns: Self.turns(of: spokenBeforeQuestion()),
            windowTokens: windowTokens(for: model), historyTokens: historyTokens(for: model))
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
        var said: [String] = []
        var verbatimFrom = 0
        if let id = currentConversationId {
            let state = ChatContextStore.shared.state(
                for: id, turns: turns, windowTokens: window, historyTokens: historyTokens(for: model))
            summary = state.summary
            said = state.said
            verbatimFrom = state.verbatimFrom
        }
        var input = PromptBuilder.liveInput(
            question: inputText, appLanguage: appState.settings.appLanguage, model: model, windowTokens: window,
            folder: folder(of: appState.currentConversation), summary: summary)
        input.said = said
        let built = PromptBuilder.build(input)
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
        // What the index was built from. A chat deleted, cleared, moved to
        // another project or made incognito changes it, and the index is
        // built again before this question is answered: nothing of a
        // deleted chat is recalled once it is gone.
        var hasher = Hasher()
        for conversation in candidates {
            hasher.combine(conversation.id)
            hasher.combine(conversation.updatedAt)
            hasher.combine(conversation.messageCount)
            hasher.combine(conversation.folderId)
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
        // A chat in a project recalls from that project's chats, a chat
        // outside any project from the chats outside any project, and
        // either from another project's only when the question names it.
        let folders = appState.conversationManager.folders.map { (id: $0.id, name: $0.name) }
        let scope = ChatRecall.scope(for: question, inFolder: folderId, folders: folders)
        // A project's name says where to look, not what for.
        let query = ChatRecall.query(for: question, folders: folders)
        return recallIndex?.search(query, excluding: conversationId, inFolder: folderId, scope: scope, limit: 3) ?? []
    }

    /// How many of the newest chats are searched.
    static let recalledChatLimit = 300
}
