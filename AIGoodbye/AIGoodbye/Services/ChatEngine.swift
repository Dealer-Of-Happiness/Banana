//
//  ChatEngine.swift
//  AIGoodbye
//
//  Routes chat requests to the right backend: the built-in Apple Intelligence
//  model (instant, text-only), a downloaded MLX model (full vision support),
//  or a model on another of the user's own devices, reached over the local
//  network (`DeviceLink`). Owns model selection, download consent, and
//  engine status for the UI.
//

import Foundation
import UIKit
import Combine

@MainActor
final class ChatEngine: ObservableObject {

    // MARK: - Types

    enum Status: Equatable {
        case idle
        case downloading(Double)
        case preparing
        case ready(String)          // ready with model name
        case needsSetup             // no usable engine yet
    }

    enum RouteError: LocalizedError {
        case needsDownloadConsent(AIModel)
        case visionNeedsDownloadedModel(AIModel)
        case nothingAvailable(String)

        var errorDescription: String? {
            switch self {
            case .needsDownloadConsent(let model):
                return L10n.text("\(model.name) needs to be downloaded first.")
            case .visionNeedsDownloadedModel(let model):
                return L10n.text("Analyzing images needs the \(model.name) vision model.")
            case .nothingAvailable(let reason):
                return reason
            }
        }
    }

    // MARK: - Services

    let mlx: MLXService
    let appleIntelligence: AppleIntelligenceService
    /// The link to the user's other devices: models on them that answer
    /// for this one, and this device's models answering for them. Both
    /// directions are off until switched on in Devices.
    let link: DeviceLink
    private let settings: SettingsManager

    // MARK: - Selection & consent

    /// The engine the user selected. Defaults are device-aware and set on first use.
    @Published private(set) var selectedModel: AIModel

    private static let selectedModelKey = "selectedModelId"
    private static let approvedDownloadsKey = "approvedModelDownloads"

    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    /// - Parameter link: the tests pass their own; the app has one.
    init(settings: SettingsManager, link: DeviceLink? = nil) {
        self.settings = settings
        self.mlx = MLXService(settings: settings)
        let ai = AppleIntelligenceService()
        self.appleIntelligence = ai
        let link = link ?? DeviceLink.shared
        self.link = link

        // Restore selection, or pick a smart device-aware default.
        if let savedId = UserDefaults.standard.string(forKey: Self.selectedModelKey),
           let saved = AIModel.model(withId: savedId) ?? link.model(withId: savedId) {
            // A model on another device is restored as it was last
            // offered; whether that device can be reached is found out
            // when it is asked.
            self.selectedModel = saved
        } else if ai.isAvailable {
            // Instant chat out of the box; vision model can come later.
            self.selectedModel = .appleIntelligence
        } else if let onDisk = AIModel.builtInModels.first(where: { $0.fitsThisDevice() && $0.isDownloaded }) {
            // A model already on disk beats the current recommendation:
            // if the recommended model ever changes, nobody should be asked
            // to download again to keep chatting.
            self.selectedModel = onDisk
        } else {
            self.selectedModel = AIModel.recommendedDownloadModel
        }

        // Forward child service changes so views observing the engine (and
        // anything derived like `status`) re-render on download progress,
        // availability changes, etc. Without this the download chip freezes.
        mlx.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        appleIntelligence.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        link.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        link.attach(engine: self)

        // Apple Intelligence can become available after launch - switched on
        // in Settings, or its assets finished downloading - and the default
        // chosen at first launch then pointed at a model that still needs
        // gigabytes. Re-checked whenever availability is refreshed (scene
        // activation, the picker, Setup).
        appleIntelligence.$availability
            .removeDuplicates()
            .dropFirst()
            .filter { $0 == .available }
            .sink { [weak self] _ in
                // Deferred: `$availability` fires before the new value is
                // stored, and selecting from inside that emission would read
                // the old one.
                Task { @MainActor [weak self] in self?.adoptAppleIntelligenceIfNothingDownloaded() }
            }
            .store(in: &cancellables)
    }

    /// Switch to Apple Intelligence when it is usable and the selected
    /// downloadable model could not answer anyway: nothing is on disk and
    /// nothing is on its way. A user who has a model, or is downloading one,
    /// keeps their choice.
    func adoptAppleIntelligenceIfNothingDownloaded() {
        guard appleIntelligence.isAvailable,
              selectedModel.backend == .mlx,
              mlx.loadingModelId == nil,
              !AIModel.allModels.contains(where: { $0.isDownloaded }) else { return }
        select(.appleIntelligence)
    }

    // MARK: - Selection

