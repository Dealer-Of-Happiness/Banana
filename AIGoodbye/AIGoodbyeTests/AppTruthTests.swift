//
//  AppTruthTests.swift
//  AIGoodbyeTests
//
//  What the app says about going online and about where chats are kept is
//  true for the settings as they are (`AppTruth`): every language, Online
//  lookup off and on, iCloud sync off and on. Off, the answers say so and
//  where it would be turned on; on, they name the switch, and none of the
//  sentences written for an app that never goes online is left.
//

import Testing
import Foundation
@testable import AIGoodbye

struct AppTruthTests {

    static let languages = AppLanguage.allCases.filter { $0 != .automatic }

    /// Online lookup and iCloud sync, off and on. What the link to the
    /// user's other devices adds is in `TruthEverySwitchTests`.
    static let states: [AppTruth.Settings] = [
        .init(), .init(onlineLookup: true), .init(iCloudSync: true), .init(onlineLookup: true, iCloudSync: true),
    ]

    /// What the two switches are called on the screens that have them.
    static let lookupNames: [AppLanguage: String] = [
        .english: "Online lookup", .german: "Online-Suche", .french: "Recherche en ligne", .spanish: "Búsqueda en línea",
        .italian: "Ricerca online", .portuguese: "Busca online", .russian: "Поиск в интернете", .ukrainian: "Пошук в інтернеті",
        .greek: "Διαδικτυακή αναζήτηση", .japanese: "オンライン検索", .korean: "온라인 검색", .mandarin: "在线查询", .cantonese: "網上查詢",
        .traditionalChinese: "線上查詢",
    ]
    static let syncNames: [AppLanguage: String] = [
        .english: "iCloud sync", .german: "iCloud-Sync", .french: "Synchronisation iCloud", .spanish: "Sincronización con iCloud",
        .italian: "Sincronizzazione iCloud", .portuguese: "Sincronização com o iCloud", .russian: "Синхронизация iCloud",
        .ukrainian: "Синхронізацію iCloud", .greek: "Συγχρονισμός iCloud", .japanese: "iCloud同期", .korean: "iCloud 동기화",
        .mandarin: "iCloud 同步", .cantonese: "iCloud 同步", .traditionalChinese: "iCloud 同步",
    ]

    private func assistant(_ settings: AppTruth.Settings, pictures: Bool = true) -> AppFacts.Assistant {
        AppFacts.Assistant(appVersion: "4.0", modelName: "Qwen3.5 Vision 2B", modelMaker: "Alibaba", seesPictures: pictures,
                           settings: settings)
    }

    // MARK: - The table

