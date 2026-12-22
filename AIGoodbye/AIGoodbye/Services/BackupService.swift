//
//  BackupService.swift
//  AIGoodbye
//
//  Back up everything the user created into one encrypted file, and bring
//  such a file back.
//
//  A backup holds conversations (messages, answer versions, branches),
//  their pictures and documents, projects, memory, personas, the Knowledge
//  Library, the word list, recordings (their audio only when asked for) and
//  settings. Never a model: those are downloaded again.
//
//  Restoring always reads the whole file first and checks every piece of
//  it, so a damaged or incomplete backup is refused before anything on the
//  device changes. Then either:
//
//  - merge: what the backup has and the device has not is added; where
//    both have an item the newer one wins, and for a conversation changed
//    on both sides nothing is dropped (ConversationMerge). Restoring the
//    same file twice changes nothing the second time.
//  - replace: the device ends up holding exactly what the backup holds.
//    Before that, a safety copy of the current data is written; if the
//    restore stops halfway the safety copy is put back, in this run or, if
//    the app was killed, at the next launch (`recoverInterruptedRestore`).
//

import Foundation
import Combine
import Security
import UIKit
import os

// MARK: - Safety copy secret

/// Keeps the random passphrase of the safety copy between a restore and a
/// launch that may have to put the copy back.
@MainActor
protocol SafetySecretKeeping: AnyObject {
    func loadSecret() -> String?
    func saveSecret(_ secret: String?)
}

/// In the Keychain, on this device only.
@MainActor
final class KeychainSafetySecret: SafetySecretKeeping {
    private let key = "backup_safety_copy_secret"

    func loadSecret() -> String? { KeychainHelper.load(key: key) }

    func saveSecret(_ secret: String?) {
        if let secret {
            KeychainHelper.save(key: key, value: secret)
        } else {
            KeychainHelper.delete(key: key)
        }
    }
}

// MARK: - Service

@MainActor
final class BackupService: ObservableObject {
    nonisolated static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Backup")

    nonisolated enum Phase: Equatable, Sendable {
        case writing, checking, safetyCopy, restoring, puttingBack
    }

    nonisolated struct Progress: Equatable, Sendable {
        var phase: Phase
        /// 0...1, nil while the amount of work is not known.
        var fraction: Double?
    }

    nonisolated enum RestoreMode: Equatable, Sendable {
        case merge, replace
    }

    /// What a restore did, counted in items (a conversation, a fact, a
    /// project, a persona, a library document, a recording).
    nonisolated struct RestoreSummary: Equatable, Sendable {
        var added = 0
        var updated = 0
        var removed = 0
        var unchanged = 0
    }

    /// What a backup made now would hold.
    nonisolated struct Estimate: Equatable, Sendable {
        var conversations = 0
        var recordings = 0
        var audioFiles = 0
        var audioBytes: Int64 = 0
    }

    /// What is happening, for the screen; nil when nothing is.
    @Published private(set) var progress: Progress?

    let stores: UserDataStores
    private let safetyDirectory: URL
    private let secret: any SafetySecretKeeping

    /// Rounds of key derivation for a backup the user makes. Tests lower it
    /// so they do not spend a second per file.
    var rounds = BackupKDF.defaultRounds

    /// Called with the name of each entry before it is restored. Tests
    /// throw from it to stop a restore halfway.
    var willRestoreEntry: ((String) throws -> Void)?

    nonisolated static let lastBackupKey = "backup_last_date"
    private static let restoreInProgressKey = "backup_restore_in_progress"
    private static let safetyCopyName = "before-restore." + BackupFormat.fileExtension
    /// The safety copy's passphrase is 256 random bits; slowing down
    /// guesses at it would only slow down the restore.
    private static let safetyCopyRounds = BackupKDF.acceptedRounds.lowerBound

