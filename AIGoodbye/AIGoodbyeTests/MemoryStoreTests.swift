//
//  MemoryStoreTests.swift
//  AIGoodbyeTests
//
//  Memory since 4.0: the facts of earlier versions still load, a fact about
//  a single thing replaces the earlier one, scopes stay apart, and nothing
//  is lost to a file that could not be read. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

/// Temporary places for the stores under test, so no test touches the
/// app's own files or another test's.
enum MemoryTestSupport {
    static func directory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-memory-tests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "aig-memory-tests-" + UUID().uuidString)!
    }

    @MainActor
    static func store(in directory: URL? = nil) -> (store: MemoryStore, directory: URL) {
        let dir = directory ?? self.directory()
        return (MemoryStore(directory: dir, defaults: defaults()), dir)
    }

    static func date(_ secondsAfterStart: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: 800_000_000 + secondsAfterStart)
    }
}

@MainActor
struct MemoryStoreTests {

    // MARK: - Files of earlier versions

    @Test func factsOfVersion3LoadWithTheNewFieldsFilledIn() throws {
        let directory = MemoryTestSupport.directory()
        let file = directory.appendingPathComponent("facts.json")
        // Exactly what 3.x wrote: id, text, createdAt as seconds.
        let old = """
        [{"id":"11111111-1111-1111-1111-111111111111","text":"Ich wohne in Lindau","createdAt":700000000},
         {"id":"22222222-2222-2222-2222-222222222222","text":"I prefer short answers","createdAt":700000100.5},
         {"id":"33333333-3333-3333-3333-333333333333","text":"Der Schlüssel liegt unter der Matte","createdAt":700000200}]
        """
        try Data(old.utf8).write(to: file)

        let store = MemoryStore(directory: directory, defaults: MemoryTestSupport.defaults())
        #expect(!store.loadFailed)
        #expect(store.facts.map(\.text) == ["Ich wohne in Lindau", "I prefer short answers", "Der Schlüssel liegt unter der Matte"])
        #expect(store.facts.map(\.id.uuidString).first == "11111111-1111-1111-1111-111111111111")
        #expect(store.facts[0].createdAt == Date(timeIntervalSinceReferenceDate: 700_000_000))
        #expect(store.facts[1].createdAt == Date(timeIntervalSinceReferenceDate: 700_000_100.5))
        for fact in store.facts {
            #expect(fact.updatedAt == fact.createdAt)
            #expect(fact.lastUsedAt == nil)
            #expect(fact.projectId == nil)
            #expect(!fact.isPinned)
            #expect(fact.source == .typed)
        }
        #expect(store.facts.map(\.category) == [.aboutMe, .preferences, .other])

        // Changing something rewrites the file in the new form, which both
        // this version and the old reader still understand.
        store.setPinned(true, for: store.facts[0])
        struct Version3Fact: Codable {
            var id: UUID
            var text: String
            var createdAt: Date
        }
        let asVersion3 = try JSONDecoder().decode([Version3Fact].self, from: Data(contentsOf: file))
        #expect(asVersion3.map(\.text) == store.facts.map(\.text))
        let reloaded = MemoryStore(directory: directory, defaults: MemoryTestSupport.defaults())
        #expect(reloaded.facts == store.facts)
        #expect(reloaded.facts[0].isPinned)
    }

    @Test func anUnreadableFileIsNeverOverwritten() throws {
        let directory = MemoryTestSupport.directory()
        let file = directory.appendingPathComponent("facts.json")
        let damaged = Data("[{\"id\":\"1111".utf8)
        try damaged.write(to: file)

        let store = MemoryStore(directory: directory, defaults: MemoryTestSupport.defaults())
        #expect(store.loadFailed)
        store.add("Ich wohne in Lindau")
        store.deleteAll()
        #expect(try Data(contentsOf: file) == damaged)
    }

    @Test func aFactWrittenByALaterVersionStillLoads() throws {
        let directory = MemoryTestSupport.directory()
        let later = """
        [{"id":"44444444-4444-4444-4444-444444444444","text":"I collect stamps","createdAt":700000000,"updatedAt":700000500,
          "category":"hobbies","source":"imported","isPinned":true,"confidence":0.9}]
        """
        try Data(later.utf8).write(to: directory.appendingPathComponent("facts.json"))
        let store = MemoryStore(directory: directory, defaults: MemoryTestSupport.defaults())
        #expect(!store.loadFailed)
        #expect(store.facts.count == 1)
        #expect(store.facts.first?.category == .other)
        #expect(store.facts.first?.source == .typed)
        #expect(store.facts.first?.isPinned == true)
        #expect(store.facts.first?.updatedAt == Date(timeIntervalSinceReferenceDate: 700_000_500))
    }

