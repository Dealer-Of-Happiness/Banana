//
//  ProjectScreenLogicTests.swift
//  AIGoodbyeTests
//
//  What the Project and Memory screens work out before they draw: the
//  instructions editor's text, the list of notes and its search, the rows'
//  captions, the import of a file, and the preview of what the model reads.
//  Invented names.
//

import Foundation
import SwiftUI
import Testing
@testable import AIGoodbye

@MainActor
struct ProjectScreenLogicTests {

    // MARK: - Instructions editor

    @Test func instructionsAreCutAtTheStoresLimitWhileTyping() {
        let limit = ProjectStore.maxInstructionCharacters
        let long = String(repeating: "a", count: limit + 25)
        #expect(ProjectInstructionsDraft.clamped(long).count == limit)
        #expect(ProjectInstructionsDraft.clamped("Short") == "Short")
        #expect(ProjectInstructionsDraft.limit == limit)
    }

    @Test func theCounterCountsWhatWillBeSaved() {
        // The store trims the ends, so the counter does too.
        #expect(ProjectInstructionsDraft.count("  Answer briefly.\n\n") == 15)
        #expect(ProjectInstructionsDraft.count("   ") == 0)
        #expect(!ProjectInstructionsDraft.isNearLimit("Answer briefly."))
        let nearlyFull = String(repeating: "a", count: ProjectStore.maxInstructionCharacters * 9 / 10)
        #expect(ProjectInstructionsDraft.isNearLimit(nearlyFull))
    }

    @Test func tappingAnExampleWritesItOnceOnItsOwnLine() {
        let example = "Always answer in formal German."
        #expect(ProjectInstructionsDraft.adding(example, to: "") == example)
        #expect(ProjectInstructionsDraft.adding(example, to: "  \n") == example)

        let both = ProjectInstructionsDraft.adding(example, to: "This is about the kitchen.\n")
        #expect(both == "This is about the kitchen.\nAlways answer in formal German.")
        // A second tap changes nothing.
        #expect(ProjectInstructionsDraft.adding(example, to: both) == both)
    }

    @Test func anExampleNeverPushesTheTextPastTheLimit() {
        let full = String(repeating: "a", count: ProjectStore.maxInstructionCharacters - 3)
        let result = ProjectInstructionsDraft.adding("Explain things simply.", to: full)
        #expect(result.count == ProjectStore.maxInstructionCharacters)
    }

    @Test func leavingTheEditorSavesOnlyWhatChanged() {
        #expect(!ProjectInstructionsDraft.differs("Answer briefly.  ", from: "Answer briefly."))
        #expect(!ProjectInstructionsDraft.differs("", from: ""))
        #expect(ProjectInstructionsDraft.differs("Answer at length.", from: "Answer briefly."))
        #expect(ProjectInstructionsDraft.differs("", from: "Answer briefly."))
    }

    // MARK: - What a project has

    @Test func aProjectWithNothingSetIsEmpty() {
        let folder = UUID()
        let empty = ProjectStatus(settings: ProjectSettings(folderId: folder), facts: [])
        #expect(empty.isEmpty)
        #expect(empty.canAddDocument)
        #expect(!empty.hasInstructions)

        var settings = ProjectSettings(folderId: folder)
        settings.instructions = "Answer briefly."
        let facts = [
            MemoryFact(text: "The kitchen is 3 by 4 meters", projectId: folder, isPinned: true),
            MemoryFact(text: "We decided on oak", projectId: folder)
        ]
        let status = ProjectStatus(settings: settings, facts: facts)
        #expect(!status.isEmpty)
        #expect(status.hasInstructions)
        #expect(status.factCount == 2)
        #expect(status.pinnedFactCount == 1)
        #expect(!status.hasPersona)
    }

