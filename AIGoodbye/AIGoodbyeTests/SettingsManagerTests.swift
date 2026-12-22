//
//  SettingsManagerTests.swift
//  AIGoodbyeTests
//
//  The app's settings: what a new install starts with, that a change is
//  still there after a relaunch, and that Reset brings every setting back.
//
//  SettingsManager keeps its values in the app's own UserDefaults, so each
//  test puts back what it found (the keys below, the language override and
//  the language L10n resolves strings in).
//

import AVFoundation
import Combine
import Foundation
import Testing
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct SettingsManagerTests {

    private static let keys = [
        "ai_temperature", "ai_context_window", "haptic_feedback", "app_language",
        "wifi_only_downloads", "speech_rate", "listening_sounds", "AppleLanguages"
    ]

    /// Runs `body` on empty settings, then puts back what was stored.
    private func onCleanSettings(_ body: (UserDefaults) throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        var saved: [String: Any] = [:]
        for key in Self.keys {
            // Only what the app itself stored: AppleLanguages also has a
            // value from the system, which is not ours to write back.
            if let value = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] {
                saved[key] = value
            }
            defaults.removeObject(forKey: key)
        }
        defer {
            for key in Self.keys {
                if let value = saved[key] {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
            // The language strings resolve in, as the app had it.
            let language = AppLanguage(rawValue: saved["app_language"] as? String ?? "") ?? .automatic
            L10n.apply(language)
        }
        try body(defaults)
    }

    @Test func aNewInstallStartsWithTheDocumentedDefaults() {
        onCleanSettings { _ in
            let settings = SettingsManager()
            #expect(settings.temperature == 0.7)
            #expect(settings.contextWindow == 8192)
            #expect(settings.hapticFeedbackEnabled)
            #expect(settings.wifiOnlyDownloads)
            #expect(settings.listeningSounds)
            #expect(settings.speechRate == Double(AVSpeechUtteranceDefaultSpeechRate))
            #expect(SettingsManager.speechRateRange.contains(settings.speechRate))
            #expect(settings.appLanguage == .automatic)
        }
    }

    @Test func readingTheDefaultsStoresNothing() {
        onCleanSettings { defaults in
            _ = SettingsManager()
            for key in Self.keys where key != "AppleLanguages" {
                #expect(defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] == nil, "\(key) was written")
            }
        }
    }

    @Test func everyChangeIsThereAfterARelaunch() {
        onCleanSettings { defaults in
            let settings = SettingsManager()
            settings.temperature = 0.3
            settings.contextWindow = 16_384
            settings.hapticFeedbackEnabled = false
            settings.wifiOnlyDownloads = false
            settings.listeningSounds = false
            settings.speechRate = 0.6
            settings.appLanguage = .german

            #expect(defaults.double(forKey: "ai_temperature") == 0.3)
            #expect(defaults.integer(forKey: "ai_context_window") == 16_384)
            #expect(defaults.string(forKey: "app_language") == "de")

            let relaunched = SettingsManager()
            #expect(relaunched.temperature == 0.3)
            #expect(relaunched.contextWindow == 16_384)
            #expect(!relaunched.hapticFeedbackEnabled)
            #expect(!relaunched.wifiOnlyDownloads)
            #expect(!relaunched.listeningSounds)
            #expect(relaunched.speechRate == 0.6)
            #expect(relaunched.appLanguage == .german)
        }
    }

    /// False and zero are values, not "never set".
    @Test func aSwitchTurnedOffIsNotMistakenForUnset() {
        onCleanSettings { defaults in
            defaults.set(false, forKey: "haptic_feedback")
            defaults.set(false, forKey: "wifi_only_downloads")
            defaults.set(false, forKey: "listening_sounds")
            let settings = SettingsManager()
            #expect(!settings.hapticFeedbackEnabled)
            #expect(!settings.wifiOnlyDownloads)
            #expect(!settings.listeningSounds)
            // The others still get their defaults.
            #expect(settings.temperature == 0.7)
            #expect(settings.contextWindow == 8192)
        }
    }

    @Test func aStoredSpeakingRateOutsideTheSliderIsBroughtInside() {
        onCleanSettings { defaults in
            defaults.set(0.95, forKey: "speech_rate")
            #expect(SettingsManager().speechRate == SettingsManager.speechRateRange.upperBound)
            defaults.set(0.05, forKey: "speech_rate")
            #expect(SettingsManager().speechRate == SettingsManager.speechRateRange.lowerBound)
            defaults.set(0.5, forKey: "speech_rate")
            #expect(SettingsManager().speechRate == 0.5)
        }
    }

    @Test func aStoredLanguageThisVersionDoesNotKnowFallsBackToAutomatic() {
        onCleanSettings { defaults in
            defaults.set("tlh", forKey: "app_language")
            #expect(SettingsManager().appLanguage == .automatic)
        }
    }

    @Test func choosingALanguageSwitchesStringsAtOnceAndForTheNextLaunch() {
        onCleanSettings { defaults in
            let settings = SettingsManager()
            settings.appLanguage = .german
            #expect(defaults.stringArray(forKey: "AppleLanguages") == ["de", "en"])
            #expect(L10n.locale.language.languageCode?.identifier == "de")
            #expect(L10n.text("Cancel") == "Abbrechen")

            settings.appLanguage = .japanese
            #expect(defaults.stringArray(forKey: "AppleLanguages") == ["ja", "en"])
            #expect(L10n.locale.language.languageCode?.identifier == "ja")

            // Back to the device's language: the override is gone.
            settings.appLanguage = .automatic
            #expect(defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] == nil)
            #expect(defaults.string(forKey: "app_language") == "auto")
        }
    }

    @Test func resetBringsEverySettingBackAndKeepsItThatWay() {
        onCleanSettings { defaults in
            let settings = SettingsManager()
            settings.temperature = 1.0
            settings.contextWindow = 32_768
            settings.hapticFeedbackEnabled = false
            settings.wifiOnlyDownloads = false
            settings.listeningSounds = false
            settings.speechRate = 0.4
            settings.appLanguage = .french

            settings.resetToDefaults()
            for candidate in [settings, SettingsManager()] {
                #expect(candidate.temperature == 0.7)
                #expect(candidate.contextWindow == 8192)
                #expect(candidate.hapticFeedbackEnabled)
                #expect(candidate.wifiOnlyDownloads)
                #expect(candidate.listeningSounds)
                #expect(candidate.speechRate == SettingsManager.defaultSpeechRate)
                #expect(candidate.appLanguage == .automatic)
            }
            #expect(defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] == nil)
        }
    }

    @Test func aChangeIsAnnouncedToWhoeverShowsTheSettings() {
        onCleanSettings { _ in
            let settings = SettingsManager()
            var announcements = 0
            let watch = settings.objectWillChange.sink { announcements += 1 }
            settings.temperature = 0.2
            settings.listeningSounds = false
            #expect(announcements == 2)
            watch.cancel()
        }
    }
}
