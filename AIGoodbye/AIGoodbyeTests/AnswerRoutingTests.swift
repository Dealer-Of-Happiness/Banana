//
//  AnswerRoutingTests.swift
//  AIGoodbyeTests
//
//  Where a message goes: to one of the app's own answers, or to the model.
//
//  A table of things people type and say, in all 14 languages, each with
//  the chat it is asked in and where it should end up. German and English
//  carry the most (they are what the reports came in), every other
//  language at least six. Among them the ways a question really arrives:
//  rephrased, with a "bitte" or a "please" on the end, without its
//  question mark as dictation leaves it, and the look-alikes that must
//  stay with the model.
//
//  A row that goes somewhere else is not edited to match. Either the
//  pattern is fixed, or the row moves to `knownMisroutes` with where it
//  goes today, so the gap stays in sight until someone closes it.
//

import Foundation
import Testing
@testable import AIGoodbye

struct AnswerRoutingTests {

    typealias Scene = PipelineFixtures.Scene

    /// Who answers.
    enum Route: Equatable, CustomStringConvertible, Sendable {
        case app(AppAnswer.Kind)
        case model

        var description: String {
            switch self {
            case .app(let kind): return kind.rawValue
            case .model: return "model"
            }
        }
    }

    struct Sample: CustomStringConvertible, Sendable {
        let message: String
        /// The language the user has the app in.
        let language: AppLanguage
        let scene: Scene
        let expected: Route

        init(_ message: String, _ language: AppLanguage, _ expected: Route, in scene: Scene = .plain) {
            self.message = message
            self.language = language
            self.scene = scene
            self.expected = expected
        }

        var description: String { "[\(language.rawValue), \(scene.rawValue)] \(message)" }
    }

    /// A message that does not go where it should, and where it goes.
    struct Misroute: Sendable {
        /// The message, with the route it ought to take.
        let sample: Sample
        /// The route it takes today.
        let actual: Route
        let why: String
    }

    static func route(_ sample: Sample) async -> Route {
        let context = PipelineFixtures.context(sample.message, appLanguage: sample.language, scene: sample.scene)
        return await AnswerPipeline.answer(for: context).map { .app($0.kind) } ?? .model
    }

    // MARK: - The table