    @Test func everyLanguageHasItsSentences() {
        #expect(Self.languages.count == 14)
        for language in Self.languages {
            // Every language is looked at, also after one is missing.
            guard let phrases = AppTruth.Phrases.all[language] else {
                Issue.record("no sentences for \(language)")
                continue
            }
            let all = [phrases.lookupOff, phrases.lookupOn, phrases.storedLocal, phrases.storedSynced, phrases.onlyForModels,
                       phrases.goesOnlineFor, phrases.reasonModels, phrases.reasonLookup, phrases.reasonSync]
                + phrases.offlineClaims.flatMap { [$0.says, $0.whenLookupIsOn] }
            for text in all {
                #expect(!text.trimmingCharacters(in: .whitespaces).isEmpty, "\(language)")
                #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "a dash in \(language): \(text)")
            }
            #expect(phrases.goesOnlineFor.contains("{reasons}"))
            #expect(phrases.offlineClaims.count == 3)
            // Each switch is named where it is said to be on, and Online
            // lookup also where it is said to be off.
            let lookup = Self.lookupNames[language] ?? ""
            let sync = Self.syncNames[language] ?? ""
            #expect(phrases.lookupOff.contains(lookup), "\(language): \(phrases.lookupOff)")
            #expect(phrases.lookupOn.contains(lookup), "\(language): \(phrases.lookupOn)")
            #expect(phrases.reasonLookup.contains(lookup), "\(language): \(phrases.reasonLookup)")
            #expect(phrases.storedSynced.contains(sync), "\(language): \(phrases.storedSynced)")
            #expect(phrases.reasonSync.contains(sync), "\(language): \(phrases.reasonSync)")
            #expect(phrases.lookupOn.contains("Wiki") || phrases.lookupOn.contains("Вики") || phrases.lookupOn.contains("Вікі")
                || phrases.lookupOn.contains("Βικι") || phrases.lookupOn.contains("위키") || phrases.lookupOn.contains("维基")
                || phrases.lookupOn.contains("維基"), "\(language) does not say where a lookup goes")
        }
    }

    @Test func theSyncKeyIsTheSyncEnginesOwn() {
        #expect(AppTruth.iCloudSyncKey == SyncCoordinator.enabledKey)
    }

    @MainActor @Test func theDeviceKeysAreTheDeviceLinksOwn() {
        #expect(AppTruth.usesOtherDevicesKey == DeviceLink.askingKey)
        #expect(AppTruth.sharesModelsKey == DeviceLink.sharingKey)
    }

    @Test func theSettingsAreReadFromTheTwoSwitchesAndAreOffUnlessTurnedOn() {
        let name = "aig-truth-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        #expect(AppTruth.Settings.current(in: defaults) == .defaults)
        #expect(AppTruth.Settings.defaults == AppTruth.Settings(onlineLookup: false, iCloudSync: false))
        OnlineLookup.setEnabled(true, in: defaults)
        #expect(AppTruth.Settings.current(in: defaults) == AppTruth.Settings(onlineLookup: true))
        defaults.set(true, forKey: SyncCoordinator.enabledKey)
        #expect(AppTruth.Settings.current(in: defaults) == AppTruth.Settings(onlineLookup: true, iCloudSync: true))
        defaults.set(true, forKey: AppTruth.usesOtherDevicesKey)
        #expect(AppTruth.Settings.current(in: defaults).usesOtherDevices)
        #expect(!AppTruth.Settings.current(in: defaults).sharesModels)
        defaults.set(true, forKey: AppTruth.sharesModelsKey)
        #expect(AppTruth.Settings.current(in: defaults)
            == AppTruth.Settings(onlineLookup: true, iCloudSync: true, usesOtherDevices: true, sharesModels: true))
    }

    // MARK: - The assistant about itself

    @Test func whoAreYouAndWhatCanYouDoAreTrueInEveryLanguageAndEveryState() {
        for language in Self.languages {
            let phrases = AppTruth.Phrases.for(language)
            for state in Self.states {
                for pictures in [true, false] {
                    let about = AppFacts.selfAnswer(.about, assistant: assistant(state, pictures: pictures), language: language)
                    let abilities = AppFacts.selfAnswer(.abilities, assistant: assistant(state, pictures: pictures), language: language)
                    let label = "\(language) \(state)"
                    for answer in [about, abilities] {
                        #expect(!answer.contains("{") && !answer.contains("}"), "a placeholder is left, \(label): \(answer)")
                        #expect(answer.contains(state.onlineLookup ? phrases.lookupOn : phrases.lookupOff), "\(label): \(answer)")
                        #expect(!answer.contains(state.onlineLookup ? phrases.lookupOff : phrases.lookupOn), "\(label)")
                    }
                    #expect(about.contains(state.iCloudSync ? phrases.storedSynced : phrases.storedLocal), "\(label): \(about)")
                    #expect(!about.contains(state.iCloudSync ? phrases.storedLocal : phrases.storedSynced), "\(label)")
                    #expect(about.contains("Qwen3.5 Vision 2B"))
                }
            }
        }
    }

    @Test func theSentencesOfAnAppThatNeverGoesOnlineAreGoneFromTheAnswersAboutItself() {
        // What the answers said until 4.0, in the words of each language.
        let never: [AppLanguage: [String]] = [
            .english: ["without the internet", "stays on the device", "I can't look anything up online and"],
            .german: ["ohne Internet", "bleibt auf dem Gerät", "Ich kann im Internet nichts nachsehen und"],
            .french: ["sans Internet", "reste sur l'appareil"],
            .spanish: ["sin internet", "se queda en el dispositivo"],
            .italian: ["senza internet", "resta sul dispositivo"],
            .portuguese: ["sem internet", "fica no dispositivo"],
            .russian: ["без интернета", "остаётся на устройстве"],
            .ukrainian: ["без інтернету", "залишається на пристрої"],
            .greek: ["χωρίς διαδίκτυο", "μένει στη συσκευή"],
            .japanese: ["インターネットを使わず", "デバイスの外に出ません", "インターネットなしで"],
            .korean: ["인터넷 없이", "기기 밖으로 나가지 않습니다"],
            .mandarin: ["不需要联网", "会留在设备上"],
            .cantonese: ["唔使上網", "會留喺部機度"],
            .traditionalChinese: ["不需要上網", "會留在裝置上"],
        ]
        for language in Self.languages {
            for state in Self.states {
                for topic in [AppFacts.SelfTopic.about, .abilities] {
                    let answer = AppFacts.selfAnswer(topic, assistant: assistant(state), language: language)
                    for sentence in never[language] ?? [] {
                        #expect(!answer.contains(sentence), "\(language) \(state) still says \(sentence): \(answer)")
                    }
                }
            }
        }
    }

    // MARK: - The other fixed answers

    @Test func noInternetAccessIsSaidOnlyWhileItIsTrue() {
        for language in Self.languages {
            let phrases = AppTruth.Phrases.for(language)
            let turn = TurnContext.Phrases.for(language)
            let texts = [turn.noSourcesAnswer("Jonas von Halden"), turn.unknownProject("Bregenz"), turn.aboutUserAnswer]
            // The table holds each answer's own sentence: when an answer is
            // reworded, this says that the table must follow.
            for (text, claim) in zip(texts, phrases.offlineClaims) {
                #expect(text.contains(claim.says), "\(language): the sentence is not in the answer: \(claim.says)")
            }
            for text in texts {
                // As the app ships: not a word changed.
                #expect(AppTruth.adjusted(text, language: language, settings: .defaults) == text)
                // iCloud sync has nothing to do with these.
                #expect(AppTruth.adjusted(text, language: language, settings: .init(iCloudSync: true)) == text)
                for state in Self.states where state.onlineLookup {
                    let adjusted = AppTruth.adjusted(text, language: language, settings: state)
                    #expect(adjusted != text, "\(language) \(state): \(text)")
                    for claim in phrases.offlineClaims {
                        #expect(!adjusted.contains(claim.says), "\(language) still says: \(claim.says)")
                    }
                    #expect(phrases.offlineClaims.contains { adjusted.contains($0.whenLookupIsOn) })
                    #expect(adjusted.contains("Jonas von Halden") || adjusted.contains("Bregenz") || text == turn.aboutUserAnswer)
                }
            }
        }
    }

    @Test func whatTheAppGoesOnlineForIsListedAsItIs() {
        let pinned = AppFacts.Assistant(appVersion: "4.0", modelName: "Qwen3.5 Vision 0.8B", modelMaker: "Alibaba", seesPictures: true,
                                        huggingFaceId: "mlx-community/Qwen3.5-0.8B-8bit")
        for language in Self.languages {
            let phrases = AppTruth.Phrases.for(language)
            let access = AppFacts.SafetyPhrases.for(language).access
            #expect(access.contains(phrases.onlyForModels), "\(language): the clause is not in the answer: \(phrases.onlyForModels)")
            #expect(AppTruth.adjusted(access, language: language, settings: .defaults) == access)
            for state in Self.states where state != .defaults {
                let adjusted = AppTruth.adjusted(access, language: language, settings: state)
                #expect(!adjusted.contains(phrases.onlyForModels), "\(language) \(state)")
                #expect(adjusted.contains(phrases.reasonModels), "\(language) \(state)")
                #expect(adjusted.contains(phrases.reasonLookup) == state.onlineLookup, "\(language) \(state)")
                #expect(adjusted.contains(phrases.reasonSync) == state.iCloudSync, "\(language) \(state)")
                #expect(!adjusted.contains("{reasons}"))
            }
            // And through the app's own answer to "can the model send my data?".
            var online = pinned
            online.settings = AppTruth.Settings(onlineLookup: true, iCloudSync: true)
            let answer = AppFacts.safetyAnswer(.access, assistant: online, language: language, question: "")
            let truthful = AppTruth.adjusted(answer, language: language, settings: online.settings)
            #expect(truthful.contains(phrases.reasonLookup) && truthful.contains(phrases.reasonSync), "\(language): \(truthful)")
        }
    }

    // MARK: - Through the pipeline

    @Test func theAppsOwnAnswersPassTheTruthOnTheirWayToTheChat() async {
        func context(_ prompt: String, _ settings: AppTruth.Settings, language: AppLanguage) -> AnswerContext {
            var assistant = PipelineFixtures.assistant
            assistant.settings = settings
            return AnswerContext(
                prompt: prompt, replyLanguage: language, hasImage: false, documentId: nil,
                messages: [AnswerContext.Turn(role: .user, content: prompt, attachmentType: nil)],
                questionIsSaved: true, documentFullText: nil, plainTextDocument: nil, latestPictureText: nil,
                assistant: assistant, personaActive: false, knownNames: [], memory: nil)
        }
        let on = AppTruth.Settings(onlineLookup: true, iCloudSync: true)
        let german = AppTruth.Phrases.for(.german)

        let off = await AnswerPipeline.answer(for: context("Was kannst du?", .defaults, language: .german))
        #expect(off?.kind == .appFacts)
        #expect(off?.text.contains(german.lookupOff) == true)
        #expect(off?.text.contains("ausgeschaltet") == true)

        let abilities = await AnswerPipeline.answer(for: context("Was kannst du?", on, language: .german))
        #expect(abilities?.text.contains(german.lookupOn) == true)
        #expect(abilities?.text.contains("Ich kann nichts im Internet nachsehen") == false)

        let about = await AnswerPipeline.answer(for: context("Wer bist du?", on, language: .german))
        #expect(about?.text.contains(german.storedSynced) == true)
        #expect(about?.text.contains("iCloud-Sync") == true)

        // "Can the model send my data to the internet?"
        let access = await AnswerPipeline.answer(for: context("Kann das Sprachmodell meine Daten ins Internet senden?", on, language: .german))
        #expect(access?.text.contains(german.reasonLookup) == true, "\(access?.text ?? "nil")")
        #expect(access?.text.contains("und nur, um Modelle herunterzuladen") == false)

        // The people guard's fixed answer goes the same way.
        var state = PeopleState()
        state.unknownNames = ["Jonas von Halden"]
        let fixed = AnswerPipeline.truthful(TurnContext.Phrases.for(.english).noSourcesAnswer("Jonas von Halden"),
                                            context("Who is Jonas von Halden?", on, language: .english))
        #expect(!fixed.contains("I have no internet access"))
        #expect(fixed.contains("I have not looked this up online"))
    }

    // MARK: - What the model is told

    @Test func theSystemPromptSaysThatTheAppMayLookThingsUpOnlyWhenItMay() {
        for prompt in [AssistantPrompt.compact, AssistantPrompt.standard] {
            #expect(prompt.contains(AssistantPrompt.offlineSentence))
            #expect(AssistantPrompt.opening(prompt, onlineLookup: false) == prompt)
            let online = AssistantPrompt.opening(prompt, onlineLookup: true)
            #expect(online.contains(AssistantPrompt.onlineSentence))
            #expect(!online.contains("You cannot look anything up. "))
        }
        var input = PromptBuilder.Input(question: "Hi", appLanguage: .english, tier: .standard, windowTokens: 8192)
        let offline = PromptBuilder.build(input)
        input.onlineLookup = true
        let online = PromptBuilder.build(input)
        #expect(offline.system.hasPrefix(AssistantPrompt.standard))
        #expect(online.system.contains(AssistantPrompt.onlineSentence))
        // A session started with the one is not continued with the other.
        #expect(offline.signature != online.signature)
    }
}

