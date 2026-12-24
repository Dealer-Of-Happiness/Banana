//
//  ChatMemoryViews.swift
//  AIGoodbye
//
//  The small things the transcript shows around a message about memory
//  and context: the offer to remember something the user said, the marker
//  where the summary of a long chat ends, and the chat length sheet. (Which
//  memories an answer used is one of the chips under it: SourceChipsView.)
//

import SwiftUI

// MARK: - "Remember this? Save / Not Now"

/// Under a user's message that says something worth remembering: one
/// card for everything the message offers, each fact with its own Save
/// and its own way out. The app offers, the user decides.
///
/// Until 4.0 each fact was a row of its own in caption type at the
/// trailing edge, "Not now" in a tint that measured under 2:1, and two
/// facts put 140 pt of small print between a question and its answer.
struct MemorySuggestionCard: View {
    let suggestions: [MemoryExtractor.Suggestion]
    let onSave: (MemoryExtractor.Suggestion) -> Void
    let onDismiss: (MemoryExtractor.Suggestion) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    var body: some View {
        HStack(spacing: 0) {
            // On the user's side, under the message it belongs to.
            Spacer(minLength: room.isTight ? 0 : DS.Space.xxxl)
            HStack(alignment: .top, spacing: DS.Space.m) {
                DSIconTile("brain.head.profile")
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(suggestions.count == 1 ? "Remember this?" : "Remember these?")
                        .dsText(.support)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                        if index > 0 {
                            Rectangle()
                                .fill(DS.Palette.separator)
                                .frame(height: 1)
                                .accessibilityHidden(true)
                        }
                        offer(suggestion)
                    }
                }
            }
            .padding(.leading, DS.Space.m)
            .padding(.trailing, DS.Space.s)
            .padding(.top, DS.Space.m)
            .padding(.bottom, DS.Space.xs)
            .background(DS.Palette.surface, in: DS.shape(DS.Radius.card))
            // As wide as its words, not as the chat: a short fact is a
            // small card under a short message.
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
    }

    private func offer(_ suggestion: MemoryExtractor.Suggestion) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: suggestion.text)
                .font(DS.TextRole.detail.font)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                // The words VoiceOver (and the tests) know the offer by.
                .accessibilityLabel(Text("Remember: \(suggestion.text)?"))
            // A wrapping row: "Speichern" and "Nicht jetzt" at a large
            // text size do not fit side by side.
            DSFlow(spacing: DS.Space.xs) {
                Button { onSave(suggestion) } label: { Text("Save") }
                    .buttonStyle(.dsSecondary(.compact))
                    .accessibilityLabel(Text("Save to memory: \(suggestion.text)"))
                Button { onDismiss(suggestion) } label: { Text("Not Now") }
                    .buttonStyle(.dsQuiet)
                    .accessibilityLabel(Text("Don't remember: \(suggestion.text)"))
            }
        }
    }
}

// MARK: - "Earlier messages summarized"

/// Between the messages the model now reads as a summary and the ones it
/// still reads word for word. Nothing is hidden from the user: the
/// messages above stay in the chat.
struct SummaryMarker: View {
    var body: some View {
        HStack(spacing: DS.Space.s) {
            line
            Label("Earlier messages summarized", systemImage: "text.append")
                .dsText(.meta)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // The words first, the rules with what is left: sharing
                // the width equally broke three words over two lines
                // between two long rules.
                .layoutPriority(1)
            line
        }
        .padding(.vertical, DS.Space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("The model reads a summary of the messages above, and the messages below word for word"))
    }

    private var line: some View {
        Rectangle()
            .fill(DS.Palette.separator)
            .frame(minWidth: DS.Space.m, maxWidth: .infinity)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Chat length

/// How full the model's window is with this chat, from the chat's menu.
///
/// Said as a share of what the model can keep in mind, with the token
/// figures small under it: "1,204 of 4,096 tokens used" is the answer to
/// a question nobody outside the field asks.
struct ContextMeterSheet: View {
    let meter: ContextMeter
    /// Older turns of this chat are already summarised.
    let isSummarized: Bool
    @Environment(\.dismiss) private var dismiss

    /// The share in steps of five, at least five once anything is used:
    /// "about 0%" of a chat with messages in it reads as a fault.
    static func roundedShare(of meter: ContextMeter) -> Double {
        guard meter.available > 0, meter.used > 0 else { return 0 }
        let steps = (meter.fraction * 20).rounded()
        return min(1, max(0.05, steps / 20))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    if meter.available > 0 {
                        VStack(alignment: .leading, spacing: DS.Space.s) {
                            let share = Self.roundedShare(of: meter)
                                .formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale))
                            Text("About \(share) of what this model can keep in mind")
                                .dsText(.sectionTitle)
                                .fixedSize(horizontal: false, vertical: true)
                            ProgressView(value: min(max(meter.fraction, 0), 1))
                                .tint(DS.Palette.accent)
                                .accessibilityHidden(true)
                            Text("\(meter.used.formatted()) of \(meter.available.formatted()) tokens used")
                                .dsText(.meta)
                                .monospacedDigit()
                        }
                        .dsCard()
                    } else {
                        // A window of no size is an engine that does not
                        // say: "0 of 0 tokens used" over a full bar was
                        // what this sheet showed for it.
                        Text("This model manages the length of the chat itself, so there is nothing to measure here.")
                            .dsText(.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .dsCard()
                    }
                    Text("This is how much of the model's window this chat fills: its instructions, what the app remembers, and the messages the model reads word for word.")
                        .dsText(.detail)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("When a chat no longer fits, the app summarizes its earliest messages for the model. They stay in the chat for you.")
                        .dsText(.detail)
                        .fixedSize(horizontal: false, vertical: true)
                    if isSummarized {
                        Label("Earlier messages summarized", systemImage: "text.append")
                            .font(DS.TextRole.detail.font)
                            .foregroundStyle(DS.Palette.textPrimary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .dsScreenMargin()
                .padding(.vertical, DS.Space.l)
                .dsReadableWidth()
            }
            .background(DS.Palette.background)
            .navigationTitle("Chat Length")
            .dsFittedBarTitle("Chat Length")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        .dsHalfSheet()
        .chatSheetBackground(DS.Palette.background)
        .macControlStyles()
    }
}
