//
//  BackupStores.swift
//  AIGoodbye
//
//  One door to everything the user created, for the two features that have
//  to read and write all of it: the encrypted backup and iCloud sync.
//
//  Each kind of data keeps living where it always has (conversations in
//  SwiftData, memory and projects in their files, pictures and documents on
//  disk); this reads them out as records (BackupRecords) and writes records
//  back through the stores' own methods, so whatever a store does when
//  something is added or deleted (announce it, delete files, keep its
//  lists sorted) still happens.
//
//  Tests build one of these per "device" on temporary folders.
//

import Foundation
import SwiftData
import Combine
import os

// MARK: - Recordings

/// The recordings as a backup needs them. RecordingStore is a singleton on
/// fixed folders; this lets a test stand in for it.
@MainActor
protocol RecordingArchive: AnyObject {
    var archivedRecordings: [Recording] { get }
    /// Where the audio files are.
    var audioDirectory: URL { get }
    @discardableResult func archiveAdd(_ recording: Recording) -> Bool
    func archiveUpdate(_ recording: Recording)
    func archiveDelete(_ recording: Recording)
}

extension RecordingStore: RecordingArchive {
    var archivedRecordings: [Recording] { recordings }
    var audioDirectory: URL { Self.directory }
    @discardableResult func archiveAdd(_ recording: Recording) -> Bool { add(recording) }
    func archiveUpdate(_ recording: Recording) { update(recording) }
    func archiveDelete(_ recording: Recording) { delete(recording) }
}

// MARK: - Storage

/// How much room each kind of data takes on this device, in bytes.
nonisolated struct StorageUsage: Equatable, Sendable {
    var conversations: Int64 = 0
    var pictures: Int64 = 0
    var documents: Int64 = 0
    var memory: Int64 = 0
    var recordings: Int64 = 0
    /// Downloaded AI models: shown for scale, never part of a backup.
    var models: Int64 = 0

    /// Everything a backup with audio would hold.
    var userData: Int64 { conversations + pictures + documents + memory + recordings }
}

// MARK: - The stores

