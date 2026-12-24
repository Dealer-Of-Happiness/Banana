//
//  RecorderView.swift
//  AIGoodbye
//
//  Record a meeting, lecture or appointment and get a transcript, summary and
//  action items without a single byte leaving the device. This is the feature
//  for people who are not allowed to use cloud transcription at all:
//  clinicians, lawyers, therapists, journalists and their sources.
//

import SwiftUI
import AVFoundation
import Speech
import UIKit
import os

struct RecorderView: View {
    @EnvironmentObject var appState: AppState
    /// The switches that decide what this screen may say about where
    /// data is kept (`ScreenTruth`).
    @ScreenTruth.Watching private var truth
    @StateObject private var recorder = RecordingService()
    @ObservedObject private var store = RecordingStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    @Environment(\.dsAnimate) private var animate
    /// The timer: large, and growing with the text size up to a point
    /// (`timerSize`), so it never pushes the controls off the screen.
    @ScaledMetric(relativeTo: .largeTitle) private var scaledTimer: CGFloat = 52

    enum Stage: Equatable { case ready, capturing, saving, finished }

    @State private var stage: Stage = .ready
    @State private var permissionDenied = false
    @State private var savedId: UUID?
    @State private var summaryTask: Task<Void, Never>?
    @State private var summaryProgress: Double = 0
    @State private var summaryStep = ""
    @State private var summaryFailed: String?
    @State private var nothingCaptured = false
    @State private var isStopping = false
    @State private var isStarting = false
    @State private var saveFailed: String?
    @State private var confirmingDiscard = false
    @State private var showingRecovery = false
    @State private var recoveryFailed = false
    /// Held across a failed save, so the transcript isn't lost with the alert.
    @State private var unsaved: Recording?

    private var saved: Recording? {
        savedId.flatMap { id in store.recordings.first { $0.id == id } }
    }

