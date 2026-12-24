// Scenario jobs ("scenario": "longchat" | "project"): a whole chat as the app
// runs it, with more of the app's own code than the "app" jobs use
// (EvalAppMode.swift in the harness folder):
//
//   ChatContextStore.prepare     the rolling summary of a long chat, with the
//                                loaded model as its summariser
//   TurnDocuments.passages       which passages of a project's files go with
//                                a question (DocumentIndex.context)
//   PromptBuilder, TurnPrompt,   as in the "app" jobs
//   PeopleGuard, SamplingRules
//
// and the session rules of ChatViewModel.perform and MLXService: a session is
// kept between turns, started again from the saved chat when the system
// prompt's signature or the summary changes, and retired when its estimated
// tokens pass the window (MLXService.noteTurnCompleted).
//
// This file is not in the harness folder: evals/harness/setup.sh copies it
// in, next to the app's sources it needs. Jobs and results are described in
// evals/scenarios/*.py, which send them.
import Foundation
import MLX
import MLXLMCommon

@MainActor
func answerScenarioJob(_ job: [String: Any], container: ModelContainer, model: EvalModel) async -> [String: Any] {
    let run = ScenarioRun(job: job, container: container, model: model)
    switch job["scenario"] as? String {
    case "longchat": return await run.longChat()
    case "project": return await run.project()
    case "chat": return await run.chat()
    default: return ["id": job["id"] as? String ?? "", "error": "unknown scenario"]
    }
}

@MainActor
final class ScenarioRun {
    let job: [String: Any]
    let container: ModelContainer
    let model: EvalModel
    let tier: PromptBuilder.Tier
    let window: Int
    let now: Date
    let zone = TimeZone(identifier: "Europe/Berlin") ?? .current
    var parameters: GenerateParameters

    // The session, as MLXService keeps it.
    var session: ChatSession?
    var sessionKey: String?
    var tokenEstimate = 0
    var instructionTokens = 0
    var sessionsStarted = 0

    init(job: [String: Any], container: ModelContainer, model: EvalModel) {
        self.job = job
        self.container = container
        self.model = model
        tier = model.tier
        window = (job["window"] as? NSNumber)?.intValue ?? 8192
        now = Date(timeIntervalSince1970: (job["now"] as? NSNumber)?.doubleValue ?? 1_797_847_200)
        let p = job["params"] as? [String: Any] ?? [:]
        let creativity = (job["creativity"] as? NSNumber)?.doubleValue ?? SamplingRules.measuredCreativity
        parameters = GenerateParameters(
            // The app allows a third of the window (MLXService.answerTokenLimit);
            // a run is kept short with fewer.
            maxTokens: (p["maxTokens"] as? NSNumber)?.intValue ?? 300,
            temperature: Float(creativity * SamplingRules.temperatureScale(sizeBytes: model.sizeBytes, huggingFaceId: model.huggingFaceId)),
            topP: SamplingRules.topP,
            repetitionPenalty: SamplingRules.repetitionPenalty(huggingFaceId: model.huggingFaceId),
            repetitionContextSize: 64
        )
        if let seed = (p["seed"] as? NSNumber)?.uint64Value { parameters.seed = seed }
    }

    // MARK: - The model

