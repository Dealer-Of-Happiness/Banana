//
//  AIGoodbyeApp.swift
//  AiGoodbye - aigoodbye.ai
//
//  Say goodbye to monthly subscriptions, sharing your private data,
//  and requiring internet connection.
//
//  v3.0: the app opens straight into chat. Models load lazily; on devices
//  with Apple Intelligence, chatting works instantly with no download.
//

import SwiftUI
import SwiftData
import Combine

/// What only an application delegate is told: that a background download
/// the system carried on with after the app was suspended, or ended, has
/// finished.
///
/// A model's weights travel on a background URLSession (`FileDownload`).
/// When the big file is done and the app is not running, iOS starts the
/// app in the background and calls this. The app then takes the file
/// over, checks it, and marks the model installed (`MLXService
/// .resumeInterruptedDownloads`), so the model is simply there the next
/// time the user looks, instead of "Not downloaded" until they tap
/// Download a second time.
final class AppDelegate: UIResponder, UIApplicationDelegate {
    #if targetEnvironment(macCatalyst)
    /// The Mac's File menu comes with Duplicate, Move, Rename and Export
    /// As, which are for document windows. This window is not a document,
    /// and they sat there doing nothing (the rest of the menu bar is in
    /// MacCommands.swift; this group SwiftUI's commands cannot reach).
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }
        builder.remove(menu: .document)
    }
    #endif

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        // Held until the file has been taken over and checked: iOS
        // suspends the app again the moment this is called.
        BackgroundSessionEvents.hold({ completionHandler() }, for: identifier)
        Task { @MainActor in
            if FileDownload.isLive(identifier) {
                // A download running in this process owns the session and
                // gets the events itself (the app was only suspended). Give
                // it the delivery and a few seconds for the checksum.
                for _ in 0..<20 where !BackgroundSessionEvents.wasDelivered(identifier) {
                    // Harmless `try?`: nothing cancels this task.
                    try? await Task.sleep(for: .seconds(1))
                }
                try? await Task.sleep(for: .seconds(6))
            } else {
                // The app was started for this: pick the transfer up. The
                // file is moved into place and checked, and what is still
                // missing of the model is fetched.
                await EngineHost.shared.engine.mlx.resumeInterruptedDownloads()
            }
            BackgroundSessionEvents.finished(identifier: identifier)
        }
        // Whatever happens above, iOS gets its answer inside the half
        // minute it allows: a model with more files still to fetch keeps
        // the task above busy for much longer than that, and a session
        // nobody claims would leave the handler waiting for ever.
        Task { @MainActor in
            // Harmless `try?`: nothing cancels this task.
            try? await Task.sleep(for: .seconds(25))
            BackgroundSessionEvents.finished(identifier: identifier)
        }
    }
}