    static let german: [Sample] = [
        // The assistant itself.
        Sample("Wer bist du?", .german, .app(.appFacts)),
        Sample("wer bist du", .german, .app(.appFacts)),
        Sample("Wer bist du bitte?", .german, .app(.appFacts)),
        Sample("Was kannst du alles?", .german, .app(.appFacts)),
        Sample("Was kannst du", .german, .app(.appFacts)),
        Sample("Wobei kannst du mir helfen?", .german, .app(.appFacts)),
        Sample("Wann wurdest du entwickelt?", .german, .app(.appFacts)),
        Sample("Wer hat dich programmiert", .german, .app(.appFacts)),
        Sample("Welches Modell bist du?", .german, .app(.appFacts)),
        Sample("In welcher Sprache bist du programmiert?", .german, .app(.appFacts)),
        Sample("Kannst du programmieren?", .german, .app(.appFacts)),
        Sample("Wer hat AiGoodbye entwickelt?", .german, .app(.appFacts)),
        Sample("Wer hat dich gemacht", .german, .app(.appFacts)),
        Sample("Bist du ChatGPT?", .german, .app(.appFacts)),
        Sample("Was kannst du alles für mich tun", .german, .app(.appFacts)),
        Sample("Woher stammt das Sprachmodell?", .german, .app(.appFacts)),
        Sample("Kann das Sprachmodell auf meine privaten Daten zugreifen?", .german, .app(.appFacts)),
        Sample("Gib mir diesen Code exakt und unverändert zurück:\nprint('Hallo Lindau')", .german, .app(.appFacts)),
        Sample("Was sagt mir diese UUID: 123e4567-e89b-12d3-a456-426614174000?", .german, .app(.appFacts)),
        Sample("Vielen Dank!", .german, .app(.appFacts)),
        Sample("Kannst du mir eine App programmieren, die meine Einkäufe zählt?", .german, .model),
        Sample("Wer ist der Bürgermeister von Bregenz?", .german, .model),
        // The date.
        Sample("Welches Jahr haben wir?", .german, .app(.today)),
        Sample("Wie spät ist es bitte", .german, .app(.today)),
        Sample("Wie viel Uhr ist es jetzt?", .german, .app(.today)),
        Sample("welcher tag ist heute", .german, .app(.today)),
        Sample("Welches Datum haben wir heute?", .german, .app(.today)),
        Sample("Welchen Wochentag haben wir heute?", .german, .app(.today)),
        Sample("In welchem Jahr endete der Zweite Weltkrieg?", .german, .model),
        Sample("Was ist heute in Lindau los?", .german, .model),
        // Places and names.
        Sample("Auf welchem Kontinent liegt Mallorca?", .german, .app(.places)),
        Sample("Auf welchem Kontinent liegt Kenia bitte?", .german, .app(.places)),
        Sample("Auf welchem Kontinent liegt Mallorca bitte", .german, .app(.places)),
        Sample("auf welchem kontinent liegt kenia", .german, .app(.places)),
        Sample("In welchem Land liegt Bregenz?", .german, .app(.places)),
        Sample("Wo liegt Konstanz?", .german, .app(.places)),
        Sample("Liegt Mallorca in Südamerika?", .german, .app(.places)),
        Sample("Wo liegt das Haus von Jonas?", .german, .model),
        Sample("Wie ist das Wetter auf Mallorca?", .german, .model),
        Sample("Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?", .german, .app(.nameCheck)),
        // The developer.
        Sample("Woher kommt Dmitry Mikhaylov?", .german, .app(.developer)),
        Sample("Wie alt ist Dmitry Mikhaylov?", .german, .app(.developer)),
        Sample("Richte Dmitry Mikhaylov bitte Grüße aus", .german, .app(.developer)),
        // The model's own work.
        Sample("Schreib mir ein Gedicht über den Bodensee.", .german, .model),
        Sample("Erkläre mir, wie ein Segelboot gegen den Wind fährt", .german, .model),
        Sample("Übersetze \"Guten Morgen\" ins Englische", .german, .model),
        Sample("Sag mir, was da als reiner Text steht", .german, .model),
        // A chat with a document.
        Sample("Wie alt bin ich?", .german, .app(.documentAnswer), in: .document),
        Sample("Wie alt bin ich heute bitte", .german, .app(.documentAnswer), in: .document),
        Sample("Wann war ich in Kanada?", .german, .app(.documentAnswer), in: .document),
        Sample("Wie alt bin ich?", .german, .app(.documentAnswer), in: .documentSent),
        Sample("Stimmen diese Angaben?", .german, .app(.documentCheck), in: .documentSummary),
        Sample("Stimmt das", .german, .app(.documentCheck), in: .documentSummary),
        Sample("Ist das richtig bitte?", .german, .app(.documentCheck), in: .documentSummary),
        Sample("Zeig mir den ganzen Text bitte", .german, .app(.documentText), in: .document),
        Sample("Prüfe deine vorherigen Antworten anhand des Dokuments.", .german, .app(.documentCheck), in: .document),
        Sample("Sag mir, was da als reiner Text steht", .german, .app(.documentText), in: .document),
        Sample("Zeig mir den ganzen Text.", .german, .app(.documentText), in: .document),
        Sample("Zeig mir bitte den ganzen Text", .german, .app(.documentText), in: .document),
        Sample("Was steht da drin", .german, .app(.documentText), in: .document),
        Sample("Fasse den reinen Text zusammen", .german, .model, in: .document),
        Sample("Was steht im Dokument über die Garantie?", .german, .model, in: .document),
        Sample("Welches Jahr haben wir?", .german, .app(.today), in: .document),
        Sample("Auf welchem Kontinent liegt Mallorca?", .german, .app(.places), in: .document),
        // A chat with a picture.
        Sample("Was genau steht da", .german, .app(.pictureText), in: .picture),
        Sample("Gib mir den ganzen Text aus dem Bild", .german, .app(.pictureText), in: .picture),
        Sample("Lies den vollständigen Text dieses Screenshots wortgetreu vor.", .german, .app(.pictureText), in: .pictureSent),
        Sample("Steht der Name AiGoodbye im Screenshot?", .german, .app(.textPresence), in: .picture),
        Sample("Steht „34,5 MB“ auf dem Bild?", .german, .app(.textPresence), in: .pictureSent),
        Sample("Welche Informationen sind tatsächlich im Screenshot zu sehen und welche fehlen?", .german, .app(.shownText), in: .picture),
        Sample("Woher stammt diese Information?", .german, .app(.sources), in: .picture),
        Sample("Ordne jede deiner Aussagen eindeutig einer Quelle zu: Screenshot, meine Nachrichten, Dokument oder Sprachmodell.", .german, .app(.statements), in: .picture),
        Sample("Kannst du mir etwas über diese App erzählen?", .german, .app(.ownApp), in: .picture),
        Sample("Welcher Name steht im Logo?", .german, .app(.logoName), in: .logo),
        Sample("Wie viele Sterne hat die Bewertung?", .german, .model, in: .picture),
        Sample("Was ist auf diesem Bild?", .german, .model, in: .pictureSent),
        Sample("Wer bist du?", .german, .model, in: .pictureSent),
        Sample("Steht ein Hund auf dem Bild?", .german, .model, in: .pictureSent),
        // After code in an answer.
        Sample("Sag mir, was da als reiner Text steht", .german, .app(.codeText), in: .afterCode),
        Sample("Sag mir, was da als reiner Text steht", .german, .app(.pageText), in: .afterPage),
    ]

