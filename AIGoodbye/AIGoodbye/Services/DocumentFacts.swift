//
//  DocumentFacts.swift
//  AIGoodbye
//
//  Dates in an answer about a document, checked against the document.
//
//  Asked for "eine kleine Zusammenfassung von seinem Arbeitsbeginn" about
//  a CV, the smallest model gave the start of work as a full date that is
//  nowhere in the CV, a few weeks after the birth date it quoted correctly
//  in the same answer. A date is something the app can check: every date
//  in an answer about documents that is not in those documents (or in the
//  question) is marked where it stands, "(steht so nicht im Dokument)".
//

import Foundation

nonisolated enum DocumentFacts {

    /// A date as written: a day may be missing ("02/1996", "Februar 1996"),
    /// and a year alone counts too ("seit 2015").
    struct DateKey: Hashable, Sendable {
        let day: Int?
        let month: Int?
        let year: Int
    }

    /// `answer` with every date that `source` does not contain marked
    /// after it; unchanged when there is none.
    ///
    /// - Parameter question: what the user asked. A date in it is no
    ///   invention either, but its words are not the document's: appended
    ///   to it, "War ich in den U.S.A.?" made the U.S.A. one line more,
    ///   under the CV's last heading.
    static func marked(_ answer: String, source: String, question: String = "", language: AppLanguage,
                       today: Date = Date()) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.day, .month, .year], from: today)
        let currentYear = parts.year ?? 0
        // Today is no invention: the app gives the model the date.
        var known = Set(dates(in: source + "\n" + question).map(\.key))
        known.insert(DateKey(day: parts.day, month: parts.month, year: currentYear))
        let births = birthDates(in: source)
        var marks: [(range: Range<String.Index>, text: String)] = []
        for found in dates(in: answer) {
            // Not inside code: a date in a program is the program's.
            guard !insideCode(found.range, of: answer) else { continue }
            if !isSupported(found.key, by: known, currentYear: currentYear) {
                marks.append((found.range, markers[language] ?? markers[.english]!))
            } else if found.key.day != nil, births.contains(found.key),
                      !mentionsBirth(around: found.range, in: answer) {
                // The birth date given as something else: "Arbeitsbeginn
                // am 14.03.1981", the birth date in the CV.
                marks.append((found.range, birthMarkers[language] ?? birthMarkers[.english]!))
            }
        }
        // Years and sections of the entries the answer names (see
        // `entryMarks`), where the dates themselves are all in the document.
        marks += entryMarks(in: answer, source: source, language: language, skipping: marks.map(\.range))
        guard !marks.isEmpty else { return answer }
        var result = answer
        // From the end, so earlier ranges stay valid.
        for mark in marks.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            let offset = answer.distance(from: answer.startIndex, to: mark.range.upperBound)
            let index = result.index(result.startIndex, offsetBy: offset)
            result.insert(contentsOf: " *(" + mark.text + ")*", at: index)
        }
        return result
    }

    // MARK: - The birth date

    private static let birthWords =
        #"geburt|geboren|\bgeb\.|\bdob\b|d\.o\.b|\bborn\b|birth|naissance|\bné\b|\bnée\b|nacimiento|naci[óo]|nascita|\bnat[oa]\b|nascimento|nasceu|nascid|рожден|родил|народж|γέννησ|γεννήθ|生年月日|生まれ|誕生|출생|태어|생년월일|出生|生日"#

    /// The full dates the document gives as a birth date: on a line, or
    /// right after words, that say so.
    static func birthDates(in source: String) -> Set<DateKey> {
        var result = Set<DateKey>()
        let lines = source.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()
            guard let birth = lower.range(of: birthWords, options: .regularExpression) else { continue }
            let full = dates(in: line).filter { $0.key.day != nil }
            // The first date after the word, close to it. Only the first:
            // in a chat saved as a PDF, "Im Dokument steht als Geburtsdatum
            // der 7. März 1981. Am 1. Januar 2020: 38 Jahre." made the
            // other date a second birth date, so the app found none it
            // could trust and a summary called New Year's Day the birthday.
            let wordEnd = lower.distance(from: lower.startIndex, to: birth.upperBound)
            if let found = full.first(where: { found in
                let start = line.distance(from: line.startIndex, to: found.range.lowerBound)
                return start >= wordEnd - 1 && start - wordEnd <= 40
            }) {
                result.insert(found.key)
            }
            // A label alone ("Geburtsdatum:"), its value on a line of its
            // own just below, as a table's columns can come out of a PDF.
            let label = line.trimmingCharacters(in: .whitespaces)
            guard full.isEmpty, label.count <= 30, label.rangeOfCharacter(from: .decimalDigits) == nil else { continue }
            for next in lines[(index + 1)..<min(lines.count, index + 4)] {
                let value = next.trimmingCharacters(in: .whitespaces)
                let found = dates(in: value)
                if let date = found.first, found.count == 1, date.key.day != nil,
                   value.distance(from: value.startIndex, to: date.range.lowerBound) <= 2 {
                    result.insert(date.key)
                    break
                }
            }
        }
        return result
    }

    /// Whether `line` speaks of a birth ("geb. am", "Geburtsdatum").
    static func isAboutBirth(_ line: String) -> Bool {
        line.lowercased().range(of: birthWords, options: .regularExpression) != nil
    }

    /// Whether the line (or list item) around `range` says it is a birth.
    private static func mentionsBirth(around range: Range<String.Index>, in text: String) -> Bool {
        let before = text[..<range.lowerBound]
        let after = text[range.upperBound...]
        let start = before.lastIndex(where: { $0 == "\n" || $0 == "•" }).map { text.index(after: $0) } ?? text.startIndex
        let end = after.firstIndex(where: { $0 == "\n" }) ?? text.endIndex
        return text[start..<end].lowercased().range(of: birthWords, options: .regularExpression) != nil
    }

    static let birthMarkers: [AppLanguage: String] = [
        .english: "the date of birth in the document",
        .german: "laut Dokument das Geburtsdatum",
        .french: "dans le document, la date de naissance",
        .spanish: "en el documento, la fecha de nacimiento",
        .italian: "nel documento è la data di nascita",
        .portuguese: "no documento, a data de nascimento",
        .russian: "в документе это дата рождения",
        .ukrainian: "у документі це дата народження",
        .greek: "στο έγγραφο είναι η ημερομηνία γέννησης",
        .japanese: "文書では生年月日です",
        .korean: "문서에서는 생년월일",
        .mandarin: "文档中这是出生日期",
        .traditionalChinese: "文件中這是出生日期",
        .cantonese: "文件入面呢個係出生日期",
    ]

    /// The dates in an answer that `source` does not contain.
    static func unsupportedDates(in answer: String, source: String,
                                 currentYear: Int = Calendar(identifier: .gregorian).component(.year, from: Date())) -> [String] {
        let known = Set(dates(in: source).map(\.key))
        return dates(in: answer).filter { !isSupported($0.key, by: known, currentYear: currentYear) }
            .map { String(answer[$0.range]) }
    }

    private static func isSupported(_ key: DateKey, by known: Set<DateKey>, currentYear: Int) -> Bool {
        if known.contains(key) { return true }
        switch (key.day, key.month) {
        case (nil, nil):
            // A year: anywhere in the document, or this year.
            return key.year == currentYear || known.contains { $0.year == key.year }
        case (nil, let month?):
            // A month and year: written that way, or in a full date.
            return known.contains { $0.year == key.year && $0.month == month }
        default:
            return false
        }
    }

    private static func insideCode(_ range: Range<String.Index>, of text: String) -> Bool {
        text[..<range.lowerBound].components(separatedBy: "```").count % 2 == 0
    }

    // MARK: - Finding dates

    static func dates(in text: String) -> [(range: Range<String.Index>, key: DateKey)] {
        var found: [(range: Range<String.Index>, key: DateKey)] = []
        var taken: [Range<String.Index>] = []
        func free(_ range: Range<String.Index>) -> Bool { !taken.contains { $0.overlaps(range) } }
        func scan(_ pattern: String, _ make: ([String]) -> DateKey?) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let range = Range(match.range, in: text), free(range) else { continue }
                let groups = (1..<match.numberOfRanges).map { i -> String in
                    let r = match.range(at: i)
                    return r.location == NSNotFound ? "" : ns.substring(with: r)
                }
                guard let key = make(groups), valid(key) else { continue }
                found.append((range, key))
                taken.append(range)
            }
        }
        let months = monthAlternation
        // 14.03.1981, 14/03/81, 2015-03-14
        scan(#"(?<![\d.])(\d{1,2})[./](\d{1,2})[./](\d{4}|\d{2})(?![\d])"#) { g in
            DateKey(day: Int(g[0]), month: Int(g[1]), year: fullYear(g[2]))
        }
        scan(#"(?<![\d-])(\d{4})-(\d{1,2})-(\d{1,2})(?![\d])"#) { g in
            DateKey(day: Int(g[2]), month: Int(g[1]), year: Int(g[0]) ?? 0)
        }
        // 14. März 1981, 1 February 1998, 14 de marzo de 1981
        scan(#"(?<![\d])(\d{1,2})\.?\s+(?:de\s+)?("# + months + #")\.?\s+(?:de\s+|del\s+)?(\d{4})(?![\d])"#) { g in
            DateKey(day: Int(g[0]), month: monthNumber(g[1]), year: Int(g[2]) ?? 0)
        }
        // February 1, 1998
        scan(#"\b("# + months + #")\.?\s+(\d{1,2}),?\s+(\d{4})(?![\d])"#) { g in
            DateKey(day: Int(g[1]), month: monthNumber(g[0]), year: Int(g[2]) ?? 0)
        }
        // 01/96 – 07/96: months with two-digit years, as CVs write a
        // period. Only in a range, where "1/2" can't be a fraction.
        scan(#"(?<![\d./])(\d{1,2})/(\d{2})(?=\s*[-–—]\s*\d{1,2}/\d{2}(?![\d/]))"#) { g in
            DateKey(day: nil, month: Int(g[0]), year: fullYear(g[1]))
        }
        scan(#"(?<=[-–—]\s{0,3})(\d{1,2})/(\d{2})(?![\d/])"#) { g in
            DateKey(day: nil, month: Int(g[0]), year: fullYear(g[1]))
        }
        // März 1981, 03/1981, 03.1981
        scan(#"\b("# + months + #")\.?\s+(?:de\s+)?(\d{4})(?![\d])"#) { g in
            DateKey(day: nil, month: monthNumber(g[0]), year: Int(g[1]) ?? 0)
        }
        scan(#"(?<![\d./])(\d{1,2})[./](\d{4})(?![\d])"#) { g in
            DateKey(day: nil, month: Int(g[0]), year: Int(g[1]) ?? 0)
        }
        // A year alone: 1900 to 2099, not part of a longer number.
        scan(#"(?<![\d.,/-])((?:19|20)\d{2})(?![\d])"#) { g in
            DateKey(day: nil, month: nil, year: Int(g[0]) ?? 0)
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    private static func valid(_ key: DateKey) -> Bool {
        guard (1900...2099).contains(key.year) else { return false }
        if let month = key.month, !(1...12).contains(month) { return false }
        if let day = key.day, !(1...31).contains(day) { return false }
        return true
    }

    private static func fullYear(_ text: String) -> Int {
        guard let value = Int(text) else { return 0 }
        if text.count == 4 { return value }
        let pivot = (Calendar(identifier: .gregorian).component(.year, from: Date()) % 100) + 1
        return value <= pivot ? 2000 + value : 1900 + value
    }

    private static let monthNames: [(String, Int)] = {
        let lists: [[String]] = [
            ["januar", "jänner", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"],
            ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"],
            ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"],
            ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"],
            ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre"],
            ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"],
        ]
        var names: [(String, Int)] = []
        for list in lists {
            for (index, name) in list.enumerated() {
                // "jänner" is January; every other list is in order.
                let month = list.count == 13 ? (index <= 1 ? 1 : index) : index + 1
                names.append((name, month))
            }
        }
        // Longest first, so "märz" never stops at a shorter name.
        return names.sorted { $0.0.count > $1.0.count }
    }()

    private static let monthAlternation = monthNames.map { NSRegularExpression.escapedPattern(for: $0.0) }.joined(separator: "|")

    private static func monthNumber(_ name: String) -> Int? {
        let lower = name.lowercased()
        return monthNames.first { $0.0 == lower }?.1
    }

    static let markers: [AppLanguage: String] = [
        .english: "not stated like this in the document",
        .german: "steht so nicht im Dokument",
        .french: "ne figure pas ainsi dans le document",
        .spanish: "no figura así en el documento",
        .italian: "non compare così nel documento",
        .portuguese: "não consta assim no documento",
        .russian: "в документе так не указано",
        .ukrainian: "у документі так не зазначено",
        .greek: "δεν αναφέρεται έτσι στο έγγραφο",
        .japanese: "文書にはこの形では書かれていません",
        .korean: "문서에 이렇게 적혀 있지 않음",
        .mandarin: "文档中没有这样写",
        .traditionalChinese: "文件中沒有這樣寫",
        .cantonese: "文件入面冇咁寫",
    ]
}
