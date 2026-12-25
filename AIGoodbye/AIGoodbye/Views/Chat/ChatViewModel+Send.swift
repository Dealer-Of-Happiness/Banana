//
//  ChatViewModel+Send.swift
//  AIGoodbye
//
//  Sending a turn: the message is saved and shown, the app answers
//  what it can itself, the model answers the rest, and the answer is
//  checked and saved.
//

import SwiftUI
import UIKit

extension ChatViewModel {

    // MARK: - Send

    func sendMessage() async {
        guard !isGenerating else { return }

        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let image = pendingImage
        let imageId = pendingImageId
        let documentName = pendingDocumentName
        let documentContent = pendingDocumentContent
        let documentId = pendingDocumentId

        guard !text.isEmpty || image != nil || documentName != nil else { return }

        // Clear composer state, and the saved draft with it.
        inputText = ""
        UserDefaults.standard.removeObject(forKey: Self.draftKey(for: currentConversationId))
        pendingImage = nil
        pendingImageId = nil
        pendingDocumentName = nil
        pendingDocumentContent = nil
        pendingDocumentId = nil
        errorBanner = nil
        composer.attachmentFailure = nil
        // The globe counts for this message only.
        let lookUp = lookUpNextMessage
        lookUpNextMessage = false

        // Build model prompt and display text.
        let prompt: String
        let displayMessage: String
        var hiddenContext: String?
        var summarySeed: String?

        if let docName = documentName {
            let question = text.isEmpty ? L10n.text("Please analyze this document and provide a summary.") : text
            prompt = question
            displayMessage = "[\(docName)] \(text.isEmpty ? L10n.text("Analyze this document") : text)"
            // Only the question is persisted; the relevant passages are
            // retrieved fresh for each turn in `perform` so history never
            // fills up with duplicated document text.
            hiddenContext = question
            // Summaries have no keywords to match, so seed the opening of
            // the document as a fallback for this first turn.
            if text.isEmpty, let preview = documentContent {
                summarySeed = "Opening of the document \(docName):\n\n\(preview)"
            }
        } else if text.isEmpty && image != nil {
            prompt = L10n.text("What's in this image?")
            displayMessage = prompt
        } else {
            prompt = text
            displayMessage = text
        }

        var request = PendingRequest(
            prompt: prompt,
            displayMessage: displayMessage,
            hiddenContext: hiddenContext,
            image: image,
            imageId: imageId,
            attachmentType: image != nil ? .image : (documentName != nil ? .document : nil),
            persistUserMessage: true,
            // Only attach a document id when a document was actually sent.
            documentId: documentName != nil ? documentId : nil,
            transientContext: summarySeed
        )
        request.lookUp = lookUp

        await perform(request)
    }

    /// Voice mode entry point: sends spoken text as a normal chat turn.
    func sendVoicePrompt(_ text: String, spokenLanguage: AppLanguage? = nil) async {
        guard !isGenerating else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorBanner = nil
        var request = PendingRequest(
            prompt: trimmed,
            displayMessage: trimmed,
            hiddenContext: nil,
            image: nil,
            imageId: nil,
            attachmentType: nil,
            persistUserMessage: true
        )
        request.spokenLanguage = spokenLanguage
        await perform(request)
    }

    // MARK: - Core request execution

