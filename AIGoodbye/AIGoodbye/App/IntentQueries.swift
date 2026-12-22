//
//  IntentQueries.swift
//  AIGoodbye
//
//  How the entity queries and the intents find things in the stores. Kept
//  apart from the entity types so the same code runs on a test's stores.
//
//  Three kinds of question, three rules (see `SystemExposure`):
//
//  - "Which entity has this id?" is asked for every saved shortcut, and
//    for a Spotlight result that is tapped. Answered even while the app is
//    locked, with the title left out: "Open my chat" then still opens the
//    app, which asks for Face ID before showing anything.
//  - "What can you suggest?" fills pickers and Siri's phrase parameters,
//    which the system keeps. Answered only when titles may be published.
//  - "What matches this text?" is a request made now. Answered only when
//    the app is not locked.
//
//  A chat the user marked private is in none of the answers.
//

import Foundation
import SwiftData

nonisolated struct ChatSearchHit: Equatable, Sendable {
    var chat: ChatEntity
    /// Text around the match, or the chat's last line for a title match.
    var snippet: String

    static func == (lhs: ChatSearchHit, rhs: ChatSearchHit) -> Bool {
        lhs.chat.id == rhs.chat.id && lhs.snippet == rhs.snippet
    }
}

@MainActor
enum IntentLookup {

    /// How many entries a picker or a result list gets. A picker with
    /// four hundred chats is no picker; the newest are the likely ones,
    /// and anything else is found by typing.
    nonisolated static let suggestionLimit = 30
    nonisolated static let searchLimit = 20

    // MARK: Chats

    static func entity(for conversation: Conversation, in content: SystemContent) -> ChatEntity {
        guard content.exposure.allowsReading else {
            return ChatEntity(
                id: conversation.id, title: L10n.text("Chat (AiGoodbye is locked)"), preview: "",
                updatedAt: conversation.updatedAt, projectName: nil
            )
        }
        return ChatEntity(
            id: conversation.id,
            title: conversation.displayTitle,
            // The stored line, not `previewText`: that one writes to the
            // store when a row from before 3.0 has no summary yet, and a
            // lookup must not change anything.
            preview: conversation.lastPreview,
            updatedAt: conversation.updatedAt,
            projectName: content.folderName(conversation.folderId)
        )
    }

    static func chats(_ ids: [UUID], in content: SystemContent) -> [ChatEntity] {
        guard content.exposure.termsAccepted else { return [] }
        let wanted = Set(ids)
        let found = content.visibleConversations.filter { wanted.contains($0.id) }
        let byId = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // In the order asked for: Shortcuts matches results to its list.
        return ids.compactMap { byId[$0] }.map { entity(for: $0, in: content) }
    }

    /// The newest chats that have something in them.
    static func suggestedChats(in content: SystemContent) -> [ChatEntity] {
        guard content.exposure.allowsPublishing, content.exposure.allowsReading else { return [] }
        return content.visibleConversations
            .filter { $0.messageCount > 0 }
            .prefix(suggestionLimit)
            .map { entity(for: $0, in: content) }
    }

    /// Chats whose title or messages contain `query`, newest first.
    ///
    /// The whole phrase is tried first, in SQLite on a background context,
    /// exactly as the app's own search does. Siri hands over what was
    /// said, though ("the lease for the flat in Lindau"), and a chat is
    /// rarely titled that way, so when the phrase finds nothing the chats
    /// whose titles share most of its words are offered instead.
    static func searchChats(_ query: String, in content: SystemContent, limit: Int = searchLimit) async -> [ChatSearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard content.exposure.allowsReading, !needle.isEmpty else { return [] }
        let visible = content.visibleConversations

        var hits: [ChatSearchHit] = []
        if let container = content.conversations.modelContainer {
            // Created off the main thread: a ModelActor made on the main
            // thread can end up doing its work there.
            let index = await Task.detached(priority: .userInitiated) {
                ChatSearchIndex(modelContainer: container)
            }.value
            let titles = FetchDescriptor<Conversation>(
                predicate: #Predicate<Conversation> { $0.title.localizedStandardContains(needle) }
            )
            var messages = FetchDescriptor<Message>(
                predicate: #Predicate<Message> { $0.content.localizedStandardContains(needle) },
                sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
            )
            messages.fetchLimit = 2_000
            let found = await index.search(needle: needle, titles: titles, messages: messages)
            let byConversation = Dictionary(found.map { ($0.conversationID, $0) }, uniquingKeysWith: { first, _ in first })
            hits = visible.compactMap { conversation in
                guard let match = byConversation[conversation.persistentModelID] else { return nil }
                return ChatSearchHit(
                    chat: entity(for: conversation, in: content),
                    snippet: match.snippet ?? conversation.lastPreview
                )
            }
        }
        if hits.isEmpty {
            let ranked = IntentText.rank(visible.map { ($0.id, $0.displayTitle) }, for: needle)
            let byId = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            hits = ranked.compactMap { byId[$0] }.map {
                ChatSearchHit(chat: entity(for: $0, in: content), snippet: $0.lastPreview)
            }
        }
        return Array(hits.prefix(limit))
    }

