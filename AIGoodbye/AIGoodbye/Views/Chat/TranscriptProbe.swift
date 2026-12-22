//
//  TranscriptProbe.swift
//  AIGoodbye
//
//  Measures the transcript from inside the app: how long frames take
//  while it scrolls and while an answer streams, how long the main thread
//  is held when a message is sent or a long chat is opened in full, and
//  whether the main thread comes back at all. Debug builds only, and only
//  when launched with AIG_TEST_CHAT_UI_PROBE=1; the lines go to the file
//  AIG_TEST_CHAT_UI_LOG names.
//
//  It exists because of one hang (see `ChatView.scrollToEnd`): the
//  transcript as a lazy stack stopped the main thread for good at the
//  next Send after an accessibility scroll, and the cure, a plain stack
//  of the newest messages, had to be shown to be smooth with a long chat
//  too. The numbers of the run that decided it are in that comment.
//
//      AIG_TEST_CHAT_UI=1 AIG_TEST_CHAT_UI_ROUNDS=250 AIG_TEST_CHAT_UI_PROBE=1
//      AIG_TEST_CHAT_UI_LOG=/tmp/probe.log  -lastConversationId <long chat>
//
//  With AIG_TEST_CHAT_UI_LAZY=1 the transcript is the lazy stack again,
//  for measuring it against the plain one and for trying the hang on a
//  later system.
//

#if DEBUG
import UIKit

@MainActor
final class TranscriptProbe: NSObject {
    static let shared = TranscriptProbe()

    static var isEnabled: Bool {
        ChatUITestContent.isEnabled && ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_PROBE"] == "1"
    }

    /// The transcript as a `LazyVStack` (AIG_TEST_CHAT_UI_LAZY=1). Never
    /// in the app as it ships.
    static var usesLazyStack: Bool {
        ChatUITestContent.isEnabled && ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_LAZY"] == "1"
    }

    /// AIG_TEST_CHAT_UI_VARIANT, for taking the transcript apart:
    /// "free" leaves it unanchored, with nothing scrolling it to its end.
    static var variant: String? {
        ChatUITestContent.isEnabled ? ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_VARIANT"] : nil
    }

    /// What the scenario asks the chat screen to do: scroll to an edge
    /// over a number of seconds, or show the whole chat.
    static let scrollRequest = Notification.Name("AIGTranscriptProbeScroll")
    static let showAllRequest = Notification.Name("AIGTranscriptProbeShowAll")

    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var frames = 0
    private var late = 0
    private var worst: CFTimeInterval = 0
    private var didRun = false

    // MARK: Frames

    private func startFrames() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        if lastFrame > 0 {
            let took = now - lastFrame
            frames += 1
            worst = max(worst, took)
            // Half a frame over: the frame after this one was dropped.
            if took > link.duration * 1.5 { late += 1 }
        }
        lastFrame = now
    }

    /// Logs the frames since the last mark under `label` and starts over.
    func mark(_ label: String) {
        ChatUITestContent.probeLog(
            "frames \(label): \(frames) drawn, \(late) late, worst \(Int((worst * 1000).rounded())) ms")
        frames = 0
        late = 0
        worst = 0
    }

    // MARK: The main thread

    /// A thread of its own that asks the main thread for a sign of life
    /// every 50 ms and writes down when none came for a second: a hang
    /// leaves a line in the log, which the hung app cannot write itself.
    private nonisolated func startWatchdog() {
        let pulse = Pulse()
        let thread = Thread {
            var reported: CFTimeInterval = 0
            while true {
                DispatchQueue.main.async { pulse.beat() }
                Thread.sleep(forTimeInterval: 0.05)
                let silent = pulse.silence
                if silent > 1, silent - reported > 1 {
                    reported = silent
                    ChatUITestContent.probeLog("MAIN THREAD silent for \(Int(silent)) s")
                } else if silent < 0.2, reported > 0 {
                    ChatUITestContent.probeLog("main thread back after \(Int(reported)) s")
                    reported = 0
                }
            }
        }
        thread.name = "TranscriptProbe.watchdog"
        thread.start()
    }

    /// When the main thread last answered, read from the watchdog's thread.
    private final class Pulse: @unchecked Sendable {
        private let lock = NSLock()
        private var last = CACurrentMediaTime()

        func beat() {
            lock.lock()
            last = CACurrentMediaTime()
            lock.unlock()
        }

        var silence: CFTimeInterval {
            lock.lock()
            defer { lock.unlock() }
            return CACurrentMediaTime() - last
        }
    }

    /// How long the main thread takes to come round again after `work`:
    /// the work itself and the update of the screen it causes.
    private func stall(_ work: () -> Void) async -> Int {
        let start = CACurrentMediaTime()
        work()
        // Two turns of the run loop: the update the work scheduled, and
        // the frame that shows it.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { DispatchQueue.main.async { continuation.resume() } }
        }
        return Int(((CACurrentMediaTime() - start) * 1000).rounded())
    }

    // MARK: The scenario

    /// Once per launch: open, scroll up and down, send two messages and
    /// watch them being answered, show the whole chat, scroll and send
    /// again. Every step leaves its figures in the log.
    func runIfAsked(_ viewModel: ChatViewModel) async {
        guard ChatUITestContent.isEnabled, !didRun else { return }
        didRun = true
        // The watchdog whenever there is a log to write to: a UI test
        // that drives the app by hand wants to know about a hang too.
        if ProcessInfo.processInfo.environment["AIG_TEST_CHAT_UI_LOG"] != nil {
            startWatchdog()
            ChatUITestContent.probeLog("launched, lazy=\(Self.usesLazyStack)")
        }
        guard Self.isEnabled else { return }
        while viewModel.appState?.isInitialized != true {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .seconds(4))
        startFrames()
        ChatUITestContent.probeLog(
            "probe: \(viewModel.messages.count) messages, lazy=\(Self.usesLazyStack), page=\(ChatView.transcriptPage)")
        try? await Task.sleep(for: .seconds(1))
        mark("at rest")

        await scroll("window")
        await send("How long is the lease, in one sentence?", viewModel)
        await send("And when does it end?", viewModel)

        let all = await stall { NotificationCenter.default.post(name: Self.showAllRequest, object: nil) }
        ChatUITestContent.probeLog("show all \(viewModel.messages.count) messages: main thread held \(all) ms")
        try? await Task.sleep(for: .seconds(2))
        mark("after show all")

        await scroll("whole chat")
        await send("What was week 3 about?", viewModel)
        ChatUITestContent.probeLog("probe: done")
    }

    private func scroll(_ label: String) async {
        for edge in ["top", "bottom"] {
            NotificationCenter.default.post(name: Self.scrollRequest, object: edge)
            try? await Task.sleep(for: .seconds(4))
            mark("scroll to \(edge), \(label)")
        }
    }

    private func send(_ text: String, _ viewModel: ChatViewModel) async {
        viewModel.inputText = text
        try? await Task.sleep(for: .milliseconds(800))
        mark("typing")
        let before = viewModel.messages.count
        var task: Task<Void, Never>?
        let held = await stall { task = Task { await viewModel.sendFromComposer() } }
        // Until the message is in the transcript.
        let start = CACurrentMediaTime()
        while viewModel.messages.count == before, CACurrentMediaTime() - start < 10 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let shown = Int(((CACurrentMediaTime() - start) * 1000).rounded())
        ChatUITestContent.probeLog("send: main thread held \(held) ms, message in the transcript \(held + shown) ms after Send")
        await task?.value
        mark("while answering")
        try? await Task.sleep(for: .seconds(1))
        mark("after the answer")
    }
}
#endif
