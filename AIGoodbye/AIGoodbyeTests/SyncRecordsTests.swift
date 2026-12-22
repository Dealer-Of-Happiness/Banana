//
//  SyncRecordsTests.swift
//  AIGoodbyeTests
//
//  The two pure parts of backup and sync: joining two versions of one
//  conversation without dropping a message (and arriving at the same
//  result whichever device does it), and the sealed file an item travels
//  in. Invented names.
//

import CryptoKit
import Foundation
import Testing
@testable import AIGoodbye

struct ConversationMergeTests {

    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// A message as it is archived, with a date of its own.
    private static func message(_ text: String, _ role: MessageRole = .user, at seconds: TimeInterval, id: UUID = UUID()) -> ArchivedMessage {
        let message = Message(id: id, role: role, content: text)
        message.timestamp = start.addingTimeInterval(seconds)
        return ArchivedMessage(message)
    }

    private static func chat(_ messages: [ArchivedMessage], updated seconds: TimeInterval, id: UUID, title: String = "Reise nach Bregenz") -> ConversationRecord {
        ConversationRecord(
            id: id, title: title, createdAt: start, updatedAt: start.addingTimeInterval(seconds), messages: messages)
    }

    private static let shared = [
        message("Wie weit ist es nach Bregenz?", at: 1),
        message("Neun Kilometer.", .assistant, at: 2)
    ]

    @Test func twoEqualVersionsStayAsTheyAre() {
        let id = UUID()
        let a = Self.chat(Self.shared, updated: 2, id: id)
        #expect(ConversationMerge.merge(a, a) == a.canonical)
        var reordered = a
        reordered.messages.reverse()
        #expect(ConversationMerge.merge(a, reordered) == a.canonical)
    }

    @Test func aVersionThatOnlyGoesOnIsTakenWhole() {
        let id = UUID()
        let short = Self.chat(Self.shared, updated: 2, id: id)
        let more = Self.shared + [Self.message("Und nach Konstanz?", at: 3), Self.message("Mit dem Schiff.", .assistant, at: 4)]
        let long = Self.chat(more, updated: 4, id: id)
        #expect(ConversationMerge.merge(short, long) == long.canonical)
        #expect(ConversationMerge.merge(long, short) == long.canonical)

        // Even when the shorter one counts as newer (it was renamed later):
        // its title, the other's messages, no branch.
        var renamed = short
        renamed.title = "Bregenz im Mai"
        renamed.updatedAt = Self.start.addingTimeInterval(9)
        let joined = ConversationMerge.merge(renamed, long)
        #expect(joined.title == "Bregenz im Mai")
        #expect(joined.messages.map(\.content) == more.map(\.content))
        #expect(joined.branches.isEmpty)
        #expect(joined.updatedAt == renamed.updatedAt)
        #expect(ConversationMerge.merge(long, renamed) == joined)
    }

    @Test func twoContinuationsBecomeOneOnScreenAndOneBranch() throws {
        let id = UUID()
        let mine = Self.shared + [Self.message("Gibt es ein Museum?", at: 3), Self.message("Das Kunsthaus.", .assistant, at: 4)]
        let theirs = Self.shared + [Self.message("Wo ist die Seebühne?", at: 5), Self.message("Am See.", .assistant, at: 6)]
        let a = Self.chat(mine, updated: 4, id: id)
        let b = Self.chat(theirs, updated: 6, id: id, title: "Seebühne")

        let joined = ConversationMerge.merge(a, b)
        #expect(joined.title == "Seebühne")
        #expect(joined.messages.map(\.content) == theirs.map(\.content))
        #expect(joined.branches.count == 1)
        let branch = try #require(joined.branches.first)
        #expect(branch.parentMessageId == Self.shared[1].id)
        #expect(branch.messages.map(\.content) == ["Gibt es ein Museum?", "Das Kunsthaus."])
        #expect(branch.headTimestamp == mine[2].timestamp)
        #expect(Set(joined.allMessages.map(\.id)) == Set((mine + theirs).map(\.id)))

        // The same from the other side, and nothing more when repeated.
        #expect(ConversationMerge.merge(b, a) == joined)
        #expect(ConversationMerge.merge(joined, a) == joined)
        #expect(ConversationMerge.merge(a, joined) == joined)
        #expect(ConversationMerge.merge(joined, b) == joined)
        #expect(ConversationMerge.merge(joined, joined) == joined)
    }

