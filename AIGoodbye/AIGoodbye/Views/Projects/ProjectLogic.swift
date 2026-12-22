//
//  ProjectLogic.swift
//  AIGoodbye
//
//  What the Project and Memory screens work out before they draw anything:
//  how the instructions editor treats its text, which facts a search shows
//  and under which heading, what a row says about where a fact came from,
//  and what the model is given for a project right now.
//
//  Kept apart from the views so that all of it can be tested without a
//  screen.
//

import Foundation

// MARK: - Instructions

/// The text in the instructions editor, before it is saved.
nonisolated enum ProjectInstructionsDraft {

    static var limit: Int { ProjectStore.maxInstructionCharacters }

    /// Never more than the store keeps. `ProjectStore.setInstructions` cuts
    /// silently; cutting while the user types shows them where it ends.
    static func clamped(_ text: String) -> String {
        text.count > limit ? String(text.prefix(limit)) : text
    }

    /// The characters that would be saved: the store trims the ends.
    static func count(_ text: String) -> Int {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    /// The counter turns orange for the last tenth, so the end does not
    /// come as a surprise in the middle of a sentence.
    static func isNearLimit(_ text: String) -> Bool {
        count(text) >= limit * 9 / 10
    }

    /// The text after an example was tapped: the example alone in an empty
    /// editor, otherwise on a line of its own after what is there. A second
    /// tap on the same example does not write it twice.
    static func adding(_ example: String, to text: String) -> String {
        let current = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty else { return clamped(example) }
        guard !current.contains(example) else { return text }
        return clamped(current + "\n" + example)
    }

    /// Whether leaving the editor has anything to save.
    static func differs(_ text: String, from saved: String) -> Bool {
        clamped(text).trimmingCharacters(in: .whitespacesAndNewlines) != saved
    }
}

// MARK: - Projects in the side menu

/// Which projects the side menu lists before "Show All".
nonisolated enum ProjectMenu {

    /// How many projects are listed before "Show All": more than that and
    /// the chats, which the menu is for, start below the fold.
    static let collapsedCount = 5

    /// One project as far as the choice is concerned.
    struct Entry: Equatable, Sendable {
        var id: UUID
        var createdAt: Date
        /// When its newest chat was last active; nil without chats.
        var lastChatAt: Date?

        /// A project counts as used when it was made or last talked in.
        var lastUsed: Date { max(createdAt, lastChatAt ?? createdAt) }
    }

    /// The projects to list while the rest is folded away: the ones used
    /// most recently, so that a project just made or just talked in is
    /// never the one hidden. The menu keeps its own order (by name); this
    /// only says which rows are in it. All of them when they fit.
    static func visible(_ entries: [Entry], limit: Int = collapsedCount) -> Set<UUID> {
        guard entries.count > limit else { return Set(entries.map(\.id)) }
        let recent = entries.sorted { $0.lastUsed > $1.lastUsed }.prefix(limit)
        return Set(recent.map(\.id))
    }
}

// MARK: - What a project has

/// What a project gives its chats, counted: for the line under the
/// explanation and for deciding which explanation to show.
nonisolated struct ProjectStatus: Equatable, Sendable {
    var hasInstructions: Bool
    var factCount: Int
    var pinnedFactCount: Int
    var documentCount: Int
    var hasPersona: Bool

    init(settings: ProjectSettings, facts: [MemoryFact]) {
        hasInstructions = !settings.instructions.isEmpty
        factCount = facts.count
        pinnedFactCount = facts.filter(\.isPinned).count
        documentCount = settings.documents.count
        hasPersona = settings.defaultPersonaId != nil
    }

    /// Nothing set yet: the screen explains what a project is for instead
    /// of what this one gives the model.
    var isEmpty: Bool {
        !hasInstructions && factCount == 0 && documentCount == 0
    }

    var canAddDocument: Bool {
        documentCount < ProjectStore.maxDocuments
    }
}

// MARK: - Lists of facts

nonisolated enum MemoryList {

    /// One heading on the Memory screen with the facts under it.
    struct Section: Identifiable, Equatable, Sendable {
        enum Kind: Hashable, Sendable {
            /// Facts that apply in every chat, by what they are about.
            case category(MemoryFact.Category)
            /// The facts of one project.
            case project(UUID)
        }

        var kind: Kind
        var title: String
        var facts: [MemoryFact]

        var id: String {
            switch kind {
            case .category(let category): return "category-" + category.rawValue
            case .project(let id): return "project-" + id.uuidString
            }
        }
    }

    /// Whether a search for `query` shows `fact`: every word of the query
    /// is in the fact or in the name of its category, whatever the case
    /// and the accents ("tochter" finds "Töchter", "work" finds everything
    /// filed under Work).
    static func matches(_ fact: MemoryFact, query: String) -> Bool {
        let words = MemoryText.fold(query).split(whereSeparator: { $0.isWhitespace })
        guard !words.isEmpty else { return true }
        let haystack = MemoryText.fold(fact.text + " " + fact.category.title)
        return words.allSatisfy { haystack.contains($0) }
    }

    /// Pinned facts first: they are the ones every chat reads. Then the
    /// most recently written or changed.
    static func ordered(_ facts: [MemoryFact]) -> [MemoryFact] {
        facts.sorted { first, second in
            if first.isPinned != second.isPinned { return first.isPinned }
            if first.updatedAt != second.updatedAt { return first.updatedAt > second.updatedAt }
            return first.id.uuidString < second.id.uuidString
        }
    }

    /// The Memory screen's list: the facts for every chat by category, then
    /// each project's facts under the project's name. Headings with nothing
    /// under them are left out.
    ///
    /// - Parameters:
    ///   - projects: the folders, in the order the menu lists them.
    ///   - unnamedProject: heading for facts whose folder is not among
    ///     `projects` (it was deleted a moment ago and the launch sweep has
    ///     not run yet). They are still shown: a fact the model can read
    ///     must never be invisible here.
    static func sections(
        of facts: [MemoryFact],
        query: String = "",
        projects: [(id: UUID, name: String)],
        unnamedProject: String
    ) -> [Section] {
        let shown = facts.filter { matches($0, query: query) }
        var result: [Section] = []

        for category in MemoryFact.Category.allCases {
            let own = shown.filter { $0.projectId == nil && $0.category == category }
            guard !own.isEmpty else { continue }
            result.append(Section(kind: .category(category), title: category.title, facts: ordered(own)))
        }

        // A search for a project's name shows all of its notes: "kitchen"
        // is how its owner thinks of them, whatever words they are in.
        let queryWords = MemoryText.fold(query).split(whereSeparator: { $0.isWhitespace })
        var listed = Set<UUID>()
        for project in projects where listed.insert(project.id).inserted {
            let name = MemoryText.fold(project.name)
            let named = !queryWords.isEmpty && queryWords.allSatisfy { name.contains($0) }
            let own = (named ? facts : shown).filter { $0.projectId == project.id }
            guard !own.isEmpty else { continue }
            result.append(Section(kind: .project(project.id), title: project.name, facts: ordered(own)))
        }

        var orphaned: [UUID: [MemoryFact]] = [:]
        for fact in shown {
            if let projectId = fact.projectId, !listed.contains(projectId) {
                orphaned[projectId, default: []].append(fact)
            }
        }
        for projectId in orphaned.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            result.append(Section(kind: .project(projectId), title: unnamedProject, facts: ordered(orphaned[projectId] ?? [])))
        }
        return result
    }

    /// The second line of a fact's row: where it came from and when a
    /// chat last read it.
    static func caption(for fact: MemoryFact, now: Date = Date()) -> String {
        let used = fact.lastUsedAt.map { L10n.text("Last used \($0.aigRelative(now: now))") }
            ?? L10n.text("Not used yet")
        return fact.source.title + " · " + used
    }

    /// The characters left for a fact, or nil while there is plenty of
    /// room: the editor only counts down near the end.
    static func remainingCharacters(for text: String) -> Int? {
        let left = MemoryStore.maxCharacters - text.count
        return left <= 40 ? left : nil
    }
}

