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
//  - `system`: what the session is told (opening, language, persona,
//    project instructions, the user's facts, exchanges from earlier chats
//    that fit the question, the summary of older turns). A `ChatSession`
//    gets its instructions once and keeps them, so the chat rebuilds the
//    session when `signature` changes: a fact was saved, the project's
//    instructions were edited, older turns were summarised, or other
//    exchanges from earlier chats came along.
//  - `turnNote`: different for every message (the project's instructions
//    once more, because every model measured loses sight of the system
//    prompt; facts picked for the question when there are too many for the
//    system prompt; for a request for a text of the model's own, that the
//    user's notes and files are not part of it). It goes in front of the
//    question.
//
//  Where each part stands, and its words, are the ones measured in
//  `evals/RESULTS.md`. Pure: everything comes in through `Input`, nothing
//  is read from a store, so the same input gives the same prompt and all of
//  it can be tested (and run on a Mac against the real models, see
//  `evals/README.md`). `liveInput` (PromptBuilder+Live.swift) gathers the
//  input from the app's stores; the wording is in
//  `PromptBuilderTemplates.swift`; how a turn is put together around the
//  note is in `PromptBuilderTurn.swift`.
//

import Foundation

nonisolated enum PromptBuilder {

    // MARK: - Tiers and budgets

    /// How much prompt a model can make use of.
    enum Tier: String, Sendable, CaseIterable {
        /// The 0.8B models (`AIModel.prefersCompactPrompt`): the short
        /// opening, and the people guard in front of them.
        case compact
        /// Everything else that runs on a phone, and Apple Intelligence.
        case standard
        /// The 9B models and the Mac models.
        case large

        /// The tier of a model of `sizeBytes` with this Hugging Face id
        /// (nil for Apple Intelligence). The same rule as
        /// `AIModel.prefersCompactPrompt` and `AIModel.isMacClass`, on
        /// plain values so that it runs outside the app.
        static func tier(sizeBytes: Int64, huggingFaceId: String?, isMacClass: Bool = false) -> Tier {
            if sizeBytes < 1_100_000_000, (huggingFaceId ?? "").localizedCaseInsensitiveContains("qwen3.5") { return .compact }
            if isMacClass || sizeBytes >= 5_000_000_000 { return .large }
            return .standard
        }
    }

    /// The parts of a prompt, for costs and for what had to be cut.
    enum Part: String, Sendable, CaseIterable {
        case opening, persona, projectInstructions, projectDocuments, pinnedFacts, summary
        case projectReminder, facts, recall
        /// The line that keeps the chat's knowledge out of a request for
        /// a new text (`PromptTemplate.newTextNote`).
        case newText
    }

    /// Token limits. Each part has its own, and the parts of the system
    /// prompt and of the note share a total; when the total runs out, the
    /// parts are served in the order of `systemOrder` and `noteOrder`.
    struct Budget: Sendable, Equatable {
        var persona: Int
        var projectInstructions: Int
        var projectDocuments: Int
        /// For the facts in the system prompt, pinned or not.
        var pinnedFacts: Int
        var summary: Int
        /// For everything in the system prompt after the opening.
        var systemTotal: Int

        var projectReminder: Int
        var facts: Int
        var recall: Int
        /// For the whole note.
        var noteTotal: Int

        /// At most this many facts picked for a question, in the note.
        var maxFacts: Int
        /// See `MemorySelector.Limits.recentFill`.
        var recentFacts: Int
        var maxRecalled: Int
        /// While the chat may use no more facts than this (and they fit
        /// `pinnedFacts`), all of them stand in the system prompt, as in
        /// the measurement: 8 facts there were used when needed 10 times
        /// of 10 and left alone otherwise. With more, only the pinned ones
        /// stay and the rest are picked for each question.
        var standingFacts: Int
        /// Exchanges from earlier chats stand in the system prompt, not in
        /// the note. Measured with this code on the 2B model (four
        /// questions about an earlier chat, three seeds): in the system
        /// prompt the exchange was used 11 times of 12, in front of the
        /// question 7 of 12 ("Ich weiß nicht, wer dein neuer Vermieter
        /// heißt", with his name two lines above). The price is a new
        /// session on the turns where the exchanges change.
        var recallInSystem: Bool
        /// For what the user said in the turns the summary stands for,
        /// word for word (`Input.said`), on top of `summary`.
        var said = 0
    }

    /// What is served first when the system prompt is short of room. The
    /// project's instructions outrank what the app remembers, and what the
    /// conversation was about outranks a list of file names.
    static let systemOrder: [Part] = [.projectInstructions, .persona, .pinnedFacts, .summary, .recall, .projectDocuments]
    /// The same for the note: the project, then memory, then other
    /// conversations (when a tier keeps those in the note, see
    /// `Budget.recallInSystem`), and last, next to the request it is
    /// about, the line for a request for a new text.
    static let noteOrder: [Part] = [.projectReminder, .facts, .recall, .newText]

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
            // One exchange from another chat at most, and only when the
            // user switched "Use earlier chats" on for this model: an old
            // question next to the new one is what the smallest models are
            // most likely to answer instead.
            budget = Budget(persona: 160, projectInstructions: 220, projectDocuments: 120, pinnedFacts: 170, summary: 110,
                            systemTotal: 520,
                            projectReminder: 120, facts: 90, recall: 110, noteTotal: 260,
                            maxFacts: 3, recentFacts: 0, maxRecalled: 1, standingFacts: 8, recallInSystem: true)
        case .standard:
            budget = Budget(persona: 400, projectInstructions: 700, projectDocuments: 200, pinnedFacts: 260, summary: 320,
                            systemTotal: 1500,
                            projectReminder: 220, facts: 220, recall: 360, noteTotal: 800,
                            maxFacts: 6, recentFacts: 0, maxRecalled: 2, standingFacts: 8, recallInSystem: true)
        case .large:
            budget = Budget(persona: 800, projectInstructions: 1600, projectDocuments: 320, pinnedFacts: 450, summary: 600,
                            systemTotal: 3200,
                            projectReminder: 400, facts: 450, recall: 800, noteTotal: 1700,
                            maxFacts: 10, recentFacts: 3, maxRecalled: 3, standingFacts: 12, recallInSystem: true)
        }
        // What the chat's store keeps of the user's statements, and the
        // heading over them. With less room here than there (150 against
        // 170 on the smallest tier) the list was cut again, from the
        // middle and without a look at what a line says: in a German chat
        // of 43 turns the decision of turn 4 went, and asked for it at
        // turn 42 the 0.8B did not know it (`evals/RESULTS.md`).
        budget.said = ChatContextStore.saidTokens(windowTokens: windowTokens) + 30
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
        /// How each of those documents begins (its first lines), in the
        /// order of `documentNames`; empty when the caller has not read
        /// them. With them, the list of files in the system prompt says
        /// what each file is (`PromptTemplate.projectDocuments`).
        var documentOpenings: [String]

        init(id: UUID, name: String, instructions: String = "", documentNames: [String] = [],
             documentOpenings: [String] = []) {
            self.id = id
            self.name = name
            self.instructions = instructions
            self.documentNames = documentNames
            self.documentOpenings = documentOpenings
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
        /// What the user said in those turns, in their own words
        /// (`ChatContextStore.State.said`).
        var said: [String] = []
        /// From `ChatRecall`, best first.
        var recalled: [ChatRecall.Exchange]
        /// Where they go: the system prompt or the note. Nil is the
        /// tier's own (`Budget.recallInSystem`); set for measuring.
        var recallInSystem: Bool?
        /// For the dates of recalled chats.
        var timeZone: TimeZone
        /// Online lookup is switched on in Settings: the opening then says
        /// that the app may put a text it looked up into the message
        /// (`AssistantPrompt.opening`). Off, as the app ships.
        var onlineLookup = false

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
        /// Facts in `system`: the pinned ones, and all of them while they
        /// are few (`Budget.standingFacts`).
        var pinnedFactIds: [UUID]
        /// Facts in `turnNote`.
        var noteFactIds: [UUID]
        /// Of the facts the model reads with this message, the ones that
        /// have to do with the question, best first: for "used 3 memories"
        /// and `MemoryStore.markUsed`. Every fact of the note is one; of
        /// the facts in the system prompt, the ones `MemorySelector` would
        /// have picked for the question. (All eight of a user's facts are
        /// in the system prompt of every chat; "used 8 memories" under the
        /// boiling point of water would be true and useless.)
        var relevantFactIds: [UUID]
        /// Chats the recalled exchanges in the prompt come from.
        var recalledConversationIds: [UUID]
        /// The project's instructions are in the prompt.
        var hasProjectInstructions: Bool

        /// Every fact the model reads with this message.
        var usedFactIds: [UUID] { pinnedFactIds + noteFactIds }
        var systemTokens: Int { MemoryText.tokenCost(system) }
        var turnNoteTokens: Int { turnNote.map(MemoryText.tokenCost) ?? 0 }

        /// `prompt` with the note: in front of it, or after it when a
        /// picture goes with the message (a note in front of a picture
        /// question leaks into the description, see `TurnContext.wrap`).
        ///
        /// The chat does not call this: it puts `TurnContext`'s own short
        /// note first, then this one, as it was measured (`TurnPrompt`).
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
        var template = templates.template(tier: input.tier, language: language)
        let fill = PromptTemplate.fill
        let speakers = PromptTemplates.speakers(in: language)
        template.recallLine = fill(template.recallLine, ["user": speakers.user, "assistant": speakers.assistant])
        let project = input.project
        let projectName = project.map { MemoryText.oneLine($0.name) } ?? ""
        let instructions = project?.instructions.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let scope = input.facts.filter { $0.projectId == nil || $0.projectId == project?.id }

        var costs: [Part: Int] = [:]
        var cut = Set<Part>()

        // System prompt.
        let opening = AssistantPrompt.opening(
            fill(template.opening, ["languageRule": input.appLanguage.modelInstruction]), onlineLookup: input.onlineLookup)
        costs[.opening] = MemoryText.tokenCost(opening)
        var systemParts: [Part: String] = [:]
        var systemLeft = budget.systemTotal
        var standing: [MemoryFact] = []
        var instructionsInSystem = false
        var recalledIds: [UUID] = []
        let recallInSystem = input.recallInSystem ?? budget.recallInSystem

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
                instructionsInSystem = true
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
                let pinned = MemorySelector.pinned(from: scope, projectId: project?.id, tokens: room)
                if pinned.overflow { cut.insert(.pinnedFacts) }
                standing = pinned.facts
                // Few facts: all of them, in the order they were saved.
                // All or none of the unpinned ones, and decided by what
                // the facts are, not by when one was last used: the system
                // prompt must stay the same from turn to turn.
                let unpinned = scope.filter { !$0.isPinned }
                let unpinnedCost = unpinned.reduce(0) { $0 + MemorySelector.cost(of: $1) }
                if !pinned.overflow, !unpinned.isEmpty, scope.count <= budget.standingFacts,
                   pinned.tokens + unpinnedCost <= room {
                    standing = (pinned.facts + unpinned).sorted {
                        $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id.uuidString < $1.id.uuidString
                    }
                }
                guard !standing.isEmpty else { continue }
                var blocks: [String] = []
                let own = standing.filter { $0.projectId != nil }
                let global = standing.filter { $0.projectId == nil }
                if !own.isEmpty {
                    blocks.append(([fill(template.projectPinnedHeader, ["project": projectName])]
                        + own.map { fill(template.pinnedLine, ["fact": $0.text]) }).joined(separator: "\n"))
                }
                if !global.isEmpty {
                    blocks.append(([template.pinnedHeader]
                        + global.map { fill(template.pinnedLine, ["fact": $0.text]) }).joined(separator: "\n"))
                }
                systemParts[part] = blocks.joined(separator: "\n\n")
            case .summary:
                let summary = input.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let said = input.said.map(MemoryText.oneLine).filter { !$0.isEmpty }
                var room = systemLeft
                // The user's own sentences are served first, being exact,
                // and stand last, next to the conversation that follows.
                var saidBlock = ""
                if !said.isEmpty, !template.said.isEmpty {
                    var lines = said.map { fill(template.saidLine, ["statement": $0]) }
                    func written() -> String { fill(template.said, ["statements": lines.joined(separator: "\n")]) }
                    while lines.count > 1, MemoryText.tokenCost(written()) > min(budget.said, room) {
                        lines.remove(at: lines.count / 2)
                        cut.insert(.summary)
                    }
                    if MemoryText.tokenCost(written()) <= min(budget.said, room) {
                        saidBlock = written()
                        room -= MemoryText.tokenCost(saidBlock)
                    } else {
                        cut.insert(.summary)
                    }
                }
                var summaryBlock = ""
                if !summary.isEmpty, !template.summary.isEmpty {
                    let frame = fill(template.summary, ["summary": ""])
                    let clipped = MemoryText.clip(summary, toTokens: max(0, min(budget.summary, room) - MemoryText.tokenCost(frame)))
                    if clipped.wasCut { cut.insert(.summary) }
                    if !clipped.text.isEmpty { summaryBlock = fill(template.summary, ["summary": clipped.text]) }
                }
                let text = [summaryBlock, saidBlock].filter { !$0.isEmpty }.joined(separator: "\n\n")
                guard !text.isEmpty else { continue }
                systemParts[part] = text
            case .recall:
                guard recallInSystem, !input.recalled.isEmpty, !template.recallInSystem.isEmpty, budget.maxRecalled > 0 else { continue }
                var framed = template
                framed.recall = template.recallInSystem
                let block = ChatRecall.block(
                    for: Array(input.recalled.prefix(budget.maxRecalled)), template: framed, language: language,
                    tokens: max(0, min(budget.recall, systemLeft)), timeZone: input.timeZone)
                if block.used.count < min(input.recalled.count, budget.maxRecalled) { cut.insert(.recall) }
                guard !block.text.isEmpty else { continue }
                recalledIds = block.used.map(\.conversationId)
                systemParts[part] = block.text
            case .projectDocuments:
                guard let names = project?.documentNames, !names.isEmpty, !template.projectDocuments.isEmpty else { continue }
                let room = min(budget.projectDocuments, systemLeft)
                let openings = project?.documentOpenings ?? []
                let frame = MemoryText.tokenCost(fill(template.projectDocuments, ["documents": ""]))
                func quoted(_ name: String) -> String { "\"" + MemoryText.oneLine(name) + "\"" }
                var text = ""
                // A line for each file: its name and how it begins, every
                // opening cut to an equal share of the room. Where the
                // names alone leave no room for that, the names; and
                // where not even they fit, as many of them as do.
                if openings.count == names.count, openings.contains(where: { !$0.isEmpty }) {
                    let nameCost = names.reduce(0) { $0 + MemoryText.tokenCost("- " + quoted($1) + ": ") + 1 }
                    let share = (room - frame - nameCost) / names.count
                    if share >= 6 {
                        let lines = zip(names, openings).map { name, opening -> String in
                            let start = MemoryText.clip(MemoryText.oneLine(opening), toTokens: share).text
                            return "- " + quoted(name) + (start.isEmpty ? "" : ": " + start)
                        }
                        text = fill(template.projectDocuments, ["documents": lines.joined(separator: "\n")])
                    }
                }
                if text.isEmpty || MemoryText.tokenCost(text) > room {
                    var listed = names.map(quoted)
                    text = fill(template.projectDocuments, ["documents": listed.joined(separator: ", ")])
                    while listed.count > 1, MemoryText.tokenCost(text) > room {
                        listed.removeLast()
                        cut.insert(.projectDocuments)
                        text = fill(template.projectDocuments, ["documents": listed.joined(separator: ", ")])
                    }
                }
                guard MemoryText.tokenCost(text) <= room else {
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
        // first, as it always was, then the project, then memory, then
        // earlier chats, then what this conversation has been about so far.
        let readingOrder: [Part] = [.persona, .projectInstructions, .projectDocuments, .pinnedFacts, .recall, .summary]
        let system = ([opening] + readingOrder.compactMap { systemParts[$0] }).joined(separator: "\n\n")
        let standingIds = Set(standing.map(\.id))
        // Which of the facts in the system prompt the question is about.
        let relevantStanding = MemorySelector.ranked(standing, for: input.question, projectId: project?.id, embedder: embedder)

        // Turn note.
        var noteParts: [Part: String] = [:]
        var noteLeft = budget.noteTotal - MemoryText.tokenCost(template.noteOpen + template.noteClose)
        var noteFacts: [MemoryFact] = []
        var instructionsInNote = false

        for part in noteOrder {
            switch part {
            case .projectReminder:
                guard !instructions.isEmpty, !template.projectReminder.isEmpty else { continue }
                let frame = fill(template.projectReminder, ["project": projectName, "instructions": ""])
                let room = min(budget.projectReminder, noteLeft) - MemoryText.tokenCost(frame)
                let line = MemoryText.clip(MemoryText.oneLine(instructions), toTokens: max(0, room)).text
                guard !line.isEmpty else { continue }
                noteParts[part] = fill(template.projectReminder, ["project": projectName, "instructions": line])
                instructionsInNote = true
            case .facts:
                // Only what is not in the system prompt already: with few
                // facts that is nothing, and the note has no facts at all.
                let candidates = scope.filter { !standingIds.contains($0.id) }
                guard !candidates.isEmpty else { continue }
                // The frames cost room too, and are not the selector's
                // business.
                let room = min(budget.facts, noteLeft)
                let frames = MemoryText.tokenCost(fill(template.facts, ["facts": ""]))
                    + (project == nil ? 0 : MemoryText.tokenCost(fill(template.projectFacts, ["project": projectName, "facts": ""])))
                let limits = MemorySelector.Limits(
                    pinnedTokens: 0, relevantTokens: max(0, room - frames),
                    maxRelevant: budget.maxFacts, recentFill: budget.recentFacts)
                var picked = MemorySelector.select(
                    for: input.question, from: candidates.map { fact in
                        // A pinned fact that found no room in the system
                        // prompt can still come along when it fits the
                        // question; the selector would set it aside.
                        var fact = fact
                        fact.isPinned = false
                        return fact
                    }, projectId: project?.id, limits: limits, embedder: embedder
                ).relevant
                func list(_ facts: [MemoryFact]) -> String {
                    facts.map { ended(fill(template.noteFactLine, ["fact": $0.text]), with: template.noteSentenceEnd) }
                        .joined(separator: template.noteFactSeparator)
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
                    return blocks.joined(separator: template.noteSeparator)
                }
                // The selector counts a fact as a list line; a template may
                // write it longer. The least fitting fact goes until the
                // part is within its room.
                while !picked.isEmpty, MemoryText.tokenCost(written(picked)) > room { picked.removeLast() }
                let text = written(picked)
                guard !text.isEmpty else { continue }
                noteFacts = picked.filter { $0.projectId == nil ? !template.facts.isEmpty : !template.projectFacts.isEmpty }
                noteParts[part] = text
            case .recall:
                guard !recallInSystem, !input.recalled.isEmpty, !template.recall.isEmpty, budget.maxRecalled > 0 else { continue }
                let block = ChatRecall.block(
                    for: Array(input.recalled.prefix(budget.maxRecalled)), template: template, language: language,
                    tokens: max(0, min(budget.recall, noteLeft)), timeZone: input.timeZone)
                if block.used.count < min(input.recalled.count, budget.maxRecalled) { cut.insert(.recall) }
                guard !block.text.isEmpty else { continue }
                recalledIds = block.used.map(\.conversationId)
                noteParts[part] = block.text
            case .newText:
                // "Describe a morning walk along the harbour" in a
                // project's chat: a text of the model's own, with the
                // project's notes and its list of files two paragraphs
                // up. Said here that it is the model's to write, but only
                // where there is something to keep out, and not when the
                // request is about one of the facts ("Write a poem for my
                // sister's birthday" with the sister among them).
                //
                // In a project only. Outside one, with nothing but the
                // user's remembered facts in the system prompt, the line
                // did harm on the 2B model: without it 7 of 8 such
                // requests came back without a fact in them, with it 3
                // and 4 of 8 (it named the cat of a limerick after the
                // user's dog).
                guard !template.newTextNote.isEmpty, let project, TurnContext.asksForNewText(input.question) else { continue }
                guard !standing.isEmpty || !project.documentNames.isEmpty else { continue }
                guard relevantStanding.isEmpty, noteFacts.isEmpty, recalledIds.isEmpty else { continue }
                guard MemoryText.tokenCost(template.newTextNote) <= noteLeft else { continue }
                noteParts[part] = template.newTextNote
            default:
                continue
            }
            if let text = noteParts[part] {
                costs[part] = MemoryText.tokenCost(text)
                noteLeft -= costs[part] ?? 0
            }
        }
        var turnNote: String?
        let sections = noteOrder.compactMap { noteParts[$0] }
        if !sections.isEmpty {
            turnNote = template.noteOpen + sections.joined(separator: template.noteSeparator) + template.noteClose
        }

        // Which of the facts in front of the model the question is about.
        let relevant = noteFacts.map(\.id) + relevantStanding.map(\.id)

        return Output(
            system: system, turnNote: turnNote, signature: signature(of: system), costs: costs, cut: cut,
            pinnedFactIds: standing.map(\.id), noteFactIds: noteFacts.map(\.id), relevantFactIds: relevant,
            recalledConversationIds: recalledIds, hasProjectInstructions: instructionsInSystem || instructionsInNote)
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
    /// `previous` when there is one. Sent with `AssistantPrompt.summarizer`
    /// as the system prompt.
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

    /// A model's summary as the one paragraph `ChatContextStore` keeps:
    /// the bullet points it was asked for become sentences. Joined as
    /// they came, "- Flight on 9 May" and "- Leaves at 7:15" read "Flight
    /// on 9 May Leaves at 7:15", and the date ran into the time.
    static func summaryParagraph(fromModelAnswer answer: String) -> String {
        answer.components(separatedBy: .newlines)
            .map { line -> String in
                line.replacingOccurrences(of: #"^\s*(?:[-*•+]|\d+[.)])\s+"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
            .map { ended($0, with: ".") }
            .joined(separator: " ")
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
}
