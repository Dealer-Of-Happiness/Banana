//
//  ProjectStoreTests.swift
//  AIGoodbyeTests
//
//  What a folder has as a project: instructions, documents, a persona and
//  facts. Kept in a file, announced when changed, gone with the folder.
//  Invented names.
//

import Combine
import Foundation
import Testing
@testable import AIGoodbye

/// Stands in for `DocumentIndex`: remembers what was stored and removed.
actor FakeDocumentIndex: ProjectDocumentStoring {
    private(set) var stored: [UUID: String] = [:]
    private(set) var removed: [UUID] = []
    private var failing = false

    func failNextStore() { failing = true }

    func store(name: String, fullText: String) async throws -> UUID {
        if failing {
            failing = false
            throw CocoaError(.fileWriteOutOfSpace)
        }
        let id = UUID()
        stored[id] = fullText
        return id
    }

    func removeDocument(_ id: UUID) async {
        stored[id] = nil
        removed.append(id)
    }
}

@MainActor
struct ProjectStoreTests {

    struct Setup {
        let store: ProjectStore
        let memory: MemoryStore
        let index: FakeDocumentIndex
        let directory: URL
    }

    static func setup(in directory: URL? = nil) -> Setup {
        let dir = directory ?? MemoryTestSupport.directory()
        let memory = MemoryStore(directory: dir, defaults: MemoryTestSupport.defaults())
        let index = FakeDocumentIndex()
        return Setup(store: ProjectStore(directory: dir, memory: memory, index: index), memory: memory, index: index, directory: dir)
    }

    /// Collects what a notification observer sees. The observer is called
    /// on the posting thread, which in these tests is the main one.
    final class Notes: @unchecked Sendable {
        var values: [String] = []
    }

