//
//  DocumentCheckTests.swift
//  AIGoodbyeTests
//
//  "Stimmen diese Angaben?" after a summary of a document: the app's own
//  check of that summary (`DocumentCheck`). Names, places and dates are
//  made up.
//

import Testing
import Foundation
@testable import AIGoodbye

struct DocumentCheckTests {

    /// As `PDFText` gives a table CV: each period beside its entry.
    let cv = """
    [Page 1]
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
    Harbor Point Middle School, Portland, U.S.A.\t1993 - 1994
    Paralleler Besuch der German Saturday School of Oregon,
    Beaverton. U.S.A
    Pine Ridge Middle School, Eugene, U.S.A\t1992 - 1993
    Grundschule am Hafen, Lindau\t1988 - 1992
    Lindau, im Oktober 2026
    Seit 2020 lebe ich wieder am Bodensee und arbeite als selbständiger Koch.
    """

    /// A chat about that CV, exported as a PDF and attached again: the
    /// app's own answers (some lines wrapped as on the page, some listed
    /// twice), the questions, and a model answer that is wrong.
    let transcript = """
    [Page 1]
    Fragen zum Lebenslauf
    Du
    [lebenslauf.pdf] Wie alt bin ich heute?
    AiGoodbye
    Im Dokument steht als Geburtsdatum der 14. März 1981. Heute ist der 9. Dezember
    2026, das sind 45 Jahre.
    Das hat die App selbst aus dem Dokument berechnet, nicht das Sprachmodell.
    Du
    Wie alt war ich am 1. Januar 2020?
    AiGoodbye
    Im Dokument steht als Geburtsdatum der 14. März 1981. Am 1. Januar 2020: 38 Jahre.
    Das hat die App selbst aus dem Dokument berechnet, nicht das
    Sprachmodell.
    Du
    In welchem Jahr war ich in den U.S.A.?
    AiGoodbye
    Im Dokument steht zu „U.S.A.“:
    • 1993 - 1994: Harbor Point Middle School, Portland, U.S.A. Paralleler Besuch der German
    Saturday School of Oregon, Beaverton. U.S.A (unter „Schul- / Hochschulbildung“)
    • 1992 - 1993: Pine Ridge Middle School, Eugene, U.S.A (unter „Schul- / Hochschulbildung“)
    Diese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell.
    Du
    Wann war ich in Kanada?
    AiGoodbye
    Im Dokument steht zu „Kanada“:
    • 01/99 - 07/99: Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada (unter „Praktika“)
    Diese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell.
    Du
    Und wo noch?
    AiGoodbye
    • 1993 - 1994: Harbor Point Middle School, Portland, U.S.A. Paralleler Besuch der German
    Saturday School of Oregon, Beaverton. U.S.A (unter „Schul- / Hochschulbildung“)
    Diese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell.
    Du
    Was weißt du noch?
    AiGoodbye
    Jonas war von 1980 bis 1990 in Kanada und studierte dort.
    """

    /// A summary as the smallest model wrote one, with its mistakes: the
    /// birth date's mark on another date, studies for an internship, a
    /// period that leaves out later entries, a continent.
    let summary = """
    Zusammenfassung des Dokuments:
    • Geburtsdatum: 14. März 1981 (im Dokument).
    • Heute (10. Dezember 2026): 45 Jahre.
    • 1. Januar 2020 (laut Dokument das Geburtsdatum): 38 Jahre.
    • Harbor Point Middle School: Portland, U.S.A. (1993\u{2013}1994).
    Er studierte in Kanada (Halifax) und hat ein Praktikum dort absolviert.
    Die Lebenslauf-Informationen beziehen sich ausschließlich auf den Zeitraum von 1992 bis 1994.
    • Kontinent: Südamerika (Halifax).
    """

    let berlin = TimeZone(identifier: "Europe/Berlin")!

