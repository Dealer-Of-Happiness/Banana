//
//  SpotlightIndexTests.swift
//  AIGoodbyeTests
//
//  What the app hands to the system's search: one entry per chat, project,
//  recording and library document, a title and one line each. Never a
//  private chat, nothing at all with the Face ID lock on or the setting
//  off. Kept in step by comparison: changed entries are written again,
//  deleted ones are taken out, and a launch with nothing new writes
//  nothing. The index itself is a stand-in that remembers what it was
//  told. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

/// Stands in for Core Spotlight.
actor FakeSpotlightIndex: SpotlightIndexing {
    private(set) var entries: [String: SpotlightEntry] = [:]
    private(set) var indexCalls = 0
    private(set) var deleteCalls = 0
    private(set) var deleteAllCalls = 0
    private var failing = false

    func failNextCalls(_ failing: Bool) { self.failing = failing }

    func index(_ entries: [SpotlightEntry]) async throws {
        if failing { throw CocoaError(.fileWriteUnknown) }
        indexCalls += 1
        for entry in entries { self.entries[entry.identifier] = entry }
    }

    func delete(identifiers: [String]) async throws {
        if failing { throw CocoaError(.fileWriteUnknown) }
        deleteCalls += 1
        for identifier in identifiers { entries[identifier] = nil }
    }

    func deleteAll() async throws {
        if failing { throw CocoaError(.fileWriteUnknown) }
        deleteAllCalls += 1
        entries = [:]
    }
}

@MainActor
struct SpotlightIndexTests {

    private func indexer(_ index: FakeSpotlightIndex, _ system: SystemHarness) -> SpotlightIndexer {
        SpotlightIndexer(index: index, defaults: system.defaults)
    }

    // MARK: Identifiers

    @Test func anItemsIdentifierNamesItsKindAndComesBackAsTheSameItem() {
        let id = UUID()
        for item in [SystemItem.chat(id), .project(id), .recording(id), .document(id)] {
            #expect(SystemItem(spotlightIdentifier: item.spotlightIdentifier) == item)
        }
        #expect(SystemItem.chat(id).spotlightIdentifier == "chat:\(id.uuidString)")
        #expect(SystemItem.recording(id).spotlightDomain == "aigoodbye.recording")
        #expect(SystemItem(spotlightIdentifier: "chat:not-a-uuid") == nil)
        #expect(SystemItem(spotlightIdentifier: "note:\(id.uuidString)") == nil)
        #expect(SystemItem(spotlightIdentifier: id.uuidString) == nil)
    }

    // MARK: What is published

    @Test func everyKindGetsAnEntryWithATitleAndOneLine() async throws {
        try await withSystem { system in
            let folder = system.manager.createFolder(name: "Reise an den Bodensee")
            let chat = system.addChat("Fähre nach Konstanz", answer: "Das **Schiff** fährt um 10:15 Uhr.", folder: folder)
            let recording = system.addRecording("Vorstandssitzung", summary: "## Beschlüsse\n- Fahrplan ab Mai.")
            let document = try await system.library.add(name: "Satzung.pdf", fullText: "Der Verein hat seinen Sitz in Lindau.")

            let entries = SpotlightEntries.all(in: system.content())
            let byItem = Dictionary(entries.map { ($0.item, $0) }, uniquingKeysWith: { first, _ in first })
            #expect(entries.count == 4)

            let chatEntry = try #require(byItem[.chat(chat.id)])
            #expect(chatEntry.title == "Fähre nach Konstanz")
            // The last line as a list row shows it: no Markdown.
            #expect(chatEntry.detail == "Das Schiff fährt um 10:15 Uhr.")
            #expect(chatEntry.date == chat.updatedAt)

            #expect(byItem[.project(folder.id)]?.title == "Reise an den Bodensee")
            #expect(byItem[.project(folder.id)]?.detail == L10n.text("Project, 1 chat"))
            #expect(byItem[.recording(recording.id)]?.detail == "Beschlüsse Fahrplan ab Mai.")
            #expect(byItem[.document(document.id)]?.title == "Satzung.pdf")
            #expect(byItem[.document(document.id)]?.detail == L10n.text("Library document"))
        }
    }

    @Test func aPrivateChatAndAnEmptyChatAreNeverPublished() async {
        await withSystem { system in
            let secret = system.addChat("Geschenk für Mara", incognito: true)
            let empty = system.manager.createConversation()
            let open = system.addChat("Fahrplan")
            let items = SpotlightEntries.all(in: system.content()).map(\.item)
            #expect(items == [.chat(open.id)])
            #expect(!items.contains(.chat(secret.id)))
            #expect(!items.contains(.chat(empty.id)))
        }
    }

