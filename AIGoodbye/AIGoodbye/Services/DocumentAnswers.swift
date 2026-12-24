//
//  DocumentAnswers.swift
//  AIGoodbye
//
//  Answers the app works out itself: from a document's birth date, ages at
//  any date and the birthday; from its entries, when and where (see
//  `DocumentLookup`); and what day it is.
//
//  With a CV in the chat, "Wie alt bin ich?" got "Sie sind 60 Jahre alt"
//  from the smallest model: it took 2024 for today and still subtracted
//  wrong. 3.6.11 answered that itself, but only for today: asked the age
//  on a New Year's Day, the model was six years off; it answered "... Jahre
//  und 15 Monate" when the question also asked for the birth date, called
//  the birth month "nicht spezifiziert" right after quoting the full
//  date, and for one year in childhood gave two ages decades too high,
//  over its own working that came to the right one. The birth date is in
//  the document and every other date is in the question or the turn
//  before, so the app does the arithmetic and says where the numbers come
//  from.
//

import Foundation

nonisolated enum DocumentAnswers {

    /// The app's own answer to `question` about the chat's documents, or
    /// nil for the model to answer.
    ///
    /// - Parameters:
    ///   - previousQuestions: the user's earlier messages, the latest first
    ///     ("Wie alt war ich da?" after a question with a year in it).
    ///   - previousAnswer: the answer just before.
    ///   - knownNames: the user's word list, for "Ist X ein Ort oder mein
    ///     Künstlername?" (see `NameCheck`).
    static func answer(for question: String, source: String, previousQuestions: [String] = [],
                       previousAnswer: String? = nil, knownNames: [String] = [], language: AppLanguage,
                       today: Date = Date(), timeZone: TimeZone = .current) -> String? {
        let asked = withoutAttachmentLabel(question)
        if asksAge(asked) {
            return ageAnswer(question: asked, source: source, previousQuestions: previousQuestions,
                             previousAnswer: previousAnswer, language: language, today: today, timeZone: timeZone)
        }
        if asksBirthDate(asked), let birth = birth(in: source, timeZone: timeZone) {
            let phrases = Phrases.for(language)
            // "In welchem Monat habe ich Geburtstag? Antworte nur mit dem
            // Monatsnamen.": the month first, then where it comes from.
            var lead = ""
            if asked.lowercased().range(of: monthPattern, options: .regularExpression) != nil {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: language == .automatic ? "en" : language.rawValue)
                formatter.timeZone = timeZone
                formatter.dateFormat = "LLLL"
                lead = formatter.string(from: birth.date) + ([.japanese, .mandarin, .cantonese, .traditionalChinese].contains(language) ? "。" : ".") + "\n\n"
            }
            return lead + phrases.birth.replacingOccurrences(of: "{birth}", with: longDate(birth.date, language: language, timeZone: timeZone))
                + "\n\n" + phrases.fromDocument
        }
        // "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?": the
        // model called a name the document says is made up a real place.
        // "Ist es nachweislich ein realer Ort?" can mean the name the
        // message before asked about.
        if let named = NameCheck.answer(for: asked, source: source, knownNames: knownNames, language: language,
                                        previousQuestions: previousQuestions) {
            return named
        }
        // "Was steht in diesem Dokument über AiGoodbye?": the model said
        // nothing, though the document's last line names the app.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if let about = DocumentLookup.aboutAnswer(for: asked, source: source, language: language,
                                                  currentYear: calendar.component(.year, from: today)) {
            return about
        }
        // Sections as a whole: lists, the first and the last job, their
        // total, the personal details given (see `DocumentSections`).
        if let sections = DocumentSections.answer(for: asked, source: source, language: language,
                                                  today: today, timeZone: timeZone) {
            return sections
        }
        return DocumentLookup.answer(for: asked, source: source, previousQuestions: previousQuestions,
                                     previousAnswer: previousAnswer, language: language, today: today, timeZone: timeZone)
    }

    /// A question for the month alone.
    private static let monthPattern =
        #"\b(monat\w*|month|mois|mes|mese|mês|месяц\w*|місяц\w*|μήνα)\b|何月|몇 월|哪个月|哪個月|几月|幾月|邊個月"#

    // MARK: - Age

    /// "Wie alt bin ich?", "Wie alt war ich 1993?", "War ich 1990 30 Jahre
    /// alt?", "How old is he?": the age of the person a document is about.
    static func asksAge(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard lower.count <= 400 else { return false }
        return lower.range(of: agePattern, options: .regularExpression) != nil
    }

    private static let agePattern =
        #"wie alt (bin|war|wäre|wurde|werde) (ich|er|sie)|wie alt ist (er|sie|die person|der bewerber|die bewerberin|der kandidat|die kandidatin)|\b(war|bin|wäre) (ich|er|sie)\b[^?.!]{0,40}\b\d{1,3} jahre alt\b|\bmein alter\b|how old (am|was|will) (i|he|she)|how old is (he|she|the (person|applicant|candidate))|\b(was|am|were) (i|he|she)\b[^?.!]{0,40}\b\d{1,3} years old\b|\bmy age\b|quel âge (ai-je|j'ai|avais-je|j'avais|a-t-il|a-t-elle|avait-il|avait-elle|a la personne)|cuántos años (tengo|tenía|tiene|tenía)|\bmi edad\b|quanti anni (ho|avevo|ha|aveva)\b|la mia età|quantos anos (eu )?(tenho|tinha|tem|ele tem|ela tem)|minha idade|сколько (мне|ему|ей)( было)? лет|мой возраст|скільки (мені|йому|їй)( було)? років|мій вік|πόσων χρονών (είμαι|ήμουν|είναι|ήταν)|πόσο χρονών|η ηλικία μου|何歳|何才|年齢は|몇 살|나이가|几岁|幾歲|多大了|年龄|年齡"#

    /// The answer, when the documents give exactly one birth date; nil
    /// otherwise (the model answers, and dates it makes up are marked).
    static func ageAnswer(question: String = "", source: String, previousQuestions: [String] = [],
                          previousAnswer: String? = nil, language: AppLanguage, today: Date = Date(),
                          timeZone: TimeZone = .current) -> String? {
        guard let birth = birth(in: source, timeZone: timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let phrases = Phrases.for(language)
        func age(at date: Date) -> Int { calendar.dateComponents([.year], from: birth.date, to: date).year ?? 0 }
        func long(_ date: Date) -> String { longDate(date, language: language, timeZone: timeZone) }
        func fill(_ template: String, _ values: [String: String]) -> String {
            values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }

        var sentences = [fill(phrases.birth, ["birth": long(birth.date)])]
        var aim = target(for: question, previousQuestions: previousQuestions, previousAnswer: previousAnswer,
                         birth: birth.key)
        // "Wie alt war ich, als ich das Praktikum in Halifax gemacht habe?":
        // the years the document gives what the question names.
        if aim == .unknown, let years = DocumentLookup.years(named: question, source: source,
                                                             currentYear: calendar.component(.year, from: today)) {
            aim = .years(years)
        }
        switch aim {
        case .today:
            let years = age(at: today)
            guard (0...130).contains(years) else { return nil }
            sentences.append(fill(phrases.today, ["today": long(today), "age": String(years)]))
        case .day(let parts):
            guard let date = calendar.date(from: parts) else { return nil }
            if date < birth.date {
                sentences.append(fill(phrases.beforeBirth, ["when": long(date)]))
            } else {
                sentences.append(fill(phrases.onDate, ["date": long(date), "age": String(age(at: date))]))
            }
        case .years(let years):
            let born = birth.key.year
            let label = { (year: Int) in phrases.yearLabel(year) }
            let newYear = birth.key.month == 1 && birth.key.day == 1
            if years.upperBound < born {
                let when = years.count == 1 ? label(years.lowerBound) : label(years.lowerBound) + " - " + label(years.upperBound)
                sentences.append(fill(phrases.beforeBirth, ["when": when]))
            } else if years.count == 1, years.lowerBound == born {
                sentences.append(fill(phrases.birthYear, ["year": label(born)]))
            } else if years.count == 1 {
                let year = years.lowerBound
                if newYear {
                    sentences.append(fill(phrases.wholeYear, ["year": label(year), "age": String(year - born)]))
                } else {
                    guard let birthday = calendar.date(from: DateComponents(year: year, month: birth.key.month, day: birth.key.day)),
                          let dayBefore = calendar.date(byAdding: .day, value: -1, to: birthday) else { return nil }
                    sentences.append(fill(phrases.inYear, [
                        "year": label(year), "dayBefore": dayMonth(dayBefore, language: language, timeZone: timeZone),
                        "before": String(year - born - 1), "birthday": dayMonth(birthday, language: language, timeZone: timeZone),
                        "after": String(year - born),
                    ]))
                }
            } else {
                let first = max(years.lowerBound, born)
                let lowest = first == born ? 0 : first - born - (newYear ? 0 : 1)
                sentences.append(fill(phrases.span, [
                    "from": label(years.lowerBound), "to": label(years.upperBound),
                    "min": String(lowest), "max": String(years.upperBound - born),
                ]))
            }
        case .unknown:
            sentences.append(phrases.needsDate)
        }
        return sentences.joined(separator: " ") + "\n\n" + phrases.computed
    }

    enum Target: Equatable {
        case today
        case day(DateComponents)
        case years(ClosedRange<Int>)
        case unknown
    }

    /// The date an age is asked for: in the question; in the turn before,
    /// when the question points back ("Wie alt war ich da?"); today, when
    /// it asks in the present; otherwise not known.
    static func target(for question: String, previousQuestions: [String], previousAnswer: String?,
                       birth: DocumentFacts.DateKey) -> Target {
        func found(in text: String) -> Target? {
            let keys = DocumentFacts.dates(in: text).map(\.key).filter { $0 != birth }
            if let day = keys.first(where: { $0.day != nil }) {
                return .day(DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))
            }
            let years = keys.map(\.year)
            guard let low = years.min(), let high = years.max() else { return nil }
            return .years(low...high)
        }
        if let here = found(in: question) { return here }
        if refersBack(question) {
            let earlier = [previousQuestions.first, previousAnswer].compactMap { $0 } + previousQuestions.dropFirst()
            for text in earlier {
                if let there = found(in: withoutAttachmentLabel(text)) { return there }
            }
            return .unknown
        }
        return question.lowercased().range(of: pastPattern, options: .regularExpression) != nil ? .unknown : .today
    }

    /// Asked in the past: "Wie alt war ich?".
    private static let pastPattern =
        #"\b(war|wäre|wurde|were|avais|avait|tenía|avevo|aveva|tinha|было|було|ήμουν|ήταν)\b|\b(i|he|she) was\b|\bwas (i|he|she)\b|だった|이었|였"#

    // MARK: - The birth date

    /// "Welches Geburtsdatum steht im Lebenslauf?", "In welchem Monat habe
    /// ich Geburtstag?", "When was she born?".
    static func asksBirthDate(_ text: String) -> Bool {
        let lower = text.lowercased()
        guard lower.count <= 200,
              lower.range(of: birthPattern, options: .regularExpression) != nil,
              lower.range(of: birthWritingPattern, options: .regularExpression) == nil else { return false }
        return lower.contains("?") || lower.contains("？")
            || lower.range(of: #"^(nenne|nenn|sag|gib|tell|give|name|dis|dime|dimmi|diga|назови|скажи|назви)\b"#,
                           options: .regularExpression) != nil
    }

    private static let birthPattern =
        #"geburtsdatum|geburtstag|geburtsjahr|geburtsmonat|wann (bin ich|ist (er|sie)|wurde (ich|er|sie)) geboren|in welchem (jahr|monat) (bin ich|ist (er|sie)|wurde (ich|er|sie)) geboren|date of birth|birth ?date|birthday|when (was|were) (i|he|she) born|what (year|month) (was|were) (i|he|she) born|date de naissance|anniversaire|quand (suis-je|est-il|est-elle) née?|fecha de nacimiento|cumpleaños|cuándo nací|data di nascita|compleanno|quando sono nat|data de nascimento|aniversário|quando nasci|дата рождения|день рождения|когда (я|он|она) родил|дата народження|день народження|коли (я|він|вона) народи|ημερομηνία γέννησης|γενέθλια|πότε γεννήθηκ|生年月日|誕生日|いつ生まれ|생년월일|생일|언제 태어|出生日期|生日|什么时候出生|什麼時候出生|何時出生|哪一年出生|哪年出生|幾時出世"#

    /// Asks for writing, not a date ("Schreib eine Geburtstagsnachricht"),
    /// or about someone else in the family.
    private static let birthWritingPattern =
        #"geburtstags(nachricht|karte|gruß|grüße|wünsch|feier|geschenk|party|text|gedicht|lied|kuchen|rede)|birthday (message|card|wishes|party|gift|poem|song|cake|speech)|(meine?|meinem|meiner) (tochter|sohn|frau|mann|mutter|vater|schwester|bruder|kind|kinder|oma|opa|freundin|freund)|my (daughter|son|wife|husband|mother|father|sister|brother|child|kids|friend)"#

    /// The one birth date the documents give, as written and as a date.
    static func birth(in source: String, timeZone: TimeZone) -> (key: DocumentFacts.DateKey, date: Date)? {
        let births = DocumentFacts.birthDates(in: source)
        guard births.count == 1, let key = births.first, let day = key.day, let month = key.month else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let date = calendar.date(from: DateComponents(year: key.year, month: month, day: day)) else { return nil }
        return (key, date)
    }

    // MARK: - The turn before

    /// "Wie alt war ich da?", "Was habe ich damals gemacht?": a question
    /// that points back at the one before.
    static func refersBack(_ text: String) -> Bool {
        text.lowercased().range(of: backPattern, options: .regularExpression) != nil
    }

    private static let backPattern =
        #"\b(ich|er|sie) da\b|\bda\s*[?.!]*$|\bdamals\b|\bdort\b|zu diesem zeitpunkt|zu dieser zeit|zu der zeit|in dieser zeit|in der zeit\b|\bthen\b|\bthere\b|at that time|at the time|back then|à ce moment|à l'époque|\balors\b|\blà\b|\bentonces\b|en ese momento|en esa época|\bahí\b|\ballí\b|\ballora\b|in quel momento|a quel tempo|\blì\b|\bentão\b|naquele momento|naquela época|\blá\b|\bтогда\b|в то время|\bтам\b|\bтоді\b|в той час|\bτότε\b|\bεκεί\b|その時|当時|そこで|그때|당시|거기|当时|當時|那时|那時|那时候|那時候|那里|那裡|嗰陣"#

    /// The years `text` names, from the first to the last.
    static func years(in text: String) -> ClosedRange<Int>? {
        let years = DocumentFacts.dates(in: text).map(\.key.year)
        guard let low = years.min(), let high = years.max() else { return nil }
        return low...high
    }

    /// A message sent with a document reads "[name.pdf] question".
    static func withoutAttachmentLabel(_ text: String) -> String {
        guard text.hasPrefix("["), let close = text.firstIndex(of: "]") else { return text }
        let label = text[text.index(after: text.startIndex)..<close]
        guard label.contains("."), !label.contains("\n") else { return text }
        return String(text[text.index(after: close)...]).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Dates as the language writes them

    static func longDate(_ date: Date, language: AppLanguage, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = Date.FormatStyle(date: .long, time: .omitted, locale: language.locale ?? Locale(identifier: "en"),
                                     timeZone: timeZone)
        style.calendar = calendar
        return date.formatted(style)
    }

    /// "7. Januar", "January 7".
    static func dayMonth(_ date: Date, language: AppLanguage, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = Date.FormatStyle(locale: language.locale ?? Locale(identifier: "en"), timeZone: timeZone)
            .day().month(.wide)
        style.calendar = calendar
        return date.formatted(style)
    }

    // MARK: - Today

    /// "Welches Jahr haben wir?", "What time is it?": a question that is
    /// only about the date or the time. (Others with a date in them get the
    /// date as a note, see `TurnContext`.)
    static func asksForToday(_ text: String) -> Bool {
        let lower = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?？!！.。¿¡;")))
        guard lower.count <= 60 else { return false }
        return lower.range(of: todayPattern, options: .regularExpression) != nil
            || politeTodayPatterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    /// The same question wrapped in a request: "Sag mir bitte, wie spät es
    /// ist", "Can you tell me what time it is?". Asked that way it went to
    /// the model, which has no clock.
    private static let politeTodayPatterns: [String] = [
        #"^(?:(?:bitte\s+)?sag(?:e|st)?\s+(?:du\s+)?mir(?:\s+bitte)?(?:\s+mal)?|(?:kannst|könntest)\s+du\s+mir(?:\s+bitte)?(?:\s+mal)?\s+sagen|weißt\s+du|ich\s+möchte\s+wissen)[,\s]+(?:wie\s+spät\s+es\s+(?:jetzt\s+|gerade\s+)?ist|wie\s+viel\s+uhr\s+es\s+(?:jetzt\s+|gerade\s+)?ist|welcher\s+(?:wochen)?tag\s+heute\s+ist|welches\s+datum\s+(?:heute\s+ist|wir\s+(?:heute\s+)?haben)|welches\s+jahr\s+wir\s+haben|den\s+wievielten\s+wir\s+heute\s+haben)$"#,
        #"^(?:(?:can|could|would|will)\s+you\s+(?:please\s+)?tell\s+me|(?:please\s+)?tell\s+me|do\s+you\s+know|i(?:'d|\s+would)\s+like\s+to\s+know)[,\s]+(?:what\s+time\s+it\s+is|what\s+the\s+time\s+is|what\s+day\s+it\s+is(?:\s+today)?|what\s+(?:the\s+|today's\s+)?date\s+(?:it\s+)?is(?:\s+today)?|what\s+year\s+it\s+is|the\s+(?:time|date))(?:[,\s]+(?:now|right\s+now|today|please))*$"#,
    ]

    private static let todayPattern =
        #"^((und|and|also|so|okay|ok)\s+)?(welches jahr (haben wir|ist|ist es|ist heute)|welchen (wochen)?tag haben wir|welcher tag ist (heute|es)|welches datum (ist heute|ist es|haben wir)|der wievielte ist heute|was für ein tag ist heute|welcher wochentag ist heute|wie spät ist es|wie viel uhr ist es|what year is it|which year is it|what('s| is) (the )?(date|year|time|day)|what day is (it|today)|what time is it|quelle heure est-il|quel jour (sommes-nous|est-on|on est)|quelle est la date|en quelle année (sommes-nous|on est)|qué hora es|qué día es hoy|qué fecha es hoy|en qué año estamos|che ore sono|che giorno è oggi|che anno è|in che anno siamo|que horas são|que dia é hoje|em que ano estamos|que ano é|который час|какой сегодня день|какое сегодня число|какой сейчас год|котра година|який сьогодні день|яке сьогодні число|який зараз рік|τι ώρα είναι|τι μέρα είναι σήμερα|τι ημερομηνία έχουμε|τι χρονιά έχουμε|今何時|今日は何日|今日は何曜日|今年は何年|今は何年|지금 몇 시|오늘 며칠|오늘 무슨 요일|올해 몇 년|现在几点|現在幾點|今天几号|今天幾號|今天星期几|今天星期幾|今年是哪一年|现在是哪一年|現在是哪一年|今天禮拜幾|今天週幾|今天周几|今天幾月幾號|今天几月几号|今天是幾號|今天是几号|今天是星期幾|今天是星期几|現在是幾點|现在是几点|而家幾點|今日幾號|今日星期幾)([,\s]+(denn|eigentlich|jetzt|gerade|bitte|heute|now|today|right now|please|s'il te plaît|s'il vous plaît|por favor|per favore|пожалуйста|будь ласка|παρακαλώ))*(\s*(ですか|か|예요|에요|입니까|야|요|呀|啊|呢|嗎|吗))?$"#

    /// "Es ist jetzt Mittwoch, 9. Dezember 2026 um 11:18."
    static func todayAnswer(language: AppLanguage, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        TurnContext.Phrases.for(language).now(TurnContext.dateLine(now: now, timeZone: timeZone, language: language))
    }
}
