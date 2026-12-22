//
//  ChatPromptWiringTests.swift
//  AIGoodbyeTests
//
//  How a turn is put together for the model (the seven source changes of
//  evals/RESULTS.md, as the chat's send path applies them): the order of
//  the notes, the passages and the question; the note's language sentence
//  giving way to a project and to a language named in the message; the
//  people guard staying out of document chats, pasted texts and names the
//  chat knows; sampling per model size; what is kept with an answer.
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct ChatPromptWiringTests {

    static let now = Date(timeIntervalSince1970: 1_797_847_200)
    static let berlin = TimeZone(identifier: "Europe/Berlin")!

    static func built(
        _ question: String,
        tier: PromptBuilder.Tier = .standard,
        project: String? = nil,
        facts: [String] = []
    ) -> PromptBuilder.Output {
        PromptBuilder.build(PromptBuilder.Input(
            question: question, appLanguage: .automatic, tier: tier, windowTokens: 8192,
            project: project.map { PromptBuilder.Project(id: UUID(), name: "Project", instructions: $0) },
            facts: facts.enumerated().map { MemoryFact(text: $1, createdAt: MemoryTestSupport.date(Double($0))) },
            timeZone: berlin))
    }

    // MARK: - The turn

    @Test func aPlainQuestionGoesOutWithItsShortNoteOnly() {
        let question = "What is the capital of France?"
        let sent = TurnPrompt.assemble(body: question, question: question, appLanguage: .automatic, built: Self.built(question))
        #expect(sent == "(Answer in English.)\n\n" + question)
        // Nothing to say: the question alone.
        #expect(TurnPrompt.assemble(body: "OK", question: "OK", appLanguage: .automatic, built: Self.built("OK")) == "OK")
    }

    @Test func theNoteTheProjectThePassagesAndTheQuestionStandInTheMeasuredOrder() {
        let question = "When does the tenancy begin?"
        let passages = "The user's document \"Rental agreement.pdf\", complete:\n\nThe tenancy begins on 1 March 2026."
        let body = TurnPrompt.body(question: question, passages: passages)
        #expect(body == passages + "\n\nAnswer from the document text above. If the answer is not in it, say that the document does not say.\n" + question)
        let built = Self.built(question, project: "Answer in at most two sentences.")
        let sent = TurnPrompt.assemble(body: body, question: question, appLanguage: .automatic, built: built,
                                       now: Self.now, timeZone: Self.berlin)
        // No language sentence in a project's chat, so no short note here;
        // then the project's line, then the passages, the lead, the question.
        #expect(sent == "[Project instructions, follow them in this answer: Answer in at most two sentences.]\n\n" + body)
        // With a date question the short note comes first.
        let dated = "What day is it today, and when does the tenancy begin?"
        let datedSent = TurnPrompt.assemble(
            body: TurnPrompt.body(question: dated, passages: passages), question: dated, appLanguage: .automatic,
            built: Self.built(dated, project: "Answer in at most two sentences."), now: Self.now, timeZone: Self.berlin)
        let note = datedSent.range(of: "(")!.lowerBound
        let project = datedSent.range(of: "[Project instructions")!.lowerBound
        let document = datedSent.range(of: "The user's document")!.lowerBound
        let lead = datedSent.range(of: TurnPrompt.documentLead)!.lowerBound
        #expect(note == datedSent.startIndex && note < project && project < document && document < lead)
        #expect(datedSent.hasSuffix(TurnPrompt.documentLead + "\n" + dated))
        #expect(!datedSent.contains("Answer in English"))
    }

    @Test func theDocumentLeadSaysWhatToDoWhenTheDocumentDoesNotSay() {
        #expect(TurnPrompt.documentLead
            == "Answer from the document text above. If the answer is not in it, say that the document does not say.")
        // A CV with schooling keeps its extra sentence.
        let body = TurnPrompt.body(question: "War ich in Kanada?", passages: "Lebenslauf ...", keepsSections: true)
        #expect(body.contains(TurnPrompt.documentLead + " Keep every entry in the section it is listed under: schooling is not work.\nWar ich"))
        // The opening of a document, for "summarise this" with no words to search for.
        #expect(TurnPrompt.body(question: "Summarize.", passages: nil, seed: "Opening of the document a.pdf:\n\nText")
            == "Opening of the document a.pdf:\n\nText\n\nSummarize.")
        // Passages win over the seed.
        #expect(!TurnPrompt.body(question: "Q", passages: "P", seed: "S").contains("S\n\n"))
        #expect(TurnPrompt.body(question: "Q", passages: nil) == "Q")
        #expect(TurnPrompt.body(question: "Q", passages: "") == "Q")
    }

    @Test func withAPictureBothNotesFollowTheQuestion() {
        let question = "Was ist auf diesem Bild?"
        let built = Self.built(question, project: "Antworte immer auf Englisch.")
        let sent = TurnPrompt.assemble(body: question, question: question, appLanguage: .german, built: built, hasImage: true)
        #expect(sent.hasPrefix(question + "\n\n"))
        #expect(sent.hasSuffix("[Project instructions, follow them in this answer: Antworte immer auf Englisch.]"))
    }

    // MARK: - The note's language sentence

    @Test func aProjectsInstructionsSilenceTheAnswerLanguageSentence() {
        let question = "Wie lerne ich am besten schwimmen?"
        #expect(TurnContext.note(for: question, appLanguage: .automatic) == "(Antworte auf Deutsch.)")
        #expect(TurnContext.note(for: question, appLanguage: .automatic, projectInstructions: true) == nil)
        // Also with a language chosen in Settings: the project is the
        // more specific instruction.
        #expect(TurnContext.note(for: "What is a good way to learn to swim?", appLanguage: .english, projectInstructions: true) == nil)
        // The rest of the note stays.
        let dated = TurnContext.note(for: "Welcher Tag ist heute und was koche ich?", appLanguage: .automatic,
                                     projectInstructions: true, now: Self.now, timeZone: Self.berlin)
        #expect(dated != nil && dated?.contains("Antworte auf Deutsch") == false)
        // Through the builder: only a project WITH instructions counts.
        let silent = Self.built(question, project: " ")
        #expect(TurnPrompt.assemble(body: question, question: question, appLanguage: .automatic, built: silent)
            == "(Antworte auf Deutsch.)\n\n" + question)
    }

    @Test func aLanguageNamedInTheMessageSilencesItToo() {
        for message in [
            "Answer in French: what is the capital of Spain?", "Übersetze das bitte ins Englische: Guten Morgen, wie geht es dir?",
            "Schreib mir das auf Englisch, bitte: Ich komme morgen später.", "Réponds en anglais : où est la gare ?",
            "Tell me in German how to say good night to a friend.", "Explícame en inglés cómo funciona esto, por favor.",
            "これを英語で説明してください。お願いします。", "请用英文回答：今天天气怎么样？",
        ] {
            #expect(TurnContext.namesAnswerLanguage(message), "\(message)")
            #expect(TurnContext.note(for: message, appLanguage: .automatic)?.contains("Answer in") != true, "\(message)")
            #expect(TurnContext.note(for: message, appLanguage: .automatic)?.contains("Antworte auf") != true, "\(message)")
        }
        for message in ["What is the capital of France?", "Wie viele Einwohner hat Lindau am Bodensee?",
                        "I met an English teacher in a German town."] {
            #expect(!TurnContext.namesAnswerLanguage(message), "\(message)")
        }
        #expect(TurnContext.note(for: "What is the capital of France?", appLanguage: .automatic) == "(Answer in English.)")
    }

    @Test func aPastedTextGetsTheLanguageSentenceAndNothingElse() {
        let mail = """
        Summarise this mail:
        Hi Mara, who is coming on Friday? The meeting is on 26 December at ten. Today I spoke to Jonas von Halden about it.
        """
        #expect(TurnContext.isLongOrPasted(mail))
        // No date (a weekday in the text is not a question about today)
        // and no reminder about unknown people.
        #expect(TurnContext.note(for: mail, appLanguage: .automatic, now: Self.now, timeZone: Self.berlin) == "(Answer in English.)")
        let long = "Please tell me what day it is today and " + String(repeating: "also this and that ", count: 12)
        #expect(long.count > 200 && TurnContext.isLongOrPasted(long))
        #expect(TurnContext.note(for: long, appLanguage: .automatic, now: Self.now, timeZone: Self.berlin) == "(Answer in English.)")
        // A short question still gets its date.
        let short = TurnContext.note(for: "What day is it today?", appLanguage: .automatic, now: Self.now, timeZone: Self.berlin)
        #expect(short != nil && short != "(Answer in English.)")
        #expect(!TurnContext.isLongOrPasted("What day is it today?"))
    }

    // MARK: - The people guard

    @Test func thePeopleGuardStaysOutWhereItsAnswerWouldBeWrong() {
        // The plain case it exists for.
        #expect(PeopleGuard.applies(to: "Wer ist Jonas von Halden?", chatHasDocument: false))
        // A document in the chat: the person may be in it.
        #expect(!PeopleGuard.applies(to: "Who is the landlord?", chatHasDocument: true))
        #expect(!PeopleGuard.applies(to: "Wer ist Jonas von Halden?", chatHasDocument: true))
        // A pasted text to summarise.
        #expect(!PeopleGuard.applies(to: "Summarise:\nMara Lindqvist called. Who is she meeting?", chatHasDocument: false))
        #expect(!PeopleGuard.applies(to: "List the tasks in this conversation " + String(repeating: "and more ", count: 30),
                                     chatHasDocument: false))
        // A person is the answer, not the subject.
        for question in ["Who wrote Hamlet?", "Wer hat Hamlet geschrieben?", "Wer schrieb den Faust?", "Qui a écrit Les Misérables ?",
                         "¿Quién pintó el Guernica?", "Кто написал Войну и мир?"] {
            #expect(!PeopleGuard.applies(to: question, chatHasDocument: false), "\(question)")
            #expect(PeopleGuard.asksWhoDidSomething(question), "\(question)")
        }
        for question in ["Who is Mara Lindqvist?", "Wer ist das?", "Who was Jonas von Halden?", "Wer war Mara Lindqvist?"] {
            #expect(!PeopleGuard.asksWhoDidSomething(question), "\(question)")
        }
    }

    @Test func aNameTheChatKnowsIsNotAnUnknownPerson() {
        let question = "Where does Mara work?"
        #expect(PeopleGuard.names(in: question) == ["Mara"])
        #expect(PeopleGuard.applies(to: question, chatHasDocument: false))
        // In a remembered fact, in the project's instructions, or in what
        // the user said before.
        #expect(!PeopleGuard.applies(to: question, chatHasDocument: false, knownTexts: ["My colleague Mara is a designer."]))
        #expect(!PeopleGuard.applies(to: "Who is the designer, Mara or Jonas?", chatHasDocument: false,
                                     knownTexts: ["", "Team: Mara Lindqvist is the designer."]))
        #expect(!PeopleGuard.applies(to: question, chatHasDocument: false,
                                     earlierUserMessages: ["My colleague Mara Lindqvist works at the Seewerk office in Bregenz."]))
        // Only asked about before: still unknown, or "Ist er Schauspieler?"
        // after "Wer ist ...?" would get the invented career again.
        #expect(PeopleGuard.applies(to: "Ist Jonas von Halden ein Schauspieler?", chatHasDocument: false,
                                    earlierUserMessages: ["Wer ist Jonas von Halden?"]))
        #expect(PeopleGuard.applies(to: "Tell me more about Jonas", chatHasDocument: false,
                                    earlierUserMessages: ["Who is Jonas von Halden?", "Info über Jonas von Halden"]))
        // Other names in the chat do not vouch for this one.
        #expect(PeopleGuard.applies(to: "Who is Tilda Bregenhorst?", chatHasDocument: false,
                                    knownTexts: ["My colleague Mara is a designer."]))
    }

    @Test func questionsAboutTheUserStillGoToTheGuard() {
        // The app's own answer is the right one for these, whatever the
        // chat knows.
        var state = PeopleState()
        state.userName = "Jonas von Halden"
        #expect(PeopleGuard.applies(to: "Wer ist Jonas von Halden?", chatHasDocument: false,
                                    knownTexts: ["My name is Jonas von Halden"],
                                    earlierUserMessages: ["Ich heiße Jonas von Halden."], state: state))
        #expect(PeopleGuard.applies(to: "Wer bin ich?", chatHasDocument: false, knownTexts: ["I live in Lindau"]))
        #expect(PeopleGuard.applies(to: "Ich heiße Jonas von Halden.", chatHasDocument: false))
    }

    // MARK: - Sampling

    @Test @MainActor func samplingFollowsTheMeasurement() {
        // The smallest models: 0.105 at the default setting.
        #expect(abs(0.7 * AIModel.qwen35_08B8.temperatureScale - 0.105) < 0.0001)
        // The 2B models: 0.3.
        #expect(abs(0.7 * AIModel.qwen35_2B.temperatureScale - 0.3) < 0.002)
        #expect(AIModel.qwen3VL2B.temperatureScale == AIModel.qwen35_2B.temperatureScale)
        // Unmeasured or fine as they are: the setting itself.
        for model in [AIModel.qwen35_4B, .qwen35_9BPro, .gemma4E2B, .gemma4E4B, .gemma4_12B, .qwen36_27B, .qwen35_122BA10B] {
            #expect(model.temperatureScale == 1.0, "\(model.name)")
        }
        #expect(SamplingRules.topP == 0.9)
        #expect(AIModel.qwen35_2B.repetitionPenalty == 1.05 && AIModel.qwen35_08B8.repetitionPenalty == 1.05)
        #expect(AIModel.gemma4_12B.repetitionPenalty == 1.15 && AIModel.qwen3VL2B.repetitionPenalty == 1.15)
        // The rule is the same on plain values (the evaluation harness has no catalog).
        for model in AIModel.allModels {
            #expect(model.temperatureScale == SamplingRules.temperatureScale(sizeBytes: model.sizeBytes, huggingFaceId: model.huggingFaceId))
            #expect(model.repetitionPenalty == SamplingRules.repetitionPenalty(huggingFaceId: model.huggingFaceId))
        }
        #expect(SamplingRules.temperatureScale(sizeBytes: 1_749_079_691, huggingFaceId: "mlx-community/Qwen3.5-2B-4bit") == 0.43)
        #expect(SamplingRules.temperatureScale(sizeBytes: 69_620_617_473, huggingFaceId: "mlx-community/Qwen3.5-122B-A10B-4bit") == 1.0)
    }

    // MARK: - The session's instructions

    @Test @MainActor func theDefaultSystemPromptIsTheBuildersForAChatOutsideAnyProject() {
        let standard = MLXService.systemPrompt(for: .german, memoryTokens: 0, model: AIModel.qwen35_2B)
        #expect(standard.hasPrefix(AssistantPrompt.standard + " " + AppLanguage.german.modelInstruction))
        #expect(!standard.contains("aigoodbye.ai"))
        let compact = MLXService.systemPrompt(for: .automatic, memoryTokens: 0, model: AIModel.qwen35_08B8)
        #expect(compact.hasPrefix(AssistantPrompt.compact))
        // Apple Intelligence (no model): the standard opening.
        #expect(MLXService.systemPrompt(for: .automatic, memoryTokens: 512).hasPrefix(AssistantPrompt.standard))
    }

    // MARK: - What is kept with an answer

    @Test @MainActor func generationStatsComeFromTheEngineOrFromTheClock() {
        let engine = GenerationStats(duration: 2, rate: 30, unit: .tokens, count: 60)
        #expect(ChatViewModel.generationStats(engine: engine, characters: 500, elapsed: .seconds(4)) == engine)
        let measured = ChatViewModel.generationStats(engine: nil, characters: 500, elapsed: .milliseconds(2500))
        #expect(measured?.unit == .characters)
        #expect(measured?.count == 500)
        #expect(abs((measured?.rate ?? 0) - 200) < 0.001)
        #expect(abs((measured?.duration ?? 0) - 2.5) < 0.001)
        #expect(measured?.charactersPerSecond != nil && measured?.tokensPerSecond == nil)
        // Nothing to measure: an app answer, or a stream of one snapshot.
        #expect(ChatViewModel.generationStats(engine: nil, characters: 0, elapsed: .seconds(1)) == nil)
        #expect(ChatViewModel.generationStats(engine: nil, characters: 10, elapsed: nil) == nil)
        #expect(ChatViewModel.generationStats(engine: nil, characters: 10, elapsed: .zero) == nil)
    }

    @Test @MainActor func theMemoriesAnAnswerUsedAreReadFromItsSources() {
        let answer = Message(role: .assistant, content: "You live in Lindau.")
        #expect(ChatViewModel.memoriesUsed(by: answer).isEmpty)
        answer.sources = [
            SourceReference(kind: .memory, title: "I live in Lindau"),
            SourceReference(kind: .project, title: "Spring brochure"),
            SourceReference(kind: .memory, title: "I'm vegetarian"),
            SourceReference(kind: .tool, title: "calculator", quote: "17 × 23"),
        ]
        #expect(ChatViewModel.memoriesUsed(by: answer) == ["I live in Lindau", "I'm vegetarian"])
        // Never under a message of the user's.
        let question = Message(role: .user, content: "Where do I live?")
        question.sources = [SourceReference(kind: .memory, title: "I live in Lindau")]
        #expect(ChatViewModel.memoriesUsed(by: question).isEmpty)
    }

    // MARK: - Settings

    @Test @MainActor func earlierChatsAreUsedByDefaultExceptOnTheSmallestModels() {
        let settings = SettingsManager()
        let before = settings.useEarlierChats
        defer { settings.useEarlierChats = before }
        settings.useEarlierChats = nil
        #expect(!settings.usesEarlierChats(with: .compact))
        #expect(settings.usesEarlierChats(with: .standard) && settings.usesEarlierChats(with: .large))
        // The user's choice wins both ways, and is kept.
        settings.useEarlierChats = true
        #expect(settings.usesEarlierChats(with: .compact))
        #expect(SettingsManager().useEarlierChats == true)
        settings.useEarlierChats = false
        #expect(!settings.usesEarlierChats(with: .large))
        #expect(SettingsManager().useEarlierChats == false)
        settings.useEarlierChats = nil
        #expect(SettingsManager().useEarlierChats == nil)
    }

    @Test @MainActor func memorySuggestionsAskByDefault() {
        let settings = SettingsManager()
        let before = settings.memorySuggestions
        defer { settings.memorySuggestions = before }
        #expect(SettingsManager.MemorySuggestions.allCases == [.ask, .automatic, .never])
        settings.memorySuggestions = .never
        #expect(SettingsManager().memorySuggestions == .never)
        settings.memorySuggestions = .automatic
        #expect(SettingsManager().memorySuggestions == .automatic)
        settings.resetToDefaults()
        #expect(settings.memorySuggestions == .ask && settings.useEarlierChats == nil)
    }
}
