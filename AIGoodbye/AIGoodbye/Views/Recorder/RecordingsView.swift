//
//  RecordingsView.swift
//  AIGoodbye
//
//  The library of private recordings: browse, search, play, summarize,
//  export, and add to the Knowledge Library so the AI can answer questions
//  about them in any conversation.
//

import SwiftUI
import AVFoundation
import Combine
import MediaPlayer
import UIKit
import UniformTypeIdentifiers
import os

struct RecordingsView: View {
    @EnvironmentObject var appState: AppState
    /// The switches that decide what this screen may say about where
    /// data is kept (`ScreenTruth`).
    @ScreenTruth.Watching private var truth
    @ObservedObject private var store = RecordingStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var showingRecorder = false
    @State private var confirmDeleteAll = false
    /// A delete (or delete all) that could not be written; the recordings
    /// are still there, and the alert says why.
    @State private var deleteFailed = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The recordings to list, each with the passage the search found in it.
    /// Every word of the query has to be somewhere in the title, the
    /// transcript or the summary.
    private var results: [(recording: Recording, hit: RecordingSearch.Hit?)] {
        guard isSearching else { return store.recordings.map { ($0, nil) } }
        let hits = RecordingSearch.search(query, in: store.recordings.map(\.searchEntry))
        return hits.compactMap { hit in
            store.recordings.first { $0.id == hit.id }.map { ($0, hit) }
        }
    }

