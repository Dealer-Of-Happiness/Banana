//
//  UserDataTestSupport.swift
//  AIGoodbyeTests
//
//  Shared by the backup and sync tests: a whole "device" on temporary
//  folders (its own conversation store in memory, memory, projects,
//  personas, library, recordings, documents and settings), a rich set of
//  invented data to fill it with, and a snapshot of everything on it to
//  compare two devices by.
//
//  Nothing here touches what the host app has stored. Invented names.
//

import CryptoKit
import Foundation
import Testing
@testable import AIGoodbye

/// Stores document text in a folder the way DocumentIndex does
/// (`<id>.txt` and `<id>.name`).
actor FolderDocumentIndex: ProjectDocumentStoring {
    let directory: URL

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func store(name: String, fullText: String) async throws -> UUID {
        let id = UUID()
        try fullText.write(to: directory.appendingPathComponent(id.uuidString + ".txt"), atomically: true, encoding: .utf8)
        try name.write(to: directory.appendingPathComponent(id.uuidString + ".name"), atomically: true, encoding: .utf8)
        return id
    }

    func removeDocument(_ id: UUID) async {
        for suffix in [".txt", ".name"] {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(id.uuidString + suffix))
        }
    }
}

/// Stands in for RecordingStore.
@MainActor
final class FakeRecordings: RecordingArchive {
    private(set) var archivedRecordings: [Recording] = []
    let audioDirectory: URL

    init(directory: URL) {
        audioDirectory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    @discardableResult
    func archiveAdd(_ recording: Recording) -> Bool {
        guard !archivedRecordings.contains(where: { $0.id == recording.id }) else { return true }
        archivedRecordings.append(recording)
        return true
    }

    func archiveUpdate(_ recording: Recording) {
        guard let index = archivedRecordings.firstIndex(where: { $0.id == recording.id }) else { return }
        archivedRecordings[index] = recording
    }

    func archiveDelete(_ recording: Recording) {
        if let name = recording.audioFileName {
            try? FileManager.default.removeItem(at: audioDirectory.appendingPathComponent(name))
        }
        archivedRecordings.removeAll { $0.id == recording.id }
    }
}

/// Keeps the safety copy's passphrase in memory; a test can make it
/// unreadable to see what a restore does then.
@MainActor
final class MemorySafetySecret: SafetySecretKeeping {
    var stored: String?
    var isBroken = false

    func loadSecret() -> String? { isBroken ? "not the passphrase" : stored }
    func saveSecret(_ secret: String?) { stored = secret }
}

/// Everything on a device, in a form two devices can be compared by.
struct DeviceSnapshot: Equatable {
    var conversations: [ConversationRecord]
    var projects: [ProjectRecord]
    var facts: [MemoryFact]
    var personas: [PersonaRecord]
    var library: [LibraryRecord]
    /// Each recording written out as one line: `Recording` compares on the
    /// main thread only, and a snapshot is compared anywhere.
    var recordings: [String]
    var settings: SettingsRecord
    /// File contents by id.
    var pictures: [UUID: String]
    var documents: [UUID: String]
    var audio: [String: Int]

    /// What sync carries: no incognito chats, no drafts, no recordings, no
    /// settings.
    var synced: DeviceSnapshot {
        var copy = self
        copy.conversations = conversations.filter { !$0.isIncognito }.map(\.canonical)
        copy.recordings = []
        copy.settings = SettingsRecord()
        copy.audio = [:]
        return copy
    }
}

/// One device: its own stores on its own temporary folders.
@MainActor
final class DeviceHarness {
    let root: URL
    let defaults: UserDefaults
    let manager: ConversationManager
    let memory: MemoryStore
    let index: FolderDocumentIndex
    let projects: ProjectStore
    let personas: PersonaStore
    let library: KnowledgeLibrary
    let recordings: FakeRecordings
    let stores: UserDataStores
    let secret = MemorySafetySecret()
    private let suiteName: String

    var documentsDirectory: URL { root.appendingPathComponent("documents", isDirectory: true) }

    init() async {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-device-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suiteName = "aig.device.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        // The Keychain clean-up is the host app's business.
        defaults.set(true, forKey: "didRemoveFolderLockKeychainItems")

        manager = ConversationManager(imagesDirectory: root.appendingPathComponent("images", isDirectory: true), defaults: defaults)
        await manager.initialize(inMemory: true)
        let memoryDirectory = root.appendingPathComponent("memory", isDirectory: true)
        memory = MemoryStore(directory: memoryDirectory, defaults: defaults)
        let documents = root.appendingPathComponent("documents", isDirectory: true)
        let index = FolderDocumentIndex(directory: documents)
        self.index = index
        projects = ProjectStore(directory: memoryDirectory, memory: memory, index: index)
        personas = PersonaStore(defaults: defaults)
        library = KnowledgeLibrary(fileURL: memoryDirectory.appendingPathComponent("library.json"), index: index)
        recordings = FakeRecordings(directory: root.appendingPathComponent("recordings", isDirectory: true))
        stores = UserDataStores(
            conversations: manager, memory: memory, projects: projects, personas: personas, library: library,
            recordings: recordings, documentsDirectory: documents, defaults: defaults,
            removeDocumentText: { await index.removeDocument($0) }
        )
    }

