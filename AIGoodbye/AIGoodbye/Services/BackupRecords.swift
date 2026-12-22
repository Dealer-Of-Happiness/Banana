//
//  BackupRecords.swift
//  AIGoodbye
//
//  What a backup and iCloud sync carry of each thing the user created: one
//  plain record per conversation, project, fact, persona and library
//  document. A record holds every stored field, so writing it back
//  recreates the item exactly, ids and dates as they were.
//
//  Also here: the fingerprint that tells whether two records say the same
//  thing, and the rule for joining two versions of one conversation
//  without losing a message from either.
//
//  All plain data and `nonisolated`: records are encoded, sealed and
//  compared off the main thread.
//

import Foundation
import CryptoKit

// MARK: - Conversation

/// An archived branch of a conversation (ConversationBranch).
nonisolated struct BranchRecord: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var parentMessageId: UUID?
    var createdAt: Date
    var headTimestamp: Date
    var messages: [ArchivedMessage]
}

/// A whole conversation: its messages on screen (with their variants,
/// attachments and sources, as ArchivedMessage keeps them) and its
/// archived branches.
nonisolated struct ConversationRecord: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var folderId: UUID?
    var isIncognito: Bool
    var attachedDocumentIds: [UUID]
    var attachedImageIds: [UUID]
    /// Oldest first.
    var messages: [ArchivedMessage]
    var branches: [BranchRecord]
    /// What was typed and not sent. In a backup only: a draft belongs to
    /// the device it is being typed on, so sync leaves it out.
    var draft: String?

    init(
        id: UUID, title: String, createdAt: Date, updatedAt: Date, folderId: UUID? = nil,
        isIncognito: Bool = false, attachedDocumentIds: [UUID] = [], attachedImageIds: [UUID] = [],
        messages: [ArchivedMessage] = [], branches: [BranchRecord] = [], draft: String? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.folderId = folderId
        self.isIncognito = isIncognito
        self.attachedDocumentIds = attachedDocumentIds
        self.attachedImageIds = attachedImageIds
        self.messages = messages
        self.branches = branches
        self.draft = draft
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, folderId, isIncognito, attachedDocumentIds, attachedImageIds
        case messages, branches, draft
    }

    /// A field this version does not find gets its default, so a record
    /// written before the field existed still reads.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "New Chat"
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        folderId = try container.decodeIfPresent(UUID.self, forKey: .folderId)
        isIncognito = try container.decodeIfPresent(Bool.self, forKey: .isIncognito) ?? false
        attachedDocumentIds = try container.decodeIfPresent([UUID].self, forKey: .attachedDocumentIds) ?? []
        attachedImageIds = try container.decodeIfPresent([UUID].self, forKey: .attachedImageIds) ?? []
        messages = try container.decodeIfPresent([ArchivedMessage].self, forKey: .messages) ?? []
        branches = try container.decodeIfPresent([BranchRecord].self, forKey: .branches) ?? []
        draft = try container.decodeIfPresent(String.self, forKey: .draft)
    }

    /// The same conversation in one fixed order (messages by time, branches
    /// by id) and without the draft: what is compared and synced.
    var canonical: ConversationRecord {
        var copy = self
        copy.messages = Self.ordered(messages)
        copy.branches = branches.sorted { $0.id.uuidString < $1.id.uuidString }
        copy.draft = nil
        return copy
    }

    /// The order `Conversation.orderedMessages` shows them in.
    static func ordered(_ messages: [ArchivedMessage]) -> [ArchivedMessage] {
        messages.sorted {
            $0.timestamp == $1.timestamp ? $0.id.uuidString < $1.id.uuidString : $0.timestamp < $1.timestamp
        }
    }

    /// Every message, on screen and in branches.
    var allMessages: [ArchivedMessage] {
        messages + branches.flatMap(\.messages)
    }

    /// The stored pictures this conversation needs.
    var pictureIds: Set<UUID> {
        var ids = Set(attachedImageIds)
        for attachment in allMessages.flatMap(\.attachments) where attachment.type == .image {
            if let id = attachment.fileId { ids.insert(id) }
        }
        return ids
    }

    /// The stored documents this conversation needs.
    var documentIds: Set<UUID> {
        var ids = Set(attachedDocumentIds)
        for attachment in allMessages.flatMap(\.attachments) where attachment.type == .document {
            if let id = attachment.fileId { ids.insert(id) }
        }
        return ids
    }

    /// An untitled chat nothing was ever said in: not worth carrying.
    var isBlank: Bool {
        messages.isEmpty && branches.isEmpty && title == "New Chat"
    }
}

