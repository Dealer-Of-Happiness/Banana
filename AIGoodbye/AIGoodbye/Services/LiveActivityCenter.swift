//
//  LiveActivityCenter.swift
//  AIGoodbye
//
//  Starts, updates and ends the app's two Live Activities: a meeting being
//  recorded (time so far, and a Stop button on the Lock Screen and in the
//  Dynamic Island), and a model being downloaded (name, progress, time
//  left). The widget extension draws them (AiGoodbyeWidgets).
//
//  The hard part of a Live Activity is its end. One that outlives its work
//  tells the user, from the Lock Screen, that a recording is running that
//  stopped an hour ago. Four things see to it here:
//
//  - Each activity is driven from one place that knows the wanted state
//    and applies the newest one in order (`ActivityDriver`), so a start
//    and an end issued close together cannot arrive the wrong way round.
//  - Every state carries a date after which it is out of date. The app
//    keeps pushing that date forward while the work runs. If the app is
//    killed, the date passes and the activity says so by itself.
//  - When the app is ended by the user, the activities are ended first.
//  - At launch, whatever an earlier run left behind is ended: a new
//    process never has a recording in progress.
//

import ActivityKit
import Combine
import Foundation
import UIKit
import os

// MARK: - What to show

nonisolated enum LiveActivityLogic {

    /// How long a state stays current without the app renewing it.
    /// While recording the app is awake and renews every minute.
    static let recordingFreshness: TimeInterval = 150
    static let recordingRenewal: TimeInterval = 60
    /// A pause can last a coffee break; the app may be suspended in it.
    static let pausedFreshness: TimeInterval = 30 * 60
    /// A download is renewed with every progress update it sends.
    static let downloadFreshness: TimeInterval = 120
    /// A finished download is shown this long, then goes by itself.
    static let finishedDownloadLinger: TimeInterval = 60

    /// What the recording activity shows for a recorder in `phase`; nil
    /// when there is nothing to show (idle, or still getting ready).
    static func recordingState(
        phase: RecordingService.Phase, elapsed: TimeInterval, now: Date
    ) -> RecordingActivityAttributes.ContentState? {
        let shown: RecordingActivityAttributes.ContentState.Phase
        switch phase {
        case .recording: shown = .recording
        case .paused: shown = .paused
        case .finishing: shown = .saving
        case .idle, .preparing: return nil
        }
        let seconds = max(0, elapsed.rounded(.down))
        return .init(phase: shown, timerStart: now.addingTimeInterval(-seconds), elapsed: seconds)
    }

    static func recordingStaleDate(for phase: RecordingActivityAttributes.ContentState.Phase, now: Date) -> Date {
        now.addingTimeInterval(phase == .paused ? pausedFreshness : recordingFreshness)
    }

    /// What the download activity shows while a download runs.
    static func downloadState(
        progress: Double, secondsRemaining: TimeInterval?, isWaitingForWiFi: Bool, isStalled: Bool
    ) -> ModelDownloadActivityAttributes.ContentState {
        let phase: ModelDownloadActivityAttributes.ContentState.Phase =
            isWaitingForWiFi ? .waitingForWiFi : (isStalled ? .stalled : .downloading)
        let fraction = min(max(progress, 0), 1)
        return .init(
            phase: phase,
            // Whole percent: the bar cannot show less, and a state that
            // differs in the fifth decimal would be sent for nothing.
            // Down, so that 99.9% is not "100%" while bytes are still
            // coming; the sliver added keeps 0.29 from landing on 28
            // (0.29 * 100 is 28.999... in binary).
            fraction: (fraction * 100 + 0.000_001).rounded(.down) / 100,
            // No estimate beside a parked or stalled transfer.
            secondsRemaining: phase == .downloading ? secondsRemaining.map { roundedEstimate($0) } : nil
        )
    }

    /// To the minute above two minutes, to ten seconds below: "3 min
    /// left" that changes every second is noise on a Lock Screen.
    static func roundedEstimate(_ seconds: TimeInterval) -> TimeInterval {
        let value = max(0, seconds)
        return value >= 120 ? (value / 60).rounded() * 60 : (value / 10).rounded(.up) * 10
    }

    /// Whether `new` is worth sending after `old`: a change of phase at
    /// once, otherwise at most every few seconds. The system gives each
    /// app a budget of updates, and a download reports progress hundreds
    /// of times a second.
    static func shouldSend(
        _ new: ModelDownloadActivityAttributes.ContentState,
        after old: ModelDownloadActivityAttributes.ContentState?,
        lastSent: Date?, now: Date
    ) -> Bool {
        guard let old, let lastSent else { return true }
        if new.phase != old.phase { return true }
        guard new != old else {
            // Nothing new to show, but the state must not go out of date
            // while the download is alive.
            return now.timeIntervalSince(lastSent) >= downloadFreshness / 2
        }
        return now.timeIntervalSince(lastSent) >= 3
    }
}

