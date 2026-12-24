//
//  ProjectInstructionsEditor.swift
//  AIGoodbye
//
//  The instructions of a project: what it is about and how the AI should
//  answer in it. A page of its own, because a real brief needs room, with
//  examples to tap for someone who has never written one. Saved on leaving,
//  however the page is left.
//

import SwiftUI

struct ProjectInstructionsEditor: View {
    let folderId: UUID
    let projectName: String
    /// Called after a save that changed something.
    var onSaved: () -> Void = {}
    /// Called when saving failed, with what to tell the user. The page may
    /// already be gone by then (it saves on leaving), so the screen under
    /// it shows the message.
    var onSaveFailed: (String) -> Void = { _ in }

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var text = ""
    @State private var didLoad = false
    /// Whether the saved text fits the selected model whole.
    @State private var isCutForModel = false
    @FocusState private var isFocused: Bool

    /// Starting points, in the app's language. Tapping one writes it into
    /// the editor, where it is meant to be changed.
    static var examples: [String] {
        [
            L10n.text("Always answer in formal German."),
            L10n.text("You are helping me plan a kitchen renovation. My budget is ..."),
            L10n.text("Explain things as if I were twelve years old.")
        ]
    }

    var body: some View {
        Form {
            Section {
                // A field that grows with the text, as the persona editor's
                // does: the page scrolls, not a box inside the page.
                TextField(
                    L10n.text("What is this project about? How should the AI answer here?"),
                    text: $text,
                    axis: .vertical
                )
                .lineLimit(8...)
                .focused($isFocused)
                .accessibilityLabel(Text("Instructions"))
                .accessibilityIdentifier("project-instructions-editor")
                .onChange(of: text) { _, new in
                    let clamped = ProjectInstructionsDraft.clamped(new)
                    if clamped != new { text = clamped }
                }
            } header: {
                Text("Every chat in this project follows what you write here.")
                    .textCase(nil)
            } footer: {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    // A count, so the smallest type will do; it turns to
                    // the warning colour near the limit.
                    Text("\(ProjectInstructionsDraft.count(text)) of \(ProjectInstructionsDraft.limit) characters")
                        .font(DS.TextRole.meta.font)
                        .foregroundStyle(ProjectInstructionsDraft.isNearLimit(text) ? DS.Palette.warning : DS.Palette.textSecondary)
                        .monospacedDigit()
                        .accessibilityIdentifier("project-instructions-count")
                    if isCutForModel {
                        DSBanner(.warning, message: Text("Too long for the model that is selected now: it reads only the beginning. The preview on the project's page shows where it stops."))
                    }
                }
            }

            Section {
                ForEach(Self.examples, id: \.self) { example in
                    Button {
                        text = ProjectInstructionsDraft.adding(example, to: text)
                    } label: {
                        DSSettingsRow(title: Text(example), systemImage: "plus")
                            .multilineTextAlignment(.leading)
                    }
                    // The example itself, as before the row had a tile.
                    .accessibilityLabel(Text(example))
                    .accessibilityHint(Text("Adds this example to the instructions"))
                }
            } header: {
                Text("Examples")
            } footer: {
                Text("Tap one to start with it, then change it to fit. Short and concrete works best.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Instructions")
        .dsFittedBarTitle("Instructions")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The shared confirm button of a page that edits. The system's
            // back button leaves too, and both save (see `onDisappear`).
            DSConfirmToolbarItem("Done") {
                isFocused = false
                dismiss()
            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            text = ProjectStore.shared.settings(for: folderId).instructions
            checkLength()
        }
        // Leaving by Done, by the back button, by swiping the sheet away,
        // or by leaving the app: all of them save.
        .onDisappear(perform: save)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { save() }
        }
        .task(id: text) {
            // Not on every keystroke: the check builds the whole prompt.
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            checkLength()
        }
    }

    private func save() {
        let saved = ProjectStore.shared.settings(for: folderId).instructions
        guard didLoad, ProjectInstructionsDraft.differs(text, from: saved) else { return }
        do {
            try ProjectStore.shared.setInstructions(text, for: folderId)
            onSaved()
        } catch {
            onSaveFailed(error.localizedDescription)
        }
    }

    /// Would the model selected now read these instructions whole? Asked of
    /// `PromptBuilder` itself, with the text as it stands in the editor.
    private func checkLength() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isCutForModel = false
            return
        }
        let model = appState.engine.selectedModel
        let input = PromptBuilder.Input(
            question: "",
            appLanguage: appState.settings.appLanguage,
            tier: PromptBuilder.Tier.tier(for: model),
            windowTokens: ProjectPromptPreview.windowTokens(for: model, requested: appState.settings.contextWindow),
            project: PromptBuilder.Project(id: folderId, name: projectName, instructions: trimmed))
        isCutForModel = PromptBuilder.build(input).cut.contains(.projectInstructions)
    }
}
