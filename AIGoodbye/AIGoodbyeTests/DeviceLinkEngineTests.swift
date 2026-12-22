//
//  DeviceLinkEngineTests.swift
//  AIGoodbyeTests
//
//  The link with the app's real engine at both ends: a `ChatEngine` that
//  shares its models and a second one that selects one of them, routes to
//  it and streams its answer. In the Simulator the serving engine's model
//  is the canned echo, which quotes the question it was sent, so a test
//  can see that the asking device's prompt arrived and the answer came
//  back. Also over a real TCP connection on this machine, where the
//  bytes go through the socket code instead of a line in memory.
//
//  The engine keeps its selection in the app's own UserDefaults; each
//  test puts back what it found.
//

import Foundation
import CryptoKit
import Network
import Testing
import UIKit
@testable import AIGoodbye

@Suite(.serialized)
@MainActor
struct DeviceLinkEngineTests {

    /// Two engines, one sharing and one asking, joined in memory.
    @MainActor
    final class TwoDevices {
        let servingLink: DeviceLink
        let servingEngine: ChatEngine
        let askingLink: DeviceLink
        let askingEngine: ChatEngine
        let wire = DeviceLinkWire()
        let device: DeviceLinkNearbyDevice
        private let suites: [String]

        init(connector: DeviceLinkClient.Connector? = nil) {
            let servingSuite = "devicelink-engine-serving-\(UUID().uuidString)"
            let askingSuite = "devicelink-engine-asking-\(UUID().uuidString)"
            suites = [servingSuite, askingSuite]
            let servingDefaults = UserDefaults(suiteName: servingSuite)!
            let askingDefaults = UserDefaults(suiteName: askingSuite)!

            let servingStore = DeviceLinkStore(defaults: servingDefaults, keys: DeviceLinkMemoryKeys())
            servingStore.deviceName = "Mac in Lindau"
            let server = DeviceLinkServer(store: servingStore, listens: false)
            servingLink = DeviceLink(
                defaults: servingDefaults, store: servingStore, server: server,
                client: DeviceLinkClient(store: servingStore, browses: false))
            servingEngine = ChatEngine(settings: SettingsManager(), link: servingLink)
            servingLink.isSharing = true

            let askingStore = DeviceLinkStore(defaults: askingDefaults, keys: DeviceLinkMemoryKeys())
            askingStore.deviceName = "Mara's iPhone"
            let wire = self.wire
            let inMemory: DeviceLinkClient.Connector = { _ in
                let (asking, serving) = DeviceLinkPipe.pair()
                wire.add(asking: asking, serving: serving)
                await server.adopt(serving)
                return asking
            }
            askingLink = DeviceLink(
                defaults: askingDefaults, store: askingStore,
                server: DeviceLinkServer(store: askingStore, listens: false),
                client: DeviceLinkClient(store: askingStore, connector: connector ?? inMemory, browses: false))
            askingEngine = ChatEngine(settings: SettingsManager(), link: askingLink)
            askingLink.usesOtherDevices = true

            device = DeviceLinkNearbyDevice(
                name: "Mac in Lindau", tag: DeviceLinkCrypto.tag(forDeviceId: servingStore.deviceId),
                endpoint: .hostPort(host: "127.0.0.1", port: 9))
            askingLink.client.found([device])
        }

