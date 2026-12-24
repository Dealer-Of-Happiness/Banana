//
//  SideMenuView.swift
//  AIGoodbye
//
//  Side menu with projects and chat organization.
//
//  A project is a `Folder` in the store, and is called a folder in this
//  code wherever it is only that: a place chats are filed in. What makes it
//  a project (instructions, notes, files) is on its own screen, `ProjectView`.
//
//  The menu's job is to get back to a chat, so it is a list (design audit,
//  B-02): the name, a search field and New Chat stay at the top, projects
//  and the chats by date scroll, and one row at the bottom leads to
//  Recordings and Settings. Before, a block of five buttons and a Settings
//  card left the chats a third of the height.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import Combine

struct SideMenuView: View {
    /// True when shown beside the chat (regular width) rather than sliding
    /// over it. A sidebar has no close button and stays put after a choice.
    var isSidebar = false

    @EnvironmentObject var appState: AppState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dsAnimate) private var animate
    @ObservedObject private var recordingStore = RecordingStore.shared
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var showSearch = false
    @State private var showRecordings = false
    @State private var exportURL: URL?
    @State private var exportFailed = false
    @State private var targetedFolderId: UUID?
    @State private var showMoveToFolder = false
    @State private var conversationToMove: Conversation?
    /// The chat that goes into the project about to be named: "New
    /// Project..." in the Move to Project sheet.
    @State private var conversationForNewProject: Conversation?
    /// Set by "New Project..." in the Move to Project sheet; the name
    /// sheet opens once that sheet has gone.
    @State private var createsProjectAfterMove = false
    @State private var showDeleteConfirmation = false
    @State private var conversationToDelete: Conversation?
    @State private var projectToView: ProjectRef?
    /// The project just created, opened once its name sheet has gone: a
    /// sheet asked for while another is still leaving does not appear.
    @State private var createdProject: ProjectRef?
    @State private var showRenameFolderAlert = false
    @State private var renameFolderName = ""
    @State private var folderToRename: Folder?
    @State private var folderToDelete: Folder?
    @State private var showRenameChatAlert = false
    @State private var renameChatText = ""
    @State private var chatToRename: Conversation?
    /// More than `ProjectMenu.collapsedCount` projects are folded behind
    /// "Show All", so a long list of them cannot push the chats away.
    @State private var showsAllProjects = false
    /// Measured heights of the fixed parts; see `scrollsAsOne`.
    @State private var topChromeHeight: CGFloat = 0
    @State private var bottomChromeHeight: CGFloat = 0

    // Pre-compute folder chat counts once - O(n) instead of O(n * m).
    // Blank chats are not counted: they are not listed either.
    private var folderChatCounts: [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for conversation in appState.conversationManager.conversations {
            if let folderId = conversation.folderId, !ProjectActions.isBlank(conversation) {
                counts[folderId, default: 0] += 1
            }
        }
        return counts
    }

    /// How wide a chat's row is drawn when it is lifted above its menu:
    /// about the width it has in the drawer.
    private static let previewWidth: CGFloat = 300

    /// The projects listed before "Show All": the ones used most
    /// recently, in the menu's own order (see `ProjectMenu.visible`).
    private func recentFolders(of folders: [Folder]) -> [Folder] {
        guard folders.count > ProjectMenu.collapsedCount else { return folders }
        var lastChat: [UUID: Date] = [:]
        for conversation in appState.conversationManager.conversations {
            guard let folderId = conversation.folderId else { continue }
            lastChat[folderId] = max(lastChat[folderId] ?? .distantPast, conversation.updatedAt)
        }
        let visible = ProjectMenu.visible(folders.map {
            ProjectMenu.Entry(id: $0.id, createdAt: $0.createdAt, lastChatAt: lastChat[$0.id])
        })
        return folders.filter { visible.contains($0.id) }
    }

    /// Behind the list. A drawer is a plain screen. A sidebar sits beside
    /// the chat and has to be a surface of its own (design audit, B-27):
    /// `surface`, not the grouped background, which in Dark Mode is the
    /// same black as the chat next to it.
    private var menuBackground: Color {
        isSidebar ? DS.Palette.surface : DS.Palette.background
    }

    /// One of the drawer's full-height sheets is up, so nothing of the
    /// chat beside the drawer should show behind it. Never for a
    /// sidebar: there the chat is the screen's other half.
    private var coversChatStrip: Bool {
        !isSidebar && (appState.showSettings || showSearch || showRecordings || projectToView != nil)
    }

    /// More than the strip a drawer leaves of the chat (15% of a window
    /// narrower than 700 pt).
    private static let chatStripCover: CGFloat = 200

    /// Behind the search field, which is set into the list.
    private var fieldFill: Color {
        isSidebar ? DS.Palette.background : DS.Palette.surface
    }

    var body: some View {
        GeometryReader { proxy in
            if scrollsAsOne(height: proxy.size.height) {
                accessibilitySizeLayout
            } else {
                standardLayout
            }
        }
        // Under the status bar and the leading safe area too, so a landscape
        // phone doesn't show a bare strip beside the Dynamic Island.
        .background {
            menuBackground
                // While one of the drawer's full-height sheets is up
                // (Settings, Search, Recordings, a project), the
                // drawer's colour also covers the strip of the chat
                // beside it. A sheet leaves the top of the screen
                // behind it showing, and on an iPhone with a Home
                // button that was the drawer and, in the corner beside
                // the status bar, a darker piece of the dimmed chat
                // with half of its menu button: it read as a fault
                // (reported from an iPhone SE).
                .padding(.trailing, coversChatStrip ? -Self.chatStripCover : 0)
                .ignoresSafeArea()
        }
        // VoiceOver's two-finger scrub closes the drawer like the X does.
        .accessibilityAction(.escape) {
            if !isSidebar { appState.toggleSideMenu() }
        }
        .sheet(isPresented: $showNewFolderAlert, onDismiss: {
            newFolderName = ""
            conversationForNewProject = nil
            // Straight to the new project's screen: that is where it stops
            // being an empty folder.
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
                newFolderName = name
                createFolder()
            }
        }
        .sheet(isPresented: $appState.showSettings) {
            NavigationStack {
                SettingsView()
                    .environmentObject(appState)
            }
        }
        .sheet(isPresented: $showSearch) {
            ChatSearchView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showRecordings) {
            RecordingsView()
                .environmentObject(appState)
        }
        .sheet(item: $exportURL) { url in
            ShareSheet(items: [url])
        }
        .alert("Couldn't export this chat", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again.")
        }
        .sheet(isPresented: $showMoveToFolder, onDismiss: {
            // "New Project..." was chosen: the name sheet, now that this
            // one has gone (two sheets cannot change places at once).
            if createsProjectAfterMove {
                createsProjectAfterMove = false
                conversationForNewProject = conversationToMove
                showNewFolderAlert = true
            }
            conversationToMove = nil
        }) {
            MoveToFolderSheet(
                conversation: conversationToMove,
                folders: appState.conversationManager.folders,
                onMove: { folder in
                    if let conversation = conversationToMove {
                        move(conversation, to: folder)
                    }
                    showMoveToFolder = false
                },
                onNewProject: {
                    createsProjectAfterMove = true
                    showMoveToFolder = false
                },
                onCancel: {
                    showMoveToFolder = false
                }
            )
        }
        .alert("Delete Chat?", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) {
                conversationToDelete = nil
            }
            Button("Delete", role: .destructive) {
                if let conversation = conversationToDelete {
                    deleteConversation(conversation)
                }
                conversationToDelete = nil
            }
        } message: {
            Text("This chat will be permanently deleted.")
        }
        // Same pattern as the folder rename below.
        .sheet(isPresented: $showRenameChatAlert, onDismiss: {
            renameChatText = ""
            chatToRename = nil
        }) {
            TextEntrySheet(
                title: "Rename Chat",
                message: "Enter a new name for this chat",
                placeholder: "Chat name",
                actionTitle: "Rename",
                initialText: renameChatText
            ) { name in
                if let chat = chatToRename {
                    appState.conversationManager.renameConversation(chat, to: name)
                }
            }
        }
        .sheet(item: $projectToView) { project in
            ProjectView(project: project)
                .environmentObject(appState)
        }
        #if DEBUG
        .onAppear(perform: openForScreenshot)
        #endif
    }

    /// Open the rename alert for a chat. An untitled chat starts with an
    /// empty field rather than the localized "New Chat", which would
    /// otherwise be saved as a real name and stop the automatic title.
    private func beginRename(_ chat: Conversation) {
        chatToRename = chat
        renameChatText = chat.title == "New Chat" ? "" : chat.title
        showRenameChatAlert = true
    }

    private func deleteConversation(_ conversation: Conversation) {
        ProjectActions.deleteChat(conversation, appState: appState)
    }

    /// File a chat in a project, or in none.
    private func move(_ conversation: Conversation, to folder: Folder?) {
        appState.conversationManager.moveConversation(conversation, to: folder)
        appState.objectWillChange.send()
        // The chat now follows another project's instructions, or none.
        appState.engine.resetSessions()
    }

    /// Whether everything scrolls together instead of the standard layout.
    ///
    /// At accessibility sizes always. Otherwise when the fixed header,
    /// buttons and footer would leave the chats too little room: on an
    /// iPhone SE with Larger Text (or Display Zoom) they took about two
    /// thirds of the screen, and the chats were a strip one row high that
    /// was hard to hit. The fixed parts are measured, not guessed; they are
    /// the same views, the same height, in either layout.
    private func scrollsAsOne(height: CGFloat) -> Bool {
        if dynamicTypeSize.isAccessibilitySize { return true }
        let fixed = topChromeHeight + bottomChromeHeight
        guard fixed > 0, height > 0 else { return false }
        // About four rows of chats (folders share the region), and never
        // less than about half the drawer.
        return height - fixed < max(300, height * 0.45)
    }

    /// The name, the search field and New Chat.
    private var topChrome: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            header
            searchField
            newChatRow
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.s)
        .padding(.bottom, DS.Space.m)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topChromeHeight = $0 }
    }

    /// Recordings and Settings.
    private var bottomChrome: some View {
        footer
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomChromeHeight = $0 }
    }

    private var hairline: some View {
        Rectangle()
            .fill(DS.Palette.separator)
            .frame(height: 1 / UITraitCollection.current.displayScale)
            .accessibilityHidden(true)
    }

    /// The name, search and New Chat fixed, projects and chats scrolling,
    /// Recordings and Settings pinned at the bottom.
    private var standardLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            topChrome

            hairline

            // One scroll region for folders + chats, so many folders can
            // never push the chats or the footer off-screen.
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    foldersSection
                    recentChatsSection
                }
                .padding(.bottom, DS.Space.l)
            }

            hairline

            bottomChrome
        }
    }

    /// At accessibility text sizes the fixed header, buttons and footer no
    /// longer fit on the screen, and SwiftUI squeezed every label to one
    /// truncated line ("New...", "Set ti..."). Everything scrolls together
    /// instead, so each label can wrap. Also on a short screen with large
    /// text (see `scrollsAsOne`).
    private var accessibilitySizeLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topChrome

                hairline

                foldersSection
                recentChatsSection

                hairline
                    .padding(.top, DS.Space.l)

                bottomChrome
            }
        }
        // Scrolled up, the menu's own buttons slid under the status bar
        // and their text ran through the clock and the battery ("Chats
        // durchsuchen" under "18:40" on the tester's iPhone SE). The
        // content now ends where the screen's safe area begins.
        .clipped()
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: DS.Space.s) {
            // One line that shrinks to fit: at the largest text sizes the
            // name used to break into "Ai-", "Good-", "bye".
            DSWordmark()

            Spacer(minLength: 0)

            if !isSidebar {
                Button {
                    appState.toggleSideMenu()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.dsIcon)
                .accessibilityLabel("Close menu")
            }
        }
        // The close button's touch target is 44 pt; without it (a
        // sidebar) the name keeps the same line height.
        .frame(minHeight: DS.Size.touchTarget)
    }

    // MARK: - Search and New Chat

    /// Looks like the field it leads to, with its name in it: a square
    /// with a magnifying glass was a search nobody could read. Opens the
    /// search sheet, where the real field is.
    private var searchField: some View {
        Button {
            showSearch = true
        } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(DS.Palette.textSecondary)
                    .accessibilityHidden(true)
                Text("Search chats")
                    .font(DS.TextRole.body.font)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.s)
            .frame(maxWidth: .infinity, minHeight: DS.Size.touchTarget, alignment: .leading)
            .background(fieldFill, in: DS.shape(DS.Radius.control))
            .contentShape(DS.shape(DS.Radius.control))
        }
        .buttonStyle(.plain)
        .macHover(cornerRadius: DS.Radius.control)
        .keyboardShortcut("f", modifiers: .command)
    }

    /// New Chat, the menu's one primary action, and beside it the way to
    /// a private chat: one that is not remembered, not searchable and
    /// deleted when left. That used to be behind a touch-and-hold on New
    /// Chat only, where nobody who was not told would find it.
    private var newChatRow: some View {
        HStack(spacing: DS.Space.s) {
            Button {
                startChat(isPrivate: false)
            } label: {
                Label("New Chat", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.dsPrimary(.compact))
            // Touch and hold (a secondary click on a Mac) offers both.
            .contextMenu {
                Button {
                    startChat(isPrivate: false)
                } label: {
                    Label("New Chat", systemImage: "square.and.pencil")
                }
                Button {
                    startChat(isPrivate: true)
                } label: {
                    Label("New Private Chat", systemImage: "eye.slash")
                }
            }
            .accessibilityAction(named: Text("New Private Chat")) {
                startChat(isPrivate: true)
            }
            // No ⌘N here: the app's New Chat menu command (AIGoodbyeApp
            // `.commands`) owns it, and a second binding is ambiguous. ⌘F
            // and ⌘, are bound on the search field and on Settings; the
            // drawer stays in the hierarchy while closed (it is only moved
            // off-screen), so they work from the chat too.

            Button {
                startChat(isPrivate: true)
            } label: {
                Image(systemName: "eye.slash")
            }
            .buttonStyle(.dsIcon(.soft))
            .accessibilityLabel(Text("New Private Chat"))
            .accessibilityHint(Text("Not remembered, not searchable, and deleted when you leave it."))
            .accessibilityIdentifier("new-private-chat")
        }
    }

    private func startChat(isPrivate: Bool) {
        if isPrivate {
            appState.startPrivateChat()
        } else {
            appState.createNewConversation()
        }
        if !isSidebar { appState.dismissSideMenuAfterSelection() }
    }

    // MARK: - Folders Section

    private var foldersSection: some View {
        let folders = appState.conversationManager.folders
        let shown = showsAllProjects ? folders : recentFolders(of: folders)
        let counts = folderChatCounts
        return VStack(alignment: .leading, spacing: 0) {
            DSSectionHeader("Projects") {
                // New Project belongs to Projects, not to a block of
                // buttons beside New Chat.
                Button {
                    showNewFolderAlert = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.dsIcon)
                .accessibilityLabel(Text("New Project"))
            }

            if folders.isEmpty {
                // Says what a project is for, not only that there is none:
                // this line is where most people first meet the word.
                Text("A project keeps chats together and gives the AI its own instructions, notes and files.")
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DS.Space.l)
                    .padding(.bottom, DS.Space.s)
            } else {
                ForEach(shown) { folder in
                    FolderRow(
                        folder: folder,
                        isDropTarget: targetedFolderId == folder.id,
                        chatCount: counts[folder.id, default: 0],
                        onTap: {
                            projectToView = ProjectRef(folder)
                        },
                        onRename: {
                            folderToRename = folder
                            renameFolderName = folder.name
                            showRenameFolderAlert = true
                        },
                        onDelete: {
                            folderToDelete = folder
                        }
                    )
                    .padding(.horizontal, DS.Space.xs)
                    .dropDestination(for: String.self) { items, _ in
                        guard let conversationIdString = items.first,
                              let conversation = appState.conversationManager.conversations.first(where: { $0.id.uuidString == conversationIdString }) else {
                            return false
                        }

                        // Move conversation to folder
                        move(conversation, to: folder)
                        targetedFolderId = nil
                        return true
                    } isTargeted: { isTargeted in
                        if isTargeted {
                            targetedFolderId = folder.id
                        } else if targetedFolderId == folder.id {
                            targetedFolderId = nil
                        }
                    }
                }

                if shown.count < folders.count {
                    Button {
                        animate(.standard) { showsAllProjects = true }
                    } label: {
                        Text("Show All")
                            .font(DS.TextRole.body.font)
                            .foregroundStyle(DS.Palette.accent)
                            .padding(.horizontal, DS.Space.m)
                            .frame(maxWidth: .infinity, minHeight: DS.Size.touchTarget, alignment: .leading)
                    }
                    .buttonStyle(.dsRow)
                    .padding(.horizontal, DS.Space.xs)
                    .accessibilityHint(Text("Shows every project"))
                }
            }
        }
        // Deleting a folder used to be instant and silent; chats confirm,
        // folders should too - and say what happens to the chats inside,
        // and that the project's instructions, notes and files go with it.
        .confirmationDialog(
            "Delete this project?",
            isPresented: Binding(get: { folderToDelete != nil }, set: { if !$0 { folderToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Project, Keep Chats") {
                if let folder = folderToDelete {
                    ProjectActions.deleteProject(folder.id, withChats: false, appState: appState)
                }
                folderToDelete = nil
            }
            Button("Delete Project and Chats", role: .destructive) {
                if let folder = folderToDelete {
                    ProjectActions.deleteProject(folder.id, withChats: true, appState: appState)
                }
                folderToDelete = nil
            }
            Button("Cancel", role: .cancel) { folderToDelete = nil }
        } message: {
            Text(ProjectView.deleteExplanation)
        }
        .sheet(isPresented: $showRenameFolderAlert, onDismiss: {
            renameFolderName = ""
            folderToRename = nil
        }) {
            TextEntrySheet(
                title: "Rename Project",
                message: "Enter a new name for this project",
                placeholder: "Project name",
                actionTitle: "Rename",
                initialText: renameFolderName
            ) { name in
                if let folder = folderToRename {
                    appState.conversationManager.renameFolder(folder, to: name)
                    appState.objectWillChange.send()
                    // The project's name is in the prompt of its chats.
                    appState.engine.resetSessions()
                }
            }
        }
    }

    // MARK: - Recent Chats Section

    /// The chats, grouped by age. The date groups are the headers: a
    /// "Recent Chats" line above "Today" was two small headers for one list.
    private var recentChatsSection: some View {
        // Still a LazyVStack inside the drawer's one ScrollView (folders
        // and chats scroll together); the age groups are plain headers
        // in it rather than List sections.
        LazyVStack(alignment: .leading, spacing: 0) {
            // feat/chat-ui: a private chat is not listed. Nor is a chat
            // nothing was said in yet: "New Chat / No messages" is not
            // something to go back to, and New Chat reuses it anyway.
            let listed = appState.conversationManager.conversations.filter {
                !$0.isIncognito && !ProjectActions.isBlank($0)
            }
            if listed.isEmpty {
                DSSectionHeader("Chats")
                Text("No chats yet")
                    .dsText(.support)
                    .padding(.horizontal, DS.Space.l)
                    .padding(.bottom, DS.Space.s)
            } else {
                ForEach(RecentChatGroup.sections(of: listed)) { section in
                    DSSectionHeader(section.group.title)

                    ForEach(section.chats) { chat in
                        chatRowButton(chat)
                            .padding(.horizontal, DS.Space.xs)
                    }
                }
            }
        }
    }

    /// The row of a chat: the same in the drawer and the sidebar, with the
    /// chat that is open marked in both.
    private func chatRow(_ chat: Conversation) -> ChatRow {
        ChatRow(
            conversation: chat,
            isSelected: appState.currentConversation?.id == chat.id
        )
    }

    /// What VoiceOver says for a chat's row: its title, how it begins,
    /// the project it is filed in by name (the row shows a small folder),
    /// and when it was last active.
    private func spokenLabel(for chat: Conversation) -> String {
        var parts = [chat.displayTitle, chat.previewText]
        if let folderId = chat.folderId,
           let folder = appState.conversationManager.folders.first(where: { $0.id == folderId }) {
            parts.append(L10n.text("Project: \(folder.name)"))
        }
        parts.append(chat.updatedAt.aigRelative())
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// One chat's row: opens the chat, long-press for actions, and drags
    /// onto a project to file it.
    private func chatRowButton(_ chat: Conversation) -> some View {
        Button {
            appState.currentConversation = chat
            if !isSidebar { appState.dismissSideMenuAfterSelection() }
        } label: {
            chatRow(chat)
        }
        .buttonStyle(.dsRow)
        .macHover(cornerRadius: DS.Radius.control)
        .accessibilityLabel(Text(spokenLabel(for: chat)))
        .accessibilityAddTraits(appState.currentConversation?.id == chat.id ? .isSelected : [])
        .contextMenu {
            Button {
                beginRename(chat)
            } label: {
                Label("Rename", systemImage: "pencil")
            }

            // "No Project" in that sheet takes the chat out of its
            // project; there is no second command for it here.
            Button {
                conversationToMove = chat
                showMoveToFolder = true
            } label: {
                Label("Move to Project", systemImage: "folder")
            }

            Divider()

            Button {
                if let url = ConversationExporter.markdownFile(for: chat) {
                    exportURL = url
                } else {
                    exportFailed = true
                }
            } label: {
                Label("Export as Markdown", systemImage: "doc.text")
            }

            Button {
                if let url = ConversationExporter.pdfFile(for: chat) {
                    exportURL = url
                } else {
                    exportFailed = true
                }
            } label: {
                Label("Export as PDF", systemImage: "doc.richtext")
            }

            Divider()

            Button(role: .destructive) {
                conversationToDelete = chat
                showDeleteConfirmation = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } preview: {
            // The row lifted above the menu is drawn with a background of
            // its own: the row in the list has none, and without one the
            // rows and buttons behind showed through its text ("Feedback
            // senden" across a chat's title).
            chatRow(chat)
                .frame(width: Self.previewWidth)
                .background(DS.Palette.background)
        }
        // `.draggable` alone: a second `.onDrag` only existed to dim the
        // row, and a cancelled drag left it dimmed for good.
        .draggable(chat.id.uuidString) {
            // Drag preview
            ChatDragPreview(title: chat.displayTitle)
        }
    }

    // MARK: - Footer

    /// Recordings and Settings: places, not actions, so they sit apart
    /// from New Chat, at the bottom where the thumb is. One row: both
    /// with their names where they fit; in a long language ("Aufnahmen",
    /// "Einstellungen") Settings is its gear alone, which everyone reads.
    /// At accessibility text sizes one under the other, both named.
    private var footer: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    recordingsButton
                    settingsButton(labelled: true)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    footerRow(settingsLabelled: true)
                    footerRow(settingsLabelled: false)
                }
            }
        }
        .padding(.horizontal, DS.Space.xs)
        .padding(.vertical, DS.Space.xs + DS.Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footerRow(settingsLabelled: Bool) -> some View {
        HStack(spacing: DS.Space.s) {
            recordingsButton
            Spacer(minLength: DS.Space.s)
            settingsButton(labelled: settingsLabelled)
        }
    }

    private var recordingsButton: some View {
        Button {
            showRecordings = true
        } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "waveform")
                    .foregroundStyle(DS.Palette.accent)
                    .accessibilityHidden(true)
                Text("Recordings")
                    .dsText(.body)
                    .modifier(WholeWord())
                if !recordingStore.recordings.isEmpty {
                    DSBadge(Text("\(recordingStore.recordings.count)"))
                }
            }
            .padding(.horizontal, DS.Space.m)
            .frame(minHeight: DS.Size.touchTarget)
        }
        .buttonStyle(.dsRow)
        .macHover(cornerRadius: DS.Radius.control)
        // The name alone is the label, the number its value: "Recordings,
        // 3" as one label read as a place called that.
        .accessibilityLabel(Text("Recordings"))
        .accessibilityValue(recordingStore.recordings.isEmpty ? Text(verbatim: "") : Text("\(recordingStore.recordings.count)"))
    }

    /// - Parameter labelled: false for the gear alone (see `footer`).
    private func settingsButton(labelled: Bool) -> some View {
        Button {
            appState.showSettings = true
        } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "gearshape")
                    .foregroundStyle(DS.Palette.accent)
                    .accessibilityHidden(true)
                if labelled {
                    Text("Settings")
                        .dsText(.body)
                        .modifier(WholeWord())
                }
            }
            .padding(.horizontal, DS.Space.m)
            .dsTouchTarget()
        }
        .buttonStyle(.dsRow)
        .macHover(cornerRadius: DS.Radius.control)
        .accessibilityLabel(Text("Settings"))
        .keyboardShortcut(",", modifiers: .command)
    }

    /// A name of one word, kept in one piece. At the largest text size
    /// the menu is narrower than "Settings" set in it, and a word that
    /// does not fit its line is broken wherever the line ends ("Settin",
    /// "gs"); "Einstellungen" and "Ηχογραφήσεις" are longer still. The
    /// word is drawn a little smaller instead, as far as it has to be: at
    /// that size it stays larger than the body text of the default one.
    private struct WholeWord: ViewModifier {
        func body(content: Content) -> some View {
            content
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }

    // MARK: - Actions

    private func createFolder() {
        newFolderName = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newFolderName.isEmpty else { return }
        let folder = appState.conversationManager.createFolder(name: newFolderName)
        // Named from the Move to Project sheet: the chat goes in.
        if let conversation = conversationForNewProject {
            move(conversation, to: folder)
            conversationForNewProject = nil
        }
        createdProject = ProjectRef(folder)
        newFolderName = ""
    }

    #if DEBUG
    /// Opens one of the menu's sheets at launch, for the design pictures
    /// (`docs-internal/tools/design-quickshots-b.sh`): AIG_MENU_OPEN is
    /// `search`, `project`, `new-project`, `move`, `settings` (with
    /// AIG_SETTINGS_SCREEN for one of its screens) or `recordings`. Debug
    /// builds only.
    private func openForScreenshot() {
        guard let target = ProcessInfo.processInfo.environment["AIG_MENU_OPEN"] else { return }
        Task { @MainActor in
            // The sample content is written at launch; wait for it.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            let manager = appState.conversationManager
            switch target {
            case "search":
                showSearch = true
            case "project":
                // The sample project with instructions, notes and a file,
                // wherever its name sorts in this language.
                let sample = manager.folders.first { $0.name == DemoScenes.current.project }
                if let folder = sample ?? manager.folders.first { projectToView = ProjectRef(folder) }
            case "new-project":
                showNewFolderAlert = true
            case "move":
                conversationToMove = manager.conversations.first { $0.folderId != nil } ?? manager.conversations.first
                showMoveToFolder = conversationToMove != nil
            case "settings":
                appState.showSettings = true
            case "recordings":
                showRecordings = true
            default:
                break
            }
        }
    }
    #endif
}

