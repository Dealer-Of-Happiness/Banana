//
//  MemoryText.swift
//  AIGoodbye
//
//  How memory and chat recall compare two pieces of text: the words that
//  carry meaning, reduced so that "wohne" finds "wohnt" and "Töchter" finds
//  "Tochter", in every app language, and the BM25 scoring both of them use.
//
//  Deliberately small and rule-based. A real stemmer per language would be
//  thirteen dependencies; what is needed here is only that a question finds
//  the fact or the earlier chat that shares its words.
//

import Foundation

nonisolated enum MemoryText {

    // MARK: - Folding

    /// Lower case, accents removed, "ß" as "ss", full-width forms as plain
    /// ones. Japanese kana keep their marks: folding them turns "が" into
    /// "か", which is another word.
    static func fold(_ text: String) -> String {
        let plain: String.CompareOptions = [.caseInsensitive, .widthInsensitive, .diacriticInsensitive]
        guard text.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) }) else {
            return text.replacingOccurrences(of: "ß", with: "ss").folding(options: plain, locale: nil).lowercased()
        }
        // Mixed text: everything but the kana is folded.
        var result = ""
        var pending = ""
        for character in text {
            if let scalar = character.unicodeScalars.first, (0x3040...0x30FF).contains(scalar.value) {
                if !pending.isEmpty {
                    result += fold(pending)
                    pending = ""
                }
                result.append(character)
            } else {
                pending.append(character)
            }
        }
        return result + (pending.isEmpty ? "" : fold(pending))
    }

    /// Text for deciding whether two facts say the same thing: folded,
    /// spaces collapsed, closing punctuation dropped.
    static func normalized(_ text: String) -> String {
        fold(text)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!?,;:。！？，、…\"'“”„«»"))
    }

    // MARK: - Terms

    /// The content words of `text`, reduced for matching. Order is kept and
    /// repeats stay in, so the result can be counted.
    ///
    /// - Latin, Cyrillic and Greek words lose their endings (`stem`) and the
    ///   small words of every app language are dropped.
    /// - Chinese and Japanese have no spaces: runs of ideographs and
    ///   katakana become overlapping pairs of characters, the usual way to
    ///   search them without a dictionary. Hiragana, which is mostly
    ///   grammar, only separates.
    /// - Korean words drop the particle at their end ("서울에" is "서울").
    static func terms(of text: String) -> [String] {
        var result: [String] = []
        var word = ""
        var run: [Character] = []

        func flushWord() {
            guard !word.isEmpty else { return }
            defer { word = "" }
            guard word.count >= 2, !stopWords.contains(word) else { return }
            if let first = word.unicodeScalars.first, (0xAC00...0xD7AF).contains(first.value) {
                result.append(withoutParticle(word))
            } else {
                result.append(stem(word))
            }
        }
        func flushRun() {
            guard !run.isEmpty else { return }
            defer { run = [] }
            if run.count == 1 {
                result.append(String(run[0]))
            } else {
                for index in 0..<(run.count - 1) {
                    result.append(String(run[index...index + 1]))
                }
            }
        }

        for character in fold(removingCJKStopWords(text)) {
            guard let scalar = character.unicodeScalars.first else { continue }
            if isIdeographOrKatakana(scalar) {
                flushWord()
                if cjkFunctionCharacters.contains(character) {
                    flushRun()
                } else {
                    run.append(character)
                }
            } else if character.isLetter && !(0x3040...0x309F).contains(scalar.value) || character.isNumber {
                flushRun()
                word.append(character)
            } else {
                flushWord()
                flushRun()
            }
        }
        flushWord()
        flushRun()
        return result
    }

    private static func isIdeographOrKatakana(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x30A0...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F:
            return true
        default:
            return false
        }
    }

    /// Single characters that are grammar in Chinese and Cantonese. They
    /// end a run instead of joining a pair: "我住在林道" is "住" and "林道".
    private static let cjkFunctionCharacters: Set<Character> = Set(
        "的了是在我你他她它們们吗嗎呢吧啊和与與也都很就这這那个個嘅係喺咗唔啲有不對对把被給给嗎"
    )

    /// Question words and fillers of Chinese, Cantonese and Japanese that
    /// would otherwise match every other question.
    private static let cjkStopWords: [String] = [
        "为什么", "為什麼", "什么", "什麼", "怎么", "怎麼", "哪里", "哪裡", "哪儿", "可以", "请问", "請問",
        "一下", "一个", "一個", "如何", "怎樣", "怎样", "是否", "乜嘢", "點解", "邊度", "可唔可以",
        "何", "誰", "何処", "下さい",
    ]

    private static func removingCJKStopWords(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) else { return text }
        var result = text
        for word in cjkStopWords { result = result.replacingOccurrences(of: word, with: " ") }
        return result
    }

    /// Korean particles and copula endings, longest first.
    private static let koreanParticles: [String] = [
        "이라는", "이라고", "입니다", "이에요", "에서", "으로", "에게", "한테", "까지", "부터", "라는", "라고",
        "예요", "이야", "은", "는", "이", "가", "을", "를", "에", "의", "도", "로", "와", "과", "만", "야",
    ]

    private static func withoutParticle(_ word: String) -> String {
        for particle in koreanParticles where word.count > particle.count + 1 && word.hasSuffix(particle) {
            return String(word.dropLast(particle.count))
        }
        return word
    }

    /// Endings that go, longest first, with the shortest stem each may leave.
    private static let latinEndings: [(String, Int)] = [
        ("ungen", 4), ("ing", 3), ("ung", 4), ("est", 4), ("en", 3), ("er", 4), ("es", 3), ("ed", 4),
        ("st", 4), ("e", 3), ("n", 3), ("a", 4), ("o", 4), ("t", 4),
    ]
    private static let cyrillicEndings: [(String, Int)] = [
        ("ами", 3), ("ями", 3), ("ого", 3), ("его", 3), ("ому", 3), ("ему", 3), ("ешь", 3), ("ете", 3),
        ("ишь", 3), ("ите", 3), ("ться", 3), ("ая", 3), ("яя", 3), ("ое", 3), ("ее", 3), ("ые", 3),
        ("ие", 3), ("ый", 3), ("ий", 3), ("ой", 3), ("ам", 3), ("ям", 3), ("ах", 3), ("ях", 3),
        ("ов", 3), ("ев", 3), ("ей", 3), ("ом", 3), ("ем", 3), ("ую", 3), ("юю", 3), ("ет", 3),
        ("ут", 3), ("ют", 3), ("ит", 3), ("ат", 3), ("ят", 3), ("ла", 3), ("ли", 3), ("ть", 3),
        ("ті", 3), ("а", 3), ("я", 3), ("о", 3), ("е", 3), ("ы", 3), ("и", 3), ("і", 3), ("у", 3),
        ("ю", 3), ("ь", 3), ("й", 3), ("л", 3), ("в", 3),
    ]
    private static let greekEndings: [(String, Int)] = [
        ("ους", 4), ("ων", 4), ("ος", 4), ("ης", 4), ("ας", 4), ("ες", 4), ("ου", 4), ("ει", 4),
        ("η", 4), ("α", 4), ("ο", 4), ("ι", 4), ("ε", 4), ("ω", 4), ("ς", 4), ("ν", 4),
    ]

    /// `word` (already folded) without its ending. No dictionary:
    /// "wohne", "wohnt" and "wohnen" all come out as "wohn", "daughters" as
    /// "daught". The result is only ever compared with other results.
    static func stem(_ word: String) -> String {
        // Numbers stay whole: "1987" is not a form of "198".
        guard word.count >= 4, let first = word.unicodeScalars.first,
              !word.contains(where: \.isNumber) else { return word }
        var word = word
        let endings: [(String, Int)]
        switch first.value {
        case 0x0400...0x052F: endings = cyrillicEndings
        case 0x0370...0x03FF: endings = greekEndings
        default:
            endings = latinEndings
            // The plural goes first, so "daughters" loses the same "er"
            // as "daughter". Not from a four-letter word: "Haus" stays.
            if word.count >= 5, word.hasSuffix("s"), !word.hasSuffix("ss") { word.removeLast() }
        }
        for (ending, shortest) in endings where word.count - ending.count >= shortest && word.hasSuffix(ending) {
            return String(word.dropLast(ending.count))
        }
        return word
    }

    /// Whether two stems are forms of one word: equal, or the shorter one is
    /// all but its last letter the start of the longer ("heis" from "heißt"
    /// and "heiss" from "heiße", "allergi" and "allergisch").
    static func related(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let shorter = min(a.count, b.count)
        guard shorter >= 4, abs(a.count - b.count) <= 3 else { return false }
        return a.commonPrefix(with: b).count >= max(4, shorter - 1)
    }

    // MARK: - Cost and cutting

    /// What `text` costs in the model's window, by the app's usual estimate
    /// (`MLXService.weightedLength`, about three characters per token).
    static func tokenCost(_ text: String) -> Int {
        text.isEmpty ? 0 : max(1, MLXService.weightedLength(of: text) / 3)
    }

    /// `text` cut to cost at most `tokens`: at the end of a sentence when
    /// one ends after the first quarter of what fits, otherwise at a space.
    /// A sentence rather than a few more words, because what is cut here
    /// is often an instruction, and "Never use" is the opposite of "Never
    /// use exclamation marks." Returns the text unchanged, and false, when
    /// it already fits.
    static func clip(_ text: String, toTokens tokens: Int) -> (text: String, wasCut: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tokenCost(trimmed) > tokens else { return (trimmed, false) }
        guard tokens > 0 else { return ("", !trimmed.isEmpty) }
        // Counted the way `MLXService.weightedLength` counts, but as the
        // text goes by: wide characters apart, so that their 2.3 is not
        // rounded down once per character.
        let allowance = tokens * 3
        var narrow = 0
        var wide = 0
        var end = trimmed.startIndex
        var lastSentence: String.Index?
        var lastSpace: String.Index?
        for index in trimmed.indices {
            let character = trimmed[index]
            var nextNarrow = narrow
            var nextWide = wide
            for scalar in character.unicodeScalars {
                switch scalar.value {
                case 0x2E80...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0x20000...0x2FA1F: nextWide += 1
                default: nextNarrow += 1
                }
            }
            if nextNarrow + Int(Double(nextWide) * 2.3) > allowance { break }
            narrow = nextNarrow
            wide = nextWide
            end = trimmed.index(after: index)
            if ".!?。！？\n".contains(character) { lastSentence = end }
            if character.isWhitespace { lastSpace = index }
        }
        let fitted = trimmed.distance(from: trimmed.startIndex, to: end)
        let quarter = trimmed.index(trimmed.startIndex, offsetBy: fitted / 4)
        let half = trimmed.index(trimmed.startIndex, offsetBy: fitted / 2)
        let cut: String.Index
        if let lastSentence, lastSentence > quarter {
            cut = lastSentence
        } else if let lastSpace, lastSpace > half {
            cut = lastSpace
        } else {
            cut = end
        }
        return (String(trimmed[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines), true)
    }

    /// One line: line breaks and runs of spaces become single spaces.
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    // MARK: - Small words

    /// The small words of the app's languages, folded. One set for all of
    /// them: the language of a short fact cannot be told reliably, and a
    /// word that is small in one language and meaningful in another
    /// ("die") costs a match only now and then.
    static let stopWords: Set<String> = Set(rawStopWords.split(separator: " ").map { fold(String($0)) })

    private static let rawStopWords = """
    a an the and or but if of to in on at by for with from as is are was were be been am do does did have has had \
    i me my mine you your yours he she it we they them his her its our their this that these those there here \
    what which who whom when where why how can could would should will shall may might must not no yes so than \
    then too very just about into over under again also any some more most such only own same up out off please \
    without within during before after while because \
    tell know want need get got let make like \
    der die das den dem des ein eine einen einem einer eines und oder aber wenn weil dass ob zu zum zur im in am an \
    auf aus bei mit nach von vor für über unter durch gegen ohne um bis ist sind war waren bin bist sein seid \
    habe hast hat haben hatte ich mich mir mein meine meinen meinem meiner meines du dich dir dein deine er sie es \
    wir uns ihr euch ihn ihm ihnen man was wer wie wo wann warum welche welcher welches kann kannst können nicht \
    kein keine ja nein auch noch schon nur sehr so dann doch mal bitte denn da hier dort diese dieser dieses \
    soll sollte muss will wird werden wurde \
    le la les un une des du de et ou mais si que qui quoi dans sur sous avec sans pour par en au aux ce cet cette \
    ces je tu il elle nous vous ils elles me te se mon ma mes ton ta tes son sa ses est sont suis es été être ai \
    as avons avez ont ne pas plus très où quand comment pourquoi quel quelle \
    el los las unos unas y o pero que quien como cuando donde por para con sin sobre entre al del lo le les \
    yo tú él ella nosotros ellos mi mis tu tus su sus es son soy eres está están he ha han hay no sí muy más \
    qué cuál cómo dónde cuándo \
    il lo gli i uno una e ma se che chi come quando dove perché per con senza su tra fra di da in a al allo alla \
    del dello della dei degli delle io tu lui lei noi voi loro mio mia miei mie tuo tua suo sua è sono sei ho hai \
    ha abbiamo hanno non sì molto più cosa quale \
    os as um uma uns umas mas ou que quem como quando onde porque por para com sem sobre entre ao aos à às do da \
    dos das no na nos nas eu tu ele ela nós vocês você eles elas meu minha meus minhas seu sua seus suas é são \
    sou está estão tenho tem temos têm não sim muito mais qual \
    и в во не что он на я с со как а то все она так его но да ты к у же вы за бы по только ее мне было вот от \
    меня еще нет о из ему теперь когда даже ну ли если уже или ни быть был него до вас нибудь вам ведь там \
    потом себя ей может они тут где есть надо ней для мы тебя их чем была сам чтоб без будто чего раз тоже \
    себе под будет ж тогда кто этот того потому этого какой совсем ним здесь этом один почти мой моя мое мои \
    тем чтобы нее сейчас были куда зачем всех никогда можно при об это эта эти очень пожалуйста \
    і й та що він вона воно вони ми ви ти я не на в у з із до за по від для про як але або чи це цей ця ці той \
    та те мій моя моє мої твій його її їх є був була було були буде так ні дуже де коли чому хто який яка \
    яке які мене мені тебе тобі нас вас будь ласка \
    ο η το οι τα του της των τον την ένας μια ένα και ή αλλά αν ότι πως που σε με από για προς χωρίς πάνω κάτω \
    εγώ εσύ αυτός αυτή αυτό εμείς εσείς αυτοί μου σου μας σας τους είμαι είσαι είναι είμαστε είστε έχω έχεις \
    έχει δεν μην ναι όχι πολύ πιο τι ποιος ποια ποιο πού πότε γιατί πώς να θα στο στη στην στον στα στις στους \
    저는 나는 제가 내가 저 나 제 내 우리 그 이 것 수 좀 더 잘 뭐 무엇 어디 언제 왜 어떻게 그리고 하지만
    """
}

