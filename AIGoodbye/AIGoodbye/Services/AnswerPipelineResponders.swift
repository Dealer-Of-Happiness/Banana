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

    // MARK: - Memory

    /// "Remember that ...", "Forget ...", "What do you remember about
    /// me?": the app does it and says what it did (`MemoryAnswers`). A
    /// model answers "I'll remember that" and has nowhere to put it, and
    /// asked what it remembers, lists what it imagines.
    static func memory(_ context: AnswerContext) async -> AppAnswer? {
        guard !context.hasImage, let memory = context.memory else { return nil }
        let language = context.replyLanguage
        let message = DocumentAnswers.withoutAttachmentLabel(context.prompt)

        // "Yes" to the question the app asked before deleting everything.
        if let asked = context.previousAnswer, isConfirmation(message) {
            let count = await memory.facts().global.count
            let languages = AppLanguage.allCases.filter { $0 != .automatic }
            if count > 0, languages.contains(where: { MemoryAnswers.confirmForgetAll(count: count, language: $0) == asked }) {
                let removed = await memory.forgetAll()
                return AppAnswer(MemoryAnswers.forgotAll(count: removed, language: language), kind: .memory)
            }
        }

        guard let command = MemoryExtractor.command(in: message) else { return nil }
        switch command {
        case .save(let text, let saidForProject):
            // A private chat leaves nothing behind, and a fact in the
            // memory file would be exactly that.
            guard !memory.isPrivateChat else {
                return AppAnswer(MemoryAnswers.privateChat(language: language), kind: .memory)
            }
            guard memory.isEnabled else {
                // "Remember that..." with memory off used to do nothing at
                // all, while the model cheerfully answered that it would.
                return AppAnswer(MemoryAnswers.memoryOff(language: language), kind: .memory)
            }
            let scope = memoryScope(of: text, saidForProject: saidForProject, inProject: memory.projectName != nil)
            let outcome = await memory.save(scope.text, scope.toProject)
            var answer = AppAnswer(MemoryAnswers.saved(outcome, projectName: memory.projectName, language: language), kind: .memory)
            switch outcome {
            case .added(let fact), .replaced(_, let fact): answer.savedFact = fact.text
            case .alreadyKnown, .rejected: break
            }
            return answer
        case .forget(let query, let explicit):
            // A bare "forget the last idea" is about the conversation
            // unless a fact says what it names: then the model answers.
            if !explicit, await memory.matches(query).isEmpty { return nil }
            let removed = await memory.forget(query)
            return AppAnswer(MemoryAnswers.forgot(removed, query: query, language: language), kind: .memory)
        case .forgetAll:
            // Asked first; the "yes" is handled above.
            let count = await memory.facts().global.count
            return AppAnswer(MemoryAnswers.confirmForgetAll(count: count, language: language), kind: .memory)
        case .list:
            let stored = await memory.facts()
            return AppAnswer(
                MemoryAnswers.list(global: stored.global, project: stored.project, projectName: memory.projectName,
                                   language: language),
                kind: .memory
            )
        }
    }

    /// Where a fact the user asked to have remembered goes. In a project's
    /// chat that is the project, unless they say it is for everywhere
    /// ("... for all my chats", "... überall"); those words are not part
    /// of the fact.
    static func memoryScope(of text: String, saidForProject: Bool, inProject: Bool) -> (text: String, toProject: Bool) {
        guard inProject else { return (text, false) }
        if saidForProject { return (text, true) }
        // Only at the start or the end of what was said: "Ich war schon
        // überall in Europa" is a fact with the word in it.
        for words in everywhereWords {
            for pattern in ["^(?:" + words + #")\s*[,:]?\s*"#, #"\s*[,;]?\s*(?:"# + words + ")$"] {
                guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { continue }
                var rest = text
                rest.removeSubrange(range)
                rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:."))
                // Only the scope and no fact: saved as said, to the project.
                guard rest.count >= 2 else { return (text, true) }
                return (rest, false)
            }
        }
        return (text, true)
    }

    /// "For every chat", as the app's languages say it.
    private static let everywhereWords: [String] = [
        #"(?:and\s+)?not\s+(?:just|only)\s+(?:for|in)\s+this\s+project|(?:for|in|across)\s+(?:all|every)\s+(?:of\s+)?(?:my\s+)?(?:chats?|conversations?|projects?)|everywhere"#,
        #"nicht\s+nur\s+(?:für|in)\s+dies(?:es|em)\s+projekt|(?:für|in)\s+allen?\s+(?:meinen?\s+)?(?:chats|unterhaltungen|gesprächen?|projekten?)|überall"#,
        #"pour\s+(?:toutes\s+les|tous\s+les)\s+(?:discussions|conversations|projets)|partout"#,
        #"para\s+todos\s+los\s+(?:chats|proyectos)|para\s+todas\s+las\s+conversaciones|en\s+todas\s+partes"#,
        #"per\s+tutte\s+le\s+(?:chat|conversazioni)|per\s+tutti\s+i\s+progetti|ovunque"#,
        #"para\s+todas\s+as\s+conversas|para\s+todos\s+os\s+(?:chats|projetos)|em\s+todo\s+lugar"#,
        #"для\s+всех\s+(?:чатов|проектов)|везде|для\s+всіх\s+(?:чатів|проєктів)|усюди|всюди"#,
        #"για\s+όλες\s+τις\s+συνομιλίες|παντού"#,
        #"(?:すべての|全ての)(?:チャット|プロジェクト)で|모든\s*(?:채팅|프로젝트)에서|(?:在|喺)?所有(?:聊天|对话|對話|项目|項目|專案)(?:中|里|裡|裡面|入面)?"#,
    ]

    /// A bare yes, in the app's languages.
    static func isConfirmation(_ message: String) -> Bool {
        let bare = message.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!,。！、").union(.whitespacesAndNewlines))
        return confirmations.contains(bare)
    }

    private static let confirmations: Set<String> = [
        "yes", "yes please", "yes, please", "yep", "yeah", "sure", "ok", "okay", "do it", "go ahead", "yes, delete them",
        "ja", "ja bitte", "ja, bitte", "mach das", "klar", "jawohl", "ja, lösch sie", "oui", "oui s'il te plaît", "vas-y",
        "d'accord", "sí", "si", "sí, por favor", "hazlo", "claro", "sì", "sì, grazie", "fallo", "certo", "sim",
        "sim, por favor", "pode", "да", "да, пожалуйста", "давай", "так", "так, будь ласка", "давай так", "ναι",
        "ναι, παρακαλώ", "はい", "お願いします", "はい、お願いします", "네", "예", "응", "是", "是的", "好", "好的", "係",
        "好呀", "可以", "好啊", "對", "要",
    ]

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
        guard PictureAnswers.asksWhereFrom(prompt), context.previousAnswer != nil,
              PictureAnswers.asksForEachStatement(prompt) else { return nil }
        // Every answer of the chat with its number, and whether the app
        // wrote it: kept with the message, or said in the answer's last
        // line as the app's answers did up to 4.0.
        let chat = context.earlierTurns.filter { $0.role == .assistant }.enumerated().map { index, turn in
            StatementSources.Answer(
                number: index + 1, text: turn.content,
                byApp: turn.answeredBy != nil || turn.content.components(separatedBy: "\n").contains { AppClaims.claimsTheApp($0) },
                aboutAnswers: turn.answeredBy.flatMap(AppAnswer.Kind.init(rawValue:)).map(answersAboutAnswers.contains) ?? false
            )
        }
        let all = PictureAnswers.asksAboutAllAnswers(prompt)
        let pictureText = await pictureTextForSources(context, &scratch)
        let userMessages = context.earlierTurns.filter { $0.role == .user }
            .map { DocumentAnswers.withoutAttachmentLabel($0.content) }
            // A retried question is among the chat's messages already.
            .filter { $0 != prompt }
        return AppAnswer(
            StatementSources.answer(
                sorted: all ? chat : Array(chat.suffix(1)), chat: chat, all: all,
                material: StatementSources.Material(userMessages: userMessages, documentText: context.documentFullText,
                                                    pictureText: pictureText),
                language: context.replyLanguage
            ),
            kind: .statements
        )
    }

    /// The app's answers that are about earlier answers: what they find
    /// is the app's own, whatever names they quote.
    private static let answersAboutAnswers: Set<AppAnswer.Kind> = [.selfCheck, .statements, .sources, .documentCheck]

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
        // "Kannst du mir etwas über diese App erzählen?" under a
        // screenshot: "diese App" is the one in the picture. When that is
        // AiGoodbye, `ownApp` has answered; when it is another app, the
        // model describes the picture, and the app must not list what the
        // assistant can do.
        if context.hasPictureInChat, asksAboutThisApp(context),
           !context.prompt.localizedCaseInsensitiveContains("goodbye") {
            return nil
        }
        return AppFacts.answer(
            for: context.prompt, assistant: context.assistant, language: context.replyLanguage,
            personaActive: context.personaActive, timeZone: context.timeZone
        ).map { AppAnswer($0, kind: .appFacts) }
    }

    // MARK: - A name in the answer before

    /// "Wurde mein Künstlername korrekt erkannt? Wurde ein zusätzliches
    /// Wort an den Namen angehängt?": how a name stands in the answer
    /// before, place by place (see `SelfCheck`). With or without a
    /// document; nothing closes the answer but its findings.
    static func selfCheck(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage else { return nil }
        let earlier = context.turnsBeforeTrailingQuestion
        return SelfCheck.answer(
            for: context.prompt, previousAnswer: earlier.last(where: { $0.role == .assistant })?.content,
            earlierUserMessages: earlier.filter { $0.role == .user }.map(\.content),
            document: context.documentFullText, knownNames: context.knownNames, language: context.replyLanguage
        ).map { AppAnswer($0, kind: .selfCheck) }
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

    // MARK: - Sums, dates and units

    /// What `Tools` works out for this message, if it reads it as a sum,
    /// a date question or a conversion.
    static func toolResult(_ context: AnswerContext) -> ToolResult? {
        Tools.result(for: context.prompt, language: context.replyLanguage, now: context.now(), timeZone: context.timeZone)
    }

    /// The tool's result as a source for the answer.
    static func source(of result: ToolResult) -> SourceReference {
        SourceReference(kind: .tool, title: result.tool.rawValue, quote: result.input)
    }

    /// "Was ist 17 mal 23?": the exact result, stated by the app. A
    /// result that is only a part of the request goes to the model as a
    /// fact instead (`toolMaterial`).
    static func tools(_ context: AnswerContext) -> AppAnswer? {
        guard !context.hasImage, let result = toolResult(context), result.answersWholeQuestion else { return nil }
        return AppAnswer(result.answer, kind: .tool, sources: [source(of: result)])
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
