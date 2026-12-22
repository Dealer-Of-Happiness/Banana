//
//  DeviceLinkChannel.swift
//  AIGoodbye
//
//  A connection between two paired devices: the bytes (a TCP connection
//  found through Bonjour), the handshake that runs over them, and the
//  sealed messages after it.
//
//  Nothing here runs on the main thread. Reading, writing, sealing and the
//  JSON of a request with a photo in it happen on detached tasks; the
//  objects the interface watches (`DeviceLinkServer`, `DeviceLinkClient`)
//  only see finished messages.
//
//  The bytes are behind a protocol so the tests can put two ends in one
//  process, cut the line in the middle of an answer, and replay a frame.
//

import Foundation
import Network
import CryptoKit

// MARK: - Bytes

/// Whole frames in both directions. One reader at a time.
nonisolated protocol DeviceLinkTransport: Sendable {
    func send(_ payload: Data) async throws
    /// The next frame. Throws `frameTooLarge` when one longer than `limit`
    /// is announced, and `closed` when the line ends.
    func receive(limit: Int) async throws -> Data
    func close()
}

/// A TCP connection as a transport.
nonisolated final class DeviceLinkSocket: DeviceLinkTransport, @unchecked Sendable {

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "com.aigoodbye.devicelink.socket")
    private let lock = NSLock()
    private var framer = DeviceLinkFramer()

    init(connection: NWConnection) {
        self.connection = connection
    }

    /// What both ends use: TCP that notices a dead peer by itself, on
    /// Wi-Fi or Ethernet and never over the mobile network.
    static var parameters: NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.prohibitedInterfaceTypes = [.cellular]
        parameters.includePeerToPeer = false
        return parameters
    }

    /// Opens the connection. Returns once bytes can flow; throws when
    /// they never will (no route, refused, cancelled).
    func start() async throws {
        let connection = self.connection
        let once = DeviceLinkOnce()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.take() { continuation.resume() }
                case .failed, .cancelled:
                    if once.take() { continuation.resume(throwing: DeviceLinkError.closed) }
                case .waiting:
                    // No route right now (Wi-Fi off, the other device
                    // asleep). Waiting here would hold the question; the
                    // caller looks for the device again instead.
                    connection.cancel()
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ payload: Data) async throws {
        let framed = DeviceLinkFramer.frame(payload)
        let connection = self.connection
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: framed, completion: .contentProcessed { error in
                if error == nil {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: DeviceLinkError.closed)
                }
            })
        }
    }

    func receive(limit: Int) async throws -> Data {
        while true {
            if let frame = try nextFrame(limit: limit) { return frame }
            let chunk = try await readChunk()
            lock.withLock { framer.append(chunk) }
        }
    }

    private func nextFrame(limit: Int) throws -> Data? {
        do {
            return try lock.withLock { try framer.next(limit: limit) }
        } catch {
            // Too long or not a frame: nothing more is read from this peer.
            close()
            throw error
        }
    }

    private func readChunk() async throws -> Data {
        let connection = self.connection
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1_024) { data, _, _, _ in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    // The end of the stream, or an error: the same to us.
                    continuation.resume(throwing: DeviceLinkError.closed)
                }
            }
        }
    }

    func close() {
        connection.cancel()
    }
}

/// Lets exactly one of several callbacks through.
nonisolated final class DeviceLinkOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var taken = false

    func take() -> Bool {
        lock.withLock {
            if taken { return false }
            taken = true
            return true
        }
    }

    var wasTaken: Bool { lock.withLock { taken } }
}

// MARK: - Handshake over a transport

/// What the serving device knows, asked for when a handshake needs it.
nonisolated struct DeviceLinkServingSecrets: Sendable {
    /// The code on screen, handed out for one attempt: once it has been
    /// asked for, it is not given to a second connection.
    var takePairingCode: @Sendable () async -> String?
    /// A pairing attempt is over, with the right code or not.
    var pairingEnded: @Sendable (_ succeeded: Bool) async -> Void
    /// The stored key of a pairing, by its id.
    var key: @Sendable (_ pairingId: Data) async -> SymmetricKey?
}

