//
//  SystemOpen.swift
//  AIGoodbye
//
//  Opening one of the user's things when the system asks for it: a tapped
//  Spotlight result, "Open my chat ..." said to Siri, a shortcut that
//  starts a chat with a prompt.
//
//  Such a request can arrive at any moment: before storage is ready (a
//  cold launch from Spotlight), behind the Face ID lock (with the lock on,
//  the app is always locked when it comes forward), or with a sheet up.
//  So it is kept, and carried out once the user can see the result. It is
//  never a way around the lock: nothing is opened until the app is
//  unlocked, and a request left waiting too long is dropped rather than
//  sprung on someone much later.
//

import AppIntents
import Combine
import CoreSpotlight
import SwiftUI
import UIKit

/// A chat to start from outside the app.
nonisolated struct StartChatRequest: Equatable, Sendable {
    var prompt: String
    var folderId: UUID?
    var personaId: UUID?
    var modelId: String?
    /// False leaves the prompt in the composer for the user to send.
    var sends: Bool
}

nonisolated enum SystemOpenRequest: Equatable, Sendable {
    case item(SystemItem)
    case startChat(StartChatRequest)
}

@MainActor
final class SystemOpen: ObservableObject {
    static let shared = SystemOpen()

    /// The request waiting to be carried out, with when it arrived.
    private(set) var pending: (request: SystemOpenRequest, at: Date)?

    /// The running app, when it has a window. A test passes its own
    /// answer, so that a request made in a test opens nothing in the app
    /// the tests are hosted in.
    var appState: () -> AppState? = { AppState.shared }

    /// As long as a widget's deferred route lives (`AppState`): a Face ID
    /// prompt that was cancelled and an unlock much later must not open
    /// something the user has long stopped waiting for.
    static let lifetime: TimeInterval = 10 * 60

    /// What was carried out last, and when. A tapped Spotlight result can
    /// reach the app twice, as the intent that opens the entity and as
    /// the search item's own activity; the second must not put a second
    /// sheet on top of the first.
    private var lastDelivered: (request: SystemOpenRequest, at: Date)?

    /// Keep a request and carry it out now if the user can see the result.
    func request(_ request: SystemOpenRequest, now: Date = Date()) {
        if let last = lastDelivered, last.request == request, now.timeIntervalSince(last.at) < 2 { return }
        pending = (request, now)
        deliverIfReady(now: now)
    }

    /// Whether a request could be carried out right now.
    static func isReady(_ state: AppState?) -> Bool {
        guard let state else { return false }
        return state.isInitialized
            && UserDefaults.standard.bool(forKey: "hasAcceptedTerms")
            && !AppLock.shared.isLocked
    }

    func deliverIfReady(now: Date = Date()) {
        guard let waiting = pending else { return }
        guard now.timeIntervalSince(waiting.at) < Self.lifetime else {
            pending = nil
            return
        }
        guard let state = appState(), Self.isReady(state) else { return }
        pending = nil
        lastDelivered = (waiting.request, now)
        switch waiting.request {
        case .item(let item):
            open(item, in: state)
        case .startChat(let chat):
            Task { await Self.startChat(chat, in: state) }
        }
    }

    // MARK: Opening an item

    private func open(_ item: SystemItem, in state: AppState) {
        switch item {
        case .chat(let id):
            guard let conversation = state.conversationManager.conversations.first(where: { $0.id == id }) else { return }
            // Settings is the one sheet whose flag lives outside the chat
            // screen; behind it the chosen chat would open unseen.
            state.showSettings = false
            state.currentConversation = conversation
            state.dismissSideMenuAfterSelection()
        case .project(let id):
            guard let folder = state.conversationManager.folders.first(where: { $0.id == id }) else { return }
            present(ProjectView(project: ProjectRef(folder)), in: state)
        case .recording(let id):
            guard RecordingStore.shared.recordings.contains(where: { $0.id == id }) else { return }
            present(SystemSheet { RecordingDetailView(recordingId: id) }, in: state)
        case .document(let id):
            guard KnowledgeLibrary.shared.documents.contains(where: { $0.id == id }) else { return }
            // The library has no screen per document: its list is where a
            // document is switched on, read about and removed.
            present(SystemSheet { KnowledgeLibraryView() }, in: state)
        }
    }

