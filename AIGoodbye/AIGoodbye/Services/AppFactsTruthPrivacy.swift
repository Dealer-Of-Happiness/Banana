//
//  AppFactsTruthPrivacy.swift
//  AIGoodbye
//
//  The sentence at the top of the Privacy Center, made from the record
//  the app keeps of its own network requests (`PrivacyVerdict`).
//
//  "Nothing has left this device in the last 30 days" was said from that
//  record alone, and the record cannot know about iCloud sync: the system
//  carries the encrypted copy to iCloud, not a request of the app's. With
//  sync on (or on until last week) the headline was untrue. Sessions with
//  the user's own devices are in the record, but next to an online lookup
//  they went unmentioned. Both are said here now, and the strong sentence
//  is kept for the case it is true of.
//

import Foundation

extension PrivacyHeadline {

    /// - Parameters:
    ///   - synced: iCloud sync is on, or was on within the days the
    ///     sentence speaks for (`AppTruth.syncedRecently`).
    ///   - language: nil for the app's language; the tests pass each.
    static func text(for summary: PrivacyVerdict.Summary, synced: Bool = false, in language: AppLanguage? = nil) -> Words {
        // "in the last 30 days", or "since 3 Dec" while the record is
        // younger than that: the sentence never covers days nobody recorded.
        let since = summary.since.map { $0.aigFormatted(date: .abbreviated, time: .omitted) }
        let days = PrivacyVerdict.windowDays.formatted(.number.locale(L10n.locale))
        // What stands in the title when the copy in iCloud has to be named.
        let syncedTitle = since.map { ScreenTruth.say("Nothing has gone to the internet but iCloud sync and AI model downloads since \($0)", in: language) }
            ?? ScreenTruth.say("Nothing has gone to the internet but iCloud sync and AI model downloads in the last \(days) days", in: language)
        let syncLine = ScreenTruth.say("iCloud sync was on in this time. It keeps an encrypted copy of your chats, projects, memory, personas and library in your iCloud, and the system carries it there, so it is not in this record.", in: language)
        func withSync(_ detail: String) -> String {
            synced ? detail + " " + syncLine : detail
        }
        func modelsLine(_ requests: Int) -> String {
            let count = requests.formatted(.number.locale(L10n.locale))
            return ScreenTruth.say("\(count) requests fetched or checked AI models.", in: language)
        }
        func sessionsLine(_ sessions: Int) -> String {
            let count = sessions.formatted(.number.locale(L10n.locale))
            return ScreenTruth.say("\(count) sessions ran between your own paired devices on your local network, encrypted: questions as the app prepared them for the model, and the answers.", in: language)
        }

        switch summary.verdict {
        case .nothingLeft:
            let noRequest = since != nil
                ? ScreenTruth.say("That is the day this record began. The app has made no network request of any kind since then.", in: language)
                : ScreenTruth.say("The app has made no network request of any kind in that time.", in: language)
            guard !synced else {
                return Words(title: syncedTitle, detail: withSync(noRequest), symbol: "checkmark.shield.fill", isAlert: false)
            }
            return Words(
                title: since.map { ScreenTruth.say("Nothing has left this device since \($0)", in: language) }
                    ?? ScreenTruth.say("Nothing has left this device in the last \(days) days", in: language),
                detail: noRequest,
                symbol: "checkmark.shield.fill", isAlert: false
            )
        case .onlyModels(let requests):
            guard !synced else {
                return Words(title: syncedTitle, detail: withSync(modelsLine(requests)), symbol: "checkmark.shield.fill", isAlert: false)
            }
            let count = requests.formatted(.number.locale(L10n.locale))
            return Words(
                title: since.map { ScreenTruth.say("Only AI model downloads since \($0)", in: language) }
                    ?? ScreenTruth.say("Only AI model downloads in the last \(days) days", in: language),
                detail: ScreenTruth.say("\(count) requests fetched or checked AI models. Nothing you typed, said, photographed or recorded has left this device.", in: language),
                symbol: "checkmark.shield.fill", isAlert: false
            )
        case .lookups(let lookups, let models):
            let count = lookups.formatted(.number.locale(L10n.locale))
            let others = models.formatted(.number.locale(L10n.locale))
            var detail = ScreenTruth.say("You switched online lookup on. Each request carried the search words or the link shown in the list below, and nothing else of yours. \(others) other requests fetched or checked AI models.", in: language)
            // Sessions with the user's own devices in the same days are
            // not left out because a lookup leads the sentence.
            if summary.linkSessions > 0 { detail += " " + sessionsLine(summary.linkSessions) }
            return Words(
                title: since.map { ScreenTruth.say("\(count) online lookup requests since \($0)", in: language) }
                    ?? ScreenTruth.say("\(count) online lookup requests in the last \(days) days", in: language),
                detail: withSync(detail),
                symbol: "globe", isAlert: false
            )
        case .ownDevices(let sessions, let models):
            return Words(
                title: synced ? syncedTitle
                    : since.map { ScreenTruth.say("Nothing has gone to the internet but AI model downloads since \($0)", in: language) }
                    ?? ScreenTruth.say("Nothing has gone to the internet but AI model downloads in the last \(days) days", in: language),
                detail: withSync(sessionsLine(sessions) + " " + modelsLine(models)),
                symbol: "checkmark.shield.fill", isAlert: false
            )
        case .unexplained(let requests):
            let count = requests.formatted(.number.locale(L10n.locale))
            return Words(
                title: ScreenTruth.say("\(count) requests need a look", in: language),
                detail: ScreenTruth.say("The list below has requests AiGoodbye cannot explain. That should never happen. Please use Send Feedback in Settings so it can be looked into.", in: language),
                symbol: "exclamationmark.shield.fill", isAlert: true
            )
        }
    }
}