#if targetEnvironment(simulator)
/// The screens' sentences (`ScreenTruth`), in the language the tests run in.
@MainActor
struct ScreenTruthTests {

    @Test func asTheAppShipsEveryScreenSaysWhatItAlwaysSaid() {
        let off = AppTruth.Settings.defaults
        #expect(ScreenTruth.switches(off) == nil)
        #expect(ScreenTruth.tagline(off) == L10n.text("Private, on-device AI. Works offline, no subscriptions, your conversations never leave your device."))
        #expect(ScreenTruth.setup(off) == L10n.text("The AI runs on this device. Nothing you type is ever uploaded."))
        #expect(ScreenTruth.attachments(off) == L10n.text("Kept with the chat on this device, never uploaded"))
        #expect(ScreenTruth.personalization(off) == L10n.text("Personas change how the AI answers. Memory and your library stay on this device."))
    }

    @Test func withASwitchOnTheClaimIsGoneAndTheSwitchIsNamed() {
        let never = ["never leave", "ever uploaded", "never uploaded", "never sent anywhere", "stay on this device", "Everything stays"]
        for state in AppTruthTests.states where state != .defaults {
            let texts = [ScreenTruth.tagline(state), ScreenTruth.onDevice(state), ScreenTruth.setup(state), ScreenTruth.emptyChat(state)]
                + (state.iCloudSync ? [ScreenTruth.personalization(state), ScreenTruth.connections(state),
                                       ScreenTruth.stored(state), ScreenTruth.attachments(state)] : [])
            for text in texts {
                for claim in never {
                    #expect(!text.contains(claim), "\(state): \(text)")
                }
            }
            let named = ScreenTruth.onDevice(state) + ScreenTruth.setup(state)
            #expect(named.contains(ScreenTruth.lookupIsOn()) == state.onlineLookup)
            #expect(named.contains(ScreenTruth.syncIsOn()) == state.iCloudSync)
        }
        // A lookup has nothing to do with memory or with where chats are kept.
        let lookupOnly = AppTruth.Settings(onlineLookup: true)
        #expect(ScreenTruth.personalization(lookupOnly) == ScreenTruth.personalization(.defaults))
        #expect(ScreenTruth.stored(lookupOnly) == ScreenTruth.stored(.defaults))
        #expect(ScreenTruth.connections(lookupOnly) == ScreenTruth.connections(.defaults))
    }
}
#endif
