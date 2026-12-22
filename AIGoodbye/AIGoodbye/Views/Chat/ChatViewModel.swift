//
//  ChatViewModel.swift
//  AIGoodbye
//
//  The chat screen's state: the messages on screen, the composer, the
//  attachment waiting to be sent and the answer in flight.
//
//  Moved out of ChatView.swift for 4.0 with no change in behaviour. The
//  stored state lives here; what the model does with it is in the
//  extension files:
//
//    ChatViewModel+Send.swift         sending a turn and finishing it
//    ChatViewModel+Attachments.swift  photos and their files
//    ChatViewModel+Documents.swift    documents and scans
//    ChatViewModel+Downloads.swift    download consent, pause and resume
//    ChatViewModel+Retry.swift        stop, retry, regenerate, background
//    ChatViewModel+Composer.swift     several attachments in one message
//    ChatViewModel+Editing.swift      edit and resend, versions of a message
//    ChatViewModel+Variants.swift     versions of an answer
//    ChatViewModel+Details.swift      sources, details, speed
//    ChatViewModel+Incognito.swift    private chats
//
//  Members those files share are internal rather than private for that
//  reason alone; nothing outside the view model should write them.
//

import SwiftUI
import Combine
import UIKit

// MARK: - Chat View Model

@MainActor
class ChatViewModel: ObservableObject {

    struct ErrorBanner: Equatable {
        let message: String
        let canRetry: Bool
    }

    struct ConsentRequest: Identifiable {
        let id = UUID()
        let model: AIModel
        let reason: String
    }

    struct PendingRequest {
        let prompt: String
        let displayMessage: String
        let hiddenContext: String?
        let image: UIImage?
        let imageId: UUID?
        let attachmentType: AttachmentType?
        var persistUserMessage: Bool
        var documentId: UUID? = nil
        /// Extra material for THIS generation only (never persisted).
        var transientContext: String? = nil
        /// The answer this request regenerates. It stays saved - and comes
        /// back on screen after a failure, a Stop before the first token or a
        /// declined download - until a non-empty replacement exists.
        var replacingMessageId: UUID? = nil
        /// For a spoken question, the language it was spoken in. It decides
        /// the answer's language instead of a guess from the words.
        var spokenLanguage: AppLanguage? = nil
        /// "Look Up Online" was chosen for this message in the composer's
        /// tools menu: look what it asks about up online (only ever with the online lookup
        /// switched on in Settings, see `OnlineLookup`).
        var lookUp: Bool = false
        /// "Try Again with Another Model": the model that answers this
        /// one request, whatever is selected for the chat. Nil is the
        /// chat's own model (`ChatEngine.route`).
        var answeringModel: AIModel? = nil
    }

    /// What each chat has learned about the people in it (see `PeopleGuard`).
    /// In memory only: after a relaunch a chat starts fresh, and the probe
    /// asks again.
    var peopleStates: [UUID: PeopleState] = [:]
    /// The key for a chat that has no conversation yet.
    static let unsavedChatKey = UUID()

