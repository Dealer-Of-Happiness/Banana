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
        L10n.text("Private, on-device AI. Works offline, no subscriptions, your conversations never leave your device.")
    }

    /// Every section, as About & Legal shows them. Order matters: privacy
    /// first, contact last.
    static var sections: [(title: String, body: String, icon: String)] {
        onboardingSections + [contact]
    }

    /// The consent screen's cards: everything except Contact, which asks
    /// nothing of someone deciding whether to start and stays in About.
    static var onboardingSections: [(title: String, body: String, icon: String)] {
        [
            (
                title: L10n.text("Your Conversations: 100% On Device"),
                body: L10n.text("All AI runs directly on your device, and your conversations never leave it. There are no servers, no accounts, no tracking, and no data collection. What you talk about stays yours."),
                icon: "lock.shield.fill"
            ),
            (
                title: L10n.text("Model Downloads"),
                // A Mac also offers models of 15 to over 200 GB.
                body: DeviceCapability.isMac
                    ? L10n.text("AI models are downloaded once from Hugging Face (or, where it can't be reached, the identical files from ModelScope) - from about 1 GB to well over 100 GB for the largest Mac models, so a fast connection is recommended. After the download, everything works fully offline. You can delete models anytime in Settings. If you add your own model by name, the app first fetches that public repository's file list - a few kilobytes - to check the size and whether your device can run it. Only the model name is sent; never your content.")
                    : L10n.text("AI models are downloaded once from Hugging Face (or, where it can't be reached, the identical files from ModelScope) - about 1 to 6 GB depending on the model, so Wi-Fi is recommended. After the download, everything works fully offline. You can delete models anytime in Settings. If you add your own model by name, the app first fetches that public repository's file list - a few kilobytes - to check the size and whether your device can run it. Only the model name is sent; never your content."),
                icon: "arrow.down.circle.fill"
            ),
            (
                title: L10n.text("Apple Intelligence"),
                body: L10n.text("On supported devices, the app can also use Apple's built-in on-device model. It starts instantly with no download at all. Like everything else in the app, it is fully offline."),
                icon: "sparkles"
            ),
            (
                title: L10n.text("AI Limitations"),
                body: L10n.text("AI answers can be inaccurate or incomplete, so always verify important information. AiGoodbye is not a substitute for professional medical, legal, or financial advice."),
                icon: "exclamationmark.triangle.fill"
            ),
            (
                title: L10n.text("One-Time Purchase"),
                body: L10n.text("AiGoodbye is a one-time purchase. There are no subscriptions, no in-app purchases and no ads."),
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
