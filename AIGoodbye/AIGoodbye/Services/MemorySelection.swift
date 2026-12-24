//
//  MemorySelection.swift
//  AIGoodbye
//
//  Which remembered facts go with a message. Until 4.0 the newest facts
//  that fitted went into the system prompt, all of them, every turn: fifty
//  facts were the limit, and a question about a recipe carried the user's
//  employer along. Now the pinned facts always go, and of the rest only
//  those that have to do with the question:
//
//  1. words in common, in any app language (`MemoryText`, BM25),
//  2. the same subject in other words ("What can I cook tonight?" and "I'm
//     vegetarian"), from a small table of subjects (`MemoryConcepts`),
//  3. and when nothing fits, a few of the most recent, for the models
//     large enough not to be distracted by them.
//
//  Sentence similarity from the system's `NLEmbedding` can be switched on
//  (`embedder: .system`) and then only orders the facts found by 1 and 2.
//  It was meant to find facts by itself, and measured it cannot: see
//  `MemorySelector.similarityWeight`. It is off unless asked for, because
//  each sentence model is tens of megabytes next to the language model.
//

import Foundation
import NaturalLanguage

// MARK: - Subjects

/// Subjects a question and a fact can share without sharing a word:
/// food, home, family, work. A short list of words per subject, in the
/// app's languages, most of them German and English.
nonisolated enum MemoryConcepts {

    /// Subject, the single-valued things its words name, and the words.
    private static let groups: [(name: String, slots: [MemoryRules.Slot], words: String)] = [
        ("name", [.name, .callName], """
            name names named heiße heißt heißen nennen vorname nachname nom prénom appelle appelles \
            nombre llamo llamas nome chiamo chiami chamo chama имя зовут ім'я звати όνομα λένε 名前 名字 叫 이름
            """),
        ("home", [.home], """
            live lives living wohne wohnt wohnst wohnen wohnort lebe lebst address adresse home zuhause hometown \
            town city stadt nearby near nähe umgebung gegend local neighbourhood neighborhood habite habites ville \
            vivo vives ciudad abito abiti città moro mora cidade живу живешь город адрес мешкаю місто μένω πόλη \
            住在 住んで 住所 살아요 사는 住址 地址
            """),
        ("birthday", [.birthday], """
            birthday geburtstag geboren born anniversaire cumpleaños compleanno aniversário рождения народження \
            γενέθλια 誕生日 生日 생일
            """),
        // The same subject as the birthday (asked "how old am I?", the
        // date of birth is the answer), but its own slot.
        ("birthday", [.age], """
            old age alt alter âge edad età idade лет возраст вік років ηλικία 年齢 何歳 几岁 幾歲 나이
            """),
        ("work", [.job, .employer, .studies], """
            job jobs beruf arbeit arbeite arbeitest arbeitet arbeiten kollegen colleague colleagues \
            office büro boss chef career karriere profession employer arbeitgeber company firma travail travaille \
            métier trabajo trabajas lavoro lavori trabalho trabalha работа работаю робота працюю δουλειά δουλεύω \
            仕事 職業 직업 工作 上班
            """),
        ("food", [.diet], """
            eat eats eating food meal meals cook cooking recipe recipes dinner lunch breakfast restaurant snack \
            diet essen esse isst kochen koche gericht gerichte rezept rezepte abendessen mittagessen frühstück \
            ernährung vegetarisch vegetarier vegetarierin vegan veganer veganerin vegetarian allergic allergy \
            allergie allergisch allergien manger mange cuisine cuisiner recette dîner déjeuner végétarien \
            végétarienne allergique comer comida cocinar receta cena almuerzo vegetariano vegetariana alérgico \
            alérgica mangiare mangio cucinare ricetta pranzo allergico allergica receita jantar almoço cozinhar \
            ем еда рецепт готовить ужин обед вегетарианец вегетарианка аллергия їсти їжа готувати вечеря обід \
            вегетаріанець вегетаріанка алергія τρώω φαγητό συνταγή μαγειρεύω χορτοφάγος αλλεργία 食べ 料理 \
            レシピ アレルギー ベジタリアン 먹을 음식 요리 레시피 알레르기 채식주의자 做饭 做飯 煮飯 食谱 食譜 过敏 過敏 吃素 食素 晚餐 午餐
            """),
        ("family", [.relation], """
            family familie daughter daughters son sons tochter töchter sohn söhne kind kinder kids children wife \
            husband mother father mutter vater bruder schwester brother sister eltern parents famille fille fils \
            femme mari mère père enfant enfants familia hija hijo esposa esposo madre padre niños famiglia figlia \
            figlio moglie marito bambini família filha filho mãe pai crianças семья дочь сын жена муж мама папа \
            дети сім'я донька син дружина чоловік діти οικογένεια κόρη γιος παιδιά 家族 息子 子供 가족 아들 아내 \
            남편 아이 家人 女儿 女兒 儿子 兒子 老婆 老公 太太 先生 孩子 小孩
            """),
        ("pets", [], """
            dog dogs cat cats pet pets hund hunde katze katzen kater haustier haustiere feed füttern futter vet \
            tierarzt gassi chien chat perro gato cane gatto cachorro собака кошка пес кіт σκύλος γάτα ペット \
            강아지 고양이 宠物 寵物
            """),
        ("leisure", [], """
            hobby hobbies leisure freizeit weekend wochenende activity activities aktivität aktivitäten outdoor \
            outdoors draußen sport sports hiking hike wandern wandere wanderung cycling bike radfahren fahrrad \
            running jogging laufen joggen swimming schwimmen climbing klettern skiing skifahren yoga gym \
            fitness trip ausflug ausflüge loisirs randonnée vélo deporte senderismo ocio escursione \
            passatempo lazer trilha хобби поход хобі похід χόμπι πεζοπορία 趣味 ハイキング 취미 등산 爱好 愛好 興趣 兴趣 嗜好 徒步 健行 爬山 登山
            """),
        ("language", [.language, .nativeLanguage], """
            language languages sprache sprachen speak spreche sprichst langue langues idioma idiomas lingua \
            lingue língua язык мова γλώσσα 言語 언어 语言 語言
            """),
    ]

    private struct Entry: Sendable {
        var subjects: Set<String> = []
        var slots: Set<String> = []
    }

    /// Stem to its subjects and slots, and the stems by their first four
    /// letters for the inflected forms.
    private static let table: (byStem: [String: Entry], byPrefix: [String: [String]]) = {
        var byStem: [String: Entry] = [:]
        for group in groups {
            // As `MemoryText.terms` would produce them from a message, and
            // each word's own stem as well: a word of this table may be one
            // that `terms` drops from running text.
            let stems = MemoryText.terms(of: group.words)
                + group.words.split(whereSeparator: { $0.isWhitespace }).map { MemoryText.stem(MemoryText.fold(String($0))) }
            for stem in stems {
                byStem[stem, default: Entry()].subjects.insert(group.name)
                byStem[stem, default: Entry()].slots.formUnion(group.slots.map(\.rawValue))
            }
        }
        var byPrefix: [String: [String]] = [:]
        for stem in byStem.keys where stem.count >= 4 {
            byPrefix[String(stem.prefix(4)), default: []].append(stem)
        }
        return (byStem, byPrefix)
    }()

    private static func entries(for terms: [String]) -> [Entry] {
        var result: [Entry] = []
        for term in Set(terms) {
            if let exact = table.byStem[term] {
                result.append(exact)
            } else if term.count >= 4, let bucket = table.byPrefix[String(term.prefix(4))] {
                for other in bucket where MemoryText.related(term, other) {
                    if let entry = table.byStem[other] { result.append(entry) }
                }
            }
        }
        return result
    }

    /// The subjects `terms` (from `MemoryText.terms`) touch.
    static func concepts(in terms: [String]) -> Set<String> {
        entries(for: terms).reduce(into: Set<String>()) { $0.formUnion($1.subjects) }
    }

    /// The single-valued things (`MemoryRules.Slot` raw values) that
    /// `terms` name and nothing else: "name" for "my name", "home" for
    /// "meinen Wohnort". Empty as soon as one term is not the word for
    /// such a thing: "that I live in Konstanz" names a town, not the slot,
    /// and must not be read as "whatever I said about where I live".
    static func slots(in terms: [String]) -> Set<String> {
        var result = Set<String>()
        for term in Set(terms) {
            let named = entries(for: [term]).reduce(into: Set<String>()) { $0.formUnion($1.slots) }
            guard !named.isEmpty else { return [] }
            result.formUnion(named)
        }
        return result
    }
}