    @Published var messages: [Message] = []
    @Published var inputText = ""
    @Published var isGenerating = false
    @Published var streamingText: String?
    @Published var pendingImage: UIImage?
    @Published var pendingImageId: UUID?
    @Published var pendingDocumentName: String?
    @Published var pendingDocumentContent: String?
    @Published var pendingDocumentId: UUID? {
        didSet {
            // A document picked in a private chat is on disk before it is
            // sent (its text and its name). Noted, so that a launch after
            // a crash deletes it at once (`removePrivateLeftovers`).
            guard let id = pendingDocumentId, let appState, appState.isInPrivateChat else { return }
            appState.conversationManager.notePrivateFiles([id])
        }
    }
    @Published var errorBanner: ErrorBanner?
    @Published var consentRequest: ConsentRequest?
    /// A file could not be attached and the composer says so
    /// (`presentImportError`).
    var showingImportError: Bool { composer.attachmentFailure != nil }
    /// Shown briefly when something is added to private memory (or could
    /// not be, because memory is off). Spoken too: the notice appears above
    /// the composer, far from VoiceOver's focus.
    @Published var memoryNotice: String? {
        didSet {
            if let memoryNotice, memoryNotice != oldValue { Self.announce(memoryNotice) }
        }
    }
    /// Facts the app offers to remember, by the user message they were
    /// found in: the row under that message ("Remember: ...? Save / Not
    /// now"). In memory only; an offer nobody took is gone after a relaunch.
    @Published var memorySuggestions: [UUID: [MemoryExtractor.Suggestion]] = [:]
    /// The first message the model still reads word for word; the ones
    /// before it are in the summary of this chat's older turns. The
    /// "earlier messages summarized" marker stands in front of it.
    @Published var summaryMarkerMessageId: UUID?
    /// "Look Up Online" in the composer's tools menu: the next message
    /// is looked up online.
    @Published var lookUpNextMessage = false
    // feat/chat-ui: several attachments, the message being edited and the
    // composer's notices (ChatViewModel+Composer.swift, +Editing.swift).
    @Published var composer = ChatComposerState()
    /// What the model's session for this chat was started with: the
    /// system prompt's signature, the model, and where its history
    /// begins. A turn whose prompt differs starts a new session.
    var sessionKey: String?
    /// What the running session was sent with its messages, besides its
    /// instructions: notes and documents that can be deleted while the
    /// session lives (see `SessionMaterial`).
    var sessionMaterial = SessionMaterial()
    /// Whether the last turn of a chat read the documents attached to
    /// it, by the chat's id: the next message may be a follow-up to it
    /// that shares no word with them ("And who do I ask?", see
    /// `DocumentRelevance`). In memory only; after a relaunch the turn
    /// before counts as one about the documents when it brought one.
    var documentTurns: [UUID: Bool] = [:]
    /// How an online lookup reaches the network. The app's own session;
    /// tests answer its requests from a table.
    var lookupTransport: OnlineLookup.Transport = .live
    /// Where the Online lookup and iCloud sync switches are read. The
    /// app's settings; a test has its own, so that it turns no switch the
    /// other tests (or the app it runs in) can see.
    var switches: UserDefaults = .standard
    /// Whether the model knows who or what a question is about, asked on
    /// the side before an online lookup (`modelKnows`). Nil is the routed
    /// model itself; a test answers in its place, since the Simulator has
    /// no model to ask.
    var knowsSubject: ((String) async -> Bool?)?
    /// The index over earlier chats and what it was built from (see
    /// `recalledExchanges`).
    var recallIndex: ChatRecall.Index?
    var recallFingerprint: Int?

    /// The answer that just finished in the chat on screen - not one loaded
    /// with a chat, whose arrival also grows `messages`. The view moves
    /// VoiceOver to it and considers asking for a rating.
    @Published private(set) var lastCompletedAnswerId: UUID?
    /// Whether that answer ran to the end (not stopped, not a partial).
    private(set) var lastAnswerFinishedNormally = false

    /// The send path's one way to set the two above, so they stay
    /// `private(set)` with that path in another file.
    func markAnswerCompleted(_ id: UUID, finishedNormally: Bool) {
        lastAnswerFinishedNormally = finishedNormally
        lastCompletedAnswerId = id
    }

    /// Which of the app's own answers the answer saved last was, and nil
    /// when the model wrote it. In memory only, and read by nothing yet.
    private(set) var lastAnswerSource: (messageId: UUID, kind: AppAnswer.Kind?)?

    /// Called once for every answer saved, with the responder that gave it
    /// (see `AnswerPipeline`) or nil for the model's. A seam for 4.0: the
    /// "answered by the app" mark and an answer's citations are stored
    /// from here once a message can carry them.
    func noteAnswerSource(_ kind: AppAnswer.Kind?, for messageId: UUID) {
        lastAnswerSource = (messageId, kind)
    }

    /// True while Vision is reading a scan or an image-only PDF.
    @Published var isRecognizingText = false
    /// 0...1 through a multi-page scan.
    @Published var scanProgress: Double = 0
    /// A scan that worked but left something out.
    @Published var scanNotice: String?
    /// Set when the consent sheet is closing because the user approved, so
    /// its dismissal isn't mistaken for a decline.
    var consentApproved = false
    /// Guards against two overlapping Clear Chat runs, the second of which
    /// would delete already-deleted objects.
    private var isClearing = false

    var appState: AppState?
    var currentConversationId: UUID?
    var imageCache: [UUID: UIImage] = [:]
    var generationTask: Task<Void, Never>?
    /// Identifies the run that owns `isGenerating`, `streamingText` and
    /// `generationTask` (see `perform`).
    var generationToken: UUID?
    var lastRequest: PendingRequest?
    /// A download paused from the chip (`pauseDownload`); Resume continues it.
    @Published var pausedDownload: AIModel?
    /// Waits for a model still downloading after this chat's turn stopped,
    /// then asks the question (`answerWhenModelLoads`).
    var modelWaitTask: Task<Void, Never>?
    /// Set when `pauseForBackground` cut an answer short, so the user is
    /// told why on return instead of finding a half answer with no reason.
    var backgroundStoppedAnswer = false