    @Test func aFullProjectTakesNoMoreFiles() {
        var settings = ProjectSettings(folderId: UUID())
        settings.documents = (0..<ProjectStore.maxDocuments).map { index in
            ProjectDocument(id: UUID(), name: "File \(index)", addedAt: Date(), characterCount: 10, ownsText: true)
        }
        let status = ProjectStatus(settings: settings, facts: [])
        #expect(!status.canAddDocument)
        #expect(status.documentCount == ProjectStore.maxDocuments)
        #expect(!status.isEmpty)
    }

    // MARK: - The list of notes

    @Test func searchIgnoresCaseAndAccentsAndWantsEveryWord() {
        let fact = MemoryFact(text: "Meine Töchter heißen Mara und Lotti", category: .people)
        #expect(MemoryList.matches(fact, query: ""))
        #expect(MemoryList.matches(fact, query: "   "))
        #expect(MemoryList.matches(fact, query: "tochter"))
        #expect(MemoryList.matches(fact, query: "MARA lotti"))
        #expect(MemoryList.matches(fact, query: "heissen"))
        #expect(!MemoryList.matches(fact, query: "mara jonas"))
        #expect(!MemoryList.matches(fact, query: "Bregenz"))
    }

    @Test func searchAlsoFindsANoteByItsCategory() {
        let fact = MemoryFact(text: "I write Swift", category: .work)
        #expect(MemoryList.matches(fact, query: MemoryFact.Category.work.title))
        #expect(!MemoryList.matches(fact, query: MemoryFact.Category.people.title))
    }

    @Test func pinnedNotesComeFirstThenTheNewest() {
        let old = MemoryFact(text: "old", createdAt: MemoryTestSupport.date(0))
        let new = MemoryFact(text: "new", createdAt: MemoryTestSupport.date(100))
        let pinned = MemoryFact(text: "pinned", isPinned: true, createdAt: MemoryTestSupport.date(-500))
        let edited = MemoryFact(text: "edited", createdAt: MemoryTestSupport.date(-900), updatedAt: MemoryTestSupport.date(200))
        #expect(MemoryList.ordered([old, new, pinned, edited]).map(\.text) == ["pinned", "edited", "new", "old"])
    }

