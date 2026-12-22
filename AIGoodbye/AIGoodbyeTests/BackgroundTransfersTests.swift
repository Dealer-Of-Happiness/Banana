//
//  BackgroundTransfersTests.swift
//  AIGoodbyeTests
//
//  A model download that outlives the app: what the app writes down about
//  the transfers it hands to the system, how it picks them up after a
//  relaunch without the network, and when a transfer that has stopped
//  moving is restarted.
//

import CryptoKit
import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct TransferLedgerTests {

    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-ledger-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("transfers.json")
    }

    private func record(_ identifier: String, repository: String = "mlx-community/Example-2B-4bit",
                        path: String = "model.safetensors", startedAt: Date = Date()) -> TransferRecord {
        TransferRecord(
            identifier: identifier,
            url: URL(string: "https://huggingface.co/\(repository)/resolve/main/\(path)")!,
            repository: repository, path: path, size: 1_000, sha256: nil, etag: "abc",
            commit: "0123", source: ModelPrefetcher.Source.huggingFace.rawValue, startedAt: startedAt
        )
    }

    @Test func whatIsWrittenDownSurvivesTheProcess() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let first = TransferLedger(file: file)
        first.note(record("session.a"))
        first.note(record("session.b", path: "config.json"))

        // A new ledger on the same file is what the next launch sees.
        let relaunched = TransferLedger(file: file)
        #expect(relaunched.records().map(\.identifier) == ["session.a", "session.b"])
        #expect(relaunched.record(identifier: "session.b")?.path == "config.json")
    }

    @Test func aTransferSeenThroughIsCrossedOut() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let ledger = TransferLedger(file: file)
        ledger.note(record("session.a"))
        ledger.note(record("session.b"))
        ledger.remove(identifier: "session.a")
        #expect(TransferLedger(file: file).records().map(\.identifier) == ["session.b"])
        // Removing what is not there changes nothing and does not throw.
        ledger.remove(identifier: "session.unknown")
        #expect(ledger.records().count == 1)
    }

    @Test func theSameSessionIsRecordedOnce() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let ledger = TransferLedger(file: file)
        ledger.note(record("session.a", path: "old.safetensors"))
        ledger.note(record("session.a", path: "new.safetensors"))
        #expect(ledger.records().count == 1)
        #expect(ledger.records().first?.path == "new.safetensors")
    }

    @Test func interruptedRepositoriesAreListedOnceOldestFirst() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let ledger = TransferLedger(file: file)
        let now = Date()
        ledger.note(record("s1", repository: "mlx-community/Later-4B", startedAt: now))
        ledger.note(record("s2", repository: "mlx-community/Earlier-2B", startedAt: now.addingTimeInterval(-600)))
        ledger.note(record("s3", repository: "mlx-community/earlier-2b", path: "config.json", startedAt: now.addingTimeInterval(-300)))
        #expect(ledger.interruptedRepositories == ["mlx-community/Earlier-2B", "mlx-community/Later-4B"])
        // Repository names are matched whatever their case.
        #expect(ledger.records(repository: "MLX-Community/EARLIER-2B").count == 2)
        ledger.removeAll(repository: "mlx-community/earlier-2B")
        #expect(ledger.interruptedRepositories == ["mlx-community/Later-4B"])
    }

    @Test func anUnreadableLedgerStartsEmptyInsteadOfFailing() throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        let ledger = TransferLedger(file: file)
        #expect(ledger.records().isEmpty)
        ledger.note(record("session.a"))
        #expect(TransferLedger(file: file).records().count == 1)
    }
}

@MainActor
struct BackgroundPickUpTests {

