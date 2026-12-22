//
//  LiveActivityWidgets.swift
//  AiGoodbyeWidgets
//
//  How the app's two Live Activities look on the Lock Screen and in the
//  Dynamic Island: a meeting being recorded, with the time so far and a
//  Stop button, and a model being downloaded, with its name, progress and
//  the time left.
//
//  The app decides what is true and when it stops being true
//  (LiveActivityCenter); these views only draw it. One rule of their own:
//  a state the app has not renewed in time (`context.isStale`, which
//  happens when the app was killed, or suspended in the middle of a
//  download) is never drawn as if it were live. No running clock, no Stop
//  button, and a line saying where to look.
//

import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Shared pieces

/// The app's colours, repeated here because the widget extension is built
/// without the app's design system (`DS.Palette`): the accent of the
/// icon's violet, and the recorder's red. The same values, so a download
/// on the Lock Screen is not system blue beside a violet app, and the
/// Stop button is the red that carries white text in both appearances
/// (the system's red measures under 4:1 with white).
private enum ActivityPalette {
    /// `DS.Palette.accent`.
    static let accent = dynamic(light: 0x5B43E6, dark: 0xB8ACFF)
    /// `DS.Palette.danger`: the live waveform, as a symbol.
    static let recordingSymbol = dynamic(light: 0xB3140D, dark: 0xFF8F86)
    /// `DS.Palette.recording`: a fill under white text.
    static let recordingFill = dynamic(light: 0xB3140D, dark: 0xB3140D)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

private enum ActivityText {

    /// "1:05" or "1:02:03": a clock that stands still.
    static func clock(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds.rounded(.down)))
            .formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    /// "1 hour, 2 minutes, 3 seconds", for VoiceOver: it reads "1:05" as
    /// a time of day.
    static func spoken(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds.rounded(.down)))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// "3 min", "1 hr, 20 min".
    static func remaining(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

// MARK: - Recording

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            RecordingLockScreenView(state: context.state, isStale: context.isStale)
                .padding(16)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let live = !context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RecordingStatusLabel(state: context.state, isStale: context.isStale)
                        .font(.headline)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RecordingClock(state: context.state, isStale: context.isStale)
                        .font(.title3.weight(.medium))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if live, context.state.phase != .saving {
                        RecordingStopButton()
                    } else if !live {
                        Text("Open AiGoodbye to check on this recording.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.phase == .paused ? "pause.fill" : "waveform")
                    .foregroundStyle(live && context.state.phase == .recording ? ActivityPalette.recordingSymbol : Color.secondary)
                    .accessibilityLabel(RecordingStatusLabel.title(for: context.state, isStale: context.isStale))
            } compactTrailing: {
                RecordingClock(state: context.state, isStale: context.isStale)
                    .font(.caption.weight(.medium))
                    // A running clock asks for all the width there is;
                    // held to what "0:00:00" needs.
                    .frame(maxWidth: 58)
            } minimal: {
                Image(systemName: context.state.phase == .paused ? "pause.fill" : "waveform")
                    .foregroundStyle(live && context.state.phase == .recording ? ActivityPalette.recordingSymbol : Color.secondary)
                    .accessibilityLabel(RecordingStatusLabel.title(for: context.state, isStale: context.isStale))
            }
        }
    }
}

/// "Recording", "Paused" or "Saving...", with its symbol.
private struct RecordingStatusLabel: View {
    let state: RecordingActivityAttributes.ContentState
    let isStale: Bool

    static func title(for state: RecordingActivityAttributes.ContentState, isStale: Bool) -> LocalizedStringKey {
        // Out of date: all that is known is that a recording was made.
        if isStale { return "Recording" }
        switch state.phase {
        case .recording: return "Recording"
        case .paused: return "Paused"
        case .saving: return "Saving..."
        }
    }

