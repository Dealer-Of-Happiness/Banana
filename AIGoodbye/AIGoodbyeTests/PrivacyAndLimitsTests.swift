//
//  PrivacyAndLimitsTests.swift
//  AIGoodbyeTests
//
//  The record of the app's own network requests and the sentence the
//  Privacy Center makes of it; the online lookup switch; the size limits
//  of the shortcuts and what they say when one is reached; the free
//  wording; the answer cues; and the share hand-over's failures.
//

import Foundation
import Testing
@testable import AIGoodbye

// MARK: - The network record

@MainActor
struct NetworkAuditTests {

    private func defaults() -> UserDefaults {
        let name = "aig-audit-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-audit-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("network-log.json")
    }

    private func request(_ string: String, purpose: String? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: string)!)
        if let purpose { NetworkAudit.describe(&request, as: purpose) }
        return request
    }

    @Test func aRequestIsRecordedWithHostPurposeKindAndSize() {
        let audit = NetworkAudit(file: nil, defaults: defaults())
        audit.downloadingRepo = "mlx-community/Qwen3.5-2B-4bit"
        let url = "https://huggingface.co/mlx-community/Qwen3.5-2B-4bit/resolve/main/model.safetensors"
        audit.record(request(url))
        let event = try! #require(audit.events.first)
        #expect(event.host == "huggingface.co")
        #expect(event.kind == .modelDownload)
        #expect(event.purpose == L10n.text("Downloading AI model files"))
        #expect((event.bytesSent ?? 0) >= Int64(url.utf8.count))
        #expect(event.bytesReceived == nil)
        #expect(audit.totalCount == 1)

        audit.setReceived(1_749_079_691, for: URL(string: url)!)
        #expect(audit.events.first?.bytesReceived == 1_749_079_691)
    }

    @Test func theSizeGoesToTheNewestRequestToThatAddressWithoutOne() {
        let audit = NetworkAudit(file: nil, defaults: defaults())
        let url = URL(string: "https://de.wikipedia.org/w/rest.php/v1/search/page?q=Lindau")!
        audit.record(request(url.absoluteString, purpose: "Wikipedia search: Lindau"))
        audit.setReceived(4_200, for: url)
        audit.record(request(url.absoluteString, purpose: "Wikipedia search: Lindau"))
        audit.setReceived(5_100, for: url)
        #expect(audit.events.map(\.bytesReceived) == [5_100, 4_200])
        // An address that was never asked changes nothing.
        audit.setReceived(9, for: URL(string: "https://example.com/other")!)
        #expect(audit.events.map(\.bytesReceived) == [5_100, 4_200])
    }

    @Test func aStatedPurposeMarksAnOnlineLookup() {
        let audit = NetworkAudit(file: nil, defaults: defaults())
        audit.record(request("https://de.wikipedia.org/api/rest_v1/page/summary/Lindau", purpose: "Wikipedia article: Lindau"))
        audit.record(request("https://example.org/page", purpose: "Reading a link you sent: example.org"))
        audit.record(request("https://example.org/unexplained"))
        #expect(audit.events.map(\.kind) == [.other, .onlineLookup, .onlineLookup])
        #expect(audit.events[2].purpose == "Wikipedia article: Lindau")
    }

    @Test func modelRequestsAreToldApartFromModelChecks() {
        #expect(NetworkEvent.classify(host: "huggingface.co", path: "/api/models/someone/model", downloadingRepo: nil).kind == .modelCheck)
        #expect(NetworkEvent.classify(host: "huggingface.co", path: "/api/models/someone/model/tree/main", downloadingRepo: "someone/model").kind == .modelDownload)
        #expect(NetworkEvent.classify(host: "cdn-lfs.hf.co", path: "/repos/ab/cd", downloadingRepo: nil).kind == .modelDownload)
        #expect(NetworkEvent.classify(host: "tracker.example.com", path: "/collect", downloadingRepo: nil).kind == .other)
    }

    @Test func theRecordSurvivesARelaunch() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = defaults()
        let now = Date()
        let first = NetworkAudit(file: file, defaults: store, now: now)
        first.record(request("https://huggingface.co/api/models/a/b"), now: now)
        first.record(request("https://en.wikipedia.org/w/rest.php/v1/search/page", purpose: "Wikipedia search: Bregenz"), now: now)
        first.saveNow()

        let relaunched = NetworkAudit(file: file, defaults: store, now: now.addingTimeInterval(3_600))
        #expect(relaunched.events.count == 2)
        #expect(relaunched.events.first?.purpose == "Wikipedia search: Bregenz")
        #expect(relaunched.events.first?.kind == .onlineLookup)
        #expect(relaunched.totalCount == 2)
        // The day the record began is kept, not reset by a launch.
        #expect(relaunched.recordStart == first.recordStart)
    }

    @Test func entriesOlderThanNinetyDaysAndBeyondFiveHundredAreDropped() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func event(daysAgo: Double) -> NetworkEvent {
            NetworkEvent(host: "huggingface.co", path: "/x", date: now.addingTimeInterval(-daysAgo * 86_400),
                         method: "GET", purpose: "p", kind: .modelDownload)
        }
        let kept = NetworkAudit.trimmed([event(daysAgo: 1), event(daysAgo: 89), event(daysAgo: 91)], now: now)
        #expect(kept.count == 2)
        let many = (0..<600).map { event(daysAgo: Double($0) / 100) }
        #expect(NetworkAudit.trimmed(many, now: now).count == NetworkAudit.maxEvents)
        // The newest are the ones that stay.
        #expect(NetworkAudit.trimmed(many, now: now).first?.date == many.first?.date)
    }

    @Test func clearingTheListDoesNotResetTheCountSinceInstall() {
        let audit = NetworkAudit(file: nil, defaults: defaults())
        audit.record(request("https://huggingface.co/api/models/a/b"))
        audit.clearLog()
        #expect(audit.events.isEmpty)
        #expect(audit.totalCount == 1)
    }

    @Test func anUnreadableRecordStartsAgainInsteadOfFailing() throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: file)
        let audit = NetworkAudit(file: file, defaults: defaults())
        #expect(audit.events.isEmpty)
        audit.record(request("https://huggingface.co/api/models/a/b"))
        audit.saveNow()
        #expect(NetworkAudit(file: file, defaults: defaults()).events.count == 1)
    }

    @Test func whatARequestCarriesIsCountedFromItsAddressHeadersAndBody() {
        var request = URLRequest(url: URL(string: "https://en.wikipedia.org/w/rest.php/v1/search/page?q=Konstanz")!)
        let bare = NetworkAudit.approximateBytesSent(request)
        #expect(bare >= Int64(request.url!.absoluteString.utf8.count))
        request.setValue("AiGoodbye/4.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(repeating: 0, count: 100)
        #expect(NetworkAudit.approximateBytesSent(request) >= bare + 100 + 10)
    }
}

