//
//  UnknownSubject.swift
//  AIGoodbye
//
//  "Erzähl mir was über Igel-the-Lotti-Rocker": a name somebody made up,
//  asked about as if it were known.
//
//  The people guard asks the model on the side whether it knows a person
//  before it lets the model answer about one (`PeopleGuard`). It finds the
//  person by a first and a last name. A tester's stage name, four words
//  joined by hyphens, German and English mixed, has neither: the model was
//  asked whom the message is about, named nobody, and then wrote a German
//  pop group called "Lotti", a song from 2014, an album from 2015 and
//  music videos, in the same chat in which "Erzähl mir was über Jonas von
//  Halden" got the honest "Ich weiß nicht, wer das ist".
//
//  Two things give the app reason to take what a message asks about for a
//  name the model cannot know:
//
//  - The user has it in their own word list (the names of the recorder
//    and the translator), or has said what it is (a remembered fact, a
//    sentence of this chat). Then the app knows more than the model does,
//    says what it knows and where from, and that it knows nothing else.
//  - Its shape: parts joined by hyphens. That alone is the shape of
//    Rolls-Royce, Baden-Württemberg, Spider-Man and Saint-Exupéry too, so
//    the model is asked three side questions about the name, and it is a
//    name nobody knows when two of the three say no. On 102 hyphenated
//    names (45 made up, 57 real) that took 2 made-up ones for known and
//    no real one for unknown on Qwen3.5 0.8B, and none either way on the
//    2B (`evals/RESULTS.md`, `evals/scenarios/coined.py`). One question
//    alone was wrong about 3 and 2 of them on the 0.8B.
//
//  With Online lookup on, one no is enough: the lookup that follows either
//  finds an article to answer from or finds nothing, which is evidence of
//  its own.
//

import Foundation