    var body: some View {
        Label {
            Text(Self.title(for: state, isStale: isStale))
        } icon: {
            Image(systemName: state.phase == .paused && !isStale ? "pause.fill" : "waveform")
                .foregroundStyle(!isStale && state.phase == .recording ? ActivityPalette.recordingSymbol : Color.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// The recorded time: counting while recording, standing still otherwise.
private struct RecordingClock: View {
    let state: RecordingActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Group {
            if state.phase == .recording, !isStale {
                // The system counts by itself from the start the app
                // gave; the recorder stops at four hours, so the range
                // never runs out while a recording is alive.
                Text(timerInterval: state.timerStart...state.timerStart.addingTimeInterval(5 * 3600), countsDown: false)
            } else {
                Text(ActivityText.clock(state.elapsed))
                    .accessibilityLabel(Text(ActivityText.spoken(state.elapsed)))
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Runs in the app (`StopRecordingIntent` is a `LiveActivityIntent`),
/// which saves the recording exactly as the recorder's own button does.
private struct RecordingStopButton: View {
    var body: some View {
        Button(intent: StopRecordingIntent()) {
            Label("Stop and Save", systemImage: "stop.fill")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent)
        .tint(ActivityPalette.recordingFill)
    }
}

private struct RecordingLockScreenView: View {
    let state: RecordingActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                RecordingStatusLabel(state: state, isStale: isStale)
                    .font(.headline)
                Spacer(minLength: 8)
                RecordingClock(state: state, isStale: isStale)
                    .font(.title2.weight(.medium))
            }
            if isStale {
                Text("Open AiGoodbye to check on this recording.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if state.phase != .saving {
                RecordingStopButton()
            }
        }
    }
}

// MARK: - Model download

struct ModelDownloadLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ModelDownloadActivityAttributes.self) { context in
            DownloadLockScreenView(name: context.attributes.modelName, state: context.state, isStale: context.isStale)
                .padding(16)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: DownloadStatus.symbol(for: context.state))
                        .font(.title2)
                        .foregroundStyle(ActivityPalette.accent)
                        .padding(.leading, 4)
                        .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(ActivityText.percent(context.state.fraction))
                        .font(.title3.weight(.medium))
                        .monospacedDigit()
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.modelName)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(value: context.state.fraction)
                            .tint(ActivityPalette.accent)
                            .accessibilityHidden(true)
                        DownloadStatus(name: context.attributes.modelName, state: context.state, isStale: context.isStale)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: DownloadStatus.symbol(for: context.state))
                    .foregroundStyle(ActivityPalette.accent)
                    .accessibilityLabel(Text("Downloading \(context.attributes.modelName)"))
            } compactTrailing: {
                Text(ActivityText.percent(context.state.fraction))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
            } minimal: {
                ProgressView(value: context.state.fraction)
                    .progressViewStyle(.circular)
                    .tint(ActivityPalette.accent)
                    .accessibilityLabel(Text("Downloading \(context.attributes.modelName)"))
                    .accessibilityValue(Text(ActivityText.percent(context.state.fraction)))
            }
        }
    }
}

/// The line under the bar: the time left, or why there is none.
private struct DownloadStatus: View {
    let name: String
    let state: ModelDownloadActivityAttributes.ContentState
    let isStale: Bool

    static func symbol(for state: ModelDownloadActivityAttributes.ContentState) -> String {
        switch state.phase {
        case .downloading: return "arrow.down.circle"
        case .waitingForWiFi: return "wifi.exclamationmark"
        case .stalled: return "exclamationmark.arrow.circlepath"
        case .finished: return "checkmark.circle"
        case .stopped: return "xmark.circle"
        }
    }

    var body: some View {
        text
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var text: Text {
        switch state.phase {
        case .finished:
            return Text("\(name) is ready to use.")
        case .stopped:
            return Text("The download was stopped.")
        default:
            break
        }
        // The app has not said anything for a while: it is suspended or
        // gone. The download itself may still be running in the
        // background, so no figure is shown that nobody is updating.
        if isStale { return Text("Open AiGoodbye to see how far the download is.") }
        switch state.phase {
        case .waitingForWiFi:
            return Text("Waiting for Wi-Fi.")
        case .stalled:
            return Text("No data is arriving. Check the connection.")
        default:
            guard let seconds = state.secondsRemaining else { return Text("Downloading...") }
            return seconds < 60
                ? Text("Less than a minute left.")
                : Text("About \(ActivityText.remaining(seconds)) left.")
        }
    }
}

private struct DownloadLockScreenView: View {
    let name: String
    let state: ModelDownloadActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(name)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } icon: {
                    Image(systemName: DownloadStatus.symbol(for: state))
                        .foregroundStyle(ActivityPalette.accent)
                }
                .font(.headline)
                // The name first: beside the flexible percentage it was
                // drawn at its smallest allowed size with room to spare.
                .layoutPriority(1)
                Spacer(minLength: 8)
                Text(ActivityText.percent(state.fraction))
                    .font(.title3.weight(.medium))
                    .monospacedDigit()
            }
            ProgressView(value: state.fraction)
                .tint(ActivityPalette.accent)
                .accessibilityHidden(true)
            DownloadStatus(name: name, state: state, isStale: isStale)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