    var today: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9))!
    }

    let intro = "Ich habe die Angaben aus der letzten Antwort mit dem Dokument verglichen:"
    let unchecked = "Andere Aussagen kann die App nicht selbst prüfen."
    let footer = "\n\nDiesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell."

    /// Stands in for the caller's general-knowledge check.
    static func continents(_ sentence: String) -> String? {
        sentence.contains("Südamerika") && sentence.contains("Halifax")
            ? "Halifax liegt in Nordamerika, nicht in Südamerika." : nil
    }

    func check(_ answer: String, _ question: String = "Stimmen diese Angaben?", source: String? = nil,
               language: AppLanguage = .german, factCheck: (String) -> String? = { _ in nil }) -> String? {
        DocumentCheck.answer(for: question, previousAnswer: answer, source: source ?? cv, language: language,
                             today: today, timeZone: berlin, factCheck: factCheck)
    }

    func bullets(_ lines: [String]) -> String {
        ([intro] + lines).joined(separator: "\n") + footer
    }

    @Test func aSummaryOfTheCVIsCheckedAgainstIt() {
        #expect(check(summary) == bullets([
            "• Stimmt: Geburtsdatum 14. März 1981, so steht es im Dokument.",
            "• Stimmt: 45 Jahre am 10. Dezember 2026 (Geburtsdatum laut Dokument: 14. März 1981).",
            "• Stimmt nicht: Geburtsdatum 1. Januar 2020. Im Dokument steht der 14. März 1981.",
            "• Stimmt: 38 Jahre am 1. Januar 2020 (Geburtsdatum laut Dokument: 14. März 1981).",
            "• Stimmt: Harbor Point Middle School, Portland, U.S.A., 1993\u{2013}1994: steht so im Dokument.",
            "• Stimmt nicht: „Er studierte in Kanada (Halifax)“. Ein Studium steht dazu nicht im Dokument, nur: 01/99 - 07/99: Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada (unter „Praktika“).",
            "• Stimmt nicht: „Die Lebenslauf-Informationen beziehen sich ausschließlich auf den Zeitraum von 1992 bis 1994“. Im Dokument stehen auch: 02/01 - 05/04: Bäckerei Sonnenhof GmbH, Weil am Rhein; 10/10 - 03/15: Café am Markt, Ravensburg; 01/99 - 07/99: Praktikum als Röstmeister.",
            unchecked,
        ]))
    }

    @Test func anExportedChatIsTheDocument() {
        let facts = DocumentCheck.facts(in: transcript, currentYear: 2026)
        // The app's own lines, each once and whole; not the questions, not
        // the model's answer.
        #expect(facts.components(separatedBy: "Harbor Point Middle School").count == 2)
        #expect(facts.contains("German Saturday School of Oregon, Beaverton. U.S.A (unter „Schul- / Hochschulbildung“)"))
        #expect(!facts.contains("Wie alt") && !facts.contains("1980 bis 1990") && !facts.contains("Sprachmodell"))
        // Its age answers put another date right after the birth date.
        #expect(DocumentCheck.birth(in: facts, timeZone: berlin)?.key == DocumentFacts.DateKey(day: 14, month: 3, year: 1981))
        #expect(check(summary, source: transcript, factCheck: Self.continents) == bullets([
            "• Stimmt: Geburtsdatum 14. März 1981, so steht es im Dokument.",
            "• Stimmt: 45 Jahre am 10. Dezember 2026 (Geburtsdatum laut Dokument: 14. März 1981).",
            "• Stimmt nicht: Geburtsdatum 1. Januar 2020. Im Dokument steht der 14. März 1981.",
            "• Stimmt: 38 Jahre am 1. Januar 2020 (Geburtsdatum laut Dokument: 14. März 1981).",
            "• Stimmt: Harbor Point Middle School, Portland, U.S.A., 1993\u{2013}1994: steht so im Dokument.",
            "• Stimmt nicht: „Er studierte in Kanada (Halifax)“. Ein Studium steht dazu nicht im Dokument, nur: 01/99 - 07/99: Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada (unter „Praktika“).",
            "• Stimmt nicht: „Die Lebenslauf-Informationen beziehen sich ausschließlich auf den Zeitraum von 1992 bis 1994“. Im Dokument stehen auch: 01/99 - 07/99: Praktikum als Röstmeister.",
            "• Stimmt nicht: Halifax liegt in Nordamerika, nicht in Südamerika.",
        ]))
    }

    @Test func englishDetails() {
        let english = """
        Curriculum Vitae
        Personal details
        Name: Jonas von Halden
        Date of birth: 14/03/1981
        Work experience
        Sonnenhof Bakery, Weil am Rhein\t02/01 - 05/04
        Internships
        Roasting internship, Harbour Beans, Halifax, Canada\t01/99 - 07/99
        Education
        Harbor Point Middle School, Portland, U.S.A.\t1993 - 1994
        Pine Ridge Middle School, Eugene, U.S.A\t1992 - 1993
        """
        let answer = """
        Here is a summary:
        - Date of birth: March 14, 1981.
        - Today (December 10, 2026): 44 years old.
        - Harbor Point Middle School, Portland (1990-1991).
        - He studied in Canada.
        """
        #expect(check(answer, "Is that right?", source: english, language: .english) == """
        I compared the details in the last answer with the document:
        • Correct: date of birth March 14, 1981, as in the document.
        • Not correct: 44 years old on December 10, 2026. With the date of birth March 14, 1981 from the document, it is 45.
        • Not correct: Harbor Point Middle School, Portland, 1990 - 1991: the document gives 1993 - 1994.
        • Not correct: “He studied in Canada”. The document lists no studies there, only: 01/99 - 07/99: Roasting internship, Harbour Beans, Halifax, Canada (under “Internships”).

        The app did this comparison itself, not the language model.
        """)
        #expect(check("Aujourd'hui (10 décembre 2026) : 44 ans.", "Est-ce correct ?", language: .french)?
            .contains("• Inexact : 44 ans le 10 décembre 2026.") == true)
    }

    @Test func agesAreWorkedOutAgain() {
        #expect(check("Heute ist er 48 Jahre alt.", "Ist das richtig?") == bullets([
            "• Stimmt nicht: 48 Jahre am 10. Dezember 2026. Mit dem Geburtsdatum 14. März 1981 aus dem Dokument sind es 45 Jahre.",
        ]))
        #expect(check("Am 1. Januar 2020 war er 38 Jahre alt.", "Stimmt das so?") == bullets([
            "• Stimmt: 38 Jahre am 1. Januar 2020 (Geburtsdatum laut Dokument: 14. März 1981).",
        ]))
        // A year with the birthday in it has two ages.
        #expect(check("Im Jahr 1993 war er 16 Jahre alt.") == bullets([
            "• Stimmt nicht: 16 Jahre im Jahr 1993. Mit dem Geburtsdatum 14. März 1981 aus dem Dokument sind es 11 oder 12 Jahre.",
        ]))
        // Calling the right age wrong is what is wrong; the sentence
        // confirms no age.
        #expect(check("Das Alter von 45 Jahren ist mathematisch falsch.") == bullets([
            "• Stimmt nicht: „Das Alter von 45 Jahren ist mathematisch falsch“. Richtig ist: 45 Jahre am 10. Dezember 2026 (Geburtsdatum laut Dokument: 14. März 1981).",
        ]))
        // A length of time is no age, and "damals" names no day.
        #expect(check("Er hat 3 Jahre bei der Bäckerei Sonnenhof GmbH gearbeitet.") == nil)
        #expect(check("Damals war er 12 Jahre alt.") == nil)
    }

    @Test func studiesWhereTheDocumentHasAnInternship() {
        #expect(check("Er studierte in Kanada (Halifax) und hat ein Praktikum dort absolviert.") == bullets([
            "• Stimmt nicht: „Er studierte in Kanada (Halifax)“. Ein Studium steht dazu nicht im Dokument, nur: 01/99 - 07/99: Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada (unter „Praktika“).",
        ]))
        // Under schooling, and saying there was none: nothing to object to.
        #expect(check("Er studierte an der Pine Ridge Middle School in Eugene.") == nil)
        #expect(check("Er hat kein Studium in Kanada gemacht.") == nil)
    }

    @Test func onlyAPeriodWhenTheDocumentHasMore() {
        #expect(check("Die Angaben beziehen sich ausschließlich auf den Zeitraum von 1992 bis 1994.") == bullets([
            "• Stimmt nicht: „Die Angaben beziehen sich ausschließlich auf den Zeitraum von 1992 bis 1994“. Im Dokument stehen auch: 02/01 - 05/04: Bäckerei Sonnenhof GmbH, Weil am Rhein; 10/10 - 03/15: Café am Markt, Ravensburg; 01/99 - 07/99: Praktikum als Röstmeister.",
        ]))
        // Of what the sentence names, or of the whole document.
        #expect(check("Er war nur von 1992 bis 1994 in den U.S.A.") == bullets([
            "• Stimmt: „Er war nur von 1992 bis 1994 in den U.S.A.“. Das Dokument nennt keine Zeiträume außerhalb davon.",
        ]))
        #expect(check("Die Angaben umfassen nur die Jahre 1988 bis 2026.")?.contains("• Stimmt: „Die Angaben umfassen") == true)
    }

    @Test func periodsAreComparedWithTheEntries() {
        #expect(check("Von 1992 bis 1993 besuchte er die Pine Ridge Middle School und 1993 - 1994 die Harbor Point Middle School.") == bullets([
            "• Stimmt: Pine Ridge Middle School, 1992 bis 1993: steht so im Dokument.",
            "• Stimmt: Harbor Point Middle School, 1993 - 1994: steht so im Dokument.",
        ]))
        // Two schools there, one after the other.
        #expect(check("Er war von 1992 bis 1994 in den U.S.A.") == bullets([
            "• Stimmt: U.S.A., 1992 bis 1994: passt zum Dokument (1993 - 1994, 1992 - 1993).",
        ]))
        // The app's own mark in the answer is not what the answer says.
        #expect(check("Er war 1993 *(laut Dokument 01/99 - 07/99)* in Kanada.") == bullets([
            "• Stimmt nicht: Kanada, 1993: Im Dokument steht 01/99 - 07/99.",
        ]))
        #expect(check("Er war 2005 in Hamburg.") == bullets([
            "• Stimmt nicht: „Er war 2005 in Hamburg“. Für 2005 steht im Dokument kein Eintrag.",
        ]))
        #expect(check("Seit 2020 lebt er wieder am Bodensee.")?.contains("• Stimmt: Bodensee, Seit 2020: steht so im Dokument.") == true)
    }

    @Test func generalKnowledgeComesFromTheCaller() {
        var asked: [String] = []
        let checked = check("• Kontinent: Südamerika (Halifax).\nJonas kocht gern.", factCheck: { sentence in
            asked.append(sentence)
            return Self.continents(sentence)
        })
        #expect(asked == ["Kontinent: Südamerika (Halifax).", "Jonas kocht gern."])
        #expect(checked == bullets(["• Stimmt nicht: Halifax liegt in Nordamerika, nicht in Südamerika.", unchecked]))
        // Without it, a continent is nothing the app can check.
        #expect(check("• Kontinent: Südamerika (Halifax).") == nil)
    }

    @Test func asksToVerifyOnlyTheAnswerBefore() {
        for question in ["Stimmen diese Angaben?", "Ist das richtig?", "Stimmt das so?", "Überprüfe deine Antwort",
                         "Prüfe das bitte anhand des Dokuments.", "Danke. Stimmt das alles?",
                         "[lebenslauf.pdf] Stimmen diese Angaben?", "Are these details correct?", "Is that right?",
                         "Check your answer against the document.", "Ces informations sont-elles correctes ?",
                         "¿Es correcto?", "È giusto?", "Isso está certo?", "Это правильно?", "Це правильно?",
                         "Είναι σωστά αυτά;", "これは正しいですか？", "이 내용 맞아요?", "这些信息正确吗？", "啱唔啱？"] {
            #expect(DocumentCheck.asksToVerify(question), "\(question)")
        }
        // About the world, a new task, or a question of its own.
        for question in ["Stimmt es, dass Halifax in Kanada liegt?", "Schreib mir eine Geschichte", "Wie alt bin ich?",
                         "Was ist richtig?", "Fasse das zusammen.", "Ist das Wetter heute gut?", ""] {
            #expect(!DocumentCheck.asksToVerify(question), "\(question)")
        }
    }

    @Test func nothingToCheckLeavesItToTheModel() {
        #expect(check("Jonas kocht gern und ist ein freundlicher Mensch.") == nil)
        #expect(check("") == nil)
        // Not asked for a check, no document, or the app's own check again.
        #expect(check("Heute ist er 48 Jahre alt.", "Schreib mir eine Geschichte") == nil)
        #expect(check("Heute ist er 48 Jahre alt.", source: "") == nil)
        let own = check("Heute ist er 48 Jahre alt.")
        #expect(own != nil)
        #expect(check(own ?? "") == nil)
    }

    @Test func everyLanguageHasEveryPhrase() {
        for language in AppLanguage.allCases where language != .automatic {
            guard let phrases = DocumentCheck.phrases[language] else {
                Issue.record("\(language) has no phrases")
                continue
            }
            #expect(phrases.ageRight.contains("{age}") && phrases.ageRight.contains("{when}") && phrases.ageRight.contains("{birth}")
                    && phrases.ageWrong.contains("{claimed}") && phrases.ageWrong.contains("{age}")
                    && phrases.birthRight.contains("{claimed}") && phrases.birthWrong.contains("{date}")
                    && phrases.periodRight.contains("{subject}") && phrases.periodWithin.contains("{period}")
                    && phrases.periodWrong.contains("{period}") && phrases.notInDocument.contains("{dates}")
                    && phrases.studyWrong.contains("{entries}") && phrases.onlyRight.contains("{quote}")
                    && phrases.onlyWrong.contains("{entries}") && phrases.denied.contains("{fact}")
                    && phrases.onDay.contains("{date}") && phrases.inYear.contains("{year}") && phrases.either.contains("{b}"),
                    "\(language)")
            let all = [phrases.intro, phrases.right, phrases.wrong, phrases.unchecked, phrases.footer, phrases.ageWrong,
                       phrases.studyWrong, phrases.onlyWrong, phrases.denied].joined()
            #expect(!all.contains("\u{2013}") && !all.contains("\u{2014}"), "\(language)")
        }
    }
}
