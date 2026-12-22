//
//  PrivateChatProbe.swift
//  AIGoodbye
//
//  For the check that a private chat leaves no bytes, run against the
//  real app process (`ci_scripts/private-chat-bytes.sh`): launched with
//  AIG_TEST_PRIVATE_MARKER=<marker>, the app opens a private chat and puts
//  the marker everywhere a private chat holds text (a message, a hidden
//  prompt, an answer and its sources, the title, the names and the text
//  of two documents, a picture, a draft in the composer), and leaves the
//  chat open. The script then kills the process, reads every file of the
//  app's container for the marker, starts the app again and reads once
//  more. AIG_TEST_PRIVATE_CONTROL=<marker> goes into an ordinary chat,
//  which the script must find: a search that finds nothing proves nothing
//  unless it can find something.
//
//  Debug builds only. Nothing of this exists in the app people install.
//

#if DEBUG

import Foundation
import UIKit

enum PrivateChatProbe {

    /// The file that says the private chat is written: in the app's
    /// temporary folder, with nothing of the marker in it.
    static var readyFlag: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("private-chat-probe-ready")
    }

    @MainActor
    static func runIfAsked(appState: AppState) async {
        let environment = ProcessInfo.processInfo.environment
        // Harmless `try?`: a flag left by an earlier run that cannot be
        // removed makes the script start too early, and its first read
        // then fails loudly.
        try? FileManager.default.removeItem(at: readyFlag)
        guard let marker = environment["AIG_TEST_PRIVATE_MARKER"], !marker.isEmpty else { return }
        let manager = appState.conversationManager
        let viewModel = appState.chatViewModel
        viewModel.appState = appState

        if let control = environment["AIG_TEST_PRIVATE_CONTROL"], !control.isEmpty {
            let ordinary = manager.createConversation()
            _ = manager.addMessage(to: ordinary, role: .user, content: "An ordinary question about \(control).")
            _ = manager.addMessage(to: ordinary, role: .assistant, content: "An ordinary answer.")
        }

        appState.startPrivateChat()
        guard let chat = appState.currentConversation, chat.isIncognito else { return }
        viewModel.loadConversation(chat)

        // A document sent with the first message and a picture.
        var attachments: [MessageAttachment] = []
        if let sent = try? await DocumentIndex.shared.store(
            name: "\(marker)-sent.txt", fullText: "The text of a document sent in a private chat: \(marker)-document.") {
            attachments.append(MessageAttachment(id: sent, type: .document, name: "\(marker)-sent.txt"))
        }
        let pictureId = UUID()
        if manager.writeImageData(Data([0xFF, 0xD8, 0xFF, 0xD9]), for: pictureId) {
            attachments.append(MessageAttachment(id: pictureId, type: .image))
        }
        let question = manager.addMessage(
            to: chat, role: .user, content: "My secret word is \(marker)-text. Please repeat it once.",
            hiddenContext: "hidden \(marker)-hidden", attachments: attachments)
        _ = manager.addMessage(
            to: chat, role: .assistant, content: "\(marker)-answer", modelName: "Probe",
            sources: [SourceReference(kind: .document, title: "\(marker)-source.txt", quote: "\(marker)-quote")])
        manager.renameConversation(chat, to: "\(marker)-title")
        // An edit, which puts the first version aside in a branch.
        _ = manager.editAndBranch(question, newContent: "Edited: \(marker)-edit")
        viewModel.messages = chat.orderedMessages

        // Picked and not sent, and a half-written message when the app
        // goes to the background.
        if let pending = try? await DocumentIndex.shared.store(
            name: "\(marker)-pending.txt", fullText: "A document picked and not sent: \(marker)-pending.") {
            viewModel.pendingDocumentName = "\(marker)-pending.txt"
            viewModel.pendingDocumentContent = "A document picked and not sent: \(marker)-pending."
            viewModel.pendingDocumentId = pending
        }
        viewModel.inputText = "A half-written \(marker)-draft"
        viewModel.saveDraft()
        UserDefaults.standard.synchronize()

        // Harmless `try?`: without the flag the script times out and
        // says so.
        try? Data("ready".utf8).write(to: readyFlag)
    }
}

#endif
