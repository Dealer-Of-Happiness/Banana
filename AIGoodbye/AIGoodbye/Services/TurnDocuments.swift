//
//  TurnDocuments.swift
//  AIGoodbye
//
//  Which documents a chat's turn may read and how the passages for a
//  question are found in them. Apart from `LiveTurn` (TurnPromptLive.swift)
//  because it needs nothing of the app but `DocumentIndex`: the Mac
//  evaluation harness compiles this file and searches a project's files
//  with it, as the chat does (`evals/README.md`, "Scenarios").
//

import Foundation

/// The documents a turn may read, and how they are searched.
nonisolated struct TurnDocuments: Sendable, Equatable {
    /// Attached to this chat, in the order they were attached.
    var attached: [UUID]
    /// Switched on in the Knowledge Library, for every chat.
    var library: [UUID]
    /// The files of the chat's project.
    var project: [UUID]

    init(attached: [UUID] = [], library: [UUID] = [], project: [UUID] = []) {
        self.attached = attached
        self.library = library
        self.project = project
    }

    /// Documents that take part in every chat the way the library's do: a
    /// passage comes along when it fits the question. Whole, on every
    /// turn, they would crowd the conversation out of the window ("what's
    /// the weather like" with five thousand characters of a contract in
    /// front).
    var background: Set<UUID> { Set(library + project).subtracting(attached) }

    /// The project's files that are neither attached to the chat nor in
    /// the library.
    var projectOnly: Set<UUID> { Set(project).subtracting(attached).subtracting(library) }

    /// Everything a question is searched in: the chat's documents first,
    /// then the library's, then the project's, each once. In a fixed
    /// order: the passages are part of the prompt, and the same question
    /// must give the same prompt.
    var searchable: [UUID] {
        var seen = Set<UUID>()
        return (attached + library + project).filter { seen.insert($0).inserted }
    }

    /// Documents attached to this chat, not the ones in the background of
    /// every chat.
    var attachedHere: [UUID] { searchable.filter { !background.contains($0) } }

    /// Room for passages, in weighted characters (about three to a
    /// token): a quarter of the window the ROUTED backend has. Apple
    /// Intelligence works in 4,096 tokens for instructions, transcript and
    /// answer together; sizing passages to the Settings context window
    /// (8K to 32K) blew that every second turn.
    static func passageBudget(windowTokens: Int) -> Int {
        min(max(300, windowTokens / 4) * 3, 12000)
    }

    /// The passages that go with `question` (`DocumentIndex.context`), or
    /// nil when no document has one that fits.
    func passages(for question: String, windowTokens: Int) async -> String? {
        let ids = searchable
        guard !ids.isEmpty else { return nil }
        return await DocumentIndex.shared.context(
            for: question, documentIds: ids, libraryIds: background,
            budget: Self.passageBudget(windowTokens: windowTokens))
    }
}
