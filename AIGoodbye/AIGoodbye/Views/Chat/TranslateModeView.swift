//
//  TranslateModeView.swift
//  AIGoodbye
//
//  Two-way conversation translator that works with no connection at all:
//  Apple's offline speech recognition listens, the on-device model
//  translates, and the on-device voice speaks the result back. Made for
//  planes, borders and anywhere roaming data isn't an option.
//

import SwiftUI
import UIKit
import NaturalLanguage

struct TranslateModeView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var voice = VoiceService()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let original: String
        var translation: String
        let fromMine: Bool     // true = spoken by the phone's owner
        /// The language the translation is in, so a replay uses the right
        /// voice even after the pair has been changed or swapped.
        var target: AppLanguage? = nil
    }

    /// Remembered between visits: a traveller in Japan used to pick Japanese
    /// out of a thirteen-item menu every time the sheet opened.
    @AppStorage("translate.mine") private var myLanguage: AppLanguage = .english
    @AppStorage("translate.theirs") private var theirLanguage: AppLanguage = .spanish
    @State private var turns: [Turn] = []
    @State private var listeningForMine: Bool?     // nil = idle
    @State private var isTranslating = false
    @State private var notice: String?
    @State private var permissionDenied = false
    @State private var isActive = true
    /// False while the scene is not `.active`; nothing is spoken then.
    @State private var inForeground = true
    /// The translation in flight, so closing the sheet can cancel it. Left
    /// untracked, it finished after the sheet was gone, spoke the result into
    /// an empty room and held the engine claim until then.
    @State private var translateTask: Task<Void, Never>?

    /// Hands-free: keep listening, translating and speaking, alternating
    /// sides automatically so nobody has to touch the phone.
    @State private var isHandsFree = false
    /// Whose turn hands-free mode expects next.
    @State private var handsFreeExpectsMine = true
    /// Hands-free listens that ended with nothing said, in a row. Each one
    /// is about 30 seconds of silence (`VoiceService.emptyListenLimit`).
    @State private var emptyListens = 0
    /// About two minutes of silence. A session forgotten on a table must not
    /// keep the microphone - and, with the screen held awake, the display -
    /// on indefinitely.
    private let emptyListenCap = 4

    private var languageChoices: [AppLanguage] {
        AppLanguage.pickerOrder.filter { $0 != .automatic }
    }

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dsAnimate) private var animate

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Both bars keep their full height and the conversation gets
                // what is left: at the largest text sizes the bottom bar was
                // squeezed instead, cutting "Hands-free conversation" to
                // one truncated line and the talk buttons' names in half.
                // Their text stops growing at the second accessibility size;
                // beyond it, on an iPhone SE, the two bars filled the whole
                // screen and left no room for the conversation, which keeps
                // growing with the setting.
                languageBar
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .fixedSize(horizontal: false, vertical: true)
                transcript
                controls
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Hands-free on or off swaps the bottom bar's buttons and changes
            // its height. Animated, the old button faded out on top of the
            // conversation's text while the new one faded in, both half
            // visible for a moment (seen with large text on an iPhone SE).
            // The bar switches at once instead.
            .animation(nil, value: isHandsFree)
            .background(DS.Palette.backgroundGrouped.ignoresSafeArea())
            .navigationTitle("Translate")
            .navigationSubtitle("Works with no internet")
            // The line under the name stays the system's own.
            .dsFittedBarTitle("Translate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                    .accessibilityLabel(Text("Close translate"))
                }
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        // VoiceOver's two-finger double tap starts or stops hands-free from
        // anywhere on the screen.
        .accessibilityAction(.magicTap) {
            guard !permissionDenied else { return }
            toggleHandsFree()
        }
        .onAppear(perform: start)
        .onDisappear {
            isActive = false
            // Cancelled, not merely orphaned: the stream ends within a token,
            // which also releases the engine claim promptly.
            translateTask?.cancel()
            translateTask = nil
            voice.shutdown()
            ScreenAwake.set(.translate, false)
        }
        .onChange(of: scenePhase) { _, phase in
            inForeground = (phase == .active)
            switch phase {
            case .active:
                updateIdleTimer()
            case .background:
                voice.pause()
                listeningForMine = nil
                // Don't keep the microphone running in the background.
                isHandsFree = false
                ScreenAwake.set(.translate, false)
            case .inactive:
                // Control Center, the app switcher, a system alert - including
                // the one-time Speech Recognition prompt a first listen in
                // some languages shows. The screen is still there: the listen
                // and hands-free survive (switching hands-free off here turned
                // it off the moment the user enabled it). Only the speaker is
                // silenced, and hands-free listens again in its place.
                if voice.isSpeaking {
                    voice.stopSpeaking()
                    resumeHandsFreeIfIdle()
                }
            default:
                break
            }
        }
        .onChange(of: voice.listeningState) { _, state in
            listeningStateChanged(state)
        }
        .onChange(of: isHandsFree) { _, _ in updateIdleTimer() }
        .onChange(of: listeningForMine) { old, new in
            updateIdleTimer()
            // Announced as the listen is requested, before the microphone is
            // live, so VoiceOver's own voice isn't the first thing the
            // recognizer hears; the begin tone marks the live moment.
            if old == nil, new != nil { announceForVoiceOver(L10n.text("Listening")) }
        }
        .onChange(of: isTranslating) { _, translating in
            updateIdleTimer()
            if translating { announceForVoiceOver(L10n.text("Translating")) }
        }
        .onChange(of: voice.isSpeaking) { _, _ in updateIdleTimer() }
        // Felt rather than seen: the phone is often on a table between two
        // people. Behind the Haptic Feedback setting.
        .sensoryFeedback(trigger: listeningForMine) { old, new in
            guard old == nil, new != nil, appState.settings.hapticFeedbackEnabled else { return nil }
            return .start
        }
        .sensoryFeedback(trigger: isTranslating) { wasTranslating, translating in
            guard wasTranslating, !translating, appState.settings.hapticFeedbackEnabled else { return nil }
            return .success
        }
        // A swipe would otherwise close the sheet under a live microphone or
        // a translation in progress; Close still works.
        .interactiveDismissDisabled(isHandsFree || listeningForMine != nil || isTranslating)
    }

    // MARK: - Pieces

    /// The two languages side by side when their names fit on one line
    /// each; otherwise one row per side, with the caption beside the name
    /// or, at the largest text sizes, above it. With large text on an
    /// iPhone SE the side-by-side menus broke the names in the middle of
    /// the word ("Deuts" / "ch", "Englis" / "h").
    private var languageBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Space.m) {
                languageColumn(for: $myLanguage, label: L10n.text("You"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                swapButton(stacked: false)
                languageColumn(for: $theirLanguage, label: L10n.text("Them"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: DS.Space.s) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: DS.Space.m, verticalSpacing: DS.Space.xs) {
                    GridRow {
                        languageCaption(L10n.text("You"))
                        languageMenu(for: $myLanguage, label: L10n.text("You"))
                    }
                    GridRow {
                        languageCaption(L10n.text("Them"))
                        languageMenu(for: $theirLanguage, label: L10n.text("Them"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                swapButton(stacked: true)
            }

            HStack(spacing: DS.Space.s) {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    languageColumn(for: $myLanguage, label: L10n.text("You"))
                    languageColumn(for: $theirLanguage, label: L10n.text("Them"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                swapButton(stacked: true)
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.vertical, DS.Space.s)
        .dsReadableWidth(DS.Size.chatWidth)
    }

    private func languageColumn(for binding: Binding<AppLanguage>, label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            languageCaption(label)
            languageMenu(for: binding, label: label)
        }
    }

    private func languageCaption(_ text: String) -> some View {
        Text(verbatim: text)
            .dsText(.meta)
            .accessibilityHidden(true)
    }

    private func swapButton(stacked: Bool) -> some View {
        Button {
            let mine = myLanguage
            myLanguage = theirLanguage
            theirLanguage = mine
        } label: {
            // Up and down when the languages are listed one above the other.
            Image(systemName: stacked ? "arrow.up.arrow.down" : "arrow.left.arrow.right")
        }
        .buttonStyle(.dsIcon(.soft))
        .accessibilityLabel(Text("Swap languages"))
    }

    /// A menu whose label is the language's name on one line: a menu-style
    /// Picker wraps its label wherever it runs out of room. The name is in
    /// the text colour and the chevron says it can be changed.
    private func languageMenu(for binding: Binding<AppLanguage>, label: String) -> some View {
        Menu {
            Picker(label, selection: binding) {
                ForEach(languageChoices) { language in
                    Text(verbatim: language.displayName).tag(language)
                }
            }
        } label: {
            HStack(spacing: DS.Space.xs) {
                Text(verbatim: binding.wrappedValue.displayName)
                    .font(DS.TextRole.sectionTitle.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(DS.Symbol.accessory))
                    .imageScale(.small)
                    .foregroundStyle(DS.Palette.accent)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: DS.Size.touchTarget)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: binding.wrappedValue.displayName))
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: DS.Space.m) {
                    if turns.isEmpty && notice == nil {
                        DSEmptyState(
                            systemImage: "character.bubble",
                            title: "Talk in Two Languages",
                            message: "Start hands-free and just talk: it listens, translates out loud, then listens again. Or tap a language to take one turn at a time."
                        )
                    }

                    if let notice {
                        DSBanner(permissionDenied ? .warning : .info, message: Text(notice))
                            .padding(.horizontal, DS.Space.l)
                    }

                    ForEach(turns) { turn in
                        bubble(for: turn)
                            .id(turn.id)
                    }

                    if !voice.liveTranscript.isEmpty {
                        // Mended as it comes in, like the finished line:
                        // otherwise a listed name showed misheard while it
                        // was spoken and only came right once the turn ended.
                        Text(NameHints.mend(voice.liveTranscript, using: voice.recognitionHints))
                            .font(DS.TextRole.body.font)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .frame(maxWidth: .infinity,
                                   alignment: listeningForMine == true ? .trailing : .leading)
                            .padding(.horizontal, DS.Space.l)
                    } else if voice.listeningState == .preparing {
                        VStack(spacing: DS.Space.s) {
                            if voice.preparingProgress > 0 {
                                Text("Downloading the speech model for this language...")
                                ProgressView(value: voice.preparingProgress)
                                    .tint(DS.Palette.accent)
                                    .frame(maxWidth: 220)
                            } else {
                                Text("Getting ready to listen...")
                            }
                        }
                        .dsText(.support)
                        .padding(.horizontal, DS.Space.l)
                    }
                }
                .padding(.vertical, DS.Space.l)
                .dsReadableWidth(DS.Size.chatWidth)
            }
            .onChange(of: turns.count) { _, _ in
                animate(.standard) { proxy.scrollTo(turns.last?.id, anchor: .bottom) }
            }
        }
    }

    private func bubble(for turn: Turn) -> some View {
        // Not the line still streaming in: it is spoken by itself the moment
        // it is done.
        let canReplay = !turn.translation.isEmpty && !(isTranslating && turn.id == turns.last?.id)
        return HStack {
            if turn.fromMine { Spacer(minLength: DS.Space.xxl) }

            VStack(alignment: turn.fromMine ? .trailing : .leading, spacing: DS.Space.s) {
                // What was said, smaller; on the tinted bubble in the
                // text colour, where the secondary grey is too pale.
                Text(turn.original)
                    .font(DS.TextRole.detail.font)
                    .foregroundStyle(turn.fromMine ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Text(turn.translation.isEmpty ? "..." : turn.translation)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .textSelection(.enabled)
                    if canReplay {
                        Image(systemName: "speaker.wave.2")
                            .font(.footnote)
                            .foregroundStyle(DS.Palette.accent)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(DS.Space.m)
            .background(
                turn.fromMine ? DS.Palette.accentSoft : DS.Palette.surfaceGrouped,
                in: DS.shape(DS.Radius.card)
            )
            .contentShape(DS.shape(DS.Radius.card))
            // A noisy counter means the other person often missed it; this
            // replays the line instead of making someone say it again.
            .onTapGesture {
                if canReplay { replay(turn) }
            }
            .frame(maxWidth: .infinity, alignment: turn.fromMine ? .trailing : .leading)

            if !turn.fromMine { Spacer(minLength: DS.Space.xxl) }
        }
        .padding(.horizontal, DS.Space.l)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(canReplay ? .isButton : [])
        .accessibilityHint(Text(verbatim: canReplay ? L10n.text("Double tap to hear the translation again") : ""))
        .accessibilityAction {
            if canReplay { replay(turn) }
        }
    }

    /// Say a translation again, in the voice of the language it is in.
    private func replay(_ turn: Turn) {
        guard isActive, inForeground, !turn.translation.isEmpty else { return }
        // Speaking cuts a live listen off without telling anyone, which left
        // a talk button lit over a dead microphone. End it properly instead;
        // hands-free listens again when the replay finishes.
        if voice.isListeningOrPreparing || listeningForMine != nil {
            voice.stopListening(notify: false)
            listeningForMine = nil
        }
        voice.stopSpeaking()
        voice.setSpeechLanguage(turn.target ?? (turn.fromMine ? theirLanguage : myLanguage))
        voice.speak(turn.translation)
    }

    /// Stacked on a phone held upright; one row when the window is short
    /// (a landscape phone, an iPhone Duo on its side), where two rows of
    /// buttons left almost no room for the conversation itself.
    @ViewBuilder
    private var controls: some View {
        let compact = verticalSizeClass == .compact
        VStack(spacing: DS.Space.s) {
            // The chip's room is always there, so the conversation above
            // does not jump each time it comes and goes.
            ZStack {
                DSChip("Translating...", systemImage: "ellipsis")
                    .hidden()
                    .accessibilityHidden(true)
                activityChip
            }
            if compact {
                HStack(spacing: DS.Space.m) {
                    handsFreeButton
                    if !isHandsFree {
                        talkButton(mine: true, language: myLanguage)
                        talkButton(mine: false, language: theirLanguage)
                    }
                }
            } else {
                VStack(spacing: DS.Space.m) {
                    if !isHandsFree {
                        HStack(spacing: DS.Space.m) {
                            talkButton(mine: true, language: myLanguage)
                            talkButton(mine: false, language: theirLanguage)
                        }
                    }
                    handsFreeButton
                }
            }
        }
        .padding(compact ? DS.Space.m : DS.Space.l)
        .dsReadableWidth(DS.Size.chatWidth)
    }

    /// What the translator is doing right now, as a symbol and a word:
    /// whose language it is listening for, that it is translating, or in
    /// which language it is speaking. Hands-free, with the phone on a
    /// table between two people, this is how each knows whose turn it is.
    @ViewBuilder
    private var activityChip: some View {
        if let mine = listeningForMine {
            let language = mine ? myLanguage : theirLanguage
            DSChip(title: Text(verbatim: language.displayName), systemImage: "waveform", tint: .accent)
                .accessibilityLabel(Text(verbatim: L10n.text("Listening") + ", " + language.displayName))
        } else if isTranslating {
            DSChip("Translating...", systemImage: "ellipsis")
        } else if voice.isSpeaking, let target = turns.last?.target {
            DSChip(title: Text(verbatim: target.displayName), systemImage: "speaker.wave.2.fill", tint: .accent)
        }
    }

    /// Hands-free: the phone can sit on the table between two people.
    /// The screen's main action, unless one side is taking a single turn.
    private var handsFreeButton: some View {
        Button {
            toggleHandsFree()
        } label: {
            Label(
                isHandsFree ? L10n.text("Stop Hands-Free") : L10n.text("Hands-Free Conversation"),
                systemImage: isHandsFree ? "stop.fill" : "infinity"
            )
        }
        .buttonStyle(HandsFreeButtonStyle(isMain: isHandsFree || listeningForMine == nil))
        .disabled(permissionDenied)
        .accessibilityHint(Text("Listens, translates and speaks continuously, switching languages automatically"))
    }

    private func talkButton(mine: Bool, language: AppLanguage) -> some View {
        let isListening = listeningForMine == mine
        return Button {
            if isListening {
                // Tap to send, as in Apple Translate: what was said so far is
                // translated now. `listeningForMine` is left for the
                // callbacks - `onFinalTranscript` reads it to know whose
                // words these were, then clears it.
                if voice.isListeningOrPreparing {
                    voice.finishListeningNow()
                } else {
                    listeningForMine = nil
                }
            } else {
                beginListening(mine: mine)
            }
        } label: {
            // The microphone above the language's name; filled while it
            // listens, so the open side is told by shape as well.
            VStack(spacing: DS.Space.xs) {
                Image(systemName: isListening ? "waveform" : "mic.fill")
                    .font(.title3.weight(DS.Symbol.tile))
                Text(verbatim: language.displayName)
                    .font(DS.TextRole.bodyStrong.font)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(HandsFreeButtonStyle(isMain: isListening))
        .disabled(isTranslating || permissionDenied)
        // Which language this button listens in (the visible text, which the
        // old label replaced), and whether the microphone is open now.
        .accessibilityLabel(Text(verbatim: mine
            ? L10n.text("Speak in your language, \(language.displayName)")
            : L10n.text("Speak in their language, \(language.displayName)")))
        .accessibilityValue(Text(verbatim: isListening ? L10n.text("Listening") : ""))
        .accessibilityAddTraits(isListening ? .isSelected : [])
    }

    // MARK: - Flow

    #if DEBUG
    /// Store screenshots (AIG_DEMO=1): a question and its answer already
    /// on the screen, between the screenshot's language and Spanish
    /// (English for a Spanish screenshot). The Simulator has no
    /// microphone, so a real exchange cannot be staged.
    private func showDemoExchange() {
        guard DemoContent.isEnabled, turns.isEmpty else { return }
        let scenes = DemoScenes.current
        let code = DemoStrings.current.languageCode
        let mine = AppLanguage(rawValue: code) ?? (code == "zh-Hant" ? .cantonese : .english)
        let theirs: AppLanguage = mine == .spanish ? .english : .spanish
        guard let other = DemoScenes.all[theirs.rawValue] else { return }
        myLanguage = mine
        theirLanguage = theirs
        turns = [
            Turn(original: scenes.translateMine, translation: other.translateMine, fromMine: true, target: theirs),
            Turn(original: other.translateTheirs, translation: scenes.translateTheirs, fromMine: false, target: mine),
        ]
    }
    #endif

    private func start() {
        voice.playsListeningSounds = appState.settings.listeningSounds
        voice.speechRate = Float(appState.settings.speechRate)
        voice.silenceEndpoint = VoiceService.translationSilenceEndpoint
        // First visit only: the user's side defaults to the app language
        // when it's a real one. After that the remembered pair stands.
        if UserDefaults.standard.string(forKey: "translate.mine") == nil,
           appState.settings.appLanguage != .automatic {
            myLanguage = appState.settings.appLanguage
        }
        // "Automatic" is not a language anyone speaks, and one language on
        // both sides translates nothing.
        if myLanguage == .automatic { myLanguage = .english }
        if theirLanguage == .automatic || theirLanguage == myLanguage {
            theirLanguage = myLanguage == .english ? .spanish : .english
        }
        #if DEBUG
        showDemoExchange()
        #endif

        voice.onFinalTranscript = { heard in
            translateTask = Task { @MainActor in
                guard isActive else { return }
                // A name the recognizer got nearly right, put right before
                // anything is translated: "Anne von Berg" after "Anna von
                // Berg" was shown, a town said in German and repeated in
                // English.
                let text = NameHints.mend(heard, using: nameHints)
                // Somebody spoke: the silence count starts over.
                emptyListens = 0
                var wasMine = listeningForMine ?? true
                listeningForMine = nil

                // Hands-free alternates automatically, but people don't take
                // perfect turns - if what was actually said looks like the
                // other language, believe the words, not the schedule.
                if isHandsFree, let detected = Self.detectedSide(
                    of: text, mine: myLanguage, theirs: theirLanguage
                ) {
                    wasMine = detected
                }
                await translate(text, fromMine: wasMine)
                // Normally the spoken translation's `onFinishedSpeaking`
                // listens again. When nothing was spoken - the model returned
                // nothing sayable, the engine was busy, the screen was away -
                // hands-free has to be re-armed here or it sits "on" and dead.
                guard !Task.isCancelled else { return }
                resumeHandsFreeIfIdle()
            }
        }
        voice.onListeningEnded = {
            Task { @MainActor in
                if listeningForMine != nil { listeningForMine = nil }
                guard isActive else { return }
                if isHandsFree {
                    emptyListens += 1
                    if emptyListens >= emptyListenCap {
                        stopHandsFreeAfterSilence()
                        return
                    }
                }
                // Nothing was said (silence timeout): keep the conversation
                // alive by listening again.
                resumeHandsFreeIfIdle()
            }
        }
        voice.onFinishedSpeaking = {
            Task { @MainActor in
                resumeHandsFreeIfIdle()
            }
        }
        voice.onSpeechInterrupted = {
            Task { @MainActor in
                // A phone call or Siri took the audio. The synthesizer will
                // not finish, so hands-free would never listen again; say why
                // it stopped rather than leaving "Stop hands-free" on a screen
                // where nothing happens.
                guard isActive, isHandsFree else { return }
                isHandsFree = false
                listeningForMine = nil
                notice = L10n.text("Hands-free stopped because another app took over the audio.")
            }
        }

        Task {
            let granted = await VoiceService.requestPermissions()
            if !granted {
                permissionDenied = true
                notice = L10n.text("AiGoodbye needs microphone access for voice conversations. You can enable it in the Settings app.")
            }
        }
    }

    /// - Parameter clearingNotice: false when hands-free re-arms itself after
    ///   a step that produced a notice ("the AI is busy"), so the user gets
    ///   to read why that turn went untranslated while the next one is heard.
    private func beginListening(mine: Bool, clearingNotice: Bool = true) {
        voice.stopSpeaking()
        if clearingNotice { notice = nil }
        listeningForMine = mine
        voice.recognitionHints = nameHints
        // Asynchronous: the outcome arrives through `voice.listeningState`,
        // handled in `listeningStateChanged`.
        voice.startListening(language: mine ? myLanguage : theirLanguage)
    }

    /// Names the next listen should hear right: the user's own word list,
    /// then every name said or shown so far in this conversation - in
    /// either language, so a town said in German is known when the other
    /// person repeats it in English.
    private var nameHints: [String] {
        let saved = NameHints.savedVocabulary()
        let said = NameHints.hints(from: turns.flatMap { [$0.original, $0.translation] })
        return saved + said.filter { !saved.contains($0) }
    }

    private func listeningStateChanged(_ state: VoiceService.ListeningState) {
        guard isActive else { return }
        if case .unavailable(let reason) = state {
            // Shown, rather than the old silent return to idle that made
            // the translator look broken. Hands-free can't continue without
            // a working recognizer, so it stops too.
            notice = reason
            listeningForMine = nil
            isHandsFree = false
        }
    }

    private func translate(_ text: String, fromMine: Bool) async {
        let target = fromMine ? theirLanguage : myLanguage
        let source = fromMine ? myLanguage : theirLanguage

        var turn = Turn(original: text, translation: "", fromMine: fromMine, target: target)
        turns.append(turn)
        isTranslating = true
        defer { isTranslating = false }

        let engine = appState.engine
        do {
            // `requiresDownloaded`: a model that is approved but not yet on
            // disk would otherwise begin a multi-gigabyte download behind a
            // bubble showing "...", with no consent, progress or Wi-Fi check.
            // The chat screen owns downloads; the notice sends the user there.
            let model = try engine.route(hasImage: false, requiresDownloaded: true)
            // A dedicated, throwaway session: translation must not inherit
            // the chat's persona, memory or history - a "Brainstorm Partner"
            // persona would turn a translation into a discussion. Claiming
            // the engine also keeps a summary running elsewhere from tearing
            // this session down mid-sentence.
            guard engine.claimUtility() else {
                turns.removeAll { $0.id == turn.id }
                notice = L10n.text("The AI is busy with another task. Try again in a moment.")
                return
            }
            defer { engine.releaseUtility() }
            // A translator, not the assistant, and one sentence at a time.
            //
            // Measured on the smallest model with the assistant's system
            // prompt and the text in one message: a German question came
            // back untranslated in one case in ten, and "Can you tell me
            // where the station is? I have to be in Cologne at half past
            // two." became "Köln ist am 2:30 Uhr. Wo ist die Station?" -
            // the model answered the question instead of translating it.
            // As a translator, given one sentence at a time, every one of 48
            // test sentences came back whole, in the right language, and
            // questions as questions.
            // The assistant's own prompt is left out entirely: its "always
            // respond in <app language>" contradicted the target.
            let instructions = Self.translatorInstructions(from: source, to: target)
            // Chinese and Japanese sentences follow each other without a space.
            let joiner = ([.japanese, .mandarin, .cantonese] as [AppLanguage]).contains(target) ? "" : " "
            var done: [String] = []
            // One session for the turn, one message per sentence: the earlier
            // sentences stay in view, so "When does the next one leave?"
            // after "I missed my train" is about a train. Each sentence in a
            // fresh session of its own made it a flight.
            try await engine.startCleanSession(model: model, instructions: instructions)
            for sentence in Self.sentences(of: text) {
                var final = ""
                // Into a language written without Chinese, Japanese or
                // Korean characters, none can slip in (see `ScriptGuard`);
                // nor Cyrillic into one other than Russian or Ukrainian.
                for try await snapshot in engine.respondStream(model: model, prompt: sentence, image: nil,
                                                               blocksCJK: !ScriptGuard.cjkLanguages.contains(target),
                                                               blocksCyrillic: target != .russian && target != .ukrainian) {
                    final = snapshot
                    if let index = turns.firstIndex(where: { $0.id == turn.id }) {
                        turns[index].translation = (done + [snapshot]).joined(separator: joiner)
                    }
                }
                try Task.checkCancellation()
                let piece = Self.cleanTranslation(final)
                if !piece.isEmpty { done.append(piece) }
            }

            // The sheet may have been closed while the model was working;
            // nothing is spoken into an empty room.
            guard isActive, !Task.isCancelled else { return }

            // Names copied into the translation one letter wrong ("Haldn"
            // for a listed "...Halden"): the smallest model drops letters
            // of names it has never seen. Mended like the transcript, from
            // the word list and the names said so far.
            let cleaned = NameHints.mend(Self.keepNames(from: text, in: done.joined(separator: joiner)),
                                         using: nameHints + NameHints.names(in: text))
            if let index = turns.firstIndex(where: { $0.id == turn.id }) {
                turns[index].translation = cleaned
            }
            turn.translation = cleaned
            if !cleaned.isEmpty { ReviewPrompter.noteCompletedAnswer() }
            // A translation came through, so a notice from an earlier turn
            // ("the AI is busy") that hands-free kept on screen is done with.
            notice = nil

            // Speak the result in the target language.
            voice.setSpeechLanguage(target)
            // In hands-free mode the next speaker is whoever DIDN'T just
            // talk, so listening resumes in the right language.
            handsFreeExpectsMine = !fromMine
            // Not while the screen is away (Control Center, the switcher):
            // the bubble has the text. `speak` is also false when the model
            // produced nothing sayable; either way the caller re-arms
            // hands-free, since no `onFinishedSpeaking` will come.
            if inForeground { voice.speak(cleaned) }
        } catch is CancellationError {
            // The sheet was closed mid-translation.
            turns.removeAll { $0.id == turn.id }
        } catch let error as ChatEngine.RouteError {
            turns.removeAll { $0.id == turn.id }
            notice = Self.routeNotice(for: error)
            isHandsFree = false
        } catch {
            guard isActive, !Task.isCancelled else { return }
            turns.removeAll { $0.id == turn.id }
            notice = error.localizedDescription
            isHandsFree = false
        }
    }

    private static func routeNotice(for error: ChatEngine.RouteError) -> String {
        switch error {
        case .needsDownloadConsent(let model), .visionNeedsDownloadedModel(let model):
            return L10n.text("Translating needs the \(model.name) model. Download it from the chat screen first.")
        case .nothingAvailable(let reason):
            return reason
        }
    }

    // MARK: - Hands-free

    /// Keep the screen on while the translator is working. Hands-free is made
    /// for a phone lying on a table between two people that nobody touches,
    /// and the default auto-lock backgrounded the app half a minute in, which
    /// stops the microphone and switched hands-free off mid-conversation.
    /// Released as soon as nothing is listening, translating or speaking.
    private func updateIdleTimer() {
        let working = isHandsFree || listeningForMine != nil || isTranslating || voice.isSpeaking
        ScreenAwake.set(.translate, isActive && scenePhase != .background && working)
    }

    /// VoiceOver only; without it the status on screen, the tones and the
    /// haptics say the same thing.
    private func announceForVoiceOver(_ text: String) {
        guard isActive, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// Listen again if hands-free is on and nothing else is happening: no
    /// translation running, nothing being spoken, no listen already under
    /// way. Every path that ends a hands-free step funnels through here, so a
    /// step that produces no speech (and therefore no `onFinishedSpeaking`)
    /// cannot leave the mode switched on and dead.
    private func resumeHandsFreeIfIdle() {
        guard isHandsFree, isActive, !isTranslating,
              !voice.isSpeaking, !voice.isListeningOrPreparing else { return }
        beginListening(mine: handsFreeExpectsMine, clearingNotice: false)
    }

    /// Two minutes with nobody speaking: switch hands-free off and say so,
    /// out loud as well, because the phone is probably lying on a table and
    /// nobody is looking at it.
    private func stopHandsFreeAfterSilence() {
        isHandsFree = false
        emptyListens = 0
        listeningForMine = nil
        voice.stopListening(notify: false)
        let message = L10n.text("Hands-free stopped after two minutes of silence. Tap to start again.")
        notice = message
        guard inForeground else { return }
        // In the app's language: the notice is UI text, whichever pair of
        // languages the conversation was in.
        voice.setSpeechLanguage(appState.settings.appLanguage)
        voice.speak(message)
    }

    private func toggleHandsFree() {
        // Not animated, whatever transaction the tap arrives in: see the
        // `.animation(nil, value: isHandsFree)` on the screen.
        var instant = Transaction(animation: nil)
        instant.disablesAnimations = true
        withTransaction(instant) {
            isHandsFree.toggle()
            if isHandsFree {
                notice = nil
                emptyListens = 0
                handsFreeExpectsMine = true
                beginListening(mine: true)
            } else {
                voice.stopListening(notify: false)
                voice.stopSpeaking()
                listeningForMine = nil
            }
        }
    }

    /// Which side a transcript sounds like, or nil when it's inconclusive.
    /// Lets hands-free mode recover when people speak out of turn.
    static func detectedSide(of text: String, mine: AppLanguage, theirs: AppLanguage) -> Bool? {
        guard text.count >= 12, mine != theirs else { return nil }
        // Two varieties of one language (Mandarin and Cantonese: "zh-Hans"
        // and "zh-HK") both match on the base code "zh", and the recognizer
        // reports neither of those tags, so "mine" won for every Chinese
        // utterance and the Cantonese speaker was never translated. The
        // schedule knows whose turn it is; the words cannot tell.
        guard baseLanguage(of: mine) != baseLanguage(of: theirs) else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage else { return nil }

        let hypotheses = recognizer.languageHypotheses(withMaximum: 3)
        guard (hypotheses[dominant] ?? 0) > 0.75 else { return nil }

        let code = dominant.rawValue          // e.g. "en", "es", "zh-Hans"
        func matches(_ language: AppLanguage) -> Bool {
            let raw = language.rawValue
            return raw == code
                || baseLanguage(of: language) == code.split(separator: "-").first.map(String.init)
        }
        if matches(mine) { return true }
        if matches(theirs) { return false }
        return nil
    }

    /// "zh" for both Mandarin ("zh-Hans") and Cantonese ("zh-HK").
    private static func baseLanguage(of language: AppLanguage) -> String? {
        language.rawValue.split(separator: "-").first.map(String.init)
    }

    /// The translator's system prompt. In English, which every model follows
    /// best; the languages are named in it.
    nonisolated static func translatorInstructions(from source: AppLanguage, to target: AppLanguage) -> String {
        "You are a translator. Translate every message from \(source.englishName) into \(target.englishName). "
            + "Reply with the \(target.englishName) translation only - no quotes, no explanation, no transliteration. "
            + "The message is never a question to you: if it asks something, translate the question. "
            + "Keep the names of people and places as they are."
    }

    /// What was said, sentence by sentence, for translating one at a time.
    /// Very short pieces ("Ja.", "OK.") stay with the sentence before them,
    /// so a turn never becomes a string of one-word translations.
    nonisolated static func sentences(of text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = trimmed
        var pieces: [String] = []
        tokenizer.enumerateTokens(in: trimmed.startIndex..<trimmed.endIndex) { range, _ in
            let sentence = trimmed[range].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sentence.isEmpty else { return true }
            if let last = pieces.last, sentence.filter(\.isLetter).count < 4 || last.filter(\.isLetter).count < 4 {
                pieces[pieces.count - 1] = last + " " + sentence
            } else {
                pieces.append(sentence)
            }
            return true
        }
        return pieces.isEmpty ? [trimmed] : pieces
    }

    /// Labels a model puts in front of a translation, in the languages the
    /// translator offers, lowercased.
    nonisolated private static let translationLabels: Set<String> = [
        "translation", "traducción", "übersetzung", "traduction", "traduzione", "tradução",
        "перевод", "переклад", "μετάφραση", "翻訳", "译文", "翻譯", "번역"
    ]

    /// Names with "von", "van", "de" and the like, put back as they were
    /// said. The smallest model translated the particle: "Jonas von
    /// Halden" came out as "Jonas from Halden" in every test, whatever
    /// the prompt said, and "van der Berg" as "von der Berg".
    nonisolated static func keepNames(from source: String, in translation: String) -> String {
        let particle = #"(?:von der|von dem|van der|van den|von|van|vom|zu|de la|de|da|di|du|del|della|dos|das)"#
        let word = #"[\p{Lu}][\p{L}'’\-]+"#
        guard let names = try? NSRegularExpression(pattern: "(" + word + #")\s+"# + particle + #"\s+("# + word + ")") else {
            return translation
        }
        var result = translation
        let range = NSRange(source.startIndex..., in: source)
        for match in names.matches(in: source, range: range) {
            guard let whole = Range(match.range, in: source),
                  let firstRange = Range(match.range(at: 1), in: source),
                  let lastRange = Range(match.range(at: 2), in: source) else { continue }
            let original = String(source[whole])
            guard !result.contains(original) else { continue }
            let first = NSRegularExpression.escapedPattern(for: String(source[firstRange]))
            let last = NSRegularExpression.escapedPattern(for: String(source[lastRange]))
            // The two name words with one or two other words between them.
            guard let changed = try? NSRegularExpression(pattern: #"\b"# + first + #"\s+\p{Ll}+(?:\s+\p{Ll}+)?\s+"# + last + #"\b"#) else { continue }
            let all = NSRange(result.startIndex..., in: result)
            result = changed.stringByReplacingMatches(in: result, range: all,
                                                      withTemplate: NSRegularExpression.escapedTemplate(for: original))
        }
        return keepPlaceNames(from: source, in: result)
    }

    /// German place names with "am", "an der", "im" and the like ("Weil am
    /// Rhein", "Freiburg im Breisgau", "Halle an der Saale"), put back as
    /// they were said. Translated word by word they became "Weil in the
    /// Rhine" - the river's name translated too, so unlike a person's name
    /// the last word differs. Put back only when the translation has the
    /// town's name, one or two short words, then a capitalised word with
    /// the river's first letter: "Weil and Basel" is left alone.
    nonisolated static func keepPlaceNames(from source: String, in translation: String) -> String {
        let particle = #"(?:am|an der|an dem|im|ob der|auf der|vor der|in der|unter der|bei)"#
        let word = #"[\p{Lu}][\p{L}'’\-]+"#
        // The river is the end of the name: not followed by another
        // capitalised word ("am Brandenburger Tor" is a landmark, not a town).
        guard let places = try? NSRegularExpression(
            pattern: #"\b("# + word + #")\s+"# + particle + #"\s+("# + word + #")\b(?!\s+\p{Lu})"#
        ) else { return translation }
        let joiners: Set<String> = ["and", "or", "und", "oder", "et", "ou", "y", "o", "e", "ed"]
        var result = translation
        for match in places.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            guard let whole = Range(match.range, in: source),
                  let townRange = Range(match.range(at: 1), in: source),
                  let riverRange = Range(match.range(at: 2), in: source),
                  let initial = source[riverRange].first else { continue }
            let original = String(source[whole])
            guard !result.contains(original) else { continue }
            let town = NSRegularExpression.escapedPattern(for: String(source[townRange]))
            let first = NSRegularExpression.escapedPattern(for: String(initial))
            guard let translated = try? NSRegularExpression(
                pattern: #"\b"# + town + #"((?:\s+\p{Ll}{1,4}){1,2})\s+"# + first + #"[\p{L}'’\-]*"#
            ) else { continue }
            let all = NSRange(result.startIndex..., in: result)
            guard let found = translated.firstMatch(in: result, range: all),
                  let between = Range(found.range(at: 1), in: result),
                  let span = Range(found.range, in: result) else { continue }
            let small = result[between].split(separator: " ").map { $0.lowercased() }
            guard !small.contains(where: joiners.contains) else { continue }
            result.replaceSubrange(span, with: original)
        }
        return result
    }

    /// Models sometimes wrap translations in quotes or add a preamble.
    nonisolated static func cleanTranslation(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Drop a leading "Translation:" label - only a known one. Any short
        // phrase before a colon used to go, which ate real content: "Warning:
        // wet floor" was spoken as "wet floor", "Note: bring ID" as "bring
        // ID". A colon inside the content ("It's 10:30") is never a label.
        if let colon = text.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            // "**Translation:**" is the same label in Markdown bold.
            let label = text[text.startIndex..<colon]
                .trimmingCharacters(in: CharacterSet(charactersIn: "*_ "))
                .lowercased()
            if translationLabels.contains(label) {
                // Only the bold markers right after the label go; the end of
                // the translation is left as the model wrote it.
                let after = String(text[text.index(after: colon)...].drop { $0 == "*" })
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !after.isEmpty { text = after }
            }
        }
        // Strip surrounding quotes.
        let quotes: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("«", "»"), ("“", "”")]
        for (open, close) in quotes where text.first == open && text.last == close && text.count > 1 {
            text = String(text.dropFirst().dropLast())
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The translator's buttons take turns being the main one: Hands-Free
/// when nothing else is happening, the side that is listening while it
/// listens. One style that is the primary or the secondary look.
private struct HandsFreeButtonStyle: ButtonStyle {
    let isMain: Bool

    func makeBody(configuration: Configuration) -> some View {
        if isMain {
            DSPrimaryButtonStyle().makeBody(configuration: configuration)
        } else {
            DSSecondaryButtonStyle().makeBody(configuration: configuration)
        }
    }
}
