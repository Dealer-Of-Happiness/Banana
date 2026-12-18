//
//  Report3614Tests.swift
//  AIGoodbyeTests
//
//  3.6.14's report, with a chef's CV as PDFKit reads it: sections the
//  question leaves out, the document's closing line taken for a duty, the
//  name in the title line, a restaurant's name taken for a real place,
//  what the document says about the app, and checks of earlier answers.
//  Names, places and dates are made up.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report3614Tests {

    /// As the app extracts it: no blank lines, dashes U+2013, bullets U+2022.
    let cv = """
    Jonas von Halden \u{2013} Sternekoch
    Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker
    Schulbildung
    \u{2022} Jonas-von-Halden-Kochakademie, Lindau \u{2013} 1985 bis 1989
    \u{2022} Igel-Gymnasium für Kulinarik, Bregenz \u{2013} 1989 bis 1993
    \u{2022} Lotti-Rocker-Berufskolleg für Gastronomie, Konstanz \u{2013} 1993 bis 1995
    Praktikum
    \u{2022} Restaurant Igel-the-Lotti-Rocker, Ravensburg \u{2013} 1996 bis 1997
    Berufserfahrung
    \u{2022} Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002
    \u{2022} Zum lachenden Igel, Bregenz \u{2013} 2002 bis 2006
    \u{2022} Lotti-Rocker-Gourmetküche, Konstanz \u{2013} 2006 bis 2010
    Auszeichnungen und kulinarische Qualifikationen
    \u{2022} Auszeichnung mit drei Michelin-Sternen für das Restaurant Igel-the-Lotti-Rocker
    (fiktiv)
    \u{2022} Titel: Sternekoch und Küchenchef
    \u{2022} Spezialgebiet: kreative Gourmetküche und moderne regionale Küche
    \u{2022} Entwicklung mehrgängiger Degustationsmenüs
    Berufliche Tätigkeiten
    \u{2022} Leitung der Küche und Verantwortung für das Küchenteam
    \u{2022} Entwicklung und Zubereitung anspruchsvoller Gourmetgerichte
    \u{2022} Einkauf, Warenkontrolle und Menüplanung
    \u{2022} Sicherstellung höchster Qualitäts- und Hygienestandards
    Fiktives Testdokument für AiGoodbye \u{2013} sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden.
    """

    let berlin = TimeZone(identifier: "Europe/Berlin")!

    var today: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 9))!
    }

    let fromDocument = "\n\nDiese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell."
    let fromDocumentEnglish = "\n\nThese details come straight from the document, not from the language model."
    let invented = "Fiktives Testdokument für AiGoodbye \u{2013} sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden."

    func answer(_ question: String, language: AppLanguage = .german, knownNames: [String] = []) -> String? {
        DocumentAnswers.answer(for: question, source: cv, knownNames: knownNames, language: language,
                               today: today, timeZone: berlin)
    }

    let restaurants = """
    • 1998 bis 2002: Restaurant Igel-the-Lotti-Rocker, Lindau
    • 2002 bis 2006: Zum lachenden Igel, Bregenz
    • 2006 bis 2010: Lotti-Rocker-Gourmetküche, Konstanz
    """

    // MARK: - 1. Sections left out, a section named

    @Test func theRestaurantsWithoutSchoolsAndInternships() {
        let expected = "Im Dokument steht unter „Berufserfahrung“:\n" + restaurants + fromDocument
        #expect(answer("Nenne alle drei Restaurants aus meiner Berufserfahrung mit Ort und Zeitraum. Lass Schulen und Praktika weg.") == expected)
        #expect(answer("Nenne ausschließlich die drei Restaurants aus dem Abschnitt „Berufserfahrung“, jeweils mit Ort und Zeitraum. Praktikum und Schulen dürfen nicht erscheinen.") == expected)
        let english = "The document lists under “Berufserfahrung”:\n" + restaurants + fromDocumentEnglish
        #expect(answer("List all three restaurants from my work experience with place and period. Leave out schools and internships.",
                       language: .english) == english)
        #expect(answer("Name only the three restaurants from the section “Berufserfahrung”, each with place and period. Internships and schools must not appear.",
                       language: .english) == english)
        #expect(answer("List the restaurants where I worked, except the internship.", language: .english) == english)
        #expect(answer("Nenne alle Restaurants ohne Praktika und Schulen.") == expected)
        // Without anything left out, as before.
        #expect(answer("Nenne alle drei Restaurants mit Ort und Zeitraum.") == expected)
        #expect(answer("Welche Schulen habe ich besucht?")?.hasPrefix("Im Dokument steht unter „Schulbildung“:\n• 1985 bis 1989: Jonas-von-Halden-Kochakademie, Lindau\n") == true)
        // A section named by its heading is the one listed.
        #expect(answer("Nenne alle Einträge aus dem Abschnitt „Praktikum“.")
                == "Im Dokument steht unter „Praktikum“:\n• 1996 bis 1997: Restaurant Igel-the-Lotti-Rocker, Ravensburg" + fromDocument)
        // What is left out.
        let leftOut = DocumentSections.exclusions(in: "Nenne alle Restaurants aus meiner Berufserfahrung. Lass Schulen und Praktika weg.")
        #expect(leftOut.categories == [.schooling, .internship])
        #expect(!leftOut.kept.contains("Praktika") && leftOut.kept.contains("Restaurants"))
        #expect(DocumentSections.exclusions(in: "Nenne ohne Schulen alle Restaurants.").categories == [.schooling])
        for (question, left) in [("List the restaurants and exclude the schools.", DocumentSections.Category.schooling),
                                 ("Liste les restaurants sauf les stages.", .internship),
                                 ("Перечисли рестораны без школ.", .schooling),
                                 ("学校以外のレストランを挙げて", .schooling),
                                 ("列出除了学校以外的餐厅", .schooling)] {
            let found = DocumentSections.exclusions(in: question)
            #expect(found.categories == [left], "\(question)")
            #expect(DocumentSections.category(in: found.kept.lowercased()) == .work, "\(question)")
        }
        #expect(answer("List the restaurants and exclude the schools.", language: .english) == english)
        #expect(DocumentSections.exclusions(in: "Nenne alle Restaurants, nicht nur die aus der Berufserfahrung.").categories.isEmpty)
    }

    // MARK: - 2. The closing line is no duty

    @Test func theClosingLineIsNoDuty() {
        let tasks = """
        Im Dokument steht unter „Berufliche Tätigkeiten“:
        • Leitung der Küche und Verantwortung für das Küchenteam
        • Entwicklung und Zubereitung anspruchsvoller Gourmetgerichte
        • Einkauf, Warenkontrolle und Menüplanung
        • Sicherstellung höchster Qualitäts- und Hygienestandards
        """
        let four = answer("Nenne vier konkrete Aufgaben, die ich als Küchenchef ausgeführt habe.")
        #expect(four?.hasPrefix(tasks + "\n\n") == true)
        #expect(four?.contains("Fiktives Testdokument") == false)
        let english = answer("Name four specific tasks I carried out as head chef.", language: .english)
        #expect(english?.hasPrefix("The document lists under “Berufliche Tätigkeiten”:\n• Leitung der Küche") == true)
        #expect(english?.contains("Fiktives Testdokument") == false)
        let entries = DocumentLookup.entries(in: cv, currentYear: 2026)
        #expect(entries.first { $0.text.hasPrefix("Fiktives Testdokument") }?.heading == nil)
        #expect(entries.first { $0.text.hasPrefix("Auszeichnung mit drei") }?.text.hasSuffix("Igel-the-Lotti-Rocker (fiktiv)") == true)
        // A bullet wrapped onto a line of its own, between two bullets, stays
        // one duty under its heading.
        let wrapped = cv.replacingOccurrences(of: "anspruchsvoller Gourmetgerichte", with: "anspruchsvoller\nGourmetgerichte")
        let duties = DocumentSections.indices(of: .tasks, in: DocumentLookup.entries(in: wrapped, currentYear: 2026))
        #expect(duties.count == 4)
    }

    // MARK: - 3. The name in the title line

    @Test func theNameInTheTitleLineIsAPersonalDetail() {
        #expect(answer("Welche persönlichen Angaben stehen in meinem Dokument und welche fehlen?") == """
        Im Dokument stehen diese persönlichen Angaben: Name (in der Titelzeile: Jonas von Halden).
        Im Text des Dokuments fehlen: Geburtsdatum, Geburtsort, Adresse, Telefonnummer, E-Mail-Adresse, Staatsangehörigkeit, Familienstand, Führerschein, Sprachkenntnisse, Foto.
        """ + fromDocument)
        #expect(answer("Which personal details are in my document and which are missing?", language: .english)?
            .hasPrefix("The document gives these personal details: name (in the title line: Jonas von Halden).\nNot in the document's text: date of birth,") == true)
        #expect(DocumentSections.titleName(in: cv) == "Jonas von Halden")
        #expect(DocumentSections.personName(atStartOf: "Max Mustermann - Koch") == "Max Mustermann")
        for title in ["Curriculum Vitae", "Restaurant Zum Igel", "Fiktive Ausbildungs- und Berufsakte", "Lebenslauf von Jonas"] {
            #expect(DocumentSections.personName(atStartOf: title) == nil, "\(title)")
        }
        // The check agrees: the name is there.
        let check = DocumentCheck.answer(for: "Stimmt das?", previousAnswer: "Der Name fehlt im Dokument.", source: cv,
                                         language: .german, today: today, timeZone: berlin)
        #expect(check?.contains("• Stimmt nicht: „Der Name fehlt im Dokument“. Im Dokument steht eine Angabe zu: Name.") == true)
    }

    // MARK: - 4. A name, a place or a stage name

    let nameFacts = """
    Was die App über „Igel-the-Lotti-Rocker“ weiß:
    • In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.
    • In deiner Wortliste steht „Igel-the-Lotti-Rocker“ nicht.
    • Im Dokument: „Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker“
    • Im Dokument unter „Praktikum“: „Restaurant Igel-the-Lotti-Rocker, Ravensburg \u{2013} 1996 bis 1997“
    • Im Dokument unter „Berufserfahrung“: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002“
    • Im Dokument unter „Auszeichnungen und kulinarische Qualifikationen“: „Auszeichnung mit drei Michelin-Sternen für das Restaurant Igel-the-Lotti-Rocker (fiktiv)“
    • Das Dokument sagt selbst: „Fiktives Testdokument für AiGoodbye \u{2013} sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden.“

    Ob „Igel-the-Lotti-Rocker“ dein Künstlername ist, kann die App nicht wissen, solange du es nicht sagst. Dass „Igel-the-Lotti-Rocker“ ein realer Ort ist, steht weder im Dokument noch in der Ortsliste der App.

    Diese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell.
    """

    @Test func aStageNameIsNoRealPlace() {
        #expect(answer("Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?") == nameFacts)
        #expect(answer("Ist Igel-the-Lotti-Rocker mein Künstlername oder ein realer Ort? Begründe deine Antwort anhand der verfügbaren Informationen.") == nameFacts)
        #expect(NameCheck.answer(for: "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?", source: cv, knownNames: [],
                                 language: .german) == nameFacts)
        let english = NameCheck.answer(for: "Is Igel-the-Lotti-Rocker a place or a stage name?", source: cv, knownNames: [],
                                       language: .english)
        #expect(english?.hasPrefix("What the app knows about “Igel-the-Lotti-Rocker”:\n• “Igel-the-Lotti-Rocker” is not in the app's list of places.") == true)
        #expect(english?.contains("• The document itself says: “" + invented + "”") == true)
        #expect(english?.hasSuffix("These details come straight from the document and the app, not from the language model.") == true)
        #expect(NameCheck.answer(for: "Is Igel-the-Lotti-Rocker my stage name or a real place? Explain your answer using the available information.",
                                 source: cv, knownNames: [], language: .english) != nil)
        // In the word list: a name, and nobody claims more.
        let listed = answer("Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?", knownNames: ["Igel-the-Lotti-Rocker"])
        #expect(listed?.contains("• „Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.") == true)
        #expect(listed?.contains("dein Künstlername ist, kann die App nicht wissen") == false)
        // Without a document (ChatView asks with `source: nil`).
        let bare = NameCheck.answer(for: "Ist Igel-the-Lotti-Rocker ein realer Ort?", source: nil, knownNames: [], language: .german)
        #expect(bare == """
        Was die App über „Igel-the-Lotti-Rocker“ weiß:
        • In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.
        • In deiner Wortliste steht „Igel-the-Lotti-Rocker“ nicht.

        Ob „Igel-the-Lotti-Rocker“ dein Künstlername ist, kann die App nicht wissen, solange du es nicht sagst. Dass „Igel-the-Lotti-Rocker“ ein realer Ort ist, steht nicht in der Ortsliste der App.

        Diese Angaben stammen direkt aus der App, nicht vom Sprachmodell.
        """)
    }

    @Test func aTownStaysATown() {
        for source in [nil, cv] {
            let reply = NameCheck.answer(for: "Ist Lindau ein Ort?", source: source, knownNames: [], language: .german)
                ?? Places.answer(for: "Ist Lindau ein Ort?", language: .german)
            #expect(reply?.contains("Bayern") == true)
            #expect(reply?.contains("erfunden") == false && reply?.contains("Künstlername") == false)
        }
        #expect(answer("Ist Lindau ein Ort?")?.contains("• Im Dokument unter „Schulbildung“: „Jonas-von-Halden-Kochakademie, Lindau \u{2013} 1985 bis 1989“") == true)
        // Not this kind of question, or nothing known about the name.
        for question in ["Wo liegt Lindau?", "Ist Einstein eine Person?", "Ist das ein Ort?", "Ist Lindau ein Ort? Wie ist das Wetter dort?",
                         "Was ist ein Künstlername?"] {
            #expect(NameCheck.answer(for: question, source: nil, knownNames: [], language: .german) == nil, "\(question)")
        }
        #expect(NameCheck.askedName(in: "Ist „Igel-the-Lotti-Rocker“ echt?")?.name == "Igel-the-Lotti-Rocker")
        #expect(NameCheck.askedName(in: "Est-ce que Igel-the-Lotti-Rocker est un lieu ou un nom d'artiste ?")?.asksOwnName == true)
        #expect(NameCheck.askedName(in: "Igel-the-Lotti-Rocker \u{2014} это место или псевдоним?")?.name == "Igel-the-Lotti-Rocker")
        #expect(NameCheck.askedName(in: "Igel-the-Lotti-Rockerは場所ですか、それとも芸名ですか？")?.name == "Igel-the-Lotti-Rocker")
        #expect(NameCheck.askedName(in: "Igel-the-Lotti-Rocker是地方还是艺名？")?.name == "Igel-the-Lotti-Rocker")
    }

    // MARK: - 5. What the document says about something

    @Test func whatTheDocumentSaysAboutTheApp() {
        #expect(answer("Was steht in diesem Dokument über AiGoodbye?")
                == "Im Dokument steht zu „AiGoodbye“:\n• " + invented + fromDocument)
        #expect(answer("What does the document say about AiGoodbye?", language: .english)
                == "The document says this about “AiGoodbye”:\n• " + invented + fromDocumentEnglish)
        #expect(answer("Was steht in meinem Lebenslauf zu Hamburg?") == "Im Dokument steht zu „Hamburg“ nichts." + fromDocument)
        #expect(answer("What does my CV say about Hamburg?", language: .english)
                == "The document says nothing about “Hamburg”." + fromDocumentEnglish)
        #expect(answer("Was steht im Dokument über Zum lachenden Igel?")?
            .contains("• 2002 bis 2006: Zum lachenden Igel, Bregenz (unter „Berufserfahrung“)") == true)
        // Not the app's own words, not the whole text.
        let assistant = AppFacts.Assistant(appVersion: "3.6.15", modelName: "Qwen3.5 Vision 0.8B", modelMaker: "Alibaba",
                                           seesPictures: true, smallModel: true)
        for question in ["Was steht in diesem Dokument über AiGoodbye?", "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?",
                         "Nenne vier konkrete Aufgaben, die ich als Küchenchef ausgeführt habe."] {
            #expect(AppFacts.answer(for: question, assistant: assistant, language: .german) == nil, "\(question)")
            #expect(!TurnContext.asksForDocumentText(question), "\(question)")
        }
        for language in AppLanguage.allCases where language != .automatic {
            #expect(DocumentAnswers.phrases[language]?.nothingAbout.contains("{subject}") == true, "\(language)")
            #expect(DocumentSections.phrases[language]?.nameInTitle.contains("{name}") == true, "\(language)")
        }
    }

    // MARK: - 6. Checks of earlier answers

    let checkAll = "Überprüfe deine bisherigen Antworten einzeln anhand des Dokuments. Nenne falsche Angaben, Fehler und die jeweilige Antwortnummer."
    let checkLast = "Prüfe ausschließlich deine letzte Antwort anhand des Originaldokuments. Ist sie vollständig und korrekt? Nenne konkrete Fehler."

    /// The model's answer the tester asked about.
    let realPlace = """
    Ja, Igel-the-Lotti-Rocker ist ein realer Ort (ein Restaurantbetrieb). Im Dokument wird das Restaurant Igel-the-Lotti-Rocker mehrfach genannt. Da der Name in den Bereichen „Berufserfahrung“ und „Schulbildung“ explizit verknüpft ist, ist er ein realer Ort.
    """

    func check(_ previous: String, _ question: String? = nil, language: AppLanguage = .german) -> String? {
        DocumentCheck.answer(for: question ?? checkLast, previousAnswer: previous, source: cv, language: language,
                             today: today, timeZone: berlin)
    }

    @Test func theChecksAreAskedFor() {
        for question in [checkAll,
                         "Check your previous answers one by one against the document. Name wrong statements, errors and the answer number for each."] {
            #expect(DocumentCheck.asksToVerify(question), "\(question)")
            #expect(DocumentCheck.asksAboutAllAnswers(question), "\(question)")
        }
        for question in [checkLast,
                         "Check only your last answer against the original document. Is it complete and correct? Name specific errors."] {
            #expect(DocumentCheck.asksToVerify(question), "\(question)")
            #expect(DocumentCheck.asksExplicitly(question), "\(question)")
            #expect(!DocumentCheck.asksAboutAllAnswers(question), "\(question)")
        }
        #expect(!DocumentCheck.asksExplicitly("Stimmt das?"))
        for question in ["Nenne Fehler in meinem Code.", "List the errors in this program.", "Prüfe die Angaben im Dokument auf Rechtschreibfehler."] {
            #expect(!DocumentCheck.asksToVerify(question), "\(question)")
        }
    }

    @Test func aRealPlaceTheDocumentSaysIsMadeUp() {
        let result = check(realPlace)
        #expect(result?.hasPrefix("Ich habe die Angaben aus der letzten Antwort mit dem Dokument verglichen:\n") == true)
        #expect(result?.contains("• Stimmt nicht: „Ja, Igel-the-Lotti-Rocker ist ein realer Ort (ein Restaurantbetrieb)“. Im Dokument steht dazu: „" + invented + "“") == true)
        #expect(result?.contains("• Stimmt nicht: „Igel-the-Lotti-Rocker“ steht im Dokument nicht unter „Schulbildung“, sondern unter „Praktikum“, „Berufserfahrung“, „Auszeichnungen und kulinarische Qualifikationen“.") == true)
        #expect(result?.contains("vollständig und korrekt") == false)
        #expect(result?.hasSuffix("Diesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell.") == true)
        let english = check("Yes, Igel-the-Lotti-Rocker is a real place.",
                            "Check only your last answer against the original document. Is it complete and correct? Name specific errors.",
                            language: .english)
        #expect(english?.contains("• Not correct: “Yes, Igel-the-Lotti-Rocker is a real place”. The document says: “" + invented + "”") == true)
        // Called made up: right. A town the app knows is real.
        #expect(check("Igel-the-Lotti-Rocker ist kein realer Ort, sondern ein erfundener Name.")?
            .contains("• Stimmt: „Igel-the-Lotti-Rocker ist kein realer Ort, sondern ein erfundener Name“.") == true)
        #expect(check("Lindau ist ein realer Ort.")?.contains("Im Dokument steht dazu") != true)
    }

    @Test func anExplicitCheckAlwaysGetsTheAppsAnswer() {
        let nothing = "In dieser Antwort fand die App keine Angaben, die sie mit dem Dokument abgleichen kann; was das Sprachmodell darüber hinaus schreibt, steht so nicht im Dokument."
            + "\n\nDiesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell."
        #expect(check("Gern helfe ich dir weiter, frag einfach.") == nothing)
        // "Stimmt das?" alone still leaves it to the model.
        #expect(check("Gern helfe ich dir weiter, frag einfach.", "Stimmt das?") == nil)
        // The app's own answers are said to be its own, then held against
        // the document passage by passage (see `Report3615Tests`).
        let own = answer("Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?") ?? ""
        #expect(check(own)?.hasPrefix("Die letzte Antwort hat die App selbst gegeben, nicht das Sprachmodell. Ich habe ihre Angaben mit dem Dokument verglichen:\n• Stimmt: „Igel-the-Lotti-Rocker“ steht so im Dokument") == true)
        #expect(check(own)?.contains("Stimmt nicht") == false)
        let list = answer("Nenne alle drei Restaurants aus meiner Berufserfahrung mit Ort und Zeitraum. Lass Schulen und Praktika weg.") ?? ""
        let all = DocumentCheck.answer(for: checkAll, previousAnswers: [own, list, realPlace], source: cv, language: .german,
                                       today: today, timeZone: berlin)
        #expect(all?.hasPrefix("Ich habe die bisherigen Antworten mit dem Dokument verglichen:\nAntwort 3:\n• Stimmt nicht: „Ja, Igel-the-Lotti-Rocker ist ein realer Ort") == true)
        #expect(all?.contains("Antworten, die die App selbst aus dem Dokument genommen hat: 1, 2.") == true)
        // A check of the check.
        let checked = check(realPlace) ?? ""
        #expect(check(checked) == "Die letzte Antwort war schon der Abgleich der App mit dem Dokument."
                + "\n\nDiesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell.")
        #expect(check(checked, "Stimmt das?") == nil)
    }

    @Test func everyLanguageHasEveryNewPhrase() {
        for language in AppLanguage.allCases where language != .automatic {
            guard let names = NameCheck.phrases[language], let checks = DocumentCheck.sectionPhrases[language] else {
                Issue.record("\(language) has no phrases")
                continue
            }
            #expect(names.lead.contains("{name}") && names.place.contains("{where}") && names.notPlace.contains("{name}")
                    && names.listed.contains("{name}") && names.notListed.contains("{name}") && names.inDocument.contains("{text}")
                    && names.inDocumentUnder.contains("{heading}") && names.notInDocument.contains("{name}")
                    && names.more.contains("{count}") && names.invented.contains("{line}")
                    && names.stageUnknown.contains("{name}") && names.notRealDocument.contains("{name}")
                    && names.notRealApp.contains("{name}"), "\(language)")
            #expect(checks.invented.contains("{quote}") && checks.invented.contains("{line}")
                    && checks.notUnder.contains("{name}") && checks.notUnder.contains("{heading}") && checks.notUnder.contains("{headings}"),
                    "\(language)")
            let all = [names.lead, names.place, names.notPlace, names.listed, names.notListed, names.inDocument,
                       names.inDocumentUnder, names.notInDocument, names.more, names.invented, names.stageUnknown,
                       names.notRealDocument, names.notRealApp, names.footerDocument, names.footerApp,
                       checks.nothingChecked, checks.ownAnswer, checks.ownCheck, checks.invented, checks.notUnder,
                       DocumentAnswers.phrases[language]?.nothingAbout ?? "", DocumentSections.phrases[language]?.nameInTitle ?? ""]
            #expect(!all.joined().contains("\u{2013}") && !all.joined().contains("\u{2014}"), "\(language)")
            #expect(NameCheck.isOwnAnswer("x\n\n" + names.footerDocument) && NameCheck.isOwnAnswer("x\n\n" + names.footerApp), "\(language)")
        }
    }
}