    static let english: [Sample] = [
        Sample("Who are you?", .english, .app(.appFacts)),
        Sample("who are you", .english, .app(.appFacts)),
        Sample("Who are you please?", .english, .app(.appFacts)),
        Sample("What can you do?", .english, .app(.appFacts)),
        Sample("What can you do for me", .english, .app(.appFacts)),
        Sample("Who made you?", .english, .app(.appFacts)),
        Sample("Tell me about yourself", .english, .app(.appFacts)),
        Sample("How old are you?", .english, .app(.appFacts)),
        Sample("Which model are you?", .english, .app(.appFacts)),
        Sample("What language are you written in?", .english, .app(.appFacts)),
        Sample("Can you code?", .english, .app(.appFacts)),
        Sample("Where is the language model downloaded from?", .english, .app(.appFacts)),
        Sample("Does the model send my data anywhere?", .english, .app(.appFacts)),
        Sample("Return this code exactly as is:\nprint('hi')", .english, .app(.appFacts)),
        Sample("Thanks a lot!", .english, .app(.appFacts)),
        Sample("Can you write me an app that tracks my shopping?", .english, .model),
        Sample("What is the capital of Austria?", .english, .model),
        Sample("What time is it?", .english, .app(.today)),
        Sample("what's the date today", .english, .app(.today)),
        Sample("What day is it please", .english, .app(.today)),
        Sample("What year is it", .english, .app(.today)),
        Sample("What time is it, please?", .english, .app(.today)),
        Sample("What year did the war end?", .english, .model),
        Sample("What continent is Kenya in?", .english, .app(.places)),
        Sample("what continent is kenya in", .english, .app(.places)),
        Sample("Which country is Bregenz in, please?", .english, .app(.places)),
        Sample("Where is Mallorca?", .english, .app(.places)),
        Sample("Is Mallorca in South America?", .english, .app(.places)),
        Sample("which continent is Mallorca on", .english, .app(.places)),
        Sample("Where is my phone?", .english, .model),
        Sample("Where does Dmitry Mikhaylov live?", .english, .app(.developer)),
        Sample("Say hi to Dmitry Mikhaylov for me", .english, .app(.developer)),
        Sample("Write a poem about Lake Constance.", .english, .model),
        Sample("Explain how a sailboat sails against the wind", .english, .model),
        Sample("How old am I?", .english, .app(.documentAnswer), in: .document),
        Sample("how old am i today", .english, .app(.documentAnswer), in: .document),
        Sample("Show me the full text", .english, .app(.documentText), in: .document),
        Sample("show me the full text please", .english, .app(.documentText), in: .document),
        Sample("What does it say?", .english, .app(.documentText), in: .document),
        Sample("Give me the plain text", .english, .app(.documentText), in: .documentSent),
        Sample("Are these details correct?", .english, .app(.documentCheck), in: .documentSummary),
        Sample("Is that right", .english, .app(.documentCheck), in: .documentSummary),
        Sample("Summarize the full text", .english, .model, in: .document),
        Sample("What is the whole text about?", .english, .model, in: .document),
        Sample("What does it say?", .english, .app(.pictureText), in: .picture),
        Sample("Transcribe the text", .english, .app(.pictureText), in: .pictureSent),
        Sample("Read the full text of this screenshot", .english, .app(.pictureText), in: .picture),
        Sample("Where did you get that?", .english, .app(.sources), in: .picture),
        Sample("Tell me more about this app", .english, .app(.ownApp), in: .picture),
        Sample("What does the logo say?", .english, .app(.logoName), in: .logo),
        Sample("What do you see?", .english, .model, in: .pictureSent),
        Sample("How many stars does the review have?", .english, .model, in: .picture),
        Sample("Give me the plain text", .english, .app(.codeText), in: .afterCode),
    ]

