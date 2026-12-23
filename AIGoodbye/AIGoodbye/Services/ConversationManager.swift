//
//  ConversationManager.swift
//  AIGoodbye
//
//  Manages conversations and folders with SwiftData.
//
//  v3.0.1: storage failures are surfaced instead of swallowed, deleting
//  conversations also deletes their attachment files, and the sidebar
//  ordering stays fresh.
//
//  v4.0: version 2 of the stored data (ChatSchema.swift): several
//  attachments per message, answer variants, edit-and-branch, sources.
//  Every failure that can cost the user data is logged and published
//  (`lastIssue`); the folder lock nobody could reach is gone.
//
//  v4.0 (private chats): a private chat is never written to the store on
//  disk. It lives in a second store that exists in memory only
//  (ConversationManager+Private.swift), so nothing of it is in the store's
//  file or its write-ahead log, while it is open, after it is left or
//  after a crash.
//

import Foundation
import SwiftData
import Combine
import Security
import UIKit
import os

/// Something that went wrong with the stored conversations or their files,
/// worded for the user. Published by ConversationManager as `lastIssue`.
nonisolated struct StorageIssue: Identifiable, Equatable, Sendable {
    nonisolated enum Kind: Equatable, Sendable {
        /// The store could not be opened: nothing is being saved.
        case storeUnavailable
        case saveFailed
        case loadFailed
        /// An attachment file could not be written.
        case fileNotWritten
        /// A file the user deleted is still on disk.
        case fileNotDeleted
        /// The move to a new store version did not account for every row.
        case updateIncomplete
    }

    let id = UUID()
    let kind: Kind
    /// Localized, ready to show.
    let message: String
    let date = Date()
}

@MainActor
class ConversationManager: ObservableObject {
    nonisolated static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Conversations")

    /// Readable so background work (ChatSearchIndex) can open its own
    /// context on the same store; nil until `initialize` succeeds.
    private(set) var modelContainer: ModelContainer?
    var modelContext: ModelContext?

    /// The store private chats live in: in memory only, opened with the
    /// first private chat (ConversationManager+Private.swift).
    var privateContainer: ModelContainer?
    var privateContext: ModelContext?
    /// Tests set it to stand for a device where the store in memory
    /// cannot be opened: a private chat is then written to the store on
    /// disk and scrubbed out of it when it is left.
    var privateStoreUnavailable = false

    @Published var conversations: [Conversation] = []
    @Published var folders: [Folder] = []

    /// Set when the persistent store failed to open or to save: the app
    /// still runs, but nothing is being saved. The UI shows a warning while
    /// this is non-nil; a save that works again clears it.
    @Published private(set) var storageError: String?

    /// The most recent failure of any kind, until the UI dismisses it.
    @Published private(set) var lastIssue: StorageIssue?

    /// How `initialize` got the store open.
    enum StoreOpening: Equatable {
        /// Through ChatMigrationPlan: the store was one of the known shapes.
        case migrationPlan
        /// The plan did not recognise the store, and SwiftData inferred the
        /// migration itself, as every release before 4.0 did.
        case inferred
    }
    private(set) var storeOpening: StoreOpening?

    /// True once the store is open and its conversations are in memory.
    /// Everything that deletes files by "no conversation refers to this"
    /// requires it: with the store closed, nothing refers to anything.
    private(set) var isStoreLoaded = false

    /// Where this manager keeps attached images; `Self.imagesDirectory`
    /// unless a test passes its own.
    let imagesDirectoryURL: URL
    let defaults: UserDefaults
    private(set) var storeURL: URL?

    init(imagesDirectory: URL? = nil, defaults: UserDefaults = .standard) {
        self.imagesDirectoryURL = imagesDirectory ?? Self.imagesDirectory
        self.defaults = defaults
    }

    // MARK: - Initialization

    /// Opens the store and loads the lists. The app calls it without
    /// arguments; tests pass a file of their own or ask for a store in
    /// memory.
    func initialize(storeURL: URL? = nil, inMemory: Bool = false) async {
        let schema = Schema(versionedSchema: ChatSchemaV2.self)
        // `cloudKitDatabase: .none` in all three, and it has to stay: left
        // to its default, SwiftData mirrors a store to CloudKit as soon as
        // the app has an iCloud container in its entitlements (which the
        // optional iCloud sync adds), and this store cannot be mirrored
        // (unique ids, required fields). It would simply fail to open, on
        // every device. The app's sync does not go through CloudKit at all
        // (SyncEngine); the store itself stays on the device as before.
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else if let storeURL {
            configuration = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        } else {
            // Unchanged since 1.0: this is what puts the store where every
            // earlier version left it.
            configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                allowsSave: true,
                cloudKitDatabase: .none
            )
        }

        let fileURL: URL? = inMemory ? nil : configuration.url
        self.storeURL = fileURL
        // What a private chat that had to be written to disk left in the
        // store's files, while nothing has the store open
        // (ConversationManager+Private.swift).
        if let fileURL { scrubStoreBeforeOpening(fileURL) }
        let preparation = fileURL.map { StoreUpgradeGuard.prepare(store: $0) } ?? .notNeeded

        do {
            let container = try openContainer(schema: schema, configuration: configuration)
            modelContainer = container
            modelContext = container.mainContext
            try loadData()
            isStoreLoaded = true
        } catch {
            Self.log.fault("The conversation store could not be opened: \(String(describing: error), privacy: .public)")
            storageError = Self.message(for: .storeUnavailable)
            report(.storeUnavailable)
            return
        }