    /// True from the tap on Start until audio is actually being captured.
    private var isPreparing: Bool { recorder.phase == .preparing || isStarting }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .ready, .capturing: captureScreen
                case .saving, .finished: resultScreen
                }
            }
            .navigationTitle(Text("Record"))
            .dsFittedBarTitle(Text("Record"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Icon and title both: on iPhone Duo the system shows only
                // the icon in its vertical bar, and a text-only button
                // would vanish from the closed phone entirely.
                ToolbarItem(placement: .cancellationAction) {
                    // The system's close button in every stage. It used to
                    // turn into a checkmark once the recording was saved,
                    // though nothing is confirmed by leaving.
                    Button(role: .close) {
                        close()
                    }
                    .accessibilityLabel(Text("Close recorder"))
                    .disabled(isStopping)
                    // Anchored to the button it belongs to. Attached to the
                    // whole screen, the popover a wide window turns this
                    // into pointed at the middle of the display - on an
                    // iPhone Duo folded like a book, that is the hinge.
                    .confirmationDialog(
                        "Discard this recording?",
                        isPresented: $confirmingDiscard,
                        titleVisibility: .visible
                    ) {
                        Button("Save and close") {
                            Task {
                                await stopRecording()
                                // Only leave if it actually saved. Dismissing
                                // here regardless took the failure alert - and
                                // the only in-memory copy of the transcript -
                                // away with the sheet.
                                guard saveFailed == nil, unsaved == nil, !nothingCaptured else { return }
                                close(force: true)
                            }
                        }
                        Button("Discard recording", role: .destructive) { close(force: true) }
                        Button("Keep recording", role: .cancel) {}
                    } message: {
                        Text("This recording hasn't been saved yet.")
                    }
                }
            }
            .alert("Nothing was recorded", isPresented: $nothingCaptured) {
                Button("OK", role: .cancel) {}
            } message: {
                // Only ever reached when the microphone delivered silence, so
                // the advice is true. Sound that couldn't be recognized is
                // saved as audio instead and never lands here.
                Text("No sound reached the microphone, so nothing was saved. Check that it isn't covered or in use by another app.")
            }
            .alert(
                "Couldn't save this recording",
                isPresented: Binding(get: { saveFailed != nil }, set: { if !$0 { saveFailed = nil } })
            ) {
                // The recording is still held in `unsaved`, so retrying is a
                // real option rather than a polite fiction.
                Button("Try again") {
                    saveFailed = nil
                    Task { await retrySave() }
                }
                Button("Discard", role: .destructive) {
                    saveFailed = nil
                    if let name = unsaved?.audioFileName {
                        do {
                            try FileManager.default.removeItem(at: RecordingStore.audioURL(named: name))
                        } catch {
                            // Unreferenced audio is removed at the next launch.
                            RecorderLog.log.error("A discarded recording's audio could not be deleted: \(error.localizedDescription, privacy: .public)")
                        }
                    }
                    // The recording's id is its checkpoint's id, so only its
                    // own checkpoint goes - never one still awaiting recovery.
                    if let id = unsaved?.id { store.clearCheckpoint(id: id) }
                    unsaved = nil
                    stage = .ready
                }
                Button("Keep trying later", role: .cancel) { saveFailed = nil }
            } message: {
                Text(saveFailed ?? "")
            }
            .alert("Recover the interrupted recording?", isPresented: $showingRecovery) {
                Button("Recover") {
                    // Dated from when it was recorded, not from now - the same
                    // title the automatic recovery (on the next recording's
                    // start) would give it.
                    let recovered = store.recoverPendingCheckpoint(
                        title: RecordingSummarizer.fallbackTitle(
                            from: store.pendingCheckpoint?.transcript ?? "",
                            date: store.pendingCheckpoint?.startedAt ?? Date()
                        )
                    )
                    // Still on disk, untouched: it is offered again the next
                    // time this screen opens.
                    if !recovered { recoveryFailed = true }
                }
                Button("Delete", role: .destructive) { store.discardPendingCheckpoint() }
                Button("Decide later", role: .cancel) {}
            } message: {
                Text("AiGoodbye stopped while a recording was in progress. What was captured up to that point can be saved.")
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        .alert("Couldn't recover the recording", isPresented: $recoveryFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("It couldn't be saved to your recordings right now (the device may be out of space). It is still kept, and you'll be asked again.")
        }
        .onAppear {
            // Something interrupted a recording last time - a crash, running
            // out of memory, or a force quit. Whatever was captured is still
            // on disk; offer it rather than silently deleting it. (A library
            // that could not be read when the app started, because the device
            // was still locked, is read first: a recording made now has to
            // have somewhere to be saved.)
            store.reload()
            if store.pendingCheckpoint != nil { showingRecovery = true }
        }
        .onDisappear {
            summaryTask?.cancel()
            // Only throw away a recording that is still in progress: after
            // it has been saved, cancelling would delete its audio file.
            if recorder.phase != .idle && !isStopping { recorder.cancel() }
            ScreenAwake.set(.recorder, false)
        }
        .onChange(of: recorder.phase) { old, phase in
            // Keep the screen awake only while actually capturing.
            ScreenAwake.set(.recorder, (phase == .recording))
            // Said out loud for VoiceOver: the timer and the red bars
            // tell everyone else that it runs, or that it is held.
            switch phase {
            case .recording where old != .recording: announce(L10n.text("Recording"))
            case .paused: announce(L10n.text("Paused"))
            default: break
            }
        }
        .onChange(of: stage) { _, stage in
            if stage == .finished, saved != nil {
                announce(L10n.text("Saved to Recordings. You'll find it in the menu."))
            }
        }
        .onChange(of: recorder.reachedLimit) { _, hit in
            // Four hours is the cap: save what we have rather than leaving a
            // paused recording the user can't restart.
            if hit && stage == .capturing { Task { await stopRecording() } }
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back from Settings after granting permission.
            if phase == .active { permissionDenied = false }
        }
        .interactiveDismissDisabled(stage == .capturing || stage == .saving)
        // Siri, Shortcuts and the Live Activity's Stop button reach the
        // recorder through here (`RecordingSystemLink`).
        .modifier(RecordingSystemLink(
            recorder: recorder,
            canStart: { stage == .ready && !isPreparing && store.pendingCheckpoint == nil },
            start: beginRecording,
            stop: { summarize in await stopRecording(summarize: summarize) }
        ))
    }

    // MARK: - Capture

    /// Upright: timer, transcript, controls, top to bottom. Short and wide
    /// (a landscape phone, an iPhone Duo on its side): timer and controls in
    /// a column beside the transcript. Stacked, the fixed parts alone took
    /// about 330 of a landscape phone's 350 pt, and the speech-model
    /// download notice pushed Start recording off the bottom of the screen.
    @ViewBuilder
    private var captureScreen: some View {
        Group {
            if verticalSizeClass == .compact {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        statusBlock
                        Spacer(minLength: 0)
                        controlBlock
                    }
                    .frame(maxWidth: 360)

                    Divider()

                    transcriptBlock
                }
            } else {
                // The text scrolls; the timer above it and the controls
                // below it are attached to its edges and keep their full
                // height. At the largest text sizes the controls used to
                // cover the end of the explanation.
                transcriptBlock
                    .safeAreaInset(edge: .top, spacing: 0) {
                        // Before a recording, at the largest text sizes,
                        // "0:00" and an unlit meter say nothing and take
                        // the room the explanation needs.
                        if showsStatus {
                            statusBlock
                                .background(DS.Palette.backgroundGrouped)
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        controlBlock
                    }
                    // One column on an iPad, not a button 1000 pt wide.
                    .dsReadableWidth()
            }
        }
        .background(DS.Palette.backgroundGrouped.ignoresSafeArea())
    }

    private var showsStatus: Bool {
        stage != .ready || isPreparing || recorder.notice != nil || !room.isTight
    }

    /// Half as large again at most.
    private var timerSize: CGFloat {
        verticalSizeClass == .compact ? 34 : min(scaledTimer, 78)
    }

    private var statusBlock: some View {
        VStack(spacing: DS.Space.m) {
            Text(ConversationExporter.durationText(recorder.elapsed))
                .font(.system(size: timerSize, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.numericText())
                // "1 minute, 23 seconds": VoiceOver reads "1:23" as a time
                // of day.
                .accessibilityLabel(Text("Recorded so far: \(Recording.spokenDuration(recorder.elapsed))"))
                // Changes four times a second: VoiceOver should not announce
                // every tick, and should re-read it when the user asks.
                .accessibilityAddTraits(.updatesFrequently)

            levelMeter

            if isPreparing {
                // First use of a language downloads a system speech model,
                // which can take minutes. Silence here looked like a dead
                // button, and invited the second tap that broke the session.
                VStack(spacing: DS.Space.s) {
                    if recorder.preparingProgress > 0 {
                        ProgressView(value: recorder.preparingProgress)
                            .tint(DS.Palette.accent)
                            .frame(maxWidth: 240)
                        Text("Downloading the speech model for this language, once.")
                    } else {
                        ProgressView()
                        Text("Getting the microphone ready...")
                    }
                }
                .dsText(.support)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DS.Space.l)
                .accessibilityElement(children: .combine)
            } else if let notice = recorder.notice {
                Text(notice)
                    .dsText(.support)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DS.Space.l)
            } else if recorder.phase == .paused {
                // A symbol and a word, not an orange word alone.
                DSChip("Paused", systemImage: "pause.fill", tint: .warning)
            } else if recorder.phase == .recording {
                DSChip(
                    title: Text(recorder.transcribes
                        ? L10n.text("Transcribing on this device")
                        : L10n.text("Recording audio only")),
                    systemImage: "lock.fill"
                )
            }
        }
        .padding(.vertical, verticalSizeClass == .compact ? DS.Space.m : DS.Space.l)
        .frame(maxWidth: .infinity)
    }

    /// The recorder's signature: a row of bars that light up red with the
    /// sound. Red here means "recording", which is the convention.
    private var levelMeter: some View {
        HStack(spacing: DS.Space.xs) {
            ForEach(0..<24, id: \.self) { index in
                let threshold = Double(index) / 24
                let lit = recorder.phase == .recording && recorder.level > threshold
                Capsule()
                    .fill(lit ? DS.Palette.recording : DS.Palette.separator)
                    // Reduce Motion: the bars still light up with the level,
                    // but stay a fixed height instead of bouncing.
                    .frame(width: 5, height: lit && !reduceMotion ? 10 + CGFloat(recorder.level) * 22 : 10)
            }
        }
        .dsAnimation(.quick, value: recorder.level)
        .frame(height: 34)
        .accessibilityHidden(true)
    }

    /// The last few thousand characters of the live transcript.
    /// Names from the word list are put right as they come in, as they
    /// are in the saved transcript.
    private var visibleTranscript: String {
        let limit = 4000
        let text = recorder.transcript
        let vocabulary = NameHints.savedVocabulary()
        guard text.count > limit else { return NameHints.mendAll(text, using: vocabulary) }
        return "..." + NameHints.mendAll(String(text.suffix(limit)), using: vocabulary)
    }

    private var transcriptBlock: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if !recorder.transcript.isEmpty {
                    // Only the tail is rendered while capturing. Laying out a
                    // three-hour transcript several times a second is what
                    // made this screen stutter and the phone run hot; the
                    // whole thing is shown on the result screen.
                    Text(visibleTranscript)
                        .dsText(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(DS.Space.l)
                        .id("transcript")
                } else if stage == .ready {
                    DSEmptyState(
                        systemImage: "waveform",
                        title: Text("Ready to Record"),
                        message: Text(verbatim: ScreenTruth.recorderEmpty(truth))
                    )
                } else {
                    Text("Listening...")
                        .dsText(.detail)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, verticalSizeClass == .compact ? DS.Space.l : DS.Space.xxl)
                        .padding(.horizontal, DS.Space.xl)
                }
            }
            // No rubber band while everything fits.
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: recorder.transcript) { _, _ in
                animate(.standard) { proxy.scrollTo("transcript", anchor: .bottom) }
            }
        }
    }

    private var controlBlock: some View {
        VStack(spacing: DS.Space.m) {
            if permissionDenied {
                DSBanner(.warning, message: Text("AiGoodbye needs microphone access to record. You can enable it in the Settings app."))
            }

            if stage == .ready {
                keepAudioRow

                // Red and solid: the one action of this screen, and red
                // means "record". It used to be a pale tint here and a
                // solid red in Recordings.
                Button {
                    beginRecording()
                } label: {
                    Label(
                        isPreparing ? L10n.text("Getting ready...") : L10n.text("Start Recording"),
                        systemImage: isPreparing ? "hourglass" : "record.circle"
                    )
                }
                .buttonStyle(.dsDestructive)
                // Two taps used to start two sessions on top of each
                // other, because everything in between is asynchronous
                // and the screen looked completely idle throughout.
                .disabled(isPreparing)
            } else {
                // Side by side with Stop the wider one; one above the
                // other at the largest text sizes, Stop first.
                let pair = room.isTight
                    ? AnyLayout(VStackLayout(spacing: DS.Space.s))
                    : AnyLayout(RecorderButtonPair())
                pair {
                    if room.isTight {
                        stopButton
                        pauseButton
                    } else {
                        pauseButton
                        stopButton
                    }
                }
            }
        }
        .padding(DS.Space.l)
        .background(DS.Palette.backgroundGrouped)
    }

    private var pauseButton: some View {
        Button {
            if recorder.phase == .recording { recorder.pause() } else { recorder.resume() }
        } label: {
            Label(
                recorder.phase == .recording ? L10n.text("Pause") : L10n.text("Resume"),
                systemImage: recorder.phase == .recording ? "pause.fill" : "play.fill"
            )
        }
        .buttonStyle(.dsSecondary)
        .disabled(isStopping)
    }

    private var stopButton: some View {
        Button {
            Task { await stopRecording() }
        } label: {
            Label("Stop and Save", systemImage: "stop.fill")
        }
        .buttonStyle(.dsPrimary)
        .disabled(isStopping)
    }

    /// Above the button, in a card of its own: it is a choice made before
    /// recording, and used to hang under the button like a footnote.
    private var keepAudioRow: some View {
        Toggle(isOn: Binding(
            get: { store.keepsAudio },
            set: { store.keepsAudio = $0 }
        )) {
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text("Keep the Audio")
                    .dsText(.body)
                // No room for it on a landscape phone or at the largest
                // text sizes; VoiceOver has it as the hint.
                if verticalSizeClass != .compact, !room.isTight {
                    Text("Off by default. The transcript is kept either way.")
                        .dsText(.support)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(.dsAdaptive)
        .accessibilityHint(Text("Off by default. The transcript is kept either way."))
        .dsCard(.grouped, padding: DS.Space.m)
    }

    // MARK: - Result

    private var resultScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                if stage == .saving {
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        DSProgressRow(
                            title: Text(summaryStep.isEmpty
                                        ? ScreenTruth.summarizing(onAnotherDevice: appState.engine.selectedModel.backend == .deviceLink)
                                        : summaryStep),
                            progress: summaryProgress
                        )
                        Button {
                            summaryTask?.cancel()
                            stage = .finished
                        } label: {
                            Text("Skip Summary")
                        }
                        .buttonStyle(.dsSecondary(.compact))
                    }
                    .dsCard(.grouped)
                } else if saved != nil {
                    // Where it went, first: this is what was asked for.
                    DSBanner(.success, message: Text("Saved to Recordings. You'll find it in the menu."))
                }

                if let failure = summaryFailed {
                    DSBanner(.warning, message: Text(failure))
                }

                // What the recorder had to say at the end (audio not saved
                // to the end, no words recognized, a gap). It used to be set
                // and never shown: this screen replaced the one that showed it.
                if let notice = recorder.notice {
                    DSBanner(.info, message: Text(notice))
                }

                if let saved {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text(saved.title)
                            .dsText(.title)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)

                        Text("\(saved.createdAt.aigFormatted(date: .abbreviated, time: .shortened)) · \(ConversationExporter.durationText(saved.duration))")
                            .dsText(.meta)
                    }

                    if let summary = saved.summary, !summary.isEmpty {
                        MarkdownText(content: summary)
                            .dsCard(.grouped)
                    }

                    if !saved.transcript.isEmpty {
                        if RecordingSummarizer.isWorthSummarizing(saved.transcript) {
                            DisclosureGroup {
                                Text(saved.transcript)
                                    .dsText(.body)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, DS.Space.s)
                            } label: {
                                Text("Transcript")
                                    .dsText(.sectionTitle)
                                    .frame(minHeight: DS.Size.touchTarget - DS.Space.l)
                            }
                            .dsCard(.grouped)
                        } else {
                            // A few sentences get no summary (the words say
                            // it all), so the words are shown instead of
                            // being folded away under a disclosure.
                            Text(saved.transcript)
                                .dsText(.body)
                                .textSelection(.enabled)
                                .dsCard(.grouped)
                        }
                    }

                    if saved.issue != nil, saved.audioFileName != nil {
                        DSBanner(.info, message: Text("Open it in Recordings to transcribe the audio again."))
                    }
                }
            }
            .padding(DS.Space.l)
            .dsReadableWidth()
        }
        .background(DS.Palette.backgroundGrouped.ignoresSafeArea())
    }

    /// For VoiceOver; everyone else sees the state change.
    private func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    // MARK: - Actions

    private func beginRecording() {
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            // The microphone is the only permission asked for here. The
            // speech engine itself decides whether it needs the older
            // recognizer's authorization, and asks for it only then: the
            // system dialog for it claims speech is sent to Apple, which is
            // untrue of this app and contradicts the screen behind it. On
            // iOS 26 the modern engine needs nothing beyond the microphone.
            let mic = await AVAudioApplication.requestRecordPermission()
            guard mic else {
                permissionDenied = true
                return
            }
            if await recorder.start(language: appState.settings.appLanguage,
                                    keepAudio: store.keepsAudio,
                                    customVocabulary: store.customVocabulary) {
                stage = .capturing
            }
        }
    }

    /// - Parameter summarize: false saves the recording and leaves the
    ///   summary for later (Recordings has a Summarize button). For a stop
    ///   that comes from the Lock Screen while the app is in the
    ///   background, where a downloaded model must not compute.
    private func stopRecording(summarize: Bool = true) async {
        guard !isStopping else { return }
        // A recording that failed to save is still held in `unsaved`, and the
        // service has already given up ownership of its audio file. Stopping
        // again would build a second, audio-less copy under a new id and
        // overwrite the one that still points at the file.
        guard unsaved == nil else {
            saveFailed = store.storageError
                ?? L10n.text("Your recordings couldn't be saved. The device may be out of space.")
            return
        }
        isStopping = true
        defer { isStopping = false }

        let result = await recorder.finish()

        // Nothing captured: don't leave an empty entry behind, and say so.
        guard !result.transcript.isEmpty || result.audioFileName != nil else {
            // Back to a clean slate: the timer used to keep showing the
            // failed recording's duration over a "Start recording" button.
            // `cancel` also clears this recording's checkpoint - only this
            // one's, so an interrupted recording still awaiting the user's
            // decision is untouched.
            recorder.cancel()
            stage = .ready
            nothingCaptured = true
            return
        }

        // Save immediately with a plain title, so a failed or cancelled
        // summary can never cost the user their recording. Saved under the
        // same id as its crash checkpoint, exactly as recovery would have.
        let recording = Recording(
            id: result.id,
            title: RecordingSummarizer.fallbackTitle(from: result.transcript),
            duration: result.duration,
            transcript: result.transcript,
            summary: nil,
            audioFileName: result.audioFileName,
            languageCode: VoiceService.voiceLocale(for: appState.settings.appLanguage).identifier,
            segments: result.segments,
            issueCode: result.issue?.rawValue
        )
        // Never tell the user it was saved if it wasn't - and keep it, so
        // "try again" is a real option. Dropping it here meant the only
        // remaining copy of a three-hour transcript was the text on screen,
        // which vanished with the sheet.
        unsaved = recording
        guard store.add(recording) else {
            saveFailed = store.storageError
                ?? L10n.text("Your recordings couldn't be saved. The device may be out of space.")
            return
        }
        unsaved = nil
        // Saved for real: the crash checkpoint has done its job.
        store.clearCheckpoint(id: recording.id)
        savedId = recording.id

        guard summarize, !result.transcript.isEmpty else {
            stage = .finished
            return
        }

        stage = .saving
        summaryProgress = 0
        summaryStep = ""
        summaryFailed = nil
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
                // Read back through the store: the user may have renamed it
                // while the summary was running.
                store.modify(id: id) { recording in
                    recording.summary = outcome.summary
                    if recording.title == RecordingSummarizer.fallbackTitle(from: transcript) {
                        recording.title = outcome.title
                    }
                }
                ReviewPrompter.noteCompletedAnswer()
            } catch is CancellationError {
                return
            } catch let error as RecordingSummarizer.SummarizerError {
                // Says what to do (download the model from the chat screen,
                // wait for the other task) rather than a generic shrug.
                summaryFailed = error.errorDescription
            } catch {
                summaryFailed = L10n.text("The summary couldn't be made right now. The recording and transcript are saved, and you can summarize it later.")
            }
            stage = .finished
        }
    }

    /// Closing mid-recording used to delete hours of audio on one tap of a
    /// plainly-labelled toolbar button. It now asks, and defaults to saving.
    private func close(force: Bool = false) {
        if !force, stage == .capturing, recorder.phase != .idle {
            confirmingDiscard = true
            return
        }
        summaryTask?.cancel()
        if recorder.phase != .idle { recorder.cancel() }
        ScreenAwake.set(.recorder, false)
        dismiss()
    }

    /// Retry a save that failed, using the recording still held in memory.
    private func retrySave() async {
        guard let recording = unsaved else { return }
        guard store.add(recording) else {
            saveFailed = store.storageError
                ?? L10n.text("Your recordings couldn't be saved. The device may be out of space.")
            return
        }
        unsaved = nil
        store.clearCheckpoint(id: recording.id)
        savedId = recording.id
        stage = .finished
    }
}

/// Pause and Stop side by side, Stop the wider: two fifths and three
/// fifths of the width, the same height.
private struct RecorderButtonPair: Layout {
    var spacing: CGFloat = DS.Space.m

    private func widths(in width: CGFloat, count: Int) -> [CGFloat] {
        guard count == 2 else { return Array(repeating: width, count: count) }
        let room = max(width - spacing, 0)
        return [room * 0.4, room * 0.6]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? 320
        let widths = widths(in: width, count: subviews.count)
        let height = zip(subviews, widths)
            .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let widths = widths(in: bounds.width, count: subviews.count)
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY),
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
            x += width + spacing
        }
    }
}