    @Test func aRecordingWithoutASummaryShowsTheBeginningOfWhatWasSaidAndNoMore() async {
        await withSystem { system in
            let long = String(repeating: "Mara Lindqvist berichtet über den Fahrplan der Fähre. ", count: 30)
            system.addRecording("Bericht", transcript: long)
            let detail = SpotlightEntries.all(in: system.content()).first?.detail ?? ""
            #expect(detail.hasPrefix("Mara Lindqvist berichtet"))
            #expect(detail.count <= 100)
        }
    }

    @Test(arguments: [SystemExposure.locked, .unlockedWithLock, .hidden, .beforeTerms])
    func nothingIsPublishedWithTheLockOnOrTheSettingOff(exposure: SystemExposure) async {
        await withSystem { system in
            system.addChat("Brief ans Finanzamt")
            system.addRecording("Termin beim Steuerberater")
            #expect(SpotlightEntries.all(in: system.content(exposure)).isEmpty)
        }
    }

    // MARK: What changes

    @Test func onlyWhatChangedIsWrittenAndWhatIsGoneIsRemoved() {
        let kept = SpotlightEntry(item: .chat(UUID()), title: "Fahrplan", detail: "Um 10:15 Uhr.", date: nil)
        var renamed = SpotlightEntry(item: .chat(UUID()), title: "Neuer Chat", detail: "Hallo", date: nil)
        let added = SpotlightEntry(item: .recording(UUID()), title: "Sitzung", detail: "", date: Date(timeIntervalSince1970: 1_780_000_000))
        let gone = SpotlightEntry(item: .project(UUID()), title: "Umzug", detail: "", date: nil)
        let indexed = [kept, renamed, gone].reduce(into: [String: String]()) { $0[$1.identifier] = $1.fingerprint }

        renamed.title = "Ausflug nach Bregenz"
        let change = SpotlightChange.from(indexed: indexed, to: [kept, renamed, added])
        #expect(change.upserts == [renamed, added])
        #expect(change.deletions == [gone.identifier])
        #expect(SpotlightChange.from(indexed: indexed, to: [kept, gone]).upserts.isEmpty)
    }

    @Test func theFingerprintFollowsWhatTheEntryShows() {
        let id = UUID()
        let entry = SpotlightEntry(item: .chat(id), title: "Fahrplan", detail: "Um 10:15 Uhr.", date: Date(timeIntervalSince1970: 100))
        var other = entry
        #expect(other.fingerprint == entry.fingerprint)
        other.detail = "Um 9:45 Uhr."
        #expect(other.fingerprint != entry.fingerprint)
        other = entry
        other.date = Date(timeIntervalSince1970: 200)
        #expect(other.fingerprint != entry.fingerprint)
        // Title and line are not run together.
        let shifted = SpotlightEntry(item: .chat(id), title: "FahrplanUm", detail: " 10:15 Uhr.", date: entry.date)
        #expect(shifted.fingerprint != entry.fingerprint)
    }

    // MARK: Keeping the index in step

    @Test func theIndexFollowsNewRenamedAndDeletedChats() async {
        await withSystem { system in
            let index = FakeSpotlightIndex()
            let indexer = indexer(index, system)
            let chat = system.addChat("Fahrplan")
            let other = system.addChat("Rezept", question: "Wie lange?", answer: "Zwanzig Minuten.")

            await indexer.refresh { system.content() }
            #expect(await index.entries.keys.sorted() == [SystemItem.chat(chat.id), .chat(other.id)].map(\.spotlightIdentifier).sorted())
            #expect(await index.indexCalls == 1)

            // Nothing new: nothing written.
            await indexer.refresh { system.content() }
            #expect(await index.indexCalls == 1)
            #expect(await index.deleteCalls == 0)

            system.manager.renameConversation(chat, to: "Fahrplan Fähre Konstanz")
            system.manager.deleteConversation(other)
            await indexer.refresh { system.content() }
            #expect(await index.entries[SystemItem.chat(chat.id).spotlightIdentifier]?.title == "Fahrplan Fähre Konstanz")
            #expect(await index.entries[SystemItem.chat(other.id).spotlightIdentifier] == nil)
            #expect(await index.entries.count == 1)
        }
    }

    @Test func aChatMadePrivateLeavesTheIndex() async {
        await withSystem { system in
            let index = FakeSpotlightIndex()
            let indexer = indexer(index, system)
            let chat = system.addChat("Geschenk für Mara")
            await indexer.refresh { system.content() }
            #expect(await index.entries.count == 1)

            system.manager.setIncognito(true, for: chat)
            await indexer.refresh { system.content() }
            #expect(await index.entries.isEmpty)
        }
    }

