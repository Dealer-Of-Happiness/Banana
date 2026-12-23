//
//  MessageDetails.swift
//  AIGoodbye
//
//  The value types a message stores as JSON since version 2 of the stored
//  data: its attachments, the versions of a regenerated answer, what an
//  answer rests on, how fast it was generated, and a whole message put
//  aside in a branch.
//
//  All `nonisolated` for the reason Message is: chat search reads messages
//  off the main thread. Every decoder here takes a missing field for its
//  default and ignores fields it does not know, so a value written by a
//  later version of the app still reads, and adding a field never needs a
//  store migration.
//

import Foundation
import os

// MARK: - Attachment

/// One file attached to a message.
nonisolated struct MessageAttachment: Codable, Hashable, Sendable, Identifiable {
    /// The stored file: an image in `ConversationManager.imagesDirectory`,
    /// or a document in DocumentIndex. Stable, so it also identifies the
    /// attachment in a list.
    var id: UUID
    /// `.image` or `.document`.
    var type: AttachmentType
    /// The name to show: a document's file name, possibly empty for a photo.
    var name: String
    /// False only for the one case where the file is not known: a document
    /// message saved before version 2 stored the document's name in its
    /// text and no id. `id` is then the message's own id, there to tell
    /// rows apart and nothing else.
    var hasFileId: Bool

    /// The id of the stored file, nil when the message never recorded one.
    var fileId: UUID? { hasFileId ? id : nil }

    init(id: UUID, type: AttachmentType, name: String = "", hasFileId: Bool = true) {
        self.id = id
        self.type = type
        self.name = name
        self.hasFileId = hasFileId
    }

    private enum CodingKeys: String, CodingKey { case id, type, name, hasFileId }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        type = try container.decode(AttachmentType.self, forKey: .type)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        hasFileId = try container.decodeIfPresent(Bool.self, forKey: .hasFileId) ?? true
    }

    /// The attachment of a message that stored it the old way: one type and,
    /// for images, one id. A voice message is not an attachment (no file
    /// was ever kept for it).
    static func legacy(type: AttachmentType?, id: UUID?, content: String, messageId: UUID) -> MessageAttachment? {
        switch type {
        case .image:
            guard let id else { return nil }
            return MessageAttachment(id: id, type: .image)
        case .document:
            let name = documentName(inLegacyContent: content) ?? ""
            if let id { return MessageAttachment(id: id, type: .document, name: name) }
            return MessageAttachment(id: messageId, type: .document, name: name, hasFileId: false)
        case .voice, .none:
            return nil
        }
    }

    /// A document question was stored as "[lease.pdf] Summarize the key
    /// terms": the name is the bracketed prefix.
    static func documentName(inLegacyContent content: String) -> String? {
        guard let prefix = content.range(of: #"^\[(.+?)\]( |$)"#, options: .regularExpression) else { return nil }
        let bracketed = content[prefix].trimmingCharacters(in: .whitespaces)
        return String(bracketed.dropFirst().dropLast())
    }
}

// MARK: - Source reference

/// One thing an answer rests on: a passage of a document, a picture, a web
/// page, a tool's result, a remembered fact, a project, an earlier chat, or
/// the app's own knowledge.
nonisolated struct SourceReference: Codable, Hashable, Sendable, Identifiable {
    nonisolated enum Kind: String, Codable, Sendable, CaseIterable {
        case document, picture, web, tool, memory, project, app
        /// An exchange from an earlier chat that the app gave the model
        /// with the question ("Use earlier chats", `ChatRecall`).
        case chat
    }

    /// Where an exact quote stands in its source. All optional: a PDF knows
    /// its page, plain text only a position.
    nonisolated struct Location: Codable, Hashable, Sendable {
        /// Page number as the document counts them, starting at 1.
        var page: Int?
        /// The heading the quote stands under.
        var section: String?
        /// Position of the quote in the document's stored text, in
        /// characters, and its length there.
        var offset: Int?
        var length: Int?

        init(page: Int? = nil, section: String? = nil, offset: Int? = nil, length: Int? = nil) {
            self.page = page
            self.section = section
            self.offset = offset
            self.length = length
        }
    }

    var id: UUID
    var kind: Kind
    /// What to call the source: a file name, a page title, a tool's name.
    var title: String
    /// The document in DocumentIndex or the Knowledge Library, if any.
    var documentId: UUID?
    /// The exact words the answer rests on, as they stand in the source.
    var quote: String?
    var quoteLocation: Location?
    var url: URL?
    /// For a document: where the passage the model was given stands in
    /// the document's text (`DocumentIndex.fullText`), whether or not the
    /// answer quotes it (see `DocumentCitations`). Nil for a quote the app
    /// found outside any passage, and in answers saved before 4.0.
    var passage: Location?
    /// For an earlier chat: the chat, so that its chip can open it. The
    /// chat may have been deleted since.
    var conversationId: UUID?

    init(
        id: UUID = UUID(),
        kind: Kind,
        title: String,
        documentId: UUID? = nil,
        quote: String? = nil,
        quoteLocation: Location? = nil,
        url: URL? = nil,
        passage: Location? = nil,
        conversationId: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.documentId = documentId
        self.quote = quote
        self.quoteLocation = quoteLocation
        self.url = url
        self.passage = passage
        self.conversationId = conversationId
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, documentId, quote, quoteLocation, url, passage, conversationId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try container.decode(Kind.self, forKey: .kind)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        documentId = try container.decodeIfPresent(UUID.self, forKey: .documentId)
        quote = try container.decodeIfPresent(String.self, forKey: .quote)
        quoteLocation = try container.decodeIfPresent(Location.self, forKey: .quoteLocation)
        url = try container.decodeIfPresent(URL.self, forKey: .url)
        passage = try container.decodeIfPresent(Location.self, forKey: .passage)
        conversationId = try container.decodeIfPresent(UUID.self, forKey: .conversationId)
    }
}