    /// The conversation an entity stands for, or why there is none.
    static func conversation(_ id: UUID, in content: SystemContent) throws -> Conversation {
        guard content.exposure.termsAccepted else { throw IntentFailure.notSetUp }
        guard content.exposure.allowsReading else { throw IntentFailure.locked }
        guard let conversation = content.visibleConversations.first(where: { $0.id == id }) else {
            throw IntentFailure.chatNotFound
        }
        return conversation
    }

    /// A chat as text, for Siri's reading of the screen and for actions
    /// that take text.
    static func exportedText(ofChat id: UUID) async throws -> String {
        let content = await SystemContent.current()
        return ConversationExporter.markdown(for: try conversation(id, in: content))
    }

    // MARK: Projects

    static func entity(for folder: Folder, in content: SystemContent) -> ProjectEntity {
        guard content.exposure.allowsReading else {
            return ProjectEntity(id: folder.id, name: L10n.text("Project (AiGoodbye is locked)"), chatCount: 0)
        }
        let count = content.conversations.conversations.filter { $0.folderId == folder.id }.count
        return ProjectEntity(id: folder.id, name: folder.name, chatCount: count)
    }

    static func projects(_ ids: [UUID], in content: SystemContent) -> [ProjectEntity] {
        guard content.exposure.termsAccepted else { return [] }
        let byId = Dictionary(content.folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }.map { entity(for: $0, in: content) }
    }

    static func suggestedProjects(in content: SystemContent) -> [ProjectEntity] {
        guard content.exposure.allowsPublishing, content.exposure.allowsReading else { return [] }
        return content.folders.prefix(suggestionLimit).map { entity(for: $0, in: content) }
    }

    static func projects(matching query: String, in content: SystemContent) -> [ProjectEntity] {
        guard content.exposure.allowsReading else { return [] }
        let folders = content.folders
        let ranked = IntentText.rank(folders.map { ($0.id, $0.name) }, for: query)
        let byId = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ranked.compactMap { byId[$0] }.map { entity(for: $0, in: content) }
    }

    static func folder(_ id: UUID, in content: SystemContent) throws -> Folder {
        guard content.exposure.termsAccepted else { throw IntentFailure.notSetUp }
        guard content.exposure.allowsReading else { throw IntentFailure.locked }
        guard let folder = content.folders.first(where: { $0.id == id }) else { throw IntentFailure.projectNotFound }
        return folder
    }

    // MARK: Recordings

    static func entity(for recording: Recording, in content: SystemContent) -> RecordingEntity {
        guard content.exposure.allowsReading else {
            return RecordingEntity(
                id: recording.id, title: L10n.text("Recording (AiGoodbye is locked)"), createdAt: recording.createdAt,
                duration: recording.duration, hasSummary: false, excerpt: ""
            )
        }
        let summary = recording.summary ?? ""
        return RecordingEntity(
            id: recording.id,
            title: recording.title,
            createdAt: recording.createdAt,
            duration: recording.duration,
            hasSummary: !summary.isEmpty,
            excerpt: SpotlightEntries.excerpt(of: summary.isEmpty ? recording.transcript : summary)
        )
    }

