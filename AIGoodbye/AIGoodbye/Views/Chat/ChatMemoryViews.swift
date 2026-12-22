//
//  ChatMemoryViews.swift
//  AIGoodbye
//
//  The small things the transcript shows around a message about memory
//  and context: the offer to remember something the user said, the line
//  that says which memories an answer used, the marker where the summary
//  of a long chat ends, and the context meter.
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

                HStack(spacing: 4) {
                    Button(action: onSave) {
                        Text("Save")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(Text("Save to memory: \(suggestion.text)"))

                    Button(action: onDismiss) {
                        Text("Not now")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(Text("Don't remember: \(suggestion.text)"))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - "Used 2 memories"

/// Under an answer the model wrote with remembered facts in front of it
/// that have to do with the question. Tapping lists them, so the user can
/// see why an answer knew where they live.
struct UsedMemoriesButton: View {
    let facts: [String]
    @State private var showingList = false

    var body: some View {
        HStack {
            Button {
                showingList = true
            } label: {
                Label {
                    facts.count == 1 ? Text("Used 1 memory") : Text("Used \(facts.count) memories")
                } icon: {
                    Image(systemName: "brain.head.profile")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                // The label is small; the place to tap is not.
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Shows what the app remembered for this answer"))
            Spacer(minLength: 60)
        }
        .sheet(isPresented: $showingList) {
            NavigationStack {
                List {
                    Section {
                        ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                            Text(verbatim: fact)
                        }
                    } footer: {
                        Text("The app gave the model these memories with your question. You can change or delete them under Memory in Settings.")
                    }
                }
                .navigationTitle("Memories used")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingList = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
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
            line
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("The model reads a summary of the messages above, and the messages below word for word"))
    }

    private var line: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.3))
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
