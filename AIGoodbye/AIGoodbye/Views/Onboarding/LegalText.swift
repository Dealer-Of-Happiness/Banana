//
//  LegalText.swift
//  AIGoodbye
//
//  Single source of truth for the legal/about copy shared by onboarding
//  and Settings, so the two screens never drift apart. Resolved through
//  L10n so it follows the in-app language immediately.
//

import Foundation

enum LegalText {

    static let appName = "AiGoodbye"

    /// Deliberately precise: the app does need the internet once, to fetch a
    /// model. Claiming otherwise on the first screen is what an App Review
    /// reviewer reads before deciding whether to believe the rest.
    static var tagline: String {
        // "Your conversations never leave your device" is said while that
        // is so: with Online lookup, iCloud sync or the link to the
        // user's other devices on, it is left out.
        ScreenTruth.tagline(.current())
    }

    /// What the welcome screen says before asking for agreement: the
    /// three things a new user has to know, a headline and one sentence
    /// each. The first and the last of those sentences are taken from the full
    /// texts below, so the short version cannot drift from the long one
    /// and every language has it already.
    static var promises: [(title: String, body: String, icon: String)] {
        [
            (
                // "On your own devices" when a model on another of
                // them may answer.
                title: ScreenTruth.runsHereTitle(.current()),
                // "...and your conversations never leave it" while that is
                // so; with a switch on that sends something, it is left out.
                body: sentences(of: ScreenTruth.onDevice(.current()))[0],
                icon: "lock.shield.fill"
            ),
            (
                title: L10n.text("Works offline after one download"),
                // Precise about the one time the internet is needed (see
                // `tagline`), without the names of the servers: those are
                // in the full text.
                body: L10n.text("The AI model is downloaded once. After that, no internet is needed."),
                icon: "arrow.down.circle.fill"
            ),
            (
                title: L10n.text("Answers can be wrong: check what matters"),
                // The headline says how the full text begins; the line
                // under it is how it ends, in every language (some
                // translations make three sentences of the two).
                body: sentences(of: limitations).last ?? limitations,
                icon: "exclamationmark.triangle.fill"
            )
        ]
    }

    /// A text as its sentences. Split at runtime, so every language gets
    /// its short line from the translation it already has. The system
    /// sentence breaker knows "。" and "!" as well as ".".
    static func sentences(of text: String) -> [String] {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .bySentences) { sentence, _, _, _ in
            let trimmed = (sentence ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { sentences.append(trimmed) }
        }
        return sentences.isEmpty ? [text] : sentences
    }

    private static var limitations: String {
        L10n.text("AI answers can be inaccurate or incomplete, so always verify important information. AiGoodbye is not a substitute for professional medical, legal, or financial advice.")
    }

    /// Every section, as About & Legal shows them. Order matters: privacy
    /// first, contact last.
    static var sections: [(title: String, body: String, icon: String)] {
        var all = onboardingSections
        // After the downloads, the other ways anything can leave the
        // device, each off until the user turns it on (the lookup, iCloud
        // sync, the link to the user's own devices), then backups and
        // system search. In the full text, not among the consent cards,
        // because nobody agrees to them by starting the app: each switch
        // explains itself where it is offered. Until 4.0's review the
        // full text had the lookup alone, while the privacy policy on the
        // website had all of them.
        all.insert(contentsOf: [onlineLookup, iCloudSync, ownDevices, backups, systemSearch], at: 2)
        return all + [contact]
    }

    /// The opt-in online lookup, in `OnlineLookup`'s own words, so the
    /// legal text and the switch in the Privacy Center cannot drift apart.
    private static var onlineLookup: (title: String, body: String, icon: String) {
        let explanation = OnlineLookup.Explanation.self
        return (
            title: L10n.text("Online Lookup (Optional)"),
            body: [explanation.offByDefault, explanation.summary, explanation.byItself, explanation.whatIsSent,
                   explanation.whoReceivesIt, explanation.direct, explanation.audit].joined(separator: " "),
            icon: "globe"
        )
    }

    /// iCloud sync, in the words of the switch under Your Data.
    private static var iCloudSync: (title: String, body: String, icon: String) {
        (
            title: L10n.text("iCloud Sync (Optional)"),
            body: [L10n.text("Off until you turn it on."),
                   L10n.text("Your chats, projects, memory, personas and library are encrypted on this device, with a key kept in your iCloud Keychain, and only then stored in your iCloud Drive. Apple cannot read them, and neither can we. Private chats, recordings and settings are not synced.")]
                .joined(separator: " "),
            icon: "icloud"
        )
    }

