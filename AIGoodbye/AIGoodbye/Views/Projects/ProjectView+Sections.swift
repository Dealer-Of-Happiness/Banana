//
//  ProjectView+Sections.swift
//  AIGoodbye
//
//  The sections of a project's screen, top to bottom: the header (name,
//  what the AI is given, a new chat), the chats, the instructions, the
//  notes, the files, the persona and the preview of the prompt.
//

import SwiftUI
import Combine

/// The sections the header's chips scroll to.
nonisolated enum ProjectAnchor: Hashable {
    case instructions, notes, files, persona, preview
}

extension ProjectView {

    // MARK: - Header

    /// The project at a glance: its name, what the AI is given in it, and
    /// the one thing most people come here to do. It used to be a card
    /// with a list of "No instructions yet / No notes yet / No files yet"
    /// behind empty circles, which read as radio buttons to choose from.
    func overviewSection(scroll: ScrollViewProxy) -> some View {
        Section {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                HStack(spacing: DS.Space.m) {
                    DSIconTile("folder.fill", tint: .project, size: DS.Size.featureTile)
                    Text(name)
                        .dsText(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }

                Text(status.isEmpty
                     ? L10n.text("A project keeps the chats about one thing together. Tell the AI once what it is about, and every chat here starts with that.")
                     : L10n.text("This is what the AI is given in every chat of this project. All of it stays on this device."))
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("project-explanation")

                // What the project has, each a way to that section. They
                // wrap: side by side, three of them cut each other short in
                // German and at large text sizes.
                DSFlow {
                    statusChip(
                        status.hasInstructions ? L10n.text("Your instructions") : L10n.text("No instructions yet"),
                        systemImage: "text.alignleft",
                        tint: status.hasInstructions ? .accent : .neutral,
                        anchor: .instructions, scroll: scroll)
                    statusChip(
                        notesStatus,
                        systemImage: "note.text",
                        tint: notesTint,
                        anchor: .notes, scroll: scroll)
                    statusChip(
                        status.documentCount > 0
                            ? L10n.text("Files: \(status.documentCount)")
                            : L10n.text("No files yet"),
                        systemImage: "doc",
                        tint: status.documentCount > 0 ? .accent : .neutral,
                        anchor: .files, scroll: scroll)
                    if let persona = projects.persona(for: folderId, among: personas.all) {
                        statusChip(
                            L10n.text("Persona: \(persona.name)"),
                            systemImage: "theatermasks",
                            tint: .accent,
                            anchor: .persona, scroll: scroll)
                    }
                }

                Button {
                    startChat()
                } label: {
                    Label("New Chat in This Project", systemImage: "square.and.pencil")
                }
                .buttonStyle(.dsPrimary)
            }
            .padding(.vertical, DS.Space.s)
        }
    }

    private var notesStatus: String {
        guard status.factCount > 0 else { return L10n.text("No notes yet") }
        guard memory.isEnabled else {
            return L10n.text("Notes: \(status.factCount), not read while Memory is off")
        }
        return status.pinnedFactCount > 0
            ? L10n.text("Notes: \(status.factCount), pinned: \(status.pinnedFactCount)")
            : L10n.text("Notes: \(status.factCount)")
    }

    /// Notes that exist but are not read (Memory is off) are a warning,
    /// not something the project "has".
    private var notesTint: DSTint {
        guard status.factCount > 0 else { return .neutral }
        return memory.isEnabled ? .accent : .warning
    }

    /// One of the header's chips. The words say whether the thing is
    /// there ("No files yet", "Files: 2"), so the colour is not the only
    /// sign; a tap scrolls to the section where it is added or changed.
    private func statusChip(
        _ text: String,
        systemImage: String,
        tint: DSTint,
        anchor: ProjectAnchor,
        scroll: ScrollViewProxy
    ) -> some View {
        Button {
            animate(.standard) { scroll.scrollTo(anchor, anchor: .top) }
        } label: {
            DSChip(title: Text(text), systemImage: systemImage, tint: tint)
                .frame(minHeight: DS.Size.touchTarget)
                .contentShape(Rectangle())
                // The chip is 30 pt tall and takes a touch 44 pt tall;
                // laid out at 36, two lines of chips stay a group
                // instead of drifting 20 pt apart.
                .padding(.vertical, -DS.Space.xs)
        }
        // Plain: several buttons share this row, and a list row with
        // default buttons fires all of them on one tap.
        .buttonStyle(.plain)
        .accessibilityHint(Text("Shows this section"))
    }

    // MARK: - Chats

