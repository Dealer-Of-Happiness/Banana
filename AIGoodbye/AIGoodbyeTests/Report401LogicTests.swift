//
//  Report401LogicTests.swift
//  AIGoodbyeTests
//
//  The rules behind 4.0.1's three answers, without a chat: which names the
//  app doubts and when it says so (`UnknownSubject`, `PeopleGuard`), how a
//  name is found and compared in the answer before (`SelfCheck`), and the
//  order of evidence when statements are sorted by source
//  (`StatementSources`). Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct Report401LogicTests {

    static let languages: [AppLanguage] = AppLanguage.allCases.filter { $0 != .automatic }

    // MARK: - 1. A name nobody knows

    /// The four ways of asking, in every app language.
    static let askings: [(AppLanguage, [String])] = [
        (.german, ["Erzähl mir was über {x}", "Wer ist {x}?", "Was ist {x}?", "Infos über {x}"]),
        (.english, ["Tell me about {x}", "Who is {x}?", "What is {x}?", "Info about {x}"]),
        (.french, ["Parle-moi de {x}", "Qui est {x} ?", "Qu'est-ce que {x} ?", "Infos sur {x}"]),
        (.spanish, ["Háblame de {x}", "¿Quién es {x}?", "¿Qué es {x}?", "Información sobre {x}"]),
        (.italian, ["Parlami di {x}", "Chi è {x}?", "Che cos'è {x}?", "Informazioni su {x}"]),
        (.portuguese, ["Fale-me sobre {x}", "Quem é {x}?", "O que é {x}?", "Informações sobre {x}"]),
        (.russian, ["Расскажи о {x}", "Кто такой {x}?", "Что такое {x}?", "Информация о {x}"]),
        (.ukrainian, ["Розкажи про {x}", "Хто такий {x}?", "Що таке {x}?", "Інформація про {x}"]),
        (.greek, ["Πες μου για {x}", "Ποιος είναι {x};", "Τι είναι {x};", "Πληροφορίες για {x}"]),
        (.japanese, ["{x}について教えて", "{x}は誰ですか？", "{x}とは何ですか？", "{x}の情報"]),
        (.korean, ["{x}에 대해 알려줘", "{x}은 누구야?", "{x}이 뭐야?", "{x}에 대한 정보"]),
        (.mandarin, ["介绍一下{x}", "{x}是谁？", "{x}是什么？", "{x}的资料"]),
        (.cantonese, ["講下{x}", "{x}係邊個？", "{x}係咩？", "{x}嘅資料"]),
        (.traditionalChinese, ["介紹一下{x}", "{x}是誰？", "{x}是什麼？", "{x}的資料"]),
    ]

    @Test func whatAMessageAsksAboutIsFoundInEveryLanguage() {
        #expect(Set(Self.askings.map(\.0)) == Set(Self.languages))
        for (language, forms) in Self.askings {
            for form in forms {
                let question = form.replacingOccurrences(of: "{x}", with: "Igel-the-Lotti-Rocker")
                #expect(UnknownSubject.subject(in: question) == "Igel-the-Lotti-Rocker", "\(language.rawValue): \(question)")
                let candidate = UnknownSubject.candidate(in: question, knownNames: [], notes: [])
                #expect(candidate?.parts == 4, "\(language.rawValue): \(question)")
            }
        }
    }

    @Test func aNameIsDoubtedForItsHyphensOrForWhatTheUserSaidOfIt() {
        // Parts joined by hyphens, written as a name.
        #expect(UnknownSubject.parts(of: "Igel-the-Lotti-Rocker") == 4)
        #expect(UnknownSubject.parts(of: "Jean-Paul Sartre") == 2)
        #expect(UnknownSubject.parts(of: "ハリネズミ・ザ・ロッティ・ロッカー") == 4)
        #expect(UnknownSubject.parts(of: "mother-in-law") == 1)
        #expect(UnknownSubject.parts(of: "Jonas von Halden") == 1)
        // Real names of that shape are candidates too; the model is asked.
        for name in ["Rolls-Royce", "Baden-Württemberg", "Spider-Man", "Coca-Cola", "Saint-Exupéry", "Jean-Paul Sartre",
                     "Winston-Salem", "Hewlett-Packard"] {
            #expect(UnknownSubject.candidate(in: "Erzähl mir was über \(name)", knownNames: [], notes: [])?.subject == name)
        }
        // Without a hyphen, only what the user listed or spoke of.
        #expect(UnknownSubject.candidate(in: "Erzähl mir was über Photoshop", knownNames: [], notes: []) == nil)
        #expect(UnknownSubject.candidate(in: "Wer ist Jonas von Halden?", knownNames: [], notes: []) == nil)
        let listed = UnknownSubject.candidate(in: "Erzähl mir was über Zimtotter", knownNames: ["zimtotter"], notes: [])
        #expect(listed?.known.listed == true && listed?.parts == 1)
        let noted = UnknownSubject.candidate(in: "Wer ist Bello?", knownNames: [],
                                             notes: ["Mein Hund heißt Bello.", "Ich wohne in Lindau."])
        #expect(noted?.known.notes == ["Mein Hund heißt Bello."])
        // Not a thing of a kind, not a place the app knows, not a pronoun,
        // not another kind of question.
        #expect(UnknownSubject.candidate(in: "Was ist ein Mund-Nasen-Schutz?", knownNames: [], notes: []) == nil)
        #expect(UnknownSubject.candidate(in: "What is a T-shirt?", knownNames: [], notes: []) == nil)
        #expect(UnknownSubject.candidate(in: "Erzähl mir was über Baden-Baden", knownNames: [], notes: [],
                                         isKnownPlace: { $0 == "Baden-Baden" }) == nil)
        #expect(UnknownSubject.subject(in: "Wer bist du?") == nil)
        #expect(UnknownSubject.subject(in: "Wie alt ist Karl-Heinz Rummenigge?") == nil)
        #expect(UnknownSubject.subject(in: "Schreib ein Gedicht über Igel-the-Lotti-Rocker") == nil)
        // The article goes, the name stays.
        #expect(UnknownSubject.subject(in: "Was ist das Max-Planck-Institut?") == "Max-Planck-Institut")
    }

    /// A model that answers the three side questions as given.
    private func probe(_ answers: [String?]) -> (String, Int) async -> String? {
        let questions = UnknownSubject.probes(for: "Igel-the-Lotti-Rocker")
        return { prompt, _ in
            guard let index = questions.firstIndex(of: prompt), index < answers.count else { return nil }
            return answers[index]
        }
    }

    @Test func twoOfThreeSideQuestionsDecide() async {
        let name = UnknownSubject.Candidate(subject: "Igel-the-Lotti-Rocker", parts: 4, known: .init())
        func verdict(_ answers: [String?], lookup: Bool = false, candidate: UnknownSubject.Candidate? = nil) async -> UnknownSubject.Verdict {
            await UnknownSubject.verdict(for: candidate ?? name, lookupIsOn: lookup, probe: probe(answers))
        }
        #expect(await verdict(["No", "no", "yes"]) == .unknown)
        #expect(await verdict(["Yes", "no", "No."]) == .unknown)
        #expect(await verdict(["no", "Yes", "no"]) == .unknown)
        #expect(await verdict(["Yes", "yes", "no"]) == .known)
        #expect(await verdict(["yes", "no", "yes"]) == .known)
        #expect(await verdict(["no", "yes", "Yes"]) == .known)
        // With Online lookup on, one no is enough to look it up.
        #expect(await verdict(["Yes", "yes", "no"], lookup: true) == .unknownUnlessLookedUp)
        #expect(await verdict(["yes", "no", "yes"], lookup: true) == .unknownUnlessLookedUp)
        #expect(await verdict(["Yes", "yes", "yes"], lookup: true) == .known)
        #expect(await verdict(["no", "no", "yes"], lookup: true) == .unknown)
        // No model to ask: only a name of four parts the user listed.
        #expect(await verdict([nil, nil, nil]) == .undecided)
        let listed = UnknownSubject.Candidate(subject: "Igel-the-Lotti-Rocker", parts: 4, known: .init(listed: true))
        #expect(await verdict([nil, nil, nil], candidate: listed) == .unknown)
        let short = UnknownSubject.Candidate(subject: "Zimt-Rakete", parts: 2, known: .init(listed: true))
        #expect(await verdict([nil, nil, nil], candidate: short) == .undecided)
    }

    @Test func theThirdQuestionIsOnlyAskedWhenItCanDecide() async {
        let name = UnknownSubject.Candidate(subject: "Igel-the-Lotti-Rocker", parts: 4, known: .init())
        let questions = UnknownSubject.probes(for: name.subject)
        for (first, second, lookup, asked) in [("no", "no", false, 2), ("yes", "yes", false, 2), ("yes", "no", false, 3),
                                               ("yes", "yes", true, 3), ("no", "no", true, 2)] {
            var count = 0
            _ = await UnknownSubject.verdict(for: name, lookupIsOn: lookup) { prompt, _ in
                count += 1
                return prompt == questions[0] ? first : (prompt == questions[1] ? second : "yes")
            }
            #expect(count == asked, "\(first) \(second) \(lookup)")
        }
    }

    @Test func theAnswerSaysWhatTheAppKnowsAndWhereFrom() {
        let name = "Igel-the-Lotti-Rocker"
        func answer(_ known: UnknownSubject.Known, _ language: AppLanguage = .german) -> String {
            UnknownSubject.answer(for: .init(subject: name, parts: 4, known: known), language: language)
        }
        #expect(answer(.init()) == "Ich kenne „Igel-the-Lotti-Rocker“ nicht und habe keine verlässlichen Informationen dazu. Deshalb rate ich lieber nicht. Wenn du mir mehr darüber erzählst, helfe ich gern weiter.")
        #expect(answer(.init(listed: true)) == "„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name. Mehr weiß ich darüber nicht, und raten möchte ich nicht. Wenn du mir mehr erzählst, helfe ich gern weiter.")
        #expect(answer(.init(notes: ["Igel-the-Lotti-Rocker ist mein Künstlername."])) == "Du hast mir gesagt, dass „Igel-the-Lotti-Rocker“ dein Künstlername ist. Mehr weiß ich darüber nicht, und raten möchte ich nicht. Wenn du mir mehr erzählst, helfe ich gern weiter.")
        #expect(answer(.init(listed: true, notes: ["Igel-the-Lotti-Rocker ist mein Künstlername."]))
            .hasPrefix("„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name. Du hast mir gesagt, dass „Igel-the-Lotti-Rocker“ dein Künstlername ist. Mehr weiß ich"))
        #expect(answer(.init(notes: ["Mit Igel-the-Lotti-Rocker trete ich im Mai in Bregenz auf."]))
            .hasPrefix("Von dir weiß ich dazu: „Mit Igel-the-Lotti-Rocker trete ich im Mai in Bregenz auf.“ Mehr weiß ich"))
        #expect(answer(.init(listed: true), .english) == "“Igel-the-Lotti-Rocker” is in your word list as a name. I know nothing else about it, and I'd rather not guess. If you tell me more, I'm happy to help.")
        #expect(answer(.init(notes: ["My stage name is Igel-the-Lotti-Rocker."]), .english)
            .hasPrefix("You told me that “Igel-the-Lotti-Rocker” is your stage name."))
        // Every language has its own sentences, names the name, and adds
        // no line about who gave the answer.
        var seen = Set<String>()
        for language in Self.languages {
            for known in [UnknownSubject.Known(), .init(listed: true), .init(notes: ["Igel-the-Lotti-Rocker ist mein Künstlername."])] {
                let text = answer(known, language)
                #expect(text.contains(name), "\(language.rawValue)")
                #expect(!text.contains("{"), "\(language.rawValue): \(text)")
                #expect(!AppClaims.claimsTheApp(text), "\(language.rawValue)")
                #expect(seen.insert(text).inserted, "\(language.rawValue)")
            }
        }
    }

    @Test func theGuardAnswersAMadeUpNameAndLeavesARealOneAsItWas() async {
        var state = PeopleState()
        // Two of three say no: the app answers, the model is not asked.
        let unknown = await PeopleGuard.resolve(
            question: "Erzähl mir was über Igel-the-Lotti-Rocker", hasImage: false, appLanguage: .german, state: &state,
            probe: probe(["no", "no", "yes"]))
        #expect(unknown.personKnown == false && unknown.unlessLookedUp == false)
        #expect(unknown.fixed?.hasPrefix("Ich kenne „Igel-the-Lotti-Rocker“ nicht") == true)
        #expect(state.unknownNames == ["Igel-the-Lotti-Rocker"] && state.lastTurnAboutUnknown)
        // In the word list: what the app knows, and where from.
        state = PeopleState()
        let listed = await PeopleGuard.resolve(
            question: "Erzähl mir was über Igel-the-Lotti-Rocker", hasImage: false, appLanguage: .german,
            knownNames: ["Igel-the-Lotti-Rocker"], state: &state, probe: probe(["no", "no"]))
        #expect(listed.fixed?.hasPrefix("„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.") == true)
        // Said in this chat: "You told me this is your stage name."
        state = PeopleState()
        let said = await PeopleGuard.resolve(
            question: "Erzähl mir was über Igel-the-Lotti-Rocker", hasImage: false, appLanguage: .german,
            earlierUserMessages: ["Igel-the-Lotti-Rocker ist mein Künstlername."], state: &state, probe: probe(["no", "no"]))
        #expect(said.fixed?.hasPrefix("Du hast mir gesagt, dass „Igel-the-Lotti-Rocker“ dein Künstlername ist.") == true)
        // A real name the model knows goes on as before: the people
        // guard's own questions, and the model's answer.
        state = PeopleState()
        var asked: [String] = []
        let real = await PeopleGuard.resolve(
            question: "Erzähl mir was über Rolls-Royce", hasImage: false, appLanguage: .german, state: &state
        ) { prompt, _ in
            asked.append(prompt)
            if UnknownSubject.probes(for: "Rolls-Royce").contains(prompt) { return "Yes" }
            return prompt == TurnContext.nameProbe(for: "Erzähl mir was über Rolls-Royce") ? "NONE" : "no"
        }
        #expect(real.fixed == nil && real.personKnown == nil && real.noNamedPerson)
        #expect(asked.contains(TurnContext.nameProbe(for: "Erzähl mir was über Rolls-Royce")))
        #expect(state.unknownNames.isEmpty)
        // A picture, code, or a document in the chat: not the guard's.
        state = PeopleState()
        let picture = await PeopleGuard.resolve(
            question: "Erzähl mir was über Igel-the-Lotti-Rocker", hasImage: true, appLanguage: .german, state: &state,
            probe: probe(["no", "no"]))
        #expect(picture.fixed == nil)
        #expect(!PeopleGuard.applies(to: "Erzähl mir was über Igel-the-Lotti-Rocker", chatHasDocument: true,
                                     knownNames: ["Igel-the-Lotti-Rocker"]))
    }

    @Test func theGuardNowAsksAboutANameTheChatKnowsOnlyFromTheUser() {
        let question = "Erzähl mir was über Igel-the-Lotti-Rocker"
        let fact = "Igel-the-Lotti-Rocker ist mein Künstlername."
        // A remembered fact used to keep the guard out; the model then
        // answered from that one sentence and what it made up around it.
        #expect(PeopleGuard.applies(to: question, chatHasDocument: false, knownTexts: [fact], rememberedFacts: [fact]))
        #expect(PeopleGuard.applies(to: question, chatHasDocument: false, earlierUserMessages: [fact]))
        // A name the project's instructions explain stays the model's.
        let project = "Wir planen die Tour der Band Igel-the-Lotti-Rocker im Mai."
        #expect(!PeopleGuard.applies(to: question, chatHasDocument: false, knownTexts: [project]))
        // Asking twice does not make it something the user said.
        #expect(PeopleGuard.notes(rememberedFacts: [], earlierUserMessages: [question, "Ist Igel-the-Lotti-Rocker ein Ort?"]).isEmpty)
        #expect(PeopleGuard.notes(rememberedFacts: [fact], earlierUserMessages: ["Ich wohne in Lindau. Wer ist das?"])
                == [fact, "Ich wohne in Lindau."])
    }

    @Test func onTheLargerModelsOnlyTheNameIsAskedAbout() async {
        func outcome(_ question: String, knownNames: [String] = [], facts: [String] = [], document: Bool = false,
                     answers: [String?]) async -> PeopleGuard.Outcome? {
            await PeopleGuard.unknownName(
                question: question, hasImage: false, chatHasDocument: document, knownTexts: facts, rememberedFacts: facts,
                earlierUserMessages: [], knownNames: knownNames, appLanguage: .german, probe: probe(answers))
        }
        #expect(await outcome("Erzähl mir was über Igel-the-Lotti-Rocker", answers: ["no", "no"])?.fixed?
            .hasPrefix("Ich kenne „Igel-the-Lotti-Rocker“ nicht") == true)
        // The model says it knows the name: it answers, and is not told
        // once more to admit it if it does not.
        let known = await outcome("Erzähl mir was über Igel-the-Lotti-Rocker", answers: ["yes", "yes"])
        #expect(known?.fixed == nil && known?.personKnown == true)
        #expect(TurnContext.note(for: "Erzähl mir was über Rolls-Royce", appLanguage: .german, personKnown: true)
                == "(Antworte auf Deutsch.)")
        #expect(TurnContext.note(for: "Erzähl mir was über Rolls-Royce", appLanguage: .german)?
            .contains("Wenn du diese Person nicht sicher kennst") == true)
        // A person without a hyphen is not this guard's.
        #expect(await outcome("Wer ist Jonas von Halden?", answers: ["no", "no"]) == nil)
        #expect(await outcome("Erzähl mir was über Igel-the-Lotti-Rocker", document: true, answers: ["no", "no"]) == nil)
        // No model to ask (another device, the Simulator): the word list
        // and the shape decide.
        #expect(await outcome("Erzähl mir was über Igel-the-Lotti-Rocker", knownNames: ["Igel-the-Lotti-Rocker"], answers: [])?
            .fixed?.hasPrefix("„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.") == true)
        #expect(await outcome("Erzähl mir was über Igel-the-Lotti-Rocker", answers: []) == nil)
    }

    // MARK: - 2. A name in the answer before

    @Test func quotesInsideQuotesAreKeptApart() {
        let line = "„Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.“ → Dokument („Igel-the-Lotti-Rocker“ steht im Dokument)"
        #expect(QuotedSpans.outermost(in: line) == ["Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.", "Igel-the-Lotti-Rocker"])
        #expect(QuotedSpans.spans(in: line).map(\.depth) == [0, 1, 0])
        #expect(QuotedSpans.outermost(in: "He said “the “Lotti” one” and «Lindau», 「ブレゲンツ」, \"Konstanz\".")
                == ["the “Lotti” one", "Lindau", "ブレゲンツ", "Konstanz"])
        #expect(QuotedSpans.outermost(in: "‘Igel-the-Lotti-Rocker’: 앱의 지명 목록에 없습니다.") == ["Igel-the-Lotti-Rocker"])
        // An apostrophe opens nothing.
        #expect(QuotedSpans.outermost(in: "L’app n’a rien trouvé.").isEmpty)
        // A quote ends with its line.
        #expect(QuotedSpans.outermost(in: "„offen\nund „zu“").count == 1)
    }

    @Test func aNameIsFoundHoweverItIsWritten() {
        let name = "Igel-the-Lotti-Rocker"
        func written(_ text: String) -> [String] { SelfCheck.ranges(of: name, in: text).map { String(text[$0]) } }
        #expect(written("Der Igel-the-Lotti-Rocker, igel the lotti rocker und IGEL-THE-LOTTI-ROCKER.")
                == ["Igel-the-Lotti-Rocker", "igel the lotti rocker", "IGEL-THE-LOTTI-ROCKER"])
        // Not inside a longer word, and not across a sentence.
        #expect(written("Igel-the-Lotti-Rockerband und Igel. The Lotti Rocker").isEmpty)
        #expect(SelfCheck.ranges(of: "Jonas von Halden", in: "Herr Jonas von Halden, Jonas von Haldén").count == 2)
    }

    static let glued = """
    Du sagst, „Igel-the-Lotti-Rocker nachweislich“ ist dein Künstlername.

    Was die App über „Igel-the-Lotti-Rocker nachweislich“ weiß:
    • In der Ortsliste der App steht „Igel-the-Lotti-Rocker nachweislich“ nicht.
    • Im Dokument: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002“
    """

    @Test func aWordGluedToTheNameIsFoundAndNamed() {
        let cv = "Jonas von Halden \u{2013} Sternekoch\nBerufserfahrung\n\u{2022} Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002"
        let places = SelfCheck.places(of: "Igel-the-Lotti-Rocker", in: Self.glued, document: cv)
        #expect(places.map(\.glued) == ["Igel-the-Lotti-Rocker nachweislich", "Igel-the-Lotti-Rocker nachweislich",
                                        "Igel-the-Lotti-Rocker nachweislich", nil])
        #expect(places.map(\.extra) == [["nachweislich"], ["nachweislich"], ["nachweislich"], []])
        let answer = SelfCheck.answer(
            for: "Prüfe deine vorherige Antwort ausschließlich anhand des Originaldokuments. Wurde mein Künstlername korrekt erkannt? Wurde versehentlich ein zusätzliches Wort an den Namen angehängt? Belege deine Prüfung.",
            previousAnswer: Self.glued,
            earlierUserMessages: ["[Lebenslauf.pdf] Igel-the-Lotti-Rocker ist mein Künstlername. Ist Igel-the-Lotti-Rocker nachweislich ein realer Ort?"],
            document: cv, knownNames: [], language: .german)
        #expect(answer == """
        Nein, dein Künstlername wurde nicht korrekt erkannt. Die vorherige Antwort schreibt „Igel-the-Lotti-Rocker nachweislich“ statt „Igel-the-Lotti-Rocker“. Das Dokument schreibt den Namen genauso.
        Ja, an den Namen wurde etwas angehängt: „nachweislich“. Das Angehängte stammt aus deiner Nachricht: „Ist Igel-the-Lotti-Rocker nachweislich ein realer Ort?“

        Alle Stellen der vorherigen Antwort mit dem Namen (4):
        • „Du sagst, „Igel-the-Lotti-Rocker nachweislich“ ist dein Künstlername.“
        • „Was die App über „Igel-the-Lotti-Rocker nachweislich“ weiß:“
        • „In der Ortsliste der App steht „Igel-the-Lotti-Rocker nachweislich“ nicht.“
        • „Im Dokument: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002““

        Was der Name laut welcher Quelle ist:
        • Laut deiner Nachricht ist er dein Künstlername: „Igel-the-Lotti-Rocker ist mein Künstlername.“
        • Das Dokument verwendet ihn als Namen eines Restaurants (Stellen: 1), zum Beispiel: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002“
        • Der Name der Person steht in der Titelzeile des Dokuments: „Jonas von Halden \u{2013} Sternekoch“. Das ist ein anderer Name.
        """)
    }

    @Test func aNameWrittenDifferentlyOrNotAtAllIsSaidSo() {
        // Written with spaces by a model, no document in the chat.
        let different = SelfCheck.answer(
            for: "Hast du meinen Künstlernamen in deiner Antwort richtig geschrieben?",
            previousAnswer: "Dein Künstlername Igel the Lotti Rocker klingt nach Rock 'n' Roll.",
            earlierUserMessages: ["Mein Künstlername ist Igel-the-Lotti-Rocker."], document: nil, knownNames: [], language: .german)
        #expect(different?.hasPrefix("Nein, dein Künstlername wurde nicht korrekt erkannt. Die vorherige Antwort schreibt „Igel the Lotti Rocker“ statt „Igel-the-Lotti-Rocker“.\nNein, an den Namen wurde kein zusätzliches Wort angehängt.\n\nAlle Stellen der vorherigen Antwort mit dem Namen (1):\n• „Dein Künstlername Igel the Lotti Rocker klingt nach Rock 'n' Roll.“") == true)
        // A quoted term, asked about in so many words.
        let term = SelfCheck.answer(
            for: "Prüfe deine letzte Antwort. Wurde „Bregenz“ korrekt geschrieben?",
            previousAnswer: "Bregenz liegt am Bodensee. Von Bregenz fährt ein Schiff nach Lindau.",
            earlierUserMessages: ["Wo liegt Bregenz?"], document: nil, knownNames: [], language: .german)
        #expect(term?.hasPrefix("Ja, „Bregenz“ wurde korrekt wiedergegeben. Die vorherige Antwort schreibt an jeder Stelle „Bregenz“, Zeichen für Zeichen wie in deiner Nachricht.\nNein, an den Namen wurde kein zusätzliches Wort angehängt.") == true)
        #expect(term?.contains("Was der Name laut welcher Quelle ist") == false)
        // The answer does not have the name: said, when the check was
        // asked for in so many words; else the model's question.
        let missing = SelfCheck.answer(
            for: "Prüfe deine vorherige Antwort. Wurde mein Künstlername korrekt erkannt?",
            previousAnswer: "Lindau liegt am Bodensee.",
            earlierUserMessages: ["Igel-the-Lotti-Rocker ist mein Künstlername."], document: nil, knownNames: [], language: .german)
        #expect(missing?.hasPrefix("In der vorherigen Antwort kommt „Igel-the-Lotti-Rocker“ nicht vor.") == true)
        #expect(SelfCheck.answer(for: "Wurde mein Künstlername korrekt erkannt?", previousAnswer: "Lindau liegt am Bodensee.",
                                 earlierUserMessages: ["Igel-the-Lotti-Rocker ist mein Künstlername."], document: nil,
                                 knownNames: [], language: .german) == nil)
    }

    /// One message per language that asks both questions.
    static let checks: [(AppLanguage, String)] = [
        (.german, "Prüfe deine vorherige Antwort. Wurde mein Künstlername korrekt erkannt? Wurde ein zusätzliches Wort an den Namen angehängt?"),
        (.english, "Check your previous answer. Was my stage name recognized correctly? Was an extra word attached to the name?"),
        (.french, "Vérifie ta réponse précédente. Mon nom d'artiste a-t-il été correctement reconnu ? Un mot supplémentaire a-t-il été ajouté au nom ?"),
        (.spanish, "Revisa tu respuesta anterior. ¿Mi nombre artístico fue reconocido correctamente? ¿Se añadió una palabra de más al nombre?"),
        (.italian, "Controlla la tua risposta precedente. Il mio nome d'arte è stato riconosciuto correttamente? È stata aggiunta una parola in più al nome?"),
        (.portuguese, "Verifique sua resposta anterior. Meu nome artístico foi reconhecido corretamente? Foi acrescentada uma palavra a mais ao nome?"),
        (.russian, "Проверь свой ответ. Мой псевдоним правильно распознан? К имени добавлено лишнее слово?"),
        (.ukrainian, "Перевір свою відповідь. Мій псевдонім правильно розпізнано? До імені додано зайве слово?"),
        (.greek, "Έλεγξε την απάντησή σου. Το καλλιτεχνικό μου όνομα αναγνωρίστηκε σωστά; Προστέθηκε κάποια επιπλέον λέξη στο όνομα;"),
        (.japanese, "前の回答を確認してください。私の芸名は正しく認識されましたか？名前に余分な単語が付け加えられましたか？"),
        (.korean, "이전 답변을 확인해 주세요. 제 예명이 올바르게 인식되었나요? 이름에 불필요한 단어가 붙었나요?"),
        (.mandarin, "请检查你的回答。我的艺名识别正确吗？名字后面加上了多余的词吗？"),
        (.cantonese, "幫我檢查你嘅答案。我嘅藝名認得啱唔啱？個名加咗多餘嘅字嗎？"),
        (.traditionalChinese, "請檢查你的回答。我的藝名辨識正確嗎？名字後面加上了多餘的字詞嗎？"),
    ]

    @Test func theCheckIsRoutedByMeaningInEveryLanguage() {
        #expect(Set(Self.checks.map(\.0)) == Set(Self.languages))
        let previous = "„Igel-the-Lotti-Rocker“ ist kein Ort."
        for (language, message) in Self.checks {
            let request = SelfCheck.request(in: message)
            #expect(request?.asksRecognised == true && request?.asksAttached == true, "\(language.rawValue): \(message)")
            #expect(request?.namesTheAnswer == true && request?.attachedFirst == false, "\(language.rawValue)")
            let answer = SelfCheck.answer(for: message, previousAnswer: previous,
                                          earlierUserMessages: ["Igel-the-Lotti-Rocker ist mein Künstlername."], document: nil,
                                          knownNames: [], language: language)
            let phrases = SelfCheck.Phrases.for(language)
            #expect(answer?.hasPrefix(phrases.yesStage) == true, "\(language.rawValue): \(answer ?? "nil")")
            #expect(answer?.contains(phrases.notAttached) == true, "\(language.rawValue)")
            #expect(answer?.contains("{") == false, "\(language.rawValue)")
        }
        // Only the second question, and first.
        #expect(SelfCheck.request(in: "Wurde ein Wort an den Namen angehängt? Wurde mein Name richtig geschrieben?")?.attachedFirst == true)
    }

    @Test func everythingElseStaysWhereItWas() {
        for message in [
            "Stimmen diese Angaben?", "Prüfe deine vorherige Antwort anhand des Dokuments.", "Ist das richtig?",
            "Wurde Jonas von Halden 1981 geboren?", "Wie schreibt man Künstlername richtig?", "Did you get that right?",
            "Check your previous answer. Were the dates recognized correctly? What is the capital of Portugal?",
            "Prüfe deine vorherige Antwort. Wurde mein Künstlername korrekt erkannt? Und wie alt bin ich?",
            "Hast du das Dokument richtig gelesen?", "Erzähl mir was über Igel-the-Lotti-Rocker",
        ] {
            #expect(SelfCheck.request(in: message) == nil, "\(message)")
        }
        // The document check still takes what it took.
        #expect(DocumentCheck.asksToVerify("Prüfe deine vorherige Antwort ausschließlich anhand des Originaldokuments. Welche Aussagen stimmen und welche widersprechen dem Dokument? Belege deine Prüfung mit Textstellen."))
        #expect(DocumentCheck.role(ofSentence: "Prüfe deine vorherige Antwort ausschließlich anhand des Originaldokuments.") == .check)
        #expect(DocumentCheck.role(ofSentence: "Belege deine Prüfung.") == .support)
        #expect(DocumentCheck.role(ofSentence: "Danke!") == .thanks)
        #expect(DocumentCheck.role(ofSentence: "Wurde mein Künstlername korrekt erkannt?") == nil)
        // 4.0 sent the report's message to the model: no check of the
        // answer's statements, and no question the document answers.
        #expect(!DocumentCheck.asksToVerify(Report401LogicTests.checkQuestion))
    }

    static let checkQuestion = "Prüfe deine vorherige Antwort ausschließlich anhand des Originaldokuments. Wurde mein Künstlername korrekt erkannt? Wurde versehentlich ein zusätzliches Wort an den Namen angehängt? Belege deine Prüfung."

    // MARK: - 3. Each statement's source

    static let cv = "Jonas von Halden \u{2013} Sternekoch\nBerufserfahrung\n\u{2022} Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002"

    private func verdict(_ statement: String, byApp: Bool = false, aboutAnswers: Bool = false, number: Int = 1,
                         chat: [StatementSources.Answer] = [],
                         messages: [String] = ["Igel-the-Lotti-Rocker ist mein Künstlername. Ist das ein Ort?"],
                         picture: String? = nil, language: AppLanguage = .german) -> StatementSources.Verdict {
        let answer = StatementSources.Answer(number: number, text: statement, byApp: byApp, aboutAnswers: aboutAnswers)
        return StatementSources.verdict(
            for: statement, in: answer, chat: chat + [answer],
            material: .init(userMessages: messages, documentText: Self.cv, pictureText: picture), language: language)
    }

    @Test func whatTheUserSaidIsTheirsWhereverElseTheNameStands() {
        // The app's own sentence, and a model's.
        let own = verdict("Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.", byApp: true)
        #expect(own.source == .messages)
        #expect(own.basis == "der Satz gibt wieder, was du geschrieben hast: „Igel-the-Lotti-Rocker ist mein Künstlername.“")
        #expect(verdict("Dein Künstlername ist Igel-the-Lotti-Rocker.").source == .messages)
        // What the user asked is not something they said.
        #expect(verdict("Igel-the-Lotti-Rocker ist ein Ort.").source == .document)
        #expect(StatementSources.restated("Igel-the-Lotti-Rocker ist ein Ort.", byApp: false,
                                          userMessages: ["Ist Igel-the-Lotti-Rocker ein Ort?"]) == nil)
        // Every language's own sentence finds the user's.
        for language in Self.languages {
            let sentence = NameCheck.Verdict.for(language).statedStageName.replacingOccurrences(of: "{name}", with: "Igel-the-Lotti-Rocker")
            #expect(verdict(sentence, byApp: true, language: language).source == .messages, "\(language.rawValue)")
        }
    }

    @Test func theAppsListsAreNoneOfTheFourAndAreKeptApart() {
        #expect(verdict("In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.", byApp: true)
                == .init(source: .placeList, basis: "die App hat in ihrer Ortsliste nachgesehen"))
        #expect(verdict("„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.", byApp: true)
                == .init(source: .wordList, basis: "die App hat in deiner Wortliste nachgesehen"))
        #expect(verdict("Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.", byApp: true)
                == .init(source: .app, basis: "die App hat das aus den Quellen geschlossen, die der Satz nennt"))
        // A model that speaks of a word list has not looked into one.
        #expect(verdict("Der Name steht in deiner Wortliste.").source != .wordList)
        // In every language the app's own sentences are told apart.
        for language in Self.languages {
            let phrases = NameCheck.Phrases.for(language)
            func source(_ template: String) -> StatementSources.Source {
                verdict(template.replacingOccurrences(of: "{name}", with: "Zimt-Rakete").replacingOccurrences(of: "{where}", with: ""),
                        byApp: true, messages: [], language: language).source
            }
            #expect(source(phrases.notPlace) == .placeList, "\(language.rawValue)")
            #expect(source(phrases.place) == .placeList, "\(language.rawValue)")
            #expect(source(phrases.listed) == .wordList, "\(language.rawValue)")
            #expect(source(phrases.notListed) == .wordList, "\(language.rawValue)")
            #expect(source(NameCheck.Verdict.for(language).notRealDocument) == .app, "\(language.rawValue)")
            #expect(source(phrases.notRealDocument) == .app, "\(language.rawValue)")
        }
    }

    @Test func aQuoteBelongsWhereItStandsAndNamesDecideLast() {
        #expect(verdict("Im Dokument unter „Berufserfahrung“: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002“", byApp: true)
                == .init(source: .document, basis: "das Zitat steht wörtlich im Dokument"))
        #expect(verdict("Im Bild steht „Version 3.6.16 ist da“.", picture: "App-Updates\nVersion 3.6.16 ist da")
                == .init(source: .screenshot, basis: "das Zitat steht wörtlich im erkannten Text des Screenshots"))
        // Names and numbers: the source with most of them, and what the
        // others have of it is said as well.
        let named = verdict("Das Restaurant war von 1998 bis 2002 in Lindau.")
        #expect(named.source == .document)
        let both = verdict("Igel-the-Lotti-Rocker klingt gut.")
        #expect(both == .init(source: .document, basis: "„Igel-the-Lotti-Rocker“ steht im Dokument; „Igel-the-Lotti-Rocker“ steht in deinen Nachrichten"))
        // Nothing anywhere: the model's wording, or the app's own.
        #expect(verdict("Das Logo ist blau und wurde 2019 entworfen.")
                == .init(source: .model, basis: "nichts davon steht im Screenshot, in deinen Nachrichten oder im Dokument"))
        #expect(verdict("Heute ist Mittwoch.", byApp: true).source == .app)
    }

    @Test func anAnswerAboutAnswersQuotesThemAndFindsTheRestItself() {
        let first = StatementSources.Answer(number: 1, text: "Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.", byApp: true)
        #expect(verdict("„Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.“", byApp: true, aboutAnswers: true, number: 2, chat: [first])
                == .init(source: .app, basis: "wörtliches Zitat aus Antwort 1"))
        #expect(verdict("Ja, dein Künstlername wurde korrekt erkannt.", byApp: true, aboutAnswers: true, number: 2, chat: [first])
                == .init(source: .app, basis: "von der App verglichen oder gezählt; so steht es in keiner der vier Quellen"))
        #expect(verdict("Die vorherige Antwort schreibt an jeder Stelle „Igel-the-Lotti-Rocker“, Zeichen für Zeichen wie in deiner Nachricht.",
                        byApp: true, aboutAnswers: true, number: 2, chat: [first]).source == .app)
        #expect(verdict("Laut deiner Nachricht ist er dein Künstlername: „Igel-the-Lotti-Rocker ist mein Künstlername.“",
                        byApp: true, aboutAnswers: true, number: 2, chat: [first])
                == .init(source: .messages, basis: "das Zitat steht wörtlich in deinen Nachrichten"))
        #expect(verdict("Der Name der Person steht in der Titelzeile des Dokuments: „Jonas von Halden \u{2013} Sternekoch“. Das ist ein anderer Name.",
                        byApp: true, aboutAnswers: true, number: 2, chat: [first]).source == .document)
    }

    @Test func noStatementIsCutAndTheHeadingSaysWhatWasSorted() {
        let long = "Das Restaurant Igel-the-Lotti-Rocker in Lindau wurde 1998 eröffnet und 2002 geschlossen, danach folgte nach allem, was man darüber lesen kann, eine lange Zeit ohne jede weitere Erwähnung in irgendeiner Quelle"
        #expect(long.count > 160)
        let model = StatementSources.Answer(number: 1, text: long + ".", byApp: false)
        let app = StatementSources.Answer(number: 2, text: "In der Ortsliste der App steht „Lindau“.\n\nDiese Angaben stammen direkt aus der App, nicht vom Sprachmodell.", byApp: true)
        let material = StatementSources.Material(userMessages: [], documentText: Self.cv, pictureText: nil)
        let all = StatementSources.answer(sorted: [model, app], chat: [model, app], all: true, material: material, language: .german)
        #expect(all.hasPrefix("Woher die einzelnen Aussagen aller bisherigen Antworten in diesem Chat stammen:\n• Antwort 1: „" + long + ".“ → Dokument ("))
        #expect(!all.contains("…"))
        #expect(all.contains("\n• Antwort 2: „In der Ortsliste der App steht „Lindau“.“ → keine der vier Quellen, sondern die Ortsliste der App (die App hat in ihrer Ortsliste nachgesehen)\n\n"))
        #expect(all.contains(StatementSources.Phrases.for(.german).method))
        let one = StatementSources.answer(sorted: [app], chat: [model, app], all: false, material: material, language: .german)
        #expect(one.hasPrefix("Woher die einzelnen Aussagen der vorigen Antwort stammen:\n• „In der Ortsliste der App steht „Lindau“.“ → keine der vier Quellen"))
        // More than fit: counted, not dropped without a word.
        let many = StatementSources.Answer(number: 1, text: (1...70).map { "Punkt \($0) ist erfunden und frei gewählt." }.joined(separator: "\n"), byApp: false)
        let capped = StatementSources.answer(sorted: [many], chat: [many], all: false, material: material, language: .german)
        #expect(capped.contains("\n10 weitere Aussagen passen nicht mehr in diese Antwort."))
        // Every language explains the order, with all five steps.
        for language in Self.languages {
            let phrases = StatementSources.Phrases.for(language)
            for step in ["1", "2", "3", "4", "5"] { #expect(phrases.method.contains(step), "\(language.rawValue)") }
            #expect(phrases.noneOfFour.contains("{source}"), "\(language.rawValue)")
        }
    }

    @Test func aLongLineIsCutIntoSentencesButNotInsideAQuote() {
        let line = "Ja, dein Künstlername wurde korrekt erkannt. Die vorherige Antwort schreibt an jeder Stelle „Igel-the-Lotti-Rocker“, Zeichen für Zeichen wie in deiner Nachricht. Das Dokument schreibt den Namen genauso."
        #expect(PictureAnswers.statements(in: line).count == 3)
        let quoting = "Der Name der Person steht in der Titelzeile des Dokuments, und zwar ganz am Anfang der ersten Seite über allen Abschnitten: „Jonas von Halden. Sternekoch. Seit 1998.“ Das ist ein anderer Name."
        #expect(PictureAnswers.statements(in: quoting) == [
            "Der Name der Person steht in der Titelzeile des Dokuments, und zwar ganz am Anfang der ersten Seite über allen Abschnitten: „Jonas von Halden. Sternekoch. Seit 1998.“",
            "Das ist ein anderer Name.",
        ])
        #expect(PictureAnswers.asksAboutAllAnswers("Ordne alle bisherigen Antworten in diesem Chat vollständig durch."))
        #expect(PictureAnswers.asksAboutAllAnswers("Go through every answer and assign each statement a source."))
        #expect(!PictureAnswers.asksAboutAllAnswers("Ordne jede deiner Aussagen einer Quelle zu."))
    }
}
