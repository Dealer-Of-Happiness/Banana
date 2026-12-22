//
//  QuickActionButton.swift
//  AIGoodbye
//
//  A card of the empty chat's quick actions: what the app can do besides
//  answering a typed question, one tap away where a chat begins.
//

import SwiftUI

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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            // At the accessibility text sizes the cards are one to a row
            // (`ChatView.quickActionColumns`), and the tile sits beside
            // the words instead of above them.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(HStackLayout(alignment: .center, spacing: DS.Space.m))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.m))
            layout {
                DSIconTile(icon, size: DS.Size.featureTile)
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    Text(title)
                        .dsText(.bodyStrong)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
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
