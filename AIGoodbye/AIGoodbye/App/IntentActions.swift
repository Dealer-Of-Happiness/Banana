//
//  IntentActions.swift
//  AIGoodbye
//
//  What Siri and Shortcuts can do with the app's content: open a chat, a
//  project, a recording or a library document; start a chat with a prompt;
//  search the chats; save a note to memory or to a project.
//
//  Each intent is a thin shell. What it decides (what to say when the text
//  was too long, when the app is locked, when the thing is gone) is in a
//  plain type beside it, which the tests run on stores of their own.
//

import AppIntents
import Foundation

// MARK: - Open

/// "Open my chat ...": also what a tapped Spotlight result of a chat runs.
struct OpenChatIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Chat"
    static let description = IntentDescription("Opens a chat in AiGoodbye.")
    static let openAppWhenRun = true

    @Parameter(title: "Chat", requestValueDialog: "Which chat?")
    var target: ChatEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$target)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // Kept until the user can see it: behind the Face ID lock the
        // app opens on its lock screen, and the chat after the unlock.
        SystemOpen.shared.request(.item(.chat(target.id)))
        return .result()
    }
}

struct OpenProjectIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Project"
    static let description = IntentDescription("Opens a project in AiGoodbye.")
    static let openAppWhenRun = true

    @Parameter(title: "Project", requestValueDialog: "Which project?")
    var target: ProjectEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$target)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        SystemOpen.shared.request(.item(.project(target.id)))
        return .result()
    }
}

struct OpenRecordingIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Recording"
    static let description = IntentDescription("Opens a recording in AiGoodbye.")
    static let openAppWhenRun = true

    @Parameter(title: "Recording", requestValueDialog: "Which recording?")
    var target: RecordingEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$target)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        SystemOpen.shared.request(.item(.recording(target.id)))
        return .result()
    }
}

struct OpenLibraryDocumentIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Library Document"
    static let description = IntentDescription("Opens the Knowledge Library in AiGoodbye, where the document is kept.")
    static let openAppWhenRun = true

    @Parameter(title: "Document", requestValueDialog: "Which document?")
    var target: LibraryDocumentEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$target)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        SystemOpen.shared.request(.item(.document(target.id)))
        return .result()
    }
}

/// The text of a library document, for a shortcut that goes on to
/// summarize or translate it.
struct GetLibraryDocumentTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Library Document Text"
    static let description = IntentDescription("Returns the text of a document in the AiGoodbye Knowledge Library.")

    @Parameter(title: "Document", requestValueDialog: "Which document?")
    var document: LibraryDocumentEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Get the text of \(\.$document)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let content = await SystemContent.current()
        let found = try IntentLookup.document(document.id, in: content)
        guard let text = await content.documentText(found.id), !text.isEmpty else {
            throw IntentFailure.documentNotFound
        }
        return .result(value: text)
    }
}

// MARK: - Ask, with a project, a persona or a model

/// What an "Ask AiGoodbye" request comes to, once the project, persona and
/// model it names have been looked up.
nonisolated struct AskSetup: Equatable, Sendable {
    /// The session's system prompt; nil is the plain assistant.
    var instructions: String?
    /// What goes in front of the question: the project's notes that fit
    /// it when there are too many for the system prompt, and for the
    /// smallest models the project's instructions (`PromptBuilder`).
    var turnNote: String?
    var folderId: UUID?
    var personaId: UUID?
    var modelId: String?

    /// Nothing but a question.
    var isPlain: Bool { folderId == nil && personaId == nil && modelId == nil }

    /// What the model is sent for `question`.
    func prompt(for question: String) -> String {
        guard let turnNote else { return question }
        return turnNote + "\n\n" + question
    }

    /// - Throws: `IntentFailure` when the app is locked, or the project
    ///   or model that was named is not there.
    @MainActor
    static func make(
        question: String, project: UUID?, persona: UUID?, model: ModelEntity?, in content: SystemContent
    ) throws -> AskSetup {
        guard project != nil || persona != nil || model != nil else { return AskSetup() }
        // A project's instructions and notes are the user's content.
        guard content.exposure.allowsReading else { throw IntentFailure.locked }

        let folder = try project.map { try IntentLookup.folder($0, in: content) }
        let chosen = persona.flatMap { IntentLookup.persona($0, in: content) }
        if let model, !content.models.contains(where: { $0.id == model.id }) {
            throw IntentFailure.modelNotReady(model.name)
        }
        var setup = AskSetup(folderId: folder?.id, personaId: chosen?.id, modelId: model?.id)
        guard folder != nil || chosen != nil else { return setup }

        // The prompt the chat would build for a message in that project,
        // with two differences. The persona asked for wins over the
        // project's own; the one selected in the app is not used, as it
        // never is outside the app. And of the remembered facts only the
        // project's own are given: the user named the project, not
        // everything the app knows about them.
        let personaText = chosen?.instructions
            ?? folder.flatMap { content.projects.persona(for: $0.id, among: content.personas.all)?.instructions }
            ?? ""
        let answering = model.flatMap { entity in content.models.first { $0.id == entity.id } }
        let settings = EngineHost.shared.settings
        let window = answering.map { model in
            model.backend == .appleIntelligence
                ? AppleIntelligenceService.contextWindowTokens
                : MLXService.effectiveContextWindow(for: model, requested: settings.contextWindow)
        } ?? AppleIntelligenceService.contextWindowTokens
        let input = PromptBuilder.Input(
            question: question,
            appLanguage: settings.appLanguage,
            tier: .tier(for: answering),
            windowTokens: window,
            persona: personaText,
            project: folder.map { folder in
                // Without the documents' names: their passages are not
                // looked up here, and a prompt that lists them invites
                // the model to quote what it has not been shown.
                PromptBuilder.Project(
                    id: folder.id, name: folder.name,
                    instructions: content.projects.settings(for: folder.id).instructions
                )
            },
            facts: folder.map { content.memory.isEnabled ? content.projects.facts(for: $0.id) : [] } ?? []
        )
        let built = PromptBuilder.build(input)
        setup.instructions = built.system
        setup.turnNote = built.turnNote
        return setup
    }

    /// Under an answer to a question that was cut: how much of it was read.
    static func cutNote(_ cut: Limits.Cut) -> String? {
        guard cut.wasCut else { return nil }
        return L10n.text("Note: your question was longer than a message can be, so only the first \(cut.keptCount.formatted(.number.locale(L10n.locale))) of \(cut.originalCount.formatted(.number.locale(L10n.locale))) characters were read.")
    }
}

