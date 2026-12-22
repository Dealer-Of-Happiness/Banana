//
//  ModelChoiceTests.swift
//  AIGoodbyeTests
//
//  Choosing a model: the suggestion the first run makes from what the user
//  wants to do, the honest line about each size of model, the download
//  time it promises, and the speed it measures once a model has answered.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct ModelAdvisorTests {

    private func option(_ id: String, _ gb: Double, bytes: Int64 = 1_000_000_000) -> ModelAdvisor.Option {
        ModelAdvisor.Option(id: id, neededGB: gb, sizeBytes: bytes, capability: ModelAdvisor.capability[id] ?? 0)
    }

    /// What a 12 GB iPhone can load: about 6 GB for a model.
    private var phoneOptions: [ModelAdvisor.Option] {
        [option("qwen3.5-4b", 4.5), option("gemma4-e2b", 4.7), option("qwen3.5-2b", 2.8),
         option("qwen3-vl-2b", 2.9), option("qwen3.5-0.8b-8bit", 2.1), option("qwen3.5-0.8b", 1.7),
         option("smolvlm2-500m", 2.0)]
    }

    @Test func chatAndVoiceGetTheDefaultTheAppHasAlwaysStartedPeopleOn() {
        for goals in [Set<ModelAdvisor.Goal>(), [.chat], [.voice], [.chat, .voice]] {
            let pick = ModelAdvisor.recommend(
                goals: goals, options: phoneOptions, defaultId: "qwen3-vl-2b",
                budgetGB: 6.0, hasAppleIntelligence: false
            )
            #expect(pick.modelId == "qwen3-vl-2b", "\(goals)")
            #expect(pick.downloadIsNeeded)
            #expect(!pick.startsWithAppleIntelligence)
        }
    }

    @Test func documentsAndPicturesGetTheMostCapableModelThatRunsComfortably() {
        // 6.0 GB budget: 4.8 GB is comfortable, so the 4B (4.5) is, and
        // it outranks Gemma 4 E2B (4.7), which would fit as well.
        let pick = ModelAdvisor.recommend(
            goals: [.documents, .pictures], options: phoneOptions, defaultId: "qwen3-vl-2b",
            budgetGB: 6.0, hasAppleIntelligence: false
        )
        #expect(pick.modelId == "qwen3.5-4b")
    }

    @Test func aModelAtTheEdgeOfTheBudgetIsNotRecommended() {
        // 5.0 GB budget: the 4B loads (4.5) but with a tenth to spare, so
        // the suggestion stays with the default.
        let pick = ModelAdvisor.recommend(
            goals: [.documents], options: phoneOptions, defaultId: "qwen3-vl-2b",
            budgetGB: 5.0, hasAppleIntelligence: false
        )
        #expect(pick.modelId == "qwen3-vl-2b")
    }

    @Test func nobodyIsRecommendedLessThanTheDefault() {
        // A 6 GB phone: 2.9 GB of budget, where even the default is not
        // "comfortable". It is still the answer, not the smallest model.
        let small = phoneOptions.filter { $0.neededGB <= 2.9 }
        let pick = ModelAdvisor.recommend(
            goals: [.translate, .meetings], options: small, defaultId: "qwen3-vl-2b",
            budgetGB: 2.9, hasAppleIntelligence: false
        )
        #expect(pick.modelId == "qwen3-vl-2b")
    }

    @Test func appleIntelligenceIsTheStartForEverythingButPictures() {
        let text = ModelAdvisor.recommend(
            goals: [.chat, .translate], options: phoneOptions, defaultId: "qwen3-vl-2b",
            budgetGB: 6.0, hasAppleIntelligence: true
        )
        #expect(text.startsWithAppleIntelligence)
        #expect(!text.downloadIsNeeded)

        let pictures = ModelAdvisor.recommend(
            goals: [.chat, .pictures], options: phoneOptions, defaultId: "qwen3-vl-2b",
            budgetGB: 6.0, hasAppleIntelligence: true
        )
        #expect(!pictures.startsWithAppleIntelligence)
        #expect(pictures.downloadIsNeeded)
    }

    @Test func aDeviceThatRunsOnlyTheSmallestGetsThat() {
        let tiny = [option("qwen3.5-0.8b", 1.7)]
        let pick = ModelAdvisor.recommend(
            goals: [.documents], options: tiny, defaultId: "qwen3.5-0.8b",
            budgetGB: 1.9, hasAppleIntelligence: false
        )
        #expect(pick.modelId == "qwen3.5-0.8b")
    }

    @Test func everyShippedModelHasARank() {
        // A model without one would never be recommended for depth.
        // (`builtInModels` belongs to the main actor; the ids are plain.)
        #expect(ModelAdvisor.capability.count >= 19)
        #expect(Set(ModelAdvisor.capability.values).count == ModelAdvisor.capability.count)
    }

    @Test func theCatalogIsFullyRanked() {
        for model in AIModel.builtInModels {
            #expect(ModelAdvisor.capability[model.id] != nil, "\(model.id) has no capability rank")
        }
    }

    @Test func sizeClassesFollowMemoryNeed() {
        #expect(ModelAdvisor.sizeClass(neededGB: 0, isAppleIntelligence: true) == .builtIn)
        #expect(ModelAdvisor.sizeClass(neededGB: 1.7, isAppleIntelligence: false) == .tiny)
        #expect(ModelAdvisor.sizeClass(neededGB: 2.1, isAppleIntelligence: false) == .tiny)
        #expect(ModelAdvisor.sizeClass(neededGB: 2.9, isAppleIntelligence: false) == .small)
        #expect(ModelAdvisor.sizeClass(neededGB: 4.5, isAppleIntelligence: false) == .medium)
        #expect(ModelAdvisor.sizeClass(neededGB: 7.4, isAppleIntelligence: false) == .large)
        #expect(ModelAdvisor.sizeClass(neededGB: 19.4, isAppleIntelligence: false) == .mac)
    }

    @Test func everySizeHasAnHonestLineForAndAgainst() {
        let classes: [ModelAdvisor.SizeClass] = [.builtIn, .tiny, .small, .medium, .large, .mac]
        var seen = Set<String>()
        for sizeClass in classes {
            let good = ModelAdvisor.goodAt(sizeClass)
            let bad = ModelAdvisor.notFor(sizeClass)
            #expect(!good.isEmpty && !bad.isEmpty)
            #expect(good != bad)
            #expect(seen.insert(good).inserted && seen.insert(bad).inserted, "two sizes share a line")
        }
        // The smallest models are the ones that get facts wrong: said so.
        #expect(ModelAdvisor.notFor(.tiny).localizedCaseInsensitiveContains("wrong"))
    }

    /// The line a model gets in a list: one per size, each with its catch.
    @Test func everySizeHasItsOneLineForTheLists() {
        let classes: [ModelAdvisor.SizeClass] = [.builtIn, .tiny, .small, .medium, .large, .mac]
        let lines = classes.map { ModelAdvisor.oneLine($0) }
        #expect(Set(lines).count == classes.count)
        for line in lines {
            // Two short sentences: what it does well, then the catch.
            #expect(line.count <= 70, "\(line)")
            #expect(line.filter { $0 == "." }.count == 2, "\(line)")
        }
        #expect(ModelAdvisor.oneLine(.tiny).localizedCaseInsensitiveContains("wrong"))
        #expect(ModelAdvisor.oneLine(.builtIn).localizedCaseInsensitiveContains("pictures"))
    }

    @Test func downloadTimeIsARangeInWholeMinutes() {
        // 1.78 GB: two and a half minutes on a fast line, fifteen on a slow one.
        let time = ModelAdvisor.downloadSeconds(bytes: 1_780_000_000)
        #expect(time.fast == 180)
        #expect(time.slow == 900)
        #expect(time.fast < time.slow)
        // Never "0 min".
        #expect(ModelAdvisor.downloadSeconds(bytes: 10_000).fast == 60)
        let text = ModelAdvisor.downloadTimeText(bytes: 1_780_000_000)
        #expect(text.contains("3") && text.contains("15"))
    }

    @Test func everyGoalHasANameAndASymbol() {
        #expect(ModelAdvisor.Goal.allCases.count == 6)
        #expect(Set(ModelAdvisor.Goal.allCases.map(\.title)).count == 6)
        for goal in ModelAdvisor.Goal.allCases {
            #expect(!goal.symbol.isEmpty)
        }
        #expect(!ModelAdvisor.Goal.chat.wantsDepth && !ModelAdvisor.Goal.voice.wantsDepth)
        #expect(ModelAdvisor.Goal.documents.wantsDepth && ModelAdvisor.Goal.pictures.wantsDepth)
    }

    @Test func theCatalogsRecommendationIsAModelThisDeviceRuns() {
        for goals in [Set<ModelAdvisor.Goal>(), [.documents, .pictures], Set(ModelAdvisor.Goal.allCases)] {
            let pick = AIModel.recommendation(for: goals, hasAppleIntelligence: false)
            let model = AIModel.model(withId: pick.modelId)
            #expect(model != nil, "\(goals)")
            #expect(pick.downloadIsNeeded)
        }
    }
}

