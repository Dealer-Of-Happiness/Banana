//
//  AnswerPipeline.swift
//  AIGoodbye
//
//  The answers the app gives itself, before the model is asked.
//
//  Small models invent facts, so whatever code can answer exactly, code
//  answers: the text of a document or a picture, where a name in an
//  answer came from, what the app is, an age from a birth date, the
//  continent of a town, today's date. Until 4.0 this was one chain of
//  some 540 lines inside the chat's `perform`; here each answer is a
//  responder, tried in a fixed order, and the first one with an answer
//  wins. The order is part of the behaviour: "Woher stammt das
//  Sprachmodell?" must reach the app's facts and not the picture's
//  sources, and a question about a document's dates must be looked up
//  before a place in it is.
//
//  The responders themselves are in `AnswerPipelineResponders.swift`, what
//  they are given in `AnswerPipelineContext.swift`. The checks made on the
//  model's answer afterwards are in `AnswerPostProcessor`.
//

import Foundation

// MARK: - An answer by the app

/// An answer the app wrote itself.
nonisolated struct AppAnswer: Equatable, Sendable {

    /// Which of the app's answers this is.
    enum Kind: String, CaseIterable, Sendable {
        /// What the app remembers: saved, forgotten or listed (see
        /// `MemoryExtractor.command`, `MemoryAnswers`).
        case memory
        /// A document's own text ("Sag mir, was da als reiner Text steht").
        case documentText
        /// The text of the web page an earlier answer wrote.
        case pageText
        /// The code of an earlier answer, as it was written.
        case codeText
        /// The name written in a logo.
        case logoName
        /// Whether a word or a name stands in the picture.
        case textPresence
        /// The text of a picture, as the text recognition read it.
        case pictureText
        /// What a screenshot shows, from its text.
        case shownText
        /// Each statement of an answer with the source it rests on.
        case statements
        /// Where a name or a number in the answer before came from.
        case sources
        /// The app's developer.
        case developer
        /// The app about itself, asked under a screenshot of it.
        case ownApp
        /// The assistant, the model, the app's safety, a UUID.
        case appFacts
        /// How a name stands in the answer before: written as given, or
        /// with a word glued to it (see `SelfCheck`).
        case selfCheck
        /// An earlier answer checked against the document.
        case documentCheck
        /// Ages, dates and places looked up in the document.
        case documentAnswer
        /// Whether a name is a place or a stage name.
        case nameCheck
        /// Where a place lies.
        case places
        /// A sum, a date or a unit conversion worked out exactly (`Tools`).
        case tool
        /// Today's date and the time.
        case today
        /// A message about the user or someone the model does not know
        /// (see `PeopleGuard`). Given after the model has loaded.
        case people
        /// Why an online lookup the user asked for gave nothing (see
        /// `OnlineLookup`). Given by the chat, not by a responder.
        case lookup
    }

    /// What has to happen to the model's session after this answer: the
    /// model never saw the exchange, so its session no longer matches the
    /// chat and the next turn rebuilds it from the saved messages.
    enum SessionReset: Equatable, Sendable {
        /// The session still matches the chat.
        case none
        /// Every backend's session (`ChatEngine.resetSessions`).
        case allSessions
        /// Only the on-device model's (`MLXService.dropSession`): the
        /// people guard runs on that backend alone.
        case localModelSession
    }

    var text: String
    var kind: Kind
    var sessionReset: SessionReset
    /// What the answer rests on, to be kept with it (`Message.sources`).
    var sources: [SourceReference]
    /// A fact this answer saved to memory, as it was saved. The chat
    /// says so above the composer as well, and to VoiceOver: nothing is
    /// stored about the user without it being said where they look.
    var savedFact: String?

    /// Whether the model's session must be rebuilt before the next turn.
    var resetsSession: Bool { sessionReset != .none }

    init(_ text: String, kind: Kind, sessionReset: SessionReset = .allSessions, sources: [SourceReference] = []) {
        self.text = text
        self.kind = kind
        self.sessionReset = sessionReset
        self.sources = sources
    }
}

// MARK: - The pipeline

