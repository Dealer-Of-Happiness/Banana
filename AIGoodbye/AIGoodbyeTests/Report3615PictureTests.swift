//
//  Report3615PictureTests.swift
//  AIGoodbyeTests
//
//  3.6.15's report, the picture part: the name in a logo, each statement's
//  source, and the app's "not from the language model" line copied by the
//  model.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report3615PictureTests {

    let page = """
    App-Updates
    Ai
    goodbye
    AiGood-
    bye: Of...
    Öffnen
    Version 3.6.15 • 35 MB
    """

    @Test func theNameInALogo() {
        #expect(PictureAnswers.asksForLogoName("Welcher Name steht im Logo? Berücksichtige auch Wörter, die auf zwei Zeilen verteilt sind."))
        #expect(PictureAnswers.asksForLogoName("What does the logo say?"))
        #expect(!PictureAnswers.asksForLogoName("Was steht im Dokument?"))
        let answer = PictureAnswers.logoAnswer(page, knownNames: [], language: .german)
        #expect(answer.hasPrefix("Die Texterkennung liest „Ai“ + „goodbye“ auf Zeilen übereinander; zusammen ergibt das „AiGoodbye“."))
        // A name from the word list, read in three lines.
        let other = PictureAnswers.logoAnswer("Igel-the-\nLotti-\nRocker\nTour 2026", knownNames: ["Igel-the-Lotti-Rocker"], language: .german)
        #expect(other.contains("„Igel-the-Lotti-Rocker“"))
        // Nothing known: the short lines, without a claim.
        let plain = PictureAnswers.logoAnswer("Sonne\nMond\nEin langer Satz ohne Logo darin steht hier.", knownNames: [], language: .german)
        #expect(plain.contains("„Sonne“, „Mond“") && plain.contains("kann die App nicht sicher sagen"))
    }

    @Test func eachStatementGetsItsSource() {
        let question = "Ordne jede deiner Aussagen eindeutig einer Quelle zu: Screenshot, meine Nachrichten, Dokument oder Sprachmodell."
        #expect(PictureAnswers.asksWhereFrom(question) && PictureAnswers.asksForEachStatement(question))
        let previous = """
        Das Dokument enthält keine Logos.
        • Version: 3.6.15
        • Künstlername: Igel-the-Lotti-Rocker
        """
        let answer = PictureAnswers.statementsAnswer(answers: [previous], question: question,
                                                     userText: "Igel-the-Lotti-Rocker ist mein Künstlername.\n" + question,
                                                     documentText: "Fiktives Testdokument für AiGoodbye", pictureText: page,
                                                     language: .german)
        #expect(answer.contains("• „Das Dokument enthält keine Logos.“ → Sprachmodell (nichts davon steht im Screenshot, in deinen Nachrichten oder im Dokument)"))
        #expect(answer.contains("• „Version: 3.6.15“ → Screenshot („3.6.15“ steht im erkannten Text des Screenshots)"))
        // Since 4.0.1 with the user's own sentence as the reason, not the name alone.
        #expect(answer.contains("• „Künstlername: Igel-the-Lotti-Rocker“ → deine Nachrichten (der Satz gibt wieder, was du geschrieben hast: „Igel-the-Lotti-Rocker ist mein Künstlername.“)"))
        #expect(answer.hasSuffix("Diese Antwort gibt dir die App selbst, nicht das Sprachmodell."))
    }

    @Test func theModelDoesNotSpeakAsTheApp() {
        let copied = "Das Dokument enthält keine Logos.\n\nDiese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell."
        #expect(AppClaims.removed(from: copied) == "Das Dokument enthält keine Logos.")
        let english = "The logo shows a frog.\n\nThis answer comes from the app itself, not from the language model."
        #expect(AppClaims.removed(from: english) == "The logo shows a frog.")
        let plain = "Ein Sprachmodell ist ein Programm, das Text erzeugt."
        #expect(AppClaims.removed(from: plain) == plain)
        for language in AppLanguage.allCases where language != .automatic {
            #expect(PictureAnswers.logoPhrases[language] != nil && PictureAnswers.statementPhrases[language] != nil, "\(language)")
            // Every app footer is recognised in every language.
            if let p = PictureAnswers.phrases[language] {
                #expect(AppClaims.claimsTheApp(p.fromApp) && AppClaims.claimsTheApp(p.readByApp), "\(language)")
            }
            if let d = DocumentAnswers.phrases[language] {
                #expect(AppClaims.claimsTheApp(d.fromDocument) && AppClaims.claimsTheApp(d.computed), "\(language)")
            }
        }
    }
}
