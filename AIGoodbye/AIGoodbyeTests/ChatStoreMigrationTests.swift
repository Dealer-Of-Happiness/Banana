//
//  ChatStoreMigrationTests.swift
//  AIGoodbyeTests
//
//  No user may lose a chat on the update to version 2 of the stored data.
//  A store written by the real 3.6.17 is opened by the new manager and
//  every value compared with what was put in; so are stores in the two
//  earlier released shapes, a shape nobody listed, and a store that cannot
//  be opened at all.
//

import Foundation
import SwiftData
import Testing
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct ChatStoreMigrationTests {

    private func date(_ value: Any?) -> Date? {
        (value as? Double).map { Date(timeIntervalSinceReferenceDate: $0) }
    }

    private func uuid(_ value: Any?) -> UUID? {
        (value as? String).flatMap(UUID.init(uuidString:))
    }

    /// Every folder, conversation and message of the manifest is in the
    /// manager's store with every value it was written with.
    private func expectManifest(_ manifest: ReleasedStore.Manifest, in manager: ConversationManager) throws {
        #expect(manager.folders.count == manifest.folders.count)
        for row in manifest.folders {
            let id = try #require(uuid(row["id"]))
            let folder = try #require(manager.folders.first { $0.id == id })
            #expect(folder.name == row["name"] as? String)
            #expect(folder.createdAt == date(row["createdAt"]))
        }

        #expect(manager.conversations.count == manifest.conversations.count)
        var messagesSeen = 0
        for row in manifest.conversations {
            let id = try #require(uuid(row["id"]))
            let conversation = try #require(manager.conversations.first { $0.id == id })
            #expect(conversation.title == row["title"] as? String)
            #expect(conversation.createdAt == date(row["createdAt"]))
            #expect(conversation.updatedAt == date(row["updatedAt"]))
            #expect(conversation.folderId == uuid(row["folderId"]))
            #expect(conversation.attachedImageIds.map(\.uuidString) == row["attachedImageIds"] as? [String])
            #expect(conversation.attachedDocumentIds.map(\.uuidString) == row["attachedDocumentIds"] as? [String])
            #expect(conversation.lastPreview == row["lastPreview"] as? String)
            #expect(conversation.messageCount == row["messageCount"] as? Int)
            // What version 2 adds starts out empty.
            #expect(conversation.isIncognito == false)
            #expect(conversation.branches.isEmpty)

            let expected = manifest.messages.filter { $0["conversation"] as? String == id.uuidString }
            #expect(conversation.messages.count == expected.count)
            for messageRow in expected {
                let messageId = try #require(uuid(messageRow["id"]))
                let message = try #require(conversation.messages.first { $0.id == messageId })
                #expect(message.role.rawValue == messageRow["role"] as? String)
                #expect(message.content == messageRow["content"] as? String)
                #expect(message.timestamp == date(messageRow["timestamp"]))
                #expect(message.isVoiceMessage == messageRow["isVoiceMessage"] as? Bool)
                #expect(message.attachmentType?.rawValue == messageRow["attachmentType"] as? String)
                #expect(message.attachmentId == uuid(messageRow["attachmentId"]))
                #expect(message.hiddenContext == messageRow["hiddenContext"] as? String)
                #expect(message.conversation === conversation)
                #expect(message.attachmentsData == nil)
                #expect(message.variantsData == nil)
                #expect(message.selectedVariantIndex == 0)
                #expect(message.sourcesData == nil)
                #expect(message.answeredBy == nil)
                #expect(message.modelName == nil)
                #expect(message.statsData == nil)
                messagesSeen += 1
            }
            // The order on screen is the order they were written in.
            let orderedIds = conversation.orderedMessages.map(\.id.uuidString)
            let expectedIds = expected
                .sorted { ($0["timestamp"] as? Double ?? 0) < ($1["timestamp"] as? Double ?? 0) }
                .compactMap { $0["id"] as? String }
            #expect(orderedIds == expectedIds)
        }
        #expect(messagesSeen == manifest.messages.count)
    }

    // MARK: - The store 3.6.17 wrote

    @Test func theManifestIsTheOneTheTestsExpect() throws {
        let manifest = try ReleasedStore.manifest()
        #expect(manifest.folders.count == 2)
        #expect(manifest.conversations.count == 5)
        #expect(manifest.messages.count == 17)
        #expect(manifest.folders.contains { $0["isLocked"] as? Bool == true && $0["password"] as? String == "s3cret-demo" })
        #expect(manifest.messages.contains { $0["attachmentType"] as? String == "image" })
        #expect(manifest.messages.contains { $0["attachmentType"] as? String == "document" })
    }

    @Test func aStoreWrittenBy3617OpensWithEveryRowAndFieldIntact() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        try ReleasedStore.copy(to: harness.storeURL)
        let manifest = try ReleasedStore.manifest()

        // Before: the 3.6.17 shape, straight from the file.
        #expect(StoreUpgradeGuard.rowCounts(inStoreAt: harness.storeURL)
            == StoreUpgradeGuard.RowCounts(conversations: 5, messages: 17, folders: 2))
        #expect(StoreFile.columns(of: "ZFOLDER", at: harness.storeURL).contains("ZPASSWORD"))
        #expect(StoreUpgradeGuard.tableExists("ZDOCUMENT", inStoreAt: harness.storeURL))

        await harness.manager.initialize(storeURL: harness.storeURL)

        #expect(harness.manager.storageError == nil)
        #expect(harness.manager.lastIssue == nil)
        #expect(harness.manager.isStoreLoaded)
        // Recognised as a released shape, not merely opened by inference.
        #expect(harness.manager.storeOpening == .migrationPlan)
        try expectManifest(manifest, in: harness.manager)

        // The check ran and agreed: marker written, copy removed.
        #expect(FileManager.default.fileExists(atPath: StoreUpgradeGuard.markerURL(for: harness.storeURL).path))
        #expect(!StoreUpgradeGuard.hasBackup(for: harness.storeURL))
    }

    @Test func oldMessagesReadTheirAttachmentsThroughTheNewAccessor() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        try ReleasedStore.copy(to: harness.storeURL)
        await harness.manager.initialize(storeURL: harness.storeURL)
        let messages = harness.manager.conversations.flatMap(\.messages)
        func message(_ suffix: String) throws -> Message {
            try #require(messages.first { $0.id.uuidString.hasSuffix(suffix) })
        }

        // An image, the old way: type and id.
        let picture = try message("000000001002").attachments
        #expect(picture == [MessageAttachment(
            id: UUID(uuidString: "F1000000-0000-4000-8000-000000009001")!, type: .image
        )])
        // A document, the old way: the type alone, the name in the text.
        let lease = try message("000000002000")
        #expect(lease.attachments.count == 1)
        #expect(lease.attachments.first?.type == .document)
        #expect(lease.attachments.first?.name == "Mietvertrag.pdf")
        #expect(lease.attachments.first?.fileId == nil)
        // A document that did carry an id.
        let plan = try message("000000005002").attachments
        #expect(plan.first?.fileId == UUID(uuidString: "F1000000-0000-4000-8000-000000009102"))
        #expect(plan.first?.name == "Plan.docx")
        // A voice message never had a file; plain messages have nothing.
        #expect(try message("000000003001").attachments.isEmpty)
        #expect(try message("000000001000").attachments.isEmpty)
    }

    @Test func theMigratedStoreHasTheNewShapeAndStaysIntactOnTheNextLaunch() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        try ReleasedStore.copy(to: harness.storeURL)
        let manifest = try ReleasedStore.manifest()
        await harness.manager.initialize(storeURL: harness.storeURL)

        // What version 2 removes is gone from the file, what it adds is there.
        let folderColumns = StoreFile.columns(of: "ZFOLDER", at: harness.storeURL)
        #expect(!folderColumns.contains("ZPASSWORD"))
        #expect(!folderColumns.contains("ZISLOCKED"))
        #expect(folderColumns.contains("ZNAME"))
        #expect(!StoreUpgradeGuard.tableExists("ZDOCUMENT", inStoreAt: harness.storeURL))
        #expect(!StoreUpgradeGuard.tableExists("ZANALYZEDIMAGE", inStoreAt: harness.storeURL))
        #expect(StoreUpgradeGuard.tableExists("ZCONVERSATIONBRANCH", inStoreAt: harness.storeURL))
        #expect(StoreFile.columns(of: "ZMESSAGE", at: harness.storeURL).contains("ZATTACHMENTSDATA"))
        #expect(StoreFile.columns(of: "ZCONVERSATION", at: harness.storeURL).contains("ZISINCOGNITO"))

        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(next.manager.storageError == nil)
        #expect(next.manager.lastIssue == nil)
        #expect(next.manager.storeOpening == .migrationPlan)
        try expectManifest(manifest, in: next.manager)
    }

    @Test func theNewFeaturesWorkOnMigratedChatsAndSurviveARelaunch() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        try ReleasedStore.copy(to: harness.storeURL)
        await harness.manager.initialize(storeURL: harness.storeURL)
        let manager = harness.manager
        let lease = try #require(manager.conversations.first { $0.title == "Mietvertrag" })
        let ordered = lease.orderedMessages
        #expect(ordered.count == 4)
        // Taken now: the edit below archives these two messages, and a
        // deleted model must not be read afterwards.
        let archivedIds = [ordered[2].id, ordered[3].id]

        // Regenerate the last answer of a 3.6.17 chat.
        manager.addVariant(to: ordered[3], text: "Der Vermieter ist Jonas von Halden.", modelName: "Qwen3.5 2B")
        // Edit its second question: the old question and its answer are kept.
        let edited = try #require(manager.editAndBranch(ordered[2], newContent: "Wer ist die Mieterin?"))
        manager.setIncognito(true, for: lease)
        let image = harness.writeImage()
        _ = manager.addMessage(
            to: lease, role: .assistant, content: "Mara Lindqvist.",
            attachments: [MessageAttachment(id: image, type: .image, name: "Foto")],
            modelName: "Qwen3.5 2B", answeredBy: "document-facts",
            sources: [SourceReference(kind: .document, title: "Mietvertrag.pdf", quote: "Mara Lindqvist, Lindau")],
            stats: GenerationStats(duration: 1.5, rate: 22, unit: .tokens, count: 33)
        )
        #expect(manager.storageError == nil)

        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        let reopened = try #require(next.manager.conversations.first { $0.title == "Mietvertrag" })
        #expect(reopened.isIncognito)
        let messages = reopened.orderedMessages
        #expect(messages.map(\.content) == [
            "[Mietvertrag.pdf] Fasse die wichtigsten Punkte zusammen",
            "## Zusammenfassung\n- Kaltmiete: 900 Euro\n- Ort: Lindau",
            "Wer ist die Mieterin?",
            "Mara Lindqvist."
        ])
        #expect(messages[2].id == edited.id)
        #expect(messages[3].attachments == [MessageAttachment(id: image, type: .image, name: "Foto")])
        #expect(messages[3].answeredBy == "document-facts")
        #expect(messages[3].sources.first?.quote == "Mara Lindqvist, Lindau")
        #expect(messages[3].generationStats?.tokensPerSecond == 22)
        #expect(reopened.attachedImageIds.contains(image))

        // The archived tail: the old question and its answer, both versions.
        let branches = next.manager.branches(at: messages[2])
        #expect(branches.count == 1)
        let archived = try #require(branches.first).messages
        #expect(archived.map(\.content) == ["Wer ist der Vermieter?", "Der Vermieter ist Jonas von Halden."])
        let variants = StoredJSON.list(AnswerVariant.self, from: archived[1].variantsData)
        #expect(variants.map(\.text) == ["Jonas von Halden.", "Der Vermieter ist Jonas von Halden."])

        // And back again: the 3.6.17 messages return with their own ids.
        let restored = next.manager.switchBranch(to: branches[0])
        #expect(restored.map(\.id) == archivedIds)
        #expect(reopened.orderedMessages.map(\.content).suffix(2) == [
            "Wer ist der Vermieter?", "Der Vermieter ist Jonas von Halden."
        ])
    }

    // MARK: - The earlier released shapes

    /// A store in the 1.0 shape (no hidden context, no list summary), made
    /// the unversioned way every release before 4.0 opened its store.
    @Test func aStoreInTheFirstReleasedShapeMigrates() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let conversationId = UUID()
        let imageId = UUID()
        try autoreleasepool {
            let schema = Schema(ChatSchemaV1.models)
            let container = try ModelContainer(
                for: schema, configurations: [ModelConfiguration(schema: schema, url: harness.storeURL, cloudKitDatabase: .none)]
            )
            let context = ModelContext(container)
            let conversation = ChatSchemaV1.Conversation(id: conversationId, title: "Erste Version")
            conversation.attachedImageIds = [imageId]
            context.insert(conversation)
            let question = ChatSchemaV1.Message(
                role: .user, content: "Was ist das?", attachmentType: .image, attachmentId: imageId
            )
            question.conversation = conversation
            context.insert(question)
            let answer = ChatSchemaV1.Message(role: .assistant, content: "Ein Igel.")
            answer.timestamp = question.timestamp.addingTimeInterval(1)
            answer.conversation = conversation
            context.insert(answer)
            context.insert(ChatSchemaV1.Folder(name: "Alt", isLocked: true, password: "geheim"))
            try context.save()
        }
        // A store as an app leaves it, with its -wal and -shm files beside
        // it: the copy and its count include what is in them.
        #expect(StoreUpgradeGuard.prepare(store: harness.storeURL)
            == .backedUp(StoreUpgradeGuard.RowCounts(conversations: 1, messages: 2, folders: 1)))

        await harness.manager.initialize(storeURL: harness.storeURL)
        #expect(harness.manager.storageError == nil)
        #expect(harness.manager.lastIssue == nil)
        #expect(harness.manager.storeOpening == .migrationPlan)
        #expect(harness.manager.folders.map(\.name) == ["Alt"])
        let conversation = try #require(harness.manager.conversations.first)
        #expect(conversation.id == conversationId)
        #expect(conversation.title == "Erste Version")
        #expect(conversation.attachedImageIds == [imageId])
        #expect(conversation.orderedMessages.map(\.content) == ["Was ist das?", "Ein Igel."])
        #expect(conversation.orderedMessages.first?.attachments == [MessageAttachment(id: imageId, type: .image)])
        #expect(conversation.orderedMessages.first?.hiddenContext == nil)
        // The list summary did not exist yet: it fills in on first use.
        #expect(conversation.previewText == "Ein Igel.")
        #expect(conversation.messageCount == 2)
        // Counted, agreed, and the copy is gone.
        #expect(!StoreUpgradeGuard.hasBackup(for: harness.storeURL))
        #expect(FileManager.default.fileExists(atPath: StoreUpgradeGuard.markerURL(for: harness.storeURL).path))
    }

    /// The 3.0 shape: with hidden context, without the list summary.
    @Test func aStoreInThe30ShapeMigrates() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        try autoreleasepool {
            let schema = Schema(ChatSchemaV1_1.models)
            let container = try ModelContainer(
                for: schema, configurations: [ModelConfiguration(schema: schema, url: harness.storeURL, cloudKitDatabase: .none)]
            )
            let context = ModelContext(container)
            let conversation = ChatSchemaV1_1.Conversation(title: "Dokument")
            context.insert(conversation)
            let question = ChatSchemaV1_1.Message(
                role: .user, content: "[Plan.pdf] Was steht drin?", attachmentType: .document,
                hiddenContext: "Plan: Konstanz, dann Bregenz."
            )
            question.conversation = conversation
            context.insert(question)
            try context.save()
        }

        await harness.manager.initialize(storeURL: harness.storeURL)
        #expect(harness.manager.storageError == nil)
        #expect(harness.manager.storeOpening == .migrationPlan)
        let message = try #require(harness.manager.conversations.first?.messages.first)
        #expect(message.content == "[Plan.pdf] Was steht drin?")
        #expect(message.hiddenContext == "Plan: Konstanz, dann Bregenz.")
        #expect(message.modelFacingContent == "Plan: Konstanz, dann Bregenz.")
        #expect(message.attachments.first?.name == "Plan.pdf")
    }

    // MARK: - A shape nobody listed

    /// A store whose schema matches no release (here: one extra column).
    /// The plan refuses it; the manager must still open it, by inference,
    /// with nothing lost, and the launch after that goes through the plan.
    enum Unlisted {
        @Model
        final class Conversation {
            @Attribute(.unique) var id: UUID
            var title: String
            var createdAt: Date
            var updatedAt: Date
            var folderId: UUID?
            @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
            var messages: [Message] = []
            var attachedDocumentIds: [UUID] = []
            var attachedImageIds: [UUID] = []
            var somethingNobodyListed: String?

            init(title: String) {
                id = UUID()
                self.title = title
                createdAt = Date()
                updatedAt = Date()
            }
        }

        @Model
        final class Message {
            @Attribute(.unique) var id: UUID
            var role: MessageRole
            var content: String
            var timestamp: Date
            var isVoiceMessage: Bool
            var attachmentType: AttachmentType?
            var attachmentId: UUID?
            var conversation: Conversation?

            init(content: String) {
                id = UUID()
                role = .user
                self.content = content
                timestamp = Date()
                isVoiceMessage = false
            }
        }
    }

    @Test func aStoreInAnUnlistedShapeStillOpensByInference() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        try autoreleasepool {
            let schema = Schema([Unlisted.Conversation.self, Unlisted.Message.self, ChatSchemaV1.Folder.self])
            let container = try ModelContainer(
                for: schema, configurations: [ModelConfiguration(schema: schema, url: harness.storeURL, cloudKitDatabase: .none)]
            )
            let context = ModelContext(container)
            let conversation = Unlisted.Conversation(title: "Unbekannte Form")
            conversation.somethingNobodyListed = "x"
            context.insert(conversation)
            let message = Unlisted.Message(content: "Hallo aus Konstanz")
            message.conversation = conversation
            context.insert(message)
            context.insert(ChatSchemaV1.Folder(name: "Ordner"))
            try context.save()
        }

        await harness.manager.initialize(storeURL: harness.storeURL)
        #expect(harness.manager.storageError == nil)
        #expect(harness.manager.lastIssue == nil)
        #expect(harness.manager.storeOpening == .inferred)
        #expect(harness.manager.conversations.map(\.title) == ["Unbekannte Form"])
        #expect(harness.manager.conversations.first?.messages.map(\.content) == ["Hallo aus Konstanz"])
        #expect(harness.manager.folders.map(\.name) == ["Ordner"])
        #expect(!StoreUpgradeGuard.hasBackup(for: harness.storeURL))

        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(next.manager.storageError == nil)
        #expect(next.manager.storeOpening == .migrationPlan)
        #expect(next.manager.conversations.first?.messages.map(\.content) == ["Hallo aus Konstanz"])
    }

    // MARK: - A new install, and a store written by version 2

    @Test func aNewInstallCreatesAVersion2StoreAndNeedsNoCheckAgain() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        #expect(StoreUpgradeGuard.prepare(store: harness.storeURL) == .newStore)
        await harness.manager.initialize(storeURL: harness.storeURL)
        #expect(harness.manager.storageError == nil)
        #expect(harness.manager.storeOpening == .migrationPlan)
        let chat = harness.manager.createConversation()
        _ = harness.manager.addMessage(to: chat, role: .user, content: "Hallo")

        #expect(StoreUpgradeGuard.prepare(store: harness.storeURL) == .notNeeded)
        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(next.manager.conversations.first?.messages.map(\.content) == ["Hallo"])
        #expect(!StoreUpgradeGuard.hasBackup(for: harness.storeURL))
    }

    @Test func aVersion2StoreWithoutItsMarkerIsNotCopiedAgain() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        await harness.manager.initialize(storeURL: harness.storeURL)
        _ = harness.manager.createConversation(title: "Bleibt")
        try FileManager.default.removeItem(at: StoreUpgradeGuard.markerURL(for: harness.storeURL))

        #expect(StoreUpgradeGuard.prepare(store: harness.storeURL) == .notNeeded)
        #expect(!StoreUpgradeGuard.hasBackup(for: harness.storeURL))
        #expect(FileManager.default.fileExists(atPath: StoreUpgradeGuard.markerURL(for: harness.storeURL).path))
    }

    // MARK: - The safety net

    @Test func theStoreIsCopiedAsideUntilTheCountsAgree() throws {
        let directory = ManagerHarness.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("default.store")
        try ReleasedStore.copy(to: store)
        let counts = StoreUpgradeGuard.RowCounts(conversations: 5, messages: 17, folders: 2)

        #expect(StoreUpgradeGuard.prepare(store: store) == .backedUp(counts))
        #expect(StoreUpgradeGuard.hasBackup(for: store))
        #expect(StoreUpgradeGuard.rowCounts(inStoreAt: StoreUpgradeGuard.backupStoreURL(for: store)) == counts)

        // A row short: the copy stays and nothing is marked.
        var short = counts
        short.messages = 16
        #expect(!StoreUpgradeGuard.finish(store: store, expected: counts, actual: short))
        #expect(StoreUpgradeGuard.hasBackup(for: store))
        #expect(!FileManager.default.fileExists(atPath: StoreUpgradeGuard.markerURL(for: store).path))

        // The untouched copy is never replaced by a later state of the store.
        #expect(StoreFile.execute("DELETE FROM ZMESSAGE", at: store))
        #expect(StoreUpgradeGuard.prepare(store: store) == .backedUp(counts))

        #expect(StoreUpgradeGuard.finish(store: store, expected: counts, actual: counts))
        #expect(!StoreUpgradeGuard.hasBackup(for: store))
        #expect(StoreUpgradeGuard.prepare(store: store) == .notNeeded)
    }

    /// Rows missing after the migration (simulated: the copy made "before"
    /// holds one message more than the store being migrated).
    @Test func missingRowsAfterTheMigrationAreReportedAndTheCopyIsKept() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        try ReleasedStore.copy(to: harness.storeURL)
        #expect(StoreUpgradeGuard.prepare(store: harness.storeURL)
            == .backedUp(StoreUpgradeGuard.RowCounts(conversations: 5, messages: 17, folders: 2)))
        #expect(StoreFile.execute(
            "DELETE FROM ZMESSAGE WHERE Z_PK = (SELECT MAX(Z_PK) FROM ZMESSAGE)", at: harness.storeURL
        ))

        await harness.manager.initialize(storeURL: harness.storeURL)
        // The app runs on what is there, says so, and keeps the copy.
        #expect(harness.manager.isStoreLoaded)
        #expect(harness.manager.conversations.count == 5)
        #expect(harness.manager.lastIssue?.kind == .updateIncomplete)
        #expect(harness.manager.lastIssue?.message.isEmpty == false)
        #expect(StoreUpgradeGuard.hasBackup(for: harness.storeURL))
        #expect(StoreUpgradeGuard.rowCounts(inStoreAt: StoreUpgradeGuard.backupStoreURL(for: harness.storeURL))?
            .messages == 17)
        harness.manager.dismissIssue()
        #expect(harness.manager.lastIssue == nil)

        // Still reported at the next launch, until someone has dealt with it.
        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(next.manager.lastIssue?.kind == .updateIncomplete)

        // "Delete everything" means the copy too.
        next.manager.clearAllData()
        #expect(!StoreUpgradeGuard.hasBackup(for: harness.storeURL))
    }

    // MARK: - A store that cannot be opened

    @Test func aStoreThatCannotBeOpenedIsLeftAloneAndSoAreTheAttachments() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let garbage = Data("this is not a database".utf8)
        try garbage.write(to: harness.storeURL)
        let image = harness.writeImage()
        harness.manager.dismissIssue()

        await harness.manager.initialize(storeURL: harness.storeURL)
        #expect(harness.manager.storageError != nil)
        #expect(harness.manager.lastIssue?.kind == .storeUnavailable)
        #expect(!harness.manager.isStoreLoaded)
        #expect(harness.manager.conversations.isEmpty)

        // With no store there is no telling what is referenced: the launch
        // sweeps must not take "no conversations" for "no references".
        harness.manager.sweepOrphanedImages()
        #expect(harness.imageExists(image))
        #expect(harness.manager.documentIdsInUse() == nil)
        #expect(harness.manager.sweepOrphanedDocuments() == nil)
        harness.manager.sweepEmptyConversations()

        // And the file itself is exactly as it was, for a later version to open.
        #expect(try Data(contentsOf: harness.storeURL) == garbage)
    }
}
