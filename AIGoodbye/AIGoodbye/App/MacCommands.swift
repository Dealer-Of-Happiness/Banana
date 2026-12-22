//
//  MacCommands.swift
//  AIGoodbye
//
//  The Mac app's menu bar: File, Edit, View, Chat, Models, Window, Help.
//
//  A menu item cannot reach into a view's private state, and most of what
//  the chat presents (the model picker, the file picker, the Clear
//  confirmation) is exactly that. So a menu item either calls the shared
//  objects directly (New Chat, Regenerate, Stop) or sends a `MacCommand`,
//  and `MacCommandHost`, attached once to the window's content, presents
//  what is asked for. The chat's own buttons keep working as before; the
//  two paths end in the same view model calls.
//
//  Compiled for the Mac only. On iPhone and iPad the app keeps its single
//  New Chat command (see AIGoodbyeApp).
//

#if targetEnvironment(macCatalyst)

import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

/// What a menu item asks the window to present.
enum MacCommand: Equatable {
    case chooseModel
    case importFile
    case exportMarkdown
    case exportPDF
    case renameChat
    case clearChat
    case newProject
    case searchChats
    case recordings
    case sendFeedback
    /// Settings > Devices on its own: sharing this Mac's models.
    case devices
}

/// The menu bar's view of the app: the few facts its items are enabled
/// by, and the command waiting for the window.
///
/// The facts are copied here, each only when it really changes, rather
/// than the menus observing `AppState` and the chat directly: those
/// publish on every streamed word, and rebuilding the whole menu bar
/// several times a second while an answer is written is wasted work.
final class MacCommandCenter: ObservableObject {
    static let shared = MacCommandCenter()

    /// The command `MacCommandHost` has yet to act on.
    @Published var pending: MacCommand?

    @Published private(set) var isReady = false
    @Published private(set) var isGenerating = false
    @Published private(set) var hasMessages = false
    @Published private(set) var hasConversation = false
    @Published private(set) var selectedModelId = ""
    /// Models that can answer right now, for the Models menu.
    @Published private(set) var usableModels: [AIModel] = []
    /// A sheet or an alert is up. Refreshed when the menu bar is opened
    /// and checked again when a command is carried out.
    @Published private(set) var isModalUp = false
    /// Whether the window is wide enough for the sidebar (`MainView`
    /// reports it); otherwise the list is a drawer.
    @Published var usesSidebar = false
    @Published private(set) var listIsShown = false
    /// View > Bigger / Smaller / Actual Size (`MacTextSize`).
    @Published private(set) var textSizeStep = MacTextSize.stored()
    /// More than one chat in the list the chat in front belongs to, so
    /// Next Chat and Previous Chat have somewhere to go.
    @Published private(set) var hasOtherChats = false
    /// This Mac answers for the user's other devices (Settings > Devices).
    @Published private(set) var isSharingModels = false

    private(set) weak var appState: AppState?
    private var cancellables = Set<AnyCancellable>()

