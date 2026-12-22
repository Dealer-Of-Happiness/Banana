//
//  SyncEngine.swift
//  AIGoodbye
//
//  Keeps what the user created the same on their devices, through a folder
//  of sealed files (SyncTransport) that every device reads and writes.
//
//  One pass compares three things for every item: what is on this device
//  now, what is in the folder now, and what both held when this device last
//  synced (kept in a small state file, as fingerprints). From that it
//  follows who changed what:
//
//  - changed here only: the item is sealed and written to the folder;
//  - changed there only: it is written into the stores here;
//  - changed on both sides: for a conversation the two versions are joined
//    and nothing of either is dropped (ConversationMerge); for anything
//    else the later change wins;
//  - deleted on one side and untouched on the other: deleted there too (a
//    small sealed marker takes the item's place in the folder);
//  - deleted on one side and changed on the other: the change wins, the
//    item stays.
//
//  What a pass may do to this device is deliberately narrow. It never acts
//  on a guess: a store that failed to load stops the pass (an empty list
//  must not read as "everything was deleted"), a file that does not open is
//  left alone and tried again, and the conversation open on screen is not
//  rewritten under the user. A pass that is cut off (no connection, the app
//  closed) has done some of the steps and repeats none of them wrongly:
//  the next pass compares again and continues.
//
//  The engine knows only the SyncTransport protocol. The tests run two of
//  these on two sets of stores against one plain folder.
//

import Foundation
import CryptoKit
import os

// MARK: - A record of any kind

nonisolated enum SyncRecord: Sendable, Equatable {
    case persona(PersonaRecord)
    case project(ProjectRecord)
    case memory(MemoryFact)
    case library(LibraryRecord)
    case conversation(ConversationRecord)

    var item: SyncItemID {
        switch self {
        case .persona(let record): return SyncItemID(kind: .persona, id: record.id)
        case .project(let record): return SyncItemID(kind: .project, id: record.id)
        case .memory(let record): return SyncItemID(kind: .memory, id: record.id)
        case .library(let record): return SyncItemID(kind: .library, id: record.id)
        case .conversation(let record): return SyncItemID(kind: .conversation, id: record.id)
        }
    }

    /// The same on two devices exactly when they hold the same item.
    var fingerprint: String {
        switch self {
        case .persona(let record): return RecordDigest.fingerprint(record)
        case .project(let record): return RecordDigest.fingerprint(record.canonical)
        case .memory(let record): return RecordDigest.fingerprint(record.canonical)
        case .library(let record): return RecordDigest.fingerprint(record.canonical)
        case .conversation(let record): return RecordDigest.fingerprint(record.canonical)
        }
    }

    /// When the item itself says it was last changed; nil for the kinds
    /// that keep no such date.
    var modifiedAt: Date? {
        switch self {
        case .project(let record): return record.updatedAt
        case .memory(let record): return record.updatedAt
        case .conversation(let record): return record.updatedAt
        case .persona, .library: return nil
        }
    }

    var pictureIds: Set<UUID> {
        if case .conversation(let record) = self { return record.pictureIds }
        return []
    }

    var documentIds: Set<UUID> {
        switch self {
        case .conversation(let record): return record.documentIds
        case .project(let record): return Set(record.documents.map(\.id))
        case .library(let record): return [record.id]
        case .persona, .memory: return []
        }
    }

    func encoded() -> Data? {
        let encoder = JSONEncoder()
        switch self {
        case .persona(let record): return try? encoder.encode(record)
        case .project(let record): return try? encoder.encode(record)
        case .memory(let record): return try? encoder.encode(record)
        case .library(let record): return try? encoder.encode(record)
        case .conversation(let record): return try? encoder.encode(record.canonical)
        }
    }

    static func decode(kind: SyncKind, from data: Data) -> SyncRecord? {
        let decoder = JSONDecoder()
        switch kind {
        case .persona: return (try? decoder.decode(PersonaRecord.self, from: data)).map(SyncRecord.persona)
        case .project: return (try? decoder.decode(ProjectRecord.self, from: data)).map(SyncRecord.project)
        case .memory: return (try? decoder.decode(MemoryFact.self, from: data)).map(SyncRecord.memory)
        case .library: return (try? decoder.decode(LibraryRecord.self, from: data)).map(SyncRecord.library)
        case .conversation:
            return (try? decoder.decode(ConversationRecord.self, from: data)).map { .conversation($0.canonical) }
        case .picture, .document: return nil
        }
    }
}

// MARK: - What this device remembers between passes

