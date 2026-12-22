//
//  IntentContent.swift
//  AIGoodbye
//
//  Where Siri, Shortcuts and Spotlight read the app's content from, and the
//  one rule for what may leave the app for the system.
//
//  An intent can run in a process the user never opened: Shortcuts resolves
//  "the chat named X" in the background, with no scene and so no AppState.
//  Everything else in the app reaches the conversations through AppState.
//  Here they come from whichever store is open: the app's own when it is
//  running, otherwise one opened for the occasion and let go of again as
//  soon as the app's own exists.
//

import Foundation

// MARK: - What may leave the app

/// What the system may be given, decided in one place.
///
/// Two different things leave the app. An answer to a request the user
/// makes right now (a search in Shortcuts, "get the transcript of ...") is
/// read once and gone. A title handed to the system to keep (the Spotlight
/// index, the suggestions Siri and the Shortcuts pickers show, the names in
/// "Open my chat ..." phrases) stays there after the app is closed and
/// locked. The second needs more than the first.
nonisolated struct SystemExposure: Equatable, Sendable {
    /// The terms were accepted, so the app's storage exists.
    var termsAccepted: Bool
    /// The Face ID lock is engaged right now.
    var isLocked: Bool
    /// The Face ID lock is switched on, engaged or not.
    var lockEnabled: Bool
    /// The "Show in Spotlight" setting.
    var showInSpotlight: Bool

    /// Content may be read out for a request made now: never behind the
    /// lock, where anyone holding the phone could ask.
    var allowsReading: Bool { termsAccepted && !isLocked }

    /// Titles may be handed to the system to keep. Never with the lock
    /// switched on, even while the app happens to be unlocked: what is
    /// published then is still on show after the app locks again.
    var allowsPublishing: Bool { termsAccepted && !lockEnabled && showInSpotlight }

    /// Nothing held back; for tests and previews.
    static let open = SystemExposure(termsAccepted: true, isLocked: false, lockEnabled: false, showInSpotlight: true)

    @MainActor
    static var live: SystemExposure {
        SystemExposure(
            termsAccepted: UserDefaults.standard.bool(forKey: "hasAcceptedTerms"),
            isLocked: AppLock.shared.isLocked,
            lockEnabled: AppLock.shared.isEnabled,
            showInSpotlight: EngineHost.shared.settings.showInSpotlight
        )
    }
}

// MARK: - The stores

/// The stores an intent or the Spotlight index reads, as one value, so the
/// same code runs on the app's stores and on a test's.
@MainActor
struct SystemContent {
    var conversations: ConversationManager
    var recordings: RecordingStore
    var library: KnowledgeLibrary
    var projects: ProjectStore
    var personas: PersonaStore
    var memory: MemoryStore
    /// The models a shortcut may name: the ones that can answer now.
    var models: [AIModel]
    var exposure: SystemExposure
    /// The text of a library document (`DocumentIndex.fullText`).
    var documentText: @Sendable (UUID) async -> String? = { await DocumentIndex.shared.fullText(for: $0) }

    /// A test puts its own stores here and every intent's `perform()` then
    /// works on those, not on what the host app has saved on the Simulator.
    static var override: SystemContent?

    /// The app's content. Waits for the conversation store when the app
    /// is in the middle of starting.
    static func current() async -> SystemContent {
        if let override { return override }
        let exposure = SystemExposure.live
        let engine = EngineHost.shared.engine
        return SystemContent(
            conversations: await LiveConversations.manager(termsAccepted: exposure.termsAccepted),
            recordings: .shared,
            library: .shared,
            projects: .shared,
            personas: .shared,
            memory: .shared,
            models: IntentAnswering.usableModels(engine),
            exposure: exposure
        )
    }

    var folders: [Folder] { conversations.folders }

    func folderName(_ id: UUID?) -> String? {
        guard let id else { return nil }
        return conversations.folders.first { $0.id == id }?.name
    }

    /// Chats the system may know about: never one the user marked private.
    var visibleConversations: [Conversation] {
        conversations.conversations.filter { !$0.isIncognito }
    }
}

/// The conversation store for an intent: the app's when there is one.
@MainActor
enum LiveConversations {
    /// Opened for an intent that ran before the app had a scene. Read
    /// only in practice: everything that writes a chat opens the app first.
    private static var background: ConversationManager?

    static func manager(termsAccepted: Bool) async -> ConversationManager {
        if let state = AppState.shared {
            // The app is starting: its store opens in the first moments
            // of the launch. Wait for it rather than open a second one
            // beside it, which would then show a stale list.
            if termsAccepted {
                for _ in 0..<40 where !state.isInitialized {
                    // Harmless `try?`: a cancelled sleep only ends the wait.
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            if state.conversationManager.isStoreLoaded || !termsAccepted {
                background = nil
                return state.conversationManager
            }
        }
        // Before the terms are accepted there is no store to open, and
        // creating one here would run the first-launch work behind the
        // user's back: an empty list is the truth.
        guard termsAccepted else { return ConversationManager() }
        if let background { return background }
        let manager = ConversationManager()
        await manager.initialize()
        background = manager
        return manager
    }
}

// MARK: - Failures an intent reports

/// What an intent says when it cannot do what was asked. Each one names
/// what to do next: Siri reads these aloud to someone who cannot see why.
nonisolated enum IntentFailure: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case locked
    case notSetUp
    case chatNotFound
    case projectNotFound
    case recordingNotFound
    case documentNotFound
    case noRecordings
    case emptyText
    case noTranscript
    case summaryNeedsApp
    case modelNotReady(String)
    case noteNotSaved

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .locked:
            return "AiGoodbye is locked. Open the app and unlock it, then try again."
        case .notSetUp:
            return "Open AiGoodbye once to finish setting it up, then try again."
        case .chatNotFound:
            return "That chat is no longer in AiGoodbye."
        case .projectNotFound:
            return "That project is no longer in AiGoodbye."
        case .recordingNotFound:
            return "That recording is no longer in AiGoodbye."
        case .documentNotFound:
            return "That document is no longer in the AiGoodbye library."
        case .noRecordings:
            return "There are no recordings in AiGoodbye yet."
        case .emptyText:
            return "There was no text to work with."
        case .noTranscript:
            return "This recording has no transcript. Open it in AiGoodbye to transcribe the audio."
        case .summaryNeedsApp:
            return "This recording has no summary yet, and it is too long to summarize from here. Open it in AiGoodbye and tap Summarize."
        case .modelNotReady(let name):
            return "\(name) is not ready on this device. Download it in AiGoodbye, or leave the model out."
        case .noteNotSaved:
            return "The note couldn't be saved. It may be empty."
        }
    }
}
