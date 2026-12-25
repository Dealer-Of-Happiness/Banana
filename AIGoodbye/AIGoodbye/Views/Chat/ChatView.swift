//
//  ChatView.swift
//  AIGoodbye
//
//  Main chat interface.
//
//  v3.0: live streaming responses, Stop button, Markdown rendering,
//  honest error bubbles with Retry, download consent, fixed Clear Chat,
//  fixed document regeneration, and full accessibility labels.
//
//  v4.0: the design system's look (docs-internal/DESIGN_GUIDE.md). The
//  composer is a panel of glass that floats over the end of the
//  transcript, with what belongs to the message inside it and what the
//  app has to say (a download, an error, a notice) in one place above
//  it; answers are set on the page, not in a bubble.
//

import SwiftUI
import GameController
import Combine
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import PDFKit
import VisionKit
import QuickLook
import StoreKit
import Network

struct ChatView: View {
    @EnvironmentObject var appState: AppState
    /// Owned by AppState so drafts and in-flight answers survive the
    /// language-change rebuild of the view tree.
    @ObservedObject var viewModel: ChatViewModel
    /// The persona is part of the chat's identity (subtitle, overflow menu);
    /// observed here so a change made in Settings shows up without a reload.
    @ObservedObject private var personaStore = PersonaStore.shared
    @FocusState private var isInputFocused: Bool
    /// Moves VoiceOver onto the newest answer when it completes. "Answer
    /// complete" alone left the user sitting on the composer, swiping back
    /// through Send and the attachments menu to find the reply.
    @AccessibilityFocusState private var focusedMessage: UUID?

