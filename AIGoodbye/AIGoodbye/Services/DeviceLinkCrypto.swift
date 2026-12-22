//
//  DeviceLinkCrypto.swift
//  AIGoodbye
//
//  How two of a user's devices come to trust each other, and how every
//  message between them is sealed afterwards. Only CryptoKit primitives
//  (X25519, HKDF, HMAC, SHA-2, ChaCha20-Poly1305) and the PBKDF2 the
//  backup already uses; no arithmetic of our own.
//
//  PAIRING, once, with the six digits the serving device shows:
//  a password-authenticated key exchange in the shape of CPace (the IETF
//  CFRG's balanced PAKE). Both sides turn the code into a point on
//  Curve25519, multiply it by a fresh secret and exchange the results;
//  the shared key exists only if both started from the same code. Someone
//  listening learns nothing to test codes against later, and someone in
//  the middle gets one guess per attempt, after which the code is gone.
//
//  One known difference from the specification: CPace maps the code to a
//  point with Elligator 2, which needs field arithmetic CryptoKit does
//  not offer. Here the hash is used as the point's coordinate directly.
//  X25519 is defined for every coordinate and is as hard to break on the
//  curve's twist as on the curve, but an observer can tell which of the
//  two a session used: one bit about the code per attempt. Two rules
//  keep that to one bit about a code that is then gone:
//    - the serving device gives a code to one attempt only; whatever
//      happens next, it shows a new one (`DeviceLinkServer`);
//    - the asking device never sends a code again once it was answered
//      with "wrong code" (`DeviceLinkClient`).
//  The code is stretched first, so even a flaw nobody has found yet
//  would cost an attacker real time per guess. This is an assembly of
//  vetted parts, not a certified PAKE library: it deserves a
//  cryptographer's review before it is relied on outside a home network.
//
//  The exchange yields a 256-bit key that both devices keep in the
//  Keychain. The code is never used again.
//
//  EVERY LATER CONNECTION: both sides send a fresh X25519 key; the
//  session keys come from that exchange and the stored key together, and
//  each side proves it holds the stored key before anything else is
//  said. A recording of today's traffic stays unreadable even to someone
//  who takes the stored key from a device tomorrow.
//
//  SEALING: one ChaCha20-Poly1305 key per direction, the nonce a counter.
//  A frame that is replayed, dropped, reordered or altered does not open,
//  and the connection ends there.
//

import Foundation
import CryptoKit

// MARK: - Handshake messages (sent in the clear)

nonisolated enum DeviceLinkHandshakeMessage: Codable, Sendable {

    nonisolated enum Mode: String, Codable, Sendable {
        /// With the code on the other device's screen.
        case pair
        /// With the key both devices kept from pairing.
        case resume
    }

    nonisolated struct Hello: Codable, Sendable {
        var version: Int
        var mode: Mode
        var deviceId: String
        var nonce: Data
        /// Resume: which stored key to use. Not a secret.
        var pairingId: Data?
        /// Resume: the initiator's fresh public key.
        var share: Data?
    }

    nonisolated struct Challenge: Codable, Sendable {
        var version: Int
        var deviceId: String
        var nonce: Data
        var share: Data
        /// Resume: proof that the responder holds the stored key.
        var confirm: Data?
    }

    nonisolated struct Response: Codable, Sendable {
        /// Pairing: the initiator's share.
        var share: Data?
        var confirm: Data
    }

    nonisolated struct Finish: Codable, Sendable {
        var confirm: Data
    }

    nonisolated enum Refusal: String, Codable, Sendable {
        case version
        case pairingClosed
        /// A wrong code, an unknown device or a failed proof. One word
        /// for all three: which it was is nobody else's business.
        case denied
    }

    case hello(Hello)
    case challenge(Challenge)
    case response(Response)
    case finish(Finish)
    case refuse(Refusal)
}

/// What a finished handshake leaves both sides with.
nonisolated struct DeviceLinkHandshakeOutcome: Sendable {
    var peerDeviceId: String
    /// Names the pairing on both devices.
    var pairingId: Data
    /// Set when this handshake created the pairing: the key to keep.
    var newKey: SymmetricKey?
    var sendKey: SymmetricKey
    var receiveKey: SymmetricKey
}

// MARK: - Primitives

