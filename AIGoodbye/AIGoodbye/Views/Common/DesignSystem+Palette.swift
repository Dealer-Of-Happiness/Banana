//
//  DesignSystem+Palette.swift
//  AIGoodbye
//
//  The app's colours, by what they are for. Every one has a light and a
//  dark value, and a stronger pair for Increase Contrast.
//
//  Where they come from: the icon is "Ai goodbye" in neon on black, violet
//  running to pink and blue. Until 4.0 the interface carried none of that:
//  it was system blue (and, for bordered buttons, a periwinkle accent that
//  was a third blue beside it). The accent here is the icon's violet, deep
//  enough in light mode to read as text; the full neon gradient is kept
//  for the few places that are the app's signature (see `brandGradient`).
//
//  What they have to pass (WCAG 2.1 AA), checked for every pair by
//  DesignSystemContrastTests:
//  - text colours on every surface they are allowed on: 4.5:1
//  - icons and the edges of controls: 3:1
//  - white on the solid fills (accent, danger): 4.5:1
//
//  The system's own colours were measured and, where they fail, replaced:
//  white on systemBlue is 4.0:1, secondaryLabel on white 3.4:1, the
//  system orange, green and yellow on white about 2:1.
//

import SwiftUI
import UIKit

extension DS {
    /// Semantic colours. Usage: `.foregroundStyle(DS.Palette.textSecondary)`,
    /// `.background(DS.Palette.surface)`.
    nonisolated enum Palette {

        // MARK: Brand

        /// The app's tint: links, selected states, icons that can be
        /// tapped. Readable as text on every surface.
        static let accent = dynamic(
            light: 0x5B43E6, dark: 0xB8ACFF,
            lightHighContrast: 0x4330C4, darkHighContrast: 0xD2CAFF
        )

        /// A solid fill that carries white text: the primary button, the
        /// user's message bubble.
        static let accentFill = dynamic(
            light: 0x5B43E6, dark: 0x6A55F0,
            lightHighContrast: 0x4330C4, darkHighContrast: 0x5B46E0
        )

        /// Text and symbols on `accentFill` and `dangerFill`.
        static let onFill = Color.white

        /// A tinted background behind accent-coloured text or symbols:
        /// the secondary button, a selected row, an info banner.
        static let accentSoft = dynamic(
            light: 0x5B43E6, dark: 0xB8ACFF,
            lightHighContrast: 0x4330C4, darkHighContrast: 0xD2CAFF,
            lightAlpha: 0.10, darkAlpha: 0.16
        )

        /// The three stops of the icon's neon, left to right. Decoration
        /// only, on large shapes and display-size text: the wordmark, the
        /// hero of the empty chat, the voice ring.
        static let brandBlue = dynamic(light: 0x3B6BFF, dark: 0x5C9DFF)
        static let brandViolet = dynamic(light: 0x6E4BFF, dark: 0x9B7BFF)
        static let brandPink = dynamic(light: 0xD63BC0, dark: 0xFF6BE1)

        /// The neon as a gradient. Usage:
        /// `Text("AiGoodbye").foregroundStyle(DS.Palette.brandGradient)`.
        static var brandGradient: LinearGradient {
            LinearGradient(
                colors: [brandBlue, brandViolet, brandPink],
                startPoint: .leading,
                endPoint: .trailing
            )
        }

        // MARK: Surfaces

        /// Behind a plain screen: the chat, the side menu.
        static let background = Color(uiColor: .systemBackground)
        /// Behind a form or a screen made of cards.
        static let backgroundGrouped = Color(uiColor: .systemGroupedBackground)
        /// A card, a row with a background or the assistant's bubble on `background`.
        static let surface = DeviceCapability.isMac
            ? dynamic(light: 0xF0F0F2, dark: 0x2C2C2E)
            : Color(uiColor: .secondarySystemBackground)
        /// A card on `backgroundGrouped` (the colour of the system's form sections).
        static let surfaceGrouped = DeviceCapability.isMac
            ? dynamic(light: 0xFFFFFF, dark: 0x2C2C2E)
            : Color(uiColor: .secondarySystemGroupedBackground)
        /// Something set into a surface: a text field, a code block, a
        /// row inside a card.
        ///
        /// On a Mac the three surfaces have values of their own. The
        /// system's are made for the Mac's own controls and sit much
        /// further from the window's background: its inset grey is
        /// #D5D5D5 in Light Mode and #464646 in Dark Mode, darker still
        /// with Increase Contrast, and secondary text measured 4.0:1 on
        /// it, the accent 3.3:1, the brand colours under 2:1. These keep
        /// the steps an iPhone has (a card a shade off the background, an
        /// inset a shade off the card) on the Mac's lighter dark
        /// background, and pass the same contrast tests there.
        static let surfaceInset = DeviceCapability.isMac
            ? dynamic(light: 0xE6E6EA, dark: 0x3A3A3C)
            : Color(uiColor: .tertiarySystemGroupedBackground)
        /// Hairlines.
        static let separator = Color(uiColor: .separator)

        // MARK: Text

        /// What people read.
        static let textPrimary = Color(uiColor: .label)

        /// Supporting text: second lines, footers, timestamps. Darker than
        /// the system's secondary label, which measures 3.4:1 on white.
        static let textSecondary = dynamic(
            light: 0x636369, dark: 0xA9A9B2,
            lightHighContrast: 0x4A4A50, darkHighContrast: 0xC9C9D1
        )

        /// A placeholder in a field, and controls that are switched off.
        /// Not for anything that has to be read.
        static let textPlaceholder = Color(uiColor: .placeholderText)

        // MARK: Status

        /// Destructive actions and errors, as text or symbol.
        static let danger = dynamic(
            light: 0xB3140D, dark: 0xFF8F86,
            lightHighContrast: 0x940D08, darkHighContrast: 0xFFA59E
        )
        /// A solid fill under white text, in both appearances: the
        /// system's red is a light coral in Dark Mode.
        static let dangerFill = dynamic(
            light: 0xB3140D, dark: 0xB3140D,
            lightHighContrast: 0x940D08, darkHighContrast: 0x940D08
        )
        static let dangerSoft = dynamic(
            light: 0xB3140D, dark: 0xFF8F86,
            lightHighContrast: 0x940D08, darkHighContrast: 0xFFA59E,
            lightAlpha: 0.10, darkAlpha: 0.16
        )

        /// Something needs attention but nothing is lost: a stalled
        /// download, a model that may get facts wrong.
        static let warning = dynamic(
            light: 0x8A4B00, dark: 0xFFB340,
            lightHighContrast: 0x6B3A00, darkHighContrast: 0xFFC870
        )
        static let warningSoft = dynamic(
            light: 0xC76A00, dark: 0xFFB340,
            lightHighContrast: 0x8A4B00, darkHighContrast: 0xFFC870,
            lightAlpha: 0.12, darkAlpha: 0.16
        )

        /// Done, saved, switched on.
        static let success = dynamic(
            light: 0x1B6E2D, dark: 0x4CD964,
            lightHighContrast: 0x145422, darkHighContrast: 0x7BE58D
        )
        static let successSoft = dynamic(
            light: 0x1F8A3B, dark: 0x4CD964,
            lightHighContrast: 0x1B6E2D, darkHighContrast: 0x7BE58D,
            lightAlpha: 0.12, darkAlpha: 0.16
        )

        // MARK: Things with a colour of their own

        /// A project's folder symbol. The system yellow is 1.5:1 on white.
        static let project = dynamic(
            light: 0xA86A00, dark: 0xFFD60A,
            lightHighContrast: 0x855400, darkHighContrast: 0xFFE14D
        )

        /// The user's message bubble, and the text on it.
        static let bubbleUser = accentFill
        static let onBubbleUser = onFill
        /// The assistant's message bubble; its text is `textPrimary`.
        static let bubbleAssistant = surface

        /// Recording in progress: the record button and the live dot.
        static let recording = dangerFill

        // MARK: Building

        /// One colour with a value per appearance. The high-contrast pair
        /// is used with Increase Contrast; when it is left out the normal
        /// pair is used there too.
        static func dynamic(
            light: UInt32,
            dark: UInt32,
            lightHighContrast: UInt32? = nil,
            darkHighContrast: UInt32? = nil,
            lightAlpha: CGFloat = 1,
            darkAlpha: CGFloat = 1
        ) -> Color {
            Color(uiColor: UIColor { traits in
                let isDark = traits.userInterfaceStyle == .dark
                let isHighContrast = traits.accessibilityContrast == .high
                let hex: UInt32
                if isDark {
                    hex = isHighContrast ? (darkHighContrast ?? dark) : dark
                } else {
                    hex = isHighContrast ? (lightHighContrast ?? light) : light
                }
                return UIColor(
                    red: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: isDark ? darkAlpha : lightAlpha
                )
            })
        }
    }
}
