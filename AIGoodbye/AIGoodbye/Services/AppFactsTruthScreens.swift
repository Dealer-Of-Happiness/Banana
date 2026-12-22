//
//  AppFactsTruthScreens.swift
//  AIGoodbye
//
//  What the app's screens say about going online and about where data is
//  kept, for the settings as they are (see `AppTruth`): the welcome text,
//  Setup, Settings and the Privacy Center. Each sentence of the app as it
//  ships ("your conversations never leave your device", "nothing you type
//  is ever uploaded", "never uploaded") stays exactly as it was while
//  Online lookup and iCloud sync are off. With one of them on, the claim
//  it makes false is left out and the switch is named instead, with where
//  to turn it off.
//
//  A screen calls these in its body; `ScreenTruth.Watching` makes it
//  redraw when a switch changes on another screen.
//

import SwiftUI

@MainActor
enum ScreenTruth {

    // MARK: - The switches, named

    /// Said wherever a sentence about staying on the device had to give
    /// way to Online lookup.
    static var lookupIsOn: String {
        L10n.text("Online lookup is on: for a lookup, the search words go to wikipedia.org, and a link you send is opened at its site. You can switch it off in the Privacy Center.")
    }

    /// The same for iCloud sync.
    static var syncIsOn: String {
        L10n.text("iCloud sync is on: your chats, projects, memory, personas and library are also kept in your iCloud, end-to-end encrypted. You can switch it off under Your Data.")
    }

    /// The same for the link between the user's own devices (Settings >
    /// Devices): with it on, a question leaves this device for another of
    /// the user's, which "stays on this device" would deny.
    static var devicesAreOn: String {
        L10n.text("The link between your devices is on: a question as the app prepares it for the model, and its answer, travel encrypted between your paired devices on your local network, never over the internet. You can switch it off under Devices.")
    }

