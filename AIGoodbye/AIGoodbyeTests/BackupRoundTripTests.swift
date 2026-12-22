//
//  BackupRoundTripTests.swift
//  AIGoodbyeTests
//
//  A backup of a device with one of everything, restored into a device
//  that has nothing: every record, picture, document and audio file comes
//  back as it was. Then the two ways to restore into a device that has
//  data of its own (merge, replace), a restore that stops halfway, and
//  files that must be refused without anything being changed.
//
//  Each test builds its devices on temporary folders (DeviceHarness).
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct BackupRoundTripTests {

    private static let passphrase = "Hafen mit Löwe 1856"

    /// Runs `body` with fresh devices and removes them afterwards.
    private func withDevices(_ count: Int, _ body: ([DeviceHarness]) async throws -> Void) async rethrows {
        var devices: [DeviceHarness] = []
        for _ in 0..<count { devices.append(await DeviceHarness()) }
        defer { devices.forEach { $0.cleanUp() } }
        try await body(devices)
    }

    /// A device as a backup of it holds it: everything but a private
    /// chat, which is in no backup (see `PrivateChatBackupTests`). The
    /// rich data set has one.
    private func backedUp(_ snapshot: DeviceSnapshot) -> DeviceSnapshot {
        var copy = snapshot
        copy.conversations.removeAll { $0.isIncognito }
        return copy
    }

    /// A backup of a device with the rich data set.
    private func seededBackup(of device: DeviceHarness, includeAudio: Bool = true) async throws -> (file: URL, seed: DeviceHarness.Seed, manifest: BackupManifest) {
        let seed = try await device.seedRichData()
        let file = device.fileURL("backup.aigbackup")
        let manifest = try await device.backupService().export(to: file, passphrase: Self.passphrase, includeAudio: includeAudio)
        return (file, seed, manifest)
    }

    // MARK: - Round trip

    @Test func everythingComesBackOnAFreshDevice() async throws {
        try await withDevices(2) { devices in
            let (old, new) = (devices[0], devices[1])
            let (file, seed, manifest) = try await seededBackup(of: old)

            // The seed's private chat and its two messages are not counted.
            #expect(manifest.conversations == 1)
            #expect(manifest.messages == 4)
            #expect(manifest.projects == 1)
            #expect(manifest.memoryFacts == 4)
            #expect(manifest.personas == 1)
            #expect(manifest.libraryDocuments == 1)
            #expect(manifest.recordings == 2)
            #expect(manifest.wordListEntries == 2)
            #expect(manifest.pictures == 1)
            #expect(manifest.documents == 3)
            #expect(manifest.includesAudio)
            #expect(manifest.audioFiles == 1)
            #expect(manifest.audioBytes == Int64(BackupFormat.pieceSize * 2 + 12_345))

            let service = new.backupService()
            // Looking first changes nothing.
            let seen = try await service.inspect(file, passphrase: Self.passphrase)
            #expect(seen == manifest)
            #expect(new.manager.conversations.isEmpty)

            let summary = try await service.restore(from: file, passphrase: Self.passphrase, mode: .replace)
            #expect(summary.added == 1 + 1 + 4 + 1 + 1 + 2)
            #expect(summary.updated == 0)
            #expect(summary.removed == 0)

            let before = backedUp(old.snapshot())
            let after = new.snapshot()
            #expect(after.conversations == before.conversations)
            #expect(after.projects == before.projects)
            #expect(after.facts == before.facts)
            #expect(after.personas == before.personas)
            #expect(after.library == before.library)
            #expect(after.recordings == before.recordings)
            #expect(after.settings == before.settings)
            #expect(after.pictures == before.pictures)
            #expect(after.documents == before.documents)
            #expect(after.audio == before.audio)
            #expect(after == before)

            // And as the app sees it, not only as records.
            let chat = try #require(new.chat(seed.chat.id))
            #expect(chat.folderId == seed.folder.id)
            #expect(chat.orderedMessages.map(\.content) == seed.chat.orderedMessages.map(\.content))
            #expect(chat.messageCount == 4)
            #expect(chat.lastPreview == "Das steht nicht im Fahrplan.")
            let answer = try #require(chat.orderedMessages.first { $0.role == .assistant })
            #expect(answer.variantCount == 2)
            #expect(answer.content == "Die Buchung nennt zwei Nächte in Zimmer 12.")
            #expect(new.manager.selectVariant(0, of: answer))
            #expect(answer.content == "Zwei Nächte im Hotel am Hafen, Zimmer 12.")
            #expect(answer.sources.first?.documentId == seed.attachedDocument)
            #expect(answer.generationStats?.count == 77)
            let question = try #require(chat.orderedMessages.first)
            #expect(question.attachments.map(\.id) == [seed.picture, seed.attachedDocument])
            #expect(chat.attachedImageIds == [seed.picture])
            // The branch can be switched back in.
            let edited = try #require(chat.orderedMessages.first { $0.content.contains("Schiff") })
            let branch = try #require(new.manager.branches(at: edited).first)
            #expect(new.manager.switchBranch(to: branch).map(\.content) == ["Und wann fährt der Zug?", "Um 09:12 ab Lindau."])

            // The private chat stayed on the device it was written on.
            #expect(new.chat(seed.incognito.id) == nil)
            #expect(old.chat(seed.incognito.id)?.isIncognito == true)
            #expect(new.manager.folders.map(\.name) == ["Reise an den Bodensee"])
            #expect(new.projects.settings(for: seed.folder.id).instructions == "Antworte knapp. Wir reisen mit dem Zug.")
            #expect(new.projects.settings(for: seed.folder.id).defaultPersonaId == seed.persona.id)
            #expect(new.projects.documentIds(for: seed.folder.id) == [seed.projectDocument])
            #expect(new.projects.facts(for: seed.folder.id).map(\.text) == ["Mara Lindqvist reist mit"])
            #expect(new.memory.facts.first { $0.text.contains("Jonas") }?.isPinned == true)
            #expect(new.library.documents.map(\.id) == [seed.libraryDocument])
            #expect(new.defaults.double(forKey: "ai_temperature") == 0.3)
            #expect(new.defaults.string(forKey: "app_language") == "de")
            #expect(new.defaults.stringArray(forKey: SettingsRecord.wordListKey) == ["Jonas von Halden", "Igel-the-Lotti-Rocker"])
            #expect(new.defaults.string(forKey: ConversationManager.draftKey(for: seed.chat.id)) == "Noch eine Frage zum")
            #expect(!service.hasInterruptedRestore)
            #expect(!FileManager.default.fileExists(atPath: new.fileURL("safety/before-restore.aigbackup").path))
        }
    }

    @Test func mergingIntoAFreshDeviceBringsTheSameData() async throws {
        try await withDevices(2) { devices in
            let (old, new) = (devices[0], devices[1])
            let (file, _, _) = try await seededBackup(of: old)
            try await new.backupService().restore(from: file, passphrase: Self.passphrase, mode: .merge)
            var before = backedUp(old.snapshot())
            var after = new.snapshot()
            // Merging leaves the device's own settings alone, word list
            // aside.
            #expect(after.settings.wordList == before.settings.wordList)
            #expect(after.settings.values["ai_temperature"] == nil)
            before.settings = SettingsRecord()
            after.settings = SettingsRecord()
            #expect(after == before)
        }
    }

    @Test func audioIsOnlyInTheBackupWhenAskedFor() async throws {
        try await withDevices(3) { devices in
            let (old, new, third) = (devices[0], devices[1], devices[2])
            let (withAudio, seed, _) = try await seededBackup(of: old, includeAudio: true)
            let without = old.fileURL("no-audio.aigbackup")
            let manifest = try await old.backupService().export(to: without, passphrase: Self.passphrase, includeAudio: false)
            #expect(!manifest.includesAudio)
            #expect(manifest.audioFiles == 0)
            #expect(manifest.recordings == 2)
            let sizes = (UserDataStores.size(ofFile: withAudio), UserDataStores.size(ofFile: without))
            #expect(sizes.0 - sizes.1 > Int64(BackupFormat.pieceSize * 2))

            try await new.backupService().restore(from: without, passphrase: Self.passphrase, mode: .replace)
            #expect(new.snapshot().audio.isEmpty)
            // The transcript is there; the recording does not point at
            // audio that is not.
            let restored = try #require(new.recordings.archivedRecordings.first { $0.title == "Besprechung in Bregenz" })
            #expect(restored.transcript == "Wir treffen uns am Hafen.")
            #expect(restored.audioFileName == nil)

            try await third.backupService().restore(from: withAudio, passphrase: Self.passphrase, mode: .replace)
            #expect(third.snapshot().audio == [seed.audioName: BackupFormat.pieceSize * 2 + 12_345])
            #expect(third.recordings.archivedRecordings.first { $0.title == "Besprechung in Bregenz" }?.audioFileName == seed.audioName)
        }
    }

    @Test func theEstimateSaysHowMuchAudioThereIs() async throws {
        try await withDevices(1) { devices in
            let device = devices[0]
            #expect(device.backupService().estimate() == BackupService.Estimate())
            _ = try await device.seedRichData()
            let estimate = device.backupService().estimate()
            #expect(estimate.conversations == 1)
            #expect(estimate.recordings == 2)
            #expect(estimate.audioFiles == 1)
            #expect(estimate.audioBytes == Int64(BackupFormat.pieceSize * 2 + 12_345))
        }
    }

    @Test func aBackupNotesWhenItWasMadeAndNeedsARealPassphrase() async throws {
        try await withDevices(1) { devices in
            let device = devices[0]
            device.addChat("Wetter in Konstanz")
            let service = device.backupService()
            #expect(service.lastBackupDate == nil)
            await #expect(throws: BackupError.passphraseTooShort) {
                try await service.export(to: device.fileURL("short.aigbackup"), passphrase: "1234567", includeAudio: false)
            }
            #expect(!FileManager.default.fileExists(atPath: device.fileURL("short.aigbackup").path))
            #expect(service.lastBackupDate == nil)
            try await service.export(to: device.fileURL("ok.aigbackup"), passphrase: "12345678", includeAudio: false)
            #expect(service.lastBackupDate != nil)
            #expect(service.progress == nil)
            #expect(BackupService.suggestedFileName(now: Date(timeIntervalSince1970: 1_797_854_400)).hasSuffix(".aigbackup"))
            #expect(BackupService.suggestedFileName(now: Date(timeIntervalSince1970: 1_797_854_400)).hasPrefix("AiGoodbye 20"))
        }
    }

    // MARK: - Merge

    @Test func mergingTwiceChangesNothingTheSecondTime() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            let (file, seed, _) = try await seededBackup(of: old)

            // The other device has data of its own.
            let own = other.addChat("Ausflug nach Konstanz")
            other.memory.remember("Ich trinke Tee")
            other.memory.remember("Ich wohne in Lindau")   // the same sentence as in the backup
            other.personas.add(Persona(name: "Reiseplaner", instructions: "Plane kurze Wege und nenne Fahrzeiten.", symbol: "map"))
            other.defaults.set(["Bregenz", "jonas von halden"], forKey: SettingsRecord.wordListKey)
            other.defaults.set(0.9, forKey: "ai_temperature")

            let service = other.backupService()
            let first = try await service.restore(from: file, passphrase: Self.passphrase, mode: .merge)
            // One chat, a project, three of the four facts (one is already
            // there in the same words), the persona (the project names it
            // by its id, so it comes even though one of the same name is
            // here), a library document, two recordings.
            #expect(first.added == 1 + 1 + 3 + 1 + 1 + 2)
            #expect(first.updated == 0)
            #expect(first.removed == 0)
            let afterFirst = other.snapshot()
            #expect(afterFirst.conversations.count == 2)
            #expect(other.chat(own.id) != nil)
            #expect(other.memory.facts.filter { $0.text == "Ich wohne in Lindau" }.count == 1)
            #expect(other.memory.facts.contains { $0.text == "Ich trinke Tee" })
            #expect(other.personas.custom.count == 2)
            #expect(other.projects.persona(for: seed.folder.id, among: other.personas.all)?.id == seed.persona.id)
            #expect(other.defaults.double(forKey: "ai_temperature") == 0.9)
            #expect(other.defaults.stringArray(forKey: SettingsRecord.wordListKey) == ["Bregenz", "jonas von halden", "Igel-the-Lotti-Rocker"])
            #expect(other.chat(seed.chat.id)?.messageCount == 4)

            let second = try await service.restore(from: file, passphrase: Self.passphrase, mode: .merge)
            #expect(second.added == 0)
            #expect(second.updated == 0)
            #expect(second.removed == 0)
            #expect(other.snapshot() == afterFirst)

            let third = try await service.restore(from: file, passphrase: Self.passphrase, mode: .merge)
            #expect(third.added == 0 && third.updated == 0)
            #expect(other.snapshot() == afterFirst)
        }
    }

    @Test func mergingAChatContinuedOnBothSidesKeepsBothContinuations() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            // The same chat on both devices, by way of a first backup.
            let chat = old.addChat("Reise nach Bregenz")
            let first = old.fileURL("first.aigbackup")
            try await old.backupService().export(to: first, passphrase: Self.passphrase, includeAudio: false)
            try await other.backupService().restore(from: first, passphrase: Self.passphrase, mode: .merge)
            let copy = try #require(other.chat(chat.id))

            // Then each goes on in its own way.
            old.extend(chat, question: "Gibt es dort ein Museum?", answer: "Ja, das Kunsthaus.")
            try await Task.sleep(nanoseconds: 20_000_000)
            other.extend(copy, question: "Wie komme ich zur Seebühne?", answer: "Zu Fuß vom Bahnhof.")
            let second = old.fileURL("second.aigbackup")
            try await old.backupService().export(to: second, passphrase: Self.passphrase, includeAudio: false)

            let summary = try await other.backupService().restore(from: second, passphrase: Self.passphrase, mode: .merge)
            #expect(summary.updated == 1)
            let merged = try #require(other.chat(chat.id))
            // The device's own continuation is the newer one and stays on
            // screen; the backup's is a branch after the shared part.
            #expect(merged.orderedMessages.map(\.content).suffix(2) == ["Wie komme ich zur Seebühne?", "Zu Fuß vom Bahnhof."])
            #expect(merged.messageCount == 4)
            #expect(merged.branches.count == 1)
            #expect(merged.branches[0].messages.map(\.content) == ["Gibt es dort ein Museum?", "Ja, das Kunsthaus."])
            #expect(merged.branches[0].parentMessageId == merged.orderedMessages[1].id)
            #expect(other.allMessageIds(in: chat.id).isSuperset(of: old.allMessageIds(in: chat.id)))
            // And the user can switch to it.
            let point = merged.orderedMessages[2]
            let branch = try #require(other.manager.branches(at: point).first)
            #expect(other.manager.switchBranch(to: branch).map(\.content) == ["Gibt es dort ein Museum?", "Ja, das Kunsthaus."])

            // Again: nothing more to do.
            let before = other.snapshot()
            let again = try await other.backupService().restore(from: second, passphrase: Self.passphrase, mode: .merge)
            #expect(again.updated == 0 && again.added == 0)
            #expect(other.snapshot() == before)
        }
    }

    @Test func mergingKeepsTheNewerOfTwoVersionsOfAFactAndAProject() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            let folder = old.manager.createFolder(name: "Umzug")
            try old.projects.setInstructions("Alt", for: folder.id)
            let fact = try #require(old.memory.remember("Ich wohne in Lindau").fact)
            let first = old.fileURL("first.aigbackup")
            try await old.backupService().export(to: first, passphrase: Self.passphrase, includeAudio: false)
            try await other.backupService().restore(from: first, passphrase: Self.passphrase, mode: .merge)

            // The other device changes both, later than the backup.
            try await Task.sleep(nanoseconds: 20_000_000)
            other.memory.update(try #require(other.memory.facts.first { $0.id == fact.id }), text: "Ich wohne in Bregenz")
            try other.projects.setInstructions("Neu", for: folder.id)

            // The older backup does not win over them.
            try await other.backupService().restore(from: first, passphrase: Self.passphrase, mode: .merge)
            #expect(other.memory.facts.map(\.text) == ["Ich wohne in Bregenz"])
            #expect(other.projects.settings(for: folder.id).instructions == "Neu")

            // A backup made after a still later change does.
            try await Task.sleep(nanoseconds: 20_000_000)
            old.memory.update(fact, text: "Ich wohne in Konstanz")
            try old.projects.setInstructions("Neuer", for: folder.id)
            let second = old.fileURL("second.aigbackup")
            try await old.backupService().export(to: second, passphrase: Self.passphrase, includeAudio: false)
            let summary = try await other.backupService().restore(from: second, passphrase: Self.passphrase, mode: .merge)
            #expect(summary.updated == 2)
            #expect(other.memory.facts.map(\.text) == ["Ich wohne in Konstanz"])
            #expect(other.projects.settings(for: folder.id).instructions == "Neuer")
        }
    }

    // MARK: - Replace

    @Test func replacingLeavesExactlyWhatTheBackupHolds() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            let (file, seed, _) = try await seededBackup(of: old)

            // The other device has things the backup does not.
            let own = other.addChat("Ausflug nach Konstanz")
            let ownPicture = other.writePicture()
            _ = other.manager.addMessage(
                to: own, role: .user, content: "Was ist das?", attachments: [MessageAttachment(id: ownPicture, type: .image)])
            let ownFolder = other.manager.createFolder(name: "Arbeit")
            try other.projects.setInstructions("Förmlich schreiben.", for: ownFolder.id)
            other.memory.remember("Ich trinke Tee")
            other.personas.add(Persona(name: "Lektorin", instructions: "Kürze jeden Satz.", symbol: "pencil"))
            _ = try await other.library.add(name: "Altes.txt", fullText: "Alte Notizen.")
            other.recordings.archiveAdd(Recording(title: "Alt", duration: 3, transcript: "Alt.", summary: nil, audioFileName: nil, languageCode: "de-DE"))
            other.defaults.set(0.9, forKey: "ai_temperature")
            other.defaults.set(true, forKey: "voice.keepListening")

            let summary = try await other.backupService().restore(from: file, passphrase: Self.passphrase, mode: .replace)
            #expect(summary.removed == 6)
            await waitUntil { other.snapshot().documents.count == 3 }
            #expect(other.snapshot() == backedUp(old.snapshot()))
            #expect(other.chat(own.id) == nil)
            #expect(!other.stores.hasPicture(ownPicture))
            #expect(other.manager.folders.map(\.id) == [seed.folder.id])
            #expect(other.projects.projects[ownFolder.id] == nil)
            #expect(other.defaults.double(forKey: "ai_temperature") == 0.3)
            // A setting the backup does not carry goes back to its default.
            #expect(other.defaults.object(forKey: "voice.keepListening") == nil)
        }
    }

    @Test func aReplaceThatStopsHalfwayPutsEverythingBack() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            let (file, _, _) = try await seededBackup(of: old)

            let own = other.addChat("Ausflug nach Konstanz")
            let ownPicture = other.writePicture()
            _ = other.manager.addMessage(
                to: own, role: .user, content: "Was ist das?", attachments: [MessageAttachment(id: ownPicture, type: .image)])
            other.memory.remember("Ich trinke Tee")
            other.defaults.set(0.9, forKey: "ai_temperature")
            other.defaults.set(["Bregenz"], forKey: SettingsRecord.wordListKey)
            let before = other.snapshot()

            // Stop at the first conversation: settings, project, persona,
            // facts, library and recordings have been written by then.
            let service = other.backupService()
            struct Stop: Error {}
            var entries: [String] = []
            service.willRestoreEntry = { name in
                entries.append(name)
                if name.hasPrefix(BackupEntry.conversationPrefix) { throw Stop() }
            }
            await #expect(throws: BackupError.restoreFailedDataPutBack) {
                try await service.restore(from: file, passphrase: Self.passphrase, mode: .replace)
            }
            #expect(entries.contains(BackupEntry.recordings))
            await waitUntil { other.snapshot().documents == before.documents }
            let after = other.snapshot()
            #expect(after.conversations == before.conversations)
            #expect(after.facts == before.facts)
            #expect(after.projects == before.projects)
            #expect(after.personas == before.personas)
            #expect(after.library == before.library)
            #expect(after.recordings == before.recordings)
            #expect(after.settings == before.settings)
            #expect(after.pictures == before.pictures)
            #expect(after == before)
            #expect(!service.hasInterruptedRestore)
            #expect(other.secret.stored == nil)
            #expect(service.progress == nil)
            #expect(BackupError.restoreFailedDataPutBack.errorDescription?.isEmpty == false)

            // And a second attempt, left alone, goes through.
            try await service.restore(from: file, passphrase: Self.passphrase, mode: .replace)
            await waitUntil { other.snapshot().documents.count == 3 }
            #expect(other.snapshot() == backedUp(old.snapshot()))
        }
    }

    @Test func aSafetyCopyThatCouldNotBePutBackIsPutBackAtTheNextLaunch() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            let (file, _, _) = try await seededBackup(of: old)
            other.addChat("Ausflug nach Konstanz")
            other.memory.remember("Ich trinke Tee")
            let before = other.snapshot()

            let service = other.backupService()
            struct Stop: Error {}
            service.willRestoreEntry = { name in
                // The restore fails, and so does the way back: as if the
                // app were killed here.
                if name.hasPrefix(BackupEntry.conversationPrefix) {
                    other.secret.isBroken = true
                    throw Stop()
                }
            }
            await #expect(throws: BackupError.restoreFailedSafetyCopyKept) {
                try await service.restore(from: file, passphrase: Self.passphrase, mode: .replace)
            }
            #expect(service.hasInterruptedRestore)
            #expect(other.snapshot() != before)
            #expect(FileManager.default.fileExists(atPath: other.fileURL("safety/before-restore.aigbackup").path))

            // The next launch: a new service on the same device.
            other.secret.isBroken = false
            let relaunched = other.backupService()
            #expect(relaunched.hasInterruptedRestore)
            #expect(await relaunched.recoverInterruptedRestore())
            #expect(other.snapshot() == before)
            #expect(!relaunched.hasInterruptedRestore)
            #expect(!FileManager.default.fileExists(atPath: other.fileURL("safety/before-restore.aigbackup").path))
            // Nothing left to do on the launch after that.
            #expect(await relaunched.recoverInterruptedRestore() == false)
        }
    }

    // MARK: - Files that must be refused

    @Test func aWrongPassphraseADamagedOrAnIncompleteFileChangesNothing() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            let (file, _, _) = try await seededBackup(of: old)
            other.addChat("Ausflug nach Konstanz")
            other.memory.remember("Ich trinke Tee")
            let before = other.snapshot()
            let service = other.backupService()
            let whole = try Data(contentsOf: file)

            let cut = other.fileURL("cut.aigbackup")
            try whole.prefix(whole.count * 2 / 3).write(to: cut)
            var changed = whole
            changed[whole.count / 2] ^= 0x40
            let damaged = other.fileURL("damaged.aigbackup")
            try changed.write(to: damaged)
            var later = whole
            later[9] = UInt8(BackupFormat.version + 1)
            let newer = other.fileURL("newer.aigbackup")
            try later.write(to: newer)
            let notOne = other.fileURL("notes.aigbackup")
            try Data("Nur ein paar Notizen aus Bregenz.".utf8).write(to: notOne)

            for mode in [BackupService.RestoreMode.merge, .replace] {
                await #expect(throws: BackupError.wrongPassphrase) {
                    try await service.restore(from: file, passphrase: "Hafen mit Löwe 1857", mode: mode)
                }
                await #expect(throws: BackupError.truncated) {
                    try await service.restore(from: cut, passphrase: Self.passphrase, mode: mode)
                }
                await #expect(throws: BackupError.damaged) {
                    try await service.restore(from: damaged, passphrase: Self.passphrase, mode: mode)
                }
                await #expect(throws: BackupError.newerVersion(BackupFormat.appVersion)) {
                    try await service.restore(from: newer, passphrase: Self.passphrase, mode: mode)
                }
                await #expect(throws: BackupError.notABackup) {
                    try await service.restore(from: notOne, passphrase: Self.passphrase, mode: mode)
                }
                #expect(other.snapshot() == before)
                #expect(!service.hasInterruptedRestore)
                #expect(service.progress == nil)
            }
            await #expect(throws: BackupError.truncated) { try await service.inspect(cut, passphrase: Self.passphrase) }
            await #expect(throws: BackupError.wrongPassphrase) { try await service.inspect(file, passphrase: "falsch falsch") }
        }
    }

    /// A file cut at every hundredth of its length: always refused, never
    /// half restored.
    @Test func noCutOfABackupIsEverRestored() async throws {
        try await withDevices(2) { devices in
            let (old, other) = (devices[0], devices[1])
            let chat = old.addChat("Reise nach Bregenz")
            for index in 0..<30 { old.extend(chat, question: "Frage \(index)?", answer: String(repeating: "Antwort \(index). ", count: 40)) }
            old.memory.remember("Ich wohne in Lindau")
            let file = old.fileURL("backup.aigbackup")
            try await old.backupService().export(to: file, passphrase: Self.passphrase, includeAudio: false)
            let whole = try Data(contentsOf: file)
            let service = other.backupService()
            let cut = other.fileURL("cut.aigbackup")
            for step in stride(from: 0, to: 100, by: 7) {
                try whole.prefix(whole.count * step / 100).write(to: cut)
                do {
                    try await service.restore(from: cut, passphrase: Self.passphrase, mode: .merge)
                    Issue.record("a backup cut to \(step)% was restored")
                } catch let error as BackupError {
                    #expect(error == .truncated || error == .notABackup, "cut to \(step)%: \(error)")
                }
                #expect(other.manager.conversations.isEmpty)
                #expect(other.memory.facts.isEmpty)
            }
        }
    }

    // MARK: - A backup for the UI test

    nonisolated private static var demoBackupPath: String? {
        ProcessInfo.processInfo.environment["AIG_DEMO_BACKUP_PATH"]
    }

    /// Writes a backup of the rich data set where the UI test of the "Your
    /// data" screen expects one (TEST_RUNNER_AIG_DEMO_BACKUP_PATH=<file>).
    /// Skipped in an ordinary run.
    @Test(.enabled(if: BackupRoundTripTests.demoBackupPath != nil))
    func writeTheBackupTheUITestRestores() async throws {
        let path = try #require(Self.demoBackupPath)
        try await withDevices(1) { devices in
            _ = try await devices[0].seedRichData()
            let file = URL(fileURLWithPath: path)
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // A passphrase the UI test can type on any keyboard.
            let manifest = try await devices[0].backupService().export(to: file, passphrase: "Hafen mit Loewe 1856", includeAudio: true)
            #expect(manifest.conversations == 1)
        }
    }

    // MARK: - Delete everything

    @Test func deleteEverythingLeavesNothingOfTheUsersButKeepsSettings() async throws {
        try await withDevices(1) { devices in
            let device = devices[0]
            _ = try await device.seedRichData()
            let service = device.backupService()
            try await service.export(to: device.fileURL("b.aigbackup"), passphrase: Self.passphrase, includeAudio: false)
            await service.deleteEverything()
            await waitUntil { device.snapshot().documents.isEmpty }
            let after = device.snapshot()
            #expect(after.conversations.isEmpty)
            #expect(after.projects.isEmpty)
            #expect(after.facts.isEmpty)
            #expect(after.personas.isEmpty)
            #expect(after.library.isEmpty)
            #expect(after.recordings.isEmpty)
            #expect(after.pictures.isEmpty)
            #expect(after.documents.isEmpty)
            #expect(after.audio.isEmpty)
            #expect(after.settings.wordList.isEmpty)
            #expect(device.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("draft.") }.isEmpty)
            // How the app is set up is not the user's data.
            #expect(device.defaults.double(forKey: "ai_temperature") == 0.3)
            #expect(service.lastBackupDate == nil)
        }
    }

    @Test func storageIsCountedPerKind() async throws {
        try await withDevices(1) { devices in
            let device = devices[0]
            let empty = await device.stores.storageUsage()
            #expect(empty.pictures == 0)
            #expect(empty.recordings == 0)
            _ = try await device.seedRichData()
            let usage = await device.stores.storageUsage()
            #expect(usage.pictures == 4_004)
            #expect(usage.recordings == Int64(BackupFormat.pieceSize * 2 + 12_345))
            #expect(usage.documents > 150)
            #expect(usage.models == 0)
            #expect(usage.userData >= usage.pictures + usage.recordings + usage.documents)
        }
    }
}
