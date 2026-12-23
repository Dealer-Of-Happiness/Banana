//
//  PromptBuilderTurn.swift
//  AIGoodbye
//
//  How one turn is put together for the model, and how the model samples.
//  The order is the one measured in `evals/RESULTS.md` ("All tiers: how a
//  turn is put together"):
//
//      {note}                         TurnContext: language, date, people
//
//      [Project instructions, ...]    PromptBuilder's note: the project,
//      [facts, excerpts]              facts and earlier chats
//
//      {document passages}
//
//      Answer from the document text above. If the answer is not in it, ...
//      {question}
//
//  Lines that have nothing to say are left out with their empty line.
//
//  Pure, like `PromptBuilder`: the chat calls these functions
//  (`ChatViewModel.turnPrompt`), and so does the Mac evaluation harness,
//  which compiles this very file, so what is measured there is what the
//  app sends.
//

import Foundation

nonisolated enum TurnPrompt {

    /// The line between a document's passages and the question.
    ///
    /// Replaces "Using the document text above when it is relevant,
    /// answer:". Asked for something the document does not say, the models
    /// then said so 62% of the time; with this line 88% (0.8B) and 100%
    /// (2B), and the answers that are in the document did not get worse.
    static let documentLead =
        "Answer from the document text above. If the answer is not in it, say that the document does not say."

    /// The same for a document that lists schooling. A CV with a section
    /// of schooling: asked "War ich in den U.S.A. und in Kanada?", the
    /// smallest model said "Ja, du hast in den USA und Kanada gearbeitet"
    /// in 7 answers of 8 when the U.S.A. were schools; told to keep each
    /// entry in its section, in none.
    static let documentLeadKeepingSections =
        documentLead + " Keep every entry in the section it is listed under: schooling is not work."

    /// The line under passages that come from the files in the background
    /// of a chat alone (a project's files, the library): found by their
    /// words, not sent with the question.
    ///
    /// Under `documentLead` such a passage outranked everything else the
    /// chat knows. "When is dinner on Saturday, and where?" is in a note
    /// of the project; the search also found the bike tour's file, which
    /// has "Saturday" in it, and the answer was "The document does not
    /// mention dinner on Saturday" (`evals/RESULTS.md`, "Context
    /// discipline").
    static let fileLead =
        "Answer from the text above when it has the answer. If it does not, answer from the notes and facts you were given, "
        + "and if they do not say either, say that you do not know."

    /// The question with what belongs directly around it: the passages of
    /// the chat's documents and the line that says how to use them, or,
    /// for the first "summarise this" with no words to search for, the
    /// opening of the document.
    ///
    /// - Parameters:
    ///   - passages: `DocumentIndex.context`, or nil when nothing matched.
    ///   - keepsSections: `DocumentFacts.listsSchooling(passages)`.
    ///   - seed: `PendingRequest.transientContext`.
    ///   - fromFilesOnly: the passages are all from files in the chat's
    ///     background (`TurnDocuments.Found.readAttached` is false).
    static func body(question: String, passages: String?, keepsSections: Bool = false, seed: String? = nil,
                     fromFilesOnly: Bool = false) -> String {
        if let passages, !passages.isEmpty {
            let lead = keepsSections ? documentLeadKeepingSections : (fromFilesOnly ? fileLead : documentLead)
            return passages + "\n\n" + lead + "\n" + question
        }
        if let seed, !seed.isEmpty {
            return seed + "\n\n" + question
        }
        return question
    }

    /// What the model receives for a turn: `body` with the two notes.
    ///
    /// `TurnContext`'s short note first, then the builder's, then the
    /// body. With a picture both follow the question instead: a note in
    /// front of a picture question leaks into the description (see
    /// `TurnContext.wrap`).
    ///
    /// - Parameters:
    ///   - body: from `body(question:passages:keepsSections:seed:)`, or a
    ///     grounded prompt (`OnlineLookup.groundedPrompt`).
    ///   - built: `PromptBuilder.build` for this question.
    ///   - toolFact: `ToolResult.modelFact`, when a tool worked out a part
    ///     of the message.
    ///   - onlineLookup: `PromptBuilder.Input.onlineLookup`, for the
    ///     weather note (`TurnContext.note`).
    static func assemble(
        body: String,
        question: String,
        appLanguage: AppLanguage,
        built: PromptBuilder.Output,
        personKnown: Bool? = nil,
        introducedName: String? = nil,
        noNamedPerson: Bool = false,
        hasImage: Bool = false,
        pictureFollowUp: Bool = false,
        toolFact: String? = nil,
        onlineLookup: Bool = false,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        let note = TurnContext.note(
            for: question, appLanguage: appLanguage, personKnown: personKnown, introducedName: introducedName,
            noNamedPerson: noNamedPerson, hasImage: hasImage, pictureFollowUp: pictureFollowUp,
            projectInstructions: built.hasProjectInstructions, toolFact: toolFact, onlineLookup: onlineLookup,
            now: now, timeZone: timeZone)
        let notes = [note, built.turnNote].compactMap { $0 }.filter { !$0.isEmpty }
        guard !notes.isEmpty else { return body }
        return (hasImage ? [body] + notes : notes + [body]).joined(separator: "\n\n")
    }
}

