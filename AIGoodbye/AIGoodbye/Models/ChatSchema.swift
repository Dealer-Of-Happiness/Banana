//
//  ChatSchema.swift
//  AIGoodbye
//
//  Every shape the conversation store has had in a released version, and
//  the plan that takes any of them to the current one.
//
//  Until 4.0 the store was unversioned: each release opened it with the
//  models of the day and SwiftData inferred the change. That worked while
//  every change was one added optional property. The plan below names the
//  three shapes that shipped, so a store last opened by any of them is
//  recognised by its exact contents and migrated in known steps.
//
//  The classes in ChatSchemaV1, V1_1 and V1_2 are FROZEN. They are copies
//  of the models as they were released, kept only so SwiftData can
//  recognise a store written by them. Changing one of them, even adding a
//  default, changes what it recognises, and every user still on that
//  version would then fail to migrate (the migration tests open a store
//  written by the real 3.6.17 to catch exactly that). Only stored
//  properties matter here, so the methods of the originals are left out.
//

import Foundation
import SwiftData

// MARK: - 1.0.0: the first release

/// Shipped from 1.0 until 3.0.
nonisolated enum ChatSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Conversation.self, Message.self, Folder.self, Document.self, AnalyzedImage.self]
    }

    @Model
    nonisolated final class Conversation {
        @Attribute(.unique) var id: UUID
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var folderId: UUID?

        @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
        var messages: [Message] = []

        var attachedDocumentIds: [UUID] = []
        var attachedImageIds: [UUID] = []

        init(id: UUID = UUID(), title: String = "New Chat", folderId: UUID? = nil) {
            self.id = id
            self.title = title
            self.createdAt = Date()
            self.updatedAt = Date()
            self.folderId = folderId
        }
    }

    @Model
    nonisolated final class Message {
        @Attribute(.unique) var id: UUID
        var role: MessageRole
        var content: String
        var timestamp: Date
        var isVoiceMessage: Bool
        var attachmentType: AttachmentType?
        var attachmentId: UUID?

        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            role: MessageRole,
            content: String,
            isVoiceMessage: Bool = false,
            attachmentType: AttachmentType? = nil,
            attachmentId: UUID? = nil
        ) {
            self.id = id
            self.role = role
            self.content = content
            self.timestamp = Date()
            self.isVoiceMessage = isVoiceMessage
            self.attachmentType = attachmentType
            self.attachmentId = attachmentId
        }
    }

    /// `isLocked` and `password` were never set by a released screen.
    @Model
    nonisolated final class Folder {
        @Attribute(.unique) var id: UUID
        var name: String
        var createdAt: Date
        var isLocked: Bool
        var password: String?

        init(id: UUID = UUID(), name: String, isLocked: Bool = false, password: String? = nil) {
            self.id = id
            self.name = name
            self.createdAt = Date()
            self.isLocked = isLocked
            self.password = password
        }
    }

    /// Declared in every release up to 3.6.17 and never created by any:
    /// documents live in DocumentIndex.
    @Model
    nonisolated final class Document {
        @Attribute(.unique) var id: UUID
        var name: String
        var type: DocumentType
        var size: Int
        var addedAt: Date
        var chunks: [String] = []

        init(id: UUID = UUID(), name: String, type: DocumentType, size: Int) {
            self.id = id
            self.name = name
            self.type = type
            self.size = size
            self.addedAt = Date()
        }
    }

    nonisolated enum DocumentType: String, Codable {
        case pdf
        case docx
        case txt
        case md
    }

    /// Declared and never created, like Document.
    @Model
    nonisolated final class AnalyzedImage {
        @Attribute(.unique) var id: UUID
        var imagePath: String
        var analysisResult: String?
        var addedAt: Date

        init(id: UUID = UUID(), imagePath: String) {
            self.id = id
            self.imagePath = imagePath
            self.addedAt = Date()
        }
    }
}

// MARK: - 1.1.0: a message's hidden context

