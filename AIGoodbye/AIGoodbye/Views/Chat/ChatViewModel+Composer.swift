//
//  ChatViewModel+Composer.swift
//  AIGoodbye
//
//  Several attachments in one message: photos and files picked, pasted or
//  dropped together, kept in the composer until Send, and recorded on the
//  message they were sent with.
//
//  The send path (ChatViewModel+Send.swift) still reads one picture and
//  one document from `pendingImage` and `pendingDocument...`: that is what
//  a turn hands the model. Those two slots stay the first picture and the
//  first document; everything attached beyond them waits in
//  `composer.extras`. When the message is saved, `adoptOutgoingAttachments`
//  writes the whole list onto it, so the bubble shows every file and every
//  document takes part in the chat's retrieval.
//

import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import VisionKit

// MARK: - What waits in the composer

/// One file waiting in the composer.
struct ComposerAttachment: Identifiable {
    enum Content {
        case image(UIImage)
        /// A document already stored in DocumentIndex, with the opening of
        /// its text.
        case document(name: String, preview: String?)
    }

    /// The image's future file id, or the document's id in DocumentIndex.
    let id: UUID
    let content: Content

    var isImage: Bool {
        if case .image = content { return true }
        return false
    }

    /// A document's file name; empty for a picture.
    var name: String {
        if case .document(let name, _) = content { return name }
        return ""
    }

    /// The same file as a message stores it.
    var stored: MessageAttachment {
        MessageAttachment(id: id, type: isImage ? .image : .document, name: name)
    }
}

/// What the chat screen keeps besides the view model's original state: the
/// composer's extra attachments, the message being edited and the notices
/// that belong to them. One value, so the view model's stored properties
/// stay in ChatViewModel.swift and this file can still add to them.
struct ChatComposerState {
    /// Attachments beyond the first picture and the first document, in the
    /// order they were added.
    var extras: [ComposerAttachment] = []
    /// The attachments of the message being sent right now, handed to
    /// `adoptOutgoingAttachments` by `sendFromComposer`.
    var outgoing: [ComposerAttachment] = []
    /// Files still being read. Send waits for them: a message sent in
    /// between would go without the file the user just picked.
    var importsInFlight = 0
    /// Said above the composer: the limit was reached, or a file was not
    /// one the app can read.
    var notice: String?

    /// The user's message being edited (ChatViewModel+Editing.swift).
    var editingMessageId: UUID?
    /// What the composer held before the edit began, put back afterwards.
    var draftBeforeEditing = ""

    /// Documents an answer had to do without, said once under the chat
    /// (ChatViewModel+Details.swift).
    var documentWarning: String?
    /// A file that could not be attached, and why
    /// (`ChatViewModel.presentImportError`). Stays until it is dismissed,
    /// the message is sent or the chat is left.
    var attachmentFailure: String?
}

extension ChatViewModel {

    // MARK: - The limit

    /// How many files one message carries. One picture reaches the model
    /// and every document is searched for each question, so a handful is
    /// what a message can make use of; six also still fits one row of the
    /// composer on an iPad and two on a phone.
    nonisolated static let maxAttachments = 6

    /// Everything attached to the message being written: the pictures,
    /// then the documents, each in the order it was added. The same order
    /// the message is sent and shown in.
    var composerAttachments: [ComposerAttachment] {
        var pictures: [ComposerAttachment] = []
        var documents: [ComposerAttachment] = []
        if let image = pendingImage, let id = pendingImageId {
            pictures.append(ComposerAttachment(id: id, content: .image(image)))
        }
        if let name = pendingDocumentName, let id = pendingDocumentId {
            documents.append(ComposerAttachment(id: id, content: .document(name: name, preview: pendingDocumentContent)))
        }
        return pictures + composer.extras.filter(\.isImage) + documents + composer.extras.filter { !$0.isImage }
    }

    var remainingAttachmentSlots: Int {
        max(0, Self.maxAttachments - composerAttachments.count)
    }

