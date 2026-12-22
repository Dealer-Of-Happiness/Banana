//
//  AnswerPostProcessor.swift
//  AIGoodbye
//
//  The checks the app makes on the model's answer, after the fact.
//
//  The model answers what the app could not (see `AnswerPipeline`), and
//  what it writes is corrected where code can tell: an answer repeating
//  itself is stopped, an opening nobody asked for goes, a made-up life
//  story is taken out of a page about someone the model does not know,
//  names are spelled as the user spells them, an answer cut at the length
//  limit says so, a date that is not in the document and a town on the
//  wrong continent are marked where they stand. Until 4.0 these were
//  lines of the chat's `perform`, half of them inside its streaming loop.
//
//  One function, no state: the same text and the same context give the
//  same result. It is called for every snapshot while the answer streams
//  (the bubble shows that result) and once more when the stream has
//  ended, on the model's text, not on its own earlier output.
//

import Foundation

nonisolated enum AnswerPostProcessor {

    /// What the checks need to know about the turn.
    struct Context: Equatable, Sendable {
        /// What the user asked, alone.
        var question: String
        /// A picture was sent with the message.
        var hasImage: Bool
        /// The language the answer is written in.
        var language: AppLanguage
        /// The person a requested page or text is about, when the model
        /// said it does not know them: what it writes about who they are
        /// is checked against what the user said (see `InventedFacts`).
        var unknownPersonName: String?
        /// Everything the user wrote in the chat.
        var userText: String
        /// The documents' text, when the answer is about them: its dates
        /// are checked against it (see `DocumentFacts`).
        var documentSource: String?
        /// The user's word list.
        var knownNames: [String]
        /// One of the smallest models answered: a longer program gets a
        /// note that it needs checking.
        var smallModel: Bool

        init(question: String, hasImage: Bool = false, language: AppLanguage, unknownPersonName: String? = nil,
             userText: String = "", documentSource: String? = nil, knownNames: [String] = [],
             smallModel: Bool = false) {
            self.question = question
            self.hasImage = hasImage
            self.language = language
            self.unknownPersonName = unknownPersonName
            self.userText = userText
            self.documentSource = documentSource
            self.knownNames = knownNames
            self.smallModel = smallModel
        }
    }

    /// Where the answer is in its life.
    enum Stage: Equatable, Sendable {
        /// Still arriving. The search for a loop costs more than the rest
        /// together, so the caller says when it is due (see
        /// `repetitionCheckIsDue`).
        case streaming(checkRepetition: Bool)
        /// The stream has ended.
        /// - stoppedLooping: a snapshot of this answer was cut as a loop.
        /// - endedAtLimit: the model ran into its length limit, and the
        ///   answer was neither stopped by the user nor by the app.
        case finished(stoppedLooping: Bool, endedAtLimit: Bool)
    }

    struct Output: Equatable, Sendable {
        /// The answer as it is shown and, after `.finished`, saved.
        var text: String
        /// The model's text the checks were made on: the snapshot, cut
        /// where it began to repeat itself. What `.finished` is given.
        var modelText: String
        /// This snapshot repeats itself and was cut: stop the stream.
        var stoppedLooping: Bool
        /// The answer ended at the length limit and says so now.
        var reachedLimit: Bool
    }

    /// How much an answer grows between two searches for a loop, in
    /// UTF-16 units: every few dozen characters.
    static let repetitionCheckInterval = 64

    /// Whether `snapshot` has grown enough since the last search for a
    /// loop; `checkedLength` (zero for a new answer) is moved up when so.
    static func repetitionCheckIsDue(for snapshot: String, checkedLength: inout Int) -> Bool {
        guard snapshot.utf16.count >= checkedLength + repetitionCheckInterval else { return false }
        checkedLength = snapshot.utf16.count
        return true
    }

    /// The model's answer with the app's checks made on it.
    ///
    /// - Parameter modelText: while streaming, the snapshot as the model
    ///   wrote it; when finished, the `modelText` of the last streaming
    ///   output (empty when no snapshot ever came).
    static func process(_ modelText: String, context: Context, stage: Stage) -> Output {
        switch stage {
        case .streaming(let checkRepetition):
            var text = modelText
            var stoppedLooping = false
            // An answer repeating itself word for word is stopped (see
            // `RepetitionGuard`).
            if checkRepetition, let cut = RepetitionGuard.cut(text) {
                text = RepetitionGuard.stopped(cut, language: context.language)
                stoppedLooping = true
            }
            return Output(text: withoutOpeners(text, context: context), modelText: text,
                          stoppedLooping: stoppedLooping, reachedLimit: false)

        case .finished(let stoppedLooping, let endedAtLimit):
            var text = withoutOpeners(modelText, context: context)
            var reachedLimit = false
            // Nothing but the opener: keep what the model said.
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = modelText }
            // Names from the user's word list, spelled as listed: asked
            // about a picture of an artist's logo, the smallest model
            // translated the "the" in an artist name like
            // "Igel-the-Lotti-Rocker" ("Igel der Lotti-Rocker").
            text = NameHints.mendAll(text, using: context.knownNames)
            // Ended at the length limit: say so, and close an open code
            // block, instead of a page that just stops mid-tag as if that
            // were all of it.
            if !stoppedLooping, endedAtLimit, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text = RepetitionGuard.cutAtLimit(text, language: context.language)
                reachedLimit = true
            }
            // Python with a module used but not imported, or a function
            // written twice (see `CodeRepair`).
            text = CodeRepair.repaired(text, language: context.language)
            // An answer about a document: dates that are not in it are
            // marked where they stand.
            if let documentSource = context.documentSource {
                text = DocumentFacts.marked(text, source: documentSource, question: context.question,
                                            language: context.language)
            }
            // A known place on the wrong continent is marked where it
            // stands (see `Places`).
            text = Places.marked(text, language: context.language)
            // Never the app's "not from the language model" line under
            // the model's own answer (see `AppClaims`).
            text = AppClaims.removed(from: text)
            // A longer program from one of the smallest models: say under
            // it that it needs checking.
            if context.smallModel, !stoppedLooping,
               let note = CodeRepair.reviewNote(for: text, language: context.language) {
                text += "\n\n" + note
            }
            // Asked for a PDF or a file: say where the export is.
            if TurnContext.asksToExportFile(context.question),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text += "\n\n*(" + (TurnContext.exportNotes[context.language] ?? TurnContext.exportNotes[.english]!) + ")*"
            }
            return Output(text: text, modelText: modelText, stoppedLooping: stoppedLooping, reachedLimit: reachedLimit)
        }
    }

    /// The checks that run on every snapshot: what the bubble shows while
    /// the answer is written.
    private static func withoutOpeners(_ modelText: String, context: Context) -> String {
        // About a picture, without the stray "Ja, ich habe das Bild
        // gesehen." the smallest model opens with.
        var text = context.hasImage ? TurnContext.withoutStrayYes(modelText, question: context.question) : modelText
        // Without "Hallo! Ich bin AiGoodbye, ..." in front of an answer to
        // something else.
        text = TurnContext.withoutSelfIntroduction(text, question: context.question)
        // A page about someone the model does not know, without the life
        // story it made up for them.
        if let name = context.unknownPersonName {
            text = InventedFacts.removed(from: text, name: name, userText: context.userText, language: context.language)
        }
        return text
    }
}