    init(stores: UserDataStores, safetyDirectory: URL? = nil, secret: (any SafetySecretKeeping)? = nil) {
        self.stores = stores
        self.safetyDirectory = safetyDirectory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AiGoodbyeSafetyCopy", isDirectory: true)
        self.secret = secret ?? KeychainSafetySecret()
    }

    var isRunning: Bool { progress != nil }

    /// When the user last made a backup on this device.
    var lastBackupDate: Date? {
        stores.defaults.object(forKey: Self.lastBackupKey) as? Date
    }

    // MARK: - Export

    func estimate() -> Estimate {
        var estimate = Estimate()
        estimate.conversations = stores.archivableConversationIds.count
        let recordings = stores.recordings.archivedRecordings
        estimate.recordings = recordings.count
        for name in recordings.compactMap(\.audioFileName) {
            let size = UserDataStores.size(ofFile: stores.recordings.audioDirectory.appendingPathComponent(name))
            if size > 0 {
                estimate.audioFiles += 1
                estimate.audioBytes += size
            }
        }
        return estimate
    }

    /// A file name for a backup made now: "AiGoodbye 2026-12-21.aigbackup".
    nonisolated static func suggestedFileName(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "AiGoodbye \(formatter.string(from: now))." + BackupFormat.fileExtension
    }

    /// Write a backup of everything to `url`.
    @discardableResult
    func export(to url: URL, passphrase: String, includeAudio: Bool) async throws -> BackupManifest {
        guard BackupPassphrase.isAcceptable(passphrase) else { throw BackupError.passphraseTooShort }
        guard !isRunning else { throw BackupError.busy }
        progress = Progress(phase: .writing, fraction: 0)
        defer { progress = nil }
        let manifest = try await write(to: url, passphrase: passphrase, rounds: rounds, includeAudio: includeAudio, phase: .writing)
        stores.defaults.set(Date(), forKey: Self.lastBackupKey)
        return manifest
    }

