//
//  DesignSystem+Buttons.swift
//  AIGoodbye
//
//  The app's buttons. Before these, a screen's main action was whatever
//  its author reached for: a system prominent button (in the periwinkle
//  accent), a hand-made tinted rectangle, a plain text link, a red
//  rectangle. The audit found the primary action of onboarding drawn
//  weaker than the Done checkmark above it.
//
//  One screen has at most one primary button. Everything else is
//  secondary, quiet or an icon button. Toolbar items stay the system's
//  (they are Liquid Glass and need no style from here).
//

import SwiftUI

/// How much room a button takes.
nonisolated enum DSButtonSize {
    /// 50 pt tall and as wide as it is allowed to be: the action at the
    /// bottom of a sheet or a card.
    case regular
    /// 44 pt tall and as wide as its label: inside a row, a banner or a bar.
    case compact
}

/// The look shared by the capsule buttons; the styles below pick colours.
private struct DSCapsuleButton: View {
    let configuration: ButtonStyleConfiguration
    let size: DSButtonSize
    let fill: Color
    let label: Color
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(DS.TextRole.sectionTitle.font)
            .multilineTextAlignment(.center)
            // A button's label is never cut: it takes the lines it
            // needs. Offered less height than that (half a short
            // screen, in a stack above a scroll view) "Diesen Chat
            // behalten" became "Diesen Chat be...".
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(isEnabled ? label : DS.Palette.textSecondary)
            .padding(.horizontal, size == .regular ? DS.Space.xl : DS.Space.l)
            .padding(.vertical, DS.Space.s)
            .frame(maxWidth: size == .regular ? .infinity : nil)
            .frame(minHeight: size == .regular ? 50 : DS.Size.touchTarget)
            .background(isEnabled ? fill : DS.Palette.surfaceInset, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(DS.Motion.quick.animation, value: configuration.isPressed)
    }
}

/// The one main action of a screen: white on the accent.
/// Usage: `Button("Download") { ... }.buttonStyle(.dsPrimary)`.
struct DSPrimaryButtonStyle: ButtonStyle {
    var size: DSButtonSize = .regular

    func makeBody(configuration: Configuration) -> some View {
        DSCapsuleButton(configuration: configuration, size: size, fill: DS.Palette.accentFill, label: DS.Palette.onFill)
    }
}

/// An action beside or below the primary one: accent text on a tint.
/// Usage: `Button("Other models") { ... }.buttonStyle(.dsSecondary)`.
struct DSSecondaryButtonStyle: ButtonStyle {
    var size: DSButtonSize = .regular

    func makeBody(configuration: Configuration) -> some View {
        DSCapsuleButton(configuration: configuration, size: size, fill: DS.Palette.accentSoft, label: DS.Palette.accent)
    }
}

/// An action that deletes or cannot be undone. Solid for the button that
/// does it (the last step, or Record's stop), tinted for the one that
/// only leads to a confirmation.
/// Usage: `Button("Delete everything") { ... }.buttonStyle(.dsDestructive)`,
/// `.buttonStyle(.dsDestructive(solid: false))`.
struct DSDestructiveButtonStyle: ButtonStyle {
    var solid = true
    var size: DSButtonSize = .regular

    func makeBody(configuration: Configuration) -> some View {
        DSCapsuleButton(
            configuration: configuration,
            size: size,
            fill: solid ? DS.Palette.dangerFill : DS.Palette.dangerSoft,
            label: solid ? DS.Palette.onFill : DS.Palette.danger
        )
    }
}

/// The way out that should not compete: "Not now", "Skip". Text in the
/// accent, with a full touch target.
/// Usage: `Button("Not now") { ... }.buttonStyle(.dsQuiet)`.
struct DSQuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietLabel(configuration: configuration)
    }

    private struct QuietLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(DS.TextRole.body.font)
                .multilineTextAlignment(.center)
                // Never cut, like the capsule buttons' labels.
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(isEnabled ? DS.Palette.accent : DS.Palette.textSecondary)
                .padding(.horizontal, DS.Space.m)
                .dsTouchTarget()
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

/// A round button that is only a symbol: close, send, add, play. Always
/// give it an `accessibilityLabel`.
/// Usage: `Button { send() } label: { Image(systemName: "arrow.up") }
///     .buttonStyle(.dsIcon(.filled))`.
struct DSIconButtonStyle: ButtonStyle {
    nonisolated enum Kind {
        /// The symbol alone, in the accent. Inside rows and banners.
        case plain
        /// The symbol on a tinted disc. A secondary action that needs a shape.
        case soft
        /// White on an accent disc. The one action of a bar: Send.
        case filled
        /// White on a red disc. Stop.
        case danger
    }

    var kind: Kind = .plain

