//
//  Conversation.swift
//  AIGoodbye
//
//  Data models for conversations and messages: version 2 of the stored
//  data (ChatSchemaV2 in ChatSchema.swift, which also keeps frozen copies of
//  every earlier shape so a store written by any released version opens).
//
//  Changing a stored property here changes the store: add a new schema
//  version and a migration stage there first, and extend the migration
//  tests, before touching these classes.
//

import Foundation
import NaturalLanguage
import SwiftData

// MARK: - Conversation

@Model
final class Conversation {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var folderId: UUID?

    @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
    var messages: [Message] = []

    // Attached documents/images
    var attachedDocumentIds: [UUID] = []
    var attachedImageIds: [UUID] = []

    /// What a list row shows, kept current by ConversationManager whenever
    /// messages are added or deleted. Rows used to read `messages` to find
    /// the newest one, which loaded every message of every visible chat.
    /// Additive with defaults, so existing stores migrate on their own; a
    /// row saved before these existed reads "" / 0 until `previewText` (or
    /// the empty-chat lookup) fills them in once.
    var lastPreview: String = ""
    var messageCount: Int = 0

    /// Earlier versions of an edited message, each with the messages that
    /// followed it (see ConversationBranch). Deleted with the conversation.
    @Relationship(deleteRule: .cascade, inverse: \ConversationBranch.conversation)
    var branches: [ConversationBranch] = []

    /// A chat the user asked to keep out of search and Spotlight. Stored
    /// like any other chat; only the places that list or index chats ask.
    var isIncognito: Bool = false

    init(
        id: UUID = UUID(),
        title: String = "New Chat",
        folderId: UUID? = nil,
        isIncognito: Bool = false
    ) {
        self.id = id
        self.title = title
        self.createdAt = Date()
        self.updatedAt = Date()
        self.folderId = folderId
        self.isIncognito = isIncognito
    }

    /// The messages on screen, oldest first. The relationship itself has no
    /// order; the id only settles two messages stamped in the same instant
    /// the same way every time.
    var orderedMessages: [Message] {
        messages.sorted {
            $0.timestamp == $1.timestamp ? $0.id.uuidString < $1.id.uuidString : $0.timestamp < $1.timestamp
        }
    }

    var lastMessage: Message? {
        // Use max(by:) instead of sort().last - O(n) vs O(n log n)
        messages.max(by: { $0.timestamp < $1.timestamp })
    }

    var previewText: String {
        if messageCount == 0 && lastPreview.isEmpty {
            // Genuinely empty, or saved before the summary existed. Look
            // once: a chat with messages comes out with a non-zero count and
            // never takes this path again; an empty one finds an empty,
            // already-loaded relationship and writes nothing.
            refreshListSummary()
        }
        return messageCount == 0 ? L10n.text("No messages") : lastPreview
    }

    /// Recompute the list summary from `remaining` (by default the stored
    /// messages). Pass the survivors when deleting, so a message that is
    /// about to be deleted is never read afterwards. Writes only what
    /// changed, so rows are not redrawn for nothing.
    func refreshListSummary(from remaining: [Message]? = nil) {
        let source = remaining ?? messages
        let newest = source.max(by: { $0.timestamp < $1.timestamp })
        let preview = newest.map { Self.plainPreview($0.content) } ?? ""
        if lastPreview != preview { lastPreview = preview }
        if messageCount != source.count { messageCount = source.count }
    }