        deinit {
            for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) }
        }

        /// Pairs, and returns the model the serving engine offers.
        func pairedModel() async throws -> AIModel {
            servingLink.server.beginPairing()
            let code = try #require(servingLink.server.pairingCode)
            let peer = try await askingLink.client.pair(with: device, code: code)
            _ = await eventually { !(self.askingLink.store.peer(id: peer.id)?.models.isEmpty ?? true) }
            let current = try #require(askingLink.store.peer(id: peer.id))
            return try #require(askingLink.client.models(of: current).first)
        }
    }

    private static let keys = ["selectedModelId", "approvedModelDownloads"]

    /// Runs `body`, then puts back the selection the app had stored.
    private func keepingTheAppsSelection(_ body: () async throws -> Void) async rethrows {
        let defaults = UserDefaults.standard
        let saved = Self.keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(Self.keys, saved) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        try await body()
    }

    private func answer(from engine: ChatEngine, model: AIModel, prompt: String, image: UIImage? = nil) async throws -> String {
        var last = ""
        for try await snapshot in engine.respondStream(model: model, prompt: prompt, image: image) {
            last = snapshot
        }
        return last
    }

    // MARK: Off until switched on

    @Test func nothingListensBrowsesOrSharesUntilSwitchedOn() throws {
        let suite = "devicelink-defaults-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = DeviceLinkStore(defaults: defaults, keys: DeviceLinkMemoryKeys())
        let link = DeviceLink(
            defaults: defaults, store: store, server: DeviceLinkServer(store: store, listens: false),
            client: DeviceLinkClient(store: store, browses: false))
        #expect(!link.isSharing)
        #expect(!link.usesOtherDevices)
        #expect(link.server.state == .off)
        #expect(!link.client.isOn)
        #expect(link.servingDevices.isEmpty)

        // Each switch is remembered, and starts only its own side.
        link.isSharing = true
        #expect(link.server.isOn && !link.client.isOn)
        #expect(defaults.bool(forKey: DeviceLink.sharingKey))
        #expect(!defaults.bool(forKey: DeviceLink.askingKey))
        link.isSharing = false
        #expect(link.server.state == .off)
    }

    @Test func theAppDeclaresItsBonjourServiceAndSaysWhatTheLocalNetworkIsFor() throws {
        // Without these two keys iOS refuses to browse or advertise.
        let services = try #require(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String])
        #expect(services.contains(DeviceLinkProtocol.serviceType))
        let reason = try #require(Bundle.main.object(forInfoDictionaryKey: "NSLocalNetworkUsageDescription") as? String)
        #expect(reason.contains("local network"))
        #expect(reason.contains("encrypted"))
        #expect(!reason.contains("\u{2014}") && !reason.contains("\u{2013}"))
    }

    // MARK: What is shared

    @Test func aDeviceOffersOnlyDownloadedModelsItCanRunAndNothingElse() throws {
        let devices = TwoDevices()
        let offered = devices.servingEngine.linkOfferedModels()
        #expect(!offered.contains { $0.id == AIModel.appleIntelligence.id })
        for model in offered {
            #expect(model.contextWindow >= 2_048)
            #expect(AIModel.model(withId: model.id)?.backend == .mlx)
        }
        #if targetEnvironment(simulator)
        // The echo engine stands in for one model, so the link can be
        // tried in the Simulator.
        #expect(offered.map(\.id) == [AIModel.recommendedDownloadModel.id])
        #endif

        func request(_ modelId: String) -> DeviceLinkRequest {
            DeviceLinkRequest(id: 1, modelId: modelId, sessionId: "s", seed: nil, prompt: "Hallo")
        }
        #expect(devices.servingEngine.linkRefusal(for: request(AIModel.appleIntelligence.id)) == .modelUnavailable)
        #expect(devices.servingEngine.linkRefusal(for: request("../../etc/passwd")) == .modelUnavailable)
        #expect(devices.servingEngine.linkRefusal(for: request("link:abc:other")) == .modelUnavailable)
        if let first = offered.first {
            #expect(devices.servingEngine.linkRefusal(for: request(first.id)) == nil)
            // While its own user has a translation or a summary running,
            // it takes nobody else's question.
            #expect(devices.servingEngine.claimUtility())
            #expect(devices.servingEngine.linkRefusal(for: request(first.id)) == .busy)
            devices.servingEngine.releaseUtility()
            #expect(devices.servingEngine.linkRefusal(for: request(first.id)) == nil)
        }
    }

    // MARK: End to end, real engines

    #if targetEnvironment(simulator)
    @Test func aQuestionAskedOnOneEngineIsAnsweredByTheOther() async throws {
        try await keepingTheAppsSelection {
            let devices = TwoDevices()
            let model = try await devices.pairedModel()
            #expect(model.backend == .deviceLink)
            #expect(model.name.hasSuffix("· Mac in Lindau"))

            devices.askingEngine.select(model)
            #expect(devices.askingEngine.selectedModel.id == model.id)
            #expect(devices.askingEngine.status == .ready(model.name))
            #expect(try devices.askingEngine.route(hasImage: false) == model)

            try await devices.askingEngine.startConversation(
                model: model, history: [("user", "Hallo"), ("assistant", "Hallo!")],
                instructions: "You are AiGoodbye. Answer briefly.")
            #expect(devices.askingEngine.hasSession(for: model))
            let text = try await answer(from: devices.askingEngine, model: model, prompt: "Where is Bregenz?")

            // The serving engine's echo quotes the prompt it was given.
            #expect(text.contains("Simulator test mode"))
            #expect(text.contains("You said: *Where is Bregenz?*"))
            #expect(text.contains("On a real iPhone this text comes from the on-device model."))
            #expect(devices.servingEngine.lastSimulatorPrompt == "Where is Bregenz?")
            // The asking engine's own model was not asked.
            #expect(devices.askingEngine.lastSimulatorPrompt == nil)
            #expect(await eventually { !devices.servingLink.server.isAnswering })
            #expect(devices.servingLink.server.guests.map(\.name) == ["Mara's iPhone"])

            // A second turn, and one after the engine's sessions were
            // reset (Clear Chat): both answered.
            let second = try await answer(from: devices.askingEngine, model: model, prompt: "And Konstanz?")
            #expect(second.contains("You said: *And Konstanz?*"))
            devices.askingEngine.resetSessions()
            #expect(!devices.askingEngine.hasSession(for: model))
            #expect(devices.askingEngine.selectedModel.id == model.id)
            try await devices.askingEngine.startConversation(model: model, history: [], instructions: nil)
            let third = try await answer(from: devices.askingEngine, model: model, prompt: "And Lindau?")
            #expect(third.contains("You said: *And Lindau?*"))
        }
    }

    @Test func aPictureGoesToTheOtherDeviceWhenItsModelCanSee() async throws {
        try await keepingTheAppsSelection {
            let devices = TwoDevices()
            let model = try await devices.pairedModel()
            devices.askingEngine.select(model)
            let routed = try? devices.askingEngine.route(hasImage: true)
            guard model.supportsVision else {
                // The other device's model cannot see: a picture is for a
                // model on this device, never sent across for nothing.
                #expect(routed?.id != model.id)
                return
            }
            #expect(routed == model)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let picture = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format).image { context in
                UIColor.systemOrange.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
            }
            try await devices.askingEngine.startConversation(model: model, history: [], instructions: nil)
            let text = try await answer(from: devices.askingEngine, model: model, prompt: "What is this?", image: picture)
            #expect(text.contains("An image was attached."))
            #expect(text.contains("You said: *What is this?*"))
        }
    }

    @Test func theServingDevicesOwnChatEndsAnAnswerForAnotherDevice() async throws {
        try await keepingTheAppsSelection {
            let devices = TwoDevices()
            let model = try await devices.pairedModel()
            devices.askingEngine.select(model)
            try await devices.askingEngine.startConversation(model: model, history: [], instructions: nil)

            var last = ""
            var failure: DeviceLinkError?
            var interrupted = false
            do {
                for try await snapshot in devices.askingEngine.respondStream(model: model, prompt: "Tell me about Lindau.", image: nil) {
                    last = snapshot
                    if !interrupted, !snapshot.isEmpty {
                        interrupted = true
                        // The person at the Mac sends a message.
                        try await devices.servingEngine.startConversation(
                            model: AIModel.recommendedDownloadModel, history: [])
                    }
                }
            } catch {
                failure = error as? DeviceLinkError
            }
            #expect(failure == .refused(.busy, device: "Mac in Lindau"))
            #expect(!last.isEmpty)
            #expect(!last.contains("On a real iPhone"))
            #expect(await eventually { !devices.servingLink.server.isAnswering })
        }
    }

    @Test func afterTheLinkDropsTheEngineOffersAModelOnThisDevice() async throws {
        try await keepingTheAppsSelection {
            let devices = TwoDevices()
            let model = try await devices.pairedModel()
            devices.askingEngine.select(model)
            try await devices.askingEngine.startConversation(model: model, history: [], instructions: nil)

            var last = ""
            var failure: DeviceLinkError?
            do {
                for try await snapshot in devices.askingEngine.respondStream(model: model, prompt: "Tell me about Lindau.", image: nil) {
                    last = snapshot
                    if snapshot.count > 30 { devices.wire.cut() }
                }
            } catch {
                failure = error as? DeviceLinkError
            }
            #expect(failure == .dropped(device: "Mac in Lindau"))
            // What arrived is what the chat keeps.
            #expect(last.contains("Simulator test mode"))
            let interruption = try #require(devices.askingLink.client.interruption)
            #expect(interruption.keptPartialAnswer)
            #expect(!devices.askingEngine.hasSession(for: model))

            // The way on: a model on this device, where there is one.
            if let fallback = devices.askingEngine.localFallbackModel {
                #expect(fallback.backend != .deviceLink)
                #expect(devices.askingEngine.continueOnLocalModel())
                #expect(devices.askingEngine.selectedModel.id == fallback.id)
                #expect(devices.askingLink.client.interruption == nil)
            } else {
                // This Simulator has no model of its own: nothing is
                // switched, and the offer stays for the picker.
                #expect(!devices.askingEngine.continueOnLocalModel())
                #expect(devices.askingEngine.selectedModel.id == model.id)
            }
        }
    }

    @Test func theChoiceIsRememberedAndGivenUpWhenTheDeviceIsUnpaired() async throws {
        try await keepingTheAppsSelection {
            let devices = TwoDevices()
            let model = try await devices.pairedModel()
            devices.askingEngine.select(model)

            // The next launch finds the same model selected, from what
            // the other device last offered.
            let relaunched = ChatEngine(settings: SettingsManager(), link: devices.askingLink)
            #expect(relaunched.selectedModel.id == model.id)
            #expect(relaunched.selectedModel.backend == .deviceLink)

            // Unpaired: the next message is answered on this device, or
            // asks for a model to download, as on a first launch.
            let peerId = try #require(DeviceLinkClient.parse(model.id)?.peerId)
            devices.askingLink.client.unpair(peerId)
            let routed = try? devices.askingEngine.route(hasImage: false)
            #expect(devices.askingEngine.selectedModel.backend != .deviceLink)
            #expect(routed?.backend != .deviceLink)
        }
    }

    @Test func theSameAnswerArrivesOverARealTCPConnection() async throws {
        try await keepingTheAppsSelection {
            // A listening socket on this machine instead of a line in
            // memory: the handshake, the frames and the sealed messages
            // go through `DeviceLinkSocket` and the network stack.
            let listener = try NWListener(using: DeviceLinkSocket.parameters)
            let box = ServerBox()
            listener.newConnectionHandler = { connection in
                Task { @MainActor in
                    guard let server = box.server else {
                        connection.cancel()
                        return
                    }
                    server.adopt(DeviceLinkSocket(connection: connection), start: true)
                }
            }
            let ready = DeviceLinkOnce()
            listener.stateUpdateHandler = { state in
                if case .ready = state { _ = ready.take() }
            }
            listener.start(queue: .main)
            defer { listener.cancel() }
            #expect(await eventually(timeout: .seconds(10)) { ready.wasTaken && listener.port != nil })
            let port = try #require(listener.port)

            let devices = TwoDevices(connector: { _ in
                let socket = DeviceLinkSocket(connection: NWConnection(
                    host: "127.0.0.1", port: port, using: DeviceLinkSocket.parameters))
                try await socket.start()
                return socket
            })
            box.server = devices.servingLink.server

            let model = try await devices.pairedModel()
            devices.askingEngine.select(model)
            try await devices.askingEngine.startConversation(
                model: model, history: [("user", "Hallo"), ("assistant", "Hallo!")], instructions: "Be brief.")
            let text = try await answer(from: devices.askingEngine, model: model, prompt: "Where is Konstanz?")
            #expect(text.contains("You said: *Where is Konstanz?*"))
            #expect(text.contains("On a real iPhone this text comes from the on-device model."))

            // Stop, across the socket.
            try await devices.askingEngine.startConversation(model: model, history: [], instructions: nil)
            var received = 0
            for try await _ in devices.askingEngine.respondStream(model: model, prompt: "Once more.", image: nil) {
                received += 1
                if received == 2 { break }
            }
            #expect(await eventually { !devices.servingLink.server.isAnswering })

            // And the socket closing under an answer.
            try await devices.askingEngine.startConversation(model: model, history: [], instructions: nil)
            var failure: DeviceLinkError?
            do {
                for try await snapshot in devices.askingEngine.respondStream(model: model, prompt: "And again.", image: nil)
                where snapshot.count > 20 {
                    devices.servingLink.isSharing = false
                }
            } catch {
                failure = error as? DeviceLinkError
            }
            #expect(failure == .refused(.sharingStopped, device: "Mac in Lindau") || failure == .dropped(device: "Mac in Lindau"))
            #expect(await eventually { devices.servingLink.server.guests.isEmpty })
        }
    }
    #endif
}

/// Hands the listening socket's connections to a server made after it.
@MainActor
private final class ServerBox {
    var server: DeviceLinkServer?
}
