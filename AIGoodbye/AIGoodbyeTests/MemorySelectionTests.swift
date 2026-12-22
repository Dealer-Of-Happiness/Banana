//
//  MemorySelectionTests.swift
//  AIGoodbyeTests
//
//  Which facts go with a message: the pinned ones always, the others when
//  they have to do with the question, within the tokens allowed. And the
//  text handling underneath (`MemoryText`, `LexicalIndex`). Invented names.
//

import Foundation
import NaturalLanguage
import Testing
@testable import AIGoodbye

struct MemorySelectionTests {

    static func fact(_ text: String, pinned: Bool = false, project: UUID? = nil, at seconds: TimeInterval = 0,
                     used: TimeInterval? = nil) -> MemoryFact {
        MemoryFact(text: text, projectId: project, isPinned: pinned, createdAt: MemoryTestSupport.date(seconds),
                   lastUsedAt: used.map(MemoryTestSupport.date))
    }

    /// A user's memory in several languages, as it grows over a year.
    static let pool: [MemoryFact] = [
        "I live in Lindau", "I'm vegetarian", "I'm allergic to peanuts", "My daughter is called Lotti",
        "I work as a nurse", "I was born on 3 May 1987", "I love hiking in the mountains", "My dog is called Bruno",
        "Ich heiße Jonas von Halden", "Meine Tochter heißt Lotti", "Ich bin Vegetarier", "Ich wohne in Lindau",
        "Je suis végétarien", "Soy vegetariana", "Sono allergica alle noci", "Sou alérgico a amendoim",
        "У меня аллергия на орехи", "Я вегетаріанка", "Είμαι χορτοφάγος", "私はベジタリアンです",
        "제 딸 이름은 로티예요", "我住在林道", "我對花生過敏", "The spare key is under the mat",
    ].enumerated().map { fact($0.element, at: Double($0.offset)) }

    static let roomy = MemorySelector.Limits(pinnedTokens: 400, relevantTokens: 2000, maxRelevant: 30, recentFill: 0)

    static func picked(_ question: String, from facts: [MemoryFact] = pool, limits: MemorySelector.Limits = roomy,
                       project: UUID? = nil) -> [String] {
        MemorySelector.select(for: question, from: facts, projectId: project, limits: limits, embedder: .none).relevant.map(\.text)
    }

    // MARK: - Pinned

    @Test func pinnedFactsGoWithEveryQuestion() {
        let facts = [Self.fact("I live in Lindau", pinned: true, at: 0), Self.fact("I'm vegetarian", at: 1),
                     Self.fact("My name is Jonas von Halden", pinned: true, at: 2)]
        let selection = MemorySelector.select(for: "What is 17 times 3?", from: facts, projectId: nil,
                                              limits: Self.roomy, embedder: .none)
        #expect(selection.pinned.map(\.text) == ["I live in Lindau", "My name is Jonas von Halden"])
        #expect(selection.relevant.isEmpty)
        #expect(!selection.pinnedOverflow)
        #expect(selection.usedIds == [facts[0].id, facts[2].id])
        #expect(selection.pinnedTokens == MemorySelector.cost(of: facts[0]) + MemorySelector.cost(of: facts[2]))
    }

    @Test func pinnedFactsThatDoNotFitAreReportedAndTheNewestStay() {
        let facts = ["I live in Lindau", "I'm vegetarian", "My name is Jonas von Halden", "I work as a nurse",
                     "My daughter is called Lotti", "I speak German and English"]
            .enumerated().map { Self.fact($0.element, pinned: true, at: Double($0.offset)) }
        let room = facts[3...].reduce(0) { $0 + MemorySelector.cost(of: $1) }
        let result = MemorySelector.pinned(from: facts, projectId: nil, tokens: room)
        #expect(result.overflow)
        #expect(result.tokens == room)
        // The three changed last, listed in the order they were saved.
        #expect(result.facts.map(\.text) == facts[3...].map(\.text))
        // What did not fit can still come along when the question is about it.
        let selection = MemorySelector.select(
            for: "Where do I live?", from: facts, projectId: nil,
            limits: .init(pinnedTokens: room, relevantTokens: 200), embedder: .none)
        #expect(selection.pinnedOverflow)
        #expect(selection.relevant.map(\.text) == ["I live in Lindau"])
    }

