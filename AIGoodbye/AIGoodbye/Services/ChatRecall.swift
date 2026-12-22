//
//  ChatRecall.swift
//  AIGoodbye
//
//  "We talked about this before": the few exchanges from earlier chats that
//  have to do with the question, for the turn note. A model only ever saw
//  the chat it was in; this lets an answer build on what was worked out in
//  another one, with the chat's title and date so that the model (and the
//  user reading the answer) can tell where it comes from.
//
//  Plain in, plain out: a list of past messages, no SwiftData, so it runs
//  off the main actor and can be tested. Scoring is BM25 over exchanges
//  (a question and the answer to it), tokenised per script (`MemoryText`).
//  Deliberately strict about what counts as related: an unrelated old
//  exchange in the prompt is worse than none.
//
//  Never from a private chat, never from the chat being answered, and
//  never across the edge of a project unless the question names the
//  project (`scope`): a project's chat recalls from its project, a chat
//  outside any project from the chats outside any project.
//

import Foundation

nonisolated enum ChatRecall {

    /// One stored message, as the caller reads it from its store.
    struct PastMessage: Sendable, Equatable {
        var conversationId: UUID
        /// The chat's title.
        var title: String
        var date: Date
        var role: MessageRole
        /// What the user saw (`Message.content`), not the hidden prompt
        /// with document passages.
        var text: String
        /// Messages of incognito chats are ignored, whoever passes them in.
        /// Set it for a chat in a locked folder as well: what is behind a
        /// password must not surface in a chat outside it.
        var isIncognito: Bool
        /// The chat's folder (project), when it is in one.
        var folderId: UUID?

        init(conversationId: UUID, title: String, date: Date, role: MessageRole, text: String,
             isIncognito: Bool = false, folderId: UUID? = nil) {
            self.conversationId = conversationId
            self.title = title
            self.date = date
            self.role = role
            self.text = text
            self.isIncognito = isIncognito
            self.folderId = folderId
        }
    }

    /// A question and its answer from an earlier chat.
    struct Exchange: Sendable, Equatable, Identifiable {
        var conversationId: UUID
        var title: String
        /// When the question was asked.
        var date: Date
        var question: String
        var answer: String
        /// BM25 score; comparable only within one search.
        var score: Double
        var folderId: UUID?

        var id: String { conversationId.uuidString + "/" + String(date.timeIntervalSinceReferenceDate) }

        init(conversationId: UUID, title: String, date: Date, question: String, answer: String, score: Double = 0,
             folderId: UUID? = nil) {
            self.conversationId = conversationId
            self.title = title
            self.date = date
            self.question = question
            self.answer = answer
            self.score = score
            self.folderId = folderId
        }
    }

    /// How many of the newest exchanges are searched: building the index
    /// reads every one of them.
    static let maxExchanges = 3000
    /// The share of the question's weight an exchange must contain.
    static let minimumCoverage = 0.5
    /// The least number of exchanges words are weighed against.
    static let assumedExchanges = 50

    /// The exchanges in `messages`: each user message with the assistant
    /// message that follows it in the same chat. Incognito chats and
    /// unanswered questions are left out. Oldest first.
    static func exchanges(in messages: [PastMessage]) -> [Exchange] {
        var byChat: [UUID: [PastMessage]] = [:]
        for message in messages where !message.isIncognito {
            byChat[message.conversationId, default: []].append(message)
        }
        var result: [Exchange] = []
        for (_, chat) in byChat {
            let ordered = chat.sorted { $0.date < $1.date }
            var index = 0
            while index + 1 < ordered.count {
                let question = ordered[index]
                let answer = ordered[index + 1]
                if question.role == .user, answer.role == .assistant,
                   !question.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !answer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    result.append(Exchange(conversationId: question.conversationId, title: question.title,
                                           date: question.date, question: question.text, answer: answer.text,
                                           folderId: question.folderId))
                    index += 2
                } else {
                    index += 1
                }
            }
        }
        return result.sorted { $0.date != $1.date ? $0.date < $1.date : $0.conversationId.uuidString < $1.conversationId.uuidString }
    }

    /// The exchanges of the past, tokenised once. Build it off the main
    /// actor when the list of chats changes and keep it; `search` is cheap.
    struct Index: Sendable {
        let exchanges: [Exchange]
        private let lexical: LexicalIndex

        init(messages: [PastMessage]) {
            let all = ChatRecall.exchanges(in: messages)
            exchanges = Array(all.suffix(ChatRecall.maxExchanges))
            lexical = LexicalIndex(documents: exchanges.map { exchange in
                // The question counts double: what was asked says what an
                // exchange is about better than a long answer does.
                let question = MemoryText.terms(of: String(exchange.question.prefix(600)))
                return question + question + MemoryText.terms(of: String(exchange.answer.prefix(1200)))
            })
        }

        /// The exchanges that have to do with `question`, best first.
        ///
        /// An exchange qualifies when it contains at least half of the
        /// question's weight (`minimumCoverage`) in at least two of its
        /// words, or in one word that is rare in the user's chats (a name,
        /// a place). "And in German?" after a translation recalls nothing.
        /// Of two exchanges that fit equally well the more recent comes
        /// first, and no chat contributes more than two.
        ///
        /// - Parameters:
        ///   - currentConversationId: the chat being answered; its own
        ///     messages are already in front of the model.
        ///   - folderId: the folder (project) of the chat being answered.
        ///     Exchanges from the same project rank a little higher: they
        ///     are about the same work.
        ///   - onlyInFolders: when given, only exchanges from chats in
        ///     these projects are found.
        ///   - scope: where the chat being answered may recall from
        ///     (`ChatRecall.scope`): what was said in the chats of the tax
        ///     project has no business in an answer in the kitchen
        ///     project, or in a chat outside any project, unless the user
        ///     asks for it. Goes before `onlyInFolders`.
        func search(_ question: String, excluding currentConversationId: UUID?, inFolder folderId: UUID? = nil,
                    onlyInFolders allowed: Set<UUID>? = nil, scope: Scope? = nil, limit: Int = 3) -> [Exchange] {
            let terms = Array(Set(MemoryText.terms(of: question)))
            guard !terms.isEmpty, limit > 0, !exchanges.isEmpty else { return [] }
            let rareLimit = max(3, exchanges.count / 50)
            let hasRareTerm = terms.contains { term in
                guard term.count >= 4 else { return false }
                let found = lexical.documentFrequency(of: term)
                return found >= 1 && found <= rareLimit
            }
            // A question about an earlier chat has words that chat did not
            // ("what was that idea again"); they count half.
            // Weighed as among fifty exchanges at least: someone with
            // three earlier chats must be able to ask about one of them
            // (see `LexicalIndex.search`).
            func inScope(_ exchange: Exchange) -> Bool {
                if let scope { return exchange.folderId.map(scope.folders.contains) ?? scope.includesUnfiled }
                if let allowed { return exchange.folderId.map(allowed.contains) ?? false }
                return true
            }
            let hits = lexical.search(terms, absentTermWeight: 0.5, assumedSize: ChatRecall.assumedExchanges).filter { hit in
                exchanges[hit.document].conversationId != currentConversationId
                    && inScope(exchanges[hit.document])
                    && hit.coverage >= ChatRecall.minimumCoverage
                    && (hit.matchedTerms >= 2 || (hasRareTerm && terms.count <= 3))
            }
            guard let top = hits.first?.score, top > 0 else { return [] }
            // Scores within a twentieth of the best are a tie.
            let ranked = hits
                .map { hit -> (exchange: Exchange, score: Double, bucket: Int) in
                    let exchange = exchanges[hit.document]
                    let sameProject = folderId != nil && exchange.folderId == folderId
                    return (exchange, hit.score, Int((hit.score / top * 20).rounded()) + (sameProject ? 3 : 0))
                }
                .sorted { a, b in
                    if a.bucket != b.bucket { return a.bucket > b.bucket }
                    if a.exchange.date != b.exchange.date { return a.exchange.date > b.exchange.date }
                    return a.exchange.id < b.exchange.id
                }
            var perChat: [UUID: Int] = [:]
            var result: [Exchange] = []
            for entry in ranked {
                guard perChat[entry.exchange.conversationId, default: 0] < 2 else { continue }
                perChat[entry.exchange.conversationId, default: 0] += 1
                var exchange = entry.exchange
                exchange.score = entry.score
                result.append(exchange)
                if result.count == limit { break }
            }
            return result
        }
    }

    // MARK: - Projects

    /// Where a chat may recall from.
    struct Scope: Sendable, Equatable {
        /// The projects whose chats are searched.
        var folders: Set<UUID>
        /// The chats outside every project are searched too.
        var includesUnfiled: Bool
    }

    /// Where a chat may recall from: a chat in a project from that
    /// project's chats; a chat outside any project from the chats outside
    /// any project; either of them also from every project the question
    /// names ("What did we decide in the Garden project?").
    ///
    /// A chat outside any project used to recall from everywhere. Decided
    /// otherwise for 4.0: a project is where its owner keeps a piece of
    /// work together. What was said in its chats was said under its
    /// instructions, with its notes and files in front of the model, and
    /// an answer taken out of it lands in a chat that has none of them;
    /// the other direction was closed from the start. Found with the Mac
    /// build: a plain chat answered "when does the ferry leave" with the
    /// time from a project's chat, and nothing said where it came from.
    /// Naming the project is how the user asks across the edge, and the
    /// answer's source chip names the chat it came from.
    ///
    /// - Parameter folders: all projects, with their names.
    static func scope(for question: String, inFolder folderId: UUID?, folders: [(id: UUID, name: String)]) -> Scope {
        let named = namedFolders(in: question, folders: folders)
        guard let folderId else { return Scope(folders: named, includesUnfiled: true) }
        return Scope(folders: named.union([folderId]), includesUnfiled: false)
    }

    /// The projects whose name stands in `question` as written, whatever
    /// the case or the accents. A name of one or two characters names
    /// nothing: "AI" is in half of all questions.
    static func namedFolders(in question: String, folders: [(id: UUID, name: String)]) -> Set<UUID> {
        func plain(_ text: String) -> String {
            MemoryText.oneLine(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let asked = plain(question)
        var named = Set<UUID>()
        for folder in folders {
            let name = plain(folder.name)
            guard name.count >= 3 else { continue }
            var from = asked.startIndex
            while let range = asked.range(of: name, range: from..<asked.endIndex) {
                // Whole words: the project "Art" is not named by "start".
                let before = range.lowerBound == asked.startIndex ? nil : asked[asked.index(before: range.lowerBound)]
                let after = range.upperBound == asked.endIndex ? nil : asked[range.upperBound]
                if !(before.map { $0.isLetter || $0.isNumber } ?? false), !(after.map { $0.isLetter || $0.isNumber } ?? false) {
                    named.insert(folder.id)
                    break
                }
                from = range.upperBound
            }
        }
        return named
    }

    /// `question` as it is searched for: without the names of the
    /// projects it names (and folded, which the search does anyway).
    /// "When does the ferry leave, as we said in Garten Lindau?" names
    /// where to look, and the two words of the name are in no exchange
    /// about a ferry: counted as words that are missing, they kept the
    /// exchange from being found at all.
    static func query(for question: String, folders: [(id: UUID, name: String)]) -> String {
        func plain(_ text: String) -> String {
            MemoryText.oneLine(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let named = namedFolders(in: question, folders: folders)
        guard !named.isEmpty else { return question }
        var asked = plain(question)
        for folder in folders where named.contains(folder.id) {
            let name = plain(folder.name)
            guard name.count >= 3 else { continue }
            asked = asked.replacingOccurrences(of: name, with: " ")
        }
        return asked
    }

    /// One call for callers that do not keep an index.
    static func recall(
        for question: String,
        from messages: [PastMessage],
        excluding currentConversationId: UUID?,
        inFolder folderId: UUID? = nil,
        onlyInFolders allowed: Set<UUID>? = nil,
        scope: Scope? = nil,
        limit: Int = 3
    ) -> [Exchange] {
        Index(messages: messages).search(
            question, excluding: currentConversationId, inFolder: folderId, onlyInFolders: allowed, scope: scope, limit: limit)
    }

    // MARK: - For the prompt

    /// The exchanges written out for the turn note with title and date, as
    /// many as fit `tokens`, in the order given.
    ///
    /// Each gets an equal share of the room: the question in up to a third
    /// of it, the answer in the rest, both cut at the end of a sentence
    /// where one is near. An exchange whose share would be too small to
    /// say anything is left out rather than shown as a stump.
    static func block(
        for exchanges: [Exchange],
        template: PromptTemplate,
        language: AppLanguage,
        tokens: Int,
        timeZone: TimeZone = .current
    ) -> (text: String, used: [Exchange], tokens: Int) {
        guard !exchanges.isEmpty, tokens > 0, !template.recallLine.isEmpty, !template.recall.isEmpty else { return ("", [], 0) }
        let frame = MemoryText.tokenCost(PromptTemplate.fill(template.recall, ["exchanges": ""]))
        var count = exchanges.count
        // Fewer exchanges with enough room each, rather than all of them
        // with none.
        while count > 1, (tokens - frame) / count < minimumEntryTokens { count -= 1 }
        let share = (tokens - frame) / count
        guard share >= minimumEntryTokens else { return ("", [], 0) }

        var lines: [String] = []
        var used: [Exchange] = []
        for exchange in exchanges.prefix(count) {
            let title = MemoryText.clip(MemoryText.oneLine(exchange.title), toTokens: 12).text
            let date = dateText(exchange.date, language: language, timeZone: timeZone)
            let empty = PromptTemplate.fill(template.recallLine, ["title": title, "date": date, "question": "", "answer": ""])
            let room = share - MemoryText.tokenCost(empty)
            guard room >= 16 else { continue }
            let question = MemoryText.clip(plain(exchange.question), toTokens: max(8, room / 3)).text
            let answer = MemoryText.clip(plain(exchange.answer), toTokens: max(8, room - MemoryText.tokenCost(question))).text
            guard !question.isEmpty, !answer.isEmpty else { continue }
            lines.append(PromptTemplate.fill(template.recallLine, ["title": title, "date": date, "question": question, "answer": answer]))
            used.append(exchange)
        }
        guard !lines.isEmpty else { return ("", [], 0) }
        let text = PromptTemplate.fill(template.recall, ["exchanges": lines.joined(separator: template.recallSeparator)])
        return (text, used, MemoryText.tokenCost(text))
    }

    static let minimumEntryTokens = 40

    /// A message as one line of plain text: answers are Markdown, and
    /// headings and bold marks only cost room in a note.
    static func plain(_ text: String) -> String {
        MemoryText.oneLine(
            text.replacingOccurrences(of: #"```[\s\S]*?(?:```|$)"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"(?m)^\s*(?:#{1,6}|[-*+>]|\d+[.)])\s+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\*\*|__|`"#, with: "", options: .regularExpression)
        )
    }

    /// "12 Mar 2026" the way `language` writes it.
    static func dateText(_ date: Date, language: AppLanguage, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = timeZone
        if language != .automatic { style.locale = Locale(identifier: language.rawValue) }
        return date.formatted(style)
    }
}
