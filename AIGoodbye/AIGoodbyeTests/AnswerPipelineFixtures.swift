//
//  AnswerPipelineFixtures.swift
//  AIGoodbyeTests
//
//  Chats that never happened, for the tests of `AnswerPipeline`: a plain
//  chat, one with a CV attached, one with a screenshot, one after the app
//  wrote code. Invented names throughout.
//
//  Also here, word for word as far as the types allow: the chain of app
//  answers and the answer checks as they stood inside `ChatViewModel
//  .perform` before 4.0 moved them out (`LegacyChain`,
//  `LegacyAnswerChecks`). The tests hold the pipeline and the post
//  processor against them, so "no change in behaviour" is something a
//  test says, not a comment.
//

import Foundation
@testable import AIGoodbye

/// Counts how often a picture's text was read.
final class ReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}

enum PipelineFixtures {

    /// The smallest model, as most users have it.
    static let assistant = AppFacts.Assistant(
        appVersion: "4.0", modelName: "Qwen3.5 Vision 0.8B", modelMaker: "Alibaba", seesPictures: true,
        huggingFaceId: "mlx-community/Qwen3.5-0.8B-4bit", appleIntelligence: false, smallModel: true
    )

    static let berlin = TimeZone(identifier: "Europe/Berlin")!

    /// Wednesday, 9 December 2026, 11:18 in Berlin.
    static var now: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 11, minute: 18))!
    }

    static let cv = """
    Lebenslauf
    Persönliche Daten
    Name: Jonas von Halden
    Geburtsdatum: 14.03.1981
    Geburtsort: Lindau
    Berufserfahrung
    Bäckerei Sonnenhof GmbH, Weil am Rhein\t02/01 - 05/04
    Café am Markt, Ravensburg\t10/10 - 03/15
    Praktika
    Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada\t01/99 - 07/99
    Schul- / Hochschulbildung
    Grundschule am Hafen, Lindau\t1988 - 1992
    Lindau, im Oktober 2026
    """

    /// What the text recognition reads in a screenshot of the app's store
    /// page: enough text to answer from.
    static let storePage = """
    AiGoodbye: Offline AI Chat
    Dealer Of Happiness
    Version 3.6.13
    34,5 MB
    Bewertungen & Rezensionen
    Eine App, die Spaß macht
    21. Nov. · Igel-the-Lotti-Rocker
    Ich nutze die App schon eine ganze Weile und entdecke immer wieder etwas Neues.
    """

    /// A screenshot of an app that is not this one.
    static let otherApp = """
    Wolkenbuch
    Notizen für unterwegs
    Version 2.0
    Neu: Tabellen in PDFs und ein dunkles Design für lange Abende am Bodensee.
    """

    /// A logo: a few short lines.
    static let logo = "Ai\ngoodbye"

    static let python = "Hier ist das Programm:\n\n```python\nprint(\"Hallo Lindau\")\n```"

    static let page = """
    Hier ist die Seite:

    ```html
    <!DOCTYPE html>
    <html><head><title>Lindau</title></head>
    <body><h1>Willkommen in Lindau</h1><p>Die Insel im Bodensee.</p></body></html>
    ```
    """

    /// Where a question is asked.
    enum Scene: String, CaseIterable, Sendable {
        /// The first message of a new chat.
        case plain
        /// A chat with one answer by the model, about nothing in particular.
        case afterAnswer
        /// A chat with a CV attached two turns ago.
        case document
        /// The same chat, with a summary in points as the answer before:
        /// one whose statements the app can compare with the document.
        case documentSummary
        /// The CV is sent with this very message.
        case documentSent
        /// A screenshot of a store page was sent two turns ago.
        case picture
        /// The screenshot is sent with this very message.
        case pictureSent
        /// A screenshot of some other app was sent two turns ago.
        case pictureOfAnotherApp
        /// A logo was sent two turns ago.
        case logo
        /// The answer before holds a Python program.
        case afterCode
        /// The answer before holds a web page.
        case afterPage
    }

    typealias Turn = AnswerContext.Turn

    /// The turns before the question in `scene`.
    static func earlierTurns(in scene: Scene) -> [Turn] {
        switch scene {
        case .plain, .documentSent, .pictureSent:
            return []
        case .afterAnswer:
            return [Turn(role: .user, content: "Wie backe ich ein Brot?"),
                    Turn(role: .assistant, content: "Mische Mehl, Wasser, Hefe und Salz, lass den Teig gehen und backe ihn bei 220 Grad.")]
        case .document:
            return [Turn(role: .user, content: "[Lebenslauf.pdf] Analyze this document", attachmentType: .document),
                    Turn(role: .assistant, content: "Jonas von Halden wurde am 14.03.1981 in Lindau geboren. Von 02/01 bis 05/04 arbeitete er in der Bäckerei Sonnenhof GmbH in Weil am Rhein.")]
        case .documentSummary:
            return [Turn(role: .user, content: "[Lebenslauf.pdf] Analyze this document", attachmentType: .document),
                    Turn(role: .assistant, content: "Zusammenfassung des Dokuments:\n• Geburtsdatum: 14. März 1981 (im Dokument).\n• Heute (9. Dezember 2026): 44 Jahre.\n• Praktikum in Halifax, Kanada: 01/99 - 07/99.")]
        case .pictureOfAnotherApp:
            return [Turn(role: .user, content: "Was ist auf diesem Bild?", attachmentType: .image),
                    Turn(role: .assistant, content: "Der Screenshot zeigt die App „Wolkenbuch“ in Version 2.0.")]
        case .picture:
            return [Turn(role: .user, content: "Was ist auf diesem Bild?", attachmentType: .image),
                    Turn(role: .assistant, content: "Der Screenshot zeigt die Seite der App „AiGoodbye“ im App Store. Sie wurde von Mara Lindqvist bewertet.")]
        case .logo:
            return [Turn(role: .user, content: "Was ist auf diesem Bild?", attachmentType: .image),
                    Turn(role: .assistant, content: "Das Bild zeigt ein Logo mit einem grünen Frosch.")]
        case .afterCode:
            return [Turn(role: .user, content: "Schreib mir ein kurzes Python-Programm."),
                    Turn(role: .assistant, content: python)]
        case .afterPage:
            return [Turn(role: .user, content: "Schreib mir eine Internetseite über Lindau."),
                    Turn(role: .assistant, content: page)]
        }
    }

    /// `message` asked in `scene`, as the chat's view model would hand it
    /// to the pipeline: the question saved as the chat's last message, the
    /// reply language worked out from the question and the app's language.
    static func context(
        _ message: String,
        appLanguage: AppLanguage = .german,
        scene: Scene = .plain,
        knownNames: [String] = [],
        assistant: AppFacts.Assistant = PipelineFixtures.assistant,
        personaActive: Bool = false,
        reads: ReadCounter? = nil
    ) -> AnswerContext {
        let hasImage = scene == .pictureSent
        let hasDocument = scene == .document || scene == .documentSummary || scene == .documentSent
        let attachment: AttachmentType? = hasImage ? .image : (scene == .documentSent ? .document : nil)
        let shown = scene == .documentSent ? "[Lebenslauf.pdf] \(message)" : message
        let pictureText: String? = {
            switch scene {
            case .picture, .pictureSent: return storePage
            case .pictureOfAnotherApp: return otherApp
            case .logo: return logo
            default: return nil
            }
        }()
        var plainTextDocument: (@Sendable () async -> AnswerContext.NamedDocument?)?
        if hasDocument {
            plainTextDocument = { AnswerContext.NamedDocument(name: "Lebenslauf.pdf", text: cv) }
        }
        var latestPictureText: (@Sendable () async -> String)?
        if let pictureText {
            latestPictureText = {
                reads?.increment()
                return pictureText
            }
        }
        return AnswerContext(
            prompt: message,
            replyLanguage: TurnContext.replyLanguage(for: message, appLanguage: appLanguage)
                ?? TurnContext.uiLanguage(appLanguage),
            hasImage: hasImage,
            documentId: scene == .documentSent ? UUID() : nil,
            messages: earlierTurns(in: scene) + [Turn(role: .user, content: shown, attachmentType: attachment)],
            questionIsSaved: true,
            documentFullText: hasDocument ? cv : nil,
            plainTextDocument: plainTextDocument,
            latestPictureText: latestPictureText,
            assistant: assistant,
            personaActive: personaActive,
            knownNames: knownNames,
            now: { now },
            timeZone: berlin
        )
    }
}

