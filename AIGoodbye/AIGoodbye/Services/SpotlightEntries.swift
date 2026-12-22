//
//  SpotlightEntries.swift
//  AIGoodbye
//
//  What the app puts into the system's search index, as plain values: one
//  entry per chat, project, recording and library document, with a title
//  and one short line. Worked out here, away from Core Spotlight, so that
//  what is published can be read (and tested) in one place.
//
//  The index holds what a list row in the app shows and no more: a chat's
//  title and its last line, not its messages; a recording's title and the
//  beginning of its summary, not its transcript. A search for a word that
//  was only said deep inside a chat is the app's own search's job, behind
//  the app's own lock.
//

import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// One thing of the user's that the system can point at: a Spotlight
/// result, an entity in a shortcut, a request to open it.
nonisolated enum SystemItem: Hashable, Sendable {
    case chat(UUID)
    case project(UUID)
    case recording(UUID)
    case document(UUID)

    private var prefix: String {
        switch self {
        case .chat: return "chat"
        case .project: return "project"
        case .recording: return "recording"
        case .document: return "document"
        }
    }

    var id: UUID {
        switch self {
        case .chat(let id), .project(let id), .recording(let id), .document(let id): return id
        }
    }

    /// The identifier of its entry in the index: "chat:<uuid>".
    var spotlightIdentifier: String { "\(prefix):\(id.uuidString)" }

    /// Groups the entries of one kind, so they can be removed together.
    var spotlightDomain: String { "aigoodbye.\(prefix)" }

    init?(spotlightIdentifier: String) {
        let parts = spotlightIdentifier.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        switch parts[0] {
        case "chat": self = .chat(id)
        case "project": self = .project(id)
        case "recording": self = .recording(id)
        case "document": self = .document(id)
        default: return nil
        }
    }
}

/// One entry of the index.
nonisolated struct SpotlightEntry: Equatable, Sendable {
    var item: SystemItem
    var title: String
    /// The line under the title.
    var detail: String
    var date: Date?

    var identifier: String { item.spotlightIdentifier }

    /// Changes exactly when what the index shows changes. Kept between
    /// launches to know which entries need writing again, so it must not
    /// depend on anything that differs from one launch to the next (as
    /// `hashValue` does).
    var fingerprint: String {
        let stamp = date.map { String(Int($0.timeIntervalSince1970)) } ?? ""
        return "\(title)\u{1F}\(detail)\u{1F}\(stamp)"
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title
        attributes.displayName = title
        attributes.contentDescription = detail.isEmpty ? nil : detail
        attributes.contentModificationDate = date
        return attributes
    }
}

@MainActor
enum SpotlightEntries {

    /// One line of plain text from the beginning of `text`: the line a
    /// list row in the app shows (a summary is Markdown, and "## Summary"
    /// is no description), a hundred characters at most.
    nonisolated static func excerpt(of text: String) -> String {
        Conversation.plainPreview(text)
    }

    nonisolated static func projectDetail(chatCount: Int) -> String {
        chatCount == 1 ? L10n.text("Project, 1 chat") : L10n.text("Project, \(chatCount) chats")
    }

    nonisolated static var documentDetail: String { L10n.text("Library document") }

    /// Everything the index should hold right now. Empty whenever titles
    /// may not be published (`SystemExposure.allowsPublishing`): the
    /// setting is off, the app lock is on, or the terms are not accepted.
    static func all(in content: SystemContent) -> [SpotlightEntry] {
        guard content.exposure.allowsPublishing else { return [] }
        var entries: [SpotlightEntry] = []

        // Never a private chat, and not the empty "New Chat" row the app
        // keeps ready: a result that opens a blank screen is noise.
        for conversation in content.visibleConversations where conversation.messageCount > 0 {
            entries.append(SpotlightEntry(
                item: .chat(conversation.id),
                title: conversation.displayTitle,
                detail: excerpt(of: conversation.lastPreview),
                date: conversation.updatedAt
            ))
        }
        for folder in content.folders {
            let count = content.conversations.conversations.filter { $0.folderId == folder.id }.count
            entries.append(SpotlightEntry(
                item: .project(folder.id), title: folder.name, detail: projectDetail(chatCount: count), date: nil
            ))
        }
        for recording in content.recordings.recordings {
            let summary = recording.summary ?? ""
            entries.append(SpotlightEntry(
                item: .recording(recording.id),
                title: recording.title,
                detail: excerpt(of: summary.isEmpty ? recording.transcript : summary),
                date: recording.createdAt
            ))
        }
        for document in content.library.documents {
            entries.append(SpotlightEntry(
                item: .document(document.id), title: document.name, detail: documentDetail, date: document.addedAt
            ))
        }
        return entries
    }
}

/// What has to be written to the index and what has to go, given what it
/// holds now.
nonisolated struct SpotlightChange: Equatable, Sendable {
    var upserts: [SpotlightEntry] = []
    var deletions: [String] = []

    var isEmpty: Bool { upserts.isEmpty && deletions.isEmpty }

    /// - Parameter indexed: identifier and fingerprint of every entry the
    ///   index holds.
    static func from(indexed: [String: String], to entries: [SpotlightEntry]) -> SpotlightChange {
        var change = SpotlightChange()
        var wanted = Set<String>()
        for entry in entries {
            // Two entries can never share an identifier (ids are unique
            // per kind), but if a store ever held a duplicate the first
            // one wins rather than the index flapping between the two.
            guard wanted.insert(entry.identifier).inserted else { continue }
            if indexed[entry.identifier] != entry.fingerprint { change.upserts.append(entry) }
        }
        change.deletions = indexed.keys.filter { !wanted.contains($0) }.sorted()
        return change
    }
}
