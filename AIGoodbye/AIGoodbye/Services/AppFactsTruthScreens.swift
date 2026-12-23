//
//  AppFactsTruthScreens.swift
//  AIGoodbye
//
//  What the app's screens say about going online and about where data is
//  kept, for the settings as they are (see `AppTruth`): the welcome text,
//  Setup, Settings, the Privacy Center, projects, memory, the library,
//  the recorder and the model picker. Each sentence of the app as it
//  ships ("your conversations never leave your device", "nothing you type
//  is ever uploaded", "stored on this device only") stays exactly as it
//  was while everything that could make it untrue is off. With such a
//  switch on, the claim is left out and the switch is named instead, with
//  where to turn it off.
//
//  This is the one place such a sentence comes from: a test reads every
//  catalog and every phrase table and fails on an absolute claim about
//  where data is that is written anywhere else (`PrivacyClaimGuardTests`).
//
//  A screen calls these in its body; `ScreenTruth.Watching` makes it
//  redraw when a switch changes on another screen. Every function takes
//  the language as well, so the tests can read all thirteen without
//  switching the app's own.
//

import SwiftUI

@MainActor
enum ScreenTruth {

    // MARK: - The catalog, in any language

    /// The catalog's text for `key`: in the app's language when `language`
    /// is nil (what every screen passes), in `language` otherwise.
    static func say(_ key: String.LocalizationValue, in language: AppLanguage? = nil) -> String {
        guard let language, language != .automatic,
              let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return L10n.text(key) }
        return String(localized: key, bundle: bundle)
    }

    // MARK: - The switches, named

    /// Said wherever a sentence about staying on the device had to give
    /// way to Online lookup.
    static func lookupIsOn(in language: AppLanguage? = nil) -> String {
        say("Online lookup is on: for a lookup, the search words go to wikipedia.org, and a link you send is opened at its site. You can switch it off in the Privacy Center.", in: language)
    }

    /// The same for iCloud sync.
    static func syncIsOn(in language: AppLanguage? = nil) -> String {
        say("iCloud sync is on: your chats, projects, memory, personas and library are also kept in your iCloud, end-to-end encrypted. You can switch it off under Your Data.", in: language)
    }

    /// What goes to the other device when one of its models answers. Said
    /// after a sentence that names that device. "Memory and documents
    /// stay on this device" stood in its place until the notes and
    /// passages the app picks for a question were found to travel inside
    /// the prompt; the device that answers keeps none of it
    /// (`DeviceLinkServer`, `ChatEngine.linkAnswer`).
    static func travelsToThatDevice(in language: AppLanguage? = nil) -> String {
        say("Your question travels to that device encrypted over your local network, with the memory notes and document passages the app picks for it. Nothing is stored there.", in: language)
    }

    private static func offUnderDevices(_ language: AppLanguage?) -> String {
        say("You can switch it off under Devices.", in: language)
    }

    /// The same for "Use models from my other devices" (Settings >
    /// Devices): with it on, a question leaves this device for another
    /// of the user's, which "stays on this device" would deny.
    static func usingDevicesIsOn(in language: AppLanguage? = nil) -> String {
        [say("Using models from your other devices is on: when you choose one, another device of yours answers.", in: language),
         travelsToThatDevice(in: language), offUnderDevices(language)].joined(separator: " ")
    }

    /// And for "Share this device's models": a different fact. Nothing of
    /// this device's own goes anywhere; another device's questions come
    /// here, and their answers go back.
    static func sharingIsOn(in language: AppLanguage? = nil) -> String {
        say("Sharing this device's models is on: questions from your paired devices arrive encrypted over your local network, are answered here and are not stored.", in: language)
            + " " + offUnderDevices(language)
    }

    /// The sentences for the switches that are on, in one paragraph; nil
    /// when all are off.
    static func switches(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String? {
        var parts: [String] = []
        if settings.onlineLookup { parts.append(lookupIsOn(in: language)) }
        if settings.iCloudSync { parts.append(syncIsOn(in: language)) }
        if settings.usesOtherDevices { parts.append(usingDevicesIsOn(in: language)) }
        if settings.sharesModels { parts.append(sharingIsOn(in: language)) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private static func joined(_ base: String, _ settings: AppTruth.Settings, _ language: AppLanguage?) -> String {
        [base, switches(settings, in: language)].compactMap { $0 }.joined(separator: " ")
    }

    /// The switches as a screen that also watches the link reads them:
    /// `Watching` reads what was saved, and a launch argument of the test
    /// builds turns the link on without saving it.
    static func settings(_ watched: AppTruth.Settings, link: DeviceLink) -> AppTruth.Settings {
        var settings = watched
        settings.usesOtherDevices = link.usesOtherDevices
        settings.sharesModels = link.isSharing
        return settings
    }

    // MARK: - Welcome, About and Setup

    /// Under the app's name on the welcome screen and in About.
    static func tagline(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.everythingStaysHere
            ? say("Private, on-device AI. Works offline, no subscriptions, your conversations never leave your device.", in: language)
            : say("Private, on-device AI. Works offline, no subscriptions.", in: language)
    }

    /// The title of the first section of About & Legal. "100% On Device"
    /// stayed there with iCloud sync on and with a Mac answering.
    static func onDeviceTitle(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.everythingStaysHere
            ? say("Your Conversations: 100% On Device", in: language)
            : say("The AI Runs on Your Own Devices", in: language)
    }

    /// The first promise of the welcome screen.
    static func runsHereTitle(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.usesOtherDevices
            ? say("Runs on your own devices", in: language)
            : say("Runs on this device", in: language)
    }

    /// Under that title. With a model on another of the user's devices in
    /// use, "on your device" alone would be untrue of the AI as well.
    static func onDevice(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        if settings.everythingStaysHere {
            return say("All AI runs directly on your device, and your conversations never leave it. There are no servers of ours, no accounts, no tracking, and no data collection. What you talk about stays yours.", in: language)
        }
        let base = settings.usesOtherDevices
            ? say("All AI runs on your own devices. There are no servers of ours, no accounts, no tracking, and no data collection.", in: language)
            : say("All AI runs directly on your device. There are no servers of ours, no accounts, no tracking, and no data collection.", in: language)
        return joined(base, settings, language)
    }

    /// Under the title of Setup.
    static func setup(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        if settings.everythingStaysHere {
            return say("The AI runs on this device. Nothing you type is ever uploaded.", in: language)
        }
        let base = settings.usesOtherDevices
            ? say("The AI runs on your own devices.", in: language)
            : say("The AI runs on this device.", in: language)
        return joined(base, settings, language)
    }

    /// A text that says "works fully offline", with what goes online
    /// said after it when Online lookup is on.
    static func withLookup(_ text: String, _ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.onlineLookup ? text + " " + lookupIsOn(in: language) : text
    }

    // MARK: - The chat, voice and the camera

    /// Under the greeting of a chat with no messages yet.
    static func emptyChat(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.everythingStaysHere
            ? say("Ask questions, analyze images, or discuss documents. Everything stays on your device.", in: language)
            : say("Ask questions, analyze images, or discuss documents.", in: language)
    }

    /// Under the title of Voice Conversation; nothing when a switch is on
    /// (the chat it writes may be synced, its question looked up or
    /// answered by another device).
    static func voiceSubtitle(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.everythingStaysHere ? say("100% on your device", in: language) : ""
    }

    /// Under the title of Live Camera.
    static func liveCameraSubtitle(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.everythingStaysHere
            ? say("Ask about what you see · 100% on-device", in: language)
            : say("Ask about what you see", in: language)
    }

    /// Under the title of Describe Surroundings.
    static func surroundingsSubtitle(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.everythingStaysHere
            ? say("Spoken aloud · 100% on-device", in: language)
            : say("Spoken aloud", in: language)
    }

    // MARK: - Settings, memory, the library and projects

    /// Under Personalization: memory and the library are synced, and what
    /// the app picks from them goes with a question to another device.
    static func personalization(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        if settings.keptOnlyHere {
            return say("Personas change how the AI answers. Memory and your library stay on this device.", in: language)
        }
        var parts = [say("Personas change how the AI answers.", in: language)]
        if settings.iCloudSync { parts.append(syncIsOn(in: language)) }
        if settings.usesOtherDevices { parts.append(usingDevicesIsOn(in: language)) }
        return parts.joined(separator: " ")
    }

    /// What the Knowledge Library says about itself. "Stored on this
    /// device only" is said while that is so: with iCloud sync on, the
    /// library is one of the things kept in the user's iCloud, and with a
    /// model on another device its passages go there with a question.
    static func library(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        if settings.keptOnlyHere {
            return say("Documents you add here can be used in every chat. They are stored on this device only, and the AI reads them without any internet connection.", in: language)
        }
        var parts = [settings.iCloudSync
            ? say("Documents you add here can be used in every chat, and the AI reads them without any internet connection. iCloud sync is on, so they are also kept in your iCloud, end-to-end encrypted.", in: language)
            : say("Documents you add here can be used in every chat, and the AI reads them without any internet connection.", in: language)]
        if settings.usesOtherDevices { parts.append(usingDevicesIsOn(in: language)) }
        return parts.joined(separator: " ")
    }

    /// Under "Remember Things About Me". The notes are kept here in every
    /// state; with iCloud sync on, the copy is said.
    static func memory(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        let base = say("The AI can read the notes below. They are kept on this device.", in: language)
        return settings.iCloudSync ? base + " " + alsoInICloud(language) : base
    }

    private static func alsoInICloud(_ language: AppLanguage?) -> String {
        say("iCloud sync is on, so a copy is also kept in your iCloud, end-to-end encrypted.", in: language)
    }

    /// Under a project's name, once it holds something. "All of it stays
    /// on this device" was said with the project in the user's iCloud.
    static func projectOverview(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.keptOnlyHere
            ? say("This is what the AI is given in every chat of this project. All of it stays on this device.", in: language)
            : say("This is what the AI is given in every chat of this project.", in: language)
    }

    /// Under a project's files.
    static func projectFiles(_ settings: AppTruth.Settings, limit: Int, in language: AppLanguage? = nil) -> String {
        if settings.keptOnlyHere {
            return say("PDFs, text files and scans. In every chat of this project the AI is given the passages that fit your question. Up to \(limit) files, stored on this device only.", in: language)
        }
        let base = say("PDFs, text files and scans. In every chat of this project the AI is given the passages that fit your question. Up to \(limit) files.", in: language)
        return settings.iCloudSync ? base + " " + alsoInICloud(language) : base
    }

    /// The one footer of the Settings list, under Privacy & Data. With
    /// everything off it says so in a line; with a switch on, that switch
    /// is named with where to turn it off, and "everything stays on this
    /// device" is not said.
    static func settingsFooter(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        switches(settings, in: language)
            ?? say("Everything stays on this device. iCloud sync, online lookup and the link to your other devices are off until you turn them on.", in: language)
    }

    /// Under the switch that shows chats in system search. "Nothing
    /// leaves this device" closed this sentence with iCloud sync on; what
    /// it meant is said: the search index is the device's own.
    static func spotlight(in language: AppLanguage? = nil) -> String {
        say("Find chats, projects, recordings and library documents from system search, Siri and Shortcuts. Only their titles and one line of each are given to the system, never a private chat.", in: language)
            + " " + say("The search index stays on this device.", in: language)
    }

    // MARK: - Privacy Center

    /// Under the record of connections: what the app is built to do.
    /// Names the online lookup, so the sentence stays true for someone
    /// who has switched it on; iCloud sync when that is on; a model on
    /// another device when those may be used ("a model running on this
    /// device" alone would be untrue then); and, as a sentence of its
    /// own, that this device answers for others when it shares its models.
    static func connections(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        let base: String
        switch (settings.usesOtherDevices, settings.iCloudSync) {
        case (true, true):
            base = say("Every answer is produced by a model on this device or, when you choose one, by a model on another device of yours over your local network. The app connects to the internet only to download a model you asked for, to check one you asked to add, for an online lookup if you switch it on below, and, because iCloud sync is on, to keep the encrypted copy in your iCloud up to date.", in: language)
        case (true, false):
            base = say("Every answer is produced by a model on this device or, when you choose one, by a model on another device of yours over your local network. The app connects to the internet only to download a model you asked for, to check one you asked to add, and, if you switch it on below, for an online lookup. Your chats, files and recordings are never sent to anyone else.", in: language)
        case (false, true):
            base = say("Every answer is produced by a model running on this device. The app connects to the internet only to download a model you asked for, to check one you asked to add, for an online lookup if you switch it on below, and, because iCloud sync is on, to keep the encrypted copy in your iCloud up to date.", in: language)
        case (false, false):
            base = say("Every answer is produced by a model running on this device. The app connects to the internet only to download a model you asked for, to check one you asked to add, and, if you switch it on below, for an online lookup. Your chats, files and recordings are never sent anywhere.", in: language)
        }
        return settings.sharesModels ? base + " " + sharingIsOn(in: language) : base
    }

    /// Where messages, memory and the library are kept.
    static func stored(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.iCloudSync
            ? say("Stored on this device and, end-to-end encrypted, in your iCloud (iCloud sync is on)", in: language)
            : say("Stored on this device (included in your iCloud backup, if you use one)", in: language)
    }

    /// Where attached photos and documents are kept. "Never uploaded" is
    /// said while they are neither synced nor sent, in reduced size, to a
    /// model on another device.
    static func attachments(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        if settings.iCloudSync {
            return say("Kept with the chat on this device and, end-to-end encrypted, in your iCloud (iCloud sync is on)", in: language)
        }
        return settings.usesOtherDevices
            ? say("Kept with the chat on this device", in: language)
            : say("Kept with the chat on this device, never uploaded", in: language)
    }

    // MARK: - Recordings

    /// Where recordings are and which backups hold them. The list said
    /// "excluded from backups" while Your Data backs them up: the
    /// device's own backups (iCloud or a computer) leave the folder out
    /// (`RecordingStore`), iCloud sync never carries it, and a backup made
    /// in the app holds transcripts and summaries, the audio on request.
    static func recordings(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        let base = say("Recordings are kept on this device. iCloud sync and the device's own backups leave them out; a backup you make under Your Data includes them, the audio only if you choose.", in: language)
        guard settings.usesOtherDevices else { return base }
        return base + " " + say("When a model on another device of yours summarizes a recording or answers about one, the transcript text it needs is sent to it and is not stored there.", in: language)
    }

    /// The recorder with nothing recorded yet. The summary is written by
    /// the model that is selected, which may be on another device.
    static func recorderEmpty(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.usesOtherDevices
            ? say("Record a meeting, lecture or appointment, and get a transcript, a summary and action items.", in: language)
            : say("Record a meeting, lecture or appointment. The transcript, summary and action items are all made on this device - nothing is uploaded.", in: language)
    }

    /// "Ask Your Recordings" before the first question.
    static func recordingsAsk(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.usesOtherDevices
            ? say("Ask something that was said in a recording. The answer comes from your transcripts only and shows the passages it is based on.", in: language)
            : say("Ask something that was said in a recording. The answer comes from your transcripts only, on this device, and shows the passages it is based on.", in: language)
    }

    /// While a summary is written.
    ///
    /// - Parameter onAnotherDevice: the model that writes it is on
    ///   another of the user's devices.
    static func summarizing(onAnotherDevice: Bool, in language: AppLanguage? = nil) -> String {
        onAnotherDevice ? say("Summarizing...", in: language) : say("Summarizing on this device...", in: language)
    }

    /// Under the list of names and words for the recognizer. The words
    /// also go into the prompt of a chat, and so to another device when
    /// one answers.
    static func vocabulary(_ settings: AppTruth.Settings, in language: AppLanguage? = nil) -> String {
        settings.everythingStaysHere
            ? say("Names and unusual words are where transcription goes wrong most. What you add here is given to the recognizer before each recording and never leaves this device.", in: language)
            : say("Names and unusual words are where transcription goes wrong most. What you add here is given to the recognizer before each recording.", in: language)
    }

    // MARK: - A model on another device

    /// Under the models of a paired device, in both model pickers.
    static func answeredOn(_ device: String, in language: AppLanguage? = nil) -> String {
        say("Answered on \(device).", in: language) + " " + travelsToThatDevice(in: language)
    }

    /// The long description of a model on a paired device.
    static func modelRunsOn(_ device: String, in language: AppLanguage? = nil) -> String {
        say("This model runs on \(device).", in: language) + " " + travelsToThatDevice(in: language)
    }

    /// Under "Use models from my other devices".
    static func pairedModels(in language: AppLanguage? = nil) -> String {
        say("Models on a paired device appear in the model picker under that device's name.", in: language)
            + " " + travelsToThatDevice(in: language)
    }

    /// What travels, in the words Devices and the Privacy Center share.
    static func whatTravels(in language: AppLanguage? = nil) -> String {
        say("What travels between the two devices: the question as the app prepares it for the model (its instructions with the memory notes and document passages picked for it, the chat so far, a picture if you attached one) and the answer.", in: language)
    }

    // MARK: - Redrawing

    /// The switches as a view reads them: a screen that keeps one of
    /// these redraws when a switch is changed elsewhere (iCloud sync is
    /// turned on under Your data, and the Privacy Center is one tap back).
    /// The two of the device link are read as they were saved, not from
    /// `DeviceLink`, which publishes with every connection and would
    /// redraw the chat each time.
    @propertyWrapper
    struct Watching: DynamicProperty {
        @AppStorage(OnlineLookup.enabledKey) private var onlineLookup = false
        @AppStorage(AppTruth.iCloudSyncKey) private var iCloudSync = false
        @AppStorage(AppTruth.usesOtherDevicesKey) private var usesOtherDevices = false
        @AppStorage(AppTruth.sharesModelsKey) private var sharesModels = false

        init() {}

        var wrappedValue: AppTruth.Settings {
            AppTruth.Settings(onlineLookup: onlineLookup, iCloudSync: iCloudSync,
                              usesOtherDevices: usesOtherDevices, sharesModels: sharesModels)
        }
    }
}
