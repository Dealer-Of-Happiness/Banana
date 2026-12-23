//
//  DesignSystem+Gallery.swift
//  AIGoodbye
//
//  Every component of the design system on one page, with a preview of
//  each. The page is what `DesignSystemSnapshotTests` photographs in light
//  and dark and at the largest text size, so a change to a token can be
//  looked at before it reaches forty screens.
//
//  The sample text is fixed English (`verbatim`) on purpose: it is not
//  part of the app and must not land in the string catalog.
//

import SwiftUI

/// All components, top to bottom. Debug and previews only; no screen of
/// the app shows it.
struct DSGallery: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                DSGalleryIdentity()
                DSGalleryButtons()
                DSGalleryGlyphs()
                DSGalleryRows()
                DSGallerySliders()
                DSGalleryChips()
                DSGalleryBanners()
                DSGalleryProgress()
                DSGalleryEmptyState()
            }
            .padding(.vertical, DS.Space.xl)
            .dsReadableWidth()
        }
        .background(DS.Palette.background)
    }
}

struct DSGalleryIdentity: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            DSWordmark(.display)
            Text(verbatim: "Private AI on this device").dsText(.detail)
            HStack(spacing: DS.Space.s) {
                ForEach(Array(swatches.enumerated()), id: \.offset) { _, swatch in
                    DS.shape(DS.Radius.small)
                        .fill(swatch)
                        .frame(height: 36)
                }
            }
            DSSheetHeader(
                systemImage: "arrow.down.circle",
                title: Text(verbatim: "Download Qwen3.5 Vision 2B?"),
                message: Text(verbatim: "1.8 GB, once. After that everything works offline.")
            )
        }
        .dsScreenMargin()
    }

    private var swatches: [Color] {
        [DS.Palette.accentFill, DS.Palette.accent, DS.Palette.accentSoft, DS.Palette.surface,
         DS.Palette.success, DS.Palette.warning, DS.Palette.danger, DS.Palette.project]
    }
}

struct DSGalleryButtons: View {
    var body: some View {
        VStack(spacing: DS.Space.m) {
            Button { } label: { Text(verbatim: "Download") }
                .buttonStyle(.dsPrimary)
            Button { } label: { Text(verbatim: "Other models for this device") }
                .buttonStyle(.dsSecondary)
            Button { } label: { Text(verbatim: "Delete everything") }
                .buttonStyle(.dsDestructive)
            Button { } label: { Text(verbatim: "Delete all recordings") }
                .buttonStyle(.dsDestructive(solid: false))
            Button { } label: { Text(verbatim: "Not now") }
                .buttonStyle(.dsQuiet)
            DSFlow {
                Button { } label: { Image(systemName: "plus") }
                    .buttonStyle(.dsIcon)
                Button { } label: { Image(systemName: "waveform") }
                    .buttonStyle(.dsIcon(.soft))
                Button { } label: { Image(systemName: "arrow.up") }
                    .buttonStyle(.dsIcon(.filled))
                Button { } label: { Image(systemName: "stop.fill") }
                    .buttonStyle(.dsIcon(.danger))
                Button { } label: { Text(verbatim: "Try again") }
                    .buttonStyle(.dsPrimary(.compact))
            }
        }
        .dsScreenMargin()
    }
}

/// `DSIconGlyph`: the round icon button's look on controls that take no
/// button style. Beside the real buttons of `DSGalleryButtons` above, so
/// a difference between the two shows on one page.
struct DSGalleryGlyphs: View {
    var body: some View {
        DSFlow {
            Menu {
                Button { } label: { Text(verbatim: "Photo Library") }
            } label: {
                DSIconGlyph("plus")
            }
            .accessibilityLabel(Text(verbatim: "Add"))
            DSIconGlyph("waveform", kind: .soft)
            DSIconGlyph("arrow.up", kind: .filled)
            DSIconGlyph("stop.fill", kind: .danger)
            DSIconGlyph("plus", kind: .soft).disabled(true)
        }
        .dsScreenMargin()
    }
}

/// `DSSlider`: a word at each end; at the largest text sizes the words
/// move under the track (the "Largest text" preview and snapshot).
struct DSGallerySliders: View {
    @State private var rate = 0.5
    @State private var creativity = 0.7

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            DSSlider(
                value: $rate, in: 0...1,
                label: Text(verbatim: "Speaking Rate"),
                minimumLabel: Text(verbatim: "Slower"), maximumLabel: Text(verbatim: "Faster")
            )
            DSSlider(
                value: $creativity, in: 0...1.5, step: 0.1,
                label: Text(verbatim: "Creativity"),
                valueText: Text(verbatim: "Balanced"),
                minimumLabel: Text(verbatim: "Präziser"), maximumLabel: Text(verbatim: "Kreativer")
            )
        }
        .dsCard()
        .dsScreenMargin()
    }
}

