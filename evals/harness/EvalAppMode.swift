// Evaluation jobs answered with the app's own prompt code ("app": true).
//
// The caller (evals/run.py, configuration "app") sends only what a chat
// has: the question of each turn, the chat's project, the remembered
// facts, earlier chats, the document passages, earlier messages. What the
// model reads is then put together by the very sources the app compiles:
//
//   PromptBuilder.build          system prompt, per-turn note, signature
//   TurnPrompt.body / assemble   passages, the document lead, both notes
//   TurnContext.note             language, date, people (inside assemble)
//   PeopleGuard.applies/resolve  the people guard and when it stays out
//   ChatRecall.Index.search      which earlier exchanges come along
//   SamplingRules                temperature, top-p, repetition penalty
//
// Nothing about the prompt is decided here or in run.py. Like the chat's
// send path (ChatViewModel+Send.swift), a session is kept between turns
// and started again when the system prompt's signature changes or the app
// answered a turn itself.
//
// This file is the harness folder's EvalAppMode.swift with what 4.0.1
// added to the guard: the user's word list ("knownNames") and, on the
// tiers the people guard does not run on, its question about a name the
// app has reason to doubt (PeopleGuard.unknownName). setup.sh puts it in
// place of the harness folder's.
//
// Job:    {"id": "...", "app": true, "creativity": 0.7, "window": 8192,
//          "knownNames": ["..."],
//          "project": {"name": "...", "instructions": "..."}, "facts": ["..."],
//          "recall": ["User: ...\nAssistant: ..."], "summary": "...",
//          "useEarlierChats": true, "recallInSystem": false, "recallHeader": "From earlier chats:\n{exchanges}",
//          "history": [{"role": "user", "content": "..."}],
//          "turns": [{"question": "...", "passages": "..."}],
//          "params": {"maxTokens": 300, "seed": 1}}
// Result: as for the other jobs, plus "system" (the system prompt of the
//         last turn) and "used" (the facts named as used, per turn).
import Foundation
import MLX
import MLXLMCommon

/// The model's files as the app's catalog knows a model: its size on disk
/// and its Hugging Face id (the folder's name under mlx-community).
struct EvalModel {
    let sizeBytes: Int64
    let huggingFaceId: String

    init(directory: URL) {
        huggingFaceId = "mlx-community/" + directory.lastPathComponent
        var total: Int64 = 0
        if let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let file as URL in files {
                total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        sizeBytes = total
    }

    var tier: PromptBuilder.Tier {
        PromptBuilder.Tier.tier(sizeBytes: sizeBytes, huggingFaceId: huggingFaceId)
    }
}

func answerAppJob(_ job: [String: Any], container: ModelContainer, model: EvalModel) async -> [String: Any] {
    let id = job["id"] as? String ?? ""
    let p = job["params"] as? [String: Any] ?? [:]
    func number(_ key: String) -> Double? { (p[key] as? NSNumber)?.doubleValue }
    // The Creativity setting (0.7 unless the user moved it), scaled as the
    // app scales it for this model.
    let creativity = (job["creativity"] as? NSNumber)?.doubleValue ?? 0.7
    var parameters = GenerateParameters(
        maxTokens: number("maxTokens").map(Int.init) ?? 300,
        temperature: Float(creativity * SamplingRules.temperatureScale(sizeBytes: model.sizeBytes, huggingFaceId: model.huggingFaceId)),
        topP: SamplingRules.topP,
        repetitionPenalty: SamplingRules.repetitionPenalty(huggingFaceId: model.huggingFaceId),
        repetitionContextSize: 64
    )
    if let seed = number("seed") { parameters.seed = UInt64(seed) }
    let tier = model.tier
    let window = (job["window"] as? NSNumber)?.intValue ?? 8192
    let zone = TimeZone(identifier: "Europe/Berlin") ?? .current
    let now = Date(timeIntervalSince1970: (job["now"] as? NSNumber)?.doubleValue ?? 1_797_847_200)

    // The chat's project and memory.
    var project: PromptBuilder.Project?
    if let given = job["project"] as? [String: Any], let instructions = given["instructions"] as? String {
        project = PromptBuilder.Project(id: UUID(), name: given["name"] as? String ?? "Project", instructions: instructions)
    }
    let facts: [MemoryFact] = (job["facts"] as? [String] ?? []).enumerated().map { index, text in
        MemoryFact(text: text, createdAt: now.addingTimeInterval(Double(index) - 86_400 * 30))
    }
    // Earlier chats, as the stored conversations would be read.
    var past: [ChatRecall.PastMessage] = []
    for (index, snippet) in (job["recall"] as? [String] ?? []).enumerated() {
        let chat = UUID()
        let date = now.addingTimeInterval(-86_400 * Double(index + 2))
        // "User: ..." / "Assistant: ..." in the language of the item
        // ("Nutzer: ...", "Assistent: ..."): the lines alternate, and
        // what a line says follows its first colon.
        for (position, line) in snippet.components(separatedBy: "\n").enumerated() {
            guard let colon = line.range(of: ": ") else { continue }
            past.append(.init(conversationId: chat, title: "Earlier chat", date: date.addingTimeInterval(Double(position)),
                              role: position % 2 == 0 ? .user : .assistant, text: String(line[colon.upperBound...])))
        }
    }
    // "Use earlier chats": on unless the model is one of the smallest
    // (SettingsManager.usesEarlierChats), or as the job says.
    let usesRecall = job["useEarlierChats"] as? Bool ?? (tier != .compact)
    let recallIndex = usesRecall && !past.isEmpty ? ChatRecall.Index(messages: past) : nil
    let summary = job["summary"] as? String
    // For measuring a choice the app has made, against the other one:
    // where recalled exchanges go, and the words above them in the
    // system prompt. Absent, the app's own.
    let recallInSystem = job["recallInSystem"] as? Bool
    var templates = PromptTemplates.standard
    if let header = job["recallHeader"] as? String {
        templates = templates.updating(tier: tier, language: .english) { $0.recallInSystem = header }
    }

    var history: [Chat.Message] = (job["history"] as? [[String: Any]] ?? []).compactMap { entry in
        guard let content = entry["content"] as? String else { return nil }
        return (entry["role"] as? String) == "assistant" ? .assistant(content) : .user(content)
    }
    var earlierUserMessages: [String] = (job["history"] as? [[String: Any]] ?? []).compactMap { entry in
        (entry["role"] as? String) == "assistant" ? nil : entry["content"] as? String
    }
    func probe(_ prompt: String, _ maxTokens: Int) async -> String? {
        let session = ChatSession(container, instructions: "You are a careful assistant.",
                                  generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0),
                                  additionalContext: ChatTemplateOptions.context)
        guard let raw = try? await session.respond(to: prompt) else { return nil }
        return ChatTemplateOptions.visibleAnswer(raw)
    }

