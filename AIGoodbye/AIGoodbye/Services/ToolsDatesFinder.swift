//
//  ToolsDatesFinder.swift
//  AIGoodbye
//
//  The dates, named days and spans of time in a question, for
//  `Tools.Dates`. Dates with a year in the six languages of
//  `DocumentFacts.dates` come from there; this adds what a question has
//  and a CV does not: dates without a year ("am 24.12.", "March 1st"),
//  the month names of the other app languages, "heute" and "tomorrow",
//  Christmas and Easter, and "45 Tage", "three weeks".
//

import Foundation

nonisolated extension Tools.Dates {

    enum Finder {

        /// A day the question names: a date (the year may be missing), a
        /// named day, or one counted from today ("morgen" is 1).
        struct Point {
            var range: Range<String.Index>
            var year: Int?
            var month: Int?
            var day: Int?
            var named: Tools.NamedDay?
            var relative: Int?
        }

        /// "45 Tage", "2 Wochen", "ein Jahr".
        struct Span {
            var range: Range<String.Index>?
            var years = 0
            var months = 0
            var weeks = 0
            var days = 0

            /// As ISO 8601 writes a duration: "P3W", "P1Y2M".
            var code: String {
                "P" + (years != 0 ? "\(years)Y" : "") + (months != 0 ? "\(months)M" : "")
                    + (weeks != 0 ? "\(weeks)W" : "") + (days != 0 || years + months + weeks == 0 ? "\(days)D" : "")
            }
        }

        struct Found {
            var points: [Point] = []
            var spans: [Span] = []

            var ranges: [Range<String.Index>] {
                points.map(\.range) + spans.compactMap(\.range)
            }
        }

        /// Everything in `text` that names a day or a span; nil when a
        /// date in it can be read two ways ("03/04/2026" in English).
        static func read(_ text: String, style: Tools.NumberStyle) -> Found? {
            var found = Found()
            var ambiguous = false
            func free(_ range: Range<String.Index>) -> Bool {
                !found.points.contains { $0.range.overlaps(range) } && !found.spans.contains { $0.range?.overlaps(range) ?? false }
            }
            func scan(_ regex: NSRegularExpression?, _ make: (Range<String.Index>, [String]) -> Void) {
                guard let regex else { return }
                let ns = text as NSString
                for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    guard let range = Range(match.range, in: text), free(range) else { continue }
                    make(range, (1..<match.numberOfRanges).map { index in
                        let part = match.range(at: index)
                        return part.location == NSNotFound ? "" : ns.substring(with: part)
                    })
                }
            }
            func add(_ range: Range<String.Index>, year: Int?, month: Int?, day: Int?) {
                guard let month, let day, (1...12).contains(month), (1...31).contains(day),
                      year.map({ (1...9999).contains($0) }) ?? true else { return }
                found.points.append(Point(range: range, year: year, month: month, day: day))
            }

            // "12/25/2026" can only be December; "03/04/2026" is March in
            // America and April in Britain.
            scan(slashDate) { range, groups in
                guard let first = Int(groups[0]), let second = Int(groups[1]), var year = Int(groups[2]) else { return }
                if groups[2].count == 2 { year += year <= 49 ? 2000 : 1900 }
                if first > 12, second <= 12 {
                    add(range, year: year, month: second, day: first)
                } else if second > 12, first <= 12 {
                    add(range, year: year, month: first, day: second)
                } else if first == second || style.decimalComma {
                    add(range, year: year, month: second, day: first)
                } else {
                    ambiguous = true
                }
            }
            // (Dates have digits; most messages have none, and are spared
            // the search.)
            if text.contains(where: \.isNumber) {
                for date in DocumentFacts.dates(in: text) where date.key.day != nil && free(date.range) {
                    found.points.append(Point(range: date.range, year: date.key.year, month: date.key.month, day: date.key.day))
                }
            }
            scan(eastAsianDate) { range, groups in
                add(range, year: Int(groups[0]), month: Int(groups[1]), day: Int(groups[2]))
            }
            scan(dayThenMonth) { range, groups in
                add(range, year: Int(groups[2]), month: monthNumbers[groups[1]], day: Int(groups[0]))
            }
            scan(monthThenDay) { range, groups in
                add(range, year: Int(groups[2]), month: monthNumbers[groups[0]], day: Int(groups[1]))
            }
            if style.decimalComma {
                // "24.12." and "am 24.12": only where dates are written
                // with dots; in English "1.5." ends a sentence with a number.
                scan(dottedDay) { range, groups in
                    add(range, year: nil, month: Int(groups[1]), day: Int(groups[0]))
                }
                scan(dottedDayAfterWord) { range, groups in
                    add(range, year: nil, month: Int(groups[1]), day: Int(groups[0]))
                }
            }
            scan(namedDay) { range, groups in
                guard let named = dayAliases[groups[0]] else { return }
                found.points.append(Point(range: range, year: Int(groups[1]), named: named))
            }
            scan(namedDayEastAsian) { range, groups in
                guard let named = dayAliases[groups[1]] else { return }
                found.points.append(Point(range: range, year: Int(groups[0]), named: named))
            }
            scan(relativeDay) { range, groups in
                guard let offset = relativeDays[groups[0]] else { return }
                found.points.append(Point(range: range, relative: offset))
            }
            scan(relativeDayEastAsian) { range, groups in
                guard let offset = relativeDays[groups[0]] else { return }
                found.points.append(Point(range: range, relative: offset))
            }
            func addSpan(_ range: Range<String.Index>, _ count: String, _ unit: String) {
                guard let value = Int(count) ?? countWords[count], (0...100_000).contains(value),
                      let kind = spanUnits[unit] else { return }
                var span = Span(range: range)
                switch kind {
                case .year: span.years = value
                case .month: span.months = value
                case .week: span.weeks = value
                case .day: span.days = value
                }
                found.spans.append(span)
            }
            scan(spanWords) { range, groups in addSpan(range, groups[0].isEmpty ? groups[1] : groups[0], groups[2]) }
            scan(spanEastAsian) { range, groups in addSpan(range, groups[0], groups[1]) }
            guard !ambiguous else { return nil }
            found.points.sort { $0.range.lowerBound < $1.range.lowerBound }
            found.spans.sort { ($0.range?.lowerBound ?? text.startIndex) < ($1.range?.lowerBound ?? text.startIndex) }
            return found
        }

        private static func regex(_ pattern: String) -> NSRegularExpression? {
            try? NSRegularExpression(pattern: pattern)
        }

        private static let slashDate = regex(#"(?<![\d./])(\d{1,2})/(\d{1,2})/(\d{4}|\d{2})(?![\d/])"#)
        private static let dottedDay = regex(#"(?<![\d.,/:-])(\d{1,2})\.\s?(\d{1,2})\.(?![\d])"#)
        private static let dottedDayAfterWord = regex(
            #"(?<![\p{L}])(?:am|zum|dem|vom|den|bis|ab|seit|der)\s+(\d{1,2})\.(\d{1,2})(?![\d.])"#)

        private static func alternation(_ words: some Sequence<String>) -> String {
            words.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        }

        // MARK: - Months

        /// The month names of the app's languages, from the system: as
        /// they stand in a date ("декабря"), alone ("декабрь"), and
        /// short where that is no everyday word of another language
        /// (Portuguese "out" and "set" are October and September).
        static let monthNumbers: [String: Int] = {
            var numbers: [String: Int] = ["jänner": 1, "feber": 2, "sept": 9]
            let shortForms: Set<AppLanguage> = [.english, .german, .russian, .ukrainian, .greek]
            for language in AppLanguage.allCases where language != .automatic {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: language.rawValue)
                var lists = [formatter.monthSymbols, formatter.standaloneMonthSymbols]
                if shortForms.contains(language) {
                    lists += [formatter.shortMonthSymbols, formatter.shortStandaloneMonthSymbols]
                }
                for symbols in lists {
                    for (index, symbol) in (symbols ?? []).enumerated() where index < 12 {
                        let name = symbol.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                        guard name.count >= 3, !name.contains(where: \.isNumber), numbers[name] == nil else { continue }
                        numbers[name] = index + 1
                    }
                }
            }
            return numbers
        }()

        private static let months = alternation(monthNumbers.keys)

        /// "24. dezember 2026", "1er janvier", "24 de diciembre", "5 мая".
        private static let dayThenMonth = regex(
            #"(?<![\d.,/:-])(\d{1,2})(?:\.|st|nd|rd|th|er|º|ª|-го|-е)?\s*(?:de |of |του |της )?("# + months
            + #")(?![\p{L}])\.?(?:,?\s*(?:de |del )?(\d{4})(?![\d]))?"#)

        /// "december 24", "march 1st, 2027".
        private static let monthThenDay = regex(
            #"(?<![\p{L}])("# + months + #")\.?\s+(?:the )?(\d{1,2})(?:st|nd|rd|th)?(?![\d.:/])(?:,?\s+(\d{4})(?!\d))?"#)

        /// "2026年12月24日", "12月24日", "12월 24일".
        private static let eastAsianDate = regex(#"(?:(\d{4})\s*[年년]\s*)?(\d{1,2})\s*[月월]\s*(\d{1,2})\s*[日号號일]"#)

        // MARK: - Named days

        static let dayAliases: [String: Tools.NamedDay] = {
            let lists: [(Tools.NamedDay, [String])] = [
                (.christmasEve, ["heiligabend", "heiligen abend", "heiliger abend", "heilig abend", "christmas eve", "xmas eve",
                                 "réveillon de noël", "veille de noël", "nochebuena", "vigilia di natale", "véspera de natal",
                                 "святвечір", "святвечора", "святого вечора", "παραμονή χριστουγέννων",
                                 "παραμονή των χριστουγέννων", "クリスマスイブ", "クリスマス・イブ", "크리스마스 이브", "크리스마스이브", "平安夜", "聖誕夜", "圣诞夜"]),
                (.christmasEveJulian, ["сочельник", "сочельника"]),
                (.christmas, ["weihnachten", "weihnachtstag", "weihnacht", "christmas day", "christmas", "xmas", "noël", "noel",
                              "navidad", "natale", "natal", "різдво", "різдва", "χριστούγεννα", "χριστουγέννων", "クリスマス",
                              "크리스마스", "圣诞节", "聖誕節", "圣诞", "聖誕"]),
                (.christmasJulian, ["рождество", "рождества"]),
                (.newYearsEve, ["silvester", "sylvester", "new year's eve", "new years eve", "saint-sylvestre", "saint sylvestre",
                                "nochevieja", "san silvestro", "véspera de ano novo", "véspera de ano-novo",
                                "канун нового года", "кануна нового года", "переддень нового року", "παραμονή πρωτοχρονιάς",
                                "大晦日", "새해 전날", "跨年夜", "跨年"]),
                (.newYear, ["neujahr", "neujahrstag", "neuen jahr", "neue jahr", "new year's day", "new years day", "new year's",
                            "new year", "nouvel an", "jour de l'an", "año nuevo", "capodanno", "ano novo", "ano-novo",
                            "нового года", "новый год", "нового року", "новий рік", "πρωτοχρονιά", "πρωτοχρονιάς", "元日", "お正月",
                            "새해 첫날", "새해", "元旦"]),
                (.easter, ["ostersonntag", "ostern", "easter sunday", "easter", "pâques", "paques", "domingo de pascua", "pascua",
                           "pasqua", "páscoa", "pascoa", "イースター", "復活祭", "부활절", "复活节", "復活節"]),
                (.easterOrthodox, ["пасха", "пасхи", "пасху", "великдень", "великодня", "πάσχα"]),
                (.valentines, ["valentinstag", "valentine's day", "valentines day", "valentine's", "saint-valentin",
                               "saint valentin", "san valentín", "san valentin", "san valentino", "день святого валентина",
                               "дня святого валентина", "αγίου βαλεντίνου", "バレンタインデー", "バレンタイン", "밸런타인데이",
                               "발렌타인데이", "情人节", "情人節"]),
                (.valentinesBrazil, ["dia dos namorados"]),
                (.halloween, ["halloween", "хэллоуин", "хэллоуина", "хеллоуин", "геловін", "геловіну", "хелловін", "гелловін",
                              "χάλοουιν", "ハロウィン", "ハロウィーン", "핼러윈", "할로윈", "万圣节", "萬聖節", "万圣夜", "萬聖夜"]),
                (.yearEnd, ["jahresende", "ende des jahres", "end of the year", "year end", "year's end", "fin de l'année",
                            "fin de año", "fin del año", "fine dell'anno", "fim do ano", "конца года", "конец года",
                            "кінця року", "кінець року", "τέλος του χρόνου", "τέλος της χρονιάς", "年末", "연말", "年底", "年終", "年尾"]),
            ]
            var aliases: [String: Tools.NamedDay] = [:]
            for (day, names) in lists {
                for name in names where aliases[name] == nil { aliases[name] = day }
            }
            return aliases
        }()

        /// Scripts that write no spaces, and so have no word edges.
        private static func isEastAsian(_ text: String) -> Bool {
            text.unicodeScalars.contains { (0x2E80...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }
        }

        /// "weihnachten", "ostern 2027".
        private static let namedDay = regex(
            #"(?<![\p{L}])("# + alternation(dayAliases.keys.filter { !isEastAsian($0) })
            + #")(?![\p{L}])(?:\s+(\d{4})(?!\d))?"#)

        /// "2027年のクリスマス", "圣诞节".
        private static let namedDayEastAsian = regex(
            #"(?:(\d{4})\s*[年년]?\s*(?:の|的|嘅)?\s*)?("# + alternation(dayAliases.keys.filter(isEastAsian)) + ")")

        // MARK: - Today, tomorrow, yesterday

        static let relativeDays: [String: Int] = [
            "heute": 0, "today": 0, "aujourd'hui": 0, "hoy": 0, "oggi": 0, "hoje": 0, "сегодня": 0, "сьогодні": 0,
            "σήμερα": 0, "今日": 0, "오늘": 0, "今天": 0,
            "morgen": 1, "tomorrow": 1, "demain": 1, "mañana": 1, "domani": 1, "amanhã": 1, "завтра": 1, "αύριο": 1,
            "明日": 1, "내일": 1, "明天": 1, "聽日": 1,
            "übermorgen": 2, "day after tomorrow": 2, "après-demain": 2, "pasado mañana": 2, "dopodomani": 2,
            "depois de amanhã": 2, "послезавтра": 2, "післязавтра": 2, "μεθαύριο": 2, "明後日": 2, "모레": 2, "后天": 2,
            "後天": 2,
            "gestern": -1, "yesterday": -1, "ayer": -1, "ieri": -1, "ontem": -1, "вчера": -1, "вчора": -1, "χθες": -1,
            "昨日": -1, "어제": -1, "昨天": -1, "尋日": -1,
            "vorgestern": -2, "day before yesterday": -2, "anteayer": -2, "позавчера": -2, "позавчора": -2, "一昨日": -2,
            "그저께": -2, "前天": -2,
        ]

        private static let relativeDay = regex(
            #"(?<![\p{L}])("# + alternation(relativeDays.keys.filter { !isEastAsian($0) }) + #")(?![\p{L}])"#)

        private static let relativeDayEastAsian = regex("(" + alternation(relativeDays.keys.filter(isEastAsian)) + ")")

        // MARK: - Spans

        enum SpanUnit {
            case day, week, month, year
        }

        static let spanUnits: [String: SpanUnit] = {
            let lists: [(SpanUnit, [String])] = [
                (.day, ["tag", "tage", "tagen", "day", "days", "jour", "jours", "día", "días", "dia", "dias", "giorno", "giorni",
                        "день", "дня", "дней", "дні", "днів", "μέρα", "μέρες", "ημέρα", "ημέρες", "μερών", "ημερών",
                        "日間", "日", "天", "일"]),
                (.week, ["woche", "wochen", "week", "weeks", "semaine", "semaines", "semana", "semanas", "settimana", "settimane",
                         "неделя", "недели", "недель", "неделю", "тиждень", "тижні", "тижнів", "тижня", "εβδομάδα",
                         "εβδομάδες", "εβδομάδων", "週間", "週", "周", "个星期", "個星期", "個禮拜", "个礼拜", "禮拜", "星期", "주일", "주"]),
                (.month, ["monat", "monate", "monaten", "month", "months", "mois", "mes", "meses", "mese", "mesi", "mês",
                          "месяц", "месяца", "месяцев", "місяць", "місяці", "місяців", "місяця", "μήνα", "μήνες", "μήνας",
                          "μηνών", "か月", "ヶ月", "カ月", "ケ月", "个月", "個月", "개월", "달"]),
                (.year, ["jahr", "jahre", "jahren", "year", "years", "an", "ans", "année", "années", "año", "años", "anno",
                         "anni", "ano", "anos", "год", "года", "лет", "рік", "роки", "років", "року", "χρόνο", "χρόνια",
                         "χρόνος", "έτος", "έτη", "年", "년"]),
            ]
            var units: [String: SpanUnit] = [:]
            for (unit, words) in lists {
                for word in words where units[word] == nil { units[word] = unit }
            }
            return units
        }()

        /// The counts people write as words, where the word is no other
        /// word of the sentence: "eine Woche", "three weeks".
        static let countWords: [String: Int] = [
            "ein": 1, "eine": 1, "einem": 1, "einer": 1, "einen": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6,
            "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12,
            "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
            "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
            "un": 1, "une": 1, "una": 1, "uno": 1, "um": 1, "uma": 1, "один": 1, "одну": 1, "одна": 1, "одного": 1,
            "ένα": 1, "μία": 1, "μια": 1,
        ]

        private static let spanWords = regex(
            #"(?<![\p{L}\d.,/:])(?:(\d{1,6})\s*|("# + alternation(countWords.keys) + #")\s+)("#
            + alternation(spanUnits.keys.filter { !isEastAsian($0) }) + #")(?![\p{L}])"#)

        private static let spanEastAsian = regex(
            #"(?<![\d.,/:])(\d{1,6})\s*("# + alternation(spanUnits.keys.filter(isEastAsian)) + ")")
    }
}
