//
//  DeviceLinkClient.swift
//  AIGoodbye
//
//  The asking side of the link: "Use models from my other devices". Off
//  until the user switches it on in Devices.
//
//  A model on a paired device appears in the model picker. When it is
//  chosen, the chat on this device works as always (its own memory,
//  documents, the answers the app gives itself) and only the generation
//  goes over the link: this device assembles the whole prompt, sends it,
//  and shows the text as it comes back.
//
//  What the other device is sent for an answer: the system prompt this
//  device built, the turns of this chat, the question, and a picture if
//  one is attached. It is asked to keep the session in memory between
//  turns so it need not read the chat again each time; when it no longer
//  has it, it says so and is sent the chat again.
//
//  If the link drops in the middle of an answer, what has arrived stays,
//  and `interruption` says so, for the chat to offer a model on this
//  device instead.
//

import Foundation
import CryptoKit
import Combine
import Network
import UIKit

@MainActor
final class DeviceLinkClient: ObservableObject {

    enum Reach: Equatable {
        case connected
        case connecting
        /// Paired, but not found on the network right now.
        case away
    }

    /// An answer from another device that did not arrive, or not all of it.
    struct Interruption: Equatable {
        var deviceName: String
        var message: String
        /// Part of the answer had arrived and is kept in the chat.
        var keptPartialAnswer: Bool
    }

    /// Opens the bytes to a device found on the network.
    typealias Connector = @Sendable (DeviceLinkNearbyDevice) async throws -> any DeviceLinkTransport

    /// Serving devices on the local network right now, paired or not.
    @Published private(set) var nearby: [DeviceLinkNearbyDevice] = []
    @Published private(set) var reach: [String: Reach] = [:]
    /// The device an answer is arriving from, while it does.
    @Published private(set) var answeringDeviceName: String?
    @Published var interruption: Interruption?
    @Published private(set) var isOn = false
    /// iOS was told not to let AiGoodbye use the local network: nothing
    /// can be found until that is changed in the Settings app.
    @Published private(set) var isDeniedLocalNetwork = false

    private let store: DeviceLinkStore
    private let audit: DeviceLinkAudit?
    private let browser: DeviceLinkBrowser?
    private let connector: Connector

    // MARK: Connections

    fileprivate enum Event: Sendable {
        case started
        case working
        case append(String)
        case replace(String)
        case finished(reachedLimit: Bool)
        case failed(DeviceLinkFailureCode)
    }

    private final class Link {
        let peerId: String
        let channel: DeviceLinkChannel
        var reader: Task<Void, Never>?
        var watchdog: Task<Void, Never>?
        var nextRequestId: UInt64 = 1
        var waiting: [UInt64: AsyncThrowingStream<Event, Error>.Continuation] = [:]
        var lastWord: [UInt64: ContinuousClock.Instant] = [:]
        /// When the other device last said anything at all.
        var lastHeard = ContinuousClock.now
        var pings: [UInt64: CheckedContinuation<Bool, Never>] = [:]
        var auditId: UUID?

        init(peerId: String, channel: DeviceLinkChannel) {
            self.peerId = peerId
            self.channel = channel
        }

        func takeId() -> UInt64 {
            defer { nextRequestId += 1 }
            return nextRequestId
        }

        func deliver(_ event: Event, to id: UInt64, last: Bool = false) {
            lastWord[id] = ContinuousClock.now
            waiting[id]?.yield(event)
            if last { forget(id) }
        }

        func forget(_ id: UInt64) {
            waiting[id]?.finish()
            waiting[id] = nil
            lastWord[id] = nil
        }
    }

    private var links: [String: Link] = [:]
    private var connecting: [String: Task<Link, Error>] = [:]
    private var lastAttempt: [String: Date] = [:]
    /// Codes the other device answered with "wrong code". A code is never
    /// sent twice after that (see the top of `DeviceLinkCrypto.swift`).
    private var refusedCodes: [String: Date] = [:]

    // MARK: The session of the chat on screen

    private struct Session {
        var id = UUID().uuidString
        var modelId: String
        var seed: DeviceLinkSeed
        /// Turns answered since the seed, for when it has to be sent again.
        var turns: [DeviceLinkTurn] = []
        var needsSeed = true

