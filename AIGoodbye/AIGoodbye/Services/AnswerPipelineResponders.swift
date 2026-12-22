//
//  AnswerPipelineResponders.swift
//  AIGoodbye
//
//  The responders of `AnswerPipeline`, one function each, in the order
//  they are tried. Every condition here was a line of the chain in the
//  chat's `perform` and is kept as it was, including the ones that only
//  make sense knowing what ran before: a responder for a picture's text
//  says of itself that the question is not for a logo's name, because in
//  the chain it stood in the `else` of that one.
//

import Foundation

nonisolated extension AnswerPipeline {

    // MARK: - A document's or an answer's own text

    /// "Sag mir, was da als reiner Text steht": the document's own text,
    /// given by the app. The smallest model, asked that, summarised the
    /// PDF again and then repeated two invented sections until it was cut
    /// off.
    static func documentText(_ context: AnswerContext) async -> AppAnswer? {
        guard !context.hasImage, TurnContext.asksForDocumentText(context.prompt) else { return nil }
        // Asked right after the app wrote a web page ("Sag mir, was da als
        // reiner Text steht"), "da" is that page: the model, given the
        // question, analysed a copy of the page cut short in its history.
        // Whichever came last, a page in an answer or a document sent, is
        // the one meant.
        let earlier = context.earlierTurns
        let lastDocument = earlier.lastIndex { $0.role == .user && $0.attachmentType == .document }
        // Any code counts: after a short Python program, the model typed
        // it out again with a variable renamed.
        let lastCode = earlier.lastIndex { $0.role == .assistant && !TurnContext.codeBlocks(in: $0.content).isEmpty }
        if context.documentId == nil, let lastCode, lastCode > (lastDocument ?? -1) {
            let content = earlier[lastCode].content
            if let page = TurnContext.pageCode(in: content),
               !DocumentText.plainText(fromHTML: page).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return AppAnswer(
                    TurnContext.pageTextAnswer(text: DocumentText.plainText(fromHTML: page), language: context.replyLanguage),
                    kind: .pageText
                )
            }
            return AppAnswer(
                TurnContext.codeTextAnswer(blocks: TurnContext.codeBlocks(in: content), language: context.replyLanguage),
                kind: .codeText
            )
        }
        guard let document = await context.plainTextDocument?() else { return nil }
        return AppAnswer(
            TurnContext.documentTextAnswer(name: document.name, text: document.text, language: context.replyLanguage),
            kind: .documentText
        )
    }

    // MARK: - The picture's text

    /// "Kannst du mir etwas über diese App erzählen?" under a picture
    /// sent earlier: about what it shows, and that is an app.
    static func asksAboutThisApp(_ context: AnswerContext) -> Bool {
        !context.hasImage && TurnContext.asksAboutPictureSubject(context.prompt)
            && PictureAnswers.asksAboutAnApp(context.prompt)
    }

    /// Whether this question is one the picture's text is read for.
    static func needsPictureText(_ context: AnswerContext) -> Bool {
        let prompt = context.prompt
        return PictureAnswers.asksForPictureText(prompt) || PictureAnswers.askedText(in: prompt) != nil
            || PictureAnswers.asksWhatIsShown(prompt) || PictureAnswers.asksWhereFrom(prompt) || asksAboutThisApp(context)
            || PictureAnswers.asksForLogoName(prompt)
    }

    /// The picture's text, read once when a question needs it, with the
    /// names of the user's word list spelled as listed. Nil when the chat
    /// has no picture in reach or the question is not about one; later
    /// responders then get the same nil without a second look.
    static func readPictureText(_ context: AnswerContext, _ scratch: inout Scratch) async -> String? {
        if scratch.pictureWasConsidered { return scratch.pictureText }
        scratch.pictureWasConsidered = true
        guard let read = context.latestPictureText, needsPictureText(context) else { return nil }
        scratch.pictureText = NameHints.mendAll(await read(), using: context.knownNames)
        return scratch.pictureText
    }

    /// "Welcher Name steht im Logo?".
    static func logoName(_ context: AnswerContext, _ scratch: inout Scratch) async -> AppAnswer? {
        guard let text = await readPictureText(context, &scratch),
              PictureAnswers.asksForLogoName(context.prompt) else { return nil }
        return AppAnswer(
            PictureAnswers.logoAnswer(text, knownNames: context.knownNames, language: context.replyLanguage),
            kind: .logoName
        )
    }

    /// "Steht der Name ... im Screenshot?": the model said "Nein." rightly
    /// once, but the app can look.
    static func textPresence(_ context: AnswerContext, _ scratch: inout Scratch) async -> AppAnswer? {
        guard let text = await readPictureText(context, &scratch),
              !PictureAnswers.asksForLogoName(context.prompt),
              let item = PictureAnswers.askedText(in: context.prompt) else { return nil }
        return AppAnswer(
            PictureAnswers.textPresenceAnswer(item, pictureText: text, language: context.replyLanguage),
            kind: .textPresence
        )
    }

    /// The questions the two responders below share: about the picture's
    /// text as a whole, and enough of it was read to answer from.
    private static func readablePictureText(_ context: AnswerContext, _ scratch: inout Scratch) async -> String? {
        guard let text = await readPictureText(context, &scratch),
              !PictureAnswers.asksForLogoName(context.prompt),
              PictureAnswers.askedText(in: context.prompt) == nil,
              PictureAnswers.isEnoughText(text) else { return nil }
        return text
    }

    /// "Gib den genauen Text wieder, wie er da steht".
    static func pictureText(_ context: AnswerContext, _ scratch: inout Scratch) async -> AppAnswer? {
        guard let text = await readablePictureText(context, &scratch),
              PictureAnswers.asksForPictureText(context.prompt) else { return nil }
        return AppAnswer(PictureAnswers.pictureTextAnswer(text, language: context.replyLanguage), kind: .pictureText)
    }

    /// "Was ist im Screenshot zu sehen?", "Was fehlt?".
    static func shownText(_ context: AnswerContext, _ scratch: inout Scratch) async -> AppAnswer? {
        guard let text = await readablePictureText(context, &scratch),
              !PictureAnswers.asksForPictureText(context.prompt),
              PictureAnswers.asksWhatIsShown(context.prompt) else { return nil }
        return AppAnswer(
            PictureAnswers.shownAnswer(text, missing: PictureAnswers.asksWhatIsMissing(context.prompt),
                                       language: context.replyLanguage),
            kind: .shownText
        )
    }

    // MARK: - Where an answer's names came from

    /// The picture's text as the two source answers take it: nil without
    /// a picture, empty when there is one that was not read.
    private static func pictureTextForSources(_ context: AnswerContext, _ scratch: inout Scratch) async -> String? {
        let text = await readPictureText(context, &scratch)
        return context.hasPictureInChat ? (text ?? "") : nil
    }

    /// "Ordne jeder Aussage ihre Quelle zu": each statement of the answer
    /// before (or of all of them) with what it rests on.
    static func statements(_ context: AnswerContext, _ scratch: inout Scratch) async -> AppAnswer? {
        let prompt = context.prompt
        guard PictureAnswers.asksWhereFrom(prompt), let previous = context.previousAnswer,
              PictureAnswers.asksForEachStatement(prompt) else { return nil }
        let answers = context.earlierTurns.filter { $0.role == .assistant }.map(\.content)
        let pictureText = await pictureTextForSources(context, &scratch)
        return AppAnswer(
            PictureAnswers.statementsAnswer(
                answers: PictureAnswers.asksAboutAllAnswers(prompt) ? answers : [previous],
                question: prompt, userText: context.userText, documentText: context.documentFullText,
                pictureText: pictureText, language: context.replyLanguage
            ),
            kind: .statements
        )
    }

    /// "Woher stammt diese Information?": where the names and numbers of
    /// the answer before are written, if anywhere.
    static func sources(_ context: AnswerContext, _ scratch: inout Scratch) async -> AppAnswer? {
        let prompt = context.prompt
        guard PictureAnswers.asksWhereFrom(prompt), let previous = context.previousAnswer else { return nil }
        let answers = context.earlierTurns.filter { $0.role == .assistant }.map(\.content)
        let pictureText = await pictureTextForSources(context, &scratch)
        return PictureAnswers.sourceAnswer(
            for: prompt, previousAnswer: previous, userText: context.userText,
            chatText: answers.dropLast().joined(separator: "\n"),
            documentText: context.documentFullText, pictureText: pictureText,
            hasPicture: context.hasPictureInChat, language: context.replyLanguage
        ).map { AppAnswer($0, kind: .sources) }
    }

    // MARK: - The developer and the app

    /// Where the developer is from, his age, greetings for him (see
    /// `DeveloperAnswers`).
    static func developer(_ context: AnswerContext) -> AppAnswer? {
        DeveloperAnswers.answer(for: context.prompt, previousAnswer: context.previousAnswer,
                                language: context.replyLanguage)
            .map { AppAnswer($0, kind: .developer) }
    }

    /// "Kannst du mir etwas über diese App erzählen?" after a screenshot
    /// that shows AiGoodbye: the app's own words about itself, said to be
    /// not from the picture.
    static func ownApp(_ context: AnswerContext, _ scratch: inout Scratch) async -> AppAnswer? {
        guard asksAboutThisApp(context), let read = await readPictureText(context, &scratch),
              read.localizedCaseInsensitiveContains("aigoodbye") else { return nil }
        let language = context.replyLanguage
        return AppAnswer(
            (PictureAnswers.ownAppIntros[language] ?? PictureAnswers.ownAppIntros[.english]!)
                + "\n\n" + AppFacts.selfAnswer(.about, assistant: context.assistant, language: language)
                + "\n\n" + PictureAnswers.Phrases.for(language).fromApp,
            kind: .ownApp
        )
    }

    /// What the assistant itself is, and what a UUID says: the app knows,
    /// the model does not (see `AppFacts`). Asked when it was made, the
    /// smallest model named a famous entrepreneur and a date in 2019.
    static func appFacts(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage, context.documentId == nil else { return nil }
        return AppFacts.answer(
            for: context.prompt, assistant: context.assistant, language: context.replyLanguage,
            personaActive: context.personaActive, timeZone: context.timeZone
        ).map { AppAnswer($0, kind: .appFacts) }
    }

    // MARK: - The chat's documents

    /// "Stimmen diese Angaben?" after a summary: checked by the app
    /// against the document (see `DocumentCheck`). The smallest model,
    /// asked that, called a right age wrong and a wrong continent right.
    static func documentCheck(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage, let source = context.documentFullText else { return nil }
        let language = context.replyLanguage
        let earlier = context.turnsBeforeTrailingQuestion
        let text: String?
        if DocumentCheck.asksAboutAllAnswers(context.prompt) {
            // "Welche deiner bisherigen Antworten waren falsch?": every
            // earlier answer of the chat.
            text = DocumentCheck.answer(
                for: context.prompt, previousAnswers: earlier.filter { $0.role == .assistant }.map(\.content),
                source: source, language: language, today: context.now(), timeZone: context.timeZone,
                factCheck: { Places.correction(in: $0, language: language) }
            )
        } else if let previousAnswer = earlier.last(where: { $0.role == .assistant })?.content,
                  DocumentCheck.asksToVerify(context.prompt) {
            text = DocumentCheck.answer(
                for: context.prompt, previousAnswer: previousAnswer, source: source, language: language,
                today: context.now(), timeZone: context.timeZone,
                factCheck: { Places.correction(in: $0, language: language) }
            )
        } else {
            text = nil
        }
        return text.map { AppAnswer($0, kind: .documentCheck) }
    }

    /// Ages and the birthday from a birth date in the chat's documents,
    /// when and where from their entries: worked out by the app (see
    /// `DocumentAnswers`, `DocumentLookup`).
    static func documentAnswer(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage, let source = context.documentFullText else { return nil }
        // The turns before this question: "Wie alt war ich da?", "Von wann
        // bis wann?".
        let earlier = context.turnsBeforeTrailingQuestion
        let previousQuestions = earlier.filter { $0.role == .user }.suffix(3).reversed().map(\.content)
        return DocumentAnswers.answer(
            for: context.prompt, source: source,
            previousQuestions: Array(previousQuestions),
            previousAnswer: earlier.last(where: { $0.role == .assistant })?.content,
            knownNames: context.knownNames, language: context.replyLanguage,
            today: context.now(), timeZone: context.timeZone
        ).map { AppAnswer($0, kind: .documentAnswer) }
    }

    // MARK: - Names, places and the date

    /// "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?" without
    /// a document (see `NameCheck`). With one, `DocumentAnswers` asked it.
    static func nameCheck(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage, context.documentFullText == nil else { return nil }
        let lastQuestion = context.earlierTurns.last(where: { $0.role == .user })?.content
        return NameCheck.answer(
            for: context.prompt, source: nil, knownNames: context.knownNames, language: context.replyLanguage,
            previousQuestions: lastQuestion.map { [$0] } ?? []
        ).map { AppAnswer($0, kind: .nameCheck) }
    }

    /// "Auf welchem Kontinent liegt Mallorca?": the smallest model said
    /// South America (see `Places`).
    static func places(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage else { return nil }
        return Places.answer(for: context.prompt, language: context.replyLanguage, knownNames: context.knownNames)
            .map { AppAnswer($0, kind: .places) }
    }

    /// Today's date, worked out by the app.
    static func today(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage, DocumentAnswers.asksForToday(context.prompt) else { return nil }
        return AppAnswer(
            DocumentAnswers.todayAnswer(language: context.replyLanguage, now: context.now(), timeZone: context.timeZone),
            kind: .today
        )
    }
}
