//
//  PromptBuilderTests.swift
//  AIGoodbyeTests
//
//  What the model reads: the system prompt that stays the same for a
//  session, the note that changes with every message, what each part costs,
//  and the signature that tells the chat when to start a new session.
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

    @Test func withNothingToAddTheSystemPromptIsTheOneTheAppAlwaysSent() {
        for language in AppLanguage.allCases {
            let output = Self.build(Self.input(language: language))
            #expect(output.system == MLXService.basePrompt + " " + language.modelInstruction)
            #expect(output.system == MLXService.basePrompt(for: language))
            #expect(output.turnNote == nil)
            #expect(output.usedFactIds.isEmpty)
            #expect(output.cut.isEmpty)
        }
        let compact = Self.build(Self.input(tier: .compact, language: .german))
        #expect(compact.system == MLXService.compactBasePrompt + " " + AppLanguage.german.modelInstruction)
        #expect(Self.build(Self.input(tier: .large)).system == Self.build(Self.input(tier: .standard)).system)
    }

    @Test func personaProjectAndPinnedFactsFollowInReadingOrder() {
        let output = Self.build(Self.input(persona: "Act as a careful editor.", project: Self.brochure, facts: Self.facts))
        let system = output.system
        let positions = [
            MLXService.basePrompt,
            "Act as a careful editor.",
            "project \"Spring brochure\"",
            "Always answer in bullet points. Use British spelling.",
            "\"Brief.pdf\", \"Price list.xlsx\"",
            "Things to keep in mind for the project \"Spring brochure\":\n- The client is called Mara Lindqvist",
            MemoryStore.promptHeader + "\n- My name is Jonas von Halden",
        ].map { system.range(of: $0)?.lowerBound }
        #expect(!positions.contains(nil), "\(system)")
        #expect(positions.compactMap { $0 } == positions.compactMap { $0 }.sorted())
        // Not pinned, so not in the system prompt.
        #expect(!system.contains("vegetarian"))
        #expect(!system.contains("12 April"))
        #expect(!system.contains("another project"))
        #expect(output.pinnedFactIds == [Self.facts[0].id, Self.facts[4].id])
        #expect(output.systemTokens == MemoryText.tokenCost(system))
    }

    @Test func aChatOutsideTheProjectSeesNoneOfIt() {
        let output = Self.build(Self.input("When is the brochure due?", facts: Self.facts))
        #expect(!output.system.contains("Mara Lindqvist"))
        #expect(output.turnNote?.contains("12 April") != true)
        #expect(output.pinnedFactIds == [Self.facts[0].id])
    }

    // MARK: - Turn note

    @Test func theNoteCarriesTheFactsThatFitTheQuestion() throws {
        let output = Self.build(Self.input(project: Self.brochure, facts: Self.facts))
        let note = try #require(output.turnNote)
        #expect(note.hasPrefix("[Background from the app for this message."))
        #expect(note.contains("What the user has told the app about themselves:\n- I'm vegetarian"))
        // Pinned facts are in the system prompt, not said twice.
        #expect(!note.contains("Jonas"))
        #expect(!note.contains("another project"))
        // The fact that fits first; then, on this tier, the most recent
        // ones up to three.
        #expect(output.noteFactIds == [Self.facts[2].id, Self.facts[5].id, Self.facts[3].id])
        #expect(output.usedFactIds == [Self.facts[0].id, Self.facts[4].id] + output.noteFactIds)
        #expect(output.turnNoteTokens == MemoryText.tokenCost(note))
        let small = Self.build(Self.input(tier: .compact, project: Self.brochure, facts: Self.facts))
        #expect(small.noteFactIds == [Self.facts[2].id])

        let work = Self.build(Self.input("When is the brochure due?", project: Self.brochure, facts: Self.facts))
        #expect(try #require(work.turnNote).contains("Notes for the project “Spring brochure”:\n- The brochure is due on 12 April"))
        #expect(work.noteFactIds.first == Self.facts[5].id)
    }

    @Test func summaryAndRecalledExchangesGoIntoTheNoteInOrder() throws {
        let output = Self.build(Self.input(
            facts: Self.facts, summary: "The user is planning meals for a week with guests.", recalled: [Self.earlier]))
        let note = try #require(output.turnNote)
        let positions = ["- I'm vegetarian", "Earlier in this conversation: The user is planning meals",
                         "From earlier chats:", "“Dinner ideas”", "What can I cook with chickpeas?", "chickpea curry"]
            .map { note.range(of: $0)?.lowerBound }
        #expect(!positions.contains(nil), "\(note)")
        #expect(positions.compactMap { $0 } == positions.compactMap { $0 }.sorted())
        #expect(output.recalledConversationIds == [Self.earlier.conversationId])
        #expect(note.contains(ChatRecall.dateText(Self.earlier.date, language: .english, timeZone: TimeZone(identifier: "UTC")!)))
        for part in [PromptBuilder.Part.opening, .pinnedFacts, .facts, .summary, .recall] {
            #expect((output.costs[part] ?? 0) > 0, "\(part)")
        }
        #expect(output.costs[.persona] == nil)
        #expect(output.costs[.projectReminder] == nil)
    }

    @Test func theSmallestModelsGetOneLineWithTheProjectsRuleInIt() throws {
        let german = Self.build(Self.input("Was kann ich heute Abend kochen?", tier: .compact, language: .german,
                                           project: Self.brochure, facts: Self.facts + [Self.fact("Ich bin Vegetarier", at: 9)]))
        let note = try #require(german.turnNote)
        #expect(note.hasPrefix("(") && note.hasSuffix(")"))
        #expect(!note.contains("\n"))
        #expect(note.contains("Regel für das Projekt „Spring brochure“: Always answer in bullet points. Use British spelling."))
        #expect(note.contains("Das hat der Nutzer der App über sich gesagt: „Ich bin Vegetarier“"))
        #expect((german.costs[.projectReminder] ?? 0) > 0)
        // The system prompt has the instructions too, in the short wording.
        #expect(german.system.contains("Project \"Spring brochure\". Follow these instructions from the user:\nAlways answer"))
        #expect(!german.system.contains("Documents in this project"))

        // Larger models keep the instructions in the system prompt only.
        let standard = Self.build(Self.input("Was kann ich heute Abend kochen?", language: .german, project: Self.brochure, facts: Self.facts))
        #expect(standard.turnNote?.contains("Regel für das Projekt") != true)
        #expect(standard.costs[.projectReminder] == nil)
        // No project, no facts that fit: no note at all.
        #expect(Self.build(Self.input("Wie viel ist 17 mal 3?", tier: .compact, language: .german, facts: Self.facts)).turnNote == nil)
    }

    @Test func theSmallestModelsGetNoFactThatDoesNotFitTheLargerOnesAFewRecent() {
        let question = "Write a limerick about autumn"
        #expect(Self.build(Self.input(question, tier: .compact, facts: Self.facts)).noteFactIds.isEmpty)
        let standard = Self.build(Self.input(question, tier: .standard, facts: Self.facts)).noteFactIds
        let large = Self.build(Self.input(question, tier: .large, facts: Self.facts)).noteFactIds
        // The three unpinned global facts, most recent first.
        #expect(standard == [Self.facts[3].id, Self.facts[2].id, Self.facts[1].id])
        #expect(large == standard)
    }

    @Test func theNoteIsWrittenInTheLanguageOfTheAnswer() throws {
        let facts = [Self.fact("I live in Lindau", at: 0), Self.fact("Ich wohne in Lindau", at: 1), Self.fact("我住在林道", at: 2),
                     Self.fact("Я живу в Линдау", at: 3), Self.fact("リンダウに住んでいます", at: 4)]
        for language in AppLanguage.allCases where language != .automatic {
            for tier in PromptBuilder.Tier.allCases {
                let output = Self.build(Self.input("Lindau", tier: tier, language: language, facts: facts, summary: "S.", recalled: [Self.earlier]))
                let note = try #require(output.turnNote, "\(language) \(tier)")
                let template = PromptTemplates.standard.template(tier: tier, language: language)
                #expect(note.contains("Lindau"))
                // The smallest models get no exchanges from other chats.
                #expect(note.contains("Dinner ideas") == (tier != .compact), "\(language) \(tier)")
                #expect(!note.contains("{"), "\(language) \(tier): \(note)")
                #expect(note.contains(PromptTemplate.fill(template.summary, ["summary": "S."])))
                // The system prompt stays English in every language.
                #expect(output.system.hasPrefix(tier == .compact ? MLXService.compactBasePrompt : MLXService.basePrompt))
            }
        }
        // With Automatic, the question decides.
        let automatic = Self.build(Self.input("Was weißt du über Lindau und den Bodensee?", language: .automatic, facts: facts))
        #expect(automatic.turnNote?.contains("Das hat der Nutzer der App über sich gesagt") == true)
        #expect(automatic.system.hasSuffix(AppLanguage.automatic.modelInstruction))
    }

    // MARK: - Signature

    @Test func theSignatureChangesExactlyWhenTheSystemPromptDoes() {
        let base = Self.input(persona: "Act as a careful editor.", project: Self.brochure, facts: Self.facts)
        let first = Self.build(base)
        #expect(first.signature == PromptBuilder.signature(of: first.system))
        #expect(first.signature == Self.build(base).signature)

        // The same session: another question, a summary, recall, a new
        // unpinned fact, a fact that was used.
        var same = base
        same.question = "When is the brochure due?"
        same.summary = "The user is planning a brochure."
        same.recalled = [Self.earlier]
        same.facts.append(Self.fact("I speak German and English", at: 20))
        same.facts[1].lastUsedAt = MemoryTestSupport.date(999)
        same.facts[0].lastUsedAt = MemoryTestSupport.date(999)
        let later = Self.build(same)
        #expect(later.system == first.system)
        #expect(later.signature == first.signature)
        #expect(later.turnNote != first.turnNote)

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
        changed.project?.documentNames = ["Brief.pdf"]
        changes.append(changed)
        changed = base
        changed.facts[0].text = "My name is Jonas"
        changes.append(changed)
        changed = base
        changed.facts[2].isPinned = true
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
        #expect(compact.recentFacts == 0 && compact.projectReminder > 0)
        #expect(compact.maxRecalled == 0 && standard.maxRecalled == 2 && large.maxRecalled == 3)
        #expect(standard.projectReminder == 0 && large.projectReminder == 0)
        // Apple Intelligence: 4,096 tokens.
        let small = PromptBuilder.budget(for: .standard, windowTokens: 4096)
        #expect(small.systemTotal == 4096 / 5)
        #expect(small.noteTotal == 4096 / 10)
        #expect(PromptBuilder.budget(for: .large, windowTokens: 2048).noteTotal == 204)
        #expect(PromptBuilder.systemOrder.first == .projectInstructions)
        #expect(PromptBuilder.noteOrder == [.projectReminder, .facts, .summary, .recall])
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
            }
        }
    }

    @Test func whenRoomIsShortTheProjectComesBeforeMemoryAndMemoryBeforeRecall() throws {
        // A 2,048 token window: the note may take 204 tokens.
        let rule = String(repeating: "Answer in bullet points and use British spelling throughout. ", count: 3)
        let project = PromptBuilder.Project(id: Self.project, name: "Spring brochure", instructions: rule)
        let facts = (0..<6).map { Self.fact("I like cooking dinner with ingredient number \($0) from the market", at: Double($0)) }
        let output = Self.build(Self.input(
            "What can I cook for dinner tonight?", tier: .compact, window: 2048, project: project, facts: facts,
            summary: String(repeating: "The user plans a dinner. ", count: 30), recalled: [Self.earlier]))
        let note = try #require(output.turnNote)
        #expect(output.turnNoteTokens <= 204 + 12)
        #expect(note.contains("Rule for the project “Spring brochure”: Answer in bullet points"))
        #expect(!output.noteFactIds.isEmpty)
        let reminder = try #require(note.range(of: "Rule for the project"))
        let about = try #require(note.range(of: "What the user has told the app"))
        #expect(reminder.lowerBound < about.lowerBound)
        #expect((output.costs[.summary] ?? 0) > 0)
        #expect(output.costs[.recall] == nil && output.recalledConversationIds.isEmpty)

        // On a larger model in a small window, recall is what gives way.
        let squeezed = Self.build(Self.input(
            "What can I cook for dinner tonight?", tier: .standard, window: 2048, facts: facts,
            summary: String(repeating: "The user plans a dinner. ", count: 30), recalled: [Self.earlier]))
        #expect(!squeezed.noteFactIds.isEmpty)
        #expect((squeezed.costs[.summary] ?? 0) > 0)
        #expect((squeezed.costs[.recall] ?? 0) < (squeezed.costs[.summary] ?? 0))

        // In the system prompt the instructions are served before the persona.
        let long = String(repeating: "Be brief. ", count: 400)
        let crowded = Self.build(Self.input(tier: .standard, window: 2048, persona: long,
                                            project: .init(id: Self.project, name: "P", instructions: long)))
        #expect((crowded.costs[.projectInstructions] ?? 0) > (crowded.costs[.persona] ?? 0))
    }

    // MARK: - Templates

    @Test func aWordingCanBeSwappedWithoutTouchingTheLogic() throws {
        let input = Self.input(project: Self.brochure, facts: Self.facts)
        let swapped = PromptTemplates.standard.updating(tier: .standard, language: .english) { template in
            template.opening = "You are a test. {languageRule}"
            template.facts = "USER FACTS >> {facts}"
            template.noteFactLine = "<{fact}>"
            template.projectInstructions = "RULES FOR {project}: {instructions}"
            template.projectDocuments = ""
        }
        let output = PromptBuilder.build(input, templates: swapped, embedder: .none)
        #expect(output.system.hasPrefix("You are a test. " + AppLanguage.english.modelInstruction))
        #expect(output.system.contains("RULES FOR Spring brochure: Always answer in bullet points."))
        #expect(!output.system.contains("Brief.pdf"))
        #expect(try #require(output.turnNote).contains("USER FACTS >> <I'm vegetarian>"))
        // Other tiers and languages are untouched.
        #expect(PromptBuilder.build(Self.input(tier: .large, facts: Self.facts), templates: swapped, embedder: .none).system
            .hasPrefix(MLXService.basePrompt))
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
                #expect(template.projectInstructions.contains("{instructions}") && template.projectInstructions.contains("{project}"), "\(label)")
                #expect(template.pinnedLine.contains("{fact}") && template.noteFactLine.contains("{fact}"), "\(label)")
                #expect(template.facts.contains("{facts}") && template.projectFacts.contains("{facts}"), "\(label)")
                #expect(template.projectFacts.contains("{project}"), "\(label)")
                #expect(template.summary.contains("{summary}"), "\(label)")
                #expect(template.recall.contains("{exchanges}"), "\(label)")
                for key in ["{title}", "{date}", "{question}", "{answer}"] {
                    #expect(template.recallLine.contains(key), "\(label) \(key)")
                }
                #expect((tier == .compact) == template.projectReminder.contains("{instructions}"), "\(label)")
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
        var output = Self.build(Self.input(facts: Self.facts))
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
        #expect(summary.contains("At most 90 words"))
        #expect(summary.contains("Write in German."))
        #expect(summary.contains("Summary of what came before (keep what still matters):\nThe user likes cooking."))
        #expect(summary.contains("User: I live in Lindau and I'm planning a week of dinners."))
        #expect(summary.contains("Assistant: Here is a plan for seven dinners."))
        #expect(!summary.contains("hidden"))
        #expect(summary.hasSuffix("Summary:"))
        #expect(MemoryText.tokenCost(summary) < 500)
        #expect(!PromptBuilder.summaryPrompt(previous: nil, turns: turns, language: .english, tier: .compact, maxWords: 60,
                                             transcriptTokens: 200).contains("Before that"))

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

    @Test @MainActor func aModelIsPlacedInItsTier() {
        #expect(PromptBuilder.Tier.tier(for: nil) == .standard)
        #expect(PromptBuilder.Tier.tier(for: .appleIntelligence) == .standard)
        for model in AIModel.macModels {
            #expect(PromptBuilder.Tier.tier(for: model) == .large, "\(model.name)")
        }
        for model in AIModel.allModels where model.prefersCompactPrompt {
            #expect(PromptBuilder.Tier.tier(for: model) == .compact, "\(model.name)")
        }
        #expect(AIModel.allModels.contains { PromptBuilder.Tier.tier(for: $0) == .compact })
        #expect(AIModel.allModels.contains { PromptBuilder.Tier.tier(for: $0) == .standard })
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
        #expect(output.turnNote?.contains("I'm vegetarian") == true)
        memory.markUsed(output.usedFactIds, at: MemoryTestSupport.date(5))
        #expect(memory.facts.filter { $0.lastUsedAt != nil }.count == 2)
        // Marking them used does not ask for a new session.
        let again = PromptBuilder.liveInput(
            question: "And tomorrow?", appLanguage: .english, model: nil, windowTokens: 8192,
            folder: (folder, "Spring brochure"), memory: memory, projects: projects)
        #expect(PromptBuilder.build(again, embedder: .none).signature == output.signature)

        // Outside the folder: no project, the app's own persona, global facts.
        memory.isEnabled = false
        let outside = PromptBuilder.liveInput(question: "Hi", appLanguage: .english, model: nil, windowTokens: 8192,
                                              folder: nil, memory: memory, projects: projects)
        #expect(outside.project == nil && outside.facts.isEmpty)
    }
}
