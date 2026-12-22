//
//  DesignSystem.swift
//  AIGoodbye
//
//  The app's design system: the one place where spacing, corner radii,
//  type, icon sizes, elevation and motion are decided. Colour is in
//  DesignSystem+Palette.swift, the view modifiers in
//  DesignSystem+Modifiers.swift, buttons in DesignSystem+Buttons.swift and
//  the reusable views in DesignSystem+Components.swift.
//
//  Why it exists: by 4.0 the screens had grown one at a time. The audit
//  (docs-internal/DESIGN_AUDIT.md) counted seven corner radii, thirty
//  paddings, three blues on one screen and five different empty states.
//  None of it was wrong on its own; together the app looked assembled
//  rather than designed. Everything here is a small, closed set: a screen
//  picks from it and never writes a literal number or a system colour.
//
//  How to use it is in docs-internal/DESIGN_GUIDE.md.
//

import SwiftUI

/// Namespace of the design tokens: `DS.Space.l`, `DS.Radius.card`,
/// `DS.Palette.accent`, `DS.Motion.standard`.
nonisolated enum DS {

    // MARK: - Spacing

    /// The spacing scale, on a 4 pt grid. Usage: `.padding(DS.Space.l)`,
    /// `VStack(spacing: DS.Space.s)`.
    nonisolated enum Space {
        /// 2 pt. A title and the subtitle right under it.
        static let xxs: CGFloat = 2
        /// 4 pt. An icon and the text it belongs to in a chip.
        static let xs: CGFloat = 4
        /// 8 pt. Between related items: rows of a stack, chips in a line.
        static let s: CGFloat = 8
        /// 12 pt. Inside small containers: a chip's, banner's or bubble's padding.
        static let m: CGFloat = 12
        /// 16 pt. The screen margin, and a card's padding.
        static let l: CGFloat = 16
        /// 24 pt. Between groups that are about different things.
        static let xl: CGFloat = 24
        /// 32 pt. Around a hero: an empty state, a sheet's header.
        static let xxl: CGFloat = 32
        /// 48 pt. Above the first element of a sparse, centred screen.
        static let xxxl: CGFloat = 48
    }

    // MARK: - Corner radii

    /// Corner radii, always with the continuous (squircle) curve; use
    /// `DS.shape(_:)` instead of writing `RoundedRectangle` by hand.
    /// Buttons and chips are capsules, as the system's are since iOS 26.
    nonisolated enum Radius {
        /// 8 pt. Thumbnails, code blocks, icon tiles.
        static let small: CGFloat = 8
        /// 12 pt. Rows with a background, banners, text fields.
        static let control: CGFloat = 12
        /// 20 pt. Cards and message bubbles.
        static let card: CGFloat = 20
        /// 26 pt. Large panels: the composer, hero cards; the radius of the
        /// system's grouped list sections, so custom cards sit well beside them.
        static let panel: CGFloat = 26
    }

    /// A continuous rounded rectangle of one of the radii.
    /// Usage: `.background(DS.Palette.surface, in: DS.shape(DS.Radius.card))`.
    static func shape(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    // MARK: - Sizes

    /// Fixed sizes. The icon sizes are the size at the default text size;
    /// the components scale them with Dynamic Type (`@ScaledMetric`).
    nonisolated enum Size {
        /// 44 pt: the smallest thing a finger is asked to hit. See `dsTouchTarget()`.
        static let touchTarget: CGFloat = 44
        /// 24 pt: the width of the icon column of a plain row.
        static let rowIcon: CGFloat = 24
        /// 30 pt: the coloured tile behind a settings row's symbol.
        static let iconTile: CGFloat = 30
        /// 44 pt: the tile of a feature row or card.
        static let featureTile: CGFloat = 44
        /// 56 pt: the symbol of an empty state or a sheet's header.
        static let hero: CGFloat = 56
        /// 640 pt: the widest a form, an empty state or a sheet's text gets.
        static let readableWidth: CGFloat = 640
        /// 760 pt: the widest the chat's column gets (transcript and composer).
        static let chatWidth: CGFloat = 760
    }

    // MARK: - Typography

    /// The type roles. Each maps to a Dynamic Type text style, so all of
    /// them scale; none is a fixed point size. A role also carries its
    /// colour, so "secondary text" is one decision, not two.
    /// Usage: `Text("Models").dsText(.sectionTitle)`.
    nonisolated enum TextRole: CaseIterable {
        /// Large Title, bold. Once per flow at most: the first-run screen.
        case display
        /// Title 2, bold. The headline of a sheet's header or an empty state.
        case title
        /// Headline. A card's or section's title; a button's label.
        case sectionTitle
        /// Body. What people read: messages, descriptions, row titles.
        case body
        /// Body, semibold. The one emphasised line in a row or bubble.
        case bodyStrong
        /// Subheadline, secondary colour. The second line of a row, a
        /// banner's text, a card's description.
        case detail
        /// Footnote, secondary colour. Help under a control, a section's
        /// footer. The smallest size a sentence is set in.
        case support
        /// Footnote, semibold, secondary colour. The header above a group
        /// in a custom list ("Projects", "Today").
        case groupHeader
        /// Caption, secondary colour. A timestamp, a count, a file size.
        /// Never a sentence, never an instruction.
        case meta
        /// Caption 2, semibold. The text of a badge or a tag. Nothing else.
        case badge
        /// Callout, monospaced. Code and identifiers.
        case code

        var font: Font {
            switch self {
            case .display: return .largeTitle.bold()
            case .title: return .title2.bold()
            case .sectionTitle: return .headline
            case .body: return .body
            case .bodyStrong: return .body.weight(.semibold)
            case .detail: return .subheadline
            case .support: return .footnote
            case .groupHeader: return .footnote.weight(.semibold)
            case .meta: return .caption
            case .badge: return .caption2.weight(.semibold)
            case .code: return .system(.callout, design: .monospaced)
            }
        }

        /// The role's font in a Mac window whose text size was changed
        /// (`MacTextSize`): the same style, that many times larger. At a
        /// scale of 1, which is every iPhone and iPad, `font` itself.
        func font(macTextScale scale: CGFloat) -> Font {
            let scaled: Font?
            switch self {
            case .display: scaled = MacTextSize.font(.largeTitle, scale: scale, weight: .bold)
            case .title: scaled = MacTextSize.font(.title2, scale: scale, weight: .bold)
            case .sectionTitle: scaled = MacTextSize.font(.headline, scale: scale)
            case .body: scaled = MacTextSize.font(.body, scale: scale)
            case .bodyStrong: scaled = MacTextSize.font(.body, scale: scale, weight: .semibold)
            case .detail: scaled = MacTextSize.font(.subheadline, scale: scale)
            case .support: scaled = MacTextSize.font(.footnote, scale: scale)
            case .groupHeader: scaled = MacTextSize.font(.footnote, scale: scale, weight: .semibold)
            case .meta: scaled = MacTextSize.font(.caption1, scale: scale)
            case .badge: scaled = MacTextSize.font(.caption2, scale: scale, weight: .semibold)
            case .code: scaled = MacTextSize.font(.callout, scale: scale, design: .monospaced)
            }
            return scaled ?? font
        }

        /// The colour the role is set in when nothing else decides
        /// (a button's label takes its colour from the button).
        var color: Color {
            switch self {
            case .display, .title, .sectionTitle, .body, .bodyStrong, .code, .badge:
                return DS.Palette.textPrimary
            case .detail, .support, .groupHeader, .meta:
                return DS.Palette.textSecondary
            }
        }
    }

    // MARK: - Symbols

    /// SF Symbols: one weight per place, so a row of icons looks drawn by
    /// one hand. Usage: `Image(systemName: "gear").fontWeight(DS.Symbol.row)`.
    nonisolated enum Symbol {
        /// In a row or beside text: regular, at the text's own size.
        static let row: Font.Weight = .regular
        /// Inside a tile or a filled button: semibold reads at small sizes.
        static let tile: Font.Weight = .semibold
        /// The large symbol of an empty state or header: light strokes do
        /// not shout at 56 pt.
        static let hero: Font.Weight = .regular
        /// A chevron or other accessory: small and quiet.
        static let accessory: Font.Weight = .semibold
    }

    // MARK: - Elevation

    /// How far a surface is lifted off what is behind it. Shadows are
    /// rare in this app: most separation is by surface colour, and glass
    /// (`dsGlass`) brings its own. Usage: `.dsElevation(.raised)`.
    nonisolated enum Elevation {
        /// On the page: no shadow.
        case flat
        /// A card that can be picked up: a drag preview, a selected thumbnail.
        case raised
        /// Over other content: a floating button, a toast.
        case floating

        var radius: CGFloat {
            switch self {
            case .flat: return 0
            case .raised: return 6
            case .floating: return 18
            }
        }

        var yOffset: CGFloat {
            switch self {
            case .flat: return 0
            case .raised: return 2
            case .floating: return 8
            }
        }

        var opacity: Double {
            switch self {
            case .flat: return 0
            case .raised: return 0.10
            case .floating: return 0.16
            }
        }
    }

    // MARK: - Motion

    /// Durations and curves, and what becomes of them with Reduce Motion.
    /// Usage: `.dsAnimation(.standard, value: isExpanded)`, or
    /// `@Environment(\.dsAnimate) var animate` and `animate(.quick) { banner = nil }`.
    nonisolated enum Motion {
        /// 0.15 s ease-out. A press, a highlight, a chip appearing.
        case quick
        /// 0.25 s ease-in-out. A row expanding, a banner coming or going.
        case standard
        /// A spring (0.35 s, no bounce to speak of). Things that travel:
        /// the drawer, a panel sliding in.
        case spatial
        /// 0.6 s ease-in-out, for loops that repeat: typing dots, the
        /// listening ring.
        case ambient

        /// The curve when motion is fine.
        var animation: Animation {
            switch self {
            case .quick: return .easeOut(duration: 0.15)
            case .standard: return .easeInOut(duration: 0.25)
            case .spatial: return .spring(response: 0.35, dampingFraction: 0.86)
            case .ambient: return .easeInOut(duration: 0.6)
            }
        }

        /// The curve to use, given the Reduce Motion setting. Quick and
        /// standard changes stay (pair them with `DS.Transition`, which
        /// turns movement into a fade); travel becomes a short fade-length
        /// ease with no spring; loops stop.
        func animation(reduceMotion: Bool) -> Animation? {
            guard reduceMotion else { return animation }
            switch self {
            case .quick, .standard: return animation
            case .spatial: return .easeInOut(duration: 0.2)
            case .ambient: return nil
            }
        }
    }

    /// Transitions that know about Reduce Motion: with it on, each is a
    /// plain fade. Usage:
    /// `.transition(DS.Transition.rise(reduceMotion: reduceMotion))`.
    nonisolated enum Transition {
        /// Up from the bottom edge with a fade: a banner, a chip above the composer.
        static func rise(reduceMotion: Bool) -> AnyTransition {
            reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
        }

        /// Grows a little while fading in: a badge, a suggestion row.
        static func pop(reduceMotion: Bool) -> AnyTransition {
            reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity)
        }

        /// A fade, whatever the setting. For content that swaps in place.
        static var fade: AnyTransition { .opacity }
    }
}
