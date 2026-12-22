//
//  SetupView.swift
//  AIGoodbye
//
//  The first thing a new user sees after accepting the terms.
//
//  Before this existed, someone on a device without Apple Intelligence saw a
//  chat screen that looked completely ready, typed a question, and only then
//  got a sheet demanding a 1.8 GB download. Then it became a list of models
//  to choose from, which answered "what is needed" but asked a question of
//  its own that most people cannot answer: which of ten models with names
//  like "Qwen3.5 Vision 4B" is the right one?
//
//  So the screen asks what the app is for instead (chat, documents, voice,
//  translation, meetings, pictures) and answers with one recommendation for
//  this device: what it is good at, what it is not, how big the download is
//  and how long it takes. Where Apple Intelligence is there, starting with
//  it, and no download at all, is one tap. The full list is still a tap
//  away for anyone who wants it (`ModelAdvisor` has the rules).
//
//  This sheet is also where a model that failed to load sends the user.
//  Then it skips the questions and says why it failed and, when the reason
//  is memory, which smaller model fits.
//

import SwiftUI
import Network

struct SetupView: View {
    @EnvironmentObject var appState: AppState
    // Observed so the button flips between "Download" and "Load" when a
    // download completes or a model is deleted while the sheet is open.
    @ObservedObject private var modelManager = ModelManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step { case goals, recommendation }

    @State private var step: Step = .goals
    @State private var goals: Set<ModelAdvisor.Goal> = []
    @State private var chosen: AIModel = AIModel.recommendedDownloadModel
    /// The model the recommendation named, so the badge stays on it when
    /// the user looks at another one.
    @State private var recommendedId = AIModel.recommendedDownloadModel.id
    @State private var showsOtherModels = false
    @State private var isOnWiFi = true
    @State private var monitor: NWPathMonitor?
    /// Wide enough for the longest goal in the longest language on one
    /// line, and growing with the text. A phone therefore shows the goals
    /// as one column (at 150 points two columns fitted, and "Describe
    /// pictures" broke into four hyphenated lines); an iPad shows two.
    @ScaledMetric(relativeTo: .subheadline) private var goalColumnWidth: CGFloat = 250

    private var appleIntelligenceReady: Bool {
        appState.engine.appleIntelligence.isAvailable
    }

    /// The chosen model is on disk already. Offering "Download X · 1.8 GB"
    /// for files that are fully installed reads as "the app lost my download".
    private var chosenIsInstalled: Bool {
        modelManager.isModelDownloaded(chosen)
    }

    /// Models this device can run - the same gate as the picker and the
    /// load preflight (`AIModel.fitsThisDevice`). Not filtered by what is
    /// free at this instant: that hid models the picker offered, and a
    /// momentary shortage is reported at load time with what to do about it.
    private var choices: [AIModel] {
        AIModel.builtInModels.filter { !$0.isLegacy && $0.fitsThisDevice() }
    }

