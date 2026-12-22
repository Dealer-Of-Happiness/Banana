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
        L10n.text("iCloud sync is on: your chats, projects, memory, personas and library are also kept in your iCloud, end-to-end encrypted. You can switch it off under Your data.")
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

    // MARK: - Privacy Center

    /// Under the record of connections: what the app is built to do.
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
