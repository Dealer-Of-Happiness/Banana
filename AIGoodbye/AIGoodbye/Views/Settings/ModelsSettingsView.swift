//
//  ModelsSettingsView.swift
//  AIGoodbye
//
//  Settings > Model: every model in one place. Which one answers, what is
//  on this device and how much room it takes, what else can be
//  downloaded, and how to free space again.
//
//  This was "Manage Storage": a list of every model at about 170 pt each,
//  five screens long, in a row design of its own, without the size of a
//  download, the one figure the screen was for; choosing a model was a
//  sheet opened from another row of Settings. It is built from `ModelRow`
//  now, the same row as the picker's, in three groups: on this device,
//  available, and too large for it (docs-internal/DESIGN_AUDIT.md, C-13,
//  D-20).
//

import SwiftUI

struct ModelsSettingsView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        // The list observes the engine itself: `AppState` does not
        // republish it, and the checkmark has to follow the choice.
        ModelsList(engine: appState.engine, settings: appState.settings)
    }
}

private struct ModelsList: View {
    @ObservedObject var engine: ChatEngine
    @ObservedObject var settings: SettingsManager
    @ObservedObject private var modelManager = ModelManager.shared
    @ObservedObject private var customStore = CustomModelStore.shared
    /// Each model's measured speed on this device.
    @ObservedObject private var speeds = ModelSpeedStore.shared
    /// The user's other devices and what they offer, when "Use models
    /// from my other devices" is on.
    @ObservedObject private var link = DeviceLink.shared

    @State private var showDeleteConfirmation = false
    @State private var modelToDelete: AIModel?
    /// Space left on the device, read when the screen appears and after a
    /// delete - the question this screen exists to answer is "do I have room
    /// for that model?".
    @State private var freeBytes: Int64?
    /// Models this device cannot run are listed, closed: nobody should go
    /// looking for the Pro model the store page mentions and not find it.
    @State private var showsTooLarge = false

    var body: some View {
        List {
            storageSection
            onDeviceSection
            otherDevicesSections
            availableSection
            customSection
            tooLargeSection
        }
        .navigationTitle("Models")
        .navigationBarTitleDisplayMode(.inline)
        // Sizes come from cached values; refresh them once on appear rather
        // than walking gigabytes of directories on every render.
        .task {
            modelManager.refreshDiskState()
            freeBytes = Self.currentFreeBytes()
        }
        .onAppear {
            // The unavailable row tells people to turn Apple Intelligence
            // on in Settings; when they come back having done it, the row
            // must say so.
            engine.appleIntelligence.refreshAvailability()
            // Bonjour's last word may be from before the app was put
            // away; look again so "Connected" is true when it is shown.
            link.client.refresh()
        }
        .onChange(of: modelManager.revision) { _, _ in
            freeBytes = Self.currentFreeBytes()
        }
        .alert(
            deleteDialogTitle,
            isPresented: $showDeleteConfirmation,
            presenting: modelToDelete
        ) { model in
            Button("Delete", role: .destructive) {
                modelManager.deleteModel(model)
                engine.modelWasDeleted(model)
                // Its speed goes with it: a later download is measured anew.
                speeds.clear(modelId: model.id)
                modelToDelete = nil
            }

            Button("Cancel", role: .cancel) {
                modelToDelete = nil
            }
        } message: { model in
            Text(deleteDialogMessage(for: model))
        }
    }

    // MARK: - Which models go where

    /// The catalog as this device lists it: legacy models only while they
    /// are still on disk; Mac models on a Mac, and elsewhere only when
    /// they fit or have files to delete.
    private var catalog: [AIModel] {
        AIModel.builtInModels.filter { model in
            guard model.backend == .mlx else { return false }
            let hasFiles = modelManager.downloadedSizeBytes(for: model) > 0
            if model.isLegacy, !hasFiles { return false }
            if model.isMacClass, !DeviceCapability.isMac, !model.fitsThisDevice(), !hasFiles { return false }
            return true
        }
    }

    /// With files on this device, finished or not: even a model too
    /// large to run stays here while it has files, so they can be deleted.
    private func isOnDevice(_ model: AIModel) -> Bool {
        modelManager.isModelDownloaded(model) || modelManager.downloadedSizeBytes(for: model) > 0
    }

    private var onDevice: [AIModel] {
        catalog.filter(isOnDevice)
    }

    /// The Recommended model first: on a 12 GB phone the catalog order put
    /// the 8B Pro above it, so the first thing offered was the slowest,
    /// largest download.
    private var available: [AIModel] {
        let models = catalog.filter { !isOnDevice($0) && $0.fitsThisDevice() }
        let recommendedId = AIModel.recommendedDownloadModel.id
        return models.filter { $0.id == recommendedId } + models.filter { $0.id != recommendedId }
    }