// MARK: - The sentence at the top of the Privacy Center

@MainActor
struct PrivacyVerdictTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var longAgo: Date { now.addingTimeInterval(-200 * 86_400) }

    private func event(_ kind: NetworkEvent.Kind, daysAgo: Double) -> NetworkEvent {
        NetworkEvent(host: "host", path: "/", date: now.addingTimeInterval(-daysAgo * 86_400),
                     method: "GET", purpose: "p", kind: kind)
    }

    @Test func noRequestsInThirtyDaysMeansNothingLeft() {
        let summary = PrivacyVerdict.summary(events: [], recordStart: longAgo, now: now)
        #expect(summary.verdict == .nothingLeft)
        #expect(summary.days == 30)
        #expect(summary.since == nil)
        let words = PrivacyHeadline.text(for: summary)
        #expect(words.title == L10n.text("Nothing has left this device in the last \("30") days"))
        #expect(!words.isAlert)
    }

    @Test func requestsOlderThanThirtyDaysDoNotCount() {
        let old = [event(.modelDownload, daysAgo: 45), event(.onlineLookup, daysAgo: 31)]
        #expect(PrivacyVerdict.summary(events: old, recordStart: longAgo, now: now).verdict == .nothingLeft)
    }

    /// The claim never covers days nobody recorded: a record that began
    /// five days ago says "since" that day, not "in the last 30 days".
    @Test func aYoungRecordSpeaksOnlyForItsOwnDays() {
        let start = now.addingTimeInterval(-5 * 86_400)
        let summary = PrivacyVerdict.summary(events: [], recordStart: start, now: now)
        #expect(summary.verdict == .nothingLeft)
        #expect(summary.days == 5)
        #expect(summary.since == start)
        let words = PrivacyHeadline.text(for: summary)
        #expect(!words.title.contains("30"))
        #expect(words.title != PrivacyHeadline.text(for: PrivacyVerdict.summary(events: [], recordStart: longAgo, now: now)).title)
    }

    @Test func onlyDownloadsIsSaidAsOnlyDownloads() {
        let events = [event(.modelDownload, daysAgo: 2), event(.modelCheck, daysAgo: 3), event(.modelDownload, daysAgo: 40)]
        let summary = PrivacyVerdict.summary(events: events, recordStart: longAgo, now: now)
        #expect(summary.verdict == .onlyModels(requests: 2))
        let words = PrivacyHeadline.text(for: summary)
        #expect(words.title != PrivacyHeadline.text(for: .init(verdict: .nothingLeft, days: 30, since: nil)).title)
        #expect(words.detail.contains("2"))
        #expect(!words.isAlert)
    }

    /// With the lookup used, the headline must not say nothing left, nor
    /// that downloads were all there was.
    @Test func lookupsAreCountedAndNeverHiddenBehindDownloads() {
        let events = [event(.onlineLookup, daysAgo: 1), event(.onlineLookup, daysAgo: 1), event(.modelDownload, daysAgo: 4)]
        let summary = PrivacyVerdict.summary(events: events, recordStart: longAgo, now: now)
        #expect(summary.verdict == .lookups(lookups: 2, models: 1))
        let words = PrivacyHeadline.text(for: summary)
        #expect(words.title.contains("2"))
        #expect(words.detail.contains("1"))
        #expect(words.symbol == "globe")
    }

    @Test func aRequestTheAppCannotExplainIsAnAlert() {
        let events = [event(.other, daysAgo: 1), event(.onlineLookup, daysAgo: 1), event(.modelDownload, daysAgo: 1)]
        let summary = PrivacyVerdict.summary(events: events, recordStart: longAgo, now: now)
        #expect(summary.verdict == .unexplained(requests: 1))
        #expect(PrivacyHeadline.text(for: summary).isAlert)
    }

    @Test func sizesAreShownWhenKnown() {
        var known = event(.modelDownload, daysAgo: 1)
        #expect(PrivacyHeadline.sizeText(for: known) == nil)
        known.bytesSent = 310
        #expect(PrivacyHeadline.sizeText(for: known)?.shown.contains("310") == true)
        known.bytesReceived = 1_200_000
        let both = try! #require(PrivacyHeadline.sizeText(for: known))
        #expect(both.shown.contains("310") && both.shown.contains("1.2"))
    }

    @Test func theReportStepsAreFourAndEveryKindHasASymbol() {
        #expect(PrivacyHeadline.reportSteps.count == 4)
        #expect(PrivacyHeadline.reportSteps.allSatisfy { !$0.isEmpty })
        let kinds: [NetworkEvent.Kind] = [.modelDownload, .modelCheck, .onlineLookup, .other]
        #expect(Set(kinds.map { PrivacyHeadline.symbol(for: $0) }).count == 4)
    }
}

