//
//  DesignSystem+Modifiers.swift
//  AIGoodbye
//
//  The view modifiers of the design system: type roles, cards, glass,
//  touch targets, readable widths, elevation, and animation that follows
//  Reduce Motion without every call site having to remember it.
//

import SwiftUI

// MARK: - Type

extension View {
    /// Sets text in one of the type roles: its Dynamic Type style and its
    /// colour. Usage: `Text("Projects").dsText(.groupHeader)`.
    func dsText(_ role: DS.TextRole) -> some View {
        modifier(DSTextRoleStyle(role: role))
    }
}

/// The role's font and colour. On a Mac the font follows the window's
/// text size (View > Bigger and Smaller, `MacTextSize`); on iPhone and
/// iPad the scale is always 1 and the role's own Dynamic Type style is
/// used, as before.
private struct DSTextRoleStyle: ViewModifier {
    let role: DS.TextRole
    @Environment(\.macTextScale) private var macTextScale

    func body(content: Content) -> some View {
        content.font(role.font(macTextScale: macTextScale)).foregroundStyle(role.color)
    }
}

// MARK: - Surfaces

/// What a card sits on, which decides its own colour.
nonisolated enum DSCardStyle {
    /// On a plain screen (`DS.Palette.background`).
    case plain
    /// On a grouped screen or inside a form (`DS.Palette.backgroundGrouped`).
    case grouped
    /// Inside another card.
    case inset
    /// Tinted with the accent: something selected or suggested.
    case accent

    var fill: Color {
        switch self {
        case .plain: return DS.Palette.surface
        case .grouped: return DS.Palette.surfaceGrouped
        case .inset: return DS.Palette.surfaceInset
        case .accent: return DS.Palette.accentSoft
        }
    }
}

extension View {
    /// Gives the view a card's padding, colour and corners. Usage:
    /// `VStack { ... }.dsCard()` on a plain screen, `.dsCard(.grouped)` on
    /// a grouped one.
    func dsCard(_ style: DSCardStyle = .plain, padding: CGFloat = DS.Space.l) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.fill, in: DS.shape(DS.Radius.card))
    }

    /// Liquid Glass behind a control that floats over content: the
    /// composer, a "jump to latest" pill, a floating action. Not for
    /// content itself, and never glass on glass. The system thins it out
    /// for Reduce Transparency. Usage:
    /// `HStack { ... }.dsGlass(in: DS.shape(DS.Radius.panel))`.
    func dsGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        glassEffect(.regular.interactive(interactive), in: shape)
    }

    /// A capsule of Liquid Glass. Usage: `Label("Jump to latest", ...).dsGlass()`.
    func dsGlass(interactive: Bool = false) -> some View {
        glassEffect(.regular.interactive(interactive), in: Capsule())
    }

    /// A shadow for one of the elevation levels. Usage:
    /// `ChatDragPreview(...).dsElevation(.raised)`.
    func dsElevation(_ level: DS.Elevation) -> some View {
        shadow(color: .black.opacity(level.opacity), radius: level.radius, x: 0, y: level.yOffset)
    }
}

// MARK: - Layout

extension View {
    /// Makes the tappable area at least 44 by 44 pt without changing how
    /// the control looks. Usage: `Image(systemName: "xmark").dsTouchTarget()`
    /// inside a button's label.
    func dsTouchTarget() -> some View {
        self
            .frame(minWidth: DS.Size.touchTarget, minHeight: DS.Size.touchTarget)
            .contentShape(Rectangle())
    }

    /// Caps the width and centres the content, so a form or an empty
    /// state is a comfortable column on an iPad and in landscape rather
    /// than a line 1000 pt long. Usage:
    /// `VStack { ... }.dsReadableWidth()`, or `.dsReadableWidth(DS.Size.chatWidth)`.
    func dsReadableWidth(_ width: CGFloat = DS.Size.readableWidth) -> some View {
        self
            .frame(maxWidth: width)
            .frame(maxWidth: .infinity)
    }

