//
//  PrivateChatBackupTests.swift
//  AIGoodbyeTests
//
//  A private chat is deleted the moment it is left. So it must not be in
//  a backup made while it is open (a file the user keeps for years and
//  restores on other devices), not in the safety copy a restore makes,
//  and never in the folder iCloud sync writes to; and none of these may
//  take a private chat away from the device behind the user's back.
//
//  Each test builds its devices on temporary folders (DeviceHarness).
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct PrivateChatBackupTests {

    private static let passphrase = "Hafen mit Löwe 1856"

    /// Runs `body` with fresh devices and removes them afterwards.
    private func withDevices(_ count: Int, _ body: ([DeviceHarness]) async throws -> Void) async rethrows {
        var devices: [DeviceHarness] = []
        for _ in 0..<count { devices.append(await DeviceHarness()) }
        defer { devices.forEach { $0.cleanUp() } }
        try await body(devices)
    }

    /// A private chat as it is while open: a question with a picture and
    /// a document of its own, an answer, and a draft being typed.
    private func openPrivateChat(on device: DeviceHarness) async throws -> (chat: Conversation, picture: UUID, document: UUID) {
        let picture = device.writePicture()
        let document = try await device.index.store(
            name: "Arztbrief.pdf", fullText: "Befund für Mara Lindqvist, Konstanz. Nur für mich.")
        let chat = device.manager.createConversation(title: "Frage zum Befund", isIncognito: true)
        _ = device.manager.addMessage(
            to: chat, role: .user, content: "Was bedeutet dieser Befund?",
            attachments: [
                MessageAttachment(id: picture, type: .image),
                MessageAttachment(id: document, type: .document, name: "Arztbrief.pdf")
            ])
        _ = device.manager.addMessage(to: chat, role: .assistant, content: "Das solltest du mit der Ärztin besprechen.")
        device.defaults.set("Und was heißt", forKey: ConversationManager.draftKey(for: chat.id))
        return (chat, picture, document)
    }

    // MARK: - Backup

    @Test func aBackupMadeWhileAPrivateChatIsOpenLeavesItOut() async throws {
        try await withDevices(2) { devices in
            let (old, new) = (devices[0], devices[1])
            let kept = old.addChat("Ausflug nach Bregenz")
            let secret = try await openPrivateChat(on: old)

            let service = old.backupService()
            #expect(service.estimate().conversations == 1)
            let file = old.fileURL("backup.aigbackup")
            let manifest = try await service.export(to: file, passphrase: Self.passphrase, includeAudio: false)
            #expect(manifest.conversations == 1)
            #expect(manifest.messages == 2)
            #expect(manifest.pictures == 0)
            #expect(manifest.documents == 0)

            // Making the backup took nothing away from the chat on screen.
            #expect(old.chat(secret.chat.id)?.messageCount == 2)
            #expect(old.stores.hasPicture(secret.picture))
            #expect(old.stores.hasDocument(secret.document))

            // On another device, nothing of the private chat arrives: not
            // the chat, not its picture, not its document, not its draft.
            let summary = try await new.backupService().restore(from: file, passphrase: Self.passphrase, mode: .replace)
            #expect(summary.added == 1)
            #expect(new.manager.conversations.map(\.id) == [kept.id])
            #expect(new.chat(secret.chat.id) == nil)
            #expect(!new.stores.hasPicture(secret.picture))
            #expect(!new.stores.hasDocument(secret.document))
            #expect(new.defaults.string(forKey: ConversationManager.draftKey(for: secret.chat.id)) == nil)
            #expect(!new.manager.conversations.contains { $0.isIncognito })
        }
    }

    /// "Keep this chat" makes it an ordinary chat, and from then on it is
    /// backed up like one.
    @Test func aPrivateChatThatWasKeptIsBackedUp() async throws {
        try await withDevices(2) { devices in
            let (old, new) = (devices[0], devices[1])
            let secret = try await openPrivateChat(on: old)
            // The id before the chat is kept: keeping writes it to the
            // store on disk as new objects.
            let secretId = secret.chat.id
            old.manager.setIncognito(false, for: secret.chat)

            let file = old.fileURL("backup.aigbackup")
            let manifest = try await old.backupService().export(to: file, passphrase: Self.passphrase, includeAudio: false)
            #expect(manifest.conversations == 1)
            #expect(manifest.pictures == 1)
            #expect(manifest.documents == 1)

            _ = try await new.backupService().restore(from: file, passphrase: Self.passphrase, mode: .replace)
            let restored = try #require(new.chat(secretId))
            #expect(!restored.isIncognito)
            #expect(new.stores.hasPicture(secret.picture))
        }
    }

    // MARK: - Restore

    /// Replacing everything with a backup does not take a private chat
    /// away: it is in no backup, so its absence from this one says nothing.
    @Test func replacingWithABackupLeavesAPrivateChatAlone() async throws {
        try await withDevices(2) { devices in
            let (source, target) = (devices[0], devices[1])
            let theirs = source.addChat("Reise an den Bodensee")
            let file = source.fileURL("backup.aigbackup")
            _ = try await source.backupService().export(to: file, passphrase: Self.passphrase, includeAudio: false)

            let ordinary = target.addChat("Einkaufsliste")
            let secret = try await openPrivateChat(on: target)

            let summary = try await target.backupService().restore(from: file, passphrase: Self.passphrase, mode: .replace)
            // The ordinary chat goes, as a replace says it will.
            #expect(summary.removed == 1)
            #expect(target.chat(ordinary.id) == nil)
            #expect(target.chat(theirs.id) != nil)
            // The private one is still there, with its files.
            let still = try #require(target.chat(secret.chat.id))
            #expect(still.isIncognito)
            #expect(still.messageCount == 2)
            #expect(target.stores.hasPicture(secret.picture))
        }
    }

    /// A restore that stops halfway puts the safety copy back. The copy
    /// holds no private chat either, and putting it back leaves the one
    /// on the device as it was.
    @Test func aRestoreThatFailsLeavesAPrivateChatAsItWas() async throws {
        try await withDevices(2) { devices in
            let (source, target) = (devices[0], devices[1])
            _ = try await source.seedRichData()
            let file = source.fileURL("backup.aigbackup")
            _ = try await source.backupService().export(to: file, passphrase: Self.passphrase, includeAudio: false)

            let ordinary = target.addChat("Einkaufsliste")
            let secret = try await openPrivateChat(on: target)
            let before = target.stores.record(of: secret.chat).canonical

            // Stop at the first conversation, when the rest has been written.
            let service = target.backupService()
            struct Stop: Error {}
            service.willRestoreEntry = { name in
                if name.hasPrefix(BackupEntry.conversationPrefix) { throw Stop() }
            }
            await #expect(throws: BackupError.restoreFailedDataPutBack) {
                try await service.restore(from: file, passphrase: Self.passphrase, mode: .replace)
            }
            #expect(target.chat(ordinary.id) != nil)
            let after = try #require(target.chat(secret.chat.id))
            #expect(target.stores.record(of: after).canonical == before)
            #expect(target.stores.hasPicture(secret.picture))
        }
    }

    // MARK: - Sync

    @Test func syncUploadsNothingOfAPrivateChat() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let secret = try await openPrivateChat(on: a.device)

            // Nothing at all: no record, and neither of its two files.
            let first = await a.pass(fullScan: true)
            #expect(first.uploaded == 0)
            #expect(world.recordFiles.isEmpty)
            #expect(world.attachmentFiles.isEmpty)

            // More is said in it, and an ordinary chat is written beside
            // it: only the ordinary one goes.
            a.device.extend(secret.chat, question: "Noch eine Frage dazu.", answer: "Frag die Ärztin.")
            let ordinary = a.device.addChat("Ausflug nach Bregenz")
            let second = await a.pass()
            #expect(second.uploaded == 1)
            #expect(world.recordFiles.count == 1)
            #expect(world.attachmentFiles.isEmpty)

            await world.settle()
            #expect(b.device.chat(ordinary.id) != nil)
            #expect(b.device.chat(secret.chat.id) == nil)
            #expect(!b.device.stores.hasPicture(secret.picture))
            #expect(!b.device.stores.hasDocument(secret.document))
            // And it is still on the device it was written on.
            #expect(a.device.chat(secret.chat.id)?.messageCount == 4)
        }
    }

    /// Once kept, it syncs like any other chat, with its files.
    @Test func aPrivateChatThatWasKeptIsSynced() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let secret = try await openPrivateChat(on: a.device)
            #expect(await a.pass().uploaded == 0)

            let secretId = secret.chat.id
            a.device.manager.setIncognito(false, for: secret.chat)
            await world.settle()
            let copy = try #require(b.device.chat(secretId))
            #expect(!copy.isIncognito)
            #expect(copy.messageCount == 2)
            #expect(b.device.stores.hasPicture(secret.picture))
        }
    }
}