// MARK: - Start a chat

struct StartChatIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Chat"
    static let description = IntentDescription(
        "Starts a new chat in AiGoodbye with your text, optionally in a project, with a persona or a model."
    )
    static let openAppWhenRun = true

    @Parameter(title: "Message", requestValueDialog: "What should the chat start with?")
    var prompt: String

    @Parameter(title: "Project")
    var project: ProjectEntity?

    @Parameter(title: "Persona")
    var persona: PersonaEntity?

    @Parameter(title: "Model", description: "Leave empty to keep the model the app is set to.")
    var model: ModelEntity?

    @Parameter(title: "Send right away", default: true)
    var sendsImmediately: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Start a chat with \(\.$prompt)") {
            \.$project
            \.$persona
            \.$model
            \.$sendsImmediately
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let plan = try StartChatPlan.make(
            prompt: prompt, project: project?.id, persona: persona?.id, model: model,
            sends: sendsImmediately, in: await SystemContent.current()
        )
        SystemOpen.shared.request(.startChat(plan.request))
        return .result(dialog: IntentDialog(stringLiteral: plan.message))
    }
}

/// The chat to start and what to tell the user about it.
nonisolated struct StartChatPlan: Equatable, Sendable {
    var request: StartChatRequest
    var message: String

    @MainActor
    static func make(
        prompt: String, project: UUID?, persona: UUID?, model: ModelEntity?, sends: Bool, in content: SystemContent
    ) throws -> StartChatPlan {
        guard content.exposure.termsAccepted else { throw IntentFailure.notSetUp }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw IntentFailure.emptyText }
        if let model, !content.models.contains(where: { $0.id == model.id }) {
            throw IntentFailure.modelNotReady(model.name)
        }
        // A message has a size (the one shared text is held to). In the
        // app, longer text becomes a document; a shortcut has only the
        // text, so the chat starts with as much as fits and says so.
        let cut = Limits.cut(text, to: Limits.sharedTextCharacters)
        let request = StartChatRequest(
            prompt: cut.text,
            // Checked by id only, so that this also works behind the
            // lock: nothing of the project is read, and the chat itself
            // waits for the unlock.
            folderId: project.flatMap { id in content.folders.contains { $0.id == id } ? id : nil },
            personaId: persona,
            modelId: model?.id,
            sends: sends
        )
        var sentences: [String] = []
        if content.exposure.isLocked {
            sentences.append(L10n.text("AiGoodbye is locked. Your chat starts as soon as you unlock it."))
        } else if sends {
            sentences.append(L10n.text("Your chat is open in AiGoodbye."))
        } else {
            sentences.append(L10n.text("Your message is ready in AiGoodbye. Tap Send to ask it."))
        }
        if project != nil, request.folderId == nil {
            sentences.append(L10n.text("That project is no longer there, so the chat is outside any project."))
        }
        if cut.wasCut {
            sentences.append(L10n.text("Your text was longer than a message can be, so the chat starts with the first \(cut.keptCount.formatted(.number.locale(L10n.locale))) of \(cut.originalCount.formatted(.number.locale(L10n.locale))) characters."))
        }
        return StartChatPlan(request: request, message: sentences.joined(separator: " "))
    }
}

