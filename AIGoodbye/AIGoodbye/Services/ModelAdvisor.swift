//
//  ModelAdvisor.swift
//  AIGoodbye
//
//  Which model to start with, worked out from what the user wants to do.
//
//  The first screen of an offline AI app is where most people give up: a
//  list of names like "Qwen3.5 Vision 4B" with sizes in gigabytes, and the
//  question "which one?" left to someone who came to translate a menu. The
//  setup screen now asks what they want to do instead, and this file turns
//  the answer into one recommendation for the device in their hand, with
//  what that model is good at and what it is not, in plain words.
//
//  The rules are deliberately few:
//  - Nobody is recommended less than the default the app has always
//    started people on (`AIModel.recommendedDownloadModel`): that one has
//    run on real phones of every size.
//  - Chat and voice want pace, so they get that default.
//  - Documents, meetings, pictures and translation want depth, so they get
//    the most capable model this device runs comfortably, with memory to
//    spare, not the largest it can just about load.
//  - Where Apple Intelligence is there, it is the place to start for
//    everything but pictures, which it cannot see.
//
//  Plain decisions over plain numbers, so they can be tested without a
//  device; `AIModel` supplies the numbers in the extension at the end.
//

import Foundation

nonisolated enum ModelAdvisor {

    // MARK: What the user wants to do

    enum Goal: String, CaseIterable, Identifiable, Sendable {
        case chat, documents, voice, translate, meetings, pictures

        var id: String { rawValue }

        var title: String {
            switch self {
            // Title case, as every row title (the design guide): "Talk
            // out loud" here and "Talk Out Loud" on the chat's card were
            // two keys that differed in their capitals alone.
            case .chat: return L10n.text("Chat and Write")
            case .documents: return L10n.text("Ask About Documents")
            case .voice: return L10n.text("Talk Out Loud")
            case .translate: return L10n.text("Translate")
            case .meetings: return L10n.text("Record Meetings")
            case .pictures: return L10n.text("Describe Pictures")
            }
        }

        var symbol: String {
            switch self {
            case .chat: return "bubble.left.and.text.bubble.right"
            case .documents: return "doc.text.magnifyingglass"
            case .voice: return "waveform"
            case .translate: return "character.bubble"
            case .meetings: return "waveform.badge.mic"
            case .pictures: return "photo"
            }
        }

        /// Wants the most capable model the device runs well, rather than
        /// the quickest.
        var wantsDepth: Bool {
            switch self {
            case .chat, .voice: return false
            case .documents, .translate, .meetings, .pictures: return true
            }
        }
    }

    // MARK: The models, as far as choosing is concerned

    struct Option: Equatable, Sendable {
        var id: String
        /// Peak memory while answering, in decimal GB.
        var neededGB: Double
        var sizeBytes: Int64
        /// How capable, among the models the app ships: higher is better.
        var capability: Int
    }

    /// How the shipped models rank, from the app's own test runs (see the
    /// notes on each model in `AIModel`): Smol Vision could not do the
    /// apple sum at any setting, the 8-bit 0.8B does it where the 4-bit
    /// one fails a third of the time, Qwen3-VL 2B got facts right more
    /// often than Qwen3.5 2B, and so on up to the Mac models.
    static let capability: [String: Int] = [
        "smolvlm2-500m": 1, "qwen3.5-0.8b": 2, "qwen3.5-0.8b-8bit": 3, "qwen2-vl-2b": 4,
        "qwen3.5-2b": 5, "qwen3-vl-2b": 6, "gemma4-e2b": 7, "qwen3.5-4b": 8,
        "gemma4-e4b": 9, "qwen3-vl-8b": 10, "qwen3.5-9b": 11, "gemma4-12b": 12,
        "gemma4-26b-a4b": 13, "gemma4-31b": 14, "qwen3.6-27b": 15, "qwen3.8-27b": 16,
        "qwen3.6-35b-a3b": 17, "qwen3.5-122b-a10b": 18, "qwen3.5-397b-a17b": 19,
    ]

    /// A model "runs well" when it leaves a fifth of the memory budget
    /// free: at the very edge of the budget it loads, and is then the
    /// first thing iOS ends when a photo or a long chat needs room.
    static let comfortShare = 0.8

    struct Recommendation: Equatable, Sendable {
        /// The model to download.
        var modelId: String
        /// Start on Apple Intelligence now; the download is an addition.
        var startsWithAppleIntelligence: Bool
        /// The download is needed for what was asked (pictures), not just
        /// nice to have.
        var downloadIsNeeded: Bool
    }

    /// - Parameters:
    ///   - goals: what the user ticked; nothing ticked counts as chat.
    ///   - options: the models this device can load at all.
    ///   - defaultId: `AIModel.recommendedDownloadModel`.
    ///   - budgetGB: memory a model may use here (`DeviceCapability.modelMemoryBudgetGB`).
    static func recommend(
        goals: Set<Goal>,
        options: [Option],
        defaultId: String,
        budgetGB: Double,
        hasAppleIntelligence: Bool
    ) -> Recommendation {
        let fallback = options.first { $0.id == defaultId }
        var pick = fallback
        if goals.contains(where: \.wantsDepth) {
            let floor = fallback?.capability ?? 0
            let comfortable = options.filter {
                $0.neededGB <= budgetGB * comfortShare && $0.capability >= floor
            }
            pick = comfortable.max { $0.capability < $1.capability } ?? fallback
        }
        let needsEyes = goals.contains(.pictures)
        return Recommendation(
            modelId: pick?.id ?? defaultId,
            startsWithAppleIntelligence: hasAppleIntelligence && !needsEyes,
            downloadIsNeeded: !hasAppleIntelligence || needsEyes
        )
    }

    // MARK: Plain words

    /// What a model is good at and what it is not, one line each. By size
    /// class, because that is what decides it: the differences between two
    /// models of one size are small next to the step to the next size.
    enum SizeClass: Equatable, Sendable {
        case builtIn, tiny, small, medium, large, mac
    }

    static func sizeClass(neededGB: Double, isAppleIntelligence: Bool) -> SizeClass {
        if isAppleIntelligence { return .builtIn }
        switch neededGB {
        case ..<2.3: return .tiny
        case ..<3.5: return .small
        case ..<5.5: return .medium
        case ..<12: return .large
        default: return .mac
        }
    }

    static func goodAt(_ sizeClass: SizeClass) -> String {
        switch sizeClass {
        case .builtIn: return L10n.text("Good at: everyday questions and writing, at once and with no download.")
        case .tiny: return L10n.text("Good at: quick answers to simple questions and saying what is in a photo.")
        case .small: return L10n.text("Good at: everyday questions, summaries, translation and photos.")
        case .medium: return L10n.text("Good at: reasoning, longer documents and careful writing.")
        case .large: return L10n.text("Good at: thorough answers, long documents and detailed pictures.")
        case .mac: return L10n.text("Good at: the most thorough answers AiGoodbye can give.")
        }
    }

    static func notFor(_ sizeClass: SizeClass) -> String {
        switch sizeClass {
        case .builtIn: return L10n.text("Not for: pictures, very long documents, or languages Apple Intelligence does not speak.")
        case .tiny: return L10n.text("Not for: facts you rely on or sums. It gets those wrong often, so check them.")
        case .small: return L10n.text("Not for: facts about people and places it was not given. It can make those up.")
        case .medium: return L10n.text("Not for: a quick back and forth. It answers more slowly and uses most of this device's memory.")
        case .large: return L10n.text("Not for: a hurry. It is slow to start and a large download.")
        case .mac: return L10n.text("Not for: a hurry or a small disk. It takes its time and is a very large download.")
        }
    }

    /// The same in one line, for the lists where a model has a row and
    /// not a card: the strength first, the catch right after it.
    static func oneLine(_ sizeClass: SizeClass) -> String {
        switch sizeClass {
        case .builtIn: return L10n.text("Instant for everyday text. Cannot see pictures.")
        case .tiny: return L10n.text("Quick and light. Often wrong on facts and sums.")
        case .small: return L10n.text("A good everyday helper. Can invent facts about people and places.")
        case .medium: return L10n.text("Smarter and more careful. Slower, and heavy on memory.")
        case .large: return L10n.text("Thorough with long documents and pictures. Slow to start.")
        case .mac: return L10n.text("The most thorough answers. Takes its time.")
        }
    }

    // MARK: Download time

    /// Megabytes per second on a good home connection and on a slow one
    /// (100 and 16 megabits a second): the honest answer to "how long" is
    /// a range.
    static let fastBytesPerSecond: Double = 12_500_000
    static let slowBytesPerSecond: Double = 2_000_000

    /// Seconds a download of `bytes` takes at best and at worst, rounded
    /// up to whole minutes.
    static func downloadSeconds(bytes: Int64) -> (fast: TimeInterval, slow: TimeInterval) {
        func minutes(_ rate: Double) -> TimeInterval {
            max(60, (Double(bytes) / rate / 60).rounded(.up) * 60)
        }
        return (minutes(fastBytesPerSecond), minutes(slowBytesPerSecond))
    }

    /// "About 3 min on fast Wi-Fi, up to 15 min on a slow connection."
    static func downloadTimeText(bytes: Int64) -> String {
        let time = downloadSeconds(bytes: bytes)
        let style = Duration.UnitsFormatStyle.units(allowed: [.hours, .minutes], width: .abbreviated).locale(L10n.locale)
        let fast = Duration.seconds(time.fast).formatted(style)
        let slow = Duration.seconds(time.slow).formatted(style)
        return L10n.text("About \(fast) on fast Wi-Fi, up to \(slow) on a slow connection.")
    }
}

