//
//  ProjectView.swift
//  AIGoodbye
//
//  A project's own screen. A project is a folder of chats that also tells
//  the AI something: instructions every chat in it follows, notes that are
//  true only here, files every chat can consult, and a persona.
//
//  The screen has one job besides editing those: that the owner believes
//  they are used. So it says at the top what the AI is given, in plain
//  words, and at the bottom it shows the text itself
//  (`ProjectPromptPreviewView`).
//
//  One column on a phone. Where there is room (an iPad, an iPhone Duo held
//  open) two: the project and its chats on the left, what the AI reads on
//  the right. The sections are the same views in both.
//
//  The sections are in `ProjectView+Sections.swift`.
//

import SwiftUI
import Combine
import VisionKit

struct ProjectView: View {
    let folderId: UUID

    @EnvironmentObject var appState: AppState
    @ObservedObject var projects = ProjectStore.shared
    @ObservedObject var memory = MemoryStore.shared
    @ObservedObject var personas = PersonaStore.shared
    @Environment(\.dismiss) var dismiss
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var dynamicTypeSize

    /// Shown in the title. Kept here, not read from the folder: see
    /// `ProjectRef`.
    @State var name: String
    @State var width: CGFloat = 0

    // Notes
    @State var newFact = ""
    @State var editingFact: MemoryFact?
    @State var notice: MemoryNotice?
    @State var showsAllFacts = false

    // Files
    @State var showingPicker = false
    @State var showingScanner = false
    @State var isImporting = false
    @State var scanProgress: Double = 0
    @State var documentToRemove: ProjectDocument?

    // Chats
    @State var showsAllChats = false
    @State var chatToRename: Conversation?
    @State var renameChatText = ""
    @State var showRenameChat = false
    @State var chatToDelete: Conversation?

    // The project itself
    @State var showsPreview = false
    @State var showRenameProject = false
    @State var showDeleteProject = false
    /// Something went wrong, or an import left something out: one alert.
    @State var message: String?

    /// Icon column width, scaled with Dynamic Type.
    @ScaledMetric(relativeTo: .body) var iconWidth: CGFloat = 24

    init(project: ProjectRef) {
        folderId = project.id
        _name = State(initialValue: project.name)
    }

    // MARK: - What is shown

    var settings: ProjectSettings {
        projects.settings(for: folderId)
    }

    var facts: [MemoryFact] {
        MemoryList.ordered(memory.facts(inProject: folderId))
    }

    var status: ProjectStatus {
        ProjectStatus(settings: settings, facts: facts)
    }

    var chats: [Conversation] {
        appState.conversationManager.conversations.filter { $0.folderId == folderId }
    }

    /// Narrowest sheet that is split in two. An iPad's page sheet and the
    /// inner display of an iPhone Duo are wider; a phone and an iPad's
    /// narrow Slide Over window are not.
    nonisolated static let twoPaneMinimumWidth: CGFloat = 640

    nonisolated static func usesTwoPanes(sizeClass: UserInterfaceSizeClass?, width: CGFloat) -> Bool {
        sizeClass == .regular && width >= twoPaneMinimumWidth
    }

