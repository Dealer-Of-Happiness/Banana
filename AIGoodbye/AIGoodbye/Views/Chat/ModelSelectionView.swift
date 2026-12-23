//
//  ModelSelectionView.swift
//  AIGoodbye
//
//  Sheet for choosing the AI engine: built-in Apple Intelligence, a
//  downloadable on-device model, or a model on another of the user's own
//  devices (see `DeviceLink`).
//

import SwiftUI

struct ModelSelectionView: View {
    @EnvironmentObject var appState: AppState
    /// What is on disk: a finished download moves its model from
    /// "Available" to "On This Device".
    @ObservedObject private var modelManager = ModelManager.shared
    /// The user's other devices and what they offer, when "Use models
    /// from my other devices" is on.
    @ObservedObject private var link = DeviceLink.shared
    @Environment(\.dismiss) private var dismiss
    /// Bumped when the heat suggestion is answered, so it goes away.
    @State private var heatSuggestionAnswered = false
    /// The models this device cannot run are listed, but folded away.
    @State private var showsTooLarge = false

    var body: some View {
        NavigationStack {
            List {
                heatSuggestionSection
                builtInSection
                otherDevicesSections
                installedSection
                availableSection
                tooLargeSection
                moreSection
            }
            .navigationTitle("Choose AI Model")
            .navigationBarTitleDisplayMode(.inline)
            // Nothing is confirmed here: tapping a model chooses it and
            // closes the sheet, so the bar only needs a way out.
            .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        // The unavailable row tells people to turn Apple Intelligence on in
        // Settings; when they come back having done it, the row must say so.
        // (A flip to available also moves a selection that could not answer
        // yet - see `ChatEngine.adoptAppleIntelligenceIfNothingDownloaded`.)
        .onAppear {
            appState.engine.appleIntelligence.refreshAvailability()
            // Bonjour's last word may be from before the app was put
            // away; look again so "Connected" is true when it is shown.
            link.client.refresh()
            // Sizes on disk are cached; a download paused elsewhere
            // should read "Paused" here.
            modelManager.refreshDiskState()
        }
    }

    // MARK: - Sections

    /// The selected model has made the device hot several times lately:
    /// say so here, where models are chosen, and offer the next smaller
    /// one. Answered either way, the suggestion goes away until the model
    /// earns it again.
    @ViewBuilder
    private var heatSuggestionSection: some View {
        let current = appState.engine.selectedModel
        if !heatSuggestionAnswered, let smaller = HeatHistory.suggestion(for: current) {
            Section {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                        Image(systemName: "thermometer.high")
                            .foregroundStyle(DS.Palette.warning)
                            .accessibilityHidden(true)
                        Text("\(current.name) has made this device hot several times lately. \(smaller.name) is smaller and runs cooler.")
                            .font(DS.TextRole.detail.font)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    DSFlow {
                        Button {
                            HeatHistory.clear(modelId: current.id)
                            appState.engine.switchToSmallerModel(smaller)
                            dismiss()
                        } label: {
                            Text("Switch to \(smaller.name)")
                        }
                        .buttonStyle(.dsSecondary(.compact))

                        Button {
                            HeatHistory.clear(modelId: current.id)
                            heatSuggestionAnswered = true
                        } label: {
                            Text("Keep \(current.name)")
                        }
                        .buttonStyle(.dsQuiet)
                    }
                }
                .padding(.vertical, DS.Space.xs)
            } header: {
                Text("This device ran hot")
            }
        }
    }

    private var builtInSection: some View {
        Section {
            // Unavailable, the row says why and cannot be chosen.
            row(for: AIModel.appleIntelligence)
        } header: {
            Text("Built In")
        }
    }

