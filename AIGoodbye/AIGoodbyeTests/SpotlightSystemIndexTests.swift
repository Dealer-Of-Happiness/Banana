//
//  SpotlightSystemIndexTests.swift
//  AIGoodbyeTests
//
//  The one test that talks to the Simulator's real search index instead of
//  a stand-in: an entry written through `CoreSpotlightIndex` can be found
//  there by its title, under the identifier the app opens it by, and is
//  gone again after it is deleted. Everything else about the index is
//  tested against a stand-in (SpotlightIndexTests).
//
//  The entry has an invented title with a random part, and is removed at
//  the end, so nothing of this stays in the Simulator's search.
//
//  Opt-in: the Simulator's search service answers its first question
//  after anything between ten seconds and two minutes (measured: 13 s and
//  107 s on two runs of this test), which is no company for a thousand
//  tests that take a minute together. Run it with AIG_SPOTLIGHT_LIVE=1
//  (pass TEST_RUNNER_AIG_SPOTLIGHT_LIVE=1 to xcodebuild).
//

import CoreSpotlight
import Foundation
import Testing
@testable import AIGoodbye

@Suite(.serialized)
struct SpotlightSystemIndexTests {

    /// Identifiers of the app's entries whose title is `title`.
    private func identifiers(titled title: String) async throws -> [String] {
        let context = CSSearchQueryContext()
        context.fetchAttributes = ["title"]
        let query = CSSearchQuery(queryString: "title == \"\(title)\"", queryContext: context)
        var found: [String] = []
        for try await result in query.results {
            found.append(result.item.uniqueIdentifier)
        }
        return found
    }

    /// The index answers a moment after it was written to.
    private func waitUntil(_ title: String, isFound wanted: Bool, as identifier: String) async throws -> Bool {
        for _ in 0..<40 {
            if try await identifiers(titled: title).contains(identifier) == wanted { return true }
            try await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["AIG_SPOTLIGHT_LIVE"] == "1"),
        .timeLimit(.minutes(5))
    )
    func anEntryIsFoundInTheSystemIndexAndGoneAfterItIsDeleted() async throws {
        let index = CoreSpotlightIndex()
        let title = "Quittenkompott \(UUID().uuidString.prefix(8))"
        let entry = SpotlightEntry(
            item: .chat(UUID()), title: title, detail: "Mit Zimt und Vanille einkochen.", date: Date()
        )
        try await index.index([entry])
        #expect(try await waitUntil(title, isFound: true, as: entry.identifier), "The entry is in the system's index")

        try await index.delete(identifiers: [entry.identifier])
        #expect(try await waitUntil(title, isFound: false, as: entry.identifier), "The entry is gone from the system's index")
    }
}