        var fullSeed: DeviceLinkSeed {
            DeviceLinkSeed(instructions: seed.instructions, history: seed.history + turns)
        }
    }

    private var session: Session?

    /// Whether the last answer from another device ended because that
    /// device's model reached its length limit (the counterpart of
    /// `MLXService.lastAnswerReachedLimit`).
    private(set) var lastAnswerReachedLimit = false

    /// See `DeviceLinkProtocol.idleBeforePing` and `pingTimeout`. The
    /// tests shorten them.
    var idleBeforePing = DeviceLinkProtocol.idleBeforePing
    var pingTimeout = DeviceLinkProtocol.pingTimeout

    // MARK: Init

    /// - Parameters:
    ///   - connector: how the bytes to a device are opened; the tests
    ///     pass one that joins two ends in memory.
    ///   - browses: false in the tests, which say what is nearby.
    init(
        store: DeviceLinkStore, audit: DeviceLinkAudit? = nil,
        connector: @escaping Connector = DeviceLinkClient.socketConnector, browses: Bool = true
    ) {
        self.store = store
        self.audit = audit
        self.connector = connector
        browser = browses ? DeviceLinkBrowser() : nil
    }

    nonisolated static let socketConnector: Connector = { device in
        let socket = DeviceLinkSocket(
            connection: NWConnection(to: device.endpoint, using: DeviceLinkSocket.parameters))
        try await DeviceLinkHandshake.withDeadline(
            seconds: DeviceLinkProtocol.connectTimeout, closing: socket
        ) { try await socket.start() }
        return socket
    }

    // MARK: Switching on and off

    func start() {
        guard !isOn else { return }
        isOn = true
        guard let browser else { return }
        browser.ownTag = DeviceLinkCrypto.tag(forDeviceId: store.deviceId)
        browser.onChange = { [weak self] devices in
            self?.found(devices)
        }
        browser.onDenied = { [weak self] denied in
            guard let self, self.isDeniedLocalNetwork != denied else { return }
            self.isDeniedLocalNetwork = denied
        }
        browser.start()
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        browser?.stop()
        nearby = []
        session = nil
        for (_, link) in links {
            link.channel.send(.bye)
            link.channel.close()
        }
    }

    /// After the app comes back to the front: what Bonjour reported
    /// before it was suspended may be stale.
    func refresh() {
        guard isOn, let browser else { return }
        browser.stop()
        browser.start()
        connectToPairedDevices()
    }

    #if DEBUG
    /// A serving device at a known address, with Bonjour left out of it:
    /// for the two-Simulator test on a Mac whose own Local Network
    /// setting keeps Simulator apps from finding each other.
    func useFixedDevice(_ device: DeviceLinkNearbyDevice) {
        browser?.stop()
        found([device])
    }
    #endif

    /// What is on the network, as the browser (or a test) reports it.
    func found(_ devices: [DeviceLinkNearbyDevice]) {
        nearby = devices
        connectToPairedDevices()
    }

    private func tag(of peer: DeviceLinkPeer) -> String {
        DeviceLinkCrypto.tag(forDeviceId: peer.deviceId)
    }

    /// Paired devices are connected to as soon as they are seen, so the
    /// picker shows what they offer now and the first question does not
    /// wait for a handshake.
    private func connectToPairedDevices() {
        guard isOn else { return }
        for peer in servingPeers where links[peer.id] == nil && connecting[peer.id] == nil {
            #if DEBUG
            if demoPeers.contains(peer.id) { continue }
            #endif
            let wanted = tag(of: peer)
            guard nearby.contains(where: { $0.tag == wanted }) else {
                reach[peer.id] = .away
                continue
            }
            if let last = lastAttempt[peer.id], Date().timeIntervalSince(last) < 8 { continue }
            lastAttempt[peer.id] = Date()
            Task { [weak self] in
                // Harmless `try?`: a device that cannot be reached now is
                // tried again when it is seen again, or when it is asked.
                _ = try? await self?.link(to: peer)
            }
        }
    }

    // MARK: Paired devices and their models