nonisolated struct SyncManifest: Codable, Sendable {
    nonisolated struct Entry: Codable, Sendable {
        var item: SyncItemID
        /// The item here when it was last in step with the folder; nil for
        /// a file, and where the folder holds a deletion marker.
        var localFingerprint: String?
        /// The item in the folder at that moment.
        var remoteFingerprint: String?
        /// The version of the folder's file that was read then.
        var remoteVersion: String?
        /// The folder holds a deletion marker for this item.
        var deleted = false
        /// A cheap summary of a conversation (dates, counts, title): while
        /// it is the same, the conversation's messages need not be read to
        /// know its fingerprint is.
        var stamp: String?
        /// A conversation's title and folder ("" for none) at the last
        /// sync: when two devices changed the same chat, these tell which
        /// of them renamed or moved it.
        var title: String?
        var folder: String?
    }

    nonisolated struct Unreadable: Codable, Sendable {
        var version: String
        var since: Date
    }

    /// By file name.
    var entries: [String: Entry] = [:]
    var keyId: String?
    /// The id of the "cloud copy removed" marker this device has acted on.
    var acknowledgedReset: String?
    /// Files that would not open, and since when.
    var unreadable: [String: Unreadable] = [:]
    var lastFullScan: Date?
}

// MARK: - Engine

@MainActor
final class SyncEngine {
    nonisolated static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Sync")

    /// What one pass did, in items.
    nonisolated struct Report: Equatable, Sendable {
        var uploaded = 0
        var downloaded = 0
        var merged = 0
        var deletedHere = 0
        var deletedThere = 0
        var filesUploaded = 0
        var filesDownloaded = 0
        /// Items left for a later pass: still downloading, unreadable for
        /// now, or belonging to the chat on screen.
        var waiting = 0

        var changedSomething: Bool {
            uploaded + downloaded + merged + deletedHere + deletedThere + filesUploaded + filesDownloaded > 0
        }
    }

    nonisolated enum Outcome: Equatable, Sendable {
        case synced(Report)
        /// The folder is sealed with a key this device does not have yet.
        case waitingForKey
        /// The folder cannot be reached right now.
        case unavailable
        /// Another device removed the cloud copy: this one should stop.
        case resetElsewhere
        /// A store on this device could not be read; nothing was touched.
        case localDataUnreadable
        case failed
    }

    let stores: UserDataStores
    private let transport: any SyncTransport
    private let keys: any SyncKeyStoring
    private let stateURL: URL
    private let now: () -> Date

    /// Conversations that must not be rewritten or deleted right now.
    /// Changes made to them here are still sent.
    var busyConversations: () -> Set<UUID> = { [] }

    /// Every rewrite or deletion of a conversation is handed to this, with
    /// the conversation's id and the write itself. The app uses it for the
    /// chat on screen: it takes the chat off the screen, runs the write,
    /// and puts the chat back, all in one go; or returns nil when the user
    /// is in the middle of something there, and the write waits for a
    /// later pass. Nil here means writes simply run.
    var aroundConversationWrite: ((UUID, () -> Bool) -> Bool?)?

    /// Runs a write to a conversation if it may run now. Nil: it has to
    /// wait.
    private func guarded(_ id: UUID, _ write: () -> Bool) -> Bool? {
        guard !busy.contains(id) else { return nil }
        if let aroundConversationWrite { return aroundConversationWrite(id, write) }
        return write()
    }

    /// A file that does not open is usually half of an upload. After this
    /// long it is taken for damaged, and what this device has replaces it.
    nonisolated static let unreadableGrace: TimeInterval = 15 * 60
    /// How often every conversation is read in full instead of trusting
    /// its stamp.
    nonisolated static let fullScanInterval: TimeInterval = 24 * 60 * 60

    private var isRunning = false

    // The state of the pass in progress.
    private var manifest = SyncManifest()
    private var report = Report()
    private var key = SyncKey(id: "", key: SymmetricKey(size: .bits256))
    private var remoteFiles: [String: SyncRemoteFile] = [:]
    private var remote: [SyncItemID: Remote] = [:]
    private var blocked = Set<String>()
    private var busy = Set<UUID>()

    private enum Remote {
        /// The file is the one read at the last sync.
        case unchanged(fingerprint: String?, version: String)
        case changed(SyncRecord, fingerprint: String, modifiedAt: Date, version: String, replaced: String?)
        case deleted(version: String)
    }

    private struct LocalItem {
        let item: SyncItemID
        let fingerprint: String
        let stamp: String?
        /// When the item says it was last changed, where it keeps a date.
        let modifiedAt: Date?
        /// A conversation's title and folder ("" for none).
        let title: String?
        let folder: String?
        let pictures: Set<UUID>
        let documents: Set<UUID>
        /// The record itself; read only when it has to be sent or joined.
        let load: () -> SyncRecord?

        init(_ record: SyncRecord, stamp: String? = nil) {
            item = record.item
            fingerprint = record.fingerprint
            self.stamp = stamp
            modifiedAt = record.modifiedAt
            if case .conversation(let conversation) = record {
                title = conversation.title
                folder = conversation.folderId?.uuidString ?? ""
            } else {
                title = nil
                folder = nil
            }
            pictures = record.pictureIds
            documents = record.documentIds
            load = { record }
        }