// MARK: - Generation statistics

/// How an answer was generated: for how long and how fast. The language
/// model reports tokens; an engine that cannot (Apple Intelligence) is
/// measured in characters.
nonisolated struct GenerationStats: Codable, Hashable, Sendable {
    nonisolated enum Unit: String, Codable, Sendable {
        case tokens, characters
    }

    /// Seconds from the first token to the last.
    var duration: TimeInterval
    /// Tokens or characters per second, as `unit` says.
    var rate: Double
    var unit: Unit
    /// How many tokens or characters were generated, when known.
    var count: Int?
    /// Seconds from sending the question to the first word of the answer,
    /// when the send path measured it. Optional and additive (feat/chat-ui):
    /// the message details sheet shows it when it is there.
    var secondsToFirstWord: TimeInterval?

    init(
        duration: TimeInterval, rate: Double, unit: Unit, count: Int? = nil, secondsToFirstWord: TimeInterval? = nil
    ) {
        self.duration = duration
        self.rate = rate
        self.unit = unit
        self.count = count
        self.secondsToFirstWord = secondsToFirstWord
    }

    var tokensPerSecond: Double? { unit == .tokens ? rate : nil }
    var charactersPerSecond: Double? { unit == .characters ? rate : nil }
}

// MARK: - Answer variant

/// One version of an answer. Regenerating keeps the earlier versions, and
/// each carries what belongs to it alone, so flipping back to a version
/// brings back its sources and its model, not those of the newest one.
nonisolated struct AnswerVariant: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var text: String
    /// When this version was generated.
    var date: Date
    var modelName: String?
    var answeredBy: String?
    var sources: [SourceReference]
    var stats: GenerationStats?

    init(
        id: UUID = UUID(),
        text: String,
        date: Date = Date(),
        modelName: String? = nil,
        answeredBy: String? = nil,
        sources: [SourceReference] = [],
        stats: GenerationStats? = nil
    ) {
        self.id = id
        self.text = text
        self.date = date
        self.modelName = modelName
        self.answeredBy = answeredBy
        self.sources = sources
        self.stats = stats
    }

    private enum CodingKeys: String, CodingKey { case id, text, date, modelName, answeredBy, sources, stats }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decode(String.self, forKey: .text)
        date = try container.decodeIfPresent(Date.self, forKey: .date) ?? Date(timeIntervalSinceReferenceDate: 0)
        modelName = try container.decodeIfPresent(String.self, forKey: .modelName)
        answeredBy = try container.decodeIfPresent(String.self, forKey: .answeredBy)
        sources = try container.decodeIfPresent(StoredJSON.Lossy<SourceReference>.self, forKey: .sources)?.elements ?? []
        // Statistics are decoration: a version must not be lost over them.
        stats = try? container.decodeIfPresent(GenerationStats.self, forKey: .stats)
    }
}

// MARK: - Archived message

