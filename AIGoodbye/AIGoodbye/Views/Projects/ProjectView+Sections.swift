//
//  ProjectView+Sections.swift
//  AIGoodbye
//
//  The sections of a project's screen, top to bottom: what the AI is given,
//  the chats, the instructions, the notes, the files, the persona, the
//  preview of the prompt, and renaming or deleting the project.
//

import SwiftUI
import Combine

extension ProjectView {

    // MARK: - Overview

    var overviewSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(status.isEmpty
                     ? L10n.text("A project keeps the chats about one thing together. Tell the AI once what it is about, and every chat here starts with that.")
                     : L10n.text("This is what the AI is given in every chat of this project. All of it stays on this device."))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("project-explanation")

                VStack(alignment: .leading, spacing: 8) {
                    statusRow(
                        isSet: status.hasInstructions,
                        text: status.hasInstructions ? L10n.text("Your instructions") : L10n.text("No instructions yet"))
                    statusRow(
                        isSet: status.factCount > 0 && memory.isEnabled,
                        text: notesStatus)
                    statusRow(
                        isSet: status.documentCount > 0,
                        text: status.documentCount > 0
                            ? L10n.text("Files: \(status.documentCount)")
                            : L10n.text("No files yet"))
                    if let persona = projects.persona(for: folderId, among: personas.all) {
                        statusRow(isSet: true, text: L10n.text("Persona: \(persona.name)"))
                    }
                }
            }
            .padding(.vertical, 4)

            Button {
                startChat()
            } label: {
                Label("New Chat in This Project", systemImage: "plus.bubble")
            }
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

    /// One line of the list of what the AI is given. The mark is drawn; the
    /// words say the same ("No files yet"), so VoiceOver needs only them.
    private func statusRow(isSet: Bool, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: isSet ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSet ? Color.green : Color.secondary)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(isSet ? .primary : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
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
                        withAnimation(reduceMotion ? nil : .default) { showsAllChats = true }
                    } label: {
                        Text("Show all \(all.count) chats")
                    }
                }
            } header: {
                Text("Chats")
            }
        }
    }

    private func chatRow(_ chat: Conversation) -> some View {
        Button {
            open(chat)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(chat.displayTitle)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)

                Text(chat.previewText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(chat.updatedAt.aigRelative())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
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
                noteChange()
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
                    onSaved: { noteChange() },
                    onSaveFailed: { message = $0 }
                )
            } label: {
                if settings.instructions.isEmpty {
                    Label("Add Instructions", systemImage: "text.badge.plus")
                        .foregroundStyle(Color.tintedBlue)
                } else {
                    Text(settings.instructions)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 8 : 4)
                        .accessibilityIdentifier("project-instructions-summary")
                }
            }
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
                Label {
                    Text("Memory is switched off, so these notes are not read.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                Button("Turn Memory On") {
                    memory.isEnabled = true
                    noteChange()
                }
            }

            MemoryAddField(
                placeholder: L10n.text("Add a note for this project..."),
                text: $newFact,
                onAdd: addFact
            )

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
                    withAnimation(reduceMotion ? nil : .default) { showsAllFacts = true }
                } label: {
                    Text("Show all \(all.count) notes")
                }
            }
        } header: {
            Text("Project memory")
        } footer: {
            Text(all.isEmpty
                 ? L10n.text("Things that are true only in this project. For example: \"The kitchen is 3 by 4 meters\" or \"We decided on oak\". They are not used in other chats.")
                 : L10n.text("These notes are used only in this project. Pin one to have it read in every chat here; the others are read when they fit your question."))
        }
    }

    // MARK: - Files

    var filesSection: some View {
        Section {
            ForEach(settings.documents) { document in
                HStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .foregroundStyle(.blue)
                        .frame(width: iconWidth)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        // Two lines hold any sensible file name; at the
                        // accessibility sizes two lines are two words, so
                        // there the name takes what it needs.
                        Text(document.name)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(ProjectFiles.caption(for: document))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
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
                Label("Add File", systemImage: "doc.badge.plus")
            }
            .disabled(isImporting || !status.canAddDocument)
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
                    Label("Scan a Document", systemImage: "doc.viewfinder")
                }
                .disabled(isImporting || !status.canAddDocument)
            }

            if isImporting {
                HStack(spacing: 8) {
                    if scanProgress > 0 {
                        ProgressView(value: scanProgress)
                            .frame(width: 90)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text("Reading document...")
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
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
                Text("Same as in other chats").tag(UUID?.none)
                ForEach(personas.all) { persona in
                    Label(persona.name, systemImage: persona.symbol).tag(UUID?.some(persona.id))
                }
            } label: {
                Label("Persona", systemImage: "theatermasks")
            }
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
                    noteChange()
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
                withAnimation(reduceMotion ? nil : .default) { showsPreview.toggle() }
            } label: {
                HStack {
                    Label("Preview What the AI Reads", systemImage: "eye")
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showsPreview ? 90 : 0))
                        .accessibilityHidden(true)
                }
            }
            .accessibilityValue(Text(showsPreview ? L10n.text("Expanded") : L10n.text("Collapsed")))

            if showsPreview {
                ProjectPromptPreviewView(folderId: folderId, projectName: name)
            }
        } footer: {
            Text("The exact text the AI is given in a chat of this project. Nothing here is a summary.")
        }
    }

    // MARK: - Rename and delete

    var manageSection: some View {
        Section {
            Button {
                showRenameProject = true
            } label: {
                Label("Rename Project", systemImage: "pencil")
            }

            Button(role: .destructive) {
                showDeleteProject = true
            } label: {
                // The role colors the title only; the icon follows.
                Label("Delete Project", systemImage: "trash")
                    .foregroundStyle(.red)
            }
            .confirmationDialog("Delete this project?", isPresented: $showDeleteProject, titleVisibility: .visible) {
                Button("Delete Project, Keep Chats") {
                    deleteProject(withChats: false)
                }
                Button("Delete Project and Chats", role: .destructive) {
                    deleteProject(withChats: true)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(ProjectView.deleteExplanation)
            }
        }
    }

    /// Said wherever a project can be deleted (here and in the menu).
    static var deleteExplanation: String {
        L10n.text("Its instructions, notes and files are deleted with it. The chats inside can be kept and moved out of the project, or deleted too.")
    }
}