    func perform(_ request: PendingRequest) async {
        guard let appState else { return }

        // Claim the engine synchronously, before any suspension point. The
        // callers that spawn `Task { await perform(...) }` return to the UI
        // first, so without this a second tap on Send or Regenerate starts a
        // concurrent run that orphans the first one's task.
        guard !isGenerating else { return }
        isGenerating = true
        // From here to the answer's first word is the wait the message
        // details show ("Time to first word").
        let waitClock = ContinuousClock()
        let askedAt = waitClock.now
        // This run's identity. Switching chats releases the composer at once
        // (see `loadConversation`); the cancelled run then finishes on its
        // own time and must not touch the state of the chat now on screen.
        let token = UUID()
        generationToken = token

        // Ensure a conversation exists.
        var conversation = appState.currentConversation
        if conversation == nil {
            conversation = appState.conversationManager.createConversation()
            appState.currentConversation = conversation
            currentConversationId = conversation?.id
        }

        // Regenerate: take the old answer off screen (and out of the history
        // the session is rebuilt from) but leave it saved. Deleting it up
        // front lost a good answer whenever the new one never came - a
        // failure, Stop before the first token, or "Not Now" on a download.
        let replaced: ReplacedAnswer?
        if let id = request.replacingMessageId, let index = messages.firstIndex(where: { $0.id == id }) {
            replaced = ReplacedAnswer(id: id, message: messages[index], index: index)
            messages.remove(at: index)
        } else {
            replaced = nil
        }

        // Newly attached document becomes part of the conversation, so every
        // later question can retrieve from it.
        if let docId = request.documentId, request.persistUserMessage, let conv = conversation,
           !conv.attachedDocumentIds.contains(docId) {
            conv.attachedDocumentIds.append(docId)
            appState.conversationManager.updateConversation(conv)
        }

        // Persist and show the user message FIRST - before any await. On a
        // document chat, retrieval takes seconds; doing it first meant the
        // user's message simply vanished for that whole window, Stop did
        // nothing because there was no task yet, and switching conversations
        // mid-retrieval dropped the message into the wrong chat.
        if request.persistUserMessage, let conv = conversation {
            let userMessage = appState.conversationManager.addMessage(
                to: conv,
                role: .user,
                content: request.displayMessage,
                attachmentType: request.attachmentType,
                attachmentId: request.imageId,
                hiddenContext: request.hiddenContext
            )
            messages.append(userMessage)
            adoptOutgoingAttachments(for: userMessage, in: conv) // feat/chat-ui hook: ChatViewModel+Composer.swift
            // Something in it worth remembering is offered under it (or
            // saved, or left alone: the user's choice in Settings).
            offerMemory(from: request.prompt, for: userMessage, in: conv)

            if let image = request.image, let imageId = request.imageId {
                imageCache[imageId] = image
                saveImage(image, withId: imageId)
                conv.attachedImageIds.append(imageId)
                // Saved now, not with the answer: a crash while the model
                // loads left the append unsaved, and the launch sweep then
                // deleted the photo as an orphan.
                appState.conversationManager.updateConversation(conv)
            }
        }

        // Remember the request for retry/consent flows. Every field is
        // carried over - a retry that quietly dropped the document id or the
        // summary seed would answer a different question.
        var retryable = request
        retryable.persistUserMessage = false
        lastRequest = retryable

        // Route to a backend; may require download consent.
        let routedModel: AIModel
        do {
            routedModel = try route(request, engine: appState.engine)
        } catch let error as ChatEngine.RouteError {
            isGenerating = false
            generationToken = nil
            // The old answer is shown again while the consent sheet is up;
            // approving re-runs this request, which hides it once more.
            restore(replaced, in: conversation?.id)
            handleRouteError(error)
            return
        } catch {
            isGenerating = false
            generationToken = nil
            restore(replaced, in: conversation?.id)
            errorBanner = ErrorBanner(message: error.localizedDescription, canRetry: true)
            return
        }

        streamingText = nil

        // Whether this turn had to fetch the model first, so a cancellation
        // can be explained accurately.
        let wasDownloading = routedModel.backend == .mlx && !routedModel.isDownloaded

        // The conversation's identity, captured before the task: the model
        // object itself may be deleted (swipe-to-delete, Clear All) while
        // the answer is in flight, and touching a deleted SwiftData model
        // traps.
        let conversationId = conversation?.id

        let task = Task {
            var finalText = ""
            var failure: String?
            var cancelledDownload = false
            var wasCancelled = false
            var stoppedLooping = false
            var reachedLimit = false
            // Which of the app's own answers this turn got, if one.
            var answeredBy: AppAnswer.Kind?
            // Kept with the answer: what it rests on (a tool's result,
            // the remembered facts it was given, a web page), the model
            // that wrote it and how fast.
            var sources: [SourceReference] = []
            var modelName: String?
            var stats: GenerationStats?

            do {
                // The chat's project (its folder) and whether it is
                // incognito, read once before the first suspension: the
                // chat can be deleted while its documents are searched,
                // and a deleted SwiftData object must not be read again.
                let folder = self.folder(of: conversation)
                let isIncognito = conversation?.isIncognito ?? false
                // A lookup from a private chat is listed in the network
                // log without what was looked up: the log is a file.
                let lookupTransport: OnlineLookup.Transport = {
                    var transport = self.lookupTransport
                    transport.withholdsWords = isIncognito
                    return transport
                }()
                let attachedDocumentIds = conversation?.attachedDocumentIds ?? []
                let libraryIds = KnowledgeLibrary.shared.activeDocumentIds
                // A project's documents take part in every chat of the
                // project the way the library's do in every chat: a
                // passage comes along when it fits the question (see
                // `TurnDocuments`, which the project's preview searches
                // with as well).
                let projectDocumentIds = ProjectStore.shared.documentIds(for: folder?.id)
                let documents = TurnDocuments(attached: attachedDocumentIds, library: libraryIds, project: projectDocumentIds)
                let projectOnlyIds = documents.projectOnly
                let searchableIds = documents.searchable
                let windowTokens = self.windowTokens(for: routedModel)

                // The document brain: pull the passages relevant to THIS
                // question out of the chat's documents. Runs inside the
                // cancellable task, and off the main actor, so Stop works and
                // the UI stays responsive while it searches. Used for this
                // generation only - never written into history, which would
                // crowd out the conversation itself.
                var passages: String?
                // The turn before read the chat's own documents and this
                // one does not: see where the session is started.
                var leftDocuments = false
                // The passages are all from the project's or the
                // library's files: none of the chat's own documents.
                var passagesFromFilesOnly = false
                // The documents' text, when the answer is about them: its
                // dates are checked against it afterwards (`DocumentFacts`).
                var documentSource: String?
                // The same documents whole, once each: what the app looks
                // up itself (see `DocumentAnswers`).
                var documentFullText: String?
                // A question about the screenshot sent after the document:
                // given the document's passages with "Ist AiGoodbye im
                // Screenshot zu sehen?", the smallest model answered about
                // the PDF as if there were no picture. The passages are
                // left out for such a question; the app's own lookups still
                // have the whole text.
                let aboutLatestPicture: Bool = {
                    let earlier = Array(messages.dropLast(request.persistUserMessage ? 1 : 0))
                    guard request.documentId == nil,
                          let picture = earlier.lastIndex(where: { $0.role == .user && $0.attachmentType == .image }),
                          picture > (earlier.lastIndex(where: { $0.role == .user && $0.attachmentType == .document }) ?? -1)
                    else { return false }
                    return PictureAnswers.refersToPicture(request.prompt) && !PictureAnswers.refersToDocument(request.prompt)
                }()
                // Documents attached to this chat, not the ones in the
                // background of every chat.
                let attachedHere = documents.attachedHere
                // The message being answered and the one before it, for
                // whether this turn is about those documents: one came
                // with the message, or the turn before read them.
                let asked = messages.last { $0.role == .user }
                let sentWithDocument = request.documentId != nil
                    || asked?.attachments.contains { $0.type == .document } == true
                let followsDocumentTurn: Bool = {
                    if let conversationId, let known = documentTurns[conversationId] { return known }
                    let earlier = messages.filter { $0.role == .user }.dropLast()
                    return earlier.last?.attachments.contains { $0.type == .document } ?? false
                }()
                if request.image == nil, !searchableIds.isEmpty {
                    // Whole, for what the app looks up itself, even when a
                    // question has no words to search for ("Von wann bis
                    // wann?").
                    var wholeTexts: [String] = []
                    if !attachedHere.isEmpty {
                        for id in searchableIds where !projectOnlyIds.contains(id) {
                            if let full = await DocumentIndex.shared.fullText(for: id) { wholeTexts.append(full) }
                        }
                        documentFullText = wholeTexts.joined(separator: "\n\n")
                    }
                    // Budgeted against the window the ROUTED backend has
                    // (`TurnDocuments.passageBudget`). The chat's own
                    // documents come along when the message is about
                    // them, not with every message from the one that
                    // attached them on: asked to describe a morning walk
                    // with a price list in front of the request, the 2B
                    // model answered that it could not describe one
                    // (`DocumentRelevance`).
                    if !aboutLatestPicture {
                        let found = await documents.find(
                            for: request.prompt, windowTokens: windowTokens,
                            sentWithMessage: sentWithDocument,
                            afterDocumentTurn: followsDocumentTurn)
                        if let conversationId { documentTurns[conversationId] = found?.readAttached ?? false }
                        leftDocuments = followsDocumentTurn && !(found?.readAttached ?? false)
                        if let retrieved = found?.text {
                            passages = retrieved
                            passagesFromFilesOnly = found?.readAttached == false
                            if found?.readAttached == true {
                                documentSource = ([retrieved] + wholeTexts).joined(separator: "\n")
                            }
                        }
                    }
                }
                // The question with its passages and the line that says
                // how to use them (see `TurnPrompt`).
                var body = TurnPrompt.body(
                    question: request.prompt, passages: passages,
                    keepsSections: passages.map(DocumentFacts.listsSchooling) ?? false,
                    seed: request.transientContext,
                    fromFilesOnly: passagesFromFilesOnly
                )
                try Task.checkCancellation()

                // What code can answer exactly, the app answers itself,
                // before the model is asked: a memory command, a
                // document's or a picture's text, where a name came from,
                // what the app is, ages and dates from the chat's
                // documents, places, sums, today's date. One call; the
                // responders and their order are in `AnswerPipeline`.
                let pictureInChat = pictureInReach(of: request)
                var memoryForCommands = memoryActions(folder: folder)
                memoryForCommands.isPrivateChat = isIncognito
                let answerContext = makeAnswerContext(
                    for: request, model: routedModel, appLanguage: appState.settings.appLanguage,
                    ownDocumentIds: attachedDocumentIds.filter { !libraryIds.contains($0) },
                    documentFullText: documentFullText, pictureInChat: pictureInChat,
                    memory: memoryForCommands
                )
                var appAnswer = await AnswerPipeline.answer(for: answerContext)
                // What a tool worked out for a part of the message goes to
                // the model as a fact, in the note in front of the
                // question.
                var toolFact: String?
                if appAnswer == nil, let material = await AnswerPipeline.toolMaterial(for: answerContext) {
                    toolFact = material.text
                    sources.append(material.source)
                }
                try Task.checkCancellation()

                // Online, only with the switch in Settings on: the page
                // behind a link in the message, or (the globe in the
                // composer) the Wikipedia article for what it asks about.
                // The model then answers from that text alone.
                let answerLanguage = answerContext.replyLanguage
                let lookupIsOn = OnlineLookup.isEnabled(in: switches) && request.image == nil
                var grounded: OnlineLookup.Source?
                // Said under the answer when a lookup the user asked for
                // gave nothing and the model answered by itself.
                var lookupNotice: String?
                if appAnswer == nil, lookupIsOn {
                    // A third of the window for the page; the rest is for
                    // the instructions and the answer.
                    let room = max(600, windowTokens / 3) * 3
                    if let link = LinkReader.link(in: request.prompt) {
                        do {
                            let page = try await LinkReader.read(link, defaults: switches, transport: lookupTransport)
                            grounded = page.source
                            body = OnlineLookup.groundedPrompt(
                                question: request.prompt, source: page.source,
                                text: String(page.text.prefix(room)), language: answerLanguage)
                        } catch let failure as OnlineLookup.Failure {
                            // A model that cannot open the link writes a
                            // summary of what such a page might say. The
                            // app says why it could not read it instead.
                            appAnswer = AppAnswer(OnlineLookup.message(for: failure, language: answerLanguage), kind: .lookup)
                        }
                    } else if request.lookUp {
                        do {
                            let article = try await OnlineLookup.article(
                                for: request.prompt, language: answerLanguage, defaults: switches, transport: lookupTransport)
                            let source = article.source(language: answerLanguage)
                            grounded = source
                            body = OnlineLookup.groundedPrompt(
                                question: request.prompt, source: source,
                                text: String(article.extract.prefix(room)), language: answerLanguage)
                        } catch let failure as OnlineLookup.Failure {
                            lookupNotice = OnlineLookup.message(for: failure, language: answerLanguage)
                        }
                    }
                    try Task.checkCancellation()
                }

                // No text recognition is run on the picture for the model.
                // Tried in 3.6.0: with the recognized words beside the
                // question, the smallest model answered "What do you see?"
                // about a logo with nothing but those words - no frog, no QR
                // codes - and stylized lettering came back misread from
                // the recognizer (an artist's name as a made-up word) and
                // was repeated as written. Left to read the picture itself, it described
                // all of it and spelled the lettering right more often.

                // One transparent retry when Apple Intelligence's transcript
                // outgrows its window: rebuild the session from trimmed
                // history and ask again, instead of blaming the length of
                // the conversation and making the user tap Try Again (which
                // did exactly this).
                var attempts = 0
                while true {
                    attempts += 1
                    if let appAnswer {
                        finalText = appAnswer.text
                        if generationToken == token { streamingText = appAnswer.text }
                        // The model never saw this exchange; the next turn
                        // rebuilds its session from the saved chat.
                        resetSession(appAnswer.sessionReset, engine: appState.engine)
                        answeredBy = appAnswer.kind
                        sources.append(contentsOf: appAnswer.sources)
                        // Looked up in the chat's documents: which
                        // document, and the lines of it the answer rests
                        // on, each found in the document's own text (see
                        // `DocumentCitations`).
                        if appAnswer.kind.restsOnDocument {
                            sources.append(contentsOf: await DocumentCitations.sources(
                                retrieved: nil, answer: appAnswer.text, answeredByApp: true,
                                documentIds: searchableIds.filter { !projectOnlyIds.contains($0) }))
                        }
                        if let fact = appAnswer.savedFact, generationToken == token {
                            memoryNotice = L10n.text("Saved to memory: \(fact)")
                        }
                        break
                    }
                    let appLanguage = request.spokenLanguage ?? appState.settings.appLanguage
                    let tier = PromptBuilder.Tier.tier(for: routedModel)
                    // New code after code in the chat, on the smallest
                    // models: written without the earlier messages, which
                    // it otherwise copied (see `TurnContext.asksForNewCode`).
                    // The next turn rebuilds the session from the whole chat.
                    let freshForCode = routedModel.prefersCompactPrompt && request.image == nil
                        && TurnContext.asksForNewCode(
                            request.prompt,
                            earlierAnswers: historyForModel.filter { $0.role == MessageRole.assistant.rawValue }.map(\.content)
                        )

                    // A long chat: the turns that no longer fit the window
                    // are summarised by the model, once, instead of being
                    // dropped without a word (see `ChatContextStore`). The
                    // summary goes into the system prompt and the history
                    // starts after the turns it stands for.
                    let spoken = spokenBeforeQuestion()
                    var context = ChatContextStore.State(
                        summary: nil, coveredCount: 0, verbatimFrom: 0, didSummarize: false, isPending: false)
                    if let conversationId, !freshForCode {
                        let engine = appState.engine
                        context = await ChatContextStore.shared.prepare(
                            conversationId: conversationId, turns: Self.turns(of: spoken), windowTokens: windowTokens,
                            language: appLanguage, tier: tier,
                            // What the routed backend keeps word for word:
                            // Apple Intelligence much less than half its
                            // window (`historyTokens(for:)`).
                            historyTokens: self.historyTokens(for: routedModel), persist: !isIncognito
                        ) { prompt in
                            let answer = await engine.complete(
                                model: routedModel, prompt: prompt, instructions: AssistantPrompt.summarizer, maxTokens: 400)
                            return answer.map(PromptBuilder.summaryParagraph(fromModelAnswer:))
                        }
                        try Task.checkCancellation()
                        if generationToken == token { showSummaryMarker(covered: context.coveredCount) }
                    }

                    // Exchanges from earlier chats that fit the question.
                    let recalled = request.image == nil
                        ? await recalledExchanges(for: request.prompt, excluding: conversationId, folderId: folder?.id, tier: tier)
                        : []
                    try Task.checkCancellation()

                    // What the model reads besides the conversation: the
                    // system prompt of its session and the note for this
                    // message (see `PromptBuilder`), put together where the
                    // project's preview puts them together too (`LiveTurn`).
                    let fileOpenings = await LiveTurn.fileOpenings(of: folder?.id)
                    try Task.checkCancellation()
                    let turn = LiveTurn.make(
                        question: request.prompt, appLanguage: appLanguage, model: routedModel, windowTokens: windowTokens,
                        folder: folder, summary: context.summary, said: context.said, recalled: recalled,
                        onlineLookup: OnlineLookup.isEnabled(in: switches), fileOpenings: fileOpenings)
                    let input = turn.input
                    let built = turn.built

                    // Build the session once per conversation; reuse it
                    // between turns, and start a new one when what it was
                    // told has changed (a fact saved, the project's
                    // instructions edited, older turns summarised).
                    // History must end after an assistant turn: trailing
                    // user turns are pending questions (including the one
                    // being asked now) and are delivered via
                    // streamResponse instead.
                    let key = built.signature + "|" + routedModel.id + "|" + String(context.verbatimFrom)
                    // A note or a document the session was sent with an
                    // earlier message and that has since been deleted is
                    // still in the session, though no longer in what the
                    // key is made of (see `SessionMaterial`).
                    let holdsDeleted = sessionMaterial.isStale(visibleFacts: input.facts, searchableDocuments: searchableIds)
                    if freshForCode {
                        appState.engine.resetSessions()
                        try await startSession(for: routedModel, history: [], instructions: built.system, engine: appState.engine)
                        sessionKey = nil
                        sessionMaterial = SessionMaterial()
                    } else if !appState.engine.hasSession(for: routedModel) || sessionKey != key || holdsDeleted || leftDocuments {
                        // `leftDocuments`: the last message went to the
                        // model with the chat's document in front of it
                        // and the line "if the answer is not in it, say
                        // that the document does not say", and this one
                        // is about something else. With that turn still
                        // in the session the 2B model answered "What is
                        // the capital of Portugal?" with "I do not
                        // know." The saved chat has the question without
                        // the document; the session starts again from it.
                        let history = spoken.dropFirst(context.verbatimFrom).map { ($0.role.rawValue, $0.modelFacingContent) }
                        try await startSession(
                            for: routedModel, history: Array(history), instructions: built.system, engine: appState.engine)
                        sessionKey = key
                        // Built from the saved chat, which holds the
                        // questions without their notes and passages.
                        sessionMaterial = SessionMaterial()
                    }

                    // Questions about people, on the smallest models: who
                    // the message is about and whether the model knows them,
                    // asked on the side first; some answers the app gives
                    // itself (see `PeopleGuard`). Not where that answer
                    // would be wrong: a chat with a document, a pasted
                    // text, a name the chat knows (`PeopleGuard.applies`).
                    var people = PeopleGuard.Outcome()
                    var peopleAnswer: AppAnswer?
                    if routedModel.prefersCompactPrompt {
                        let stateKey = conversationId ?? Self.unsavedChatKey
                        var state = peopleStates[stateKey] ?? PeopleState()
                        if grounded == nil, AnswerPipeline.peopleGuardApplies(
                            for: answerContext,
                            chatHasDocument: !attachedHere.isEmpty || !projectDocumentIds.isEmpty,
                            rememberedFacts: input.facts.map(\.text),
                            projectInstructions: input.project?.instructions ?? "",
                            state: state
                        ) {
                            let mlx = appState.engine.mlx
                            let result = await AnswerPipeline.people(
                                for: answerContext,
                                appLanguage: appLanguage,
                                fallbackLanguage: AppLanguage(rawValue: L10n.deviceLanguageCode ?? "en") ?? .english,
                                rememberedFacts: input.facts.map(\.text),
                                state: &state,
                                probe: { prompt, maxTokens in await mlx.probe(prompt, maxTokens: maxTokens) }
                            )
                            people = result.outcome
                            peopleAnswer = result.answer
                        } else {
                            // Not about someone unknown, so "er" in the
                            // next message is not either.
                            state.lastTurnAboutUnknown = false
                            state.lastTurnAboutUser = false
                        }
                        peopleStates[stateKey] = state
                        try Task.checkCancellation()
                    } else if grounded == nil {
                        // The larger models are not asked about people,
                        // but about a name the user listed or spoke of,
                        // or one of parts joined by hyphens, they are:
                        // "Erzähl mir was über Igel-the-Lotti-Rocker"
                        // (see `UnknownSubject`). Only a model on this
                        // device can be asked on the side.
                        let engine = appState.engine
                        if let result = await AnswerPipeline.unknownName(
                            for: answerContext,
                            chatHasDocument: !attachedHere.isEmpty || !projectDocumentIds.isEmpty,
                            rememberedFacts: input.facts.map(\.text),
                            projectInstructions: input.project?.instructions ?? "",
                            appLanguage: appLanguage,
                            fallbackLanguage: AppLanguage(rawValue: L10n.deviceLanguageCode ?? "en") ?? .english,
                            probe: { prompt, maxTokens in
                                switch routedModel.backend {
                                case .mlx: return await engine.mlx.probe(prompt, maxTokens: maxTokens)
                                case .appleIntelligence:
                                    return await engine.appleIntelligence.complete(prompt, instructions: "You are a careful assistant.")
                                default: return nil
                                }
                            }
                        ) {
                            people = result.outcome
                            peopleAnswer = result.answer
                        }
                        try Task.checkCancellation()
                    }

                    // "Who or what is X?" about something the model does
                    // not know, with the online lookup switched on: the
                    // app looks it up instead of saying it does not know.
                    // The smallest models were asked above; the others are
                    // asked here, the same side question.
                    // An answer that stands only if a lookup finds
                    // nothing (`PeopleGuard.Outcome.unlessLookedUp`) needs
                    // the lookup to have been made.
                    var lookupWasMade = false
                    if lookupIsOn, grounded == nil, lookupNotice == nil, passages == nil {
                        var unknown = people.personKnown == false && peopleAnswer != nil
                        // Apple Intelligence is asked too: it was left
                        // out at first, and with it selected a lookup
                        // only ever happened with the globe.
                        if !unknown, !routedModel.prefersCompactPrompt,
                           TurnContext.asksWhoSomeoneIs(request.prompt),
                           let subject = OnlineLookup.searchWords(for: request.prompt) {
                            unknown = await modelKnows(subject, model: routedModel) == false
                            try Task.checkCancellation()
                        }
                        if unknown {
                            lookupWasMade = true
                            do {
                                let article = try await OnlineLookup.article(
                                    for: request.prompt, language: answerLanguage, defaults: switches, transport: lookupTransport)
                                let source = article.source(language: answerLanguage)
                                grounded = source
                                body = OnlineLookup.groundedPrompt(
                                    question: request.prompt, source: source,
                                    text: String(article.extract.prefix(max(600, windowTokens / 3) * 3)), language: answerLanguage)
                                people = PeopleGuard.Outcome()
                                peopleAnswer = nil
                                // Looked up, so no longer someone the
                                // chat does not know: "Ist er
                                // Schauspieler?" next goes to the model,
                                // which has the answer from the
                                // article in the chat.
                                let stateKey = conversationId ?? Self.unsavedChatKey
                                if var state = peopleStates[stateKey] {
                                    state.lastTurnAboutUnknown = false
                                    state.unknownNames.removeAll { request.prompt.localizedCaseInsensitiveContains($0) }
                                    peopleStates[stateKey] = state
                                }
                            } catch let failure as OnlineLookup.Failure {
                                // Not found or not reachable: the honest
                                // "I don't know" stands, with one sentence
                                // about the lookup.
                                if people.unlessLookedUp, failure != .notFound {
                                    // One doubt about a hyphenated name
                                    // and no lookup to settle it: the
                                    // model answers, as with lookup off.
                                    people = PeopleGuard.Outcome()
                                    peopleAnswer = nil
                                } else if failure != .nothingToLookUp {
                                    let sentence = OnlineLookup.message(for: failure, language: answerLanguage)
                                    if let fixed = peopleAnswer {
                                        peopleAnswer = AppAnswer(fixed.text + " " + sentence, kind: .people, sessionReset: fixed.sessionReset)
                                    } else {
                                        lookupNotice = sentence
                                    }
                                }
                            }
                            try Task.checkCancellation()
                        }
                    }
                    if people.unlessLookedUp, !lookupWasMade {
                        people = PeopleGuard.Outcome()
                        peopleAnswer = nil
                    }
                    if let peopleAnswer {
                        finalText = peopleAnswer.text
                        if generationToken == token { streamingText = peopleAnswer.text }
                        // The model never saw this exchange; the next turn
                        // rebuilds its session from the saved chat, which has it.
                        resetSession(peopleAnswer.sessionReset, engine: appState.engine)
                        answeredBy = peopleAnswer.kind
                        break
                    }
                    if grounded != nil {
                        // The text to answer from is in the prompt: no
                        // reminder that the person may be unknown.
                        people = PeopleGuard.Outcome(noNamedPerson: true)
                    }

                    // A page or text about someone the model said it does
                    // not know: what it writes about who they are is checked
                    // against what the user said (see `InventedFacts`).
                    let pageAbout = people.personKnown == false && TurnContext.asksForCode(request.prompt)
                        ? TurnContext.nameCandidate(in: request.prompt) : nil
                    let userWords = (messages.filter { $0.role == .user }.map(\.content) + [request.prompt])
                        .joined(separator: "\n")
                    let replyLanguage = TurnContext.replyLanguage(for: request.prompt, appLanguage: appLanguage)
                        ?? TurnContext.uiLanguage(appLanguage)
                    // What the answer is checked for once the model has
                    // written it (see `AnswerPostProcessor`).
                    let checks = AnswerPostProcessor.Context(
                        question: request.prompt,
                        hasImage: request.image != nil,
                        language: replyLanguage,
                        unknownPersonName: pageAbout,
                        userText: userWords,
                        documentSource: documentSource,
                        knownNames: NameHints.savedVocabulary(),
                        smallModel: routedModel.prefersCompactPrompt
                    )
                    // What decides which scripts an answer may use: the
                    // question, and what the project and the persona say.
                    // A project that says "always answer in Japanese" must
                    // not have its characters filtered out of a German
                    // question's answer.
                    let scriptPrompt = [body, input.project?.instructions ?? "", input.persona].joined(separator: "\n")

                    // What this prompt puts into the session besides
                    // the question: facts picked for it and passages of
                    // documents. Noted before the answer, so that a turn
                    // the user stops counts too (see `SessionMaterial`).
                    // A page looked up online is in `body` instead of the
                    // passages, and that session is dropped after the turn.
                    let sentPassages = grounded == nil ? passages : nil
                    if !freshForCode {
                        let noteFacts = Set(built.noteFactIds)
                        sessionMaterial.noteSent(
                            facts: input.facts.filter { noteFacts.contains($0.id) },
                            documents: sentPassages == nil
                                ? [] : await DocumentCitations.ids(of: searchableIds, namedIn: sentPassages))
                    }

                    // The answer language and, for a question about it,
                    // the date and time - taken now, after any download or
                    // load: a question asked at 10:41 and answered after a
                    // 30-minute download must still get the time right.
                    let stream = appState.engine.respondStream(
                        model: routedModel,
                        prompt: turnPrompt(
                            body,
                            request: request,
                            turn: turn,
                            people: people,
                            pictureInChat: pictureInChat != nil,
                            toolFact: toolFact
                        ),
                        image: request.image,
                        // No Chinese characters in the middle of a German
                        // weather answer (see `ScriptGuard`).
                        blocksCJK: ScriptGuard.blocksCJK(
                            replyLanguage: TurnContext.replyLanguage(for: request.prompt, appLanguage: appLanguage),
                            prompt: scriptPrompt,
                            hasImage: request.image != nil
                        ),
                        // Nor a Russian word half in Cyrillic in a German
                        // summary ("Standard-Fорма-Design").
                        blocksCyrillic: ScriptGuard.blocksCyrillic(
                            replyLanguage: TurnContext.replyLanguage(for: request.prompt, appLanguage: appLanguage),
                            prompt: scriptPrompt,
                            hasImage: request.image != nil
                        )
                    )

                    do {
                        // Every snapshot is kept, but the bubble is redrawn at
                        // most every 80 ms: each redraw re-parses the Markdown
                        // of the growing paragraph, and at 30+ tokens a second
                        // that work, not the model, was what made scrolling and
                        // typing stutter on older phones.
                        let clock = ContinuousClock()
                        var lastShown: ContinuousClock.Instant?
                        var firstSnapshot: ContinuousClock.Instant?
                        var firstWordAt: ContinuousClock.Instant?
                        var modelText = ""
                        var checkedLength = 0
                        for try await snapshot in stream {
                            if Task.isCancelled { break }
                            // An answer repeating itself word for word is
                            // stopped, checked every few dozen characters;
                            // the openers nobody asked for and a made-up
                            // life story never reach the bubble.
                            let shown = AnswerPostProcessor.process(
                                snapshot, context: checks,
                                stage: .streaming(checkRepetition: AnswerPostProcessor.repetitionCheckIsDue(
                                    for: snapshot, checkedLength: &checkedLength
                                ))
                            )
                            if shown.stoppedLooping { stoppedLooping = true }
                            modelText = shown.modelText
                            finalText = shown.text
                            let now = clock.now
                            if firstSnapshot == nil { firstSnapshot = now }
                            if firstWordAt == nil, !snapshot.isEmpty { firstWordAt = waitClock.now }
                            if stoppedLooping || lastShown.map({ now - $0 >= .milliseconds(80) }) ?? true,
                               generationToken == token {
                                streamingText = finalText
                                lastShown = now
                            }
                            // Leaving the loop ends the stream, which stops
                            // the generation.
                            if stoppedLooping { break }
                        }
                        // The stream has ended: names, the length limit,
                        // code, dates and places are checked on the whole
                        // answer, and the notes that go under it are added.
                        let finished = AnswerPostProcessor.process(
                            modelText, context: checks,
                            stage: .finished(
                                stoppedLooping: stoppedLooping,
                                endedAtLimit: !Task.isCancelled && routedModel.backend == .mlx
                                    && appState.engine.mlx.lastAnswerReachedLimit
                            )
                        )
                        finalText = finished.text
                        if finished.reachedLimit { reachedLimit = true }
                        if !finalText.isEmpty {
                            // Where the answer's facts come from, said under
                            // it (Wikipedia's text is quoted under its
                            // licence), or why the lookup gave nothing.
                            if let grounded {
                                finalText += "\n\n" + grounded.line(language: answerLanguage)
                            } else if let lookupNotice {
                                finalText += "\n\n*(" + lookupNotice + ")*"
                            }
                        }
                        // The page's text was in this turn's prompt and
                        // must not stay in the session's history.
                        if freshForCode || grounded != nil {
                            appState.engine.resetSessions()
                            sessionKey = nil
                        }

                        // What the answer rests on and how it was made,
                        // kept with it (see the finalizer below).
                        modelName = routedModel.name
                        let relevant = Set(built.relevantFactIds)
                        if !relevant.isEmpty {
                            // Not from a private chat: "last used" is
                            // written to the memory file, and would say
                            // when which fact was asked about.
                            if !isIncognito { MemoryStore.shared.markUsed(built.relevantFactIds) }
                            let byId = Dictionary(input.facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                            sources.append(contentsOf: built.relevantFactIds.compactMap { byId[$0] }.map {
                                SourceReference(kind: .memory, title: $0.text)
                            })
                        }
                        if built.hasProjectInstructions, let folder {
                            sources.append(SourceReference(kind: .project, title: folder.name))
                        }
                        // The earlier chats an exchange in the prompt
                        // came from ("Use earlier chats"): an answer that
                        // rests on one says so, like any other source.
                        sources.append(contentsOf: Self.recallSources(
                            for: built.recalledConversationIds, among: recalled))
                        if let grounded {
                            sources.append(SourceReference(kind: .web, title: grounded.title, quote: grounded.quote, url: grounded.url))
                        }
                        // The documents the passages in the prompt came
                        // from, each passage with its place in the
                        // document, and what the answer quotes of them
                        // (kept only when the words are in the document).
                        if let sentPassages, !finalText.isEmpty {
                            sources.append(contentsOf: await DocumentCitations.sources(
                                retrieved: sentPassages, answer: finished.text, answeredByApp: false,
                                documentIds: searchableIds))
                        } else if grounded == nil, request.transientContext != nil, let id = request.documentId {
                            // "Summarise this" with no passage picked: the
                            // model read the document's opening.
                            let name = await DocumentIndex.shared.documentName(for: id) ?? ""
                            sources.append(SourceReference(kind: .document, title: name, documentId: id))
                        }
                        stats = Self.generationStats(
                            engine: routedModel.backend == .mlx ? appState.engine.mlx.lastGenerationStats : nil,
                            characters: modelText.count, elapsed: firstSnapshot.map { clock.now - $0 },
                            // Not after a download: half an hour of
                            // fetching a model is not how long the model
                            // takes to start answering.
                            firstWordAfter: wasDownloading ? nil : firstWordAt.map { $0 - askedAt })
                        // Final flush, so the last tokens are never skipped.
                        if generationToken == token, !finalText.isEmpty {
                            streamingText = finalText
                        }
                        break
                    } catch AppleIntelligenceError.contextExceeded where attempts == 1 && finalText.isEmpty {
                        appState.engine.resetSessions()
                        sessionKey = nil
                        continue
                    }
                }
                // The stream ends quietly on cancellation (it never throws
                // CancellationError), so the catch below would not know.
                // Without this the session kept the truncated answer and
                // the next one continued it, and Stop before the first
                // token showed a false "No answer was produced".
                if Task.isCancelled { wasCancelled = true }
            } catch is CancellationError {
                // Stop during generation is self-explanatory: the partial
                // answer is on screen. Stop during a multi-gigabyte DOWNLOAD
                // leaves nothing at all - no answer, no error, no chip - so
                // say what happened and offer a way back (or, when the
                // download is in fact still running, that it will be answered;
                // see `explainStoppedDownload`).
                if wasDownloading && finalText.isEmpty {
                    cancelledDownload = true
                }
                // The session was cut off mid-answer. Its cache now ends in
                // an unterminated assistant turn, and the next question
                // would be appended straight after it - the model then
                // tends to continue the answer it was stopped from giving.
                // Rebuild from the saved history instead.
                wasCancelled = true
            } catch {
                if !Task.isCancelled {
                    failure = error.localizedDescription
                }
            }

            // A vision model borrowed for one image question is released as
            // soon as the answer is done, rather than staying resident.
            appState.engine.releaseBorrowedVisionModel(routedModel)

            // Finalize on the main actor.
            let cleaned = finalText.trimmingCharacters(in: .whitespacesAndNewlines)

            // Still exists? Deleting the open chat (or Clear All) while it
            // answers removes the model from the store; writing into it
            // afterwards traps, and even reading `conv.id` is unsafe.
            // Found by its id, as it is in the store now: "Keep this
            // chat", tapped while the answer was being written, has moved
            // a private chat to the store on disk as new objects, and the
            // ones this run started with are gone with the old store's.
            let stored = conversationId.flatMap { id in
                appState.conversationManager.conversations.first { $0.id == id }
            }
            let conversationAlive = stored != nil
            let onScreen = conversationId != nil && currentConversationId == conversationId

            if !cleaned.isEmpty, let conv = stored {
                let assistantMessage: Message
                if let replaced, let target = conv.messages.first(where: { $0.id == replaced.id }) {
                    // Regenerate: the answer it replaces stays as an
                    // earlier version of the same message, and the new
                    // text is the one shown.
                    appState.conversationManager.addVariant(
                        to: target, text: cleaned, modelName: modelName,
                        answeredBy: answeredBy?.rawValue, sources: sources, stats: stats
                    )
                    assistantMessage = target
                } else {
                    assistantMessage = appState.conversationManager.addMessage(
                        to: conv,
                        role: .assistant,
                        content: cleaned,
                        modelName: modelName,
                        answeredBy: answeredBy?.rawValue,
                        sources: sources,
                        stats: stats
                    )
                }
                noteAnswerSource(answeredBy, for: assistantMessage.id)
                if !wasCancelled, !stoppedLooping, !reachedLimit {
                    ReviewPrompter.noteCompletedAnswer()
                }
                // Only show the bubble if this conversation is still the one
                // on screen — the user may have switched chats mid-answer.
                if onScreen {
                    if !messages.contains(where: { $0.id == assistantMessage.id }) {
                        messages.append(assistantMessage)
                    }

                    if appState.settings.hapticFeedbackEnabled {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    // Kept alongside the focus move: it is what a user whose
                    // focus is elsewhere (a sheet, another app) hears.
                    Self.announce(L10n.text("Answer complete"))
                    markAnswerCompleted(assistantMessage.id, finishedNormally: !wasCancelled)
                }
            } else if conversationAlive {
                // Nothing replaced it: the previous answer is still saved, so
                // put it back where it was.
                restore(replaced, in: conversationId)
            }

            // A newer run owns the engine session and the composer now; it
            // already started from a fresh session. Nor is an outcome
            // banner this run's to show: switching chats dropped its
            // `lastRequest`, so its Try Again would do nothing.
            let isCurrentRun = generationToken == token
            let showsOutcome = onScreen && isCurrentRun
            // Stopped mid-answer - by the user, because it was looping, or at
            // the length limit: the session's cache ends in an unfinished
            // answer, so the next turn rebuilds it from the saved chat.
            if (wasCancelled || stoppedLooping || reachedLimit), isCurrentRun {
                appState.engine.resetSessions()
                sessionKey = nil
            }

            if let failure, showsOutcome {
                errorBanner = ErrorBanner(message: failure, canRetry: true)
                Self.announce(failure)
                // The session may be mid-turn; rebuild next time.
                appState.engine.resetSessions()
            } else if cancelledDownload, showsOutcome {
                explainStoppedDownload(of: routedModel, conversationId: conversationId)
            } else if cleaned.isEmpty, !wasCancelled, showsOutcome {
                // The stream ended cleanly with nothing in it. Without this
                // the question simply sat there unanswered, with no bubble
                // and no error, which reads as the app having ignored it.
                errorBanner = ErrorBanner(
                    message: L10n.text("No answer was produced. Tap Try Again, or rephrase the question."),
                    canRetry: true
                )
                Self.announce(L10n.text("No answer was produced. Tap Try Again, or rephrase the question."))
                appState.engine.resetSessions()
            }

            if isCurrentRun {
                streamingText = nil
                isGenerating = false
                generationTask = nil
                generationToken = nil
            }
        }
        generationTask = task
        await task.value
    }

    /// How an answer was generated: what the engine counted (tokens), or
    /// for an engine that does not report (Apple Intelligence) the
    /// characters shown and the time from the first to the last of them.
    ///
    /// - Parameter firstWordAfter: how long the user waited from Send to
    ///   the answer's first word; kept with either kind of measurement.
    static func generationStats(
        engine: GenerationStats?, characters: Int, elapsed: Duration?, firstWordAfter: Duration? = nil
    ) -> GenerationStats? {
        let wait = firstWordAfter.map(seconds(of:)).flatMap { $0 > 0 ? $0 : nil }
        if var engine {
            if engine.secondsToFirstWord == nil { engine.secondsToFirstWord = wait }
            return engine
        }
        guard let elapsed, characters > 0 else { return nil }
        let seconds = seconds(of: elapsed)
        guard seconds > 0 else { return nil }
        return GenerationStats(
            duration: seconds, rate: Double(characters) / seconds, unit: .characters, count: characters,
            secondsToFirstWord: wait)
    }

    private static func seconds(of duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    /// An answer being regenerated: hidden while the new one is produced,
    /// and kept as an earlier version of the message once that one is
    /// saved. The id is kept separately so it can be compared without
    /// touching the model object.
    private struct ReplacedAnswer {
        let id: UUID
        let message: Message
        let index: Int
    }

    /// Puts a regenerate target back on screen where it was, provided its
    /// chat is still the one showing and it isn't already there (a reload
    /// from the store while it was hidden brings it back by itself).
    private func restore(_ replaced: ReplacedAnswer?, in conversationId: UUID?) {
        guard let replaced, conversationId != nil, currentConversationId == conversationId,
              !messages.contains(where: { $0.id == replaced.id }) else { return }
        // As it is in the store now (see the finalizer of `perform`).
        let stored = appState?.conversationManager.conversations.first { $0.id == conversationId }
        guard let message = stored?.messages.first(where: { $0.id == replaced.id }) else { return }
        messages.insert(message, at: min(replaced.index, messages.count))
    }

    private func handleRouteError(_ error: ChatEngine.RouteError) {
        switch error {
        case .needsDownloadConsent(let model):
            consentRequest = ConsentRequest(
                model: model,
                reason: L10n.text("To chat privately on this device, \(model.name) (\(model.size)) needs to be downloaded once. After that, everything works offline.")
            )
        case .visionNeedsDownloadedModel(let model):
            consentRequest = ConsentRequest(
                model: model,
                reason: L10n.text("Analyzing images needs the \(model.name) vision model (\(model.size)). It downloads once and then works offline.")
            )
        case .nothingAvailable(let reason):
            errorBanner = ErrorBanner(message: reason, canRetry: false)
        }
    }

    // MARK: - The app's own answers

    /// The chat's latest picture, when it is newer than its latest
    /// document: what "Was steht da?" and "Woher stammt diese
    /// Information?" are about (see `PictureAnswers`).
    private func pictureInReach(of request: PendingRequest) -> UIImage? {
        if let image = request.image { return image }
        let earlier = Array(messages.dropLast(request.persistUserMessage ? 1 : 0))
        let lastPicture = earlier.lastIndex { $0.role == .user && $0.attachmentType == .image }
        let lastDocument = earlier.lastIndex { $0.role == .user && $0.attachmentType == .document }
        guard request.documentId == nil, let index = lastPicture, index > (lastDocument ?? -1),
              earlier.count - index <= 8, let id = earlier[index].attachmentId else { return nil }
        return getImage(for: id)
    }

    /// This turn as the app's own answers see it (see `AnswerContext`):
    /// a value copied from the chat now, so that nothing the pipeline does
    /// later touches a message or a setting again.
    ///
    /// - Parameters:
    ///   - appLanguage: the app's language, from Settings.
    ///   - ownDocumentIds: the documents attached to this chat, without
    ///     the Knowledge Library's.
    ///   - documentFullText: those documents whole, when they were read
    ///     for this turn.
    ///   - pictureInChat: the picture in reach of the question, if any.
    private func makeAnswerContext(
        for request: PendingRequest,
        model: AIModel,
        appLanguage: AppLanguage,
        ownDocumentIds: [UUID],
        documentFullText: String?,
        pictureInChat: UIImage?,
        memory: AnswerContext.Memory? = nil
    ) -> AnswerContext {
        let spoken = request.spokenLanguage ?? appLanguage
        // The picture's text is read in the app's language, whichever
        // language the question was spoken in.
        let recognitionLanguages = TextRecognizer.languages(for: appLanguage)
        // "Sag mir, was da als reiner Text steht": the document sent with
        // this message, else the chat's latest.
        var plainTextDocument: (@Sendable () async -> AnswerContext.NamedDocument?)?
        if let id = request.documentId ?? ownDocumentIds.last {
            plainTextDocument = {
                guard let text = await DocumentIndex.shared.fullText(for: id) else { return nil }
                let name = await DocumentIndex.shared.documentName(for: id) ?? ""
                return AnswerContext.NamedDocument(name: name, text: text)
            }
        }
        var latestPictureText: (@Sendable () async -> String)?
        if let picture = pictureInChat {
            latestPictureText = { await TextRecognizer.text(in: picture, languages: recognitionLanguages) }
        }
        return AnswerContext(
            prompt: request.prompt,
            replyLanguage: TurnContext.replyLanguage(for: request.prompt, appLanguage: spoken)
                ?? TurnContext.uiLanguage(spoken),
            hasImage: request.image != nil,
            documentId: request.documentId,
            messages: messages.map {
                AnswerContext.Turn(role: $0.role, content: $0.content, attachmentType: $0.attachmentType,
                                   answeredBy: $0.answeredBy)
            },
            questionIsSaved: request.persistUserMessage,
            documentFullText: documentFullText,
            plainTextDocument: plainTextDocument,
            latestPictureText: latestPictureText,
            assistant: AppFacts.Assistant(
                appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                modelName: model.name,
                modelMaker: AppFacts.maker(huggingFaceId: model.huggingFaceId,
                                           appleIntelligence: model.backend == .appleIntelligence),
                seesPictures: model.supportsVision,
                huggingFaceId: model.huggingFaceId,
                appleIntelligence: model.backend == .appleIntelligence,
                smallModel: model.prefersCompactPrompt,
                // Read now: the switches can change between two messages.
                settings: AppTruth.Settings.current(in: switches),
                onAnotherDevice: model.backend == .deviceLink,
                installed: model.backend != .mlx || model.isDownloaded
            ),
            personaActive: !PersonaStore.shared.activeInstructions.isEmpty,
            knownNames: NameHints.savedVocabulary(),
            memory: memory
        )
    }

    /// Whether `model` knows who or what `subject` is: the side question
    /// asked before an online lookup nobody asked for with the globe
    /// ("Who is Jonas von Halden?" with Online lookup on). Nil when the
    /// model could not be asked or gave neither yes nor no; the app then
    /// looks nothing up.
    ///
    /// On a session of its own on either backend, so the chat's session
    /// and its transcript are untouched.
    func modelKnows(_ subject: String, model: AIModel) async -> Bool? {
        if let knowsSubject { return await knowsSubject(subject) }
        guard let engine = appState?.engine else { return nil }
        let question = TurnContext.identityProbe(for: subject)
        if model.backend == .appleIntelligence {
            return await engine.appleIntelligence.complete(question, instructions: "You are a careful assistant.")
                .flatMap(TurnContext.yesOrNo)
        }
        #if targetEnvironment(simulator)
        // No downloaded model runs here; the echo engine knows nobody
        // and is not asked.
        return nil
        #else
        return await engine.mlx.probe(question, maxTokens: 4).flatMap(TurnContext.yesOrNo)
        #endif
    }

    /// Does to the model's session what an answer by the app asks for.
    private func resetSession(_ reset: AppAnswer.SessionReset, engine: ChatEngine) {
        switch reset {
        case .none: break
        case .allSessions: engine.resetSessions()
        case .localModelSession: engine.mlx.dropSession()
        }
    }

    // MARK: - The session and the prompt

    /// Builds the model's session for this chat from `history`: the one
    /// place the send path starts a session.
    ///
    /// - Parameter instructions: the session's system prompt
    ///   (`PromptBuilder.Output.system`): who the assistant is, the
    ///   language, the persona, the chat's project, the user's facts and
    ///   the summary of older turns.
    func startSession(
        for model: AIModel,
        history: [(role: String, content: String)],
        instructions: String,
        engine: ChatEngine
    ) async throws {
        try await engine.startConversation(model: model, history: history, instructions: instructions)
    }

    /// The prompt the model receives for this turn: the question, with any
    /// document passages around it, and in front of it the app's two
    /// notes (see `TurnPrompt.assemble`): `TurnContext`'s (the answer
    /// language, the date when asked, what is known about the person the
    /// message is about, a tool's result) and `PromptBuilder`'s (the
    /// project's instructions once more, facts and earlier exchanges that
    /// fit the question). Put together by `LiveTurn.prompt`, as in the
    /// project's preview.
    func turnPrompt(
        _ body: String,
        request: PendingRequest,
        turn: LiveTurn,
        people: PeopleGuard.Outcome,
        pictureInChat: Bool,
        toolFact: String? = nil
    ) -> String {
        turn.prompt(
            body: body,
            people: people,
            hasImage: request.image != nil,
            pictureFollowUp: request.image == nil && pictureInChat,
            toolFact: toolFact
        )
    }
}
