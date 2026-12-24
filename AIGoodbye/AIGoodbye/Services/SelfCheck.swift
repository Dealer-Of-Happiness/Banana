//
//  SelfCheck.swift
//  AIGoodbye
//
//  "Wurde mein Künstlername korrekt erkannt? Wurde versehentlich ein
//  zusätzliches Wort an den Namen angehängt?": how a name stands in the
//  answer before, checked by the app.
//
//  An earlier release had glued a word of the question to a stage name
//  („Igel-the-Lotti-Rocker nachweislich“). A tester checking that it no
//  longer happens wrote, with a chef's CV in the chat: "Prüfe deine
//  vorherige Antwort ausschließlich anhand des Originaldokuments. Wurde
//  mein Künstlername korrekt erkannt? Wurde versehentlich ein zusätzliches
//  Wort an den Namen angehängt? Belege deine Prüfung." The two questions
//  in the middle are not a request to check statements against the
//  document (`DocumentCheck`), so the message went to the smallest model.
//  It began "Nein, der Name wurde nicht korrekt erkannt", listed four
//  lines of the document, concluded that the name "wurde korrekt erkannt
//  und ist als Teil des vollständigen Namens „Jonas von Halden –
//  Sternekoch“ zu verstehen" (the stage name is no part of the person's
//  name, which stands in the title line), and never said whether a word
//  had been attached.
//
//  Where a name stands in an answer, and whether each place has it
//  character for character as the user wrote it and as the document
//  writes it, is something code reads off and a model guesses. So the app
//  finds every place, says yes or no to both questions, quotes the places
//  as proof, and says what the name is according to which source: what
//  the user said it is, how the document uses it, and whose name the
//  document's title line gives.
//

import Foundation

