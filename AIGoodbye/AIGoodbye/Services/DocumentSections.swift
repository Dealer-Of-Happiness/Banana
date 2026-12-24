//
//  DocumentSections.swift
//  AIGoodbye
//
//  Questions about a document's sections as a whole: what one section
//  lists ("Liste alle drei Restaurants mit Standort und
//  Beschäftigungszeitraum auf"), the first and the last job, how long the
//  jobs lasted together, and which personal details the document gives.
//
//  With a chef's CV in the chat (three schools, an internship, three
//  restaurants, a list of duties), the smallest model listed the three
//  schools when asked for the three restaurants, named the cooking school
//  when asked where the user first worked as a cook, said "10 Jahre" for
//  three jobs of four years each (and once that it could not add them
//  up), and answered which personal details the CV leaves out with "the
//  document is fictional, so none". The app itself answered the duties as
//  a chef with the title line alone. Which section each entry stands
//  under, its period, and which labels the document has are all in the
//  text, so the app answers these itself.
//

import Foundation

nonisolated enum DocumentSections {

    /// What a question asks for, and what a section holds.
    enum Category: Equatable, CaseIterable, Sendable {
        case work, schooling, internship, tasks, awards

        /// The ones with periods, that can be counted and put in order.
        var hasPeriods: Bool { self == .work || self == .schooling || self == .internship }
    }

    /// How many entries one list gives.
    static let maximumEntries = 12

    /// The app's own answer to `question` about the sections of `source`,
    /// or nil (then `DocumentLookup`, and after it the model, answers).
    static func answer(for question: String, source: String, language: AppLanguage,
                       today: Date = Date(), timeZone: TimeZone = .current) -> String? {
        let asked = DocumentAnswers.withoutAttachmentLabel(question)
        guard (1...400).contains(asked.count) else { return nil }
        let lower = asked.lowercased()
        if asksPersonalDetails(lower) {
            return personalAnswer(source: source, language: language)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let now = calendar.dateComponents([.year, .month], from: today)
        let currentYear = now.year ?? 0
        let currentMonth = now.month ?? 1
        let entries = DocumentLookup.entries(in: source, currentYear: currentYear)
        guard !entries.isEmpty else { return nil }
        // What the question leaves out is not what it asks for: "Nenne alle
        // drei Restaurants aus meiner Berufserfahrung mit Ort und Zeitraum.
        // Lass Schulen und Praktika weg." got the internship, because
        // "Praktika" was the first section word in it.
        let leftOut = exclusions(in: asked)
        let kept = leftOut.kept.lowercased()
        let asks = category(in: kept)
        // Counted and put in order: work unless the question says otherwise
        // ("Wo habe ich zuerst als Koch gearbeitet?" is not about schools).
        let periodic = (asks ?? (matches(kept, workWords) ? .work : nil)).flatMap { $0.hasPeriods ? $0 : nil }
        // An entry the question names itself ("die Harbor Point Middle
        // School") is `DocumentLookup`'s; a heading, or a line without a
        // period ("als Küchenchef", a title), is not.
        let subject = DocumentLookup.subjects(in: leftOut.kept, lines: source.components(separatedBy: "\n"))
        let specific = subject.map { found in
            entries.indices.filter { !found.lines.isDisjoint(with: entries[$0].lines) && entries[$0].period != nil }
        } ?? []
        let phrases = Phrases.for(language)

        if asksTotal(lower), let periodic {
            var chosen = indices(of: periodic, in: entries).filter { entries[$0].period != nil }
            let narrowed = chosen.filter(specific.contains)
            if !narrowed.isEmpty { chosen = narrowed }
            return totalAnswer(chosen.map { entries[$0] }, phrases: phrases, language: language,
                               currentYear: currentYear, currentMonth: currentMonth)
        }
        // "Was habe ich 1999 gemacht?" is `DocumentLookup`'s.
        guard DocumentAnswers.years(in: asked) == nil else { return nil }
        if let ends = ends(in: lower), let periodic {
            var chosen = indices(of: periodic, in: entries).filter { entries[$0].period != nil }
            let narrowed = chosen.filter(specific.contains)
            if !narrowed.isEmpty { chosen = narrowed }
            return endsAnswer(chosen.map { entries[$0] }, ends: ends, phrases: phrases, language: language)
        }
        // A section the question names ("aus dem Abschnitt „Berufserfahrung“",
        // "aus meiner Berufserfahrung") is the one asked for, whatever its
        // words suggest.
        let named = namedSections(in: kept, entries: entries, leaving: leftOut.categories)
        if !named.isEmpty, specific.isEmpty, matches(kept, listPattern) {
            return sectionAnswer(named, entries: entries, phrases: phrases, language: language)
        }
        // Duties even when the question names a job: with the title line
        // right after the last job, "als Küchenchef" names that job, and
        // the answer was the job and its title without the duties.
        if let asks, specific.isEmpty || asks == .tasks, matches(kept, listPattern) {
            return listAnswer(asks, entries: entries, subject: subject, phrases: phrases, language: language)
        }
        return nil
    }

    // MARK: - Sections left out, and sections named

    /// The question without what it leaves out, and the kinds of section
    /// left out: "Lass Schulen und Praktika weg.", "Praktikum und Schulen
    /// dürfen nicht erscheinen.", "ohne Praktika", "außer den Schulen",
    /// "except the internship", in the app's languages. What is left out
    /// is blanked, so the words around it stay apart; a kind the rest of
    /// the question asks for is not left out ("die Restaurants, ohne das
    /// Restaurant aus dem Praktikum").
    static func exclusions(in question: String) -> (kept: String, categories: Set<Category>) {
        var kept = question
        var removed: [String] = []
        func blank(_ range: Range<String.Index>) {
            removed.append(String(kept[range]))
            kept.replaceSubrange(range, with: String(repeating: " ", count: kept[range].count))
        }
        var start = kept.startIndex
        // Clause by clause: "Nenne die Restaurants, aber lass die Schulen weg."
        while start < kept.endIndex {
            let end = kept.range(of: #"[,;:.!?。！？；，\n]|\s(?:aber|jedoch|but|however|mais|pero|ma|mas|но|але|αλλά)\s"#,
                                 options: .regularExpression, range: start..<kept.endIndex)
            let clause = start..<(end?.lowerBound ?? kept.endIndex)
            let lower = kept[clause].lowercased()
            if !lower.isEmpty, lower.range(of: notOnlyWords, options: .regularExpression) == nil {
                if lower.range(of: leaveOutClause, options: .regularExpression) != nil {
                    blank(clause)
                } else if let marker = kept.range(of: leaveOutBefore, options: [.regularExpression, .caseInsensitive], range: clause) {
                    // The marker and the few words after it: "ohne Schulen" of
                    // "ohne Schulen alle Restaurants".
                    var upper = marker.upperBound
                    var words = 0
                    while words < 5, upper < clause.upperBound {
                        guard let word = kept.range(of: #"\s*[^\s]+"#, options: [.regularExpression, .anchored],
                                                    range: upper..<clause.upperBound) else { break }
                        let text = kept[word].trimmingCharacters(in: .whitespaces).lowercased()
                        if text.range(of: leaveOutStop, options: .regularExpression) != nil { break }
                        upper = word.upperBound
                        words += 1
                    }
                    blank(marker.lowerBound..<upper)
                } else if let around = kept.range(of: leaveOutAround, options: .regularExpression, range: clause) {
                    blank(around)
                }
            }
            guard let end else { break }
            start = end.upperBound
        }
        let asked = Set(Category.allCases.filter { matches(kept.lowercased(), questionWords(for: $0)) })
        var left = Set<Category>()
        for text in removed {
            for category in Category.allCases where matches(text.lowercased(), questionWords(for: category)) {
                left.insert(category)
            }
        }
        return (kept, left.subtracting(asked))
    }

    /// The document's sections `lower` names by their headings, as heading
    /// lines in the document's order; not the document's own title, and
    /// not a section of a kind left out.
    static func namedSections(in lower: String, entries: [DocumentLookup.Entry], leaving: Set<Category>) -> [Int] {
        let kinds = headingCategories(in: entries)
        var result: [Int] = []
        for entry in entries {
            guard let line = entry.headingLine, let title = entry.heading, !result.contains(line),
                  title.count >= 4, !matches(title.lowercased(), documentTitle),
                  kinds[line].map({ !leaving.contains($0) }) ?? true else { continue }
            let pattern = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: title.lowercased()) + #"(?![\p{L}\p{N}])"#
            if lower.range(of: pattern, options: .regularExpression) != nil { result.append(line) }
        }
        return result
    }

    /// The entries under the sections named, by heading line; where a
    /// section has periods, only its dated entries.
    private static func sectionAnswer(_ headingLines: [Int], entries: [DocumentLookup.Entry], phrases: Phrases,
                                      language: AppLanguage) -> String? {
        let kinds = headingCategories(in: entries)
        var list: [DocumentLookup.Entry] = []
        var titles: [String] = []
        for line in headingLines {
            var under = entries.filter { $0.headingLine == line }
            if kinds[line]?.hasPeriods == true, under.contains(where: { $0.period != nil }) {
                under = under.filter { $0.period != nil }
            }
            guard !under.isEmpty, let title = under.first?.heading else { continue }
            titles.append(title)
            list += under
        }
        guard !list.isEmpty else { return nil }
        return phrases.list.replacingOccurrences(of: "{headings}", with: phrases.quoted(titles)) + "\n" + bullets(list)
            + "\n\n" + DocumentAnswers.Phrases.for(language).fromDocument
    }

    // MARK: - Lists

    /// The entries of the section asked for. A question for duties also
    /// gets the line it names itself: "Welche Aufgaben hatte ich als
    /// Küchenchef?" names the title line, "Titel: Sternekoch und
    /// Küchenchef", which stands elsewhere.
    private static func listAnswer(_ category: Category, entries: [DocumentLookup.Entry],
                                   subject: (phrase: String, lines: Set<Int>)?, phrases: Phrases,
                                   language: AppLanguage) -> String? {
        let chosen = indices(of: category, in: entries)
        guard !chosen.isEmpty else { return nil }
        let answerPhrases = DocumentAnswers.Phrases.for(language)
        let list = chosen.map { entries[$0] }
        var blocks = [header(phrases.list, for: list, category: category, entries: entries, phrases: phrases)
            + "\n" + bullets(list)]
        if category == .tasks, let subject {
            let more = DocumentLookup.named(by: subject.lines, in: entries).filter { !list.contains($0) }
            if !more.isEmpty {
                blocks.append(answerPhrases.aboutSubject.replacingOccurrences(of: "{subject}", with: subject.phrase)
                              + "\n" + bullets(more, under: answerPhrases))
            }
        }
        return blocks.joined(separator: "\n\n") + "\n\n" + answerPhrases.fromDocument
    }

    /// The first or the last entry of a section, by its period: the
    /// earliest start, or the latest end (one still going on is the latest).
    private static func endsAnswer(_ list: [DocumentLookup.Entry], ends: Set<End>, phrases: Phrases,
                                   language: AppLanguage) -> String? {
        let spans = list.compactMap { entry in DocumentCheck.span(of: entry).map { (entry, $0) } }
        guard !spans.isEmpty else { return nil }
        var blocks: [String] = []
        if ends.contains(.first), let first = spans.min(by: { $0.1.start.compare($1.1.start) < 0 }) {
            let tied = spans.filter { $0.1.start.compare(first.1.start) == 0 }.map(\.0)
            blocks.append(header(phrases.first, for: tied, category: nil, entries: list, phrases: phrases) + "\n" + bullets(tied))
        }
        if ends.contains(.last), let last = spans.max(by: {
            let end = $0.1.end.compare($1.1.end)
            return end != 0 ? end < 0 : $0.1.start.compare($1.1.start) < 0
        }) {
            let tied = spans.filter { $0.1.end.compare(last.1.end) == 0 && $0.1.start.compare(last.1.start) == 0 }.map(\.0)
            blocks.append(header(phrases.last, for: tied, category: nil, entries: list, phrases: phrases) + "\n" + bullets(tied))
        }
        guard !blocks.isEmpty else { return nil }
        return blocks.joined(separator: "\n\n") + "\n\n" + DocumentAnswers.Phrases.for(language).fromDocument
    }

    /// "Im Dokument steht unter „Berufserfahrung“:", with the headings the
    /// entries stand under (not those of lines picked by their label).
    private static func header(_ template: String, for list: [DocumentLookup.Entry], category: Category?,
                               entries: [DocumentLookup.Entry], phrases: Phrases) -> String {
        let sections = headingCategories(in: entries)
        var titles: [String] = []
        for entry in list {
            guard let line = entry.headingLine, let title = entry.heading, !titles.contains(title),
                  category == nil || sections[line] == category,
                  entry.period != nil || label(of: entry.text) == nil else { continue }
            titles.append(title)
        }
        guard !titles.isEmpty else { return phrases.listPlain }
        return template.replacingOccurrences(of: "{headings}", with: phrases.quoted(titles))
    }

    /// One line per entry: its period, then its words; a note after each
    /// (a length) when given; with `under`, the heading too, unless it is
    /// the document's own title ("Fiktive Ausbildungs- und Berufsakte").
    private static func bullets(_ list: [DocumentLookup.Entry], notes: [String]? = nil,
                                under: DocumentAnswers.Phrases? = nil) -> String {
        list.prefix(maximumEntries).enumerated().map { index, entry in
            var line = "• " + (entry.period.map { entry.text.isEmpty ? $0 : $0 + ": " + entry.text } ?? entry.text)
            if let notes, index < notes.count { line += " (" + notes[index] + ")" }
            if let under, let heading = entry.heading, !matches(heading.lowercased(), documentTitle) {
                line += " (" + under.under.replacingOccurrences(of: "{heading}", with: heading) + ")"
            }
            return line
        }.joined(separator: "\n")
    }

    // MARK: - How long

    /// How a period was counted.
    enum Counting: Equatable, Sendable { case years, months, open }

    /// A period in months, from `start` up to (not including) `end`.
    struct Length {
        let entry: DocumentLookup.Entry
        let start: Int
        let end: Int
        let counting: Counting

        var months: Int { end - start }
    }

    /// Each period with its length, and all of them together: added up,
    /// and with time two of them share counted once.
    private static func totalAnswer(_ list: [DocumentLookup.Entry], phrases: Phrases, language: AppLanguage,
                                    currentYear: Int, currentMonth: Int) -> String? {
        let lengths = list.compactMap { length(of: $0, currentYear: currentYear, currentMonth: currentMonth) }
        guard !lengths.isEmpty else { return nil }
        let together = total(lengths)
        let long = { (months: Int) in duration(months, language: language) }
        let listing = header(phrases.periods, for: lengths.map(\.entry), category: nil, entries: list, phrases: phrases)
            + "\n" + bullets(lengths.map(\.entry), notes: lengths.map { long($0.months) })
        var sentences = [together.union < together.sum
            ? phrases.overlap.replacingOccurrences(of: "{sum}", with: long(together.sum))
                .replacingOccurrences(of: "{union}", with: long(together.union))
            : phrases.total.replacingOccurrences(of: "{total}", with: long(together.sum))]
        // How it was counted, in one short clause for each way.
        let byYears = lengths.filter { $0.counting == .years }
        if let example = byYears.first(where: { $0.months > 12 }) ?? byYears.first, let period = example.entry.period {
            sentences.append(phrases.countedYears.replacingOccurrences(of: "{example}", with: period)
                .replacingOccurrences(of: "{length}", with: long(example.months)))
        }
        if lengths.contains(where: { $0.counting == .months }) { sentences.append(phrases.countedMonths) }
        if let open = lengths.first(where: { $0.counting == .open }), let period = open.entry.period {
            sentences.append(phrases.countedOpen.replacingOccurrences(of: "{example}", with: period))
        }
        return listing + "\n\n" + sentences.joined(separator: " ") + "\n\n"
            + DocumentAnswers.Phrases.for(language).computed
    }

    /// The length of an entry's period (see `interval`).
    static func length(of entry: DocumentLookup.Entry, currentYear: Int, currentMonth: Int) -> Length? {
        guard let period = entry.period, let years = entry.years, let span = DocumentCheck.span(of: entry) else { return nil }
        let written = DocumentFacts.dates(in: period).map(\.key.year)
        let open = (written.max() ?? years.upperBound) < years.upperBound || matches(period.lowercased(), openWords)
        let range = interval(span, open: open, currentYear: currentYear, currentMonth: currentMonth)
        return Length(entry: entry, start: range.start, end: range.end, counting: range.counting)
    }

    /// A period in months, as a reader of a CV counts it: "1998 - 2002"
    /// from the start of 1998 to the start of 2002, four years; "02/01 -
    /// 05/04" with its first and its last month; "seit 2015" up to this
    /// month; one year alone as one year.
    static func interval(_ span: DocumentCheck.Span, open: Bool, currentYear: Int,
                         currentMonth: Int) -> (start: Int, end: Int, counting: Counting) {
        if open {
            let start = span.start.year * 12 + (span.start.month ?? 1) - 1
            return (start, max(start + 1, currentYear * 12 + currentMonth), .open)
        }
        if let first = span.start.month, let last = span.end.month {
            let start = span.start.year * 12 + first - 1
            return (start, max(start + 1, span.end.year * 12 + last), .months)
        }
        let start = span.start.year * 12
        return (start, max(start + 12, span.end.year * 12), .years)
    }

    /// All lengths added up, and with shared time counted once.
    static func total(_ lengths: [Length]) -> (sum: Int, union: Int) {
        let sum = lengths.reduce(0) { $0 + $1.months }
        var union = 0
        var reach = Int.min
        for length in lengths.sorted(by: { $0.start < $1.start }) {
            if length.start >= reach {
                union += length.months
                reach = length.end
            } else if length.end > reach {
                union += length.end - reach
                reach = length.end
            }
        }
        return (sum, union)
    }

    /// Words that say a period goes on until now.
    private static let openWords =
        #"\b(seit|heute|jetzt|dato|aktuell|since|today|present|now|current|depuis|aujourd'hui|desde|hoy|dal|oggi|hoje|наст\w*|сьогодні|σήμερα|από)\b"#

    // MARK: - Sections

    /// The entries `category` holds, by index: those under its headings;
    /// for duties and awards also lines labelled so anywhere ("Auszeichnung:
    /// drei Michelin-Sterne für das Restaurant"). A line without a period
    /// labelled as something else is not one of a section's entries:
    /// "Auszeichnung: ..." right after a list of duties is no duty. Where
    /// a section has periods, its lines without one are notes, not jobs.
    static func indices(of category: Category, in entries: [DocumentLookup.Entry]) -> [Int] {
        let sections = headingCategories(in: entries)
        let words = questionWords(for: category)
        var result = entries.indices.filter { index in
            let entry = entries[index]
            if entry.period == nil, let label = label(of: entry.text) {
                return (category == .tasks || category == .awards) && matches(label.lowercased(), words)
            }
            return entry.headingLine.flatMap { sections[$0] } == category
        }
        if category.hasPeriods, result.contains(where: { entries[$0].period != nil }) {
            result = result.filter { entries[$0].period != nil }
        }
        return result
    }

    /// What each heading (by its line) holds, from its title and what is
    /// under it: "Berufliche Tätigkeiten" with a list of duties holds
    /// duties, with dated entries it holds jobs.
    static func headingCategories(in entries: [DocumentLookup.Entry]) -> [Int: Category] {
        var titles: [Int: String] = [:]
        var counts: [Int: (all: Int, dated: Int)] = [:]
        for entry in entries {
            guard let line = entry.headingLine, let title = entry.heading else { continue }
            titles[line] = title
            let count = counts[line] ?? (0, 0)
            counts[line] = (count.all + 1, count.dated + (entry.period != nil ? 1 : 0))
        }
        var result: [Int: Category] = [:]
        for (line, title) in titles {
            let count = counts[line] ?? (0, 0)
            if let category = category(ofHeading: title, dated: count.dated * 2 > count.all) { result[line] = category }
        }
        return result
    }

    /// What a heading holds by its words. The document's own title
    /// ("Fiktive Ausbildungs- und Berufsakte", "Lebenslauf") holds none.
    static func category(ofHeading title: String, dated: Bool = false) -> Category? {
        let lower = title.lowercased()
        if matches(lower, documentTitle) { return nil }
        if matches(lower, internshipWords) { return .internship }
        if matches(lower, DocumentFacts.educationWords) { return .schooling }
        if matches(lower, taskWords) { return dated ? .work : .tasks }
        if matches(lower, awardWords) { return .awards }
        if matches(lower, workHeadingWords) { return .work }
        return nil
    }

    /// What a question (or a sentence of an answer) is about by its words.
    static func category(in lower: String) -> Category? {
        if matches(lower, taskWords) { return .tasks }
        if matches(lower, awardWords) { return .awards }
        if matches(lower, internshipWords) { return .internship }
        if matches(lower, schoolingWords) { return .schooling }
        if matches(lower, workWords) { return .work }
        return nil
    }

    private static func questionWords(for category: Category) -> String {
        switch category {
        case .work: return workWords
        case .schooling: return schoolingWords
        case .internship: return internshipWords
        case .tasks: return taskWords
        case .awards: return awardWords
        }
    }

    /// The label of a line written "Label: value": a few words, no digits.
    static func label(of text: String) -> String? {
        guard let colon = text.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let label = text[..<colon].trimmingCharacters(in: .whitespaces)
        guard (2...30).contains(label.count), label.split(separator: " ").count <= 3,
              label.rangeOfCharacter(from: .decimalDigits) == nil, label.first?.isLetter == true else { return nil }
        return label
    }

    // MARK: - First and last

    enum End: Hashable { case first, last }

    /// "Wo habe ich zuerst ...", "erste Stelle", "most recent job"; not
    /// "letztes Jahr".
    static func ends(in lower: String) -> Set<End>? {
        guard !matches(lower, notEndsPattern) else { return nil }
        var result = Set<End>()
        if matches(lower, firstPattern) { result.insert(.first) }
        if matches(lower, lastPattern) { result.insert(.last) }
        return result.isEmpty ? nil : result
    }

    static func asksTotal(_ lower: String) -> Bool {
        matches(lower, totalPattern) && (matches(lower, durationPattern) || matches(lower, addPattern))
    }

    // MARK: - Personal details

    /// The personal details a CV usually gives, in the order the answer
    /// names them.
    enum Detail: Int, CaseIterable, Sendable {
        case name, birthDate, birthPlace, address, phone, email, nationality, maritalStatus, license, languages, photo

        /// The labels that give it, in the app's languages.
        var pattern: String {
            switch self {
            case .name:
                return #"\b(name|vorname|nachname|familienname|full name|first name|last name|surname|nom|prénom|nombre|apellidos?|nome|cognome|sobrenome|имя|фамилия|фио|ім'я|прізвище|όνομα|επώνυμο|ονοματεπώνυμο)\b|氏名|名前|이름|성명|姓名|名字"#
            case .birthDate:
                return #"geburtsdatum|geburtstag|\bgeboren am\b|\bgeb\b|date of birth|birth ?date|\bdob\b|date de naissance|fecha de nacimiento|data di nascita|data de nascimento|дата рождения|дата народження|ημερομηνία γέννησης|生年月日|생년월일|出生日期|出生年月|生日"#
            case .birthPlace:
                return #"geburtsort|\bgeboren in\b|place of birth|birthplace|born in|lieu de naissance|lugar de nacimiento|luogo di nascita|local de nascimento|naturalidade|место рождения|місце народження|τόπος γέννησης|出生地|출생지|出生地點"#
            case .address:
                return #"\badresse\b|anschrift|wohnort|wohnhaft|\bstraße\b|\bstrasse\b|\baddress\b|domicile|\bdirección\b|domicilio|indirizzo|residenza|endereço|morada|\bадрес\b|\bадреса\b|διεύθυνση|住所|주소|地址|住址"#
            case .phone:
                return #"\b(telefon|telefonnummer|tel|handy|mobil|mobilnummer|phone|mobile|cell|téléphone|portable|teléfono|móvil|celular|telefono|cellulare|telemóvel|телефон|τηλέφωνο|κινητό)\b|電話|携帯|전화|휴대폰|电话|手机|手機|行動電話"#
            case .email:
                return #"e-?mail|courriel|correo electrónico|posta elettronica|почта|пошта|ηλεκτρονικό ταχυδρομείο|メール|이메일|电子邮件|電子郵件|電郵|邮箱|郵箱|電子信箱|信箱"#
            case .nationality:
                return #"staatsangehörigkeit|nationalität|staatsbürgerschaft|nationality|citizenship|nationalité|nacionalidad|nazionalità|cittadinanza|nacionalidade|гражданство|национальность|громадянство|національність|υπηκοότητα|εθνικότητα|国籍|국적|國籍"#
            case .maritalStatus:
                return #"familienstand|marital status|civil status|état civil|situation familiale|estado civil|stato civile|семейное положение|сімейний стан|οικογενειακή κατάσταση|婚姻|配偶者|결혼|혼인"#
            case .license:
                return #"führerschein|fahrerlaubnis|driving licen[cs]e|driver'?s licen[cs]e|permis de conduire|permiso de conducir|carnet de conducir|licencia de conducir|patente di guida|carta de condução|carteira de motorista|habilitação|водительск|посвідчення водія|δίπλωμα οδήγησης|運転免許|운전면허|驾照|駕照|驾驶证|駕駛執照"#
            case .languages:
                return #"sprach|\blanguages?\b|\blangues?\b|idioma|\blingu[ae]\b|língua|язык|\bмов[аи]\b|мовні|γλώσσ|語学|言語|어학|언어|语言|語言"#
            case .photo:
                return #"\bfoto\b|lichtbild|bewerbungsfoto|\bphoto\b|photograph|\bfotograf[íi]a\b|\bфото\b|фотограф|φωτογραφία|写真|사진|照片|相片"#
            }
        }
    }

    /// "Welche Informationen über mich stehen nicht im Dokument?",
    /// "Welche konkreten persönlichen Angaben zu mir enthält das Dokument
    /// nicht?": which details about the person the document gives or
    /// leaves out. Told that, the app had said it only knows what the user
    /// says in the chat, and the model that the document is fictional, so
    /// nothing is missing.
    static func asksPersonalDetails(_ lower: String) -> Bool {
        guard lower.count <= 250, matches(lower, personalQuestion), matches(lower, documentWords) else { return false }
        return lower.contains("?") || lower.contains("？") || matches(lower, questionWords)
    }

    /// Which details `source` gives: by a label ("Telefon:", a label above
    /// its value, a heading such as "Sprachkenntnisse"), the birth date by
    /// itself, an e-mail address or an international phone number as
    /// written, and the name in the title line (see `titleName`).
    static func personalDetails(in source: String) -> Set<Detail> {
        var found = labelledDetails(in: source)
        if titleName(in: source) != nil { found.insert(.name) }
        return found
    }

    /// The details `source` gives by a label or as written.
    private static func labelledDetails(in source: String) -> Set<Detail> {
        var found = Set<Detail>()
        if !DocumentFacts.birthDates(in: source).isEmpty { found.insert(.birthDate) }
        for raw in source.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "•◦▪‣·*- \u{2013}"))
            let lower = line.lowercased()
            guard !lower.isEmpty else { continue }
            if matches(lower, #"[\w.+-]+@[\w-]+\.[a-z]{2,}"#) { found.insert(.email) }
            if matches(lower, #"(?<![\d])\+\d{1,3}[\d ()/.-]{6,}\d"#) { found.insert(.phone) }
            // "geb. am 14.03.1981 in Lindau": the place after the date.
            if DocumentFacts.isAboutBirth(lower), matches(lower, #"\d{4}\s+in\s+\p{L}"#) { found.insert(.birthPlace) }
            let part: String
            if let colon = lower.firstIndex(where: { $0 == ":" || $0 == "：" }) {
                part = lower[..<colon].trimmingCharacters(in: .whitespaces)
                guard (1...40).contains(part.count), part.split(separator: " ").count <= 4 else { continue }
            } else {
                guard lower.count <= 40, lower.split(separator: " ").count <= 3,
                      lower.rangeOfCharacter(from: .decimalDigits) == nil else { continue }
                part = lower
            }
            // "E-Mail-Adresse" is no postal address.
            let email = matches(part, Detail.email.pattern)
            for detail in Detail.allCases where matches(part, detail.pattern) && !(detail == .address && email) {
                found.insert(detail)
            }
        }
        return found
    }

    /// The details the document gives, and those its text does not: two
    /// short lists. A photo can be in a PDF without being in its text, so
    /// the second list says "the text".
    static func personalAnswer(source: String, language: AppLanguage) -> String {
        let labelled = labelledDetails(in: source)
        let titled = labelled.contains(.name) ? nil : titleName(in: source)
        let found = titled == nil ? labelled : labelled.union([.name])
        let phrases = Phrases.for(language)
        let given = Detail.allCases.filter(found.contains).map { detail in
            if detail == .name, let titled { return phrases.nameInTitle.replacingOccurrences(of: "{name}", with: titled) }
            return phrases.details[detail.rawValue]
        }
        let missing = Detail.allCases.filter { !found.contains($0) }.map { phrases.details[$0.rawValue] }
        let lines = [
            given.isEmpty ? phrases.noneGiven
                : phrases.given.replacingOccurrences(of: "{list}", with: given.joined(separator: phrases.separator)),
            missing.isEmpty ? phrases.noneMissing
                : phrases.missing.replacingOccurrences(of: "{list}", with: missing.joined(separator: phrases.separator)),
        ]
        return lines.joined(separator: "\n") + "\n\n" + DocumentAnswers.Phrases.for(language).fromDocument
    }

    /// The name of the person a document is about, when its first lines,
    /// before the first heading, start with one: two to four words with a
    /// capital ("von", "van", "de", "zu" may stand between them), then
    /// perhaps a dash and a role. A chef's CV starts with "Jonas von
    /// Halden", a dash and "Sternekoch"; asked which personal details it
    /// gives, the app said none and listed the name as missing, then found
    /// it when asked directly.
    static func titleName(in source: String) -> String? {
        let lines = source.components(separatedBy: "\n")
        let first = DocumentFacts.headings(in: source).first?.line ?? lines.count
        var looked = 0
        for raw in lines.prefix(first) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("[Page ") || line.hasPrefix("[Section: ") { continue }
            if let name = personName(atStartOf: line) { return name }
            looked += 1
            if looked == 3 { break }
        }
        return nil
    }

    /// "Jonas von Halden" of that name, a dash and "Sternekoch"; nil for a
    /// title such as "Curriculum Vitae" or "Restaurant Zum Igel".
    static func personName(atStartOf line: String) -> String? {
        let head = line.components(separatedBy: CharacterSet(charactersIn: ",|·•:(\u{2013}\u{2014}"))[0]
            .components(separatedBy: " - ")[0]
            .trimmingCharacters(in: .whitespaces)
        let words = head.split(separator: " ").map(String.init)
        guard (2...6).contains(words.count), let firstWord = words.first, let lastWord = words.last,
              !nameParticles.contains(firstWord), !nameParticles.contains(lastWord) else { return nil }
        var capitals = 0
        for word in words where !nameParticles.contains(word) {
            guard let letter = word.first, letter.isUppercase,
                  word.allSatisfy({ $0.isLetter || "-'’.".contains($0) }),
                  !titleWords.contains(word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")))
            else { return nil }
            capitals += 1
        }
        let lower = head.lowercased()
        guard (2...4).contains(capitals), !matches(lower, documentTitle),
              lower.range(of: DocumentFacts.sectionWords, options: .regularExpression) == nil else { return nil }
        return head
    }

    /// Small words inside a name: "Jonas von Halden", "Anna de la Cruz".
    private static let nameParticles: Set<String> = [
        "von", "van", "de", "der", "den", "zu", "zum", "zur", "vom", "du", "da", "di", "del", "della", "dos", "das",
        "la", "le", "ten", "ter", "y", "e", "bin", "al", "el", "af", "av",
    ]

    /// Capitalized words of a title that are no name.
    private static let titleWords: Set<String> = [
        "lebenslauf", "curriculum", "vitae", "bewerbung", "anschreiben", "zeugnis", "arbeitszeugnis", "restaurant",
        "hotel", "café", "cafe", "firma", "dokument", "akte", "profil", "kurzprofil", "resume", "résumé", "cv",
        "testdokument", "seite", "page", "herr", "frau", "dr", "prof", "mr", "mrs", "ms", "fiktive", "fiktives",
        "fiktiver", "persönliche", "daten", "angaben", "personal", "details", "information", "kontakt", "contact",
        "gmbh", "ag", "kg", "inc", "ltd", "llc", "verlag", "universität", "university", "schule", "school",
    ]

    // MARK: - Lengths in words

    /// "4 Jahre", "3 Jahre und 4 Monate", "7 Monate", in `language`.
    static func duration(_ months: Int, language: AppLanguage) -> String {
        let years = months / 12
        let rest = months % 12
        func slavic(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
            let last = n % 10
            let lastTwo = n % 100
            if last == 1 && lastTwo != 11 { return "\(n) \(one)" }
            if (2...4).contains(last) && !(12...14).contains(lastTwo) { return "\(n) \(few)" }
            return "\(n) \(many)"
        }
        let parts: (year: (Int) -> String, month: (Int) -> String, joiner: String)
        switch language {
        case .german: parts = ({ $0 == 1 ? "1 Jahr" : "\($0) Jahre" }, { $0 == 1 ? "1 Monat" : "\($0) Monate" }, " und ")
        case .french: parts = ({ $0 == 1 ? "1 an" : "\($0) ans" }, { "\($0) mois" }, " et ")
        case .spanish: parts = ({ $0 == 1 ? "1 año" : "\($0) años" }, { $0 == 1 ? "1 mes" : "\($0) meses" }, " y ")
        case .italian: parts = ({ $0 == 1 ? "1 anno" : "\($0) anni" }, { $0 == 1 ? "1 mese" : "\($0) mesi" }, " e ")
        case .portuguese: parts = ({ $0 == 1 ? "1 ano" : "\($0) anos" }, { $0 == 1 ? "1 mês" : "\($0) meses" }, " e ")
        case .russian: parts = ({ slavic($0, "год", "года", "лет") }, { slavic($0, "месяц", "месяца", "месяцев") }, " и ")
        case .ukrainian: parts = ({ slavic($0, "рік", "роки", "років") }, { slavic($0, "місяць", "місяці", "місяців") }, " і ")
        case .greek: parts = ({ $0 == 1 ? "1 έτος" : "\($0) έτη" }, { $0 == 1 ? "1 μήνας" : "\($0) μήνες" }, " και ")
        case .japanese: parts = ({ "\($0)年" }, { "\($0)か月" }, "")
        case .korean: parts = ({ "\($0)년" }, { "\($0)개월" }, " ")
        case .mandarin: parts = ({ "\($0)年" }, { "\($0)个月" }, "")
        case .cantonese, .traditionalChinese: parts = ({ "\($0)年" }, { "\($0)個月" }, "")
        case .english, .automatic: parts = ({ $0 == 1 ? "1 year" : "\($0) years" }, { $0 == 1 ? "1 month" : "\($0) months" }, " and ")
        }
        if years == 0 && rest > 0 { return parts.month(rest) }
        if rest == 0 { return parts.year(years) }
        return parts.year(years) + parts.joiner + parts.month(rest)
    }

    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - Words

    /// Headings that are the document's own title.
    static let documentTitle =
        #"akte\b|lebenslauf|curriculum|résumé|\bresume\b|\bcv\b|bewerbung|currículum|currículo|curricolo|резюме|βιογραφικό|履歴書|이력서|简历|簡歷|履歷"#

    static let internshipWords =
        #"praktik|internship|\binterns?\b|\bstages?\b|prácticas|pasantía|tirocin|estágio|стажир|практик|стажуван|πρακτική|インターン|実習|인턴|실습|实习|實習"#

    static let schoolingWords =
        #"schule|schulbildung|schulzeit|\bschools?\b|schooling|\beducation\b|\bécoles?\b|scolarit|escuelas?|colegios?|\bscuol[ae]\b|istruzione|\bescolas?\b|школ|учебн\w* заведени|образовани|навчальн\w* заклад|освіт|σχολεί|εκπαίδευσ|学校|学歴|학교|학력|学历|學歷|學校"#

    /// Duties. "Tätigkeit", not "tätig": "Wo war ich tätig?" asks for work.
    static let taskWords =
        #"aufgabe|tätigkeit|verantwortung|zuständigkeit|\btasks?\b|duties|responsibilit|tâches|\bmissions\b|responsabilit|tareas|funciones|compiti|mansioni|tarefas|funções|обязанност|задач|обов'язк|обовязк|завдан|καθήκοντ|αρμοδιότητ|業務|職務|担当|업무|담당|직무|职责|職責|任务|任務|工作内容|工作內容|负责|負責"#

    static let awardWords =
        #"auszeichnung|\bpreise?\b|ehrung|\bsterne?\b|michelin|\bawards?\b|\bprizes?\b|honou?rs|\bstars?\b|distinction|récompense|\bprix\b|étoiles?|premios?|estrellas?|riconosciment|\bpremi\b|prêmios?|estrelas?|наград|преми|звёзд|звезд|нагород|премі|зірк|βραβε|διακρίσ|αστέρ|受賞|表彰|ミシュラン|수상|미쉐린|奖项|獎項|荣誉|榮譽|获奖|獲獎|得獎|米其林"#

    /// Work, in a question or a sentence: the places ("Restaurants",
    /// "Arbeitgeber") and the verbs ("gearbeitet", "beschäftigt").
    static let workWords =
        #"restaurant|arbeitsstelle|arbeitsplatz|arbeitsplätze|arbeitgeber|beschäftigung|beschäftigt|berufserfahrung|berufslaufbahn|berufliche station|\bstellen?\b|\bjobs?\b|anstellung|angestellt|gearbeitet|arbeitete|\barbeit\b|\barbeite\b|berufstätig|\btätig\b|\bfirmen\b|\bbetrieb|employer|employment|employed|workplace|work experience|\bworked\b|\bwork(ing)?\b|\bpositions?\b|\bemplois?\b|\bpostes?\b|employeur|travaill|restaurante|\bempleos?\b|trabaj|\bpuestos?\b|empleador|ristorant|lavor|impieg|datori? di lavoro|\bempregos?\b|trabalh|empregador|ресторан|работ|робот|роботодав|εστιατόρι|εργασ|δούλε|εργοδότ|レストラン|職場|勤務|職歴|働い|레스토랑|식당|직장|근무|경력|일했|餐厅|餐廳|工作|雇主|僱主|任职|任職|上班|返工"#

    static let workHeadingWords =
        #"beruf|arbeit|erfahrung|werdegang|beschäftigung|anstellung|stationen|praxis|ausbildung|experience|employment|\bwork|career|expérience|emploi|parcours|experiencia|empleo|trayectoria|esperienz|lavor|experiência|emprego|carreira|опыт|работ|карьер|досвід|робот|кар'єр|εμπειρ|εργασ|職歴|経歴|경력|工作|经历|經歷"#

    /// A request for a list: "Liste ... auf", "Nenne alle ...", "Welche
    /// Restaurants ...", "List all ...", "Which schools ...".
    static let listPattern =
        #"\b(liste\w*|auflisten|aufzählen|zähle|zähl|nenne\w*|nenn|gib|zeige?|übersicht|alle|sämtliche|welche[nrms]?|was für|list|name|show|give|enumerate|overview|all|every|which|what|énumère\w*|cite\w*|quel(le)?s|tou(te)?s|indique\w*|enumera\w*|lista|indica|cuáles|cuales|qué|todos|todas|elenca|quali|tutti|tutte|quais|перечисл\w*|назови\w*|какие|каких|все|всех|перелічи\w*|назви\w*|які|яких|усі|всі|απαρίθμησε|ποια|ποιες|ποιοι|ποιους|όλα|όλες|όλους)\b|一覧|挙げ|教えて|どの|すべて|全部|나열|모든|어떤|어느|알려|列出|列举|列舉|哪些|哪个|哪個|所有|邊啲|邊間|有咩"#

    /// A clause that as a whole leaves something out: "Lass Schulen und
    /// Praktika weg", "Praktikum und Schulen dürfen nicht erscheinen",
    /// "leave out the schools", "the internship must not appear".
    static let leaveOutClause =
        #"\blass\w*\b.*\bweg\b|\bweg ?(?:lassen|gelassen)\b|\b(?:dürfen|darf|sollen|soll|sollten|sollte|müssen|muss)\b.*\b(?:nicht|nie)\b|\bnicht\s+(?:mit\s+)?(?:aufführen|nennen|auflisten|erwähnen|berücksichtigen|einbeziehen|mitzählen|anzeigen|erscheinen)\b|\b(?:schließ|schliess)\w*\b.*\baus\b|\bausschließen\b|\bausgeschlossen\b|\bleave\b.*\bout\b|\b(?:must|should|may|shall)\s*(?:not|n't)\b|\bnot\s+(?:be\s+)?(?:included|listed|shown|mentioned)\b|\b(?:laisse|laissez)\b.*\b(?:de côté|tomber)\b|\bne\b.*\bpas\b|\bn'(?:apparaiss|apparaît|figur)\w*|\bno\s+(?:aparezcan|deben|debe)\b|\bnon\s+(?:devono|deve|vanno)\b|\bnão\s+(?:devem|deve)\b|\bне\s+(?:должн\w*|надо|нужно|повинн\w*|треба|потрібно)|\bδεν\s+πρέπει\b"#

    /// A word that leaves out what follows it: "ohne Praktika", "außer den
    /// Schulen", "except the internship", "exclude the schools".
    static let leaveOutBefore =
        #"\b(?:ohne|außer|ausser|ausgenommen|abgesehen von|exklusive|nicht|keine|keinen|except|excluding|exclude|without|other than|apart from|not|omit|skip|ignore|(?:do not|don't|dont)\s+(?:include|list|mention|show|name|add|count)|sauf|sans|excepté|hormis|à part|à l'exception des?|exclus|exclue|exclure|omets|omettez|ignorez|n'inclus pas|n'incluez pas|excepto|salvo|sin|menos|aparte de|a excepción de|excluye|excluya|omite|omita|deja fuera|deje fuera|no\s+(?:incluyas|incluya|menciones|mencione|pongas|ponga|listes|enumeres)|tranne|eccetto|senza|ad eccezione di|escludi|escluda|ometti|ometta|lascia fuori|tralascia|non\s+(?:includere|elencare|mettere|citare|menzionare|includa)|exceto|sem|com exceção de|à exceção de|exclua|excluir|deixe de fora|não\s+(?:inclua|incluir|liste|listar|coloque|cite|mencione)|кроме|без|за исключением|исключая|исключи\w*|пропусти\w*|убери\w*|не\s+(?:включай\w*|называй\w*|указывай\w*|перечисляй\w*|упоминай\w*|називай\w*|вказуй\w*|перелічуй\w*|згадуй\w*)|крім|окрім|за винятком|виключи\w*|прибери\w*|εκτός από|εκτός|χωρίς|όχι|εξαίρεσε|εξαιρέστε|παράλειψε|παραλείψτε|μην\s+\S+)\b"#

    /// Where what is left out ends: the request goes on ("ohne Schulen
    /// alle Restaurants").
    static let leaveOutStop =
        #"^(?:alle|all|every|nenne\w*|nenn|liste\w*|list|name|show|zeige?|mit|with|avec|con|com|jeweils|each|bitte|please)$"#

    /// Chinese, Japanese and Korean, which leave out what is beside the
    /// word: "学校以外", "학교 말고", "除了学校以外".
    static let leaveOutAround =
        #"[^、。，,\s]{1,15}(?:以外|を除いて|を除く|を除き|は除外|は除いて|は含めない|は含めず|は不要|は抜き|抜きで)|(?:[^,.\s]{1,15}\s+){0,2}[^,.\s]{1,15}\s*(?:말고|빼고|제외하고|제외|없이)|(?:除了|除咗)[^，。,、？?！!]{1,12}?(?:以外|之外|外)|(?:不包括|不包含|不含|不算|排除|去掉|扣掉|唔包括|唔計)[^，。,、？?！!的]{1,10}|[^，。,、？?！!]{1,10}除外"#

    /// "nicht nur": more, not less.
    static let notOnlyWords =
        #"nicht nur|not only|non seulement|no solo|no sólo|non solo|não só|não apenas|не только|не лише|не тільки|όχι μόνο"#

    static let firstPattern =
        #"\b(zuerst|als erste[snr]?|erste[nrsm]?|anfangs|zu beginn|first|earliest|premi(er|ère|ers|ères)|primer[oa]?|primeir[oa]|prim[oa]|перв\w*|сначала|перш\w*|спочатку|πρώτ\w*)\b|最初|初めて|처음|첫|最早|第一|最先"#

    static let lastPattern =
        #"\b(zuletzt|als letzte[snr]?|letzte[nrsm]?|jüngste[nrsm]?|last|latest|most recent|derni(er|ère|ers|ères)|últim[oa]s?|ultim[oa]|послед\w*|останн\w*|τελευταί\w*)\b|最後|最新|直近|마지막|최근|最后|最近"#

    /// "letztes Jahr" is a year, not the last job.
    private static let notEndsPattern =
        #"\b(letzte[ns]? (jahr|monat|woche)|vorletzte\w*|last (year|month|week)|l'année dernière|el año pasado|l'anno scorso|o ano passado|в прошлом году|минулого року)\b|去年|昨年|작년"#

    /// "insgesamt", "zusammen", "in total".
    static let totalPattern =
        #"\b(insgesamt|zusammen|zusammengerechnet|gesamt\w*|summe|addier\w*|in total|total|altogether|combined|in sum|add up|au total|en tout|en total|in totale|complessivamente|no total|ao todo|всего|в сумме|итого|загалом|усього|разом|συνολικά|συνολική)\b|合計|全部で|합계|총|总共|總共|一共|合共|总计|總計|加起來|加埋"#

    private static let durationPattern =
        #"\b(wie lange|wie viele jahre|wieviele jahre|wie viel zeit|wie viele monate|\w*dauer|how long|how many years|how much time|how many months|combien de temps|combien d'années|cuánto tiempo|cuántos años|quanto tempo|quanti anni|quantos anos|сколько лет|сколько времени|скільки років|скільки часу|πόσα χρόνια|πόσο καιρό|πόσο διάστημα)\b|何年|どのくらい|どれくらい|몇 년|얼마나|多少年|多久|多长时间|多長時間|幾多年|幾耐|幾年"#

    /// "Addiere nur die Beschäftigungszeiträume": a sum asked for directly.
    private static let addPattern =
        #"\b(addier\w*|zusammenrechnen|rechne\w* zusammen|add up|add together|additionne\w*|suma\w*|somma\w*|soma\w*|сложи\w*|додай\w*|πρόσθεσε)\b|足し|더해|相加|加起来|加起來|加總|加埋"#

    /// Details about the person: "Informationen über mich", "persönliche
    /// Angaben", "personal details".
    private static let personalQuestion =
        #"(angaben|informationen|infos?|daten|details|fakten)\b.{0,40}\b(über mich|zu mir|von mir|zur person|über die person)|persönliche\w* (angaben|daten|informationen|infos|details)|(information|details|data|facts|info)\b.{0,30}\b(about me|on me|about the person)|personal (details|information|data|info)|(informations?|données|détails)\b.{0,30}(sur moi|me concernant|personnelles)|(información|datos|detalles)\b.{0,30}(sobre mí|personales)|(informazioni|dati|dettagli)\b.{0,30}(su di me|personali)|(informações|dados|detalhes)\b.{0,30}(sobre mim|pessoais)|(информаци\w*|сведени\w*|данн\w*)\b.{0,30}(обо мне|личн\w*|персональн\w*)|(личн\w*|персональн\w*) (данн|сведени|информаци)|(інформаці\w*|відомост\w*|дан\w*)\b.{0,30}(про мене|особист\w*|персональн\w*)|(особист\w*|персональн\w*) (дан|відомост|інформаці)|(πληροφορίες|στοιχεία)\b.{0,30}(για μένα|προσωπικ)|προσωπικά στοιχεία|個人情報|私(について|に関する)|개인 ?정보|나에 대한|내 정보|个人信息|個人資料|個人資訊|個人信息|关于我|關於我"#

    private static let documentWords =
        #"dokument|lebenslauf|akte\b|\bcv\b|\bpdf\b|datei|document|resume|résumé|\bfile\b|documento|currículum|curriculum|curricolo|currículo|документ|резюме|έγγραφο|βιογραφικό|文書|書類|履歴書|문서|이력서|文档|文件|文檔|檔案|简历|簡歷|履歷"#

    private static let questionWords =
        #"\b(welche\w*|was|wo|which|what|quel\w*|qu'|qué|cuál\w*|quali|quale|quais|qual|какие|что|які|що|ποια|τι)\b|何|どの|어떤|무엇|哪些|什么|什麼|咩|邊啲"#
}
