//
//  AnswerCues.swift
//  AIGoodbye
//
//  A sound and a tap when the AI starts on an answer, and when it is done.
//
//  For someone who cannot see the screen, the minutes between sending a
//  question and hearing the answer were silence: nothing said whether the
//  app had taken the question, was still loading its model, or had
//  finished a moment ago with the answer waiting under the VoiceOver
//  cursor. Sighted users watch the Send button turn into Stop and back;
//  this is the same information for the ear and the hand.
//
//  - Start: one light tap and a short rising tone.
//  - Finish: the chat's own success tap (it has always had one) and a
//    short confirming tone.
//
//  The taps follow the Haptic Feedback setting. The tones are system
//  sounds, which iOS keeps silent when the ringer switch is off, and they
//  have their own setting: on for VoiceOver users from the start, off for
//  everyone else until they turn it on.
//

import AudioToolbox
import Combine
import UIKit

@MainActor
final class AnswerCues {
    static let shared = AnswerCues()

    enum Moment: Equatable, Sendable {
        case started
        case finished
    }

    /// What to play for a moment.
    struct Plan: Equatable, Sendable {
        var tap: Bool
        var tone: Bool
    }

    /// The decision, apart from the playing, so it can be tested.
    ///
    /// - Parameter chatTapsOnFinish: the chat plays its own success tap
    ///   when an answer lands, so the finish cue must not add a second one.
    nonisolated static func plan(for moment: Moment, hapticsOn: Bool, tonesOn: Bool, chatTapsOnFinish: Bool = true) -> Plan {
        switch moment {
        case .started: return Plan(tap: hapticsOn, tone: tonesOn)
        case .finished: return Plan(tap: hapticsOn && !chatTapsOnFinish, tone: tonesOn)
        }
    }

    /// How long an answer must have been in the making for its start to be
    /// announced at all. An answer the app gives itself (a sum, a date, a
    /// line from a document) is there in a few milliseconds; a start tone
    /// and a finish tone on top of each other say nothing, so such an
    /// answer gets the finish cue alone.
    nonisolated static let startDelay: Duration = .milliseconds(350)

    // The system's own short tones (the pair Siri's listening uses is
    // 1113 and 1114, which the microphone already plays here): these two
    // are the "begin" and "confirm" of the same family, so they sound like
    // iOS and are told apart from each other and from the microphone.
    private static let startTone: SystemSoundID = 1110
    private static let finishTone: SystemSoundID = 1111

    private let startTap = UIImpactFeedbackGenerator(style: .light)
    private var subscription: AnyCancellable?
    private var pendingStart: Task<Void, Never>?

    func play(_ moment: Moment, settings: SettingsManager) {
        let plan = Self.plan(
            for: moment,
            hapticsOn: settings.hapticFeedbackEnabled,
            tonesOn: settings.answerSounds
        )
        if plan.tap {
            switch moment {
            case .started: startTap.impactOccurred()
            case .finished: UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
        // `AudioServicesPlaySystemSound` follows the ringer switch and the
        // ringer volume by itself, which is the "silent mode" a user means.
        if plan.tone {
            AudioServicesPlaySystemSound(moment == .started ? Self.startTone : Self.finishTone)
        }
    }

    /// Follow the chat: a cue when it starts on an answer and when it is
    /// done. Watched from outside so the chat's sending code needs no call
    /// for it; `isGenerating` is the same flag that turns Send into Stop.
    func follow(_ generating: Published<Bool>.Publisher, settings: SettingsManager) {
        subscription = generating
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] isGenerating in
                // Deferred a turn: `@Published` reports before the value is
                // stored, and nothing here should run inside that change.
                Task { @MainActor in self?.generationChanged(isGenerating, settings: settings) }
            }
    }

    private func generationChanged(_ isGenerating: Bool, settings: SettingsManager) {
        pendingStart?.cancel()
        pendingStart = nil
        guard isGenerating else {
            play(.finished, settings: settings)
            return
        }
        startTap.prepare()
        pendingStart = Task { @MainActor [weak self] in
            // Harmless `try?`: a cancelled wait means the answer is
            // already done, which the next line checks.
            try? await Task.sleep(for: Self.startDelay)
            guard let self, !Task.isCancelled else { return }
            self.play(.started, settings: settings)
        }
    }
}
