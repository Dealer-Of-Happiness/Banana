//
//  PromptBuilderTests.swift
//  AIGoodbyeTests
//
//  What the model reads: the system prompt that stays the same for a
//  session, the note that changes with every message, what each part costs,
//  and the signature that tells the chat when to start a new session. The
//  wording and the places are the ones measured in evals/RESULTS.md.
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct PromptBuilderTests {

    static let project = UUID()

    static func fact(_ text: String, pinned: Bool = false, project: UUID? = nil, at seconds: TimeInterval = 0) -> MemoryFact {
        MemoryFact(text: text, projectId: project, isPinned: pinned, createdAt: MemoryTestSupport.date(seconds))
    }

    static let facts: [MemoryFact] = [
        fact("My name is Jonas von Halden", pinned: true, at: 0),
        fact("I live in Lindau", at: 1),
        fact("I'm vegetarian", at: 2),
        fact("My daughter is called Lotti", at: 3),
        fact("The client is called Mara Lindqvist", pinned: true, project: project, at: 4),
        fact("The brochure is due on 12 April", project: project, at: 5),
        fact("A fact of another project about cooking dinner", project: UUID(), at: 6),
    ]

    /// More facts than stand in a system prompt: 14 global ones.
    static let manyFacts: [MemoryFact] = facts + (0..<10).map {
        fact("Note number \($0): the user keeps a list of hiking routes near Bregenz", at: Double(10 + $0))
    }

    static let brochure = PromptBuilder.Project(
        id: project, name: "Spring brochure",
        instructions: "Always answer in bullet points. Use British spelling.",
        documentNames: ["Brief.pdf", "Price list.xlsx"])

    static func input(
        _ question: String = "What should I cook tonight?",
        tier: PromptBuilder.Tier = .standard,
        window: Int = 8192,
        language: AppLanguage = .english,
        persona: String = "",
        project: PromptBuilder.Project? = nil,
        facts: [MemoryFact] = [],
        summary: String? = nil,
        recalled: [ChatRecall.Exchange] = []
    ) -> PromptBuilder.Input {
        PromptBuilder.Input(question: question, appLanguage: language, noteLanguage: language == .automatic ? nil : language,
                            tier: tier, windowTokens: window, persona: persona, project: project, facts: facts,
                            summary: summary, recalled: recalled, timeZone: TimeZone(identifier: "UTC")!)
    }

    static func build(_ input: PromptBuilder.Input) -> PromptBuilder.Output {
        PromptBuilder.build(input, embedder: .none)
    }

    static let earlier = ChatRecall.Exchange(
        conversationId: UUID(), title: "Dinner ideas", date: MemoryTestSupport.date(0),
        question: "What can I cook with chickpeas?", answer: "A chickpea curry with spinach and rice works well.")

    // MARK: - System prompt

    @Test func withNothingToAddTheSystemPromptIsTheOpeningAndTheLanguageRule() {
        for language in AppLanguage.allCases {
            let output = Self.build(Self.input(language: language))
            #expect(output.system == AssistantPrompt.standard + " " + language.modelInstruction)
            #expect(output.system == MLXService.basePrompt(for: language))
            #expect(output.turnNote == nil)
            #expect(output.usedFactIds.isEmpty && output.relevantFactIds.isEmpty)
            #expect(output.cut.isEmpty)
            #expect(!output.hasProjectInstructions)
        }
        let compact = Self.build(Self.input(tier: .compact, language: .german))
        #expect(compact.system == AssistantPrompt.compact + " " + AppLanguage.german.modelInstruction)
        #expect(Self.build(Self.input(tier: .large)).system == Self.build(Self.input(tier: .standard)).system)
    }

    @Test func theOpeningsAreTheMeasuredOnes() {
        // The sentences the measurement turned on, word for word.
        for prompt in [AssistantPrompt.compact, AssistantPrompt.standard] {
            #expect(prompt.contains("You cannot look anything up."))
            #expect(prompt.contains("Treat what the user tells you, and any notes, facts or documents you are given, as true and use them."))
            #expect(prompt.contains("say plainly that you do not know. Never invent names, dates, numbers or biographies."))
            // Nothing of the brand prompt, and no developer's name.
            #expect(!prompt.contains("aigoodbye.ai") && !prompt.contains("@") && !prompt.contains("Mikhaylov"))
            #expect(!prompt.contains("\n"))
        }
        #expect(AssistantPrompt.compact.hasSuffix("For questions with numbers, work out each step before you give the answer."))
        #expect(AssistantPrompt.standard.contains("Do exactly what the user asks: keep to the requested format, length and language."))
        #expect(AssistantPrompt.standard.hasSuffix("Use Markdown only when it makes an answer clearer."))
        #expect(MLXService.basePrompt == AssistantPrompt.standard)
        #expect(MLXService.compactBasePrompt == AssistantPrompt.compact)
    }

    @Test func personaProjectFactsAndSummaryFollowInReadingOrder() {
        let output = Self.build(Self.input(persona: "Act as a careful editor.", project: Self.brochure, facts: Self.facts,
                                           summary: "The user is planning a brochure about the lake."))
        let system = output.system
        let positions = [
            AssistantPrompt.standard,
            "\n\nAct as a careful editor.",
            // The instructions as a paragraph of their own, unlabelled.
            "\n\nAlways answer in bullet points. Use British spelling.\n\n",
            // The project's files, by name while nobody has read how
            // they begin.
            "Files in this project (the part of a file that fits a question is given with the question; a question about anything else you answer from what you know):\n\"Brief.pdf\", \"Price list.xlsx\"\n\n",
            "Things the user has asked you to remember for this project:\n- The client is called Mara Lindqvist\n- The brochure is due on 12 April",
            MemoryStore.promptHeader + "\n- My name is Jonas von Halden\n- I live in Lindau\n- I'm vegetarian\n- My daughter is called Lotti",
            "\n\nSummary of the earlier conversation:\nThe user is planning a brochure about the lake.",
        ].map { system.range(of: $0)?.lowerBound }
        #expect(!positions.contains(nil), "\(system)")
        #expect(positions.compactMap { $0 } == positions.compactMap { $0 }.sorted())
        #expect(system.hasSuffix("about the lake."))
        // With how each file begins, the list has a line for each.
        var withOpenings = Self.brochure
        withOpenings.documentOpenings = ["Brief for the spring brochure, due on 12 April.", ""]
        let listed = Self.build(Self.input(project: withOpenings)).system
        #expect(listed.hasSuffix("what you know):\n- \"Brief.pdf\": Brief for the spring brochure, due on 12 April.\n- \"Price list.xlsx\""), "\(listed)")
        #expect(!system.contains("another project"))
        // Few facts: all the chat may use are in the system prompt, in
        // the order they were saved, and none in the note.
        #expect(output.pinnedFactIds == Self.facts.prefix(6).map(\.id))
        #expect(output.noteFactIds.isEmpty)
        #expect(output.systemTokens == MemoryText.tokenCost(system))
        #expect(output.hasProjectInstructions)
    }

    @Test func aChatOutsideTheProjectSeesNoneOfIt() {
        let output = Self.build(Self.input("When is the brochure due?", facts: Self.facts))
        #expect(!output.system.contains("Mara Lindqvist"))
        #expect(!output.system.contains("12 April"))
        #expect(output.turnNote == nil)
        #expect(output.pinnedFactIds == Self.facts.prefix(4).map(\.id))
        #expect(!output.hasProjectInstructions)
    }

    // MARK: - Turn note

    @Test func theProjectsInstructionsAreRepeatedInFrontOfEveryQuestionOnEveryTier() throws {
        for tier in PromptBuilder.Tier.allCases {
            let output = Self.build(Self.input("Was kann ich heute Abend kochen?", tier: tier, language: .german, project: Self.brochure))
            // In the system prompt, and again with the message, in the
            // wording that was measured (English in every language).
            #expect(output.system.contains("\n\nAlways answer in bullet points. Use British spelling."))
            #expect(output.turnNote == "[Project instructions, follow them in this answer: Always answer in bullet points. Use British spelling.]",
                    "\(tier)")
            #expect((output.costs[.projectReminder] ?? 0) > 0)
            #expect(output.hasProjectInstructions)
        }
        // Several lines become one.
        let lines = PromptBuilder.Project(id: Self.project, name: "P", instructions: "Answer in German.\n\nSign as  Mara.")
        #expect(Self.build(Self.input(project: lines)).turnNote
            == "[Project instructions, follow them in this answer: Answer in German. Sign as Mara.]")
        // A project without instructions adds nothing.
        let silent = PromptBuilder.Project(id: Self.project, name: "P", instructions: "  ")
        let output = Self.build(Self.input(project: silent))
        #expect(output.turnNote == nil && !output.hasProjectInstructions)
    }

    @Test func withManyFactsOnlyThePinnedStayAndTheOnesThatFitTheQuestionComeWithIt() throws {
        let output = Self.build(Self.input(project: Self.brochure, facts: Self.manyFacts))
        // Pinned facts are in the system prompt, the rest is not.
        #expect(output.pinnedFactIds == [Self.facts[0].id, Self.facts[4].id])
        #expect(output.system.contains(MemoryStore.promptHeader + "\n- My name is Jonas von Halden"))
        #expect(!output.system.contains("vegetarian") && !output.system.contains("hiking"))
        let note = try #require(output.turnNote)
        #expect(note.hasPrefix("[Project instructions, follow them in this answer:"))
        #expect(note.contains("\n\n[What you know about the user, use only if it helps to answer: I'm vegetarian.]"))
        #expect(!note.contains("Jonas") && !note.contains("another project") && !note.contains("hiking"))
        #expect(output.noteFactIds == [Self.facts[2].id])
        #expect(output.usedFactIds == [Self.facts[0].id, Self.facts[4].id, Self.facts[2].id])
        #expect(output.turnNoteTokens == MemoryText.tokenCost(note))

        let work = Self.build(Self.input("When is the brochure due?", project: Self.brochure, facts: Self.manyFacts))
        #expect(try #require(work.turnNote).contains(
            "[What the user asked you to remember for this project, use only if it helps to answer: The brochure is due on 12 April.]"))
        #expect(work.noteFactIds.first == Self.facts[5].id)
        // Nothing to do with the question: no fact comes along, on the
        // tiers that were measured.
        for tier in [PromptBuilder.Tier.compact, .standard] {
            #expect(Self.build(Self.input("Write a limerick about autumn", tier: tier, facts: Self.manyFacts)).noteFactIds.isEmpty)
        }
    }

    @Test func theFactsThatFitTheQuestionAreNamedEvenWhenAllOfThemAreInTheSystemPrompt() {
        // "Used 1 memory" under the answer, not "used 4".
        let dinner = Self.build(Self.input(facts: Self.facts))
        #expect(dinner.pinnedFactIds.count == 4)
        #expect(dinner.relevantFactIds == [Self.facts[2].id])
        let boiling = Self.build(Self.input("What is the boiling point of water?", facts: Self.facts))
        #expect(boiling.pinnedFactIds.count == 4)
        #expect(boiling.relevantFactIds.isEmpty)
        // With many facts: the ones in the note, then pinned ones that fit.
        let many = Self.build(Self.input("What is my name and what should I cook tonight?", facts: Self.manyFacts))
        #expect(Set(many.relevantFactIds) == Set([Self.facts[0].id, Self.facts[2].id]))
    }

    @Test func recalledExchangesStandInTheSystemPromptBeforeTheSummary() throws {
        let output = Self.build(Self.input(facts: Self.facts, summary: "The user is planning meals.", recalled: [Self.earlier]))
        // Plainly headed, each exchange as two lines, after the facts
        // and before the summary; nothing of it in the note.
        #expect(output.system.hasSuffix("""
            - My daughter is called Lotti

            From earlier chats:
            User: What can I cook with chickpeas?
            Assistant: A chickpea curry with spinach and rice works well.

            Summary of the earlier conversation:
            The user is planning meals.
            """))
        #expect(output.turnNote == nil)
        #expect(output.recalledConversationIds == [Self.earlier.conversationId])
        for part in [PromptBuilder.Part.opening, .pinnedFacts, .summary, .recall] {
            #expect((output.costs[part] ?? 0) > 0, "\(part)")
        }
        #expect(output.costs[.persona] == nil && output.costs[.projectReminder] == nil && output.costs[.facts] == nil)
        // A new set of exchanges is a new system prompt, and so a new session.
        #expect(output.signature != Self.build(Self.input(facts: Self.facts, summary: "The user is planning meals.")).signature)
        // The smallest models get one exchange at most.
        let second = ChatRecall.Exchange(conversationId: UUID(), title: "Lunch", date: MemoryTestSupport.date(5),
                                         question: "What goes with rice?", answer: "Vegetables and a fried egg.")
        #expect(Self.build(Self.input(tier: .compact, recalled: [Self.earlier, second])).recalledConversationIds.count == 1)
        #expect(Self.build(Self.input(tier: .standard, recalled: [Self.earlier, second])).recalledConversationIds.count == 2)
        // Who speaks is named in the language of the answer.
        let german = Self.build(Self.input("Was kann ich mit Kichererbsen kochen?", language: .german, recalled: [Self.earlier]))
        #expect(german.system.contains("From earlier chats:\nNutzer: What can I cook with chickpeas?\nAssistent: A chickpea curry"))
        for language in AppLanguage.allCases {
            let speakers = PromptTemplates.speakers(in: language)
            #expect(!speakers.user.isEmpty && !speakers.assistant.isEmpty && speakers.user != speakers.assistant)
        }
    }

    @Test func recalledExchangesCanGoInFrontOfTheQuestionInstead() throws {
        // The other placement, kept for measuring (evals: "recall_note").
        var input = Self.input(facts: Self.facts, recalled: [Self.earlier])
        input.recallInSystem = false
        let output = Self.build(input)
        #expect(try #require(output.turnNote) == """
            [Excerpts from the user's earlier chats (use them only if the question is about them):
            User: What can I cook with chickpeas?
            Assistant: A chickpea curry with spinach and rice works well.]
            """)
        #expect(!output.system.contains("chickpeas"))
        #expect(output.recalledConversationIds == [Self.earlier.conversationId])
        #expect(output.signature == Self.build(Self.input(facts: Self.facts)).signature)
    }

    @Test func theWordingIsTheSameInEveryLanguage() throws {
        for language in AppLanguage.allCases where language != .automatic {
            for tier in PromptBuilder.Tier.allCases {
                let output = Self.build(Self.input("Lindau", tier: tier, language: language, project: Self.brochure,
                                                   facts: Self.manyFacts, summary: "S.", recalled: [Self.earlier]))
                let note = try #require(output.turnNote, "\(language) \(tier)")
                #expect(note.hasPrefix("[Project instructions, follow them in this answer:"))
                #expect(note.contains("[What you know about the user, use only if it helps to answer: I live in Lindau."))
                #expect(output.system.contains("From earlier chats:\n" + PromptTemplates.speakers(in: language).user + ": What can I cook"))
                #expect(!note.contains("{") && !output.system.contains("{"), "\(language) \(tier)")
                #expect(output.system.hasPrefix(tier == .compact ? AssistantPrompt.compact : AssistantPrompt.standard))
                #expect(output.system.contains(language.modelInstruction))
            }
        }
        #expect(Self.build(Self.input(language: .automatic)).system.hasSuffix(AppLanguage.automatic.modelInstruction))
    }

    // MARK: - Signature

    @Test func theSignatureChangesExactlyWhenTheSystemPromptDoes() {
        let base = Self.input(persona: "Act as a careful editor.", project: Self.brochure, facts: Self.facts)
        let first = Self.build(base)
        #expect(first.signature == PromptBuilder.signature(of: first.system))
        #expect(first.signature == Self.build(base).signature)

        // The same session: another question, a fact that was used.
        var same = base
        same.question = "When is the brochure due?"
        same.facts[1].lastUsedAt = MemoryTestSupport.date(999)
        same.facts[0].lastUsedAt = MemoryTestSupport.date(999)
        let later = Self.build(same)
        #expect(later.system == first.system)
        #expect(later.signature == first.signature)
        // With many facts, an unpinned one more or less changes nothing.
        var many = base
        many.facts = Self.manyFacts
        let before = Self.build(many)
        many.facts.append(Self.fact("I speak German and English", at: 50))
        many.facts[1].lastUsedAt = MemoryTestSupport.date(999)
        #expect(Self.build(many).signature == before.signature)

        // A new session: anything the system prompt is made of.
        var changes: [PromptBuilder.Input] = []
        var changed = base
        changed.persona = "Act as a translator."
        changes.append(changed)
        changed = base
        changed.project?.instructions = "Always answer in full sentences."
        changes.append(changed)
        changed = base
        changed.project = nil
        changes.append(changed)
        changed = base
        changed.facts[0].text = "My name is Jonas"
        changes.append(changed)
        changed = base
        // A fact the user just asked to have remembered.
        changed.facts.append(Self.fact("I speak German and English", at: 20))
        changes.append(changed)
        changed = base
        // Older turns were summarised.
        changed.summary = "The user is planning a brochure."
        changes.append(changed)
        changed = base
        // An exchange from an earlier chat came along.
        changed.recalled = [Self.earlier]
        changes.append(changed)
        changed = base
        changed.appLanguage = .german
        changes.append(changed)
        changed = base
        changed.tier = .compact
        changes.append(changed)
        var signatures = Set([first.signature])
        for change in changes {
            let output = Self.build(change)
            #expect(output.system != first.system)
            #expect(signatures.insert(output.signature).inserted)
        }
        // The list of the project's files is in the prompt: a file added
        // or removed starts a new session too.
        changed = base
        changed.project?.documentNames = ["Brief.pdf"]
        #expect(Self.build(changed).signature != first.signature)
        // Without room for every name the list has as many as fit, and
        // is reported as cut.
        var small = base
        small.project?.documentNames = (1...40).map { "A long file name number \($0) of the spring brochure.pdf" }
        let cut = Self.build(small)
        #expect(cut.cut.contains(.projectDocuments))
        #expect(cut.system.contains("number 1 of the spring brochure.pdf"))
        #expect(!cut.system.contains("number 40 of the spring brochure.pdf"))
        // The same across launches: not the per-process hash.
        #expect(PromptBuilder.signature(of: "abc") == "e71fa2190541574b")
        #expect(PromptBuilder.signature(of: "") == "cbf29ce484222325")
    }

    // MARK: - Budgets

    @Test func budgetsGrowWithTheTierAndShrinkWithTheWindow() {
        let compact = PromptBuilder.budget(for: .compact, windowTokens: 8192)
        let standard = PromptBuilder.budget(for: .standard, windowTokens: 8192)
        let large = PromptBuilder.budget(for: .large, windowTokens: 32_768)
        #expect(compact.noteTotal < standard.noteTotal && standard.noteTotal < large.noteTotal)
        #expect(compact.projectInstructions < standard.projectInstructions && standard.projectInstructions < large.projectInstructions)
        #expect(compact.projectReminder > 0 && standard.projectReminder > compact.projectReminder
            && large.projectReminder > standard.projectReminder)
        #expect(compact.recentFacts == 0 && standard.recentFacts == 0)
        #expect(compact.maxRecalled == 1 && standard.maxRecalled == 2 && large.maxRecalled == 3)
        // The eight facts of the measurement stand in the system prompt.
        #expect(compact.standingFacts == 8 && standard.standingFacts == 8 && large.standingFacts >= 8)
        // Earlier chats stand in the system prompt on every tier.
        #expect(compact.recallInSystem && standard.recallInSystem && large.recallInSystem)
        // Apple Intelligence: 4,096 tokens.
        let small = PromptBuilder.budget(for: .standard, windowTokens: 4096)
        #expect(small.systemTotal == 4096 / 5)
        #expect(small.noteTotal == 4096 / 10)
        #expect(PromptBuilder.budget(for: .large, windowTokens: 2048).noteTotal == 204)
        #expect(PromptBuilder.systemOrder.first == .projectInstructions)
        #expect(PromptBuilder.noteOrder == [.projectReminder, .facts, .recall, .newText])
    }

    @Test func theEightFactsOfTheMeasurementFitTheSmallestModelsSystemPrompt() {
        let eight = ["I am vegetarian.", "My dog's name is Pixel.", "I live in Konstanz.",
                     "My Spanish class is on Tuesdays at 18:30.", "I work as a nurse on night shifts.",
                     "My daughter Lotti turns 7 on 14 March.", "I prefer tea over coffee.", "My printer is a Halden P40."]
            .enumerated().map { Self.fact($1, at: Double($0)) }
        for tier in PromptBuilder.Tier.allCases {
            let output = Self.build(Self.input("What time does my Spanish class start?", tier: tier, facts: eight))
            #expect(output.pinnedFactIds == eight.map(\.id), "\(tier)")
            #expect(output.system.hasSuffix(MemoryStore.promptHeader + "\n" + eight.map { "- " + $0.text }.joined(separator: "\n")))
            #expect(output.turnNote == nil)
            #expect(output.relevantFactIds == [eight[3].id])
        }
    }

    @Test func nothingOutgrowsItsBudget() throws {
        let long = String(repeating: "Always mention the lake. Never use exclamation marks. ", count: 200)
        let manyFacts = (0..<60).map { Self.fact("Pinned fact \($0): the user likes cooking dinner number \($0)", pinned: $0 < 30, at: Double($0)) }
        let recalled = (0..<4).map { number in
            ChatRecall.Exchange(conversationId: UUID(), title: "Dinner \(number)", date: MemoryTestSupport.date(0),
                                question: String(repeating: "What can I cook tonight? ", count: 20),
                                answer: String(repeating: "A curry with rice. ", count: 80))
        }
        for tier in PromptBuilder.Tier.allCases {
            for window in [2048, 4096, 8192, 32_768] {
                let budget = PromptBuilder.budget(for: tier, windowTokens: window)
                let project = PromptBuilder.Project(id: Self.project, name: "Spring brochure", instructions: long, documentNames: ["Brief.pdf"])
                let output = Self.build(Self.input(
                    "What can I cook for dinner tonight?", tier: tier, window: window, persona: long, project: project,
                    facts: manyFacts, summary: long, recalled: recalled))
                let extras = output.systemTokens - (output.costs[.opening] ?? 0)
                // A few tokens of slack for the blank lines between parts.
                #expect(extras <= budget.systemTotal + 12, "\(tier) \(window): system \(extras) > \(budget.systemTotal)")
                #expect(output.turnNoteTokens <= budget.noteTotal + 12, "\(tier) \(window): note \(output.turnNoteTokens) > \(budget.noteTotal)")
                #expect((output.costs[.projectInstructions] ?? 0) <= budget.projectInstructions)
                #expect((output.costs[.persona] ?? 0) <= budget.persona)
                #expect((output.costs[.pinnedFacts] ?? 0) <= budget.pinnedFacts)
                #expect((output.costs[.projectReminder] ?? 0) <= budget.projectReminder)
                #expect((output.costs[.facts] ?? 0) <= budget.facts + 20)
                #expect((output.costs[.summary] ?? 0) <= budget.summary)
                #expect((output.costs[.recall] ?? 0) <= budget.recall)
                #expect(output.noteFactIds.count <= budget.maxFacts)
                #expect(output.recalledConversationIds.count <= budget.maxRecalled)
                #expect(output.cut.contains(.projectInstructions))
                #expect(output.cut.contains(.pinnedFacts))
                // Cut at the end of a sentence, never in the middle of a rule.
                #expect(output.system.contains("Always mention the lake."))
                #expect(!output.system.contains("Always mention the lake. Never use exclamation marks. Always mention\n"))
                // The reminder is a whole rule too, and closed.
                #expect(output.turnNote?.contains("Always mention the lake.") == true)
                #expect(output.turnNote?.contains("Never use]") != true)
            }
        }
    }

    @Test func whenRoomIsShortTheProjectComesBeforeMemoryAndMemoryBeforeRecall() throws {
        // A 2,048 token window: the note may take 204 tokens.
        let rule = String(repeating: "Answer in bullet points and use British spelling throughout. ", count: 3)
        let project = PromptBuilder.Project(id: Self.project, name: "Spring brochure", instructions: rule)
        let facts = (0..<12).map { Self.fact("I like cooking dinner with ingredient number \($0) from the market", at: Double($0)) }
        let output = Self.build(Self.input(
            "What can I cook for dinner tonight?", tier: .compact, window: 2048, project: project, facts: facts,
            recalled: [Self.earlier]))
        let note = try #require(output.turnNote)
        #expect(output.turnNoteTokens <= 204 + 12)
        #expect(!output.noteFactIds.isEmpty)
        let reminder = try #require(note.range(of: "[Project instructions"))
        let about = try #require(note.range(of: "[What you know about the user"))
        #expect(reminder.lowerBound < about.lowerBound)
        // With recall in the note as well, it comes last, and is what
        // gives way in too small a window.
        var crowdedNote = Self.input(
            "What can I cook for dinner tonight?", tier: .compact, window: 2048, project: project, facts: facts,
            recalled: [Self.earlier])
        crowdedNote.recallInSystem = false
        let withRecall = Self.build(crowdedNote)
        if let excerpts = withRecall.turnNote?.range(of: "[Excerpts from"),
           let facts = withRecall.turnNote?.range(of: "[What you know about the user") {
            #expect(facts.lowerBound < excerpts.lowerBound)
        }
        crowdedNote.windowTokens = 1000
        let tight = Self.build(crowdedNote)
        #expect(tight.turnNote?.contains("[Project instructions") == true)
        #expect(tight.costs[.recall] == nil && tight.recalledConversationIds.isEmpty)

        // In the system prompt the instructions are served before the persona.
        let long = String(repeating: "Be brief. ", count: 400)
        let crowded = Self.build(Self.input(tier: .standard, window: 2048, persona: long,
                                            project: .init(id: Self.project, name: "P", instructions: long)))
        #expect((crowded.costs[.projectInstructions] ?? 0) > (crowded.costs[.persona] ?? 0))
    }

    // MARK: - Templates

    @Test func aWordingCanBeSwappedWithoutTouchingTheLogic() throws {
        let input = Self.input(project: Self.brochure, facts: Self.manyFacts)
        let swapped = PromptTemplates.standard.updating(tier: .standard, language: .english) { template in
            template.opening = "You are a test. {languageRule}"
            template.facts = "USER FACTS >> {facts}"
            template.noteFactLine = "<{fact}>"
            template.noteSentenceEnd = ""
            template.projectInstructions = "RULES FOR {project}: {instructions}"
            template.projectDocuments = "FILES: {documents}"
            template.projectReminder = ""
        }
        let output = PromptBuilder.build(input, templates: swapped, embedder: .none)
        #expect(output.system.hasPrefix("You are a test. " + AppLanguage.english.modelInstruction))
        #expect(output.system.contains("RULES FOR Spring brochure: Always answer in bullet points."))
        #expect(output.system.contains("FILES: \"Brief.pdf\", \"Price list.xlsx\""))
        #expect(try #require(output.turnNote) == "USER FACTS >> <I'm vegetarian>")
        // Other tiers are untouched.
        #expect(PromptBuilder.build(Self.input(tier: .large, facts: Self.facts), templates: swapped, embedder: .none).system
            .hasPrefix(AssistantPrompt.standard))
        #expect(swapped != PromptTemplates.standard)
        #expect(swapped.replacing(tier: .standard, language: .english,
                                  with: PromptTemplates.standard.template(tier: .standard, language: .english)) == PromptTemplates.standard)
    }

    @Test func everyTemplateHasItsPlaceholders() {
        for tier in PromptBuilder.Tier.allCases {
            for language in AppLanguage.allCases {
                let template = PromptTemplates.standard.template(tier: tier, language: language)
                let label = "\(tier) \(language)"
                #expect(template.opening.contains("{languageRule}"), "\(label)")
                #expect(template.projectInstructions.contains("{instructions}"), "\(label)")
                #expect(template.projectReminder.contains("{instructions}"), "\(label)")
                #expect(template.pinnedLine.contains("{fact}") && template.noteFactLine.contains("{fact}"), "\(label)")
                #expect(template.facts.contains("{facts}") && template.projectFacts.contains("{facts}"), "\(label)")
                #expect(template.summary.contains("{summary}"), "\(label)")
                #expect(template.recall.contains("{exchanges}") && template.recallInSystem.contains("{exchanges}"), "\(label)")
                #expect(template.recallLine.contains("{user}") && template.recallLine.contains("{assistant}"), "\(label)")
                for key in ["{question}", "{answer}"] {
                    #expect(template.recallLine.contains(key), "\(label) \(key)")
                }
                for key in ["{words}", "{languageRule}", "{previous}", "{transcript}"] {
                    #expect(template.summarize.contains(key), "\(label) \(key)")
                }
                for key in ["{count}", "{languageRule}", "{known}", "{transcript}"] {
                    #expect(template.memoryReview.contains(key), "\(label) \(key)")
                }
                let all = [template.opening, template.projectInstructions, template.projectDocuments, template.facts,
                           template.projectFacts, template.projectReminder, template.summary, template.recall,
                           template.recallLine, template.summarize, template.memoryReview, template.noteOpen]
                #expect(!all.contains { $0.contains("\u{2014}") || $0.contains("\u{2013}") }, "\(label)")
            }
        }
    }

    // MARK: - Using the output

    @Test func theNoteGoesInFrontOfTheQuestionOrAfterAPicture() {
        var output = Self.build(Self.input(project: Self.brochure))
        let note = output.turnNote!
        #expect(output.prompt(for: "What should I cook tonight?") == note + "\n\nWhat should I cook tonight?")
        #expect(output.prompt(for: "What is this?", hasImage: true) == "What is this?\n\n" + note)
        output.turnNote = nil
        #expect(output.prompt(for: "Hello") == "Hello")
    }

    @Test func thePromptsTheAppSendsItselfAreBuiltFromTheSameTable() {
        let turns: [PromptBuilder.Turn] = [
            .init(role: .user, text: "I live in Lindau and I'm planning a week of dinners."),
            .init(role: .assistant, text: "Here is a plan for seven dinners."),
            .init(role: .system, text: "hidden"),
            .init(role: .user, text: "Make Tuesday vegetarian, " + String(repeating: "please ", count: 300)),
        ]
        let summary = PromptBuilder.summaryPrompt(previous: "The user likes cooking.", turns: turns, language: .german,
                                                  tier: .standard, maxWords: 90, transcriptTokens: 200)
        // The request that was measured on a long chat (`evals/RESULTS.md`,
        // "Long chats"): what the user stated, not what was asked.
        #expect(summary.hasPrefix("Note what the user said about themselves and their plans in the conversation below, in at most six short bullet points: every name, number, date and decision the user stated. Leave out questions the user only asked and what the assistant answered. Do not add anything."))
        #expect(summary.contains("At most 90 words"))
        #expect(summary.contains("Write in German."))
        #expect(summary.contains("Notes so far (they still matter):\nThe user likes cooking."))
        #expect(summary.contains("User: I live in Lindau and I'm planning a week of dinners."))
        #expect(summary.contains("Assistant: Here is a plan for seven dinners."))
        #expect(!summary.contains("hidden"))
        #expect(MemoryText.tokenCost(summary) < 500)
        #expect(!PromptBuilder.summaryPrompt(previous: nil, turns: turns, language: .english, tier: .compact, maxWords: 60,
                                             transcriptTokens: 200).contains("what came before"))
        #expect(AssistantPrompt.summarizer == "You write short, faithful notes. Use only what the conversation says.")

        let review = PromptBuilder.memoryReviewPrompt(turns: turns, known: ["I'm vegetarian"], language: .automatic, tier: .standard)
        #expect(review.contains("at most 5 lines"))
        #expect(review.contains("Write in the language the user writes in."))
        #expect(review.contains("Already remembered, do not list again:\n- I'm vegetarian"))
        #expect(review.contains("User: I live in Lindau"))
        // Only what the user wrote is shown to the model.
        #expect(!review.contains("Here is a plan"))
        #expect(review.hasSuffix("Facts:"))
        let compact = PromptBuilder.memoryReviewPrompt(turns: turns, known: [], language: .english, tier: .compact, maxFacts: 3)
        #expect(compact.contains("at most 3") && !compact.contains("Already known"))
        #expect(compact.count < review.count)
    }

    @Test func aModelsBulletPointsBecomeOneParagraph() {
        let answer = "- The user booked a flight to Lisbon for 9 May\n- It leaves at 7:15.\n\n* Hotel: still open\n2. Budget is 400 euros"
        #expect(PromptBuilder.summaryParagraph(fromModelAnswer: answer)
            == "The user booked a flight to Lisbon for 9 May. It leaves at 7:15. Hotel: still open. Budget is 400 euros.")
        #expect(PromptBuilder.summaryParagraph(fromModelAnswer: "One sentence already.") == "One sentence already.")
        #expect(PromptBuilder.summaryParagraph(fromModelAnswer: " \n ").isEmpty)
        // What `ChatContextStore` then keeps of it.
        #expect(ChatContextStore.cleaned(PromptBuilder.summaryParagraph(fromModelAnswer: answer), maxTokens: 200)
            == "The user booked a flight to Lisbon for 9 May. It leaves at 7:15. Hotel: still open. Budget is 400 euros.")
    }

    @Test @MainActor func aModelIsPlacedInItsTier() {
        #expect(PromptBuilder.Tier.tier(for: nil) == .standard)
        #expect(PromptBuilder.Tier.tier(for: .appleIntelligence) == .standard)
        for model in AIModel.macModels {
            #expect(PromptBuilder.Tier.tier(for: model) == .large, "\(model.name)")
        }
        for model in AIModel.allModels {
            #expect((PromptBuilder.Tier.tier(for: model) == .compact) == model.prefersCompactPrompt, "\(model.name)")
            #expect(PromptBuilder.Tier.tier(for: model)
                == PromptBuilder.Tier.tier(sizeBytes: model.sizeBytes, huggingFaceId: model.huggingFaceId, isMacClass: model.isMacClass))
        }
        #expect(AIModel.allModels.contains { PromptBuilder.Tier.tier(for: $0) == .compact })
        #expect(AIModel.allModels.contains { PromptBuilder.Tier.tier(for: $0) == .standard })
        #expect(PromptBuilder.Tier.tier(for: .qwen35_2B) == .standard)
    }

    @Test @MainActor func theInputIsGatheredFromTheStores() throws {
        let directory = MemoryTestSupport.directory()
        let memory = MemoryStore(directory: directory, defaults: MemoryTestSupport.defaults())
        let projects = ProjectStore(directory: directory, memory: memory, index: FakeDocumentIndex())
        let folder = UUID()
        memory.remember("I'm vegetarian")
        memory.remember("The client is called Mara Lindqvist", projectId: folder, pinned: true)
        memory.remember("A fact of another project", projectId: UUID())
        try projects.setInstructions("Always answer in bullet points.", for: folder)
        try projects.attachDocument(id: UUID(), name: "Brief.pdf", characterCount: 10, to: folder)
        try projects.setDefaultPersona(Persona.builtIns[1].id, for: folder)

        let input = PromptBuilder.liveInput(
            question: "What should I cook tonight?", appLanguage: .english, model: nil, windowTokens: 8192,
            folder: (folder, "Spring brochure"), summary: "S", memory: memory, projects: projects)
        #expect(input.tier == .standard)
        #expect(input.project == PromptBuilder.Project(id: folder, name: "Spring brochure",
                                                       instructions: "Always answer in bullet points.", documentNames: ["Brief.pdf"]))
        #expect(input.persona == Persona.builtIns[1].instructions)
        #expect(input.facts.map(\.text) == ["I'm vegetarian", "The client is called Mara Lindqvist"])
        #expect(input.summary == "S")

        let output = PromptBuilder.build(input, embedder: .none)
        #expect(output.system.contains("Always answer in bullet points."))
        #expect(output.system.contains("Mara Lindqvist"))
        #expect(output.system.contains("- I'm vegetarian"))
        #expect(output.turnNote == "[Project instructions, follow them in this answer: Always answer in bullet points.]")
        #expect(output.relevantFactIds == [memory.facts[0].id])
        memory.markUsed(output.relevantFactIds, at: MemoryTestSupport.date(5))
        #expect(memory.facts.filter { $0.lastUsedAt != nil }.count == 1)
        // Marking them used does not ask for a new session.
        let again = PromptBuilder.liveInput(
            question: "And tomorrow?", appLanguage: .english, model: nil, windowTokens: 8192,
            folder: (folder, "Spring brochure"), summary: "S", memory: memory, projects: projects)
        #expect(PromptBuilder.build(again, embedder: .none).signature == output.signature)
        // A fact saved from the chat does: the model must be told.
        memory.remember("I live in Lindau")
        let told = PromptBuilder.liveInput(
            question: "And tomorrow?", appLanguage: .english, model: nil, windowTokens: 8192,
            folder: (folder, "Spring brochure"), summary: "S", memory: memory, projects: projects)
        #expect(PromptBuilder.build(told, embedder: .none).signature != output.signature)

        // Outside the folder: no project, the app's own persona, global facts.
        memory.isEnabled = false
        let outside = PromptBuilder.liveInput(question: "Hi", appLanguage: .english, model: nil, windowTokens: 8192,
                                              folder: nil, memory: memory, projects: projects)
        #expect(outside.project == nil && outside.facts.isEmpty)
    }
}
