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
                        DSSettingsRow(
                            copied ? "Copied" : "Copy as Markdown",
                            systemImage: copied ? "checkmark" : "doc.on.doc",
                            tint: copied ? .success : .accent)
                    }
                    .accessibilityIdentifier("details-copy-markdown")
                }
            }
            .navigationTitle(details.isAnswer ? Text("Answer Details") : Text("Message Details"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        .dsHalfSheet()
        .chatSheetBackground()
        .macControlStyles()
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
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                Text(title)
                    .dsText(.body)
                Spacer(minLength: DS.Space.m)
                Text(verbatim: value)
                    .font(DS.TextRole.body.font)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
            }
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(title)
                    .dsText(.body)
                Text(verbatim: value)
                    .font(DS.TextRole.body.font)
                    .foregroundStyle(DS.Palette.textSecondary)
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
    /// Only the name, on one line: while a message is being written
    /// where room is tight. With the keyboard up on a short screen at a
    /// large text size the strip, its explanation and its button left
    /// the chat and the composer under it 50 points, and what the app
    /// had to say there was drawn over its own background. The
    /// explanation and the button are back when the keyboard is down,
    /// and Keep This Chat is in the chat's menu all the time.
    var isBrief = false
    let onKeep: () -> Void

    var body: some View {
        HStack(alignment: isBrief ? .center : .top, spacing: DS.Space.m) {
            DSIconTile("eye.slash.fill")
            if isBrief {
                Text("Private Chat")
                    .dsText(.bodyStrong)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // The name and the way out on one line; at the largest
                // text sizes and in the longer languages, where they no
                // longer fit side by side, one above the other.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: DS.Space.s) {
                        words
                        Spacer(minLength: DS.Space.s)
                        keepButton
                    }
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        words
                        keepButton
                    }
                }
            }
        }
        .dsCard(padding: DS.Space.m)
        // A strip above the chat: it grows with the text up to a point,
        // so that at the largest sizes the chat is still under it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .dsScreenMargin()
        .padding(.bottom, DS.Space.s)
        .dsReadableWidth(DS.Size.chatWidth)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("private-chat-header")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: DS.Space.xxs) {
            Text("Private Chat")
                .dsText(.bodyStrong)
                .accessibilityAddTraits(.isHeader)
            Text("Not remembered, not searchable, and deleted when you leave it.")
                .dsText(.support)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var keepButton: some View {
        Button(action: onKeep) {
            Text("Keep This Chat")
        }
        .buttonStyle(.dsSecondary(.compact))
        .accessibilityHint(Text("Turns this into an ordinary chat that is saved"))
    }
}
