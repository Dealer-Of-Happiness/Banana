//
//  ModelRowTests.swift
//  AIGoodbyeTests
//
//  The decisions behind the shared model row: which state a downloadable
//  model's row shows for what the engine and the disk report, how a
//  measured speed becomes a word, and what VoiceOver hears for a row.
//

import Testing
import Foundation
@testable import AIGoodbye

@MainActor
struct ModelRowTests {

    // MARK: Which state the row shows

    @Test func aModelTheDeviceCannotRunSaysSoWhateverIsOnDisk() {
        let snapshot = ModelDownloadSnapshot(
            fits: false, tooLargeReason: "Too large for this iPhone",
            isDownloaded: true, bytesOnDisk: 6_000_000_000, sizeBytes: 6_000_000_000
        )
        #expect(ModelRow.Status.resolve(snapshot) == .tooLarge(reason: "Too large for this iPhone"))
    }

    @Test func aModelBeingFetchedShowsItsProgressAndNote() {
        let snapshot = ModelDownloadSnapshot(
            isLoadingThisModel: true, isTransferring: true, progress: 0.4,
            figures: "720 MB of 1.8 GB", note: "Download stalled.", sizeBytes: 1_800_000_000
        )
        #expect(ModelRow.Status.resolve(snapshot)
            == .downloading(progress: 0.4, figures: "720 MB of 1.8 GB", note: "Download stalled."))
    }

    @Test func aModelBeingLoadedAfterItsDownloadIsPreparing() {
        let snapshot = ModelDownloadSnapshot(
            isDownloaded: true, isLoadingThisModel: true, isTransferring: false, isPreparing: true
        )
        #expect(ModelRow.Status.resolve(snapshot) == .preparing)
    }

    /// While bytes still arrive the row keeps its bar, even if the
    /// engine already calls the model "preparing".
    @Test func preparingWhileBytesArriveIsStillADownload() {
        let snapshot = ModelDownloadSnapshot(
            isLoadingThisModel: true, isTransferring: true, isPreparing: true, progress: 0.9
        )
        #expect(ModelRow.Status.resolve(snapshot) == .downloading(progress: 0.9, figures: nil, note: nil))
    }

    @Test func aCompleteModelIsInstalled() {
        let snapshot = ModelDownloadSnapshot(isDownloaded: true, bytesOnDisk: 1_800_000_000, sizeBytes: 1_800_000_000)
        #expect(ModelRow.Status.resolve(snapshot) == .installed)
    }

    @Test func whatAStoppedDownloadLeftBehindReadsAsPaused() {
        let snapshot = ModelDownloadSnapshot(
            bytesOnDisk: 450_000_000, sizeBytes: 1_800_000_000, partialFigures: "450 MB of 1.8 GB"
        )
        #expect(ModelRow.Status.resolve(snapshot) == .paused(progress: 0.25, figures: "450 MB of 1.8 GB"))
    }

    /// A few configuration files are not a download worth resuming.
    @Test func aFewSmallFilesAreNotAPausedDownload() {
        let snapshot = ModelDownloadSnapshot(bytesOnDisk: 40_000, sizeBytes: 1_800_000_000)
        #expect(ModelRow.Status.resolve(snapshot) == .notInstalled)
    }

    /// A partial download never reads as finished, whatever the catalog's
    /// size estimate says.
    @Test func aPausedDownloadNeverShowsAFullBar() {
        let snapshot = ModelDownloadSnapshot(bytesOnDisk: 2_000_000_000, sizeBytes: 1_800_000_000)
        guard case .paused(let progress, _) = ModelRow.Status.resolve(snapshot) else {
            Issue.record("expected a paused download")
            return
        }
        #expect(progress == 0.99)
    }

    @Test func nothingOnDiskIsNotInstalled() {
        #expect(ModelRow.Status.resolve(ModelDownloadSnapshot(sizeBytes: 1_800_000_000)) == .notInstalled)
    }

    // MARK: Speed in words

    @Test func speedBecomesAWordAroundReadingSpeed() {
        #expect(ModelSpeedVerdict.verdict(tokensPerSecond: 51) == .fast)
        #expect(ModelSpeedVerdict.verdict(tokensPerSecond: 18) == .fast)
        #expect(ModelSpeedVerdict.verdict(tokensPerSecond: 17.9) == .good)
        #expect(ModelSpeedVerdict.verdict(tokensPerSecond: 6) == .good)
        #expect(ModelSpeedVerdict.verdict(tokensPerSecond: 5.9) == .slow)
        #expect(ModelSpeedVerdict.verdict(tokensPerSecond: 0) == .slow)
    }

    @Test func theThreeVerdictsAreToldApartByShape() {
        let symbols = Set([ModelSpeedVerdict.fast, .good, .slow].map(\.symbol))
        #expect(symbols.count == 3)
    }

    // MARK: What VoiceOver hears

    @Test func theRowIsReadInOneBreathWithItsStateLast() {
        let row = ModelRow(
            name: "Qwen3.5 Vision 2B", guide: "A good everyday helper.",
            facts: ["1.8 GB", "Sees pictures"], status: .installed, isSelected: true, isRecommended: true
        )
        let label = row.spokenLabel
        #expect(label.hasPrefix("Qwen3.5 Vision 2B, "))
        #expect(label.contains("A good everyday helper."))
        #expect(label.contains("1.8 GB, Sees pictures"))
        // The state after the facts, the selection last.
        let facts = label.range(of: "Sees pictures")
        let state = label.range(of: L10n.text("Downloaded"))
        let selected = label.range(of: L10n.text("Currently selected"))
        #expect(facts != nil && state != nil && selected != nil)
        if let facts, let state, let selected {
            #expect(facts.upperBound <= state.lowerBound)
            #expect(state.upperBound <= selected.lowerBound)
        }
    }

    @Test func aModelThatIsTooLargeSaysWhy() {
        let row = ModelRow(
            name: "Qwen3.5 Vision 9B Pro", guide: "Thorough.", facts: ["6 GB"],
            status: .tooLarge(reason: "Too large for this iPhone · About 7 GB RAM while active")
        )
        #expect(row.spokenLabel.contains("Too large for this iPhone · About 7 GB RAM while active"))
        #expect(!row.spokenLabel.contains(L10n.text("Currently selected")))
    }

    @Test func aModelOnAnotherDeviceNamesTheDeviceAndWhetherItIsThere() {
        let there = ModelRow.spokenStatus(.onAnotherDevice(deviceName: "Studio Mac", isConnected: true))
        let gone = ModelRow.spokenStatus(.onAnotherDevice(deviceName: "Studio Mac", isConnected: false))
        #expect(there.joined().contains("Studio Mac"))
        #expect(gone.joined().contains("Studio Mac"))
        #expect(there != gone)
    }

    @Test func aBuiltInModelIsNotCalledDownloaded() {
        #expect(ModelRow.spokenStatus(.builtIn).isEmpty)
    }

    // MARK: From the catalog

    @Test func factsAreWordsNotGlyphs() {
        let facts = ModelRow.facts(for: .qwen35_2B)
        #expect(facts.first == AIModel.qwen35_2B.size)
        #expect(facts.contains(L10n.text("Sees pictures")))
        let builtIn = ModelRow.facts(for: .appleIntelligence)
        #expect(!builtIn.contains(L10n.text("Sees pictures")))
    }

    @Test func detailsCarryTheDescriptionTheGuideAndTheMemory() {
        let model = AIModel.qwen35_2B
        let details = ModelRow.details(for: model)
        #expect(details.contains(model.fullDescription))
        #expect(details.contains(model.guideGoodAt))
        #expect(details.contains(model.guideNotFor))
        #expect(details.last == model.memoryRequired)
    }
}
