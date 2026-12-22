//
//  ProjectStore.swift
//  AIGoodbye
//
//  What makes a folder a project: instructions that every chat in it
//  follows, facts that belong to it and not to the user's life in general,
//  documents every chat in it can consult, and a persona it starts with.
//
//  Kept beside the folder, not in it: `Folder` is a SwiftData model, and
//  none of this needs a schema change. One file in Application Support,
//  keyed by the folder's id. The project's facts live in `MemoryStore`
//  (each fact carries its project's id); this store reads and writes them
//  for a folder and deletes them with it.
//
//  Whoever deletes a folder calls `deleteProject`; `removeProjects(notIn:)`
//  at launch catches a folder that went away without that.
//

import Foundation
import Combine

/// A document of a project. The text is in `DocumentIndex` under the same id.
nonisolated struct ProjectDocument: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var addedAt: Date
    var characterCount: Int
    /// The project stored the text itself (`addDocument`) and deletes it
    /// when the document or the project goes. False for a document that
    /// came from a chat or the library (`attachDocument`), whose text is
    /// theirs to delete.
    var ownsText: Bool
}

nonisolated struct ProjectSettings: Codable, Equatable, Sendable {
    var folderId: UUID
    /// Free text every chat in the project follows.
    var instructions: String = ""
    var documents: [ProjectDocument] = []
    /// The persona a chat in this project uses, or nil for the one
    /// selected in the app.
    var defaultPersonaId: UUID?
    var updatedAt: Date = Date()

    /// Nothing set: not worth a line in the file.
    var isEmpty: Bool {
        instructions.isEmpty && documents.isEmpty && defaultPersonaId == nil
    }
}

/// Where a project's documents are stored. `DocumentIndex` in the app; a
/// stand-in in tests.
nonisolated protocol ProjectDocumentStoring: Sendable {
    func store(name: String, fullText: String) async throws -> UUID
    func removeDocument(_ id: UUID) async
}

extension DocumentIndex: ProjectDocumentStoring {}

nonisolated enum ProjectError: LocalizedError, Equatable {
    case tooManyDocuments
    case fileUnreadable

    var errorDescription: String? {
        switch self {
        case .tooManyDocuments:
            return L10n.text("This project already has the most documents it can hold. Remove one to add another.")
        case .fileUnreadable:
            return L10n.text("The project settings couldn't be read, so nothing can be changed until they are repaired. Restart the app and try again.")
        }
    }
}

@MainActor
final class ProjectStore: ObservableObject {
    static let shared = ProjectStore()

    /// What changed in a project.
    nonisolated enum Change: String, Sendable {
        case instructions, documents, persona, facts, deleted
    }

    /// Settings by folder id. A folder nobody has set anything for has no
    /// entry; `settings(for:)` gives it empty ones.
    @Published private(set) var projects: [UUID: ProjectSettings] = [:]

    /// Every change, as it happens: the chat rebuilds its prompt for the
    /// folder named (`PromptBuilder.Output.signature` then says whether
    /// the session has to be restarted).
    let changes = PassthroughSubject<(folderId: UUID, change: Change), Never>()

    /// The same for code that does not use Combine. `userInfo` carries
    /// "folderId" (UUID) and "change" (`Change.rawValue`).
    nonisolated static let didChangeNotification = Notification.Name("AiGoodbyeProjectStoreDidChange")

    /// Room for a real brief: about two pages. The prompt takes of it what
    /// the model's tier allows (`PromptBuilder.Budget.projectInstructions`).
    nonisolated static let maxInstructionCharacters = 8000
    /// Each document of a project is searched with every message in it, so
    /// their number is bounded like the library's switched-on documents.
    nonisolated static let maxDocuments = 5

    private let fileURL: URL
    private let memory: MemoryStore
    private let index: any ProjectDocumentStoring
    private var memoryWatch: AnyCancellable?
    private var factsByProject: [UUID: [MemoryFact]] = [:]

    /// True when the file exists but could not be read; every write is
    /// refused then, so the unreadable file is not replaced by an empty one.
    private(set) var loadFailed = false

