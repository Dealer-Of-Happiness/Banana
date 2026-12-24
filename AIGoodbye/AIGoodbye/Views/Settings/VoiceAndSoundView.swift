//
//  VoiceAndSoundView.swift
//  AIGoodbye
//
//  Settings > Voice & Sound: how fast answers are spoken, the tones and
//  taps the app makes, and the names it should get right when it listens.
//
//  These were spread over two sections of Settings, "Speech" and
//  "Feedback" (which held haptics and sounds, not feedback), each ending
//  in a footer that explained one of its rows. Here every switch says
//  what it does in a line under its own title
//  (docs-internal/DESIGN_AUDIT.md, C-04).
//

import SwiftUI
import UIKit
import AVFoundation
import Combine

struct VoiceAndSoundView: View {
    @ObservedObject var settings: SettingsManager
    @StateObject private var preview = SpeechPreview()

    var body: some View {
        Form {
            speakingRateSection
            soundsSection
            wordsSection
        }
        .navigationTitle("Voice & Sound")
        .dsFittedBarTitle("Voice & Sound")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { preview.stop() }
    }

    // MARK: - Speaking rate

    /// How spoken answers sound in voice mode, Translate and Describe
    /// Surroundings. Blind and low-vision users routinely listen faster
    /// than the default; everyone else may want it slower.
    private var speakingRateSection: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                // Side by side while both fit; at large text sizes and in
                // long languages the button goes under the title.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DS.Space.s) {
                        // At its own width: allowed to shrink, the title
                        // broke into two lines to keep the button beside it.
                        rateTitle
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: DS.Space.s)
                        // At its own width too: neither squeezes the
                        // other, and when both do not fit side by side
                        // the stack below is used instead.
                        previewButton
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        rateTitle
                        previewButton
                    }
                }

                DSSlider(
                    value: $settings.speechRate,
                    in: SettingsManager.speechRateRange,
                    label: Text("Speaking Rate"),
                    minimumLabel: Text("Slower"),
                    maximumLabel: Text("Faster")
                )
            }
            .padding(.vertical, DS.Space.xs)
        } footer: {
            Text("For answers read aloud in Voice Conversation, Translate and Describe Surroundings.")
                .dsText(.support)
        }
    }

    /// Drawn, not spoken: the slider under it carries the same name.
    private var rateTitle: some View {
        DSSettingsRow("Speaking Rate", systemImage: "waveform", tint: .neutral)
            .accessibilityHidden(true)
    }

    private var previewButton: some View {
        Button {
            preview.speak(rate: settings.speechRate, language: settings.appLanguage)
        } label: {
            // Not a `Label`: in a list row a label measures itself as its
            // icon alone, so beside the title the word was squeezed
            // ("Pre-view") or lost.
            HStack(spacing: DS.Space.xs) {
                Image(systemName: "speaker.wave.2")
                    .accessibilityHidden(true)
                Text("Preview")
            }
        }
        .buttonStyle(.dsSecondary(.compact))
    }

    // MARK: - Sounds and haptics

    private var soundsSection: some View {
        Section {
            SettingsSwitchRow(
                "Listening Sounds",
                systemImage: "mic",
                detail: Text("A short tone when the microphone opens and closes."),
                isOn: $settings.listeningSounds
            )

            // The tone when the AI starts on an answer and when it is done
            // (`AnswerCues`): for anyone not watching the screen.
            SettingsSwitchRow(
                "Answer Sounds",
                systemImage: "speaker.wave.2",
                // A Mac has no ringer switch to be silenced by.
                detail: DeviceCapability.isMac
                    ? Text("A short tone when the AI starts answering and when it has finished.")
                    : Text("A short tone when the AI starts answering and when it has finished. Silent when the ringer is off."),
                isOn: $settings.answerSounds
            )

            // Nor anything that taps: the switch did nothing there.
            if !DeviceCapability.isMac {
                SettingsSwitchRow(
                    "Haptic Feedback",
                    systemImage: "hand.tap",
                    detail: Text("A light tap when you send a message and when an answer arrives."),
                    isOn: $settings.hapticFeedbackEnabled
                )
            }
        }
    }

    // MARK: - Names and words

    /// The word list the recognizer is given (`RecordingStore
    /// .customVocabulary`). It was reachable from Recordings only, though
    /// it is a setting of how the app listens.
    private var wordsSection: some View {
        Section {
            NavigationLink {
                VocabularyView()
            } label: {
                DSSettingsRow(
                    "Names and Words",
                    systemImage: "character.book.closed",
                    tint: .neutral,
                    detail: Text("Names and unusual words to get right in recordings.")
                )
            }
        }
    }
}

/// Speaks one sample sentence at the chosen rate. A synthesizer of its own,
/// so a preview never interrupts or queues behind the voice conversation's.
@MainActor
private final class SpeechPreview: ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()

    func speak(rate: Double, language: AppLanguage) {
        stop()
        let utterance = AVSpeechUtterance(string: L10n.text("This is how spoken answers will sound."))
        utterance.voice = AVSpeechSynthesisVoice(language: VoiceService.speechCode(for: language))
        utterance.rate = Float(rate)
        // The same rule spoken answers follow: with VoiceOver running, the
        // user's own VoiceOver voice and rate win.
        utterance.prefersAssistiveTechnologySettings = UIAccessibility.isVoiceOverRunning
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }
}

#Preview {
    NavigationStack {
        VoiceAndSoundView(settings: SettingsManager())
    }
}