@main
struct AIGoodbyeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()
    @AppStorage("hasAcceptedTerms") private var hasAcceptedTerms = false
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var lock = AppLock.shared

    var body: some Scene {
        WindowGroup {
            LanguageAwareRoot(settings: appState.settings) {
                contentView
            }
            // On a Mac, controls are drawn as on iOS (no effect on iOS).
            .macControlStyles()
            // The app's violet, from its icon, for every control (DesignSystem).
            .tint(DS.Palette.accent)
            // The window's width, for layouts that ask how much room
            // their words have (`@DSRoom`, DesignSystem+Room.swift).
            .dsMeasuresRoom()
            .environmentObject(appState)
            // Spotlight, Siri and Shortcuts: opening what the system
            // asks for, and keeping the search index (`SystemOpen`).
            .modifier(SystemIntegrationRoot(appState: appState))
            // The lock lives in its own window above everything (see
            // LockWindowHost). A SwiftUI cover at the root could not
            // present while any sheet or cover was up - Settings, Search,
            // the recorder - so the lock simply never appeared over them.
            .background(LockWindowHost())
            #if DEBUG
            // UI tests only: a 320 point wide screen, as Display Zoom
            // makes it (`AIG_TEST_WIDTH`, see TestScreenSize.swift).
            .background(TestScreenSize())
            #endif
            #if targetEnvironment(macCatalyst)
            // The window's minimum size, and its size kept for next time.
            .macWindowBehavior()
            #endif
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    // Only on real backgrounding: `.inactive` also fires for
                    // Control Center, banners and the biometric prompt.
                    lock.lockIfNeeded()
                    // The Privacy Center's record must not lose its last
                    // entries to a write that was still waiting its turn.
                    NetworkAudit.shared.saveNow()
                case .active:
                    // A model download the system finished, or is still
                    // running, from before the app was last ended.
                    if hasAcceptedTerms {
                        Task { await appState.engine.mlx.resumeInterruptedDownloads() }
                    }
                    Task { await lock.unlockOnForeground() }
                    // Apple Intelligence can finish downloading its model, or
                    // be switched on in Settings, while the app sits in the
                    // background; without this the app kept saying it was
                    // unavailable until the next cold launch.
                    appState.engine.appleIntelligence.refreshAvailability()
                default:
                    break
                }
            }
            .task { await lock.unlockOnForeground() }
            .task {
                if hasAcceptedTerms {
                    await appState.initialize()
                }
            }
            .onChange(of: hasAcceptedTerms) { _, accepted in
                if accepted {
                    Task { await appState.initialize() }
                }
            }
            // Share sheet, widgets and Control Center all arrive here.
            .onOpenURL { url in
                appState.handleDeepLink(url)
            }
            .onChange(of: scenePhase) { _, phase in
                // Don't hand shared content to a screen the user can't see:
                // behind the terms wall or the lock it would be consumed and
                // silently dropped into an invisible chat.
                if phase == .active, hasAcceptedTerms, !lock.isLocked {
                    appState.consumeSharedContent()
                }
            }
            .onChange(of: lock.isLocked) { _, locked in
                if !locked, hasAcceptedTerms {
                    appState.consumeSharedContent()
                }
            }
            // Give memory back before the system takes the whole app.
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.didReceiveMemoryWarningNotification
            )) { _ in
                appState.releaseMemory()
            }
        }
        // The menu bar on Mac and iPad, and the ⌘-hold shortcut list on an
        // iPad keyboard. Replacing .newItem drops the system's "New Window",
        // which this single-window app has no use for. Routed like a
        // widget's "new" so ChatView reuses an empty chat and focuses the
        // composer. Disabled behind the terms wall and the lock: a key
        // press is no way around Face ID either.
        .commands {
            #if targetEnvironment(macCatalyst)
            // The Mac app has a full menu bar (MacCommands.swift).
            MacCommands()
            #else
            CommandGroup(replacing: .newItem) {
                Button("New Chat") {
                    appState.pendingRoute = .newChat
                }
                .keyboardShortcut("n")
                .disabled(!hasAcceptedTerms || lock.isLocked)
            }
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .macWindowDefaults()
        #endif
    }

    @ViewBuilder
    private var contentView: some View {
        if !hasAcceptedTerms {
            TermsView(hasAcceptedTerms: $hasAcceptedTerms)
        } else {
            // Redacted (placeholder shapes, not `.privacy`, which only acts
            // on views marked privacySensitive - there are none) while
            // locked, and also while merely inactive when the lock is on:
            // the app switcher shows the live window the moment it opens,
            // before `.background` ever fires.
            let hidden = lock.isLocked || (lock.isEnabled && scenePhase != .active)
            MainView()
                .redacted(reason: hidden ? .placeholder : [])
                .disabled(lock.isLocked)
                .accessibilityHidden(lock.isLocked)
        }
    }
}

// MARK: - App lock

/// Hosts the lock screen in a UIWindow above every other window, so it
/// covers sheets, full-screen covers and alerts alike, and is in place
/// synchronously when the app is backgrounded (before the snapshot).
private struct LockWindowHost: UIViewRepresentable {
    func makeUIView(context: Context) -> LockWindowAnchor { LockWindowAnchor() }
    func updateUIView(_ uiView: LockWindowAnchor, context: Context) {}
}

