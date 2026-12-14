//
//  DocumentSectionsTests.swift
//  AIGoodbyeTests
//
//  A chef's CV, as a tester laid one out: schools, an internship, three
//  restaurants, a title, a list of duties, an award. Asked about it, the
//  smallest model listed the schools as restaurants, named a school as
//  the first job, added three periods of four years to ten, and made up
//  mistakes when asked to check its answers (`DocumentSections`,
//  `DocumentLookup`, `DocumentCheck`). Names, places and dates are made up.
//

import Foundation
import Testing
@testable import AIGoodbye

struct DocumentSectionsTests {

    /// As `PDFText` gives a table: each period after a tab beside its entry.
    let cv = """
    [Page 1]
    Fiktive Ausbildungs- und Berufsakte
    Alle Namen, Orte und Angaben in dieser Akte sind frei erfunden.
    Name: Jonas von Halden
    Titel: Sternekoch und Küchenchef
    Schulbildung
    Kochakademie Lindau\t1985 - 1989
    Gymnasium für Kulinarik, Bregenz\t1989 - 1993
    Berufskolleg für Gastronomie, Konstanz\t1993 - 1995
    Praktikum
    Restaurant Zum Igel, Konstanz\t1996 - 1997
    Berufserfahrung
    Restaurant Zum Igel, Lindau\t1998 - 2002
    „Zum tanzenden Igel“, Bregenz\t2002 - 2006
    Gourmetküche Lotti-Rocker, Meersburg\t2006 - 2010
    Berufliche Tätigkeiten
    • Leitung der Küche und Verantwortung für das Küchenteam
    • Entwicklung und Zubereitung anspruchsvoller Gourmetgerichte
    • Einkauf, Warenkontrolle und Menüplanung
    • Sicherstellung höchster Qualitäts- und Hygienestandards
    Auszeichnung: drei Michelin-Sterne für das Restaurant
    Spezialgebiet: kreative Gourmetküche und moderne regionale Küche
    """

    let berlin = TimeZone(identifier: "Europe/Berlin")!

