//
//  IntentEntities.swift
//  AIGoodbye
//
//  The app's content as the system sees it: chats, projects, recordings,
//  personas, library documents and models as App Entities, so Siri and
//  Shortcuts can find one ("Open my chat about the lease"), show it in a
//  picker, and hand it from one action to the next.
//
//  An entity is a small copy: an id and what a row shows. The content
//  itself (a transcript, a chat's messages) is read when an intent asks
//  for it, never carried around in the entity.
//
//  The system creates and passes entities on its own threads; their
//  queries hop to the main actor, where the stores live.
//

import AppIntents
import CoreSpotlight
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// MARK: - Chat

struct ChatEntity: AppEntity, IndexedEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Chat"
    static let defaultQuery = ChatEntityQuery()

    let id: UUID

    @Property(title: "Title")
    var title: String

    /// One line of the newest message; empty when the app is locked.
    @Property(title: "Last message")
    var preview: String

    @Property(title: "Last changed")
    var updatedAt: Date

    @Property(title: "Project")
    var projectName: String?

    init(id: UUID, title: String, preview: String, updatedAt: Date, projectName: String?) {
        self.id = id
        self.title = title
        self.preview = preview
        self.updatedAt = updatedAt
        self.projectName = projectName
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: preview.isEmpty ? nil : "\(preview)",
            image: .init(systemName: "bubble.left.and.bubble.right")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        SpotlightEntry(item: .chat(id), title: title, detail: preview, date: updatedAt).attributeSet
    }
}

/// So Siri can read the chat on screen, and a shortcut can pass a chat to
/// an action that takes text: the conversation as Markdown, as the app's
/// own export writes it.
extension ChatEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { chat in
            Data(try await IntentLookup.exportedText(ofChat: chat.id).utf8)
        }
    }
}

nonisolated struct ChatEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ChatEntity] {
        IntentLookup.chats(identifiers, in: await SystemContent.current())
    }

    @MainActor
    func suggestedEntities() async throws -> [ChatEntity] {
        IntentLookup.suggestedChats(in: await SystemContent.current())
    }

    @MainActor
    func entities(matching string: String) async throws -> [ChatEntity] {
        await IntentLookup.searchChats(string, in: await SystemContent.current()).map(\.chat)
    }
}

// MARK: - Project

struct ProjectEntity: AppEntity, IndexedEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Project"
    static let defaultQuery = ProjectEntityQuery()

    let id: UUID

    @Property(title: "Name")
    var name: String

    @Property(title: "Chats")
    var chatCount: Int

    init(id: UUID, name: String, chatCount: Int) {
        self.id = id
        self.name = name
        self.chatCount = chatCount
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "folder"))
    }

    var attributeSet: CSSearchableItemAttributeSet {
        SpotlightEntry(item: .project(id), title: name, detail: SpotlightEntries.projectDetail(chatCount: chatCount), date: nil).attributeSet
    }
}

nonisolated struct ProjectEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ProjectEntity] {
        IntentLookup.projects(identifiers, in: await SystemContent.current())
    }

    @MainActor
    func suggestedEntities() async throws -> [ProjectEntity] {
        IntentLookup.suggestedProjects(in: await SystemContent.current())
    }

    @MainActor
    func entities(matching string: String) async throws -> [ProjectEntity] {
        IntentLookup.projects(matching: string, in: await SystemContent.current())
    }
}

// MARK: - Recording

struct RecordingEntity: AppEntity, IndexedEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Recording"
    static let defaultQuery = RecordingEntityQuery()

    let id: UUID

    @Property(title: "Title")
    var title: String

    @Property(title: "Recorded")
    var createdAt: Date

    /// In seconds.
    @Property(title: "Duration")
    var duration: Double

    @Property(title: "Has a summary")
    var hasSummary: Bool

    /// The beginning of the summary, or of the transcript when there is
    /// no summary; empty when the app is locked.
    var excerpt: String

    init(id: UUID, title: String, createdAt: Date, duration: Double, hasSummary: Bool, excerpt: String) {
        self.id = id
        self.excerpt = excerpt
        self.title = title
        self.createdAt = createdAt
        self.duration = duration
        self.hasSummary = hasSummary
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: "\(createdAt.aigFormatted(date: .abbreviated, time: .shortened))",
            image: .init(systemName: "waveform")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        SpotlightEntry(item: .recording(id), title: title, detail: excerpt, date: createdAt).attributeSet
    }
}