// MARK: - Search chats

struct SearchChatsIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Chats"
    static let description = IntentDescription(
        "Finds chats in AiGoodbye by their title or by what was said in them. Private chats are never included."
    )

    @Parameter(title: "Search for", requestValueDialog: "What should I look for?")
    var query: String

    static var parameterSummary: some ParameterSummary {
        Summary("Search AiGoodbye chats for \(\.$query)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[ChatEntity]> & ProvidesDialog {
        let content = await SystemContent.current()
        let hits = try await ChatSearchAnswer.search(query, in: content)
        return .result(
            value: hits.map(\.chat),
            dialog: IntentDialog(stringLiteral: ChatSearchAnswer.message(for: hits, query: query))
        )
    }
}

@MainActor
enum ChatSearchAnswer {

    static func search(_ query: String, in content: SystemContent) async throws -> [ChatSearchHit] {
        guard content.exposure.termsAccepted else { throw IntentFailure.notSetUp }
        guard content.exposure.allowsReading else { throw IntentFailure.locked }
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw IntentFailure.emptyText }
        return await IntentLookup.searchChats(query, in: content)
    }

    /// What Siri says: how many, and the newest by name. The list itself
    /// is the intent's value.
    nonisolated static func message(for hits: [ChatSearchHit], query: String) -> String {
        let asked = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = hits.first else {
            return L10n.text("No chat mentions \"\(asked)\".")
        }
        if hits.count == 1 {
            return L10n.text("One chat mentions \"\(asked)\": \(first.chat.title).")
        }
        return L10n.text("\(hits.count) chats mention \"\(asked)\". The most recent is \(first.chat.title).")
    }
}

// MARK: - Notes

struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Note to Memory"
    static let description = IntentDescription(
        // No "stored on this device only": a description cannot follow
        // the switches, and with iCloud sync on the note is in iCloud too.
        "Saves a note in AiGoodbye's memory, or in a project's notes, so later chats can use it."
    )

    @Parameter(title: "Note", requestValueDialog: "What should I remember?")
    var note: String

    @Parameter(title: "Project", description: "Leave empty to save it for every chat.")
    var project: ProjectEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Remember \(\.$note) in AiGoodbye") {
            \.$project
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let saved = try NoteSaving.save(note, project: project?.id, in: await SystemContent.current())
        return .result(value: saved.text, dialog: IntentDialog(stringLiteral: saved.message))
    }
}

@MainActor
enum NoteSaving {

    nonisolated struct Saved: Equatable, Sendable {
        /// The note as it was saved.
        var text: String
        /// What to tell the user.
        var message: String
        var wasCut: Bool
    }

    /// Save `note` for every chat, or for one project.
    ///
    /// Not behind the lock, though nothing is read out: a note changes
    /// what later answers say, and that is not for whoever happens to be
    /// holding the phone to decide.
    static func save(_ note: String, project: UUID?, in content: SystemContent) throws -> Saved {
        guard content.exposure.termsAccepted else { throw IntentFailure.notSetUp }
        guard content.exposure.allowsReading else { throw IntentFailure.locked }
        let line = MemoryText.oneLine(note).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { throw IntentFailure.emptyText }
        // A note is a sentence, not a document (`MemoryStore.maxCharacters`).
        // The store would cut a longer one at the limit, mid-word and
        // without a word; cut here at the end of a sentence, and say so.
        let cut = Limits.cut(line, to: MemoryStore.maxCharacters)

        let folder = try project.map { try IntentLookup.folder($0, in: content) }
        let outcome: MemorySaveOutcome
        if let folder {
            outcome = content.projects.remember(cut.text, in: folder.id)
        } else {
            outcome = content.memory.remember(cut.text)
        }

        var sentences: [String] = []
        switch outcome {
        case .rejected:
            throw IntentFailure.noteNotSaved
        case .added:
            sentences.append(folder.map { L10n.text("Saved to the notes of \($0.name).") } ?? L10n.text("Saved to memory."))
        case .replaced:
            sentences.append(L10n.text("Saved. It replaces what was saved about this before."))
        case .alreadyKnown:
            sentences.append(L10n.text("That was already saved."))
        }
        if cut.wasCut {
            sentences.append(L10n.text("A note holds up to \(MemoryStore.maxCharacters) characters, so only the first \(cut.keptCount) of \(cut.originalCount) were saved."))
        }
        if !content.memory.isEnabled {
            sentences.append(L10n.text("Memory is switched off in AiGoodbye, so chats do not use it until you switch it on."))
        }
        return Saved(text: outcome.fact?.text ?? cut.text, message: sentences.joined(separator: " "), wasCut: cut.wasCut)
    }
}
