//
//  DesignSystemContrastTests.swift
//  AIGoodbyeTests
//
//  The design system's colours, held to WCAG 2.1 AA in every appearance:
//  light and dark, with and without Increase Contrast, and on the lifted
//  backgrounds a sheet has in Dark Mode. "It passes contrast" is then
//  something a test says each time a value in DesignSystem+Palette.swift
//  is changed, not something somebody measured once.
//
//  Text needs 4.5:1 against what it sits on; symbols and large display
//  type need 3:1. A tinted (translucent) background is composited over
//  the surface under it before measuring.
//

import Testing
import SwiftUI
import UIKit
@testable import AIGoodbye

@MainActor
struct DesignSystemContrastTests {

    // MARK: Appearances

    struct Appearance: CustomStringConvertible, Sendable {
        let style: UIUserInterfaceStyle
        let contrast: UIAccessibilityContrast
        let level: UIUserInterfaceLevel

        var traits: UITraitCollection {
            UITraitCollection { mutable in
                mutable.userInterfaceStyle = style
                mutable.accessibilityContrast = contrast
                mutable.userInterfaceLevel = level
            }
        }

        var description: String {
            let parts = [
                style == .dark ? "dark" : "light",
                contrast == .high ? "increased contrast" : "normal contrast",
                level == .elevated ? "in a sheet" : "on a page",
            ]
            return parts.joined(separator: ", ")
        }
    }

