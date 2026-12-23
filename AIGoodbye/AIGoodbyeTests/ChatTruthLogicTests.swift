//
//  ChatTruthLogicTests.swift
//  AIGoodbyeTests
//
//  The rules behind the chat's send path that need no chat to test: where
//  a project's chat may recall from, what a rewritten summary must keep,
//  how much history Apple Intelligence is given, and the list of a
//  project's files. Invented names.
//

import Testing
import Foundation
@testable import AIGoodbye

struct ChatTruthLogicTests {

    // MARK: - Earlier chats and projects

    private static let garden = UUID()
    private static let taxes = UUID()
    private static let folders: [(id: UUID, name: String)] = [
        (garden, "Garten Lindau"), (taxes, "Steuer 2026"), (UUID(), "AI"), (UUID(), "Art"),
    ]

    @Test func aChatRecallsFromItsOwnSideOfAProjectsEdgeUnlessTheQuestionNamesAProject() {
        typealias Scope = ChatRecall.Scope
        // Outside any project: the chats outside any project.
        #expect(ChatRecall.scope(for: "How high may the fence be?", inFolder: nil, folders: Self.folders)
            == Scope(folders: [], includesUnfiled: true))
        // In a project: that project's chats, and none from outside.
        #expect(ChatRecall.scope(for: "How high may the fence be?", inFolder: Self.taxes, folders: Self.folders)
            == Scope(folders: [Self.taxes], includesUnfiled: false))
        // A project named in the question is recalled from as well, from
        // inside another project and from outside any.
        #expect(ChatRecall.scope(for: "What did we decide in the garten lindau project?", inFolder: Self.taxes, folders: Self.folders)
            == Scope(folders: [Self.taxes, Self.garden], includesUnfiled: false))
        #expect(ChatRecall.scope(for: "Wie war das im Projekt „Garten Lindau“?", inFolder: Self.taxes, folders: Self.folders)
            == Scope(folders: [Self.taxes, Self.garden], includesUnfiled: false))
        #expect(ChatRecall.scope(for: "What did we decide in the Garten Lindau project?", inFolder: nil, folders: Self.folders)
            == Scope(folders: [Self.garden], includesUnfiled: true))
    }

    @Test func aPlainChatFindsPlainChatsAndAProjectsOnlyWhenTheProjectIsNamed() {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        func exchange(_ chat: UUID, _ folder: UUID?, _ question: String, _ answer: String, incognito: Bool = false)
            -> [ChatRecall.PastMessage] {
            [ChatRecall.PastMessage(conversationId: chat, title: "Chat", date: now, role: .user, text: question,
                                    isIncognito: incognito, folderId: folder),
             ChatRecall.PastMessage(conversationId: chat, title: "Chat", date: now.addingTimeInterval(1), role: .assistant,
                                    text: answer, isIncognito: incognito, folderId: folder)]
        }
        let inGarden = UUID(), loose = UUID(), secret = UUID()
        let index = ChatRecall.Index(messages:
            exchange(inGarden, Self.garden, "When does the ferry to Meersburg leave?", "The ferry to Meersburg leaves at 14:35 from pier 3.")
            + exchange(loose, nil, "When does the ferry to Bregenz leave on Sundays?", "The ferry to Bregenz leaves at 10:05 on Sundays.")
            + exchange(secret, nil, "When does the ferry to Konstanz leave?", "The ferry to Konstanz leaves at 9:15.", incognito: true))
        func found(_ question: String, inFolder folder: UUID?) -> Set<UUID> {
            let scope = ChatRecall.scope(for: question, inFolder: folder, folders: Self.folders)
            let query = ChatRecall.query(for: question, folders: Self.folders)
            return Set(index.search(query, excluding: nil, inFolder: folder, scope: scope).map(\.conversationId))
        }
        // A plain chat: the plain chat, not the project's and never the
        // private one.
        #expect(found("When does the ferry leave?", inFolder: nil) == [loose])
        // With the project named, its chat too.
        #expect(found("When does the ferry leave, as we said in Garten Lindau?", inFolder: nil) == [loose, inGarden])
        // A chat of the project: its own chats, not the plain one.
        #expect(found("When does the ferry leave?", inFolder: Self.garden) == [inGarden])
        // A chat of another project: neither.
        #expect(found("When does the ferry leave?", inFolder: Self.taxes).isEmpty)
        // The project's name is where to look, not a word to look for.
        #expect(ChatRecall.query(for: "When does the ferry leave, as we said in Garten Lindau?", folders: Self.folders)
            == "when does the ferry leave, as we said in  ?")
        #expect(ChatRecall.query(for: "When does the ferry leave?", folders: Self.folders) == "When does the ferry leave?")
        // And no scope at all (callers that have none) finds both, and
        // still not the private chat.
        #expect(Set(index.search("When does the ferry leave?", excluding: nil).map(\.conversationId)) == [loose, inGarden])
    }

    @Test func aProjectIsNamedByItsWholeNameAsAWord() {
        #expect(ChatRecall.namedFolders(in: "Was steht in Steuer 2026 dazu?", folders: Self.folders) == [Self.taxes])
        // Part of another word, or a name too short to mean anything.
        #expect(ChatRecall.namedFolders(in: "When does the party start? Is AI involved?", folders: Self.folders).isEmpty)
        #expect(ChatRecall.namedFolders(in: "Gartenzaun in Lindau", folders: Self.folders).isEmpty)
        #expect(ChatRecall.namedFolders(in: "I like art. Art is fun.", folders: Self.folders).count == 1)
        #expect(ChatRecall.namedFolders(in: "", folders: Self.folders).isEmpty)
    }

    @Test func theIndexFindsOnlyInTheProjectsItIsAllowed() {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        func exchange(_ chat: UUID, _ folder: UUID?, _ question: String, _ answer: String) -> [ChatRecall.PastMessage] {
            [ChatRecall.PastMessage(conversationId: chat, title: "Chat", date: now, role: .user, text: question, folderId: folder),
             ChatRecall.PastMessage(conversationId: chat, title: "Chat", date: now.addingTimeInterval(1), role: .assistant, text: answer, folderId: folder)]
        }
        let inGarden = UUID(), inTaxes = UUID(), loose = UUID()
        let index = ChatRecall.Index(messages:
            exchange(inGarden, Self.garden, "How high may the garden fence be?", "The garden fence may be 1.8 meters high.")
            + exchange(inTaxes, Self.taxes, "How high is the fence allowance in the tax form?", "The fence allowance is 300 euros.")
            + exchange(loose, nil, "Which paint is best for a garden fence?", "A weatherproof glaze is best for a garden fence."))
        let question = "How high may the garden fence be?"
        // Everywhere.
        #expect(Set(index.search(question, excluding: nil).map(\.conversationId)).isSuperset(of: [inGarden, loose]))
        // Only the tax project: neither the garden's chat nor the one in
        // no project at all.
        let taxesOnly = index.search(question, excluding: nil, inFolder: Self.taxes, onlyInFolders: [Self.taxes])
        #expect(taxesOnly.allSatisfy { $0.conversationId == inTaxes })
        // With the garden named, its chat is found again.
        let both = index.search(question, excluding: nil, inFolder: Self.taxes, onlyInFolders: [Self.taxes, Self.garden])
        #expect(both.contains { $0.conversationId == inGarden })
        #expect(!both.contains { $0.conversationId == loose })
        // An incognito chat is in no index, whoever passes it in.
        let hidden = ChatRecall.Index(messages: [
            ChatRecall.PastMessage(conversationId: UUID(), title: "x", date: now, role: .user, text: question, isIncognito: true),
            ChatRecall.PastMessage(conversationId: UUID(), title: "x", date: now, role: .assistant, text: "1.8 meters", isIncognito: true),
        ])
        #expect(hidden.exchanges.isEmpty)
    }

    // MARK: - What a rewritten summary keeps

    @Test func aSummarySaysEachThingOnce() {
        let looped = "User plans a trip in May. User's wife and two kids are present. User's wife and two kids are present. "
            + "User's wife and two kids are present. user's wife and two kids are present"
        #expect(ChatContextStore.cleaned(looped, maxTokens: 200) == "User plans a trip in May. User's wife and two kids are present.")
        #expect(ChatContextStore.sentences(of: "Flug am 9. Mai. Abflug um 7:15! Wohin? 東京へ行く。大阪も。").count == 6)
    }

    @Test func aSummaryKeepsNotesAboutTheUserNotQuestionsOrWhatTheAssistantDid() {
        let written = "User: Sister Mara Lindqvist lives in Bregenz; front door code 4821. Assistant: Declined code access and external info requests. "
            + "User: How do I keep sandwiches fresh on a day trip? Budget: 1,800 euros. Assistent: Hat eine Packliste geschrieben."
        #expect(ChatContextStore.cleaned(written, maxTokens: 200)
            == "User: Sister Mara Lindqvist lives in Bregenz; front door code 4821. Budget: 1,800 euros.")
        // A capital after a label is the label's doing, not a name.
        #expect(ChatContextStore.factTokens(in: "Decision: Explain why lakes are colder.").isEmpty)
        #expect(ChatContextStore.factTokens(in: "User: Sister Mara Lindqvist lives in Bregenz.") == ["mara", "lindqvist", "bregenz"])
    }

    @Test func aNameOrANumberTheSummaryHadIsNotLostWhenTheModelRewritesIt() {
        let first = "User plans a trip to Lake Constance in May. User's sister Mara Lindqvist lives in Bregenz. The door code is 4821. User arrives on 9 May."
        // The rewriting drops the sister's name and the door code.
        let second = "User plans a trip to Lake Constance in May. User's sister lives in Bregenz. User arrives on 9 May. User's budget is 1,800 euros."
        let kept = ChatContextStore.keepingFacts(of: first, in: second, maxTokens: 200)
        #expect(kept.contains("Mara Lindqvist"))
        #expect(kept.contains("4821"))
        #expect(kept.contains("1,800"))
        // Nothing twice: what the new summary still says is not repeated.
        #expect(kept.components(separatedBy: "9 May").count == 2)
        #expect(kept.components(separatedBy: "Lake Constance").count == 2)
        // A first summary is taken as it is.
        #expect(ChatContextStore.keepingFacts(of: nil, in: second, maxTokens: 200) == second)
        // A number written with other marks is the same number.
        #expect(ChatContextStore.factTokens(in: "The budget is 1.800 Euro.") == ChatContextStore.factTokens(in: "The budget is 1,800 Euro."))
        #expect(ChatContextStore.factTokens(in: "The user asked about pancakes.").isEmpty)
    }

    @Test func withoutRoomASentenceThatNamesNothingGoesFirst() {
        let first = "The sister is called Mara Lindqvist. The door code is 4821."
        let second = "The user asked about pancakes and about stretching after a long drive and about many other things. "
            + "The budget is 1,800 euros. The user asked how bees find their way and what a cable car is and more."
        let budget = MemoryText.tokenCost(first) + MemoryText.tokenCost("The budget is 1,800 euros.") + 4
        let kept = ChatContextStore.keepingFacts(of: first, in: second, maxTokens: budget)
        #expect(kept.contains("Mara Lindqvist") && kept.contains("4821") && kept.contains("1,800"))
        #expect(!kept.contains("pancakes") && !kept.contains("bees"))
        #expect(MemoryText.tokenCost(kept) <= budget)
    }

    @Test @MainActor func theStoreKeepsWhatTheSummaryKnewAcrossRewritings() async {
        let store = ChatContextStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-truth-context-\(UUID().uuidString)"))
        let id = UUID()
        var turns: [PromptBuilder.Turn] = []
        func add(_ count: Int) {
            for _ in 0..<count {
                turns.append(.init(role: .user, text: String(repeating: "Eine Frage zur Reise an den See. ", count: 12)))
                turns.append(.init(role: .assistant, text: String(repeating: "Eine Antwort zur Reise an den See. ", count: 12)))
            }
        }
        add(12)
        let first = await store.prepare(conversationId: id, turns: turns, windowTokens: 2048, language: .english, tier: .compact) { _ in
            "- The sister is called Mara Lindqvist\n- The door code is 4821"
        }
        #expect(first.didSummarize)
        add(12)
        // The second time the model forgets both.
        let second = await store.prepare(conversationId: id, turns: turns, windowTokens: 2048, language: .english, tier: .compact) { prompt in
            #expect(prompt.contains("Mara Lindqvist"))
            return "- The user asked about the trip to the lake"
        }
        #expect(second.didSummarize)
        #expect(second.summary?.contains("Mara Lindqvist") == true)
        #expect(second.summary?.contains("4821") == true)
        #expect(second.summary?.contains("trip to the lake") == true)
        store.remove(id)
    }

    // MARK: - Apple Intelligence's window

    @Test func appleIntelligenceIsGivenNoMoreHistoryThanItsSessionIsSeededWith() {
        // The instructions at their longest in a 4,096-token window.
        let ceiling = MemoryText.tokenCost(AssistantPrompt.standard) + 40
            + PromptBuilder.budget(for: .standard, windowTokens: AppleIntelligenceService.contextWindowTokens).systemTotal
        let seeded = AppleIntelligenceService.seededHistoryTokens(instructionCeiling: ceiling)
        #expect(seeded >= 600 && seeded < ChatContextStore.historyTokens(windowTokens: AppleIntelligenceService.contextWindowTokens))

        // A chat whose turns fill that room exactly is seeded whole next
        // to instructions of that length: nothing is cut that the
        // summary does not stand for.
        let turn = String(repeating: "Wort ", count: 60)
        var history: [(role: String, content: String)] = []
        while (history.reduce(0) { $0 + MLXService.weightedLength(of: $1.content) } + MLXService.weightedLength(of: turn)) / 3 <= seeded {
            history.append((history.count % 2 == 0 ? "user" : "assistant", turn))
        }
        let long = String(repeating: "x", count: ceiling * 3)
        let instructions = AppleIntelligenceService.sessionInstructions(long, history: history)
        #expect(instructions.components(separatedBy: "\n" + "User: ").count - 1 + instructions.components(separatedBy: "\nAssistant: ").count - 1
            == history.count)
        // Instructions and seeded turns stay within the 2,000 tokens the
        // session may start with, half the window.
        #expect(MLXService.weightedLength(of: instructions) / 3 <= AppleIntelligenceService.seedBudgetTokens + 50)

        // The plan made with that room summarises earlier than the one
        // for a downloaded model, and keeps at least the last exchange.
        let turns = (0..<40).map { PromptBuilder.Turn(role: $0 % 2 == 0 ? .user : .assistant, text: turn) }
        let plan = ChatContextStore.plan(turns: turns, record: nil, historyTokens: seeded)
        let upTo = plan.summarizeUpTo ?? 0
        #expect(upTo > 0 && upTo <= turns.count - 2)
        let verbatim = turns[upTo...].reduce(0) { $0 + ChatContextStore.cost(of: $1, historyTokens: seeded) }
        #expect(verbatim <= seeded)
    }

    // MARK: - The list of a project's files

    @Test func aFilesLineSaysHowItBegins() {
        #expect(ProjectFileList.opening(of: "[Page 1]\n\nOffer no. 2217 from Lindqvist Stone, Bregenz\n\nCountertop in quartz.")
            == "Offer no. 2217 from Lindqvist Stone, Bregenz Countertop in quartz.")
        let long = String(repeating: "Ein langer Satz über die Küche in Bregenz. ", count: 20)
        let opening = ProjectFileList.opening(of: long)
        #expect(opening.count <= 160 && !opening.isEmpty && !opening.hasSuffix(" "))
        #expect(ProjectFileList.opening(of: "\n\n  \n").isEmpty)
        #expect(ProjectFileList.template.contains("{documents}"))
        // What ships: the list is part of the system prompt.
        #expect(PromptTemplates.standard.template(tier: .compact, language: .english).projectDocuments == ProjectFileList.template)
        // A list that does not fit a tier's room is left out whole.
        for tier in PromptBuilder.Tier.allCases {
            let budget = PromptBuilder.budget(for: tier, windowTokens: 8192)
            #expect(budget.projectDocuments >= 80)
            let project = PromptBuilder.Project(
                id: UUID(), name: "Kitchen", documentNames: (1...5).map { "File number \($0).pdf" },
                documentOpenings: (1...5).map { _ in long })
            let output = PromptBuilder.build(.init(question: "Hi", appLanguage: .english, tier: tier, windowTokens: 8192, project: project))
            #expect(output.system.contains("\"File number 5.pdf\""), "\(tier): \(output.system)")
            #expect((output.costs[.projectDocuments] ?? 0) <= budget.projectDocuments)
        }
        // Names too long for the room: as many as fit, and it is said
        // that the list was cut.
        let crowded = PromptBuilder.Project(
            id: UUID(), name: "Kitchen",
            documentNames: (1...5).map { "A very long file name about the kitchen renovation in Bregenz, part \($0) of five, final version.pdf" })
        let output = PromptBuilder.build(.init(question: "Hi", appLanguage: .english, tier: .compact, windowTokens: 8192, project: crowded))
        #expect(output.system.contains("part 1 of five"))
        #expect(!output.system.contains("part 5 of five"))
        #expect(output.cut.contains(.projectDocuments))
    }
}