    // MARK: - Saving

    @Test func theSameWordsAreNotSavedTwice() {
        let (store, _) = MemoryTestSupport.store()
        guard case .added(let first) = store.remember("I'm vegetarian") else {
            Issue.record("not added")
            return
        }
        #expect(store.remember("i'm vegetarian.") == .alreadyKnown(first))
        #expect(store.remember("  I'M  Vegetarian ") == .alreadyKnown(first))
        #expect(store.remember("Café am See ist mein Lieblingsort") != .rejected)
        #expect(store.remember("cafe am see ist mein lieblingsort").fact?.text == "Café am See ist mein Lieblingsort")
        #expect(store.facts.count == 2)
        #expect(store.remember("   ") == .rejected)

        // Asking again with a pin pins what is there.
        #expect(store.remember("I'm vegetarian", pinned: true).fact?.isPinned == true)
        #expect(store.facts.count == 2)
    }

    @Test func textIsOneLineOfAtMost300Characters() {
        let (store, _) = MemoryTestSupport.store()
        let long = String(repeating: "Lindau ist schön. ", count: 40)
        let fact = store.remember("Zeile eins\nZeile zwei\n" + long).fact
        #expect(fact?.text.count == 300)
        #expect(fact?.text.contains("\n") == false)
        #expect(fact?.text.hasPrefix("Zeile eins Zeile zwei Lindau") == true)
    }

    @Test(arguments: [
        ["Ich wohne in Lindau", "Ich wohne jetzt in Bregenz"],
        ["I live in Lindau", "I've moved to Konstanz"],
        ["Ich heiße Jonas", "My name is Jonas von Halden"],
        ["I work as a nurse", "Ich arbeite als Lehrer"],
        ["My birthday is 3 May", "Ich habe am 4. Mai Geburtstag"],
        ["Please always answer in German", "Bitte antworte immer auf Englisch"],
        ["I prefer short answers", "Ich mag ausführliche Antworten"],
        ["My favorite color is green", "My favorite color is blue"],
        ["Meine Lieblingsfarbe ist Grün", "Meine Lieblingsfarbe ist Blau"],
        ["My wife is called Mara", "My wife's name is Mara Lindqvist"],
        ["Meine Frau heißt Mara", "My husband is called Jonas"],
        ["I'm vegetarian", "Ich bin Veganerin"],
        ["Je m'appelle Mara", "Me llamo Mara Lindqvist"],
        ["Я живу в Линдау", "Я живу в Брегенці"],
        ["我住在林道", "我住在布雷根茨"],
        ["ich in Lindau wohne", "ich in Konstanz wohne"],
        ["Name: Jonas", "Ich heiße Jonas von Halden"],
    ])
    func aNewerFactAboutTheSameThingReplacesTheOlder(_ pair: [String]) {
        let (store, _) = MemoryTestSupport.store()
        store.remember("Der Schlüssel liegt unter der Matte", now: MemoryTestSupport.date(0))
        guard case .added(let first) = store.remember(pair[0], now: MemoryTestSupport.date(10)) else {
            Issue.record("first not added: \(pair[0])")
            return
        }
        store.setPinned(true, for: first)
        let outcome = store.remember(pair[1], source: .chat, now: MemoryTestSupport.date(20))
        guard case .replaced(let previous, let fact) = outcome else {
            Issue.record("\(pair[1]) did not replace \(pair[0]): \(outcome)")
            return
        }
        #expect(previous.text == pair[0])
        #expect(fact.text == pair[1])
        // The same entry, not a new one: id, first date and pin stay.
        #expect(fact.id == first.id)
        #expect(fact.createdAt == MemoryTestSupport.date(10))
        #expect(fact.updatedAt == MemoryTestSupport.date(20))
        #expect(fact.isPinned)
        #expect(fact.source == .chat)
        #expect(store.facts.map(\.text) == ["Der Schlüssel liegt unter der Matte", pair[1]])
    }

