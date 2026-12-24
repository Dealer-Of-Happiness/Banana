//
//  DocumentFactsEntries.swift
//  AIGoodbye
//
//  Which years and which section the document gives an entry, checked
//  against an answer about it.
//
//  Asked when the user was in the U.S.A., the smallest model answered from
//  a CV "Sie haben in den USA 1990 bis 1995 gearbeitet" and listed "1990 –
//  1995: Besuch der German School ...". In the CV those were schools, under
//  "Schul- / Hochschulbildung", with other years. Every year it named was
//  somewhere in the CV, so the date check had nothing to mark. The app can
//  still see where an entry stands: a year next to an entry that the
//  document gives other years is marked with the document's years, and
//  work claimed for an entry listed only under schooling is marked with
//  the section it is under.
//

import Foundation

nonisolated extension DocumentFacts {

    // MARK: - Sections

    /// A section heading of the document: the line it is on, as written.
    struct Heading: Sendable {
        let line: Int
        let title: String
        let education: Bool
    }

    /// Words that headings of a CV or similar document are made of. Duties
    /// and awards too ("Aufgaben", "Auszeichnungen", "Responsibilities"):
    /// asked for the duties as a chef, the app answered with the title
    /// line alone, because a CV's list of duties had no section to belong to.
    static let sectionWords =
        #"bildung|schul|studium|hochschul|universit|ausbildung|beruf|arbeit|erfahrung|tätigkeit|praktik|kenntnis|sprach|persönlich|lebenslauf|aufgabe|auszeichnung|education|school|studies|experience|employment|work|career|internship|skills|languages|personal|responsibilities|duties|award|formation|scolarit|études|expérience|emploi|stage|compétence|langue|tâches|récompense|formación|estudios|experiencia|empleo|práctica|habilidad|idioma|tareas|premios|istruzione|formazione|studi|esperienz|lavor|tirocin|competenz|lingu|mansioni|riconosciment|educação|formação|experiência|emprego|estágio|competência|tarefas|prêmios|образован|учёб|учеб|опыт|работ|стаж|навык|язык|обязанност|наград|освіт|навчан|досвід|робот|практик|навичк|мов|обов'язк|нагород|εκπαίδευσ|σπουδ|εμπειρ|εργασ|πρακτικ|δεξιότητ|γλώσσ|καθήκοντ|βραβε|学歴|教育|職歴|経歴|職務|資格|スキル|語学|受賞|학력|교육|경력|자격|기술|어학|업무|수상|学历|學歷|工作经历|工作經歷|经历|經歷|技能|语言|語言|实习|實習|职责|職責|奖项|獎項|专长|專長|证书|證書|證照|自传|自傳|获奖|獲獎|得獎"#

    /// Headings of schooling. Not "Ausbildung": an apprenticeship is work.
    static let educationWords =
        #"schulbildung|hochschul|schul-|schule|studium|universit|bildungsweg|education|school|studies|academic|scolarit|études|formación académica|estudios|istruzione|studi|educação|formação académica|formação acadêmica|образован|учёб|учеб|освіт|навчан|εκπαίδευσ|σπουδ|学歴|학력|学历|學歷|教育程度|教育背景|求學"#

    /// Headings of personal data.
    static let personalWords =
        #"persönlich|personal|kontakt|contact|données personnelles|coordonnées|datos personales|dati personali|dados pessoais|личн|особист|προσωπικ|個人|개인|个人|联系|聯絡"#

    /// Whether `text` (a document, or passages of it labelled "[Section:
    /// ...]") has a section of schooling.
    static func listsSchooling(_ text: String) -> Bool {
        let unlabelled = text.replacingOccurrences(of: #"\[Section: ([^\]\n]*)\]"#, with: "$1", options: .regularExpression)
        return headings(in: unlabelled).contains(where: \.education)
    }

    /// The section headings of `text`: short lines without digits, commas
    /// or a final full stop, made of heading words. Not an item of a list
    /// ("• Übernahme organisatorischer Aufgaben" is one of a section's
    /// duties, and the duties after it are not under it).
    static func headings(in text: String) -> [Heading] {
        var result: [Heading] = []
        for (index, raw) in text.components(separatedBy: "\n").enumerated() {
            let item = raw.trimmingCharacters(in: .whitespaces)
            guard let first = item.first, !"•◦▪‣".contains(first) else { continue }
            let line = item
                .trimmingCharacters(in: CharacterSet(charactersIn: ":•·*#–—-"))
                .trimmingCharacters(in: .whitespaces)
            guard (3...60).contains(line.count), line.split(separator: " ").count <= 6,
                  line.rangeOfCharacter(from: .decimalDigits) == nil,
                  !line.contains(","), !line.contains(":"), !line.contains("@"),
                  !line.hasSuffix(".") else { continue }
            let lower = line.lowercased()
            guard lower.range(of: sectionWords, options: .regularExpression) != nil,
                  !isDescription(lower) else { continue }
            result.append(Heading(line: index, title: line,
                                  education: lower.range(of: educationWords, options: .regularExpression) != nil))
        }
        return result
    }

    /// Whether a short line with a section word is an entry's description
    /// rather than a heading: "Alten- und Krankenpflege sowie
    /// Bürotätigkeiten", under an internship in a CV, was taken for a
    /// heading because of "tätigkeit", and the next entry was then said to
    /// stand under it. Headings name the section word as a word of its own
    /// or in two or three words ("Ehrenamtliche Tätigkeiten", "Aus- und
    /// Weiterbildung"); a list of tasks ends in a compound with it after
    /// four words or more, or joins its items with "sowie".
    static func isDescription(_ lower: String) -> Bool {
        if lower.range(of: #"\b(sowie|as well as|ainsi que|así como|nonché|bem como|а также|а також|καθώς και)\b"#,
                       options: .regularExpression) != nil { return true }
        let words = lower.split(whereSeparator: { $0 == " " || $0 == "/" })
        guard words.count >= 4 else { return false }
        var start = lower.startIndex
        while let found = lower.range(of: sectionWords, options: .regularExpression, range: start..<lower.endIndex) {
            if found.lowerBound == lower.startIndex { return false }
            let before = lower[lower.index(before: found.lowerBound)]
            if !before.isLetter { return false }
            start = found.upperBound
        }
        return true
    }

    // MARK: - Checking an answer's entries

    /// Marks for lines of `answer` that give an entry of `source` years the
    /// document does not give it, or work for an entry listed only under
    /// schooling. Positions are in `answer`; lines with a date already in
    /// `alreadyMarked` get no second mark for their years.
    static func entryMarks(in answer: String, source: String, language: AppLanguage,
                           skipping alreadyMarked: [Range<String.Index>] = []) -> [(range: Range<String.Index>, text: String)] {
        let document = Document(source)
        guard !document.lines.isEmpty else { return [] }
        var marks: [(range: Range<String.Index>, text: String)] = []
        var lineStart = answer.startIndex
        while lineStart < answer.endIndex {
            let lineEnd = answer[lineStart...].firstIndex(of: "\n") ?? answer.endIndex
            let lineRange = lineStart..<lineEnd
            lineStart = lineEnd < answer.endIndex ? answer.index(after: lineEnd) : answer.endIndex
            guard !lineRange.isEmpty, !insideCodeBlock(lineRange.lowerBound, of: answer) else { continue }
            let line = String(answer[lineRange])
            let entities = document.entities(in: line)
            guard !entities.isEmpty else { continue }
            func absolute(_ r: Range<String.Index>) -> Range<String.Index> {
                let lower = answer.index(lineRange.lowerBound, offsetBy: line.distance(from: line.startIndex, to: r.lowerBound))
                let upper = answer.index(lower, offsetBy: line.distance(from: r.lowerBound, to: r.upperBound))
                return lower..<upper
            }

            // Years next to the entries, sentence by sentence: in "Er ist
            // seit 2020 Koch am Bodensee. Er war 1999 in Kanada.", 2020 is
            // not Canada's year.
            let lineDates = dates(in: line)
            // And each year against the name nearest to it: in "Er war als
            // selbständiger Koch seit 2020 tätig und hatte auch Praktika als
            // Röstmeister bei Harbour Beans in Kanada", 2020 is the cook's,
            // not the internship's.
            func gap(_ a: Range<String.Index>, _ b: Range<String.Index>) -> Int {
                if a.overlaps(b) { return 0 }
                return a.upperBound <= b.lowerBound
                    ? line.distance(from: a.upperBound, to: b.lowerBound)
                    : line.distance(from: b.upperBound, to: a.lowerBound)
            }
            for sentence in sentences(in: line) {
                let inSentence = entities.filter { $0.range.overlaps(sentence) }
                var datesOf: [Int: [(range: Range<String.Index>, key: DateKey)]] = [:]
                for date in lineDates where sentence.contains(date.range.lowerBound) {
                    guard let nearest = inSentence.indices.min(by: {
                        gap(inSentence[$0].range, date.range) < gap(inSentence[$1].range, date.range)
                    }), gap(inSentence[nearest].range, date.range) <= 40 else { continue }
                    datesOf[nearest, default: []].append(date)
                }
                for (index, found) in datesOf.sorted(by: { $0.key < $1.key }) {
                    let named = [inSentence[index]]
                    if let first = found.first, !named.isEmpty,
                       !found.contains(where: { f in alreadyMarked.contains { $0.overlaps(absolute(f.range)) } }) {
                        let years = Set(found.map(\.key.year))
                        var allowed = Set<Int>()
                        var period: String?
                        var periodLength = 0
                        // Not the person the document is about: "Jonas von Halden"
                        // stands under the personal data and again under the
                        // signature, next to "Lindau, im Oktober 2026".
                        for entity in named where document.isEntry(entity.lines) {
                            let near = document.periods(near: entity.lines)
                            allowed.formUnion(near.years)
                            // The most specific entry named says the period: as the
                            // document writes it, or from its first year to its last.
                            let length = line.distance(from: entity.range.lowerBound, to: entity.range.upperBound)
                            guard length > periodLength, let low = near.years.min(), let high = near.years.max() else { continue }
                            period = near.texts.count == 1 ? near.texts.first : (low == high ? "\(low)" : "\(low) - \(high)")
                            periodLength = length
                        }
                        if let period, !allowed.isEmpty, years.isDisjoint(with: allowed) {
                            // After the first date, or the range it starts.
                            var end = first.range.upperBound
                            for next in found.dropFirst() {
                                let gap = line[end..<next.range.lowerBound].lowercased()
                                guard gap.count <= 6, gap.allSatisfy({ " -–—bistoau".contains($0) }) else { break }
                                end = next.range.upperBound
                            }
                            let text = (periodMarkers[language] ?? periodMarkers[.english]!)
                                .replacingOccurrences(of: "{period}", with: period)
                            marks.append((absolute(first.range.lowerBound..<end), text))
                        }
                    }
                }
            }

            // Work, said of schooling.
            for sentence in sentences(in: line) {
                let lower = line[sentence].lowercased()
                // "Ich habe keine Berufserfahrung in den USA" says it right.
                guard lower.range(of: workWords, options: .regularExpression) != nil,
                      lower.range(of: negationWords, options: .regularExpression) == nil else { continue }
                let inSentence = entities.filter { $0.range.overlaps(sentence) }
                if let school = inSentence.first(where: { document.educationHeading(for: $0.lines) != nil }),
                   let heading = document.educationHeading(for: school.lines) {
                    let text = (sectionMarkers[language] ?? sectionMarkers[.english]!)
                        .replacingOccurrences(of: "{heading}", with: heading)
                    marks.append((absolute(school.range), text))
                }
            }
        }
        return marks
    }

    /// Words that say someone worked somewhere.
    private static let workWords =
        #"gearbeitet|arbeitete|\barbeitet\b|\barbeitest\b|berufstätig|beschäftigt|angestellt|berufserfahrung|\bjobs?\b|\bworked\b|\bworking (at|as|for|in)\b|\bemployed\b|\bemployment\b|travaill|trabaj|lavorat|lavorav|trabalh|работал|працюва|δούλεψ|εργάστηκ|働い|勤務|일했|근무|工作过|工作過|任职|任職|上班|就職|担任|擔任|服务于|服務於"#

    private static let negationWords =
        #"\b(kein\w*|nicht|nie|niemals|no|not|never|none|ne|pas|jamais|nunca|ningún|ninguna|nessun\w*|não|nenhum\w*|не|ні|δεν|μην)\b|ない|않|没有|沒有|未"#

    /// The sentences of a line, as ranges in it. "U.S.A." does not end one.
    private static func sentences(in line: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = line.startIndex
        var index = line.startIndex
        while index < line.endIndex {
            let char = line[index]
            let next = line.index(after: index)
            var ends = "!?。！？".contains(char)
            if char == ".", next < line.endIndex, line[next] == " " {
                let after = line.index(after: next)
                let capitalNext = after < line.endIndex && line[after].isUppercase
                // "U.S.A.", "A. Meier": one capital letter after a full stop
                // or a space. "in den USA. Seine ..." ends there.
                var initial = false
                if index > line.startIndex, line[line.index(before: index)].isUppercase {
                    let letter = line.index(before: index)
                    initial = letter == line.startIndex || ". ".contains(line[line.index(before: letter)])
                }
                ends = capitalNext && !initial
            }
            if ends {
                result.append(start..<next)
                start = next
            }
            index = next
        }
        if start < line.endIndex { result.append(start..<line.endIndex) }
        return result
    }

    private static func insideCodeBlock(_ index: String.Index, of text: String) -> Bool {
        text[..<index].components(separatedBy: "```").count % 2 == 0
    }

    static let periodMarkers: [AppLanguage: String] = [
        .english: "the document says {period}",
        .german: "laut Dokument {period}",
        .french: "d'après le document : {period}",
        .spanish: "según el documento: {period}",
        .italian: "secondo il documento: {period}",
        .portuguese: "segundo o documento: {period}",
        .russian: "по документу: {period}",
        .ukrainian: "за документом: {period}",
        .greek: "σύμφωνα με το έγγραφο: {period}",
        .japanese: "文書では {period}",
        .korean: "문서에는 {period}",
        .mandarin: "文档中为 {period}",
        .traditionalChinese: "文件中寫的是 {period}",
        .cantonese: "文件入面係 {period}",
    ]

    static let sectionMarkers: [AppLanguage: String] = [
        .english: "listed in the document under “{heading}”",
        .german: "steht im Dokument unter „{heading}“",
        .french: "figure dans le document sous « {heading} »",
        .spanish: "en el documento figura en «{heading}»",
        .italian: "nel documento è sotto «{heading}»",
        .portuguese: "no documento está em “{heading}”",
        .russian: "в документе в разделе «{heading}»",
        .ukrainian: "у документі в розділі «{heading}»",
        .greek: "στο έγγραφο βρίσκεται στην ενότητα «{heading}»",
        .japanese: "文書では「{heading}」の項目にあります",
        .korean: "문서에서는 ‘{heading}’ 항목에 있음",
        .mandarin: "文档中列在“{heading}”下",
        .traditionalChinese: "文件中列在「{heading}」下",
        .cantonese: "文件入面列喺「{heading}」下面",
    ]

    // MARK: - The document, line by line

    /// An entry named in an answer line: where it stands there, and the
    /// document lines it is on.
    struct Entity {
        let range: Range<String.Index>
        let lines: [Int]
    }

    struct Document {
        let lines: [String]
        let normalized: [String]
        let headingOfLine: [Heading?]
        let datesOfLine: [[(range: Range<String.Index>, key: DateKey)]]

        init(_ source: String) {
            let lines = source.components(separatedBy: "\n")
            self.lines = lines
            normalized = lines.map { " " + DocumentFacts.normalizedForMatch($0) + " " }
            let heads = DocumentFacts.headings(in: source)
            var current: Heading?
            var index = 0
            var byLine: [Heading?] = []
            let dates = lines.map { DocumentFacts.dates(in: $0) }
            for line in 0..<lines.count {
                while index < heads.count, heads[index].line <= line {
                    current = heads[index]
                    index += 1
                }
                // "Lindau, im Oktober 2026" signs the letter off: it and
                // what follows belong to no section above. ("Seit 2020
                // arbeite ich als Koch" under it was marked as listed
                // under schooling, the CV's last heading.)
                if DocumentLookup.isPlaceAndDate(lines[line], dates[line]) { current = nil }
                // A heading line belongs to no section of its own.
                byLine.append(current?.line == line ? nil : current)
            }
            headingOfLine = byLine
            datesOfLine = dates.enumerated().map { line, found in
                // Nor is its date the period of any entry near it.
                DocumentLookup.isPlaceAndDate(lines[line], found) ? [] : found
            }
        }

        /// The entries of the document that `line` names, longest first,
        /// each on at most three lines of the document.
        func entities(in line: String) -> [Entity] {
            let tokens = DocumentFacts.wordTokens(in: line)
            guard !tokens.isEmpty else { return [] }
            var used = Set<Int>()
            var result: [Entity] = []
            for length in stride(from: min(6, tokens.count), through: 1, by: -1) {
                for start in 0...(tokens.count - length) {
                    let span = start..<(start + length)
                    let window = Array(tokens[span])
                    guard !span.contains(where: used.contains),
                          DocumentFacts.isEntity(window, in: line) else { continue }
                    let phrase = " " + window.map(\.normalized).joined(separator: " ") + " "
                    let hits = normalized.indices.filter { normalized[$0].contains(phrase) }
                    guard (1...3).contains(hits.count) else { continue }
                    // One word of a longer name the document does not have:
                    // "Harbor Beans" in an answer is not the "Harbor Point
                    // Middle School" of the CV.
                    if length == 1, start + 1 < tokens.count, tokens[start + 1].original.first?.isUppercase == true {
                        let pair = " " + tokens[start].normalized + " " + tokens[start + 1].normalized + " "
                        if !normalized.contains(where: { $0.contains(pair) }) { continue }
                    }
                    result.append(Entity(range: window[0].range.lowerBound..<window[window.count - 1].range.upperBound,
                                         lines: hits))
                    used.formUnion(span)
                }
            }
            return result.sorted { $0.range.lowerBound < $1.range.lowerBound }
        }

        /// The years of the dated lines nearest to `lines` (the same line,
        /// or the closest above and below within three lines, in the same
        /// section), and the period as the closest one above writes it.
        func periods(near lines: [Int]) -> (years: Set<Int>, texts: Set<String>) {
            var years = Set<Int>()
            var texts = Set<String>()
            for line in lines {
                if let own = period(on: line) {
                    years.formUnion(own.years)
                    texts.insert(own.text)
                    continue
                }
                let section = headingOfLine[line]?.line
                var up: (years: Set<Int>, text: String)?
                var down: (years: Set<Int>, text: String)?
                for step in 1...3 {
                    let above = line - step
                    if up == nil, above >= 0, headingOfLine[above]?.line == section {
                        up = period(on: above)
                    }
                    let below = line + step
                    if down == nil, below < self.lines.count, headingOfLine[below]?.line == section {
                        down = period(on: below)
                    }
                }
                // The entry's own period is the one above (a period starts
                // its entry); the one below only widens what is allowed.
                if let up {
                    years.formUnion(up.years)
                    texts.insert(up.text)
                }
                if let down {
                    years.formUnion(down.years)
                    if up == nil { texts.insert(down.text) }
                }
            }
            return (years, texts)
        }

        /// The dates on one line, as written from the first to the last.
        /// Only years and months: a full date is a day, such as a birth
        /// date next to a name, not the time an entry lasted. ("1993" for
        /// the U.S.A. was marked "laut Dokument 14.03.1981" because the
        /// name in the same answer stood above the birth date.)
        private func period(on line: Int) -> (years: Set<Int>, text: String)? {
            let found = datesOfLine[line].filter { $0.key.day == nil }
            guard let first = found.first, let last = found.last else { return nil }
            let text = lines[line][first.range.lowerBound..<last.range.upperBound]
            return (Set(found.map(\.key.year)), String(text))
        }

        /// Whether `lines` are an entry of one section, and not personal
        /// data: all under the same heading, and that heading not about
        /// the person.
        func isEntry(_ lines: [Int]) -> Bool {
            let heads = lines.map { headingOfLine[$0] }
            guard let first = heads.first ?? nil, heads.allSatisfy({ $0?.line == first.line }) else { return false }
            return first.title.lowercased().range(of: DocumentFacts.personalWords, options: .regularExpression) == nil
        }

        /// The schooling heading every one of `lines` stands under, if they
        /// all stand under the same one.
        func educationHeading(for lines: [Int]) -> String? {
            let heads = lines.map { headingOfLine[$0] }
            guard let first = heads.first ?? nil, first.education,
                  heads.allSatisfy({ $0?.line == first.line }) else { return nil }
            return first.title
        }
    }

    // MARK: - Words

    struct Token {
        let range: Range<String.Index>
        let original: String
        let normalized: String
    }

    /// Lowercased, full stops dropped ("U.S.A." is "usa"), other
    /// punctuation as spaces.
    static func normalizedForMatch(_ text: String) -> String {
        var out = ""
        for char in text.lowercased() {
            if char == "." || char == "'" || char == "’" { continue }
            out.append(char.isLetter || char.isNumber || char == "-" ? char : " ")
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    static func wordTokens(in line: String) -> [Token] {
        guard let regex = try? NSRegularExpression(pattern: #"[\p{L}\p{N}][\p{L}\p{N}.'’-]*"#) else { return [] }
        let ns = line as NSString
        return regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard let range = Range(match.range, in: line) else { return nil }
            var original = String(line[range])
            while original.hasSuffix("-") || (original.hasSuffix(".") && original.filter({ $0 == "." }).count == 1) {
                original.removeLast()
            }
            let normalized = normalizedForMatch(original)
            guard !normalized.isEmpty else { return nil }
            let end = line.index(range.lowerBound, offsetBy: original.count)
            return Token(range: range.lowerBound..<end, original: original, normalized: normalized)
        }
    }

    /// Whether these words, together, name something: no numbers, no small
    /// word at either end, a capital letter somewhere, and long enough. One
    /// word alone must be a name of six letters or more, or an acronym.
    static func isEntity(_ window: [Token], in line: String) -> Bool {
        guard let first = window.first, let last = window.last,
              !window.contains(where: { $0.normalized.contains(where: \.isNumber) }),
              !smallWords.contains(first.normalized), !smallWords.contains(last.normalized),
              !line[first.range.lowerBound..<last.range.upperBound].contains("\n") else { return false }
        let acronym: (Token) -> Bool = { token in
            let letters = token.original.filter(\.isLetter)
            return letters.count >= 3 && letters.allSatisfy(\.isUppercase)
        }
        if window.count == 1 {
            if acronym(first) { return true }
            return first.original.first?.isUppercase == true && first.normalized.count >= 6
                && !commonWords.contains(first.normalized)
        }
        guard window.contains(where: { $0.original.first?.isUppercase == true }) else { return false }
        return window.reduce(0) { $0 + $1.normalized.count } >= 6
    }

    private static let smallWords: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "ein", "eine", "einer", "einem", "und", "oder", "in", "im",
        "am", "an", "auf", "bei", "mit", "von", "vom", "zu", "zum", "zur", "für", "als", "sie", "ihr", "ihre",
        "ihren", "the", "a", "of", "and", "or", "at", "on", "for", "with", "to", "from", "as", "you",
        "your", "de", "du", "la", "le", "les", "et", "en", "el", "los", "las", "y", "del", "di", "da", "e",
        "il", "lo", "gli", "do", "dos", "o", "os", "em", "no", "na", "sowie", "bis", "seit",
    ]

    /// Capitalized words of answers that name no entry.
    private static let commonWords: Set<String> = [
        "zusammenfassung", "summary", "hinweis", "berechnung", "ergebnis", "insgesamt", "dokument", "document",
    ]
}