    @Test func versionsThatShareNothingKeepEverything() {
        let id = UUID()
        let a = Self.chat([Self.message("Frage A", at: 1), Self.message("Antwort A", .assistant, at: 2)], updated: 2, id: id)
        let b = Self.chat([Self.message("Frage B", at: 3), Self.message("Antwort B", .assistant, at: 4)], updated: 4, id: id)
        let joined = ConversationMerge.merge(a, b)
        #expect(joined.messages.map(\.content) == ["Frage B", "Antwort B"])
        #expect(joined.branches.count == 1)
        #expect(joined.branches.first?.parentMessageId == nil)
        #expect(joined.branches.first?.messages.map(\.content) == ["Frage A", "Antwort A"])
        #expect(ConversationMerge.merge(b, a) == joined)
    }

    @Test func aBranchTheWinnerAlreadyHoldsIsNotAddedAgain() {
        let id = UUID()
        let old = [Self.message("Alte Frage", at: 3), Self.message("Alte Antwort", .assistant, at: 4)]
        let new = [Self.message("Neue Frage", at: 5), Self.message("Neue Antwort", .assistant, at: 6)]
        // A edited the third message: the old tail is a branch.
        var a = Self.chat(Self.shared + new, updated: 6, id: id)
        a.branches = [BranchRecord(id: UUID(), parentMessageId: Self.shared[1].id, createdAt: Self.start, headTimestamp: old[0].timestamp, messages: old)]
        // B still shows the old tail.
        let b = Self.chat(Self.shared + old, updated: 4, id: id)
        let joined = ConversationMerge.merge(a, b)
        #expect(joined == a.canonical)
        #expect(joined.branches.count == 1)

        // And the other way round: B switched the branch in, later.
        var switched = Self.chat(Self.shared + old, updated: 8, id: id)
        switched.branches = [BranchRecord(id: UUID(), parentMessageId: Self.shared[1].id, createdAt: Self.start, headTimestamp: new[0].timestamp, messages: new)]
        let other = ConversationMerge.merge(a, switched)
        #expect(other.messages.map(\.content).suffix(2) == ["Alte Frage", "Alte Antwort"])
        #expect(other.branches.count == 1)
        #expect(Set(other.allMessages.map(\.id)).count == 6)
        #expect(ConversationMerge.merge(switched, a) == other)
    }

    @Test func bothSidesBranchesAreKept() {
        let id = UUID()
        let extraA = BranchRecord(id: UUID(), parentMessageId: Self.shared[0].id, createdAt: Self.start, headTimestamp: Self.start,
                                  messages: [Self.message("Version A", .assistant, at: 2.5)])
        let extraB = BranchRecord(id: UUID(), parentMessageId: Self.shared[0].id, createdAt: Self.start, headTimestamp: Self.start,
                                  messages: [Self.message("Version B", .assistant, at: 2.6)])
        var a = Self.chat(Self.shared, updated: 3, id: id)
        a.branches = [extraA]
        var b = Self.chat(Self.shared, updated: 4, id: id)
        b.branches = [extraB]
        let joined = ConversationMerge.merge(a, b)
        #expect(Set(joined.branches.map(\.id)) == [extraA.id, extraB.id])
        #expect(ConversationMerge.merge(b, a) == joined)
    }

