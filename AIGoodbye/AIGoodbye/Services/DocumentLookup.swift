//
//  DocumentLookup.swift
//  AIGoodbye
//
//  "Wann war ich in den U.S.A.?", "Was habe ich 1993 gemacht?": answered
//  with the document's own lines.
//
//  With a CV in the chat, the smallest model answered "In welchem Jahr war
//  ich in den U.S.A.?" with a year the CV gives nothing for, then "Von
//  wann bis wann?" with a period two years before the schools the CV
//  lists there; asked what the person did in next year and in the year of
//  birth, it gave the same answer twice, about schools abroad and an
//  internship. Which entries name a place, and which entries' periods
//  cover a year, is something the app can read off the document. Those
//  questions get the entries as the document writes them, with their
//  periods and sections, and nothing else.
//

import Foundation

nonisolated enum DocumentLookup {

    /// An entry of the document: a line with a period, and the lines that
    /// continue it; or a line without one.
    struct Entry: Equatable {
        let lines: [Int]
        /// The entry's words, without its period.
        let text: String
        /// The period as the document writes it.
        let period: String?
        let years: ClosedRange<Int>?
        let heading: String?
        /// The line of that heading: a question can name the section
        /// itself ("Wo und wann habe ich mein Praktikum absolviert?").
        var headingLine: Int? = nil
    }

    /// How many entries one answer lists.
    static let maximumEntries = 8

    /// The app's answer to a question about when, where or what, from the
    /// document's entries; nil when the question is not one of those, or
    /// the document has nothing to look up for it.
    ///
    /// - Parameters:
    ///   - previousQuestions: the user's earlier messages, the latest first,
    ///     for "Von wann bis wann?" and "Was habe ich da gemacht?".
    ///   - previousAnswer: the answer just before.
    static func answer(for question: String, source: String, previousQuestions: [String] = [],
                       previousAnswer: String? = nil, language: AppLanguage,
                       today: Date = Date(), timeZone: TimeZone = .current) -> String? {
        let asked = DocumentAnswers.withoutAttachmentLabel(question)
        guard asked.count <= 400 else { return nil }
        let lower = asked.lowercased()
        let intent = lower.range(of: whenPattern, options: .regularExpression) != nil
            || lower.range(of: wherePattern, options: .regularExpression) != nil
            || lower.range(of: whatPattern, options: .regularExpression) != nil
        guard intent, lower.range(of: geographyPattern, options: .regularExpression) == nil else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let currentYear = calendar.component(.year, from: today)
        let lines = source.components(separatedBy: "\n")
        let entries = entries(in: source, currentYear: currentYear)
        guard !entries.isEmpty else { return nil }
        let phrases = DocumentAnswers.Phrases.for(language)

        let subject = subjects(in: asked, lines: lines)
        let years = DocumentAnswers.years(in: asked)
        let personal = lower.range(of: personalPattern, options: .regularExpression) != nil

        if let years {
            guard personal || subject != nil else { return nil }
            return yearAnswer(years, subject: subject, entries: entries, source: source, currentYear: currentYear,
                              phrases: phrases, language: language, timeZone: timeZone)
        }
        if let subject {
            return subjectAnswer(subject, entries: entries, phrases: phrases, short: shortForm(asked))
        }
        // "Von wann bis wann?", "Und wo noch?", "Was habe ich da gemacht?":
        // what the conversation was just about.
        guard isFollowUp(asked) else { return nil }
        for earlier in previousQuestions {
            if let before = DocumentLookup.subjects(in: DocumentAnswers.withoutAttachmentLabel(earlier), lines: lines) {
                return subjectAnswer(before, entries: entries, phrases: phrases, short: shortForm(asked))
            }
        }
        guard DocumentAnswers.refersBack(asked) else { return nil }
        for earlier in [previousQuestions.first, previousAnswer].compactMap({ $0 }) {
            if let years = DocumentAnswers.years(in: earlier) {
                return yearAnswer(years, subject: nil, entries: entries, source: source, currentYear: currentYear,
                                  phrases: phrases, language: language, timeZone: timeZone)
            }
        }
        return nil
    }

    /// The years of the entries that `question` names, from the first to
    /// the last; nil when it names none with a period.
    static func years(named question: String, source: String, currentYear: Int) -> ClosedRange<Int>? {
        guard let subject = subject(in: DocumentAnswers.withoutAttachmentLabel(question),
                                    lines: source.components(separatedBy: "\n")) else { return nil }
        let ranges = named(by: subject.lines, in: entries(in: source, currentYear: currentYear))
            .compactMap(\.years)
        guard let low = ranges.map(\.lowerBound).min(), let high = ranges.map(\.upperBound).max() else { return nil }
        return low...high
    }

    /// The entries on `lines`, and every entry under a heading on them.
    /// "Wo und wann habe ich mein Praktikum absolviert?" named only the
    /// heading "Praktikum", and entries never include their heading's
    /// line, so the app had no entry and the model answered with the
    /// period alone.
    static func named(by lines: Set<Int>, in entries: [Entry]) -> [Entry] {
        entries.filter { entry in
            !lines.isDisjoint(with: entry.lines) || entry.headingLine.map(lines.contains) == true
        }
    }

    // MARK: - "Was steht im Dokument über ...?"

    /// "Was steht in diesem Dokument über AiGoodbye?", "What does the
    /// document say about X?" and the same in the other app languages: the
    /// entries with X in them, or that the document says nothing about X.
    /// Asked that about a chef's CV whose last line names the app ("Fiktives
    /// Testdokument für AiGoodbye", then that its names are made up), the
    /// model said the document says nothing about it. Nil when the question
    /// is not one of these, or X is not found and is no name (a German
    /// noun such as "Ausbildung" may be in the document in other words).
    static func aboutAnswer(for question: String, source: String, language: AppLanguage, currentYear: Int) -> String? {
        let asked = DocumentAnswers.withoutAttachmentLabel(question).trimmingCharacters(in: .whitespacesAndNewlines)
        guard asked.count <= 300, let wanted = aboutSubject(in: asked) else { return nil }
        let lines = source.components(separatedBy: "\n")
        let phrases = DocumentAnswers.Phrases.for(language)
        let normalized = " " + DocumentFacts.normalizedForMatch(wanted) + " "
        var found: (phrase: String, lines: Set<Int>)?
        if normalized.count > 3 {
            let hits = Set(lines.indices.filter { (" " + DocumentFacts.normalizedForMatch(lines[$0]) + " ").contains(normalized) })
            if !hits.isEmpty { found = (wanted, hits) }
        }
        if found == nil { found = subjects(in: wanted, lines: lines) }
        if let found, let answer = subjectAnswer(found, entries: entries(in: source, currentYear: currentYear), phrases: phrases) {
            return answer
        }
        guard looksLikeName(wanted, language: language) else { return nil }
        return phrases.nothingAbout.replacingOccurrences(of: "{subject}", with: wanted) + "\n\n" + phrases.fromDocument
    }

    /// X of "Was steht im Dokument über X?", without quotes and articles.
    static func aboutSubject(in question: String) -> String? {
        let bare = question.trimmingCharacters(in: CharacterSet(charactersIn: " ?？!！.。¿¡\u{037E};"))
        let ns = bare as NSString
        for pattern in aboutPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: bare, range: NSRange(location: 0, length: ns.length)) else { continue }
            let range = match.range(withName: "x")
            guard range.location != NSNotFound else { continue }
            let quotes = CharacterSet(charactersIn: "\"„“”‚‘’'«»「」『』‹› ")
            var subject = ns.substring(with: range).trimmingCharacters(in: quotes)
            subject = subject.replacingOccurrences(of: aboutLeadingWords, with: "", options: [.regularExpression, .caseInsensitive])
            subject = subject.replacingOccurrences(of: aboutTrailingWords, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: quotes)
            guard (2...60).contains(subject.count), subject.split(separator: " ").count <= 6 else { continue }
            return subject
        }
        return nil
    }

    /// A name rather than a word: "AiGoodbye", "Igel-the-Lotti-Rocker",
    /// "Max Mustermann", a place the app knows; in German, where every
    /// noun starts with a capital, not a single plain word.
    static func looksLikeName(_ text: String, language: AppLanguage) -> Bool {
        guard let first = text.first, first.isUppercase || first.isNumber else { return false }
        if text.contains("-") || text.contains(where: \.isNumber) || text.dropFirst().contains(where: \.isUppercase) {
            return true
        }
        if NameCheck.place(named: text) != nil { return true }
        return language != .german
    }

    private static let aboutPatterns: [String] = {
        let documentDE = #"(?:dokument|lebenslauf|pdf|text|datei|akte|unterlagen|cv)\w*"#
        let documentEN = #"(?:document|cv|resume|résumé|pdf|file|text)"#
        return [
            #"^(?:und\s+)?was\s+(?:steht|stehen|findet sich|gibt es|sagt|erfahre ich|erfährt man)\s+(?:\S+\s+){0,3}?"# + documentDE
                + #"\s+(?:(?:denn|eigentlich|alles|genau|so)\s+)*(?:über|zu|von|bezüglich|zum|zur)\s+(?<x>.+)$"#,
            #"^(?:und\s+)?was\s+(?:steht|stehen|findet sich)\s+(?:über|zu|von)\s+(?<x>.+?)\s+(?:im|in(?:\s+\S+){0,2}?)\s+"#
                + documentDE + "$",
            #"^(?:and\s+)?what(?:'s|’s| is)\s+(?:written|said)\s+about\s+(?<x>.+?)\s+in\s+(?:\S+\s+){0,2}?"# + documentEN + "$",
            #"^(?:and\s+)?what\s+(?:does|do|did)\s+(?:\S+\s+){0,2}?"# + documentEN
                + #"\s+(?:say|state|mention|tell(?: me)?|contain|have)\s+(?:about|on|regarding|concerning)\s+(?<x>.+)$"#,
            #"^(?:and\s+)?what(?:'s|’s| is| does it say)\s+(?:written\s+)?in\s+(?:\S+\s+){0,2}?"# + documentEN
                + #"\s+(?:about|on|regarding)\s+(?<x>.+)$"#,
            #"^(?:qu'est-ce que|que)\s+(?:dit\s+)?(?:le|mon|ce)\s+(?:document|cv|pdf|fichier|texte)\s+(?:dit\s+)?(?:sur|de|à propos de|au sujet de)\s+(?<x>.+)$"#,
            #"^qu'y a-t-il\s+dans\s+(?:le|mon|ce)\s+(?:document|cv|pdf|fichier)\s+(?:sur|à propos de)\s+(?<x>.+)$"#,
            #"^qué\s+(?:dice|pone|hay)\s+(?:en\s+)?(?:el|mi|este)\s+(?:documento|currículum|cv|pdf|archivo|texto)\s+(?:sobre|de|acerca de|respecto a)\s+(?<x>.+)$"#,
            #"^cosa\s+(?:dice|c'è|c'e|riporta)\s+(?:nel|il|questo|nel mio|il mio|in questo)\s+(?:documento|cv|curriculum|pdf|file|testo)\s+(?:su|di|riguardo a|a proposito di)\s+(?<x>.+)$"#,
            #"^o que\s+(?:diz|há|tem)\s+(?:no|o|neste|este|no meu|o meu)\s+(?:documento|currículo|cv|pdf|arquivo|texto)\s+(?:sobre|de|a respeito de)\s+(?<x>.+)$"#,
            #"^что\s+(?:сказано|написано|говорится|есть)\s+(?:в\s+)?(?:этом\s+|моём\s+|моем\s+)?(?:документе|резюме|pdf|файле|тексте)\s+(?:о|об|про)\s+(?<x>.+)$"#,
            #"^що\s+(?:сказано|написано|йдеться|є)\s+(?:в|у)\s+(?:цьому\s+|моєму\s+)?(?:документі|резюме|pdf|файлі|тексті)\s+(?:про|щодо)\s+(?<x>.+)$"#,
            #"^τι\s+(?:λέει|γράφει|αναφέρει)\s+(?:το\s+)?(?:έγγραφο|βιογραφικό|pdf|αρχείο|κείμενο)\s+(?:για|σχετικά με)\s+(?<x>.+)$"#,
            #"^(?:この|私の)?(?:文書|書類|履歴書|PDF|ファイル)(?:に|では|には)(?<x>.+?)(?:について|に関して)"#,
            #"^(?:이|내)?\s*(?:문서|이력서|PDF|파일)(?:에|에는|에서)\s*(?<x>.+?)(?:에 대해|에 관해)"#,
            #"^(?:这份|這份|这个|這個|我的)?(?:文档|文檔|文件|檔案|简历|簡歷|履歷|PDF)(?:里面|裡面|里|裡|中)?(?:关于|關於|有关|有關)(?<x>.+?)(?:写了|寫了|说了|說了|提到|有)"#,
            #"^(?:呢份|我份)?(?:文件|簡歷|PDF)(?:入面)?(?:關於|有關)(?<x>.+?)(?:寫咗|講咗|有)"#,
        ]
    }()

    private static let aboutLeadingWords =
        #"^(?:(?:den|die|das|dem|der|des|the|le|la|les|el|los|las|il|lo|gli|os|as|το|τη|την|τον|mein\w*|my|mon|ma|mes|mi|mis|meu|minha)\s+|l')+"#

    private static let aboutTrailingWords =
        #"(?:\s+(?:drin|darin|geschrieben|genau|eigentlich|denn|so|überhaupt|at all|exactly))+$"#

    // MARK: - Answers

    private static func subjectAnswer(_ subject: (phrase: String, lines: Set<Int>), entries: [Entry],
                                      phrases: DocumentAnswers.Phrases, short: ShortForm? = nil) -> String? {
        let matching = named(by: subject.lines, in: entries)
        guard !matching.isEmpty else { return nil }
        let header = phrases.aboutSubject.replacingOccurrences(of: "{subject}", with: subject.phrase)
        var lead = ""
        if let short, let first = shortAnswer(short, subject: subject.phrase, entries: matching, phrases: phrases) {
            lead = first + "\n\n"
        }
        return lead + header + "\n" + bullets(matching, phrases: phrases) + "\n\n" + phrases.fromDocument
    }

    // MARK: - "Nenne nur ..."

    /// What a question asks to be given alone: "Nenne nur den Stadtnamen",
    /// "Nenne mir nur die Jahreszahl". The entries still follow, so that
    /// the answer shows where it comes from; the bare answer goes first.
    enum ShortForm { case city, years }

    static func shortForm(_ question: String) -> ShortForm? {
        let lower = question.lowercased()
        guard lower.range(of: onlyPattern, options: .regularExpression) != nil else { return nil }
        if lower.range(of: #"\b(stadt\w*|ort\w*|city|cities|town|ville|ciudad|città|cidade|город\w*|міст\w*|πόλη)\b"#,
                       options: .regularExpression) != nil { return .city }
        if lower.range(of: #"\b(jahreszahl\w*|jahr|jahre|year|years|année|années|año|años|anno|anni|ano|anos|год\w*|рік|роки|έτος|χρονιά)\b"#,
                       options: .regularExpression) != nil { return .years }
        return nil
    }

    private static let onlyPattern =
        #"\b(nur|only|just|seulement|uniquement|solo|sólo|soltanto|apenas|somente|только|лише|тільки|μόνο)\b"#

    /// The bare answer: the place named just before the subject in the
    /// entries ("Halifax" from "..., Halifax, Kanada" for "In welcher
    /// Stadt in Kanada"), or the span of their years.
    private static func shortAnswer(_ form: ShortForm, subject: String, entries: [Entry],
                                    phrases: DocumentAnswers.Phrases) -> String? {
        switch form {
        case .city:
            var cities: [String] = []
            let escaped = NSRegularExpression.escapedPattern(for: subject.trimmingCharacters(in: CharacterSet(charactersIn: ". ")))
            let pattern = #"(\p{Lu}[\p{L}'.-]*(?: \p{Lu}[\p{L}'.-]*){0,2}),\s*(?i:"# + escaped + ")"
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            for entry in entries {
                let text = entry.text as NSString
                for match in regex.matches(in: entry.text, range: NSRange(location: 0, length: text.length)) {
                    let city = text.substring(with: match.range(at: 1))
                    // "Praktikum als Röstmeister - Harbour Beans, Halifax":
                    // only the last words before the comma.
                    guard city.first?.isUppercase == true, !cities.contains(city) else { continue }
                    cities.append(city)
                }
            }
            return cities.isEmpty ? nil : cities.joined(separator: ", ") + "."
        case .years:
            let ranges = entries.compactMap(\.years)
            guard let low = ranges.map(\.lowerBound).min(), let high = ranges.map(\.upperBound).max() else { return nil }
            return (low == high ? phrases.yearLabel(low) : phrases.yearLabel(low) + " - " + phrases.yearLabel(high)) + "."
        }
    }

    private static func yearAnswer(_ years: ClosedRange<Int>, subject: (phrase: String, lines: Set<Int>)?,
                                   entries: [Entry], source: String, currentYear: Int,
                                   phrases: DocumentAnswers.Phrases, language: AppLanguage,
                                   timeZone: TimeZone) -> String {
        var matching = entries.filter { $0.years?.overlaps(years) == true }
        if let subject {
            let named = Self.named(by: subject.lines, in: matching)
            if !named.isEmpty { matching = named }
        }
        let label = years.lowerBound == years.upperBound
            ? phrases.yearLabel(years.lowerBound)
            : phrases.yearLabel(years.lowerBound) + " - " + phrases.yearLabel(years.upperBound)
        guard matching.isEmpty else {
            return phrases.forYear.replacingOccurrences(of: "{year}", with: label) + "\n"
                + bullets(matching, phrases: phrases) + "\n\n" + phrases.fromDocument
        }
        var sentences = [phrases.nothingForYear.replacingOccurrences(of: "{year}", with: label)]
        if years.lowerBound > currentYear {
            sentences.append(phrases.future.replacingOccurrences(of: "{year}", with: label))
        } else if let birth = DocumentAnswers.birth(in: source, timeZone: timeZone) {
            if years.upperBound < birth.key.year {
                sentences.append(phrases.beforeBirth.replacingOccurrences(of: "{when}", with: label))
            } else if years.contains(birth.key.year) {
                sentences.append(phrases.birth.replacingOccurrences(
                    of: "{birth}", with: DocumentAnswers.longDate(birth.date, language: language, timeZone: timeZone)))
            }
        }
        return sentences.joined(separator: " ") + "\n\n" + phrases.fromDocument
    }

    private static func bullets(_ entries: [Entry], phrases: DocumentAnswers.Phrases) -> String {
        entries.prefix(maximumEntries).map { entry in
            var line = "• "
            if let period = entry.period {
                line += entry.text.isEmpty ? period : period + ": " + entry.text
            } else {
                line += entry.text
            }
            if let heading = entry.heading {
                line += " (" + phrases.under.replacingOccurrences(of: "{heading}", with: heading) + ")"
            }
            return line
        }.joined(separator: "\n")
    }

    // MARK: - Questions

    /// When: "Wann", "In welchem Jahr", "Von wann bis wann", "Wie lange".
    private static let whenPattern =
        #"\b(wann|in welchem jahr|in welchen jahren|welche[sn]? jahr\w*|jahreszahl\w*|wie lange|welche[nr]? zeitraum|when|what years?|which years?|how long|quand|en quelle année|en quelles années|combien de temps|cuándo|en qué años?|cuánto tiempo|quando|in che anno|in quali anni|per quanto tempo|em que anos?|por quanto tempo|когда|в каком году|в какие годы|как долго|коли|в якому році|в які роки|як довго|πότε|ποια χρονιά|ποιες χρονιές|για πόσο)\b"#

    /// Where: "Wo", "In welcher Stadt".
    private static let wherePattern =
        #"\b(wo|an welche[mn] ort\w*|in welche[rn] st[aä]dt\w*|in welche[mn] l[aä]nd\w*|where|in which (city|cities|country|countries)|où|dans quel(le)? (ville|pays)|dónde|en qué (ciudad|país)|dove|in quale (città|paese)|onde|em que (cidade|país)|где|в каком (городе|стране)|в какой стране|де|в якому місті|в якій країні|πού|σε ποια (πόλη|χώρα))\b"#

    /// What: "Was habe ich ... gemacht".
    private static let whatPattern =
        #"\bwelche (tätigkeit|arbeit|aufgabe|stelle|position)\w* (habe|hab|hatte|hat|übte)\b|\bals was (habe|hab|hatte|hat|war|arbeitete)\b|\bwelchen beruf\b|\bwhat (job|work|position|role) did (i|he|she)\b|\bwhat did (i|he|she) work as\b|\bwas (habe|hab|hatte|machte|tat|mache|war) (ich|er|sie)\b|\bwas (hat|machte|tat) (er|sie)\b|\bwhat did (i|he|she) do\b|\bwhat (was|were) (i|he|she) doing\b|\bwhat have i done\b|\bqu'(est-ce que j'ai|ai-je) fait\b|\bqué (hice|hizo)\b|\bcosa ho fatto\b|\bo que (eu )?fiz\b|\bчто я делал|\bчем я занимал|\bщо я робив|\bчим я займав|\bτι έκανα\b"#

    /// "Wo liegt Halifax?" asks about the world, not the document.
    private static let geographyPattern =
        #"\b(wo (liegt|liegen|befindet|befinden)|where (is|are)\b|where's|où (se trouve|se trouvent|est|sont)\b|dónde (está|están|queda)|dove (si trova|è|sono)\b|onde (fica|ficam|está|estão)|где (находится|находятся)|де (знаходиться|розташован))"#

    /// The person the document is about, or the one asking.
    private static let personalPattern =
        #"\b(ich|mich|mir|mein\w*|er|sie|ihm|ihr\w*|i|me|my|he|she|him|his|her|je|j|moi|mon|ma|mes|il|elle|yo|mi|mis|él|ella|io|mio|mia|miei|lui|lei|eu|meu|minha|ele|ela|я|меня|мне|мой|моя|он|она|мене|мені|мій|він|вона|εγώ|μου|αυτός|αυτή)\b"#

    /// A short question that only makes sense after the one before.
    static func isFollowUp(_ question: String) -> Bool {
        if DocumentAnswers.refersBack(question) { return true }
        let bare = question.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return bare.count <= 30 && bare.range(of: followUpPattern, options: .regularExpression) != nil
    }

    private static let followUpPattern =
        #"^(und|and|et|y|e|и|і|και)\b|^(von wann bis wann|seit wann|bis wann|wann genau|wann|wo genau|wo noch|wo sonst|wo|wie lange|in welchem jahr|welche jahre|when exactly|when|where exactly|where else|where|since when|how long|which years?|what years?|quand|où|cuándo|dónde|quando|dove|onde|когда|где|коли|де|πότε|πού)$"#

    // MARK: - What a question names

    /// The words of `question` that name something in the document, the
    /// longest such phrase, and the lines it is on.
    static func subject(in question: String, lines: [String]) -> (phrase: String, lines: Set<Int>)? {
        let tokens = DocumentFacts.wordTokens(in: question)
        guard !tokens.isEmpty else { return nil }
        let normalized = lines.map { " " + DocumentFacts.normalizedForMatch($0) + " " }
        for length in stride(from: min(5, tokens.count), through: 1, by: -1) {
            var best: (phrase: String, lines: Set<Int>)?
            for start in 0...(tokens.count - length) {
                let window = Array(tokens[start..<(start + length)])
                guard isSubject(window) else { continue }
                let phrase = " " + window.map(\.normalized).joined(separator: " ") + " "
                let hits = Set(normalized.indices.filter { normalized[$0].contains(phrase) })
                guard (1...12).contains(hits.count) else { continue }
                let original = String(question[window[0].range.lowerBound..<window[window.count - 1].range.upperBound])
                if best == nil || original.count > best!.phrase.count { best = (original, hits) }
            }
            if let best { return best }
        }
        return nil
    }

    /// Everything `question` names in the document, up to three things:
    /// "Von wann bis wann war ich an der Harbor Point Middle School und an
    /// der Pine Ridge Middle School?" got only the longer name's entry.
    /// The phrases are joined with " / " and their lines put together.
    static func subjects(in question: String, lines: [String]) -> (phrase: String, lines: Set<Int>)? {
        var rest = question
        var found: [(phrase: String, lines: Set<Int>)] = []
        while found.count < 3, let next = subject(in: rest, lines: lines) {
            found.append(next)
            guard let range = rest.range(of: next.phrase) else { break }
            // Blanked out, not removed, so the words around it stay apart.
            rest.replaceSubrange(range, with: String(repeating: " ", count: next.phrase.count))
        }
        guard let first = found.first else { return nil }
        // A second name whose lines the first already has ("Middle School"
        // after "Harbor Point Middle School") adds nothing.
        var phrases = [first.phrase]
        var lines = first.lines
        for other in found.dropFirst() where !other.lines.isSubset(of: lines) {
            phrases.append(other.phrase)
            lines.formUnion(other.lines)
        }
        return (phrases.joined(separator: " / "), lines)
    }

    private static func isSubject(_ window: [DocumentFacts.Token]) -> Bool {
        guard let first = window.first, let last = window.last,
              !stopWords.contains(first.normalized), !stopWords.contains(last.normalized),
              !window.contains(where: { $0.normalized.contains(where: \.isNumber) }) else { return false }
        let named = window.filter { token in
            !stopWords.contains(token.normalized) && token.original.first?.isUppercase == true
        }
        guard !named.isEmpty else { return false }
        return window.reduce(0) { $0 + $1.normalized.count } >= 3
    }

    /// Words of questions that name nothing in a document.
    private static let stopWords: Set<String> = [
        // German
        "ich", "du", "er", "sie", "es", "wir", "ihr", "mich", "mir", "mein", "meine", "meinem", "meinen", "meiner",
        "meines", "wo", "wann", "was", "wie", "welche", "welcher", "welches", "welchem", "welchen", "warum", "wer",
        "wem", "wen", "jahr", "jahre", "jahren", "jahres", "jahreszahl", "jahreszahlen", "zahl", "zahlen", "zeit",
        "zeitraum", "zeitpunkt", "monat", "monate", "monatsnamen", "tag", "datum", "alter", "lebenslauf",
        "dokument", "datei", "pdf", "text", "antwort", "antworte", "nenne", "nennen", "nenn", "sag", "sage", "gib",
        "bitte", "nur", "genau", "noch", "auch", "da", "dort", "damals", "dann", "hier", "und", "oder", "aber", "ort",
        "orte", "stadt", "städte", "land", "länder", "kontinent", "schule", "schulen", "arbeit", "beruf", "firma",
        "ausland", "aufenthalt", "aufgehalten", "gemacht", "gearbeitet", "gewohnt", "gelebt", "war", "bin", "habe",
        "hab", "hatte", "laut", "beziehe", "bezug", "im", "in", "den", "der", "die", "das", "von", "bis", "seit",
        "am", "an", "auf", "bei", "beim", "zu", "zum", "zur", "mit", "aus", "nach", "über", "unter", "für",
        "lebensjahr", "geburtstag", "geburtsdatum", "geburtsjahr",
        // English
        "i", "me", "my", "you", "he", "she", "him", "his", "her", "where", "when", "what", "which", "how", "why",
        "who", "year", "years", "time", "period", "month", "date", "age", "cv", "resume", "document", "file",
        "answer", "tell", "name", "please", "only", "exactly", "also", "there", "then", "and", "or", "city",
        "country", "place", "school", "work", "job", "did", "do", "was", "were", "have", "had", "the", "a", "an",
        "at", "to", "from", "of", "on", "for", "with",
        // Others
        "quand", "où", "je", "j", "mon", "ma", "mes", "année", "cuándo", "dónde", "yo", "mi", "año", "quando",
        "dove", "io", "anno", "onde", "eu", "ano", "когда", "где", "я", "год", "коли", "де", "рік", "πότε", "πού",
    ]

    // MARK: - The document's entries

    /// The entries of `source`, in order: each line with a period starts
    /// one (the period on its own line before the entry, or beside it, as
    /// `PDFText` puts it back); up to three lines after it without a
    /// period continue it; a heading or an empty line ends it.
    ///
    /// Where a section's entries are bullets, a line after the last bullet
    /// that has none and does not go on from the bullet before belongs to
    /// no section: a chef's CV ended its list of duties with "Fiktives
    /// Testdokument für AiGoodbye" and that all its names are made up, and
    /// asked for four tasks as a chef, the app listed that line as the
    /// fifth.
    static func entries(in source: String, currentYear: Int) -> [Entry] {
        let lines = source.components(separatedBy: "\n")
        var headingAt: [Int: DocumentFacts.Heading] = [:]
        for heading in DocumentFacts.headings(in: source) { headingAt[heading.line] = heading }
        // Whether a bullet or a heading comes anywhere after each line, and
        // whether a bullet comes before the next heading.
        var listGoesOn = [Bool](repeating: false, count: lines.count)
        var bulletAhead = [Bool](repeating: false, count: lines.count)
        var later = false
        var bulletSeen = false
        for index in lines.indices.reversed() {
            listGoesOn[index] = later
            bulletAhead[index] = bulletSeen
            if isBullet(lines[index]) || headingAt[index] != nil { later = true }
            if headingAt[index] != nil {
                bulletSeen = false
            } else if isBullet(lines[index]) {
                bulletSeen = true
            }
        }
        var result: [Entry] = []
        var section: DocumentFacts.Heading?
        // Whether the section's last entry started with a bullet.
        var bulleted = false
        var current: (lines: [Int], period: Period?)?

        func close() {
            guard let open = current else { return }
            current = nil
            var parts = open.lines.map { lines[$0].replacingOccurrences(of: "\t", with: " ") }
            if let period = open.period, let range = parts[0].range(of: period.text) {
                parts[0].removeSubrange(range)
            }
            let text = parts.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—|•·"))
            guard !text.isEmpty || open.period != nil else { return }
            let personal = section.map {
                $0.title.lowercased().range(of: DocumentFacts.personalWords, options: .regularExpression) != nil
            } ?? false
            result.append(Entry(lines: open.lines, text: text, period: personal ? nil : open.period?.text,
                                years: personal ? nil : open.period?.years, heading: section?.title,
                                headingLine: section?.line))
        }

        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("[Page ") || line.hasPrefix("[Section: ") {
                close()
                continue
            }
            if let heading = headingAt[index] {
                close()
                section = heading
                bulleted = false
                continue
            }
            // "Lindau, im Oktober 2026": where and when it was signed. What
            // follows belongs to no section above it.
            if isPlaceAndDate(line, DocumentFacts.dates(in: line)) {
                close()
                section = nil
                continue
            }
            let period = period(of: line, currentYear: currentYear)
            // Between two bullets, a line without one is the first one
            // wrapped ("anspruchsvoller" / "Gourmetgerichte"); after the
            // last bullet, a closing line (see above).
            if section != nil, bulleted, period == nil, !isBullet(line), var open = current {
                if bulletAhead[index], open.lines.count < 4 {
                    open.lines.append(index)
                    current = open
                    continue
                }
                if !listGoesOn[index], !continues(lines[open.lines.last!], line) {
                    close()
                    section = nil
                    bulleted = false
                    current = ([index], nil)
                    continue
                }
            }
            if let period {
                close()
                current = ([index], period)
                bulleted = isBullet(line)
            } else if var open = current, open.lines.count < 4, open.period != nil || continues(lines[open.lines.last!], line) {
                open.lines.append(index)
                current = open
            } else {
                close()
                current = ([index], nil)
                bulleted = isBullet(line)
            }
        }
        close()
        return result
    }

    /// A line of a list: "• Leitung der Küche", "- Einkauf".
    static func isBullet(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first else { return false }
        if "•◦▪‣●○■□►➢✓✔".contains(first) { return true }
        return ["- ", "* ", "\u{2013} "].contains { trimmed.hasPrefix($0) }
    }

    /// Whether `next` visibly goes on from `previous`: after a comma or a
    /// hyphen, or starting small or with a bracket.
    private static func continues(_ previous: String, _ next: String) -> Bool {
        let end = previous.trimmingCharacters(in: .whitespaces)
        let start = next.trimmingCharacters(in: .whitespaces)
        if end.hasSuffix(",") || end.hasSuffix("-") { return true }
        guard let first = start.first else { return false }
        return first.isLowercase || first == "("
    }

    struct Period {
        let text: String
        let years: ClosedRange<Int>
    }

    /// The period a line gives: its years and months ("1993 - 1994",
    /// "02/01 – 05/04", "seit 2015"), or its full dates when it has no
    /// others. Not a birth date, and not the place and date of a letter.
    static func period(of line: String, currentYear: Int) -> Period? {
        let found = DocumentFacts.dates(in: line)
        guard !found.isEmpty, !DocumentFacts.isAboutBirth(line), !isPlaceAndDate(line, found) else { return nil }
        let partial = found.filter { $0.key.day == nil }
        let used = partial.isEmpty ? found : partial
        guard let first = used.first, let last = used.last,
              let low = used.map(\.key.year).min(), var high = used.map(\.key.year).max() else { return nil }
        var end = last.range.upperBound
        let lower = line.lowercased()
        if low == high, lower.range(of: openPattern, options: .regularExpression) != nil {
            high = max(high, currentYear)
            // "2019 - heute": the period goes on to the word.
            let after = line[end...]
            if let word = after.range(of: #"^\s*[-–—]?\s*(heute|jetzt|dato|today|present|now|aujourd'hui|hoy|oggi|hoje|наст\w*|сьогодні|σήμερα)"#,
                                      options: [.regularExpression, .caseInsensitive]) {
                end = word.upperBound
            }
        }
        var start = first.range.lowerBound
        // "seit 2015": the word starts the period.
        let before = line[..<start]
        if let word = before.range(of: #"\b(seit|since|depuis|desde|dal|с|з|από)\s*$"#,
                                   options: [.regularExpression, .caseInsensitive]) {
            start = word.lowerBound
        }
        return Period(text: String(line[start..<end]).trimmingCharacters(in: .whitespaces), years: low...high)
    }

    /// "Lindau, im Oktober 2026", "Berlin, den 01.03.2026": a place, a
    /// comma, and one date with its month, ending the line.
    static func isPlaceAndDate(_ line: String,
                               _ found: [(range: Range<String.Index>, key: DocumentFacts.DateKey)]) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard found.count == 1, let date = found.first, date.key.month != nil,
              trimmed.range(of: #"^\p{L}[\p{L} .'-]{1,40},\s*((den|am|im|le|el|il|em|в)\s+)?"#,
                            options: .regularExpression) != nil else { return false }
        let after = line[date.range.upperBound...].trimmingCharacters(in: .whitespaces)
        guard after.isEmpty else { return false }
        let prefix = line[..<date.range.lowerBound]
        guard let comma = prefix.lastIndex(of: ",") else { return false }
        let between = prefix[prefix.index(after: comma)...].trimmingCharacters(in: .whitespaces).lowercased()
        return ["", "den", "am", "im", "le", "el", "il", "em", "в"].contains(between)
    }

    /// Words that say a period runs until now.
    private static let openPattern =
        #"\b(seit|heute|jetzt|dato|aktuell|laufend|since|today|present|now|current|ongoing|depuis|aujourd'hui|desde|hoy|actualidad|dal|oggi|attuale|hoje|atual|наст|сьогодні|σήμερα|από)\b"#
}
