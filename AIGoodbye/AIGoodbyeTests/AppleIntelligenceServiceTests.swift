//
//  AppleIntelligenceServiceTests.swift
//  AIGoodbyeTests
//
//  What of the Apple Intelligence engine can be checked without its model:
//  how it reports that it is not available, that nothing is started or
//  answered then, the room it leaves in its 4K window, and its messages.
//
//  The debug switch AIG_FORCE_NO_AI makes the service behave as on a device
//  without Apple Intelligence, whatever the machine running the tests has.
//  Answers themselves come from Apple's framework and are not tested here.
//

import Foundation
import Testing
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct AppleIntelligenceServiceTests {

    /// Runs `body` as on a device without Apple Intelligence.
    private func withoutAppleIntelligence(_ body: () async throws -> Void) async rethrows {
        let before = ProcessInfo.processInfo.environment["AIG_FORCE_NO_AI"]
        setenv("AIG_FORCE_NO_AI", "1", 1)
        defer {
            if let before { setenv("AIG_FORCE_NO_AI", before, 1) } else { unsetenv("AIG_FORCE_NO_AI") }
        }
        try await body()
    }

    @Test func onADeviceWithoutItTheServiceSaysSoAndStartsNothing() async {
        await withoutAppleIntelligence {
            let service = AppleIntelligenceService()
            #expect(!service.isAvailable)
            #expect(service.availability == .unavailable(L10n.text("This device doesn't support Apple Intelligence.")))
            #expect(service.unsupportedLanguageName == nil)

            // A session is not built for a model that is not there.
            service.startSession(history: [("user", "Hallo"), ("assistant", "Guten Tag")], instructions: "Antworte kurz.")
            #expect(!service.hasSession)
            service.dropSession()
            #expect(!service.hasSession)
        }
    }

    @Test func askingWithoutASessionFailsWithAMessageInsteadOfHanging() async {
        await withoutAppleIntelligence {
            let service = AppleIntelligenceService()
            var received: [String] = []
            do {
                for try await snapshot in service.respondStream(prompt: "Wie weit ist es nach Bregenz?", temperature: 0.7) {
                    received.append(snapshot)
                }
                Issue.record("an answer came from a service that has no session")
            } catch let error as AppleIntelligenceError {
                guard case .notReady = error else {
                    Issue.record("expected notReady, got \(error)")
                    return
                }
                #expect(error.errorDescription?.isEmpty == false)
            } catch {
                Issue.record("unexpected error \(error)")
            }
            #expect(received.isEmpty)
        }
    }

    @Test func availabilityIsLookedUpAgainWhenAsked() async {
        let service = AppleIntelligenceService()
        let real = service.availability
        await withoutAppleIntelligence {
            service.refreshAvailability()
            #expect(!service.isAvailable)
        }
        // Switched back on in Settings while the app was in the background:
        // the next look finds what is really there.
        service.refreshAvailability()
        #expect(service.availability == real)
        if case .unavailable(let reason) = real {
            #expect(!reason.isEmpty)
            #expect(!service.isAvailable)
        } else {
            #expect(service.isAvailable)
        }
    }

    @Test func theEngineOffersItOnlyWhenItIsAvailable() async {
        await withoutAppleIntelligence {
            let engine = ChatEngine(settings: SettingsManager())
            #expect(!engine.appleIntelligence.isAvailable)
            #expect(!engine.availableChoices.contains { $0.backend == .appleIntelligence })
            #expect(!engine.hasSession(for: .appleIntelligence))
            // Nothing to adopt: the selection stays a downloadable model.
            let selected = engine.selectedModel
            engine.adoptAppleIntelligenceIfNothingDownloaded()
            #expect(engine.selectedModel.id == selected.id)
        }
    }

    @Test func theWindowLeavesRoomForTheAnswer() {
        // 4,096 tokens for instructions, history and answer together.
        #expect(AppleIntelligenceService.contextWindowTokens == 4096)
        #expect(AppleIntelligenceService.seedBudgetTokens < AppleIntelligenceService.contextWindowTokens / 2 + 1)
        #expect(AppleIntelligenceService.memoryBudgetTokens < AppleIntelligenceService.seedBudgetTokens)
        #expect(AppleIntelligenceService.memoryBudgetTokens > 0)

        // History seeded into a session is cut to what fits: the newest
        // turns, within the budget the service passes on.
        let long = (0..<60).flatMap { index in
            [(role: "user", content: "Frage \(index): " + String(repeating: "Wie weit ist es nach Bregenz? ", count: 12)),
             (role: "assistant", content: "Antwort \(index): " + String(repeating: "Neun Kilometer am See entlang. ", count: 12))]
        }
        let kept = MLXService.trimHistory(long, tokenBudget: AppleIntelligenceService.seedBudgetTokens)
        #expect(!kept.isEmpty)
        #expect(kept.count < long.count)
        #expect(kept.last?.content == long.last?.content)
        let cost = kept.reduce(0) { $0 + MLXService.weightedLength(of: $1.content) } / 3
        #expect(cost <= AppleIntelligenceService.seedBudgetTokens)
    }

    @Test func aLanguageIsNamedInTheAppsLanguage() {
        let german = AppleIntelligenceService.languageName(of: Locale(identifier: "de_AT"))
        #expect(!german.isEmpty)
        #expect(german == L10n.locale.localizedString(forLanguageCode: "de"))
        #expect(AppleIntelligenceService.languageName(of: Locale(identifier: "uk")) == L10n.locale.localizedString(forLanguageCode: "uk"))
        #expect(AppleIntelligenceService.languageName(of: Locale(identifier: "zh-Hant_HK")) == L10n.locale.localizedString(forLanguageCode: "zh"))
    }

    @Test func itsErrorsSayWhatToDo() {
        let notReady = AppleIntelligenceError.notReady.errorDescription ?? ""
        let tooLong = AppleIntelligenceError.contextExceeded.errorDescription ?? ""
        #expect(!notReady.isEmpty)
        #expect(!tooLong.isEmpty)
        #expect(notReady != tooLong)
        #expect(AppleIntelligenceError.generation("Bitte anders fragen.").errorDescription == "Bitte anders fragen.")
    }
}
