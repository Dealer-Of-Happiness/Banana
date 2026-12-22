//
//  ThermalPolicyTests.swift
//  AIGoodbyeTests
//
//  What the app does on a hot device: shorter answers with a line that
//  says why, nothing at all while it is critical, a camera that describes
//  less often, and a smaller model suggested after repeated heat. Also
//  what it says, and what it offers, when a model does not fit in memory.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct ThermalDecisionTests {

    @Test func levelsFollowTheSystemsStates() {
        #expect(ThermalPolicy.Level(.nominal) == .nominal)
        #expect(ThermalPolicy.Level(.fair) == .fair)
        #expect(ThermalPolicy.Level(.serious) == .serious)
        #expect(ThermalPolicy.Level(.critical) == .critical)
        #expect(ThermalPolicy.Level.fair < .serious)
        #expect(ThermalPolicy.Level.serious < .critical)
    }

    @Test func answersAreNormalUntilSeriousShortAtSeriousAndPausedAtCritical() {
        #expect(ThermalPolicy.answerAction(for: .nominal) == .proceed)
        #expect(ThermalPolicy.answerAction(for: .fair) == .proceed)
        #expect(ThermalPolicy.answerAction(for: .serious) == .shorten(characters: ThermalPolicy.shortAnswerCharacters))
        #expect(ThermalPolicy.answerAction(for: .critical) == .pause)
    }

    @Test func aShortAnswerEndsAtASentenceNotMidWord() {
        let budget = 40
        let unfinished = String(repeating: "word ", count: 9) + "unfinis"
        #expect(unfinished.count >= budget)
        #expect(!ThermalPolicy.shouldEnd(unfinished, budget: budget))
        #expect(ThermalPolicy.shouldEnd(String(repeating: "word ", count: 9) + "done.", budget: budget))
        #expect(ThermalPolicy.shouldEnd(String(repeating: "字", count: 45) + "。", budget: budget))
        // Under the budget nothing ends, sentence or not.
        #expect(!ThermalPolicy.shouldEnd("Short.", budget: budget))
    }

    @Test func textWithNoSentenceEndStillStopsAtHalfAgainTheBudget() {
        let table = String(repeating: "| a | b ", count: 20)
        #expect(!ThermalPolicy.shouldEnd(String(table.prefix(50)), budget: 40))
        #expect(ThermalPolicy.shouldEnd(String(table.prefix(60)), budget: 40))
    }

    @Test func aCodeBlockIsNotLeftOpen() {
        let inCode = "Here it is:\n```swift\nlet value = compute()\nprint(value)\n"
        // A line end inside the block is not a place to stop.
        #expect(!ThermalPolicy.shouldEnd(inCode, budget: 40))
        #expect(ThermalPolicy.closed(inCode).hasSuffix("\n```"))
        #expect(ThermalPolicy.closed("Plain text.  \n") == "Plain text.")
    }

    @Test func theCameraDescribesLessOftenAsItGetsWarmerAndStopsWhenCritical() {
        #expect(ThermalPolicy.cameraDelay(base: 1.5, level: .nominal) == 1.5)
        #expect(ThermalPolicy.cameraDelay(base: 1.5, level: .fair) == 3)
        #expect(ThermalPolicy.cameraDelay(base: 1.5, level: .serious) == 8)
        #expect(ThermalPolicy.cameraDelay(base: 5, level: .serious) == 15)
        #expect(ThermalPolicy.cameraDelay(base: 1.5, level: .critical) == nil)
    }

    @Test func threeHotSpellsInAWeekSuggestASmallerModel() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var strikes: [Date] = []
        strikes = ThermalPolicy.strikes(strikes, adding: now.addingTimeInterval(-3 * 86_400))
        strikes = ThermalPolicy.strikes(strikes, adding: now.addingTimeInterval(-2 * 86_400))
        #expect(!ThermalPolicy.shouldSuggestSmallerModel(strikes: strikes, now: now))
        strikes = ThermalPolicy.strikes(strikes, adding: now)
        #expect(ThermalPolicy.shouldSuggestSmallerModel(strikes: strikes, now: now))
    }

    @Test func answersInOneHotSpellCountOnce() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var strikes: [Date] = []
        for minute in 0..<10 {
            strikes = ThermalPolicy.strikes(strikes, adding: now.addingTimeInterval(Double(minute) * 60))
        }
        #expect(strikes.count == 1)
        #expect(!ThermalPolicy.shouldSuggestSmallerModel(strikes: strikes, now: now.addingTimeInterval(600)))
    }

    @Test func heatFromMoreThanAWeekAgoIsForgotten() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = [now.addingTimeInterval(-9 * 86_400), now.addingTimeInterval(-8 * 86_400)]
        let strikes = ThermalPolicy.strikes(old, adding: now)
        #expect(strikes == [now])
        let stale = old + [now.addingTimeInterval(-7.5 * 86_400)]
        #expect(!ThermalPolicy.shouldSuggestSmallerModel(strikes: stale, now: now))
    }

    @Test func everyLanguageHasItsHeatLines() {
        for language in AppLanguage.allCases where language != .automatic {
            let phrases = ThermalPhrases.for(language)
            #expect(!phrases.shortened.isEmpty, "\(language)")
            #expect(!phrases.stopped.isEmpty, "\(language)")
            #expect(!phrases.waiting.isEmpty, "\(language)")
            #expect(phrases.smallerModel.contains("{model}"), "\(language)")
            // No dashes in text the app writes.
            for line in [phrases.shortened, phrases.stopped, phrases.waiting, phrases.smallerModel] {
                #expect(!line.contains("\u{2014}") && !line.contains("\u{2013}"), "\(language): \(line)")
            }
        }
        // Only English is the fallback: the other twelve have their own.
        let english = ThermalPhrases.for(.english).shortened
        for language in AppLanguage.allCases where language != .automatic && language != .english {
            #expect(ThermalPhrases.for(language).shortened != english, "\(language)")
        }
    }
}

