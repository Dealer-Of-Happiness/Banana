//
//  ChatUIFlowTests.swift
//  AIGoodbyeTests
//
//  The chat's new features through the view model, end to end, with the
//  Simulator's echo engine in place of a model: a message with several
//  attachments, an edit that branches, the versions of an answer, and a
//  private chat. The chats are in a store in memory; pictures and
//  documents are written where the app writes them, so every test deletes
//  the chat it made. Invented names.
//

#if targetEnvironment(simulator)

import Foundation
import Testing
import UIKit
@testable import AIGoodbye

@MainActor
@Suite(.serialized)
struct ChatUIFlowTests {

    typealias Chat = ChatSendPathTests.Chat

    /// A small picture of one colour.
    static func picture(_ color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
    }

    /// Text files as a drop from Files hands them over.
    static func fileProviders(_ files: [(name: String, text: String)]) throws -> (providers: [NSItemProvider], folder: URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("chat-ui-flow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var providers: [NSItemProvider] = []
        for file in files {
            let url = folder.appendingPathComponent(file.name)
            try Data(file.text.utf8).write(to: url)
            let provider = try #require(NSItemProvider(contentsOf: url))
            provider.suggestedName = file.name
            providers.append(provider)
        }
        return (providers, folder)
    }

    /// Deletes the chat on screen with its pictures and documents.
    static func discard(_ chat: Chat) {
        if let conversation = chat.appState.currentConversation {
            chat.appState.conversationManager.deleteConversation(conversation)
        }
        chat.viewModel.discardExtraAttachments()
        chat.viewModel.pendingImage = nil
        chat.viewModel.pendingImageId = nil
        chat.viewModel.clearPendingDocument()
    }

    static func waitUntilIdle(_ chat: Chat, also condition: () -> Bool = { true }) async throws {
        for _ in 0..<300 where chat.viewModel.isGenerating || !condition() {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - Several attachments

    @Test func aMessageCarriesEveryPictureAndDocumentAndTheChatKeepsThem() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel

        #expect(viewModel.attach(image: Self.picture(.red)))
        #expect(viewModel.attach(image: Self.picture(.green)))
        #expect(viewModel.attach(image: Self.picture(.blue)))
        let files = try Self.fileProviders([
            ("House rules.txt", "Quiet hours are from 22:00 to 6:00 at Uferweg 4 in Lindau."),
            ("Notes.txt", "The van is booked in Bregenz for the last weekend of February.")
        ])
        defer { try? FileManager.default.removeItem(at: files.folder) }
        #expect(await viewModel.importItems(files.providers) == 2)

        let waiting = viewModel.composerAttachments
        #expect(waiting.count == 5)
        #expect(waiting.filter(\.isImage).count == 3)
        #expect(waiting.filter { !$0.isImage }.map(\.name) == ["House rules.txt", "Notes.txt"])
        #expect(viewModel.remainingAttachmentSlots == 1)
        // The first picture and the first document are where the send
        // path reads them.
        #expect(viewModel.pendingImageId == waiting.first?.id)
        #expect(viewModel.pendingDocumentName == "House rules.txt")
        #expect(viewModel.composerCanSend)

        let pictureIds = waiting.filter(\.isImage).map(\.id)
        let documentIds = waiting.filter { !$0.isImage }.map(\.id)
        viewModel.inputText = "What do these show?"
        await viewModel.sendFromComposer()

        let message = try #require(viewModel.messages.first)
        #expect(message.role == .user)
        // Pictures first, then documents, all of them.
        #expect(message.attachments.map(\.id) == pictureIds + documentIds)
        #expect(message.attachments.map(\.type) == [.image, .image, .image, .document, .document])
        #expect(message.attachments.suffix(2).map(\.name) == ["House rules.txt", "Notes.txt"])
        // The pair earlier code reads still says "an image message".
        #expect(message.attachmentType == .image)
        #expect(message.attachmentId == pictureIds.first)
        #expect(message.content == "[House rules.txt] What do these show?")
        #expect(ChatViewModel.editableText(of: message) == "What do these show?")

        let conversation = try #require(chat.appState.currentConversation)
        #expect(Set(conversation.attachedImageIds) == Set(pictureIds))
        // Every document takes part in the chat's retrieval.
        #expect(Set(conversation.attachedDocumentIds) == Set(documentIds))
        for id in pictureIds {
            #expect(FileManager.default.fileExists(atPath: ConversationManager.imagePath(for: id).path))
            #expect(viewModel.getImage(for: id) != nil)
        }
        for id in documentIds {
            #expect(await DocumentIndex.shared.hasDocument(id))
        }
        // The model was handed a picture (the echo says so).
        #expect(viewModel.messages.last?.content.contains("An image was attached.") == true)
        // Nothing is left in the composer.
        #expect(viewModel.composerAttachments.isEmpty)
        #expect(viewModel.composer.outgoing.isEmpty)
        #expect(!viewModel.composerCanSend)
    }

    @Test func aSingleDocumentIsRecordedWithItsFile() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let files = try Self.fileProviders([("Lease.txt", "The tenancy ends on 28 February 2029 in Lindau.")])
        defer { try? FileManager.default.removeItem(at: files.folder) }
        #expect(await chat.viewModel.importItems(files.providers) == 1)
        let id = try #require(chat.viewModel.pendingDocumentId)
        chat.viewModel.inputText = "When does it end?"
        await chat.viewModel.sendFromComposer()
        let message = try #require(chat.viewModel.messages.first)
        // The chip in the bubble can open the document: it knows its file.
        #expect(message.attachments == [MessageAttachment(id: id, type: .document, name: "Lease.txt")])
        #expect(message.attachmentType == .document)
        #expect(MessageBubble.documents(of: message).first?.fileId == id)
    }

    @Test func theSeventhAttachmentIsLeftOutAndSaidSo() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        for index in 0..<ChatViewModel.maxAttachments {
            #expect(viewModel.attach(image: Self.picture(.red)), "picture \(index + 1)")
        }
        #expect(!viewModel.canAttachMore)
        #expect(!viewModel.attach(image: Self.picture(.blue)))
        #expect(viewModel.composerAttachments.count == ChatViewModel.maxAttachments)

        let files = try Self.fileProviders([("Notes.txt", "Keys from Mara Lindqvist on the 28th.")])
        defer { try? FileManager.default.removeItem(at: files.folder) }
        #expect(await viewModel.importItems(files.providers) == 0)
        #expect(viewModel.composer.notice == ChatViewModel.limitMessage(leftOut: 1))
        #expect(viewModel.pendingDocumentId == nil)

        // Removing one makes room, and the notice goes.
        viewModel.removeAttachment(try #require(viewModel.composerAttachments.last?.id))
        #expect(viewModel.canAttachMore)
        #expect(viewModel.composer.notice == nil)
    }

    @Test func removingTheFirstPictureOrDocumentMovesTheNextOneUp() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        viewModel.attach(image: Self.picture(.red))
        viewModel.attach(image: Self.picture(.green))
        let files = try Self.fileProviders([("A.txt", "First file about Lindau."), ("B.txt", "Second file about Bregenz.")])
        defer { try? FileManager.default.removeItem(at: files.folder) }
        await viewModel.importItems(files.providers)
        let before = viewModel.composerAttachments
        #expect(before.count == 4)
        let firstPicture = try #require(viewModel.pendingImageId)
        let secondPicture = try #require(before.filter(\.isImage).last?.id)
        let firstDocument = try #require(viewModel.pendingDocumentId)
        let secondDocument = try #require(before.filter { !$0.isImage }.last?.id)

        viewModel.removeAttachment(firstPicture)
        #expect(viewModel.pendingImageId == secondPicture)
        viewModel.removeAttachment(firstDocument)
        #expect(viewModel.pendingDocumentId == secondDocument)
        #expect(viewModel.pendingDocumentName == "B.txt")
        #expect(viewModel.composer.extras.isEmpty)
        #expect(viewModel.composerAttachments.count == 2)
        // The removed document's stored text is gone; the other's stays.
        try await Task.sleep(for: .milliseconds(300))
        #expect(!(await DocumentIndex.shared.hasDocument(firstDocument)))
        #expect(await DocumentIndex.shared.hasDocument(secondDocument))

        viewModel.removeAttachment(secondPicture)
        viewModel.removeAttachment(secondDocument)
        #expect(viewModel.composerAttachments.isEmpty)
        #expect(viewModel.pendingImage == nil && viewModel.pendingDocumentName == nil)
    }