    /// Asking needs words to answer from.
    private var hasTranscripts: Bool {
        store.recordings.contains { !$0.transcript.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.problem == .unreadable {
                    // Never show "no recordings yet" when the truth is that
                    // they couldn't be read. And never leave it at that: the
                    // usual cause (the app was started while the device was
                    // locked) is over by the time anyone reads this.
                    ScrollView {
                        DSBanner(
                            .error,
                            message: Text(store.storageError ?? ""),
                            actionTitle: Text("Try Again"),
                            action: { store.reload() }
                        )
                        .padding(DS.Space.l)
                        .dsReadableWidth()
                    }
                    .background(DS.Palette.backgroundGrouped)
                } else if store.recordings.isEmpty {
                    // The vocabulary list is worth reaching before the first
                    // recording, not only after one exists.
                    List {
                        Section {
                            emptyState.listRowBackground(Color.clear)
                        }
                        Section {
                            vocabularyLink
                        }
                    }
                } else {
                    list
                }
            }
            .navigationTitle(Text("Recordings"))
            .dsFittedBarTitle(Text("Recordings"))
            // Solid once the text is large: see `dsSolidBar`.
            .dsSolidBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Nothing is confirmed by leaving: a close button, not a checkmark.
                DSCloseToolbarItem { dismiss() }
                // The screen's main action, in the recorder's red, in the
                // bar at the bottom beside the search field, where a thumb
                // is: the place the system gives the one thing a list is
                // for. It used to be a small glyph among the top bar's
                // other glyphs. (The empty library has its own button.)
                // On a Mac the button is the first thing in the list
                // instead (`list`): its bars draw every item as a small
                // grey glyph, and it has no bottom bar to speak of.
                if !store.recordings.isEmpty, store.problem != .unreadable, !DeviceCapability.isMac {
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                    ToolbarSpacer(.fixed, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) {
                        Button("Record", systemImage: "record.circle") {
                            showingRecorder = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.Palette.recording)
                        .accessibilityLabel(Text("New recording"))
                    }
                }
            }
            .fullScreenCover(isPresented: $showingRecorder) {
                RecorderView()
                    .environmentObject(appState)
            }
            .alert("Couldn't delete", isPresented: $deleteFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.storageError ?? L10n.text("Your recordings couldn't be saved. The device may be out of space."))
            }
            .onAppear { store.reload() }
            // The files are encrypted until the device is first unlocked;
            // a library that could not be read then can be read now.
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )) { _ in
                store.reload()
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            DSEmptyState(
                systemImage: "waveform",
                title: Text("No recordings yet"),
                message: Text(verbatim: ScreenTruth.recorderEmpty(truth))
            )
            // Red, like the recorder's own button: the same action looks
            // the same in both places.
            Button {
                showingRecorder = true
            } label: {
                Label("Start Recording", systemImage: "record.circle")
            }
            .buttonStyle(.dsDestructive(size: .compact))
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, DS.Space.l)
    }

    private var vocabularyLink: some View {
        NavigationLink {
            VocabularyView()
        } label: {
            DSSettingsRow("Names and Words", systemImage: "character.book.closed")
        }
    }

    /// A search that matched nothing, as opposed to an empty library.
    private var searchCameUpEmpty: Bool {
        results.isEmpty && isSearching
    }

    private var list: some View {
        List {
            if store.problem == .saveFailed, let problem = store.storageError {
                // The recordings are all here and readable; it is the last
                // change that did not reach the disk. Said above the list,
                // not instead of it.
                Section {
                    DSBanner(.warning, message: Text(problem))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            if DeviceCapability.isMac, !isSearching {
                // The Mac's place for the screen's main action.
                Section {
                    Button {
                        showingRecorder = true
                    } label: {
                        Label("Start Recording", systemImage: "record.circle")
                    }
                    .buttonStyle(.dsDestructive(size: .compact))
                    .accessibilityLabel(Text("New recording"))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            // The recordings first: they are what this screen is for.
            Section {
                ForEach(results, id: \.recording.id) { result in
                    NavigationLink {
                        RecordingDetailView(recordingId: result.recording.id)
                            .environmentObject(appState)
                    } label: {
                        row(for: result.recording, hit: result.hit)
                    }
                }
                .onDelete { offsets in
                    // Map first: the offsets index the filtered results.
                    let doomed = offsets.map { results[$0].recording }
                    for recording in doomed where !store.delete(recording) {
                        deleteFailed = true
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    if store.unreadableCount > 0 {
                        // The number after a colon: no plural forms to get
                        // wrong in thirteen languages.
                        Text("Recordings that couldn't be read: \(store.unreadableCount). The file they are in has been kept on this device.")
                    }
                    if !store.recordings.isEmpty {
                        // Which backups: "excluded from backups" was
                        // said while Your Data backs recordings up.
                        Text(verbatim: ScreenTruth.recordings(truth))
                    }
                }
            }

            // Then what can be done with all of them.
            if !isSearching {
                Section {
                    if hasTranscripts {
                        NavigationLink {
                            RecordingsAskView()
                                .environmentObject(appState)
                        } label: {
                            DSSettingsRow(
                                "Ask Your Recordings", systemImage: "sparkle.magnifyingglass",
                                detail: Text("Answers from all transcripts, with the passages they come from.")
                            )
                        }
                    }
                    vocabularyLink
                }
            }

            if !store.recordings.isEmpty, !isSearching {
                Section {
                    Button(role: .destructive) {
                        confirmDeleteAll = true
                    } label: {
                        DSSettingsRow("Delete All Recordings", systemImage: "trash", tint: .danger)
                    }
                }
            }
        }
        .searchable(text: $query, prompt: Text("Search recordings"))
        // An overlay rather than a replacement: `searchable` lives on the
        // list, and swapping the list out would take the search field (and
        // the query) with it. Without this the rows simply vanished under the
        // search field, which reads as "the recordings are gone".
        .overlay {
            if searchCameUpEmpty {
                ContentUnavailableView.search(text: query)
                    .background(DS.Palette.backgroundGrouped)
            }
        }
        .alert("Delete all recordings?", isPresented: $confirmDeleteAll) {
            Button("Cancel", role: .cancel) {}
            Button("Delete All", role: .destructive) {
                if !store.deleteAll() { deleteFailed = true }
            }
        } message: {
            Text("Every transcript, summary and audio file will be permanently deleted.")
        }
    }

    /// The dot between two facts of a row.
    @ViewBuilder
    private var rowDot: some View {
        if !room.isTight {
            Text(verbatim: "·")
                .accessibilityHidden(true)
        }
    }

    private func row(for recording: Recording, hit: RecordingSearch.Hit? = nil) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(recording.title)
                .dsText(.body)
                .lineLimit(room.isTight ? 4 : 2)
            if let snippet = hit?.snippet {
                // The passage the search found, so the row says why it is
                // in the results.
                Text(verbatim: snippet)
                    .dsText(.detail)
                    .lineLimit(3)
            }
            // One line that wraps when it must. At the largest text sizes
            // one fact to a line, without the dots: wrapped, they hung at
            // the ends of the lines.
            let facts = room.isTight
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.xxs))
                : AnyLayout(DSFlow(spacing: DS.Space.xs))
            facts {
                Text(recording.createdAt.aigFormatted(date: .abbreviated, time: .shortened))
                rowDot
                Text(ConversationExporter.durationText(recording.duration))
                    .accessibilityLabel(Text(verbatim: Recording.spokenDuration(recording.duration)))
                if recording.issue == .transcriptionFailed {
                    rowDot
                    Text("No transcript yet")
                } else if recording.summary == nil {
                    rowDot
                    Text("No summary yet")
                }
                if recording.audioFileName != nil {
                    Image(systemName: "waveform")
                        .accessibilityHidden(true)
                }
            }
            .dsText(.meta)
        }
        .padding(.vertical, DS.Space.xxs)
        // One stop per recording: title, date, length and summary state read
        // together, instead of the dots and the waveform glyph as separate
        // elements and "1:23" read as a time of day.
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Detail

struct RecordingDetailView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var store = RecordingStore.shared
    @ObservedObject private var library = KnowledgeLibrary.shared
    @StateObject private var player = RecordingPlayer()

    let recordingId: UUID

    @State private var exportURL: URL?
    @State private var exportFailed = false
    /// The temporary, title-named copy of the audio handed to the share sheet.
    @State private var sharedAudioCopy: URL?
    @State private var isSummarizing = false
    @State private var summaryStep = ""
    @State private var summaryProgress: Double = 0
    @State private var summaryFailed: String?
    @State private var summaryTask: Task<Void, Never>?
    @State private var renaming = false
    @State private var draftTitle = ""
    @State private var audioMissing = false
    /// Where the playback slider's thumb is while a finger drags it.
    @State private var scrubPosition: TimeInterval?
    @State private var isScrubbing = false
    /// Transcribing the kept audio again ("Try again").
    @State private var isTranscribing = false
    @State private var transcribeProgress: Double = 0
    @State private var transcribeFailed: String?
    @State private var transcribeTask: Task<Void, Never>?
    /// Something the user asked for did not happen; said in an alert.
    @State private var actionFailed: String?
    /// Which of the two texts is shown when a recording has both.
    @State private var pane: Pane = .summary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    private enum Pane: Hashable { case summary, transcript }

    private var recording: Recording? {
        store.recordings.first { $0.id == recordingId }
    }

    /// Derived from the stored recording, not local state, so leaving and
    /// returning can't add a second copy to the library.
    private var addedToLibrary: Bool {
        guard let documentId = recording?.libraryDocumentId else { return false }
        return library.documents.contains { $0.id == documentId }
    }

    var body: some View {
        Group {
            if let recording {
                content(for: recording)
            } else {
                // Deleted while open.
                Text("This recording is no longer available.")
                    .dsText(.detail)
            }
        }
        .navigationTitle(Text("Recording"))
        .dsFittedBarTitle(Text("Recording"))
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // What leaves the app, and the title, live in the bar: six
            // command rows under the summary pushed the text off the page.
            if let recording {
                ToolbarItem(placement: .primaryAction) {
                    exportMenu(for: recording)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("Rename", systemImage: "pencil") {
                        draftTitle = recording.title
                        renaming = true
                    }
                }
            }
        }
        .onDisappear {
            summaryTask?.cancel()
            transcribeTask?.cancel()
            player.stop()
            removeSharedAudioCopy()
        }
        .sheet(item: $exportURL) { url in
            ShareSheet(items: [url])
        }
        .alert(
            "That didn't work",
            isPresented: Binding(get: { actionFailed != nil }, set: { if !$0 { actionFailed = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionFailed ?? "")
        }
        .alert("Couldn't export this recording", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again.")
        }
        .sheet(isPresented: $renaming) {
            TextEntrySheet(
                title: "Rename recording",
                placeholder: "Title",
                actionTitle: "Save",
                initialText: draftTitle
            ) { title in
                guard let current = recording else { return }
                // An empty title is simply not applied; a title that could
                // not be written is said.
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !store.rename(id: current.id, to: trimmed) {
                    actionFailed = store.storageError
                        ?? L10n.text("Your recordings couldn't be saved. The device may be out of space.")
                }
            }
        }
    }

    private func content(for recording: Recording) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                header(for: recording)

                if recording.audioFileName != nil {
                    playerControls(for: recording)
                }

                if recording.issue != nil || isTranscribing || transcribeFailed != nil {
                    transcriptionCard(for: recording)
                }

                if isSummarizing {
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        DSProgressRow(
                            title: Text(summaryStep.isEmpty
                                        ? ScreenTruth.summarizing(onAnotherDevice: appState.engine.selectedModel.backend == .deviceLink)
                                        : summaryStep),
                            progress: summaryProgress
                        )
                        Button {
                            summaryTask?.cancel()
                            isSummarizing = false
                        } label: {
                            Text("Stop")
                        }
                        .buttonStyle(.dsSecondary(.compact))
                        .accessibilityLabel(Text("Stop summarizing"))
                    }
                    .dsCard(.grouped)
                }

                if let failure = summaryFailed {
                    DSBanner(.warning, message: Text(failure))
                }

                texts(for: recording)

                actions(for: recording)
            }
            .padding(DS.Space.l)
            .dsReadableWidth()
        }
        .background(DS.Palette.backgroundGrouped.ignoresSafeArea())
    }

    /// The summary and the transcript. With both, a switch between the
    /// two and the chosen one on a card; the summary used to lie on the
    /// bare page with the transcript folded away under it.
    @ViewBuilder
    private func texts(for recording: Recording) -> some View {
        let summary = recording.summary.flatMap { $0.isEmpty ? nil : $0 }
        if let summary, !recording.transcript.isEmpty {
            if room.isTight {
                // A segmented control's labels do not grow with the text
                // size; a menu's do.
                Picker("Shown text", selection: $pane) {
                    Text("Summary").tag(Pane.summary)
                    Text("Transcript").tag(Pane.transcript)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minHeight: DS.Size.touchTarget)
            } else {
                Picker("Shown text", selection: $pane) {
                    Text("Summary").tag(Pane.summary)
                    Text("Transcript").tag(Pane.transcript)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if pane == .summary {
                MarkdownText(content: summary)
                    .dsCard(.grouped)
            } else {
                transcriptCard(recording.transcript)
            }
        } else if let summary {
            MarkdownText(content: summary)
                .dsCard(.grouped)
        } else if !recording.transcript.isEmpty {
            if !RecordingSummarizer.isWorthSummarizing(recording.transcript) {
                // A summary of a sentence or two is only an invitation
                // to invent; the transcript below is the record.
                Text("Short recordings aren't summarized. The transcript says it all.")
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !isSummarizing {
                Button {
                    summarize(recording)
                } label: {
                    Label("Summarize with AI", systemImage: "sparkles")
                }
                .buttonStyle(.dsPrimary)
            }
            transcriptCard(recording.transcript)
        }
    }

    private func transcriptCard(_ transcript: String) -> some View {
        Text(transcript)
            .dsText(.body)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard(.grouped)
    }

    /// The recording has audio but no words, or not all of them. Says so,
    /// and offers to run the speech engine over the kept audio again.
    private func transcriptionCard(for recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            if isTranscribing {
                DSProgressRow(
                    title: Text("Transcribing the audio on this device..."),
                    progress: transcribeProgress
                )
                Button {
                    transcribeTask?.cancel()
                    isTranscribing = false
                } label: {
                    Text("Stop")
                }
                .buttonStyle(.dsSecondary(.compact))
                .accessibilityLabel(Text("Stop transcribing"))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DS.Palette.warning)
                        .accessibilityHidden(true)
                    Text(recording.issue == .transcriptionIncomplete
                        ? L10n.text("Transcription stopped partway through this recording. The audio has all of it.")
                        : L10n.text("No words were recognized in this recording. The audio is saved."))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(DS.TextRole.detail.font)
                if let failure = transcribeFailed {
                    Text(failure)
                        .dsText(.support)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if recording.audioFileName != nil {
                    Button {
                        transcribeAgain(recording)
                    } label: {
                        Label(
                            recording.issue == .transcriptionIncomplete
                                ? L10n.text("Transcribe Again")
                                : L10n.text("Try Again"),
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .buttonStyle(.dsSecondary)
                }
            }
        }
        .dsCard(.grouped)
    }

    /// The speech language of a recording. Recovered recordings carry the
    /// app language's code ("auto", "de"); the others a locale's.
    private func speechLocale(for recording: Recording) -> Locale {
        if let language = AppLanguage(rawValue: recording.languageCode) {
            return VoiceService.voiceLocale(for: language)
        }
        return Locale(identifier: recording.languageCode)
    }

    private func transcribeAgain(_ recording: Recording) {
        guard let name = recording.audioFileName, !isTranscribing else { return }
        transcribeFailed = nil
        transcribeProgress = 0
        isTranscribing = true
        player.pause()
        let id = recording.id
        let url = RecordingStore.audioURL(named: name)
        let locale = speechLocale(for: recording)
        let vocabulary = store.customVocabulary
        transcribeTask = Task {
            defer { isTranscribing = false }
            do {
                let output = try await FileTranscriber.transcribe(
                    audio: url, locale: locale, vocabulary: vocabulary
                ) { fraction in
                    transcribeProgress = fraction
                }
                guard !Task.isCancelled else { return }
                let saved = store.modify(id: id) { recording in
                    // Only replace a title the user hasn't already chosen.
                    let untitled = recording.title == RecordingSummarizer.fallbackTitle(
                        from: recording.transcript, date: recording.createdAt
                    )
                    recording.transcript = output.text
                    recording.segments = output.segments.isEmpty ? nil : output.segments
                    recording.issue = nil
                    // A summary of the shorter transcript no longer says
                    // what the recording says.
                    recording.summary = nil
                    if untitled {
                        recording.title = RecordingSummarizer.fallbackTitle(from: output.text, date: recording.createdAt)
                    }
                }
                if !saved {
                    transcribeFailed = store.storageError
                        ?? L10n.text("Your recordings couldn't be saved. The device may be out of space.")
                }
            } catch is CancellationError {
                // Left as it was.
            } catch let error as FileTranscriber.Failure {
                transcribeFailed = error.errorDescription
            } catch {
                transcribeFailed = L10n.text("The audio couldn't be transcribed right now. It is kept, and you can try again.")
            }
        }
    }

    private func header(for recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(recording.title)
                .dsText(.title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("\(recording.createdAt.aigFormatted(date: .abbreviated, time: .shortened)) · \(ConversationExporter.durationText(recording.duration))")
                .dsText(.meta)
                .accessibilityLabel(Text(verbatim: recording.createdAt.aigFormatted(date: .abbreviated, time: .shortened)
                    + ", " + Recording.spokenDuration(recording.duration)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The position the slider shows: where the finger is while scrubbing,
    /// otherwise where playback is.
    private var shownPosition: TimeInterval {
        min(scrubPosition ?? player.position, max(player.duration, 0))
    }

    private func playerControls(for recording: Recording) -> some View {
        VStack(spacing: DS.Space.s) {
            if player.failed {
                DSBanner(.warning, message: Text("The audio for this recording is missing."))
            } else {
                // Minute 47 of a lecture used to mean playing from the start.
                // Seeks when the finger lifts, not on every pixel of the drag;
                // VoiceOver's swipe up/down (no drag) seeks straight away.
                Slider(
                    value: Binding(
                        get: { shownPosition },
                        set: { value in
                            if isScrubbing { scrubPosition = value } else { player.seek(to: value) }
                        }
                    ),
                    in: 0...max(player.duration, 0.1),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            if let target = scrubPosition { player.seek(to: target) }
                            scrubPosition = nil
                        }
                    }
                )
                .tint(DS.Palette.accent)
                .disabled(player.duration <= 0)
                .accessibilityLabel(Text("Playback position"))
                .accessibilityValue(Text(verbatim: L10n.text(
                    "\(Recording.spokenDuration(shownPosition)) of \(Recording.spokenDuration(player.duration))"
                )))

                HStack {
                    Text(verbatim: ConversationExporter.durationText(shownPosition))
                    Spacer()
                    Text(verbatim: ConversationExporter.durationText(player.duration))
                }
                .dsText(.meta)
                .monospacedDigit()
                // The slider's value already says both.
                .accessibilityHidden(true)
            }

            HStack(spacing: DS.Space.m) {
                skipButton(back: true)

                Button {
                    if player.isPlaying {
                        player.pause()
                    } else if let name = recording.audioFileName {
                        player.play(url: RecordingStore.audioURL(named: name), title: recording.title)
                    }
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.dsIcon(.filled))
                .accessibilityLabel(Text(player.isPlaying ? L10n.text("Pause") : L10n.text("Play")))

                skipButton(back: false)

                Spacer(minLength: 0)

                rateMenu
            }
            .disabled(player.failed)
        }
        .dsCard(.grouped)
        .onAppear {
            // Opened, not played: the length is known and the slider works
            // before the first tap on Play.
            if let name = recording.audioFileName {
                player.load(url: RecordingStore.audioURL(named: name))
            }
        }
    }

    private func skipButton(back: Bool) -> some View {
        Button {
            player.skip(by: back ? -RecordingPlayer.skipInterval : RecordingPlayer.skipInterval)
        } label: {
            Image(systemName: back ? "gobackward.15" : "goforward.15")
        }
        .buttonStyle(.dsIcon)
        .disabled(player.duration <= 0)
        .accessibilityLabel(Text(back ? L10n.text("Back 15 seconds") : L10n.text("Forward 15 seconds")))
    }

    private var rateMenu: some View {
        Menu {
            Picker("Playback speed", selection: Binding(
                get: { player.rate },
                set: { player.setRate($0) }
            )) {
                ForEach(RecordingPlayer.rates, id: \.self) { rate in
                    Text(verbatim: Self.rateLabel(rate)).tag(rate)
                }
            }
        } label: {
            Text(verbatim: Self.rateLabel(player.rate))
                .font(DS.TextRole.detail.font.weight(.semibold))
                .foregroundStyle(DS.Palette.accent)
                .monospacedDigit()
                .dsTouchTarget()
        }
        .accessibilityLabel(Text("Playback speed"))
        .accessibilityValue(Text(verbatim: Self.rateLabel(player.rate)))
    }

    /// "1.5×", with the decimal separator of the app's language.
    private static func rateLabel(_ rate: Float) -> String {
        Double(rate).formatted(.number.precision(.fractionLength(0...2)).locale(L10n.locale)) + "×"
    }

    /// What is done with the text, under the text: two rows. Copying,
    /// sharing and renaming are in the bar (`exportMenu`).
    @ViewBuilder
    private func actions(for recording: Recording) -> some View {
        let canAdd = !recording.transcript.isEmpty
        let canSummarizeAgain = recording.summary != nil && !recording.transcript.isEmpty
        if canAdd || canSummarizeAgain {
            VStack(spacing: 0) {
                if canAdd {
                    actionRow(
                        addedToLibrary ? "Added to Knowledge Library" : "Add to Knowledge Library",
                        systemImage: addedToLibrary ? "checkmark.circle" : "books.vertical",
                        tint: addedToLibrary ? .success : .accent
                    ) {
                        guard !addedToLibrary else { return }
                        Task {
                            do {
                                let added = try await library.add(
                                    name: recording.title,
                                    fullText: recording.transcript
                                )
                                // Remembered so deleting the recording also deletes
                                // this copy of the transcript.
                                store.modify(id: recording.id) { $0.libraryDocumentId = added.id }
                            } catch {
                                // The row used to do nothing at all when this failed.
                                RecorderLog.log.error("Adding a transcript to the library failed: \(error.localizedDescription, privacy: .public)")
                                actionFailed = L10n.text("The transcript couldn't be added to the Knowledge Library. The device may be out of space.")
                            }
                        }
                    }
                    .disabled(addedToLibrary)
                }
                if canAdd, canSummarizeAgain {
                    Divider()
                }
                if canSummarizeAgain {
                    actionRow("Summarize Again", systemImage: "arrow.clockwise") {
                        summarize(recording)
                    }
                    .disabled(isSummarizing)
                }
            }
            .dsCard(.grouped, padding: DS.Space.m)
        }
    }

    /// Every way a recording leaves the app, in one menu in the bar:
    /// copying the texts, the audio, and the document formats.
    private func exportMenu(for recording: Recording) -> some View {
        Menu {
            Section {
                if let summary = recording.summary, !summary.isEmpty {
                    Button {
                        copyLocally(summary)
                    } label: {
                        Label("Copy Summary", systemImage: "doc.on.clipboard")
                    }
                }
                if !recording.transcript.isEmpty {
                    Button {
                        copyLocally(recording.transcript)
                    } label: {
                        Label("Copy Transcript", systemImage: "doc.on.doc")
                    }
                }
                if let audioName = recording.audioFileName {
                    // "Keep the audio" was on, but the audio could never leave
                    // the app - a journalist couldn't hand the interview to an
                    // editor, nobody could archive it.
                    Button {
                        shareAudio(named: audioName, title: recording.title)
                    } label: {
                        Label("Share Audio", systemImage: "waveform")
                    }
                }
            }
            Section {
                Button {
                    export(recording, as: .word)
                } label: {
                    Label("Word document", systemImage: "doc.richtext")
                }
                Button {
                    if let url = ConversationExporter.pdfFile(for: recording) {
                        exportURL = url
                    } else {
                        exportFailed = true
                    }
                } label: {
                    Label("PDF", systemImage: "doc.viewfinder")
                }
                Button {
                    export(recording, as: .markdown)
                } label: {
                    Label("Markdown", systemImage: "doc.text")
                }
                Button {
                    export(recording, as: .text)
                } label: {
                    Label("Plain text", systemImage: "doc.plaintext")
                }
            }
            if !recording.transcript.isEmpty {
                Section {
                    Button {
                        export(recording, as: .srt)
                    } label: {
                        Label("Subtitles (SRT)", systemImage: "captions.bubble")
                    }
                    Button {
                        export(recording, as: .webVTT)
                    } label: {
                        Label("Subtitles (WebVTT)", systemImage: "captions.bubble")
                    }
                } header: {
                    // Recordings from before 4.0 have no word times; their
                    // subtitles are spread evenly, and the menu says so.
                    if recording.segments?.isEmpty ?? true {
                        Text("Approximate times")
                    }
                }
            }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .accessibilityLabel(Text("Export"))
        .accessibilityHint(Text("Word, PDF, Markdown, plain text or subtitles"))
    }

    private func export(_ recording: Recording, as format: RecordingExporter.Format) {
        if let url = RecordingExporter.file(for: recording.exportContent, format: format) {
            exportURL = url
        } else {
            exportFailed = true
        }
    }

    /// Local only, and short-lived: the plain clipboard syncs to the user's
    /// other devices through Apple's servers, which is exactly what this app
    /// promises not to do.
    private func copyLocally(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(300)
            ]
        )
    }

    /// Share a copy named after the recording - the stored file is a UUID,
    /// which means nothing to whoever receives it.
    private func shareAudio(named name: String, title: String) {
        removeSharedAudioCopy()
        let source = RecordingStore.audioURL(named: name)
        // With the file's own extension: audio whose rewrapping failed is
        // still an `.aac` stream, and calling it `.m4a` makes players refuse it.
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(Self.audioFileName(for: title))
            .appendingPathExtension((name as NSString).pathExtension.isEmpty ? "m4a" : (name as NSString).pathExtension)
        do {
            if FileManager.default.fileExists(atPath: copy.path) {
                try FileManager.default.removeItem(at: copy)
            }
            // A clone on the same volume, so even hours of audio are instant.
            try FileManager.default.copyItem(at: source, to: copy)
            sharedAudioCopy = copy
            exportURL = copy
        } catch {
            RecorderLog.log.error("The audio could not be copied for sharing: \(error.localizedDescription, privacy: .public)")
            exportFailed = true
        }
    }

    /// The audio is the most sensitive thing in a recording, so its shared
    /// copy is removed once the user leaves the recording (or shares again)
    /// - not when the share sheet closes, which can be while AirDrop or Mail
    /// is still reading it.
    private func removeSharedAudioCopy() {
        guard let copy = sharedAudioCopy else { return }
        do {
            try FileManager.default.removeItem(at: copy)
        } catch {
            // In the temporary folder, which the system empties; logged so
            // a pattern would show.
            RecorderLog.log.error("A shared audio copy could not be removed: \(error.localizedDescription, privacy: .public)")
        }
        sharedAudioCopy = nil
    }

    private static func audioFileName(for title: String) -> String {
        let cleaned = title
            .components(separatedBy: CharacterSet(charactersIn: "/\\?%*|\"<>:"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? L10n.text("Recording") : String(cleaned.prefix(60)))
    }

    /// A command as a row: a tinted tile and a title in the text colour,
    /// as in Settings and in a project.
    private func actionRow(
        _ title: LocalizedStringKey, systemImage: String, tint: DSTint = .accent, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            DSSettingsRow(title, systemImage: systemImage, tint: tint)
                .frame(maxWidth: .infinity, minHeight: DS.Size.touchTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.dsRow)
    }

    private func summarize(_ recording: Recording) {
        summaryFailed = nil
        summaryProgress = 0
        summaryStep = ""
        isSummarizing = true
        let id = recording.id
        let transcript = recording.transcript
        let languageCode = recording.languageCode
        summaryTask = Task {
            do {
                let outcome = try await RecordingSummarizer.summarize(
                    transcript: transcript,
                    languageCode: languageCode,
                    engine: appState.engine,
                    progress: { value, step in
                        summaryProgress = value
                        summaryStep = step
                    }
                )
                guard !Task.isCancelled else { return }
                // Read back through the store: the user may have renamed the
                // recording while this was running.
                store.modify(id: id) { recording in
                    recording.summary = outcome.summary
                    // Only replace a title the user hasn't already chosen.
                    if recording.title == RecordingSummarizer.fallbackTitle(from: transcript) {
                        recording.title = outcome.title
                    }
                }
                ReviewPrompter.noteCompletedAnswer()
            } catch is CancellationError {
                // Left as it was.
            } catch let error as RecordingSummarizer.SummarizerError {
                // Says what to do (download the model from the chat screen,
                // wait for the other task) rather than a generic shrug.
                summaryFailed = error.errorDescription
            } catch {
                summaryFailed = L10n.text("The summary couldn't be made right now. The recording and transcript are safe.")
            }
            isSummarizing = false
        }
    }
}

// MARK: - Playback

@MainActor
final class RecordingPlayer: NSObject, ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var rate: Float = 1
    /// Set when the audio file is gone, so the UI can say so instead of
    /// showing a play button that does nothing.
    @Published private(set) var failed = false

    /// The speeds every voice-memo app offers; 1.5x and 2x are how most
    /// people re-listen to a lecture or a meeting.
    static let rates: [Float] = [1, 1.25, 1.5, 2]
    static let skipInterval: TimeInterval = 15

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var ownsSession = false
    private var title = ""
    private var interruptionObserver: NSObjectProtocol?

    private struct RemoteTarget {
        let command: MPRemoteCommand
        let token: Any
    }
    private var remoteTargets: [RemoteTarget] = []

    private enum RemoteAction: Sendable {
        case play, pause, toggle, skipForward, skipBackward, seek
    }

    /// Open `url` without playing it, so the length is known and the slider
    /// works before the first tap on Play. Never touches the audio session.
    @discardableResult
    func load(url: URL) -> Bool {
        if let player, player.url == url { return true }
        guard FileManager.default.fileExists(atPath: url.path) else {
            failed = true
            return false
        }
        let newPlayer: AVAudioPlayer
        do {
            newPlayer = try AVAudioPlayer(contentsOf: url)
        } catch {
            RecorderLog.log.error("A recording's audio could not be opened: \(error.localizedDescription, privacy: .public)")
            failed = true
            return false
        }
        newPlayer.delegate = self
        // Must be set before `prepareToPlay`, or every rate but 1x is
        // silently ignored.
        newPlayer.enableRate = true
        newPlayer.rate = rate
        newPlayer.prepareToPlay()
        player = newPlayer
        failed = false
        duration = newPlayer.duration
        position = 0
        return true
    }

    @discardableResult
    func play(url: URL, title: String) -> Bool {
        guard load(url: url) else { return false }
        self.title = title
        return resume()
    }

    /// Continue the loaded file from where it is.
    @discardableResult
    private func resume() -> Bool {
        guard let player else { return false }
        // Every time, not only for a new file: a phone call in between
        // deactivates the session, and playing on an inactive one is silent.
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Playing goes ahead: on an inactive session it is at worst
            // silent, and the next tap on Play tries again.
            RecorderLog.log.error("The playback session could not be activated: \(error.localizedDescription, privacy: .public)")
        }
        ownsSession = true
        player.rate = rate
        player.play()
        isPlaying = true
        startTimer()
        observeInterruptions()
        registerRemoteCommands()
        updateNowPlaying()
        return true
    }

    func pause() {
        player?.pause()
        isPlaying = false
        timer?.invalidate(); timer = nil
        syncPosition()
        updateNowPlaying()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(time, 0), player.duration)
        syncPosition()
        updateNowPlaying()
    }

    func skip(by seconds: TimeInterval) {
        guard let player else { return }
        seek(to: player.currentTime + seconds)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        player?.rate = newRate
        updateNowPlaying()
    }

    func stop() {
        player?.stop()
        player = nil
        isPlaying = false
        position = 0
        duration = 0
        timer?.invalidate(); timer = nil
        // Lock-screen controls and the Now Playing card belong to this
        // screen; nothing is left behind pointing at a closed recording.
        removeRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        // Only release the session if this player took it; another screen
        // may be mid-sentence behind us.
        if ownsSession {
            ownsSession = false
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                RecorderLog.log.info("The playback session was not released: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func syncPosition() {
        position = player?.currentTime ?? 0
    }

    private func startTimer() {
        timer?.invalidate()
        let tick = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            let owner = self
            Task { @MainActor in
                guard let owner, let player = owner.player else { return }
                owner.position = player.currentTime
            }
        }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    // MARK: Interruptions

    /// A call or Siri pauses the player underneath us; without this the
    /// screen kept showing Pause and the timer kept ticking over silence.
    private func observeInterruptions() {
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            // A Notification is not Sendable; only the value crosses.
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let owner = self
            Task { @MainActor in owner?.handleInterruption(raw) }
        }
    }

    private func handleInterruption(_ rawType: UInt?) {
        guard let raw = rawType,
              AVAudioSession.InterruptionType(rawValue: raw) == .began,
              isPlaying else { return }
        isPlaying = false
        timer?.invalidate(); timer = nil
        syncPosition()
        updateNowPlaying()
    }

    // MARK: Lock screen and headphones

    /// Play, pause and skip from the lock screen, Control Center and
    /// AirPods. Registered on the first play, removed in `stop`.
    private func registerRemoteCommands() {
        guard remoteTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        let interval = [NSNumber(value: Self.skipInterval)]
        center.skipForwardCommand.preferredIntervals = interval
        center.skipBackwardCommand.preferredIntervals = interval
        addRemoteTarget(center.playCommand, .play)
        addRemoteTarget(center.pauseCommand, .pause)
        addRemoteTarget(center.togglePlayPauseCommand, .toggle)
        addRemoteTarget(center.skipForwardCommand, .skipForward)
        addRemoteTarget(center.skipBackwardCommand, .skipBackward)
        addRemoteTarget(center.changePlaybackPositionCommand, .seek)
    }

    private func addRemoteTarget(_ command: MPRemoteCommand, _ action: RemoteAction) {
        command.isEnabled = true
        let token = command.addTarget { [weak self] event in
            // Read here; the event object itself does not cross into the task.
            let target = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
            let owner = self
            Task { @MainActor in owner?.performRemote(action, seekTarget: target) }
            return .success
        }
        remoteTargets.append(RemoteTarget(command: command, token: token))
    }

    private func removeRemoteCommands() {
        for target in remoteTargets {
            target.command.removeTarget(target.token)
        }
        remoteTargets.removeAll()
    }

    private func performRemote(_ action: RemoteAction, seekTarget: TimeInterval?) {
        switch action {
        case .play:
            if !isPlaying { resume() }
        case .pause:
            if isPlaying { pause() }
        case .toggle:
            if isPlaying { pause() } else { resume() }
        case .skipForward:
            skip(by: Self.skipInterval)
        case .skipBackward:
            skip(by: -Self.skipInterval)
        case .seek:
            if let seekTarget { seek(to: seekTarget) }
        }
    }

    private func updateNowPlaying() {
        // Only once this screen has played something: loading a file to
        // show its length must not put a card on the lock screen.
        guard !remoteTargets.isEmpty, let player else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]
    }
}

extension RecordingPlayer: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            isPlaying = false
            self.player?.currentTime = 0
            position = 0
            timer?.invalidate(); timer = nil
            updateNowPlaying()
        }
    }
}