    /// The sentences for the switches that are on, in one paragraph; nil
    /// when both are off.
    static func switches(_ settings: AppTruth.Settings) -> String? {
        var parts: [String] = []
        if settings.onlineLookup { parts.append(lookupIsOn) }
        if settings.iCloudSync { parts.append(syncIsOn) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private static func joined(_ base: String, _ settings: AppTruth.Settings) -> String {
        [base, switches(settings)].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: - Welcome, About and Setup

    /// Under the app's name on the welcome screen and in About.
    static func tagline(_ settings: AppTruth.Settings) -> String {
        settings == .defaults
            ? L10n.text("Private, on-device AI. Works offline, no subscriptions, your conversations never leave your device.")
            : L10n.text("Private, on-device AI. Works offline, no subscriptions.")
    }

    /// "Your Conversations: 100% On Device".
    static func onDevice(_ settings: AppTruth.Settings) -> String {
        settings == .defaults
            ? L10n.text("All AI runs directly on your device, and your conversations never leave it. There are no servers of ours, no accounts, no tracking, and no data collection. What you talk about stays yours.")
            : joined(L10n.text("All AI runs directly on your device. There are no servers of ours, no accounts, no tracking, and no data collection."), settings)
    }

    /// Under the title of Setup.
    static func setup(_ settings: AppTruth.Settings) -> String {
        settings == .defaults
            ? L10n.text("The AI runs on this device. Nothing you type is ever uploaded.")
            : joined(L10n.text("The AI runs on this device."), settings)
    }

    /// A text that says "works fully offline", with what goes online
    /// said after it when Online lookup is on.
    static func withLookup(_ text: String, _ settings: AppTruth.Settings) -> String {
        settings.onlineLookup ? text + " " + lookupIsOn : text
    }

    // MARK: - The empty chat

    /// Under the greeting of a chat with no messages yet.
    static func emptyChat(_ settings: AppTruth.Settings) -> String {
        settings == .defaults
            ? L10n.text("Ask questions, analyze images, or discuss documents. Everything stays on your device.")
            : L10n.text("Ask questions, analyze images, or discuss documents.")
    }

    // MARK: - Settings

    /// Under Personalization: memory and the library are synced, a lookup
    /// has nothing to do with them.
    static func personalization(_ settings: AppTruth.Settings) -> String {
        settings.iCloudSync
            ? L10n.text("Personas change how the AI answers.") + " " + syncIsOn
            : L10n.text("Personas change how the AI answers. Memory and your library stay on this device.")
    }

    /// What the Knowledge Library says about itself. "Stored on this
    /// device only" is said while that is so: with iCloud sync on, the
    /// library is one of the things kept in the user's iCloud.
    static func library(_ settings: AppTruth.Settings) -> String {
        settings.iCloudSync
            ? L10n.text("Documents you add here can be used in every chat, and the AI reads them without any internet connection. iCloud sync is on, so they are also kept in your iCloud, end-to-end encrypted.")
            : L10n.text("Documents you add here can be used in every chat. They are stored on this device only, and the AI reads them without any internet connection.")
    }

    /// The one footer of the Settings list, under Privacy & Data. With
    /// everything off it says so in a line; with a switch on, that switch
    /// is named with where to turn it off, and "everything stays on this
    /// device" is not said.
    static func settingsFooter(_ settings: AppTruth.Settings, deviceLink: Bool) -> String {
        var parts: [String] = []
        if settings.onlineLookup { parts.append(lookupIsOn) }
        if settings.iCloudSync { parts.append(syncIsOn) }
        if deviceLink { parts.append(devicesAreOn) }
        guard !parts.isEmpty else {
            return L10n.text("Everything stays on this device. iCloud sync, online lookup and the link to your other devices are off until you turn them on.")
        }
        return parts.joined(separator: " ")
    }

    // MARK: - Privacy Center

    /// Under the record of connections: what the app is built to do.
    ///
    /// - Parameter deviceLink: the link between the user's own devices is
    ///   on, in either direction. Then "a model running on this device"
    ///   and "never sent anywhere" are both untrue as they stand: a model
    ///   on another of the user's devices may answer, and the question
    ///   goes there. With iCloud sync on as well, the sentence still has
    ///   to name the sync (it used to drop it when the link was on).
    static func connections(_ settings: AppTruth.Settings, deviceLink: Bool) -> String {
        guard deviceLink else { return connections(settings) }
        return settings.iCloudSync
            ? L10n.text("Every answer is produced by a model on this device or, when you choose one, by a model on another device of yours over your local network. The app connects to the internet only to download a model you asked for, to check one you asked to add, for an online lookup if you switch it on below, and, because iCloud sync is on, to keep the encrypted copy in your iCloud up to date.")
            : L10n.text("Every answer is produced by a model on this device or, when you choose one, by a model on another device of yours over your local network. The app connects to the internet only to download a model you asked for, to check one you asked to add, and, if you switch it on below, for an online lookup. Your chats, files and recordings are never sent to anyone else.")
    }

    /// The same while the link between the user's devices is off.
    static func connections(_ settings: AppTruth.Settings) -> String {
        settings.iCloudSync
            ? L10n.text("Every answer is produced by a model running on this device. The app connects to the internet only to download a model you asked for, to check one you asked to add, for an online lookup if you switch it on below, and, because iCloud sync is on, to keep the encrypted copy in your iCloud up to date.")
            : L10n.text("Every answer is produced by a model running on this device. The app connects to the internet only to download a model you asked for, to check one you asked to add, and, if you switch it on below, for an online lookup. Your chats, files and recordings are never sent anywhere.")
    }

    /// Where messages, memory and the library are kept.
    static func stored(_ settings: AppTruth.Settings) -> String {
        settings.iCloudSync
            ? L10n.text("Stored on this device and, end-to-end encrypted, in your iCloud (iCloud sync is on)")
            : L10n.text("Stored on this device (included in your iCloud backup, if you use one)")
    }

    /// Where attached photos and documents are kept.
    static func attachments(_ settings: AppTruth.Settings) -> String {
        settings.iCloudSync
            ? L10n.text("Kept with the chat on this device and, end-to-end encrypted, in your iCloud (iCloud sync is on)")
            : L10n.text("Kept with the chat on this device, never uploaded")
    }

    // MARK: - Redrawing

    /// The two switches as a view reads them: a screen that keeps one of
    /// these redraws when a switch is changed elsewhere (iCloud sync is
    /// turned on under Your data, and the Privacy Center is one tap back).
    @propertyWrapper
    struct Watching: DynamicProperty {
        @AppStorage(OnlineLookup.enabledKey) private var onlineLookup = false
        @AppStorage(AppTruth.iCloudSyncKey) private var iCloudSync = false

        init() {}

        var wrappedValue: AppTruth.Settings {
            AppTruth.Settings(onlineLookup: onlineLookup, iCloudSync: iCloudSync)
        }
    }
}
