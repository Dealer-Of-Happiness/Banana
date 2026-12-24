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
//  Asked "Welche deiner bisherigen Antworten waren möglicherweise falsch
//  oder nicht vollständig durch das Dokument belegt? Überprüfe sie anhand
//  des Dokuments.", the app did not see a request for a check, and the
//  model invented mistakes and answers it had never given, while its
//  real ones had listed three schools as restaurants and added three
//  periods of four years to ten. `answer(for:previousAnswers:...)` checks
//  every earlier answer, and the checks now also cover totals of years,
//  schooling given as work, the period of one entry given to another,
//  and things called missing that the document does give.
//

import Foundation

nonisolated enum DocumentCheck {

    /// What the app says about one statement of the answer.
    struct Finding: Equatable {
        let right: Bool
        let text: String
        /// Neither right nor wrong, only what the document has: "„Hamburg“
        /// steht nicht im Dokument." of an answer that said so itself.
        var neutral = false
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
        // "Belege deine Prüfung mit Textstellen." goes with a check, and
        // asks for none alone.
        return !asks.isEmpty && sentences.allSatisfy {
            asks.contains($0) || $0.range(of: thanksPattern, options: .regularExpression) != nil
                || $0.range(of: supportPattern, options: .regularExpression) != nil
        }
    }

    /// What one sentence of a message is to a check.
    enum SentenceRole: Equatable {
        /// It asks for the check ("Prüfe deine vorherige Antwort ...").
        case check
        /// It asks for the check's evidence ("Belege deine Prüfung.").
        case support
        /// It only thanks.
        case thanks
    }

    /// One sentence as `asksToVerify` reads it, for a message that asks
    /// for a check and for something else the app can also answer (see
    /// `SelfCheck`); nil for a sentence that is none of the three.
    static func role(ofSentence sentence: String) -> SentenceRole? {
        let flat = sentence.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[,:"„“”«»¿¡()、，?!.;\x{037E}？！。；]"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !flat.isEmpty, flat.count <= 200 else { return nil }
        if flat.range(of: verifyPattern, options: .regularExpression) != nil { return .check }
        if flat.range(of: supportPattern, options: .regularExpression) != nil { return .support }
        if flat.range(of: thanksPattern, options: .regularExpression) != nil { return .thanks }
        return nil
    }

    // MARK: - The check

    /// The app's own check of `previousAnswer` against `source` (the chat's
    /// document text); nil when the question asks for no check, or nothing
    /// in the answer can be checked and the question only asks "Stimmt
    /// das?" (then the model answers as before).
    ///
    /// Asked "Prüfe ausschließlich deine letzte Antwort anhand des
    /// Originaldokuments. Ist sie vollständig und korrekt? Nenne konkrete
    /// Fehler.", after the model had called a name the document says is
    /// made up "ein realer Ort", the app did not see a check, and the model
    /// found its answer "vollständig und korrekt". A request that says to
    /// check, names the document or asks for mistakes always gets the
    /// app's answer: what it could compare, or that it found nothing it can
    /// compare.
    ///
    /// The app's own answers are said to be that, and then held against
    /// the document passage by passage (see `OwnAnswerCheck`): after the
    /// app had answered about „es dadurch nachweislich“, words of the
    /// question taken for a name, "Prüfe deine vorherige Antwort
    /// ausschließlich anhand des Originaldokuments." went to the model,
    /// which put the name in the title line under „Schulbildung“.
    ///
    /// - Parameter factCheck: a general-knowledge check of one sentence of
    ///   the answer, nil when it has nothing to object to; what it returns
    ///   is listed as a statement that is not correct.
    static func answer(for question: String, previousAnswer: String, source: String, language: AppLanguage,
                       today: Date = Date(), timeZone: TimeZone = .current,
                       factCheck: (String) -> String? = { _ in nil }) -> String? {
        guard asksToVerify(question), !source.isEmpty else { return nil }
        let explicit = asksExplicitly(question)
        let phrases = Phrases.for(language)
        let more = SectionPhrases.for(language)
        // A check of the app's own check would only quote it back.
        if isOwnCheck(previousAnswer) { return explicit ? more.ownCheck + "\n\n" + phrases.footer : nil }
        if isOwnAnswer(previousAnswer) {
            let own = ownFindings(in: previousAnswer, source: source, language: language, today: today, timeZone: timeZone)
            guard !own.isEmpty else { return more.ownAnswer + "\n\n" + phrases.footer }
            let lines = [OwnPhrases.for(language).ownAnswerChecked]
                + capped(own, to: maximumFindings).map { bullet($0, phrases: phrases) }
            return lines.joined(separator: "\n") + "\n\n" + phrases.footer
        }
        let checker = Checker(source: source, language: language, today: today, timeZone: timeZone)
        let result = findings(in: previousAnswer, checker: checker, factCheck: factCheck)
        guard !result.findings.isEmpty else { return explicit ? more.nothingChecked + "\n\n" + phrases.footer : nil }
        var lines = [phrases.intro]
        lines += capped(result.findings, to: maximumFindings).map { bullet($0, phrases: phrases) }
        if result.unchecked { lines.append(phrases.unchecked) }
        return lines.joined(separator: "\n") + "\n\n" + phrases.footer
    }

    /// The app's own check of every earlier answer of the chat against
    /// `source`, the earliest first, each answer's findings under its
    /// number in the chat ("Antwort 4:"). The app's own answers from the
    /// document, and its earlier checks, are not checked again; the first
    /// are named. Nil only when the question asks for no check or there
    /// is nothing to check; otherwise an answer, also when nothing could
    /// be compared (asked to find its mistakes, the model made some up).
    static func answer(for question: String, previousAnswers: [String], source: String, language: AppLanguage,
                       today: Date = Date(), timeZone: TimeZone = .current,
                       factCheck: (String) -> String? = { _ in nil }) -> String? {
        guard asksToVerify(question), !source.isEmpty, !previousAnswers.isEmpty else { return nil }
        let checker = Checker(source: source, language: language, today: today, timeZone: timeZone)
        let phrases = Phrases.for(language)
        let more = SectionPhrases.for(language)
        var blocks: [(number: Int, findings: [Finding])] = []
        var own: [Int] = []
        var unchecked = false
        for (index, earlier) in previousAnswers.enumerated() {
            if isOwnCheck(earlier) { continue }
            if isOwnAnswer(earlier) {
                own.append(index + 1)
                // Only what is wrong in it: an answer about „es dadurch
                // nachweislich“, words of a question taken for a name.
                let wrong = ownFindings(in: earlier, source: source, language: language, today: today, timeZone: timeZone)
                    .filter { !$0.right && !$0.neutral }
                if !wrong.isEmpty { blocks.append((index + 1, wrong)) }
                continue
            }
            let result = findings(in: earlier, checker: checker, factCheck: factCheck)
            if result.unchecked { unchecked = true }
            if !result.findings.isEmpty { blocks.append((index + 1, result.findings)) }
        }
        var lines: [String]
        if blocks.isEmpty {
            lines = [more.nothingFound]
        } else {
            lines = [more.introAll]
            // At most `maximumAllFindings` in all, what is wrong first.
            let all = blocks.flatMap { block in block.findings.map { (block.number, $0) } }
            let kept = keptIndices(all.map { $0.1 }, limit: maximumAllFindings)
            var number = 0
            for (index, item) in all.enumerated() where kept.contains(index) {
                if item.0 != number {
                    number = item.0
                    lines.append(more.answerLabel.replacingOccurrences(of: "{number}", with: String(number)))
                }
                lines.append(bullet(item.1, phrases: phrases))
            }
            if unchecked { lines.append(phrases.unchecked) }
        }
        if !own.isEmpty {
            lines.append(more.ownAnswers.replacingOccurrences(of: "{numbers}", with: own.map(String.init).joined(separator: ", ")))
        }
        return lines.joined(separator: "\n") + "\n\n" + phrases.footer
    }

    /// "Welche deiner bisherigen Antworten ...?", "Check all your
    /// answers": a check of every earlier answer, for
    /// `answer(for:previousAnswers:...)`, not only of the last one.
    static func asksAboutAllAnswers(_ question: String) -> Bool {
        guard asksToVerify(question) else { return false }
        return DocumentAnswers.withoutAttachmentLabel(question).lowercased()
            .range(of: allAnswersPattern, options: .regularExpression) != nil
    }

    /// How many findings the check of all earlier answers lists.
    static let maximumAllFindings = 16

    /// What the app finds in one answer, statement by statement, and
    /// whether it says things the app cannot check. An item of a list
    /// under a line about work ("Hier sind die drei Restaurants:") is
    /// said to be work.
    private static func findings(in answer: String, checker: Checker,
                                 factCheck: (String) -> String?) -> (findings: [Finding], unchecked: Bool) {
        var findings: [Finding] = []
        var unchecked = false
        let statements = contextualStatements(in: answer)
        // What the answer is about: "Da der Name in den Bereichen ... verknüpft
        // ist, ist er ein realer Ort" names nothing itself.
        let topic = statements.lazy.compactMap { checker.name(in: $0.text) }.first
        for statement in statements {
            let sentence = statement.text
            var found = checker.check(sentence, workContext: statement.workContext, topic: topic)
            if found.isEmpty { found = checker.marks(in: sentence) }
            if let general = factCheck(sentence)?.trimmingCharacters(in: .whitespacesAndNewlines), !general.isEmpty {
                found.append(Finding(right: false, text: general))
            }
            if found.isEmpty, isClaim(sentence) { unchecked = true }
            for finding in found where !findings.contains(finding) { findings.append(finding) }
        }
        return (findings, unchecked)
    }

    private static func bullet(_ finding: Finding, phrases: Phrases) -> String {
        "• " + (finding.neutral ? "" : finding.right ? phrases.right : phrases.wrong) + finding.text
    }

    /// The app's own answer held against the document (see `OwnAnswerCheck`).
    private static func ownFindings(in answer: String, source: String, language: AppLanguage, today: Date,
                                    timeZone: TimeZone) -> [Finding] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let currentYear = calendar.component(.year, from: today)
        return OwnAnswerCheck(facts: facts(in: source, currentYear: currentYear), language: language,
                              currentYear: currentYear).findings(in: answer)
    }

    /// At most `limit`, in the answer's order; what is wrong comes first
    /// when there are more.
    private static func capped(_ findings: [Finding], to limit: Int) -> [Finding] {
        let kept = keptIndices(findings, limit: limit)
        return findings.indices.filter(kept.contains).map { findings[$0] }
    }

    private static func keptIndices(_ findings: [Finding], limit: Int) -> Set<Int> {
        guard findings.count > limit else { return Set(findings.indices) }
        let order = findings.indices.filter { !findings[$0].right } + findings.indices.filter { findings[$0].right }
        return Set(order.prefix(limit))
    }

    private static func isOwnCheck(_ answer: String) -> Bool {
        let flat = collapsed(answer)
        return phrases.values.contains { flat.contains(collapsed($0.footer)) }
    }

    /// An answer the app gave itself from the document (`DocumentAnswers`,
    /// `DocumentSections`, `NameCheck`): it ends with the line saying so.
    static func isOwnAnswer(_ answer: String) -> Bool {
        let flat = collapsed(answer)
        return DocumentAnswers.phrases.values.contains {
            flat.contains(collapsed($0.fromDocument)) || flat.contains(collapsed($0.computed))
        } || NameCheck.isOwnAnswer(answer)
    }

    /// A check asked for in so many words: "Prüfe ...", "anhand des
    /// Dokuments", "Nenne konkrete Fehler", "Ist sie vollständig?"; not a
    /// bare "Stimmt das?" or "Wirklich?".
    static func asksExplicitly(_ question: String) -> Bool {
        asksToVerify(question)
            && DocumentAnswers.withoutAttachmentLabel(question).lowercased().range(of: explicitPattern, options: .regularExpression) != nil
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
        let more: SectionPhrases
        let sectionPhrases: DocumentSections.Phrases
        let currentMonth: Int
        /// The entries under schooling and under work (see `DocumentSections`).
        let schooling: Set<Int>
        let work: Set<Int>
        /// The personal details the document gives.
        let details: Set<DocumentSections.Detail>
        let factLines: [String]
        /// The lines of the document's headings, and their titles.
        let headingLines: Set<Int>
        let headingTitles: [String]
        /// The document's own line that its names are made up.
        let inventedLine: String?
        let own: OwnPhrases
        /// The person's name in the title line (see `DocumentSections.titleName`).
        let titleName: String?

        init(source: String, language: AppLanguage, today: Date, timeZone: TimeZone) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let currentYear = calendar.component(.year, from: today)
            let facts = DocumentCheck.facts(in: source, currentYear: currentYear)
            let entries = DocumentLookup.entries(in: facts, currentYear: currentYear)
            self.facts = facts
            phrases = Phrases.for(language)
            answerPhrases = DocumentAnswers.Phrases.for(language)
            more = SectionPhrases.for(language)
            sectionPhrases = DocumentSections.Phrases.for(language)
            self.language = language
            self.timeZone = timeZone
            self.calendar = calendar
            self.today = today
            self.currentYear = currentYear
            currentMonth = calendar.component(.month, from: today)
            birth = DocumentCheck.birth(in: facts, timeZone: timeZone)
            document = DocumentFacts.Document(facts)
            self.entries = entries
            dated = entries.indices.filter { DocumentCheck.isPeriod(entries[$0]) }
            schooling = Set(DocumentSections.indices(of: .schooling, in: entries))
            work = Set(DocumentSections.indices(of: .work, in: entries))
            details = DocumentSections.personalDetails(in: facts)
            factLines = facts.components(separatedBy: "\n")
            let headings = DocumentFacts.headings(in: facts)
            headingLines = Set(headings.map(\.line))
            headingTitles = headings.map(\.title).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            inventedLine = NameCheck.inventedLine(in: facts)
            own = OwnPhrases.for(language)
            titleName = DocumentSections.titleName(in: facts)
        }

        typealias Claim = (right: Bool, text: String)

        /// - Parameters:
        ///   - workContext: the sentence is an item of a list under a line
        ///     about work ("Hier sind die drei Restaurants:").
        ///   - topic: what the answer is about, for a sentence that only
        ///     points to it ("der Name", "er").
        func check(_ sentence: String, workContext: Bool = false,
                   topic: (phrase: String, lines: Set<Int>)? = nil) -> [Finding] {
            var claims: [Claim] = []
            var birthRange: Range<String.Index>?
            if let claim = birthClaim(in: sentence) {
                claims.append(claim.result)
                birthRange = claim.range
            }
            claims += ages(in: sentence)
            let groups = DocumentCheck.groups(in: sentence, currentYear: currentYear)
                .filter { group in birthRange.map { !group.range.overlaps($0) } ?? true }
            if let missing = missing(in: sentence, groups: groups) {
                // "Für 2006 bis 2010 gibt es keine Angabe": what the
                // sentence calls missing, not the period it names.
                claims.append(missing)
            } else if let only = onlyPeriod(in: sentence, groups: groups) {
                claims.append(only)
            } else {
                claims += entryPeriods(in: sentence, groups: groups)
            }
            claims += totals(in: sentence, groups: groups, workContext: workContext)
            claims += schoolsAsWork(in: sentence, workContext: workContext)
            if let study = studies(in: sentence) { claims.append(study) }
            if let real = reality(in: sentence, topic: topic) { claims.append(real) }
            claims += sections(in: sentence, topic: topic)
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
            var text = fill(phrases.periodWrong, values(periods.joined(separator: ", ")))
            // The period of another entry: the model listed the schools'
            // years beside restaurants ("Restaurant Zum Igel, 1985 - 1989").
            if let owner = dated.first(where: { index in
                !candidates.contains(index) && DocumentCheck.span(of: entries[index]).map { $0.same(as: group.span) } == true
            }) {
                text += " " + fill(more.periodOf, ["claimed": group.text,
                                                   "other": DocumentCheck.shortened(entries[owner].text, limit: 40)])
            }
            return (false, text)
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

        // MARK: Missing, totals, sections

        /// Something the sentence calls missing from the document: a
        /// personal detail ("Ein Geburtsdatum ist nicht angegeben"), a
        /// period ("keine Angabe zu 2006 bis 2010") or an entry it names.
        /// Wrong when the document gives it, right when it does not.
        func missing(in sentence: String, groups: [Group]) -> Claim? {
            let lower = sentence.lowercased()
            guard !sentence.contains("?"), !sentence.contains("？"),
                  DocumentCheck.matches(lower, DocumentCheck.missingPattern) else { return nil }
            let quote = DocumentCheck.quote(sentence)
            let email = DocumentCheck.matches(lower, DocumentSections.Detail.email.pattern)
            var asked = DocumentSections.Detail.allCases.filter {
                DocumentCheck.matches(lower, $0.pattern) && !($0 == .address && email)
            }
            // "Das Dokument enthält keine Angaben zu deinem Namen": "Namen"
            // is no label word, and the name is in the title line.
            if !asked.contains(.name), DocumentCheck.matches(lower, DocumentCheck.ownNamePattern) { asked.insert(.name, at: 0) }
            if !asked.isEmpty {
                let given = asked.filter(details.contains)
                guard given.isEmpty else {
                    let names = given.map { sectionPhrases.details[$0.rawValue] }.joined(separator: sectionPhrases.separator)
                    var text = fill(more.detailGiven, ["quote": quote, "details": names])
                    if given.contains(.name), let titleName { text += " " + fill(own.nameInTitle, ["name": titleName]) }
                    return (false, text)
                }
                return (true, fill(more.missingRight, ["quote": quote]))
            }
            // "Genaue Monate sind nicht angegeben" says how exact the
            // periods are, not that they are missing.
            guard !DocumentCheck.matches(lower, DocumentCheck.precisionPattern) else { return nil }
            var found: [Int] = []
            for group in groups {
                let called = DocumentSections.interval(group.span, open: false, currentYear: currentYear,
                                                       currentMonth: currentMonth)
                for index in dated where !found.contains(index) {
                    guard let span = DocumentCheck.span(of: entries[index]) else { continue }
                    let own = DocumentSections.interval(span, open: false, currentYear: currentYear,
                                                        currentMonth: currentMonth)
                    if own.start < called.end && called.start < own.end { found.append(index) }
                }
            }
            // What it names: an entry, or a heading ("zum Praktikum"). Only
            // entries with a period: "keine Angaben" named the CV's line
            // "Alle Namen, Orte und Angaben ... sind frei erfunden".
            for entity in document.entities(in: sentence) {
                let lines = Set(entity.lines)
                for index in DocumentLookup.named(by: lines, in: entries).compactMap({ entries.firstIndex(of: $0) })
                    where !found.contains(index) && entries[index].period != nil && !DocumentCheck.isPersonal(entries[index]) {
                    found.append(index)
                }
            }
            if !found.isEmpty {
                let listed = found.prefix(3).map { describe(entries[$0], heading: false, limit: 50) }
                return (false, fill(more.missingWrong, ["quote": quote, "entries": listed.joined(separator: "; ")]))
            }
            return groups.isEmpty ? nil : (true, fill(more.missingRight, ["quote": quote]))
        }

        /// A total of years ("insgesamt 10 Jahre in den Restaurants") or a
        /// span ("insgesamt von 1985 bis 2006") for work, schooling or
        /// internships, against the document's periods added up (see
        /// `DocumentSections.total`; with periods that overlap, either sum
        /// is right).
        func totals(in sentence: String, groups: [Group], workContext: Bool) -> [Claim] {
            let lower = sentence.lowercased()
            guard DocumentCheck.matches(lower, DocumentSections.totalPattern) else { return [] }
            let named = DocumentSections.category(in: lower)
            let category: DocumentSections.Category?
            if let named {
                category = named.hasPeriods ? named : nil
            } else {
                category = workContext ? .work : nil
            }
            guard let category else { return [] }
            let list = DocumentSections.indices(of: category, in: entries).filter { entries[$0].period != nil }
            let lengths = list.compactMap {
                DocumentSections.length(of: entries[$0], currentYear: currentYear, currentMonth: currentMonth)
            }
            guard !lengths.isEmpty else { return [] }
            let together = DocumentSections.total(lengths)
            let quote = DocumentCheck.quote(sentence)
            var periods = list.prefix(4).compactMap { entries[$0].period }.joined(separator: ", ")
            if list.count > 4 { periods += ", …" }
            var result: [Claim] = []
            if let claimed = DocumentCheck.claimedMonths(in: lower) {
                let right = abs(claimed - together.sum) < 12 || abs(claimed - together.union) < 12
                result.append((right, fill(more.total, [
                    "quote": quote, "periods": periods,
                    "total": DocumentSections.duration(together.union, language: language),
                ])))
            }
            let years = list.compactMap { entries[$0].years }
            if let span = groups.first(where: { $0.span.start.year < $0.span.end.year }),
               let low = years.map(\.lowerBound).min(), let high = years.map(\.upperBound).max() {
                let headings = list.compactMap { entries[$0].heading }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                result.append((span.span.start.year == low && span.span.end.year == high, fill(more.span, [
                    "quote": quote, "headings": sectionPhrases.quoted(headings),
                    "from": answerPhrases.yearLabel(low), "to": answerPhrases.yearLabel(high),
                ])))
            }
            return result
        }

        /// A school given as a workplace: "Beschäftigungszeitraum 1989 -
        /// 1993, Gymnasium für Kulinarik", or listed under "Hier sind die
        /// drei Restaurants:". Not when the sentence also names a real
        /// workplace ("nach der Kochakademie im Restaurant Zum Igel"), says
        /// it was schooling, or denies it.
        func schoolsAsWork(in sentence: String, workContext: Bool) -> [Claim] {
            guard !schooling.isEmpty, !work.isEmpty else { return [] }
            let lower = sentence.lowercased()
            guard workContext || DocumentCheck.matches(lower, DocumentSections.workWords),
                  !DocumentCheck.matches(lower, DocumentCheck.negationPattern),
                  !DocumentCheck.matches(lower, DocumentSections.schoolingWords),
                  !DocumentCheck.matches(lower, DocumentCheck.studyPattern),
                  !DocumentCheck.matches(lower, DocumentCheck.learnPattern) else { return [] }
            let names = named(in: sentence)
            guard !names.contains(where: { !$0.entries.isDisjoint(with: work) && $0.entries.isDisjoint(with: schooling) })
            else { return [] }
            var seen = Set<Int>()
            var result: [Claim] = []
            for name in names where name.entries.isSubset(of: schooling) {
                guard let index = name.entries.min(), seen.insert(index).inserted,
                      let heading = entries[index].heading else { continue }
                var subject = name.phrase
                if let start = subject.firstIndex(where: \.isUppercase) { subject = String(subject[start...]) }
                result.append((false, fill(more.schoolAsWork, ["subject": subject, "heading": heading])))
            }
            return result
        }

        /// What `DocumentFacts.marked` would mark in the sentence: a year
        /// next to an entry the document gives other years, for a statement
        /// nothing else here could check. Not its mark for work said of
        /// schooling: "Nach der Kochakademie Lindau arbeitete ich im
        /// Restaurant Zum Igel" is about both, which `schoolsAsWork` sees.
        func marks(in sentence: String) -> [Finding] {
            let template = DocumentFacts.sectionMarkers[language] ?? DocumentFacts.sectionMarkers[.english]!
            let section = template.components(separatedBy: "{heading}").first ?? template
            return DocumentFacts.entryMarks(in: sentence, source: facts, language: language)
                .filter { section.isEmpty || !$0.text.hasPrefix(section) }
                .map { Finding(right: false, text: fill(more.marked, ["quote": DocumentCheck.quote(sentence), "mark": $0.text])) }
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

        // MARK: Real or made up, and under which heading

        /// The first name of the document the sentence has, that is not a
        /// heading: "Igel-the-Lotti-Rocker" of "Ja, Igel-the-Lotti-Rocker
        /// ist ein realer Ort".
        func name(in sentence: String) -> (phrase: String, lines: Set<Int>)? {
            var rest = sentence
            for _ in 0..<4 {
                guard let found = DocumentLookup.subject(in: rest, lines: factLines) else { return nil }
                if !found.lines.isSubset(of: headingLines) { return found }
                guard let range = rest.range(of: found.phrase) else { return nil }
                rest.replaceSubrange(range, with: String(repeating: " ", count: found.phrase.count))
            }
            return nil
        }

        /// The name a sentence is about: its own, or the answer's when it
        /// only points to it ("der Name", "er", "it").
        private func subject(of sentence: String, topic: (phrase: String, lines: Set<Int>)?)
            -> (phrase: String, lines: Set<Int>)? {
            if let own = name(in: sentence) { return own }
            guard let topic, DocumentCheck.matches(sentence, DocumentCheck.referencePattern) else { return nil }
            return topic
        }

        /// A name of the document called real ("ist ein realer Ort",
        /// "existiert", "real place") when the document says its names
        /// are made up: wrong, with the document's line; called made up or
        /// not real: right. Not a place of the app's table: "Lindau ist ein
        /// realer Ort" is true whatever the document says of its own names.
        func reality(in sentence: String, topic: (phrase: String, lines: Set<Int>)?) -> Claim? {
            guard let inventedLine else { return nil }
            let lower = sentence.lowercased()
            let clauses = lower.components(separatedBy: CharacterSet(charactersIn: ",;:()"))
            let saysReal = clauses.contains {
                DocumentCheck.matches($0, DocumentCheck.realPattern) && !DocumentCheck.matches($0, DocumentCheck.notRealPattern)
            }
            let saysMadeUp = !saysReal && DocumentCheck.matches(lower, DocumentCheck.notRealPattern)
            guard saysReal || saysMadeUp, let name = subject(of: sentence, topic: topic),
                  NameCheck.place(named: name.phrase) == nil,
                  // The document's own line quoted back says nothing new.
                  !lower.contains(inventedLine.lowercased()) else { return nil }
            return (saysMadeUp, fill(more.invented, ["quote": DocumentCheck.quote(sentence), "line": inventedLine]))
        }

        /// A name said to stand under a heading it is not under: "Da der Name
        /// in den Bereichen „Berufserfahrung“ und „Schulbildung“ explizit
        /// verknüpft ist" of a restaurant listed under the internship, the
        /// jobs and the awards, never under the schools.
        func sections(in sentence: String, topic: (phrase: String, lines: Set<Int>)?) -> [Claim] {
            let lower = sentence.lowercased()
            guard !headingTitles.isEmpty, !DocumentCheck.matches(lower, DocumentCheck.negationPattern) else { return [] }
            let named = headingTitles.filter { title in
                title.count >= 5 && !DocumentSections.matches(title.lowercased(), DocumentSections.documentTitle)
                    && lower.range(of: #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: title.lowercased())
                                   + #"(?![\p{L}\p{N}])"#, options: .regularExpression) != nil
            }
            guard !named.isEmpty, let name = subject(of: sentence, topic: topic) else { return [] }
            var under: [String] = []
            for entry in entries where !name.lines.isDisjoint(with: entry.lines) {
                if let heading = entry.heading, !under.contains(heading) { under.append(heading) }
            }
            var phrase = name.phrase
            if let start = phrase.firstIndex(where: \.isUppercase) { phrase = String(phrase[start...]) }
            guard !under.isEmpty else {
                // "Im Abschnitt „Schulbildung“ steht nur „Jonas von Halden“":
                // the name is the title line, before the first heading.
                guard let first = headingLines.min(), name.lines.contains(where: { $0 < first }) else { return [] }
                return named.map { (false, fill(own.titleNotUnder, ["name": phrase, "heading": $0])) }
            }
            return named.filter { !under.contains($0) }.map { heading in
                (false, fill(more.notUnder, ["name": phrase, "heading": heading,
                                             "headings": sectionPhrases.quoted(under)]))
            }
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
        contextualStatements(in: answer).map(\.text)
    }

    /// The statements, each with whether it is an item of a list under a
    /// line about work ("Hier sind die drei Restaurants mit Standort und
    /// Beschäftigungszeitraum:"): the model listed the three schools there.
    static func contextualStatements(in answer: String) -> [(text: String, workContext: Bool)] {
        var result: [(text: String, workContext: Bool)] = []
        var inCode = false
        var context = false
        for raw in answer.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCode.toggle()
                continue
            }
            guard !inCode else { continue }
            let item = trimmed.range(of: #"^(?:[•◦·▪*+]\s*|[-\x{2013}]\s+|\d{1,2}[.)]\s+)"#, options: .regularExpression) != nil
            if !item, !trimmed.isEmpty {
                // A line of its own says what the list after it is.
                let lower = trimmed.lowercased()
                context = matches(lower, DocumentSections.workWords) && !matches(lower, DocumentSections.schoolingWords)
            }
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
                if !cleaned.isEmpty { result.append((cleaned, item && context)) }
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

    static func endsSentence(_ text: [Character], at index: Int) -> Bool {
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
        // "... wurde am 14.03.1981 in Lindau geboren": the place may stand
        // between the date and the word. Without it the sentence held
        // nothing the app could compare, and "Stimmen diese Angaben?"
        // went to the model.
        let place = #"(?:(?:in|im|à|au|a|en|em|nel|nella|в|у)\s+(?:[^\s,.;:()]+\s+){1,4}?)?"#
        return #"^\s*\**\s*[(\[]?\s*"# + place + "(?:" + (marks + verbs).joined(separator: "|") + ")"
    }()

    /// Words that call something wrong.
    private static let deniedPattern =
        #"falsch|fehlerhaft|nicht (?:korrekt|richtig|stimmig|zutreffend)|stimmt nicht|unrichtig|inkorrekt|\bwrong\b|incorrect|not (?:correct|right|accurate)|inaccurate|mistaken|erroneous|\bfaux\b|\bfausse|inexact|equivocad|erróne|sbagliat|errat[oaie]\b|non (?:è )?corrett|errad[oa]|incorret|неправильн|неверн|ошибочн|ошибк|невірн|помилк|λάθος|λανθασμέν|εσφαλμέν|間違|誤り|正しくない|틀리|틀렸|틀린|잘못|错误|錯誤|不对|不對|不正确|不正確|有误|有誤|错了|錯了|唔啱|錯咗"#

    /// Words that say someone studied.
    private static let studyPattern =
        #"\bstudier\w*|\bstudium\w*|\bstudien\w*|\bstudent\w*|\bstud(?:ied|ying|ies|y)\b|\bdegree\b|\bmajored\b|\bétudi\w*|\bétudes?\b|\bestud(?:i\w*|ou|ava|ar|ando|ante\w*)|\bstudi(?:ato|ava|avo|are|ò|ente\w*|ando|o)?\b|учил(?:ся|ась|ись)|учёб|учеб|обучени|навчав|навчал|навчанн|σπούδασ|σπουδ|φοιτ|留学|留學|学ん|在学|専攻|공부|유학|전공|재학|读书|讀書|就读|就讀|攻读|攻讀|念书|念書|唸書|主修|修读|修讀|求学|求學"#

    private static let negationPattern =
        #"\b(?:kein\w*|nicht|nie|niemals|not|never|no|none|pas|jamais|nunca|ningún|ninguna|nessun\w*|non|não|nenhum\w*|не|ні|δεν|μην)\b|ない|않|没有|沒有|未|冇"#

    /// Words that limit a statement to what follows.
    private static let onlyPattern =
        #"\b(?:ausschließlich|ausschliesslich|nur|lediglich|einzig|allein|only|exclusively|solely|uniquement|seulement|exclusivement|solo|solamente|únicamente|soltanto|esclusivamente|unicamente|apenas|somente|только|исключительно|лишь|лише|тільки|виключно|винятково|μόνο|αποκλειστικά)\b|のみ|だけ|에만|까지만|仅|僅|只|淨係"#

    private static let notOnlyPattern =
        #"nicht nur|not only|non seulement|no solo|no sólo|non solo|não só|não apenas|не только|не лише|не тільки|όχι μόνο"#

    /// Words that call something missing from the document: "keine
    /// Angabe zu 2006 bis 2010", "nicht angegeben", "not mentioned".
    private static let missingPattern =
        #"\bkeine\w* (angabe|information|info|eintr[aä]g|daten|hinweis|erwähnung|details)|\bnicht (angegeben|erwähnt|genannt|aufgeführt|dokumentiert|enthalten|vermerkt|ersichtlich|vorhanden|belegt|beschrieben)|\bfehl(t|en|ende\w*)\b|\bunbekannt\b|\bnichts (über|zu|dazu|davon)\b|\bno (information|details|data|entry|entries|mention|record)|\bnot (mentioned|stated|given|listed|specified|documented|included|provided|recorded)|\bmissing\b|\bunknown\b|\baucune (information|mention|donnée|indication)|\bpas (mentionné|indiqué|précisé)|\bninguna (información|mención|indicación)|\bno (se )?(menciona|indica)|\bnessuna (informazione|indicazione|menzione)|\bnon (è )?(indicat|menzionat|riportat)|\bnenhuma (informação|menção|indicação)|\bnão (é )?(mencionad|informad|indicad)|нет (информации|данных|сведений|упоминани)|не (указан|упомянут)|немає (інформації|даних|відомостей|згадк)|не (вказан|зазначен|згадан)|δεν (αναφέρ|υπάρχ)|記載がな|書かれていな|不明|기재되어 있지 않|언급되지 않|没有(提到|记载|说明|信息)|沒有(提到|記載|說明|資料|資訊|寫)|未(提及|注明|註明)|冇(提|寫)"#

    /// How exact a period is ("Genaue Monate sind nicht angegeben"), not
    /// whether it is there.
    private static let precisionPattern =
        #"\b(monat\w*|tag|tage|datum|genau\w*|exakt\w*|month\w*|days?|dates?|exact\w*|precise\w*|mois|jours?|mes|meses|días?|fechas?|exact[oa]s?|mes[ei]|giorn[oi]|precis[oi]|mês|dias?|datas?|месяц\w*|дн\w*|точн\w*|місяц\w*|точн\w*|μήν\w*|ημέρ\w*|ακριβ\w*)\b"#

    /// Words that say an entry was schooling: "besuchte", "gelernt".
    private static let learnPattern =
        #"\b(besuch\w*|gelernt|lernte\w*|schüler\w*|abschluss|abitur|attended|graduated|learned|learnt|student|pupil|fréquent\w*|élève|asisti\w*|alumn[oa]|frequent\w*|allievo|cursou|aluno|училс|учился|училась|навчав\w*|φοίτ\w*)\b|通っ|卒業|다녔|졸업|就读|就讀|毕业|畢業"#

    /// A name called real: "ist ein realer Ort", "existiert wirklich",
    /// "is a real place", "really exists"; not "real name", not "existiert
    /// im Dokument".
    static let realPattern =
        #"\breale?[rsnm]?\s+(?:ort|orte|stadt|städte|restaurant|restaurantbetrieb|betrieb|lokal|firma|unternehmen|person|mensch|künstler\w*|existenz)\b|\b(?:ist|sind|war|waren)\s+(?:\w+\s+)?real\b|\bexistier\w*\b(?!\s+(?:nur\s+)?(?:im|in dem|in diesem|in der|in meinem|laut)\b)|\bgibt es\s+(?:\w+\s+)?(?:wirklich|tatsächlich|echt)\b|\b(?:tatsächlich|wirklich)e[rsnm]?\s+(?:ort|stadt|restaurant|betrieb|lokal|person)\b|\btatsächlich\s+existier\w*|\becht(?:e[rsnm]?)\s+(?:ort|stadt|restaurant|betrieb|lokal|firma|person)\b|\bnicht\s+(?:frei\s+)?(?:erfunden|fiktiv\w*|ausgedacht)|\b(?:is|are|was|were)\s+(?:a\s+|an\s+)?(?:really\s+)?real\b(?!\s+name)|\breal\s+(?:place|town|city|village|restaurant|person|location|business|company|establishment)\b|\b(?:really|actually)\s+exists?\b|\bexists?\s+in\s+(?:reality|real life)\b|\bnot\s+(?:fictional|fictitious|invented|made[- ]up)\b|\best\s+(?:un\s+|une\s+)?(?:lieu\s+)?r[ée]el(?:le)?\b|\blieu\s+r[ée]el\b|\bexiste\s+(?:vraiment|réellement|bel et bien)\b|\bes\s+(?:un\s+lugar\s+)?real\b|\blugar\s+real\b|\bexiste\s+(?:realmente|de verdad|mesmo)\b|\bè\s+(?:un\s+luogo\s+)?reale\b|\bluogo\s+reale\b|\besiste\s+(?:davvero|realmente)\b|\bé\s+(?:um\s+lugar\s+)?real\b|реальн\w*\s+(?:место|город|ресторан|человек|місце|місто|людина)|(?:действительно|реально)\s+существу|существует на самом деле|(?:справді|дійсно)\s+існу|існує насправді|πραγματικ\w*\s+(?:τόπος|μέρος|πόλη|εστιατόριο|πρόσωπο)|υπάρχει πραγματικά|πράγματι υπάρχει|実在する|実在の|実際に存在|本当に存在|실제로 존재|실존하는|실재하는|실제 장소|真实存在|真實存在|确实存在|確實存在|真的存在|真实的地方|真實的地方|现实中存在|現實中存在"#

    /// A name called made up or not real: "kein realer Ort", "erfunden",
    /// "fictional", "doesn't exist".
    static let notRealPattern =
        #"\bkein(?:e[rsnm]?)?\s+(?:reale[rsnm]?|echte[rsnm]?|tatsächliche[rsnm]?|wirkliche[rsnm]?|existierende[rsnm]?)\b|\bnicht\s+(?:real|echt|existent|wirklich existier\w*|tatsächlich existier\w*)\b|\bexistiert\s+(?:\w+\s+)?nicht\b|\bgibt es\s+(?:\w+\s+)?nicht\b|(?<!nicht )(?<!nicht frei )\b(?:frei erfunden|erfunden\w*|fiktiv\w*|ausgedacht\w*)\b|\bnot\s+(?:a\s+|an\s+)?(?:real|actual|existing|genuine)\b|\bisn't\s+(?:a\s+)?real\b|\b(?:doesn't|does not|don't|do not)\s+(?:really\s+|actually\s+)?exist\b|(?<!not )\b(?:fictional|fictitious|invented|made[- ]up|imaginary)\b|\bn'existe\s+pas\b|\bpas\s+(?:un\s+|une\s+)?(?:lieu\s+)?(?:réel|réelle|vrai|vraie|véritable)\b|\b(?:fictif|fictive|fictifs|fictives|inventée?s?|imaginaire)\b|\bno\s+existe\b|\bno\s+es\s+(?:un\s+lugar\s+)?real\b|\b(?:ficticio|ficticia|inventad[oa]s?|imaginari[oa])\b|\bnon\s+esist\w*|\bnon\s+è\s+(?:un\s+luogo\s+)?reale\b|\b(?:fittizi[oa]|inventat[oa]|immaginari[oa])\b|\bnão\s+existe\b|\bnão\s+é\s+(?:um\s+lugar\s+)?real\b|\b(?:fictíci[oa]|imaginári[oa])\b|не\s+существу\w*|не\s+реальн\w*|вымышлен\w*|выдуман\w*|не\s+існу\w*|вигадан\w*|фіктивн\w*|δεν\s+υπάρχει|φανταστικ\w*|επινοημέν\w*|πλασματικ\w*|実在しない|存在しない|架空|フィクション|존재하지 않|실존하지 않|가상|허구|不存在|虚构|虛構|杜撰"#

    /// The person's name in a sentence that calls it missing, where the
    /// labels of `DocumentSections.Detail` do not see it: "keine Angaben zu
    /// deinem Namen", "о вашем имени".
    static let ownNamePattern =
        #"\b(?:dein|deinem|deinen|deines|mein|meinem|meinen|meines|sein|seinem|seinen|seines|ihr|ihrem|ihren|ihres)\s+(?:vor|nach|familien|künstler)?namens?\b|\bимени\b|\bімені\b|\bονόματ(?:ος|ός)\b"#

    /// A sentence that only points to what the answer is about: "der Name",
    /// "er", "it".
    static let referencePattern =
        #"\b(?:der name|dieser name|den namen|dem namen|er|es|dieser|dieses|the name|this name|it|this|he|le nom|ce nom|il|el nombre|este nombre|él|il nome|questo nome|esso|o nome|esse nome|este nome|ele|это имя|имя|он|оно|це ім'я|ім'я|він|воно|το όνομα|αυτό|αυτός)\b"#

    /// A check asked for in so many words (see `asksExplicitly`).
    static let explicitPattern =
        #"prüf|kontroll|check|verif|vérifi|contrôl|revis|comprueb|controll|confer|провер|перевір|έλεγξ|ελέγξ|επαλήθευ|確認|チェック|検証|확인|검토|검증|检查|核对|核實|核实|檢查|核對|dokument|lebenslauf|\bcv\b|\bpdf\b|document|resume|résumé|currículum|curriculum|currículo|документ|резюме|έγγραφο|βιογραφικό|文書|書類|履歴書|문서|이력서|文档|文件|文檔|简历|簡歷|履歷|fehler|\berrors?\b|mistakes?|erreurs?|errores|errori|erros|ошибк|помилк|λάθ|間違|誤り|틀린|오류|错误|錯誤|vollständig|\bcomplete\b|\bcomplet[aoe]?\b"#

    /// An earlier answer, not only the last: "bisherigen Antworten",
    /// "your previous answers". Not "deine vorherige Antwort", one answer:
    /// "Prüfe deine vorherige Antwort ausschließlich anhand des
    /// Originaldokuments." asks about the last one alone.
    private static let allAnswersPattern =
        #"(?:bisherig|vorherig|früher)\w*+(?!\s+antwort\b)|irgendwo|irgendwelche fehler|any mistakes|anything wrong|alle (deine |ihre )?antworten|deine(r|n)? antworten|ihre(r|n)? antworten|previous answers|earlier answers|your answers|all (of )?your answers|tes réponses|vos réponses|réponses précédentes|tus respuestas|sus respuestas|respuestas anteriores|tue risposte|risposte precedenti|suas respostas|tuas respostas|respostas anteriores|твоих|ваших|твои ответы|ваши ответы|предыдущ\w*+(?!\s+ответ\b)|твоїх|твої відповіді|ваші відповіді|попередн\w*+(?!\s+відповідь\b)|απαντήσεις σου|προηγούμεν\w*+(?!\s+απάντησ[ηή]\b)|これまでの|今までの|前の回答|지금까지|이전 답변|앞선 답변|之前的|以前的|前面的|先前的|刚才的|剛才的|頭先|之前嘅"#

    /// The years (and months) a sentence gives as a length: "10 Jahre",
    /// "3 Jahre und 4 Monate", "12 years"; in months.
    static func claimedMonths(in lower: String) -> Int? {
        let yearsPattern =
            #"(?<![\d.,])(\d{1,2})(?:[.,](\d))?\s*(?:jahre?n?|years?|yrs?|ans?|años?|anni|anno|anos?|лет|года?|років|роки|рік|χρόνια|έτη|έτος)\b|(?<![\d.,])(\d{1,2})\s*(?:年|년)"#
        let monthsPattern =
            #"(?<![\d.,])(\d{1,2})\s*(?:monate?n?|months?|mois|mes(?:es)?|mes[ei]|mês|месяц\w*|місяц\w*|μήνες|μήνας|か月|ヶ月|개월|个月|個月)"#
        let ns = lower as NSString
        var months = 0
        var found = false
        if let regex = try? NSRegularExpression(pattern: yearsPattern),
           let match = regex.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)) {
            let whole = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 3)
            if whole.location != NSNotFound, let years = Int(ns.substring(with: whole)) {
                months += years * 12
                found = true
                let tenth = match.range(at: 2)
                if tenth.location != NSNotFound, let digit = Int(ns.substring(with: tenth)) { months += digit * 12 / 10 }
            }
        }
        if let regex = try? NSRegularExpression(pattern: monthsPattern),
           let match = regex.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)),
           let value = Int(ns.substring(with: match.range(at: 1))) {
            months += value
            found = true
        }
        return found ? months : nil
    }

    // MARK: - Asking for a check

    private static let thanksPattern =
        #"^(?:danke(?: dir| schön| sehr)?|vielen dank|thanks|thank you|merci(?: beaucoup)?|gracias|grazie|obrigad[oa]|спасибо|дякую|ευχαριστώ|ありがとう(?:ございます)?|감사합니다|고마워|谢谢|謝謝|感谢|感謝|多謝|ok|okay|gut|hm+|bitte|please)$"#

    /// "Und", "also", "and" before what a sentence asks.
    private static let leadPattern =
        #"(?:(?:und|aber|also|ok|okay|gut|na|nun|hm+|and|but|so|well|et|mais|alors|donc|y|pero|entonces|bueno|e|ma|allora|quindi|mas|então|и|а|но|так|ну|і|але|то|και|αλλά|λοιπόν)\s+)*"#

    /// A sentence that asks for evidence of a check, not for a check:
    /// "Belege deine Prüfung mit Textstellen.", "Support your check with
    /// quotes from the text.".
    private static let supportPattern: String = {
        let supports = [
            #"(?:belege|beleg|begründe|begründ|untermauere|untermauer|stütze|zitiere|zitier)(?: \S+){0,4}? (?:mit |durch |anhand )?(?:textstellen|zitaten|zitate|belegen|stellen|passagen|quellen|originalstellen)\b.*"#,
            #"(?:belege|begründe|untermauere|zitiere)(?: bitte)? (?:deine|die|jede|ihre) (?:prüfung|antwort|aussage|aussagen|bewertung|einschätzung|angaben)\b.*"#,
            #"(?:nenne|gib|zeige|zitiere)(?: \S+){0,3}? (?:die )?(?:textstellen|zitate|belege|originalstellen)\b.*"#,
            #"(?:support|back up|justify|substantiate|prove|cite|quote|give|show)(?: \S+){0,4}? (?:with |using |by )?(?:quotes|quotations|passages|text passages|excerpts|evidence|citations|references|lines)\b.*"#,
            #"(?:support|back up|justify|substantiate)(?: \S+){0,3}? (?:check|answer|assessment|verdict|review|statements|claims)\b.*"#,
            #"(?:justifie|justifiez|appuie|appuyez|étaye|étayez|cite|citez|prouve|prouvez)(?: \S+){0,4}? (?:avec |par |à l'aide de )?(?:des |les )?(?:citations|passages|extraits|preuves|références)\b.*"#,
            #"(?:justifica|justifique|respalda|respalde|fundamenta|fundamente|cita|cite|demuestra|demuestre)(?: \S+){0,4}? (?:con |mediante )?(?:citas|pasajes|fragmentos|extractos|pruebas|referencias)\b.*"#,
            #"(?:giustifica|giustifichi|motiva|motivi|supporta|cita|citi|dimostra)(?: \S+){0,4}? (?:con |tramite )?(?:citazioni|passaggi|estratti|prove|riferimenti)\b.*"#,
            #"(?:justifique|justifica|fundamente|fundamenta|comprove|comprova|cite|cita)(?: \S+){0,4}? (?:com |através de )?(?:citações|trechos|passagens|excertos|provas|referências)\b.*"#,
            #"(?:обоснуй|обоснуйте|подтверди|подтвердите|процитируй|процитируйте|приведи|приведите)(?: \S+){0,4}? (?:цитат\w*|фрагмент\w*|отрывк\w*|доказательств\w*|ссылк\w*|проверк\w*|ответ\w*)\b.*"#,
            #"(?:обґрунтуй|обґрунтуйте|підтверди|підтвердіть|процитуй|процитуйте|наведи|наведіть)(?: \S+){0,4}? (?:цитат\w*|фрагмент\w*|уривк\w*|доказ\w*|посилан\w*|перевірк\w*|відповід\w*)\b.*"#,
            #"(?:τεκμηρίωσε|τεκμηριώστε|αιτιολόγησε|αιτιολογήστε|παράθεσε|παραθέστε|στήριξε|στηρίξτε)(?: \S+){0,4}? (?:αποσπάσματα|παραθέματα|στοιχεία|αναφορές|έλεγχο|απάντηση)\w*\b.*"#,
            #".*(?:根拠|引用|該当箇所|本文|原文).*(?:示し|示す|挙げ|添え|引用し|付け).*"#,
            #".*(?:근거|인용|해당 부분|원문).*(?:제시|들어|달아|붙여|인용).*"#,
            #".*(?:引用|给出|給出|附上|列出|提供|指出|標出|俾).*(?:原文|依据|依據|证据|證據|出处|出處|根据|根據|来源|來源).*"#,
        ]
        return "^" + leadPattern + "(?:" + supports.joined(separator: "|") + ")$"
    }()

    private static let verifyPattern: String = {
        let lead = leadPattern
        let trail = #"(?:\s+(?:bitte|nochmal|noch einmal|mal|denn|eigentlich|wirklich|so|alle|alles|auch|genau|jetzt|please|again|really|exactly|now|s'il te plaît|s'il vous plaît|stp|svp|por favor|per favore|пожалуйста|будь ласка|παρακαλώ))*"#
        let asks = [
            // German
            #"stimm(?:t|en|t's|ts)(?:\s+(?:das|dies|es|alles|denn|diese[snrm]?|die|deine|jene|seine|ihre))?(?:\s+(?:angaben?|aussagen?|daten|fakten|zahlen|infos?|informationen|antworten?|details|punkte|werte|jahreszahlen|zusammenfassung|berechnung(?:en)?))?"#,
            #"(?:ist|sind|war|waren)(?:\s+(?:das|dies|es|alles|sie|er|diese[snrm]?|die|deine|jene|seine|ihre))?(?:\s+(?:letzte|vorherige))?(?:\s+(?:angaben?|aussagen?|daten|fakten|zahlen|infos?|informationen|antworten?|details|zusammenfassung|berechnung(?:en)?))?(?:\s+(?:so|auch|wirklich|alles|alle|denn|tatsächlich|überhaupt|wohl|komplett|vollständig))*(?:\s+(?:vollständig|komplett|richtig|korrekt|fehlerfrei)\s+(?:und|sowie))?\s+(?:richtig|korrekt|wahr|zutreffend|stimmig|fehlerfrei|in ordnung|ok|okay|zuverlässig|akkurat|genau|vollständig|komplett)"#,
            #"(?:das|alles|dies)(?:\s+(?:so|auch))?\s+(?:richtig|korrekt|wahr|stimmig)"#,
            // "Prüfe ausschließlich deine letzte Antwort anhand des
            // Originaldokuments."
            #"(?:überprüfe|überprüf|prüfe|prüf|kontrolliere|kontrollier|checke|check|verifiziere|vergleiche|vergleich|überdenke|überprüfen sie|prüfen sie|kontrollieren sie)(?:\s+(?:bitte|nochmal|noch einmal|mal|nochmals|ausschließlich|ausschliesslich|nur|lediglich|genau|sorgfältig|gründlich|kritisch|einzeln))*(?:\s+(?:das|dies|es|alles|sie|deine|die|diese|deine letzte|die letzte|ihre|ihre letzte|deine vorherige|die vorherige))?(?:\s+(?:antwort|angaben|aussagen|daten|fakten|zahlen|infos|informationen|zusammenfassung|details|berechnung))?(?:\s+(?:bitte|nochmal|noch einmal|mal|nochmals|einzeln|genau|sorgfältig|gründlich|kritisch|ausschließlich|ausschliesslich|nur|lediglich))*(?:\s+(?:anhand|mit|gegen|am|im|laut|mithilfe|nach)\s+(?:(?:des|dem|den|meinem|meines|meiner|der)\s+)?(?:(?:original|ursprünglichen|hochgeladenen|angehängten)\s*)?(?:dokuments?|lebenslaufs?|cv|textes|text|pdf|datei|quelle|vorlage|originals?))?"#,
            // "Nenne konkrete Fehler.", "Nenne falsche Angaben, Fehler und
            // die jeweilige Antwortnummer."
            #"(?:nenne|nenn|liste|zeige|zeig|markiere|benenne|finde)(?:\s+(?:mir|bitte|alle|die|mögliche|möglichen|konkrete|konkreten|eventuelle|eventuellen|etwaige|etwaigen|einzelne|jeweils))*\s+(?:fehler|falsche angaben|falschen angaben|unstimmigkeiten|widersprüche|abweichungen)(?:\s+(?:und|sowie|mit|samt|der|die|den|jeweilige|jeweiligen|antwortnummer|antwortnummern|nummer|nummern|antwort|fehler|falsche|angaben|konkrete|dazu|auf))*"#,
            #"(?:kannst|könntest) du (?:das|dies|es|deine antwort|die angaben|alles)(?:\s+(?:bitte|nochmal|noch einmal|mal))* (?:überprüfen|prüfen|kontrollieren|checken|verifizieren)"#,
            #"bist du (?:dir )?(?:da )?(?:ganz )?sicher"#,
            #"(?:richtig|korrekt|wirklich|echt|sicher)"#,
            // English
            #"(?:are|were|is|was)(?:\s+(?:these|those|the|all|all the|all of the|all these|all those|your|this|that|it|they|everything|all of (?:this|that|these)))?(?:\s+(?:last|previous))?(?:\s+(?:details|facts|statements|answers?|figures|numbers|dates|data|claims|points|info|information|summary|response|calculations?))?(?:\s+(?:all|really|actually|entirely|completely|100%))*(?:\s+(?:complete|correct|accurate|right)\s+and)?\s+(?:correct|right|accurate|true|valid|ok|okay|complete)"#,
            #"(?:please\s+)?(?:check|verify|double[- ]?check|recheck|re-check|review|fact[- ]?check|cross[- ]?check|validate)(?:\s+(?:again|please|only|just|carefully))*(?:\s+(?:your|the|this|that|these|those|it|them|all|everything))?(?:\s+(?:last|previous))?(?:\s+(?:answer|response|details|facts|statements|summary|information|info|data|claims|output|dates|numbers|figures|calculations?))?(?:\s+(?:again|please|carefully|one by one|individually|only|just|exclusively|solely))*(?:\s+(?:against|with|using|in)\s+(?:the|my)\s+(?:original\s+|uploaded\s+|attached\s+)?(?:document|cv|resume|résumé|file|pdf|text|source))?"#,
            // "Name specific errors.", "Name wrong statements, errors and
            // the answer number for each."
            #"(?:name|list|point out|show|identify|mark|give)(?:\s+(?:me|any|all|the|specific|concrete|possible|individual))*\s+(?:errors?|mistakes?|wrong statements?|incorrect (?:statements?|details|claims)|false (?:statements?|details|claims)|inaccuracies|discrepancies)(?:\s+(?:and|the|answer|number|numbers|for|each|of|errors?|mistakes?|wrong|statements?|with|their|respective|its|one|you|made|found))*"#,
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
            #"(?:vérifie|vérifiez|contrôle|contrôlez|revérifie|revérifiez|relis|relisez)(?:\s+(?:encore|bien))*(?:\s+(?:ta|votre|la|cette|ces|tes|vos|les|ça|cela|le|tout))?(?:\s+dernière)?(?:\s+(?:réponse|informations|données|affirmations|résumé|indications|détails|dates))?(?:\s+(?:précédente|précédentes|d'avant))?(?:\s+(?:avec|dans|d'après|selon)\s+(?:le|mon)\s+(?:document|cv|fichier|texte|pdf))?"#,
            #"(?:peux-tu|pouvez-vous) (?:vérifier|contrôler|revérifier) (?:ça|cela|ta réponse|votre réponse|ces informations|tout)"#,
            // Spanish
            #"(?:es|está|son|están)(?:\s+(?:eso|esto|todo|todo eso|todo esto|estos datos|esos datos|los datos|la respuesta|tu respuesta|estas afirmaciones|estos detalles|la información|esta información))?(?:\s+(?:bien|realmente|del todo))*\s+(?:correcto|correcta|correctos|correctas|cierto|cierta|ciertos|ciertas|bien|verdad|exacto|exacta|exactos|exactas)"#,
            #"(?:eso|esto|todo|todo eso|todo esto) (?:es|está) (?:bien |realmente )?(?:correcto|cierto|bien|verdad|exacto)"#,
            #"(?:estos|esos|los) (?:datos|detalles|hechos) (?:son|están) (?:correctos|bien|ciertos|exactos)"#,
            #"(?:esta|esa|la|tu) (?:información|respuesta) (?:es|está) (?:correcta|bien|cierta|exacta)"#,
            #"(?:estás|está usted|estas) segur[oa]"#,
            #"(?:de verdad|en serio|verdad|correcto|cierto)"#,
            #"(?:revisa|comprueba|verifica|revise|compruebe|verifique|chequea|repasa)(?:\s+(?:otra vez|de nuevo))*(?:\s+(?:tu|su|la|esta|estos|esos|los|eso|esto|las|todo))?(?:\s+última)?(?:\s+(?:respuesta|datos|detalles|resumen|información|afirmaciones|fechas))?(?:\s+(?:anterior|anteriores))?(?:\s+(?:con|según)\s+(?:el|mi)\s+(?:documento|cv|currículum|currículo|archivo|texto|pdf))?"#,
            #"(?:puedes|podrías|puede) (?:revisar|comprobar|verificar) (?:eso|esto|tu respuesta|los datos|todo)"#,
            // Italian
            #"(?:è|e)(?:\s+tutto)?\s+(?:giusto|corretto|vero|esatto)"#,
            #"(?:questo|ciò|tutto|tutto questo) è (?:davvero )?(?:giusto|corretto|vero|esatto)"#,
            #"(?:questi|i|tali) (?:dati|dettagli|fatti) sono (?:davvero )?(?:corretti|giusti|esatti|veri)"#,
            #"(?:queste|le) (?:informazioni|affermazioni|date) sono (?:davvero )?(?:corrette|giuste|esatte|vere)"#,
            #"(?:la tua|la) risposta è (?:corretta|giusta|esatta)"#,
            #"sei (?:sicuro|sicura)|davvero|tutto (?:giusto|corretto|vero|esatto)|giusto|corretto"#,
            #"(?:controlla|verifica|ricontrolla|rivedi)(?:\s+(?:di nuovo|ancora))*(?:\s+(?:la tua|la|questa|i|questi|le|queste|tutto|i tuoi))?(?:\s+ultima)?(?:\s+(?:risposta|dati|informazioni|dettagli|riassunto|affermazioni|date))?(?:\s+(?:precedente|precedenti))?(?:\s+(?:con|nel|col)\s+(?:il\s+|mio\s+)?(?:documento|cv|curriculum|file|testo|pdf))?"#,
            #"(?:puoi|potresti) (?:controllare|verificare|ricontrollare) (?:questo|la tua risposta|i dati|tutto)"#,
            // Portuguese
            #"(?:isso|isto|tudo|tudo isso) (?:está|é) (?:mesmo\s+)?(?:certo|correto|verdade|exato)"#,
            #"(?:está|é)(?:\s+mesmo)?\s+(?:certo|correto|verdade|exato)"#,
            #"(?:esses|estes|os) (?:dados|detalhes|fatos) (?:estão|são) (?:corretos|certos|exatos)"#,
            #"(?:essas|estas|as) (?:informações|afirmações|datas) (?:estão|são) (?:corretas|certas|exatas)"#,
            #"(?:sua|a) resposta (?:está|é) (?:correta|certa)"#,
            #"(?:você )?tem certeza|(?:é )?sério|verdade|correto|certo"#,
            #"(?:verifique|confira|cheque|verifica|confere|revise|revisa|checa)(?:\s+(?:de novo|novamente))*(?:\s+(?:sua|a|essa|esta|os|esses|estes|as|isso|tudo))?(?:\s+última)?(?:\s+(?:resposta|dados|informações|resumo|detalhes|afirmações|datas))?(?:\s+(?:anterior|anteriores))?(?:\s+(?:com|no)\s+(?:o\s+|meu\s+)?(?:documento|currículo|cv|arquivo|texto|pdf))?"#,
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
            #"(?:这|这个|這|這個|这些|這些|这些信息|這些資訊|這些資料|这些内容|這些內容|你的回答|你的答案|全部)?(?:都)?(?:是)?(?:真的)?(?:对|對|正确|正確|准确|準確|真的)(?:的)?(?:吗|嗎|么|麼)?"#,
            #"对不对|對不對|是真的吗|是真的嗎|确定吗|確定嗎|你确定吗|你確定嗎|你确定|你確定"#,
            #"(?:请|請)?(?:再)?(?:检查|核对|核实|檢查|核對|核實|查核|验证|驗證|确认|確認)(?:一下)?(?:你的)?(?:回答|答案|信息|資料|資訊|内容|內容)?"#,
            // Cantonese
            #"(?:呢啲|呢個|你啲|啲)?(?:資料|答案|內容)?(?:係咪)?(?:真係)?(?:啱|正確|準確)(?:唔啱|嘅)?(?:呀|嗎|㗎|架|啊)?"#,
            #"係咪真㗎|真係㗎|你肯定|你肯定嗎|係咪真"#,
            #"(?:幫我)?(?:再)?(?:檢查|核對)(?:下|一下)?(?:你嘅)?(?:答案|回答|資料)?"#,
            // The mistakes asked for in the other languages: "Cite les
            // erreurs", "Indica los errores", "Назови ошибки".
            #"(?:cite|citez|indique|indiquez|nomme|nommez|liste|listez|signale|signalez|relève|relevez)(?:\s+(?:les|des|toutes|tous|précisément|concrètement))*\s+(?:erreurs?|fautes?|inexactitudes?|affirmations fausses|informations fausses)(?:\s+(?:et|le|la|les|numéro|numéros|de|réponse|chaque|concrètes|précises))*"#,
            #"(?:nombra|indica|enumera|señala|menciona|lista)(?:\s+(?:los|las|todos|todas|concretamente))*\s+(?:errores?|fallos?|datos falsos|afirmaciones falsas|inexactitudes)(?:\s+(?:y|el|la|los|las|número|números|de|respuesta|cada|concretos))*"#,
            #"(?:indica|elenca|segnala|nomina|cita)(?:\s+(?:gli|le|tutti|tutte|concretamente))*\s+(?:errori|errore|sbagli|affermazioni errate|dati errati|inesattezze)(?:\s+(?:e|il|la|i|le|numero|numeri|di|della|risposta|ogni|concreti))*"#,
            #"(?:aponte|indique|liste|cite|mencione|aponta|indica|lista)(?:\s+(?:os|as|todos|todas|concretamente))*\s+(?:erros?|falhas?|dados errados|afirmações erradas|imprecisões)(?:\s+(?:e|o|a|os|as|número|números|de|da|resposta|cada|concretos))*"#,
            #"(?:назови|назовите|укажи|укажите|перечисли|перечислите|покажи|покажите)(?:\s+(?:все|конкретные|возможные))*\s+(?:ошибки|ошибку|неточности|неверные данные|неверные утверждения)(?:\s+(?:и|номер|номера|ответа|ответов|каждого|каждой|конкретные))*"#,
            #"(?:назви|назвіть|вкажи|вкажіть|перелічи|перелічіть|покажи|покажіть)(?:\s+(?:всі|усі|конкретні|можливі))*\s+(?:помилки|помилку|неточності|невірні дані|неправильні твердження)(?:\s+(?:і|та|номер|номери|відповіді|відповідей|кожної|конкретні))*"#,
            #"(?:ανέφερε|αναφέρετε|επισήμανε|επισημάνετε|δείξε|δείξτε|απαρίθμησε)(?:\s+(?:τα|τις|όλα|όλες|συγκεκριμένα|συγκεκριμένες))*\s+(?:λάθη|λάθος|ανακρίβειες|σφάλματα)(?:\s+(?:και|τον|τους|αριθμό|αριθμούς|της|των|απάντησης|απαντήσεων|κάθε))*"#,
            #"(?:具体的に)?(?:間違い|誤り|エラー)(?:を|は)?(?:具体的に)?(?:挙げて|教えて|指摘して|示して|列挙して)(?:ください|下さい)?"#,
            #"(?:구체적으로\s*)?(?:틀린 (?:점|부분|내용)|오류|잘못된 (?:점|부분|내용))(?:을|를)?\s*(?:구체적으로\s*)?(?:알려|말해|지적해|나열해)\s*(?:줘|주세요|줄래요?)?"#,
            #"(?:请)?(?:具体)?(?:指出|列出|说出)(?:具体的)?(?:错误|错处|不正确的地方)"#,
            #"(?:請|幫我)?(?:具體)?(?:指出|列出|講出)(?:具體嘅)?(?:錯誤|錯處|唔啱嘅地方)"#,
            // Taiwan's Mandarin in Traditional characters.
            #"(?:請|幫我)?(?:具體)?(?:指出|列出|說出)(?:具體的)?(?:錯誤|錯處|不正確的地方|錯的地方|哪裡錯了)"#,
            // "Welche Aussagen stimmen und welche widersprechen dem
            // Dokument?" after "Prüfe deine vorherige Antwort ..." was not
            // taken for a check, and the model answered it.
            #"welche (?:deiner |ihrer |der |dieser |davon |von deinen )?(?:aussagen|angaben|behauptungen|teile|punkte|details|informationen|sätze)(?: davon| darin| deiner antwort| der antwort| aus deiner antwort)? (?:stimmen|stimmt|sind (?:richtig|korrekt|falsch|zutreffend|belegt)|treffen zu|widersprechen|weichen ab)\b.*"#,
            #"which (?:of (?:your |the |these |its )?)?(?:statements|claims|details|points|parts|facts|sentences)(?: of (?:it|your answer|the answer|that answer))? (?:are (?:correct|right|true|accurate|wrong|false|incorrect|supported)|is (?:correct|right|wrong)|contradict|match|agree)\b.*"#,
            #"(?:quelles|lesquelles) (?:de tes |de vos |des )?(?:affirmations|informations|déclarations|indications|parties)(?: \S+){0,3}? (?:sont (?:correctes|justes|exactes|vraies|fausses|inexactes)|contredisent|correspondent)\b.*"#,
            #"(?:qué|cuáles|cuales) (?:de (?:tus |sus |las ))?(?:afirmaciones|datos|partes|informaciones|declaraciones)(?: \S+){0,3}? (?:son (?:correct\w*|ciert\w*|fals\w*|incorrect\w*|exact\w*)|contradicen|coinciden)\b.*"#,
            #"quali (?:delle tue |delle sue |delle )?(?:affermazioni|informazioni|parti|indicazioni)(?: \S+){0,3}? (?:sono (?:corrette|giuste|esatte|vere|sbagliate|errate|false)|contraddicono|corrispondono)\b.*"#,
            #"quais (?:das suas |das tuas |das )?(?:afirmações|informações|partes|declarações)(?: \S+){0,3}? (?:estão (?:corretas|certas|erradas)|são (?:corretas|verdadeiras|falsas)|contradizem|correspondem)\b.*"#,
            #"какие (?:из )?(?:утверждени\w*|сведени\w*|данн\w*|част\w*)(?: \S+){0,3}? (?:верн\w*|правильн\w*|неверн\w*|ошибочн\w*|противореч\w*|соответству\w*)\b.*"#,
            #"які (?:з )?(?:тверджен\w*|відомост\w*|дан\w*|частин\w*)(?: \S+){0,3}? (?:правильн\w*|вірн\w*|невірн\w*|хибн\w*|суперечать|відповідають)\b.*"#,
            #"ποιες (?:από τις )?(?:δηλώσεις|πληροφορίες|προτάσεις|αναφορές)(?: \S+){0,3}? (?:είναι (?:σωστές|λάθος|ακριβείς|λανθασμένες)|έρχονται σε αντίθεση|αντιφάσκουν|συμφωνούν)\b.*"#,
            #"(?:どの(?:記述|内容|部分|説明|主張)|どれ)(?:が|は).*(?:正し|間違|誤り|矛盾|合って).*"#,
            #"(?:어떤|어느)\s*(?:내용|진술|부분|주장|설명|정보).*(?:맞|틀|모순|어긋|일치).*"#,
            #"哪些(?:说法|說法|内容|內容|陈述|陳述|敘述|信息|資訊|資料|部分).*(?:正确|正確|对|對|错误|錯誤|矛盾|不符|一致).*"#,
            #"邊啲(?:講法|內容|資料|部分).*(?:啱|錯|矛盾|唔符|一致).*"#,
            // Every earlier answer: "Welche deiner bisherigen Antworten
            // waren möglicherweise falsch oder nicht vollständig durch das
            // Dokument belegt?" was not taken for a check, and the model
            // made up mistakes.
            #"welche (?:deiner|ihrer|von deinen|von ihren) (?:bisherigen |vorherigen |früheren |letzten |obigen |eigenen |gegebenen )?(?:antworten|aussagen|angaben)\b.*"#,
            #"(?:sind|waren|stimmen|stimmten) (?:alle |denn |wirklich )*(?:deine|ihre|die bisherigen|die vorherigen|die früheren|die obigen) (?:bisherigen |vorherigen |früheren |letzten |obigen )?(?:antworten|aussagen|angaben)\b.*"#,
            #"(?:überprüfe|überprüf|prüfe|prüf|kontrolliere|kontrollier|checke|vergleiche)(?: bitte| nochmal| noch einmal| mal)* (?:alle )?(?:deine|ihre|die bisherigen|die vorherigen|die früheren|die obigen) (?:bisherigen |vorherigen |früheren |letzten |obigen )?(?:antworten|aussagen|angaben)\b.*"#,
            #"(?:hast du|haben sie) (?:dich |sich )?(?:irgendwo |bisher |vielleicht |möglicherweise )*(?:geirrt|vertan|fehler gemacht|etwas falsch (?:gesagt|angegeben|gemacht))\b.*"#,
            #"wo (?:hast du|haben sie) (?:dich |sich )?(?:geirrt|vertan|fehler gemacht)\b.*"#,
            #"which (?:of )?(?:your (?:previous |earlier |past |prior |last |former )?|the (?:previous|earlier|past|prior|last|former) )(?:answers|responses|statements|replies)\b.*"#,
            #"(?:please )?(?:check|verify|review|double[- ]?check|recheck|re-check|fact[- ]?check|cross[- ]?check)(?: again| please)* (?:all )?(?:of )?(?:your (?:previous |earlier |past |prior |last |former )?|the (?:previous|earlier|past|prior|last|former) )(?:answers|responses|statements|replies)\b.*"#,
            #"(?:were|are) (?:all )?(?:of )?(?:your (?:previous |earlier |past |prior )?|the (?:previous|earlier|past|prior) )(?:answers|responses|statements|replies) (?:all )?(?:correct|right|accurate|true|supported|backed)\b.*"#,
            #"did you (?:make any mistakes|make a mistake|make any errors|get anything wrong)\b.*"#,
            #"(?:lesquelles|quelles) (?:de tes|de vos) (?:réponses|affirmations)(?: précédentes)?\b.*"#,
            #"(?:vérifie|vérifiez|contrôle|contrôlez|revérifie|revérifiez) (?:toutes )?(?:tes|vos) (?:réponses|affirmations)(?: précédentes)?\b.*"#,
            #"(?:cuáles|cuales|qué) de (?:tus|sus) respuestas(?: anteriores)?\b.*"#,
            #"(?:revisa|comprueba|verifica|revise|compruebe|verifique) (?:todas )?(?:tus|sus) respuestas(?: anteriores)?\b.*"#,
            #"quali (?:delle tue|delle sue|tra le tue) risposte(?: precedenti)?\b.*"#,
            #"(?:controlla|verifica|ricontrolla) (?:tutte )?le (?:tue|sue) risposte(?: precedenti)?\b.*"#,
            #"quais (?:das suas|de suas|das tuas) respostas(?: anteriores)?\b.*"#,
            #"(?:verifique|confira|revise|verifica|confere|revisa) (?:todas )?(?:as )?(?:suas|tuas) respostas(?: anteriores)?\b.*"#,
            #"какие из (?:твоих|ваших|предыдущих)(?: предыдущих)? ответов\b.*"#,
            #"(?:проверь|проверьте|перепроверь|перепроверьте) (?:все )?(?:свои|твои|ваши) (?:предыдущие )?ответы\b.*"#,
            #"які з (?:твоїх|ваших|попередніх)(?: попередніх)? відповідей\b.*"#,
            #"(?:перевір|перевірте) (?:усі |всі )?(?:свої|твої|ваші) (?:попередні )?відповіді\b.*"#,
            #"ποιες από τις (?:προηγούμενες )?απαντήσεις σου\b.*"#,
            #"(?:έλεγξε|ελέγξτε) (?:όλες )?τις (?:προηγούμενες )?απαντήσεις σου\b.*"#,
            #"(?:これまでの|今までの|前の|あなたの)(?:回答|答え).*(?:間違|誤り|正しくな|根拠|確認|チェック|見直|検証).*"#,
            #"(?:지금까지의|이전|앞선|네|당신의)\s*(?:답변|대답).*(?:틀|잘못|확인|검토|근거|검증).*"#,
            #"(?:你)?(?:之前|以前|前面|此前|先前)(?:的|给出的)?(?:回答|答案).*(?:错|不对|核对|检查|依据|根据|有误).*"#,
            #"(?:你)?(?:之前|頭先|前面)(?:嘅|俾嘅)?(?:回答|答案).*(?:錯|唔啱|檢查|核對|根據).*"#,
            // Taiwan's Mandarin in Traditional characters.
            #"(?:你)?(?:之前|以前|前面|先前|剛才|剛剛)(?:的|給的|給出的)?(?:回答|答案).*(?:錯|不對|核對|檢查|查核|依據|根據|有誤).*"#,
        ]
        return "^" + lead + "(?:" + asks.joined(separator: "|") + ")" + trail + "$"
    }()
}
