//
//  MessageBubble.swift
//  AIGoodbye
//
//  A saved message, the answer being streamed and the typing dots.
//  Moved out of ChatView.swift unchanged.
//

import SwiftUI
import UIKit

// MARK: - Message Bubble

/// SF Symbol for an attached file, by extension.
func documentSymbol(for filename: String) -> String {
    let ext = (filename as NSString).pathExtension.lowercased()
    switch ext {
    case "pdf": return "doc.fill"
    case "txt", "md": return "doc.text.fill"
    case "json": return "curlybraces"
    case "swift", "py", "js", "html", "css": return "chevron.left.forwardslash.chevron.right"
    default: return "doc.fill"
    }
}

struct MessageBubble: View {
    let message: Message
    var image: UIImage? = nil
    /// Opens the attached image full screen; nil when there is none.
    var onTapImage: (() -> Void)? = nil
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    /// The user's text, with lines of code in a monospaced font (see
    /// `UserCode`): two spaces at the start of a line then look like two.
    nonisolated static func userAttributed(_ text: String) -> AttributedString {
        let code = UserCode.codeLineIndices(in: text)
        guard !code.isEmpty else { return AttributedString(text) }
        let lines = text.components(separatedBy: "\n")
        var result = AttributedString()
        for (index, line) in lines.enumerated() {
            var part = AttributedString(line + (index < lines.count - 1 ? "\n" : ""))
            if code.contains(index) { part.font = .body.monospaced() }
            result += part
        }
        return result
    }

    /// A document question is stored as "[file name] question" - older chats
    /// and the exports depend on that - and shown as a chip naming the file
    /// above the question alone, instead of a chip reading just "Document"
    /// and the brackets in the bubble.
    nonisolated static func displayParts(of content: String, isDocument: Bool) -> (documentName: String?, text: String) {
        guard isDocument, content.hasPrefix("["), let close = content.range(of: "] ") else {
            return (nil, content)
        }
        let name = String(content[content.index(after: content.startIndex)..<close.lowerBound])
        guard !name.isEmpty else { return (nil, content) }
        return (name, String(content[close.upperBound...]))
    }

    var body: some View {
        let parts = Self.displayParts(of: message.content, isDocument: message.attachmentType == .document)

        HStack {
            if message.role == .user { Spacer(minLength: 60) }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                if let image = image {
                    attachedImage(image)
                }

                if message.attachmentType == .document {
                    HStack(spacing: 4) {
                        Image(systemName: documentSymbol(for: parts.documentName ?? ""))
                        if let name = parts.documentName {
                            Text(verbatim: name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("Document")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Group {
                    if message.role == .assistant {
                        MarkdownText(content: message.content)
                    } else {
                        Text(Self.userAttributed(parts.text))
                            .textSelection(.enabled)
                    }
                }
                .padding(12)
                .background(backgroundColor)
                .foregroundStyle(foregroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                Text(message.timestamp.aigFormatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if message.role != .user { Spacer(minLength: 60) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(spokenLabel(text: parts.text)))
    }

    @ViewBuilder
    private func attachedImage(_ image: UIImage) -> some View {
        let picture = Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: 250, maxHeight: 200)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.blue.opacity(0.3), lineWidth: 1)
            )
        if let onTapImage {
            // A photo of a form or a label has to be readable again later;
            // 250 x 200 is not that.
            Button(action: onTapImage) {
                picture
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Attached image"))
            .accessibilityHint(Text("Double-tap to view full screen"))
        } else {
            picture
                .accessibilityLabel(Text("Attached image"))
        }
    }

    /// What VoiceOver reads for the whole bubble. The Markdown is stripped
    /// only when VoiceOver is actually on: that is six string passes per line,
    /// and the transcript re-evaluates bubbles while an answer streams.
    /// Stripped, because "asterisk asterisk important asterisk asterisk" and
    /// code blocks read as character soup were the top complaint.
    private func spokenLabel(text: String) -> String {
        let spoken = voiceOverEnabled ? VoiceService.plainSpeech(from: text) : text
        var label = message.role == .user
            ? L10n.text("You said: \(spoken)")
            : L10n.text("Assistant said: \(spoken)")
        // The attachment is part of what was said; the combined element
        // otherwise hides it.
        if image != nil || message.attachmentType == .image {
            label += L10n.text(", with image")
        } else if message.attachmentType == .document {
            label += L10n.text(", with document")
        }
        return label + " " + message.timestamp.aigFormatted(date: .omitted, time: .shortened)
    }

    private var backgroundColor: Color {
        switch message.role {
        case .user: return .blue
        case .assistant: return Color(.systemGray5)
        case .system: return .orange.opacity(0.15)
        }
    }

    private var foregroundColor: Color {
        message.role == .user ? .white : .primary
    }
}

// MARK: - Streaming Bubble

struct StreamingBubble: View {
    let text: String
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                MarkdownText(content: text)
                    .padding(12)
                    .background(Color(.systemGray5))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            Spacer(minLength: 60)
        }
        // Spoken without its Markdown: VoiceOver reading "asterisk asterisk
        // important asterisk asterisk" is the single most reported complaint
        // about AI chat apps from screen reader users. Stripped only while
        // VoiceOver runs - this label is rebuilt on every streamed update.
        .accessibilityLabel(Text("Assistant is responding: \(spokenText)"))
    }

    private var spokenText: String {
        voiceOverEnabled ? VoiceService.plainSpeech(from: text) : text
    }
}

// MARK: - Typing Indicator

struct TypingIndicator: View {
    /// The model is still being downloaded or loaded; the status chip
    /// explains that wait, so no "reading the conversation" caption.
    var modelIsLoading = false

    @State private var animating = false
    /// 0 at first, 1 after 4 s, 2 after 15 s without a first token.
    @State private var waitStage = 0
    /// An infinite repeating animation is exactly what Reduce Motion asks
    /// apps not to do.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Rebuilding a session for a long chat on a 2B vision model takes tens
    /// of seconds before the first token, and three dots alone for that long
    /// read as a hang.
    private var caption: LocalizedStringKey? {
        guard !modelIsLoading else { return nil }
        switch waitStage {
        case 1: return "Reading the conversation..."
        case 2: return "Long conversations take a while to start"
        default: return nil
        }
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(0..<3) { i in
                        Circle()
                            .fill(.gray)
                            .frame(width: 8, height: 8)
                            .scaleEffect(animating && !reduceMotion ? 1 : 0.5)
                            .animation(
                                reduceMotion
                                    ? nil
                                    : .easeInOut(duration: 0.6)
                                        .repeatForever()
                                        .delay(Double(i) * 0.2),
                                value: animating
                            )
                    }
                }
                .padding(12)
                .background(Color(.systemGray5))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()
        }
        .onAppear { animating = true }
        // Restarted when loading ends: the wait that matters is the one
        // after the model is ready.
        .task(id: modelIsLoading) {
            waitStage = 0
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            waitStage = 1
            try? await Task.sleep(for: .seconds(11))
            guard !Task.isCancelled else { return }
            waitStage = 2
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption.map { Text($0) } ?? Text("Assistant is thinking"))
    }
}