    #if DEBUG
    /// Store screenshots (DemoContent, AIG_DEMO_MAC=1): the sample Mac is
    /// listed as connected, and no connection to it is tried, so the
    /// model list can be photographed as it is beside a paired Mac.
    private var demoPeers: Set<String> = []

    func showAsConnectedForDemo(_ peerId: String) {
        demoPeers.insert(peerId)
        reach[peerId] = .connected
    }
    #endif

    /// The devices that answer for this one.
    var servingPeers: [DeviceLinkPeer] {
        store.peers.filter { $0.role == .serves }
    }

    /// Nearby devices that are not paired yet, for "Pair a device".
    var unpairedNearby: [DeviceLinkNearbyDevice] {
        let known = Set(servingPeers.map(tag(of:)))
        return nearby.filter { device in device.tag.map { !known.contains($0) } ?? true }
    }

    /// A constant, read by the two functions below from any thread.
    nonisolated static let idPrefix = "link:"

    nonisolated static func modelId(peerId: String, remoteId: String) -> String {
        idPrefix + peerId + ":" + remoteId
    }

    nonisolated static func parse(_ id: String) -> (peerId: String, modelId: String)? {
        guard id.hasPrefix(idPrefix) else { return nil }
        let rest = id.dropFirst(idPrefix.count)
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        return (String(rest[..<colon]), String(rest[rest.index(after: colon)...]))
    }

    /// A model on another device, as the rest of the app knows models.
    static func model(for info: DeviceLinkModelInfo, peer: DeviceLinkPeer) -> AIModel {
        AIModel(
            id: modelId(peerId: peer.id, remoteId: info.id),
            // The device is part of the name: it is what the chat's
            // header shows and what is kept with each answer.
            name: "\(String(info.name.prefix(60))) · \(peer.name)",
            shortDescription: L10n.text("Runs on \(peer.name), over your local network"),
            fullDescription: ScreenTruth.modelRunsOn(peer.name),
            size: AIModel.formattedBytes(max(0, info.sizeBytes)),
            sizeBytes: max(0, info.sizeBytes),
            capabilities: info.supportsVision ? [.chat, .vision] : [.chat],
            memoryRequired: L10n.text("Uses the memory of \(peer.name)"),
            backend: .deviceLink,
            supportsVision: info.supportsVision,
            // None on purpose: the rules that depend on it (prompt size,
            // sampling) are the serving device's to apply.
            huggingFaceId: nil,
            minRecommendedRAMGB: 0,
            imageProcessingEdge: Double(DeviceLinkProtocol.maxImageEdge),
            isLegacy: false
        )
    }

    func models(of peer: DeviceLinkPeer) -> [AIModel] {
        peer.models.map { Self.model(for: $0, peer: peer) }
    }

    func model(withId id: String) -> AIModel? {
        guard let target = Self.parse(id), let peer = store.peer(id: target.peerId), peer.role == .serves,
              let info = peer.models.first(where: { $0.id == target.modelId }) else { return nil }
        return Self.model(for: info, peer: peer)
    }

    /// The window the serving device honours for a model, in tokens.
    func contextWindow(for model: AIModel) -> Int? {
        guard let target = Self.parse(model.id), let peer = store.peer(id: target.peerId),
              let info = peer.models.first(where: { $0.id == target.modelId }) else { return nil }
        return min(max(info.contextWindow, 1_024), 262_144)
    }

    func deviceName(for model: AIModel) -> String? {
        Self.parse(model.id).flatMap { store.peer(id: $0.peerId) }?.name
    }

    func isConnected(_ peerId: String) -> Bool {
        links[peerId] != nil
    }

    // MARK: Pairing

