//
//  ChatViewModel+Retry.swift
//  AIGoodbye
//
//  Stopping an answer, asking again, and the app leaving the
//  foreground mid-answer.
//

import SwiftUI

extension ChatViewModel {

    // MARK: - Stop / Retry / Regenerate

    func stopGeneration() {
        generationTask?.cancel()
    }

    /// The app is leaving the foreground. A downloaded model keeps issuing
    /// GPU work from the background, which iOS refuses and MLX turns into
    /// an uncaught exception - the app simply disappeared. Apple
    /// Intelligence answers run in a system process and are left alone.
    ///
    /// Only GPU work is stopped. A pure download needs no Metal, and the
    /// background URL session exists so a multi-gigabyte model keeps coming
    /// while the phone is locked; cancelling on `isBusy` killed it on every
    /// lock and the user came back to "Download cancelled".
    func pauseForBackground() {
        // The app may never come back to the foreground; keep the draft.
        saveDraft()
        // Not on a Mac. A window that is minimized, hidden or on another
        // desktop counts as in the background there, and a Mac lets it go
        // on using the GPU: an answer started before minimizing the
        // window is simply there when the window comes back.
        guard !DeviceCapability.isMac else { return }
        guard isGenerating, let appState, appState.engine.mlx.isUsingGPU else { return }
        generationTask?.cancel()
        backgroundStoppedAnswer = true
    }

    func resumeFromBackground() {
        guard backgroundStoppedAnswer else { return }
        backgroundStoppedAnswer = false
        if errorBanner == nil, lastRequest != nil {
            errorBanner = ErrorBanner(
                message: L10n.text("The answer was stopped because the app went to the background. Tap Try Again to continue."),
                canRetry: true
            )
        }
    }

    /// Cancel and WAIT. `cancel()` alone only requests cancellation - the
    /// task's finalizer still runs and will happily re-append the partial
    /// answer to a chat the user just cleared.
    func stopGenerationAndWait() async {
        let task = generationTask
        task?.cancel()
        await task?.value
    }

    func retryLastRequest() {
        guard !isGenerating, let last = lastRequest else { return }
        errorBanner = nil
        Task { await perform(last) }
    }

    /// The one way to re-ask a question already in the chat. Fields only the
    /// original send knew - the document id and the summary seed for a
    /// "summarize this" with no keywords to retrieve on - are taken from
    /// `lastRequest` when it was this same question; hand-built copies in
    /// three places used to drop them.
    private func reaskRequest(for userMessage: Message, replacing answerId: UUID?) -> PendingRequest {
        var request = PendingRequest(
            prompt: userMessage.modelFacingContent,
            displayMessage: userMessage.content,
            hiddenContext: userMessage.hiddenContext,
            // From disk if the cache was dropped by a memory warning;
            // otherwise the picture quietly vanished from the question.
            image: userMessage.attachmentId.flatMap { getImage(for: $0) },
            imageId: nil,
            attachmentType: nil,
            persistUserMessage: false
        )
        if let last = lastRequest, last.displayMessage == userMessage.content {
            request.documentId = last.documentId
            request.transientContext = last.transientContext
        }
        request.replacingMessageId = answerId
        return request
    }

    func regenerateLastResponse() {
        guard !isGenerating else { return }
        // A trailing question with no answer (an error, or Stop before the
        // first token) is what the user wants retried. Regenerating the
        // previous answer instead destroyed a good one and appended the
        // result under the wrong question.
        if let last = messages.last, last.role == .user {
            errorBanner = nil
            appState?.engine.resetSessions()
            let retry = reaskRequest(for: last, replacing: nil)
            Task { await perform(retry) }
            return
        }
        guard let lastAssistant = messages.last(where: { $0.role == .assistant }) else { return }
        regenerateResponse(for: lastAssistant)
    }

    /// - Parameter model: the model that writes this one new answer
    ///   ("Try Again with Another Model"); nil is the chat's own.
    func regenerateResponse(for message: Message, answeredBy model: AIModel? = nil) {
        guard !isGenerating, message.role == .assistant else { return }
        guard let messageIndex = messages.firstIndex(where: { $0.id == message.id }) else { return }

        // Find the preceding user message; use its model-facing content so
        // document questions regenerate with the document text.
        var sourceUser: Message?
        for i in stride(from: messageIndex - 1, through: 0, by: -1) where messages[i].role == .user {
            sourceUser = messages[i]
            break
        }
        guard let userMessage = sourceUser else { return }

        // The old answer is NOT deleted here: `perform` hides it and deletes
        // it only once a non-empty replacement has been saved. The session
        // is rebuilt from the history without it.
        errorBanner = nil
        appState?.engine.resetSessions()
        var retry = reaskRequest(for: userMessage, replacing: message.id)
        retry.answeringModel = model
        Task { await perform(retry) }
    }

    // MARK: - Which model answers

    /// The model for `request`: the chat's own, as the engine routes it,
    /// or the one "Try Again with Another Model" named for this request
    /// alone. That one is asked for its download like any other, and a
    /// picture it cannot see still goes to a model that can.
    func route(_ request: PendingRequest, engine: ChatEngine) throws -> AIModel {
        let hasImage = request.image != nil
        guard let model = request.answeringModel, !hasImage || model.supportsVision else {
            return try engine.route(hasImage: hasImage)
        }
        switch model.backend {
        case .mlx:
            if !model.isDownloaded, !engine.hasApprovedDownload(for: model) {
                throw ChatEngine.RouteError.needsDownloadConsent(model)
            }
            return model
        case .appleIntelligence:
            // Switched off in Settings since the menu was opened: the
            // chat's own model answers instead of nobody.
            return engine.appleIntelligence.isAvailable ? model : try engine.route(hasImage: hasImage)
        case .deviceLink:
            return engine.link.model(withId: model.id) == nil ? try engine.route(hasImage: hasImage) : model
        }
    }
}