final class LockWindowAnchor: UIView {
    private var lockWindow: UIWindow?
    private var subscription: AnyCancellable?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard lockWindow == nil, let scene = window?.windowScene else { return }
        let lockWindow = UIWindow(windowScene: scene)
        lockWindow.windowLevel = .alert + 1
        lockWindow.backgroundColor = .clear
        lockWindow.rootViewController = UIHostingController(rootView: LockScreen())
        lockWindow.isHidden = true
        self.lockWindow = lockWindow

        // Delivered synchronously (no `receive(on:)`): the lock engages in
        // the `.background` transition and the window must be up before
        // the system takes the app-switcher snapshot.
        subscription = AppLock.shared.$isLocked
            .sink { [weak self, weak lockWindow] locked in
                guard let lockWindow else { return }
                if locked {
                    lockWindow.makeKeyAndVisible()
                } else {
                    lockWindow.isHidden = true
                    self?.window?.makeKey()
                }
            }
    }
}

private struct LockScreen: View {
    @ObservedObject private var lock = AppLock.shared

    var body: some View {
        // The same layout as every empty state, on the app's own opaque
        // background: nothing of the chats behind it shows through, and
        // the one thing to do is the one button. Centred where it fits;
        // where it does not (the largest text sizes, a phone on its side)
        // it scrolls, so the button is always reachable.
        ViewThatFits(in: .vertical) {
            message
            ScrollView { message }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Palette.background.ignoresSafeArea())
        // This window is not under the app's root view, so it does not
        // inherit the tint set there.
        .tint(DS.Palette.accent)
        .accessibilityElement(children: .contain)
    }

    private var message: some View {
        DSEmptyState(
            systemImage: "lock.fill",
            title: Text("Your chats are locked"),
            message: lock.lastError.map { Text($0) },
            actionTitle: Text("Unlock")
        ) {
            Task { await lock.unlock() }
        }
    }
}

// MARK: - Language-aware root

/// Applies the in-app language choice to the whole view tree, immediately.
/// The `.id` forces a rebuild on change so localized text re-resolves; the
/// AppleLanguages override in SettingsManager covers the next cold launch.
private struct LanguageAwareRoot<Content: View>: View {
    @ObservedObject var settings: SettingsManager
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if let locale = settings.appLanguage.locale {
                content()
                    .environment(\.locale, locale)
            } else {
                content()
            }
        }
        .id(settings.appLanguage)
    }
}

// MARK: - App State

@MainActor
class AppState: ObservableObject {
    /// Set on creation so App Intents (Siri/Shortcuts) can reach the live
    /// engines instead of building a second copy of everything.
    static weak var shared: AppState?

    /// The conversation drawer, in compact width: slides over the chat.
    @Published var showSideMenu = false
    /// The Settings sheet's presentation flag lives here, outside the view
    /// tree that `LanguageAwareRoot` rebuilds on a language change, so
    /// picking a language no longer throws the user out of Settings.
    @Published var showSettings = false
    /// The conversation sidebar, in regular width (iPad, iPhone Duo open,
    /// a wide iPhone Mirroring window): sits beside the chat. Separate from
    /// the drawer on purpose. The two states must not be one flag, or
    /// closing a half-open iPhone Duo with the sidebar showing would land
    /// on the outer display with the drawer thrown open over the chat.
    @Published var showSidebar: Bool = UserDefaults.standard.object(forKey: "showSidebar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showSidebar, forKey: "showSidebar") }
    }
    @Published var currentConversation: Conversation? {
        didSet {
            // Not a private chat's: it will not be there at the next
            // launch, and nothing of it is written anywhere, its id
            // included.
            guard let current = currentConversation, !current.isIncognito else { return }
            UserDefaults.standard.set(current.id.uuidString, forKey: Self.lastConversationKey)
        }
    }
    @Published var isInitialized = false

    /// Which conversation to reopen on the next launch.
    fileprivate static let lastConversationKey = "lastConversationId"