// MARK: - Files

nonisolated enum ProjectFiles {

    /// Largest file the importer opens, as in the chat and the library.
    static let maxImportBytes = 25 * 1024 * 1024

    /// About how long a document is, in pages of 1,800 characters: the
    /// measure the Knowledge Library uses, and one that means something to
    /// a person, which a count of characters does not.
    static func approximatePages(characterCount: Int) -> Int {
        max(1, characterCount / 1800)
    }

    /// The second line of a file's row: its size and when it was added.
    static func caption(for document: ProjectDocument, now: Date = Date()) -> String {
        let pages = approximatePages(characterCount: document.characterCount)
        // An Int, so the key is "About %lld pages" and the catalog's plural
        // forms apply (see `KnowledgeLibraryView.sizeText`).
        return L10n.text("About \(pages) pages") + " · " + document.addedAt.aigRelative(now: now)
    }
}

// MARK: - What the model reads

/// What a model is given for a chat in a project, built by the function
/// the chat's send path builds it with (`LiveTurn`), so that the screen
/// shows the prompt itself and not a description of it.
@MainActor
enum ProjectPromptPreview {

    nonisolated struct Result: Equatable, Sendable {
        /// The session's instructions.
        var system: String
        /// The message as the model receives it: the app's notes, the
        /// passages of the documents that fit the question, the line that
        /// says how to use them, and the question (`LiveTurn.prompt`).
        var prompt: String
        /// The part of `prompt` the builder adds (the project's
        /// instructions once more, notes picked for the question), or nil
        /// when it adds nothing.
        var turnNote: String?
        /// The instructions did not fit this model whole.
        var instructionsCut: Bool
        /// Not every pinned fact fitted.
        var pinnedFactsCut: Bool
        /// Project facts the model reads with this question.
        var projectFactsUsed: Int
        /// Project facts it does not read with this question (not pinned,
        /// and nothing to do with it).
        var projectFactsLeftOut: Int
        /// Memory is switched off, so no fact is read at all.
        var memoryIsOff: Bool
    }