// MARK: - One activity, applied in order

/// Holds one Live Activity of a kind and brings it to the newest wanted
/// state: started, updated or ended. Requests can come in faster than the
/// system answers; only the newest matters, and they are never applied
/// out of order.
@MainActor
final class ActivityDriver<Attributes: ActivityAttributes & Sendable> where Attributes.ContentState: Sendable {

    struct Wanted {
        var attributes: Attributes
        var state: Attributes.ContentState
        var staleDate: Date?
    }

    /// How an activity leaves the Lock Screen when its work is over.
    struct Ending {
        /// The last state to show; nil ends it as it stands.
        var state: Attributes.ContentState?
        var dismissal: ActivityUIDismissalPolicy
    }

    private var activity: Activity<Attributes>?
    private var wanted: Wanted?
    private var ending = Ending(state: nil, dismissal: .immediate)
    private var isDirty = false
    private var isRunning = false
    private var orphansEnded = false

    /// Show this state: starts the activity when there is none.
    func show(_ wanted: Wanted) {
        self.wanted = wanted
        kick()
    }

    /// The work is over.
    func end(_ ending: Ending = Ending(state: nil, dismissal: .immediate)) {
        wanted = nil
        self.ending = ending
        kick()
    }

    private func kick() {
        isDirty = true
        guard !isRunning else { return }
        isRunning = true
        Task {
            while isDirty {
                isDirty = false
                await apply()
            }
            isRunning = false
        }
    }

    /// The unit tests run inside the app and drive the center with
    /// invented recordings and downloads; none of that belongs on the
    /// Simulator's Lock Screen.
    private static var isHostingUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private func apply() async {
        guard !Self.isHostingUnitTests else { return }
        if !orphansEnded {
            orphansEnded = true
            // Left on the Lock Screen by an earlier run of the app that
            // was killed: this process started none of them.
            for stray in Activity<Attributes>.activities {
                await stray.end(nil, dismissalPolicy: .immediate)
            }
        }
        if let wanted {
            let content = ActivityContent(state: wanted.state, staleDate: wanted.staleDate)
            if let activity {
                await activity.update(content)
                return
            }
            // Switched off in Settings, or a device without them (Mac):
            // the app works the same without.
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            do {
                activity = try Activity.request(attributes: wanted.attributes, content: content, pushType: nil)
                LiveActivityCenter.log.notice("Started a Live Activity for \(String(describing: Attributes.self), privacy: .public).")
            } catch {
                LiveActivityCenter.log.error("A Live Activity could not be started: \(error.localizedDescription, privacy: .public)")
            }
        } else if let activity {
            let last = ending.state.map { ActivityContent(state: $0, staleDate: nil) }
            await activity.end(last, dismissalPolicy: ending.dismissal)
            self.activity = nil
        }
    }

    /// End whatever earlier runs left behind, even if this run never
    /// shows an activity of its own.
    func endOrphans() {
        guard !orphansEnded else { return }
        kick()
    }
}

// MARK: - The app's activities