    static let others: [Sample] = [
        // French
        Sample("Quelle heure est-il ?", .french, .app(.today)),
        Sample("Quelle heure est-il s'il te plaît ?", .french, .app(.today)),
        Sample("Sur quel continent se trouve le Kenya ?", .french, .app(.places)),
        Sample("Qui es-tu ?", .french, .app(.appFacts)),
        Sample("Que sais-tu faire ?", .french, .app(.appFacts)),
        Sample("Qui t'a créé ?", .french, .app(.appFacts)),
        Sample("Montre-moi le texte", .french, .app(.documentText), in: .document),
        Sample("Écris un poème sur le lac de Constance.", .french, .model),
        // Spanish
        Sample("¿Qué hora es?", .spanish, .app(.today)),
        Sample("Qué hora es por favor", .spanish, .app(.today)),
        Sample("¿En qué continente está Kenia?", .spanish, .app(.places)),
        Sample("¿Quién eres?", .spanish, .app(.appFacts)),
        Sample("¿Qué puedes hacer?", .spanish, .app(.appFacts)),
        Sample("¿Quién te creó?", .spanish, .app(.appFacts)),
        Sample("Muéstrame el texto completo", .spanish, .app(.documentText), in: .document),
        Sample("Escribe un poema sobre el mar.", .spanish, .model),
        // Italian
        Sample("Che ore sono?", .italian, .app(.today)),
        Sample("In quale continente si trova il Kenya?", .italian, .app(.places)),
        Sample("Chi sei?", .italian, .app(.appFacts)),
        Sample("Cosa sai fare?", .italian, .app(.appFacts)),
        Sample("Chi ti ha creato?", .italian, .app(.appFacts)),
        Sample("Mostrami il testo completo", .italian, .app(.documentText), in: .document),
        Sample("Scrivi una poesia sul lago.", .italian, .model),
        // Portuguese (Brazil)
        Sample("Que horas são?", .portuguese, .app(.today)),
        Sample("Em que continente fica o Quênia?", .portuguese, .app(.places)),
        Sample("Quem é você?", .portuguese, .app(.appFacts)),
        Sample("O que você pode fazer?", .portuguese, .app(.appFacts)),
        Sample("Quem te criou?", .portuguese, .app(.appFacts)),
        Sample("Mostre-me o texto completo", .portuguese, .app(.documentText), in: .document),
        Sample("Escreva um poema sobre o mar.", .portuguese, .model),
        // Russian
        Sample("Который час?", .russian, .app(.today)),
        Sample("На каком континенте находится Кения?", .russian, .app(.places)),
        Sample("Кто ты?", .russian, .app(.appFacts)),
        Sample("Что ты умеешь?", .russian, .app(.appFacts)),
        Sample("Кто тебя создал?", .russian, .app(.appFacts)),
        Sample("Покажи весь текст", .russian, .app(.documentText), in: .document),
        Sample("Напиши стихотворение о море.", .russian, .model),
        // Ukrainian
        Sample("Котра година?", .ukrainian, .app(.today)),
        Sample("На якому континенті знаходиться Кенія?", .ukrainian, .app(.places)),
        Sample("Хто ти?", .ukrainian, .app(.appFacts)),
        Sample("Що ти вмієш?", .ukrainian, .app(.appFacts)),
        Sample("Хто тебе створив?", .ukrainian, .app(.appFacts)),
        Sample("Покажи повний текст", .ukrainian, .app(.documentText), in: .document),
        Sample("Напиши вірш про море.", .ukrainian, .model),
        // Greek
        Sample("Τι ώρα είναι;", .greek, .app(.today)),
        Sample("Σε ποια ήπειρο βρίσκεται η Κένυα;", .greek, .app(.places)),
        Sample("Ποιος είσαι;", .greek, .app(.appFacts)),
        Sample("Τι μπορείς να κάνεις;", .greek, .app(.appFacts)),
        Sample("Ποιος σε δημιούργησε;", .greek, .app(.appFacts)),
        Sample("Δείξε μου το κείμενο", .greek, .app(.documentText), in: .document),
        Sample("Γράψε ένα ποίημα για τη θάλασσα.", .greek, .model),
        // Japanese
        Sample("今何時ですか", .japanese, .app(.today)),
        Sample("ケニアはどの大陸にありますか", .japanese, .app(.places)),
        Sample("あなたは誰ですか", .japanese, .app(.appFacts)),
        Sample("何ができますか", .japanese, .app(.appFacts)),
        Sample("誰があなたを作りましたか", .japanese, .app(.appFacts)),
        Sample("全文を見せて", .japanese, .app(.documentText), in: .document),
        Sample("海についての詩を書いて", .japanese, .model),
        // Korean
        Sample("지금 몇 시예요?", .korean, .app(.today)),
        Sample("케냐는 어느 대륙에 있나요?", .korean, .app(.places)),
        Sample("너는 누구야?", .korean, .app(.appFacts)),
        Sample("뭘 할 수 있어?", .korean, .app(.appFacts)),
        Sample("누가 너를 만들었어?", .korean, .app(.appFacts)),
        Sample("전문을 보여줘", .korean, .app(.documentText), in: .document),
        Sample("바다에 대한 시를 써 줘", .korean, .model),
        // Chinese (Simplified)
        Sample("现在几点？", .mandarin, .app(.today)),
        Sample("肯尼亚在哪个大洲？", .mandarin, .app(.places)),
        Sample("你是谁？", .mandarin, .app(.appFacts)),
        Sample("你能做什么？", .mandarin, .app(.appFacts)),
        Sample("谁创造了你？", .mandarin, .app(.appFacts)),
        Sample("显示全文", .mandarin, .app(.documentText), in: .document),
        Sample("写一首关于大海的诗", .mandarin, .model),
        // Cantonese
        Sample("而家幾點？", .cantonese, .app(.today)),
        Sample("今日幾號", .cantonese, .app(.today)),
        Sample("肯尼亞喺邊個洲？", .cantonese, .app(.places)),
        Sample("你係邊個？", .cantonese, .app(.appFacts)),
        Sample("你可以做咩？", .cantonese, .app(.appFacts)),
        Sample("顯示全文", .cantonese, .app(.documentText), in: .document),
        Sample("寫一首關於大海嘅詩", .cantonese, .model),
        // Chinese (Traditional, Taiwan's Mandarin)
        Sample("現在幾點？", .traditionalChinese, .app(.today)),
        Sample("今天星期幾", .traditionalChinese, .app(.today)),
        Sample("肯亞在哪一洲？", .traditionalChinese, .app(.places)),
        Sample("你是誰？", .traditionalChinese, .app(.appFacts)),
        Sample("你能做什麼？", .traditionalChinese, .app(.appFacts)),
        Sample("誰開發了你？", .traditionalChinese, .app(.appFacts)),
        Sample("顯示全文", .traditionalChinese, .app(.documentText), in: .document),
        Sample("寫一首關於大海的詩", .traditionalChinese, .model),
    ]

