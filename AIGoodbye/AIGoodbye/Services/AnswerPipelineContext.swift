//
//  AnswerPipelineContext.swift
//  AIGoodbye
//
//  What one turn of a chat looks like to the app's own answers (see
//  `AnswerPipeline`): the question, the chat before it, the documents and
//  the picture in reach, and what the app knows about itself. A plain
//  value, so the same question can be put to the pipeline in a test
//  without a chat, a model or a device.
//
//  Nothing here reads a store or a setting. The chat's view model fills
//  it in once per turn; the two things that cost time to fetch (a
//  document's whole text, the words in a picture) are closures the
//  pipeline calls only when a question needs them, as the send path
//  always did.
//

import Foundation

nonisolated struct AnswerContext: Sendable {

    /// One message of the chat, as far as the app's answers look at it.
    struct Turn: Equatable, Sendable {
        var role: MessageRole
        /// The text shown in the bubble ("[Test.pdf] Wie alt bin ich?").
        var content: String
        var attachmentType: AttachmentType?
        /// Which of the app's own answers this is (`AppAnswer.Kind`, as
        /// kept with the message), nil for an answer the model wrote. The
        /// answers written since 4.0.1 no longer end with a line saying
        /// that the app gave them, so sorting an answer's statements by
        /// source cannot go by that line.
        var answeredBy: String?

        init(role: MessageRole, content: String, attachmentType: AttachmentType? = nil, answeredBy: String? = nil) {
            self.role = role
            self.content = content
            self.attachmentType = attachmentType
            self.answeredBy = answeredBy
        }
    }

    /// The app's memory as a memory command needs it ("Remember that
    /// ...", "Forget ...", "What do you remember about me?"). Closures,
    /// because the store lives on the main actor and a test has none.
    struct Memory: Sendable {
        /// The switch in Settings. Off, nothing is saved.
        var isEnabled: Bool
        /// The chat is a private one: nothing said in it is saved, an
        /// explicit "Remember that ..." included, and the app says so.
        var isPrivateChat = false
        /// The chat's project, when it is in one: "remember" saves to it
        /// unless the user says otherwise.
        var projectName: String?
        /// Save a fact, to the chat's project or for every chat.
        var save: @Sendable (_ text: String, _ toProject: Bool) async -> MemorySaveOutcome
        /// The facts "forget ..." would delete, without deleting them.
        var matches: @Sendable (_ query: String) async -> [MemoryFact]
        /// Delete them; returns what was deleted.
        var forget: @Sendable (_ query: String) async -> [MemoryFact]
        /// What the chat may use: the user's facts and the project's.
        var facts: @Sendable () async -> (global: [MemoryFact], project: [MemoryFact])
        /// Delete the user's facts; returns how many there were.
        var forgetAll: @Sendable () async -> Int

        init(
            isEnabled: Bool,
            projectName: String? = nil,
            save: @escaping @Sendable (_ text: String, _ toProject: Bool) async -> MemorySaveOutcome,
            matches: @escaping @Sendable (_ query: String) async -> [MemoryFact],
            forget: @escaping @Sendable (_ query: String) async -> [MemoryFact],
            facts: @escaping @Sendable () async -> (global: [MemoryFact], project: [MemoryFact]),
            forgetAll: @escaping @Sendable () async -> Int
        ) {
            self.isEnabled = isEnabled
            self.projectName = projectName
            self.save = save
            self.matches = matches
            self.forget = forget
            self.facts = facts
            self.forgetAll = forgetAll
        }
    }

    /// A document's name and whole text.
    struct NamedDocument: Equatable, Sendable {
        var name: String
        var text: String

        init(name: String, text: String) {
            self.name = name
            self.text = text
        }
    }

    // MARK: - The question

    /// What the user asked, alone: no retrieved passages, no note.
    var prompt: String
    /// The language the answer is written in: the question's own when it
    /// can be told, otherwise the app's (or the spoken one).
    var replyLanguage: AppLanguage
    /// A picture was sent with this message.
    var hasImage: Bool
    /// The document sent with this message, if one was.
    var documentId: UUID?

    // MARK: - The chat

    /// The chat's messages when the question was asked, oldest first.
    var messages: [Turn]
    /// The last of `messages` is this question, saved a moment ago. False
    /// on a retry or a regenerate: the question was saved by the first
    /// attempt and `messages` is the chat as it stands.
    var questionIsSaved: Bool

    // MARK: - Documents and pictures

    /// The documents attached to this chat, whole and joined. Nil without
    /// a document of its own (the Knowledge Library alone does not count)
    /// and when a picture was sent with the message.
    var documentFullText: String?
    /// The document "Sag mir, was da als reiner Text steht" means: the one
    /// sent with this message, else the chat's latest. Fetched only for
    /// that question; nil when the chat has none.
    var plainTextDocument: (@Sendable () async -> NamedDocument?)?
    /// What the device's text recognition reads in the chat's latest
    /// picture, as read (names are mended by the pipeline). Nil when no
    /// picture is in reach: none sent, or a document came after it, or it
    /// is more than a few turns back. Called at most once per turn.
    var latestPictureText: (@Sendable () async -> String)?

    // MARK: - What the app knows

    /// The app and the model answering, for questions about the assistant.
    var assistant: AppFacts.Assistant
    /// A persona is active (it may give the assistant another name).
    var personaActive: Bool
    /// The user's word list: names spelled the way the user spells them.
    var knownNames: [String]
    /// The app's memory. Nil where memory commands are not acted on (a
    /// test that is about something else).
    var memory: Memory?

    // MARK: - The clock

    /// Today, read when an answer needs it. A closure, not a date, so a
    /// question asked before a long text recognition still gets the time
    /// of the answer; tests pin it.
    var now: @Sendable () -> Date
    var timeZone: TimeZone

    init(
        prompt: String,
        replyLanguage: AppLanguage,
        hasImage: Bool = false,
        documentId: UUID? = nil,
        messages: [Turn] = [],
        questionIsSaved: Bool = false,
        documentFullText: String? = nil,
        plainTextDocument: (@Sendable () async -> NamedDocument?)? = nil,
        latestPictureText: (@Sendable () async -> String)? = nil,
        assistant: AppFacts.Assistant,
        personaActive: Bool = false,
        knownNames: [String] = [],
        memory: Memory? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: TimeZone = .current
    ) {
        self.prompt = prompt
        self.replyLanguage = replyLanguage
        self.hasImage = hasImage
        self.documentId = documentId
        self.messages = messages
        self.questionIsSaved = questionIsSaved
        self.documentFullText = documentFullText
        self.plainTextDocument = plainTextDocument
        self.latestPictureText = latestPictureText
        self.assistant = assistant
        self.personaActive = personaActive
        self.knownNames = knownNames
        self.memory = memory
        self.now = now
        self.timeZone = timeZone
    }

    // MARK: - Views of the chat

    /// The chat before this question, as most answers see it: without the
    /// message just saved for it. On a retry or a regenerate nothing is
    /// dropped, so the question itself can be the last of these.
    var earlierTurns: [Turn] {
        Array(messages.dropLast(questionIsSaved ? 1 : 0))
    }

    /// The chat before this question for the document answers ("Wie alt
    /// war ich da?", "Stimmen diese Angaben?"): without a trailing user
    /// message, whoever saved it. Unlike `earlierTurns`, a retried
    /// question is not among its own earlier questions here.
    var turnsBeforeTrailingQuestion: [Turn] {
        var earlier = messages
        if earlier.last?.role == .user { earlier.removeLast() }
        return earlier
    }

    /// A picture of the chat is in reach of this question.
    var hasPictureInChat: Bool { latestPictureText != nil }

    /// The answer before this question, if the chat has one.
    var previousAnswer: String? {
        earlierTurns.last(where: { $0.role == .assistant })?.content
    }

    /// Everything the user wrote in the chat, this question last.
    var userText: String {
        (earlierTurns.filter { $0.role == .user }.map(\.content) + [prompt]).joined(separator: "\n")
    }
}