    // MARK: - Conversation loading

    func loadConversation(_ conversation: Conversation?) {
        guard conversation?.id != currentConversationId else {
            // First appearance (and a cold launch that stays on "New Chat"):
            // nothing switched, but the draft saved for this chat still has
            // to come back.
            adoptDraftIfNeeded()
            return
        }

        // feat/chat-ui: an edit in progress, extra attachments and a
        // private chat end with the chat (ChatViewModel+Incognito.swift).
        // Before the draft is saved: an edit must not be kept as one.
        leaveConversation(currentConversationId)

        // The half-written message belongs to the chat it was typed in.
        // Carried along, it was sent to whichever chat was opened next.
        saveDraft()

        stopGeneration()
        // Released here, not left to the cancelled task's finalizer: that
        // can be seconds away when it is parked in retrieval or a model
        // load, and meanwhile the new chat showed the old one's partial
        // answer, its typing dots and a Stop button, and ignored Send.
        // The token keeps that finalizer away from this chat's state.
        streamingText = nil
        isGenerating = false
        generationTask = nil
        generationToken = nil
        messages.removeAll()
        // Bitmaps from every chat visited used to accumulate here until a
        // memory warning. `getImage` refills from disk on demand.
        imageCache.removeAll()
        pendingImage = nil
        pendingImageId = nil
        pendingDocumentName = nil
        pendingDocumentContent = nil
        // Never carry a pending document into a different conversation.
        if let staleDoc = pendingDocumentId {
            Task { await DocumentIndex.shared.removeDocument(staleDoc) }
            pendingDocumentId = nil
        }
        errorBanner = nil
        consentRequest = nil
        lastRequest = nil
        modelWaitTask?.cancel()
        modelWaitTask = nil
        // An offer to remember belongs to the chat it was made in, and
        // so does "Look Up Online".
        memorySuggestions.removeAll()
        lookUpNextMessage = false
        currentConversationId = conversation?.id
        restoreDraft()

        // Sessions rebuild lazily on the next message.
        appState?.engine.resetSessions()
        sessionKey = nil

        if let conversation = conversation {
            messages = conversation.messages.sorted { $0.timestamp < $1.timestamp }
            loadCachedImages(for: conversation)
        }
        restoreSummaryMarker()
    }

    // MARK: - Drafts

    /// Longest draft kept. A pasted article is not a draft worth persisting.
    private static let draftLimit = 4000
    /// True once `inputText` holds the draft of `currentConversationId`, so
    /// an empty composer is never written over a draft that was not loaded.
    private var draftAdopted = false

    /// `"draft.<conversation id>"`, or `"draft.new"` before a chat exists.
    /// Shared with ConversationManager, which removes it with the chat.
    nonisolated static func draftKey(for conversationId: UUID?) -> String {
        conversationId.map { "draft.\($0.uuidString)" } ?? "draft.new"
    }

