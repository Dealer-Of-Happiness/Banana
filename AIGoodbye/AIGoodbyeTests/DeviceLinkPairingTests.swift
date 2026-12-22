//
//  DeviceLinkPairingTests.swift
//  AIGoodbyeTests
//
//  How two devices come to trust each other and what that trust rests
//  on: the right code pairs and a wrong one does not, a later connection
//  needs the stored key and nothing else, a recorded exchange is worth
//  nothing when played back, and a sealed message opens once, in its
//  place, unaltered.
//

import Foundation
import CryptoKit
import Testing
@testable import AIGoodbye

struct DeviceLinkPairingTests {

    private typealias Message = DeviceLinkHandshakeMessage

    /// A whole pairing, both sides in one place.
    private func pair(
        typed: String, shown: String
    ) throws -> (asking: DeviceLinkHandshakeOutcome, serving: DeviceLinkHandshakeOutcome) {
        var initiator = DeviceLinkInitiator(purpose: .pair(code: typed), deviceId: "asking-device")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        let challenge = try responder.receive(initiator.hello(), pairingCode: shown, key: nil)
        let response = try initiator.receive(challenge)
        let finish = try #require(try responder.receive(response))
        try initiator.receive(finish)
        return (try #require(initiator.outcome), try #require(responder.outcome))
    }

    private func bytes(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }

    // MARK: Pairing with the code

    @Test func theRightCodeGivesBothSidesTheSameKeys() throws {
        let (asking, serving) = try pair(typed: "481516", shown: "481516")
        #expect(asking.pairingId == serving.pairingId)
        #expect(asking.pairingId.count == DeviceLinkCrypto.pairingIdBytes)
        #expect(asking.peerDeviceId == "serving-device")
        #expect(serving.peerDeviceId == "asking-device")
        // The key both keep for later, and the keys of this connection:
        // what one side sends with, the other receives with.
        let kept = try #require(asking.newKey)
        #expect(bytes(kept) == bytes(try #require(serving.newKey)))
        #expect(bytes(asking.sendKey) == bytes(serving.receiveKey))
        #expect(bytes(asking.receiveKey) == bytes(serving.sendKey))
        #expect(bytes(asking.sendKey) != bytes(asking.receiveKey))
        #expect(bytes(kept) != bytes(asking.sendKey))
    }

    @Test func aWrongCodeIsRefusedByTheServingDevice() throws {
        var initiator = DeviceLinkInitiator(purpose: .pair(code: "000000"), deviceId: "asking-device")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        let challenge = try responder.receive(initiator.hello(), pairingCode: "481516", key: nil)
        let response = try initiator.receive(challenge)
        #expect(throws: DeviceLinkError.wrongCode) { _ = try responder.receive(response) }
        #expect(responder.outcome == nil)
        #expect(initiator.outcome == nil)
    }

    @Test func aDeviceThatDoesNotKnowTheCodeCannotPoseAsTheServingOne() throws {
        // Someone on the network answers in the Mac's place, guessing.
        var initiator = DeviceLinkInitiator(purpose: .pair(code: "481516"), deviceId: "asking-device")
        var impostor = DeviceLinkResponder(deviceId: "serving-device")
        let challenge = try impostor.receive(initiator.hello(), pairingCode: "123456", key: nil)
        _ = try initiator.receive(challenge)
        // It cannot produce the proof the asking device waits for.
        let forged = Message.Finish(confirm: DeviceLinkCrypto.randomBytes(32))
        #expect(throws: DeviceLinkError.wrongCode) { try initiator.receive(forged) }
        #expect(initiator.outcome == nil)
    }

    @Test func pairingIsRefusedWhileNoCodeIsOnScreen() {
        let initiator = DeviceLinkInitiator(purpose: .pair(code: "481516"), deviceId: "asking-device")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        #expect(throws: DeviceLinkError.pairingClosed) {
            _ = try responder.receive(initiator.hello(), pairingCode: nil, key: nil)
        }
    }

    @Test func twoPairingsWithTheSameCodeShareNoKey() throws {
        let first = try pair(typed: "481516", shown: "481516")
        let second = try pair(typed: "481516", shown: "481516")
        #expect(first.asking.pairingId != second.asking.pairingId)
        #expect(bytes(try #require(first.asking.newKey)) != bytes(try #require(second.asking.newKey)))
        #expect(bytes(first.asking.sendKey) != bytes(second.asking.sendKey))
    }