    static func recordings(_ ids: [UUID], in content: SystemContent) -> [RecordingEntity] {
        guard content.exposure.termsAccepted else { return [] }
        let byId = Dictionary(content.recordings.recordings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }.map { entity(for: $0, in: content) }
    }

    /// Newest first, as the store keeps them.
    static func suggestedRecordings(in content: SystemContent) -> [RecordingEntity] {
        guard content.exposure.allowsPublishing, content.exposure.allowsReading else { return [] }
        return content.recordings.recordings.prefix(suggestionLimit).map { entity(for: $0, in: content) }
    }

    /// Recordings whose title matches come first, then those where the
    /// text was said or summarized.
    static func recordings(matching query: String, in content: SystemContent) -> [RecordingEntity] {
        guard content.exposure.allowsReading else { return [] }
        let all = content.recordings.recordings
        let ranked = IntentText.rank(all.map { ($0.id, $0.title) }, for: query)
        let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var found = ranked.compactMap { byId[$0] }
        let titled = Set(found.map(\.id))
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            found += all.filter { recording in
                !titled.contains(recording.id)
                    && (recording.transcript.localizedStandardContains(needle)
                        || (recording.summary ?? "").localizedStandardContains(needle))
            }
        }
        return found.prefix(searchLimit).map { entity(for: $0, in: content) }
    }

    /// The recording an intent means: the one named, or the newest when
    /// none was ("Summarize my last recording").
    static func recording(_ id: UUID?, in content: SystemContent) throws -> Recording {
        guard content.exposure.termsAccepted else { throw IntentFailure.notSetUp }
        guard content.exposure.allowsReading else { throw IntentFailure.locked }
        guard let id else {
            guard let newest = content.recordings.recordings.max(by: { $0.createdAt < $1.createdAt }) else {
                throw IntentFailure.noRecordings
            }
            return newest
        }
        guard let recording = content.recordings.recordings.first(where: { $0.id == id }) else {
            throw IntentFailure.recordingNotFound
        }
        return recording
    }

    static func exportedText(ofRecording id: UUID) async throws -> String {
        let content = await SystemContent.current()
        return ConversationExporter.markdown(for: try recording(id, in: content))
    }

    // MARK: Personas

    static func entity(for persona: Persona) -> PersonaEntity {
        PersonaEntity(id: persona.id, name: persona.name, symbol: persona.symbol)
    }

    /// The built-in personas are the same on every phone and are always
    /// listed. The user's own are content like any other.
    private static func listedPersonas(in content: SystemContent) -> [Persona] {
        content.exposure.allowsReading ? content.personas.all : Persona.builtIns
    }

    static func personas(_ ids: [UUID], in content: SystemContent) -> [PersonaEntity] {
        let byId = Dictionary(listedPersonas(in: content).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }.map(entity(for:))
    }

    static func suggestedPersonas(in content: SystemContent) -> [PersonaEntity] {
        let personas = content.exposure.allowsPublishing ? listedPersonas(in: content) : Persona.builtIns
        return personas.map(entity(for:))
    }

    static func personas(matching query: String, in content: SystemContent) -> [PersonaEntity] {
        let personas = listedPersonas(in: content)
        let ranked = IntentText.rank(personas.map { ($0.id, $0.name) }, for: query)
        let byId = Dictionary(personas.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ranked.compactMap { byId[$0] }.map(entity(for:))
    }

    static func persona(_ id: UUID, in content: SystemContent) -> Persona? {
        listedPersonas(in: content).first { $0.id == id }
    }

    // MARK: Library documents

    static func entity(for document: LibraryDocument, in content: SystemContent) -> LibraryDocumentEntity {
        guard content.exposure.allowsReading else {
            return LibraryDocumentEntity(
                id: document.id, name: L10n.text("Document (AiGoodbye is locked)"),
                addedAt: document.addedAt, characterCount: 0
            )
        }
        return LibraryDocumentEntity(
            id: document.id, name: document.name, addedAt: document.addedAt, characterCount: document.characterCount
        )
    }

    static func documents(_ ids: [UUID], in content: SystemContent) -> [LibraryDocumentEntity] {
        guard content.exposure.termsAccepted else { return [] }
        let byId = Dictionary(content.library.documents.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }.map { entity(for: $0, in: content) }
    }

    static func suggestedDocuments(in content: SystemContent) -> [LibraryDocumentEntity] {
        guard content.exposure.allowsPublishing, content.exposure.allowsReading else { return [] }
        return content.library.documents
            .sorted { $0.addedAt > $1.addedAt }
            .prefix(suggestionLimit)
            .map { entity(for: $0, in: content) }
    }

    static func documents(matching query: String, in content: SystemContent) -> [LibraryDocumentEntity] {
        guard content.exposure.allowsReading else { return [] }
        let all = content.library.documents
        let ranked = IntentText.rank(all.map { ($0.id, $0.name) }, for: query)
        let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ranked.compactMap { byId[$0] }.map { entity(for: $0, in: content) }
    }

    static func document(_ id: UUID, in content: SystemContent) throws -> LibraryDocument {
        guard content.exposure.termsAccepted else { throw IntentFailure.notSetUp }
        guard content.exposure.allowsReading else { throw IntentFailure.locked }
        guard let document = content.library.documents.first(where: { $0.id == id }) else {
            throw IntentFailure.documentNotFound
        }
        return document
    }

    // MARK: Models

    /// Model names are the catalog's, the same on every phone: nothing to
    /// hold back.
    static func models(in content: SystemContent) -> [ModelEntity] {
        content.models.map { ModelEntity(id: $0.id, name: $0.name) }
    }

    static func models(_ ids: [String], in content: SystemContent) -> [ModelEntity] {
        // By id from the whole catalog, not only from what can answer
        // now: a shortcut saved with a model that has since been deleted
        // must still show its name, and the intent then says what to do.
        ids.compactMap { id in
            (content.models.first { $0.id == id } ?? AIModel.model(withId: id)).map { ModelEntity(id: $0.id, name: $0.name) }
        }
    }

    static func models(matching query: String, in content: SystemContent) -> [ModelEntity] {
        let ranked = IntentText.rank(content.models.map { ($0.id, $0.name) }, for: query)
        return ranked.compactMap { id in content.models.first { $0.id == id } }.map { ModelEntity(id: $0.id, name: $0.name) }
    }
}