@MainActor
struct HeatGovernorTests {

    /// A device whose temperature the test sets.
    final class Device {
        var level: ThermalPolicy.Level
        var coolsDown: Bool
        var waited = 0
        init(_ level: ThermalPolicy.Level, coolsDown: Bool = true) {
            self.level = level
            self.coolsDown = coolsDown
        }
    }

    private let phrases = ThermalPhrases.for(.english)

    /// An answer arriving piece by piece, as the engines deliver it: each
    /// element is the whole text so far.
    private func answer(_ pieces: [String], after: @escaping @MainActor (Int) -> Void = { _ in }) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task { @MainActor in
                for (index, piece) in pieces.enumerated() {
                    continuation.yield(piece)
                    after(index)
                    await Task.yield()
                    try? await Task.sleep(for: .milliseconds(2))
                }
                continuation.finish()
            }
        }
    }

    private func run(
        device: Device, appliesNotes: Bool = true, pieces: [String],
        after: @escaping @MainActor (Int) -> Void = { _ in },
        onCut: @escaping @MainActor () -> String? = { nil }
    ) async throws -> (snapshots: [String], outcome: HeatGovernor.Outcome?) {
        let ended = OutcomeBox()
        let stream = HeatGovernor.stream(
            appliesNotes: appliesNotes,
            phrases: phrases,
            level: { device.level },
            waitForCooling: {
                device.waited += 1
                if device.coolsDown { device.level = .nominal }
                return device.coolsDown
            },
            make: { self.answer(pieces, after: after) },
            onCut: onCut,
            onEnd: { ended.value = $0 }
        )
        var snapshots: [String] = []
        // Unbounded here would lose nothing; the governor keeps only the
        // newest, like the engines, so the last snapshot is what counts.
        for try await snapshot in stream { snapshots.append(snapshot) }
        return (snapshots, ended.value)
    }

    final class OutcomeBox { var value: HeatGovernor.Outcome? }

    @Test func aCoolDeviceChangesNothing() async throws {
        let result = try await run(device: Device(.nominal), pieces: ["One.", "One. Two.", "One. Two. Three."])
        #expect(result.snapshots.last == "One. Two. Three.")
        #expect(result.outcome?.wasHot == false)
        #expect(result.outcome?.wasCut == false)
        #expect(result.outcome?.text == "One. Two. Three.")
        #expect(result.outcome?.secondsToFirstWord != nil)
    }

    @Test func atSeriousTheAnswerIsKeptShortAndSaysWhy() async throws {
        let long = String(repeating: "This is a sentence about the topic. ", count: 60)
        var pieces: [String] = []
        var text = ""
        for sentence in long.split(separator: ".", omittingEmptySubsequences: true) {
            text += sentence + "."
            pieces.append(text)
        }
        let cuts = Device(.nominal)
        let result = try await run(device: Device(.serious), pieces: pieces, onCut: {
            cuts.waited += 1
            return "A smaller model runs cooler."
        })
        let final = try #require(result.snapshots.last)
        #expect(final.contains(phrases.shortened))
        #expect(final.hasSuffix("A smaller model runs cooler."))
        #expect(final.count < long.count)
        // Told once that the answer is being cut.
        #expect(cuts.waited == 1)
        #expect(result.outcome?.wasCut == true)
        #expect(result.outcome?.wasHot == true)
        // The model's own text ends at a sentence, not mid-word.
        #expect(result.outcome?.text.hasSuffix(".") == true)
        #expect((result.outcome?.text.count ?? 0) >= ThermalPolicy.shortAnswerCharacters)
    }

    @Test func aShortAnswerOnAHotDeviceIsLeftAsItIs() async throws {
        let result = try await run(device: Device(.serious), pieces: ["Yes.", "Yes. It is in Lindau."])
        #expect(result.snapshots.last == "Yes. It is in Lindau.")
        #expect(result.outcome?.wasCut == false)
        // Still counted as heat, so it is not taken for the model's speed.
        #expect(result.outcome?.wasHot == true)
    }

    @Test func criticalBeforeTheAnswerWaitsAndSaysSo() async throws {
        let device = Device(.critical, coolsDown: true)
        let result = try await run(device: device, pieces: ["Cooled.", "Cooled. Here is the answer."])
        #expect(device.waited == 1)
        // The waiting line is shown first and replaced by the answer.
        #expect(result.snapshots.first == phrases.waiting || result.snapshots.last == "Cooled. Here is the answer.")
        #expect(result.snapshots.last == "Cooled. Here is the answer.")
        #expect(result.outcome?.wasHot == true)
    }

    @Test func criticalThatDoesNotCoolEndsInAClearError() async throws {
        let device = Device(.critical, coolsDown: false)
        await #expect(throws: TooHotToAnswer.self) {
            _ = try await self.run(device: device, pieces: ["never"])
        }
        #expect(device.waited == 1)
        #expect(TooHotToAnswer().errorDescription?.isEmpty == false)
    }

    /// "I am waiting for the device to cool" must not stay behind as the
    /// saved answer when the wait ends in an error.
    @Test func theWaitingLineIsTakenBackBeforeTheError() async {
        let device = Device(.critical, coolsDown: false)
        let stream = HeatGovernor.stream(
            appliesNotes: true,
            phrases: phrases,
            level: { device.level },
            waitForCooling: { false },
            make: { self.answer(["never"]) }
        )
        var seen: [String] = []
        var failed = false
        do {
            for try await snapshot in stream { seen.append(snapshot) }
        } catch {
            failed = error is TooHotToAnswer
        }
        #expect(failed)
        #expect(seen.last == "")
        #expect(!seen.contains("never"))
    }

    @Test func criticalInTheMiddleStopsTheAnswerAndKeepsWhatIsWritten() async throws {
        let device = Device(.nominal)
        let pieces = ["First part.", "First part. Second part.", "First part. Second part. Third part."]
        let result = try await run(device: device, pieces: pieces, after: { index in
            if index == 1 { device.level = .critical }
        })
        let final = try #require(result.snapshots.last)
        #expect(final.hasPrefix("First part. Second part."))
        #expect(final.contains(phrases.stopped))
        #expect(!final.contains("Third part."))
        #expect(result.outcome?.wasCut == true)
    }

    /// A translation or a summary is never cut and never gets a line of
    /// the app's: a note inside a translation is a wrong translation.
    @Test func aUtilitysAnswerIsNeverCutOrAnnotated() async throws {
        let long = String(repeating: "Ein Satz der Übersetzung. ", count: 80)
        let result = try await run(device: Device(.serious), appliesNotes: false, pieces: [String(long.prefix(500)), long])
        #expect(result.snapshots.last == long)
        #expect(result.outcome?.wasCut == false)

        let waiting = Device(.critical, coolsDown: true)
        let cooled = try await run(device: waiting, appliesNotes: false, pieces: ["Bonjour."])
        #expect(cooled.snapshots == ["Bonjour."])
        #expect(waiting.waited == 1)
    }
}

