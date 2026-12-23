//
//  ConversationManagerTests.swift
//  AIGoodbyeTests
//
//  ConversationManager on a store in memory: conversations, folders,
//  messages with attachments stored the old way and the new, answer
//  variants, edit-and-branch, the sweeps that delete files, drafts, titles
//  and Clear All Data. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct ConversationManagerTests {

    // MARK: - Conversations

    @Test func aNewConversationGoesToTheTopOfTheList() async {
        await withManager { harness in
            let manager = harness.manager
            #expect(manager.isStoreLoaded)
            #expect(manager.storageError == nil)
            let first = manager.createConversation()
            let second = manager.createConversation(title: "Reise nach Lindau")
            #expect(manager.conversations.map(\.id) == [second.id, first.id])
            #expect(first.title == "New Chat")
            #expect(first.folderId == nil)
            #expect(first.isIncognito == false)
            #expect(first.messages.isEmpty)
            #expect(first.branches.isEmpty)
            #expect(second.title == "Reise nach Lindau")
        }
    }

    @Test func anIncognitoChatIsMarkedAndCanBeUnmarked() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation(isIncognito: true)
            #expect(chat.isIncognito)
            let stamp = chat.updatedAt
            // Kept: the chat as it is in the store on disk from now on
            // (a private chat is in memory only until then).
            let kept = manager.setIncognito(false, for: chat)
            #expect(!kept.isIncognito)
            manager.setIncognito(true, for: kept)
            #expect(kept.isIncognito)
            // Not activity in the chat: it keeps its place in the list.
            #expect(kept.updatedAt == stamp)
        }
    }

    @Test func renamingTrimsAndKeepsTheChatWhereItIs() async {
        await withManager { harness in
            let manager = harness.manager
            let old = manager.createConversation(title: "Alt")
            let new = manager.createConversation(title: "Neu")
            let stamp = old.updatedAt
            manager.renameConversation(old, to: "  Brief an\nMara Lindqvist  ")
            #expect(old.title == "Brief an Mara Lindqvist")
            #expect(old.updatedAt == stamp)
            #expect(manager.conversations.map(\.id) == [new.id, old.id])
            // Nothing to rename to: the title stays.
            manager.renameConversation(old, to: "   \n ")
            #expect(old.title == "Brief an Mara Lindqvist")
        }
    }

    @Test func activityMovesAChatToTheTop() async {
        await withManager { harness in
            let manager = harness.manager
            let old = manager.createConversation(title: "Alt")
            let new = manager.createConversation(title: "Neu")
            #expect(manager.conversations.first?.id == new.id)
            manager.updateConversation(old)
            #expect(manager.conversations.first?.id == old.id)
            _ = manager.addMessage(to: new, role: .user, content: "Hallo")
            #expect(manager.conversations.first?.id == new.id)
        }
    }

    @Test func deletingAConversationDeletesItsFilesAndItsDraft() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let other = manager.createConversation()
            let listed = harness.writeImage()
            let attachedOldWay = harness.writeImage()
            let attachedNewWay = harness.writeImage()
            let unrelated = harness.writeImage()
            chat.attachedImageIds = [listed]
            _ = manager.addMessage(
                to: chat, role: .user, content: "Bild", attachmentType: .image, attachmentId: attachedOldWay
            )
            _ = manager.addMessage(
                to: chat, role: .user, content: "Noch eins",
                attachments: [MessageAttachment(id: attachedNewWay, type: .image)]
            )
            other.attachedImageIds = [unrelated]
            // Taken now: a deleted model must not be read afterwards.
            let chatId = chat.id
            harness.defaults.set("unfertig", forKey: ConversationManager.draftKey(for: chatId))
            harness.defaults.set("bleibt", forKey: ConversationManager.draftKey(for: other.id))

            manager.deleteConversation(chat)

            #expect(manager.conversations.map(\.id) == [other.id])
            #expect(!harness.imageExists(listed))
            #expect(!harness.imageExists(attachedOldWay))
            #expect(!harness.imageExists(attachedNewWay))
            #expect(harness.imageExists(unrelated))
            #expect(harness.defaults.string(forKey: ConversationManager.draftKey(for: chatId)) == nil)
            #expect(harness.defaults.string(forKey: ConversationManager.draftKey(for: other.id)) == "bleibt")
            #expect(manager.lastIssue == nil)
        }
    }

    @Test func theDraftKeyIsTheOneTheComposerUses() {
        let id = UUID(uuidString: "D0000000-0000-4000-8000-000000000001")!
        #expect(ConversationManager.draftKey(for: id) == "draft.D0000000-0000-4000-8000-000000000001")
    }

    // MARK: - Empty conversations

    @Test func onlyOneBlankRootChatSurvivesTheSweep() async {
        await withManager { harness in
            let manager = harness.manager
            let folder = manager.createFolder(name: "Reisen")
            let blankOldId = manager.createConversation().id
            let named = manager.createConversation(title: "Benannt, aber leer")
            let filed = manager.createConversation(folderId: folder.id)
            let incognito = manager.createConversation(isIncognito: true)
            let used = manager.createConversation()
            _ = manager.addMessage(to: used, role: .user, content: "Hallo")
            let blankNew = manager.createConversation()
            manager.updateConversation(blankNew)

            #expect(manager.emptyRootConversation()?.id == blankNew.id)
            manager.sweepEmptyConversations()

            let left = Set(manager.conversations.map(\.id))
            #expect(!left.contains(blankOldId))
            #expect(left == [blankNew.id, named.id, filed.id, incognito.id, used.id])
            #expect(manager.emptyRootConversation()?.id == blankNew.id)
        }
    }

    // MARK: - Folders

    @Test func foldersStaySortedByName() async {
        await withManager { harness in
            let manager = harness.manager
            _ = manager.createFolder(name: "Reisen 10")
            let second = manager.createFolder(name: "Reisen 2")
            _ = manager.createFolder(name: "arbeit")
            #expect(manager.folders.map(\.name) == ["arbeit", "Reisen 2", "Reisen 10"])
            manager.renameFolder(second, to: "Zuhause")
            #expect(manager.folders.map(\.name) == ["arbeit", "Reisen 10", "Zuhause"])
        }
    }

    @Test func movingAChatFilesItWithoutMakingItRecent() async {
        await withManager { harness in
            let manager = harness.manager
            let folder = manager.createFolder(name: "Bregenz")
            let chat = manager.createConversation(title: "Ausflug")
            let other = manager.createConversation(title: "Anderes")
            let stamp = chat.updatedAt

            manager.moveConversation(chat, to: folder)
            #expect(chat.folderId == folder.id)
            #expect(chat.updatedAt == stamp)
            #expect(manager.getConversations(in: folder).map(\.id) == [chat.id])
            #expect(manager.getConversations().map(\.id) == [other.id])

            manager.moveConversation(chat, to: nil)
            #expect(chat.folderId == nil)
            #expect(manager.getConversations(in: folder).isEmpty)
            #expect(Set(manager.getConversations().map(\.id)) == [chat.id, other.id])
        }
    }

    @Test func deletingAFolderKeepsItsChatsUnlessAskedNotTo() async {
        await withManager { harness in
            let manager = harness.manager
            let keep = manager.createFolder(name: "Behalten")
            let drop = manager.createFolder(name: "Weg")
            let kept = manager.createConversation(title: "Bleibt", folderId: keep.id)
            let dropped = manager.createConversation(title: "Geht", folderId: drop.id)
            let image = harness.writeImage()
            dropped.attachedImageIds = [image]

            manager.deleteFolder(keep)
            #expect(manager.folders.map(\.name) == ["Weg"])
            #expect(kept.folderId == nil)
            #expect(manager.conversations.contains { $0.id == kept.id })

            manager.deleteFolder(drop, deleteContents: true)
            #expect(manager.folders.isEmpty)
            #expect(manager.conversations.map(\.id) == [kept.id])
            #expect(!harness.imageExists(image))
        }
    }

    // MARK: - Messages

    @Test func aMessageUpdatesTheRowSummaryAndTitlesTheChat() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let question = manager.addMessage(
                to: chat, role: .user, content: "Was koche ich am Sonntag für sechs Leute in Lindau?", isVoice: true
            )
            #expect(question.conversation === chat)
            #expect(question.isVoiceMessage)
            #expect(question.attachments.isEmpty)
            #expect(chat.messageCount == 1)
            #expect(chat.title == "Was koche ich am Sonntag für...")
            let answer = manager.addMessage(to: chat, role: .assistant, content: "**Vorschlag**\n\n1. Braten")
            #expect(chat.messageCount == 2)
            #expect(chat.lastPreview == "Vorschlag Braten")
            #expect(chat.previewText == "Vorschlag Braten")
            #expect(chat.orderedMessages.map(\.id) == [question.id, answer.id])
            // A second question does not rename the chat.
            _ = manager.addMessage(to: chat, role: .user, content: "Und zum Nachtisch?")
            #expect(chat.title == "Was koche ich am Sonntag für...")
        }
    }

    @Test func aRenamedChatKeepsItsNameAndAnAnswerNeverTitlesAChat() async {
        await withManager { harness in
            let manager = harness.manager
            let named = manager.createConversation()
            manager.renameConversation(named, to: "Mein Titel")
            _ = manager.addMessage(to: named, role: .user, content: "Erste Frage")
            #expect(named.title == "Mein Titel")

            let untitled = manager.createConversation()
            _ = manager.addMessage(to: untitled, role: .assistant, content: "Willkommen")
            #expect(untitled.title == "New Chat")
        }
    }

    @Test func theTitleOfADocumentQuestionIsTheQuestion() {
        #expect(ConversationManager.titleSource(for: "Hallo") == "Hallo")
        #expect(ConversationManager.titleSource(for: "[lease.pdf] Summarize the key terms") == "Summarize the key terms")
        // Only a file was sent: its name is the title.
        #expect(ConversationManager.titleSource(for: "[lease.pdf] ") == "lease.pdf")
        #expect(ConversationManager.titleSource(for: "[not a file") == "[not a file")
        #expect(ConversationManager.titleSource(for: "Text [mitten.pdf] drin") == "Text [mitten.pdf] drin")
    }

    @Test func aMessageWithOneAttachmentTheOldWayStillWorks() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let imageId = UUID()
            let picture = manager.addMessage(
                to: chat, role: .user, content: "Was ist das?", attachmentType: .image, attachmentId: imageId,
                hiddenContext: "Beschreibe das Bild."
            )
            #expect(picture.attachmentType == .image)
            #expect(picture.attachmentId == imageId)
            #expect(picture.attachmentsData == nil)
            #expect(picture.attachments == [MessageAttachment(id: imageId, type: .image)])
            #expect(picture.modelFacingContent == "Beschreibe das Bild.")
            // The caller enters the file in the chat's list itself, as before.
            #expect(chat.attachedImageIds.isEmpty)

            let document = manager.addMessage(
                to: chat, role: .user, content: "[Mietvertrag.pdf] Wer ist der Vermieter?", attachmentType: .document
            )
            #expect(document.attachments.count == 1)
            #expect(document.attachments.first?.type == .document)
            #expect(document.attachments.first?.name == "Mietvertrag.pdf")
            #expect(document.attachments.first?.fileId == nil)

            let voice = manager.addMessage(to: chat, role: .user, content: "Gesprochen", attachmentType: .voice)
            #expect(voice.attachments.isEmpty)
        }
    }

    @Test func aMessageTakesSeveralAttachmentsInOrder() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let photo = MessageAttachment(id: UUID(), type: .image, name: "Hafen.jpg")
            let lease = MessageAttachment(id: UUID(), type: .document, name: "Mietvertrag.pdf")
            let second = MessageAttachment(id: UUID(), type: .image)
            let message = manager.addMessage(
                to: chat, role: .user, content: "Vergleiche bitte", attachments: [photo, lease, second]
            )
            #expect(message.attachments == [photo, lease, second])
            #expect(message.attachments.map(\.fileId) == [photo.id, lease.id, second.id])
            // Code that still reads the old pair sees the first attachment.
            #expect(message.attachmentType == .image)
            #expect(message.attachmentId == photo.id)
            // The chat's lists, which the sweeps go by, have them all, once.
            #expect(chat.attachedImageIds == [photo.id, second.id])
            #expect(chat.attachedDocumentIds == [lease.id])
            _ = manager.addMessage(to: chat, role: .user, content: "Nochmal", attachments: [lease, photo])
            #expect(chat.attachedImageIds == [photo.id, second.id])
            #expect(chat.attachedDocumentIds == [lease.id])

            // A document first: the old pair never held a document's id.
            let documentFirst = manager.addMessage(to: chat, role: .user, content: "Dokument", attachments: [lease, photo])
            #expect(documentFirst.attachmentType == .document)
            #expect(documentFirst.attachmentId == nil)

            // Replacing and removing them goes through the same property.
            message.attachments = [second]
            #expect(message.attachments == [second])
            #expect(message.attachmentId == second.id)
            message.attachments = []
            #expect(message.attachments.isEmpty)
            #expect(message.attachmentType == nil)
            #expect(message.attachmentsData == nil)
        }
    }

    @Test func anAnswerCarriesWhoWroteItAndWhatItRestsOn() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            _ = manager.addMessage(to: chat, role: .user, content: "Wie hoch ist die Kaltmiete?")
            let quote = SourceReference(
                kind: .document, title: "Mietvertrag.pdf", documentId: UUID(), quote: "Kaltmiete 900 Euro",
                quoteLocation: .init(page: 2, section: "Miete", offset: 120, length: 18)
            )
            let web = SourceReference(kind: .web, title: "Mietspiegel", url: URL(string: "https://example.org/miete"))
            let stats = GenerationStats(duration: 2.5, rate: 31.5, unit: .tokens, count: 79)
            let answer = manager.addMessage(
                to: chat, role: .assistant, content: "900 Euro.", modelName: "Qwen3.5 4B",
                answeredBy: "document-facts", sources: [quote, web], stats: stats
            )
            #expect(answer.modelName == "Qwen3.5 4B")
            #expect(answer.answeredBy == "document-facts")
            #expect(answer.sources == [quote, web])
            #expect(answer.generationStats == stats)
            #expect(answer.generationStats?.tokensPerSecond == 31.5)
            #expect(answer.generationStats?.charactersPerSecond == nil)

            let plain = manager.addMessage(to: chat, role: .assistant, content: "Gern geschehen.")
            #expect(plain.modelName == nil)
            #expect(plain.answeredBy == nil)
            #expect(plain.sources.isEmpty)
            #expect(plain.generationStats == nil)

            let memory = SourceReference(kind: .memory, title: "Du wohnst in Lindau")
            manager.setAnswerDetails(for: plain, modelName: "Gemma 4", sources: [memory],
                                     stats: GenerationStats(duration: 1, rate: 240, unit: .characters))
            #expect(plain.modelName == "Gemma 4")
            #expect(plain.answeredBy == nil)
            #expect(plain.sources == [memory])
            #expect(plain.generationStats?.charactersPerSecond == 240)
        }
    }

    @Test func deletingMessagesKeepsTheRowSummaryRight() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let other = manager.createConversation()
            let first = manager.addMessage(to: chat, role: .user, content: "Erste")
            let second = manager.addMessage(to: chat, role: .assistant, content: "Zweite")
            let third = manager.addMessage(to: chat, role: .user, content: "Dritte")
            let elsewhere = manager.addMessage(to: other, role: .user, content: "Woanders")

            manager.deleteMessage(third)
            #expect(chat.messageCount == 2)
            #expect(chat.lastPreview == "Zweite")
            #expect(chat.messages.count == 2)

            manager.deleteMessages([first, second, elsewhere])
            #expect(chat.messageCount == 0)
            #expect(chat.messages.isEmpty)
            #expect(chat.previewText == L10n.text("No messages"))
            #expect(other.messages.isEmpty)
            manager.deleteMessages([])
        }
    }

    // MARK: - Answer variants

    @Test func regeneratingKeepsTheEarlierAnswer() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            _ = manager.addMessage(to: chat, role: .user, content: "Wer ist Jonas von Halden?")
            let firstSource = SourceReference(kind: .app, title: "Namensprüfung")
            let answer = manager.addMessage(
                to: chat, role: .assistant, content: "Das weiß ich nicht.", modelName: "Qwen3.5 0.8B",
                answeredBy: "name-check", sources: [firstSource]
            )
            let written = answer.timestamp
            #expect(answer.variants.isEmpty)
            #expect(answer.variantCount == 1)
            #expect(answer.shownVariantIndex == 0)

            let secondSource = SourceReference(kind: .document, title: "Lebenslauf.pdf", quote: "Jonas von Halden, Konstanz")
            let stats = GenerationStats(duration: 3, rate: 18, unit: .tokens)
            let index = manager.addVariant(
                to: answer, text: "Laut Lebenslauf wohnt er in Konstanz.", modelName: "Qwen3.5 4B",
                sources: [secondSource], stats: stats
            )
            #expect(index == 1)
            #expect(answer.variantCount == 2)
            #expect(answer.shownVariantIndex == 1)
            // The message is the version on screen, with that version's details.
            #expect(answer.content == "Laut Lebenslauf wohnt er in Konstanz.")
            #expect(answer.modelName == "Qwen3.5 4B")
            #expect(answer.answeredBy == nil)
            #expect(answer.sources == [secondSource])
            #expect(answer.generationStats == stats)
            // Its place in the chat does not move.
            #expect(answer.timestamp == written)
            #expect(chat.lastPreview == "Laut Lebenslauf wohnt er in Konstanz.")
            #expect(chat.messageCount == 2)

            // The earlier version is all there.
            let variants = answer.variants
            #expect(variants.map(\.text) == ["Das weiß ich nicht.", "Laut Lebenslauf wohnt er in Konstanz."])
            #expect(variants[0].date == written)
            #expect(variants[0].modelName == "Qwen3.5 0.8B")
            #expect(variants[0].answeredBy == "name-check")
            #expect(variants[0].sources == [firstSource])
            #expect(variants[1].date >= written)

            // Flip back: the first answer returns with its own details.
            #expect(manager.selectVariant(0, of: answer))
            #expect(answer.shownVariantIndex == 0)
            #expect(answer.content == "Das weiß ich nicht.")
            #expect(answer.modelName == "Qwen3.5 0.8B")
            #expect(answer.answeredBy == "name-check")
            #expect(answer.sources == [firstSource])
            #expect(answer.generationStats == nil)
            #expect(chat.lastPreview == "Das weiß ich nicht.")
            #expect(answer.variants.map(\.text) == ["Das weiß ich nicht.", "Laut Lebenslauf wohnt er in Konstanz."])

            #expect(manager.selectVariant(1, of: answer))
            #expect(answer.content == "Laut Lebenslauf wohnt er in Konstanz.")
            #expect(answer.generationStats == stats)
            // There is no third version.
            #expect(!manager.selectVariant(2, of: answer))
            #expect(!manager.selectVariant(-1, of: answer))
            #expect(answer.shownVariantIndex == 1)
        }
    }

    @Test func aThirdVersionAndDeletingVersions() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let answer = manager.addMessage(to: chat, role: .assistant, content: "Eins")
            manager.addVariant(to: answer, text: "Zwei")
            #expect(manager.selectVariant(0, of: answer))
            // Regenerating while an earlier version is shown adds at the end.
            #expect(manager.addVariant(to: answer, text: "Drei") == 2)
            #expect(answer.variants.map(\.text) == ["Eins", "Zwei", "Drei"])
            #expect(answer.content == "Drei")

            // Deleting a version before the shown one keeps the shown one.
            #expect(manager.deleteVariant(at: 0, of: answer))
            #expect(answer.variants.map(\.text) == ["Zwei", "Drei"])
            #expect(answer.shownVariantIndex == 1)
            #expect(answer.content == "Drei")

            // Deleting the shown one shows its neighbour; one version left
            // is an answer without versions again.
            #expect(manager.deleteVariant(at: 1, of: answer))
            #expect(answer.content == "Zwei")
            #expect(answer.variants.isEmpty)
            #expect(answer.variantsData == nil)
            #expect(answer.variantCount == 1)
            #expect(answer.shownVariantIndex == 0)
            #expect(chat.lastPreview == "Zwei")

            // The only version cannot be deleted this way.
            #expect(!manager.deleteVariant(at: 0, of: answer))
            #expect(answer.content == "Zwei")
            // Selecting the only version is a no-op that succeeds.
            #expect(manager.selectVariant(0, of: answer))
            #expect(!manager.selectVariant(1, of: answer))
        }
    }

    @Test func detailsSetLaterBelongToTheVersionOnScreen() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let answer = manager.addMessage(to: chat, role: .assistant, content: "Eins")
            manager.addVariant(to: answer, text: "Zwei")
            let source = SourceReference(kind: .tool, title: "Rechner")
            manager.setAnswerDetails(for: answer, modelName: "Gemma 4", answeredBy: "calculator", sources: [source])

            #expect(manager.selectVariant(0, of: answer))
            #expect(answer.sources.isEmpty)
            #expect(answer.answeredBy == nil)
            #expect(manager.selectVariant(1, of: answer))
            #expect(answer.sources == [source])
            #expect(answer.answeredBy == "calculator")
            #expect(answer.modelName == "Gemma 4")
        }
    }

    @Test func aStoredIndexOutOfRangeNeverBreaksReading() async {
        await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let answer = manager.addMessage(to: chat, role: .assistant, content: "Eins")
            manager.addVariant(to: answer, text: "Zwei")
            answer.selectedVariantIndex = 9
            #expect(answer.shownVariantIndex == 1)
            answer.selectedVariantIndex = -3
            #expect(answer.shownVariantIndex == 0)
            #expect(manager.addVariant(to: answer, text: "Drei") == 2)
            #expect(answer.variants.count == 3)
        }
    }

    // MARK: - Edit and branch

    /// `branchPosition` as [index, count], which compares in one piece.
    private func position(_ manager: ConversationManager, _ message: Message) -> [Int] {
        let position = manager.branchPosition(of: message)
        return [position.index, position.count]
    }

    /// Q1, A1, Q2 (with a picture), A2 (two versions, sources).
    private func seedChat(_ harness: ManagerHarness) -> (chat: Conversation, image: UUID) {
        let manager = harness.manager
        let chat = manager.createConversation()
        let image = harness.writeImage()
        _ = manager.addMessage(to: chat, role: .user, content: "Wo liegt Lindau?")
        _ = manager.addMessage(to: chat, role: .assistant, content: "Am Bodensee.", modelName: "Qwen3.5 2B")
        _ = manager.addMessage(
            to: chat, role: .user, content: "Und was zeigt das Bild?", hiddenContext: "Beschreibe das Bild genau.",
            attachments: [MessageAttachment(id: image, type: .image, name: "Hafen.jpg")]
        )
        let answer = manager.addMessage(
            to: chat, role: .assistant, content: "Einen Hafen.", modelName: "Qwen3.5 2B", answeredBy: "picture-facts",
            sources: [SourceReference(kind: .picture, title: "Hafen.jpg")],
            stats: GenerationStats(duration: 2, rate: 20, unit: .tokens)
        )
        manager.addVariant(to: answer, text: "Den Hafen von Lindau mit dem Löwen.")
        return (chat, image)
    }

    @Test func editingAnEarlierQuestionKeepsWhatCameAfterIt() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let (chat, image) = seedChat(harness)
            let before = chat.orderedMessages
            let snapshot = before.map(ArchivedMessage.init)
            let trunkIds = [before[0].id, before[1].id]
            #expect(manager.branches(at: before[2]).isEmpty)
            #expect(position(manager, before[2]) == [0, 1])
            #expect(manager.branchPoints(in: chat).isEmpty)

            let edited = try #require(manager.editAndBranch(before[2], newContent: "Und wo liegt Bregenz?"))

            // The chat continues from the edited question.
            let live = chat.orderedMessages
            #expect(live.map(\.id) == trunkIds + [edited.id])
            #expect(chat.messages.count == 3)
            #expect(edited.role == .user)
            #expect(edited.content == "Und wo liegt Bregenz?")
            #expect(edited.hiddenContext == nil)
            #expect(edited.conversation === chat)
            #expect(edited.timestamp > snapshot[1].timestamp)
            // The picture stays attached unless the caller says otherwise.
            #expect(edited.attachments == [MessageAttachment(id: image, type: .image, name: "Hafen.jpg")])
            #expect(chat.messageCount == 3)
            #expect(chat.lastPreview == "Und wo liegt Bregenz?")
            #expect(manager.storageError == nil)

            // The old question and its answer are archived, complete.
            let branches = manager.branches(at: edited)
            #expect(branches.count == 1)
            let branch = try #require(branches.first)
            #expect(branch.parentMessageId == trunkIds[1])
            #expect(branch.messageCount == 2)
            #expect(branch.preview == "Und was zeigt das Bild?")
            #expect(branch.messages == Array(snapshot[2...]))
            #expect(branch.conversation === chat)
            #expect(manager.branchPoints(in: chat).keys.map { $0 } == [edited.id])
            // Two versions here, and the one on screen is the newer.
            #expect(position(manager, edited) == [1, 2])
            // Nothing forks at the messages before it.
            #expect(manager.branches(at: live[0]).isEmpty)
            #expect(manager.branches(at: live[1]).isEmpty)

            let reply = manager.addMessage(to: chat, role: .assistant, content: "In Vorarlberg.")
            #expect(chat.orderedMessages.last?.id == reply.id)
            #expect(manager.branches(at: reply).isEmpty)
        }
    }

    @Test func switchingBranchesSwapsTheTailsExactly() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let (chat, _) = seedChat(harness)
            let original = chat.orderedMessages.map(ArchivedMessage.init)
            let edited = try #require(manager.editAndBranch(chat.orderedMessages[2], newContent: "Und wo liegt Bregenz?"))
            _ = manager.addMessage(to: chat, role: .assistant, content: "In Vorarlberg.")
            let editedVersion = chat.orderedMessages.map(ArchivedMessage.init)
            let branch = try #require(manager.branches(at: edited).first)

            // Back to the original: every message as it was, ids and dates,
            // versions, sources, statistics, attachments.
            let restored = manager.switchBranch(to: branch)
            #expect(restored.map(\.id) == original[2...].map(\.id))
            #expect(chat.orderedMessages.map(ArchivedMessage.init) == original)
            #expect(chat.messages.count == 4)
            #expect(chat.messageCount == 4)
            #expect(chat.lastPreview == "Den Hafen von Lindau mit dem Löwen.")
            let answer = try #require(chat.orderedMessages.last)
            #expect(answer.variants.map(\.text) == ["Einen Hafen.", "Den Hafen von Lindau mit dem Löwen."])
            #expect(answer.shownVariantIndex == 1)
            #expect(manager.selectVariant(0, of: answer))
            #expect(answer.sources.first?.title == "Hafen.jpg")
            #expect(answer.answeredBy == "picture-facts")
            #expect(manager.selectVariant(1, of: answer))

            // The edited version is now the archived one.
            let question = chat.orderedMessages[2]
            let others = manager.branches(at: question)
            #expect(others.count == 1)
            #expect(others.first?.messages == Array(editedVersion[2...]))
            #expect(chat.branches.count == 1)
            #expect(position(manager, question) == [0, 2])

            // And forth again.
            let again = manager.switchBranch(to: try #require(others.first))
            #expect(again.count == 2)
            #expect(chat.orderedMessages.map(ArchivedMessage.init) == editedVersion)
            #expect(chat.branches.count == 1)
            #expect(position(manager, chat.orderedMessages[2]) == [1, 2])
            #expect(manager.storageError == nil)
        }
    }

    @Test func threeVersionsKeepTheirOrder() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let first = manager.addMessage(to: chat, role: .user, content: "Erste Fassung")
            let second = try #require(manager.editAndBranch(first, newContent: "Zweite Fassung"))
            let third = try #require(manager.editAndBranch(second, newContent: "Dritte Fassung"))

            // Editing the first message of a chat: the tails start the chat.
            let archived = manager.branches(at: third)
            #expect(archived.map(\.parentMessageId) == [nil, nil])
            #expect(archived.map(\.preview) == ["Erste Fassung", "Zweite Fassung"])
            #expect(position(manager, third) == [2, 3])
            #expect(chat.orderedMessages.map(\.content) == ["Dritte Fassung"])
            #expect(chat.title == "Erste Fassung")

            // Show the first: it is version 1 of 3, the others follow in order.
            let restored = manager.switchBranch(to: archived[0])
            let shown = try #require(restored.first)
            #expect(shown.content == "Erste Fassung")
            #expect(position(manager, shown) == [0, 3])
            #expect(manager.branches(at: shown).map(\.preview) == ["Zweite Fassung", "Dritte Fassung"])

            let middle = manager.switchBranch(to: manager.branches(at: shown)[0])
            #expect(middle.first?.content == "Zweite Fassung")
            #expect(position(manager, try #require(middle.first)) == [1, 3])
        }
    }

    @Test func aBranchInsideAnArchivedTailWaitsUntilItsTailIsBack() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let (chat, _) = seedChat(harness)
            let start = chat.orderedMessages
            let answerOneId = start[1].id
            // Fork after A1, then fork at the very first question.
            let secondQuestion = try #require(manager.editAndBranch(start[2], newContent: "Und Bregenz?"))
            _ = manager.addMessage(to: chat, role: .assistant, content: "In Vorarlberg.")
            let inner = try #require(manager.branches(at: secondQuestion).first)
            let firstQuestion = try #require(manager.editAndBranch(chat.orderedMessages[0], newContent: "Wo liegt Konstanz?"))
            #expect(chat.orderedMessages.map(\.content) == ["Wo liegt Konstanz?"])
            #expect(chat.branches.count == 2)

            // Only the outer fork shows; the inner one follows A1, which is
            // itself archived now.
            #expect(manager.branchPoints(in: chat).keys.map { $0 } == [firstQuestion.id])
            #expect(inner.parentMessageId == answerOneId)
            #expect(manager.switchBranch(to: inner).isEmpty)
            #expect(chat.orderedMessages.map(\.content) == ["Wo liegt Konstanz?"])
            #expect(chat.branches.count == 2)

            // Bring the outer tail back: the inner fork is reachable again.
            let outer = try #require(manager.branches(at: firstQuestion).first)
            #expect(manager.switchBranch(to: outer).count == 4)
            let live = chat.orderedMessages
            #expect(live.map(\.content) == ["Wo liegt Lindau?", "Am Bodensee.", "Und Bregenz?", "In Vorarlberg."])
            #expect(Set(manager.branchPoints(in: chat).keys) == [live[0].id, live[2].id])
            let innerAgain = try #require(manager.branches(at: live[2]).first)
            #expect(manager.switchBranch(to: innerAgain).map(\.content)
                == ["Und was zeigt das Bild?", "Den Hafen von Lindau mit dem Löwen."])
        }
    }

    @Test func deletingABranchDeletesOnlyWhatNothingElseNeeds() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let onlyInBranch = harness.writeImage()
            let shared = harness.writeImage()
            let branchDocument = UUID()
            let sharedDocument = UUID()
            let question = manager.addMessage(
                to: chat, role: .user, content: "Vergleiche",
                attachments: [
                    MessageAttachment(id: onlyInBranch, type: .image),
                    MessageAttachment(id: shared, type: .image),
                    MessageAttachment(id: branchDocument, type: .document, name: "Alt.pdf"),
                    MessageAttachment(id: sharedDocument, type: .document, name: "Beide.pdf")
                ]
            )
            _ = manager.addMessage(to: chat, role: .assistant, content: "Antwort")
            let edited = try #require(manager.editAndBranch(
                question, newContent: "Nur das zweite",
                attachments: [
                    MessageAttachment(id: shared, type: .image),
                    MessageAttachment(id: sharedDocument, type: .document, name: "Beide.pdf")
                ]
            ))
            #expect(Set(chat.attachedImageIds) == [onlyInBranch, shared])

            // While the branch exists, its files are not orphans, even if
            // the chat's own list lost track of them.
            chat.attachedImageIds = [shared]
            manager.updateConversation(chat)
            manager.sweepOrphanedImages()
            #expect(harness.imageExists(onlyInBranch))
            #expect(manager.documentIdsInUse()?.contains(branchDocument) == true)
            chat.attachedImageIds = [onlyInBranch, shared]

            let branch = try #require(manager.branches(at: edited).first)
            manager.deleteBranch(branch)

            #expect(chat.branches.isEmpty)
            #expect(manager.branches(at: edited).isEmpty)
            #expect(position(manager, edited) == [0, 1])
            #expect(!harness.imageExists(onlyInBranch))
            #expect(harness.imageExists(shared))
            #expect(chat.attachedImageIds == [shared])
            #expect(chat.attachedDocumentIds == [sharedDocument])
            #expect(chat.orderedMessages.map(\.content) == ["Nur das zweite"])
            #expect(manager.lastIssue == nil)
        }
    }

    @Test func deletingABranchTakesTheBranchesInsideItAlong() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let (chat, _) = seedChat(harness)
            let start = chat.orderedMessages
            _ = try #require(manager.editAndBranch(start[2], newContent: "Und Bregenz?"))
            let firstQuestion = try #require(manager.editAndBranch(chat.orderedMessages[0], newContent: "Wo liegt Konstanz?"))
            #expect(chat.branches.count == 2)

            // The outer tail holds A1, which the inner branch follows:
            // without the outer one, nothing could ever show the inner one.
            let outer = try #require(manager.branches(at: firstQuestion).first)
            manager.deleteBranch(outer)
            #expect(chat.branches.isEmpty)
            #expect(chat.orderedMessages.map(\.content) == ["Wo liegt Konstanz?"])
        }
    }

    @Test func aDocumentAnOldMessageMayNeedIsNotDeletedWithABranch() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let document = UUID()
            chat.attachedDocumentIds = [document]
            // Saved before version 2: says "a document", not which.
            _ = manager.addMessage(
                to: chat, role: .user, content: "[Mietvertrag.pdf] Fasse zusammen", attachmentType: .document
            )
            let followUp = manager.addMessage(
                to: chat, role: .user, content: "Und die Kaution?",
                attachments: [MessageAttachment(id: document, type: .document, name: "Mietvertrag.pdf")]
            )
            let edited = try #require(manager.editAndBranch(followUp, newContent: "Egal", attachments: []))
            manager.deleteBranch(try #require(manager.branches(at: edited).first))
            #expect(chat.attachedDocumentIds == [document])
        }
    }

    @Test func deletingMessagesKeepsBranchesReachableAndClearingAChatDropsThem() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let (chat, _) = seedChat(harness)
            let start = chat.orderedMessages
            let firstQuestionId = start[0].id
            let edited = try #require(manager.editAndBranch(start[2], newContent: "Und Bregenz?"))
            let branch = try #require(manager.branches(at: edited).first)
            #expect(branch.parentMessageId == start[1].id)

            // The answer the branch follows is deleted (as regenerating by
            // delete-and-add does): the branch now follows the question.
            manager.deleteMessage(start[1])
            #expect(branch.parentMessageId == firstQuestionId)
            #expect(manager.branches(at: edited).count == 1)
            #expect(chat.branches.count == 1)

            // Deleting the first message too: the branch starts the chat.
            manager.deleteMessage(chat.orderedMessages[0])
            #expect(branch.parentMessageId == nil)
            #expect(manager.branches(at: edited).count == 1)

            // Clear Chat deletes every message: no earlier version is kept.
            manager.deleteMessages(Array(chat.messages))
            #expect(chat.messages.isEmpty)
            #expect(chat.branches.isEmpty)
        }
    }

    @Test func aDamagedBranchIsNeverSwitchedInOverAHealthyTail() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let (chat, _) = seedChat(harness)
            let edited = try #require(manager.editAndBranch(chat.orderedMessages[2], newContent: "Und Bregenz?"))
            let branch = try #require(manager.branches(at: edited).first)
            branch.payload = Data("[]".utf8)

            #expect(manager.switchBranch(to: branch).isEmpty)
            #expect(chat.orderedMessages.map(\.content) == ["Wo liegt Lindau?", "Am Bodensee.", "Und Bregenz?"])
            #expect(chat.branches.count == 1)
        }
    }

    @Test func branchesAndVersionsSurviveARelaunch() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        await harness.manager.initialize(storeURL: harness.storeURL)
        let (chat, image) = seedChat(harness)
        let chatId = chat.id
        let original = chat.orderedMessages.map(ArchivedMessage.init)
        let edited = try #require(harness.manager.editAndBranch(chat.orderedMessages[2], newContent: "Und Bregenz?"))
        let editedId = edited.id

        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(next.manager.storageError == nil)
        let reopened = try #require(next.manager.conversations.first { $0.id == chatId })
        let live = reopened.orderedMessages
        #expect(live.count == 3)
        #expect(live[2].id == editedId)
        #expect(live[2].attachments == [MessageAttachment(id: image, type: .image, name: "Hafen.jpg")])
        let branch = try #require(next.manager.branches(at: live[2]).first)
        #expect(branch.messages == Array(original[2...]))
        #expect(next.manager.switchBranch(to: branch).count == 2)
        #expect(reopened.orderedMessages.map(ArchivedMessage.init) == original)

        // Deleting the chat deletes its branches with it.
        next.manager.deleteConversation(reopened)
        let last = harness.relaunched()
        await last.manager.initialize(storeURL: harness.storeURL)
        #expect(last.manager.conversations.isEmpty)
        #expect(StoreFile.rowCount(of: "ZCONVERSATIONBRANCH", at: harness.storeURL) == 0)
        #expect(StoreFile.rowCount(of: "ZMESSAGE", at: harness.storeURL) == 0)
        #expect(!last.imageExists(image))
    }

    // MARK: - Sweeps

    @Test func theImageSweepDeletesOrphansAndNothingElse() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let listed = harness.writeImage()
            let onlyOnAnOldMessage = harness.writeImage()
            let onlyOnANewMessage = harness.writeImage()
            let orphan = harness.writeImage()
            chat.attachedImageIds = [listed]
            _ = manager.addMessage(
                to: chat, role: .user, content: "Alt", attachmentType: .image, attachmentId: onlyOnAnOldMessage
            )
            let new = manager.addMessage(
                to: chat, role: .user, content: "Neu", attachments: [MessageAttachment(id: onlyOnANewMessage, type: .image)]
            )
            // The chat's list lost the new one (an interrupted save, say):
            // the message still refers to it.
            chat.attachedImageIds = [listed]
            manager.updateConversation(chat)
            let note = harness.images.appendingPathComponent("notiz.txt")
            try Data("kein Bild".utf8).write(to: note)
            let stray = harness.images.appendingPathComponent("kein-uuid.jpg")
            try Data([0xFF]).write(to: stray)

            manager.sweepOrphanedImages()

            #expect(harness.imageExists(listed))
            #expect(harness.imageExists(onlyOnAnOldMessage))
            #expect(harness.imageExists(onlyOnANewMessage))
            #expect(!harness.imageExists(orphan))
            // A .jpg that no id could ever name is a leftover too; other
            // files are none of the sweep's business.
            #expect(!FileManager.default.fileExists(atPath: stray.path))
            #expect(FileManager.default.fileExists(atPath: note.path))
            #expect(manager.lastIssue == nil)

            // Once its message is gone, the picture is an orphan.
            manager.deleteMessage(new)
            manager.sweepOrphanedImages()
            #expect(!harness.imageExists(onlyOnANewMessage))
            #expect(harness.imageExists(onlyOnAnOldMessage))
        }
    }

    @Test func theDocumentsInUseCoverListsMessagesBranchesAndWhatTheCallerHolds() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let chat = manager.createConversation()
            let listed = UUID()
            let onAMessage = UUID()
            let inABranch = UUID()
            let pending = UUID()
            chat.attachedDocumentIds = [listed]
            let question = manager.addMessage(
                to: chat, role: .user, content: "Lies das",
                attachments: [MessageAttachment(id: inABranch, type: .document, name: "Alt.pdf")]
            )
            _ = try #require(manager.editAndBranch(
                question, newContent: "Lies lieber das",
                attachments: [MessageAttachment(id: onAMessage, type: .document, name: "Neu.pdf")]
            ))
            // The lists forget everything but the first: messages and
            // branches still count.
            chat.attachedDocumentIds = [listed]
            manager.updateConversation(chat)

            let inUse = try #require(manager.documentIdsInUse(alsoKeep: [pending]))
            #expect(inUse.isSuperset(of: [listed, onAMessage, inABranch, pending]))
            #expect(!inUse.contains(UUID()))
        }
    }

    @Test func theDocumentSweepDeletesOnlyOrphanedDocuments() async throws {
        try await withManager { harness in
            let manager = harness.manager
            let index = DocumentIndex.shared
            let kept = try await index.store(name: "Mietvertrag.pdf", fullText: "Kaltmiete 900 Euro, Lindau.")
            let branchOnly = try await index.store(name: "Alt.pdf", fullText: "Alte Fassung, Bregenz.")
            let orphan = try await index.store(name: "Verwaist.pdf", fullText: "Niemand braucht mich.")
            let fresh = try await index.store(name: "Gerade geteilt.pdf", fullText: "Eben erst angekommen.")
            // The sweep spares anything younger than five minutes (the share
            // extension's handoff); these three are older than that.
            let directory = DocumentIndex.documentsDirectory()
            let old = Date().addingTimeInterval(-3600)
            for id in [kept, branchOnly, orphan] {
                for ext in ["txt", "name"] {
                    try FileManager.default.setAttributes(
                        [.creationDate: old],
                        ofItemAtPath: directory.appendingPathComponent("\(id.uuidString).\(ext)").path
                    )
                }
            }
            // Whatever else the host app has stored is not this test's to delete.
            let existing = Set(
                try FileManager.default.contentsOfDirectory(atPath: directory.path)
                    .compactMap { UUID(uuidString: ($0 as NSString).deletingPathExtension) }
            ).subtracting([orphan, fresh])

            let chat = manager.createConversation()
            let question = manager.addMessage(
                to: chat, role: .user, content: "Lies das",
                attachments: [MessageAttachment(id: branchOnly, type: .document, name: "Alt.pdf")]
            )
            _ = try #require(manager.editAndBranch(
                question, newContent: "Lies das",
                attachments: [MessageAttachment(id: kept, type: .document, name: "Mietvertrag.pdf")]
            ))
            chat.attachedDocumentIds = []
            manager.updateConversation(chat)

            await manager.sweepOrphanedDocuments(alsoKeep: existing.subtracting([kept, branchOnly]))?.value

            #expect(await index.hasDocument(kept))
            #expect(await index.hasDocument(branchOnly))
            #expect(await index.hasDocument(fresh))
            #expect(await index.hasDocument(orphan) == false)
            for id in [kept, branchOnly, fresh] { await index.removeDocument(id) }
        }
    }

    // MARK: - Clear All Data

    @Test func clearAllDataLeavesNothingBehind() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        await harness.manager.initialize(storeURL: harness.storeURL)
        let manager = harness.manager
        let folder = manager.createFolder(name: "Reisen")
        let (chat, image) = seedChat(harness)
        _ = try #require(manager.editAndBranch(chat.orderedMessages[2], newContent: "Und Bregenz?"))
        let filed = manager.createConversation(folderId: folder.id)
        _ = manager.addMessage(to: filed, role: .user, content: "Abgelegt")
        let stray = harness.writeImage()
        harness.defaults.set("unfertig", forKey: ConversationManager.draftKey(for: chat.id))
        harness.defaults.set("auch unfertig", forKey: ConversationManager.draftKey(for: UUID()))
        harness.defaults.set("bleibt", forKey: "something.else")

        manager.clearAllData()

        #expect(manager.conversations.isEmpty)
        #expect(manager.folders.isEmpty)
        #expect(!harness.imageExists(image))
        #expect(!harness.imageExists(stray))
        // The folder itself stays: pictures attached later go into it.
        #expect(FileManager.default.fileExists(atPath: harness.images.path))
        #expect(harness.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("draft.") }.isEmpty)
        #expect(harness.defaults.string(forKey: "something.else") == "bleibt")
        #expect(manager.storageError == nil)
        #expect(manager.lastIssue == nil)

        // Nothing comes back at the next launch, branches included.
        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(next.manager.conversations.isEmpty)
        #expect(next.manager.folders.isEmpty)
        #expect(StoreFile.rowCount(of: "ZCONVERSATIONBRANCH", at: harness.storeURL) == 0)
        #expect(StoreUpgradeGuard.rowCounts(inStoreAt: harness.storeURL)
            == StoreUpgradeGuard.RowCounts(conversations: 0, messages: 0, folders: 0))

        // And the app is usable straight away.
        let fresh = next.manager.createConversation()
        _ = next.manager.addMessage(to: fresh, role: .user, content: "Neu anfangen")
        #expect(next.manager.conversations.count == 1)
    }

    // MARK: - Failures the user is told about

    @Test func aPictureThatCannotBeWrittenIsReported() async throws {
        let directory = ManagerHarness.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // A file where the images folder should be: nothing can be written
        // into it.
        let blocked = directory.appendingPathComponent("images")
        try Data("im Weg".utf8).write(to: blocked)
        let defaults = try #require(UserDefaults(suiteName: "aig.tests.blocked"))
        defaults.set(true, forKey: "didRemoveFolderLockKeychainItems")
        let manager = ConversationManager(imagesDirectory: blocked, defaults: defaults)
        await manager.initialize(inMemory: true)
        #expect(manager.lastIssue == nil)

        #expect(!manager.writeImageData(Data([1, 2, 3]), for: UUID()))
        let issue = try #require(manager.lastIssue)
        #expect(issue.kind == .fileNotWritten)
        #expect(issue.message == ConversationManager.message(for: .fileNotWritten))
        // A second failure of the same kind does not raise a second alert.
        #expect(!manager.writeImageData(Data([1, 2, 3]), for: UUID()))
        #expect(manager.lastIssue?.id == issue.id)
        manager.dismissIssue()
        #expect(manager.lastIssue == nil)
        // The sweep cannot list that "folder" either, and leaves it alone.
        manager.sweepOrphanedImages()
        #expect(FileManager.default.fileExists(atPath: blocked.path))
        defaults.removePersistentDomain(forName: "aig.tests.blocked")
    }

    @Test func everyKindOfFailureHasWordsForTheUser() {
        let kinds: [StorageIssue.Kind] = [
            .storeUnavailable, .saveFailed, .loadFailed, .fileNotWritten, .fileNotDeleted, .updateIncomplete
        ]
        for kind in kinds {
            let message = ConversationManager.message(for: kind)
            #expect(message.count > 20)
            #expect(!message.contains("\u{2014}") && !message.contains("\u{2013}"))
        }
    }

    // MARK: - The folder lock that is gone

    @Test func keychainItemsOfTheOldFolderLockAreRemovedOnce() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let folderKey = "folder_\(UUID().uuidString)"
        let otherKey = "aig-test-\(UUID().uuidString)"
        try #require(KeychainHelper.save(key: folderKey, value: "0f3a"))
        try #require(KeychainHelper.save(key: otherKey, value: "bleibt"))
        defer { KeychainHelper.delete(key: otherKey) }
        harness.defaults.removeObject(forKey: "didRemoveFolderLockKeychainItems")

        await harness.manager.initialize(inMemory: true)

        #expect(KeychainHelper.load(key: folderKey) == nil)
        #expect(KeychainHelper.load(key: otherKey) == "bleibt")
        #expect(harness.defaults.bool(forKey: "didRemoveFolderLockKeychainItems"))

        // Done once: a later item with such a name is nobody's leftover.
        try #require(KeychainHelper.save(key: folderKey, value: "0f3a"))
        defer { KeychainHelper.delete(key: folderKey) }
        let next = ConversationManager(imagesDirectory: harness.images, defaults: harness.defaults)
        await next.initialize(inMemory: true)
        #expect(KeychainHelper.load(key: folderKey) == "0f3a")
    }
}
