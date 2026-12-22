//
//  RecordingsAskView.swift
//  AIGoodbye
//
//  "Ask your recordings": one question, answered from every transcript at
//  once, with the recordings and the passages the answer comes from shown
//  underneath it. See `RecordingAsk` for how an answer is made.
//

import SwiftUI
import os

struct RecordingsAskView: View {
    @EnvironmentObject var appState: AppState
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isAnswering
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if exchanges.isEmpty {
                            introduction
                        }
                        ForEach(exchanges) { exchange in
                            exchangeView(exchange)
                                .id(exchange.id)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: exchanges.count) { _, _ in
                    guard let last = exchanges.last else { return }
                    // Reduce Motion: the new question is simply there.
                    if reduceMotion {
                        proxy.scrollTo(last.id, anchor: .top)
                    } else {
                        withAnimation { proxy.scrollTo(last.id, anchor: .top) }
                    }
                }
            }

            Divider()

            inputBar
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Text("Ask your recordings"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { task?.cancel() }
    }

    private var introduction: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Ask something that was said in a recording. The answer comes from your transcripts only, on this device, and shows the passages it is based on.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.horizontal, 16)
    }

    private func exchangeView(_ exchange: Exchange) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(exchange.question)
                .font(.headline)
                .textSelection(.enabled)
                .accessibilityLabel(Text("Your question: \(exchange.question)"))

            if let failure = exchange.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let answer = exchange.answer {
                MarkdownText(content: answer.text)
                    .textSelection(.enabled)

                if !answer.unsupported.isEmpty {
                    // The one invention that can be found exactly: a number
                    // in the answer that is in none of the passages.
                    Label {
                        Text(verbatim: phrases.notInPassages + " " + answer.unsupported.joined(separator: ", "))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.footnote)
                    .foregroundStyle(.orange)
                }

                if !answer.sources.isEmpty {
                    Text("Sources")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(answer.sources) { source in
                        sourceRow(source)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking through your recordings...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
    }

    /// A passage the answer rests on: which recording, when, and the words
    /// themselves. Opens the recording.
    private func sourceRow(_ source: RecordingAsk.Source) -> some View {
        NavigationLink {
            RecordingDetailView(recordingId: source.recordingId)
                .environmentObject(appState)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(source.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(verbatim: sourceDetail(source))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: "\u{201C}\(source.quote)\u{201D}")
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemGroupedBackground)))
        }
        .buttonStyle(.plain)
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

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(L10n.text("Ask about your recordings"), text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .focused($fieldIsFocused)
                .submitLabel(.send)
                .onSubmit { send() }
                .accessibilityLabel(Text("Your question"))

            if isAnswering {
                Button {
                    stop()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 30))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.tintedRed)
                .accessibilityLabel(Text("Stop"))
            } else {
                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(canSend ? Color.tintedBlue : Color.secondary)
                .disabled(!canSend)
                .accessibilityLabel(Text("Ask"))
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func send() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }
        draft = ""
        isAnswering = true
        // The answer appears where the keyboard is.
        fieldIsFocused = false
        let exchange = Exchange(question: question)
        exchanges.append(exchange)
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
            } catch is CancellationError {
                update(exchange.id) { $0.failure = L10n.text("Stopped.") }
            } catch let error as RecordingAsk.AskError {
                update(exchange.id) { $0.failure = error.errorDescription }
            } catch {
                // The error itself, never the question or a transcript.
                RecorderLog.log.error("Asking the recordings failed: \(String(describing: error), privacy: .public)")
                update(exchange.id) {
                    $0.failure = L10n.text("The answer couldn't be made right now. Your recordings are untouched.")
                }
            }
        }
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
