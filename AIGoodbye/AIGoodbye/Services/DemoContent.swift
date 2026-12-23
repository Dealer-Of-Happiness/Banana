//
//  DemoContent.swift
//  AIGoodbye
//
//  Sample content for App Store screenshots: a few realistic conversations,
//  two projects (one with instructions, notes and a file), answers with
//  source chips, a finished recording with its summary, and remembered
//  facts, in the app's language (DemoContentStrings.swift and
//  DemoContentScenes.swift; AIG_DEMO_LANG overrides).
//  Debug builds only, and only when launched with AIG_DEMO=1, so it never
//  ships and never touches a real user's data. The screenshot test passes
//  the flag; see AIGoodbyeUITests/AIGoodbyeStoreShots.swift.
//

#if DEBUG
import CryptoKit
import UIKit

@MainActor
enum DemoContent {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["AIG_DEMO"] == "1"
    }

    /// A screen to open on launch for a screenshot, so no step depends on
    /// finding a translated label: "voice", "models" or "recording".
    static var screenToOpen: String? {
        guard isEnabled else { return nil }
        return ProcessInfo.processInfo.environment["AIG_DEMO_OPEN"]
    }

    /// Stable ids, so a screenshot run can open a specific chat by passing
    /// `-lastConversationId <uuid>` as a launch argument.
    static let sundayId = UUID(uuidString: "D0000000-0000-4000-8000-000000000001")!
    static let japaneseId = UUID(uuidString: "D0000000-0000-4000-8000-000000000002")!
    static let leaseId = UUID(uuidString: "D0000000-0000-4000-8000-000000000003")!
    static let lisbonId = UUID(uuidString: "D0000000-0000-4000-8000-000000000004")!
    static let kyotoId = UUID(uuidString: "D0000000-0000-4000-8000-000000000005")!
    static let interestId = UUID(uuidString: "D0000000-0000-4000-8000-000000000006")!
    static let emailId = UUID(uuidString: "D0000000-0000-4000-8000-000000000007")!
    static let recordingId = UUID(uuidString: "D0000000-0000-4000-8000-000000000010")!
    /// The 4.0 scenes: the answer that used two memory notes, and the two
    /// chats of the project.
    static let dinnerId = UUID(uuidString: "D0000000-0000-4000-8000-000000000020")!
    static let moveId = UUID(uuidString: "D0000000-0000-4000-8000-000000000021")!
    static let checklistId = UUID(uuidString: "D0000000-0000-4000-8000-000000000022")!

    /// The "any language" chat: a Japanese question and answer, or for a
    /// Japanese screenshot, a Spanish one.
    private static let osakaQuestion = "大阪で一日だけ過ごすなら、おすすめの回り方は？"
    private static let osakaAnswer = """
    一日なら、エリアを絞るのがコツです。

    **午前 - 大阪城**
    開門直後に天守閣へ。天気が良ければ西の丸庭園から城を眺めるのもおすすめです。

    **昼 - 黒門市場**
    市場で食べ歩きランチ。まぐろの串、たこ焼き、季節のフルーツを少しずつ。

    **午後 - なんば・道頓堀**
    グリコの看板、戎橋、そして法善寺横丁の静かな路地でひと休み。

    **夜 - 新世界**
    通天閣をライトアップで見て、串カツで締めくくり。ソースの二度づけは禁止です！

    移動はすべて地下鉄御堂筋線と谷町線で済みます。1日乗車券（エンジョイエコカード）を買っておくと便利です。
    """

    /// Invented, like everything here.
    private static let manyNotes = [
        "I live in Lindau and work in Bregenz",
        "My sister Mara Lindqvist visits every other weekend",
        "I take the 7:42 train on weekdays",
        "I am learning Italian for a trip in September",
        "I prefer metric units and the 24-hour clock",
        "My bike is a blue gravel bike with a front rack",
        "I am allergic to hazelnuts",
        "Our choir rehearses on Thursday evenings in Konstanz",
        "I keep a small balcony garden with tomatoes and basil",
    ]

    /// Fills an empty store. Safe to call on every launch: once the sample
    /// conversations exist nothing is added again.
    static func seed(into manager: ConversationManager) async {
        seedPairedMac()
        guard !manager.conversations.contains(where: { $0.id == sundayId }) else { return }
        let text = DemoStrings.current
        let scenes = DemoScenes.current

        let memory = MemoryStore.shared
        for fact in text.memory + scenes.memory { memory.add(fact) }
        // Enough notes for the Memory screen's search field, which only
        // comes above eight (AIG_DEMO_MANY_NOTES=1): for pictures of the
        // field over a full list.
        if ProcessInfo.processInfo.environment["AIG_DEMO_MANY_NOTES"] == "1" {
            for fact in manyNotes { memory.add(fact) }
        }

        let travel = manager.createFolder(name: text.travel)
        let move = manager.createFolder(name: scenes.project)

        // Oldest first: the sidebar sorts by recency, so the hero chat ends
        // up at the top. The times are told from 9:41, the hour the status
        // bar of a store screenshot shows, so no chat in the list is newer
        // than the clock above it.
        add(manager, id: emailId, folder: nil, turns: [text.chat("email")], minutesAgo: 8 * day + 95)
        add(manager, id: interestId, folder: nil, turns: [text.chat("interest")], minutesAgo: 6 * day + 300)
        add(manager, id: kyotoId, folder: travel, turns: [text.chat("kyoto")], minutesAgo: 5 * day + 40)
        add(manager, id: lisbonId, folder: travel, turns: [text.chat("lisbon")], minutesAgo: 3 * day + 130)
        let lease = text.chat("lease")
        add(manager, id: leaseId, folder: nil, turns: [(lease.q, lease.a, true)], minutesAgo: 2 * day + 15)
        if text.languageCode == "ja", let spanish = DemoStrings.all["es"] {
            add(manager, id: japaneseId, folder: nil, turns: [spanish.chat("lisbon")], minutesAgo: day + 200)
        } else {
            add(manager, id: japaneseId, folder: nil, turns: [(osakaQuestion, osakaAnswer)], minutesAgo: day + 200)
        }
        add(manager, id: checklistId, folder: move,
            turns: [(q: scenes.checklistQuestion, a: scenes.checklistAnswer)], minutesAgo: day + 35)
        add(manager, id: sundayId, folder: nil, turns: [text.chat("sunday")], minutesAgo: 62)
        await seedProjectChat(manager, project: move, scenes: scenes, minutesAgo: 24)
        seedDinner(manager, memory: text.memory + scenes.memory, scenes: scenes, minutesAgo: 3)

        seedRecording(text)
    }

    private static let day = 24 * 60

    /// 9:41 this morning, or yesterday's while it is earlier than that.
    private static var clock: Date {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.date(bySettingHour: 9, minute: 41, second: 0, of: now) ?? now
        return today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? now
    }

    /// Dates a chat and its messages `minutesAgo` before the screenshot's
    /// clock, the answer a few seconds after its question.
    private static func date(_ conversation: Conversation, minutesAgo: Int, in manager: ConversationManager) {
        let start = clock.addingTimeInterval(-Double(minutesAgo) * 60)
        for (index, message) in conversation.orderedMessages.enumerated() {
            message.timestamp = start.addingTimeInterval(Double(index) * 20)
        }
        conversation.createdAt = start
        conversation.updatedAt = conversation.orderedMessages.last?.timestamp ?? start
        _ = manager.save()
        manager.resortConversations()
    }

    /// The answer of the first screenshot: a dinner planned with what the
    /// app remembers, with the "Used 2 memories" chip under it.
    private static func seedDinner(
        _ manager: ConversationManager, memory: [String], scenes: DemoScenes, minutesAgo: Int
    ) {
        let conversation = manager.createConversation()
        conversation.id = dinnerId
        _ = manager.addMessage(to: conversation, role: .user, content: scenes.dinnerQuestion)
        // The two notes the answer rests on: the first of the profile
        // (vegetarian) and the first of the scenes (the sister, no nuts).
        let used = [memory.first, scenes.memory.first].compactMap { $0 }
        _ = manager.addMessage(
            to: conversation, role: .assistant, content: scenes.dinnerAnswer,
            modelName: AIModel.qwen35_4B.name,
            sources: used.map { SourceReference(kind: .memory, title: $0) })
        manager.updateConversation(conversation)
        date(conversation, minutesAgo: minutesAgo, in: manager)
        markUsed(used, at: conversation.updatedAt)
    }

    /// The Memory screen says when a note was last used; the notes an
    /// answer shows in its chip were used when it was written.
    private static func markUsed(_ texts: [String], at date: Date) {
        let memory = MemoryStore.shared
        memory.markUsed(memory.facts.filter { texts.contains($0.text) }.map(\.id), at: date)
    }

    /// The project of the second screenshot, and the chat in it that the
    /// documents screenshot shows: a floor plan, the lease and the house
    /// rules attached, and an answer that quotes the lease.
    private static func seedProjectChat(
        _ manager: ConversationManager, project: Folder, scenes: DemoScenes, minutesAgo: Int
    ) async {
        let projects = ProjectStore.shared
        // try?: a project without its instructions or its file is still a
        // project; the screenshot would show what is missing.
        try? projects.setInstructions(scenes.instructions, for: project.id)
        for note in scenes.notes { _ = projects.remember(note, in: project.id) }
        let lease = try? await projects.addDocument(name: scenes.leaseName, fullText: scenes.leaseText, to: project.id)
        let rulesId = try? await DocumentIndex.shared.store(name: scenes.rulesName, fullText: scenes.rulesText)

        let conversation = manager.createConversation(folderId: project.id)
        conversation.id = moveId
        var attachments: [MessageAttachment] = []
        let pictureId = UUID()
        if let data = floorPlan().jpegData(compressionQuality: 0.9) {
            manager.writeImageData(data, for: pictureId)
            attachments.append(MessageAttachment(id: pictureId, type: .image))
        }
        if let lease { attachments.append(MessageAttachment(id: lease.id, type: .document, name: scenes.leaseName)) }
        if let rulesId { attachments.append(MessageAttachment(id: rulesId, type: .document, name: scenes.rulesName)) }
        _ = manager.addMessage(
            to: conversation, role: .user, content: "[\(scenes.leaseName)] \(scenes.moveQuestion)",
            hiddenContext: scenes.moveQuestion, attachments: attachments)

        // In characters, as `SourceReference.Location` counts.
        let text = scenes.leaseText
        let offset = text.range(of: scenes.leaseQuote).map { text.distance(from: text.startIndex, to: $0.lowerBound) }
        var sources = [
            SourceReference(
                kind: .document, title: scenes.leaseName, documentId: lease?.id, quote: scenes.leaseQuote,
                quoteLocation: .init(page: 2, section: scenes.leaseSection, offset: offset, length: scenes.leaseQuote.count)),
            SourceReference(kind: .project, title: project.name),
        ]
        sources += scenes.notes.prefix(1).map { SourceReference(kind: .memory, title: $0) }
        _ = manager.addMessage(
            to: conversation, role: .assistant, content: scenes.moveAnswer,
            modelName: AIModel.qwen35_4B.name, sources: sources)
        manager.updateConversation(conversation)
        date(conversation, minutesAgo: minutesAgo, in: manager)
        markUsed(Array(scenes.notes.prefix(1)), at: conversation.updatedAt)
    }

    /// The picture attached in the project chat: the file AIG_DEMO_PICTURE
    /// names (the Simulator reads the Mac's files), or a plain sheet with
    /// three rooms drawn on it.
    private static func floorPlan() -> UIImage {
        if let path = ProcessInfo.processInfo.environment["AIG_DEMO_PICTURE"],
           let image = UIImage(contentsOfFile: path) {
            return image
        }
        let size = CGSize(width: 900, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.97, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.2, alpha: 1).setStroke()
            let walls = UIBezierPath(rect: CGRect(x: 120, y: 160, width: 660, height: 580))
            walls.move(to: CGPoint(x: 450, y: 160))
            walls.addLine(to: CGPoint(x: 450, y: 520))
            walls.move(to: CGPoint(x: 120, y: 520))
            walls.addLine(to: CGPoint(x: 780, y: 520))
            walls.lineWidth = 10
            walls.stroke()
        }
    }

    /// A paired Mac with two of the large Mac models, shown as connected,
    /// for the picture of the model list (AIG_DEMO_MAC=1): two real
    /// devices cannot be staged in a Simulator. Without the variable a
    /// pairing left by such a launch is taken away again.
    private static func seedPairedMac() {
        let link = DeviceLink.shared
        let id = "d0d0d0d0d0d0d0d0"
        guard ProcessInfo.processInfo.environment["AIG_DEMO_MAC"] == "1" else {
            if link.store.peer(id: id) != nil { link.store.remove(id: id) }
            return
        }
        let models = [AIModel.qwen36_35BA3B, AIModel.gemma4_31B].map {
            DeviceLinkModelInfo(
                id: $0.id, name: $0.name, sizeBytes: $0.sizeBytes, supportsVision: $0.supportsVision,
                contextWindow: 8192)
        }
        let peer = DeviceLinkPeer(
            id: id, deviceId: "demo-mac", name: "MacBook Pro", role: .serves,
            pairedAt: Date().addingTimeInterval(-9 * 24 * 3600), lastConnected: Date(), models: models)
        link.store.add(peer, key: SymmetricKey(size: .bits256))
        link.setForDebugging(asking: true)
        link.client.showAsConnectedForDemo(id)
    }

    private static func add(
        _ manager: ConversationManager,
        id: UUID,
        folder: Folder?,
        turns: [(String, String, Bool)],
        minutesAgo: Int
    ) {
        let conversation = manager.createConversation(folderId: folder?.id)
        conversation.id = id
        for (question, answer, hasDocument) in turns {
            _ = manager.addMessage(
                to: conversation,
                role: .user,
                content: question,
                attachmentType: hasDocument ? .document : nil
            )
            _ = manager.addMessage(to: conversation, role: .assistant, content: answer)
        }
        manager.updateConversation(conversation)
        date(conversation, minutesAgo: minutesAgo, in: manager)
    }

    private static func add(
        _ manager: ConversationManager,
        id: UUID,
        folder: Folder?,
        turns: [(q: String, a: String)],
        minutesAgo: Int
    ) {
        add(manager, id: id, folder: folder, turns: turns.map { ($0.q, $0.a, false) }, minutesAgo: minutesAgo)
    }

    private static func seedRecording(_ text: DemoStrings) {
        let store = RecordingStore.shared
        guard !store.recordings.contains(where: { $0.id == recordingId }) else { return }
        var recording = Recording(
            id: recordingId,
            title: text.recordingTitle,
            duration: 23 * 60 + 41,
            transcript: text.recordingTranscript,
            summary: text.recordingSummary,
            audioFileName: nil,
            languageCode: text.languageCode
        )
        recording.createdAt = Date().addingTimeInterval(-2 * 24 * 3600)
        _ = store.add(recording)
    }
}
#endif