    /// Not on the main actor: the test macro reads the arguments before
    /// it is on any actor, and the list is values only.
    nonisolated static let appearances: [Appearance] = {
        var all: [Appearance] = []
        for style in [UIUserInterfaceStyle.light, .dark] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                for level in [UIUserInterfaceLevel.base, .elevated] {
                    all.append(Appearance(style: style, contrast: contrast, level: level))
                }
            }
        }
        return all
    }()

    // MARK: Measuring

    struct RGBA {
        var red: Double
        var green: Double
        var blue: Double
        var alpha: Double

        /// This colour laid over an opaque one.
        func over(_ backdrop: RGBA) -> RGBA {
            RGBA(
                red: red * alpha + backdrop.red * (1 - alpha),
                green: green * alpha + backdrop.green * (1 - alpha),
                blue: blue * alpha + backdrop.blue * (1 - alpha),
                alpha: 1
            )
        }

        /// Relative luminance, as WCAG defines it.
        var luminance: Double {
            func linear(_ channel: Double) -> Double {
                channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
    }

    static func resolve(_ color: Color, in appearance: Appearance) -> RGBA {
        let resolved = UIColor(color).resolvedColor(with: appearance.traits)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return RGBA(red: Double(red), green: Double(green), blue: Double(blue), alpha: Double(alpha))
    }

    static func ratio(_ first: RGBA, _ second: RGBA) -> Double {
        let lighter = max(first.luminance, second.luminance)
        let darker = min(first.luminance, second.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Contrast of `foreground` on `background`, the background itself
    /// laid over `backdrop` when it is translucent.
    static func contrast(
        of foreground: Color,
        on background: Color,
        over backdrop: Color? = nil,
        in appearance: Appearance
    ) -> Double {
        var behind = resolve(background, in: appearance)
        if let backdrop {
            behind = behind.over(resolve(backdrop, in: appearance))
        }
        let front = resolve(foreground, in: appearance).over(behind)
        return ratio(front, behind)
    }

    // MARK: What is checked

    /// Every opaque surface text may sit on.
    static let surfaces: [(String, Color)] = [
        ("background", DS.Palette.background),
        ("backgroundGrouped", DS.Palette.backgroundGrouped),
        ("surface", DS.Palette.surface),
        ("surfaceGrouped", DS.Palette.surfaceGrouped),
        ("surfaceInset", DS.Palette.surfaceInset),
    ]

    /// The surfaces a tinted background may be laid over (not an inset:
    /// a tint inside a row inside a card is one layer too many).
    static let tintBackdrops: [(String, Color)] = [
        ("background", DS.Palette.background),
        ("backgroundGrouped", DS.Palette.backgroundGrouped),
        ("surface", DS.Palette.surface),
        ("surfaceGrouped", DS.Palette.surfaceGrouped),
    ]

    static let textColors: [(String, Color)] = [
        ("textPrimary", DS.Palette.textPrimary),
        ("textSecondary", DS.Palette.textSecondary),
        ("accent", DS.Palette.accent),
        ("danger", DS.Palette.danger),
        ("warning", DS.Palette.warning),
        ("success", DS.Palette.success),
    ]

    @Test("Text colours read on every surface (4.5:1)", arguments: appearances)
    func textOnSurfaces(appearance: Appearance) {
        for (textName, text) in Self.textColors {
            for (surfaceName, surface) in Self.surfaces {
                let value = Self.contrast(of: text, on: surface, in: appearance)
                #expect(value >= 4.5, "\(textName) on \(surfaceName), \(appearance): \(value)")
            }
        }
    }

    @Test("A tint's own colour and primary text read on the tint (4.5:1)", arguments: appearances)
    func textOnTints(appearance: Appearance) {
        let tints: [(String, Color, Color)] = [
            ("accent", DS.Palette.accent, DS.Palette.accentSoft),
            ("danger", DS.Palette.danger, DS.Palette.dangerSoft),
            ("warning", DS.Palette.warning, DS.Palette.warningSoft),
            ("success", DS.Palette.success, DS.Palette.successSoft),
        ]
        for (name, foreground, soft) in tints {
            for (backdropName, backdrop) in Self.tintBackdrops {
                let own = Self.contrast(of: foreground, on: soft, over: backdrop, in: appearance)
                #expect(own >= 4.5, "\(name) on its tint over \(backdropName), \(appearance): \(own)")
                let primary = Self.contrast(of: DS.Palette.textPrimary, on: soft, over: backdrop, in: appearance)
                #expect(primary >= 4.5, "textPrimary on \(name) tint over \(backdropName), \(appearance): \(primary)")
                // The dismiss cross of a banner: a symbol, not text.
                let secondary = Self.contrast(of: DS.Palette.textSecondary, on: soft, over: backdrop, in: appearance)
                #expect(secondary >= 3, "textSecondary on \(name) tint over \(backdropName), \(appearance): \(secondary)")
            }
        }
    }

    @Test("White reads on the solid fills (4.5:1)", arguments: appearances)
    func textOnFills(appearance: Appearance) {
        for (name, fill) in [("accentFill", DS.Palette.accentFill), ("dangerFill", DS.Palette.dangerFill)] {
            let value = Self.contrast(of: DS.Palette.onFill, on: fill, in: appearance)
            #expect(value >= 4.5, "white on \(name), \(appearance): \(value)")
        }
    }

    @Test("Symbols and display type are visible (3:1)", arguments: appearances)
    func symbolsOnSurfaces(appearance: Appearance) {
        let symbols: [(String, Color)] = [
            ("project", DS.Palette.project),
            ("brandBlue", DS.Palette.brandBlue),
            ("brandViolet", DS.Palette.brandViolet),
            ("brandPink", DS.Palette.brandPink),
        ]
        for (name, symbol) in symbols {
            for (surfaceName, surface) in Self.surfaces {
                let value = Self.contrast(of: symbol, on: surface, in: appearance)
                #expect(value >= 3, "\(name) on \(surfaceName), \(appearance): \(value)")
            }
        }
        // A project's folder on the warm tint its chip and tile use.
        for (backdropName, backdrop) in Self.tintBackdrops {
            let value = Self.contrast(of: DS.Palette.project, on: DS.Palette.warningSoft, over: backdrop, in: appearance)
            #expect(value >= 3, "project on its tint over \(backdropName), \(appearance): \(value)")
        }
    }

    @Test("The measurements themselves: black on white is 21:1")
    func measuring() {
        let light = Self.appearances[0]
        #expect(abs(Self.contrast(of: .black, on: .white, in: light) - 21) < 0.01)
        // The appearances really are different ones: a palette colour
        // resolves to its dark value in a dark appearance.
        let dark = Self.appearances.first { $0.style == .dark && $0.contrast == .normal && $0.level == .base }!
        #expect(Self.resolve(DS.Palette.accent, in: light).luminance < 0.2)
        #expect(Self.resolve(DS.Palette.accent, in: dark).luminance > 0.4)
        // Black on an iPhone; the Mac's window background is #1E1E1E.
        #expect(Self.resolve(DS.Palette.background, in: dark).luminance < 0.02)
        // What the palette replaces, so the reason stays on record: white
        // on the system blue of the old message bubble is under 4.5:1.
        let systemBlue = Self.contrast(of: .white, on: Color(uiColor: .systemBlue), in: light)
        #expect(systemBlue < 4.5)
        let systemSecondary = Self.contrast(of: Color(uiColor: .secondaryLabel), on: Color(uiColor: .systemBackground), in: light)
        #expect(systemSecondary < 4.5)
    }

    // MARK: Tokens

    @Test("The type roles are a closed set, each with its colour")
    func typeRoles() {
        // Adding a role is a design decision: it changes this number.
        #expect(DS.TextRole.allCases.count == 11)
        #expect(DS.TextRole.detail.color == DS.Palette.textSecondary)
        #expect(DS.TextRole.body.color == DS.Palette.textPrimary)
    }

    @Test("Reduce Motion stops loops and takes the spring out of travel")
    func motion() {
        #expect(DS.Motion.ambient.animation(reduceMotion: true) == nil)
        #expect(DS.Motion.ambient.animation(reduceMotion: false) != nil)
        #expect(DS.Motion.spatial.animation(reduceMotion: true) == .easeInOut(duration: 0.2))
        #expect(DS.Motion.spatial.animation(reduceMotion: false) == DS.Motion.spatial.animation)
        #expect(DS.Motion.quick.animation(reduceMotion: true) == DS.Motion.quick.animation)
    }

    @Test("Spacing is on the 4 pt grid and the touch target is 44 pt")
    func spacing() {
        let scale = [DS.Space.xs, DS.Space.s, DS.Space.m, DS.Space.l, DS.Space.xl, DS.Space.xxl, DS.Space.xxxl]
        for value in scale {
            #expect(value.truncatingRemainder(dividingBy: 4) == 0)
        }
        #expect(scale == scale.sorted())
        #expect(DS.Size.touchTarget == 44)
    }
}