    /// The store removes a document's text in a task of its own.
    static func waitUntil(_ condition: () async -> Bool) async {
        for _ in 0..<200 {
            if await condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Settings

    @Test func aFolderNobodySetUpHasEmptySettings() {
        let s = Self.setup()
        let folder = UUID()
        let settings = s.store.settings(for: folder)
        #expect(settings.folderId == folder)
        #expect(settings.isEmpty)
        #expect(s.store.projects.isEmpty)
        #expect(s.store.documentIds(for: folder).isEmpty)
        #expect(s.store.documentIds(for: nil).isEmpty)
        #expect(s.store.facts(for: folder).isEmpty)
        #expect(s.store.persona(for: folder, among: Persona.builtIns) == nil)
    }

    @Test func instructionsAreTrimmedCappedAndKept() throws {
        let s = Self.setup()
        let folder = UUID()
        try s.store.setInstructions("  Answer in bullet points.\nThe client is Mara Lindqvist.\n\n", for: folder)
        #expect(s.store.settings(for: folder).instructions == "Answer in bullet points.\nThe client is Mara Lindqvist.")

        let reloaded = ProjectStore(directory: s.directory, memory: s.memory, index: s.index)
        #expect(reloaded.settings(for: folder).instructions == "Answer in bullet points.\nThe client is Mara Lindqvist.")
        #expect(!reloaded.loadFailed)

        try s.store.setInstructions(String(repeating: "A long brief. ", count: 2000), for: folder)
        #expect(s.store.settings(for: folder).instructions.count == ProjectStore.maxInstructionCharacters)

        // Emptied again, the folder has no entry left in the file.
        try s.store.setInstructions("   ", for: folder)
        #expect(s.store.projects[folder] == nil)
        #expect(ProjectStore(directory: s.directory, memory: s.memory, index: s.index).projects.isEmpty)
    }

    @Test func theProjectsPersonaIsFoundAmongThePersonas() throws {
        let s = Self.setup()
        let folder = UUID()
        let editor = Persona.builtIns[1]
        try s.store.setDefaultPersona(editor.id, for: folder)
        #expect(s.store.persona(for: folder, among: Persona.builtIns)?.id == editor.id)
        // A persona that was deleted since is simply not there.
        #expect(s.store.persona(for: folder, among: []) == nil)
        try s.store.setDefaultPersona(nil, for: folder)
        #expect(s.store.persona(for: folder, among: Persona.builtIns) == nil)
        #expect(s.store.projects[folder] == nil)
    }

    // MARK: - Documents

    @Test func documentsAreStoredListedAndBounded() async throws {
        let s = Self.setup()
        let folder = UUID(), other = UUID()
        let first = try await s.store.addDocument(name: "Brief.pdf", fullText: "The brochure is due in March.", to: folder)
        #expect(first.name == "Brief.pdf")
        #expect(first.characterCount == 29)
        #expect(first.ownsText)
        #expect(await s.index.stored[first.id] == "The brochure is due in March.")
        #expect(s.store.documentIds(for: folder) == [first.id])

        let shared = UUID()
        try s.store.attachDocument(id: shared, name: "Contract.pdf", characterCount: 1200, to: folder)
        try s.store.attachDocument(id: shared, name: "Contract.pdf", characterCount: 1200, to: folder)
        try s.store.attachDocument(id: shared, name: "Contract.pdf", characterCount: 1200, to: other)
        #expect(s.store.settings(for: folder).documents.map(\.name) == ["Brief.pdf", "Contract.pdf"])
        #expect(s.store.settings(for: folder).documents.last?.ownsText == false)
        #expect(s.store.allDocumentIds == [first.id, shared])

        for number in 2..<ProjectStore.maxDocuments {
            try await s.store.addDocument(name: "Doc \(number)", fullText: "Text \(number)", to: folder)
        }
        #expect(s.store.settings(for: folder).documents.count == ProjectStore.maxDocuments)
        await #expect(throws: ProjectError.tooManyDocuments) {
            try await s.store.addDocument(name: "One too many", fullText: "Text", to: folder)
        }
        #expect(throws: ProjectError.tooManyDocuments) {
            try s.store.attachDocument(id: UUID(), name: "One too many", characterCount: 4, to: folder)
        }
        #expect(await s.index.stored.count == ProjectStore.maxDocuments - 1)
        #expect(ProjectStore(directory: s.directory, memory: s.memory, index: s.index).settings(for: folder).documents.count
            == ProjectStore.maxDocuments)
    }

    @Test func removingADocumentDeletesOnlyTextTheProjectStored() async throws {
        let s = Self.setup()
        let folder = UUID(), other = UUID()
        let own = try await s.store.addDocument(name: "Brief.pdf", fullText: "Text", to: folder)
        let shared = UUID()
        try s.store.attachDocument(id: shared, name: "Contract.pdf", characterCount: 10, to: folder)
        // The project's own document is also attached to a second project.
        try s.store.attachDocument(id: own.id, name: "Brief.pdf", characterCount: 4, to: other)

        try s.store.removeDocument(shared, from: folder)
        try s.store.removeDocument(own.id, from: folder)
        try? await Task.sleep(nanoseconds: 50_000_000)
        // Still used by the other project, so its text stays.
        #expect(await s.index.removed.isEmpty)
        #expect(s.store.documentIds(for: folder).isEmpty)
        #expect(s.store.allDocumentIds == [own.id])

        let second = try await s.store.addDocument(name: "Notes.txt", fullText: "Notes", to: folder)
        try s.store.removeDocument(second.id, from: folder)
        await Self.waitUntil { await s.index.removed == [second.id] }
        #expect(await s.index.removed == [second.id])
        try s.store.removeDocument(UUID(), from: folder)
    }

    @Test func aDocumentThatCouldNotBeStoredIsNotListed() async throws {
        let s = Self.setup()
        let folder = UUID()
        await s.index.failNextStore()
        await #expect(throws: (any Error).self) {
            try await s.store.addDocument(name: "Brief.pdf", fullText: "Text", to: folder)
        }
        #expect(s.store.settings(for: folder).documents.isEmpty)
    }

    // MARK: - Facts

    @Test func aProjectsFactsAreItsOwn() {
        let s = Self.setup()
        let folder = UUID()
        s.memory.remember("I live in Lindau")
        guard case .added(let fact) = s.store.remember("The client is called Mara Lindqvist", in: folder, source: .chat, pinned: true) else {
            Issue.record("not added")
            return
        }
        #expect(fact.projectId == folder && fact.isPinned && fact.source == .chat)
        #expect(s.store.facts(for: folder) == [fact])
        #expect(s.memory.factsVisible(inProject: folder).count == 2)
        #expect(s.store.facts(for: UUID()).isEmpty)
    }

    // MARK: - Changes

    @Test func everyChangeIsAnnounced() async throws {
        let s = Self.setup()
        let folder = UUID()
        var seen: [String] = []
        let watch = s.store.changes.sink { change in
            #expect(change.folderId == folder)
            seen.append(change.change.rawValue)
        }
        let notified = Notes()
        let observer = NotificationCenter.default.addObserver(forName: ProjectStore.didChangeNotification, object: s.store, queue: nil) { note in
            if let change = note.userInfo?["change"] as? String, note.userInfo?["folderId"] as? UUID == folder {
                notified.values.append(change)
            }
        }
        defer {
            watch.cancel()
            NotificationCenter.default.removeObserver(observer)
        }

        try s.store.setInstructions("Answer briefly.", for: folder)
        try s.store.setInstructions("Answer briefly.", for: folder)
        try s.store.setDefaultPersona(Persona.builtIns[1].id, for: folder)
        let document = try await s.store.addDocument(name: "Brief.pdf", fullText: "Text", to: folder)
        try s.store.removeDocument(document.id, from: folder)
        let fact = s.store.remember("The deadline is Friday", in: folder).fact!
        // Saved from the Memory screen, not through this store.
        s.memory.setPinned(true, for: fact)
        // Being used in a prompt is not a change of the project.
        s.memory.markUsed([fact.id])
        s.memory.remember("Something global")
        s.store.deleteProject(folder)

        #expect(seen == ["instructions", "persona", "documents", "documents", "facts", "facts", "facts", "deleted"])
        #expect(notified.values == seen)
    }

    // MARK: - Deleting

    @Test func aDeletedFolderTakesItsProjectWithIt() async throws {
        let s = Self.setup()
        let folder = UUID(), other = UUID()
        try s.store.setInstructions("Answer briefly.", for: folder)
        try s.store.setInstructions("Use formal German.", for: other)
        let own = try await s.store.addDocument(name: "Brief.pdf", fullText: "Text", to: folder)
        let shared = UUID()
        try s.store.attachDocument(id: shared, name: "Contract.pdf", characterCount: 10, to: folder)
        s.store.remember("The client is called Mara Lindqvist", in: folder)
        s.store.remember("The other client is called Jonas von Halden", in: other)
        s.memory.remember("I live in Lindau")

        s.store.deleteProject(folder)
        #expect(s.store.projects[folder] == nil)
        #expect(s.store.settings(for: folder).isEmpty)
        #expect(s.memory.facts.map(\.text) == ["The other client is called Jonas von Halden", "I live in Lindau"])
        await Self.waitUntil { await s.index.removed == [own.id] }
        // Its own text is deleted; the contract belongs to someone else.
        #expect(await s.index.removed == [own.id])

        let reloaded = ProjectStore(directory: s.directory, memory: s.memory, index: s.index)
        #expect(Array(reloaded.projects.keys) == [other])
        // Deleting a folder that never was a project does nothing.
        s.store.deleteProject(UUID())
        #expect(s.store.projects.count == 1)
    }

    @Test func projectsOfFoldersThatAreGoneAreSweptAtLaunch() throws {
        let s = Self.setup()
        let kept = UUID(), gone = UUID(), factsOnly = UUID()
        try s.store.setInstructions("Keep me.", for: kept)
        try s.store.setInstructions("My folder is gone.", for: gone)
        s.store.remember("A fact of the kept project", in: kept)
        s.store.remember("A fact of a project that has no settings", in: factsOnly)
        s.store.remember("A fact of the gone project", in: gone)

        s.store.removeProjects(notIn: [kept])
        #expect(Array(s.store.projects.keys) == [kept])
        #expect(s.memory.facts.map(\.text) == ["A fact of the kept project"])

        s.store.deleteAll()
        #expect(s.store.projects.isEmpty)
        #expect(s.memory.facts.isEmpty)
    }

    @Test func anUnreadableFileIsNeverOverwritten() async throws {
        let directory = MemoryTestSupport.directory()
        let file = directory.appendingPathComponent("projects.json")
        let damaged = Data("[{\"folderId\":".utf8)
        try damaged.write(to: file)
        let s = Self.setup(in: directory)
        #expect(s.store.loadFailed)
        #expect(throws: ProjectError.fileUnreadable) { try s.store.setInstructions("New", for: UUID()) }
        await #expect(throws: ProjectError.fileUnreadable) {
            try await s.store.addDocument(name: "Brief.pdf", fullText: "Text", to: UUID())
        }
        s.store.deleteProject(UUID())
        #expect(try Data(contentsOf: file) == damaged)
        #expect(await s.index.stored.isEmpty)
    }
}
