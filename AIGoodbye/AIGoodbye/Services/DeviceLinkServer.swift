//
//  DeviceLinkServer.swift
//  AIGoodbye
//
//  The serving side of the link: "Share this device's models with my
//  other devices". Off until the user switches it on in Devices.
//
//  What a paired device can do here is one thing: hand over a prompt (the
//  whole of it: its own instructions, its own chat so far, its own
//  picture) and get the model's text back. The request is answered by the
//  same engine the chat on this device uses, one request at a time. This
//  device's chats, memory, documents and files are not reachable through
//  it, because no message asks for them and no code here reads them.
//
//  The person at this device comes first. A request is refused while this
//  device is answering its own user, and an answer in progress is given
//  up the moment they ask something themselves. It is also refused when
//  the device is hot, or when the model does not fit in memory.
//

import Foundation
import CryptoKit
import Combine
import Network

// MARK: - What the server needs from the engine

/// Thrown by the engine when it cannot (or can no longer) answer.
nonisolated struct DeviceLinkFailure: Error, Equatable, Sendable {
    var code: DeviceLinkFailureCode
}

/// The engine as the link sees it. `ChatEngine` is the real one; the
/// tests put a scripted one in its place.
@MainActor
protocol DeviceLinkEngine: AnyObject {
    /// The models another device may ask for right now.
    func linkOfferedModels() -> [DeviceLinkModelInfo]
    /// Why this request cannot be taken; nil when it can.
    func linkRefusal(for request: DeviceLinkRequest) -> DeviceLinkFailureCode?
    /// The answer, as snapshots of the whole text so far. Ending the
    /// iteration early stops the generation. Throws `DeviceLinkFailure`.
    ///
    /// - Parameter owner: names the asking device's session, so a later
    ///   request without a seed continues it and no other does.
    func linkAnswer(_ request: DeviceLinkRequest, owner: String) -> AsyncThrowingStream<String, Error>
    /// Whether the answer that just finished ended at the length limit.
    var linkLastAnswerReachedLimit: Bool { get }
    /// The asking device is done with a session (or gone).
    func linkEndSession(ownerPrefix: String)
}

// MARK: - The server

@MainActor
final class DeviceLinkServer: ObservableObject {

    enum State: Equatable {
        case off
        case starting
        case on
        /// The listener could not start (no permission for the local
        /// network, most often).
        case failed
    }

    /// A paired device that is connected right now.
    struct Guest: Identifiable, Equatable {
        var id: String
        var name: String
        var since: Date
        var isBeingAnswered = false
    }

    @Published private(set) var state: State = .off
    @Published private(set) var guests: [Guest] = []
    /// The code to type on the other device, while pairing is open.
    @Published private(set) var pairingCode: String?
    @Published private(set) var pairingExpires: Date?
    /// Pairing closed by itself after too many wrong codes.
    @Published private(set) var pairingWasLocked = false
    /// Sharing is on and listening, but Bonjour has not taken the
    /// advertisement after several seconds: other devices cannot find
    /// this one. Nearly always the Local Network permission (on a Mac it
    /// is in System Settings, and nothing tells the app it was refused).
    @Published private(set) var isHiddenFromOtherDevices = false

    weak var engine: (any DeviceLinkEngine)?

    private let store: DeviceLinkStore
    private let audit: DeviceLinkAudit?
    private let listener = DeviceLinkListener()
    /// False in the tests, which hand connections over themselves.
    private let listens: Bool

    private final class Connection {
        let channel: DeviceLinkChannel
        var reader: Task<Void, Never>?
        var auditId: UUID?
        init(channel: DeviceLinkChannel) { self.channel = channel }
    }

    private var connections: [String: Connection] = [:]
    /// Connections that have not shown a key yet. Few at a time: each
    /// costs a key derivation and holds a socket for up to ten seconds.
    private var pendingHandshakes = 0
    static let maxPendingHandshakes = 4
    static let maxGuests = 8