    private var tooLarge: [AIModel] {
        catalog.filter { !isOnDevice($0) && !$0.fitsThisDevice() }
    }

    // MARK: - Storage

    private var storageSection: some View {
        Section {
            SettingsValueRow(
                "Total Space Used",
                systemImage: "internaldrive",
                value: Text(verbatim: modelManager.formattedTotalSize)
            )

            if let freeBytes {
                // Naming the device it runs on: "iPhone" was wrong on iPad and Mac.
                SettingsValueRow(
                    title: Text(verbatim: freeHereText),
                    systemImage: "externaldrive.badge.checkmark",
                    value: Text(verbatim: AIModel.formattedBytes(freeBytes))
                )
            }

            // A short title beside the switch ("Download over Wi-Fi
            // Only" broke after "Wi-"), with the whole of it for VoiceOver.
            SettingsSwitchRow(
                "Wi-Fi Only",
                systemImage: "wifi",
                // No size range: the largest models for a Mac are twenty
                // times the smallest for a phone.
                detail: Text("Models are several gigabytes each, so downloading over Wi-Fi is recommended."),
                detailBelow: true,
                isOn: $settings.wifiOnlyDownloads
            )
            .accessibilityLabel(Text("Download over Wi-Fi Only"))
        }
    }

    private var freeHereText: String {
        switch DeviceCapability.kind {
        case .iPhone: L10n.text("Free on this iPhone")
        case .iPad: L10n.text("Free on this iPad")
        case .mac: L10n.text("Free on this Mac")
        }
    }

    // MARK: - On this device

    private var onDeviceSection: some View {
        Section {
            // Apple Intelligence is part of the system: nothing to
            // download or delete, and listed whether or not it can be
            // used, with the reason when it cannot (`CatalogModelRow`).
            row(for: AIModel.appleIntelligence)

            ForEach(onDevice) { model in
                row(for: model)
                    .modifier(DeleteActions(
                        title: modelManager.isModelDownloaded(model) ? "Delete" : "Remove",
                        isDisabled: isBusy(for: model)
                    ) {
                        modelToDelete = model
                        showDeleteConfirmation = true
                    })
            }
        } header: {
            Text("On This Device")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            if !onDevice.isEmpty {
                Text("Swipe a model to delete it. Deleting frees space immediately; the model can be downloaded again.")
                    .dsText(.support)
            }
        }
    }

    // MARK: - On the user's other devices