// MARK: - The chain as it was

/// The app's own answers as `ChatViewModel.perform` worked them out before
/// 4.0: one optional string, filled by the first block that has an answer.
/// Kept in the order and with the conditions of that code; only where it
/// read the chat, the request or a store, it reads the context.
enum LegacyChain {

    static func answer(for context: AnswerContext) async -> String? {
        let prompt = context.prompt
        let hasImage = context.hasImage
        let knownNames = context.knownNames
        let documentFullText = context.documentFullText

        var documentTextAnswer: String?
        if !hasImage, TurnContext.asksForDocumentText(prompt) {
            let earlier = Array(context.messages.dropLast(context.questionIsSaved ? 1 : 0))
            let lastDocument = earlier.lastIndex { $0.role == .user && $0.attachmentType == .document }
            let lastCode = earlier.lastIndex { $0.role == .assistant && !TurnContext.codeBlocks(in: $0.content).isEmpty }
            let language = context.replyLanguage
            if context.documentId == nil, let lastCode, lastCode > (lastDocument ?? -1) {
                let content = earlier[lastCode].content
                if let page = TurnContext.pageCode(in: content),
                   !DocumentText.plainText(fromHTML: page).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    documentTextAnswer = TurnContext.pageTextAnswer(
                        text: DocumentText.plainText(fromHTML: page), language: language
                    )
                } else {
                    documentTextAnswer = TurnContext.codeTextAnswer(
                        blocks: TurnContext.codeBlocks(in: content), language: language
                    )
                }
            } else if let document = await context.plainTextDocument?() {
                documentTextAnswer = TurnContext.documentTextAnswer(name: document.name, text: document.text, language: language)
            }
        }

