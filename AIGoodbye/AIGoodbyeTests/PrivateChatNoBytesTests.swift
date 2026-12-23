//
//  PrivateChatNoBytesTests.swift
//  AIGoodbyeTests
//
//  A private chat leaves no bytes. Each test writes a private chat with a
//  marker nobody else could have written (in a message, a title, the name
//  of an attachment, a hidden prompt, an answer's sources, an archived
//  branch), and then reads every file under the store's folder byte by
//  byte for it: while the chat is open, after it is left, after the next
//  launch, and after a launch that follows a crash.
//
//  Found with the Mac build before this: the rows of a private chat were
//  deleted when it was left, and its text was still in
//  "default.store-wal" after the app was quit.
//
//  The store is a file in a temporary folder, as the app's is a file in
//  Application Support. A marker written to an ordinary chat in the same
//  store is looked for too, and must be found: a scan that finds nothing
//  proves nothing unless it can find something.
//

import Foundation
import SwiftData
import Testing
@testable import AIGoodbye

/// Reading files for a marker.
enum ByteScan {
    /// The files under `root` (every regular file, whatever its name) that
    /// contain `marker`, as UTF-8 or as UTF-16 in either byte order.
    static func files(under root: URL, containing marker: String) -> [String] {
        let needles = [marker.data(using: .utf8), marker.data(using: .utf16LittleEndian), marker.data(using: .utf16BigEndian)]
            .compactMap { $0 }
        var found: [String] = []
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return [] }
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: Set(keys)))?.isRegularFile == true,
                  let bytes = try? Data(contentsOf: url) else { continue }
            if needles.contains(where: { bytes.range(of: $0) != nil }) { found.append(url.lastPathComponent) }
        }
        return found.sorted()
    }

    /// A marker no other test and no earlier run has written.
    static func marker(_ label: String) -> String {
        "ZQX" + label + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(20).uppercased()
    }
}

@MainActor
@Suite(.serialized)
struct PrivateChatNoBytesTests {

    /// A private chat with `marker` in every field that holds text, and
    /// an ordinary chat with `control` in it. Returns the private chat.
    private func writeChats(in manager: ConversationManager, marker: String, control: String) -> Conversation {
        let ordinary = manager.createConversation()
        _ = manager.addMessage(to: ordinary, role: .user, content: "An ordinary question about \(control).")
        _ = manager.addMessage(to: ordinary, role: .assistant, content: "An ordinary answer.")

        let secret = manager.createConversation(isIncognito: true)
        let question = manager.addMessage(
            to: secret, role: .user, content: "My secret word is \(marker)-text. Please repeat it once.",
            hiddenContext: "hidden \(marker)-hidden",
            attachments: [MessageAttachment(id: UUID(), type: .document, name: "\(marker)-attachment.pdf")])
        _ = manager.addMessage(
            to: secret, role: .assistant, content: "\(marker)-answer", modelName: "Test model",
            sources: [SourceReference(kind: .document, title: "\(marker)-source.pdf", quote: "\(marker)-quote")])
        manager.renameConversation(secret, to: "\(marker)-title")
        // An edit puts the first version aside in a branch, and a second
        // answer is kept as a version: both are stored text too.
        if let edited = manager.editAndBranch(question, newContent: "Edited: \(marker)-edit") {
            let answer = manager.addMessage(to: secret, role: .assistant, content: "\(marker)-second")
            manager.addVariant(to: answer, text: "\(marker)-variant")
            #expect(edited.conversation === secret)
        } else {
            Issue.record("The private chat could not be edited")
        }
        return secret
    }

