//
//  Report3616Tests.swift
//  AIGoodbyeTests
//
//  3.6.16's report: a word of the question taken into the stage name, the
//  check of that answer, and each statement of all earlier answers given
//  one of four sources with what it rests on. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report3616Tests {

    let cv = Report3614Tests().cv

    let question = "[Test.pdf] Igel-the-Lotti-Rocker ist mein Künstlername. Prüfe, was deine Wortliste, dein Ortsverzeichnis und das Dokument dazu enthalten. Ist Igel-the-Lotti-Rocker nachweislich ein realer Ort?"

    @Test func aWordOfTheQuestionStaysOutOfTheName() {
        let answer = NameCheck.answer(for: question, source: cv, knownNames: [], language: .german)
        #expect(answer?.contains("nachweislich“") == false)
        #expect(answer?.contains("„Igel-the-Lotti-Rocker“") == true)
        #expect(answer?.contains("Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.") == true)
        #expect(answer?.contains("solange du es nicht sagst") == false)
        // Asked on its own, without a stated name, the trailing word goes too.
        let plain = NameCheck.answer(for: "Ist Igel-the-Lotti-Rocker wirklich ein realer Ort?", source: cv, knownNames: [],
                                     language: .german)
        #expect(plain?.contains("wirklich“") == false)
    }

    @Test func theCheckNamesTheExtraWord() {
        let previous = """
        Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker nachweislich“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.

        Was die App über „Igel-the-Lotti-Rocker nachweislich“ weiß:
        • Im Dokument kommt „Igel-the-Lotti-Rocker nachweislich“ nicht vor.

        Diese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell.
        """
        let check = DocumentCheck.answer(
            for: "Prüfe deine vorherige Antwort ausschließlich anhand des Originaldokuments. Welche Aussagen stimmen und welche widersprechen dem Dokument? Belege deine Prüfung mit den tatsächlichen Textstellen.",
            previousAnswer: previous, source: cv, language: .german)
        #expect(check?.contains("Stimmt nicht: „Igel-the-Lotti-Rocker nachweislich“ ist kein Name aus dem Dokument. Der Name lautet „Igel-the-Lotti-Rocker“") == true)
    }

    @Test func everyStatementOfAllAnswersGetsASource() {
        let ask = "Ordne jede einzelne Aussage deiner bisherigen Antworten eindeutig einer Quelle zu: Screenshot, meine Nachrichten, Dokument oder Sprachmodell. Erkläre kurz, worauf sich die Zuordnung stützt."
        #expect(PictureAnswers.asksWhereFrom(ask) && PictureAnswers.asksForEachStatement(ask) && PictureAnswers.asksAboutAllAnswers(ask))
        let first = """
        Was die App über „Igel-the-Lotti-Rocker“ weiß:
        • In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.
        • Das Dokument sagt selbst: „Fiktives Testdokument für AiGoodbye – sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden.“

        Diese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell.
        """
        let logo = "Die Texterkennung liest „Ai“ + „goodbye“ auf Zeilen übereinander; zusammen ergibt das „AiGoodbye“.\nDiesen Text hat die App selbst gelesen, nicht das Sprachmodell."
        let guess = "Das Logo ist blau und wurde 2019 entworfen."
        let answer = PictureAnswers.statementsAnswer(
            answers: [first, logo, guess], question: ask,
            userText: "Igel-the-Lotti-Rocker ist mein Künstlername.\n" + ask, documentText: cv,
            pictureText: "App-Updates\nAi\ngoodbye\nVersion 3.6.16", language: .german)
        // Every answer, each statement once, with what it rests on.
        // Since 4.0.1 the app's list of places is named as what it is,
        // not given to the document because the name stands there too.
        #expect(answer.contains("• Antwort 1: „In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.“ → keine der vier Quellen, sondern die Ortsliste der App"))
        #expect(answer.contains("• Antwort 2: „Die Texterkennung liest „Ai“ + „goodbye“"))
        #expect(answer.contains("→ Screenshot („Ai“ steht im erkannten Text des Screenshots)"))
        #expect(answer.contains("• Antwort 3: „Das Logo ist blau und wurde 2019 entworfen.“ → Sprachmodell"))
        // No statement is cut inside a quote, no lead-in line is a statement.
        #expect(!answer.contains("„A…"))
        #expect(!answer.contains("weiß:“"))
    }
}