    // Services
    let settings: SettingsManager
    let engine: ChatEngine
    let conversationManager: ConversationManager

    /// Owned here (not by ChatView) so drafts, pending attachments, and an
    /// in-flight answer survive the language-change UI rebuild.
    let chatViewModel = ChatViewModel()

    private var cancellables = Set<AnyCancellable>()

    init() {
        // Shared with App Intents (Siri/Shortcuts), which can run without a
        // scene and therefore without an AppState.
        self.settings = EngineHost.shared.settings
        self.engine = EngineHost.shared.engine
        self.conversationManager = ConversationManager()

        // Views read child-object state through `appState.…`; forward their
        // changes so those views (e.g. the download progress chip, the
        // sidebar list) update.
        engine.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        conversationManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        AppState.shared = self

        // Start recording our own network requests so the Privacy Center can
        // show the user exactly what this app does (and doesn't) send.
        NetworkAudit.begin()

        // A tone and a tap when the chat starts on an answer and when it is
        // done, for people who cannot watch the Send button (`AnswerCues`).
        AnswerCues.shared.follow(chatViewModel.$isGenerating, settings: settings)
    }

    /// When the last memory warning arrived, so a repeat can escalate.
    private var lastMemoryWarning: Date?

    /// Give back everything re-creatable when the system warns us. Without
    /// this, a multi-gigabyte model plus caches means the app is simply
    /// killed - which, mid-recording or mid-answer, costs the user real work.
    func releaseMemory() {
        chatViewModel.releaseMemory()
        Task { await DocumentIndex.shared.purgeCaches() }
        engine.appleIntelligence.dropSession()

        // A 6 GB phone sends memory warnings routinely while a 1.8 GB model
        // is loading or answering - that is normal, not an emergency. Acting
        // on them at that moment achieved nothing useful (the weights are
        // retained by the running generation anyway) and cost a great deal:
        // every warning threw the session away, so the next turn re-read the
        // whole conversation, and a pair of warnings unloaded the weights,
        // so the next turn also reloaded 1.8 GB. From the user's side the
        // first answer simply never came. So: only ever act while idle.
        guard !engine.mlx.isBusy else {
            lastMemoryWarning = Date()
            return
        }

        // Idle: the key-value cache is the cheap thing to give back.
        engine.mlx.dropSession()

        // Escalate only for a genuinely repeated warning while idle, which
        // means something else on the phone needs the memory more.
        let now = Date()
        if let last = lastMemoryWarning, now.timeIntervalSince(last) < 30 {
            engine.mlx.unload()
        }
        lastMemoryWarning = now
    }