    func select(_ model: AIModel) {
        // Choosing another downloadable model stops the one the chat was
        // still waiting for: it used to carry on, with no way to stop it.
        // (Apple Intelligence and another device are chosen to chat while
        // a download goes on, so they leave it alone.)
        if model.backend == .mlx, model.id != selectedModel.id, selectedModelIsMissing {
            abandonDownload(of: selectedModel)
        }
        selectedModel = model
        UserDefaults.standard.set(model.id, forKey: Self.selectedModelKey)
        // The offer to carry on with a model on this device has been
        // taken, one way or another.
        link.client.interruption = nil

        // Switching to the built-in engine frees the downloaded model's RAM
        // (up to ~7 GB for the Pro model) instead of keeping it resident.
        // The same when another device does the answering - unless this
        // device is sharing its models, and the loaded one is in use by
        // someone else.
        if model.backend == .appleIntelligence || (model.backend == .deviceLink && !link.server.isAnswering) {
            mlx.unload()
        }
        // Whatever session the other backend was holding is now stale: it
        // never saw the turns answered since. Every caller rebuilds on the
        // next turn, so dropping it here costs nothing and stops the
        // assistant "forgetting" the last exchanges after a model switch.
        resetSessions()
    }

    /// Models shown in pickers: built-in first (when available), then current
    /// models that fit this device's RAM, then legacy ones already on disk.
    var availableChoices: [AIModel] {
        var choices: [AIModel] = []
        if appleIntelligence.isAvailable { choices.append(.appleIntelligence) }
        choices.append(contentsOf: AIModel.allModels.filter { model in
            model.fitsThisDevice() && (!model.isLegacy || model.isDownloaded)
        })
        return choices
    }

    // MARK: - Stopping a download

    /// Downloads the user stopped by removing the model or choosing another
    /// one. A question that was waiting for one of them is not told that the
    /// download was "cancelled and kept".
    @Published private(set) var abandonedDownloads: Set<String> = []

    /// The chat's model is not on this device (yet).
    var selectedModelIsMissing: Bool {
        selectedModel.backend == .mlx && !selectedModel.isDownloaded && mlx.loadedModelId != selectedModel.id
    }

    /// Stop fetching `model` and forget it was asked for. What has arrived
    /// stays, so it can still be resumed or removed from the list.
    private func abandonDownload(of model: AIModel) {
        abandonedDownloads.insert(model.id)
        forgetApproval(of: model)
        mlx.cancelLoad(of: model.id)
    }

    /// Stop the download of `model`, delete what has arrived, and if it was
    /// the chat's model, move to one that can answer.
    func removeDownload(of model: AIModel) async {
        abandonedDownloads.insert(model.id)
        forgetApproval(of: model)
        await mlx.cancelLoadAndWait(of: model.id)
        ModelManager.shared.deleteModel(model)
        modelWasDeleted(model)
        ModelSpeedStore.shared.clear(modelId: model.id)
        guard selectedModel.id == model.id else { return }
        let onDisk = AIModel.allModels.first { $0.id != model.id && $0.fitsThisDevice() && $0.isDownloaded }
        if appleIntelligence.isAvailable {
            select(.appleIntelligence)
        } else {
            select(onDisk ?? AIModel.recommendedDownloadModel)
        }
    }

    private func forgetApproval(of model: AIModel) {
        var approved = UserDefaults.standard.stringArray(forKey: Self.approvedDownloadsKey) ?? []
        approved.removeAll { $0 == model.id }
        UserDefaults.standard.set(approved, forKey: Self.approvedDownloadsKey)
    }

    // MARK: - Download consent

    func hasApprovedDownload(for model: AIModel) -> Bool {
        let approved = UserDefaults.standard.stringArray(forKey: Self.approvedDownloadsKey) ?? []
        return approved.contains(model.id)
    }

    func approveDownload(for model: AIModel) {
        // A fresh download deserves a fresh attempt: a model that failed to
        // load once should not be written off forever.
        failedToLoad.remove(model.id)
        abandonedDownloads.remove(model.id)
        var approved = UserDefaults.standard.stringArray(forKey: Self.approvedDownloadsKey) ?? []
        if !approved.contains(model.id) {
            approved.append(model.id)
            UserDefaults.standard.set(approved, forKey: Self.approvedDownloadsKey)
        }
    }

    // MARK: - Routing

    /// Decide which backend will answer, given whether an image is attached.
    /// Throws RouteError when user action is needed (download consent, etc.).
    ///
    /// - Parameter requiresDownloaded: for the hands-free camera screens,
    ///   where a model that is approved but not yet on disk would start a
    ///   multi-gigabyte download inside a turn - minutes of silence for
    ///   someone who cannot see the progress bar. They ask the user to
    ///   download it from the chat screen instead.
    func route(hasImage: Bool, requiresDownloaded: Bool = false) throws -> AIModel {
        let model = try routeAny(hasImage: hasImage)
        if requiresDownloaded, model.backend == .mlx, !model.isDownloaded {
            throw RouteError.visionNeedsDownloadedModel(model)
        }
        return model
    }

