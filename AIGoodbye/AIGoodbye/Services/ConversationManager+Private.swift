//
//  ConversationManager+Private.swift
//  AIGoodbye
//
//  Where a private chat is kept: in a second store that exists in memory
//  only, never in the store on disk.
//
//  A private chat used to be an ordinary row of the store with a flag,
//  deleted when the chat was left. Its rows were gone then, but its text
//  was not: SQLite had written it to the store's write-ahead log
//  ("default.store-wal"), and it stayed there after the chat was left and
//  after the app was quit, until some other connection checkpointed the
//  store (found with the Mac build: the secret word of a private chat was
//  still in the file, 4.2 MB of log, after quitting). Deleting harder was
//  one way out: delete, save, and a truncating checkpoint through a second
//  connection. It still leaves the text on disk for as long as the chat is
//  open, so in a backup made in that time and after a crash, and it rests
//  on how SQLite and Core Data treat freed pages.
//
//  So the text is not written in the first place. The store in memory has
//  the same schema, and a `Conversation` in it is the same class with the
//  same relationships, which is why everything else (sending, attachments,
//  editing, versions of an answer) works on it unchanged: each object is
//  saved and deleted through the context it belongs to (`context(of:)`).
//  "Keep this chat" writes the chat to the store on disk for the first
//  time (`keepPrivateConversation`).
//
//  What a private chat still puts on disk are the files attached to it (a
//  picture, a document's text and name), because the pieces that read them
//  read files. They are deleted with the chat; their ids are noted in
//  UserDefaults so that a launch after a crash deletes them too
//  (`removePrivateLeftovers`). The note holds ids and nothing else.
//

import Foundation
import SwiftData
import Combine
import SQLite3
import os

extension ConversationManager {

    // MARK: - Which store

    /// The store a new conversation is created in: the one in memory for a
    /// private chat. Only when that store cannot be opened is a private
    /// chat written to disk like any other (and scrubbed out of the store
    /// when it is deleted): better than refusing to chat.
    func context(forNew conversation: Conversation) -> ModelContext? {
        guard conversation.isIncognito else { return modelContext }
        return openPrivateStore() ?? modelContext
    }

    /// The store an existing conversation is in.
    func context(of conversation: Conversation) -> ModelContext? {
        conversation.modelContext ?? modelContext
    }

    /// Whether a conversation is in the store in memory, and so nowhere on
    /// disk.
    func isInPrivateStore(_ conversation: Conversation) -> Bool {
        guard let privateContext, let own = conversation.modelContext else { return false }
        return own === privateContext
    }

    private func openPrivateStore() -> ModelContext? {
        if let privateContext { return privateContext }
        guard !privateStoreUnavailable else { return nil }
        let schema = Schema(versionedSchema: ChatSchemaV2.self)
        // `cloudKitDatabase: .none` for the reason given in `initialize`.
        let configuration = ModelConfiguration(
            "PrivateChats", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            privateContainer = container
            privateContext = container.mainContext
        } catch {
            Self.log.fault("The store for private chats could not be opened: \(String(describing: error), privacy: .public)")
        }
        return privateContext
    }

    // MARK: - Keeping a private chat