@MainActor
final class LiveActivityCenter {
    nonisolated static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "LiveActivities")

    static let shared = LiveActivityCenter()

    private let recording = ActivityDriver<RecordingActivityAttributes>()
    private let download = ActivityDriver<ModelDownloadActivityAttributes>()

    private var cancellables = Set<AnyCancellable>()
    private var started = false

    // MARK: Recording

    private var recordingStartedAt: Date?
    private var shownRecording: RecordingActivityAttributes.ContentState?
    private var renewal: Task<Void, Never>?

    /// The recorder changed phase (`RecordingSystemLink`).
    func recordingChanged(phase: RecordingService.Phase, elapsed: TimeInterval, now: Date = Date()) {
        guard let state = LiveActivityLogic.recordingState(phase: phase, elapsed: elapsed, now: now) else {
            guard shownRecording != nil else { return }
            shownRecording = nil
            recordingStartedAt = nil
            renewal?.cancel()
            renewal = nil
            recording.end()
            return
        }
        let startedAt = recordingStartedAt ?? state.timerStart
        recordingStartedAt = startedAt
        shownRecording = state
        recording.show(.init(
            attributes: RecordingActivityAttributes(startedAt: startedAt),
            state: state,
            staleDate: LiveActivityLogic.recordingStaleDate(for: state.phase, now: now)
        ))
        renewWhileRecording()
    }

    /// While audio is being captured the app is awake, also in the
    /// background, so it can keep saying "this is still true". If it is
    /// killed, the renewals stop and the activity goes out of date.
    private func renewWhileRecording() {
        renewal?.cancel()
        guard shownRecording?.phase == .recording else {
            renewal = nil
            return
        }
        renewal = Task { [weak self] in
            while !Task.isCancelled {
                // Harmless `try?`: a cancelled sleep ends the loop below.
                try? await Task.sleep(for: .seconds(LiveActivityLogic.recordingRenewal))
                guard !Task.isCancelled, let self, let state = self.shownRecording, state.phase == .recording,
                      let startedAt = self.recordingStartedAt else { return }
                // The same clock, a later expiry.
                self.recording.show(.init(
                    attributes: RecordingActivityAttributes(startedAt: startedAt),
                    state: state,
                    staleDate: LiveActivityLogic.recordingStaleDate(for: .recording, now: Date())
                ))
            }
        }
    }

    // MARK: Downloads

    private var shownDownload: ModelDownloadActivityAttributes.ContentState?
    private var downloadSentAt: Date?
    private var downloadingModelId: String?
    private var downloadingModelName: String?

    /// Follow the engine's downloads, and clear away what an earlier run
    /// left on the Lock Screen. Once per launch.
    func start(following mlx: MLXService) {
        guard !started else { return }
        started = true
        recording.endOrphans()
        download.endOrphans()

        // Any of these changing means the activity may have to change.
        // Read from the service when it has settled, not from the
        // publisher's value: `@Published` announces before it stores.
        let changes: [AnyPublisher<Void, Never>] = [
            mlx.$isDownloading.map { _ in () }.eraseToAnyPublisher(),
            mlx.$downloadProgress.map { _ in () }.eraseToAnyPublisher(),
            mlx.$estimatedSecondsRemaining.map { _ in () }.eraseToAnyPublisher(),
            mlx.$isWaitingForWiFi.map { _ in () }.eraseToAnyPublisher(),
            mlx.$isDownloadStalled.map { _ in () }.eraseToAnyPublisher()
        ]
        Publishers.MergeMany(changes)
            .throttle(for: .milliseconds(500), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self, weak mlx] _ in
                Task { @MainActor in
                    guard let self, let mlx else { return }
                    self.downloadChanged(
                        isDownloading: mlx.isDownloading,
                        modelId: mlx.loadingModelId,
                        modelName: mlx.loadingModelName,
                        progress: mlx.downloadProgress,
                        secondsRemaining: mlx.estimatedSecondsRemaining,
                        isWaitingForWiFi: mlx.isWaitingForWiFi,
                        isStalled: mlx.isDownloadStalled,
                        isInstalled: { id in AIModel.model(withId: id)?.isDownloaded ?? false }
                    )
                }
            }
            .store(in: &cancellables)

        // The user swiped the app away: the Lock Screen must not go on
        // showing a recording or a progress bar nobody is moving. The
        // process is about to end, so wait (briefly) for the system to
        // take the message.
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            let done = DispatchSemaphore(value: 0)
            Task.detached {
                for activity in Activity<RecordingActivityAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
                for activity in Activity<ModelDownloadActivityAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
                done.signal()
            }
            _ = done.wait(timeout: .now() + 2)
        }
        #if DEBUG
        showDemoActivityIfAsked()
        #endif
    }

    /// The download's state as the engine reports it.
    ///
    /// - Parameter isInstalled: whether the model with this id is on the
    ///   device now; asked once, when a download ends, to tell "finished"
    ///   from "cancelled or failed".
    func downloadChanged(
        isDownloading: Bool, modelId: String?, modelName: String?,
        progress: Double, secondsRemaining: TimeInterval?,
        isWaitingForWiFi: Bool, isStalled: Bool,
        isInstalled: (String) -> Bool,
        now: Date = Date()
    ) {
        guard isDownloading else {
            guard let last = shownDownload else { return }
            let finished = downloadingModelId.map(isInstalled) ?? false
            shownDownload = nil
            downloadSentAt = nil
            downloadingModelId = nil
            downloadingModelName = nil
            if finished {
                download.end(.init(
                    state: .init(phase: .finished, fraction: 1, secondsRemaining: nil),
                    dismissal: .after(now.addingTimeInterval(LiveActivityLogic.finishedDownloadLinger))
                ))
            } else {
                // Cancelled, or failed: the app shows which and why. A
                // bar left standing at 40% would only look stuck.
                download.end(.init(
                    state: .init(phase: .stopped, fraction: last.fraction, secondsRemaining: nil),
                    dismissal: .immediate
                ))
            }
            return
        }
        // The name is known while the model is being loaded for a chat;
        // a download started from the model list reports only bytes.
        if let modelId { downloadingModelId = modelId }
        if let modelName, !modelName.isEmpty { downloadingModelName = modelName }

        let state = LiveActivityLogic.downloadState(
            progress: progress, secondsRemaining: secondsRemaining,
            isWaitingForWiFi: isWaitingForWiFi, isStalled: isStalled
        )
        guard LiveActivityLogic.shouldSend(state, after: shownDownload, lastSent: downloadSentAt, now: now) else { return }
        shownDownload = state
        downloadSentAt = now
        download.show(.init(
            attributes: ModelDownloadActivityAttributes(modelName: downloadingModelName ?? L10n.text("AI model")),
            state: state,
            staleDate: now.addingTimeInterval(LiveActivityLogic.downloadFreshness)
        ))
    }

    #if DEBUG
    /// Layout checks and store screenshots from the command line: launch
    /// with AIG_DEMO_ACTIVITY=recording (or paused, download, waiting,
    /// finished) to put that Live Activity on the Lock Screen and in the
    /// Dynamic Island without a meeting or a multi-gigabyte download.
    private func showDemoActivityIfAsked() {
        guard let demo = ProcessInfo.processInfo.environment["AIG_DEMO_ACTIVITY"] else { return }
        switch demo {
        case "recording":
            recordingChanged(phase: .recording, elapsed: 754)
        case "paused":
            recordingChanged(phase: .paused, elapsed: 754)
        case "download", "waiting":
            downloadChanged(
                isDownloading: true, modelId: AIModel.recommendedDownloadModel.id,
                modelName: AIModel.recommendedDownloadModel.name, progress: 0.42, secondsRemaining: 190,
                isWaitingForWiFi: demo == "waiting", isStalled: false, isInstalled: { _ in false }
            )
        case "finished":
            downloadChanged(
                isDownloading: true, modelId: AIModel.recommendedDownloadModel.id,
                modelName: AIModel.recommendedDownloadModel.name, progress: 0.99, secondsRemaining: 10,
                isWaitingForWiFi: false, isStalled: false, isInstalled: { _ in true }
            )
            downloadChanged(
                isDownloading: false, modelId: nil, modelName: nil, progress: 1, secondsRemaining: nil,
                isWaitingForWiFi: false, isStalled: false, isInstalled: { _ in true }
            )
        default:
            break
        }
    }
    #endif

    /// The state last sent for each activity; for tests.
    var currentRecordingState: RecordingActivityAttributes.ContentState? { shownRecording }
    var currentDownloadState: ModelDownloadActivityAttributes.ContentState? { shownDownload }
}
