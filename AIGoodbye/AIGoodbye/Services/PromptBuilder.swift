//
//  PromptBuilder.swift
//  AIGoodbye
//
//  The one place that assembles what a model reads besides the conversation
//  itself: who it is, the language, the persona, the project the chat
//  belongs to, what the user asked to have remembered, the summary of the
//  part of the conversation that no longer fits, and exchanges from earlier
//  chats.
//
//  Two outputs, because they have two lifetimes:
//
//  - `system`: the same for the whole session (opening, language, persona,
//    project instructions, pinned facts). A `ChatSession` gets its
//    instructions once and keeps them, so the chat rebuilds the session
//    only when `signature` changes.
//  - `turnNote`: different for every message (the facts that fit the
//    question, the summary, recalled exchanges, and for the smallest models
//    one line of the project's instructions, because they lose sight of
//    the system prompt). It goes in front of the question.
//
//  Pure: everything comes in through `Input`, nothing is read from a store,
//  so the same input gives the same prompt and all of it can be tested.
//  `liveInput` gathers the input from the app's stores. The wording is in
//  `PromptBuilderTemplates.swift`.
//

import Foundation

nonisolated enum PromptBuilder {

    // MARK: - Tiers and budgets

    /// How much prompt a model can make use of.
    enum Tier: String, Sendable, CaseIterable {
        /// The 0.8B models (`AIModel.prefersCompactPrompt`): short opening,
        /// a note of one line, no fact that does not fit the question.
        case compact
        /// Everything else that runs on a phone, and Apple Intelligence.
        case standard
        /// The 9B models and the Mac models.
        case large

        @MainActor
        static func tier(for model: AIModel?) -> Tier {
            guard let model else { return .standard }
            if model.prefersCompactPrompt { return .compact }
            if model.isMacClass || model.sizeBytes >= 5_000_000_000 { return .large }
            return .standard
        }
    }

    /// The parts of a prompt, for costs and for what had to be cut.
    enum Part: String, Sendable, CaseIterable {
        case opening, persona, projectInstructions, projectDocuments, pinnedFacts
        case projectReminder, facts, summary, recall
    }

    /// Token limits. Each part has its own, and the parts of the system
    /// prompt and of the note share a total; when the total runs out, the
    /// parts are served in the order of `systemOrder` and `noteOrder`.
    struct Budget: Sendable, Equatable {
        var persona: Int
        var projectInstructions: Int
        var projectDocuments: Int
        var pinnedFacts: Int
        /// For everything in the system prompt after the opening.
        var systemTotal: Int

        var projectReminder: Int
        var facts: Int
        var summary: Int
        var recall: Int
        /// For the whole note.
        var noteTotal: Int

        var maxFacts: Int
        /// See `MemorySelector.Limits.recentFill`.
        var recentFacts: Int
        var maxRecalled: Int
    }

    /// What is served first when the system prompt is short of room. The
    /// project's instructions outrank what the app remembers.
    static let systemOrder: [Part] = [.projectInstructions, .persona, .pinnedFacts, .projectDocuments]
    /// The same for the note: the project, then memory, then this
    /// conversation's past, then other conversations.
    static let noteOrder: [Part] = [.projectReminder, .facts, .summary, .recall]

    /// The budget of a tier in a window of `windowTokens`.
    ///
    /// The system prompt's additions get at most a fifth of the window and
    /// the note a tenth: the session re-reads the instructions with every
    /// turn, and the note stays in the conversation once sent. In a small
    /// window (Apple Intelligence has 4,096 tokens) that is what limits,
    /// not the tier.
    static func budget(for tier: Tier, windowTokens: Int) -> Budget {
        var budget: Budget
        switch tier {
        case .compact:
            // No exchanges from other chats for the smallest models: an old
            // question next to the new one is what they are most likely to
            // answer instead. Not measured yet; to try it, give `recall`
            // and `maxRecalled` a value here.
            budget = Budget(persona: 160, projectInstructions: 220, projectDocuments: 0, pinnedFacts: 90, systemTotal: 400,
                            projectReminder: 45, facts: 90, summary: 110, recall: 0, noteTotal: 220,
                            maxFacts: 3, recentFacts: 0, maxRecalled: 0)
        case .standard:
            budget = Budget(persona: 400, projectInstructions: 700, projectDocuments: 60, pinnedFacts: 220, systemTotal: 1200,
                            projectReminder: 0, facts: 220, summary: 320, recall: 360, noteTotal: 800,
                            maxFacts: 6, recentFacts: 3, maxRecalled: 2)
        case .large:
            budget = Budget(persona: 800, projectInstructions: 1600, projectDocuments: 120, pinnedFacts: 450, systemTotal: 2600,
                            projectReminder: 0, facts: 450, summary: 600, recall: 800, noteTotal: 1700,
                            maxFacts: 10, recentFacts: 6, maxRecalled: 3)
        }
        budget.systemTotal = min(budget.systemTotal, max(150, windowTokens / 5))
        budget.noteTotal = min(budget.noteTotal, max(80, windowTokens / 10))
        return budget
    }

    // MARK: - Input and output

    /// The project (folder) a chat belongs to, as far as the prompt needs it.
    struct Project: Sendable, Equatable {
        var id: UUID
        var name: String
        /// Free text from the user (`ProjectStore`).
        var instructions: String
        /// Names of the project's documents. Their passages reach the model
        /// through `DocumentIndex.context`, not through this builder.
        var documentNames: [String]

        init(id: UUID, name: String, instructions: String = "", documentNames: [String] = []) {
            self.id = id
            self.name = name
            self.instructions = instructions
            self.documentNames = documentNames
        }
    }

    struct Input: Sendable {
        /// What the user asked, alone (not the prompt with document
        /// passages around it).
        var question: String
        /// The language setting; decides the sentence in the system prompt.
        var appLanguage: AppLanguage
        /// The language of the note. Nil works it out from the question the
        /// way `TurnContext` does (`replyLanguage`, else the app's).
        var noteLanguage: AppLanguage?
        var tier: Tier
        /// The window the model really gets (`MLXService.effectiveContextWindow`).
        var windowTokens: Int
        /// The active persona's instructions, or empty.
        var persona: String
        var project: Project?
        /// The facts this chat may use: `MemoryStore.factsVisible(inProject:)`
        /// (already empty when memory is off).
        var facts: [MemoryFact]
        /// From `ChatContextStore.prepare`, when older turns were summarised.
        var summary: String?
        /// From `ChatRecall`, best first.
        var recalled: [ChatRecall.Exchange]
        /// For the dates of recalled chats.
        var timeZone: TimeZone

        init(
            question: String,
            appLanguage: AppLanguage,
            noteLanguage: AppLanguage? = nil,
            tier: Tier,
            windowTokens: Int,
            persona: String = "",
            project: Project? = nil,
            facts: [MemoryFact] = [],
            summary: String? = nil,
            recalled: [ChatRecall.Exchange] = [],
            timeZone: TimeZone = .current
        ) {
            self.question = question
            self.appLanguage = appLanguage
            self.noteLanguage = noteLanguage
            self.tier = tier
            self.windowTokens = windowTokens
            self.persona = persona
            self.project = project
            self.facts = facts
            self.summary = summary
            self.recalled = recalled
            self.timeZone = timeZone
        }
    }

    struct Output: Sendable, Equatable {
        /// The session's instructions.
        var system: String
        /// What goes with this message, or nil when there is nothing.
        var turnNote: String?
        /// Changes exactly when `system` changes, and is the same across
        /// launches: start a new session when it differs from the one the
        /// running session was started with.
        var signature: String
        /// Tokens of each part that is in the prompt.
        var costs: [Part: Int]
        /// Parts that were shortened or left out for lack of room, so a
        /// screen can say that the project's instructions are too long for
        /// this model.
        var cut: Set<Part>
        /// Pinned facts in `system`.
        var pinnedFactIds: [UUID]
        /// Facts in `turnNote`.
        var noteFactIds: [UUID]
        /// Chats the recalled exchanges in `turnNote` come from.
        var recalledConversationIds: [UUID]

        /// Every fact the model reads with this message: for "used 3
        /// memories" and `MemoryStore.markUsed`.
        var usedFactIds: [UUID] { pinnedFactIds + noteFactIds }
        var systemTokens: Int { MemoryText.tokenCost(system) }
        var turnNoteTokens: Int { turnNote.map(MemoryText.tokenCost) ?? 0 }

        /// `prompt` with the note: in front of it, or after it when a
        /// picture goes with the message (a note in front of a picture
        /// question leaks into the description, see `TurnContext.wrap`).
        ///
        /// Pass what `TurnContext.wrap` returned, so that its short note
        /// (language, date) stays next to the question.
        func prompt(for prompt: String, hasImage: Bool = false) -> String {
            guard let turnNote else { return prompt }
            return hasImage ? prompt + "\n\n" + turnNote : turnNote + "\n\n" + prompt
        }
    }

    // MARK: - Building

    static func build(
        _ input: Input,
        templates: PromptTemplates = .standard,
        embedder: MemoryEmbedder = .none
    ) -> Output {
        let budget = budget(for: input.tier, windowTokens: input.windowTokens)
        let language = input.noteLanguage
            ?? TurnContext.replyLanguage(for: input.question, appLanguage: input.appLanguage)
            ?? TurnContext.uiLanguage(input.appLanguage)
        let template = templates.template(tier: input.tier, language: language)
        let fill = PromptTemplate.fill
        let project = input.project
        let projectName = project.map { MemoryText.oneLine($0.name) } ?? ""
        let instructions = project?.instructions.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var costs: [Part: Int] = [:]
        var cut = Set<Part>()

        // System prompt.
        let opening = fill(template.opening, ["languageRule": input.appLanguage.modelInstruction])
        costs[.opening] = MemoryText.tokenCost(opening)
        var systemParts: [Part: String] = [:]
        var systemLeft = budget.systemTotal
        var pinnedIds: [UUID] = []
        var pinnedTaken = Set<UUID>()

        for part in systemOrder {
            switch part {
            case .projectInstructions:
                guard !instructions.isEmpty, !template.projectInstructions.isEmpty else { continue }
                let frame = fill(template.projectInstructions, ["project": projectName, "instructions": ""])
                let room = min(budget.projectInstructions, systemLeft) - MemoryText.tokenCost(frame)
                let clipped = MemoryText.clip(instructions, toTokens: max(0, room))
                if clipped.wasCut { cut.insert(.projectInstructions) }
                guard !clipped.text.isEmpty else { continue }
                systemParts[part] = fill(template.projectInstructions, ["project": projectName, "instructions": clipped.text])
            case .persona:
                let persona = input.persona.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !persona.isEmpty else { continue }
                let clipped = MemoryText.clip(persona, toTokens: max(0, min(budget.persona, systemLeft)))
                if clipped.wasCut { cut.insert(.persona) }
                guard !clipped.text.isEmpty else { continue }
                systemParts[part] = clipped.text
            case .pinnedFacts:
                let headers = MemoryText.tokenCost(template.pinnedHeader) + MemoryText.tokenCost(template.projectPinnedHeader)
                let room = max(0, min(budget.pinnedFacts, systemLeft) - headers)
                let pinned = MemorySelector.pinned(from: input.facts, projectId: project?.id, tokens: room)
                if pinned.overflow { cut.insert(.pinnedFacts) }
                guard !pinned.facts.isEmpty else { continue }
                pinnedIds = pinned.facts.map(\.id)
                pinnedTaken = Set(pinnedIds)
                var blocks: [String] = []
                let own = pinned.facts.filter { $0.projectId != nil }
                let global = pinned.facts.filter { $0.projectId == nil }
                if !own.isEmpty {
                    blocks.append(([fill(template.projectPinnedHeader, ["project": projectName])]
                        + own.map { fill(template.pinnedLine, ["fact": $0.text]) }).joined(separator: "\n"))
                }
                if !global.isEmpty {
                    blocks.append(([template.pinnedHeader]
                        + global.map { fill(template.pinnedLine, ["fact": $0.text]) }).joined(separator: "\n"))
                }
                systemParts[part] = blocks.joined(separator: "\n\n")
            case .projectDocuments:
                guard let names = project?.documentNames, !names.isEmpty, !template.projectDocuments.isEmpty else { continue }
                let quoted = names.map { "\"" + MemoryText.oneLine($0) + "\"" }.joined(separator: ", ")
                let text = fill(template.projectDocuments, ["documents": quoted])
                guard MemoryText.tokenCost(text) <= min(budget.projectDocuments, systemLeft) else {
                    cut.insert(.projectDocuments)
                    continue
                }
                systemParts[part] = text
            default:
                continue
            }
            if let text = systemParts[part] {
                costs[part] = MemoryText.tokenCost(text)
                systemLeft -= costs[part] ?? 0
            }
        }
        // In reading order, which is not the order of priority: persona
        // first, as it always was, then the project, then memory.
        let readingOrder: [Part] = [.persona, .projectInstructions, .projectDocuments, .pinnedFacts]
        let system = ([opening] + readingOrder.compactMap { systemParts[$0] }).joined(separator: "\n\n")

        // Turn note.
        var noteParts: [Part: String] = [:]
        var noteLeft = budget.noteTotal - MemoryText.tokenCost(template.noteOpen + template.noteClose)
        var noteFactIds: [UUID] = []
        var recalledIds: [UUID] = []

        for part in noteOrder {
            switch part {
            case .projectReminder:
                guard !instructions.isEmpty, !template.projectReminder.isEmpty else { continue }
                let frame = fill(template.projectReminder, ["project": projectName, "instructions": ""])
                let room = min(budget.projectReminder, noteLeft) - MemoryText.tokenCost(frame)
                let line = MemoryText.clip(MemoryText.oneLine(instructions), toTokens: max(0, room)).text
                guard !line.isEmpty else { continue }
                noteParts[part] = fill(template.projectReminder, ["project": projectName, "instructions": line])
            case .facts:
                // The headings cost room too, and are not the selector's
                // business.
                let room = min(budget.facts, noteLeft)
                let frames = MemoryText.tokenCost(fill(template.facts, ["facts": ""]))
                    + (project == nil ? 0 : MemoryText.tokenCost(fill(template.projectFacts, ["project": projectName, "facts": ""])))
                let limits = MemorySelector.Limits(
                    pinnedTokens: 0, relevantTokens: max(0, room - frames),
                    maxRelevant: budget.maxFacts, recentFill: budget.recentFacts)
                // A pinned fact that found no room in the system prompt can
                // still come along when it fits the question.
                let candidates = input.facts.filter { !pinnedTaken.contains($0.id) }
                var picked = MemorySelector.select(
                    for: input.question, from: candidates, projectId: project?.id, limits: limits, embedder: embedder
                ).relevant
                func list(_ facts: [MemoryFact]) -> String {
                    facts.map { fill(template.noteFactLine, ["fact": $0.text]) }.joined(separator: template.noteFactSeparator)
                }
                func written(_ facts: [MemoryFact]) -> String {
                    var blocks: [String] = []
                    let own = facts.filter { $0.projectId != nil }
                    let global = facts.filter { $0.projectId == nil }
                    if !own.isEmpty, !template.projectFacts.isEmpty {
                        blocks.append(fill(template.projectFacts, ["project": projectName, "facts": list(own)]))
                    }
                    if !global.isEmpty, !template.facts.isEmpty {
                        blocks.append(fill(template.facts, ["facts": list(global)]))
                    }
                    return blocks.map { ended($0, with: template.noteSentenceEnd) }.joined(separator: template.noteSeparator)
                }
                // The selector counts a fact as a list line; a template may
                // write it longer (in quotation marks). The least fitting
                // fact goes until the part is within its room.
                while !picked.isEmpty, MemoryText.tokenCost(written(picked)) > room { picked.removeLast() }
                let text = written(picked)
                guard !text.isEmpty else { continue }
                noteFactIds = picked.filter { $0.projectId == nil ? !template.facts.isEmpty : !template.projectFacts.isEmpty }.map(\.id)
                noteParts[part] = text
            case .summary:
                guard let summary = input.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty,
                      !template.summary.isEmpty else { continue }
                let frame = fill(template.summary, ["summary": ""])
                let room = min(budget.summary, noteLeft) - MemoryText.tokenCost(frame)
                let clipped = MemoryText.clip(summary, toTokens: max(0, room))
                if clipped.wasCut { cut.insert(.summary) }
                guard !clipped.text.isEmpty else { continue }
                noteParts[part] = fill(template.summary, ["summary": clipped.text])
            case .recall:
                guard !input.recalled.isEmpty, !template.recall.isEmpty, budget.maxRecalled > 0 else { continue }
                let block = ChatRecall.block(
                    for: Array(input.recalled.prefix(budget.maxRecalled)), template: template, language: language,
                    tokens: max(0, min(budget.recall, noteLeft)), timeZone: input.timeZone)
                if block.used.count < min(input.recalled.count, budget.maxRecalled) { cut.insert(.recall) }
                guard !block.text.isEmpty else { continue }
                recalledIds = block.used.map(\.conversationId)
                noteParts[part] = block.text
            default:
                continue
            }
            if let text = noteParts[part] {
                costs[part] = MemoryText.tokenCost(text)
                noteLeft -= costs[part] ?? 0
            }
        }
        var turnNote: String?
        let sections = noteOrder.compactMap { noteParts[$0] }.map { ended($0, with: template.noteSentenceEnd) }
        if !sections.isEmpty {
            turnNote = template.noteOpen + sections.joined(separator: template.noteSeparator) + template.noteClose
        }

        return Output(
            system: system, turnNote: turnNote, signature: signature(of: system), costs: costs, cut: cut,
            pinnedFactIds: pinnedIds, noteFactIds: noteFactIds, recalledConversationIds: recalledIds)
    }

    /// `text` closed with `mark` unless it already ends in a mark, with or
    /// without a closing quotation mark after it.
    private static func ended(_ text: String, with mark: String) -> String {
        let core = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"”“»」』’)） "))
        guard !mark.isEmpty, let last = core.last, !".!?。！？…:：".contains(last) else { return text }
        return text + mark
    }

    /// A fingerprint of the system prompt that is the same in every launch
    /// (FNV-1a; `hashValue` is seeded per process).
    static func signature(of system: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in system.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    // MARK: - Prompts the app sends by itself

    /// A conversation turn, for the two prompts below and for
    /// `ChatContextStore`.
    struct Turn: Sendable, Equatable {
        var id: UUID
        var role: MessageRole
        var text: String

        init(id: UUID = UUID(), role: MessageRole, text: String) {
            self.id = id
            self.role = role
            self.text = text
        }
    }

    /// The prompt that asks a model to summarise `turns`, continuing
    /// `previous` when there is one.
    ///
    /// - Parameter transcriptTokens: room for the turns. Each is cut to an
    ///   equal share of it, so that every turn is represented rather than
    ///   the first ones in full and the rest not at all.
    static func summaryPrompt(
        previous: String?,
        turns: [Turn],
        language: AppLanguage,
        tier: Tier,
        maxWords: Int,
        transcriptTokens: Int,
        templates: PromptTemplates = .standard
    ) -> String {
        let template = templates.template(tier: tier, language: TurnContext.uiLanguage(language))
        let previousBlock = previous.flatMap { $0.isEmpty ? nil : PromptTemplate.fill(template.summarizePrevious, ["summary": $0]) } ?? ""
        return PromptTemplate.fill(template.summarize, [
            "words": String(maxWords),
            "languageRule": languageRule(language, template),
            "previous": previousBlock,
            "transcript": transcript(turns, template: template, tokens: transcriptTokens),
        ])
    }

    /// The prompt for "what should I remember from this chat?". Read the
    /// answer with `MemoryExtractor.candidates(fromModelAnswer:known:)`.
    static func memoryReviewPrompt(
        turns: [Turn],
        known: [String],
        language: AppLanguage,
        tier: Tier,
        maxFacts: Int = 5,
        transcriptTokens: Int = 1200,
        templates: PromptTemplates = .standard
    ) -> String {
        let template = templates.template(tier: tier, language: TurnContext.uiLanguage(language))
        // The user's own messages are where facts about them are; the
        // answers only cost room and tempt the model to list its own words.
        let own = turns.filter { $0.role == .user }
        let knownBlock = known.isEmpty ? "" : PromptTemplate.fill(
            template.memoryReviewKnown, ["facts": known.prefix(20).map { "- " + $0 }.joined(separator: "\n")])
        return PromptTemplate.fill(template.memoryReview, [
            "count": String(maxFacts),
            "languageRule": languageRule(language, template),
            "known": knownBlock,
            "transcript": transcript(own, template: template, tokens: transcriptTokens),
        ])
    }

    private static func languageRule(_ language: AppLanguage, _ template: PromptTemplate) -> String {
        language == .automatic
            ? template.writeInSameLanguage
            : PromptTemplate.fill(template.writeIn, ["language": language.englishName])
    }

    private static func transcript(_ turns: [Turn], template: PromptTemplate, tokens: Int) -> String {
        let spoken = turns.filter { $0.role == .user || $0.role == .assistant }
        guard !spoken.isEmpty else { return "" }
        let share = max(30, tokens / spoken.count)
        return spoken.map { turn in
            let text = MemoryText.clip(MemoryText.oneLine(turn.text), toTokens: share).text
            return PromptTemplate.fill(turn.role == .user ? template.transcriptUser : template.transcriptAssistant, ["text": text])
        }.joined(separator: "\n")
    }

    // MARK: - From the app's stores

    /// The input for a message in the running app: the persona (the
    /// project's own when it has one, else the selected one), the project's
    /// instructions and document names, and the facts the chat may use.
    ///
    /// - Parameter folder: the conversation's folder, when it is in one.
    @MainActor
    static func liveInput(
        question: String,
        appLanguage: AppLanguage,
        model: AIModel?,
        windowTokens: Int,
        folder: (id: UUID, name: String)?,
        summary: String? = nil,
        recalled: [ChatRecall.Exchange] = [],
        memory: MemoryStore? = nil,
        projects: ProjectStore? = nil,
        personas: PersonaStore? = nil
    ) -> Input {
        // Nil is the app's own store. Not a default value: this type is
        // not on the main actor, and a default is evaluated outside it.
        let memory = memory ?? .shared
        let projects = projects ?? .shared
        let personas = personas ?? .shared
        var project: Project?
        var persona = personas.activeInstructions
        if let folder {
            let settings = projects.settings(for: folder.id)
            project = Project(id: folder.id, name: folder.name, instructions: settings.instructions,
                              documentNames: settings.documents.map(\.name))
            if let own = projects.persona(for: folder.id, among: personas.all) {
                persona = own.instructions
            }
        }
        return Input(
            question: question, appLanguage: appLanguage, tier: Tier.tier(for: model), windowTokens: windowTokens,
            persona: persona, project: project, facts: memory.factsVisible(inProject: folder?.id),
            summary: summary, recalled: recalled)
    }
}