// MARK: - Sentence similarity

/// Turns a sentence into a vector, for the languages the system can.
/// A value with a closure, so tests can pass their own and never depend on
/// which embedding files a simulator happens to have.
nonisolated struct MemoryEmbedder: Sendable {

    /// The vector of `text` in `language`'s model, or nil when there is none.
    let vector: @Sendable (_ text: String, _ language: NLLanguage) -> [Double]?

    init(vector: @escaping @Sendable (_ text: String, _ language: NLLanguage) -> [Double]?) {
        self.vector = vector
    }

    /// `NLEmbedding.sentenceEmbedding`, for the languages the system has a
    /// sentence model for (English, German and Italian on macOS 27).
    static let system = MemoryEmbedder { text, language in
        SystemSentenceEmbeddings.shared.vector(for: text, language: language)
    }

    /// No similarity: words and subjects only.
    static let none = MemoryEmbedder { _, _ in nil }

    /// Cosine similarity of two vectors, 0 when they cannot be compared.
    static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0, na = 0.0, nb = 0.0
        for index in 0..<a.count {
            dot += a[index] * b[index]
            na += a[index] * a[index]
            nb += b[index] * b[index]
        }
        let denominator = na.squareRoot() * nb.squareRoot()
        return denominator > 0 ? dot / denominator : 0
    }
}