    private func routeAny(hasImage: Bool) throws -> AIModel {
        if selectedModel.backend == .deviceLink {
            if link.model(withId: selectedModel.id) == nil {
                // Its device was unpaired, or no longer offers it: back
                // to what this device has, as on a first launch.
                select(localFallbackModel ?? AIModel.recommendedDownloadModel)
            } else if !hasImage || selectedModel.supportsVision {
                return selectedModel
            }
            // A picture, and the other device's model cannot see: a
            // vision model on this device looks at it, as it does when
            // Apple Intelligence is selected.
        }
        if hasImage {
            // Vision always needs a downloaded model.
            if selectedModel.backend == .mlx && selectedModel.supportsVision {
                return try routeMLX(selectedModel)
            }
            // Apple Intelligence selected: fall back to a vision model that
            // is downloaded, or one the user has approved for download (the
            // consent sheet's Download button lands here next; requiring
            // the files to already exist made that sheet reappear forever).
            // Deliberately the SMALLEST one that fits, not the first in the
            // catalog - loading 5.8 GB to answer one image question, and
            // keeping it resident afterwards, is how the app gets killed.
            let candidates = AIModel.allModels
                .filter { $0.supportsVision && $0.fitsThisDevice() && ($0.isDownloaded || hasApprovedDownload(for: $0)) }
                .sorted { ($0.isDownloaded ? 0 : 1, $0.sizeBytes) < ($1.isDownloaded ? 0 : 1, $1.sizeBytes) }
            if let pick = candidates.first {
                return try routeMLX(pick)
            }
            throw RouteError.visionNeedsDownloadedModel(AIModel.recommendedDownloadModel)
        }

        if selectedModel.backend == .appleIntelligence {
            if appleIntelligence.isAvailable { return selectedModel }
            // Apple Intelligence became unavailable: fall back to a downloaded model.
            if let downloaded = AIModel.allModels.first(where: { $0.isDownloaded }) {
                return try routeMLX(downloaded)
            }
            throw RouteError.needsDownloadConsent(AIModel.recommendedDownloadModel)
        }

        return try routeMLX(selectedModel)
    }

    private func routeMLX(_ model: AIModel) throws -> AIModel {
        if !model.isDownloaded && !hasApprovedDownload(for: model) {
            throw RouteError.needsDownloadConsent(model)
        }
        return model
    }

    /// Free a vision model that was loaded only to answer one image question.
    ///
    /// Without this, choosing Apple Intelligence and sending a single photo
    /// leaves gigabytes resident for the rest of the session. Takes the model
    /// that was actually borrowed rather than reading a shared flag, because
    /// several screens route through this engine at once and a stale flag
    /// would unload a model another one is still using.
    func releaseBorrowedVisionModel(_ model: AIModel?) {
        // Not restricted to Apple Intelligence selections: a text-only MLX
        // model borrows a VLM too, and leaving it resident meant a full model
        // swap - tens of seconds and a memory spike - on every alternation
        // between a text question and a picture.
        //
        // Not while a one-shot utility holds the engine, either: Live Camera
        // and Describe Surroundings loop on the same borrowed model, and
        // unloading it under them cost a full multi-gigabyte reload on every
        // turn.
        guard !utilityInUse,
              let model,
              model.id != selectedModel.id,
              mlx.loadedModelId == model.id else { return }
        mlx.unload()
    }

    // MARK: - Session lifecycle

    /// System instructions for an Apple Intelligence session in the current
    /// app language. (MLX sessions build their own, sized to the model's
    /// window.)
    var currentInstructions: String {
        // An eighth of Apple Intelligence's 4,096 tokens: the builder then
        // budgets for that window.
        MLXService.systemPrompt(
            for: settings.appLanguage,
            memoryTokens: AppleIntelligenceService.contextWindowTokens / 8
        )
    }

    /// Prepare the backend for a conversation (loads model if needed, builds
    /// the session with history). Call on conversation open/switch/edit.
    ///
    /// - Parameter instructions: the session's system prompt, as the chat
    ///   builds it for this conversation (`PromptBuilder.Output.system`:
    ///   the chat's project, the user's facts, the summary of older
    ///   turns). Nil is the prompt of a chat outside any project.
    func startConversation(
        model: AIModel,
        history: [(role: String, content: String)],
        instructions: String? = nil
    ) async throws {
        if model.backend == .deviceLink {
            // The other device is told nothing it could look up itself:
            // the whole system prompt is built here and sent with the chat.
            let window = link.client.contextWindow(for: model) ?? settings.contextWindow
            try await link.client.openSession(
                for: model, history: history,
                instructions: instructions ?? MLXService.systemPrompt(for: settings.appLanguage, memoryTokens: window / 8))
            lastSessionInstructions = instructions
            return
        }
        noteLocalUse()
        #if targetEnvironment(simulator)
        // Simulator: MLX cannot run; the echo engine needs no setup.
        if model.backend == .appleIntelligence {
            appleIntelligence.startSession(history: history, instructions: instructions ?? currentInstructions)
        }
        // What the session was started with, for tests: the echo engine
        // keeps no session to ask.
        lastSessionInstructions = instructions
        #if DEBUG
        // Test hook: exercise the real download pipeline (network + progress
        // UI) in the simulator, skipping only the Metal weight loading.
        if ProcessInfo.processInfo.environment["AIG_SIM_TEST_DOWNLOAD"] == "1",
           model.backend == .mlx, !model.isDownloaded {
            try await mlx.debugDownloadOnly(model)
        }
        #endif
        return
        #else
        if model.backend == .appleIntelligence {
            appleIntelligence.startSession(history: history, instructions: instructions ?? currentInstructions)
        } else {
            try await load(model)
            mlx.startSession(model: model, history: history, instructions: instructions)
        }
        lastSessionInstructions = instructions
        #endif
    }