    func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    /// A backup service on this device, with few rounds of key derivation
    /// so a test does not spend a second on every file.
    func backupService() -> BackupService {
        let service = BackupService(
            stores: stores, safetyDirectory: root.appendingPathComponent("safety", isDirectory: true), secret: secret)
        service.rounds = 1_000
        return service
    }

    func fileURL(_ name: String) -> URL {
        root.appendingPathComponent(name)
    }

    // MARK: Filling it

    @discardableResult
    func writePicture(_ id: UUID = UUID(), bytes: Int = 4_000) -> UUID {
        var data = Data([0xFF, 0xD8])
        data.append(Data((0..<bytes).map { _ in UInt8.random(in: 0...255) }))
        data.append(contentsOf: [0xFF, 0xD9])
        #expect(manager.writeImageData(data, for: id))
        return id
    }

    /// A chat with a question and an answer.
    @discardableResult
    func addChat(_ title: String, question: String = "Wie weit ist es von Lindau nach Bregenz?",
                 answer: String = "Etwa neun Kilometer am See entlang.", folder: Folder? = nil) -> Conversation {
        let chat = manager.createConversation(title: title, folderId: folder?.id)
        _ = manager.addMessage(to: chat, role: .user, content: question)
        _ = manager.addMessage(to: chat, role: .assistant, content: answer, modelName: "Qwen3.5 2B")
        return chat
    }

    /// Add one more exchange to a chat, as typing and getting an answer does.
    func extend(_ chat: Conversation, question: String, answer: String) {
        _ = manager.addMessage(to: chat, role: .user, content: question)
        _ = manager.addMessage(to: chat, role: .assistant, content: answer, modelName: "Qwen3.5 2B")
    }

    struct Seed {
        let folder: Folder
        let chat: Conversation
        let incognito: Conversation
        let picture: UUID
        let attachedDocument: UUID
        let projectDocument: UUID
        let libraryDocument: UUID
        let persona: Persona
        let audioName: String
    }