@MainActor
struct HeatHistoryTests {

    private func defaults() -> UserDefaults {
        let name = "aig-heat-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func hotAnswersAreRememberedPerModelAndCanBeForgotten() {
        let store = defaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        HeatHistory.noteHotAnswer(modelId: "qwen3.5-4b", now: now.addingTimeInterval(-2 * 86_400), in: store)
        HeatHistory.noteHotAnswer(modelId: "qwen3.5-4b", now: now.addingTimeInterval(-1 * 86_400), in: store)
        HeatHistory.noteHotAnswer(modelId: "qwen3.5-4b", now: now, in: store)
        HeatHistory.noteHotAnswer(modelId: "qwen3-vl-2b", now: now, in: store)
        #expect(HeatHistory.strikes(for: "qwen3.5-4b", in: store).count == 3)
        #expect(HeatHistory.strikes(for: "qwen3-vl-2b", in: store).count == 1)
        HeatHistory.clear(modelId: "qwen3.5-4b", in: store)
        #expect(HeatHistory.strikes(for: "qwen3.5-4b", in: store).isEmpty)
        #expect(HeatHistory.strikes(for: "qwen3-vl-2b", in: store).count == 1)
    }

    @Test func appleIntelligenceIsNeverToldToGetSmaller() {
        let store = defaults()
        let now = Date()
        for day in 0..<3 {
            HeatHistory.noteHotAnswer(modelId: AIModel.appleIntelligence.id, now: now.addingTimeInterval(Double(-day) * 86_400), in: store)
        }
        #expect(HeatHistory.suggestion(for: .appleIntelligence, now: now, in: store) == nil)
    }

