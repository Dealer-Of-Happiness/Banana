//
//  ToolsDatesTests.swift
//  AIGoodbyeTests
//
//  Calendar questions the app answers from the clock (`Tools.Dates`), and
//  unit conversions (`Tools.Units`). "Now" is Monday, 21 December 2026,
//  11:18 in Berlin throughout.
//

import Testing
import Foundation
@testable import AIGoodbye

struct ToolsDatesTests {

    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    private var now: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 11, minute: 18))!
    }

    private func result(_ question: String, _ language: AppLanguage = .german) -> ToolResult? {
        Tools.result(for: question, language: language, now: now, timeZone: berlin)
    }

    private func sentence(_ question: String, _ language: AppLanguage = .german) -> String? {
        result(question, language)?.sentence
    }

    /// The sentence with plain spaces: French, Russian and Ukrainian set
    /// a no-break space between a number and what it counts.
    private func plain(_ question: String, _ language: AppLanguage) -> String? {
        sentence(question, language)?.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    // MARK: - Days until and between

    @Test func daysUntilANamedDay() throws {
        let christmas = try #require(result("Wie viele Tage sind es noch bis Weihnachten?"))
        #expect(christmas.tool == .dates)
        #expect(christmas.answersWholeQuestion)
        #expect(christmas.input == "2026-12-21 → 2026-12-25")
        #expect(christmas.sentence == "Noch 4 Tage bis Weihnachten (25. Dezember 2026).")
        #expect(christmas.answer.hasSuffix("Das hat die App selbst berechnet, nicht das Sprachmodell."))
        #expect(sentence("How many days until Christmas?", .english) == "Christmas Day (December 25, 2026) is in 4 days.")
        #expect(sentence("Wie lange noch bis Silvester?") == "Noch 10 Tage bis Silvester (31. Dezember 2026).")
        #expect(sentence("How many days until New Year?", .english) == "New Year's Day (January 1, 2027) is in 11 days.")
        #expect(sentence("Wie viele Tage bis Heiligabend?") == "Noch 3 Tage bis Heiligabend (24. Dezember 2026).")
        // A named day that has passed this year is next year's.
        #expect(sentence("Wie viele Tage bis Halloween?") == "Noch 314 Tage bis Halloween (31. Oktober 2027).")
    }

    @Test func daysUntilADate() {
        #expect(sentence("Wie viele Tage bis zum 1. Mai?") == "Noch 131 Tage bis zum 1. Mai 2027.")
        #expect(sentence("Wie viele Tage bis zum 24.12.?") == "Noch 3 Tage bis zum 24. Dezember 2026.")
        #expect(sentence("How many days until March 1st?", .english) == "March 1, 2027 is in 70 days.")
        #expect(sentence("Wie viele Tage bis zum 21.12.2026?") == "21. Dezember 2026: Das ist heute.")
        #expect(sentence("Wie viele Tage seit dem 1.1.2020?") == "Seit 1. Januar 2020: 2.546 Tage.")
        #expect(sentence("How many days since January 1, 2026?", .english) == "354 days since January 1, 2026.")
    }

    @Test func daysBetweenTwoDates() throws {
        let between = try #require(result("Wie viele Tage liegen zwischen dem 1.3.2026 und dem 24.12.2026?"))
        #expect(between.sentence == "Vom 1. März 2026 bis zum 24. Dezember 2026: 298 Tage.")
        #expect(between.input == "2026-03-01 → 2026-12-24")
        #expect(between.answersWholeQuestion)
        #expect(sentence("How many days between March 1, 2026 and December 24, 2026?", .english)
                == "From March 1, 2026 to December 24, 2026: 298 days.")
        // Over the turn of the year: the second date follows the first.
        #expect(sentence("Wie viele Tage sind es vom 20.12. bis zum 5.1.?")
                == "Vom 20. Dezember 2026 bis zum 5. Januar 2027: 16 Tage.")
        #expect(sentence("Wie viele Tage sind es von heute bis Ostern?")
                == "Vom 21. Dezember 2026 bis zum 28. März 2027: 97 Tage.")
        // 2028 is a leap year.
        #expect(sentence("Wie viele Tage liegen zwischen dem 28.2.2028 und dem 1.3.2028?")
                == "Vom 28. Februar 2028 bis zum 1. März 2028: 2 Tage.")
    }

    @Test func ambiguousAndImpossibleDates() {
        // March or April? The app does not guess.
        #expect(result("How many days until 03/04/2027?", .english) == nil)
        #expect(sentence("How many days until 12/25/2027?", .english) == "December 25, 2027 is in 369 days.")
        #expect(sentence("Wie viele Tage bis zum 03/04/2027?") == "Noch 103 Tage bis zum 3. April 2027.")
        #expect(result("Wie viele Tage bis zum 31.6.2027?") == nil)
        #expect(result("Welcher Wochentag ist der 30.2.2027?") == nil)
    }

    // MARK: - A date plus or minus a span

    @Test func dateSomeTimeOn() throws {
        let later = try #require(result("Welches Datum ist in 45 Tagen?"))
        #expect(later.sentence == "Heute (21. Dezember 2026) plus 45 Tage: Donnerstag, 4. Februar 2027.")
        #expect(later.input == "2026-12-21 + P45D")
        #expect(later.answersWholeQuestion)
        #expect(sentence("What date is it in 45 days?", .english) == "Today (December 21, 2026) plus 45 days: Thursday, February 4, 2027.")
        #expect(sentence("Welcher Tag ist 90 Tage nach dem 1.3.2026?") == "1. März 2026 plus 90 Tage: Samstag, 30. Mai 2026.")
        #expect(sentence("3 Wochen vor dem 24.12.2026") == "24. Dezember 2026 minus 3 Wochen: Donnerstag, 3. Dezember 2026.")
        #expect(sentence("Was ist heute plus 100 Tage?") == "Heute (21. Dezember 2026) plus 100 Tage: Mittwoch, 31. März 2027.")
        #expect(sentence("24.12.2026 + 3 Wochen") == "24. Dezember 2026 plus 3 Wochen: Donnerstag, 14. Januar 2027.")
        #expect(sentence("Welches Datum war vor 100 Tagen?") == "Heute (21. Dezember 2026) minus 100 Tage: Samstag, 12. September 2026.")
        #expect(sentence("What was the date 2 weeks ago?", .english) == "Today (December 21, 2026) minus 2 weeks: Monday, December 7, 2026.")
        #expect(sentence("Welches Datum ist in einem Monat?") == "Heute (21. Dezember 2026) plus 1 Monat: Donnerstag, 21. Januar 2027.")
        // The end of a month: a month after 31 January is the last of February.
        #expect(sentence("Welches Datum ist einen Monat nach dem 31.1.2027?") == "31. Januar 2027 plus 1 Monat: Sonntag, 28. Februar 2027.")
    }

    @Test func aSpanInASentenceIsNoQuestion() {
        #expect(result("In drei Wochen fahre ich nach Lindau.") == nil)
        #expect(result("Ich war vor 2 Jahren in Bregenz.") == nil)
    }

    // MARK: - Weekdays and weeks

    @Test func weekdayOfADate() throws {
        let eve = try #require(result("Welcher Wochentag ist der 24.12.2026?"))
        #expect(eve.sentence == "Der 24. Dezember 2026 ist ein Donnerstag.")
        #expect(eve.answersWholeQuestion)
        #expect(eve.input == "2026-12-24")
        #expect(sentence("What day of the week was July 4, 1976?", .english) == "July 4, 1976 was a Sunday.")
        #expect(sentence("Welcher Wochentag war der 9.11.1989?") == "Der 9. November 1989 war ein Donnerstag.")
        #expect(sentence("Auf welchen Wochentag fällt Weihnachten 2027?") == "Weihnachten: Samstag, 25. Dezember 2027.")
        // "What day is it today?" stays with the answer the app already has.
        #expect(result("Welcher Tag ist heute?") == nil)
        #expect(DocumentAnswers.asksForToday("Welcher Tag ist heute?"))
    }

    @Test func whenIsANamedDay() {
        #expect(sentence("Wann ist Ostern 2027?") == "Ostersonntag: Sonntag, 28. März 2027.")
        #expect(sentence("Wann ist Ostern?") == "Ostersonntag: Sonntag, 28. März 2027.")
        #expect(sentence("When is Easter 2027?", .english) == "Easter Sunday: Sunday, March 28, 2027.")
        // The same words around another question: left to the model.
        #expect(result("Wann ist Ostern entstanden?") == nil)
    }

    @Test func easterDates() {
        #expect(Tools.Dates.easter(2024) == Tools.Dates.Day(year: 2024, month: 3, day: 31))
        #expect(Tools.Dates.easter(2025) == Tools.Dates.Day(year: 2025, month: 4, day: 20))
        #expect(Tools.Dates.easter(2026) == Tools.Dates.Day(year: 2026, month: 4, day: 5))
        #expect(Tools.Dates.easter(2027) == Tools.Dates.Day(year: 2027, month: 3, day: 28))
        #expect(Tools.Dates.easter(2038) == Tools.Dates.Day(year: 2038, month: 4, day: 25))
        #expect(Tools.Dates.orthodoxEaster(2024) == Tools.Dates.Day(year: 2024, month: 5, day: 5))
        #expect(Tools.Dates.orthodoxEaster(2025) == Tools.Dates.Day(year: 2025, month: 4, day: 20))
        #expect(Tools.Dates.orthodoxEaster(2026) == Tools.Dates.Day(year: 2026, month: 4, day: 12))
        #expect(Tools.Dates.orthodoxEaster(2027) == Tools.Dates.Day(year: 2027, month: 5, day: 2))
    }

    @Test func calendarWeek() throws {
        let week = try #require(result("Welche Kalenderwoche haben wir?"))
        #expect(week.sentence == "Der 21. Dezember 2026 liegt in Kalenderwoche 52 des Jahres 2026 (ISO 8601).")
        #expect(week.answersWholeQuestion)
        #expect(sentence("In welcher KW liegt der 24.12.2026?") == "Der 24. Dezember 2026 liegt in Kalenderwoche 52 des Jahres 2026 (ISO 8601).")
        #expect(sentence("What week number is it?", .english) == "December 21, 2026 is in week 52 of 2026 (ISO 8601).")
        // 1 January 2027 is a Friday: still week 53 of 2026.
        #expect(sentence("In welcher Kalenderwoche liegt der 1.1.2027?") == "Der 1. Januar 2027 liegt in Kalenderwoche 53 des Jahres 2026 (ISO 8601).")
        // Kilowatts are not a calendar week.
        #expect(result("Wie viel sind 5 kW in PS?") == nil)
    }

    // MARK: - The time elsewhere

    @Test func timeInAnotherCity() throws {
        let tokyo = try #require(result("Wie spät ist es in Tokio?"))
        #expect(tokyo.tool == .dates)
        #expect(tokyo.input == "Asia/Tokyo")
        #expect(tokyo.answersWholeQuestion)
        #expect(tokyo.sentence.hasPrefix("In Tokio ist es jetzt Montag, 21. Dezember 2026"))
        #expect(tokyo.sentence.contains("19:18"))
        #expect(tokyo.sentence.hasSuffix("(UTC+9)."))
        let newYork = try #require(sentence("What time is it in New York?", .english))
        #expect(newYork.hasPrefix("In New York it is now Monday, December 21, 2026"))
        #expect(newYork.contains("5:18"))
        #expect(newYork.hasSuffix("(UTC\u{2212}5)."))
        // A city that is not its zone's own: München keeps Berlin's time.
        let munich = try #require(result("Wie viel Uhr ist es jetzt in München?"))
        #expect(munich.input == "Europe/Berlin")
        #expect(munich.sentence.contains("In München ist es jetzt"))
        #expect(munich.sentence.contains("11:18"))
        // India is half an hour off.
        #expect(sentence("Wie spät ist es in Indien?")?.hasSuffix("(UTC+5:30).") == true)
    }

    @Test func timeInEveryLanguage() {
        let questions: [(String, AppLanguage, String)] = [
            ("Quelle heure est-il à Tokyo ?", .french, "Asia/Tokyo"), ("¿Qué hora es en Tokio?", .spanish, "Asia/Tokyo"),
            ("Che ore sono a Tokyo?", .italian, "Asia/Tokyo"), ("Que horas são em Tóquio?", .portuguese, "Asia/Tokyo"),
            ("Который час в Москве?", .russian, "Europe/Moscow"), ("Котра година у Києві?", .ukrainian, "Europe/Kiev"),
            ("Τι ώρα είναι στο Τόκιο;", .greek, "Asia/Tokyo"), ("東京は今何時？", .japanese, "Asia/Tokyo"),
            ("뉴욕은 지금 몇 시야?", .korean, "America/New_York"), ("纽约现在几点？", .mandarin, "America/New_York"),
            ("紐約而家幾點？", .cantonese, "America/New_York"),
        ]
        for (question, language, zone) in questions {
            let found = result(question, language)
            // The zone's name changed with the city's spelling; either is it.
            #expect(found?.input.replacingOccurrences(of: "Kyiv", with: "Kiev") == zone, "\(question)")
            #expect(found?.answersWholeQuestion == true, "\(question)")
        }
    }

    @Test func timeQuestionsTheAppLeavesAlone() throws {
        // No zone for an invented town, none for a country with many.
        #expect(result("Wie spät ist es in Entenhausen?") == nil)
        #expect(result("What time is it in Australia?", .english) == nil)
        #expect(result("Wie spät ist es?") == nil)
        #expect(result("Wie spät ist es in 2 Stunden?") == nil)
        // More is asked than the time: a fact for the model.
        let more = try #require(result("Wie spät ist es in Lindau und wie ist das Wetter dort?"))
        #expect(!more.answersWholeQuestion)
        #expect(more.modelFact.contains("In Lindau ist es jetzt"))
    }

    @Test func zoneOffsets() {
        let winter = now
        #expect(Tools.Zones.offset(of: TimeZone(identifier: "Asia/Kolkata")!, at: winter) == "UTC+5:30")
        #expect(Tools.Zones.offset(of: TimeZone(identifier: "America/New_York")!, at: winter) == "UTC\u{2212}5")
        #expect(Tools.Zones.offset(of: TimeZone(identifier: "UTC")!, at: winter) == "UTC")
        #expect(Tools.Zones.place(named: "münchen", language: .english)?.zone.identifier == "Europe/Berlin")
        #expect(Tools.Zones.place(named: "Sao Paulo", language: .german)?.zone.identifier == "America/Sao_Paulo")
        #expect(Tools.Zones.place(named: "niederlanden", language: .german)?.name == "Niederlande")
        #expect(Tools.Zones.place(named: "москве", language: .russian)?.name == "Москва")
        #expect(Tools.Zones.place(named: "usa", language: .english) == nil)
    }

    // MARK: - The other languages

    @Test func countdownInEveryLanguage() {
        #expect(plain("Combien de jours jusqu'à Noël ?", .french) == "Noël (25 décembre 2026) : dans 4 jours.")
        #expect(sentence("¿Cuántos días faltan para Navidad?", .spanish) == "Navidad (25 de diciembre de 2026): dentro de 4 días.")
        #expect(sentence("Quanti giorni mancano a Natale?", .italian) == "Natale (25 dicembre 2026): tra 4 giorni.")
        #expect(sentence("Quantos dias faltam para o Natal?", .portuguese) == "Natal (25 de dezembro de 2026): daqui a 4 dias.")
        // Asked in Russian, Christmas is 7 January; in Ukrainian, 25 December.
        #expect(plain("Сколько дней до Рождества?", .russian) == "Рождество (7 января 2027 г.): через 17 дней.")
        #expect(plain("Скільки днів до Різдва?", .ukrainian) == "Різдво (25 грудня 2026 р.): через 4 дні.")
        #expect(plain("Когда Пасха?", .russian) == "Пасха: воскресенье, 2 мая 2027 г.")
        #expect(sentence("Πόσες μέρες μέχρι τα Χριστούγεννα;", .greek) == "Χριστούγεννα (25 Δεκεμβρίου 2026): σε 4 ημέρες.")
        #expect(sentence("クリスマスまであと何日？", .japanese) == "クリスマス（2026年12月25日）まであと4日です。")
        #expect(sentence("크리스마스까지 며칠 남았어?", .korean) == "크리스마스(2026년 12월 25일)까지 4일 남았습니다.")
        #expect(sentence("距离圣诞节还有多少天？", .mandarin) == "距离圣诞节（2026年12月25日）还有4天。")
        #expect(sentence("仲有幾多日到聖誕節？", .cantonese) == "距離聖誕節（2026年12月25日）仲有4日。")
        for (question, language) in [("距离圣诞节还有多少天？", AppLanguage.mandarin), ("仲有幾多日到聖誕節？", .cantonese),
                                     ("크리스마스까지 며칠 남았어?", .korean), ("クリスマスまであと何日？", .japanese)] {
            #expect(result(question, language)?.answersWholeQuestion == true, "\(question)")
        }
    }

    @Test func partOfALargerRequest() throws {
        let more = try #require(result("Wie viele Tage bis Weihnachten und was soll ich meiner Mutter schenken?"))
        #expect(!more.answersWholeQuestion)
        #expect(more.sentence == "Noch 4 Tage bis Weihnachten (25. Dezember 2026).")
        #expect(more.modelFact == "Die App hat das exakt berechnet: Noch 4 Tage bis Weihnachten (25. Dezember 2026). Übernimm dieses Ergebnis unverändert und rechne nicht selbst nach.")
    }

    @Test func oneDayIsSingular() {
        #expect(sentence("Wie viele Tage bis morgen?") == "Noch 1 Tag bis zum 22. Dezember 2026.")
        #expect(sentence("How many days until tomorrow?", .english) == "December 22, 2026 is in 1 day.")
        #expect(sentence("Welcher Tag ist morgen?") == "Der 22. Dezember 2026 ist ein Dienstag.")
        #expect(sentence("Wann ist Weihnachten dieses Jahr?") == "Weihnachten: Freitag, 25. Dezember 2026.")
    }

    @Test func everydayMessagesGetNoTool() {
        let messages = [
            "Hallo, wie geht es dir?", "Schreib mir eine E-Mail an Jonas von Halden wegen des Termins am 24.12.",
            "Ich bin am 14.03.1981 geboren.", "Was hältst du von 5G?", "Mein Zug fährt um 14:30 ab.",
            "Kannst du mir 3 Ideen für ein Geschenk geben?", "Übersetze 'in 3 Tagen' ins Englische",
            "Wie lange dauert ein Flug nach Tokio?", "Wann ist der beste Zeitpunkt, um nach Japan zu reisen?",
            "Was ist der Unterschied zwischen iPhone 15 und 16?", "Erkläre mir die Formel a^2 + b^2 = c^2",
            "Ich wiege 80 kg und bin 1,80 m groß.", "Ich brauche 2 Stunden in die Stadt", "Wie viele Tage hat der Februar?",
            "Morgen ist der 22.12., oder?", "Was machst du heute?", "Erzähl mir etwas über Weihnachten",
            "Wann ist der Termin am 24.12.2026?", "Rechne mit dem Schlimmsten", "Version 3.6.17 ist da!",
            "Ruf mich an: 0151 2345678", "Der Kurs stieg um 5 % auf 120 €.", "Es sind 30 Grad in Lindau",
            "Ich fahre 100 km in die Berge", "Wie viel wiegt 1 l Wasser in kg?", "Zeit in Anspruch nehmen",
            "Schreib eine Geschichte über die Tage bis Weihnachten",
        ]
        for message in messages {
            #expect(result(message) == nil, "\(message)")
        }
        let english = [
            "The meeting is in 2 weeks.", "What is the capital of France?", "How many people live in Tokyo?",
            "How long is the Great Wall?", "When is the next full moon?", "What time is it in the kitchen?",
            "I had the time of my life in Paris", "Call me at 555-1234", "My flight is on March 5", "Write 3 haiku about May",
            "Is 5 out of 10 a good score", "See you in a week!", "I ran 5 km in 30 min today",
        ]
        for message in english {
            #expect(result(message, .english) == nil, "\(message)")
        }
    }

    @Test func automaticLanguageIsResolved() {
        // As the chat does it: the language the message is written in.
        let found = Tools.result(for: "Wie viele Tage sind es noch bis Weihnachten?", language: .automatic, now: now, timeZone: berlin)
        #expect(found?.language == .german)
        #expect(found?.sentence == "Noch 4 Tage bis Weihnachten (25. Dezember 2026).")
    }
}