/// A recording passed to an action that takes text is its notes: title,
/// summary and transcript, as the app's own export writes them.
extension RecordingEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { recording in
            Data(try await IntentLookup.exportedText(ofRecording: recording.id).utf8)
        }
    }
}

nonisolated struct RecordingEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [RecordingEntity] {
        IntentLookup.recordings(identifiers, in: await SystemContent.current())
    }

    @MainActor
    func suggestedEntities() async throws -> [RecordingEntity] {
        IntentLookup.suggestedRecordings(in: await SystemContent.current())
    }

    @MainActor
    func entities(matching string: String) async throws -> [RecordingEntity] {
        IntentLookup.recordings(matching: string, in: await SystemContent.current())
    }
}

// MARK: - Persona

struct PersonaEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Persona"
    static let defaultQuery = PersonaEntityQuery()

    let id: UUID

    @Property(title: "Name")
    var name: String

    /// SF Symbol name, as the persona picker shows it.
    var symbol: String

    init(id: UUID, name: String, symbol: String) {
        self.id = id
        self.symbol = symbol
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
    }
}

nonisolated struct PersonaEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [PersonaEntity] {
        IntentLookup.personas(identifiers, in: await SystemContent.current())
    }

    @MainActor
    func suggestedEntities() async throws -> [PersonaEntity] {
        IntentLookup.suggestedPersonas(in: await SystemContent.current())
    }

    @MainActor
    func entities(matching string: String) async throws -> [PersonaEntity] {
        IntentLookup.personas(matching: string, in: await SystemContent.current())
    }
}

// MARK: - Knowledge Library document

struct LibraryDocumentEntity: AppEntity, IndexedEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Library Document"
    static let defaultQuery = LibraryDocumentEntityQuery()

    let id: UUID

    @Property(title: "Name")
    var name: String

    @Property(title: "Added")
    var addedAt: Date

    @Property(title: "Characters")
    var characterCount: Int

    init(id: UUID, name: String, addedAt: Date, characterCount: Int) {
        self.id = id
        self.name = name
        self.addedAt = addedAt
        self.characterCount = characterCount
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "books.vertical"))
    }

    var attributeSet: CSSearchableItemAttributeSet {
        SpotlightEntry(item: .document(id), title: name, detail: SpotlightEntries.documentDetail, date: addedAt).attributeSet
    }
}

nonisolated struct LibraryDocumentEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [LibraryDocumentEntity] {
        IntentLookup.documents(identifiers, in: await SystemContent.current())
    }

    @MainActor
    func suggestedEntities() async throws -> [LibraryDocumentEntity] {
        IntentLookup.suggestedDocuments(in: await SystemContent.current())
    }

    @MainActor
    func entities(matching string: String) async throws -> [LibraryDocumentEntity] {
        IntentLookup.documents(matching: string, in: await SystemContent.current())
    }
}

// MARK: - Model

/// A model that can answer on this device right now: Apple Intelligence
/// when it is available, and the downloaded models that fit. Its id is the
/// catalog's (`AIModel.id`), which a saved shortcut keeps.
struct ModelEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Model"
    static let defaultQuery = ModelEntityQuery()

    let id: String

    @Property(title: "Name")
    var name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "cpu"))
    }
}

nonisolated struct ModelEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [ModelEntity] {
        IntentLookup.models(identifiers, in: await SystemContent.current())
    }

    @MainActor
    func suggestedEntities() async throws -> [ModelEntity] {
        IntentLookup.models(in: await SystemContent.current())
    }

    @MainActor
    func entities(matching string: String) async throws -> [ModelEntity] {
        IntentLookup.models(matching: string, in: await SystemContent.current())
    }
}