    private var active: (peer: String, id: UInt64, task: Task<Void, Never>)?
    /// Why the answer in progress is being stopped from this side.
    private var stopReason: DeviceLinkFailureCode?

    private var codeInUse = false
    private var wrongCodes = 0
    private var pairingTimer: Task<Void, Never>?
    #if DEBUG
    /// A code that does not change, for the two-Simulator test
    /// (AIG_LINK_CODE). Debug builds only.
    var fixedPairingCode: String?
    #endif

    init(store: DeviceLinkStore, audit: DeviceLinkAudit? = nil, listens: Bool = true) {
        self.store = store
        self.audit = audit
        self.listens = listens
    }

    var isOn: Bool { state != .off }

    /// Who is being answered right now, for the Devices screen.
    var answeringGuestName: String? {
        guard let active else { return nil }
        return guests.first { $0.id == active.peer }?.name
    }

    // MARK: Switching on and off

    func start() {
        guard state == .off || state == .failed else { return }
        guard listens else {
            state = .on
            return
        }
        state = .starting
        listener.onConnection = { [weak self] connection in
            self?.adopt(DeviceLinkSocket(connection: connection), start: true)
        }
        listener.onState = { [weak self] listenerState in
            guard let self, self.state != .off else { return }
            switch listenerState {
            case .starting: self.state = .starting
            case .ready: self.state = .on
            case .failed: self.state = .failed
            }
        }
        listener.onAdvertised = { [weak self] advertised in
            guard let self else { return }
            self.isAdvertised = advertised
            if advertised { self.isHiddenFromOtherDevices = false }
        }
        isAdvertised = false
        isHiddenFromOtherDevices = false
        advertisingCheck?.cancel()
        advertisingCheck = Task { [weak self] in
            // Harmless `try?`: cancelled means sharing was restarted.
            try? await Task.sleep(for: .seconds(Self.advertisingGrace))
            guard !Task.isCancelled, let self, self.state != .off, !self.isAdvertised else { return }
            self.isHiddenFromOtherDevices = true
        }
        listenerName = store.deviceName
        listener.start(name: store.deviceName, tag: DeviceLinkCrypto.tag(forDeviceId: store.deviceId))
    }

    private var isAdvertised = false
    private var advertisingCheck: Task<Void, Never>?
    /// Bonjour takes a second or two to claim a name.
    static let advertisingGrace: TimeInterval = 8

    /// The port sharing listens on, once it does.
    var listeningPort: UInt16? { listener.port }

    /// Stops sharing: the answer in progress ends, everyone is
    /// disconnected, and the device is no longer advertised.
    func stop() {
        guard state != .off else { return }
        state = .off
        endPairing()
        listener.stop()
        advertisingCheck?.cancel()
        isHiddenFromOtherDevices = false
        if let active {
            // Said here, before the line closes: what the answer's own
            // task says after that no longer goes out.
            connections[active.peer]?.channel.send(.failed(id: active.id, code: .sharingStopped))
        }
        stopAnswering(because: .sharingStopped)
        for (_, connection) in connections {
            connection.channel.send(.bye)
            connection.channel.close()
        }
        // Their readers end as the connections close; `disconnected`
        // clears the rest.
    }

    /// After the app comes back to the front, or the device was renamed:
    /// advertise again under the current name.
    func refresh() {
        guard listens, state != .off else { return }
        if state == .failed || !listener.isRunning || listenerName != store.deviceName {
            state = .off
            start()
        }
    }

    private var listenerName: String?

    // MARK: Pairing

    /// Shows a code for another device to type.
    func beginPairing() {
        guard state != .off else { return }
        wrongCodes = 0
        codeInUse = false
        pairingWasLocked = false
        pairingCode = newCode()
        let expires = Date().addingTimeInterval(DeviceLinkProtocol.pairingCodeLifetime)
        pairingExpires = expires
        pairingTimer?.cancel()
        pairingTimer = Task { [weak self] in
            // Harmless `try?`: cancelled means pairing ended another way.
            try? await Task.sleep(for: .seconds(DeviceLinkProtocol.pairingCodeLifetime))
            guard !Task.isCancelled, let self, self.pairingExpires == expires else { return }
            self.endPairing()
        }
    }

