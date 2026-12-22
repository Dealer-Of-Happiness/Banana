//
//  DeviceLinkProtocolTests.swift
//  AIGoodbyeTests
//
//  The wire format of the link between a user's own devices: frames with
//  their length in front and a limit on it, the messages inside, how a
//  growing answer is sent as its new end only, and what a request may
//  carry at most.
//

import Foundation
import Testing
@testable import AIGoodbye

struct DeviceLinkFrameTests {

    /// What asking for the next frame fails with, if it fails.
    private func failure(of framer: inout DeviceLinkFramer, limit: Int) -> DeviceLinkError? {
        do {
            _ = try framer.next(limit: limit)
            return nil
        } catch {
            return error as? DeviceLinkError
        }
    }

    @Test func framesSurviveBeingCutAnywhere() throws {
        let payloads = [Data("a".utf8), Data(repeating: 7, count: 300), Data("Bregenz".utf8)]
        let wire = payloads.map(DeviceLinkFramer.frame).reduce(Data(), +)
        // Fed three bytes at a time: a header is split, and so is a body.
        var framer = DeviceLinkFramer()
        var received: [Data] = []
        var offset = 0
        while offset < wire.count {
            let end = min(offset + 3, wire.count)
            framer.append(wire.subdata(in: offset..<end))
            offset = end
            while let frame = try framer.next(limit: 1_000) { received.append(frame) }
        }
        #expect(received == payloads)
        #expect(framer.pendingBytes == 0)
    }

    @Test func anIncompleteFrameIsNotHandedOver() throws {
        var framer = DeviceLinkFramer()
        let framed = DeviceLinkFramer.frame(Data("Konstanz".utf8))
        framer.append(framed.dropLast(1))
        let early = try framer.next(limit: 100)
        #expect(early == nil)
        framer.append(framed.suffix(1))
        let whole = try framer.next(limit: 100)
        #expect(whole == Data("Konstanz".utf8))
    }

    @Test func anOversizedFrameIsRefusedWhenItsLengthArrives() {
        // Four bytes announcing a gigabyte, and not one byte of it yet:
        // the refusal must not wait for the body.
        var framer = DeviceLinkFramer()
        framer.append(Data([0x40, 0x00, 0x00, 0x00]))
        #expect(failure(of: &framer, limit: DeviceLinkProtocol.maxFrameBytes) == .frameTooLarge)
        #expect(framer.pendingBytes == DeviceLinkFramer.headerBytes)
    }

    @Test func aFrameOneByteOverTheLimitIsRefusedAndOneAtTheLimitPasses() throws {
        var framer = DeviceLinkFramer()
        framer.append(DeviceLinkFramer.frame(Data(repeating: 1, count: 64)))
        let atLimit = try framer.next(limit: 64)
        #expect(atLimit?.count == 64)
        framer.append(DeviceLinkFramer.frame(Data(repeating: 1, count: 65)))
        #expect(failure(of: &framer, limit: 64) == .frameTooLarge)
    }

    @Test func aHandshakeFrameMayNotBeAsLargeAsARequest() {
        var framer = DeviceLinkFramer()
        framer.append(DeviceLinkFramer.frame(Data(repeating: 0, count: DeviceLinkProtocol.maxHandshakeFrameBytes + 1)))
        #expect(failure(of: &framer, limit: DeviceLinkProtocol.maxHandshakeFrameBytes) == .frameTooLarge)
    }

    @Test func anEmptyFrameIsNotAMessage() {
        var framer = DeviceLinkFramer()
        framer.append(Data([0, 0, 0, 0]))
        #expect(failure(of: &framer, limit: 100) == .malformed)
    }
}

struct DeviceLinkMessageTests {

    private let request = DeviceLinkRequest(
        id: 7, modelId: "big-model", sessionId: "session-1",
        seed: DeviceLinkSeed(instructions: "Be brief.", history: [DeviceLinkTurn(role: "user", content: "Hallo")]),
        prompt: "Where is Lindau?", image: Data([1, 2, 3]), blocksCJK: true, blocksCyrillic: false,
        oneShot: nil)

    @Test func everyMessageComesBackAsItWasSent() throws {
        let model = DeviceLinkModelInfo(
            id: "big-model", name: "Big Model", sizeBytes: 17_000_000_000, supportsVision: true, contextWindow: 16_384)
        let messages: [DeviceLinkMessage] = [
            .hello(DeviceLinkIntroduction(deviceName: "Mac in Lindau", models: [model])),
            .unpair, .bye, .ping(id: 3), .pong(id: 3),
            .generate(request),
            .cancel(id: 7),
            .dropSession(sessionId: "session-1"),
            .models([model]),
            .started(id: 7), .working(id: 7),
            .append(id: 7, text: " am Bodensee"),
            .replace(id: 7, text: "Lindau liegt am Bodensee."),
            .finished(id: 7, reachedLimit: true),
            .failed(id: 7, code: .tooHot),
        ]
        for message in messages {
            #expect(try DeviceLinkMessage.decoded(DeviceLinkMessage.encoded(message)) == message)
        }
    }

    @Test func bytesThatAreNoMessageAreMalformedNotACrash() {
        #expect(throws: DeviceLinkError.malformed) { _ = try DeviceLinkMessage.decoded(Data("{\"readFile\":{}}".utf8)) }
        #expect(throws: DeviceLinkError.malformed) { _ = try DeviceLinkMessage.decoded(Data([0xff, 0x00, 0x12])) }
    }