struct DSGalleryRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DSSectionHeader(title: Text(verbatim: "Projects")) {
                DSBadge(Text(verbatim: "3"))
            }
            VStack(alignment: .leading, spacing: DS.Space.m) {
                DSSettingsRow(
                    title: Text(verbatim: "Memory"),
                    systemImage: "brain.head.profile",
                    value: Text(verbatim: "12 remembered")
                )
                DSSettingsRow(
                    title: Text(verbatim: "Your data"),
                    systemImage: "externaldrive",
                    tint: .success,
                    detail: Text(verbatim: "Back up, restore, sync between your devices.")
                )
                DSSettingsRow(title: Text(verbatim: "Travel"), systemImage: "folder.fill", tint: .project)
                Toggle(isOn: .constant(true)) {
                    DSSettingsRow(
                        title: Text(verbatim: "Answer Sounds"),
                        systemImage: "speaker.wave.2",
                        tint: .neutral,
                        detail: Text(verbatim: "A short tone when the AI starts and finishes.")
                    )
                }
                .toggleStyle(.dsAdaptive)
            }
            .dsCard()
            .dsScreenMargin()

            DSSectionHeader(title: Text(verbatim: "Today"))
            VStack(spacing: DS.Space.xs) {
                DSListRow(
                    title: Text(verbatim: "A cozy Sunday morning"),
                    subtitle: Text(verbatim: "Here is a plan: something to cook, something to read."),
                    meta: Text(verbatim: "9:41"),
                    isSelected: true
                )
                DSListRow(
                    title: Text(verbatim: "Reise an den Bodensee: Lindau, Bregenz und Konstanz in drei Tagen"),
                    subtitle: Text(verbatim: "Jonas von Halden asked about the ferry."),
                    meta: Text(verbatim: "Mon")
                ) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(DS.Palette.project)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, DS.Space.xs)
        }
    }
}

struct DSGalleryChips: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            DSFlow {
                DSChip(title: Text(verbatim: "Travel"), systemImage: "folder.fill", tint: .project)
                DSChip(title: Text(verbatim: "Recommended"), systemImage: "checkmark.seal", tint: .success)
                DSChip(title: Text(verbatim: "1.8 GB"))
                DSChip(title: Text(verbatim: "On this device"), systemImage: "lock.fill", tint: .accent)
                DSChip(title: Text(verbatim: "Paused"), systemImage: "pause.fill", tint: .warning)
            }
            DSFlow {
                DSBadge(Text(verbatim: "12"))
                DSSelectionMark(isOn: true, kind: .multiple)
                DSSelectionMark(isOn: false, kind: .multiple)
                DSSelectionMark(isOn: true)
            }
        }
        .dsScreenMargin()
    }
}

struct DSGalleryBanners: View {
    var body: some View {
        VStack(spacing: DS.Space.s) {
            DSBanner(.info, message: Text(verbatim: "Small models often get facts wrong. Check anything important."))
            DSBanner(.success, message: Text(verbatim: "Saved to memory: I live in Lindau"), onDismiss: { })
            DSBanner(
                .warning,
                title: Text(verbatim: "Waiting for Wi-Fi"),
                message: Text(verbatim: "Connect to Wi-Fi, or allow downloads over cellular in Settings.")
            )
            DSBanner(
                .error,
                message: Text(verbatim: "No answer was produced. Tap Try Again, or rephrase the question."),
                actionTitle: Text(verbatim: "Try Again"),
                action: { },
                onDismiss: { }
            )
        }
        .dsScreenMargin()
    }
}

struct DSGalleryProgress: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            DSLoadingRow(text: Text(verbatim: "Reading document..."))
            DSProgressRow(
                title: Text(verbatim: "Downloading Qwen3.5 Vision 2B"),
                detail: Text(verbatim: "213 MB of 1.8 GB · about 4 min left"),
                progress: 0.12
            ) {
                Button { } label: { Image(systemName: "pause.fill") }
                    .buttonStyle(.dsIcon(.soft))
                    .accessibilityLabel(Text("Pause"))
            }
        }
        .dsCard()
        .dsScreenMargin()
    }
}

struct DSGalleryEmptyState: View {
    var body: some View {
        DSEmptyState(
            systemImage: "waveform",
            title: Text(verbatim: "No recordings yet"),
            message: Text(verbatim: "Record a meeting, lecture or appointment. The transcript and summary are made on this device."),
            actionTitle: Text(verbatim: "Start recording"),
            action: { }
        )
    }
}

/// Every colour of the palette by name, text colours set as text on each
/// surface they may sit on.
struct DSGalleryPalette: View {
    private let surfaces: [(String, Color)] = [
        ("background", DS.Palette.background),
        ("surface", DS.Palette.surface),
        ("backgroundGrouped", DS.Palette.backgroundGrouped),
        ("surfaceGrouped", DS.Palette.surfaceGrouped),
        ("surfaceInset", DS.Palette.surfaceInset),
    ]