    /// Follow this window's state. Called once the window's content is up.
    func attach(_ appState: AppState) {
        guard self.appState !== appState else { return }
        self.appState = appState
        cancellables.removeAll()
        let chat = appState.chatViewModel

        appState.$isInitialized.removeDuplicates()
            .sink { [weak self] in self?.isReady = $0 }
            .store(in: &cancellables)
        chat.$isGenerating.removeDuplicates()
            .sink { [weak self] generating in
                self?.isGenerating = generating
                self?.keepAwake(generating)
            }
            .store(in: &cancellables)
        chat.$messages.map { !$0.isEmpty }.removeDuplicates()
            .sink { [weak self] in self?.hasMessages = $0 }
            .store(in: &cancellables)
        appState.$currentConversation.map { $0 != nil }.removeDuplicates()
            .sink { [weak self] in self?.hasConversation = $0 }
            .store(in: &cancellables)
        appState.engine.$selectedModel.map(\.id).removeDuplicates()
            .sink { [weak self] id in
                self?.selectedModelId = id
                self?.refreshModels()
                // After the change is stored: the subtitle reads it.
                Task { @MainActor [weak self] in self?.refreshChatFacts() }
            }
            .store(in: &cancellables)
        // A download finishing or a model being deleted changes the list.
        ModelManager.shared.$revision.removeDuplicates()
            .sink { [weak self] _ in
                // After the change is stored: `isDownloaded` reads it.
                Task { @MainActor [weak self] in self?.refreshModels() }
            }
            .store(in: &cancellables)
        // Apple Intelligence can be switched on, or finish its own
        // download, while the app runs.
        appState.engine.appleIntelligence.$availability.removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshModels() }
            }
            .store(in: &cancellables)
        appState.$showSidebar.combineLatest(appState.$showSideMenu, $usesSidebar)
            .map { sidebar, drawer, usesSidebar in usesSidebar ? sidebar : drawer }
            .removeDuplicates()
            .sink { [weak self] in self?.listIsShown = $0 }
            .store(in: &cancellables)

        // The window is named after the chat in front. A chat is renamed
        // and gets its first title without the selection changing, and
        // `AppState` announces every streamed word, so this looks at most
        // once a second and sets the title only when it differs.
        appState.objectWillChange
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in self?.refreshChatFacts() }
            .store(in: &cancellables)
        appState.$currentConversation
            .sink { [weak self] _ in
                // After the change is stored: the title reads it.
                Task { @MainActor [weak self] in self?.refreshChatFacts() }
            }
            .store(in: &cancellables)

        // Sharing this Mac's models with the user's other devices.
        let link = DeviceLink.shared
        link.$isSharing.removeDuplicates()
            .sink { [weak self] sharing in
                self?.isSharingModels = sharing
                self?.keepServing(sharing)
            }
            .store(in: &cancellables)
        link.server.$guests.map { $0.contains(where: \.isBeingAnswered) }.removeDuplicates()
            .sink { [weak self] answering in self?.keepAwakeForGuest(answering) }
            .store(in: &cancellables)

        // AppKit says when the menu bar is opened; that is the moment its
        // items have to be right about a sheet being up.
        NotificationCenter.default.publisher(for: Notification.Name("NSMenuDidBeginTrackingNotification"))
            .sink { [weak self] _ in self?.refreshModalState() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIScene.didActivateNotification)
            .sink { [weak self] _ in
                self?.refreshModalState()
                // The Mac's window exists by now. At launch the first
                // title was set before it did, and the subtitle, which
                // goes to that window directly, was lost.
                if let subtitle = self?.windowSubtitle { Self.showInTitleBar(subtitle: subtitle) }
            }
            .store(in: &cancellables)
        refreshModels()
        refreshChatFacts()
    }

    /// Held while an answer is being written.
    private var answering: NSObjectProtocol?

    /// While an answer is being written the app is doing what the user
    /// asked for, whether its window is in front or not. Without saying
    /// so, macOS puts an app whose window is covered, minimized or on
    /// another desktop to sleep (App Nap), and a large model's answer
    /// slowed from several words a second to one every ten seconds. The
    /// Mac may still dim and sleep its display; it does not go to sleep
    /// itself in the middle of an answer.
    private func keepAwake(_ generating: Bool) {
        if generating, answering == nil {
            answering = ProcessInfo.processInfo.beginActivity(
                options: .userInitiated, reason: "Writing an answer"
            )
        } else if !generating, let activity = answering {
            ProcessInfo.processInfo.endActivity(activity)
            answering = nil
        }
    }

    /// Held while this Mac shares its models.
    private var serving: NSObjectProtocol?
    /// Held while one of the user's other devices is being answered.
    private var answeringGuest: NSObjectProtocol?

    /// A Mac that shares its models is a small server: an iPhone in
    /// another room asks, and nobody is at the Mac. With every window
    /// closed, macOS may quit an app that seems to be doing nothing
    /// (automatic termination) and restart it when it is clicked, and the
    /// iPhone would find nothing to connect to. While sharing is on the
    /// app says it must stay. It does not keep the Mac awake for it: a
    /// sleeping Mac does not answer, as the Devices screen says.
    private func keepServing(_ sharing: Bool) {
        if sharing, serving == nil {
            serving = ProcessInfo.processInfo.beginActivity(
                options: [.automaticTerminationDisabled, .suddenTerminationDisabled],
                reason: "Sharing models with paired devices"
            )
        } else if !sharing, let activity = serving {
            ProcessInfo.processInfo.endActivity(activity)
            serving = nil
        }
    }

    /// An answer for another device is the same work as one for this
    /// window, and the window is usually not in front then: without this
    /// App Nap slowed the answer the iPhone was waiting for.
    private func keepAwakeForGuest(_ answering: Bool) {
        if answering, answeringGuest == nil {
            answeringGuest = ProcessInfo.processInfo.beginActivity(
                options: .userInitiated, reason: "Answering a paired device"
            )
        } else if !answering, let activity = answeringGuest {
            ProcessInfo.processInfo.endActivity(activity)
            answeringGuest = nil
        }
    }

    // MARK: - The window's title, and the chats beside the one in front

    private var windowTitle: String?
    private var windowSubtitle: String?

    /// The chats Next Chat and Previous Chat move through: the ones
    /// listed with the chat in front (the same project, or none), newest
    /// first, without private chats, which no list shows.
    private var chatOrder: [Conversation] {
        guard let appState else { return [] }
        let folder = appState.currentConversation?.isIncognito == true ? nil : appState.currentConversation?.folderId
        return appState.conversationManager.conversations.filter { $0.folderId == folder && !$0.isIncognito }
    }

    private func refreshChatFacts() {
        guard let appState else { return }
        let others = chatOrder.contains { $0.id != appState.currentConversation?.id }
        if others != hasOtherChats { hasOtherChats = others }
        let title = MacWindowTitle.title(
            chatTitle: appState.currentConversation?.displayTitle,
            isPrivate: appState.isInPrivateChat,
            appName: "AiGoodbye",
            privateName: L10n.text("Private Chat")
        )
        // Under the title: the model that answers, the one thing worth
        // knowing about a chat at a glance.
        let subtitle = appState.engine.selectedModel.name
        guard title != windowTitle || subtitle != windowSubtitle else { return }
        windowTitle = title
        windowSubtitle = subtitle
        for scene in UIApplication.shared.connectedScenes {
            guard let scene = scene as? UIWindowScene, scene.session.role == .windowApplication else { continue }
            scene.title = title
            scene.subtitle = subtitle
        }
        Self.showInTitleBar(subtitle: subtitle)
    }

    /// The line under the window's title. UIKit has a subtitle for a
    /// scene and keeps it, but does not hand it to the Mac's window
    /// (measured on macOS 27: the scene had the model's name, the title
    /// bar and the Window menu did not). The window itself has had a
    /// subtitle since macOS 11, so it is set there, reached by name
    /// because this app is built against UIKit. Nothing happens if a
    /// later macOS has no such window or property.
    private static func showInTitleBar(subtitle: String) {
        guard let application = NSClassFromString("NSApplication") as? NSObject.Type,
              let shared = application.value(forKey: "sharedApplication") as? NSObject,
              let macWindows = shared.value(forKey: "windows") as? [NSObject] else { return }
        let setter = NSSelectorFromString("setSubtitle:")
        for macWindow in macWindows where macWindow.responds(to: setter) {
            // The app's own window, not a panel the system put up.
            guard NSStringFromClass(type(of: macWindow)) == "UINSWindow" else { continue }
            macWindow.setValue(subtitle, forKey: "subtitle")
        }
    }

    /// A window that has just opened (the first, or one reopened from the
    /// Dock after it was closed) takes the title the last one had.
    func applyWindowTitle(to scene: UIWindowScene) {
        if let windowTitle { scene.title = windowTitle }
        guard let windowSubtitle else { return }
        scene.subtitle = windowSubtitle
        // Once the Mac's window for this scene exists.
        Task { @MainActor in Self.showInTitleBar(subtitle: windowSubtitle) }
    }

    /// Down the list (`forward`) or up, round the ends.
    func openNeighbouringChat(forward: Bool) {
        refreshModalState()
        guard !isModalUp, let appState else { return }
        let order = chatOrder
        let current = appState.currentConversation.flatMap { $0.isIncognito ? nil : $0.id }
        guard let id = MacChatOrder.neighbour(of: current, in: order.map(\.id), forward: forward),
              let chat = order.first(where: { $0.id == id }) else { return }
        appState.currentConversation = chat
    }

    // MARK: - Text size

    private func setTextSize(_ step: Int) {
        let clamped = MacTextSize.clamped(step)
        guard clamped != textSizeStep else { return }
        textSizeStep = clamped
        UserDefaults.standard.set(clamped, forKey: MacTextSize.key)
    }

    func makeTextBigger() { setTextSize(MacTextSize.bigger(than: textSizeStep)) }
    func makeTextSmaller() { setTextSize(MacTextSize.smaller(than: textSizeStep)) }
    func resetTextSize() { setTextSize(0) }

    func refreshModalState() {
        let up = MacModalCheck.isModalUp
        if up != isModalUp { isModalUp = up }
        if up { watchForDismissal() }
    }

    private var dismissalWatch: Task<Void, Never>?

    /// Nothing announces that a sheet has closed, and a menu item left
    /// disabled takes its keyboard shortcut with it: after Settings was
    /// closed, Command-N did nothing until a menu had been opened. So
    /// while a sheet is believed to be up, and only then, look again a
    /// few times a second.
    private func watchForDismissal() {
        guard dismissalWatch == nil else { return }
        dismissalWatch = Task { [weak self] in
            while let self, self.isModalUp {
                // Harmless `try?`: nothing cancels this task.
                try? await Task.sleep(for: .milliseconds(300))
                let up = MacModalCheck.isModalUp
                if !up { self.isModalUp = false }
            }
            self?.dismissalWatch = nil
        }
    }

    private func refreshModels() {
        guard let appState else { return }
        var models = AIModel.allModels.filter(\.isDownloaded)
        if appState.engine.appleIntelligence.isAvailable { models.insert(.appleIntelligence, at: 0) }
        if models != usableModels { usableModels = models }
    }

    /// Ask the window to present something, unless a sheet is already up:
    /// a second one on top would be dropped by UIKit, and its flag left on.
    func send(_ command: MacCommand) {
        refreshModalState()
        guard !isModalUp else { return }
        pending = command
    }

    // MARK: - Commands that need no window

    func newChat() {
        refreshModalState()
        guard !isModalUp else { return }
        appState?.pendingRoute = .newChat
    }

    /// A chat that stays out of search, Spotlight and memory. An empty one
    /// already in front is reused, like New Chat does.
    func newPrivateChat() {
        refreshModalState()
        guard !isModalUp, let appState else { return }
        if let current = appState.currentConversation, current.isIncognito, current.messages.isEmpty { return }
        appState.currentConversation = appState.conversationManager.createConversation(isIncognito: true)
    }

    func open(_ route: AppState.Route) {
        refreshModalState()
        guard !isModalUp else { return }
        appState?.pendingRoute = route
    }

    func openSettings() {
        refreshModalState()
        guard !isModalUp else { return }
        appState?.showSettings = true
    }

    func toggleList() {
        appState?.toggleSideMenu(twoPane: usesSidebar)
    }

    func regenerate() {
        refreshModalState()
        guard !isModalUp, !isGenerating else { return }
        appState?.chatViewModel.regenerateLastResponse()
    }

    func stop() {
        appState?.chatViewModel.stopGeneration()
    }

    func copyConversation() {
        guard let appState, let conversation = appState.currentConversation else { return }
        UIPasteboard.general.string = ConversationExporter.markdown(for: conversation)
        appState.chatViewModel.confirmCopy()
    }

    /// The picture on the clipboard becomes the chat's attachment. Without
    /// one, nothing happens: the item cannot know in advance (reading the
    /// clipboard to find out is what the system warns people about).
    func pasteImage() {
        refreshModalState()
        guard !isModalUp, !isGenerating, UIPasteboard.general.hasImages, let appState else { return }
        Task { await appState.chatViewModel.pasteImage() }
    }

    func select(_ model: AIModel) {
        guard !isGenerating, let appState, model.id != selectedModelId else { return }
        appState.engine.select(model)
    }
}

