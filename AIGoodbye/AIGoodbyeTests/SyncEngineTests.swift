//
//  SyncEngineTests.swift
//  AIGoodbyeTests
//
//  Sync between two (and three) devices, each with its own stores, through
//  a plain folder standing in for iCloud Drive and a dictionary standing in
//  for iCloud Keychain. Everything the engine decides is exercised here:
//  the first sync, changes in each direction, changes on both sides at
//  once, deletions, files, being offline, the key not being there, uploads
//  that stop halfway, clocks that disagree, and switching sync off.
//
//  What these tests cannot show is iCloud itself: how fast it delivers
//  files, how it announces them, how the Keychain carries the key.
//  Invented names.
//

import CryptoKit
import Foundation
import Testing
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct SyncEngineTests {

    /// Two edits "one after the other": the dates the stores stamp them
    /// with must differ.
    private func pause() async {
        try? await Task.sleep(nanoseconds: 15_000_000)
    }

    /// A chat that both devices have.
    private func sharedChat(_ world: SyncWorld, _ a: SyncDevice, _ b: SyncDevice, title: String = "Reise nach Bregenz") async throws -> (a: Conversation, b: Conversation) {
        let chat = a.device.addChat(title)
        await a.pass()
        await b.pass()
        let copy = try #require(b.device.chat(chat.id))
        #expect(copy.messageCount == 2)
        await pause()
        return (chat, copy)
    }

    // MARK: - First sync

    @Test func theFirstSyncBringsEverythingToTheSecondDevice() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let seed = try await a.device.seedRichData()

            let up = await a.pass()
            // A persona, a project, four facts, a library document and one
            // chat; the incognito chat stays where it is.
            #expect(up.uploaded == 8)
            #expect(up.filesUploaded == 4)
            #expect(up.downloaded == 0)
            #expect(world.recordFiles.count == 8)
            #expect(world.attachmentFiles.count == 4)
            #expect(world.fileNames.contains(SyncEnvelope.keyInfoName))
            #expect(world.keychain.count == 1)

            let down = await b.pass()
            #expect(down.downloaded == 8)
            #expect(down.filesDownloaded == 4)
            #expect(down.uploaded == 0)
            #expect(b.snapshot == a.snapshot)

            // As the app sees it.
            let chat = try #require(b.device.chat(seed.chat.id))
            #expect(chat.folderId == seed.folder.id)
            #expect(chat.messageCount == 4)
            #expect(chat.branches.count == 1)
            #expect(chat.orderedMessages.first?.attachments.map(\.id) == [seed.picture, seed.attachedDocument])
            #expect(b.device.stores.hasPicture(seed.picture))
            #expect(b.device.stores.hasDocument(seed.attachedDocument))
            #expect(b.device.manager.folders.map(\.name) == ["Reise an den Bodensee"])
            #expect(b.device.projects.settings(for: seed.folder.id).instructions == "Antworte knapp. Wir reisen mit dem Zug.")
            #expect(b.device.projects.persona(for: seed.folder.id, among: b.device.personas.all)?.name == "Reiseplaner")
            #expect(b.device.projects.facts(for: seed.folder.id).map(\.text) == ["Mara Lindqvist reist mit"])
            #expect(b.device.library.documents.map(\.name) == ["Reisenotizen.md"])
            #expect(b.device.chat(seed.incognito.id) == nil)
            // Recordings and settings are not synced.
            #expect(b.device.recordings.archivedRecordings.isEmpty)
            #expect(b.device.defaults.object(forKey: "ai_temperature") == nil)

            // Nothing left to do on either side, however often they look.
            #expect(await a.pass().changedSomething == false)
            #expect(await b.pass().changedSomething == false)
            #expect(await b.pass(fullScan: true).changedSomething == false)
            #expect(await a.pass(fullScan: true).changedSomething == false)
            #expect(world.recordFiles.count == 8)
        }
    }

    @Test func nothingInTheFolderCanBeReadWithoutTheKey() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let seed = try await a.device.seedRichData()
            await a.pass()

            let plain = ["Lindau", "Bregenz", "Hotel", "Jonas", "Mara", "Fahrplan", "Reiseplaner", "Zimmer", "Bodensee"]
            let ids = [seed.chat.id, seed.folder.id, seed.picture, seed.attachedDocument, seed.persona.id]
                .flatMap { [$0.uuidString, $0.uuidString.lowercased()] }
            for name in world.fileNames {
                for id in ids { #expect(!name.contains(id)) }
                let data = try Data(contentsOf: world.url(name))
                for word in plain + ids {
                    #expect(data.range(of: Data(word.utf8)) == nil, "\(name) shows \(word)")
                }
            }
            // The one readable file says which key, and nothing else.
            let info = try JSONDecoder().decode(SyncEnvelope.KeyInfo.self, from: Data(contentsOf: world.url(SyncEnvelope.keyInfoName)))
            #expect(world.keychain.key(id: info.keyId) != nil)
            #expect(info.keyId.count == 16)
            // A name tells neither the kind nor the id.
            #expect(world.recordFiles.allSatisfy { $0.count == 40 + SyncEnvelope.recordSuffix.count })
        }
    }

    @Test func twoDevicesWithDataOfTheirOwnEndUpWithBoth() async {
        await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let one = a.device.addChat("Wetter in Konstanz")
            a.device.memory.remember("Ich wohne in Lindau")
            let two = b.device.addChat("Rezept für Kässpätzle")
            b.device.memory.remember("Ich trinke Tee")
            b.device.personas.add(Persona(name: "Lektorin", instructions: "Kürze jeden Satz.", symbol: "pencil"))

            await world.settle()
            #expect(a.snapshot == b.snapshot)
            #expect(Set(a.snapshot.conversations.map(\.id)) == [one.id, two.id])
            #expect(Set(a.device.memory.facts.map(\.text)) == ["Ich wohne in Lindau", "Ich trinke Tee"])
            #expect(a.device.personas.custom.map(\.name) == ["Lektorin"])
        }
    }

    // MARK: - Changes in one direction

    @Test func changesTravelInBothDirections() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)

            // A new exchange on B.
            b.device.extend(copy, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            #expect(await b.pass().uploaded == 1)
            #expect(await a.pass().downloaded == 1)
            #expect(chat.orderedMessages.map(\.content).last == "Ja, das Kunsthaus.")
            #expect(chat.messageCount == 4)
            #expect(chat.lastPreview == "Ja, das Kunsthaus.")

            // A new title on A (which does not count as activity in the chat).
            a.device.manager.renameConversation(chat, to: "Bregenz im Mai")
            #expect(await a.pass().uploaded == 1)
            #expect(await b.pass().downloaded == 1)
            #expect(copy.title == "Bregenz im Mai")

            // A message deleted on A is deleted on B, not brought back.
            let last = try #require(chat.orderedMessages.last)
            a.device.manager.deleteMessage(last)
            #expect(await a.pass().uploaded == 1)
            #expect(await b.pass().downloaded == 1)
            #expect(copy.orderedMessages.map(\.content) == chat.orderedMessages.map(\.content))
            #expect(copy.messageCount == 3)

            // A fact edited, pinned and moved.
            let fact = try #require(a.device.memory.remember("Ich wohne in Lindau").fact)
            await a.pass()
            await b.pass()
            let theirs = try #require(b.device.memory.facts.first { $0.id == fact.id })
            b.device.memory.update(theirs, text: "Ich wohne in Bregenz")
            b.device.memory.setPinned(true, for: theirs)
            await b.pass()
            await a.pass()
            #expect(a.device.memory.facts.first { $0.id == fact.id }?.text == "Ich wohne in Bregenz")
            #expect(a.device.memory.facts.first { $0.id == fact.id }?.isPinned == true)

            await world.settle()
            #expect(a.snapshot == b.snapshot)
        }
    }

    @Test func usingAFactInAPromptIsNotAChange() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let fact = try #require(a.device.memory.remember("Ich wohne in Lindau").fact)
            await a.pass()
            a.device.memory.markUsed([fact.id])
            #expect(await a.pass().changedSomething == false)
        }
    }

    @Test func aProjectAndItsChatsArriveTogether() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let folder = a.device.manager.createFolder(name: "Umzug nach Konstanz")
            try a.device.projects.setInstructions("Kurz antworten.", for: folder.id)
            let chat = a.device.addChat("Kartons", folder: folder)
            a.device.projects.remember("Der Umzug ist im Mai", in: folder.id)
            await a.pass()
            await b.pass()
            #expect(b.device.chat(chat.id)?.folderId == folder.id)
            #expect(b.device.manager.getConversations(in: b.device.manager.folders.first).map(\.id) == [chat.id])
            #expect(b.device.projects.facts(for: folder.id).map(\.text) == ["Der Umzug ist im Mai"])

            // Renamed on B, instructions changed on B.
            let theirs = try #require(b.device.manager.folders.first)
            b.device.manager.renameFolder(theirs, to: "Umzug")
            try b.device.projects.setInstructions("Sehr kurz antworten.", for: folder.id)
            await b.pass()
            await a.pass()
            #expect(folder.name == "Umzug")
            #expect(a.device.projects.settings(for: folder.id).instructions == "Sehr kurz antworten.")
            await world.settle()
            #expect(a.snapshot == b.snapshot)
        }
    }

    // MARK: - Changes on both sides

    @Test func aChatContinuedOnBothDevicesKeepsBothContinuations() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)

            a.device.extend(chat, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            await pause()
            b.device.extend(copy, question: "Wie komme ich zur Seebühne?", answer: "Zu Fuß vom Bahnhof.")
            let everything = a.device.allMessageIds(in: chat.id).union(b.device.allMessageIds(in: chat.id))
            #expect(everything.count == 6)

            #expect(await a.pass().uploaded == 1)
            let joined = await b.pass()
            #expect(joined.merged == 1)
            #expect(joined.uploaded == 1)
            #expect(await a.pass().downloaded == 1)

            for device in [a, b] {
                let merged = try #require(device.device.chat(chat.id))
                // B wrote last: its continuation is on screen, A's is an
                // earlier version at the point where they parted.
                #expect(merged.orderedMessages.map(\.content).suffix(2) == ["Wie komme ich zur Seebühne?", "Zu Fuß vom Bahnhof."])
                #expect(merged.messageCount == 4)
                #expect(merged.branches.count == 1)
                #expect(merged.branches.first?.messages.map(\.content) == ["Gibt es dort ein Museum?", "Ja, das Kunsthaus."])
                #expect(merged.branches.first?.parentMessageId == merged.orderedMessages[1].id)
                // Not one message was dropped.
                #expect(device.device.allMessageIds(in: chat.id) == everything)
            }
            #expect(a.snapshot == b.snapshot)

            // The other continuation can be switched in, on either device,
            // and that travels too.
            let onA = try #require(a.device.chat(chat.id))
            let branch = try #require(a.device.manager.branches(at: onA.orderedMessages[2]).first)
            #expect(a.device.manager.switchBranch(to: branch).count == 2)
            await world.settle()
            #expect(a.snapshot == b.snapshot)
            #expect(b.device.chat(chat.id)?.orderedMessages.map(\.content).last == "Ja, das Kunsthaus.")
            #expect(b.device.allMessageIds(in: chat.id) == everything)
        }
    }

    /// Both devices read the folder before either wrote, so the second
    /// upload replaced the first without ever having seen it.
    @Test func twoUploadsAtTheSameMomentLoseNeither() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            let name = try #require(world.recordFiles.first)
            let base = try Data(contentsOf: world.url(name))

            a.device.extend(chat, question: "Frage von A?", answer: "Antwort für A.")
            await pause()
            b.device.extend(copy, question: "Frage von B?", answer: "Antwort für B.")
            let everything = a.device.allMessageIds(in: chat.id).union(b.device.allMessageIds(in: chat.id))

            #expect(await a.pass().uploaded == 1)
            // When B looks, A's upload is not there yet: it sees what both
            // started from, and writes its own version over it.
            try base.write(to: world.url(name))
            let second = await b.pass()
            #expect(second.uploaded == 1)
            #expect(second.merged == 0)
            #expect(b.device.allMessageIds(in: chat.id).count == 4)

            // The folder holds B's version alone. A still has its own, sees
            // that B's was not written over it, and joins the two instead
            // of taking B's for the newer state of its own.
            let joined = await a.pass()
            #expect(joined.merged == 1)
            #expect(joined.downloaded == 0)
            await world.settle()
            #expect(a.snapshot == b.snapshot)
            #expect(a.device.allMessageIds(in: chat.id) == everything)
            #expect(b.device.allMessageIds(in: chat.id) == everything)
            #expect(chat.orderedMessages.map(\.content).last == "Antwort für B.")
            #expect(chat.branches.first?.messages.map(\.content) == ["Frage von A?", "Antwort für A."])
        }
    }

    @Test func threeDevicesThatAllWentOnDifferentlyKeepAllThreeContinuations() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let c = await world.addDevice()
            let chat = a.device.addChat("Reise nach Bregenz")
            await world.settle()
            let onB = try #require(b.device.chat(chat.id))
            let onC = try #require(c.device.chat(chat.id))
            await pause()
            a.device.extend(chat, question: "Frage von A?", answer: "Antwort für A.")
            await pause()
            b.device.extend(onB, question: "Frage von B?", answer: "Antwort für B.")
            await pause()
            c.device.extend(onC, question: "Frage von C?", answer: "Antwort für C.")

            await world.settle()
            #expect(a.snapshot == b.snapshot)
            #expect(b.snapshot == c.snapshot)
            let merged = try #require(a.device.chat(chat.id))
            #expect(merged.orderedMessages.map(\.content).last == "Antwort für C.")
            #expect(merged.branches.count == 2)
            #expect(a.device.allMessageIds(in: chat.id).count == 8)
            let texts = Set(a.device.stores.conversationRecord(chat.id)?.allMessages.map(\.content) ?? [])
            #expect(texts.isSuperset(of: ["Antwort für A.", "Antwort für B.", "Antwort für C."]))
        }
    }

    @Test func anAnswerRegeneratedOnBothDevicesKeepsEveryVersion() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            let answerA = try #require(chat.orderedMessages.last)
            let answerB = try #require(copy.orderedMessages.last)

            a.device.manager.addVariant(to: answerA, text: "Rund neun Kilometer.", modelName: "Qwen3.5 4B")
            await pause()
            b.device.manager.addVariant(to: answerB, text: "Neun Kilometer, zwölf Minuten mit dem Zug.")

            await world.settle()
            #expect(a.snapshot == b.snapshot)
            for answer in [answerA, answerB] {
                #expect(answer.variants.map(\.text) == [
                    "Etwa neun Kilometer am See entlang.", "Rund neun Kilometer.", "Neun Kilometer, zwölf Minuten mit dem Zug."
                ])
                // B regenerated last: its version is the one shown.
                #expect(answer.content == "Neun Kilometer, zwölf Minuten mit dem Zug.")
                #expect(answer.shownVariantIndex == 2)
            }
            #expect(a.device.manager.selectVariant(1, of: answerA))
            #expect(answerA.content == "Rund neun Kilometer.")
            #expect(answerA.modelName == "Qwen3.5 4B")
        }
    }

    @Test func aFactChangedOnBothDevicesKeepsTheLaterChange() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let fact = try #require(a.device.memory.remember("Ich wohne in Lindau").fact)
            await a.pass()
            await b.pass()
            await pause()
            a.device.memory.update(fact, text: "Ich wohne in Bregenz")
            await pause()
            b.device.memory.update(try #require(b.device.memory.facts.first), text: "Ich wohne in Konstanz")
            await world.settle()
            #expect(a.device.memory.facts.map(\.text) == ["Ich wohne in Konstanz"])
            #expect(b.device.memory.facts.map(\.text) == ["Ich wohne in Konstanz"])
        }
    }

    // MARK: - Deletions

    @Test func deletionsTravel() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let seed = try await a.device.seedRichData()
            let extra = a.device.addChat("Wetter in Konstanz")
            await a.pass()
            await b.pass()
            #expect(b.snapshot == a.snapshot)
            #expect(b.device.stores.hasPicture(seed.picture))

            a.device.manager.deleteConversation(seed.chat)
            a.device.memory.delete(try #require(a.device.memory.facts.first { $0.text == "Ich wohne in Lindau" }))
            a.device.library.delete(try #require(a.device.library.documents.first))
            a.device.stores.deleteProject(seed.folder.id)
            a.device.personas.delete(seed.persona)

            let up = await a.pass()
            // The chat, the fact, the library document, the project and
            // its own fact, the persona.
            #expect(up.deletedThere == 6)
            #expect(up.uploaded == 0)
            let down = await b.pass()
            // The same six (the project's own fact is gone the moment the
            // project is, and its marker is counted all the same).
            #expect(down.deletedHere == 6)
            #expect(b.device.chat(seed.chat.id) == nil)
            #expect(b.device.chat(extra.id) != nil)
            #expect(!b.device.stores.hasPicture(seed.picture))
            #expect(b.device.manager.folders.isEmpty)
            #expect(b.device.projects.projects.isEmpty)
            #expect(b.device.personas.custom.isEmpty)
            #expect(b.device.library.documents.isEmpty)
            #expect(Set(b.device.memory.facts.map(\.text)) == ["Ich heiße Jonas von Halden", "Mein Igel heißt Igel-the-Lotti-Rocker"])
            #expect(b.snapshot.conversations == a.snapshot.conversations)
            #expect(b.snapshot.facts == a.snapshot.facts)

            await world.settle()
            // The sealed picture went with the chat.
            let info = try JSONDecoder().decode(SyncEnvelope.KeyInfo.self, from: Data(contentsOf: world.url(SyncEnvelope.keyInfoName)))
            let key = SyncKey(id: info.keyId, key: try #require(world.keychain.key(id: info.keyId)))
            let pictureName = SyncEnvelope.name(for: SyncItemID(kind: .picture, id: seed.picture), key: key)
            #expect(!world.fileNames.contains(pictureName))
            // And a third device that joins now gets none of the deleted.
            let c = await world.addDevice()
            await c.pass()
            #expect(c.device.chat(seed.chat.id) == nil)
            #expect(c.device.chat(extra.id) != nil)
            #expect(c.device.manager.folders.isEmpty)
            #expect(c.snapshot.facts == a.snapshot.facts)
        }
    }

    @Test func aChatDeletedOnOneDeviceAndContinuedOnTheOtherStays() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            let id = chat.id

            a.device.manager.deleteConversation(chat)
            b.device.extend(copy, question: "Und zurück?", answer: "Der letzte Zug fährt um 23:40.")
            #expect(await a.pass().deletedThere == 1)
            // B has written into it since: what the user still has is not
            // taken away.
            let onB = await b.pass()
            #expect(onB.deletedHere == 0)
            #expect(onB.uploaded == 1)
            #expect(b.device.chat(id)?.messageCount == 4)
            #expect(await a.pass().downloaded == 1)
            #expect(a.device.chat(id)?.orderedMessages.map(\.content).last == "Der letzte Zug fährt um 23:40.")
            await world.settle()
            #expect(a.snapshot == b.snapshot)
        }
    }

    @Test func aDeviceThatNeverSyncedKeepsWhatAnotherDeleted() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, _) = try await sharedChat(world, a, b)
            a.device.manager.deleteConversation(chat)
            await a.pass()
            // B forgets it ever synced (sync switched off and on again).
            b.engine.forgetState()
            let report = await b.pass()
            #expect(report.deletedHere == 0)
            #expect(b.device.chat(chat.id) != nil)
        }
    }

    // MARK: - Files

    @Test func picturesAndDocumentsArriveAndMissingOnesAreSentAgain() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let picture = a.device.writePicture(bytes: 300_000)
            let document = try await a.device.index.store(name: "Fahrplan.txt", fullText: "Lindau ab 09:12, Bregenz an 09:24.")
            let chat = a.device.manager.createConversation()
            _ = a.device.manager.addMessage(
                to: chat, role: .user, content: "Was zeigt das Bild?",
                attachments: [MessageAttachment(id: picture, type: .image), MessageAttachment(id: document, type: .document, name: "Fahrplan.txt")])
            #expect(await a.pass().filesUploaded == 2)
            #expect(world.attachmentFiles.count == 2)

            // The files have not reached the folder for B yet (iCloud
            // delivers each file on its own): the chat arrives without them.
            let hidden = world.folder.appendingPathComponent("hidden", isDirectory: true)
            try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
            for name in world.attachmentFiles {
                try FileManager.default.moveItem(at: world.url(name), to: hidden.appendingPathComponent(name))
            }
            let first = await b.pass()
            #expect(first.downloaded == 1)
            #expect(first.filesDownloaded == 0)
            #expect(b.device.chat(chat.id)?.messageCount == 1)
            #expect(!b.device.stores.hasPicture(picture))

            // They arrive: the next pass fetches them.
            for name in try FileManager.default.contentsOfDirectory(atPath: hidden.path) {
                try FileManager.default.moveItem(at: hidden.appendingPathComponent(name), to: world.url(name))
            }
            try FileManager.default.removeItem(at: hidden)
            #expect(await b.pass().filesDownloaded == 2)
            #expect(try Data(contentsOf: b.device.stores.pictureURL(picture)) == Data(contentsOf: a.device.stores.pictureURL(picture)))
            #expect(try String(contentsOf: b.device.stores.documentTextURL(document), encoding: .utf8) == "Lindau ab 09:12, Bregenz an 09:24.")
            #expect(try String(contentsOf: b.device.stores.documentNameURL(document), encoding: .utf8) == "Fahrplan.txt")
            #expect(b.snapshot == a.snapshot)

            // A file lost from the folder is put back by whoever has it.
            for name in world.attachmentFiles { try FileManager.default.removeItem(at: world.url(name)) }
            #expect(await b.pass().filesUploaded == 2)
            #expect(world.attachmentFiles.count == 2)
            #expect(await a.pass().changedSomething == false)
        }
    }

    // MARK: - Offline

    @Test func changesMadeOfflineGoOutWhenTheConnectionIsBack() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            let filesBefore = world.fileNames

            await a.cloud.setOffline(true)
            a.device.extend(chat, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            #expect(await a.sync() == .unavailable)
            let second = a.device.addChat("Wetter in Konstanz")
            a.device.memory.remember("Ich wohne in Lindau")
            #expect(await a.sync() == .unavailable)
            a.device.manager.renameConversation(second, to: "Wetter am See")
            #expect(await a.sync() == .unavailable)
            #expect(world.fileNames == filesBefore)

            // Meanwhile B, online, changes something else.
            b.device.memory.remember("Ich trinke Tee")
            await b.pass()

            await a.cloud.setOffline(false)
            let report = await a.pass()
            #expect(report.uploaded == 3)
            #expect(report.downloaded == 1)
            #expect(await b.pass().downloaded == 3)
            #expect(copy.messageCount == 4)
            #expect(b.device.chat(second.id)?.title == "Wetter am See")
            #expect(a.snapshot == b.snapshot)

            // The app was closed and reopened in between: nothing is lost
            // or sent twice.
            await b.cloud.setOffline(true)
            b.device.extend(copy, question: "Und zurück?", answer: "Um 23:40.")
            #expect(await b.sync() == .unavailable)
            b.relaunch()
            await b.cloud.setOffline(false)
            #expect(await b.pass().uploaded == 1)
            #expect(await b.pass().changedSomething == false)
            await world.settle()
            #expect(a.snapshot == b.snapshot)
        }
    }

    // MARK: - The key

    @Test func aDeviceWithoutTheKeyWaitsAndTouchesNothing() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            // B's keychain has not received the key yet.
            let late = MemoryKeychain()
            let b = await world.addDevice(keychain: late)
            _ = try await a.device.seedRichData()
            await a.pass()
            let own = b.device.addChat("Rezept für Kässpätzle")
            let before = b.device.snapshot()
            let files = world.fileNames

            #expect(await b.sync() == .waitingForKey)
            #expect(await b.sync(fullScan: true) == .waitingForKey)
            #expect(b.device.snapshot() == before)
            #expect(world.fileNames == files)
            // It did not make a key of its own either.
            #expect(late.count == 0)

            // The Keychain catches up.
            world.keychain.deliver(to: late)
            let report = await b.pass()
            #expect(report.downloaded == 8)
            #expect(report.uploaded == 1)
            await world.settle()
            #expect(a.device.chat(own.id) != nil)
            #expect(a.snapshot == b.snapshot)
        }
    }

    @Test func aKeyThatCannotBeKeptStopsTheFirstSyncBeforeAnythingIsSent() async {
        await withSyncWorld { world in
            let a = await world.addDevice()
            a.device.addChat("Reise nach Bregenz")
            world.keychain.refusesToSave = true
            #expect(await a.sync() == .failed)
            #expect(world.fileNames.isEmpty)
            world.keychain.refusesToSave = false
            #expect(await a.pass().uploaded == 1)
        }
    }

    // MARK: - Uploads that stop halfway

    @Test func aPassCutOffPartwayIsFinishedByTheNext() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            _ = try await a.device.seedRichData()
            let whole = a.device.snapshot()

            // The key note and three more files get through, then the
            // connection drops.
            await a.cloud.failAfter(writes: 4)
            #expect(await a.sync() == .failed)
            #expect(world.fileNames.count == 4)
            #expect(a.device.snapshot() == whole)

            // B takes what is there, and nothing of it is broken.
            let partial = await b.pass()
            #expect(partial.downloaded == world.recordFiles.count)
            #expect(b.device.manager.conversations.allSatisfy { $0.messageCount > 0 })

            // It drops again, a little later.
            await a.cloud.failAfter(writes: 3)
            #expect(await a.sync() == .failed)
            #expect(world.fileNames.count == 7)

            await a.cloud.failAfter(writes: nil)
            let rest = await a.pass()
            #expect(rest.uploaded + rest.filesUploaded == 12 - 6)
            #expect(world.recordFiles.count == 8)
            #expect(world.attachmentFiles.count == 4)
            await world.settle()
            #expect(a.device.snapshot() == whole)
            #expect(b.snapshot == a.snapshot)
        }
    }

    @Test func aHalfWrittenFileIsLeftAloneUntilItIsWhole() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            a.device.extend(chat, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            await a.pass()

            // Only half of the new version has arrived in the folder.
            let name = try #require(world.recordFiles.first)
            let whole = try Data(contentsOf: world.url(name))
            try whole.prefix(whole.count / 2).write(to: world.url(name))

            let before = b.device.snapshot()
            let report = await b.pass()
            #expect(report.waiting == 1)
            #expect(report.downloaded == 0)
            #expect(report.uploaded == 0)
            // B neither took the broken file nor wrote its older version
            // over it.
            #expect(b.device.snapshot() == before)
            #expect(try Data(contentsOf: world.url(name)) == whole.prefix(whole.count / 2))
            // Even with a change of its own to send, it waits.
            b.device.manager.renameConversation(copy, to: "Bregenz")
            #expect(await b.pass().uploaded == 0)
            #expect(try Data(contentsOf: world.url(name)).count == whole.count / 2)

            // The rest arrives.
            try whole.write(to: world.url(name))
            let joined = await b.pass()
            #expect(joined.merged == 1)
            #expect(copy.messageCount == 4)
            #expect(copy.title == "Bregenz")
            await world.settle()
            #expect(a.snapshot == b.snapshot)
        }
    }

    @Test func aFileThatStaysBrokenIsReplacedByTheDeviceThatHasTheItem() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, _) = try await sharedChat(world, a, b)
            let name = try #require(world.recordFiles.first)
            try Data("nicht mehr lesbar".utf8).write(to: world.url(name))

            #expect(await a.pass().waiting == 1)
            #expect(a.device.chat(chat.id) != nil)
            // Ten minutes later it still is: wait.
            a.clock.offset = 10 * 60
            #expect(await a.pass().uploaded == 0)
            // After the grace period, what A has takes its place.
            a.clock.offset = SyncEngine.unreadableGrace + 60
            #expect(await a.pass().uploaded == 1)
            b.clock.offset = SyncEngine.unreadableGrace + 60
            #expect(await b.pass().changedSomething == false)
            #expect(a.snapshot == b.snapshot)
            #expect(b.device.chat(chat.id)?.messageCount == 2)
        }
    }

    @Test func aFileFromALaterVersionIsNeverReplaced() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let chat = a.device.addChat("Reise nach Bregenz")
            await a.pass()
            let name = try #require(world.recordFiles.first)
            let info = try JSONDecoder().decode(SyncEnvelope.KeyInfo.self, from: Data(contentsOf: world.url(SyncEnvelope.keyInfoName)))
            let key = SyncKey(id: info.keyId, key: try #require(world.keychain.key(id: info.keyId)))
            var meta = SyncEnvelope.Meta(kind: "conversation", id: chat.id, modifiedAt: Date())
            meta.v = SyncEnvelope.version + 1
            let later = try SyncEnvelope.seal(meta, contents: Data("{\"shape\":\"of things to come\"}".utf8), name: name, key: key)
            try later.write(to: world.url(name))

            a.device.extend(chat, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            a.clock.offset = SyncEngine.unreadableGrace * 10
            let report = await a.pass()
            #expect(report.uploaded == 0)
            #expect(report.waiting == 1)
            #expect(try Data(contentsOf: world.url(name)) == later)
            #expect(a.device.chat(chat.id)?.messageCount == 4)
        }
    }

    // MARK: - Clocks that disagree

    @Test func aDeviceWithAWrongClockStillSendsAndLosesNothing() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            let twoDays: TimeInterval = 2 * 24 * 60 * 60

            // B's clock is two days behind. Its edit is stamped older than
            // the version everybody already has.
            @MainActor func stampBehind(_ conversation: Conversation) throws {
                var record = try #require(b.device.stores.conversationRecord(conversation.id))
                record.updatedAt = Date().addingTimeInterval(-twoDays)
                #expect(b.device.stores.apply(record))
            }
            b.clock.offset = -twoDays
            b.device.extend(copy, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            try stampBehind(copy)
            await b.pass()
            await a.pass()
            // It still arrives: what changed is decided by content, not by
            // the clock.
            #expect(chat.orderedMessages.map(\.content).last == "Ja, das Kunsthaus.")
            await world.settle()
            #expect(a.snapshot == b.snapshot)

            // Both go on; B does so later, but its clock says earlier.
            await pause()
            a.device.extend(chat, question: "Frage von A?", answer: "Antwort für A.")
            await pause()
            b.device.extend(copy, question: "Frage von B?", answer: "Antwort für B.")
            try stampBehind(copy)
            let everything = a.device.allMessageIds(in: chat.id).union(b.device.allMessageIds(in: chat.id))
            #expect(everything.count == 8)
            await world.settle()
            #expect(a.snapshot == b.snapshot)
            // The clock picked the wrong winner (A, though B wrote last),
            // but B's continuation is there as the other version.
            #expect(chat.orderedMessages.map(\.content).last == "Antwort für A.")
            #expect(a.device.allMessageIds(in: chat.id) == everything)
            #expect(b.device.allMessageIds(in: chat.id) == everything)
            #expect(chat.branches.first?.messages.map(\.content) == ["Frage von B?", "Antwort für B."])

            // A persona carries no date of its own, so the devices' clocks
            // decide; whatever they decide, both end up with the same one
            // and stop.
            let persona = Persona(name: "Lektorin", instructions: "Kürze jeden Satz.", symbol: "pencil")
            a.device.personas.add(persona)
            await world.settle()
            var onA = persona
            onA.instructions = "Kürze jeden zweiten Satz."
            a.device.personas.update(onA)
            var onB = persona
            onB.instructions = "Kürze gar nichts."
            b.device.personas.update(onB)
            await world.settle()
            #expect(a.device.personas.custom == b.device.personas.custom)
            #expect(a.device.personas.custom.first?.instructions == "Kürze jeden zweiten Satz.")
        }
    }

    @Test func anOlderVersionWrittenOverANewerOneDoesNotUndoIt() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            let name = try #require(world.recordFiles.first)
            let old = try Data(contentsOf: world.url(name))

            a.device.extend(chat, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            await a.pass()
            await b.pass()
            #expect(copy.messageCount == 4)

            // Something puts the earlier file back (a device restored from
            // an old backup of the folder, a sync conflict resolved the
            // wrong way).
            try old.write(to: world.url(name))
            await b.pass()
            await a.pass()
            #expect(chat.messageCount == 4)
            #expect(copy.messageCount == 4)
            await world.settle()
            #expect(a.snapshot == b.snapshot)
            #expect(chat.orderedMessages.map(\.content).last == "Ja, das Kunsthaus.")
        }
    }

    // MARK: - The chat on screen

    @Test func theChatOnScreenIsNotRewrittenOrDeletedUnderTheUser() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let (chat, copy) = try await sharedChat(world, a, b)
            var open: Set<UUID> = [chat.id]
            b.engine.busyConversations = { open }

            a.device.extend(chat, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            await a.pass()
            let waiting = await b.pass()
            #expect(waiting.downloaded == 0)
            #expect(waiting.waiting == 1)
            #expect(copy.messageCount == 2)

            // The user leaves the chat: now it is brought up to date.
            open = []
            #expect(await b.pass().downloaded == 1)
            #expect(copy.messageCount == 4)

            // What the user writes in the open chat still goes out.
            open = [chat.id]
            b.device.extend(copy, question: "Und zurück?", answer: "Um 23:40.")
            #expect(await b.pass().uploaded == 1)
            #expect(await a.pass().downloaded == 1)

            // Deleted elsewhere while open here: it stays until it is closed.
            a.device.manager.deleteConversation(chat)
            await a.pass()
            let held = await b.pass()
            #expect(held.deletedHere == 0)
            #expect(held.waiting == 1)
            #expect(b.device.chat(copy.id) != nil)
            open = []
            #expect(await b.pass().deletedHere == 1)
            #expect(b.device.chat(copy.id) == nil)
        }
    }

    @Test func aChatWaitsForItsProject() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let folder = a.device.manager.createFolder(name: "Umzug")
            await a.pass()
            let projectFile = try #require(world.recordFiles.first)
            let chat = a.device.addChat("Kartons", folder: folder)
            await a.pass()

            // The project's file is only half there.
            let whole = try Data(contentsOf: world.url(projectFile))
            try whole.prefix(20).write(to: world.url(projectFile))
            let first = await b.pass()
            #expect(first.waiting == 2)
            // Not filed under a folder that does not exist, where no list
            // would show it.
            #expect(b.device.chat(chat.id) == nil)

            try whole.write(to: world.url(projectFile))
            #expect(await b.pass().downloaded == 2)
            #expect(b.device.chat(chat.id)?.folderId == folder.id)
            #expect(b.device.manager.folders.map(\.name) == ["Umzug"])
        }
    }

    @Test func aChatWhoseProjectIsNowhereComesWithoutOneAndMovesInWhenItTurnsUp() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let folder = a.device.manager.createFolder(name: "Umzug")
            await a.pass()
            let projectFile = try #require(world.recordFiles.first)
            let chat = a.device.addChat("Kartons", folder: folder)
            await a.pass()
            let saved = try Data(contentsOf: world.url(projectFile))
            try FileManager.default.removeItem(at: world.url(projectFile))

            #expect(await b.pass().downloaded == 1)
            let copy = try #require(b.device.chat(chat.id))
            #expect(copy.folderId == nil)
            // It is not sent back that way: on A the chat stays filed.
            #expect(await b.pass().uploaded == 0)
            #expect(await b.pass().changedSomething == false)

            try saved.write(to: world.url(projectFile))
            await b.pass()
            #expect(copy.folderId == folder.id)
            await world.settle()
            #expect(chat.folderId == folder.id)
            #expect(a.snapshot == b.snapshot)
        }
    }

    // MARK: - Incognito

    @Test func anIncognitoChatNeverLeavesTheDevice() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let secret = a.device.manager.createConversation(title: "Geschenk für Mara", isIncognito: true)
            _ = a.device.manager.addMessage(to: secret, role: .user, content: "Ideen für ein Geschenk?")
            let blank = a.device.manager.createConversation()
            #expect(await a.pass().uploaded == 0)
            #expect(world.recordFiles.isEmpty)

            // A chat made incognito after it was synced stops being synced;
            // it is not deleted from the other device behind the user's back.
            let (chat, copy) = try await sharedChat(world, a, b)
            a.device.manager.setIncognito(true, for: chat)
            a.device.extend(chat, question: "Noch etwas Geheimes?", answer: "Ja.")
            let report = await a.pass()
            #expect(report.uploaded == 0)
            #expect(report.deletedThere == 0)
            #expect(await b.pass().changedSomething == false)
            #expect(copy.messageCount == 2)
            #expect(b.device.chat(secret.id) == nil)
            #expect(b.device.chat(blank.id) == nil)
        }
    }

    // MARK: - Switching sync off

    @Test func switchingSyncOffLeavesEverythingWhereItIs() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            _ = try await a.device.seedRichData()
            await a.pass()
            await b.pass()
            let onA = a.device.snapshot()
            let onB = b.device.snapshot()
            let files = world.fileNames

            // Off on A, keeping the cloud copy.
            a.engine.forgetState()
            #expect(!a.engine.hasSyncedBefore)
            #expect(a.device.snapshot() == onA)
            #expect(world.fileNames == files)
            #expect(await b.pass().changedSomething == false)
            #expect(b.device.snapshot() == onB)

            // And on again: the same data is recognised, not doubled.
            let again = await a.pass()
            #expect(again.uploaded == 0)
            #expect(again.downloaded == 0)
            #expect(again.merged == 0)
            #expect(a.device.snapshot() == onA)
            #expect(world.fileNames == files)
            #expect(a.engine.hasSyncedBefore)
        }
    }

    @Test func removingTheCloudCopyStopsTheOtherDevicesAndKeepsTheirData() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            let c = await world.addDevice()
            _ = try await a.device.seedRichData()
            await world.settle()
            let onA = a.device.snapshot()
            let onB = b.device.snapshot()
            // C was offline through all of what follows.
            await c.cloud.setOffline(true)

            try await a.engine.removeCloudCopy()
            #expect(world.fileNames == [SyncEnvelope.resetName])
            #expect(world.keychain.count == 0)
            #expect(a.device.snapshot() == onA)

            // B finds the folder emptied on purpose: it stops, and does not
            // fill it again. Everything on B is still there.
            #expect(await b.sync() == .resetElsewhere)
            #expect(world.fileNames == [SyncEnvelope.resetName])
            #expect(b.device.snapshot() == onB)

            // The user switches sync on again, on B first: a new key, a
            // new copy.
            b.device.memory.remember("Ich trinke Tee")
            let fresh = await b.pass()
            #expect(fresh.uploaded == 9)
            #expect(world.keychain.count == 1)
            // A joins again and gets what B added; nothing is doubled.
            let joining = await a.pass()
            #expect(joining.downloaded == 1)
            #expect(joining.uploaded == 0)
            #expect(a.snapshot == b.snapshot)
            #expect(a.device.snapshot().conversations == onA.conversations)

            // C comes back much later: it was told to stop, too.
            await c.cloud.setOffline(false)
            let onC = c.device.snapshot()
            #expect(await c.sync() == .resetElsewhere)
            #expect(c.device.snapshot() == onC)
        }
    }

    // MARK: - Never guessing

    @Test func aStoreThatDidNotLoadIsNeverTakenForDeletedData() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            let b = await world.addDevice()
            a.device.memory.remember("Ich wohne in Lindau")
            a.device.addChat("Reise nach Bregenz")
            await a.pass()
            await b.pass()
            let files = try world.fileNames.map { try Data(contentsOf: world.url($0)) }

            // On the next launch the memory file does not read: the list in
            // memory is empty, though nothing was deleted.
            let memoryDirectory = a.device.fileURL("memory-broken")
            try FileManager.default.createDirectory(at: memoryDirectory, withIntermediateDirectories: true)
            try Data("{ not json".utf8).write(to: memoryDirectory.appendingPathComponent("facts.json"))
            let broken = MemoryStore(directory: memoryDirectory, defaults: a.device.defaults)
            #expect(broken.loadFailed)
            #expect(broken.facts.isEmpty)
            let stores = UserDataStores(
                conversations: a.device.manager, memory: broken, projects: a.device.projects,
                personas: a.device.personas, library: a.device.library, recordings: a.device.recordings,
                documentsDirectory: a.device.documentsDirectory, defaults: a.device.defaults)
            let engine = SyncEngine(
                stores: stores, transport: a.cloud, keys: world.keychain, stateDirectory: a.device.fileURL("sync-state"))

            #expect(await engine.syncOnce() == .localDataUnreadable)
            #expect(await engine.syncOnce(fullScan: true) == .localDataUnreadable)
            #expect(try world.fileNames.map { try Data(contentsOf: world.url($0)) } == files)
            #expect(await b.pass().changedSomething == false)
            #expect(b.device.memory.facts.map(\.text) == ["Ich wohne in Lindau"])
        }
    }

    // MARK: - With the running app

    nonisolated private static var liveFolder: String? {
        ProcessInfo.processInfo.environment["AIG_SYNC_E2E_FOLDER"]
    }

    /// A second device for the UI test of sync through a folder
    /// (TEST_RUNNER_AIG_SYNC_E2E_FOLDER=<the folder the app synced to>):
    /// it takes what the app uploaded, and leaves a chat for the app to
    /// find. Skipped in an ordinary run.
    @Test(.enabled(if: SyncEngineTests.liveFolder != nil))
    func aSecondDeviceSyncsWithTheRunningApp() async throws {
        let folder = URL(fileURLWithPath: try #require(Self.liveFolder), isDirectory: true)
        let device = await DeviceHarness()
        defer { device.cleanUp() }
        let engine = SyncEngine(
            stores: device.stores,
            transport: LocalFolderTransport(folder: folder),
            keys: DebugFolderSyncKeys(folder: folder.appendingPathExtension("keys")),
            stateDirectory: device.fileURL("sync-state"))

        guard case .synced(let first) = await engine.syncOnce() else {
            Issue.record("the folder the app synced to could not be synced with")
            return
        }
        #expect(first.downloaded > 0)
        #expect(first.uploaded == 0)
        #expect(device.manager.folders.contains { $0.name == "Reise an den Bodensee" })
        let chat = try #require(device.manager.conversations.first { $0.title.hasPrefix("Was steht in der Buchung") })
        #expect(chat.messageCount == 4)
        #expect(chat.branches.count == 1)
        // Its picture and its document came with it.
        let record = try #require(device.stores.conversationRecord(chat.id))
        #expect(!record.pictureIds.isEmpty)
        #expect(record.pictureIds.allSatisfy { device.stores.hasPicture($0) })
        #expect(record.documentIds.allSatisfy { device.stores.hasDocument($0) })
        // The incognito chat stayed in the app.
        #expect(!device.manager.conversations.contains { $0.title == "Geschenk für Mara" })
        #expect(device.memory.facts.contains { $0.text == "Ich wohne in Lindau" })

        device.addChat("Gruß aus Konstanz", question: "Wie ist das Wetter in Konstanz?", answer: "Sonnig, 21 Grad.")
        device.memory.remember("Ich bin gerade in Konstanz")
        guard case .synced(let second) = await engine.syncOnce() else {
            Issue.record("the second device could not send its chat")
            return
        }
        #expect(second.uploaded == 2)
    }

    @Test func twoPassesAtOnceDoNotRunIntoEachOther() async throws {
        try await withSyncWorld { world in
            let a = await world.addDevice()
            _ = try await a.device.seedRichData()
            async let first = a.engine.syncOnce()
            async let second = a.engine.syncOnce()
            let outcomes = await [first, second]
            let reports = outcomes.compactMap { outcome -> SyncEngine.Report? in
                if case .synced(let report) = outcome { return report }
                return nil
            }
            #expect(reports.count == 2)
            #expect(reports.map(\.uploaded).reduce(0, +) == 8)
            #expect(world.recordFiles.count == 8)
        }
    }
}