    /// The load that sent the user here, when there was one.
    private var failure: ChatEngine.LoadFailure? {
        appState.engine.lastLoadFailure
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if choices.isEmpty {
                        header(title: L10n.text("Set up AiGoodbye"), symbol: "sparkles")
                        nothingFits
                    } else if let failure {
                        header(title: L10n.text("That model didn't load"), symbol: "exclamationmark.triangle")
                        failureSection(failure)
                    } else if step == .goals {
                        header(title: L10n.text("What do you want to do?"), symbol: "sparkles")
                        goalsSection
                    } else {
                        header(title: L10n.text("Our suggestion for this device"), symbol: "checkmark.seal")
                        recommendationSection
                    }
                }
                .padding()
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(Text("Set Up"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        .onAppear {
            startWatchingNetwork()
            // Apple Intelligence may have been switched on, or finished
            // preparing, since launch; the suggestion depends on it.
            appState.engine.appleIntelligence.refreshAvailability()
            // Here because the selected model is installed but would not
            // load (and the reason was not kept): straight to that model,
            // where the button says "Load" instead of asking questions.
            let selected = appState.engine.selectedModel
            if failure == nil, selected.backend == .mlx, modelManager.isModelDownloaded(selected) {
                chosen = selected
                recommendedId = AIModel.recommendedDownloadModel.id
                step = .recommendation
            }
        }
        .onDisappear {
            monitor?.cancel()
            monitor = nil
        }
    }

    // MARK: - Header

    private func header(title: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(.blue)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            // Setup can be opened again from Settings, when a lookup or
            // iCloud sync may be on: then that is what it says.
            Text(ScreenTruth.setup(.current()))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Step 1: what for

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pick everything you plan to use. AiGoodbye then suggests the model that suits this device best.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: goalColumnWidth), spacing: 10)], spacing: 10) {
                ForEach(ModelAdvisor.Goal.allCases) { goal in
                    goalButton(goal)
                }
            }

            Button {
                showRecommendation()
            } label: {
                Text("Show my suggestion")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.blue.opacity(0.15)))
                    .foregroundStyle(Color.tintedBlue)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Shows the model AiGoodbye suggests for what you picked"))

            notNowButton
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func goalButton(_ goal: ModelAdvisor.Goal) -> some View {
        let isOn = goals.contains(goal)
        return Button {
            if isOn { goals.remove(goal) } else { goals.insert(goal) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: goal.symbol)
                    .font(.title3)
                    .foregroundStyle(.blue)
                    .frame(minWidth: 28)
                Text(goal.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                // The tick is a shape, not only a color: selected and not
                // selected must differ for someone who sees no blue.
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? Color.blue : Color.secondary)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isOn ? Color.blue.opacity(0.12) : Color(.tertiarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isOn ? Color.blue : Color.clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(goal.title))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private func showRecommendation() {
        let suggestion = AIModel.recommendation(for: goals, hasAppleIntelligence: appleIntelligenceReady)
        recommendedId = suggestion.modelId
        chosen = choices.first { $0.id == suggestion.modelId } ?? AIModel.recommendedDownloadModel
        showsOtherModels = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { step = .recommendation }
    }

    /// What the recommendation says for the goals picked (Apple
    /// Intelligence first or not, download needed or not).
    private var suggestion: ModelAdvisor.Recommendation {
        AIModel.recommendation(for: goals, hasAppleIntelligence: appleIntelligenceReady)
    }

    // MARK: - Step 2: the suggestion

    @ViewBuilder
    private var recommendationSection: some View {
        if appleIntelligenceReady, suggestion.startsWithAppleIntelligence {
            appleIntelligenceCard(isPrimary: true)
            downloadCard(isPrimary: false)
        } else {
            downloadCard(isPrimary: true)
            if appleIntelligenceReady {
                appleIntelligenceCard(isPrimary: false)
            }
        }

        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { step = .goals }
        } label: {
            Label("Change what I want to do", systemImage: "chevron.backward")
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private func appleIntelligenceCard(isPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Green on the icon only: green headline text on white is
            // about 2:1.
            Label {
                Text(isPrimary ? L10n.text("Start with Apple Intelligence") : L10n.text("Or start now with Apple Intelligence"))
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            .font(.headline)
            Text(isPrimary
                 ? L10n.text("It is built into this device, so you can start chatting straight away with no download at all.")
                 : L10n.text("It is built into this device and answers text questions while the model downloads. Pictures wait for the download."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            guide(for: .appleIntelligence)

            Button {
                appState.engine.select(.appleIntelligence)
                dismiss()
            } label: {
                Text("Start chatting")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.blue.opacity(isPrimary ? 0.15 : 0.08)))
                    .foregroundStyle(Color.tintedBlue)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Start chatting with Apple Intelligence"))
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    /// The two honest lines about a model: what it is good at, and what
    /// it is not. Told apart by their symbols as well as their words.
    private func guide(for model: AIModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text(model.guideGoodAt)
            } icon: {
                Image(systemName: "hand.thumbsup")
                    .foregroundStyle(.green)
            }
            Label {
                Text(model.guideNotFor)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func downloadCard(isPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(downloadHeading(isPrimary: isPrimary))
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)

            Text(explanation)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            chosenSummary

            if !isOnWiFi && !chosenIsInstalled {
                Label("You're not on Wi-Fi. This is a large download - it will wait until you are, unless you turn that off in Settings.",
                      systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            downloadButton(isPrimary: isPrimary)

            otherModels

            notNowButton
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    /// The model on offer, in plain words: name, what it is good at and
    /// not, how big, how long.
    private var chosenSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    chosenName
                    if chosen.id == recommendedId { recommendedBadge }
                }
                VStack(alignment: .leading, spacing: 4) {
                    chosenName
                    if chosen.id == recommendedId { recommendedBadge }
                }
            }
            guide(for: chosen)
            if !chosenIsInstalled {
                Label {
                    Text(L10n.text("\(chosen.size) to download.") + " " + ModelAdvisor.downloadTimeText(bytes: chosen.sizeBytes))
                } icon: {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.blue)
                }
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.tertiarySystemGroupedBackground)))
        .accessibilityElement(children: .combine)
    }

    private var chosenName: some View {
        Text(chosen.name)
            .font(.subheadline.weight(.semibold))
    }

    private var recommendedBadge: some View {
        Text("Recommended")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.blue.opacity(0.15)))
            .overlay(Capsule().strokeBorder(Color.blue, lineWidth: 1))
            .foregroundStyle(.primary)
    }

    private func downloadButton(isPrimary: Bool) -> some View {
        Button {
            startChosen()
        } label: {
            Label(
                chosenIsInstalled
                    ? L10n.text("Load \(chosen.name)")
                    : L10n.text("Download \(chosen.name) · \(chosen.size)"),
                systemImage: chosenIsInstalled ? "arrow.clockwise.circle.fill" : "arrow.down.circle.fill"
            )
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.blue.opacity(isPrimary ? 0.15 : 0.08)))
                .foregroundStyle(Color.tintedBlue)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Download (or load) the chosen model and close the sheet.
    private func startChosen() {
        // With Apple Intelligence available the download is an add-on
        // for photos: text keeps going to the instant built-in model
        // (image questions already borrow the vision model). Selecting
        // the download here used to route every plain question to it
        // and lock the composer for the whole 1.8 GB. Someone who
        // already chose a downloaded model (and is here because it
        // failed to load) still gets the one they pick now.
        let keepsAppleIntelligence = appleIntelligenceReady
            && appState.engine.selectedModel.backend == .appleIntelligence
        if !keepsAppleIntelligence {
            appState.engine.select(chosen)
        }
        appState.engine.approveDownload(for: chosen)
        let engine = appState.engine
        let chat = appState.chatViewModel
        let model = chosen
        Task {
            do {
                // Weights only. Building a chat session here on top
                // of the load left a stray session behind that the
                // first real message then had to tear down.
                try await engine.prepare(model)
            } catch is CancellationError {
                // The user stopped it; nothing to explain.
            } catch {
                // Never swallowed. A download or load that fails
                // here used to leave only a "Set up your AI model"
                // chip with no reason, which reads as "the app is
                // broken" - and is exactly how it was described.
                chat.errorBanner = .init(message: error.localizedDescription, canRetry: false)
            }
        }
        dismiss()
    }

    /// Every other model this device runs, for whoever wants to choose.
    @ViewBuilder
    private var otherModels: some View {
        let others = choices.filter { $0.id != chosen.id }
        if !others.isEmpty {
            DisclosureGroup(isExpanded: $showsOtherModels) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(others) { model in
                        modelRow(model)
                    }
                }
            } label: {
                Text("Other models for this device")
                    .font(.subheadline)
                    .frame(minHeight: 44, alignment: .leading)
            }
        }
    }

    private var notNowButton: some View {
        Button {
            dismiss()
        } label: {
            // Sized inside the label: a frame on the button grew the
            // layout but not the tappable area.
            Text("Not now")
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private func downloadHeading(isPrimary: Bool) -> String {
        if chosenIsInstalled { return L10n.text("Try Again") }
        if !isPrimary { return L10n.text("Add a model for pictures and longer documents") }
        return appleIntelligenceReady
            ? L10n.text("Pictures need a downloaded model")
            : L10n.text("Download a model")
    }

    /// Why the user is here. A model that is installed but failed to load
    /// gets told so; everyone else gets the download pitch.
    private var explanation: String {
        if chosenIsInstalled {
            return L10n.text("\(chosen.name) is already on this device but couldn't be loaded last time. Try again, or choose another model.")
        }
        return appleIntelligenceReady
            ? L10n.text("Apple Intelligence handles text. A downloaded model adds image understanding and works in every language the app supports.")
            : L10n.text("This device doesn't have Apple Intelligence, so AiGoodbye needs one model downloaded before it can answer. It only happens once.")
    }

    private func modelRow(_ model: AIModel) -> some View {
        Button {
            chosen = model
            showsOtherModels = false
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "circle")
                    .foregroundStyle(.blue)
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(model.name)
                            .font(.subheadline.weight(.medium))
                        if model.id == recommendedId { recommendedBadge }
                    }
                    Text(model.shortDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(model.size) · \(model.memoryRequired)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Shows this model instead"))
    }

    // MARK: - A model that failed to load

    private func failureSection(_ failure: ChatEngine.LoadFailure) -> some View {
        let failed = AIModel.model(withId: failure.modelId)
        let smaller = failure.smallerModelId.flatMap { AIModel.model(withId: $0) }
        return VStack(alignment: .leading, spacing: 12) {
            Text(failure.message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            if let smaller {
                VStack(alignment: .leading, spacing: 8) {
                    Text(smaller.name)
                        .font(.subheadline.weight(.semibold))
                    guide(for: smaller)
                    if !modelManager.isModelDownloaded(smaller) {
                        Text(L10n.text("\(smaller.size) to download.") + " " + ModelAdvisor.downloadTimeText(bytes: smaller.sizeBytes))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.tertiarySystemGroupedBackground)))
                .accessibilityElement(children: .combine)

                Button {
                    appState.engine.switchToSmallerModel(smaller)
                    chosen = smaller
                    startChosen()
                } label: {
                    Text("Use \(smaller.name) instead")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.blue.opacity(0.15)))
                        .foregroundStyle(Color.tintedBlue)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let failed {
                Button {
                    chosen = failed
                    startChosen()
                } label: {
                    Text("Try \(failed.name) again")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }

            notNowButton
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    // MARK: - Nothing fits

    private var nothingFits: some View {
        // Say so plainly rather than offering a button that silently does
        // nothing.
        VStack(alignment: .leading, spacing: 10) {
            Label("No model fits this device", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(appleIntelligenceReady
                 ? L10n.text("This device doesn't have enough free memory for a downloadable model, so image understanding isn't available here. Everything else works with Apple Intelligence.")
                 : L10n.text("This device doesn't have enough free memory to run an AI model. Closing other apps may help - reopen AiGoodbye afterwards."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                dismiss()
            } label: {
                // Sized inside the label: a frame on the button grew the
                // layout but not the tappable area.
                Text("Done")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    // MARK: - Network

    private func startWatchingNetwork() {
        // onAppear can fire more than once; a second monitor would leak the
        // first along with its queue and callback.
        monitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in
                isOnWiFi = !path.isExpensive && path.status == .satisfied
            }
        }
        monitor.start(queue: DispatchQueue(label: "aig.setup.network"))
        self.monitor = monitor
        // Seed from the current path, with the same test as the handler, so
        // "no network at all" doesn't render as "on Wi-Fi".
        let path = monitor.currentPath
        isOnWiFi = !path.isExpensive && path.status == .satisfied
    }
}