        if let fileURL { checkUpgrade(of: fileURL, after: preparation) }
        removeFolderLockLeftovers()
    }

    /// The store, opened through the migration plan when it is one of the
    /// shapes a release wrote, and by inferred migration otherwise.
    ///
    /// The second attempt is not a formality. The plan identifies a store by
    /// the exact contents of its schema and refuses anything else outright
    /// ("unknown data store schema"), where the unversioned opening of every
    /// release up to 3.6.17 simply added what was missing. A store in a
    /// shape nobody listed must keep opening the way it always has.
    private func openContainer(schema: Schema, configuration: ModelConfiguration) throws -> ModelContainer {
        do {
            let container = try ModelContainer(
                for: schema,
                migrationPlan: ChatMigrationPlan.self,
                configurations: [configuration]
            )
            storeOpening = .migrationPlan
            Self.log.notice("Conversation store opened through the migration plan.")
            return container
        } catch {
            Self.log.error("The migration plan could not open the store, trying inferred migration: \(String(describing: error), privacy: .public)")
        }
        let container = try ModelContainer(for: schema, configurations: [configuration])
        storeOpening = .inferred
        Self.log.notice("Conversation store opened by inferred migration.")
        return container
    }

    /// Compare what the migrated store holds with what the copy made before
    /// held (StoreUpgradeGuard).
    private func checkUpgrade(of store: URL, after preparation: StoreUpgradeGuard.Preparation) {
        switch preparation {
        case .notNeeded:
            return
        case .newStore, .backupFailed:
            StoreUpgradeGuard.markChecked(store: store)
        case .backedUp(let expected):
            guard let context = modelContext else { return }
            do {
                let actual = StoreUpgradeGuard.RowCounts(
                    conversations: try context.fetchCount(FetchDescriptor<Conversation>()),
                    messages: try context.fetchCount(FetchDescriptor<Message>()),
                    folders: try context.fetchCount(FetchDescriptor<Folder>())
                )
                if !StoreUpgradeGuard.finish(store: store, expected: expected, actual: actual) {
                    report(.updateIncomplete)
                }
            } catch {
                // Not counted, so not confirmed: the copy stays for the
                // next launch to check against.
                Self.log.error("Could not count rows after the migration: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// The per-folder lock (removed in 4.0, never reachable from a released
    /// screen) kept a password hash in the Keychain under "folder_<id>".
    /// Nothing should have written one; if a development build did, it goes
    /// now. Once: after a clean pass this never runs again.
    private func removeFolderLockLeftovers() {
        let doneKey = "didRemoveFolderLockKeychainItems"
        guard !defaults.bool(forKey: doneKey) else { return }
        // Launched in the background on a locked device, the Keychain hides
        // its items: looking then would find nothing and wrongly call it done.
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let items = result as? [[String: Any]] {
            for item in items {
                guard let account = item[kSecAttrAccount as String] as? String,
                      account.hasPrefix("folder_") else { continue }
                KeychainHelper.delete(key: account)
            }
        } else if status != errSecItemNotFound {
            Self.log.error("Could not list Keychain items to remove old folder locks: \(status, privacy: .public)")
            return
        }
        defaults.set(true, forKey: doneKey)
    }

    // MARK: - Failures

    nonisolated static func message(for kind: StorageIssue.Kind) -> String {
        switch kind {
        case .storeUnavailable, .saveFailed:
            return L10n.text("Conversations can't be saved right now. Restart the app; if this keeps happening, free up storage space.")
        case .loadFailed:
            return L10n.text("Your conversations couldn't be loaded. Nothing has been deleted. Restart the app, and if this keeps happening please get in touch.")
        case .fileNotWritten:
            return L10n.text("A picture couldn't be saved. The device may be out of space.")
        case .fileNotDeleted:
            return L10n.text("Some attached files couldn't be deleted yet. The app will try again the next time it starts.")
        case .updateIncomplete:
            return L10n.text("This update couldn't carry over all of your conversations. A copy of your earlier conversations is kept on this device. Please get in touch so we can help.")
        }
    }

    /// Publish a failure for the UI. One of a kind at a time: a loop that
    /// fails on every file must not flash a new alert for each.
    func report(_ kind: StorageIssue.Kind) {
        guard lastIssue?.kind != kind else { return }
        lastIssue = StorageIssue(kind: kind, message: Self.message(for: kind))
    }

    /// The UI has shown `lastIssue`.
    func dismissIssue() {
        lastIssue = nil
    }

    /// Save, surfacing failures instead of silently dropping data. Returns
    /// whether the changes are on disk.
    @discardableResult
    func save() -> Bool {
        guard let context = modelContext else { return false }
        do {
            try context.save()
            // The store in memory: nothing is written anywhere, the save
            // only settles its objects (ids, relationships, deletions).
            if let privateContext, privateContext.hasChanges { try privateContext.save() }
            if storageError != nil { storageError = nil }
            return true
        } catch {
            Self.log.error("Saving conversations failed: \(String(describing: error), privacy: .public)")
            storageError = Self.message(for: .saveFailed)
            report(.saveFailed)
            return false
        }
    }

    // MARK: - Data Loading

    private func loadData() throws {
        guard let context = modelContext else { return }
        do {
            let conversationDescriptor = FetchDescriptor<Conversation>(
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
            )
            conversations = try context.fetch(conversationDescriptor)

            let folderDescriptor = FetchDescriptor<Folder>(
                sortBy: [SortDescriptor(\.name)]
            )
            folders = try context.fetch(folderDescriptor)
        } catch {
            // An empty sidebar used to be all the user saw of this, and the
            // launch sweeps then took the empty list for "nothing is
            // referenced" and deleted every attachment.
            Self.log.fault("Loading conversations failed: \(String(describing: error), privacy: .public)")
            report(.loadFailed)
            throw error
        }
    }

    /// Keep the sidebar ordered by recency as conversations change.
    func resortConversations() {
        conversations.sort { $0.updatedAt > $1.updatedAt }
    }

    // MARK: - Conversation CRUD

    func createConversation(
        title: String = "New Chat",
        folderId: UUID? = nil,
        isIncognito: Bool = false
    ) -> Conversation {
        let conversation = Conversation(title: title, folderId: folderId, isIncognito: isIncognito)

        // A private chat goes to the store in memory and never to disk.
        context(forNew: conversation)?.insert(conversation)
        save()

        conversations.insert(conversation, at: 0)
        return conversation
    }

    func updateConversation(_ conversation: Conversation) {
        conversation.updatedAt = Date()
        save()
        resortConversations()
        notePrivateFiles(of: conversation)
    }

    /// Naming a chat is not activity in it: `updatedAt` stays put, so a
    /// renamed old chat does not jump to the top of Recent Chats.
    func renameConversation(_ conversation: Conversation, to name: String) {
        let trimmed = name
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != conversation.title else { return }
        conversation.title = trimmed
        save()
        // The list holds the same objects, so `conversations` does not
        // change; AppState forwards this to the views that show titles.
        objectWillChange.send()
    }

    /// Keep a chat out of search and Spotlight, or let it back in. Like
    /// renaming, not activity in the chat.
    ///
    /// Keeping a private chat writes it to the store on disk for the first
    /// time, as new objects: the conversation to use from then on is the
    /// one returned (the one passed in is gone from its store).
    @discardableResult
    func setIncognito(_ incognito: Bool, for conversation: Conversation) -> Conversation {
        guard conversation.isIncognito != incognito else { return conversation }
        if !incognito, isInPrivateStore(conversation) { return keepPrivateConversation(conversation) }
        conversation.isIncognito = incognito
        save()
        objectWillChange.send()
        return conversation
    }

    func deleteConversation(_ conversation: Conversation) {
        deleteAttachmentFiles(for: conversation)
        // The composer keeps an unsent draft per chat (ChatViewModel); it
        // must not outlive the chat it belongs to.
        let id = conversation.id
        defaults.removeObject(forKey: Self.draftKey(for: id))
        // Nor must the summary of its older turns (ChatContextStore).
        ChatContextStore.shared.remove(id)
        // A private chat that had to be written to disk (the store in
        // memory could not be opened, or a build before it existed wrote
        // it) leaves its text in the store's files when its rows are
        // deleted: noted below, and scrubbed by the next launch.
        let wasPrivateOnDisk = conversation.isIncognito && !isInPrivateStore(conversation)
        let files = conversation.isIncognito ? Set(conversation.attachedImageIds + conversation.attachedDocumentIds) : []
        context(of: conversation)?.delete(conversation)
        save()
        conversations.removeAll { $0.id == id }
        forgetPrivateFiles(files)
        if wasPrivateOnDisk { scrubStoreOnDisk() }
    }

    /// The UserDefaults key ChatViewModel stores a conversation's draft under.
    nonisolated static func draftKey(for id: UUID) -> String {
        "draft.\(id.uuidString)"
    }

    func getConversations(in folder: Folder? = nil) -> [Conversation] {
        if let folder = folder {
            return conversations.filter { $0.folderId == folder.id }
        }
        return conversations.filter { $0.folderId == nil }
    }

    // MARK: - Attachment files

    /// Directory holding attached images (Documents/images/<uuid>.jpg).
    ///
    /// Backed up along with the conversations that reference them. They
    /// used to be excluded while the message store was not, so restoring a
    /// phone from a backup brought every chat back with blank image bubbles
    /// and silently document-less document chats. The backup is the user's
    /// own, encrypted, and the Privacy Center says what is in it.
    static let imagesDirectory: URL = {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("images", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            // Every photo attached from here on would fail to be written;
            // `writeImageData` tells the user when that happens.
            ConversationManager.log.fault("Could not create the images directory: \(String(describing: error), privacy: .public)")
        }
        includeInBackup(directory)
        return directory
    }()

    /// Undo the exclusion earlier versions applied.
    nonisolated static func includeInBackup(_ url: URL) {
        // try?: a flag that cannot be read is treated as not set, and the
        // call is repeated on every launch.
        guard (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]))?
            .isExcludedFromBackup == true else { return }
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        do {
            try mutable.setResourceValues(values)
        } catch {
            log.error("Could not include \(url.lastPathComponent, privacy: .public) in backups: \(String(describing: error), privacy: .public)")
        }
    }

    /// Applied on every launch rather than only at creation: one failed call
    /// must not permanently break the promise the UI makes.
    nonisolated static func excludeFromBackup(_ url: URL) {
        // try?: as above, unreadable counts as not set and the flag is
        // written again.
        guard (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]))?
            .isExcludedFromBackup != true else { return }
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try mutable.setResourceValues(values)
        } catch {
            log.error("Could not exclude \(url.lastPathComponent, privacy: .public) from backups: \(String(describing: error), privacy: .public)")
        }
    }

    static func imagePath(for id: UUID) -> URL {
        imagesDirectory.appendingPathComponent("\(id.uuidString).jpg")
    }

    /// Where this manager keeps the image with this id.
    func imageURL(for id: UUID) -> URL {
        imagesDirectoryURL.appendingPathComponent("\(id.uuidString).jpg")
    }

    /// Write an attached image's JPEG data. Returns false, and tells the
    /// user, when it could not be written: a picture that only lived in
    /// memory showed in the chat until the next launch and then was gone.
    @discardableResult
    func writeImageData(_ data: Data, for id: UUID) -> Bool {
        do {
            try FileManager.default.createDirectory(at: imagesDirectoryURL, withIntermediateDirectories: true)
            try data.write(to: imageURL(for: id), options: .atomic)
            return true
        } catch {
            Self.log.error("Could not write an attached image: \(String(describing: error), privacy: .public)")
            report(.fileNotWritten)
            return false
        }
    }

    /// Delete a file the user no longer wants kept. A file that is already
    /// gone is what was asked for; anything else is logged and returns false.
    @discardableResult
    func removeFile(at url: URL) -> Bool {
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return true
        } catch {
            Self.log.error("Could not delete \(url.lastPathComponent, privacy: .public): \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Delete image files by id, telling the user if any of them stayed.
    private func removeImages(_ ids: Set<UUID>) {
        var allRemoved = true
        for id in ids {
            if !removeFile(at: imageURL(for: id)) { allRemoved = false }
        }
        if !allRemoved { report(.fileNotDeleted) }
    }

    /// Remove leftover empty conversations, keeping at most one. Every tap
    /// of "New Chat" used to create a permanent row whether or not the user
    /// said anything.
    func sweepEmptyConversations() {
        let empties = emptyRootConversations()
        guard empties.count > 1 else { return }
        // Keep the most recent one so the user still lands on a blank chat.
        for conversation in empties.dropFirst() {
            deleteConversation(conversation)
        }
    }

    /// The newest untitled, message-less chat outside any folder: the one
    /// New Chat should reuse instead of stacking up identical blank rows.
    func emptyRootConversation() -> Conversation? {
        emptyRootConversations(limit: 1).first
    }

    /// Blank root chats, newest first.
    ///
    /// The candidates come from the stored counters in one SQLite query, so
    /// no chat that has messages gets its messages loaded - this ran over
    /// every conversation at launch and on every New Chat. A
    /// `messages.isEmpty` predicate would be the direct query, but a to-many
    /// `isEmpty` is not a translation SwiftData documents, and getting this
    /// query wrong deletes conversations. So the relationship still has the
    /// final word, for the candidates only.
    ///
    /// Untitled only: a chat the user named, or one that was cleared but
    /// kept its title, is theirs - not a leftover to reuse or sweep. Nor is
    /// an incognito chat: opening one is a choice, and New Chat must not
    /// hand it out as an ordinary blank chat.
    private func emptyRootConversations(limit: Int? = nil) -> [Conversation] {
        guard let context = modelContext else { return [] }
        let descriptor = FetchDescriptor<Conversation>(
            predicate: #Predicate<Conversation> { conversation in
                conversation.folderId == nil
                    && conversation.messageCount == 0
                    && conversation.lastPreview == ""
                    && conversation.title == "New Chat"
                    && conversation.isIncognito == false
            },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let candidates: [Conversation]
        do {
            candidates = try context.fetch(descriptor)
        } catch {
            // No blank chat is reused or swept this time; nothing is lost.
            Self.log.error("Could not look up empty conversations: \(String(describing: error), privacy: .public)")
            return []
        }
        var empties: [Conversation] = []
        var healed = false
        for conversation in candidates {
            if conversation.messages.isEmpty {
                empties.append(conversation)
                if let limit, empties.count >= limit { break }
            } else {
                // Saved before the counters existed: fill them in, so this
                // chat is never a candidate again.
                conversation.refreshListSummary()
                healed = true
            }
        }
        if healed { save() }
        return empties
    }

    /// Every stored file some message refers to, by kind: the messages on
    /// screen and those put aside in branches, attachments stored the old
    /// way and the new. Nil when the store could not be asked, and then
    /// nothing may be deleted on the strength of the answer.
    private func attachmentFileIdsInStore() -> (images: Set<UUID>, documents: Set<UUID>)? {
        guard isStoreLoaded, let context = modelContext else { return nil }
        var attachments: [MessageAttachment] = []
        do {
            // Only messages that carry an attachment are loaded. The open
            // private chat's messages are in the store in memory, and its
            // files are in use like any other chat's.
            let withAttachments = FetchDescriptor<Message>(
                predicate: #Predicate<Message> { $0.attachmentId != nil || $0.attachmentsData != nil }
            )
            for store in [context, privateContext].compactMap({ $0 }) {
                for message in try store.fetch(withAttachments) { attachments += message.attachments }
                for branch in try store.fetch(FetchDescriptor<ConversationBranch>()) {
                    for message in branch.messages { attachments += message.attachments }
                }
            }
        } catch {
            Self.log.error("Could not list the attachments in use: \(String(describing: error), privacy: .public)")
            return nil
        }
        return Self.attachmentFileIds(in: attachments)
    }

    private static func attachmentFileIds(
        in attachments: [MessageAttachment]
    ) -> (images: Set<UUID>, documents: Set<UUID>) {
        var images = Set<UUID>()
        var documents = Set<UUID>()
        for attachment in attachments {
            guard let id = attachment.fileId else { continue }
            if attachment.type == .image { images.insert(id) } else { documents.insert(id) }
        }
        return (images, documents)
    }

    /// Delete image files no conversation references anymore - left behind by
    /// Clear Chat in earlier versions, or by an interrupted send.
    ///
    /// Referenced means: listed by a conversation (`attachedImageIds`), or
    /// attached to any message, on screen or in an archived branch. Does
    /// nothing unless the store is open and could be asked: a store that
    /// failed to open has no conversations in memory, and this sweep used
    /// to conclude that every picture was an orphan.
    func sweepOrphanedImages() {
        guard isStoreLoaded else { return }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: imagesDirectoryURL.path)
        } catch {
            Self.log.error("Could not list the images directory: \(String(describing: error), privacy: .public)")
            return
        }
        let listed = Set(conversations.flatMap { $0.attachedImageIds })
        let candidates = names.filter { name in
            guard name.hasSuffix(".jpg") else { return false }
            guard let id = UUID(uuidString: String(name.dropLast(4))) else { return true }
            return !listed.contains(id)
        }
        // The usual launch ends here, without loading a single message.
        guard !candidates.isEmpty, let inUse = attachmentFileIdsInStore() else { return }
        for name in candidates {
            if let id = UUID(uuidString: String(name.dropLast(4))), inUse.images.contains(id) { continue }
            // A failure is logged and left: the next launch sweeps again.
            removeFile(at: imagesDirectoryURL.appendingPathComponent(name))
        }
    }

    /// Delete this conversation's attachment files so they don't leak forever:
    /// those it lists and those any of its messages or branches refer to.
    private func deleteAttachmentFiles(for conversation: Conversation) {
        let inMessages = Self.attachmentFileIds(
            in: conversation.messages.flatMap(\.attachments)
                + conversation.branches.flatMap { $0.messages.flatMap(\.attachments) }
        )
        removeImages(Set(conversation.attachedImageIds).union(inMessages.images))
        removeDocuments(Set(conversation.attachedDocumentIds).union(inMessages.documents))
    }

    /// Remove documents' stored text, except what the Knowledge Library
    /// holds: a document adopted into the library keeps its id, and deleting
    /// the chat it came from must not empty the library entry.
    private func removeDocuments(_ ids: Set<UUID>) {
        let library = Set(KnowledgeLibrary.shared.documents.map(\.id))
        let doomed = ids.subtracting(library)
        guard !doomed.isEmpty else { return }
        Task {
            for id in doomed { await DocumentIndex.shared.removeDocument(id) }
        }
    }

    /// The documents some conversation still needs. Nil when that cannot be
    /// established (the store is not open, or could not be asked).
    func documentIdsInUse(alsoKeep: Set<UUID> = []) -> Set<UUID>? {
        guard let inUse = attachmentFileIdsInStore() else { return nil }
        var keep = Set(conversations.flatMap { $0.attachedDocumentIds })
        keep.formUnion(inUse.documents)
        // Library documents are permanent and belong to no single chat.
        keep.formUnion(KnowledgeLibrary.shared.documents.map(\.id))
        // So are a project's documents (ProjectStore).
        keep.formUnion(ProjectStore.shared.allDocumentIds)
        keep.formUnion(alsoKeep)
        return keep
    }

    /// Delete stored document text that no conversation references anymore
    /// (e.g. left behind by an interrupted import). Called at launch.
    ///
    /// `alsoKeep` carries ids that exist but aren't attached to a
    /// conversation yet - a document the user has picked but not sent, or one
    /// the share extension just handed over. Without it, the sweep races the
    /// share handoff and can delete the file out from under the composer.
    ///
    /// Like the image sweep, does nothing when the store is not open, and
    /// asks the store about messages and branches only when a document is
    /// on disk that no conversation lists (the usual launch finds none and
    /// loads no message). The returned task finishes when the files are
    /// gone (tests wait for it); nil when there was nothing to sweep.
    @discardableResult
    func sweepOrphanedDocuments(alsoKeep: Set<UUID> = []) -> Task<Void, Never>? {
        guard isStoreLoaded else { return nil }
        var listed = Set(conversations.flatMap { $0.attachedDocumentIds })
        listed.formUnion(KnowledgeLibrary.shared.documents.map(\.id))
        // So are a project's documents (ProjectStore).
        listed.formUnion(ProjectStore.shared.allDocumentIds)
        listed.formUnion(alsoKeep)
        let stored: Set<UUID>
        do {
            // DocumentIndex names a document's files after its id.
            stored = Set(
                try FileManager.default.contentsOfDirectory(atPath: DocumentIndex.documentsDirectory().path)
                    .compactMap { UUID(uuidString: ($0 as NSString).deletingPathExtension) }
            )
        } catch {
            Self.log.error("Could not list the stored documents: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard !stored.isSubset(of: listed), let keep = documentIdsInUse(alsoKeep: alsoKeep) else { return nil }
        return Task { await DocumentIndex.shared.removeDocuments(notIn: keep) }
    }

    // MARK: - Message CRUD

    /// Add a message. `attachments` is the version 2 way to attach files,
    /// any number of them; `attachmentType`/`attachmentId` is the single
    /// attachment of earlier versions and is still accepted. Files passed in
    /// `attachments` are also entered in the conversation's lists, so the
    /// launch sweeps keep them; a caller using the old pair keeps doing
    /// that itself, as it always has.
    func addMessage(
        to conversation: Conversation,
        role: MessageRole,
        content: String,
        isVoice: Bool = false,
        attachmentType: AttachmentType? = nil,
        attachmentId: UUID? = nil,
        hiddenContext: String? = nil,
        attachments: [MessageAttachment] = [],
        modelName: String? = nil,
        answeredBy: String? = nil,
        sources: [SourceReference] = [],
        stats: GenerationStats? = nil
    ) -> Message {
        let message = Message(
            role: role,
            content: content,
            isVoiceMessage: isVoice,
            attachmentType: attachmentType,
            attachmentId: attachmentId,
            hiddenContext: hiddenContext,
            attachments: attachments
        )
        message.modelName = modelName
        message.answeredBy = answeredBy
        if !sources.isEmpty { message.sources = sources }
        message.generationStats = stats
        message.conversation = conversation
        conversation.messages.append(message)
        conversation.updatedAt = Date()
        register(attachments, in: conversation)
        // The new message is the newest, so the row summary is just this
        // (the relationship is loaded anyway after the append).
        conversation.lastPreview = Conversation.plainPreview(content)
        conversation.messageCount = conversation.messages.count

        // Title from the first thing the user says, while the chat is still
        // untitled - a chat the user renamed keeps its name.
        if role == .user && conversation.title == "New Chat" {
            conversation.updateTitle(from: Self.titleSource(for: content))
        }

        save()
        resortConversations()
        notePrivateFiles(of: conversation)
        return message
    }

    /// Enter attachment files in the conversation's lists (once each).
    private func register(_ attachments: [MessageAttachment], in conversation: Conversation) {
        for attachment in attachments {
            guard let id = attachment.fileId else { continue }
            switch attachment.type {
            case .image:
                if !conversation.attachedImageIds.contains(id) { conversation.attachedImageIds.append(id) }
            case .document:
                if !conversation.attachedDocumentIds.contains(id) { conversation.attachedDocumentIds.append(id) }
            case .voice:
                break
            }
        }
    }

    /// The text a chat title is made from. Document questions are stored
    /// as "[lease.pdf] Summarize the key terms" (the bubble and exports read
    /// that format), which made the title "[lease.pdf] Summarize the...".
    nonisolated static func titleSource(for content: String) -> String {
        guard let prefix = content.range(of: #"^\[(.+?)\] "#, options: .regularExpression) else {
            return content
        }
        let question = content[prefix.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        if !question.isEmpty { return question }
        // Only a file was sent: its name is the best title there is.
        return String(content[prefix].dropFirst().dropLast(2))
    }

    func deleteMessage(_ message: Message) {
        deleteMessages([message])
    }

    /// Delete many messages with one save: Clear Chat on a long
    /// conversation used to issue one transaction per message and freeze
    /// the app for seconds.
    func deleteMessages(_ messages: [Message]) {
        guard !messages.isEmpty else { return }
        // Each chat's row summary is worked out from the survivors BEFORE
        // deleting: a deleted model must not be read again.
        let doomed: Set<UUID> = Set(messages.map { $0.id })
        var affected: [Conversation] = []
        for message in messages {
            guard let conversation = message.conversation,
                  !affected.contains(where: { $0 === conversation }) else { continue }
            affected.append(conversation)
        }
        for conversation in affected {
            let ordered = conversation.orderedMessages
            let survivors = ordered.filter { !doomed.contains($0.id) }
            conversation.refreshListSummary(from: survivors)
            reattachBranches(of: conversation, ordered: ordered, doomed: doomed, survivors: survivors)
        }
        for message in messages {
            (message.modelContext ?? modelContext)?.delete(message)
        }
        save()
    }

    /// Keep archived branches reachable when the message they follow is
    /// deleted: they now follow the nearest message before it that stays.
    /// A chat left with no messages at all has been cleared, and a cleared
    /// chat keeps no earlier versions either.
    private func reattachBranches(
        of conversation: Conversation, ordered: [Message], doomed: Set<UUID>, survivors: [Message]
    ) {
        let branches = conversation.branches
        guard !branches.isEmpty else { return }
        if survivors.isEmpty {
            for branch in branches { context(of: conversation)?.delete(branch) }
            return
        }
        for branch in branches {
            guard let parentId = branch.parentMessageId, doomed.contains(parentId),
                  let index = ordered.firstIndex(where: { $0.id == parentId }) else { continue }
            branch.parentMessageId = ordered[..<index].last(where: { !doomed.contains($0.id) })?.id
        }
    }

    // MARK: - Answer variants

    /// Keep the answer on screen as an earlier version and show `text` as
    /// the newest one: what regenerating an answer does instead of deleting
    /// it. Returns the index of the version now shown.
    @discardableResult
    func addVariant(
        to message: Message,
        text: String,
        modelName: String? = nil,
        answeredBy: String? = nil,
        sources: [SourceReference] = [],
        stats: GenerationStats? = nil
    ) -> Int {
        var variants = currentVariants(of: message)
        variants.append(AnswerVariant(
            text: text, modelName: modelName, answeredBy: answeredBy, sources: sources, stats: stats
        ))
        message.variants = variants
        show(variants.count - 1, of: variants, in: message)
        message.conversation?.updatedAt = Date()
        save()
        resortConversations()
        return variants.count - 1
    }

    /// Show another version of an answer. Returns false for an index that
    /// does not exist.
    @discardableResult
    func selectVariant(_ index: Int, of message: Message) -> Bool {
        let variants = currentVariants(of: message)
        guard variants.indices.contains(index) else { return false }
        guard variants.count > 1, index != message.shownVariantIndex else { return true }
        // The version being left is stored as it stands on screen first.
        message.variants = variants
        show(index, of: variants, in: message)
        save()
        return true
    }

    /// Discard one version of an answer. The last remaining version cannot
    /// be deleted this way (delete the message instead). When the version
    /// on screen goes, its neighbour is shown.
    @discardableResult
    func deleteVariant(at index: Int, of message: Message) -> Bool {
        var variants = currentVariants(of: message)
        guard variants.count > 1, variants.indices.contains(index) else { return false }
        let shown = message.shownVariantIndex
        variants.remove(at: index)
        let next = index < shown ? shown - 1 : min(shown, variants.count - 1)
        // One version left is an answer that has no versions again.
        message.variants = variants.count > 1 ? variants : []
        show(next, of: variants, in: message)
        save()
        return true
    }

    /// Record who answered and on what, for the answer on screen (and for
    /// its entry among the versions, so flipping away and back keeps it).
    /// A nil argument leaves that detail as it is.
    func setAnswerDetails(
        for message: Message,
        modelName: String? = nil,
        answeredBy: String? = nil,
        sources: [SourceReference]? = nil,
        stats: GenerationStats? = nil
    ) {
        if let modelName { message.modelName = modelName }
        if let answeredBy { message.answeredBy = answeredBy }
        if let sources { message.sources = sources }
        if let stats { message.generationStats = stats }
        if !message.variants.isEmpty { message.variants = currentVariants(of: message) }
        save()
        objectWillChange.send()
    }

    /// The versions of an answer with the one on screen brought up to date
    /// from the message itself; for an answer never regenerated, that one
    /// version alone.
    private func currentVariants(of message: Message) -> [AnswerVariant] {
        var variants = message.variants
        guard !variants.isEmpty else { return [message.shownVariant] }
        let shown = message.shownVariantIndex
        var current = message.shownVariant
        current.id = variants[shown].id
        current.date = variants[shown].date
        variants[shown] = current
        return variants
    }

    /// Put one version on screen: the message carries its text and details.
    private func show(_ index: Int, of variants: [AnswerVariant], in message: Message) {
        let variant = variants[index]
        message.selectedVariantIndex = index
        message.content = variant.text
        message.modelName = variant.modelName
        message.answeredBy = variant.answeredBy
        message.sources = variant.sources
        message.generationStats = variant.stats
        // The sidebar's preview line may be this very answer.
        message.conversation?.refreshListSummary()
        objectWillChange.send()
    }

    // MARK: - Edit and branch

    /// Replace `message` with an edited version without destroying what
    /// came after it: the message and everything after it are archived as a
    /// ConversationBranch, and the chat continues from the new message,
    /// which is returned (nil when nothing was changed, because the message
    /// has no conversation or the store refused).
    ///
    /// `attachments` nil keeps the files of the original message; the files
    /// themselves are shared between the versions, not copied.
    @discardableResult
    func editAndBranch(
        _ message: Message,
        newContent: String,
        hiddenContext: String? = nil,
        attachments: [MessageAttachment]? = nil
    ) -> Message? {
        guard let conversation = message.conversation, let context = context(of: conversation) else { return nil }
        let ordered = conversation.orderedMessages
        guard let index = ordered.firstIndex(where: { $0.id == message.id }) else { return nil }
        let tail = Array(ordered[index...])
        let parent = index > 0 ? ordered[index - 1] : nil

        let branch = ConversationBranch(parentMessageId: parent?.id, messages: tail.map(ArchivedMessage.init))
        // Read back before anything is deleted: what could not be archived
        // in full is not removed.
        guard branch.messages.count == tail.count else {
            Self.log.fault("A branch could not be archived in full; the edit was not applied.")
            report(.saveFailed)
            return nil
        }

        let edited = Message(
            role: message.role,
            content: newContent,
            hiddenContext: hiddenContext,
            attachments: attachments ?? message.attachments
        )
        // After the message it follows, whatever the clock says.
        if let parent, edited.timestamp <= parent.timestamp {
            edited.timestamp = parent.timestamp.addingTimeInterval(0.001)
        }
        let survivors = Array(ordered[..<index]) + [edited]

        context.insert(branch)
        branch.conversation = conversation
        for old in tail { context.delete(old) }
        context.insert(edited)
        edited.conversation = conversation
        register(edited.attachments, in: conversation)
        conversation.refreshListSummary(from: survivors)
        conversation.updatedAt = Date()

        // One save: the tail is archived and replaced, or nothing happened.
        guard save() else {
            context.rollback()
            return nil
        }
        resortConversations()
        objectWillChange.send()
        return edited
    }

    /// The archived versions at this message's place in the chat (the
    /// alternatives to it and to everything after it), in the order they
    /// were first written. Empty for a message that was never edited.
    func branches(at message: Message) -> [ConversationBranch] {
        guard let conversation = message.conversation, !conversation.branches.isEmpty else { return [] }
        let ordered = conversation.orderedMessages
        guard let index = ordered.firstIndex(where: { $0.id == message.id }) else { return [] }
        let parentId = index > 0 ? ordered[index - 1].id : nil
        return Self.sorted(conversation.branches.filter { $0.parentMessageId == parentId })
    }

    /// The same for a whole chat at once, keyed by message id: what a
    /// message list asks once per reload, instead of once per row.
    func branchPoints(in conversation: Conversation) -> [UUID: [ConversationBranch]] {
        let branches = conversation.branches
        guard !branches.isEmpty else { return [:] }
        var points: [UUID: [ConversationBranch]] = [:]
        var parentId: UUID?
        for message in conversation.orderedMessages {
            let here = branches.filter { $0.parentMessageId == parentId }
            if !here.isEmpty { points[message.id] = Self.sorted(here) }
            parentId = message.id
        }
        return points
    }

    /// Where the version on screen stands among all versions at this
    /// message's place, counted in the order they were first written: what
    /// a "2 of 3" control shows. (0, 1) for a message never edited.
    func branchPosition(of message: Message) -> (index: Int, count: Int) {
        let archived = branches(at: message)
        let index = archived.filter { $0.headTimestamp < message.timestamp }.count
        return (index, archived.count + 1)
    }

    private static func sorted(_ branches: [ConversationBranch]) -> [ConversationBranch] {
        branches.sorted {
            $0.headTimestamp == $1.headTimestamp
                ? $0.id.uuidString < $1.id.uuidString
                : $0.headTimestamp < $1.headTimestamp
        }
    }

    /// Bring an archived branch back on screen, swapping tails: the
    /// messages after the branch's parent are archived in its place, and
    /// the branch's messages become the chat's again, exactly as they were.
    /// Returns the restored messages; empty when nothing was changed (the
    /// branch's parent is not on screen, or the branch is damaged).
    @discardableResult
    func switchBranch(to branch: ConversationBranch) -> [Message] {
        guard let conversation = branch.conversation, let context = context(of: conversation) else { return [] }
        let archived = branch.messages
        // A branch that no longer reads in full is never swapped in over a
        // healthy tail.
        guard !archived.isEmpty, archived.count == branch.messageCount else {
            Self.log.fault("A branch could not be read in full and was not switched in.")
            return []
        }
        let ordered = conversation.orderedMessages
        let start: Int
        if let parentId = branch.parentMessageId {
            guard let parentIndex = ordered.firstIndex(where: { $0.id == parentId }) else { return [] }
            start = parentIndex + 1
        } else {
            start = 0
        }
        let tail = Array(ordered[start...])
        // Ids are unique in the store: a message cannot be both on screen
        // and in the branch, and inserting one over the other would
        // overwrite it.
        let liveIds = Set(ordered.map(\.id))
        guard archived.allSatisfy({ !liveIds.contains($0.id) }) else {
            Self.log.fault("A branch holds a message that is also on screen and was not switched in.")
            return []
        }

        if !tail.isEmpty {
            let aside = ConversationBranch(
                parentMessageId: branch.parentMessageId, messages: tail.map(ArchivedMessage.init)
            )
            guard aside.messages.count == tail.count else {
                Self.log.fault("The current tail could not be archived in full; the branch was not switched in.")
                return []
            }
            context.insert(aside)
            aside.conversation = conversation
            for old in tail { context.delete(old) }
        }
        var restored: [Message] = []
        for entry in archived {
            let message = entry.makeMessage()
            context.insert(message)
            message.conversation = conversation
            restored.append(message)
        }
        context.delete(branch)
        conversation.refreshListSummary(from: Array(ordered[..<start]) + restored)

        // One save, as for editing: both tails change places, or neither.
        guard save() else {
            context.rollback()
            return []
        }
        objectWillChange.send()
        return restored
    }

    /// Delete an archived branch for good, with every branch that hangs off
    /// one of its messages (nothing could ever switch those in again) and
    /// the attachment files only they referred to.
    func deleteBranch(_ branch: ConversationBranch) {
        guard let conversation = branch.conversation, let context = context(of: conversation) else { return }

        // The branch and everything that depends on it.
        var doomed: [ConversationBranch] = [branch]
        var doomedMessages = branch.messages
        var doomedMessageIds = Set(doomedMessages.map(\.id))
        var grew = true
        while grew {
            grew = false
            for other in conversation.branches where !doomed.contains(where: { $0 === other }) {
                guard let parentId = other.parentMessageId, doomedMessageIds.contains(parentId) else { continue }
                let messages = other.messages
                doomed.append(other)
                doomedMessages += messages
                doomedMessageIds.formUnion(messages.map(\.id))
                grew = true
            }
        }
        let remaining = conversation.branches.filter { other in !doomed.contains(where: { $0 === other }) }
        let remainingMessages = remaining.flatMap(\.messages)

        let liveAttachments = conversation.messages.flatMap(\.attachments)
        let remainingAttachments = remainingMessages.flatMap(\.attachments)
        let gone = Self.attachmentFileIds(in: doomedMessages.flatMap(\.attachments))
        let kept = Self.attachmentFileIds(in: liveAttachments + remainingAttachments)
        let images = gone.images.subtracting(kept.images)
        var documents = gone.documents.subtracting(kept.documents)
        // A document message saved before version 2 does not say which
        // document it means. While one is left in this chat, any of the
        // chat's documents may be the one it needs.
        let hasUnlinkedDocument = (liveAttachments + remainingAttachments).contains {
            $0.type == .document && !$0.hasFileId
        }
        if hasUnlinkedDocument { documents = [] }

        for other in doomed { context.delete(other) }
        conversation.attachedImageIds.removeAll { images.contains($0) }
        conversation.attachedDocumentIds.removeAll { documents.contains($0) }
        // Rows first, files after: stopped in between, the files are
        // orphans the next launch sweeps. The other way round, a branch
        // would be left pointing at pictures that are gone.
        guard save() else {
            context.rollback()
            return
        }
        removeImages(images)
        removeDocuments(documents)
        objectWillChange.send()
    }

    // MARK: - Folder CRUD

    func createFolder(name: String) -> Folder {
        let folder = Folder(name: name)
        modelContext?.insert(folder)
        save()
        folders.append(folder)
        sortFolders()
        return folder
    }

    func renameFolder(_ folder: Folder, to name: String) {
        folder.name = name
        save()
        sortFolders()
    }

    /// The same order at launch, after creating and after renaming: by
    /// name. Folders used to be sorted at launch and appended afterwards.
    private func sortFolders() {
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func deleteFolder(_ folder: Folder, deleteContents: Bool = false) {
        if deleteContents {
            // Delete all conversations in folder
            let folderConversations = conversations.filter { $0.folderId == folder.id }
            for conversation in folderConversations {
                deleteConversation(conversation)
            }
        } else {
            // Move conversations to root
            for conversation in conversations where conversation.folderId == folder.id {
                conversation.folderId = nil
            }
        }

        let id = folder.id
        // The folder's project settings, facts and documents go with it.
        ProjectStore.shared.deleteProject(id)
        modelContext?.delete(folder)
        save()
        folders.removeAll { $0.id == id }
    }

    func moveConversation(_ conversation: Conversation, to folder: Folder?) {
        // Filing a chat is not activity in it: bumping `updatedAt` here
        // pushed an old chat to the top of Recent Chats.
        conversation.folderId = folder?.id
        save()
    }

    // MARK: - Clear All Data

    func clearAllData() {
        // Delete all conversations (and their attachment files; archived
        // branches go with their conversation)
        let hadPrivateOnDisk = conversations.contains { $0.isIncognito && !isInPrivateStore($0) }
        for conversation in conversations {
            deleteAttachmentFiles(for: conversation)
            context(of: conversation)?.delete(conversation)
        }
        forgetPrivateFiles(nil)

        // Summaries of older turns and everything the folders had as
        // projects are conversation data too.
        ChatContextStore.shared.removeAll()
        ProjectStore.shared.deleteAll()

        // Delete all folders
        for folder in folders {
            modelContext?.delete(folder)
        }

        save()

        // Sweep any orphaned attachment files - the files, never the folder.
        // Removing the folder (created once per process) meant every photo
        // attached until the next launch was silently never written.
        do {
            var allRemoved = true
            for name in try FileManager.default.contentsOfDirectory(atPath: imagesDirectoryURL.path) {
                if !removeFile(at: imagesDirectoryURL.appendingPathComponent(name)) { allRemoved = false }
            }
            if !allRemoved { report(.fileNotDeleted) }
        } catch {
            Self.log.error("Could not list the images directory to clear it: \(String(describing: error), privacy: .public)")
            report(.fileNotDeleted)
        }

        // A copy of the store kept after a migration that did not add up
        // holds the same conversations: "delete everything" includes it.
        if let storeURL { StoreUpgradeGuard.removeBackup(for: storeURL) }

        // Unsent drafts are conversation text too.
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("draft.") {
            defaults.removeObject(forKey: key)
        }

        conversations.removeAll()
        folders.removeAll()
        if hadPrivateOnDisk { scrubStoreOnDisk() }
    }
}