    /// The window the chat gives `model` (`LiveTurn.windowTokens`).
    static func windowTokens(for model: AIModel, requested: Int) -> Int {
        LiveTurn.windowTokens(for: model, requested: requested)
    }

    /// The documents a chat of the project searches for a question: the
    /// project's files and the Knowledge Library's, as in
    /// `ChatViewModel.perform` (a new chat has none attached of its own).
    static func documents(of folderId: UUID, projects: ProjectStore? = nil) -> TurnDocuments {
        TurnDocuments(
            library: KnowledgeLibrary.shared.activeDocumentIds,
            project: (projects ?? .shared).documentIds(for: folderId))
    }

    /// - Parameters:
    ///   - question: what the user might ask. Decides which facts that are
    ///     not pinned come along, and which passages.
    ///   - passages: `TurnDocuments.passages(for:windowTokens:)` for the
    ///     question, when a document has one that fits.
    ///   - fileOpenings: `LiveTurn.fileOpenings(of:)`, for the list of the
    ///     project's files in the system prompt.
    ///   - memory, projects, personas: nil is the app's own store.
    static func make(
        question: String,
        folder: (id: UUID, name: String),
        appLanguage: AppLanguage,
        model: AIModel?,
        windowTokens: Int,
        passages: String? = nil,
        fileOpenings: [UUID: String] = [:],
        memory: MemoryStore? = nil,
        projects: ProjectStore? = nil,
        personas: PersonaStore? = nil,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> Result {
        let memory = memory ?? .shared
        // The two calls of the send path, in its order: the turn, then its
        // prompt around the question's body.
        let turn = LiveTurn.make(
            question: question, appLanguage: appLanguage, model: model, windowTokens: windowTokens,
            folder: folder, fileOpenings: fileOpenings, memory: memory, projects: projects, personas: personas)
        // A new chat of the project has no document of its own: what it
        // is given are passages of the project's files, as the send path
        // marks them.
        let body = TurnPrompt.body(
            question: question, passages: passages,
            keepsSections: passages.map(DocumentFacts.listsSchooling) ?? false, fromFilesOnly: true)
        let output = turn.built
        let own = Set(memory.facts(inProject: folder.id).map(\.id))
        let used = Set(output.usedFactIds).intersection(own).count
        return Result(
            system: turn.system,
            prompt: turn.prompt(body: body, now: now, timeZone: timeZone),
            turnNote: output.turnNote,
            instructionsCut: output.cut.contains(.projectInstructions),
            pinnedFactsCut: output.cut.contains(.pinnedFacts),
            projectFactsUsed: used,
            projectFactsLeftOut: memory.isEnabled ? own.count - used : 0,
            memoryIsOff: !memory.isEnabled && !own.isEmpty)
    }
}