nonisolated enum DeviceLinkCrypto {

    static let label = "AiGoodbye device link v1"
    static let nonceBytes = 16
    static let pointBytes = 32
    static let pairingIdBytes = 16
    /// PBKDF2 rounds for the pairing code: about 20 ms on a phone. It is
    /// a second line of defence, not what keeps the code safe (see above).
    static let codeRounds = 60_000
    static let codeDigits = 6

    static func randomBytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: UInt8.min...UInt8.max, using: &generator) })
    }

    static func newPairingCode() -> String {
        var generator = SystemRandomNumberGenerator()
        let number = Int.random(in: 0..<1_000_000, using: &generator)
        let digits = String(number)
        return String(repeating: "0", count: codeDigits - digits.count) + digits
    }

    /// The digits of what was typed, whatever keyboard they came from
    /// (Arabic-Indic and full-width digits included), without the space
    /// the code is shown with.
    static func normalizedCode(_ typed: String) -> String {
        String(typed.compactMap { character -> Character? in
            guard let value = character.wholeNumberValue, (0...9).contains(value) else { return nil }
            return Character(String(value))
        })
    }

    static func isPlausibleCode(_ code: String) -> Bool {
        code.count == codeDigits && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// "123 456": two groups are easier to read across a room.
    static func displayed(_ code: String) -> String {
        guard code.count == codeDigits else { return code }
        return String(code.prefix(3)) + " " + String(code.suffix(3))
    }

    static func stretched(code: String) throws -> Data {
        Data(try BackupKDF.derive(
            passphrase: code, salt: Data("AiGoodbye device link pairing".utf8), rounds: codeRounds))
    }

    /// Fields joined so that two different lists never give the same
    /// bytes: each with its length in front.
    static func joined(_ fields: [Data]) -> Data {
        var out = Data()
        for field in fields {
            let count = UInt32(field.count)
            out.append(contentsOf: [UInt8((count >> 24) & 0xff), UInt8((count >> 16) & 0xff),
                                    UInt8((count >> 8) & 0xff), UInt8(count & 0xff)])
            out.append(field)
        }
        return out
    }

    /// Everything both sides know before any share is computed.
    static func context(
        mode: DeviceLinkHandshakeMessage.Mode, initiatorId: String, responderId: String,
        initiatorNonce: Data, responderNonce: Data, pairingId: Data
    ) -> Data {
        joined([
            Data(label.utf8), Data(mode.rawValue.utf8), Data(String(DeviceLinkProtocol.version).utf8),
            Data(initiatorId.utf8), Data(responderId.utf8), initiatorNonce, responderNonce, pairingId,
        ])
    }

    static func transcript(context: Data, initiatorShare: Data, responderShare: Data) -> Data {
        Data(SHA256.hash(data: joined([context, initiatorShare, responderShare])))
    }

    /// The point both sides start from when pairing. It depends on the
    /// code and on this attempt's nonces, and nobody knows its relation
    /// to any other point, which is what gives one guess per attempt.
    static func pairingBase(stretchedCode: Data, context: Data) -> Data {
        Data(SHA512.hash(data: joined([Data("AiGoodbye device link base".utf8), stretchedCode, context]))
            .prefix(pointBytes))
    }

    /// X25519: `point` multiplied by `secret`.
    static func multiply(_ secret: Curve25519.KeyAgreement.PrivateKey, _ point: Data) throws -> Data {
        guard point.count == pointBytes else { throw DeviceLinkError.malformed }
        let bytes: Data
        do {
            let shared = try secret.sharedSecretFromKeyAgreement(
                with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: point))
            bytes = shared.withUnsafeBytes { Data($0) }
        } catch {
            throw DeviceLinkError.malformed
        }
        // A point of small order gives zeros whatever the secret is. A
        // peer that sends one would get a key that does not depend on the
        // code at all, so such a share ends the handshake.
        guard bytes.contains(where: { $0 != 0 }) else { throw DeviceLinkError.malformed }
        return bytes
    }

    static func key(_ purpose: String, exchanged: Data, shared: Data, transcript: Data, bytes: Int = 32) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: exchanged),
            salt: shared,
            info: joined([Data(label.utf8), Data(purpose.utf8), transcript]),
            outputByteCount: bytes
        )
    }

    static func proof(_ key: SymmetricKey, transcript: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: transcript, using: key))
    }

    static func isValid(_ proof: Data, key: SymmetricKey, transcript: Data) -> Bool {
        // Compares in constant time.
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: transcript, using: key)
    }

    /// A short, non-secret tag for a device, for the Bonjour record: a
    /// paired device is recognised by it even after it was renamed.
    static func tag(forDeviceId id: String) -> String {
        SHA256.hash(data: Data(("AiGoodbye device tag " + id).utf8)).prefix(6)
            .map { String(format: "%02x", $0) }.joined()
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}