nonisolated enum DeviceLinkHandshake {

    private static func send(_ message: DeviceLinkHandshakeMessage, over transport: any DeviceLinkTransport) async throws {
        try await transport.send(try JSONEncoder().encode(message))
    }

    private static func receive(over transport: any DeviceLinkTransport) async throws -> DeviceLinkHandshakeMessage {
        let data = try await transport.receive(limit: DeviceLinkProtocol.maxHandshakeFrameBytes)
        guard let message = try? JSONDecoder().decode(DeviceLinkHandshakeMessage.self, from: data) else {
            throw DeviceLinkError.malformed
        }
        return message
    }

    private static func error(for refusal: DeviceLinkHandshakeMessage.Refusal, pairing: Bool) -> DeviceLinkError {
        switch refusal {
        case .version: return .incompatibleVersion
        case .pairingClosed: return .pairingClosed
        case .denied: return pairing ? .wrongCode : .notPaired
        }
    }

    /// The asking device's side.
    static func initiate(
        over transport: any DeviceLinkTransport, purpose: DeviceLinkInitiator.Purpose, deviceId: String
    ) async throws -> DeviceLinkHandshakeOutcome {
        var initiator = DeviceLinkInitiator(purpose: purpose, deviceId: deviceId)
        try await send(.hello(initiator.hello()), over: transport)

        let response: DeviceLinkHandshakeMessage.Response
        switch try await receive(over: transport) {
        case .challenge(let challenge): response = try initiator.receive(challenge)
        case .refuse(let refusal): throw error(for: refusal, pairing: initiator.isPairing)
        default: throw DeviceLinkError.malformed
        }
        try await send(.response(response), over: transport)

        if initiator.isPairing {
            switch try await receive(over: transport) {
            case .finish(let finish): try initiator.receive(finish)
            case .refuse(let refusal): throw error(for: refusal, pairing: true)
            default: throw DeviceLinkError.malformed
            }
        }
        guard let outcome = initiator.outcome else { throw DeviceLinkError.malformed }
        return outcome
    }

    /// The serving device's side.
    static func respond(
        over transport: any DeviceLinkTransport, deviceId: String, secrets: DeviceLinkServingSecrets
    ) async throws -> DeviceLinkHandshakeOutcome {
        guard case .hello(let hello) = try await receive(over: transport) else { throw DeviceLinkError.malformed }
        var responder = DeviceLinkResponder(deviceId: deviceId)
        let isPairing = hello.mode == .pair

        var code: String?
        var key: SymmetricKey?
        if isPairing {
            code = await secrets.takePairingCode()
        } else if let pairingId = hello.pairingId {
            key = await secrets.key(pairingId)
        }
        // From here on a pairing attempt has used up its code, however
        // it ends: every challenge shows an observer one bit about the
        // code (see the top of `DeviceLinkCrypto.swift`), so a code is
        // good for exactly one.
        let tookCode = code != nil

        do {
            let challenge = try responder.receive(hello, pairingCode: code, key: key)
            try await send(.challenge(challenge), over: transport)
            guard case .response(let response) = try await receive(over: transport) else {
                throw DeviceLinkError.malformed
            }
            if let finish = try responder.receive(response) {
                try await send(.finish(finish), over: transport)
            }
        } catch {
            if tookCode { await secrets.pairingEnded(false) }
            let refusal: DeviceLinkHandshakeMessage.Refusal
            switch error as? DeviceLinkError {
            case .incompatibleVersion: refusal = .version
            case .pairingClosed: refusal = .pairingClosed
            default: refusal = .denied
            }
            // Best effort: the peer may already be gone.
            try? await send(.refuse(refusal), over: transport)
            throw error
        }
        guard let outcome = responder.outcome else { throw DeviceLinkError.malformed }
        if tookCode { await secrets.pairingEnded(true) }
        return outcome
    }

    /// Runs `work`, and closes `transport` when it has not finished after
    /// `seconds`: every wait inside then ends with an error.
    static func withDeadline<T: Sendable>(
        seconds: TimeInterval, closing transport: any DeviceLinkTransport,
        _ work: @Sendable () async throws -> T
    ) async throws -> T {
        let fired = DeviceLinkOnce()
        let timer = Task.detached {
            // Harmless `try?`: a cancelled sleep means the work finished.
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            _ = fired.take()
            transport.close()
        }
        defer { timer.cancel() }
        do {
            return try await work()
        } catch {
            if fired.wasTaken { throw DeviceLinkError.timedOut }
            throw error
        }
    }
}

// MARK: - A sealed connection

