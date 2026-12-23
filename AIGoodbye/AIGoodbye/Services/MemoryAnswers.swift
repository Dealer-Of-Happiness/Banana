//
//  MemoryAnswers.swift
//  AIGoodbye
//
//  What the app says in the chat about its memory: that something was
//  saved, replaced or forgotten, and what it remembers. These answers come
//  from the app, not from a model: asked "what do you remember about me?",
//  a model lists what it imagines, and told "remember that ...", it says
//  "I will" and has nowhere to put it. The app knows what is stored.
//
//  The sentences are in `MemoryAnswersPhrases.swift`, in every app language.
//

import Foundation

nonisolated enum MemoryAnswers {

    /// The answer to "Remember that ...".
    ///
    /// - Parameter projectName: the project the fact was saved for, when
    ///   it was saved for one.
    static func saved(_ outcome: MemorySaveOutcome, projectName: String? = nil, language: AppLanguage) -> String {
        let phrases = Phrases.for(language)
        switch outcome {
        case .added(let fact):
            let line: String
            if let projectName, fact.projectId != nil {
                line = fill(phrases.savedToProject, ["fact": fact.text, "project": projectName])
            } else {
                line = fill(phrases.saved, ["fact": fact.text])
            }
            return line + "\n\n" + phrases.whereToFind
        case .replaced(let previous, let fact):
            return fill(phrases.replaced, ["old": previous.text, "fact": fact.text]) + "\n\n" + phrases.whereToFind
        case .alreadyKnown(let fact):
            return fill(phrases.alreadyKnown, ["fact": fact.text])
        case .rejected:
            return phrases.nothingToSave
        }
    }

    /// The answer to "Remember that ..." while memory is switched off.
    static func memoryOff(language: AppLanguage) -> String {
        Phrases.for(language).memoryOff
    }

    /// The answer to "Remember that ..." in a private chat: nothing a
    /// private chat says is written anywhere, the memory included.
    static func privateChat(language: AppLanguage) -> String {
        Phrases.for(language).privateChat
    }

    /// The answer to "Forget that ...": what was deleted, or that nothing
    /// in memory matched.
    static func forgot(_ facts: [MemoryFact], query: String, language: AppLanguage) -> String {
        let phrases = Phrases.for(language)
        switch facts.count {
        case 0:
            return fill(phrases.nothingFound, ["query": query])
        case 1:
            return fill(phrases.forgotOne, ["fact": facts[0].text])
        default:
            return fill(phrases.forgotMany, ["count": String(facts.count)]) + "\n" + bullets(facts, phrases)
        }
    }

    /// The question before "Forget everything about me" is carried out.
    static func confirmForgetAll(count: Int, language: AppLanguage) -> String {
        let phrases = Phrases.for(language)
        return count == 0 ? phrases.listEmpty : fill(phrases.forgetAllQuestion, ["count": String(count)])
    }

    /// The answer once everything was deleted.
    static func forgotAll(count: Int, language: AppLanguage) -> String {
        fill(Phrases.for(language).forgotAll, ["count": String(count)])
    }

    /// The answer to "What do you remember about me?": the global facts,
    /// and under their own heading those of the chat's project.
    ///
    /// - Parameter limit: at most this many of each; the rest is counted
    ///   and the Memory screen named. Hundreds of facts are not an answer.
    static func list(
        global: [MemoryFact],
        project: [MemoryFact] = [],
        projectName: String? = nil,
        language: AppLanguage,
        limit: Int = 40
    ) -> String {
        let phrases = Phrases.for(language)
        guard !global.isEmpty || !project.isEmpty else { return phrases.listEmpty }
        var blocks: [String] = []
        if !global.isEmpty {
            blocks.append(phrases.listGlobal + "\n" + bullets(global, phrases, limit: limit))
        }
        if !project.isEmpty {
            let heading = fill(phrases.listProject, ["project": projectName ?? ""])
            blocks.append(heading + "\n" + bullets(project, phrases, limit: limit))
        }
        blocks.append(phrases.fromApp + " " + phrases.whereToFind)
        return blocks.joined(separator: "\n\n")
    }

    /// Pinned facts first, then by category in the order of the Memory
    /// screen, oldest first within one.
    private static func bullets(_ facts: [MemoryFact], _ phrases: Phrases, limit: Int = .max) -> String {
        let order = MemoryFact.Category.allCases
        let sorted = facts.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            let ia = order.firstIndex(of: a.category) ?? 0, ib = order.firstIndex(of: b.category) ?? 0
            if ia != ib { return ia < ib }
            return a.createdAt < b.createdAt
        }
        var lines = sorted.prefix(limit).map { "• " + $0.text + ($0.isPinned ? " " + phrases.pinned : "") }
        if sorted.count > limit {
            lines.append(fill(phrases.andMore, ["count": String(sorted.count - limit)]))
        }
        return lines.joined(separator: "\n")
    }

    private static func fill(_ text: String, _ values: [String: String]) -> String {
        PromptTemplate.fill(text, values)
    }
}
