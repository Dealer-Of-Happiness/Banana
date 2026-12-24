//
//  Tools.swift
//  AIGoodbye
//
//  What the app works out itself, exactly: sums, dates and unit
//  conversions.
//
//  A small language model is a poor calculator. Asked "Was ist 17 mal
//  23?" it writes a number that looks right; asked how many days are left
//  until Christmas it takes a year from its training for today; asked for
//  5 miles in kilometres it rounds from memory. All three have one exact
//  answer that a few lines of code can give, so the app gives it and says
//  that it did (the house rule: whatever code can answer exactly, code
//  answers).
//
//  One entry point, `Tools.result(for:language:now:timeZone:)`. It stays
//  quiet when unsure: a message it does not read completely as a sum, a
//  date question or a conversion gets no result at all, rather than a
//  result for half of it.
//

import Foundation

/// What a tool worked out for one message.
nonisolated struct ToolResult: Equatable, Sendable {

    enum Tool: String, Sendable, CaseIterable {
        case calculator
        case dates
        case units
    }

    let tool: Tool
    /// What the tool read in the message, in its own notation:
    /// "17 × 23", "2026-12-21 → 2026-12-25", "5 mi → km".
    let input: String
    /// The exact result as one short sentence in the user's language:
    /// "17 × 23 = 391."
    let sentence: String
    /// True when the message asks for nothing else: the app then states
    /// `answer` itself and the model is not asked. False when the sum or
    /// the date is only a part of a larger request ("... und schreib mir
    /// dazu eine Notiz"): `modelFact` then goes to the model as a fact
    /// to use.
    let answersWholeQuestion: Bool
    /// The sentence says why there is no result ("... durch null").
    let isError: Bool
    /// The language of `sentence`.
    let language: AppLanguage

    /// The app's own chat answer: the result and nothing else. That the
    /// app worked it out (and not the model) is in the message's details
    /// and its source chip, not in the answer's text.
    var answer: String { sentence }

    /// The result as a fact for the model, in the answer's language, for
    /// the note in front of the question (see `TurnContext`).
    var modelFact: String {
        Tools.Phrases.for(language).fact.replacingOccurrences(of: "{result}", with: sentence)
    }
}

