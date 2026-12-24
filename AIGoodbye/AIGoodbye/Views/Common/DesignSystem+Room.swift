//
//  DesignSystem+Room.swift
//  AIGoodbye
//
//  How much room a layout has for its words.
//
//  Until 4.0.1 a layout asked one question before it put two things side
//  by side: is the text at an accessibility size? That left out the
//  people the question was for. An iPhone SE with Display Zoom set to
//  Larger Text is 320 points wide, and with the text at the largest
//  ordinary size (not an "accessibility" one) every side-by-side layout
//  stayed as it was: cards 138 points wide that broke "Umgebung
//  beschreiben" into four pieces, a row title cut to "Netzwerkanfr...".
//
//  Room is width measured in text: the window's width divided by how
//  much larger than the default the text is. A layout is tight when that
//  is under 300 points, and at every accessibility size, as before.
//
//      375 pt wide, default text      375   roomy
//      320 pt wide, default text      320   roomy
//      320 pt wide, one size larger   286   tight
//      375 pt wide, largest ordinary  277   tight
//      430 pt wide, largest ordinary  318   roomy
//
//  Usage: `@DSRoom private var room`, then `room.isTight` where the code
//  used to ask `dynamicTypeSize.isAccessibilitySize` to decide between
//  beside and under. The root view measures the window once
//  (`.dsMeasuresRoom()`), and sheets and covers inherit it.
//

import SwiftUI

extension DS {
    /// The room a layout has: the window's width and the text size.
    nonisolated struct Room: Equatable, Sendable {
        var width: CGFloat
        var textSize: DynamicTypeSize

        /// Under this many points of default-size text, things that sit
        /// side by side go one under the other.
        static let tightBelow: CGFloat = 300

        /// The size of body text at a Dynamic Type size, in points (the
        /// system's table).
        static func bodyPointSize(_ size: DynamicTypeSize) -> CGFloat {
            switch size {
            case .xSmall: return 14
            case .small: return 15
            case .medium: return 16
            case .large: return 17
            case .xLarge: return 19
            case .xxLarge: return 21
            case .xxxLarge: return 23
            case .accessibility1: return 28
            case .accessibility2: return 33
            case .accessibility3: return 40
            case .accessibility4: return 47
            case .accessibility5: return 53
            @unknown default: return 17
            }
        }

        /// How much larger than the default the text is: 1 at the
        /// default size, 1.35 at the largest ordinary one.
        var textScale: CGFloat {
            Self.bodyPointSize(textSize) / Self.bodyPointSize(.large)
        }

        /// The width in points of default-size text.
        var widthInText: CGFloat {
            width / textScale
        }

        /// Side by side no longer works: a value goes under its title, a
        /// switch under its label, cards one to a row.
        var isTight: Bool {
            textSize.isAccessibilitySize || widthInText < Self.tightBelow
        }

        /// Whether `count` columns with `spacing` between them, inside
        /// `margins` on both sides together, are each at least
        /// `minimum` points of default-size text wide.
        func fits(columns count: Int, minimum: CGFloat, spacing: CGFloat, margins: CGFloat) -> Bool {
            guard count > 0 else { return false }
            let column = (width - margins - spacing * CGFloat(count - 1)) / CGFloat(count)
            return column / textScale >= minimum
        }
    }
}

extension EnvironmentValues {
    /// The window's width, measured at the root (`dsMeasuresRoom`).
    /// Unlimited where nothing measured it (previews, a view drawn in a
    /// test): a layout there is tight at the accessibility sizes only,
    /// as it always was.
    @Entry var dsWindowWidth: CGFloat = .infinity
}

/// The room the view has. Usage: `@DSRoom private var room`.
@propertyWrapper
struct DSRoom: DynamicProperty {
    @Environment(\.dsWindowWidth) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    var wrappedValue: DS.Room {
        DS.Room(width: width, textSize: textSize)
    }
}

private struct DSRoomMeasure: ViewModifier {
    @State private var width: CGFloat = .infinity

    func body(content: Content) -> some View {
        content
            .environment(\.dsWindowWidth, width)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { measured in
                // Whole points: a width that changes by a fraction while
                // a window is dragged should not lay everything out again.
                let rounded = measured.rounded()
                if rounded > 0, rounded != width { width = rounded }
            }
    }
}

extension View {
    /// Measures the window for `@DSRoom`. Once, on the app's root view.
    func dsMeasuresRoom() -> some View {
        modifier(DSRoomMeasure())
    }
}

// MARK: - Sheets and bars that follow the room

private struct DSHalfSheet: ViewModifier {
    @DSRoom private var room

    func body(content: Content) -> some View {
        content.presentationDetents(room.isTight ? [.large] : [.medium, .large])
    }
}

private struct DSSolidBar: ViewModifier {
    let color: Color
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        if textSize > .large {
            content
                .toolbarBackground(color, for: .navigationBar)
                .toolbarBackgroundVisibility(.visible, for: .navigationBar)
        } else {
            content
        }
    }
}

extension View {
    /// A sheet that opens at half height and can be pulled up, where
    /// there is room for that: where room is tight, half of a short
    /// screen at a large text size is two rows, so it opens at full
    /// height. Usage: `.dsHalfSheet()` on the sheet's content, in
    /// place of `.presentationDetents([.medium, .large])`.
    func dsHalfSheet() -> some View {
        modifier(DSHalfSheet())
    }

    /// The navigation bar in the page's own colour once the text is
    /// larger than the default. A bar is glass, and what scrolls under
    /// it shows through, blurred: at the default size that is a soft
    /// edge, at a large size it is lines of text that can almost be
    /// read behind the title and above it (reported for the Privacy
    /// Center from an iPhone SE with Larger Text; the chat's own bar is
    /// solid at every size since 4.0, for the same reason). On every
    /// screen that scrolls under a bar: `.dsSolidBar()` on a grouped
    /// screen (`List`, `Form`), `.dsSolidBar(DS.Palette.background)` on
    /// a plain one.
    func dsSolidBar(_ color: Color = DS.Palette.backgroundGrouped) -> some View {
        modifier(DSSolidBar(color: color))
    }
}

// MARK: - A bar title that fits

private struct DSFittedBarTitle: ViewModifier {
    let title: Text
    let subtitle: Text?
    @DSRoom private var room

    func body(content: Content) -> some View {
        content.toolbar {
            if room.isTight {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        title
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        subtitle?
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
        }
    }
}

extension View {
    /// Where room is tight, the screen's name in the bar at the size
    /// that fits between the bar's buttons, instead of cut: between two
    /// buttons of a bar 320 pt wide "Sprachunterhaltung" was
    /// "Sprachunterhal..." and "Umgebung beschreiben" was "Umgebung
    /// bes...". Beside `.navigationTitle`, with the same words: the
    /// system's title stays for everything else that reads it
    /// (VoiceOver's rotor, the back button of the next screen, the
    /// vertical bar of an iPhone Duo), and where there is room nothing
    /// changes. Usage: `.navigationTitle("Voice Conversation")
    /// .dsFittedBarTitle("Voice Conversation")`.
    func dsFittedBarTitle(_ title: LocalizedStringKey) -> some View {
        modifier(DSFittedBarTitle(title: Text(title), subtitle: nil))
    }

    /// The same for a title that is already a `Text`, and for a screen
    /// with a line under its name.
    func dsFittedBarTitle(_ title: Text, subtitle: Text? = nil) -> some View {
        modifier(DSFittedBarTitle(title: title, subtitle: subtitle))
    }
}