    @Test func aPrivateChatWritesNothingToTheStoreOpenLeftOrAfterTheNextLaunch() async {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let marker = ByteScan.marker("OPEN")
        let control = ByteScan.marker("CONTROL")
        await harness.manager.initialize(storeURL: harness.storeURL)
        let manager = harness.manager
        let secret = writeChats(in: manager, marker: marker, control: control)
        let secretId = secret.id

        // The chat works like any other while it is open.
        #expect(manager.isInPrivateStore(secret))
        // The edited question and the answer to it; the first version
        // is in the branch.
        #expect(secret.messages.count == 2 && secret.branches.count == 1)
        #expect(manager.conversations.contains { $0.id == secretId })

        // While it is open: the ordinary chat is in the store's files,
        // the private one in none of them.
        #expect(!ByteScan.files(under: harness.directory, containing: control).isEmpty)
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])
        #expect(StoreFile.rowCount(of: "ZCONVERSATION", at: harness.storeURL) == 1)

        // Left: gone from the list, and still nowhere on disk.
        manager.deleteConversation(secret)
        #expect(!manager.conversations.contains { $0.id == secretId })
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])

        // The next launch, on the same files.
        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(next.manager.conversations.count == 1)
        #expect(!next.manager.conversations.contains { $0.isIncognito })
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])
        #expect(!ByteScan.files(under: harness.directory, containing: control).isEmpty)
        // Nor in what the manager keeps in UserDefaults.
        let kept = harness.defaults.dictionaryRepresentation().description
        #expect(!kept.contains(marker) && !kept.contains(secretId.uuidString))
    }

    @Test func aCrashWithAPrivateChatOpenLeavesNothingOnceTheNextLaunchHasCleanedUp() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let marker = ByteScan.marker("CRASH")
        let control = ByteScan.marker("CONTROL")
        await harness.manager.initialize(storeURL: harness.storeURL)
        let manager = harness.manager
        let secret = writeChats(in: manager, marker: marker, control: control)

        // A picture and a document sent in it, and a document picked and
        // not sent yet: files, because the chat reads them as files.
        let imageId = harness.writeImage()
        secret.attachedImageIds.append(imageId)
        let sentId = try await DocumentIndex.shared.store(name: "\(marker)-sent.txt", fullText: "Sent \(marker)-document")
        secret.attachedDocumentIds.append(sentId)
        manager.updateConversation(secret)
        let pendingId = try await DocumentIndex.shared.store(name: "\(marker)-pending.txt", fullText: "Pending \(marker)-document")
        manager.notePrivateFiles([pendingId])
        let documents = DocumentIndex.documentsDirectory()
        #expect(!ByteScan.files(under: documents, containing: marker).isEmpty)

        // The process is killed here: nothing is left, deleted or saved.
        // What the next launch finds are the files on disk.
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])

        let next = harness.relaunched()
        // The next launch has the same UserDefaults as the last.
        for (key, value) in harness.defaults.dictionaryRepresentation() where key == ConversationManager.privateFilesKey {
            next.defaults.set(value, forKey: key)
        }
        defer { next.defaults.removeObject(forKey: ConversationManager.privateFilesKey) }
        await next.manager.initialize(storeURL: harness.storeURL)
        // Nothing of it is shown.
        #expect(next.manager.conversations.count == 1)
        #expect(!next.manager.conversations.contains { $0.isIncognito })
        // The launch clean-up (AppState.initialize calls this before a
        // chat is restored), though the documents are seconds old.
        await ChatViewModel.discardPrivateChats(in: next.manager)?.value
        #expect(!next.imageExists(imageId))
        #expect(await !DocumentIndex.shared.hasDocument(sentId))
        #expect(await !DocumentIndex.shared.hasDocument(pendingId))
        #expect(ByteScan.files(under: documents, containing: marker) == [])
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])
        #expect(next.defaults.stringArray(forKey: ConversationManager.privateFilesKey) == nil)
        // The ordinary chat is untouched.
        #expect(!ByteScan.files(under: harness.directory, containing: control).isEmpty)
    }

    /// The store in memory cannot be opened (never seen; `privateStoreUnavailable`
    /// stands for it): the private chat is written to the store on disk,
    /// which is what every private chat was before. Its rows go when it
    /// is left, and what SQLite keeps of them in the store's files when
    /// the next launch scrubs the store before opening it.
    @Test func aPrivateChatThatHadToGoToDiskIsScrubbedOutOfTheStoreByTheNextLaunch() async {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let marker = ByteScan.marker("DISK")
        let control = ByteScan.marker("CONTROL")
        await harness.manager.initialize(storeURL: harness.storeURL)
        let manager = harness.manager
        manager.privateStoreUnavailable = true
        let secret = writeChats(in: manager, marker: marker, control: control)
        #expect(!manager.isInPrivateStore(secret))
        // On disk while it is open: this is the leak that was found.
        #expect(!ByteScan.files(under: harness.directory, containing: marker).isEmpty)

        manager.deleteConversation(secret)
        #expect(manager.conversations.count == 1)
        #expect(harness.defaults.bool(forKey: ConversationManager.scrubDueKey))
        // The rows are gone and the text is still in the store's log:
        // nothing can clear it while the store is open.
        #expect(StoreFile.rowCount(of: "ZCONVERSATION", at: harness.storeURL) == 1)

        let next = harness.relaunched()
        next.defaults.set(true, forKey: ConversationManager.scrubDueKey)
        await next.manager.initialize(storeURL: harness.storeURL)
        #expect(!next.defaults.bool(forKey: ConversationManager.scrubDueKey))
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])
        #expect(!ByteScan.files(under: harness.directory, containing: control).isEmpty)
        // The store is whole and still saves.
        #expect(next.manager.conversations.count == 1)
        #expect(next.manager.conversations.first?.messages.count == 2)
        let after = next.manager.createConversation()
        _ = next.manager.addMessage(to: after, role: .user, content: "Still saving")
        #expect(StoreFile.rowCount(of: "ZCONVERSATION", at: harness.storeURL) == 2)
    }

    /// A private chat a build before the store in memory wrote to disk,
    /// with the app killed while it was open: deleted at the first launch
    /// of this build, and scrubbed out of the store's files at the one
    /// after.
    @Test func aPrivateChatAnEarlierBuildLeftInTheStoreIsDeletedAndThenScrubbed() async {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let marker = ByteScan.marker("EARLIER")
        let control = ByteScan.marker("CONTROL")
        await harness.manager.initialize(storeURL: harness.storeURL)
        harness.manager.privateStoreUnavailable = true
        _ = writeChats(in: harness.manager, marker: marker, control: control)
        #expect(!ByteScan.files(under: harness.directory, containing: marker).isEmpty)

        let first = harness.relaunched()
        await first.manager.initialize(storeURL: harness.storeURL)
        #expect(first.manager.conversations.contains { $0.isIncognito })
        await ChatViewModel.discardPrivateChats(in: first.manager)?.value
        // Nothing of it is shown from here on.
        #expect(!first.manager.conversations.contains { $0.isIncognito })
        #expect(first.manager.conversations.count == 1)
        #expect(first.defaults.bool(forKey: ConversationManager.scrubDueKey))

        let second = harness.relaunched()
        second.defaults.set(true, forKey: ConversationManager.scrubDueKey)
        await second.manager.initialize(storeURL: harness.storeURL)
        #expect(second.manager.conversations.count == 1)
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])
        #expect(!ByteScan.files(under: harness.directory, containing: control).isEmpty)
    }

    @Test func keepingAPrivateChatWritesItToDiskWholeForTheFirstTime() async throws {
        let harness = ManagerHarness()
        defer { harness.cleanUp() }
        let marker = ByteScan.marker("KEPT")
        let control = ByteScan.marker("CONTROL")
        await harness.manager.initialize(storeURL: harness.storeURL)
        let manager = harness.manager
        let secret = writeChats(in: manager, marker: marker, control: control)
        let imageId = harness.writeImage()
        secret.attachedImageIds.append(imageId)
        manager.updateConversation(secret)
        // Noted for the launch clean-up: the picture, and the document
        // that came with the first message.
        let noted = harness.defaults.stringArray(forKey: ConversationManager.privateFilesKey) ?? []
        #expect(noted.count == 2 && noted.contains(imageId.uuidString))
        let id = secret.id
        let messageIds = secret.orderedMessages.map(\.id)
        let texts = secret.orderedMessages.map(\.content)
        let created = secret.createdAt
        #expect(ByteScan.files(under: harness.directory, containing: marker) == [])

        let kept = manager.setIncognito(false, for: secret)
        #expect(kept !== secret && kept.id == id && !kept.isIncognito)
        #expect(!manager.isInPrivateStore(kept))
        #expect(manager.conversations.filter { $0.id == id }.count == 1)
        #expect(manager.conversations.first { $0.id == id } === kept)
        // Its picture is an ordinary chat's now.
        #expect(harness.defaults.stringArray(forKey: ConversationManager.privateFilesKey) == nil)
        #expect(!ByteScan.files(under: harness.directory, containing: marker).isEmpty)

        // The next launch has all of it: the messages with their ids and
        // details, the title, the attachment, the earlier version.
        let next = harness.relaunched()
        await next.manager.initialize(storeURL: harness.storeURL)
        await ChatViewModel.discardPrivateChats(in: next.manager)?.value
        let restored = try #require(next.manager.conversations.first { $0.id == id })
        #expect(restored.title == "\(marker)-title" && restored.createdAt == created)
        #expect(restored.orderedMessages.map(\.id) == messageIds)
        #expect(restored.orderedMessages.map(\.content) == texts)
        #expect(restored.attachedImageIds == [imageId] && next.imageExists(imageId))
        #expect(restored.attachedDocumentIds.count == 1)
        #expect(restored.branches.count == 1)
        #expect(restored.branches.first?.messages.first?.content.contains("\(marker)-text") == true)
        let answer = try #require(restored.orderedMessages.last)
        #expect(answer.variantCount == 2 && answer.content == "\(marker)-variant")
        let first = try #require(restored.orderedMessages.first)
        #expect(first.attachments.first?.name == "\(marker)-attachment.pdf")
        // And it can be worked on like any chat.
        _ = next.manager.addMessage(to: restored, role: .user, content: "And one more")
        #expect(restored.messageCount == 3)
    }

    @Test func theSummaryOfALongPrivateChatIsNotWrittenEither() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("aig-context-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ChatContextStore(directory: directory)
        let marker = ByteScan.marker("SUMMARY")
        let conversation = UUID()
        var turns: [PromptBuilder.Turn] = []
        for index in 0..<40 {
            turns.append(.init(role: .user, text: "Question \(index) about \(marker): " + String(repeating: "word ", count: 60)))
            turns.append(.init(role: .assistant, text: "Answer \(index). " + String(repeating: "word ", count: 60)))
        }
        let state = await store.prepare(
            conversationId: conversation, turns: turns, windowTokens: 4096, language: .english, tier: .standard, persist: false
        ) { _ in "The user asked about \(marker) forty times." }
        #expect(state.didSummarize && state.summary?.contains(marker) == true)
        #expect(ByteScan.files(under: directory, containing: marker) == [])
        // Still there for the next message of the same run.
        #expect(store.record(for: conversation)?.summary.contains(marker) == true)
        store.remove(conversation)
        #expect(store.record(for: conversation) == nil)
    }

    @Test func rememberThatInAPrivateChatSavesNothingAndSaysSo() async {
        let store = MemoryStore(directory: MemoryTestSupport.directory(), defaults: MemoryTestSupport.defaults())
        var context = PipelineFixtures.context("Remember that my door code is 4471.", appLanguage: .english)
        var memory = ChatViewModel.memoryActions(folder: nil, memory: store)
        memory.isPrivateChat = true
        context.memory = memory
        let answer = await AnswerPipeline.answer(for: context)
        #expect(answer?.kind == .memory)
        #expect(answer?.text == MemoryAnswers.privateChat(language: .english))
        #expect(answer?.savedFact == nil)
        #expect(store.facts.isEmpty)
        // The same words in an ordinary chat reach the memory.
        memory.isPrivateChat = false
        context.memory = memory
        _ = await AnswerPipeline.answer(for: context)
        #expect(store.facts.map(\.text) == ["my door code is 4471"])
        // Every language has the sentence.
        for language in AppLanguage.allCases where language != .automatic {
            #expect(MemoryAnswers.privateChat(language: language).count > 20)
        }
    }
}