    /// The protocol's whole vocabulary, by name: a prompt in, text out,
    /// and housekeeping. Nothing in it names a file, a chat or a memory;
    /// if a message that does is ever added, this list is where it shows.
    @Test func thereIsNoMessageThatAsksForAnythingButAnAnswer() throws {
        let everything: [DeviceLinkMessage] = [
            .hello(DeviceLinkIntroduction(deviceName: "", models: [])), .unpair, .bye, .generate(request),
            .cancel(id: 0), .dropSession(sessionId: ""), .models([]), .started(id: 0), .working(id: 0),
            .append(id: 0, text: ""), .replace(id: 0, text: ""), .finished(id: 0, reachedLimit: false),
            .failed(id: 0, code: .failed), .ping(id: 0), .pong(id: 0),
        ]
        let names = try everything.map { message -> String in
            let object = try JSONSerialization.jsonObject(with: DeviceLinkMessage.encoded(message)) as? [String: Any]
            return try #require(object?.keys.first)
        }
        #expect(Set(names) == [
            "hello", "unpair", "bye", "generate", "cancel", "dropSession", "models", "started", "working",
            "append", "replace", "finished", "failed", "ping", "pong",
        ])
    }

    @Test func aGrowingAnswerIsSentAsItsNewEndOnly() {
        #expect(DeviceLinkProtocol.update(from: "", to: "Lindau", id: 1) == .replace(id: 1, text: "Lindau"))
        #expect(DeviceLinkProtocol.update(from: "Lindau", to: "Lindau liegt", id: 1) == .append(id: 1, text: " liegt"))
        #expect(DeviceLinkProtocol.update(from: "Lindau", to: "Lindau", id: 1) == nil)
        // Text taken back (a "thinking" block removed): all of it again.
        #expect(DeviceLinkProtocol.update(from: "<think>hm", to: "Lindau", id: 1) == .replace(id: 1, text: "Lindau"))
        #expect(DeviceLinkProtocol.update(from: "Lindau liegt", to: "Lindau", id: 1) == .replace(id: 1, text: "Lindau"))
    }

    @Test func replayingTheUpdatesGivesEverySnapshotExactly() {
        // An accent arriving after its letter, an emoji built from parts,
        // Japanese, and a take-back in the middle.
        let snapshots = [
            "Cafe", "Cafe\u{301}", "Cafe\u{301} in Bregenz ", "Cafe\u{301} in Bregenz \u{1F468}",
            "Cafe\u{301} in Bregenz \u{1F468}\u{200D}\u{1F469}", "Kaffee", "Kaffee \u{6771}", "Kaffee \u{6771}\u{4EAC}",
        ]
        var sent = ""
        var shown = ""
        for snapshot in snapshots {
            switch DeviceLinkProtocol.update(from: sent, to: snapshot, id: 1) {
            case .append(_, let text): shown += text
            case .replace(_, let text): shown = text
            default: break
            }
            sent = snapshot
            #expect(shown == snapshot)
            #expect(Array(shown.utf8) == Array(snapshot.utf8))
        }
    }

    @Test func aRequestHasLimitsOnTextTurnsAndPicture() {
        #expect(request.isWithinLimits)

        var tooMuchText = request
        tooMuchText.prompt = String(repeating: "a", count: DeviceLinkProtocol.maxTextCharacters + 1)
        #expect(!tooMuchText.isWithinLimits)

        var longChat = request
        longChat.seed?.history = [DeviceLinkTurn(role: "user", content: String(repeating: "b", count: DeviceLinkProtocol.maxTextCharacters))]
        #expect(!longChat.isWithinLimits)

        var manyTurns = request
        manyTurns.seed?.history = Array(repeating: DeviceLinkTurn(role: "user", content: "x"), count: DeviceLinkProtocol.maxHistoryTurns + 1)
        #expect(!manyTurns.isWithinLimits)

        var bigPicture = request
        bigPicture.image = Data(count: DeviceLinkProtocol.maxImageBytes + 1)
        #expect(!bigPicture.isWithinLimits)
    }

    @Test func theLargestAllowedRequestFitsInOneFrame() throws {
        // A picture at its limit, base64 in JSON, sealed: still a frame.
        var largest = request
        largest.image = Data(repeating: 0xAB, count: DeviceLinkProtocol.maxImageBytes)
        largest.prompt = String(repeating: "c", count: DeviceLinkProtocol.maxTextCharacters - 100)
        largest.seed = nil
        #expect(largest.isWithinLimits)
        let encoded = try DeviceLinkMessage.encoded(.generate(largest))
        #expect(encoded.count + DeviceLinkCipher.tagBytes <= DeviceLinkProtocol.maxFrameBytes)
    }

    @Test func everyErrorHasWordsForThePersonUsingIt() {
        let errors: [DeviceLinkError] = [
            .closed, .frameTooLarge, .malformed, .timedOut, .incompatibleVersion, .wrongCode, .pairingClosed,
            .notPaired, .unreachable(device: "Mac in Lindau"), .dropped(device: "Mac in Lindau"),
        ] + [DeviceLinkFailureCode.busy, .tooHot, .modelDoesNotFit, .modelUnavailable, .sessionExpired, .cancelled,
             .tooLarge, .sharingStopped, .failed].map { DeviceLinkError.refused($0, device: "Mac in Lindau") }
        for error in errors {
            let words = error.errorDescription ?? ""
            #expect(words.count > 20)
            // No dashes in what the app says.
            #expect(!words.contains("\u{2014}") && !words.contains("\u{2013}"))
        }
        #expect(DeviceLinkError.dropped(device: "Mac in Lindau").errorDescription?.contains("Mac in Lindau") == true)
    }
}