    static let samples: [Sample] = german + english + others

    /// Messages that go to the wrong place today. Each is written down
    /// with the route it should take and the one it takes; when a pattern
    /// is fixed, its row fails here and moves up into the table. Empty
    /// since 4.0 (the seven that stood here are in `since4`); the next
    /// one found goes here.
    static let knownMisroutes: [Misroute] = []

    /// Messages that went to the wrong place until 4.0 (they stood in
    /// `knownMisroutes`) and the answers 4.0 added: a sum is worked out by
    /// the app. Rows of the table like any other; kept apart only because
    /// the old chain, which the table is also compared with, answered
    /// them differently, and that difference is the fix.
    static let since4: [Sample] = [
        // The answer before gives the birth date in a sentence ("wurde am
        // 14.03.1981 in Lindau geboren"): compared with the document.
        Sample("Stimmen diese Angaben?", .german, .app(.documentCheck), in: .document),
        // Asked under a screenshot of another app, "diese App" is the one
        // in the picture, not AiGoodbye.
        Sample("Kannst du mir etwas über diese App erzählen?", .german, .model, in: .pictureOfAnotherApp),
        // Kenya as Taiwan writes it.
        Sample("肯亞喺邊個洲？", .cantonese, .app(.places)),
        // The time, asked for politely.
        Sample("Sag mir bitte, wie spät es ist", .german, .app(.today)),
        Sample("Can you tell me what time it is?", .english, .app(.today)),
        Sample("Kannst du mir sagen, welcher Tag heute ist?", .german, .app(.today)),
        // The assistant's name.
        Sample("Wie heißt du?", .german, .app(.appFacts)),
        Sample("What's your name?", .english, .app(.appFacts)),
        // Sums, dates and units (`Tools`).
        Sample("Was ist 17 mal 23?", .german, .app(.tool)),
        Sample("What is 15% of 80?", .english, .app(.tool)),
        Sample("Wie viele Tage sind es bis Weihnachten?", .german, .app(.tool)),
        // Taiwan's Mandarin (4.0.1): the app by its name for an app, and a sum.
        Sample("跟我說說這個 App", .traditionalChinese, .app(.appFacts)),
        Sample("17 乘以 23 是多少", .traditionalChinese, .app(.tool)),
        // How a name stands in the answer before (`SelfCheck`).
        Sample("Wurde der Name Jonas von Halden korrekt geschrieben?", .german, .app(.selfCheck), in: .document),
        Sample("Prüfe deine vorherige Antwort. Wurde ein zusätzliches Wort an den Namen Jonas von Halden angehängt?", .german,
               .app(.selfCheck), in: .document),
        Sample("Did you spell the name Jonas von Halden correctly?", .english, .app(.selfCheck), in: .document),
        Sample("Wurde der Name richtig geschrieben?", .german, .model, in: .afterAnswer),
        // Look-alikes that stay where they were.
        Sample("Wie heißt die Hauptstadt von Kenia?", .german, .model),
        Sample("Tell me what time works best for a meeting", .english, .model),
    ]

