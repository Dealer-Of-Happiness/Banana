//
//  DesignSystem+Slider.swift
//  AIGoodbye
//
//  A slider with a word at each end, for a setting people think of as
//  "more or less" and not as a number: speaking rate, creativity, how much
//  of a chat the AI re-reads.
//
//  Settings set those words in caption 2 beside the track. At the largest
//  text sizes "Slower" and "Faster" took the slider's width and left a
//  track too short to drag (docs-internal/DESIGN_AUDIT.md, C-23); here
//  they move under the slider then, one at each edge.
//

import SwiftUI

/// Usage:
///
///     DSSlider(value: $settings.speechRate, in: SettingsManager.speechRateRange,
///              label: Text("Speaking Rate"),
///              minimumLabel: Text("Slower"), maximumLabel: Text("Faster"))
///
/// The words at the ends are drawn, not spoken: VoiceOver gets `label`
/// and, when the position alone says too little, `valueText`.
struct DSSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    let label: Text
    var valueText: Text?
    let minimumLabel: Text
    let maximumLabel: Text
    var onEditingChanged: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room

    init(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double? = nil,
        label: Text,
        valueText: Text? = nil,
        minimumLabel: Text,
        maximumLabel: Text,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        _value = value
        self.range = range
        self.step = step
        self.label = label
        self.valueText = valueText
        self.minimumLabel = minimumLabel
        self.maximumLabel = maximumLabel
        self.onEditingChanged = onEditingChanged
    }

    var body: some View {
        if room.isTight {
            VStack(spacing: DS.Space.xs) {
                slider
                HStack(alignment: .firstTextBaseline) {
                    minimumLabel.dsText(.support)
                    Spacer(minLength: DS.Space.s)
                    maximumLabel
                        .dsText(.support)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityHidden(true)
            }
        } else {
            HStack(spacing: DS.Space.s) {
                minimumLabel
                    .dsText(.support)
                    .accessibilityHidden(true)
                slider
                maximumLabel
                    .dsText(.support)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var slider: some View {
        Group {
            if let step {
                Slider(value: $value, in: range, step: step, onEditingChanged: onEditingChanged)
            } else {
                Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
            }
        }
        .accessibilityLabel(label)
        .dsAccessibilityValue(valueText)
    }
}

private extension View {
    /// An accessibility value only when there is one: without it a slider
    /// reads its position as a percentage, which is what is wanted then.
    @ViewBuilder
    func dsAccessibilityValue(_ text: Text?) -> some View {
        if let text {
            accessibilityValue(text)
        } else {
            self
        }
    }
}

#Preview("Slider with words at its ends") {
    Form {
        DSSlider(
            value: .constant(0.5), in: 0...1,
            label: Text(verbatim: "Speaking rate"),
            minimumLabel: Text(verbatim: "Slower"), maximumLabel: Text(verbatim: "Faster")
        )
        DSSlider(
            value: .constant(0.3), in: 0...1,
            label: Text(verbatim: "Speaking rate"),
            minimumLabel: Text(verbatim: "Langsamer"), maximumLabel: Text(verbatim: "Schneller")
        )
        .environment(\.dynamicTypeSize, .accessibility5)
    }
}
