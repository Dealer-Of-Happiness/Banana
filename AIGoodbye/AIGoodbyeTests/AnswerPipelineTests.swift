//
//  AnswerPipelineTests.swift
//  AIGoodbyeTests
//
//  The app's own answers, end to end: a made-up chat goes into
//  `AnswerPipeline.answer(for:)` and the answer that comes out is the
//  responder's the question was meant for. One chat for every kind of
//  answer, then the rules between them: which responder goes first, when
//  a picture's text is read, what a retry sees. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct AnswerPipelineTests {

    typealias Scene = PipelineFixtures.Scene
    typealias Turn = AnswerContext.Turn

    func context(_ message: String, language: AppLanguage = .german, scene: Scene = .plain,
                 knownNames: [String] = [], reads: ReadCounter? = nil) -> AnswerContext {
        PipelineFixtures.context(message, appLanguage: language, scene: scene, knownNames: knownNames, reads: reads)
    }

    func answer(_ message: String, language: AppLanguage = .german, scene: Scene = .plain,
                knownNames: [String] = []) async -> AppAnswer? {
        await AnswerPipeline.answer(for: context(message, language: language, scene: scene, knownNames: knownNames))
    }

    // MARK: - One chat for every kind of answer

    @Test func aDocumentsTextIsGivenByTheApp() async {
        let given = await answer("Sag mir, was da als reiner Text steht", scene: .document)
        #expect(given?.kind == .documentText)
        #expect(given?.text.contains("Lebenslauf.pdf") == true)
        #expect(given?.text.contains("Geburtsdatum: 14.03.1981") == true)
        #expect(given?.sessionReset == .allSessions)
        #expect(given?.resetsSession == true)
        // Sent with the message itself.
        #expect(await answer("Show me the full text", language: .english, scene: .documentSent)?.kind == .documentText)
        // No document, no code, no picture: nothing of the app's to show.
        #expect(await answer("Sag mir, was da als reiner Text steht") == nil)
    }

    @Test func thePageAnAnswerWroteIsGivenAsText() async {
        let given = await answer("Sag mir, was da als reiner Text steht", scene: .afterPage)
        #expect(given?.kind == .pageText)
        #expect(given?.text.contains("Willkommen in Lindau") == true)
        #expect(given?.text.contains("<h1>") == false)
    }

    @Test func theCodeOfAnAnswerIsGivenAsWritten() async {
        let given = await answer("Sag mir, was da als reiner Text steht", scene: .afterCode)
        #expect(given?.kind == .codeText)
        #expect(given?.text.contains("print(\"Hallo Lindau\")") == true)
    }

    @Test func whicheverCameLastIsTheTextMeant() async {
        // Code in an answer, then a document sent: "da" is the document.
        var chat = context("Sag mir, was da als reiner Text steht", scene: .document)
        chat.messages = PipelineFixtures.earlierTurns(in: .afterCode) + chat.messages
        #expect(await AnswerPipeline.answer(for: chat)?.kind == .documentText)
        // A document, then code in an answer: the code.
        chat.messages = PipelineFixtures.earlierTurns(in: .document) + PipelineFixtures.earlierTurns(in: .afterCode)
            + [Turn(role: .user, content: chat.prompt)]
        #expect(await AnswerPipeline.answer(for: chat)?.kind == .codeText)
        // Sent with a document, the document, whatever the chat holds.
        chat.documentId = UUID()
        #expect(await AnswerPipeline.answer(for: chat)?.kind == .documentText)
    }

    @Test func theNameInALogo() async {
        let given = await answer("Welcher Name steht im Logo?", scene: .logo)
        #expect(given?.kind == .logoName)
        #expect(given?.text.contains("„AiGoodbye“") == true)
        // A name from the user's word list, read over three lines.
        var tour = context("What does the logo say?", language: .english, scene: .logo,
                           knownNames: ["Igel-the-Lotti-Rocker"])
        tour.latestPictureText = { "Igel-the-\nLotti-\nRocker\nTour 2026" }
        let named = await AnswerPipeline.answer(for: tour)
        #expect(named?.kind == .logoName)
        #expect(named?.text.contains("Igel-the-Lotti-Rocker") == true)
    }

    @Test func whetherAWordStandsInThePicture() async {
        let there = await answer("Steht der Name AiGoodbye im Screenshot?", scene: .picture)
        #expect(there?.kind == .textPresence)
        #expect(there?.text.hasPrefix("Ja, „AiGoodbye“ steht im Text des Bildes.") == true)
        let missing = await answer("Steht der Name Jonas von Halden im Screenshot?", scene: .picture)
        #expect(missing?.kind == .textPresence)
        #expect(missing?.text.hasPrefix("Nein, „Jonas von Halden“ steht nicht im Text des Bildes.") == true)
    }

    @Test func aPicturesTextAsItWasRead() async {
        let given = await answer("Gib den genauen Text wieder, wie er da steht", scene: .pictureSent)
        #expect(given?.kind == .pictureText)
        #expect(given?.text.hasPrefix("Im Bild steht, so wie die Texterkennung deines Geräts es gelesen hat:") == true)
        #expect(given?.text.contains("Version 3.6.13") == true)
        // A logo's two words are not enough to answer from: the model looks.
        #expect(await answer("Gib den genauen Text wieder, wie er da steht", scene: .logo) == nil)
    }

    @Test func whatAScreenshotShows() async {
        let given = await answer("Welche Informationen sind tatsächlich im Screenshot zu sehen und welche fehlen?",
                                 scene: .picture)
        #expect(given?.kind == .shownText)
        #expect(given?.text.contains("Version 3.6.13") == true)
        #expect(given?.text.contains("Was nicht im Bild steht, kann die App nicht aufzählen, ohne zu raten.") == true)
    }

    @Test func eachStatementWithItsSource() async {
        let given = await answer(
            "Ordne jede deiner Aussagen eindeutig einer Quelle zu: Screenshot, meine Nachrichten, Dokument oder Sprachmodell.",
            scene: .picture
        )
        #expect(given?.kind == .statements)
        #expect(given?.text.contains("AiGoodbye") == true)
    }

    @Test func whereANameInTheAnswerCameFrom() async {
        let given = await answer("Woher stammt diese Information?", scene: .picture)
        #expect(given?.kind == .sources)
        #expect(given?.text.hasPrefix("„AiGoodbye“ steht im Bild") == true)
        // Without an answer before it there is nothing to trace.
        #expect(await answer("Woher stammt diese Information?") == nil)
    }

    @Test func theDeveloperIsAnsweredByTheApp() async {
        let greetings = await answer("Richte Dmitry Mikhaylov bitte Grüße aus")
        #expect(greetings?.kind == .developer)
        let origin = await answer("Where does Dmitry Mikhaylov live?", language: .english)
        #expect(origin?.kind == .developer)
        #expect(origin?.text == DeveloperAnswers.Phrases.for(.english).unknown)
    }

    @Test func theAppAboutItselfUnderAScreenshotOfIt() async {
        let given = await answer("Kannst du mir etwas über diese App erzählen?", scene: .picture)
        #expect(given?.kind == .ownApp)
        #expect(given?.text.hasPrefix(PictureAnswers.ownAppIntros[.german]!) == true)
        #expect(given?.text.hasSuffix(PictureAnswers.Phrases.for(.german).fromApp) == true)
        // A screenshot of some other app: not this responder's, and not
        // the app's facts about itself either. The model describes it.
        var scratch = AnswerPipeline.Scratch()
        let other = context("Kannst du mir etwas über diese App erzählen?", scene: .pictureOfAnotherApp)
        #expect(await AnswerPipeline.respond(.ownApp, to: other, scratch: &scratch) == nil)
        #expect(scratch.pictureText?.hasPrefix("Wolkenbuch") == true)
        #expect(await AnswerPipeline.respond(.appFacts, to: other, scratch: &scratch) == nil)
        #expect(await AnswerPipeline.answer(for: other) == nil)
        // Named, AiGoodbye is AiGoodbye, whatever the picture shows.
        #expect(await answer("Was kann die App AiGoodbye?", scene: .pictureOfAnotherApp)?.kind == .appFacts)
    }

    @Test func whatTheAssistantIs() async {
        let given = await answer("Wer bist du?")
        #expect(given?.kind == .appFacts)
        #expect(given?.text == AppFacts.selfAnswer(.about, assistant: PipelineFixtures.assistant, language: .german))
        // While a persona speaks, "Wer bist du?" is the persona's.
        let persona = PipelineFixtures.context("Wer bist du?", personaActive: true)
        #expect(await AnswerPipeline.answer(for: persona) == nil)
    }

    @Test func anEarlierAnswerCheckedAgainstTheDocument() async {
        let given = await answer("Stimmen diese Angaben?", scene: .documentSummary)
        #expect(given?.kind == .documentCheck)
        #expect(given?.text.hasPrefix("Ich habe die Angaben aus der letzten Antwort mit dem Dokument verglichen:") == true)
        #expect(given?.text.contains("• Stimmt: Geburtsdatum 14. März 1981, so steht es im Dokument.") == true)
        #expect(given?.text.hasSuffix("Diesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell.") == true)
        let all = await answer("Prüfe deine vorherigen Antworten anhand des Dokuments.", scene: .document)
        #expect(all?.kind == .documentCheck)
    }

    @Test func anAgeFromTheDocumentsBirthDate() async {
        let given = await answer("Wie alt bin ich?", scene: .document)
        #expect(given?.kind == .documentAnswer)
        #expect(given?.text == "Im Dokument steht als Geburtsdatum der 14. März 1981. Heute ist der 9. Dezember 2026, das sind 45 Jahre.\n\nDas hat die App selbst aus dem Dokument berechnet, nicht das Sprachmodell.")
    }

    @Test func aStageNameIsNotAPlace() async {
        let given = await answer("Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?")
        #expect(given?.kind == .nameCheck)
        #expect(given?.text.contains("Igel-the-Lotti-Rocker") == true)
    }

    @Test func whereAPlaceLies() async {
        let given = await answer("Auf welchem Kontinent liegt Mallorca?")
        #expect(given?.kind == .places)
        #expect(given?.text.contains("Europa") == true)
    }

    @Test func todaysDate() async {
        let given = await answer("Wie spät ist es?")
        #expect(given?.kind == .today)
        #expect(given?.text.hasPrefix("Es ist jetzt Mittwoch, 9. Dezember 2026 um 11:18") == true)
    }

    @Test func aNameGivenAsTheUsersOwnIsGreetedByTheApp() async {
        var state = PeopleState()
        var asked: [String] = []
        let result = await AnswerPipeline.people(
            for: context("Ich heiße Jonas von Halden."), appLanguage: .german, fallbackLanguage: .english,
            rememberedFacts: [], state: &state,
            probe: { prompt, _ in
                asked.append(prompt)
                return nil
            }
        )
        #expect(result.answer?.kind == .people)
        #expect(result.answer?.text == TurnContext.Phrases.for(.german).greeting("Jonas von Halden"))
        // Only the on-device model's session is dropped: the guard runs on
        // that backend alone.
        #expect(result.answer?.sessionReset == .localModelSession)
        #expect(result.answer?.resetsSession == true)
        #expect(result.outcome.introducedName == "Jonas von Halden")
        #expect(state.userName == "Jonas von Halden")
        #expect(asked.isEmpty)
        // Nothing about anyone: the model answers, and is told nothing.
        let plain = await AnswerPipeline.people(
            for: context("Schreib mir ein Gedicht über den Bodensee."), appLanguage: .german,
            fallbackLanguage: .english, rememberedFacts: [], state: &state, probe: { _, _ in nil }
        )
        #expect(plain.answer == nil)
        #expect(plain.outcome.fixed == nil)
    }

    /// Every kind of answer above, in one list: a kind added to the enum
    /// without a chat that produces it fails here.
    @Test func everyKindOfAnswerIsReached() async {
        let chats: [(AppAnswer.Kind, String, Scene)] = [
            (.documentText, "Sag mir, was da als reiner Text steht", .document),
            (.pageText, "Sag mir, was da als reiner Text steht", .afterPage),
            (.codeText, "Sag mir, was da als reiner Text steht", .afterCode),
            (.logoName, "Welcher Name steht im Logo?", .logo),
            (.textPresence, "Steht der Name AiGoodbye im Screenshot?", .picture),
            (.pictureText, "Gib den genauen Text wieder, wie er da steht", .pictureSent),
            (.shownText, "Welche Informationen sind tatsächlich im Screenshot zu sehen und welche fehlen?", .picture),
            (.statements, "Ordne jede deiner Aussagen eindeutig einer Quelle zu: Screenshot, meine Nachrichten, Dokument oder Sprachmodell.", .picture),
            (.sources, "Woher stammt diese Information?", .picture),
            (.developer, "Richte Dmitry Mikhaylov bitte Grüße aus", .plain),
            (.ownApp, "Kannst du mir etwas über diese App erzählen?", .picture),
            (.appFacts, "Wer bist du?", .plain),
            (.selfCheck, "Wurde der Name Jonas von Halden korrekt geschrieben?", .document),
            (.documentCheck, "Stimmen diese Angaben?", .documentSummary),
            (.documentAnswer, "Wie alt bin ich?", .document),
            (.nameCheck, "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?", .plain),
            (.places, "Auf welchem Kontinent liegt Mallorca?", .plain),
            (.tool, "Wie viel sind 17 mal 23?", .plain),
            (.today, "Wie spät ist es?", .plain),
        ]
        // The people guard and a failed lookup answer outside the
        // pipeline; memory needs a store (AnswerPipelineMemoryTests).
        var reached: Set<AppAnswer.Kind> = [.people, .lookup, .memory]
        for (kind, message, scene) in chats {
            let given = await answer(message, scene: scene)
            #expect(given?.kind == kind, "\(message)")
            #expect(given?.text.isEmpty == false, "\(message)")
            // The model saw none of these exchanges.
            #expect(given?.sessionReset == .allSessions, "\(message)")
            if let given { reached.insert(given.kind) }
        }
        #expect(reached == Set(AppAnswer.Kind.allCases))
    }

    // MARK: - The model's turns

    @Test func whatTheAppCannotAnswerGoesToTheModel() async {
        for (message, scene) in [
            ("Schreib mir ein Gedicht über den Bodensee.", Scene.plain),
            ("Fasse das Dokument zusammen.", .document),
            ("Was ist auf diesem Bild?", .pictureSent),
            ("Wie viele Sterne hat die Bewertung?", .picture),
            ("Wo liegt das Haus von Jonas?", .plain),
        ] {
            #expect(await answer(message, scene: scene) == nil, "\(message)")
        }
    }

    @Test func aSumThatIsTheWholeMessageIsAnsweredAndNotHandedToTheModel() async {
        #expect(await AnswerPipeline.toolMaterial(for: context("Wie viel sind 17 mal 23?")) == nil)
        #expect(await answer("Wie viel sind 17 mal 23?")?.kind == .tool)
    }

    // MARK: - The order

    @Test func theRespondersAreTriedInTheOrderOfTheOldChain() {
        #expect(AnswerPipeline.order.map(\.rawValue) == [
            "memory",
            "documentText", "logoName", "textPresence", "pictureText", "shownText", "statements", "sources",
            "developer", "ownApp", "appFacts", "selfCheck", "documentCheck", "documentAnswer", "nameCheck", "places", "tools",
            "today",
        ])
    }

    @Test func anEarlierResponderWinsOverALaterOne() async {
        // "What does it say?" is a request for a document's text and for a
        // picture's: with a document in the chat, the document's.
        #expect(await answer("What does it say?", language: .english, scene: .document)?.kind == .documentText)
        #expect(await answer("What does it say?", language: .english, scene: .picture)?.kind == .pictureText)
        // "Woher stammt das Sprachmodell?" is about the model's download,
        // not about the answer before.
        #expect(await answer("Woher stammt das Sprachmodell?", scene: .picture)?.kind == .appFacts)
        // The date is asked for in a chat with a document: still the date.
        #expect(await answer("Wie spät ist es?", scene: .document)?.kind == .today)
        // A question about the logo's name is never taken for "is this
        // word in the picture".
        let logo = context("Was steht im Logo auf dem Bild?", scene: .logo)
        #expect(await AnswerPipeline.answer(for: logo)?.kind == .logoName)
        var scratch = AnswerPipeline.Scratch()
        #expect(await AnswerPipeline.respond(.textPresence, to: logo, scratch: &scratch) == nil)
        #expect(await AnswerPipeline.respond(.pictureText, to: logo, scratch: &scratch) == nil)
        #expect(await AnswerPipeline.respond(.shownText, to: logo, scratch: &scratch) == nil)
    }

    @Test func aPictureSentWithTheMessageKeepsTheOtherAnswersOut() async {
        for message in ["Wer bist du?", "Auf welchem Kontinent liegt Mallorca?", "Wie spät ist es?",
                        "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?", "Sag mir, was da als reiner Text steht"] {
            #expect(await answer(message, scene: .pictureSent) == nil, "\(message)")
        }
    }

    @Test func aDocumentSentWithTheMessageKeepsTheAssistantsOwnFactsOut() async {
        // "[Lebenslauf.pdf] Wer bist du?" is about the document's person.
        var scratch = AnswerPipeline.Scratch()
        let sent = context("Wer bist du?", scene: .documentSent)
        #expect(await AnswerPipeline.respond(.appFacts, to: sent, scratch: &scratch) == nil)
        let later = context("Wer bist du?", scene: .document)
        #expect(await AnswerPipeline.respond(.appFacts, to: later, scratch: &scratch)?.kind == .appFacts)
    }

    @Test func withADocumentTheNameCheckIsTheDocumentAnswers() async {
        var scratch = AnswerPipeline.Scratch()
        let question = "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?"
        #expect(await AnswerPipeline.respond(.nameCheck, to: context(question, scene: .document), scratch: &scratch) == nil)
        #expect(await AnswerPipeline.respond(.nameCheck, to: context(question), scratch: &scratch)?.kind == .nameCheck)
    }

    // MARK: - The picture's text

    @Test func thePictureIsReadOnceAndOnlyWhenAsked() async {
        // A question about the picture's text: one read, shared by every
        // responder that looks at it.
        let once = ReadCounter()
        _ = await AnswerPipeline.answer(for: context("Kannst du mir etwas über diese App erzählen?", scene: .picture, reads: once))
        #expect(once.count == 1)
        // A question that goes all the way to the model, the picture's two
        // words being too few to answer from: still one.
        let through = ReadCounter()
        #expect(await AnswerPipeline.answer(for: context("Gib den genauen Text wieder, wie er da steht", scene: .logo, reads: through)) == nil)
        #expect(through.count == 1)
        // Not about the picture's text: never read.
        let never = ReadCounter()
        _ = await AnswerPipeline.answer(for: context("Wie spät ist es?", scene: .picture, reads: never))
        _ = await AnswerPipeline.answer(for: context("Wie viele Sterne hat die Bewertung?", scene: .picture, reads: never))
        #expect(never.count == 0)
        // Answered before the picture's turn came.
        let earlier = ReadCounter()
        var chat = context("What does it say?", language: .english, scene: .picture, reads: earlier)
        chat.messages = PipelineFixtures.earlierTurns(in: .afterCode) + [Turn(role: .user, content: chat.prompt)]
        #expect(await AnswerPipeline.answer(for: chat)?.kind == .codeText)
        #expect(earlier.count == 0)
    }

    @Test func namesInThePicturesTextAreSpelledAsTheUserSpellsThem() async {
        var chat = context("Gib den genauen Text wieder, wie er da steht", scene: .pictureSent,
                           knownNames: ["Igel-the-Lotti-Rocker"])
        chat.latestPictureText = {
            "Bewertungen & Rezensionen\nEine App, die Spaß macht\n21. Nov. · Igel der Lotti-Rocker\nIch nutze die App schon eine ganze Weile und entdecke immer wieder etwas Neues."
        }
        let given = await AnswerPipeline.answer(for: chat)
        #expect(given?.kind == .pictureText)
        #expect(given?.text.contains("Igel-the-Lotti-Rocker") == true)
    }

    @Test func sourcesTakeAnUnreadPictureAsEmptyAndNoPictureAsNone() async {
        // The same question with and without a picture in the chat gives
        // what the old chain gave, which told the two apart.
        for scene in [Scene.picture, .afterAnswer, .document] {
            let chat = context("Woher stammt diese Information?", scene: scene)
            #expect(await AnswerPipeline.answer(for: chat)?.text == (await LegacyChain.answer(for: chat)), "\(scene)")
        }
    }

    // MARK: - Retries

    @Test func aRetriedQuestionIsNotItsOwnEarlierQuestion() {
        // Asked once, failed, asked again: the question is the chat's last
        // message and no new one is saved.
        var retry = context("Und wo noch?", scene: .document)
        retry.questionIsSaved = false
        #expect(retry.earlierTurns.last?.content == "Und wo noch?")
        #expect(retry.turnsBeforeTrailingQuestion.last?.role == .assistant)
        #expect(retry.turnsBeforeTrailingQuestion.count == retry.earlierTurns.count - 1)
        // A first attempt: both views end with the answer before.
        let first = context("Und wo noch?", scene: .document)
        #expect(first.earlierTurns == first.turnsBeforeTrailingQuestion)
        #expect(first.previousAnswer?.hasPrefix("Jonas von Halden wurde am 14.03.1981") == true)
        #expect(first.userText.hasSuffix("\nUnd wo noch?"))
    }

    @Test func aRetryGetsTheAnswerTheFirstAttemptWouldHave() async {
        for (message, scene) in [("Wie alt bin ich?", Scene.document), ("Stimmen diese Angaben?", .documentSummary),
                                 ("Woher stammt diese Information?", .picture), ("Wer bist du?", .plain)] {
            var retry = context(message, scene: scene)
            retry.questionIsSaved = false
            let given = await AnswerPipeline.answer(for: retry)
            #expect(given?.text == (await LegacyChain.answer(for: retry)), "\(message)")
            #expect(given != nil, "\(message)")
        }
    }
}

