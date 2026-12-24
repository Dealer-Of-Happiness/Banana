//
//  AdvancedSettingsView.swift
//  AIGoodbye
//
//  Settings > Advanced: the model's internals. How freely it writes, how
//  much of a chat it re-reads, whether an answer shows how fast it was
//  written, and the way back to the defaults.
//
//  These sat in the middle of the main list as "Creativity 0.7" and
//  "Context length 8K tokens", which is the model's vocabulary, not the
//  user's (docs-internal/DESIGN_AUDIT.md, C-05). Here the sliders say
//  what they do in words; the figures stay, small, for whoever wants them.
//

import SwiftUI

struct AdvancedSettingsView: View {
    @ObservedObject var settings: SettingsManager
    @ObservedObject var engine: ChatEngine
    @State private var showResetConfirmation = false

    private static let minimumWindow = 4096
    private static let maximumWindow = 32768
    private static let windowStep = 4096

    private var temperatureText: String {
        settings.temperature.formatted(.number.precision(.fractionLength(1)))
    }

    private var contextWindowText: String {
        L10n.text("\(settings.contextWindow / 1024)K tokens")
    }

    /// "8K tokens", and what the model really gets when that is less.
    private var contextWindowDetail: String {
        [contextWindowText, effectiveWindowNote].compactMap { $0 }.joined(separator: ". ")
    }

    private var usesAppleIntelligence: Bool {
        engine.selectedModel.backend == .appleIntelligence
    }

    /// The downloaded model the context setting applies to: the selected one,
    /// or - with Apple Intelligence selected - the vision model a photo
    /// would be answered with (the smallest downloaded one, as routing does).
    private var contextModel: AIModel {
        if engine.selectedModel.backend == .mlx { return engine.selectedModel }
        return AIModel.allModels
            .filter { $0.supportsVision && $0.fitsThisDevice() && $0.isDownloaded }
            .min { $0.sizeBytes < $1.sizeBytes }
            ?? AIModel.recommendedDownloadModel
    }

    /// The slider's upper end: the largest 4K step this iPhone can give the
    /// model's cache. Never below 8K, so the slider always has a track to
    /// move along (on a 6 GB phone the 2B model affords about 6.9K).
    private var sliderUpperBound: Int {
        let affordable = MLXService.effectiveContextWindow(for: contextModel, requested: Self.maximumWindow)
        let stepped = (affordable / Self.windowStep) * Self.windowStep
        return min(Self.maximumWindow, max(Self.minimumWindow * 2, stepped))
    }

    /// What the model will really get when that is less than the setting.
    private var effectiveWindowNote: String? {
        let effective = MLXService.effectiveContextWindow(for: contextModel, requested: settings.contextWindow)
        guard effective < settings.contextWindow else { return nil }
        let thousands = String(effective / 1024)
        switch DeviceCapability.kind {
        case .iPhone: return L10n.text("Up to \(thousands)K on this iPhone with \(contextModel.name)")
        case .iPad: return L10n.text("Up to \(thousands)K on this iPad with \(contextModel.name)")
        case .mac: return L10n.text("Up to \(thousands)K on this Mac with \(contextModel.name)")
        }
    }

    private var contextWindowBinding: Binding<Double> {
        let upper = sliderUpperBound
        return Binding(
            // Clamped for display: a value saved on another device, or before
            // the cap existed, must not put the thumb off the track.
            get: { Double(min(max(settings.contextWindow, Self.minimumWindow), upper)) },
            set: { settings.contextWindow = Int($0) }
        )
    }

    var body: some View {
        Form {
            creativitySection
            contextSection
            speedSection
            resetSection
        }
        .navigationTitle("Advanced")
        .dsFittedBarTitle("Advanced")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Creativity

    private var creativitySection: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                DSSettingsRow(
                    "Creativity",
                    systemImage: "wand.and.stars",
                    tint: .neutral,
                    // The figure for whoever knows it as "temperature".
                    value: Text(verbatim: temperatureText).monospacedDigit()
                )
                .accessibilityHidden(true)

                DSSlider(
                    value: $settings.temperature,
                    in: 0.1...1.0,
                    step: 0.1,
                    label: Text("Creativity"),
                    valueText: Text(verbatim: temperatureText),
                    minimumLabel: Text("Precise"),
                    maximumLabel: Text("Creative"),
                    onEditingChanged: { editing in
                        // Rebuild sessions once, when the drag ends, not on
                        // every tick.
                        if !editing { engine.resetSessions() }
                    }
                )
            }
            .padding(.vertical, DS.Space.xs)
        } footer: {
            Text("Precise keeps answers close to the facts. Creative varies the wording more, which suits stories and ideas.")
                .dsText(.support)
        }
    }

    // MARK: - How much is re-read

    private var contextSection: some View {
        Section {
            if usesAppleIntelligence {
                // Apple Intelligence's window is fixed by the system; the
                // slider below still governs the downloaded models (photo
                // questions, or after switching).
                DSBanner(.info, message: Text("Apple Intelligence always uses a 4K window. Downloaded models use the setting below."))
                    .listRowInsets(EdgeInsets(top: DS.Space.s, leading: DS.Space.s, bottom: DS.Space.s, trailing: DS.Space.s))
            }

            VStack(alignment: .leading, spacing: DS.Space.s) {
                // The figure under the title: beside it, the title left
                // room for "8K t...".
                DSSettingsRow(
                    "How Much the AI Re-reads",
                    systemImage: "text.line.last.and.arrowtriangle.forward",
                    tint: .neutral,
                    detail: Text(verbatim: contextWindowDetail).monospacedDigit()
                )
                .accessibilityHidden(true)

                DSSlider(
                    value: contextWindowBinding,
                    in: Double(Self.minimumWindow)...Double(sliderUpperBound),
                    step: Double(Self.windowStep),
                    label: Text("How Much the AI Re-reads"),
                    valueText: Text(verbatim: contextWindowDetail),
                    minimumLabel: Text("Less"),
                    maximumLabel: Text("More"),
                    onEditingChanged: { editing in
                        if !editing { engine.resetSessions() }
                    }
                )
            }
            .padding(.vertical, DS.Space.xs)
        } footer: {
            Text("How much of the chat the AI re-reads. More remembers more but uses more memory and can be slower on older devices.")
                .dsText(.support)
        }
    }

    // MARK: - Answer speed

    private var speedSection: some View {
        Section {
            // feat/chat-ui: how fast each answer was written, beside its
            // time in the chat.
            SettingsSwitchRow(
                "Show Answer Speed",
                systemImage: "speedometer",
                detail: Text("How fast each answer was written, beside its time."),
                isOn: $settings.showAnswerSpeed
            )
        }
    }

    // MARK: - Reset

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                showResetConfirmation = true
            } label: {
                DSSettingsRow("Reset Settings", systemImage: "arrow.counterclockwise", tint: .danger)
            }
            .confirmationDialog(
                "Reset all settings?",
                isPresented: $showResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset", role: .destructive) {
                    settings.resetToDefaults()
                    // The live session was built with the old creativity
                    // and context values; rebuild it with the defaults.
                    engine.resetSessions()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Restores creativity, context length, language, speech, haptics and download settings to their defaults. Your chats are not affected.")
            }
        }
    }
}
