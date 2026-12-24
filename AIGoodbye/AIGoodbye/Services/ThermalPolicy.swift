//
//  ThermalPolicy.swift
//  AIGoodbye
//
//  What the app does when the device runs hot.
//
//  A language model is the hardest work a phone does: seconds of full GPU
//  for every answer, minutes of it in a long chat or with the camera
//  describing a room. iOS answers heat by slowing the chip, then by dimming
//  the screen, then by ending the app that causes it. Up to 3.6 the app
//  watched none of this, so the first thing a user learned about heat was
//  answers arriving at a third of the speed, and the second was the app
//  vanishing mid-sentence.
//
//  The rules, kept as plain decisions so they can be tested:
//  - serious: answers are kept short and end with a line that says why.
//  - critical: nothing is generated. A running answer stops where it is
//    and says so; a new one waits for the device to cool.
//  - the camera's "Keep describing" loop describes less often when warm
//    and stops when critical.
//  - a model that keeps heating the device earns a suggestion to switch
//    to the next smaller one.
//

import Foundation
import Combine

nonisolated enum ThermalPolicy {

    /// `ProcessInfo.ThermalState`, ordered.
    enum Level: Int, Comparable, Sendable {
        case nominal, fair, serious, critical

        init(_ state: ProcessInfo.ThermalState) {
            switch state {
            case .nominal: self = .nominal
            case .fair: self = .fair
            case .serious: self = .serious
            case .critical: self = .critical
            @unknown default: self = .nominal
            }
        }

        static func < (first: Level, second: Level) -> Bool { first.rawValue < second.rawValue }
    }

    // MARK: Answers

    enum AnswerAction: Equatable, Sendable {
        case proceed
        /// Keep the answer to about this many characters.
        case shorten(characters: Int)
        /// Generate nothing until the device has cooled.
        case pause
    }

    /// About 250 tokens: room for a real answer to a real question (a
    /// paragraph, a short list), a quarter of what a long one takes.
    static let shortAnswerCharacters: Int = {
        #if DEBUG
        // The Simulator's canned answer is shorter than the real limit:
        // AIG_THERMAL_SHORT=150 lets a UI test see one being kept short.
        if let forced = ProcessInfo.processInfo.environment["AIG_THERMAL_SHORT"].flatMap(Int.init) { return forced }
        #endif
        return 900
    }()

    static func answerAction(for level: Level) -> AnswerAction {
        switch level {
        case .nominal, .fair: return .proceed
        case .serious: return .shorten(characters: shortAnswerCharacters)
        case .critical: return .pause
        }
    }

    /// Whether an answer that is being kept short should end at `text`.
    ///
    /// At the end of a sentence or a line once the budget is used, so it
    /// does not stop mid-word; and at half as much again whatever the text
    /// looks like, because a long table or a code block has no sentence end
    /// to wait for. Never inside a code block that would be left open,
    /// short of that hard stop.
    static func shouldEnd(_ text: String, budget: Int) -> Bool {
        let length = text.count
        guard length >= budget else { return false }
        if length >= budget + budget / 2 { return true }
        let insideCode = text.components(separatedBy: "```").count % 2 == 0
        guard !insideCode, let last = text.last else { return false }
        return sentenceEnds.contains(last)
    }

    private static let sentenceEnds: Set<Character> = [".", "!", "?", "\n", "。", "！", "？", "…"]

    /// `text` with an open code block closed, ready for a note under it.
    static func closed(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.components(separatedBy: "```").count % 2 == 0 ? trimmed + "\n```" : trimmed
    }

    /// How long a new answer waits for a critical device to cool before
    /// the user is told to try again later.
    static let coolDownWait: TimeInterval = 90

    // MARK: Camera

    enum CameraPacing: Equatable, Sendable {
        case normal
        /// Wait `factor` times as long between descriptions, `floor`
        /// seconds at least.
        case slower(factor: Double, floor: TimeInterval)
        case pause
    }

    static func cameraPacing(for level: Level) -> CameraPacing {
        switch level {
        case .nominal: return .normal
        case .fair: return .slower(factor: 1.5, floor: 3)
        case .serious: return .slower(factor: 3, floor: 8)
        case .critical: return .pause
        }
    }

    /// The pause before the next description, or nil to stop describing.
    static func cameraDelay(base: TimeInterval, level: Level) -> TimeInterval? {
        switch cameraPacing(for: level) {
        case .normal: return base
        case .slower(let factor, let floor): return max(base * factor, floor)
        case .pause: return nil
        }
    }

    // MARK: A smaller model after repeated heat

    /// Hot answers within `strikeWindow` before a smaller model is suggested.
    static let strikesForSuggestion = 3
    static let strikeWindow: TimeInterval = 7 * 24 * 60 * 60
    /// Answers in one hot spell count once: a long chat on a hot afternoon
    /// is one occasion, not ten.
    static let strikeSpacing: TimeInterval = 20 * 60

    /// `strikes` with `now` added, unless it belongs to the last one's hot
    /// spell, and with everything older than the window dropped.
    static func strikes(_ strikes: [Date], adding now: Date) -> [Date] {
        var recent = strikes.filter { now.timeIntervalSince($0) < strikeWindow }.sorted()
        if let last = recent.last, now.timeIntervalSince(last) < strikeSpacing { return recent }
        recent.append(now)
        return recent
    }

    static func shouldSuggestSmallerModel(strikes: [Date], now: Date) -> Bool {
        strikes.filter { now.timeIntervalSince($0) < strikeWindow }.count >= strikesForSuggestion
    }
}

