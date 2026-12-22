//
//  SettingsManager.swift
//  AIGoodbye
//
//  Centralized settings management with persistence
//

import Foundation
import SwiftUI
import Combine
import AVFoundation
import UIKit

class SettingsManager: ObservableObject {
    private let defaults = UserDefaults.standard

    // MARK: - Keys

    private enum Keys {
        static let temperature = "ai_temperature"
        static let contextWindow = "ai_context_window"
        static let hapticFeedback = "haptic_feedback"
        static let appLanguage = "app_language"
        static let wifiOnlyDownloads = "wifi_only_downloads"
        static let speechRate = "speech_rate"
        static let listeningSounds = "listening_sounds"
        static let memorySuggestions = "memory_suggestions"
        static let useEarlierChats = "use_earlier_chats"
    }

    // MARK: - Memory

    /// What the app does when an ordinary message says something worth
    /// remembering ("Ich wohne in Lindau").
    enum MemorySuggestions: String, CaseIterable, Sendable {
        /// Offer it under the message: "Remember: ...? Save / Not now".
        case ask
        /// Save it and say so.
        case automatic
        /// Leave it. "Remember that ..." still saves.
        case never
    }

    @Published var memorySuggestions: MemorySuggestions {
        didSet { defaults.set(memorySuggestions.rawValue, forKey: Keys.memorySuggestions) }
    }

    /// "Use earlier chats": whether an answer may draw on exchanges from
    /// other chats (`ChatRecall`). Nil until the user decides; the model
    /// then does (`usesEarlierChats(with:)`).
    @Published var useEarlierChats: Bool? {
        didSet {
            if let useEarlierChats {
                defaults.set(useEarlierChats, forKey: Keys.useEarlierChats)
            } else {
                defaults.removeObject(forKey: Keys.useEarlierChats)
            }
        }
    }

    /// Whether earlier chats are used with a model of `tier`: the user's
    /// choice, and without one on for every model but the smallest. An
    /// old question next to the new one is what the 0.8B models are most
    /// likely to answer instead.
    func usesEarlierChats(with tier: PromptBuilder.Tier) -> Bool {
        useEarlierChats ?? (tier != .compact)
    }

    // MARK: - AI Settings

    /// Sampling temperature (0.1...1.0). Lower = more precise, higher = more creative.
    @Published var temperature: Double {
        didSet { defaults.set(temperature, forKey: Keys.temperature) }
    }

    /// Context window in tokens (4096...32768). How much history the model re-reads.
    @Published var contextWindow: Int {
        didSet { defaults.set(contextWindow, forKey: Keys.contextWindow) }
    }

    // MARK: - Feedback Settings

    @Published var hapticFeedbackEnabled: Bool {
        didSet { defaults.set(hapticFeedbackEnabled, forKey: Keys.hapticFeedback) }
    }

    /// Only download models over Wi-Fi (models are 1-6 GB).
    @Published var wifiOnlyDownloads: Bool {
        didSet { defaults.set(wifiOnlyDownloads, forKey: Keys.wifiOnlyDownloads) }
    }

    // MARK: - Speech

    /// The rate spoken answers use. AVSpeechUtterance's scale, where the
    /// default (0.5) is a normal pace; the range stops short of the extremes,
    /// which are unintelligible.
    static let speechRateRange: ClosedRange<Double> = 0.35...0.65
    static var defaultSpeechRate: Double { Double(AVSpeechUtteranceDefaultSpeechRate) }

    @Published var speechRate: Double {
        didSet { defaults.set(speechRate, forKey: Keys.speechRate) }
    }

    /// Short system tones when the microphone opens and closes, so eyes-free
    /// use knows when to talk.
    @Published var listeningSounds: Bool {
        didSet { defaults.set(listeningSounds, forKey: Keys.listeningSounds) }
    }

    // MARK: - Language

    /// App-wide language. Switches the UI and the AI's response language.
    @Published var appLanguage: AppLanguage {
        didSet {
            defaults.set(appLanguage.rawValue, forKey: Keys.appLanguage)
            Self.applySystemLanguageOverride(appLanguage)
        }
    }

    /// Mirror the choice into AppleLanguages so string lookups that resolve
    /// through the main bundle (and the next cold launch) follow it too, and
    /// point L10n at the right language bundle for instant switching.
    private static func applySystemLanguageOverride(_ language: AppLanguage) {
        if language == .automatic {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([language.rawValue, "en"], forKey: "AppleLanguages")
        }
        L10n.apply(language)
    }

    // MARK: - Initialization

