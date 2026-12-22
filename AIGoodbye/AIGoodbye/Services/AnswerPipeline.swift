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
        /// An earlier answer checked against the document.
        case documentCheck
        /// Ages, dates and places looked up in the document.
        case documentAnswer
        /// Whether a name is a place or a stage name.
        case nameCheck
        /// Where a place lies.
        case places
        /// Today's date and the time.
        case today
        /// A message about the user or someone the model does not know
        /// (see `PeopleGuard`). Given after the model has loaded.
        case people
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

    /// Whether the model's session must be rebuilt before the next turn.
    var resetsSession: Bool { sessionReset != .none }

    init(_ text: String, kind: Kind, sessionReset: SessionReset = .allSessions) {
        self.text = text
        self.kind = kind
        self.sessionReset = sessionReset
    }
}

// MARK: - The pipeline

nonisolated enum AnswerPipeline {

    /// The app's own answers, in the order they are tried. A case may not
    /// move: each responder was written knowing which ones ran before it.
    enum Responder: String, CaseIterable, Sendable {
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
        case documentCheck
        case documentAnswer
        case nameCheck
        case places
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
            if let answer = await respond(responder, to: context, scratch: &scratch) {
                return answer
            }
        }
        return nil
    }

    /// One responder's answer. `scratch` carries what earlier responders
    /// of the same run already read; a responder asked alone starts with
    /// an empty one.
    static func respond(_ responder: Responder, to context: AnswerContext,
                        scratch: inout Scratch) async -> AppAnswer? {
        switch responder {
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
        case .documentCheck: return documentCheck(context)
        case .documentAnswer: return documentAnswer(context)
        case .nameCheck: return nameCheck(context)
        case .places: return places(context)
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
            state: &state,
            probe: probe
        )
        let answer = outcome.fixed.map { AppAnswer($0, kind: .people, sessionReset: .localModelSession) }
        return PeopleResult(answer: answer, outcome: outcome)
    }

    // MARK: - Tools (a seam, nothing behind it yet)

    /// Material a tool worked out for the model before it is asked: a
    /// calculation, a unit conversion, a lookup in the user's own data.
    struct ToolMaterial: Equatable, Sendable {
        /// What the model is given in front of the question.
        var text: String

        init(text: String) {
            self.text = text
        }
    }

    /// The step between the app's own answers and the model, for turns
    /// the app did not answer. No tool exists yet, so this is nil for
    /// every turn; 4.0's tools are tried here, in the order they are
    /// registered, and the chat puts what the first one returns in front
    /// of the question.
    static func toolMaterial(for context: AnswerContext) async -> ToolMaterial? {
        nil
    }
}
