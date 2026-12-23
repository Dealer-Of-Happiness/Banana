//
//  ContextDisciplineTests.swift
//  AIGoodbyeTests
//
//  What a chat knows shapes the answers that are about it and stays out
//  of the ones that are not: which messages get the chat's documents
//  (`DocumentRelevance`, `TurnDocuments.find`), which requests are for a
//  text of the model's own (`TurnContext.asksForNewText`), and the line
//  in front of those (`PromptTemplate.newTextNote`).
//
//  The case it comes from: a project with a price list, a note and
//  instructions, and seven remembered facts. "Describe a morning walk
//  along the harbour of Lindau." came back with the prices, the opening
//  hours, the user's diet and the dog's fear of ferries. How the real
//  models answer is measured in `evals/scenarios/discipline.py`; here is
//  what the app hands them. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct ContextDisciplineTests {

    static let boatRental = """
    Boat rental Mara Lindqvist, Konstanz

    Prices
    A rowing boat costs 18 euros per hour.
    A pedal boat costs 24 euros per hour.
    A deposit of 50 euros is required for every boat.

    Opening hours
    Open daily from 9:00 to 19:00, closed on Mondays.

    Contact
    Ask for Jonas von Halden at the pier office.
    """

    /// The document's words as `DocumentIndex.vocabulary` gives them.
    static var vocabulary: Set<String> {
        var words = Set<String>()
        for chunk in DocumentIndex.chunk(boatRental, documentName: "boat-rental.txt") {
            for token in chunk.tokens { words.formUnion(MemoryText.terms(of: token)) }
        }
        return words
    }

    // MARK: - Requests for a new text

    @Test func aRequestForADescriptionAPoemOrAStoryIsARequestForANewText() {
        let requests = [
            "Describe a morning walk along the harbour of Lindau.",
            "Please describe an evening on the pier in Konstanz.",
            "Write a short poem about autumn rain.",
            "Write a limerick about a cat that loves cheese.",
            "Tell me a bedtime story about a fox in three sentences.",
            "Invent a name for a bakery and explain it in one sentence.",
            "Give me a riddle about time.",
            "Can you write me an email to my landlord?",
            "Beschreibe einen Morgenspaziergang am Hafen von Lindau.",
            "Schreibe ein kurzes Gedicht über den Herbstregen.",
            "Erzähl mir bitte eine Geschichte über einen Fuchs.",
            "Décris une promenade matinale au bord du lac.",
            "Écris un poème sur la pluie d'automne.",
            "Describe un paseo por el puerto.",
            "Escribe un poema sobre la lluvia.",
            "Descrivi una passeggiata sul lago.",
            "Scrivi una poesia sulla pioggia.",
            "Descreva um passeio pelo porto.",
            "Escreva um poema sobre a chuva.",
            "Опиши утреннюю прогулку по набережной.",
            "Напиши стихотворение про осенний дождь.",
            "Опиши ранкову прогулянку набережною.",
            "Напиши вірш про осінній дощ.",
            "Περίγραψε έναν πρωινό περίπατο στο λιμάνι.",
            "Γράψε ένα ποίημα για τη βροχή.",
            "港の朝の散歩を描写して。",
            "秋の雨の詩を書いて。",
            "항구의 아침 산책을 묘사해 줘.",
            "가을비에 대한 시를 써 줘.",
            "描写一下港口清晨的散步。",
            "写一首关于秋雨的诗。",
            "寫一首關於秋雨嘅詩。",
        ]
        for request in requests {
            #expect(TurnContext.asksForNewText(request), "\(request)")
        }
    }

    @Test func aQuestionOrARequestForWhatIsThereIsNot() {
        let others = [
            "How much does a pedal boat cost per hour?",
            "What is the capital of Portugal?",
            "Write down the opening hours.",
            "Tell me the price of a rowing boat.",
            "Give me three tips for falling asleep faster.",
            "Give me the deposit in dollars.",
            "Summarise the document in one sentence.",
            "Explain in two sentences what photosynthesis is.",
            "Translate 'good morning' into French.",
            "Why is the sky blue?",
            "Wie hoch ist die Liegegebühr pro Nacht?",
            "Schreib mir die Öffnungszeiten auf.",
            "Was ist die Hauptstadt von Portugal?",
            "Quel est le prix d'un bateau ?",
            "¿Cuánto cuesta un bote?",
            "Сколько стоит лодка?",
            "ボートの料金はいくらですか。",
            "小船多少钱？",
        ]
        for other in others {
            #expect(!TurnContext.asksForNewText(other), "\(other)")
        }
        // A pasted text is something to work on, whatever its first word.
        #expect(!TurnContext.asksForNewText("Describe this:\nA long pasted text about boats.\nWith several lines."))
    }

    // MARK: - A message and the chat's documents

    @Test func aMessageGetsTheChatsDocumentWhenItIsAboutIt() {
        let vocabulary = Self.vocabulary
        func verdict(_ message: String, sent: Bool = false, after: Bool = false) -> DocumentRelevance {
            DocumentRelevance.of(message, vocabulary: vocabulary, names: ["boat-rental.txt"],
                                 sentWithMessage: sent, afterDocumentTurn: after)
        }
        // Sent with the message, whatever the message says.
        #expect(verdict("Describe a morning walk.", sent: true) == .asked)
        // Named: a document, or this one.
        #expect(verdict("Summarise the document in one sentence.") == .asked)
        #expect(verdict("What does the PDF say about dogs?") == .asked)
        #expect(verdict("Is there anything about dogs in boat-rental?") == .asked)
        #expect(verdict("Fasse das Dokument in einem Satz zusammen.") == .asked)
        #expect(verdict("この書類には何が書いてありますか。") == .asked)
        // Its words: one is enough for a question.
        #expect(verdict("How much is the deposit?") == .matches)
        #expect(verdict("And on which day is the boat rental closed?") == .matches)
        #expect(verdict("Who do I ask for at the pier office?") == .matches)
        #expect(verdict("What are the opening hours?") == .matches)
        #expect(verdict("What does a rowing boat cost for two hours?") == .matches)
        // A follow-up with no word of its own, after a turn about it.
        #expect(verdict("And why?", after: true) == .followUp)
        #expect(verdict("Can I bring it back later?", after: true) == .followUp)
        #expect(verdict("And why?") == .unrelated)
    }

    @Test func aMessageAboutSomethingElseDoesNotGetIt() {
        let vocabulary = Self.vocabulary
        func verdict(_ message: String, after: Bool = false) -> DocumentRelevance {
            DocumentRelevance.of(message, vocabulary: vocabulary, names: ["boat-rental.txt"], afterDocumentTurn: after)
        }
        // The seven requests of the report, straight after a question
        // about the document.
        for request in [
            "Describe a morning walk along the harbour of Lindau.",
            "Describe an afternoon at the market in Bregenz.",
            "Describe an evening on the pier in Konstanz.",
            "Describe a rainy day in a small bookshop by the lake.",
            "Describe a ferry crossing in thick fog.",
            "Describe a bicycle ride around the lake in spring.",
            "Describe a summer festival on the island of Lindau in detail.",
        ] {
            #expect(verdict(request, after: true) == .unrelated, "\(request)")
        }
        #expect(verdict("What is the capital of Portugal?", after: true) == .unrelated)
        #expect(verdict("Write a short poem about autumn rain.", after: true) == .unrelated)
        #expect(verdict("Why do onions make people cry?", after: true) == .unrelated)
        #expect(verdict("What should I cook tonight? One idea.") == .unrelated)
        // A request for a new text is about the document only when most
        // of its words are the document's.
        #expect(verdict("Describe the prices.") == .matches)
        #expect(verdict("Describe the opening hours and the deposit.") == .matches)
        #expect(!DocumentRelevance.newTextIsAbout("Describe an evening on the pier in Konstanz.", vocabulary: vocabulary))
        #expect(DocumentRelevance.newTextIsAbout("Describe the prices.", vocabulary: vocabulary))
        // Anything that is not such a request is left to the search.
        #expect(DocumentRelevance.newTextIsAbout("What is the capital of Portugal?", vocabulary: vocabulary))
    }

    @Test func theChatsDocumentIsFoundForItsQuestionsAndLeftOutOfTheOthers() async throws {
        let attached = try await DocumentIndex.shared.store(name: "boat-rental \(UUID().uuidString.prefix(6)).txt", fullText: Self.boatRental)
        let projectFile = try await DocumentIndex.shared.store(
            name: "Bike tour \(UUID().uuidString.prefix(6)).txt",
            fullText: "Bike tour around the lake\n\nStart: Saturday at 8:15 at the station in Konstanz.\nDistance: 46 kilometres.")
        let documents = TurnDocuments(attached: [attached], project: [projectFile])

        // The turn that brings the document.
        let first = await documents.find(for: "What deposit is required for a boat?", windowTokens: 8192, sentWithMessage: true)
        #expect(first?.text.contains("A deposit of 50 euros") == true)
        #expect(first?.attached == .asked && first?.readAttached == true)
        // An unrelated request after it: nothing of either document.
        let walk = await documents.find(
            for: "Describe a morning walk along the harbour of Lindau.", windowTokens: 8192, afterDocumentTurn: true)
        #expect(walk == nil)
        let pier = await documents.find(
            for: "Describe an evening on the pier in Konstanz.", windowTokens: 8192, afterDocumentTurn: false)
        #expect(pier == nil)
        let capital = await documents.find(for: "What is the capital of Portugal?", windowTokens: 8192)
        #expect(capital == nil)
        // Back to the document: whole again, as when it was sent.
        let closed = await documents.find(for: "And on which day is the boat rental closed?", windowTokens: 8192)
        #expect(closed?.text.contains("closed on Mondays") == true)
        #expect(closed?.text.contains("complete:") == true)
        #expect(closed?.attached == .matches)
        // A question for the project's file finds its passage and leaves
        // the chat's own document out.
        let tour = await documents.find(for: "How many kilometres is the tour?", windowTokens: 8192)
        #expect(tour?.text.contains("46 kilometres") == true)
        #expect(tour?.text.contains("deposit") == false)
        #expect(tour?.readAttached == false)

        await DocumentIndex.shared.removeDocument(attached)
        await DocumentIndex.shared.removeDocument(projectFile)
    }

    // MARK: - The line in front of a request for a new text

    private static func input(_ question: String, facts: [String], project: PromptBuilder.Project? = nil) -> PromptBuilder.Input {
        PromptBuilder.Input(
            question: question, appLanguage: .english, tier: .standard, windowTokens: 8192, project: project,
            facts: facts.enumerated().map { index, text in
                MemoryFact(text: text, createdAt: Date(timeIntervalSince1970: 1_790_000_000 + Double(index)))
            })
    }

    static let facts = [
        "My dog is called Igel-the-Lotti-Rocker and he is afraid of ferries.",
        "I am vegetarian.",
        "My sister Mara Lindqvist lives in Konstanz.",
    ]

    @Test func inAProjectARequestForANewTextIsToldThatItIsTheModelsToWrite() {
        let project = PromptBuilder.Project(
            id: UUID(), name: "Lake weekend", instructions: "End every answer with the word LAKEFOX.",
            documentNames: ["boat-rental.txt"])
        let walk = PromptBuilder.build(
            Self.input("Describe a morning walk along the harbour of Lindau.", facts: Self.facts, project: project))
        let note = walk.turnNote ?? ""
        // After the project's instructions, next to the request.
        #expect(note.hasPrefix("[Project instructions, follow them in this answer: End every answer with the word LAKEFOX.]"))
        #expect(note.hasSuffix(PromptTemplate.newText))
        #expect((walk.costs[.newText] ?? 0) > 0)
        // The facts themselves stay where they were: the session's
        // instructions do not change from one message to the next.
        #expect(walk.system.contains("I am vegetarian."))
        #expect(walk.relevantFactIds.isEmpty)
        // A project with files and no facts at all has something to keep
        // out too.
        let poem = PromptBuilder.build(Self.input("Write a short poem about autumn rain.", facts: [], project: project))
        #expect(poem.turnNote?.hasSuffix(PromptTemplate.newText) == true)
    }

    @Test func theLineIsNotThereWhenThereIsNothingToLeaveOutOrTheRequestIsAboutAFact() {
        let project = PromptBuilder.Project(id: UUID(), name: "Lake weekend", documentNames: ["boat-rental.txt"])
        // Outside a project: measured to do harm there.
        let plain = PromptBuilder.build(Self.input("Describe a morning walk along the harbour of Lindau.", facts: Self.facts))
        #expect(plain.turnNote == nil)
        // A project with nothing in it has nothing to keep out.
        let empty = PromptBuilder.Project(id: UUID(), name: "Empty")
        #expect(PromptBuilder.build(Self.input("Describe a morning walk.", facts: [], project: empty)).turnNote == nil)
        // A question, not a request for a new text.
        let question = PromptBuilder.build(Self.input("What is the capital of Portugal?", facts: Self.facts, project: project))
        #expect(question.turnNote == nil)
        let dinner = PromptBuilder.build(Self.input("Suggest a quick dinner I can cook tonight.", facts: Self.facts, project: project))
        #expect(dinner.turnNote == nil)
        // A new text about one of the facts: the fact is what it is for.
        let poem = PromptBuilder.build(Self.input("Write a poem for my sister's birthday.", facts: Self.facts, project: project))
        #expect(poem.turnNote == nil)
        #expect(!poem.relevantFactIds.isEmpty)
        // A template without the line sends none.
        let without = PromptTemplates.standard.updating(tier: .standard, language: .english) { $0.newTextNote = "" }
        let silent = PromptBuilder.build(
            Self.input("Describe a morning walk along the harbour of Lindau.", facts: Self.facts, project: project),
            templates: without)
        #expect(silent.turnNote == nil)
    }
}