    /// The screen margin: 16 pt at the sides. Usage: `.dsScreenMargin()`
    /// on the content of a scroll view that is not a `List` or `Form`.
    func dsScreenMargin() -> some View {
        padding(.horizontal, DS.Space.l)
    }
}

// MARK: - Motion

/// Runs a change with one of the design system's animations, as allowed
/// by Reduce Motion. Read it from the environment:
///
///     @Environment(\.dsAnimate) private var animate
///     ...
///     animate(.standard) { viewModel.errorBanner = nil }
///
/// It replaces a bare `withAnimation { }`, which animates whatever the
/// user's setting is.
struct DSAnimator {
    let reduceMotion: Bool

    func callAsFunction(_ motion: DS.Motion = .standard, _ body: () -> Void) {
        withAnimation(motion.animation(reduceMotion: reduceMotion), body)
    }
}

extension EnvironmentValues {
    /// See `DSAnimator`.
    var dsAnimate: DSAnimator {
        DSAnimator(reduceMotion: accessibilityReduceMotion)
    }
}

private struct DSAnimationModifier<Value: Equatable>: ViewModifier {
    let motion: DS.Motion
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(motion.animation(reduceMotion: reduceMotion), value: value)
    }
}

private struct DSRepeatingAnimationModifier<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(
            reduceMotion ? nil : DS.Motion.ambient.animation.repeatForever(autoreverses: true),
            value: value
        )
    }
}

extension View {
    /// Animates changes of `value` with one of the design system's
    /// curves, as allowed by Reduce Motion. Usage:
    /// `.dsAnimation(.quick, value: isDropTarget)`.
    func dsAnimation<Value: Equatable>(_ motion: DS.Motion = .standard, value: Value) -> some View {
        modifier(DSAnimationModifier(motion: motion, value: value))
    }

    /// A loop that goes back and forth for as long as the view is there
    /// (typing dots, a listening ring), and stands still with Reduce
    /// Motion. Usage: `.dsRepeatingAnimation(value: isPulsing)`, with
    /// `isPulsing` set to true in `onAppear`.
    func dsRepeatingAnimation<Value: Equatable>(value: Value) -> some View {
        modifier(DSRepeatingAnimationModifier(value: value))
    }
}

// MARK: - Previews

#Preview("Type roles") {
    ScrollView {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(verbatim: "Display").dsText(.display)
            Text(verbatim: "Title").dsText(.title)
            Text(verbatim: "Section title").dsText(.sectionTitle)
            Text(verbatim: "Body: what people read.").dsText(.body)
            Text(verbatim: "Body strong").dsText(.bodyStrong)
            Text(verbatim: "Detail: the second line of a row.").dsText(.detail)
            Text(verbatim: "Support: help under a control.").dsText(.support)
            Text(verbatim: "Group header").dsText(.groupHeader)
            Text(verbatim: "Meta · 9:41").dsText(.meta)
            Text(verbatim: "BADGE").dsText(.badge)
            Text(verbatim: "let code = true").dsText(.code)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsScreenMargin()
    }
}

#Preview("Cards, glass, elevation") {
    ScrollView {
        VStack(spacing: DS.Space.l) {
            Text(verbatim: "A card on a plain screen").dsText(.body).dsCard()
            Text(verbatim: "A card inside a card").dsText(.body).dsCard(.inset).dsCard()
            Text(verbatim: "A suggested card").dsText(.body).dsCard(.accent)
            Label { Text(verbatim: "Jump to latest") } icon: { Image(systemName: "arrow.down") }
                .padding(.horizontal, DS.Space.l)
                .frame(minHeight: DS.Size.touchTarget)
                .dsGlass()
            Text(verbatim: "Raised").dsText(.body).dsCard().dsElevation(.raised)
            Text(verbatim: "Floating").dsText(.body).dsCard().dsElevation(.floating)
        }
        .dsScreenMargin()
        .dsReadableWidth()
    }
    .background(DS.Palette.background)
}