    @Test(arguments: [
        ["I'm allergic to peanuts", "I'm allergic to cats"],
        ["My daughter is called Lotti", "My daughter is called Mara"],
        ["Meine Tochter heißt Lotti", "Mein Sohn heißt Jonas"],
        ["I like tea", "I like coffee"],
        ["Ich spreche Deutsch", "Ich spreche Englisch"],
        ["My favorite color is green", "My favorite film is Metropolis"],
        ["I live in Lindau", "I work as a nurse"],
        ["I have two kids", "I have a dog"],
    ])
    func factsOneCanHaveSeveralOfAreAllKept(_ pair: [String]) {
        let (store, _) = MemoryTestSupport.store()
        #expect(store.remember(pair[0]).fact != nil)
        guard case .added = store.remember(pair[1]) else {
            Issue.record("\(pair[1]) was not added next to \(pair[0])")
            return
        }
        #expect(store.facts.count == 2)
    }

    @Test func severalOldFactsAboutOneThingAreSettledByTheNewest() throws {
        // A 3.x list could hold two home towns; the next one settles it.
        let directory = MemoryTestSupport.directory()
        let old = """
        [{"id":"11111111-1111-1111-1111-111111111111","text":"I live in Lindau","createdAt":700000000},
         {"id":"22222222-2222-2222-2222-222222222222","text":"I'm vegetarian","createdAt":700000100},
         {"id":"33333333-3333-3333-3333-333333333333","text":"I live in Bregenz","createdAt":700000200}]
        """
        try Data(old.utf8).write(to: directory.appendingPathComponent("facts.json"))
        let store = MemoryStore(directory: directory, defaults: MemoryTestSupport.defaults())
        store.remember("I live in Konstanz")
        #expect(store.facts.map(\.text) == ["I'm vegetarian", "I live in Konstanz"])
    }

    @Test func aProjectsFactsAndTheGlobalOnesStayApart() {
        let (store, _) = MemoryTestSupport.store()
        let project = UUID()
        let other = UUID()
        store.remember("My name is Jonas von Halden")
        guard case .added = store.remember("My name is Igel-the-Lotti-Rocker", projectId: project) else {
            Issue.record("the project's name replaced the global one")
            return
        }
        store.remember("The client is called Mara Lindqvist", projectId: project)
        store.remember("Deadline is in March", projectId: other)
        #expect(store.facts(inProject: nil).map(\.text) == ["My name is Jonas von Halden"])
        #expect(store.facts(inProject: project).count == 2)
        #expect(store.factsVisible(inProject: project).count == 3)
        #expect(store.factsVisible(inProject: nil).count == 1)
        // The same words may be in both scopes.
        guard case .added = store.remember("My name is Jonas von Halden", projectId: other) else {
            Issue.record("a global fact blocked the same fact in a project")
            return
        }
        #expect(store.deleteAll(inProject: project).count == 2)
        #expect(store.facts.count == 3)
        store.deleteFacts(ofProjectsNotIn: [])
        #expect(store.facts.map(\.text) == ["My name is Jonas von Halden"])
    }

    @Test func theLimitDropsWhatWasLeftAloneLongest() {
        let (store, _) = MemoryTestSupport.store()
        let project = UUID()
        var first: [MemoryFact] = []
        for number in 0..<MemoryStore.maxProjectFacts {
            let outcome = store.remember("Note number \(number) of the project", projectId: project, now: MemoryTestSupport.date(Double(number)))
            if number < 3, let fact = outcome.fact { first.append(fact) }
        }
        #expect(store.facts.count == MemoryStore.maxProjectFacts)
        // The oldest is pinned, the second oldest was used a moment ago.
        store.setPinned(true, for: first[0])
        store.markUsed([first[1].id], at: MemoryTestSupport.date(10_000))

        store.remember("One more note", projectId: project, now: MemoryTestSupport.date(20_000))
        #expect(store.facts.count == MemoryStore.maxProjectFacts)
        let ids = Set(store.facts.map(\.id))
        #expect(ids.contains(first[0].id))
        #expect(ids.contains(first[1].id))
        #expect(!ids.contains(first[2].id))
        #expect(store.facts.last?.text == "One more note")
        // A global fact is not counted against the project.
        store.remember("Something global")
        #expect(store.facts(inProject: project).count == MemoryStore.maxProjectFacts)
    }

