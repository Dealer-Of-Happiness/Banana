//
//  LiveActivityAttributes.swift
//  AIGoodbye and AiGoodbyeWidgets
//
//  What the two Live Activities show: a meeting being recorded, and a
//  model being downloaded.
//
//  THIS FILE EXISTS TWICE, with the same contents: in the app
//  (AIGoodbye/Services) and in the widget extension (AiGoodbyeWidgets).
//  The app starts and updates an activity, the extension draws it, and the
//  system matches the two by the name of the attributes type and by the
//  coded form of its state. Each target compiles its own folder, so each
//  has its own copy, like the intents the app and its controls share
//  (AiGoodbyeIntents.swift). Change both together.
//

import ActivityKit
import Foundation

/// A meeting recording in progress.
nonisolated struct RecordingActivityAttributes: ActivityAttributes, Sendable {

    nonisolated struct ContentState: Codable, Hashable, Sendable {
        enum Phase: String, Codable, Sendable {
            case recording
            case paused
            /// Stopped, and being written to the recordings.
            case saving
        }

        var phase: Phase
        /// The moment from which a running clock shows the recorded time:
        /// "now" when this state was written, minus what was recorded by
        /// then. The Lock Screen counts up from it by itself, so the app
        /// does not have to send the time every second.
        var timerStart: Date
        /// What was recorded when this state was written, in seconds: what
        /// is shown while paused, and once the state is out of date.
        var elapsed: TimeInterval
    }

    /// When the recording began.
    var startedAt: Date
}

/// A model being downloaded.
nonisolated struct ModelDownloadActivityAttributes: ActivityAttributes, Sendable {

    nonisolated struct ContentState: Codable, Hashable, Sendable {
        enum Phase: String, Codable, Sendable {
            case downloading
            /// Parked until the phone is on Wi-Fi again.
            case waitingForWiFi
            /// No bytes have arrived for a while.
            case stalled
            /// On the device and checked.
            case finished
            /// Cancelled or failed; the app says which.
            case stopped
        }

        var phase: Phase
        /// 0...1.
        var fraction: Double
        /// Nil when there is no honest figure (see
        /// `MLXService.estimatedSecondsRemaining`).
        var secondsRemaining: Double?
    }

    /// The model's name, as the catalog shows it.
    var modelName: String
}