    /// MLXService.probe: a side question, greedy, a handful of tokens.
    func probe(_ prompt: String, _ maxTokens: Int) async -> String? {
        let side = ChatSession(container, instructions: "You are a careful assistant.",
                               generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0),
                               additionalContext: ChatTemplateOptions.context)
        guard let raw = try? await side.respond(to: prompt) else { return nil }
        return ChatTemplateOptions.visibleAnswer(raw)
    }

    /// MLXService.complete: one request on a session of its own, greedy.
    func complete(_ prompt: String, instructions: String, maxTokens: Int) async -> String? {
        let side = ChatSession(container, instructions: instructions,
                               generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0),
                               additionalContext: ChatTemplateOptions.context)
        guard let raw = try? await side.respond(to: prompt) else { return nil }
        return ChatTemplateOptions.visibleAnswer(raw)
    }

    /// MLXService.startSession: history trimmed to half the window, and the
    /// count of what the session holds started from it.
    func startSession(instructions: String, history: [(role: String, content: String)]) {
        let trimmed = MLXService.trimHistory(history, tokenBudget: window / 2)
        let messages: [Chat.Message] = trimmed.map { $0.role == "assistant" ? .assistant($0.content) : .user($0.content) }
        instructionTokens = MLXService.weightedLength(of: instructions) / 3
        tokenEstimate = instructionTokens + trimmed.reduce(0) { $0 + MLXService.weightedLength(of: $1.content) / 3 }
        session = messages.isEmpty
            ? ChatSession(container, instructions: instructions, generateParameters: parameters,
                          additionalContext: ChatTemplateOptions.context)
            : ChatSession(container, instructions: instructions, history: messages, generateParameters: parameters,
                          additionalContext: ChatTemplateOptions.context)
        sessionsStarted += 1
    }

    /// One answer on the running session, and MLXService.noteTurnCompleted
    /// after it: a session that holds more than the window is retired.
    func answer(_ prompt: String) async throws -> String {
        guard let session else { return "" }
        var raw = ""
        for try await chunk in session.streamResponse(to: prompt) { raw += chunk }
        let visible = ChatTemplateOptions.visibleAnswer(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        tokenEstimate += MLXService.weightedLength(of: prompt) / 3 + MLXService.weightedLength(of: raw) / 3 + instructionTokens
        if tokenEstimate > window {
            self.session = nil
            sessionKey = nil
        }
        return visible
    }

    // MARK: - A long chat

    /// {"scenario": "longchat", "window": 4096, "turns": [{"user": "..."}], "params": {...}}
    ///
    /// Result: "answers", and per turn "summarized" (a summary was written
    /// before this turn), "covered" (messages it stands for), "summary" (its
    /// text then), "summarySecs", "answerSecs", "rebuilt" (a new session);
    /// and of the last turn "said" (the user's own statements kept next to
    /// the summary) and "system" (the session's instructions).
    func longChat() async -> [String: Any] {
        let id = job["id"] as? String ?? ""
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("aig-eval-context-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ChatContextStore(directory: directory)
        let conversation = UUID()
        var saved: [PromptBuilder.Turn] = []
        var answers: [String] = [], sent: [String] = [], summaries: [String] = []
        var summarized: [Bool] = [], covered: [Int] = [], rebuilt: [Bool] = []
        var summarySecs: [Double] = [], answerSecs: [Double] = []
        var summaryPrompts: [String] = []
        var lastSaid: [String] = []
        var lastSystem = ""
        var failure: String?
        let start = Date()

        for turn in job["turns"] as? [[String: Any]] ?? [] {
            let question = turn["user"] as? String ?? ""
            // ChatViewModel.perform: the summary of the turns that no
            // longer fit, written by the model itself when it is due.
            var spent = 0.0
            var asked: String?
            let state = await store.prepare(
                conversationId: conversation, turns: saved, windowTokens: window, language: .automatic, tier: tier
            ) { prompt in
                let began = Date()
                asked = prompt
                let text = await self.complete(prompt, instructions: AssistantPrompt.summarizer, maxTokens: 400)
                spent = Date().timeIntervalSince(began)
                return text.map(PromptBuilder.summaryParagraph(fromModelAnswer:))
            }
            if let asked { summaryPrompts.append(asked) }
            var input = PromptBuilder.Input(
                question: question, appLanguage: .automatic, tier: tier, windowTokens: window,
                summary: state.summary, timeZone: zone)
            // What the user said in the turns the summary stands for, in
            // their own words, as ChatViewModel.perform passes it on.
            input.said = state.said
            let built = PromptBuilder.build(input)
            let key = built.signature + "|" + String(state.verbatimFrom)
            var started = false
            if session == nil || sessionKey != key {
                startSession(instructions: built.system,
                             history: saved.dropFirst(state.verbatimFrom).map { ($0.role.rawValue, $0.text) })
                sessionKey = key
                started = true
            }
            let prompt = TurnPrompt.assemble(
                body: TurnPrompt.body(question: question, passages: nil), question: question,
                appLanguage: .automatic, built: built, now: now, timeZone: zone)
            let began = Date()
            do {
                let text = try await answer(prompt)
                answers.append(text)
                saved.append(.init(role: .user, text: question))
                saved.append(.init(role: .assistant, text: text))
            } catch {
                failure = "\(error)"
                break
            }
            sent.append(prompt)
            answerSecs.append(Date().timeIntervalSince(began))
            summarySecs.append(spent)
            summarized.append(state.didSummarize)
            covered.append(state.coveredCount)
            summaries.append(state.summary ?? "")
            lastSaid = state.said
            lastSystem = built.system
            rebuilt.append(started)
            MLX.Memory.clearCache()
        }
        var result: [String: Any] = [
            "id": id, "answers": answers, "sent": sent, "summarized": summarized, "covered": covered, "summary": summaries,
            "summarySecs": summarySecs, "answerSecs": answerSecs, "rebuilt": rebuilt, "summaryPrompts": summaryPrompts,
            "sessions": sessionsStarted, "secs": Date().timeIntervalSince(start), "tier": tier.rawValue,
            "temperature": Double(parameters.temperature), "window": window,
            "said": lastSaid, "system": lastSystem,
        ]
        if let failure { result["error"] = failure }
        return result
    }

    // MARK: - A project's chat

    /// {"scenario": "project", "window": 8192,
    ///  "project": {"name": "...", "instructions": "..."},
    ///  "notes": [{"text": "...", "pinned": false}], "facts": ["..."],
    ///  "files": [{"name": "...", "text": "..."}],
    ///  "fileList": "none" | "names" | "openings", "fileListTemplate": "...{documents}",
    ///  "turns": [{"question": "..."}], "params": {...}}
    ///
    /// Result: "answers", "sent", "system", and per turn "passages" (whether
    /// a passage of a file went with the question).
    func project() async -> [String: Any] {
        let id = job["id"] as? String ?? ""
        let given = job["project"] as? [String: Any] ?? [:]
        let projectId = UUID()
        let files = job["files"] as? [[String: Any]] ?? []
        var documentIds: [UUID] = []
        for file in files {
            guard let name = file["name"] as? String, let text = file["text"] as? String,
                  let stored = try? await DocumentIndex.shared.store(name: name, fullText: text) else { continue }
            documentIds.append(stored)
        }

        // The list of the project's files in the system prompt, when the
        // job asks for one: the choice that is measured here.
        let fileList = job["fileList"] as? String ?? "none"
        var templates = PromptTemplates.standard
        let wording = fileList == "none" ? "" : (job["fileListTemplate"] as? String ?? ProjectFileList.template)
        templates = templates.updating(tier: tier, language: .english) { $0.projectDocuments = wording }
        let project = PromptBuilder.Project(
            id: projectId, name: given["name"] as? String ?? "Project", instructions: given["instructions"] as? String ?? "",
            documentNames: files.compactMap { $0["name"] as? String },
            documentOpenings: fileList == "openings"
                ? files.map { ProjectFileList.opening(of: $0["text"] as? String ?? "") } : [])
        var facts: [MemoryFact] = []
        for (index, note) in (job["notes"] as? [[String: Any]] ?? []).enumerated() {
            var fact = MemoryFact(text: note["text"] as? String ?? "", createdAt: now.addingTimeInterval(Double(index) - 86_400 * 20))
            fact.projectId = projectId
            fact.isPinned = note["pinned"] as? Bool ?? false
            facts.append(fact)
        }
        for (index, text) in (job["facts"] as? [String] ?? []).enumerated() {
            facts.append(MemoryFact(text: text, createdAt: now.addingTimeInterval(Double(index) - 86_400 * 40)))
        }
        // ChatViewModel.perform: a new chat of the project has no document
        // of its own; the project's files are searched like the library's.
        let documents = TurnDocuments(project: documentIds)

        var saved: [(role: String, content: String)] = []
        var earlierUserMessages: [String] = []
        var people = PeopleState()
        var answers: [String] = [], sent: [String] = [], hadPassages: [Bool] = [], fixed: [Bool] = []
        var lastSystem = ""
        var failure: String?
        let start = Date()
        for turn in job["turns"] as? [[String: Any]] ?? [] {
            let question = turn["question"] as? String ?? ""
            let passages = await documents.passages(for: question, windowTokens: window)
            let input = PromptBuilder.Input(
                question: question, appLanguage: .automatic, tier: tier, windowTokens: window,
                project: project, facts: facts, timeZone: zone)
            let built = PromptBuilder.build(input, templates: templates)
            lastSystem = built.system

            var outcome = PeopleGuard.Outcome()
            if tier == .compact {
                if PeopleGuard.applies(
                    to: question, chatHasDocument: !documentIds.isEmpty,
                    knownTexts: facts.map(\.text) + [project.instructions],
                    earlierUserMessages: earlierUserMessages, state: people,
                    rememberedFacts: facts.map(\.text)
                ) {
                    outcome = await PeopleGuard.resolve(
                        question: question, hasImage: false, appLanguage: .automatic, fallbackLanguage: .english,
                        rememberedFacts: facts.map(\.text), earlierUserMessages: earlierUserMessages,
                        state: &people, probe: probe)
                } else {
                    people.lastTurnAboutUnknown = false
                    people.lastTurnAboutUser = false
                }
            } else if let found = await PeopleGuard.unknownName(
                question: question, hasImage: false, chatHasDocument: !documentIds.isEmpty,
                knownTexts: facts.map(\.text) + [project.instructions], rememberedFacts: facts.map(\.text),
                earlierUserMessages: earlierUserMessages, knownNames: [],
                appLanguage: .automatic, fallbackLanguage: .english, probe: probe
            ) {
                // As the chat asks on the larger models (4.0.1).
                outcome = found
            }
            if let text = outcome.fixed {
                answers.append(text); sent.append(question); hadPassages.append(passages != nil); fixed.append(true)
                saved.append(("user", question)); saved.append(("assistant", text))
                earlierUserMessages.append(question)
                session = nil; sessionKey = nil
                continue
            }
            // ChatViewModel.perform: passages that are all from the
            // project's files get the line for files (`TurnPrompt.fileLead`),
            // or the one the job wants to try.
            var body = TurnPrompt.body(
                question: question, passages: passages,
                keepsSections: passages.map(DocumentFacts.listsSchooling) ?? false, fromFilesOnly: true)
            if let passages, let lead = job["fileLead"] as? String {
                body = passages + "\n\n" + lead + "\n" + question
            }
            let prompt = TurnPrompt.assemble(
                body: body, question: question, appLanguage: .automatic, built: built,
                personKnown: outcome.personKnown, introducedName: outcome.introducedName, noNamedPerson: outcome.noNamedPerson,
                now: now, timeZone: zone)
            if session == nil || sessionKey != built.signature {
                startSession(instructions: built.system, history: saved)
                sessionKey = built.signature
            }
            do {
                let text = try await answer(prompt)
                answers.append(text)
                saved.append(("user", question)); saved.append(("assistant", text))
            } catch {
                failure = "\(error)"
                break
            }
            sent.append(prompt); hadPassages.append(passages != nil); fixed.append(false)
            earlierUserMessages.append(question)
        }
        // The evaluation's documents do not stay behind on this Mac.
        for stored in documentIds { await DocumentIndex.shared.removeDocument(stored) }
        var result: [String: Any] = [
            "id": id, "answers": answers, "sent": sent, "system": lastSystem, "passages": hadPassages, "fixed": fixed,
            "secs": Date().timeIntervalSince(start), "tier": tier.rawValue, "temperature": Double(parameters.temperature),
        ]
        if let failure { result["error"] = failure }
        return result
    }
}
