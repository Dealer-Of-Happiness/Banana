//
//  LiveActivityLogicTests.swift
//  AIGoodbyeTests
//
//  What the two Live Activities show and when they end: the clock of a
//  recording through pause and resume, the progress of a download through
//  waiting for Wi-Fi and stalls, how often an update is sent, and that
//  every state carries a date after which nobody should believe it. The
//  activities themselves are not started here (the center leaves the
//  Simulator's Lock Screen alone while the tests are hosted in the app).
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct LiveActivityLogicTests {

    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    // MARK: Recording

    @Test func aRunningRecordingCountsFromWhereItHasGotTo() throws {
        let state = try #require(LiveActivityLogic.recordingState(phase: .recording, elapsed: 754.6, now: now))
        #expect(state.phase == .recording)
        #expect(state.elapsed == 754)
        // "Now minus the start" is the recorded time, so the Lock Screen
        // can count by itself.
        #expect(now.timeIntervalSince(state.timerStart) == 754)
    }

    @Test func pausedAndSavingKeepTheTimeAndIdleShowsNothing() {
        #expect(LiveActivityLogic.recordingState(phase: .paused, elapsed: 61, now: now)?.phase == .paused)
        #expect(LiveActivityLogic.recordingState(phase: .paused, elapsed: 61, now: now)?.elapsed == 61)
        #expect(LiveActivityLogic.recordingState(phase: .finishing, elapsed: 61, now: now)?.phase == .saving)
        #expect(LiveActivityLogic.recordingState(phase: .idle, elapsed: 61, now: now) == nil)
        #expect(LiveActivityLogic.recordingState(phase: .preparing, elapsed: 0, now: now) == nil)
        #expect(LiveActivityLogic.recordingState(phase: .recording, elapsed: -3, now: now)?.elapsed == 0)
    }

    @Test func aRecordingGoesOutOfDateSoonAndAPauseLater() {
        let recording = LiveActivityLogic.recordingStaleDate(for: .recording, now: now)
        let paused = LiveActivityLogic.recordingStaleDate(for: .paused, now: now)
        #expect(recording.timeIntervalSince(now) == LiveActivityLogic.recordingFreshness)
        #expect(paused.timeIntervalSince(now) == LiveActivityLogic.pausedFreshness)
        // Renewed well before it runs out, so one late renewal is not
        // the end of it.
        #expect(LiveActivityLogic.recordingRenewal * 2 < LiveActivityLogic.recordingFreshness)
    }

    @Test func theCenterFollowsARecordingFromStartToEnd() {
        let center = LiveActivityCenter()
        center.recordingChanged(phase: .preparing, elapsed: 0, now: now)
        #expect(center.currentRecordingState == nil)

        center.recordingChanged(phase: .recording, elapsed: 0, now: now)
        #expect(center.currentRecordingState?.phase == .recording)

        center.recordingChanged(phase: .paused, elapsed: 90, now: now.addingTimeInterval(90))
        #expect(center.currentRecordingState?.phase == .paused)
        #expect(center.currentRecordingState?.elapsed == 90)

        // Resumed after a ten-minute break: the clock goes on from 90
        // seconds, not from the time that passed on the wall.
        let resumed = now.addingTimeInterval(690)
        center.recordingChanged(phase: .recording, elapsed: 90, now: resumed)
        #expect(center.currentRecordingState.map { resumed.timeIntervalSince($0.timerStart) } == 90)

        center.recordingChanged(phase: .finishing, elapsed: 120, now: resumed.addingTimeInterval(30))
        #expect(center.currentRecordingState?.phase == .saving)
        center.recordingChanged(phase: .idle, elapsed: 0, now: resumed.addingTimeInterval(31))
        #expect(center.currentRecordingState == nil)
    }

    // MARK: Downloads

    @Test func aDownloadShowsWholePercentAndARoundedEstimate() {
        let state = LiveActivityLogic.downloadState(progress: 0.4279, secondsRemaining: 187, isWaitingForWiFi: false, isStalled: false)
        #expect(state.phase == .downloading)
        #expect(state.fraction == 0.42)
        #expect(state.secondsRemaining == 180)
        #expect(LiveActivityLogic.downloadState(progress: 1.7, secondsRemaining: nil, isWaitingForWiFi: false, isStalled: false).fraction == 1)
        #expect(LiveActivityLogic.downloadState(progress: -0.2, secondsRemaining: nil, isWaitingForWiFi: false, isStalled: false).fraction == 0)
    }

    @Test func estimatesAreRoundedToWhatALockScreenCanUse() {
        #expect(LiveActivityLogic.roundedEstimate(3_571) == 3_600)
        #expect(LiveActivityLogic.roundedEstimate(149) == 120)
        #expect(LiveActivityLogic.roundedEstimate(151) == 180)
        // Under two minutes: to ten seconds, never down to nothing.
        #expect(LiveActivityLogic.roundedEstimate(41) == 50)
        #expect(LiveActivityLogic.roundedEstimate(3) == 10)
        #expect(LiveActivityLogic.roundedEstimate(-5) == 0)
    }

    @Test func aParkedOrStalledDownloadPromisesNoTime() {
        let parked = LiveActivityLogic.downloadState(progress: 0.3, secondsRemaining: 240, isWaitingForWiFi: true, isStalled: true)
        #expect(parked.phase == .waitingForWiFi)
        #expect(parked.secondsRemaining == nil)
        let stalled = LiveActivityLogic.downloadState(progress: 0.3, secondsRemaining: 240, isWaitingForWiFi: false, isStalled: true)
        #expect(stalled.phase == .stalled)
        #expect(stalled.secondsRemaining == nil)
    }

    @Test func updatesAreSentAtOnceForANewPhaseAndSparinglyOtherwise() {
        typealias State = ModelDownloadActivityAttributes.ContentState
        let before = State(phase: .downloading, fraction: 0.40, secondsRemaining: 180)
        let moved = State(phase: .downloading, fraction: 0.41, secondsRemaining: 180)
        let parked = State(phase: .waitingForWiFi, fraction: 0.41, secondsRemaining: nil)

        #expect(LiveActivityLogic.shouldSend(before, after: nil, lastSent: nil, now: now))
        #expect(!LiveActivityLogic.shouldSend(moved, after: before, lastSent: now, now: now.addingTimeInterval(1)))
        #expect(LiveActivityLogic.shouldSend(moved, after: before, lastSent: now, now: now.addingTimeInterval(3)))
        #expect(LiveActivityLogic.shouldSend(parked, after: moved, lastSent: now, now: now.addingTimeInterval(0.1)))
        // Nothing new to show: sent again only to keep it from going
        // out of date.
        #expect(!LiveActivityLogic.shouldSend(before, after: before, lastSent: now, now: now.addingTimeInterval(30)))
        #expect(LiveActivityLogic.shouldSend(before, after: before, lastSent: now, now: now.addingTimeInterval(LiveActivityLogic.downloadFreshness / 2)))
    }

    private func report(
        _ center: LiveActivityCenter, downloading: Bool, progress: Double = 0, eta: TimeInterval? = nil,
        waiting: Bool = false, stalled: Bool = false, installed: Bool = false, at seconds: TimeInterval
    ) {
        center.downloadChanged(
            isDownloading: downloading, modelId: downloading ? "qwen-2b" : nil, modelName: downloading ? "Qwen3.5 2B" : nil,
            progress: progress, secondsRemaining: eta, isWaitingForWiFi: waiting, isStalled: stalled,
            isInstalled: { _ in installed }, now: now.addingTimeInterval(seconds)
        )
    }

    @Test func theCenterFollowsADownloadAndEndsItWhenItIsDone() {
        let center = LiveActivityCenter()
        report(center, downloading: false, at: 0)
        #expect(center.currentDownloadState == nil)

        report(center, downloading: true, progress: 0.10, at: 1)
        #expect(center.currentDownloadState?.fraction == 0.10)
        // Half a second later: not worth an update.
        report(center, downloading: true, progress: 0.11, at: 1.5)
        #expect(center.currentDownloadState?.fraction == 0.10)
        report(center, downloading: true, progress: 0.25, eta: 200, at: 5)
        #expect(center.currentDownloadState?.fraction == 0.25)
        #expect(center.currentDownloadState?.secondsRemaining == 180)
        // Off Wi-Fi: said at once.
        report(center, downloading: true, progress: 0.25, waiting: true, at: 5.2)
        #expect(center.currentDownloadState?.phase == .waitingForWiFi)

        report(center, downloading: false, installed: true, at: 60)
        #expect(center.currentDownloadState == nil)
        // Ended, and stays ended.
        report(center, downloading: false, installed: true, at: 61)
        #expect(center.currentDownloadState == nil)
    }

    @Test func aCancelledDownloadEndsTooAndTheNextOneStartsFresh() {
        let center = LiveActivityCenter()
        report(center, downloading: true, progress: 0.40, at: 0)
        report(center, downloading: false, installed: false, at: 2)
        #expect(center.currentDownloadState == nil)

        report(center, downloading: true, progress: 0.02, at: 3)
        #expect(center.currentDownloadState?.fraction == 0.02)
    }
}