    /// Fast, non-blocking startup: prepare storage, then show the app.
    /// Models load lazily on first use, with progress shown inside the chat.
    func initialize() async {
        guard !isInitialized else { return }
        await conversationManager.initialize()
        // Anything the share extension already handed over is attached to no
        // conversation yet, so the sweep must be told to spare it.
        conversationManager.sweepOrphanedDocuments(
            alsoKeep: Set([chatViewModel.pendingDocumentId].compactMap { $0 })
        )
        conversationManager.sweepOrphanedImages()
        conversationManager.sweepEmptyConversations()
        // Backup and sync: put back the safety copy of a
        // restore the app was killed in the middle of, and start iCloud
        // sync when the user has switched it on. Before a conversation is
        // put on screen, so nothing shown is rewritten underneath.
        await UserDataServices.start(with: self)
        // What belonged to chats and folders that no longer exist: the
        // summaries of long chats, and a project's settings and facts.
        // Only with the store open: one that failed to open lists no
        // chats, and that must not read as "everything was deleted".
        if conversationManager.isStoreLoaded {
            ChatContextStore.shared.removeAll(notIn: Set(conversationManager.conversations.map(\.id)))
            ProjectStore.shared.removeProjects(notIn: Set(conversationManager.folders.map(\.id)))
        }
        // The tools' tables of unit, month and place names take a
        // noticeable moment to build on an older iPhone: now, off the
        // main thread, not at the first sum.
        Task.detached(priority: .utility) { Tools.prepare() }
        engine.appleIntelligence.refreshAvailability()
        // feat/chat-ui: a private chat the app was closed on is deleted
        // now, before any chat is restored (ChatViewModel+Incognito.swift).
        ChatViewModel.discardPrivateChats(in: conversationManager)
        #if DEBUG
        // feat/chat-ui: a chat with every new state in it, for UI tests
        // and screenshots (AIG_TEST_CHAT_UI=1).
        await ChatUITestContent.seedIfAsked(into: conversationManager)
        // Sample content for store screenshots (AIG_DEMO=1), before the
        // last-conversation restore so a launch argument can pick the chat.
        if DemoContent.isEnabled { await DemoContent.seed(into: conversationManager) }
        // The recordings the recorder's UI test walks through
        // (AIG_TEST_RECORDINGS=1).
        RecorderTourContent.seedIfAsked()
        // The check that a private chat leaves no bytes, against the real
        // process (AIG_TEST_PRIVATE_MARKER, ci_scripts/private-chat-bytes.sh).
        await PrivateChatProbe.runIfAsked(appState: self)
        // Layout checks from the command line: open with the drawer out.
        if ProcessInfo.processInfo.environment["AIG_OPEN_MENU"] == "1" { showSideMenu = true }
        // ...or straight on a feature screen, as its deep link would.
        if let route = Route(host: ProcessInfo.processInfo.environment["AIG_ROUTE"]) { pendingRoute = route }
        #endif

        // Come back to the conversation the user was actually in. Always
        // cold-starting on a blank chat meant re-opening the drawer and
        // hunting for your own conversation on every single launch.
        if currentConversation == nil,
           let lastId = UserDefaults.standard.string(forKey: Self.lastConversationKey),
           let uuid = UUID(uuidString: lastId),
           let restored = conversationManager.conversations.first(where: { $0.id == uuid }) {
            currentConversation = restored
        }
        isInitialized = true
        // Library entries whose text did not survive a device restore.
        await KnowledgeLibrary.shared.dropMissingDocuments()
        // A share that arrived before storage was ready waited in the inbox.
        if !AppLock.shared.isLocked { consumeSharedContent() }
        #if DEBUG
        // UI tests: an invented CV laid out as a table, attached as a PDF
        // through the same path a shared file takes (AIG_TEST_TABLE_CV=1).
        if ProcessInfo.processInfo.environment["AIG_TEST_TABLE_CV"] == "1", let url = TestDocuments.tableCV() {
            createNewConversation()
            await Task.yield()
            await chatViewModel.processSharedFile(url, displayName: url.lastPathComponent)
        }
        #endif

        // Warm up the weights in the background so the first answer is quick.
        //
        // Only the weights - deliberately not a session. A session built here
        // has empty history, and if the restored conversation finished
        // loading a moment later, the first message found a session already
        // waiting and answered as if the conversation had never happened.
        // The first message builds its own session with the right history.
        //
        // Failures are left to that first message too: it retries the load
        // through the normal path and shows the real reason. Recording a
        // failure here turned a transient launch-time memory squeeze into a
        // permanent "Set up your AI model" chip on a phone with the model
        // fully installed.
        // Never in the Simulator: MLX has no Metal device there and aborts
        // the process the moment it touches one, so this warm-up took the
        // whole app down about twenty seconds after every launch with a
        // downloaded model. The chat path already knows this and echoes.
        //
        // Not on a hot phone or in Low Power Mode either: the warm-up is
        // seconds of GPU and gigabytes of reads the user may never need
        // (they may have opened the app to read a chat or record), and on a
        // phone that is already throttling it only makes things worse. The
        // first message loads the model on demand, as it would anyway.
        Task { [engine] in
            #if !targetEnvironment(simulator)
            let model = engine.selectedModel
            if model.backend == .mlx && model.isDownloaded && !Self.shouldSpareEnergy {
                // Harmless `try?`: see above, the first message retries
                // the load and shows the real reason.
                try? await engine.mlx.loadModel(model)
            }
            #endif
            // After the warm-up, never beside it: one model moves at a
            // time. A download the app was ended in the middle of carries
            // on here without the user doing anything.
            await engine.mlx.resumeInterruptedDownloads()
        }
    }