    @Test func thePinnedSetDoesNotDependOnUse() {
        var facts = [Self.fact("I live in Lindau", pinned: true, at: 0), Self.fact("I'm vegetarian", pinned: true, at: 1)]
        let before = MemorySelector.pinned(from: facts, projectId: nil, tokens: 200).facts.map(\.id)
        facts[0].lastUsedAt = MemoryTestSupport.date(999)
        #expect(MemorySelector.pinned(from: facts, projectId: nil, tokens: 200).facts.map(\.id) == before)
    }

    // MARK: - Relevant

    @Test(arguments: [
        ("What is my daughter's name?", "My daughter is called Lotti"),
        ("Wie heißt meine Tochter?", "Meine Tochter heißt Lotti"),
        ("Where do I live?", "I live in Lindau"),
        ("Tell me about Lindau", "I live in Lindau"),
        ("Wo wohne ich eigentlich?", "Ich wohne in Lindau"),
        ("What should I cook tonight?", "I'm vegetarian"),
        ("What should I cook tonight?", "I'm allergic to peanuts"),
        ("Was kann ich heute Abend kochen?", "Ich bin Vegetarier"),
        ("How old am I?", "I was born on 3 May 1987"),
        ("Which outdoor activities would suit me?", "I love hiking in the mountains"),
        ("What should I feed my pet?", "My dog is called Bruno"),
        ("What is my name?", "Ich heiße Jonas von Halden"),
        ("Qu'est-ce que je peux cuisiner ce soir ?", "Je suis végétarien"),
        ("¿Qué puedo cocinar hoy?", "Soy vegetariana"),
        ("Cosa posso cucinare stasera?", "Sono allergica alle noci"),
        ("O que posso cozinhar hoje?", "Sou alérgico a amendoim"),
        ("Что мне приготовить на ужин?", "У меня аллергия на орехи"),
        ("Що мені приготувати на вечерю?", "Я вегетаріанка"),
        ("Τι να μαγειρέψω απόψε;", "Είμαι χορτοφάγος"),
        ("今日の夕食は何を料理すればいい？", "私はベジタリアンです"),
        ("제 딸 이름이 뭐예요?", "제 딸 이름은 로티예요"),
        ("我住在哪里？", "我住在林道"),
        ("我有冇對花生過敏？", "我對花生過敏"),
        ("Where is the spare key?", "The spare key is under the mat"),
    ])
    func aQuestionFindsTheFactItNeeds(_ question: String, _ fact: String) {
        #expect(Self.picked(question).contains(fact), "\(question) -> \(Self.picked(question))")
    }

    @Test(arguments: [
        "What is 17 times 3?",
        "Explain how a compiler works",
        "Where do penguins live?",
        "What is the name of the capital of France?",
        "How old is the universe?",
        "Schreibe ein Gedicht über den Herbst",
        "Fasse die Geschichte Roms zusammen",
        "Which programming language is fastest?",
        "ok",
        "",
    ])
    func aQuestionThatHasNothingToDoWithTheUserBringsNothing(_ question: String) {
        #expect(Self.picked(question) == [], "\(question)")
    }