    @Test func notesAreGroupedByCategoryAndThenByProject() {
        let kitchen = UUID()
        let garden = UUID()
        let gone = UUID()
        let facts = [
            MemoryFact(text: "I write Swift", category: .work),
            MemoryFact(text: "I live in Lindau", category: .aboutMe),
            MemoryFact(text: "My daughter is called Mara", category: .people),
            MemoryFact(text: "The kitchen is 3 by 4 meters", projectId: kitchen),
            MemoryFact(text: "Roses along the fence", projectId: garden),
            MemoryFact(text: "A note of a deleted project", projectId: gone)
        ]
        let sections = MemoryList.sections(
            of: facts,
            projects: [(id: garden, name: "Garden"), (id: kitchen, name: "Kitchen")],
            unnamedProject: "Project")

        #expect(sections.map(\.kind) == [
            .category(.aboutMe), .category(.people), .category(.work),
            .project(garden), .project(kitchen), .project(gone)
        ])
        #expect(Array(sections.map(\.title).suffix(3)) == ["Garden", "Kitchen", "Project"])
        #expect(sections.first?.title == MemoryFact.Category.aboutMe.title)
        // Every note is somewhere, exactly once.
        #expect(sections.flatMap(\.facts).count == facts.count)
        #expect(Set(sections.map(\.id)).count == sections.count)
    }

    @Test func aSearchLeavesOutHeadingsWithNothingUnderThem() {
        let kitchen = UUID()
        let facts = [
            MemoryFact(text: "I live in Lindau", category: .aboutMe),
            MemoryFact(text: "The kitchen window faces Lindau harbour", projectId: kitchen),
            MemoryFact(text: "I write Swift", category: .work)
        ]
        let sections = MemoryList.sections(
            of: facts, query: "lindau", projects: [(id: kitchen, name: "Kitchen")], unnamedProject: "Project")
        #expect(sections.map(\.kind) == [.category(.aboutMe), .project(kitchen)])

        let none = MemoryList.sections(
            of: facts, query: "Konstanz", projects: [(id: kitchen, name: "Kitchen")], unnamedProject: "Project")
        #expect(none.isEmpty)
    }

    @Test func aSearchForAProjectsNameShowsAllOfItsNotes() {
        let kitchen = UUID()
        let garden = UUID()
        let facts = [
            MemoryFact(text: "We decided on oak", projectId: kitchen),
            MemoryFact(text: "The carpenter starts in March", projectId: kitchen),
            MemoryFact(text: "Roses along the fence", projectId: garden),
            MemoryFact(text: "I live in Lindau", category: .aboutMe)
        ]
        let sections = MemoryList.sections(
            of: facts, query: "küchen",
            projects: [(id: garden, name: "Garden"), (id: kitchen, name: "Küchenumbau")], unnamedProject: "Project")
        #expect(sections.map(\.kind) == [.project(kitchen)])
        #expect(sections.first?.facts.count == 2)
    }

    @Test func aRowSaysWhereANoteCameFromAndWhenItWasUsed() {
        let unused = MemoryFact(text: "I like green tea", source: .chat)
        let caption = MemoryList.caption(for: unused)
        #expect(caption.hasPrefix(MemoryFact.Source.chat.title))
        #expect(caption.hasSuffix(L10n.text("Not used yet")))

        let now = MemoryTestSupport.date(10_000)
        let used = MemoryFact(text: "I like green tea", source: .typed, lastUsedAt: now)
        let usedCaption = MemoryList.caption(for: used, now: now)
        #expect(usedCaption.hasPrefix(MemoryFact.Source.typed.title))
        #expect(!usedCaption.contains(L10n.text("Not used yet")))
        #expect(usedCaption.contains(now.aigRelative(now: now)))
    }

    @Test func theEditorCountsDownOnlyNearTheEnd() {
        #expect(MemoryList.remainingCharacters(for: "I like green tea") == nil)
        let long = String(repeating: "a", count: MemoryStore.maxCharacters - 12)
        #expect(MemoryList.remainingCharacters(for: long) == 12)
        #expect(MemoryList.remainingCharacters(for: String(repeating: "a", count: MemoryStore.maxCharacters)) == 0)
    }

    // MARK: - Editing a note

    @Test func savingAnEditWritesOnlyWhatChanged() throws {
        let (store, _) = MemoryTestSupport.store()
        let project = UUID()
        store.remember("I live in Lindau", now: MemoryTestSupport.date(0))
        let fact = try #require(store.facts.first)

        // Only the pin: the text's "changed" date stays.
        store.apply(.init(text: fact.text, category: fact.category, isPinned: true, projectId: nil), to: fact)
        var saved = try #require(store.facts.first)
        #expect(saved.isPinned)
        #expect(saved.updatedAt == fact.updatedAt)
        #expect(saved.text == "I live in Lindau")

        // Text, category and scope together.
        store.apply(.init(text: "I live in Bregenz", category: .other, isPinned: true, projectId: nil), to: saved)
        saved = try #require(store.facts.first)
        #expect(saved.text == "I live in Bregenz")
        #expect(saved.category == .other)
        #expect(saved.updatedAt > fact.updatedAt)

        store.apply(.init(text: saved.text, category: saved.category, isPinned: true, projectId: project), to: saved)
        #expect(store.facts(inProject: project).map(\.text) == ["I live in Bregenz"])
        #expect(store.facts(inProject: nil).isEmpty)
    }

    @Test func aNoticeSaysWhenSavingDidSomethingElseThanAdd() throws {
        let (store, _) = MemoryTestSupport.store()
        #expect(MemoryNotice.saved(store.remember("I live in Lindau")) == nil)

        let replaced = try #require(MemoryNotice.saved(store.remember("I live in Bregenz now")))
        #expect(replaced.text.contains("I live in Lindau"))
        #expect(replaced.restorable.isEmpty)

        #expect(MemoryNotice.saved(store.remember("I live in Bregenz now")) != nil)
        #expect(MemoryNotice.saved(.rejected) == nil)
    }

    @Test func aDeletionCanBeTakenBack() throws {
        let (store, _) = MemoryTestSupport.store()
        store.remember("I like green tea")
        store.remember("My daughter is called Mara")
        let doomed = try #require(store.facts.first)

        store.delete(doomed)
        let notice = MemoryNotice.deleted([doomed])
        #expect(notice.text.contains("I like green tea"))
        #expect(store.facts.count == 1)

        store.restore(notice.restorable)
        #expect(store.facts.map(\.id).contains(doomed.id))
        #expect(store.facts.count == 2)

        // Forget everything, then undo: every note is back.
        let all = store.facts
        store.deleteAll()
        store.restore(MemoryNotice.deleted(all).restorable)
        #expect(Set(store.facts.map(\.id)) == Set(all.map(\.id)))
    }

    // MARK: - Files

    @Test func aFilesSizeIsGivenInPages() {
        #expect(ProjectFiles.approximatePages(characterCount: 0) == 1)
        #expect(ProjectFiles.approximatePages(characterCount: 1_799) == 1)
        #expect(ProjectFiles.approximatePages(characterCount: 9_000) == 5)

        let now = MemoryTestSupport.date(0)
        let document = ProjectDocument(id: UUID(), name: "Offer.pdf", addedAt: now, characterCount: 9_000, ownsText: true)
        let caption = ProjectFiles.caption(for: document, now: now)
        #expect(caption.contains("5"))
        #expect(caption.hasSuffix(now.aigRelative(now: now)))
    }

    private static func temporaryFile(named name: String, text: String) throws -> URL {
        let directory = MemoryTestSupport.directory()
        let url = directory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A text file never needs the PDF reader.
    private static let noPDF: (URL) async throws -> String = { _ in
        Issue.record("The PDF reader was asked for a text file")
        return ""
    }

    @Test func aTextFileBecomesADocumentOfTheProject() async throws {
        let setup = ProjectStoreTests.setup()
        let folder = UUID()
        let url = try Self.temporaryFile(named: "Kitchen measurements.txt", text: "\nThe kitchen is 3.2 by 4.1 meters.\n")

        let report = await ProjectFileImporter.importFile(
            at: url, into: folder, securityScoped: false, projects: setup.store, readPDF: Self.noPDF)

        #expect(report == .done)
        let document = try #require(setup.store.settings(for: folder).documents.first)
        #expect(document.name == "Kitchen measurements.txt")
        #expect(document.ownsText)
        // Stored trimmed.
        #expect(await setup.index.stored[document.id] == "The kitchen is 3.2 by 4.1 meters.")
        #expect(document.characterCount == "The kitchen is 3.2 by 4.1 meters.".count)
    }

    @Test func aPDFIsReadByTheChatsReader() async throws {
        let setup = ProjectStoreTests.setup()
        let folder = UUID()
        let url = try Self.temporaryFile(named: "Offer.pdf", text: "not really a PDF")

        let report = await ProjectFileImporter.importFile(
            at: url, into: folder, securityScoped: false, projects: setup.store
        ) { _ in "[Page 1]\nOffer for the oak countertop" }

        #expect(report.error == nil)
        let document = try #require(setup.store.settings(for: folder).documents.first)
        #expect(await setup.index.stored[document.id]?.contains("oak countertop") == true)
    }

    @Test func aFileWithoutTextIsNotAddedAndTheUserIsTold() async throws {
        let setup = ProjectStoreTests.setup()
        let folder = UUID()
        let url = try Self.temporaryFile(named: "Empty.txt", text: "  \n\n ")

        let report = await ProjectFileImporter.importFile(
            at: url, into: folder, securityScoped: false, projects: setup.store, readPDF: Self.noPDF)

        #expect(report.error?.contains("Empty.txt") == true)
        #expect(setup.store.settings(for: folder).documents.isEmpty)
        #expect(await setup.index.stored.isEmpty)
    }

    @Test func aMissingFileIsReportedNotAdded() async {
        let setup = ProjectStoreTests.setup()
        let folder = UUID()
        let url = MemoryTestSupport.directory().appendingPathComponent("Nowhere.txt")

        let report = await ProjectFileImporter.importFile(
            at: url, into: folder, securityScoped: false, projects: setup.store, readPDF: Self.noPDF)

        #expect(report.error != nil)
        #expect(setup.store.settings(for: folder).documents.isEmpty)
    }

    @Test func aFullProjectRefusesAnotherFileInPlainWords() async throws {
        let setup = ProjectStoreTests.setup()
        let folder = UUID()
        for index in 0..<ProjectStore.maxDocuments {
            try await setup.store.addDocument(name: "File \(index).txt", fullText: "Text \(index)", to: folder)
        }
        let url = try Self.temporaryFile(named: "One too many.txt", text: "More text")

        let report = await ProjectFileImporter.importFile(
            at: url, into: folder, securityScoped: false, projects: setup.store, readPDF: Self.noPDF)

        #expect(report.error == ProjectError.tooManyDocuments.errorDescription)
        #expect(setup.store.settings(for: folder).documents.count == ProjectStore.maxDocuments)
    }

    // MARK: - What the model reads

    private static let folder = (id: UUID(), name: "Kitchen")

    private static func preview(
        _ setup: ProjectStoreTests.Setup,
        question: String = "",
        model: AIModel? = nil,
        passages: String? = nil,
        fileOpenings: [UUID: String] = [:]
    ) -> ProjectPromptPreview.Result {
        ProjectPromptPreview.make(
            question: question, folder: folder, appLanguage: .english, model: model, windowTokens: 8192,
            passages: passages, fileOpenings: fileOpenings, memory: setup.memory, projects: setup.store)
    }

    @Test func thePreviewShowsTheInstructionsThePinnedNoteAndThePassageOfTheFile() async throws {
        let setup = ProjectStoreTests.setup()
        try setup.store.setInstructions("Always answer in formal German.", for: Self.folder.id)
        setup.store.remember("The budget is 12,000 euros", in: Self.folder.id, pinned: true)
        let file = try await setup.store.addDocument(name: "Kitchen measurements.txt", fullText: "3.2 by 4.1 meters", to: Self.folder.id)
        let question = "How large is the kitchen?"
        // What `DocumentIndex.context` gives a chat for a file's passage.
        let passages = DocumentIndex.excerptSections(DocumentIndex.chunk("3.2 by 4.1 meters", documentName: "Kitchen measurements.txt"))
            .joined(separator: "\n\n---\n\n")

        let result = Self.preview(setup, question: question, passages: passages,
                                  fileOpenings: [file.id: ProjectFileList.opening(of: "3.2 by 4.1 meters")])

        // The system prompt: the instructions as a paragraph of their own,
        // then the project's files, each with how it begins, then its
        // notes under their heading. The project's name is not in it.
        #expect(result.system.contains("\n\nAlways answer in formal German.\n\nFiles in this project"))
        #expect(result.system.contains("what you know):\n- \"Kitchen measurements.txt\": 3.2 by 4.1 meters\n\nThings the user has asked"))
        #expect(result.system.contains("Things the user has asked you to remember for this project:\n- The budget is 12,000 euros"))
        #expect(!result.system.contains("Kitchen\n") && !result.system.contains("project Kitchen"))
        // The message: the instructions once more, the passage of the file
        // under its name, the line that says how to use it, the question.
        let reminder = "[Project instructions, follow them in this answer: Always answer in formal German.]"
        #expect(result.prompt.hasPrefix(reminder + "\n\n"))
        #expect(result.prompt.contains("Excerpts from the user's document \"Kitchen measurements.txt\""))
        #expect(result.prompt.contains("3.2 by 4.1 meters"))
        #expect(result.prompt.hasSuffix(TurnPrompt.fileLead + "\n" + question))
        #expect(result.turnNote == reminder)
        #expect(!result.instructionsCut)
        #expect(!result.memoryIsOff)
        #expect(result.projectFactsUsed == 1)
        #expect(result.projectFactsLeftOut == 0)
    }

    /// More notes than stand in the system prompt (`Budget.standingFacts`).
    private static func manyNotes(_ setup: ProjectStoreTests.Setup) {
        let notes = [
            "The countertop will be oak", "The tiler comes on Tuesdays", "The fridge is 60 centimeters wide",
            "The window faces north", "The sink goes under the window", "The electrician is called Mara Lindqvist",
            "The floor is slate", "The cabinets are painted green", "The oven is delivered in May",
            "The old stove goes to Bregenz",
        ]
        for note in notes { setup.store.remember(note, in: folder.id) }
    }

    @Test func aFewNotesStandInTheSystemPromptAndManyComeWithTheQuestionTheyFit() throws {
        // A few notes: all of them in the system prompt, pinned or not,
        // and nothing about them in front of the question.
        let few = ProjectStoreTests.setup()
        few.store.remember("The countertop will be oak", in: Self.folder.id)
        let standing = Self.preview(few, question: "Which wood did we choose for the countertop?")
        #expect(standing.system.contains("- The countertop will be oak"))
        #expect(standing.turnNote == nil)
        #expect(standing.projectFactsUsed == 1)

        // Many: only the ones that fit the question, in its note.
        let many = ProjectStoreTests.setup()
        Self.manyNotes(many)
        let fitting = Self.preview(many, question: "Will the countertop be oak or beech?")
        #expect(!fitting.system.contains("oak"))
        #expect(fitting.turnNote?.contains("The countertop will be oak") == true)
        #expect(fitting.prompt.contains("The countertop will be oak"))
        #expect(fitting.projectFactsUsed >= 1)
        #expect(fitting.projectFactsUsed + fitting.projectFactsLeftOut == 10)
    }

    @Test func theSmallestModelsLeaveOutNotesThatDoNotFitAndThePreviewSaysSo() throws {
        guard let small = AIModel.allModels.first(where: { $0.prefersCompactPrompt }) else { return }
        let setup = ProjectStoreTests.setup()
        Self.manyNotes(setup)

        let unrelated = Self.preview(setup, question: "What is the capital of France?", model: small)
        #expect(unrelated.turnNote?.contains("oak") != true)
        #expect(!unrelated.system.contains("oak"))
        #expect(unrelated.projectFactsUsed == 0)
        #expect(unrelated.projectFactsLeftOut == 10)
    }

    @Test func aNoteOfAnotherProjectIsNeverInThePreview() throws {
        let setup = ProjectStoreTests.setup()
        setup.store.remember("Roses along the fence", in: UUID(), pinned: true)
        setup.memory.remember("My name is Jonas", pinned: true)

        let result = Self.preview(setup, question: "What grows along the fence?")
        #expect(!result.system.contains("Roses"))
        #expect(result.turnNote?.contains("Roses") != true)
        // A note for every chat applies in a project too.
        #expect(result.system.contains("My name is Jonas"))
        #expect(result.projectFactsUsed == 0)
    }

    @Test func withMemoryOffThePreviewHasNoNotesAndSaysWhy() throws {
        let setup = ProjectStoreTests.setup()
        setup.store.remember("The budget is 12,000 euros", in: Self.folder.id, pinned: true)
        setup.memory.isEnabled = false

        let result = Self.preview(setup)
        #expect(!result.system.contains("12,000"))
        #expect(result.memoryIsOff)
        #expect(result.projectFactsLeftOut == 0)

        // Nothing to warn about when the project has no notes.
        let other = ProjectStoreTests.setup()
        other.memory.isEnabled = false
        #expect(!Self.preview(other).memoryIsOff)
    }

    @Test func instructionsTooLongForTheModelAreReportedAsCut() throws {
        let setup = ProjectStoreTests.setup()
        let sentence = "Mention the delivery date in every answer about the kitchen. "
        try setup.store.setInstructions(String(repeating: sentence, count: 120), for: Self.folder.id)

        let result = Self.preview(setup)
        #expect(result.instructionsCut)
        // The beginning is still there: the preview shows where it stops.
        #expect(result.system.contains("Mention the delivery date"))
    }

    @Test func thePreviewIsThePromptBuildersOwnOutput() throws {
        let setup = ProjectStoreTests.setup()
        try setup.store.setInstructions("Answer in one sentence.", for: Self.folder.id)
        setup.store.remember("The countertop will be oak", in: Self.folder.id)
        let question = "What is the countertop made of?"

        let input = PromptBuilder.liveInput(
            question: question, appLanguage: .english, model: nil, windowTokens: 8192,
            folder: Self.folder, memory: setup.memory, projects: setup.store)
        let output = PromptBuilder.build(input)
        let result = Self.preview(setup, question: question)

        #expect(result.system == output.system)
        #expect(result.turnNote == output.turnNote)
        // And the message is the one `TurnPrompt` assembles for the chat.
        #expect(result.prompt == TurnPrompt.assemble(body: question, question: question, appLanguage: .english, built: output))
    }

    // MARK: - Layout

    @Test func twoColumnsNeedARegularWidthAndRoom() {
        #expect(!ProjectView.usesTwoPanes(sizeClass: .compact, width: 900))
        #expect(!ProjectView.usesTwoPanes(sizeClass: .regular, width: 600))
        #expect(!ProjectView.usesTwoPanes(sizeClass: nil, width: 900))
        #expect(ProjectView.usesTwoPanes(sizeClass: .regular, width: ProjectView.twoPaneMinimumWidth))
        #expect(ProjectView.usesTwoPanes(sizeClass: .regular, width: 1024))
    }

    @Test func theSideColumnLeavesTheLargerPartToWhatTheAIReads() {
        for width in stride(from: ProjectView.twoPaneMinimumWidth, through: 1400, by: 20) {
            let side = ProjectView.sideColumnWidth(for: width)
            #expect(side >= 280)
            #expect(side <= 380)
            #expect(width - side >= side)
        }
    }

    // MARK: - Settings

    /// The names under which the two memory settings are stored are a
    /// contract with the code that reads them when a message is sent.
    @Test func theMemorySettingsAreStoredUnderTheAgreedKeys() {
        let defaults = UserDefaults.standard
        let before = (defaults.object(forKey: "memory_suggestions"), defaults.object(forKey: "use_earlier_chats"))
        defer {
            defaults.set(before.0, forKey: "memory_suggestions")
            defaults.set(before.1, forKey: "use_earlier_chats")
        }
        defaults.removeObject(forKey: "memory_suggestions")
        defaults.removeObject(forKey: "use_earlier_chats")

        let settings = SettingsManager()
        #expect(settings.memorySuggestions == .ask)
        #expect(settings.useEarlierChats == nil)

        settings.memorySuggestions = .never
        settings.useEarlierChats = false
        #expect(defaults.string(forKey: "memory_suggestions") == "never")
        #expect(defaults.object(forKey: "use_earlier_chats") as? Bool == false)

        settings.memorySuggestions = .automatic
        #expect(defaults.string(forKey: "memory_suggestions") == "automatic")
        #expect(SettingsManager().memorySuggestions == .automatic)

        // A value from a later version reads as the default, not as "never".
        defaults.set("sometimes", forKey: "memory_suggestions")
        #expect(SettingsManager().memorySuggestions == .ask)
        #expect(SettingsManager.MemorySuggestions.allCases.map(\.rawValue) == ["ask", "automatic", "never"])
    }
}