    private func tempDir(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aig-\(name)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The app was ended after the weights file had landed and before the
    /// record was crossed out. The next launch finds the file complete,
    /// checks it, writes its sidecar and crosses the record out, with no
    /// network involved at all.
    @Test func aFileThatLandedBeforeTheAppWasEndedIsTakenOverOffline() async throws {
        let repo = tempDir("repo")
        let ledgerFile = tempDir("ledger").appendingPathComponent("transfers.json")
        defer {
            try? FileManager.default.removeItem(at: repo)
            try? FileManager.default.removeItem(at: ledgerFile.deletingLastPathComponent())
        }
        let weights = Data(repeating: 7, count: 4_096)
        try weights.write(to: repo.appendingPathComponent("model.safetensors"))

        let hfId = "mlx-community/Example-PickUp-\(UUID().uuidString.prefix(6))"
        // An address nothing is listening on: if the pick-up tried the
        // network, this test would fail on it.
        let url = try #require(URL(string: "https://invalid.invalid/\(hfId)/resolve/main/model.safetensors"))
        let ledger = TransferLedger(file: ledgerFile)
        ledger.note(TransferRecord(
            identifier: FileDownload.sessionIdentifier(for: url), url: url, repository: hfId,
            path: "model.safetensors", size: Int64(weights.count), sha256: sha256(weights),
            etag: "etag-1", commit: "commit-1", source: ModelPrefetcher.Source.huggingFace.rawValue,
            startedAt: Date()
        ))

        let prefetcher = ModelPrefetcher()
        prefetcher.ledger = ledger
        let pickedUp = try await prefetcher.collectInterruptedTransfers(
            hfId: hfId, into: repo, pinned: nil, progress: { _, _ in }
        )
        #expect(pickedUp)
        #expect(ledger.records().isEmpty)
        let sidecar = ModelPrefetcher.metadataDirectory(in: repo).appendingPathComponent("model.safetensors.metadata")
        let contents = try String(contentsOf: sidecar, encoding: .utf8)
        #expect(contents.hasPrefix("commit-1\netag-1\n"))
    }

    @Test func nothingWrittenDownMeansNothingToPickUp() async throws {
        let repo = tempDir("repo")
        let ledgerFile = tempDir("ledger").appendingPathComponent("transfers.json")
        defer {
            try? FileManager.default.removeItem(at: repo)
            try? FileManager.default.removeItem(at: ledgerFile.deletingLastPathComponent())
        }
        let prefetcher = ModelPrefetcher()
        prefetcher.ledger = TransferLedger(file: ledgerFile)
        let pickedUp = try await prefetcher.collectInterruptedTransfers(
            hfId: "mlx-community/Example-None", into: repo, pinned: nil, progress: { _, _ in }
        )
        #expect(!pickedUp)
    }

    /// The bar comes back where the download was: the files already in
    /// place count, the one in transit does not, nor does a file that is
    /// there at the wrong size.
    @Test func filesInPlaceAreCountedForTheBar() throws {
        let repo = tempDir("repo")
        defer { try? FileManager.default.removeItem(at: repo) }
        try Data(repeating: 1, count: 100).write(to: repo.appendingPathComponent("config.json"))
        try Data(repeating: 2, count: 50).write(to: repo.appendingPathComponent("tokenizer.json"))
        try Data(repeating: 3, count: 10).write(to: repo.appendingPathComponent("model.safetensors"))
        let pinned = PinnedModelManifest(commit: "c", files: [
            PinnedModelFile(path: "config.json", size: 100, sha256: "x", etag: "e1"),
            PinnedModelFile(path: "tokenizer.json", size: 999, sha256: "x", etag: "e2"),
            PinnedModelFile(path: "model.safetensors", size: 10, sha256: "x", etag: "e3"),
            PinnedModelFile(path: "missing.json", size: 5, sha256: "x", etag: "e4"),
        ])
        #expect(ModelPrefetcher.bytesInPlace(pinned, in: repo, excluding: "model.safetensors") == 100)
        #expect(ModelPrefetcher.bytesInPlace(pinned, in: repo, excluding: "none") == 110)
        #expect(ModelPrefetcher.bytesInPlace(nil, in: repo, excluding: "none") == 0)
    }

    @Test func aFileThatCannotBeReadHasNoFingerprint() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("aig-missing-\(UUID().uuidString)")
        #expect(ModelPrefetcher.fingerprint(of: missing) == nil)
    }

