//
//  ChatViewModel+Incognito.swift
//  AIGoodbye
//
//  Private chats. A private chat is an ordinary stored conversation with
//  `isIncognito` set, so that an answer in flight, a document or a picture
//  works in it exactly as anywhere else. What makes it private:
//
//    - nothing in it is offered to memory, recalled in another chat,
//      found by search or listed among the chats (the places that do
//      those things ask `isIncognito`);
//    - it is deleted, with its files, the moment the user leaves it, and
//      at the next launch if the app was closed on it;
//    - unless the user taps "Keep this chat", which makes it an ordinary
//      chat from then on.
//

import SwiftUI
import Combine

extension AppState {

    /// Opens a new private chat. An untouched one already on screen is
    /// kept: tapping twice must not stack up empty chats.
    func startPrivateChat() {
        if let current = currentConversation, current.isIncognito, current.messages.isEmpty { return }
        currentConversation = conversationManager.createConversation(isIncognito: true)
    }

    /// Whether the chat on screen is a private one.
    var isInPrivateChat: Bool { currentConversation?.isIncognito ?? false }
}

extension ChatViewModel {

    /// Deletes every private chat still stored. Called at launch, before a
    /// chat is restored: a private chat the app was closed on (or killed
    /// in) was never left, so it is still there, and "deleted when
    /// closed" has to hold for that case too.
    ///
    /// Since private chats are kept in memory only
    /// (ConversationManager+Private.swift) there is no such chat in the
    /// store after a launch; what is left of one are the files that were
    /// attached to it, and those go here.
    @discardableResult
    static func discardPrivateChats(in manager: ConversationManager) -> Task<Void, Never>? {
        manager.removePrivateLeftovers()
    }

    /// The chat with this id is being left for another one. A private
    /// chat is deleted now, with its pictures, documents, draft and
    /// summary (`ConversationManager.deleteConversation`); the answer
    /// that may still be in flight finds its chat gone and saves nothing.
    func discardPrivateChatIfLeaving(_ conversationId: UUID?) {
        guard let conversationId, let manager = appState?.conversationManager,
              let conversation = manager.conversations.first(where: { $0.id == conversationId }),
              conversation.isIncognito else { return }
        manager.deleteConversation(conversation)
    }

    /// "Keep this chat": from now on an ordinary chat, listed, searchable
    /// and kept. What was said before stays out of memory; nothing is
    /// offered after the fact.
    func keepPrivateChat() {
        guard let appState, let conversation = appState.currentConversation, conversation.isIncognito else { return }
        // Written to the store on disk now, for the first time, as new
        // objects (`ConversationManager.keepPrivateConversation`): the
        // chat on screen and its messages are those from here on. An
        // answer in flight finds its chat by id when it is done.
        let kept = appState.conversationManager.setIncognito(false, for: conversation)
        guard !kept.isIncognito else { return }
        if kept !== conversation {
            appState.currentConversation = kept
            if currentConversationId == kept.id {
                let shown = Set(messages.map(\.id))
                messages = kept.orderedMessages.filter { shown.contains($0.id) }
            }
        }
        // The summary of its older turns was held in memory only
        // (`ChatContextStore.prepare(persist:)`); the next long turn
        // writes it like any other chat's.
        objectWillChange.send()
        let message = L10n.text("This chat is now kept like any other.")
        composer.notice = message
        Self.announce(message)
    }

    /// Everything of the chat being left that this file and its
    /// neighbours own: an edit in progress, extra attachments, notices,
    /// and the private chat itself. Called by `loadConversation` before
    /// it loads the next chat.
    func leaveConversation(_ conversationId: UUID?) {
        // The composer gets back what it held before the edit, which is
        // this chat's draft.
        cancelEditing()
        composer.documentWarning = nil
        composer.attachmentFailure = nil
        discardExtraAttachments()
        discardPrivateChatIfLeaving(conversationId)
    }

    /// The chat on screen was cleared: the message being edited is gone,
    /// and so is what was attached for the next one.
    func chatWasCleared() {
        cancelEditing()
        composer.documentWarning = nil
        composer.attachmentFailure = nil
        discardExtraAttachments()
    }
}