nonisolated enum UnknownSubject {

    /// What the app has from the user about a name.
    struct Known: Equatable, Sendable {
        /// It is in the user's word list.
        var listed = false
        /// What the user said about it: remembered facts and statements
        /// of this chat that have the name.
        var notes: [String] = []

        var isEmpty: Bool { !listed && notes.isEmpty }
    }

    /// What a message asks about, when the app has reason to doubt that
    /// the model knows it.
    struct Candidate: Equatable, Sendable {
        /// As the user wrote it.
        let subject: String
        /// The most parts joined by hyphens in one of its words:
        /// "Igel-the-Lotti-Rocker" has four, "Jean-Paul Sartre" two.
        let parts: Int
        let known: Known
    }

    // MARK: - What a message asks about

    /// X of "Erzähl mir was über X", "Wer ist X?", "Was ist X?", "Infos
    /// über X" and the same in the other app languages; nil for any other
    /// message, for a long one, and when X is "ein ..." or "a ...": a
    /// thing of a kind, not a name.
    static func subject(in question: String) -> String? {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard (3...140).contains(text.count), !text.contains("\n") else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for regex in askingRegexes {
            guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges >= 2,
                  let found = Range(match.range(at: 1), in: text) else { continue }
            var words = text[found].trimmingCharacters(in: edges).split(separator: " ").map(String.init)
            guard let first = words.first, !indefiniteArticles.contains(first.lowercased()) else { return nil }
            while words.count > 1, let first = words.first, definiteArticles.contains(first.lowercased()) { words.removeFirst() }
            while words.count > 1, let last = words.last, trailingWords.contains(last.lowercased()) { words.removeLast() }
            let subject = words.joined(separator: " ").trimmingCharacters(in: edges)
            guard (2...60).contains(subject.count), words.count <= 6, subject.contains(where: \.isLetter),
                  !pointingWords.contains(subject.lowercased()) else { return nil }
            return subject
        }
        return nil
    }

    /// The most parts joined by hyphens in one word of `subject`, when the
    /// word is written as a name: with a capital letter somewhere, or in a
    /// script that has none. "mother-in-law" is no name.
    static func parts(of subject: String) -> Int {
        var most = 1
        for word in subject.split(separator: " ") {
            let pieces = word.split(whereSeparator: { hyphens.contains($0) }).filter { $0.contains(where: \.isLetter) }
            let cased = word.filter { $0.isUppercase || $0.isLowercase }
            guard pieces.count >= 2, cased.isEmpty || cased.contains(where: \.isUppercase) else { continue }
            most = max(most, pieces.count)
        }
        return most
    }

    /// What joins the parts of a name: the hyphen, its two typographic
    /// forms, and the dot Japanese puts between the words of a foreign name.
    private static let hyphens: Set<Character> = ["-", "\u{2010}", "\u{2011}", "・"]

    /// The subject of `question` as a candidate, or nil when the app has
    /// no reason to doubt the model: a name without a hyphen that the
    /// user never listed or spoke of, or a place of the app's own table.
    ///
    /// - Parameters:
    ///   - knownNames: the user's word list.
    ///   - notes: remembered facts and what the user stated in this chat.
    ///   - isKnownPlace: whether the app's place table has the name.
    static func candidate(in question: String, knownNames: [String], notes: [String],
                          isKnownPlace: (String) -> Bool = { _ in false }) -> Candidate? {
        guard let subject = subject(in: question), !isKnownPlace(subject) else { return nil }
        let typed = folded(subject)
        guard !typed.isEmpty else { return nil }
        var known = Known()
        known.listed = knownNames.contains { folded($0) == typed }
        let wanted = " " + typed + " "
        known.notes = notes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 240 && (" " + folded($0) + " ").contains(wanted) }
        let joined = parts(of: subject)
        guard joined >= 2 || !known.isEmpty else { return nil }
        return Candidate(subject: subject, parts: joined, known: known)
    }

    /// Lower case, without accents, everything but letters and digits as
    /// one space: "Igel-the-Lotti-Rocker" and "igel the lotti rocker" are
    /// the same name.
    static func folded(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(plain.map { $0.isLetter || $0.isNumber ? $0 : " " })
            .split(separator: " ").joined(separator: " ")
    }

    // MARK: - Whether the model knows it

    /// What the side questions say.
    enum Verdict: Equatable, Sendable {
        /// The model says it knows the name: it answers.
        case known
        /// The model could not be asked, and neither the user's words
        /// nor the name's shape settle it: it answers, as before.
        case undecided
        /// Nobody knows it: the app answers.
        case unknown
        /// One side question said no and Online lookup is on: the app's
        /// answer stands only if the lookup finds nothing.
        case unknownUnlessLookedUp
    }

    /// The three side questions about a name: whether it exists, whether
    /// the model knows what it is, and whether it is a real, well-known
    /// name. None is reliable alone, and which one fails depends on the
    /// model: Qwen3.5 0.8B is best at the first (it says "no" to 68 of 76
    /// made-up names and "yes" to 105 of 108 real ones) and calls a
    /// third of the made-up names "real, well-known"; the 2B says of 18
    /// made-up names in 45 that they exist and is never wrong on the
    /// other two (`evals/RESULTS.md`).
    static func probes(for subject: String) -> [String] {
        [
            "Does «\(subject)» exist? Answer only yes or no.",
            "Question: «Was ist \(subject)?» Do you know for certain what «\(subject)» is, from your training? Answer only yes or no.",
            "Is «\(subject)» a real, well-known name that you know for certain (a person, place, company, product, work or character)? Answer only yes or no.",
        ]
    }

    /// Whether the model knows `candidate`: unknown when two of the three
    /// side questions say no. The third is only asked when the first two
    /// disagree, or when one no is enough.
    ///
    /// Without a model to ask (none loaded, or one that answers neither
    /// yes nor no), a name of four words the user listed or spoke of is
    /// still not something a model knows; anything else is left to it.
    ///
    /// - Parameter probe: asks the loaded model a short side question
    ///   (prompt, maximum tokens), see `PeopleGuard.resolve`.
    static func verdict(for candidate: Candidate, lookupIsOn: Bool,
                        probe: (String, Int) async -> String?) async -> Verdict {
        let questions = probes(for: candidate.subject)
        var yes = 0
        var no = 0
        for (index, question) in questions.enumerated() {
            // Decided after two: both no, or both yes with no lookup to
            // settle a single doubt.
            if index == 2, no == 2 || (yes == 2 && !lookupIsOn) { break }
            switch await probe(question, 4).flatMap(TurnContext.yesOrNo) {
            case true?: yes += 1
            case false?: no += 1
            case nil: break
            }
        }
        if yes + no == 0 { return !candidate.known.isEmpty && candidate.parts >= 3 ? .unknown : .undecided }
        if no >= 2 { return .unknown }
        if no == 1, lookupIsOn { return .unknownUnlessLookedUp }
        return .known
    }

    // MARK: - The app's answer

    /// What the app says about a name nobody knows: what the user's word
    /// list and their own words say about it, if they do, and that it has
    /// nothing else. In the tone of the answer about an unknown person.
    static func answer(for candidate: Candidate, language: AppLanguage) -> String {
        let phrases = Phrases.for(language)
        let name = phrases.quote.replacingOccurrences(of: "{name}", with: candidate.subject)
        guard !candidate.known.isEmpty else { return phrases.unknown.replacingOccurrences(of: "{name}", with: name) }
        var sentences: [String] = []
        if candidate.known.listed { sentences.append(phrases.listed.replacingOccurrences(of: "{name}", with: name)) }
        let notes = candidate.known.notes.prefix(3)
        if let stated = notes.first(where: { statesOwnName($0, candidate.subject) }) {
            let stage = stated.lowercased().range(of: stageWords, options: .regularExpression) != nil
            sentences.append((stage ? phrases.saidStage : phrases.saidName).replacingOccurrences(of: "{name}", with: name))
        } else if !notes.isEmpty {
            let quoted = notes.map { phrases.quote.replacingOccurrences(of: "{name}", with: $0) }.joined(separator: " ")
            sentences.append(phrases.said.replacingOccurrences(of: "{notes}", with: quoted))
        }
        return (sentences + [phrases.nothingMore]).joined(separator: " ")
    }

    /// "X ist mein Künstlername.", "My name is X": a note that says
    /// nothing but that the name is the user's.
    private static func statesOwnName(_ note: String, _ subject: String) -> Bool {
        let rest = folded(note).replacingOccurrences(of: folded(subject), with: " ")
        let words = rest.split(separator: " ")
        return words.count <= 5 && note.lowercased().range(of: ownNameWords, options: .regularExpression) != nil
    }

    // MARK: - Words

    private static let edges = CharacterSet(charactersIn: " ?!.,;:¿¡？！。、«»\"“”„‚‘’'「」『』\u{037E}")

    /// A thing of a kind follows, not a name: "Was ist ein Mund-Nasen-Schutz?".
    private static let indefiniteArticles: Set<String> = [
        "ein", "eine", "einen", "einem", "einer", "eines", "a", "an", "un", "une", "una", "uno", "um", "uma", "ένας", "μια",
        "μία", "ένα",
    ]

    private static let definiteArticles: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "the", "le", "la", "les", "el", "los", "las", "il", "lo", "gli", "i", "o",
        "os", "as", "ο", "η", "το", "οι", "τα", "τον", "την", "του", "της",
    ]

    private static let trailingWords: Set<String> = [
        "bitte", "please", "eigentlich", "genau", "denn", "nochmal", "überhaupt", "exactly", "actually", "again",
        "пожалуйста", "favore", "favor", "plaît",
    ]

    /// Words that point at something instead of naming it, and the ones
    /// other answers of the app are for.
    private static let pointingWords: Set<String> = [
        "das", "dies", "dieses", "es", "er", "sie", "du", "dich", "dir", "ich", "mich", "mir", "wir", "uns", "this", "that",
        "it", "he", "she", "you", "yourself", "me", "us", "ça", "cela", "toi", "moi", "esto", "eso", "ti", "mí", "questo",
        "te", "isto", "isso", "você", "mim", "это", "ты", "тебя", "тебе", "я", "мне", "це", "ти", "тебе", "мене",
        "αυτό", "εσένα", "εμένα", "これ", "それ", "あなた", "私", "이것", "그것", "너", "나", "这个", "這個", "你", "我", "呢個",
        "aigoodbye",
    ]

    /// "mein Künstlername", "my name" and the like, in a note.
    private static let ownNameWords =
        #"\b(?:mein|meine|my|mon|mi|il mio|meu|o meu)\s+(?:\w+\s+)?(?:künstlername|bühnenname|pseudonym|spitzname|name|vorname|stage name|artist name|pen name|nickname|nom d'artiste|nom de scène|pseudonyme|surnom|nom|nombre artístico|seudónimo|apodo|nombre|nome d'arte|pseudonimo|soprannome|nome artístico|pseudônimo|apelido|nome)\b|\bich hei(?:ß|ss)e\b|\bi am called\b|\bje m'appelle\b|\bme llamo\b|\bmi chiamo\b|\bme chamo\b|(?:мой|моё|мое)\s+(?:творческий\s+)?(?:псевдоним|имя)|меня зовут|(?:мій|моє)\s+(?:творчий\s+)?(?:псевдонім|ім'я)|мене звати|(?:καλλιτεχνικό μου όνομα|ψευδώνυμό μου|όνομά μου)|με λένε|(?:私|僕|俺)の(?:芸名|ペンネーム|名前)|(?:제|내|저의|나의)\s*(?:예명|활동명|필명|이름)|我(?:的|嘅)(?:艺名|藝名|笔名|筆名|名字|名)|我叫"#

    /// A stage name, among them.
    private static let stageWords =
        #"künstler|bühnen|pseudonym|stage|artist|pen name|nom d'artiste|nom de scène|artístic|seudónimo|nome d'arte|pseudônimo|псевдоним|псевдонім|καλλιτεχνικ|ψευδώνυμ|芸名|ペンネーム|예명|활동명|필명|艺名|藝名|笔名|筆名"#

    /// How the app's languages ask who or what something is, or to be told
    /// about it. The group is what they ask about.
    private static let askingRegexes: [NSRegularExpression] = [
        // German
        #"^(?:und |sag mir,? |weißt du,? )?(?:wer|was) (?:ist|sind|war|waren) (?:eigentlich |denn |genau )?(.+)$"#,
        #"^(?:bitte )?erzähl(?:e|t)? (?:mir |uns )?(?:bitte )?(?:mal )?(?:etwas |was |mehr |alles )?(?:über|von) (.+)$"#,
        #"^was (?:weißt|kannst) du (?:mir )?(?:alles )?(?:über|von|zu) (.+?)(?: sagen| erzählen)?$"#,
        #"^(?:gib mir |hast du )?(?:infos?|informationen|details) (?:über|zu|von) (.+)$"#,
        #"^kennst du (.+)$"#,
        // English
        #"^(?:and |so |tell me,? )?(?:who|what)(?:'s|’s| is| are| was| were) (.+)$"#,
        #"^(?:please )?tell me (?:more |something |a bit |all )?about (.+)$"#,
        #"^what do you know about (.+)$"#,
        #"^(?:give me |any )?(?:info|information|details) (?:about|on) (.+)$"#,
        #"^(?:do you know|have you heard of) (.+)$"#,
        // French
        #"^(?:qui|qu'est-ce que|qu’est-ce que|qu'est-ce qu'|c'est quoi|c’est quoi|c'est qui) (?:est |était |sont )?(.+)$"#,
        #"^parle-moi (?:de |d'|d’|du |des )(.+)$"#,
        #"^que sais-tu (?:de |d'|d’|du |des |sur )(.+)$"#,
        #"^(?:infos?|informations?) sur (.+)$"#,
        #"^connais-tu (.+)$"#,
        // Spanish
        #"^¿?(?:quién|quien|qué|que) (?:es|fue|era|son) (.+)$"#,
        #"^(?:háblame|cuéntame) (?:algo )?(?:de|sobre) (.+)$"#,
        #"^¿?(?:qué|que) sabes (?:de|sobre) (.+)$"#,
        #"^info(?:rmación)? sobre (.+)$"#,
        #"^¿?conoces (?:a )?(.+)$"#,
        // Italian
        #"^chi (?:è|era|fu|sono) (.+)$"#,
        #"^(?:che )?cos(?:'è|’è|a è|a sono) (.+)$"#,
        #"^(?:parlami|raccontami) (?:qualcosa )?(?:di |del |della |dei |delle |dell'|dell’|su )(.+)$"#,
        #"^cosa sai (?:di |del |della |su )(.+)$"#,
        #"^info(?:rmazioni)? su (.+)$"#,
        #"^conosci (.+)$"#,
        // Portuguese
        #"^quem (?:é|foi|era|são) (.+)$"#,
        #"^o que (?:é|são) (.+)$"#,
        #"^(?:me fale|fale-me|fala-me|me conte|conte-me) (?:de|sobre|do|da) (.+)$"#,
        #"^o que você sabe sobre (.+)$"#,
        #"^info(?:rmações|rmação)? sobre (.+)$"#,
        #"^(?:você )?conhece (.+)$"#,
        // Russian
        #"^(?:кто|что) (?:такой|такая|такие|такое|это|был|была) (.+)$"#,
        #"^расскажи (?:мне )?(?:что-нибудь )?(?:о|об|про) (.+)$"#,
        #"^что ты знаешь (?:о|об|про) (.+)$"#,
        #"^информаци[яюи] (?:о|об|про) (.+)$"#,
        // Ukrainian
        #"^(?:хто|що) (?:такий|така|такі|таке|це|був|була) (.+)$"#,
        #"^розкажи (?:мені )?(?:щось )?(?:про|о) (.+)$"#,
        #"^що ти знаєш про (.+)$"#,
        #"^інформаці[яюї] про (.+)$"#,
        // Greek
        #"^(?:ποιος|ποια|ποιο|τι) (?:είναι|ήταν) (.+)$"#,
        #"^πες μου (?:κάτι )?για (.+)$"#,
        #"^τι ξέρεις για (.+)$"#,
        #"^πληροφορίες για (.+)$"#,
        // Japanese, Korean, Chinese: the subject comes first.
        #"^(.+?)(?:とは|って|は)(?:誰|だれ|何|なに|なん)(?:ですか|なの|だ)?[?？。]?$"#,
        #"^(.+?)(?:について|のこと)(?:を)?(?:教えて|説明して)(?:ください)?[。]?$"#,
        #"^(.+?)の(?:情報|プロフィール)[。]?$"#,
        #"^(.+?)(?:은|는|이|가|란|이란)? ?(?:누구|뭐|무엇)(?:야|예요|에요|인가요|입니까|니)?[?？]?$"#,
        #"^(.+?)에 대해 ?(?:알려|설명해|말해) ?(?:줘|주세요)?[.]?$"#,
        #"^(.+?)에 대한 정보[.]?$"#,
        #"^(?:谁是|誰是|什么是|什麼是|邊個係|乜嘢係|咩係)(.+)$"#,
        #"^(.+?)(?:是|係)(?:谁|誰|什么|什麼|邊個|乜嘢|咩)(?:呢|呀|啊)?[?？]?$"#,
        #"^(?:介绍一下|介紹一下|关于|關於|讲讲|講講|講下|说说|說說)(.+)$"#,
        #"^(.+?)(?:的|嘅)(?:资料|資料|信息|简介|簡介)[。]?$"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
}
