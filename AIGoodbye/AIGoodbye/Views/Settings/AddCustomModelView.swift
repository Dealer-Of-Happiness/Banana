//
//  AddCustomModelView.swift
//  AIGoodbye
//
//  Add any MLX model from Hugging Face by name. The repo is checked first -
//  files, size, and whether this phone has the memory for it - so the user
//  finds out before a multi-gigabyte download, not after.
//

import SwiftUI

struct AddCustomModelView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var store = CustomModelStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var isChecking = false
    @State private var candidate: CustomModelSpec?
    @State private var errorMessage: String?
    @State private var checkTask: Task<Void, Never>?

    private var canCheck: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isChecking
    }

    var body: some View {
        Form {
            Section {
                // The bar already says "Add a Model": the introduction is the
                // same card the other Settings screens open with, not a second
                // title.
                SettingsTileHeader {
                    DSIconTile("shippingbox", size: DS.Size.featureTile)
                } text: {
                    // Not a catalog repository: users paste the example as is, and
                    // a custom copy of a built-in shares its folder on disk.
                    Text("Paste a model address such as mlx-community/Llama-3.2-1B-Instruct-4bit. Only models converted for MLX will work; the mlx-community organization publishes thousands of them.")
                        .font(DS.TextRole.detail.font)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, DS.Space.xs)
            }

            Section {
                TextField("owner/model-name", text: $input)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { check() }
                    .onChange(of: input) { _, _ in
                        candidate = nil
                        errorMessage = nil
                    }
                    .accessibilityLabel(Text("Hugging Face model"))
            } header: {
                Text("Hugging Face model")
                    .foregroundStyle(DS.Palette.textSecondary)
            }

            if let candidate {
                found(candidate)
            } else {
                // The screen's one main action until a model is found;
                // then adding it is. In a row of the form, not on the
                // page behind it: there a disabled button's fill is the
                // page's own grey and only its words would show.
                Section {
                    VStack(spacing: DS.Space.m) {
                        if isChecking {
                            DSLoadingRow("Checking...")
                        } else {
                            Button("Check Model") { check() }
                                .buttonStyle(.dsPrimary)
                                .disabled(!canCheck)
                        }
                        if let errorMessage {
                            DSBanner(.error, message: Text(verbatim: errorMessage))
                        }
                    }
                    .padding(.vertical, DS.Space.xs)
                }
            }

            if !store.canAddMore {
                Section {
                    DSBanner(.info, message: Text("You can keep up to \(CustomModelStore.maximumCount) added models. Remove one first."))
                        .listRowInsets(EdgeInsets(top: DS.Space.s, leading: DS.Space.s, bottom: DS.Space.s, trailing: DS.Space.s))
                }
            }
        }
        .navigationTitle(Text("Add a Model"))
        .dsFittedBarTitle(Text("Add a Model"))
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { checkTask?.cancel() }
    }

    /// What the check found, what to know before adding it, and the two
    /// ways to add it.
    @ViewBuilder
    private func found(_ candidate: CustomModelSpec) -> some View {
        Section {
            SettingsFigureRow("Model", value: candidate.repoId)
            SettingsFigureRow("Download size", value: AIModel.formattedBytes(candidate.sizeBytes))
            SettingsFigureRow(
                "Memory needed",
                value: L10n.text("About \(AIModel.workingSetGB(forModelBytes: candidate.sizeBytes)) GB")
            )
            SettingsFigureRow(
                "Images",
                value: candidate.supportsVision ? L10n.text("Supported") : L10n.text("Text only")
            )
        } header: {
            Text("Found it")
                .foregroundStyle(DS.Palette.textSecondary)
        }

        Section {
            VStack(spacing: DS.Space.m) {
                // Said before the buttons, not in a footer after them.
                DSBanner(.warning, message: Text("Community models aren't tested by us: quality, speed and language support vary, and some won't load at all. You can remove it again at any time. The one-time download comes from Hugging Face; after that the model runs offline like every other."))

                // Two buttons, not one. "Add and use" used to be the only
                // option, so adding an untested community model silently
                // replaced the model that was working - and if the new
                // one then refused to load, every message failed.
                Button("Add and Use This Model") {
                    store.add(candidate)
                    if let model = AIModel.model(withId: candidate.id) {
                        appState.engine.select(model)
                        appState.engine.approveDownload(for: model)
                        // Start the download now, with the approval. An
                        // approved-but-absent selected model used to sit
                        // until the next feature touched it - Translate
                        // or a recording summary then pulled gigabytes
                        // behind their own spinner, with no progress and
                        // no Stop. From here the chat chip shows it.
                        let engine = appState.engine
                        let chat = appState.chatViewModel
                        Task {
                            do {
                                try await engine.prepare(model)
                            } catch is CancellationError {
                                // The user stopped it; nothing to explain.
                            } catch {
                                chat.errorBanner = .init(message: error.localizedDescription, canRetry: false)
                            }
                        }
                    }
                    dismiss()
                }
                .buttonStyle(.dsPrimary)
                .disabled(!store.canAddMore)

                Button("Just Add It") {
                    store.add(candidate)
                    dismiss()
                }
                .buttonStyle(.dsSecondary)
                .disabled(!store.canAddMore)
            }
            .padding(.vertical, DS.Space.xs)
        }
    }

    private func check() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        if let repoId = HuggingFaceValidator.normalize(text) {
            // Both answered instantly, without a network round trip.
            if store.contains(repoId: repoId) {
                errorMessage = ModelValidationError.alreadyAdded.errorDescription
                return
            }
            if HuggingFaceValidator.isBuiltInRepo(repoId) {
                errorMessage = ModelValidationError.alreadyBuiltIn.errorDescription
                return
            }
        }

        checkTask?.cancel()
        errorMessage = nil
        candidate = nil
        isChecking = true
        checkTask = Task {
            // Only the live check may clear the spinner: a superseded one
            // finishing late would re-enable the button mid-request.
            defer { if !Task.isCancelled { isChecking = false } }
            do {
                let spec = try await HuggingFaceValidator.validate(text)
                guard !Task.isCancelled else { return }
                candidate = spec
            } catch let error as ModelValidationError {
                guard !Task.isCancelled else { return }
                errorMessage = error.errorDescription
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = ModelValidationError.network.errorDescription
            }
        }
    }
}
