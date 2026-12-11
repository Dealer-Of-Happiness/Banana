//
//  Report3612Tests.swift
//  AIGoodbyeTests
//
//  3.6.12's report: both schools asked at once, a task list taken for a
//  heading, short answers asked for, a check of a summary, and pictures
//  (their text, and where a name in an answer came from). Names, places
//  and dates are made up.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report3612Tests {

    let cv = """
    [Page 1]
    Lebenslauf
    Persönliche Daten
    Name: Jonas von Halden
    Geburtsdatum: 14.03.1981
    Praktika
    Praktikum im Seniorenheim Abendrot, Lindau\t08/98 - 12/98
    Alten- und Krankenpflege sowie Bürotätigkeiten
    Praktikum als Röstmeister - Harbour Beans, Halifax, Kanada\t01/99 - 07/99
    Röst- und Verkaufstätigkeiten sowie Auslieferungen von Bestellungen
    Schul- / Hochschulbildung
    Harbor Point Middle School, Portland, U.S.A.\t1993 - 1994
    Pine Ridge Middle School, Eugene, U.S.A\t1992 - 1993
    Grundschule am Hafen, Lindau\t1988 - 1992
    """

    let berlin = TimeZone(identifier: "Europe/Berlin")!

    var today: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 9))!
    }

    func answer(_ question: String, after earlier: [String] = []) -> String? {
        DocumentAnswers.answer(for: question, source: cv, previousQuestions: earlier.reversed(),
                               language: .german, today: today, timeZone: berlin)
    }

    @Test func aListOfTasksIsNoHeading() {
        let titles = DocumentFacts.headings(in: cv).map(\.title)
        #expect(titles == ["Lebenslauf", "Persönliche Daten", "Praktika", "Schul- / Hochschulbildung"])
        #expect(DocumentFacts.isDescription("alten- und krankenpflege sowie bürotätigkeiten"))
        for heading in ["ehrenamtliche tätigkeiten", "aus- und weiterbildung", "berufliche fort- und weiterbildung",
                        "berufserfahrung", "sprachkenntnisse"] {
            #expect(!DocumentFacts.isDescription(heading), "\(heading)")
        }
        // The internship in Canada stands under "Praktika".
        #expect(answer("Wann war ich in Kanada?")?.contains("(unter „Praktika“)") == true)
    }

    @Test func bothSchoolsAskedAtOnce() {
        let both = answer("Von wann bis wann war ich an der Harbor Point Middle School und an der Pine Ridge Middle School? Nenne die beiden Schulen mit den jeweiligen Zeiträumen.")
        #expect(both?.contains("• 1993 - 1994: Harbor Point Middle School") == true)
        #expect(both?.contains("• 1992 - 1993: Pine Ridge Middle School") == true)
        #expect(both?.contains("Grundschule") == false)
    }

    @Test func shortAnswersComeFirst() {
        #expect(answer("In welcher Stadt in Kanada habe ich mich laut Lebenslauf aufgehalten? Nenne nur den Stadtnamen.")?
            .hasPrefix("Halifax.\n\nIm Dokument steht zu „Kanada“:") == true)
        #expect(answer("In welchem Jahr war ich in den U.S.A.? Nenne mir nur die Jahreszahl.")?
            .hasPrefix("1992 - 1994.\n\n") == true)
        // Without "nur", no bare answer in front.
        #expect(answer("Wann war ich in den U.S.A.?")?.hasPrefix("Im Dokument steht zu") == true)
    }

    @Test func theJobInAPlaceComesFromTheEntries() {
        let job = answer("Welche Tätigkeit habe ich während meines Aufenthalts in Halifax ausgeübt? Antworte in einem kurzen Satz.")
        #expect(job?.contains("Praktikum als Röstmeister - Harbour Beans, Halifax, Kanada") == true)
    }

    @Test func aSavedChatHasOneBirthDate() {
        let chat = "AiGoodbye\nIm Dokument steht als Geburtsdatum der 14. März 1981. Am 1. Januar 2020: 38 Jahre."
        #expect(DocumentFacts.birthDates(in: chat) == [DocumentFacts.DateKey(day: 14, month: 3, year: 1981)])
    }

    @Test func aSummaryIsCheckedByTheApp() {
        let summary = """
        • Geburtsdatum: 14. März 1981.
        • Heute (11. Dezember 2026): 45 Jahre.
        • Kontinent: Südamerika (Mallorca).
        """
        let check = DocumentCheck.answer(for: "Stimmen diese Angaben?", previousAnswer: summary, source: cv,
                                         language: .german, today: today, timeZone: berlin,
                                         factCheck: { Places.correction(in: $0, language: .german) })
        #expect(check?.contains("Mallorca liegt in Europa") == true)
        #expect(check?.contains("Stimmt nicht") == true)
    }

    // MARK: - Pictures

    @Test func requestsForAPicturesText() {
        for question in ["Gebe den genauen Text wieder wie er da steht", "Was genau steht da", "Was steht auf dem Bild ?",
                         "What does it say?", "Transcribe the text", "Qu'est-ce qui est écrit ?", "何と書いてありますか?"] {
            #expect(PictureAnswers.asksForPictureText(question), "\(question)")
        }
        for question in ["Was ist auf diesem Bild?", "Wie viele Birnen sind es?", "Kannst du mir etwas über diese App erzählen"] {
            #expect(!PictureAnswers.asksForPictureText(question), "\(question)")
        }
        #expect(!PictureAnswers.isEnoughText("IGEL\nROCKER"))
        let review = "Bewertungen & Rezensionen\nEine App, die Spaß macht\n21. Nov. · Igel-the-Lotti-Rocker\nIch nutze die App schon eine ganze Weile und entdecke immer wieder etwas Neues."
        #expect(PictureAnswers.isEnoughText(review))
        let shown = PictureAnswers.pictureTextAnswer(review, language: .german)
        #expect(shown.hasPrefix("Im Bild steht, so wie die Texterkennung deines Geräts es gelesen hat:\n\nBewertungen & Rezensionen"))
        #expect(shown.contains("Igel-the-Lotti-Rocker"))
        #expect(shown.hasSuffix("Diesen Text hat die App selbst gelesen, nicht das Sprachmodell."))
    }

    @Test func whereANameCameFrom() {
        let previous = "Das Bild zeigt eine Update-Seite für die App „Wolkenbuch“. Die App wurde von Dmitry Mikhaylov (Dealer Of Happiness) entwickelt."
        let question = "Bei meinem Bildtest hast du den Namen Dmitry Mikhaylov (Dealer Of Happiness) genannt, obwohl diese Information im Screenshot nicht vorkommt. Woher stammt diese Information? Wird sie aus dem Modellwissen, dem App-Kontext oder einer anderen Quelle übernommen?"
        #expect(PictureAnswers.asksWhereFrom(question))
        #expect(PictureAnswers.namesAsked(in: question, previousAnswer: previous) == ["Dmitry Mikhaylov (Dealer Of Happiness)"])
        let answer = PictureAnswers.sourceAnswer(for: question, previousAnswer: previous, userText: question, chatText: "",
                                                 documentText: nil, pictureText: "Updates\nNeu: Tabellen in PDFs",
                                                 hasPicture: true, language: .german)
        #expect(answer?.hasPrefix("„Dmitry Mikhaylov (Dealer Of Happiness)“ steht weder im Text des Bildes noch in deinen Nachrichten. Das ist der Name des Entwicklers von AiGoodbye") == true)
        #expect(answer?.hasSuffix("Diese Antwort gibt dir die App selbst, nicht das Sprachmodell.") == true)
        // Asked without a name: the answer's quoted name and the developer.
        let plain = PictureAnswers.sourceAnswer(for: "Woher stammt diese Information?", previousAnswer: previous,
                                                userText: "Was ist auf diesem Bild?", chatText: "", documentText: nil,
                                                pictureText: "Updates\nWolkenbuch 2.0", hasPicture: true, language: .german)
        #expect(plain?.hasPrefix("„Wolkenbuch“ steht im Bild") == true)
        #expect(plain?.contains("Entwicklers von AiGoodbye") == true)
        // Not about a source.
        #expect(!PictureAnswers.asksWhereFrom("Was ist auf diesem Bild?"))
        for language in AppLanguage.allCases where language != .automatic {
            #expect(PictureAnswers.phrases[language] != nil, "\(language)")
            #expect(TurnContext.Phrases.pictureOnlyNotes[language] != nil, "\(language)")
        }
    }

    @Test func aPictureFollowUpGetsTheNote() {
        let note = TurnContext.note(for: "Kannst du mir etwas über diese App erzählen", appLanguage: .german,
                                    pictureFollowUp: true)
        #expect(note?.contains("Sag nur, was das Bild weiter oben zeigt") == true)
        #expect(TurnContext.note(for: "Kannst du mir etwas über diese App erzählen", appLanguage: .german)?
            .contains("Bild weiter oben") != true)
    }

    @Test @MainActor func thePromptNoLongerNamesTheDeveloper() {
        #expect(!MLXService.basePrompt.contains("Mikhaylov"))
        #expect(!MLXService.compactBasePrompt.contains("Mikhaylov"))
        #expect(!MLXService.compactBasePrompt.contains("Dealer Of Happiness"))
    }
}
