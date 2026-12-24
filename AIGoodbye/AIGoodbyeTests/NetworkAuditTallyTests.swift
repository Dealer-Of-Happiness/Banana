//
//  NetworkAuditTallyTests.swift
//  AIGoodbyeTests
//
//  The Privacy Center's number, list and headline tell one story.
//
//  4.0.0 showed the count since the app was installed on the row of a
//  list that had begun with the update: a tester read "22", opened the
//  row and found "No network requests on record", under a headline that
//  said no request had been made since that day. Each state the record
//  can be in is here, with what the row, the list and the notes under
//  it say.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct NetworkAuditTallyTests {

    private let day: TimeInterval = 86_400
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func defaults() -> UserDefaults {
        let name = "aig-tally-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-tally-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("network-log.json")
    }

    private func request(_ string: String = "https://huggingface.co/api/models/a/b") -> URLRequest {
        URLRequest(url: URL(string: string)!)
    }

    // MARK: How the record opens

    @Test func aNewInstallBeginsTheRecordWithNothingCountedBefore() {
        let opening = NetworkAudit.opening(
            storedStart: nil, storedBefore: nil, counted: 0, listed: nil, keepsFile: true, now: now)
        #expect(opening == NetworkAudit.Opening(recordStart: now, countBeforeRecord: 0))
    }

    /// 3.x counted and kept no list. The first launch of a version with
    /// the list begins it, and everything counted so far is "before".
    @Test func anUpdateFromBeforeTheListPutsTheOldCountBeforeTheRecord() {
        let opening = NetworkAudit.opening(
            storedStart: nil, storedBefore: nil, counted: 22, listed: nil, keepsFile: true, now: now)
        #expect(opening.recordStart == now)
        #expect(opening.countBeforeRecord == 22)
    }

    /// The tester's phone: 4.0.0 began the record on the day it was
    /// installed and did not note the 22 counted by 3.x. Nothing was
    /// requested since, so there is no file.
    @Test func anUpdateFrom400WithNothingSinceFindsTheOldCount() {
        let start = now.addingTimeInterval(-3 * day)
        let opening = NetworkAudit.opening(
            storedStart: start, storedBefore: nil, counted: 22, listed: nil, keepsFile: true, now: now)
        #expect(opening == NetworkAudit.Opening(recordStart: start, countBeforeRecord: 22))
    }

    @Test func anUpdateFrom400WithRequestsSinceTakesThemOffTheOldCount() {
        let start = now.addingTimeInterval(-3 * day)
        let opening = NetworkAudit.opening(
            storedStart: start, storedBefore: nil, counted: 30, listed: 8, keepsFile: true, now: now)
        #expect(opening.countBeforeRecord == 22)
        #expect(opening.recordStart == start)
    }

    /// Once entries can have left the list, what is missing from it
    /// cannot be said to be from before the record: nothing is claimed.
    @Test func anUpdateFrom400AfterTheListHasDroppedEntriesClaimsNothingAboutBefore() {
        let old = now.addingTimeInterval(-120 * day)
        #expect(NetworkAudit.opening(
            storedStart: old, storedBefore: nil, counted: 60, listed: 10, keepsFile: true, now: now
        ).countBeforeRecord == 0)
        let recent = now.addingTimeInterval(-3 * day)
        #expect(NetworkAudit.opening(
            storedStart: recent, storedBefore: nil, counted: 900, listed: NetworkAudit.maxEvents, keepsFile: true, now: now
        ).countBeforeRecord == 0)
    }

    @Test func aLaunchLikeAnyOtherKeepsTheStartAndTheOldCount() {
        let start = now.addingTimeInterval(-40 * day)
        let opening = NetworkAudit.opening(
            storedStart: start, storedBefore: 22, counted: 31, listed: 9, keepsFile: true, now: now)
        #expect(opening == NetworkAudit.Opening(recordStart: start, countBeforeRecord: 22))
    }

    /// A phone set up from another one's backup has that phone's count
    /// and start day and none of its list (the file is left out of
    /// backups). The record begins again instead of vouching for days it
    /// has no entries of.
    @Test func aLostListBeginsTheRecordAgainToday() {
        let start = now.addingTimeInterval(-40 * day)
        let opening = NetworkAudit.opening(
            storedStart: start, storedBefore: 22, counted: 40, listed: nil, keepsFile: true, now: now)
        #expect(opening == NetworkAudit.Opening(recordStart: now, countBeforeRecord: 40))
    }

    /// The tests' record has no file and is not "lost" for that.
    @Test func aRecordKeptInMemoryIsNotRestartedForHavingNoFile() {
        let start = now.addingTimeInterval(-40 * day)
        let opening = NetworkAudit.opening(
            storedStart: start, storedBefore: 5, counted: 9, listed: nil, keepsFile: false, now: now)
        #expect(opening == NetworkAudit.Opening(recordStart: start, countBeforeRecord: 5))
    }

    // MARK: The numbers

    @Test func theTallyAddsUpToTheCountSinceInstall() {
        let start = now.addingTimeInterval(-200 * day)
        let tally = NetworkAudit.tally(listed: 14, counted: 100, countBeforeRecord: 22, recordStart: start, now: now)
        #expect(tally.listed == 14)
        #expect(tally.beforeRecord == 22)
        #expect(tally.noLongerListed == 64)
        #expect(tally.listed + tally.beforeRecord + tally.noLongerListed == 100)
        // Older than what the list keeps: it holds "the last 90 days".
        #expect(tally.listedSince == nil)
    }

    @Test func aYoungRecordSaysTheDayItReachesBackTo() {
        let start = now.addingTimeInterval(-3 * day)
        let tally = NetworkAudit.tally(listed: 0, counted: 22, countBeforeRecord: 22, recordStart: start, now: now)
        #expect(tally.listedSince == start)
        #expect(tally.noLongerListed == 0)
    }

    @Test func numbersThatDoNotAddUpNeverGoBelowZero() {
        let tally = NetworkAudit.tally(listed: 5, counted: 3, countBeforeRecord: 9, recordStart: now, now: now)
        #expect(tally.listed == 5)
        #expect(tally.beforeRecord == 3)
        #expect(tally.noLongerListed == 0)
    }

    // MARK: The record itself, state by state

    /// The tester's phone after 4.0.1 is installed: the row says 0 and
    /// since when, the list is empty, the note says where the 22 are,
    /// and the headline says nothing has left since the same day.
    @Test func afterAnUpdateTheRowTheListAndTheHeadlineAgree() {
        let store = defaults()
        store.set(22, forKey: "network_audit_total")
        let start = now.addingTimeInterval(-3 * day)
        store.set(start, forKey: "network_audit_record_start")
        let audit = NetworkAudit(file: nil, defaults: store, now: now)

        let tally = audit.tally(now: now)
        #expect(audit.events.isEmpty)
        #expect(tally.listed == 0)
        #expect(tally.beforeRecord == 22)
        #expect(tally.noLongerListed == 0)
        #expect(audit.totalCount == 22)

        let since = start.aigFormatted(date: .abbreviated, time: .omitted)
        #expect(PrivacyHeadline.listScope(for: tally) == L10n.text("Since \(since)"))
        let notes = PrivacyHeadline.unlistedNotes(for: tally)
        #expect(notes.count == 1)
        #expect(notes.first?.contains("22") == true)
        #expect(notes.first?.contains(since) == true)

        let summary = PrivacyVerdict.summary(events: audit.events, recordStart: audit.recordStart, now: now)
        #expect(summary.verdict == .nothingLeft)
        #expect(summary.since == tally.listedSince)
    }

    @Test func aNewInstallHasNothingToExplain() {
        let audit = NetworkAudit(file: nil, defaults: defaults(), now: now)
        let tally = audit.tally(now: now)
        #expect(tally == NetworkAudit.Tally(
            listed: 0, beforeRecord: 0, noLongerListed: 0, recordStart: now, listedSince: now))
        #expect(PrivacyHeadline.unlistedNotes(for: tally).isEmpty)
    }

    @Test func aRequestIsOneMoreInTheListAndOnTheRow() {
        let store = defaults()
        store.set(22, forKey: "network_audit_total")
        let audit = NetworkAudit(file: nil, defaults: store, now: now)
        audit.record(request(), now: now)
        let tally = audit.tally(now: now)
        #expect(tally.listed == 1)
        #expect(tally.listed == audit.events.count)
        #expect(tally.beforeRecord == 22)
        #expect(tally.noLongerListed == 0)
        #expect(audit.totalCount == 23)
    }

    @Test func theOldCountSurvivesARelaunch() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = defaults()
        store.set(22, forKey: "network_audit_total")
        let first = NetworkAudit(file: file, defaults: store, now: now)
        // The file is there from the first day, empty: its absence
        // later means it was lost.
        #expect(FileManager.default.fileExists(atPath: file.path))
        first.record(request(), now: now)
        first.saveNow()

        let later = now.addingTimeInterval(day)
        let relaunched = NetworkAudit(file: file, defaults: store, now: later)
        #expect(relaunched.recordStart == now)
        #expect(relaunched.tally(now: later) == NetworkAudit.Tally(
            listed: 1, beforeRecord: 22, noLongerListed: 0, recordStart: now, listedSince: now))
    }

    @Test func entriesOlderThanTheListKeepsAreCountedAsNoLongerListed() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = defaults()
        let start = now.addingTimeInterval(-100 * day)
        let first = NetworkAudit(file: file, defaults: store, now: start)
        first.record(request(), now: start)
        first.record(request(), now: now.addingTimeInterval(-10 * day))
        first.saveNow()

        let relaunched = NetworkAudit(file: file, defaults: store, now: now)
        let tally = relaunched.tally(now: now)
        #expect(tally.listed == 1)
        #expect(tally.beforeRecord == 0)
        #expect(tally.noLongerListed == 1)
        #expect(tally.listedSince == nil)
        let days = 90.formatted(.number.locale(L10n.locale))
        #expect(PrivacyHeadline.listScope(for: tally) == L10n.text("In the last \(days) days"))
        let notes = PrivacyHeadline.unlistedNotes(for: tally)
        #expect(notes.count == 1)
        #expect(notes.first?.contains("1") == true)
    }

    @Test func aListLostWithItsPhoneBeginsAgainAndSaysSo() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = defaults()
        let start = now.addingTimeInterval(-40 * day)
        let first = NetworkAudit(file: file, defaults: store, now: start)
        first.record(request(), now: start)
        first.record(request(), now: start)
        first.saveNow()
        // The settings travel in a backup, the list does not.
        try? FileManager.default.removeItem(at: file)

        let restored = NetworkAudit(file: file, defaults: store, now: now)
        #expect(restored.events.isEmpty)
        #expect(restored.recordStart == now)
        let tally = restored.tally(now: now)
        #expect(tally == NetworkAudit.Tally(
            listed: 0, beforeRecord: 2, noLongerListed: 0, recordStart: now, listedSince: now))
        // And the headline speaks for today only, not for the forty
        // days this phone has no entries of.
        let summary = PrivacyVerdict.summary(events: restored.events, recordStart: restored.recordStart, now: now)
        #expect(summary.since == now)
    }

    @Test func aClearedListIsNotAWayToMakeTheNumbersSayNothing() {
        let audit = NetworkAudit(file: nil, defaults: defaults(), now: now)
        audit.record(request(), now: now)
        audit.clearLog()
        let tally = audit.tally(now: now)
        #expect(tally.listed == 0)
        #expect(tally.noLongerListed == 1)
        #expect(!PrivacyHeadline.unlistedNotes(for: tally).isEmpty)
    }

    /// Whatever the state, the row shows the number of entries the list
    /// under it holds, and every request ever counted is in one of the
    /// three figures.
    @Test func inEveryStateTheRowCountsTheListAndNothingIsUnaccountedFor() {
        for (before, since, clears) in [(0, 0, false), (22, 0, false), (22, 3, false), (0, 7, true), (5, 600, false)] {
            let store = defaults()
            store.set(before, forKey: "network_audit_total")
            let audit = NetworkAudit(file: nil, defaults: store, now: now)
            for _ in 0..<since { audit.record(request(), now: now) }
            if clears { audit.clearLog() }
            let tally = audit.tally(now: now)
            #expect(tally.listed == audit.events.count)
            #expect(tally.beforeRecord == before)
            #expect(tally.listed + tally.beforeRecord + tally.noLongerListed == audit.totalCount)
        }
    }
}