    /// One line of readable text for list rows: answers are Markdown, and
    /// the sidebar used to show "**Key terms**" and "## Summary" verbatim.
    nonisolated static func plainPreview(_ markdown: String) -> String {
        var lines: [String] = []
        for rawLine in markdown.prefix(400).split(separator: "\n", omittingEmptySubsequences: true) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            // Headings, bullets, numbered lists, block quotes.
            while let first = line.first, "#>-*+ ".contains(first) {
                line.removeFirst()
            }
            if let match = line.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) {
                line.removeSubrange(match)
            }
            // Emphasis and code markers.
            line = line.replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "")
            line = line.replacingOccurrences(of: #"(?<!\w)[*_](?=\S)|(?<=\S)[*_](?!\w)"#, with: "", options: .regularExpression)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { lines.append(trimmed) }
            if lines.joined(separator: " ").count >= 100 { break }
        }
        return String(lines.joined(separator: " ").prefix(100))
    }

    /// Title for display: the stored default localizes at render time, so
    /// untitled chats follow the selected app language.
    var displayTitle: String {
        title == "New Chat" ? L10n.text("New Chat") : title
    }

    func updateTitle(from message: String) {
        title = Self.title(from: message)
    }

    /// A short title from the first message: about six words, one line.
    /// Word boundaries come from the tokenizer, not from spaces - Chinese
    /// and Japanese have none, and an 800-character question used to become
    /// an 800-character title.
    nonisolated static func title(from message: String) -> String {
        let oneLine = message
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oneLine.isEmpty else { return "New Chat" }

        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = oneLine
        var end = oneLine.startIndex
        var words = 0
        tokenizer.enumerateTokens(in: oneLine.startIndex..<oneLine.endIndex) { range, _ in
            words += 1
            end = range.upperBound
            return words < 6
        }
        var candidate = String(oneLine[oneLine.startIndex..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.isEmpty || candidate.count > 40 {
            candidate = String(oneLine.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if candidate.count < oneLine.count {
            candidate += "..."
        }
        return candidate
    }
}

// MARK: - Message

/// Deliberately `nonisolated` (like AppLanguage), and so are the two enums
/// it stores: chat search reads messages on a background ModelActor
/// (ChatSearchIndex), and under the target's main-actor default isolation
/// an unmarked model - and the Codable conformances of its enums - could
/// only be read on the main thread. @Model already makes it Sendable.
@Model
nonisolated final class Message {
    @Attribute(.unique) var id: UUID
    var role: MessageRole
    var content: String
    var timestamp: Date
    var isVoiceMessage: Bool

    /// The one attachment a message could carry before version 2. Still
    /// written (as the first entry of `attachments`), so every message, old
    /// or new, reads the same way here. Read `attachments` for all of them.
    var attachmentType: AttachmentType?
    var attachmentId: UUID?

    /// Full prompt sent to the model when it differs from the displayed text
    /// (e.g. document questions show "[Document: name]" but send the extracted
    /// text). Optional and additive, so existing chats migrate automatically.
    var hiddenContext: String?

    var conversation: Conversation?

    // Version 2. Lists are stored as JSON (see StoredJSON): the store then
    // holds one optional column per list, which every earlier store gains by
    // lightweight migration, and a field added to one of these value types
    // later needs no migration at all. Read and write them through the
    // typed properties below, never directly.

    /// `[MessageAttachment]`, nil for none and for messages saved before
    /// version 2.
    var attachmentsData: Data?

    /// `[AnswerVariant]`: every version of a regenerated answer, the shown
    /// one included. Nil while the answer has only ever had one version.
    var variantsData: Data?

    /// Which entry of the variants `content` currently shows.
    var selectedVariantIndex: Int = 0

    /// `[SourceReference]`: what the shown answer rests on.
    var sourcesData: Data?

    /// The app responder that wrote this answer itself (its stable name),
    /// nil when the language model did, and for user messages.
    var answeredBy: String?

    /// Display name of the model that generated this answer.
    var modelName: String?

    /// `GenerationStats` of the shown answer.
    var statsData: Data?

    /// What the AI should see for this message.
    var modelFacingContent: String { hiddenContext ?? content }

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        isVoiceMessage: Bool = false,
        attachmentType: AttachmentType? = nil,
        attachmentId: UUID? = nil,
        hiddenContext: String? = nil,
        attachments: [MessageAttachment] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = Date()
        self.isVoiceMessage = isVoiceMessage
        self.attachmentType = attachmentType
        self.attachmentId = attachmentId
        self.hiddenContext = hiddenContext
        if !attachments.isEmpty { self.attachments = attachments }
    }

    // MARK: Attachments

    /// Every attachment of this message, in the order they were added,
    /// however it was stored: the version 2 list, or the single
    /// `attachmentType`/`attachmentId` pair of an older message.
    ///
    /// Setting it writes the list and mirrors its first entry into the old
    /// pair, so code that still reads the pair keeps seeing an attachment.
    var attachments: [MessageAttachment] {
        get {
            let stored = StoredJSON.list(MessageAttachment.self, from: attachmentsData)
            if !stored.isEmpty { return stored }
            return MessageAttachment.legacy(
                type: attachmentType, id: attachmentId, content: content, messageId: id
            ).map { [$0] } ?? []
        }
        set {
            attachmentsData = newValue.isEmpty ? nil : StoredJSON.data(newValue)
            attachmentType = newValue.first?.type
            // The old pair only ever held an image's id: a document message
            // was stored with the type alone.
            attachmentId = newValue.first.flatMap { $0.type == .image ? $0.fileId : nil }
        }
    }

    // MARK: Answer variants

    /// Every version of this answer, oldest first, the shown one included.
    /// Empty for an answer that was never regenerated.
    var variants: [AnswerVariant] {
        get { StoredJSON.list(AnswerVariant.self, from: variantsData) }
        set { variantsData = newValue.isEmpty ? nil : StoredJSON.data(newValue) }
    }

    /// How many versions there are to flip between: at least the one shown.
    var variantCount: Int { max(variants.count, 1) }

    /// The position of the shown version, always a valid index even if the
    /// stored one is out of range.
    var shownVariantIndex: Int { min(max(selectedVariantIndex, 0), variantCount - 1) }

    /// The answer on screen as a variant: what regenerating puts aside.
    var shownVariant: AnswerVariant {
        AnswerVariant(
            text: content, date: timestamp, modelName: modelName,
            answeredBy: answeredBy, sources: sources, stats: generationStats
        )
    }

    // MARK: Sources and statistics

    /// What the shown answer rests on.
    var sources: [SourceReference] {
        get { StoredJSON.list(SourceReference.self, from: sourcesData) }
        set { sourcesData = newValue.isEmpty ? nil : StoredJSON.data(newValue) }
    }

    /// How fast and for how long the shown answer was generated.
    var generationStats: GenerationStats? {
        get { StoredJSON.value(GenerationStats.self, from: statsData) }
        set { statsData = newValue.flatMap { StoredJSON.data($0) } }
    }
}

// MARK: - Message Role

nonisolated enum MessageRole: String, Codable {
    case user
    case assistant
    case system
}

// MARK: - Attachment Type

nonisolated enum AttachmentType: String, Codable {
    case document
    case image
    case voice
}

// MARK: - Conversation Branch

/// One archived version of a conversation's tail.
///
/// Editing an earlier message and sending it again must not destroy what
/// came after it. So the edited message and everything that followed are
/// put aside here, as plain data, and the chat continues with the new
/// version. Only the tail on screen exists as `Message` rows, so search,
/// export and the model's history see exactly one line of conversation.
/// Switching a branch back in swaps the tails: the current one is archived
/// and this one becomes messages again, ids and dates as they were.
///
/// A branch belongs to the message its tail followed (`parentMessageId`,
/// nil when the tail starts the chat), not to the message that was edited:
/// that message is different in every version, the one before it is the
/// same in all of them.
@Model
nonisolated final class ConversationBranch {
    @Attribute(.unique) var id: UUID

    /// The message this tail follows; nil when it starts the conversation.
    var parentMessageId: UUID?

    /// When this tail was put aside.
    var createdAt: Date

    /// Timestamp of the tail's first message: versions are listed in the
    /// order they were first written, whichever one is on screen.
    var headTimestamp: Date

    /// How many messages `payload` must decode to. A branch that decodes to
    /// fewer is damaged and is never switched in over a healthy tail.
    var messageCount: Int

    /// One readable line of the first message, for a list of versions.
    var preview: String

    /// `[ArchivedMessage]` as JSON, oldest first.
    var payload: Data

    var conversation: Conversation?

    init(
        id: UUID = UUID(),
        parentMessageId: UUID?,
        messages: [ArchivedMessage]
    ) {
        self.id = id
        self.parentMessageId = parentMessageId
        self.createdAt = Date()
        self.headTimestamp = messages.first?.timestamp ?? Date()
        self.messageCount = messages.count
        self.preview = messages.first.map { Conversation.plainPreview($0.content) } ?? ""
        self.payload = StoredJSON.data(messages) ?? Data()
    }

    /// The archived messages, oldest first.
    var messages: [ArchivedMessage] {
        StoredJSON.list(ArchivedMessage.self, from: payload)
    }
}

// MARK: - Folder

/// Version 2 drops `isLocked` and `password`: a per-folder lock was written
/// for the first prototype and no released screen ever set either (the app's
/// lock is the Face ID lock for the whole app, AppLock).
@Model
final class Folder {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String
    ) {
        self.id = id
        self.name = name
        self.createdAt = Date()
    }
}