// MARK: - The menu bar

struct MacCommands: Commands {
    @ObservedObject private var center = MacCommandCenter.shared
    @ObservedObject private var lock = AppLock.shared
    @AppStorage("hasAcceptedTerms") private var hasAcceptedTerms = false
    @Environment(\.openURL) private var openURL

    /// Behind the terms, the lock, or storage that is not open yet,
    /// nothing in the menu bar acts: a key press is no way around Face ID
    /// or Touch ID either.
    private var isBlocked: Bool {
        !hasAcceptedTerms || lock.isLocked || !center.isReady
    }

    /// Blocked, or a sheet is up that the command would have to cover.
    private var cannotPresent: Bool {
        isBlocked || center.isModalUp
    }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { center.openSettings() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(cannotPresent)
        }

        // File. Replacing .newItem also drops the system's New Window:
        // the app keeps one chat in front, in one window.
        CommandGroup(replacing: .newItem) {
            Button("New Chat") { center.newChat() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(cannotPresent)
            Button("New Private Chat") { center.newPrivateChat() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(cannotPresent)
            Button("New Project…") { center.send(.newProject) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(cannotPresent)
            Button("Import Document…") { center.send(.importFile) }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(cannotPresent || center.isGenerating)
        }

        CommandGroup(replacing: .importExport) {
            Button("Export as Markdown…") { center.send(.exportMarkdown) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(cannotPresent || !center.hasMessages)
            Button("Export as PDF…") { center.send(.exportPDF) }
                .disabled(cannotPresent || !center.hasMessages)
        }

        // Edit
        CommandGroup(after: .pasteboard) {
            Button("Paste Image") { center.pasteImage() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(cannotPresent || center.isGenerating)
            Button("Copy Conversation") { center.copyConversation() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(isBlocked || !center.hasMessages)

            Divider()

            Button("Search Chats…") { center.send(.searchChats) }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(cannotPresent)
        }

        // View
        CommandGroup(replacing: .sidebar) {
            // Two buttons, not one title chosen with `?:`, so that each
            // title is a localized string for certain.
            if center.listIsShown {
                Button("Hide Sidebar") { center.toggleList() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    .disabled(cannotPresent)
            } else {
                Button("Show Sidebar") { center.toggleList() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    .disabled(cannotPresent)
            }

            Divider()

            // Text size, with the keys every Mac app that shows text
            // uses. They work with a sheet up too: its text follows.
            Button("Actual Size") { center.resetTextSize() }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(isBlocked || center.textSizeStep == 0)
            Button("Bigger") { center.makeTextBigger() }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(isBlocked || !MacTextSize.canGrow(from: center.textSizeStep))
            Button("Smaller") { center.makeTextSmaller() }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(isBlocked || !MacTextSize.canShrink(from: center.textSizeStep))

            Divider()
        }

        CommandMenu("Chat") {
            Button("Regenerate") { center.regenerate() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(cannotPresent || center.isGenerating || !center.hasMessages)
            Button("Stop") { center.stop() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!center.isGenerating)

            Divider()

            Button("Rename…") { center.send(.renameChat) }
                .disabled(cannotPresent || !center.hasConversation)
            Button("Clear Chat…") { center.send(.clearChat) }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(cannotPresent || !center.hasMessages || center.isGenerating)

            Divider()

            // Through the sidebar's chats from the keyboard, with the
            // keys Messages and Safari's tabs use. Not while an answer
            // is being written: leaving a chat stops its answer.
            Button("Next Chat") { center.openNeighbouringChat(forward: true) }
                .keyboardShortcut(.tab, modifiers: .control)
                .disabled(cannotPresent || center.isGenerating || !center.hasOtherChats)
            Button("Previous Chat") { center.openNeighbouringChat(forward: false) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .disabled(cannotPresent || center.isGenerating || !center.hasOtherChats)

            Divider()

            Button("Voice Conversation") { center.open(.voice) }
                .disabled(cannotPresent || center.isGenerating)
            Button("Translate") { center.open(.translate) }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(cannotPresent)
            Button("Record a Meeting") { center.open(.recorder) }
                .disabled(cannotPresent)
            Button("Recordings") { center.send(.recordings) }
                .disabled(cannotPresent)
        }

        CommandMenu("Models") {
            // What can answer right now, with a tick on the one in use.
            ForEach(center.usableModels) { model in
                Toggle(model.name, isOn: Binding(
                    get: { model.id == center.selectedModelId },
                    set: { isOn in if isOn { center.select(model) } }
                ))
                .disabled(isBlocked || center.isGenerating)
            }

            if !center.usableModels.isEmpty { Divider() }

            Button("Choose Model…") { center.send(.chooseModel) }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(cannotPresent)

            Divider()

            // The Mac is the device with the large models; this is the
            // short way to the screen that shares them. Ticked while on.
            Toggle("Share with My Devices…", isOn: Binding(
                get: { center.isSharingModels },
                set: { _ in center.send(.devices) }
            ))
            .disabled(cannotPresent)
        }

        CommandGroup(replacing: .help) {
            // The support page: questions and answers, and how to reach
            // the developer. Command-? is where every Mac app has Help.
            Button("AiGoodbye Help") {
                if let url = URL(string: "https://aigoodbye.ai/support.html") { openURL(url) }
            }
            .keyboardShortcut("?", modifiers: .command)

            Divider()

            Button("AiGoodbye Website") {
                if let url = URL(string: "https://aigoodbye.ai") { openURL(url) }
            }
            Button("Privacy Policy") {
                if let url = URL(string: "https://aigoodbye.ai/privacy-policy.html") { openURL(url) }
            }

            Divider()

            Button("Send Feedback") { center.send(.sendFeedback) }
                .disabled(cannotPresent)
        }
    }
}

// MARK: - The window's side

extension View {
    /// Presents what the menu bar asks for. Attached once, to the
    /// window's content.
    func macCommandHost() -> some View {
        modifier(MacCommandHost())
    }
}

private struct MacCommandHost: ViewModifier {
    @EnvironmentObject private var appState: AppState
    @State private var showingModelPicker = false
    @State private var showingImporter = false
    @State private var showingClearConfirmation = false
    @State private var showingRename = false
    @State private var renameText = ""
    @State private var showingNewProject = false
    @State private var createdProject: ProjectRef?
    @State private var projectToView: ProjectRef?
    @State private var showingSearch = false
    @State private var showingRecordings = false
    @State private var sendFeedback = false
    @State private var showingDevices = false
    /// A finished export, waiting for the save panel.
    @State private var exportedFile: URL?
    @State private var showingExporter = false
    @State private var exportFailed = false

    private var chat: ChatViewModel { appState.chatViewModel }

    func body(content: Content) -> some View {
        content
            .onAppear {
                MacCommandCenter.shared.attach(appState)
                #if DEBUG
                MacDebugRemote.startIfAsked(appState: appState)
                #endif
            }
            .onReceive(MacCommandCenter.shared.$pending) { command in
                guard let command else { return }
                MacCommandCenter.shared.pending = nil
                perform(command)
            }
            .sheet(isPresented: $showingModelPicker) {
                ModelSelectionView()
                    .environmentObject(appState)
            }
            // The Mac's own open panel. Pictures too: the chat takes one
            // as its image, as it does from the photo picker.
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.pdf, .text, .rtf, .rtfd, .image],
                allowsMultipleSelection: false
            ) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                Task { await importPicked(url) }
            }
            // The save panel: an export on a Mac is a file somewhere the
            // user chooses, not a share sheet.
            .fileMover(isPresented: $showingExporter, file: exportedFile) { _ in
                exportedFile = nil
            } onCancellation: {
                if let file = exportedFile { try? FileManager.default.removeItem(at: file) }
                exportedFile = nil
            }
            .alert("Couldn't export this chat", isPresented: $exportFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Please try again.")
            }
            .alert("Clear this chat?", isPresented: $showingClearConfirmation) {
                Button("Clear Chat", role: .destructive) {
                    chat.clearConversation()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All messages in this conversation will be deleted. This can't be undone.")
            }
            .sheet(isPresented: $showingRename, onDismiss: { renameText = "" }) {
                TextEntrySheet(
                    title: "Rename Chat",
                    message: "Enter a new name for this chat",
                    placeholder: "Chat name",
                    actionTitle: "Rename",
                    initialText: renameText
                ) { name in
                    if let conversation = appState.currentConversation {
                        appState.conversationManager.renameConversation(conversation, to: name)
                        appState.objectWillChange.send()
                    }
                }
            }
            .sheet(isPresented: $showingNewProject, onDismiss: {
                // Straight to the new project's screen, as from the list.
                if let created = createdProject {
                    createdProject = nil
                    projectToView = created
                }
            }) {
                TextEntrySheet(
                    title: "New Project",
                    message: "A project keeps chats together and gives the AI instructions, notes and files that apply only there.",
                    placeholder: "Project name",
                    actionTitle: "Create"
                ) { name in
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    createdProject = ProjectRef(appState.conversationManager.createFolder(name: trimmed))
                }
            }
            .sheet(item: $projectToView) { project in
                ProjectView(project: project)
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showingSearch) {
                ChatSearchView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showingRecordings) {
                RecordingsView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showingDevices) {
                MacDevicesSheet()
                    .environmentObject(appState)
            }
            .sendFeedback(isPresented: $sendFeedback)
    }

    private func perform(_ command: MacCommand) {
        switch command {
        case .chooseModel:
            showingModelPicker = true
        case .importFile:
            showingImporter = true
        case .exportMarkdown:
            export { ConversationExporter.markdownFile(for: $0) }
        case .exportPDF:
            export { ConversationExporter.pdfFile(for: $0) }
        case .renameChat:
            guard let conversation = appState.currentConversation else { return }
            // An untitled chat starts with an empty field, not the
            // localized "New Chat", which would be saved as a real name.
            renameText = conversation.title == "New Chat" ? "" : conversation.displayTitle
            showingRename = true
        case .clearChat:
            showingClearConfirmation = true
        case .newProject:
            showingNewProject = true
        case .searchChats:
            showingSearch = true
        case .recordings:
            showingRecordings = true
        case .sendFeedback:
            sendFeedback = true
        case .devices:
            showingDevices = true
        }
    }

    private func export(_ make: (Conversation) -> URL?) {
        guard let conversation = appState.currentConversation else { return }
        if let url = make(conversation) {
            exportedFile = url
            showingExporter = true
        } else {
            exportFailed = true
        }
    }

    /// A file from the open panel. A document goes the way one from the
    /// chat's own picker does. A picture is outside the sandbox and the
    /// reader for pictures expects a file of the app's own, so it is
    /// opened for access and copied in first.
    private func importPicked(_ url: URL) async {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        guard type.conforms(to: .image) else {
            await chat.processDocuments([url])
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            chat.presentImportError(L10n.text("This file can't be accessed. Try picking it again."))
            return
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("import-\(UUID().uuidString)", isDirectory: true)
        let copy = folder.appendingPathComponent(url.lastPathComponent)
        var copied = false
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: copy)
            copied = true
        } catch {
            chat.presentImportError(L10n.text("Couldn't read \(url.lastPathComponent): \(error.localizedDescription)"))
        }
        url.stopAccessingSecurityScopedResource()
        if copied {
            await chat.processSharedFile(copy, displayName: url.lastPathComponent)
        }
        try? FileManager.default.removeItem(at: folder)
    }
}

#endif
