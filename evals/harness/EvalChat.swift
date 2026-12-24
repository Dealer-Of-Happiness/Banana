// The scenario job "chat": one chat as the app runs it, in or outside a
// project, with remembered facts, a project's notes and files, and files
// attached to the chat along the way. It is what evals/scenarios/discipline.py
// sends: requests that have nothing to do with any of it, mixed with ones
// that need it.
//
// Like the "project" job (EvalScenarios.swift) it is the app's own code:
// which documents a turn may read and which passages go with a question
// (TurnDocuments, DocumentIndex), the system prompt and the note
// (PromptBuilder), how the turn is put together (TurnPrompt), the people
// guard on the smallest models, and the session rules of the send path.
//
// Copied into the harness by evals/harness/setup.sh.
import Foundation
import MLX
import MLXLMCommon

extension ScenarioRun {

    /// {"scenario": "chat", "window": 8192,
    ///  "project": {"name": "...", "instructions": "..."},        absent: a chat outside any project
    ///  "notes": [{"text": "...", "pinned": false}],              the project's notes
    ///  "facts": ["..."],                                         what the user asked to have remembered
    ///  "files": [{"name": "...", "text": "...", "project": true}],
    ///  "turns": [{"question": "...", "attach": [0]}],            "attach": files attached with this message
    ///  "options": {...},                                         wordings to try, see `ChatOptions`
    ///  "params": {...}}
    ///
    /// Result: "answers", "sent", "system", and per turn "passages" (whether
    /// document text went with the question) and "relevance" (how the
    /// question stood to the chat's own documents, `DocumentRelevance`).
    func chat() async -> [String: Any] {
        let id = job["id"] as? String ?? ""
        let options = ChatOptions(job["options"] as? [String: Any] ?? [:])
        let given = job["project"] as? [String: Any]
        let projectId = UUID()
        let files = job["files"] as? [[String: Any]] ?? []
        var storedIds: [UUID?] = []
        for file in files {
            let name = file["name"] as? String ?? "document"
            let text = file["text"] as? String ?? ""
            storedIds.append(try? await DocumentIndex.shared.store(name: name, fullText: text))
        }
        // The project's files: every file of the job unless it says
        // "project": false (a file that is only ever attached to the chat).
        var projectFiles: [(id: UUID, name: String, text: String)] = []
        if given != nil {
            for (index, file) in files.enumerated() where file["project"] as? Bool ?? true {
                guard let stored = storedIds[index] else { continue }
                projectFiles.append((stored, file["name"] as? String ?? "document", file["text"] as? String ?? ""))
            }
        }
        let templates = options.templates(for: tier)
        let project = given.map { given in
            PromptBuilder.Project(
                id: projectId, name: given["name"] as? String ?? "Project", instructions: given["instructions"] as? String ?? "",
                documentNames: projectFiles.map(\.name),
                documentOpenings: projectFiles.map { ProjectFileList.opening(of: $0.text) })
        }
        var facts: [MemoryFact] = []
        for (index, note) in (job["notes"] as? [[String: Any]] ?? []).enumerated() where given != nil {
            var fact = MemoryFact(text: note["text"] as? String ?? "", createdAt: now.addingTimeInterval(Double(index) - 86_400 * 20))
            fact.projectId = projectId
            fact.isPinned = note["pinned"] as? Bool ?? false
            facts.append(fact)
        }
        for (index, text) in (job["facts"] as? [String] ?? []).enumerated() {
            facts.append(MemoryFact(text: text, createdAt: now.addingTimeInterval(Double(index) - 86_400 * 40)))
        }

        var attached: [UUID] = []
        var saved: [(role: String, content: String)] = []
        var earlierUserMessages: [String] = []
        var people = PeopleState()
        var answers: [String] = [], sent: [String] = [], hadPassages: [Bool] = [], fixed: [Bool] = [], relevance: [String] = []
        // ChatViewModel.documentTurns: whether the turn before read the
        // chat's own documents.
        var afterDocumentTurn = false
        var lastSystem = ""
        var failure: String?
        let start = Date()
        for turn in job["turns"] as? [[String: Any]] ?? [] {
            let question = turn["question"] as? String ?? ""
            // ChatViewModel.perform: a document sent with a message is the
            // chat's from then on.
            let attachedNow = (turn["attach"] as? [NSNumber] ?? []).compactMap { number -> UUID? in
                let index = number.intValue
                return storedIds.indices.contains(index) ? storedIds[index] : nil
            }
            for document in attachedNow where !attached.contains(document) { attached.append(document) }
            let documents = TurnDocuments(attached: attached, project: projectFiles.map(\.id))
            let found = await documents.find(
                for: question, windowTokens: window,
                sentWithMessage: !attachedNow.isEmpty, afterDocumentTurn: afterDocumentTurn)
            // ChatViewModel.perform: a turn that leaves the chat's
            // documents behind starts the session again from the saved
            // chat, which has the questions without the documents.
            if afterDocumentTurn, !(found?.readAttached ?? false) {
                session = nil
                sessionKey = nil
            }
            afterDocumentTurn = found?.readAttached ?? false
            let passages = found?.text
            let stood = found?.attached?.rawValue ?? (documents.attachedHere.isEmpty ? "" : DocumentRelevance.unrelated.rawValue)
            let input = PromptBuilder.Input(
                question: question, appLanguage: .automatic, tier: tier, windowTokens: window,
                project: project, facts: facts, timeZone: zone)
            let built = PromptBuilder.build(input, templates: templates)
            lastSystem = built.system

            var outcome = PeopleGuard.Outcome()
            if tier == .compact {
                if PeopleGuard.applies(
                    to: question, chatHasDocument: !documents.attachedHere.isEmpty || !projectFiles.isEmpty,
                    knownTexts: facts.map(\.text) + [project?.instructions ?? ""],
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
                question: question, hasImage: false, chatHasDocument: !documents.attachedHere.isEmpty || !projectFiles.isEmpty,
                knownTexts: facts.map(\.text) + [project?.instructions ?? ""], rememberedFacts: facts.map(\.text),
                earlierUserMessages: earlierUserMessages, knownNames: [],
                appLanguage: .automatic, fallbackLanguage: .english, probe: probe
            ) {
                // As the chat asks on the larger models (4.0.1).
                outcome = found
            }
            if let text = outcome.fixed {
                answers.append(text); sent.append(question); hadPassages.append(passages != nil); fixed.append(true); relevance.append(stood)
                saved.append(("user", question)); saved.append(("assistant", text))
                earlierUserMessages.append(question)
                session = nil; sessionKey = nil
                continue
            }
            var body = TurnPrompt.body(
                question: question, passages: passages,
                keepsSections: passages.map(DocumentFacts.listsSchooling) ?? false,
                fromFilesOnly: found?.readAttached == false)
            // A line to try under passages that are all from the
            // project's files, in place of the app's.
            if let passages, found?.readAttached == false, let lead = options.fileLead {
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
            sent.append(prompt); hadPassages.append(passages != nil); fixed.append(false); relevance.append(stood)
            earlierUserMessages.append(question)
        }
        // The evaluation's documents do not stay behind on this Mac.
        for stored in storedIds.compactMap({ $0 }) { await DocumentIndex.shared.removeDocument(stored) }
        var result: [String: Any] = [
            "id": id, "answers": answers, "sent": sent, "system": lastSystem, "passages": hadPassages, "fixed": fixed,
            "relevance": relevance, "secs": Date().timeIntervalSince(start), "tier": tier.rawValue,
            "temperature": Double(parameters.temperature),
        ]
        if let failure { result["error"] = failure }
        return result
    }
}

/// Wordings a "chat" job may try in place of the app's. Every key is
/// optional; a job without options measures what the app sends.
///
///   "opening": ["old words", "new words"]    a replacement inside the opening paragraph
///   "pinnedHeader": "..."                    above the user's facts in the system prompt
///   "projectPinnedHeader": "... {project}"   above the project's notes
///   "projectDocuments": "... {documents}"    the list of the project's files ("" for none)
///   "newTextNote": "..."                     the line in front of a request for a new text ("" for none)
///   "fileLead": "..."                        the line under passages that are all from the project's files
struct ChatOptions {
    let values: [String: Any]

    init(_ values: [String: Any]) { self.values = values }

    var fileLead: String? { values["fileLead"] as? String }

    func templates(for tier: PromptBuilder.Tier) -> PromptTemplates {
        PromptTemplates.standard.updating(tier: tier, language: .english) { template in
            if let pair = values["opening"] as? [String], pair.count == 2 {
                template.opening = template.opening.replacingOccurrences(of: pair[0], with: pair[1])
            }
            if let text = values["pinnedHeader"] as? String { template.pinnedHeader = text }
            if let text = values["projectPinnedHeader"] as? String { template.projectPinnedHeader = text }
            if let text = values["projectDocuments"] as? String { template.projectDocuments = text }
            if let text = values["newTextNote"] as? String { template.newTextNote = text }
        }
    }
}
