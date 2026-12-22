//
//  ChatMemoryViews.swift
//  AIGoodbye
//
//  The small things the transcript shows around a message about memory
//  and context: the offer to remember something the user said, the marker
//  where the summary of a long chat ends, and the context meter. (Which
//  memories an answer used is one of the chips under it: SourceChipsView.)
//

import SwiftUI

// MARK: - "Remember: ...? Save / Not now"

/// Under a user's message that says something worth remembering. Small
/// and easy to dismiss: the app offers, the user decides.
struct MemorySuggestionRow: View {
    let suggestion: MemoryExtractor.Suggestion
    let onSave: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 40)
            VStack(alignment: .trailing, spacing: 2) {
                Label {
                    Text("Remember: \(suggestion.text)?")
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "brain.head.profile")
                        .accessibilityHidden(true)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                // Plain buttons with their own colours. Left to the
                // button's tint, "Not now" in secondary style came out as
                // a pale lilac on white, about 1.5:1: there, but not
                // readable.
                HStack(spacing: 4) {
                    Button(action: onSave) {
                        Text("Save")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.tintedBlue)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Save to memory: \(suggestion.text)"))

                    Button(action: onDismiss) {
                        Text("Not now")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.secondary)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Don't remember: \(suggestion.text)"))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - "Earlier messages summarized"

/// Between the messages the model now reads as a summary and the ones it
/// still reads word for word. Nothing is hidden from the user: the
/// messages above stay in the chat.
struct SummaryMarker: View {
    var body: some View {
        HStack(spacing: 8) {
            line
            Label("Earlier messages summarized", systemImage: "text.append")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // The words first, the rules with what is left: sharing
                // the width equally broke three words over two lines
                // between two long rules.
                .layoutPriority(1)
            line
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("The model reads a summary of the messages above, and the messages below word for word"))
    }

    private var line: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.3))
            .frame(minWidth: 12, maxWidth: .infinity)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Context meter

/// How full the model's window is with this chat, from the chat's menu.
struct ContextMeterSheet: View {
    let meter: ContextMeter
    /// Older turns of this chat are already summarised.
    let isSummarized: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ProgressView(value: meter.fraction)
                        .accessibilityHidden(true)
                    Text("\(meter.used.formatted()) of \(meter.available.formatted()) tokens used")
                        .font(.headline)
                    Text("This is how much of the model's window this chat fills: its instructions, what the app remembers, and the messages the model reads word for word.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("When a chat no longer fits, the app summarizes its earliest messages for the model. They stay in the chat for you.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if isSummarized {
                        Label("Earlier messages summarized", systemImage: "text.append")
                            .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Context")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
