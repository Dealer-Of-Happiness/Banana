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
        guard lower.count <= 300,
              lower.range(of: #"übersetz|translat|tradu|tradu|tradurr|перев|перекл|μετάφρ|翻訳|번역|翻译|翻譯|总结|總結|摘要|解释|解釋|分析|zusammenfass|\bfass\w*\b.*\bzusammen\b|summar|résum|resum|riassum|erklär|explain|expliqu|explic|spiega|korrigier|correct|analys|analyz"#,
                          options: .regularExpression) == nil else { return false }
        if textPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil }) { return true }
        // "Lies den vollständigen Text dieses Screenshots wortgetreu vor.
        // Verändere kein einziges Wort." matched none of the phrases
        // above, and the model's copy changed "genauen" to "genaueren":
        // the text named, with any word for "exactly" or "all of it".
        return lower.range(of: textWord, options: .regularExpression) != nil
            && lower.range(of: exactWord, options: .regularExpression) != nil
    }

    private static let textWord =
        #"\b(text\w*|wortlaut|schrift|wörter|text|wording|texte|texto|testo|текст\w*|κείμενο)\b|文字|テキスト|텍스트|文本"#

    private static let exactWord =
        #"\b(wortgetreu|wörtlich|genau\w*|exakt\w*|vollständig\w*|komplett\w*|ganze[nmrs]?|unverändert|kein einziges wort|vorlesen|lies\b.*\bvor|exact\w*|verbatim|word for word|full|whole|complete|entire|unchanged|exact|intégral|complet|exacto|completo|esatto|intero|exato|inteiro|точн\w*|полн\w*|дослівн\w*|повн\w*|ακριβ\w*|ολόκληρο)\b|そのまま|全文|正確|그대로|전체|정확|完整|准确|準確|原样|原樣|逐字逐句|一字不漏"#

    /// "Steht der Name Dmitry Mikhaylov im Screenshot?", "Steht „34,5 MB“
    /// auf dem Bild?": the word or name asked about, when the question asks
    /// whether it is written in the picture. Only for names, quoted words
    /// and numbers; "Steht ein Hund auf dem Bild?" is about what is shown.
    static func askedText(in question: String) -> String? {
        let pattern = #"(?i)^\s*(?:steht|stehen|ist|kommt)\s+(?:der name|das wort|die zahl|der text|die angabe|der begriff)?\s*(.+?)\s+(?:im|auf dem|in dem|auf diesem|in diesem)\s+(?:bild|screenshot|foto|bildschirmfoto)\b"#
        let english = #"(?i)^\s*(?:is|does)\s+(?:the name|the word|the number|the text)?\s*(.+?)\s+(?:appear\s+)?(?:in|on)\s+(?:the|this)\s+(?:picture|image|screenshot|photo)\b"#
        for candidate in [pattern, english] {
            guard let regex = try? NSRegularExpression(pattern: candidate) else { continue }
            let ns = question as NSString
            guard let match = regex.firstMatch(in: question, range: NSRange(location: 0, length: ns.length)) else { continue }
            let named = question.lowercased().range(of: #"\b(der name|das wort|die zahl|der text|die angabe|der begriff|the name|the word|the number|the text)\b"#,
                                                    options: .regularExpression) != nil
            var item = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: " „“\"'«»"))
            if item.lowercased().hasPrefix("da ") { item = String(item.dropFirst(3)) }
            let quoted = question.contains("„") || question.contains("\"") || question.contains("«")
            let hasDigit = item.contains(where: \.isNumber)
            let capitalized = item.split(separator: " ").filter { $0.first?.isUppercase == true }.count >= 2
            // One word written like a name: "AiGoodbye", "iPhone", "Igel-the-Lotti-Rocker".
            let nameLike = !item.contains(" ") && item.count >= 3
                && (item.dropFirst().contains(where: \.isUppercase) || item.contains("-"))
            guard !item.isEmpty, item.count <= 60, named || quoted || hasDigit || capitalized || nameLike else { return nil }
            return item
        }
        return nil
    }

    /// The app's answer to `askedText`: whether the text recognition read
    /// it in the picture.
    static func textPresenceAnswer(_ item: String, pictureText: String, language: AppLanguage) -> String {
        let s = SourcePhrases.for(language)
        let p = Phrases.for(language)
        let quoted = p.quote(item)
        guard let passage = occurrence(of: item, in: pictureText) else {
            return s.textNotFound.replacingOccurrences(of: "{item}", with: quoted) + "\n\n" + p.readByApp
        }
        var answer = s.textFound.replacingOccurrences(of: "{item}", with: quoted)
        // Read apart: say how it stands there ("Ai / goodbye").
        if fold(passage) != fold(item) { answer += " (" + p.quote(passage) + ")" }
        return answer + "\n\n" + p.readByApp
    }

    /// "Welche Informationen sind im Screenshot zu sehen (und welche
    /// fehlen)?": asked that, the model listed the battery level and the
    /// window count, then "missing" things nobody had asked about, until
    /// it repeated itself.
    static func asksWhatIsShown(_ question: String) -> Bool {
        let lower = question.lowercased()
        return lower.range(of: #"\b(welche|was für) (informationen|angaben|inhalte|daten|details) (sind|stehen|siehst du|sieht man|kann man|gibt es)\b.*\b(zu sehen|sichtbar|im (bild|screenshot|foto)|auf dem (bild|screenshot|foto))"#,
                           options: .regularExpression) != nil
            || lower.range(of: #"\bwhat (information|details|content) (is|are|can)\b.*\b(visible|shown|seen|in the (picture|image|screenshot)|on the (picture|image|screenshot))"#,
                           options: .regularExpression) != nil
    }

    static func asksWhatIsMissing(_ question: String) -> Bool {
        question.lowercased().range(of: #"\b(fehl\w*|nicht zu sehen|nicht sichtbar|missing|not shown|not visible|manque\w*|falta\w*|manca\w*|отсутств\w*|бракує|λείπ\w*)\b"#,
                                    options: .regularExpression) != nil
    }

    /// The text the recognition read, and for "welche fehlen" what the app
    /// can and cannot say about what is missing.
    static func shownAnswer(_ text: String, missing: Bool, language: AppLanguage) -> String {
        let p = Phrases.for(language)
        var answer = p.textIntro + "\n\n" + TurnContext.escapingMarkdown(text.trimmingCharacters(in: .whitespacesAndNewlines))
            + "\n\n*(" + p.symbolsNote + ")*"
        if missing { answer += "\n\n" + SourcePhrases.for(language).missingNote }
        return answer + "\n\n" + p.readByApp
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
        "写了什么", "寫了什麼", "写的什么", "寫的什麼", "原文", "准确的文字", "準確的文字", "寫咗咩", "寫什麼", "写什么", "上面寫",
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

    /// Whether a question speaks of the picture ("im Screenshot", "das
    /// Logo") or of the document ("im Dokument", "im PDF").
    static func refersToPicture(_ question: String) -> Bool {
        question.lowercased().range(of: #"\b(screenshots?|bild\w*|foto\w*|logo\w*|grafik|image|picture|photo|imagen|immagine|imagem|изображен\w*|картин\w*|фото|зображен\w*|εικόνα)\b|画像|スクリーンショット|이미지|스크린샷|图片|截图|圖片|截圖|照片|相片"#,
                                    options: .regularExpression) != nil
    }

    static func refersToDocument(_ question: String) -> Bool {
        question.lowercased().range(of: #"\b(dokument\w*|pdf|lebenslauf|datei|document\w*|file|cv|resume|documento|fichier|archivo|документ\w*|έγγραφο)\b|書類|문서|文档|文件|文檔|檔案|履歷"#,
                                    options: .regularExpression) != nil
    }

    /// Where `item` stands in `text`: as written, or with its letters run
    /// together over line breaks and hyphens ("Ai" and "goodbye" on two
    /// lines of a logo for "AiGoodbye"). The passage as read, or nil.
    static func occurrence(of item: String, in text: String) -> String? {
        if (" " + fold(text) + " ").contains(" " + fold(item) + " ") { return item }
        let target = fold(item).replacingOccurrences(of: " ", with: "")
        guard target.count >= 6 else { return nil }
        // Letters and digits of the text, each with where it came from.
        var letters: [Character] = []
        var positions: [String.Index] = []
        for index in text.indices {
            let folded = String(text[index]).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            for character in folded where character.isLetter || character.isNumber {
                letters.append(character)
                positions.append(index)
            }
        }
        let haystack = String(letters)
        guard let range = haystack.range(of: target) else { return nil }
        let start = haystack.distance(from: haystack.startIndex, to: range.lowerBound)
        let end = start + target.count - 1
        let passage = String(text[positions[start]...positions[end]])
        return passage.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " / ")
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
        guard wherePatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil }) else { return false }
        // "Woher stammt das Sprachmodell?" is about the model's download,
        // which `AppFacts` answers; "Woher stammt diese Information? ...
        // oder wurde sie vom Sprachmodell ergänzt?" is about an answer.
        let aboutAnAnswer = lower.range(of: answerReference, options: .regularExpression) != nil
        let aboutTheModel = lower.range(of: modelSubject, options: .regularExpression) != nil
        return aboutAnAnswer || !aboutTheModel
    }

    private static let answerReference =
        #"\b(information\w*|angabe\w*|name[n]?|aussage\w*|behauptung\w*|zahl\w*|datum|daten|diese[rnms]?|das gerade|ihn|information|the name|this|that|it|claim|détail|cette|ce nom|información|este nombre|esa|questa|questo|nome|essa|esse|это|эта|этот|це|ця|цей|αυτό|αυτή)\b|この|이 |这|這"#

    private static let modelSubject =
        #"\b(das |dein |ihr )?(sprach)?modell\b|\bwoher (kommst|stammst) du\b|\bthe (language )?model\b|where (do|did) you come from|\bmodèle\b|\bmodelo\b|\bmodello\b|модел|μοντέλο|モデル|모델|模型"#

    private static let wherePatterns: [String] = [
        #"\bwoher (stammt|stammen|kommt|kommen|hast du|weißt du|nimmst du|hattest du|hat die app|hat das modell)\b"#,
        #"\baus welche[rn] quelle"#, #"\bwelche quelle\b"#, #"\bordne\b.*\b(quelle|herkunft)\w*\b.*\bzu\b"#,
        #"\b(quelle|herkunft) (jeder|jedes|der|deiner|aller)\b"#, #"\b(assign|match)\b.*\bsource"#, #"\bwhich source\b"#,
        #"\battribue\b.*\bsource"#, #"\basigna\b.*\bfuente"#, #"\bassegna\b.*\bfonte"#, #"\batribua\b.*\bfonte"#, #"\bwo hast du (das|diese[nsr]?|den|die) .*\b(her|gefunden)\b"#,
        #"\bwhere did you (get|find|take)\b"#, #"\bwhere (does|did) (this|that|it|the name|this information|that information) come from\b"#,
        #"\bwhat(['’]s| is) (your|the) source\b"#,
        #"\bd'où (vient|viennent|tiens-tu|sors-tu)\b"#, #"\bquelle est (ta|la) source\b"#,
        #"\bde dónde (sacaste|viene|vienen|sale|has sacado)\b"#, #"\bcuál es (tu|la) fuente\b"#,
        #"\bda dove (viene|vengono|hai preso)\b"#, #"\bqual è la (tua )?fonte\b"#,
        #"\bde onde (veio|vem|vêm|tirou|você tirou)\b"#, #"\bqual é a (sua )?fonte\b"#,
        #"откуда (ты взял|эта информация|это|информация|ты знаешь|взялось)"#,
        #"звідки (ти взяв|ця інформація|це|інформація|ти знаєш|взялося)"#,
        #"από πού (το|τα|ήρθε|προέρχεται|προέρχονται|το ξέρεις)"#,
        "どこから", "出典", "情報源", "어디서 나온", "어디에서 나온", "출처", "从哪里", "從哪裡", "哪里来的", "哪裡來的", "来源", "來源", "邊度嚟", "出处", "出處",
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
        func has(_ text: String?, _ name: String) -> Bool {
            guard let text, !fold(name).isEmpty else { return false }
            return occurrence(of: name, in: text) != nil || fold(text).contains(fold(name))
        }
        let names = namesAsked(in: question, previousAnswer: previousAnswer)
        guard !names.isEmpty else {
            // "Falls du den Namen Dmitry Mikhaylov kennst: Woher weißt du
            // ihn?" after an answer without it: where the name stands.
            let own = questionNames(in: question)
            if !own.isEmpty {
                let p = Phrases.for(language)
                let earlier = userText.replacingOccurrences(of: question, with: "")
                let lines = own.map { name -> String in
                    let quoted = p.quote(name)
                    var line = has(pictureText, name) ? p.inPicture(quoted)
                        : has(documentText, name) ? p.inDocument(quoted)
                        : has(chatText, name) && !has(earlier, name) ? p.inChat(quoted)
                        : p.inMessages(quoted)
                    if TurnContext.mentionsDeveloper(name) {
                        line += " " + (DeveloperAnswers.developerKnown[language] ?? DeveloperAnswers.developerKnown[.english]!)
                    }
                    return line
                }
                return lines.joined(separator: "\n\n") + "\n\n" + p.fromApp
            }
            return itemsAnswer(previousAnswer: previousAnswer, question: question, userText: userText, chatText: chatText,
                               documentText: documentText, pictureText: pictureText, hasPicture: hasPicture,
                               language: language)
        }
        let p = Phrases.for(language)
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

    /// Where the names and numbers of an answer are from, when the
    /// question asks where "diese Information" came from without naming
    /// any: asked that, the app used to describe where the model was
    /// downloaded from. What the app can check are the names, numbers and
    /// quoted words; the rest is said to be the model's own wording.
    static func itemsAnswer(previousAnswer: String, question: String, userText: String, chatText: String,
                            documentText: String?, pictureText: String?, hasPicture: Bool,
                            language: AppLanguage) -> String {
        let p = Phrases.for(language)
        let s = SourcePhrases.for(language)
        let source = hasPicture ? s.wherePicture : (documentText != nil ? s.whereDocument : s.whereMessages)
        func has(_ text: String?, _ item: String) -> Bool {
            guard let text, !fold(item).isEmpty else { return false }
            return occurrence(of: item, in: text) != nil
        }
        let earlierUser = userText.replacingOccurrences(of: question, with: "")
        var groups: [(label: String, items: [String])] = [
            (s.fromPicture, []), (s.fromDocument, []), (s.fromMessages, []), (s.fromChat, []), (s.fromNowhere, []),
        ]
        for item in checkableItems(in: previousAnswer) {
            let index = has(pictureText, item) ? 0 : has(documentText, item) ? 1 : has(earlierUser, item) ? 2
                : has(chatText, item) ? 3 : 4
            groups[index].items.append(p.quote(item))
        }
        let lines = groups.filter { !$0.items.isEmpty }.map { $0.label + " " + $0.items.joined(separator: ", ") + "." }
        let rest = (lines.isEmpty ? s.nothingToCheck : s.rest).replacingOccurrences(of: "{where}", with: source)
        return (lines + [rest]).joined(separator: "\n\n") + "\n\n" + p.fromApp
    }

    /// Names in a question: runs of two or more capitalized words that are
    /// not the question's own nouns ("Dmitry Mikhaylov", not "Bild").
    static func questionNames(in question: String) -> [String] {
        var names: [String] = quotedParts(of: question)
        guard let regex = try? NSRegularExpression(pattern: #"\p{Lu}[\p{L}'-]+(?:\s+(?:\(|of |the |von |van |de )?\p{Lu}[\p{L}'-]+\)?)+"#) else { return names }
        let ns = question as NSString
        for match in regex.matches(in: question, range: NSRange(location: 0, length: ns.length)) {
            let run = ns.substring(with: match.range)
            let words = run.split(separator: " ").map { fold(String($0)) }
            let named = words.filter { !genericWords.contains($0) && $0.count > 2 }
            guard named.count >= 2 else { continue }
            // Trim generic words at the ends: "Namen Dmitry Mikhaylov".
            var parts = run.split(separator: " ").map(String.init)
            while let first = parts.first, genericWords.contains(fold(first)) || fold(first).count <= 2 { parts.removeFirst() }
            while let last = parts.last, genericWords.contains(fold(last)) { parts.removeLast() }
            let name = parts.joined(separator: " ")
            if parts.count >= 2, !names.contains(where: { fold($0).contains(fold(name)) }) { names.append(name) }
        }
        return Array(names.prefix(3))
    }

    /// Names, numbers and quoted words in an answer, the things whose
    /// source can be looked up: "3.6.13", "34,5 MB", "„AiGoodbye: Of…“",
    /// "Igel-the-Lotti-Rocker". At most eight.
    static func checkableItems(in answer: String) -> [String] {
        var items: [String] = quotedParts(of: answer).filter { $0.count <= 60 && !$0.contains("\n") }
        let patterns = [
            #"(?<=\()[^()\n]{2,40}(?=\))"#,
            #"\b\d+(?:[.,:]\d+)*(?:\s?(?:MB|GB|KB|%|Uhr|Jahre|years))?"#,
            #"\b\p{Lu}[\p{L}\d]*(?:[-.][\p{L}\d]+)+\b"#,
            #"\b\p{Lu}\p{Ll}+(?: (?:of|the|von|van|de|der|la|le)?\s?\p{Lu}[\p{L}\d]+)+"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = answer as NSString
            for match in regex.matches(in: answer, range: NSRange(location: 0, length: ns.length)) {
                let item = ns.substring(with: match.range).trimmingCharacters(in: .whitespaces)
                let words = item.split(separator: " ")
                // "Die App", "Das Bild": a capital after a full stop names nothing.
                if words.count >= 2, words.allSatisfy({ genericWords.contains(fold(String($0))) || $0.count <= 3 }) { continue }
                // "App-Namen", "App-Datei": a word of the answer's own, not a name.
                let parts = item.split(whereSeparator: { $0 == " " || $0 == "-" }).map { fold(String($0)) }
                if !item.contains(where: \.isNumber), let first = parts.first, genericWords.contains(first) { continue }
                guard item.count >= 2, !items.contains(where: { fold($0).contains(fold(item)) }) else { continue }
                items.removeAll { fold(item).contains(fold($0)) }
                items.append(item)
            }
        }
        return Array(items.prefix(8))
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
        "datei", "entwickler", "falls", "steht", "version", "dateigroße", "dateigrosse", "screenshots", "bilder",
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
    ///
    /// Words broken at a line end are joined first: the text recognition
    /// read a store page's "AiGood-" and "bye: Of..." on two lines, and the
    /// app then said the answer's "AiGoodbye: Of…" was in no picture. Only
    /// letters and digits are compared, so "…" and "..." are the same.
    static func fold(_ text: String) -> String {
        let joined = text.replacingOccurrences(of: #"(\p{L})-[ \t]*\n[ \t]*(\p{Ll})"#, with: "$1$2",
                                               options: .regularExpression)
        let folded = joined.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let kept = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(kept).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
