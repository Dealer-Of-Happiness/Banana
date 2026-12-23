//
//  IntentRecording.swift
//  AIGoodbye
//
//  The meeting recorder from outside the app: start and stop a recording
//  (Siri, a shortcut, the Action Button, the Stop button of the Live
//  Activity), and get a recording's transcript or summary as text.
//
//  The recorder lives in its screen: `RecorderView` owns the microphone,
//  the saving and the summary, with everything it has learned about not
//  losing a recording. So starting and stopping from outside does not
//  record or save anything itself. It asks that screen to do what its own
//  buttons do (`RecordingRemote`), and the screen says what happened.
//

import AppIntents
import Combine
import SwiftUI
import UIKit

// MARK: - The recorder screen, from outside

@MainActor
final class RecordingRemote {
    static let shared = RecordingRemote()

    /// What the recorder on screen is doing; `.idle` when there is none.
    private(set) var phase: RecordingService.Phase = .idle

    /// The recorder screen's "Stop and save". The argument says whether
    /// the summary may be made right away.
    private var stopHandler: ((Bool) async -> Void)?

    /// Fires when a start is asked for while the recorder screen is
    /// already open and idle.
    let startRequests = PassthroughSubject<Void, Never>()

    // MARK: Starting

    /// Kept in the App Group: a Control Center control runs in the widget
    /// extension and can only leave a note for the app.
    nonisolated static let startRequestKey = "recorder_start_requested_at"

    /// As long as a deferred route lives (`AppState`): with the Face ID
    /// lock on, the recorder opens only after the unlock.
    nonisolated static let startRequestLifetime: TimeInterval = 10 * 60

    private static var sharedDefaults: UserDefaults? { UserDefaults(suiteName: SharedInbox.appGroup) }

    /// Ask for a recording to start as soon as the recorder screen is up.
    func requestStart(now: Date = Date()) {
        Self.sharedDefaults?.set(now.timeIntervalSince1970, forKey: Self.startRequestKey)
        startRequests.send()
    }

    /// Whether a start was asked for recently; asking clears the request.
    func consumeStartRequest(now: Date = Date()) -> Bool {
        guard let defaults = Self.sharedDefaults,
              let stamp = defaults.object(forKey: Self.startRequestKey) as? Double else { return false }
        defaults.removeObject(forKey: Self.startRequestKey)
        let age = now.timeIntervalSince1970 - stamp
        return age >= 0 && age < Self.startRequestLifetime
    }

    // MARK: Stopping

    enum StopOutcome: Equatable {
        case notRecording
        /// Stopped. The recording that was saved, if one was: a recording
        /// of silence is not kept.
        case stopped(saved: Recording?)
    }

    /// Stop the recording in progress and save it, as the screen's own
    /// button does.
    ///
    /// - Parameter store: where the screen saves; nil is the app's own.
    func stop(store: RecordingStore? = nil) async -> StopOutcome {
        let store = store ?? .shared
        guard let stopHandler, phase == .recording || phase == .paused else { return .notRecording }
        let before = Set(store.recordings.map(\.id))
        // The summary is the model's work, and a downloaded model must
        // not compute in the background (the system ends an app that
        // uses the GPU there). Stopped from the Lock Screen, the
        // recording is saved with its transcript, and the summary is
        // one tap away in Recordings.
        await stopHandler(UIApplication.shared.applicationState == .active)
        return .stopped(saved: store.recordings.first { !before.contains($0.id) })
    }

    // MARK: The screen reports in

    fileprivate func attach(stop: @escaping (Bool) async -> Void) {
        stopHandler = stop
    }

    fileprivate func detach() {
        stopHandler = nil
        phase = .idle
    }

    fileprivate func recorderChanged(to phase: RecordingService.Phase) {
        self.phase = phase
    }

    /// For tests: stand in for the recorder screen.
    func attachForTesting(phase: RecordingService.Phase, stop: @escaping (Bool) async -> Void) {
        stopHandler = stop
        self.phase = phase
    }

    func detachForTesting() { detach() }
}

/// Connects the recorder screen to the system: its one line in
/// `RecorderView`. Reports the recorder's phase (for the Live Activity
/// and for "Stop recording"), starts a recording that was asked for from
/// outside, and hands over the screen's own stop.
struct RecordingSystemLink: ViewModifier {
    @ObservedObject var recorder: RecordingService
    /// Whether the screen can start a recording now: nothing in
    /// progress, and no interrupted recording waiting for a decision.
    var canStart: () -> Bool
    var start: () -> Void
    /// "Stop and save"; false leaves the summary for later.
    var stop: (_ summarize: Bool) async -> Void