    /// Writes a private chat to the store on disk, as an ordinary chat:
    /// the conversation, its messages and its earlier versions, each with
    /// the id and the dates it had. Returns the conversation in the store
    /// on disk; the one passed in is deleted from the store in memory and
    /// must not be used again.
    ///
    /// When the store on disk refuses, nothing changes and the chat stays
    /// private (the user is told, `lastIssue`).
    func keepPrivateConversation(_ conversation: Conversation) -> Conversation {
        guard let disk = modelContext, let memory = privateContext, isInPrivateStore(conversation) else {
            conversation.isIncognito = false
            save()
            objectWillChange.send()
            return conversation
        }
        let kept = Conversation(
            id: conversation.id, title: conversation.title, folderId: conversation.folderId, isIncognito: false)
        kept.createdAt = conversation.createdAt
        kept.updatedAt = conversation.updatedAt
        kept.attachedDocumentIds = conversation.attachedDocumentIds
        kept.attachedImageIds = conversation.attachedImageIds
        kept.lastPreview = conversation.lastPreview
        kept.messageCount = conversation.messageCount
        disk.insert(kept)
        for message in conversation.orderedMessages {
            // Every stored field, as for a message put aside in a branch.
            let copy = ArchivedMessage(message).makeMessage()
            disk.insert(copy)
            copy.conversation = kept
        }
        for branch in conversation.branches {
            let copy = ConversationBranch(id: branch.id, parentMessageId: branch.parentMessageId, messages: [])
            copy.createdAt = branch.createdAt
            copy.headTimestamp = branch.headTimestamp
            copy.messageCount = branch.messageCount
            copy.preview = branch.preview
            // The stored JSON itself, not decoded and encoded again.
            copy.payload = branch.payload
            disk.insert(copy)
            copy.conversation = kept
        }
        do {
            try disk.save()
        } catch {
            Self.log.error("A private chat could not be kept: \(String(describing: error), privacy: .public)")
            disk.rollback()
            report(.saveFailed)
            return conversation
        }
        let files = Set(conversation.attachedImageIds + conversation.attachedDocumentIds)
        let id = conversation.id
        memory.delete(conversation)
        save()
        if let index = conversations.firstIndex(where: { $0.id == id }) {
            conversations[index] = kept
        } else {
            conversations.insert(kept, at: 0)
        }
        resortConversations()
        // An ordinary chat's files from now on: not for the launch
        // clean-up to delete.
        forgetPrivateFiles(files)
        objectWillChange.send()
        return kept
    }

    // MARK: - Files of private chats

    /// UserDefaults key: the ids of the files attached in private chats
    /// that have not been deleted yet. Ids only, never a name.
    nonisolated static let privateFilesKey = "privateChatFileIds"

    /// Notes the files a private chat lists, so that they can be deleted
    /// at the next launch if the app never gets to delete them itself
    /// (killed with the chat open).
    func notePrivateFiles(of conversation: Conversation) {
        guard conversation.isIncognito else { return }
        notePrivateFiles(Set(conversation.attachedImageIds + conversation.attachedDocumentIds))
    }

    /// The same for a file picked in a private chat and not sent yet.
    func notePrivateFiles(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        var noted = Set(defaults.stringArray(forKey: Self.privateFilesKey) ?? [])
        let before = noted.count
        noted.formUnion(ids.map(\.uuidString))
        if noted.count != before { defaults.set(noted.sorted(), forKey: Self.privateFilesKey) }
    }

    /// Takes files off the note: they were deleted, or their chat was
    /// kept. Nil takes all of them off.
    func forgetPrivateFiles(_ ids: Set<UUID>?) {
        guard let stored = defaults.stringArray(forKey: Self.privateFilesKey) else { return }
        let left = ids.map { ids in stored.filter { !ids.map(\.uuidString).contains($0) } } ?? []
        if left.isEmpty {
            defaults.removeObject(forKey: Self.privateFilesKey)
        } else if left.count != stored.count {
            defaults.set(left, forKey: Self.privateFilesKey)
        }
    }