    /// - Parameter limit: how many chats to show before "Show all"; nil
    ///   shows every one (the two-column layout has the room).
    @ViewBuilder
    func chatsSection(limit: Int?) -> some View {
        let all = chats
        if !all.isEmpty {
            let shown = limit.map { showsAllChats ? all : Array(all.prefix($0)) } ?? all
            Section {
                ForEach(shown) { chat in
                    chatRow(chat)
                }
                if shown.count < all.count {
                    Button {
                        animate(.standard) { showsAllChats = true }
                    } label: {
                        Text("Show All \(all.count) Chats")
                            .font(DS.TextRole.body.font)
                            .foregroundStyle(DS.Palette.accent)
                    }
                }
            } header: {
                Text("Chats")
            }
        }
    }

    /// The same row as in the side menu. As plain buttons of the form
    /// these were accent-coloured titles over a snippet and a time in a
    /// pale tint of the accent, under 2:1 on white.
    private func chatRow(_ chat: Conversation) -> some View {
        Button {
            open(chat)
        } label: {
            DSListRow(
                title: Text(chat.displayTitle),
                subtitle: Text(chat.previewText),
                meta: Text(chat.updatedAt.aigRelative())
            )
            .compact()
        }
        .buttonStyle(.dsRow)
        // The row brings its own padding.
        .listRowInsets(EdgeInsets(top: 0, leading: DS.Space.xs, bottom: 0, trailing: DS.Space.xs))
        .contextMenu {
            Button {
                chatToRename = chat
                // An untitled chat starts with an empty field rather than
                // the localized "New Chat", which would otherwise be saved
                // as a real name and stop the automatic title.
                renameChatText = chat.title == "New Chat" ? "" : chat.title
                showRenameChat = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }

            Button {
                appState.conversationManager.moveConversation(chat, to: nil)
                appState.objectWillChange.send()
            } label: {
                Label("Remove from Project", systemImage: "folder.badge.minus")
            }

            Button(role: .destructive) {
                chatToDelete = chat
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Instructions

    var instructionsSection: some View {
        Section {
            NavigationLink {
                ProjectInstructionsEditor(
                    folderId: folderId,
                    projectName: name,
                    onSaveFailed: { message = $0 }
                )
            } label: {
                if settings.instructions.isEmpty {
                    DSSettingsRow("Add Instructions", systemImage: "text.badge.plus")
                } else {
                    Text(settings.instructions)
                        .dsText(.body)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 8 : 4)
                        .accessibilityIdentifier("project-instructions-summary")
                }
            }
            .id(ProjectAnchor.instructions)
        } header: {
            Text("Instructions")
        } footer: {
            Text(settings.instructions.isEmpty
                 ? L10n.text("What the project is about and how the AI should answer in it. For example: \"Always answer in formal German.\"")
                 : L10n.text("Every chat in this project follows them."))
        }
    }

    // MARK: - Notes

    /// How many notes are listed before "Show all": the screen has four
    /// more sections under this one.
    private static var collapsedFactCount: Int { 5 }

    var memorySection: some View {
        let all = facts
        let shown = showsAllFacts ? all : Array(all.prefix(Self.collapsedFactCount))
        return Section {
            if !memory.isEnabled {
                DSBanner(
                    .warning,
                    message: Text("Memory is switched off, so these notes are not read."),
                    actionTitle: Text("Turn Memory On"),
                    action: { memory.isEnabled = true }
                )
                // The banner is its own card: no second one around it.
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            MemoryAddField(
                placeholder: L10n.text("Add a note for this project..."),
                text: $newFact,
                onAdd: addFact
            )
            .id(ProjectAnchor.notes)

            ForEach(shown) { fact in
                MemoryFactRow(
                    fact: fact,
                    onEdit: { editingFact = fact },
                    onTogglePin: { togglePin(fact) },
                    onDelete: { delete(fact) }
                )
            }

            if shown.count < all.count {
                Button {
                    animate(.standard) { showsAllFacts = true }
                } label: {
                    Text("Show All \(all.count) Notes")
                        .font(DS.TextRole.body.font)
                        .foregroundStyle(DS.Palette.accent)
                }
            }
        } header: {
            Text("Project Memory")
        } footer: {
            Text(all.isEmpty
                 ? L10n.text("Things that are true only in this project. For example: \"The kitchen is 3 by 4 meters\" or \"We decided on oak\". They are not used in other chats.")
                 : L10n.text("These notes are used only in this project. Pin one to have it read in every chat here; the others are read when they fit your question."))
        }
    }

    // MARK: - Files

    /// Whether a file can be added right now: not while one is being
    /// read, and not beyond the project's limit.
    private var canAddFile: Bool {
        !isImporting && status.canAddDocument
    }

    var filesSection: some View {
        Section {
            ForEach(settings.documents) { document in
                // Two lines hold any sensible file name; the row grows
                // with it at the accessibility sizes.
                DSSettingsRow(
                    title: Text(document.name),
                    systemImage: "doc.text",
                    tint: .neutral,
                    detail: Text(ProjectFiles.caption(for: document))
                )
                .accessibilityElement(children: .combine)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        documentToRemove = document
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button(role: .destructive) {
                        documentToRemove = document
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }

            Button {
                addFile()
            } label: {
                DSSettingsRow("Add File", systemImage: "doc.badge.plus")
                    // The row's own colours do not dim by themselves.
                    .opacity(canAddFile ? 1 : 0.4)
            }
            .disabled(!canAddFile)
            .id(ProjectAnchor.files)
            // On the row, so that an iPad has something to point the
            // dialog at.
            .confirmationDialog(
                "Remove this file from the project?",
                isPresented: Binding(get: { documentToRemove != nil }, set: { if !$0 { documentToRemove = nil } }),
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    if let document = documentToRemove { remove(document) }
                    documentToRemove = nil
                }
                Button("Cancel", role: .cancel) { documentToRemove = nil }
            } message: {
                Text("The AI will no longer read it in this project's chats. The original file is not touched.")
            }

            if DocumentScannerView.isAvailable {
                Button {
                    showingScanner = true
                } label: {
                    DSSettingsRow("Scan a Document", systemImage: "doc.viewfinder")
                        .opacity(canAddFile ? 1 : 0.4)
                }
                .disabled(!canAddFile)
            }

            if isImporting {
                if scanProgress > 0 {
                    DSProgressRow(title: Text("Reading document..."), progress: scanProgress)
                } else {
                    DSLoadingRow("Reading document...")
                }
            }
        } header: {
            Text("Files")
        } footer: {
            Text(status.canAddDocument
                 ? L10n.text("PDFs, text files and scans. In every chat of this project the AI is given the passages that fit your question. Up to \(ProjectStore.maxDocuments) files, stored on this device only.")
                 : L10n.text("This project has its \(ProjectStore.maxDocuments) files. Remove one to add another."))
        }
    }

    // MARK: - Persona

    var personaSection: some View {
        Section {
            Picker(selection: personaSelection) {
                Text("Same as in Other Chats").tag(UUID?.none)
                ForEach(personas.all) { persona in
                    Label(persona.name, systemImage: persona.symbol).tag(UUID?.some(persona.id))
                }
            } label: {
                // As wide as its words and no wider: the row's own spacer
                // took the width the chosen persona's name needs, which
                // was then cut to "Same a...er chats". (At accessibility
                // sizes the row stacks and has no spacer.)
                DSSettingsRow("Persona", systemImage: "theatermasks")
                    .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
            }
            .id(ProjectAnchor.persona)
        } footer: {
            Text("How the AI answers in this project's chats, whatever is selected for the rest of the app.")
        }
    }

    private var personaSelection: Binding<UUID?> {
        Binding(
            get: { projects.persona(for: folderId, among: personas.all)?.id },
            set: { newId in
                do {
                    try projects.setDefaultPersona(newId, for: folderId)
                } catch {
                    message = error.localizedDescription
                }
            }
        )
    }

    // MARK: - Preview

    /// A row that opens and closes, with the preview in a row of its own
    /// under it. Not a `DisclosureGroup`: that indents what it discloses,
    /// and the prompt is long text that needs the full width.
    var previewSection: some View {
        Section {
            Button {
                animate(.standard) { showsPreview.toggle() }
            } label: {
                HStack(spacing: DS.Space.s) {
                    DSSettingsRow("Preview What the AI Reads", systemImage: "eye")
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(DS.Symbol.accessory))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .rotationEffect(.degrees(showsPreview ? 90 : 0))
                        .accessibilityHidden(true)
                }
            }
            .accessibilityValue(Text(showsPreview ? L10n.text("Expanded") : L10n.text("Collapsed")))
            .id(ProjectAnchor.preview)

            if showsPreview {
                ProjectPromptPreviewView(folderId: folderId, projectName: name)
            }
        } footer: {
            Text("The exact text the AI is given in a chat of this project. Nothing here is a summary.")
        }
    }

    /// Said wherever a project can be deleted (here and in the menu).
    static var deleteExplanation: String {
        L10n.text("Its instructions, notes and files are deleted with it. The chats inside can be kept and moved out of the project, or deleted too.")
    }
}
