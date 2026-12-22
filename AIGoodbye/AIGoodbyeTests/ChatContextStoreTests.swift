//
//  ChatContextStoreTests.swift
//  AIGoodbyeTests
//
//  The rolling summary of a long conversation: when one is made, what it
//  covers, that it is kept per conversation and dropped when the
//  conversation changes underneath it or is deleted. The model is a
//  closure here.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct ChatContextStoreTests {

    static let window = 4096
    static var room: Int { ChatContextStore.historyTokens(windowTokens: window) }

    /// `count` exchanges, each message of about `tokens` tokens.
    static func turns(_ count: Int, from start: Int = 0, tokens: Int = 120) -> [PromptBuilder.Turn] {
        (start..<start + count).flatMap { number -> [PromptBuilder.Turn] in
            let filler = String(repeating: "x", count: max(0, tokens * 3 - 24))
            return [
                .init(role: .user, text: "Question \(number) about Lindau \(filler)"),
                .init(role: .assistant, text: "Answer \(number) about Lindau \(filler)"),
            ]
        }
    }

    /// A model that answers with a fixed summary and notes what it was asked.
    final class Model {
        var prompts: [String] = []
        var answer: String? = "The user is planning a week in Lindau and wants quiet places to eat."
        func summarize(_ prompt: String) async -> String? {
            prompts.append(prompt)
            return answer
        }
    }

    func prepare(_ store: ChatContextStore, _ id: UUID, _ turns: [PromptBuilder.Turn], _ model: Model,
                 language: AppLanguage = .english, persist: Bool = true) async -> ChatContextStore.State {
        await store.prepare(conversationId: id, turns: turns, windowTokens: Self.window, language: language,
                            tier: .standard, persist: persist, summarize: model.summarize)
    }

    // MARK: - Deciding

    @Test func aConversationThatFitsIsLeftAlone() {
        let turns = Self.turns(4)
        let plan = ChatContextStore.plan(turns: turns, record: nil, historyTokens: Self.room)
        #expect(plan == .init(covered: 0, summarizeUpTo: nil))
        #expect(ChatContextStore.plan(turns: [], record: nil, historyTokens: Self.room).summarizeUpTo == nil)
    }

    @Test func aConversationThatOutgrewItsRoomIsSummarisedDownToHalf() throws {
        let turns = Self.turns(12)
        let cost = turns.reduce(0) { $0 + ChatContextStore.cost(of: $1, historyTokens: Self.room) }
        #expect(cost > Self.room)
        let plan = ChatContextStore.plan(turns: turns, record: nil, historyTokens: Self.room)
        let cut = try #require(plan.summarizeUpTo)
        #expect(cut > 0 && cut < turns.count)
        // What stays word for word starts with a question and fits half the room.
        #expect(turns[cut].role == .user)
        let kept = turns[cut...].reduce(0) { $0 + ChatContextStore.cost(of: $1, historyTokens: Self.room) }
        #expect(kept <= Self.room / 2)
        #expect(kept > Self.room / 4)
    }

    @Test func theLastExchangeAlwaysStaysHoweverLongItIs() throws {
        var turns = Self.turns(3)
        turns.append(.init(role: .user, text: String(repeating: "A pasted contract clause. ", count: 600)))
        turns.append(.init(role: .assistant, text: String(repeating: "A long explanation. ", count: 600)))
        let plan = ChatContextStore.plan(turns: turns, record: nil, historyTokens: Self.room)
        #expect(try #require(plan.summarizeUpTo) == turns.count - 2)
    }

    @Test func oneMessageCostsNoMoreThanTheHistoryWouldKeepOfIt() {
        let huge = PromptBuilder.Turn(role: .user, text: String(repeating: "word ", count: 20_000))
        let cap = max(4000, Self.room * 3 * 2 / 3) / 3
        #expect(ChatContextStore.cost(of: huge, historyTokens: Self.room) == cap)
        #expect(ChatContextStore.cost(of: .init(role: .user, text: ""), historyTokens: Self.room) == 1)
    }

    // MARK: - Summarising

    @Test func theSummaryIsWrittenOnceKeptAndReused() async throws {
        let directory = MemoryTestSupport.directory()
        let store = ChatContextStore(directory: directory)
        let id = UUID()
        let model = Model()
        let turns = Self.turns(12)

        let first = await prepare(store, id, turns, model)
        #expect(first.didSummarize)
        #expect(!first.isPending)
        #expect(first.summary == model.answer)
        #expect(first.coveredCount == first.verbatimFrom)
        #expect(first.coveredCount == ChatContextStore.plan(turns: turns, record: nil, historyTokens: Self.room).summarizeUpTo)
        #expect(model.prompts.count == 1)
        // The prompt holds the turns being summarised, and not the ones kept.
        #expect(model.prompts[0].contains("Question 0 about Lindau"))
        #expect(model.prompts[0].contains("User: "))
        #expect(model.prompts[0].contains("Assistant: Answer 0"))
        #expect(!model.prompts[0].contains("Question 11 about Lindau"))
        #expect(model.prompts[0].contains("Write in the language the user writes in.") == false)
        #expect(model.prompts[0].contains("Write in English."))

        // The same conversation again: nothing to do, same summary.
        let again = await prepare(store, id, turns, model)
        #expect(!again.didSummarize && !again.isPending)
        #expect(again.summary == first.summary && again.coveredCount == first.coveredCount)
        #expect(model.prompts.count == 1)

        // A few more turns still fit beside the summary: no model call.
        let more = turns + Self.turns(2, from: 50)
        let grown = await prepare(store, id, more, model)
        #expect(!grown.didSummarize)
        #expect(model.prompts.count == 1)

        // It is on disk, per conversation, and a new launch reads it.
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(id.uuidString + ".json").path))
        let relaunched = ChatContextStore(directory: directory)
        let state = relaunched.state(for: id, turns: more, windowTokens: Self.window)
        #expect(state.summary == first.summary)
        #expect(state.coveredCount == first.coveredCount)
        #expect(relaunched.record(for: UUID()) == nil)
    }

    @Test func aGrownConversationIsSummarisedAgainOnTopOfTheOldSummary() async throws {
        let store = ChatContextStore(directory: MemoryTestSupport.directory())
        let id = UUID()
        let model = Model()
        var turns = Self.turns(12)
        let first = await prepare(store, id, turns, model)

        turns += Self.turns(12, from: 100)
        model.answer = "The user planned a week in Lindau, booked a room near the harbour and now asks about day trips."
        let second = await prepare(store, id, turns, model)
        #expect(second.didSummarize)
        #expect(second.coveredCount > first.coveredCount)
        #expect(second.summary == model.answer)
        #expect(model.prompts.count == 2)
        // The second prompt starts from the first summary and adds only
        // the turns that are new to it.
        #expect(model.prompts[1].contains("planning a week in Lindau and wants quiet places to eat"))
        #expect(!model.prompts[1].contains("Question 0 about Lindau"))
    }

    @Test func aModelThatGivesNothingLeavesEverythingAsItWas() async {
        let directory = MemoryTestSupport.directory()
        let store = ChatContextStore(directory: directory)
        let id = UUID()
        let model = Model()
        model.answer = nil
        let turns = Self.turns(12)

        let failed = await prepare(store, id, turns, model)
        #expect(!failed.didSummarize)
        #expect(failed.isPending)
        #expect(failed.summary == nil)
        #expect(failed.verbatimFrom == 0)
        #expect(store.record(for: id) == nil)

        for useless in ["", "   ", "<think>still thinking", "ok"] {
            model.answer = useless
            #expect(!(await prepare(store, id, turns, model)).didSummarize, "\(useless)")
        }
        // Tried again with the next message, and then it works.
        model.answer = "The user is planning a week in Lindau."
        let retried = await prepare(store, id, turns, model)
        #expect(retried.didSummarize)
        #expect(model.prompts.count == 6)
    }

    @Test func anEditedConversationDropsItsSummary() async throws {
        let directory = MemoryTestSupport.directory()
        let store = ChatContextStore(directory: directory)
        let id = UUID()
        let model = Model()
        var turns = Self.turns(12)
        let first = await prepare(store, id, turns, model)
        #expect(first.coveredCount > 0)

        // The last covered message is regenerated: another id at its place.
        turns[first.coveredCount - 1] = .init(role: turns[first.coveredCount - 1].role, text: "A different answer")
        #expect(store.state(for: id, turns: turns, windowTokens: Self.window).summary == nil)
        let second = await prepare(store, id, turns, model)
        #expect(second.didSummarize)
        #expect(model.prompts.count == 2)
        // Made from scratch, not on top of the summary of what is gone.
        #expect(!model.prompts[1].contains("wants quiet places to eat"))

        // Cleared down to two messages: nothing to summarise, nothing kept.
        let short = Array(turns.suffix(2))
        let cleared = await prepare(store, id, short, model)
        #expect(cleared.summary == nil && cleared.coveredCount == 0 && !cleared.isPending)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(id.uuidString + ".json").path))
    }

    @Test func aDeletedChatLeavesNoSummaryBehind() async {
        let directory = MemoryTestSupport.directory()
        let store = ChatContextStore(directory: directory)
        let kept = UUID(), gone = UUID(), swept = UUID()
        let model = Model()
        for id in [kept, gone, swept] { _ = await prepare(store, id, Self.turns(12), model) }
        func exists(_ id: UUID) -> Bool {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent(id.uuidString + ".json").path)
        }
        #expect(exists(kept) && exists(gone) && exists(swept))

        store.remove(gone)
        #expect(!exists(gone))
        #expect(store.record(for: gone) == nil)

        store.removeAll(notIn: [kept])
        #expect(exists(kept) && !exists(swept))
        #expect(store.record(for: kept) != nil)

        store.removeAll()
        #expect(!exists(kept))
        #expect(store.record(for: kept) == nil)
    }

    @Test func aChatDeletedWhileItsSummaryIsWrittenStaysDeleted() async {
        let directory = MemoryTestSupport.directory()
        let store = ChatContextStore(directory: directory)
        let id = UUID()
        let state = await store.prepare(conversationId: id, turns: Self.turns(12), windowTokens: Self.window,
                                        language: .english, tier: .standard) { _ in
            store.remove(id)
            return "A summary of a chat that no longer exists."
        }
        #expect(!state.didSummarize)
        #expect(store.record(for: id) == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(id.uuidString + ".json").path))
    }

    @Test func aChatThatMustLeaveNoTraceIsNotWrittenToDisk() async {
        let directory = MemoryTestSupport.directory()
        let store = ChatContextStore(directory: directory)
        let id = UUID()
        let model = Model()
        let state = await prepare(store, id, Self.turns(12), model, persist: false)
        #expect(state.didSummarize)
        #expect(store.record(for: id)?.summary == model.answer)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.isEmpty == true)
        #expect(ChatContextStore(directory: directory).record(for: id) == nil)
        store.remove(id)
        #expect(store.record(for: id) == nil)
    }

    @Test func theSummaryIsAskedForInTheAppsLanguageAndSizedToTheWindow() async {
        let store = ChatContextStore(directory: MemoryTestSupport.directory())
        let model = Model()
        _ = await prepare(store, UUID(), Self.turns(12), model, language: .german)
        #expect(model.prompts[0].contains("Write in German."))
        #expect(model.prompts[0].contains("At most \(ChatContextStore.summaryWords(windowTokens: Self.window)) words"))
        _ = await prepare(store, UUID(), Self.turns(12), model, language: .automatic)
        #expect(model.prompts[1].contains("Write in the language the user writes in."))
        #expect(ChatContextStore.summaryWords(windowTokens: 2048) == 60)
        #expect(ChatContextStore.summaryWords(windowTokens: 32_768) == 220)
        // Every turn is in the prompt, each cut to its share.
        #expect(MemoryText.tokenCost(model.prompts[0]) < Self.window / 2)
        #expect(model.prompts[0].contains("Question 5 about Lindau"))
    }

    @Test func theModelsAnswerIsTidiedIntoASummary() {
        let raw = "<think>Let me see.</think>\n**Summary:** The user plans a week in Lindau.\n\n- wants quiet places"
        #expect(ChatContextStore.cleaned(raw, maxTokens: 100) == "The user plans a week in Lindau. wants quiet places")
        #expect(ChatContextStore.cleaned("Zusammenfassung: Der Nutzer plant eine Woche in Lindau.", maxTokens: 100)
            == "Der Nutzer plant eine Woche in Lindau.")
        #expect(ChatContextStore.cleaned(nil, maxTokens: 100) == nil)
        #expect(ChatContextStore.cleaned("ok", maxTokens: 100) == nil)
        #expect(ChatContextStore.cleaned("用户计划去林道。", maxTokens: 100) == "用户计划去林道。")
        let long = String(repeating: "The user plans a week in Lindau. ", count: 50)
        let cut = ChatContextStore.cleaned(long, maxTokens: 40)
        #expect(cut != nil && MemoryText.tokenCost(cut!) <= 40)
        #expect(cut?.hasSuffix(".") == true)
    }

    // MARK: - Meter

    @Test func theMeterAddsUpWhatTheWindowHolds() {
        let turns = Self.turns(2)
        let history = turns.reduce(0) { $0 + ChatContextStore.cost(of: $1, historyTokens: Self.room) }
        let meter = ChatContextStore.meter(systemTokens: 200, summary: "A summary of earlier turns.", turns: turns,
                                           draft: "What about tomorrow?", windowTokens: Self.window)
        #expect(meter.available == Self.window)
        #expect(meter.used == 200 + MemoryText.tokenCost("A summary of earlier turns.") + history + MemoryText.tokenCost("What about tomorrow?"))
        #expect(meter.remaining == Self.window - meter.used)
        #expect(abs(meter.fraction - Double(meter.used) / Double(Self.window)) < 0.0001)

        let full = ChatContextStore.meter(systemTokens: 5000, summary: nil, turns: [], windowTokens: Self.window)
        #expect(full.used == Self.window && full.fraction == 1 && full.remaining == 0)
        let empty = ChatContextStore.meter(systemTokens: 0, summary: nil, turns: [], windowTokens: Self.window)
        #expect(empty.used == 0 && empty.fraction == 0)
    }
}
