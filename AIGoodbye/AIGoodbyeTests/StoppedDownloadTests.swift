//
//  StoppedDownloadTests.swift
//
//  A download must be possible to stop: choosing another model or removing
//  the model ends it for good.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
@Suite(.serialized)
struct StoppedDownloadTests {
    private func makeEngine() -> ChatEngine {
        ChatEngine(settings: SettingsManager())
    }

    /// Runs `body` with no stored selection and no approvals, then puts
    /// back what was stored.
    private func onCleanSelection(_ body: () async -> Void) async {
        let keys = ["selectedModelId", "approvedModelDownloads"]
        let defaults = UserDefaults.standard
        let saved = keys.map { defaults.object(forKey: $0) }
        keys.forEach(defaults.removeObject(forKey:))
        defer {
            for (key, value) in zip(keys, saved) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        await body()
    }

    private var large: AIModel { AIModel.model(withId: "gemma4-e4b")! }
    private var small: AIModel { AIModel.model(withId: "qwen3-vl-2b")! }

    @Test func choosingAnotherModelForgetsTheOneStillMissing() async {
        await onCleanSelection {
            let engine = makeEngine()
            engine.select(large)
            engine.approveDownload(for: large)
            #expect(engine.selectedModelIsMissing)

            engine.select(small)

            #expect(!engine.hasApprovedDownload(for: large))
            #expect(engine.abandonedDownloads.contains(large.id))
        }
    }

    @Test func approvingAgainClearsTheStop() async {
        await onCleanSelection {
            let engine = makeEngine()
            engine.select(large)
            engine.select(small)

            engine.approveDownload(for: large)

            #expect(!engine.abandonedDownloads.contains(large.id))
        }
    }

    @Test func removingTheChatsDownloadMovesToAnotherModel() async {
        await onCleanSelection {
            let engine = makeEngine()
            engine.select(large)
            engine.approveDownload(for: large)

            await engine.removeDownload(of: large)

            #expect(engine.selectedModel.id != large.id)
            #expect(!engine.hasApprovedDownload(for: large))
        }
    }

    @Test func theAppSaysWhenTheNamedModelIsNotHereYet() {
        let missing = AppFacts.Assistant(appVersion: "4.0.2", modelName: "Gemma 4 E4B", modelMaker: "Google",
                                         seesPictures: true, installed: false)
        var here = missing
        here.installed = true
        for language in AppLanguage.allCases where language != .automatic {
            let without = AppFacts.selfAnswer(.model, assistant: missing, language: language)
            let with = AppFacts.selfAnswer(.model, assistant: here, language: language)
            #expect(without.hasSuffix(with))
            #expect(without.count > with.count)
            #expect(!without.contains("{model}"))
        }
    }
}