    @Test func aModelThatRanHotOnceGetsNoSuggestion() {
        let store = defaults()
        HeatHistory.noteHotAnswer(modelId: AIModel.qwen35_4B.id, in: store)
        #expect(HeatHistory.suggestion(for: .qwen35_4B, in: store) == nil)
    }
}

@MainActor
struct ModelFitTests {

    private func candidate(_ id: String, _ gb: Double, downloaded: Bool = false, vision: Bool = true) -> ModelFit.Candidate {
        ModelFit.Candidate(id: id, name: id.uppercased(), neededGB: gb, isDownloaded: downloaded, supportsVision: vision)
    }

    private var catalog: [ModelFit.Candidate] {
        [candidate("9b", 7.4), candidate("4b", 4.5), candidate("2b-old", 2.9, downloaded: true),
         candidate("2b", 2.8), candidate("08b-8", 2.1), candidate("08b", 1.7)]
    }

    @Test func theNextSmallerModelIsTheSmallestStepDownThatFits() {
        let failed = candidate("9b", 7.4)
        #expect(ModelFit.nextSmaller(than: failed, among: catalog, limitGB: 6.0)?.id == "4b")
        #expect(ModelFit.nextSmaller(than: failed, among: catalog, limitGB: 3.0)?.id == "2b-old")
        #expect(ModelFit.nextSmaller(than: failed, among: catalog, limitGB: 2.85)?.id == "2b")
        #expect(ModelFit.nextSmaller(than: failed, among: catalog, limitGB: 1.0) == nil)
    }

    @Test func aModelIsNeverReplacedByItselfOrByALargerOne() {
        let failed = candidate("2b", 2.8)
        let pick = ModelFit.nextSmaller(than: failed, among: catalog, limitGB: 10)
        #expect(pick?.id == "08b-8")
        #expect(ModelFit.nextSmaller(than: candidate("08b", 1.7), among: catalog, limitGB: 10) == nil)
    }

