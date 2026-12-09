//
//  DocumentAnswers.swift
//  AIGoodbye
//
//  Two answers the app works out itself: how old the person in a document
//  is, and what day it is.
//
//  With a CV in the chat, "Wie alt bin ich?" got "Sie sind 60 Jahre alt"
//  from the smallest model: it took 2024 for today and still subtracted
//  wrong. "Welches Jahr haben wir?" right after got "Sie sind 2026 alt".
//  The birth date is in the document and the date is on the phone, so the
//  app does the arithmetic and says where the numbers come from.
//

import Foundation

nonisolated enum DocumentAnswers {

    // MARK: - Age

    /// "Wie alt bin ich?", "How old is he?": the age of the person a
    /// document is about.
    static func asksAge(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard lower.count <= 120 else { return false }
        return lower.range(of: agePattern, options: .regularExpression) != nil
    }

    private static let agePattern =
        #"wie alt (bin ich|ist (er|sie|die person|der bewerber|die bewerberin|der kandidat|die kandidatin))|\bmein alter\b|how old (am i|is (he|she|the (person|applicant|candidate)))|\bmy age\b|quel âge (ai-je|j'ai|a-t-il|a-t-elle|a la personne)|cuántos años (tengo|tiene)|\bmi edad\b|quanti anni (ho|ha)\b|la mia età|quantos anos (eu )?(tenho|tem|ele tem|ela tem)|minha idade|сколько (мне|ему|ей) лет|мой возраст|скільки (мені|йому|їй) років|мій вік|πόσων χρονών (είμαι|είναι)|πόσο χρονών|η ηλικία μου|何歳|何才|年齢は|몇 살|나이가|几岁|幾歲|多大了|年龄|年齡"#

    /// The answer when the documents give exactly one birth date; nil
    /// otherwise (the model answers, and dates it makes up are marked).
    static func ageAnswer(source: String, language: AppLanguage, today: Date = Date(),
                          timeZone: TimeZone = .current) -> String? {
        let births = DocumentFacts.birthDates(in: source)
        guard births.count == 1, let birth = births.first, let day = birth.day, let month = birth.month else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let born = calendar.date(from: DateComponents(year: birth.year, month: month, day: day)),
              let age = calendar.dateComponents([.year], from: born, to: today).year,
              (0...130).contains(age) else { return nil }
        let locale = language.locale ?? Locale(identifier: "en")
        var style = Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: timeZone)
        style.calendar = calendar
        return (ageTemplates[language] ?? ageTemplates[.english]!)
            .replacingOccurrences(of: "{birth}", with: born.formatted(style))
            .replacingOccurrences(of: "{today}", with: today.formatted(style))
            .replacingOccurrences(of: "{age}", with: String(age))
    }

    static let ageTemplates: [AppLanguage: String] = [
        .english: "The document gives {birth} as the date of birth. Today is {today}, so that is {age} years.",
        .german: "Im Dokument steht als Geburtsdatum der {birth}. Heute ist der {today}, das sind {age} Jahre.",
        .french: "Le document indique comme date de naissance le {birth}. Nous sommes le {today}, cela fait donc {age} ans.",
        .spanish: "El documento indica como fecha de nacimiento el {birth}. Hoy es {today}, así que son {age} años.",
        .italian: "Nel documento la data di nascita è il {birth}. Oggi è il {today}, quindi sono {age} anni.",
        .portuguese: "O documento indica como data de nascimento {birth}. Hoje é {today}, portanto são {age} anos.",
        .russian: "В документе указана дата рождения: {birth}. Сегодня {today}, полных лет: {age}.",
        .ukrainian: "У документі зазначено дату народження: {birth}. Сьогодні {today}, повних років: {age}.",
        .greek: "Στο έγγραφο η ημερομηνία γέννησης είναι {birth}. Σήμερα είναι {today}, άρα η ηλικία είναι {age} ετών.",
        .japanese: "文書には生年月日として{birth}と書かれています。今日は{today}なので、{age}歳です。",
        .korean: "문서에는 생년월일이 {birth}로 적혀 있습니다. 오늘은 {today}이므로 만 {age}세입니다.",
        .mandarin: "文档中写的出生日期是{birth}。今天是{today}，所以是{age}岁。",
        .cantonese: "文件入面寫嘅出生日期係{birth}。今日係{today}，即係{age}歲。",
    ]

    // MARK: - Today

    /// "Welches Jahr haben wir?", "What time is it?": a question that is
    /// only about the date or the time. (Others with a date in them get the
    /// date as a note, see `TurnContext`.)
    static func asksForToday(_ text: String) -> Bool {
        let lower = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?？!！.。¿¡;")))
        guard lower.count <= 60 else { return false }
        return lower.range(of: todayPattern, options: .regularExpression) != nil
    }

    private static let todayPattern =
        #"^((und|and|also|so|okay|ok)\s+)?(welches jahr (haben wir|ist|ist es|ist heute)|welchen tag haben wir|welcher tag ist (heute|es)|welches datum (ist heute|ist es|haben wir)|der wievielte ist heute|was für ein tag ist heute|welcher wochentag ist heute|wie spät ist es|wie viel uhr ist es|what year is it|which year is it|what('s| is) (the )?(date|year|time|day)|what day is (it|today)|what time is it|quelle heure est-il|quel jour (sommes-nous|est-on|on est)|quelle est la date|en quelle année (sommes-nous|on est)|qué hora es|qué día es hoy|qué fecha es hoy|en qué año estamos|che ore sono|che giorno è oggi|che anno è|in che anno siamo|que horas são|que dia é hoje|em que ano estamos|que ano é|который час|какой сегодня день|какое сегодня число|какой сейчас год|котра година|який сьогодні день|яке сьогодні число|який зараз рік|τι ώρα είναι|τι μέρα είναι σήμερα|τι ημερομηνία έχουμε|τι χρονιά έχουμε|今何時|今日は何日|今日は何曜日|今年は何年|今は何年|지금 몇 시|오늘 며칠|오늘 무슨 요일|올해 몇 년|现在几点|現在幾點|今天几号|今天幾號|今天星期几|今天星期幾|今年是哪一年|现在是哪一年|現在是哪一年|而家幾點|今日幾號|今日星期幾)(\s+(denn|eigentlich|jetzt|gerade|bitte|heute|now|today|right now))*(\s*(ですか|か|요|呀|啊|呢|嗎|吗))?$"#

    /// "Es ist jetzt Mittwoch, 9. Dezember 2026 um 11:18."
    static func todayAnswer(language: AppLanguage, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        TurnContext.Phrases.for(language).now(TurnContext.dateLine(now: now, timeZone: timeZone, language: language))
    }
}