    /// Pairs with a device on the network, using the code on its screen.
    @discardableResult
    func pair(with device: DeviceLinkNearbyDevice, code typed: String) async throws -> DeviceLinkPeer {
        let code = DeviceLinkCrypto.normalizedCode(typed)
        let now = Date()
        refusedCodes = refusedCodes.filter { now.timeIntervalSince($0.value) < 2 * DeviceLinkProtocol.pairingCodeLifetime }
        guard DeviceLinkCrypto.isPlausibleCode(code), refusedCodes[code] == nil else {
            throw DeviceLinkError.wrongCode
        }
        let transport: any DeviceLinkTransport
        do {
            transport = try await connector(device)
        } catch {
            throw DeviceLinkError.unreachable(device: device.name)
        }
        let deviceId = store.deviceId
        let opened: (channel: DeviceLinkChannel, outcome: DeviceLinkHandshakeOutcome)
        do {
            opened = try await Task.detached(priority: .userInitiated) {
                try await DeviceLinkChannel.open(over: transport, purpose: .pair(code: code), deviceId: deviceId)
            }.value
        } catch DeviceLinkError.wrongCode {
            refusedCodes[code] = now
            throw DeviceLinkError.wrongCode
        }
        guard let key = opened.outcome.newKey else {
            opened.channel.abort()
            throw DeviceLinkError.malformed
        }
        let peer = DeviceLinkPeer(
            id: DeviceLinkCrypto.hex(opened.outcome.pairingId), deviceId: opened.outcome.peerDeviceId,
            name: device.name, role: .serves, pairedAt: now, lastConnected: now)
        guard store.add(peer, key: key) else {
            opened.channel.abort()
            throw DeviceLinkError.closed
        }
        register(opened.channel, peerId: peer.id)
        return peer
    }

    /// Removes a pairing from this side, telling the other device when it
    /// is connected so it forgets this one too.
    func unpair(_ peerId: String) {
        if let link = links[peerId] {
            link.channel.send(.unpair)
            link.channel.close()
        }
        if let session, Self.parse(session.modelId)?.peerId == peerId { self.session = nil }
        reach[peerId] = nil
        store.remove(id: peerId)
    }

    // MARK: Connecting

    private func link(to peer: DeviceLinkPeer) async throws -> Link {
        if let link = links[peer.id] {
            // Heard from a moment ago, or answering when asked: good.
            if ContinuousClock.now - link.lastHeard < .seconds(idleBeforePing) { return link }
            if await isThere(link) { return link }
            // Silent (asleep, out of range) without having hung up.
            link.channel.abort()
            lost(link)
        }
        if let running = connecting[peer.id] { return try await running.value }
        let task = Task { try await self.connect(peer) }
        connecting[peer.id] = task
        reach[peer.id] = .connecting
        do {
            let link = try await task.value
            connecting[peer.id] = nil
            return link
        } catch {
            connecting[peer.id] = nil
            if links[peer.id] == nil { reach[peer.id] = .away }
            throw error
        }
    }

    private func connect(_ peer: DeviceLinkPeer) async throws -> Link {
        guard let key = store.key(for: peer.pairingId) else { throw DeviceLinkError.notPaired }
        guard let device = await find(peer) else { throw DeviceLinkError.unreachable(device: peer.name) }
        let transport: any DeviceLinkTransport
        do {
            transport = try await connector(device)
        } catch {
            throw DeviceLinkError.unreachable(device: peer.name)
        }
        let deviceId = store.deviceId
        let pairingId = peer.pairingId
        do {
            let opened = try await Task.detached(priority: .userInitiated) {
                try await DeviceLinkChannel.open(
                    over: transport, purpose: .resume(pairingId: pairingId, key: key), deviceId: deviceId)
            }.value
            return register(opened.channel, peerId: peer.id)
        } catch DeviceLinkError.notPaired {
            // Said, not acted on: anything on the network can answer
            // "denied", and that must not be a way to make this device
            // forget its Mac. The user unpairs in Devices.
            throw DeviceLinkError.notPaired
        } catch DeviceLinkError.incompatibleVersion {
            throw DeviceLinkError.incompatibleVersion
        } catch {
            throw DeviceLinkError.unreachable(device: peer.name)
        }
    }