    private func write(
        to url: URL, passphrase: String, rounds: Int, includeAudio: Bool, phase: Phase
    ) async throws -> BackupManifest {
        let writer = BackupFileWriter()
        do {
            try await writer.open(url: url, passphrase: passphrase, rounds: rounds)

            // Without a private chat that happens to be open: it is not
            // written into any file, the safety copy of a restore included
            // (`UserDataStores.archivableConversationIds`).
            let conversationIds = stores.archivableConversationIds
            let projects = stores.projectRecords()
            let facts = stores.memory.facts
            let personas = stores.personaRecords()
            let library = stores.libraryRecords()
            let recordings = stores.recordings.archivedRecordings
            let settings = stores.settingsRecord()

            // What the conversations refer to, counted before anything is
            // written: the manifest goes first.
            var messages = 0
            var pictureIds = Set<UUID>()
            var documentIds = Set(library.map(\.id))
            documentIds.formUnion(projects.flatMap { $0.documents.map(\.id) })
            documentIds.formUnion(recordings.compactMap(\.libraryDocumentId))
            for id in conversationIds {
                guard let record = stores.conversationRecord(id), !record.isIncognito else { continue }
                messages += record.messages.count
                pictureIds.formUnion(record.pictureIds)
                documentIds.formUnion(record.documentIds)
            }
            let pictures = pictureIds.filter { stores.hasPicture($0) }.sorted { $0.uuidString < $1.uuidString }
            let documents = documentIds.filter { stores.hasDocument($0) }.sorted { $0.uuidString < $1.uuidString }
            var audio: [(name: String, url: URL, size: Int64)] = []
            if includeAudio {
                for name in Set(recordings.compactMap(\.audioFileName)).sorted() {
                    let file = stores.recordings.audioDirectory.appendingPathComponent(name)
                    let size = UserDataStores.size(ofFile: file)
                    if size > 0, BackupEntry.audioFileName(in: BackupEntry.audio(name)) != nil {
                        audio.append((name, file, size))
                    }
                }
            }

            var manifest = BackupManifest()
            manifest.device = UIDevice.current.model
            manifest.conversations = conversationIds.count
            manifest.messages = messages
            manifest.projects = projects.count
            manifest.memoryFacts = facts.count
            manifest.personas = personas.count
            manifest.libraryDocuments = library.count
            manifest.recordings = recordings.count
            manifest.wordListEntries = settings.wordList.count
            manifest.pictures = pictures.count
            manifest.documents = documents.count
            manifest.includesAudio = includeAudio
            manifest.audioFiles = audio.count
            manifest.audioBytes = audio.reduce(0) { $0 + $1.size }

            let encoder = JSONEncoder()
            try await writer.add(BackupEntry.manifest, data: try encoder.encode(manifest))
            try await writer.add(BackupEntry.settings, data: try encoder.encode(settings))
            try await writer.add(BackupEntry.projects, data: try encoder.encode(projects))
            try await writer.add(BackupEntry.personas, data: try encoder.encode(personas))
            try await writer.add(BackupEntry.memory, data: try encoder.encode(facts))
            try await writer.add(BackupEntry.library, data: try encoder.encode(library))
            try await writer.add(BackupEntry.recordings, data: try encoder.encode(recordings))

            // Progress in steps of equal weight for records and small
            // files, and by size for audio, which is where the time goes.
            let smallSteps = Double(conversationIds.count + pictures.count + documents.count)
            let audioSteps = Double(manifest.audioBytes) / Double(256 * 1024)
            let total = max(smallSteps + audioSteps, 1)
            var done = 0.0
            func advance(_ steps: Double) {
                done += steps
                progress = Progress(phase: phase, fraction: min(done / total, 1))
            }

            for id in conversationIds {
                // Deleted since the list was made: not in the backup.
                guard let record = stores.conversationRecord(id), !record.isIncognito else { continue }
                try await writer.add(BackupEntry.conversation(id), data: try encoder.encode(record))
                advance(1)
            }
            for id in documents {
                try await writer.add(BackupEntry.documentText(id), fileAt: stores.documentTextURL(id))
                if FileManager.default.fileExists(atPath: stores.documentNameURL(id).path) {
                    try await writer.add(BackupEntry.documentName(id), fileAt: stores.documentNameURL(id))
                }
                advance(1)
            }
            for id in pictures {
                try await writer.add(BackupEntry.picture(id), fileAt: stores.pictureURL(id))
                advance(1)
            }
            for file in audio {
                try await writer.add(BackupEntry.audio(file.name), fileAt: file.url)
                advance(Double(file.size) / Double(256 * 1024))
            }
            try await writer.finish()
            return manifest
        } catch {
            await writer.abandon()
            Self.log.error("Writing a backup failed: \(String(describing: error), privacy: .public)")
            throw (error as? BackupError) ?? BackupError.cannotWrite
        }
    }

    // MARK: - Looking into a backup

    /// Read the whole file, check every piece, and say what it holds.
    /// Changes nothing.
    func inspect(_ url: URL, passphrase: String) async throws -> BackupManifest {
        guard !isRunning else { throw BackupError.busy }
        progress = Progress(phase: .checking, fraction: nil)
        defer { progress = nil }
        return try await BackupFileReader.verify(url: url, passphrase: passphrase)
    }

    // MARK: - Restore