    /// At launch, before a chat is restored: whatever a private chat of
    /// the last run left behind is deleted.
    ///
    /// - The files noted for private chats (a picture, a document's text
    ///   and name), however new they are: the sweep of orphaned documents
    ///   spares a file of the last five minutes, for a share that is still
    ///   on its way, and a private chat's document must not wait for the
    ///   launch after.
    /// - A private chat in the store on disk (written there by a build
    ///   before the store in memory, or when that store could not be
    ///   opened): its rows now, and what SQLite keeps of them in the
    ///   store's files at the launch after this one (`scrubStoreOnDisk`).
    ///
    /// The returned task finishes when the documents are gone (tests wait
    /// for it); nil when there were none.
    @discardableResult
    func removePrivateLeftovers() -> Task<Void, Never>? {
        guard isStoreLoaded else { return nil }
        for conversation in conversations where conversation.isIncognito {
            deleteConversation(conversation)
        }
        let noted = Set((defaults.stringArray(forKey: Self.privateFilesKey) ?? []).compactMap(UUID.init(uuidString:)))
        guard !noted.isEmpty else { return nil }
        // A file some chat lists after all is that chat's (a private chat
        // that was kept in the moment the app was killed).
        let listed = Set(conversations.flatMap { $0.attachedImageIds + $0.attachedDocumentIds })
        let doomed = noted.subtracting(listed)
        for id in doomed {
            let url = imageURL(for: id)
            if FileManager.default.fileExists(atPath: url.path) { removeFile(at: url) }
        }
        defaults.removeObject(forKey: Self.privateFilesKey)
        // Not what the Knowledge Library or a project has adopted: such a
        // document keeps its id and is theirs.
        let keep = Set(KnowledgeLibrary.shared.documents.map(\.id)).union(ProjectStore.shared.allDocumentIds)
        let documents = doomed.subtracting(keep)
        guard !documents.isEmpty else { return nil }
        return Task {
            for id in documents { await DocumentIndex.shared.removeDocument(id) }
        }
    }

    // MARK: - Scrubbing the store on disk

    /// UserDefaults key: rows of a private chat were deleted from the
    /// store on disk, and its files are still to be scrubbed.
    nonisolated static let scrubDueKey = "privateChatScrubDue"

    /// After the rows of a private chat were deleted from the store on
    /// disk (only in the cases named in `removePrivateLeftovers`; a
    /// private chat in the store in memory needs none of this).
    ///
    /// The rows are gone, the text is not: SQLite keeps what was written
    /// in the store's write-ahead log until a checkpoint, and a deleted
    /// row's bytes in the freed part of its page. Neither can be cleared
    /// while SwiftData has the store open (tried: a truncating checkpoint
    /// through a second connection leaves the log as it is, because the
    /// open store holds on to its place in it). So it is noted, and the
    /// next launch scrubs the files before it opens the store
    /// (`scrubStoreBeforeOpening`).
    func scrubStoreOnDisk() {
        defaults.set(true, forKey: Self.scrubDueKey)
    }

    /// Called by `initialize` before the store is opened: carries out a
    /// scrub that the last run asked for.
    func scrubStoreBeforeOpening(_ url: URL) {
        guard defaults.bool(forKey: Self.scrubDueKey), FileManager.default.fileExists(atPath: url.path) else { return }
        if Self.scrub(storeAt: url) { defaults.removeObject(forKey: Self.scrubDueKey) }
    }

    /// Rewrites the SQLite store at `url` without what was deleted from
    /// it, and empties its log. Only for a store nobody has open. Returns
    /// whether every step succeeded.
    ///
    /// The log is moved into the store and truncated, the store is copied
    /// into a new file that has only its live rows (VACUUM), and the log
    /// that copying wrote is truncated again.
    @discardableResult
    nonisolated static func scrub(storeAt url: URL) -> Bool {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            log.error("The store could not be opened to be scrubbed.")
            return false
        }
        sqlite3_busy_timeout(database, 2000)
        var succeeded = true
        // Pages freed from here on are overwritten with zeros.
        if sqlite3_exec(database, "PRAGMA secure_delete = ON;", nil, nil, nil) != SQLITE_OK { succeeded = false }
        if sqlite3_wal_checkpoint_v2(database, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil) != SQLITE_OK { succeeded = false }
        if sqlite3_exec(database, "VACUUM;", nil, nil, nil) != SQLITE_OK { succeeded = false }
        if sqlite3_wal_checkpoint_v2(database, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil) != SQLITE_OK { succeeded = false }
        if !succeeded {
            log.error("The store could not be scrubbed completely: \(String(cString: sqlite3_errmsg(database)), privacy: .public)")
        }
        return succeeded
    }
}