    /// "Are you there?", waited for briefly.
    private func isThere(_ link: Link) async -> Bool {
        let id = link.takeId()
        link.channel.send(.ping(id: id))
        let wait = pingTimeout
        let timer = Task { [weak link] in
            // Harmless `try?`: cancelled means the answer came.
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            link?.pings.removeValue(forKey: id)?.resume(returning: false)
        }
        let isThere = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            link.pings[id] = continuation
        }
        timer.cancel()
        return isThere
    }

    /// Where a paired device is on the network, waiting a few seconds for
    /// Bonjour to see it.
    private func find(_ peer: DeviceLinkPeer) async -> DeviceLinkNearbyDevice? {
        let wanted = tag(of: peer)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(DeviceLinkProtocol.connectTimeout)
        while true {
            if let device = nearby.first(where: { $0.tag == wanted }) { return device }
            if clock.now >= deadline || Task.isCancelled { return nil }
            // Harmless `try?`: cancellation is checked above.
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    @discardableResult
    private func register(_ channel: DeviceLinkChannel, peerId: String) -> Link {
        links[peerId]?.channel.abort()
        let link = Link(peerId: peerId, channel: channel)
        links[peerId] = link
        reach[peerId] = .connected
        store.update(id: peerId, connected: Date())
        link.auditId = audit?.began(peerName: store.peer(id: peerId)?.name ?? "", serving: false)
        channel.send(.hello(DeviceLinkIntroduction(deviceName: store.deviceName, models: [])))

        link.reader = Task { [weak self] in
            do {
                for try await message in channel.incoming {
                    guard let self else { break }
                    self.handle(message, on: link)
                }
            } catch {
                // Closed, dropped or tampered with: all end the same way.
            }
            self?.lost(link)
        }
        // Silence in the middle of a request is a dropped link, even when
        // TCP has not noticed yet (the other device fell asleep).
        link.watchdog = Task { [weak self, weak link] in
            let clock = ContinuousClock()
            while !Task.isCancelled {
                // Harmless `try?`: cancelled means the link is gone.
                try? await Task.sleep(for: .seconds(2))
                guard let self, let link, !Task.isCancelled else { return }
                let quiet = link.lastWord.contains { clock.now - $0.value > .seconds(DeviceLinkProtocol.quietTimeout) }
                if quiet {
                    link.channel.abort()
                    self.lost(link)
                    return
                }
            }
        }
        return link
    }

    private func handle(_ message: DeviceLinkMessage, on link: Link) {
        let peerId = link.peerId
        link.lastHeard = ContinuousClock.now
        switch message {
        case .hello(let introduction):
            store.update(id: peerId, name: introduction.deviceName, models: introduction.models, connected: Date())
        case .models(let models):
            store.update(id: peerId, models: models)
        case .started(let id):
            link.deliver(.started, to: id)
        case .working(let id):
            link.deliver(.working, to: id)
        case .append(let id, let text):
            link.deliver(.append(text), to: id)
        case .replace(let id, let text):
            link.deliver(.replace(text), to: id)
        case .finished(let id, let reachedLimit):
            link.deliver(.finished(reachedLimit: reachedLimit), to: id, last: true)
        case .failed(let id, let code):
            link.deliver(.failed(code), to: id, last: true)
        case .unpair:
            link.channel.close()
            if let session, Self.parse(session.modelId)?.peerId == peerId { self.session = nil }
            store.remove(id: peerId)
        case .bye:
            link.channel.close()
        case .ping(let id):
            link.channel.send(.pong(id: id))
        case .pong(let id):
            link.pings.removeValue(forKey: id)?.resume(returning: true)
        case .generate, .cancel, .dropSession:
            // Only an asking device says these.
            break
        }
    }

    private func lost(_ link: Link) {
        // Whoever still waits on this connection is told, whether or not
        // a newer one to the same device has taken its place meanwhile.
        link.watchdog?.cancel()
        let name = store.peer(id: link.peerId)?.name ?? ""
        for (_, continuation) in link.waiting {
            continuation.finish(throwing: DeviceLinkError.dropped(device: name))
        }
        link.waiting = [:]
        link.lastWord = [:]
        for (_, continuation) in link.pings {
            continuation.resume(returning: false)
        }
        link.pings = [:]
        guard links[link.peerId] === link else { return }
        links[link.peerId] = nil
        if let auditId = link.auditId {
            let bytes = link.channel.bytes
            audit?.update(auditId, sent: bytes.sent, received: bytes.received)
        }
        if store.peer(id: link.peerId) != nil { reach[link.peerId] = .away }
        if let session, Self.parse(session.modelId)?.peerId == link.peerId {
            // The other device's copy of the session went with the line.
            self.session?.needsSeed = true
        }
    }

    // MARK: Answers

    /// Starts the session for a chat: connects to the model's device and
    /// keeps what the first request has to carry.
    func openSession(for model: AIModel, history: [(role: String, content: String)], instructions: String?) async throws {
        guard let target = Self.parse(model.id), let peer = store.peer(id: target.peerId), peer.role == .serves else {
            throw DeviceLinkError.notPaired
        }
        dropSession()
        do {
            _ = try await link(to: peer)
        } catch {
            noteInterruption(error, deviceName: peer.name, keptPartialAnswer: false)
            throw error
        }
        session = Session(
            modelId: model.id,
            seed: DeviceLinkSeed(
                instructions: instructions,
                history: history.map { DeviceLinkTurn(role: $0.role, content: $0.content) })
        )
    }

    func hasSession(for model: AIModel) -> Bool {
        session?.modelId == model.id
    }

    /// Forgets the session here and tells the other device to do the same.
    func dropSession() {
        guard let session else { return }
        if let peerId = Self.parse(session.modelId)?.peerId, let link = links[peerId], !session.needsSeed {
            link.channel.send(.dropSession(sessionId: session.id))
        }
        self.session = nil
    }

    /// The answer to `prompt` from the model's device, as snapshots of
    /// the whole text so far. Ending the iteration stops the generation
    /// on the other device too.
    func respondStream(
        model: AIModel, prompt: String, image: UIImage?, blocksCJK: Bool, blocksCyrillic: Bool
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    try await self.answer(
                        model: model, prompt: prompt, image: image, blocksCJK: blocksCJK, blocksCyrillic: blocksCyrillic
                    ) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func answer(
        model: AIModel, prompt: String, image: UIImage?, blocksCJK: Bool, blocksCyrillic: Bool,
        onText: (String) -> Void
    ) async throws {
        guard let target = Self.parse(model.id), let peer = store.peer(id: target.peerId), peer.role == .serves else {
            throw DeviceLinkError.notPaired
        }
        interruption = nil
        lastAnswerReachedLimit = false
        var latest = ""
        do {
            let link = try await link(to: peer)
            var picture: Data?
            if let image {
                // Off the main thread: scaling a 12-megapixel photo takes
                // long enough to be felt.
                picture = await Task.detached(priority: .userInitiated) { Self.encoded(image) }.value
                guard picture != nil else { throw DeviceLinkError.refused(.tooLarge, device: peer.name) }
            }
            if session?.modelId != model.id {
                // A caller that did not open a session (none does today)
                // still gets an answer: to the question alone.
                session = Session(modelId: model.id, seed: DeviceLinkSeed(instructions: nil, history: []))
            }
            answeringDeviceName = peer.name
            defer { answeringDeviceName = nil }

            for attempt in 1...2 {
                guard let current = session, current.modelId == model.id else { throw CancellationError() }
                let request = DeviceLinkRequest(
                    id: link.takeId(), modelId: target.modelId, sessionId: current.id,
                    seed: current.needsSeed ? current.fullSeed : nil,
                    prompt: prompt, image: picture, blocksCJK: blocksCJK, blocksCyrillic: blocksCyrillic)
                guard request.isWithinLimits else { throw DeviceLinkError.refused(.tooLarge, device: peer.name) }

                let result: (end: RunEnd, text: String)
                do {
                    result = try await run(request, on: link, deviceName: peer.name) { text in
                        latest = text
                        onText(text)
                    }
                } catch DeviceLinkError.refused(.busy, _) where attempt == 1 && latest.isEmpty {
                    // Often its own last answer still winding down after
                    // Stop. Asked once more, a moment later, before the
                    // person is told the other device is busy.
                    try await Task.sleep(for: .milliseconds(700))
                    continue
                }
                switch result.end {
                case .finished(let reachedLimit):
                    lastAnswerReachedLimit = reachedLimit
                    if session?.id == current.id {
                        session?.needsSeed = false
                        session?.turns.append(DeviceLinkTurn(role: "user", content: prompt))
                        session?.turns.append(DeviceLinkTurn(role: "assistant", content: result.text))
                    }
                    return
                case .cancelled:
                    link.forget(request.id)
                    // The other device's session ends in half an answer.
                    if session?.id == current.id { session = nil }
                    return
                case .sessionExpired:
                    // It no longer holds the session (its own user asked
                    // something, or it was restarted): send the chat again.
                    session?.needsSeed = true
                    if attempt == 2 { throw DeviceLinkError.refused(.failed, device: peer.name) }
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if session?.modelId == model.id { session = nil }
            noteInterruption(error, deviceName: peer.name, keptPartialAnswer: !latest.isEmpty)
            throw error
        }
    }

    /// A single answer outside the chat's session (the summary of a long
    /// chat's older turns). Nil when the other device could not give one.
    func complete(model: AIModel, prompt: String, instructions: String, maxTokens: Int) async -> String? {
        guard let target = Self.parse(model.id), let peer = store.peer(id: target.peerId), peer.role == .serves,
              let link = try? await link(to: peer) else { return nil }
        let request = DeviceLinkRequest(
            id: link.takeId(), modelId: target.modelId, sessionId: "one-shot", seed: nil, prompt: prompt,
            oneShot: DeviceLinkOneShot(instructions: instructions, maxTokens: maxTokens))
        guard request.isWithinLimits,
              let result = try? await run(request, on: link, deviceName: peer.name, onText: { _ in }),
              case .finished = result.end, !result.text.isEmpty else { return nil }
        return result.text
    }

    private enum RunEnd {
        case finished(reachedLimit: Bool)
        case sessionExpired
        case cancelled
    }

    /// Sends one request and follows it to its end.
    private func run(
        _ request: DeviceLinkRequest, on link: Link, deviceName: String, onText: (String) -> Void
    ) async throws -> (end: RunEnd, text: String) {
        let (events, continuation) = AsyncThrowingStream<Event, Error>.makeStream()
        link.waiting[request.id] = continuation
        link.lastWord[request.id] = ContinuousClock.now
        let channel = link.channel
        let requestId = request.id
        channel.send(.generate(request))

        return try await withTaskCancellationHandler {
            var text = ""
            for try await event in events {
                switch event {
                case .started, .working:
                    break
                case .append(let more):
                    text += more
                    onText(text)
                case .replace(let all):
                    text = all
                    onText(text)
                case .finished(let reachedLimit):
                    return (.finished(reachedLimit: reachedLimit), text)
                case .failed(let code):
                    if code == .sessionExpired, text.isEmpty { return (.sessionExpired, text) }
                    if Task.isCancelled { return (.cancelled, text) }
                    throw DeviceLinkError.refused(code, device: deviceName)
                }
            }
            if Task.isCancelled { return (.cancelled, text) }
            throw DeviceLinkError.dropped(device: deviceName)
        } onCancel: {
            // Stop on this device stops the model on the other one.
            channel.send(.cancel(id: requestId))
        }
    }

    private func noteInterruption(_ error: Error, deviceName: String, keptPartialAnswer: Bool) {
        guard let linkError = error as? DeviceLinkError else { return }
        interruption = Interruption(
            deviceName: deviceName,
            message: linkError.errorDescription ?? "",
            keptPartialAnswer: keptPartialAnswer)
    }

    /// A picture as it goes over the link: upright, its longest edge at
    /// most `maxImageEdge`, as a JPEG within `maxImageBytes`.
    nonisolated static func encoded(_ image: UIImage) -> Data? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longest = max(pixels.width, pixels.height)
        guard longest > 0 else { return nil }
        let factor = min(1, DeviceLinkProtocol.maxImageEdge / longest)
        let target = CGSize(width: max(1, (pixels.width * factor).rounded()), height: max(1, (pixels.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        for quality in [0.8, 0.5, 0.3] {
            if let data = scaled.jpegData(compressionQuality: quality), data.count <= DeviceLinkProtocol.maxImageBytes {
                return data
            }
        }
        return nil
    }
}