@MainActor
struct SpeedMathTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func sample(_ tokens: Int, _ seconds: Double, wait: Double = 1.0, estimate: Bool = false) -> SpeedMath.Sample {
        SpeedMath.Sample(tokens: tokens, generationSeconds: seconds, secondsToFirstWord: wait, isEstimate: estimate)
    }

    @Test func aVeryShortAnswerIsNotAMeasurement() {
        #expect(!SpeedMath.isUsable(sample(3, 0.1)))
        #expect(!SpeedMath.isUsable(sample(200, 0.2)))
        #expect(!SpeedMath.isUsable(sample(10, 4)))
        #expect(SpeedMath.isUsable(sample(120, 5)))
        // A wait that cannot be right (the app sat in the background).
        #expect(!SpeedMath.isUsable(sample(120, 5, wait: 4_000)))
    }

    @Test func theFirstAnswerIsTheFigure() {
        let speed = SpeedMath.merged(nil, with: sample(120, 5, wait: 1.5), now: now)
        #expect(speed.tokensPerSecond == 24)
        #expect(speed.secondsToFirstWord == 1.5)
        #expect(speed.samples == 1)
        #expect(!speed.isEstimate)
    }

    @Test func laterAnswersMoveTheFigureAndTheNewestWeighAThirdAtLeast() {
        var speed = SpeedMath.merged(nil, with: sample(120, 5, wait: 1.0), now: now)
        speed = SpeedMath.merged(speed, with: sample(60, 5, wait: 3.0), now: now)
        // Two answers: the plain average.
        #expect(abs(speed.tokensPerSecond - 18) < 0.001)
        #expect(abs(speed.secondsToFirstWord - 2.0) < 0.001)
        #expect(speed.samples == 2)
        // After many fast answers, one slow one still counts for a third.
        for _ in 0..<20 { speed = SpeedMath.merged(speed, with: sample(150, 5), now: now) }
        let before = speed.tokensPerSecond
        speed = SpeedMath.merged(speed, with: sample(30, 5), now: now)
        #expect(abs(speed.tokensPerSecond - (before * 2 / 3 + 6.0 / 3)) < 0.001)
    }

    @Test func aMeasuredFigureReplacesAnEstimateAndIsNotDilutedByOne() {
        let estimated = SpeedMath.merged(nil, with: sample(90, 3, estimate: true), now: now)
        #expect(estimated.isEstimate)
        let measured = SpeedMath.merged(estimated, with: sample(100, 5), now: now)
        #expect(!measured.isEstimate)
        #expect(measured.tokensPerSecond == 20)
        #expect(measured.samples == 1)
        let unchanged = SpeedMath.merged(measured, with: sample(900, 3, estimate: true), now: now)
        #expect(unchanged == measured)
    }

    @Test func textWithoutATokenCountIsEstimatedAtThreeCharactersAToken() {
        #expect(SpeedMath.estimatedTokens(weightedCharacters: 300) == 100)
        let sample = SpeedMath.estimatedSample(weightedCharacters: 600, asked: 10, first: 11.5, last: 21.5)
        #expect(sample.tokens == 200)
        #expect(sample.generationSeconds == 10)
        #expect(sample.secondsToFirstWord == 1.5)
        #expect(sample.isEstimate)
    }
}

