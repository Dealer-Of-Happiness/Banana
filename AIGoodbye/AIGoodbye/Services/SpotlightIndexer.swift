//
//  SpotlightIndexer.swift
//  AIGoodbye
//
//  Keeps the system's search index in step with the app: chats, projects,
//  recordings and library documents can be found from the Home Screen, and
//  tapping a result opens the item (`SystemOpen`).
//
//  It works by comparison, not by being told. After anything changes (and
//  once at launch) it works out what the index should hold
//  (`SpotlightEntries.all`), compares that with what it last wrote, and
//  writes the difference. A chat that was deleted, made private or moved
//  is then handled by the same few lines as one that was renamed, and no
//  store has to remember to call the indexer for each kind of change.
//
//  What it wrote is remembered between launches (identifier and
//  fingerprint of every entry), so a launch with nothing new writes
//  nothing.
//
//  Whenever titles may not be published (the setting is off, the Face ID
//  lock is on) the index is emptied, and stays empty.
//

import AppIntents
import Combine
import CoreSpotlight
import Foundation
import os

/// The part of Core Spotlight the indexer uses; a test passes its own.
nonisolated protocol SpotlightIndexing: Sendable {
    func index(_ entries: [SpotlightEntry]) async throws
    func delete(identifiers: [String]) async throws
    func deleteAll() async throws
}

/// The system's index.
nonisolated struct CoreSpotlightIndex: SpotlightIndexing {

    func index(_ entries: [SpotlightEntry]) async throws {
        let items = entries.map { entry in
            let attributes = entry.attributeSet
            // Tie the result to the app's entity of the same id, so the
            // system knows the result is "a chat" it can hand to Siri and
            // to the app's own actions, not only a line of text.
            switch entry.item {
            case .chat(let id):
                attributes.associateAppEntity(
                    ChatEntity(id: id, title: entry.title, preview: entry.detail, updatedAt: entry.date ?? .now, projectName: nil)
                )
            case .project(let id):
                attributes.associateAppEntity(ProjectEntity(id: id, name: entry.title, chatCount: 0))
            case .recording(let id):
                attributes.associateAppEntity(
                    RecordingEntity(id: id, title: entry.title, createdAt: entry.date ?? .now, duration: 0, hasSummary: false, excerpt: entry.detail)
                )
            case .document(let id):
                attributes.associateAppEntity(
                    LibraryDocumentEntity(id: id, name: entry.title, addedAt: entry.date ?? .now, characterCount: 0)
                )
            }
            return CSSearchableItem(
                uniqueIdentifier: entry.identifier,
                domainIdentifier: entry.item.spotlightDomain,
                attributeSet: attributes
            )
        }
        try await CSSearchableIndex.default().indexSearchableItems(items)
    }

    func delete(identifiers: [String]) async throws {
        try await CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: identifiers)
    }

    func deleteAll() async throws {
        try await CSSearchableIndex.default().deleteAllSearchableItems()
    }
}

@MainActor
final class SpotlightIndexer {
    nonisolated static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Spotlight")

    static let shared = SpotlightIndexer(index: CoreSpotlightIndex(), defaults: .standard)

    private let index: any SpotlightIndexing
    private let defaults: UserDefaults

    /// Identifier and fingerprint of every entry the index holds.
    private(set) var indexed: [String: String]

    private static let indexedKey = "spotlight_indexed_entries"
    /// Set once the index has been emptied for a state in which nothing
    /// may be published, so that is done once and not at every launch.
    private static let emptiedKey = "spotlight_emptied"

    /// Entries per call to the index: a first run over a long history
    /// must not hold a thousand items in memory at once.
    nonisolated static let batchSize = 200

    private var isRefreshing = false
    private var refreshRequested = false

    init(index: any SpotlightIndexing, defaults: UserDefaults) {
        self.index = index
        self.defaults = defaults
        self.indexed = defaults.dictionary(forKey: Self.indexedKey) as? [String: String] ?? [:]
    }

    /// Bring the index in step with `content`. Calls that arrive while one
    /// is running are folded into one more pass at the end.
    ///
    /// - Parameter content: read when the pass starts, so a pass that
    ///   waited its turn sees the stores as they are then.
    func refresh(_ content: @MainActor () async -> SystemContent) async {
        refreshRequested = true
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        while refreshRequested {
            refreshRequested = false
            await pass(over: await content())
        }
    }