struct ToolsUnitsTests {

    private func result(_ question: String, _ language: AppLanguage = .german) -> ToolResult? {
        Tools.result(for: question, language: language)
    }

    /// With plain spaces: some languages set a no-break space between a
    /// number and its unit.
    private func sentence(_ question: String, _ language: AppLanguage = .german) -> String? {
        result(question, language)?.sentence.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func lengthAndMass() throws {
        let miles = try #require(result("Wie viel sind 5 Meilen in Kilometern?"))
        #expect(miles.tool == .units)
        #expect(miles.input == "5 mi → km")
        #expect(miles.answersWholeQuestion)
        #expect(miles.sentence == "5 Meilen = 8,04672 Kilometer.")
        #expect(miles.answer.hasSuffix("Das hat die App selbst berechnet, nicht das Sprachmodell."))
        #expect(sentence("5 km in miles", .english) == "5 kilometers ≈ 3.10686 miles.")
        #expect(sentence("Wie viele Kilometer sind 5 Meilen?") == "5 Meilen = 8,04672 Kilometer.")
        #expect(sentence("how many feet are 2 metres", .english) == "2 meters ≈ 6.56168 feet.")
        #expect(sentence("how many feet in a mile", .english) == "1 mile = 5,280 feet.")
        #expect(sentence("12 inch in cm", .english) == "12 inches = 30.48 centimeters.")
        #expect(sentence("5 in in cm", .english) == "5 inches = 12.7 centimeters.")
        #expect(sentence("70 kg in lbs") == "70 Kilogramm ≈ 154,3236 Pfund.")
        #expect(sentence("8 oz in g", .english) == "8 ounces ≈ 226.7962 grams.")
    }

    @Test func temperature() {
        #expect(sentence("100 °F in °C") == "100 Grad Fahrenheit ≈ 37,7778 Grad Celsius.")
        #expect(sentence("30 Grad in Fahrenheit") == "30 Grad Celsius = 86 Grad Fahrenheit.")
        #expect(sentence("0 °C in K") == "0 Grad Celsius = 273,15 Kelvin.")
        // The one temperature both scales agree on.
        let cold = sentence("-40 °C in °F")
        #expect(cold?.contains("40 Grad Celsius = ") == true)
        #expect(cold?.hasSuffix("40 Grad Fahrenheit.") == true)
        #expect(result("-40 °C in °F")?.input == "-40 °C → °F")
    }

    @Test func volumeSpeedAreaDataAndTime() {
        #expect(sentence("5 gallons in liters", .english) == "5 gallons (US) ≈ 18.9271 liters.")
        // "oz" before a volume is the fluid ounce.
        #expect(sentence("8 oz in ml", .english) == "8 fluid ounces (US) ≈ 236.5882 milliliters.")
        #expect(sentence("100 km/h in mph") == "100 Kilometer pro Stunde ≈ 62,1371 Meilen pro Stunde.")
        #expect(sentence("1 Hektar in Quadratmeter") == "1 Hektar = 10.000 Quadratmeter.")
        #expect(sentence("1 m² in ft²", .english) == "1 square meter ≈ 10.7639 square feet.")
        #expect(sentence("2,5 GB in MB") == "2,5 Gigabyte = 2.500 Megabyte.")
        #expect(sentence("1 GiB in MB", .english)?.hasSuffix("≈ 1,073.7418 megabytes.") == true)
        #expect(sentence("90 Minuten in Stunden") == "90 Minuten = 1,5 Stunden.")
        #expect(sentence("Wie viele Sekunden hat ein Tag?") == "1 Tag = 86.400 Sekunden.")
        #expect(sentence("3 Tage in Stunden") == "3 Tage = 72 Stunden.")
        #expect(sentence("2 Wochen in Tagen") == "2 Wochen = 14 Tage.")
        #expect(sentence("1000 Stunden in Tagen") == "1.000 Stunden ≈ 41,6667 Tage.")
        // "m" before hours is minutes.
        #expect(sentence("90 m in h") == "90 Minuten = 1,5 Stunden.")
    }

    @Test func numbersAsTheLanguageWritesThem() {
        #expect(sentence("1.500 m in km") == "1.500 Meter = 1,5 Kilometer.")
        #expect(sentence("1,500 m in km", .english) == "1,500 meters = 1.5 kilometers.")
        #expect(sentence("2,5 km in m") == "2,5 Kilometer = 2.500 Meter.")
    }

    @Test func everyLanguage() {
        #expect(sentence("combien font 5 miles en kilomètres ?", .french) == "5 miles = 8,04672 kilomètres.")
        #expect(sentence("5 millas a kilómetros", .spanish) == "5 millas = 8,04672 kilómetros.")
        #expect(sentence("5 miglia in chilometri", .italian) == "5 miglia = 8,04672 chilometri.")
        #expect(sentence("5 milhas em quilômetros", .portuguese) == "5 milhas = 8,04672 quilômetros.")
        #expect(sentence("5 миль в километрах", .russian) == "5 миль = 8,04672 километра.")
        #expect(sentence("5 миль у кілометрах", .ukrainian) == "5 миль = 8,04672 кілометра.")
        #expect(sentence("5 μίλια σε χιλιόμετρα", .greek) == "5 μίλια = 8,04672 χιλιόμετρα.")
        #expect(sentence("5マイルは何キロメートル", .japanese) == "5マイル = 8.04672キロメートル。")
        #expect(sentence("5마일은 몇 킬로미터", .korean) == "5마일 = 8.04672킬로미터.")
        #expect(sentence("5英里等于多少公里", .mandarin) == "5英里 = 8.04672公里。")
        #expect(result("5英里等於幾多公里", .cantonese)?.input == "5 mi → km")
    }

    @Test func whatIsNoConversion() throws {
        for message in ["Ich laufe 5 km in 30 min", "5 km in kg", "5 km in km", "Das Auto fährt 100 km in einer Stunde",
                        "Platz 3 in der Liga", "2 in 1", "Ich habe 5 kg abgenommen"] {
            #expect(result(message) == nil, "\(message)")
        }
        let more = try #require(result("5 km in Meilen, und wie lange brauche ich zu Fuß?"))
        #expect(!more.answersWholeQuestion)
        #expect(more.sentence == "5 Kilometer ≈ 3,10686 Meilen.")
    }

    @Test func rounding() {
        #expect(Tools.Units.rounded(8.04672).rounded == false)
        #expect(Tools.Units.rounded(8.046720000000001).digits == 5)
        #expect(Tools.Units.rounded(37.77777777777778).value == 37.7778)
        #expect(Tools.Units.rounded(37.77777777777778).rounded)
        #expect(Tools.Units.rounded(0.000001).rounded == false)
        #expect(Tools.Units.rounded(12345.678).value == 12345.678)
        #expect(Tools.Units.rounded(0).digits == 0)
    }
}
