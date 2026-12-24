//
//  StatementSources.swift
//  AIGoodbye
//
//  "Ordne jede einzelne Aussage genau einer Quelle zu: Screenshot, meine
//  Nachrichten, Dokument oder Sprachmodell": which source each statement
//  of the chat's answers rests on, and what decided it.
//
//  Until 4.0 a statement counted as from a source when one of its names
//  or numbers stood there, the document before the user's messages. With a
//  chef's CV in the chat that named a restaurant after the user's stage
//  name, the app's own "Du sagst, „Igel-the-Lotti-Rocker“ ist dein
//  Künstlername." was given to the document, because the name is in it,
//  though the sentence restates the user's message. "In der Ortsliste der
//  App steht „Igel-the-Lotti-Rocker“ nicht." and "„Igel-the-Lotti-Rocker“
//  steht in deiner Wortliste als Name." were given to the document too;
//  they come from the app's list of places and from the user's word list,
//  which are none of the four sources asked for. Quotes were cut at 140
//  characters although the request said to cut none, and the heading spoke
//  of "the answer before" when every answer was sorted.
//
//  The evidence now has an order, and each line says which evidence
//  decided:
//  1. A sentence the app made from its list of places or the user's word
//     list is called that, as a fifth kind beside the four sources.
//  2. A sentence that restates what the user wrote is the user's
//     messages', wherever else its names stand.
//  3. A word-for-word quote belongs to the source it stands in.
//  4. Otherwise the source with most of the sentence's names and numbers.
//  5. With none, the language model's wording, or the app's own.
//

import Foundation

