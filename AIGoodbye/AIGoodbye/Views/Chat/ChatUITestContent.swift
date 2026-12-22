//
//  ChatUITestContent.swift
//  AIGoodbye
//
//  Chats for the chat screen's UI tests and screenshots, made on the
//  device: a message with several pictures and documents, an answer with
//  every kind of source and two versions, an edited message with its
//  branch, and a chat long enough to be summarised. Debug builds only,
//  and only when launched with AIG_TEST_CHAT_UI=1 (every such launch
//  starts from the same chats); the people, places and figures are made
//  up.
//
//  Everything goes through the calls the app itself makes
//  (`addMessage(attachments:)`, `addVariant`, `editAndBranch`,
//  `DocumentIndex.store`, `ChatContextStore.prepare`), so what the tests
//  look at is what a user's own chat looks like in the store.
//

#if DEBUG
import UIKit

@MainActor
enum ChatUITestContent {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI"] == "1"
    }

    /// Stable ids, so a test opens a chat by passing
    /// `-lastConversationId <uuid>` as a launch argument.
    static let sourcesChatId = UUID(uuidString: "C0000000-0000-4000-8000-000000000001")!
    static let longChatId = UUID(uuidString: "C0000000-0000-4000-8000-000000000002")!

    static let leaseName = "Lease Lindau.pdf"
    static let leaseQuote = "The tenancy begins on 1 March 2027 and ends on 28 February 2029."
    static let leaseText = """
    [Page 1]
    Tenancy agreement

    Between Mara Lindqvist, Uferweg 4, Lindau (the landlord) and Jonas von Halden, Seestrasse 12, Bregenz (the tenant).

    The flat on the second floor of Uferweg 4 in Lindau is let to the tenant for residential use. It has three rooms, a kitchen, a bathroom and a cellar compartment.

    [Page 2]
    Term and rent

    \(leaseQuote) It is not renewed automatically.

    The monthly rent is 890 euros, due on the third working day of each month. The deposit is three months of rent.

    [Page 3]
    Notice

    Either party may give notice with three months to the end of a calendar month. Notice must be given in writing.
    """

    static let houseRulesName = "House rules.txt"
    static let houseRulesText = """
    House rules, Uferweg 4

    Quiet hours are from 22:00 to 6:00. Bicycles belong in the cellar, not in the stairwell. The laundry room is shared; the rota hangs beside its door.
    """

    // MARK: - Seeding

    static let projectName = "Move to Lindau"

    /// Puts the sample chats in the store as they were first made: a
    /// test that deletes a version or edits a message must not change
    /// what the next launch finds.
    static func seedIfAsked(into manager: ConversationManager) async {
        darkenIfAsked()
        guard isEnabled, manager.isStoreLoaded else { return }
        // "Show answer speed" as the test asks for it (AIG_TEST_CHAT_UI_SPEED=1),
        // and off otherwise: every test launch starts from the default.
        UserDefaults.standard.set(
            ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_SPEED"] == "1",
            forKey: SettingsManager.showAnswerSpeedKey)
        for conversation in manager.conversations where [sourcesChatId, longChatId].contains(conversation.id) {
            manager.deleteConversation(conversation)
        }
        for folder in manager.folders where folder.name == projectName {
            manager.deleteFolder(folder, deleteContents: true)
        }
        await seedLongChat(manager)
        await seedSourcesChat(manager)
    }

    private static func seedSourcesChat(_ manager: ConversationManager) async {
        let folder = manager.createFolder(name: projectName)
        // try?: without the instructions the project chip still shows,
        // with nothing to read; the tests that open it would say so.
        try? ProjectStore.shared.setInstructions(
            "Answer briefly. Give dates as day, month, year. The move is planned for March 2027.", for: folder.id)

        let conversation = manager.createConversation(folderId: folder.id)
        conversation.id = sourcesChatId

        // try?: a document that could not be stored leaves its chip
        // without a file, which is a state of its own.
        let leaseId = try? await DocumentIndex.shared.store(name: leaseName, fullText: leaseText)
        let rulesId = try? await DocumentIndex.shared.store(name: houseRulesName, fullText: houseRulesText)

        var attachments: [MessageAttachment] = []
        for (index, hue) in [0.58, 0.08, 0.36].enumerated() {
            let id = UUID()
            if let data = picture(number: index + 1, hue: hue).jpegData(compressionQuality: 0.8) {
                manager.writeImageData(data, for: id)
                attachments.append(MessageAttachment(id: id, type: .image))
            }
        }
        if let leaseId { attachments.append(MessageAttachment(id: leaseId, type: .document, name: leaseName)) }
        if let rulesId { attachments.append(MessageAttachment(id: rulesId, type: .document, name: houseRulesName)) }

        let question = "When does the lease end, and what do the photos of the flat show?"
        _ = manager.addMessage(
            to: conversation, role: .user, content: "[\(leaseName)] \(question)",
            hiddenContext: question, attachments: attachments)

        // In characters, as `SourceReference.Location` counts.
        let offset = leaseText.range(of: leaseQuote).map { leaseText.distance(from: leaseText.startIndex, to: $0.lowerBound) }
        let sources: [SourceReference] = [
            SourceReference(
                kind: .document, title: leaseName, documentId: leaseId, quote: leaseQuote,
                quoteLocation: .init(page: 2, section: "Term and rent", offset: offset, length: leaseQuote.count)),
            SourceReference(kind: .memory, title: "I am moving to Lindau in March 2027."),
            SourceReference(kind: .memory, title: "I prefer short answers."),
            SourceReference(kind: .project, title: folder.name),
            SourceReference(
                kind: .web, title: "Lindau (Wikipedia)", quote: "Lindau is a town on the eastern side of Lake Constance.",
                url: URL(string: "https://en.wikipedia.org/wiki/Lindau"))
        ]
        let answer = manager.addMessage(
            to: conversation, role: .assistant,
            content: "The lease **ends on 28 February 2029**. It began on 1 March 2027 and is not renewed automatically.\n\nThe first photo shows the living room; the model only looked at that one.",
            modelName: "Qwen3.5 2B", sources: sources,
            stats: GenerationStats(duration: 6.2, rate: 23.4, unit: .tokens, count: 145, secondsToFirstWord: 1.4))
        // A second version, as Regenerate with another model leaves it.
        manager.addVariant(
            to: answer,
            text: "According to the lease, the tenancy **ends on 28 February 2029** (page 2, Term and rent).",
            modelName: "Qwen3.5 4B", sources: Array(sources.prefix(3)),
            stats: GenerationStats(duration: 4.1, rate: 11.8, unit: .tokens, count: 48, secondsToFirstWord: 2.6))

        // An edited question: the first wording stays as a branch.
        let first = manager.addMessage(to: conversation, role: .user, content: "How much is one month of rent?")
        _ = manager.addMessage(
            to: conversation, role: .assistant, content: "One month of rent is 890 euros.", modelName: "Qwen3.5 2B")
        if let edited = manager.editAndBranch(first, newContent: "How much is the deposit, three months of rent?") {
            _ = edited
            _ = manager.addMessage(
                to: conversation, role: .assistant,
                content: "3 × 890 = 2,670.\n\n*Worked out by the app.*",
                answeredBy: AppAnswer.Kind.tool.rawValue,
                sources: [SourceReference(kind: .tool, title: ToolResult.Tool.calculator.rawValue, quote: "3 × 890")])
        }
        manager.updateConversation(conversation)
    }

    private static func seedLongChat(_ manager: ConversationManager) async {
        let conversation = manager.createConversation()
        conversation.id = longChatId
        var messages: [Message] = []
        for round in 1...longChatRounds {
            messages.append(manager.addMessage(
                to: conversation, role: .user,
                content: "Part \(round) of the plan for the move to Lindau: what should be done in week \(round), and what can wait until the week after? Please list the steps in order and say which of them need an appointment."))
            messages.append(manager.addMessage(
                to: conversation, role: .assistant,
                content: longAnswer(round: round), modelName: "Qwen3.5 2B",
                stats: GenerationStats(duration: 9.5, rate: 118, unit: .characters, count: 1120)))
        }
        manager.updateConversation(conversation)
        // The summary of its first turns, written the way a long chat
        // gets one: a small window, and this text in place of the model.
        _ = await ChatContextStore.shared.prepare(
            conversationId: longChatId, turns: ChatViewModel.turns(of: messages), windowTokens: 1200,
            language: .english, tier: .standard
        ) { _ in
            "The user is planning a move to Lindau in March 2027 and is going through it week by week: giving notice, booking the van, registering the new address."
        }
    }

    /// How many exchanges the long chat has: seven, or as many as
    /// AIG_TEST_CHAT_UI_ROUNDS says (250 makes the 500 messages the
    /// transcript is measured with, see `TranscriptProbe`).
    static var longChatRounds: Int {
        ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_ROUNDS"].flatMap(Int.init).map { max(1, $0) } ?? 7
    }

    private static func longAnswer(round: Int) -> String {
        """
        **Week \(round)**

        1. Give notice for the old flat in writing and keep the confirmation. This needs no appointment, but the letter has to arrive before the end of the month.
        2. Book the van for the last weekend of February. The rental desk in Bregenz asks for a driving licence and a deposit.
        3. Register the new address at the town hall in Lindau. This one needs an appointment, and the next free ones are usually two weeks away.

        What can wait: the cellar, the bicycles and the forwarding order at the post office. None of them has a deadline before the move itself.
        """
    }

    /// A picture that is recognisably one of several: a colour, and its
    /// number in the middle.
    static func picture(number: Int, hue: Double) -> UIImage {
        let size = CGSize(width: 800, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hue: hue, saturation: 0.55, brightness: 0.85, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue, saturation: 0.75, brightness: 0.55, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 250, y: 150, width: 300, height: 300))
            let text = "\(number)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 180), .foregroundColor: UIColor.white
            ]
            let bounds = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: (size.width - bounds.width) / 2, y: (size.height - bounds.height) / 2),
                      withAttributes: attributes)
        }
    }

    // MARK: - Notices

    /// With AIG_TEST_CHAT_UI_WARNING=1 the chat shows, after launch, the
    /// two notices no test can stage for real: a document that could not
    /// be read (a locked device, a damaged file) and a model that did not
    /// fit in memory, with the smaller one on offer.
    static var showsNotices: Bool {
        isEnabled && ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_WARNING"] == "1"
    }

    static let noticeErrorMessage = "Qwen3.5 4B couldn't be loaded: it needs more memory than this device has free."

    /// The smaller model offered under `noticeErrorMessage`.
    static func smallerModelOffer(forBanner message: String?) -> AIModel? {
        guard showsNotices, message == noticeErrorMessage else { return nil }
        return AIModel.qwen35_08B8
    }

    private static func showNotices(_ viewModel: ChatViewModel) {
        viewModel.composer.documentWarning = DocumentIndex.unreadableMessage(names: [leaseName])
        viewModel.errorBanner = ChatViewModel.ErrorBanner(message: noticeErrorMessage, canRetry: true)
    }

    // MARK: - The composer

    /// A line for whoever is watching the probe from outside, in the
    /// file AIG_TEST_CHAT_UI_LOG names (the Simulator shares the Mac's
    /// file system).
    nonisolated static func probeLog(_ line: String) {
        guard let path = ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_LOG"] else { return }
        let entry = Date().formatted(.iso8601) + " " + line + "\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(entry.utf8))
            try? handle.close()
        } else {
            try? Data(entry.utf8).write(to: URL(fileURLWithPath: path))
        }
    }

    /// The keyboard up at launch (AIG_TEST_CHAT_UI_FOCUS=1), as it is
    /// when a person types the messages that `AIG_TEST_CHAT_UI_SEND` sends.
    static var focusesComposer: Bool {
        isEnabled && ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_FOCUS"] == "1"
    }

    /// The dark appearance for the screenshots (AIG_TEST_CHAT_UI_DARK=1).
    /// `xcrun simctl ui <device> appearance dark` answers "dark" on the
    /// iOS 26.5 Simulator and leaves every app light, Settings included,
    /// so the app's own windows are told: the ones there are, and through
    /// the appearance proxy the ones a menu or a sheet brings later.
    static func darkenIfAsked() {
        guard isEnabled, ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_DARK"] == "1" else { return }
        UIWindow.appearance().overrideUserInterfaceStyle = .dark
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = .dark
            }
        }
    }

    /// The chat screen can appear more than once in a launch.
    private static var didFillComposer = false

    /// How many pictures and files to put in the composer at launch
    /// (AIG_TEST_CHAT_UI_ATTACH="3,2"): what a test cannot do through
    /// the system's photo and file pickers, which run in other processes.
    static var composerLoad: (pictures: Int, files: Int)? {
        guard isEnabled, let value = ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_ATTACH"] else { return nil }
        let parts = value.split(separator: ",").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    /// Fills the composer through the same calls a paste or a drop makes
    /// (`attach(image:)`, `importItems`), limit and notices included.
    static func fillComposerIfAsked(_ viewModel: ChatViewModel) async {
        let sendsAtLaunch = ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_SEND"] != nil
        guard isEnabled, composerLoad != nil || showsNotices || sendsAtLaunch, !didFillComposer else { return }
        didFillComposer = true
        // After the launch has put its chat on screen: loading a chat
        // empties the composer and takes its notices away.
        while viewModel.appState?.isInitialized != true {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(focusesComposer ? 4000 : 700))
        if showsNotices { showNotices(viewModel) }
        // A message sent at launch (AIG_TEST_CHAT_UI_SEND): for watching
        // what the transcript does with it from outside, without a test
        // runner attached.
        // Several messages are separated by "|"; an offer to remember is
        // accepted, and the next message waits for its notice to go.
        if let script = ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_SEND"], !script.isEmpty {
            for text in script.split(separator: "|") {
                viewModel.inputText = String(text)
                // Long enough for the composer to grow to the text, as
                // it has when a person has typed it.
                try? await Task.sleep(for: .milliseconds(1500))
                probeLog("sending, messages=\(viewModel.messages.count) canSend=\(viewModel.composerCanSend)")
                await viewModel.sendFromComposer()
                probeLog("sent, messages=\(viewModel.messages.count)")
                if let last = viewModel.messages.last(where: { $0.role == .user }),
                   let offer = viewModel.memorySuggestions[last.id]?.first {
                    viewModel.acceptSuggestion(offer, for: last.id)
                }
                // AIG_TEST_CHAT_UI_GAP: seconds until the next message.
                let gap = ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_GAP"].flatMap(Double.init) ?? 9
                try? await Task.sleep(for: .milliseconds(Int(gap * 1000)))
            }
        }
        guard let load = composerLoad else { return }
        var leftOut = 0
        for index in 0..<load.pictures {
            if !viewModel.attach(image: picture(number: index + 1, hue: Double(index) * 0.17 + 0.05)) { leftOut += 1 }
        }
        var providers: [NSItemProvider] = []
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("chat-ui-test", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = [(houseRulesName, houseRulesText), ("Lease Lindau.txt", leaseText),
                     ("Notes for the move.txt", "Van booked for 27 February. Keys from Mara Lindqvist on the 28th.")]
        for index in 0..<load.files {
            let (name, text) = files[index % files.count]
            let url = folder.appendingPathComponent(index < files.count ? name : "\(index + 1) \(name)")
            try? Data(text.utf8).write(to: url)
            if let provider = NSItemProvider(contentsOf: url) {
                provider.suggestedName = url.lastPathComponent
                providers.append(provider)
            }
        }
        await viewModel.importItems(providers)
        if leftOut > 0, viewModel.composer.notice == nil {
            viewModel.composer.notice = ChatViewModel.limitMessage(leftOut: leftOut)
        }
    }
}
#endif
