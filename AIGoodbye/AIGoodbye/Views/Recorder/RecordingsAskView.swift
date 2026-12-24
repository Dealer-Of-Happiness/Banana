//
//  RecordingsAskView.swift
//  AIGoodbye
//
//  "Ask your recordings": one question, answered from every transcript at
//  once, with the recordings and the passages the answer comes from shown
//  underneath it. See `RecordingAsk` for how an answer is made.
//

import SwiftUI
import UIKit
import os

struct RecordingsAskView: View {
    @EnvironmentObject var appState: AppState
    /// The switches that decide what this screen may say about where
    /// data is kept (`ScreenTruth`).
    @ScreenTruth.Watching private var truth
    @ObservedObject private var store = RecordingStore.shared

    /// One question and what came back for it.
    private struct Exchange: Identifiable {
        let id = UUID()
        var question: String
        var answer: RecordingAsk.Answer?
        var failure: String?
    }

    @State private var draft = ""
    @State private var exchanges: [Exchange] = []
    @State private var task: Task<Void, Never>?
    @State private var isAnswering = false
    @FocusState private var fieldIsFocused: Bool
    @Environment(\.dsAnimate) private var animate

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xl) {
                    if exchanges.isEmpty {
                        DSEmptyState(
                            systemImage: "sparkle.magnifyingglass",
                            title: Text("Ask Your Recordings"),
                            message: Text(verbatim: ScreenTruth.recordingsAsk(truth))
                        )
                    }
                    ForEach(exchanges) { exchange in
                        exchangeView(exchange)
                            .id(exchange.id)
                    }
                }
                .padding(DS.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .dsReadableWidth(DS.Size.chatWidth)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: exchanges.count) { _, _ in
                guard let last = exchanges.last else { return }
                // With Reduce Motion the new question is simply there.
                animate(.standard) { proxy.scrollTo(last.id, anchor: .top) }
            }
        }
        // The chat's composer: a glass panel that floats over the answers.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            QuestionComposer(
                prompt: L10n.text("Ask about your recordings"),
                text: $draft,
                isAnswering: isAnswering,
                fieldLabel: Text("Your question"),
                sendLabel: Text("Ask"),
                stopLabel: Text("Stop"),
                focus: $fieldIsFocused,
                onSend: { send() },
                onStop: { stop() }
            )
        }
        .background(DS.Palette.backgroundGrouped.ignoresSafeArea())
        .navigationTitle(Text("Ask Your Recordings"))
        .dsFittedBarTitle(Text("Ask Your Recordings"))
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { task?.cancel() }
    }

    /// One turn as the chat shows it: the question in the user's bubble,
    /// then the answer with its sources on a card.
    private func exchangeView(_ exchange: Exchange) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(exchange.question)
                .font(DS.TextRole.body.font)
                .foregroundStyle(DS.Palette.onBubbleUser)
                .textSelection(.enabled)
                .padding(.horizontal, DS.Space.l)
                .padding(.vertical, DS.Space.m)
                .background(DS.Palette.bubbleUser, in: DS.shape(DS.Radius.card))
                .padding(.leading, DS.Space.xxl)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(Text("Your question: \(exchange.question)"))

            if let failure = exchange.failure {
                // What went wrong, and the way on: the same question again.
                DSBanner(
                    .warning,
                    message: Text(failure),
                    actionTitle: Text("Try Again"),
                    action: isAnswering ? nil : { retry(exchange) }
                )
            } else if let answer = exchange.answer {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    MarkdownText(content: answer.text)
                        .textSelection(.enabled)

                    if !answer.unsupported.isEmpty {
                        // The one invention that can be found exactly: a number
                        // in the answer that is in none of the passages. The
                        // symbol carries the colour; the words can be read.
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(DS.Palette.warning)
                                .accessibilityHidden(true)
                            Text(verbatim: phrases.notInPassages + " " + answer.unsupported.joined(separator: ", "))
                                .foregroundStyle(DS.Palette.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(DS.TextRole.support.font)
                    }

                    if !answer.sources.isEmpty {
                        Text("Sources")
                            .dsText(.groupHeader)
                            .padding(.top, DS.Space.xs)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(answer.sources) { source in
                            sourceRow(source)
                        }
                    }
                }
                .dsCard(.grouped)
            } else {
                DSLoadingRow("Looking through your recordings...")
            }
        }
    }

    /// A passage the answer rests on: which recording, when, and the words
    /// themselves. Opens the recording.
    private func sourceRow(_ source: RecordingAsk.Source) -> some View {
        NavigationLink {
            RecordingDetailView(recordingId: source.recordingId)
                .environmentObject(appState)
        } label: {
            HStack(alignment: .center, spacing: DS.Space.s) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(source.title)
                        .font(DS.TextRole.detail.font.weight(.semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text(verbatim: sourceDetail(source))
                        .dsText(.meta)
                    Text(verbatim: "\u{201C}\(source.quote)\u{201D}")
                        .font(DS.TextRole.support.font)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(DS.Symbol.accessory))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .dsCard(.inset, padding: DS.Space.m)
        }
        .buttonStyle(.dsRow)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Opens the recording"))
    }

    /// "12 Dec 2026, 10:30 · at 4:12" (the time when the recording has
    /// word times).
    private func sourceDetail(_ source: RecordingAsk.Source) -> String {
        var detail = source.createdAt.aigFormatted(date: .abbreviated, time: .shortened)
        if let time = source.time {
            detail += " · " + L10n.text("at \(RecordingExporter.durationText(time))")
        }
        return detail
    }

    private var phrases: RecordingAsk.Phrases {
        RecordingAsk.Phrases.for(RecordingAsk.replyLanguage(appLanguage: appState.settings.appLanguage))
    }

    private func send() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }
        draft = ""
        // The answer appears where the keyboard is.
        fieldIsFocused = false
        let exchange = Exchange(question: question)
        exchanges.append(exchange)
        answer(exchange)
    }

    /// The same question again, in place, after a failure.
    private func retry(_ exchange: Exchange) {
        guard !isAnswering else { return }
        update(exchange.id) { $0.failure = nil }
        answer(exchange)
    }

    private func answer(_ exchange: Exchange) {
        isAnswering = true
        let question = exchange.question
        let entries = store.recordings.map(\.searchEntry)
        let language = appState.settings.appLanguage
        task = Task {
            defer { isAnswering = false }
            do {
                let answer = try await RecordingAsk.answer(
                    question: question, in: entries, engine: appState.engine, appLanguage: language
                )
                guard !Task.isCancelled else { return }
                update(exchange.id) { $0.answer = answer }
                // VoiceOver's focus is still on the field: read the answer
                // out instead of leaving a silence to be searched.
                announce(answer.text)
            } catch is CancellationError {
                update(exchange.id) { $0.failure = L10n.text("Stopped.") }
            } catch let error as RecordingAsk.AskError {
                update(exchange.id) { $0.failure = error.errorDescription }
                announce(error.errorDescription ?? "")
            } catch {
                // The error itself, never the question or a transcript.
                RecorderLog.log.error("Asking the recordings failed: \(String(describing: error), privacy: .public)")
                let failure = L10n.text("The answer couldn't be made right now. Your recordings are untouched.")
                update(exchange.id) { $0.failure = failure }
                announce(failure)
            }
        }
    }

    private func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning, !text.isEmpty else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    private func stop() {
        task?.cancel()
        isAnswering = false
        if let last = exchanges.last, last.answer == nil, last.failure == nil {
            update(last.id) { $0.failure = L10n.text("Stopped.") }
        }
    }

    private func update(_ id: UUID, _ change: (inout Exchange) -> Void) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        change(&exchanges[index])
    }
}

