//
//  DeviceLinkTestSupport.swift
//  AIGoodbyeTests
//
//  Two devices in one process: a line between them that can be cut,
//  listened to and tampered with, an engine that says what it is told to,
//  and a rig that sets up a serving and an asking side the way the app
//  does, minus Bonjour and sockets.
//

import Foundation
import CryptoKit
import Network
import Testing
import UIKit
@testable import AIGoodbye

// MARK: - A line in memory

/// One end of a line. What is sent arrives at the other end as bytes, so
/// the real framing code cuts it into frames again.
final class DeviceLinkPipe: DeviceLinkTransport, @unchecked Sendable {

    private let lock = NSLock()
    private var framer = DeviceLinkFramer()
    private var waiter: CheckedContinuation<Void, Never>?
    private var hasNews = false
    private var isClosed = false
    private weak var other: DeviceLinkPipe?
    /// Keeps the far end alive as long as this one is.
    private var partner: DeviceLinkPipe?

    /// What happens to each frame on its way out: by default it passes.
    /// Return it twice to replay it, changed to tamper with it, or not at
    /// all to lose it.
    private var rewrite: (@Sendable (Data) -> [Data])?
    private var sent: [Data] = []

    static func pair() -> (DeviceLinkPipe, DeviceLinkPipe) {
        let near = DeviceLinkPipe()
        let far = DeviceLinkPipe()
        near.other = far
        far.other = near
        near.partner = far
        return (near, far)
    }

    func setRewrite(_ rewrite: (@Sendable (Data) -> [Data])?) {
        lock.withLock { self.rewrite = rewrite }
    }

    /// Every frame this end has sent, as it was handed over.
    var sentFrames: [Data] { lock.withLock { sent } }

    func send(_ payload: Data) async throws {
        let (closed, frames) = lock.withLock { () -> (Bool, [Data]) in
            sent.append(payload)
            return (isClosed, rewrite?(payload) ?? [payload])
        }
        guard !closed, let other else { throw DeviceLinkError.closed }
        for frame in frames {
            other.arrive(DeviceLinkFramer.frame(frame))
        }
    }

    /// Bytes arriving at this end, as if the other had sent them.
    func arrive(_ bytes: Data) {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            framer.append(bytes)
            hasNews = true
            defer { waiter = nil }
            return waiter
        }
        waiting?.resume()
    }

    func receive(limit: Int) async throws -> Data {
        while true {
            let frame = try lock.withLock { () -> Data? in
                if let frame = try framer.next(limit: limit) { return frame }
                if isClosed { throw DeviceLinkError.closed }
                return nil
            }
            if let frame { return frame }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let goOn = lock.withLock { () -> Bool in
                    if hasNews || isClosed {
                        hasNews = false
                        return true
                    }
                    waiter = continuation
                    return false
                }
                if goOn { continuation.resume() }
            }
        }
    }

    func close() {
        shut()
        other?.shut()
    }

    private func shut() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            isClosed = true
            defer { waiter = nil }
            return waiter
        }
        waiting?.resume()
    }

    var closed: Bool { lock.withLock { isClosed } }
}

/// The lines a rig has opened, newest last.
final class DeviceLinkWire: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [(asking: DeviceLinkPipe, serving: DeviceLinkPipe)] = []

    func add(asking: DeviceLinkPipe, serving: DeviceLinkPipe) {
        lock.withLock { lines.append((asking, serving)) }
    }

    var count: Int { lock.withLock { lines.count } }

    var latest: (asking: DeviceLinkPipe, serving: DeviceLinkPipe)? { lock.withLock { lines.last } }

    /// The network goes away under the newest connection.
    func cut() {
        latest?.asking.close()
    }
}

// MARK: - An engine that says what it is told to

@MainActor
final class FakeLinkEngine: DeviceLinkEngine {

    var models = [
        DeviceLinkModelInfo(
            id: "big-model", name: "Big Model 27B", sizeBytes: 17_000_000_000, supportsVision: true, contextWindow: 16_384),
    ]
    /// What `linkRefusal` answers for an offered model.
    var refusal: DeviceLinkFailureCode?
    /// The answer, piece by piece.
    var pieces = ["Lindau ", "lies ", "on ", "Lake ", "Constance."]
    /// When set, these are sent as they are instead: the whole text so
    /// far each time, which may also shrink.
    var snapshots: [String]?
    var pause: Duration = .milliseconds(10)
    /// Give up with this code after so many pieces.
    var failure: (after: Int, code: DeviceLinkFailureCode)?
    var linkLastAnswerReachedLimit = false

    private(set) var requests: [DeviceLinkRequest] = []
    private(set) var owners: [String] = []
    /// Answers that were stopped before their last piece.
    private(set) var stoppedEarly = 0
    private(set) var finished = 0
    private(set) var endedSessions: [String] = []
    /// The session this engine holds, as the real one holds one at a time.
    var heldSession: String?

    func linkOfferedModels() -> [DeviceLinkModelInfo] { models }