/// Messages to and from one paired device, after the handshake.
nonisolated final class DeviceLinkChannel: @unchecked Sendable {

    let peerDeviceId: String
    let pairingId: Data
    /// Ends, with the reason, when the connection does.
    let incoming: AsyncThrowingStream<DeviceLinkMessage, Error>

    private let transport: any DeviceLinkTransport
    private let outgoing: AsyncStream<DeviceLinkMessage>.Continuation
    private let counter: DeviceLinkByteCounter

    init(transport: any DeviceLinkTransport, outcome: DeviceLinkHandshakeOutcome) {
        self.transport = transport
        peerDeviceId = outcome.peerDeviceId
        pairingId = outcome.pairingId

        let (outgoingStream, outgoingContinuation) = AsyncStream<DeviceLinkMessage>.makeStream()
        let (incomingStream, incomingContinuation) = AsyncThrowingStream<DeviceLinkMessage, Error>.makeStream()
        outgoing = outgoingContinuation
        incoming = incomingStream

        let sealing = DeviceLinkCipher(key: outcome.sendKey)
        let opening = DeviceLinkCipher(key: outcome.receiveKey)
        let counter = DeviceLinkByteCounter()
        self.counter = counter

        // One writer, so frames are sealed and sent in the same order:
        // the receiver opens them by count.
        Task.detached(priority: .userInitiated) {
            var cipher = sealing
            for await message in outgoingStream {
                do {
                    let sealed = try cipher.seal(DeviceLinkMessage.encoded(message))
                    try await transport.send(sealed)
                    counter.add(sent: sealed.count + DeviceLinkFramer.headerBytes)
                } catch {
                    break
                }
            }
            // Everything queued has gone out (or cannot): hang up.
            transport.close()
        }

        Task.detached(priority: .userInitiated) {
            var cipher = opening
            do {
                while true {
                    let sealed = try await transport.receive(limit: DeviceLinkProtocol.maxFrameBytes)
                    let plaintext = try cipher.open(sealed)
                    counter.add(received: sealed.count + DeviceLinkFramer.headerBytes)
                    // A message this version does not know came from a
                    // newer app on a paired device; it is skipped, not a
                    // reason to hang up.
                    guard let message = try? DeviceLinkMessage.decoded(plaintext) else { continue }
                    incomingContinuation.yield(message)
                }
            } catch {
                transport.close()
                incomingContinuation.finish(throwing: error)
            }
        }
        incomingContinuation.onTermination = { _ in transport.close() }
    }

    /// Queues a message. Never waits; a connection that has ended drops it.
    func send(_ message: DeviceLinkMessage) {
        outgoing.yield(message)
    }

    /// Sends what is queued, then hangs up.
    func close() {
        outgoing.finish()
    }

    /// Hangs up now.
    func abort() {
        outgoing.finish()
        transport.close()
    }

    /// Bytes on the wire so far, frame headers included.
    var bytes: (sent: Int64, received: Int64) { counter.totals }

    // MARK: Opening

    /// The asking device: handshake, then the sealed channel.
    static func open(
        over transport: any DeviceLinkTransport, purpose: DeviceLinkInitiator.Purpose, deviceId: String
    ) async throws -> (channel: DeviceLinkChannel, outcome: DeviceLinkHandshakeOutcome) {
        do {
            let outcome = try await DeviceLinkHandshake.withDeadline(
                seconds: DeviceLinkProtocol.handshakeTimeout, closing: transport
            ) {
                try await DeviceLinkHandshake.initiate(over: transport, purpose: purpose, deviceId: deviceId)
            }
            return (DeviceLinkChannel(transport: transport, outcome: outcome), outcome)
        } catch {
            transport.close()
            throw error
        }
    }

    /// The serving device: the same from the other end.
    static func accept(
        over transport: any DeviceLinkTransport, deviceId: String, secrets: DeviceLinkServingSecrets
    ) async throws -> (channel: DeviceLinkChannel, outcome: DeviceLinkHandshakeOutcome) {
        do {
            let outcome = try await DeviceLinkHandshake.withDeadline(
                seconds: DeviceLinkProtocol.handshakeTimeout, closing: transport
            ) {
                try await DeviceLinkHandshake.respond(over: transport, deviceId: deviceId, secrets: secrets)
            }
            return (DeviceLinkChannel(transport: transport, outcome: outcome), outcome)
        } catch {
            transport.close()
            throw error
        }
    }
}

private nonisolated final class DeviceLinkByteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var sent: Int64 = 0
    private var received: Int64 = 0

    func add(sent bytes: Int = 0, received more: Int = 0) {
        lock.withLock {
            sent += Int64(bytes)
            received += Int64(more)
        }
    }

    var totals: (sent: Int64, received: Int64) {
        lock.withLock { (sent, received) }
    }
}