@MainActor
final class UserDataStores {
    nonisolated static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "UserData")

    let conversations: ConversationManager
    let memory: MemoryStore
    let projects: ProjectStore
    let personas: PersonaStore
    let library: KnowledgeLibrary
    let recordings: any RecordingArchive
    /// Where document text is stored (`<id>.txt` and `<id>.name`, as
    /// DocumentIndex writes them).
    let documentsDirectory: URL
    /// Where settings, the word list and unsent drafts are kept.
    let defaults: UserDefaults

    /// Deletes a document's stored text. The app's DocumentIndex also
    /// forgets what it had cached of it.
    private let removeDocumentText: (UUID) async -> Void
    /// Called after settings were written to `defaults`: the app's live
    /// objects read them only once, at launch.
    private let settingsDidChange: () -> Void
    private let modelBytes: () -> Int64

    init(
        conversations: ConversationManager,
        memory: MemoryStore,
        projects: ProjectStore,
        personas: PersonaStore,
        library: KnowledgeLibrary,
        recordings: any RecordingArchive,
        documentsDirectory: URL,
        defaults: UserDefaults,
        removeDocumentText: ((UUID) async -> Void)? = nil,
        settingsDidChange: @escaping () -> Void = {},
        modelBytes: @escaping () -> Int64 = { 0 }
    ) {
        self.conversations = conversations
        self.memory = memory
        self.projects = projects
        self.personas = personas
        self.library = library
        self.recordings = recordings
        self.documentsDirectory = documentsDirectory
        self.defaults = defaults
        self.settingsDidChange = settingsDidChange
        self.modelBytes = modelBytes
        self.removeDocumentText = removeDocumentText ?? { id in
            for suffix in [".txt", ".name"] {
                try? FileManager.default.removeItem(
                    at: documentsDirectory.appendingPathComponent(id.uuidString + suffix))
            }
        }
    }

    /// The app's own stores.
    static func live(conversations: ConversationManager) -> UserDataStores {
        UserDataStores(
            conversations: conversations,
            memory: .shared,
            projects: .shared,
            personas: .shared,
            library: .shared,
            recordings: RecordingStore.shared,
            documentsDirectory: DocumentIndex.documentsDirectory(),
            defaults: .standard,
            removeDocumentText: { await DocumentIndex.shared.removeDocument($0) },
            settingsDidChange: { UserDataStores.reloadLiveSettings() },
            modelBytes: {
                AIModel.allModels
                    .filter { $0.backend == .mlx && $0.isDownloaded }
                    .reduce(Int64(0)) { $0 + ModelManager.shared.downloadedSizeBytes(for: $1) }
            }
        )
    }

    /// Bring the running app in line with settings a restore just wrote.
    /// SettingsManager and the stores read UserDefaults once, when they are
    /// created; without this a restored language or word list would only
    /// show after the next launch, and the first change made before then
    /// would write the old values back.
    private static func reloadLiveSettings() {
        let stored = UserDefaults.standard
        // A second manager reads the stored values the way the first did at
        // launch, defaults for missing keys included.
        let fresh = SettingsManager()
        let live = EngineHost.shared.settings
        live.temperature = fresh.temperature
        live.contextWindow = fresh.contextWindow
        live.hapticFeedbackEnabled = fresh.hapticFeedbackEnabled
        live.wifiOnlyDownloads = fresh.wifiOnlyDownloads
        live.speechRate = fresh.speechRate
        live.listeningSounds = fresh.listeningSounds
        if live.appLanguage != fresh.appLanguage { live.appLanguage = fresh.appLanguage }

        MemoryStore.shared.isEnabled = stored.object(forKey: "memory_enabled") as? Bool ?? true
        let persona = stored.string(forKey: "persona_selected").flatMap(UUID.init(uuidString:))
        if PersonaStore.shared.selectedId != persona { PersonaStore.shared.selectedId = persona }
        RecordingStore.shared.keepsAudio = stored.bool(forKey: "recordings_keep_audio")
        RecordingStore.shared.customVocabulary = stored.stringArray(forKey: SettingsRecord.wordListKey) ?? []
        if let data = stored.data(forKey: SettingsRecord.customModelsKey),
           let specs = try? JSONDecoder().decode([CustomModelSpec].self, from: data) {
            CustomModelRegistry.replace(with: specs)
        }
        EngineHost.shared.engine.resetSessions()
    }

    // MARK: - Conversations

    func record(of conversation: Conversation) -> ConversationRecord {
        ConversationRecord(
            id: conversation.id,
            title: conversation.title,
            createdAt: conversation.createdAt,
            updatedAt: conversation.updatedAt,
            folderId: conversation.folderId,
            isIncognito: conversation.isIncognito,
            attachedDocumentIds: conversation.attachedDocumentIds,
            attachedImageIds: conversation.attachedImageIds,
            messages: conversation.orderedMessages.map(ArchivedMessage.init),
            branches: conversation.branches
                .map { branch in
                    BranchRecord(
                        id: branch.id, parentMessageId: branch.parentMessageId, createdAt: branch.createdAt,
                        headTimestamp: branch.headTimestamp, messages: branch.messages)
                }
                .sorted { $0.id.uuidString < $1.id.uuidString },
            draft: defaults.string(forKey: ConversationManager.draftKey(for: conversation.id))
        )
    }

    func conversationRecord(_ id: UUID) -> ConversationRecord? {
        conversations.conversations.first { $0.id == id }.map(record(of:))
    }

    /// The conversations a backup holds: every one but a private chat.
    ///
    /// A private chat is deleted the moment it is left
    /// (`ChatViewModel+Incognito`). A backup made while one was open used
    /// to carry it, with its pictures and documents, into a file the user
    /// keeps for years and restores on other devices: the one chat that
    /// was promised to be gone. So a backup passes it over, as sync does,
    /// and replacing everything with a backup does not take one away.
    var archivableConversationIds: [UUID] {
        conversations.conversations.filter { !$0.isIncognito }.map(\.id)
    }

    /// Write a conversation: a new one, or the one with this id brought to
    /// exactly the record's state. Returns false when the store refused.
    @discardableResult
    func apply(_ record: ConversationRecord) -> Bool {
        guard conversations.storeRecord(record) else { return false }
        if let draft = record.draft, !draft.isEmpty {
            defaults.set(draft, forKey: ConversationManager.draftKey(for: record.id))
        }
        return true
    }

    func deleteConversation(_ id: UUID) {
        guard let conversation = conversations.conversations.first(where: { $0.id == id }) else { return }
        conversations.deleteConversation(conversation)
    }

    // MARK: - Projects

    func projectRecords() -> [ProjectRecord] {
        conversations.folders.map { folder in
            let settings = projects.projects[folder.id]
            return ProjectRecord(
                id: folder.id,
                name: folder.name,
                createdAt: folder.createdAt,
                instructions: settings?.instructions ?? "",
                documents: (settings?.documents ?? []).map {
                    ProjectDocumentRecord(
                        id: $0.id, name: $0.name, addedAt: $0.addedAt,
                        characterCount: $0.characterCount, ownsText: $0.ownsText)
                },
                defaultPersonaId: settings?.defaultPersonaId,
                updatedAt: max(settings?.updatedAt ?? folder.createdAt, folder.createdAt)
            )
        }
    }

    /// Write a project: the folder, and its instructions, documents and
    /// persona through ProjectStore, which announces each change so an
    /// open chat rebuilds its prompt.
    func apply(_ record: ProjectRecord) throws {
        guard conversations.storeFolder(id: record.id, name: record.name, createdAt: record.createdAt) else {
            throw BackupError.cannotWrite
        }
        try projects.setInstructions(record.instructions, for: record.id)
        try projects.setDefaultPersona(record.defaultPersonaId, for: record.id)
        let wanted = Set(record.documents.map(\.id))
        for document in projects.settings(for: record.id).documents where !wanted.contains(document.id) {
            try projects.removeDocument(document.id, from: record.id)
        }
        for document in record.documents {
            try projects.attachDocument(
                id: document.id, name: document.name, characterCount: document.characterCount, to: record.id)
        }
    }

    /// Delete a folder as the side menu does, keeping its chats (they move
    /// out of the folder), and with it what it had as a project.
    func deleteProject(_ id: UUID) {
        if let folder = conversations.folders.first(where: { $0.id == id }) {
            conversations.deleteFolder(folder, deleteContents: false)
        }
        projects.deleteProject(id)
    }

    // MARK: - Memory

    func apply(_ fact: MemoryFact) {
        if let existing = memory.facts.first(where: { $0.id == fact.id }) {
            guard existing != fact else { return }
            memory.delete(existing)
        }
        memory.restore([fact])
    }

    func deleteFact(_ id: UUID) {
        if let fact = memory.facts.first(where: { $0.id == id }) { memory.delete(fact) }
    }

    // MARK: - Personas

    func personaRecords() -> [PersonaRecord] {
        personas.custom.map { PersonaRecord(id: $0.id, name: $0.name, instructions: $0.instructions, symbol: $0.symbol) }
    }

    func apply(_ record: PersonaRecord) {
        let persona = Persona(id: record.id, name: record.name, instructions: record.instructions, symbol: record.symbol)
        if personas.custom.contains(where: { $0.id == record.id }) {
            personas.update(persona)
        } else {
            personas.add(persona)
        }
    }

    func deletePersona(_ id: UUID) {
        if let persona = personas.custom.first(where: { $0.id == id }) { personas.delete(persona) }
    }

    // MARK: - Library

    func libraryRecords() -> [LibraryRecord] {
        library.documents.map {
            LibraryRecord(id: $0.id, name: $0.name, addedAt: $0.addedAt, characterCount: $0.characterCount, isEnabled: $0.isEnabled)
        }
    }

    func apply(_ record: LibraryRecord) throws {
        if !library.documents.contains(where: { $0.id == record.id }) {
            try library.adopt(id: record.id, name: record.name, characterCount: record.characterCount)
        }
        if let document = library.documents.first(where: { $0.id == record.id }), document.isEnabled != record.isEnabled {
            library.setEnabled(record.isEnabled, for: document)
        }
    }

    func deleteLibraryDocument(_ id: UUID) {
        if let document = library.documents.first(where: { $0.id == id }) { library.delete(document) }
    }

    // MARK: - Settings

    func settingsRecord() -> SettingsRecord {
        SettingsRecord.read(from: defaults)
    }

    /// Replace the settings with a backup's.
    func apply(_ record: SettingsRecord) {
        record.write(to: defaults)
        settingsDidChange()
    }

    /// Merging keeps this device's settings; only the word list, which is
    /// a list of the user's own entries, gains what the backup has more.
    func mergeWordList(_ words: [String]) {
        var list = defaults.stringArray(forKey: SettingsRecord.wordListKey) ?? []
        let known = Set(list.map { $0.lowercased() })
        let added = words.filter { !known.contains($0.lowercased()) }
        guard !added.isEmpty else { return }
        list += added
        defaults.set(list, forKey: SettingsRecord.wordListKey)
        settingsDidChange()
    }

    // MARK: - Files

    func pictureURL(_ id: UUID) -> URL { conversations.imageURL(for: id) }
    func documentTextURL(_ id: UUID) -> URL { documentsDirectory.appendingPathComponent(id.uuidString + ".txt") }
    func documentNameURL(_ id: UUID) -> URL { documentsDirectory.appendingPathComponent(id.uuidString + ".name") }

    func hasPicture(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: pictureURL(id).path) }
    func hasDocument(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: documentTextURL(id).path) }

    /// The same protection DocumentIndex gives a document it stores.
    func protectDocument(_ id: UUID) {
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete], ofItemAtPath: documentTextURL(id).path)
    }

    func removeDocument(_ id: UUID) async {
        await removeDocumentText(id)
    }

    /// Every stored picture and document some record refers to.
    func referencedFiles() -> (pictures: Set<UUID>, documents: Set<UUID>) {
        var pictures = Set<UUID>()
        var documents = Set<UUID>()
        for conversation in conversations.conversations {
            let record = record(of: conversation)
            pictures.formUnion(record.pictureIds)
            documents.formUnion(record.documentIds)
        }
        documents.formUnion(library.documents.map(\.id))
        documents.formUnion(projects.allDocumentIds)
        documents.formUnion(recordings.archivedRecordings.compactMap(\.libraryDocumentId))
        return (pictures, documents)
    }

    // MARK: - Delete everything

    /// Everything the user created, gone from this device: conversations
    /// with their pictures and documents, projects, memory, personas, the
    /// library, recordings with their audio, the word list and drafts.
    /// Settings and downloaded models stay.
    func deleteEverything() async {
        conversations.clearAllData()
        projects.deleteAll()
        memory.deleteAll()
        for persona in personas.custom { personas.delete(persona) }
        library.deleteAll()
        for recording in recordings.archivedRecordings { recordings.archiveDelete(recording) }
        defaults.removeObject(forKey: SettingsRecord.wordListKey)
        settingsDidChange()
        // Whatever document text is still on disk belonged to something
        // that is gone now.
        let names = (try? FileManager.default.contentsOfDirectory(atPath: documentsDirectory.path)) ?? []
        for id in Set(names.compactMap({ UUID(uuidString: ($0 as NSString).deletingPathExtension) })) {
            await removeDocumentText(id)
        }
    }

    // MARK: - Storage used

    func storageUsage() async -> StorageUsage {
        var storeFiles: [URL] = []
        if let store = conversations.modelContainer?.configurations.first?.url {
            storeFiles = ["", "-wal", "-shm"].map { URL(fileURLWithPath: store.path + $0) }
        }
        let pictures = conversations.imagesDirectoryURL
        let documents = documentsDirectory
        let memoryDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AiGoodbyeMemory", isDirectory: true)
        let audio = recordings.audioDirectory
        let models = modelBytes()
        return await Task.detached(priority: .utility) {
            var usage = StorageUsage()
            usage.conversations = storeFiles.reduce(0) { $0 + Self.size(ofFile: $1) }
            usage.pictures = Self.size(ofDirectory: pictures)
            usage.documents = Self.size(ofDirectory: documents)
            usage.memory = Self.size(ofDirectory: memoryDirectory)
            usage.recordings = Self.size(ofDirectory: audio)
            usage.models = models
            return usage
        }.value
    }

    nonisolated static func size(ofFile url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
    }

    nonisolated static func size(ofDirectory url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
        }
        return total
    }
}

