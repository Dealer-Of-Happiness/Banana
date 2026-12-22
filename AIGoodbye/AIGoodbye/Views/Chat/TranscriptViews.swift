//
//  TranscriptViews.swift
//  AIGoodbye
//
//  The small parts of the transcript that are not a message: the time
//  above a group of messages, the row of actions under the newest answer,
//  and the way to the earlier messages of a long chat.
//

import SwiftUI

// MARK: - The stack

/// The transcript's rows, one under the other: a plain stack. Every row
/// is built, which is why a long chat shows its newest messages first
/// (`ChatView.transcriptWindow`). Why it is not a lazy stack is told at
/// `ChatView.scrollToEnd`; debug builds can be launched with one, to
/// measure the two against each other and to try the hang again on a
/// later system (`TranscriptProbe.usesLazyStack`).
struct TranscriptStack<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if DEBUG
        if TranscriptProbe.usesLazyStack {
            LazyVStack(spacing: DS.Space.l) { content() }
        } else {
            VStack(spacing: DS.Space.l) { content() }
        }
        #else
        VStack(spacing: DS.Space.l) { content() }
        #endif
    }
}

// MARK: - A row

/// What a row of the transcript shows, as a value that can be compared
/// (see `ChatView.rowKey`).
nonisolated struct TranscriptRowKey: Equatable, Sendable {
    var id: UUID
    var content: String
    var timestamp: Date
    var attachments: Data?
    var attachmentId: UUID?
    var pictureCount: Int
    var sources: Data?
    var speed: String?
    var showsTime: Bool
    var startsWordForWord: Bool
    var canEdit: Bool
    var canRegenerate: Bool
    var isUnanswered: Bool
    var isGenerating: Bool
    var version: VersionPosition?
    var variant: VersionPosition?
    var offers: [MemoryExtractor.Suggestion]
    var projectInstructions: String?
}

/// A row of the transcript that is built again only when its key has
/// changed. Use it with `.equatable()`.
///
/// The chat screen's body runs for every change of the view model, which
/// while an answer streams is a dozen times a second. Each run made every
/// row anew, closures and all, and a row with closures cannot be told
/// from the one before: SwiftUI built all of them again. Measured in the
/// Simulator with `TranscriptProbe` on a chat of 500 messages, the same
/// answer took two to three times as long to stream with 80 rows on
/// screen as with a lazy stack, and four times as long with all 500.
struct TranscriptRow<Content: View>: View, Equatable {
    nonisolated let key: TranscriptRowKey
    @ViewBuilder let content: () -> Content

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.key == rhs.key
    }

    var body: some View {
        content()
    }
}

// MARK: - Time

/// Which messages of a transcript have the time above them.
///
/// Until 4.0 every message had its time under it, in the smallest and
/// faintest type the system has: the same minute twice for every
/// exchange. Messages shows the time once for a group, and so does this:
/// above the first message of a day, and above the first one after the
/// chat was left alone for an hour.
nonisolated enum TranscriptTimes {
    /// How long a chat has to pause before its next message gets a time.
    static let pause: TimeInterval = 3600

    /// The ids of the messages that start a group, for messages in the
    /// order they are shown.
    static func headed(
        _ messages: [(id: UUID, time: Date)], calendar: Calendar = .autoupdatingCurrent
    ) -> Set<UUID> {
        var result: Set<UUID> = []
        var previous: Date?
        for message in messages {
            if let previous {
                if !calendar.isDate(message.time, inSameDayAs: previous)
                    || message.time.timeIntervalSince(previous) > pause {
                    result.insert(message.id)
                }
            } else {
                result.insert(message.id)
            }
            previous = message.time
        }
        return result
    }

    /// "9:41" for today, "Monday 9:41" within the last week, and the
    /// date with the time before that, in the app's language.
    static func text(for date: Date, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> String {
        let locale = L10n.locale
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
        }
        let startOfToday = calendar.startOfDay(for: now)
        // Six days back, as in `aigRelative`: a weekday's name is only
        // unambiguous while it cannot mean last week's.
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: startOfToday), date >= weekAgo, date < startOfToday {
            return date.formatted(Date.FormatStyle(locale: locale).weekday(.wide).hour().minute())
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(Date.FormatStyle(locale: locale).month(.abbreviated).day().hour().minute())
        }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
    }
}

/// The time above a group of messages, centred.
struct TranscriptTimeHeader: View {
    let date: Date

    var body: some View {
        Text(verbatim: TranscriptTimes.text(for: date))
            .dsText(.meta)
            .frame(maxWidth: .infinity)
            .padding(.top, DS.Space.xs)
            // The messages read their own time out; this is for the eye.
            .accessibilityHidden(true)
    }
}

// MARK: - Actions under the newest answer

/// Copy and Regenerate under the answer that ends the chat. Symbols
/// only, with names for VoiceOver; the same two are in the answer's menu
/// and among its VoiceOver actions.
struct AnswerActionRow: View {
    let onCopy: () -> Void
    let onRegenerate: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.dsIcon)
            .accessibilityLabel(Text("Copy"))
            .accessibilityIdentifier("answer-copy")

            Button(action: onRegenerate) {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.dsIcon)
            .accessibilityLabel(Text("Regenerate"))
            .accessibilityIdentifier("answer-regenerate")

            Spacer(minLength: 0)
        }
        // The first symbol under the answer's first letter: a 44 pt
        // target puts it 14 pt in from its own edge.
        .padding(.leading, -(DS.Space.m + DS.Space.xxs))
        .accessibilityElement(children: .contain)
    }
}

// MARK: - A question without an answer

/// Under a question that ends the chat unanswered: the way to ask it
/// again, on the user's side like the question itself.
struct UnansweredQuestionRow: View {
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Button(action: onRetry) {
                Label("Try Again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.dsQuiet)
            .accessibilityIdentifier("question-try-again")
        }
    }
}

// MARK: - Earlier messages

/// At the top of a long chat: the messages before the ones on screen.
struct ShowEarlierMessagesButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Show Earlier Messages", systemImage: "chevron.up")
        }
        .buttonStyle(.dsSecondary(.compact))
        .accessibilityIdentifier("show-earlier-messages")
    }
}

// MARK: - The empty chat's hero

/// The symbol above "Start a Chat", in the icon's neon: one of the few
/// places the gradient shows (the wordmark, the voice ring and the empty
/// states are the others).
struct EmptyChatHero: View {
    @ScaledMetric(relativeTo: .title2) private var symbolSize: CGFloat = DS.Size.hero

    var body: some View {
        Image(systemName: "sparkles")
            // Half as large again at most, as in `DSEmptyState`: at the
            // largest text sizes the room belongs to the words.
            .font(.system(size: min(symbolSize, DS.Size.hero * 1.5), weight: DS.Symbol.hero))
            .foregroundStyle(DS.Palette.brandGradient)
            .accessibilityHidden(true)
    }
}
