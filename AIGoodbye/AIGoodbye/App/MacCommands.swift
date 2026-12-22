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

        // AppKit says when the menu bar is opened; that is the moment its
        // items have to be right about a sheet being up.
        NotificationCenter.default.publisher(for: Notification.Name("NSMenuDidBeginTrackingNotification"))
            .sink { [weak self] _ in self?.refreshModalState() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIScene.didActivateNotification)
            .sink { [weak self] _ in self?.refreshModalState() }
            .store(in: &cancellables)
        refreshModels()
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
        }

        CommandGroup(replacing: .help) {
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