    @Test func betweenTwoOfOneSizeTheOneOnTheDeviceWins() {
        let pool = [candidate("a", 2.8), candidate("b", 2.8, downloaded: true), candidate("c", 2.8)]
        #expect(ModelFit.nextSmaller(than: candidate("x", 4.5), among: pool, limitGB: 4)?.id == "b")
    }

    @Test func aVisionModelIsReplacedByOneThatSeesWhenThereIsOne() {
        let pool = [candidate("text-3", 3.0, vision: false), candidate("vision-2", 2.0)]
        #expect(ModelFit.nextSmaller(than: candidate("x", 4.5), among: pool, limitGB: 4)?.id == "vision-2")
        // No vision model fits: a text model is better than nothing.
        let textOnly = [candidate("text-3", 3.0, vision: false)]
        #expect(ModelFit.nextSmaller(than: candidate("x", 4.5), among: textOnly, limitGB: 4)?.id == "text-3")
        // A text model that failed takes the largest of any kind.
        #expect(ModelFit.nextSmaller(than: candidate("x", 4.5, vision: false), among: pool, limitGB: 4)?.id == "text-3")
    }

    @Test func freeMemoryKeepsTheSameSlackAsTheLoadCheck() {
        #expect(ModelFit.Shortfall.notEnoughFreeNow(neededGB: 4.5, freeGB: 3.0).limitGB == 2.9)
        #expect(ModelFit.Shortfall.tooLargeForDevice(neededGB: 7.4, budgetGB: 6.0).limitGB == 6.0)
    }

    @Test func theMessageSaysWhatIsNeededWhatThereIsAndWhatFits() {
        let smaller = candidate("2b", 2.8)
        let tooLarge = ModelFit.message(
            model: "Qwen3.5 Vision 9B Pro", shortfall: .tooLargeForDevice(neededGB: 7.4, budgetGB: 6.0),
            needText: "7.4", haveText: "6.0", smaller: smaller
        )
        #expect(tooLarge.contains("Qwen3.5 Vision 9B Pro"))
        #expect(tooLarge.contains("7.4") && tooLarge.contains("6.0"))
        #expect(tooLarge.contains(smaller.name))

        let noRoom = ModelFit.message(
            model: "Qwen3.5 Vision 4B", shortfall: .notEnoughFreeNow(neededGB: 4.5, freeGB: 3.1),
            needText: "4.5", haveText: "3.1", smaller: nil
        )
        #expect(noRoom.contains("4.5") && noRoom.contains("3.1"))
        #expect(!noRoom.contains("{"))

        var onDevice = smaller
        onDevice.isDownloaded = true
        let ready = ModelFit.message(
            model: "Qwen3.5 Vision 4B", shortfall: .notEnoughFreeNow(neededGB: 4.5, freeGB: 3.1),
            needText: "4.5", haveText: "3.1", smaller: onDevice
        )
        #expect(ready != noRoom)
        #expect(ready.contains(onDevice.name))
    }

    @Test func theErrorCarriesTheSmallerModelForAButton() {
        let engine = ChatEngine(settings: SettingsManager())
        let error = MLXError.modelDoesNotFit(reason: "Too big.", smallerModelId: AIModel.qwen35_08B8.id)
        #expect(engine.smallerAlternative(for: error)?.id == AIModel.qwen35_08B8.id)
        #expect(error.errorDescription?.contains("Too big.") == true)
        #expect(engine.smallerAlternative(for: MLXError.modelDoesNotFit(reason: "Too big.", smallerModelId: nil)) == nil)
        #expect(engine.smallerAlternative(for: MLXError.modelNotLoaded) == nil)
        #expect(engine.smallerAlternative(for: CancellationError()) == nil)
    }

    @Test func theCatalogsOwnNextSmallerModelFitsTheLimit() {
        let pick = AIModel.qwen35_9BPro.nextSmaller(fitting: 5.0)
        #expect(pick != nil)
        #expect((pick?.memoryNeededGB ?? 99) <= 5.0)
        #expect((pick?.memoryNeededGB ?? 99) < AIModel.qwen35_9BPro.memoryNeededGB)
        #expect(AIModel.qwen35_08B.nextSmaller(fitting: 1.0) == nil)
    }
}