#if targetEnvironment(simulator)

/// The same through the chat's view model, with the Simulator's echo
/// engine: what the screen does around a private chat.
@MainActor
@Suite(.serialized)
struct PrivateChatScreenTracesTests {
    typealias Chat = ChatSendPathTests.Chat

    @Test func aPrivateChatsDraftIdAndPickedDocumentAreNotWrittenToUserDefaults() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        let viewModel = chat.viewModel
        let marker = ByteScan.marker("DRAFT")
        let before = UserDefaults.standard.string(forKey: "lastConversationId")

        chat.appState.startPrivateChat()
        let secret = try #require(chat.appState.currentConversation)
        viewModel.loadConversation(secret)
        // The chat to reopen at the next launch is not this one.
        #expect(UserDefaults.standard.string(forKey: "lastConversationId") == before)

        // Typed and not sent, and the app goes to the background.
        viewModel.inputText = "A half-written \(marker)"
        viewModel.saveDraft()
        #expect(UserDefaults.standard.object(forKey: ChatViewModel.draftKey(for: secret.id)) == nil)
        #expect(!UserDefaults.standard.dictionaryRepresentation().description.contains(marker))
        #expect(viewModel.inputText.contains(marker))

        // A document picked in it is noted by its id for the launch
        // clean-up, and by nothing else.
        let picked = UUID()
        viewModel.pendingDocumentId = picked
        #expect(UserDefaults.standard.stringArray(forKey: ConversationManager.privateFilesKey) == [picked.uuidString])
        viewModel.pendingDocumentId = nil