    /// One of everything: a project with instructions, a document, a
    /// persona and a fact; a chat in it with a picture, a document, sources,
    /// a regenerated answer and an edited message (so a branch); an
    /// incognito chat; global facts; a library document; a recording with
    /// audio larger than one sealed piece; settings, a word list, a draft.
    func seedRichData() async throws -> Seed {
        let persona = Persona(name: "Reiseplaner", instructions: "Plane kurze Wege und nenne Fahrzeiten.", symbol: "map")
        personas.add(persona)

        let folder = manager.createFolder(name: "Reise an den Bodensee")
        try projects.setInstructions("Antworte knapp. Wir reisen mit dem Zug.", for: folder.id)
        try projects.setDefaultPersona(persona.id, for: folder.id)
        let projectDocument = try await projects.addDocument(
            name: "Fahrplan.txt", fullText: "Lindau ab 09:12, Bregenz an 09:24. Konstanz mit dem Schiff.", to: folder.id)
        projects.remember("Mara Lindqvist reist mit", in: folder.id, pinned: true)

        let picture = writePicture()
        let attachedDocument = try await index.store(
            name: "Hotel.pdf", fullText: "Hotel am Hafen, Lindau. Zwei Nächte, Zimmer 12, Jonas von Halden.")

        let chat = manager.createConversation(folderId: folder.id)
        let first = manager.addMessage(
            to: chat, role: .user, content: "Was steht in der Buchung?",
            attachments: [
                MessageAttachment(id: picture, type: .image),
                MessageAttachment(id: attachedDocument, type: .document, name: "Hotel.pdf")
            ])
        let answer = manager.addMessage(
            to: chat, role: .assistant, content: "Zwei Nächte im Hotel am Hafen, Zimmer 12.",
            modelName: "Qwen3.5 2B", answeredBy: nil,
            sources: [SourceReference(kind: .document, title: "Hotel.pdf", documentId: attachedDocument, quote: "Zwei Nächte, Zimmer 12")],
            stats: GenerationStats(duration: 2.5, rate: 31, unit: .tokens, count: 77))
        manager.addVariant(to: answer, text: "Die Buchung nennt zwei Nächte in Zimmer 12.", modelName: "Qwen3.5 4B")
        let second = manager.addMessage(to: chat, role: .user, content: "Und wann fährt der Zug?")
        _ = manager.addMessage(to: chat, role: .assistant, content: "Um 09:12 ab Lindau.", answeredBy: "document-lookup")
        // Edit the second question: the old tail becomes a branch.
        let edited = try #require(manager.editAndBranch(second, newContent: "Und wann fährt das Schiff nach Konstanz?"))
        _ = manager.addMessage(to: chat, role: .assistant, content: "Das steht nicht im Fahrplan.")
        #expect(first.conversation === chat)
        #expect(edited.conversation === chat)
        #expect(chat.branches.count == 1)

        let incognito = manager.createConversation(title: "Geschenk für Mara", isIncognito: true)
        _ = manager.addMessage(to: incognito, role: .user, content: "Ideen für ein Geschenk?")
        _ = manager.addMessage(to: incognito, role: .assistant, content: "Ein Buch über den Bodensee.")

        memory.remember("Ich heiße Jonas von Halden", source: .chat, pinned: true)
        memory.remember("Ich wohne in Lindau")
        memory.remember("Mein Igel heißt Igel-the-Lotti-Rocker", category: .other, source: .suggested)

        let libraryDocument = try await library.add(
            name: "Reisenotizen.md", fullText: "Bregenz: Seebühne. Konstanz: Münster. Lindau: Hafen mit Löwe.")

        let audioName = "aufnahme-1.m4a"
        // Larger than one sealed piece of a backup, so the audio crosses
        // piece boundaries.
        let audio = Data((0..<(BackupFormat.pieceSize * 2 + 12_345)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try audio.write(to: recordings.audioDirectory.appendingPathComponent(audioName))
        recordings.archiveAdd(Recording(
            title: "Besprechung in Bregenz", duration: 754, transcript: "Wir treffen uns am Hafen.",
            summary: "Treffen am Hafen.", audioFileName: audioName, languageCode: "de-DE"))
        recordings.archiveAdd(Recording(
            title: "Notiz ohne Ton", duration: 12, transcript: "Fahrkarten kaufen.", summary: nil,
            audioFileName: nil, languageCode: "de-DE"))

        defaults.set(0.3, forKey: "ai_temperature")
        defaults.set(16_384, forKey: "ai_context_window")
        defaults.set("de", forKey: "app_language")
        defaults.set(false, forKey: "haptic_feedback")
        defaults.set(["Jonas von Halden", "Igel-the-Lotti-Rocker"], forKey: SettingsRecord.wordListKey)
        defaults.set("Noch eine Frage zum", forKey: ConversationManager.draftKey(for: chat.id))

        return Seed(
            folder: folder, chat: chat, incognito: incognito, picture: picture,
            attachedDocument: attachedDocument, projectDocument: projectDocument.id,
            libraryDocument: libraryDocument.id, persona: persona, audioName: audioName)
    }

    // MARK: Looking at it

    func snapshot() -> DeviceSnapshot {
        var pictures: [UUID: String] = [:]
        var documents: [UUID: String] = [:]
        var audio: [String: Int] = [:]
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: manager.imagesDirectoryURL.path)) ?? [] {
            guard let id = UUID(uuidString: (name as NSString).deletingPathExtension),
                  let data = try? Data(contentsOf: manager.imagesDirectoryURL.appendingPathComponent(name)) else { continue }
            pictures[id] = RecordDigest.hex(SHA256.hash(data: data))
        }
        for name in (try? fm.contentsOfDirectory(atPath: documentsDirectory.path)) ?? [] where name.hasSuffix(".txt") {
            guard let id = UUID(uuidString: (name as NSString).deletingPathExtension) else { continue }
            let text = (try? String(contentsOf: stores.documentTextURL(id), encoding: .utf8)) ?? ""
            let title = (try? String(contentsOf: stores.documentNameURL(id), encoding: .utf8)) ?? ""
            documents[id] = title + "\n" + text
        }
        for name in (try? fm.contentsOfDirectory(atPath: recordings.audioDirectory.path)) ?? [] {
            audio[name] = Int(UserDataStores.size(ofFile: recordings.audioDirectory.appendingPathComponent(name)))
        }
        return DeviceSnapshot(
            conversations: manager.conversations.map { stores.record(of: $0) }
                .map { record in
                    var ordered = record.canonical
                    ordered.draft = record.draft
                    return ordered
                }
                .sorted { $0.id.uuidString < $1.id.uuidString },
            projects: stores.projectRecords().map(\.canonical).sorted { $0.id.uuidString < $1.id.uuidString },
            facts: memory.facts.map(\.canonical).sorted { $0.id.uuidString < $1.id.uuidString },
            personas: stores.personaRecords().sorted { $0.id.uuidString < $1.id.uuidString },
            library: stores.libraryRecords().map(\.canonical).sorted { $0.id.uuidString < $1.id.uuidString },
            recordings: recordings.archivedRecordings
                .map { recording in
                    [recording.id.uuidString, recording.title, String(recording.createdAt.timeIntervalSinceReferenceDate),
                     String(recording.duration), recording.transcript, recording.summary ?? "-",
                     recording.audioFileName ?? "-", recording.languageCode,
                     recording.libraryDocumentId?.uuidString ?? "-"].joined(separator: "|")
                }
                .sorted(),
            settings: stores.settingsRecord(),
            pictures: pictures,
            documents: documents,
            audio: audio
        )
    }

    /// Every message id on the device, on screen or in a branch.
    func allMessageIds(in chat: UUID) -> Set<UUID> {
        Set(stores.conversationRecord(chat)?.allMessages.map(\.id) ?? [])
    }

    func chat(_ id: UUID) -> Conversation? {
        manager.conversations.first { $0.id == id }
    }
}

/// The stores delete a document's text in a task of their own.
@MainActor
func waitUntil(_ condition: () async -> Bool) async {
    for _ in 0..<400 {
        if await condition() { return }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
}
