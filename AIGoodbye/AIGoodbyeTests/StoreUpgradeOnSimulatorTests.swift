//
//  StoreUpgradeOnSimulatorTests.swift
//  AIGoodbyeTests
//
//  The update, for real: the app's own store, at its real location, filled
//  by the 3.6.17 build and then opened by this build installed over it.
//
//  Skipped in an ordinary test run. To run it (docs/store-migration has the
//  two files to add to a 3.6.17 checkout and the exact commands):
//    1. build 3.6.17, install it on a simulator, run its SeedRealStore
//       test; that writes a manifest of what it stored;
//    2. install this build over it and launch the app once;
//    3. run this test with TEST_RUNNER_AIG_UPGRADE_MANIFEST=<manifest path>.
//  It then checks every seeded chat, message and folder in the migrated
//  store, that the picture and the document they refer to survived the
//  launch sweeps, and that the old folder lock's Keychain item is gone.
//

import Foundation
import SwiftData
import Testing
@testable import AIGoodbye

@MainActor
struct StoreUpgradeOnSimulatorTests {

    nonisolated private static var manifestPath: String? {
        ProcessInfo.processInfo.environment["AIG_UPGRADE_MANIFEST"]
    }

    @Test(.enabled(if: StoreUpgradeOnSimulatorTests.manifestPath != nil))
    func theAppsOwnStoreCameThroughTheUpdate() async throws {
        let path = try #require(Self.manifestPath)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let folders = try #require(manifest["folders"] as? [[String: Any]])
        let conversations = try #require(manifest["conversations"] as? [[String: Any]])
        let messages = try #require(manifest["messages"] as? [[String: Any]])
        func uuid(_ value: Any?) -> UUID? { (value as? String).flatMap(UUID.init(uuidString:)) }
        func date(_ value: Any?) -> Date? { (value as? Double).map { Date(timeIntervalSinceReferenceDate: $0) } }

        // The app's store, where the app keeps it.
        let manager = ConversationManager()
        await manager.initialize()
        #expect(manager.storageError == nil)
        #expect(manager.lastIssue == nil)
        #expect(manager.isStoreLoaded)
        let store = try #require(manager.modelContainer?.configurations.first?.url)
        #expect(FileManager.default.fileExists(atPath: StoreUpgradeGuard.markerURL(for: store).path))
        #expect(!StoreUpgradeGuard.hasBackup(for: store))
        #expect(StoreUpgradeGuard.tableExists("ZCONVERSATIONBRANCH", inStoreAt: store))
        #expect(!StoreUpgradeGuard.tableExists("ZDOCUMENT", inStoreAt: store))

        for row in folders {
            let folder = try #require(manager.folders.first { $0.id == uuid(row["id"]) })
            #expect(folder.name == row["name"] as? String)
            #expect(folder.createdAt == date(row["createdAt"]))
        }
        var checkedMessages = 0
        for row in conversations {
            let id = try #require(uuid(row["id"]))
            let conversation = try #require(manager.conversations.first { $0.id == id })
            #expect(conversation.title == row["title"] as? String)
            #expect(conversation.createdAt == date(row["createdAt"]))
            #expect(conversation.folderId == uuid(row["folderId"]))
            #expect(conversation.attachedImageIds.map(\.uuidString) == row["attachedImageIds"] as? [String])
            #expect(conversation.attachedDocumentIds.map(\.uuidString) == row["attachedDocumentIds"] as? [String])
            #expect(conversation.messages.count == row["messageCount"] as? Int)
            #expect(conversation.messageCount == row["messageCount"] as? Int)
            for messageRow in messages where messageRow["conversation"] as? String == id.uuidString {
                let message = try #require(conversation.messages.first { $0.id == uuid(messageRow["id"]) })
                #expect(message.role.rawValue == messageRow["role"] as? String)
                #expect(message.content == messageRow["content"] as? String)
                #expect(message.timestamp == date(messageRow["timestamp"]))
                #expect(message.isVoiceMessage == messageRow["isVoiceMessage"] as? Bool)
                #expect(message.attachmentType?.rawValue == messageRow["attachmentType"] as? String)
                #expect(message.attachmentId == uuid(messageRow["attachmentId"]))
                #expect(message.hiddenContext == messageRow["hiddenContext"] as? String)
                checkedMessages += 1
            }
        }
        #expect(checkedMessages == messages.count)

        // The files the chats refer to are still there after the launch
        // sweeps of the new build.
        let imageId = try #require(uuid(manifest["imageId"]))
        #expect(FileManager.default.fileExists(atPath: ConversationManager.imagePath(for: imageId).path))
        let picture = try #require(manager.conversations.flatMap(\.messages).first { $0.attachmentId == imageId })
        #expect(picture.attachments == [MessageAttachment(id: imageId, type: .image)])
        let documentId = try #require(uuid(manifest["documentId"]))
        #expect(await DocumentIndex.shared.hasDocument(documentId))
        #expect(await DocumentIndex.shared.fullText(for: documentId)?.contains("Kaltmiete 900 Euro") == true)

        // The Keychain item 3.6.17's folder lock wrote is gone.
        let keychainKey = try #require(manifest["lockedFolderKeychainKey"] as? String)
        #expect(KeychainHelper.load(key: keychainKey) == nil)
    }
}