// MARK: - Share sheet

/// URL is Identifiable so it can drive `.sheet(item:)`.
extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Folder Row

/// A project in the menu: the same row as a chat (design audit, B-06),
/// with the folder in the project colour and the number of chats in it.
struct FolderRow: View {
    let folder: Folder
    var isDropTarget: Bool = false
    var chatCount: Int = 0
    let onTap: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    /// The count, or where a dragged chat will land.
    private var meta: Text? {
        if isDropTarget { return Text("Drop here") }
        return chatCount > 0 ? Text("\(chatCount)") : nil
    }

    var body: some View {
        Button {
            onTap()
        } label: {
            DSListRow(title: Text(folder.name), meta: meta, isSelected: isDropTarget) {
                Image(systemName: isDropTarget ? "folder.fill.badge.plus" : "folder.fill")
                    .foregroundStyle(DS.Palette.project)
                    .accessibilityHidden(true)
            }
            .dsAnimation(.quick, value: isDropTarget)
        }
        .buttonStyle(.dsRow)
        .accessibilityHint(Text("Opens the project"))
        .macHover(cornerRadius: DS.Radius.control)
        .contextMenu {
            Button {
                onRename()
            } label: {
                Label("Rename", systemImage: "pencil")
            }

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

// MARK: - Recent chat groups

/// Recent Chats grouped by age, as ChatGPT and Mail do: one undivided list
/// of 200 chats made last week's as hard to find as last year's.
enum RecentChatGroup: Int, CaseIterable {
    case today, yesterday, previousWeek, earlier

    var title: LocalizedStringKey {
        switch self {
        case .today: return "Today"
        case .yesterday: return "Yesterday"
        case .previousWeek: return "Previous 7 Days"
        case .earlier: return "Earlier"
        }
    }

    struct ChatSection: Identifiable {
        let group: RecentChatGroup
        let chats: [Conversation]
        var id: RecentChatGroup { group }
    }

    /// The group for a chat last active at `date`. Calendar days, not
    /// 24-hour spans: "Yesterday" is the previous date on the user's own
    /// calendar.
    nonisolated static func group(for date: Date, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> RecentChatGroup {
        let startOfToday = calendar.startOfDay(for: now)
        // A clock set back leaves dates in the future: still today.
        if date >= startOfToday { return .today }
        if let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday),
           date >= startOfYesterday {
            return .yesterday
        }
        if let weekAgo = calendar.date(byAdding: .day, value: -7, to: startOfToday),
           date >= weekAgo {
            return .previousWeek
        }
        return .earlier
    }

    /// Chats bucketed in group order, each bucket keeping the list's own
    /// order (most recent first). Empty groups are left out.
    static func sections(of conversations: [Conversation], now: Date = Date()) -> [ChatSection] {
        let calendar = Calendar.autoupdatingCurrent
        var buckets: [RecentChatGroup: [Conversation]] = [:]
        for conversation in conversations {
            buckets[group(for: conversation.updatedAt, now: now, calendar: calendar), default: []]
                .append(conversation)
        }
        return allCases.compactMap { group in
            guard let chats = buckets[group], !chats.isEmpty else { return nil }
            return ChatSection(group: group, chats: chats)
        }
    }
}

// MARK: - Chat Row

struct ChatRow: View {
    let conversation: Conversation
    /// The chat that is open: the list says which one that is, in the
    /// drawer and in the sidebar alike.
    var isSelected: Bool = false

    /// When the chat was last active, after a small folder when it is
    /// filed in a project. At the trailing edge, not in front of the
    /// title: there it pushed the titles of filed chats out of line with
    /// the others.
    private var meta: Text {
        let time = Text(conversation.updatedAt.aigRelative())
        guard conversation.folderId != nil else { return time }
        let folder = Text(Image(systemName: "folder.fill")).foregroundStyle(DS.Palette.project)
        return Text("\(folder) \(time)")
    }

    var body: some View {
        // No drag-handle glyph: rows are not reorderable (dragging only
        // files a chat into a folder), and the glyph was the same one as
        // the toolbar's Conversations button.
        // A body-sized title and the preview on a line each: at caption
        // sizes a row was a thin strip that was hard to read and to hit on
        // a small iPhone, even with Larger Text (reported on an iPhone
        // SE); with two lines each, three chats filled the menu.
        DSListRow(
            title: Text(conversation.displayTitle),
            subtitle: Text(conversation.previewText),
            meta: meta,
            isSelected: isSelected
        )
        .compact()
    }
}

// MARK: - Chat Drag Preview

struct ChatDragPreview: View {
    let title: String

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: "bubble.left.fill")
                .foregroundStyle(DS.Palette.accent)
                .accessibilityHidden(true)

            Text(title)
                .dsText(.detail)
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.s)
        .background(DS.Palette.background, in: DS.shape(DS.Radius.small))
        .dsElevation(.raised)
    }
}