    init() {
        // Load saved values or use defaults ("never set" checked explicitly,
        // so a legitimate stored value can never be mistaken for unset).
        self.temperature = defaults.object(forKey: Keys.temperature) == nil
            ? 0.7
            : defaults.double(forKey: Keys.temperature)

        self.contextWindow = defaults.object(forKey: Keys.contextWindow) == nil
            ? 8192
            : defaults.integer(forKey: Keys.contextWindow)

        self.hapticFeedbackEnabled = defaults.object(forKey: Keys.hapticFeedback) == nil
            ? true
            : defaults.bool(forKey: Keys.hapticFeedback)

        self.wifiOnlyDownloads = defaults.object(forKey: Keys.wifiOnlyDownloads) == nil
            ? true
            : defaults.bool(forKey: Keys.wifiOnlyDownloads)

        // Clamped on the way in: a value stored by a build with a wider
        // range must not put the slider outside its track.
        self.speechRate = defaults.object(forKey: Keys.speechRate) == nil
            ? Self.defaultSpeechRate
            : min(max(defaults.double(forKey: Keys.speechRate), Self.speechRateRange.lowerBound),
                  Self.speechRateRange.upperBound)

        self.listeningSounds = defaults.object(forKey: Keys.listeningSounds) == nil
            ? true
            : defaults.bool(forKey: Keys.listeningSounds)

        self.memorySuggestions = defaults.string(forKey: Keys.memorySuggestions)
            .flatMap(MemorySuggestions.init(rawValue:)) ?? .ask
        self.useEarlierChats = defaults.object(forKey: Keys.useEarlierChats) as? Bool

        let storedLanguage = AppLanguage(
            rawValue: defaults.string(forKey: Keys.appLanguage) ?? AppLanguage.automatic.rawValue
        ) ?? .automatic
        self.appLanguage = storedLanguage
        L10n.apply(storedLanguage)
    }

    // MARK: - Reset

    func resetToDefaults() {
        temperature = 0.7
        contextWindow = 8192
        hapticFeedbackEnabled = true
        wifiOnlyDownloads = true
        speechRate = Self.defaultSpeechRate
        listeningSounds = true
        memorySuggestions = .ask
        useEarlierChats = nil
        appLanguage = .automatic
        resetReliabilitySettings()
    }

    // MARK: - Reliability, privacy and accessibility (feat/reliability)
    //
    // Everything this block needs is inside it, the reset included, so it
    // merges cleanly beside the keys other branches add above.

    /// The opt-in online lookup (`OnlineLookup`): off until the user turns
    /// it on in the Privacy Center, and off again after a reset. The key is
    /// `OnlineLookup`'s own, which the lookup reads directly, so the switch
    /// and the code that connects can never disagree.
    @Published var onlineLookupEnabled: Bool = OnlineLookup.isEnabled() {
        didSet { OnlineLookup.setEnabled(onlineLookupEnabled) }
    }

    private static let answerSoundsKey = "answer_sounds"

    /// A short tone when the AI starts on an answer and when it is done
    /// (`AnswerCues`). Until the user chooses, it is on for people using
    /// VoiceOver, who have no other sign that the app is working, and off
    /// for everyone else.
    @Published var answerSounds: Bool = UserDefaults.standard.object(forKey: SettingsManager.answerSoundsKey) as? Bool
        ?? UIAccessibility.isVoiceOverRunning {
        didSet { UserDefaults.standard.set(answerSounds, forKey: Self.answerSoundsKey) }
    }

    private func resetReliabilitySettings() {
        onlineLookupEnabled = false
        answerSounds = UIAccessibility.isVoiceOverRunning
        // Back to "not chosen", so the default follows VoiceOver again.
        UserDefaults.standard.removeObject(forKey: Self.answerSoundsKey)
        resetChatSettings()
    }

    // MARK: - Chat (feat/chat-ui)
    //
    // One block, like the one above, so it merges beside the keys other
    // branches add.

    /// Read by the chat through `@AppStorage`, so the bubbles follow the
    /// switch while Settings is still open over them.
    static let showAnswerSpeedKey = "show_answer_speed"

    /// "Show answer speed": the speed an answer was written at, beside
    /// its time ("23 tok/s"). Off by default: most people never want the
    /// number, and the details sheet has it for those who do.
    @Published var showAnswerSpeed: Bool = UserDefaults.standard.bool(forKey: SettingsManager.showAnswerSpeedKey) {
        didSet { UserDefaults.standard.set(showAnswerSpeed, forKey: Self.showAnswerSpeedKey) }
    }

    private func resetChatSettings() {
        showAnswerSpeed = false
    }

    // MARK: - Spotlight, Siri and Shortcuts (feat/intents)
    //
    // Everything this block needs is inside it, so it merges cleanly
    // beside the keys other branches add above.

    nonisolated static let showInSpotlightKey = "show_in_spotlight"

    /// "Show in Spotlight": whether the titles of chats, projects,
    /// recordings and library documents (and a line of each chat) are
    /// handed to the system, where its search, Siri and the Shortcuts
    /// pickers show them. On until the user switches it off.
    ///
    /// With the app lock on, nothing is handed over whatever this says
    /// (`SystemExposure.allowsPublishing`): the system's search would show
    /// to anyone holding the unlocked phone what the lock is there to hide.
    ///
    /// Deliberately not part of `resetToDefaults()`: a reset must not start
    /// publishing titles that the user chose to keep to the app.
    @Published var showInSpotlight: Bool = UserDefaults.standard.object(forKey: SettingsManager.showInSpotlightKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(showInSpotlight, forKey: Self.showInSpotlightKey) }
    }
}

// MARK: - Keychain Helper

enum KeychainHelper {
    /// Returns true only if the value is actually stored — callers that gate
    /// destructive state (like locking a folder) must check this.
    @discardableResult
    static func save(key: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        SecItemDelete(query as CFDictionary)
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func load(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }

        return string
    }

    static func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]

        SecItemDelete(query as CFDictionary)
    }
}