// MARK: - Matching what was said to a name

nonisolated enum IntentText {

    /// Lowercased, without diacritics and width differences, so "Ubung"
    /// finds "Übung" as the system's own search fields do.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// The words of a query that can tell one name from another: letters
    /// and digits, two characters or more (one for scripts without spaces
    /// between words, where a single character is a word).
    static func words(of query: String) -> [String] {
        folded(query)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { word in
                guard let first = word.unicodeScalars.first else { return false }
                return word.count >= 2 || first.value > 0x2E7F
            }
    }

    /// The ids of the names that fit `query`, best first.
    ///
    /// A name containing the whole phrase comes first (one that starts
    /// with it before the others). After those, names that contain at
    /// least half of the query's words, most words first: "the lease for
    /// the flat" finds "Lease Lindau flat" though the phrase is not in it.
    /// The order of `names` settles ties, so a newest-first list stays
    /// newest first.
    static func rank<ID: Hashable>(_ names: [(id: ID, name: String)], for query: String) -> [ID] {
        let phrase = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !phrase.isEmpty else { return [] }
        let queryWords = Array(Set(words(of: query)))

        var scored: [(id: ID, score: Int, position: Int)] = []
        for (position, entry) in names.enumerated() {
            let name = folded(entry.name)
            if name.contains(phrase) {
                scored.append((entry.id, name.hasPrefix(phrase) ? 3_000 : 2_000, position))
                continue
            }
            guard !queryWords.isEmpty else { continue }
            let matched = queryWords.filter { name.contains($0) }.count
            // Half of the words at least, and never on a single short
            // word out of many: "the" is in most titles.
            guard matched * 2 >= queryWords.count, matched > 0 else { continue }
            scored.append((entry.id, matched, position))
        }
        return scored
            .sorted { $0.score == $1.score ? $0.position < $1.position : $0.score > $1.score }
            .map(\.id)
    }
}