/// Shipped with 3.0: `Message.hiddenContext`.
nonisolated enum ChatSchemaV1_1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 1, 0) }

    static var models: [any PersistentModel.Type] {
        [Conversation.self, Message.self, ChatSchemaV1.Folder.self, ChatSchemaV1.Document.self,
         ChatSchemaV1.AnalyzedImage.self]
    }

    @Model
    nonisolated final class Conversation {
        @Attribute(.unique) var id: UUID
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var folderId: UUID?

        @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
        var messages: [Message] = []

        var attachedDocumentIds: [UUID] = []
        var attachedImageIds: [UUID] = []

        init(id: UUID = UUID(), title: String = "New Chat", folderId: UUID? = nil) {
            self.id = id
            self.title = title
            self.createdAt = Date()
            self.updatedAt = Date()
            self.folderId = folderId
        }
    }

    @Model
    nonisolated final class Message {
        @Attribute(.unique) var id: UUID
        var role: MessageRole
        var content: String
        var timestamp: Date
        var isVoiceMessage: Bool
        var attachmentType: AttachmentType?
        var attachmentId: UUID?
        var hiddenContext: String?

        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            role: MessageRole,
            content: String,
            isVoiceMessage: Bool = false,
            attachmentType: AttachmentType? = nil,
            attachmentId: UUID? = nil,
            hiddenContext: String? = nil
        ) {
            self.id = id
            self.role = role
            self.content = content
            self.timestamp = Date()
            self.isVoiceMessage = isVoiceMessage
            self.attachmentType = attachmentType
            self.attachmentId = attachmentId
            self.hiddenContext = hiddenContext
        }
    }
}

// MARK: - 1.2.0: the list summary

/// Shipped from 3.5 (build 21) to 3.6.17: `Conversation.lastPreview` and
/// `messageCount`.
nonisolated enum ChatSchemaV1_2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 2, 0) }

    static var models: [any PersistentModel.Type] {
        [Conversation.self, Message.self, ChatSchemaV1.Folder.self, ChatSchemaV1.Document.self,
         ChatSchemaV1.AnalyzedImage.self]
    }

    @Model
    nonisolated final class Conversation {
        @Attribute(.unique) var id: UUID
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var folderId: UUID?

        @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
        var messages: [Message] = []

        var attachedDocumentIds: [UUID] = []
        var attachedImageIds: [UUID] = []

        var lastPreview: String = ""
        var messageCount: Int = 0

        init(id: UUID = UUID(), title: String = "New Chat", folderId: UUID? = nil) {
            self.id = id
            self.title = title
            self.createdAt = Date()
            self.updatedAt = Date()
            self.folderId = folderId
        }
    }

    @Model
    nonisolated final class Message {
        @Attribute(.unique) var id: UUID
        var role: MessageRole
        var content: String
        var timestamp: Date
        var isVoiceMessage: Bool
        var attachmentType: AttachmentType?
        var attachmentId: UUID?
        var hiddenContext: String?

        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            role: MessageRole,
            content: String,
            isVoiceMessage: Bool = false,
            attachmentType: AttachmentType? = nil,
            attachmentId: UUID? = nil,
            hiddenContext: String? = nil
        ) {
            self.id = id
            self.role = role
            self.content = content
            self.timestamp = Date()
            self.isVoiceMessage = isVoiceMessage
            self.attachmentType = attachmentType
            self.attachmentId = attachmentId
            self.hiddenContext = hiddenContext
        }
    }
}

// MARK: - 2.0.0: the current models

/// 4.0: several attachments per message, answer variants, branches,
/// sources, who answered, statistics, incognito chats; without the folder
/// lock fields and the two models nothing ever created. The classes are the
/// live ones in Conversation.swift.
nonisolated enum ChatSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Conversation.self, Message.self, Folder.self, ConversationBranch.self]
    }
}

// MARK: - Migration plan

/// Every step is lightweight: each version only adds columns that are
/// optional or have a default, and version 2 also adds one table and drops
/// two unused columns and two tables nothing ever wrote to. No row is
/// rewritten, so there is nothing a step could get wrong halfway; messages
/// saved the old way are read as they are (`Message.attachments`).
nonisolated enum ChatMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [ChatSchemaV1.self, ChatSchemaV1_1.self, ChatSchemaV1_2.self, ChatSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: ChatSchemaV1.self, toVersion: ChatSchemaV1_1.self),
            .lightweight(fromVersion: ChatSchemaV1_1.self, toVersion: ChatSchemaV1_2.self),
            .lightweight(fromVersion: ChatSchemaV1_2.self, toVersion: ChatSchemaV2.self)
        ]
    }
}