// MARK: - The checks on the model's answer

struct AnswerPostProcessorTests {

    func snapshots(of text: String, step: Int = 7) -> [String] {
        var result: [String] = []
        var end = text.startIndex
        while end < text.endIndex {
            end = text.index(end, offsetBy: step, limitedBy: text.endIndex) ?? text.endIndex
            result.append(String(text[..<end]))
        }
        return result
    }

    @Test func aPlainAnswerPassesUnchanged() {
        let checks = AnswerPostProcessor.Context(question: "Wie backe ich ein Brot?", language: .german)
        let text = "Mische Mehl, Wasser, Hefe und Salz."
        let shown = AnswerPostProcessor.process(text, context: checks, stage: .streaming(checkRepetition: true))
        #expect(shown == AnswerPostProcessor.Output(text: text, modelText: text, stoppedLooping: false, reachedLimit: false))
        let final = AnswerPostProcessor.process(text, context: checks,
                                                stage: .finished(stoppedLooping: false, endedAtLimit: false))
        #expect(final.text == text)
        #expect(!final.reachedLimit)
    }

    @Test func theSameTextAndContextGiveTheSameResult() {
        let checks = AnswerPostProcessor.Context(question: "Was siehst du auf diesem Bild?", hasImage: true,
                                                 language: .german, knownNames: ["Igel-the-Lotti-Rocker"])
        let text = "Ja, ich habe das Bild gesehen. Ein Logo von Igel der Lotti-Rocker mit einem Frosch."
        let stage = AnswerPostProcessor.Stage.finished(stoppedLooping: false, endedAtLimit: false)
        let first = AnswerPostProcessor.process(text, context: checks, stage: stage)
        #expect(first == AnswerPostProcessor.process(text, context: checks, stage: stage))
        #expect(first.text == "Ein Logo von Igel-the-Lotti-Rocker mit einem Frosch.")
    }