    func linkRefusal(for request: DeviceLinkRequest) -> DeviceLinkFailureCode? {
        guard models.contains(where: { $0.id == request.modelId }) else { return .modelUnavailable }
        return refusal
    }

    func linkAnswer(_ request: DeviceLinkRequest, owner: String) -> AsyncThrowingStream<String, Error> {
        requests.append(request)
        owners.append(owner)
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                if request.oneShot != nil {
                    continuation.yield("A summary of the earlier turns.")
                    continuation.finish()
                    return
                }
                if request.seed != nil {
                    self.heldSession = owner
                } else if self.heldSession != owner {
                    continuation.finish(throwing: DeviceLinkFailure(code: .sessionExpired))
                    return
                }
                var text = ""
                let steps = self.snapshots ?? self.pieces
                for (index, step) in steps.enumerated() {
                    try? await Task.sleep(for: self.pause)
                    if Task.isCancelled {
                        self.stoppedEarly += 1
                        continuation.finish()
                        return
                    }
                    if let failure = self.failure, index == failure.after {
                        continuation.finish(throwing: DeviceLinkFailure(code: failure.code))
                        return
                    }
                    text = self.snapshots == nil ? text + step : step
                    continuation.yield(text)
                }
                self.finished += 1
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func linkEndSession(ownerPrefix: String) {
        endedSessions.append(ownerPrefix)
        if heldSession?.hasPrefix(ownerPrefix) == true { heldSession = nil }
    }

    var fullAnswer: String { snapshots?.last ?? pieces.joined() }
}

// MARK: - Two devices

@MainActor
final class DeviceLinkRig {

    let servingStore: DeviceLinkStore
    let askingStore: DeviceLinkStore
    let servingRecord: NetworkAudit
    let askingRecord: NetworkAudit
    let server: DeviceLinkServer
    let client: DeviceLinkClient
    let engine = FakeLinkEngine()
    let wire = DeviceLinkWire()
    let device: DeviceLinkNearbyDevice

    private let suites: [String]

    init(servingName: String = "Mac in Lindau", askingName: String = "Mara's iPhone") {
        let servingSuite = "devicelink-serving-\(UUID().uuidString)"
        let askingSuite = "devicelink-asking-\(UUID().uuidString)"
        suites = [servingSuite, askingSuite]
        let servingDefaults = UserDefaults(suiteName: servingSuite)!
        let askingDefaults = UserDefaults(suiteName: askingSuite)!

        servingStore = DeviceLinkStore(defaults: servingDefaults, keys: DeviceLinkMemoryKeys())
        servingStore.deviceName = servingName
        askingStore = DeviceLinkStore(defaults: askingDefaults, keys: DeviceLinkMemoryKeys())
        askingStore.deviceName = askingName
        servingRecord = NetworkAudit(file: nil, defaults: servingDefaults)
        askingRecord = NetworkAudit(file: nil, defaults: askingDefaults)

        let server = DeviceLinkServer(store: servingStore, audit: DeviceLinkAudit(record: servingRecord), listens: false)
        server.engine = engine
        server.start()
        self.server = server

        let wire = self.wire
        client = DeviceLinkClient(
            store: askingStore, audit: DeviceLinkAudit(record: askingRecord),
            connector: { _ in
                let (asking, serving) = DeviceLinkPipe.pair()
                wire.add(asking: asking, serving: serving)
                await server.adopt(serving)
                return asking
            },
            browses: false)
        client.start()

        device = DeviceLinkNearbyDevice(
            name: servingName, tag: DeviceLinkCrypto.tag(forDeviceId: servingStore.deviceId),
            endpoint: .hostPort(host: "127.0.0.1", port: 9))
        client.found([device])
    }

    deinit {
        for suite in suites {
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    /// Pairs the two with the code the serving side shows.
    @discardableResult
    func pair() async throws -> DeviceLinkPeer {
        server.beginPairing()
        let code = try #require(server.pairingCode)
        let peer = try await client.pair(with: device, code: code)
        // The serving side's first message carries what it offers.
        _ = await eventually { !(self.askingStore.peer(id: peer.id)?.models.isEmpty ?? true) }
        return askingStore.peer(id: peer.id) ?? peer
    }

    /// The first model the paired serving device offers.
    func remoteModel() throws -> AIModel {
        let peer = try #require(client.servingPeers.first)
        return try #require(client.models(of: peer).first)
    }

    /// Asks and collects every snapshot until the answer ends.
    func ask(_ prompt: String, model: AIModel, image: UIImage? = nil) async throws -> [String] {
        var snapshots: [String] = []
        for try await snapshot in client.respondStream(
            model: model, prompt: prompt, image: image, blocksCJK: false, blocksCyrillic: false) {
            if snapshots.last != snapshot { snapshots.append(snapshot) }
        }
        return snapshots
    }
}

/// Waits for something another task does, without sleeping longer than
/// it takes.
@MainActor
func eventually(timeout: Duration = .seconds(5), _ condition: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
