//
//  LongChatStatementsTests.swift
//  AIGoodbyeTests
//
//  What a long chat keeps of its beginning besides the model's summary:
//  the user's own statements, word for word (`ChatContextStore.statements`),
//  where they go in the session's instructions, and the two notes that got
//  in the way of a question about them (a door code is not program code,
//  the date of the user's arrival is not today's).
//
//  The chat is the one of `evals/scenarios/longchat.py`: with the summary
//  alone a fact from turn 3 was answered at turn 40 about two times in
//  three. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct LongChatStatementsTests {

    private static func turns(_ pairs: [(String, String)]) -> [PromptBuilder.Turn] {
        pairs.flatMap { [PromptBuilder.Turn(role: .user, text: $0.0), PromptBuilder.Turn(role: .assistant, text: $0.1)] }
    }

    static let english = turns([
        ("Hi! I'm planning a trip to Lake Constance in May. Can you help me think it through?", "Gladly. Where do you want to start?"),
        ("We are four people: me, my wife and our two kids.", "Four of you, noted."),
        ("Please keep this in mind: my sister Mara Lindqvist lives in Bregenz, and the code for her front door is 4821.", "I will."),
        ("We want to arrive on 9 May and stay for six nights.", "That is 9 to 15 May."),
        ("What should we pack for cool evenings by the lake?", "A fleece and a windproof jacket."),
        ("Our budget for the whole trip is 1,800 euros.", "That is 300 euros a night for everything."),
        ("Suggest three things to do with kids on a rainy day.", "A museum, a pool, a board game cafe."),
        ("Give me a simple recipe for pancakes.", "Flour, eggs, milk, a pinch of salt."),
        ("Write a two-line poem about a ferry.", "Across the lake the ferry glides, / with gulls for company besides."),
        ("How do I say 'thank you very much' in German?", "Vielen herzlichen Dank."),
    ])

    @Test func theUsersStatementsAreKeptWordForWordAndQuestionsAndRequestsAreNot() {
        let said = ChatContextStore.statements(in: Self.english, maxTokens: 240)
        #expect(said == [
            "I'm planning a trip to Lake Constance in May.",
            "We are four people: me, my wife and our two kids.",
            "my sister Mara Lindqvist lives in Bregenz, and the code for her front door is 4821.",
            "We want to arrive on 9 May and stay for six nights.",
            "Our budget for the whole trip is 1,800 euros.",
        ])
    }

    @Test func aGermanDateOrNumberDoesNotEndASentence() {
        let german = Self.turns([
            ("Hallo! Ich plane im Mai eine Reise an den Bodensee. Hilfst du mir beim Überlegen?", "Gern."),
            ("Merk dir bitte: Meine Schwester Mara Lindqvist wohnt in Bregenz, und der Code für ihre Haustür ist 4821.", "Mache ich."),
            ("Wir wollen am 9. Mai ankommen und sechs Nächte bleiben.", "Also vom 9. bis 15. Mai."),
            ("Unser Budget für die ganze Reise beträgt 1.800 Euro.", "Verstanden."),
            ("Gib mir ein einfaches Rezept für Pfannkuchen.", "Mehl, Eier, Milch."),
            ("Wie bekomme ich Rotwein aus einer Tischdecke?", "Mit Salz und kaltem Wasser."),
        ])
        #expect(ChatContextStore.statements(in: german, maxTokens: 240) == [
            "Ich plane im Mai eine Reise an den Bodensee.",
            "Meine Schwester Mara Lindqvist wohnt in Bregenz, und der Code für ihre Haustür ist 4821.",
            "Wir wollen am 9. Mai ankommen und sechs Nächte bleiben.",
            "Unser Budget für die ganze Reise beträgt 1.800 Euro.",
        ])
        #expect(ChatContextStore.spokenSentences(of: "Wir kommen am 9. Mai. Dann bleiben wir 6 Nächte! Und dann?")
            == ["Wir kommen am 9. Mai.", "Dann bleiben wir 6 Nächte!", "Und dann?"])
    }

    @Test func aStatementAboutSomeoneElseACorrectionAndADecisionAreKeptToo() {
        let said = ChatContextStore.statements(in: Self.turns([
            ("My daughter Mara starts school on 14 September.", "Noted."),
            ("A correction: Mara starts school on 21 September, not on 14 September.", "Corrected."),
            ("For the workshop I decided on the oak workbench, not the beech one. It costs 640 euros.", "A good choice."),
            ("I am allergic to nuts, so never suggest recipes with nuts.", "I will not."),
            ("Explain what a cable car is to a child.", "A cabin that hangs on a rope."),
        ]), maxTokens: 240)
        #expect(said.contains("A correction: Mara starts school on 21 September, not on 14 September."))
        // The date it corrects is no longer kept beside it.
        #expect(!said.contains("My daughter Mara starts school on 14 September."))
        #expect(said.contains("For the workshop I decided on the oak workbench, not the beech one."))
        #expect(said.contains("It costs 640 euros."))
        #expect(said.contains("I am allergic to nuts, so never suggest recipes with nuts."))
        #expect(!said.contains { $0.contains("cable car") })
        // A pasted text is something to work on, not something said.
        let pasted = [PromptBuilder.Turn(role: .user, text: "Summarise this:\nI was born in Lindau.\nI moved to Bregenz in 2019.")]
        #expect(ChatContextStore.statements(in: pasted, maxTokens: 240).isEmpty)
    }

    @Test func aLaterStatementReplacesTheOneItSaysAgainWithSomethingChanged() {
        let german = ChatContextStore.withoutSuperseded([
            "Meine Tochter Mara kommt am 14. September in die Schule.",
            "Wir wollen am 9. Mai ankommen und sechs Nächte bleiben.",
            "Eine Korrektur: Mara kommt am 21. September in die Schule, nicht am 14. September.",
        ])
        #expect(german == [
            "Wir wollen am 9. Mai ankommen und sechs Nächte bleiben.",
            "Eine Korrektur: Mara kommt am 21. September in die Schule, nicht am 14. September.",
        ])
        // Two statements about different things stay, however alike.
        let both = ["We arrive on 9 May.", "We leave on 15 May.", "Our budget is 1,800 euros.", "Our budget for food is 400 euros."]
        #expect(ChatContextStore.withoutSuperseded(both) == both)
        // Said twice with nothing changed: the first stays (the second
        // was never kept).
        let twice = ["My sister Mara lives in Bregenz.", "I am allergic to nuts."]
        #expect(ChatContextStore.withoutSuperseded(twice) == twice)
    }

    @Test func forLackOfRoomTheFirstStatementsAndTheOnesWithANameOrANumberStay() {
        var pairs: [(String, String)] = [("My sister Mara Lindqvist lives in Bregenz.", "Noted.")]
        for index in 0..<30 { pairs.append(("I like walking by the lake in the morning, version \(index == 0 ? "one" : "more") \(String(repeating: "x", count: index)).", "Good.")) }
        pairs.append(("Our budget for the whole trip is 1,800 euros.", "Noted."))
        let said = ChatContextStore.statements(in: Self.turns(pairs), maxTokens: 60)
        #expect(said.first == "My sister Mara Lindqvist lives in Bregenz.")
        #expect(said.contains("Our budget for the whole trip is 1,800 euros."))
        #expect(said.reduce(0) { $0 + MemoryText.tokenCost($1) + 2 } <= 60)
    }

    /// Every German noun has a capital, so a capital alone says little
    /// there about what a sentence names.
    @Test func inGermanTheEndOfARequestIsNotAStatementAndGoesFirstForLackOfRoom() {
        #expect(ChatContextStore.statement(in: "Kurze Schritte.") == nil)
        #expect(ChatContextStore.statement(in: "Sie kostet 640 Euro.") == "Sie kostet 640 Euro.")
        #expect(ChatContextStore.statement(in: "Mara wohnt in Bregenz.") == "Mara wohnt in Bregenz.")
        let pairs: [(String, String)] = [
            ("Ich heiße Jonas von Halden und bin Schreiner in Lindau.", "Gut."),
            ("Für die Werkstatt habe ich mich für die Hobelbank aus Eiche entschieden, nicht für die aus Buche. Sie kostet 640 Euro.", "Gut."),
            ("Wie falte ich ein Papierboot? Kurze Schritte.", "So."),
            ("Das war eine gute Idee mit dem Boot aus Papier und dem Mast aus einem Zahnstocher.", "Gern."),
            ("Die Antwort von eben war für den Ausflug an den See mit der ganzen Klasse sehr hilfreich.", "Gern."),
        ]
        let all = ChatContextStore.statements(in: Self.turns(pairs), maxTokens: 240)
        #expect(all.count == 5 && !all.contains("Kurze Schritte."))
        // With room for three, the two that neither speak of the user nor
        // have a number go, the newest first.
        let room = all.prefix(3).reduce(0) { $0 + MemoryText.tokenCost($1) + 2 }
        #expect(ChatContextStore.statements(in: Self.turns(pairs), maxTokens: room) == Array(all.prefix(3)))
    }

    /// The prompt has room for what the store keeps, so the list is cut
    /// once, where what a line says is looked at.
    @Test func thePromptHasRoomForEveryStatementTheStoreKeeps() {
        for tier in [PromptBuilder.Tier.compact, .standard, .large] {
            for window in [2048, 4096, 8192, 32768] {
                let kept = ChatContextStore.saidTokens(windowTokens: window)
                #expect(PromptBuilder.budget(for: tier, windowTokens: window).said >= kept + 20, "\(tier) \(window)")
            }
        }
    }

    @Test func theStatementsAreStoredWithTheSummaryAndHandedToTheNextMessage() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("aig-context-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ChatContextStore(directory: directory)
        let conversation = UUID()
        // Long enough for a summary to be due in a small window.
        var turns = Self.english
        for index in 0..<24 {
            turns.append(.init(role: .user, text: "Question \(index): " + String(repeating: "what about the weather there ", count: 12) + "?"))
            turns.append(.init(role: .assistant, text: "Answer \(index). " + String(repeating: "It is mild in May. ", count: 14)))
        }
        let state = await store.prepare(
            conversationId: conversation, turns: turns, windowTokens: 4096, language: .english, tier: .standard
        ) { _ in "The user plans a family trip to Lake Constance in May." }
        #expect(state.didSummarize)
        #expect(state.said.contains("We want to arrive on 9 May and stay for six nights."))
        #expect(state.said.contains("my sister Mara Lindqvist lives in Bregenz, and the code for her front door is 4821."))
        // Read back by a later launch, and without a model at hand.
        let later = ChatContextStore(directory: directory)
        let reopened = later.state(for: conversation, turns: turns, windowTokens: 4096)
        #expect(reopened.said == state.said && reopened.summary == state.summary)
        // A record written before there were statements still reads.
        let old = #"{"conversationId":"\#(conversation.uuidString)","summary":"The user plans a trip.","coveredCount":2,"lastCoveredId":"\#(turns[1].id.uuidString)","updatedAt":0}"#
        try? old.data(using: .utf8)?.write(to: directory.appendingPathComponent(conversation.uuidString + ".json"))
        let legacy = ChatContextStore(directory: directory)
        #expect(legacy.record(for: conversation)?.summary == "The user plans a trip.")
        #expect(legacy.record(for: conversation)?.said == nil)
    }

    @Test func theStatementsStandAfterTheSummaryInTheSessionsInstructions() {
        var input = PromptBuilder.Input(
            question: "What is my sister's name?", appLanguage: .english, tier: .compact, windowTokens: 4096,
            summary: "The user plans a family trip to Lake Constance in May.")
        input.said = ["We are four people: me, my wife and our two kids.",
                      "my sister Mara Lindqvist lives in Bregenz, and the code for her front door is 4821."]
        let built = PromptBuilder.build(input)
        #expect(built.system.hasSuffix("""
            Summary of the earlier conversation:
            The user plans a family trip to Lake Constance in May.

            Earlier in this conversation the user said:
            - We are four people: me, my wife and our two kids.
            - my sister Mara Lindqvist lives in Bregenz, and the code for her front door is 4821.
            """))
        // They change the session's instructions, and so its signature.
        var without = input
        without.said = []
        #expect(PromptBuilder.build(without).signature != built.signature)
        // With no summary at all (it said nothing) they still stand.
        var alone = input
        alone.summary = nil
        #expect(PromptBuilder.build(alone).system.contains("Earlier in this conversation the user said:\n- We are four people"))
        // On the smallest tier they have room of their own beside the summary.
        let budget = PromptBuilder.budget(for: .compact, windowTokens: 4096)
        #expect((built.costs[.summary] ?? 0) <= budget.summary + budget.said)
    }

    // MARK: - Two notes that got in the way

    @Test func aDoorCodeIsNotAQuestionAboutProgramCode() {
        for question in [
            "And what was the code for her front door?",
            "What is the door code?",
            "Und wie war der Code für ihre Haustür?",
            "Wie lautet der Türcode?",
            "Quel est le code de la porte ?",
            "What is my zip code?",
        ] {
            #expect(!TurnContext.asksForCode(question), "\(question)")
        }
        for question in ["Write code that opens a door.", "Schreib mir den Code für eine Webseite.", "Show me the HTML code."] {
            #expect(TurnContext.asksForCode(question), "\(question)")
        }
        let note = TurnContext.note(for: "And what was the code for her front door?", appLanguage: .english)
        #expect(note == "(Answer in English.)")
    }

    @Test func aDateOfTheUsersOwnDoesNotBringTodaysDateAlong() {
        for question in [
            "On which date do we arrive, and for how many nights do we stay?",
            "What date is my appointment?",
            "An welchem Tag kommen wir an, und wie viele Nächte bleiben wir?",
            "On which date does my daughter start school?",
        ] {
            #expect(!TurnContext.asksAboutDateOrTime(question), "\(question)")
        }
        // Still the clock for what needs it.
        for question in ["What is the date today?", "What day is it?", "Which day do we arrive if we leave tomorrow?",
                         "How many days until my birthday?", "Welcher Tag ist heute?"] {
            #expect(TurnContext.asksAboutDateOrTime(question), "\(question)")
        }
    }
}