    @Test func aRecordedPairingPlayedBackIsWorthNothing() throws {
        // Everything the asking device said in a successful pairing...
        var initiator = DeviceLinkInitiator(purpose: .pair(code: "481516"), deviceId: "asking-device")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        let hello = initiator.hello()
        let response = try initiator.receive(try responder.receive(hello, pairingCode: "481516", key: nil))
        _ = try responder.receive(response)

        // ...sent again, word for word, while the same code is still on
        // screen: the serving device's part is new each time, so the old
        // proof does not fit.
        var again = DeviceLinkResponder(deviceId: "serving-device")
        _ = try again.receive(hello, pairingCode: "481516", key: nil)
        #expect(throws: DeviceLinkError.wrongCode) { _ = try again.receive(response) }
        #expect(again.outcome == nil)
    }

    @Test func aShareThatWouldMakeTheKeyIndependentOfTheCodeEndsTheHandshake() throws {
        // Points of small order: multiplied by any secret they give zero,
        // so the "shared" key would be the same for every code.
        let zero = Data(count: 32)
        var one = Data(count: 32)
        one[0] = 1
        for point in [zero, one] {
            var initiator = DeviceLinkInitiator(purpose: .pair(code: "481516"), deviceId: "asking-device")
            var responder = DeviceLinkResponder(deviceId: "serving-device")
            var challenge = try responder.receive(initiator.hello(), pairingCode: "481516", key: nil)
            challenge.share = point
            #expect(throws: DeviceLinkError.malformed) { _ = try initiator.receive(challenge) }

            var honest = DeviceLinkInitiator(purpose: .pair(code: "481516"), deviceId: "asking-device")
            var target = DeviceLinkResponder(deviceId: "serving-device")
            var response = try honest.receive(try target.receive(honest.hello(), pairingCode: "481516", key: nil))
            response.share = point
            #expect(throws: DeviceLinkError.malformed) { _ = try target.receive(response) }
        }
    }