    /// Bring a backup back. The file is checked in full before anything on
    /// the device changes.
    @discardableResult
    func restore(from url: URL, passphrase: String, mode: RestoreMode) async throws -> RestoreSummary {
        guard !isRunning else { throw BackupError.busy }
        progress = Progress(phase: .checking, fraction: nil)
        defer { progress = nil }
        _ = try await BackupFileReader.verify(url: url, passphrase: passphrase)

        guard mode == .replace else {
            // Merging only adds and joins: stopped halfway, everything that
            // was there is still there, and running it again finishes it.
            progress = Progress(phase: .restoring, fraction: nil)
            return try await apply(url, passphrase: passphrase, mode: .merge)
        }

        progress = Progress(phase: .safetyCopy, fraction: 0)
        try await makeSafetyCopy()
        do {
            progress = Progress(phase: .restoring, fraction: nil)
            let summary = try await apply(url, passphrase: passphrase, mode: .replace)
            removeSafetyCopy()
            return summary
        } catch {
            Self.log.error("A restore stopped halfway: \(String(describing: error), privacy: .public)")
            progress = Progress(phase: .puttingBack, fraction: nil)
            // The hook that stopped the restore must not stop the way back.
            willRestoreEntry = nil
            do {
                try await putBackSafetyCopy()
            } catch {
                Self.log.fault("Putting the safety copy back failed: \(String(describing: error), privacy: .public)")
                throw BackupError.restoreFailedSafetyCopyKept
            }
            throw BackupError.restoreFailedDataPutBack
        }
    }

    /// True when a restore was interrupted (the app was killed halfway) and
    /// its safety copy is waiting.
    var hasInterruptedRestore: Bool {
        stores.defaults.bool(forKey: Self.restoreInProgressKey)
    }

    /// Put the safety copy of an interrupted restore back. Call at launch,
    /// once the conversation store is open. Returns whether it did.
    @discardableResult
    func recoverInterruptedRestore() async -> Bool {
        guard hasInterruptedRestore, !isRunning else { return false }
        let url = safetyDirectory.appendingPathComponent(Self.safetyCopyName)
        guard FileManager.default.fileExists(atPath: url.path), secret.loadSecret() != nil else {
            // Nothing to put back with. The data is whatever the restore
            // left; asking again on every launch would not change that.
            Self.log.fault("A restore was interrupted and its safety copy cannot be opened.")
            removeSafetyCopy()
            return false
        }
        progress = Progress(phase: .puttingBack, fraction: nil)
        defer { progress = nil }
        do {
            try await putBackSafetyCopy()
            return true
        } catch {
            // Kept: the next launch tries again.
            Self.log.fault("Putting the safety copy back at launch failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Everything the user created, gone from this device, the safety copy
    /// of an interrupted restore included.
    func deleteEverything() async {
        await stores.deleteEverything()
        removeSafetyCopy()
        stores.defaults.removeObject(forKey: Self.lastBackupKey)
    }

    // MARK: - Safety copy

    /// Make the device hold what the safety copy holds again, then delete
    /// the copy. The same way for a restore that failed a moment ago and
    /// for one the app was killed in: the copy on disk and its passphrase
    /// from where it is kept.
    private func putBackSafetyCopy() async throws {
        let url = safetyDirectory.appendingPathComponent(Self.safetyCopyName)
        guard FileManager.default.fileExists(atPath: url.path), let passphrase = secret.loadSecret() else {
            throw BackupError.cannotRead
        }
        _ = try await apply(url, passphrase: passphrase, mode: .replace)
        removeSafetyCopy()
    }

    private func makeSafetyCopy() async throws {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: safetyDirectory, withIntermediateDirectories: true)
        } catch {
            throw BackupError.cannotWrite
        }
        // The copy holds the user's data: it does not go into a device
        // backup a second time.
        ConversationManager.excludeFromBackup(safetyDirectory)

        let usage = await stores.storageUsage()
        let needed = usage.conversations + usage.pictures + usage.documents + usage.memory
        let free = (try? safetyDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        if let free, free < needed + needed / 5 + (16 << 20) { throw BackupError.notEnoughSpace }

        var bytes = Data(count: 32)
        guard bytes.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }) == errSecSuccess else {
            throw BackupError.cannotWrite
        }
        let passphrase = bytes.base64EncodedString()
        let url = safetyDirectory.appendingPathComponent(Self.safetyCopyName)
        // Without audio: a restore never overwrites an audio file, and it
        // deletes recordings only as its very last step.
        _ = try await write(to: url, passphrase: passphrase, rounds: Self.safetyCopyRounds, includeAudio: false, phase: .safetyCopy)
        secret.saveSecret(passphrase)
        stores.defaults.set(true, forKey: Self.restoreInProgressKey)
    }

