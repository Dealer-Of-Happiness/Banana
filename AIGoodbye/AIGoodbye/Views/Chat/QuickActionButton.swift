//
//  QuickActionButton.swift
//  AIGoodbye
//
//  A card of the empty chat's quick actions: what the app can do besides
//  answering a typed question, one tap away where a chat begins.
//

import SwiftUI

// MARK: - How the cards are laid out

/// One to a row, or side by side: decided by the room the chat has
/// (`DS.Room`), in one place, so the grid and its cards cannot disagree.
nonisolated enum QuickActionLayout {
    /// A card beside another must be this wide, in points of
    /// default-size text: under it a German title is broken into
    /// syllables ("Umge-bung beschrei-ben" in a 138 pt card at a large
    /// text size, on an iPhone SE with Display Zoom).
    static let minimumCardWidth: CGFloat = 130

    /// Cards are rows (the tile beside the words, one card to a row)
    /// where room is tight; cards in columns otherwise.
    static func usesRows(_ room: DS.Room) -> Bool {
        room.isTight || !room.fits(
            columns: 2, minimum: minimumCardWidth, spacing: DS.Space.m, margins: DS.Space.l * 2)
    }
}

extension EnvironmentValues {
    /// The empty chat's cards are one to a row, set by the grid for its
    /// cards (`ChatView.emptyStateView`).
    @Entry var quickActionRows = false
}

// MARK: - Quick Action Button

/// A compact card: the symbol on a tile, the action's name under it and
/// one line that says what it gives. Two to a row on a phone and three on
/// an iPad, so six fit the first screen; until 4.0 these were seven
/// full-width rows with chevrons, of which an iPhone showed four, and the
/// empty chat read as a settings list.
struct QuickActionButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void
    @Environment(\.quickActionRows) private var isRow

    var body: some View {
        Button(action: action) {
            // Where room is tight the cards are one to a row
            // (`QuickActionLayout`), and the tile sits beside the words
            // instead of above them.
            let layout = isRow
                ? AnyLayout(HStackLayout(alignment: .center, spacing: DS.Space.m))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.m))
            layout {
                DSIconTile(icon, size: DS.Size.featureTile)
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    if isRow {
                        // Word by word: a word that fits on a line of
                        // its own is not broken to fill the line above
                        // it ("Umgebung be-", "schreiben").
                        DSWords(title)
                            .dsText(.bodyStrong)
                    } else {
                        Text(title)
                            .dsText(.bodyStrong)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // As many lines as the words need: in German two
                    // lines ended in "..." ("In beide Richtungen, laut,
                    // ganz ohn..."). The cards of a row share its height.
                    Text(subtitle)
                        .dsText(.support)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(DS.Space.l)
            .background(DS.Palette.surface, in: DS.shape(DS.Radius.card))
            .contentShape(DS.shape(DS.Radius.card))
        }
        .buttonStyle(.plain)
        .macHover(cornerRadius: DS.Radius.card)
    }
}
