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

        // "Remember that ..." saves to private memory before answering, and
        // always tells the user what was saved.
        captureMemoryIfRequested(text)

        // Clear composer state, and the saved draft with it.
        inputText = ""
        UserDefaults.standard.removeObject(forKey: Self.draftKey(for: currentConversationId))
        pendingImage = nil
        pendingImageId = nil
        pendingDocumentName = nil
        pendingDocumentContent = nil
        pendingDocumentId = nil
        errorBanner = nil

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

        let request = PendingRequest(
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

        await perform(request)
    }

    /// Saves an explicit "remember that ..." request into private memory.
    /// Returns true when something was saved, so the UI can confirm it.
    @discardableResult
    private func captureMemoryIfRequested(_ message: String) -> Bool {
        guard let fact = MemoryStore.requestedFact(in: message) else { return false }
        guard MemoryStore.shared.isEnabled else {
            // "Remember that..." with memory off used to do nothing at all,
            // while the model cheerfully answered that it would remember.
            memoryNotice = L10n.text("Memory is off, so this wasn't saved. Turn it on in Settings.")
            return false
        }
        MemoryStore.shared.add(fact)
        // The system prompt changed, so the live session must be rebuilt.
        appState?.engine.resetSessions()
        // Never store something about the user silently: say what was saved
        // and where to remove it.
        memoryNotice = L10n.text("Saved to memory: \(fact)")
        return true
    }

    /// Voice mode entry point: sends spoken text as a normal chat turn.
    func sendVoicePrompt(_ text: String, spokenLanguage: AppLanguage? = nil) async {
        guard !isGenerating else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorBanner = nil
        captureMemoryIfRequested(trimmed)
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
            routedModel = try appState.engine.route(hasImage: request.image != nil)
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

            do {
                // The document brain: pull the passages relevant to THIS
                // question out of the attached documents. Runs inside the
                // cancellable task, and off the main actor, so Stop works and
                // the UI stays responsive while it searches. Used for this
                // generation only - never written into history, which would
                // crowd out the conversation itself.
                var generationPrompt = request.prompt
                // The documents' text, when the answer is about them: its
                // dates are checked against it afterwards (`DocumentFacts`).
                var documentSource: String?
                // The same documents whole, once each: what the app looks
                // up itself (see `DocumentAnswers`).
                var documentFullText: String?
                let libraryIds = KnowledgeLibrary.shared.activeDocumentIds
                // Read once, before the first suspension: the chat can be
                // deleted while its documents are searched, and a deleted
                // SwiftData object must not be read again.
                let attachedDocumentIds = conversation?.attachedDocumentIds ?? []
                let searchableIds = Array(Set(attachedDocumentIds + libraryIds))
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
                if request.image == nil, !searchableIds.isEmpty {
                    // Budgeted against the window the ROUTED backend has, in
                    // weighted characters (~3 per token). Apple Intelligence
                    // works in 4096 tokens for instructions, transcript and
                    // answer together; sizing passages to the Settings
                    // context window (8K-32K) blew that every second turn.
                    let windowTokens = routedModel.backend == .appleIntelligence
                        ? AppleIntelligenceService.contextWindowTokens
                        : MLXService.effectiveContextWindow(for: routedModel, requested: appState.settings.contextWindow)
                    let budgetTokens = max(300, windowTokens / 4)
                    let budget = min(budgetTokens * 3, 12000)
                    // Documents attached to this chat, not the library in
                    // the background of every chat: whole, for what the app
                    // looks up itself, even when a question has no words
                    // to search for ("Von wann bis wann?").
                    let attachedHere = searchableIds.filter { !libraryIds.contains($0) }
                    var wholeTexts: [String] = []
                    if !attachedHere.isEmpty {
                        for id in searchableIds {
                            if let full = await DocumentIndex.shared.fullText(for: id) { wholeTexts.append(full) }
                        }
                        documentFullText = wholeTexts.joined(separator: "\n\n")
                    }
                    if !aboutLatestPicture, let retrieved = await DocumentIndex.shared.context(
                        for: request.prompt, documentIds: searchableIds,
                        libraryIds: Set(libraryIds), budget: budget
                    ) {
                        // A CV with a section of schooling: asked "War ich in
                        // den U.S.A. und in Kanada?", the smallest model said
                        // "Ja, du hast in den USA und Kanada gearbeitet" in 7
                        // answers of 8 when the U.S.A. were schools; told to
                        // keep each entry in its section, in none.
                        let lead = DocumentFacts.listsSchooling(retrieved)
                            ? "Using the document text above when it is relevant, answer. Keep every entry in the section it is listed under: schooling is not work."
                            : "Using the document text above when it is relevant, answer:"
                        generationPrompt = "\(retrieved)\n\n\(lead)\n\(request.prompt)"
                        if !attachedHere.isEmpty {
                            documentSource = ([retrieved] + wholeTexts).joined(separator: "\n")
                        }
                    } else if let seed = request.transientContext {
                        generationPrompt = "\(seed)\n\n\(request.prompt)"
                    }
                } else if let seed = request.transientContext {
                    generationPrompt = "\(seed)\n\n\(request.prompt)"
                }
                try Task.checkCancellation()

                // What code can answer exactly, the app answers itself,
                // before the model is asked: a document's or a picture's
                // text, where a name came from, what the app is, ages and
                // dates from the chat's documents, places, today's date.
                // One call; the responders and their order are in
                // `AnswerPipeline`.
                let pictureInChat = pictureInReach(of: request)
                let answerContext = makeAnswerContext(
                    for: request, model: routedModel, appLanguage: appState.settings.appLanguage,
                    ownDocumentIds: attachedDocumentIds.filter { !libraryIds.contains($0) },
                    documentFullText: documentFullText, pictureInChat: pictureInChat
                )
                let appAnswer = await AnswerPipeline.answer(for: answerContext)
                // What a tool worked out for the model goes in front of the
                // question. No tool exists yet (see
                // `AnswerPipeline.toolMaterial`), so nothing is added.
                if appAnswer == nil, let material = await AnswerPipeline.toolMaterial(for: answerContext) {
                    generationPrompt = material.text + "\n\n" + generationPrompt
                }
                try Task.checkCancellation()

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
                        break
                    }
                    // Build the session once per conversation; reuse it
                    // between turns. History must end after an assistant
                    // turn: trailing user turns are pending questions
                    // (including the one being asked now) and are delivered
                    // via streamResponse instead.
                    // New code after code in the chat, on the smallest
                    // models: written without the earlier messages, which
                    // it otherwise copied (see `TurnContext.asksForNewCode`).
                    // The next turn rebuilds the session from the whole chat.
                    let freshForCode = routedModel.prefersCompactPrompt && request.image == nil
                        && TurnContext.asksForNewCode(
                            request.prompt,
                            earlierAnswers: historyForModel.filter { $0.role == MessageRole.assistant.rawValue }.map(\.content)
                        )
                    if freshForCode {
                        appState.engine.resetSessions()
                        try await startSession(for: routedModel, history: [], engine: appState.engine)
                    } else if !appState.engine.hasSession(for: routedModel) {
                        var history = historyForModel
                        while history.last?.role == MessageRole.user.rawValue {
                            history.removeLast()
                        }
                        try await startSession(for: routedModel, history: history, engine: appState.engine)
                    }

                    // Questions about people, on the smallest models: who
                    // the message is about and whether the model knows them,
                    // asked on the side first; some answers the app gives
                    // itself (see `PeopleGuard`).
                    let appLanguage = request.spokenLanguage ?? appState.settings.appLanguage
                    var people = PeopleGuard.Outcome()
                    var peopleAnswer: AppAnswer?
                    if routedModel.prefersCompactPrompt {
                        let key = conversationId ?? Self.unsavedChatKey
                        var state = peopleStates[key] ?? PeopleState()
                        let mlx = appState.engine.mlx
                        let result = await AnswerPipeline.people(
                            for: answerContext,
                            appLanguage: appLanguage,
                            fallbackLanguage: AppLanguage(rawValue: L10n.deviceLanguageCode ?? "en") ?? .english,
                            rememberedFacts: MemoryStore.shared.isEnabled ? MemoryStore.shared.facts.map(\.text) : [],
                            state: &state,
                            probe: { prompt, maxTokens in await mlx.probe(prompt, maxTokens: maxTokens) }
                        )
                        people = result.outcome
                        peopleAnswer = result.answer
                        peopleStates[key] = state
                        try Task.checkCancellation()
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

                    // The answer language and, for a question about it,
                    // the date and time - taken now, after any download or
                    // load: a question asked at 10:41 and answered after a
                    // 30-minute download must still get the time right.
                    let stream = appState.engine.respondStream(
                        model: routedModel,
                        prompt: turnPrompt(
                            generationPrompt,
                            request: request,
                            appLanguage: appLanguage,
                            people: people,
                            pictureInChat: pictureInChat != nil
                        ),
                        image: request.image,
                        // No Chinese characters in the middle of a German
                        // weather answer (see `ScriptGuard`).
                        blocksCJK: ScriptGuard.blocksCJK(
                            replyLanguage: TurnContext.replyLanguage(for: request.prompt, appLanguage: appLanguage),
                            prompt: generationPrompt,
                            hasImage: request.image != nil
                        ),
                        // Nor a Russian word half in Cyrillic in a German
                        // summary ("Standard-Fорма-Design").
                        blocksCyrillic: ScriptGuard.blocksCyrillic(
                            replyLanguage: TurnContext.replyLanguage(for: request.prompt, appLanguage: appLanguage),
                            prompt: generationPrompt,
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
                        if freshForCode { appState.engine.resetSessions() }
                        // Final flush, so the last tokens are never skipped.
                        if generationToken == token, !finalText.isEmpty {
                            streamingText = finalText
                        }
                        break
                    } catch AppleIntelligenceError.contextExceeded where attempts == 1 && finalText.isEmpty {
                        appState.engine.resetSessions()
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
            let conversationAlive = conversationId.map { id in
                appState.conversationManager.conversations.contains { $0.id == id }
            } ?? false
            let onScreen = conversationId != nil && currentConversationId == conversationId

            if !cleaned.isEmpty, conversationAlive, let conv = conversation {
                // The replacement exists, so the answer it replaces can go.
                if let replaced {
                    appState.conversationManager.deleteMessage(replaced.message)
                    if onScreen { messages.removeAll { $0.id == replaced.id } }
                }
                let assistantMessage = appState.conversationManager.addMessage(
                    to: conv,
                    role: .assistant,
                    content: cleaned
                )
                noteAnswerSource(answeredBy, for: assistantMessage.id)
                if !wasCancelled, !stoppedLooping, !reachedLimit {
                    ReviewPrompter.noteCompletedAnswer()
                }
                // Only show the bubble if this conversation is still the one
                // on screen — the user may have switched chats mid-answer.
                if onScreen {
                    messages.append(assistantMessage)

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

    /// An answer being regenerated: hidden while the new one is produced,
    /// deleted only once that one is saved. The id is kept separately so it
    /// can be compared without touching the model object.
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
        messages.insert(replaced.message, at: min(replaced.index, messages.count))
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
        pictureInChat: UIImage?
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
                AnswerContext.Turn(role: $0.role, content: $0.content, attachmentType: $0.attachmentType)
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
                smallModel: model.prefersCompactPrompt
            ),
            personaActive: !PersonaStore.shared.activeInstructions.isEmpty,
            knownNames: NameHints.savedVocabulary()
        )
    }

    /// Does to the model's session what an answer by the app asks for.
    private func resetSession(_ reset: AppAnswer.SessionReset, engine: ChatEngine) {
        switch reset {
        case .none: break
        case .allSessions: engine.resetSessions()
        case .localModelSession: engine.mlx.dropSession()
        }
    }

    // MARK: - Seams for 4.0

    // The three functions below (and `AnswerPipeline.toolMaterial`,
    // `noteAnswerSource`) are where 4.0's features meet the send path.
    // Each does today exactly what `perform` did inline; none of the
    // features is built.

    /// What a session for this chat is told beyond the engine's own system
    /// prompt, or nil when there is nothing to add. Nil for every chat
    /// today. A project's memory and a chat's own instructions are put
    /// together here; `startSession` hands the result to the engine once
    /// `ChatEngine.startConversation` takes instructions.
    func sessionInstructions(for model: AIModel, conversationId: UUID?) -> String? {
        nil
    }

    /// Builds the model's session for this chat from `history`: the one
    /// place the send path starts a session. The engine writes its system
    /// prompt itself (`MLXService.systemPrompt`); see
    /// `sessionInstructions` for what will be added to it.
    func startSession(for model: AIModel, history: [(role: String, content: String)], engine: ChatEngine) async throws {
        try await engine.startConversation(model: model, history: history)
    }

    /// The prompt the model receives for this turn: the question, with any
    /// document passages around it, and the app's note for it (see
    /// `TurnContext.wrap`): the answer language, the date when asked, what
    /// is known about the person the message is about. What else a turn
    /// carries in 4.0 (a project's facts that bear on the question, the
    /// passages an answer must cite) is added here.
    func turnPrompt(
        _ generationPrompt: String,
        request: PendingRequest,
        appLanguage: AppLanguage,
        people: PeopleGuard.Outcome,
        pictureInChat: Bool
    ) -> String {
        TurnContext.wrap(
            generationPrompt,
            question: request.prompt,
            appLanguage: appLanguage,
            personKnown: people.personKnown,
            introducedName: people.introducedName,
            noNamedPerson: people.noNamedPerson,
            hasImage: request.image != nil,
            pictureFollowUp: request.image == nil && pictureInChat
        )
    }
}
