//
//  ChatViewModel+Editing.swift
//  AIGoodbye
//
//  Edit and resend: one of the user's own messages goes back into the
//  composer, and sending it starts a new version of the chat from that
//  point. The earlier version, with every answer that followed it, is
//  kept as a branch (`ConversationManager.editAndBranch`) and the
//  "2 of 3" control under the message flips between them.
//

import SwiftUI
import Combine

/// Where a message stands among the versions written at its place in
/// the chat, for the "2 of 3" control.
nonisolated struct VersionPosition: Equatable {
    /// Zero-based.
    var index: Int
    var count: Int

    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index < count - 1 }
    /// "2 of 3", in the app's language.
    var label: String { L10n.text("\(index + 1) of \(count)") }
}

extension ChatViewModel {

    // MARK: - Editing

    /// The message being edited, while it is still in the chat.
    var editingMessage: Message? {
        guard let id = composer.editingMessageId else { return nil }
        return messages.first { $0.id == id }
    }

    /// Whether a message can be opened for editing: the user's own, typed
    /// or attached, and not while an answer is being written (its tail is
    /// about to change).
    func canEdit(_ message: Message) -> Bool {
        message.role == .user && !isGenerating
    }

    /// What the composer shows for a message: its words without the
    /// "[file name] " a document question is stored with.
    nonisolated static func editableText(of message: Message) -> String {
        MessageBubble.displayParts(of: message.content, isDocument: hasDocument(message)).text
    }

    nonisolated static func hasDocument(_ message: Message) -> Bool {
        message.attachmentType == .document || message.attachments.contains { $0.type == .document }
    }

    /// Opens one of the user's messages in the composer.
    func beginEditing(_ message: Message) {
        guard canEdit(message) else { return }
        if composer.editingMessageId == nil { composer.draftBeforeEditing = inputText }
        composer.editingMessageId = message.id
        inputText = Self.editableText(of: message)
        errorBanner = nil
        Self.announce(L10n.text("Editing your message"))
    }

    /// Leaves the edit without sending: the composer gets back what it
    /// held before.
    func cancelEditing() {
        guard composer.editingMessageId != nil else { return }
        composer.editingMessageId = nil
        inputText = composer.draftBeforeEditing
        composer.draftBeforeEditing = ""
    }

    /// The stored text of an edited message: a document question keeps
    /// the "[file name] " prefix its bubble and the exports read.
    nonisolated static func editedContent(original: String, isDocument: Bool, newText: String) -> String {
        guard let name = MessageBubble.displayParts(of: original, isDocument: isDocument).documentName else {
            return newText
        }
        return "[\(name)] \(newText)"
    }

    /// Sends the edit: the original and everything after it become a
    /// branch, the chat continues from the new message, and the model
    /// answers it.
    func sendEditedMessage() async {
        guard !isGenerating, let appState, let original = editingMessage,
              let index = messages.firstIndex(where: { $0.id == original.id }),
              let conversation = original.conversation else {
            cancelEditing()
            return
        }
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // Nothing changed: nothing to branch. Regenerate asks again.
        guard text != Self.editableText(of: original) else {
            cancelEditing()
            return
        }

        // Everything needed from the original is read now: after the
        // branch is made its row is deleted and must not be read again.
        let isDocument = Self.hasDocument(original)
        let newContent = Self.editedContent(original: original.content, isDocument: isDocument, newText: text)
        // A document question keeps its words apart from the stored
        // "[file] question" form, for the model.
        let hiddenContext = original.hiddenContext != nil ? text : nil
        let attachments = original.attachments
        let oldTitleSource = ConversationManager.titleSource(for: original.content)
        let removedIds = Set(messages[index...].map(\.id))

        guard let edited = appState.conversationManager.editAndBranch(
            original, newContent: newContent, hiddenContext: hiddenContext
        ) else {
            errorBanner = ErrorBanner(
                message: L10n.text("The edit couldn't be saved. Your message is unchanged."), canRetry: false)
            return
        }
        messages = Array(messages[..<index]) + [edited]
        for id in removedIds { memorySuggestions[id] = nil }

        // A chat still named after its first message follows the edit.
        if index == 0, conversation.title == Conversation.title(from: oldTitleSource) {
            conversation.updateTitle(from: ConversationManager.titleSource(for: newContent))
            appState.conversationManager.updateConversation(conversation)
        }

        composer.editingMessageId = nil
        inputText = composer.draftBeforeEditing
        composer.draftBeforeEditing = ""
        historyDidChange()
        offerMemory(from: text, for: edited, in: conversation)

        var request = PendingRequest(
            prompt: edited.modelFacingContent,
            displayMessage: edited.content,
            hiddenContext: edited.hiddenContext,
            image: attachments.first(where: { $0.type == .image })?.fileId.flatMap { getImage(for: $0) },
            imageId: nil,
            attachmentType: nil,
            persistUserMessage: false
        )
        request.documentId = attachments.first(where: { $0.type == .document })?.fileId
        await perform(request)
    }