    var canAttachMore: Bool { remainingAttachmentSlots > 0 }

    /// What to say when something did not fit.
    nonisolated static func limitMessage(leftOut: Int) -> String {
        leftOut == 1
            ? L10n.text("A message can carry up to \(maxAttachments) attachments. One was left out.")
            : L10n.text("A message can carry up to \(maxAttachments) attachments. \(leftOut) were left out.")
    }

    private func noteLeftOut(_ count: Int) {
        guard count > 0 else { return }
        let message = Self.limitMessage(leftOut: count)
        composer.notice = message
        Self.announce(message)
    }

    // MARK: - Pictures

    /// Adds a picture that is already normalized (the camera's, a pasted
    /// or dropped one). Returns false when the message is full.
    @discardableResult
    func attach(image: UIImage) -> Bool {
        guard canAttachMore else { return false }
        if pendingImage == nil {
            pendingImage = image
            pendingImageId = UUID()
        } else {
            composer.extras.append(ComposerAttachment(id: UUID(), content: .image(image)))
        }
        return true
    }

    /// Photos chosen in the picker, any number of them.
    func addPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        composer.importsInFlight += 1
        defer { composer.importsInFlight -= 1 }
        let chat = currentConversationId
        var failed = 0
        var leftOut = 0
        for item in items {
            guard canAttachMore else {
                leftOut += 1
                continue
            }
            // try?: a photo that cannot be loaded is counted and said
            // below; the others still arrive.
            let data = try? await item.loadTransferable(type: Data.self)
            let image = await Self.normalized(data)
            // The chat was switched while the photo loaded: it belongs to
            // the one it was picked in.
            guard currentConversationId == chat else { return }
            if let image {
                attach(image: image)
            } else {
                failed += 1
            }
        }
        noteLeftOut(leftOut)
        if failed == 1 {
            presentImportError(L10n.text("This photo couldn't be loaded. Try a different one."))
        } else if failed > 1 {
            presentImportError(L10n.text("\(failed) photos couldn't be loaded. Try different ones."))
        }
    }

    /// Decoded and brought to attachment size off the main thread, like
    /// every picture that enters the app (`ImageNormalizer`).
    nonisolated static func normalized(_ data: Data?) async -> UIImage? {
        guard let data else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let image = UIImage(data: data) else { return nil }
            return ImageNormalizer.attachment(image)
        }.value
    }

    // MARK: - Documents

    /// Runs one of the importers that fill the document slot
    /// (`processDocuments`, `processSharedFile`, `processScan`) without
    /// losing the document already in it: that one is put aside first,
    /// and what the importer read joins the extras.
    private func importingDocument(_ work: () async -> Void) async {
        composer.importsInFlight += 1
        defer { composer.importsInFlight -= 1 }
        let chat = currentConversationId
        let held = heldDocument()
        if held != nil {
            // Emptied by hand: `clearPendingDocument` inside the importer
            // would delete the stored text of a document that is staying.
            pendingDocumentName = nil
            pendingDocumentContent = nil
            pendingDocumentId = nil
        }
        await work()
        guard let held else { return }
        guard currentConversationId == chat else {
            // Another chat is open now. The held document was this
            // chat's, unsent: its text goes, like any other unsent one.
            Task { await DocumentIndex.shared.removeDocument(held.id) }
            return
        }
        if let id = pendingDocumentId, let name = pendingDocumentName {
            composer.extras.append(
                ComposerAttachment(id: id, content: .document(name: name, preview: pendingDocumentContent)))
        }
        pendingDocumentId = held.id
        pendingDocumentName = held.name
        pendingDocumentContent = held.preview
    }

    private func heldDocument() -> (id: UUID, name: String, preview: String?)? {
        guard let id = pendingDocumentId, let name = pendingDocumentName else { return nil }
        return (id, name, pendingDocumentContent)
    }

    /// Files chosen in the document picker, any number of them.
    func addDocuments(_ urls: [URL]) async {
        var leftOut = 0
        for url in urls {
            guard canAttachMore else {
                leftOut += 1
                continue
            }
            await importingDocument { await processDocuments([url]) }
        }
        noteLeftOut(leftOut)
    }

    /// A scan, beside whatever is attached already.
    func addScan(_ scan: VNDocumentCameraScan) async {
        guard canAttachMore else {
            noteLeftOut(1)
            return
        }
        await importingDocument { await processScan(scan) }
    }

    // MARK: - Paste and drop

    /// What the composer takes from the clipboard or a drop: pictures, and
    /// the kinds of file the document reader understands.
    nonisolated static let droppableTypes: [UTType] = [.image, .pdf, .text, .json, .rtf, .fileURL]

    /// Whether the clipboard holds something `pasteAttachments` can use.
    /// Asks for types only, which does not show the system's paste notice.
    static var clipboardHasAttachments: Bool {
        let board = UIPasteboard.general
        return board.hasImages || board.contains(pasteboardTypes: [UTType.pdf.identifier, UTType.fileURL.identifier])
    }

    /// Everything attachable on the clipboard: several screenshots copied
    /// in Photos, a PDF copied in Files.
    func pasteAttachments() async {
        let providers = UIPasteboard.general.itemProviders
        guard !providers.isEmpty else {
            presentImportError(L10n.text("There is nothing to paste that the app can attach."))
            return
        }
        await importItems(providers)
    }

    /// Pictures and files from the clipboard or a drop, in the order given.
    /// Returns how many were attached.
    @discardableResult
    func importItems(_ providers: [NSItemProvider]) async -> Int {
        composer.importsInFlight += 1
        defer { composer.importsInFlight -= 1 }
        let chat = currentConversationId
        var attached = 0
        var leftOut = 0
        var unreadable = 0
        for provider in providers {
            guard currentConversationId == chat else { return attached }
            guard canAttachMore else {
                leftOut += 1
                continue
            }
            let hasName = !(provider.suggestedName ?? "").isEmpty
            switch Self.attachableKind(of: provider.registeredTypeIdentifiers, hasFileName: hasName) {
            case .text:
                // A selection of text dragged onto the chat: into the
                // text field, where a drop on the field itself puts it.
                if let text = await Self.loadText(from: provider), currentConversationId == chat {
                    inputText += (inputText.isEmpty || inputText.hasSuffix(" ") || inputText.hasSuffix("\n") ? "" : " ") + text
                    attached += 1
                } else {
                    unreadable += 1
                }
            case .image:
                if let image = await Self.loadImage(from: provider), currentConversationId == chat {
                    attach(image: image)
                    attached += 1
                } else {
                    unreadable += 1
                }
            case .document(let typeIdentifier):
                guard let copy = await Self.copyFile(from: provider, typeIdentifier: typeIdentifier) else {
                    unreadable += 1
                    continue
                }
                let before = composerAttachments.count
                if Self.isImageFile(copy) {
                    // A picture dragged out of Files arrives as a file.
                    let image = await Self.normalized(try? Data(contentsOf: copy))
                    if let image, currentConversationId == chat { attach(image: image) }
                } else {
                    await importingDocument { await processSharedFile(copy, displayName: copy.lastPathComponent) }
                }
                // The copy was only for reading. try?: a leftover in the
                // temporary folder is the system's to clear.
                try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
                // The importer says itself why a file could not be read.
                if composerAttachments.count > before { attached += 1 }
            case .none:
                unreadable += 1
            }
        }
        noteLeftOut(leftOut)
        if unreadable > 0, attached == 0, leftOut == 0, !showingImportError {
            presentImportError(L10n.text("The app can attach pictures, PDFs and text files. This isn't one of them."))
        }
        return attached
    }

    enum AttachableKind: Equatable {
        case image
        /// A file to read as a document, loaded as this type.
        case document(typeIdentifier: String)
        /// Words, not a file: they belong in the text field.
        case text
    }

    /// What a pasted or dropped item is to the composer, from the types it
    /// offers. A picture first: Photos offers an image and a file URL for
    /// the same photo. Then the readable document types, and last a bare
    /// file URL, whose extension decides once it is copied.
    ///
    /// - Parameter hasFileName: the item comes with a file name. A text
    ///   file and a dragged selection of text offer the same type; the
    ///   name is what tells them apart.
    nonisolated static func attachableKind(of typeIdentifiers: [String], hasFileName: Bool) -> AttachableKind? {
        let types = typeIdentifiers.compactMap { identifier in UTType(identifier).map { (identifier, $0) } }
        if types.contains(where: { $0.1.conforms(to: .image) }) { return .image }
        let isFile = hasFileName || types.contains { $0.1.conforms(to: .fileURL) }
        for wanted in [UTType.pdf, .rtf, .json, .text] {
            guard let match = types.first(where: { $0.1.conforms(to: wanted) && !$0.1.conforms(to: .url) }) else {
                continue
            }
            if wanted == .text, !isFile { return .text }
            return .document(typeIdentifier: match.0)
        }
        if let file = types.first(where: { $0.1.conforms(to: .fileURL) }) {
            return .document(typeIdentifier: file.0)
        }
        return nil
    }

    private nonisolated static func loadText(from provider: NSItemProvider) async -> String? {
        guard provider.canLoadObject(ofClass: NSString.self) else { return nil }
        let text: String? = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                continuation.resume(returning: object as? String)
            }
        }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    nonisolated static func isImageFile(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    private nonisolated static func loadImage(from provider: NSItemProvider) async -> UIImage? {
        guard provider.canLoadObject(ofClass: UIImage.self) else { return nil }
        let image: UIImage? = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: UIImage.self) { object, _ in
                continuation.resume(returning: object as? UIImage)
            }
        }
        guard let image else { return nil }
        return await Task.detached(priority: .userInitiated) { ImageNormalizer.attachment(image) }.value
    }

    /// The provider's file, copied under its own name into a folder of its
    /// own in the temporary directory. The file the system hands over is
    /// deleted as soon as the handler returns, so the copy is made inside
    /// it. The size limit is the importer's (`processSharedFile`).
    private nonisolated static func copyFile(from provider: NSItemProvider, typeIdentifier: String) async -> URL? {
        let suggested = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                let folder = FileManager.default.temporaryDirectory
                    .appendingPathComponent("attach-" + UUID().uuidString, isDirectory: true)
                let name = fileName(suggested: suggested, source: url)
                let destination = folder.appendingPathComponent(name)
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: url, to: destination)
                    continuation.resume(returning: destination)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// The name to show for a pasted or dropped file: the one the source
    /// app suggests, with the extension of the file that arrived (a
    /// suggested name often has none, and the reader picks its decoder by
    /// extension).
    nonisolated static func fileName(suggested: String?, source: URL) -> String {
        let fallback = source.lastPathComponent
        guard let suggested = suggested?.trimmingCharacters(in: .whitespacesAndNewlines), !suggested.isEmpty else {
            return fallback
        }
        let safe = suggested.replacingOccurrences(of: "/", with: "-")
        let ext = source.pathExtension
        if ext.isEmpty || (safe as NSString).pathExtension.lowercased() == ext.lowercased() { return safe }
        return safe + "." + ext
    }

    // MARK: - Removing

    /// Takes one attachment out of the composer. When it was the first
    /// picture or the first document, the next of its kind moves up: the
    /// first picture is the one the model sees.
    func removeAttachment(_ id: UUID) {
        if pendingImageId == id {
            if let next = composer.extras.firstIndex(where: \.isImage),
               case .image(let image) = composer.extras[next].content {
                pendingImage = image
                pendingImageId = composer.extras[next].id
                composer.extras.remove(at: next)
            } else {
                pendingImage = nil
                pendingImageId = nil
            }
        } else if pendingDocumentId == id {
            // Never sent: its stored text goes too.
            clearPendingDocument()
            if let next = composer.extras.firstIndex(where: { !$0.isImage }),
               case .document(let name, let preview) = composer.extras[next].content {
                pendingDocumentId = composer.extras[next].id
                pendingDocumentName = name
                pendingDocumentContent = preview
                composer.extras.remove(at: next)
            }
        } else if let index = composer.extras.firstIndex(where: { $0.id == id }) {
            let removed = composer.extras.remove(at: index)
            if !removed.isImage {
                Task { await DocumentIndex.shared.removeDocument(removed.id) }
            }
        }
        if canAttachMore { composer.notice = nil }
    }

    /// Drops the extras with the chat they were added in, stored text
    /// included: an unsent document must not stay on disk. (The first
    /// picture and document are cleared by `loadConversation` itself.)
    func discardExtraAttachments() {
        let documents = composer.extras.filter { !$0.isImage }.map(\.id)
        composer.extras.removeAll()
        composer.outgoing.removeAll()
        composer.notice = nil
        guard !documents.isEmpty else { return }
        Task {
            for id in documents { await DocumentIndex.shared.removeDocument(id) }
        }
    }

    // MARK: - Sending

    /// Whether Send has something to send and nothing left to wait for.
    var composerCanSend: Bool {
        guard !isGenerating, composer.importsInFlight == 0, !isRecognizingText else { return false }
        if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        // An edit needs words: the attachments are the original's.
        return composer.editingMessageId == nil && !composerAttachments.isEmpty
    }

    /// The composer's Send: an edited message goes out as a new version of
    /// the original, anything else as a new message with all its
    /// attachments.
    func sendFromComposer() async {
        guard composerCanSend else { return }
        if composer.editingMessageId != nil {
            await sendEditedMessage()
            return
        }
        composer.notice = nil
        // Pictures first, as the stored pair of earlier versions has it: a
        // message with a picture and a document was always "an image
        // message" to the code that reads the pair.
        composer.outgoing = composerAttachments
        composer.extras.removeAll()
        await sendMessage()
        // Still there: nothing was saved (no app state yet). Back into the
        // composer with them, not into thin air.
        if !composer.outgoing.isEmpty {
            let unsent = composer.outgoing
            composer.outgoing.removeAll()
            putBack(unsent)
        }
    }

    /// Attachments back into the composer, the first picture and the
    /// first document into the slots the send path reads.
    private func putBack(_ attachments: [ComposerAttachment]) {
        for attachment in attachments {
            switch attachment.content {
            case .image(let image) where pendingImage == nil:
                pendingImage = image
                pendingImageId = attachment.id
            case .document(let name, let preview) where pendingDocumentId == nil:
                pendingDocumentId = attachment.id
                pendingDocumentName = name
                pendingDocumentContent = preview
            default:
                composer.extras.append(attachment)
            }
        }
    }

    /// Called by the send path once the user's message is saved: records
    /// every attachment on it, writes the extra pictures to disk and
    /// enters the extra documents in the chat, where each later question
    /// searches them.
    func adoptOutgoingAttachments(for message: Message, in conversation: Conversation) {
        let outgoing = composer.outgoing
        composer.outgoing.removeAll()
        guard !outgoing.isEmpty else { return }
        message.attachments = outgoing.map(\.stored)
        for attachment in outgoing {
            switch attachment.content {
            case .image(let image):
                // The first picture is written by the send path itself.
                guard attachment.id != message.attachmentId else { continue }
                imageCache[attachment.id] = image
                saveImage(image, withId: attachment.id)
                if !conversation.attachedImageIds.contains(attachment.id) {
                    conversation.attachedImageIds.append(attachment.id)
                }
            case .document:
                if !conversation.attachedDocumentIds.contains(attachment.id) {
                    conversation.attachedDocumentIds.append(attachment.id)
                }
            }
        }
        // Saved now, with the message: an attachment only in memory would
        // be swept as an orphan at the next launch.
        appState?.conversationManager.updateConversation(conversation)
    }
}
