//
//  SeedRealStore.swift
//  AIGoodbyeTests (3.6.17 tree only, never committed)
//
//  Runs inside the 3.6.17 app on the simulator and fills the app's REAL
//  store (default location) through 3.6.17's own ConversationManager:
//  chats with a real picture file and a real stored document, a folder,
//  and a folder locked through the old lock API (Keychain item included).
//  Writes what it stored to /tmp/aig/wt2-sim/manifest.json, for the check
//  that runs after the 4.0 build is installed over this one.
//

import Foundation
import SwiftData
import Testing
import UIKit
@testable import AIGoodbye

struct SeedRealStore {

    @Test @MainActor func seed() async throws {
        let manager = ConversationManager()
        await manager.initialize()
        #expect(manager.storageError == nil)

        var manifest: [String: Any] = [:]
        var folderRows: [[String: Any]] = []
        var conversationRows: [[String: Any]] = []
        var messageRows: [[String: Any]] = []

        func record(_ conversation: Conversation) {
            conversationRows.append([
                "id": conversation.id.uuidString,
                "title": conversation.title,
                "createdAt": conversation.createdAt.timeIntervalSinceReferenceDate,
                "folderId": conversation.folderId?.uuidString ?? NSNull(),
                "attachedImageIds": conversation.attachedImageIds.map(\.uuidString),
                "attachedDocumentIds": conversation.attachedDocumentIds.map(\.uuidString),
                "messageCount": conversation.messages.count
            ])
            for message in conversation.messages {
                messageRows.append([
                    "id": message.id.uuidString,
                    "conversation": conversation.id.uuidString,
                    "role": message.role.rawValue,
                    "content": message.content,
                    "timestamp": message.timestamp.timeIntervalSinceReferenceDate,
                    "isVoiceMessage": message.isVoiceMessage,
                    "attachmentType": message.attachmentType?.rawValue ?? NSNull(),
                    "attachmentId": message.attachmentId?.uuidString ?? NSNull(),
                    "hiddenContext": message.hiddenContext ?? NSNull()
                ])
            }
        }

        // Folders: a plain one, and one locked the way 3.6.17 could lock.
        let travel = manager.createFolder(name: "Bodensee-Reisen")
        let locked = manager.createFolder(name: "Privat (gesperrt)")
        #expect(manager.lockFolder(locked, password: "s3cret-demo"))
        locked.password = "klartext-demo"
        manager.renameFolder(locked, to: "Privat (gesperrt)")
        #expect(KeychainHelper.load(key: "folder_\(locked.id.uuidString)") != nil)
        for folder in [travel, locked] {
            folderRows.append([
                "id": folder.id.uuidString,
                "name": folder.name,
                "createdAt": folder.createdAt.timeIntervalSinceReferenceDate,
                "isLocked": folder.isLocked,
                "password": folder.password ?? NSNull()
            ])
        }

        // A chat with a real picture on disk, the way ChatViewModel saves one.
        let pictureChat = manager.createConversation()
        let imageId = UUID()
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let image = renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        try #require(image.jpegData(compressionQuality: 0.8)).write(to: ConversationManager.imagePath(for: imageId))
        _ = manager.addMessage(
            to: pictureChat, role: .user, content: "Was zeigt dieses Bild vom Hafen in Lindau?",
            attachmentType: .image, attachmentId: imageId
        )
        pictureChat.attachedImageIds.append(imageId)
        manager.updateConversation(pictureChat)
        _ = manager.addMessage(to: pictureChat, role: .assistant, content: "Eine **türkise Fläche**, vermutlich Wasser.")
        record(pictureChat)

        // A chat with a real stored document, filed in the locked folder.
        let documentChat = manager.createConversation(folderId: locked.id)
        let text = "Mietvertrag zwischen Jonas von Halden und Mara Lindqvist, Lindau.\nKaltmiete 900 Euro."
        let documentId = try await DocumentIndex.shared.store(name: "Mietvertrag.pdf", fullText: text)
        documentChat.attachedDocumentIds.append(documentId)
        manager.updateConversation(documentChat)
        _ = manager.addMessage(
            to: documentChat, role: .user, content: "[Mietvertrag.pdf] Wie hoch ist die Kaltmiete?",
            attachmentType: .document, hiddenContext: text + "\n\nWie hoch ist die Kaltmiete?"
        )
        _ = manager.addMessage(to: documentChat, role: .assistant, content: "900 Euro.")
        record(documentChat)

        // A voice chat in the plain folder.
        let voiceChat = manager.createConversation(folderId: travel.id)
        _ = manager.addMessage(to: voiceChat, role: .user, content: "Wie komme ich von Konstanz nach Bregenz?", isVoice: true)
        _ = manager.addMessage(to: voiceChat, role: .assistant, content: "Mit dem Schiff über den See. 🚢")
        manager.renameConversation(voiceChat, to: "Über den See")
        record(voiceChat)

        manifest["folders"] = folderRows
        manifest["conversations"] = conversationRows
        manifest["messages"] = messageRows
        manifest["imageId"] = imageId.uuidString
        manifest["documentId"] = documentId.uuidString
        manifest["lockedFolderKeychainKey"] = "folder_\(locked.id.uuidString)"
        let directory = URL(fileURLWithPath: "/tmp/aig/wt2-sim", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: directory.appendingPathComponent("manifest.json"))
        print("SEEDED \(conversationRows.count) conversations, \(messageRows.count) messages")
    }
}
