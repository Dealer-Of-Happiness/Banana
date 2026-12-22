//
//  ChatViewModel+SessionMaterial.swift
//  AIGoodbye
//
//  What a model's running session has read with its messages. A session
//  keeps every prompt it was sent, and a prompt carries more than the
//  question: remembered facts picked for it, passages of documents.
//  Deleting such a fact or document changes what the NEXT prompt holds,
//  but the session still has the old prompts, and asked again it answered
//  from the note the user had just deleted. The system prompt's signature
//  does not see this (the fact was never in the system prompt), so it is
//  tracked here, and a session that holds something deleted is started
//  again from the saved chat, which has the questions without their notes.
//

import Foundation

extension ChatViewModel {

    /// The facts and documents the running session was given in its
    /// prompts so far.
    nonisolated struct SessionMaterial: Equatable, Sendable {
        /// Remembered facts sent in a message's note, with the words sent.
        private(set) var facts: [UUID: String] = [:]
        /// Documents a passage was sent from.
        private(set) var documents: Set<UUID> = []

        init() {}

        var isEmpty: Bool { facts.isEmpty && documents.isEmpty }

        /// A prompt with these went to the session.
        mutating func noteSent(facts sent: [MemoryFact], documents sentFrom: [UUID]) {
            for fact in sent { facts[fact.id] = fact.text }
            documents.formUnion(sentFrom)
        }

        /// Whether the session holds something the chat may no longer
        /// use: a fact that was deleted, edited, moved to another project
        /// or switched off with memory, or a document that left the chat,
        /// its project or the library.
        ///
        /// - Parameters:
        ///   - visibleFacts: `MemoryStore.factsVisible(inProject:)` now.
        ///   - searchableDocuments: `TurnDocuments.searchable` now.
        func isStale(visibleFacts: [MemoryFact], searchableDocuments: [UUID]) -> Bool {
            if !facts.isEmpty {
                let current = Dictionary(visibleFacts.map { ($0.id, $0.text) }, uniquingKeysWith: { first, _ in first })
                if facts.contains(where: { current[$0.key] != $0.value }) { return true }
            }
            return !documents.isSubset(of: searchableDocuments)
        }
    }
}