    @Test func anAnswerRegeneratedOnBothSidesKeepsAllVersions() {
        let id = UUID()
        let answerId = Self.shared[1].id
        func regenerated(_ text: String, at seconds: TimeInterval) -> ArchivedMessage {
            var message = Self.shared[1]
            let first = AnswerVariant(text: "Neun Kilometer.", date: message.timestamp)
            let second = AnswerVariant(text: text, date: Self.start.addingTimeInterval(seconds), modelName: "Qwen3.5 4B")
            message.variantsData = StoredJSON.data([first, second])
            message.selectedVariantIndex = 1
            message.content = text
            return message
        }
        let a = Self.chat([Self.shared[0], regenerated("Rund neun.", at: 10)], updated: 10, id: id)
        let b = Self.chat([Self.shared[0], regenerated("Zwölf Minuten mit dem Zug.", at: 20)], updated: 20, id: id)

        let joined = ConversationMerge.merge(a, b)
        let answer = joined.messages.first { $0.id == answerId }
        let variants = StoredJSON.list(AnswerVariant.self, from: answer?.variantsData)
        #expect(variants.map(\.text) == ["Neun Kilometer.", "Rund neun.", "Zwölf Minuten mit dem Zug."])
        #expect(answer?.selectedVariantIndex == 2)
        #expect(answer?.content == "Zwölf Minuten mit dem Zug.")
        #expect(joined.branches.isEmpty)
        #expect(ConversationMerge.merge(joined, a) == joined)
        #expect(ConversationMerge.merge(b, joined) == joined)
        // The other device joins the same two versions on its own: the same
        // versions in the same order.
        let other = ConversationMerge.merge(b, a)
        let otherVariants = StoredJSON.list(AnswerVariant.self, from: other.messages.first { $0.id == answerId }?.variantsData)
        #expect(otherVariants == variants)
        #expect(ConversationMerge.merge(joined, other).messages.map(\.content) == joined.messages.map(\.content))
    }

    @Test func twoDifferentAnswersUnderOneIdBecomeTwoVersions() {
        let id = UUID()
        var changed = Self.shared[1]
        changed.content = "Etwa zehn Kilometer."
        let a = Self.chat(Self.shared, updated: 3, id: id)
        let b = Self.chat([Self.shared[0], changed], updated: 5, id: id)
        let joined = ConversationMerge.merge(a, b)
        let answer = joined.messages[1]
        #expect(answer.content == "Etwa zehn Kilometer.")
        let variants = StoredJSON.list(AnswerVariant.self, from: answer.variantsData)
        #expect(Set(variants.map(\.text)) == ["Neun Kilometer.", "Etwa zehn Kilometer."])
        #expect(variants[answer.selectedVariantIndex].text == "Etwa zehn Kilometer.")
        #expect(ConversationMerge.merge(b, a) == joined)
        #expect(ConversationMerge.merge(joined, a) == joined)
    }

    @Test func attachedFilesOfBothSidesAreKept() {
        let id = UUID()
        let (one, two, three) = (UUID(), UUID(), UUID())
        var a = Self.chat(Self.shared, updated: 3, id: id)
        a.attachedImageIds = [one, two]
        a.attachedDocumentIds = [three]
        var b = Self.chat(Self.shared, updated: 4, id: id)
        b.attachedImageIds = [two]
        let joined = ConversationMerge.merge(a, b)
        #expect(Set(joined.attachedImageIds) == [one, two])
        #expect(joined.attachedDocumentIds == [three])
        #expect(joined.pictureIds == [one, two])
        #expect(Set(ConversationMerge.merge(b, a).attachedImageIds) == [one, two])
    }

    @Test func aDateTieIsSettledTheSameWayOnBothDevices() {
        let id = UUID()
        let a = Self.chat(Self.shared + [Self.message("A", at: 3)], updated: 5, id: id, title: "Titel A")
        let b = Self.chat(Self.shared + [Self.message("B", at: 3)], updated: 5, id: id, title: "Titel B")
        let one = ConversationMerge.merge(a, b)
        let two = ConversationMerge.merge(b, a)
        #expect(one == two)
        #expect(one.allMessages.count == 4)
        #expect(Set(one.allMessages.map(\.content)).isSuperset(of: ["A", "B"]))
    }