// MARK: - Project

/// A document of a project, as ProjectDocument keeps it.
nonisolated struct ProjectDocumentRecord: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var addedAt: Date
    var characterCount: Int
    var ownsText: Bool
}

/// A folder and what makes it a project.
nonisolated struct ProjectRecord: Codable, Hashable, Sendable, Identifiable {
    /// The folder's id.
    var id: UUID
    var name: String
    var createdAt: Date
    var instructions: String
    var documents: [ProjectDocumentRecord]
    var defaultPersonaId: UUID?
    /// When the project's settings last changed.
    var updatedAt: Date

    /// Without what the stores set themselves when a record is written
    /// back (when a document was attached, who owns its text, when the
    /// settings were saved): two devices holding the same project must get
    /// the same fingerprint.
    var canonical: ProjectRecord {
        var copy = self
        copy.updatedAt = Date(timeIntervalSinceReferenceDate: 0)
        copy.documents = documents.map {
            ProjectDocumentRecord(
                id: $0.id, name: $0.name, addedAt: Date(timeIntervalSinceReferenceDate: 0),
                characterCount: $0.characterCount, ownsText: false)
        }
        return copy
    }
}

// MARK: - Persona, library

nonisolated struct PersonaRecord: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var instructions: String
    var symbol: String
}

nonisolated struct LibraryRecord: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var addedAt: Date
    var characterCount: Int
    var isEnabled: Bool

    /// Without the date the library sets itself when a document is adopted.
    var canonical: LibraryRecord {
        var copy = self
        copy.addedAt = Date(timeIntervalSinceReferenceDate: 0)
        return copy
    }
}

extension MemoryFact {
    /// Without `lastUsedAt`, which changes every time a prompt carries the
    /// fact: using a fact is not editing it.
    nonisolated var canonical: MemoryFact {
        var copy = self
        copy.lastUsedAt = nil
        return copy
    }
}

// MARK: - Settings

/// One stored setting. Exactly one of the fields is set.
nonisolated struct SettingValue: Codable, Equatable, Sendable {
    var bool: Bool?
    var int: Int?
    var double: Double?
    var string: String?
    var data: Data?
}

/// The settings a backup carries: how the app is set up, never which
/// models are downloaded, whether the lock is on, or anything else that
/// belongs to one device.
nonisolated struct SettingsRecord: Codable, Equatable, Sendable {
    var values: [String: SettingValue] = [:]
    /// The recorder's word list (names and terms to recognise).
    var wordList: [String] = []

    nonisolated enum Kind: Sendable { case bool, int, double, string, data }

    /// Every key that is backed up, with how it is stored.
    static let keys: [(key: String, kind: Kind)] = [
        ("ai_temperature", .double),
        ("ai_context_window", .int),
        ("haptic_feedback", .bool),
        ("app_language", .string),
        ("wifi_only_downloads", .bool),
        ("speech_rate", .double),
        ("listening_sounds", .bool),
        ("memory_enabled", .bool),
        ("persona_selected", .string),
        ("recordings_keep_audio", .bool),
        ("online_lookup_enabled", .bool),
        ("voice.keepListening", .bool),
        ("describe.continuous", .bool),
        ("describe.mode", .string),
        ("translate.mine", .string),
        ("translate.theirs", .string),
        (customModelsKey, .data)
    ]

    /// The models the user added by name (CustomModelRegistry). The list,
    /// not the files: models are downloaded again where they are wanted.
    static let customModelsKey = "customModelSpecs"
    static let wordListKey = "recordings_custom_vocabulary"

    static func read(from defaults: UserDefaults) -> SettingsRecord {
        var record = SettingsRecord()
        for (key, kind) in keys {
            guard let stored = defaults.object(forKey: key) else { continue }
            switch kind {
            case .bool: if let value = stored as? Bool { record.values[key] = SettingValue(bool: value) }
            case .int: if let value = stored as? Int { record.values[key] = SettingValue(int: value) }
            case .double: if let value = stored as? Double { record.values[key] = SettingValue(double: value) }
            case .string: if let value = stored as? String { record.values[key] = SettingValue(string: value) }
            case .data: if let value = stored as? Data { record.values[key] = SettingValue(data: value) }
            }
        }
        record.wordList = defaults.stringArray(forKey: wordListKey) ?? []
        return record
    }

    /// Write the settings this version knows; a key it does not know (from
    /// a later version's backup) is left alone, as is a value of the wrong
    /// kind.
    func write(to defaults: UserDefaults) {
        for (key, kind) in Self.keys {
            guard let value = values[key] else {
                defaults.removeObject(forKey: key)
                continue
            }
            switch kind {
            case .bool: if let bool = value.bool { defaults.set(bool, forKey: key) }
            case .int: if let int = value.int { defaults.set(int, forKey: key) }
            case .double: if let double = value.double { defaults.set(double, forKey: key) }
            case .string: if let string = value.string { defaults.set(string, forKey: key) }
            case .data: if let data = value.data { defaults.set(data, forKey: key) }
            }
        }
        defaults.set(wordList, forKey: Self.wordListKey)
    }
}

