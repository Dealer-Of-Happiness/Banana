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
    @State private var showingModelPicker = false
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
    /// composer has a globe.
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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

    /// The consent copy has four bullets App Review and privacy-minded users
    /// actually read. At accessibility sizes, and on a landscape phone, the
    /// medium detent showed two lines and hid the rest with no scroll hint.
    /// Larger text too: on an iPhone SE at the largest standard size the
    /// last sentence sat under the Download button.
    private var consentDetents: Set<PresentationDetent> {
        dynamicTypeSize > .large || verticalSizeClass == .compact
            ? [.large]
            : [.medium, .large]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // A chat inside a project says so, and opens the project.
                ProjectChatChip(folderId: appState.currentConversation?.folderId)
                // A private chat says so for as long as it is one.
                if appState.isInPrivateChat {
                    PrivateChatHeader { viewModel.keepPrivateChat() }
                }
                if viewModel.messages.isEmpty && viewModel.streamingText == nil {
                    emptyStateView
                } else {
                    messagesScrollView
                }

                // Inline error banner with Retry
                if let error = viewModel.errorBanner {
                    errorBanner(error)
                }

                // The strips between the transcript and the composer come
                // and go without animation: each changes the transcript's
                // height, and the transcript does not animate (see the
                // `transaction` on its scroll view).

                // Confirmation that something was saved to private memory.
                if let notice = viewModel.memoryNotice {
                    HStack(spacing: 10) {
                        Image(systemName: "brain.head.profile")
                            .foregroundStyle(.blue)
                        Text(notice)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button {
                            viewModel.memoryNotice = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(Text("Dismiss"))
                    }
                    .padding(.horizontal, 10)
                    .background(Color.blue.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal)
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

                // Storage failure warning: conversations aren't being saved.
                if let storageError = appState.conversationManager.storageError {
                    HStack(spacing: 10) {
                        Image(systemName: "externaldrive.badge.exclamationmark")
                            .foregroundStyle(.red)
                        Text(storageError)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal)
                }

                Divider()

                // Engine status chip (download progress, preparing, etc.)
                engineStatusChip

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

                if viewModel.isRecognizingText {
                    HStack(spacing: 8) {
                        if viewModel.scanProgress > 0 {
                            ProgressView(value: viewModel.scanProgress)
                                .frame(width: 90)
                        } else {
                            ProgressView()
                        }
                        Text("Reading the text on this device...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }

                inputArea
            }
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
            .toolbar { toolbarContent }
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
            .sheet(isPresented: $showingTranslate, onDismiss: maybeRequestReviewAfterFeature) {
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
                SourceSheet(shown: source)
            }
            .sheet(item: $shownWebPage) { url in
                SafariView(url: url)
                    .ignoresSafeArea()
            }
            // Quick Look (QLPreviewController, presented by the system):
            // zoom, share and markup come with it, and a photographed form
            // or label is read full size.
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
                .presentationDetents(consentDetents)
            }
            .alert("Camera Unavailable", isPresented: $showingCameraUnavailableAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Camera is not available on this device. Please use Photo Library instead.")
            }
            .alert("Couldn't Add Attachment", isPresented: $viewModel.showingImportError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.importErrorMessage)
            }
            // Separate from the error alert above: the scan succeeded, it
            // just didn't include everything, and "Couldn't Add Attachment"
            // over a document that was added reads as a failure.
            .alert(
                "Scan finished",
                isPresented: Binding(
                    get: { viewModel.scanNotice != nil },
                    set: { if !$0 { viewModel.scanNotice = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.scanNotice ?? "")
            }
            .sheet(item: $shownMeter) { shown in
                ContextMeterSheet(meter: shown.meter, isSummarized: shown.isSummarized)
            }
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
                Text(appState.conversationManager.lastIssue?.message ?? "")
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
                Text("All messages in this conversation will be deleted. This can't be undone.")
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
        let model = appState.engine.selectedModel.name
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
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Conversations", systemImage: "line.3.horizontal") {
                appState.toggleSideMenu(twoPane: listStyle == .sidebar)
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .accessibilityLabel(Text("Conversations menu"))
        }

        if #available(iOS 27, *) {
            // Kept out of the overflow menu: switching models is the one
            // thing people do from this bar. (When the bar is too narrow
            // for the title the system hides the title rather than fold
            // items away, so priority is not what keeps the title on
            // screen; `MainView` leaves the chat wide enough instead.)
            ToolbarItem(placement: .primaryAction) {
                Button("Choose Model", systemImage: "cpu") {
                    showingModelPicker = true
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
            .visibilityPriority(.high)

            // The system's own overflow menu, so people find everything in
            // one place when space is tight, rather than an app-specific
            // ellipsis beside the system's.
            ToolbarOverflowMenu {
                chatMenuItems(includeModelPicker: false)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Chat Options", systemImage: "ellipsis.circle") {
                    chatMenuItems(includeModelPicker: true)
                }
                .accessibilityLabel(Text("Chat options"))
            }
        }
    }

    /// Hardware-keyboard shortcuts for commands that otherwise sit inside a
    /// menu. On iPadOS a shortcut on a button in a closed `Menu` does not
    /// fire, so these are zero-size buttons that are always in the view
    /// tree; their titles are what the Command-key overlay lists. (Send,
    /// Stop, Conversations and the iOS 27 Choose Model button carry theirs.)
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

            if #available(iOS 27, *) {
                EmptyView()
            } else {
                Button("Choose Model") {
                    showingModelPicker = true
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .accessibilityHidden(true)
            }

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

    /// One list for both overflow menus (iOS 27's system menu and the
    /// pre-27 ellipsis), so they can never drift apart.
    @ViewBuilder
    private func chatMenuItems(includeModelPicker: Bool) -> some View {
        // Keyboard shortcuts for these two live in `keyboardShortcutButtons`:
        // inside a closed menu they never fire.
        Button("Regenerate", systemImage: "arrow.clockwise") {
            viewModel.regenerateLastResponse()
        }
        .disabled(viewModel.isGenerating)

        if includeModelPicker {
            Button("Choose Model", systemImage: "cpu") {
                showingModelPicker = true
            }
        }

        // A submenu with checkmarks: the persona applies to every answer,
        // and it used to be visible only three taps deep in Settings.
        Menu("Persona", systemImage: "person.crop.circle") {
            Picker("Persona", selection: personaSelection) {
                ForEach(personaStore.all) { persona in
                    Label(persona.name, systemImage: persona.symbol)
                        .tag(Optional(persona.id))
                }
            }
            .pickerStyle(.inline)
        }

        Button("Rename", systemImage: "pencil") {
            renameRequest = SelectableText(text: appState.currentConversation?.displayTitle ?? "")
        }
        .disabled(appState.currentConversation == nil || appState.isInPrivateChat)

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

        // How much of the model's window this chat fills.
        Button("Context", systemImage: "gauge.with.needle") {
            shownMeter = ShownContextMeter(
                meter: viewModel.contextMeter(), isSummarized: viewModel.summaryMarkerMessageId != nil)
        }

        Divider()

        Button("Export as Markdown", systemImage: "doc.text") {
            guard let conversation = appState.currentConversation else { return }
            if let url = ConversationExporter.markdownFile(for: conversation) {
                exportURL = url
            } else {
                exportFailed = true
            }
        }
        .disabled(viewModel.messages.isEmpty)

        Button("Export as PDF", systemImage: "doc.richtext") {
            guard let conversation = appState.currentConversation else { return }
            if let url = ConversationExporter.pdfFile(for: conversation) {
                exportURL = url
            } else {
                exportFailed = true
            }
        }
        .disabled(viewModel.messages.isEmpty)

        // For the "paste it into Notes" case, where a file is one step too many.
        Button("Copy Conversation", systemImage: "doc.on.doc") {
            guard let conversation = appState.currentConversation else { return }
            UIPasteboard.general.string = ConversationExporter.markdown(for: conversation)
            viewModel.confirmCopy()
        }
        .disabled(viewModel.messages.isEmpty)

        Divider()

        Button("Clear Chat", systemImage: "trash", role: .destructive) {
            showingClearConfirmation = true
        }
    }

    // MARK: - Messages Scroll View

    /// Follows the newest message: to the bottom edge of the transcript,
    /// after the update that asked for it, once, and not animated.
    ///
    /// Behind this function and the plain `VStack` of the transcript is
    /// one hang, in which the main thread never leaves a single SwiftUI
    /// update: sampled in the Simulator, `ViewGraphRootValueUpdater.render`
    /// with `GraphHost.flushTransactions`, `LazySubviewPlacements` and
    /// `ScrollActionDispatcher` by turns, for good.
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
    /// Tried first, and not what cured it (the test still hung with all
    /// of them in place): no animation anywhere near the transcript, the
    /// typing dots without their repeating animation, this scroll made
    /// after the update instead of inside it, the scroll going to the
    /// bottom edge (`ScrollPosition`) instead of to a row, no
    /// `defaultScrollAnchor`. They are kept where they are simpler or
    /// kinder anyway (a notice that does not animate the transcript's
    /// height, one scroll per update); the anchor is back.
    ///
    /// So: no lazy stack in the transcript. A long chat is windowed
    /// instead (`transcriptWindow`).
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
            VStack(spacing: 16) {
                let lastMessageId = viewModel.messages.last?.id
                // Which messages have other versions: asked once for
                // the whole transcript, not once per row.
                let versions = viewModel.versionPositions()
                let projectInstructions = currentProjectInstructions
                // A long chat shows its newest messages and a way to the
                // ones before: every row on screen is built, and several
                // hundred at once would be a slow way to open a chat.
                if viewModel.messages.count > transcriptWindow {
                    Button {
                        transcriptWindow += Self.transcriptPage
                    } label: {
                        Label("Show earlier messages", systemImage: "chevron.up")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("show-earlier-messages")
                }
                ForEach(viewModel.messages.suffix(transcriptWindow), id: \.id) { message in
                    messageRow(
                        message,
                        // Only an answer that ends the chat: with an
                        // unanswered question after it, the new answer
                        // would land under the wrong question.
                        canRegenerate: message.role == .assistant && !viewModel.isGenerating
                            && message.id == lastMessageId,
                        version: versions[message.id],
                        projectInstructions: projectInstructions
                    )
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
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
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
        // A firm edge under the title bar. With the soft default, an
        // answer scrolled under the bar stayed readable through it, so
        // at large text sizes the chat name, the model and even the
        // status bar clock sat on top of the answer's lines (an iPhone
        // SE with Larger Text, reported by a tester).
        .scrollEdgeEffectStyle(.hard, for: .top)
        // Scrolling up while an answer streams used to be impossible:
        // every token yanked the view back down. Follow the answer only
        // while the user is still at the bottom.
        //
        // Unpin only on a deliberate upward drag. Deriving it from
        // position alone unlatches on any large layout jump - a code
        // block or table appearing - and the answer stops following for
        // no reason the user can see.
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    // Only when there is somewhere to scroll: a
                    // rubber-band pull on a short chat unpinned with
                    // no way back until content grew.
                    if value.translation.height > 0, scrollFacts.isScrollable { isPinnedToBottom = false }
                }
        )
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentSize.height > geometry.containerSize.height
        } action: { _, scrollable in
            // Not view state: see `scrollFacts`.
            scrollFacts.isScrollable = scrollable
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            let bottom = geometry.contentOffset.y + geometry.containerSize.height
            return bottom >= geometry.contentSize.height - 120
        } action: { _, atBottom in
            // Re-pin as soon as the user comes back to the bottom.
            // Only when that is a change, and after the layout pass
            // that reported it: view state written inside the pass
            // starts another one.
            guard atBottom, !isPinnedToBottom else { return }
            DispatchQueue.main.async { isPinnedToBottom = true }
        }
        // Open at the newest message. The count-based scroll below never
        // fired on a cold launch or when coming back from an empty New
        // Chat: the scroll view was created in the same update the
        // messages arrived, so there was no change to observe.
        .defaultScrollAnchor(demoOpensAtTop ? .top : .bottom)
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
            if newValue != nil, isPinnedToBottom {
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
        .overlay(alignment: .bottomTrailing) {
            if !isPinnedToBottom, viewModel.isGenerating {
                Button {
                    isPinnedToBottom = true
                    scrollToEnd()
                } label: {
                    Label("Jump to latest", systemImage: "arrow.down")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(.ultraThinMaterial))
                }
                .padding(.trailing, 14)
                .padding(.bottom, 8)
            }
        }
    }

    // MARK: - One message

    /// A message with everything that belongs to it in the transcript:
    /// the summary marker above it, the bubble with its menu, the
    /// versions of an edited message or a regenerated answer, an offer to
    /// remember, and what the answer rests on.
    @ViewBuilder
    private func messageRow(
        _ message: Message,
        canRegenerate: Bool,
        version: VersionPosition?,
        projectInstructions: String?
    ) -> some View {
        let isUser = message.role == .user
        let pictures = attachedPictures(of: message)
        let documents = MessageBubble.documents(of: message).filter(\.hasFileId)
        let canEdit = viewModel.canEdit(message)

        VStack(spacing: 6) {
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
            }

            // "Remember: ...? Save / Not now" under a message that says
            // something worth remembering.
            if isUser, let offers = viewModel.memorySuggestions[message.id] {
                ForEach(offers) { offer in
                    MemorySuggestionRow(
                        suggestion: offer,
                        onSave: { viewModel.acceptSuggestion(offer, for: message.id) },
                        onDismiss: { viewModel.dismissSuggestion(offer, for: message.id) }
                    )
                }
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

    // MARK: - Engine status chip

    @ViewBuilder
    private var engineStatusChip: some View {
        if let paused = viewModel.pausedDownload, !appState.engine.mlx.isDownloading {
            pausedDownloadChip(paused)
        } else {
            activeEngineStatusChip
        }
    }

    /// A download paused from the chip. The partial files are kept, so
    /// Resume continues rather than starting over.
    private func pausedDownloadChip(_ model: AIModel) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.text("\(model.name) · \(L10n.text("Paused"))"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button {
                viewModel.resumeDownload()
            } label: {
                Label("Resume", systemImage: "play.circle")
                    .font(.caption.weight(.medium))
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGray6))
    }

    @ViewBuilder
    private var activeEngineStatusChip: some View {
        switch appState.engine.status {
        case .downloading(let progress):
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    // Three steady lines: the model's name (it does not change
                    // while the bytes tick), the bar, and the figures on one
                    // line that shrinks rather than wraps. Name, bar and
                    // figures used to share one line; with large text the
                    // figures re-wrapped on every update and the whole chip
                    // jumped up and down for the length of the download.
                    Text(L10n.text("Downloading \(loadingModelName)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    ProgressView(value: progress)
                    Text(downloadDetailText(progress: progress))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    // Orange on the icon only: orange caption text on gray is
                    // about 2:1, unreadable for the people who most need it.
                    if appState.engine.mlx.isWaitingForWiFi {
                        // Parked, not stalled: the Wi-Fi-only setting is doing
                        // its job on cellular, and the system waits silently.
                        Label {
                            Text("Waiting for Wi-Fi. Connect to Wi-Fi, or turn off \"Download over Wi-Fi only\" in Settings.")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "wifi.slash")
                                .foregroundStyle(.orange)
                        }
                        .font(.caption2)
                    } else if appState.engine.mlx.isDownloadStalled {
                        Label {
                            Text("Download stalled. Check your internet connection.")
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        .font(.caption2)
                    }
                }
                .frame(maxWidth: .infinity)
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
                    Image(systemName: "pause.circle")
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text("Pause"))
            }
            .padding(.horizontal)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGray6))
        case .preparing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Preparing \(loadingModelName)...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGray6))
        case .needsSetup:
            // This state was computed and never rendered, so on a device
            // without Apple Intelligence the app looked completely ready and
            // only demanded a 1.8 GB download after the user's first message.
            Button {
                showingSetup = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.blue)
                    Text("Set up your AI model to start chatting")
                        .font(.caption.weight(.medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.blue.opacity(0.1))
            }
            .buttonStyle(.plain)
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
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 6) {
                Text(error.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)

                if error.canRetry {
                    Button {
                        viewModel.retryLastRequest()
                    } label: {
                        Text("Try Again")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                }

                // The model did not fit in memory: the way on is the
                // next smaller one, one tap away, not a trip to the
                // model list to guess which that is.
                if let smaller = viewModel.smallerModelOffer {
                    Button {
                        viewModel.useSmallerModel(smaller)
                    } label: {
                        Label("Use \(smaller.name) instead", systemImage: "arrow.down.right.circle")
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            // The model's name is the point: it wraps
                            // rather than end in "Use Q...".
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("use-smaller-model")
                }
            }
            // With large text and a second notice the bottom of the screen
            // runs out of room. The transcript gives way then, not this
            // column: squeezed, its two buttons were drawn over each other.
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)

            Spacer()

            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("Dismiss error"))
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .padding(.bottom, 4)
        // As for the notices under it (`ComposerNotice`): larger with
        // the text up to a point, so the chat stays on screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    // MARK: - Empty State View

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 24) {
                // A landscape phone has about 350 pt to work with; the
                // generous top space of the portrait layout would push the
                // quick actions out of view.
                Spacer(minLength: verticalSizeClass == .compact ? 12 : 60)

                ZStack {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.blue, .purple],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    Image(systemName: "eye.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.white, .blue)
                        .offset(x: 35, y: -25)
                }
                .accessibilityHidden(true)

                Text("Start a Conversation")
                    .font(.title2.bold())

                Text("Ask questions, analyze images, or discuss documents. Everything stays on your device.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                // The smallest models answer with the same confidence whether
                // they are right or not (a tester was told the German flag is
                // white, red and green). Say so where a chat begins, not in a
                // terms screen nobody reads.
                if appState.engine.selectedModel.prefersCompactPrompt {
                    Label {
                        Text("Small models like \(appState.engine.selectedModel.name) often get facts wrong. Check anything important.")
                    } icon: {
                        Image(systemName: "info.circle")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal)
                    .accessibilityElement(children: .combine)
                }

                // These are the app's actual capabilities, not just
                // "attach something". Nine features had been living behind a
                // "+" button labelled "Add photo or document", where nobody
                // would ever find them.
                //
                // An adaptive grid: one column on a phone, two on a wide
                // window. On an iPhone Duo folded like a book, two columns
                // put the gutter on the hinge rather than every row across it.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                    QuickActionButton(
                        icon: "text.bubble.fill",
                        title: L10n.text("Just Chat"),
                        subtitle: L10n.text("Ask anything")
                    ) {
                        isInputFocused = true
                    }

                    QuickActionButton(
                        icon: "waveform",
                        title: L10n.text("Talk out loud"),
                        subtitle: L10n.text("A hands-free voice conversation")
                    ) {
                        voiceModeListensOnOpen = false
                        showingVoiceMode = true
                    }

                    QuickActionButton(
                        icon: "waveform.badge.mic",
                        title: L10n.text("Record a meeting"),
                        subtitle: L10n.text("Transcript, summary and action items")
                    ) {
                        showingRecorder = true
                    }

                    QuickActionButton(
                        icon: "character.bubble",
                        title: L10n.text("Translate a conversation"),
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
                        icon: "photo.fill",
                        title: L10n.text("Analyze an Image"),
                        subtitle: L10n.text("Add a photo and ask about it")
                    ) {
                        showingPhotoPicker = true
                    }

                    QuickActionButton(
                        icon: "doc.text.fill",
                        title: L10n.text("Read a Document"),
                        subtitle: L10n.text("Upload PDF or text files")
                    ) {
                        showingDocumentPicker = true
                    }
                }
                .padding(.top, 8)

                Spacer()
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        // As for the transcript: nothing readable under the title bar.
        .scrollEdgeEffectStyle(.hard, for: .top)
    }

    // MARK: - Input Area

    private var inputArea: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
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

                    Button {
                        showingDocumentPicker = true
                    } label: {
                        Label("Document", systemImage: "doc")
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

                    if DocumentScannerView.isAvailable {
                        Button {
                            showingScanner = true
                        } label: {
                            Label("Scan Document", systemImage: "doc.viewfinder")
                        }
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

                    Divider()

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
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title)
                        .foregroundStyle(attachmentsMenuDisabled ? .gray : .blue)
                        .frame(minWidth: 44, minHeight: 44)
                }
                // An edit keeps the attachments of the message it edits.
                .disabled(attachmentsMenuDisabled)
                // Not "Add photo or document": this menu is where voice,
                // live camera, Describe Surroundings, translate, record and
                // scan live. A blind user looking for Describe Surroundings
                // has to be able to find it from its name.
                .accessibilityLabel(Text("Tools and attachments"))
                .accessibilityHint(Text("Photos, documents, scanning, live camera, describe surroundings, translate and record"))

                // Only with the online lookup switched on in Settings: look
                // this one message up on Wikipedia. Off again after Send.
                if onlineLookupEnabled {
                    Button {
                        viewModel.lookUpNextMessage.toggle()
                    } label: {
                        Image(systemName: "globe")
                            .font(.title3)
                            .foregroundStyle(viewModel.lookUpNextMessage ? Color.white : Color.blue)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(viewModel.lookUpNextMessage ? Color.blue : Color.clear))
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(viewModel.isGenerating)
                    .accessibilityLabel(Text("Look up online"))
                    .accessibilityValue(viewModel.lookUpNextMessage ? Text("On") : Text("Off"))
                    .accessibilityHint(Text("Looks this message up on Wikipedia"))
                    .accessibilityAddTraits(viewModel.lookUpNextMessage ? .isSelected : [])
                }

                TextField(
                    composerPlaceholder,
                    text: $viewModel.inputText,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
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
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 20))

                if viewModel.isGenerating {
                    // Stop button while generating
                    Button {
                        viewModel.stopGeneration()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.title)
                            .foregroundStyle(.red)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                    .accessibilityLabel(Text("Stop generating"))
                } else if canSend {
                    Button {
                        // Focus is left alone: the next message usually
                        // follows the answer, as in Messages. A drag on the
                        // transcript puts the keyboard away.
                        Task { await viewModel.sendFromComposer() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title)
                            .foregroundStyle(.blue)
                            .frame(minWidth: 44, minHeight: 44)
                    }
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
                        Image(systemName: "waveform.circle.fill")
                            .font(.title)
                            .foregroundStyle(.blue)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(Text("Start a voice conversation"))
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            // Same reading width as the transcript, so the composer sits
            // under the bubbles rather than stretching across a wide display.
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(.bar)
    }

    /// Says what Send will do with what is attached.
    private var composerPlaceholder: String {
        if viewModel.composer.editingMessageId != nil { return L10n.text("Edit your message...") }
        if viewModel.composerAttachments.count > 1 { return L10n.text("Ask about these attachments...") }
        if viewModel.pendingImage != nil { return L10n.text("Ask about this image...") }
        if viewModel.pendingDocumentName != nil { return L10n.text("Ask about this document...") }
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