// MARK: - Move to Folder Sheet

/// Where a chat is filed: one of the projects, none, or a new one. The
/// row of where it is now carries the checkmark.
struct MoveToFolderSheet: View {
    let conversation: Conversation?
    let folders: [Folder]
    let onMove: (Folder?) -> Void
    /// "New Project...": the caller asks for a name and files the chat in
    /// the project made.
    let onNewProject: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(
                        title: Text("No Project"),
                        systemImage: "tray",
                        tint: .neutral,
                        isCurrent: conversation?.folderId == nil
                    ) {
                        onMove(nil)
                    }

                    ForEach(folders) { folder in
                        row(
                            title: Text(folder.name),
                            systemImage: "folder.fill",
                            tint: .project,
                            isCurrent: conversation?.folderId == folder.id
                        ) {
                            onMove(folder)
                        }
                    }
                }

                Section {
                    Button(action: onNewProject) {
                        DSSettingsRow("New Project...", systemImage: "plus")
                    }
                }
            }
            .navigationTitle("Move to Project")
            .dsFittedBarTitle("Move to Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DSCloseToolbarItem(action: onCancel)
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        .dsHalfSheet()
    }

    private func row(
        title: Text,
        systemImage: String,
        tint: DSTint,
        isCurrent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Space.s) {
                DSSettingsRow(title: title, systemImage: systemImage, tint: tint)
                Spacer(minLength: 0)
                DSSelectionMark(isOn: isCurrent)
            }
        }
        // The checkmark is visual; VoiceOver hears "selected".
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

#Preview {
    SideMenuView()
        .environmentObject(AppState())
}
