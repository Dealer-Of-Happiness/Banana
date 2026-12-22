//
//  SyncTestSupport.swift
//  AIGoodbyeTests
//
//  For the sync tests: a plain folder as "iCloud Drive" that can be taken
//  offline or made to fail partway, a dictionary as "iCloud Keychain", and
//  a device with its own stores, its own connection to the folder and its
//  own clock.
//

import CryptoKit
import Foundation
import Testing
@testable import AIGoodbye

/// One device's connection to the shared folder. Each device has its own,
/// so one can be offline while the other is not.
actor TestCloud: SyncTransport {
    let folder: URL
    private let inner: LocalFolderTransport
    private var offline = false
    private var writesLeft: Int?
    private(set) var writes = 0

    init(folder: URL) {
        self.folder = folder
        inner = LocalFolderTransport(folder: folder)
    }

    func setOffline(_ value: Bool) { offline = value }

    /// Let this many more writes through, then fail every one after
    /// (nil: never fail).
    func failAfter(writes count: Int?) { writesLeft = count }

    func list() async throws -> [SyncRemoteFile] {
        guard !offline else { throw SyncTransportError.unavailable }
        return try await inner.list()
    }

    func read(_ name: String) async throws -> Data {
        guard !offline else { throw SyncTransportError.unavailable }
        return try await inner.read(name)
    }

    @discardableResult
    func write(_ data: Data, to name: String) async throws -> String {
        guard !offline else { throw SyncTransportError.unavailable }
        if let left = writesLeft {
            guard left > 0 else { throw SyncTransportError.failed("the connection dropped") }
            writesLeft = left - 1
        }
        writes += 1
        return try await inner.write(data, to: name)
    }

    func delete(_ name: String) async throws {
        guard !offline else { throw SyncTransportError.unavailable }
        try await inner.delete(name)
    }
}

/// Stands in for the iCloud Keychain. Two devices that share one instance
/// have the key the moment the first has made it; two instances are two
/// keychains the key has not travelled between yet.
final class MemoryKeychain: SyncKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: SymmetricKey] = [:]
    /// Makes saving fail, as a locked or full Keychain would.
    var refusesToSave = false

    func key(id: String) -> SymmetricKey? {
        lock.lock()
        defer { lock.unlock() }
        return keys[id]
    }

    func save(_ key: SyncKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !refusesToSave else { return false }
        keys[key.id] = key.key
        return true
    }

    func delete(id: String) {
        lock.lock()
        defer { lock.unlock() }
        keys[id] = nil
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return keys.count
    }

    /// The Keychain catches up: every key of this one arrives in `other`.
    func deliver(to other: MemoryKeychain) {
        lock.lock()
        let all = keys
        lock.unlock()
        for (id, key) in all { _ = other.save(SyncKey(id: id, key: key)) }
    }
}

/// A device's clock, which a test can set wrong.
@MainActor
final class TestClock {
    var offset: TimeInterval = 0
    func now() -> Date { Date().addingTimeInterval(offset) }
}

/// A device that syncs: its stores, its connection, its keychain, its
/// engine.
@MainActor
final class SyncDevice {
    let device: DeviceHarness
    let cloud: TestCloud
    let keychain: MemoryKeychain
    let clock = TestClock()
    private(set) var engine: SyncEngine

    init(folder: URL, keychain: MemoryKeychain) async {
        device = await DeviceHarness()
        cloud = TestCloud(folder: folder)
        self.keychain = keychain
        let clock = clock
        engine = SyncEngine(
            stores: device.stores, transport: cloud, keys: keychain,
            stateDirectory: device.fileURL("sync-state"), now: { clock.now() })
    }

    /// The app was closed and opened again: a new engine on the same
    /// state.
    func relaunch() {
        let clock = clock
        engine = SyncEngine(
            stores: device.stores, transport: cloud, keys: keychain,
            stateDirectory: device.fileURL("sync-state"), now: { clock.now() })
    }

    @discardableResult
    func sync(fullScan: Bool = false) async -> SyncEngine.Outcome {
        await engine.syncOnce(fullScan: fullScan)
    }

    /// A pass that must go through; what it did.
    @discardableResult
    func pass(fullScan: Bool = false, sourceLocation: SourceLocation = #_sourceLocation) async -> SyncEngine.Report {
        let outcome = await engine.syncOnce(fullScan: fullScan)
        guard case .synced(let report) = outcome else {
            Issue.record("expected a finished pass, got \(outcome)", sourceLocation: sourceLocation)
            return SyncEngine.Report()
        }
        return report
    }

    var snapshot: DeviceSnapshot { device.snapshot().synced }
}

/// A folder and the devices that sync through it.
@MainActor
final class SyncWorld {
    let folder: URL
    let keychain = MemoryKeychain()
    private(set) var devices: [SyncDevice] = []

    init() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-cloud-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// A device whose keychain is the shared one, or one of its own.
    func addDevice(keychain own: MemoryKeychain? = nil) async -> SyncDevice {
        let device = await SyncDevice(folder: folder, keychain: own ?? keychain)
        devices.append(device)
        return device
    }

    func cleanUp() {
        devices.forEach { $0.device.cleanUp() }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Names of the files in the folder.
    var fileNames: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
    }

    var recordFiles: [String] { fileNames.filter { $0.hasSuffix(SyncEnvelope.recordSuffix) } }
    var attachmentFiles: [String] { fileNames.filter { $0.hasSuffix(SyncEnvelope.fileSuffix) } }

    func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    /// Let every device sync until none has anything left to do. Fails the
    /// test if they never settle.
    func settle(sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<8 {
            var changed = false
            for device in devices {
                if await device.pass(sourceLocation: sourceLocation).changedSomething { changed = true }
            }
            if !changed { return }
        }
        Issue.record("the devices did not settle", sourceLocation: sourceLocation)
    }
}

/// Runs `body` with a fresh folder and removes everything afterwards.
@MainActor
func withSyncWorld(_ body: (SyncWorld) async throws -> Void) async rethrows {
    let world = SyncWorld()
    defer { world.cleanUp() }
    try await body(world)
}