    /// The instructions the last `startConversation` was given.
    private(set) var lastSessionInstructions: String?

    /// Set while the MLX session belongs to another device's chat (see
    /// "Answering for another device"): which one, and for which model.
    /// This device's own chat never continues that session.
    fileprivate var linkSessionOwner: (owner: String, modelId: String)?

    /// One request to a model outside the chat's session: the summary of
    /// a long chat's older turns. Nil when the model could not answer;
    /// the caller then carries on without (see `ChatContextStore.prepare`).
    ///
    /// Loads the model first when it is not in memory: the summary is
    /// needed before the session is built.
    func complete(model: AIModel, prompt: String, instructions: String, maxTokens: Int) async -> String? {
        if model.backend == .deviceLink {
            return await link.client.complete(model: model, prompt: prompt, instructions: instructions, maxTokens: maxTokens)
        }
        #if targetEnvironment(simulator)
        #if DEBUG
        // UI tests of the "earlier messages summarized" marker: the echo
        // engine cannot summarise.
        if ProcessInfo.processInfo.environment["AIG_SIM_SUMMARY"] == "1" {
            return "The user and the assistant talked about several things earlier in this chat."
        }
        #endif
        return nil
        #else
        if model.backend == .appleIntelligence {
            return await appleIntelligence.complete(prompt, instructions: instructions)
        }
        do {
            try await load(model)
        } catch {
            return nil
        }
        return await mlx.complete(prompt, instructions: instructions, maxTokens: maxTokens)
        #endif
    }

    /// Download and load a model's weights without building a chat session.
    ///
    /// For the setup screen and "Add and use this model": those used to call
    /// `startConversation(history: [])`, which left a live session with no
    /// history behind - and because `hasSession` was then true, the next
    /// message in a conversation full of context was answered as if it were
    /// the first.
    func prepare(_ model: AIModel) async throws {
        guard model.backend == .mlx else { return }
        #if targetEnvironment(simulator)
        #if DEBUG
        if ProcessInfo.processInfo.environment["AIG_SIM_TEST_DOWNLOAD"] == "1", !model.isDownloaded {
            try await mlx.debugDownloadOnly(model)
        }
        #endif
        #else
        try await load(model)
        #endif
    }

    /// One-shot utilities (translation, summarization, scene description) all
    /// replace the shared session, so only one may hold the engine at a time
    /// - otherwise two of them interleave and each destroys the other's
    /// session mid-answer.
    private var utilityInUse = false

    /// Take exclusive use of the engine for a one-shot utility. Returns false
    /// when another one is already running.
    func claimUtility() -> Bool {
        guard !utilityInUse else { return false }
        utilityInUse = true
        noteLocalUse()
        return true
    }

    /// Release the engine and drop the utility's session, so the next chat
    /// message rebuilds one with the conversation's own history and persona.
    func releaseUtility() {
        utilityInUse = false
        resetSessions()
    }

    /// A clean session with no persona, memory or history - used by
    /// translation and summarization, where personalization would corrupt the
    /// output (a "Brainstorm Partner" persona must not answer a translation
    /// with a discussion, or meeting minutes with opinions).
    ///
    /// - Parameter languageInstruction: false leaves out the "always respond
    ///   in <app language>" rule, for callers whose prompt names the output
    ///   language itself (translation): two competing language instructions
    ///   are a coin toss for a 2B model.
    /// - Parameter instructions: the system prompt for this task, instead of
    ///   the assistant's own (which names the app and its developer). A
    ///   summary written under "You are AiGoodbye, created by Dmitry
    ///   Mikhaylov (Dealer Of Happiness)" titled a recording of someone
    ///   saying his name "Jonas von Halden's Dealer Of Happiness".
    func startCleanSession(model: AIModel, languageInstruction: Bool = true, instructions: String? = nil) async throws {
        let plain: String = instructions ?? (languageInstruction
            ? MLXService.basePrompt(for: settings.appLanguage)
            : MLXService.basePrompt)
        if model.backend == .deviceLink {
            try await link.client.openSession(for: model, history: [], instructions: plain)
            return
        }
        noteLocalUse()
        #if targetEnvironment(simulator)
        if model.backend == .appleIntelligence {
            appleIntelligence.startSession(history: [], instructions: plain)
        }
        return
        #else
        if model.backend == .appleIntelligence {
            appleIntelligence.startSession(history: [], instructions: plain)
        } else {
            try await load(model)
            mlx.startSession(model: model, history: [], instructions: plain)
        }
        #endif
    }