    /// Models on the user's other devices: one section per device, under
    /// its name, with the network symbol on every row so nobody takes
    /// one for a model on this device.
    private var otherDevicesSections: some View {
        ForEach(link.servingDevices) { peer in
            Section {
                if peer.models.isEmpty {
                    Text("\(peer.name) offers no model yet. Download one in AiGoodbye there.")
                        .dsText(.support)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(peer.models) { info in
                    remoteRow(info, on: peer)
                }
            } header: {
                Label(peer.name, systemImage: "network")
                    .accessibilityLabel(Text(L10n.text("On \(peer.name)")))
            } footer: {
                Text("Answered on \(peer.name). Your question and the answer travel encrypted between your own devices on your local network. Memory, documents and the answers the app gives itself stay on this device.")
            }
        }
    }

    private func remoteRow(_ info: DeviceLinkModelInfo, on peer: DeviceLinkPeer) -> some View {
        let model = DeviceLinkClient.model(for: info, peer: peer)
        return ModelRow(
            name: info.name,
            guide: model.shortDescription,
            facts: ModelRow.facts(for: model),
            status: .onAnotherDevice(deviceName: peer.name, isConnected: link.client.reach[peer.id] == .connected),
            isSelected: appState.engine.selectedModel.id == model.id,
            details: [model.fullDescription],
            actions: ModelRow.Actions(select: {
                appState.engine.select(model)
                dismiss()
            })
        )
    }

    /// Downloaded and ready: what can be chosen without waiting.
    @ViewBuilder
    private var installedSection: some View {
        let models = choices.filter { $0.fitsThisDevice() && $0.isDownloaded }
        if !models.isEmpty {
            Section {
                ForEach(models) { model in
                    row(for: model)
                }
            } header: {
                Text("On This Device")
            } footer: {
                // The storage question, answered where models are chosen:
                // what they take together. Deleting is in Settings.
                Text("Models on this device use \(modelManager.formattedTotalSize).")
            }
        }
    }

    @ViewBuilder
    private var availableSection: some View {
        let models = choices.filter { $0.fitsThisDevice() && !$0.isDownloaded }
        if !models.isEmpty {
            Section {
                ForEach(models) { model in
                    row(for: model)
                }
            } header: {
                Text("Available to Download")
            } footer: {
                Text("Models download once and then work fully offline. You can delete them anytime in Settings.")
            }
        }
    }

    /// The models too large for this device: listed, so nobody goes
    /// looking for the Pro model the store page mentions, but folded
    /// away. With ten models, a 4 GB phone would otherwise scroll past a
    /// column of greyed-out 12 GB models to reach its own.
    @ViewBuilder
    private var tooLargeSection: some View {
        let models = choices.filter { !$0.fitsThisDevice() }
        if !models.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $showsTooLarge) {
                    ForEach(models) { model in
                        row(for: model)
                    }
                } label: {
                    HStack(spacing: DS.Space.s) {
                        Text(DeviceCapability.tooLargeText)
                            .dsText(.body)
                        Spacer(minLength: DS.Space.s)
                        DSBadge(Text(verbatim: "\(models.count)"), tint: .neutral)
                    }
                    .frame(minHeight: DS.Size.touchTarget - DS.Space.l)
                }
            }
        }
    }

    /// The two ways to more models than the catalog has.
    private var moreSection: some View {
        Section {
            // Where people look for more models; it used to live only under
            // Settings > Manage Storage > Your Models.
            NavigationLink {
                AddCustomModelView()
            } label: {
                DSSettingsRow("Add a Model from Hugging Face", systemImage: "plus")
            }
            // Where the feature is found by someone who has not set it up.
            if link.servingDevices.isEmpty {
                NavigationLink {
                    DevicesView()
                } label: {
                    DSSettingsRow("Use a Model on Another Device of Yours", systemImage: "network")
                }
            }
        } footer: {
            if link.servingDevices.isEmpty {
                Text("A large model on your own Mac can answer for this device, over your local network.")
            }
        }
    }

    /// Every downloadable model, including the ones too large for this
    /// device. Legacy models only when they are still on disk.
    private var choices: [AIModel] {
        // Mac models are listed on a Mac, folded away when this one is too
        // small (they show what a bigger Mac gets); on iPhone and iPad only
        // when they fit.
        let models = AIModel.allModels.filter { model in
            if model.isLegacy, !model.isDownloaded { return false }
            if model.isMacClass, !DeviceCapability.isMac, !model.fitsThisDevice(), !model.isDownloaded { return false }
            return true
        }
        // The Recommended model first: on a 12 GB phone the catalog order
        // put the 8B Pro above it, so the first thing offered was the
        // slowest, largest download.
        let recommendedId = AIModel.recommendedDownloadModel.id
        return models.filter { $0.id == recommendedId } + models.filter { $0.id != recommendedId }
    }

    // MARK: - Rows

    private func row(for model: AIModel) -> some View {
        CatalogModelRow(
            model: model,
            engine: appState.engine,
            isSelected: appState.engine.selectedModel.id == model.id,
            notice: notice(for: model),
            onSelect: {
                appState.engine.select(model)
                dismiss()
            }
        )
    }

    /// A limitation worth knowing before choosing: Apple Intelligence does
    /// not speak every language the app does.
    private func notice(for model: AIModel) -> String? {
        guard model.backend == .appleIntelligence,
              let language = appState.engine.appleIntelligence.unsupportedLanguageName else { return nil }
        return L10n.text("Doesn't support \(language)")
    }
}

#Preview {
    ModelSelectionView()
        .environmentObject(AppState())
}
