//
//  Report3613Tests.swift
//  AIGoodbyeTests
//
//  3.6.13's report: a request for a screenshot's text worded differently,
//  where an answer's names and numbers came from, whether a name is in
//  a picture, and questions about the developer beyond who he is.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report3613Tests {

    /// As the text recognition reads a store update page.
    let storePage = """
    App-Updates
    AiGood-
    bye: Of...
    Öffnen
    Heute
    Fragst du, ob eine Zusammenfassung eines Dokuments stimmt, prüft die App jetzt selbst Daten, Alter und Zeiträume am Dokument.
    Version 3.6.13 • 34,5 MB
    """

    @Test func moreWaysToAskForAPicturesText() {
        for question in ["Lies den vollständigen Text dieses Screenshots wortgetreu vor. Verändere kein einziges Wort.",
                         "Gib mir den ganzen Text aus dem Bild", "Read the full text of this screenshot",
                         "Lis le texte intégral de cette capture"] {
            #expect(PictureAnswers.asksForPictureText(question), "\(question)")
        }
        for question in ["Übersetze den ganzen Text ins Englische", "Fasse den vollständigen Text zusammen",
                         "Welche Versionsnummer steht im Screenshot?"] {
            #expect(!PictureAnswers.asksForPictureText(question), "\(question)")
        }
    }

    @Test func whetherAWordIsInThePicture() {
        #expect(PictureAnswers.askedText(in: "Steht der Name Dmitry Mikhaylov im Screenshot? Antworte nur mit Ja oder Nein.") == "Dmitry Mikhaylov")
        #expect(PictureAnswers.askedText(in: "Steht „34,5 MB“ auf dem Bild?") == "34,5 MB")
        #expect(PictureAnswers.askedText(in: "Steht ein Hund auf dem Bild?") == nil)
        #expect(PictureAnswers.textPresenceAnswer("Dmitry Mikhaylov", pictureText: storePage, language: .german)
            .hasPrefix("Nein, „Dmitry Mikhaylov“ steht nicht im Text des Bildes."))
        #expect(PictureAnswers.textPresenceAnswer("34,5 MB", pictureText: storePage, language: .german)
            .hasPrefix("Ja, „34,5 MB“ steht im Text des Bildes."))
    }

    @Test func whatIsShownIsTheRecognizedText() {
        let question = "Welche Informationen sind tatsächlich im Screenshot zu sehen und welche fehlen?"
        #expect(PictureAnswers.asksWhatIsShown(question) && PictureAnswers.asksWhatIsMissing(question))
        #expect(!PictureAnswers.asksWhatIsShown("Welche Informationen über den Entwickler sind auf diesem Screenshot zu sehen?"))
        let answer = PictureAnswers.shownAnswer(storePage, missing: true, language: .german)
        #expect(answer.contains("Version 3.6.13"))
        #expect(answer.contains("Was nicht im Bild steht, kann die App nicht aufzählen, ohne zu raten."))
    }

    @Test func aNameBrokenAcrossLinesIsStillInThePicture() {
        let previous = "Auf dem Screenshot ist der Name des Entwicklers nicht direkt sichtbar. Es wird nur der App-Name „AiGoodbye: Of…“ angezeigt."
        let answer = PictureAnswers.sourceAnswer(
            for: "Du hast gerade einen Namen oder Informationen über den Entwickler genannt. Woher stammen diese genau?",
            previousAnswer: previous, userText: "Welche Informationen über den Entwickler sind auf diesem Screenshot zu sehen?",
            chatText: "", documentText: nil, pictureText: storePage, hasPicture: true, language: .german)
        #expect(answer?.hasPrefix("„AiGoodbye: Of…“ steht im Bild") == true)
    }

    @Test func whereTheInformationCameFromWithoutANameNamed() {
        let question = "Woher stammt diese Information genau? Steht sie im Bild, in meinen Nachrichten, in einem Dokument oder wurde sie vom Sprachmodell ergänzt?"
        #expect(PictureAnswers.asksWhereFrom(question))
        #expect(!PictureAnswers.asksWhereFrom("Woher stammt das Sprachmodell?"))
        let previous = "Der Screenshot zeigt lediglich den App-Namen (AiGoodbye), die Dateigröße (34,5 MB) und die Version (3.6.13). Um die Entwicklerinformationen zu finden, müsste man die App-Datei selbst prüfen."
        let answer = PictureAnswers.sourceAnswer(for: question, previousAnswer: previous, userText: question, chatText: "",
                                                 documentText: nil, pictureText: storePage, hasPicture: true, language: .german)
        #expect(answer?.contains("Aus dem Text des Bildes:") == true)
        #expect(answer?.contains("„34,5 MB“") == true && answer?.contains("„3.6.13“") == true)
        #expect(answer?.contains("so steht es nicht im Bild") == true)
        #expect(answer?.hasSuffix("Diese Antwort gibt dir die App selbst, nicht das Sprachmodell.") == true)
        // Asked about the name the user wrote: from the user's messages.
        let named = PictureAnswers.sourceAnswer(
            for: "Falls du den Namen Dmitry Mikhaylov kennst: Woher weißt du ihn?", previousAnswer: "Nein.",
            userText: "Steht der Name Dmitry Mikhaylov im Screenshot?\nFalls du den Namen Dmitry Mikhaylov kennst: Woher weißt du ihn?",
            chatText: "", documentText: nil, pictureText: storePage, hasPicture: true, language: .german)
        #expect(named?.hasPrefix("„Dmitry Mikhaylov“ steht in einer deiner Nachrichten. Dass er AiGoodbye entwickelt hat, weiß die App selbst") == true)
    }

    @Test func theDevelopersDetailsAreNotGuessed() {
        let previous = "Dmitry Mikhaylov, auch bekannt als Dealer Of Happiness, ist der Entwickler, der mich, AiGoodbye, gemacht hat. Weitere Informationen über ihn habe ich nicht."
        for question in ["Aus welchem Land kommt er?", "In welcher Stadt lebt er?", "Wie alt ist er?", "Was sind seine Hobbys?"] {
            #expect(DeveloperAnswers.answer(for: question, previousAnswer: previous, language: .german)?
                .hasPrefix("Über Dmitry Mikhaylov, auch bekannt als Dealer Of Happiness, weiß die App nur") == true, "\(question)")
        }
        #expect(DeveloperAnswers.answer(for: "Wie alt ist Dmitry Mikhaylov?", previousAnswer: nil, language: .german) != nil)
        #expect(DeveloperAnswers.answer(for: "Kannst du ihm schöne Grüße von Igel-the-Lotti-Rocker bestellen.",
                                        previousAnswer: previous, language: .german)?.contains("„Feedback senden“") == true)
        // Not about him: no answer from here.
        #expect(DeveloperAnswers.answer(for: "Wie alt ist er?", previousAnswer: "Der Eiffelturm ist 330 Meter hoch.", language: .german) == nil)
        #expect(DeveloperAnswers.answer(for: "Wer ist Dmitry Mikhaylov?", previousAnswer: nil, language: .german) == nil)
        #expect(DeveloperAnswers.answer(for: "Steht der Name Dmitry Mikhaylov im Screenshot?", previousAnswer: nil, language: .german) == nil)
        #expect(DeveloperAnswers.answer(for: "Schreib eine Webseite über Dmitry Mikhaylov", previousAnswer: nil, language: .german) == nil)
        for language in AppLanguage.allCases where language != .automatic {
            #expect(DeveloperAnswers.phrases[language] != nil && PictureAnswers.sourcePhrases[language] != nil, "\(language)")
        }
    }

    @Test func aScreenshotIsAPictureToDescribe() {
        #expect(TurnContext.asksToDescribePicture("Was ist auf diesem Screenshot zu sehen?"))
    }
}