    @Test func theBestMatchComesFirstAndTheBudgetIsKept() {
        let facts = Self.pool
        let all = Self.picked("What can I cook tonight for my daughter Lotti?")
        #expect(all.first == "My daughter is called Lotti")
        #expect(all.contains("I'm vegetarian"))

        let two = Self.picked("What can I cook tonight for my daughter Lotti?",
                              limits: .init(pinnedTokens: 0, relevantTokens: 400, maxRelevant: 2))
        #expect(two == Array(all.prefix(2)))

        let tight = MemorySelector.select(
            for: "What can I cook tonight for my daughter Lotti?", from: facts, projectId: nil,
            limits: .init(pinnedTokens: 0, relevantTokens: 12, maxRelevant: 8), embedder: .none)
        #expect(tight.relevantTokens <= 12)
        #expect(tight.relevant.count >= 1)
        #expect(tight.relevantTokens == tight.relevant.reduce(0) { $0 + MemorySelector.cost(of: $1) })
        #expect(MemorySelector.select(for: "Where do I live?", from: facts, projectId: nil,
                                      limits: .init(pinnedTokens: 0, relevantTokens: 0), embedder: .none).relevant.isEmpty)
    }

    @Test func ofTwoFactsThatFitEquallyTheMoreRecentComesFirst() {
        let older = Self.fact("Lotti likes strawberries", at: 0)
        let newer = Self.fact("Lotti likes swimming", at: 100)
        #expect(Self.picked("What does Lotti like?", from: [older, newer]) == [newer.text, older.text])
        // Being used counts as recent too.
        var used = older
        used.lastUsedAt = MemoryTestSupport.date(500)
        #expect(Self.picked("What does Lotti like?", from: [used, newer]) == [older.text, newer.text])
    }

    @Test func recentFactsFillUpOnlyWhereTheModelIsAllowedThem() {
        let facts = [Self.fact("I live in Lindau", at: 0), Self.fact("I'm vegetarian", at: 10),
                     Self.fact("The spare key is under the mat", at: 20, used: 900)]
        let question = "Write a limerick about autumn"
        #expect(Self.picked(question, from: facts) == [])
        let filled = Self.picked(question, from: facts, limits: .init(pinnedTokens: 0, relevantTokens: 200, maxRelevant: 6, recentFill: 2))
        #expect(filled == ["The spare key is under the mat", "I'm vegetarian"])
        // A fact that fits comes first; the fill only tops up.
        let mixed = Self.picked("Where do I live?", from: facts, limits: .init(pinnedTokens: 0, relevantTokens: 200, maxRelevant: 6, recentFill: 2))
        #expect(mixed == ["I live in Lindau", "The spare key is under the mat"])
    }

    @Test(arguments: ["What do you know about me?", "Was weißt du über mich?", "Who am I?", "Que sais-tu de moi ?",
                      "Что ты знаешь обо мне?", "私について教えて", "你对我了解多少？关于我"])
    func aQuestionAboutTheUserGetsFactsOnEveryModel(_ question: String) {
        let facts = [Self.fact("I live in Lindau", at: 0), Self.fact("I'm vegetarian", at: 10)]
        #expect(MemorySelector.asksAboutUser(question))
        let picked = Self.picked(question, from: facts, limits: .init(pinnedTokens: 0, relevantTokens: 200, maxRelevant: 6, recentFill: 0))
        #expect(Set(picked) == ["I live in Lindau", "I'm vegetarian"])
    }

    @Test func aProjectsFactsRankFirstAndOtherProjectsAreInvisible() {
        let project = UUID()
        let other = UUID()
        let facts = [
            Self.fact("The deadline for the brochure is in March", at: 0),
            Self.fact("The deadline for the brochure is 12 April", project: project, at: 0),
            Self.fact("The deadline for the brochure is 1 June", project: other, at: 50),
        ]
        let picked = Self.picked("When is the deadline for the brochure?", from: facts, project: project)
        #expect(picked == ["The deadline for the brochure is 12 April", "The deadline for the brochure is in March"])
        #expect(Self.picked("When is the deadline for the brochure?", from: facts, project: nil)
            == ["The deadline for the brochure is in March"])
    }

    @Test func sentenceSimilarityOrdersButNeverBringsAFactIn() {
        let question = "What should I cook for dinner tonight?"
        let facts = [Self.fact("I'm vegetarian", at: 0), Self.fact("I'm allergic to peanuts", at: 0),
                     Self.fact("I work as a nurse", at: 0)]
        // An embedder that finds the nurse most similar to everything, the
        // way real sentence vectors sometimes do.
        let embedder = MemoryEmbedder { text, _ in
            if text.contains("nurse") || text.contains("cook") { return [1, 0, 0] }
            if text.contains("peanuts") { return [0.9, 0.1, 0] }
            return [0, 1, 0]
        }
        let picked = MemorySelector.select(for: question, from: facts, projectId: nil, limits: Self.roomy, embedder: embedder)
            .relevant.map(\.text)
        #expect(!picked.contains("I work as a nurse"))
        #expect(picked == ["I'm allergic to peanuts", "I'm vegetarian"])
        #expect(MemoryEmbedder.cosine([1, 0], [1, 0]) == 1)
        #expect(MemoryEmbedder.cosine([1, 0], [0, 1]) == 0)
        #expect(MemoryEmbedder.cosine([1, 0], [1, 0, 0]) == 0)
    }

    @Test func hundredsOfFactsAreSearchedQuicklyAndTheRightOneIsFound() {
        var facts = (0..<400).map { Self.fact("Note \($0): the meeting about topic \($0) went well", at: Double($0)) }
        facts.append(Self.fact("My daughter is called Lotti", at: 5))
        let start = Date()
        let picked = Self.picked("What is my daughter's name?", from: facts)
        #expect(picked == ["My daughter is called Lotti"])
        #expect(Date().timeIntervalSince(start) < 2)
    }

    // MARK: - Subjects

    @Test func aSubjectIsFoundInItsWordsAcrossLanguages() {
        func concepts(_ text: String) -> Set<String> { MemoryConcepts.concepts(in: MemoryText.terms(of: text)) }
        #expect(concepts("What can I cook tonight?").contains("food"))
        #expect(concepts("Ich bin Vegetarierin").contains("food"))
        #expect(concepts("我對花生過敏").contains("food"))
        #expect(concepts("Wie heiße ich?").contains("name"))
        #expect(concepts("私の名前は何ですか").contains("name"))
        #expect(concepts("meine Kinder").contains("family"))
        #expect(concepts("in meiner Nähe").contains("home"))
        #expect(concepts("How does a compiler work?").isEmpty)
        #expect(MemoryConcepts.slots(in: MemoryText.terms(of: "my name")) == ["name", "callName"])
        #expect(MemoryConcepts.slots(in: MemoryText.terms(of: "meinen Wohnort")) == ["home"])
        #expect(MemoryConcepts.slots(in: MemoryText.terms(of: "I live in Konstanz")).isEmpty)
    }

    @Test func whoIsAskingIsRecognised() {
        for question in ["What should I cook?", "Wo wohne ich?", "Qu'est-ce que je peux faire ?", "¿Qué puedo cocinar?",
                         "Cosa posso fare?", "O que posso fazer?", "Что мне делать?", "Що мені робити?", "Τι να μαγειρέψω;",
                         "何を作ればいい？", "뭘 만들까요?", "我应该做什么？"] {
            #expect(MemorySelector.mentionsSelf(question), "\(question)")
        }
        for question in ["Where do penguins live?", "Wie alt ist das Universum?", "Quelle est la capitale de la France ?"] {
            #expect(!MemorySelector.mentionsSelf(question), "\(question)")
        }
    }

    // MARK: - Text

    @Test func wordsLoseTheirEndingsTheSameWay() {
        #expect(Set(["wohne", "wohnt", "wohnen", "wohnst"].map(MemoryText.stem)).count == 1)
        #expect(MemoryText.stem("daughters") == MemoryText.stem("daughter"))
        #expect(MemoryText.stem("lives") == MemoryText.stem("living"))
        #expect(MemoryText.stem("haus") == "haus")
        #expect(MemoryText.stem("1987") == "1987")
        #expect(MemoryText.terms(of: "Meine Töchter") == MemoryText.terms(of: "meine Tochter"))
        #expect(MemoryText.related("heis", "heiss"))
        #expect(MemoryText.related(MemoryText.stem("allergie"), MemoryText.stem("allergisch")))
        #expect(!MemoryText.related("house", "hours"))
        #expect(!MemoryText.related("cat", "car"))
    }

    @Test func textIsFoldedAndSmallWordsAreDropped() {
        #expect(MemoryText.fold("Café in der Seestraße") == "cafe in der seestrasse")
        #expect(MemoryText.fold("ＡＢＣ") == "abc")
        // Kana keep their marks, the Latin text next to them does not.
        #expect(MemoryText.fold("Café が か") == "cafe が か")
        #expect(MemoryText.normalized("  I'm   Vegetarian. ") == "i'm vegetarian")
        #expect(MemoryText.terms(of: "What is the name of my daughter?") == ["nam", "daught"])
        #expect(MemoryText.terms(of: "Ich wohne in der Nähe von Lindau") == ["wohn", "nah", "lindau"])
        #expect(MemoryText.terms(of: "Я живу в Линдау") == MemoryText.terms(of: "живу Линдау"))
    }

    @Test func languagesWithoutSpacesAreCutIntoPairs() {
        #expect(MemoryText.terms(of: "我住在林道") == ["住", "林道"])
        #expect(MemoryText.terms(of: "我对花生过敏") == ["花生", "生过", "过敏"])
        #expect(MemoryText.terms(of: "私はベジタリアンです").contains("ベジ"))
        #expect(MemoryText.terms(of: "東京に住んでいます") == ["東京", "住"])
        #expect(MemoryText.terms(of: "저는 서울에 살아요") == ["서울", "살아요"])
        #expect(MemoryText.terms(of: "你住在哪里？") == ["住"])
    }

    @Test func textIsCutAtTheEndOfASentenceWhereOneIsNear() {
        let text = "First sentence here. Second sentence is a little longer than the first. Third."
        let clipped = MemoryText.clip(text, toTokens: 16)
        #expect(clipped.wasCut)
        #expect(clipped.text == "First sentence here.")
        #expect(MemoryText.tokenCost(clipped.text) <= 16)
        #expect(MemoryText.clip("Short.", toTokens: 16) == ("Short.", false))
        #expect(MemoryText.clip(text, toTokens: 0).text == "")
        let chinese = String(repeating: "林道很美。", count: 20)
        let cut = MemoryText.clip(chinese, toTokens: 20)
        #expect(MemoryText.tokenCost(cut.text) <= 20)
        #expect(cut.text.hasSuffix("。"))
        #expect(MemoryText.tokenCost("") == 0)
        #expect(MemoryText.tokenCost("a") == 1)
    }

    // MARK: - Index

    @Test func theIndexScoresByRareWordsAndFindsInflectedForms() {
        let documents = ["I live in Lindau", "I live in a small flat", "My dogs like the lake", "Ich wohnte früher in Bregenz"]
            .map { MemoryText.terms(of: $0) }
        let index = LexicalIndex(documents: documents)
        #expect(index.count == 4)

        let hits = index.search(MemoryText.terms(of: "Where in Lindau do I live?"))
        #expect(hits.first?.document == 0)
        #expect(hits.first?.matchedTerms == 2)
        #expect(hits.first?.coverage == 1)
        // "live" alone is in two documents and so weighs less than "Lindau".
        let second = hits.first { $0.document == 1 }
        #expect(second != nil && second!.coverage < 0.5)

        #expect(index.search(MemoryText.terms(of: "dog")).first?.document == 2)
        #expect(index.search(MemoryText.terms(of: "Wo wohne ich?")).first?.document == 3)
        #expect(index.documentFrequency(of: MemoryText.stem("live")) == 2)
        #expect(index.documentFrequency(of: "zeppelin") == 0)
        #expect(index.search([]).isEmpty)
        #expect(index.search(["zeppelin"]).isEmpty)
        #expect(LexicalIndex(documents: []).search(["lindau"]).isEmpty)
    }
}