    /// - Parameters:
    ///   - directory: where `projects.json` lives. Nil is the app's own
    ///     folder; tests pass a temporary one.
    ///   - memory: where the projects' facts are. Nil is the app's.
    ///   - index: where the documents' text is.
    init(directory: URL? = nil, memory: MemoryStore? = nil, index: any ProjectDocumentStoring = DocumentIndex.shared) {
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AiGoodbyeMemory", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("projects.json")
        self.memory = memory ?? .shared
        self.index = index
        load()
        factsByProject = Self.grouped(self.memory.facts)
        // A project's facts can change without this store being asked: on
        // the Memory screen, or by "remember for this project" in a chat.
        memoryWatch = self.memory.$facts.dropFirst().sink { [weak self] facts in
            self?.noteFactChanges(facts)
        }
    }

    // MARK: - Reading

    func settings(for folderId: UUID) -> ProjectSettings {
        projects[folderId] ?? ProjectSettings(folderId: folderId)
    }

    /// The project's persona among `personas` (`PersonaStore.all`); nil
    /// when it has none or the persona was deleted.
    func persona(for folderId: UUID, among personas: [Persona]) -> Persona? {
        guard let id = projects[folderId]?.defaultPersonaId else { return nil }
        return personas.first { $0.id == id }
    }

    /// Ids for `DocumentIndex.context(for:documentIds:libraryIds:)` in a
    /// chat of this folder. Pass them in both arguments, as the library's
    /// are: a project document is consulted when a passage fits the
    /// question, not put in front of every message whole.
    func documentIds(for folderId: UUID?) -> [UUID] {
        guard let folderId else { return [] }
        return projects[folderId]?.documents.map(\.id) ?? []
    }

    /// Every document of every project: the launch sweep of orphaned
    /// documents must keep these (`ConversationManager.sweepOrphanedDocuments`).
    var allDocumentIds: Set<UUID> {
        Set(projects.values.flatMap { $0.documents.map(\.id) })
    }

    /// The project's own facts (not the global ones).
    func facts(for folderId: UUID) -> [MemoryFact] {
        memory.facts(inProject: folderId)
    }

    // MARK: - Writing