    @Test func fingerprintsFollowTheContentsOnly() {
        let id = UUID()
        let a = Self.chat(Self.shared, updated: 2, id: id)
        var withDraft = a
        withDraft.draft = "Noch eine Frage"
        var reordered = a
        reordered.messages.reverse()
        #expect(RecordDigest.fingerprint(a.canonical) == RecordDigest.fingerprint(withDraft.canonical))
        #expect(RecordDigest.fingerprint(a.canonical) == RecordDigest.fingerprint(reordered.canonical))
        var renamed = a
        renamed.title = "Anders"
        #expect(RecordDigest.fingerprint(a.canonical) != RecordDigest.fingerprint(renamed.canonical))
        #expect(RecordDigest.uuid(from: "branch:x") == RecordDigest.uuid(from: "branch:x"))
        #expect(RecordDigest.uuid(from: "branch:x") != RecordDigest.uuid(from: "branch:y"))

        // A record written by a later version, with a field this one does
        // not know and without one it expects, still reads.
        let json = #"{"id":"\#(id.uuidString)","title":"Später","createdAt":1,"updatedAt":2,"mood":"heiter"}"#
        let decoded = try? JSONDecoder().decode(ConversationRecord.self, from: Data(json.utf8))
        #expect(decoded?.title == "Später")
        #expect(decoded?.messages.isEmpty == true)
        #expect(decoded?.isBlank == false)
    }

    @Test func aFactAndAProjectCompareWithoutWhatTheStoresSetThemselves() {
        let fact = MemoryFact(text: "Ich wohne in Lindau", createdAt: Self.start)
        var used = fact
        used.lastUsedAt = Self.start.addingTimeInterval(500)
        #expect(SyncRecord.memory(fact).fingerprint == SyncRecord.memory(used).fingerprint)
        var edited = fact
        edited.text = "Ich wohne in Bregenz"
        #expect(SyncRecord.memory(fact).fingerprint != SyncRecord.memory(edited).fingerprint)

        let document = ProjectDocumentRecord(id: UUID(), name: "Fahrplan.txt", addedAt: Self.start, characterCount: 40, ownsText: true)
        let project = ProjectRecord(id: UUID(), name: "Reise", createdAt: Self.start, instructions: "Kurz.", documents: [document], defaultPersonaId: nil, updatedAt: Self.start)
        var elsewhere = project
        elsewhere.updatedAt = Self.start.addingTimeInterval(99)
        elsewhere.documents[0].ownsText = false
        elsewhere.documents[0].addedAt = Self.start.addingTimeInterval(50)
        #expect(SyncRecord.project(project).fingerprint == SyncRecord.project(elsewhere).fingerprint)
        elsewhere.instructions = "Lang."
        #expect(SyncRecord.project(project).fingerprint != SyncRecord.project(elsewhere).fingerprint)
        #expect(SyncRecord.project(project).documentIds == [document.id])

        // Every kind goes through its sealed form unchanged.
        let records: [SyncRecord] = [
            .memory(fact), .project(project),
            .persona(PersonaRecord(id: UUID(), name: "Lektorin", instructions: "Kürze.", symbol: "pencil")),
            .library(LibraryRecord(id: UUID(), name: "Notizen.md", addedAt: Self.start, characterCount: 9, isEnabled: false)),
            .conversation(Self.chat(Self.shared, updated: 2, id: UUID()))
        ]
        for record in records {
            let data = record.encoded()
            #expect(data != nil)
            let back = data.flatMap { SyncRecord.decode(kind: record.item.kind, from: $0) }
            #expect(back?.fingerprint == record.fingerprint)
            #expect(back?.item == record.item)
        }
        #expect(SyncRecord.decode(kind: .picture, from: Data()) == nil)
        #expect(SyncRecord.decode(kind: .memory, from: Data("kaputt".utf8)) == nil)
    }
}

