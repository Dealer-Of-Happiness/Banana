//
//  ProjectActions.swift
//  AIGoodbye
//
//  What the menu, the project's own screen and the chip in a chat all do
//  with a project and its chats, in one place so that they do it the same
//  way.
//

import SwiftUI

/// A project by id and name. Screens are handed this, not the `Folder`
/// model: the folder can be deleted while a sheet about it is up, and a
/// deleted SwiftData object must not be read.
struct ProjectRef: Identifiable, Equatable {
    let id: UUID
    var name: String

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    init(_ folder: Folder) {
        self.init(id: folder.id, name: folder.name)
    }
}

@MainActor
enum ProjectActions {

    /// A blank chat filed in the project: an untitled empty one already
    /// there if there is one (the launch sweep only tidies chats outside
    /// folders, so repeated taps must not stack up blank rows in here),
    /// otherwise a new one.
    static func blankChat(in folderId: UUID, manager: ConversationManager) -> Conversation {
        if let existing = manager.conversations.first(where: { $0.folderId == folderId && isBlank($0) }) {
            return existing
        }
        return manager.createConversation(folderId: folderId)
    }

    /// A chat nobody has named and nothing was said in: what New Chat
    /// makes, before the first message. The lists of chats leave it out
    /// ("New Chat / No messages" is not something to go back to); it is
    /// still the chat on screen, and New Chat reuses it. The stored count
    /// and preview are asked first, so a chat with messages is never
    /// loaded for the question.
    static func isBlank(_ conversation: Conversation) -> Bool {
        conversation.title == "New Chat"
            && conversation.messageCount == 0
            && conversation.lastPreview.isEmpty
            && conversation.messages.isEmpty
    }

    /// Make `chat` the one on screen and get the drawer out of the way.
    static func open(_ chat: Conversation, appState: AppState) {
        appState.currentConversation = chat
        appState.dismissSideMenuAfterSelection()
    }

    /// Detach the chat screen from a conversation BEFORE deleting it. The
    /// other order let the generation task's finalizer, or one more render
    /// of the message list, touch a model whose row was already gone: a
    /// SwiftData trap a second after the swipe.
    static func deleteChat(_ conversation: Conversation, appState: AppState) {
        Task { @MainActor in
            if appState.currentConversation?.id == conversation.id {
                await appState.chatViewModel.stopGenerationAndWait()
                appState.chatViewModel.loadConversation(nil)
                appState.currentConversation = nil
            }
            appState.conversationManager.deleteConversation(conversation)
        }
    }

    /// Delete a project: its instructions, notes and files always go with
    /// it (`ConversationManager.deleteFolder`); its chats go too, or move
    /// out of it.
    static func deleteProject(_ folderId: UUID, withChats: Bool, appState: AppState) {
        let manager = appState.conversationManager
        guard let folder = manager.folders.first(where: { $0.id == folderId }) else { return }
        if withChats {
            let doomed = manager.conversations.filter { $0.folderId == folderId }
            if doomed.contains(where: { $0.id == appState.currentConversation?.id }) {
                appState.chatViewModel.loadConversation(nil)
                appState.currentConversation = nil
            }
        }
        manager.deleteFolder(folder, deleteContents: withChats)
        // A chat that stays was told the project's instructions when its
        // session started. Its next message is built without them, the
        // system prompt's signature differs, and the chat starts a new
        // session by itself (`ChatViewModel.perform`).
    }
}