    @Test func picturesStandBeforeDocumentsHoweverTheyWereAdded() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        let first = try Self.fileProviders([("A.txt", "First file about Lindau.")])
        defer { try? FileManager.default.removeItem(at: first.folder) }
        await viewModel.importItems(first.providers)
        viewModel.attach(image: Self.picture(.red))
        let second = try Self.fileProviders([("B.txt", "Second file about Bregenz.")])
        defer { try? FileManager.default.removeItem(at: second.folder) }
        await viewModel.importItems(second.providers)
        viewModel.attach(image: Self.picture(.green))

        // The order the strip shows and the message is sent in.
        let waiting = viewModel.composerAttachments
        #expect(waiting.map(\.isImage) == [true, true, false, false])
        #expect(waiting.suffix(2).map(\.name) == ["A.txt", "B.txt"])
        viewModel.inputText = "Compare them"
        await viewModel.sendFromComposer()
        let message = try #require(viewModel.messages.first)
        #expect(message.attachments.map(\.id) == waiting.map(\.id))
        #expect(message.attachmentType == .image)
    }

    @Test func extrasDoNotFollowIntoAnotherChat() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        let viewModel = chat.viewModel
        let files = try Self.fileProviders([("A.txt", "First file about Lindau."), ("B.txt", "Second file about Bregenz.")])
        defer { try? FileManager.default.removeItem(at: files.folder) }
        await viewModel.importItems(files.providers)
        viewModel.attach(image: Self.picture(.red))
        viewModel.attach(image: Self.picture(.green))
        let documents = viewModel.composerAttachments.filter { !$0.isImage }.map(\.id)
        #expect(documents.count == 2)
        let first = try #require(chat.appState.currentConversation)

        try chat.newChat()
        defer { Self.discard(chat) }
        #expect(viewModel.composerAttachments.isEmpty)
        try await Task.sleep(for: .milliseconds(300))
        for id in documents {
            #expect(!(await DocumentIndex.shared.hasDocument(id)))
        }
        chat.appState.conversationManager.deleteConversation(first)
    }

    // MARK: - Edit and resend

    @Test func anEditBranchesAndBothVersionsCanBeShownAgain() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        await chat.send("What is the capital of France?")
        await chat.send("And of Austria?")
        #expect(viewModel.messages.count == 4)
        let original = viewModel.messages[2]
        let originalId = original.id
        let originalAnswer = viewModel.messages[3].content
        #expect(viewModel.versionPositions().isEmpty)

        viewModel.inputText = "a half-typed draft"
        #expect(viewModel.canEdit(original))
        viewModel.beginEditing(original)
        #expect(viewModel.composer.editingMessageId == originalId)
        #expect(viewModel.inputText == "And of Austria?")

        viewModel.inputText = "And of Switzerland?"
        await viewModel.sendFromComposer()

        // The chat continues from the edited message.
        #expect(viewModel.messages.count == 4)
        let edited = viewModel.messages[2]
        #expect(edited.id != originalId)
        #expect(edited.content == "And of Switzerland?")
        #expect(viewModel.messages[3].role == .assistant)
        #expect(viewModel.messages[3].content.contains("And of Switzerland?"))
        // The composer is out of the edit, with the draft it held before.
        #expect(viewModel.composer.editingMessageId == nil)
        #expect(viewModel.inputText == "a half-typed draft")
        viewModel.inputText = ""

        // Nothing is lost: the first wording and its answer are a branch.
        let conversation = try #require(chat.appState.currentConversation)
        #expect(conversation.branches.count == 1)
        #expect(conversation.branches.first?.messages.map(\.content) == ["And of Austria?", originalAnswer])
        #expect(viewModel.versionPositions() == [edited.id: VersionPosition(index: 1, count: 2)])

        // Back to the first version.
        #expect(viewModel.showVersion(offset: -1, at: edited))
        #expect(viewModel.messages.map(\.content).suffix(2) == ["And of Austria?", originalAnswer])
        #expect(viewModel.messages[2].id == originalId)
        #expect(viewModel.versionPositions() == [originalId: VersionPosition(index: 0, count: 2)])
        #expect(conversation.branches.count == 1)
        // There is nothing before the first.
        #expect(!viewModel.showVersion(offset: -1, at: viewModel.messages[2]))

        // And forward again.
        #expect(viewModel.showVersion(offset: 1, at: viewModel.messages[2]))
        #expect(viewModel.messages[2].content == "And of Switzerland?")
        #expect(viewModel.messages.count == 4)
    }

    @Test func deletingAVersionKeepsTheOtherOne() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        await chat.send("Tell me about Lindau")
        let first = try #require(viewModel.messages.first)
        viewModel.beginEditing(first)
        viewModel.inputText = "Tell me about Bregenz"
        await viewModel.sendFromComposer()
        let conversation = try #require(chat.appState.currentConversation)
        #expect(conversation.branches.count == 1)

        // The edited version is on screen; deleting it shows the first.
        let shown = try #require(viewModel.messages.first)
        #expect(viewModel.deleteShownVersion(at: shown))
        #expect(viewModel.messages.first?.content == "Tell me about Lindau")
        #expect(viewModel.messages.count == 2)
        #expect(conversation.branches.isEmpty)
        #expect(viewModel.versionPositions().isEmpty)
        // The last version cannot be deleted this way.
        #expect(!viewModel.deleteShownVersion(at: try #require(viewModel.messages.first)))
        #expect(viewModel.messages.count == 2)
    }

    @Test func anEditThatChangesNothingBranchesNothingAndCancelPutsTheDraftBack() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        await chat.send("Tell me about Konstanz")
        let message = try #require(viewModel.messages.first)

        viewModel.inputText = "draft"
        viewModel.beginEditing(message)
        // Send with the text untouched.
        await viewModel.sendFromComposer()
        #expect(viewModel.composer.editingMessageId == nil)
        #expect(viewModel.inputText == "draft")
        #expect(chat.appState.currentConversation?.branches.isEmpty == true)
        #expect(viewModel.messages.count == 2)

        viewModel.beginEditing(message)
        viewModel.inputText = "Something else entirely"
        viewModel.cancelEditing()
        #expect(viewModel.inputText == "draft")
        #expect(viewModel.editingMessage == nil)
        // An answer cannot be edited.
        #expect(!viewModel.canEdit(try #require(viewModel.messages.last)))
        viewModel.inputText = ""
    }

    @Test func anEditOfTheFirstMessageRenamesAChatStillNamedAfterIt() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        await chat.send("Tell me about Lindau")
        let conversation = try #require(chat.appState.currentConversation)
        #expect(conversation.title == "Tell me about Lindau")
        viewModel.beginEditing(try #require(viewModel.messages.first))
        viewModel.inputText = "Tell me about Bregenz"
        await viewModel.sendFromComposer()
        #expect(conversation.title == "Tell me about Bregenz")
    }

    @Test func leavingAChatEndsTheEditAndKeepsTheDraftNotTheEdit() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        let viewModel = chat.viewModel
        await chat.send("Tell me about Lindau")
        let first = try #require(chat.appState.currentConversation)
        viewModel.inputText = "my draft"
        viewModel.beginEditing(try #require(viewModel.messages.first))
        viewModel.inputText = "Tell me about Lindau in winter"

        try chat.newChat()
        defer { Self.discard(chat) }
        #expect(viewModel.composer.editingMessageId == nil)
        // The first chat's saved draft is what was typed, not the edit.
        #expect(UserDefaults.standard.string(forKey: ChatViewModel.draftKey(for: first.id)) == "my draft")
        chat.appState.conversationManager.deleteConversation(first)
    }

    // MARK: - Versions of an answer

    @Test func theVersionsOfAnAnswerFlipAndOneCanBeDeleted() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        await chat.send("Tell me about Lindau")
        let answer = try #require(chat.answers.last)
        #expect(ChatViewModel.variantPosition(of: answer) == nil)
        #expect(!viewModel.showVariant(offset: -1, of: answer))

        chat.appState.conversationManager.addVariant(to: answer, text: "A second answer about Lindau.", modelName: "Other model")
        #expect(ChatViewModel.variantPosition(of: answer) == VersionPosition(index: 1, count: 2))
        #expect(answer.modelName == "Other model")

        #expect(viewModel.showVariant(offset: -1, of: answer))
        #expect(answer.content.contains("Simulator test mode"))
        #expect(answer.modelName == chat.model.name)
        #expect(ChatViewModel.variantPosition(of: answer) == VersionPosition(index: 0, count: 2))
        #expect(!viewModel.showVariant(offset: -1, of: answer))

        #expect(viewModel.showVariant(offset: 1, of: answer))
        #expect(answer.content == "A second answer about Lindau.")
        #expect(viewModel.deleteShownVariant(of: answer))
        #expect(answer.content.contains("Simulator test mode"))
        #expect(ChatViewModel.variantPosition(of: answer) == nil)
        // The only version stays.
        #expect(!viewModel.deleteShownVariant(of: answer))
    }

    @Test func tryingAgainWithAnotherModelKeepsTheFirstAnswerAndItsModel() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        await chat.send("Tell me about Lindau")
        let answer = try #require(chat.answers.last)
        let other = AIModel.qwen35_08B8
        chat.appState.engine.approveDownload(for: other)
        #expect(viewModel.otherModels.contains { $0.id == other.id })
        #expect(!viewModel.otherModels.contains { $0.id == chat.model.id })

        viewModel.regenerate(answer, with: other)
        try await Self.waitUntilIdle(chat) { answer.variantCount == 2 }
        #expect(answer.variantCount == 2)
        // One answer from the other model; the chat keeps its own.
        #expect(chat.appState.engine.selectedModel.id == chat.model.id)
        #expect(answer.modelName == other.name)
        #expect(answer.variants.first?.modelName == chat.model.name)
        #expect(chat.answers.count == 1)
    }

    // MARK: - Private chats

    @Test func aPrivateChatIsDeletedWhenItIsLeftAndOffersNothingToMemory() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        let viewModel = chat.viewModel
        chat.appState.startPrivateChat()
        let privateChat = try #require(chat.appState.currentConversation)
        #expect(privateChat.isIncognito && chat.appState.isInPrivateChat)
        viewModel.loadConversation(privateChat)
        let privateId = privateChat.id

        // Opening one twice does not stack them up.
        chat.appState.startPrivateChat()
        #expect(chat.appState.currentConversation?.id == privateId)

        await chat.send("I live in Lindau and I work as a carpenter.")
        #expect(viewModel.messages.count == 2)
        #expect(viewModel.memorySuggestions.isEmpty)

        // New Chat from inside it leaves it, and that deletes it.
        chat.appState.createNewConversation()
        let next = try #require(chat.appState.currentConversation)
        defer { chat.appState.conversationManager.deleteConversation(next) }
        #expect(next.id != privateId && !next.isIncognito)
        viewModel.loadConversation(next)
        #expect(!chat.appState.conversationManager.conversations.contains { $0.id == privateId })
        #expect(viewModel.messages.isEmpty)
    }

    @Test func aPrivateChatThatIsKeptStaysAsAnOrdinaryChat() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        let viewModel = chat.viewModel
        chat.appState.startPrivateChat()
        let opened = try #require(chat.appState.currentConversation)
        viewModel.loadConversation(opened)
        let openedId = opened.id
        await chat.send("Tell me about Bregenz")

        viewModel.keepPrivateChat()
        // The same chat, now in the store on disk.
        let kept = try #require(chat.appState.currentConversation)
        #expect(kept.id == openedId && viewModel.messages.count == 2)
        #expect(!kept.isIncognito && !chat.appState.isInPrivateChat)
        #expect(viewModel.composer.notice != nil)

        try chat.newChat()
        defer { Self.discard(chat) }
        #expect(chat.appState.conversationManager.conversations.contains { $0.id == kept.id })
        #expect(kept.messages.count == 2)
        chat.appState.conversationManager.deleteConversation(kept)
    }

    @Test func privateChatsLeftOverFromTheLastLaunchAreDeletedAtTheNext() async {
        await withManager { harness in
            let manager = harness.manager
            let ordinary = manager.createConversation()
            _ = manager.addMessage(to: ordinary, role: .user, content: "Kept")
            let leftover = manager.createConversation(isIncognito: true)
            _ = manager.addMessage(to: leftover, role: .user, content: "Private")
            let imageId = harness.writeImage()
            leftover.attachedImageIds.append(imageId)
            manager.updateConversation(leftover)

            ChatViewModel.discardPrivateChats(in: manager)
            #expect(manager.conversations.map(\.id) == [ordinary.id])
            // Its picture went with it.
            #expect(!harness.imageExists(imageId))
        }
    }

    // MARK: - What can go wrong around an answer

    @Test func aSmallerModelIsOfferedOnlyUnderTheFailureItAnswers() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let viewModel = chat.viewModel
        #expect(viewModel.smallerModelOffer == nil)
        viewModel.errorBanner = ChatViewModel.ErrorBanner(message: "Something unrelated went wrong.", canRetry: true)
        // No failed load on record, or one with other words: no offer.
        #expect(viewModel.smallerModelOffer == nil)
        viewModel.errorBanner = nil
    }

    @Test func aChatWithReadableDocumentsGetsNoWarning() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        defer { Self.discard(chat) }
        let files = try Self.fileProviders([("Lease.txt", "The tenancy ends on 28 February 2029 in Lindau.")])
        defer { try? FileManager.default.removeItem(at: files.folder) }
        await chat.viewModel.importItems(files.providers)
        chat.viewModel.inputText = "When does it end?"
        await chat.viewModel.sendFromComposer()
        await chat.viewModel.checkUnreadableDocuments()
        #expect(chat.viewModel.composer.documentWarning == nil)
    }
}

#endif