    func makeBody(configuration: Configuration) -> some View {
        IconLabel(configuration: configuration, kind: kind)
    }

    private struct IconLabel: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        @Environment(\.isEnabled) private var isEnabled
        @ScaledMetric(relativeTo: .body) private var scaledDisc: CGFloat = 34

        /// The disc grows with the text size, but only by a third. At the
        /// largest sizes the composer's two round buttons, growing with
        /// the text, left the field room for "Messa..." (seen in the
        /// audit's `axxxl-chat-01-text-top.png`).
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
            configuration.label
                // Half the disc, so symbol and disc keep their proportion.
                .font(.system(size: disc * 0.5, weight: DS.Symbol.tile))
                .foregroundStyle(symbolColor)
                .frame(width: disc, height: disc)
                .background(discColor, in: Circle())
                .dsTouchTarget()
                .opacity(configuration.isPressed ? 0.7 : 1)
                .animation(DS.Motion.quick.animation, value: configuration.isPressed)
        }
    }
}

/// A whole row that is a button in a custom list (the side menu, search
/// results): it darkens under the finger, as a `List` row does.
/// Usage: `Button { open(chat) } label: { DSListRow(...) }.buttonStyle(.dsRow)`.
struct DSRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(
                configuration.isPressed ? DS.Palette.surface : Color.clear,
                in: DS.shape(DS.Radius.control)
            )
    }
}

extension ButtonStyle where Self == DSPrimaryButtonStyle {
    static var dsPrimary: DSPrimaryButtonStyle { DSPrimaryButtonStyle() }
    static func dsPrimary(_ size: DSButtonSize) -> DSPrimaryButtonStyle { DSPrimaryButtonStyle(size: size) }
}

extension ButtonStyle where Self == DSSecondaryButtonStyle {
    static var dsSecondary: DSSecondaryButtonStyle { DSSecondaryButtonStyle() }
    static func dsSecondary(_ size: DSButtonSize) -> DSSecondaryButtonStyle { DSSecondaryButtonStyle(size: size) }
}

extension ButtonStyle where Self == DSDestructiveButtonStyle {
    static var dsDestructive: DSDestructiveButtonStyle { DSDestructiveButtonStyle() }
    static func dsDestructive(solid: Bool = true, size: DSButtonSize = .regular) -> DSDestructiveButtonStyle {
        DSDestructiveButtonStyle(solid: solid, size: size)
    }
}

extension ButtonStyle where Self == DSQuietButtonStyle {
    static var dsQuiet: DSQuietButtonStyle { DSQuietButtonStyle() }
}

extension ButtonStyle where Self == DSIconButtonStyle {
    static var dsIcon: DSIconButtonStyle { DSIconButtonStyle() }
    static func dsIcon(_ kind: DSIconButtonStyle.Kind) -> DSIconButtonStyle { DSIconButtonStyle(kind: kind) }
}

extension ButtonStyle where Self == DSRowButtonStyle {
    static var dsRow: DSRowButtonStyle { DSRowButtonStyle() }
}

// MARK: - Previews

#Preview("Buttons") {
    ScrollView {
        VStack(spacing: DS.Space.m) {
            Button { } label: { Text(verbatim: "Download Qwen3.5 Vision 2B") }
                .buttonStyle(.dsPrimary)
            Button { } label: { Text(verbatim: "Other models for this device") }
                .buttonStyle(.dsSecondary)
            Button { } label: { Text(verbatim: "Delete everything") }
                .buttonStyle(.dsDestructive)
            Button { } label: { Text(verbatim: "Delete all recordings") }
                .buttonStyle(.dsDestructive(solid: false))
            Button { } label: { Text(verbatim: "Download") }
                .buttonStyle(.dsPrimary)
                .disabled(true)
            Button { } label: { Text(verbatim: "Not now") }
                .buttonStyle(.dsQuiet)
            HStack(spacing: DS.Space.s) {
                Button { } label: { Text(verbatim: "Try again") }
                    .buttonStyle(.dsPrimary(.compact))
                Button { } label: { Text(verbatim: "Details") }
                    .buttonStyle(.dsSecondary(.compact))
            }
            HStack(spacing: DS.Space.s) {
                Button { } label: { Image(systemName: "plus") }
                    .buttonStyle(.dsIcon)
                Button { } label: { Image(systemName: "waveform") }
                    .buttonStyle(.dsIcon(.soft))
                Button { } label: { Image(systemName: "arrow.up") }
                    .buttonStyle(.dsIcon(.filled))
                Button { } label: { Image(systemName: "stop.fill") }
                    .buttonStyle(.dsIcon(.danger))
            }
        }
        .dsScreenMargin()
        .dsReadableWidth()
    }
    .background(DS.Palette.background)
}