    private func removeSafetyCopy() {
        try? FileManager.default.removeItem(at: safetyDirectory.appendingPathComponent(Self.safetyCopyName))
        secret.saveSecret(nil)
        stores.defaults.removeObject(forKey: Self.restoreInProgressKey)
    }

    // MARK: - Applying a backup

    /// The ids a backup holds, by kind: in a replace, whatever the device
    /// has beyond these goes.
    private struct Contents {
        var conversations = Set<UUID>()
        var projects = Set<UUID>()
        var facts = Set<UUID>()
        var personas = Set<UUID>()
        var library = Set<UUID>()
        var recordings = Set<UUID>()
        var audioNames = Set<String>()
        var documents = Set<UUID>()
        var pictures = Set<UUID>()
    }

    private func apply(_ url: URL, passphrase: String, mode: RestoreMode) async throws -> RestoreSummary {
        var summary = RestoreSummary()
        var contents = Contents()
        try await readEntries(of: url, passphrase: passphrase, mode: mode, onlyMissingFiles: false,
                              contents: &contents, summary: &summary)

        var removed = 0
        if mode == .replace {
            removed = removeEverythingNot(in: contents)
            summary.removed = removed
        }

        // Deleting a conversation or a library document deletes its files a
        // moment later, in a task of the store's own. A document the backup
        // has just written under the same id (it was attached to something
        // that went, and to something that stays) can be caught by that. So:
        // let those deletions finish, look for what is missing, and write
        // it again from the backup.
        for _ in 0..<3 {
            for _ in 0..<min(removed + 3, 200) {
                await stores.removeDocument(Self.barrierId)
                await Task.yield()
            }
            let missingDocuments = contents.documents.filter { !stores.hasDocument($0) }
            let missingPictures = contents.pictures.filter { !stores.hasPicture($0) }
            guard !missingDocuments.isEmpty || !missingPictures.isEmpty else { break }
            var again = Contents()
            var ignored = RestoreSummary()
            do {
                try await readEntries(of: url, passphrase: passphrase, mode: mode, onlyMissingFiles: true,
                                      contents: &again, summary: &ignored)
            } catch {
                // Every record is in place by now. Undoing all of it over a
                // file that could not be written a second time would cost
                // more than the file.
                Self.log.error("Files missing after a restore could not be written again: \(String(describing: error), privacy: .public)")
                break
            }
        }

        // A recording whose audio is not on the device (the backup was made
        // without audio) must not offer to play it.
        for recording in stores.recordings.archivedRecordings {
            guard let name = recording.audioFileName,
                  !FileManager.default.fileExists(atPath: stores.recordings.audioDirectory.appendingPathComponent(name).path)
            else { continue }
            var silent = recording
            silent.audioFileName = nil
            stores.recordings.archiveUpdate(silent)
        }
        return summary
    }

    /// An id no document has: removing it does nothing, and waiting for
    /// that to return waits for the removals queued before it.
    private static let barrierId = UUID(uuidString: "00000000-0000-0000-0000-00000000B000")!