        init(item: SyncItemID, fingerprint: String, stamp: String?, modifiedAt: Date?, title: String?, folder: String?,
             pictures: Set<UUID>, documents: Set<UUID>, load: @escaping () -> SyncRecord?) {
            self.item = item
            self.fingerprint = fingerprint
            self.stamp = stamp
            self.modifiedAt = modifiedAt
            self.title = title
            self.folder = folder
            self.pictures = pictures
            self.documents = documents
            self.load = load
        }
    }

    /// - Parameters:
    ///   - stateDirectory: where this device keeps what it remembers
    ///     between passes.
    ///   - now: the clock; tests set devices' clocks apart.
    init(
        stores: UserDataStores,
        transport: any SyncTransport,
        keys: any SyncKeyStoring,
        stateDirectory: URL,
        now: @escaping () -> Date = { Date() }
    ) {
        self.stores = stores
        self.transport = transport
        self.keys = keys
        self.stateURL = stateDirectory.appendingPathComponent("sync-state.json")
        self.now = now
        try? FileManager.default.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
    }

    // MARK: - State file

    private func loadManifest() -> SyncManifest {
        guard let data = try? Data(contentsOf: stateURL),
              let manifest = try? JSONDecoder().decode(SyncManifest.self, from: data) else {
            // No state, or state that does not read: every item is then
            // compared as on a first sync, which only ever joins.
            return SyncManifest()
        }
        return manifest
    }