// MARK: - The device's state

/// The thermal state, published, with a way to wait for it to fall.
@MainActor
final class ThermalMonitor: ObservableObject {
    static let shared = ThermalMonitor()

    @Published private(set) var level: ThermalPolicy.Level

    private var observer: NSObjectProtocol?

    private init() {
        level = Self.currentLevel
        observer = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            let monitor = self
            Task { @MainActor in monitor?.refresh() }
        }
    }

    func refresh() {
        let now = Self.currentLevel
        if now != level { level = now }
    }

    static var currentLevel: ThermalPolicy.Level {
        #if DEBUG
        if let forced { return forced }
        #endif
        return ThermalPolicy.Level(ProcessInfo.processInfo.thermalState)
    }

    #if DEBUG
    /// The Simulator never gets warm: AIG_THERMAL=serious (or fair,
    /// critical) stands in, for the UI tests and screenshots. Read once:
    /// the level is asked for with every token of an answer.
    private static let forced: ThermalPolicy.Level? = {
        switch ProcessInfo.processInfo.environment["AIG_THERMAL"] {
        case "nominal": return .nominal
        case "fair": return .fair
        case "serious": return .serious
        case "critical": return .critical
        default: return nil
        }
    }()
    #endif

    /// Waits until the device is cooler than critical. False when it still
    /// is not after `timeout` seconds, or the wait was cancelled.
    func waitUntilBelowCritical(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Self.currentLevel == .critical {
            if Task.isCancelled || Date() >= deadline { return false }
            // Harmless `try?`: a cancelled sleep is caught by the check above.
            try? await Task.sleep(for: .seconds(2))
        }
        refresh()
        return true
    }
}

/// The device was too hot for the whole wait, so no answer was written.
struct TooHotToAnswer: LocalizedError {
    var errorDescription: String? {
        L10n.text("This device is too hot to answer right now. Let it cool down for a minute, then try again.")
    }
}

// MARK: - An answer under these rules

/// Wraps an answer's stream so the rules above apply to it, and measures
/// it on the way through. Everything it needs from the world is passed
/// in, so the tests can run it against a device that is as hot as they say.
@MainActor
enum HeatGovernor {

    /// How an answer went.
    struct Outcome: Equatable, Sendable {
        /// The model's own text, without any note of the app's.
        var text = ""
        /// The device was at serious or above at some point.
        var wasHot = false
        /// The app ended the answer (kept short, or stopped).
        var wasCut = false
        var wasCancelled = false
        /// Seconds from asking to the first piece of text, and from the
        /// first piece to the last; nil when nothing arrived.
        var secondsToFirstWord: Double?
        var generationSeconds: Double?
    }