    /// Low Power Mode, or a phone already at `.serious` / `.critical`
    /// thermal state.
    private static var shouldSpareEnergy: Bool {
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled { return true }
        switch info.thermalState {
        case .serious, .critical: return true
        default: return false
        }
    }

    func createNewConversation() {
        // Reuse an empty chat rather than stacking up identical "New Chat /
        // No messages" rows. Tapping New Chat five times used to leave five
        // permanent empty conversations in the sidebar.
        // (feat/chat-ui: not a private chat. New Chat from inside one
        // leaves it, which deletes it.)
        if let current = currentConversation, current.messages.isEmpty, !current.isIncognito {
            return
        }
        // A store query, not a scan: walking `conversations` read every
        // chat's messages relationship, faulting in each one's full history
        // just to find a blank row.
        if let existingEmpty = conversationManager.emptyRootConversation() {
            currentConversation = existingEmpty
            return
        }
        currentConversation = conversationManager.createConversation()
    }

    // MARK: - Deep links and shared content

    /// Set when another part of the system (widget, Control Center, share
    /// sheet) asked for a specific screen.
    @Published var pendingRoute: Route?

    enum Route: Equatable {
        case newChat
        case voice
        case camera
        case translate
        case describe
        case recorder

        /// The deep-link host (`aigoodbye://<host>`), which is also the
        /// name a control or intent writes through `WidgetLaunchBridge`.
        init?(host: String?) {
            switch host {
            case "voice": self = .voice
            case "camera": self = .camera
            case "translate": self = .translate
            case "describe": self = .describe
            case "recorder": self = .recorder
            case "new": self = .newChat
            default: return nil
            }
        }
    }

    /// A route that arrived behind the terms wall or the lock, with when it
    /// arrived. With App Lock on the app is ALWAYS locked at the moment a
    /// widget URL lands (it locks on every trip to the background), so
    /// dropping these turned every widget button into plain "open the app".
    /// Replayed by `consumeSharedContent()` once the user is in.
    private var deferredRoute: (route: Route, at: Date)?

    /// A deferred route older than this is stale: a Face ID prompt that was
    /// cancelled and an unlock much later must not spring the recorder or
    /// voice mode on someone who has long forgotten the widget tap.
    private static let deferredRouteLifetime: TimeInterval = 10 * 60

    func handleDeepLink(_ url: URL) {
        guard url.scheme == SharedInbox.urlScheme else { return }
        // Nothing opens behind the terms wall or the lock: a widget's Voice
        // button is not a way around Face ID, and a share that arrives on
        // the very first launch would be consumed into a chat that storage
        // does not exist for yet. Shared content stays in the inbox and is
        // delivered by the `.active` / unlock paths once the app is ready.
        let ready = UserDefaults.standard.bool(forKey: "hasAcceptedTerms") && !AppLock.shared.isLocked
        if url.host() == "shared" {
            if ready { consumeSharedContent() }
            return
        }
        guard let route = Route(host: url.host()) else { return }
        if ready {
            deferredRoute = nil
            pendingRoute = route
        } else {
            deferredRoute = (route, Date())
        }
    }

    /// For an open-the-app intent that runs in this process (Siri,
    /// Shortcuts, the Action Button). By the time `perform()` runs the app
    /// can already be active, so no `.active` transition would deliver the
    /// request: hand it over now when the user can see the result.
    /// Otherwise it waits in the App Group, like a control's request, for
    /// the unlock and terms paths to pick up.
    static func open(route: String) {
        WidgetLaunchBridge.requestLaunch(route: route)
        deliverIfReady()
    }