/// The keys one handshake produces, by purpose.
private nonisolated struct DeviceLinkKeySet {
    var initiatorProof: SymmetricKey
    var responderProof: SymmetricKey
    var initiatorSends: SymmetricKey
    var responderSends: SymmetricKey
    var longTerm: SymmetricKey
    var pairingId: Data

    init(exchanged: Data, shared: Data, transcript: Data) {
        func key(_ purpose: String, bytes: Int = 32) -> SymmetricKey {
            DeviceLinkCrypto.key(purpose, exchanged: exchanged, shared: shared, transcript: transcript, bytes: bytes)
        }
        initiatorProof = key("initiator proof")
        responderProof = key("responder proof")
        initiatorSends = key("initiator sends")
        responderSends = key("responder sends")
        longTerm = key("long-term key")
        pairingId = key("pairing id", bytes: DeviceLinkCrypto.pairingIdBytes).withUnsafeBytes { Data($0) }
    }
}

// MARK: - The side that connects (the asking device)

nonisolated struct DeviceLinkInitiator: Sendable {

    nonisolated enum Purpose: Sendable {
        case pair(code: String)
        case resume(pairingId: Data, key: SymmetricKey)
    }

    private let purpose: Purpose
    private let deviceId: String
    private let nonce = DeviceLinkCrypto.randomBytes(DeviceLinkCrypto.nonceBytes)
    private let secret = Curve25519.KeyAgreement.PrivateKey()
    private var pending: (keys: DeviceLinkKeySet, transcript: Data, peerId: String)?
    private(set) var outcome: DeviceLinkHandshakeOutcome?

    init(purpose: Purpose, deviceId: String) {
        self.purpose = purpose
        self.deviceId = deviceId
    }

    func hello() -> DeviceLinkHandshakeMessage.Hello {
        switch purpose {
        case .pair:
            return .init(version: DeviceLinkProtocol.version, mode: .pair, deviceId: deviceId, nonce: nonce)
        case .resume(let pairingId, _):
            return .init(version: DeviceLinkProtocol.version, mode: .resume, deviceId: deviceId, nonce: nonce,
                         pairingId: pairingId, share: secret.publicKey.rawRepresentation)
        }
    }

    mutating func receive(_ challenge: DeviceLinkHandshakeMessage.Challenge) throws -> DeviceLinkHandshakeMessage.Response {
        guard challenge.version == DeviceLinkProtocol.version else { throw DeviceLinkError.incompatibleVersion }
        guard challenge.nonce.count == DeviceLinkCrypto.nonceBytes, challenge.deviceId.count <= 64 else {
            throw DeviceLinkError.malformed
        }
        switch purpose {
        case .pair(let code):
            let stretched = try DeviceLinkCrypto.stretched(code: code)
            let context = DeviceLinkCrypto.context(
                mode: .pair, initiatorId: deviceId, responderId: challenge.deviceId,
                initiatorNonce: nonce, responderNonce: challenge.nonce, pairingId: Data())
            let base = DeviceLinkCrypto.pairingBase(stretchedCode: stretched, context: context)
            let share = try DeviceLinkCrypto.multiply(secret, base)
            let exchanged = try DeviceLinkCrypto.multiply(secret, challenge.share)
            let transcript = DeviceLinkCrypto.transcript(
                context: context, initiatorShare: share, responderShare: challenge.share)
            let keys = DeviceLinkKeySet(exchanged: exchanged, shared: stretched, transcript: transcript)
            pending = (keys, transcript, challenge.deviceId)
            return .init(share: share, confirm: DeviceLinkCrypto.proof(keys.initiatorProof, transcript: transcript))

        case .resume(let pairingId, let key):
            let context = DeviceLinkCrypto.context(
                mode: .resume, initiatorId: deviceId, responderId: challenge.deviceId,
                initiatorNonce: nonce, responderNonce: challenge.nonce, pairingId: pairingId)
            let exchanged = try DeviceLinkCrypto.multiply(secret, challenge.share)
            let transcript = DeviceLinkCrypto.transcript(
                context: context, initiatorShare: secret.publicKey.rawRepresentation, responderShare: challenge.share)
            let keys = DeviceLinkKeySet(
                exchanged: exchanged, shared: key.withUnsafeBytes { Data($0) }, transcript: transcript)
            guard let confirm = challenge.confirm,
                  DeviceLinkCrypto.isValid(confirm, key: keys.responderProof, transcript: transcript) else {
                throw DeviceLinkError.notPaired
            }
            outcome = DeviceLinkHandshakeOutcome(
                peerDeviceId: challenge.deviceId, pairingId: pairingId, newKey: nil,
                sendKey: keys.initiatorSends, receiveKey: keys.responderSends)
            return .init(share: nil, confirm: DeviceLinkCrypto.proof(keys.initiatorProof, transcript: transcript))
        }
    }

    /// Pairing only: the serving device's proof that it had the same code.
    mutating func receive(_ finish: DeviceLinkHandshakeMessage.Finish) throws {
        guard let pending,
              DeviceLinkCrypto.isValid(finish.confirm, key: pending.keys.responderProof, transcript: pending.transcript) else {
            throw DeviceLinkError.wrongCode
        }
        outcome = DeviceLinkHandshakeOutcome(
            peerDeviceId: pending.peerId, pairingId: pending.keys.pairingId, newKey: pending.keys.longTerm,
            sendKey: pending.keys.initiatorSends, receiveKey: pending.keys.responderSends)
    }

    var isPairing: Bool {
        if case .pair = purpose { return true }
        return false
    }
}

