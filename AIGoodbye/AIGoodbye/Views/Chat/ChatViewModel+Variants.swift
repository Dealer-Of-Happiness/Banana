//
//  ChatViewModel+Variants.swift
//  AIGoodbye
//
//  The versions of an answer. Regenerating keeps the earlier answer
//  (`ConversationManager.addVariant`, called by the send path); here is
//  what the chat does with them: flip between versions, delete one, and
//  ask again with another model.
//

import SwiftUI
import Combine

extension ChatViewModel {

    /// Where the answer on screen stands among its versions; nil for an
    /// answer that has only ever had one.
    nonisolated static func variantPosition(of message: Message) -> VersionPosition? {
        guard message.role == .assistant, message.variantCount > 1 else { return nil }
        return VersionPosition(index: message.shownVariantIndex, count: message.variantCount)
    }

    /// Flips to the version before (-1) or after (+1) the one on screen.
    /// The model's session is rebuilt on the next message: it had read
    /// the version that was showing.
    @discardableResult
    func showVariant(offset: Int, of message: Message) -> Bool {
        guard !isGenerating, let appState, message.variantCount > 1 else { return false }
        let target = message.shownVariantIndex + offset
        guard target >= 0, target < message.variantCount,
              appState.conversationManager.selectVariant(target, of: message) else { return false }
        variantsDidChange()
        Self.announce(L10n.text("Version \(target + 1) of \(message.variantCount)"))
        return true
    }

    /// Deletes the version on screen and shows its neighbour. The only
    /// version of an answer is not deleted this way.
    @discardableResult
    func deleteShownVariant(of message: Message) -> Bool {
        guard !isGenerating, let appState, message.variantCount > 1,
              appState.conversationManager.deleteVariant(at: message.shownVariantIndex, of: message)
        else { return false }
        variantsDidChange()
        Self.announce(L10n.text("Version deleted"))
        return true
    }

    private func variantsDidChange() {
        appState?.engine.resetSessions()
        sessionKey = nil
        // The bubble reads the message itself; the control under it is
        // drawn from this view model.
        objectWillChange.send()
    }

    /// The models "Try again with another model" offers: every model the
    /// picker would, except the one that is selected now.
    var otherModels: [AIModel] {
        guard let engine = appState?.engine else { return [] }
        return engine.availableChoices.filter { $0.id != engine.selectedModel.id }
    }

    /// Asks the question again, once, with `model`. The earlier answer
    /// stays as a version, with the name of the model that wrote it. A
    /// model not yet on the device asks for its download the way the
    /// first message to it would.
    ///
    /// The chat's own model stays selected: this is a second opinion,
    /// and it used to switch the whole chat (and every other chat, the
    /// selection being the app's) to the model that was only being tried.
    func regenerate(_ message: Message, with model: AIModel) {
        guard !isGenerating, message.role == .assistant, appState != nil else { return }
        regenerateResponse(for: message, answeredBy: model)
    }
}
