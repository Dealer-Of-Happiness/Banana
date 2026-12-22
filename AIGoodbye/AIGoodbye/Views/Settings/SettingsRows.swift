//
//  SettingsRows.swift
//  AIGoodbye
//
//  Rows that Settings and its screens build the same way many times over,
//  from the design system's parts: a switch that says what it does under
//  its title, the head of a card, and rows that show a figure, with an
//  icon and without.
//

import SwiftUI

/// A switch with one line under its title that says what it does. The
/// explanation used to be a footer shared by a whole section, three
/// switches away from the one it was about.
///
/// VoiceOver hears the title as the switch's name and the line as its
/// hint, so the name stays short enough to find and to say.
/// Usage: `SettingsSwitchRow("Answer Sounds", systemImage: "speaker.wave.2",
///     detail: Text("A short tone when ..."), isOn: $settings.answerSounds)`.
struct SettingsSwitchRow: View {
    let title: Text
    let systemImage: String
    var tint: DSTint = .neutral
    let detail: Text
    /// For an explanation of more than a sentence: it goes under the row
    /// at the row's full width. Beside the switch, in the column the
    /// switch leaves, two sentences ran to nine lines.
    var detailBelow = false
    @Binding var isOn: Bool

    init(
        _ title: LocalizedStringKey,
        systemImage: String,
        tint: DSTint = .neutral,
        detail: Text,
        detailBelow: Bool = false,
        isOn: Binding<Bool>
    ) {
        self.init(title: Text(title), systemImage: systemImage, tint: tint, detail: detail, detailBelow: detailBelow, isOn: isOn)
    }

    init(
        title: Text,
        systemImage: String,
        tint: DSTint = .neutral,
        detail: Text,
        detailBelow: Bool = false,
        isOn: Binding<Bool>
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.detail = detail
        self.detailBelow = detailBelow
        _isOn = isOn
    }

    var body: some View {
        if detailBelow {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Toggle(isOn: $isOn) {
                    DSSettingsRow(title: title, systemImage: systemImage, tint: tint)
                }
                // At the largest text sizes the switch moves under the title.
                .toggleStyle(.dsAdaptive)
                .accessibilityLabel(title)
                .accessibilityHint(detail)

                detail
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)
                    // Read as the switch's hint already.
                    .accessibilityHidden(true)
            }
            .padding(.vertical, DS.Space.xxs)
        } else {
            Toggle(isOn: $isOn) {
                DSSettingsRow(title: title, systemImage: systemImage, tint: tint, detail: detail)
            }
            // At the largest text sizes the switch moves under the texts.
            .toggleStyle(.dsAdaptive)
            .accessibilityLabel(title)
            .accessibilityHint(detail)
        }
    }
}

/// A feature tile with a text beside it: the head of a card (the
/// Privacy Center's verdict, a promise in About, what Devices is for).
/// At accessibility text sizes the tile goes above the text: beside a
/// 59 pt tile, a sentence at the largest size had room for two words a
/// line.
/// Usage: `SettingsTileHeader { DSIconTile("checkmark.shield.fill", tint: .success,
///     size: DS.Size.featureTile) } text: { VStack { ... } }`.
struct SettingsTileHeader<Tile: View, Content: View>: View {
    @ViewBuilder var tile: () -> Tile
    @ViewBuilder var text: () -> Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: DS.Space.m))
        layout {
            tile()
            text()
        }
    }
}

/// A row that only shows a figure: a size, a count, a date. One element
/// for VoiceOver, and at the largest text sizes the figure goes under the
/// title instead of squeezing it (`DSSettingsRow`).
/// Usage: `SettingsValueRow("Pictures", systemImage: "photo", value: Text(verbatim: "603 KB"))`.
struct SettingsValueRow: View {
    let title: Text
    let systemImage: String
    var tint: DSTint = .neutral
    /// Nil while the figure is being worked out: a spinner stands in.
    let value: Text?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: LocalizedStringKey, systemImage: String, tint: DSTint = .neutral, value: Text?) {
        self.init(title: Text(title), systemImage: systemImage, tint: tint, value: value)
    }

    init(title: Text, systemImage: String, tint: DSTint = .neutral, value: Text?) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.value = value
    }

    var body: some View {
        HStack(spacing: DS.Space.s) {
            if dynamicTypeSize.isAccessibilitySize {
                DSSettingsRow(title: title, systemImage: systemImage, tint: tint, value: value?.monospacedDigit())
            } else {
                // The figure at its own width and the title wrapping beside
                // it: as the row's value, the figure was what gave way, and
                // under a long German title "0 Byte" was cut to "0...".
                DSSettingsRow(title: title, systemImage: systemImage, tint: tint, value: nil)
                value?
                    .monospacedDigit()
                    .dsText(.detail)
                    .lineLimit(1)
                    .fixedSize()
            }
            if value == nil {
                ProgressView()
                    .accessibilityLabel(Text("Calculating"))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A name and its figure, without an icon: "Last backup · Never",
/// "Messages · 214", "Download size · 1.8 GB". For lists of many figures,
/// where a tile on every line would be noise. One element for VoiceOver;
/// at the largest text sizes the figure goes under the name.
/// Usage: `SettingsFigureRow("Messages", value: "214")`.
struct SettingsFigureRow: View {
    let title: Text
    let value: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: LocalizedStringKey, value: String) {
        self.title = Text(title)
        self.value = value
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    title.dsText(.body)
                    figure
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    title.dsText(.body)
                    Spacer(minLength: DS.Space.s)
                    figure
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var figure: some View {
        Text(verbatim: value)
            .dsText(.detail)
            .monospacedDigit()
    }
}

extension View {
    /// For the words of a disclosure row that has no icon ("How It
    /// Works"). On the Mac the system draws its triangle right against
    /// the label, with no gap at all, so the words step aside there; on
    /// iPhone and iPad the chevron is at the far end and nothing moves.
    /// Usage: `DisclosureGroup { ... } label: { Text("How It Works").settingsDisclosureWords() }`.
    func settingsDisclosureWords() -> some View {
        padding(.leading, DeviceCapability.isMac ? DS.Space.s : 0)
    }
}
