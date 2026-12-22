//
//  DeviceLinkProtocol.swift
//  AIGoodbye
//
//  What travels over the link between a user's own devices, and how.
//
//  A phone runs small models; the same person's Mac runs large ones. The
//  link lets a model on one device answer for another, on the local
//  network only, with no server in between. This file is the wire format:
//
//  - Every message is one frame: four bytes of length (big-endian), then
//    that many bytes. A frame longer than the limit is refused when its
//    length arrives, before any of it is read into memory.
//  - The first frames are the handshake, in the clear (see
//    `DeviceLinkCrypto.swift`). Every frame after it is sealed with a key
//    only the two paired devices have.
//  - Inside a sealed frame is one `DeviceLinkMessage` as JSON.
//
//  The serving device is given a prompt and returns text. Nothing else can
//  be asked of it: there is no message that reads a file, a chat or a
//  remembered fact, so there is nothing to guard.
//

import Foundation

nonisolated enum DeviceLinkProtocol {

    /// Sent in the first frame by both sides. A device that meets a newer
    /// or older number says so instead of guessing at the messages.
    static let version = 1

    /// The Bonjour service the serving device advertises. Also listed in
    /// Info.plist (`NSBonjourServices`), or iOS refuses to browse for it.
    static let serviceType = "_aigoodbye-link._tcp"
    /// Only the local network: never a wide-area Bonjour domain.
    static let serviceDomain = "local."

    // MARK: Limits

    /// A handshake message is a few hundred bytes. Until a peer has shown
    /// it holds a key, nothing larger is read from it.
    static let maxHandshakeFrameBytes = 2_048
    /// A request with a photo and a long chat in front of it. The photo is
    /// scaled down before it is sent (`maxImageBytes`).
    static let maxFrameBytes = 16 * 1_024 * 1_024
    static let maxImageBytes = 6 * 1_024 * 1_024
    /// The longest edge of a picture sent over the link. The models look
    /// at 448 to 1,024 points; more only costs time on the wire.
    static let maxImageEdge: CGFloat = 1_536
    /// Instructions, earlier turns and the question together: far more
    /// than any model's window, and a bound on what the other side parses.
    static let maxTextCharacters = 600_000
    static let maxHistoryTurns = 2_000

    // MARK: Timeouts (seconds)

    /// From the first byte to a sealed connection.
    static let handshakeTimeout: TimeInterval = 10
    /// How long the asking device looks for a paired device before it
    /// says the device cannot be reached.
    static let connectTimeout: TimeInterval = 6
    /// While it answers, the serving device says "still working" this
    /// often when it has no new text (a 20 GB model takes a while to load).
    static let heartbeat: TimeInterval = 4
    /// No word at all from the serving device for this long in the middle
    /// of a request: the link is treated as dropped.
    static let quietTimeout: TimeInterval = 30
    /// A connection that has said nothing for this long is asked "are
    /// you there?" before a question is sent over it...
    static let idleBeforePing: TimeInterval = 10
    /// ...and counts as gone when it has not answered after this long. A
    /// Mac that went to sleep closes nothing; without the check, the
    /// question would wait out `quietTimeout` first.
    static let pingTimeout: TimeInterval = 3

    // MARK: Pairing

    /// A pairing code is shown for this long, and for one attempt.
    static let pairingCodeLifetime: TimeInterval = 5 * 60
    /// Wrong codes in a row before pairing closes and has to be opened
    /// again by hand on the serving device.
    static let pairingAttempts = 5

    /// What changed between two snapshots of an answer, as a message: the
    /// new end when the text only grew, otherwise all of it (the engine
    /// takes back text now and then, a "thinking" block for one).
    static func update(from old: String, to new: String, id: UInt64) -> DeviceLinkMessage? {
        guard new != old else { return nil }
        // Compared as bytes: `hasPrefix` on String compares characters,
        // and an accent arriving after its letter changes the last one.
        if !old.isEmpty, new.utf8.count > old.utf8.count, new.utf8.starts(with: old.utf8),
           let tail = String(new.utf8.dropFirst(old.utf8.count)) {
            return .append(id: id, text: tail)
        }
        return .replace(id: id, text: new)
    }
}

// MARK: - Errors