    /// Models on the user's other devices: one section per device, under
    /// its name, so nobody takes one for a model on this device.
    private var otherDevicesSections: some View {
        ForEach(link.servingDevices) { peer in
            Section {
                if peer.models.isEmpty {
                    Text("\(peer.name) offers no model yet. Download one in AiGoodbye there.")
                        .dsText(.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(peer.models) { info in
                    let model = DeviceLinkClient.model(for: info, peer: peer)
                    ModelRow(
                        model: model,
                        status: .onAnotherDevice(
                            deviceName: peer.name,
                            isConnected: link.client.reach[peer.id] == .connected),
                        isSelected: isInUse(model),
                        actions: .init(select: { engine.select(model) })
                    )
                }
            } header: {
                Label {
                    Text(verbatim: peer.name)
                } icon: {
                    Image(systemName: "network")
                }
                .foregroundStyle(DS.Palette.textSecondary)
                .textCase(nil)
                .accessibilityLabel(Text(verbatim: L10n.text("On \(peer.name)")))
            } footer: {
                Text("Answered on \(peer.name). Your question and the answer travel encrypted between your own devices on your local network. Memory, documents and the answers the app gives itself stay on this device.")
                    .dsText(.support)
            }
        }
    }

    // MARK: - Available

    @ViewBuilder
    private var availableSection: some View {
        if !available.isEmpty {
            Section {
                ForEach(available) { model in
                    row(for: model)
                }
            } header: {
                // The picker's words for the same group of the same
                // rows: here it said "Available".
                Text("Available to Download")
                    .foregroundStyle(DS.Palette.textSecondary)
            } footer: {
                Text("Models download once and then work fully offline.")
                    .dsText(.support)
            }
        }
    }

    // MARK: - The user's own models

    private var customSection: some View {
        Section {
            // Rows and specs must line up one to one, or a swipe could
            // delete the wrong model.
            ForEach(customStore.specs) { spec in
                let model = AIModel(custom: spec)
                row(for: model)
                    // Not while it is downloading: removing mid-download
                    // orphaned the folder the transfer then refilled,
                    // gigabytes the app could no longer see or free.
                    .modifier(DeleteActions(title: "Remove", isDisabled: isBusy(for: model)) {
                        // The array can change between the render that
                        // drew this row and the swipe.
                        guard customStore.specs.contains(where: { $0.id == spec.id }), !isBusy(for: model) else { return }
                        customStore.remove(spec, engine: engine)
                    })
            }

            NavigationLink {
                AddCustomModelView()
            } label: {
                DSSettingsRow("Add a Model from Hugging Face", systemImage: "plus")
            }
        } header: {
            Text("Your Models")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Run any MLX model from Hugging Face on your device. Community models aren't tested by us, and swipe to remove deletes the download too.")
                .dsText(.support)
        }
    }

    // MARK: - Too large

    @ViewBuilder
    private var tooLargeSection: some View {
        if !tooLarge.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $showsTooLarge) {
                    ForEach(tooLarge) { model in
                        row(for: model)
                    }
                } label: {
                    DSSettingsRow(
                        title: Text(verbatim: DeviceCapability.tooLargeText),
                        systemImage: "nosign",
                        tint: .neutral,
                        value: Text(verbatim: tooLarge.count.formatted(.number.locale(L10n.locale)))
                    )
                }
            }
        }
    }

    // MARK: - Rows

    /// A model of the catalog, wired to the engine by `CatalogModelRow`:
    /// tapping it chooses it, and its Download fetches it ahead of time
    /// without choosing it.
    private func row(for model: AIModel) -> some View {
        CatalogModelRow(
            model: model,
            engine: engine,
            isSelected: isInUse(model),
            notice: notice(for: model),
            onSelect: { engine.select(model) }
        )
    }

    /// Whether answers come from this model. Not Apple Intelligence where
    /// it cannot run: on a new install it is the engine's choice until the
    /// user picks a model, and a row cannot be both in use and unavailable.
    private func isInUse(_ model: AIModel) -> Bool {
        guard engine.selectedModel.id == model.id else { return false }
        return model.backend != .appleIntelligence || engine.appleIntelligence.isAvailable
    }

    /// A limitation worth knowing before choosing: Apple Intelligence does
    /// not speak every language the app does.
    private func notice(for model: AIModel) -> String? {
        guard model.backend == .appleIntelligence,
              let language = engine.appleIntelligence.unsupportedLanguageName else { return nil }
        return L10n.text("Doesn't support \(language)")
    }

    /// True while the engine is downloading or preparing this model.
    ///
    /// Keyed on the model being loaded, not on the selection: a vision
    /// download borrowed by a photo while Apple Intelligence is selected, and
    /// the "Preparing" phase after the bytes landed, both had Delete enabled -
    /// and deleting then either reverted silently when the transfer finished
    /// or triggered a full, invisible re-download from the loader's retry.
    private func isBusy(for model: AIModel) -> Bool {
        engine.mlx.loadingModelId == model.id
    }

    // MARK: - Helpers

    private func onDiskSize(for model: AIModel) -> String {
        AIModel.formattedBytes(modelManager.downloadedSizeBytes(for: model))
    }

    /// Off the cached disk state on purpose: it is one cheap volume query.
    private static func currentFreeBytes() -> Int64? {
        try? URL.documentsDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    private var deleteDialogTitle: String {
        if let model = modelToDelete {
            return L10n.text("Delete \(model.name)?")
        }
        return L10n.text("Delete Model?")
    }

    private func deleteDialogMessage(for model: AIModel) -> String {
        let size = onDiskSize(for: model)
        if engine.selectedModel.id == model.id {
            return L10n.text("This frees \(size) right away. \(model.name) is your current model, so it will be re-downloaded the next time you use it.")
        }
        return L10n.text("This frees \(size) right away. You can download \(model.name) again anytime.")
    }
}

/// Delete (or Remove) as a swipe and in the row's menu, and so as a
/// VoiceOver action of the row. The word was a red text button on every
/// row before, at 3.6:1 on white.
private struct DeleteActions: ViewModifier {
    let title: LocalizedStringKey
    let isDisabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !isDisabled {
                    Button(role: .destructive, action: action) {
                        Label(title, systemImage: "trash")
                    }
                }
            }
            .contextMenu {
                Button(role: .destructive, action: action) {
                    Label(title, systemImage: "trash")
                }
                .disabled(isDisabled)
            }
    }
}

#Preview {
    NavigationStack {
        ModelsSettingsView()
    }
    .environmentObject(AppState())
}