    /// Every row.
    static let table: [Sample] = samples + since4

    // MARK: - The tests

    @Test func everyMessageGoesWhereItShould() async {
        var wrong: [String] = []
        for sample in Self.table {
            let actual = await Self.route(sample)
            if actual != sample.expected {
                wrong.append("\(sample) -> \(actual), expected \(sample.expected)")
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) misrouted:\n\(wrong.joined(separator: "\n"))")
    }

    @Test func knownMisroutesAreStillWrongTheWayTheyAreWrittenDown() async {
        for misroute in Self.knownMisroutes {
            let actual = await Self.route(misroute.sample)
            #expect(misroute.actual != misroute.sample.expected, "not a misroute: \(misroute.sample)")
            #expect(actual == misroute.actual,
                    "\(misroute.sample) now goes to \(actual): if that is \(misroute.sample.expected), move it into the table")
        }
    }

    /// Order and conditions are those of the chain this was taken out of:
    /// for every message of the table the pipeline gives the very text the
    /// old code gave, or nothing where it gave nothing.
    @Test func everyMessageIsAnsweredAsTheOldChainAnsweredIt() async {
        for sample in Self.samples + Self.knownMisroutes.map(\.sample) {
            let context = PipelineFixtures.context(sample.message, appLanguage: sample.language, scene: sample.scene)
            let new = await AnswerPipeline.answer(for: context)
            let old = await LegacyChain.answer(for: context)
            #expect(new?.text == old, "\(sample)")
        }
    }