// MARK: - Writing records into the conversation store

extension ArchivedMessage {
    /// Bring a stored message to this record's state, field by field. The
    /// message object stays the same one, so whatever holds it (the chat on
    /// screen) keeps a valid message.
    func write(into message: Message) {
        message.role = messageRole
        message.content = content
        message.timestamp = timestamp
        message.isVoiceMessage = isVoiceMessage
        message.attachmentType = attachmentType.flatMap(AttachmentType.init(rawValue:))
        message.attachmentId = attachmentId
        message.hiddenContext = hiddenContext
        message.attachmentsData = attachmentsData
        message.variantsData = variantsData
        message.selectedVariantIndex = selectedVariantIndex
        message.sourcesData = sourcesData
        message.answeredBy = answeredBy
        message.modelName = modelName
        message.statsData = statsData
    }
}

extension ConversationManager {

    /// Write a conversation record into the store: insert it, or bring the
    /// conversation with its id to exactly the record's state. Messages
    /// both have are updated in place; only messages and branches the
    /// record does not hold are deleted. One save: all of it or nothing.
    @discardableResult
    func storeRecord(_ record: ConversationRecord) -> Bool {
        guard isStoreLoaded, let context = modelContainer?.mainContext else { return false }
        let existing = conversations.first { $0.id == record.id }
        let conversation = existing ?? Conversation(
            id: record.id, title: record.title, folderId: record.folderId, isIncognito: record.isIncognito)
        if existing == nil { context.insert(conversation) }
        conversation.title = record.title
        conversation.createdAt = record.createdAt
        conversation.updatedAt = record.updatedAt
        conversation.folderId = record.folderId
        conversation.isIncognito = record.isIncognito
        conversation.attachedDocumentIds = record.attachedDocumentIds
        conversation.attachedImageIds = record.attachedImageIds

        var stored: [UUID: Message] = [:]
        for message in conversation.messages { stored[message.id] = message }
        let wanted = Set(record.messages.map(\.id))
        for (id, message) in stored where !wanted.contains(id) { context.delete(message) }
        for entry in record.messages {
            if let message = stored[entry.id] {
                entry.write(into: message)
            } else {
                let message = entry.makeMessage()
                context.insert(message)
                message.conversation = conversation
            }
        }

        var storedBranches: [UUID: ConversationBranch] = [:]
        for branch in conversation.branches { storedBranches[branch.id] = branch }
        let wantedBranches = Set(record.branches.map(\.id))
        for (id, branch) in storedBranches where !wantedBranches.contains(id) { context.delete(branch) }
        for entry in record.branches {
            if let branch = storedBranches[entry.id] {
                if branch.parentMessageId != entry.parentMessageId { branch.parentMessageId = entry.parentMessageId }
                // Rewritten only when the messages differ: the stored bytes
                // of an unchanged branch are left alone.
                if branch.messages != entry.messages {
                    branch.payload = StoredJSON.data(entry.messages) ?? Data()
                    branch.messageCount = entry.messages.count
                    branch.preview = entry.messages.first.map { Conversation.plainPreview($0.content) } ?? ""
                }
                branch.createdAt = entry.createdAt
                branch.headTimestamp = entry.headTimestamp
            } else {
                let branch = ConversationBranch(id: entry.id, parentMessageId: entry.parentMessageId, messages: entry.messages)
                branch.createdAt = entry.createdAt
                branch.headTimestamp = entry.headTimestamp
                context.insert(branch)
                branch.conversation = conversation
            }
        }

        // The list row's summary, from the record: a message deleted above
        // must not be read again.
        let newest = record.messages.max { $0.timestamp < $1.timestamp }
        conversation.lastPreview = newest.map { Conversation.plainPreview($0.content) } ?? ""
        conversation.messageCount = record.messages.count

        do {
            try context.save()
        } catch {
            Self.log.error("A conversation record could not be stored: \(String(describing: error), privacy: .public)")
            context.rollback()
            return false
        }
        if existing == nil { conversations.append(conversation) }
        conversations.sort { $0.updatedAt > $1.updatedAt }
        return true
    }

    /// Create the folder with this id, or rename the one that has it.
    @discardableResult
    func storeFolder(id: UUID, name: String, createdAt: Date) -> Bool {
        guard isStoreLoaded, let context = modelContainer?.mainContext else { return false }
        if let folder = folders.first(where: { $0.id == id }) {
            if folder.name != name { renameFolder(folder, to: name) }
            return true
        }
        let folder = Folder(id: id, name: name)
        folder.createdAt = createdAt
        context.insert(folder)
        do {
            try context.save()
        } catch {
            Self.log.error("A folder could not be stored: \(String(describing: error), privacy: .public)")
            context.rollback()
            return false
        }
        folders.append(folder)
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return true
    }
}
