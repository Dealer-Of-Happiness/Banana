//
//  MessageBubble.swift
//  AIGoodbye
//
//  A saved message, the answer being streamed and the typing dots.
//
//  The user's message is a bubble at the trailing edge; the assistant's
//  answer is set directly on the page at the transcript's full width.
//  Until 4.0 both were bubbles, the answer a grey one with 60 pt kept
//  free beside it: a long structured answer was a tall grey slab with a
//  narrow column, and code and tables need the width. With one filled
//  shape per exchange the turns are easier to tell apart, too.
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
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

        HStack(spacing: 0) {
            // The room kept free beside the user's bubble says whose turn
            // it is. Not at the accessibility text sizes: there it left
            // a message two words wide, and the colour and the trailing
            // edge say it as well.
            if isUser { Spacer(minLength: room.isTight ? 0 : DS.Space.xxxl) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: DS.Space.s) {
                if !pictures.isEmpty || !documents.isEmpty {
                    MessageAttachmentsView(
                        pictures: pictures,
                        documents: documents,
                        alignment: isUser ? .trailing : .leading,
                        onOpenPicture: onOpenPicture,
                        onOpenDocument: onOpenDocument
                    )
                }

                switch message.role {
                case .assistant:
                    MarkdownText(content: message.content)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .user:
                    // Pictures or files sent without a word have no
                    // bubble: an empty one was a blue lozenge under them.
                    if !parts.text.isEmpty {
                        Text(Self.userAttributed(parts.text))
                            .textSelection(.enabled)
                            .foregroundStyle(DS.Palette.onBubbleUser)
                            .padding(.horizontal, DS.Space.m + DS.Space.xxs)
                            .padding(.vertical, DS.Space.s + DS.Space.xxs)
                            .background(DS.Palette.bubbleUser, in: DS.shape(DS.Radius.card))
                    }
                case .system:
                    Text(message.content)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .padding(DS.Space.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.warningSoft, in: DS.shape(DS.Radius.control))
                }

                // The time of a message is in the header of its group
                // (`TranscriptTimeHeader`), in its menu and in what
                // VoiceOver reads; under every bubble it was the same
                // minute twice an exchange. The speed is here for whoever
                // switched it on.
                if let speed, message.role == .assistant {
                    Text(verbatim: speed)
                        .dsText(.meta)
                        .monospacedDigit()
                }
            }

            if !isUser { Spacer(minLength: 0) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(spokenLabel(text: parts.text, documents: documents)))
        // Shown beside the time, so heard after it: whoever switched the
        // speed on wants it with VoiceOver too.
        .accessibilityValue(Text(verbatim: message.role == .assistant ? speed ?? "" : ""))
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
}

// MARK: - Streaming Bubble

struct StreamingBubble: View {
    let text: String
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        // On the page like the finished answer it becomes: a bubble that
        // lost its background when the last word arrived would jump.
        MarkdownText(content: text)
            .foregroundStyle(DS.Palette.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
        // Spoken without its Markdown: VoiceOver reading "asterisk asterisk
        // important asterisk asterisk" is the single most reported complaint
        // about AI chat apps from screen reader users. Stripped only while
        // VoiceOver runs - this label is rebuilt on every streamed update.
        // One element: the answer's lists and tables are elements of
        // their own once it is finished, and while it grows VoiceOver
        // would otherwise step through them item by item.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Assistant is responding: \(spokenText)"))
        .accessibilityAddTraits(.updatesFrequently)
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
    /// The dots follow the text size, like the words they stand in for.
    @ScaledMetric(relativeTo: .body) private var dot: CGFloat = 10

    /// Rebuilding a session for a long chat on a 2B vision model takes tens
    /// of seconds before the first token, and three dots alone for that long
    /// read as a hang.
    private var caption: LocalizedStringKey? {
        guard !modelIsLoading else { return nil }
        switch waitStage {
        case 1: return "Reading the conversation..."
        case 2: return "Long conversations take a while to start"
        // Three dots that stand still say nothing: with Reduce Motion
        // the wait is named from the start.
        default: return reduceMotion ? "Thinking..." : nil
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
        VStack(alignment: .leading, spacing: DS.Space.s) {
            // Drawn from the clock, not with a repeating animation.
            // The transcript's rows do not animate (`ChatView`), and
            // an implicit `repeatForever` animation set as the dots
            // appear was one more animation in the very update that
            // places them. Drawn like this there is none.
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { timeline in
                // The icon's neon across the three dots together (one of
                // the few places it shows, like the voice ring): each dot
                // is a hole in a mask over one gradient.
                DS.Palette.brandGradient
                    .mask {
                        HStack(spacing: dot * 0.5) {
                            ForEach(0..<3) { index in
                                Circle()
                                    .frame(width: dot, height: dot)
                                    .scaleEffect(reduceMotion
                                        ? 0.8 : Self.dotScale(at: timeline.date, index: index, still: false))
                            }
                        }
                    }
                    .frame(width: dot * 4, height: dot)
            }
            // The height of a line of the answer that takes its place.
            .frame(minHeight: DS.Size.touchTarget - DS.Space.l, alignment: .leading)

            if let caption {
                Text(caption)
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
