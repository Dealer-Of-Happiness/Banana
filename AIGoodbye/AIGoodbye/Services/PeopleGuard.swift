//
//  PeopleGuard.swift
//  AIGoodbye
//
//  Questions about people, for the smallest models.
//
//  Qwen3.5 0.8B invents a life for anyone it has never heard of - an actor
//  "Karl von Halden" with a film "Der letzte König" and sequels, for a
//  tester asking about himself - in any phrasing, and in German even when
//  told not to. Asked on the side whether it knows the person, it answers
//  reliably. So before such a model answers, this finds out who the
//  message is about and whether the model knows them, and keeps track
//  through the chat: once it has said it does not know someone, "Ist er
//  ein Schauspieler?" a turn later gets the same honest answer, rather
//  than the invented career the tester saw after his second question.
//

import Foundation

/// What a chat has learned about the people in it.
nonisolated struct PeopleState: Equatable, Sendable {
    /// The name the user gave as their own ("Ich heiße ...").
    var userName: String?
    /// People the model said it does not know.
    var unknownNames: [String] = []
    /// The last question was about one of them, so "er", "sie", "him"
    /// in the next one most likely is too.
    var lastTurnAboutUnknown = false
    /// The last question was about the user.
    var lastTurnAboutUser = false
}

nonisolated enum PeopleGuard {

    struct Outcome: Equatable {
        /// Whether the model knows the person the message is about; nil
        /// when it is about nobody in particular (or nobody was asked).
        var personKnown: Bool?
        /// The answer the app gives itself, if any (see `TurnContext.fixedAnswer`).
        var fixed: String?
        /// The name the user introduced themselves with in this message.
        var introducedName: String?
        /// The model was asked who the message is about and named nobody.
        var noNamedPerson = false
        /// `fixed` stands only if an online lookup finds nothing: one of
        /// three side questions about a hyphenated name said no, which is
        /// not enough without it (see `UnknownSubject`). When the lookup
        /// cannot be made, the model answers.
        var unlessLookedUp = false
    }

    // MARK: - Whether to ask at all

    /// Whether the guard has any business with this message. It answers
    /// "I don't know who that is" in the model's place, so it must stay
    /// out of the turns where that is the wrong answer. Of its 11 fixed
    /// answers on the evaluation set, 6 were wrong (`evals/RESULTS.md`):
    /// two questions about a person in the attached document, three
    /// requests to summarise a pasted text, and "Who wrote Hamlet?".
    ///
    /// - Parameters:
    ///   - chatHasDocument: a document is attached to the chat, or the
    ///     chat's project has documents: the person asked about may be in
    ///     them.
    ///   - knownTexts: what the app was told and hands to the model: the
    ///     remembered facts and the project's instructions.
    ///   - earlierUserMessages: what the user wrote in this chat before.
    ///     A name they mentioned in a statement ("My colleague Mara
    ///     Lindqvist is a designer.") is known to the chat; a name they
    ///     only asked about is not, or "Ist er Schauspieler?" after "Wer
    ///     ist Jonas von Halden?" would get the invented career again.
    ///   - rememberedFacts: the remembered facts alone, without the
    ///     project's instructions.
    ///   - knownNames: the user's word list.
    ///   - isKnownPlace: whether the app's place table has a name.
    static func applies(
        to question: String,
        chatHasDocument: Bool,
        knownTexts: [String] = [],
        earlierUserMessages: [String] = [],
        state: PeopleState = PeopleState(),
        rememberedFacts: [String] = [],
        knownNames: [String] = [],
        isKnownPlace: (String) -> Bool = { _ in false }
    ) -> Bool {
        // A text to work on, not a question about someone.
        if TurnContext.isLongOrPasted(question) { return false }
        if chatHasDocument { return false }
        // A name the user listed or spoke of, or a hyphenated one: the
        // guard asks whether the model knows it (see `UnknownSubject`),
        // also where the chat "knows" the name because the user said it
        // is their stage name. Not a name the project's instructions
        // explain: the model has those and answers from them.
        if doubtedName(in: question, knownTexts: knownTexts, rememberedFacts: rememberedFacts,
                       earlierUserMessages: earlierUserMessages, knownNames: knownNames,
                       isKnownPlace: isKnownPlace) != nil { return true }
        // The user about themselves: the app's own answer is the right one.
        if TurnContext.selfIntroductionName(in: question) != nil || TurnContext.asksWhoTheUserIs(question) { return true }
        if let name = state.userName, question.localizedCaseInsensitiveContains(name) { return true }
        if state.lastTurnAboutUser, TurnContext.refersBackToSomeone(question) { return true }
        // "Who wrote Hamlet?": a person is the answer, not the subject.
        // The name in it is a play, and the model was asked whether it
        // knows "Hamlet" the person.
        if asksWhoDidSomething(question) { return false }
        // A name the chat already knows. Someone the model said it does
        // not know stays unknown until the user says who they are.
        let statements = earlierUserMessages.filter { !TurnContext.isQuestionLike($0) && !TurnContext.asksWhoSomeoneIs($0) }
        let known = (knownTexts + statements).joined(separator: "\n")
        guard !known.isEmpty else { return true }
        return !names(in: question).contains { known.contains($0) }
    }

    /// The name `question` asks about, when the app has reason to doubt
    /// that the model knows it (`UnknownSubject.candidate`) and the
    /// project's instructions do not explain it.
    static func doubtedName(
        in question: String,
        knownTexts: [String],
        rememberedFacts: [String],
        earlierUserMessages: [String],
        knownNames: [String],
        isKnownPlace: (String) -> Bool
    ) -> UnknownSubject.Candidate? {
        guard let candidate = UnknownSubject.candidate(
            in: question, knownNames: knownNames,
            notes: notes(rememberedFacts: rememberedFacts, earlierUserMessages: earlierUserMessages),
            isKnownPlace: isKnownPlace
        ) else { return nil }
        let subject = " " + UnknownSubject.folded(candidate.subject) + " "
        let explained = knownTexts.filter { !rememberedFacts.contains($0) }
            .contains { (" " + UnknownSubject.folded($0) + " ").contains(subject) }
        return explained ? nil : candidate
    }

    /// The guard's word about such a name alone, for the models it does
    /// not ask about people: its answer when nobody knows the name
    /// (`fixed`), that the model knows it (`personKnown`), or nil when the
    /// message asks about no such name (or is one the guard stays out of,
    /// see `applies`) or the model could not be asked.
    static func unknownName(
        question: String,
        hasImage: Bool,
        chatHasDocument: Bool,
        knownTexts: [String],
        rememberedFacts: [String],
        earlierUserMessages: [String],
        knownNames: [String],
        isKnownPlace: (String) -> Bool = { _ in false },
        lookupIsOn: Bool = false,
        appLanguage: AppLanguage,
        fallbackLanguage: AppLanguage = .english,
        probe: (String, Int) async -> String?
    ) async -> Outcome? {
        guard !hasImage, !chatHasDocument, !TurnContext.isLongOrPasted(question), !TurnContext.asksForCode(question),
              let candidate = doubtedName(in: question, knownTexts: knownTexts, rememberedFacts: rememberedFacts,
                                          earlierUserMessages: earlierUserMessages, knownNames: knownNames,
                                          isKnownPlace: isKnownPlace) else { return nil }
        let verdict = await UnknownSubject.verdict(for: candidate, lookupIsOn: lookupIsOn, probe: probe)
        var outcome = Outcome()
        switch verdict {
        case .undecided:
            return nil
        case .known:
            // The model said it knows the name: it is not told once more
            // to say so if it does not. With that sentence in front of
            // "Erzähl mir was über Spider-Man", the 2B model answered
            // that it cannot give any information about Spider-Man.
            outcome.personKnown = true
            return outcome
        case .unknown, .unknownUnlessLookedUp:
            break
        }
        outcome.personKnown = false
        outcome.unlessLookedUp = verdict == .unknownUnlessLookedUp
        let language = TurnContext.replyLanguage(for: question, appLanguage: appLanguage) ?? fallbackLanguage
        outcome.fixed = UnknownSubject.answer(for: candidate, language: language)
        return outcome
    }

    /// What the user said that a name may stand in: the remembered facts
    /// and this chat's statements, the latest first. Not their questions.
    static func notes(rememberedFacts: [String], earlierUserMessages: [String]) -> [String] {
        guard let sentence = try? NSRegularExpression(pattern: #"[^.!?。！？\n]+[.!?。！？]*"#) else { return rememberedFacts }
        var statements: [String] = []
        for message in earlierUserMessages.reversed() where !TurnContext.isLongOrPasted(message) {
            for match in sentence.matches(in: message, range: NSRange(message.startIndex..., in: message)) {
                guard let range = Range(match.range, in: message) else { continue }
                let said = message[range].trimmingCharacters(in: .whitespaces)
                if !said.isEmpty, !TurnContext.isQuestionLike(said), !TurnContext.asksWhoSomeoneIs(said) { statements.append(said) }
            }
        }
        return rememberedFacts + statements
    }

    /// Words that may be a name: capitalised, three letters or more, not
    /// the first word of the message.
    static func names(in question: String) -> [String] {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_-])\p{Lu}[\p{L}\p{N}_-]{2,}"#) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard match.range.location > 0, let range = Range(match.range, in: text) else { return nil }
            return String(text[range])
        }
    }

    /// "Who wrote ...?", "Wer hat ... erfunden?": who did something, as
    /// opposed to who someone is.
    static func asksWhoDidSomething(_ question: String) -> Bool {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return whoDidPatterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    private static let whoDidPatterns: [String] = [
        #"^who\s+(?!is\b|are\b|was\b|were\b|am\b|exactly\b|on\b|the\b)\p{L}{3,}"#,
        #"^wer\s+(?!ist\b|war\b|sind\b|waren\b|bin\b|bist\b|genau\b|eigentlich\b|denn\b)\p{L}{3,}"#,
        #"^qui\s+(?:a|ont|avait)\s+\p{L}{3,}"#,
        #"^¿?qui[eé]n\s+(?!es\b|era\b|fue\b|son\b|soy\b|eres\b)\p{L}{3,}"#,
        #"^chi\s+(?:ha|hanno|aveva)\s+\p{L}{3,}"#,
        #"^quem\s+(?!é\b|era\b|foi\b|são\b|sou\b|és\b)\p{L}{3,}"#,
        #"^кто\s+(?!такой|такая|такие|это|был\b|была\b|есть\b)\p{L}{3,}"#,
        #"^хто\s+(?!такий|така|такі|це\b|був\b|була\b)\p{L}{3,}"#,
    ]

    // MARK: - Asking

    /// Decide how the model may answer `question`.
    ///
    /// - Parameters:
    ///   - earlierUserMessages: what the user wrote in this chat before;
    ///     with `rememberedFacts`, what they said about a name.
    ///   - knownNames: the user's word list.
    ///   - isKnownPlace: whether the app's place table has a name.
    ///   - lookupIsOn: Online lookup is switched on, and the chat looks a
    ///     name up when this says the model does not know it.
    ///   - probe: asks the loaded model a short side question (prompt,
    ///     maximum tokens) on a throwaway session and returns its raw
    ///     answer; nil if it could not be asked.
    static func resolve(
        question: String,
        hasImage: Bool,
        appLanguage: AppLanguage,
        fallbackLanguage: AppLanguage = .english,
        rememberedFacts: [String] = [],
        earlierUserMessages: [String] = [],
        knownNames: [String] = [],
        isKnownPlace: (String) -> Bool = { _ in false },
        lookupIsOn: Bool = false,
        state: inout PeopleState,
        probe: (String, Int) async -> String?
    ) async -> Outcome {
        var outcome = Outcome()

        // The user saying who they are.
        if let name = TurnContext.selfIntroductionName(in: question) {
            state.userName = name
            outcome.introducedName = name
            // Only that ("Ich heiße Jonas von Halden."): greeted by the app.
            // Told the name and nothing else, the model introduced the user
            // to himself as a character from a TV series.
            if !hasImage, !TurnContext.isQuestionLike(question),
               question.split(whereSeparator: { $0.isWhitespace }).count <= 12 {
                state.lastTurnAboutUnknown = false
                state.lastTurnAboutUser = false
                let language = TurnContext.replyLanguage(for: question, appLanguage: appLanguage) ?? fallbackLanguage
                outcome.fixed = TurnContext.Phrases.for(language).greeting(name)
                return outcome
            }
        }

        // About the user: "Wer bin ich?", "Bin ich ein Schauspieler?", or
        // a question naming the name they gave as their own.
        let namesUser = state.userName.map { question.localizedCaseInsensitiveContains($0) } ?? false
        let continuesAboutUser = state.lastTurnAboutUser
            && TurnContext.refersBackToSomeone(question) && TurnContext.isQuestionLike(question)
        // Naming them without a question counts too ("Info über <name>", the
        // name alone): told the user's name before, the model made the user
        // a character from a computer game.
        let aboutUser = TurnContext.asksWhoTheUserIs(question)
            || (namesUser && outcome.introducedName == nil && !TurnContext.asksForCode(question)
                && (TurnContext.isQuestionLike(question) || TurnContext.asksWhoSomeoneIs(question)))
            || continuesAboutUser
        if aboutUser {
            state.lastTurnAboutUnknown = false
            state.lastTurnAboutUser = true
            outcome.fixed = TurnContext.fixedAnswer(
                for: question, hasImage: hasImage, personKnown: nil, appLanguage: appLanguage,
                fallbackLanguage: fallbackLanguage, rememberedFacts: rememberedFacts,
                asksAboutUser: true, userName: state.userName
            )
            return outcome
        }

        state.lastTurnAboutUser = false

        // The app's own developer is answered by the app.
        if TurnContext.mentionsDeveloper(question) {
            state.lastTurnAboutUnknown = false
            outcome.fixed = TurnContext.fixedAnswer(
                for: question, hasImage: hasImage, personKnown: nil, appLanguage: appLanguage,
                fallbackLanguage: fallbackLanguage, asksAboutUser: false
            )
            return outcome
        }

        // "Info über das Projekt ...": a project the model has never heard
        // of is said to be unknown, not described (see `askedProject`).
        if !hasImage, !TurnContext.asksForCode(question), let project = TurnContext.askedProject(in: question) {
            var known = false
            for prompt in TurnContext.projectProbes(question: question, project: project) {
                // Not asked, or anything but a no: the model answers.
                if await probe(prompt, 4).flatMap(TurnContext.yesOrNo) != false {
                    known = true
                    break
                }
            }
            if !known {
                state.lastTurnAboutUnknown = false
                let language = TurnContext.replyLanguage(for: question, appLanguage: appLanguage) ?? fallbackLanguage
                outcome.fixed = TurnContext.Phrases.for(language).unknownProject(project)
                return outcome
            }
        }

        // "Erzähl mir was über Igel-the-Lotti-Rocker": a name the user
        // listed or spoke of, or one of parts joined by hyphens. Asked
        // whom that message is about, the model named nobody, and then
        // wrote a pop group with a song from 2014 (see `UnknownSubject`).
        if !hasImage, !TurnContext.asksForCode(question),
           let candidate = UnknownSubject.candidate(
            in: question, knownNames: knownNames,
            notes: Self.notes(rememberedFacts: rememberedFacts, earlierUserMessages: earlierUserMessages),
            isKnownPlace: isKnownPlace
           ) {
            let verdict = await UnknownSubject.verdict(for: candidate, lookupIsOn: lookupIsOn, probe: probe)
            if verdict == .unknown || verdict == .unknownUnlessLookedUp {
                // Remembered as unknown only when that is settled: an
                // answer the lookup may still replace is not.
                state.lastTurnAboutUnknown = verdict == .unknown
                if verdict == .unknown, !state.unknownNames.contains(candidate.subject) {
                    state.unknownNames.append(candidate.subject)
                }
                outcome.personKnown = false
                outcome.unlessLookedUp = verdict == .unknownUnlessLookedUp
                let language = TurnContext.replyLanguage(for: question, appLanguage: appLanguage) ?? fallbackLanguage
                outcome.fixed = UnknownSubject.answer(for: candidate, language: language)
                return outcome
            }
            // The model knows it, and the user spoke of it: a name the
            // chat knows, which the guard has always left to the model.
            if !candidate.known.notes.isEmpty {
                state.lastTurnAboutUnknown = false
                return outcome
            }
        }

        // More about someone the model already said it does not know: by
        // name, or as "er"/"sie"/"him" in the very next question.
        let knownUnknown = state.unknownNames.first { question.localizedCaseInsensitiveContains($0) }

        // "Woher hast du diese Informationen?", "Bist du sicher?" about
        // such a person: answered by the app. Asked in the same chat after
        // a page about someone it did not know, the smallest model claimed
        // public sources, then said it has no internet, then wrote the
        // made-up life again.
        if !hasImage, !TurnContext.asksForCode(question), TurnContext.asksAboutSources(question),
           let name = knownUnknown ?? (state.lastTurnAboutUnknown ? state.unknownNames.last : nil) {
            state.lastTurnAboutUnknown = true
            outcome.personKnown = false
            let language = TurnContext.replyLanguage(for: question, appLanguage: appLanguage) ?? fallbackLanguage
            outcome.fixed = TurnContext.Phrases.for(language).noSourcesAnswer(name)
            return outcome
        }
        let continuesAboutUnknown = state.lastTurnAboutUnknown
            && TurnContext.refersBackToSomeone(question) && TurnContext.isQuestionLike(question)
        // "Erstelle eine Webseite für <name>": code about someone. Asked for
        // a page about a private person, the smallest model filled it with
        // a job and greetings it made up ("Du bist ein Designer").
        let codeAboutSomeone = TurnContext.asksForCode(question) && TurnContext.nameCandidate(in: question) != nil
        if knownUnknown != nil || continuesAboutUnknown {
            outcome.personKnown = false
        } else if codeAboutSomeone, namesUser {
            // The user's own page: the app knows their name and nothing else.
            outcome.personKnown = false
        } else if outcome.introducedName == nil,
                  TurnContext.isQuestionLike(question) || TurnContext.asksWhoSomeoneIs(question) || codeAboutSomeone,
                  let answer = await probe(TurnContext.nameProbe(for: question), 12) {
            var named = TurnContext.personName(fromProbe: answer, question: question)
            // "Info über Jonas von Halden" and a bare "Jonas von Halden"
            // are not questions, and the model named nobody in them; the
            // name-like phrase in the message is checked instead.
            if named == nil, TurnContext.asksWhoSomeoneIs(question) || codeAboutSomeone,
               let candidate = TurnContext.nameCandidate(in: question),
               await probe(TurnContext.personCheckProbe(for: candidate), 4).flatMap(TurnContext.yesOrNo) == true {
                named = candidate
            }
            if let name = named {
                if !(state.userName.map { name.localizedCaseInsensitiveContains($0) || $0.localizedCaseInsensitiveContains(name) } ?? false),
                   !TurnContext.mentionsDeveloper(name),
                   let knows = await probe(TurnContext.identityProbe(for: name), 4).flatMap(TurnContext.yesOrNo) {
                    outcome.personKnown = knows
                    if !knows, !state.unknownNames.contains(name) { state.unknownNames.append(name) }
                }
            } else {
                outcome.noNamedPerson = true
            }
        }

        state.lastTurnAboutUnknown = outcome.personKnown == false
        outcome.fixed = TurnContext.fixedAnswer(
            for: question, hasImage: hasImage, personKnown: outcome.personKnown, appLanguage: appLanguage,
            fallbackLanguage: fallbackLanguage, asksAboutUser: false
        )
        return outcome
    }
}