    // Attachment state
    @State private var showingPhotoPicker = false
    @State private var showingCamera = false
    @State private var showingDocumentPicker = false
    /// Photos chosen in the picker, any number up to what still fits.
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    /// A message's details, from its menu.
    @State private var shownDetails: MessageDetails?
    /// An attached document opened from its chip in a message.
    @State private var openedDocument: MessageAttachment?
    /// What a source chip under an answer opened, and a web source in
    /// the in-app browser. Presented here, not by the chip's row: a row
    /// of the lazy transcript is no place to keep a sheet.
    @State private var shownSource: ShownSource?
    @State private var shownWebPage: URL?
    /// Files are being dragged over the chat (iPad).
    @State private var isDropTargeted = false
    /// "Show answer speed" in Settings: the speed beside an answer's time.
    @AppStorage(SettingsManager.showAnswerSpeedKey) private var showAnswerSpeed = false
    @State private var showingCameraUnavailableAlert = false
    @State private var showingClearConfirmation = false
    /// "Delete Chat" and "Move to Project..." from the chat's menu.
    @State private var showingDeleteConfirmation = false
    @State private var showingMoveToProject = false
    /// "New Project..." in the Move to Project sheet: the name sheet opens
    /// once that sheet has gone (two sheets cannot change places at once).
    @State private var createsProjectAfterMove = false
    @State private var showingNewProjectName = false
    @State private var showingModelPicker = false
    /// A download the user asked to remove, until confirmed.
    @State private var downloadToRemove: AIModel?
    @State private var showingVoiceMode = false
    /// Voice mode opened by Siri, a shortcut or Control Center listens at once.
    @State private var voiceModeListensOnOpen = false
    @State private var showingLiveCamera = false
    @State private var showingTranslate = false
    @State private var showingRecorder = false
    @State private var showingScanner = false
    @State private var showingSceneDescription = false
    /// The chat's name as it was when Rename was tapped. The sheet is
    /// presented from the value, for the reason given at `shownMeter`: a
    /// flag with the text beside it can open the sheet on the text of
    /// the time before.
    @State private var renameRequest: SelectableText?
    #if DEBUG
    /// The sample recording, opened for a store screenshot (AIG_DEMO_OPEN).
    @State private var showingDemoRecording = false
    #endif
    /// A Markdown or PDF export waiting for the share sheet.
    @State private var exportURL: URL?
    @State private var exportFailed = false
    /// A message opened in the selectable-text sheet (VoiceOver's Share
    /// action uses the same share sheet as the export).
    @State private var selectableText: SelectableText?
    @State private var shareText: SelectableText?
    /// An attached image opened full screen.
    @State private var previewURL: URL?
    /// Whether the transcript is scrolled to the bottom, so a streaming
    /// answer follows along without stealing the scroll from the user.
    @State private var isPinnedToBottom = true
    /// Whether the transcript is taller than its viewport (a drag on a
    /// short chat is a rubber-band, not a request to stop following).
    ///
    /// In a box, not in view state: it is written from the scroll view's
    /// geometry, which is to say during layout, and read only by the drag
    /// gesture. Nothing on screen depends on it, so nothing should be
    /// invalidated when it changes.
    @State private var scrollFacts = ScrollFacts()
    /// How many of the chat's newest messages are on screen ("Show
    /// earlier messages" adds a page).
    @State private var transcriptWindow = ChatView.transcriptPage
    static var transcriptPage: Int {
        #if DEBUG
        // A small page for the UI test of "Show earlier messages".
        if let page = ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_PAGE"].flatMap(Int.init), page > 0 {
            return page
        }
        #endif
        return 80
    }
    /// Where the transcript is scrolled to. Following the newest message
    /// is "to the bottom edge" of this (`scrollToEnd`).
    @State private var transcriptPosition = ScrollPosition(edge: .bottom)

    /// What the scroll view reports about itself, for the gesture.
    private final class ScrollFacts {
        var isScrollable = false
        /// A scroll to the end is waiting for the current update to
        /// finish (`scrollToEnd`).
        var followIsScheduled = false
        /// How far the transcript can be scrolled, for `TranscriptProbe`.
        var scrollableDistance: CGFloat = 0
        /// A page of earlier messages is about to be added
        /// (`showEarlierMessages`).
        var earlierPageIsScheduled = false
        /// Somebody is moving the transcript, or it is still moving from
        /// their push: the answer being written does not scroll it then.
        var isBeingMoved = false
        /// A piece of the answer arrived meanwhile and was not followed:
        /// the transcript catches up when it comes to rest.
        var followWasSkipped = false
        /// The room under the transcript's last line, measured each time
        /// it has been scrolled to its end (`TranscriptFollow`).
        var endInset: CGFloat?
    }

    /// The context meter, from the chat's menu: what was measured when
    /// the menu item was tapped. The sheet is presented from the value
    /// itself. With a flag beside it, the sheet was built before the new
    /// measurement reached it and said "0 of 0 tokens used" the first
    /// time, and the figures of the time before on every later one.
    @State private var shownMeter: ShownContextMeter?

    private struct ShownContextMeter: Identifiable {
        let id = UUID()
        let meter: ContextMeter
        let isSummarized: Bool
    }
    /// The online lookup's switch (`OnlineLookup`): with it on, the
    /// composer's tools menu has "Look Up Online" for the next message.
    @AppStorage(OnlineLookup.enabledKey) private var onlineLookupEnabled = false

    /// Store screenshots want the question at the top of the chat, not the
    /// end of the answer (AIG_DEMO_TOP=1). Debug builds only; always false
    /// in the app people install.
    private var demoOpensAtTop: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["AIG_DEMO_TOP"] == "1"
        #else
        return false
        #endif
    }
    @State private var showingSetup = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// How much room the window has for words: its width and the text
    /// size together (`DS.Room`).
    @DSRoom private var room
    /// What the empty chat may say about staying on the device, as the
    /// Online lookup and iCloud sync switches stand (`ScreenTruth`).
    @ScreenTruth.Watching private var truth
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    /// Drawer or sidebar, decided by `MainView` for this window.
    @Environment(\.conversationListStyle) private var listStyle
    /// Shown once, right after the terms, so a new user knows where they
    /// stand before typing anything.
    @AppStorage("hasSeenSetup") private var hasSeenSetup = false

    /// A full-screen feature is up. Nothing from the chat (a review prompt,
    /// focus moves) should interrupt the recorder or a voice conversation.
    private var coveringFeatureIsUp: Bool {
        showingVoiceMode || showingRecorder || showingLiveCamera
            || showingSceneDescription || showingScanner || showingCamera || showingSetup
    }

    var body: some View {
        NavigationStack {
            // Two expressions, not one: the chain of presentations had grown
            // past what the compiler type-checks in reasonable time.
            let chat = VStack(spacing: 0) {
                chatHeader
                if viewModel.messages.isEmpty && viewModel.streamingText == nil {
                    emptyStateView
                } else {
                    messagesScrollView
                }
            }
            // The composer and what the app has to say above it float
            // over the end of the chat: the transcript scrolls under
            // them, as it does under the bar at the top. (Until 4.0 they
            // were rows of a stack under the transcript, on a bar of
            // their own with a divider.)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                composerDock
                    // The screen's own appearance, whatever is under the
                    // bar. The system turns a bar dark while something
                    // dark scrolls under it; with the user's violet
                    // bubble there, the composer and the page colour
                    // behind it went black on a light screen.
                    .environment(\.colorScheme, colorScheme)
            }
            .background(DS.Palette.background)
            .background { keyboardShortcutButtons }
            // Pictures and files dragged in from Photos or Files on an
            // iPad or a Mac. A dragged selection of text lands in the
            // text field, as it does anywhere.
            .onDrop(of: ChatViewModel.droppableTypes, isTargeted: $isDropTargeted) { providers in
                guard !viewModel.isGenerating, viewModel.composer.editingMessageId == nil else { return false }
                Task { await viewModel.importItems(providers) }
                return true
            }
            .overlay {
                if isDropTargeted { DropTargetOverlay() }
            }
            // On a Mac the chat spans the window so that its bar becomes
            // the window's toolbar; this keeps it clear of the sidebar
            // (MainView). Nothing on iPhone and iPad.
            .macSidebarInset()
            .navigationTitle(chatTitle)
            // The model is the one thing worth knowing about a chat at a
            // glance; it used to live in a custom title view, which the
            // iPhone Duo vertical bar cannot show at all. A persona chosen
            // last week silently turns today's recipe question into a
            // translation, so it is named here too.
            .navigationSubtitle(chatSubtitle)
            .navigationBarTitleDisplayMode(.inline)
            // The bar is the page's colour, not glass. Whatever scrolls
            // under a glass bar shows through it: the user's bubble was a
            // bright blurred slab behind the title, and at the largest
            // text sizes an answer's words stayed legible behind the
            // chat's name and the clock (an iPhone SE with Larger Text,
            // reported by a tester; the hard scroll edge that was first
            // set against it dims on iOS 27 and no longer hides).
            .toolbarBackground(DS.Palette.background, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar { toolbarContent }
            let chat1 = chat
            .photosPicker(
                isPresented: $showingPhotoPicker,
                selection: $selectedPhotoItems,
                // Never more than still fit the message; at least one, so
                // a full message can still say so when another is picked.
                maxSelectionCount: max(1, viewModel.remainingAttachmentSlots),
                matching: .images,
                photoLibrary: .shared()
            )
            .onChange(of: selectedPhotoItems) { _, items in
                guard !items.isEmpty else { return }
                selectedPhotoItems = []
                Task { await viewModel.addPhotos(items) }
            }
            .fullScreenCover(isPresented: $showingVoiceMode) {
                VoiceModeView(viewModel: viewModel, listensOnOpen: voiceModeListensOnOpen)
                    .environmentObject(appState)
            }
            .fullScreenCover(isPresented: $showingLiveCamera) {
                LiveCameraView()
                    .environmentObject(appState)
            }
            // Full screen like voice and the recorder: a tool two people
            // look at together was a small card in the middle of an iPad.
            .fullScreenCover(isPresented: $showingTranslate, onDismiss: maybeRequestReviewAfterFeature) {
                TranslateModeView()
                    .environmentObject(appState)
            }
            .fullScreenCover(isPresented: $showingRecorder, onDismiss: maybeRequestReviewAfterFeature) {
                RecorderView()
                    .environmentObject(appState)
            }
            #if DEBUG
            .sheet(isPresented: $showingDemoRecording) {
                NavigationStack {
                    RecordingDetailView(recordingId: DemoContent.recordingId)
                }
                .environmentObject(appState)
            }
            #endif
            .fullScreenCover(isPresented: $showingSceneDescription) {
                SceneDescriptionView()
                    .environmentObject(appState)
            }
            let chat2 = chat1
            .fullScreenCover(isPresented: $showingScanner) {
                DocumentScannerView(
                    onFinish: { scan in
                        showingScanner = false
                        Task { await viewModel.addScan(scan) }
                    },
                    onCancel: { showingScanner = false },
                    onFail: { error in
                        showingScanner = false
                        viewModel.presentImportError(DocumentScannerView.failureMessage(for: error))
                    }
                )
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showingCamera) {
                // Full screen per Apple guidance for the camera (a sheet
                // letterboxes on iPad).
                PhotoCaptureView { image in
                    if !viewModel.attach(image: image) {
                        viewModel.composer.notice = ChatViewModel.limitMessage(leftOut: 1)
                    }
                    showingCamera = false
                }
            }
            .sheet(isPresented: $showingDocumentPicker) {
                DocumentPickerView(allowsMultipleSelection: true) { urls in
                    Task {
                        await viewModel.addDocuments(urls)
                    }
                    showingDocumentPicker = false
                }
            }
            let chat3 = chat2
            .sheet(isPresented: $showingModelPicker) {
                ModelSelectionView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showingSetup) {
                SetupView()
                    .environmentObject(appState)
            }
            .sheet(item: $exportURL) { url in
                ShareSheet(items: [url])
            }
            .sheet(item: $shareText) { item in
                ShareSheet(items: [item.text])
            }
            .sheet(item: $selectableText) { item in
                SelectableTextSheet(text: item.text)
            }
            .sheet(item: $shownDetails) { details in
                MessageDetailsSheet(details: details, onCopied: { viewModel.confirmCopy() })
            }
            .sheet(item: $openedDocument) { document in
                DocumentPassageSheet(title: document.name, documentId: document.fileId)
            }
            .sheet(item: $shownSource) { source in
                // The chip of an earlier chat opens that chat.
                SourceSheet(shown: source, openChat: { id in
                    guard let chat = appState.conversationManager.conversations.first(where: { $0.id == id && !$0.isIncognito })
                    else { return nil }
                    return { appState.currentConversation = chat }
                })
            }
            .sheet(item: $shownWebPage) { url in
                SafariView(url: url)
                    .ignoresSafeArea()
            }
            // Quick Look (QLPreviewController, presented by the system):
            // zoom, share and markup come with it, and a photographed form
            // or label is read full size.
            let chat4 = chat3
            .quickLookPreview($previewURL)
            .onChange(of: previewURL) { old, new in
                // The composer's copy was only for this preview.
                if new == nil, let old, old.lastPathComponent.hasPrefix(Self.composerPreviewPrefix) {
                    try? FileManager.default.removeItem(at: old)
                }
            }
            .alert("Couldn't export this chat", isPresented: $exportFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Please try again.")
            }
            .sheet(item: $renameRequest) { request in
                TextEntrySheet(
                    title: "Rename Chat",
                    message: "Enter a new name for this chat",
                    placeholder: "Chat name",
                    actionTitle: "Rename",
                    initialText: request.text
                ) { name in
                    if let conversation = appState.currentConversation {
                        appState.conversationManager.renameConversation(conversation, to: name)
                        appState.objectWillChange.send()
                    }
                }
            }
            // onDismiss matters: swiping the sheet away nils the binding
            // without running "Not Now", which used to leave the message
            // sitting unanswered with no banner and no explanation.
            //
            // Suppressed while voice mode is up: that screen presents this
            // same sheet itself, and two presentations of one binding means
            // UIKit silently drops one and both onDismiss handlers run.
            let chat5 = chat4
            .sheet(item: showingVoiceMode ? .constant(nil) : $viewModel.consentRequest, onDismiss: {
                viewModel.consentSheetDismissed()
            }) { request in
                ModelDownloadConsentSheet(
                    model: request.model,
                    reason: request.reason,
                    onApprove: {
                        viewModel.approveConsentAndResend()
                    },
                    onCancel: {
                        viewModel.declineConsent()
                    }
                )
            }
            let notices = chat5
            .alert("Camera Unavailable", isPresented: $showingCameraUnavailableAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Camera is not available on this device. Please use Photo Library instead.")
            }
            // Not the notice for a file that could not be attached: the
            // scan succeeded, it just didn't include everything, and
            // words about a failure over a document that was added read
            // as one.
            .alert(
                "Scan finished",
                isPresented: Binding(
                    get: { viewModel.scanNotice != nil },
                    set: { if !$0 { viewModel.scanNotice = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: viewModel.scanNotice ?? "")
            }
            .sheet(item: $shownMeter) { shown in
                ContextMeterSheet(meter: shown.meter, isSummarized: shown.isSummarized)
            }
            notices
            // A failure to save or delete, said once (see
            // `ConversationManager.lastIssue`): silence here meant a chat
            // that looked saved and was gone after a restart.
            .alert(
                "Storage problem",
                isPresented: Binding(
                    get: { appState.conversationManager.lastIssue != nil },
                    set: { if !$0 { appState.conversationManager.dismissIssue() } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: appState.conversationManager.lastIssue?.message ?? "")
            }
            .alert(
                "Clear this chat?",
                isPresented: $showingClearConfirmation
            ) {
                Button("Clear Chat", role: .destructive) {
                    viewModel.clearConversation()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All messages in this chat will be deleted. This can't be undone.")
            }
            .alert("Delete Chat?", isPresented: $showingDeleteConfirmation) {
                Button("Delete", role: .destructive) {
                    if let conversation = appState.currentConversation {
                        ProjectActions.deleteChat(conversation, appState: appState)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This chat will be permanently deleted.")
            }
            .sheet(isPresented: $showingNewProjectName) {
                TextEntrySheet(
                    title: "New Project",
                    message: "A project keeps chats together and gives the AI instructions, notes and files that apply only there.",
                    placeholder: "Project name",
                    actionTitle: "Create"
                ) { name in
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, let conversation = appState.currentConversation else { return }
                    let folder = appState.conversationManager.createFolder(name: trimmed)
                    appState.conversationManager.moveConversation(conversation, to: folder)
                    appState.objectWillChange.send()
                    appState.engine.resetSessions()
                }
            }
            .sheet(isPresented: $showingMoveToProject, onDismiss: {
                if createsProjectAfterMove {
                    createsProjectAfterMove = false
                    showingNewProjectName = true
                }
            }) {
                MoveToFolderSheet(
                    conversation: appState.currentConversation,
                    folders: appState.conversationManager.folders,
                    onMove: { folder in
                        if let conversation = appState.currentConversation {
                            appState.conversationManager.moveConversation(conversation, to: folder)
                            appState.objectWillChange.send()
                            // The chat now follows another project's
                            // instructions, or none.
                            appState.engine.resetSessions()
                        }
                        showingMoveToProject = false
                    },
                    onNewProject: {
                        createsProjectAfterMove = true
                        showingMoveToProject = false
                    },
                    onCancel: { showingMoveToProject = false }
                )
            }
        }
        .onAppear {
            viewModel.appState = appState
            viewModel.loadConversation(appState.currentConversation)
            // A route set before this view existed (cold launch from a
            // widget or Control Center) would never fire onChange.
            applyPendingRoute()
            #if DEBUG
            openDemoScreen()
            // UI tests: pictures and files in the composer without the
            // system pickers (AIG_TEST_CHAT_UI_ATTACH), and the notices
            // no test can stage (AIG_TEST_CHAT_UI_WARNING).
            Task { await ChatUITestContent.fillComposerIfAsked(viewModel) }
            Task { await TranscriptProbe.shared.runIfAsked(viewModel) }
            if ChatUITestContent.focusesComposer {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    isInputFocused = true
                }
            }
            #endif
            // First run: say what's needed before the user types, not after.
            if !hasSeenSetup {
                hasSeenSetup = true
                if case .needsSetup = appState.engine.status {
                    showingSetup = true
                } else if appState.engine.appleIntelligence.isAvailable,
                          !AIModel.builtInModels.contains(where: { $0.isDownloaded }) {
                    showingSetup = true
                }
            }
        }
        .onChange(of: appState.currentConversation) { _, newConversation in
            viewModel.loadConversation(newConversation)
        }
        // Widgets, Control Center and Siri can ask for a specific screen.
        .onChange(of: appState.pendingRoute) { _, _ in
            applyPendingRoute()
        }
        // The composer keeps its focus between messages. When the drawer
        // opens over the chat, this screen is disabled; a disabled view that
        // still held focus swallowed the taps of the drawer's own alerts
        // (Create in New Folder did nothing). Let go of it here.
        .onChange(of: appState.showSideMenu) { _, isOpen in
            if isOpen, listStyle == .drawer { isInputFocused = false }
        }
        // An answer finished in THIS chat (not a chat being loaded, whose
        // message count also jumps): move VoiceOver onto it, and consider
        // asking for a rating now that the user has something to rate.
        .onChange(of: viewModel.lastCompletedAnswerId) { _, id in
            // Voice mode answers through this same chat; its own screen is
            // in front and keeps VoiceOver.
            guard let id, !coveringFeatureIsUp else { return }
            // Only with VoiceOver on. Without it nothing ever takes the
            // focus, so the request stayed pinned to the bubble - and once
            // the drawer covered the chat, the drawer's own alerts (New
            // Folder, Rename) stopped responding to taps.
            if UIAccessibility.isVoiceOverRunning {
                focusedMessage = id
            }
            maybeRequestReview()
            // Say so if one of the chat's documents could not be read
            // for this answer.
            Task { await viewModel.checkUnreadableDocuments() }
        }
        // A downloaded model must not keep generating from the background
        // (see `pauseForBackground`). `.inactive` is left alone: Control
        // Center and the Face ID prompt pass through it.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: viewModel.pauseForBackground()
            case .active: viewModel.resumeFromBackground()
            default: break
            }
        }
    }

    #if DEBUG
    /// Store screenshots in every language can't find screens by their
    /// translated labels, so the screen is named at launch instead.
    private func openDemoScreen() {
        guard let screen = DemoContent.screenToOpen else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            switch screen {
            case "voice": showingVoiceMode = true
            case "models": showingModelPicker = true
            case "recording": showingDemoRecording = true
            case "newchat": appState.createNewConversation()
            case "passage":
                // The document of the last answer, open at the sentence
                // the answer quotes, as a tap on its chip opens it.
                if let answer = viewModel.messages.last(where: { $0.role == .assistant }),
                   let chip = ChatViewModel.sourceChips(for: answer.sources).first(where: { $0.kind == .document }) {
                    shownSource = ShownSource(chip: chip, answerText: answer.content)
                }
            default: break
            }
        }
    }
    #endif

    private func applyPendingRoute() {
        guard let route = appState.pendingRoute else { return }
        appState.pendingRoute = nil
        switch route {
        case .voice:
            // Asked for from outside (Siri, a shortcut, Control Center):
            // the microphone opens with the screen.
            voiceModeListensOnOpen = true
            showingVoiceMode = true
        case .camera: showingLiveCamera = true
        case .translate: showingTranslate = true
        case .describe: showingSceneDescription = true
        case .recorder: showingRecorder = true
        case .newChat:
            appState.createNewConversation()
            isInputFocused = true
        }
    }

    /// Asks for a rating only after a completed answer, never on top of an
    /// error, and never while the recorder, voice mode or onboarding is up:
    /// the system prompt would land on the wrong screen.
    private func maybeRequestReview() {
        guard hasSeenSetup, !coveringFeatureIsUp, viewModel.errorBanner == nil,
              viewModel.lastAnswerFinishedNormally else { return }
        guard ReviewPrompter.shouldAskAfterAnswer() else { return }
        ReviewPrompter.markAsked()
        requestReview()
    }

    /// The recorder and the translator count their summaries and
    /// translations as good moments too; the prompt waits until their screen
    /// has closed, so it never covers a meeting or a conversation.
    private func maybeRequestReviewAfterFeature() {
        guard hasSeenSetup, !coveringFeatureIsUp else { return }
        guard ReviewPrompter.shouldAskAfterAnswer() else { return }
        ReviewPrompter.markAsked()
        Task { @MainActor in
            // Let the dismissal finish first.
            try? await Task.sleep(for: .milliseconds(600))
            requestReview()
        }
    }

    // MARK: - Toolbar

    private var chatTitle: String {
        // A private chat is named as one, not after what was said in it:
        // the title is what shows in the app switcher.
        if appState.isInPrivateChat { return L10n.text("Private Chat") }
        return appState.currentConversation?.displayTitle ?? L10n.text("New Chat")
    }

    /// The default persona is implied; any other one is named next to the
    /// model, because it changes every answer.
    private var chatSubtitle: String {
        // Where room is tight the model's short name: under the title
        // "Qwen3.5 Vision 0.8B" was cut to "Qwen3.5 Vision...", which
        // left out the one part that tells two models apart.
        let model = ChatBarLayout.modelName(appState.engine.selectedModel.name, room: room)
        guard let persona = personaStore.selected, !isDefaultPersona(persona) else { return model }
        return L10n.text("\(model) · \(persona.name)")
    }

    private func isDefaultPersona(_ persona: Persona) -> Bool {
        persona.isBuiltIn && persona.instructions.isEmpty
    }

    /// Picker selection for the persona submenu. The store uses nil for the
    /// plain assistant; the picker needs a concrete id, so the built-in
    /// "General Assistant" stands in for nil both ways.
    private var personaSelection: Binding<UUID?> {
        Binding(
            get: {
                personaStore.selectedId ?? personaStore.all.first(where: isDefaultPersona)?.id
            },
            set: { newId in
                let chosen = personaStore.all.first { $0.id == newId }
                personaStore.selectedId = chosen.map(isDefaultPersona) == true ? nil : newId
                // The system prompt changed; sessions rebuild on the next turn.
                appState.engine.resetSessions()
            }
        )
    }

    /// Every item has an icon and a title. On iPhone Duo the system lays
    /// these out vertically beside the display when the device is closed,
    /// and only items with a symbol make it into that bar; an item that is
    /// a custom view simply disappears. Titles feed the overflow menu.
    ///
    /// New Chat has the bar's one place beside the menu: it is the most
    /// frequent thing done from a chat, and until 4.0 it took opening the
    /// chat list to find it. The model, which had that place, is the first
    /// item of the menu and shows there which one is in use.
    ///
    /// Where room is tight (`ChatBarLayout`) the place goes to the title
    /// instead and New Chat is the first item of the menu: with three
    /// buttons in a bar 320 pt wide at a large text size the title was
    /// "Neuer C..." and "Privater...", and the model "Qwen3.5 Vision...".
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Chats", systemImage: "line.3.horizontal") {
                appState.toggleSideMenu(twoPane: listStyle == .sidebar)
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .accessibilityLabel(Text("Chats menu"))
            // For the UI tests that run in another language: the label is
            // translated, and its German wording has changed twice.
            .accessibilityIdentifier("chats-menu")
        }

        if #available(iOS 27, *) {
            // Kept out of the overflow menu. (When the bar is too narrow
            // for the title the system hides the title rather than fold
            // items away, so priority is not what keeps the title on
            // screen; `MainView` leaves the chat wide enough instead.)
            if ChatBarLayout.showsNewChatInBar(room) {
                ToolbarItem(placement: .primaryAction) {
                    newChatButton
                }
                .visibilityPriority(.high)
            }

            // The system's own overflow menu, so people find everything in
            // one place when space is tight, rather than an app-specific
            // ellipsis beside the system's.
            ToolbarOverflowMenu {
                chatMenuItems
            }
        } else {
            if ChatBarLayout.showsNewChatInBar(room) {
                ToolbarItem(placement: .topBarTrailing) {
                    newChatButton
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Chat Options", systemImage: "ellipsis") {
                    chatMenuItems
                }
                .accessibilityLabel(Text("Chat options"))
            }
        }
    }

    /// Command-N is the app's own command (`AppCommands`); this is the
    /// same thing within reach of a thumb.
    private var newChatButton: some View {
        Button("New Chat", systemImage: "square.and.pencil") {
            appState.createNewConversation()
        }
        .accessibilityIdentifier("chat-new-chat")
    }

    /// Hardware-keyboard shortcuts for commands that otherwise sit inside a
    /// menu. On iPadOS a shortcut on a button in a closed `Menu` does not
    /// fire, so these are zero-size buttons that are always in the view
    /// tree; their titles are what the Command-key overlay lists. (Send,
    /// Stop and Chats carry theirs.)
    @ViewBuilder
    private var keyboardShortcutButtons: some View {
        // Each button is hidden from accessibility on its own: hiding only
        // the container left them visible to VoiceOver (and UI tests) as
        // invisible duplicates of the real Stop and Regenerate controls.
        ZStack {
            Button("Regenerate") {
                viewModel.regenerateLastResponse()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(viewModel.isGenerating || viewModel.messages.isEmpty)
            .accessibilityHidden(true)

            Button("Choose Model") {
                showingModelPicker = true
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .accessibilityHidden(true)

            // Escape is on the Stop button itself; Command-period is the
            // other "stop" every Mac and iPad user knows.
            if viewModel.isGenerating {
                Button("Stop") {
                    viewModel.stopGeneration()
                }
                .keyboardShortcut(".", modifiers: .command)
                .accessibilityHidden(true)
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The persona this chat answers as, by name: the menu's subtitle.
    private var currentPersonaName: String {
        (personaStore.selected ?? personaStore.all.first(where: isDefaultPersona))?.name ?? ""
    }

    /// One list for both overflow menus (iOS 27's system menu and the
    /// pre-27 ellipsis), so they can never drift apart. Three groups: how
    /// this chat answers, what can be done with the chat, and the two
    /// commands that delete. Regenerate, which acts on one answer, is on
    /// that answer (`AnswerActionRow`) and keeps its shortcut.
    @ViewBuilder
    private var chatMenuItems: some View {
        // Where the bar has no room for it, New Chat is here, first.
        if !ChatBarLayout.showsNewChatInBar(room) {
            Section {
                newChatButton
            }
        }

        Section {
            // The current value as the item's second line: the menu is
            // where the chat says which model and persona answer it.
            Button {
                showingModelPicker = true
            } label: {
                Label("Model", systemImage: "cube")
                Text(verbatim: appState.engine.selectedModel.name)
            }
            .accessibilityIdentifier("chat-menu-model")

            // A submenu with checkmarks: the persona applies to every answer,
            // and it used to be visible only three taps deep in Settings.
            Menu {
                Picker("Persona", selection: personaSelection) {
                    ForEach(personaStore.all) { persona in
                        Label(persona.name, systemImage: persona.symbol)
                            .tag(Optional(persona.id))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Persona", systemImage: "person.crop.circle")
                Text(verbatim: currentPersonaName)
            }
        }

        Section {
            Button("Rename", systemImage: "pencil") {
                renameRequest = SelectableText(text: appState.currentConversation?.displayTitle ?? "")
            }
            .disabled(appState.currentConversation == nil || appState.isInPrivateChat)

            // Filing a chat was possible from the chat list only.
            Button("Move to Project...", systemImage: "folder") {
                showingMoveToProject = true
            }
            .disabled(appState.currentConversation == nil || appState.isInPrivateChat)

            Menu("Share", systemImage: "square.and.arrow.up") {
                // For the "paste it into Notes" case, where a file is one step too many.
                Button("Copy as Text", systemImage: "doc.on.doc") {
                    guard let conversation = appState.currentConversation else { return }
                    UIPasteboard.general.string = ConversationExporter.markdown(for: conversation)
                    viewModel.confirmCopy()
                }

                Button("Export as Markdown", systemImage: "doc.text") {
                    guard let conversation = appState.currentConversation else { return }
                    if let url = ConversationExporter.markdownFile(for: conversation) {
                        exportURL = url
                    } else {
                        exportFailed = true
                    }
                }

                Button("Export as PDF", systemImage: "doc.richtext") {
                    guard let conversation = appState.currentConversation else { return }
                    if let url = ConversationExporter.pdfFile(for: conversation) {
                        exportURL = url
                    } else {
                        exportFailed = true
                    }
                }
            }
            .disabled(viewModel.messages.isEmpty)

            // How much of the model's window this chat fills.
            Button("Chat Length", systemImage: "chart.bar") {
                shownMeter = ShownContextMeter(
                    meter: viewModel.contextMeter(), isSummarized: viewModel.summaryMarkerMessageId != nil)
            }

            // A chat that leaves nothing behind. Also in the New Chat
            // button's menu in the chat list.
            if appState.isInPrivateChat {
                Button("Keep This Chat", systemImage: "tray.and.arrow.down") {
                    viewModel.keepPrivateChat()
                }
            } else {
                Button("New Private Chat", systemImage: "eye.slash") {
                    appState.startPrivateChat()
                    isInputFocused = true
                }
            }
        }

        Section {
            // The two commands that delete, behind one row. With both in
            // the list the menu was taller than the system lets a menu be
            // on an iPhone as soon as a few titles took two lines (in
            // Russian "Переместить в проект..." and "Новый приватный
            // чат" do), and its last row, Delete Chat, was cut off at the
            // menu's edge. Each still asks before it does anything.
            Menu("Delete", systemImage: "trash") {
                Button("Clear Chat", systemImage: "eraser", role: .destructive) {
                    showingClearConfirmation = true
                }
                .disabled(viewModel.messages.isEmpty)

                // A chat could be emptied from here but only deleted from
                // the chat list.
                Button("Delete Chat", systemImage: "trash", role: .destructive) {
                    showingDeleteConfirmation = true
                }
                // A private chat is deleted by leaving it.
                .disabled(appState.currentConversation == nil || appState.isInPrivateChat)
            }
            .accessibilityIdentifier("chat-menu-delete")
        }
    }

    // MARK: - Messages Scroll View

    /// Follows the newest message: to the bottom edge of the transcript,
    /// after the update that asked for it, once, and not animated.
    ///
    /// Behind this function and the plain stack of the transcript
    /// (`TranscriptStack`) is one hang, in which the main thread never
    /// leaves a single SwiftUI update.
    ///
    /// What it is, from samples of the hung app in the Simulator (iOS
    /// 26.5): the lazy stack asks for rows to be made ready ahead of
    /// need (`LazyLayoutViewCache.signalPrefetch`), and that request is
    /// run as a transaction of its own at the end of the update
    /// (`Update.dispatchActions`, `GraphHost.asyncTransaction`). The
    /// transaction is flushed within the same update
    /// (`GraphHost.flushTransactions`) and places the lazy rows again
    /// (`LazySubviewPlacements.placeSubviews`), with a scroll to the end
    /// still being dispatched (`ScrollActionDispatcher`); the placement
    /// signals the next prefetch. None of the circle is the app's code
    /// and none of it waits for the run loop: a livelock inside the
    /// framework, which a scroll view held at its bottom edge over lazy
    /// rows of very different heights can get into.
    ///
    /// It was first seen in 3.x with `withAnimation { proxy.scrollTo(...) }`
    /// on the second message of a chat, and seemed gone once the scroll
    /// was not animated. It was not. With the transcript a `LazyVStack`,
    /// the app hung at the next Send after the transcript had been
    /// scrolled through accessibility: what XCUITest does to tap a row
    /// that is off screen (the request VoiceOver makes when its focus
    /// moves to such a row; with VoiceOver itself it was not tried). A UI
    /// test that taps the offer to remember under an earlier message and
    /// then sends hung in 4 runs of 4 with the lazy stack and in none of
    /// 6 with a plain one, the same build, the stack chosen by a launch
    /// setting. The same steps on release/3.0, before any 4.0 change to
    /// this file, hung in the one run of five in which XCUITest had to
    /// scroll.
    ///
    /// Tried then, and not what cured it (the test still hung with all
    /// of them in place): no animation anywhere near the transcript, the
    /// typing dots without their repeating animation, this scroll made
    /// after the update instead of inside it, the scroll going to the
    /// bottom edge (`ScrollPosition`) instead of to a row, no
    /// `defaultScrollAnchor`. They are kept where they are simpler or
    /// kinder anyway (a notice that does not animate the transcript's
    /// height, one scroll per update); the anchor is back.
    ///
    /// Which property of the rows sets it off is still not known. With
    /// the transcript as it is drawn since the 4.0 design pass (answers
    /// on the page instead of in a bubble, the composer floating over the
    /// transcript's end) the lazy stack went through the same test, and
    /// through `testSendingAfterTheTranscriptWasScrolledThroughAccessibilityStillAnswers`,
    /// 17 times without hanging once; 9 of those with the composer back
    /// under the transcript, and 4 of them also with the hard top edge
    /// and without the alignment anchor, which is as near to the old
    /// arrangement as the new rows allow. So it was something about the
    /// old rows, and a lazy stack that happens not to hang with today's
    /// rows is not one to ship: the next change to a row could be the
    /// one that brings it back.
    ///
    /// So: no lazy stack in the transcript. A long chat is windowed
    /// instead (`transcriptWindow`), earlier messages come a page at a
    /// time as they are scrolled to, and a row is built again only when
    /// what it shows has changed (`TranscriptRow`). Measured with
    /// `TranscriptProbe` on a chat of 500 messages, in the Simulator, in
    /// a debug build, on a Mac busy with other builds (the figures
    /// compare the two stacks and say little about a phone): the same
    /// answer streamed in 3 s into the plain stack of 80 rows and in 3 to
    /// 4 s into the lazy stack of all 500; a scripted scroll through the
    /// 80 rows drew 135 to 154 frames where the lazy stack drew 86 to
    /// 111; Send held the main thread for 0.3 s with either. Before
    /// `TranscriptRow` the plain stack took 6 to 10 s for that answer.
    /// Showing all 500 rows at once held the main thread for 2 s, a page
    /// of 80 for a fifth of that.
    private func scrollToEnd() {
        guard !scrollFacts.followIsScheduled else { return }
        scrollFacts.followIsScheduled = true
        DispatchQueue.main.async {
            scrollFacts.followIsScheduled = false
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                transcriptPosition.scrollTo(edge: .bottom)
            }
        }
    }

    private var messagesScrollView: some View {
        ScrollView {
            // Capped reading width: on an iPad in landscape an uncapped
            // bubble is ~200 characters per line, which is unreadable.
            // Every other screen already caps; the chat did not.
            // A plain stack, never a lazy one: see `scrollToEnd`.
            TranscriptStack {
                let shown = viewModel.messages.suffix(transcriptWindow)
                let lastMessageId = viewModel.messages.last?.id
                // Which messages have other versions: asked once for
                // the whole transcript, not once per row.
                let versions = viewModel.versionPositions()
                let projectInstructions = currentProjectInstructions
                // Which messages have the time above them: the first of
                // a day, and the first after a pause in the chat.
                let timed = TranscriptTimes.headed(shown.map { ($0.id, $0.timestamp) })
                // A long chat shows its newest messages and a way to the
                // ones before: every row on screen is built, and several
                // hundred at once would be a slow way to open a chat.
                if viewModel.messages.count > transcriptWindow {
                    ShowEarlierMessagesButton {
                        showEarlierMessages()
                    }
                }
                ForEach(shown, id: \.id) { message in
                    // Only an answer that ends the chat: with an
                    // unanswered question after it, the new answer
                    // would land under the wrong question.
                    let canRegenerate = message.role == .assistant && !viewModel.isGenerating
                        && message.id == lastMessageId
                    // A question that ends the chat with nothing
                    // under way and nothing said about it.
                    let isUnanswered = message.role == .user && message.id == lastMessageId
                        && nothingIsAnsweringIt
                    let showsTime = timed.contains(message.id)
                    let version = versions[message.id]
                    // Drawn again only when something it shows has
                    // changed (`TranscriptRow`): every word of a streamed
                    // answer comes through this body, and without the
                    // gate every message on screen was built again for
                    // each of them.
                    TranscriptRow(key: rowKey(
                        for: message, canRegenerate: canRegenerate, isUnanswered: isUnanswered,
                        showsTime: showsTime, version: version, projectInstructions: projectInstructions
                    )) {
                        messageRow(
                            message,
                            canRegenerate: canRegenerate,
                            isUnanswered: isUnanswered,
                            showsTime: showsTime,
                            version: version,
                            projectInstructions: projectInstructions
                        )
                    }
                    .equatable()
                    .id(message.id.uuidString)
                }

                // Live streaming bubble
                if let streaming = viewModel.streamingText {
                    StreamingBubble(text: streaming)
                        .id("streaming")
                } else if viewModel.isGenerating {
                    // While the model is still being fetched or loaded
                    // the chip explains the wait; the indicator's own
                    // "reading the conversation" copy would be wrong.
                    TypingIndicator(modelIsLoading: engineIsLoadingModel)
                        .id("typing")
                }
            }
            .dsScreenMargin()
            .padding(.vertical, DS.Space.m)
            .dsReadableWidth(DS.Size.chatWidth)
        }
        // Nothing in the transcript animates with the rest of the
        // screen, neither a row coming or going nor the transcript's
        // own size: a message that slides in while the answer streams
        // under it reads as a jump, not as motion.
        .transaction { $0.animation = nil }
        // Dragging the transcript pulls the keyboard down with it, as in
        // Messages; before this there was no gesture to get it out of
        // the way once Send stopped dismissing it.
        .scrollDismissesKeyboard(.interactively)
        // Scrolling up while an answer streams used to be impossible:
        // every token yanked the view back down. Follow the answer only
        // while the user is still at the bottom.
        //
        // Unpin only when the reader moves the transcript: a finger's
        // drag here, every other way of scrolling below. Deriving it
        // from position alone unlatches on any large layout jump - a
        // code block or table appearing - and the answer stops following
        // for no reason the user can see.
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    // Only when there is somewhere to scroll: a
                    // rubber-band pull on a short chat unpinned with
                    // no way back until content grew.
                    if value.translation.height > 0, scrollFacts.isScrollable { isPinnedToBottom = false }
                }
        )
        // A trackpad, a mouse wheel, the keyboard and VoiceOver scroll
        // without a drag for the gesture above to see: on an iPad with a
        // pointer, and on a Mac, an answer being written kept pulling its
        // reader back down. What every way of scrolling shares is that
        // the transcript moved and nothing else about it changed
        // (`TranscriptFollow`): moved up and away from the end, the
        // reader is let go; moved down to the end, they are followed
        // again. After the layout pass that reported it: view state
        // written inside the pass starts another one.
        .onScrollGeometryChange(for: TranscriptFollow.Sample.self) { geometry in
            TranscriptFollow.Sample(geometry)
        } action: { old, new in
            // Following, at rest, just moved down (or not at all) with
            // nothing added: this is the end, and where it is.
            if isPinnedToBottom, !scrollFacts.isBeingMoved, new.isScrollable,
               new.offset > old.offset - 0.5, abs(new.contentHeight - old.contentHeight) < 0.5 {
                scrollFacts.endInset = new.endInsetAtTheEnd
            }
            guard let pinned = TranscriptFollow.pinned(
                isPinned: isPinnedToBottom, from: old, to: new, endInset: scrollFacts.endInset) else { return }
            DispatchQueue.main.async {
                guard isPinnedToBottom != pinned else { return }
                isPinnedToBottom = pinned
                if pinned { scrollToEnd() }
            }
        }
        // The rule the app has always had for coming back, kept beside
        // the one above: a reader who returns to within a few lines of
        // the end from further up is followed again. (The one above is
        // meant to take back a reader who never went that far as well;
        // in a UI test that drags back down to the end it did not, and
        // why is not known yet. This one is known from every release.)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            let bottom = geometry.contentOffset.y + geometry.containerSize.height
            return bottom >= geometry.contentSize.height - 120
        } action: { _, atBottom in
            guard atBottom, !isPinnedToBottom else { return }
            DispatchQueue.main.async { isPinnedToBottom = true }
        }
        // While somebody is moving the transcript the answer does not
        // scroll it: a scroll made between two movements of a wheel
        // undid the first before it had gone far enough to count as
        // leaving. When it comes to rest and still follows, it catches
        // up with what was written meanwhile.
        // (Only when something was held back: a scroll made every time
        // the transcript comes to rest would be one made for nothing
        // after each of its own.)
        .onScrollPhaseChange { _, phase in
            scrollFacts.isBeingMoved = phase != .idle
            guard phase == .idle, scrollFacts.followWasSkipped else { return }
            scrollFacts.followWasSkipped = false
            if isPinnedToBottom { scrollToEnd() }
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentSize.height > geometry.containerSize.height
        } action: { _, scrollable in
            // Not view state: see `scrollFacts`.
            scrollFacts.isScrollable = scrollable
        }
        // Scrolled back to within a screen of the first message shown:
        // the page before it is added, so a long chat can be read back
        // to its beginning without a button, the way every messaging app
        // lets one. (The button is there all the same, for VoiceOver and
        // for a keyboard.) After the layout pass that reported it, like
        // the pin below.
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y < geometry.containerSize.height
        } action: { _, nearTop in
            guard nearTop, !demoOpensAtTop, !scrollFacts.earlierPageIsScheduled,
                  viewModel.messages.count > transcriptWindow else { return }
            scrollFacts.earlierPageIsScheduled = true
            DispatchQueue.main.async {
                scrollFacts.earlierPageIsScheduled = false
                showEarlierMessages()
            }
        }
        #if DEBUG
        // For `TranscriptProbe`, which scrolls the transcript by itself
        // and shows a long chat in full to measure both.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, geometry.contentSize.height - geometry.containerSize.height).rounded()
        } action: { _, distance in
            scrollFacts.scrollableDistance = distance
        }
        .onReceive(NotificationCenter.default.publisher(for: TranscriptProbe.scrollRequest)) { request in
            probeScroll(toTop: request.object as? String == "top")
        }
        .onReceive(NotificationCenter.default.publisher(for: TranscriptProbe.showAllRequest)) { _ in
            transcriptWindow = viewModel.messages.count
        }
        #endif
        // Open at the newest message. The count-based scroll below never
        // fired on a cold launch or when coming back from an empty New
        // Chat: the scroll view was created in the same update the
        // messages arrived, so there was no change to observe.
        .defaultScrollAnchor(demoOpensAtTop ? .top : .bottom)
        // A chat shorter than the screen starts under the bar, as in
        // Messages; anchored to the end like a long one, its first
        // message hung in the middle of the page.
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollPosition($transcriptPosition)
        .onChange(of: appState.currentConversation?.id, initial: true) { _, _ in
            transcriptWindow = Self.transcriptPage
            isPinnedToBottom = true
            guard !demoOpensAtTop else {
                transcriptPosition.scrollTo(edge: .top)
                return
            }
            scrollToEnd()
        }
        .onChange(of: viewModel.messages.count) { old, new in
            // What is on screen stays on screen: a new message does not
            // push the oldest one shown out of the window.
            if new > old, old > 0 { transcriptWindow += new - old }
            // A message the user just sent always scrolls; the answer
            // being appended must not yank back a reader who scrolled
            // up to re-read something while it streamed.
            guard viewModel.messages.last?.role == .user || isPinnedToBottom else { return }
            isPinnedToBottom = true
            scrollToEnd()
        }
        .onChange(of: isInputFocused) { _, focused in
            // The keyboard shrinks the scroll view but keeps its offset,
            // hiding the newest messages behind the composer.
            guard focused, isPinnedToBottom else { return }
            scrollToEnd()
        }
        .onChange(of: viewModel.streamingText) { _, newValue in
            guard newValue != nil, isPinnedToBottom else { return }
            if scrollFacts.isBeingMoved {
                scrollFacts.followWasSkipped = true
            } else {
                scrollToEnd()
            }
        }
        .onChange(of: viewModel.isGenerating) { _, generating in
            if generating {
                isPinnedToBottom = true
                scrollToEnd()
            }
        }
        // The finished answer is taller than the streamed one was: its
        // time, its sources and its versions come with it. Follow to
        // the end once more, after the row has been laid out, or the
        // last lines and the chips sit under the composer.
        .onChange(of: viewModel.lastCompletedAnswerId) { _, _ in
            guard isPinnedToBottom else { return }
            scrollToEnd()
            // And once the finished row has been measured.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if isPinnedToBottom { scrollToEnd() }
            }
        }
    }

    #if DEBUG
    /// Scrolls from one end of the transcript to the other in three
    /// seconds, a step a frame, for `TranscriptProbe` to time the frames.
    private func probeScroll(toTop: Bool) {
        Task { @MainActor in
            let start = CACurrentMediaTime()
            while true {
                let progress = min(1, (CACurrentMediaTime() - start) / 3)
                // Read each step: a lazy stack corrects its height as it goes.
                let distance = scrollFacts.scrollableDistance
                transcriptPosition.scrollTo(y: toTop ? distance * (1 - progress) : distance * progress)
                if progress >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            isPinnedToBottom = !toTop
        }
    }
    #endif

    /// No answer is being written, fetched or waited for, and no banner
    /// is offering a way on: an unanswered question may offer its own.
    private var nothingIsAnsweringIt: Bool {
        !viewModel.isGenerating && viewModel.errorBanner == nil && viewModel.consentRequest == nil
            && viewModel.pausedDownload == nil && viewModel.composer.editingMessageId == nil
    }

    /// A page more of the chat's past. What is on screen stays where it
    /// is: the transcript is anchored to its end (`defaultScrollAnchor`),
    /// so the earlier messages arrive above the top edge, as if they had
    /// been there all along, and are scrolled to by hand.
    private func showEarlierMessages() {
        guard viewModel.messages.count > transcriptWindow else { return }
        transcriptWindow += Self.transcriptPage
    }

    // MARK: - One message

    /// Everything a row of the transcript shows that can change, as one
    /// value: what `messageRow` is given and what it reads for itself.
    /// A row is built again when its key differs and not otherwise, so
    /// whatever `messageRow` comes to depend on has to be in here.
    private func rowKey(
        for message: Message,
        canRegenerate: Bool,
        isUnanswered: Bool,
        showsTime: Bool,
        version: VersionPosition?,
        projectInstructions: String?
    ) -> TranscriptRowKey {
        let isUser = message.role == .user
        return TranscriptRowKey(
            id: message.id,
            content: message.content,
            timestamp: message.timestamp,
            attachments: message.attachmentsData,
            attachmentId: message.attachmentId,
            pictureCount: attachedPictures(of: message).count,
            sources: message.sourcesData,
            speed: shownSpeed(of: message),
            showsTime: showsTime,
            startsWordForWord: message.id == viewModel.summaryMarkerMessageId,
            canEdit: viewModel.canEdit(message),
            canRegenerate: canRegenerate,
            isUnanswered: isUnanswered,
            isGenerating: viewModel.isGenerating,
            version: version,
            variant: ChatViewModel.variantPosition(of: message),
            offers: isUser ? viewModel.memorySuggestions[message.id] ?? [] : [],
            projectInstructions: message.role == .assistant ? projectInstructions : nil
        )
    }

    /// A message with everything that belongs to it in the transcript:
    /// the time and the summary marker above it, the bubble with its
    /// menu, the versions of an edited message or a regenerated answer,
    /// an offer to remember, what the answer rests on, and under the
    /// newest answer what can be done with it.
    @ViewBuilder
    private func messageRow(
        _ message: Message,
        canRegenerate: Bool,
        isUnanswered: Bool,
        showsTime: Bool,
        version: VersionPosition?,
        projectInstructions: String?
    ) -> some View {
        let isUser = message.role == .user
        let pictures = attachedPictures(of: message)
        let documents = MessageBubble.documents(of: message).filter(\.hasFileId)
        let canEdit = viewModel.canEdit(message)

        VStack(spacing: DS.Space.s) {
            // Once for a group of messages, as in Messages: above the
            // first of a day and after a pause.
            if showsTime {
                TranscriptTimeHeader(date: message.timestamp)
            }
            // Above the first message the model still reads word for
            // word in a long chat.
            if message.id == viewModel.summaryMarkerMessageId {
                SummaryMarker()
            }
            MessageBubble(
                message: message,
                pictures: pictures,
                onOpenPicture: { openPicture($0) },
                onOpenDocument: { openedDocument = $0 },
                speed: shownSpeed(of: message)
            )
            .accessibilityFocused($focusedMessage, equals: message.id)
            .contextMenu {
                // When it was sent, as the heading of the menu: the time
                // is no longer under every message.
                Section(message.timestamp.aigFormatted(date: .abbreviated, time: .shortened)) {
                Button {
                    UIPasteboard.general.string = visibleText(of: message)
                    viewModel.confirmCopy()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }

                // iOS text selection is all-or-nothing on a bubble; a
                // sentence or a number out of a long answer needs a real
                // text view.
                Button {
                    selectableText = SelectableText(text: selectableContent(of: message))
                } label: {
                    Label("Select Text", systemImage: "text.cursor")
                }

                ShareLink(item: visibleText(of: message)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }

                // One of the user's own messages goes back into the
                // composer; sending it starts a new version of the chat
                // from there, and the earlier one is kept.
                if canEdit {
                    Button {
                        viewModel.beginEditing(message)
                        isInputFocused = true
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                }

                // Regenerate only the LAST answer: regenerating a
                // middle-of-chat reply would append the new answer at the
                // bottom, out of context.
                if canRegenerate {
                    Button {
                        viewModel.regenerateResponse(for: message)
                    } label: {
                        Label("Regenerate", systemImage: "arrow.clockwise")
                    }

                    OtherModelsMenu(viewModel: viewModel, answer: message)
                }

                Button {
                    shownDetails = ChatViewModel.details(for: message)
                } label: {
                    Label("Details", systemImage: "info.circle")
                }
                }
            }
            // The bubble is one combined element, so its context menu is
            // reachable only by knowing to double-tap and hold. The same
            // actions, as VoiceOver actions. A builder, not a conditional
            // modifier, so the bubble keeps its identity when Regenerate
            // comes and goes.
            .accessibilityActions {
                Button("Copy") {
                    UIPasteboard.general.string = visibleText(of: message)
                    viewModel.confirmCopy()
                }
                Button("Share") {
                    shareText = SelectableText(text: visibleText(of: message))
                }
                Button("Select Text") {
                    selectableText = SelectableText(text: selectableContent(of: message))
                }
                if canEdit {
                    Button("Edit") {
                        viewModel.beginEditing(message)
                        isInputFocused = true
                    }
                }
                if canRegenerate {
                    Button("Regenerate") {
                        viewModel.regenerateResponse(for: message)
                    }
                }
                Button("Details") {
                    shownDetails = ChatViewModel.details(for: message)
                }
                // The attachments are inside the combined element: each
                // gets an action of its own.
                if pictures.count == 1, let picture = pictures.first {
                    Button("View full screen") { openPicture(picture.id) }
                } else {
                    ForEach(Array(pictures.enumerated()), id: \.element.id) { index, picture in
                        Button(L10n.text("View image \(index + 1) full screen")) { openPicture(picture.id) }
                    }
                }
                ForEach(documents) { document in
                    Button(L10n.text("Open \(document.name)")) { openedDocument = document }
                }
            }

            // "2 of 3" under a message that was edited: the versions of
            // the chat from this message on.
            if let version, version.count > 1 {
                HStack(spacing: 0) {
                    if isUser { Spacer(minLength: 0) }
                    VersionSwitcher(
                        position: version,
                        subject: .message,
                        isEnabled: !viewModel.isGenerating,
                        onPrevious: { viewModel.showVersion(offset: -1, at: message) },
                        onNext: { viewModel.showVersion(offset: 1, at: message) },
                        onDelete: { viewModel.deleteShownVersion(at: message) }
                    )
                    if !isUser { Spacer(minLength: 0) }
                }
                // Its outer symbol under the bubble's edge: a 44 pt target
                // puts the symbol 14 pt in from its own.
                .padding(isUser ? .trailing : .leading, -(DS.Space.m + DS.Space.xxs))
            }

            // The chat ends in a question nobody is answering (Stop
            // before the first word, the app closed mid-answer): asking
            // it again is one tap, here. It was in the chat's menu.
            if isUnanswered {
                UnansweredQuestionRow { viewModel.regenerateLastResponse() }
            }

            // "Remember this? Save / Not Now" under a message that says
            // something worth remembering.
            if isUser, let offers = viewModel.memorySuggestions[message.id], !offers.isEmpty {
                MemorySuggestionCard(
                    suggestions: offers,
                    onSave: { viewModel.acceptSuggestion($0, for: message.id) },
                    onDismiss: { viewModel.dismissSuggestion($0, for: message.id) }
                )
            }

            if message.role == .assistant {
                // What the answer rests on: "Used 2 memories", the
                // document and its page, the web page, the calculation.
                let chips = message.sourcesData == nil ? [] : ChatViewModel.sourceChips(for: message.sources)
                if !chips.isEmpty {
                    SourceChipsRow(chips: chips) { chip in
                        let source = ShownSource(
                            chip: chip, projectInstructions: projectInstructions, answerText: message.content)
                        if let page = source.webPage {
                            shownWebPage = page
                        } else {
                            shownSource = source
                        }
                    }
                }
                // "1 of 2" under an answer that was regenerated.
                if let variant = ChatViewModel.variantPosition(of: message) {
                    HStack(spacing: 0) {
                        VersionSwitcher(
                            position: variant,
                            subject: .answer,
                            isEnabled: !viewModel.isGenerating,
                            onPrevious: { viewModel.showVariant(offset: -1, of: message) },
                            onNext: { viewModel.showVariant(offset: 1, of: message) },
                            onDelete: { viewModel.deleteShownVariant(of: message) }
                        )
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, -(DS.Space.m + DS.Space.xxs))
                }
                // Under the newest answer, in sight: copying it and
                // asking again. Both were only in the menu a long press
                // brings up, which nobody finds without being told.
                if canRegenerate {
                    AnswerActionRow(
                        onCopy: {
                            UIPasteboard.general.string = visibleText(of: message)
                            viewModel.confirmCopy()
                        },
                        onRegenerate: { viewModel.regenerateResponse(for: message) }
                    )
                }
            }
        }
    }

    /// A message's pictures, from the cache or from disk, in the order
    /// they were attached.
    private func attachedPictures(of message: Message) -> [AttachedPicture] {
        guard message.attachmentId != nil || message.attachmentsData != nil else { return [] }
        return message.attachments.compactMap { attachment in
            guard attachment.type == .image, let id = attachment.fileId,
                  let image = viewModel.getImage(for: id) else { return nil }
            return AttachedPicture(id: id, image: image)
        }
    }

    /// Opens an attached photo full screen from its saved JPEG. The file
    /// is only checked on tap, not on every redraw of the transcript.
    private func openPicture(_ imageId: UUID) {
        let url = ConversationManager.imagePath(for: imageId)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        previewURL = url
    }

    /// The speed beside an answer's time, when the user asked for it.
    private func shownSpeed(of message: Message) -> String? {
        guard showAnswerSpeed, message.role == .assistant, message.statsData != nil,
              let stats = message.generationStats else { return nil }
        return ChatViewModel.shortSpeedText(stats)
    }

    /// The instructions of the project this chat belongs to, for the
    /// project chip under an answer.
    private var currentProjectInstructions: String? {
        guard let folderId = appState.currentConversation?.folderId else { return nil }
        let text = ProjectStore.shared.settings(for: folderId).instructions
        return text.isEmpty ? nil : text
    }

    /// The engine is still fetching or loading weights for this answer.
    private var engineIsLoadingModel: Bool {
        appState.engine.mlx.isDownloading || appState.engine.mlx.isPreparingModel
    }

    // MARK: - Message actions

    /// What the bubble shows: a document question without its "[file] "
    /// prefix. Copy and Share hand over this, not the stored form.
    private func visibleText(of message: Message) -> String {
        ChatViewModel.editableText(of: message)
    }

    /// For the Select Text sheet: an answer without its Markdown markers, so
    /// a selected sentence pastes as the sentence.
    private func selectableContent(of message: Message) -> String {
        message.role == .assistant
            ? MarkdownText.plainText(message.content)
            : visibleText(of: message)
    }

    private static let composerPreviewPrefix = "composer-preview-"

    /// The photo waiting in the composer, full screen. It has no file yet
    /// (attachments are written when sent), and Quick Look needs one: a
    /// protected temporary copy, removed when the preview closes. A fresh
    /// name each time, because Quick Look caches by URL.
    private func previewPendingImage(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(Self.composerPreviewPrefix + UUID().uuidString + ".jpg")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            previewURL = url
        } catch {
            // Nothing to show; the attachment itself is unaffected.
        }
    }

    // MARK: - Above the transcript

    /// What a chat says about itself above its messages: the project it
    /// belongs to, the device that answers it, and that it is private.
    private var chatHeader: some View {
        VStack(spacing: 0) {
            // Side by side while they fit; where room is tight (the
            // accessibility text sizes, a narrow screen with large
            // text) one above the other.
            let chips = room.isTight
                ? AnyLayout(VStackLayout(spacing: 0))
                : AnyLayout(HStackLayout(spacing: DS.Space.s))
            chips {
                // A chat inside a project says so, and opens the project.
                ProjectChatChip(folderId: appState.currentConversation?.folderId)
                // A model on another of the user's devices answers.
                DeviceLinkHeaderIndicator()
            }
            .dsScreenMargin()
            // Labels above the chat: larger with the text up to a point,
            // like the notices under it. At the largest sizes a project's
            // name alone was a quarter of the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            // A private chat says so for as long as it is one.
            if appState.isInPrivateChat {
                PrivateChatHeader(isBrief: room.isTight && isInputFocused) { viewModel.keepPrivateChat() }
            }
        }
    }

    // MARK: - The dock: status and composer

    /// What floats over the end of the chat: the composer's panel and,
    /// above it, whatever the app has to say just now.
    private var composerDock: some View {
        VStack(spacing: DS.Space.s) {
            jumpToLatestButton
            statusSlot
            composerPanel
        }
        .dsScreenMargin()
        .padding(.top, DS.Space.xs)
        .padding(.bottom, DS.Space.s)
        // Same reading width as the transcript, so the composer sits
        // under the messages rather than stretching across a wide display.
        .dsReadableWidth(DS.Size.chatWidth)
        // The transcript fades out behind the dock and is gone by the
        // middle of it. The system's soft edge alone left the lines
        // that had passed under the composer legible in the strip
        // between it and the bottom of the screen.
        .background {
            DS.Palette.background
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.55),
                            .init(color: .black, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom)
                }
                .ignoresSafeArea(.container, edges: .bottom)
                .allowsHitTesting(false)
        }
        // The dock grew or shrank (a notice came, the message ran to a
        // second line): the end of the transcript is somewhere else now,
        // and a reader who was there stays there.
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height.rounded()
        } action: { _ in
            if isPinnedToBottom { scrollToEnd() }
        }
    }

    /// Scrolling up while an answer streams stops the transcript from
    /// following it; this is the way back.
    @ViewBuilder
    private var jumpToLatestButton: some View {
        if !isPinnedToBottom, viewModel.isGenerating {
            Button {
                isPinnedToBottom = true
                scrollToEnd()
            } label: {
                Label("Jump to Latest", systemImage: "arrow.down")
                    .font(DS.TextRole.support.font.weight(.medium))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .padding(.horizontal, DS.Space.l)
                    .frame(minHeight: DS.Size.touchTarget)
                    .dsGlass(interactive: true)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// The one place above the composer for what the app has to say: an
    /// error with a way on, a notice, a download. Until 4.0 these were
    /// eight strips, each in its own colour, radius and type size, and
    /// each as wide as the screen.
    ///
    /// They come and go without animation: each changes how much of the
    /// transcript shows, and the transcript does not animate (see the
    /// `transaction` on its scroll view).
    @ViewBuilder
    private var statusSlot: some View {
        Group {
            // Inline error with Try Again.
            if let error = viewModel.errorBanner {
                errorBanner(error)
            }

            // An answer from another device that did not arrive, or not
            // all of it: what this device can do instead.
            DeviceLinkInterruptionBanner()

            // Confirmation that something was saved to private memory.
            if let notice = viewModel.memoryNotice {
                DSBanner(.success, message: Text(verbatim: notice), onDismiss: { viewModel.memoryNotice = nil })
                    .chatDockSurface()
                    // Keyed to the text: a second fact saved within six
                    // seconds otherwise inherited the first one's timer.
                    .task(id: notice) {
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        viewModel.memoryNotice = nil
                    }
            }

            // A document the last answer had to do without.
            if let warning = viewModel.composer.documentWarning {
                ComposerNotice(text: warning, tone: .warning) {
                    viewModel.composer.documentWarning = nil
                }
                .accessibilityIdentifier("document-warning")
            }

            // A file that could not be attached. Above the composer and
            // not in an alert: nothing here has to be answered first, and
            // an alert kept New Chat from the Mac's menu from working.
            if let failure = viewModel.composer.attachmentFailure {
                ComposerNotice(text: failure, tone: .warning) {
                    viewModel.composer.attachmentFailure = nil
                }
                .accessibilityIdentifier("attachment-failure")
            }

            // The attachment limit, or a private chat that was kept.
            if let notice = viewModel.composer.notice {
                ComposerNotice(text: notice) {
                    viewModel.composer.notice = nil
                }
                // No timer: it stays until it is dismissed, the
                // message is sent or room is made. A notice that goes
                // by itself is gone before a slow reader, or VoiceOver,
                // has got to it.
                .accessibilityIdentifier("composer-notice")
            }

            // Storage failure warning: chats aren't being saved.
            if let storageError = appState.conversationManager.storageError {
                DSBanner(.error, message: Text(verbatim: storageError))
                    .chatDockSurface()
            }

            // Download progress, preparing, needs setup.
            engineStatusChip

            if viewModel.isRecognizingText {
                Group {
                    if viewModel.scanProgress > 0 {
                        DSProgressRow(
                            title: Text("Reading the text on this device..."), progress: viewModel.scanProgress)
                    } else {
                        DSLoadingRow("Reading the text on this device...")
                    }
                }
                .dsCard(padding: DS.Space.m)
            }
        }
        // Larger with the text up to a point: at the largest sizes one
        // notice filled the screen and pushed the chat off it. VoiceOver
        // reads all of it either way.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    // MARK: - Engine status

    @ViewBuilder
    private var engineStatusChip: some View {
        Group {
            if let paused = viewModel.unfinishedDownload {
                pausedDownloadCard(paused)
            } else {
                activeEngineStatus
            }
        }
        .alert(
            Text(verbatim: downloadToRemove.map { L10n.text("Delete \($0.name)?") } ?? ""),
            isPresented: Binding(get: { downloadToRemove != nil }, set: { if !$0 { downloadToRemove = nil } }),
            presenting: downloadToRemove
        ) { model in
            Button("Delete", role: .destructive) { viewModel.removeDownload(of: model) }
            Button("Cancel", role: .cancel) {}
        } message: { model in
            Text(verbatim: L10n.text("This frees \(AIModel.formattedBytes(ModelManager.shared.downloadedSizeBytes(for: model))) right away. You can download \(model.name) again anytime."))
        }
    }

    /// A download paused from its card. The partial files are kept, so
    /// Resume continues rather than starting over.
    private func pausedDownloadCard(_ model: AIModel) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(DS.Palette.textSecondary)
                    .accessibilityHidden(true)
                Text(L10n.text("\(model.name) · \(L10n.text("Paused"))"))
                    .font(DS.TextRole.detail.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            DSFlow {
                Button {
                    viewModel.resumeDownload(of: model)
                } label: {
                    Text("Resume")
                }
                .buttonStyle(.dsSecondary(.compact))
                Button {
                    downloadToRemove = model
                } label: {
                    Text("Remove")
                }
                .buttonStyle(.dsQuiet)
                .accessibilityIdentifier("remove-download")
            }
        }
        .dsCard(padding: DS.Space.m)
    }

    /// What a stalled or parked download has to say, under its bar.
    private var downloadWarning: (symbol: String, text: String)? {
        if appState.engine.mlx.isWaitingForWiFi {
            // Parked, not stalled: the Wi-Fi-only setting is doing its
            // job on cellular, and the system waits silently.
            return ("wifi.slash", L10n.text("Waiting for Wi-Fi. Connect to Wi-Fi, or turn off \"Download over Wi-Fi only\" in Settings."))
        }
        if appState.engine.mlx.isDownloadStalled {
            return ("exclamationmark.triangle.fill", L10n.text("Download stalled. Check your internet connection."))
        }
        return nil
    }

    @ViewBuilder
    private var activeEngineStatus: some View {
        switch appState.engine.status {
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    // Three steady lines (`DSProgressRow`): the model's
                    // name (it does not change while the bytes tick), the
                    // bar, and the figures on one line that shrinks rather
                    // than wraps. Name, bar and figures used to share one
                    // line; with large text the figures re-wrapped on
                    // every update and the whole strip jumped up and down
                    // for the length of the download.
                    DSProgressRow(
                        title: Text(L10n.text("Downloading \(loadingModelName)")),
                        detail: Text(verbatim: downloadDetailText(progress: progress)),
                        progress: progress)
                    // The warning colour on the symbol only: as text on
                    // a card it is too light for the people who most
                    // need to read it.
                    if let warning = downloadWarning {
                        Label {
                            Text(verbatim: warning.text)
                                .dsText(.support)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: warning.symbol)
                                .foregroundStyle(DS.Palette.warning)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // One element with its own label: `.combine` kept only the
                // model's name once the bar sat between it and the figures,
                // so VoiceOver never heard how far the download had got.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(downloadAccessibilityLabel(progress: progress)))
                .accessibilityAddTraits(.updatesFrequently)

                // The only way to stop a transfer used to be the composer's
                // red Stop, which reads as "stop generating". Outside the
                // combined element so VoiceOver reaches it.
                Button {
                    viewModel.pauseDownload()
                } label: {
                    Image(systemName: "pause.fill")
                }
                .buttonStyle(.dsIcon(.soft))
                .accessibilityLabel(Text("Pause"))
            }
                if let id = appState.engine.mlx.loadingModelId, let model = AIModel.model(withId: id) {
                    Button {
                        downloadToRemove = model
                    } label: {
                        Text("Stop and Remove")
                    }
                    .buttonStyle(.dsQuiet)
                    .accessibilityIdentifier("remove-download")
                }
            }
            .dsCard(padding: DS.Space.m)
        case .preparing:
            DSLoadingRow(text: Text("Preparing \(loadingModelName)..."))
                .dsCard(padding: DS.Space.m)
        case .needsSetup:
            // This state was computed and never rendered, so on a device
            // without Apple Intelligence the app looked completely ready and
            // only demanded a 1.8 GB download after the user's first message.
            SetupPrompt { showingSetup = true }
        default:
            EmptyView()
        }
    }

    /// The model being fetched or loaded right now - not necessarily the
    /// selected one (an image question on Apple Intelligence borrows a
    /// vision model, and the chip used to say "Preparing Apple Intelligence").
    private var loadingModelName: String {
        appState.engine.mlx.loadingModelName ?? appState.engine.selectedModel.name
    }

    /// The chip as VoiceOver reads it: name, figures and any warning, with
    /// commas where the screen shows separate lines and a middle dot.
    private func downloadAccessibilityLabel(progress: Double) -> String {
        var parts = [L10n.text("Downloading \(loadingModelName)")]
        parts.append(contentsOf: downloadDetailParts(progress: progress))
        if appState.engine.mlx.isWaitingForWiFi {
            parts.append(L10n.text("Waiting for Wi-Fi. Connect to Wi-Fi, or turn off \"Download over Wi-Fi only\" in Settings."))
        } else if appState.engine.mlx.isDownloadStalled {
            parts.append(L10n.text("Download stalled. Check your internet connection."))
        }
        return parts.joined(separator: ", ")
    }

    private func downloadDetailText(progress: Double) -> String {
        downloadDetailParts(progress: progress).joined(separator: " · ")
    }

    /// "213 MB of 1.8 GB", "about 4 min left" when byte counts are known,
    /// falling back to a simple percentage. The model's name is on the line
    /// above.
    private func downloadDetailParts(progress: Double) -> [String] {
        let mlx = appState.engine.mlx
        var parts: [String] = []
        if mlx.totalDownloadBytes > 1, mlx.downloadedBytes > 0 {
            let done = ByteCountFormatter.string(fromByteCount: mlx.downloadedBytes, countStyle: .file)
            let total = ByteCountFormatter.string(fromByteCount: mlx.totalDownloadBytes, countStyle: .file)
            parts.append(L10n.text("\(done) of \(total)"))
        } else {
            // Locale-aware: "45 %" in French, "%45" in Turkish.
            parts.append(progress.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale)))
        }
        // "213 MB of 1.8 GB" says nothing about whether to wait or walk away.
        if let eta = remainingTimeText {
            parts.append(L10n.text("about \(eta) left"))
        }
        return parts
    }

    /// "4 min" / "40 sec" from the download's measured speed; nil until the
    /// service has enough data for an honest estimate.
    private var remainingTimeText: String? {
        guard let seconds = appState.engine.mlx.estimatedSecondsRemaining,
              seconds.isFinite, seconds > 0 else { return nil }
        let whole = Int64(seconds.rounded())
        // Minutes are precise enough past one; seconds tick distractingly.
        let duration: Duration
        let units: Set<Duration.UnitsFormatStyle.Unit>
        if whole >= 60 {
            duration = .seconds(max(60, (whole + 30) / 60 * 60))
            units = [.hours, .minutes]
        } else {
            duration = .seconds(max(1, whole))
            units = [.seconds]
        }
        return duration.formatted(.units(allowed: units, width: .abbreviated).locale(L10n.locale))
    }

    // MARK: - Error banner

    private func errorBanner(_ error: ChatViewModel.ErrorBanner) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            DSBanner(
                // Something failed and can be tried again, or something
                // the app wants known (an answer that will come when a
                // download has finished).
                error.canRetry ? .error : .warning,
                message: Text(verbatim: error.message),
                actionTitle: error.canRetry ? Text("Try Again") : nil,
                action: error.canRetry ? { viewModel.retryLastRequest() } : nil,
                onDismiss: { viewModel.errorBanner = nil }
            )
            .chatDockSurface()

            // The model did not fit in memory: the way on is the
            // next smaller one, one tap away, not a trip to the
            // model list to guess which that is.
            if let smaller = viewModel.smallerModelOffer {
                Button {
                    viewModel.useSmallerModel(smaller)
                } label: {
                    // The model's name is the point: the button's label
                    // wraps rather than end in "Use Q...".
                    Label("Use \(smaller.name) Instead", systemImage: "arrow.down.right.circle")
                }
                .buttonStyle(.dsSecondary(.compact))
                .background(DS.Palette.background, in: Capsule())
                .accessibilityIdentifier("use-smaller-model")
            }
        }
    }

    // MARK: - Empty State View

    /// The quick actions, a given number side by side.
    private func quickActionGrid(columns: Int) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.m, alignment: .top), count: columns),
            spacing: DS.Space.m
        ) {
            quickActions
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: DS.Space.xl) {
                VStack(spacing: DS.Space.s) {
                    // A landscape phone has about 350 pt to work with: the
                    // hero is the title alone there, so the quick actions
                    // are on screen.
                    // Nor where room is tight (the accessibility text
                    // sizes, a narrow screen with large text), where the
                    // room belongs to the words.
                    if verticalSizeClass != .compact, !room.isTight {
                        EmptyChatHero()
                            .padding(.bottom, DS.Space.xs)
                    }

                    Text("Start a Chat")
                        .dsText(.title)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)

                    // True whatever switches are on: "everything stays on
                    // your device" is left out when Online lookup or
                    // iCloud sync is switched on.
                    Text(verbatim: ScreenTruth.emptyChat(truth))
                        .dsText(.detail)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // These are the app's actual capabilities, not just
                // "attach something". Nine features had been living behind a
                // "+" button labelled "Add photo or document", where nobody
                // would ever find them.
                //
                // One to a row where room is tight (the accessibility
                // text sizes, and a narrow screen with large text: an
                // iPhone SE with Display Zoom and the largest ordinary
                // size had two cards of 138 pt, and "Umgebung
                // beschreiben" in four pieces), where a card needs the
                // width for its words; otherwise three side by side
                // where the chat is wide enough for three (an iPad
                // without its chat list, a phone on its side) and two
                // where it is not. By the width the chat has, not by the
                // size class: beside its chat list an iPad's chat is no
                // wider than a phone's. On an iPhone Duo folded like a
                // book, two columns put the gutter on the hinge rather
                // than every card across it.
                if QuickActionLayout.usesRows(room) {
                    quickActionGrid(columns: 1)
                        .environment(\.quickActionRows, true)
                } else {
                    ViewThatFits(in: .horizontal) {
                        quickActionGrid(columns: 3)
                            .frame(minWidth: 520)
                        quickActionGrid(columns: 2)
                    }
                }

                // The smallest models answer with the same confidence whether
                // they are right or not (a tester was told the German flag is
                // white, red and green). Say so where a chat begins, not in a
                // terms screen nobody reads.
                if appState.engine.selectedModel.prefersCompactPrompt {
                    DSBanner(
                        .info,
                        message: Text("Small models like \(appState.engine.selectedModel.name) often get facts wrong. Check anything important."))
                }
            }
            .dsScreenMargin()
            .padding(.top, verticalSizeClass == .compact ? DS.Space.m : DS.Space.xxl)
            .padding(.bottom, DS.Space.l)
            .dsReadableWidth()
        }
    }

    /// What the app can do besides answering a typed question, as cards.
    @ViewBuilder
    private var quickActions: some View {
        QuickActionButton(
            icon: "waveform",
            title: L10n.text("Talk Out Loud"),
            subtitle: L10n.text("A hands-free voice conversation")
        ) {
            voiceModeListensOnOpen = false
            showingVoiceMode = true
        }

        QuickActionButton(
            icon: "waveform.badge.mic",
            title: L10n.text("Record a Meeting"),
            subtitle: L10n.text("Transcript, summary and action items")
        ) {
            showingRecorder = true
        }

        QuickActionButton(
            icon: "character.bubble",
            title: L10n.text("Translate a Conversation"),
            subtitle: L10n.text("Two-way, out loud, with no internet")
        ) {
            showingTranslate = true
        }

        // The feature blind and low-vision users come for; it
        // was reachable only through the plus menu. Same
        // availability rule as that menu.
        #if !targetEnvironment(simulator)
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            QuickActionButton(
                icon: "eye",
                title: L10n.text("Describe Surroundings"),
                subtitle: L10n.text("Describes what the camera is pointed at right now")
            ) {
                showingSceneDescription = true
            }
        }
        #endif

        QuickActionButton(
            icon: "photo",
            title: L10n.text("Analyze an Image"),
            subtitle: L10n.text("Add a photo and ask about it")
        ) {
            showingPhotoPicker = true
        }

        QuickActionButton(
            icon: "doc.text",
            title: L10n.text("Read a Document"),
            subtitle: L10n.text("Add PDF or text files")
        ) {
            showingDocumentPicker = true
        }
    }

    // MARK: - Composer

    /// The panel the message is written in: what belongs to the message
    /// above the field, the tools menu before it, and one button after
    /// it, which is Send, Stop or voice.
    private var composerPanel: some View {
        ComposerPanel {
            composerAccessory
        } leading: {
            toolsMenu
        } field: {
            composerField
        } trailing: {
            trailingButton
        }
    }

    @ViewBuilder
    private var composerAccessory: some View {
        if viewModel.composer.editingMessageId != nil {
            EditingMessageBar {
                viewModel.cancelEditing()
            }
        }

        // Everything attached to the message being written.
        let attachments = viewModel.composerAttachments
        if !attachments.isEmpty || viewModel.composer.importsInFlight > 0 {
            ComposerAttachmentStrip(
                attachments: attachments,
                isImporting: viewModel.composer.importsInFlight > 0,
                onOpenImage: { previewPendingImage($0) },
                onRemove: { viewModel.removeAttachment($0) }
            )
        }

        // The next message is looked up online (the switch is in the
        // tools menu): said in words, with a way to change one's mind.
        if onlineLookupEnabled, viewModel.lookUpNextMessage {
            LookupChip {
                viewModel.lookUpNextMessage = false
            }
        }
    }

    /// Three groups, named: what to add to this message, what applies to
    /// it, and the other modes of the app. (In a menu that opens upwards
    /// the first item is the one nearest the button.)
    private var toolsMenu: some View {
        Menu {
            Section("Attach") {
                Button {
                    showingPhotoPicker = true
                } label: {
                    Label("Photo Library", systemImage: "photo.on.rectangle")
                }

                Button {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        showingCamera = true
                    } else {
                        showingCameraUnavailableAlert = true
                    }
                } label: {
                    Label("Take Photo", systemImage: "camera")
                }

                // "Choose File", not "Document": beside "Scan Document"
                // that read as the same thing twice.
                Button {
                    showingDocumentPicker = true
                } label: {
                    Label("Choose File", systemImage: "doc")
                }

                if DocumentScannerView.isAvailable {
                    Button {
                        showingScanner = true
                    } label: {
                        Label("Scan Document", systemImage: "doc.viewfinder")
                    }
                }

                // A screenshot copied in Safari or Messages, without a
                // detour through Photos. `hasImages` does not read the
                // pasteboard, so the system paste notice appears only on
                // tap, where it is expected.
                // Several screenshots copied in Photos, or a PDF
                // copied in Files, come along too.
                if ChatViewModel.clipboardHasAttachments {
                    Button {
                        Task { await viewModel.pasteAttachments() }
                    } label: {
                        if UIPasteboard.general.hasImages, UIPasteboard.general.numberOfItems <= 1 {
                            Label("Paste Image", systemImage: "doc.on.clipboard")
                        } else {
                            Label("Paste Attachments", systemImage: "doc.on.clipboard")
                        }
                    }
                }
            }

            // Only with the online lookup switched on in Settings: look
            // this one message up on Wikipedia. Off again after Send.
            if onlineLookupEnabled {
                Section("For This Message") {
                    Toggle(isOn: $viewModel.lookUpNextMessage) {
                        Label("Look Up Online", systemImage: "globe")
                    }
                }
            }

            Section("Open") {
                // The app's best-known mode, findable by its name and not
                // only as the waveform that goes when a letter is typed.
                Button {
                    isInputFocused = false
                    voiceModeListensOnOpen = false
                    showingVoiceMode = true
                } label: {
                    Label("Voice Conversation", systemImage: "waveform")
                }

                Button {
                    showingTranslate = true
                } label: {
                    Label("Translate", systemImage: "character.bubble")
                }

                Button {
                    showingRecorder = true
                } label: {
                    Label("Record", systemImage: "waveform.badge.mic")
                }

                #if !targetEnvironment(simulator)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showingLiveCamera = true
                    } label: {
                        Label("Live Camera", systemImage: "camera.viewfinder")
                    }

                    Button {
                        showingSceneDescription = true
                    } label: {
                        Label("Describe Surroundings", systemImage: "eye")
                    }
                }
                #endif
            }
        } label: {
            DSIconGlyph("plus")
        }
        // An edit keeps the attachments of the message it edits.
        .disabled(attachmentsMenuDisabled)
        // Not "Add photo or document": this menu is where voice,
        // live camera, Describe Surroundings, translate, record and
        // scan live. A blind user looking for Describe Surroundings
        // has to be able to find it from its name.
        .accessibilityLabel(Text("Tools and attachments"))
        .accessibilityHint(Text("Photos, documents, scanning, live camera, describe surroundings, translate and record"))
    }

    private var composerField: some View {
        TextField(
            composerPlaceholder,
            text: $viewModel.inputText,
            axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(DS.TextRole.body.font)
        .foregroundStyle(DS.Palette.textPrimary)
        // Two lines when the window is short: a five-line composer
        // over the keyboard on a landscape phone leaves no room to
        // read the answer being typed about.
        .lineLimit(verticalSizeClass == .compact ? 1...2 : 1...5)
        .focused($isInputFocused)
        // On a Mac, Return sends, as in Messages; Shift-Return or
        // Option-Return makes a new line. Judged from the text
        // rather than the key alone, so Return that only confirms
        // a Japanese or Chinese input candidate, which adds no
        // line, never sends half a sentence. (The field keeps
        // Return to itself, so the modifier is read from the
        // keyboard.)
        .onChange(of: viewModel.inputText) { old, new in
            guard DeviceCapability.isMac, !Self.newLineModifierHeld,
                  let typed = Self.singleInsertedNewline(from: old, to: new) else { return }
            viewModel.inputText = typed
            if canSend { Task { await viewModel.sendFromComposer() } }
        }
    }

    @ViewBuilder
    private var trailingButton: some View {
        if viewModel.isGenerating {
            // Stop button while generating
            Button {
                viewModel.stopGeneration()
            } label: {
                Image(systemName: "stop.fill")
            }
            .buttonStyle(.dsIcon(.danger))
            .keyboardShortcut(.escape, modifiers: [])
            .accessibilityLabel(Text("Stop generating"))
        } else if canSend {
            Button {
                // Focus is left alone: the next message usually
                // follows the answer, as in Messages. A drag on the
                // transcript puts the keyboard away.
                Task { await viewModel.sendFromComposer() }
            } label: {
                Image(systemName: "arrow.up")
            }
            .buttonStyle(.dsIcon(.filled))
            // Return inserts a newline in a multi-line field, so a
            // hardware keyboard had no way to send at all.
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel(viewModel.composer.editingMessageId == nil
                ? Text("Send message") : Text("Send edited message"))
        } else {
            // Empty composer: offer hands-free voice conversation.
            Button {
                isInputFocused = false
                voiceModeListensOnOpen = false
                showingVoiceMode = true
            } label: {
                Image(systemName: "waveform")
            }
            .buttonStyle(.dsIcon(.soft))
            .accessibilityLabel(Text("Start a voice conversation"))
        }
    }

    /// Says what Send will do with what is attached.
    private var composerPlaceholder: String {
        if viewModel.composer.editingMessageId != nil { return L10n.text("Edit your message...") }
        if viewModel.composerAttachments.count > 1 { return L10n.text("Ask about these attachments...") }
        if viewModel.pendingImage != nil { return L10n.text("Ask about this image...") }
        if viewModel.pendingDocumentName != nil { return L10n.text("Ask about this document...") }
        if onlineLookupEnabled, viewModel.lookUpNextMessage { return L10n.text("Ask, and look it up online...") }
        return L10n.text("Message...")
    }

    private var attachmentsMenuDisabled: Bool {
        viewModel.isGenerating || viewModel.composer.editingMessageId != nil
    }

    /// Shift or Option held on the hardware keyboard right now.
    static var newLineModifierHeld: Bool {
        guard let input = GCKeyboard.coalesced?.keyboardInput else { return false }
        let keys: [GCKeyCode] = [.leftShift, .rightShift, .leftAlt, .rightAlt]
        return keys.contains { input.button(forKeyCode: $0)?.isPressed == true }
    }

    /// `old` when `new` is `old` with one line break typed into it, else nil.
    nonisolated static func singleInsertedNewline(from old: String, to new: String) -> String? {
        guard new.count == old.count + 1 else { return nil }
        let oldChars: [Character] = Array(old)
        let newChars: [Character] = Array(new)
        var index = 0
        while index < oldChars.count, oldChars[index] == newChars[index] { index += 1 }
        let newline: Character = "\n"
        guard newChars[index] == newline else { return nil }
        let after: [Character] = Array(newChars[(index + 1)...])
        let rest: [Character] = Array(oldChars[index...])
        return after == rest ? old : nil
    }

    private var canSend: Bool { viewModel.composerCanSend }
}

#Preview {
    let appState = AppState()
    return ChatView(viewModel: appState.chatViewModel)
        .environmentObject(appState)
}