    /// Load a model, remembering whether it worked.
    ///
    /// A cancelled load is not a broken model - Stop during a download must
    /// not mark a perfectly good model unusable.
    private func load(_ model: AIModel) async throws {
        do {
            try await mlx.loadModel(model)
            noteLoadSucceeded(for: model)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            noteLoadFailure(for: model)
            lastLoadFailure = LoadFailure(
                modelId: model.id,
                message: error.localizedDescription,
                smallerModelId: smallerAlternative(for: error)?.id
            )
            throw error
        }
    }

    /// Whether a live session exists (avoids rebuilding between turns).
    func hasSession(for model: AIModel) -> Bool {
        switch model.backend {
        case .appleIntelligence: return appleIntelligence.hasSession
        case .deviceLink: return link.client.hasSession(for: model)
        // Not the session another device's chat is being answered from
        // (see "Answering for another device" below): that one holds
        // someone else's conversation.
        case .mlx: return linkSessionOwner == nil && mlx.hasSession(for: model)
        }
    }

    /// Stream a response from the given routed model. Snapshot semantics.
    ///
    /// - Parameter blocksCJK: keep Chinese, Japanese and Korean characters
    ///   out of the answer (on-device models; see `ScriptGuard`).
    /// - Parameter temperature: the sampling temperature for this answer,
    ///   as it is to be used. Nil is the chat's: the Creativity setting,
    ///   scaled for the model (`SamplingRules.temperatureScale`). A caller
    ///   whose answers must not vary with that slider passes its own (a
    ///   recording's summary, see `RecordingSummarizer`).
    func respondStream(model: AIModel, prompt: String, image: UIImage?, blocksCJK: Bool = false, blocksCyrillic: Bool = false,
                       temperature: Double? = nil) -> AsyncThrowingStream<String, Error> {
        // A utility (a translation, a summary, the camera, Siri) holds the
        // engine while it generates; a chat answer never does. Only chat
        // answers are kept short on a hot device and get the app's line
        // saying so: a note inside a translation would be a wrong
        // translation.
        let isChatAnswer = !utilityInUse
        if model.backend == .deviceLink {
            // The other device does the work and applies its own rules
            // about heat; this one is only reading. Keeping the answer
            // short "because this device is hot" would be wrong twice.
            return rawStream(model: model, prompt: prompt, image: image, blocksCJK: blocksCJK, blocksCyrillic: blocksCyrillic,
                             temperature: temperature)
        }
        return HeatGovernor.stream(
            appliesNotes: isChatAnswer,
            phrases: ThermalPhrases.for(TurnContext.uiLanguage(settings.appLanguage)),
            level: { ThermalMonitor.currentLevel },
            waitForCooling: { await ThermalMonitor.shared.waitUntilBelowCritical(timeout: ThermalPolicy.coolDownWait) },
            make: { [self] in
                rawStream(model: model, prompt: prompt, image: image, blocksCJK: blocksCJK, blocksCyrillic: blocksCyrillic,
                          temperature: temperature)
            },
            onCut: { [weak self] in
                // The session's cache now ends in an answer the app cut
                // off; the next turn rebuilds it from the saved chat.
                self?.mlx.dropSession()
                self?.appleIntelligence.dropSession()
                guard model.backend == .mlx else { return nil }
                HeatHistory.noteHotAnswer(modelId: model.id)
                guard let smaller = HeatHistory.suggestion(for: model) else { return nil }
                return ThermalPhrases.for(TurnContext.uiLanguage(self?.settings.appLanguage ?? .automatic))
                    .smallerModel.replacingOccurrences(of: "{model}", with: smaller.name)
            },
            onEnd: { [weak self] outcome in
                self?.noteAnswerEnded(outcome, model: model)
            }
        )
    }

    /// After every answer: remember a hot one, and measure a normal one
    /// for the speed the model picker shows.
    private func noteAnswerEnded(_ outcome: HeatGovernor.Outcome, model: AIModel) {
        ThermalMonitor.shared.refresh()
        // Another device's speed is not this device's to record.
        guard model.backend != .deviceLink else { return }
        let counted = model.backend == .mlx ? mlx.takeLastGeneration() : nil
        if outcome.wasHot {
            // A throttled chip is not the model's speed, so a hot answer
            // is counted as heat and not as a measurement.
            if model.backend == .mlx, !outcome.wasCut { HeatHistory.noteHotAnswer(modelId: model.id) }
            return
        }
        guard !outcome.wasCancelled, let wait = outcome.secondsToFirstWord,
              let spent = outcome.generationSeconds else { return }
        let sample: SpeedMath.Sample
        if let counted, counted.seconds > 0 {
            sample = SpeedMath.Sample(
                tokens: counted.tokens, generationSeconds: counted.seconds,
                secondsToFirstWord: wait, isEstimate: false
            )
        } else {
            // Apple Intelligence reports no token count: three weighted
            // characters to a token, as everywhere else in the app.
            sample = SpeedMath.Sample(
                tokens: SpeedMath.estimatedTokens(weightedCharacters: MLXService.weightedLength(of: outcome.text)),
                generationSeconds: spent, secondsToFirstWord: wait, isEstimate: true
            )
        }
        ModelSpeedStore.shared.record(sample, modelId: model.id)
    }