/// How a model samples, by its size and family. On plain values, so that
/// `AIModel` and the evaluation harness use the same rule.
nonisolated enum SamplingRules {

    /// The nucleus every model samples from. 1.0 changed nothing measured.
    static let topP: Float = 0.9

    /// How much of the Creativity setting a model gets.
    ///
    /// - The smallest models (under 1.1 GB) 0.15: at the default 0.7 the
    ///   0.8B model got "3 apples, give 1 away, buy 4" right in 2 runs of
    ///   5; at 0.1, in 4 of 5.
    /// - The 2B models 0.43, which makes the default 0.3. At 0.7 the
    ///   Qwen3.5 2B answered "how many sides does a triangle have, one
    ///   digit" with "1" and put the user's dog into an answer about
    ///   Madrid; at 0.3 it kept to a requested format in 88% of the cases
    ///   instead of 62% (`evals/RESULTS.md`, D). Measured on that model;
    ///   the other 2B models are given the same on the strength of it.
    /// - Everything larger keeps the setting: the 4B and 9B have not been
    ///   measured, and the 12B answers well at 0.7.
    static func temperatureScale(sizeBytes: Int64, huggingFaceId: String?) -> Double {
        if sizeBytes < 1_100_000_000 { return 0.15 }
        let id = (huggingFaceId ?? "").lowercased()
        if id.range(of: #"(?<![a-z0-9.])2b(?![a-z0-9])"#, options: .regularExpression) != nil, !id.contains("e2b") { return 0.43 }
        return 1.0
    }

    /// The Creativity setting everything in `evals/RESULTS.md` was
    /// measured at (the app's default).
    static let measuredCreativity = 0.7

    /// The temperature for text that must say what its source says and
    /// nothing else (the summary of a recording): the measured one for the
    /// model, whatever the Creativity slider is set to. 0.105 for the
    /// smallest models, 0.3 for the 2B models, 0.7 above; the summaries
    /// that "invent nothing" in RESULTS.md (D, and the recorder's own
    /// runs) were written at these. With the slider at 1.0 the same
    /// prompt put a journey into the notes of a meeting about a budget.
    /// Apple Intelligence reports no size and has not been measured; it
    /// gets the 2B value.
    static func faithfulTemperature(sizeBytes: Int64, huggingFaceId: String?, isAppleIntelligence: Bool = false) -> Double {
        if isAppleIntelligence { return 0.3 }
        return measuredCreativity * temperatureScale(sizeBytes: sizeBytes, huggingFaceId: huggingFaceId)
    }

    /// Repetition penalty. 1.15 keeps the small Qwen3-VL and SmolVLM
    /// models from looping. The Qwen3.5 family was less accurate with it
    /// (it pushed words a sentence needs out of the sentence; on the 2B,
    /// sums, formats and unknowns fell from 74% to 62%) and does not loop
    /// at 1.05. Qwen3.6 is the same family and gets the same.
    static func repetitionPenalty(huggingFaceId: String?) -> Float {
        let id = (huggingFaceId ?? "").lowercased()
        return id.contains("qwen3.5") || id.contains("qwen3.6") ? 1.05 : 1.15
    }
}
