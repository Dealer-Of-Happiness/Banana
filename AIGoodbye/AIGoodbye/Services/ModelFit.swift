//
//  ModelFit.swift
//  AIGoodbye
//
//  What to say, and what to offer, when a model does not fit in memory.
//
//  The load preflight used to end in "Choose a smaller model" and leave the
//  choosing to the user: which one is smaller, by how much, and does that
//  one fit? On a phone that had just failed to load its model, the picker
//  then offered ten names and no hint. The app knows the answer (it has
//  each model's measured memory need and this device's budget), so it now
//  names the next smaller model that fits, and the screens that show the
//  failure offer it as a button.
//
//  Pure decisions over plain numbers, so they can be tested without a
//  device: `AIModel` supplies the numbers in the extension at the end.
//

import Foundation

nonisolated enum ModelFit {

    /// A model, as far as fitting is concerned.
    struct Candidate: Equatable, Sendable {
        var id: String
        var name: String
        /// Peak memory while answering, in decimal GB.
        var neededGB: Double
        var isDownloaded: Bool
        var supportsVision: Bool
    }

    /// Why a model cannot load.
    enum Shortfall: Equatable, Sendable {
        /// More than this device ever gives the app. Closing things cannot help.
        case tooLargeForDevice(neededGB: Double, budgetGB: Double)
        /// It fits the device, but too little is free at this moment.
        case notEnoughFreeNow(neededGB: Double, freeGB: Double)

        /// The memory a replacement has to fit into.
        var limitGB: Double {
            switch self {
            case .tooLargeForDevice(_, let budgetGB): return budgetGB
            // The same 0.1 GB of slack the load preflight keeps.
            case .notEnoughFreeNow(_, let freeGB): return freeGB - 0.1
            }
        }
    }

    /// The next smaller model that fits `limitGB`: the one that needs the
    /// most memory among those needing less than `failed`, so the step down
    /// is as small as it can be. A model that sees pictures is replaced by
    /// one that does, when there is one. Between two of the same size, the
    /// one already on the device wins: it answers now, with no download.
    static func nextSmaller(than failed: Candidate, among candidates: [Candidate], limitGB: Double) -> Candidate? {
        let fitting = candidates.filter {
            $0.id != failed.id && $0.neededGB < failed.neededGB && $0.neededGB <= limitGB
        }
        let pool = failed.supportsVision && fitting.contains(where: \.supportsVision)
            ? fitting.filter(\.supportsVision)
            : fitting
        return pool.max { first, second in
            if first.neededGB != second.neededGB { return first.neededGB < second.neededGB }
            return !first.isDownloaded && second.isDownloaded
        }
    }

    /// The sentence for the user: what the model needs, what there is, and
    /// what to do. Numbers arrive already formatted for the app's language.
    static func message(model: String, shortfall: Shortfall, needText: String, haveText: String, smaller: Candidate?) -> String {
        switch shortfall {
        case .tooLargeForDevice:
            let why = L10n.text("\(model) needs about \(needText) GB of memory while it answers, and this device gives AiGoodbye about \(haveText) GB.")
            guard let smaller else {
                return why + " " + L10n.text("No smaller model is available for this device.")
            }
            return why + " " + advice(for: smaller)
        case .notEnoughFreeNow:
            let why = L10n.text("\(model) needs about \(needText) GB of memory, but only about \(haveText) GB is free for AiGoodbye right now.")
            guard let smaller else {
                return why + " " + L10n.text("Quit and reopen AiGoodbye, then try again.")
            }
            return why + " " + L10n.text("Quit and reopen AiGoodbye to free memory, or switch to a smaller model.") + " " + advice(for: smaller)
        }
    }

    private static func advice(for smaller: Candidate) -> String {
        smaller.isDownloaded
            ? L10n.text("\(smaller.name) is the next smaller model that fits, and it is already on this device.")
            : L10n.text("\(smaller.name) is the next smaller model that fits.")
    }
}

// MARK: - The catalog's numbers

extension AIModel {

    var fitCandidate: ModelFit.Candidate {
        ModelFit.Candidate(
            id: id, name: name, neededGB: memoryNeededGB,
            isDownloaded: isDownloaded, supportsVision: supportsVision
        )
    }

    /// The next smaller downloadable model that fits `limitGB`. Retired
    /// models count only when they are still on the device.
    func nextSmaller(fitting limitGB: Double) -> AIModel? {
        let pool = AIModel.allModels.filter { !$0.isLegacy || $0.isDownloaded }
        guard let pick = ModelFit.nextSmaller(
            than: fitCandidate, among: pool.map(\.fitCandidate), limitGB: limitGB
        ) else { return nil }
        return pool.first { $0.id == pick.id }
    }
}