    /// iOS's completion handler is called once, when the session reports
    /// its events delivered, and not again by the fallback that follows.
    @Test func theSystemHandlerIsCalledOnce() async {
        let identifier = "com.aigoodbye.test.\(UUID().uuidString)"
        let calls = CallCounter()
        // Nothing is remembered about a session iOS is not waiting on.
        BackgroundSessionEvents.markDelivered(identifier: identifier)
        #expect(!BackgroundSessionEvents.wasDelivered(identifier))

        BackgroundSessionEvents.hold({ calls.count += 1 }, for: identifier)
        #expect(BackgroundSessionEvents.isHolding(identifier))
        #expect(!BackgroundSessionEvents.wasDelivered(identifier))
        BackgroundSessionEvents.markDelivered(identifier: identifier)
        #expect(BackgroundSessionEvents.wasDelivered(identifier))
        BackgroundSessionEvents.finished(identifier: identifier)
        #expect(!BackgroundSessionEvents.wasDelivered(identifier))
        BackgroundSessionEvents.finished(identifier: identifier)
        #expect(!BackgroundSessionEvents.isHolding(identifier))
        // The handler runs on the main actor a turn later.
        for _ in 0..<20 where calls.count == 0 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(calls.count == 1)
    }
}

/// Counts on the main actor, where the handler is called.
@MainActor
private final class CallCounter {
    var count = 0
}

@MainActor
struct DownloadRecoveryTests {

    private func snapshot(
        idle: TimeInterval, online: Bool = true, parked: Bool = false,
        sinceChange: TimeInterval? = nil, changeHandled: Bool = false,
        restarts: Int = 0, sinceRestart: TimeInterval? = nil
    ) -> DownloadRecovery.Snapshot {
        DownloadRecovery.Snapshot(
            secondsWithoutProgress: idle, isOnline: online, isParkedForWiFi: parked,
            secondsSinceNetworkChange: sinceChange, networkChangeHandled: changeHandled,
            restartsWithoutProgress: restarts, secondsSinceLastRestart: sinceRestart
        )
    }

    @Test func aMovingDownloadIsLeftAlone() {
        #expect(DownloadRecovery.action(for: snapshot(idle: 2)) == .wait)
        #expect(DownloadRecovery.action(for: snapshot(idle: 60)) == .wait)
    }

    @Test func aStallOnAWorkingNetworkIsRestarted() {
        #expect(DownloadRecovery.action(for: snapshot(idle: 95)) == .restart(.stalled))
    }

    @Test func offlineOrParkedForWiFiIsNeverRestarted() {
        // The system is waiting for the network on purpose.
        #expect(DownloadRecovery.action(for: snapshot(idle: 900, online: false)) == .wait)
        #expect(DownloadRecovery.action(for: snapshot(idle: 900, parked: true)) == .wait)
        #expect(DownloadRecovery.action(for: snapshot(idle: 900, online: false, sinceChange: 600)) == .wait)
    }

    @Test func aNewNetworkThatCarriesNothingEarnsARestart() {
        // Another Wi-Fi 25 seconds ago, and no byte since.
        #expect(DownloadRecovery.action(for: snapshot(idle: 30, sinceChange: 25)) == .restart(.networkChanged))
        // Too soon after the change: the system may still pick it up.
        #expect(DownloadRecovery.action(for: snapshot(idle: 10, sinceChange: 8)) == .wait)
        // Bytes have arrived over the new network.
        #expect(DownloadRecovery.action(for: snapshot(idle: 3, sinceChange: 40)) == .wait)
        // That change already had its restart.
        #expect(DownloadRecovery.action(for: snapshot(idle: 30, sinceChange: 25, changeHandled: true)) == .wait)
    }

    @Test func eachFurtherRestartWaitsLonger() {
        // One restart made 100 seconds ago, nothing since: not yet.
        #expect(DownloadRecovery.action(for: snapshot(idle: 100, restarts: 1, sinceRestart: 100)) == .wait)
        #expect(DownloadRecovery.action(for: snapshot(idle: 200, restarts: 1, sinceRestart: 185)) == .restart(.stalled))
        #expect(DownloadRecovery.action(for: snapshot(idle: 300, restarts: 2, sinceRestart: 200)) == .wait)
        #expect(DownloadRecovery.action(for: snapshot(idle: 300, restarts: 2, sinceRestart: 275)) == .restart(.stalled))
    }

    @Test func afterThreeRestartsWithoutAByteTheAppStopsTrying() {
        #expect(DownloadRecovery.action(for: snapshot(idle: 3_600, restarts: 3, sinceRestart: 3_000)) == .wait)
        #expect(DownloadRecovery.action(for: snapshot(idle: 3_600, sinceChange: 3_000, restarts: 3)) == .wait)
    }
}