    /// The answer itself, from whichever backend the model runs on.
    private func rawStream(model: AIModel, prompt: String, image: UIImage?, blocksCJK: Bool, blocksCyrillic: Bool,
                           temperature: Double?) -> AsyncThrowingStream<String, Error> {
        if model.backend == .deviceLink {
            return link.client.respondStream(
                model: model, prompt: prompt, image: image, blocksCJK: blocksCJK, blocksCyrillic: blocksCyrillic)
        }
        #if targetEnvironment(simulator)
        #if DEBUG
        // App Store preview video: the sample question gets its sample
        // answer, streamed, whatever model the Simulator has (AIG_DEMO=1).
        if let answer = DemoStrings.demoAnswer(for: prompt) {
            return Self.simulatorEchoStream(prompt: prompt, hasImage: image != nil, reply: answer)
        }
        #endif
        // What the model would have been sent, for tests of the send path.
        lastSimulatorPrompt = prompt
        lastSimulatorTemperature = temperature
        // Simulator: MLX cannot execute; stream a canned response so the full
        // chat experience (streaming, Stop, Markdown) can be exercised in
        // previews and UI tests. Compiled out of device builds entirely.
        if model.backend != .appleIntelligence || !appleIntelligence.isAvailable {
            return Self.simulatorEchoStream(prompt: prompt, hasImage: image != nil)
        }
        return appleIntelligence.respondStream(prompt: prompt, temperature: temperature ?? settings.temperature)
        #else
        if model.backend == .appleIntelligence {
            return appleIntelligence.respondStream(prompt: prompt, temperature: temperature ?? settings.temperature)
        }
        return mlx.respondStream(prompt: prompt, image: image, blocksCJK: blocksCJK, blocksCyrillic: blocksCyrillic,
                                 temperature: temperature)
        #endif
    }

    #if targetEnvironment(simulator)
    /// The prompt of the last `respondStream`, in the Simulator only.
    private(set) var lastSimulatorPrompt: String?
    /// And the temperature it was given; nil for the chat's own.
    private(set) var lastSimulatorTemperature: Double?

