//
//  NameCheck.swift
//  AIGoodbye
//
//  "Ist Igel-the-Lotti-Rocker ein Ort oder ein Künstlername?": what the
//  app itself knows about a name.
//
//  With a chef's CV in the chat whose last line calls it a test document
//  and says "sämtliche Namen, Auszeichnungen und Zeiträume sind
//  erfunden.", the smallest model, asked whether the restaurant's name in
//  it was a place or the user's stage name, said it was a real place and a
//  real restaurant, and gave the CV's sections as its reason. Whether a
//  name is in the app's place table, whether it is in the user's word list
//  and where the document has it, the app can look up; whether it is the
//  user's stage name only the user knows. So the app lists those facts,
//  quotes the document's own line about its names being made up, and
//  calls nothing real that it cannot see.
//
//  Told "Igel-the-Lotti-Rocker ist mein Künstlername. Prüfe, was deine
//  Wortliste, dein Ortsverzeichnis und das Dokument dazu enthalten. Ist es
//  dadurch nachweislich ein realer Ort?", the app answered about the name
//  „es dadurch nachweislich“ and said it could not know whether that was
//  the user's stage name unless the user said so, which the user just
//  had. A subject that only points back ("es", "das", "it", with words
//  such as "dadurch" or "therefore" after it) is now the name the message
//  names, else the one the message before asked about; what the user says
//  a name is, is repeated as theirs; and asked whether it is provably a
//  real place, the answer says no first.
//

import Foundation