    func body(content: Content) -> some View {
        content
            .onAppear {
                RecordingRemote.shared.attach(stop: stop)
            }
            .onDisappear {
                RecordingRemote.shared.detach()
                LiveActivityCenter.shared.recordingChanged(phase: .idle, elapsed: 0)
            }
            .onChange(of: recorder.phase, initial: true) { _, phase in
                RecordingRemote.shared.recorderChanged(to: phase)
                LiveActivityCenter.shared.recordingChanged(phase: phase, elapsed: recorder.elapsed)
            }
            .task {
                // After the screen's own first steps: it looks for an
                // interrupted recording when it appears, and `canStart`
                // has to know the answer.
                // Harmless `try?`: the screen closing cancels this.
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                startIfRequested()
            }
            .onReceive(RecordingRemote.shared.startRequests) { _ in
                startIfRequested()
            }
    }

    private func startIfRequested() {
        // Looked at first, so a request made while a recording is
        // running, or while the user still has to decide about an
        // interrupted one, stays for later instead of being lost.
        guard canStart(), RecordingRemote.shared.consumeStartRequest() else { return }
        start()
    }
}

// MARK: - Stop recording

/// Stops the recording in progress and saves it. Also the Stop button of
/// the recording's Live Activity, which is why it is a `LiveActivityIntent`:
/// those run in the app, which has the recorder, not in the widget
/// extension that draws the button.
///
/// Defined, with the same name, title and description, in
/// AiGoodbyeWidgets as well (see the note on `StartRecordingIntent`).
struct StopRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop recording"
    static let description = IntentDescription("Stops the meeting recording in AiGoodbye and saves it.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch await RecordingRemote.shared.stop() {
        case .notRecording:
            return .result(dialog: "No recording is in progress in AiGoodbye.")
        case .stopped(let saved):
            guard let saved else {
                return .result(dialog: "The recording was stopped. Nothing was saved, because no sound was recorded.")
            }
            // The title is the user's content; not while locked.
            guard !AppLock.shared.isLocked else {
                return .result(dialog: "The recording was stopped and saved.")
            }
            return .result(dialog: "The recording was stopped and saved as \(saved.title).")
        }
    }
}

// MARK: - Transcript and summary

struct GetRecordingTranscriptIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Recording Transcript"
    static let description = IntentDescription(
        "Returns the transcript of a recording as text. Without a recording, the newest one is used."
    )

    @Parameter(title: "Recording")
    var recording: RecordingEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get the transcript of \(\.$recording)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let content = await SystemContent.current()
        let found = try IntentLookup.recording(recording?.id, in: content)
        let transcript = found.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { throw IntentFailure.noTranscript }
        // All of it in the value; Siri reads the beginning and says so.
        return .result(value: transcript, dialog: IntentDialog(stringLiteral: Limits.spoken(transcript)))
    }
}

struct SummarizeRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Summarize Recording"
    static let description = IntentDescription(
        // Not "on this device": the summary is written by the model the
        // app is set to, which may be on another of the user's devices.
        "Returns the summary of a recording as text. Without a recording, the newest one is used. A short recording that has no summary yet is summarized on the spot."
    )

    @Parameter(title: "Recording")
    var recording: RecordingEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Summarize \(\.$recording)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let content = await SystemContent.current()
        let found = try IntentLookup.recording(recording?.id, in: content)
        let summary = try await RecordingAnswers.summary(of: found, in: content)
        let spoken = AnswerSnippet.plainText(summary)
        return .result(value: summary, dialog: IntentDialog(stringLiteral: Limits.spoken(spoken)))
    }
}

@MainActor
enum RecordingAnswers {

    /// The recording's summary: the one it has, or one made now.
    ///
    /// Made now only when the transcript fits one request to the model.
    /// A long meeting is summarized in many steps and takes minutes,
    /// which Siri does not wait for; a summary of its first page would
    /// read as a summary of the meeting. That one is made in the app.
    ///
    /// - Parameter summarize: makes the summary; the app's summarizer
    ///   unless a test passes its own.
    static func summary(
        of recording: Recording,
        in content: SystemContent,
        summarize: (Recording) async throws -> RecordingSummarizer.Result = { recording in
            // Throws when only a model that needs the open app could do
            // it, with the sentence that says so.
            _ = try IntentAnswering.engineForBackground(preferred: nil)
            return try await RecordingSummarizer.summarize(
                transcript: recording.transcript, languageCode: recording.languageCode, engine: EngineHost.shared.engine
            )
        }
    ) async throws -> String {
        if let stored = recording.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty {
            return stored
        }
        let transcript = recording.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { throw IntentFailure.noTranscript }
        // A few sentences get no summary in the app either: the words
        // themselves are the record.
        guard RecordingSummarizer.isWorthSummarizing(transcript) else { return transcript }
        guard transcript.count <= Limits.summarizeCharacters else { throw IntentFailure.summaryNeedsApp }

        let made = try await summarize(recording)
        let text = made.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return transcript }
        // Kept, as the app keeps one it makes: the next request is
        // answered at once. The title only where the user has not chosen
        // one, exactly as the recorder screen does.
        let fallback = RecordingSummarizer.fallbackTitle(from: recording.transcript, date: recording.createdAt)
        content.recordings.modify(id: recording.id) { stored in
            stored.summary = text
            if stored.title == fallback, !made.title.isEmpty { stored.title = made.title }
        }
        return text
    }
}