    /// Trimmed and cut to `maxInstructionCharacters`.
    func setInstructions(_ text: String, for folderId: UUID) throws {
        let cleaned = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxInstructionCharacters))
        var settings = settings(for: folderId)
        guard settings.instructions != cleaned else { return }
        settings.instructions = cleaned
        try write(settings, change: .instructions)
    }

    func setDefaultPersona(_ personaId: UUID?, for folderId: UUID) throws {
        var settings = settings(for: folderId)
        guard settings.defaultPersonaId != personaId else { return }
        settings.defaultPersonaId = personaId
        try write(settings, change: .persona)
    }

    /// Store a document's text and add it to the project.
    @discardableResult
    func addDocument(name: String, fullText: String, to folderId: UUID) async throws -> ProjectDocument {
        try checkWritable()
        guard settings(for: folderId).documents.count < Self.maxDocuments else { throw ProjectError.tooManyDocuments }
        let id = try await index.store(name: name, fullText: fullText)
        let document = ProjectDocument(id: id, name: name, addedAt: Date(), characterCount: fullText.count, ownsText: true)
        // Read again: the store may have changed while the text was written.
        var settings = settings(for: folderId)
        guard settings.documents.count < Self.maxDocuments else {
            await index.removeDocument(id)
            throw ProjectError.tooManyDocuments
        }
        settings.documents.append(document)
        do {
            try write(settings, change: .documents)
        } catch {
            await index.removeDocument(id)
            throw error
        }
        return document
    }

    /// Add a document whose text is already stored (attached to a chat, or
    /// in the library). Its text stays with whoever stored it.
    func attachDocument(id: UUID, name: String, characterCount: Int, to folderId: UUID) throws {
        var settings = settings(for: folderId)
        guard !settings.documents.contains(where: { $0.id == id }) else { return }
        guard settings.documents.count < Self.maxDocuments else { throw ProjectError.tooManyDocuments }
        settings.documents.append(ProjectDocument(id: id, name: name, addedAt: Date(), characterCount: characterCount, ownsText: false))
        try write(settings, change: .documents)
    }

    func removeDocument(_ documentId: UUID, from folderId: UUID) throws {
        var settings = settings(for: folderId)
        guard let document = settings.documents.first(where: { $0.id == documentId }) else { return }
        settings.documents.removeAll { $0.id == documentId }
        try write(settings, change: .documents)
        if document.ownsText, !allDocumentIds.contains(documentId) {
            let index = index
            Task { await index.removeDocument(documentId) }
        }
    }

    /// Save a fact for this project (`MemoryStore.remember` with the
    /// folder as its scope).
    @discardableResult
    func remember(_ text: String, in folderId: UUID, source: MemoryFact.Source = .typed, pinned: Bool = false) -> MemorySaveOutcome {
        memory.remember(text, source: source, projectId: folderId, pinned: pinned)
    }

    // MARK: - Deleting

    /// Everything the project had: its settings, its facts, and the text of
    /// the documents it stored itself. Call when the folder is deleted.
    func deleteProject(_ folderId: UUID) {
        let documents = projects[folderId]?.documents ?? []
        if projects[folderId] != nil, !loadFailed {
            projects[folderId] = nil
            try? save()
        }
        memory.deleteAll(inProject: folderId)
        let stillUsed = allDocumentIds
        let doomed = documents.filter { $0.ownsText && !stillUsed.contains($0.id) }.map(\.id)
        if !doomed.isEmpty {
            let index = index
            Task {
                for id in doomed { await index.removeDocument(id) }
            }
        }
        announce(folderId, .deleted)
    }

    /// Delete the projects of folders that no longer exist. Called at
    /// launch with the ids of all folders.
    func removeProjects(notIn existing: Set<UUID>) {
        for folderId in Array(projects.keys) where !existing.contains(folderId) {
            deleteProject(folderId)
        }
        memory.deleteFacts(ofProjectsNotIn: existing)
    }

    /// Every project (Delete All Data).
    func deleteAll() {
        for folderId in Array(projects.keys) { deleteProject(folderId) }
        memory.deleteFacts(ofProjectsNotIn: [])
    }

    // MARK: - Changes

    private func announce(_ folderId: UUID, _ change: Change) {
        changes.send((folderId, change))
        NotificationCenter.default.post(
            name: Self.didChangeNotification, object: self,
            userInfo: ["folderId": folderId, "change": change.rawValue])
    }

    private static func grouped(_ facts: [MemoryFact]) -> [UUID: [MemoryFact]] {
        var result: [UUID: [MemoryFact]] = [:]
        for fact in facts {
            if let projectId = fact.projectId { result[projectId, default: []].append(fact) }
        }
        return result
    }

    /// Being used in a prompt changes a fact's `lastUsedAt`, which is not
    /// a change of the project: only texts, pins and membership count.
    private func noteFactChanges(_ facts: [MemoryFact]) {
        let now = Self.grouped(facts)
        func essence(_ facts: [MemoryFact]?) -> [String] {
            (facts ?? []).map { $0.id.uuidString + ($0.isPinned ? "!" : ":") + $0.text }
        }
        let changed = Set(now.keys).union(factsByProject.keys).filter { essence(now[$0]) != essence(factsByProject[$0]) }
        factsByProject = now
        for folderId in changed { announce(folderId, .facts) }
    }

    // MARK: - Persistence

    private func checkWritable() throws {
        if loadFailed { throw ProjectError.fileUnreadable }
    }

    private func write(_ settings: ProjectSettings, change: Change) throws {
        try checkWritable()
        let previous = projects[settings.folderId]
        var updated = settings
        updated.updatedAt = Date()
        projects[settings.folderId] = updated.isEmpty ? nil : updated
        do {
            try save()
        } catch {
            projects[settings.folderId] = previous
            throw error
        }
        announce(settings.folderId, change)
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ProjectSettings].self, from: data) else {
            loadFailed = true
            return
        }
        projects = Dictionary(decoded.map { ($0.folderId, $0) }, uniquingKeysWith: { _, newer in newer })
    }

    private func save() throws {
        let list = projects.values.sorted { $0.folderId.uuidString < $1.folderId.uuidString }
        let data = try JSONEncoder().encode(list)
        try data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: fileURL.path)
    }
}