/// A message put aside in a ConversationBranch: every stored field of
/// `Message`, so switching the branch back in recreates the message exactly.
///
/// The role and attachment type are kept as their raw strings and the
/// version 2 lists as the stored JSON itself, not decoded and encoded
/// again: a branch archived by a later version of the app, with a role or a
/// list entry this version does not know, still comes back unchanged.
nonisolated struct ArchivedMessage: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var role: String
    var content: String
    var timestamp: Date
    var isVoiceMessage: Bool
    var attachmentType: String?
    var attachmentId: UUID?
    var hiddenContext: String?
    var attachmentsData: Data?
    var variantsData: Data?
    var selectedVariantIndex: Int
    var sourcesData: Data?
    var answeredBy: String?
    var modelName: String?
    var statsData: Data?

    init(_ message: Message) {
        id = message.id
        role = message.role.rawValue
        content = message.content
        timestamp = message.timestamp
        isVoiceMessage = message.isVoiceMessage
        attachmentType = message.attachmentType?.rawValue
        attachmentId = message.attachmentId
        hiddenContext = message.hiddenContext
        attachmentsData = message.attachmentsData
        variantsData = message.variantsData
        selectedVariantIndex = message.selectedVariantIndex
        sourcesData = message.sourcesData
        answeredBy = message.answeredBy
        modelName = message.modelName
        statsData = message.statsData
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, content, timestamp, isVoiceMessage, attachmentType, attachmentId, hiddenContext
        case attachmentsData, variantsData, selectedVariantIndex, sourcesData, answeredBy, modelName, statsData
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        role = try container.decode(String.self, forKey: .role)
        content = try container.decode(String.self, forKey: .content)
        timestamp = try container.decode(Date.self, forKey: .timestamp)
        isVoiceMessage = try container.decodeIfPresent(Bool.self, forKey: .isVoiceMessage) ?? false
        attachmentType = try container.decodeIfPresent(String.self, forKey: .attachmentType)
        attachmentId = try container.decodeIfPresent(UUID.self, forKey: .attachmentId)
        hiddenContext = try container.decodeIfPresent(String.self, forKey: .hiddenContext)
        attachmentsData = try container.decodeIfPresent(Data.self, forKey: .attachmentsData)
        variantsData = try container.decodeIfPresent(Data.self, forKey: .variantsData)
        selectedVariantIndex = try container.decodeIfPresent(Int.self, forKey: .selectedVariantIndex) ?? 0
        sourcesData = try container.decodeIfPresent(Data.self, forKey: .sourcesData)
        answeredBy = try container.decodeIfPresent(String.self, forKey: .answeredBy)
        modelName = try container.decodeIfPresent(String.self, forKey: .modelName)
        statsData = try container.decodeIfPresent(Data.self, forKey: .statsData)
    }

    var messageRole: MessageRole { MessageRole(rawValue: role) ?? .assistant }

    /// Every attachment, read the way `Message.attachments` reads them.
    var attachments: [MessageAttachment] {
        let stored = StoredJSON.list(MessageAttachment.self, from: attachmentsData)
        if !stored.isEmpty { return stored }
        return MessageAttachment.legacy(
            type: attachmentType.flatMap(AttachmentType.init(rawValue:)),
            id: attachmentId, content: content, messageId: id
        ).map { [$0] } ?? []
    }

    /// The message again, as it was: same id, same date, same everything.
    func makeMessage() -> Message {
        let message = Message(
            id: id,
            role: messageRole,
            content: content,
            isVoiceMessage: isVoiceMessage,
            attachmentType: attachmentType.flatMap(AttachmentType.init(rawValue:)),
            attachmentId: attachmentId,
            hiddenContext: hiddenContext
        )
        message.timestamp = timestamp
        message.attachmentsData = attachmentsData
        message.variantsData = variantsData
        message.selectedVariantIndex = selectedVariantIndex
        message.sourcesData = sourcesData
        message.answeredBy = answeredBy
        message.modelName = modelName
        message.statsData = statsData
        return message
    }
}

// MARK: - Stored JSON

/// Encoding and decoding of the JSON columns. A value that cannot be read
/// is logged and reads as empty: one damaged entry must never take the
/// message, or the app, down with it.
nonisolated enum StoredJSON {
    private static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "StoredJSON")

    /// A list that keeps every entry it can decode and skips the others,
    /// instead of failing as a whole over one of them.
    nonisolated struct Lossy<Element: Decodable>: Decodable {
        var elements: [Element] = []

        init(from decoder: Decoder) throws {
            var container = try decoder.unkeyedContainer()
            while !container.isAtEnd {
                do {
                    elements.append(try container.decode(Element.self))
                } catch {
                    StoredJSON.log.error("Skipped an unreadable \(String(describing: Element.self), privacy: .public): \(String(describing: error), privacy: .public)")
                    // Step over the entry that failed: a null is consumed
                    // as such, and decoding nothing from anything else
                    // always succeeds and moves to the next entry.
                    if (try? container.decodeNil()) == true { continue }
                    _ = try container.decode(Skipped.self)
                }
            }
        }
    }

    private nonisolated struct Skipped: Decodable {
        init(from decoder: Decoder) throws {}
    }

    static func data<Value: Encodable>(_ value: Value) -> Data? {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            log.error("Could not encode \(String(describing: Value.self), privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    static func list<Element: Decodable>(_ type: Element.Type, from data: Data?) -> [Element] {
        guard let data, !data.isEmpty else { return [] }
        do {
            return try JSONDecoder().decode(Lossy<Element>.self, from: data).elements
        } catch {
            log.error("Could not decode a list of \(String(describing: Element.self), privacy: .public): \(String(describing: error), privacy: .public)")
            return []
        }
    }

    static func value<Value: Decodable>(_ type: Value.Type, from data: Data?) -> Value? {
        guard let data, !data.isEmpty else { return nil }
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            log.error("Could not decode \(String(describing: Value.self), privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