/// The system's sentence embeddings, with what they cost kept in check:
/// two models at most (each is tens of megabytes, next to a multi-gigabyte
/// language model) and the vectors of the facts already seen, because the
/// same few hundred facts are compared with every question.
private nonisolated final class SystemSentenceEmbeddings: @unchecked Sendable {
    static let shared = SystemSentenceEmbeddings()

    private let lock = NSLock()
    private var models: [NLLanguage: NLEmbedding] = [:]
    private var missing: Set<NLLanguage> = []
    private var order: [NLLanguage] = []
    private var vectors: [NLLanguage: [String: [Double]]] = [:]

    private static let maxModels = 2
    private static let maxVectors = 1000

    func vector(for text: String, language: NLLanguage) -> [Double]? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = vectors[language]?[text] { return cached }
        guard let model = model(for: language), let vector = model.vector(for: text) else { return nil }
        if (vectors[language]?.count ?? 0) >= Self.maxVectors { vectors[language] = [:] }
        vectors[language, default: [:]][text] = vector
        return vector
    }

    private func model(for language: NLLanguage) -> NLEmbedding? {
        if let model = models[language] {
            order.removeAll { $0 == language }
            order.append(language)
            return model
        }
        guard !missing.contains(language) else { return nil }
        guard let model = NLEmbedding.sentenceEmbedding(for: language) else {
            missing.insert(language)
            return nil
        }
        models[language] = model
        order.append(language)
        while order.count > Self.maxModels {
            let dropped = order.removeFirst()
            models[dropped] = nil
            vectors[dropped] = nil
        }
        return model
    }
}

// MARK: - Selection