    @Test func anythingChangedOnTheWayBreaksThePairing() throws {
        // The device's name for itself, swapped by someone in between.
        var initiator = DeviceLinkInitiator(purpose: .pair(code: "481516"), deviceId: "asking-device")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        var challenge = try responder.receive(initiator.hello(), pairingCode: "481516", key: nil)
        challenge.deviceId = "someone-else"
        let response = try initiator.receive(challenge)
        #expect(throws: DeviceLinkError.wrongCode) { _ = try responder.receive(response) }

        // A different protocol version is said, not guessed around.
        var newer = DeviceLinkInitiator(purpose: .pair(code: "481516"), deviceId: "asking-device").hello()
        newer.version = DeviceLinkProtocol.version + 1
        var strict = DeviceLinkResponder(deviceId: "serving-device")
        #expect(throws: DeviceLinkError.incompatibleVersion) {
            _ = try strict.receive(newer, pairingCode: "481516", key: nil)
        }
    }

    @Test func theStartingPointDependsOnTheCodeAndOnTheAttempt() throws {
        let stretched = try DeviceLinkCrypto.stretched(code: "481516")
        let other = try DeviceLinkCrypto.stretched(code: "481517")
        #expect(stretched.count == 32)
        #expect(stretched != other)
        // The same code always stretches to the same bytes, or the two
        // devices could never agree.
        #expect(stretched == (try DeviceLinkCrypto.stretched(code: "481516")))
        let context = Data("attempt one".utf8)
        let base = DeviceLinkCrypto.pairingBase(stretchedCode: stretched, context: context)
        #expect(base.count == DeviceLinkCrypto.pointBytes)
        #expect(base != DeviceLinkCrypto.pairingBase(stretchedCode: other, context: context))
        #expect(base != DeviceLinkCrypto.pairingBase(stretchedCode: stretched, context: Data("attempt two".utf8)))
    }

    @Test func joinedFieldsCannotBeConfusedWithOneAnother() {
        let ab = DeviceLinkCrypto.joined([Data("ab".utf8), Data("c".utf8)])
        let bc = DeviceLinkCrypto.joined([Data("a".utf8), Data("bc".utf8)])
        #expect(ab != bc)
    }

    // MARK: Later connections, with the stored key

    private func resume(
        askingKey: SymmetricKey, servingKey: SymmetricKey?, pairingId: Data
    ) throws -> (asking: DeviceLinkHandshakeOutcome, serving: DeviceLinkHandshakeOutcome) {
        var initiator = DeviceLinkInitiator(purpose: .resume(pairingId: pairingId, key: askingKey), deviceId: "asking-device")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        let challenge = try responder.receive(initiator.hello(), pairingCode: nil, key: servingKey)
        let response = try initiator.receive(challenge)
        let finish = try responder.receive(response)
        #expect(finish == nil)
        return (try #require(initiator.outcome), try #require(responder.outcome))
    }

    @Test func pairedDevicesReconnectWithTheStoredKeyAndNoCode() throws {
        let paired = try pair(typed: "481516", shown: "481516").asking
        let key = try #require(paired.newKey)
        let first = try resume(askingKey: key, servingKey: key, pairingId: paired.pairingId)
        #expect(first.asking.newKey == nil && first.serving.newKey == nil)
        #expect(first.asking.pairingId == paired.pairingId)
        #expect(bytes(first.asking.sendKey) == bytes(first.serving.receiveKey))
        #expect(bytes(first.asking.receiveKey) == bytes(first.serving.sendKey))
        // Every connection has keys of its own: yesterday's recording
        // does not open with today's.
        let second = try resume(askingKey: key, servingKey: key, pairingId: paired.pairingId)
        #expect(bytes(first.asking.sendKey) != bytes(second.asking.sendKey))
        #expect(bytes(first.asking.sendKey) != bytes(key))
    }

    @Test func aDeviceWithoutTheStoredKeyIsNotLetIn() throws {
        let pairingId = DeviceLinkCrypto.randomBytes(DeviceLinkCrypto.pairingIdBytes)
        let real = SymmetricKey(size: .bits256)
        let guess = SymmetricKey(size: .bits256)

        // The asking side has the wrong key: its proof fails.
        var intruder = DeviceLinkInitiator(purpose: .resume(pairingId: pairingId, key: guess), deviceId: "intruder")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        let challenge = try responder.receive(intruder.hello(), pairingCode: nil, key: real)
        // It can tell at once that the other side holds a different key,
        // and even if it carried on, its own proof would not pass.
        #expect(throws: DeviceLinkError.notPaired) { _ = try intruder.receive(challenge) }
        let forged = Message.Response(share: nil, confirm: DeviceLinkCrypto.randomBytes(32))
        #expect(throws: DeviceLinkError.notPaired) { _ = try responder.receive(forged) }
        #expect(responder.outcome == nil)

        // The serving side does not know the pairing at all.
        let stranger = DeviceLinkInitiator(purpose: .resume(pairingId: pairingId, key: real), deviceId: "asking-device")
        var forgetful = DeviceLinkResponder(deviceId: "serving-device")
        #expect(throws: DeviceLinkError.notPaired) {
            _ = try forgetful.receive(stranger.hello(), pairingCode: nil, key: nil)
        }
    }

    @Test func aRecordedReconnectionPlayedBackIsRefused() throws {
        let key = SymmetricKey(size: .bits256)
        let pairingId = DeviceLinkCrypto.randomBytes(DeviceLinkCrypto.pairingIdBytes)
        var initiator = DeviceLinkInitiator(purpose: .resume(pairingId: pairingId, key: key), deviceId: "asking-device")
        var responder = DeviceLinkResponder(deviceId: "serving-device")
        let hello = initiator.hello()
        let response = try initiator.receive(try responder.receive(hello, pairingCode: nil, key: key))
        _ = try responder.receive(response)

        var again = DeviceLinkResponder(deviceId: "serving-device")
        _ = try again.receive(hello, pairingCode: nil, key: key)
        #expect(throws: DeviceLinkError.notPaired) { _ = try again.receive(response) }
    }

    // MARK: Sealed messages

    private func ciphers() -> (sealing: DeviceLinkCipher, opening: DeviceLinkCipher) {
        let key = SymmetricKey(size: .bits256)
        return (DeviceLinkCipher(key: key), DeviceLinkCipher(key: key))
    }

    @Test func sealedMessagesOpenInOrder() throws {
        var (sealing, opening) = ciphers()
        for text in ["Lindau", "Bregenz", "Konstanz"] {
            let sealed = try sealing.seal(Data(text.utf8))
            #expect(sealed.count == text.utf8.count + DeviceLinkCipher.tagBytes)
            #expect(try opening.open(sealed) == Data(text.utf8))
        }
    }

    @Test func aReplayedMessageDoesNotOpenASecondTime() throws {
        var (sealing, opening) = ciphers()
        let sealed = try sealing.seal(Data("delete nothing".utf8))
        _ = try opening.open(sealed)
        #expect(throws: DeviceLinkError.malformed) { _ = try opening.open(sealed) }
    }

    @Test func aMessageOutOfItsPlaceDoesNotOpen() throws {
        var (sealing, opening) = ciphers()
        let first = try sealing.seal(Data("one".utf8))
        let second = try sealing.seal(Data("two".utf8))
        // The second arrives first (or the first was dropped on the way).
        #expect(throws: DeviceLinkError.malformed) { _ = try opening.open(second) }
        // The refused one changed nothing: the right one still opens.
        #expect(try opening.open(first) == Data("one".utf8))
        #expect(try opening.open(second) == Data("two".utf8))
    }

    @Test func anAlteredOrForeignMessageDoesNotOpen() throws {
        var (sealing, opening) = ciphers()
        var sealed = try sealing.seal(Data("Lindau".utf8))
        #expect(sealed.startIndex == 0)
        sealed[sealed.startIndex] ^= 0x01
        #expect(throws: DeviceLinkError.malformed) { _ = try opening.open(sealed) }
        #expect(throws: DeviceLinkError.malformed) { _ = try opening.open(Data([1, 2, 3])) }

        var stranger = DeviceLinkCipher(key: SymmetricKey(size: .bits256))
        let foreign = try stranger.seal(Data("Lindau".utf8))
        #expect(throws: DeviceLinkError.malformed) { _ = try opening.open(foreign) }
    }

    @Test func theSameTextSealsDifferentlyEachTime() throws {
        var (sealing, _) = ciphers()
        let first = try sealing.seal(Data("Lindau".utf8))
        let second = try sealing.seal(Data("Lindau".utf8))
        #expect(first != second)
    }

    // MARK: The code itself

    @Test func aPairingCodeIsSixDigits() {
        var seen = Set<String>()
        for _ in 0..<200 {
            let code = DeviceLinkCrypto.newPairingCode()
            #expect(DeviceLinkCrypto.isPlausibleCode(code))
            seen.insert(code)
        }
        // Not the same one every time.
        #expect(seen.count > 150)
        #expect(DeviceLinkCrypto.displayed("048151") == "048 151")
    }

    @Test func aTypedCodeIsReadWhateverKeyboardItCameFrom() {
        #expect(DeviceLinkCrypto.normalizedCode("481 516") == "481516")
        #expect(DeviceLinkCrypto.normalizedCode(" 481-516\n") == "481516")
        // Arabic-Indic and full-width digits.
        #expect(DeviceLinkCrypto.normalizedCode("\u{664}\u{668}\u{661}\u{665}\u{661}\u{666}") == "481516")
        #expect(DeviceLinkCrypto.normalizedCode("\u{FF14}\u{FF18}\u{FF11}\u{FF15}\u{FF11}\u{FF16}") == "481516")
        #expect(!DeviceLinkCrypto.isPlausibleCode("48151"))
        #expect(!DeviceLinkCrypto.isPlausibleCode("4815161"))
        #expect(!DeviceLinkCrypto.isPlausibleCode("48a516"))
    }

    @Test func aDevicesTagIsStableAndSaysNothingAboutItsId() {
        let id = UUID().uuidString
        let tag = DeviceLinkCrypto.tag(forDeviceId: id)
        #expect(tag == DeviceLinkCrypto.tag(forDeviceId: id))
        #expect(tag.count == 12)
        #expect(!id.lowercased().contains(tag))
        #expect(tag != DeviceLinkCrypto.tag(forDeviceId: UUID().uuidString))
    }
}
