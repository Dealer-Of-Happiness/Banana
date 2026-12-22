//
//  ChatRecallTests.swift
//  AIGoodbyeTests
//
//  Recalling earlier exchanges: which ones, in which order, never from the
//  chat being answered or from a private one, and how they are written into
//  the prompt. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct ChatRecallTests {

    static let day: TimeInterval = 86_400
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// A chat of question and answer pairs, one minute apart.
    static func chat(_ id: UUID, _ title: String, daysAgo: Double, incognito: Bool = false, folder: UUID? = nil,
                     _ turns: [(String, String)]) -> [ChatRecall.PastMessage] {
        var result: [ChatRecall.PastMessage] = []
        for (offset, turn) in turns.enumerated() {
            let date = start.addingTimeInterval(-daysAgo * day + Double(offset) * 120)
            result.append(.init(conversationId: id, title: title, date: date, role: .user, text: turn.0,
                                isIncognito: incognito, folderId: folder))
            result.append(.init(conversationId: id, title: title, date: date.addingTimeInterval(60), role: .assistant, text: turn.1,
                                isIncognito: incognito, folderId: folder))
        }
        return result
    }

    static let lindau = UUID(), pasta = UUID(), swift = UUID(), secret = UUID(), current = UUID(), german = UUID()

    static let history: [ChatRecall.PastMessage] =
        chat(lindau, "Rainy day in Lindau", daysAgo: 30, [
            ("What can I do in Lindau on a rainy day?", "Visit the Zeppelin museum in Friedrichshafen or the thermal baths. The old town has covered arcades."),
            ("And with children?", "The Ravensburger Spieleland is close, and the library on the island has a reading corner."),
        ])
        + chat(pasta, "Carbonara", daysAgo: 12, [
            ("How do I make carbonara without cream?", "Use eggs, pecorino and guanciale. Take the pan off the heat before adding the eggs."),
        ])
        + chat(swift, "JSON in Swift", daysAgo: 5, [
            ("How do I parse JSON in Swift with Codable?", "Declare a struct that conforms to Codable and use JSONDecoder().decode."),
        ])
        + chat(secret, "Private", daysAgo: 2, incognito: true, [
            ("What can I do in Lindau on a rainy day in secret?", "A rainy day plan for Lindau nobody should see."),
        ])
        + chat(current, "Today", daysAgo: 0, [
            ("Rainy day ideas for Lindau?", "You asked about a rainy day in Lindau just now."),
        ])
        + chat(german, "Mixed", daysAgo: 20, [
            ("Wie koche ich Spätzle?", "Den Teig durch eine Presse in kochendes Salzwasser drücken und abschöpfen."),
            ("怎么做红烧肉？", "五花肉先焯水，再加酱油、冰糖小火慢炖。"),
        ])

    @Test func theExchangeThatFitsIsFound() {
        let found = ChatRecall.recall(for: "What was that idea for a rainy day in Lindau again?", from: Self.history, excluding: Self.current)
        #expect(found.first?.conversationId == Self.lindau)
        #expect(found.first?.title == "Rainy day in Lindau")
        #expect(found.first?.question == "What can I do in Lindau on a rainy day?")
        #expect(found.first?.answer.contains("Zeppelin") == true)
        #expect((found.first?.score ?? 0) > 0)
        #expect(ChatRecall.recall(for: "carbonara without cream", from: Self.history, excluding: Self.current).map(\.conversationId) == [Self.pasta])
        #expect(ChatRecall.recall(for: "Codable JSON parsing in Swift", from: Self.history, excluding: nil).first?.conversationId == Self.swift)
    }

    @Test func nothingComesFromThisChatOrFromAPrivateOne() {
        let found = ChatRecall.recall(for: "rainy day in Lindau", from: Self.history, excluding: Self.current, limit: 10)
        #expect(!found.isEmpty)
        #expect(!found.contains { $0.conversationId == Self.current })
        #expect(!found.contains { $0.conversationId == Self.secret })
        // Without a current chat only the private one is still left out.
        let all = ChatRecall.recall(for: "rainy day in Lindau", from: Self.history, excluding: nil, limit: 10)
        #expect(all.contains { $0.conversationId == Self.current })
        #expect(!all.contains { $0.conversationId == Self.secret })
        #expect(!ChatRecall.exchanges(in: Self.history).contains { $0.conversationId == Self.secret })
    }

    @Test func whatHasNothingToDoWithTheQuestionIsNotRecalled() {
        for question in ["What is the boiling point of water?", "Write a haiku about autumn", "ok", "", "Thanks!",
                         "How do I make a paper plane?"] {
            #expect(ChatRecall.recall(for: question, from: Self.history, excluding: Self.current).isEmpty, "\(question)")
        }
        // One shared word of several is not enough.
        #expect(ChatRecall.recall(for: "How do I make sourdough bread at home?", from: Self.history, excluding: Self.current).isEmpty)
    }

    @Test func aRareWordAloneIsEnoughACommonOneIsNot() {
        #expect(ChatRecall.recall(for: "Zeppelin?", from: Self.history, excluding: Self.current).first?.conversationId == Self.lindau)
        // "German" comes up in many chats: "And in German?" recalls none of them.
        var history = Self.history
        for number in 0..<6 {
            history += Self.chat(UUID(), "Translation \(number)", daysAgo: Double(40 + number), [
                ("Translate sentence \(number) into German", "Here is sentence \(number) in German."),
            ])
        }
        #expect(ChatRecall.recall(for: "And in German?", from: history, excluding: Self.current).isEmpty)
    }

    @Test func ofTwoThatFitEquallyTheMoreRecentComesFirst() {
        let older = UUID(), newer = UUID()
        let history = Self.chat(older, "Trip A", daysAgo: 40, [("Best hiking route near Bregenz?", "Take the Pfänder trail.")])
            + Self.chat(newer, "Trip B", daysAgo: 3, [("Best hiking route near Bregenz?", "Take the Pfänder trail.")])
        let found = ChatRecall.recall(for: "hiking route near Bregenz", from: history, excluding: nil)
        #expect(found.map(\.conversationId) == [newer, older])
    }

    @Test func aBetterFitBeatsAMoreRecentOne() {
        let exact = UUID(), loose = UUID()
        let history = Self.chat(exact, "Exact", daysAgo: 60, [("Which hiking boots for the Pfänder trail near Bregenz in winter?", "Lined, waterproof boots.")])
            + Self.chat(loose, "Loose", daysAgo: 1, [("Is Bregenz nice in winter?", "Yes, the lake promenade is quiet then.")])
        let found = ChatRecall.recall(for: "hiking boots for the Pfänder trail in winter", from: history, excluding: nil)
        #expect(found.first?.conversationId == exact)
    }

    @Test func noChatContributesMoreThanTwoAndTheLimitHolds() {
        let long = UUID()
        var history = Self.chat(long, "Lindau planning", daysAgo: 9, (0..<5).map {
            ("Lindau harbour restaurant question \($0)", "Lindau harbour restaurant answer \($0)")
        })
        for number in 0..<4 {
            history += Self.chat(UUID(), "Other \(number)", daysAgo: Double(10 + number), [
                ("Lindau harbour restaurant with a view?", "Try the one by the lighthouse."),
            ])
        }
        let found = ChatRecall.recall(for: "Lindau harbour restaurant", from: history, excluding: nil, limit: 5)
        #expect(found.count == 5)
        #expect(found.filter { $0.conversationId == long }.count == 2)
        #expect(ChatRecall.recall(for: "Lindau harbour restaurant", from: history, excluding: nil, limit: 1).count == 1)
        #expect(ChatRecall.recall(for: "Lindau harbour restaurant", from: history, excluding: nil, limit: 0).isEmpty)
    }

    @Test func theSameProjectRanksFirst() {
        let project = UUID()
        let inside = UUID(), outside = UUID()
        let history = Self.chat(outside, "Elsewhere", daysAgo: 1, [("Brochure layout for the spring fair?", "Three columns.")])
            + Self.chat(inside, "In the project", daysAgo: 30, folder: project, [("Brochure layout for the spring fair?", "Two columns, large photos.")])
        let index = ChatRecall.Index(messages: history)
        #expect(index.search("brochure layout spring fair", excluding: nil, inFolder: project).first?.conversationId == inside)
        #expect(index.search("brochure layout spring fair", excluding: nil).first?.conversationId == outside)
        #expect(index.search("brochure layout spring fair", excluding: nil, inFolder: project).first?.folderId == project)
    }

    @Test func otherLanguagesAndScriptsAreFound() {
        #expect(ChatRecall.recall(for: "Spätzle kochen: wie ging das Rezept?", from: Self.history, excluding: Self.current).first?.question
            == "Wie koche ich Spätzle?")
        #expect(ChatRecall.recall(for: "红烧肉怎么做好吃", from: Self.history, excluding: Self.current).first?.question == "怎么做红烧肉？")
    }

    @Test func exchangesArePairedPerChat() {
        let id = UUID()
        let base = Self.start
        let messages: [ChatRecall.PastMessage] = [
            .init(conversationId: id, title: "T", date: base.addingTimeInterval(3), role: .assistant, text: "Second answer"),
            .init(conversationId: id, title: "T", date: base, role: .user, text: "First question"),
            .init(conversationId: id, title: "T", date: base.addingTimeInterval(1), role: .user, text: "Second question"),
            .init(conversationId: id, title: "T", date: base.addingTimeInterval(4), role: .user, text: "Unanswered"),
            .init(conversationId: id, title: "T", date: base.addingTimeInterval(5), role: .system, text: "note"),
        ]
        let exchanges = ChatRecall.exchanges(in: messages)
        // Sorted by time; a question without an answer is no exchange.
        #expect(exchanges.map(\.question) == ["Second question"])
        #expect(exchanges.first?.answer == "Second answer")
        #expect(ChatRecall.Index(messages: []).search("anything", excluding: nil).isEmpty)
    }

    // MARK: - For the prompt

    @Test func theBlockCarriesTitleDateQuestionAndAnswerWithinItsBudget() {
        let found = ChatRecall.recall(for: "rainy day in Lindau", from: Self.history, excluding: Self.current, limit: 2)
        let timeZone = TimeZone(identifier: "UTC")!
        for (language, tier) in [(AppLanguage.english, PromptBuilder.Tier.standard), (.german, .compact), (.japanese, .large)] {
            // The shipped wording gives an exchange as "User: ... /
            // Assistant: ..."; a wording with the chat's title and date
            // gets them filled in.
            var template = PromptTemplates.standard.template(tier: tier, language: language)
            template.recallLine = "“{title}” ({date}): the user asked “{question}”; the answer was “{answer}”"
            let block = ChatRecall.block(for: found, template: template, language: language, tokens: 300, timeZone: timeZone)
            #expect(block.used == found)
            #expect(block.tokens == MemoryText.tokenCost(block.text))
            #expect(block.tokens <= 300)
            #expect(block.text.contains("Rainy day in Lindau"))
            #expect(block.text.contains("What can I do in Lindau on a rainy day?"))
            #expect(block.text.contains("Zeppelin"))
            #expect(block.text.contains(ChatRecall.dateText(found[0].date, language: language, timeZone: timeZone)))
        }
        #expect(ChatRecall.dateText(Self.start, language: .english, timeZone: timeZone).contains("2026"))
        #expect(ChatRecall.dateText(Self.start, language: .german, timeZone: timeZone) != ChatRecall.dateText(Self.start, language: .japanese, timeZone: timeZone))
    }

    @Test func aSmallBudgetKeepsFewerExchangesAndNoneAsAStump() {
        let found = ChatRecall.exchanges(in: Self.history).filter { $0.conversationId == Self.lindau }
        #expect(found.count == 2)
        let template = PromptTemplates.standard.template(tier: .standard, language: .english)
        #expect(ChatRecall.block(for: found, template: template, language: .english, tokens: 400).used.count == 2)
        let one = ChatRecall.block(for: found, template: template, language: .english, tokens: 70)
        #expect(one.used.count == 1)
        #expect(one.tokens <= 70)
        let none = ChatRecall.block(for: found, template: template, language: .english, tokens: 20)
        #expect(none.text.isEmpty && none.used.isEmpty && none.tokens == 0)
        #expect(ChatRecall.block(for: [], template: template, language: .english, tokens: 500).text.isEmpty)
    }

    @Test func aLongAnswerIsCutAndItsMarkdownDropped() {
        let answer = "## Plan\n\n**First** visit the museum. " + String(repeating: "Then walk along the lake promenade. ", count: 40)
            + "\n```swift\nlet x = 1\n```"
        let exchange = ChatRecall.Exchange(conversationId: UUID(), title: "A very long title " + String(repeating: "x", count: 200),
                                           date: Self.start, question: "What should we do?", answer: answer)
        let template = PromptTemplates.standard.template(tier: .standard, language: .english)
        let block = ChatRecall.block(for: [exchange], template: template, language: .english, tokens: 120)
        #expect(block.tokens <= 120)
        #expect(!block.text.contains("**"))
        #expect(!block.text.contains("##"))
        #expect(!block.text.contains("let x"))
        #expect(block.text.contains("First visit the museum."))
        #expect(ChatRecall.plain("# Title\n- one\n- **two**\n1. three") == "Title one two three")
    }
}
