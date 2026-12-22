//
//  BackgroundTransfers.swift
//  AIGoodbye
//
//  What the system is still downloading for the app after the app is gone.
//
//  A model file travels on a background URLSession, which outlives the
//  process: the phone is locked, iOS ends the suspended app to free memory,
//  and the system carries on with the 1.8 GB weights file alone. Up to 3.6
//  nothing ever came back for it. The finished file sat in the system's
//  temporary storage until the user opened the app and tapped Download a
//  second time, and until then the picker said "Not downloaded" for a model
//  that was, in fact, on the phone.
//
//  Three small pieces fix that:
//  - `TransferLedger` writes down, on disk, every file transfer the app has
//    handed to the system, with everything needed to finish the job without
//    the network: where the file goes, how big it must be, what it must
//    hash to. A record is removed when its transfer ends in this process,
//    so what is left after a launch is exactly what the app was torn away
//    from.
//  - `BackgroundSessionEvents` keeps the completion handler iOS passes to
//    `application(_:handleEventsForBackgroundURLSession:completionHandler:)`
//    until the session's delegate has taken delivery of the file.
//  - `DownloadRecovery` decides when a transfer that has stopped moving
//    should be restarted from its resume data (see `MLXService`).
//

import Foundation
import os

// MARK: - Ledger

/// One file the system is transferring for a model download.
nonisolated struct TransferRecord: Codable, Equatable, Sendable {
    /// The background session that carries it (`FileDownload.sessionIdentifier`).
    var identifier: String
    var url: URL
    /// The model's repository, "mlx-community/Qwen3.5-2B-4bit".
    var repository: String
    /// The file's path inside the model's folder.
    var path: String
    /// Bytes the finished file must have; 0 when the listing did not say.
    var size: Int64
    /// What a built-in model's file must hash to; nil for a model the user added.
    var sha256: String?
    /// For the metadata sidecar the library's loader looks for.
    var etag: String?
    var commit: String?
    /// `ModelPrefetcher.Source` as its raw value.
    var source: String
    var startedAt: Date
}

