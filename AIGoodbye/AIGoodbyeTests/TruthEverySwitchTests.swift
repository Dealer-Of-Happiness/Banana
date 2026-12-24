//
//  TruthEverySwitchTests.swift
//  AIGoodbyeTests
//
//  Every sentence the app says about where data is and goes, in every
//  combination of the four switches (Online lookup, iCloud sync, use
//  models of other devices, share this device's models) and in all
//  fourteen languages.
//
//  The rule the tests hold: a strong sentence ("never leaves your
//  device", "stored on this device only", "100% on device") is said
//  exactly while it is true, and so it is still said as the app ships,
//  with everything off. With a switch on that makes it untrue, the
//  sentence in its place does not contain it, in any language.
//

import Testing
import Foundation
@testable import AIGoodbye

// MARK: - What the assistant answers in chat

struct TruthInChatTests {

    static let languages = AppLanguage.allCases.filter { $0 != .automatic }
    static let states = AppTruth.Settings.allCombinations

    private func assistant(_ settings: AppTruth.Settings, pictures: Bool = true, onAnotherDevice: Bool = false) -> AppFacts.Assistant {
        AppFacts.Assistant(appVersion: "4.0", modelName: onAnotherDevice ? "Qwen3.6 27B · Mac in Lindau" : "Qwen3.5 Vision 2B",
                           modelMaker: onAnotherDevice ? nil : "Alibaba", seesPictures: pictures,
                           settings: settings, onAnotherDevice: onAnotherDevice)
    }

    @Test func thereAreSixteenStatesAndTheDefaultsAreAllOff() {
        #expect(Self.states.count == 16)
        #expect(Set(Self.states.map { "\($0)" }).count == 16)
        #expect(Self.states.filter(\.everythingStaysHere) == [.defaults])
        #expect(Self.states.filter(\.keptOnlyHere).count == 4)
        #expect(Self.languages.count == 14)
    }

    /// {stored}: "only on this device" exactly while neither a copy is in
    /// iCloud nor a question (with notes and passages) goes to another
    /// device; each of those is said when it is so.
    @Test func whereChatsAreKeptIsSaidAsItIsInEveryLanguageAndState() {
        for language in Self.languages {
            let phrases = AppTruth.Phrases.for(language)
            let devices = AppTruth.DevicePhrases.for(language)
            // The sentences differ, or the test below could not tell them apart.
            #expect(Set([phrases.storedLocal, phrases.storedSynced, devices.storedHere, devices.travels]).count == 4, "\(language)")
            for state in Self.states {
                let stored = AppTruth.stored(language: language, settings: state)
                let label = "\(language) \(state): \(stored)"
                #expect(stored.contains(phrases.storedLocal) == state.keptOnlyHere, "\(label)")
                #expect(stored.contains(phrases.storedSynced) == state.iCloudSync, "\(label)")
                #expect(stored.contains(devices.travels) == state.usesOtherDevices, "\(label)")
                #expect(stored.contains(devices.storedHere) == (state.usesOtherDevices && !state.iCloudSync), "\(label)")
                // Sharing this device's models and a lookup send nothing
                // of what is kept here.
                var without = state
                without.sharesModels = false
                without.onlineLookup = false
                #expect(stored == AppTruth.stored(language: language, settings: without), "\(label)")

                let about = AppFacts.selfAnswer(.about, assistant: assistant(state), language: language)
                #expect(about.contains(stored), "\(label)")
                #expect(!about.contains("{") && !about.contains("}"), "a placeholder is left: \(about)")
                #expect(about.contains(phrases.storedLocal) == state.keptOnlyHere, "\(language) \(state)")
            }
        }
    }