    private func readEntries(
        of url: URL, passphrase: String, mode: RestoreMode, onlyMissingFiles: Bool,
        contents: inout Contents, summary: inout RestoreSummary
    ) async throws {
        let reader = BackupFileReader()
        try await reader.open(url: url, passphrase: passphrase)
        let decoder = JSONDecoder()
        var audioWanted = Set<String>()

        while let entry = try await reader.next() {
            let name = entry.name
            if let id = BackupEntry.id(in: name, prefix: BackupEntry.documentPrefix, suffix: ".txt") {
                contents.documents.insert(id)
                if !stores.hasDocument(id) {
                    try await reader.extract(to: stores.documentTextURL(id))
                    stores.protectDocument(id)
                }
                continue
            }
            if let id = BackupEntry.id(in: name, prefix: BackupEntry.documentPrefix, suffix: ".name") {
                if !FileManager.default.fileExists(atPath: stores.documentNameURL(id).path) {
                    try await reader.extract(to: stores.documentNameURL(id))
                }
                continue
            }
            if let id = BackupEntry.id(in: name, prefix: BackupEntry.picturePrefix, suffix: ".jpg") {
                contents.pictures.insert(id)
                if !stores.hasPicture(id) { try await reader.extract(to: stores.pictureURL(id)) }
                continue
            }
            if let file = BackupEntry.audioFileName(in: name) {
                // Only audio a recording in this backup names, and never
                // over a file that is there.
                let destination = stores.recordings.audioDirectory.appendingPathComponent(file)
                if !onlyMissingFiles, audioWanted.contains(file), !FileManager.default.fileExists(atPath: destination.path) {
                    try await reader.extract(to: destination)
                }
                continue
            }
            guard !onlyMissingFiles else { continue }

            try willRestoreEntry?(name)
            switch name {
            case BackupEntry.manifest:
                continue
            case BackupEntry.settings:
                let record = try Self.decode(SettingsRecord.self, try await reader.data(), decoder)
                if mode == .replace {
                    stores.apply(record)
                } else {
                    stores.mergeWordList(record.wordList)
                }
            case BackupEntry.projects:
                for record in try Self.decode([ProjectRecord].self, try await reader.data(), decoder) {
                    contents.projects.insert(record.id)
                    try restore(record, mode: mode, summary: &summary)
                }
            case BackupEntry.personas:
                for record in try Self.decode([PersonaRecord].self, try await reader.data(), decoder) {
                    contents.personas.insert(record.id)
                    restore(record, mode: mode, summary: &summary)
                }
            case BackupEntry.memory:
                for fact in try Self.decode([MemoryFact].self, try await reader.data(), decoder) {
                    contents.facts.insert(fact.id)
                    restore(fact, mode: mode, summary: &summary)
                }
            case BackupEntry.library:
                for record in try Self.decode([LibraryRecord].self, try await reader.data(), decoder) {
                    contents.library.insert(record.id)
                    try restore(record, summary: &summary)
                }
            case BackupEntry.recordings:
                for recording in try Self.decode([Recording].self, try await reader.data(), decoder) {
                    contents.recordings.insert(recording.id)
                    if let audio = recording.audioFileName { audioWanted.insert(audio) }
                    restore(recording, mode: mode, summary: &summary)
                }
                contents.audioNames = audioWanted
            default:
                guard name.hasPrefix(BackupEntry.conversationPrefix) else {
                    // Something a later version added: passed over.
                    continue
                }
                let record = try Self.decode(ConversationRecord.self, try await reader.data(), decoder)
                contents.conversations.insert(record.id)
                try restore(record, mode: mode, summary: &summary)
            }
        }
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, _ data: Data, _ decoder: JSONDecoder) throws -> Value {
        do {
            return try decoder.decode(type, from: data)
        } catch {
            log.error("A backup entry could not be decoded: \(String(describing: error), privacy: .public)")
            throw BackupError.damaged
        }
    }

    // MARK: Per kind

    private func restore(_ record: ConversationRecord, mode: RestoreMode, summary: inout RestoreSummary) throws {
        guard let local = stores.conversationRecord(record.id) else {
            guard stores.apply(record) else { throw BackupError.cannotWrite }
            summary.added += 1
            return
        }
        var wanted: ConversationRecord
        switch mode {
        case .replace:
            wanted = record
        case .merge:
            wanted = ConversationMerge.merge(local, record)
            // What is being typed on this device stays.
            wanted.draft = local.draft ?? record.draft
        }
        guard wanted.canonical != local.canonical else {
            summary.unchanged += 1
            return
        }
        guard stores.apply(wanted) else { throw BackupError.cannotWrite }
        summary.updated += 1
    }