    private let texts: [(String, Color)] = [
        ("textPrimary", DS.Palette.textPrimary),
        ("textSecondary", DS.Palette.textSecondary),
        ("accent", DS.Palette.accent),
        ("danger", DS.Palette.danger),
        ("warning", DS.Palette.warning),
        ("success", DS.Palette.success),
        ("project", DS.Palette.project),
    ]

    private let fills: [(String, Color, Color)] = [
        ("accentFill + onFill", DS.Palette.accentFill, DS.Palette.onFill),
        ("dangerFill + onFill", DS.Palette.dangerFill, DS.Palette.onFill),
        ("accentSoft + accent", DS.Palette.accentSoft, DS.Palette.accent),
        ("dangerSoft + danger", DS.Palette.dangerSoft, DS.Palette.danger),
        ("warningSoft + warning", DS.Palette.warningSoft, DS.Palette.warning),
        ("successSoft + success", DS.Palette.successSoft, DS.Palette.success),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ForEach(Array(surfaces.enumerated()), id: \.offset) { _, surface in
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(verbatim: surface.0).font(DS.TextRole.groupHeader.font)
                        .foregroundStyle(DS.Palette.textSecondary)
                    ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                        Text(verbatim: text.0).font(DS.TextRole.detail.font).foregroundStyle(text.1)
                    }
                }
                .padding(DS.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(surface.1, in: DS.shape(DS.Radius.control))
                .overlay(DS.shape(DS.Radius.control).stroke(DS.Palette.separator, lineWidth: 0.5))
            }
            ForEach(Array(fills.enumerated()), id: \.offset) { _, fill in
                Text(verbatim: fill.0)
                    .font(DS.TextRole.bodyStrong.font)
                    .foregroundStyle(fill.2)
                    .padding(DS.Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(fill.1, in: DS.shape(DS.Radius.control))
            }
            DS.shape(DS.Radius.control)
                .fill(DS.Palette.brandGradient)
                .frame(height: DS.Size.touchTarget)
        }
        .dsScreenMargin()
    }
}

/// The curves and transitions, to try with Reduce Motion on and off.
struct DSGalleryMotion: View {
    @State private var isShown = true
    @State private var isPulsing = false
    @Environment(\.dsAnimate) private var animate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: DS.Space.l) {
            HStack(spacing: DS.Space.s) {
                Button { animate(.quick) { isShown.toggle() } } label: { Text(verbatim: "Quick") }
                    .buttonStyle(.dsSecondary(.compact))
                Button { animate(.standard) { isShown.toggle() } } label: { Text(verbatim: "Standard") }
                    .buttonStyle(.dsSecondary(.compact))
                Button { animate(.spatial) { isShown.toggle() } } label: { Text(verbatim: "Spatial") }
                    .buttonStyle(.dsSecondary(.compact))
            }
            if isShown {
                DSBanner(.success, message: Text(verbatim: "Rises in, or fades with Reduce Motion."))
                    .transition(DS.Transition.rise(reduceMotion: reduceMotion))
            }
            Circle()
                .fill(DS.Palette.brandGradient)
                .frame(width: DS.Size.hero, height: DS.Size.hero)
                .scaleEffect(isPulsing ? 1 : 0.8)
                .dsRepeatingAnimation(value: isPulsing)
                .onAppear { isPulsing = true }
        }
        .dsScreenMargin()
    }
}

// MARK: - Previews

#Preview("Palette") { ScrollView { DSGalleryPalette() } }
#Preview("Palette, dark") { ScrollView { DSGalleryPalette() }.preferredColorScheme(.dark) }
#Preview("Motion and transitions") { DSGalleryMotion() }
#Preview("Gallery") { DSGallery() }
#Preview("Gallery, dark") { DSGallery().preferredColorScheme(.dark) }
#Preview("Identity and sheet header") { DSGalleryIdentity() }
#Preview("Icon glyph") { DSGalleryGlyphs() }
#Preview("Section header, settings row, list row") { DSGalleryRows() }
#Preview("Slider") { DSGallerySliders() }
#Preview("Chip, badge, selection mark") { DSGalleryChips() }
#Preview("Banner") { DSGalleryBanners() }
#Preview("Loading and progress rows") { DSGalleryProgress() }
#Preview("Empty state") { DSGalleryEmptyState() }
#Preview("Largest text") {
    DSGallery().environment(\.dynamicTypeSize, .accessibility5)
}
#Preview("Sheet toolbar buttons") {
    NavigationStack {
        DSGalleryEmptyState()
            .navigationTitle(Text(verbatim: "Recordings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DSCloseToolbarItem { }
                DSConfirmToolbarItem("Save") { }
            }
    }
}