    func endPairing() {
        pairingTimer?.cancel()
        pairingTimer = nil
        pairingCode = nil
        pairingExpires = nil
        codeInUse = false
    }

    private func newCode() -> String {
        #if DEBUG
        if let fixedPairingCode { return fixedPairingCode }
        #endif
        return DeviceLinkCrypto.newPairingCode()
    }

    /// The code, for one attempt. A second connection asking while the
    /// first is still at it gets nothing.
    private func takePairingCode() -> String? {
        guard let code = pairingCode, !codeInUse,
              let expires = pairingExpires, Date() < expires else { return nil }
        codeInUse = true
        return code
    }

    private func pairingEnded(succeeded: Bool) {
        codeInUse = false
        guard pairingCode != nil else { return }
        if succeeded {
            endPairing()
            return
        }
        wrongCodes += 1
        if wrongCodes >= DeviceLinkProtocol.pairingAttempts {
            endPairing()
            pairingWasLocked = true
        } else {
            // The code that was tried is spent, right or wrong: the
            // screen shows the next one.
            pairingCode = newCode()
        }
    }

    // MARK: Connections

    /// Takes over a new connection: handshake, then messages.
    ///
    /// - Parameter start: open the socket first (a connection from the
    ///   listener); false for a transport that is already open.
    func adopt(_ transport: any DeviceLinkTransport, start: Bool = false) {
        guard state != .off, pendingHandshakes < Self.maxPendingHandshakes,
              connections.count < Self.maxGuests else {
            transport.close()
            return
        }
        pendingHandshakes += 1
        let deviceId = store.deviceId
        let secrets = DeviceLinkServingSecrets(
            takePairingCode: { [weak self] in await self?.takePairingCode() },
            pairingEnded: { [weak self] succeeded in await self?.pairingEnded(succeeded: succeeded) },
            key: { [weak self] pairingId in await self?.servingKey(for: pairingId) }
        )
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                if start, let socket = transport as? DeviceLinkSocket {
                    try await DeviceLinkHandshake.withDeadline(
                        seconds: DeviceLinkProtocol.handshakeTimeout, closing: transport
                    ) { try await socket.start() }
                }
                let opened = try await DeviceLinkChannel.accept(over: transport, deviceId: deviceId, secrets: secrets)
                await self?.connected(opened.channel, outcome: opened.outcome)
            } catch {
                transport.close()
                await self?.handshakeFailed()
            }
        }
    }

    /// Only a device that asks this one may resume here: the key of a
    /// device this one asks is not a ticket in the other direction.
    private func servingKey(for pairingId: Data) -> SymmetricKey? {
        guard let peer = store.peer(id: DeviceLinkCrypto.hex(pairingId)), peer.role == .asks else { return nil }
        return store.key(for: pairingId)
    }

    private func handshakeFailed() {
        pendingHandshakes = max(0, pendingHandshakes - 1)
    }

    private func connected(_ channel: DeviceLinkChannel, outcome: DeviceLinkHandshakeOutcome) {
        pendingHandshakes = max(0, pendingHandshakes - 1)
        let id = DeviceLinkCrypto.hex(outcome.pairingId)
        guard state != .off else {
            channel.abort()
            return
        }
        if let key = outcome.newKey {
            // Just paired. The name arrives with the first message.
            let peer = DeviceLinkPeer(
                id: id, deviceId: outcome.peerDeviceId, name: L10n.text("New device"),
                role: .asks, pairedAt: Date(), lastConnected: Date())
            guard store.add(peer, key: key) else {
                channel.abort()
                return
            }
        } else {
            store.update(id: id, connected: Date())
        }
        guard let peer = store.peer(id: id) else {
            channel.abort()
            return
        }

        // The same device connecting again replaces its old connection.
        connections[id]?.channel.abort()
        let connection = Connection(channel: channel)
        connections[id] = connection
        guests.removeAll { $0.id == id }
        guests.append(Guest(id: id, name: peer.name, since: Date()))
        if outcome.newKey == nil {
            // A device paired a moment ago is on record once it has said
            // its name (see `handle`): "New device" tells the user nothing.
            connection.auditId = audit?.began(peerName: peer.name, serving: true)
        }

        channel.send(.hello(DeviceLinkIntroduction(
            deviceName: store.deviceName, models: engine?.linkOfferedModels() ?? [])))

        connection.reader = Task { [weak self] in
            do {
                for try await message in channel.incoming {
                    guard let self else { break }
                    self.handle(message, from: id, over: channel)
                }
            } catch {
                // Closed, dropped or tampered with: all end the same way.
            }
            self?.disconnected(id, channel: channel)
        }
    }

    private func disconnected(_ id: String, channel: DeviceLinkChannel) {
        // A newer connection of the same device may already be in place.
        guard let connection = connections[id], connection.channel === channel else { return }
        if let auditId = connection.auditId {
            let bytes = channel.bytes
            audit?.update(auditId, sent: bytes.sent, received: bytes.received)
        }
        connections[id] = nil
        guests.removeAll { $0.id == id }
        if active?.peer == id {
            stopAnswering(because: .cancelled)
        }
        engine?.linkEndSession(ownerPrefix: id + "/")
    }

    /// Hangs up on one device. It stays paired and may connect again.
    func disconnect(_ guestId: String) {
        guard let connection = connections[guestId] else { return }
        connection.channel.send(.bye)
        connection.channel.close()
    }

    /// Removes a pairing from this side, telling the other device when it
    /// is connected so it forgets this one too.
    func unpair(_ peerId: String) {
        if let connection = connections[peerId] {
            connection.channel.send(.unpair)
            connection.channel.close()
        }
        store.remove(id: peerId)
    }

    /// The models on offer changed (one was downloaded or deleted).
    func offeredModelsChanged() {
        guard let models = engine?.linkOfferedModels() else { return }
        for (_, connection) in connections {
            connection.channel.send(.models(models))
        }
    }

    // MARK: Messages

    private func handle(_ message: DeviceLinkMessage, from id: String, over channel: DeviceLinkChannel) {
        switch message {
        case .hello(let introduction):
            store.update(id: id, name: introduction.deviceName)
            if let index = guests.firstIndex(where: { $0.id == id }), let peer = store.peer(id: id) {
                guests[index].name = peer.name
            }
            if let connection = connections[id], connection.auditId == nil, let peer = store.peer(id: id) {
                connection.auditId = audit?.began(peerName: peer.name, serving: true)
            }
        case .generate(let request):
            if let active, active.peer == id, stopReason != nil {
                // Its own previous answer is still winding down (Stop,
                // then the next question at once): that is not "busy".
                // The new request waits the moment it takes.
                let winding = active.task
                Task { [weak self] in
                    await winding.value
                    self?.begin(request, from: id, over: channel)
                }
            } else {
                begin(request, from: id, over: channel)
            }
        case .cancel(let requestId):
            if let active, active.peer == id, active.id == requestId {
                stopAnswering(because: .cancelled)
            }
        case .dropSession(let sessionId):
            engine?.linkEndSession(ownerPrefix: id + "/" + sessionId)
        case .unpair:
            channel.close()
            store.remove(id: id)
        case .bye:
            channel.close()
        case .ping(let pingId):
            channel.send(.pong(id: pingId))
        case .pong:
            break
        case .models, .started, .working, .append, .replace, .finished, .failed:
            // Only a serving device says these.
            break
        }
    }

    private func begin(_ request: DeviceLinkRequest, from id: String, over channel: DeviceLinkChannel) {
        guard state != .off else {
            channel.send(.failed(id: request.id, code: .sharingStopped))
            return
        }
        guard request.isWithinLimits else {
            channel.send(.failed(id: request.id, code: .tooLarge))
            return
        }
        guard active == nil else {
            channel.send(.failed(id: request.id, code: .busy))
            return
        }
        guard let engine else {
            channel.send(.failed(id: request.id, code: .failed))
            return
        }
        if let refusal = engine.linkRefusal(for: request) {
            channel.send(.failed(id: request.id, code: refusal))
            return
        }

        channel.send(.started(id: request.id))
        setAnswering(id, true)
        stopReason = nil
        let owner = id + "/" + request.sessionId
        let requestId = request.id

        let task = Task { [weak self] in
            var shown = ""
            let clock = ContinuousClock()
            let lastWord = DeviceLinkInstant(clock.now)
            // "Still working", while the model loads or thinks: the
            // asking device treats silence as a dropped link.
            let heartbeat = Task {
                while !Task.isCancelled {
                    // Harmless `try?`: cancelled means the answer ended.
                    try? await Task.sleep(for: .seconds(DeviceLinkProtocol.heartbeat))
                    guard !Task.isCancelled else { return }
                    if clock.now - lastWord.value >= .seconds(DeviceLinkProtocol.heartbeat) {
                        channel.send(.working(id: requestId))
                    }
                }
            }
            var failure: DeviceLinkFailureCode?
            do {
                for try await snapshot in engine.linkAnswer(request, owner: owner) {
                    if Task.isCancelled { break }
                    if let update = DeviceLinkProtocol.update(from: shown, to: snapshot, id: requestId) {
                        channel.send(update)
                        shown = snapshot
                        lastWord.value = clock.now
                    }
                }
            } catch let refused as DeviceLinkFailure {
                failure = refused.code
            } catch {
                failure = .failed
            }
            heartbeat.cancel()
            if Task.isCancelled {
                failure = self?.stopReason ?? .cancelled
            }
            if let failure {
                channel.send(.failed(id: requestId, code: failure))
            } else {
                channel.send(.finished(id: requestId, reachedLimit: engine.linkLastAnswerReachedLimit))
            }
            self?.ended(requestId, from: id, over: channel)
        }
        active = (id, requestId, task)
    }

    private func ended(_ requestId: UInt64, from id: String, over channel: DeviceLinkChannel) {
        guard let active, active.peer == id, active.id == requestId else { return }
        self.active = nil
        stopReason = nil
        setAnswering(id, false)
        if let auditId = connections[id]?.auditId {
            let bytes = channel.bytes
            audit?.update(auditId, sent: bytes.sent, received: bytes.received)
        }
    }

    private func setAnswering(_ id: String, _ answering: Bool) {
        guard let index = guests.firstIndex(where: { $0.id == id }) else { return }
        guests[index].isBeingAnswered = answering
    }

    var isAnswering: Bool { active != nil }

    /// Ends the answer in progress, if there is one. The asking device is
    /// told why and keeps what it has.
    func stopAnswering(because reason: DeviceLinkFailureCode = .cancelled) {
        guard let active else { return }
        stopReason = reason
        active.task.cancel()
    }

    /// The person at this device asked something themselves: they do not
    /// wait for another device's answer.
    func localUseBegan() {
        stopAnswering(because: .busy)
    }
}

/// A moment in time two tasks on the main actor share.
@MainActor
private final class DeviceLinkInstant {
    var value: ContinuousClock.Instant
    init(_ value: ContinuousClock.Instant) { self.value = value }
}

// MARK: - The Privacy Center's record

/// Writes link sessions into the network record the Privacy Center shows.
@MainActor
final class DeviceLinkAudit {
    private let record: NetworkAudit

    /// - Parameter record: nil for the app's own record. Not a default
    ///   value of `.shared`: a default value is worked out outside the
    ///   main actor, where the shared record may not be touched.
    init(record: NetworkAudit? = nil) {
        self.record = record ?? .shared
    }

    func began(peerName: String, serving: Bool) -> UUID {
        record.recordLinkSession(peerName: peerName, serving: serving)
    }

    func update(_ id: UUID, sent: Int64, received: Int64) {
        record.updateLinkSession(id, sent: sent, received: received)
    }
}
