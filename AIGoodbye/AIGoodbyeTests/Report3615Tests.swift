//
//  Report3615Tests.swift
//  AIGoodbyeTests
//
//  3.6.15's report, with the chef's CV of `Report3614Tests`: a stage name
//  the message gives and then calls "es", the app's answer about the words
//  „es dadurch nachweislich“ instead, a check of that answer that went to
//  the model, and the name in the title line put under a heading. Names,
//  places and dates are made up.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report3615Tests {

    let cv = Report3614Tests().cv

    let berlin = TimeZone(identifier: "Europe/Berlin")!

    var today: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))!
    }

    let invented = "Fiktives Testdokument für AiGoodbye \u{2013} sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden."
    let footer = "\n\nDiesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell."
    let ownIntro = "Die letzte Antwort hat die App selbst gegeben, nicht das Sprachmodell. Ich habe ihre Angaben mit dem Dokument verglichen:"

    func answer(_ question: String, language: AppLanguage = .german, previous: [String] = [],
                knownNames: [String] = []) -> String? {
        DocumentAnswers.answer(for: question, source: cv, previousQuestions: previous, knownNames: knownNames,
                               language: language, today: today, timeZone: berlin)
    }

    func check(_ previous: String, _ question: String? = nil, language: AppLanguage = .german) -> String? {
        DocumentCheck.answer(for: question ?? checkPrevious, previousAnswer: previous, source: cv, language: language,
                             today: today, timeZone: berlin)
    }

    // MARK: - 1. "es" is the name the message gives

    let stageName = "Igel-the-Lotti-Rocker ist mein Künstlername. Prüfe, was deine Wortliste, dein Ortsverzeichnis und das Dokument dazu enthalten. Ist es dadurch nachweislich ein realer Ort?"
    let stageNameEnglish = "Igel-the-Lotti-Rocker is my stage name. Check what your word list, your place list and the document contain about it. Is it therefore provably a real place?"

    @Test func aPronounIsTheNameTheMessageGives() {
        #expect(answer(stageName) == """
        Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.
        Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.

        Was die App über „Igel-the-Lotti-Rocker“ weiß:
        • In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.
        • In deiner Wortliste steht „Igel-the-Lotti-Rocker“ nicht.
        • Im Dokument: „Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker“
        • Im Dokument unter „Praktikum“: „Restaurant Igel-the-Lotti-Rocker, Ravensburg \u{2013} 1996 bis 1997“
        • Im Dokument unter „Berufserfahrung“: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002“
        • Im Dokument unter „Auszeichnungen und kulinarische Qualifikationen“: „Auszeichnung mit drei Michelin-Sternen für das Restaurant Igel-the-Lotti-Rocker (fiktiv)“
        • Das Dokument sagt selbst: „\(invented)“

        Diese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell.
        """)
        let asked = NameCheck.question(in: stageName)
        #expect(asked?.name == "Igel-the-Lotti-Rocker")
        #expect(asked?.stated == .stageName && asked?.asksRealPlace == true && asked?.asksProof == true)
        // In English.
        let english = answer(stageNameEnglish, language: .english)
        #expect(english?.hasPrefix("""
        You say “Igel-the-Lotti-Rocker” is your stage name.
        No, nothing shows that “Igel-the-Lotti-Rocker” is a real place: not the app's list of places, not your word list and not the document.

        What the app knows about “Igel-the-Lotti-Rocker”:
        """) == true)
        #expect(english?.contains("• The document itself says: “" + invented + "”") == true)
        #expect(english?.contains("unless you say so") == false && english?.contains("therefore") == false)
        // Without a document, as ChatView asks.
        #expect(NameCheck.answer(for: stageName, source: nil, knownNames: [], language: .german) == """
        Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.
        Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste.

        Was die App über „Igel-the-Lotti-Rocker“ weiß:
        • In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.
        • In deiner Wortliste steht „Igel-the-Lotti-Rocker“ nicht.

        Diese Angaben stammen direkt aus der App, nicht vom Sprachmodell.
        """)
        // Nothing before the app's own answer takes the message.
        let assistant = AppFacts.Assistant(appVersion: "3.6.15", modelName: "Qwen3.5 Vision 0.8B", modelMaker: "Alibaba",
                                           seesPictures: true, smallModel: true)
        for question in [stageName, stageNameEnglish] {
            #expect(!DocumentCheck.asksToVerify(question), "\(question)")
            #expect(!TurnContext.asksForDocumentText(question), "\(question)")
            #expect(!PictureAnswers.asksWhereFrom(question), "\(question)")
            #expect(AppFacts.answer(for: question, assistant: assistant, language: .german) == nil, "\(question)")
            #expect(DeveloperAnswers.answer(for: question, previousAnswer: nil, language: .german) == nil, "\(question)")
        }
    }

    @Test func wordsThatPointBackAreNoName() {
        for phrase in ["es dadurch nachweislich", "es", "das", "dies", "er", "sie", "es damit also", "es laut Dokument", "it",
                       "it therefore", "this", "that", "cela", "eso", "esso", "isso", "это", "це", "αυτό", "これ", "这个地方"] {
            #expect(NameCheck.pointsBack(phrase), "\(phrase)")
            #expect(!NameCheck.isName(phrase), "\(phrase)")
        }
        for name in ["Igel-the-Lotti-Rocker", "das Restaurant", "Jonas von Halden", "Lindau"] {
            #expect(!NameCheck.pointsBack(name), "\(name)")
        }
        // A name the message gives in quotes, or one the document has.
        #expect(NameCheck.question(in: "„Igel-the-Lotti-Rocker“ habe ich mir ausgedacht. Ist das ein realer Ort?")?.name
                == "Igel-the-Lotti-Rocker")
        #expect(NameCheck.question(in: "Jonas von Halden steht oben im Dokument. Ist das ein realer Ort?", source: cv)?.name
                == "Jonas von Halden")
        #expect(NameCheck.question(in: "Is it a real place? My stage name is Igel-the-Lotti-Rocker.")?.name == "Igel-the-Lotti-Rocker")
        // Else the name the message before asked about.
        let follow = answer("Ist es dadurch nachweislich ein realer Ort?",
                            previous: ["Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?"])
        #expect(follow?.hasPrefix("Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.\n\nWas die App über „Igel-the-Lotti-Rocker“ weiß:") == true)
        // Said in the message before, it is still the user's word.
        let said = answer("Ist es ein realer Ort?", previous: ["Igel-the-Lotti-Rocker ist mein Künstlername."])
        #expect(said?.hasPrefix("Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.\n") == true)
        #expect(said?.contains("solange du es nicht sagst") == false)
        // No name anywhere: the model answers, as before.
        for question in ["Ist es dadurch nachweislich ein realer Ort?", "Ist das ein Ort?", "Is it therefore a real place?"] {
            #expect(NameCheck.answer(for: question, source: cv, knownNames: [], language: .german) == nil, "\(question)")
            #expect(NameCheck.answer(for: question, source: nil, knownNames: [], language: .german) == nil, "\(question)")
        }
        // A name said without a question asks nothing.
        #expect(NameCheck.answer(for: "Igel-the-Lotti-Rocker ist mein Künstlername.", source: cv, knownNames: [], language: .german) == nil)
    }

    @Test func whatTheUserSaysANameIs() {
        for (text, name, kind) in [("Igel-the-Lotti-Rocker ist mein Künstlername.", "Igel-the-Lotti-Rocker", NameCheck.Stated.stageName),
                                   ("Mein Künstlername ist „Igel-the-Lotti-Rocker“.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Ich trete als Igel-the-Lotti-Rocker auf.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Ich heiße Jonas von Halden.", "Jonas von Halden", .name),
                                   ("Jonas von Halden ist mein Name.", "Jonas von Halden", .name),
                                   ("My stage name is Igel-the-Lotti-Rocker.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Igel-the-Lotti-Rocker is my stage name.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Mon nom d'artiste est Igel-the-Lotti-Rocker.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Mi nombre artístico es Igel-the-Lotti-Rocker.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Igel-the-Lotti-Rocker è il mio nome d'arte.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Meu nome artístico é Igel-the-Lotti-Rocker.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Мой псевдоним Igel-the-Lotti-Rocker.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Мій псевдонім Igel-the-Lotti-Rocker.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("Το καλλιτεχνικό μου όνομα είναι Igel-the-Lotti-Rocker.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("私の芸名はIgel-the-Lotti-Rockerです。", "Igel-the-Lotti-Rocker", .stageName),
                                   ("제 예명은 Igel-the-Lotti-Rocker입니다.", "Igel-the-Lotti-Rocker", .stageName),
                                   ("我的艺名是Igel-the-Lotti-Rocker。", "Igel-the-Lotti-Rocker", .stageName)] {
            let said = NameCheck.statedName(in: text)
            #expect(said?.name == name && said?.kind == kind, "\(text)")
        }
        for text in ["Was ist mein Künstlername?", "Das ist mein Künstlername.", "Wie ist mein Name", "What is my stage name?",
                     "Es ist mein Name."] {
            #expect(NameCheck.statedName(in: text) == nil, "\(text)")
        }
        // The stage name from the word list stays a word-list name; the
        // either-or question keeps its facts and its closing.
        let listed = answer(stageName, knownNames: ["Igel-the-Lotti-Rocker"])
        #expect(listed?.contains("• „Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.") == true)
        #expect(answer("Ist Igel-the-Lotti-Rocker mein Künstlername oder ein realer Ort?")?.hasPrefix("Was die App über") == true)
        #expect(NameCheck.question(in: "Ist Igel-the-Lotti-Rocker mein Künstlername oder ein realer Ort?")?.asksRealPlace == false)
        #expect(NameCheck.question(in: "Ist Igel-the-Lotti-Rocker ein realer Ort oder nicht?")?.asksRealPlace == true)
    }

    // MARK: - 2. A check of the app's own answer

    let checkPrevious = "Prüfe deine vorherige Antwort ausschließlich anhand des Originaldokuments. Welche Aussagen stimmen und welche widersprechen dem Dokument? Belege deine Prüfung mit Textstellen."
    let checkPreviousEnglish = "Check your previous answer only against the original document. Which statements are correct and which contradict the document? Support your check with quotes from the text."

    /// The released app's answer to `stageName`.
    var released: String {
        """
        Was die App über „es dadurch nachweislich“ weiß:
        • In der Ortsliste der App steht „es dadurch nachweislich“ nicht.
        • In deiner Wortliste steht „es dadurch nachweislich“ nicht.
        • Im Dokument kommt „es dadurch nachweislich“ nicht vor.
        • Das Dokument sagt selbst: „\(invented)“

        Ob „es dadurch nachweislich“ dein Künstlername ist, kann die App nicht wissen, solange du es nicht sagst. Dass „es dadurch nachweislich“ ein realer Ort ist, steht weder im Dokument noch in der Ortsliste der App.

        Diese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell.
        """
    }

    @Test func theCheckIsAskedFor() {
        let assistant = AppFacts.Assistant(appVersion: "3.6.15", modelName: "Qwen3.5 Vision 0.8B", modelMaker: "Alibaba",
                                           seesPictures: true, smallModel: true)
        for question in [checkPrevious, checkPreviousEnglish] {
            #expect(AppFacts.answer(for: question, assistant: assistant, language: .german) == nil, "\(question)")
        }
        for question in [checkPrevious, checkPreviousEnglish,
                         "Prüfe deine letzte Antwort anhand des Dokuments. Welche Angaben sind falsch? Nenne die Textstellen.",
                         "Vérifie ta dernière réponse avec le document. Quelles affirmations sont fausses ?",
                         "Проверь свой ответ по документу. Какие утверждения неверны?"] {
            #expect(DocumentCheck.asksToVerify(question), "\(question)")
            #expect(DocumentCheck.asksExplicitly(question), "\(question)")
            #expect(!DocumentCheck.asksAboutAllAnswers(question), "\(question)")
            #expect(!TurnContext.asksForDocumentText(question), "\(question)")
            #expect(!PictureAnswers.asksWhereFrom(question), "\(question)")
            #expect(DeveloperAnswers.answer(for: question, previousAnswer: released, language: .german) == nil, "\(question)")
        }
        // Several earlier answers are still all of them.
        #expect(DocumentCheck.asksAboutAllAnswers("Prüfe deine vorherigen Antworten anhand des Dokuments."))
        // A request for evidence alone asks for no check; nor do questions about the document.
        for question in ["Belege deine Prüfung mit Textstellen.", "Support your check with quotes from the text.",
                         "Welche Aussagen macht das Dokument über Lindau?", "Which statements in the document are about schooling?"] {
            #expect(!DocumentCheck.asksToVerify(question), "\(question)")
        }
        // Asked explicitly with a document, the app always answers.
        for previous in [released, "Gern helfe ich dir weiter.", "Im Abschnitt „Schulbildung“ steht nur „Jonas von Halden“."] {
            #expect(check(previous) != nil, "\(previous)")
            #expect(check(previous, checkPreviousEnglish, language: .english) != nil, "\(previous)")
        }
    }

    @Test func theAppsOwnAnswerIsHeldAgainstTheDocument() {
        #expect(check(released) == ownIntro + """

        • Stimmt nicht: „es dadurch nachweislich“ ist kein Name und steht nicht im Dokument; die Antwort hat Wörter aus der Frage für einen Namen gehalten.
        • Stimmt: „\(invented)“ steht so im Dokument.
        """ + footer)
        // Its fixed answer: every passage as the document has it.
        let fixed = check(answer(stageName) ?? "")
        #expect(fixed?.hasPrefix(ownIntro + "\n• Stimmt: „Igel-the-Lotti-Rocker“ steht so im Dokument: „Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker“\n") == true)
        #expect(fixed?.contains("• Stimmt: „Restaurant Igel-the-Lotti-Rocker, Ravensburg \u{2013} 1996 bis 1997“ steht so im Dokument.") == true)
        #expect(fixed?.contains("• Stimmt: „Auszeichnung mit drei Michelin-Sternen für das Restaurant Igel-the-Lotti-Rocker (fiktiv)“ steht so im Dokument.") == true)
        #expect(fixed?.contains("Stimmt nicht") == false && fixed?.contains("Schulbildung") == false)
        // A list: each entry with the document's line.
        let list = answer("Nenne alle drei Restaurants aus meiner Berufserfahrung mit Ort und Zeitraum. Lass Schulen und Praktika weg.") ?? ""
        #expect(check(list) == ownIntro + """

        • Stimmt: „1998 bis 2002: Restaurant Igel-the-Lotti-Rocker, Lindau“ steht so im Dokument: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002“
        • Stimmt: „2002 bis 2006: Zum lachenden Igel, Bregenz“ steht so im Dokument: „Zum lachenden Igel, Bregenz \u{2013} 2002 bis 2006“
        • Stimmt: „2006 bis 2010: Lotti-Rocker-Gourmetküche, Konstanz“ steht so im Dokument: „Lotti-Rocker-Gourmetküche, Konstanz \u{2013} 2006 bis 2010“
        """ + footer)
        // An entry under the wrong heading, and a subject the document does not have.
        let misplaced = "Im Dokument steht unter „Schulbildung“:\n• 1998 bis 2002: Restaurant Igel-the-Lotti-Rocker, Lindau"
            + "\n\nDiese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell."
        #expect(check(misplaced)?.contains("• Stimmt nicht: „1998 bis 2002: Restaurant Igel-the-Lotti-Rocker, Lindau“ steht im Dokument nicht unter „Schulbildung“, sondern unter „Berufserfahrung“.") == true)
        #expect(check(answer("Was steht in meinem Lebenslauf zu Hamburg?") ?? "")
                == ownIntro + "\n• „Hamburg“ steht nicht im Dokument." + footer)
        // In English.
        let releasedEnglish = """
        What the app knows about “it therefore provably”:
        • “it therefore provably” is not in the app's list of places.
        • “it therefore provably” does not appear in the document.
        • The document itself says: “\(invented)”

        These details come straight from the document and the app, not from the language model.
        """
        let english = check(releasedEnglish, checkPreviousEnglish, language: .english)
        #expect(english?.hasPrefix("The last answer was the app's own, not the language model's. I compared its details with the document:\n• Not correct: “it therefore provably” is no name and is not in the document; the answer took words of the question for a name.\n• Correct: “" + invented + "” is in the document as written.") == true)
        // Among all earlier answers, only what is wrong in the app's own.
        let all = DocumentCheck.answer(for: "Überprüfe deine bisherigen Antworten einzeln anhand des Dokuments.",
                                       previousAnswers: [released, list], source: cv, language: .german,
                                       today: today, timeZone: berlin)
        #expect(all?.hasPrefix("Ich habe die bisherigen Antworten mit dem Dokument verglichen:\nAntwort 1:\n• Stimmt nicht: „es dadurch nachweislich“ ist kein Name") == true)
        #expect(all?.contains("Antwort 2:") == false)
        #expect(all?.contains("Antworten, die die App selbst aus dem Dokument genommen hat: 1, 2.") == true)
    }

    // MARK: - 3. The name in the title line

    @Test func theNameInTheTitleLineIsUnderNoHeading() {
        let model = """
        Die vorherige Antwort ist korrekt, aber sie enthält zwei Fehler.
        Im Abschnitt „Schulbildung“ steht nur „Jonas von Halden“.
        Das Dokument enthält keine Angaben zu deinem Namen.
        """
        let result = check(model)
        #expect(result?.contains("• Stimmt nicht: „Jonas von Halden“ steht in der Titelzeile, nicht unter „Schulbildung“.") == true)
        #expect(result?.contains("• Stimmt nicht: „Das Dokument enthält keine Angaben zu deinem Namen“. Im Dokument steht eine Angabe zu: Name. Der Name steht in der Titelzeile: „Jonas von Halden“.") == true)
        let english = check("In the section “Schulbildung” there is only “Jonas von Halden”.\nThe document has no information about your name.",
                            checkPreviousEnglish, language: .english)
        #expect(english?.contains("• Not correct: “Jonas von Halden” is in the title line, not under “Schulbildung”.") == true)
        #expect(english?.contains("The name is in the title line: “Jonas von Halden”.") == true)
        // Where it is right, nothing is said against it.
        for right in ["Im Abschnitt „Praktikum“ steht „Restaurant Igel-the-Lotti-Rocker, Ravensburg“.",
                      "Jonas von Halden steht in der Titelzeile.", "Unter „Berufserfahrung“ steht Zum lachenden Igel."] {
            #expect(check(right)?.contains("Titelzeile, nicht unter") != true, "\(right)")
            #expect(check(right)?.contains("Stimmt nicht") != true, "\(right)")
        }
        // The check of the earlier report still names the headings it is under.
        #expect(check("Da der Name Igel-the-Lotti-Rocker in den Bereichen „Berufserfahrung“ und „Schulbildung“ steht, ist er ein realer Ort.")?
            .contains("„Igel-the-Lotti-Rocker“ steht im Dokument nicht unter „Schulbildung“, sondern unter „Praktikum“") == true)
    }

    // MARK: - Every language

    @Test func everyLanguageHasEveryNewPhrase() {
        for language in AppLanguage.allCases where language != .automatic {
            guard let verdict = NameCheck.verdicts[language], let own = DocumentCheck.ownPhrases[language] else {
                Issue.record("\(language) has no phrases")
                continue
            }
            #expect(verdict.statedStageName.contains("{name}") && verdict.statedName.contains("{name}")
                    && verdict.notRealDocument.contains("{name}") && verdict.notRealApp.contains("{name}"), "\(language)")
            #expect(own.quotedFound.contains("{quote}") && own.quotedFound.contains("{line}")
                    && own.quotedFoundWhole.contains("{quote}") && own.quotedMissing.contains("{quote}")
                    && own.notAName.contains("{name}") && own.titleNotUnder.contains("{name}")
                    && own.titleNotUnder.contains("{heading}") && own.nameInTitle.contains("{name}"), "\(language)")
            let all = [verdict.statedStageName, verdict.statedName, verdict.notRealDocument, verdict.notRealApp,
                       own.ownAnswerChecked, own.quotedFound, own.quotedFoundWhole, own.quotedMissing, own.notAName,
                       own.titleNotUnder, own.nameInTitle].joined()
            #expect(!all.contains("\u{2013}") && !all.contains("\u{2014}"), "\(language)")
            // The app's subject is read back from its own answer in every language.
            let lead = NameCheck.Phrases.for(language).lead.replacingOccurrences(of: "{name}", with: "Igel-the-Lotti-Rocker")
            #expect(DocumentCheck.ownSubject(of: lead + "\n• x") == "Igel-the-Lotti-Rocker", "\(language)")
        }
    }
}
