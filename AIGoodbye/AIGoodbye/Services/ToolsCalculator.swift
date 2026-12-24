//
//  ToolsCalculator.swift
//  AIGoodbye
//
//  Arithmetic in a message, worked out exactly.
//
//  "Was ist 17 mal 23?", "15 % von 80", "2^10", "Wurzel aus 144",
//  "(3,5 + 2) * 4": read with a small parser of the app's own (no
//  NSExpression, which runs whatever function a string names, and no
//  floating point, where 0.1 + 0.2 is not 0.3) and computed in `Decimal`.
//
//  It answers only what it reads completely. A date ("12.03.2026"), a
//  phone number ("0151 2345678"), a version ("3.6.17"), a time ("14:30"),
//  "9/11" or "24/7" after a plain "what is", and a sentence with words
//  the parser does not know are all left to the model. So is a bare
//  "10-3" with nothing that asks for a sum: it may be a range.
//

import Foundation

nonisolated extension Tools {

    enum Calculator {

        // MARK: - The message

        static func result(for query: Query) -> ToolResult? {
            // No digit, no sum.
            guard query.text.contains(where: \.isNumber) else { return nil }
            if let share = percentShare(in: query) { return share }
            if let whole = wholeMessage(query) { return whole }
            return partOfMessage(query)
        }

        /// The message is the sum: "Was ist 17 mal 23?", "2^10 =".
        private static func wholeMessage(_ query: Query) -> ToolResult? {
            var text = withSymbols(query.text)
            text = withWords(text, weak: true)
            var intent = Intent()
            text = withoutEdges(text, intent: &intent)
            guard !text.isEmpty, let tokens = tokens(in: text, style: query.numbers) else { return nil }
            guard isSum(tokens, intent: intent, text: text, language: query.language) else { return nil }
            return solved(tokens, query: query, whole: true)
        }

        /// A sum inside a longer message: "Ist 17 mal 23 wirklich 391?",
        /// "... also 3*12 Flaschen. Schreib mir dazu eine Notiz." Only
        /// sums written with signs or words that mean nothing else, and
        /// only in a message that asks for a number.
        private static func partOfMessage(_ query: Query) -> ToolResult? {
            let text = withWords(withSymbols(query.text), weak: false)
            guard let regex = sumInText else { return nil }
            let asksForNumber = Tools.matches(cue, text)
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text) else { continue }
                let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : " "
                let after = range.upperBound < text.endIndex ? text[range.upperBound] : " "
                // Glued to a word, a date, a time or a longer number, it
                // is part of that, not a sum.
                guard !before.isLetter, !before.isNumber, !"./:,-−+".contains(before),
                      !after.isLetter, !after.isNumber else { continue }
                let candidate = String(text[range])
                guard asksForNumber || text[range.upperBound...].trimmingCharacters(in: .whitespaces).hasPrefix("="),
                      let tokens = tokens(in: candidate, style: query.numbers),
                      tokens.contains(where: \.isStrongOperator),
                      !hasDate(candidate) else { continue }
                if let result = solved(tokens, query: query, whole: false) { return result }
            }
            return nil
        }

        private static let sumInText = Tools.compiled(#"[\d(√π](?:[\d\s.,'()+\-−×÷/^%√π]|(?<= )(?:of|mod)(?= ))*[\d)%π]"#)

        /// Words anywhere in a message that ask for a number.
        private static let cue = Tools.compiled(
            #"wie ?viel|was (ist|sind|ergibt|macht)|rechne|berechne|ausrechnen|ergibt|ergebnis|summe|\bstimmt\b|what(['’]s| is| are)|how much|calculate|compute|\bresult\b|\bsum\b|\btotal\b|equals?|\bis it (true|right|correct)\b|combien|calcule|résultat|cu[aá]nto|calcula|resultado|quanto|calcola|risultato|сколько|посчитай|вычисли|результат|скільки|порахуй|обчисли|πόσο|υπολόγισε|計算|いくつ|いくら|계산|얼마|多少|幾多|计算|等于|等於|[?=]"#)

        struct Intent {
            /// "rechne", "wie viel", "calculate", "=": a sum is asked for.
            var strong = false
            /// "was ist", "what is", a question mark: something is asked.
            var any = false
        }

        // MARK: - Signs

        /// The many ways to type a sign, as one each. A typed "-", "/",
        /// ":" and "x" stay as they are: they also write ranges, dates,
        /// times and sizes, and are judged later (`isSum`).
        static func withSymbols(_ text: String) -> String {
            var result = text
            for (from, to) in [("**", "^"), ("*", "×"), ("·", "×"), ("⋅", "×"), ("∙", "×"), ("²", "^2"), ("³", "^3"),
                               ("➗", "÷"), ("✖️", "×"), ("➕", "+"), ("➖", "−")] {
                result = result.replacingOccurrences(of: from, with: to)
            }
            return result
        }

        /// The words for the signs, in the app's languages, as signs.
        /// Only between two numbers (or before one, for a root): "mal" is
        /// also "rechne mal", "per" also "per Post".
        ///
        /// - Parameter weak: also the words that mean something else as
        ///   often as not ("durch", "por", "sur", "over"). For a message
        ///   that is nothing but the sum.
        static func withWords(_ text: String, weak: Bool) -> String {
            (weak ? everyWord : plainWords).reduce(text) { Tools.replacing($1.regex, in: $0, with: $1.template) }
        }

        private static let plainWords = wordRules(weak: false)
        private static let everyWord = wordRules(weak: true)

        private static func wordRules(weak: Bool) -> [(regex: NSRegularExpression, template: String)] {
            var rules: [(regex: NSRegularExpression, template: String)] = []
            func replace(_ pattern: String, _ template: String) {
                if let regex = Tools.compiled(pattern) { rules.append((regex, template)) }
            }
            let number = Tools.numberPattern
            // Percent first: "15 prozent von 80" needs its sign before "von".
            replace(#"(?<=\d)\s*(?:prozent|percent|per cent|pour cent|por ciento|per cento|por cento|процент(?:ов|а)?|відсот(?:ків|ка|ки|ок)|τοις εκατό|パーセント|퍼센트)(?![\p{L}])"#, "%")
            replace(#"百分之\s*("# + number + ")", "$1%")
            // "80の15%", "80的15%", "80의 15%": the base comes first.
            replace("(" + number + #")\s*(?:の|的|嘅|의)\s*("# + number + #")\s*%"#, "$2% of $1")
            replace(#"%\s*(?:von|of|de|di|от|від|του|της)\s+(?=[\d(√])"#, "% of ")
            // Roots and powers written after the number.
            replace("(" + number + #")\s*(?:の平方根|의 제곱근|的平方根|嘅平方根)"#, "√$1")
            replace(#"(?<=[\d)])\s*(?:の|的|의 ?)?(\d+)\s*(?:乗|次方|제곱)"#, "^$1")
            replace(#"(?<=[\d)])\s*to the (\d+)(?:st|nd|rd|th) power"#, "^$1")
            replace(#"(?<=[\d)])\s*(?:zum quadrat|im quadrat|hoch zwei|squared|au carré|al cuadrado|al quadrato|ao quadrado|в квадрате|в квадраті|у квадраті|στο τετράγωνο|の二乗|の自乗|의 제곱|제곱|的平方|平方)(?![\p{L}])"#, "^2")
            replace(#"(?<=[\d)])\s*(?:hoch drei|cubed|au cube|al cubo|ao cubo|в кубе|в кубі|у кубі|στον κύβο|の三乗|의 세제곱|세제곱|的立方|立方)(?![\p{L}])"#, "^3")
            // "fac", not "!": an exclamation mark at the end of a message
            // is punctuation.
            replace(#"(?:fakultät|factorial)\s+(?:von|of)\s+(\d+)"#, "$1 fac")
            replace(#"(?<=\d)\s*(?:fakultät|factorial)(?![\p{L}])"#, " fac")
            // Roots written before it.
            replace(#"(?<![\p{L}])(?:(?:die |the |la |a |η )?(?:quadratwurzel (?:aus|von)|wurzel (?:aus|von)|square root of|sqrt of|racine carrée de|racine de|raíz cuadrada de|raíz de|radice quadrata di|radice di|raiz quadrada de|raiz de|квадратный корень из|корень из|квадратний корінь із|квадратний корінь з|корінь із|корінь з|τετραγωνική ρίζα του|ρίζα του)|sqrt|wurzel|ルート|루트|根号|根號)\s*(?=[-−]?\s*[\d(])"#, "√")
            replace(#"(?<![\p{L}])pi(?![\p{L}])"#, "π")
            // "minus" before a number is the sign whether it takes away or
            // only marks: "10 minus 3", "minus 5 mal minus 3".
            replace(#"(?<![\p{L}])(?:minus|moins|menos|meno|минус|мінус|μείον)\s*(?=[\d(√π])"#, " − ")
            // Between two numbers.
            let before = #"(?<=[\d)%!π]|fac)\s*(?:"#
            let after = #")\s*(?=[\d(√π]|[-−]\s*\d)"#
            var times = "mal|multipliziert mit|times|multiplied by|fois|multiplié par|multiplicado por|moltiplicato per|vezes|умножить на|помножить на|умножить|помножити на|помножене на|множити на|φορές|かける|掛ける|곱하기|乘以|乘上|乘"
            var divided = "geteilt durch|dividiert durch|geteilt|divided by|divisé par|dividido por|dividido entre|diviso per|diviso|fratto|разделить на|поделить на|делить на|поділити на|розділити на|ділити на|διά|δια|割る|わる|나누기|除以"
            if weak {
                times += "|por|per|επί"
                divided += "|durch|over|sur|entre"
            }
            replace(before + times + after, " × ")
            replace(before + divided + after, " ÷ ")
            replace(before + "plus|più|más|mais|плюс|συν|足す|たす|プラス|더하기|플러스|加上|加" + after, " + ")
            replace(before + "weniger|πλην|引く|ひく|マイナス|빼기|마이너스|减去|減去|减|減" + after, " − ")
            replace(before + "hoch|raised to the power of|to the power of|to the power|raised to|à la puissance|puissance|exposant|elevado a la|elevado a|elevato alla|elevato a|в степени|у степені|в степені|στη δύναμη|εις την" + after, "^")
            replace(before + "modulo|mod" + after, " mod ")
            return rules
        }

        /// The sum without what asks for it: "was ist", "rechne mal",
        /// "bitte", "= ?" at its ends.
        static func withoutEdges(_ text: String, intent: inout Intent) -> String {
            var result = Substring(text)
            if result.contains("?") { intent.any = true }
            func trim() {
                while let last = result.last, last.isWhitespace || "?!.。…,;:".contains(last) { result.removeLast() }
                while let first = result.first, first.isWhitespace || ",;:¿¡".contains(first) { result.removeFirst() }
            }
            var changed = true
            while changed {
                changed = false
                trim()
                if result.hasSuffix("=") {
                    result.removeLast()
                    intent.strong = true
                    changed = true
                    continue
                }
                // A word at either end that only asks.
                let head = result.prefix(while: { $0.isLetter || $0 == "'" })
                if !head.isEmpty, head.count < result.count, Tools.fillerWords.contains(String(head)) {
                    note(String(head), &intent)
                    result.removeFirst(head.count)
                    changed = true
                    continue
                }
                let tail = String(result.reversed().prefix(while: { $0.isLetter || $0 == "'" }).reversed())
                if !tail.isEmpty, tail.count < result.count, Tools.fillerWords.contains(tail) {
                    note(tail, &intent)
                    result.removeLast(tail.count)
                    changed = true
                    continue
                }
                // The same in the scripts without spaces.
                for phrase in Tools.fillerPhrasesLongestFirst where phrase.count < result.count {
                    if result.hasSuffix(phrase) {
                        result.removeLast(phrase.count)
                    } else if result.hasPrefix(phrase), phrase.count > 1 {
                        result.removeFirst(phrase.count)
                    } else {
                        continue
                    }
                    note(phrase, &intent)
                    changed = true
                    break
                }
            }
            return String(result)
        }

        private static func note(_ word: String, _ intent: inout Intent) {
            intent.any = true
            if sumWords.contains(where: { word.contains($0) }) { intent.strong = true }
        }

        /// Words that ask for a number rather than for a meaning.
        private static let sumWords = [
            "viel", "rechne", "rechnen", "ergibt", "ergeben", "ergebnis", "much", "calculate", "compute", "solve", "evaluate",
            "result", "equal", "combien", "calcule", "résultat", "cuánto", "cuanto", "calcula", "resultado", "quanto",
            "calcola", "risultato", "сколько", "посчитай", "вычисли", "рассчитай", "равно", "скільки", "порахуй",
            "обчисли", "дорівнює", "πόσο", "υπολόγισε", "計算", "いくつ", "いくら", "계산", "얼마", "多少", "幾多", "几", "幾",
            "计算", "等于", "等於", "算",
        ]

        // MARK: - Tokens

        enum Token: Equatable {
            case number(Decimal)
            case pi
            case plus
            /// `typed`: a "-" as typed, which is also a dash and a range.
            /// `spaced`: with a space on either side, as sums are typed.
            case minus(typed: Bool, spaced: Bool)
            /// `letter`: an "x" between two numbers.
            case times(letter: Bool, spaced: Bool)
            /// `sign`: "÷" or its word; "/" for a slash, ":" for a colon.
            case divide(sign: Character, spaced: Bool)
            case power
            case modulo
            case percent
            case of
            case root
            case factorial
            case open
            case close

            var isStrongOperator: Bool {
                switch self {
                case .plus, .minus(typed: false, _), .times(letter: false, _), .divide(sign: "÷", _), .power, .modulo,
                     .of, .root, .factorial, .percent:
                    return true
                default:
                    return false
                }
            }

            var isWeakOperator: Bool {
                switch self {
                case .minus(typed: true, _), .times(letter: true, _): return true
                case .divide(let sign, _): return sign != "÷"
                default: return false
                }
            }

            var isOperand: Bool {
                switch self {
                case .number, .pi, .close, .percent, .factorial: return true
                default: return false
                }
            }
        }

        private static let numberAtStart = Tools.compiled("^" + Tools.numberPattern)

        /// The sum as tokens, or nil when anything in it is not part of a
        /// sum: a word, a unit, a number that is not one number.
        static func tokens(in text: String, style: NumberStyle) -> [Token]? {
            guard let numberRegex = numberAtStart else { return nil }
            var tokens: [Token] = []
            var index = text.startIndex
            func spaceBefore() -> Bool { index > text.startIndex && text[text.index(before: index)] == " " }
            func spaceAfter(_ next: String.Index) -> Bool { next < text.endIndex && text[next] == " " }
            while index < text.endIndex {
                let character = text[index]
                let next = text.index(after: index)
                if character == " " { index = next; continue }
                if character.isNumber {
                    let rest = NSRange(index..., in: text)
                    guard let match = numberRegex.firstMatch(in: text, options: .anchored, range: rest),
                          let range = Range(match.range, in: text),
                          let value = Tools.number(String(text[range]), style: style) else { return nil }
                    // Two numbers side by side are not a sum: "0151 234",
                    // "+49 151 ...".
                    if let last = tokens.last, last.isOperand { return nil }
                    tokens.append(.number(value))
                    index = range.upperBound
                    continue
                }
                switch character {
                case "+": tokens.append(.plus)
                case "−": tokens.append(.minus(typed: false, spaced: true))
                case "-": tokens.append(.minus(typed: true, spaced: spaceBefore() && spaceAfter(next)))
                case "×": tokens.append(.times(letter: false, spaced: true))
                case "÷": tokens.append(.divide(sign: "÷", spaced: true))
                case "/", ":": tokens.append(.divide(sign: character, spaced: spaceBefore() && spaceAfter(next)))
                case "^": tokens.append(.power)
                case "%": tokens.append(.percent)
                case "√": tokens.append(.root)
                case "π": tokens.append(.pi)
                case "!": tokens.append(.factorial)
                case "(": tokens.append(.open)
                case ")": tokens.append(.close)
                default:
                    guard character.isLetter else { return nil }
                    let word = String(text[index...].prefix(while: \.isLetter))
                    switch word {
                    case "of": tokens.append(.of)
                    case "mod": tokens.append(.modulo)
                    case "fac": tokens.append(.factorial)
                    case "x", "х":
                        // "3 x 4": only between two numbers.
                        guard let last = tokens.last, last.isOperand else { return nil }
                        tokens.append(.times(letter: true, spaced: spaceBefore() && spaceAfter(next)))
                    default: return nil
                    }
                    index = text.index(index, offsetBy: word.count)
                    continue
                }
                index = next
            }
            return tokens
        }

        // MARK: - Is it a sum?

        /// Whether the tokens are a sum someone asked for, and not a date,
        /// a time, a range or a name written with digits.
        private static func isSum(_ tokens: [Token], intent: Intent, text: String, language: AppLanguage) -> Bool {
            let operators = tokens.filter { $0.isStrongOperator || $0.isWeakOperator }
            guard !operators.isEmpty, !hasDate(text) else { return false }
            if tokens.contains(where: \.isStrongOperator) { return true }
            // Only "-", "/", ":" or "x" from here on. "Was ist 10-3?" and
            // "10 - 3" are sums; a bare "10-3" may be a range or a score.
            for token in tokens {
                switch token {
                case .minus(typed: true, let spaced):
                    guard intent.any || spaced else { return false }
                case .divide(":", let spaced):
                    // A colon divides in most of Europe; in English and in
                    // East Asia it writes a time or a ratio.
                    guard ![.english, .japanese, .korean, .mandarin, .cantonese, .traditionalChinese].contains(language) else { return false }
                    let isTime = Tools.matches(clockTime, text)
                    guard intent.strong || spaced || (intent.any && !isTime) else { return false }
                case .divide("/", let spaced):
                    // "Was ist 9/11?", "24/7", "50/50": names, not sums.
                    guard intent.strong || spaced else { return false }
                case .times(letter: true, let spaced):
                    // "4x4", "1920x1080".
                    guard intent.strong || spaced else { return false }
                default:
                    continue
                }
            }
            return true
        }

        private static let clockTime = Tools.compiled(#"^([01]?\d|2[0-3]):[0-5]\d(:[0-5]\d)?$"#)

        /// A date written with digits: "12.03.2026", "2026-03-12",
        /// "12/3/2026".
        private static func hasDate(_ text: String) -> Bool {
            DocumentFacts.dates(in: text).contains { $0.key.day != nil }
        }

        // MARK: - The result

        private static func solved(_ tokens: [Token], query: Query, whole: Bool) -> ToolResult? {
            var parser = Parser(tokens: tokens)
            guard let tree = parser.expression(), parser.isAtEnd, tree.hasOperation else { return nil }
            let phrases = Tools.Phrases.for(query.language)
            let input = tree.written(language: query.language, phrases: phrases)
            do {
                let value = try tree.value()
                let shown = Shown(value, language: query.language, phrases: phrases)
                return ToolResult(tool: .calculator, input: input,
                                  sentence: input + (shown.rounded ? " ≈ " : " = ") + shown.text + Tools.fullStop(query.language),
                                  answersWholeQuestion: whole, isError: false, language: query.language)
            } catch let failure as Failure {
                return ToolResult(tool: .calculator, input: input,
                                  sentence: phrases.failure(failure).replacingOccurrences(of: "{input}", with: input),
                                  answersWholeQuestion: whole, isError: true, language: query.language)
            } catch {
                return nil
            }
        }

        /// "Wie viel Prozent sind 12 von 80?", "What percent of 80 is 12?"
        private static func percentShare(in query: Query) -> ToolResult? {
            let text = query.text
            // Every shape names "percent" in some language or by its sign.
            guard text.contains("%") || Tools.matches(percentWord, text) else { return nil }
            for shape in shareRules {
                guard let match = shape.regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                      match.numberOfRanges == 3,
                      let first = Range(match.range(at: 1), in: text), let second = Range(match.range(at: 2), in: text),
                      let one = Tools.number(String(text[first]), style: query.numbers),
                      let two = Tools.number(String(text[second]), style: query.numbers) else { continue }
                let part = shape.partFirst ? one : two
                let base = shape.partFirst ? two : one
                let phrases = Tools.Phrases.for(query.language)
                let tree = Node.binary(.divide, .number(part), .number(base))
                let input = tree.written(language: query.language, phrases: phrases)
                do {
                    let share = try Exact.multiply(try tree.value(), Value(100))
                    let shown = Shown(share, language: query.language, phrases: phrases)
                    return ToolResult(tool: .calculator, input: input,
                                      sentence: input + (shown.rounded ? " ≈ " : " = ") + phrases.percent(shown.text) + Tools.fullStop(query.language),
                                      answersWholeQuestion: true, isError: false, language: query.language)
                } catch let failure as Failure {
                    return ToolResult(tool: .calculator, input: input,
                                      sentence: phrases.failure(failure).replacingOccurrences(of: "{input}", with: input),
                                      answersWholeQuestion: true, isError: true, language: query.language)
                } catch {
                    return nil
                }
            }
            return nil
        }

        private static let percentWord = Tools.compiled(
            "prozent|percent|pourcent|pour cent|porcentaje|percentuale|porcentagem|por cento|процент|відсотк|ποσοστό|パーセント|퍼센트|百分之")

        private static let shareRules: [(regex: NSRegularExpression, partFirst: Bool)] = shareShapes.compactMap { shape in
            let number = "(" + Tools.numberPattern + ")"
            let pattern = "^" + shape.pattern.replacingOccurrences(of: "N", with: number) + #"\s*[?.!。]*$"#
            return Tools.compiled(pattern).map { ($0, shape.partFirst) }
        }

        /// How the languages ask what share one number is of another. `N`
        /// stands for a number; `partFirst` says which one is the share.
        private static let shareShapes: [(pattern: String, partFirst: Bool)] = [
            (#"wie ?viel prozent (?:sind|ist|sind das|entsprechen) N von N"#, true),
            (#"N (?:sind|ist) wie ?viel prozent von N"#, true),
            (#"N von N (?:sind|ist) wie ?viel prozent"#, true),
            (#"what percent(?:age)? of N is N"#, false),
            (#"N is what percent(?:age)? of N"#, true),
            (#"what percent(?:age)? is N of N"#, true),
            (#"N (?:c'est|est|représente|représentent) (?:quel pourcentage|combien de pour ?cent) de N"#, true),
            (#"quel pourcentage de N représente N"#, false),
            (#"(?:qué|que) porcentaje de N es N"#, false),
            (#"(?:qué|que) porcentaje es N de N"#, true),
            (#"N es (?:qué|que) porcentaje de N"#, true),
            (#"che percentuale di N è N"#, false),
            (#"che percentuale è N di N"#, true),
            (#"N è che percentuale di N"#, true),
            (#"que porcentagem de N é N"#, false),
            (#"N é (?:quantos por cento|que porcentagem) de N"#, true),
            (#"сколько процентов составля(?:ет|ют) N от N"#, true),
            (#"N (?:это |- это )?сколько процентов от N"#, true),
            (#"скільки відсотків станов(?:ить|лять) N від N"#, true),
            (#"N (?:це |- це )?скільки відсотків від N"#, true),
            (#"τι ποσοστό του N είναι (?:το |τα )?N"#, false),
            (#"Nは\s*Nの何(?:%|パーセント)(?:ですか)?"#, true),
            (#"N[은는]\s*N의\s*몇\s*(?:%|퍼센트)(?:야|예요|인가요|입니까)?"#, true),
            (#"N(?:是|係)\s*N(?:的|嘅)百分之(?:几|幾|多少)"#, true),
        ]

        // MARK: - The parser

        enum Operation {
            case add, subtract, multiply, divide, power, modulo, percentOf
        }

        indirect enum Node {
            case number(Decimal)
            case pi
            case group(Node)
            case negate(Node)
            case percent(Node)
            case root(Node)
            case factorial(Node)
            case binary(Operation, Node, Node)

            /// A number alone is not a sum.
            var hasOperation: Bool {
                switch self {
                case .number, .pi: return false
                case .group(let inner), .negate(let inner), .percent(let inner): return inner.hasOperation
                default: return true
                }
            }
        }

        /// Sums and differences of products and quotients of powers, the
        /// way school writes them: "2 + 3 × 4" is 14, "-2^2" is -4,
        /// "2^3^2" is 2^9.
        struct Parser {
            let tokens: [Token]
            var position = 0
            /// Brackets inside brackets: a message is not a program.
            var depth = 0

            var isAtEnd: Bool { position == tokens.count }
            private var current: Token? { position < tokens.count ? tokens[position] : nil }

            mutating func expression() -> Node? {
                guard var left = term() else { return nil }
                while let token = current {
                    let operation: Operation
                    switch token {
                    case .plus: operation = .add
                    case .minus: operation = .subtract
                    default: return left
                    }
                    position += 1
                    guard let right = term() else { return nil }
                    left = .binary(operation, left, right)
                }
                return left
            }

            private mutating func term() -> Node? {
                guard var left = signed() else { return nil }
                while let token = current {
                    let operation: Operation
                    switch token {
                    case .times: operation = .multiply
                    case .divide: operation = .divide
                    case .modulo: operation = .modulo
                    case .of:
                        // "15 % von 80": only after a percentage.
                        guard case .percent = left else { return nil }
                        operation = .percentOf
                    default: return left
                    }
                    position += 1
                    guard let right = signed() else { return nil }
                    left = .binary(operation, left, right)
                }
                return left
            }

            private mutating func signed() -> Node? {
                switch current {
                case .minus:
                    position += 1
                    return signed().map { .negate($0) }
                case .plus:
                    position += 1
                    return signed()
                default:
                    return power()
                }
            }

            private mutating func power() -> Node? {
                guard let base = postfix() else { return nil }
                guard case .power = current else { return base }
                position += 1
                // The exponent may carry its own sign: "2^-3".
                guard let exponent = signed() else { return nil }
                return .binary(.power, base, exponent)
            }

            private mutating func postfix() -> Node? {
                guard var node = primary() else { return nil }
                while let token = current {
                    switch token {
                    case .percent: node = .percent(node)
                    case .factorial: node = .factorial(node)
                    default: return node
                    }
                    position += 1
                }
                return node
            }

            private mutating func primary() -> Node? {
                guard let token = current else { return nil }
                position += 1
                switch token {
                case .number(let value):
                    return .number(value)
                case .pi:
                    return .pi
                case .root:
                    // "Wurzel aus -4" has an answer too: that there is none.
                    if case .minus = current {
                        position += 1
                        return postfix().map { .root(.negate($0)) }
                    }
                    return postfix().map { .root($0) }
                case .open:
                    depth += 1
                    defer { depth -= 1 }
                    guard depth <= 12, let inner = expression(), case .close = current else { return nil }
                    position += 1
                    return .group(inner)
                default:
                    return nil
                }
            }
        }
    }
}