        let earlierMessages = Array(context.messages.dropLast(context.questionIsSaved ? 1 : 0))
        let pictureInChat = context.latestPictureText
        let replyLanguageNow = context.replyLanguage
        let asksAboutThisApp = !hasImage && TurnContext.asksAboutPictureSubject(prompt)
            && PictureAnswers.asksAboutAnApp(prompt)
        var pictureText: String?
        if documentTextAnswer == nil, let picture = pictureInChat,
           PictureAnswers.asksForPictureText(prompt) || PictureAnswers.askedText(in: prompt) != nil
            || PictureAnswers.asksWhatIsShown(prompt) || PictureAnswers.asksWhereFrom(prompt) || asksAboutThisApp
            || PictureAnswers.asksForLogoName(prompt) {
            let read = await picture()
            pictureText = NameHints.mendAll(read, using: knownNames)
        }
        if documentTextAnswer == nil, let pictureText {
            if PictureAnswers.asksForLogoName(prompt) {
                documentTextAnswer = PictureAnswers.logoAnswer(pictureText, knownNames: knownNames,
                                                               language: replyLanguageNow)
            } else if let item = PictureAnswers.askedText(in: prompt) {
                documentTextAnswer = PictureAnswers.textPresenceAnswer(item, pictureText: pictureText,
                                                                       language: replyLanguageNow)
            } else if PictureAnswers.isEnoughText(pictureText) {
                if PictureAnswers.asksForPictureText(prompt) {
                    documentTextAnswer = PictureAnswers.pictureTextAnswer(pictureText, language: replyLanguageNow)
                } else if PictureAnswers.asksWhatIsShown(prompt) {
                    documentTextAnswer = PictureAnswers.shownAnswer(
                        pictureText, missing: PictureAnswers.asksWhatIsMissing(prompt), language: replyLanguageNow
                    )
                }
            }
        }
        if documentTextAnswer == nil, PictureAnswers.asksWhereFrom(prompt),
           let previous = earlierMessages.last(where: { $0.role == .assistant })?.content {
            let answers = earlierMessages.filter { $0.role == .assistant }.map(\.content)
            let userText = (earlierMessages.filter { $0.role == .user }.map(\.content) + [prompt]).joined(separator: "\n")
            if PictureAnswers.asksForEachStatement(prompt) {
                documentTextAnswer = PictureAnswers.statementsAnswer(
                    answers: PictureAnswers.asksAboutAllAnswers(prompt) ? answers : [previous],
                    question: prompt, userText: userText, documentText: documentFullText,
                    pictureText: pictureInChat == nil ? nil : (pictureText ?? ""), language: replyLanguageNow
                )
            }
            if documentTextAnswer == nil { documentTextAnswer = PictureAnswers.sourceAnswer(
                for: prompt, previousAnswer: previous,
                userText: (earlierMessages.filter { $0.role == .user }.map(\.content) + [prompt]).joined(separator: "\n"),
                chatText: answers.dropLast().joined(separator: "\n"),
                documentText: documentFullText, pictureText: pictureInChat == nil ? nil : (pictureText ?? ""),
                hasPicture: pictureInChat != nil, language: replyLanguageNow
            ) }
        }
        if documentTextAnswer == nil {
            documentTextAnswer = DeveloperAnswers.answer(
                for: prompt, previousAnswer: earlierMessages.last(where: { $0.role == .assistant })?.content,
                language: replyLanguageNow
            )
        }
        if documentTextAnswer == nil, asksAboutThisApp, let read = pictureText,
           read.localizedCaseInsensitiveContains("aigoodbye") {
            documentTextAnswer = (PictureAnswers.ownAppIntros[replyLanguageNow] ?? PictureAnswers.ownAppIntros[.english]!)
                + "\n\n" + AppFacts.selfAnswer(.about, assistant: context.assistant, language: replyLanguageNow)
                + "\n\n" + PictureAnswers.Phrases.for(replyLanguageNow).fromApp
        }
        if documentTextAnswer == nil, !hasImage, context.documentId == nil {
            documentTextAnswer = AppFacts.answer(
                for: prompt, assistant: context.assistant, language: context.replyLanguage,
                personaActive: context.personaActive, timeZone: context.timeZone
            )
        }
        if documentTextAnswer == nil, !hasImage {
            let language = context.replyLanguage
            if let documentFullText {
                var earlier = context.messages
                if earlier.last?.role == .user { earlier.removeLast() }
                let previousQuestions = earlier.filter { $0.role == .user }.suffix(3).reversed().map(\.content)
                let previousAnswer = earlier.last(where: { $0.role == .assistant })?.content
                if DocumentCheck.asksAboutAllAnswers(prompt) {
                    documentTextAnswer = DocumentCheck.answer(
                        for: prompt, previousAnswers: earlier.filter { $0.role == .assistant }.map(\.content),
                        source: documentFullText, language: language, today: context.now(), timeZone: context.timeZone,
                        factCheck: { Places.correction(in: $0, language: language) }
                    )
                } else if let previousAnswer, DocumentCheck.asksToVerify(prompt) {
                    documentTextAnswer = DocumentCheck.answer(
                        for: prompt, previousAnswer: previousAnswer, source: documentFullText,
                        language: language, today: context.now(), timeZone: context.timeZone,
                        factCheck: { Places.correction(in: $0, language: language) }
                    )
                }
                if documentTextAnswer == nil {
                    documentTextAnswer = DocumentAnswers.answer(
                        for: prompt, source: documentFullText,
                        previousQuestions: Array(previousQuestions), previousAnswer: previousAnswer,
                        knownNames: knownNames, language: language, today: context.now(), timeZone: context.timeZone
                    )
                }
            }
            if documentTextAnswer == nil, documentFullText == nil {
                let lastQuestion = context.messages.dropLast(context.questionIsSaved ? 1 : 0)
                    .last(where: { $0.role == .user })?.content
                documentTextAnswer = NameCheck.answer(for: prompt, source: nil,
                                                      knownNames: knownNames, language: language,
                                                      previousQuestions: lastQuestion.map { [$0] } ?? [])
            }
            if documentTextAnswer == nil {
                documentTextAnswer = Places.answer(for: prompt, language: language, knownNames: knownNames)
            }
            if documentTextAnswer == nil, DocumentAnswers.asksForToday(prompt) {
                documentTextAnswer = DocumentAnswers.todayAnswer(language: language, now: context.now(),
                                                                 timeZone: context.timeZone)
            }
        }
        return documentTextAnswer
    }
}