// MARK: - The side that listens (the serving device)

nonisolated struct DeviceLinkResponder: Sendable {

    private let deviceId: String
    private let nonce = DeviceLinkCrypto.randomBytes(DeviceLinkCrypto.nonceBytes)
    private let secret = Curve25519.KeyAgreement.PrivateKey()
    private var pairing: (context: Data, stretched: Data, share: Data, peerId: String)?
    private var resuming: (keys: DeviceLinkKeySet, transcript: Data, peerId: String, pairingId: Data)?
    private(set) var outcome: DeviceLinkHandshakeOutcome?

    init(deviceId: String) {
        self.deviceId = deviceId
    }

    /// - Parameters:
    ///   - pairingCode: the code on this device's screen, when it is
    ///     showing one.
    ///   - key: the stored key for `hello.pairingId`, when there is one.
    mutating func receive(
        _ hello: DeviceLinkHandshakeMessage.Hello, pairingCode: String?, key: SymmetricKey?
    ) throws -> DeviceLinkHandshakeMessage.Challenge {
        guard hello.version == DeviceLinkProtocol.version else { throw DeviceLinkError.incompatibleVersion }
        guard hello.nonce.count == DeviceLinkCrypto.nonceBytes, hello.deviceId.count <= 64 else {
            throw DeviceLinkError.malformed
        }
        switch hello.mode {
        case .pair:
            guard let pairingCode else { throw DeviceLinkError.pairingClosed }
            let stretched = try DeviceLinkCrypto.stretched(code: pairingCode)
            let context = DeviceLinkCrypto.context(
                mode: .pair, initiatorId: hello.deviceId, responderId: deviceId,
                initiatorNonce: hello.nonce, responderNonce: nonce, pairingId: Data())
            let base = DeviceLinkCrypto.pairingBase(stretchedCode: stretched, context: context)
            let share = try DeviceLinkCrypto.multiply(secret, base)
            pairing = (context, stretched, share, hello.deviceId)
            return .init(version: DeviceLinkProtocol.version, deviceId: deviceId, nonce: nonce, share: share)

        case .resume:
            guard let key, let pairingId = hello.pairingId, pairingId.count == DeviceLinkCrypto.pairingIdBytes,
                  let peerShare = hello.share else {
                throw DeviceLinkError.notPaired
            }
            let context = DeviceLinkCrypto.context(
                mode: .resume, initiatorId: hello.deviceId, responderId: deviceId,
                initiatorNonce: hello.nonce, responderNonce: nonce, pairingId: pairingId)
            let exchanged = try DeviceLinkCrypto.multiply(secret, peerShare)
            let share = secret.publicKey.rawRepresentation
            let transcript = DeviceLinkCrypto.transcript(context: context, initiatorShare: peerShare, responderShare: share)
            let keys = DeviceLinkKeySet(
                exchanged: exchanged, shared: key.withUnsafeBytes { Data($0) }, transcript: transcript)
            resuming = (keys, transcript, hello.deviceId, pairingId)
            return .init(version: DeviceLinkProtocol.version, deviceId: deviceId, nonce: nonce, share: share,
                         confirm: DeviceLinkCrypto.proof(keys.responderProof, transcript: transcript))
        }
    }

    /// The initiator's proof. Returns the reply that completes a pairing;
    /// a resumed connection needs none.
    mutating func receive(_ response: DeviceLinkHandshakeMessage.Response) throws -> DeviceLinkHandshakeMessage.Finish? {
        if let pairing {
            guard let peerShare = response.share else { throw DeviceLinkError.malformed }
            let exchanged = try DeviceLinkCrypto.multiply(secret, peerShare)
            let transcript = DeviceLinkCrypto.transcript(
                context: pairing.context, initiatorShare: peerShare, responderShare: pairing.share)
            let keys = DeviceLinkKeySet(exchanged: exchanged, shared: pairing.stretched, transcript: transcript)
            guard DeviceLinkCrypto.isValid(response.confirm, key: keys.initiatorProof, transcript: transcript) else {
                throw DeviceLinkError.wrongCode
            }
            outcome = DeviceLinkHandshakeOutcome(
                peerDeviceId: pairing.peerId, pairingId: keys.pairingId, newKey: keys.longTerm,
                sendKey: keys.responderSends, receiveKey: keys.initiatorSends)
            return .init(confirm: DeviceLinkCrypto.proof(keys.responderProof, transcript: transcript))
        }
        guard let resuming,
              DeviceLinkCrypto.isValid(response.confirm, key: resuming.keys.initiatorProof, transcript: resuming.transcript) else {
            throw DeviceLinkError.notPaired
        }
        outcome = DeviceLinkHandshakeOutcome(
            peerDeviceId: resuming.peerId, pairingId: resuming.pairingId, newKey: nil,
            sendKey: resuming.keys.responderSends, receiveKey: resuming.keys.initiatorSends)
        return nil
    }
}

