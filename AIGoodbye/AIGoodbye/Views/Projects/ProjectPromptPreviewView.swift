//
//  ProjectPromptPreviewView.swift
//  AIGoodbye
//
//  "Preview what the AI reads": the text a model is really given in a chat
//  of this project, built by the code the chat uses, for a question the
//  owner can type. It is here so that nobody has to take the app's word
//  for it that the instructions, the notes and the files are used.
//

import SwiftUI

struct ProjectPromptPreviewView: View {
    let folderId: UUID
    let projectName: String

    @EnvironmentObject private var appState: AppState
    @ObservedObject private var projects = ProjectStore.shared
    @ObservedObject private var memory = MemoryStore.shared
    @ObservedObject private var personas = PersonaStore.shared

    @State private var question = ""
    @State private var result: ProjectPromptPreview.Result?
    /// The passages `DocumentIndex` finds in the project's files for the
    /// question; nil when none fits or there are no files.
    @State private var passages: String?

    /// Everything the preview depends on. When it changes, it is rebuilt.
    private struct Key: Equatable {
        var question: String
        var settings: ProjectSettings
        var facts: [MemoryFact]
        var memoryOn: Bool
        var persona: UUID?
        var model: String
        var language: AppLanguage
        var window: Int
    }

    private var key: Key {
        Key(
            question: question,
            settings: projects.settings(for: folderId),
            facts: memory.factsVisible(inProject: folderId),
            memoryOn: memory.isEnabled,
            persona: personas.selectedId,
            model: appState.engine.selectedModel.id,
            language: appState.settings.appLanguage,
            window: appState.settings.contextWindow)
    }

    private var documents: [ProjectDocument] {
        projects.settings(for: folderId).documents
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                TextField(L10n.text("Type a question to try it"), text: $question, axis: .vertical)
                    .lineLimit(1...3)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("project-preview-question")
                Text("Notes that are not pinned and passages from files are added when they fit the question.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let result {
                block(
                    title: L10n.text("At the start of every chat"),
                    text: result.system,
                    identifier: "project-preview-system")

                block(
                    title: L10n.text("With your question"),
                    text: result.turnNote ?? L10n.text("Nothing is added to this question."),
                    isPlaceholder: result.turnNote == nil,
                    identifier: "project-preview-note")

                if !documents.isEmpty {
                    block(
                        title: L10n.text("From this project's files"),
                        text: passages ?? (question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? L10n.text("Type a question above to see which passages go with it.")
                            : L10n.text("No passage in the files fits this question, so none is added.")),
                        isPlaceholder: passages == nil,
                        identifier: "project-preview-files")
                }

                ForEach(warnings(for: result), id: \.self) { warning in
                    Label {
                        Text(warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.footnote)
                }

                Text("Built for the model that is selected now: \(appState.engine.selectedModel.name).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
        .task(id: key) {
            await rebuild()
        }
    }

    /// A titled box of text exactly as the model gets it: set apart so it
    /// reads as a quotation, selectable so it can be copied into a bug
    /// report. In the text face, not a monospaced one: on a phone that
    /// broke the prompt into lines of four words.
    private func block(title: String, text: String, isPlaceholder: Bool = false, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.footnote)
                .foregroundStyle(isPlaceholder ? .secondary : .primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityIdentifier(identifier)
        }
    }

    private func warnings(for result: ProjectPromptPreview.Result) -> [String] {
        var list: [String] = []
        if result.memoryIsOff {
            list.append(L10n.text("Memory is switched off, so the project's notes are not read. Turn it on in Settings, under Memory."))
        }
        if result.instructionsCut {
            list.append(L10n.text("The instructions are too long for this model. It reads only the beginning, as shown above."))
        }
        if result.pinnedFactsCut {
            list.append(L10n.text("Not every pinned note fits for this model. Unpin the ones that matter less."))
        }
        if result.projectFactsLeftOut > 0, !result.memoryIsOff {
            list.append(L10n.text("\(result.projectFactsLeftOut) of this project's notes are not read with this question, because they are not pinned and do not fit it."))
        }
        return list
    }

    private func rebuild() async {
        // Typing settles first: the notes are matched against the question
        // and the files are searched for it.
        if !question.isEmpty {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
        }
        let model = appState.engine.selectedModel
        let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
        result = ProjectPromptPreview.make(
            question: asked,
            folder: (id: folderId, name: projectName),
            appLanguage: appState.settings.appLanguage,
            model: model,
            windowTokens: ProjectPromptPreview.windowTokens(for: model, requested: appState.settings.contextWindow))

        let ids = documents.map(\.id)
        guard !ids.isEmpty, !asked.isEmpty else {
            passages = nil
            return
        }
        // As a chat of the project asks: the project's files are consulted
        // like the library's, only where a passage fits the question
        // (`ProjectStore.documentIds`).
        let found = await DocumentIndex.shared.context(for: asked, documentIds: ids, libraryIds: Set(ids))
        guard !Task.isCancelled else { return }
        passages = found
    }
}