@MainActor
struct ModelSpeedStoreTests {

    private func defaults() -> (UserDefaults, String) {
        let name = "aig-speed-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    @Test func nothingIsShownUntilAModelHasAnswered() {
        let (store, _) = defaults()
        #expect(ModelSpeedStore(defaults: store).speed(for: "qwen3-vl-2b") == nil)
    }

    @Test func speedsAreKeptPerModelAcrossLaunches() {
        let (store, _) = defaults()
        let first = ModelSpeedStore(defaults: store)
        first.record(.init(tokens: 240, generationSeconds: 10, secondsToFirstWord: 1.2, isEstimate: false), modelId: "qwen3-vl-2b")
        first.record(.init(tokens: 60, generationSeconds: 10, secondsToFirstWord: 4, isEstimate: false), modelId: "qwen3.5-4b")
        // Too short to count.
        first.record(.init(tokens: 2, generationSeconds: 0.1, secondsToFirstWord: 0.5, isEstimate: false), modelId: "qwen3.5-0.8b")

        let relaunched = ModelSpeedStore(defaults: store)
        #expect(relaunched.speed(for: "qwen3-vl-2b")?.tokensPerSecond == 24)
        #expect(relaunched.speed(for: "qwen3.5-4b")?.tokensPerSecond == 6)
        #expect(relaunched.speed(for: "qwen3.5-0.8b") == nil)

        relaunched.clear(modelId: "qwen3-vl-2b")
        #expect(ModelSpeedStore(defaults: store).speed(for: "qwen3-vl-2b") == nil)
        #expect(ModelSpeedStore(defaults: store).speed(for: "qwen3.5-4b") != nil)
    }

    @Test func theSummaryNamesBothFigures() {
        let speed = ModelSpeed(tokensPerSecond: 24.4, secondsToFirstWord: 1.24, samples: 3, isEstimate: false, measuredAt: Date())
        let summary = ModelSpeedStore.summary(for: speed)
        #expect(summary.contains("24"))
        #expect(summary.contains("1"))
        // 24.4 tokens a second is about 1,100 words a minute.
        #expect(ModelSpeedStore.wordsPerMinute(for: speed) == 1_100)
        #expect(ModelSpeedStore.spokenSummary(for: speed).count > summary.count)
        // A slow model's figure keeps its decimal: "3.5", not "4".
        let slow = ModelSpeed(tokensPerSecond: 3.5, secondsToFirstWord: 12, samples: 1, isEstimate: false, measuredAt: Date())
        #expect(ModelSpeedStore.summary(for: slow).contains("3"))
    }
}
