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
nonisolated func documentSymbol(for filename: String) -> String {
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
    /// The message's pictures, loaded, in the order they were attached.
    var pictures: [AttachedPicture] = []
    /// Opens one of the pictures full screen.
    var onOpenPicture: ((UUID) -> Void)? = nil
    /// Opens an attached document's text.
    var onOpenDocument: ((MessageAttachment) -> Void)? = nil
    /// How fast the answer was written ("23 tok/s"), shown beside the
    /// time when the user asked for it in Settings.
    var speed: String? = nil
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    /// The documents of a message: the stored list, which for a message
    /// saved before 4.0 is the one file its text names.
    nonisolated static func documents(of message: Message) -> [MessageAttachment] {
        message.attachments.filter { $0.type == .document }
    }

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
        let documents = Self.documents(of: message)
        let parts = Self.displayParts(of: message.content, isDocument: !documents.isEmpty)
        let isUser = message.role == .user

        HStack {
            if isUser { Spacer(minLength: 60) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                if !pictures.isEmpty || !documents.isEmpty {
                    MessageAttachmentsView(
                        pictures: pictures,
                        documents: documents,
                        alignment: isUser ? .trailing : .leading,
                        onOpenPicture: onOpenPicture,
                        onOpenDocument: onOpenDocument
                    )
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

                Text(footnote)
                    .font(.caption2)
                    // Tertiary on the chat's background is under 3:1; the
                    // time and the speed are meant to be read.
                    .foregroundStyle(.secondary)
            }

            if !isUser { Spacer(minLength: 60) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(spokenLabel(text: parts.text, documents: documents)))
        // Shown beside the time, so heard after it: whoever switched the
        // speed on wants it with VoiceOver too.
        .accessibilityValue(Text(verbatim: message.role == .assistant ? speed ?? "" : ""))
    }

    /// The time, and beside it the answer's speed when that is shown.
    private var footnote: String {
        let time = message.timestamp.aigFormatted(date: .omitted, time: .shortened)
        guard let speed, message.role == .assistant else { return time }
        return time + " · " + speed
    }

    /// What VoiceOver reads for the whole bubble. The Markdown is stripped
    /// only when VoiceOver is actually on: that is six string passes per line,
    /// and the transcript re-evaluates bubbles while an answer streams.
    /// Stripped, because "asterisk asterisk important asterisk asterisk" and
    /// code blocks read as character soup were the top complaint.
    private func spokenLabel(text: String, documents: [MessageAttachment]) -> String {
        let spoken = voiceOverEnabled ? VoiceService.plainSpeech(from: text) : text
        var label = message.role == .user
            ? L10n.text("You said: \(spoken)")
            : L10n.text("Assistant said: \(spoken)")
        // The attachments are part of what was said; the combined element
        // otherwise hides them.
        label += Self.spokenAttachments(pictures: max(pictures.count, message.attachmentType == .image ? 1 : 0),
                                        documents: documents.count)
        return label + " " + message.timestamp.aigFormatted(date: .omitted, time: .shortened)
    }

    /// ", with image", ", with 3 images and 2 documents".
    nonisolated static func spokenAttachments(pictures: Int, documents: Int) -> String {
        switch (pictures, documents) {
        case (0, 0): return ""
        case (1, 0): return L10n.text(", with image")
        case (0, 1): return L10n.text(", with document")
        case (_, 0): return L10n.text(", with \(pictures) images")
        case (0, _): return L10n.text(", with \(documents) documents")
        default: return L10n.text(", with \(pictures + documents) attachments")
        }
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

    /// How large dot `index` is at `date`: each swells from half size to
    /// full and back in 1.2 seconds, the next one a fifth of a second
    /// behind. Half size and still with Reduce Motion.
    nonisolated static func dotScale(at date: Date, index: Int, still: Bool) -> CGFloat {
        guard !still else { return 0.5 }
        let phase = (date.timeIntervalSinceReferenceDate - Double(index) * 0.2) / 1.2
        return 0.75 - 0.25 * CGFloat(cos(phase * 2 * .pi))
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                // Drawn from the clock, not with a repeating animation.
                // The transcript's rows do not animate (`ChatView`), and
                // an implicit `repeatForever` animation set as the dots
                // appear was one more animation in the very update that
                // places them. Drawn like this there is none.
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { timeline in
                    HStack(spacing: 4) {
                        ForEach(0..<3) { i in
                            Circle()
                                .fill(.gray)
                                .frame(width: 8, height: 8)
                                .scaleEffect(Self.dotScale(at: timeline.date, index: i, still: reduceMotion))
                        }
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