    @Test func switchingTheLockOnEmptiesTheIndexOnceAndSwitchingItOffFillsItAgain() async {
        await withSystem { system in
            let index = FakeSpotlightIndex()
            let indexer = indexer(index, system)
            system.addChat("Brief ans Finanzamt")
            system.addRecording("Termin beim Steuerberater")
            await indexer.refresh { system.content() }
            #expect(await index.entries.count == 2)

            await indexer.refresh { system.content(.unlockedWithLock) }
            #expect(await index.entries.isEmpty)
            #expect(indexer.indexed.isEmpty)
            await indexer.refresh { system.content(.locked) }
            #expect(await index.deleteAllCalls == 1)

            await indexer.refresh { system.content() }
            #expect(await index.entries.count == 2)
        }
    }

    @Test func anIndexLeftByAnEarlierVersionIsEmptiedWhenNothingMayBePublished() async {
        await withSystem { system in
            // Nothing recorded as written, and the setting is off from
            // the first launch: whatever is there still goes, once.
            let index = FakeSpotlightIndex()
            let indexer = indexer(index, system)
            await indexer.refresh { system.content(.hidden) }
            await indexer.refresh { system.content(.hidden) }
            #expect(await index.deleteAllCalls == 1)
        }
    }

    @Test func whatWasWrittenIsRememberedByTheNextLaunch() async {
        await withSystem { system in
            let index = FakeSpotlightIndex()
            system.addChat("Fahrplan")
            await indexer(index, system).refresh { system.content() }
            #expect(await index.indexCalls == 1)

            // A new indexer on the same settings, as after a relaunch.
            let relaunched = indexer(index, system)
            #expect(relaunched.indexed.count == 1)
            await relaunched.refresh { system.content() }
            #expect(await index.indexCalls == 1)
        }
    }

    @Test func aWriteThatFailedIsTriedAgain() async {
        await withSystem { system in
            let index = FakeSpotlightIndex()
            let indexer = indexer(index, system)
            let chat = system.addChat("Fahrplan")
            await index.failNextCalls(true)
            await indexer.refresh { system.content() }
            #expect(indexer.indexed.isEmpty)

            await index.failNextCalls(false)
            await indexer.refresh { system.content() }
            #expect(await index.entries[SystemItem.chat(chat.id).spotlightIdentifier] != nil)

            // A removal that failed stays on the list, too.
            system.manager.deleteConversation(chat)
            await index.failNextCalls(true)
            await indexer.refresh { system.content() }
            #expect(indexer.indexed.count == 1)
            await index.failNextCalls(false)
            await indexer.refresh { system.content() }
            #expect(await index.entries.isEmpty)
            #expect(indexer.indexed.isEmpty)
        }
    }

    @Test func aLongHistoryIsWrittenInBatches() async {
        await withSystem { system in
            let index = FakeSpotlightIndex()
            let indexer = indexer(index, system)
            for number in 0..<(SpotlightIndexer.batchSize + 20) {
                system.addRecording("Aufnahme \(number)")
            }
            await indexer.refresh { system.content() }
            #expect(await index.entries.count == SpotlightIndexer.batchSize + 20)
            #expect(await index.indexCalls == 2)
        }
    }

    @Test func afterTheSystemLostItsIndexEverythingIsWrittenAgain() async {
        await withSystem { system in
            let index = FakeSpotlightIndex()
            let indexer = indexer(index, system)
            system.addChat("Fahrplan")
            await indexer.refresh { system.content() }
            indexer.forgetIndexedState()
            await indexer.refresh { system.content() }
            #expect(await index.indexCalls == 2)
        }
    }

    // MARK: Requests to open

    @Test func aRequestToOpenWaitsUntilTheAppIsReadyAndAStaleOneIsDropped() {
        let opener = SystemOpen()
        // No window, as behind the lock or before storage is ready.
        opener.appState = { nil }
        let request = SystemOpenRequest.item(.chat(UUID()))
        let now = Date()

        opener.request(request, now: now)
        #expect(opener.pending?.request == request)
        opener.deliverIfReady(now: now.addingTimeInterval(SystemOpen.lifetime - 1))
        #expect(opener.pending?.request == request)
        // Not sprung on the user after a Face ID prompt that was
        // cancelled and an unlock much later.
        opener.deliverIfReady(now: now.addingTimeInterval(SystemOpen.lifetime + 1))
        #expect(opener.pending == nil)
    }

    @Test func aNewerRequestReplacesTheOneWaiting() {
        let opener = SystemOpen()
        opener.appState = { nil }
        let chat = StartChatRequest(prompt: "Plane einen Tag in Konstanz.", folderId: nil, personaId: nil, modelId: nil, sends: true)
        opener.request(.item(.recording(UUID())))
        opener.request(.startChat(chat))
        #expect(opener.pending?.request == .startChat(chat))
    }
}