/// The checks on the model's answer as the streaming loop of `perform`
/// made them before 4.0, for a stream that ends without being stopped by
/// the user.
enum LegacyAnswerChecks {

    struct Result: Equatable {
        /// What the bubble showed after each snapshot.
        var shown: [String] = []
        /// What was saved.
        var final = ""
        var stoppedLooping = false
        var reachedLimit = false
    }

    static func run(snapshots: [String], context: AnswerPostProcessor.Context, endedAtLimit: Bool) -> Result {
        var result = Result()
        var finalText = ""
        var stoppedLooping = false
        var raw = ""
        var checkedLength = 0
        for snapshot in snapshots {
            var text = snapshot
            if text.utf16.count >= checkedLength + 64 {
                checkedLength = text.utf16.count
                if let cut = RepetitionGuard.cut(text) {
                    text = RepetitionGuard.stopped(cut, language: context.language)
                    stoppedLooping = true
                }
            }
            raw = text
            finalText = !context.hasImage ? text : TurnContext.withoutStrayYes(text, question: context.question)
            finalText = TurnContext.withoutSelfIntroduction(finalText, question: context.question)
            if let pageAbout = context.unknownPersonName {
                finalText = InventedFacts.removed(
                    from: finalText, name: pageAbout, userText: context.userText, language: context.language
                )
            }
            result.shown.append(finalText)
            if stoppedLooping { break }
        }
        if finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { finalText = raw }
        finalText = NameHints.mendAll(finalText, using: context.knownNames)
        if !stoppedLooping, endedAtLimit, !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalText = RepetitionGuard.cutAtLimit(finalText, language: context.language)
            result.reachedLimit = true
        }
        finalText = CodeRepair.repaired(finalText, language: context.language)
        if let documentSource = context.documentSource {
            finalText = DocumentFacts.marked(finalText, source: documentSource, question: context.question,
                                             language: context.language)
        }
        finalText = Places.marked(finalText, language: context.language)
        finalText = AppClaims.removed(from: finalText)
        if context.smallModel, !stoppedLooping,
           let note = CodeRepair.reviewNote(for: finalText, language: context.language) {
            finalText += "\n\n" + note
        }
        if TurnContext.asksToExportFile(context.question),
           !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalText += "\n\n*(" + (TurnContext.exportNotes[context.language] ?? TurnContext.exportNotes[.english]!) + ")*"
        }
        result.final = finalText
        result.stoppedLooping = stoppedLooping
        return result
    }

    /// The same stream through `AnswerPostProcessor`, called the way the
    /// chat calls it.
    static func runNew(snapshots: [String], context: AnswerPostProcessor.Context, endedAtLimit: Bool) -> Result {
        var result = Result()
        var stoppedLooping = false
        var modelText = ""
        var checkedLength = 0
        for snapshot in snapshots {
            let shown = AnswerPostProcessor.process(
                snapshot, context: context,
                stage: .streaming(checkRepetition: AnswerPostProcessor.repetitionCheckIsDue(
                    for: snapshot, checkedLength: &checkedLength
                ))
            )
            if shown.stoppedLooping { stoppedLooping = true }
            modelText = shown.modelText
            result.shown.append(shown.text)
            if stoppedLooping { break }
        }
        let finished = AnswerPostProcessor.process(
            modelText, context: context,
            stage: .finished(stoppedLooping: stoppedLooping, endedAtLimit: endedAtLimit)
        )
        result.final = finished.text
        result.stoppedLooping = stoppedLooping
        result.reachedLimit = finished.reachedLimit
        return result
    }
}
