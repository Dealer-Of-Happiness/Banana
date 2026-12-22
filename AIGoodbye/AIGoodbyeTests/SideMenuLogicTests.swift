//
//  SideMenuLogicTests.swift
//  AIGoodbyeTests
//
//  What the side menu and search work out before they draw: which projects
//  are listed before "Show All", which chats are left out of the lists, and
//  how a search result's match is marked. Invented names.
//

import Foundation
import SwiftUI
import Testing
@testable import AIGoodbye

@MainActor
struct SideMenuLogicTests {

    private func entry(_ index: Int, created: TimeInterval, lastChat: TimeInterval? = nil) -> ProjectMenu.Entry {
        ProjectMenu.Entry(
            id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index)) ?? UUID(),
            createdAt: Date(timeIntervalSince1970: created),
            lastChatAt: lastChat.map { Date(timeIntervalSince1970: $0) }
        )
    }

    // MARK: - Projects before "Show All"

    @Test func fewProjectsAreAllListed() {
        let entries = (1...5).map { entry($0, created: TimeInterval($0)) }
        #expect(ProjectMenu.visible(entries) == Set(entries.map(\.id)))
        #expect(ProjectMenu.visible([]).isEmpty)
    }

    @Test func aProjectJustMadeIsNeverTheOneFoldedAway() {
        // Seven projects by name; the newest is last in the alphabet.
        var entries = (1...6).map { entry($0, created: TimeInterval($0 * 100)) }
        let newest = entry(7, created: 10_000)
        entries.append(newest)
        let visible = ProjectMenu.visible(entries)
        #expect(visible.count == ProjectMenu.collapsedCount)
        #expect(visible.contains(newest.id))
        // The two made first and never talked in are the ones folded away.
        #expect(!visible.contains(entries[0].id))
        #expect(!visible.contains(entries[1].id))
    }

    @Test func anOldProjectWithAFreshChatStaysListed() {
        var entries = (2...7).map { entry($0, created: TimeInterval($0 * 100)) }
        let oldButUsed = entry(1, created: 1, lastChat: 50_000)
        entries.insert(oldButUsed, at: 0)
        let visible = ProjectMenu.visible(entries)
        #expect(visible.contains(oldButUsed.id))
        #expect(oldButUsed.lastUsed == Date(timeIntervalSince1970: 50_000))
        // Without a chat, a project was last used when it was made.
        #expect(entries[1].lastUsed == entries[1].createdAt)
    }

    @Test func theLimitCanBeChosen() {
        let entries = (1...4).map { entry($0, created: TimeInterval($0)) }
        let visible = ProjectMenu.visible(entries, limit: 2)
        #expect(visible == Set([entries[2].id, entries[3].id]))
    }

    // MARK: - Chats that are not listed

    @Test func aChatNobodyNamedAndNothingWasSaidInIsBlank() {
        let blank = Conversation()
        #expect(ProjectActions.isBlank(blank))

        // Named by its owner: something to go back to, even when empty.
        let named = Conversation(title: "Trip to Lindau")
        #expect(!ProjectActions.isBlank(named))

        // Something was said in it.
        let used = Conversation()
        used.messageCount = 2
        used.lastPreview = "Hello"
        #expect(!ProjectActions.isBlank(used))
    }

    // MARK: - Marking a search result

    @Test func everyOccurrenceIsMarkedWhateverTheCase() {
        let marked = ChatSearchView.marked("Lisbon in spring. I love lisbon.", matching: "LISBON")
        let runs = marked.runs.filter { $0.foregroundColor != nil }
        #expect(runs.count == 2)
        #expect(runs.allSatisfy { String(marked[$0.range].characters).lowercased() == "lisbon" })
        // The text itself is untouched.
        #expect(String(marked.characters) == "Lisbon in spring. I love lisbon.")
    }

    @Test func accentsDoNotHideAMatch() {
        let marked = ChatSearchView.marked("Ein Café in Konstanz", matching: "cafe")
        let runs = marked.runs.filter { $0.foregroundColor != nil }
        #expect(runs.count == 1)
        #expect(runs.first.map { String(marked[$0.range].characters) } == "Café")
    }

    @Test func nothingToMarkLeavesTheTextPlain() {
        #expect(ChatSearchView.marked("Mara Lindqvist", matching: "").runs.allSatisfy { $0.foregroundColor == nil })
        #expect(ChatSearchView.marked("Mara Lindqvist", matching: "Bregenz").runs.allSatisfy { $0.foregroundColor == nil })
    }

    @Test func aTitleMatchIsMarkedInTheAccentOnly() {
        let marked = ChatSearchView.marked("Three days in Lisbon", matching: "lisbon", inTitle: true)
        let runs = marked.runs.filter { $0.foregroundColor != nil }
        #expect(runs.count == 1)
        #expect(runs.first?.foregroundColor == DS.Palette.accent)
        // A title is semibold already: no font of its own on the match.
        #expect(runs.first?.font == nil)
    }

    // MARK: - The welcome screen's promises

    @Test func theWelcomeScreenMakesThreePromisesFromTheFullText() {
        let promises = LegalText.promises
        #expect(promises.count == 3)
        #expect(promises.allSatisfy { !$0.title.isEmpty && !$0.body.isEmpty })
        // One sentence each, taken from the long texts.
        #expect(LegalText.sentences(of: "One. Two! Three?") == ["One.", "Two!", "Three?"])
        #expect(LegalText.sentences(of: "No full stop") == ["No full stop"])
        #expect(LegalText.sentences(of: "") == [""])
        #expect(promises[2].body.contains("AiGoodbye"))
    }
}
