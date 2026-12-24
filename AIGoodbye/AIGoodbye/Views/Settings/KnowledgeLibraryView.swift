//
//  KnowledgeLibraryView.swift
//  AIGoodbye
//
//  Manage the permanent document library the AI can consult in any chat.
//
//  This is the design system's reference screen (docs-internal/
//  DESIGN_GUIDE.md): everything on it comes from `DS` and its components,
//  and it has no literal size, radius, font or colour of its own. When in
//  doubt how a list screen of the app should be built, read this one.
//

import SwiftUI
import UniformTypeIdentifiers
import PDFKit

struct KnowledgeLibraryView: View {
    @ObservedObject private var library = KnowledgeLibrary.shared
    /// Borrowed for the chat's PDF importer (text layer, then OCR).
    @EnvironmentObject private var appState: AppState
    @State private var showingPicker = false
    @State private var importError: String?
    @State private var isImporting = false
    @State private var showDeleteAll = false
    /// iCloud sync as it is set: the screen says where the documents are
    /// kept, and that changes with it.
    @ScreenTruth.Watching private var truth

    /// As many documents are switched on as may be: the others' switches
    /// are disabled, and the screen says why above them, not in a footer
    /// below the fold.
    private var isAtLimit: Bool {
        library.documents.filter(\.isEnabled).count >= KnowledgeLibrary.maxEnabled
    }

    var body: some View {
        List {
            if library.documents.isEmpty {
                emptyState
            } else {
                addSection
                documentsSection
                removeAllSection
            }
        }
        .navigationTitle("Knowledge Library")
        .dsFittedBarTitle("Knowledge Library")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingPicker) {
            DocumentPickerView { urls in
                showingPicker = false
                Task { await importDocuments(urls) }
            }
        }
        .alert("Couldn't Add Document", isPresented: .constant(importError != nil)) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .alert("Remove all documents?", isPresented: $showDeleteAll) {
            Button("Remove All", role: .destructive) { library.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every document in your library will be deleted from this device. This can't be undone.")
        }
    }

    // MARK: - Sections

    /// Nothing here yet: what the library is for and the one way to fill
    /// it, in the middle of the screen. The same sentence used to be a
    /// footer under a lone "Add Document" row, with "No documents yet." in
    /// a second section below it.
    @ViewBuilder
    private var emptyState: some View {
        Section {
            Group {
                if isImporting {
                    DSLoadingRow("Reading document...")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DS.Space.xxl)
                } else {
                    DSEmptyState(
                        systemImage: "books.vertical",
                        title: Text("No documents yet"),
                        // "On this device only" while that is so; with
                        // iCloud sync on the library is synced, and the
                        // sentence says that instead (`ScreenTruth`).
                        message: Text(verbatim: ScreenTruth.library(truth)),
                        actionTitle: Text("Add Document")
                    ) {
                        showingPicker = true
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private var addSection: some View {
        Section {
            Button {
                showingPicker = true
            } label: {
                DSSettingsRow("Add Document", systemImage: "plus")
            }
            .disabled(isImporting)

            if isImporting {
                DSLoadingRow("Reading document...")
            }
        } footer: {
            Text(verbatim: ScreenTruth.library(truth))
                .dsText(.support)
        }
    }

    private var documentsSection: some View {
        Section {
            if isAtLimit {
                DSBanner(.info, message: Text("Up to \(KnowledgeLibrary.maxEnabled) documents can be switched on at once, so answers stay fast."))
                    .listRowInsets(EdgeInsets(top: DS.Space.s, leading: DS.Space.s, bottom: DS.Space.s, trailing: DS.Space.s))
            }
            ForEach(library.documents) { document in
                row(for: document)
            }
            .onDelete { offsets in
                let doomed = offsets.map { library.documents[$0] }
                doomed.forEach(library.delete)
            }
        } header: {
            Text("Documents")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            if !isAtLimit {
                Text("Up to \(KnowledgeLibrary.maxEnabled) documents can be switched on at once, so answers stay fast.")
                    .dsText(.support)
            }
        }
    }

    private var removeAllSection: some View {
        Section {
            Button(role: .destructive) {
                showDeleteAll = true
            } label: {
                DSSettingsRow("Remove All Documents", systemImage: "trash", tint: .danger)
            }
        }
    }

    private func row(for document: LibraryDocument) -> some View {
        Toggle(isOn: Binding(
            get: { document.isEnabled },
            set: { library.setEnabled($0, for: document) }
        )) {
            DSSettingsRow(
                title: Text(verbatim: document.name),
                systemImage: "doc.text",
                tint: document.isEnabled ? .accent : .neutral,
                detail: Text(sizeText(for: document))
            )
        }
        // At the largest text sizes the switch moves under the name.
        .toggleStyle(.dsAdaptive)
        .disabled(!library.canEnableMore(than: document))
        // What the switch does, then the size: the row's own texts would
        // read as a file name with a switch and no purpose.
        .accessibilityLabel(Text(verbatim: "\(L10n.text("Use \(document.name) in chats")), \(sizeText(for: document))"))
    }

    private func sizeText(for document: LibraryDocument) -> String {
        // An Int, so the key is "About %lld pages" and the catalog can carry
        // plural forms ("About 1 page", Russian few/many). With a String it
        // could only ever say "About 1 pages".
        let approxPages = max(1, document.characterCount / 1800)
        return L10n.text("About \(approxPages) pages")
    }

    // MARK: - Import

    private func importDocuments(_ urls: [URL]) async {
        guard let url = urls.first else { return }
        isImporting = true
        defer { isImporting = false }

        guard url.startAccessingSecurityScopedResource() else {
            importError = L10n.text("This file can't be accessed. Try picking it again.")
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }

        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size > 25 * 1024 * 1024 {
            importError = L10n.text("This file is too large to import. The limit is \(AIModel.formattedBytes(25 * 1024 * 1024)).")
            return
        }

        do {
            let text: String
            if url.pathExtension.lowercased() == "pdf" {
                // The chat's importer: text layer first, on-device OCR for
                // a scanned PDF. The library used to have only the first
                // half, so a scanned contract was "no readable text" here
                // and fine in a chat.
                text = try await appState.chatViewModel.extractTextFromPDF(url)
            } else {
                text = try await Task.detached(priority: .userInitiated) {
                    try DocumentText.read(url)
                }.value
            }

            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                importError = L10n.text("No readable text was found in \(url.lastPathComponent).")
                return
            }
            let added = try await library.add(name: url.lastPathComponent, fullText: trimmed)
            if !added.isEnabled {
                importError = L10n.text("Added, but switched off: up to \(KnowledgeLibrary.maxEnabled) documents can be on at once. Turn another one off to use it.")
            }
        } catch {
            importError = L10n.text("Couldn't read \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }
}