    @Test func theStrayYesGoesWhileTheAnswerStreams() {
        let checks = AnswerPostProcessor.Context(question: "Was siehst du auf diesem Bild?", hasImage: true, language: .german)
        // While the opener may still be arriving, nothing is shown.
        let arriving = AnswerPostProcessor.process("Ja, ich habe das", context: checks, stage: .streaming(checkRepetition: false))
        #expect(arriving.text.isEmpty)
        #expect(arriving.modelText == "Ja, ich habe das")
        let there = AnswerPostProcessor.process("Ja, ich habe das Bild gesehen. Ein Frosch.", context: checks,
                                                stage: .streaming(checkRepetition: false))
        #expect(there.text == "Ein Frosch.")
        // Nothing but the opener: what the model said is kept.
        let only = AnswerPostProcessor.process("Ja, ich habe das Bild gesehen.", context: checks,
                                               stage: .finished(stoppedLooping: false, endedAtLimit: false))
        #expect(only.text == "Ja, ich habe das Bild gesehen.")
        // Without a picture the sentence is an answer like any other.
        let plain = AnswerPostProcessor.Context(question: "Was siehst du auf diesem Bild?", language: .german)
        #expect(AnswerPostProcessor.process("Ja, ich habe das Bild gesehen. Ein Frosch.", context: plain,
                                            stage: .streaming(checkRepetition: false)).text
                == "Ja, ich habe das Bild gesehen. Ein Frosch.")
    }

    @Test func aLoopIsCutOnlyWhenTheCheckIsDue() {
        let checks = AnswerPostProcessor.Context(question: "Erzähl mir etwas.", language: .german)
        let looping = String(repeating: "Das ist ein Satz, der sich immer wieder wiederholt. ", count: 12)
        let unchecked = AnswerPostProcessor.process(looping, context: checks, stage: .streaming(checkRepetition: false))
        #expect(!unchecked.stoppedLooping)
        #expect(unchecked.text == looping)
        let checked = AnswerPostProcessor.process(looping, context: checks, stage: .streaming(checkRepetition: true))
        #expect(checked.stoppedLooping)
        #expect(checked.text.count < looping.count)
        #expect(checked.modelText == checked.text)
        // A stopped answer is not also said to have hit the length limit.
        let final = AnswerPostProcessor.process(checked.modelText, context: checks,
                                                stage: .finished(stoppedLooping: true, endedAtLimit: true))
        #expect(!final.reachedLimit)
        #expect(final.text == checked.text)
    }

    @Test func theLoopCheckComesEveryFewDozenCharacters() {
        var checkedLength = 0
        #expect(!AnswerPostProcessor.repetitionCheckIsDue(for: String(repeating: "a", count: 63), checkedLength: &checkedLength))
        #expect(checkedLength == 0)
        #expect(AnswerPostProcessor.repetitionCheckIsDue(for: String(repeating: "a", count: 64), checkedLength: &checkedLength))
        #expect(checkedLength == 64)
        #expect(!AnswerPostProcessor.repetitionCheckIsDue(for: String(repeating: "a", count: 100), checkedLength: &checkedLength))
        #expect(AnswerPostProcessor.repetitionCheckIsDue(for: String(repeating: "a", count: 128), checkedLength: &checkedLength))
        #expect(checkedLength == 128)
    }

    @Test func anAnswerCutAtTheLengthLimitSaysSo() {
        let checks = AnswerPostProcessor.Context(question: "Schreib mir eine Seite.", language: .german)
        let page = "Hier ist die Seite:\n\n```html\n<html><body><h1>Lindau</h1>"
        let final = AnswerPostProcessor.process(page, context: checks,
                                                stage: .finished(stoppedLooping: false, endedAtLimit: true))
        #expect(final.reachedLimit)
        #expect(final.text == CodeRepair.repaired(RepetitionGuard.cutAtLimit(page, language: .german), language: .german))
        // Nothing arrived: nothing to mark.
        let empty = AnswerPostProcessor.process("", context: checks,
                                                stage: .finished(stoppedLooping: false, endedAtLimit: true))
        #expect(empty.text.isEmpty)
        #expect(!empty.reachedLimit)
    }

    @Test func theNotesUnderAnAnswer() {
        // Asked for a PDF: where the export is, in the answer's language.
        let export = AnswerPostProcessor.Context(question: "Exportiere das als PDF.", language: .german)
        #expect(TurnContext.asksToExportFile(export.question))
        let noted = AnswerPostProcessor.process("Gern.", context: export,
                                                stage: .finished(stoppedLooping: false, endedAtLimit: false))
        #expect(noted.text == "Gern.\n\n*(" + TurnContext.exportNotes[.german]! + ")*")
        // The streaming bubble never carries the note.
        #expect(AnswerPostProcessor.process("Gern.", context: export, stage: .streaming(checkRepetition: true)).text == "Gern.")
        // The app's own closing line never stands under the model's answer.
        let plain = AnswerPostProcessor.Context(question: "Wie alt bin ich?", language: .german)
        let claimed = "Du bist 45 Jahre alt.\n\nDas hat die App selbst aus dem Dokument berechnet, nicht das Sprachmodell."
        #expect(AnswerPostProcessor.process(claimed, context: plain,
                                            stage: .finished(stoppedLooping: false, endedAtLimit: false)).text
                == AppClaims.removed(from: claimed))
    }

    @Test func aTownOnTheWrongContinentIsMarked() {
        let checks = AnswerPostProcessor.Context(question: "Wo liegt Mallorca?", language: .german)
        let wrong = "Mallorca liegt in Südamerika."
        let final = AnswerPostProcessor.process(wrong, context: checks,
                                                stage: .finished(stoppedLooping: false, endedAtLimit: false))
        #expect(final.text == Places.marked(wrong, language: .german))
        #expect(final.text != wrong)
    }

    /// The whole of it against the loop it was taken out of: the same
    /// streams give the same bubbles and the same saved answer.
    @Test func streamsComeOutAsTheOldLoopLeftThem() {
        let python = "Hier ist das Programm:\n\n```python\ndef wurzel(x):\n    return math.sqrt(x)\n\nprint(wurzel(16))\n```\nFertig."
        let looping = "Die Antwort ist einfach. " + String(repeating: "Das ist ein Satz, der sich immer wieder wiederholt. ", count: 14)
        let page = "Hier ist die Seite über Jonas von Halden:\n\n```html\n<html><body><h1>Jonas von Halden</h1><p>Jonas von Halden ist ein bekannter Architekt aus Bregenz, der 1975 geboren wurde.</p></body></html>\n```"
        let cases: [(String, AnswerPostProcessor.Context, Bool)] = [
            ("Mische Mehl, Wasser, Hefe und Salz, lass den Teig gehen und backe ihn bei 220 Grad.",
             .init(question: "Wie backe ich ein Brot?", language: .german), false),
            ("Ja, ich habe das Bild gesehen. Ein Logo von Igel der Lotti-Rocker mit einem grünen Frosch.",
             .init(question: "Was siehst du auf diesem Bild?", hasImage: true, language: .german,
                   knownNames: ["Igel-the-Lotti-Rocker"]), false),
            ("Ja, ich habe das Bild gesehen.",
             .init(question: "Was siehst du auf diesem Bild?", hasImage: true, language: .german), false),
            ("Hallo! Ich bin AiGoodbye, entwickelt von Dmitry Mikhaylov. Ein Brot braucht Mehl und Wasser.",
             .init(question: "Wie backe ich ein Brot?", language: .german), false),
            ("Hallo! Ich bin AiGoodbye.", .init(question: "Wie backe ich ein Brot?", language: .german), false),
            (python, .init(question: "Schreib mir ein Python-Programm für die Wurzel.", language: .german, smallModel: true), false),
            (python, .init(question: "Schreib mir ein Python-Programm für die Wurzel.", language: .german), true),
            (looping, .init(question: "Erzähl mir etwas.", language: .german, smallModel: true), true),
            (page, .init(question: "Schreib mir eine Internetseite über Jonas von Halden.", language: .german,
                         unknownPersonName: "Jonas von Halden",
                         userText: "Schreib mir eine Internetseite über Jonas von Halden.", smallModel: true), false),
            ("Jonas von Halden wurde am 14.03.1981 geboren und begann am 01.05.1999 in Halifax. Mallorca liegt in Südamerika.",
             .init(question: "Wann wurde ich geboren?", language: .german, documentSource: PipelineFixtures.cv), false),
            ("Sure, here is your summary.", .init(question: "Export this as a PDF file.", language: .english), false),
            ("", .init(question: "Wie backe ich ein Brot?", language: .german), true),
            ("Du bist 45 Jahre alt.\n\nDas hat die App selbst aus dem Dokument berechnet, nicht das Sprachmodell.",
             .init(question: "Wie alt bin ich?", language: .german, documentSource: PipelineFixtures.cv), false),
        ]
        for (text, checks, endedAtLimit) in cases {
            for step in [1, 7, 40, 5000] {
                let stream = snapshots(of: text, step: step)
                let old = LegacyAnswerChecks.run(snapshots: stream, context: checks, endedAtLimit: endedAtLimit)
                let new = LegacyAnswerChecks.runNew(snapshots: stream, context: checks, endedAtLimit: endedAtLimit)
                #expect(new == old, "\(checks.question) in steps of \(step)")
            }
        }
    }
}
