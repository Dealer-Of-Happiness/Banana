//
//  IntentTestSupport.swift
//  AIGoodbyeTests
//
//  Shared by the Siri, Shortcuts, Spotlight and Live Activity tests: every
//  store an intent reads, on temporary folders and a conversation store in
//  memory, as one `SystemContent`. Nothing here touches what the host app
//  has saved on the Simulator. Invented names and content.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
final class SystemHarness {
    let root: URL
    let defaults: UserDefaults
    let manager: ConversationManager
    let memory: MemoryStore
    let index: FolderDocumentIndex
    let projects: ProjectStore
    let personas: PersonaStore
    let library: KnowledgeLibrary
    let recordings: RecordingStore
    private let suiteName: String

    /// The models a shortcut may name on this invented device.
    var models: [AIModel] = [.appleIntelligence, .qwen35_2B]

    init() async {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-system-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suiteName = "aig.system.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        // The Keychain clean-up is the host app's business.
        defaults.set(true, forKey: "didRemoveFolderLockKeychainItems")

        manager = ConversationManager(imagesDirectory: root.appendingPathComponent("images", isDirectory: true), defaults: defaults)
        await manager.initialize(inMemory: true)
        let memoryDirectory = root.appendingPathComponent("memory", isDirectory: true)
        memory = MemoryStore(directory: memoryDirectory, defaults: defaults)
        let index = FolderDocumentIndex(directory: root.appendingPathComponent("documents", isDirectory: true))
        self.index = index
        projects = ProjectStore(directory: memoryDirectory, memory: memory, index: index)
        personas = PersonaStore(defaults: defaults)
        library = KnowledgeLibrary(fileURL: memoryDirectory.appendingPathComponent("library.json"), index: index)
        recordings = RecordingStore(directory: root.appendingPathComponent("recordings", isDirectory: true), defaults: defaults)
    }

    func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    /// The stores as an intent sees them.
    func content(_ exposure: SystemExposure = .open) -> SystemContent {
        let documents = index.directory
        return SystemContent(
            conversations: manager, recordings: recordings, library: library, projects: projects,
            personas: personas, memory: memory, models: models, exposure: exposure,
            documentText: { id in
                try? String(contentsOf: documents.appendingPathComponent(id.uuidString + ".txt"), encoding: .utf8)
            }
        )
    }

    // MARK: Filling it

    /// A chat with a question and an answer.
    @discardableResult
    func addChat(
        _ title: String,
        question: String = "Wie weit ist es von Lindau nach Bregenz?",
        answer: String = "Etwa neun Kilometer am See entlang.",
        folder: Folder? = nil,
        incognito: Bool = false
    ) -> Conversation {
        let chat = manager.createConversation(title: title, folderId: folder?.id, isIncognito: incognito)
        _ = manager.addMessage(to: chat, role: .user, content: question)
        _ = manager.addMessage(to: chat, role: .assistant, content: answer, modelName: "Qwen3.5 2B")
        return chat
    }

    @discardableResult
    func addRecording(
        _ title: String,
        transcript: String = "Jonas von Halden eröffnet die Sitzung in Lindau. Mara Lindqvist berichtet über den Fahrplan.",
        summary: String? = nil,
        createdAt: Date = Date()
    ) -> Recording {
        let recording = Recording(
            title: title, createdAt: createdAt, duration: 754, transcript: transcript,
            summary: summary, audioFileName: nil, languageCode: "de"
        )
        #expect(recordings.add(recording))
        return recording
    }
}

/// Runs `body` with a fresh set of stores.
@MainActor
func withSystem(_ body: (SystemHarness) async throws -> Void) async rethrows {
    let harness = await SystemHarness()
    defer { harness.cleanUp() }
    try await body(harness)
}

extension SystemExposure {
    /// The Face ID lock is on and engaged.
    static let locked = SystemExposure(termsAccepted: true, isLocked: true, lockEnabled: true, showInSpotlight: true)
    /// The lock is on, but the user is in the app right now.
    static let unlockedWithLock = SystemExposure(termsAccepted: true, isLocked: false, lockEnabled: true, showInSpotlight: true)
    /// "Show in Spotlight" is switched off.
    static let hidden = SystemExposure(termsAccepted: true, isLocked: false, lockEnabled: false, showInSpotlight: false)
    /// The terms have not been accepted yet.
    static let beforeTerms = SystemExposure(termsAccepted: false, isLocked: false, lockEnabled: false, showInSpotlight: true)
}