    var today: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9))!
    }

    let fromDocument = "\n\nDiese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell."
    let computed = "\n\nDas hat die App selbst aus dem Dokument berechnet, nicht das Sprachmodell."

    func answer(_ question: String, source: String? = nil, language: AppLanguage = .german) -> String? {
        DocumentAnswers.answer(for: question, source: source ?? cv, language: language, today: today, timeZone: berlin)
    }

    let restaurants = """
    • 1998 - 2002: Restaurant Zum Igel, Lindau
    • 2002 - 2006: „Zum tanzenden Igel“, Bregenz
    • 2006 - 2010: Gourmetküche Lotti-Rocker, Meersburg
    """

    // MARK: - 1. A heading named in the question

    @Test func theInternshipIsTheEntryUnderItsHeading() {
        #expect(answer("Wo und wann habe ich mein Praktikum absolviert?") == """
        Im Dokument steht zu „Praktikum“:
        • 1996 - 1997: Restaurant Zum Igel, Konstanz (unter „Praktikum“)
        """ + fromDocument)
        #expect(answer("When and where did I do my Praktikum?", language: .english)?
            .hasPrefix("The document says this about “Praktikum”:\n• 1996 - 1997: Restaurant Zum Igel, Konstanz") == true)
        let entries = DocumentLookup.entries(in: cv, currentYear: 2026)
        #expect(entries.first { $0.text.hasPrefix("Restaurant Zum Igel, Konstanz") }?.heading == "Praktikum")
        #expect(DocumentLookup.named(by: [9], in: entries).map(\.text) == ["Restaurant Zum Igel, Konstanz"])
    }

    // MARK: - 2. Lists of a section

    @Test func theRestaurantsAreTheWorkEntries() {
        #expect(answer("Liste alle drei Restaurants mit Standort und Beschäftigungszeitraum auf.")
                == "Im Dokument steht unter „Berufserfahrung“:\n" + restaurants + fromDocument)
        #expect(answer("Nenne alle meine Arbeitgeber.")?.contains(restaurants) == true)
        #expect(answer("Welche Schulen habe ich besucht?") == """
        Im Dokument steht unter „Schulbildung“:
        • 1985 - 1989: Kochakademie Lindau
        • 1989 - 1993: Gymnasium für Kulinarik, Bregenz
        • 1993 - 1995: Berufskolleg für Gastronomie, Konstanz
        """ + fromDocument)
        #expect(answer("Welche Praktika habe ich gemacht?")?
            .hasPrefix("Im Dokument steht unter „Praktikum“:\n• 1996 - 1997: Restaurant Zum Igel, Konstanz\n") == true)
        // An award is a labelled line after the duties, none of them.
        #expect(answer("Welche Auszeichnungen habe ich bekommen?")
                == "Im Dokument steht:\n• Auszeichnung: drei Michelin-Sterne für das Restaurant" + fromDocument)
        #expect(answer("List all restaurants with their location and period.", language: .english)
                == "The document lists under “Berufserfahrung”:\n" + restaurants
                + "\n\nThese details come straight from the document, not from the language model.")
        // Named entries are `DocumentLookup`'s; no list asked, no category.
        #expect(answer("Wann war ich an der Kochakademie Lindau?")?.hasPrefix("Im Dokument steht zu „Kochakademie Lindau“:") == true)
        #expect(answer("Wo habe ich gearbeitet?") == nil)
        #expect(answer("Fasse meinen Lebenslauf zusammen.") == nil)
    }

    @Test func sectionsAreReadFromTheirHeadings() {
        let entries = DocumentLookup.entries(in: cv, currentYear: 2026)
        let texts = { (category: DocumentSections.Category) in
            DocumentSections.indices(of: category, in: entries).map { entries[$0].text }
        }
        #expect(texts(.work) == ["Restaurant Zum Igel, Lindau", "„Zum tanzenden Igel“, Bregenz", "Gourmetküche Lotti-Rocker, Meersburg"])
        #expect(texts(.internship) == ["Restaurant Zum Igel, Konstanz"])
        #expect(texts(.tasks).count == 4 && !texts(.tasks).contains { $0.hasPrefix("Auszeichnung") })
        #expect(texts(.awards) == ["Auszeichnung: drei Michelin-Sterne für das Restaurant"])
        #expect(DocumentSections.category(ofHeading: "Fiktive Ausbildungs- und Berufsakte") == nil)
        #expect(DocumentSections.category(ofHeading: "Berufliche Tätigkeiten") == .tasks)
        #expect(DocumentSections.category(ofHeading: "Berufliche Tätigkeiten", dated: true) == .work)
        // Headings of duties and awards, and an item of a list is none.
        let titles = DocumentFacts.headings(in: "Aufgaben\n• Übernahme organisatorischer Aufgaben\nAuszeichnungen\nAwards").map(\.title)
        #expect(titles == ["Aufgaben", "Auszeichnungen", "Awards"])
        #expect(DocumentFacts.headings(in: cv).map(\.title)
                == ["Fiktive Ausbildungs- und Berufsakte", "Schulbildung", "Praktikum", "Berufserfahrung", "Berufliche Tätigkeiten"])
        #expect(!DocumentFacts.isDescription("aufgaben und verantwortung"))
        #expect(DocumentFacts.isDescription("planung von festen und organisatorischen kochaufgaben"))
    }

    // MARK: - 3. The first and the last job

    @Test func theFirstJobIsNoSchool() {
        #expect(answer("Wo habe ich zuerst als Koch gearbeitet?")
                == "Der früheste Eintrag unter „Berufserfahrung“:\n• 1998 - 2002: Restaurant Zum Igel, Lindau" + fromDocument)
        #expect(answer("Was war meine erste Stelle?")?.contains("Restaurant Zum Igel, Lindau") == true)
        #expect(answer("Wo habe ich zuletzt gearbeitet?")
                == "Der zeitlich letzte Eintrag unter „Berufserfahrung“:\n• 2006 - 2010: Gourmetküche Lotti-Rocker, Meersburg" + fromDocument)
        #expect(answer("Where did I first work as a cook?", language: .english)?
            .hasPrefix("The earliest entry under “Berufserfahrung”:\n• 1998 - 2002: Restaurant Zum Igel, Lindau") == true)
        #expect(answer("What was my most recent job?", language: .english)?.contains("Gourmetküche Lotti-Rocker") == true)
        // Asked for, the internship.
        #expect(answer("Wo war mein erstes Praktikum?")?.contains("1996 - 1997: Restaurant Zum Igel, Konstanz") == true)
        // A year is not the last job.
        #expect(answer("Wo habe ich letztes Jahr gearbeitet?") == nil)
    }

    // MARK: - 4. How long, together

    @Test func theYearsOfWorkAreAddedUp() {
        let total = """
        Unter „Berufserfahrung“ stehen im Dokument diese Zeiträume:
        • 1998 - 2002: Restaurant Zum Igel, Lindau (4 Jahre)
        • 2002 - 2006: „Zum tanzenden Igel“, Bregenz (4 Jahre)
        • 2006 - 2010: Gourmetküche Lotti-Rocker, Meersburg (4 Jahre)

        Zusammen 12 Jahre. Gezählt als Abstand der Jahreszahlen (1998 - 2002 sind 4 Jahre).
        """ + computed
        #expect(answer("Wie lange war ich insgesamt in den dokumentierten Beschäftigungsverhältnissen tätig?") == total)
        #expect(answer("Wie viele Jahre war ich insgesamt in den drei dokumentierten Restaurants beschäftigt? Addiere nur die Beschäftigungszeiträume.") == total)
        #expect(answer("How many years did I work in total?", language: .english)?
            .contains("• 1998 - 2002: Restaurant Zum Igel, Lindau (4 years)\n") == true)
        #expect(answer("How many years did I work in total?", language: .english)?
            .contains("Together: 12 years. Counted as the difference between the years (1998 - 2002 is 4 years).") == true)
        // Schooling when asked for it.
        #expect(answer("Wie viele Jahre war ich insgesamt in der Schule?")?.contains("Zusammen 10 Jahre.") == true)
    }

    @Test func overlapsMonthsAndOpenPeriods() {
        let jobs = """
        Berufserfahrung
        Café am Markt, Ravensburg\t02/01 - 05/04
        Bäckerei Sonnenhof, Lindau\t03/03 - 12/05
        Kochschule Igel, Bregenz\tseit 2020
        """
        let total = answer("Wie lange habe ich insgesamt gearbeitet?", source: jobs)
        #expect(total?.contains("• 02/01 - 05/04: Café am Markt, Ravensburg (3 Jahre und 4 Monate)") == true)
        #expect(total?.contains("• 03/03 - 12/05: Bäckerei Sonnenhof, Lindau (2 Jahre und 10 Monate)") == true)
        #expect(total?.contains("• seit 2020: Kochschule Igel, Bregenz (7 Jahre)") == true)
        #expect(total?.contains("Zusammengezählt 13 Jahre und 2 Monate. Die Zeiträume überschneiden sich; ohne doppelt gezählte Zeit sind es 11 Jahre und 11 Monate. Monatsangaben zählen mit Anfangs- und Endmonat. „seit 2020“ zählt bis heute.") == true)
        #expect(DocumentSections.duration(25, language: .russian) == "2 года и 1 месяц")
        #expect(DocumentSections.duration(60, language: .ukrainian) == "5 років")
        #expect(DocumentSections.duration(7, language: .japanese) == "7か月")
        #expect(DocumentSections.duration(12, language: .english) == "1 year")
    }

    // MARK: - 5. Duties

    @Test func theDutiesAsAChefAreTheListOfDuties() {
        #expect(answer("Welche Aufgaben hatte ich als Küchenchef?") == """
        Im Dokument steht unter „Berufliche Tätigkeiten“:
        • Leitung der Küche und Verantwortung für das Küchenteam
        • Entwicklung und Zubereitung anspruchsvoller Gourmetgerichte
        • Einkauf, Warenkontrolle und Menüplanung
        • Sicherstellung höchster Qualitäts- und Hygienestandards

        Im Dokument steht zu „Küchenchef“:
        • Titel: Sternekoch und Küchenchef
        """ + fromDocument)
        #expect(answer("What were my duties?", language: .english)?
            .hasPrefix("The document lists under “Berufliche Tätigkeiten”:\n• Leitung der Küche") == true)
        // The title right after the last job continues that job's entry.
        let after = cv.replacingOccurrences(of: "Titel: Sternekoch und Küchenchef\n", with: "")
            .replacingOccurrences(of: "Meersburg\t2006 - 2010\n", with: "Meersburg\t2006 - 2010\nTitel: Sternekoch und Küchenchef\n")
        let duties = answer("Welche Aufgaben hatte ich als Küchenchef?", source: after)
        #expect(duties?.hasPrefix("Im Dokument steht unter „Berufliche Tätigkeiten“:\n• Leitung der Küche") == true)
        #expect(duties?.contains("Im Dokument steht zu „Küchenchef“:\n• 2006 - 2010: Gourmetküche Lotti-Rocker, Meersburg Titel: Sternekoch und Küchenchef (unter „Berufserfahrung“)") == true)
        // Without a section of duties, the entries the question names.
        let noDuties = cv.components(separatedBy: "\nBerufliche Tätigkeiten")[0]
        #expect(answer("Welche Aufgaben hatte ich im Restaurant Zum Igel?", source: noDuties)?
            .hasPrefix("Im Dokument steht zu „Restaurant Zum Igel“:") == true)
    }

    // MARK: - 6. Personal details

    @Test func personalDetailsGivenAndMissing() {
        let expected = """
        Im Dokument stehen diese persönlichen Angaben: Name.
        Im Text des Dokuments fehlen: Geburtsdatum, Geburtsort, Adresse, Telefonnummer, E-Mail-Adresse, Staatsangehörigkeit, Familienstand, Führerschein, Sprachkenntnisse, Foto.
        """ + fromDocument
        #expect(answer("Welche Informationen über mich stehen nicht im Dokument?") == expected)
        #expect(answer("Welche konkreten persönlichen Angaben zu mir enthält das Dokument nicht?") == expected)
        #expect(answer("Which personal details about me are missing from the document?", language: .english)
                == "The document gives these personal details: name.\nNot in the document's text: date of birth, place of birth, address, phone number, email address, nationality, marital status, driving licence, languages, photo."
                + "\n\nThese details come straight from the document, not from the language model.")
        let other = """
        Persönliche Daten
        Name: Jonas von Halden
        Geburtsdatum: 14.03.1981
        Geburtsort: Lindau
        E-Mail-Adresse: igel@example.com
        Telefon: +49 7382 1234567
        Sprachkenntnisse
        Deutsch, Englisch
        """
        let found = DocumentSections.personalDetails(in: other)
        #expect(found == [.name, .birthDate, .birthPlace, .email, .phone, .languages])
        // Not about the person, or not about the document.
        #expect(!DocumentSections.asksPersonalDetails("fasse die persönlichen angaben im dokument zusammen."))
        #expect(!DocumentSections.asksPersonalDetails("welche informationen über mich hast du?"))
        // The app answered "who am I" questions before; with a document, these are the document's.
        let assistant = AppFacts.Assistant(appVersion: "3.6.13", modelName: "Qwen3.5 Vision 0.8B", modelMaker: "Alibaba",
                                           seesPictures: true, smallModel: true)
        for question in ["Welche Informationen über mich stehen nicht im Dokument?",
                         "Welche konkreten persönlichen Angaben zu mir enthält das Dokument nicht?",
                         "Liste alle drei Restaurants mit Standort und Beschäftigungszeitraum auf.",
                         "Welche deiner bisherigen Antworten waren möglicherweise falsch oder nicht vollständig durch das Dokument belegt? Überprüfe sie anhand des Dokuments."] {
            #expect(AppFacts.answer(for: question, assistant: assistant, language: .german) == nil, "\(question)")
            #expect(!TurnContext.asksForDocumentText(question), "\(question)")
        }
    }

    // MARK: - 7. Checking every earlier answer

    let selfCheck = "Welche deiner bisherigen Antworten waren möglicherweise falsch oder nicht vollständig durch das Dokument belegt? Überprüfe sie anhand des Dokuments."

    func checkAll(_ answers: [String], _ question: String? = nil, language: AppLanguage = .german) -> String? {
        DocumentCheck.answer(for: question ?? selfCheck, previousAnswers: answers, source: cv, language: language,
                             today: today, timeZone: berlin)
    }

    @Test func aCheckOfAllAnswersIsAsked() {
        for question in [selfCheck, "Sind deine bisherigen Antworten korrekt?", "Überprüfe alle deine Antworten.",
                         "Hast du dich irgendwo geirrt?", "Which of your previous answers were wrong? Check them against the document.",
                         "Check all your previous answers.", "Did you make any mistakes?",
                         "Quelles de tes réponses précédentes sont fausses ?", "¿Cuáles de tus respuestas anteriores son incorrectas?",
                         "Quali delle tue risposte precedenti sono sbagliate?", "Quais das suas respostas anteriores estão erradas?",
                         "Какие из твоих предыдущих ответов неверны?", "Які з твоїх попередніх відповідей неправильні?",
                         "Ποιες από τις προηγούμενες απαντήσεις σου είναι λάθος;", "これまでの回答に間違いはありますか？",
                         "지금까지의 답변 중 틀린 것이 있나요?", "你之前的回答有错吗？", "你之前嘅答案有冇錯？"] {
            #expect(DocumentCheck.asksToVerify(question), "\(question)")
            #expect(DocumentCheck.asksAboutAllAnswers(question), "\(question)")
        }
        // One answer, or no check at all.
        #expect(DocumentCheck.asksToVerify("Stimmen diese Angaben?") && !DocumentCheck.asksAboutAllAnswers("Stimmen diese Angaben?"))
        for question in ["Welche der Angaben im Lebenslauf sind am wichtigsten?", "Prüfe die Angaben im Dokument auf Rechtschreibfehler.",
                         "Which of the statements in the document are about schooling?", "Welche Antworten gibt das Dokument?"] {
            #expect(!DocumentCheck.asksToVerify(question), "\(question)")
        }
    }

    @Test func everyEarlierAnswerIsCheckedByNumber() {
        let own = answer("Liste alle drei Restaurants mit Standort und Beschäftigungszeitraum auf.") ?? ""
        let schools = """
        Hier sind die drei Restaurants mit Standort und Beschäftigungszeitraum:
        1. Kochakademie Lindau (1985 - 1989)
        2. Gymnasium für Kulinarik, Bregenz (1989 - 1993)
        3. Berufskolleg für Gastronomie, Konstanz (1993 - 1995)
        """
        let ten = "Insgesamt waren Sie 10 Jahre in den drei Restaurants beschäftigt."
        let swapped = "Ihr erstes Restaurant war das Restaurant Zum Igel in Lindau von 1985 bis 1989."
        let missing = "Für die Jahre 2006 bis 2010 enthält das Dokument keine Angaben."
        let check = checkAll([own, schools, ten, swapped, missing])
        #expect(check == """
        Ich habe die bisherigen Antworten mit dem Dokument verglichen:
        Antwort 2:
        • Stimmt: Kochakademie Lindau, 1985 - 1989: steht so im Dokument.
        • Stimmt nicht: Kochakademie Lindau: steht im Dokument unter „Schulbildung“, nicht als Arbeitsstelle.
        • Stimmt: Gymnasium für Kulinarik, Bregenz, 1989 - 1993: steht so im Dokument.
        • Stimmt nicht: Gymnasium für Kulinarik, Bregenz: steht im Dokument unter „Schulbildung“, nicht als Arbeitsstelle.
        • Stimmt: Berufskolleg für Gastronomie, Konstanz, 1993 - 1995: steht so im Dokument.
        • Stimmt nicht: Berufskolleg für Gastronomie, Konstanz: steht im Dokument unter „Schulbildung“, nicht als Arbeitsstelle.
        Antwort 3:
        • Stimmt nicht: „Insgesamt waren Sie 10 Jahre in den drei Restaurants beschäftigt“. Laut Dokument zusammen 12 Jahre (1998 - 2002, 2002 - 2006, 2006 - 2010).
        Antwort 4:
        • Stimmt nicht: Restaurant Zum Igel, 1985 bis 1989: Im Dokument steht 1998 - 2002. 1985 bis 1989 steht im Dokument bei Kochakademie Lindau.
        Antwort 5:
        • Stimmt nicht: „Für die Jahre 2006 bis 2010 enthält das Dokument keine Angaben“. Im Dokument steht dazu: 2006 - 2010: Gourmetküche Lotti-Rocker, Meersburg.
        Antworten, die die App selbst aus dem Dokument genommen hat: 1.

        Diesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell.
        """)
        // Its own check is not checked again; with nothing to compare, it says so.
        #expect(checkAll([own, check ?? ""]) == """
        In den bisherigen Antworten hat die App nichts gefunden, das sie selbst mit dem Dokument vergleichen kann.
        Antworten, die die App selbst aus dem Dokument genommen hat: 1.

        Diesen Abgleich hat die App selbst gemacht, nicht das Sprachmodell.
        """)
        #expect(checkAll([]) == nil)
        #expect(checkAll([ten], "Schreib mir eine Geschichte") == nil)
        let english = checkAll([schools, ten], "Which of your previous answers were wrong? Check them against the document.",
                               language: .english)
        #expect(english?.hasPrefix("I compared the earlier answers with the document:\nAnswer 1:\n") == true)
        #expect(english?.contains("• Not correct: Kochakademie Lindau: listed in the document under “Schulbildung”, not as a workplace.") == true)
        #expect(english?.contains("Answer 2:\n• Not correct: “Insgesamt waren Sie 10 Jahre in den drei Restaurants beschäftigt”. According to the document, 12 years in all") == true)
    }

    @Test func theNewChecksWorkOnOneAnswerToo() {
        func check(_ answer: String) -> String? {
            DocumentCheck.answer(for: "Stimmen diese Angaben?", previousAnswer: answer, source: cv, language: .german,
                                 today: today, timeZone: berlin)
        }
        #expect(check("Insgesamt war ich 12 Jahre in Restaurants beschäftigt.")?
            .contains("• Stimmt: „Insgesamt war ich 12 Jahre in Restaurants beschäftigt“. Laut Dokument zusammen 12 Jahre") == true)
        #expect(check("Insgesamt war ich von 1985 bis 2006 beschäftigt.")?
            .contains("• Stimmt nicht: „Insgesamt war ich von 1985 bis 2006 beschäftigt“. Unter „Berufserfahrung“ reicht das Dokument von 1998 bis 2010.") == true)
        #expect(check("Der Beschäftigungszeitraum 1989 - 1993 war am Gymnasium für Kulinarik in Bregenz.")?
            .contains("Gymnasium für Kulinarik: steht im Dokument unter „Schulbildung“, nicht als Arbeitsstelle.") == true)
        #expect(check("Ein Geburtsdatum ist im Dokument nicht angegeben.")?
            .contains("• Stimmt: „Ein Geburtsdatum ist im Dokument nicht angegeben“. Dazu steht im Dokument tatsächlich nichts.") == true)
        #expect(check("Der Name fehlt im Dokument.")?
            .contains("• Stimmt nicht: „Der Name fehlt im Dokument“. Im Dokument steht eine Angabe zu: Name.") == true)
        #expect(check("Zum Praktikum gibt es keine Angaben.")?
            .contains("Im Dokument steht dazu: 1996 - 1997: Restaurant Zum Igel, Konstanz.") == true)
        // Naming a real workplace too, or saying it was a school: fine.
        #expect(check("Nach der Kochakademie Lindau arbeitete ich im Restaurant Zum Igel in Lindau.")?.contains("Arbeitsstelle") != true)
        #expect(check("Ich habe die Kochakademie Lindau besucht.")?.contains("Arbeitsstelle") != true)
    }

    @Test func everyLanguageHasEveryPhrase() {
        for language in AppLanguage.allCases where language != .automatic {
            guard let sections = DocumentSections.phrases[language], let checks = DocumentCheck.sectionPhrases[language] else {
                Issue.record("\(language) has no phrases")
                continue
            }
            #expect(sections.details.count == DocumentSections.Detail.allCases.count, "\(language)")
            #expect(sections.list.contains("{headings}") && sections.first.contains("{headings}") && sections.last.contains("{headings}")
                    && sections.periods.contains("{headings}") && sections.total.contains("{total}")
                    && sections.overlap.contains("{sum}") && sections.overlap.contains("{union}")
                    && sections.countedYears.contains("{example}") && sections.countedYears.contains("{length}")
                    && sections.countedOpen.contains("{example}") && sections.given.contains("{list}")
                    && sections.missing.contains("{list}") && sections.quote.contains("{text}"), "\(language)")
            #expect(checks.answerLabel.contains("{number}") && checks.ownAnswers.contains("{numbers}")
                    && checks.total.contains("{total}") && checks.total.contains("{periods}") && checks.span.contains("{from}")
                    && checks.span.contains("{headings}") && checks.schoolAsWork.contains("{heading}")
                    && checks.periodOf.contains("{other}") && checks.missingWrong.contains("{entries}")
                    && checks.missingRight.contains("{quote}") && checks.detailGiven.contains("{details}")
                    && checks.marked.contains("{mark}"), "\(language)")
            let all = [sections.list, sections.first, sections.last, sections.periods, sections.total, sections.overlap,
                       sections.countedYears, sections.countedMonths, sections.countedOpen, sections.given, sections.missing,
                       sections.noneGiven, sections.noneMissing, checks.introAll, checks.nothingFound, checks.total,
                       checks.span, checks.schoolAsWork, checks.missingWrong, checks.missingRight]
                + sections.details
            #expect(!all.joined().contains("\u{2013}") && !all.joined().contains("\u{2014}"), "\(language)")
            #expect(!DocumentSections.duration(40, language: language).isEmpty, "\(language)")
        }
    }
}
