//
//  DemoContent.swift
//  AIGoodbye
//
//  Sample content for App Store screenshots: a few realistic conversations,
//  a folder, a finished recording with its summary, and remembered facts,
//  in the app's language (DemoContentStrings.swift; AIG_DEMO_LANG overrides).
//  Debug builds only, and only when launched with AIG_DEMO=1, so it never
//  ships and never touches a real user's data. The screenshot test passes
//  the flag; see AIGoodbyeUITests/AIGoodbyeStoreShots.swift.
//

#if DEBUG
import Foundation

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
    static func seed(into manager: ConversationManager) {
        guard !manager.conversations.contains(where: { $0.id == sundayId }) else { return }
        let text = DemoStrings.current

        let memory = MemoryStore.shared
        for fact in text.memory { memory.add(fact) }
        // Enough notes for the Memory screen's search field, which only
        // comes above eight (AIG_DEMO_MANY_NOTES=1): for pictures of the
        // field over a full list.
        if ProcessInfo.processInfo.environment["AIG_DEMO_MANY_NOTES"] == "1" {
            for fact in manyNotes { memory.add(fact) }
        }

        let travel = manager.createFolder(name: text.travel)

        // Oldest first: the sidebar sorts by recency, so the hero chat ends
        // up at the top.
        add(manager, id: emailId, folder: nil, turns: [text.chat("email")])
        add(manager, id: interestId, folder: nil, turns: [text.chat("interest")])
        add(manager, id: kyotoId, folder: travel, turns: [text.chat("kyoto")])
        add(manager, id: lisbonId, folder: travel, turns: [text.chat("lisbon")])
        let lease = text.chat("lease")
        add(manager, id: leaseId, folder: nil, turns: [(lease.q, lease.a, true)])
        if text.languageCode == "ja", let spanish = DemoStrings.all["es"] {
            add(manager, id: japaneseId, folder: nil, turns: [spanish.chat("lisbon")])
        } else {
            add(manager, id: japaneseId, folder: nil, turns: [(osakaQuestion, osakaAnswer)])
        }
        add(manager, id: sundayId, folder: nil, turns: [text.chat("sunday")])

        seedRecording(text)
    }

    private static func add(
        _ manager: ConversationManager,
        id: UUID,
        folder: Folder?,
        turns: [(String, String, Bool)]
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
    }

    private static func add(
        _ manager: ConversationManager,
        id: UUID,
        folder: Folder?,
        turns: [(q: String, a: String)]
    ) {
        add(manager, id: id, folder: folder, turns: turns.map { ($0.q, $0.a, false) })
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