nonisolated enum AnswerPipeline {

    /// The app's own answers, in the order they are tried. A case may not
    /// move: each responder was written knowing which ones ran before it.
    enum Responder: String, CaseIterable, Sendable {
        /// First: "Remember that ..." is an instruction to the app, said
        /// in so many words, whatever else the chat holds.
        case memory
        case documentText
        case logoName
        case textPresence
        case pictureText
        case shownText
        case statements
        case sources
        case developer
        case ownApp
        case appFacts
        /// Before the check against the document: "Prüfe deine vorherige
        /// Antwort ... Wurde mein Künstlername korrekt erkannt?" is a
        /// check of one name, and the document check takes no message
        /// that asks for more than itself.
        case selfCheck
        case documentCheck
        case documentAnswer
        case nameCheck
        case places
        /// After the places ("Wie weit ist es von Lindau nach Bregenz?"
        /// is theirs) and before the date: "Wie viele Tage bis
        /// Weihnachten?" is a calculation, "Welcher Tag ist heute?" is not.
        case tools
        case today
    }

    /// The order the responders are asked in.
    static let order: [Responder] = Responder.allCases

    /// What one run reads once and shares between its responders.
    struct Scratch: Sendable {
        /// Whether the picture's text was decided on (read or not needed).
        var pictureWasConsidered = false
        /// The picture's text with names mended, when a question needed it.
        var pictureText: String?

        init() {}
    }

    /// The app's own answer to this turn, or nil when the model answers.
    static func answer(for context: AnswerContext) async -> AppAnswer? {
        var scratch = Scratch()
        for responder in order {
            if var answer = await respond(responder, to: context, scratch: &scratch) {
                answer.text = truthful(answer.text, context)
                return answer
            }
        }
        return nil
    }

    /// An answer of the app as it is true with Online lookup or iCloud
    /// sync switched on, or with a model on another of the user's devices
    /// answering: "I have no internet access", "only to download models"
    /// and "it runs right on your device" are sentences for the app as it
    /// ships (see `AppTruth`). The one place every fixed answer passes on
    /// its way to the chat.
    static func truthful(_ text: String, _ context: AnswerContext) -> String {
        AppTruth.adjusted(text, language: context.replyLanguage, settings: context.assistant.settings,
                          modelOnAnotherDevice: context.assistant.onAnotherDevice)
    }

    /// One responder's answer. `scratch` carries what earlier responders
    /// of the same run already read; a responder asked alone starts with
    /// an empty one.
    static func respond(_ responder: Responder, to context: AnswerContext,
                        scratch: inout Scratch) async -> AppAnswer? {
        switch responder {
        case .memory: return await memory(context)
        case .documentText: return await documentText(context)
        case .logoName: return await logoName(context, &scratch)
        case .textPresence: return await textPresence(context, &scratch)
        case .pictureText: return await pictureText(context, &scratch)
        case .shownText: return await shownText(context, &scratch)
        case .statements: return await statements(context, &scratch)
        case .sources: return await sources(context, &scratch)
        case .developer: return developer(context)
        case .ownApp: return await ownApp(context, &scratch)
        case .appFacts: return appFacts(context)
        case .selfCheck: return selfCheck(context)
        case .documentCheck: return documentCheck(context)
        case .documentAnswer: return documentAnswer(context)
        case .nameCheck: return nameCheck(context)
        case .places: return places(context)
        case .tools: return tools(context)
        case .today: return today(context)
        }
    }

    // MARK: - People

    /// What the people guard decided for a turn.
    struct PeopleResult: Equatable, Sendable {
        /// The app's own answer, when it gives one.
        var answer: AppAnswer?
        /// What the model is told about the person otherwise.
        var outcome: PeopleGuard.Outcome
    }

    /// Questions about people, on the smallest models: who the message is
    /// about and whether the model knows them (see `PeopleGuard`).
    ///
    /// Not one of `order`: it asks the loaded model a side question, so it
    /// can only run once the session exists, after every responder above
    /// had its turn. Its answer leaves the other backends' sessions alone.
    static func people(
        for context: AnswerContext,
        appLanguage: AppLanguage,
        fallbackLanguage: AppLanguage,
        rememberedFacts: [String],
        state: inout PeopleState,
        probe: (String, Int) async -> String?
    ) async -> PeopleResult {
        let outcome = await PeopleGuard.resolve(
            question: context.prompt,
            hasImage: context.hasImage,
            appLanguage: appLanguage,
            fallbackLanguage: fallbackLanguage,
            rememberedFacts: rememberedFacts,
            earlierUserMessages: earlierUserMessages(of: context),
            knownNames: context.knownNames,
            isKnownPlace: { NameCheck.place(named: $0) != nil },
            lookupIsOn: context.assistant.settings.onlineLookup,
            state: &state,
            probe: probe
        )
        let answer = outcome.fixed.map { AppAnswer(truthful($0, context), kind: .people, sessionReset: .localModelSession) }
        return PeopleResult(answer: answer, outcome: outcome)
    }

    /// Whether the people guard has any business with this turn (see
    /// `PeopleGuard.applies`), with what the pipeline knows besides the
    /// chat: the user's word list and the app's place table.
    ///
    /// - Parameters:
    ///   - chatHasDocument: a document is attached to the chat, or its
    ///     project has documents.
    ///   - rememberedFacts: the remembered facts given to the model.
    ///   - projectInstructions: the instructions of the chat's project.
    static func peopleGuardApplies(
        for context: AnswerContext,
        chatHasDocument: Bool,
        rememberedFacts: [String],
        projectInstructions: String,
        state: PeopleState
    ) -> Bool {
        PeopleGuard.applies(
            to: context.prompt,
            chatHasDocument: chatHasDocument,
            knownTexts: rememberedFacts + [projectInstructions],
            earlierUserMessages: earlierUserMessages(of: context),
            state: state,
            rememberedFacts: rememberedFacts,
            knownNames: context.knownNames,
            isKnownPlace: { NameCheck.place(named: $0) != nil }
        )
    }

    /// "Erzähl mir was über Igel-the-Lotti-Rocker" on a model the people
    /// guard does not run on: the part of it that is about a name the
    /// user listed or spoke of, or one of parts joined by hyphens (see
    /// `PeopleGuard.unknownName`). Nil when the message asks about no
    /// such name; without an answer when the model said it knows it.
    ///
    /// Its answer resets every backend's session: any of them may have
    /// been the one that was not asked.
    static func unknownName(
        for context: AnswerContext,
        chatHasDocument: Bool,
        rememberedFacts: [String],
        projectInstructions: String,
        appLanguage: AppLanguage,
        fallbackLanguage: AppLanguage,
        probe: (String, Int) async -> String?
    ) async -> PeopleResult? {
        guard let outcome = await PeopleGuard.unknownName(
            question: context.prompt,
            hasImage: context.hasImage,
            chatHasDocument: chatHasDocument,
            knownTexts: rememberedFacts + [projectInstructions],
            rememberedFacts: rememberedFacts,
            earlierUserMessages: earlierUserMessages(of: context),
            knownNames: context.knownNames,
            isKnownPlace: { NameCheck.place(named: $0) != nil },
            lookupIsOn: context.assistant.settings.onlineLookup,
            appLanguage: appLanguage,
            fallbackLanguage: fallbackLanguage,
            probe: probe
        ) else { return nil }
        let answer = outcome.fixed.map { AppAnswer(truthful($0, context), kind: .people) }
        return PeopleResult(answer: answer, outcome: outcome)
    }

    /// What the user wrote in the chat before this question, without
    /// attachment labels.
    private static func earlierUserMessages(of context: AnswerContext) -> [String] {
        context.turnsBeforeTrailingQuestion.filter { $0.role == .user }.map { DocumentAnswers.withoutAttachmentLabel($0.content) }
    }

    // MARK: - Tools

    /// What a tool worked out for the model before it is asked: a sum, a
    /// date or a unit conversion that is only a part of the request
    /// ("Rechne 17 mal 23 und schreib mir dazu eine Notiz").
    struct ToolMaterial: Equatable, Sendable {
        /// The result as a fact, in the answer's language
        /// (`ToolResult.modelFact`). It goes to the model in the note in
        /// front of the question (`TurnContext.note(toolFact:)`).
        var text: String
        /// For the answer's sources.
        var source: SourceReference

        init(text: String, source: SourceReference) {
            self.text = text
            self.source = source
        }
    }

    /// The step between the app's own answers and the model, for turns
    /// the app did not answer: the result of a tool that read a part of
    /// the message. A message a tool reads completely was answered by the
    /// `tools` responder and never gets here.
    static func toolMaterial(for context: AnswerContext) async -> ToolMaterial? {
        guard !context.hasImage, let result = toolResult(context), !result.answersWholeQuestion, !result.isError else {
            return nil
        }
        return ToolMaterial(text: result.modelFact, source: source(of: result))
    }
}