nonisolated enum NameCheck {

    /// How many places in the document one answer quotes.
    static let maximumOccurrences = 6

    /// The app's own answer to "Ist X ein Ort / ein Künstlername / echt?",
    /// "Is X a place or a name?" and the like in the 13 app languages; nil
    /// when the question is not one of these, when X is a known place and
    /// `Places` answers the question, or when nothing in the app or the
    /// document knows X and the question is not about the user's name.
    ///
    /// - Parameters:
    ///   - source: the chat's documents, nil or empty without one.
    ///   - knownNames: the user's word list.
    ///   - previousQuestions: the user's earlier messages, the latest
    ///     first: "Ist es ein realer Ort?" is about the name asked about
    ///     just before.
    static func answer(for question: String, source: String?, knownNames: [String],
                       language: AppLanguage, previousQuestions: [String] = []) -> String? {
        let asked = DocumentAnswers.withoutAttachmentLabel(question).trimmingCharacters(in: .whitespacesAndNewlines)
        let document = source.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        guard (4...300).contains(asked.count),
              let found = self.question(in: asked, previousQuestions: previousQuestions, source: document,
                                        knownNames: knownNames) else { return nil }
        let name = found.name
        let place = self.place(named: name)
        let typed = Places.folded(name)
        let listed = knownNames.contains { Places.folded($0.trimmingCharacters(in: .whitespacesAndNewlines)) == typed }
        let occurrences = document.map { self.occurrences(of: name, in: $0) } ?? []
        let stageLike = Places.stageNameRange(in: typed) == 0..<typed.count
        // Only whether a known place is one: `Places` says where it is.
        if place != nil, !listed, occurrences.isEmpty, !found.asksOwnName,
           Places.answer(for: asked, language: language, knownNames: knownNames) != nil { return nil }
        // "Ist Einstein eine Person?" is general knowledge, the model's.
        guard place != nil || listed || !occurrences.isEmpty || stageLike || found.asksOwnName else { return nil }

        let phrases = Phrases.for(language)
        func fill(_ template: String, _ values: [String: String]) -> String {
            values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }
        var facts: [String] = []
        if let place {
            facts.append(fill(phrases.place, ["name": name,
                                              "where": Places.finished(Places.whereStatement(place, language: language))]))
        } else {
            facts.append(fill(phrases.notPlace, ["name": name]))
        }
        if listed {
            facts.append(fill(phrases.listed, ["name": name]))
        } else if place == nil || found.asksOwnName {
            facts.append(fill(phrases.notListed, ["name": name]))
        }
        if let document {
            if occurrences.isEmpty { facts.append(fill(phrases.notInDocument, ["name": name])) }
            for occurrence in occurrences.prefix(maximumOccurrences) {
                facts.append(occurrence.heading.map { fill(phrases.inDocumentUnder, ["heading": $0, "text": occurrence.text]) }
                             ?? fill(phrases.inDocument, ["text": occurrence.text]))
            }
            if occurrences.count > maximumOccurrences {
                facts.append(fill(phrases.more, ["count": String(occurrences.count - maximumOccurrences)]))
            }
            // A town the document names stays a town: "sämtliche Namen ...
            // sind erfunden" is said of the document's own names.
            if place == nil, let invented = inventedLine(in: document) {
                facts.append(fill(phrases.invented, ["line": invented]))
            }
        }
        // "Igel-the-Lotti-Rocker ist mein Künstlername. ... Ist es dadurch
        // nachweislich ein realer Ort?": what the user said comes first, as
        // theirs, then a plain no; not "kann die App nicht wissen, solange
        // du es nicht sagst" right after they said it.
        let verdict = place == nil && found.asksRealPlace && (found.stated != nil || found.asksProof)
        let verdicts = Verdict.for(language)
        var opening: [String] = []
        if let stated = found.stated {
            opening.append(fill(stated == .stageName ? verdicts.statedStageName : verdicts.statedName, ["name": name]))
        }
        if verdict { opening.append(fill(document == nil ? verdicts.notRealApp : verdicts.notRealDocument, ["name": name])) }
        var closing: [String] = []
        if !listed, found.stated == nil, place == nil || found.asksOwnName {
            closing.append(fill(phrases.stageUnknown, ["name": name]))
        }
        if place == nil, !verdict {
            closing.append(fill(document == nil ? phrases.notRealApp : phrases.notRealDocument, ["name": name]))
        }
        var text = opening.isEmpty ? "" : opening.joined(separator: "\n") + "\n\n"
        text += fill(phrases.lead, ["name": name]) + "\n" + facts.map { "• " + $0 }.joined(separator: "\n")
        if !closing.isEmpty { text += "\n\n" + closing.joined(separator: " ") }
        return text + "\n\n" + (document == nil ? phrases.footerApp : phrases.footerDocument)
    }

    // MARK: - The question

    /// What one message asks about a name.
    struct Question: Equatable {
        /// The name, as written.
        let name: String
        /// About the user's own name: "mein Künstlername", "my stage name".
        let asksOwnName: Bool
        /// What the user says the name is, in this message or the one
        /// before: "Igel-the-Lotti-Rocker ist mein Künstlername."
        let stated: Stated?
        /// "Ist X ein realer Ort?"; not "Ist X mein Künstlername oder ein
        /// realer Ort?", which asks which of two.
        let asksRealPlace: Bool
        /// "nachweislich", "provably": proof is asked for.
        let asksProof: Bool
    }

    /// What the user says a name of theirs is.
    enum Stated: Equatable { case stageName, name }

    /// The name a question asks about, as written, and whether it asks
    /// about the user's own name ("mein Künstlername", "my stage name").
    /// Every other sentence of the message has to be no question of its
    /// own ("Begründe deine Antwort anhand der verfügbaren Informationen.").
    static func askedName(in text: String) -> (name: String, asksOwnName: Bool)? {
        question(in: text).map { ($0.name, $0.asksOwnName) }
    }

    /// What `text` asks about a name (see `askedName`). A subject that
    /// only points back ("Ist es dadurch nachweislich ein realer Ort?") is
    /// the name the message names ("Igel-the-Lotti-Rocker ist mein
    /// Künstlername."), else the one of the message before; without one,
    /// nil. Taken for a name, "es dadurch nachweislich" was answered about.
    static func question(in text: String, previousQuestions: [String] = [], source: String? = nil,
                         knownNames: [String] = []) -> Question? {
        var result: String?
        var asking = ""
        for sentence in sentences(in: text) {
            let bare = sentence.trimmingCharacters(in: CharacterSet(charactersIn: ".!?;\u{037E}。！？；¿¡ "))
            guard !bare.isEmpty else { continue }
            // "Igel-the-Lotti-Rocker est mon nom d'artiste." says what the
            // name is; it does not ask. In the languages that put the
            // name first, a statement reads like the question, and the
            // real question after it was then one question too many.
            let isQuestion = sentence.last.map { "?？;\u{037E}".contains($0) } ?? false
            if !isQuestion, statedName(in: sentence) != nil { continue }
            if result == nil, let subject = subject(in: bare) {
                switch subject {
                case .name(let name):
                    result = name
                case .pointer:
                    guard let meant = mentionedName(in: text, source: source, knownNames: knownNames)
                            ?? previousName(in: previousQuestions, source: source, knownNames: knownNames)
                    else { return nil }
                    result = meant
                }
                asking = bare.lowercased()
            } else if let last = sentence.last, "?？;\u{037E}".contains(last) {
                // Another question: more is asked than the app knows.
                return nil
            }
        }
        guard var result else { return nil }
        // "X ist mein Künstlername. ... Ist X wirklich ...?": the name as stated.
        if let said = statedName(in: DocumentAnswers.withoutAttachmentLabel(text)),
           Places.folded(result).starts(with: Places.folded(said.name)) {
            result = said.name
        }
        let typed = Places.folded(result)
        var stated: Stated?
        for message in [text] + previousQuestions.prefix(1) {
            if let said = statedName(in: DocumentAnswers.withoutAttachmentLabel(message)), Places.folded(said.name) == typed {
                stated = said.kind
                break
            }
        }
        return Question(name: result,
                        asksOwnName: text.lowercased().range(of: ownNameWords, options: .regularExpression) != nil,
                        stated: stated,
                        asksRealPlace: matches(asking, realPlaceWords) && !matches(asking, eitherWords),
                        asksProof: matches(asking, proofWords))
    }

    /// The sentences of `text`, each with the marks that close it.
    static func sentences(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"[^.!?;\x{037E}。！？；\n]+[.!?;\x{037E}。！？；]*"#) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range).trimmingCharacters(in: .whitespaces) }
    }

    private enum Subject { case name(String), pointer }

    /// X of one sentence that asks whether X is a place, a name, a person
    /// or real; cleaned of quotes and articles. `.pointer` when X only
    /// points back: "das", "es dadurch nachweislich", "it therefore".
    private static func subject(in sentence: String) -> Subject? {
        let ns = sentence as NSString
        var pointer = false
        for pattern in questionPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: sentence, range: NSRange(location: 0, length: ns.length)) else { continue }
            let range = match.range(withName: "x")
            guard range.location != NSNotFound else { continue }
            let raw = ns.substring(with: range).trimmingCharacters(in: quoteMarks)
            // Before the articles go: "das dadurch" would be left as "dadurch".
            if pointsBack(raw) {
                pointer = true
                continue
            }
            let name = cleaned(raw)
            guard isName(name) else {
                if pointsBack(name) { pointer = true }
                continue
            }
            return .name(name)
        }
        return pointer ? .pointer : nil
    }

    /// A name as questions give one: two to sixty characters, one to six
    /// words, letters, and no word that only points back.
    static func isName(_ name: String) -> Bool {
        (2...60).contains(name.count) && (1...6).contains(name.split(separator: " ").count)
            && name.contains(where: \.isLetter) && !pointsBack(name)
    }

    /// `isName`, and written as names are: with a capital letter, or in a
    /// script without capitals. "es dadurch nachweislich" is not.
    static func looksLikeName(_ name: String) -> Bool {
        guard isName(name) else { return false }
        let cased = name.filter { $0.isUppercase || $0.isLowercase }
        return cased.isEmpty || cased.contains(where: \.isUppercase)
    }

    /// "es", "das", "it", "это" and the like, alone or followed only by
    /// words that say how or where ("es dadurch nachweislich", "it
    /// therefore", "es laut Dokument"); "これ", "这个地方".
    static func pointsBack(_ phrase: String) -> Bool {
        let words = phrase.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first else { return false }
        if first.lowercased().range(of: pronouns, options: .regularExpression) != nil {
            return words.dropFirst().allSatisfy { word in
                word.first?.isUppercase != true || word.lowercased().range(of: lookWords, options: .regularExpression) != nil
            }
        }
        return words.count == 1 && phrase.range(of: pointerPrefixes, options: .regularExpression) != nil
    }

    /// The text without the quotes around it and the article before it.
    ///
    /// Words in small letters at either end go too: "Ist Igel-the-Lotti-
    /// Rocker nachweislich ein realer Ort?" was checked as the name
    /// „... nachweislich“. Names end on a capital ("Frankfurt am Main").
    private static func cleaned(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: quoteMarks)
        name = name.replacingOccurrences(of: leadingWords, with: "", options: [.regularExpression, .caseInsensitive])
        var words = name.trimmingCharacters(in: quoteMarks).split(separator: " ").map(String.init)
        while words.count > 1, let last = words.last, last.first?.isLowercase == true { words.removeLast() }
        while words.count > 1, let first = words.first, first.first?.isLowercase == true,
              words.dropFirst().first?.first?.isUppercase == true { words.removeFirst() }
        return words.joined(separator: " ").trimmingCharacters(in: quoteMarks)
    }

    private static let quoteMarks = CharacterSet(charactersIn: "\"„“”‚‘’'«»「」『』‹› ")

    // MARK: - Names the message gives

    /// The name the user says is theirs, and what it is: "Igel-the-Lotti-
    /// Rocker ist mein Künstlername.", "My stage name is ...", "Ich heiße ...".
    static func statedName(in text: String) -> (name: String, kind: Stated)? {
        for sentence in sentences(in: text) {
            // "Was ist mein Künstlername?" says nothing.
            if let last = sentence.last, "?？".contains(last) { continue }
            let bare = sentence.trimmingCharacters(in: CharacterSet(charactersIn: ".!?;\u{037E}。！？；¿¡ "))
            let ns = bare as NSString
            for pattern in statedPatterns {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                      let match = regex.firstMatch(in: bare, range: NSRange(location: 0, length: ns.length)) else { continue }
                let named = match.range(withName: "x")
                let kind = match.range(withName: "k")
                guard named.location != NSNotFound else { continue }
                let name = cleaned(ns.substring(with: named))
                guard isName(name), !matches(name, questionWords) else { continue }
                let said = kind.location == NSNotFound ? "" : ns.substring(with: kind).lowercased()
                return (name, matches(said, stageWords) ? .stageName : .name)
            }
        }
        return nil
    }

    /// The name a message names besides its question, for a question that
    /// only points back: the one the user says is theirs, one in quotes,
    /// a hyphenated one such as "Igel-the-Lotti-Rocker", or two to five
    /// capitalized words ("Jonas von Halden") the document or the word
    /// list has. German capitalizes every noun, so a capital alone is no name.
    static func mentionedName(in text: String, source: String?, knownNames: [String]) -> String? {
        if let stated = statedName(in: text) { return stated.name }
        if let quoted = quotedPassages(in: text).first(where: looksLikeName) { return quoted }
        let lines = source.map { $0.components(separatedBy: "\n").map { " " + DocumentFacts.normalizedForMatch($0) + " " } } ?? []
        func known(_ name: String) -> Bool {
            let typed = Places.folded(name)
            if knownNames.contains(where: { Places.folded($0.trimmingCharacters(in: .whitespacesAndNewlines)) == typed }) {
                return true
            }
            let wanted = " " + DocumentFacts.normalizedForMatch(name) + " "
            return wanted.count > 3 && lines.contains { $0.contains(wanted) }
        }
        let tokens = DocumentFacts.wordTokens(in: text)
        for token in tokens where token.original.contains("-") && token.original.contains(where: \.isUppercase) {
            let typed = Places.folded(token.original)
            if Places.stageNameRange(in: typed) == 0..<typed.count || known(token.original) { return token.original }
        }
        func capitalized(_ index: Int) -> Bool { tokens[index].original.first?.isUppercase == true }
        var index = 0
        while index < tokens.count {
            guard capitalized(index) else {
                index += 1
                continue
            }
            // A run of words with nothing but spaces between them.
            var end = index
            while end + 1 < tokens.count, end - index < 4,
                  text[tokens[end].range.upperBound..<tokens[end + 1].range.lowerBound].allSatisfy(\.isWhitespace),
                  capitalized(end + 1) || particles.contains(tokens[end + 1].original) {
                end += 1
            }
            for length in stride(from: end - index + 1, through: 2, by: -1) {
                for start in index...(end - length + 1) where capitalized(start) && capitalized(start + length - 1) {
                    let phrase = String(text[tokens[start].range.lowerBound..<tokens[start + length - 1].range.upperBound])
                    if known(phrase) { return phrase }
                }
            }
            index = end + 1
        }
        return nil
    }

    /// The name the message before asked about, or named.
    private static func previousName(in previousQuestions: [String], source: String?, knownNames: [String]) -> String? {
        guard let previous = previousQuestions.first.map({ DocumentAnswers.withoutAttachmentLabel($0) }) else { return nil }
        return question(in: previous, source: source, knownNames: knownNames)?.name
            ?? mentionedName(in: previous, source: source, knownNames: knownNames)
    }

    /// What `text` has in quotes: „…“, “…”, «…», 「…」, ‘…’, "…".
    static func quotedPassages(in text: String) -> [String] {
        let pattern = #"„([^“”„\n]+)[“”]|“([^”“\n]+)”|«\s?([^»\n]+?)\s?»|「([^」\n]+)」|『([^』\n]+)』|‘([^’\n]+)’|"([^"\n]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            for group in 1..<match.numberOfRanges where match.range(at: group).location != NSNotFound {
                let passage = ns.substring(with: match.range(at: group)).trimmingCharacters(in: .whitespaces)
                return passage.isEmpty ? nil : passage
            }
            return nil
        }
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - What the app knows

    /// The place of the app's table that `name` is, as a whole; not a stage
    /// name with a town in it.
    static func place(named name: String) -> Places.Place? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let typed = Places.folded(trimmed)
        guard !trimmed.isEmpty, Places.stageNameRange(in: typed) == nil else { return nil }
        let scan = Places.Scan(trimmed, strict: false)
        for mention in scan.mentions {
            guard case .place(let id) = mention.kind, mention.original == 0..<scan.original.count else { continue }
            return Places.table.places[id]
        }
        return nil
    }

    /// The document's entries with `name` in them, as written (the bullet
    /// left off), with the heading each stands under.
    static func occurrences(of name: String, in source: String) -> [(text: String, heading: String?)] {
        let wanted = " " + DocumentFacts.normalizedForMatch(name) + " "
        guard wanted.count > 3 else { return [] }
        let lines = source.components(separatedBy: "\n")
        let hits = Set(lines.indices.filter { (" " + DocumentFacts.normalizedForMatch(lines[$0]) + " ").contains(wanted) })
        guard !hits.isEmpty else { return [] }
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        var result: [(first: Int, text: String, heading: String?)] = []
        var covered = Set<Int>()
        for entry in DocumentLookup.entries(in: source, currentYear: year) where !hits.isDisjoint(with: entry.lines) {
            let text = entry.lines.map { withoutBullet(lines[$0]) }.filter { !$0.isEmpty }.joined(separator: " ")
            result.append((entry.lines[0], text, entry.heading))
            covered.formUnion(entry.lines)
        }
        // A heading has no entry of its own.
        for line in hits where !covered.contains(line) {
            result.append((line, withoutBullet(lines[line]), nil))
        }
        return result.sorted { $0.first < $1.first }.map { ($0.text, $0.heading) }
    }

    /// The document's line that says its names (or the document) are made
    /// up: "sämtliche Namen ... sind erfunden", "All names are fictional".
    /// A line about names first.
    static func inventedLine(in source: String) -> String? {
        var fallback: String?
        for raw in source.components(separatedBy: "\n") {
            let line = withoutBullet(raw)
            let lower = line.lowercased()
            guard lower.split(separator: " ").count >= 3,
                  lower.range(of: inventedWords, options: .regularExpression) != nil,
                  lower.range(of: notInventedWords, options: .regularExpression) == nil else { continue }
            if lower.range(of: namesWords, options: .regularExpression) != nil { return line }
            if fallback == nil { fallback = line }
        }
        return fallback
    }

    /// The line without its bullet and the spaces around it.
    static func withoutBullet(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        while let first = text.first, "•◦▪‣●○■□►➢✓✔*".contains(first) || (first == "-" && text.dropFirst().first == " ") {
            text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return text.replacingOccurrences(of: "\t", with: " ")
    }

    /// Whether `answer` is one of these answers: it ends with their line.
    static func isOwnAnswer(_ answer: String) -> Bool {
        let flat = answer.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return phrases.values.contains { flat.contains($0.footerDocument) || flat.contains($0.footerApp) }
    }

    // MARK: - Words

    /// "Ist X ein Ort?", "Is X a place or a name?", "X est-il un lieu ?" and
    /// the like, each with X as "x". After the kind asked for, only another
    /// kind ("oder ein Künstlername") or where to look ("im Dokument").
    static let questionPatterns: [String] = {
        let tail = #"(?:\s*,?\s+(?:oder|or|ou|o|oppure|или|чи|або|ή)\b.*|\s+(?:im|in|laut|according to|dans|selon|en|según|nel|secondo|no|segundo|в|у|по|στο|σύμφωνα με το)\s+\S+(?:\s+\S+)?|\s+(?:oder nicht|or not|ou non|o no|o non|ou não|или нет|чи ні|ή όχι))?\s*$"#
        let kindsDE = #"ort|stadt|dorf|gemeinde|land|name|vorname|nachname|künstlername|bühnenname|spitzname|pseudonym|person|mensch|restaurant|firma|band|künstler|künstlerin"#
        let kindsEN = #"place|town|city|village|country|location|name|first name|surname|stage name|artist name|pen name|pseudonym|nickname|person|human|restaurant|company|band|artist"#
        let kindsFR = #"lieu|endroit|ville|village|pays|nom|prénom|nom de scène|nom d'artiste|pseudonyme|surnom|personne|restaurant"#
        let kindsES = #"lugar|sitio|ciudad|pueblo|país|nombre|nombre artístico|seudónimo|pseudónimo|apodo|persona|restaurante"#
        let kindsIT = #"luogo|posto|città|paese|nome|nome d'arte|pseudonimo|soprannome|persona|ristorante"#
        let kindsPT = #"lugar|local|cidade|vila|país|nome|nome artístico|pseudônimo|pseudónimo|apelido|pessoa|restaurante"#
        let kindsRU = #"место|местом|город|городом|имя|именем|название|названием|псевдоним|псевдонимом|творческий псевдоним|сценическое имя|человек|человеком|ресторан|рестораном"#
        let kindsUK = #"місце|місцем|місто|містом|ім'я|імʼя|іменем|назва|назвою|псевдонім|псевдонімом|творчий псевдонім|сценічне ім'я|людина|людиною|ресторан|рестораном"#
        let kindsEL = #"τόπος|τοποθεσία|μέρος|πόλη|χωριό|χώρα|όνομα|καλλιτεχνικό όνομα|ψευδώνυμο|πρόσωπο|άτομο|εστιατόριο"#
        let realDE = #"echt|real|erfunden|fiktiv|ausgedacht|existent"#
        let realEN = #"real|fictional|fictitious|made up|made-up|invented|fake|imaginary"#
        return [
            // German
            #"^(?:und |also |aber |sag mal,? )?ist\s+(?<x>.+?)\s+(?:(?:denn|eigentlich|wirklich|tatsächlich|nun|überhaupt|nur|wohl)\s+)*(?:ein|eine|einen|mein|meine|dein|deine|der|die|das|kein|keine)\s+(?:(?:echter|echte|echtes|realer|reale|reales|wirklicher|wirkliche|wirkliches|tatsächlicher|tatsächliche|existierender|existierende|fiktiver|fiktive|fiktives|erfundener|erfundene|erfundenes)\s+)?(?:"# + kindsDE + #")\b"# + tail,
            #"^(?:und |also |aber )?ist\s+(?<x>.+?)\s+(?:(?:denn|eigentlich|wirklich|tatsächlich|nun|überhaupt|nur)\s+)*(?:"# + realDE + #")\b"# + tail,
            #"^(?:gibt es|existiert)\s+(?<x>.+?)\s+(?:wirklich|tatsächlich|echt|überhaupt)\s*$"#,
            // English
            #"^(?:and |so |but )?(?:is|are)\s+(?<x>.+?)\s+(?:(?:really|actually|just|even)\s+)*(?:a|an|my|your|the|some)\s+(?:(?:real|actual|existing|fictional|fictitious|made-up|made up|invented|genuine)\s+)?(?:"# + kindsEN + #")\b"# + tail,
            #"^(?:and |so |but )?(?:is|are)\s+(?<x>.+?)\s+(?:(?:really|actually)\s+)*(?:"# + realEN + #")\b"# + tail,
            #"^does\s+(?<x>.+?)\s+(?:really\s+|actually\s+)?exist\s*$"#,
            // French
            #"^(?:est-ce que\s+|est-ce qu')?(?<x>.+?)\s+est(?:-(?:il|elle|ce))?\s+(?:(?:vraiment|réellement)\s+)?(?:un|une|mon|ma|le|la|ton|ta|votre)\s+(?:(?:vrai|vraie|véritable|réel|réelle)\s+)?(?:"# + kindsFR + #")\b"# + tail,
            #"^(?:est-ce que\s+|est-ce qu')?(?<x>.+?)\s+est(?:-(?:il|elle))?\s+(?:vraiment\s+)?(?:réel|réelle|fictif|fictive|inventé|inventée|imaginaire)\b"# + tail,
            #"^(?<x>.+?)\s+existe(?:-t-(?:il|elle))?(?:\s+vraiment|\s+réellement)?\s*$"#,
            // Spanish
            #"^es\s+(?<x>.+?)\s+(?:realmente\s+)?(?:un|una|mi|el|la|tu)\s+(?:(?:verdadero|verdadera)\s+)?(?:"# + kindsES + #")\b"# + tail,
            #"^(?<x>.+?)\s+es\s+(?:realmente\s+)?(?:un|una|mi|el|la|tu)\s+(?:(?:verdadero|verdadera)\s+)?(?:"# + kindsES + #")\b"# + tail,
            #"^es\s+(?<x>.+?)\s+(?:realmente\s+)?(?:real|ficticio|ficticia|inventado|inventada)\s*$"#,
            #"^(?<x>.+?)\s+es\s+(?:realmente\s+)?(?:real|ficticio|ficticia|inventado|inventada)\s*$"#,
            // Italian
            #"^(?<x>.+?)\s+(?:è|e')\s+(?:(?:davvero|veramente)\s+)?(?:un|una|uno|il mio|la mia|il|la|un vero|una vera)\s+(?:(?:vero|vera|reale)\s+)?(?:"# + kindsIT + #")\b"# + tail,
            #"^(?<x>.+?)\s+(?:è|e')\s+(?:davvero\s+)?(?:reale|fittizio|fittizia|inventato|inventata)\s*$"#,
            // Portuguese
            #"^(?<x>.+?)\s+é\s+(?:(?:mesmo|realmente)\s+)?(?:um|uma|o meu|a minha|meu|minha|o|a)\s+(?:(?:verdadeiro|verdadeira)\s+)?(?:"# + kindsPT + #")\b"# + tail,
            #"^é\s+(?<x>.+?)\s+(?:um|uma|o meu|a minha|meu|minha)\s+(?:"# + kindsPT + #")\b"# + tail,
            #"^(?<x>.+?)\s+é\s+(?:mesmo\s+)?(?:real|fictício|fictícia|inventado|inventada)\s*$"#,
            // Russian
            #"^(?<x>.+?)\s*(?:[-\x{2014}\x{2013}]\s*)?это\s+(?:(?:реальн\w+|настоящ\w+|вымышленн\w+|мой|моё|мое|моя)\s+)?(?:"# + kindsRU + #")\b"# + tail,
            #"^является ли\s+(?<x>.+?)\s+(?:(?:реальн\w+|настоящ\w+)\s+)?(?:"# + kindsRU + #")\b"# + tail,
            #"^(?<x>.+?)\s+(?:действительно\s+|реально\s+)?существует\s*$"#,
            // Ukrainian
            #"^(?<x>.+?)\s*(?:[-\x{2014}\x{2013}]\s*)?це\s+(?:(?:реальн\w+|справжн\w+|вигадан\w+|мій|моє|моя)\s+)?(?:"# + kindsUK + #")\b"# + tail,
            #"^чи є\s+(?<x>.+?)\s+(?:(?:реальн\w+|справжн\w+)\s+)?(?:"# + kindsUK + #")\b"# + tail,
            #"^чи існує\s+(?<x>.+?)(?:\s+насправді)?\s*$"#,
            // Greek
            #"^είναι\s+(?:το\s+|η\s+|ο\s+)?(?<x>.+?)\s+(?:ένας|μια|μία|ένα|το)?\s*(?:πραγματικ\w+\s+)?(?:"# + kindsEL + #")\b"# + tail,
            #"^(?:το\s+|η\s+|ο\s+)?(?<x>.+?)\s+είναι\s+(?:ένας|μια|μία|ένα|το)?\s*(?:πραγματικ\w+\s+)?(?:"# + kindsEL + #")\b"# + tail,
            // Japanese
            #"^(?<x>.+?)(?:は|って)(?:実在する|実在の|本当の|架空の)?(?:場所|地名|町|都市|国|名前|芸名|人名|人物|人|レストラン|実在|架空)"#,
            // Korean
            #"^(?<x>.+?)(?:은|는|이|가)\s*(?:실제\s*|진짜\s*|가상의\s*)?(?:장소|지명|도시|마을|나라|이름|예명|활동명|사람|인물|레스토랑|실존|실제)"#,
            // Mandarin
            #"^(?<x>.+?)是(?:不是)?(?:一个|一個|个|個)?(?:真实的|真實的|真的|虚构的|虛構的)?(?:地方|地点|地點|城市|城镇|城鎮|国家|國家|名字|名称|名稱|艺名|藝名|人名|人|餐厅|餐廳)"#,
            #"^(?<x>.+?)(?:真的存在|是真实的|是真實的|是虚构的|是虛構的)"#,
            // Cantonese
            #"^(?<x>.+?)係(?:咪|唔係)?(?:一個|個)?(?:真嘅)?(?:地方|地點|城市|名|名字|藝名|人|餐廳)"#,
        ]
    }()

    /// "der Name", "das Wort" and articles before the name asked about.
    private static let leadingWords =
        #"^(?:(?:der name|das wort|die bezeichnung|the name|the word|le nom|el nombre|il nome|o nome|το όνομα|имя|название|ім'я|назва)\s+|(?:der|die|das|the|le|la|les|el|los|las|il|lo|gli|os|as|το|η|ο)\s+|l')"#

    /// A name that only points back: "Ist das ein Ort?".
    private static let pronouns =
        #"^(?:es|das|dies|dieses|diese|dieser|der|die|den|dem|er|sie|this|that|it|he|she|ce|cela|ça|eso|esto|ello|questo|ciò|esso|isso|isto|это|оно|он|она|це|воно|він|вона|αυτό|αυτός|αυτή|これ|それ|이것|그것|这|這|那|呢個)$"#

    /// Words after one that points back that say where to look: "es laut
    /// Dokument".
    private static let lookWords =
        #"^(?:dokument\w*|lebenslauf\w*|liste\w*|wortliste\w*|ortsliste\w*|ortsverzeichnis\w*|verzeichnis\w*|text\w*|pdf|cv|app|document\w*|list\w*|resume|résumé)$"#

    /// One that points back, written without spaces: "この店", "这个地方".
    private static let pointerPrefixes =
        #"^(?:これ|それ|あれ|この|その|あの|이것|그것|저것|이거|그거|这个|這個|那个|那個|呢個|嗰個)"#

    /// "ein realer Ort", "a real place": whether the name is a real place.
    private static let realPlaceWords =
        #"\b(?:reale[rsnm]?|echte[rsnm]?|wirkliche[rsnm]?|tatsächliche[rsnm]?|existierende[rsnm]?)\s+(?:ort|stadt|dorf|gemeinde)\b|\b(?:real|actual|existing|genuine)\s+(?:place|town|city|village|location)\b|\blieu\s+r[ée]el|\b(?:vrai|véritable)\s+lieu\b|\blugar\s+(?:real|verdadero|verdadeiro)\b|\bluogo\s+(?:reale|vero)\b|(?:реальн|настоящ)\w*\s+(?:место|местом|город\w*)|(?:реальн|справжн)\w*\s+(?:місце\w*|міст\w*)|πραγματικ\w*\s+(?:τόπος|μέρος|πόλη|τοποθεσία)|実在する(?:場所|町|都市|地名)|実在の(?:場所|町)|실제\s*(?:장소|도시|지명)|真实的?地方|真實的?地方|真實存在的地方|真正的地方|真實嘅地方|真嘅地方"#

    /// "oder ein Künstlername", "or a stage name": one of two asked, not
    /// a yes or no. "oder nicht" is still a yes or no.
    private static let eitherWords =
        #"(?<=\s)(?:oder|or|ou|oppure|или|чи|або|ή)\s+(?!nicht\b|not\b|non\b|pas\b|não\b|нет\b|ні\b|όχι\b)|\bo\s+(?:un|una|uno|el|la|il|mi|tu)\b"#

    /// Proof asked for: "nachweislich", "provably", "beweisbar".
    private static let proofWords =
        #"nachweislich|beweisbar|belegbar|\bbelegt\b|bewiesen|erwiesen\w*|eindeutig|provabl|\bproven\b|\bprove\b|evidence|demonstrabl|verifiabl|prouv|démontr|demostrab|comprobab|dimostrabil|\bprovat|comprovad|доказ|достоверн|доведен|достовірн|αποδεδειγμέν|αποδεικν|証明|立証|증명|입증|证明|證明|证实|證實"#

    /// A stage name, in what the user says a name is: "Künstlername",
    /// "stage name", "ich trete als ... auf".
    static let stageWords =
        #"künstler|bühnen|pseudonym|trete|stage|artist|pen name|perform|nom d'artiste|nom de scène|artístic|seudónimo|pseudónimo|nome d'arte|pseudônimo|псевдоним|сценическ|псевдонім|сценічн|καλλιτεχνικ|ψευδώνυμ|芸名|ペンネーム|예명|활동명|필명|艺名|藝名|笔名|筆名"#

    /// A question word where a name would be: "Wie ist mein Name".
    private static let questionWords =
        #"^(?:was|wer|wie|welche\w*|what|who|which|how|quel\w*|qui|que|qué|quién|cuál\w*|chi|cosa|quale|qual|quem|o que|что|кто|как\w*|що|хто|як\w*|τι|ποι\w*|πώς)$|何|誰|谁|什么|什麼|乜|뭐|무엇|누구"#

    /// Small words inside a name: "Jonas von Halden".
    private static let particles: Set<String> = [
        "von", "van", "de", "der", "den", "zu", "zum", "zur", "vom", "du", "da", "di", "del", "della", "dos", "la", "le",
        "ten", "ter", "y", "e", "bin", "al", "el",
    ]

    /// What the user says a name of theirs is, with the name as "x" and
    /// what it is as "k": "Igel-the-Lotti-Rocker ist mein Künstlername",
    /// "my stage name is ...", "ich heiße ...".
    static let statedPatterns: [String] = [
        // German
        #"^(?<x>.+?)\s+ist\s+(?:(?:eigentlich|nur|doch|übrigens|wirklich)\s+)*(?:mein|meine)\s+(?<k>künstlername|künstlerinnenname|bühnenname|pseudonym|spitzname|name|vorname|nachname|rufname)$"#,
        #"^(?:mein|meine)\s+(?<k>künstlername|künstlerinnenname|bühnenname|pseudonym|spitzname|name|vorname|rufname)\s+(?:ist|lautet)\s+(?<x>.+)$"#,
        #"^ich\s+(?<k>heiße|heisse|nenne mich)\s+(?<x>.+)$"#,
        #"^ich\s+(?<k>trete)\s+(?:auf\s+)?als\s+(?<x>.+?)(?:\s+auf)?$"#,
        // English
        #"^(?<x>.+?)\s+is\s+(?:(?:just|actually|really|simply)\s+)*my\s+(?<k>stage name|artist name|pen name|pseudonym|nickname|name|first name|last name|surname)$"#,
        #"^my\s+(?<k>stage name|artist name|pen name|pseudonym|nickname|name)\s+is\s+(?<x>.+)$"#,
        #"^i(?:'m|’m|\s+am)\s+(?<k>called|known as)\s+(?<x>.+)$"#,
        #"^i\s+(?<k>go by|perform as)\s+(?<x>.+)$"#,
        // French
        #"^(?<x>.+?)\s+(?:est|c'est)\s+mon\s+(?<k>nom d'artiste|nom de scène|pseudonyme|surnom|nom|prénom)$"#,
        #"^mon\s+(?<k>nom d'artiste|nom de scène|pseudonyme|surnom|nom)\s+est\s+(?<x>.+)$"#,
        #"^je\s+(?<k>m'appelle)\s+(?<x>.+)$"#,
        // Spanish
        #"^(?<x>.+?)\s+es\s+mi\s+(?<k>nombre artístico|seudónimo|pseudónimo|apodo|nombre)$"#,
        #"^mi\s+(?<k>nombre artístico|seudónimo|pseudónimo|apodo|nombre)\s+es\s+(?<x>.+)$"#,
        #"^(?<k>me llamo)\s+(?<x>.+)$"#,
        // Italian
        #"^(?<x>.+?)\s+(?:è|e')\s+il\s+mio\s+(?<k>nome d'arte|pseudonimo|soprannome|nome)$"#,
        #"^il\s+mio\s+(?<k>nome d'arte|pseudonimo|soprannome|nome)\s+(?:è|e')\s+(?<x>.+)$"#,
        #"^(?<k>mi chiamo)\s+(?<x>.+)$"#,
        // Portuguese
        #"^(?<x>.+?)\s+é\s+(?:o\s+)?meu\s+(?<k>nome artístico|pseudônimo|pseudónimo|apelido|nome)$"#,
        #"^(?:o\s+)?meu\s+(?<k>nome artístico|pseudônimo|pseudónimo|apelido|nome)\s+é\s+(?<x>.+)$"#,
        #"^(?:eu\s+)?(?<k>me chamo|chamo-me)\s+(?<x>.+)$"#,
        // Russian
        #"^(?<x>.+?)(?:\s*[-:\x{2014}\x{2013}]\s*|\s+это\s+|\s+)(?:мой|моё|мое|моя)\s+(?<k>творческий псевдоним|псевдоним|сценическое имя|имя|прозвище)$"#,
        #"^(?:мой|моё|мое|моя)\s+(?<k>творческий псевдоним|псевдоним|сценическое имя|имя)(?:\s*[-:\x{2014}\x{2013}]\s*|\s+это\s+|\s+)(?<x>.+)$"#,
        #"^(?<k>меня зовут)\s+(?<x>.+)$"#,
        // Ukrainian
        #"^(?<x>.+?)(?:\s*[-:\x{2014}\x{2013}]\s*|\s+це\s+|\s+)(?:мій|моє|моя)\s+(?<k>творчий псевдонім|псевдонім|сценічне ім'я|сценічне імʼя|ім'я|імʼя|прізвисько)$"#,
        #"^(?:мій|моє|моя)\s+(?<k>творчий псевдонім|псевдонім|сценічне ім'я|ім'я|імʼя)(?:\s*[-:\x{2014}\x{2013}]\s*|\s+це\s+|\s+)(?<x>.+)$"#,
        #"^(?<k>мене звати)\s+(?<x>.+)$"#,
        // Greek
        #"^(?:το\s+|η\s+|ο\s+)?(?<x>.+?)\s+είναι\s+(?:το\s+)?(?<k>καλλιτεχνικό μου όνομα|ψευδώνυμό μου|όνομά μου|παρατσούκλι μου)$"#,
        #"^(?:το\s+)?(?<k>καλλιτεχνικό μου όνομα|ψευδώνυμό μου|όνομά μου)\s+είναι\s+(?:το\s+|η\s+|ο\s+)?(?<x>.+)$"#,
        #"^(?<k>με λένε)\s+(?<x>.+)$"#,
        // Japanese
        #"^(?<x>.+?)(?:は|が)(?:私|わたし|僕|ぼく|俺)の(?<k>芸名|ペンネーム|名前|あだ名|ニックネーム)(?:です|だ)?$"#,
        #"^(?:私|わたし|僕|ぼく|俺)の(?<k>芸名|ペンネーム|名前)は(?<x>.+?)(?:です|だ)?$"#,
        // Korean
        #"^(?<x>.+?)(?:은|는|이|가)?\s*(?:제|내|저의|나의)\s*(?<k>예명|활동명|필명|이름|닉네임)(?:입니다|이에요|예요|이야|야)?$"#,
        #"^(?:제|내|저의|나의)\s*(?<k>예명|활동명|필명|이름)(?:은|는)\s*(?<x>.+?)(?:입니다|이에요|예요|이야|야)?$"#,
        // Mandarin, Cantonese
        #"^(?<x>.+?)(?:是|係)我(?:的|嘅)(?<k>艺名|藝名|笔名|筆名|名字|昵称|暱稱|綽號|外號|名)$"#,
        #"^我(?:的|嘅)(?<k>艺名|藝名|笔名|筆名|名字|名)(?:是|係)(?<x>.+)$"#,
        #"^我(?<k>叫)(?<x>.+)$"#,
    ]

    /// The user's own name asked about: "mein Künstlername", "my stage name".
    static let ownNameWords =
        #"künstlername|bühnenname|pseudonym|spitzname|stage ?name|artist name|pen name|nickname|nom de scène|nom d'artiste|pseudonyme|surnom|nombre artístico|seudónimo|pseudónimo|apodo|nome d'arte|pseudonimo|soprannome|nome artístico|pseudônimo|apelido|псевдоним|сценическ|псевдонім|сценічн|καλλιτεχνικό όνομα|ψευδώνυμο|芸名|ペンネーム|예명|활동명|艺名|藝名|\bmein name\b|\bmy name\b|\bmon nom\b|\bmi nombre\b|\bil mio nome\b|\bmeu nome\b"#

    /// Words that say something is made up.
    static let inventedWords =
        #"fiktiv|erfunden|ausgedacht|fictional|fictitious|invented|made[- ]up|imaginary|fictif|fictive|inventé|imaginaire|ficticio|ficticia|inventad|imaginari|fittizi|inventat|immaginari|fictíci|вымышлен|выдуман|вигадан|фіктивн|φανταστικ|επινοημέν|πλασματικ|架空|フィクション|가상|허구|虚构|虛構|杜撰"#

    /// "nicht erfunden", "not fictional": the opposite.
    private static let notInventedWords =
        #"\b(?:nicht|kein\w*|not|no|non|pas|não|не|δεν)\s+(?:frei\s+|\w+\s+)?(?:erfunden|fiktiv\w*|ausgedacht|fictional|fictitious|invented|made[- ]up|fictif|fictive|inventé\w*|ficticio|ficticia|inventad\w*|fittizi\w*|inventat\w*|fictíci\w*|вымышлен\w*|вигадан\w*|φανταστικ\w*)"#

    /// Names, in a line that says they are made up.
    private static let namesWords =
        #"\bnamen?\b|\bnames?\b|\bnoms?\b|\bnombres?\b|\bnomi\b|\bnomes?\b|имен|імен|ονόματ|名前|名称|名稱|이름|名字|人名|姓名"#
}