/// What can go wrong on the link, in words for the person using it.
nonisolated enum DeviceLinkError: Error, Equatable, Sendable {
    /// The other end closed the connection, or the network did.
    case closed
    case frameTooLarge
    /// Bytes that are not a message of this protocol, or a sealed frame
    /// that does not open: tampered with, replayed or out of order.
    case malformed
    case timedOut
    case incompatibleVersion
    /// Pairing: the code was not the one on the other device's screen.
    case wrongCode
    /// Pairing: the other device is not showing a code right now.
    case pairingClosed
    /// The other device no longer knows this one (it was unpaired there).
    case notPaired
    /// A paired device that could not be found on the network.
    case unreachable(device: String)
    /// The connection was lost while an answer was arriving.
    case dropped(device: String)
    /// The serving device refused or gave up, and said why.
    case refused(DeviceLinkFailureCode, device: String)
}

extension DeviceLinkError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .closed:
            return L10n.text("The connection to the other device was closed.")
        case .frameTooLarge, .malformed:
            return L10n.text("The other device sent something AiGoodbye could not read, so the connection was closed.")
        case .timedOut:
            return L10n.text("The other device did not answer in time.")
        case .incompatibleVersion:
            return L10n.text("The two devices run different versions of AiGoodbye. Update the app on both, then try again.")
        case .wrongCode:
            return L10n.text("That code does not match. Check the code on the other device and type it again.")
        case .pairingClosed:
            return L10n.text("The other device is not showing a pairing code. Open Devices there and choose Pair a Device.")
        case .notPaired:
            return L10n.text("The other device no longer knows this one. Pair them again in Devices.")
        case .unreachable(let device):
            return L10n.text("\(device) cannot be reached. Open AiGoodbye there with sharing switched on, and put both devices on the same Wi-Fi.")
        case .dropped(let device):
            return L10n.text("The connection to \(device) was lost. The answer so far is kept.")
        case .refused(let code, let device):
            switch code {
            case .busy:
                return L10n.text("\(device) is busy with another answer. Try again in a moment.")
            case .tooHot:
                return L10n.text("\(device) is too hot to answer right now. Let it cool down, or use a model on this device.")
            case .modelDoesNotFit:
                return L10n.text("That model does not fit in the memory \(device) has free right now.")
            case .modelUnavailable:
                return L10n.text("\(device) no longer offers that model. Choose another one.")
            case .sharingStopped:
                return L10n.text("Sharing was switched off on \(device).")
            case .tooLarge:
                return L10n.text("That is more than can be sent to \(device) at once. Try a shorter message or a smaller picture.")
            case .sessionExpired, .cancelled, .failed:
                return L10n.text("\(device) could not produce an answer. Try again.")
            }
        }
    }
}

// MARK: - Frames

/// Cuts a stream of bytes into frames. Pure, so the limits can be tested
/// without a network.
nonisolated struct DeviceLinkFramer: Sendable {
    static let headerBytes = 4

    private var buffer = Data()

    mutating func append(_ bytes: Data) {
        buffer.append(bytes)
    }

    /// Bytes held that are not yet a whole frame.
    var pendingBytes: Int { buffer.count }

    /// The next whole frame, or nil when more bytes are needed.
    ///
    /// Throws as soon as a length over `limit` has arrived: the frame's
    /// body is never collected, so a peer cannot make this device hold
    /// gigabytes by announcing them.
    mutating func next(limit: Int) throws -> Data? {
        guard buffer.count >= Self.headerBytes else { return nil }
        let length = buffer.prefix(Self.headerBytes).reduce(0) { ($0 << 8) | Int($1) }
        guard length > 0 else { throw DeviceLinkError.malformed }
        guard length <= limit else { throw DeviceLinkError.frameTooLarge }
        guard buffer.count >= Self.headerBytes + length else { return nil }
        let payload = Data(buffer.dropFirst(Self.headerBytes).prefix(length))
        // A copy, so the indices start at zero again.
        buffer = Data(buffer.dropFirst(Self.headerBytes + length))
        return payload
    }

    /// `payload` with its length in front, as it goes on the wire.
    static func frame(_ payload: Data) -> Data {
        var framed = Data(capacity: headerBytes + payload.count)
        let length = UInt32(payload.count)
        framed.append(UInt8((length >> 24) & 0xff))
        framed.append(UInt8((length >> 16) & 0xff))
        framed.append(UInt8((length >> 8) & 0xff))
        framed.append(UInt8(length & 0xff))
        framed.append(payload)
        return framed
    }
}