// MARK: - Fingerprints

nonisolated enum RecordDigest {
    /// A fingerprint of a record: the same for the same contents, whatever
    /// order its fields were written in. Always worked out on this device,
    /// from the record itself, never taken from a file: two devices then
    /// never disagree over how a number was written down.
    static func fingerprint<Value: Encodable>(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(value)) ?? Data()
        return hex(SHA256.hash(data: data))
    }

    static func hex<Bytes: Sequence>(_ bytes: Bytes) -> String where Bytes.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// An id worked out from text: two devices that join the same two
    /// versions of a conversation must give the branch they create the
    /// same id, or each would see the other's as new.
    static func uuid(from text: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data(text.utf8)))
        return UUID(uuid: (
            digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]
        ))
    }
}

// MARK: - Joining two versions of a conversation

/// Joins two versions of one conversation that were changed apart (on two
/// devices, or on this device and in a backup).
///
/// The newer version wins: its title, its folder, its messages on screen.
/// Nothing of the other is dropped:
/// - where the other only goes on from where the winner stops, its extra
///   messages are appended;
/// - where both went on differently from a common start, the other's
///   continuation is kept as an archived branch at the point they parted,
///   the same kind "edit and send again" creates;
/// - an answer regenerated on both sides keeps all versions of it;
/// - the other's archived branches are kept.
///
/// The result does not depend on which side is called `a`: both devices
/// arrive at the same conversation.
nonisolated enum ConversationMerge {

    static func merge(_ a: ConversationRecord, _ b: ConversationRecord) -> ConversationRecord {
        let first = a.canonical
        let second = b.canonical
        guard first != second else { return first }
        let (winner, loser) = ordered(first, second)

        var result = winner
        result.createdAt = min(winner.createdAt, loser.createdAt)
        result.updatedAt = max(winner.updatedAt, loser.updatedAt)

        // Messages both have: keep every version of an answer.
        let loserMessages = Dictionary(loser.messages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        result.messages = winner.messages.map { message in
            guard let other = loserMessages[message.id], other != message else { return message }
            return merged(message, with: other)
        }

        var known = Set(result.allMessages.map(\.id))

        // Where the two lines part.
        var common = 0
        while common < winner.messages.count, common < loser.messages.count,
              winner.messages[common].id == loser.messages[common].id {
            common += 1
        }
        let winnerTail = winner.messages[common...]
        let loserTail = loser.messages[common...].filter { !known.contains($0.id) }
        if !loserTail.isEmpty {
            if winnerTail.isEmpty {
                // The winner simply stops earlier: the other's messages
                // continue the same conversation.
                result.messages += loserTail
            } else {
                let parent = common > 0 ? winner.messages[common - 1].id : nil
                let seed = "branch:" + (parent?.uuidString ?? "start") + ":" + loserTail.map(\.id.uuidString).joined(separator: ",")
                result.branches.append(BranchRecord(
                    id: RecordDigest.uuid(from: seed),
                    parentMessageId: parent,
                    createdAt: loser.updatedAt,
                    headTimestamp: loserTail[0].timestamp,
                    messages: loserTail
                ))
            }
            known.formUnion(loserTail.map(\.id))
        }

        // The other's archived branches, unless the winner already holds
        // their messages (it switched that branch in, for instance).
        let branchIds = Set(result.branches.map(\.id))
        for branch in loser.branches where !branchIds.contains(branch.id) {
            guard branch.messages.contains(where: { !known.contains($0.id) }) else { continue }
            result.branches.append(branch)
            known.formUnion(branch.messages.map(\.id))
        }

        result.attachedImageIds = union(winner.attachedImageIds, loser.attachedImageIds)
        result.attachedDocumentIds = union(winner.attachedDocumentIds, loser.attachedDocumentIds)
        return result.canonical
    }

    /// The newer of two versions first. Equal dates are settled by the
    /// fingerprints, so that both devices pick the same one.
    static func ordered(
        _ a: ConversationRecord, _ b: ConversationRecord
    ) -> (winner: ConversationRecord, loser: ConversationRecord) {
        if a.updatedAt != b.updatedAt {
            return a.updatedAt > b.updatedAt ? (a, b) : (b, a)
        }
        return RecordDigest.fingerprint(a) >= RecordDigest.fingerprint(b) ? (a, b) : (b, a)
    }

    private static func union(_ first: [UUID], _ second: [UUID]) -> [UUID] {
        var seen = Set(first)
        return first + second.filter { seen.insert($0).inserted }
    }

    /// One message that differs between the two versions: the winner's, with
    /// the other's versions of the answer kept beside its own.
    static func merged(_ winner: ArchivedMessage, with loser: ArchivedMessage) -> ArchivedMessage {
        let winnerVariants = StoredJSON.list(AnswerVariant.self, from: winner.variantsData)
        let loserVariants = StoredJSON.list(AnswerVariant.self, from: loser.variantsData)
        if winnerVariants.isEmpty && loserVariants.isEmpty {
            // Same words, different details: the winner's stand. Different
            // words are only ever two answers; what the user wrote has one
            // version per message.
            guard winner.content != loser.content, winner.messageRole == .assistant else { return winner }
        }
        let shownByWinner = winnerVariants.isEmpty
            ? variant(of: winner)
            : winnerVariants[min(max(winner.selectedVariantIndex, 0), winnerVariants.count - 1)]
        var all = winnerVariants.isEmpty ? [shownByWinner] : winnerVariants
        for candidate in loserVariants.isEmpty ? [variant(of: loser)] : loserVariants {
            // The first version of an answer gets its id on the device that
            // regenerates it, so the same text can arrive under two ids.
            let present = all.contains { $0.id == candidate.id || ($0.text == candidate.text && $0.date == candidate.date) }
            if !present { all.append(candidate) }
        }
        all.sort { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }

        var result = winner
        // Written again only when a version was added: the stored bytes of
        // an unchanged list must stay as they are, or the same answer
        // would look edited every time it is compared.
        if all.count > 1, all != winnerVariants {
            // With the keys in a fixed order: two devices that join the
            // same two versions must write the same bytes, or each would
            // take the other's result for yet another change.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            // If the list could not be written, the winner stays as it is:
            // better one side's versions than a damaged list.
            if let data = try? encoder.encode(all) {
                result.variantsData = data
                result.selectedVariantIndex = all.firstIndex {
                    $0.id == shownByWinner.id || ($0.text == shownByWinner.text && $0.date == shownByWinner.date)
                } ?? 0
            }
        }
        return result
    }

    /// A message never regenerated, as the one version it has. The id comes
    /// from the message and its text, so both devices give it the same one.
    private static func variant(of message: ArchivedMessage) -> AnswerVariant {
        AnswerVariant(
            id: RecordDigest.uuid(from: "variant:" + message.id.uuidString + ":" + message.content),
            text: message.content,
            date: message.timestamp,
            modelName: message.modelName,
            answeredBy: message.answeredBy,
            sources: StoredJSON.list(SourceReference.self, from: message.sourcesData),
            stats: StoredJSON.value(GenerationStats.self, from: message.statsData)
        )
    }
}
