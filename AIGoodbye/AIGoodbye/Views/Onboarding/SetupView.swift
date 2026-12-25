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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// The pages after the first. The questions are the root; the
    /// suggestion and the list of models are pushed, so going back is the
    /// system's back button and not a link of our own under a card.
    private enum Step: Hashable { case recommendation, models }

    @State private var path: [Step] = []
    /// What the user picked and what is on offer. In an observed object and
    /// not in `@State` values: the later pages are built by
    /// `navigationDestination`, which went on showing the values from before
    /// they were pushed. The suggestion page named a 1.8 GB model while its
    /// button downloaded a 5.2 GB one.
    @Observable
    final class Picks {
        /// "Chat and Write" is ticked from the start: it is what everyone
        /// does, it never changes the suggestion (see `ModelAdvisor`), and
        /// it means the button under the list works at once.
        var goals: Set<ModelAdvisor.Goal> = [.chat]
        var chosen: AIModel = AIModel.recommendedDownloadModel
        /// The model the recommendation named, so the badge stays on it
        /// when the user looks at another one.
        var recommendedId = AIModel.recommendedDownloadModel.id
        var isOnWiFi = true
    }

    @State private var picks = Picks()

    private var goals: Set<ModelAdvisor.Goal> {
        get { picks.goals }
        nonmutating set { picks.goals = newValue }
    }
    private var chosen: AIModel {
        get { picks.chosen }
        nonmutating set { picks.chosen = newValue }
    }
    private var recommendedId: String {
        get { picks.recommendedId }
        nonmutating set { picks.recommendedId = newValue }
    }
    private var isOnWiFi: Bool {
        get { picks.isOnWiFi }
        nonmutating set { picks.isOnWiFi = newValue }
    }
    @State private var monitor: NWPathMonitor?
    /// Wide enough for the longest goal in the longest language on one
    /// line, and growing with the text. A phone therefore shows the goals
    /// as one column (at 150 points two columns fitted, and "Describe
    /// pictures" broke into four hyphenated lines); an iPad shows two.
    @ScaledMetric(relativeTo: .body) private var goalColumnWidth: CGFloat = 260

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
        NavigationStack(path: $path) {
            Group {
                if choices.isEmpty {
                    page { nothingFits } actions: { nothingFitsActions }
                } else if let failure {
                    page { failureSection(failure) } actions: { failureActions(failure) }
                } else {
                    page { goalsSection } actions: { goalsActions }
                }
            }
            .toolbar {
                // Leaves without choosing; nothing is confirmed here, so
                // it is the close button and not a checkmark.
                DSCloseToolbarItem { dismiss() }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .recommendation:
                    page { recommendationSection } actions: { recommendationActions }
                case .models:
                    modelList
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
                path = [.recommendation]
            }
            #if DEBUG
            openForScreenshot()
            #endif
        }
        .onDisappear {
            monitor?.cancel()
            monitor = nil
        }
    }

    /// The page's main button and "Not Now" stay at the bottom of the
    /// sheet, where on a small iPhone they were below the fold: the six
    /// goals alone are taller than an iPhone SE. Not at accessibility text
    /// sizes, and not on a phone held on its side: there two pinned
    /// buttons would cover half of what is left of the sheet, so they are
    /// the last things on the page instead.
    private var pinsActions: Bool {
        !room.isTight && verticalSizeClass != .compact
    }

    /// One page of the sheet: a readable column on the grouped
    /// background, and under it the page's actions.
    private func page<Content: View, Actions: View>(
        @ViewBuilder _ content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        let buttons = VStack(spacing: DS.Space.xs) { actions() }
        return ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                content()
                if !pinsActions { buttons }
            }
            .dsScreenMargin()
            .padding(.bottom, DS.Space.xl)
            .dsReadableWidth()
        }
        .background(DS.Palette.backgroundGrouped)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsActions {
                buttons
                    .dsScreenMargin()
                    .padding(.top, DS.Space.m)
                    .padding(.bottom, DS.Space.xs)
                    .dsReadableWidth()
                    // Opaque: the page scrolls under the buttons.
                    .background(DS.Palette.backgroundGrouped)
            }
        }
        .setupBarTitle()
    }

    // MARK: - Step 1: what for

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            DSSheetHeader(
                systemImage: "sparkles",
                title: Text("What do you want to do?"),
                message: Text("Pick everything you plan to use. AiGoodbye then suggests what suits this device best.")
            )

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: goalColumnWidth), spacing: DS.Space.s)],
                spacing: DS.Space.s
            ) {
                ForEach(ModelAdvisor.Goal.allCases) { goal in
                    goalButton(goal)
                }
            }

            privacyLine
        }
    }

    @ViewBuilder
    private var goalsActions: some View {
        Button {
            showRecommendation()
        } label: {
            Text("Show My Suggestion")
        }
        .buttonStyle(.dsPrimary)
        // With nothing ticked there is nothing to suggest for.
        .disabled(goals.isEmpty)
        .accessibilityHint(Text("Shows the model AiGoodbye suggests for what you picked"))

        notNowButton
    }

    private func goalButton(_ goal: ModelAdvisor.Goal) -> some View {
        let isOn = goals.contains(goal)
        return Button {
            if isOn { goals.remove(goal) } else { goals.insert(goal) }
        } label: {
            HStack(spacing: DS.Space.m) {
                DSIconTile(goal.symbol)
                Text(goal.title)
                    .dsText(.body)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                // Any number of these can be ticked, so every row carries
                // a mark, filled or empty. A shape, not only a colour:
                // ticked and not ticked must differ for someone who sees
                // no violet.
                DSSelectionMark(isOn: isOn, kind: .multiple)
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.vertical, DS.Space.m)
            .frame(maxWidth: .infinity, minHeight: DS.Size.touchTarget, alignment: .leading)
            .background(isOn ? DS.Palette.accentSoft : Color.clear, in: DS.shape(DS.Radius.control))
            .background(DS.Palette.surfaceGrouped, in: DS.shape(DS.Radius.control))
            .contentShape(DS.shape(DS.Radius.control))
        }
        .buttonStyle(.plain)
        .macHover(cornerRadius: DS.Radius.control)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(goal.title))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// Said once, quietly, under what there is to do. Setup can be opened
    /// again from Settings, when a lookup or iCloud sync may be on: then
    /// that is what it says.
    private var privacyLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Image(systemName: "lock.fill")
                .foregroundStyle(DS.Palette.textSecondary)
                .accessibilityHidden(true)
            Text(ScreenTruth.setup(.current()))
                .fixedSize(horizontal: false, vertical: true)
        }
        .dsText(.support)
        .frame(maxWidth: .infinity)
    }

    private func showRecommendation() {
        let suggestion = AIModel.recommendation(for: goals, hasAppleIntelligence: appleIntelligenceReady)
        recommendedId = suggestion.modelId
        chosen = choices.first { $0.id == suggestion.modelId } ?? AIModel.recommendedDownloadModel
        // The lists of models mark the same one as Recommended.
        AIModel.noteSuggestion(chosen)
        path = [.recommendation]
    }

    /// What the recommendation says for the goals picked (Apple
    /// Intelligence first or not, download needed or not).
    private var suggestion: ModelAdvisor.Recommendation {
        AIModel.recommendation(for: goals, hasAppleIntelligence: appleIntelligenceReady)
    }

    // MARK: - Step 2: the suggestion

    /// Whether the first thing offered is Apple Intelligence (no download)
    /// rather than a model to download.
    private var startsWithAppleIntelligence: Bool {
        appleIntelligenceReady && suggestion.startsWithAppleIntelligence
    }

    @ViewBuilder
    private var recommendationSection: some View {
        DSSheetHeader(
            systemImage: chosenIsInstalled ? "arrow.clockwise" : "checkmark.seal",
            title: Text(chosenIsInstalled ? L10n.text("Try Again") : L10n.text("Our suggestion for this device")),
            message: recommendationMessage.map { Text($0) }
        )

        if startsWithAppleIntelligence {
            appleIntelligenceCard(isPrimary: true)
            downloadCard(isPrimary: false)
        } else {
            downloadCard(isPrimary: true)
            if appleIntelligenceReady {
                appleIntelligenceCard(isPrimary: false)
            }
        }
    }

    /// The page's one primary button, for whichever of the two is
    /// suggested first, and the way out.
    @ViewBuilder
    private var recommendationActions: some View {
        if startsWithAppleIntelligence {
            startChattingButton.buttonStyle(.dsPrimary)
        } else {
            downloadButton.buttonStyle(.dsPrimary)
        }
        notNowButton
    }

    /// Under the headline: why the user is here. A model that is
    /// installed but failed to load gets told so. Someone who has never
    /// heard the word gets told what a model is, in one sentence, before
    /// being asked to download one; where Apple Intelligence is the
    /// suggestion, that sentence is on the card that offers the download.
    private var recommendationMessage: String? {
        if chosenIsInstalled {
            return L10n.text("\(chosen.name) is already on this device but couldn't be loaded last time. Try again, or choose another model.")
        }
        return startsWithAppleIntelligence ? nil : Self.whatAModelIs
    }

    /// The one sentence that makes the rest of the page readable for
    /// someone who came to translate a menu.
    private static var whatAModelIs: String {
        L10n.text("A model is the AI itself: a file that is downloaded once and then answers on this device, without the internet.")
    }

    private func appleIntelligenceCard(isPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            // Green on the icon only: green headline text on white is
            // about 2:1.
            Label {
                Text(isPrimary ? L10n.text("Start with Apple Intelligence") : L10n.text("Or start now with Apple Intelligence"))
                    .dsText(.sectionTitle)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DS.Palette.success)
            }
            Text(isPrimary
                 ? L10n.text("It is built into this device, so you can start chatting straight away with no download at all.")
                 : L10n.text("It is built into this device and answers text questions while the model downloads. Pictures wait for the download."))
                .dsText(.detail)
                .fixedSize(horizontal: false, vertical: true)
            guide(for: .appleIntelligence)

            // The suggestion's own button is the page's primary one, with
            // the page's actions; the alternative carries its button here.
            if !isPrimary {
                startChattingButton.buttonStyle(.dsSecondary)
            }
        }
        .dsCard(.grouped)
    }

    private var startChattingButton: some View {
        Button {
            appState.engine.select(.appleIntelligence)
            dismiss()
        } label: {
            Text("Start Chatting")
        }
        .accessibilityLabel(Text("Start chatting with Apple Intelligence"))
    }

    /// The two honest lines about a model: what it is good at, and what
    /// it is not. Told apart by their symbols as well as their words.
    private func guide(for model: AIModel) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            guideLine(model.guideGoodAt, symbol: "hand.thumbsup.fill", tint: DS.Palette.success)
            guideLine(model.guideNotFor, symbol: "exclamationmark.triangle.fill", tint: DS.Palette.warning)
        }
    }

    /// A symbol in its colour, the sentence in the text colour: on the
    /// tinted card, grey text would be too pale to read.
    private func guideLine(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(DS.TextRole.detail.font)
    }

    private func downloadCard(isPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            if let heading = downloadHeading(isPrimary: isPrimary) {
                Text(heading)
                    .dsText(.sectionTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            // As an addition to Apple Intelligence the page's headline
            // has not explained the word yet.
            if !isPrimary, !chosenIsInstalled {
                Text(Self.whatAModelIs)
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }

            chosenSummary

            if !isOnWiFi && !chosenIsInstalled {
                DSBanner(.warning, message: Text("You're not on Wi-Fi. This is a large download - it will wait until you are, unless you turn that off in Settings."))
            }

            if !isPrimary {
                downloadButton.buttonStyle(.dsSecondary)
            }

            otherModelsLink(isPrimary: isPrimary)
        }
    }

    /// The model on offer, in plain words: its name, one honest line,
    /// what it is good at and not, how big, how long. The same row as in
    /// every other list of models, on the tinted card of a suggestion.
    private var chosenSummary: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ModelRow(
                name: chosen.name,
                guide: chosen.guideLine,
                facts: ModelRow.facts(for: chosen),
                status: chosenIsInstalled ? .installed : .notInstalled,
                isRecommended: chosen.id == recommendedId,
                // What opens under the row is the technical part; what it
                // is good at and not for is said below, always in view.
                details: [chosen.fullDescription, chosen.memoryRequired].filter { !$0.isEmpty }
            )
            guide(for: chosen)
            if !chosenIsInstalled {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(DS.Palette.accent)
                        .accessibilityHidden(true)
                    Text(L10n.text("\(chosen.size) to download.") + " " + ModelAdvisor.downloadTimeText(bytes: chosen.sizeBytes))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(DS.TextRole.detail.font)
            }
        }
        .dsCard(.accent)
    }

    private var downloadButton: some View {
        Button {
            startChosen()
        } label: {
            // The name is on the button, two lines or not: what a tap
            // downloads must not be a question.
            Label(
                chosenIsInstalled
                    ? L10n.text("Load \(chosen.name)")
                    : L10n.text("Download \(chosen.name) · \(chosen.size)"),
                systemImage: chosenIsInstalled ? "arrow.clockwise.circle.fill" : "arrow.down.circle.fill"
            )
        }
        // In full for VoiceOver, which does not see the card beside it.
        .accessibilityLabel(Text(chosenIsInstalled
            ? L10n.text("Load \(chosen.name)")
            : L10n.text("Download \(chosen.name) · \(chosen.size)")))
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

    /// The way to every other model this device runs, for whoever wants
    /// to choose. A page of its own; the list used to unfold inside the
    /// card and push the buttons off the screen.
    @ViewBuilder
    private func otherModelsLink(isPrimary: Bool) -> some View {
        if choices.contains(where: { $0.id != chosen.id }) {
            let link = NavigationLink(value: Step.models) {
                Text("Other Models for This Device")
            }
            if isPrimary {
                link.buttonStyle(.dsSecondary)
            } else {
                link.buttonStyle(.dsQuiet)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var notNowButton: some View {
        Button {
            dismiss()
        } label: {
            Text("Not Now")
        }
        .buttonStyle(.dsQuiet)
        .frame(maxWidth: .infinity)
    }

    /// The line above the model's card, where there are two cards to
    /// tell apart; nothing where the page's headline says it already.
    private func downloadHeading(isPrimary: Bool) -> String? {
        if chosenIsInstalled { return nil }
        if !isPrimary { return L10n.text("Add a model for pictures and longer documents") }
        return appleIntelligenceReady ? L10n.text("Pictures need a downloaded model") : nil
    }

    // MARK: - Step 3: every model this device runs

    /// The same rows as the model picker, each chosen by a tap, the one
    /// on offer marked. Choosing goes back to the suggestion with that
    /// model on it; the download is started there.
    private var modelList: some View {
        List {
            Section {
                ForEach(choices) { model in
                    ModelRow(
                        model: model,
                        status: modelManager.isModelDownloaded(model) ? .installed : .notInstalled,
                        isSelected: model.id == chosen.id,
                        isRecommended: model.id == recommendedId,
                        actions: ModelRow.Actions(select: {
                            chosen = model
                            path = [.recommendation]
                        })
                    )
                    .accessibilityHint(Text("Shows this model instead"))
                }
            } header: {
                Text("Other Models for This Device")
            } footer: {
                Text("Larger models answer better, but they are slower and take more space.")
            }
        }
        .setupBarTitle()
    }

    // MARK: - A model that failed to load

    @ViewBuilder
    private func failureSection(_ failure: ChatEngine.LoadFailure) -> some View {
        let smaller = failure.smallerModelId.flatMap { AIModel.model(withId: $0) }

        DSSheetHeader(
            systemImage: "exclamationmark.triangle",
            title: Text("That model didn't load"),
            message: Text(failure.message)
        )

        if let smaller {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                ModelRow(
                    name: smaller.name,
                    guide: smaller.guideLine,
                    facts: ModelRow.facts(for: smaller),
                    status: modelManager.isModelDownloaded(smaller) ? .installed : .notInstalled,
                    details: [smaller.fullDescription, smaller.memoryRequired].filter { !$0.isEmpty }
                )
                guide(for: smaller)
                if !modelManager.isModelDownloaded(smaller) {
                    Text(L10n.text("\(smaller.size) to download.") + " " + ModelAdvisor.downloadTimeText(bytes: smaller.sizeBytes))
                        .font(DS.TextRole.detail.font)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .dsCard(.accent)
        }
    }

    /// The smaller model that fits, when there is one, is the way on;
    /// trying the same model again is the other.
    @ViewBuilder
    private func failureActions(_ failure: ChatEngine.LoadFailure) -> some View {
        let failed = AIModel.model(withId: failure.modelId)
        let smaller = failure.smallerModelId.flatMap { AIModel.model(withId: $0) }

        if let smaller {
            Button {
                appState.engine.switchToSmallerModel(smaller)
                chosen = smaller
                startChosen()
            } label: {
                Text("Use \(smaller.name) instead")
            }
            .buttonStyle(.dsPrimary)
        }

        if let failed {
            let again = Button {
                chosen = failed
                startChosen()
            } label: {
                Text("Try \(failed.name) again")
            }
            // The one way on when there is no smaller model to offer.
            if smaller == nil {
                again.buttonStyle(.dsPrimary)
            } else {
                again.buttonStyle(.dsSecondary)
            }
        }

        notNowButton
    }

    // MARK: - Nothing fits

    @ViewBuilder
    private var nothingFits: some View {
        // Say so plainly rather than offering a button that silently does
        // nothing.
        DSSheetHeader(
            systemImage: "exclamationmark.triangle",
            title: Text("No model fits this device"),
            message: Text(appleIntelligenceReady
                 ? L10n.text("This device doesn't have enough free memory for a downloadable model, so image understanding isn't available here. Everything else works with Apple Intelligence.")
                 : L10n.text("This device doesn't have enough free memory to run an AI model. Closing other apps may help - reopen AiGoodbye afterwards."))
        )
    }

    private var nothingFitsActions: some View {
        Button {
            dismiss()
        } label: {
            Text("Close")
        }
        .buttonStyle(.dsSecondary)
    }

    #if DEBUG
    /// Opens the sheet on a later page, for the design pictures
    /// (`docs-internal/tools/design-quickshots-b.sh`): AIG_SETUP_STEP is
    /// `suggestion` (documents and pictures picked), `suggestion-text`
    /// (only chatting picked) or `models`. Debug builds only.
    private func openForScreenshot() {
        guard let step = ProcessInfo.processInfo.environment["AIG_SETUP_STEP"], !choices.isEmpty else { return }
        goals = step == "suggestion-text" ? [.chat] : [.chat, .documents, .pictures]
        let suggestion = AIModel.recommendation(for: goals, hasAppleIntelligence: appleIntelligenceReady)
        recommendedId = suggestion.modelId
        chosen = choices.first { $0.id == suggestion.modelId } ?? AIModel.recommendedDownloadModel
        switch step {
        case "suggestion", "suggestion-text": path = [.recommendation]
        case "models": path = [.recommendation, .models]
        default: break
        }
    }
    #endif

    // MARK: - Network

    private func startWatchingNetwork() {
        // onAppear can fire more than once: the monitor that is running
        // stays. Starting another one each time (the first was cancelled,
        // so nothing leaked) also seeded `isOnWiFi` again each time, from
        // a monitor that had not seen the network yet. That is the likely
        // reason "You're not on Wi-Fi" once stood on the suggestion on a
        // device that was on Wi-Fi, with the download already running
        // (a busy Mac's Simulator, where the first report takes seconds).
        guard self.monitor == nil else { return }
        let monitor = NWPathMonitor()
        let picks = self.picks
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in
                picks.isOnWiFi = !path.isExpensive && path.status == .satisfied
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

private extension View {
    /// The bar of each of Setup's pages keeps the sheet's name (VoiceOver
    /// announces it, and the UI tests find the sheet by it) but does not
    /// show it: every page opens with its own headline, and "Set Up"
    /// above "What do you want to do?" said the same twice. An empty item
    /// in the title's place is what hides it; removing the title from the
    /// bar would take the name away as well.
    func setupBarTitle() -> some View {
        self
            .navigationTitle(Text("Set Up"))
            // Solid once the text is large: see `dsSolidBar`.
            .dsSolidBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Color.clear
                        .frame(width: DS.Space.xxs, height: DS.Space.xxs)
                        .accessibilityHidden(true)
                }
            }
    }
}