// MARK: - Sealing

/// One direction of a sealed connection. Each frame is sealed under the
/// next number; the receiver expects the same number, so a frame cannot
/// be replayed, left out or moved.
nonisolated struct DeviceLinkCipher: Sendable {
    static let tagBytes = 16

    private let key: SymmetricKey
    private var counter: UInt64 = 0

    init(key: SymmetricKey) {
        self.key = key
    }

    private func nonce() throws -> ChaChaPoly.Nonce {
        var bytes = Data(repeating: 0, count: 4)
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8((counter >> UInt64(shift)) & 0xff))
        }
        return try ChaChaPoly.Nonce(data: bytes)
    }

    mutating func seal(_ plaintext: Data) throws -> Data {
        let box = try ChaChaPoly.seal(plaintext, using: key, nonce: nonce())
        counter += 1
        // Built up from empty: the box's parts are slices of one buffer,
        // and joined directly the result would not start at index 0.
        var sealed = Data(capacity: box.ciphertext.count + Self.tagBytes)
        sealed.append(box.ciphertext)
        sealed.append(box.tag)
        return sealed
    }

    mutating func open(_ sealed: Data) throws -> Data {
        guard sealed.count >= Self.tagBytes else { throw DeviceLinkError.malformed }
        do {
            let box = try ChaChaPoly.SealedBox(
                nonce: nonce(), ciphertext: sealed.dropLast(Self.tagBytes), tag: sealed.suffix(Self.tagBytes))
            let plaintext = try ChaChaPoly.open(box, using: key)
            counter += 1
            return plaintext
        } catch {
            throw DeviceLinkError.malformed
        }
    }
}
