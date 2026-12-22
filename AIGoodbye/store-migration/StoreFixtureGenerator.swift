//
//  StoreFixtureGenerator.swift
//  AIGoodbyeTests (3.6.17 tree only, never committed)
//
//  Writes a real SwiftData store with the 3.6.17 models, opened exactly the
//  way 3.6.17's ConversationManager opens it (unversioned Schema of the five
//  models), plus a manifest of every value put in. The 4.0 migration test
//  opens a copy of this store and checks every value against the manifest.
//

import Foundation
import SwiftData
import Testing
@testable import AIGoodbye

struct StoreFixtureGenerator {

    private func uuid(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "F1000000-0000-4000-8000-%012d", n))!
    }

    private func date(_ offset: Double) -> Date {
        // 2026-11-01 12:00:00 UTC plus an offset in seconds.
        Date(timeIntervalSince1970: 1_793_534_400 + offset)
    }

    @Test @MainActor func writeFixture() throws {
        let fm = FileManager.default
        var directory = URL(fileURLWithPath: "/tmp/aig/wt2-fixture", isDirectory: true)
        do {
            try? fm.removeItem(at: directory)
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            directory = fm.temporaryDirectory.appendingPathComponent("wt2-fixture", isDirectory: true)
            try? fm.removeItem(at: directory)
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let storeURL = directory.appendingPathComponent("store-3.6.17.store")

        // The same call 3.6.17 makes, with a file URL instead of the default.
        let schema = Schema([
            Conversation.self,
            Message.self,
            Folder.self,
            Document.self,
            AnalyzedImage.self
        ])
        let configuration = ModelConfiguration(schema: schema, url: storeURL, allowsSave: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        var manifest: [String: Any] = [:]
        var folderRows: [[String: Any]] = []
        var conversationRows: [[String: Any]] = []
        var messageRows: [[String: Any]] = []

        // Folders: a plain one, and one with the lock flag and a password.
        let travel = Folder(id: uuid(1), name: "Reisen nach Lindau")
        travel.createdAt = date(-9000)
        let locked = Folder(id: uuid(2), name: "Privat 🔒", isLocked: true, password: "s3cret-demo")
        locked.createdAt = date(-8000)
        for folder in [travel, locked] {
            context.insert(folder)
            folderRows.append([
                "id": folder.id.uuidString,
                "name": folder.name,
                "createdAt": folder.createdAt.timeIntervalSinceReferenceDate,
                "isLocked": folder.isLocked,
                "password": folder.password ?? NSNull()
            ])
        }

        struct Turn {
            var role: MessageRole
            var content: String
            var voice = false
            var type: AttachmentType?
            var attachment: UUID?
            var hidden: String?
        }

        func add(
            _ n: Int, title: String, folder: Folder?, images: [UUID], documents: [UUID], turns: [Turn]
        ) {
            let conversation = Conversation(id: uuid(100 + n), title: title, folderId: folder?.id)
            conversation.createdAt = date(Double(n) * 1000)
            conversation.updatedAt = date(Double(n) * 1000 + 500)
            conversation.attachedImageIds = images
            conversation.attachedDocumentIds = documents
            context.insert(conversation)
            for (index, turn) in turns.enumerated() {
                let message = Message(
                    id: uuid(n * 1000 + index),
                    role: turn.role,
                    content: turn.content,
                    isVoiceMessage: turn.voice,
                    attachmentType: turn.type,
                    attachmentId: turn.attachment,
                    hiddenContext: turn.hidden
                )
                message.timestamp = date(Double(n) * 1000 + Double(index) * 7)
                message.conversation = conversation
                conversation.messages.append(message)
                messageRows.append([
                    "id": message.id.uuidString,
                    "conversation": conversation.id.uuidString,
                    "role": turn.role.rawValue,
                    "content": turn.content,
                    "timestamp": message.timestamp.timeIntervalSinceReferenceDate,
                    "isVoiceMessage": turn.voice,
                    "attachmentType": turn.type?.rawValue ?? NSNull(),
                    "attachmentId": turn.attachment?.uuidString ?? NSNull(),
                    "hiddenContext": turn.hidden ?? NSNull()
                ])
            }
            conversation.refreshListSummary()
            conversationRows.append([
                "id": conversation.id.uuidString,
                "title": conversation.title,
                "createdAt": conversation.createdAt.timeIntervalSinceReferenceDate,
                "updatedAt": conversation.updatedAt.timeIntervalSinceReferenceDate,
                "folderId": folder?.id.uuidString ?? NSNull(),
                "attachedImageIds": images.map(\.uuidString),
                "attachedDocumentIds": documents.map(\.uuidString),
                "lastPreview": conversation.lastPreview,
                "messageCount": conversation.messageCount
            ])
        }

        let longAnswer = (1...400).map { "Zeile \($0): Der Bodensee liegt zwischen Lindau, Bregenz und Konstanz." }
            .joined(separator: "\n")

        add(1, title: "Sonntagsbraten planen", folder: nil, images: [uuid(9001), uuid(9002)], documents: [], turns: [
            Turn(role: .user, content: "Was koche ich am Sonntag für sechs Leute?"),
            Turn(role: .assistant, content: "**Vorschlag**\n\n1. Braten\n2. Knödel\n3. Rotkohl"),
            Turn(role: .user, content: "Und was ist das hier?", type: .image, attachment: uuid(9001)),
            Turn(role: .assistant, content: "Das ist ein Foto von einem Wochenmarkt."),
            Turn(role: .user, content: "Noch ein Bild", type: .image, attachment: uuid(9002)),
            Turn(role: .assistant, content: longAnswer)
        ])
        add(2, title: "Mietvertrag", folder: travel, images: [], documents: [uuid(9101)], turns: [
            Turn(role: .user, content: "[Mietvertrag.pdf] Fasse die wichtigsten Punkte zusammen",
                 type: .document, attachment: nil,
                 hidden: "Mietvertrag zwischen Jonas von Halden und Mara Lindqvist, Lindau.\nKaltmiete 900 Euro."),
            Turn(role: .assistant, content: "## Zusammenfassung\n- Kaltmiete: 900 Euro\n- Ort: Lindau"),
            Turn(role: .user, content: "Wer ist der Vermieter?"),
            Turn(role: .assistant, content: "Jonas von Halden.")
        ])
        add(3, title: "Gesprochen", folder: locked, images: [], documents: [], turns: [
            Turn(role: .system, content: "Du bist ein hilfreicher Assistent."),
            Turn(role: .user, content: "Wie wird das Wetter in Bregenz?", voice: true, type: .voice, attachment: uuid(9201)),
            Turn(role: .assistant, content: "Das kann ich offline nicht wissen.", voice: true)
        ])
        add(4, title: "New Chat", folder: nil, images: [], documents: [], turns: [])
        add(5, title: "大阪で一日 🍜", folder: travel, images: [uuid(9003)], documents: [uuid(9102), uuid(9103)], turns: [
            Turn(role: .user, content: "大阪で一日だけ過ごすなら、おすすめの回り方は？ 🏯"),
            Turn(role: .assistant, content: "一日なら、エリアを絞るのがコツです。\n\n**午前 - 大阪城**"),
            Turn(role: .user, content: "[Plan.docx] ", type: .document, attachment: uuid(9102), hidden: "Plan: Konstanz, dann Bregenz."),
            Turn(role: .assistant, content: "Ελληνικά, українська, 한국어, 繁體中文: \"quotes\" 'single' \\ backslash \t tab")
        ])

        // The two models 3.6.17 declares but never creates: one row each, so
        // dropping their tables is exercised with data in them.
        let document = Document(id: uuid(7001), name: "Alt.pdf", type: .pdf, size: 1234)
        document.chunks = ["eins", "zwei"]
        context.insert(document)
        let image = AnalyzedImage(id: uuid(7002), imagePath: "images/alt.jpg")
        image.analysisResult = "Ein Igel."
        context.insert(image)

        try context.save()

        manifest["folders"] = folderRows
        manifest["conversations"] = conversationRows
        manifest["messages"] = messageRows
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: directory.appendingPathComponent("manifest-3.6.17.json"))

        print("FIXTURE_DIR \(directory.path)")
        #expect(fm.fileExists(atPath: storeURL.path))
    }
}
