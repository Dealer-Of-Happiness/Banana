//
//  TurnPromptLive.swift
//  AIGoodbye
//
//  One turn of a chat as the model gets it, put together from the app's
//  stores: the session's instructions and the prompt of the message. The
//  chat's send path builds every turn here (`ChatViewModel.perform`), and
//  so does "Preview what the AI reads" on a project's screen
//  (`ProjectPromptPreview`). One function, called by both: the preview was
//  first written as a description of the prompt, and when the layout of
//  the prompt changed it went on describing the old one.
//
//  `PromptBuilder`, `TurnPrompt` and `TurnContext` stay pure and are the
//  ones the Mac evaluation harness compiles; this file is what connects
//  them to `MemoryStore`, `ProjectStore`, `PersonaStore` and
//  `DocumentIndex`.
//

import Foundation

/// What a model is given for one message of a chat.
@MainActor
struct LiveTurn {
    /// What the builder was given: the persona, the project, the facts.
    let input: PromptBuilder.Input
    /// The session's instructions, the note for this message and what is
    /// in them (`PromptBuilder.build`).
    let built: PromptBuilder.Output

    /// The session's instructions (the system prompt).
    var system: String { built.system }

    /// The turn for `question` in a chat of `folder` (nil outside any
    /// project), answered by `model`.
    ///
    /// - Parameters:
    ///   - windowTokens: `LiveTurn.windowTokens(for:requested:)`.
    ///   - summary: of the chat's older turns (`ChatContextStore`).
    ///   - said: what the user said in those turns, in their own words.
    ///   - recalled: exchanges from earlier chats (`ChatRecall`).
    ///   - onlineLookup: whether Online lookup is on; nil reads the switch.
    ///   - fileOpenings: `fileOpenings(of:)` for the chat's project.
    ///   - memory, projects, personas: nil is the app's own store; tests
    ///     pass theirs.
    static func make(
        question: String,
        appLanguage: AppLanguage,
        model: AIModel?,
        windowTokens: Int,
        folder: (id: UUID, name: String)?,
        summary: String? = nil,
        said: [String] = [],
        recalled: [ChatRecall.Exchange] = [],
        onlineLookup: Bool? = nil,
        fileOpenings: [UUID: String] = [:],
        memory: MemoryStore? = nil,
        projects: ProjectStore? = nil,
        personas: PersonaStore? = nil
    ) -> LiveTurn {
        var input = PromptBuilder.liveInput(
            question: question, appLanguage: appLanguage, model: model, windowTokens: windowTokens,
            folder: folder, summary: summary, recalled: recalled, onlineLookup: onlineLookup,
            fileOpenings: fileOpenings, memory: memory, projects: projects, personas: personas)
        input.said = said
        return LiveTurn(input: input, built: PromptBuilder.build(input))
    }

    /// The prompt the model receives for this message: `body` with the
    /// app's two notes (see `TurnPrompt.assemble`).
    ///
    /// - Parameters:
    ///   - body: `TurnPrompt.body`: the question with its document
    ///     passages, or a grounded prompt (`OnlineLookup.groundedPrompt`).
    ///   - people: what the people guard found out, on the smallest models.
    ///   - pictureFollowUp: no picture with this message, but one earlier
    ///     in the chat that the question is about.
    ///   - toolFact: what a tool worked out for a part of the message.
    func prompt(
        body: String,
        people: PeopleGuard.Outcome = PeopleGuard.Outcome(),
        hasImage: Bool = false,
        pictureFollowUp: Bool = false,
        toolFact: String? = nil,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        TurnPrompt.assemble(
            body: body,
            question: input.question,
            appLanguage: input.appLanguage,
            built: built,
            personKnown: people.personKnown,
            introducedName: people.introducedName,
            noNamedPerson: people.noNamedPerson,
            hasImage: hasImage,
            pictureFollowUp: pictureFollowUp,
            toolFact: toolFact,
            onlineLookup: input.onlineLookup,
            now: now,
            timeZone: timeZone
        )
    }

    /// How the files of a project begin, by document id, for the list of
    /// files in the system prompt (`ProjectFileList`). Read from the
    /// stored documents once and kept: a document's text never changes
    /// under its id.
    static func fileOpenings(of folderId: UUID?, projects: ProjectStore? = nil) async -> [UUID: String] {
        var result: [UUID: String] = [:]
        for id in (projects ?? .shared).documentIds(for: folderId) {
            if let known = openingCache[id] {
                result[id] = known
            } else if let text = await DocumentIndex.shared.fullText(for: id) {
                let opening = ProjectFileList.opening(of: text)
                openingCache[id] = opening
                result[id] = opening
            }
        }
        // No more than the project's files of the moment are kept for
        // long: a deleted document's opening is text of the user's too.
        if openingCache.count > 64 { openingCache = result }
        return result
    }

    private static var openingCache: [UUID: String] = [:]

    /// The window a chat gives `model`: what its memory allows for a
    /// downloaded model (the Settings value, capped by what its cache may
    /// cost on this device), the fixed 4,096 tokens of Apple Intelligence
    /// for instructions, transcript and answer together.
    static func windowTokens(for model: AIModel, requested: Int) -> Int {
        model.backend == .appleIntelligence
            ? AppleIntelligenceService.contextWindowTokens
            : MLXService.effectiveContextWindow(for: model, requested: requested)
    }
}