        // Leaving deletes the chat; nothing of the draft follows.
        viewModel.inputText = ""
        chat.appState.createNewConversation()
        let next = try #require(chat.appState.currentConversation)
        viewModel.loadConversation(next)
        defer { chat.appState.conversationManager.deleteConversation(next) }
        #expect(!chat.appState.conversationManager.conversations.contains { $0.id == secret.id })
        #expect(UserDefaults.standard.object(forKey: ChatViewModel.draftKey(for: secret.id)) == nil)
        UserDefaults.standard.removeObject(forKey: ConversationManager.privateFilesKey)
    }

    @Test func keepingAPrivateChatWhileItAnswersLandsTheAnswerInTheKeptChat() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        let viewModel = chat.viewModel
        chat.appState.startPrivateChat()
        let secret = try #require(chat.appState.currentConversation)
        viewModel.loadConversation(secret)
        let id = secret.id
        await chat.send("Tell me about Bregenz")
        #expect(viewModel.messages.count == 2)

        // A second question, and "Keep this chat" while it is answered.
        viewModel.inputText = "And about Lindau?"
        let sending = Task { await viewModel.sendMessage() }
        for _ in 0..<200 where !viewModel.isGenerating { try await Task.sleep(for: .milliseconds(5)) }
        viewModel.keepPrivateChat()
        await sending.value

        let kept = try #require(chat.appState.currentConversation)
        defer { chat.appState.conversationManager.deleteConversation(kept) }
        #expect(kept.id == id && !kept.isIncognito)
        #expect(!chat.appState.conversationManager.isInPrivateStore(kept))
        #expect(kept.messages.count == 4)
        #expect(viewModel.messages.map(\.id) == kept.orderedMessages.map(\.id))
        #expect(viewModel.messages.allSatisfy { $0.conversation === kept })
    }
}

#endif
