//
//  VoiceModeView.swift
//  AIGoodbye
//
//  Voice conversation, fully offline: speak, the AI answers out loud, and
//  the screen waits for the next tap - or, with Keep listening on, listens
//  again by itself. Turns are saved into the current chat like typed
//  messages.
//
//  The conversation runs as an explicit turn state machine so the
//  microphone is never live while the app is speaking (which would make it
//  transcribe its own voice and loop forever).
//

import SwiftUI
import UIKit

struct VoiceModeView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var viewModel: ChatViewModel
    /// Whether the microphone opens as soon as the screen does. Only when
    /// the conversation was asked for from outside the app (Siri, a
    /// shortcut, Control Center), where the request itself is "let me
    /// talk". Opened from inside the app the screen waits for a tap: a
    /// tester found the microphone going live the moment the screen
    /// appeared intrusive, and a first tap on the circle - meant as "stop"
    /// - sent whatever stray word had been heard as a question.
    var listensOnOpen = false
    /// Keep listening, as last chosen. Off by default: after an answer the
    /// screen goes back to Tap to talk and waits. A tester found the
    /// microphone reopening on its own after every answer intrusive - it
    /// heard the room, and there was no moment to think before the next
    /// question. Hands-free is one tap away for those who want it.
    @AppStorage("voice.keepListening") private var keepListeningChoice = false
    /// Keep listening for this conversation: the stored choice, or on when
    /// the conversation was asked for hands-free from outside the app.
    @State private var keepsListening = false
    @StateObject private var voice = VoiceService()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private enum Turn: Equatable {
        case starting
        case listening
        case thinking
        case speaking
        case idle          // waiting for the user to tap "Tap to talk"
        case blocked(String)
    }

    @State private var turn: Turn = .starting
    @State private var permissionDenied = false
    @State private var spokenOffset = 0
    @State private var lastStreamed = ""
    /// How many messages the chat had when this turn's question was sent:
    /// the answer saved after them is this turn's.
    @State private var answerBaseline = 0
    @State private var isActive = true
    /// False while the scene is not `.active`. Nothing is spoken and no
    /// listen is started while it is false: a streamed token used to undo
    /// `pause()` within milliseconds, and the phone then read the answer out
    /// from the lock screen and opened the microphone with no screen.
    @State private var inForeground = true
    /// Speaks the model-loading notice if a turn sits in `.thinking` while a
    /// model loads. Cancelled whenever the turn moves on.
    @State private var loadingCueTask: Task<Void, Never>?
    #if DEBUG
    /// Store-screenshot stand-in for a spoken question (AIG_DEMO_VOICE=1):
    /// the Simulator has no microphone, so a real turn can't be staged.
    @State private var demoTranscript = ""
    #endif
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [Color(.systemBackground), Color.blue.opacity(0.12)],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()

                layout
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        layoutHeight = height
                    }
            }
            .navigationTitle("Voice Conversation")
            .navigationSubtitle("100% on your device")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                // A real toolbar item, not a drawn X: on iPhone Duo the
                // system moves it into the vertical bar beside the display
                // and keeps it where every other app's Close lives.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") {
                        dismiss()
                    }
                    .accessibilityLabel(Text("Close voice mode"))
                }
                // Hands-free on or off, where it applies. A toolbar toggle
                // rather than a row on the screen: on a small phone with
                // large text every point of height goes to the transcript.
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: Binding(
                        get: { keepsListening },
                        set: { on in
                            keepsListening = on
                            keepListeningChoice = on
                        }
                    )) {
                        Label("Keep listening", systemImage: "repeat")
                    }
                    .toggleStyle(.button)
                    .accessibilityHint(Text("Listens again after each answer, without a tap"))
                }
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        // VoiceOver's two-finger double tap: the screen's primary action
        // from anywhere, without hunting for the circle - interrupt, talk,
        // or send what was said, depending on the turn.
        .accessibilityAction(.magicTap) {
            if case .blocked = turn {
                beginListening()
            } else {
                indicatorTapped()
            }
        }
        .onAppear(perform: start)
        .onDisappear(perform: teardown)
        .onChange(of: scenePhase) { _, phase in
            inForeground = (phase == .active)
            switch phase {
            case .background:
                // Backgrounding doesn't fire onDisappear: never leave the mic
                // hot. `pause` keeps the callbacks so the screen still works
                // on return; the user taps to resume.
                voice.pause()
                if isActive { turn = .idle }
                ScreenAwake.set(.voiceMode, false)
            case .inactive:
                // Control Center, the app switcher, a system alert - including
                // the one-time Speech Recognition prompt a first listen in
                // some languages shows. The screen is still there, so a
                // listen in flight survives (tearing it down here made the
                // user grant permission and land on "Tap to talk"). Only the
                // speaker is silenced; the answer is in the chat.
                if voice.isSpeaking {
                    voice.stopSpeaking()
                    if isActive, turn == .speaking { turn = .idle }
                }
            default:
                break
            }
        }
        .onChange(of: voice.listeningState) { _, state in
            listeningStateChanged(state)
        }
        .onChange(of: turn) { _, newTurn in
            turnChanged(to: newTurn)
        }
        // Something to feel when your turn starts and when you were heard,
        // behind the existing Haptic Feedback setting, which until now did
        // nothing on this screen.
        .sensoryFeedback(trigger: turn) { _, newTurn in
            guard isActive, appState.settings.hapticFeedbackEnabled else { return nil }
            switch newTurn {
            case .listening: return .start
            case .thinking: return .success
            case .blocked: return .error
            default: return nil
            }
        }
        .onChange(of: viewModel.streamingText) { _, text in
            // Only an answer to THIS screen's current turn is spoken. After a
            // barge-in the turn is `.listening` and a late snapshot must not
            // speak over the user; after a pause it is `.idle`.
            guard isActive, let text, !text.isEmpty,
                  turn == .thinking || turn == .speaking else { return }
            lastStreamed = text
            guard inForeground else { return }
            turn = .speaking
            speakNewSentences(in: text)
        }
        .onChange(of: viewModel.isGenerating) { _, generating in
            if generating {
                turn = .thinking
            } else {
                finishAssistantTurn()
            }
        }
        .onChange(of: viewModel.errorBanner) { _, banner in
            // Say it here rather than dismissing to a banner the user has to
            // go and find - unless the user has already barged in and is
            // talking: the cancelled turn's "no answer" must not cover a
            // live microphone.
            if let banner, turn != .listening { turn = .blocked(banner.message) }
        }
        // Presented HERE, not by dismissing to the chat screen. Dismissing a
        // cover and presenting a sheet in the same transaction means UIKit
        // drops the sheet, so a new user without a model spoke and voice mode
        // simply closed with no explanation.
        .sheet(item: $viewModel.consentRequest, onDismiss: {
            viewModel.consentSheetDismissed()
            if isActive, case .thinking = turn { turn = .idle }
        }) { request in
            ModelDownloadConsentSheet(
                model: request.model,
                reason: request.reason,
                onApprove: { viewModel.approveConsentAndResend() },
                onCancel: { viewModel.declineConsent() }
            )
            // As in the chat: with larger text or on a landscape phone the
            // medium detent hid the end of the copy under the buttons.
            .presentationDetents(dynamicTypeSize > .large || verticalSizeClass == .compact ? [.large] : [.medium, .large])
        }
    }

    // MARK: - Pieces

    /// Two arrangements of the same parts. Upright: the indicator above the
    /// transcript, as on any phone. Short and wide (a landscape phone, an
    /// iPhone Duo on its side): the indicator beside the transcript, because
    /// stacking a 190 pt circle, the status, the transcript and the button
    /// needs more height than a landscape phone has, and the old layout
    /// pushed Tap to talk off the bottom of the screen.
    @ViewBuilder
    private var layout: some View {
        // A Mac has no fold, and its SDK has no ArrangementView.
        #if targetEnvironment(macCatalyst)
        classicLayout
        #else
        if #available(iOS 27.1, *) {
            // An arrangement view: side by side when the window is wider
            // than tall, stacked when taller than wide, and on iPhone Duo
            // it keeps both halves clear of the hinge when the phone is
            // half open - the indicator on one side of the fold, the
            // transcript and the button on the other.
            ArrangementView {
                VStack(spacing: 14) {
                    Spacer(minLength: 0)
                    statusIndicator
                    statusText
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } secondary: {
                VStack(spacing: 12) {
                    transcriptArea
                    controls
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            }
            .arrangementViewStyle(.split)
        } else {
            classicLayout
        }
        #endif
    }

    /// The same parts without an arrangement view: beside each other in a
    /// short window, stacked in a tall one.
    @ViewBuilder
    private var classicLayout: some View {
        if verticalSizeClass == .compact {
            HStack(spacing: 20) {
                VStack(spacing: 14) {
                    Spacer(minLength: 0)
                    statusIndicator
                    statusText
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 12) {
                    transcriptArea
                    controls
                }
                .frame(maxWidth: .infinity)
            }
            .padding()
        } else {
            VStack(spacing: isCramped ? 12 : 24) {
                Spacer(minLength: 0)
                statusIndicator
                statusText
                Spacer(minLength: 0)
                transcriptArea
                    // Height goes to the words first, then to the empty
                    // space around the circle. On an iPhone SE with larger
                    // text the transcript used to get what the two spacers
                    // left over: two or three lines.
                    .layoutPriority(1)
                controls
            }
            .padding()
        }
    }

    /// The height the screen's parts share, measured.
    @State private var layoutHeight: CGFloat = 0

    /// Little height for what has to fit: a small phone (an iPhone SE, more
    /// so with Display Zoom) or text set larger than the default.
    private var isCramped: Bool {
        (layoutHeight > 0 && layoutHeight < 640) || dynamicTypeSize > .large
    }

    /// The indicator shrinks with the window; a fixed 190 pt circle is a
    /// third of a landscape phone's height, and on a small upright phone
    /// with large text it took the room the transcript needed.
    private var indicatorSize: CGFloat {
        if verticalSizeClass == .compact { return 120 }
        guard isCramped, layoutHeight > 0 else { return 190 }
        return min(190, max(96, layoutHeight * 0.2))
    }

    /// How tall the transcript may grow upright: as tall as the screen
    /// allows when room is short, otherwise a comfortable box under the
    /// indicator.
    private var transcriptMaxHeight: CGFloat {
        verticalSizeClass == .compact || isCramped ? .infinity : 220
    }

    private var statusIndicator: some View {
        ZStack {
            Circle()
                .fill(indicatorColor.opacity(0.15))
                .frame(width: indicatorSize, height: indicatorSize)
                // Reduce Motion: a 190 pt circle pulsing ten times a second
                // is exactly the effect that setting exists to switch off.
                .scaleEffect(reduceMotion ? 1 : 1 + voice.micLevel * 0.5)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: voice.micLevel)

            Circle()
                .fill(indicatorColor.opacity(0.25))
                .frame(width: indicatorSize * 0.74, height: indicatorSize * 0.74)

            Image(systemName: indicatorSymbol)
                .font(.system(size: indicatorSize * 0.27, weight: .medium))
                .foregroundStyle(indicatorColor)
                .contentTransition(.symbolEffect(.replace))
        }
        .contentShape(Circle())
        .onTapGesture {
            indicatorTapped()
        }
        // The screen's main control, and the one place VoiceOver can learn
        // the state: it is a button, its value is the status line (which
        // VoiceOver was never told to re-read), and that value changes.
        .accessibilityElement()
        .accessibilityLabel(Text("Voice status"))
        .accessibilityValue(Text(verbatim: statusDescription))
        .accessibilityHint(turn == .listening
                           ? Text("Double tap to send now")
                           : isBusy ? Text("Double tap to interrupt and speak") : Text(verbatim: ""))
        .accessibilityAddTraits([.isButton, .updatesFrequently])
        .accessibilityAction { indicatorTapped() }
    }

    /// `statusText` as one string, for VoiceOver.
    private var statusDescription: String {
        if permissionDenied {
            return L10n.text("AiGoodbye needs microphone access for voice conversations. You can enable it in the Settings app.")
        }
        switch turn {
        case .blocked(let reason):
            return reason
        case .speaking:
            return L10n.text("Speaking · tap the circle to interrupt")
        case .thinking:
            return appState.engine.mlx.isPreparingModel ? modelLoadingMessage : L10n.text("Thinking...")
        case .listening where voice.listeningState == .preparing:
            return voice.preparingProgress > 0
                ? L10n.text("Downloading the speech model for this language...")
                : L10n.text("Getting ready to listen...")
        case .listening:
            return L10n.text("Listening · pause to send")
        case .starting, .idle:
            return L10n.text("Tap to talk")
        }
    }

    private var indicatorColor: Color {
        switch turn {
        case .speaking: return .green
        case .thinking: return .purple
        case .listening: return .blue
        default: return .gray
        }
    }

    private var indicatorSymbol: String {
        switch turn {
        case .speaking: return "speaker.wave.2.fill"
        case .thinking: return "brain"
        case .listening: return "mic.fill"
        default: return "mic.slash.fill"
        }
    }

    @ViewBuilder
    private var statusText: some View {
        Group {
            if permissionDenied {
                Text("AiGoodbye needs microphone access for voice conversations. You can enable it in the Settings app.")
            } else if case .blocked(let reason) = turn {
                Text(reason)
            } else {
                switch turn {
                case .speaking:
                    Text("Speaking · tap the circle to interrupt")
                case .thinking where appState.engine.mlx.isPreparingModel:
                    // A first answer from a downloaded model can take ten to
                    // thirty seconds of loading; "Thinking..." for all of it
                    // invited a second tap, which cancels the load.
                    VStack(spacing: 6) {
                        Text(modelLoadingMessage)
                        ProgressView()
                    }
                case .thinking:
                    Text("Thinking...")
                case .listening where voice.listeningState == .preparing:
                    if voice.preparingProgress > 0 {
                        VStack(spacing: 6) {
                            Text("Downloading the speech model for this language...")
                            ProgressView(value: voice.preparingProgress)
                                .frame(maxWidth: 220)
                        }
                    } else {
                        Text("Getting ready to listen...")
                    }
                case .listening:
                    Text("Listening · pause to send")
                default:
                    Text("Tap to talk")
                }
            }
        }
        .font(.subheadline)
        // Primary: secondary gray on the voice screen's light gradient
        // measured below 4.5:1, and this line is the screen's state.
        .foregroundStyle(.primary)
        .multilineTextAlignment(.center)
        // Claims its full height at the width it is given. Inside an
        // arrangement view the parts are measured first and the status
        // was being measured as one line, then truncated to "…" once it
        // had to wrap.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal)
        // At the largest accessibility sizes the status line alone took
        // three lines of a small screen and left the transcript - what
        // there is to read - three more. It stays large; the circle's
        // VoiceOver value says the same at any size.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var modelLoadingMessage: String {
        let name = appState.engine.mlx.loadingModelName ?? appState.engine.selectedModel.name
        return L10n.text("Loading \(name) - the first answer takes a moment")
    }

    private var shownTranscript: String {
        #if DEBUG
        if !demoTranscript.isEmpty { return demoTranscript }
        #endif
        return voice.liveTranscript
    }

    private var transcriptArea: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !shownTranscript.isEmpty {
                    Text(shownTranscript)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.blue)
                }
                if !lastStreamed.isEmpty {
                    Text(lastStreamed)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 4)
        }
        .frame(maxHeight: transcriptMaxHeight)
        .defaultScrollAnchor(.bottom)
    }

    /// Listening, thinking or speaking: something is under way that Stop ends.
    private var isBusy: Bool {
        turn == .listening || turn == .thinking || turn == .speaking
    }

    /// One button with one meaning at a time: Tap to talk when nothing is
    /// happening, Stop while anything is. It used to read "Tap to talk"
    /// throughout - greyed out while listening, an interruption while
    /// speaking - so there was no way to simply end a turn, and the circle
    /// (which sends while listening) was what people pressed to stop.
    @ViewBuilder
    private var controls: some View {
        Group {
            if isBusy {
                Button {
                    stopConversation()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
            } else {
                Button {
                    bargeIn()
                } label: {
                    Label("Tap to talk", systemImage: "mic.badge.plus")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .disabled(permissionDenied)
            }
        }
        // Darker than the default blue in light mode: plain systemBlue on
        // the screen's pale gradient measured below 4.5:1.
        .tint(Color.tintedBlue)
        .padding(.bottom, 8)
    }

    // MARK: - Flow

    private func start() {
        keepsListening = keepListeningChoice || listensOnOpen
        voice.playsListeningSounds = appState.settings.listeningSounds
        voice.speechRate = Float(appState.settings.speechRate)
        voice.onFinalTranscript = { heard in
            Task { @MainActor in
                guard isActive else { return }
                // A name the recognizer got nearly right, put right from the
                // user's word list and the names already in this chat.
                let text = NameHints.mend(heard, using: nameHints)
                spokenOffset = 0
                lastStreamed = ""
                answerBaseline = viewModel.messages.count
                turn = .thinking
                // The language it was spoken in is known: the recognizer's.
                // Guessed from the words instead, a short German turn
                // ("Hallo", "Und morgen?") had no clear language and the
                // smallest model often answered it in English.
                await viewModel.sendVoicePrompt(
                    text,
                    spokenLanguage: VoiceService.spokenLanguage(for: appState.settings.appLanguage)
                )
            }
        }
        voice.onFinishedSpeaking = {
            Task { @MainActor in
                guard isActive, inForeground, !viewModel.isGenerating else { return }
                if turn == .speaking {
                    handTurnBack()
                } else if turn == .thinking {
                    // Only the model-loading notice was playing, and the turn
                    // ended without an answer to speak (`finishAssistantTurn`
                    // leaves `.thinking` alone while something is speaking).
                    turn = .idle
                }
            }
        }
        voice.onListeningEnded = {
            Task { @MainActor in
                guard isActive, turn == .listening else { return }
                turn = .idle
            }
        }
        voice.onSpeechInterrupted = {
            Task { @MainActor in
                // A phone call or Siri cut the answer off. Nothing will finish
                // playing, so the turn is handed back; the user taps to go on.
                guard isActive, turn == .speaking else { return }
                turn = .idle
            }
        }
        #if DEBUG
        if ProcessInfo.processInfo.environment["AIG_DEMO_VOICE"] == "1" {
            // A finished turn, frozen for a screenshot. No microphone.
            demoTranscript = DemoStrings.current.voiceQuestion
            lastStreamed = DemoStrings.current.voiceAnswer
            turn = .speaking
            return
        }
        #endif
        Task {
            let granted = await VoiceService.requestPermissions()
            if granted {
                if listensOnOpen {
                    beginListening()
                } else {
                    turn = .idle
                }
            } else {
                permissionDenied = true
                turn = .idle
            }
        }
    }

    private func teardown() {
        isActive = false
        loadingCueTask?.cancel()
        loadingCueTask = nil
        voice.shutdown()   // also clears the callbacks (no retain cycle)
        ScreenAwake.set(.voiceMode, false)
    }

    /// Side effects of a turn change that belong to the turn itself rather
    /// than to whichever path caused it.
    private func turnChanged(to newTurn: Turn) {
        // Awake only while the conversation is actually doing something. A
        // hands-free conversation has nobody touching the screen, so the
        // default 30-second auto-lock used to cut an answer off mid-sentence
        // (backgrounding stops all audio) and the microphone never reopened.
        // Idle and blocked let the phone lock as usual.
        let working = newTurn == .listening || newTurn == .thinking || newTurn == .speaking
        ScreenAwake.set(.voiceMode, isActive && working)

        loadingCueTask?.cancel()
        loadingCueTask = nil
        guard isActive else { return }
        if newTurn == .thinking { scheduleLoadingCue() }
        // VoiceOver users were told nothing when the microphone opened.
        // "Listening" is posted as the listen is requested, while the
        // microphone is still being readied, so VoiceOver's own voice is not
        // what the recognizer hears first; the begin tone marks the moment
        // it is actually live.
        switch newTurn {
        case .listening: announceForVoiceOver(L10n.text("Listening"))
        case .thinking: announceForVoiceOver(L10n.text("Thinking..."))
        default: break
        }
    }

    /// Say out loud that a model is loading, once, if thinking has lasted
    /// three seconds and a load is the reason. Eyes-off there is otherwise
    /// nothing at all for up to half a minute, and the natural reaction -
    /// tapping or talking again - cancels the load and starts it over.
    private func scheduleLoadingCue() {
        loadingCueTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, isActive, inForeground, turn == .thinking,
                  appState.engine.mlx.isPreparingModel, !voice.isSpeaking else { return }
            voice.speak(modelLoadingMessage)
        }
    }

    /// The app's own voice stays out of this: with VoiceOver off, the status
    /// text, the tones and the haptics carry the same information.
    private func announceForVoiceOver(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// The circle is the screen's one big control.
    private func indicatorTapped() {
        if turn == .speaking || turn == .thinking || voice.isSpeaking {
            // Barge-in: interrupt the answer (including any generation still
            // streaming, which would otherwise speak over the user) and talk.
            bargeIn()
        } else if turn == .listening {
            // Tap to send: don't wait for the pause. This used to do nothing,
            // and "Tap to talk" is disabled while listening, so there was no
            // way to say "that's all" except to stop talking and wait.
            voice.finishListeningNow()
        } else if turn == .idle {
            beginListening()
        }
    }

    private func beginListening() {
        guard isActive, inForeground, !permissionDenied else { return }
        // Asynchronous: the engine may need a moment (or, once per
        // language, a model download). The outcome arrives through
        // `voice.listeningState`, handled in `listeningStateChanged`.
        voice.recognitionHints = nameHints
        voice.startListening(language: appState.settings.appLanguage)
        turn = .listening
    }

    /// The user's word list, then names from the chat's recent messages.
    private var nameHints: [String] {
        let saved = NameHints.savedVocabulary()
        let said = NameHints.hints(from: viewModel.messages.suffix(12).map { String($0.content.prefix(2000)) })
        return saved + said.filter { !saved.contains($0) }
    }

    /// The user interrupts the answer to talk. The generation is cancelled
    /// and the spoken-text bookkeeping reset, so when `isGenerating` flips to
    /// false a moment later nothing of the abandoned answer is read out over
    /// the user (`finishAssistantTurn` also refuses while `.listening`).
    private func bargeIn() {
        viewModel.stopGeneration()
        voice.stopSpeaking()
        spokenOffset = 0
        lastStreamed = ""
        beginListening()
    }

    /// Stop: end whatever is under way - the listen (what was heard is not
    /// sent), the answer being written, the voice - and wait for a tap.
    private func stopConversation() {
        loadingCueTask?.cancel()
        loadingCueTask = nil
        if viewModel.isGenerating { viewModel.stopGeneration() }
        voice.stopSpeaking()
        voice.stopListening(notify: false)
        turn = .idle
    }

    private func listeningStateChanged(_ state: VoiceService.ListeningState) {
        guard isActive else { return }
        if case .unavailable(let reason) = state {
            // Said here, on the screen, in place of the old behaviour of
            // silently dropping back to "Tap to talk" as if nothing were
            // wrong.
            turn = .blocked(reason)
        }
    }

    /// Speak completed sentences as they stream in.
    private func speakNewSentences(in text: String) {
        let safeOffset = min(spokenOffset, text.count)
        let start = text.index(text.startIndex, offsetBy: safeOffset)
        guard let range = SpeechChunker.speakableSlice(of: text, from: start) else { return }
        let slice = String(text[range])
        spokenOffset = safeOffset + slice.count
        voice.speak(slice)
    }

    /// The whole of this turn's answer: the saved one when it continues what
    /// has already been spoken (always, unless the model's text had leading
    /// space the saved copy lost), otherwise what streamed.
    nonisolated static func answerToSpeak(saved: String, streamed: String, spokenOffset: Int) -> String {
        let spoken = String(streamed.prefix(spokenOffset))
        return !saved.isEmpty && saved.hasPrefix(spoken) ? saved : streamed
    }

    /// Speak whatever remains once generation finishes, then hand the turn
    /// back to the user.
    private func finishAssistantTurn() {
        guard isActive else { return }
        // Only while an assistant turn is actually in progress. The user may
        // have barged in (`.listening` - speaking the tail of the answer they
        // just interrupted would kill their listen and talk over them), the
        // screen may be showing an error (`.blocked` - a failed generation
        // sets the banner, clears the text and ends generation in one
        // transaction, and whichever observer fired first used to lose), or
        // the turn was ended by a pause (`.idle`).
        guard turn == .speaking || turn == .thinking else { return }
        // Away from the screen nothing is read out; the answer is in the chat.
        guard inForeground else {
            turn = .idle
            return
        }
        // Only ever speak THIS turn's text (never an older message): the
        // answer saved for this turn, or what streamed of it. The saved one
        // is the whole answer. The streamed text is the last snapshot this
        // screen saw: the final one and the end of the generation are
        // published together, so the last words were never spoken, and an
        // answer the app gives itself ("I don't know who that is") arrives
        // in one piece at the very end and was not seen at all - the
        // screen went quietly back to "Tap to talk".
        let saved = viewModel.messages.dropFirst(answerBaseline).last(where: { $0.role == .assistant })?.content ?? ""
        let text = Self.answerToSpeak(saved: saved, streamed: lastStreamed, spokenOffset: spokenOffset)
        lastStreamed = text
        guard !text.isEmpty else {
            // Nothing was generated (cancelled, blocked, or empty).
            if !voice.isSpeaking { turn = .idle }
            return
        }
        let safeOffset = min(spokenOffset, text.count)
        let start = text.index(text.startIndex, offsetBy: safeOffset)
        let remainder = String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
        spokenOffset = text.count
        // `speak` returns false when the tail has nothing sayable in it - a
        // closing "**" after the last sentence's full stop, a lone "#" or
        // "|". The turn then ends here, or when the earlier sentences finish
        // playing, instead of sitting on "Speaking" until the user taps.
        if !remainder.isEmpty, voice.speak(remainder) {
            turn = .speaking
        } else if !voice.isSpeaking {
            handTurnBack()
        }
    }

    /// The answer is over: listen again by itself with Keep listening on,
    /// otherwise wait on Tap to talk.
    private func handTurnBack() {
        if keepsListening {
            beginListening()
        } else {
            turn = .idle
        }
    }
}