    /// Shows `view` as a sheet over whatever is on screen.
    ///
    /// From the topmost view controller, not from a `.sheet` at the root
    /// of the app: SwiftUI shows one sheet per view tree at a time, and a
    /// result tapped while Settings, the recorder or voice mode was up
    /// would wait unseen until that was closed. Nothing is dismissed to
    /// make room, least of all a recorder in the middle of a meeting.
    private func present(_ view: some View, in state: AppState) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        // The app's own window: the lock screen lives in a second one
        // above it (`LockWindowHost`).
        guard let window = scene?.windows.first(where: { $0.windowLevel == .normal && $0.rootViewController != nil }),
              var top = window.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        // An alert is waiting for an answer; a sheet cannot go over it.
        guard !(top is UIAlertController) else { return }

        let content = view
            .environmentObject(state)
            .environment(\.locale, state.settings.appLanguage.locale ?? .current)
        let host = UIHostingController(rootView: content)
        // A sheet, said outright: a full-screen presentation would take
        // the screen below out of the window, and the recorder treats
        // disappearing as being closed (it would discard the recording).
        host.modalPresentationStyle = .pageSheet
        top.present(host, animated: true)
    }

    // MARK: Starting a chat

    /// A new chat with the prompt in it, in the project and with the
    /// persona and model asked for.
    private static func startChat(_ request: StartChatRequest, in state: AppState) async {
        // The chat screen connects its view model to the app when it
        // first appears; on a cold launch that is a moment after storage
        // is ready. Sending before then would go nowhere.
        for _ in 0..<50 where state.chatViewModel.appState == nil {
            // Harmless `try?`: nothing cancels this task.
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard state.chatViewModel.appState != nil else { return }

        if let modelId = request.modelId,
           let model = state.engine.availableChoices.first(where: { $0.id == modelId }) {
            state.engine.select(model)
        }
        if let personaId = request.personaId, PersonaStore.shared.all.contains(where: { $0.id == personaId }) {
            PersonaStore.shared.selectedId = personaId
        }

        let folderId = request.folderId.flatMap { id in
            state.conversationManager.folders.contains { $0.id == id } ? id : nil
        }
        if let folderId {
            state.currentConversation = state.conversationManager.createConversation(folderId: folderId)
        } else {
            state.createNewConversation()
        }
        state.showSettings = false
        state.dismissSideMenuAfterSelection()
        // Switch conversations first: loading one clears the composer.
        state.chatViewModel.loadConversation(state.currentConversation)
        await Task.yield()
        state.chatViewModel.inputText = request.prompt
        if request.sends {
            await state.chatViewModel.sendMessage()
        }
    }
}

/// A screen that normally sits inside a navigation stack, shown on its own
/// as a sheet: given the stack, and a way to close it that does not depend
/// on swiping (VoiceOver, a pointer on the Mac).
private struct SystemSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                // Nothing is confirmed on these screens: the system's close
                // button, as on every sheet that only shows (X-06), not a
                // checkmark called "Done".
                .toolbar { DSCloseToolbarItem { dismiss() } }
        }
    }
}

// MARK: - The app's root

/// Attached once, to the root of the app's window: receives what the
/// system sends (a tapped Spotlight result), starts the system
/// integration when storage is ready, carries out waiting requests when
/// the app is unlocked or comes forward, and tells Siri which chat is on
/// screen.
struct SystemIntegrationRoot: ViewModifier {
    @ObservedObject var appState: AppState
    @ObservedObject private var lock = AppLock.shared
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                      let item = SystemItem(spotlightIdentifier: identifier) else { return }
                SystemOpen.shared.request(.item(item))
            }
            .onChange(of: appState.isInitialized, initial: true) { _, ready in
                guard ready else { return }
                SystemIntegration.shared.start(with: appState)
                SystemOpen.shared.deliverIfReady()
            }
            .onChange(of: lock.isLocked) { _, locked in
                if !locked { SystemOpen.shared.deliverIfReady() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { SystemOpen.shared.deliverIfReady() }
            }
            // "What does this say?" asked of Siri while a chat is open:
            // the system learns which chat is on screen and can ask for
            // its text (`ChatEntity`'s transfer representation). Never a
            // private chat, and nothing while the app is locked.
            .appEntityIdentifier(onScreenChat)
    }

    private var onScreenChat: EntityIdentifier? {
        guard !lock.isLocked, let chat = appState.currentConversation,
              !chat.isIncognito, chat.messageCount > 0 else { return nil }
        return EntityIdentifier(for: ChatEntity.self, identifier: chat.id)
    }
}
