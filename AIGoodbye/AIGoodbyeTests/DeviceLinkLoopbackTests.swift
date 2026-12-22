//
//  DeviceLinkLoopbackTests.swift
//  AIGoodbyeTests
//
//  The link end to end, with both devices in one process: pairing through
//  the code, an answer streamed word by word from the serving side's
//  engine to the asking side, Stop, the refusals, and everything that can
//  go wrong on the line (cut, replayed, oversized, tampered with).
//
//  The engine here is scripted (`FakeLinkEngine`), so each test says
//  exactly what the serving device produces. The real engine on both
//  sides is in `DeviceLinkEngineTests`.
//

import Foundation
import CryptoKit
import Testing
import UIKit
@testable import AIGoodbye

@MainActor
struct DeviceLinkLoopbackTests {

    // MARK: Pairing

    @Test func pairingWithTheCodeMakesEachDeviceKnowTheOther() async throws {
        let rig = DeviceLinkRig()
        #expect(rig.askingStore.peers.isEmpty && rig.servingStore.peers.isEmpty)
        let peer = try await rig.pair()

        // The asking device knows the serving one by its name, with what
        // it offers.
        #expect(peer.role == .serves)
        #expect(peer.name == "Mac in Lindau")
        #expect(peer.models.map(\.id) == ["big-model"])
        #expect(rig.client.reach[peer.id] == .connected)

        // The serving device knows the asking one, under the same id,
        // and learns its name from its first message.
        #expect(await eventually { rig.servingStore.peers.first?.name == "Mara's iPhone" })
        let guest = try #require(rig.servingStore.peers.first)
        #expect(guest.id == peer.id)
        #expect(guest.role == .asks)
        #expect(rig.server.guests.map(\.name) == ["Mara's iPhone"])

        // Both hold the same key, and pairing closed by itself.
        let askingKey = try #require(rig.askingStore.key(for: peer.pairingId))
        let servingKey = try #require(rig.servingStore.key(for: peer.pairingId))
        #expect(askingKey.withUnsafeBytes { Data($0) } == servingKey.withUnsafeBytes { Data($0) })
        #expect(rig.server.pairingCode == nil)
    }

    @Test func aWrongCodePairsNothingAndUsesTheCodeUp() async throws {
        let rig = DeviceLinkRig()
        rig.server.beginPairing()
        let shown = try #require(rig.server.pairingCode)
        let wrong = shown == "000000" ? "111111" : "000000"

        await #expect(throws: DeviceLinkError.wrongCode) {
            try await rig.client.pair(with: rig.device, code: wrong)
        }
        #expect(rig.askingStore.peers.isEmpty && rig.servingStore.peers.isEmpty)
        #expect(rig.server.guests.isEmpty)
        // The code that was on screen is gone: an attempt was made on it.
        #expect(await eventually { rig.server.pairingCode != nil && rig.server.pairingCode != shown })