    /// Writes the composer to the open chat's draft (or clears it when
    /// empty). Called on a switch and when the app goes to the background.
    func saveDraft() {
        guard draftAdopted else { return }
        // A chat deleted while open: its key was removed with it, and
        // writing here would bring it back as an orphan.
        if let id = currentConversationId,
           appState?.conversationManager.conversations.contains(where: { $0.id == id }) != true {
            return
        }
        // A private chat's draft stays in the composer and is never
        // written: UserDefaults is a file on disk, and the app going to
        // the background must not put a half-written private message
        // into it.
        if appState?.isInPrivateChat == true, currentConversationId == appState?.currentConversation?.id { return }
        let key = Self.draftKey(for: currentConversationId)
        if inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(String(inputText.prefix(Self.draftLimit)), forKey: key)
        }
    }

    private func restoreDraft() {
        draftAdopted = true
        inputText = UserDefaults.standard.string(forKey: Self.draftKey(for: currentConversationId)) ?? ""
    }

    private func adoptDraftIfNeeded() {
        guard !draftAdopted else { return }
        draftAdopted = true
        // Text placed here before the first load (a share) wins over a draft.
        guard inputText.isEmpty else { return }
        inputText = UserDefaults.standard.string(forKey: Self.draftKey(for: currentConversationId)) ?? ""
    }

    private func loadCachedImages(for conversation: Conversation) {
        for imageId in conversation.attachedImageIds {
            if let imagePath = getImagePath(for: imageId),
               let image = UIImage(contentsOfFile: imagePath.path) {
                imageCache[imageId] = image
            }
        }
    }

    func getImage(for id: UUID) -> UIImage? {
        if let cached = imageCache[id] { return cached }
        // Fall back to disk. Without this, dropping the cache on a memory
        // warning left every image bubble in the open chat permanently
        // blank, because the cache is only refilled when a DIFFERENT
        // conversation is loaded.
        guard let image = UIImage(contentsOfFile: ConversationManager.imagePath(for: id).path) else {
            return nil
        }
        imageCache[id] = image
        return image
    }

    /// History as the model should see it: user/assistant turns only,
    /// with hidden document context substituted in.
    var historyForModel: [(role: String, content: String)] {
        messages
            .filter { $0.role == .user || $0.role == .assistant }
            .map { ($0.role.rawValue, $0.modelFacingContent) }
    }

    /// Says above the composer that a file could not be attached, and why.
    ///
    /// A notice, not an alert. It was an alert, and an alert is modal: on
    /// the Mac a file the sandbox could not read left it standing, and
    /// while it stood New Chat and New Private Chat from the menu did
    /// nothing (they are refused while a modal is up). Nothing about a
    /// file that was not attached has to be answered before going on.
    func presentImportError(_ message: String) {
        composer.attachmentFailure = message
        Self.announce(message)
    }

    /// Copy used to change nothing on screen, so people tapped again and
    /// VoiceOver users heard nothing at all.
    func confirmCopy() {
        if appState?.settings.hapticFeedbackEnabled ?? true {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        Self.announce(L10n.text("Copied"))
    }

    /// VoiceOver users get no other signal that an answer or an error has
    /// arrived: the Send button quietly turns back from Stop, a bubble is
    /// appended below the focus, and a banner is inserted above the composer.
    static func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        AccessibilityNotification.Announcement(text).post()
    }

    // MARK: - Clear

    func clearConversation() {
        guard !isClearing, let target = appState?.currentConversation else { return }
        isClearing = true
        let targetId = target.id
        // Wait for any in-flight answer to actually finish unwinding first.
        // Cancelling alone let the finalizer append a partial answer a
        // second after the user watched the chat empty.
        Task { @MainActor in
            await stopGenerationAndWait()
            defer { isClearing = false }
            // The user may have switched chats during that await. Clearing
            // whatever is on screen NOW would delete a different
            // conversation's messages, images and documents.
            guard appState?.currentConversation?.id == targetId else { return }
            performClear(target)
        }
    }

    private func performClear(_ target: Conversation) {
        // Actually delete the saved messages so the chat stays cleared -
        // including the extracted text of any attached documents, which the
        // user reasonably expects to be gone too.
        do {
            let conversation = target
            // One save for all of them: a save per message froze the app
            // for seconds on a long chat.
            appState?.conversationManager.deleteMessages(Array(conversation.messages))
            let docIds = conversation.attachedDocumentIds
            Task {
                for id in docIds { await DocumentIndex.shared.removeDocument(id) }
            }
            // Delete the photo files too. Forgetting them left every image
            // the user ever attached sitting on disk forever, which is not
            // what "clear this chat" means in an app about privacy.
            for imageId in conversation.attachedImageIds {
                try? FileManager.default.removeItem(at: ConversationManager.imagePath(for: imageId))
            }
            conversation.attachedDocumentIds.removeAll()
            conversation.attachedImageIds.removeAll()
            appState?.conversationManager.updateConversation(conversation)
            // The summary of the older turns is the chat's text too.
            ChatContextStore.shared.remove(conversation.id)
        }
        clearPendingDocument()
        // feat/chat-ui: the edit and the extra attachments go with it.
        chatWasCleared()

        messages.removeAll()
        pendingImage = nil
        pendingImageId = nil
        pendingDocumentName = nil
        pendingDocumentContent = nil
        errorBanner = nil
        imageCache.removeAll()
        // Otherwise "Try Again" - or approving a consent sheet that is still
        // open, or a download finishing - answers into the chat just emptied.
        lastRequest = nil
        consentRequest = nil
        modelWaitTask?.cancel()
        modelWaitTask = nil
        memorySuggestions.removeAll()
        summaryMarkerMessageId = nil
        appState?.engine.resetSessions()
        sessionKey = nil
    }

    // MARK: - Memory

    /// Drop the decoded-image cache. Bitmaps are the largest thing this view
    /// model holds and they can all be read back from disk.
    func releaseMemory() {
        let keep = pendingImageId
        imageCache = imageCache.filter { $0.key == keep }
    }
}
