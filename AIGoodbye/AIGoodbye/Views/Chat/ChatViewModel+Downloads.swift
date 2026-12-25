//
//  ChatViewModel+Downloads.swift
//  AIGoodbye
//
//  The model a turn needs is not on the device yet: consent, pausing
//  and resuming the download, and answering once it has loaded.
//

import SwiftUI

extension ChatViewModel {

    // MARK: - Consent

    /// "Not Now" on the download sheet: the sent message would otherwise sit
    /// unanswered with no affordance. Offer a retry.
    func declineConsent() {
        consentRequest = nil
        showDeclinedBanner()
    }

    /// The sheet went away by any route - button, swipe, or a system
    /// dismissal. Approving sets `consentApproved` first, so this only fires
    /// for a genuine decline.
    func consentSheetDismissed() {
        guard !consentApproved else {
            consentApproved = false
            return
        }
        showDeclinedBanner()
    }

    private func showDeclinedBanner() {
        guard let last = lastRequest, errorBanner == nil, !isGenerating else { return }
        // A declined Regenerate leaves the previous answer in place; "your
        // message wasn't answered" would be untrue.
        guard last.replacingMessageId == nil else { return }
        errorBanner = ErrorBanner(
            message: L10n.text("The model isn't downloaded yet, so your message wasn't answered."),
            canRetry: true
        )
    }

    func approveConsentAndResend() {
        guard let request = consentRequest else { return }
        // Tell `consentSheetDismissed` this was an approval, not a decline.
        consentApproved = true
        appState?.engine.approveDownload(for: request.model)
        // If the user was on Apple Intelligence and needed a vision model,
        // keep their engine selection; the router picks the vision model
        // automatically for image messages. A model that was asked for one
        // answer only ("Try Again with Another Model") is downloaded and
        // answers; the chat keeps the model it has.
        if lastRequest?.answeringModel?.id == request.model.id {
            // Nothing to select.
        } else if appState?.engine.selectedModel.backend != .appleIntelligence {
            appState?.engine.select(request.model)
        } else if request.model.backend == .mlx && lastRequest?.image == nil {
            appState?.engine.select(request.model)
        }
        consentRequest = nil

        if let last = lastRequest {
            // Already marked not to persist the user message again, and it
            // carries every field (document id, summary seed, the answer a
            // Regenerate replaces).
            Task { await perform(last) }
        }
    }

    /// Stops the transfer the chip shows. What was downloaded is kept, so
    /// `resumeDownload` continues from there. A turn waiting on it stops
    /// quietly (`explainStoppedDownload`): the paused chip says what happened.
    func pauseDownload() {
        guard let mlx = appState?.engine.mlx, mlx.isDownloading, let id = mlx.loadingModelId,
              let model = AIModel.model(withId: id) else { return }
        pausedDownload = model
        mlx.cancelLoad(of: id)
    }

    /// The download to offer Resume and Remove for: the one paused from the
    /// card, or the chat's model when only part of it is here (a pause
    /// followed by a relaunch used to leave no card at all).
    var unfinishedDownload: AIModel? {
        guard let engine = appState?.engine, engine.mlx.loadingModelId == nil else { return nil }
        let candidate = pausedDownload ?? (engine.selectedModelIsMissing ? engine.selectedModel : nil)
        guard let model = candidate, model.backend == .mlx, !model.isDownloaded,
              !engine.abandonedDownloads.contains(model.id) else { return nil }
        let partial = ModelManager.shared.downloadedSizeBytes(for: model) >= ModelRow.Status.partialDownloadFloor
        return partial || pausedDownload != nil ? model : nil
    }

    /// Stop the download and delete what has arrived.
    func removeDownload(of model: AIModel) {
        guard let engine = appState?.engine else { return }
        if pausedDownload?.id == model.id { pausedDownload = nil }
        Task { await engine.removeDownload(of: model) }
    }

    func resumeDownload(of model: AIModel) {
        guard let appState else { return }
        pausedDownload = nil
        appState.engine.approveDownload(for: model)
        // A question left waiting for this model is answered once it loads.
        if lastRequest != nil, messages.last?.role == .user {
            answerWhenModelLoads(model, conversationId: currentConversationId)
        }
        let engine = appState.engine
        Task { [weak self] in
            do {
                try await engine.prepare(model)
            } catch is CancellationError {
                // Paused again, or the model was removed meanwhile.
            } catch {
                self?.errorBanner = ErrorBanner(message: error.localizedDescription, canRetry: false)
            }
        }
    }

    /// The turn waiting on `model`'s download was stopped. Whether the
    /// download stopped with it is only known a moment later: the loader
    /// cancels the transfer from its own main-actor hop, and only when no
    /// other screen (Setup) is still waiting for it. Saying "Download
    /// cancelled" while the chip kept counting up was simply untrue.
    func explainStoppedDownload(of model: AIModel, conversationId: UUID?) {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, let appState = self.appState,
                  self.currentConversationId == conversationId,
                  !self.isGenerating, self.errorBanner == nil else { return }
            // Paused from the chip, which says so; Resume answers it.
            if self.pausedDownload?.id == model.id { return }
            // Removed, or replaced by another choice: nothing was kept for
            // this question, and Try Again asks the model in use now.
            if appState.engine.abandonedDownloads.contains(model.id) {
                self.errorBanner = Self.unansweredBanner
                return
            }
            let mlx = appState.engine.mlx
            if mlx.loadingModelId == model.id || mlx.loadedModelId == model.id {
                self.answerWhenModelLoads(model, conversationId: conversationId)
            } else {
                self.errorBanner = Self.downloadCancelledBanner
            }
        }
    }

    private static var unansweredBanner: ErrorBanner {
        ErrorBanner(
            message: L10n.text("The model isn't downloaded yet, so your message wasn't answered."),
            canRetry: true
        )
    }

    private static var downloadCancelledBanner: ErrorBanner {
        ErrorBanner(
            message: L10n.text("Download cancelled, so your message wasn't answered. What was already downloaded is kept - tap Try Again to continue."),
            canRetry: true
        )
    }

    private static var waitingForDownloadBanner: ErrorBanner {
        ErrorBanner(
            message: L10n.text("Downloading in the background. Your message will be answered when it finishes."),
            canRetry: false
        )
    }

    /// Keeps `lastRequest` and asks it as soon as `model` is loaded, in the
    /// same chat. If the download ends without loading (failed, or cancelled
    /// from Settings), falls back to the retryable "Download cancelled".
    private func answerWhenModelLoads(_ model: AIModel, conversationId: UUID?) {
        guard lastRequest != nil else { return }
        errorBanner = Self.waitingForDownloadBanner
        modelWaitTask?.cancel()
        modelWaitTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, let mlx = self.appState?.engine.mlx else { return }
                // Another chat is open now: its composer is not this
                // question's place, and `loadConversation` dropped it.
                guard self.currentConversationId == conversationId else { return }
                if mlx.loadedModelId == model.id {
                    self.modelWaitTask = nil
                    if self.errorBanner == Self.waitingForDownloadBanner { self.errorBanner = nil }
                    if let last = self.lastRequest, !self.isGenerating {
                        await self.perform(last)
                    }
                    return
                }
                if mlx.loadingModelId != model.id, self.pausedDownload?.id != model.id {
                    self.modelWaitTask = nil
                    if self.errorBanner == Self.waitingForDownloadBanner {
                        let abandoned = self.appState?.engine.abandonedDownloads.contains(model.id) == true
                        self.errorBanner = abandoned ? Self.unansweredBanner : Self.downloadCancelledBanner
                    }
                    return
                }
            }
        }
    }
}