nonisolated enum Tools {

    /// The tool result for `question`, or nil when no tool reads it
    /// completely (the model answers then, as before).
    ///
    /// - Parameters:
    ///   - language: the language to answer in, as the chat resolves it
    ///     (`TurnContext.replyLanguage` or the app's). With `.automatic`
    ///     it is resolved here the same way.
    ///   - now: the moment "today" and "now" mean.
    ///   - timeZone: the user's time zone.
    static func result(for question: String, language: AppLanguage, now: Date = Date(),
                       timeZone: TimeZone = .current) -> ToolResult? {
        let asked = DocumentAnswers.withoutAttachmentLabel(question)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A long message is a text to work on, not a sum; code and links
        // are full of digits, dots and dashes that are neither.
        guard !asked.isEmpty, asked.count <= 300, !asked.contains("```"),
              asked.range(of: #"https?://|www\."#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let answerLanguage = resolved(language, for: asked)
        // "1.234" is a thousand and something in German and one and a bit
        // in English: read as the language of the answer, which writes
        // the number back the same way, so a misreading shows. (Guessing
        // the language from the message alone took "1,500 m in km" for
        // German.)
        let query = Query(text: folded(asked), numbers: NumberStyle(answerLanguage), language: answerLanguage)
        if let dates = Dates.result(for: query, now: now, timeZone: timeZone) { return dates }
        if let units = Units.result(for: query) { return units }
        return Calculator.result(for: query)
    }

    /// Builds the tables of unit, month and place names in every app
    /// language now instead of at the first question that needs them.
    /// They are a few thousand calls into the system's formatters, a
    /// noticeable moment on an older iPhone: call this once from a
    /// background task after launch. Not calling it changes nothing but
    /// when that moment is.
    static func prepare() {
        Units.prepare()
        Zones.prepare()
        _ = Dates.Finder.monthNumbers.count
    }

    /// One message on its way through the tools.
    struct Query {
        /// The message in lower case, with the look-alikes of digits,
        /// spaces, dashes and apostrophes made one (see `folded`).
        let text: String
        let numbers: NumberStyle
        /// The language to answer in.
        let language: AppLanguage
    }

    static func resolved(_ language: AppLanguage, for text: String) -> AppLanguage {
        guard language == .automatic else { return language }
        return TurnContext.replyLanguage(for: text, appLanguage: .automatic) ?? TurnContext.uiLanguage(.automatic)
    }

    // MARK: - Reading

    /// The message as the tools read it: lower case, full-width digits and
    /// signs as plain ones (a Japanese keyboard writes "１７＋２３"), every
    /// kind of space a space, typographic apostrophes and the en dash an
    /// iPhone keyboard puts for "-" as typed.
    static func folded(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.value {
            case 0xFF01...0xFF5E:
                // Full-width ASCII only; the transform for it would also
                // turn full-width katakana into half-width.
                scalars.append(Unicode.Scalar(scalar.value - 0xFEE0) ?? scalar)
            case 0x00A0, 0x202F, 0x2009, 0x2007, 0x3000, 0x0009:
                scalars.append(" ")
            case 0x2019, 0x2018, 0x02BC:
                scalars.append("'")
            case 0x2013:
                scalars.append("-")
            default:
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    // MARK: - Numbers as the language writes them

    struct NumberStyle: Equatable, Sendable {
        /// "3,5" is three and a half (and "1.234" a thousand and more).
        let decimalComma: Bool

        init(_ language: AppLanguage) {
            switch language {
            case .english, .automatic, .japanese, .korean, .mandarin, .cantonese, .traditionalChinese: decimalComma = false
            default: decimalComma = true
            }
        }
    }

    /// A number as people type it: digits, with groups of three after
    /// spaces ("10 000"), dots, commas or apostrophes in it.
    static let numberPattern = #"(?:\d{1,3}(?: \d{3})+(?!\d)|\d+)(?:[.,']\d+)*"#

    /// The value of a number as typed, or nil when it is not one number:
    /// a version ("3.6.17"), a date ("12.03.2026"), an address
    /// ("192.168.1.1"), a number with a leading zero as phone numbers and
    /// codes have ("0151", "007").
    static func number(_ literal: String, style: NumberStyle) -> Decimal? {
        let text = literal.replacingOccurrences(of: " ", with: "")
        guard let first = text.first, first.isNumber, let last = text.last, last.isNumber else { return nil }
        let dots = text.filter { $0 == "." }.count
        let commas = text.filter { $0 == "," }.count
        let apostrophes = text.filter { $0 == "'" }.count
        let spaced = text.count != literal.count

        /// Groups of three after the first one to three digits.
        func grouped(_ body: Substring, by separator: Character) -> String? {
            let groups = body.split(separator: separator, omittingEmptySubsequences: false)
            guard groups.count >= 2, let head = groups.first, (1...3).contains(head.count), head.first != "0",
                  groups.dropFirst().allSatisfy({ $0.count == 3 }),
                  groups.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
            return groups.joined()
        }
        func value(whole: String, fraction: String) -> Decimal? {
            guard !whole.isEmpty, whole.allSatisfy(\.isNumber), fraction.allSatisfy(\.isNumber),
                  whole == "0" || whole.first != "0" else { return nil }
            // Decimal keeps 38 digits; a longer number would be rounded
            // silently, which is not what "exact" promises.
            guard whole.count + fraction.count <= 34 else { return nil }
            return Decimal(string: fraction.isEmpty ? whole : whole + "." + fraction, locale: Locale(identifier: "en_US_POSIX"))
        }

        // Spaces or apostrophes group the thousands; what follows them
        // can only be the fraction.
        if spaced || apostrophes > 0 {
            guard dots + commas <= 1, !(spaced && apostrophes > 0) else { return nil }
            let parts = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "," })
            guard let head = parts.first else { return nil }
            let whole: String
            if apostrophes > 0 {
                guard let joined = grouped(head, by: "'") else { return nil }
                whole = joined
            } else {
                whole = String(head)
            }
            return value(whole: whole, fraction: parts.count == 2 ? String(parts[1]) : "")
        }
        switch (dots, commas) {
        case (0, 0):
            return value(whole: text, fraction: "")
        case (1..., 1...):
            // "1.234,56" and "1,234.56": the one written last, once, is
            // the decimal sign in either language.
            guard let lastDot = text.lastIndex(of: "."), let lastComma = text.lastIndex(of: ",") else { return nil }
            let decimal: Character = lastDot > lastComma ? "." : ","
            let group: Character = decimal == "." ? "," : "."
            guard (decimal == "." ? dots : commas) == 1, let cut = text.lastIndex(of: decimal),
                  let whole = grouped(text[..<cut], by: group) else { return nil }
            return value(whole: whole, fraction: String(text[text.index(after: cut)...]))
        default:
            let sign: Character = dots > 0 ? "." : ","
            let isDecimalSign = (sign == ",") == style.decimalComma
            if dots + commas > 1 {
                // "1.234.567": thousands, in the language that groups so.
                guard !isDecimalSign, let whole = grouped(text[...], by: sign) else { return nil }
                return value(whole: whole, fraction: "")
            }
            guard let cut = text.firstIndex(of: sign) else { return nil }
            let head = String(text[..<cut]), tail = String(text[text.index(after: cut)...])
            // "1.234" in German, "1,234" in English: a thousand. "3,5" in
            // English and "0.125" in German can only be fractions.
            if !isDecimalSign, let whole = grouped(text[...], by: sign) {
                return value(whole: whole, fraction: "")
            }
            return value(whole: head, fraction: tail)
        }
    }

    /// A number as the language writes it: its decimal sign, and its
    /// thousands grouped from five digits on ("2026" stays a year,
    /// "12.345" reads at a glance). Every digit Decimal holds is written;
    /// rounding is the caller's decision.
    static func formatted(_ value: Decimal, language: AppLanguage) -> String {
        var copy = value
        let plain = NSDecimalString(&copy, Locale(identifier: "en_US_POSIX"))
        let negative = plain.hasPrefix("-")
        let digits = negative ? String(plain.dropFirst()) : plain
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        var whole = String(parts.first ?? "0")
        let fraction = parts.count > 1 ? String(parts[1]) : ""
        let locale = language.locale ?? Locale(identifier: "en")
        if whole.count >= 5 {
            let separator = locale.groupingSeparator ?? ","
            var groups: [String] = []
            while whole.count > 3 {
                groups.insert(String(whole.suffix(3)), at: 0)
                whole.removeLast(3)
            }
            groups.insert(whole, at: 0)
            whole = groups.joined(separator: separator)
        }
        let body = fraction.isEmpty ? whole : whole + (locale.decimalSeparator ?? ".") + fraction
        // The minus sign proper, not a hyphen: it stays with its number
        // at a line break and VoiceOver reads it as "minus".
        return (negative ? "\u{2212}" : "") + body
    }

    /// "." or the full stop of the language.
    static func fullStop(_ language: AppLanguage) -> String {
        [.japanese, .mandarin, .cantonese, .traditionalChinese].contains(language) ? "。" : "."
    }

    // MARK: - Patterns

    /// A pattern compiled once. The tools look at every message the user
    /// sends; compiling their word lists anew each time would be most of
    /// the work.
    static func compiled(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern)
    }

    static func matches(_ regex: NSRegularExpression?, _ text: String) -> Bool {
        regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func replacing(_ regex: NSRegularExpression?, in text: String, with template: String) -> String {
        regex?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template) ?? text
    }

    // MARK: - Is that all the message asks?

    /// Whether `rest`, what is left of a message once the sum or the dates
    /// are taken out, asks for nothing more: only words like "was ist",
    /// "please", "how many". Anything else in it is a larger request, and
    /// the result then goes to the model as a fact instead of to the user
    /// as the answer.
    static func isOnlyFiller(_ rest: String) -> Bool {
        var text = rest
        for phrase in fillerPhrasesLongestFirst {
            text = text.replacingOccurrences(of: phrase, with: " ")
        }
        let words = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
        return words.allSatisfy { fillerWords.contains(String($0)) }
    }

    /// Words that ask or are polite, in the app's languages. Deliberately
    /// no word that adds a task ("explain", "why", "write").
    static let fillerWords = Set(fillerWordList)

    /// A list, not a set literal: the languages share words ("in", "es",
    /// "do"), and a set literal with a word twice stops the app.
    private static let fillerWordList: [String] = [
        // German
        "was", "ist", "sind", "wie", "viel", "viele", "wieviel", "wieviele", "ergibt", "ergeben", "macht", "machen",
        "gibt", "rechne", "berechne", "rechnen", "ausrechnen", "berechnen", "aus", "mir", "mal", "bitte", "danke",
        "kannst", "könntest", "du", "sag", "sage", "sagen", "und", "also", "das", "es", "dann", "denn", "eigentlich",
        "genau", "gleich", "hey", "hallo", "ok", "okay", "noch", "umrechnen", "umgerechnet", "um", "wandle",
        "umwandeln", "konvertiere", "in", "der", "die", "den", "dem", "ein", "eine", "lautet", "ergebnis", "von",
        "wäre", "wären", "haben", "wir", "hat", "entspricht", "entsprechen", "sinds", "wären", "wir", "jetzt",
        "gerade", "aktuell", "nochmal", "schnell", "kurz", "weißt", "ob", "dir", "ich", "möchte", "wissen", "wüsste",
        "gern", "gerne", "am", "im", "zum", "zur", "bis", "auf", "liegt", "liegen", "fällt", "war", "wird", "sein",
        "werden", "gewesen", "her", "schon", "uns", "da", "welcher", "welche", "welches", "welchen", "welchem", "dazu", "davon", "nach", "vor", "ab", "seit",
        // English
        "what", "what's", "whats", "is", "are", "how", "much", "many", "calculate", "compute", "solve", "evaluate",
        "work", "out", "please", "thanks", "thank", "you", "can", "could", "tell", "me", "the", "a", "an", "equal",
        "equals", "to", "result", "of", "answer", "and", "so", "hi", "hello", "convert", "into", "does", "do",
        "make", "makes", "it", "now", "right", "currently", "there", "would", "be", "will", "was", "were", "on",
        "at", "i", "want", "know", "need", "like", "we", "have", "has", "until", "till", "from", "between", "since",
        "left", "that", "this", "s", "today", "which", "when", "did", "fall", "falls", "in", "for", "been", "it's",
        // French
        "combien", "font", "fait", "ça", "que", "calcule", "calculez", "quel", "quelle", "est", "le", "la", "les",
        "résultat", "de", "du", "des", "s'il", "te", "vous", "plaît", "merci", "c'est", "quoi", "et", "en",
        "convertis", "convertir", "égal", "il", "y", "a-t-il", "dans", "sont", "un", "une", "au", "à", "jusqu'à",
        "jusqu'au", "depuis", "entre", "peux-tu", "dis-moi", "on", "sommes-nous", "tombe", "était", "sera", "ce",
        // Spanish
        "cuánto", "cuanto", "cuántos", "cuántas", "cuantos", "cuantas", "es", "son", "da", "calcula", "cuál", "el",
        "los", "las", "resultado", "por", "favor", "gracias", "qué", "y", "convierte", "convertir", "hay", "un",
        "una", "hasta", "desde", "entre", "al", "del", "dime", "puedes", "cae", "fue", "será", "faltan", "falta",
        "para", "se", "queda", "quedan",
        // Italian
        "quanto", "quanti", "quante", "fa", "fanno", "è", "sono", "calcola", "qual", "il", "lo", "i", "gli",
        "risultato", "di", "per", "favore", "grazie", "cos'è", "e", "converti", "convertire", "ci", "uno", "fino",
        "dal", "dalla", "tra", "fra", "dimmi", "puoi", "cade", "era", "sarà", "mancano", "manca", "che", "al", "alla",
        "quale", "quali", "qual",
        // Portuguese
        "quantos", "quantas", "dá", "são", "fica", "calcule", "o", "os", "as", "resultado", "obrigado", "obrigada",
        "converta", "converter", "há", "tem", "um", "uma", "até", "desde", "entre", "ao", "do", "da", "diga",
        "pode", "cai", "foi", "faltam", "em", "no", "na", "é",
        // Russian
        "сколько", "будет", "это", "чему", "равно", "равен", "посчитай", "вычисли", "рассчитай", "пожалуйста",
        "спасибо", "и", "а", "в", "во", "переведи", "перевести", "скажи", "мне", "можешь", "ли", "до", "с", "со",
        "между", "от", "по", "на", "какой", "какая", "какое", "был", "была", "было", "осталось", "прошло", "ещё",
        "еще", "сейчас", "что", "такое", "дней", "там",
        // Ukrainian
        "скільки", "буде", "це", "чому", "дорівнює", "порахуй", "обчисли", "будь", "ласка", "дякую", "і", "й",
        "та", "у", "переведи", "перевести", "скажи", "мені", "можеш", "чи", "до", "з", "із", "зі", "між", "від",
        "по", "на", "який", "яка", "яке", "був", "була", "було", "залишилось", "залишилося", "минуло", "ще",
        "зараз", "що", "таке", "днів", "там",
        // Greek
        "πόσο", "πόσα", "πόσες", "πόσοι", "κάνει", "κάνουν", "είναι", "υπολόγισε", "τι", "παρακαλώ", "ευχαριστώ",
        "και", "σε", "μετάτρεψε", "πες", "μου", "μπορείς", "να", "μέχρι", "ως", "έως", "από", "μεταξύ", "το", "τη",
        "την", "τον", "τα", "τις", "τους", "ο", "η", "οι", "στο", "στη", "στην", "στον", "στις", "ποια", "ήταν",
        "θα", "μένουν", "απομένουν", "τώρα", "για",
    ]

    /// Longest first: "还有" must go before "有" takes half of it.
    static let fillerPhrasesLongestFirst = fillerPhrases.sorted { $0.count > $1.count }

    /// The same for the scripts that write no spaces, as phrases.
    static let fillerPhrases: [String] = [
        "を計算してください", "を計算して", "計算してください", "計算して", "はいくつですか", "はいくらですか", "はいくつ", "はいくら",
        "は何ですか", "ですか", "ください", "教えて", "お願いします", "お願い", "あと何日", "何日", "いくつ", "いくら",
        "に変換して", "に換算して", "に直すと", "に直して", "変換", "換算", "は何", "です", "まで", "から", "には", "って", "は", "を",
        "に", "で", "と", "の", "か", "今", "現在", "何曜日", "何", "あと",
        "계산해 주세요", "계산해줘", "계산해 줘", "계산해", "얼마예요", "얼마야", "얼마인가요", "얼마입니까", "얼마", "몇이야",
        "알려줘", "알려 주세요", "주세요", "변환해", "바꾸면", "바꿔", "까지", "부터", "며칠", "남았어", "남았나요", "무슨 요일",
        "이야", "인가요", "입니까", "예요", "에요", "나요", "야", "은", "는", "을", "를", "이", "가", "로", "으로", "에", "의", "몇", "지금", "현재",
        "等于多少", "等於多少", "是多少", "等于几", "等於幾", "係幾多", "等如幾多", "请计算", "請計算", "帮我算", "幫我計", "幫我算",
        "算一下", "计算", "計算", "换算成", "換算成", "换成", "換成", "转换成", "轉換成", "还有多少天", "還有多少天", "还有几天",
        "還有幾天", "仲有幾多日", "多少天", "幾多日", "几天", "幾天", "多少", "幾多", "请问", "請問", "谢谢", "謝謝", "唔該",
        "是", "係", "有", "到", "离", "離", "距离", "距離", "从", "從", "的", "嘅", "呢", "吗", "嗎", "呀", "啊", "现在", "現在",
        "而家", "星期几", "星期幾", "禮拜幾", "周几", "週幾", "总共", "總共", "一共", "麻烦", "麻煩", "请", "請", "几", "幾", "还有", "還有", "仲有", "等于", "等於",
    ]
}