nonisolated enum MemorySelector {

    /// How much may go with one message.
    struct Limits: Sendable, Equatable {
        /// Tokens for the pinned facts (system prompt).
        var pinnedTokens: Int
        /// Tokens for the facts picked for the question (turn note).
        var relevantTokens: Int
        /// At most this many picked facts, whatever the tokens allow.
        var maxRelevant: Int
        /// When fewer facts than this fit the question, the most recent
        /// ones fill up to it. 0 for the smallest models: a fact that has
        /// nothing to do with the question costs them more than it gives.
        var recentFill: Int

        init(pinnedTokens: Int, relevantTokens: Int, maxRelevant: Int = 6, recentFill: Int = 0) {
            self.pinnedTokens = pinnedTokens
            self.relevantTokens = relevantTokens
            self.maxRelevant = maxRelevant
            self.recentFill = recentFill
        }
    }

    struct Selection: Sendable, Equatable {
        /// Pinned facts that fit, oldest first: for the system prompt.
        var pinned: [MemoryFact] = []
        /// Facts picked for this question, best first: for the turn note.
        var relevant: [MemoryFact] = []
        var pinnedTokens = 0
        var relevantTokens = 0
        /// Pinned facts were left out because they did not fit.
        var pinnedOverflow = false

        /// Every fact the prompt carries ("used 3 memories",
        /// `MemoryStore.markUsed`).
        var usedIds: [UUID] { (pinned + relevant).map(\.id) }
    }

    /// What one fact costs in the prompt: its line in the list.
    static func cost(of fact: MemoryFact) -> Int {
        MemoryText.tokenCost("- " + fact.text)
    }

    /// The pinned facts of a chat's scope that fit `tokens`, in the order
    /// they were saved. When they do not all fit, the ones pinned or
    /// changed most recently stay.
    ///
    /// The result depends only on the pinned facts themselves (not on when
    /// they were last used), so the system prompt built from it stays the
    /// same from turn to turn.
    static func pinned(from facts: [MemoryFact], projectId: UUID?, tokens: Int) -> (facts: [MemoryFact], tokens: Int, overflow: Bool) {
        let candidates = facts
            .filter { $0.isPinned && ($0.projectId == nil || $0.projectId == projectId) }
            .sorted { $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt : $0.id.uuidString < $1.id.uuidString }
        var kept: [MemoryFact] = []
        var used = 0
        var overflow = false
        for fact in candidates {
            let cost = cost(of: fact)
            if used + cost > tokens {
                overflow = true
                continue
            }
            used += cost
            kept.append(fact)
        }
        kept.sort { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id.uuidString < $1.id.uuidString }
        return (kept, used, overflow)
    }

    /// Pinned facts, then the ones that fit `question`.
    ///
    /// - Parameters:
    ///   - facts: what the chat may use (`MemoryStore.factsVisible`); facts
    ///     of other projects are ignored.
    ///   - projectId: the chat's folder. Its facts rank slightly above
    ///     global ones.
    ///   - embedder: `.system` to let sentence similarity order the facts
    ///     that fit (see `similarityWeight` for what that is worth).
    static func select(
        for question: String,
        from facts: [MemoryFact],
        projectId: UUID?,
        limits: Limits,
        embedder: MemoryEmbedder = .none
    ) -> Selection {
        let scope = facts.filter { $0.projectId == nil || $0.projectId == projectId }
        var selection = Selection()
        let pinned = pinned(from: scope, projectId: projectId, tokens: limits.pinnedTokens)
        selection.pinned = pinned.facts
        selection.pinnedTokens = pinned.tokens
        selection.pinnedOverflow = pinned.overflow

        let taken = Set(pinned.facts.map(\.id))
        let candidates = scope.filter { !taken.contains($0.id) }
        guard !candidates.isEmpty, limits.relevantTokens > 0, limits.maxRelevant > 0 else { return selection }

        var picked: [MemoryFact] = []
        var used = 0
        func take(_ fact: MemoryFact) {
            let cost = cost(of: fact)
            guard picked.count < limits.maxRelevant, used + cost <= limits.relevantTokens else { return }
            picked.append(fact)
            used += cost
        }

        for fact in ranked(candidates, for: question, projectId: projectId, embedder: embedder) {
            take(fact)
        }
        // Nothing, or little, to do with the question: the most recent
        // facts, when the model is allowed them. A question about the user
        // ("what do you know about me?") gets them on every model.
        let fill = asksAboutUser(question) ? limits.maxRelevant : limits.recentFill
        if picked.count < fill {
            let already = Set(picked.map(\.id))
            let recent = candidates
                .filter { !already.contains($0.id) }
                .sorted { recency($0) != recency($1) ? recency($0) > recency($1) : $0.id.uuidString < $1.id.uuidString }
            for fact in recent where picked.count < fill {
                take(fact)
            }
        }
        selection.relevant = picked
        selection.relevantTokens = used
        return selection
    }

    /// The candidates that have to do with `question`, best first.
    /// Facts that have nothing to do with it are not in the result.
    static func ranked(
        _ candidates: [MemoryFact],
        for question: String,
        projectId: UUID?,
        embedder: MemoryEmbedder = .none
    ) -> [MemoryFact] {
        let questionTerms = MemoryText.terms(of: question)
        let factTerms = candidates.map { MemoryText.terms(of: $0.text) }
        let index = LexicalIndex(documents: factTerms)
        var lexical: [Int: LexicalIndex.Hit] = [:]
        for hit in index.search(questionTerms) { lexical[hit.document] = hit }
        // A subject in common only counts when the question is about the
        // user: "Where do penguins live?" is not a reason to bring up
        // where the user lives, "Where could I go nearby?" is.
        let personal = mentionsSelf(question)
        let questionConcepts = personal ? MemoryConcepts.concepts(in: questionTerms) : []

        var semantic: [Int: Double] = [:]
        if let language = language(of: question), let questionVector = embedder.vector(MemoryText.oneLine(question), language) {
            // Only facts that can be picked at all are compared, and of
            // those a bounded number: a vector costs a few milliseconds
            // the first time a fact is seen.
            let comparable = candidates.indices.filter { position in
                lexical[position] != nil
                    || (!questionConcepts.isEmpty
                        && !questionConcepts.isDisjoint(with: MemoryConcepts.concepts(in: factTerms[position])))
            }
            for position in comparable.prefix(maxCompared) {
                if let vector = embedder.vector(candidates[position].text, language) {
                    semantic[position] = MemoryEmbedder.cosine(questionVector, vector)
                }
            }
        }

        var scored: [(fact: MemoryFact, score: Double)] = []
        for (position, fact) in candidates.enumerated() {
            let hit = lexical[position]
            let coverage = hit?.coverage ?? 0
            let sharesWords = coverage >= (personal ? minimumCoverage : minimumCoverageImpersonal)
                || (hit?.matchedTerms ?? 0) >= 2
            let sharesSubject = !questionConcepts.isEmpty
                && !questionConcepts.isDisjoint(with: MemoryConcepts.concepts(in: factTerms[position]))
            guard sharesWords || sharesSubject else { continue }
            var score = coverage
            if sharesSubject { score += 0.35 }
            score += similarityWeight * max(0, semantic[position] ?? 0)
            if fact.projectId != nil, fact.projectId == projectId { score += 0.1 }
            scored.append((fact, score))
        }
        // Scores a hair apart are a tie, and the more recent fact wins.
        // Rounded into steps rather than compared with a tolerance, which
        // would not be an ordering.
        return scored.sorted { a, b in
            let stepA = (a.score * 25).rounded(), stepB = (b.score * 25).rounded()
            if stepA != stepB { return stepA > stepB }
            if recency(a.fact) != recency(b.fact) { return recency(a.fact) > recency(b.fact) }
            return a.fact.id.uuidString < b.fact.id.uuidString
        }.map(\.fact)
    }

    /// A fact found through a single common word must carry at least this
    /// share of the question's weight: a quarter when the question is
    /// about the user ("What can I cook for my daughter tonight?" finds the
    /// daughter), half when it is not ("Where do penguins live?" does not
    /// find where the user lives, "Tell me about Lindau" does).
    static let minimumCoverage = 0.25
    static let minimumCoverageImpersonal = 0.5

    /// Whether the question speaks of the person asking: "I", "my",
    /// "ich", "mein", in the app's languages. Japanese and Korean leave the
    /// word out, so a question in them always counts; Spanish, Italian,
    /// Portuguese and Greek often do, and are recognised by their commonest
    /// first-person verbs as well.
    static func mentionsSelf(_ question: String) -> Bool {
        if question.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }) {
            return true
        }
        if question.contains("我") { return true }
        let words = MemoryText.fold(question).split(whereSeparator: { !$0.isLetter }).map(String.init)
        return words.contains { selfWords.contains($0) }
            // Greek: "Τι να μαγειρέψω;" The first person ends in omega.
            || words.contains { $0.count >= 4 && $0.hasSuffix("ω") }
    }

    /// Folded.
    private static let selfWords: Set<String> = Set("""
        i im ive me my mine myself we our \
        ich mich mir mein meine meinen meinem meiner meines wir uns unser unsere \
        je j me m moi mon ma mes nous notre nos \
        yo mi mis conmigo puedo debo tengo quiero soy estoy vivo necesito voy hago nosotros nuestro nuestra \
        io mio mia miei mie posso devo ho voglio sono abito faccio noi nostro nostra \
        eu meu minha meus minhas posso devo tenho quero sou estou moro preciso vou nós nosso nossa \
        я меня мне мной мой моя моё мое мои моего моей мою мы нас нам наш наша \
        мене мені мною мій моє мої моєї ми наш наша \
        εγώ μου με μένα εμένα εμείς μας
        """.split(whereSeparator: { $0.isWhitespace }).map { MemoryText.fold(String($0)) })

    /// How much sentence similarity adds to a fact's score. Little, and it
    /// never brings a fact in by itself.
    ///
    /// Measured on macOS 27 with 14 questions against 10 facts, in English
    /// and in German (140 pairs each, 12 of them a fact the question needs,
    /// like "What should I cook tonight?" and "I'm vegetarian"): the pairs
    /// that belong together had a median cosine of 0.28 in English and 0.42
    /// in German, and one unrelated pair in ten scored higher than that
    /// (0.33 and 0.48; "Wie alt bin ich?" and "Ich bin Vegetarier" reached
    /// 0.60). No threshold separates the two. So similarity only decides
    /// the order of facts that share words or a subject with the question.
    /// Sentence models existed for English, German and Italian only.
    static let similarityWeight = 0.15
    static let maxCompared = 120

    private static func recency(_ fact: MemoryFact) -> Date {
        MemoryStore.lastTouched(fact)
    }

    private static func language(of text: String) -> NLLanguage? {
        guard text.count >= 12 else { return nil }
        return NLLanguageRecognizer.dominantLanguage(for: text)
    }

    /// A question about the user themselves, where any fact is an answer.
    static func asksAboutUser(_ question: String) -> Bool {
        let text = MemoryText.fold(question)
        return aboutUserPatterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    /// Folded (lower case, no accents).
    private static let aboutUserPatterns: [String] = [
        #"\babout me\b"#, #"\bwho am i\b"#, #"\bdo you (?:know|remember) me\b"#, #"\bwhat do i (?:like|love|prefer|hate|do)\b"#,
        #"\buber mich\b"#, #"\bwer bin ich\b"#, #"\b(?:kennst|erinnerst) du (?:mich|dich an mich)\b"#, #"\bwas mag ich\b"#,
        #"\b(?:sur|de) moi\b"#, #"\bqui suis-je\b"#, #"\bsobre mi\b"#, #"\bquien soy\b"#, #"\bsu di me\b"#, #"\bchi sono\b"#,
        #"\bsobre mim\b"#, #"\bquem sou\b"#, #"обо мне"#, #"кто я"#, #"про мене"#, #"хто я"#, #"για (?:ε)?μενα"#, #"ποιος ειμαι"#,
        #"私について"#, #"私のこと"#, #"私は誰"#, #"(?:나|저)에 대해"#, #"내가 누구"#, #"关于我"#, #"關於我"#, #"我是谁"#, #"我是誰"#, #"我係邊個"#,
    ]
}