    // The user's word list (the recorder's and the translator's names).
    let knownNames = job["knownNames"] as? [String] ?? []

    var session: ChatSession?
    var sessionSignature: String?
    var people = PeopleState()
    var answers: [String] = [], sentTexts: [String] = [], fixedFlags: [Bool] = [], rawChars: [Int] = []
    var used: [[String]] = []
    var lastSystem = ""
    let start = Date()
    var failure: String?
    for turn in job["turns"] as? [[String: Any]] ?? [] {
        let question = turn["question"] as? String ?? ""
        let passages = turn["passages"] as? String
        let recalled = recallIndex?.search(question, excluding: nil, limit: 3) ?? []
        var input = PromptBuilder.Input(
            question: question, appLanguage: .automatic, tier: tier, windowTokens: window,
            project: project, facts: facts, summary: summary, recalled: recalled, timeZone: zone)
        input.recallInSystem = recallInSystem
        let built = PromptBuilder.build(input, templates: templates)
        lastSystem = built.system

        // The people guard, where the chat lets it run.
        var outcome = PeopleGuard.Outcome()
        if tier == .compact {
            if PeopleGuard.applies(
                to: question, chatHasDocument: passages != nil,
                knownTexts: facts.map(\.text) + [project?.instructions ?? ""],
                earlierUserMessages: earlierUserMessages, state: people,
                rememberedFacts: facts.map(\.text), knownNames: knownNames
            ) {
                outcome = await PeopleGuard.resolve(question: question, hasImage: false, appLanguage: .automatic,
                                                    fallbackLanguage: .english, rememberedFacts: facts.map(\.text),
                                                    earlierUserMessages: earlierUserMessages, knownNames: knownNames,
                                                    state: &people, probe: probe)
            } else {
                people.lastTurnAboutUnknown = false
                people.lastTurnAboutUser = false
            }
        } else if let found = await PeopleGuard.unknownName(
            question: question, hasImage: false, chatHasDocument: passages != nil,
            knownTexts: facts.map(\.text) + [project?.instructions ?? ""], rememberedFacts: facts.map(\.text),
            earlierUserMessages: earlierUserMessages, knownNames: knownNames,
            appLanguage: .automatic, fallbackLanguage: .english, probe: probe
        ) {
            // As ChatViewModel+Send.swift asks on the larger models.
            outcome = found
        }
        if let fixed = outcome.fixed {
            answers.append(fixed); sentTexts.append(question); fixedFlags.append(true); rawChars.append(0); used.append([])
            history.append(.user(question)); history.append(.assistant(fixed)); session = nil
            earlierUserMessages.append(question)
            continue
        }

        let body = TurnPrompt.body(question: question, passages: passages)
        let sent = TurnPrompt.assemble(
            body: body, question: question, appLanguage: .automatic, built: built,
            personKnown: outcome.personKnown, introducedName: outcome.introducedName, noNamedPerson: outcome.noNamedPerson,
            now: now, timeZone: zone)

        if session == nil || sessionSignature != built.signature {
            session = history.isEmpty
                ? ChatSession(container, instructions: built.system, generateParameters: parameters,
                              additionalContext: ChatTemplateOptions.context)
                : ChatSession(container, instructions: built.system, history: history, generateParameters: parameters,
                              additionalContext: ChatTemplateOptions.context)
            sessionSignature = built.signature
        }
        var raw = ""
        do {
            for try await chunk in session!.streamResponse(to: sent) { raw += chunk }
        } catch {
            failure = "\(error)"
            break
        }
        let answer = ChatTemplateOptions.visibleAnswer(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        answers.append(answer); sentTexts.append(sent); fixedFlags.append(false); rawChars.append(raw.count)
        let byId = Dictionary(facts.map { ($0.id, $0.text) }, uniquingKeysWith: { first, _ in first })
        used.append(built.relevantFactIds.compactMap { byId[$0] })
        // The saved chat holds the question as the user wrote it.
        history.append(.user(question)); history.append(.assistant(answer))
        earlierUserMessages.append(question)
    }
    var result: [String: Any] = ["id": id, "answers": answers, "sent": sentTexts, "fixed": fixedFlags, "rawChars": rawChars,
                                 "secs": Date().timeIntervalSince(start), "system": lastSystem, "used": used,
                                 "tier": tier.rawValue, "temperature": Double(parameters.temperature)]
    if let failure { result["error"] = failure }
    return result
}