    private func pass(over content: SystemContent) async {
        // The store has to be open to know what exists: a list that is
        // empty because storage failed to open must not be read as
        // "everything was deleted" and wipe the index.
        guard content.conversations.isStoreLoaded || !content.exposure.termsAccepted else { return }

        guard content.exposure.allowsPublishing else {
            await empty()
            return
        }
        defaults.set(false, forKey: Self.emptiedKey)

        let change = SpotlightChange.from(indexed: indexed, to: SpotlightEntries.all(in: content))
        guard !change.isEmpty else { return }

        if !change.deletions.isEmpty {
            do {
                try await index.delete(identifiers: change.deletions)
                for identifier in change.deletions { indexed[identifier] = nil }
            } catch {
                // Still listed in `indexed`, so the next pass tries again.
                Self.log.error("Removing \(change.deletions.count) entries from the search index failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        var start = 0
        while start < change.upserts.count {
            let batch = Array(change.upserts[start..<min(start + Self.batchSize, change.upserts.count)])
            start += Self.batchSize
            do {
                try await index.index(batch)
                for entry in batch { indexed[entry.identifier] = entry.fingerprint }
            } catch {
                Self.log.error("Writing \(batch.count) entries to the search index failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        defaults.set(indexed, forKey: Self.indexedKey)
    }

    /// Nothing may be published: take everything out, once.
    private func empty() async {
        guard !indexed.isEmpty || !defaults.bool(forKey: Self.emptiedKey) else { return }
        do {
            try await index.deleteAll()
            indexed = [:]
            defaults.set(indexed, forKey: Self.indexedKey)
            defaults.set(true, forKey: Self.emptiedKey)
        } catch {
            // Not marked as emptied, so the next pass tries again.
            Self.log.error("Emptying the search index failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Forget what was written, so the next pass writes everything again.
    /// For when the system says its index was lost.
    func forgetIndexedState() {
        indexed = [:]
        defaults.set(indexed, forKey: Self.indexedKey)
        defaults.set(false, forKey: Self.emptiedKey)
    }
}

// MARK: - Following the stores

/// Starts everything that connects the running app to the system: the
/// search index, the phrases Siri knows chats and projects by, and the
/// Live Activities. Once per launch, when storage is ready.
@MainActor
final class SystemIntegration {
    static let shared = SystemIntegration()

    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private let indexDelegate = SpotlightReindexDelegate()

    /// The unit tests run inside the app; their stores are not the
    /// Simulator's, and nothing of theirs belongs in its search index.
    private static var isHostingUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func start(with appState: AppState) {
        guard !started, !Self.isHostingUnitTests else { return }
        started = true

        CSSearchableIndex.default().indexDelegate = indexDelegate

        // Anything that can change what the index should hold. The stores
        // announce a change before they make it, and a burst of them (a
        // restore, a streamed answer saved at its end) is one change to
        // the index: wait until they have been quiet for a moment.
        let changes: [AnyPublisher<Void, Never>] = [
            appState.conversationManager.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            RecordingStore.shared.$recordings.map { _ in () }.eraseToAnyPublisher(),
            KnowledgeLibrary.shared.$documents.map { _ in () }.eraseToAnyPublisher(),
            AppLock.shared.$isEnabled.map { _ in () }.eraseToAnyPublisher(),
            appState.settings.$showInSpotlight.map { _ in () }.eraseToAnyPublisher()
        ]
        Publishers.MergeMany(changes)
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { _ in
                Task { @MainActor in await Self.refreshNow() }
            }
            .store(in: &cancellables)

        LiveActivityCenter.shared.start(following: appState.engine.mlx)
    }

    /// The names last offered to Siri's phrases.
    private static var offeredNames: [String]?

    /// One pass over the index and over the names Siri's phrases offer.
    static func refreshNow() async {
        await SpotlightIndexer.shared.refresh { await SystemContent.current() }
        // "Open my chat <title>": the titles Siri listens for come from
        // the entity queries' suggestions, and are read again only when
        // the app says they changed. Said only when they did: every
        // message changes a chat, and almost none changes a title.
        let content = await SystemContent.current()
        let names = IntentLookup.suggestedChats(in: content).map(\.title) + ["\u{1F}"]
            + IntentLookup.suggestedProjects(in: content).map(\.name) + ["\u{1F}"]
            + IntentLookup.suggestedRecordings(in: content).map(\.title)
        guard names != offeredNames else { return }
        offeredNames = names
        AiGoodbyeShortcuts.updateAppShortcutParameters()
    }
}

/// The system asks for the index to be rebuilt after it lost it (a
/// restore, a migration to a new phone).
nonisolated final class SpotlightReindexDelegate: NSObject, CSSearchableIndexDelegate {

    func searchableIndex(_ searchableIndex: CSSearchableIndex, reindexAllSearchableItemsWithAcknowledgementHandler acknowledgementHandler: @escaping () -> Void) {
        let done = UncheckedHandler(acknowledgementHandler)
        Task { @MainActor in
            SpotlightIndexer.shared.forgetIndexedState()
            await SystemIntegration.refreshNow()
            done.call()
        }
    }

    func searchableIndex(_ searchableIndex: CSSearchableIndex, reindexSearchableItemsWithIdentifiers identifiers: [String], acknowledgementHandler: @escaping () -> Void) {
        // Rewriting everything costs a few hundred small entries, and
        // spares a second code path for "just these".
        self.searchableIndex(searchableIndex, reindexAllSearchableItemsWithAcknowledgementHandler: acknowledgementHandler)
    }
}

/// Core Spotlight's completion handler is not marked Sendable; it is
/// called exactly once, from the main actor.
private nonisolated struct UncheckedHandler: @unchecked Sendable {
    private let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    func call() { handler() }
}
