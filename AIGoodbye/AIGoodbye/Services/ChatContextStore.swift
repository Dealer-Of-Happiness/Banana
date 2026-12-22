//
//  ChatContextStore.swift
//  AIGoodbye
//
//  What a long conversation keeps of its beginning. A model's window holds
//  only the newest turns (`MLXService.trimHistory`); what fell out of it was
//  simply gone, and in a long chat the model no longer knew what the user
//  had said they wanted at the start. Here the turns that no longer fit are
//  summarised by the model itself, and the summary travels with the next
//  messages (`PromptBuilder.Input.summary`).
//
//  One small file per conversation, named by its id, next to the memory
//  file and not in SwiftData: a summary can always be made again, so it
//  does not need to be part of the store that holds the chats themselves.
//
//  Summarising costs a model call, so it does not happen every turn. When
//  the turns not yet covered outgrow the room for history, everything but
//  the newest half of that room is summarised in one go; the next call is
//  due only when the conversation has grown by that half again.
//

import Foundation

/// Used and available room in a model's window, for a meter in the chat.
nonisolated struct ContextMeter: Sendable, Equatable {
    let used: Int
    let available: Int

    var remaining: Int { max(0, available - used) }
    /// 0 to 1.
    var fraction: Double {
        available > 0 ? min(1, Double(used) / Double(available)) : 1
    }
}

@MainActor
final class ChatContextStore {
    static let shared = ChatContextStore()

    /// What is kept for one conversation.
    nonisolated struct Record: Codable, Sendable, Equatable {
        var conversationId: UUID
        var summary: String
        /// How many of the conversation's messages, from the first, the
        /// summary stands for.
        var coveredCount: Int
        /// The last of them. When the message at that position is another
        /// one (a turn was regenerated or deleted), the summary describes a
        /// conversation that no longer exists and is dropped.
        var lastCoveredId: UUID
        var updatedAt: Date
    }

    /// What the chat needs for the next message.
    nonisolated struct State: Sendable, Equatable {
        /// For `PromptBuilder.Input.summary`; nil while nothing is summarised.
        var summary: String?
        /// Messages the summary stands for: "earlier messages summarized".
        var coveredCount: Int
        /// Index of the first message to hand to `startSession` as history;
        /// the ones before it are in the summary.
        var verbatimFrom: Int
        /// A summary was written by this call. The session must be
        /// rebuilt: its history changed.
        var didSummarize: Bool
        /// Older turns are due for a summary that could not be made (the
        /// model was busy or gave nothing). Nothing is lost: they are
        /// tried again with the next message.
        var isPending: Bool
    }

    /// What `plan` decides.
    nonisolated struct Plan: Sendable, Equatable {
        /// Messages covered by a summary that still matches the conversation.
        var covered: Int
        /// When a summary is due: the new number of covered messages.
        var summarizeUpTo: Int?
    }

    private let directory: URL
    private var cache: [UUID: Record] = [:]
    /// Summaries of chats that must leave no trace on disk.
    private var unsaved: [UUID: Record] = [:]
    private var inFlight: Set<UUID> = []
    /// Counts removals per conversation, so that a summary which was being
    /// written while its chat was deleted is not saved after all.
    private var removals: [UUID: Int] = [:]