// MARK: - The composer

/// The composer of the screens that ask one question at a time ("Ask
/// Your Recordings", Live Camera): the chat's floating glass panel with a
/// field and one round button, without the tools menu. Attach it with
/// `.safeAreaInset(edge: .bottom)` so the content scrolls under the glass.
/// Usage: `QuestionComposer(prompt: L10n.text("Ask about your recordings"), text: $draft,
///     isAnswering: busy, sendLabel: Text("Ask"), stopLabel: Text("Stop"),
///     focus: $focused, onSend: { send() }, onStop: { stop() })`.
struct QuestionComposer: View {
    /// The placeholder, already in the app's language.
    let prompt: String
    @Binding var text: String
    /// An answer is being made: the button stops it instead of sending.
    var isAnswering: Bool
    /// What VoiceOver calls the field; the placeholder when nil.
    var fieldLabel: Text?
    let sendLabel: Text
    let stopLabel: Text
    var focus: FocusState<Bool>.Binding
    let onSend: () -> Void
    let onStop: () -> Void

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isAnswering
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: DS.Space.s) {
            TextField(prompt, text: $text, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .focused(focus)
                .submitLabel(.send)
                .onSubmit(onSend)
                .padding(.leading, DS.Space.m)
                .padding(.vertical, DS.Space.s)
                .frame(minHeight: DS.Size.touchTarget)
                .accessibilityLabel(fieldLabel ?? Text(prompt))

            if isAnswering {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(.dsIcon(.danger))
                .accessibilityLabel(stopLabel)
            } else {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(.dsIcon(.filled))
                .disabled(!canSend)
                .accessibilityLabel(sendLabel)
            }
        }
        .padding(DS.Space.xs)
        .dsGlass(in: DS.shape(DS.Radius.panel))
        .dsScreenMargin()
        .padding(.bottom, DS.Space.s)
        .dsReadableWidth(DS.Size.chatWidth)
    }
}