    /// The chat's messages changed underneath the model's session and
    /// whatever referred to the old ones: both start over.
    func historyDidChange() {
        errorBanner = nil
        lastRequest = nil
        appState?.engine.resetSessions()
        sessionKey = nil
        restoreSummaryMarker()
    }

    // MARK: - Versions of an edited message

    /// The messages that have other versions, for the transcript: asked
    /// once per redraw, not once per row.
    func versionPositions() -> [UUID: VersionPosition] {
        guard let appState, let conversation = appState.currentConversation,
              conversation.id == currentConversationId, !conversation.branches.isEmpty else { return [:] }
        let points = appState.conversationManager.branchPoints(in: conversation)
        var positions: [UUID: VersionPosition] = [:]
        for message in messages {
            guard let archived = points[message.id] else { continue }
            positions[message.id] = Self.position(
                of: message.timestamp, among: archived.map(\.headTimestamp))
        }
        return positions
    }

    /// Versions are counted in the order they were first written: the
    /// one on screen stands after every archived one that began earlier.
    nonisolated static func position(of shown: Date, among archived: [Date]) -> VersionPosition {
        VersionPosition(index: archived.filter { $0 < shown }.count, count: archived.count + 1)
    }

    /// Which archived branch is the version `target` (zero-based among
    /// all versions) when the one on screen stands at `shownIndex`: the
    /// archived list simply lacks the shown one.
    nonisolated static func archivedIndex(forVersion target: Int, shownIndex: Int) -> Int? {
        guard target != shownIndex, target >= 0 else { return nil }
        return target < shownIndex ? target : target - 1
    }

    /// Flips to the version before (-1) or after (+1) the one on screen.
    @discardableResult
    func showVersion(offset: Int, at message: Message) -> Bool {
        guard !isGenerating, let appState else { return false }
        let manager = appState.conversationManager
        let archived = manager.branches(at: message)
        let position = Self.position(of: message.timestamp, among: archived.map(\.headTimestamp))
        guard let index = Self.archivedIndex(forVersion: position.index + offset, shownIndex: position.index),
              archived.indices.contains(index) else { return false }
        guard switchTail(to: archived[index]) else { return false }
        let now = VersionPosition(index: position.index + offset, count: position.count)
        Self.announce(L10n.text("Version \(now.index + 1) of \(now.count)"))
        return true
    }

    /// Swaps a branch in and shows the chat as it now is.
    private func switchTail(to branch: ConversationBranch) -> Bool {
        guard let appState, let conversation = branch.conversation else { return false }
        cancelEditing()
        let restored = appState.conversationManager.switchBranch(to: branch)
        guard !restored.isEmpty else {
            errorBanner = ErrorBanner(
                message: L10n.text("That version couldn't be opened. Nothing was changed."), canRetry: false)
            return false
        }
        let live = Set(conversation.messages.map(\.id))
        messages = conversation.orderedMessages
        for id in memorySuggestions.keys where !live.contains(id) { memorySuggestions[id] = nil }
        historyDidChange()
        return true
    }

    /// "Delete this version": the version on screen, with the answers
    /// after it, goes for good and its neighbour is shown. The last
    /// version cannot be deleted this way.
    @discardableResult
    func deleteShownVersion(at message: Message) -> Bool {
        guard !isGenerating, let appState else { return false }
        let manager = appState.conversationManager
        let archived = manager.branches(at: message)
        guard !archived.isEmpty else { return false }
        let position = Self.position(of: message.timestamp, among: archived.map(\.headTimestamp))
        // The one before it, or for the first version the one after.
        let neighbour = position.hasPrevious ? position.index - 1 : position.index + 1
        guard let index = Self.archivedIndex(forVersion: neighbour, shownIndex: position.index),
              archived.indices.contains(index) else { return false }
        let doomedHead = message.id
        guard let place = messages.firstIndex(where: { $0.id == doomedHead }),
              switchTail(to: archived[index]) else { return false }
        // Switching put the version that was on screen aside as a branch
        // of its own, at the same place: that branch is the one to delete.
        guard messages.indices.contains(place),
              let doomed = manager.branches(at: messages[place]).first(where: { $0.messages.first?.id == doomedHead })
        else { return false }
        manager.deleteBranch(doomed)
        objectWillChange.send()
        Self.announce(L10n.text("Version deleted"))
        return true
    }
}
