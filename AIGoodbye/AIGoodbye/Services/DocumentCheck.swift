//
//  DocumentCheck.swift
//  AIGoodbye
//
//  "Stimmen diese Angaben?" after an answer about a document: the app
//  checks that answer against the document itself.
//
//  Asked whether its own summary of a CV was right, the smallest model
//  called the correct age "mathematisch falsch", added up the ages at two
//  schools and compared the sum with the age today, confirmed an island in
//  Europe as lying in South America, did not notice that an internship
//  abroad had turned into studies there, and let "ausschließlich den
//  Zeitraum von ... bis ..." stand although the document has an entry years
//  later. A model asked to find its own mistakes makes new ones. The birth
//  date, ages, the periods of entries, whether an entry was study or work,
//  and which years the document covers can all be read off the document,
//  so the app compares those itself, says which statements are right and
//  which are not, and that it cannot check the rest. General knowledge
//  (where a place is) comes from the caller's `factCheck`.
//
//  The document can be an exported chat about another document: "Du",
//  the question, "AiGoodbye", the answer. Then what the app itself said
//  from that document is the document's word; the user's questions and
//  the model's answers in it are not.
//

import Foundation

nonisolated enum DocumentCheck {

    /// What the app says about one statement of the answer.
    struct Finding: Equatable {
        let right: Bool
        let text: String
    }

    /// How many statements one check lists.
    static let maximumFindings = 10

    // MARK: - The question

    /// "Stimmen diese Angaben?", "Ist das richtig?", "Stimmt das so?",
    /// "Überprüfe deine Antwort", "Are these details correct?", "Is that
    /// right?" and the same in the other 12 app languages: a request to
    /// check the answer just before. Every sentence of the message must ask
    /// that (or only thank); "Stimmt es, dass Halifax in Kanada liegt?"
    /// asks about the world, not about the answer.
    static func asksToVerify(_ question: String) -> Bool {
        let asked = DocumentAnswers.withoutAttachmentLabel(question)
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
        guard (1...200).contains(asked.count) else { return false }
        let sentences = asked.components(separatedBy: CharacterSet(charactersIn: "?!.;\u{037E}？！。；\n"))
            .map { part in
                part.replacingOccurrences(of: #"[,:"„“”«»¿¡()、，]"#, with: " ", options: .regularExpression)
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
            .filter { !$0.isEmpty }
        let asks = sentences.filter { $0.range(of: verifyPattern, options: .regularExpression) != nil }
        return !asks.isEmpty && sentences.allSatisfy {
            asks.contains($0) || $0.range(of: thanksPattern, options: .regularExpression) != nil
        }
    }

    // MARK: - The check

    /// The app's own check of `previousAnswer` against `source` (the chat's
    /// document text); nil when the question asks for no check, or nothing
    /// in the answer can be checked (then the model answers as before).
    ///
    /// - Parameter factCheck: a general-knowledge check of one sentence of
    ///   the answer, nil when it has nothing to object to; what it returns
    ///   is listed as a statement that is not correct.
    static func answer(for question: String, previousAnswer: String, source: String, language: AppLanguage,
                       today: Date = Date(), timeZone: TimeZone = .current,
                       factCheck: (String) -> String? = { _ in nil }) -> String? {
        // A check of the app's own check would only quote it back.
        guard asksToVerify(question), !source.isEmpty, !isOwnCheck(previousAnswer) else { return nil }
        let checker = Checker(source: source, language: language, today: today, timeZone: timeZone)
        var findings: [Finding] = []
        var unchecked = false
        for sentence in statements(in: previousAnswer) {
            var found = checker.check(sentence)
            if let general = factCheck(sentence)?.trimmingCharacters(in: .whitespacesAndNewlines), !general.isEmpty {
                found.append(Finding(right: false, text: general))
            }
            if found.isEmpty, isClaim(sentence) { unchecked = true }
            for finding in found where !findings.contains(finding) { findings.append(finding) }
        }
        guard !findings.isEmpty else { return nil }
        let phrases = Phrases.for(language)
        var lines = [phrases.intro]
        lines += capped(findings).map { "• " + ($0.right ? phrases.right : phrases.wrong) + $0.text }
        if unchecked { lines.append(phrases.unchecked) }
        return lines.joined(separator: "\n") + "\n\n" + phrases.footer
    }

    /// At most `maximumFindings`, in the answer's order; what is wrong
    /// comes first when there are more.
    private static func capped(_ findings: [Finding]) -> [Finding] {
        guard findings.count > maximumFindings else { return findings }
        let order = findings.indices.filter { !findings[$0].right } + findings.indices.filter { findings[$0].right }
        let kept = Set(order.prefix(maximumFindings))
        return findings.indices.filter(kept.contains).map { findings[$0] }
    }

    private static func isOwnCheck(_ answer: String) -> Bool {
        let flat = collapsed(answer)
        return phrases.values.contains { flat.contains(collapsed($0.footer)) }
    }

    /// A sentence that says something: not a heading ("Zusammenfassung:"),
    /// a question, or the line the app writes under its own answers.
    private static func isClaim(_ sentence: String) -> Bool {
        guard sentence.filter(\.isLetter).count >= 6, let last = sentence.last,
              !":：?？".contains(last) else { return false }
        return !DocumentAnswers.phrases.values.contains { $0.fromDocument == sentence || $0.computed == sentence }
    }

    // MARK: - Checking one sentence

    private struct Checker {
        let facts: String
        let phrases: Phrases
        let answerPhrases: DocumentAnswers.Phrases
        let language: AppLanguage
        let timeZone: TimeZone
        let calendar: Calendar
        let today: Date
        let currentYear: Int
        let birth: (key: DocumentFacts.DateKey, date: Date)?
        let document: DocumentFacts.Document
        let entries: [DocumentLookup.Entry]
        /// The entries with a period, in the document's order.
        let dated: [Int]

        init(source: String, language: AppLanguage, today: Date, timeZone: TimeZone) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let currentYear = calendar.component(.year, from: today)
            let facts = DocumentCheck.facts(in: source, currentYear: currentYear)
            let entries = DocumentLookup.entries(in: facts, currentYear: currentYear)
            self.facts = facts
            phrases = Phrases.for(language)
            answerPhrases = DocumentAnswers.Phrases.for(language)
            self.language = language
            self.timeZone = timeZone
            self.calendar = calendar
            self.today = today
            self.currentYear = currentYear
            birth = DocumentCheck.birth(in: facts, timeZone: timeZone)
            document = DocumentFacts.Document(facts)
            self.entries = entries
            dated = entries.indices.filter { DocumentCheck.isPeriod(entries[$0]) }
        }

        typealias Claim = (right: Bool, text: String)

        func check(_ sentence: String) -> [Finding] {
            var claims: [Claim] = []
            var birthRange: Range<String.Index>?
            if let claim = birthClaim(in: sentence) {
                claims.append(claim.result)
                birthRange = claim.range
            }
            claims += ages(in: sentence)
            let groups = DocumentCheck.groups(in: sentence, currentYear: currentYear)
                .filter { group in birthRange.map { !group.range.overlaps($0) } ?? true }
            if let only = onlyPeriod(in: sentence, groups: groups) {
                claims.append(only)
            } else {
                claims += entryPeriods(in: sentence, groups: groups)
            }
            if let study = studies(in: sentence) { claims.append(study) }
            if claims.isEmpty, let missing = missingDates(in: sentence) { claims.append(missing) }
            guard DocumentCheck.matches(sentence, DocumentCheck.deniedPattern) else {
                return claims.map { Finding(right: $0.right, text: $0.text) }
            }
            // "Das Alter von 45 Jahren ist mathematisch falsch": the age it
            // calls wrong is the right one, so the sentence is what is
            // wrong. What it rightly calls wrong is left alone.
            return claims.filter { $0.right }.map {
                Finding(right: false, text: fill(phrases.denied, ["quote": DocumentCheck.quote(sentence), "fact": $0.text]))
            }
        }

        // MARK: Birth date

        /// A date the sentence gives as the birth date: right after words
        /// that say so ("Geburtsdatum: 14. März 1981"), or followed by them
        /// ("1. Januar 2020 (laut Dokument das Geburtsdatum)", "1981 geboren").
        func birthClaim(in sentence: String) -> (result: Claim, range: Range<String.Index>)? {
            guard let birth else { return nil }
            var previousEnd = sentence.startIndex
            for found in DocumentFacts.dates(in: sentence) {
                let start = found.range.lowerBound
                // A year alone only right beside the word: in "Geburtsort
                // Lindau, Schule 1988", 1988 is no birth year.
                let reach = found.key.day == nil ? 15 : 40
                let windowStart = sentence.index(start, offsetBy: -reach, limitedBy: previousEnd) ?? previousEnd
                let before = String(sentence[windowStart..<start])
                let after = String(sentence[found.range.upperBound...].prefix(48))
                previousEnd = found.range.upperBound
                guard DocumentFacts.isAboutBirth(before)
                        || after.range(of: DocumentCheck.birthAfterPattern, options: [.regularExpression, .caseInsensitive]) != nil
                else { continue }
                let key = found.key
                let right: Bool
                switch (key.day, key.month) {
                case (.some, .some): right = key == birth.key
                case (nil, let month?): right = key.year == birth.key.year && month == birth.key.month
                default: right = key.year == birth.key.year
                }
                let claimed = String(sentence[found.range])
                let text = right
                    ? fill(phrases.birthRight, ["claimed": claimed])
                    : fill(phrases.birthWrong, ["claimed": claimed, "date": long(birth.date)])
                return ((right, text), found.range)
            }
            return nil
        }

        // MARK: Ages

        /// Each clause with one age and the day or year it is for ("Heute
        /// (10. Dezember 2026): 45 Jahre", "Am 1. Januar 2020 war er 38
        /// Jahre alt"), worked out again from the document's birth date.
        func ages(in sentence: String) -> [Claim] {
            guard let birth else { return [] }
            var result: [Claim] = []
            for clause in DocumentCheck.clauses(in: sentence) {
                // "1. Januar 2020 (laut Dokument das Geburtsdatum): 38 Jahre"
                // is the age on that day; the mark is about the date.
                let text = String(sentence[clause])
                    .replacingOccurrences(of: DocumentCheck.birthMarkPattern, with: "", options: .regularExpression)
                let numbers = DocumentCheck.ageNumbers(in: text)
                guard numbers.count == 1, let claimed = numbers.first, (0...130).contains(claimed) else { continue }
                // The birth date is not the day an age is for: "geboren am
                // 14. März 1981, heute 45 Jahre alt".
                let aboutBirth = DocumentFacts.isAboutBirth(text)
                let births = DocumentFacts.dates(in: text).filter {
                    $0.key == birth.key || (aboutBirth && $0.key.day == nil && $0.key.year == birth.key.year)
                }.map(\.range)
                let reference = DocumentCheck.removing(births, from: text)
                switch DocumentAnswers.target(for: reference, previousQuestions: [], previousAnswer: nil, birth: birth.key) {
                case .today:
                    result.append(age(claimed, on: today, birth: birth))
                case .day(let parts):
                    guard let date = calendar.date(from: parts), date >= birth.date else { continue }
                    result.append(age(claimed, on: date, birth: birth))
                case .years(let years) where years.count == 1 && years.lowerBound >= birth.key.year:
                    result.append(age(claimed, in: years.lowerBound, birth: birth))
                default:
                    // Several years, or a time the clause only points at
                    // ("damals"): nothing to work out.
                    continue
                }
            }
            return result
        }

        private func age(_ claimed: Int, on date: Date, birth: (key: DocumentFacts.DateKey, date: Date)) -> Claim {
            let years = calendar.dateComponents([.year], from: birth.date, to: date).year ?? 0
            let when = fill(phrases.onDay, ["date": long(date)])
            if claimed == years {
                return (true, fill(phrases.ageRight, ["age": String(claimed), "when": when, "birth": long(birth.date)]))
            }
            return (false, fill(phrases.ageWrong, ["claimed": String(claimed), "when": when, "birth": long(birth.date),
                                                   "age": String(years)]))
        }

        /// In a year with the birthday in it, either age is right.
        private func age(_ claimed: Int, in year: Int, birth: (key: DocumentFacts.DateKey, date: Date)) -> Claim {
            let born = birth.key.year
            let newYear = birth.key.month == 1 && birth.key.day == 1
            let possible = year == born ? [0] : (newYear ? [year - born] : [year - born - 1, year - born])
            let when = fill(phrases.inYear, ["year": answerPhrases.yearLabel(year)])
            if possible.contains(claimed) {
                return (true, fill(phrases.ageRight, ["age": String(claimed), "when": when, "birth": long(birth.date)]))
            }
            let right = possible.count == 2
                ? fill(phrases.either, ["a": String(possible[0]), "b": String(possible[1])])
                : String(possible[0])
            return (false, fill(phrases.ageWrong, ["claimed": String(claimed), "when": when, "birth": long(birth.date),
                                                   "age": right]))
        }

        // MARK: Periods

        /// What the sentence names in the document, and which entries that is.
        struct Named {
            let range: Range<String.Index>
            let phrase: String
            let entries: Set<Int>
            let dated: Set<Int>
        }

        func named(in sentence: String) -> [Named] {
            let periods = Set(dated)
            return document.entities(in: sentence).compactMap { entity in
                let lines = Set(entity.lines)
                // Not the personal data: "Lindau" as the birthplace is no stay there.
                let all = Set(entries.indices.filter {
                    !lines.isDisjoint(with: entries[$0].lines) && !DocumentCheck.isPersonal(entries[$0])
                })
                guard !all.isEmpty else { return nil }
                return Named(range: entity.range, phrase: String(sentence[entity.range]), entries: all,
                             dated: all.intersection(periods))
            }
        }

        /// Each period in the sentence against the entries it is said of.
        /// With one period in a clause, it is said of everything the clause
        /// names, and the entry they share is the one to compare with
        /// ("Harbor Point Middle School: Portland, U.S.A. (1993 - 1994)": the
        /// school, not every entry in the U.S.A.). Otherwise each period goes
        /// with the name nearest to it.
        func entryPeriods(in sentence: String, groups: [Group]) -> [Claim] {
            guard !groups.isEmpty else { return [] }
            let names = named(in: sentence).filter { !$0.dated.isEmpty }
            guard !names.isEmpty else { return [] }
            let clauses = DocumentCheck.clauses(in: sentence)
            var result: [Claim] = []
            for group in groups {
                let clause = clauses.first { $0.contains(group.range.lowerBound) } ?? sentence.startIndex..<sentence.endIndex
                let together = groups.filter { clause.contains($0.range.lowerBound) }.count
                let inClause = names.filter { $0.range.overlaps(clause) }
                var chosen = inClause
                if together > 1 || inClause.isEmpty {
                    let pool = inClause.isEmpty ? names : inClause
                    let gap = { (name: Named) in DocumentCheck.gap(name.range, group.range, in: sentence) }
                    guard let nearest = pool.min(by: { gap($0) < gap($1) }), gap(nearest) <= 60 else { continue }
                    chosen = [nearest]
                }
                guard let first = chosen.first,
                      let subject = chosen.min(by: { ($0.dated.count, -$0.phrase.count) < ($1.dated.count, -$1.phrase.count) })
                else { continue }
                let common = chosen.dropFirst().reduce(first.dated) { $0.intersection($1.dated) }
                let candidates = (common.isEmpty ? chosen.reduce(Set<Int>()) { $0.union($1.dated) } : common).sorted()
                // From its first name on ("wieder am Bodensee" is "Bodensee"),
                // and without a colon before the one the bullet adds.
                var phrase = subject.phrase.replacingOccurrences(of: ":", with: ",")
                if let name = phrase.firstIndex(where: \.isUppercase) { phrase = String(phrase[name...]) }
                result.append(judge(group, subject: phrase, candidates: candidates))
            }
            return result
        }

        private func judge(_ group: Group, subject: String, candidates: [Int]) -> Claim {
            let spans = candidates.compactMap { index in DocumentCheck.span(of: entries[index]).map { (index, $0) } }
            var periods: [String] = []
            for index in candidates {
                if let period = entries[index].period, !periods.contains(period), periods.count < 3 { periods.append(period) }
            }
            func values(_ period: String) -> [String: String] {
                ["subject": subject, "claimed": group.text, "period": period]
            }
            if spans.contains(where: { $0.1.same(as: group.span) }) {
                return (true, fill(phrases.periodRight, values("")))
            }
            if let inside = spans.first(where: { group.span.within($0.1) }) {
                return (true, fill(phrases.periodWithin, values(entries[inside.0].period ?? "")))
            }
            // "U.S.A. 1992 - 1994" over two schools there, one after the other.
            let merged = DocumentCheck.merged(spans.map(\.1))
            if merged.contains(where: { $0.low <= group.span.start.year && group.span.end.year <= $0.high }) {
                return (true, fill(phrases.periodWithin, values(periods.joined(separator: ", "))))
            }
            return (false, fill(phrases.periodWrong, values(periods.joined(separator: ", "))))
        }

        /// "Die Angaben beziehen sich ausschließlich auf den Zeitraum von
        /// 1992 bis 1994": wrong when the document (or what the sentence
        /// names in it) has entries outside that time.
        func onlyPeriod(in sentence: String, groups: [Group]) -> Claim? {
            guard DocumentCheck.matches(sentence, DocumentCheck.onlyPattern),
                  !DocumentCheck.matches(sentence, DocumentCheck.notOnlyPattern),
                  let range = groups.first(where: { $0.span.start.year < $0.span.end.year }) else { return nil }
            let names = named(in: sentence).filter { !$0.dated.isEmpty }
            let scope = names.isEmpty ? dated : names.reduce(Set<Int>()) { $0.union($1.dated) }.sorted()
            guard !scope.isEmpty else { return nil }
            let outside = scope.filter { index in
                guard let span = DocumentCheck.span(of: entries[index]) else { return false }
                return span.start.year < range.span.start.year || span.end.year > range.span.end.year
            }
            let quote = DocumentCheck.quote(sentence)
            guard !outside.isEmpty else { return (true, fill(phrases.onlyRight, ["quote": quote])) }
            return (false, fill(phrases.onlyWrong, [
                "quote": quote,
                "entries": outside.prefix(3).map { describe(entries[$0], heading: false, limit: 40) }.joined(separator: "; "),
            ]))
        }

        /// Years and months the document does not give at all ("Für 2005
        /// steht im Dokument kein Eintrag"), when nothing else in the
        /// sentence could be checked. This year is no invention.
        func missingDates(in sentence: String) -> Claim? {
            guard !sentence.contains("?") else { return nil }
            var missing: [String] = []
            for text in DocumentFacts.unsupportedDates(in: sentence, source: facts, currentYear: currentYear) {
                guard let key = DocumentFacts.dates(in: text).first?.key, key.day == nil, key.year != currentYear,
                      !missing.contains(text) else { continue }
                missing.append(text)
            }
            guard !missing.isEmpty else { return nil }
            return (false, fill(phrases.notInDocument, ["quote": DocumentCheck.quote(sentence),
                                                       "dates": missing.joined(separator: ", ")]))
        }

        // MARK: Study or work

        /// "Er studierte in Kanada" where the document has only an internship
        /// or a job there: no entry the sentence names is schooling, under a
        /// heading of schooling or in its own words.
        func studies(in sentence: String) -> Claim? {
            guard let study = sentence.range(of: DocumentCheck.studyPattern, options: [.regularExpression, .caseInsensitive]),
                  !DocumentCheck.matches(sentence, DocumentCheck.negationPattern) else { return nil }
            let names = named(in: sentence)
            let clause = DocumentCheck.clauses(in: sentence).first { $0.contains(study.lowerBound) }
                ?? sentence.startIndex..<sentence.endIndex
            // The names in the clause that says it ("Er studierte in Kanada"
            // of "... und hat ein Praktikum dort absolviert"), else the sentence's.
            let inClause = names.filter { $0.range.overlaps(clause) }
            let chosen = inClause.isEmpty ? names : inClause
            let indices = chosen.reduce(Set<Int>()) { $0.union($1.entries) }.sorted()
            guard !indices.isEmpty, !indices.contains(where: { DocumentCheck.isEducation(entries[$0]) }) else { return nil }
            return (false, fill(phrases.studyWrong, [
                "quote": DocumentCheck.quote(inClause.isEmpty ? sentence : String(sentence[clause])),
                "entries": indices.prefix(2).map { describe(entries[$0], heading: true, limit: 70) }.joined(separator: "; "),
            ]))
        }

        // MARK: Writing

        /// An entry as `DocumentLookup` lists it: "01/99 - 07/99: Praktikum
        /// als Röstmeister, ... (unter „Praktika“)".
        private func describe(_ entry: DocumentLookup.Entry, heading: Bool, limit: Int) -> String {
            var text = entry.text
            // An exported chat's line ends in its heading, "(unter „Praktika“)":
            // kept whole, or left out with the heading.
            var section = ""
            let unders = DocumentAnswers.phrases.values.compactMap { $0.under.components(separatedBy: "{heading}").first }
            if text.hasSuffix(")"), let open = text.range(of: " (", options: .backwards),
               unders.contains(where: { !$0.isEmpty && text[open.upperBound...].hasPrefix($0) }) {
                section = String(text[open.lowerBound...])
                text = String(text[..<open.lowerBound])
            }
            text = DocumentCheck.shortened(text, limit: limit)
            var line = entry.period.map { text.isEmpty ? $0 : $0 + ": " + text } ?? text
            if heading, let title = entry.heading {
                line += " (" + answerPhrases.under.replacingOccurrences(of: "{heading}", with: title) + ")"
            } else if heading {
                line += section
            }
            return line
        }

        private func long(_ date: Date) -> String {
            DocumentAnswers.longDate(date, language: language, timeZone: timeZone)
        }

        private func fill(_ template: String, _ values: [String: String]) -> String {
            values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }
    }

    // MARK: - The document's facts

    private enum Speaker { case user, app }

    /// The name above the app's answers in an exported chat, as
    /// `LegalText.appName` writes it.
    private static let appLabel = "AiGoodbye"

    /// "You" above the user's messages in an exported chat, in every app language.
    private static let userLabels: Set<String> = ["You", "Du", "Εσύ", "Tú", "Vous", "Tu", "あなた", "나", "Você", "Вы", "Ви", "你"]

    private static func speaker(of line: String) -> Speaker? {
        var label = line.trimmingCharacters(in: .whitespaces)
        while label.hasPrefix("#") { label.removeFirst() }
        label = label.trimmingCharacters(in: .whitespaces)
        if label == appLabel { return .app }
        return userLabels.contains(label) ? .user : nil
    }

    /// What `source` states: the document itself or, for an exported chat,
    /// what the app answered from a document in it (its lists of entries
    /// and its sentences with the birth date). The user's questions state
    /// nothing, and the model's answers are what is being checked; only
    /// when the app answered nothing itself are the answers all there is.
    /// Lines repeated across answers count once, so a name the app listed
    /// twice still names one entry.
    static func facts(in source: String, currentYear: Int) -> String {
        let lines = source.components(separatedBy: "\n")
        let speakers = lines.map(speaker(of:))
        guard speakers.contains(.app), speakers.contains(.user) else { return source }
        var blocks: [(speaker: Speaker, lines: [String])] = []
        for (line, who) in zip(lines, speakers) {
            if let who {
                blocks.append((who, []))
            } else if !blocks.isEmpty {
                blocks[blocks.count - 1].lines.append(line)
            }
        }
        let footers = DocumentAnswers.phrases.values.flatMap { [$0.fromDocument, $0.computed] }.map(collapsed)
        let checks = phrases.values.map { collapsed($0.footer) }
        func ends(_ block: [String], with endings: [String]) -> Bool {
            let text = collapsed(block.joined(separator: " "))
            return endings.contains { text.contains($0) }
        }
        let answers = blocks.filter { $0.speaker == .app && !ends($0.lines, with: checks) }
        let own = answers.filter { ends($0.lines, with: footers) }
        var parts: [[String]] = own.isEmpty
            ? answers.map { $0.lines.map { $0.trimmingCharacters(in: .whitespaces) } }
            : own.flatMap { items(in: $0.lines, footers: footers).map { [$0] } }
        // A document pasted into a question is a document.
        for block in blocks where block.speaker == .user
            && block.lines.filter({ DocumentLookup.period(of: $0, currentYear: currentYear) != nil }).count >= 3 {
            parts.append(block.lines.map { $0.trimmingCharacters(in: .whitespaces) })
        }
        var seen = Set<String>()
        return parts.map { part in
            part.filter { $0.isEmpty || seen.insert($0).inserted }.joined(separator: "\n")
        }
        .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        .joined(separator: "\n\n")
    }

    /// The app's lines in its own answers: each bullet with the lines it
    /// wraps onto in the PDF, and paragraphs with the birth date. Headers
    /// ("Im Dokument steht zu ...:"), "kein Eintrag" lines and footers say
    /// nothing about the person.
    private static func items(in lines: [String], footers: [String]) -> [String] {
        var items: [String] = []
        var current: String?
        var bullet = false
        func flush() {
            if let text = current, bullet || DocumentFacts.isAboutBirth(text) { items.append(text) }
            current = nil
        }
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let flat = collapsed(line)
            if line.isEmpty || line.hasPrefix("[Page ") || (flat.count >= 8 && footers.contains { $0.contains(flat) }) {
                flush()
                continue
            }
            if line.hasPrefix("•") || line.hasPrefix("◦") || line.hasPrefix("- ") || line.hasPrefix("* ") {
                flush()
                current = line
                bullet = true
            } else if let text = current {
                current = text + " " + line
            } else {
                current = line
                bullet = false
            }
        }
        flush()
        return items
    }

    /// The one birth date the facts give. In an exported chat the app's
    /// age answers put another date right after it ("Geburtsdatum der 14.
    /// März 1981. Am 1. Januar 2020: 38 Jahre."), close enough for both to
    /// read as birth dates; sentence by sentence, only the first does.
    static func birth(in facts: String, timeZone: TimeZone) -> (key: DocumentFacts.DateKey, date: Date)? {
        if let birth = DocumentAnswers.birth(in: facts, timeZone: timeZone) { return birth }
        let split = facts.components(separatedBy: "\n")
            .map { sentences(in: $0).joined(separator: "\n") }
            .joined(separator: "\n")
        return DocumentAnswers.birth(in: split, timeZone: timeZone)
    }

    /// An entry with a period of time: not a day ("Am 1. Januar 2020: 38
    /// Jahre." in an exported chat), not an age, not personal data.
    private static func isPeriod(_ entry: DocumentLookup.Entry) -> Bool {
        guard let period = entry.period, entry.years != nil, !entry.text.isEmpty, !isPersonal(entry) else { return false }
        let found = DocumentFacts.dates(in: period)
        if found.count < 2, found.allSatisfy({ $0.key.day != nil }) { return false }
        return ageNumbers(in: entry.text).isEmpty
    }

    private static func isPersonal(_ entry: DocumentLookup.Entry) -> Bool {
        if let heading = entry.heading,
           heading.lowercased().range(of: DocumentFacts.personalWords, options: .regularExpression) != nil {
            return true
        }
        return DocumentFacts.isAboutBirth(entry.text)
    }

    /// Schooling: under a heading of schooling, or saying so itself (in an
    /// exported chat the heading is in the line: "(unter „Schul- /
    /// Hochschulbildung“)").
    private static func isEducation(_ entry: DocumentLookup.Entry) -> Bool {
        let text = ((entry.heading ?? "") + " " + entry.text).lowercased()
        return text.range(of: DocumentFacts.educationWords, options: .regularExpression) != nil
            || matches(text, studyPattern)
    }

    // MARK: - Periods

    struct Bound: Equatable {
        let year: Int
        let month: Int?

        /// By month when both give one, otherwise by year: "1999" is as
        /// early as "01/99".
        func compare(_ other: Bound) -> Int {
            if let month, let otherMonth = other.month { return (year * 12 + month) - (other.year * 12 + otherMonth) }
            return year - other.year
        }
    }

    struct Span {
        let start: Bound
        let end: Bound

        /// The same, and written as exactly: "1999" is within "01/99 -
        /// 07/99" but not what the document says.
        func same(as other: Span) -> Bool {
            (start.month == nil) == (other.start.month == nil) && (end.month == nil) == (other.end.month == nil)
                && start.compare(other.start) == 0 && end.compare(other.end) == 0
        }

        func within(_ other: Span) -> Bool {
            start.compare(other.start) >= 0 && end.compare(other.end) <= 0
        }
    }

    /// A period as a sentence writes it: "1993 - 1994", "von 1992 bis
    /// 1994", "01/99 - 07/99", "seit 2020".
    struct Group {
        let range: Range<String.Index>
        let text: String
        let span: Span
    }

    static func span(of entry: DocumentLookup.Entry) -> Span? {
        guard let years = entry.years else { return nil }
        let found = entry.period.map { DocumentFacts.dates(in: $0) } ?? []
        let partial = found.filter { $0.key.day == nil }
        let used = partial.isEmpty ? found : partial
        let first = used.first?.key
        let last = used.last?.key
        return Span(start: Bound(year: years.lowerBound, month: first?.year == years.lowerBound ? first?.month : nil),
                    end: Bound(year: years.upperBound, month: last?.year == years.upperBound ? last?.month : nil))
    }

    /// Overlapping or adjacent spans as one, by year.
    private static func merged(_ spans: [Span]) -> [(low: Int, high: Int)] {
        var result: [(low: Int, high: Int)] = []
        for span in spans.sorted(by: { $0.start.year < $1.start.year }) {
            if let last = result.last, span.start.year <= last.high + 1 {
                result[result.count - 1].high = max(last.high, span.end.year)
            } else {
                result.append((span.start.year, span.end.year))
            }
        }
        return result
    }

    /// The periods in a sentence: years and months (a full date is a day,
    /// not a time something lasted), joined into one where the sentence
    /// joins them ("bis", a dash, "zwischen ... und").
    static func groups(in sentence: String, currentYear: Int) -> [Group] {
        let found = DocumentFacts.dates(in: sentence).filter { $0.key.day == nil }
        var result: [Group] = []
        var index = 0
        while index < found.count {
            var last = index
            while last + 1 < found.count,
                  joins(sentence, from: found[last].range.upperBound, to: found[last + 1].range.lowerBound,
                        opening: found[index].range.lowerBound) {
                last += 1
            }
            let first = found[index].key
            let final = found[last].key
            var lower = found[index].range.lowerBound
            var upper = found[last].range.upperBound
            var end = Bound(year: final.year, month: final.month)
            // "seit 2020", "2019 - heute": until this year.
            let before = String(sentence[..<lower])
            if index == last, let since = before.range(of: sincePattern, options: [.regularExpression, .caseInsensitive]) {
                end = Bound(year: currentYear, month: nil)
                lower = sentence.index(sentence.startIndex, offsetBy: before.distance(from: before.startIndex, to: since.lowerBound))
            }
            let after = String(sentence[upper...])
            if let open = after.range(of: untilNowPattern, options: [.regularExpression, .caseInsensitive]) {
                end = Bound(year: currentYear, month: nil)
                upper = sentence.index(upper, offsetBy: after.distance(from: after.startIndex, to: open.upperBound))
            }
            result.append(Group(range: lower..<upper, text: String(sentence[lower..<upper]),
                                span: Span(start: Bound(year: first.year, month: first.month), end: end)))
            index = last + 1
        }
        return result
    }

    private static func joins(_ text: String, from: String.Index, to: String.Index, opening: String.Index) -> Bool {
        let gap = String(text[from..<to]).lowercased()
        if gap.range(of: rangeGapPattern, options: .regularExpression) != nil { return true }
        guard gap.range(of: #"^\s*(?:und|and|et|y|e|и|і|та|και)\s*$"#, options: .regularExpression) != nil else { return false }
        return String(text[..<opening]).lowercased().range(of: betweenPattern, options: .regularExpression) != nil
    }

    private static let rangeGapPattern =
        #"^\s*(?:[-/~\u2013\u2014\u301C\uFF5E]|bis|to|until|till|through|thru|au|à|a|al|hasta|até|ao|по|до|έως|ως|から|부터|至|到)?\s*(?:zum|zur|ins|the|el|le|la|o)?\s*$"#

    private static let betweenPattern =
        #"\b(?:zwischen|between|entre|tra|fra|между|між|μεταξύ)\s+(?:(?:den jahren|the years|les années|los años|gli anni|os anos)\s+)?$"#

    private static let sincePattern =
        #"\b(?:seit|since|depuis|desde|dal|с|з|από)\s+(?:(?:dem jahr|the year|l'année|el año|l'anno|o ano)\s+)?$"#

    private static let untilNowPattern =
        #"^\s*(?:[-\u2013\u2014]|bis|to|until)\s*(?:heute|jetzt|today|present|now|aujourd'hui|hoy|oggi|hoje|сегодня|сьогодні|σήμερα)\b"#

    // MARK: - Sentences

    /// The statements of an answer: its lines without bullets and
    /// emphasis, split into sentences, without the app's own marks
    /// ("*(laut Dokument 1993 - 1994)*"). Code is no statement.
    static func statements(in answer: String) -> [String] {
        var result: [String] = []
        var inCode = false
        for raw in answer.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCode.toggle()
                continue
            }
            guard !inCode else { continue }
            let line = trimmed
                .replacingOccurrences(of: #"^(?:#+\s*|[•◦·▪*+>]\s*|[-\u2013]\s+)+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
            for sentence in sentences(in: line) {
                let cleaned = sentence
                    .replacingOccurrences(of: markerPattern, with: "", options: .regularExpression)
                    // DocumentFacts reads no year right after a hyphen.
                    .replacingOccurrences(of: #"\b((?:19|20)\d{2})-((?:19|20)\d{2})\b"#, with: "$1 - $2",
                                          options: .regularExpression)
                    .split(whereSeparator: { $0 == " " || $0 == "\t" })
                    .joined(separator: " ")
                if !cleaned.isEmpty { result.append(cleaned) }
            }
        }
        return result
    }

    /// The sentences of one line. "7. Januar", "U.S.A.", "A. Meier" and
    /// "geb." end none.
    static func sentences(in line: String) -> [String] {
        let characters = Array(line)
        var result: [String] = []
        var current = ""
        for index in characters.indices {
            current.append(characters[index])
            if endsSentence(characters, at: index) {
                result.append(current)
                current = ""
            }
        }
        result.append(current)
        return result.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func endsSentence(_ text: [Character], at index: Int) -> Bool {
        let character = text[index]
        if "。！？；;".contains(character) { return true }
        let nextIsSpace = index + 1 >= text.count || text[index + 1].isWhitespace
        if character == "!" || character == "?" { return nextIsSpace }
        guard character == ".", nextIsSpace else { return false }
        var after = index + 1
        while after < text.count, text[after].isWhitespace { after += 1 }
        if after < text.count, text[after].isLowercase { return false }
        var start = index
        while start > 0, !text[start - 1].isWhitespace { start -= 1 }
        let word = String(text[start..<index]).trimmingCharacters(in: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: ".")))
        if (1...2).contains(word.count), word.allSatisfy(\.isNumber) { return false }
        let parts = word.split(separator: ".")
        if !parts.isEmpty, parts.allSatisfy({ $0.count == 1 && $0.first?.isLetter == true }) { return false }
        return !abbreviations.contains(word.lowercased())
    }

    private static let abbreviations: Set<String> = [
        "geb", "bzw", "ca", "nr", "dr", "st", "evtl", "inkl", "usw", "vgl", "ggf", "prof", "str", "tel", "mr", "mrs",
        "ms", "jr", "sr", "vs", "no", "jan", "feb", "aug", "sep", "sept", "okt", "oct", "nov", "dez", "dec",
    ]

    /// The parts of a sentence that "und", "aber", "danach" and the like
    /// join; "1992 und 1994" stays together.
    static func clauses(in sentence: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = sentence.startIndex
        while let separator = sentence.range(of: clausePattern, options: [.regularExpression, .caseInsensitive],
                                             range: start..<sentence.endIndex) {
            if start < separator.lowerBound { result.append(start..<separator.lowerBound) }
            start = separator.upperBound
        }
        if start < sentence.endIndex { result.append(start..<sentence.endIndex) }
        return result
    }

    private static let clausePattern =
        #"(?<!\d)\s+(?:und|and|sowie|aber|but|et|mais|y|pero|e|ma|mas|и|а|но|і|та|але|και|αλλά|während|whereas|while|danach|dann|then|anschließend|später|later)\s+"#

    static func gap(_ a: Range<String.Index>, _ b: Range<String.Index>, in text: String) -> Int {
        if a.overlaps(b) { return 0 }
        return a.upperBound <= b.lowerBound
            ? text.distance(from: a.upperBound, to: b.lowerBound)
            : text.distance(from: b.upperBound, to: a.lowerBound)
    }

    /// `text` without `ranges`, each replaced by a space.
    private static func removing(_ ranges: [Range<String.Index>], from text: String) -> String {
        var result = ""
        var position = text.startIndex
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) where range.lowerBound >= position {
            result += text[position..<range.lowerBound] + " "
            position = range.upperBound
        }
        return result + text[position...]
    }

    /// A statement as quoted in a bullet: without its final full stop (not
    /// the one of "U.S.A."), and cut at a word when long.
    static func quote(_ text: String, limit: Int = 120) -> String {
        var quoted = text.trimmingCharacters(in: .whitespaces)
        while let last = quoted.last, ".!;:。！；".contains(last) {
            if last == ".", quoted.range(of: #"(?:^|[\s.])\p{Lu}\.$"#, options: .regularExpression) != nil { break }
            quoted.removeLast()
        }
        guard quoted.count > limit else { return quoted }
        let cut = quoted.prefix(limit)
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return String(cut[..<end]) + "…"
    }

    /// An entry's words, cut after a comma when long ("Praktikum als
    /// Röstmeister, Harbour Beans"), else at a word.
    static func shortened(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = text.prefix(limit)
        if let comma = cut.range(of: ", ", options: .backwards), cut.distance(from: cut.startIndex, to: comma.lowerBound) >= limit / 2 {
            return String(cut[..<comma.lowerBound])
        }
        return quote(text, limit: limit)
    }

    private static func collapsed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - Ages in a sentence

    /// The ages a text states: "45 Jahre alt", "Alter: 45", "Heute (10.
    /// Dezember 2026): 45 Jahre", "aged 45", "45歳". Not lengths of time:
    /// "3 Jahre bei der Bäckerei", "a 3 ans d'expérience".
    static func ageNumbers(in text: String) -> [Int] {
        let lower = text.lowercased()
        let ns = lower as NSString
        var seen = Set<Int>()
        var numbers: [Int] = []
        for pattern in agePatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: lower, range: NSRange(location: 0, length: ns.length)) {
                let group = match.range(at: 1)
                guard group.location != NSNotFound, seen.insert(group.location).inserted,
                      let value = Int(ns.substring(with: group)) else { continue }
                numbers.append(value)
            }
        }
        return numbers
    }

    /// Each with one group, the age.
    private static let agePatterns: [String] = [
        // German
        #"(\d{1,3})\s*(?:jahre|jahren|jahr)\s+alt\b"#,
        #"\b(?:im alter von|alter von|alter:|alter)\s*(\d{1,3})\b"#,
        #"(?:\d{4}\)?|heute|jetzt|aktuell|derzeit|alter)\s*:\s*(\d{1,3})\s*(?:jahre|jahren)\b"#,
        #"\bdas sind (\d{1,3}) jahre\b"#,
        #"\b(?:ist|bin|bist)\s+(?:er\s+|sie\s+|ich\s+|du\s+)?(\d{1,3})(?:\s*jahre)?\s*(?:[.,;!)]|$)"#,
        // English
        #"(\d{1,3})[\s-]*(?:years?|yrs?)[\s-]+old\b"#,
        #"\b(?:aged|at the age of|at age|age:|age)\s*(\d{1,3})\b"#,
        #"(?:\d{4}\)?|today|now|currently|age)\s*:\s*(\d{1,3})\s*(?:years?|yrs?)\b"#,
        #"\bthat is (\d{1,3}) years\b"#,
        // French
        #"(?<!\by )\b(?:a|avait|as|ai)\s+(\d{1,3})\s*ans\b(?!\s*(?:d'|de\s))"#,
        #"\b(?:à l'âge de|âgée? de|âge\s*:)\s*(\d{1,3})\b"#,
        #"(?:\d{4}\)?|aujourd'hui|âge)\s*:\s*(\d{1,3})\s*ans\b"#,
        #"\bcela fait (?:donc )?(\d{1,3}) ans\b"#,
        // Spanish
        #"\b(?:tiene|tenía|tenia|tengo|tienes|cumplió|cumple)\s+(\d{1,3})\s*años\b(?!\s*de\s)"#,
        #"\b(?:a los|edad de|edad:)\s*(\d{1,3})\b"#,
        #"(?:\d{4}\)?|hoy|edad)\s*:\s*(\d{1,3})\s*años\b"#,
        #"\bson (\d{1,3}) años\b(?!\s*de\s)"#,
        // Italian
        #"\b(?:ha|aveva|avevo|hai|ho|compie)\s+(\d{1,3})\s*anni\b(?!\s*di\s)"#,
        #"\b(?:all'età di|età di|età:)\s*(\d{1,3})\b"#,
        #"(?:\d{4}\)?|oggi|età)\s*:\s*(\d{1,3})\s*anni\b"#,
        #"\bsono (\d{1,3}) anni\b(?!\s*di\s)"#,
        // Portuguese
        #"\b(?:tem|tinha|tenho|tens|fez|completou)\s+(\d{1,3})\s*anos\b(?!\s*de\s)"#,
        #"\b(?:aos|idade de|idade:)\s*(\d{1,3})\b"#,
        #"(?:\d{4}\)?|hoje|idade)\s*:\s*(\d{1,3})\s*anos\b"#,
        #"\bsão (\d{1,3}) anos\b(?!\s*de\s)"#,
        // Russian, Ukrainian
        #"(?:полных лет|возраст)\s*:?\s*(\d{1,3})"#,
        #"\b(?:ему|ей|мне|тебе|вам|исполнилось)\s+(?:было\s+)?(\d{1,3})\s*(?:год|года|лет)\b"#,
        #"(?:повних років|вік)\s*:?\s*(\d{1,3})"#,
        #"\b(?:йому|їй|мені|тобі|вам|виповнилося)\s+(?:було\s+)?(\d{1,3})\s*(?:рік|роки|років)\b"#,
        // Greek, Japanese, Korean, Chinese: the words are only for ages.
        #"(\d{1,3})\s*(?:ετών|χρονών)"#,
        #"(\d{1,3})\s*(?:歳|才)"#,
        #"(\d{1,3})\s*(?:세|살)"#,
        #"(\d{1,3})\s*(?:周岁|周歲|岁|歲)"#,
    ]

    // MARK: - Words

    /// What `DocumentFacts.marked` writes after a date or a name; the
    /// birth-date mark stays, it says which date the answer took for one.
    private static let markerPattern: String = {
        // A period has a number in it, so "(laut Dokument das Geburtsdatum)"
        // is no "(laut Dokument {period})".
        func pattern(_ template: String) -> String {
            let wildcard = template.contains("{period}") ? #"[^()]*?\d[^()]*?"# : "[^()]*?"
            return template.components(separatedBy: template.contains("{period}") ? "{period}" : "{heading}")
                .map { NSRegularExpression.escapedPattern(for: $0) }
                .joined(separator: wildcard)
        }
        let templates = Array(DocumentFacts.markers.values) + Array(DocumentFacts.periodMarkers.values)
            + Array(DocumentFacts.sectionMarkers.values)
        return #"\s*\*?\((?:"# + templates.map(pattern).joined(separator: "|") + #")\)\*?"#
    }()

    /// "*(laut Dokument das Geburtsdatum)*", as `DocumentFacts.marked`
    /// writes it after a date.
    private static let birthMarkPattern: String = {
        let marks = DocumentFacts.birthMarkers.values.map { NSRegularExpression.escapedPattern(for: $0) }
        return #"\s*\*?\((?:"# + marks.joined(separator: "|") + #")\)\*?"#
    }()

    /// Right after a date: it is the birth date.
    private static let birthAfterPattern: String = {
        let marks = DocumentFacts.birthMarkers.values.map { NSRegularExpression.escapedPattern(for: $0) }
        let verbs = ["geboren", "born", #"née?\b"#, "nacid[oa]", #"nat[oa]\b"#, "nascid[oa]", "родил", "народи",
                     "γεννήθηκ", "生まれ", "출생", "태어", "出生"]
        return #"^\s*\**\s*[(\[]?\s*(?:"# + (marks + verbs).joined(separator: "|") + ")"
    }()

    /// Words that call something wrong.
    private static let deniedPattern =
        #"falsch|fehlerhaft|nicht (?:korrekt|richtig|stimmig|zutreffend)|stimmt nicht|unrichtig|inkorrekt|\bwrong\b|incorrect|not (?:correct|right|accurate)|inaccurate|mistaken|erroneous|\bfaux\b|\bfausse|inexact|equivocad|erróne|sbagliat|errat[oaie]\b|non (?:è )?corrett|errad[oa]|incorret|неправильн|неверн|ошибочн|ошибк|невірн|помилк|λάθος|λανθασμέν|εσφαλμέν|間違|誤り|正しくない|틀리|틀렸|틀린|잘못|错误|錯誤|不对|不對|不正确|不正確|唔啱|錯咗"#

    /// Words that say someone studied.
    private static let studyPattern =
        #"\bstudier\w*|\bstudium\w*|\bstudien\w*|\bstudent\w*|\bstud(?:ied|ying|ies|y)\b|\bdegree\b|\bmajored\b|\bétudi\w*|\bétudes?\b|\bestud(?:i\w*|ou|ava|ar|ando|ante\w*)|\bstudi(?:ato|ava|avo|are|ò|ente\w*|ando|o)?\b|учил(?:ся|ась|ись)|учёб|учеб|обучени|навчав|навчал|навчанн|σπούδασ|σπουδ|φοιτ|留学|留學|学ん|在学|専攻|공부|유학|전공|재학|读书|讀書|就读|就讀|攻读|攻讀|念书|念書"#

    private static let negationPattern =
        #"\b(?:kein\w*|nicht|nie|niemals|not|never|no|none|pas|jamais|nunca|ningún|ninguna|nessun\w*|non|não|nenhum\w*|не|ні|δεν|μην)\b|ない|않|没有|沒有|未|冇"#

    /// Words that limit a statement to what follows.
    private static let onlyPattern =
        #"\b(?:ausschließlich|ausschliesslich|nur|lediglich|einzig|allein|only|exclusively|solely|uniquement|seulement|exclusivement|solo|solamente|únicamente|soltanto|esclusivamente|unicamente|apenas|somente|только|исключительно|лишь|лише|тільки|виключно|винятково|μόνο|αποκλειστικά)\b|のみ|だけ|에만|까지만|仅|僅|只|淨係"#

    private static let notOnlyPattern =
        #"nicht nur|not only|non seulement|no solo|no sólo|non solo|não só|não apenas|не только|не лише|не тільки|όχι μόνο"#

    // MARK: - Asking for a check

    private static let thanksPattern =
        #"^(?:danke(?: dir| schön| sehr)?|vielen dank|thanks|thank you|merci(?: beaucoup)?|gracias|grazie|obrigad[oa]|спасибо|дякую|ευχαριστώ|ありがとう(?:ございます)?|감사합니다|고마워|谢谢|謝謝|多謝|ok|okay|gut|hm+|bitte|please)$"#

    private static let verifyPattern: String = {
        let lead = #"(?:(?:und|aber|also|ok|okay|gut|na|nun|hm+|and|but|so|well|et|mais|alors|donc|y|pero|entonces|bueno|e|ma|allora|quindi|mas|então|и|а|но|так|ну|і|але|то|και|αλλά|λοιπόν)\s+)*"#
        let trail = #"(?:\s+(?:bitte|nochmal|noch einmal|mal|denn|eigentlich|wirklich|so|alle|alles|auch|genau|jetzt|please|again|really|exactly|now|s'il te plaît|s'il vous plaît|stp|svp|por favor|per favore|пожалуйста|будь ласка|παρακαλώ))*"#
        let asks = [
            // German
            #"stimm(?:t|en|t's|ts)(?:\s+(?:das|dies|es|alles|denn|diese[snrm]?|die|deine|jene|seine|ihre))?(?:\s+(?:angaben?|aussagen?|daten|fakten|zahlen|infos?|informationen|antworten?|details|punkte|werte|jahreszahlen|zusammenfassung|berechnung(?:en)?))?"#,
            #"(?:ist|sind|war|waren)(?:\s+(?:das|dies|es|alles|diese[snrm]?|die|deine|jene|seine|ihre))?(?:\s+(?:angaben?|aussagen?|daten|fakten|zahlen|infos?|informationen|antworten?|details|zusammenfassung|berechnung(?:en)?))?(?:\s+(?:so|auch|wirklich|alles|alle|denn|tatsächlich|überhaupt|wohl|komplett|vollständig))*\s+(?:richtig|korrekt|wahr|zutreffend|stimmig|fehlerfrei|in ordnung|ok|okay|zuverlässig|akkurat|genau)"#,
            #"(?:das|alles|dies)(?:\s+(?:so|auch))?\s+(?:richtig|korrekt|wahr|stimmig)"#,
            #"(?:überprüfe|überprüf|prüfe|prüf|kontrolliere|kontrollier|checke|check|verifiziere|vergleiche|vergleich|überdenke|überprüfen sie|prüfen sie|kontrollieren sie)(?:\s+(?:bitte|nochmal|noch einmal|mal|nochmals))*(?:\s+(?:das|dies|es|alles|sie|deine|die|diese|deine letzte|die letzte|ihre))?(?:\s+(?:antwort|angaben|aussagen|daten|fakten|zahlen|infos|informationen|zusammenfassung|details|berechnung))?(?:\s+(?:bitte|nochmal|noch einmal|mal|nochmals))*(?:\s+(?:anhand|mit|gegen|am|im|laut|mithilfe|nach)\s+(?:(?:des|dem|den|meinem|meines|meiner|der)\s+)?(?:dokuments?|lebenslaufs?|cv|textes|text|pdf|datei|quelle|vorlage))?"#,
            #"(?:kannst|könntest) du (?:das|dies|es|deine antwort|die angaben|alles)(?:\s+(?:bitte|nochmal|noch einmal|mal))* (?:überprüfen|prüfen|kontrollieren|checken|verifizieren)"#,
            #"bist du (?:dir )?(?:da )?(?:ganz )?sicher"#,
            #"(?:richtig|korrekt|wirklich|echt|sicher)"#,
            // English
            #"(?:are|were|is|was)(?:\s+(?:these|those|the|all|all the|all of the|all these|all those|your|this|that|it|everything|all of (?:this|that|these)))?(?:\s+(?:details|facts|statements|answers?|figures|numbers|dates|data|claims|points|info|information|summary|response|calculations?))?(?:\s+(?:all|really|actually|entirely|completely|100%))*\s+(?:correct|right|accurate|true|valid|ok|okay)"#,
            #"(?:please\s+)?(?:check|verify|double[- ]?check|recheck|re-check|review|fact[- ]?check|cross[- ]?check|validate)(?:\s+(?:again|please))*(?:\s+(?:your|the|this|that|these|those|it|them|all|everything))?(?:\s+(?:last|previous))?(?:\s+(?:answer|response|details|facts|statements|summary|information|info|data|claims|output|dates|numbers|figures|calculations?))?(?:\s+(?:again|please))*(?:\s+(?:against|with|using|in)\s+(?:the|my)\s+(?:document|cv|resume|résumé|file|pdf|text|source))?"#,
            #"(?:can|could|would) you (?:please )?(?:check|verify|double[- ]?check|recheck) (?:that|this|it|your answer|the details|these details|everything)(?:\s+(?:again|please))*"#,
            #"are you (?:really |absolutely |completely )?sure"#,
            #"(?:is )?(?:that|this|it|everything|all) (?:really |all )?(?:correct|right|true|accurate)"#,
            #"is (?:that|it) so"#,
            #"did you get (?:that|this|it|everything|all of (?:that|it)) right"#,
            #"(?:really|correct|right|true|sure)"#,
            // French
            #"(?:est-ce que\s+)?(?:c'est|ceci est|cela est|ça est|tout est|tout cela est|tout ça est|(?:ces|les) (?:informations|données|indications|affirmations|détails|dates) sont|(?:ta|votre|la) réponse est)(?:\s+(?:bien|vraiment|tout à fait))*\s+(?:correct|correcte|corrects|correctes|juste|justes|exact|exacte|exacts|exactes|vrai|vraie|vrais|vraies)"#,
            #"est-ce (?:bien |vraiment )?(?:correct|juste|exact|vrai)"#,
            #"(?:ces|les) (?:informations|données|indications|affirmations|détails|dates) sont-elles (?:bien |vraiment )?(?:correctes|justes|exactes|vraies)"#,
            #"(?:ta|votre|la) réponse est-elle (?:bien )?(?:correcte|juste|exacte)"#,
            #"(?:tu es|vous êtes|t'es) (?:bien |vraiment )?(?:sûr|sûre|sûrs|certain|certaine)"#,
            #"c'est bien ça|c'est vrai|vraiment|exact"#,
            #"(?:vérifie|vérifiez|contrôle|contrôlez|revérifie|revérifiez|relis|relisez)(?:\s+(?:encore|bien))*(?:\s+(?:ta|votre|la|cette|ces|tes|vos|les|ça|cela|le|tout))?(?:\s+dernière)?(?:\s+(?:réponse|informations|données|affirmations|résumé|indications|détails|dates))?(?:\s+(?:avec|dans|d'après|selon)\s+(?:le|mon)\s+(?:document|cv|fichier|texte|pdf))?"#,
            #"(?:peux-tu|pouvez-vous) (?:vérifier|contrôler|revérifier) (?:ça|cela|ta réponse|votre réponse|ces informations|tout)"#,
            // Spanish
            #"(?:es|está|son|están)(?:\s+(?:eso|esto|todo|todo eso|todo esto|estos datos|esos datos|los datos|la respuesta|tu respuesta|estas afirmaciones|estos detalles|la información|esta información))?(?:\s+(?:bien|realmente|del todo))*\s+(?:correcto|correcta|correctos|correctas|cierto|cierta|ciertos|ciertas|bien|verdad|exacto|exacta|exactos|exactas)"#,
            #"(?:eso|esto|todo|todo eso|todo esto) (?:es|está) (?:bien |realmente )?(?:correcto|cierto|bien|verdad|exacto)"#,
            #"(?:estos|esos|los) (?:datos|detalles|hechos) (?:son|están) (?:correctos|bien|ciertos|exactos)"#,
            #"(?:esta|esa|la|tu) (?:información|respuesta) (?:es|está) (?:correcta|bien|cierta|exacta)"#,
            #"(?:estás|está usted|estas) segur[oa]"#,
            #"(?:de verdad|en serio|verdad|correcto|cierto)"#,
            #"(?:revisa|comprueba|verifica|revise|compruebe|verifique|chequea|repasa)(?:\s+(?:otra vez|de nuevo))*(?:\s+(?:tu|su|la|esta|estos|esos|los|eso|esto|las|todo))?(?:\s+última)?(?:\s+(?:respuesta|datos|detalles|resumen|información|afirmaciones|fechas))?(?:\s+(?:con|según)\s+(?:el|mi)\s+(?:documento|cv|currículum|currículo|archivo|texto|pdf))?"#,
            #"(?:puedes|podrías|puede) (?:revisar|comprobar|verificar) (?:eso|esto|tu respuesta|los datos|todo)"#,
            // Italian
            #"(?:è|e)(?:\s+tutto)?\s+(?:giusto|corretto|vero|esatto)"#,
            #"(?:questo|ciò|tutto|tutto questo) è (?:davvero )?(?:giusto|corretto|vero|esatto)"#,
            #"(?:questi|i|tali) (?:dati|dettagli|fatti) sono (?:davvero )?(?:corretti|giusti|esatti|veri)"#,
            #"(?:queste|le) (?:informazioni|affermazioni|date) sono (?:davvero )?(?:corrette|giuste|esatte|vere)"#,
            #"(?:la tua|la) risposta è (?:corretta|giusta|esatta)"#,
            #"sei (?:sicuro|sicura)|davvero|tutto (?:giusto|corretto|vero|esatto)|giusto|corretto"#,
            #"(?:controlla|verifica|ricontrolla|rivedi)(?:\s+(?:di nuovo|ancora))*(?:\s+(?:la tua|la|questa|i|questi|le|queste|tutto|i tuoi))?(?:\s+ultima)?(?:\s+(?:risposta|dati|informazioni|dettagli|riassunto|affermazioni|date))?(?:\s+(?:con|nel|col)\s+(?:il\s+|mio\s+)?(?:documento|cv|curriculum|file|testo|pdf))?"#,
            #"(?:puoi|potresti) (?:controllare|verificare|ricontrollare) (?:questo|la tua risposta|i dati|tutto)"#,
            // Portuguese
            #"(?:isso|isto|tudo|tudo isso) (?:está|é) (?:mesmo\s+)?(?:certo|correto|verdade|exato)"#,
            #"(?:está|é)(?:\s+mesmo)?\s+(?:certo|correto|verdade|exato)"#,
            #"(?:esses|estes|os) (?:dados|detalhes|fatos) (?:estão|são) (?:corretos|certos|exatos)"#,
            #"(?:essas|estas|as) (?:informações|afirmações|datas) (?:estão|são) (?:corretas|certas|exatas)"#,
            #"(?:sua|a) resposta (?:está|é) (?:correta|certa)"#,
            #"(?:você )?tem certeza|(?:é )?sério|verdade|correto|certo"#,
            #"(?:verifique|confira|cheque|verifica|confere|revise|revisa|checa)(?:\s+(?:de novo|novamente))*(?:\s+(?:sua|a|essa|esta|os|esses|estes|as|isso|tudo))?(?:\s+última)?(?:\s+(?:resposta|dados|informações|resumo|detalhes|afirmações|datas))?(?:\s+(?:com|no)\s+(?:o\s+|meu\s+)?(?:documento|currículo|cv|arquivo|texto|pdf))?"#,
            #"(?:pode|poderia|você pode) (?:verificar|conferir|checar|revisar) (?:isso|sua resposta|os dados|tudo)"#,
            // Russian
            #"(?:это|всё|все|всё это|все это|эти данные|эти сведения|твой ответ|ваш ответ)(?:\s+(?:действительно|точно|вообще))?\s+(?:правильно|верно|так|правда|точно|правильные|верные|верны|правильны|правильный|верный)"#,
            #"(?:правильно|верно) ли (?:это|всё|все)"#,
            #"(?:ты|вы) (?:уверен|уверена|уверены)"#,
            #"правда|точно|серьёзно|серьезно|верно|правильно|это так"#,
            #"(?:проверь|проверьте|перепроверь|перепроверьте|сверь|сверьте)(?:\s+(?:ещё раз|еще раз))*(?:\s+(?:свой|свою|твой|твою|ваш|вашу|этот|эту|эти|всё|все|это))?(?:\s+(?:ответ|данные|сведения|резюме|факты|утверждения|даты))?(?:\s+(?:по|с)\s+(?:документу|документом|резюме|файлу))?"#,
            // Ukrainian
            #"(?:це|все|усе|все це|ці дані|ці відомості|твоя відповідь|ваша відповідь)(?:\s+(?:справді|точно))?\s+(?:правильно|вірно|так|правда|точно|правильні|вірні|правильна|вірна)"#,
            #"чи (?:це |все )?(?:правильно|вірно)"#,
            #"(?:ти|ви) (?:впевнений|впевнена|впевнені)"#,
            #"серйозно|справді|вірно"#,
            #"(?:перевір|перевірте|звір|звірте)(?:\s+ще раз)*(?:\s+(?:свою|свій|твою|твій|вашу|цю|ці|все|це))?(?:\s+(?:відповідь|дані|відомості|факти|твердження|дати))?(?:\s+(?:за|з)\s+(?:документом|документа|резюме))?"#,
            // Greek
            #"(?:(?:είναι|ισχύουν|ισχύει)\s+)?(?:(?:αυτό|αυτά|όλα|όλα αυτά|τα στοιχεία|αυτά τα στοιχεία|η απάντησή σου|η απάντηση)\s+)?(?:είναι\s+)?(?:σωστό|σωστά|σωστή|αλήθεια|ακριβές|ακριβή|ακριβής|ισχύουν|ισχύει)(?:\s+(?:αυτό|αυτά|όλα|τα στοιχεία|αυτά τα στοιχεία))?"#,
            #"είσαι (?:σίγουρος|σίγουρη)|σοβαρά"#,
            #"(?:έλεγξε|ελέγξτε|ξαναέλεγξε|επαλήθευσε|επαληθεύστε)(?:\s+ξανά)?(?:\s+(?:την απάντησή σου|την απάντηση|τα στοιχεία|αυτό|αυτά|τα δεδομένα|τα πάντα))?(?:\s+(?:με το έγγραφο|στο έγγραφο))?"#,
            // Japanese
            #"(?:(?:これ|それ|この内容|この情報|これらの情報|この回答|その回答|今の回答|前の回答|全部|すべて|内容)(?:は|って|が|も)?)?(?:本当に|全部|すべて)?(?:正しい|正確|合っている|合ってる|あってる|あっている|本当|確か|間違いない|間違っていない)(?:ん|の)?(?:です|でしょう)?(?:か|ね)?"#,
            #"(?:(?:今の|その|この|前の)?(?:回答|答え|内容|情報)(?:を|が)?)?(?:もう一度)?(?:確認|チェック|見直し|検証)(?:して|し)?(?:ください|下さい|くれ|ほしい|もらえますか)?"#,
            // Korean
            #"(?:(?:이거|이것|그거|그것|이 내용|이 정보|이 정보들|이 답변|답변|내용|다|전부)(?:이|가|은|는)?\s*)?(?:정말\s*|다\s*)?(?:맞아|맞아요|맞나요|맞니|맞습니까|맞지|맞죠|정확해|정확해요|정확한가요|정확합니까|사실이야|사실이에요|사실인가요|사실입니까)"#,
            #"(?:(?:답변|대답|내용|정보)(?:을|를)?\s*)?(?:다시\s*)?(?:확인|검토|검증)\s*(?:해\s*(?:줘|주세요|줄래요?)|하세요|해봐|해)"#,
            #"확실해|확실해요|확실한가요|정말|진짜|진짜야|정말이야|정말요"#,
            // Mandarin
            #"(?:这|这个|這|這個|这些|這些|这些信息|這些資訊|这些内容|這些內容|你的回答|你的答案|全部)?(?:都)?(?:是)?(?:真的)?(?:对|對|正确|正確|准确|準確|真的)(?:的)?(?:吗|嗎|么|麼)?"#,
            #"对不对|對不對|是真的吗|是真的嗎|确定吗|確定嗎|你确定吗|你確定嗎|你确定|你確定"#,
            #"(?:请)?(?:再)?(?:检查|核对|核实|檢查|核對|核實|验证|驗證)(?:一下)?(?:你的)?(?:回答|答案|信息|資料|内容|內容)?"#,
            // Cantonese
            #"(?:呢啲|呢個|你啲|啲)?(?:資料|答案|內容)?(?:係咪)?(?:真係)?(?:啱|正確|準確)(?:唔啱|嘅)?(?:呀|嗎|㗎|架|啊)?"#,
            #"係咪真㗎|真係㗎|你肯定|你肯定嗎|係咪真"#,
            #"(?:幫我)?(?:再)?(?:檢查|核對)(?:下|一下)?(?:你嘅)?(?:答案|回答|資料)?"#,
        ]
        return "^" + lead + "(?:" + asks.joined(separator: "|") + ")" + trail + "$"
    }()
}
