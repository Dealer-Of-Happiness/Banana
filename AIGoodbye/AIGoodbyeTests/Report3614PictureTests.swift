//
//  Report3614PictureTests.swift
//  AIGoodbyeTests
//
//  3.6.14's report, the screenshot part: a name read apart over two lines
//  of a logo, a one-word name asked about, a request to sort an answer's
//  details by source, and a picture question in a chat with a document.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report3614PictureTests {

    /// As the text recognition reads an update page with the app's logo.
    let page = """
    App-Updates
    Ai
    goodbye
    Ai-Go...
    He...
    Aktualisieren
    Fragen, wo ein Ort liegt, beantwortet die App jetzt selbst.
    Version 3.6.14 • 34,9 MB
    """

    @Test func aNameReadApartIsStillThere() {
        #expect(PictureAnswers.occurrence(of: "AiGoodbye", in: page) == "Ai / goodbye")
        #expect(PictureAnswers.occurrence(of: "34,9 MB", in: page) == "34,9 MB")
        #expect(PictureAnswers.occurrence(of: "Wolkenbuch", in: page) == nil)
        // Short words are not pieced together from letters anywhere.
        #expect(PictureAnswers.occurrence(of: "Apfel", in: page) == nil)
        let answer = PictureAnswers.textPresenceAnswer("AiGoodbye", pictureText: page, language: .german)
        #expect(answer.hasPrefix("Ja, „AiGoodbye“ steht im Text des Bildes. („Ai / goodbye“)"))
    }

    @Test func oneWordNamesAreAskedAbout() {
        #expect(PictureAnswers.askedText(in: "Steht der Name AiGoodbye im Screenshot?") == "AiGoodbye")
        #expect(PictureAnswers.askedText(in: "Ist AiGoodbye im Screenshot zu sehen? Berücksichtige auch das Logo und nicht nur den erkannten Fließtext.") == "AiGoodbye")
        #expect(PictureAnswers.askedText(in: "Ist Wasser im Bild zu sehen?") == nil)
    }

    @Test func sortingAnAnswersDetailsBySource() {
        for question in ["Ordne jede konkrete Information deiner letzten Antwort einer Quelle zu: Screenshot, meine Nachricht, Dokument oder Sprachmodell.",
                         "Woher stammen die Namen und Zahlen deiner vorherigen Antwort? Ordne jede Angabe ihrer Quelle zu."] {
            #expect(PictureAnswers.asksWhereFrom(question), "\(question)")
        }
        let previous = "Ja, „AiGoodbye“ steht im Text des Bildes. („Ai / goodbye“)\n\nDiesen Text hat die App selbst gelesen, nicht das Sprachmodell."
        let answer = PictureAnswers.sourceAnswer(
            for: "Woher stammen die Namen und Zahlen deiner vorherigen Antwort?", previousAnswer: previous,
            userText: "Steht der Name AiGoodbye im Screenshot?", chatText: "",
            documentText: "Fiktives Testdokument für AiGoodbye", pictureText: page, hasPicture: true, language: .german)
        // In the picture first, though the document names the app too.
        #expect(answer?.hasPrefix("„AiGoodbye“ steht im Bild") == true)
    }

    @Test func pictureQuestionsAreToldFromDocumentQuestions() {
        #expect(PictureAnswers.refersToPicture("Ist AiGoodbye im Screenshot zu sehen? Berücksichtige auch das Logo."))
        #expect(!PictureAnswers.refersToDocument("Ist AiGoodbye im Screenshot zu sehen? Berücksichtige auch das Logo."))
        #expect(PictureAnswers.refersToDocument("Was steht in diesem Dokument über AiGoodbye?"))
    }
}
