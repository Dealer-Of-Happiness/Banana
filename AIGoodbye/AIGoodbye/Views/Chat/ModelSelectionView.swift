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
    @ObservedObject private var modelManager = ModelManager.shared
    /// Each model's measured speed on this device, shown once it has
    /// answered here.
    @ObservedObject private var speeds = ModelSpeedStore.shared
    /// The user's other devices and what they offer, when "Use models
    /// from my other devices" is on.
    @ObservedObject private var link = DeviceLink.shared
    @Environment(\.dismiss) private var dismiss
    /// Bumped when the heat suggestion is answered, so it goes away.
    @State private var heatSuggestionAnswered = false
    /// Lines the download control up with the row text, past the checkmark
    /// column; scaled so it stays aligned at large text sizes.
    @ScaledMetric(relativeTo: .body) private var checkmarkIndent: CGFloat = 29
    /// Rows whose full description is open.
    @State private var expandedIds: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                heatSuggestionSection
                builtInSection
                otherDevicesSections
                downloadableSection
                if link.servingDevices.isEmpty { otherDevicesInvitation }
            }
            .navigationTitle("Choose AI Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // Icon and title: iPhone Duo shows only icons in its
                    // vertical bar, so a text-only Done would not appear.
                    Button("Done", systemImage: "checkmark") {
                        dismiss()
                    }
                }
            }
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
                Label {
                    Text("\(current.name) has made this device hot several times lately. \(smaller.name) is smaller and runs cooler.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "thermometer.high")
                        .foregroundStyle(.orange)
                }
                .font(.subheadline)

                Button {
                    HeatHistory.clear(modelId: current.id)
                    appState.engine.switchToSmallerModel(smaller)
                    dismiss()
                } label: {
                    Text("Switch to \(smaller.name)")
                        .frame(minHeight: 44)
                }

                Button {
                    HeatHistory.clear(modelId: current.id)
                    heatSuggestionAnswered = true
                } label: {
                    Text("Keep \(current.name)")
                        .frame(minHeight: 44)
                }
            } header: {
                Text("This device ran hot")
            }
        }
    }

    private var builtInSection: some View {
        Section {
            if appState.engine.appleIntelligence.isAvailable {
                modelRow(for: AIModel.appleIntelligence)
            } else {
                unavailableRow
            }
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
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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

    /// Where the feature is found by someone who has not set it up.
    private var otherDevicesInvitation: some View {
        Section {
            NavigationLink {
                DevicesView()
            } label: {
                Label("Use a model on another device of yours", systemImage: "network")
            }
        } footer: {
            Text("A large model on your own Mac can answer for this device, over your local network.")
        }
    }

    private func remoteRow(_ info: DeviceLinkModelInfo, on peer: DeviceLinkPeer) -> some View {
        let model = DeviceLinkClient.model(for: info, peer: peer)
        let isSelected = appState.engine.selectedModel.id == model.id
        let isConnected = link.client.reach[peer.id] == .connected
        let status = isConnected ? L10n.text("Connected") : L10n.text("Not found on this network right now")
        return Button {
            appState.engine.select(model)
            dismiss()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.body.bold())
                    .foregroundStyle(.blue)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(info.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(model.shortDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.size)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        // Told apart by shape as well as by color.
                        Image(systemName: isConnected ? "network" : "network.slash")
                            .foregroundStyle(isConnected ? Color.green : Color.orange)
                        Text(status)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                }

                Spacer(minLength: 0)

                Image(systemName: "network")
                    .foregroundStyle(.blue)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(remoteAccessibilityLabel(info, model: model, peer: peer, status: status, isSelected: isSelected)))
    }

    private func remoteAccessibilityLabel(
        _ info: DeviceLinkModelInfo, model: AIModel, peer: DeviceLinkPeer, status: String, isSelected: Bool
    ) -> String {
        var parts = [info.name, model.shortDescription, model.size, status]
        if info.supportsVision { parts.append(L10n.text("Can look at pictures")) }
        if isSelected { parts.append(L10n.text("Currently selected")) }
        return parts.joined(separator: ", ")
    }

    private var downloadableSection: some View {
        Section {
            ForEach(downloadableChoices) { model in
                modelRow(for: model)
            }

            // Where people look for more models; it used to live only under
            // Settings > Manage Storage > Your Models.
            NavigationLink {
                AddCustomModelView()
            } label: {
                Label("Add a model from Hugging Face", systemImage: "plus.circle")
            }
        } header: {
            Text("Downloadable")
        } footer: {
            Text("Models download once and then work fully offline. You can delete them anytime in Settings.")
        }
    }

    /// Every downloadable model, including the ones too large for this
    /// device - shown disabled with the reason, so nobody goes looking for
    /// the Pro model the store page mentions. Legacy models only when they
    /// are still on disk.
    private var downloadableChoices: [AIModel] {
        // Mac models are listed on a Mac, disabled when this one is too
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
        // Then everything this device can run, then the ones it can't: with
        // ten models, a 4 GB phone would otherwise scroll past a column of
        // greyed-out 12 GB models to reach its own.
        let recommendedId = AIModel.recommendedDownloadModel.id
        let others = models.filter { $0.id != recommendedId }
        return models.filter { $0.id == recommendedId }
            + others.filter { $0.fitsThisDevice() }
            + others.filter { !$0.fitsThisDevice() }
    }

    // MARK: - Rows

    private func modelRow(for model: AIModel) -> some View {
        let isSelected = appState.engine.selectedModel.id == model.id
        let fits = model.fitsThisDevice()
        let isExpanded = expandedIds.contains(model.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Button {
                    appState.engine.select(model)
                    dismiss()
                } label: {
                    ModelChoiceRow(
                        model: model, isSelected: isSelected, fits: fits,
                        notice: notice(for: model), speed: speeds.speed(for: model.id)
                    )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!fits)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(accessibilityLabel(for: model, isSelected: isSelected, fits: fits))

                // The catalog's long description ("Requires a phone with
                // 12 GB of RAM... slower than the 2B model") is the only
                // place "Pro" is explained; it was translated and never shown.
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if isExpanded { expandedIds.remove(model.id) } else { expandedIds.insert(model.id) }
                    }
                } label: {
                    Image(systemName: isExpanded ? "info.circle.fill" : "info.circle")
                        .foregroundStyle(.blue)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Details"))
                .accessibilityAddTraits(isExpanded ? [.isSelected] : [])
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.fullDescription)
                    // In plain words, for someone who does not want to
                    // read about bits and parameters.
                    Text(model.guideGoodAt)
                    Text(model.guideNotFor)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, checkmarkIndent)
            }

            // A sibling of the row's button, not inside it: a button nested
            // in another button's label fires both.
            if fits, model.backend == .mlx,
               !model.isDownloaded || appState.engine.mlx.loadingModelId == model.id {
                ModelDownloadControl(model: model, engine: appState.engine)
                    .padding(.leading, checkmarkIndent)
            }
        }
    }

    /// Shown when Apple Intelligence is not usable on this device. Not tappable.
    private var unavailableRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Apple Intelligence")
                    .font(.headline)
                Text(unavailabilityReason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Apple Intelligence, unavailable. \(unavailabilityReason)")
    }

    private var unavailabilityReason: String {
        if case .unavailable(let reason) = appState.engine.appleIntelligence.availability {
            return reason
        }
        return ""
    }

    /// A limitation worth knowing before choosing: Apple Intelligence does
    /// not speak every language the app does.
    private func notice(for model: AIModel) -> String? {
        guard model.backend == .appleIntelligence,
              let language = appState.engine.appleIntelligence.unsupportedLanguageName else { return nil }
        return L10n.text("Doesn't support \(language)")
    }

    // MARK: - Accessibility

    private func accessibilityLabel(for model: AIModel, isSelected: Bool, fits: Bool) -> String {
        var parts: [String] = [model.name, model.shortDescription, model.size, model.memoryRequired]
        if let notice = notice(for: model) {
            parts.append(notice)
        }
        // The honest line and how fast it has been on this device: the
        // same lines the row shows.
        parts.append(model.guideLine)
        if let speed = speeds.speed(for: model.id) {
            parts.append(ModelSpeedStore.spokenSummary(for: speed))
        }
        if !fits {
            parts.append(DeviceCapability.tooLargeText)
            return parts.joined(separator: ", ")
        }
        if model.id == AIModel.recommendedDownloadModel.id {
            parts.append(L10n.text("Recommended"))
        }
        if isSelected {
            parts.append(L10n.text("Currently selected"))
        }
        if model.backend == .mlx {
            parts.append(model.isDownloaded
                ? L10n.text("Downloaded")
                : L10n.text("Not downloaded") + ", " + L10n.text("Downloads on first use"))
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Model Choice Row

private struct ModelChoiceRow: View {
    let model: AIModel
    let isSelected: Bool
    /// False for a model this device can never run: shown, but not choosable.
    var fits: Bool = true
    var notice: String?
    /// Measured on this device; nil until the model has answered here.
    var speed: ModelSpeed?

    private var isRecommended: Bool {
        model.id == AIModel.recommendedDownloadModel.id
    }

    private var nameText: some View {
        Text(model.name)
            .font(.headline)
            .foregroundStyle(fits ? Color.primary : Color.secondary)
    }

    private var recommendedBadge: some View {
        Text("Recommended")
            .font(.caption2.bold())
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.blue.opacity(0.15)))
            .overlay(Capsule().strokeBorder(Color.blue, lineWidth: 1))
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // Selection indicator on the leading edge. Kept in the layout even
            // when hidden so all rows align.
            Image(systemName: "checkmark")
                .font(.body.bold())
                .foregroundStyle(.blue)
                .opacity(isSelected ? 1 : 0)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                // Name and badge on one line when they fit; otherwise the
                // badge goes underneath, rather than squeezing a name like
                // "Qwen3.5 Vision 2B" onto two lines beside it.
                if isRecommended {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            nameText
                            recommendedBadge
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            nameText
                            recommendedBadge
                        }
                    }
                } else {
                    nameText
                }

                Text(model.shortDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("\(model.size) - \(model.memoryRequired)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                // The honest line: what this size of model does well, and
                // the catch. One line here; the info button has the rest.
                Text(model.guideLine)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                // Measured here, not promised: shown only once the model
                // has answered on this device.
                if let speed {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "speedometer")
                            .foregroundStyle(.blue)
                        Text(ModelSpeedStore.summary(for: speed))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                }

                HStack(spacing: 6) {
                    ForEach(model.capabilities, id: \.self) { capability in
                        Image(systemName: capability.icon)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityHidden(true)

                if let notice {
                    Label {
                        Text(notice)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.caption)
                }

                if !fits {
                    Label {
                        Text(DeviceCapability.tooLargeText)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "nosign")
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                } else if model.backend == .mlx && !model.isDownloaded {
                    // Colour on the icon only: orange caption text on white
                    // is about 2:1, unreadable for low vision.
                    // One sentence that wraps as a paragraph: two Texts side
                    // by side squeezed each other into narrow columns in
                    // longer languages.
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "arrow.down.circle")
                            .foregroundStyle(.orange)
                        Text(L10n.text("Not downloaded") + " · " + L10n.text("Downloads on first use"))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                }
            }

            Spacer(minLength: 0)

            if model.isDownloaded {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Download Control

/// "Download" for a model that is not on this device yet, with its progress
/// and any failure shown in place. Never changes the selection: this is for
/// fetching a model ahead of time - the vision model before a trip, the Pro
/// model on home Wi-Fi - not for switching to it. Used by the picker and by
/// the storage screen.
struct ModelDownloadControl: View {
    let model: AIModel
    @ObservedObject var engine: ChatEngine
    @State private var errorMessage: String?
    /// The next smaller model that fits, when the failure was memory.
    @State private var smallerAlternative: AIModel?

    private var mlx: MLXService { engine.mlx }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if mlx.loadingModelId == model.id {
                progress
            } else if !model.isDownloaded {
                Button {
                    startDownload()
                } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                // "Download" alone, ten times down the list, tells a
                // VoiceOver user nothing about which model each one fetches.
                .accessibilityLabel(Text("Download \(model.name), \(model.size)"))
                // One model moves at a time: starting a load now would cancel
                // whatever is loading, or pull the weights out from under an
                // answer being written.
                .disabled(mlx.isBusy)
            }

            if let errorMessage {
                Label {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .font(.caption)
            }

            // The way on from "does not fit": the model the message names,
            // as a button, instead of a hunt through the list for it.
            if let smallerAlternative {
                Button {
                    engine.switchToSmallerModel(smallerAlternative)
                    errorMessage = nil
                    self.smallerAlternative = nil
                } label: {
                    Label("Use \(smallerAlternative.name) instead", systemImage: "arrow.down.right.circle")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private var progress: some View {
        if mlx.isPreparingModel && !mlx.isDownloading {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Preparing \(model.name)...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: mlx.downloadProgress)
                Text(progressText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if mlx.isWaitingForWiFi {
                    Text("Waiting for Wi-Fi. Connect to Wi-Fi, or turn off \"Download over Wi-Fi only\" in Settings.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if mlx.isDownloadStalled {
                    Text("Download stalled. Check your internet connection.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var progressText: String {
        if mlx.totalDownloadBytes > 1, mlx.downloadedBytes > 0 {
            let done = AIModel.formattedBytes(mlx.downloadedBytes)
            let total = AIModel.formattedBytes(mlx.totalDownloadBytes)
            return L10n.text("Downloading \(model.name) · \(done) of \(total)")
        }
        return L10n.text("Downloading...")
    }

    private func startDownload() {
        errorMessage = nil
        smallerAlternative = nil
        let engine = self.engine
        let model = self.model
        engine.approveDownload(for: model)
        Task {
            do {
                try await engine.prepare(model)
                // Fetched ahead of time, not chosen: don't keep gigabytes of
                // weights resident for a model nothing is using.
                engine.releaseBorrowedVisionModel(model)
            } catch is CancellationError {
                // Stopped on purpose; nothing to explain.
            } catch {
                errorMessage = error.localizedDescription
                smallerAlternative = engine.smallerAlternative(for: error)
            }
        }
    }
}

#Preview {
    ModelSelectionView()
        .environmentObject(AppState())
}