    /// - Parameters:
    ///   - appliesNotes: true for a chat answer. A translation or a
    ///     meeting summary is never cut and never gets a line of the
    ///     app's appended: a note inside a translation is a wrong
    ///     translation. Those only wait when the device is critical.
    ///   - level: the device's thermal level, asked for with every piece.
    ///   - waitForCooling: waits out a critical device; false when it did
    ///     not cool in time.
    ///   - make: starts the real answer. Called once the device may work.
    ///   - onCut: the app is about to end the answer. Returns a further
    ///     line to put under the note (the smaller-model suggestion).
    ///   - onEnd: the answer is over, however it ended.
    static func stream(
        appliesNotes: Bool,
        phrases: ThermalPhrases,
        level: @escaping @MainActor () -> ThermalPolicy.Level,
        waitForCooling: @escaping @MainActor () async -> Bool,
        make: @escaping @MainActor () -> AsyncThrowingStream<String, Error>,
        onCut: @escaping @MainActor () -> String? = { nil },
        onEnd: @escaping @MainActor (Outcome) -> Void = { _ in }
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task { @MainActor in
                var outcome = Outcome()
                let clock = ContinuousClock()
                let asked = clock.now
                do {
                    // Critical before a word is written: nothing starts.
                    // The chat shows why in place of the answer; the real
                    // answer replaces that line when it comes.
                    if ThermalPolicy.answerAction(for: level()) == .pause {
                        outcome.wasHot = true
                        if appliesNotes { continuation.yield(phrases.waiting) }
                        guard await waitForCooling() else {
                            outcome.wasCancelled = Task.isCancelled
                            onEnd(outcome)
                            if Task.isCancelled {
                                continuation.finish()
                            } else {
                                // The waiting line is taken back first: it
                                // must not be saved as if it were the
                                // answer. The error says what happened.
                                if appliesNotes { continuation.yield("") }
                                continuation.finish(throwing: TooHotToAnswer())
                            }
                            return
                        }
                    }

                    var first: ContinuousClock.Instant?
                    var last = asked
                    var note: String?
                    for try await snapshot in make() {
                        if Task.isCancelled { break }
                        let now = clock.now
                        if first == nil, !snapshot.isEmpty { first = now }
                        last = now
                        outcome.text = snapshot

                        let action = ThermalPolicy.answerAction(for: level())
                        if action != .proceed { outcome.wasHot = true }
                        if appliesNotes {
                            // Critical in the middle of an answer: what is
                            // written stays, and the GPU gets its rest.
                            if action == .pause, !snapshot.isEmpty {
                                note = phrases.stopped
                                break
                            }
                            if case .shorten(let budget) = action, ThermalPolicy.shouldEnd(snapshot, budget: budget) {
                                note = phrases.shortened
                                break
                            }
                        }
                        continuation.yield(snapshot)
                    }
                    outcome.wasCancelled = Task.isCancelled
                    if let first {
                        outcome.secondsToFirstWord = Self.seconds(first - asked)
                        outcome.generationSeconds = Self.seconds(last - first)
                    }
                    if let note, !outcome.wasCancelled {
                        outcome.wasCut = true
                        var ending = ThermalPolicy.closed(outcome.text) + "\n\n" + note
                        if let more = onCut() { ending += "\n\n" + more }
                        continuation.yield(ending)
                    }
                    onEnd(outcome)
                    continuation.finish()
                } catch {
                    onEnd(outcome)
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}

// MARK: - Which models ran hot

/// When each model's answers were written on a hot device, so a model that
/// keeps doing it can be answered with a suggestion (`ThermalPolicy
/// .shouldSuggestSmallerModel`). Kept in UserDefaults: a handful of dates.
@MainActor
enum HeatHistory {
    private static let key = "heat_strikes_by_model"

    private static func all(in defaults: UserDefaults) -> [String: [Double]] {
        defaults.dictionary(forKey: key) as? [String: [Double]] ?? [:]
    }

    static func strikes(for modelId: String, in defaults: UserDefaults = .standard) -> [Date] {
        (all(in: defaults)[modelId] ?? []).map(Date.init(timeIntervalSince1970:))
    }

    /// An answer from `modelId` was written with the device at serious or
    /// above.
    static func noteHotAnswer(modelId: String, now: Date = Date(), in defaults: UserDefaults = .standard) {
        var stored = all(in: defaults)
        stored[modelId] = ThermalPolicy.strikes(strikes(for: modelId, in: defaults), adding: now)
            .map(\.timeIntervalSince1970)
        defaults.set(stored, forKey: key)
    }

    /// Forget a model's hot spells: the user switched away from it, or
    /// said they want to keep it.
    static func clear(modelId: String, in defaults: UserDefaults = .standard) {
        var stored = all(in: defaults)
        stored[modelId] = nil
        defaults.set(stored, forKey: key)
    }

    /// The smaller model to suggest in place of `model`, when it has run
    /// hot often enough lately and a smaller one fits this device.
    static func suggestion(for model: AIModel, now: Date = Date(), in defaults: UserDefaults = .standard) -> AIModel? {
        guard model.backend == .mlx,
              ThermalPolicy.shouldSuggestSmallerModel(strikes: strikes(for: model.id, in: defaults), now: now)
        else { return nil }
        return model.nextSmaller(fitting: DeviceCapability.modelMemoryBudgetGB)
    }
}

// MARK: - What the chat says

/// The lines the app puts into the chat itself when heat changes an
/// answer, in the answer's language.
nonisolated struct ThermalPhrases: Sendable {
    /// Under an answer that was kept short.
    let shortened: String
    /// Under an answer that was stopped part-way.
    let stopped: String
    /// Shown in place of an answer while the app waits for the device to cool.
    let waiting: String
    /// Added once a model has run hot repeatedly; `{model}` is the smaller one.
    let smallerModel: String

    static func `for`(_ language: AppLanguage) -> ThermalPhrases {
        table[language] ?? table[.english]!
    }

    private static let table: [AppLanguage: ThermalPhrases] = [
        .english: ThermalPhrases(
            shortened: "(Kept short because this device is hot. Ask again once it has cooled down and I can go into more detail.)",
            stopped: "(Stopped here because this device is too hot. Ask again once it has cooled down.)",
            waiting: "This device is too hot right now. I am waiting for it to cool down before I answer.",
            smallerModel: "(This model has made the device hot several times. A smaller one, {model}, runs cooler: you can switch under Choose AI Model.)"
        ),
        .german: ThermalPhrases(
            shortened: "(Kurz gehalten, weil dieses Gerät heiß ist. Frag noch einmal, wenn es abgekühlt ist, dann kann ich ausführlicher antworten.)",
            stopped: "(Hier abgebrochen, weil dieses Gerät zu heiß ist. Frag noch einmal, wenn es abgekühlt ist.)",
            waiting: "Dieses Gerät ist gerade zu heiß. Ich warte, bis es abgekühlt ist, und antworte dann.",
            smallerModel: "(Dieses Modell hat das Gerät schon mehrmals heiß werden lassen. Ein kleineres, {model}, bleibt kühler: Du kannst unter „KI-Modell auswählen“ wechseln.)"
        ),
        .french: ThermalPhrases(
            shortened: "(Réponse courte, car cet appareil est chaud. Repose la question quand il aura refroidi et je pourrai détailler.)",
            stopped: "(Arrêté ici, car cet appareil est trop chaud. Repose la question quand il aura refroidi.)",
            waiting: "Cet appareil est trop chaud pour l'instant. J'attends qu'il refroidisse avant de répondre.",
            smallerModel: "(Ce modèle a fait chauffer l'appareil plusieurs fois. Un modèle plus petit, {model}, chauffe moins : tu peux changer dans « Choisir le modèle d'IA ».)"
        ),
        .spanish: ThermalPhrases(
            shortened: "(Respuesta breve porque este dispositivo está caliente. Vuelve a preguntar cuando se haya enfriado y podré dar más detalle.)",
            stopped: "(Me detengo aquí porque este dispositivo está demasiado caliente. Vuelve a preguntar cuando se haya enfriado.)",
            waiting: "Este dispositivo está demasiado caliente ahora mismo. Espero a que se enfríe antes de responder.",
            smallerModel: "(Este modelo ha calentado el dispositivo varias veces. Uno más pequeño, {model}, calienta menos: puedes cambiar en «Elegir modelo de IA».)"
        ),
        .italian: ThermalPhrases(
            shortened: "(Risposta breve perché questo dispositivo è caldo. Chiedi di nuovo quando si sarà raffreddato e potrò entrare nei dettagli.)",
            stopped: "(Mi fermo qui perché questo dispositivo è troppo caldo. Chiedi di nuovo quando si sarà raffreddato.)",
            waiting: "Questo dispositivo è troppo caldo in questo momento. Aspetto che si raffreddi prima di rispondere.",
            smallerModel: "(Questo modello ha surriscaldato il dispositivo più volte. Uno più piccolo, {model}, scalda meno: puoi cambiare in «Scegli modello IA».)"
        ),
        .portuguese: ThermalPhrases(
            shortened: "(Resposta curta porque este dispositivo está quente. Pergunte de novo quando ele esfriar e eu posso detalhar mais.)",
            stopped: "(Parei aqui porque este dispositivo está quente demais. Pergunte de novo quando ele esfriar.)",
            waiting: "Este dispositivo está quente demais agora. Estou esperando ele esfriar antes de responder.",
            smallerModel: "(Este modelo já esquentou o dispositivo várias vezes. Um menor, {model}, esquenta menos: você pode trocar em “Escolher modelo de IA”.)"
        ),
        .russian: ThermalPhrases(
            shortened: "(Ответ короткий, потому что устройство нагрелось. Спроси ещё раз, когда оно остынет, и я отвечу подробнее.)",
            stopped: "(Останавливаюсь здесь, потому что устройство слишком горячее. Спроси ещё раз, когда оно остынет.)",
            waiting: "Устройство сейчас слишком горячее. Жду, пока оно остынет, и тогда отвечу.",
            smallerModel: "(Эта модель уже несколько раз нагревала устройство. Модель поменьше, {model}, греется меньше: переключиться можно в разделе «Выбрать модель ИИ».)"
        ),
        .ukrainian: ThermalPhrases(
            shortened: "(Відповідь коротка, бо пристрій нагрівся. Запитай ще раз, коли він охолоне, і я відповім докладніше.)",
            stopped: "(Зупиняюся тут, бо пристрій надто гарячий. Запитай ще раз, коли він охолоне.)",
            waiting: "Пристрій зараз надто гарячий. Чекаю, доки він охолоне, і тоді відповім.",
            smallerModel: "(Ця модель уже кілька разів нагрівала пристрій. Менша модель, {model}, гріється менше: перемкнутися можна в розділі «Вибрати модель ШІ».)"
        ),
        .greek: ThermalPhrases(
            shortened: "(Σύντομη απάντηση, επειδή η συσκευή είναι ζεστή. Ρώτησε ξανά όταν κρυώσει και θα απαντήσω πιο αναλυτικά.)",
            stopped: "(Σταματώ εδώ, επειδή η συσκευή είναι πολύ ζεστή. Ρώτησε ξανά όταν κρυώσει.)",
            waiting: "Η συσκευή είναι πολύ ζεστή αυτή τη στιγμή. Περιμένω να κρυώσει πριν απαντήσω.",
            smallerModel: "(Αυτό το μοντέλο έχει ζεστάνει τη συσκευή αρκετές φορές. Ένα μικρότερο, το {model}, ζεσταίνει λιγότερο: μπορείς να αλλάξεις στο «Επιλογή μοντέλου AI».)"
        ),
        .japanese: ThermalPhrases(
            shortened: "(デバイスが熱くなっているため、短くまとめました。冷めてからもう一度聞いてもらえれば、詳しく答えます。)",
            stopped: "(デバイスが熱くなりすぎたため、ここで止めました。冷めてからもう一度聞いてください。)",
            waiting: "デバイスが熱くなりすぎています。冷めるのを待ってから答えます。",
            smallerModel: "(このモデルでデバイスが何度か熱くなっています。より小さい{model}なら発熱が抑えられます。「AIモデルを選択」で切り替えられます。)"
        ),
        .korean: ThermalPhrases(
            shortened: "(기기가 뜨거워서 짧게 답했습니다. 식은 뒤에 다시 물어보면 더 자세히 답하겠습니다.)",
            stopped: "(기기가 너무 뜨거워서 여기서 멈췄습니다. 식은 뒤에 다시 물어봐 주세요.)",
            waiting: "지금 기기가 너무 뜨겁습니다. 식을 때까지 기다렸다가 답하겠습니다.",
            smallerModel: "(이 모델을 쓰면서 기기가 여러 번 뜨거워졌습니다. 더 작은 {model}은 열이 덜 납니다. 'AI 모델 선택'에서 바꿀 수 있습니다.)"
        ),
        .mandarin: ThermalPhrases(
            shortened: "（设备温度较高，所以回答得比较简短。等它降温后再问一次，我可以说得更详细。）",
            stopped: "（设备温度过高，所以先停在这里。等它降温后请再问一次。）",
            waiting: "设备现在温度过高。我会等它降温后再回答。",
            smallerModel: "（这个模型已经多次让设备发热。较小的 {model} 发热更少：可以在“选择 AI 模型”中切换。）"
        ),
        .traditionalChinese: ThermalPhrases(
            shortened: "（這部裝置溫度偏高，所以先簡短回答。等它降溫後再問一次，我可以說得更詳細。）",
            stopped: "（這部裝置溫度太高，所以先停在這裡。等它降溫後請再問一次。）",
            waiting: "這部裝置現在溫度太高。我會等它降溫後再回答。",
            smallerModel: "（這個模型已經好幾次讓裝置發燙。較小的 {model} 比較不會發熱：可以在「選擇 AI 模型」中切換。）"
        ),
        .cantonese: ThermalPhrases(
            shortened: "（部機而家好熱，所以答得短啲。等佢涼返之後再問一次，我可以講得詳細啲。）",
            stopped: "（部機太熱，所以喺呢度停住先。等佢涼返之後請再問一次。）",
            waiting: "部機而家太熱。我會等佢涼返先至答你。",
            smallerModel: "（呢個模型已經幾次令部機發熱。細啲嘅 {model} 冇咁熱：可以喺「選擇 AI 模型」度轉。）"
        ),
    ]
}