nonisolated enum StatementSources {

    /// How many statements one answer of the app lists. A chat of thirty
    /// answers would otherwise fill the screen many times over; what does
    /// not fit is counted and said.
    static let maximumStatements = 60

    /// One answer of the chat.
    struct Answer: Equatable {
        /// Its place among the chat's answers, from 1.
        let number: Int
        let text: String
        /// The app wrote it, not the model.
        let byApp: Bool
        /// It is about earlier answers (a check of one, their sources):
        /// its own findings are the app's, whatever names they mention.
        let aboutAnswers: Bool

        init(number: Int, text: String, byApp: Bool, aboutAnswers: Bool = false) {
            self.number = number
            self.text = text
            self.byApp = byApp
            self.aboutAnswers = aboutAnswers
        }
    }

    /// What the answers can rest on.
    struct Material {
        /// What the user wrote before the question, each message without
        /// its attachment label.
        let userMessages: [String]
        /// The chat's documents, nil without one.
        let documentText: String?
        /// The recognized text of the chat's picture, nil without one.
        let pictureText: String?
    }

    /// Where a statement comes from.
    enum Source: Equatable {
        case screenshot, messages, document, model
        /// None of the four: the app's list of places, the user's word
        /// list, or the app's own finding.
        case placeList, wordList, app
    }

    /// One statement's source and the evidence for it, as a sentence part.
    struct Verdict: Equatable {
        let source: Source
        let basis: String
    }

    // MARK: - The answer

    /// Each statement of `sorted` with its source and what decided it.
    ///
    /// - Parameters:
    ///   - chat: every answer of the chat, the oldest first. A statement
    ///     that quotes an earlier answer is told from one that quotes the
    ///     document.
    ///   - sorted: the answers to go through, each one of `chat`.
    ///   - all: every answer was asked for, not only the one before.
    static func answer(sorted: [Answer], chat: [Answer], all: Bool, material: Material,
                       language: AppLanguage) -> String {
        let quotes = PictureAnswers.Phrases.for(language)
        let old = PictureAnswers.StatementPhrases.for(language)
        let phrases = Phrases.for(language)
        var lines: [String] = []
        var total = 0
        for answer in sorted {
            for statement in PictureAnswers.statements(in: answer.text) {
                total += 1
                guard lines.count < maximumStatements else { continue }
                let found = verdict(for: statement, in: answer, chat: chat, material: material, language: language)
                let label: String
                switch found.source {
                case .screenshot: label = old.screenshot
                case .messages: label = old.messages
                case .document: label = old.document
                case .model: label = old.model
                case .placeList: label = phrases.noneOfFour.replacingOccurrences(of: "{source}", with: phrases.placeList)
                case .wordList: label = phrases.noneOfFour.replacingOccurrences(of: "{source}", with: phrases.wordList)
                case .app: label = phrases.noneOfFour.replacingOccurrences(of: "{source}", with: phrases.appItself)
                }
                let prefix = sorted.count > 1 ? old.answerLabel.replacingOccurrences(of: "{n}", with: String(answer.number)) + ": " : ""
                // The statement whole: a quote cut short cannot be checked.
                lines.append("• " + prefix + quotes.quote(withoutMarks(statement)) + " → " + label + " (" + found.basis + ")")
            }
        }
        guard !lines.isEmpty else {
            let sources = PictureAnswers.SourcePhrases.for(language)
            return sources.nothingToCheck.replacingOccurrences(of: "{where}", with: sources.wherePicture) + "\n\n" + quotes.fromApp
        }
        var text = (all ? phrases.introAll : phrases.introOne) + "\n" + lines.joined(separator: "\n")
        if total > lines.count {
            text += "\n" + phrases.more.replacingOccurrences(of: "{count}", with: String(total - lines.count))
        }
        return text + "\n\n" + phrases.method + "\n\n" + quotes.fromApp
    }

    // MARK: - One statement

    /// The source of one statement, by the order of evidence above.
    static func verdict(for statement: String, in answer: Answer, chat: [Answer], material: Material,
                        language: AppLanguage) -> Verdict {
        let quotes = PictureAnswers.Phrases.for(language)
        let old = PictureAnswers.StatementPhrases.for(language)
        let phrases = Phrases.for(language)
        let lower = statement.lowercased()

        // 1. The app's own lists, each named as what it is. Not in an
        // answer about earlier answers: there such a sentence is a quote.
        if answer.byApp, !answer.aboutAnswers {
            let place = lower.range(of: placeListWords, options: .regularExpression) != nil
            let word = lower.range(of: wordListWords, options: .regularExpression) != nil
            // "... weder die Ortsliste der App noch deine Wortliste noch
            // das Dokument": what the app concluded from several of them.
            if place || word, (place && word) || lower.range(of: documentWords, options: .regularExpression) != nil {
                return Verdict(source: .app, basis: phrases.basisConclusion)
            }
            if place { return Verdict(source: .placeList, basis: phrases.basisPlaceList) }
            if word { return Verdict(source: .wordList, basis: phrases.basisWordList) }
        }

        let passages = QuotedSpans.outermost(in: statement).filter(isPassage)
        // An answer about earlier answers quotes them: the document's
        // line where it quotes the document, else the answer it quotes.
        if answer.aboutAnswers {
            if let found = quoted(passages, in: material, phrases: phrases) { return found }
            for passage in passages {
                if let earlier = chat.last(where: { $0.number < answer.number && $0.text.contains(passage) }) {
                    return Verdict(source: .app,
                                   basis: phrases.quoteOfAnswer.replacingOccurrences(of: "{n}", with: String(earlier.number)))
                }
            }
            return Verdict(source: .app, basis: phrases.basisApp)
        }

        // 2. What the user wrote, said again.
        if let said = restated(statement, byApp: answer.byApp, userMessages: material.userMessages) {
            return Verdict(source: .messages, basis: phrases.basisSaid.replacingOccurrences(of: "{sentence}", with: quotes.quote(said)))
        }

        // 3. A word-for-word quote, or the whole statement word for word.
        if let found = quoted(passages + (isPassage(statement) ? [statement] : []), in: material, phrases: phrases) {
            return found
        }

        // 4. Where most of its names and numbers stand.
        let items = PictureAnswers.checkableItems(in: statement)
        func held(_ text: String?) -> [String] {
            guard let text else { return [] }
            return items.filter { PictureAnswers.occurrence(of: $0, in: text) != nil }
        }
        let candidates: [(source: Source, items: [String], basis: String)] = [
            (.screenshot, held(material.pictureText), old.basisPicture),
            (.document, held(material.documentText), old.basisDocument),
            (.messages, held(material.userMessages.joined(separator: "\n")), old.basisMessages),
        ]
        // The first of those that hold most: screenshot, document, messages.
        if let most = candidates.map(\.items.count).max(), most > 0,
           let winner = candidates.first(where: { $0.items.count == most }) {
            var basis = winner.basis.replacingOccurrences(of: "{item}", with: quotes.quote(winner.items[0]))
            // Said as well: a source that holds as many (the order
            // decided), or one that holds something this one does not.
            for other in candidates where other.source != winner.source {
                let item = other.items.count == most ? other.items.first : other.items.first { !winner.items.contains($0) }
                guard let item else { continue }
                basis += "; " + other.basis.replacingOccurrences(of: "{item}", with: quotes.quote(item))
            }
            return Verdict(source: winner.source, basis: basis)
        }

        // 5. Nothing of it anywhere.
        return answer.byApp ? Verdict(source: .app, basis: phrases.basisApp) : Verdict(source: .model, basis: old.basisNone)
    }

    /// A statement that is one quotation and nothing else, without its
    /// marks: it is put in quotation marks again when it is listed.
    static func withoutMarks(_ statement: String) -> String {
        let whole = QuotedSpans.spans(in: statement).first { $0.depth == 0 }
        guard let whole, whole.outer == statement.startIndex..<statement.endIndex else { return statement }
        return String(statement[whole.inner]).trimmingCharacters(in: .whitespaces)
    }

    /// Long enough to be a passage and not a name: three words, or for a
    /// script without spaces eight characters.
    private static func isPassage(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
        return words.count >= 3 || (words.count == 1 && text.count >= 8 && text.unicodeScalars.contains { $0.value >= 0x2E80 })
    }

    /// The source the first of `passages` stands in word for word.
    private static func quoted(_ passages: [String], in material: Material, phrases: Phrases) -> Verdict? {
        let document = material.documentText.map { " " + DocumentFacts.normalizedForMatch($0) + " " }
        let picture = material.pictureText.map { " " + DocumentFacts.normalizedForMatch($0) + " " }
        let messages = " " + DocumentFacts.normalizedForMatch(material.userMessages.joined(separator: "\n")) + " "
        for passage in passages {
            let wanted = " " + DocumentFacts.normalizedForMatch(passage) + " "
            guard wanted.count > 4 else { continue }
            if picture?.contains(wanted) == true { return Verdict(source: .screenshot, basis: phrases.quoteInPicture) }
            if document?.contains(wanted) == true { return Verdict(source: .document, basis: phrases.quoteInDocument) }
            if messages.contains(wanted) { return Verdict(source: .messages, basis: phrases.quoteInMessages) }
        }
        return nil
    }

    /// The user's sentence that `statement` says again, if it does: one
    /// of the app's own "Du sagst, ..." sentences, or a sentence nearly
    /// all of whose words are the statement's. What the user asked is not
    /// something they said.
    static func restated(_ statement: String, byApp: Bool, userMessages: [String]) -> String? {
        let said = userMessages.reversed().flatMap { NameCheck.sentences(in: $0) }
            .filter { !TurnContext.isQuestionLike($0) }
        // "Du sagst, „X“ ist dein Künstlername.", as `NameCheck` writes it
        // in every app language: the sentence that says X is theirs.
        if byApp, let name = reportedName(in: statement) {
            let typed = PictureAnswers.fold(name)
            if let sentence = said.first(where: { NameCheck.statedName(in: $0).map { PictureAnswers.fold($0.name) == typed } ?? false }) {
                return sentence
            }
        }
        let own = Set(MemoryText.terms(of: statement))
        guard own.count >= 3 else { return nil }
        for sentence in said {
            let theirs = Set(MemoryText.terms(of: sentence))
            // What the sentence says besides its names and numbers has to
            // be in the statement: a line of the document with the user's
            // stage name in it says the name again, not what they said.
            let names = Set(PictureAnswers.checkableItems(in: sentence).flatMap { MemoryText.terms(of: $0) })
            let words = theirs.subtracting(names)
            guard theirs.count >= 3, !words.isEmpty, words.isSubset(of: own) else { continue }
            let shared = Double(own.intersection(theirs).count)
            if shared / Double(theirs.count) >= 0.8 || shared / Double(own.count) >= 0.8 { return sentence }
        }
        return nil
    }

    /// X of "Du sagst, „X“ ist dein Künstlername." in any app language.
    private static func reportedName(in statement: String) -> String? {
        for verdict in NameCheck.verdicts.values {
            for template in [verdict.statedStageName, verdict.statedName] {
                let parts = template.components(separatedBy: "{name}")
                guard parts.count == 2, statement.hasPrefix(parts[0]), statement.hasSuffix(parts[1]),
                      statement.count > parts[0].count + parts[1].count else { continue }
                return String(statement.dropFirst(parts[0].count).dropLast(parts[1].count))
            }
        }
        return nil
    }

    // MARK: - Words

    /// The app's list of places, as its answers name it.
    static let placeListWords =
        #"ortsliste|ortsverzeichnis|list of places|place list|liste de lieux|liste des lieux|lista de lugares|elenco di luoghi|elenco dei luoghi|список мест|списке мест|списка мест|список місць|списку місць|λίστα τόπων|λίστα των τόπων|地名リスト|장소 목록|지명 목록|地点列表|地點列表|地名列表|地名清單|地名列表"#

    /// The document, as its answers name it.
    static let documentWords = #"dokument|document|документ|έγγραφο|書類|文書|문서|文档|文件"#

    /// The user's word list, as its answers name it.
    static let wordListWords =
        #"wortliste|word list|liste de mots|lista de palabras|elenco di parole|lista de palavras|список слов|списке слов|списка слов|список слів|списку слів|λίστα λέξεων|λίστα λέξεών|単語リスト|단어 목록|词汇表|詞彙表|词语列表|詞語清單|字詞列表"#
}
