//
//  ChatEngineRoutingTests.swift
//  AIGoodbyeTests
//
//  Which model answers: the selected one, a vision model for a picture,
//  Apple Intelligence when it is there, and when the user has to agree to
//  a download first. Also what the engine reports as its status, and that
//  only one one-shot task holds it at a time.
//
//  The engine keeps the selection and the download approvals in the app's
//  own UserDefaults; each test puts back what it found. What is routed
//  depends on which models are on disk and whether Apple Intelligence is
//  available where the tests run, so each expectation is stated for the
//  situation actually found.
//

import Foundation
import Testing
import UIKit
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct ChatEngineRoutingTests {

    private static let keys = ["selectedModelId", "approvedModelDownloads"]

    /// Runs `body` with no stored selection and no approvals, then puts
    /// back what was stored.
    private func onCleanSelection(_ body: () async throws -> Void) async rethrows {
        let defaults = UserDefaults.standard
        let saved = Self.keys.map { defaults.object(forKey: $0) }
        Self.keys.forEach(defaults.removeObject(forKey:))
        defer {
            for (key, value) in zip(Self.keys, saved) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        try await body()
    }

    private func makeEngine() -> ChatEngine {
        ChatEngine(settings: SettingsManager())
    }

    /// A model that fits this device and is not on disk.
    private func missingModel(vision: Bool) -> AIModel? {
        AIModel.builtInModels.first {
            $0.backend == .mlx && $0.supportsVision == vision && $0.fitsThisDevice() && !$0.isLegacy && !$0.isDownloaded
        } ?? (vision ? AIModel.builtInModels.first { $0.supportsVision && $0.fitsThisDevice() && !$0.isDownloaded } : nil)
    }

    private var somethingIsDownloaded: Bool {
        AIModel.allModels.contains { $0.isDownloaded }
    }

    // MARK: - First launch

    @Test func theFirstChoiceIsWhatCanAnswerRightAway() async {
        await onCleanSelection {
            let engine = makeEngine()
            if engine.appleIntelligence.isAvailable {
                #expect(engine.selectedModel.backend == .appleIntelligence)
                #expect(engine.status == .ready(engine.selectedModel.name))
            } else if let onDisk = AIModel.builtInModels.first(where: { $0.fitsThisDevice() && $0.isDownloaded }) {
                #expect(engine.selectedModel.id == onDisk.id)
            } else {
                #expect(engine.selectedModel.id == AIModel.recommendedDownloadModel.id)
                #expect(engine.status == .needsSetup)
            }
            // Choosing nothing stores nothing.
            #expect(UserDefaults.standard.string(forKey: "selectedModelId") == nil)
        }
    }

    @Test func theSelectionIsRememberedAndAnUnknownOneIsIgnored() async throws {
        try await onCleanSelection {
            let engine = makeEngine()
            let model = try #require(AIModel.builtInModels.first { $0.id != engine.selectedModel.id && $0.fitsThisDevice() })
            engine.select(model)
            #expect(engine.selectedModel.id == model.id)
            #expect(UserDefaults.standard.string(forKey: "selectedModelId") == model.id)
            #expect(makeEngine().selectedModel.id == model.id)

            // A model that no longer exists (removed from the catalog).
            UserDefaults.standard.set("gibt-es-nicht", forKey: "selectedModelId")
            let fallback = makeEngine()
            #expect(AIModel.model(withId: fallback.selectedModel.id) != nil)
            #expect(fallback.selectedModel.id != "gibt-es-nicht")
        }
    }

    // MARK: - Text

    @Test func aModelThatIsNotOnDiskNeedsTheUsersConsentOnce() async throws {
        try await onCleanSelection {
            let engine = makeEngine()
            let model = try #require(missingModel(vision: true))
            engine.select(model)
            #expect(!engine.hasApprovedDownload(for: model))
            #expect(engine.status == .needsSetup)

            do {
                _ = try engine.route(hasImage: false)
                Issue.record("routed to a model that was neither downloaded nor approved")
            } catch ChatEngine.RouteError.needsDownloadConsent(let wanted) {
                #expect(wanted.id == model.id)
            }

            engine.approveDownload(for: model)
            engine.approveDownload(for: model)
            #expect(engine.hasApprovedDownload(for: model))
            #expect(UserDefaults.standard.stringArray(forKey: "approvedModelDownloads") == [model.id])
            #expect(try engine.route(hasImage: false).id == model.id)
            // The approval is the user's, not this engine's.
            #expect(makeEngine().hasApprovedDownload(for: model))

            // Deleting the model's files takes the approval back: it must
            // not download itself again.
            engine.modelWasDeleted(model)
            #expect(!engine.hasApprovedDownload(for: model))
            #expect(throws: ChatEngine.RouteError.self) { try engine.route(hasImage: false) }
        }
    }

    @Test func appleIntelligenceAnswersTextWhenItIsThere() async throws {
        try await onCleanSelection {
            let engine = makeEngine()
            engine.select(.appleIntelligence)
            #expect(engine.selectedModel.backend == .appleIntelligence)
            if engine.appleIntelligence.isAvailable {
                #expect(try engine.route(hasImage: false).backend == .appleIntelligence)
                #expect(engine.status == .ready(AIModel.appleIntelligence.name))
                #expect(engine.availableChoices.first?.backend == .appleIntelligence)
            } else {
                #expect(engine.status == .needsSetup)
                #expect(!engine.availableChoices.contains { $0.backend == .appleIntelligence })
                if let onDisk = AIModel.allModels.first(where: { $0.isDownloaded }) {
                    // It went away: a model on disk takes over.
                    #expect(try engine.route(hasImage: false).id == onDisk.id)
                } else {
                    do {
                        _ = try engine.route(hasImage: false)
                        Issue.record("routed with nothing to answer")
                    } catch ChatEngine.RouteError.needsDownloadConsent(let wanted) {
                        #expect(wanted.id == AIModel.recommendedDownloadModel.id)
                    }
                }
            }
        }
    }

    // MARK: - Pictures

    @Test func aPictureGoesToTheSelectedVisionModel() async throws {
        try await onCleanSelection {
            let engine = makeEngine()
            let model = try #require(missingModel(vision: true))
            engine.select(model)
            #expect(throws: ChatEngine.RouteError.self) { try engine.route(hasImage: true) }
            engine.approveDownload(for: model)
            #expect(try engine.route(hasImage: true).id == model.id)

            // Hands-free screens must not start a download in the middle of
            // a turn: approved is not enough for them.
            do {
                _ = try engine.route(hasImage: true, requiresDownloaded: true)
                Issue.record("a hands-free screen was routed to a model that is not on disk")
            } catch ChatEngine.RouteError.visionNeedsDownloadedModel(let wanted) {
                #expect(wanted.id == model.id)
            }
        }
    }

    @Test func aPictureWithAppleIntelligenceSelectedBorrowsTheSmallestVisionModel() async throws {
        try await onCleanSelection {
            let engine = makeEngine()
            engine.select(.appleIntelligence)
            let onDisk = AIModel.allModels.filter { $0.supportsVision && $0.fitsThisDevice() && $0.isDownloaded }
            if onDisk.isEmpty {
                // Nothing on disk and nothing approved: say which model
                // would be needed.
                do {
                    _ = try engine.route(hasImage: true)
                    Issue.record("routed a picture with no vision model")
                } catch ChatEngine.RouteError.visionNeedsDownloadedModel(let wanted) {
                    #expect(wanted.id == AIModel.recommendedDownloadModel.id)
                }
                // Two approved: the smaller one, not the first in the list.
                let candidates = AIModel.allModels
                    .filter { $0.supportsVision && $0.fitsThisDevice() }
                    .sorted { $0.sizeBytes > $1.sizeBytes }
                guard candidates.count >= 2 else { return }
                engine.approveDownload(for: candidates[0])
                #expect(try engine.route(hasImage: true).id == candidates[0].id)
                engine.approveDownload(for: try #require(candidates.last))
                #expect(try engine.route(hasImage: true).id == candidates.last?.id)
            } else {
                // A model on disk is used before one that is only approved,
                // and of those on disk the smallest.
                let smallest = try #require(onDisk.min { $0.sizeBytes < $1.sizeBytes })
                #expect(try engine.route(hasImage: true).id == smallest.id)
                #expect(try engine.route(hasImage: true, requiresDownloaded: true).id == smallest.id)
            }
            // The selection itself is untouched by borrowing.
            #expect(engine.selectedModel.backend == .appleIntelligence)
        }
    }

    @Test func aTextOnlyModelDoesNotAnswerPictures() async throws {
        try await onCleanSelection {
            let engine = makeEngine()
            guard let textOnly = AIModel.allModels.first(where: { $0.backend == .mlx && !$0.supportsVision && $0.fitsThisDevice() }) else {
                // Every model in the catalog sees pictures.
                return
            }
            engine.select(textOnly)
            engine.approveDownload(for: textOnly)
            if let routed = try? engine.route(hasImage: true) {
                #expect(routed.supportsVision)
                #expect(routed.id != textOnly.id)
            }
            let forText = try engine.route(hasImage: false)
            #expect(forText.id == textOnly.id)
        }
    }

    // MARK: - The picker's list

    @Test func thePickerOffersOnlyWhatThisDeviceCanRun() async {
        await onCleanSelection {
            let engine = makeEngine()
            let choices = engine.availableChoices
            #expect(!choices.isEmpty)
            #expect(Set(choices.map(\.id)).count == choices.count)
            #expect(choices.allSatisfy { $0.fitsThisDevice() })
            // Models of earlier versions only for those who still have them.
            #expect(choices.allSatisfy { !$0.isLegacy || $0.isDownloaded })
            #expect(choices.contains { $0.backend == .appleIntelligence } == engine.appleIntelligence.isAvailable)
            if engine.appleIntelligence.isAvailable {
                #expect(choices.first?.backend == .appleIntelligence)
            }
        }
    }

    // MARK: - Status

    @Test func aModelThatFailedToLoadIsNotReportedAsReady() async throws {
        try await onCleanSelection {
            let engine = makeEngine()
            let model = try #require(missingModel(vision: true))
            engine.select(model)
            #expect(engine.status == .needsSetup)
            engine.noteLoadFailure(for: model)
            #expect(engine.status == .needsSetup)
            // Approving the download again is a fresh attempt.
            engine.approveDownload(for: model)
            engine.noteLoadSucceeded(for: model)
            #expect(engine.status == (model.isDownloaded ? .ready(model.name) : .needsSetup))
            #expect(engine.hasSession(for: model) == false)
        }
    }

    @Test func onlyOneOneShotTaskHoldsTheEngineAtATime() async {
        await onCleanSelection {
            let engine = makeEngine()
            #expect(engine.claimUtility())
            #expect(!engine.claimUtility())
            // Nothing is unloaded under the task that holds the engine.
            engine.releaseBorrowedVisionModel(AIModel.recommendedDownloadModel)
            engine.releaseUtility()
            #expect(engine.claimUtility())
            engine.releaseUtility()
            engine.releaseBorrowedVisionModel(nil)
        }
    }

    @Test func everyRoutingProblemSaysWhatToDo() {
        let model = AIModel.recommendedDownloadModel
        let consent = ChatEngine.RouteError.needsDownloadConsent(model).errorDescription ?? ""
        let vision = ChatEngine.RouteError.visionNeedsDownloadedModel(model).errorDescription ?? ""
        #expect(consent.contains(model.name))
        #expect(vision.contains(model.name))
        #expect(consent != vision)
        #expect(ChatEngine.RouteError.nothingAvailable("Kein Modell.").errorDescription == "Kein Modell.")
    }

    #if targetEnvironment(simulator)
    /// In the Simulator, where MLX cannot run, a downloaded model's answer
    /// is a canned one that still streams and still stops.
    @Test func theSimulatorAnswerStreamsAsGrowingSnapshotsAndStops() async throws {
        var snapshots: [String] = []
        for try await snapshot in ChatEngine.simulatorEchoStream(prompt: "Hallo aus Lindau", hasImage: true, reply: "eins zwei drei") {
            snapshots.append(snapshot)
        }
        #expect(snapshots == ["eins", "eins zwei", "eins zwei drei"])

        var first: String?
        for try await snapshot in ChatEngine.simulatorEchoStream(prompt: "Hallo aus Lindau", hasImage: true) {
            first = snapshot
            break
        }
        #expect(first?.isEmpty == false)
    }
    #endif
}