// MARK: - Messages

/// A model the serving device offers.
nonisolated struct DeviceLinkModelInfo: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var sizeBytes: Int64
    var supportsVision: Bool
    /// The window the serving device will honour for this model, in
    /// tokens, so the asking device builds a prompt that fits it.
    var contextWindow: Int
}

nonisolated struct DeviceLinkTurn: Codable, Equatable, Sendable {
    var role: String
    var content: String
}

/// What a session starts from: the asking device's system prompt and the
/// chat so far. The serving device keeps neither once the session ends.
nonisolated struct DeviceLinkSeed: Codable, Equatable, Sendable {
    var instructions: String?
    var history: [DeviceLinkTurn]
}

/// A single answer outside any session (the summary of a long chat's
/// older turns), with its own instructions and a length limit.
nonisolated struct DeviceLinkOneShot: Codable, Equatable, Sendable {
    var instructions: String
    var maxTokens: Int
}

nonisolated struct DeviceLinkRequest: Codable, Equatable, Sendable {
    /// Counts up per connection; every reply names it.
    var id: UInt64
    var modelId: String
    /// Names the asking device's session. With `seed`, the serving device
    /// starts it; without, it continues the one it holds, or says it no
    /// longer has it (`sessionExpired`) and is sent the seed again.
    var sessionId: String
    var seed: DeviceLinkSeed?
    var prompt: String
    /// A JPEG, already scaled down.
    var image: Data?
    var blocksCJK = false
    var blocksCyrillic = false
    var oneShot: DeviceLinkOneShot?

    /// Whether the request is within what a serving device accepts. Asked
    /// before it is sent, and again by the device that receives it.
    var isWithinLimits: Bool {
        let seedCharacters = (seed?.instructions?.count ?? 0)
            + (seed?.history.reduce(0) { $0 + $1.content.count } ?? 0)
        let characters = prompt.count + seedCharacters + (oneShot?.instructions.count ?? 0)
        return characters <= DeviceLinkProtocol.maxTextCharacters
            && (seed?.history.count ?? 0) <= DeviceLinkProtocol.maxHistoryTurns
            && (image?.count ?? 0) <= DeviceLinkProtocol.maxImageBytes
            && modelId.count <= 200 && sessionId.count <= 100
    }
}

/// Why the serving device did not (or no longer could) answer.
nonisolated enum DeviceLinkFailureCode: String, Codable, Sendable {
    /// It is answering someone else, or its own user.
    case busy
    case tooHot
    case modelDoesNotFit
    /// Not offered (deleted there, or never was).
    case modelUnavailable
    /// The session named in the request is not held any more.
    case sessionExpired
    case cancelled
    case tooLarge
    case sharingStopped
    case failed
}

/// Who a device is, said once the connection is sealed.
nonisolated struct DeviceLinkIntroduction: Codable, Equatable, Sendable {
    var deviceName: String
    /// Empty from a device that only asks.
    var models: [DeviceLinkModelInfo]
}

nonisolated enum DeviceLinkMessage: Codable, Equatable, Sendable {
    // Both directions.
    case hello(DeviceLinkIntroduction)
    /// "Forget me": the sender has removed the pairing; so does the receiver.
    case unpair
    case bye
    /// "Are you there?", and the answer to it.
    case ping(id: UInt64)
    case pong(id: UInt64)

    // Asking device to serving device.
    case generate(DeviceLinkRequest)
    case cancel(id: UInt64)
    case dropSession(sessionId: String)

    // Serving device to asking device.
    /// The list of offered models changed (one was downloaded or deleted).
    case models([DeviceLinkModelInfo])
    /// The request was taken; the model may still have to load.
    case started(id: UInt64)
    /// Still at it, nothing new to show.
    case working(id: UInt64)
    case append(id: UInt64, text: String)
    case replace(id: UInt64, text: String)
    case finished(id: UInt64, reachedLimit: Bool)
    case failed(id: UInt64, code: DeviceLinkFailureCode)

    static func encoded(_ message: DeviceLinkMessage) throws -> Data {
        try JSONEncoder().encode(message)
    }

    static func decoded(_ data: Data) throws -> DeviceLinkMessage {
        do {
            return try JSONDecoder().decode(DeviceLinkMessage.self, from: data)
        } catch {
            throw DeviceLinkError.malformed
        }
    }
}
