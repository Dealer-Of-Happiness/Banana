//
//  DesignSystem+IconGlyph.swift
//  AIGoodbye
//
//  An addition of the chat's polish pass (package A) to the design
//  system: the round icon button's look for controls that are not a
//  `Button`.
//

import SwiftUI

/// The look of `.buttonStyle(.dsIcon(...))` for a control that takes no
/// button style: the label of a `Menu` (the composer's tools menu), a
/// `PhotosPicker` or a `ShareLink`. A custom button style is not applied
/// to those, and each place drew its own disc. The same sizes and
/// colours as `DSIconButtonStyle`, the 44 pt target included; dimmed with
/// the control when it is disabled. Always give the control an
/// `accessibilityLabel`.
/// Usage: `Menu { ... } label: { DSIconGlyph("plus") }`,
/// `DSIconGlyph("square.and.arrow.up", kind: .soft)`.
struct DSIconGlyph: View {
    let systemName: String
    var kind: DSIconButtonStyle.Kind = .plain
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var scaledDisc: CGFloat = 34

    init(_ systemName: String, kind: DSIconButtonStyle.Kind = .plain) {
        self.systemName = systemName
        self.kind = kind
    }

    /// As in `DSIconButtonStyle`: larger with the text, by a third at most.
    private var disc: CGFloat {
        min(scaledDisc, 46)
    }

    private var symbolColor: Color {
        guard isEnabled else { return DS.Palette.textSecondary }
        switch kind {
        case .plain, .soft: return DS.Palette.accent
        case .filled, .danger: return DS.Palette.onFill
        }
    }

    private var discColor: Color {
        guard isEnabled else { return kind == .plain ? .clear : DS.Palette.surfaceInset }
        switch kind {
        case .plain: return .clear
        case .soft: return DS.Palette.accentSoft
        case .filled: return DS.Palette.accentFill
        case .danger: return DS.Palette.dangerFill
        }
    }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: disc * 0.5, weight: DS.Symbol.tile))
            .foregroundStyle(symbolColor)
            .frame(width: disc, height: disc)
            .background(discColor, in: Circle())
            .dsTouchTarget()
    }
}

#Preview("Icon glyphs") {
    HStack(spacing: DS.Space.s) {
        Menu {
            Button { } label: { Text(verbatim: "Photo Library") }
        } label: {
            DSIconGlyph("plus")
        }
        DSIconGlyph("waveform", kind: .soft)
        DSIconGlyph("arrow.up", kind: .filled)
        DSIconGlyph("stop.fill", kind: .danger)
        DSIconGlyph("plus").disabled(true)
    }
    .padding(DS.Space.l)
}
