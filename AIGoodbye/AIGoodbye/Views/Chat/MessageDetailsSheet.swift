//
//  MessageDetailsSheet.swift
//  AIGoodbye
//
//  "Details" from a message's menu: who wrote it (which model, or which
//  part of the app), when, how fast, and the message as Markdown. And the
//  strip that marks a private chat, which lives at the top of the same
//  screen.
//

import SwiftUI
import UIKit

struct MessageDetailsSheet: View {
    let details: MessageDetails
    /// Called after the Markdown is on the clipboard (haptic, VoiceOver).
    var onCopied: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if details.isAnswer {
                        row("Written by", value: author)
                            .accessibilityIdentifier("details-author")
                    }
                    row("Date", value: details.date.aigFormatted(date: .long, time: .shortened))
                    if let version = details.version {
                        row("Version", value: version)
                    }
                    if details.sourceCount > 0 {
                        row("Sources", value: details.sourceCount.formatted(.number.locale(L10n.locale)))
                    }
                } footer: {
                    if details.isAnswer, details.answeredBy != nil {
                        Text("The app answers what it can work out exactly itself, and says so. Everything else is written by the model.")
                    }
                }

                if let stats = details.stats {
                    Section {
                        row("Speed", value: ChatViewModel.speedText(stats))
                            .accessibilityIdentifier("details-speed")
                        if let wait = stats.secondsToFirstWord {
                            row("Time to first word", value: ChatViewModel.secondsText(wait))
                        }
                        row("Writing time", value: ChatViewModel.secondsText(stats.duration))
                        if let count = stats.count {
                            row("Length", value: length(count, unit: stats.unit))
                        }
                    } footer: {
                        if stats.unit == .characters {
                            Text("This engine does not report tokens, so the speed is measured in characters.")
                        }
                    }
                }

                if !details.attachmentNames.isEmpty {
                    Section {
                        ForEach(Array(details.attachmentNames.enumerated()), id: \.offset) { _, name in
                            Text(verbatim: name)
                        }
                    } header: {
                        Text("Attachments")
                    }
                }

                Section {
                    Button {
                        UIPasteboard.general.string = details.markdown
                        copied = true
                        onCopied()
                    } label: {
                        Label(copied ? "Copied" : "Copy as Markdown", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .accessibilityIdentifier("details-copy-markdown")
                }
            }
            .navigationTitle(details.isAnswer ? Text("Answer details") : Text("Message details"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// The part of the app that answered, or the model; for an answer
    /// saved before either was recorded, that it is not known.
    private var author: String {
        if let app = details.answeredBy { return app }
        if let model = details.modelName, !model.isEmpty { return model }
        return L10n.text("Not recorded")
    }

    private func length(_ count: Int, unit: GenerationStats.Unit) -> String {
        let number = count.formatted(.number.locale(L10n.locale))
        switch unit {
        case .tokens: return L10n.text("\(number) tokens")
        case .characters: return L10n.text("\(number) characters")
        }
    }

    /// Title and value side by side, and one above the other when the
    /// text is too large for that: `LabeledContent` in a list truncates
    /// the value first, and here the value is the point.
    private func row(_ title: LocalizedStringKey, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                Spacer(minLength: 12)
                Text(verbatim: value)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(verbatim: value)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Private chat strip

/// At the top of a private chat, for as long as it is one: what "private"
/// means here, and the one way to keep the chat.
struct PrivateChatHeader: View {
    let onKeep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The name and the way out on one line; at the largest text
            // sizes, where they no longer fit side by side, one above
            // the other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    title
                    Spacer(minLength: 8)
                    keepButton
                }
                VStack(alignment: .leading, spacing: 0) {
                    title
                    keepButton
                }
            }
            Text("Not remembered, not searchable, and deleted when you leave it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        // A strip above the chat: it grows with the text up to a point,
        // so that at the largest sizes the chat is still under it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal)
        .padding(.bottom, 8)
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity)
        .background(Color.indigo.opacity(0.14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("private-chat-header")
    }

    private var title: some View {
        Label {
            Text("Private chat")
                .font(.subheadline.weight(.semibold))
        } icon: {
            Image(systemName: "eye.slash.fill")
                .foregroundStyle(.indigo)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private var keepButton: some View {
        Button(action: onKeep) {
            Text("Keep this chat")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.tintedBlue)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Turns this into an ordinary chat that is saved"))
    }
}