        // The asking device does not send a refused code a second time.
        let connections = rig.wire.count
        await #expect(throws: DeviceLinkError.wrongCode) {
            try await rig.client.pair(with: rig.device, code: wrong)
        }
        #expect(rig.wire.count == connections)

        // The new code on screen works.
        let next = try #require(rig.server.pairingCode)
        let peer = try await rig.client.pair(with: rig.device, code: next)
        #expect(rig.askingStore.peer(id: peer.id) != nil)
    }

    @Test func pairingClosesAfterSeveralWrongCodes() async throws {
        let rig = DeviceLinkRig()
        rig.server.beginPairing()
        for attempt in 0..<DeviceLinkProtocol.pairingAttempts {
            // A different wrong code each time, as a guesser would.
            let guess = String(format: "9%05d", attempt)
            await #expect(throws: DeviceLinkError.self) {
                try await rig.client.pair(with: rig.device, code: guess)
            }
            _ = await eventually { rig.server.pairingCode != guess }
        }
        #expect(await eventually { rig.server.pairingCode == nil })
        #expect(rig.server.pairingWasLocked)
        await #expect(throws: DeviceLinkError.pairingClosed) {
            try await rig.client.pair(with: rig.device, code: "123456")
        }
        #expect(rig.servingStore.peers.isEmpty)
    }

    @Test func aCodeThatIsNotSixDigitsIsNotEvenSent() async throws {
        let rig = DeviceLinkRig()
        rig.server.beginPairing()
        await #expect(throws: DeviceLinkError.wrongCode) {
            try await rig.client.pair(with: rig.device, code: "12345")
        }
        #expect(rig.wire.count == 0)
    }

    // MARK: An answer, end to end

    @Test func anAnswerStreamsFromTheServingEngineToTheAskingDevice() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        #expect(model.backend == .deviceLink)
        #expect(model.name == "Big Model 27B · Mac in Lindau")

        try await rig.client.openSession(
            for: model, history: [("user", "Hallo"), ("assistant", "Hallo! Wie kann ich helfen?")],
            instructions: "You are AiGoodbye. The user lives in Bregenz.")
        rig.engine.pause = .milliseconds(40)
        let snapshots = try await rig.ask("Where is Lindau?", model: model)

        // Piece by piece, each snapshot the text so far. (Not "exactly
        // five": a reader that is busy for a moment sees the newest
        // snapshot and skips the one before, as the chat does.)
        #expect(snapshots.last == "Lindau lies on Lake Constance.")
        #expect(snapshots.count >= 3)
        for (earlier, later) in zip(snapshots, snapshots.dropFirst()) {
            #expect(later.hasPrefix(earlier) && later.count > earlier.count)
        }

        // The serving engine got the asking device's whole prompt: its
        // instructions, its chat so far, the question.
        let request = try #require(rig.engine.requests.first)
        #expect(request.modelId == "big-model")
        #expect(request.prompt == "Where is Lindau?")
        #expect(request.seed?.instructions == "You are AiGoodbye. The user lives in Bregenz.")
        #expect(request.seed?.history.map(\.content) == ["Hallo", "Hallo! Wie kann ich helfen?"])
        #expect(request.image == nil)
        #expect(rig.engine.finished == 1)
        #expect(await eventually { !rig.server.isAnswering })
        #expect(rig.client.answeringDeviceName == nil)
        #expect(rig.client.interruption == nil)
    }

    @Test func textTheEngineTakesBackIsTakenBackOnTheAskingDeviceToo() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.snapshots = ["<think>", "<think>Lindau...", "Lindau", "Lindau liegt am Bodensee."]
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        let snapshots = try await rig.ask("Wo liegt Lindau?", model: model)
        #expect(snapshots.last == "Lindau liegt am Bodensee.")
        #expect(!snapshots.contains { $0.contains("<think>") && $0.contains("Bodensee") })
    }

    @Test func aPictureTravelsWithTheQuestion() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        #expect(model.supportsVision)
        // Larger than the link carries: it arrives scaled down, upright.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 3_000, height: 1_500), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3_000, height: 1_500))
        }
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        _ = try await rig.ask("What is in this picture?", model: model, image: photo)

        let sent = try #require(rig.engine.requests.first?.image)
        let arrived = try #require(UIImage(data: sent))
        #expect(sent.count <= DeviceLinkProtocol.maxImageBytes)
        #expect(max(arrived.size.width, arrived.size.height) * arrived.scale <= DeviceLinkProtocol.maxImageEdge)
        #expect(arrived.size.width > arrived.size.height)
    }

    @Test func theSecondTurnContinuesTheSessionWithoutSendingTheChatAgain() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        try await rig.client.openSession(for: model, history: [("user", "Hallo")], instructions: "Be brief.")
        _ = try await rig.ask("Where is Lindau?", model: model)
        rig.engine.pieces = ["In ", "Bavaria."]
        let second = try await rig.ask("In which state?", model: model)
        #expect(second.last == "In Bavaria.")

        #expect(rig.engine.requests.count == 2)
        #expect(rig.engine.requests[0].seed != nil)
        #expect(rig.engine.requests[1].seed == nil)
        #expect(rig.engine.requests[0].sessionId == rig.engine.requests[1].sessionId)
        #expect(rig.engine.owners[0] == rig.engine.owners[1])
        #expect(rig.client.hasSession(for: model))
    }

    @Test func whenTheServingDeviceLostTheSessionTheChatIsSentAgain() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        try await rig.client.openSession(for: model, history: [("user", "Hallo")], instructions: "Be brief.")
        _ = try await rig.ask("Where is Lindau?", model: model)

        // Its own user asked something in between: the session is gone.
        rig.engine.heldSession = nil
        rig.engine.pieces = ["In ", "Bavaria."]
        let second = try await rig.ask("In which state?", model: model)
        #expect(second.last == "In Bavaria.")

        // Asked without the chat, told "expired", asked again with all
        // of it: the first exchange included.
        #expect(rig.engine.requests.count == 3)
        #expect(rig.engine.requests[1].seed == nil)
        let resent = try #require(rig.engine.requests[2].seed)
        #expect(resent.instructions == "Be brief.")
        #expect(resent.history.map(\.content) == ["Hallo", "Where is Lindau?", "Lindau lies on Lake Constance."])
        #expect(resent.history.map(\.role) == ["user", "user", "assistant"])
    }

    @Test func aSingleAnswerOutsideTheChatLeavesItsSessionAlone() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        let summary = await rig.client.complete(
            model: model, prompt: "Summarise.", instructions: "You summarise chats.", maxTokens: 400)
        #expect(summary == "A summary of the earlier turns.")
        let request = try #require(rig.engine.requests.first)
        #expect(request.oneShot == DeviceLinkOneShot(instructions: "You summarise chats.", maxTokens: 400))
        #expect(request.seed == nil)
        #expect(!rig.client.hasSession(for: model))
    }

    // MARK: Stopping

    @Test func stopOnTheAskingDeviceStopsTheModelOnTheServingOne() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.pieces = Array(repeating: "word ", count: 400)
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        var received = 0
        for try await _ in rig.client.respondStream(
            model: model, prompt: "Write a lot.", image: nil, blocksCJK: false, blocksCyrillic: false) {
            received += 1
            // The person presses Stop: the chat stops reading.
            if received == 3 { break }
        }
        #expect(await eventually { rig.engine.stoppedEarly == 1 })
        #expect(await eventually { !rig.server.isAnswering })
        #expect(rig.engine.finished == 0)
        // The other device's session ends in half an answer; the next
        // turn starts over from the saved chat.
        #expect(await eventually { !rig.client.hasSession(for: model) })
        // Stopping is not a failure: nothing is offered.
        #expect(rig.client.interruption == nil)

        // And the line is still good for the next question.
        rig.engine.pieces = ["Short."]
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        #expect(try await rig.ask("Again, briefly.", model: model).last == "Short.")
        #expect(rig.wire.count == 1)
    }

    @Test func stopOnTheServingDeviceEndsTheAnswerAndKeepsWhatArrived() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.pieces = Array(repeating: "word ", count: 400)
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        var last = ""
        var failure: DeviceLinkError?
        do {
            for try await snapshot in rig.client.respondStream(
                model: model, prompt: "Write a lot.", image: nil, blocksCJK: false, blocksCyrillic: false) {
                last = snapshot
                if snapshot.count >= 15, rig.server.isAnswering { rig.server.stopAnswering() }
            }
        } catch {
            failure = error as? DeviceLinkError
        }
        #expect(failure == .refused(.cancelled, device: "Mac in Lindau"))
        #expect(!last.isEmpty)
        #expect(rig.client.interruption?.keptPartialAnswer == true)
        #expect(await eventually { rig.engine.stoppedEarly == 1 })
    }

    // MARK: Refusals

    @Test func onlyOneRequestIsAnsweredAtATime() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.pieces = Array(repeating: "word ", count: 60)
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        async let first = rig.ask("First question.", model: model)
        #expect(await eventually { rig.server.isAnswering })
        // A second one while the first is being answered: refused, and
        // the first is not disturbed.
        let busy = await rig.client.complete(model: model, prompt: "Second.", instructions: "x", maxTokens: 10)
        #expect(busy == nil)
        let answer = try await first
        #expect(answer.last == rig.engine.fullAnswer)
        #expect(rig.engine.requests.count == 1)
    }

    @Test(arguments: [DeviceLinkFailureCode.tooHot, .modelDoesNotFit, .busy])
    func theServingDeviceRefusesAndSaysWhy(code: DeviceLinkFailureCode) async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.refusal = code
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        await #expect(throws: DeviceLinkError.refused(code, device: "Mac in Lindau")) {
            _ = try await rig.ask("Where is Lindau?", model: model)
        }
        // The engine was never started.
        #expect(rig.engine.requests.isEmpty)
        // Nothing arrived, so nothing is "kept"; the offer is still made.
        #expect(rig.client.interruption?.keptPartialAnswer == false)
        #expect(rig.client.interruption?.deviceName == "Mac in Lindau")
    }

    @Test func aModelThatIsNoLongerOfferedIsRefused() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        // Deleted on the serving device after the picker listed it.
        rig.engine.models = []
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        await #expect(throws: DeviceLinkError.refused(.modelUnavailable, device: "Mac in Lindau")) {
            _ = try await rig.ask("Where is Lindau?", model: model)
        }
    }

    @Test func aDeviceThatGetsHotMidAnswerStopsAndTheAskingDeviceKeepsThePart() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.failure = (after: 3, code: .tooHot)
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        var last = ""
        var failure: DeviceLinkError?
        do {
            for try await snapshot in rig.client.respondStream(
                model: model, prompt: "Where is Lindau?", image: nil, blocksCJK: false, blocksCyrillic: false) {
                last = snapshot
            }
        } catch {
            failure = error as? DeviceLinkError
        }
        #expect(failure == .refused(.tooHot, device: "Mac in Lindau"))
        #expect(last == "Lindau lies on ")
        #expect(rig.client.interruption == DeviceLinkClient.Interruption(
            deviceName: "Mac in Lindau",
            message: DeviceLinkError.refused(.tooHot, device: "Mac in Lindau").errorDescription ?? "",
            keptPartialAnswer: true))
    }

    @Test func theServingDevicesOwnUserComesFirst() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.pieces = Array(repeating: "word ", count: 400)
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        var failure: DeviceLinkError?
        do {
            for try await snapshot in rig.client.respondStream(
                model: model, prompt: "Write a lot.", image: nil, blocksCJK: false, blocksCyrillic: false) {
                // Someone at the Mac sends a message of their own.
                if snapshot.count >= 10, rig.server.isAnswering { rig.server.localUseBegan() }
            }
        } catch {
            failure = error as? DeviceLinkError
        }
        #expect(failure == .refused(.busy, device: "Mac in Lindau"))
        #expect(await eventually { rig.engine.stoppedEarly == 1 })
    }

    @Test func switchingSharingOffEndsTheAnswerAndSaysSo() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.pieces = Array(repeating: "word ", count: 400)
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        var failure: DeviceLinkError?
        do {
            for try await snapshot in rig.client.respondStream(
                model: model, prompt: "Write a lot.", image: nil, blocksCJK: false, blocksCyrillic: false) {
                if snapshot.count >= 10, rig.server.isOn { rig.server.stop() }
            }
        } catch {
            failure = error as? DeviceLinkError
        }
        #expect(failure == .refused(.sharingStopped, device: "Mac in Lindau"))
        #expect(await eventually { rig.server.guests.isEmpty })
        #expect(await eventually { rig.engine.stoppedEarly == 1 })
        #expect(await eventually { rig.client.reach[rig.client.servingPeers[0].id] == .away })
    }

    // MARK: The line

    @Test func aConnectionDroppedMidAnswerKeepsThePartAndOffersAWayOn() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        let model = try rig.remoteModel()
        rig.engine.pieces = Array(repeating: "word ", count: 400)
        try await rig.client.openSession(for: model, history: [], instructions: nil)

        var last = ""
        var failure: DeviceLinkError?
        do {
            for try await snapshot in rig.client.respondStream(
                model: model, prompt: "Write a lot.", image: nil, blocksCJK: false, blocksCyrillic: false) {
                last = snapshot
                // The Wi-Fi goes away a few words in.
                if snapshot.count >= 20 { rig.wire.cut() }
            }
        } catch {
            failure = error as? DeviceLinkError
        }
        #expect(failure == .dropped(device: "Mac in Lindau"))
        #expect(last.hasPrefix("word word word word"))
        let interruption = try #require(rig.client.interruption)
        #expect(interruption.keptPartialAnswer)
        #expect(interruption.deviceName == "Mac in Lindau")
        #expect(rig.client.reach[peer.id] == .away)
        #expect(rig.client.answeringDeviceName == nil)

        // The serving device stops generating for a device that is gone,
        // and forgets its session.
        #expect(await eventually { rig.engine.stoppedEarly == 1 })
        #expect(await eventually { rig.server.guests.isEmpty && !rig.server.isAnswering })
        #expect(await eventually { rig.engine.endedSessions.contains(peer.id + "/") })
    }

    @Test func pairedDevicesReconnectWithoutACode() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        let model = try rig.remoteModel()
        rig.wire.cut()
        #expect(await eventually { rig.client.reach[peer.id] == .away && rig.server.guests.isEmpty })
        #expect(rig.server.pairingCode == nil)

        // The next question connects again by itself.
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        let answer = try await rig.ask("Where is Lindau?", model: model)
        #expect(answer.last == "Lindau lies on Lake Constance.")
        #expect(rig.wire.count == 2)
        #expect(rig.client.reach[peer.id] == .connected)
        #expect(rig.server.guests.map(\.name) == ["Mara's iPhone"])
        #expect(rig.askingStore.peers.count == 1 && rig.servingStore.peers.count == 1)
    }

    @Test func aPairedDeviceThatIsNotOnTheNetworkIsSaidToBeUnreachable() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        let peerId = try #require(rig.client.servingPeers.first?.id)
        rig.wire.cut()
        #expect(await eventually { rig.client.reach[peerId] == .away })
        // The Mac was switched off: Bonjour no longer lists it.
        rig.client.found([])
        let started = ContinuousClock.now
        await #expect(throws: DeviceLinkError.unreachable(device: "Mac in Lindau")) {
            try await rig.client.openSession(for: model, history: [], instructions: nil)
        }
        // It looked for the connect timeout, and not for ever.
        let waited = ContinuousClock.now - started
        #expect(waited >= .seconds(DeviceLinkProtocol.connectTimeout - 1))
        #expect(waited < .seconds(DeviceLinkProtocol.connectTimeout + 5))
        #expect(rig.client.interruption?.keptPartialAnswer == false)
    }

    @Test func aDeviceThatWentSilentIsNoticedBeforeTheQuestionIsSentToIt() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        let model = try rig.remoteModel()
        // The Mac fell asleep: nothing was closed, and nothing arrives
        // or leaves any more.
        let asleep = try #require(rig.wire.latest)
        asleep.asking.setRewrite { _ in [] }
        asleep.serving.setRewrite { _ in [] }
        rig.client.idleBeforePing = 0
        rig.client.pingTimeout = 0.3

        // It is asked "are you there?", does not answer, and the
        // question goes over a new connection instead (it woke up).
        let started = ContinuousClock.now
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        #expect(ContinuousClock.now - started < .seconds(3))
        #expect(rig.wire.count == 2)
        #expect(rig.client.reach[peer.id] == .connected)
        rig.client.idleBeforePing = DeviceLinkProtocol.idleBeforePing
        let answer = try await rig.ask("Where is Lindau?", model: model)
        #expect(answer.last == "Lindau lies on Lake Constance.")

        // A device that does answer keeps its connection.
        rig.client.idleBeforePing = 0
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        #expect(rig.wire.count == 2)
    }

    @Test func aReplayedFrameEndsTheConnection() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        let model = try rig.remoteModel()
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        _ = try await rig.ask("Where is Lindau?", model: model)

        // From now on, someone on the network sends every frame of the
        // asking device twice.
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        let line = try #require(rig.wire.latest)
        line.asking.setRewrite { [$0, $0] }
        rig.engine.pieces = Array(repeating: "word ", count: 100)
        await #expect(throws: DeviceLinkError.self) {
            _ = try await rig.ask("And Bregenz?", model: model)
        }
        // The serving device hung up on the second copy and answered the
        // question at most once.
        #expect(await eventually { rig.server.guests.isEmpty })
        #expect(await eventually { rig.client.reach[peer.id] == .away })
        #expect(rig.engine.requests.count <= 2)
    }

    @Test func aTamperedFrameEndsTheConnection() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        let line = try #require(rig.wire.latest)
        line.asking.setRewrite { frame in
            var changed = frame
            changed[changed.startIndex + changed.count / 2] ^= 0x20
            return [changed]
        }
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        await #expect(throws: DeviceLinkError.self) {
            _ = try await rig.ask("Where is Lindau?", model: model)
        }
        #expect(await eventually { rig.server.guests.isEmpty })
        // Nothing of the altered request reached the engine.
        #expect(rig.engine.requests.isEmpty)
    }

    @Test func anOversizedFrameAfterPairingEndsTheConnection() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let line = try #require(rig.wire.latest)
        // A paired device (or something on its line) announces a gigabyte.
        line.serving.arrive(Data([0x40, 0x00, 0x00, 0x00]))
        #expect(await eventually { rig.server.guests.isEmpty })
        #expect(await eventually { line.serving.closed })
    }

    @Test func aStrangerGetsNothingBeforeItHasShownAKey() async throws {
        let rig = DeviceLinkRig()
        // Not pairing, not paired: a connection that sends a large first
        // frame is dropped without a reply.
        let (stranger, serving) = DeviceLinkPipe.pair()
        rig.server.adopt(serving)
        try await stranger.send(Data(repeating: 0x7B, count: DeviceLinkProtocol.maxHandshakeFrameBytes + 1))
        #expect(await eventually { serving.closed })
        #expect(rig.server.guests.isEmpty)

        // One that claims a pairing this device never made is refused.
        let (other, serving2) = DeviceLinkPipe.pair()
        rig.server.adopt(serving2)
        await #expect(throws: DeviceLinkError.notPaired) {
            _ = try await DeviceLinkChannel.open(
                over: other,
                purpose: .resume(pairingId: DeviceLinkCrypto.randomBytes(16), key: SymmetricKey(size: .bits256)),
                deviceId: "stranger")
        }
        #expect(rig.server.guests.isEmpty)
        #expect(rig.engine.requests.isEmpty)
    }

    @Test func aServingDeviceThatIsSwitchedOffTakesNoConnections() async throws {
        let rig = DeviceLinkRig()
        rig.server.stop()
        let (asking, serving) = DeviceLinkPipe.pair()
        rig.server.adopt(serving)
        #expect(serving.closed)
        #expect(asking.closed)
        rig.server.beginPairing()
        #expect(rig.server.pairingCode == nil)
    }

    // MARK: Unpairing

    @Test func unpairingOnTheAskingDeviceEndsItOnBoth() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        #expect(await eventually { !rig.servingStore.peers.isEmpty })
        rig.client.unpair(peer.id)
        #expect(rig.askingStore.peers.isEmpty)
        #expect(rig.askingStore.keys.key(id: peer.id) == nil)
        #expect(await eventually { rig.servingStore.peers.isEmpty })
        #expect(rig.servingStore.keys.key(id: peer.id) == nil)
        #expect(await eventually { rig.server.guests.isEmpty })
        #expect(rig.client.model(withId: DeviceLinkClient.modelId(peerId: peer.id, remoteId: "big-model")) == nil)
    }

    @Test func unpairingOnTheServingDeviceEndsItOnBoth() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        #expect(await eventually { !rig.servingStore.peers.isEmpty })
        rig.server.unpair(peer.id)
        #expect(rig.servingStore.peers.isEmpty)
        #expect(await eventually { rig.askingStore.peers.isEmpty })
        #expect(rig.askingStore.keys.key(id: peer.id) == nil)
    }

    @Test func aDeviceUnpairedWhileAwayIsRefusedWhenItComesBack() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        let model = try rig.remoteModel()
        rig.wire.cut()
        #expect(await eventually { rig.server.guests.isEmpty })
        // Removed on the Mac while the phone was out of the house.
        rig.server.unpair(peer.id)
        await #expect(throws: DeviceLinkError.notPaired) {
            try await rig.client.openSession(for: model, history: [], instructions: nil)
        }
        // The phone says so; it does not silently forget its Mac because
        // something on the network answered "no".
        #expect(rig.askingStore.peer(id: peer.id) != nil)
    }

    @Test func theKeyOfADeviceThisOneAsksIsNoTicketInTheOtherDirection() async throws {
        let rig = DeviceLinkRig()
        let peer = try await rig.pair()
        let key = try #require(rig.servingStore.key(for: peer.pairingId))

        // The asking device also shares its models. The Mac (which holds
        // the pairing's key) tries to be answered by the phone with it.
        let phoneServer = DeviceLinkServer(store: rig.askingStore, listens: false)
        // The server holds its engine weakly, as the app's does: kept
        // here, or the phone would refuse for want of an engine and the
        // test would not reach the key check.
        let phoneEngine = FakeLinkEngine()
        phoneServer.engine = phoneEngine
        phoneServer.start()
        let (mac, phone) = DeviceLinkPipe.pair()
        phoneServer.adopt(phone)
        await #expect(throws: DeviceLinkError.notPaired) {
            _ = try await DeviceLinkChannel.open(
                over: mac, purpose: .resume(pairingId: peer.pairingId, key: key), deviceId: rig.servingStore.deviceId)
        }
        #expect(phoneServer.guests.isEmpty)
        withExtendedLifetime(phoneEngine) {}
    }

    // MARK: The lists

    @Test func pairingTheSameDeviceAgainReplacesTheOldPairing() async throws {
        let rig = DeviceLinkRig()
        let first = try await rig.pair()
        rig.wire.cut()
        #expect(await eventually { rig.server.guests.isEmpty })
        let second = try await rig.pair()
        #expect(first.id != second.id)
        #expect(rig.askingStore.peers.map(\.id) == [second.id])
        #expect(await eventually { rig.servingStore.peers.map(\.id) == [second.id] })
        #expect(rig.askingStore.keys.key(id: first.id) == nil)
    }

    @Test func aPairingRestoredWithoutItsKeyIsDropped() throws {
        let suite = "devicelink-restore-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let keys = DeviceLinkMemoryKeys()
        let store = DeviceLinkStore(defaults: defaults, keys: keys)
        let peer = DeviceLinkPeer(
            id: DeviceLinkCrypto.hex(DeviceLinkCrypto.randomBytes(16)), deviceId: "mac", name: "Mac in Lindau",
            role: .serves, pairedAt: Date())
        #expect(store.add(peer, key: SymmetricKey(size: .bits256)))
        #expect(peer.pairingId.count == 16)
        #expect(DeviceLinkCrypto.hex(peer.pairingId) == peer.id)

        // The same settings on another device: the list came along in
        // the backup, the Keychain did not.
        let restored = DeviceLinkStore(defaults: defaults, keys: DeviceLinkMemoryKeys())
        #expect(restored.peers.isEmpty)
        #expect(restored.deviceId == store.deviceId)
        #expect(restored.key(for: peer.pairingId) == nil)
    }

    @Test func namesFromOtherDevicesAreKeptShortAndOnOneLine() {
        #expect(DeviceLinkStore.cleanName("  Mac\nin Lindau  ") == "Mac in Lindau")
        #expect(DeviceLinkStore.cleanName(String(repeating: "x", count: 500)).count == DeviceLinkStore.maxNameCharacters)
    }

    @Test func remoteModelIdsNameTheDeviceAndTheModel() {
        let id = DeviceLinkClient.modelId(peerId: "0a1b", remoteId: "custom:org/model")
        #expect(id == "link:0a1b:custom:org/model")
        let parsed = DeviceLinkClient.parse(id)
        #expect(parsed?.peerId == "0a1b")
        #expect(parsed?.modelId == "custom:org/model")
        #expect(DeviceLinkClient.parse("qwen3.5-2b") == nil)
        #expect(AIModel.model(withId: id) == nil)
    }

    // MARK: The Privacy Center's record

    @Test func aLinkSessionIsOnRecordOnBothDevicesAsLocalNetworkActivity() async throws {
        let rig = DeviceLinkRig()
        try await rig.pair()
        let model = try rig.remoteModel()
        try await rig.client.openSession(for: model, history: [], instructions: nil)
        _ = try await rig.ask("Where is Lindau?", model: model)

        let asked = try #require(rig.askingRecord.events.first)
        #expect(asked.kind == .deviceLink)
        #expect(asked.host == "Mac in Lindau")
        #expect(asked.purpose.contains("local network"))
        #expect(asked.purpose.contains("encrypted"))

        #expect(await eventually { (rig.servingRecord.events.first?.bytesReceived ?? 0) > 0 })
        let served = try #require(rig.servingRecord.events.first)
        #expect(served.kind == .deviceLink)
        // Sizes on the wire, once the answer is through.
        #expect((served.bytesSent ?? 0) > 0)

        // The headline does not say "nothing has left this device", and
        // does not call the session unexplained either.
        let summary = PrivacyVerdict.summary(
            events: rig.askingRecord.events, recordStart: Date().addingTimeInterval(-40 * 24 * 3_600), now: Date())
        #expect(summary.verdict == .ownDevices(sessions: 1, models: 0))
        let words = PrivacyHeadline.text(for: summary)
        #expect(!words.isAlert)
        #expect(words.detail.contains("local network"))
        #expect(PrivacyHeadline.symbol(for: .deviceLink) == "network")
    }

    @Test func theExplanationSaysPlainlyWhatTravels() {
        let text = ([DeviceLink.Explanation.summary] + DeviceLink.Explanation.paragraphs).joined(separator: " ")
        for word in ["question", "answer", "encrypted", "local network", "internet", "off"] {
            #expect(text.localizedCaseInsensitiveContains(word))
        }
        #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"))
    }
}