    /// - Parameter directory: where the files live. Nil is the app's own
    ///   folder; tests pass a temporary one.
    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.directory = base.appendingPathComponent("AiGoodbyeMemory", isDirectory: true)
                .appendingPathComponent("ChatContext", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    // MARK: - Budgets

    /// Tokens of history kept word for word: what `MLXService.startSession`
    /// leaves after `trimHistory` (half the window, less its reserve).
    nonisolated static func historyTokens(windowTokens: Int) -> Int {
        max(600, windowTokens / 2 - 600)
    }

    /// How long a summary may be, in words: 60 in the smallest window, 220
    /// in the largest.
    nonisolated static func summaryWords(windowTokens: Int) -> Int {
        min(220, max(60, windowTokens / 45))
    }

    /// What a message costs in the history, with the same cap per message
    /// as `trimHistory`.
    nonisolated static func cost(of turn: PromptBuilder.Turn, historyTokens: Int) -> Int {
        let cap = max(4000, historyTokens * 3 * 2 / 3)
        return max(1, min(MLXService.weightedLength(of: turn.text), cap) / 3)
    }

    // MARK: - Deciding

    /// Whether a summary is due, and of what. Pure.
    ///
    /// - Parameters:
    ///   - turns: the whole conversation so far, oldest first, without the
    ///     message about to be sent.
    ///   - record: what is stored for it.
    nonisolated static func plan(turns: [PromptBuilder.Turn], record: Record?, historyTokens: Int) -> Plan {
        var covered = 0
        if let record, record.coveredCount >= 1, record.coveredCount <= turns.count,
           turns[record.coveredCount - 1].id == record.lastCoveredId {
            covered = record.coveredCount
        }
        let costs = turns.map { cost(of: $0, historyTokens: historyTokens) }
        let tail = costs[covered...].reduce(0, +)
        guard tail > historyTokens else { return Plan(covered: covered, summarizeUpTo: nil) }

        // Keep the newest messages that fit half the room; always the last
        // exchange, however long it is.
        var kept = 0
        var first = turns.count
        while first > covered {
            let next = costs[first - 1]
            if kept + next > historyTokens / 2, turns.count - first >= 2 { break }
            kept += next
            first -= 1
        }
        // What stays word for word begins with a question, not with the
        // answer to one that is now only in the summary.
        while first < turns.count - 1, turns[first].role != .user { first += 1 }
        return Plan(covered: covered, summarizeUpTo: first > covered ? first : nil)
    }

    // MARK: - Reading

    func record(for conversationId: UUID) -> Record? {
        if let record = unsaved[conversationId] ?? cache[conversationId] { return record }
        guard let data = try? Data(contentsOf: fileURL(for: conversationId)),
              let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
        cache[conversationId] = record
        return record
    }

    /// The state as it is, without summarising anything: for opening a
    /// chat, where the model may not even be loaded yet.
    ///
    /// - Parameter historyTokens: see `prepare`.
    func state(for conversationId: UUID, turns: [PromptBuilder.Turn], windowTokens: Int, historyTokens: Int? = nil) -> State {
        let record = record(for: conversationId)
        let plan = Self.plan(turns: turns, record: record,
                             historyTokens: historyTokens ?? Self.historyTokens(windowTokens: windowTokens))
        return State(summary: plan.covered > 0 ? record?.summary : nil, coveredCount: plan.covered,
                     verbatimFrom: plan.covered, didSummarize: false, isPending: plan.summarizeUpTo != nil)
    }

    // MARK: - Summarising

    /// Bring the conversation's summary up to date before a message is
    /// sent, when that is due, and say what the chat should send.
    ///
    /// - Parameters:
    ///   - turns: the whole conversation so far, oldest first, without the
    ///     message about to be sent. Ids must be the messages' own.
    ///   - windowTokens: `MLXService.effectiveContextWindow`.
    ///   - language: the app language; the summary is asked for in it (or,
    ///     with Automatic, in the conversation's).
    ///   - historyTokens: the tokens of history the backend really keeps
    ///     word for word, when that is not what `historyTokens(windowTokens:)`
    ///     says. Apple Intelligence seeds a session with far less than
    ///     half its window (`AppleIntelligenceService.seededHistoryTokens`);
    ///     sized to the half, the turns between the summary and what was
    ///     seeded were in neither, and the model had never heard of them.
    ///   - persist: false for a chat that must leave nothing on disk; its
    ///     summary then lives until `remove` or the end of the process.
    ///   - summarize: the model. Gets the complete prompt and returns the
    ///     summary, or nil when it could not answer. Called at most once.
    func prepare(
        conversationId: UUID,
        turns: [PromptBuilder.Turn],
        windowTokens: Int,
        language: AppLanguage,
        tier: PromptBuilder.Tier,
        historyTokens: Int? = nil,
        persist: Bool = true,
        templates: PromptTemplates = .standard,
        now: Date = Date(),
        summarize: (String) async -> String?
    ) async -> State {
        let stored = record(for: conversationId)
        let historyTokens = historyTokens ?? Self.historyTokens(windowTokens: windowTokens)
        let plan = Self.plan(turns: turns, record: stored, historyTokens: historyTokens)
        if stored != nil, plan.covered == 0 {
            // The conversation was edited underneath the summary.
            remove(conversationId)
        }
        let current = plan.covered > 0 ? stored : nil
        var state = State(summary: current?.summary, coveredCount: plan.covered, verbatimFrom: plan.covered,
                          didSummarize: false, isPending: false)
        guard let upTo = plan.summarizeUpTo else { return state }
        state.isPending = true
        // One call per conversation at a time: a second message sent while
        // the first summary is still being written must not start another.
        guard !inFlight.contains(conversationId) else { return state }
        inFlight.insert(conversationId)
        defer { inFlight.remove(conversationId) }
        let removalsBefore = removals[conversationId, default: 0]

        let words = Self.summaryWords(windowTokens: windowTokens)
        let prompt = PromptBuilder.summaryPrompt(
            previous: current?.summary, turns: Array(turns[plan.covered..<upTo]), language: language, tier: tier,
            maxWords: words, transcriptTokens: max(300, windowTokens / 3), templates: templates)
        guard let fresh = Self.cleaned(await summarize(prompt), maxTokens: words * 2) else { return state }
        guard removals[conversationId, default: 0] == removalsBefore else { return state }
        // What the summary before knew and this one dropped stays: a
        // small model rewriting its own notes loses a name every time.
        let summary = Self.keepingFacts(of: current?.summary, in: fresh, maxTokens: words * 2)

        let record = Record(conversationId: conversationId, summary: summary, coveredCount: upTo,
                            lastCoveredId: turns[upTo - 1].id, updatedAt: now)
        if persist {
            cache[conversationId] = record
            save(record)
        } else {
            unsaved[conversationId] = record
        }
        return State(summary: summary, coveredCount: upTo, verbatimFrom: upTo, didSummarize: true, isPending: false)
    }

    /// The model's answer as a summary: without a reasoning block, a
    /// "Summary:" label or Markdown, in one paragraph, within `maxTokens`.
    /// Nil when what is left says nothing.
    nonisolated static func cleaned(_ answer: String?, maxTokens: Int) -> String? {
        guard var text = answer else { return nil }
        if let close = text.range(of: "</think>", options: .backwards) { text = String(text[close.upperBound...]) }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<think>") { return nil }
        text = ChatRecall.plain(text)
        text = text.replacingOccurrences(
            of: #"^(?:summary|zusammenfassung|résumé|resumen|riassunto|resumo|резюме|підсумок|περίληψη|要約|요약|摘要|总结|總結)\s*[:：]\s*"#,
            with: "", options: [.regularExpression, .caseInsensitive])
        // Said once: asked for the summary of a long chat, the smallest
        // model wrote "User's wife and two kids are present." ten times
        // over, until its tokens ran out, and those were the notes.
        text = withoutRepeats(sentences(of: text)).filter(isNote).joined(separator: " ")
        let clipped = MemoryText.clip(text, toTokens: maxTokens).text
        return clipped.count >= 12 || (clipped.count >= 6 && clipped.unicodeScalars.contains { $0.value >= 0x2E80 }) ? clipped : nil
    }

    // MARK: - Keeping what a summary knew

    /// `fresh`, the summary the model has just written, with the sentences
    /// of `previous` in front of it whose names or numbers it no longer
    /// has, within `maxTokens`.
    ///
    /// The model is given the summary so far and asked to keep what still
    /// matters. Measured on a chat of 43 turns in a 4,096-token window
    /// (`evals/RESULTS.md`, "Long chats"): by the second rewriting the
    /// smallest model had dropped the name the user gave in turn 3, and
    /// asked for it in turn 40 it said it did not know. A name or a
    /// number, once in the summary, is now only lost for lack of room,
    /// and then a sentence without either goes first.
    nonisolated static func keepingFacts(of previous: String?, in fresh: String, maxTokens: Int) -> String {
        var new = withoutRepeats(sentences(of: fresh)).filter(isNote)
        guard let previous, !previous.isEmpty else { return new.joined(separator: " ") }
        // "Nothing new was stated" is an answer, not a note.
        new.removeAll { $0.range(of: #"^(none|no new|nothing (new|was))\b"#, options: [.regularExpression, .caseInsensitive]) != nil }
        let known = Set(new.flatMap(factTokens(in:)))
        let kept = withoutRepeats(sentences(of: previous)).filter(isNote).filter { sentence in
            let facts = factTokens(in: sentence)
            return !facts.isEmpty && !facts.isSubset(of: known)
        }
        var all = withoutRepeats(kept + new)
        func cost() -> Int { MemoryText.tokenCost(all.joined(separator: " ")) }
        // Too long: the newest sentence that names nothing goes first,
        // then one from the middle. What was said at the start of the
        // chat is what a summary is for, and what was said last is what
        // has just left the window.
        while all.count > 1, cost() > maxTokens {
            if let plain = all.lastIndex(where: { factTokens(in: $0).isEmpty }) {
                all.remove(at: plain)
            } else {
                all.remove(at: all.count / 2)
            }
        }
        return MemoryText.clip(all.joined(separator: " "), toTokens: maxTokens).text
    }

    /// Whether a sentence of a model's summary is a note about the user:
    /// not a question the user asked, and not what the assistant did.
    /// The request says to leave both out; the 2B wrote them all the
    /// same ("Assistant: Declined code access and external info
    /// requests.", "User: How do I keep sandwiches fresh on a day
    /// trip?"), and five rewritings later they had pushed the sister's
    /// name out of the summary.
    nonisolated static func isNote(_ sentence: String) -> Bool {
        let text = sentence.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("?") || text.hasSuffix("？") { return false }
        return text.range(of: #"^(assistant|assistent|asistente|assistente|ассистент|асистент|βοηθός|アシスタント|어시스턴트|助手)\s*[:：]"#,
                          options: [.regularExpression, .caseInsensitive]) == nil
    }

    /// A summary's sentences, as `PromptBuilder.summaryParagraph` wrote them.
    nonisolated static func sentences(of text: String) -> [String] {
        text.replacingOccurrences(of: #"(?<=[.!?。！？])\s+"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=[。！？])"#, with: "\n", options: .regularExpression)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// `sentences` without the ones said before, whatever their case or
    /// their last mark.
    nonisolated static func withoutRepeats(_ sentences: [String]) -> [String] {
        var seen = Set<String>()
        return sentences.filter { sentence in
            let plain = sentence.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!?。！？ "))
            return !plain.isEmpty && seen.insert(plain).inserted
        }
    }

    /// The names and numbers of a sentence: its digits (without the marks
    /// between them) and its capitalised words after the first. In a
    /// script without capitals every sentence of a summary counts as one.
    nonisolated static func factTokens(in sentence: String) -> Set<String> {
        var tokens = Set<String>()
        let words = sentence.split(whereSeparator: { $0.isWhitespace })
        if sentence.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) {
            tokens.insert(sentence)
            return tokens
        }
        // A capital at the start of the sentence, or after a label
        // ("Plan: Suggest a boat name"), says nothing about the word.
        var positional = true
        for word in words {
            let core = word.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            if !positional, core.count >= 3, let first = core.first, first.isUppercase { tokens.insert(core.lowercased()) }
            positional = word.hasSuffix(":") || word.hasSuffix("：")
        }
        if let numbers = try? NSRegularExpression(pattern: #"\d[\d.,:]*\d|\d"#) {
            let ns = sentence as NSString
            for match in numbers.matches(in: sentence, range: NSRange(location: 0, length: ns.length)) {
                tokens.insert(ns.substring(with: match.range).filter(\.isNumber))
            }
        }
        return tokens
    }

    // MARK: - Deleting

    /// Forget a conversation's summary: when the chat is deleted or cleared.
    func remove(_ conversationId: UUID) {
        removals[conversationId, default: 0] += 1
        cache[conversationId] = nil
        unsaved[conversationId] = nil
        try? FileManager.default.removeItem(at: fileURL(for: conversationId))
    }

    /// Delete the summaries of conversations that no longer exist. Called
    /// at launch, like the sweep of orphaned documents.
    func removeAll(notIn existing: Set<UUID>) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasSuffix(".json") {
            guard let id = UUID(uuidString: String(name.dropLast(5))), !existing.contains(id) else { continue }
            remove(id)
        }
    }

    func removeAll() {
        for id in Set(cache.keys).union(unsaved.keys) { removals[id, default: 0] += 1 }
        cache.removeAll()
        unsaved.removeAll()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasSuffix(".json") {
            if let id = UUID(uuidString: String(name.dropLast(5))) { removals[id, default: 0] += 1 }
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    // MARK: - Meter

    /// How full the window is: the system prompt, the summary, the turns
    /// kept word for word and what the user is typing.
    ///
    /// - Parameter turns: the messages from `State.verbatimFrom` on.
    nonisolated static func meter(
        systemTokens: Int,
        summary: String?,
        turns: [PromptBuilder.Turn],
        draft: String = "",
        windowTokens: Int
    ) -> ContextMeter {
        let historyTokens = historyTokens(windowTokens: windowTokens)
        let history = turns.reduce(0) { $0 + cost(of: $1, historyTokens: historyTokens) }
        let used = systemTokens + MemoryText.tokenCost(summary ?? "") + history + MemoryText.tokenCost(draft)
        return ContextMeter(used: min(used, windowTokens), available: windowTokens)
    }

    // MARK: - Files

    private func fileURL(for conversationId: UUID) -> URL {
        directory.appendingPathComponent(conversationId.uuidString + ".json")
    }

    private func save(_ record: Record) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        let url = fileURL(for: record.conversationId)
        try? data.write(to: url, options: .atomic)
        // As for the memory file: readable by a launch in the background
        // after the first unlock.
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
    }
}