    /// Delivers what an intent just left in the App Group (a route, or a
    /// question for the composer) if the user can see it now. When there is
    /// no scene yet, `initialize()` delivers it; behind the lock or the
    /// terms wall, the unlock and terms paths do.
    static func deliverIfReady() {
        guard let state = shared,
              UserDefaults.standard.bool(forKey: "hasAcceptedTerms"),
              !AppLock.shared.isLocked else { return }
        state.consumeSharedContent()
    }

    /// Shared text longer than this becomes a document instead of a prompt
    /// (see `Limits`, where every such number lives).
    private static let sharedTextDocumentThreshold = Limits.sharedTextCharacters

    /// Pick up anything the share extension left for us and drop it into the
    /// composer of a fresh chat.
    func consumeSharedContent() {
        // Not before storage is ready: a conversation created with no model
        // context is never persisted and vanishes with the shared file.
        guard isInitialized else { return }
        if let deferred = deferredRoute {
            deferredRoute = nil
            if Date().timeIntervalSince(deferred.at) < Self.deferredRouteLifetime {
                pendingRoute = deferred.route
            }
        }
        // A control's request is newer than anything deferred above: the
        // control was the user's last tap.
        if let name = WidgetLaunchBridge.consumeLaunchRoute(), let route = Route(host: name) {
            pendingRoute = route
        }
        guard let item = SharedInbox.takePending() else { return }

        Task { @MainActor in
            // Switch conversations FIRST: loading a conversation clears the
            // composer, so populating before this point would be wiped.
            createNewConversation()
            showSideMenu = false
            // Let the view observe the change and run loadConversation.
            await Task.yield()

            switch item.kind {
            case .text where (item.text?.count ?? 0) > AppState.sharedTextDocumentThreshold:
                // A long selection (an article, an email thread, a Notes
                // page) pasted into the composer became one giant prompt:
                // Apple Intelligence rejected it as "too long" on a brand-new
                // chat, and a downloaded model lost most of it. As a document
                // it goes through retrieval like any shared file.
                let text = item.text ?? ""
                if let name = SharedInbox.writeIntoContainer(Data(text.utf8), suggestedName: "Shared text.txt"),
                   let url = SharedInbox.fileURL(named: name) {
                    await chatViewModel.processSharedFile(url, displayName: L10n.text("Shared text"))
                    SharedInbox.cleanUp(fileName: name)
                } else {
                    chatViewModel.inputText = text
                }
            case .text, .url:
                chatViewModel.inputText = item.text ?? ""
            case .file:
                if let name = item.fileName, let url = SharedInbox.fileURL(named: name) {
                    await chatViewModel.processSharedFile(url, displayName: item.displayName ?? url.lastPathComponent)
                    SharedInbox.cleanUp(fileName: name)
                }
            }
            // After the handoff, never before it: the sweep deletes inbox
            // files older than a day, and a share opened late would have
            // lost its file before it was read.
            SharedInbox.sweepStaleFiles()
        }
    }

    /// The chat toolbar's menu button. In compact width it opens and closes
    /// the drawer; in regular width it shows and hides the sidebar. The
    /// caller passes its own size class: the view that is tapped knows
    /// which layout it is in, and a flag stored here could only ever
    /// describe one window.
    func toggleSideMenu(twoPane: Bool = false) {
        withAnimation(Self.drawerAnimation) {
            if twoPane {
                showSidebar.toggle()
            } else {
                showSideMenu.toggle()
            }
        }
    }

    /// Called by the drawer after a choice is made, so it gets out of the
    /// way. The sidebar never calls this; staying put is what a sidebar
    /// is for.
    func dismissSideMenuAfterSelection() {
        guard showSideMenu else { return }
        withAnimation(Self.drawerAnimation) {
            showSideMenu = false
        }
    }

    /// How the drawer and the sidebar travel: the design system's spring,
    /// or a short ease with Reduce Motion (the drawer sprang for everyone
    /// before). Asked of UIKit because this is not a view and has no
    /// environment to read.
    private static var drawerAnimation: Animation? {
        DS.Motion.spatial.animation(reduceMotion: UIAccessibility.isReduceMotionEnabled)
    }
}