struct SyncEnvelopeTests {

    private static func key() throws -> SyncKey {
        try #require(SyncKey.generate())
    }

    private static let item = SyncItemID(kind: .conversation, id: UUID())

    @Test func aSealedFileOpensWithItsKeyUnderItsName() throws {
        let key = try Self.key()
        let name = SyncEnvelope.name(for: Self.item, key: key)
        let meta = SyncEnvelope.Meta(kind: "conversation", id: Self.item.id, modifiedAt: Date(timeIntervalSinceReferenceDate: 5))
        let contents = Data("Jonas von Halden fährt nach Bregenz.".utf8)
        let sealed = try SyncEnvelope.seal(meta, contents: contents, name: name, key: key)

        let opened = try SyncEnvelope.open(sealed, name: name, key: key)
        #expect(opened.meta == meta)
        #expect(opened.contents == contents)
        #expect(SyncEnvelope.keyId(of: sealed) == key.id)
        #expect(sealed.range(of: Data("Bregenz".utf8)) == nil)
        #expect(sealed.range(of: Data(Self.item.id.uuidString.utf8)) == nil)
        // Sealed twice, two different files.
        #expect(try SyncEnvelope.seal(meta, contents: contents, name: name, key: key) != sealed)
        // Empty contents (a deletion marker) work too.
        var gone = meta
        gone.deleted = true
        let marker = try SyncEnvelope.seal(gone, contents: Data(), name: name, key: key)
        #expect(try SyncEnvelope.open(marker, name: name, key: key).meta.deleted)
        #expect(try SyncEnvelope.open(marker, name: name, key: key).contents.isEmpty)
    }

    @Test func aFileDoesNotOpenUnderAnotherNameWithAnotherKeyOrChanged() throws {
        let key = try Self.key()
        let other = try Self.key()
        let name = SyncEnvelope.name(for: Self.item, key: key)
        let meta = SyncEnvelope.Meta(kind: "conversation", id: Self.item.id, modifiedAt: Date())
        let sealed = try SyncEnvelope.seal(meta, contents: Data("Inhalt".utf8), name: name, key: key)

        // Copied over another item's file.
        let otherName = SyncEnvelope.name(for: SyncItemID(kind: .conversation, id: UUID()), key: key)
        #expect(throws: SyncEnvelopeError.damaged) { try SyncEnvelope.open(sealed, name: otherName, key: key) }
        #expect(throws: SyncEnvelopeError.unknownKey(key.id)) { try SyncEnvelope.open(sealed, name: name, key: other) }
        // The same id with other key material does not open either.
        let impostor = SyncKey(id: key.id, key: other.key)
        #expect(throws: SyncEnvelopeError.damaged) { try SyncEnvelope.open(sealed, name: name, key: impostor) }

        for position in [sealed.count - 1, sealed.count - 20, sealed.count / 2 + 6] {
            var changed = sealed
            changed[position] ^= 0x10
            #expect(throws: SyncEnvelopeError.damaged) { try SyncEnvelope.open(changed, name: name, key: key) }
        }
        for length in [0, 5, 12, 30, sealed.count / 2, sealed.count - 1] {
            #expect(throws: (any Error).self) { try SyncEnvelope.open(sealed.prefix(length), name: name, key: key) }
        }
        #expect(throws: SyncEnvelopeError.notOurs) { try SyncEnvelope.open(Data("Notizen aus Lindau".utf8), name: name, key: key) }
    }