    private func saveManifest() {
        guard let data = try? JSONEncoder().encode(manifest) else { return }
        do {
            try data.write(to: stateURL, options: .atomic)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: stateURL.path)
        } catch {
            Self.log.error("The sync state could not be saved: \(String(describing: error), privacy: .public)")
        }
    }

    /// Forget what this device knew of the folder: when sync is switched
    /// off. Switched on again, everything is compared as on a first sync.
    func forgetState() {
        try? FileManager.default.removeItem(at: stateURL)
    }

    /// Whether this device has synced with the folder before.
    var hasSyncedBefore: Bool {
        loadManifest().keyId != nil
    }

    // MARK: - Removing the cloud copy

    /// Delete everything in the folder and leave a marker that tells the
    /// other devices to stop syncing (their own data stays where it is).
    /// Without the marker they would simply fill the folder again.
    func removeCloudCopy() async throws {
        let listing = try await transport.list()
        let reset = SyncEnvelope.Reset(id: UUID().uuidString, at: now())
        try await transport.write(try JSONEncoder().encode(reset), to: SyncEnvelope.resetName)
        for file in listing where file.name != SyncEnvelope.resetName {
            try await transport.delete(file.name)
        }
        if let keyId = loadManifest().keyId { keys.delete(id: keyId) }
        manifest = SyncManifest()
        manifest.acknowledgedReset = reset.id
        saveManifest()
    }

    // MARK: - One pass

    /// Compare and bring both sides in step, once.
    ///
    /// - Parameter fullScan: read every conversation in full instead of
    ///   trusting the stamps ("Sync now").
    func syncOnce(fullScan: Bool = false) async -> Outcome {
        guard !isRunning else { return .synced(Report()) }
        isRunning = true
        defer { isRunning = false }

        // An empty list from a store that failed to load is not "the user
        // deleted everything", and must never be sent as that.
        guard stores.conversations.isStoreLoaded, !stores.memory.loadFailed,
              !stores.projects.loadFailed, !stores.library.loadFailed else {
            Self.log.fault("A store is not readable; sync did not run.")
            return .localDataUnreadable
        }

        manifest = loadManifest()
        report = Report()
        remote = [:]
        blocked = []
        busy = busyConversations()
        defer { saveManifest() }
        do {
            return try await pass(fullScan: fullScan)
        } catch SyncTransportError.unavailable {
            return .unavailable
        } catch {
            Self.log.error("A sync pass stopped: \(String(describing: error), privacy: .public)")
            return .failed
        }
    }

    private func pass(fullScan: Bool) async throws -> Outcome {
        let listing = try await transport.list()
        remoteFiles = Dictionary(listing.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

        // 1. Did another device remove the cloud copy?
        if let file = remoteFiles[SyncEnvelope.resetName] {
            guard file.isAvailable else { return .unavailable }
            let data = try await transport.read(file.name)
            if let reset = try? JSONDecoder().decode(SyncEnvelope.Reset.self, from: data),
               reset.id != manifest.acknowledgedReset {
                let hadSynced = manifest.keyId != nil
                manifest = SyncManifest()
                manifest.acknowledgedReset = reset.id
                // A device that had been syncing stops. One that is only
                // now switching sync on starts the folder afresh.
                if hadSynced { return .resetElsewhere }
            }
        }

        // 2. The key.
        if let file = remoteFiles[SyncEnvelope.keyInfoName] {
            guard file.isAvailable else { return .unavailable }
            let data = try await transport.read(file.name)
            guard let info = try? JSONDecoder().decode(SyncEnvelope.KeyInfo.self, from: data) else { return .failed }
            guard let material = keys.key(id: info.keyId) else { return .waitingForKey }
            key = SyncKey(id: info.keyId, key: material)
        } else if let known = manifest.keyId, let material = keys.key(id: known) {
            // The folder lost its note of the key (it was emptied from
            // outside the app): this device still has the key.
            key = SyncKey(id: known, key: material)
            try await writeKeyInfo()
        } else {
            // The first device: make the key, and make sure it is really
            // kept before anything is sealed with it.
            guard let fresh = SyncKey.generate(), keys.save(fresh), keys.key(id: fresh.id) != nil else {
                Self.log.fault("The sync key could not be stored in the Keychain.")
                return .failed
            }
            key = fresh
            try await writeKeyInfo()
        }
        if manifest.keyId != key.id {
            // Another key: nothing this device remembered of the folder
            // was about these files.
            manifest.entries = [:]
            manifest.unreadable = [:]
            manifest.keyId = key.id
        }

        // 3. What changed in the folder.
        try await readFolder(listing)

        // 4. What is here.
        let scanAll = fullScan || manifest.lastFullScan.map { now().timeIntervalSince($0) > Self.fullScanInterval } ?? true
        let found = localItems(fullScan: scanAll)
        var local = found.items
        let excluded = found.excluded
        if scanAll { manifest.lastFullScan = now() }

        // 5. Item by item, in the order things refer to each other.
        var items = Set(local.keys)
        items.formUnion(remote.keys)
        for entry in manifest.entries.values where !entry.item.kind.isFile { items.insert(entry.item) }
        for kind in SyncKind.records {
            let ofKind = items.filter { $0.kind == kind }.sorted { $0.id.uuidString < $1.id.uuidString }
            for item in ofKind where !excluded.contains(item) {
                try await reconcile(item, here: local[item])
            }
        }

        // 6. The files the records refer to.
        if report.downloaded + report.merged + report.deletedHere > 0 {
            local = localItems(fullScan: false).items
        }
        try await reconcileFiles(local: local)
        return .synced(report)
    }

    private func writeKeyInfo() async throws {
        let info = SyncEnvelope.KeyInfo(keyId: key.id, createdAt: now())
        let version = try await transport.write(try JSONEncoder().encode(info), to: SyncEnvelope.keyInfoName)
        remoteFiles[SyncEnvelope.keyInfoName] = SyncRemoteFile(name: SyncEnvelope.keyInfoName, version: version, isAvailable: true)
    }

    // MARK: Reading the folder

    private func readFolder(_ listing: [SyncRemoteFile]) async throws {
        for file in listing where file.name.hasSuffix(SyncEnvelope.recordSuffix) {
            guard file.isAvailable else {
                // Announced, still downloading: neither read nor written
                // over this time.
                blocked.insert(file.name)
                report.waiting += 1
                continue
            }
            if let known = manifest.entries[file.name], known.remoteVersion == file.version {
                remote[known.item] = known.deleted
                    ? .deleted(version: file.version)
                    : .unchanged(fingerprint: known.remoteFingerprint, version: file.version)
                continue
            }
            let data: Data
            do {
                data = try await transport.read(file.name)
            } catch SyncTransportError.fileMissing {
                // Gone between the listing and the read.
                remoteFiles[file.name] = nil
                continue
            }
            do {
                let (meta, contents) = try SyncEnvelope.open(data, name: file.name, key: key)
                guard let kind = SyncKind(rawValue: meta.kind), !kind.isFile else {
                    // A kind a later version added: not ours to touch.
                    blocked.insert(file.name)
                    continue
                }
                let item = SyncItemID(kind: kind, id: meta.id)
                guard SyncEnvelope.name(for: item, key: key) == file.name else { throw SyncEnvelopeError.damaged }
                if meta.deleted {
                    remote[item] = .deleted(version: file.version)
                } else if let record = SyncRecord.decode(kind: kind, from: contents), record.item == item {
                    remote[item] = .changed(
                        record, fingerprint: record.fingerprint, modifiedAt: meta.modifiedAt,
                        version: file.version, replaced: meta.replaced)
                } else {
                    throw SyncEnvelopeError.damaged
                }
                manifest.unreadable[file.name] = nil
            } catch SyncEnvelopeError.newerVersion {
                // Written by a later version of the app: never replaced
                // with what this version knows.
                blocked.insert(file.name)
                report.waiting += 1
            } catch SyncEnvelopeError.unknownKey {
                // Sealed with another key, so under a name no item of
                // this key has: it concerns nothing here.
                continue
            } catch {
                // Does not open. Most likely half of an upload: left alone
                // and looked at again next time. Only when it has stayed
                // that way for a long while is it treated as missing, so
                // that what this device has can take its place.
                let noted = manifest.unreadable[file.name]
                let since = noted?.version == file.version ? noted?.since ?? now() : now()
                manifest.unreadable[file.name] = SyncManifest.Unreadable(version: file.version, since: since)
                if now().timeIntervalSince(since) < Self.unreadableGrace {
                    blocked.insert(file.name)
                    report.waiting += 1
                } else {
                    remoteFiles[file.name] = nil
                }
            }
        }
    }

    // MARK: What is here

    private func localItems(fullScan: Bool) -> (items: [SyncItemID: LocalItem], excluded: Set<SyncItemID>) {
        var items: [SyncItemID: LocalItem] = [:]
        var excluded = Set<SyncItemID>()
        func add(_ record: SyncRecord) { items[record.item] = LocalItem(record) }

        for record in stores.personaRecords() { add(.persona(record)) }
        for record in stores.projectRecords() { add(.project(record)) }
        for fact in stores.memory.facts { add(.memory(fact)) }
        for record in stores.libraryRecords() { add(.library(record)) }

        for conversation in stores.conversations.conversations {
            let id = conversation.id
            let item = SyncItemID(kind: .conversation, id: id)
            // An incognito chat stays on the device it was written on. A
            // blank chat is not worth an item. Neither is sent, and
            // neither is taken for deleted.
            let isBlank = conversation.messageCount == 0 && conversation.lastPreview.isEmpty
                && conversation.title == "New Chat"
            if conversation.isIncognito || isBlank {
                excluded.insert(item)
                continue
            }
            let stamp = Self.stamp(of: conversation)
            if !fullScan, let entry = manifest.entries[SyncEnvelope.name(for: item, key: key)],
               entry.stamp == stamp, let fingerprint = entry.localFingerprint {
                let stores = stores
                items[item] = LocalItem(
                    item: item, fingerprint: fingerprint, stamp: stamp, modifiedAt: conversation.updatedAt,
                    title: conversation.title, folder: conversation.folderId?.uuidString ?? "",
                    pictures: Set(conversation.attachedImageIds),
                    documents: Set(conversation.attachedDocumentIds),
                    load: { stores.conversationRecord(id).map { .conversation($0.canonical) } })
            } else {
                items[item] = LocalItem(.conversation(stores.record(of: conversation).canonical), stamp: stamp)
            }
        }
        return (items, excluded)
    }

    /// What can be read of a conversation without loading its messages.
    private static func stamp(of conversation: Conversation) -> String {
        [
            String(conversation.updatedAt.timeIntervalSinceReferenceDate),
            String(conversation.messageCount),
            conversation.title,
            conversation.folderId?.uuidString ?? "",
            conversation.lastPreview,
            String(conversation.attachedImageIds.count),
            String(conversation.attachedDocumentIds.count)
        ].joined(separator: "|")
    }

    private func currentItem(_ item: SyncItemID) -> LocalItem? {
        switch item.kind {
        case .persona:
            return stores.personaRecords().first { $0.id == item.id }.map { LocalItem(.persona($0)) }
        case .project:
            return stores.projectRecords().first { $0.id == item.id }.map { LocalItem(.project($0)) }
        case .memory:
            return stores.memory.facts.first { $0.id == item.id }.map { LocalItem(.memory($0)) }
        case .library:
            return stores.libraryRecords().first { $0.id == item.id }.map { LocalItem(.library($0)) }
        case .conversation:
            guard let conversation = stores.conversations.conversations.first(where: { $0.id == item.id }) else { return nil }
            return LocalItem(.conversation(stores.record(of: conversation).canonical), stamp: Self.stamp(of: conversation))
        case .picture, .document:
            return nil
        }
    }

    // MARK: One item

    /// What is remembered of an item that is in step with the folder (or,
    /// after a write that the stores changed slightly, as close as it gets).
    private func inStep(_ here: LocalItem?, item: SyncItemID, remoteFingerprint: String, version: String?) -> SyncManifest.Entry {
        SyncManifest.Entry(
            item: item, localFingerprint: here?.fingerprint, remoteFingerprint: remoteFingerprint,
            remoteVersion: version, stamp: here?.stamp, title: here?.title, folder: here?.folder)
    }

    private func reconcile(_ item: SyncItemID, here: LocalItem?) async throws {
        let name = SyncEnvelope.name(for: item, key: key)
        guard !blocked.contains(name) else { return }
        let entry = manifest.entries[name]

        switch (here, remote[item]) {
        case (nil, nil):
            // Gone on both sides.
            manifest.entries[name] = nil

        case (let here?, nil):
            // Not in the folder: new here, or the folder lost it.
            try await upload(here, name: name)

        case (nil, .deleted(let version)?):
            manifest.entries[name] = SyncManifest.Entry(item: item, remoteVersion: version, deleted: true)

        case (nil, .unchanged(_, _)?):
            if entry?.localFingerprint != nil {
                // It was here at the last sync and is not any more: deleted
                // on this device. Nobody changed it since, so it goes.
                try await writeDeletion(item, name: name)
            } else {
                // Known of, never written here (it was waiting): read again.
                manifest.entries[name] = nil
            }

        case (nil, .changed(let record, let fingerprint, _, let version, _)?):
            // New from another device. Or deleted here and changed there
            // since: then the change wins and it comes back.
            await takeRemote(record, fingerprint: fingerprint, version: version, name: name)

        case (let here?, .deleted(let version)?):
            if let entry, !entry.deleted, entry.localFingerprint == here.fingerprint {
                // Deleted on another device, untouched here since.
                if deleteHere(item) {
                    manifest.entries[name] = SyncManifest.Entry(item: item, remoteVersion: version, deleted: true)
                    report.deletedHere += 1
                } else {
                    report.waiting += 1
                }
            } else {
                // Changed here after (or without ever seeing) the deletion:
                // what the user still has is not taken away.
                try await upload(here, name: name)
            }

        case (let here?, .unchanged(_, _)?):
            if entry?.localFingerprint != here.fingerprint {
                try await upload(here, name: name)
            } else {
                manifest.entries[name]?.stamp = here.stamp
            }

        case (let here?, .changed(let record, let fingerprint, let modifiedAt, let version, let replaced)?):
            if here.fingerprint == fingerprint {
                manifest.entries[name] = inStep(here, item: item, remoteFingerprint: fingerprint, version: version)
            } else if let entry, entry.localFingerprint == here.fingerprint {
                // Nothing changed here since the last sync. Whether what is
                // in the folder now may simply be taken depends on what it
                // was written over:
                // - over the version this device last saw there: it is that
                //   version's successor, and is taken as it is (a message
                //   deleted there is deleted here);
                // - over something else: its writer never saw this device's
                //   last upload. Two devices wrote at the same moment and
                //   one write replaced the other in the folder. What is
                //   here still holds this device's part, so the two are
                //   joined instead.
                //   The same when an earlier file was put back over a later
                //   one: it does not say it replaced what this device last
                //   saw, and what is here is not undone by it.
                if replaced == entry.remoteFingerprint || fingerprint == entry.remoteFingerprint {
                    // (The second: the same version as at the last sync,
                    // which could not be written here exactly as it is, a
                    // chat whose project is not here yet. It is looked at
                    // again, and written only if that now changes anything.)
                    await takeRemote(record, fingerprint: fingerprint, version: version, name: name)
                } else {
                    try await resolve(here, with: record, fingerprint: fingerprint, modifiedAt: modifiedAt,
                                      version: version, name: name, changedHere: false)
                }
            } else if let entry, entry.remoteFingerprint == fingerprint {
                // The folder's file was written again with what it held.
                try await upload(here, name: name)
            } else {
                try await resolve(here, with: record, fingerprint: fingerprint, modifiedAt: modifiedAt,
                                  version: version, name: name, changedHere: true)
            }
        }
    }

    /// The item here and the one in the folder differ, and neither is
    /// simply the other's successor.
    ///
    /// - Parameter changedHere: whether this device changed the item since
    ///   it last synced it.
    private func resolve(
        _ here: LocalItem, with theirs: SyncRecord, fingerprint: String, modifiedAt: Date, version: String,
        name: String, changedHere: Bool
    ) async throws {
        guard let mine = here.load() else { return }
        if case .conversation(let a) = mine, case .conversation(let b) = theirs {
            var joined = ConversationMerge.merge(a, b)
            // The join takes the title and the folder of the version
            // changed last. Renaming or moving a chat does not count as a
            // change to it, though, so a chat renamed here and written in
            // there would get its old name back. What both had at the last
            // sync settles it: whoever differs from that renamed or moved it.
            if let base = manifest.entries[name] {
                if let title = base.title {
                    if a.title != title, b.title == title { joined.title = a.title }
                    if b.title != title, a.title == title { joined.title = b.title }
                }
                if let folder = base.folder {
                    let mine = a.folderId?.uuidString ?? ""
                    let theirs = b.folderId?.uuidString ?? ""
                    if mine != folder, theirs == folder { joined.folderId = a.folderId }
                    if theirs != folder, mine == folder { joined.folderId = b.folderId }
                }
            }
            if joined == a.canonical {
                // What is here already holds everything of theirs.
                try await upload(here, name: name)
            } else {
                guard let ready = readied(.conversation(joined)), guarded(a.id, { write(ready) }) == true else {
                    report.waiting += 1
                    return
                }
                await downloadFiles(for: ready)
                guard let current = currentItem(here.item) else { return }
                if current.fingerprint == fingerprint {
                    manifest.entries[name] = inStep(current, item: here.item, remoteFingerprint: fingerprint, version: version)
                } else {
                    try await upload(current, name: name)
                }
            }
            report.merged += 1
            return
        }
        // Anything else: the later change wins. A kind that keeps no date
        // of its own was changed, as far as this device can tell, now; or,
        // if it was not changed here at all, before anything in the folder.
        let mineDate = mine.modifiedAt ?? (changedHere ? now() : .distantPast)
        let mineWins = mineDate != modifiedAt ? mineDate > modifiedAt : here.fingerprint > fingerprint
        if mineWins {
            try await upload(here, name: name)
        } else {
            await takeRemote(theirs, fingerprint: fingerprint, version: version, name: name)
        }
    }

    // MARK: Sending

    private func upload(_ here: LocalItem, name: String) async throws {
        guard let record = here.load(), let contents = record.encoded() else { return }
        // A private chat never leaves the device. `localItems` already
        // leaves it out of a pass; this is the last door before the
        // folder, and it reads the chat as it is now, so nothing that
        // reaches it by another way can send one either.
        if case .conversation(let conversation) = record, conversation.isIncognito { return }
        // Files first: a record should not arrive before what it shows.
        for id in record.pictureIds { try await uploadFile(SyncItemID(kind: .picture, id: id)) }
        for id in record.documentIds { try await uploadFile(SyncItemID(kind: .document, id: id)) }
        var meta = SyncEnvelope.Meta(kind: record.item.kind.rawValue, id: record.item.id, modifiedAt: record.modifiedAt ?? now())
        // What the folder holds for this item as this pass read it: the
        // version this write replaces.
        switch remote[record.item] {
        case .changed(_, let fingerprint, _, _, _)?: meta.replaced = fingerprint
        case .unchanged(let fingerprint, _)?: meta.replaced = fingerprint
        case .deleted?, nil: meta.replaced = nil
        }
        let sealed = try SyncEnvelope.seal(meta, contents: contents, name: name, key: key)
        let version = try await transport.write(sealed, to: name)
        remoteFiles[name] = SyncRemoteFile(name: name, version: version, isAvailable: true)
        // From the record that was sent, not from `here`: a conversation
        // known by its stamp alone was read in full for this.
        manifest.entries[name] = inStep(LocalItem(record, stamp: here.stamp), item: record.item, remoteFingerprint: record.fingerprint, version: version)
        manifest.unreadable[name] = nil
        report.uploaded += 1
    }

    private func writeDeletion(_ item: SyncItemID, name: String) async throws {
        let meta = SyncEnvelope.Meta(kind: item.kind.rawValue, id: item.id, modifiedAt: now(), deleted: true)
        let sealed = try SyncEnvelope.seal(meta, contents: Data(), name: name, key: key)
        let version = try await transport.write(sealed, to: name)
        remoteFiles[name] = SyncRemoteFile(name: name, version: version, isAvailable: true)
        manifest.entries[name] = SyncManifest.Entry(item: item, remoteVersion: version, deleted: true)
        report.deletedThere += 1
    }

    // MARK: Receiving

    /// A record as it can be written here now, or nil when it has to wait.
    private func readied(_ record: SyncRecord) -> SyncRecord? {
        guard case .conversation(var conversation) = record, let folderId = conversation.folderId,
              !stores.conversations.folders.contains(where: { $0.id == folderId }) else { return record }
        // The chat sits in a project that is not here. If the project is
        // on its way, the chat waits for it: filed under a folder that
        // does not exist it would be in no list at all. If there is no
        // such project anywhere, the chat comes without one.
        let project = SyncItemID(kind: .project, id: folderId)
        var onItsWay = blocked.contains(SyncEnvelope.name(for: project, key: key))
        switch remote[project] {
        case .changed?, .unchanged?: onItsWay = true
        case .deleted?, nil: break
        }
        if onItsWay { return nil }
        conversation.folderId = nil
        return .conversation(conversation)
    }

    private func write(_ record: SyncRecord) -> Bool {
        do {
            switch record {
            case .persona(let persona): stores.apply(persona)
            case .project(let project): try stores.apply(project)
            case .memory(let fact): stores.apply(fact)
            case .library(let document): try stores.apply(document)
            case .conversation(let conversation): return stores.apply(conversation)
            }
            return true
        } catch {
            Self.log.error("A synced item could not be written here: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func takeRemote(_ record: SyncRecord, fingerprint: String, version: String, name: String) async {
        guard let ready = readied(record) else {
            report.waiting += 1
            return
        }
        // Written only when it differs from what is here: a pass that
        // changes nothing must not look like a change to whoever watches
        // the stores, or one pass would call for the next without end.
        if currentItem(record.item)?.fingerprint != ready.fingerprint {
            // Files first, as far as they are there; what is not comes
            // with a later pass (`reconcileFiles`).
            await downloadFiles(for: ready)
            let written = record.item.kind == .conversation
                ? guarded(record.item.id, { write(ready) }) == true
                : write(ready)
            guard written else {
                report.waiting += 1
                return
            }
            report.downloaded += 1
        }
        let current = currentItem(record.item)
        // What is here now is remembered as it is, even where the stores
        // wrote it slightly differently: only a change from this counts as
        // a change made here. A chat written without its project (which is
        // nowhere to be found yet) is looked at again on every pass, so it
        // moves into the project when that turns up.
        manifest.entries[name] = inStep(
            current, item: record.item, remoteFingerprint: fingerprint, version: ready == record ? version : nil)
    }

    private func deleteHere(_ item: SyncItemID) -> Bool {
        switch item.kind {
        case .persona: stores.deletePersona(item.id)
        case .project: stores.deleteProject(item.id)
        case .memory: stores.deleteFact(item.id)
        case .library: stores.deleteLibraryDocument(item.id)
        case .conversation:
            let stores = stores
            return guarded(item.id, {
                stores.deleteConversation(item.id)
                return true
            }) == true
        case .picture, .document: return false
        }
        return true
    }

    // MARK: Files

    private func hasFile(_ item: SyncItemID) -> Bool {
        item.kind == .picture ? stores.hasPicture(item.id) : stores.hasDocument(item.id)
    }

    private func uploadFile(_ item: SyncItemID) async throws {
        let name = SyncEnvelope.name(for: item, key: key)
        guard hasFile(item) else { return }
        if let there = remoteFiles[name] {
            if manifest.entries[name] == nil, there.isAvailable {
                manifest.entries[name] = SyncManifest.Entry(item: item, remoteVersion: there.version)
            }
            return
        }
        let contents: Data
        switch item.kind {
        case .picture:
            guard let data = try? Data(contentsOf: stores.pictureURL(item.id)) else { return }
            contents = data
        case .document:
            guard let text = try? String(contentsOf: stores.documentTextURL(item.id), encoding: .utf8) else { return }
            let title = (try? String(contentsOf: stores.documentNameURL(item.id), encoding: .utf8)) ?? ""
            guard let data = try? JSONEncoder().encode(SyncDocumentFile(name: title, text: text)) else { return }
            contents = data
        default:
            return
        }
        let meta = SyncEnvelope.Meta(kind: item.kind.rawValue, id: item.id, modifiedAt: now())
        let version = try await transport.write(try SyncEnvelope.seal(meta, contents: contents, name: name, key: key), to: name)
        remoteFiles[name] = SyncRemoteFile(name: name, version: version, isAvailable: true)
        manifest.entries[name] = SyncManifest.Entry(item: item, remoteVersion: version)
        report.filesUploaded += 1
    }

    /// Fetch one file if the folder has it. False when it is not there (or
    /// not readable) yet.
    @discardableResult
    private func downloadFile(_ item: SyncItemID) async -> Bool {
        let name = SyncEnvelope.name(for: item, key: key)
        guard !hasFile(item), let there = remoteFiles[name], there.isAvailable,
              let data = try? await transport.read(name),
              let (meta, contents) = try? SyncEnvelope.open(data, name: name, key: key),
              meta.kind == item.kind.rawValue, meta.id == item.id, !meta.deleted else { return false }
        switch item.kind {
        case .picture:
            guard stores.conversations.writeImageData(contents, for: item.id) else { return false }
        case .document:
            guard let file = try? JSONDecoder().decode(SyncDocumentFile.self, from: contents) else { return false }
            do {
                try FileManager.default.createDirectory(at: stores.documentsDirectory, withIntermediateDirectories: true)
                try file.text.write(to: stores.documentTextURL(item.id), atomically: true, encoding: .utf8)
                try file.name.write(to: stores.documentNameURL(item.id), atomically: true, encoding: .utf8)
                stores.protectDocument(item.id)
            } catch {
                Self.log.error("A synced document could not be stored: \(String(describing: error), privacy: .public)")
                try? FileManager.default.removeItem(at: stores.documentTextURL(item.id))
                return false
            }
        default:
            return false
        }
        manifest.entries[name] = SyncManifest.Entry(item: item, remoteVersion: there.version)
        report.filesDownloaded += 1
        return true
    }

    private func downloadFiles(for record: SyncRecord) async {
        for id in record.pictureIds { await downloadFile(SyncItemID(kind: .picture, id: id)) }
        for id in record.documentIds { await downloadFile(SyncItemID(kind: .document, id: id)) }
    }

    /// Bring the stored files in step with the records: send what is here
    /// and not there, fetch what is there and not here, and remove from the
    /// folder what no record refers to any more.
    private func reconcileFiles(local: [SyncItemID: LocalItem]) async throws {
        var wanted = Set<SyncItemID>()
        for here in local.values {
            for id in here.pictures { wanted.insert(SyncItemID(kind: .picture, id: id)) }
            for id in here.documents { wanted.insert(SyncItemID(kind: .document, id: id)) }
        }
        for item in wanted.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            if hasFile(item) {
                try await uploadFile(item)
            } else if await !downloadFile(item), remoteFiles[SyncEnvelope.name(for: item, key: key)] != nil {
                report.waiting += 1
            }
        }
        // A file this device put there or took from there, that nothing
        // here refers to and that is gone from this device: its record was
        // deleted, so its sealed copy goes too.
        for (name, entry) in manifest.entries where entry.item.kind.isFile {
            guard !wanted.contains(entry.item), !hasFile(entry.item) else { continue }
            try await transport.delete(name)
            remoteFiles[name] = nil
            manifest.entries[name] = nil
        }
    }
}