    /// The link between the user's own devices, in the words of Devices.
    private static var ownDevices: (title: String, body: String, icon: String) {
        let explanation = DeviceLink.Explanation.self
        return (
            title: L10n.text("Your Own Devices (Optional)"),
            body: ([explanation.offByDefault, explanation.summary] + explanation.paragraphs.dropLast()).joined(separator: " "),
            icon: "laptopcomputer.and.iphone"
        )
    }

    /// The backup made in the app, in the words of Your Data, and what
    /// the device's own backup holds.
    private static var backups: (title: String, body: String, icon: String) {
        (
            title: L10n.text("Backups"),
            body: [L10n.text("A backup is one file with everything you created: chats with their pictures and documents, projects, memory, personas, your library, recordings and settings. It is encrypted with a passphrase only you know. AI models are not included; they can be downloaded again."),
                   L10n.text("Keep the file and the passphrase in a safe place. Without the passphrase nobody can open the backup, not even you."),
                   L10n.text("What the app stores can also be part of the backups your device makes, to iCloud or to a computer. Recordings are left out of those.")]
                .joined(separator: " "),
            icon: "externaldrive"
        )
    }

    /// Spotlight, Siri and Shortcuts, in the words of the switch.
    private static var systemSearch: (title: String, body: String, icon: String) {
        (
            title: L10n.text("Siri & Search"),
            body: ScreenTruth.spotlight(),
            icon: "magnifyingglass"
        )
    }

    /// The full text's sections without the two that are added in
    /// `sections` (the optional lookup, and Contact). They were the cards
    /// of the welcome screen once; it now shows `promises` and leaves
    /// these to About & Legal, one tap away.
    static var onboardingSections: [(title: String, body: String, icon: String)] {
        [
            (
                // "100% On Device" while that is so; the title stayed
                // when iCloud sync or the lookup was switched on.
                title: ScreenTruth.onDeviceTitle(.current()),
                // "No servers of ours": the model files come from Hugging
                // Face's, and the optional lookup asks Wikipedia's. What
                // the sentence promises is that the app has none itself.
                // With a switch on that sends something, the switch is
                // named here in place of "never leave it".
                body: ScreenTruth.onDevice(.current()),
                icon: "lock.shield.fill"
            ),
            (
                title: L10n.text("Model Downloads"),
                // No sizes here: "about 1 to 6 GB" stayed in this text
                // while the catalog grew past it on iPads and far past it
                // on a Mac. Every model's row and the question before a
                // download show that model's real size. "After the
                // download, everything works fully offline" is followed
                // by what does not, when Online lookup is on.
                body: ScreenTruth.withLookup(
                    L10n.text("AI models are downloaded once from Hugging Face (or, where it can't be reached, the identical files from ModelScope). They are large files, and each model shows its size before you download it, so Wi-Fi or another fast connection is recommended. After the download, everything works fully offline. You can delete models anytime in Settings. If you add your own model by name, the app first fetches that public repository's file list (a few kilobytes) to check the size and whether your device can run it. Only the model name is sent; never your content."),
                    .current()),
                icon: "arrow.down.circle.fill"
            ),
            (
                title: L10n.text("Apple Intelligence"),
                // Not "like everything else in the app": with the online
                // lookup switched on, not everything is.
                body: L10n.text("On supported devices, the app can also use Apple's built-in on-device model. It starts instantly with no download at all, and it runs fully offline too."),
                icon: "sparkles"
            ),
            (
                title: L10n.text("AI Limitations"),
                body: limitations,
                icon: "exclamationmark.triangle.fill"
            ),
            (
                // The app is free again (it was a paid app for a few
                // builds from 3.6.10); these are the strings from before.
                title: L10n.text("Free to Use"),
                body: L10n.text("AiGoodbye is free. There are no subscriptions, no in-app purchases and no ads."),
                icon: "checkmark.seal.fill"
            )
        ]
    }

    private static var contact: (title: String, body: String, icon: String) {
        (
            title: L10n.text("Contact"),
            body: L10n.text("Questions or ideas? Visit aigoodbye.ai or email marketing@dealerofhappiness.com. We would love to hear from you."),
            icon: "envelope.fill"
        )
    }
}