    /// What the canned reply quotes: the question. It is the last
    /// paragraph of the prompt, after the app's notes (the answer
    /// language, a project's instructions, excerpts from earlier chats)
    /// and any document passages; with a picture it is the first, and the
    /// notes follow. The UI tests look for the question in the reply, and
    /// a note in front of it must not push it out of the quote.
    nonisolated static func echoedQuestion(in prompt: String, hasImage: Bool) -> String {
        let paragraphs = prompt.components(separatedBy: "\n\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (hasImage ? paragraphs.first : paragraphs.last) ?? prompt
    }

    /// Canned streaming response used only in the iOS Simulator.
    nonisolated static func simulatorEchoStream(prompt: String, hasImage: Bool, reply demoReply: String? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let said = echoedQuestion(in: prompt, hasImage: hasImage)
                let reply = demoReply ?? """
                **Simulator test mode.** MLX models need a real device, so this is a canned reply.

                You said: *\(said.prefix(120))*\(hasImage ? "\n\nAn image was attached." : "")

                Things this reply exercises:
                - Live **streaming** with the Stop button
                - Markdown: **bold**, *italic*, `inline code`
                - Lists and code blocks

                ```swift
                let app = "AiGoodbye"
                print("Hello from \\(app) 3.0")
                ```

                On a real iPhone this text comes from the on-device model.
                """
                // UI tests that exercise Stop need the answer to take a
                // while; the default pace finishes in two seconds.
                // (A number from 100 up is the pause between words in
                // milliseconds: the tests that scroll while the answer is
                // written take several steps of a UI test, each of them
                // seconds on a busy Mac.)
                let slowEcho = ProcessInfo.processInfo.environment["AIG_SIM_SLOW_ECHO"]
                let ownPace = slowEcho.flatMap(UInt64.init).flatMap { $0 >= 100 ? $0 * 1_000_000 : nil }
                let pace: UInt64 = ownPace
                    ?? (slowEcho == "1" ? 160_000_000 : (demoReply == nil ? 40_000_000 : 85_000_000))
                // A model thinks before its first word; so does this. With
                // an answer that started at once, the typing indicator
                // was never laid out in the Simulator, and what only
                // happens while it is on screen (an animated scroll of
                // the transcript that never settled, see
                // `ChatView.transcriptEnd`) showed up in UI tests only
                // when the Mac was busy.
                try? await Task.sleep(nanoseconds: 400_000_000)
                var shown = ""
                for word in reply.split(separator: " ", omittingEmptySubsequences: false) {
                    if Task.isCancelled { break }
                    shown += (shown.isEmpty ? "" : " ") + word
                    continuation.yield(shown)
                    try? await Task.sleep(nanoseconds: pace)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    #endif

    /// Drop all live sessions (e.g. after clearing a chat or changing settings).
    /// Both backends drop to nil so the next turn rebuilds WITH history —
    /// recreating an empty Apple Intelligence session here would silently
    /// erase conversation memory (the send path only seeds history when no
    /// session exists).
    func resetSessions() {
        // Not while this device is answering for another one: Clear Chat
        // here must not cut that answer off. Its session is dropped when
        // it ends, or when this device's own chat next needs the model.
        if !link.server.isAnswering {
            mlx.dropSession()
            linkSessionOwner = nil
        }
        appleIntelligence.dropSession()
        link.client.dropSession()

        // Refresh the stored model copy so localized descriptions follow
        // the current app language.
        if let fresh = AIModel.model(withId: selectedModel.id) ?? link.model(withId: selectedModel.id) {
            selectedModel = fresh
        }
    }

    /// Called when the user deletes a model's files: frees its RAM if loaded
    /// and forgets the download approval so it never silently re-downloads.
    func modelWasDeleted(_ model: AIModel) {
        if mlx.loadedModelId == model.id {
            mlx.unload()
        }
        forgetApproval(of: model)
    }

    // MARK: - Status for UI

    /// Models that were downloaded but refused to load. A community model can
    /// be perfectly present on disk and still be unusable - the wrong
    /// architecture, an unsupported quantization - and reporting "Ready" for
    /// one meant every message failed against a screen that said all was well.
    private var failedToLoad: Set<String> = []

    func noteLoadFailure(for model: AIModel) {
        failedToLoad.insert(model.id)
    }

    func noteLoadSucceeded(for model: AIModel) {
        failedToLoad.remove(model.id)
        if lastLoadFailure?.modelId == model.id { lastLoadFailure = nil }
    }

    // MARK: - A model that did not fit

    /// Why the last load failed, kept for the screens the user is sent to
    /// next (Setup, the picker): the reason in words, and the smaller
    /// model that would fit, so "couldn't be loaded" comes with a way on.
    struct LoadFailure: Equatable {
        var modelId: String
        var message: String
        var smallerModelId: String?
    }

    @Published private(set) var lastLoadFailure: LoadFailure?

    /// The next smaller model that fits, when `error` says a model did not
    /// fit in memory. For a screen that shows the error and wants to offer
    /// the way out as a button.
    func smallerAlternative(for error: Error) -> AIModel? {
        guard case MLXError.modelDoesNotFit(_, let smallerId) = error, let smallerId else { return nil }
        return AIModel.model(withId: smallerId)
    }

    /// Switch to `model`, the smaller one offered after a failed load, and
    /// forget the failure it answers.
    func switchToSmallerModel(_ model: AIModel) {
        lastLoadFailure = nil
        approveDownload(for: model)
        select(model)
    }

    var status: Status {
        if mlx.isDownloading { return .downloading(mlx.downloadProgress) }
        if mlx.isPreparingModel { return .preparing }
        if selectedModel.backend == .deviceLink {
            // Nothing to set up on this device. Whether the other one can
            // be reached is said when it is asked, with a way on.
            return .ready(selectedModel.name)
        }
        if selectedModel.backend == .appleIntelligence {
            return appleIntelligence.isAvailable
                ? .ready(selectedModel.name)
                : .needsSetup
        }
        if failedToLoad.contains(selectedModel.id) { return .needsSetup }
        if selectedModel.isDownloaded || mlx.loadedModelId == selectedModel.id {
            return .ready(selectedModel.name)
        }
        return .needsSetup
    }
}

// MARK: - Carrying on without the other device

extension ChatEngine {

    /// The model on this device that takes over when another device
    /// cannot answer: the built-in one where there is one, else the most
    /// capable model already downloaded. Nil when this device has none.
    var localFallbackModel: AIModel? {
        if appleIntelligence.isAvailable { return .appleIntelligence }
        return AIModel.builtInModels.first { $0.fitsThisDevice() && $0.isDownloaded }
            ?? AIModel.allModels.first { $0.fitsThisDevice() && $0.isDownloaded }
    }

    /// Switches to `localFallbackModel` after an answer from another
    /// device was interrupted. The chat goes on from what is saved,
    /// the part of the answer that arrived included. False when this
    /// device has no model to switch to.
    @discardableResult
    func continueOnLocalModel() -> Bool {
        guard let model = localFallbackModel else { return false }
        link.client.interruption = nil
        select(model)
        return true
    }
}

// MARK: - Answering for another device

extension ChatEngine: DeviceLinkEngine {

    /// What this device offers its paired devices: the downloaded models
    /// it can run. Never Apple Intelligence (the other device has its
    /// own or cannot have it), and nothing that would start a download.
    func linkOfferedModels() -> [DeviceLinkModelInfo] {
        #if targetEnvironment(simulator)
        // The Simulator's echo engine answers for any model; one stands
        // in so the link can be exercised end to end there.
        let models = [AIModel.recommendedDownloadModel]
        #else
        let models = AIModel.allModels.filter { $0.isDownloaded && $0.fitsThisDevice() }
        #endif
        return models.map { model in
            DeviceLinkModelInfo(
                id: model.id, name: model.name, sizeBytes: model.sizeBytes, supportsVision: model.supportsVision,
                contextWindow: MLXService.effectiveContextWindow(for: model, requested: settings.contextWindow))
        }
    }

    private func linkModel(_ id: String) -> AIModel? {
        guard linkOfferedModels().contains(where: { $0.id == id }) else { return nil }
        return AIModel.model(withId: id)
    }

    func linkRefusal(for request: DeviceLinkRequest) -> DeviceLinkFailureCode? {
        guard let model = linkModel(request.modelId) else { return .modelUnavailable }
        // Serious is where this device's own answers are already kept
        // short; it does not take on someone else's then.
        if ThermalPolicy.answerAction(for: ThermalMonitor.currentLevel) != .proceed { return .tooHot }
        // Its own user comes first: a model loading, an answer being
        // written, a translation or a summary in progress.
        if utilityInUse || mlx.isBusy { return .busy }
        if !model.fitsThisDevice() { return .modelDoesNotFit }
        return nil
    }

    var linkLastAnswerReachedLimit: Bool {
        mlx.lastAnswerReachedLimit
    }

    func linkAnswer(_ request: DeviceLinkRequest, owner: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task { @MainActor [weak self] in
                guard let self, let model = self.linkModel(request.modelId) else {
                    continuation.finish(throwing: DeviceLinkFailure(code: .modelUnavailable))
                    return
                }
                do {
                    if let oneShot = request.oneShot {
                        // Outside any session: the chat's is untouched.
                        guard let text = await self.complete(
                            model: model, prompt: request.prompt, instructions: oneShot.instructions,
                            maxTokens: min(max(oneShot.maxTokens, 16), 2_048)) else {
                            throw DeviceLinkFailure(code: .failed)
                        }
                        continuation.yield(text)
                        continuation.finish()
                        return
                    }
                    if let seed = request.seed {
                        try await self.startLinkSession(model: model, seed: seed, owner: owner)
                    } else if !self.holdsLinkSession(owner: owner, model: model) {
                        throw DeviceLinkFailure(code: .sessionExpired)
                    }
                    let image = request.image.flatMap { UIImage(data: $0) }
                    let stream = self.rawStream(
                        model: model, prompt: request.prompt, image: image,
                        blocksCJK: request.blocksCJK, blocksCyrillic: request.blocksCyrillic,
                        temperature: nil)
                    for try await snapshot in stream {
                        if Task.isCancelled { break }
                        // Critical in the middle of an answer: it ends
                        // here. The asking device keeps what it has and
                        // is told why.
                        if ThermalPolicy.answerAction(for: ThermalMonitor.currentLevel) == .pause {
                            throw DeviceLinkFailure(code: .tooHot)
                        }
                        continuation.yield(snapshot)
                    }
                    if Task.isCancelled {
                        // Stopped mid-answer: the session's cache ends in
                        // half a turn and is not continued.
                        self.endLinkSession()
                    }
                    continuation.finish()
                } catch let failure as DeviceLinkFailure {
                    if failure.code != .sessionExpired { self.endLinkSession() }
                    continuation.finish(throwing: failure)
                } catch MLXError.modelDoesNotFit {
                    self.endLinkSession()
                    continuation.finish(throwing: DeviceLinkFailure(code: .modelDoesNotFit))
                } catch is CancellationError {
                    self.endLinkSession()
                    continuation.finish(throwing: DeviceLinkFailure(code: .cancelled))
                } catch {
                    self.endLinkSession()
                    continuation.finish(throwing: DeviceLinkFailure(code: .failed))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Loads the model if need be and starts a session from what the
    /// asking device sent: its instructions and its chat, nothing of this
    /// device's (no persona, no memory, no project).
    private func startLinkSession(model: AIModel, seed: DeviceLinkSeed, owner: String) async throws {
        #if !targetEnvironment(simulator)
        try await load(model)
        mlx.startSession(
            model: model,
            history: seed.history.map { (role: $0.role, content: $0.content) },
            // Never this device's own prompt, which carries its user's
            // remembered facts: an asker that sent none gets the plain one.
            instructions: seed.instructions ?? MLXService.basePrompt)
        #endif
        linkSessionOwner = (owner, model.id)
    }

    private func holdsLinkSession(owner: String, model: AIModel) -> Bool {
        guard let held = linkSessionOwner, held.owner == owner, held.modelId == model.id else { return false }
        #if targetEnvironment(simulator)
        return true
        #else
        return mlx.hasSession(for: model)
        #endif
    }

    private func endLinkSession() {
        guard linkSessionOwner != nil else { return }
        linkSessionOwner = nil
        mlx.dropSession()
    }

    func linkEndSession(ownerPrefix: String) {
        guard let held = linkSessionOwner, held.owner.hasPrefix(ownerPrefix), !link.server.isAnswering else { return }
        endLinkSession()
    }

    /// This device's own user is about to use the engine: an answer
    /// being written for another device is given up, and the session it
    /// held is no longer that device's.
    fileprivate func noteLocalUse() {
        link.server.localUseBegan()
        linkSessionOwner = nil
    }
}