// MARK: - The catalog's numbers

extension AIModel {

    var advisorOption: ModelAdvisor.Option {
        ModelAdvisor.Option(
            id: id, neededGB: memoryNeededGB, sizeBytes: sizeBytes,
            capability: ModelAdvisor.capability[id] ?? 0
        )
    }

    var sizeClass: ModelAdvisor.SizeClass {
        ModelAdvisor.sizeClass(neededGB: memoryNeededGB, isAppleIntelligence: backend == .appleIntelligence)
    }

    /// What the model is good at and what it is not, for a card.
    var guideGoodAt: String { ModelAdvisor.goodAt(sizeClass) }
    var guideNotFor: String { ModelAdvisor.notFor(sizeClass) }
    /// One honest line about the model, for a row in a list.
    var guideLine: String { ModelAdvisor.oneLine(sizeClass) }

    /// What to start with on this device for `goals`.
    static func recommendation(for goals: Set<ModelAdvisor.Goal>, hasAppleIntelligence: Bool) -> ModelAdvisor.Recommendation {
        let models = builtInModels.filter { !$0.isLegacy && $0.fitsThisDevice() }
        return ModelAdvisor.recommend(
            goals: goals,
            options: models.map(\.advisorOption),
            defaultId: recommendedDownloadModel.id,
            budgetGB: DeviceCapability.modelMemoryBudgetGB,
            hasAppleIntelligence: hasAppleIntelligence
        )
    }
}