    /// The left column: about two fifths, within reason.
    nonisolated static func sideColumnWidth(for width: CGFloat) -> CGFloat {
        min(380, max(280, width * 0.4))
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Group {
                if Self.usesTwoPanes(sizeClass: horizontalSizeClass, width: width) {
                    HStack(spacing: 0) {
                        List {
                            overviewSection
                            chatsSection(limit: nil)
                            manageSection
                        }
                        .frame(width: Self.sideColumnWidth(for: width))

                        Rectangle()
                            .fill(Color(.separator))
                            .frame(width: 1)
                            .ignoresSafeArea()

                        List {
                            instructionsSection
                            memorySection
                            filesSection
                            personaSection
                            previewSection
                        }
                    }
                } else {
                    List {
                        overviewSection
                        chatsSection(limit: 3)
                        instructionsSection
                        memorySection
                        filesSection
                        personaSection
                        previewSection
                        manageSection
                    }
                }
            }
            // A note typed, the keyboard covers half the page: scrolling on
            // puts it away.
            .scrollDismissesKeyboard(.immediately)
            // On a Mac, a document dragged onto the project is added to
            // its files (no effect on iOS).
            .macFileDrop(accepting: [.document], isEnabled: !isImporting && status.canAddDocument) { url, _ in
                await importFile(url, securityScoped: false)
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                MemoryNoticeBar(notice: $notice) { restored in
                    memory.restore(restored)
                }
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Room for two columns on an iPad; a phone's sheet is unchanged.
        .presentationSizing(.page)
        .onChange(of: appState.conversationManager.folders.map(\.id)) { _, ids in
            // Deleted from somewhere else while this sheet is up.
            if !ids.contains(folderId) { dismiss() }
        }
        .sheet(item: $editingFact) { fact in
            MemoryFactEditor(fact: fact) { draft in
                memory.apply(draft, to: fact)
            } onDelete: {
                delete(fact)
            }
        }
        .sheet(isPresented: $showingPicker) {
            DocumentPickerView { urls in
                showingPicker = false
                guard let url = urls.first else { return }
                Task { await importFile(url, securityScoped: true) }
            }
        }
        .fullScreenCover(isPresented: $showingScanner) {
            DocumentScannerView(
                onFinish: { scan in
                    showingScanner = false
                    Task { await importScan(scan) }
                },
                onCancel: { showingScanner = false },
                onFail: { error in
                    showingScanner = false
                    message = DocumentScannerView.failureMessage(for: error)
                }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showRenameChat, onDismiss: {
            renameChatText = ""
            chatToRename = nil
        }) {
            TextEntrySheet(
                title: "Rename Chat",
                message: "Enter a new name for this chat",
                placeholder: "Chat name",
                actionTitle: "Rename",
                initialText: renameChatText
            ) { newName in
                if let chat = chatToRename {
                    appState.conversationManager.renameConversation(chat, to: newName)
                }
            }
        }
        .sheet(isPresented: $showRenameProject) {
            TextEntrySheet(
                title: "Rename Project",
                message: "Enter a new name for this project",
                placeholder: "Project name",
                actionTitle: "Rename",
                initialText: name
            ) { newName in
                renameProject(to: newName)
            }
        }
        .alert("Delete Conversation?", isPresented: Binding(
            get: { chatToDelete != nil }, set: { if !$0 { chatToDelete = nil } }
        )) {
            Button("Cancel", role: .cancel) { chatToDelete = nil }
            Button("Delete", role: .destructive) {
                if let chat = chatToDelete {
                    ProjectActions.deleteChat(chat, appState: appState)
                }
                chatToDelete = nil
            }
        } message: {
            Text("This conversation will be permanently deleted.")
        }
        // Titled with the project's name: what is said is about a file, the
        // scanner or the instructions, and all of them are this project's.
        .alert(name, isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: - Actions

    // Nothing here tells the engine that what the model reads has changed
    // (new instructions, a note, a file, another persona). The chat finds
    // out by itself with the next message: the session's key holds the
    // system prompt's signature, and a note or a file the session was
    // given that is gone restarts it too (`ChatViewModel.SessionMaterial`).
    // Resetting from here as well only cost an open chat its session for
    // changes that never reach its prompt.

    func startChat() {
        let chat = ProjectActions.blankChat(in: folderId, manager: appState.conversationManager)
        open(chat)
    }

    func open(_ chat: Conversation) {
        ProjectActions.open(chat, appState: appState)
        dismiss()
    }

    func renameProject(to newName: String) {
        guard let folder = appState.conversationManager.folders.first(where: { $0.id == folderId }) else { return }
        appState.conversationManager.renameFolder(folder, to: newName)
        appState.objectWillChange.send()
        name = newName
    }

    func deleteProject(withChats: Bool) {
        ProjectActions.deleteProject(folderId, withChats: withChats, appState: appState)
        dismiss()
    }

    // MARK: Notes

    func addFact() {
        let outcome = projects.remember(newFact, in: folderId)
        guard outcome != .rejected else { return }
        newFact = ""
        notice = MemoryNotice.saved(outcome)
    }

    func delete(_ fact: MemoryFact) {
        memory.delete(fact)
        notice = .deleted([fact])
    }

    func togglePin(_ fact: MemoryFact) {
        memory.setPinned(!fact.isPinned, for: fact)
    }

    // MARK: Files

    func addFile() {
        #if DEBUG
        if ProjectTestFile.isEnabled, let url = ProjectTestFile.make() {
            Task { await importFile(url, securityScoped: false) }
            return
        }
        #endif
        showingPicker = true
    }

    func importFile(_ url: URL, securityScoped: Bool) async {
        isImporting = true
        defer { isImporting = false }
        let chat = appState.chatViewModel
        let report = await ProjectFileImporter.importFile(
            at: url, into: folderId, securityScoped: securityScoped
        ) { try await chat.extractTextFromPDF($0) }
        finish(report)
    }

    func importScan(_ scan: VNDocumentCameraScan) async {
        isImporting = true
        scanProgress = 0
        defer {
            isImporting = false
            scanProgress = 0
        }
        let report = await ProjectFileImporter.importScan(
            scan, into: folderId, appLanguage: appState.settings.appLanguage
        ) { scanProgress = $0 }
        finish(report)
    }

    private func finish(_ report: ProjectFileImporter.Report) {
        if let text = report.error ?? report.notice { message = text }
    }

    func remove(_ document: ProjectDocument) {
        do {
            try projects.removeDocument(document.id, from: folderId)
        } catch {
            message = error.localizedDescription
        }
    }
}