    @Test func anEditKeepsTheFactWhenItWouldEmptyIt() {
        let (store, _) = MemoryTestSupport.store()
        let fact = store.remember("I live in Lindau", now: MemoryTestSupport.date(0)).fact!
        store.update(fact, text: "   ")
        #expect(store.facts.first?.text == "I live in Lindau")
        store.update(fact, text: " I live in Bregenz\n")
        #expect(store.facts.first?.text == "I live in Bregenz")
        #expect(store.facts.first!.updatedAt > MemoryTestSupport.date(0))
    }

    // MARK: - Forgetting

    @Test func forgetFindsTheFactSaidInOtherWords() {
        let (store, _) = MemoryTestSupport.store()
        let texts = ["Ich wohne in Lindau", "I'm allergic to peanuts", "My name is Jonas von Halden",
                     "Meine Tochter heißt Lotti", "I was born in Lindau", "I work as a nurse in Bregenz"]
        for (offset, text) in texts.enumerated() { store.remember(text, now: MemoryTestSupport.date(Double(offset))) }

        #expect(store.matches(for: "ich in Lindau wohne").map(\.text) == ["Ich wohne in Lindau"])
        #expect(store.matches(for: "I'm allergic to peanuts").map(\.text) == ["I'm allergic to peanuts"])
        #expect(store.matches(for: "my name").map(\.text) == ["My name is Jonas von Halden"])
        #expect(store.matches(for: "meinen Namen").map(\.text) == ["My name is Jonas von Halden"])
        #expect(store.matches(for: "Lotti").map(\.text) == ["Meine Tochter heißt Lotti"])
        #expect(store.matches(for: "my job").map(\.text) == ["I work as a nurse in Bregenz"])
        // Not the same statement: nothing goes.
        #expect(store.matches(for: "I live in Konstanz").isEmpty)
        #expect(store.matches(for: "I eat meat").isEmpty)
        #expect(store.matches(for: "the last idea, let's use Postgres").isEmpty)
        #expect(store.matches(for: "x").isEmpty)

        let forgotten = store.forget(matching: "ich in Lindau wohne")
        #expect(forgotten.map(\.text) == ["Ich wohne in Lindau"])
        #expect(store.facts.count == texts.count - 1)
        store.restore(forgotten)
        #expect(store.facts.map(\.text) == texts)
        store.restore(forgotten)
        #expect(store.facts.count == texts.count)
    }

    @Test func forgetLeavesOtherProjectsAlone() {
        let (store, _) = MemoryTestSupport.store()
        let project = UUID()
        let other = UUID()
        store.remember("The deadline is Friday", projectId: project)
        store.remember("The deadline is Friday", projectId: other)
        store.remember("My deadline is always Friday")
        #expect(store.forget(matching: "deadline is Friday", inProject: project).count == 2)
        #expect(store.facts.map(\.projectId) == [other])
    }

    // MARK: - Use

    @Test func markUsedSetsTheDateAndNothingElse() {
        let (store, directory) = MemoryTestSupport.store()
        let a = store.remember("I live in Lindau", now: MemoryTestSupport.date(0)).fact!
        let b = store.remember("I'm vegetarian", now: MemoryTestSupport.date(1)).fact!
        store.markUsed([b.id, UUID()], at: MemoryTestSupport.date(50))
        #expect(store.facts[0] == a)
        #expect(store.facts[1].lastUsedAt == MemoryTestSupport.date(50))
        #expect(store.facts[1].updatedAt == MemoryTestSupport.date(1))
        let reloaded = MemoryStore(directory: directory, defaults: MemoryTestSupport.defaults())
        #expect(reloaded.facts[1].lastUsedAt == MemoryTestSupport.date(50))
    }

    @Test func switchedOffNothingReachesAPrompt() {
        let directory = MemoryTestSupport.directory()
        let defaults = MemoryTestSupport.defaults()
        let store = MemoryStore(directory: directory, defaults: defaults)
        store.remember("I live in Lindau", pinned: true)
        store.isEnabled = false
        #expect(store.factsVisible(inProject: nil).isEmpty)
        #expect(store.promptBlock(maxTokens: 500).isEmpty)
        let selection = store.select(for: "Where do I live?", limits: .init(pinnedTokens: 100, relevantTokens: 100), embedder: .none)
        #expect(selection.usedIds.isEmpty)
        // The facts are still there, and the switch survives a restart.
        #expect(store.facts.count == 1)
        #expect(!MemoryStore(directory: directory, defaults: defaults).isEnabled)
    }