// MARK: - The online lookup switch and the other new settings

@MainActor
@Suite(.serialized)
struct ReliabilitySettingsTests {

    @Test func theOnlineLookupSwitchIsOffByDefaultWritesTheLookupsOwnKeyAndResets() {
        let before = OnlineLookup.isEnabled()
        defer { OnlineLookup.setEnabled(before) }

        OnlineLookup.setEnabled(false)
        let settings = SettingsManager()
        #expect(!settings.onlineLookupEnabled)

        settings.onlineLookupEnabled = true
        #expect(OnlineLookup.isEnabled())
        #expect(UserDefaults.standard.bool(forKey: OnlineLookup.enabledKey))
        // What another screen reads at its next launch.
        #expect(SettingsManager().onlineLookupEnabled)

        settings.resetToDefaults()
        #expect(!settings.onlineLookupEnabled)
        #expect(!OnlineLookup.isEnabled())
    }

    @Test func answerSoundsAreAChoiceThatAResetHandsBackToTheDefault() {
        let key = "answer_sounds"
        let before = UserDefaults.standard.object(forKey: key)
        defer {
            if let before { UserDefaults.standard.set(before, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        let settings = SettingsManager()
        settings.answerSounds = true
        #expect(UserDefaults.standard.object(forKey: key) as? Bool == true)
        #expect(SettingsManager().answerSounds)
        settings.resetToDefaults()
        // "Not chosen" again, so the default can follow VoiceOver.
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }

    @Test func theExplanationSaysItIsOffAndWhatIsSent() {
        let paragraphs = OnlineLookup.Explanation.paragraphs
        // Seven: that a lookup can happen by itself, and that a link can
        // forward, is said with the switch.
        #expect(paragraphs.count == 7)
        #expect(paragraphs.contains(OnlineLookup.Explanation.byItself))
        #expect(paragraphs.allSatisfy { !$0.isEmpty })
        #expect(paragraphs.contains(OnlineLookup.Explanation.offByDefault))
        #expect(paragraphs.contains(OnlineLookup.Explanation.whatIsSent))
    }
}

// MARK: - Free again, and true with the lookup on

@MainActor
struct FreeWordingTests {

    @Test func nothingInTheLegalTextSpeaksOfPaying() {
        let everything = (LegalText.sections.flatMap { [$0.title, $0.body] } + [LegalText.tagline])
            .joined(separator: "\n").lowercased()
        for word in ["one-time purchase", "purchase price", "paid app", "$", "9.99", "buy "] {
            #expect(!everything.contains(word), "\(word)")
        }
        let free = LegalText.onboardingSections.first { $0.title == L10n.text("Free to Use") }
        #expect(free != nil)
        #expect(free?.body == L10n.text("AiGoodbye is free. There are no subscriptions, no in-app purchases and no ads."))
    }

    @Test func theFullTextNamesTheOnlineLookupAndTheConsentCardsDoNot() {
        let title = L10n.text("Online Lookup (Optional)")
        let section = LegalText.sections.first { $0.title == title }
        #expect(section != nil)
        #expect(section?.body.contains(OnlineLookup.Explanation.offByDefault) == true)
        #expect(section?.body.contains(OnlineLookup.Explanation.whatIsSent) == true)
        // Nobody agrees to it by starting the app: it is off.
        #expect(!LegalText.onboardingSections.contains { $0.title == title })
        #expect(LegalText.sections.last?.title == L10n.text("Contact"))
    }

    /// With the lookup on, "everything is offline" and "the only requests"
    /// would be false. No sentence says so any more.
    @Test func noSentenceClaimsDownloadsAreTheOnlyNetworkUse() {
        let everything = LegalText.sections.map(\.body).joined(separator: "\n")
        #expect(!everything.contains("Like everything else in the app, it is fully offline"))
        #expect(!everything.contains("the only ones you should ever see"))
        #expect(!everything.contains("There are no servers, no accounts"))
    }
}

// MARK: - Size limits

@MainActor
struct LimitsTests {

    @Test func textWithinTheLimitIsLeftAlone() {
        let cut = Limits.cut("Short text.", to: 100)
        #expect(!cut.wasCut)
        #expect(cut.text == "Short text.")
        #expect(cut.originalCount == 11 && cut.keptCount == 11)
        #expect(Limits.summarizedPartNote(cut) == nil)
    }

    @Test func longTextIsCutAtTheEndOfASentence() {
        let text = String(repeating: "This sentence has exactly forty chars ok. ", count: 30)
        let cut = Limits.cut(text, to: 500)
        #expect(cut.wasCut)
        #expect(cut.text.hasSuffix("."))
        #expect(cut.keptCount <= 500)
        #expect(cut.keptCount >= 400)
        #expect(cut.originalCount == text.count)
        #expect(cut.keptCount == cut.text.count)
    }

    @Test func textWithoutSentencesIsCutAtAWordAndWithoutSpacesAtTheLimit() {
        let words = String(repeating: "word ", count: 300)
        let atWord = Limits.cut(words, to: 502)
        #expect(atWord.wasCut)
        #expect(atWord.text.hasSuffix("word"))
        let solid = String(repeating: "x", count: 1_000)
        let hard = Limits.cut(solid, to: 300)
        #expect(hard.keptCount == 300)
    }

    @Test func theSummarizeShortcutSaysHowMuchItRead() throws {
        let text = String(repeating: "Ein Satz aus einem langen Artikel über Lindau. ", count: 200)
        let cut = Limits.cut(text, to: Limits.summarizeCharacters)
        let note = try #require(Limits.summarizedPartNote(cut))
        // Both numbers, as the app's language writes them.
        let kept = cut.keptCount.formatted(.number.locale(L10n.locale))
        let total = cut.originalCount.formatted(.number.locale(L10n.locale))
        #expect(note.contains(kept))
        #expect(note.contains(total))
        #expect(cut.keptCount <= Limits.summarizeCharacters)
    }

    @Test func theTranslateShortcutRefusesWithBothNumbers() {
        let message = Limits.tooLongToTranslateMessage(count: 4_210)
        #expect(message.contains(4_210.formatted(.number.locale(L10n.locale))))
        #expect(message.contains(Limits.translateCharacters.formatted(.number.locale(L10n.locale))))
    }

    @Test func aLongAnswerIsSpokenToASentenceEndAndSaysThereIsMore() {
        let short = "The answer is 42."
        #expect(Limits.spoken(short) == short)
        let long = String(repeating: "This is one sentence of a long answer. ", count: 60)
        let spoken = Limits.spoken(long)
        #expect(spoken.count < long.count)
        #expect(spoken.hasSuffix(L10n.text("That was the beginning. The full text is in the result.")))
        #expect(spoken.count <= Limits.spokenCharacters + 80)
    }

    @Test func theCardShowsItsLimitToo() {
        #expect(Limits.snippet("Short.").note == nil)
        let long = String(repeating: "A sentence on the card. ", count: 100)
        let shown = Limits.snippet(long)
        #expect(shown.note != nil)
        #expect(shown.text.count <= Limits.snippetCharacters)
    }

    @Test func theNumbersAreTheOnesTheAppHasAlwaysUsed() {
        #expect(Limits.summarizeCharacters == 3_500)
        #expect(Limits.translateCharacters == 3_000)
        #expect(Limits.spokenCharacters == 900)
        #expect(Limits.sharedTextCharacters == 3_000)
        #expect(Limits.importFileBytes == 25 * 1024 * 1024)
    }
}

// MARK: - Answer cues

@MainActor
struct AnswerCueTests {

    @Test func theStartIsATapAndAToneEachUnderItsOwnSetting() {
        #expect(AnswerCues.plan(for: .started, hapticsOn: true, tonesOn: true) == .init(tap: true, tone: true))
        #expect(AnswerCues.plan(for: .started, hapticsOn: false, tonesOn: true) == .init(tap: false, tone: true))
        #expect(AnswerCues.plan(for: .started, hapticsOn: true, tonesOn: false) == .init(tap: true, tone: false))
        #expect(AnswerCues.plan(for: .started, hapticsOn: false, tonesOn: false) == .init(tap: false, tone: false))
    }

    /// The chat already taps when an answer lands; the cue must not add a
    /// second tap on top of it.
    @Test func theFinishDoesNotDoubleTheChatsOwnTap() {
        #expect(AnswerCues.plan(for: .finished, hapticsOn: true, tonesOn: true) == .init(tap: false, tone: true))
        #expect(AnswerCues.plan(for: .finished, hapticsOn: true, tonesOn: false) == .init(tap: false, tone: false))
        #expect(AnswerCues.plan(for: .finished, hapticsOn: true, tonesOn: true, chatTapsOnFinish: false) == .init(tap: true, tone: true))
        #expect(AnswerCues.plan(for: .finished, hapticsOn: false, tonesOn: true, chatTapsOnFinish: false) == .init(tap: false, tone: true))
    }
}

// MARK: - The share hand-over

@MainActor
struct SharedInboxFailureTests {

    @Test func aFileOverTheLimitIsRefusedWithTheReason() {
        let tooBig = Data(count: Int(SharedInbox.maxFileBytes) + 1)
        #expect(SharedInbox.writeIntoContainer(tooBig, suggestedName: "big.dat") == nil)
        #expect(SharedInbox.lastFailure == .tooLarge)
        #expect(!SharedInbox.Failure.tooLarge.message.isEmpty)
        #expect(SharedInbox.Failure.tooLarge.message != SharedInbox.Failure.notSaved.message)
    }

    @Test func documentReadFailuresHaveAMessageThatNamesTheDocument() {
        let message = DocumentIndex.unreadableMessage(names: ["Mietvertrag Bregenz.pdf"])
        #expect(message.contains("Mietvertrag Bregenz.pdf"))
    }

    @Test func aDocumentThatIsSimplyGoneIsNotReportedAsUnreadable() async {
        let missing = UUID()
        #expect(await DocumentIndex.shared.fullText(for: missing) == nil)
        #expect(await DocumentIndex.shared.unreadableDocuments(among: [missing]).isEmpty)
    }
}
