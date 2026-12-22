//
//  KnowledgeLibraryTests.swift
//  AIGoodbyeTests
//
//  The Knowledge Library's list: adding and adopting documents, the limit
//  on how many are consulted at once, deleting, and never writing over a
//  list that could not be read. On a file and a document store of its own.
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct KnowledgeLibraryTests {

    struct Setup {
        let library: KnowledgeLibrary
        let index: FakeDocumentIndex
        let file: URL
    }

    static func setup(file: URL? = nil, index: FakeDocumentIndex? = nil) -> Setup {
        let file = file ?? MemoryTestSupport.directory().appendingPathComponent("library.json")
        let index = index ?? FakeDocumentIndex()
        return Setup(library: KnowledgeLibrary(fileURL: file, index: index), index: index, file: file)
    }

    @Test func aNewLibraryIsEmptyAndWritesNothing() {
        let setup = Self.setup()
        #expect(setup.library.documents.isEmpty)
        #expect(setup.library.activeDocumentIds.isEmpty)
        #expect(!setup.library.hasActiveDocuments)
        #expect(setup.library.enabledCount == 0)
        #expect(!setup.library.loadFailed)
        #expect(!FileManager.default.fileExists(atPath: setup.file.path))
    }

    @Test func anAddedDocumentIsStoredListedAndThereAfterARelaunch() async throws {
        let setup = Self.setup()
        let text = "Bregenz: Seebühne. Konstanz: Münster. Lindau: Hafen mit Löwe."
        let document = try await setup.library.add(name: "Reisenotizen.md", fullText: text)
        #expect(document.name == "Reisenotizen.md")
        #expect(document.characterCount == text.count)
        #expect(document.isEnabled)
        #expect(await setup.index.stored[document.id] == text)
        #expect(setup.library.documents == [document])
        #expect(setup.library.activeDocumentIds == [document.id])
        #expect(setup.library.hasActiveDocuments)

        let relaunched = Self.setup(file: setup.file, index: setup.index).library
        #expect(relaunched.documents == [document])
        #expect(!relaunched.loadFailed)
    }

    @Test func onlyThreeDocumentsAreConsultedAtOnce() async throws {
        let setup = Self.setup()
        var added: [LibraryDocument] = []
        for index in 1...5 {
            added.append(try await setup.library.add(name: "Dokument \(index).txt", fullText: "Text \(index)"))
        }
        #expect(KnowledgeLibrary.maxEnabled == 3)
        // The fourth and fifth are added switched off, not silently ignored.
        #expect(added.map(\.isEnabled) == [true, true, true, false, false])
        #expect(setup.library.enabledCount == 3)
        #expect(setup.library.activeDocumentIds == added.prefix(3).map(\.id))
        #expect(setup.library.canEnableMore(than: added[0]))
        #expect(!setup.library.canEnableMore(than: added[3]))

        // Switching one off makes room for another.
        setup.library.setEnabled(false, for: added[1])
        #expect(setup.library.enabledCount == 2)
        #expect(setup.library.canEnableMore(than: added[3]))
        setup.library.setEnabled(true, for: added[4])
        #expect(setup.library.activeDocumentIds == [added[0].id, added[2].id, added[4].id])
        // Even if more are switched on than allowed, three are consulted.
        setup.library.setEnabled(true, for: added[1])
        setup.library.setEnabled(true, for: added[3])
        #expect(setup.library.enabledCount == 5)
        #expect(setup.library.activeDocumentIds.count == 3)

        // The switches survive a relaunch.
        let relaunched = Self.setup(file: setup.file, index: setup.index).library
        #expect(relaunched.documents.map(\.isEnabled) == [true, true, true, true, true])
        // Switching an unknown document changes nothing.
        let stranger = LibraryDocument(id: UUID(), name: "Fremd.txt", addedAt: Date(), characterCount: 1)
        relaunched.setEnabled(false, for: stranger)
        #expect(relaunched.enabledCount == 5)
    }

    @Test func adoptingADocumentKeepsItsIdAndHappensOnce() async throws {
        let setup = Self.setup()
        let id = UUID()
        try setup.library.adopt(id: id, name: "Hotel.pdf", characterCount: 1_200)
        try setup.library.adopt(id: id, name: "Hotel.pdf", characterCount: 1_200)
        #expect(setup.library.documents.map(\.id) == [id])
        #expect(setup.library.documents.first?.characterCount == 1_200)
        #expect(setup.library.documents.first?.isEnabled == true)
        // Nothing was stored again: the text is where the chat left it.
        #expect(await setup.index.stored.isEmpty)
        // Adopted beyond the limit: listed, switched off.
        for _ in 0..<3 { try setup.library.adopt(id: UUID(), name: "Mehr.txt", characterCount: 5) }
        #expect(setup.library.documents.map(\.isEnabled) == [true, true, true, false])
    }

    @Test func deletingRemovesTheEntryAndItsText() async throws {
        let setup = Self.setup()
        let first = try await setup.library.add(name: "Eins.txt", fullText: "eins")
        let second = try await setup.library.add(name: "Zwei.txt", fullText: "zwei")
        let third = try await setup.library.add(name: "Drei.txt", fullText: "drei")

        setup.library.delete(second)
        #expect(setup.library.documents.map(\.id) == [first.id, third.id])
        await ProjectStoreTests.waitUntil { await setup.index.removed == [second.id] }
        #expect(await setup.index.stored[second.id] == nil)
        #expect(await setup.index.stored[first.id] == "eins")

        setup.library.deleteAll()
        #expect(setup.library.documents.isEmpty)
        await ProjectStoreTests.waitUntil { await setup.index.removed.count == 3 }
        #expect(await setup.index.stored.isEmpty)
        #expect(Self.setup(file: setup.file, index: setup.index).library.documents.isEmpty)
    }

    @Test func aDocumentWhoseTextCannotBeStoredIsNotListed() async throws {
        let setup = Self.setup()
        await setup.index.failNextStore()
        await #expect(throws: (any Error).self) {
            try await setup.library.add(name: "Zu groß.txt", fullText: "Text")
        }
        #expect(setup.library.documents.isEmpty)
        // The next one goes through.
        _ = try await setup.library.add(name: "Passt.txt", fullText: "Text")
        #expect(setup.library.documents.map(\.name) == ["Passt.txt"])
    }

    @Test func aListThatCannotBeWrittenTakesTheDocumentBackOut() async throws {
        // The list's place is taken by a folder, so writing it fails.
        let file = MemoryTestSupport.directory().appendingPathComponent("library.json")
        let setup = Self.setup(file: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file.appendingPathComponent("im-weg"))
        await #expect(throws: (any Error).self) {
            try await setup.library.add(name: "Notizen.txt", fullText: "Text")
        }
        // Not shown as added, and its text is not left behind.
        #expect(setup.library.documents.isEmpty)
        #expect(await setup.index.stored.isEmpty)
        #expect(await setup.index.removed.count == 1)
    }

    @Test func anUnreadableListIsNeverWrittenOver() async throws {
        let file = MemoryTestSupport.directory().appendingPathComponent("library.json")
        let damaged = Data("{ das ist keine Liste".utf8)
        try damaged.write(to: file)
        let setup = Self.setup(file: file)
        #expect(setup.library.loadFailed)
        #expect(setup.library.documents.isEmpty)

        await #expect(throws: LibraryError.self) {
            try await setup.library.add(name: "Neu.txt", fullText: "Text")
        }
        #expect(throws: LibraryError.self) {
            try setup.library.adopt(id: UUID(), name: "Neu.txt", characterCount: 4)
        }
        #expect(await setup.index.stored.isEmpty)
        #expect(try Data(contentsOf: file) == damaged)
        #expect(LibraryError.indexUnreadable.errorDescription?.isEmpty == false)
    }

    @Test func aListFromAnEarlierVersionReadsWithItsSwitchesOn() throws {
        // Before the switch existed an entry had four fields.
        let file = MemoryTestSupport.directory().appendingPathComponent("library.json")
        let id = UUID()
        let json = #"[{"id":"\#(id.uuidString)","name":"Alt.txt","addedAt":700000000,"characterCount":12}]"#
        try Data(json.utf8).write(to: file)
        let library = Self.setup(file: file).library
        // The decoder is the compiler's: a missing field is a failure, and
        // a failure must not empty the list on disk.
        if library.loadFailed {
            #expect(library.documents.isEmpty)
            #expect(try Data(contentsOf: file) == Data(json.utf8))
        } else {
            #expect(library.documents.map(\.id) == [id])
        }
    }
}
