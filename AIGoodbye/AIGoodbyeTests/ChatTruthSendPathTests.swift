//
//  ChatTruthSendPathTests.swift
//  AIGoodbyeTests
//
//  More of the chat's send path, end to end in the Simulator: that a
//  project's preview is the prompt a chat of the project really sends,
//  that a change made on a project's screen reaches the next message, the
//  sources kept with a document answer, an online lookup from the question
//  to the stored source (every request answered by a stub), Apple
//  Intelligence on a session of the test's own, and what earlier chats and
//  memory must never bring along.
//
//  Part of `ChatSendPathTests`, and so run one at a time with it: these
//  tests share the host app's memory and project stores.
//  Invented names.
//

#if targetEnvironment(simulator)

import Foundation
import Testing
@testable import AIGoodbye

/// Answers a chat's lookups from a table and remembers what was asked. A
/// table of its own, apart from `LookupStub`'s: the suites run side by
/// side. An address matches an entry when it contains the entry's text.
final class ChatLookupStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var routes: [(part: String, type: String, body: String, status: Int)] = []
    nonisolated(unsafe) private static var asked: [String] = []

    static func reset() {
        lock.lock()
        routes = []
        asked = []
        lock.unlock()
    }

    static func answer(_ part: String, json: String) { add(part, "application/json", json, 200) }
    static func answer(_ part: String, page: String) { add(part, "text/html; charset=utf-8", page, 200) }
    static func fail(_ part: String, status: Int) { add(part, "text/plain", "", status) }

    private static func add(_ part: String, _ type: String, _ body: String, _ status: Int) {
        lock.lock()
        routes.append((part, type, body, status))
        lock.unlock()
    }

    static var addresses: [String] {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }

    static func transport() -> OnlineLookup.Transport {
        let configuration = OnlineLookup.Transport.configuration()
        configuration.protocolClasses = [LoggingURLProtocol.self, ChatLookupStub.self]
        return OnlineLookup.Transport(session: URLSession(configuration: configuration), resolve: { _ in ["93.184.216.34"] })
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let address = request.url?.absoluteString ?? ""
        Self.lock.lock()
        Self.asked.append(address)
        let route = Self.routes.first { address.contains($0.part) }
        Self.lock.unlock()
        guard let url = request.url, let route,
              let response = HTTPURLResponse(url: url, statusCode: route.status, httpVersion: "HTTP/1.1",
                                             headerFields: ["Content-Type": route.type]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(route.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A session in Apple Intelligence's place: keeps what it is told and
/// answers with a sentence.
@MainActor
final class FakeIntelligenceSession: AppleIntelligenceSessioning {
    let instructions: String
    private(set) var prompts: [String] = []
    private(set) var temperatures: [Double] = []
    /// The answer to a prompt.
    var reply: (String) -> String = { _ in "The fake model's answer." }
    /// Fails the next stream with this, once.
    var failure: AppleIntelligenceError?

    init(instructions: String) { self.instructions = instructions }

    func prewarm() {}

    func respond(to prompt: String, temperature: Double) async throws -> String {
        prompts.append(prompt)
        temperatures.append(temperature)
        return reply(prompt)
    }

    func streamResponse(to prompt: String, temperature: Double) -> AsyncThrowingStream<String, Error> {
        prompts.append(prompt)
        temperatures.append(temperature)
        let failure = failure
        self.failure = nil
        let text = reply(prompt)
        return AsyncThrowingStream { continuation in
            if let failure {
                continuation.finish(throwing: failure)
                return
            }
            continuation.yield(String(text.prefix(8)))
            continuation.yield(text)
            continuation.finish()
        }
    }
}

extension ChatSendPathTests {

    // MARK: - Helpers

    /// Settings of the test's own for the two switches, removed with `name`.
    private static func switches(lookup: Bool) -> (defaults: UserDefaults, name: String) {
        let name = "aig-chat-truth-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        if lookup { OnlineLookup.setEnabled(true, in: defaults) }
        return (defaults, name)
    }

    /// A chat that looks things up through the stub.
    private static func lookupChat(on: Bool = true) async -> (chat: Chat, suite: String) {
        let chat = await Chat()
        let settings = switches(lookup: on)
        ChatLookupStub.reset()
        chat.viewModel.switches = settings.defaults
        chat.viewModel.lookupTransport = ChatLookupStub.transport()
        return (chat, settings.name)
    }

    private static func article(_ title: String, _ extract: String, edition: String) -> String {
        #"{"type":"standard","title":"\#(title)","displaytitle":"\#(title)","lang":"\#(edition)","extract":"\#(extract)","content_urls":{"desktop":{"page":"https://\#(edition).wikipedia.org/wiki/\#(title)"}}}"#
    }

    private static func hits(_ key: String) -> String {
        #"{"pages":[{"id":7,"key":"\#(key)","title":"\#(key)","excerpt":"x","description":"y"}]}"#
    }

    /// An earlier chat with one exchange, in a project or incognito.
    @discardableResult
    private static func pastChat(_ chat: Chat, question: String, answer: String, folderId: UUID? = nil,
                                 incognito: Bool = false) -> Conversation {
        let manager = chat.appState.conversationManager
        let past = manager.createConversation(title: "Earlier", folderId: folderId, isIncognito: incognito)
        _ = manager.addMessage(to: past, role: .user, content: question)
        _ = manager.addMessage(to: past, role: .assistant, content: answer)
        return past
    }

    private static func system(_ chat: Chat) -> String { chat.appState.engine.lastSessionInstructions ?? "" }
    private static func prompt(_ chat: Chat) -> String { chat.appState.engine.lastSimulatorPrompt ?? "" }

    // MARK: - The project's preview

    @Test func theProjectsPreviewIsWhatAChatOfTheProjectSends() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat(project: "Answer in one sentence and sign with Mara.")
        let folderId = try #require(chat.appState.currentConversation?.folderId)
        ProjectStore.shared.remember("The countertop will be oak", in: folderId, pinned: true)
        let file = try await ProjectStore.shared.addDocument(
            name: "Kitchen measurements \(UUID().uuidString.prefix(6)).txt",
            fullText: "The window in the kitchen is 1.4 meters wide. The ceiling is 2.55 meters high.", to: folderId)
        let question = "How wide is the kitchen window?"
        await chat.send(question)

        // What went to the model.
        let sentSystem = try #require(chat.appState.engine.lastSessionInstructions)
        let sentPrompt = try #require(chat.appState.engine.lastSimulatorPrompt)
        // What the project's screen shows for the same question.
        let window = LiveTurn.windowTokens(for: chat.model, requested: chat.appState.settings.contextWindow)
        let passages = await ProjectPromptPreview.documents(of: folderId).passages(for: question, windowTokens: window)
        let preview = ProjectPromptPreview.make(
            question: question, folder: (id: folderId, name: "Test project Bregenz"),
            appLanguage: chat.appState.settings.appLanguage, model: chat.model, windowTokens: window, passages: passages,
            fileOpenings: await LiveTurn.fileOpenings(of: folderId))
        #expect(preview.system == sentSystem)
        #expect(preview.prompt == sentPrompt)
        // And it is the whole of it: instructions, the file in the list
        // of files, the note, the passage, the question.
        #expect(sentSystem.contains("Files in this project"))
        #expect(sentSystem.contains("- \"" + file.name + "\": The window in the kitchen is 1.4 meters wide."))
        #expect(sentSystem.contains("- The countertop will be oak"))
        #expect(sentPrompt.hasPrefix("[Project instructions, follow them in this answer: Answer in one sentence and sign with Mara.]"))
        #expect(sentPrompt.contains("1.4 meters wide"))
        // Passages of the project's files stand under the line for files.
        #expect(sentPrompt.hasSuffix(TurnPrompt.fileLead + "\n" + question))

        // The answer keeps the file and the passage it was given.
        let answer = try #require(chat.answers.last)
        let source = try #require(answer.sources.first { $0.kind == .document })
        #expect(source.documentId == file.id)
        #expect(source.title == file.name)
        #expect(source.passage?.offset == 0)
        #expect(source.passage?.length == "The window in the kitchen is 1.4 meters wide. The ceiling is 2.55 meters high.".count)
        // The echo quotes nothing of the file, so no quote is kept.
        #expect(source.quote == nil)
        #expect(answer.sources.contains { $0.kind == .project })
        // The session remembers that it holds a passage of this file.
        #expect(chat.viewModel.sessionMaterial.documents == [file.id])
    }

    @Test func instructionsEditedOnTheProjectsScreenAreInTheNextMessageWithoutAnyReset() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat(project: "Sign every answer with Mara.")
        let folderId = try #require(chat.appState.currentConversation?.folderId)
        await chat.send("What is a good way to learn to swim?")
        #expect(Self.system(chat).contains("Sign every answer with Mara."))
        let keyBefore = try #require(chat.viewModel.sessionKey)

        // The same again: the session's key does not change, so a running
        // session is kept.
        await chat.send("And to ride a bike?")
        #expect(chat.viewModel.sessionKey == keyBefore)

        // What the editor on the project's screen does on Save, and
        // nothing more: no reset of the engine's sessions.
        try ProjectStore.shared.setInstructions("Sign every answer with Jonas.", for: folderId)
        await chat.send("And to bake bread?")
        #expect(Self.system(chat).contains("Sign every answer with Jonas."))
        #expect(!Self.system(chat).contains("Mara"))
        #expect(Self.prompt(chat).hasPrefix("[Project instructions, follow them in this answer: Sign every answer with Jonas.]"))
        // The key differs, which is what starts a new session on a device.
        #expect(chat.viewModel.sessionKey != keyBefore)

        // A note added there is in the next message's instructions too.
        ProjectStore.shared.remember("The pool opens at seven", in: folderId)
        await chat.send("When can I swim?")
        #expect(Self.system(chat).contains("- The pool opens at seven"))
    }

    @Test func aSessionThatWasGivenSomethingSinceDeletedIsStartedAgain() {
        var material = ChatViewModel.SessionMaterial()
        #expect(material.isEmpty)
        #expect(!material.isStale(visibleFacts: [], searchableDocuments: []))
        let fact = MemoryFact(text: "The door code is 4821")
        let other = MemoryFact(text: "My name is Jonas")
        let file = UUID()
        material.noteSent(facts: [fact], documents: [file])
        #expect(!material.isEmpty)
        // Still there: the session may go on.
        #expect(!material.isStale(visibleFacts: [other, fact], searchableDocuments: [UUID(), file]))
        // The note deleted, or edited, or the file removed from the project.
        #expect(material.isStale(visibleFacts: [other], searchableDocuments: [file]))
        var edited = fact
        edited.text = "The door code is 1111"
        #expect(material.isStale(visibleFacts: [edited], searchableDocuments: [file]))
        #expect(material.isStale(visibleFacts: [fact], searchableDocuments: []))
        // A fact that was only ever in the system prompt is the
        // signature's business, not this one's.
        #expect(!ChatViewModel.SessionMaterial().isStale(visibleFacts: [], searchableDocuments: []))
    }

    // MARK: - Online lookup, from the question to the stored source

    @Test func aLookupWithTheGlobeGroundsTheAnswerAndKeepsItsSource() async throws {
        let (chat, suite) = await Self.lookupChat()
        defer { chat.restore(); UserDefaults.standard.removePersistentDomain(forName: suite) }
        try chat.newChat()
        let extract = "Der Glasreiher ist ein erfundener Vogel am Bodensee."
        ChatLookupStub.answer("de.wikipedia.org/w/rest.php/v1/search/page", json: Self.hits("Glasreiher"))
        ChatLookupStub.answer("de.wikipedia.org/api/rest_v1/page/summary/Glasreiher", json: Self.article("Glasreiher", extract, edition: "de"))

        let question = "Was ist ein Glasreiher?"
        chat.viewModel.lookUpNextMessage = true
        await chat.send(question)

        // Asked once, in the question's language, and nowhere else.
        #expect(ChatLookupStub.addresses.count == 2)
        #expect(ChatLookupStub.addresses.allSatisfy { $0.hasPrefix("https://de.wikipedia.org/") })
        // The model answers from the article's text.
        let sent = Self.prompt(chat)
        #expect(sent.contains(extract))
        #expect(sent.contains(question))
        // As `OnlineLookup.groundedPrompt` words it for a German question.
        #expect(sent.contains("Wikipedia"))
        // The system prompt says that the app may have looked something up.
        #expect(Self.system(chat).contains(AssistantPrompt.onlineSentence))
        // Under the answer, and kept with it.
        let answer = try #require(chat.answers.last)
        #expect(answer.content.contains("de.wikipedia.org/wiki/Glasreiher"))
        let web = try #require(answer.sources.first { $0.kind == .web })
        #expect(web.title == "Glasreiher")
        #expect(web.url?.absoluteString == "https://de.wikipedia.org/wiki/Glasreiher")
        #expect(web.quote?.contains("erfundener Vogel") == true)
        // The globe counts for one message.
        #expect(!chat.viewModel.lookUpNextMessage)
        await chat.send("Und wie groß wird er?")
        #expect(ChatLookupStub.addresses.count == 2)
    }

    @Test func anEnglishQuestionIsLookedUpInTheEnglishWikipedia() async throws {
        let (chat, suite) = await Self.lookupChat()
        defer { chat.restore(); UserDefaults.standard.removePersistentDomain(forName: suite) }
        try chat.newChat()
        ChatLookupStub.answer("en.wikipedia.org/w/rest.php/v1/search/page", json: Self.hits("Glasreiher"))
        ChatLookupStub.answer("en.wikipedia.org/api/rest_v1/page/summary/Glasreiher",
                              json: Self.article("Glasreiher", "The Glasreiher is an invented bird of Lake Constance.", edition: "en"))
        chat.viewModel.lookUpNextMessage = true
        await chat.send("What is a Glasreiher bird?")
        #expect(ChatLookupStub.addresses.first?.hasPrefix("https://en.wikipedia.org/w/rest.php/v1/search/page") == true)
        #expect(Self.prompt(chat).contains("an invented bird of Lake Constance"))
        #expect(chat.answers.last?.sources.contains { $0.kind == .web && $0.url?.host() == "en.wikipedia.org" } == true)
    }

    @Test func whenNothingIsFoundOrTheNetworkIsDownTheModelAnswersAndTheAnswerSaysSo() async throws {
        let (chat, suite) = await Self.lookupChat()
        defer { chat.restore(); UserDefaults.standard.removePersistentDomain(forName: suite) }
        try chat.newChat()

        // Wikipedia has no article, in German or in English.
        ChatLookupStub.answer("wikipedia.org/w/rest.php/v1/search/page", json: #"{"pages":[]}"#)
        chat.viewModel.lookUpNextMessage = true
        await chat.send("Was ist ein Glasreiher?")
        var answer = try #require(chat.answers.last)
        #expect(answer.content.contains("Simulator test mode"))
        #expect(answer.content.hasSuffix("*(" + OnlineLookup.message(for: .notFound, language: .german) + ")*"))
        #expect(!answer.sources.contains { $0.kind == .web })
        // The model was asked the question as it stands, with no page.
        #expect(Self.prompt(chat).hasSuffix("Was ist ein Glasreiher?"))

        // No connection: every request fails.
        ChatLookupStub.reset()
        try chat.newChat()
        chat.viewModel.lookUpNextMessage = true
        await chat.send("Was ist ein Glasreiher?")
        answer = try #require(chat.answers.last)
        #expect(answer.content.hasSuffix("*(" + OnlineLookup.message(for: .unreachable, language: .german) + ")*"))
        #expect(!answer.sources.contains { $0.kind == .web })
        #expect(ChatLookupStub.addresses.count == 1)
    }

    @Test func aLinkInTheMessageIsReadAndAPageThatCannotBeReadIsSaidSoByTheApp() async throws {
        let (chat, suite) = await Self.lookupChat()
        defer { chat.restore(); UserDefaults.standard.removePersistentDomain(forName: suite) }
        try chat.newChat()
        ChatLookupStub.answer("example.org/seite", page: "<html><head><title>Hafenfest</title></head><body><p>Das Hafenfest in Lindau beginnt am 9. Mai.</p></body></html>")
        await chat.send("Wann beginnt das Fest? https://example.org/seite")
        #expect(ChatLookupStub.addresses == ["https://example.org/seite"])
        #expect(Self.prompt(chat).contains("Das Hafenfest in Lindau beginnt am 9. Mai."))
        let read = try #require(chat.answers.last)
        let web = try #require(read.sources.first { $0.kind == .web })
        #expect(web.title == "Hafenfest")
        #expect(web.url?.absoluteString == "https://example.org/seite")
        #expect(read.answeredBy == nil)

        // A page that is not there: the app says so, the model is not
        // asked to imagine what it might say.
        ChatLookupStub.reset()
        ChatLookupStub.fail("example.org/weg", status: 404)
        try chat.newChat()
        await chat.send("Fasse zusammen: https://example.org/weg")
        let failed = try #require(chat.answers.last)
        #expect(failed.answeredBy == AppAnswer.Kind.lookup.rawValue)
        #expect(!failed.content.contains("Simulator test mode"))
        #expect(failed.modelName == nil)
        #expect(failed.sources.isEmpty)
    }

    @Test func withTheSwitchOffNothingIsLookedUpWhateverIsAsked() async throws {
        let (chat, suite) = await Self.lookupChat(on: false)
        defer { chat.restore(); UserDefaults.standard.removePersistentDomain(forName: suite) }
        try chat.newChat()
        ChatLookupStub.answer("wikipedia.org", json: Self.hits("Glasreiher"))
        chat.viewModel.knowsSubject = { _ in false }
        chat.viewModel.lookUpNextMessage = true
        await chat.send("Was ist ein Glasreiher?")
        await chat.send("Who is Jonas von Halden?")
        await chat.send("Lies https://example.org/seite")
        #expect(ChatLookupStub.addresses.isEmpty)
        #expect(chat.answers.allSatisfy { !$0.sources.contains { $0.kind == .web } })
        // And the model is told what is true then.
        #expect(Self.system(chat).contains(AssistantPrompt.offlineSentence))
        #expect(!Self.system(chat).contains(AssistantPrompt.onlineSentence))
    }

    @Test func someoneTheModelDoesNotKnowIsLookedUpWithoutTheGlobe() async throws {
        let (chat, suite) = await Self.lookupChat()
        defer { chat.restore(); UserDefaults.standard.removePersistentDomain(forName: suite) }
        try chat.newChat()
        ChatLookupStub.answer("en.wikipedia.org/w/rest.php/v1/search/page", json: Self.hits("Jonas_von_Halden"))
        ChatLookupStub.answer("en.wikipedia.org/api/rest_v1/page/summary/Jonas_von_Halden",
                              json: Self.article("Jonas_von_Halden", "Jonas von Halden is an invented boat builder from Lindau.", edition: "en"))
        // The model says it knows the person: nothing is looked up.
        var asked: [String] = []
        chat.viewModel.knowsSubject = { subject in
            asked.append(subject)
            return true
        }
        await chat.send("Who is Jonas von Halden?")
        #expect(asked == ["Jonas von Halden"])
        #expect(ChatLookupStub.addresses.isEmpty)

        // It says it does not: the app looks, and the model answers from
        // what was found.
        chat.viewModel.knowsSubject = { _ in false }
        try chat.newChat()
        await chat.send("Who is Jonas von Halden?")
        #expect(ChatLookupStub.addresses.count == 2)
        #expect(Self.prompt(chat).contains("an invented boat builder from Lindau"))
        #expect(chat.answers.last?.sources.contains { $0.kind == .web } == true)
        // A question that is not "who or what is" is not looked up.
        try chat.newChat()
        await chat.send("Write a poem about boats.")
        #expect(ChatLookupStub.addresses.count == 2)
    }

    // MARK: - Apple Intelligence

    /// A chat answered by Apple Intelligence on sessions of the test's own.
    private static func intelligenceChat() async -> (chat: Chat, sessions: () -> [FakeIntelligenceSession], configure: (@escaping (FakeIntelligenceSession) -> Void) -> Void) {
        let chat = await Chat()
        final class Box { var sessions: [FakeIntelligenceSession] = []; var configure: (FakeIntelligenceSession) -> Void = { _ in } }
        let box = Box()
        chat.appState.engine.appleIntelligence.useSessions { instructions in
            let session = FakeIntelligenceSession(instructions: instructions)
            box.configure(session)
            box.sessions.append(session)
            return session
        }
        chat.appState.engine.select(.appleIntelligence)
        return (chat, { box.sessions }, { box.configure = $0 })
    }

    @Test func appleIntelligenceReceivesTheSamePromptAsADownloadedModel() async throws {
        let (chat, sessions, _) = await Self.intelligenceChat()
        defer { chat.restore() }
        let rule = "Answer in one sentence and sign with Mara."
        try chat.newChat(project: rule)
        let folderId = try #require(chat.appState.currentConversation?.folderId)
        ProjectStore.shared.remember("The countertop will be oak", in: folderId)
        let question = "Will the countertop be oak or beech?"
        await chat.send(question)

        let session = try #require(sessions().last)
        // The assembled turn, as the preview builds it for this model.
        let model = AIModel.appleIntelligence
        let window = LiveTurn.windowTokens(for: model, requested: chat.appState.settings.contextWindow)
        #expect(window == AppleIntelligenceService.contextWindowTokens)
        let preview = ProjectPromptPreview.make(
            question: question, folder: (id: folderId, name: "Test project Bregenz"),
            appLanguage: chat.appState.settings.appLanguage, model: model, windowTokens: window)
        #expect(session.instructions == preview.system)
        #expect(session.prompts == [preview.prompt])
        #expect(preview.prompt == "[Project instructions, follow them in this answer: \(rule)]\n\n\(question)")
        #expect(session.instructions.contains("- The countertop will be oak"))
        // The Creativity setting, per request.
        #expect(session.temperatures == [chat.appState.settings.temperature])
        // The answer is the session's, kept with the model's name.
        let answer = try #require(chat.answers.last)
        #expect(answer.content == "The fake model's answer.")
        #expect(answer.modelName == model.name)
        #expect(ChatViewModel.memoriesUsed(by: answer).contains("The countertop will be oak"))

        // A second turn goes to the same session, with its own note.
        await chat.send("And the handles?")
        #expect(sessions().count == 1)
        #expect(session.prompts.count == 2)
        #expect(session.prompts.last?.hasSuffix("And the handles?") == true)
    }

    @Test func appleIntelligenceKeepsALongChatInsideItsWindowWithNothingLostBetweenTheSummaryAndTheSeededTurns() async throws {
        let (chat, sessions, _) = await Self.intelligenceChat()
        defer { chat.restore() }
        try chat.newChat()
        let conversation = try #require(chat.appState.currentConversation)
        let manager = chat.appState.conversationManager
        // Thirty exchanges, each with a word of its own.
        for index in 1...30 {
            let question = manager.addMessage(to: conversation, role: .user,
                content: "Thema\(index): Was sollte ich über die Lieferung Nummer \(index) nach Bregenz wissen, und worauf muss ich achten?")
            let reply = manager.addMessage(to: conversation, role: .assistant,
                content: "Antwort\(index): Die Lieferung Nummer \(index) kommt mit dem Schiff, wird im Hafen geprüft und dann eingelagert.")
            chat.viewModel.messages.append(contentsOf: [question, reply])
        }
        let model = AIModel.appleIntelligence
        let history = try #require(chat.viewModel.historyTokens(for: model))
        // Less than half the window: what a session is really seeded with.
        #expect(history < ChatContextStore.historyTokens(windowTokens: AppleIntelligenceService.contextWindowTokens))
        // The summary as the model would write it (the Simulator has no
        // model to ask), sized to what Apple Intelligence keeps.
        let turns = ChatViewModel.turns(of: chat.viewModel.messages)
        let state = await ChatContextStore.shared.prepare(
            conversationId: conversation.id, turns: turns, windowTokens: AppleIntelligenceService.contextWindowTokens,
            language: .german, tier: .standard, historyTokens: history
        ) { _ in "Der Nutzer fragte nach den Lieferungen nach Bregenz; jede kommt mit dem Schiff und wird im Hafen geprüft." }
        defer { ChatContextStore.shared.remove(conversation.id) }
        #expect(state.didSummarize)
        #expect(state.coveredCount > 0 && state.coveredCount < turns.count)

        await chat.send("Und Lieferung Nummer 31?")
        let session = try #require(sessions().last)
        // The summary is in the instructions, and under it the turns
        // still read word for word.
        #expect(session.instructions.contains("Summary of the earlier conversation:\nDer Nutzer fragte nach den Lieferungen"))
        #expect(session.instructions.contains("Earlier in this conversation:"))
        // Nothing between the two is lost: every message the summary
        // does not stand for was seeded.
        for index in state.coveredCount..<turns.count {
            let marker = (turns[index].role == .user ? "Thema" : "Antwort") + String(index / 2 + 1) + ":"
            #expect(session.instructions.contains(marker), "message \(index) is in neither the summary nor the session")
        }
        // And what it does stand for is not there twice.
        #expect(!session.instructions.contains("Thema1:"))
        // Instructions, seeded turns and the question fit the 4,096
        // tokens with room for an answer.
        let tokens = (MLXService.weightedLength(of: session.instructions) + MLXService.weightedLength(of: session.prompts.last ?? "")) / 3
        #expect(tokens <= AppleIntelligenceService.seedBudgetTokens + 200, "\(tokens) tokens")
        #expect(tokens < AppleIntelligenceService.contextWindowTokens - 1200)
        // The marker of the summary stands in the chat.
        #expect(chat.viewModel.summaryMarkerMessageId == chat.viewModel.messages[state.coveredCount].id)
    }

    @Test func aTranscriptTooLongForAppleIntelligenceIsRetriedOnceFromTheSavedChat() async throws {
        let (chat, sessions, configure) = await Self.intelligenceChat()
        defer { chat.restore() }
        try chat.newChat()
        var first = true
        configure { session in
            // The first session's transcript has outgrown the window.
            if first { session.failure = .contextExceeded }
            first = false
        }
        await chat.send("What is the capital of France?")
        #expect(sessions().count == 2)
        #expect(chat.answers.last?.content == "The fake model's answer.")
        #expect(chat.viewModel.errorBanner == nil)
    }

    @Test func appleIntelligenceLooksSomeoneUpWithoutTheGlobeWhenTheSwitchIsOn() async throws {
        let (chat, sessions, configure) = await Self.intelligenceChat()
        let settings = Self.switches(lookup: true)
        defer { chat.restore(); UserDefaults.standard.removePersistentDomain(forName: settings.name) }
        ChatLookupStub.reset()
        chat.viewModel.switches = settings.defaults
        chat.viewModel.lookupTransport = ChatLookupStub.transport()
        ChatLookupStub.answer("en.wikipedia.org/w/rest.php/v1/search/page", json: Self.hits("Jonas_von_Halden"))
        ChatLookupStub.answer("en.wikipedia.org/api/rest_v1/page/summary/Jonas_von_Halden",
                              json: Self.article("Jonas_von_Halden", "Jonas von Halden is an invented boat builder from Lindau.", edition: "en"))
        // Asked on the side whether it knows the person, the model says no.
        configure { session in
            session.reply = { prompt in prompt.contains("Answer only yes or no") ? "No." : "He builds boats in Lindau." }
        }
        try chat.newChat()
        await chat.send("Who is Jonas von Halden?")

        let all = sessions()
        // The side question went to a session of its own, greedy.
        let side = try #require(all.first { $0.prompts.contains { $0.contains("Answer only yes or no") } })
        #expect(side.instructions == "You are a careful assistant.")
        #expect(side.temperatures == [0])
        // Then the lookup, and the chat's session answers from the article.
        #expect(ChatLookupStub.addresses.count == 2)
        let answering = try #require(all.last { $0.prompts.contains { $0.contains("an invented boat builder from Lindau") } })
        #expect(answering.instructions.contains(AssistantPrompt.onlineSentence))
        let answer = try #require(chat.answers.last)
        #expect(answer.content.hasPrefix("He builds boats in Lindau."))
        #expect(answer.sources.contains { $0.kind == .web && $0.title == "Jonas_von_Halden" })

        // With the switch off the same question asks nobody anything.
        let off = Self.switches(lookup: false)
        defer { UserDefaults.standard.removePersistentDomain(forName: off.name) }
        chat.viewModel.switches = off.defaults
        try chat.newChat()
        let before = ChatLookupStub.addresses.count
        await chat.send("Who is Jonas von Halden?")
        #expect(ChatLookupStub.addresses.count == before)
        #expect(sessions().last?.instructions.contains(AssistantPrompt.onlineSentence) == false)
    }

    // MARK: - Temperature

    @Test func aRecordingsSummaryIsWrittenAtTheMeasuredTemperatureNotTheSlidersOne() async throws {
        // The measured values, whatever Creativity is set to.
        #expect(abs(RecordingSummarizer.temperature(for: .qwen35_08B) - 0.105) < 0.0001)
        #expect(abs(RecordingSummarizer.temperature(for: .qwen35_2B) - 0.301) < 0.0001)
        #expect(RecordingSummarizer.temperature(for: .qwen35_9BPro) == 0.7)
        #expect(RecordingSummarizer.temperature(for: .appleIntelligence) == 0.3)
        #expect(SamplingRules.measuredCreativity == 0.7)

        // The engine hands an answer's own temperature to the backend,
        // and the chat's when none is given.
        let (chat, sessions, _) = await Self.intelligenceChat()
        defer { chat.restore() }
        let engine = chat.appState.engine
        let slider = chat.appState.settings.temperature
        defer { chat.appState.settings.temperature = slider }
        chat.appState.settings.temperature = 1.0
        try await engine.startCleanSession(model: .appleIntelligence, instructions: "You write short, faithful notes.")
        for try await _ in engine.respondStream(model: .appleIntelligence, prompt: "Summarise.", image: nil,
                                                temperature: RecordingSummarizer.temperature(for: .appleIntelligence)) {}
        #expect(sessions().last?.temperatures == [0.3])
        #expect(engine.lastSimulatorTemperature == 0.3)
        for try await _ in engine.respondStream(model: .appleIntelligence, prompt: "And a chat answer.", image: nil) {}
        #expect(sessions().last?.temperatures == [0.3, 1.0])
        #expect(engine.lastSimulatorTemperature == nil)
    }

    // MARK: - Incognito

    @Test func nothingOfAnIncognitoChatIsRecalledOrOfferedForMemory() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        chat.appState.settings.useEarlierChats = true
        let secret = Self.pastChat(chat, question: "My landlord in Konstanz is called Jonas von Halden, remember the landlord.",
                                   answer: "Noted: your landlord in Konstanz is Jonas von Halden.", incognito: true)
        try chat.newChat()
        await chat.send("What is my landlord in Konstanz called?")
        #expect(!Self.system(chat).contains("Halden"))
        #expect(!Self.system(chat).contains("From earlier chats"))
        #expect(!Self.prompt(chat).contains("Halden"))

        // The same chat, no longer incognito, is found.
        let kept = chat.appState.conversationManager.setIncognito(false, for: secret)
        await chat.send("What is my landlord in Konstanz called?")
        #expect(Self.system(chat).contains("From earlier chats"))
        #expect(Self.system(chat).contains("Jonas von Halden"))
        // And made incognito again, it is gone with the next message.
        chat.appState.conversationManager.setIncognito(true, for: kept)
        await chat.send("What is my landlord in Konstanz called?")
        #expect(!Self.system(chat).contains("Halden"))

        // What is said in an incognito chat is neither offered nor saved.
        let before = MemoryStore.shared.facts.count
        let incognito = chat.appState.conversationManager.createConversation(isIncognito: true)
        chat.appState.currentConversation = incognito
        chat.viewModel.loadConversation(incognito)
        await chat.send("I live in Bregenzerwald-Unterdorf and I need a packing list for a hike.")
        #expect(chat.viewModel.memorySuggestions.isEmpty)
        chat.appState.settings.memorySuggestions = .automatic
        await chat.send("I work as a carpenter in Bregenzerwald-Oberdorf.")
        #expect(MemoryStore.shared.facts.count == before)
        #expect(chat.viewModel.memoryNotice == nil)
        // Nor does its summary reach the disk.
        #expect(ChatContextStore.shared.record(for: incognito.id) == nil)

        // An offer made before the chat was turned incognito can no
        // longer be accepted.
        chat.appState.settings.memorySuggestions = .ask
        try chat.newChat()
        await chat.send("I live in Bregenzerwald-Unterdorf and I need a packing list for a hike.")
        let message = try #require(chat.viewModel.messages.first { $0.role == .user })
        if let offer = chat.viewModel.memorySuggestions[message.id]?.first {
            let open = try #require(chat.appState.currentConversation)
            chat.appState.conversationManager.setIncognito(true, for: open)
            chat.viewModel.acceptSuggestion(offer, for: message.id)
            #expect(MemoryStore.shared.facts.count == before)
            #expect(chat.viewModel.memorySuggestions.isEmpty)
        } else {
            Issue.record("Nothing was offered for a message that says where the user lives")
        }
    }

    // MARK: - Projects and earlier chats

    @Test func aProjectsChatRecallsOnlyItsOwnProjectUnlessAnotherIsNamed() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        chat.appState.settings.useEarlierChats = true
        let manager = chat.appState.conversationManager
        let garden = manager.createFolder(name: "Garten Lindau")
        let taxes = manager.createFolder(name: "Steuer Bregenz")
        defer {
            manager.deleteFolder(garden, deleteContents: true)
            manager.deleteFolder(taxes, deleteContents: true)
        }
        Self.pastChat(chat, question: "How high may the garden fence be?", answer: "The garden fence may be 1.8 meters high.",
                      folderId: garden.id)

        func ask(_ question: String, in folder: Folder?) async {
            let conversation = manager.createConversation(folderId: folder?.id)
            chat.appState.currentConversation = conversation
            chat.viewModel.loadConversation(conversation)
            await chat.send(question)
        }
        // In the tax project the garden's chats are not recalled...
        await ask("How high may the garden fence be?", in: taxes)
        #expect(!Self.system(chat).contains("1.8 meters"))
        // ...unless the question names the garden project.
        await ask("How high may the garden fence be in the Garten Lindau project?", in: taxes)
        #expect(Self.system(chat).contains("1.8 meters"))
        // Another chat of the garden project recalls it,
        await ask("How high may the garden fence be?", in: garden)
        #expect(Self.system(chat).contains("1.8 meters"))
        // and a chat outside any project does not: a project keeps what
        // was said in it together (`ChatRecall.scope`)...
        Self.pastChat(chat, question: "Which roses did we plant by the gate?", answer: "We planted Gloria Dei roses by the gate.",
                      folderId: garden.id)
        await ask("Which roses did we plant by the gate?", in: nil)
        let loose = chat.appState.currentConversation
        #expect(!Self.system(chat).contains("Gloria Dei"))
        #expect(chat.answers.last?.sources.contains { $0.kind == .chat } == false)
        // ...unless the question names the project.
        await ask("Which roses did we plant by the gate, as we said in Garten Lindau?", in: nil)
        #expect(Self.system(chat).contains("Gloria Dei"))
        #expect(chat.answers.last?.sources.contains { $0.kind == .chat && $0.title == "Earlier" } == true)
        for conversation in [loose, chat.appState.currentConversation].compactMap({ $0 }) {
            manager.deleteConversation(conversation)
        }
    }

    @Test func anAnswerThatUsedAnEarlierChatNamesItAsASource() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        chat.appState.settings.useEarlierChats = true
        let manager = chat.appState.conversationManager
        let earlier = Self.pastChat(chat, question: "When does the ferry to Meersburg leave, and from which pier?",
                                    answer: "The ferry to Meersburg leaves at 14:35 from pier 3.")
        manager.renameConversation(earlier, to: "Ferry to Meersburg")
        try chat.newChat()
        let asking = try #require(chat.appState.currentConversation)
        defer { manager.deleteConversation(asking) }
        await chat.send("When does the ferry to Meersburg leave?")
        #expect(Self.system(chat).contains("14:35 from pier 3"))

        // Kept with the answer: the chat by its name and id, and what was
        // asked there.
        let answer = try #require(chat.answers.last)
        let sources = answer.sources.filter { $0.kind == .chat }
        #expect(sources.count == 1)
        #expect(sources.first?.title == "Ferry to Meersburg")
        #expect(sources.first?.conversationId == earlier.id)
        #expect(sources.first?.quote == "When does the ferry to Meersburg leave, and from which pier?")
        // Shown under the answer as a chip of its own, and counted in the
        // message's details.
        let chips = ChatViewModel.sourceChips(for: answer.sources)
        let chip = try #require(chips.first { $0.kind == .chat })
        #expect(chip.title == "Earlier chat: Ferry to Meersburg")
        #expect(chip.symbol == "clock.arrow.circlepath")
        #expect(ChatViewModel.details(for: answer).sourceCount >= 1)

        // A question the earlier chat has nothing to do with has no such source.
        await chat.send("What is the capital of Portugal?")
        #expect(chat.answers.last?.sources.contains { $0.kind == .chat } == false)

        // Still readable after it was written by a later version and
        // read by this one: the kind and the id survive the stored JSON.
        let stored = try #require(StoredJSON.data(sources))
        let read = StoredJSON.list(SourceReference.self, from: stored)
        #expect(read.first?.kind == .chat && read.first?.conversationId == earlier.id)
        manager.deleteConversation(earlier)
    }

    @Test func aDeletedChatAClearedChatAndADeletedNoteAreGoneWithTheNextMessage() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        chat.appState.settings.useEarlierChats = true
        let manager = chat.appState.conversationManager
        let first = Self.pastChat(chat, question: "Which ferry goes to Lindau harbour?", answer: "The Glasreiher ferry goes to Lindau harbour.")
        let second = Self.pastChat(chat, question: "Which bakery in Bregenz opens early?", answer: "The Sonnenhof bakery in Bregenz opens at five.")
        try chat.newChat()
        await chat.send("Which ferry goes to Lindau harbour?")
        #expect(Self.system(chat).contains("Glasreiher ferry"))
        await chat.send("Which bakery in Bregenz opens early?")
        #expect(Self.system(chat).contains("Sonnenhof bakery"))

        // Deleted: not recalled again, though the index was built with it.
        manager.deleteConversation(first)
        await chat.send("Which ferry goes to Lindau harbour?")
        #expect(!Self.system(chat).contains("Glasreiher"))
        // Cleared: its messages are deleted, the chat stays.
        manager.deleteMessages(Array(second.messages))
        await chat.send("Which bakery in Bregenz opens early?")
        #expect(!Self.system(chat).contains("Sonnenhof"))

        // A note: in the prompt while it exists, in none after.
        let note = "the test harbour master is called Mara Lindqvist"
        chat.willSave(note)
        MemoryStore.shared.remember(note)
        await chat.send("What is the harbour master called?")
        #expect(Self.system(chat).contains(note) || Self.prompt(chat).contains(note))
        let fact = try #require(MemoryStore.shared.facts.first { $0.text == note })
        MemoryStore.shared.delete(fact)
        await chat.send("What is the harbour master called?")
        #expect(!Self.system(chat).contains(note))
        #expect(!Self.prompt(chat).contains(note))
        #expect(chat.viewModel.sessionMaterial.facts[fact.id] == nil)
    }
}

#endif
