//
//  ModelSpeedStore.swift
//  AIGoodbye
//
//  How fast each model really answers on this device.
//
//  The picker used to describe speed in adjectives ("Fast all-rounder",
//  "takes its time"), written once for every device from an iPhone SE to a
//  Mac Studio. The same model that types faster than one can read on an
//  iPhone 17 Pro needs a patient minute on a five-year-old phone, and
//  nobody could tell which they would get before downloading two
//  gigabytes. So the app measures: every answer reports how many tokens it
//  wrote in how long, and how long the first word took, and the picker
//  shows the running figure next to the model. Nothing is shown until a
//  model has actually answered here.
//
//  The numbers stay on the device, like everything else.
//

import Foundation
import Combine

/// A model's measured speed on this device.
nonisolated struct ModelSpeed: Codable, Equatable, Sendable {
    /// Tokens written per second, once the first has appeared.
    var tokensPerSecond: Double
    /// Seconds from sending the question to the first word of the answer.
    var secondsToFirstWord: Double
    /// How many answers this is averaged over.
    var samples: Int
    /// The engine does not report tokens (Apple Intelligence), so they
    /// were worked out from the length of the text.
    var isEstimate: Bool
    var measuredAt: Date
}

nonisolated enum SpeedMath {

    /// One answer.
    struct Sample: Equatable, Sendable {
        var tokens: Int
        /// Seconds from the first token to the last.
        var generationSeconds: Double
        var secondsToFirstWord: Double
        var isEstimate: Bool
    }

    /// Whether an answer is long enough to say anything. "Yes." in a tenth
    /// of a second is neither 30 tokens a second nor 3.
    static func isUsable(_ sample: Sample) -> Bool {
        sample.tokens >= 24 && sample.generationSeconds >= 0.5
            && sample.secondsToFirstWord >= 0 && sample.secondsToFirstWord < 600
    }

    /// The running figure with one more answer in it. The newest answers
    /// weigh most (a third at least), so a figure taken on a hot afternoon
    /// or before an iOS update does not stick for ever.
    static func merged(_ known: ModelSpeed?, with sample: Sample, now: Date) -> ModelSpeed {
        let rate = Double(sample.tokens) / sample.generationSeconds
        // A measured figure replaces an estimated one outright.
        guard let known, known.isEstimate == sample.isEstimate || sample.isEstimate else {
            return ModelSpeed(
                tokensPerSecond: rate, secondsToFirstWord: sample.secondsToFirstWord,
                samples: 1, isEstimate: sample.isEstimate, measuredAt: now
            )
        }
        // An estimate never dilutes a measurement.
        if sample.isEstimate, !known.isEstimate { return known }
        let weight = max(1.0 / Double(known.samples + 1), 1.0 / 3.0)
        return ModelSpeed(
            tokensPerSecond: known.tokensPerSecond * (1 - weight) + rate * weight,
            secondsToFirstWord: known.secondsToFirstWord * (1 - weight) + sample.secondsToFirstWord * weight,
            samples: known.samples + 1, isEstimate: known.isEstimate, measuredAt: now
        )
    }

    /// Tokens in a text the engine did not count: three weighted
    /// characters to a token, the same rule the context budget uses.
    static func estimatedTokens(weightedCharacters: Int) -> Int {
        weightedCharacters / 3
    }

    /// The sample for an answer whose engine reported nothing: the text,
    /// when its first and last pieces arrived, and when it was asked for.
    static func estimatedSample(weightedCharacters: Int, asked: TimeInterval, first: TimeInterval, last: TimeInterval) -> Sample {
        Sample(
            tokens: estimatedTokens(weightedCharacters: weightedCharacters),
            generationSeconds: max(last - first, 0),
            secondsToFirstWord: max(first - asked, 0),
            isEstimate: true
        )
    }
}

@MainActor
final class ModelSpeedStore: ObservableObject {
    static let shared = ModelSpeedStore()

    @Published private(set) var speeds: [String: ModelSpeed]

    private let defaults: UserDefaults
    private static let key = "model_speeds_v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let stored = try? JSONDecoder().decode([String: ModelSpeed].self, from: data) {
            // Harmless `try?` above: figures that cannot be read are
            // measured again with the next answers.
            speeds = stored
        } else {
            speeds = [:]
        }
    }

    func speed(for modelId: String) -> ModelSpeed? {
        speeds[modelId]
    }

    /// Adds an answer's measurement. Answers too short to say anything are
    /// ignored.
    func record(_ sample: SpeedMath.Sample, modelId: String, now: Date = Date()) {
        guard SpeedMath.isUsable(sample) else { return }
        speeds[modelId] = SpeedMath.merged(speeds[modelId], with: sample, now: now)
        save()
    }

    /// A deleted model's figure goes with it: a later download may be a
    /// different build of the model.
    func clear(modelId: String) {
        guard speeds[modelId] != nil else { return }
        speeds[modelId] = nil
        save()
    }

    private func save() {
        // Harmless `try?`: a dictionary of numbers and dates always encodes.
        guard let data = try? JSONEncoder().encode(speeds) else { return }
        defaults.set(data, forKey: Self.key)
    }

    // MARK: What the picker shows

    /// "About 24 tokens per second, first word after 1.2 s", in the app's
    /// language and number style.
    static func summary(for speed: ModelSpeed) -> String {
        let rateStyle = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(speed.tokensPerSecond < 10 ? 1 : 0)).locale(L10n.locale)
        let waitStyle = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(speed.secondsToFirstWord < 10 ? 1 : 0)).locale(L10n.locale)
        let rate = speed.tokensPerSecond.formatted(rateStyle)
        let wait = speed.secondsToFirstWord.formatted(waitStyle)
        return L10n.text("About \(rate) tokens per second, first word after \(wait) s")
    }

    /// A token is about three quarters of a word: the figure most people
    /// can picture.
    static func wordsPerMinute(for speed: ModelSpeed) -> Int {
        Int((speed.tokensPerSecond * 0.75 * 60 / 10).rounded() * 10)
    }

    /// For VoiceOver, with the unit spoken out and where the figure is from.
    static func spokenSummary(for speed: ModelSpeed) -> String {
        let words = wordsPerMinute(for: speed).formatted(.number.locale(L10n.locale))
        return summary(for: speed) + ". " + L10n.text("That is about \(words) words a minute, measured on this device.")
    }
}
