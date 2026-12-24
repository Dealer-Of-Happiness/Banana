//
//  ToolsDates.swift
//  AIGoodbye
//
//  Calendar questions, worked out from the device's clock and calendar.
//
//  "Wie viele Tage sind es noch bis Weihnachten?": a model has no clock,
//  and the smallest one counts from a year in its training. Given today's
//  date in a note it still has to subtract dates, which it does about as
//  well as it multiplies. So the app counts: the days between two dates
//  and until a day, a date some days, weeks, months or years on, the
//  weekday of a date, the calendar week, and the time in another city.
//
//  A date typed "03/04/2026" in English is March or April depending on
//  who types it; the app does not guess and leaves that question to the
//  model with the date note it already gets (`TurnContext`). "Was für
//  ein Tag ist heute?" stays with `DocumentAnswers.asksForToday`.
//

import Foundation

nonisolated extension Tools {

    enum Dates {

        static func result(for query: Query, now: Date, timeZone: TimeZone) -> ToolResult? {
            if let time = timeElsewhere(query, now: now) { return time }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let today = Day(calendar.dateComponents([.year, .month, .day], from: now))
            guard let found = Finder.read(query.text, style: query.numbers) else { return nil }
            let asks = Asks(query.text)
            let context = Context(query: query, found: found, today: today, calendar: calendar, asks: asks)
            if asks.week { return week(context, timeZone: timeZone) }
            if asks.count { return count(context) }
            if !found.spans.isEmpty { return shifted(context) }
            if asks.weekday || asks.date { return weekday(context) }
            return nil
        }

        /// A calendar day.
        struct Day: Equatable, Comparable {
            var year: Int
            var month: Int
            var day: Int

            init(year: Int, month: Int, day: Int) {
                self.year = year
                self.month = month
                self.day = day
            }

            init(_ components: DateComponents) {
                year = components.year ?? 2000
                month = components.month ?? 1
                day = components.day ?? 1
            }

            /// Noon, so that a day never slips at a change of clocks.
            func date(_ calendar: Calendar) -> Date? {
                guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else { return nil }
                // The calendar rolls "31 June" over into July; that date
                // does not exist and gets no answer.
                let back = calendar.dateComponents([.year, .month, .day], from: date)
                return back.year == year && back.month == month && back.day == day ? date : nil
            }

            static func < (left: Day, right: Day) -> Bool {
                (left.year, left.month, left.day) < (right.year, right.month, right.day)
            }

            /// "2026-12-24", for `ToolResult.input`.
            var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
        }

        // MARK: - What the message asks

        struct Asks {
            let week: Bool
            let count: Bool
            let since: Bool
            let weekday: Bool
            let date: Bool

            init(_ text: String) {
                week = Tools.matches(Self.weekWords, text) && !Tools.matches(Self.numberedWeek, text)
                count = Tools.matches(Self.countWords, text)
                since = Tools.matches(Self.sinceWords, text)
                weekday = Tools.matches(Self.weekdayWords, text)
                date = Tools.matches(Self.dateWords, text)
            }

            static let weekWords = Tools.compiled(weekPattern)
            /// "Wann ist KW 12?" asks for the dates of a week, which is
            /// another question.
            static let numberedWeek = Tools.compiled(#"(?<![\p{L}])kw\s*\d"#)
            static let countWords = Tools.compiled(countPattern)
            static let sinceWords = Tools.compiled(sincePattern)
            static let weekdayWords = Tools.compiled(weekdayPattern)
            static let dateWords = Tools.compiled(datePattern)
            /// Every word of the question itself, to be taken out before
            /// what is left is judged (`Tools.isOnlyFiller`).
            static let all = [weekWords, countWords, sinceWords, weekdayWords, dateWords]

            /// "kW" after a number is kilowatts, not a calendar week.
            static let weekPattern =
                #"kalenderwoche|(?<![\p{L}\d])(?<!\d )kw(?![\p{L}])|week number|calendar week|week of the year|iso week|(which|what) week|numéro de (la )?semaine|quelle semaine|número de (la )?semana|(qué|que) semana|numero della settimana|che settimana|número da semana|номер недели|какая (сейчас |сегодня )?неделя|номер тижня|який (зараз |сьогодні )?тиждень|ποια εβδομάδα|αριθμός εβδομάδας|第何週|何週目|週番号|몇 주차|몇째 주|第几周|第幾周|第幾週|第几週"#

            static let countPattern =
                #"wie ?viele (tage|nächte)|wie lange|wie oft (noch )?schlafen|how many (days|nights|sleeps)|how long|number of days|days (are |is )?(there |left )?(until|till|to|before|since|between)|combien de (jours|dodos)|dans combien de jours|cu[aá]ntos d[ií]as|cu[aá]nto falta|quanti giorni|quanto manca|quantos dias|quanto falta|сколько (дней|осталось)|через сколько дней|скільки (днів|залишилось|залишилося)|через скільки днів|πόσες (η)?μέρες|σε πόσες (η)?μέρες|あと何日|何日|あとどれくらい|あとどのくらい|며칠|몇 일|얼마나 남|多少天|几天|幾天|还有多久|還有多久|幾多日|幾耐"#

            static let sincePattern =
                #"(?<![\p{L}])(seit|since|ago|depuis|desde|vergangen|verstrichen|passed|прошло|минуло)(?![\p{L}])|以来|以來|过去了|過去了|已经过了|已經過了|過咗|지났"#

            static let weekdayPattern =
                #"wochentag|welche[rn]? tag (ist|war|fällt|wird)|auf (welchen|was für einen) tag|was für ein tag (ist|war)|day of the week|weekday|(what|which) day (is|was|will|does|did)|quel jour (de la semaine )?(est|était|sera|tombe)|jour de la semaine|qu[eé] d[ií]a (de la semana )?(es|fue|será|cae)|d[ií]a de la semana|che giorno (della settimana )?(è|era|sarà|cade)|giorno della settimana|que dia (da semana )?(é|foi|será|cai)|dia da semana|какой день недели|в какой день|день недели|який день тижня|в який день|день тижня|ποια μέρα|τι μέρα|何曜日|무슨 요일|星期几|星期幾|礼拜几|禮拜幾|周几|週幾"#

            static let datePattern =
                #"welches datum|welcher tag|wann (ist|war|sind)|den wievielten|der wievielte|what(['’]s| is| will be| was) the date|(what|which) date|what day|when (is|was)|quelle (est la |sera la )?date|quel jour|quand (est|tombe)|qu[eé] fecha|qu[eé] d[ií]a|cu[aá]ndo (es|cae|fue)|che data|che giorno|quando (è|cade|era|é|cai|foi)|que data|que dia|какая дата|какое число|какой день|когда|яка дата|яке число|який день|коли|ποια ημερομηνία|τι ημερομηνία|πότε|何月何日|いつ|언제|几号|幾號|几月几号|幾月幾號|哪一天|哪天|什么时候|什麼時候|何時|幾時"#
        }

        struct Context {
            let query: Query
            let found: Finder.Found
            let today: Day
            let calendar: Calendar
            let asks: Asks

            var language: AppLanguage { query.language }
            var phrases: Phrases { Phrases.for(query.language) }

            /// Whether the message asks for nothing but this: what is left
            /// of it without the dates, the spans and the question words.
            func isWhole(using ranges: [Range<String.Index>], extra: [NSRegularExpression?] = []) -> Bool {
                var rest = ""
                var index = query.text.startIndex
                for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) where range.lowerBound >= index {
                    rest += query.text[index..<range.lowerBound] + " "
                    index = range.upperBound
                }
                rest += query.text[index...]
                for words in Asks.all + extra + [Dates.connectives] {
                    rest = Tools.replacing(words, in: rest, with: " ")
                }
                return Tools.isOnlyFiller(rest)
            }

            func long(_ day: Day) -> String {
                guard let date = day.date(calendar) else { return day.iso }
                return DocumentAnswers.longDate(date, language: language, timeZone: calendar.timeZone)
            }

            /// "Donnerstag, 24. Dezember 2026".
            func complete(_ day: Day) -> String {
                guard let date = day.date(calendar) else { return day.iso }
                var style = Date.FormatStyle(date: .complete, time: .omitted, locale: language.locale ?? Locale(identifier: "en"),
                                             timeZone: calendar.timeZone)
                style.calendar = Calendar(identifier: .gregorian)
                return date.formatted(style)
            }

            func days(from start: Day, to end: Day) -> Int? {
                guard let from = start.date(calendar), let to = end.date(calendar) else { return nil }
                return calendar.dateComponents([.day], from: from, to: to).day
            }

            func result(_ sentence: String, input: String, whole: Bool) -> ToolResult {
                // A Russian date ends in "г.", and the sentence in its own
                // full stop.
                ToolResult(tool: .dates, input: input, sentence: sentence.hasSuffix("..") ? String(sentence.dropLast()) : sentence,
                           answersWholeQuestion: whole, isError: false, language: language)
            }

            /// The day a point means. A date without a year is this year's;
            /// `upcoming` takes the next one that has not passed, `past`
            /// the last one that has.
            func day(_ point: Finder.Point, upcoming: Bool = false, past: Bool = false) -> Day? {
                if let offset = point.relative {
                    guard let date = today.date(calendar), let moved = calendar.date(byAdding: .day, value: offset, to: date) else { return nil }
                    return Day(calendar.dateComponents([.year, .month, .day], from: moved))
                }
                func on(_ year: Int) -> Day? {
                    if let named = point.named { return Dates.day(of: named, year: year) }
                    guard let month = point.month, let day = point.day else { return nil }
                    let candidate = Day(year: year, month: month, day: day)
                    return candidate.date(calendar) == nil ? nil : candidate
                }
                if let year = point.year { return on(year) }
                // 29 February: the nearest year that has one.
                for step in 0...8 {
                    if upcoming, let day = on(today.year + step), day >= today { return day }
                    if past, let day = on(today.year - step), day <= today { return day }
                    if !upcoming, !past, let day = on(today.year + step) { return day }
                }
                return nil
            }
        }

        /// Words between two dates and around a span that ask for nothing.
        static let connectives = Tools.compiled(
            #"(?<![\p{L}])(tage|tagen|tag|days|day|jours|jour|días|día|dias|dia|giorni|giorno|дней|дня|день|днів|дні|μέρες|ημέρες|nächte|nights|sleeps|dodos|zwischen|between|bis|until|till|vom|zum|entre|между|між|μεταξύ|plus|minus|nach|after|before|vor|from|später|later|ab|liegen|vergehen|sleep|schlafen|date|datum|fecha|data|дата|число|après|avant|después|antes|dopo|prima|depois|после|до|після|через|μετά|πριν|dans|dentro|tra|fra|daqui|et|und|and|y|e|и|і|та|και|heute|today|aujourd'hui|hoy|oggi|hoje|сегодня|сьогодні|σήμερα|jahr|year|iso|8601|countdown|number|nummer|numéro|número|numero|номер|next|nächsten|nächste|nächstes|this|diesem|dieses|kommenden|ещё|еще|ще)(?![\p{L}])|まで|から|あと|後|前|까지|부터|후|전|뒤|之后|之後|以后|以後|之前|以前|后|今日|今天|오늘"#)

        // MARK: - Counting days

        /// "Wie viele Tage liegen zwischen dem 1.3. und dem 24.12.?", "Wie
        /// lange noch bis Weihnachten?", "How many days since 1 January?"
        private static func count(_ context: Context) -> ToolResult? {
            let found = context.found
            guard found.spans.isEmpty else { return nil }
            let phrases = context.phrases
            if found.points.count == 2 {
                // Two days: the days between them, whichever is first.
                let first = found.points[0], second = found.points[1]
                guard var start = context.day(first, upcoming: first.named != nil && first.year == nil) else { return nil }
                var end: Day
                if second.year == nil, second.relative == nil {
                    // "vom 20.12. bis 5.1.": the second follows the first.
                    var candidate: Day?
                    for year in start.year...(start.year + 8) {
                        var dated = second
                        dated.year = year
                        if let day = context.day(dated), day >= start { candidate = day; break }
                    }
                    guard let candidate else { return nil }
                    end = candidate
                } else {
                    guard let day = context.day(second) else { return nil }
                    end = day
                    if first.year == nil, first.relative == nil, start > end {
                        var dated = first
                        for year in stride(from: end.year, through: end.year - 8, by: -1) {
                            dated.year = year
                            if let day = context.day(dated), day <= end { start = day; break }
                        }
                    }
                }
                if end < start { swap(&start, &end) }
                guard let days = context.days(from: start, to: end) else { return nil }
                let sentence = fill(phrases.between, [
                    "from": context.long(start), "to": context.long(end), "days": span(days: days, language: context.language),
                ])
                return context.result(sentence, input: start.iso + " → " + end.iso,
                                      whole: context.isWhole(using: found.ranges))
            }
            guard found.points.count == 1, let point = found.points.first, point.relative != 0 else { return nil }
            guard let day = context.day(point, upcoming: !context.asks.since, past: context.asks.since),
                  let days = context.days(from: context.today, to: day) else { return nil }
            let date = context.long(day)
            let name = point.named?.name(in: context.language)
            let label = name.map { $0 + phrases.open + date + phrases.close } ?? date
            let sentence: String
            if days == 0 {
                sentence = fill(phrases.isToday, ["day": label])
            } else if days > 0 {
                let count = span(days: days, language: context.language)
                sentence = name.map { fill(phrases.untilNamed, ["name": $0, "date": date, "days": count]) }
                    ?? fill(phrases.untilDate, ["date": date, "days": count])
            } else {
                sentence = fill(phrases.since, ["day": label, "days": span(days: -days, language: context.language)])
            }
            let (from, to) = days >= 0 ? (context.today, day) : (day, context.today)
            return context.result(sentence, input: from.iso + " → " + to.iso, whole: context.isWhole(using: found.ranges))
        }

        // MARK: - A date some time on

        /// "Welches Datum ist in 45 Tagen?", "3 Wochen vor dem 24.12.2026",
        /// "heute plus 100 Tage".
        private static func shifted(_ context: Context) -> ToolResult? {
            let found = context.found
            let text = context.query.text
            // One direction for the whole span: "in 2 Wochen und 3 Tagen".
            guard found.points.count <= 1, let first = found.spans.first?.range, let last = found.spans.last?.range else { return nil }
            let before = String(text[..<first.lowerBound])
            let after = String(text[last.upperBound...])
            let back = Tools.matches(backBefore, before) || Tools.matches(backAfter, after)
            let forward = Tools.matches(forwardBefore, before) || Tools.matches(forwardAfter, after)
            guard back != forward else { return nil }
            // A span from a day that is named needs no question word ("3
            // Wochen vor dem 24.12.", "heute plus 100 Tage"); "in drei
            // Wochen fahre ich nach Lindau" asks for no date at all.
            let point = found.points.first
            guard context.asks.date || context.asks.weekday || point != nil else { return nil }
            let base: Day
            if let point {
                guard let day = context.day(point) else { return nil }
                base = day
            } else {
                base = context.today
            }
            var change = DateComponents()
            let sign = back ? -1 : 1
            change.year = sign * found.spans.reduce(0) { $0 + $1.years }
            change.month = sign * found.spans.reduce(0) { $0 + $1.months }
            change.day = sign * found.spans.reduce(0) { $0 + $1.days + 7 * $1.weeks }
            guard let start = base.date(context.calendar),
                  let moved = context.calendar.date(byAdding: change, to: start) else { return nil }
            let result = Day(context.calendar.dateComponents([.year, .month, .day], from: moved))
            guard (1...9999).contains(result.year) else { return nil }
            let phrases = context.phrases
            let baseText = base == context.today && (point == nil || point?.relative == 0)
                ? phrases.today + phrases.open + context.long(base) + phrases.close
                : context.long(base)
            let total = found.spans.reduce(into: Finder.Span()) {
                $0.years += $1.years; $0.months += $1.months; $0.weeks += $1.weeks; $0.days += $1.days
            }
            let sentence = fill(back ? phrases.minus : phrases.plus, [
                "base": baseText, "span": span(total, language: context.language), "result": context.complete(result),
            ])
            return context.result(sentence, input: base.iso + (back ? " − " : " + ") + total.code,
                                  whole: context.isWhole(using: found.ranges, extra: [directionWords]))
        }

        private static let backBefore = Tools.compiled(#"(?<![\p{L}])(vor|il y a|hace|há|πριν( από)?|minus|menos|moins|meno|минус|мінус|μείον|-|−|减|減)\s*$"#)
        private static let backAfter = Tools.compiled(#"^\s*(ago|zuvor|früher|vorher|earlier|назад|тому|fa|atrás|前|전|vor|before|avant|antes|prima|до|перед|πριν)(?![\p{L}])|^\s*(前|전)"#)
        private static let forwardBefore = Tools.compiled(#"(?<![\p{L}])(in|dans|en|dentro de|tra|fra|em|daqui a|через|σε|plus|\+|más|più|mais|плюс|συν|加)\s*$"#)
        private static let forwardAfter = Tools.compiled(#"^\s*(nach|after|from|später|later|ab|von|après|después|dopo|depois|после|після|μετά)(?![\p{L}])|^\s*(後|后|후|뒤|以后|以後|之后|之後)"#)
        private static let directionWords = Tools.compiled(#"(?<![\p{L}])(vor|il y a|hace|há|ago|zuvor|früher|vorher|earlier|назад|тому|fa|atrás|in|dans|en|dentro de|tra|fra|em|daqui a|через|σε|now|jetzt|an|von)(?![\p{L}])"#)

        // MARK: - Weekday and calendar week

        /// "Welcher Wochentag ist der 24.12.2026?", "Wann ist Ostern 2027?"
        private static func weekday(_ context: Context) -> ToolResult? {
            let found = context.found
            guard found.points.count == 1, let point = found.points.first, point.relative != 0 else { return nil }
            // A name gives a date ("Wann ist Ostern?"); a date gives its
            // weekday, and only when that is asked.
            let named = point.named
            guard named != nil || context.asks.weekday,
                  let day = context.day(point, upcoming: named != nil), let date = day.date(context.calendar) else { return nil }
            let phrases = context.phrases
            let whole = context.isWhole(using: found.ranges)
            // "Wann ist Ostern entstanden?" has the words of "Wann ist
            // Ostern?" and asks something else: no date for the model
            // to trip over.
            guard whole || context.asks.weekday else { return nil }
            if let named {
                let sentence = named.name(in: context.language) + phrases.colon + context.complete(day) + Tools.fullStop(context.language)
                return context.result(sentence, input: named.rawValue + " " + String(day.year) + " → " + day.iso, whole: whole)
            }
            var style = Date.FormatStyle(locale: context.language.locale ?? Locale(identifier: "en"),
                                         timeZone: context.calendar.timeZone).weekday(.wide)
            style.calendar = Calendar(identifier: .gregorian)
            let sentence = fill(day < context.today ? phrases.weekdayWas : phrases.weekdayIs, [
                "date": context.long(day), "weekday": date.formatted(style),
            ])
            return context.result(sentence, input: day.iso, whole: whole)
        }

        /// "Welche Kalenderwoche haben wir?", "In welcher KW liegt der
        /// 24.12.2026?" Counted as ISO 8601 does (the week with the year's
        /// first Thursday is week 1), which is the calendar on German
        /// walls; the answer says so, because American calendars count
        /// differently.
        private static func week(_ context: Context, timeZone: TimeZone) -> ToolResult? {
            let found = context.found
            guard found.points.count <= 1, found.spans.isEmpty else { return nil }
            let day: Day
            if let point = found.points.first {
                guard let dated = context.day(point) else { return nil }
                day = dated
            } else {
                day = context.today
            }
            var iso = Calendar(identifier: .iso8601)
            iso.timeZone = timeZone
            guard let date = day.date(context.calendar) else { return nil }
            let parts = iso.dateComponents([.weekOfYear, .yearForWeekOfYear], from: date)
            guard let week = parts.weekOfYear, let year = parts.yearForWeekOfYear else { return nil }
            let sentence = fill(context.phrases.week, ["date": context.long(day), "week": String(week), "year": String(year)])
            return context.result(sentence, input: day.iso, whole: context.isWhole(using: found.ranges))
        }

        // MARK: - The time somewhere else

        /// "Wie spät ist es in Tokio?", "What time is it in New York?"
        private static func timeElsewhere(_ query: Query, now: Date) -> ToolResult? {
            let text = query.text
            for regex in timeShapes {
                guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                      match.numberOfRanges >= 2, let range = Range(match.range(at: 1), in: text),
                      let whole = Range(match.range, in: text) else { continue }
                var words = text[range].split(whereSeparator: { $0 == " " || "?!.,;。".contains($0) }).map(String.init)
                while words.count > 1, let first = words.first, Zones.articles.contains(first) { words.removeFirst() }
                // "in new york jetzt": the longest run of words that names
                // a place the app knows.
                for length in stride(from: min(4, words.count), through: 1, by: -1) {
                    let name = words.prefix(length).joined(separator: " ")
                    guard let place = Zones.place(named: name, language: query.language) else { continue }
                    let phrases = Phrases.for(query.language)
                    let sentence = fill(phrases.timeIn, [
                        "place": place.name,
                        "time": TurnContext.dateLine(now: now, timeZone: place.zone, language: query.language),
                        "zone": Zones.offset(of: place.zone, at: now),
                    ])
                    let rest = String(text[..<whole.lowerBound]) + " " + words.dropFirst(length).joined(separator: " ")
                        + " " + String(text[whole.upperBound...])
                    return ToolResult(tool: .dates, input: place.zone.identifier, sentence: sentence,
                                      answersWholeQuestion: Tools.isOnlyFiller(rest), isError: false, language: query.language)
                }
                // Asked for the time in a place the app has no zone for:
                // the model's turn, with the date note it gets anyway.
                return nil
            }
            return nil
        }

        /// How the languages ask for the time in a place; the place is
        /// the group.
        private static let timeShapes: [NSRegularExpression] = [
            #"(?:wie spät|wie ?viel uhr|welche uhrzeit|uhrzeit|ortszeit)(?: ist| haben wir)?(?: es)?(?: jetzt| gerade| aktuell| denn)*\s+(?:in|auf|bei)\s+(.+)$"#,
            #"(?:what time|what(?:'s| is) the (?:current |local )?time|current time|local time|time now|^time)(?: is it| is)?(?: now| right now| currently)*\s+(?:in|at)\s+(.+)$"#,
            #"(?:quelle heure|l'heure)(?: est-il| il est| est-ce qu'il est)?(?: maintenant| actuellement)*\s+(?:à|a|au|aux|en)\s+(.+)$"#,
            #"(?:qu[eé] hora|la hora)(?: es| son)?(?: ahora)*\s+en\s+(.+)$"#,
            #"(?:che ore? (?:sono|è)|che ora|l'ora)(?: adesso| ora)*\s+(?:a|ad|in)\s+(.+)$"#,
            #"(?:que horas?|a hora)(?: são| é)?(?: agora)*\s+(?:em|no|na|nos|nas)\s+(.+)$"#,
            #"(?:который (?:сейчас )?час|сколько (?:сейчас )?времени)(?: сейчас)*\s+(?:в|во|на)\s+(.+)$"#,
            #"(?:котра (?:зараз )?година|скільки (?:зараз )?часу)(?: зараз)*\s+(?:в|у|на)\s+(.+)$"#,
            #"τι ώρα(?: είναι)?(?: τώρα)*\s+(?:στο|στη|στην|στον|στις|στα|σε)\s+(.+)$"#,
            #"^(.+?)\s*(?:は|の|って|では)?\s*(?:今|いま|現在)?、?\s*(?:何時|なんじ)"#,
            #"^(.+?)\s*(?:은|는|의|에서|에서는|에선)?\s*(?:지금|현재)?\s*몇 ?시"#,
            #"^(.+?)\s*(?:现在|現在|目前|而家|依家)?\s*(?:是|係)?\s*(?:几点|幾點)"#,
        ].compactMap(Tools.compiled)

        // MARK: - Named days

        static func day(of named: NamedDay, year: Int) -> Day {
            switch named {
            case .christmas: return Day(year: year, month: 12, day: 25)
            case .christmasJulian: return Day(year: year, month: 1, day: 7)
            case .christmasEve: return Day(year: year, month: 12, day: 24)
            case .christmasEveJulian: return Day(year: year, month: 1, day: 6)
            case .newYear: return Day(year: year, month: 1, day: 1)
            case .newYearsEve, .yearEnd: return Day(year: year, month: 12, day: 31)
            case .valentines: return Day(year: year, month: 2, day: 14)
            case .valentinesBrazil: return Day(year: year, month: 6, day: 12)
            case .halloween: return Day(year: year, month: 10, day: 31)
            case .easter: return easter(year)
            case .easterOrthodox: return orthodoxEaster(year)
            }
        }

        /// Easter Sunday of the Western churches (the Gregorian reckoning
        /// as Meeus, Jones and Butcher give it).
        static func easter(_ year: Int) -> Day {
            let a = year % 19, b = year / 100, c = year % 100
            let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
            let h = (19 * a + b - d - g + 15) % 30
            let i = c / 4, k = c % 4
            let l = (32 + 2 * e + 2 * i - h - k) % 7
            let m = (a + 11 * h + 22 * l) / 451
            let sum = h + l - 7 * m + 114
            return Day(year: year, month: sum / 31, day: sum % 31 + 1)
        }

        /// Easter Sunday of the Orthodox churches: the Julian reckoning,
        /// moved by the thirteen days the calendars are apart from 1900
        /// to 2099.
        static func orthodoxEaster(_ year: Int) -> Day {
            let a = year % 4, b = year % 7, c = year % 19
            let d = (19 * c + 15) % 30
            let e = (2 * a + 4 * b - d + 34) % 7
            let sum = d + e + 114
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            let julian = DateComponents(year: year, month: sum / 31, day: sum % 31 + 1 + 13, hour: 12)
            guard let date = calendar.date(from: julian) else { return Day(year: year, month: 4, day: 1) }
            return Day(calendar.dateComponents([.year, .month, .day], from: date))
        }

        // MARK: - Wording

        static func fill(_ template: String, _ values: [String: String]) -> String {
            values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }

        /// "45 Tage", "1 день", "5 дней": the count in the language's own
        /// plural, from the system.
        static func span(days: Int, language: AppLanguage) -> String {
            var span = Finder.Span()
            span.days = days
            return Dates.span(span, language: language)
        }

        static func span(_ span: Finder.Span, language: AppLanguage) -> String {
            let formatter = DateComponentsFormatter()
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = language.locale ?? Locale(identifier: "en")
            formatter.calendar = calendar
            formatter.unitsStyle = .full
            var units: NSCalendar.Unit = []
            var components = DateComponents()
            if span.years != 0 { units.insert(.year); components.year = span.years }
            if span.months != 0 { units.insert(.month); components.month = span.months }
            if span.weeks != 0 { units.insert(.weekOfMonth); components.weekOfMonth = span.weeks }
            if span.days != 0 || units.isEmpty { units.insert(.day); components.day = span.days }
            formatter.allowedUnits = units
            return formatter.string(from: components) ?? String(span.days)
        }
    }
}