    @Test func aFileFromALaterVersionIsRecognised() throws {
        let key = try Self.key()
        let name = SyncEnvelope.name(for: Self.item, key: key)
        var meta = SyncEnvelope.Meta(kind: "hologram", id: Self.item.id, modifiedAt: Date())
        meta.v = SyncEnvelope.version + 3
        let sealed = try SyncEnvelope.seal(meta, contents: Data(), name: name, key: key)
        #expect(throws: SyncEnvelopeError.newerVersion) { try SyncEnvelope.open(sealed, name: name, key: key) }
    }

    @Test func namesSayNothingAndDependOnTheKey() throws {
        let key = try Self.key()
        let other = try Self.key()
        let name = SyncEnvelope.name(for: Self.item, key: key)
        #expect(name == SyncEnvelope.name(for: Self.item, key: key))
        #expect(name != SyncEnvelope.name(for: Self.item, key: other))
        #expect(name != SyncEnvelope.name(for: SyncItemID(kind: .memory, id: Self.item.id), key: key))
        #expect(name.hasSuffix(SyncEnvelope.recordSuffix))
        #expect(!name.lowercased().contains(Self.item.id.uuidString.lowercased().prefix(8)))
        #expect(!name.contains("conversation"))
        #expect(SyncEnvelope.name(for: SyncItemID(kind: .picture, id: UUID()), key: key).hasSuffix(SyncEnvelope.fileSuffix))
        #expect(key.id != other.id)
        #expect(key.id.count == 16)
        #expect(SyncKey.id(for: key.key.withUnsafeBytes { Data($0) }) == key.id)
    }
}

struct SyncTransportTests {

    @Test func aFolderListsReadsReplacesAndDeletesWholeFiles() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-transport-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = LocalFolderTransport(folder: folder)

        #expect(try await transport.list().isEmpty)
        await #expect(throws: SyncTransportError.fileMissing) { try await transport.read("fehlt") }
        try await transport.delete("fehlt")

        let first = try await transport.write(Data("eins".utf8), to: "a.aigsync")
        #expect(try await transport.read("a.aigsync") == Data("eins".utf8))
        #expect(try await transport.list() == [SyncRemoteFile(name: "a.aigsync", version: first, isAvailable: true)])

        // Replaced with contents of the same length a moment later: the
        // version still changes.
        let second = try await transport.write(Data("zwei".utf8), to: "a.aigsync")
        #expect(second != first)
        #expect(try await transport.read("a.aigsync") == Data("zwei".utf8))
        // No half-written files are left lying around or listed.
        try Data("halb".utf8).write(to: folder.appendingPathComponent(".b.aigsync.partial"))
        #expect(try await transport.list().map(\.name) == ["a.aigsync"])

        try await transport.delete("a.aigsync")
        #expect(try await transport.list().isEmpty)
    }

    /// Without an iCloud account (the Simulator, a signed-out device) sync
    /// cannot be switched on, and says why.
    @Test @MainActor func withoutICloudTheSwitchStaysOffAndSaysWhy() async throws {
        let availability = await ICloudDriveTransport.availability()
        // These tests run where nobody is signed in to iCloud. Where
        // somebody is, there is nothing to check here.
        guard availability != .available else { return }
        let suite = "aig.sync.coordinator.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let coordinator = SyncCoordinator(defaults: defaults)
        #expect(!coordinator.isEnabled)
        #expect(coordinator.status == .off)

        let device = await DeviceHarness()
        defer { device.cleanUp() }
        device.addChat("Reise nach Bregenz")
        coordinator.attach(stores: device.stores)
        let before = device.snapshot()

        #expect(await coordinator.turnOn() == false)
        #expect(!coordinator.isEnabled)
        #expect(!defaults.bool(forKey: SyncCoordinator.enabledKey))
        #expect(coordinator.status == .unavailable(availability))
        await coordinator.syncNow()
        #expect(coordinator.status == .unavailable(availability))
        #expect(device.snapshot() == before)

        // Switching off when it is off is harmless.
        #expect(await coordinator.turnOff(removeCloudCopy: false))
        #expect(coordinator.status == .off)
        #expect(device.snapshot() == before)
    }
}