    private func restore(_ record: ProjectRecord, mode: RestoreMode, summary: inout RestoreSummary) throws {
        let local = stores.projectRecords().first { $0.id == record.id }
        if let local {
            if local.canonical == record.canonical {
                summary.unchanged += 1
                return
            }
            // Merging: the project changed last wins as a whole.
            if mode == .merge, local.updatedAt >= record.updatedAt {
                summary.unchanged += 1
                return
            }
        }
        do {
            try stores.apply(record)
        } catch {
            throw BackupError.cannotWrite
        }
        if local == nil { summary.added += 1 } else { summary.updated += 1 }
    }

    private func restore(_ record: PersonaRecord, mode: RestoreMode, summary: inout RestoreSummary) {
        let all = stores.personaRecords()
        if let local = all.first(where: { $0.id == record.id }) {
            // A persona carries no date to say which is newer: merging
            // keeps the one on this device.
            if local == record || mode == .merge {
                summary.unchanged += 1
            } else {
                stores.apply(record)
                summary.updated += 1
            }
            return
        }
        stores.apply(record)
        summary.added += 1
    }

    private func restore(_ fact: MemoryFact, mode: RestoreMode, summary: inout RestoreSummary) {
        if let local = stores.memory.facts.first(where: { $0.id == fact.id }) {
            if local.canonical == fact.canonical || (mode == .merge && local.updatedAt >= fact.updatedAt) {
                summary.unchanged += 1
            } else {
                stores.apply(fact)
                summary.updated += 1
            }
            return
        }
        // The same sentence saved on two devices is one fact.
        if mode == .merge {
            let text = MemoryText.normalized(fact.text)
            if stores.memory.facts.contains(where: { $0.projectId == fact.projectId && MemoryText.normalized($0.text) == text }) {
                summary.unchanged += 1
                return
            }
        }
        stores.apply(fact)
        summary.added += 1
    }

    private func restore(_ record: LibraryRecord, summary: inout RestoreSummary) throws {
        let local = stores.libraryRecords().first { $0.id == record.id }
        if let local, local.canonical == record.canonical {
            summary.unchanged += 1
            return
        }
        do {
            try stores.apply(record)
        } catch {
            throw BackupError.cannotWrite
        }
        if local == nil { summary.added += 1 } else { summary.updated += 1 }
    }

    private func restore(_ recording: Recording, mode: RestoreMode, summary: inout RestoreSummary) {
        if let local = stores.recordings.archivedRecordings.first(where: { $0.id == recording.id }) {
            if local == recording || mode == .merge {
                summary.unchanged += 1
            } else {
                stores.recordings.archiveUpdate(recording)
                summary.updated += 1
            }
            return
        }
        if stores.recordings.archiveAdd(recording) { summary.added += 1 }
    }

    /// The last step of a replace: what the backup does not hold goes.
    private func removeEverythingNot(in contents: Contents) -> Int {
        var removed = 0
        // A private chat is in no backup, so its absence from this one
        // says nothing: it goes when it is left, by its own rule, and
        // putting a safety copy back does not take it away either.
        for id in stores.archivableConversationIds where !contents.conversations.contains(id) {
            stores.deleteConversation(id)
            removed += 1
        }
        for id in stores.conversations.folders.map(\.id) where !contents.projects.contains(id) {
            stores.deleteProject(id)
            removed += 1
        }
        for fact in stores.memory.facts where !contents.facts.contains(fact.id) {
            stores.deleteFact(fact.id)
            removed += 1
        }
        for persona in stores.personaRecords() where !contents.personas.contains(persona.id) {
            stores.deletePersona(persona.id)
            removed += 1
        }
        for document in stores.libraryRecords() where !contents.library.contains(document.id) {
            stores.deleteLibraryDocument(document.id)
            removed += 1
        }
        for recording in stores.recordings.archivedRecordings where !contents.recordings.contains(recording.id) {
            stores.recordings.archiveDelete(recording)
            removed += 1
        }
        return removed
    }
}