    /// The table of "runs on your device" sentences follows the answers:
    /// an answer that is reworded must be reworded here too.
    @Test func everyOnDeviceSentenceOfTheAnswersIsInTheTable() {
        #expect(AppTruth.DevicePhrases.all.count == 14)
        for language in Self.languages {
            let devices = AppTruth.DevicePhrases.for(language)
            let own = AppFacts.SelfPhrases.for(language)
            let answers = [own.programmingLanguage, own.origin, own.model, own.about, own.aboutNoPictures, own.abilities,
                           own.abilitiesNoPictures, DeveloperAnswers.Phrases.for(language).greetings]
            #expect(devices.claims.count == 6, "\(language)")
            for claim in devices.claims {
                #expect(answers.contains { $0.contains(claim.says) }, "\(language): no answer says: \(claim.says)")
                #expect(claim.says != claim.whenOnAnotherDevice)
                for text in [claim.says, claim.whenOnAnotherDevice, devices.storedHere, devices.travels, devices.sourceElsewhere] {
                    #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "a dash in \(language): \(text)")
                }
            }
            // Each answer that speaks of the device has its sentence.
            for answer in answers {
                #expect(devices.claims.contains { answer.contains($0.says) }, "\(language): nothing in the table for: \(answer)")
            }
            #expect(devices.sourceElsewhere.contains("{model}"), "\(language)")
        }
    }

    /// With the model on another device, no answer says that it runs on
    /// this one; with the model here, not a word changes.
    @Test func theAnswersAboutTheModelAreTrueWhenAnotherDeviceAnswers() {
        let topics: [AppFacts.SelfTopic] = [.programmingLanguage, .origin, .model, .about, .abilities]
        for language in Self.languages {
            let devices = AppTruth.DevicePhrases.for(language)
            for state in Self.states {
                for topic in topics {
                    for pictures in [true, false] {
                        let here = AppFacts.selfAnswer(topic, assistant: assistant(state, pictures: pictures), language: language)
                        // Online lookup and iCloud sync rewrite other
                        // sentences; this one is the device's.
                        #expect(AppTruth.adjusted(here, language: language, settings: .defaults) == here)
                        #expect(devices.claims.contains { here.contains($0.says) }, "\(language) \(topic): \(here)")

                        let elsewhere = AppFacts.selfAnswer(
                            topic, assistant: assistant(state, pictures: pictures, onAnotherDevice: true), language: language)
                        let said = AppTruth.adjusted(elsewhere, language: language, settings: state, modelOnAnotherDevice: true)
                        for claim in devices.claims {
                            #expect(!said.contains(claim.says), "\(language) \(topic) still says: \(claim.says)")
                        }
                        #expect(devices.claims.contains { said.contains($0.whenOnAnotherDevice) }, "\(language) \(topic): \(said)")
                        // The model keeps its name wherever the answer names it.
                        #expect(said.contains("Mac in Lindau") == here.contains("Qwen3.5 Vision 2B"), "\(language) \(topic)")
                    }
                }
            }
            // "Pass my greetings on to the developer."
            let greetings = DeveloperAnswers.Phrases.for(language).greetings
            let said = AppTruth.adjusted(greetings, language: language, settings: .defaults, modelOnAnotherDevice: true)
            #expect(said != greetings, "\(language)")
            #expect(!devices.claims.contains { said.contains($0.says) }, "\(language): \(said)")
        }
    }

    /// "Where does your model come from?" about a model on the Mac: this
    /// device downloaded nothing. The answer named an empty repository.
    @Test func theModelsOriginIsNotInventedForAModelOnAnotherDevice() {
        for language in Self.languages {
            let answer = AppFacts.safetyAnswer(.source, assistant: assistant(.defaults, onAnotherDevice: true), language: language)
            let expected = AppTruth.DevicePhrases.for(language).sourceElsewhere
                .replacingOccurrences(of: "{model}", with: "Qwen3.6 27B · Mac in Lindau")
            #expect(answer.hasPrefix(expected), "\(language): \(answer)")
            #expect(!answer.contains("Hugging Face"), "\(language): \(answer)")
            #expect(!answer.contains("{"))
            // A model of this device is answered as before.
            let here = AppFacts.safetyAnswer(.source, assistant: assistant(.defaults), language: language)
            #expect(here.contains("Hugging Face"), "\(language)")
        }
    }

    /// Through the one place every fixed answer passes on its way to the chat.
    @Test func thePipelineTellsTheTruthAboutAModelOnAnotherDevice() async {
        var onMac = PipelineFixtures.assistant
        onMac.onAnotherDevice = true
        onMac.settings = AppTruth.Settings(usesOtherDevices: true)
        let prompt = "Welches Modell bist du?"
        let context = AnswerContext(
            prompt: prompt, replyLanguage: .german, hasImage: false, documentId: nil,
            messages: [AnswerContext.Turn(role: .user, content: prompt, attachmentType: nil)],
            questionIsSaved: true, documentFullText: nil, plainTextDocument: nil, latestPictureText: nil,
            assistant: onMac, personaActive: false, knownNames: [], memory: nil)
        let answer = await AnswerPipeline.answer(for: context)
        #expect(answer?.kind == .appFacts)
        #expect(answer?.text.contains("auf einem anderen deiner Geräte") == true, "\(answer?.text ?? "nil")")
        #expect(answer?.text.contains("direkt auf deinem Gerät") == false)
        #expect(answer?.text.contains("ohne Internet") == false)
    }
}

