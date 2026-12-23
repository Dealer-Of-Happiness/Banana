//
//  QualityPrivacyWiringTests.swift
//  AIGoodbyeTests
//
//  Three small things around a chat, each found with the real Mac build:
//
//  - a file that could not be attached is said above the composer, not in
//    an alert (the alert stayed up, and New Chat from the menu did nothing
//    while it did);
//  - a lookup made from a private chat is listed in the network log
//    without what was looked up (the log is a file, and a private chat
//    leaves nothing in a file);
//  - a passage found in a project's file does not outrank the project's
//    notes (the line under it, `TurnPrompt.fileLead`).
//
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct QualityPrivacyWiringTests {

    // MARK: - The network log and a private chat

    @Test func aLookupFromAPrivateChatIsListedWithoutWhatWasLookedUp() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("aig-audit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("network.json")
        let defaults = UserDefaults(suiteName: "aig-audit-\(UUID().uuidString)")!
        let audit = NetworkAudit(file: file, defaults: defaults)
        let marker = ByteScan.marker("LOOKUP")
        let url = try #require(URL(string: "https://en.wikipedia.org/wiki/\(marker)?search=\(marker)"))

        // From an ordinary chat: the address and the words, as before.
        var ordinary = URLRequest(url: url)
        NetworkAudit.describe(&ordinary, as: "Wikipedia search: \(marker)")
        audit.record(ordinary)
        #expect(audit.events.first?.path == "/wiki/\(marker)")
        #expect(audit.events.first?.purpose.contains(marker) == true)
        audit.clearLog()

        // From a private chat: the host, the moment, and that it was a
        // lookup from a private chat.
        var secret = URLRequest(url: url)
        NetworkAudit.describe(&secret, as: NetworkAudit.privateLookupPurpose, withholdingPath: true)
        audit.record(secret)
        let event = try #require(audit.events.first)
        #expect(event.host == "en.wikipedia.org")
        #expect(event.path == "/")
        #expect(event.purpose == NetworkAudit.privateLookupPurpose)
        #expect(event.kind == .onlineLookup)
        // How much came back is still counted, by the host alone.
        audit.setReceived(1234, for: try #require(URL(string: "https://en.wikipedia.org")))
        #expect(audit.events.first?.bytesReceived == 1234)
        // And nothing of it is in the file.
        audit.saveNow()
        #expect(ByteScan.files(under: directory, containing: marker) == [])
        #expect(!ByteScan.files(under: directory, containing: "en.wikipedia.org").isEmpty)
    }

    // MARK: - Passages from a project's files

    @Test func aPassageFromAProjectsFileLeavesRoomForTheProjectsNotes() {
        let passages = "Excerpts from the user's document \"Bike tour.txt\":\n\nStart: Saturday at 8:15."
        let fromFile = TurnPrompt.body(question: "When is dinner on Saturday?", passages: passages, fromFilesOnly: true)
        #expect(fromFile == passages + "\n\n" + TurnPrompt.fileLead + "\nWhen is dinner on Saturday?")
        #expect(TurnPrompt.fileLead.contains("notes and facts"))
        // A document of the chat's own keeps the line it was measured with.
        let own = TurnPrompt.body(question: "When does the tour start?", passages: passages)
        #expect(own == passages + "\n\n" + TurnPrompt.documentLead + "\nWhen does the tour start?")
        // And a document that lists schooling keeps its own, wherever it is from.
        let sections = TurnPrompt.body(question: "Where did I work?", passages: passages, keepsSections: true, fromFilesOnly: true)
        #expect(sections.contains(TurnPrompt.documentLeadKeepingSections))
        // No passages, no line.
        #expect(TurnPrompt.body(question: "Hello", passages: nil, fromFilesOnly: true) == "Hello")
    }
}

#if targetEnvironment(simulator)

@MainActor
@Suite(.serialized)
struct ComposerAttachmentFailureTests {
    typealias Chat = ChatSendPathTests.Chat

    @Test func aFileThatCouldNotBeAttachedIsSaidAboveTheComposerAndBlocksNothing() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        let first = try #require(chat.appState.currentConversation)
        let viewModel = chat.viewModel
        #expect(!viewModel.showingImportError)

        viewModel.presentImportError("This file can't be accessed. Try picking it again.")
        #expect(viewModel.composer.attachmentFailure == "This file can't be accessed. Try picking it again.")
        #expect(viewModel.showingImportError)

        // New Chat works with the notice up, and the notice does not
        // follow into the next chat.
        chat.appState.currentConversation = chat.appState.conversationManager.createConversation()
        let second = try #require(chat.appState.currentConversation)
        viewModel.loadConversation(second)
        #expect(viewModel.composer.attachmentFailure == nil)
        // So does New Private Chat.
        viewModel.presentImportError("No readable text was found in scan.pdf.")
        chat.appState.startPrivateChat()
        let secret = try #require(chat.appState.currentConversation)
        #expect(secret.isIncognito)
        viewModel.loadConversation(secret)
        #expect(viewModel.composer.attachmentFailure == nil)

        // Sending a message takes the notice down too.
        viewModel.presentImportError("This photo couldn't be read. Try a different one.")
        await chat.send("Tell me about Lindau")
        #expect(viewModel.composer.attachmentFailure == nil)
        #expect(viewModel.messages.count == 2)

        viewModel.loadConversation(first)
        for conversation in [first, second] { chat.appState.conversationManager.deleteConversation(conversation) }
    }
}

#endif