// MARK: - BM25

/// A small in-memory BM25 index over tokenised texts (`MemoryText.terms`).
/// Used for picking the remembered facts that fit a question
/// (`MemorySelector`) and the earlier exchanges that do (`ChatRecall`).
nonisolated struct LexicalIndex: Sendable {

    struct Hit: Sendable, Equatable {
        /// Position of the document in the array the index was built from.
        let document: Int
        /// BM25 score: comparable only within one search.
        let score: Double
        /// Share of the question's weight found in the document, 0 to 1.
        /// A rare word found counts for more than a common one.
        let coverage: Double
        /// How many different words of the question were found.
        let matchedTerms: Int
    }

    private struct Posting: Sendable {
        let document: Int
        let count: Int
    }

    private var postings: [String: [Posting]] = [:]
    /// Terms by their first four letters, to find the inflected forms of a
    /// question's word without comparing it to the whole vocabulary.
    private var byPrefix: [String: [String]] = [:]
    private var lengths: [Int] = []
    private var averageLength = 1.0

    var count: Int { lengths.count }

    init(documents: [[String]]) {
        lengths = documents.map(\.count)
        let total = lengths.reduce(0, +)
        averageLength = documents.isEmpty ? 1 : max(1, Double(total) / Double(documents.count))
        for (index, terms) in documents.enumerated() {
            var counts: [String: Int] = [:]
            for term in terms { counts[term, default: 0] += 1 }
            for (term, count) in counts {
                if postings[term] == nil, term.count >= 4 {
                    byPrefix[String(term.prefix(4)), default: []].append(term)
                }
                postings[term, default: []].append(Posting(document: index, count: count))
            }
        }
    }

    /// In how many documents `term` or an inflected form of it occurs.
    func documentFrequency(of term: String) -> Int {
        var documents = Set<Int>()
        for candidate in forms(of: term) {
            for posting in postings[candidate.term] ?? [] { documents.insert(posting.document) }
        }
        return documents.count
    }

    /// `term` as it is in the index, and its inflected forms there with
    /// the weight a match through them gets.
    private func forms(of term: String) -> [(term: String, weight: Double)] {
        var candidates: [(String, Double)] = postings[term] == nil ? [] : [(term, 1.0)]
        if term.count >= 4, let bucket = byPrefix[String(term.prefix(4))] {
            for other in bucket where other != term && MemoryText.related(term, other) {
                candidates.append((other, 0.8))
            }
        }
        // The plural of a three-letter word, which `stem` leaves alone
        // and `related` finds too short: "dog" and "dogs".
        if term.count == 3, postings[term + "s"] != nil {
            candidates.append((term + "s", 0.8))
        } else if term.count == 4, term.hasSuffix("s"), postings[String(term.dropLast())] != nil {
            candidates.append((String(term.dropLast()), 0.8))
        }
        return candidates
    }

    /// Documents that share a word with `query`, best first.
    ///
    /// An inflected form of a word ("wohnt" for "wohne") counts at four
    /// fifths of an exact match.
    ///
    /// - Parameter absentTermWeight: how much a word of the question that
    ///   occurs in no document at all counts in `coverage`. 1 where a fact
    ///   must answer most of a question; less where the question naturally
    ///   has words the earlier text lacks ("how did that recipe go again").
    /// - Parameter assumedSize: weigh words as if the index held at least
    ///   this many documents. With one or two documents every word found
    ///   is "common" (it is in most of them) and weighs next to nothing
    ///   against a word that is in none: asked "What day is the plumber
    ///   coming?", the one earlier chat about the plumber covered 46% of
    ///   the question's weight with two of its three words, and was not
    ///   recalled. 0 takes the index as it is.
    func search(_ query: [String], absentTermWeight: Double = 1, assumedSize: Int = 0) -> [Hit] {
        let k1 = 1.2
        let b = 0.75
        let size = max(Double(lengths.count), Double(assumedSize))
        var scores: [Int: (score: Double, weight: Double, terms: Int)] = [:]
        var totalWeight = 0.0

        // Sorted, so the sums come out the same on every run.
        for term in Set(query).sorted() {
            var best: [Int: Double] = [:]
            for (candidate, weight) in forms(of: term) {
                for posting in postings[candidate] ?? [] {
                    let frequency = Double(posting.count)
                    let norm = k1 * (1 - b + b * Double(lengths[posting.document]) / averageLength)
                    let value = weight * frequency * (k1 + 1) / (frequency + norm)
                    if value > best[posting.document] ?? 0 { best[posting.document] = value }
                }
            }
            let found = Double(best.count)
            let idf = log(1 + (size - found + 0.5) / (found + 0.5))
            totalWeight += best.isEmpty ? idf * absentTermWeight : idf
            for (document, value) in best {
                var entry = scores[document] ?? (0, 0, 0)
                entry.score += idf * value
                entry.weight += idf
                entry.terms += 1
                scores[document] = entry
            }
        }
        guard totalWeight > 0 else { return [] }
        return scores
            .map { Hit(document: $0.key, score: $0.value.score, coverage: $0.value.weight / totalWeight, matchedTerms: $0.value.terms) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.document < $1.document }
    }
}