    @Test func theSystemPromptOf3xStillGetsItsBlockOfGlobalFacts() {
        let (store, _) = MemoryTestSupport.store()
        store.remember("I live in Lindau")
        store.remember("The client is called Mara Lindqvist", projectId: UUID())
        store.remember("I'm vegetarian")
        #expect(store.promptBlock(maxTokens: 500) == MemoryStore.promptHeader + "\n- I live in Lindau\n- I'm vegetarian")
    }

    @Test func pinCategoryAndProjectCanBeChanged() {
        let (store, _) = MemoryTestSupport.store()
        let project = UUID()
        let fact = store.remember("The office is in Konstanz").fact!
        #expect(fact.category == .other)
        store.setCategory(.work, for: fact)
        store.setPinned(true, for: fact)
        store.move(fact, toProject: project)
        #expect(store.facts.first?.category == .work)
        #expect(store.facts.first?.isPinned == true)
        #expect(store.facts.first?.projectId == project)
        store.delete(fact)
        #expect(store.facts.isEmpty)
    }

    // MARK: - Categories and slots

    @Test(arguments: [
        ("Ich heiße Jonas von Halden", MemoryFact.Category.aboutMe, "name"),
        ("I live in Lindau", .aboutMe, "home"),
        ("I'm from Bregenz", .aboutMe, "origin"),
        ("Ich komme aus der Schweiz", .aboutMe, "origin"),
        ("Ich bin am 3. Mai 1987 geboren", .aboutMe, "birthday"),
        ("I am 38 years old", .aboutMe, "age"),
        ("Ich arbeite als Krankenpfleger", .work, "job"),
        ("I work at the Konstanz public library", .work, "employer"),
        ("Ich studiere Informatik", .work, "studies"),
        ("I'm a software developer", .work, "job"),
        ("Bitte antworte immer auf Deutsch", .preferences, "language"),
        ("I prefer short answers", .preferences, "answerLength"),
        ("Nenn mich Jo", .preferences, "callName"),
        ("Du kannst mich duzen", .preferences, "formality"),
        ("My mother is called Mara", .people, "relation:mother"),
        ("Mein Chef heißt Jonas", .people, "relation:boss"),
        ("Mein Lieblingsessen ist Lasagne", .preferences, "favorite:essen"),
        ("The user lives in Lindau", .aboutMe, "home"),
        ("Der Nutzer arbeitet als Lehrer", .work, "job"),
        ("ich als Krankenpfleger arbeite", .work, "job"),
        ("meine Frau Mara heißt", .people, "relation:spouse"),
    ])
    func aFactIsFiledAndItsSlotFound(_ expected: (text: String, category: MemoryFact.Category, slot: String)) {
        #expect(MemoryRules.match(expected.text) == MemoryRules.Match(category: expected.category, slotKey: expected.slot),
                "\(expected.text)")
    }

    @Test(arguments: [
        ("I'm allergic to peanuts", MemoryFact.Category.aboutMe),
        ("Ich bin gegen Erdnüsse allergisch", .aboutMe),
        ("My daughter is called Lotti", .people),
        ("Ich habe zwei Kinder", .people),
        ("I like hiking", .preferences),
        ("Ich wandere gern", .preferences),
        ("I work in marketing", .work),
        ("Der Schlüssel liegt unter der Matte", .other),
        ("Ich bin der Meinung, dass das reicht", .other),
        ("Ich komme aus dem Urlaub", .other),
        ("I come from a family of teachers", .other),
        ("Je viens de manger", .other),
    ])
    func aFactWithoutASlotIsOnlyFiled(_ text: String, _ category: MemoryFact.Category) {
        #expect(MemoryRules.category(of: text) == category, "\(text)")
        #expect(MemoryRules.slotKey(of: text) == nil, "\(text)")
    }

    @Test func everyPatternOfTheRuleTableCompiles() {
        #expect(MemoryRules.brokenPatterns == [])
    }
}
