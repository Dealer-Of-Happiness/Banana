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
    static func answer(for question: String, source: String?, knownNames: [String],
                       language: AppLanguage) -> String? {
        let asked = DocumentAnswers.withoutAttachmentLabel(question).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (4...300).contains(asked.count), let found = askedName(in: asked) else { return nil }
        let name = found.name
        let document = source.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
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
        var closing: [String] = []
        if !listed, place == nil || found.asksOwnName { closing.append(fill(phrases.stageUnknown, ["name": name])) }
        if place == nil { closing.append(fill(document == nil ? phrases.notRealApp : phrases.notRealDocument, ["name": name])) }
        var text = fill(phrases.lead, ["name": name]) + "\n" + facts.map { "• " + $0 }.joined(separator: "\n")
        if !closing.isEmpty { text += "\n\n" + closing.joined(separator: " ") }
        return text + "\n\n" + (document == nil ? phrases.footerApp : phrases.footerDocument)
    }

    // MARK: - The question

    /// The name a question asks about, as written, and whether it asks
    /// about the user's own name ("mein Künstlername", "my stage name").
    /// Every other sentence of the message has to be no question of its
    /// own ("Begründe deine Antwort anhand der verfügbaren Informationen.").
    static func askedName(in text: String) -> (name: String, asksOwnName: Bool)? {
        guard let regex = try? NSRegularExpression(pattern: #"[^.!?;\x{037E}。！？；\n]+[.!?;\x{037E}。！？；]*"#) else { return nil }
        let ns = text as NSString
        var result: String?
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let sentence = ns.substring(with: match.range).trimmingCharacters(in: .whitespaces)
            let bare = sentence.trimmingCharacters(in: CharacterSet(charactersIn: ".!?;\u{037E}。！？；¿¡ "))
            guard !bare.isEmpty else { continue }
            if result == nil, let name = name(in: bare) {
                result = name
            } else if let last = sentence.last, "?？;\u{037E}".contains(last) {
                // Another question: more is asked than the app knows.
                return nil
            }
        }
        guard let result else { return nil }
        return (result, text.lowercased().range(of: ownNameWords, options: .regularExpression) != nil)
    }

    /// X of one sentence that asks whether X is a place, a name, a person
    /// or real; cleaned of quotes and articles.
    private static func name(in sentence: String) -> String? {
        let ns = sentence as NSString
        for pattern in questionPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: sentence, range: NSRange(location: 0, length: ns.length)) else { continue }
            let range = match.range(withName: "x")
            guard range.location != NSNotFound else { continue }
            var name = ns.substring(with: range)
            let quotes = CharacterSet(charactersIn: "\"„“”‚‘’'«»「」『』‹› ")
            name = name.trimmingCharacters(in: quotes)
            name = name.replacingOccurrences(of: leadingWords, with: "", options: [.regularExpression, .caseInsensitive])
            name = name.trimmingCharacters(in: quotes)
            let words = name.split(separator: " ")
            guard (2...60).contains(name.count), (1...6).contains(words.count), name.contains(where: \.isLetter),
                  name.lowercased().range(of: pronouns, options: .regularExpression) == nil else { continue }
            return name
        }
        return nil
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
            #"^(?<x>.+?)是(?:不是)?(?:一个|一個|个|個)?(?:真实的|真實的|真的|虚构的|虛構的)?(?:地方|地点|地點|城市|城镇|国家|國家|名字|名称|名稱|艺名|藝名|人名|人|餐厅|餐廳)"#,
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
        #"^(?:es|das|dies|er|sie|this|that|it|he|she|ce|cela|ça|eso|esto|ello|questo|ciò|isso|isto|это|оно|он|она|це|воно|він|вона|αυτό|αυτός|αυτή|これ|それ|이것|그것|这|這|那|呢個)$"#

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
