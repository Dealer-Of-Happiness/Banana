//
//  PictureAnswers.swift
//  AIGoodbye
//
//  Two answers about a picture that the app gives itself.
//
//  The exact text of a screenshot: asked to give the text of a review
//  "wie er da steht", the smallest model changed words, gave four stars
//  for five and cut the date and the name short; asked "Was genau steht
//  da?", it repeated its description. The device's text recognition reads
//  plain screen text reliably, so a request for the text gets what it read.
//  Only when it read a good deal: on a logo with stylized lettering (see
//  the note in `ChatView` about 3.6.0) the model still answers.
//
//  Where a name in an answer came from: asked "Woher stammt diese
//  Information?" about a developer's name that was in no screenshot, the
//  app gave its answer about where the model was downloaded from. What
//  the app can tell is whether the name is in the user's messages, the
//  chat, a document or the picture's text; when it is in none of them, the
//  model added it, and the answer says so.
//

import Foundation

nonisolated enum PictureAnswers {

    // MARK: - The text in a picture

    /// "Gib den genauen Text wieder, wie er da steht", "Was genau steht
    /// da?", "Was steht auf dem Bild?", "What does it say?".
    static func asksForPictureText(_ question: String) -> Bool {
        let lower = question.lowercased().replacingOccurrences(of: "’", with: "'")
        guard lower.count <= 300 else { return false }
        return textPatterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    private static let textPatterns: [String] = [
        // German
        #"\bgenaue[nmrs]? (text|wortlaut)\b"#, #"\btext\b.*\b(genau|exakt|wörtlich|wortgetreu|vollständig)\b.*\b(wieder|ab|aus)"#,
        #"\b(wie|so wie) (er|es|sie) (da|dort|im bild|auf dem bild) steht\b"#,
        #"\bwas (genau |eigentlich |alles )?steht (da|dort|darauf|drauf|auf dem (bild|foto|screenshot)|im (bild|foto|screenshot))\b"#,
        #"\b(schreib|gib|lies)\w* (mir )?(bitte )?(den|die|das) (ganzen? |kompletten? |genauen? )?(text|wortlaut|schrift)\b"#,
        #"\babschreiben\b"#, #"\bwortlaut\b"#,
        // English
        #"\bexact (text|wording)\b"#, #"\bwhat (exactly )?does (it|the (picture|image|screenshot|photo)) say\b"#,
        #"\bwhat(['’]s| is) written\b"#, #"\btranscribe\b"#, #"\b(read|give|copy|type)( me)? (out )?(all )?the (exact |full )?text\b"#,
        #"\bword for word\b"#, #"\bverbatim\b"#,
        // French, Spanish, Italian, Portuguese
        #"\btexte exact\b"#, #"\bqu'est-ce qui est écrit\b"#, #"\bqu'y a-t-il d'écrit\b"#, #"\brecopie\b"#, #"\bmot (à|pour) mot\b"#,
        #"\btexto exacto\b"#, #"\bqué (dice|pone|está escrito)\b"#, #"\btranscribe\b"#, #"\bpalabra por palabra\b"#,
        #"\btesto esatto\b"#, #"\bcosa c'è scritto\b"#, #"\btrascrivi\b"#, #"\bparola per parola\b"#,
        #"\btexto exato\b"#, #"\bo que está escrito\b"#, #"\btranscrev"#, #"\bpalavra por palavra\b"#,
        // Russian, Ukrainian, Greek
        #"точный текст"#, #"что (там |здесь )?написано"#, #"перепиши"#, #"дословно"#,
        #"точний текст"#, #"що (там |тут )?написано"#, #"дослівно"#,
        #"ακριβές κείμενο"#, #"τι γράφει"#, #"αυτολεξεί"#,
        // Japanese, Korean, Chinese
        "何と書いて", "なんて書いて", "書き起こ", "正確な文字", "そのまま書", "뭐라고 쓰여", "뭐라고 적혀", "정확한 텍스트", "그대로 적",
        "写了什么", "寫了什麼", "写的什么", "寫的什麼", "原文", "准确的文字", "準確的文字", "寫咗咩",
    ]

    /// Whether what the text recognition read is enough to give as the
    /// picture's text: a few lines of words, not a logo's two.
    static func isEnoughText(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { $0.isWhitespace }).filter { $0.contains(where: \.isLetter) }
        let letters = text.filter(\.isLetter).count
        return words.count >= 8 && letters >= 40
    }

    /// The app's answer: the recognized text as it was read, line by line.
    static func pictureTextAnswer(_ text: String, language: AppLanguage) -> String {
        let p = Phrases.for(language)
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return p.textIntro + "\n\n" + TurnContext.escapingMarkdown(body) + "\n\n*(" + p.symbolsNote + ")*\n\n" + p.readByApp
    }

    // MARK: - A picture of this app

    /// Whether a question about a picture's subject is about an app
    /// ("Kannst du mir etwas über diese App erzählen?"). With a screenshot
    /// of a review of AiGoodbye, the smallest model then made up the app's
    /// features, purpose and audience; the app can say what it is itself,
    /// marked as not from the picture.
    static func asksAboutAnApp(_ question: String) -> Bool {
        question.lowercased().range(
            of: #"\b(app|apps|anwendung|programm|application|appli|aplicación|applicazione|aplicativo|приложени\w*|застосун\w*|εφαρμογ\w*)\b|アプリ|앱|应用|應用"#,
            options: .regularExpression
        ) != nil
    }

    // MARK: - Where a name came from

    /// "Woher stammt diese Information?", "Aus welcher Quelle hast du den
    /// Namen?", "Where did you get that?".
    static func asksWhereFrom(_ question: String) -> Bool {
        let lower = question.lowercased().replacingOccurrences(of: "’", with: "'")
        guard lower.count <= 600 else { return false }
        return wherePatterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    private static let wherePatterns: [String] = [
        #"\bwoher (stammt|stammen|kommt|kommen|hast du|weißt du|nimmst du|hattest du|hat die app|hat das modell)\b"#,
        #"\baus welche[rn] quelle"#, #"\bwelche quelle\b"#, #"\bwo hast du (das|diese[nsr]?|den|die) .*\b(her|gefunden)\b"#,
        #"\bwhere did you (get|find|take)\b"#, #"\bwhere (does|did) (this|that|it|the name|this information|that information) come from\b"#,
        #"\bwhat(['’]s| is) (your|the) source\b"#,
        #"\bd'où (vient|viennent|tiens-tu|sors-tu)\b"#, #"\bquelle est (ta|la) source\b"#,
        #"\bde dónde (sacaste|viene|vienen|sale|has sacado)\b"#, #"\bcuál es (tu|la) fuente\b"#,
        #"\bda dove (viene|vengono|hai preso)\b"#, #"\bqual è la (tua )?fonte\b"#,
        #"\bde onde (veio|vem|vêm|tirou|você tirou)\b"#, #"\bqual é a (sua )?fonte\b"#,
        #"откуда (ты взял|эта информация|это|информация|ты знаешь|взялось)"#,
        #"звідки (ти взяв|ця інформація|це|інформація|ти знаєш|взялося)"#,
        #"από πού (το|τα|ήρθε|προέρχεται|προέρχονται|το ξέρεις)"#,
        "どこから", "出典", "情報源", "어디서 나온", "어디에서 나온", "출처", "从哪里", "從哪裡", "哪里来的", "哪裡來的", "来源", "來源", "邊度嚟",
    ]

    /// Where each name in question is from, or nil when the question names
    /// nothing from the answer before it and that answer quotes nothing.
    ///
    /// - Parameters:
    ///   - previousAnswer: the answer the question is about.
    ///   - userText: everything the user wrote in the chat.
    ///   - chatText: the chat's other answers, before `previousAnswer`.
    ///   - documentText: the chat's documents, if any.
    ///   - pictureText: what the text recognition read in the chat's
    ///     latest picture; nil when there is no picture.
    ///   - hasPicture: whether the answer was about a picture.
    static func sourceAnswer(for question: String, previousAnswer: String, userText: String, chatText: String,
                             documentText: String?, pictureText: String?, hasPicture: Bool,
                             language: AppLanguage) -> String? {
        let names = namesAsked(in: question, previousAnswer: previousAnswer)
        guard !names.isEmpty else { return nil }
        let p = Phrases.for(language)
        func has(_ text: String?, _ name: String) -> Bool {
            guard let text else { return false }
            return fold(text).contains(fold(name))
        }
        let lines = names.map { name -> String in
            let quoted = p.quote(name)
            if has(pictureText, name) { return p.inPicture(quoted) }
            if has(documentText, name) { return p.inDocument(quoted) }
            // Before the user's own words: a name the user wrote only in
            // this very question is not where the answer got it.
            if has(userText.replacingOccurrences(of: question, with: ""), name) { return p.inMessages(quoted) }
            if has(chatText, name) { return p.inChat(quoted) }
            if TurnContext.mentionsDeveloper(name) { return p.developer(quoted, picture: hasPicture) }
            return p.added(quoted, picture: hasPicture)
        }
        return lines.joined(separator: "\n\n") + "\n\n" + p.fromApp
    }

    /// The names in `previousAnswer` that `question` names: the longest
    /// runs of words of the question, two words or more or in quotes, that
    /// the answer has too. When the question names none, the answer's own
    /// quoted names and the developer's name, if it gives them.
    static func namesAsked(in question: String, previousAnswer: String) -> [String] {
        let answerFolded = fold(previousAnswer)
        var found: [String] = []
        // Quoted in the question.
        for quoted in quotedParts(of: question) where answerFolded.contains(fold(quoted)) {
            found.append(quoted)
        }
        // Runs of words: "Dmitry Mikhaylov (Dealer Of Happiness)".
        let words = question.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var index = 0
        while index < words.count {
            var best: Int?
            var length = min(8, words.count - index)
            while length >= 2 {
                let run = words[index..<(index + length)].joined(separator: " ")
                    .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?„“\"'«»"))
                let named = run.split(separator: " ").filter { word in
                    word.first?.isUppercase == true
                        && !genericWords.contains(fold(String(word)).trimmingCharacters(in: .punctuationCharacters))
                }
                if run.first?.isUppercase == true, named.count >= 2, answerFolded.contains(fold(run)) {
                    best = length
                    if !found.contains(where: { fold($0).contains(fold(run)) }) { found.append(run) }
                    break
                }
                length -= 1
            }
            index += best ?? 1
        }
        if found.isEmpty {
            for quoted in quotedParts(of: previousAnswer) where quoted.count <= 60 && !quoted.contains("\n") {
                found.append(quoted)
            }
            if let developer = developerName(in: previousAnswer) { found.append(developer) }
        }
        var unique: [String] = []
        for name in found where !unique.contains(where: { fold($0) == fold(name) }) { unique.append(name) }
        return Array(unique.prefix(4))
    }

    /// Capitalized words of a question about a source that name nothing:
    /// German capitalizes every noun ("Bild", "Information", "Quelle").
    private static let genericWords: Set<String> = [
        "bild", "bildes", "bildtest", "foto", "screenshot", "information", "informationen", "quelle", "quellen",
        "modell", "modellwissen", "sprachmodell", "app", "app-kontext", "kontext", "name", "namen", "angabe",
        "angaben", "text", "dokument", "antwort", "chat", "nachricht", "wissen", "internet", "training",
        "image", "picture", "photo", "source", "model", "answer", "document", "message", "the", "this", "that",
        "die", "der", "das", "diese", "dieser", "dieses", "woher", "wo", "wird", "ist", "bei", "aus", "where", "what",
    ]

    private static func developerName(in text: String) -> String? {
        for pattern in [#"Dmitry Mikhaylov \(Dealer Of Happiness\)"#, #"Dmitry Mikhaylov"#, #"Dealer Of Happiness"#] {
            if let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                return String(text[range])
            }
        }
        return nil
    }

    private static func quotedParts(of text: String) -> [String] {
        var parts: [String] = []
        for pattern in [#"„([^“”"\n]{2,80})[“”"]"#, #"“([^”\n]{2,80})”"#, #"«\s*([^»\n]{2,80}?)\s*»"#, #"「([^」\n]{2,80})」"#,
                        #""([^"\n]{2,80})""#] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let part = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if !part.isEmpty, !parts.contains(part) { parts.append(part) }
            }
        }
        return parts
    }

    /// For comparing: lower case, without diacritics, spaces collapsed.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