nonisolated enum SelfCheck {

    /// How many places of the answer before one check quotes.
    static let maximumPlaces = 20

    // MARK: - The question

    /// What a message asks about a name in the answer before.
    struct Request: Equatable {
        /// "Was it recognised / written / reproduced correctly?"
        var asksRecognised = false
        /// "Was a word attached to the name?"
        var asksAttached = false
        /// The second was asked before the first.
        var attachedFirst = false
        /// The message also says to check the answer ("Prüfe deine
        /// vorherige Antwort ..."), or names it ("in deiner Antwort").
        var namesTheAnswer = false
    }

    /// The request in `message`, or nil when it asks for something else as
    /// well: every sentence has to ask how the name was written, ask for
    /// a check of the answer, ask for proof, or thank.
    static func request(in message: String) -> Request? {
        var request = Request()
        for sentence in NameCheck.sentences(in: message) {
            let lower = sentence.lowercased().replacingOccurrences(of: "’", with: "'")
            let attached = matches(lower, attachedWords)
            let recognised = !attached && matches(lower, recognisedWords)
            // About a name or a term: "Did you get that right?" asks about
            // the whole answer (`DocumentCheck`).
            let aboutName = matches(lower, nameWords) || !QuotedSpans.outermost(in: sentence).isEmpty
                || NameCheck.mentionedName(in: sentence, source: nil, knownNames: []) != nil
            if aboutName, attached || recognised {
                if attached, !request.asksAttached {
                    request.asksAttached = true
                    request.attachedFirst = !request.asksRecognised
                }
                if recognised { request.asksRecognised = true }
                if matches(lower, answerWords) { request.namesTheAnswer = true }
                continue
            }
            switch DocumentCheck.role(ofSentence: sentence) {
            case .check: request.namesTheAnswer = true
            case .support, .thanks: break
            case .none: return nil
            }
        }
        return request.asksRecognised || request.asksAttached ? request : nil
    }

    // MARK: - The name

    /// The name a check is about.
    struct Subject: Equatable {
        /// As the user wrote it, or as the document or the answer has it
        /// when the user never wrote it.
        let name: String
        /// What the user says it is, if they said so.
        let stated: NameCheck.Stated?
        /// The user's sentence that says so.
        let statedSentence: String?
        /// Written by the user, in this message or an earlier one.
        let fromUser: Bool
    }

    /// The name `message` asks about: one it quotes or names; else, for
    /// "mein Künstlername" and "der Name", the name the user said is
    /// theirs, the latest first; else the one the question before asked
    /// about; else the one the answer before is about.
    ///
    /// - Parameter earlierUserMessages: without attachment labels, the
    ///   oldest first.
    static func subject(of message: String, previousAnswer: String, earlierUserMessages: [String],
                        document: String?, knownNames: [String]) -> Subject? {
        // What the user said a name of theirs is, the latest first.
        var statements: [(name: String, kind: NameCheck.Stated, sentence: String)] = []
        for earlier in ([message] + earlierUserMessages.reversed()) {
            for sentence in NameCheck.sentences(in: earlier) {
                if let said = NameCheck.statedName(in: sentence) { statements.append((said.name, said.kind, sentence)) }
            }
        }
        func subject(_ name: String, fromUser: Bool) -> Subject {
            let typed = PictureAnswers.fold(name)
            let said = statements.first { PictureAnswers.fold($0.name) == typed }
            // The user's own writing of it, where they stated it.
            return Subject(name: said?.name ?? name, stated: said?.kind, statedSentence: said?.sentence,
                           fromUser: fromUser || said != nil)
        }
        // Quoted or named in the message itself.
        if let quoted = QuotedSpans.outermost(in: message).first(where: NameCheck.isName) {
            return subject(quoted, fromUser: true)
        }
        // "der Name Jonas von Halden", then words the answer has too,
        // then what the document or the word list knows as a name. In
        // that order: the document's line "Name: Jonas von Halden" makes
        // "Name Jonas" a phrase it knows.
        if let named = name(afterNameWordIn: message) ?? nameShared(by: message, and: previousAnswer)
            ?? NameCheck.mentionedName(in: message, source: document, knownNames: knownNames) {
            return subject(named, fromUser: true)
        }
        // "mein Künstlername": the one the user gave as that; "der Name":
        // the latest one they gave.
        let lower = message.lowercased()
        let wantsStage = matches(lower, NameCheck.stageWords)
        if let said = statements.first(where: { !wantsStage || $0.kind == .stageName }) ?? statements.first {
            return subject(said.name, fromUser: true)
        }
        // The name the question before was about.
        if let last = earlierUserMessages.last {
            let before = Array(earlierUserMessages.dropLast().reversed().prefix(1))
            if let asked = NameCheck.question(in: last, previousQuestions: before, source: document, knownNames: knownNames)?.name
                ?? NameCheck.mentionedName(in: last, source: document, knownNames: knownNames) {
                return subject(asked, fromUser: true)
            }
        }
        // What the answer says it is about.
        if let own = DocumentCheck.ownSubject(of: previousAnswer), NameCheck.isName(own) {
            return subject(own, fromUser: false)
        }
        return nil
    }

    /// The name that follows "der Name", "the name", "das Wort" in
    /// `message`: words with a capital, with "von" and the like between
    /// them. Nil when none follows ("an den Namen angehängt").
    static func name(afterNameWordIn message: String) -> String? {
        let tokens = DocumentFacts.wordTokens(in: message)
        for index in tokens.indices where matches(tokens[index].original, "^(?:" + nameNouns + ")$") {
            var run: [Int] = []
            var next = index + 1
            while next < tokens.count, run.count < 5,
                  message[tokens[next - 1].range.upperBound..<tokens[next].range.lowerBound].allSatisfy(\.isWhitespace),
                  tokens[next].original.first?.isUppercase == true
                    || (!run.isEmpty && TurnContext.nameParticles.contains(tokens[next].original.lowercased())) {
                run.append(next)
                next += 1
            }
            while let last = run.last, TurnContext.nameParticles.contains(tokens[last].original.lowercased()) { run.removeLast() }
            if let first = run.first, let last = run.last {
                return String(message[tokens[first].range.lowerBound..<tokens[last].range.upperBound])
            }
        }
        return nil
    }

    /// "Name", "Wort", "term" and the like, as one word.
    private static let nameNouns =
        #"namen?s?|künstlernamen?s?|bühnennamen?s?|begriffs?|worte?s?|bezeichnung|names?|terms?|words?|noms?|termes?|mots?|nombres?|términos?|palabras?|nomes?|termine|parola|termos?|palavras?|имя|имени|название|слово|термин|ім'я|імені|назва|όνομα|όρος|λέξη"#

    /// Two to five words of `message`, the first and the last with a
    /// capital, that `answer` has as well: "Jonas von Halden" in "Wurde
    /// der Name Jonas von Halden korrekt geschrieben?". The longest such
    /// run. One capitalized word alone is no name in German.
    static func nameShared(by message: String, and answer: String) -> String? {
        let tokens = DocumentFacts.wordTokens(in: message)
        func capitalized(_ index: Int) -> Bool { tokens[index].original.first?.isUppercase == true }
        // The first word of a sentence has its capital for that reason.
        func opensSentence(_ index: Int) -> Bool {
            index == 0 || message[tokens[index - 1].range.upperBound..<tokens[index].range.lowerBound].contains { ".!?:".contains($0) }
        }
        for length in stride(from: min(5, tokens.count), through: 2, by: -1) {
            for start in 0...(tokens.count - length) where capitalized(start) && capitalized(start + length - 1)
                && !opensSentence(start) && !matches(tokens[start].original, "^(?:" + nameNouns + ")$") {
                let range = tokens[start].range.lowerBound..<tokens[start + length - 1].range.upperBound
                let phrase = String(message[range])
                // One run of words: nothing but spaces between them.
                guard !phrase.contains(where: { ",.:;!?()".contains($0) }), NameCheck.isName(phrase),
                      !ranges(of: phrase, in: answer).isEmpty else { continue }
                return phrase
            }
        }
        return nil
    }

    // MARK: - The places

    /// One place of a text that has the name.
    struct Place: Equatable {
        /// The line of the answer (a long line's sentence), without its bullet.
        let line: String
        /// The name as that place writes it.
        let written: String
        /// What stands in quotes with the name and is not the name alone,
        /// a sentence or a passage of the document: the name with words
        /// glued to it.
        let glued: String?
        /// Those words.
        let extra: [String]
    }

    /// Where `name` stands in `text`, letter for letter whatever the
    /// capitals, accents, hyphens and spaces: "Igel the Lotti Rocker" is a
    /// place of "Igel-the-Lotti-Rocker", written differently.
    static func ranges(of name: String, in text: String) -> [Range<String.Index>] {
        func folded(_ character: Character) -> [Character] {
            String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                .filter { $0.isLetter || $0.isNumber }
        }
        let target = name.flatMap(folded)
        guard target.count >= 2 else { return [] }
        var letters: [Character] = []
        var positions: [String.Index] = []
        for index in text.indices {
            for character in folded(text[index]) {
                letters.append(character)
                positions.append(index)
            }
        }
        var result: [Range<String.Index>] = []
        var start = 0
        while start + target.count <= letters.count {
            defer { start += 1 }
            guard letters[start..<(start + target.count)].elementsEqual(target),
                  start == 0 || positions[start - 1] != positions[start] else { continue }
            let lower = positions[start]
            let upper = text.index(after: positions[start + target.count - 1])
            // Whole words, with nothing between them but what joins the
            // parts of a name.
            let before = lower > text.startIndex ? text[text.index(before: lower)] : " "
            let after = upper < text.endIndex ? text[upper] : " "
            guard !before.isLetter, !before.isNumber, !after.isLetter, !after.isNumber,
                  text[lower..<upper].allSatisfy({ $0.isLetter || $0.isNumber || joiners.contains($0) }) else { continue }
            result.append(lower..<upper)
            start += target.count - 1
        }
        return result
    }

    /// What may stand between the parts of one name.
    private static let joiners: Set<Character> = [" ", "-", "\u{2010}", "\u{2011}", "'", "’", "・", "·"]

    /// Every place of `answer` that has `name`, with what is glued to it.
    ///
    /// - Parameter document: the chat's documents. A quote that stands in
    ///   them is a passage of the document, not the name with words glued on.
    static func places(of name: String, in answer: String, document: String?) -> [Place] {
        let normalizedDocument = document.map { " " + DocumentFacts.normalizedForMatch($0) + " " }
        var result: [Place] = []
        for range in ranges(of: name, in: answer) {
            let written = String(answer[range])
            var glued: String?
            var extra: [String] = []
            if let quote = QuotedSpans.innermost(around: range, in: answer) {
                let quoted = String(answer[quote.inner]).trimmingCharacters(in: .whitespaces)
                let front = String(answer[quote.inner.lowerBound..<range.lowerBound])
                let back = String(answer[range.upperBound..<quote.inner.upperBound])
                let words = (front + " " + back).split(whereSeparator: \.isWhitespace).map(String.init)
                let inDocument = normalizedDocument?.contains(" " + DocumentFacts.normalizedForMatch(quoted) + " ") ?? false
                // A word or two and no punctuation: not a sentence.
                if (1...3).contains(words.count), !inDocument,
                   !(front + back).contains(where: { ",.:;!?()".contains($0) }) {
                    glued = quoted
                    extra = words
                }
            }
            result.append(Place(line: line(around: range, in: answer), written: written, glued: glued, extra: extra))
        }
        return result
    }

    /// The line of `text` that holds `range`, without its bullet; of a
    /// long paragraph, the sentence.
    private static func line(around range: Range<String.Index>, in text: String) -> String {
        let start = text[..<range.lowerBound].lastIndex(where: \.isNewline).map { text.index(after: $0) } ?? text.startIndex
        let end = text[range.upperBound...].firstIndex(where: \.isNewline) ?? text.endIndex
        let line = NameCheck.withoutBullet(String(text[start..<end]))
        guard line.count > 240 else { return line }
        let written = String(text[range])
        return DocumentCheck.sentences(in: line).first { $0.contains(written) } ?? line
    }

    // MARK: - The answer

    /// The app's own check of how a name stands in `previousAnswer`; nil
    /// when `question` asks for no such check, no name can be told, or the
    /// answer does not have the name and was not named in the question.
    ///
    /// - Parameters:
    ///   - earlierUserMessages: what the user wrote before, the oldest first.
    ///   - document: the chat's documents, nil or empty without one.
    ///   - knownNames: the user's word list.
    static func answer(for question: String, previousAnswer: String?, earlierUserMessages: [String],
                       document: String?, knownNames: [String], language: AppLanguage) -> String? {
        let asked = DocumentAnswers.withoutAttachmentLabel(question).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...600).contains(asked.count), let previous = previousAnswer, !previous.isEmpty,
              let request = request(in: asked) else { return nil }
        let earlier = earlierUserMessages.map { DocumentAnswers.withoutAttachmentLabel($0) }
        let source = document.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        guard let subject = subject(of: asked, previousAnswer: previous, earlierUserMessages: earlier,
                                    document: source, knownNames: knownNames) else { return nil }
        let name = subject.name
        let found = places(of: name, in: previous, document: source)
        guard !found.isEmpty || request.namesTheAnswer else { return nil }

        let phrases = Phrases.for(language)
        let quotes = PictureAnswers.Phrases.for(language)
        func fill(_ template: String, _ values: [String: String]) -> String {
            values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }
        func unique(_ items: [String]) -> [String] {
            items.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        }
        let quotedName = quotes.quote(name)
        var verdicts: [String] = []
        if found.isEmpty {
            verdicts.append(fill(phrases.notFound, ["name": quotedName]))
        } else {
            // What the answer wrote where it did not write the name alone
            // and as given.
            let wrong = unique(found.compactMap { $0.glued ?? ($0.written == name ? nil : $0.written) })
            let extra = unique(found.flatMap(\.extra))
            var recognised: String
            switch (wrong.isEmpty, subject.stated) {
            case (true, .stageName?): recognised = phrases.yesStage
            case (true, .name?): recognised = phrases.yesName
            case (true, nil): recognised = fill(phrases.yesTerm, ["name": quotedName])
            case (false, .stageName?): recognised = phrases.noStage
            case (false, .name?): recognised = phrases.noName
            case (false, nil): recognised = fill(phrases.noTerm, ["name": quotedName])
            }
            if wrong.isEmpty {
                recognised += " " + fill(subject.fromUser ? phrases.everywhereUser : phrases.everywherePlain, ["name": quotedName])
            } else {
                recognised += " " + fill(phrases.wrongForms, ["forms": wrong.map(quotes.quote).joined(separator: ", "),
                                                               "name": quotedName])
            }
            if let source {
                let written = unique(ranges(of: name, in: source).map { String(source[$0]) })
                if written.isEmpty {
                    recognised += " " + phrases.docMissing
                } else if let other = written.first(where: { $0 != name }) {
                    recognised += " " + fill(phrases.docDiffers, ["document": quotes.quote(other)])
                } else {
                    recognised += " " + phrases.docSame
                }
            }
            var attached = phrases.notAttached
            if !extra.isEmpty {
                attached = fill(phrases.attached, ["words": extra.map(quotes.quote).joined(separator: ", ")])
                // Where the glued words came from: the user's own sentence
                // that has the name and then those words.
                let glued = found.compactMap(\.glued).first ?? ""
                let sentences = ([asked] + earlier.reversed()).flatMap { NameCheck.sentences(in: $0) }
                if let origin = sentences.first(where: { $0.localizedCaseInsensitiveContains(glued) }), !glued.isEmpty {
                    attached += " " + fill(phrases.attachedFromMessage, ["sentence": quotes.quote(origin)])
                }
            }
            verdicts = request.attachedFirst ? [attached, recognised] : [recognised, attached]
        }
        var text = verdicts.joined(separator: "\n")

        // The proof: each place, as the answer has it.
        if !found.isEmpty {
            let lines = unique(found.map(\.line))
            text += "\n\n" + fill(phrases.listLead, ["count": String(lines.count)]) + "\n"
                + lines.prefix(maximumPlaces).map { "• " + quotes.quote($0) }.joined(separator: "\n")
            if lines.count > maximumPlaces {
                text += "\n" + fill(phrases.more, ["count": String(lines.count - maximumPlaces)])
            }
        }

        let bySource = roles(of: subject, document: source, phrases: phrases, quotes: quotes)
        if !bySource.isEmpty {
            text += "\n\n" + phrases.rolesLead + "\n" + bySource.map { "• " + $0 }.joined(separator: "\n")
        }
        return text
    }

    /// What the name is, each line with its source: what the user said it
    /// is, how the document uses it, and whose name the document's title
    /// line gives.
    private static func roles(of subject: Subject, document: String?, phrases: Phrases,
                              quotes: PictureAnswers.Phrases) -> [String] {
        func fill(_ template: String, _ values: [String: String]) -> String {
            values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }
        var roles: [String] = []
        if let stated = subject.stated, let sentence = subject.statedSentence {
            roles.append(fill(stated == .stageName ? phrases.roleStage : phrases.roleName, ["sentence": quotes.quote(sentence)]))
        }
        guard let document else { return roles }
        let entries = NameCheck.occurrences(of: subject.name, in: document)
        if !entries.isEmpty {
            // An entry under a heading says more than the document's own
            // subtitle: it has the place and the years.
            let example = (entries.first { $0.heading != nil } ?? entries[0]).text
            let values = ["count": String(entries.count), "line": quotes.quote(example)]
            if let kind = kind(of: subject.name, in: document, phrases: phrases) {
                roles.append(fill(phrases.roleDocumentKind, values.merging(["kind": kind]) { first, _ in first }))
            } else {
                roles.append(fill(phrases.roleDocument, values))
            }
        }
        if let person = DocumentSections.titleName(in: document),
           let line = document.components(separatedBy: "\n").map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { $0.hasPrefix(person) }) {
            let same = PictureAnswers.fold(person) == PictureAnswers.fold(subject.name)
            roles.append(fill(same ? phrases.rolePersonSame : phrases.rolePerson, ["line": quotes.quote(line)]))
        }
        return roles
    }

    /// What the document calls the thing the name names, when the same
    /// word stands in front of the name at every place: "Restaurant" in
    /// "Restaurant Igel-the-Lotti-Rocker". In the answer's language.
    static func kind(of name: String, in document: String, phrases: Phrases) -> String? {
        var found: Set<Int> = []
        let places = ranges(of: name, in: document)
        for range in places {
            let head = document[..<range.lowerBound]
            let lineStart = head.lastIndex(where: \.isNewline).map { document.index(after: $0) } ?? document.startIndex
            guard let word = document[lineStart..<range.lowerBound].split(whereSeparator: { !$0.isLetter }).last,
                  let index = kindWords.firstIndex(where: { matches(word.lowercased(), "^(?:" + $0 + ")$") }) else { return nil }
            found.insert(index)
        }
        guard found.count == 1, let index = found.first else { return nil }
        return [phrases.restaurant, phrases.hotel, phrases.cafe, phrases.company, phrases.band, phrases.school][index]
    }

    /// The words for a restaurant, a hotel, a café, a company, a band and
    /// a school, as documents in the app's languages write them.
    private static let kindWords: [String] = [
        #"restaurants?|restaurante|ristorante|ресторан\w*|εστιατόριο|レストラン|레스토랑|餐厅|餐廳|gasthaus|gasthof|lokal"#,
        #"hotels?|hôtel|отель|готель|ξενοδοχείο|ホテル|호텔|酒店|饭店|飯店"#,
        #"cafés?|cafe|caffè|кафе|καφέ|カフェ|카페|咖啡馆|咖啡店|咖啡廳"#,
        #"firma|unternehmen|company|société|entreprise|empresa|azienda|компани\w*|фирм\w*|компані\w*|εταιρεία|会社|회사|公司"#,
        #"band|gruppe|groupe|grupo|gruppo|banda|групп\w*|гурт\w*|συγκρότημα|バンド|밴드|乐队|樂隊"#,
        #"schule|school|école|escuela|scuola|escola|школ\w*|σχολείο|学校|학교|學校"#,
    ]

    // MARK: - Words

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "korrekt erkannt", "spelled correctly", "正しく認識": whether a
    /// name was taken, written or reproduced as it is.
    static let recognisedWords: String = {
        let de = #"(?:erkannt|geschrieben|wiedergegeben|übernommen|zitiert|buchstabiert|verwendet|genannt|erfasst|gelesen)"#
        let en = #"(?:recogni[sz]ed?|spelled|spelt|spell|written|write|wrote|reproduced?|quoted?|rendered|identified|captured|get|got)"#
        return [
            #"\b(?:korrekt|richtig|genau|exakt|fehlerfrei|unverändert|falsch)\b(?:\s+\S+){0,2}\s+"# + de + #"\b"#,
            #"\b"# + de + #"\b(?:\s+\S+){0,2}\s+(?:korrekt|richtig|fehlerfrei|falsch)\b"#,
            #"\b"# + en + #"\b(?:\s+\S+){0,6}\s+(?:correctly|right|accurately|exactly|properly|wrong)\b"#,
            #"\b(?:correctly|accurately|exactly|properly|wrongly)\s+"# + en + #"\b"#,
            #"\b(?:correctement|bien|exactement|mal)\s+(?:reconnu|écrit|orthographié|reproduit|repris|cité|identifié)\w*"#,
            #"\b(?:reconnu|écrit|orthographié|reproduit|repris|cité|identifié)\w*\s+(?:correctement|exactement)\b"#,
            #"\b(?:reconocid|escrit|reproducid|citad|identificad|reconociste|escribiste)\w*(?:\s+\S+){0,3}\s+(?:correctamente|bien|mal)\b"#,
            #"\b(?:correctamente|bien)\s+(?:reconocid|escrit|reproducid|citad|identificad)\w*"#,
            #"\b(?:riconosciut|scritt|riportat|citat|identificat)\w*(?:\s+\S+){0,3}\s+(?:correttamente|bene|male)\b"#,
            #"\b(?:correttamente|bene)\s+(?:riconosciut|scritt|riportat|citat|identificat)\w*"#,
            #"\b(?:reconhecid|escrit|reproduzid|citad|identificad|reconheceu|escreveu)\w*(?:\s+\S+){0,3}\s+(?:corretamente|bem|certo|errado)\b"#,
            #"\b(?:corretamente|bem)\s+(?:reconhecid|escrit|reproduzid|citad|identificad)\w*"#,
            #"(?:правильно|верно|корректно|точно|неправильно)\s+(?:\S+\s+){0,2}(?:распознан|написан|передан|воспроизвед|указан|определ[её]н|распознал|написал|понял)\w*"#,
            #"(?:распознан|написан|передан|воспроизвед|указан|определ[её]н)\w*\s+(?:\S+\s+){0,2}(?:правильно|верно|корректно|точно)"#,
            #"(?:правильно|вірно|коректно|точно|неправильно)\s+(?:\S+\s+){0,2}(?:розпізнан|написан|передан|відтворен|вказан|визначен|розпізнав|написав|зрозумів)\w*"#,
            #"(?:розпізнан|написан|передан|відтворен|вказан|визначен)\w*\s+(?:\S+\s+){0,2}(?:правильно|вірно|коректно|точно)"#,
            #"(?:σωστά|ορθά|ακριβώς|λάθος)\s+(?:\S+\s+){0,2}(?:αναγνωρίστηκε|γράφτηκε|αποδόθηκε|αναφέρθηκε|μεταφέρθηκε|αναγνώρισες|έγραψες)"#,
            #"(?:αναγνωρίστηκε|γράφτηκε|αποδόθηκε|αναφέρθηκε|μεταφέρθηκε|αναγνώρισες|έγραψες)\s+(?:\S+\s+){0,3}(?:σωστά|ορθά|ακριβώς)"#,
            #"(?:正しく|正確に|間違って)(?:認識|表記|記載|書|再現|引用)"#,
            #"(?:올바르게|정확하게|정확히|제대로|잘못)\s*(?:인식|표기|작성|기재|인용|쓰|썼|적)"#,
            #"(?:正确|正確|准确|準確|错误|錯誤)(?:地)?(?:识别|識別|辨识|辨識|书写|書寫|写|寫|引用|转述|轉述|拼写|拼寫)"#,
            #"(?:识别|識別|辨识|辨識|认|認|写|寫|拼写|拼寫|串)(?:得|啱)?(?:正确|正確|对|對|啱|唔啱|不对|不對)"#,
        ].joined(separator: "|")
    }()

    /// "ein zusätzliches Wort angehängt", "an extra word", "余分な語":
    /// whether something was glued to the name.
    static let attachedWords: String = [
        #"\b(?:zusätzliche[sn]?|weitere[sn]?|fremde[sn]?|überflüssige[sn]?|ein|irgendein)\s+(?:wort|wörter)\b.*\b(?:angehängt|hinzugefügt|angefügt|ergänzt|drangehängt|eingefügt|angehangen|dazugeschrieben|hinzugekommen)"#,
        #"\b(?:angehängt|hinzugefügt|angefügt|drangehängt|angehangen)\b.*\b(?:wort|wörter)\b"#,
        #"\b(?:wort|wörter|etwas)\b(?:\s+\S+){0,4}\s+(?:angehängt|hinzugefügt|angefügt|drangehängt|angehangen)\b"#,
        #"\b(?:an|extra|additional|another|a stray|any)\s+(?:extra\s+|additional\s+)?words?\b.*\b(?:added|appended|attached|tacked|stuck|glued)\b"#,
        #"\b(?:add|added|append|appended|attach|attached|tack|tacked|glued)\b.*\b(?:words?|anything|something)\b"#,
        #"\b(?:extra|additional|stray)\s+words?\b"#,
        #"\bmots?\s+(?:supplémentaires?|en plus|de trop)\b|\b(?:ajouté|accolé|attaché|collé)\w*\b.*\bmots?\b|\bmots?\b.*\b(?:ajouté|accolé|attaché|collé)\w*"#,
        #"\bpalabras?\s+(?:adicional\w*|extra|de más|sobrante)\b|\b(?:añadi|agreg|adjunt|peg)\w+\b.*\bpalabras?\b|\bpalabras?\b.*\b(?:añadi|agreg|adjunt|peg)\w+"#,
        #"\bparol[ae]\s+(?:in più|aggiuntiv\w+|extra|di troppo)\b|\b(?:aggiunt|attaccat|accodat)\w+\b.*\bparol[ae]\b|\bparol[ae]\b.*\b(?:aggiunt|attaccat|accodat)\w+"#,
        #"\bpalavras?\s+(?:adicional|adicionais|extra|a mais|sobrando)\b|\b(?:adicion|acrescent|anex|col)\w+\b.*\bpalavras?\b|\bpalavras?\b.*\b(?:adicionad|acrescentad|anexad|colad)\w+"#,
        #"(?:лишн\w+|дополнительн\w+|посторонн\w+)\s+слов\w*|(?:добавлен|приписан|присоединен|прикреплен|добавил|приписал)\w*\s+(?:\S+\s+){0,3}слов\w*|слов\w*\s+(?:\S+\s+){0,3}(?:добавлен|приписан|присоединен|прикреплен)\w*"#,
        #"(?:зайв\w+|додатков\w+|сторонн\w+)\s+слов\w*|(?:додан|приписан|приєднан|прикріплен|додав|приписав)\w*\s+(?:\S+\s+){0,3}слов\w*|слов\w*\s+(?:\S+\s+){0,3}(?:додан|приписан|приєднан|прикріплен)\w*"#,
        #"(?:επιπλέον|πρόσθετη|παραπανίσια|περιττή)\s+λέξη|λέξη\s+(?:\S+\s+){0,3}(?:προστέθηκε|προσαρτήθηκε|κολλήθηκε)|(?:προστέθηκε|προσαρτήθηκε|κολλήθηκε|πρόσθεσες)\s+(?:\S+\s+){0,3}λέξη"#,
        #"(?:余分な|余計な|追加の|不要な)(?:単語|言葉|語)|(?:単語|言葉|語)(?:が|を|は)?[^。？?]{0,12}(?:付け加え|追加|付加|くっつ|付い)"#,
        #"(?:추가|불필요한|여분의|다른)\s*(?:단어|낱말)|(?:단어|낱말)(?:가|이|를|을)?\s*[^.?]{0,12}(?:붙|추가|덧붙)"#,
        #"(?:多余|多餘|额外|額外)的?(?:词|詞|字|单词|單詞)|(?:加上|附加|添加|多加|加咗|黐咗|多咗)[^。？?]{0,8}(?:词|詞|字|单词|單詞)"#,
    ].joined(separator: "|")

    /// A name or a term, as what the question is about.
    static let nameWords =
        NameCheck.ownNameWords + #"|\bnamen?s?\b|\bbegriff\w*|\bbezeichnung\w*|\bschreibweise\b|\bterm\b|\bspelling\b|\bnoms?\b|\bterme\b|\bnombres?\b|\btérmino\b|\bnomes?\b|\btermine\b|\btermo\b|\bимя\b|\bимени\b|\bназвани\w*|\bтермин\w*|ім'я|\bімені\b|\bназв\w+|όνομα\w*|\bόρο\w*|名前|名称|用語|이름|용어|名字|名稱|术语|術語|個名"#

    /// The answer before, named in the sentence itself.
    private static let answerWords =
        #"\b(?:antwort|answer|reply|response|réponse|respuesta|risposta|resposta)\b|ответ|відповід|απάντηση|回答|回覆|답변|答案"#
}