/// The transfers handed to the system and not yet seen through, on disk.
///
/// A class with a lock rather than an actor: records are written from the
/// download's task and removed from wherever that task ends, and neither
/// place should have to wait for the other.
nonisolated final class TransferLedger: @unchecked Sendable {
    static let shared = TransferLedger(file: TransferLedger.defaultFile)

    private static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Downloads")

    private let file: URL
    private let lock = NSLock()
    private var cache: [TransferRecord]?

    init(file: URL) {
        self.file = file
    }

    /// Beside the app's other state, not in the model folder: a delete of
    /// the model removes that folder, and the ledger must still know which
    /// sessions to tear down.
    static var defaultFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AiGoodbyeDownloads", isDirectory: true)
            .appendingPathComponent("transfers.json")
    }

    /// Adds a transfer, or replaces the record of the same session.
    func note(_ record: TransferRecord) {
        mutate { records in
            records.removeAll { $0.identifier == record.identifier }
            records.append(record)
        }
    }

    func remove(identifier: String) {
        mutate { $0.removeAll { $0.identifier == identifier } }
    }

    func removeAll(repository: String) {
        let wanted = repository.lowercased()
        mutate { $0.removeAll { $0.repository.lowercased() == wanted } }
    }

    func records() -> [TransferRecord] {
        lock.lock()
        defer { lock.unlock() }
        return load()
    }

    func records(repository: String) -> [TransferRecord] {
        let wanted = repository.lowercased()
        return records().filter { $0.repository.lowercased() == wanted }
    }

    func record(identifier: String) -> TransferRecord? {
        records().first { $0.identifier == identifier }
    }

    /// The repositories with a transfer the app never saw the end of, the
    /// one started first leading.
    var interruptedRepositories: [String] {
        var seen = Set<String>()
        return records().sorted { $0.startedAt < $1.startedAt }.compactMap { record in
            seen.insert(record.repository.lowercased()).inserted ? record.repository : nil
        }
    }

    // MARK: Storage

    private func mutate(_ change: (inout [TransferRecord]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var records = load()
        let before = records
        change(&records)
        guard records != before else { return }
        cache = records
        save(records)
    }

    /// Call with the lock held.
    private func load() -> [TransferRecord] {
        if let cache { return cache }
        var records: [TransferRecord] = []
        if let data = FileManager.default.contents(atPath: file.path) {
            do {
                records = try JSONDecoder().decode([TransferRecord].self, from: data)
            } catch {
                // An unreadable ledger only costs the pick-up of a transfer
                // from a previous life; the next Download tap still adopts it.
                Self.log.error("Transfer ledger unreadable, starting empty: \(error.localizedDescription, privacy: .public)")
            }
        }
        cache = records
        return records
    }

    /// Call with the lock held.
    private func save(_ records: [TransferRecord]) {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try JSONEncoder().encode(records).write(to: file, options: .atomic)
        } catch {
            Self.log.error("Transfer ledger not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - System completion handlers

/// Holds what iOS hands to the app delegate when it wakes or relaunches the
/// app for a finished background transfer, until the file has been taken
/// over. The system takes its snapshot and suspends the app again the
/// moment the handler is called, so calling it early would cut the move
/// and the checksum short.
nonisolated enum BackgroundSessionEvents {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: @MainActor @Sendable () -> Void] = [:]
    nonisolated(unsafe) private static var delivered = Set<String>()

    /// The session's delegate has been handed everything the system had
    /// queued for it: the finished file is in the app's hands.
    static func markDelivered(identifier: String) {
        lock.lock()
        // Only worth remembering while iOS is waiting on this session.
        if handlers[identifier] != nil { delivered.insert(identifier) }
        lock.unlock()
    }

    static func wasDelivered(_ identifier: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return delivered.contains(identifier)
    }

    static func hold(_ handler: @escaping @MainActor @Sendable () -> Void, for identifier: String) {
        lock.lock()
        handlers[identifier] = handler
        lock.unlock()
    }

    /// Calls and forgets the handler for `identifier`, if one is held.
    /// Safe to call more than once and from any thread.
    static func finished(identifier: String) {
        lock.lock()
        let handler = handlers.removeValue(forKey: identifier)
        delivered.remove(identifier)
        lock.unlock()
        guard let handler else { return }
        Task { @MainActor in handler() }
    }

    /// Whether a handler is waiting for `identifier`. For the tests.
    static func isHolding(_ identifier: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return handlers[identifier] != nil
    }
}

// MARK: - Recovery

/// When to restart a download that has stopped moving.
///
/// The system retries a background transfer by itself in most cases, but
/// not in all: after a switch from one Wi-Fi network to another, or when a
/// CDN connection goes quiet without closing, the bar simply froze at 43%
/// until the user stopped and started the download by hand. Restarting
/// costs nothing here, because the transfer continues from its resume data.
nonisolated enum DownloadRecovery {

    struct Snapshot: Equatable, Sendable {
        /// Seconds since the last byte arrived.
        var secondsWithoutProgress: TimeInterval
        var isOnline: Bool
        /// Wi-Fi only is on and the device is on cellular: the system is
        /// waiting on purpose.
        var isParkedForWiFi: Bool
        /// Seconds since the network path last changed (another Wi-Fi,
        /// Wi-Fi to cellular, back online); nil when it has not changed
        /// during this download.
        var secondsSinceNetworkChange: TimeInterval?
        /// The last network change already earned its restart.
        var networkChangeHandled: Bool
        /// Restarts made since bytes last moved.
        var restartsWithoutProgress: Int
        var secondsSinceLastRestart: TimeInterval?
    }

    enum Reason: String, Equatable, Sendable {
        case networkChanged
        case stalled
    }

    enum Action: Equatable, Sendable {
        case wait
        case restart(Reason)
    }

    /// How long nothing may move before a transfer counts as stuck.
    static let stallSeconds: TimeInterval = 90
    /// How long a changed network gets to carry the transfer on by itself.
    static let settleSeconds: TimeInterval = 20
    /// Restarts without a single new byte before the app stops trying and
    /// leaves the "stalled" note to say so.
    static let maxRestarts = 3

    static func action(for snapshot: Snapshot) -> Action {
        // Offline, or parked for Wi-Fi: the system is waiting for the
        // network and resumes by itself when it is back. A restart would
        // only throw the wait away.
        guard snapshot.isOnline, !snapshot.isParkedForWiFi else { return .wait }
        guard snapshot.restartsWithoutProgress < maxRestarts else { return .wait }

        // A new network, and nothing has arrived over it: the old
        // connection is dead and the system has not noticed.
        if let sinceChange = snapshot.secondsSinceNetworkChange, !snapshot.networkChangeHandled,
           sinceChange >= settleSeconds, snapshot.secondsWithoutProgress >= sinceChange {
            return .restart(.networkChanged)
        }

        // Online and silent for a long time. Each further try waits longer,
        // so a server that is really down is not hammered.
        let patience = stallSeconds * Double(snapshot.restartsWithoutProgress + 1)
        if snapshot.secondsWithoutProgress >= stallSeconds,
           (snapshot.secondsSinceLastRestart ?? .infinity) >= patience {
            return .restart(.stalled)
        }
        return .wait
    }
}