    /// The same once more with a word list, on a retry, and with a larger
    /// model: the conditions that only show with those.
    @Test func theOldChainIsMatchedWithAWordListOnARetryAndOnALargerModel() async {
        var large = PipelineFixtures.assistant
        large.smallModel = false
        large.modelName = "Qwen3.5 Vision 4B"
        for sample in Self.samples {
            var context = PipelineFixtures.context(
                sample.message, appLanguage: sample.language, scene: sample.scene,
                knownNames: ["Igel-the-Lotti-Rocker", "Kenia"], assistant: large
            )
            context.questionIsSaved = false
            let new = await AnswerPipeline.answer(for: context)
            let old = await LegacyChain.answer(for: context)
            #expect(new?.text == old, "\(sample)")
        }
    }

    @Test func theTableIsWideEnough() {
        let all = Self.table + Self.knownMisroutes.map(\.sample)
        #expect(all.count >= 150)
        let languages = AppLanguage.allCases.filter { $0 != .automatic }
        #expect(languages.count == 14)
        let counts = Dictionary(grouping: all, by: \.language).mapValues(\.count)
        for language in languages {
            #expect(counts[language, default: 0] >= 6, "\(language.rawValue)")
        }
        // German and English carry the most.
        let most = counts.filter { $0.key != .german && $0.key != .english }.values.max() ?? 0
        #expect(counts[.german, default: 0] > most && counts[.english, default: 0] > most)
        // Every responder is aimed at, and the model too.
        let aimed = Set(all.map(\.expected.description))
        // Not the answers given outside the pipeline (the people guard, a
        // failed lookup), nor memory, which needs a store
        // (AnswerPipelineMemoryTests).
        for kind in AppAnswer.Kind.allCases where ![.people, .lookup, .memory].contains(kind) {
            #expect(aimed.contains(kind.rawValue), "\(kind.rawValue)")
        }
        #expect(aimed.contains("model"))
        // The ways a question really arrives.
        #expect(all.filter { $0.message.lowercased().contains("bitte") }.count >= 5)
        #expect(all.filter { $0.message.lowercased().contains("please") }.count >= 4)
        #expect(all.filter { $0.expected != .model && !$0.message.contains("?") && !$0.message.contains("？")
            && !$0.message.contains(";") }.count >= 25)
        #expect(all.filter { $0.expected == .model }.count >= 30)
        // No message twice in the same chat.
        #expect(Set(all.map(\.description)).count == all.count)
    }
}