#if targetEnvironment(simulator)

// MARK: - What the screens say

@MainActor
struct TruthOnScreenTests {

    static let languages = TruthInChatTests.languages
    static let states = AppTruth.Settings.allCombinations

    /// A sentence of a screen with the one condition under which its
    /// strong form (what the app says with everything off) is true.
    struct Sentence {
        let name: String
        let text: (AppTruth.Settings, AppLanguage) -> String
        let strongWhile: (AppTruth.Settings) -> Bool
    }

    static let sentences: [Sentence] = [
        Sentence(name: "tagline", text: { ScreenTruth.tagline($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "onDeviceTitle", text: { ScreenTruth.onDeviceTitle($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "onDevice", text: { ScreenTruth.onDevice($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "setup", text: { ScreenTruth.setup($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "emptyChat", text: { ScreenTruth.emptyChat($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "voiceSubtitle", text: { ScreenTruth.voiceSubtitle($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "liveCameraSubtitle", text: { ScreenTruth.liveCameraSubtitle($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "surroundingsSubtitle", text: { ScreenTruth.surroundingsSubtitle($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "settingsFooter", text: { ScreenTruth.settingsFooter($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "vocabulary", text: { ScreenTruth.vocabulary($0, in: $1) }, strongWhile: \.everythingStaysHere),
        Sentence(name: "personalization", text: { ScreenTruth.personalization($0, in: $1) }, strongWhile: \.keptOnlyHere),
        Sentence(name: "library", text: { ScreenTruth.library($0, in: $1) }, strongWhile: \.keptOnlyHere),
        Sentence(name: "projectOverview", text: { ScreenTruth.projectOverview($0, in: $1) }, strongWhile: \.keptOnlyHere),
        Sentence(name: "projectFiles", text: { ScreenTruth.projectFiles($0, limit: 12, in: $1) }, strongWhile: \.keptOnlyHere),
        Sentence(name: "attachments", text: { ScreenTruth.attachments($0, in: $1) }, strongWhile: \.keptOnlyHere),
        Sentence(name: "recorderEmpty", text: { ScreenTruth.recorderEmpty($0, in: $1) }, strongWhile: { !$0.usesOtherDevices }),
        Sentence(name: "recordingsAsk", text: { ScreenTruth.recordingsAsk($0, in: $1) }, strongWhile: { !$0.usesOtherDevices }),
    ]

    /// The catalog has the language (the tests run inside the app).
    @Test func everyLanguageIsReadFromItsOwnCatalog() {
        let english = ScreenTruth.tagline(.defaults, in: .english)
        #expect(english == "Private, on-device AI. Works offline, no subscriptions, your conversations never leave your device.")
        for language in Self.languages where language != .english {
            #expect(ScreenTruth.tagline(.defaults, in: language) != english, "\(language) is not translated, or its catalog was not read")
        }
        // Nothing passed: the app's own language, as every screen asks.
        #expect(ScreenTruth.tagline(.defaults) == L10n.text("Private, on-device AI. Works offline, no subscriptions, your conversations never leave your device."))
    }

    /// The heart of it: 17 sentences, 16 states, 14 languages.
    @Test func theStrongSentenceIsSaidExactlyWhileItIsTrue() {
        for sentence in Self.sentences {
            for language in Self.languages {
                let strong = sentence.text(.defaults, language)
                #expect(!strong.isEmpty, "\(sentence.name) \(language)")
                if language != .english {
                    #expect(strong != sentence.text(.defaults, .english), "\(sentence.name) is not translated into \(language)")
                }
                for state in Self.states {
                    let said = sentence.text(state, language)
                    let label = "\(sentence.name), \(language), \(state): \(said)"
                    if sentence.strongWhile(state) {
                        // True, so said: it is the product's point.
                        #expect(said == strong, "\(label)")
                    } else {
                        #expect(said != strong, "\(label)")
                        #expect(!said.contains(strong), "\(label)")
                    }
                    #expect(!said.contains("\u{2014}") && !said.contains("\u{2013}"), "a dash: \(label)")
                    #expect(!said.contains("%@") && !said.contains("%lld"), "an unfilled value: \(label)")
                    if language != .english, !said.isEmpty {
                        #expect(said != sentence.text(state, .english), "not translated: \(label)")
                    }
                }
            }
        }
    }

    /// In English the claims can be looked for by their words, whatever
    /// function a sentence comes from: none is left in a sentence whose
    /// own condition no longer holds.
    @Test func noAbsoluteClaimIsLeftInEnglishWhileASwitchMakesItUntrue() {
        let claims = ["never leave", "never leaves", "is ever uploaded", "Everything stays", "100%", "nothing is uploaded",
                      "on this device only", "only on this device", "stay on this device", "stays on this device",
                      "never uploaded", "never sent anywhere"]
        for state in Self.states {
            for sentence in Self.sentences where !sentence.strongWhile(state) {
                let said = sentence.text(state, .english)
                for claim in claims {
                    #expect(!said.contains(claim), "\(sentence.name) \(state) says \(claim): \(said)")
                }
            }
            // The Privacy Center's sentence keeps its first part while it
            // is true and adds to it, so it is looked at by itself.
            let connections = ScreenTruth.connections(state, in: .english)
            #expect(connections.contains("never sent anywhere") == (!state.usesOtherDevices && !state.iCloudSync), "\(state)")
            #expect(connections.contains("a model running on this device") == !state.usesOtherDevices, "\(state)")
        }
        // As the app ships, each of them is said somewhere.
        let shipped = (Self.sentences.map { $0.text(.defaults, .english) } + [ScreenTruth.connections(.defaults, in: .english)])
            .joined(separator: "\n")
        for claim in ["never leave", "is ever uploaded", "Everything stays", "100%", "nothing is uploaded", "on this device only",
                      "stay on this device", "stays on this device", "never uploaded", "never sent anywhere"] {
            #expect(shipped.contains(claim), "as shipped nothing says: \(claim)")
        }
    }

    /// Each switch that is on is named, with where to turn it off, in the
    /// places that list them.
    @Test func everySwitchThatIsOnIsNamedInEveryLanguage() {
        for language in Self.languages {
            let named = [ScreenTruth.lookupIsOn(in: language), ScreenTruth.syncIsOn(in: language),
                         ScreenTruth.usingDevicesIsOn(in: language), ScreenTruth.sharingIsOn(in: language)]
            #expect(Set(named).count == 4, "\(language)")
            #expect(ScreenTruth.usingDevicesIsOn(in: language).contains(ScreenTruth.travelsToThatDevice(in: language)))
            #expect(!ScreenTruth.sharingIsOn(in: language).contains(ScreenTruth.travelsToThatDevice(in: language)))
            for state in Self.states {
                #expect((ScreenTruth.switches(state, in: language) == nil) == state.everythingStaysHere)
                for text in [ScreenTruth.onDevice(state, in: language), ScreenTruth.setup(state, in: language),
                             ScreenTruth.settingsFooter(state, in: language)] {
                    #expect(text.contains(named[0]) == state.onlineLookup, "\(language) \(state)")
                    #expect(text.contains(named[1]) == state.iCloudSync, "\(language) \(state)")
                    #expect(text.contains(named[2]) == state.usesOtherDevices, "\(language) \(state)")
                    #expect(text.contains(named[3]) == state.sharesModels, "\(language) \(state)")
                }
                // Memory names the copy in iCloud; the notes are kept
                // here in every state, so that part never changes.
                let memory = ScreenTruth.memory(state, in: language)
                #expect(memory.hasPrefix(ScreenTruth.memory(.defaults, in: language)))
                #expect((memory != ScreenTruth.memory(.defaults, in: language)) == state.iCloudSync, "\(language) \(state)")
            }
        }
    }

    /// A model on another device: what travels there is said, and that
    /// nothing is kept there. "Memory and documents stay on this device"
    /// stood in these four places.
    @Test func whatGoesToTheOtherDeviceIsSaidWhereItsModelsAreOffered() {
        for language in Self.languages {
            let travels = ScreenTruth.travelsToThatDevice(in: language)
            let texts = [ScreenTruth.answeredOn("Mac in Lindau", in: language), ScreenTruth.modelRunsOn("Mac in Lindau", in: language),
                         ScreenTruth.pairedModels(in: language)]
            for text in texts {
                #expect(text.hasSuffix(travels), "\(language): \(text)")
                #expect(!text.contains("%@"))
            }
            #expect(texts[0].contains("Mac in Lindau") && texts[1].contains("Mac in Lindau"))
            #expect(texts[0] != texts[1])
            if language != .english {
                #expect(travels != ScreenTruth.travelsToThatDevice(in: .english), "\(language)")
                #expect(ScreenTruth.whatTravels(in: language) != ScreenTruth.whatTravels(in: .english), "\(language)")
            }
        }
        let english = ScreenTruth.travelsToThatDevice(in: .english)
        #expect(english.contains("memory notes and document passages"))
        #expect(english.contains("Nothing is stored there"))
        #expect(ScreenTruth.whatTravels(in: .english).contains("memory notes and document passages"))
        #expect(DeviceLink.Explanation.paragraphs.contains(ScreenTruth.whatTravels()))
        #expect(!([DeviceLink.Explanation.summary] + DeviceLink.Explanation.paragraphs).joined().contains("stay on this device"))
    }

    /// Recordings: which backups hold them is said as it is, and the
    /// transcript that goes to a model on another device is named.
    @Test func recordingsSayWhichBackupsHoldThem() {
        let english = ScreenTruth.recordings(.defaults, in: .english)
        #expect(english.contains("device's own backups leave them out"))
        #expect(english.contains("a backup you make under Your Data includes them"))
        #expect(!english.contains("excluded from backups"))
        for language in Self.languages {
            let base = ScreenTruth.recordings(.defaults, in: language)
            for state in Self.states {
                let said = ScreenTruth.recordings(state, in: language)
                #expect(said.hasPrefix(base))
                #expect((said != base) == state.usesOtherDevices, "\(language) \(state)")
            }
            #expect(ScreenTruth.summarizing(onAnotherDevice: true, in: language) != ScreenTruth.summarizing(onAnotherDevice: false, in: language))
        }
        #expect(!ScreenTruth.summarizing(onAnotherDevice: true, in: .english).contains("this device"))
    }

    /// The legal text has what the privacy policy has: a section for each
    /// optional way out of the device, backups and system search.
    @Test func theLegalTextHasASectionForEveryOptionalFeature() {
        let titles = LegalText.sections.map(\.title)
        for title in ["Online Lookup (Optional)", "iCloud Sync (Optional)", "Your Own Devices (Optional)", "Backups", "Siri & Search"] {
            #expect(titles.contains(ScreenTruth.say(String.LocalizationValue(title))), "no section: \(title)")
        }
        #expect(Set(titles).count == titles.count, "two sections share a title: \(titles)")
        // None of them is a consent card of the welcome screen.
        #expect(LegalText.onboardingSections.count == 5)
        let lookup = LegalText.sections.first { $0.title == L10n.text("Online Lookup (Optional)") }
        #expect(lookup?.body.contains(OnlineLookup.Explanation.byItself) == true)
        #expect(OnlineLookup.Explanation.byItself.contains("by itself"))
        #expect(OnlineLookup.Explanation.byItself.contains("forward"))
        #expect(!OnlineLookup.Explanation.offByDefault.contains("ever connects"))
    }
}

// MARK: - The Privacy Center's headline

@MainActor
struct TruthInThePrivacyCenterTests {

    private func summary(_ verdict: PrivacyVerdict, sessions: Int = 0) -> PrivacyVerdict.Summary {
        PrivacyVerdict.Summary(verdict: verdict, days: 30, since: nil, linkSessions: sessions)
    }

    private static let verdicts: [PrivacyVerdict] = [
        .nothingLeft, .onlyModels(requests: 4), .lookups(lookups: 2, models: 4), .ownDevices(sessions: 3, models: 4),
    ]

    /// "Nothing has left this device" is said from a record that cannot
    /// see iCloud sync. With sync on in those days it is not said.
    @Test func nothingHasLeftThisDeviceIsNotSaidWhileSyncWasOn() {
        for verdict in Self.verdicts {
            for language in TruthInChatTests.languages {
                let plain = PrivacyHeadline.text(for: summary(verdict), in: language)
                let synced = PrivacyHeadline.text(for: summary(verdict), synced: true, in: language)
                #expect(synced.detail != plain.detail, "\(verdict) \(language)")
                #expect(synced.detail.hasPrefix(plain.detail) || verdict == .onlyModels(requests: 4), "\(verdict) \(language)")
                if case .lookups = verdict {
                    #expect(synced.title == plain.title)
                } else {
                    #expect(synced.title != plain.title, "\(verdict) \(language): \(synced.title)")
                }
                #expect(!synced.isAlert)
            }
            let synced = PrivacyHeadline.text(for: summary(verdict), synced: true, in: .english)
            #expect(!synced.title.contains("Nothing has left this device"), "\(synced.title)")
            #expect(!synced.title.hasPrefix("Only AI model downloads"), "\(synced.title)")
            #expect(!synced.detail.contains("has left this device"), "\(synced.detail)")
            #expect(synced.detail.contains("iCloud sync was on"), "\(synced.detail)")
            #expect((synced.title + synced.detail).contains("iCloud sync"))
        }
        // As the app ships the strong sentence stands.
        let off = PrivacyHeadline.text(for: summary(.nothingLeft), in: .english)
        #expect(off.title == "Nothing has left this device in the last 30 days")
        let models = PrivacyHeadline.text(for: summary(.onlyModels(requests: 4)), in: .english)
        #expect(models.detail.contains("Nothing you typed, said, photographed or recorded has left this device."))
    }

    /// Sessions with the user's own devices are named next to a lookup
    /// too, and say that more than the bare question travelled.
    @Test func sessionsWithOwnDevicesAreNamedWhateverLeadsTheSentence() {
        let own = PrivacyHeadline.text(for: summary(.ownDevices(sessions: 3, models: 4), sessions: 3), in: .english)
        #expect(own.detail.contains("3 sessions"))
        #expect(own.detail.contains("as the app prepared them for the model"))
        #expect(own.detail.contains("4 requests fetched or checked AI models."))
        let lookups = PrivacyHeadline.text(for: summary(.lookups(lookups: 2, models: 4), sessions: 3), in: .english)
        #expect(lookups.detail.contains("3 sessions"), "\(lookups.detail)")
        let none = PrivacyHeadline.text(for: summary(.lookups(lookups: 2, models: 4)), in: .english)
        #expect(!none.detail.contains("sessions"))

        // The record itself counts them, whatever the verdict.
        let now = Date()
        let events = [
            NetworkEvent(host: "de.wikipedia.org", path: "/w/api.php", date: now.addingTimeInterval(-60), method: "GET",
                         purpose: "lookup", kind: .onlineLookup),
            NetworkEvent(host: "Mac in Lindau", path: "", date: now.addingTimeInterval(-120), method: "LINK",
                         purpose: "session", kind: .deviceLink),
        ]
        let counted = PrivacyVerdict.summary(events: events, recordStart: now.addingTimeInterval(-40 * 24 * 3_600), now: now)
        #expect(counted.verdict == .lookups(lookups: 1, models: 0))
        #expect(counted.linkSessions == 1)
    }

    /// Sync that was switched off last week still counts for the last 30
    /// days; sync that ended before them does not.
    @Test func syncCountsForTheDaysItWasOn() {
        let name = "aig-truth-sync-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let now = Date()
        #expect(!AppTruth.syncedRecently(in: defaults, days: 30, now: now))
        defaults.set(true, forKey: AppTruth.iCloudSyncKey)
        #expect(AppTruth.syncedRecently(in: defaults, days: 30, now: now))
        defaults.set(false, forKey: AppTruth.iCloudSyncKey)
        defaults.set(now.addingTimeInterval(-7 * 24 * 3_600), forKey: AppTruth.iCloudSyncEndedKey)
        #expect(AppTruth.syncedRecently(in: defaults, days: 30, now: now))
        defaults.set(now.addingTimeInterval(-31 * 24 * 3_600), forKey: AppTruth.iCloudSyncEndedKey)
        #expect(!AppTruth.syncedRecently(in: defaults, days: 30, now: now))
    }
}
#endif
