//
//  DeviceLinkDebug.swift
//  AIGoodbye
//
//  Launch arguments that drive the link between two running copies of the
//  app without anyone tapping: one Simulator serves, a second one pairs
//  with it and asks, and what happened is written to a file the test
//  script reads. Debug builds only; none of this exists in the App Store
//  build.
//
//  Serving copy:
//    AIG_LINK_SERVE=1          sharing on for this launch
//    AIG_LINK_NAME=...         the name it advertises
//    AIG_LINK_CODE=123456      pairing open, with this code
//
//  Asking copy:
//    AIG_LINK_PAIR_CODE=123456 asking on; pairs with the device it finds
//    AIG_LINK_PEER=...         only with the device of this name
//    AIG_LINK_ASK=...          then asks this through the engine
//    AIG_LINK_CHAT_ASK=...     and this through the chat itself, as typed
//                              (something the app does not answer on its
//                              own, or the model is never asked)
//    AIG_LINK_ENDPOINT=port:tag  skip Bonjour and connect to this port on
//                              this Mac (the serving copy reports both)
//
//  Both write Documents/device-link-test.json.
//

#if DEBUG
import Foundation
import Combine
import Network

@MainActor
enum DeviceLinkDebug {

    private static var watchers = Set<AnyCancellable>()
    private static var report: [String: Any] = [:]

    static func runLaunchHooks(_ link: DeviceLink) {
        let environment = ProcessInfo.processInfo.environment
        if environment["AIG_LINK_SERVE"] == "1" {
            if let name = environment["AIG_LINK_NAME"] { link.store.deviceName = name }
            link.setForDebugging(sharing: true)
            if let code = environment["AIG_LINK_CODE"], DeviceLinkCrypto.isPlausibleCode(code) {
                link.server.fixedPairingCode = code
                link.server.beginPairing()
            }
            note("role", "serving")
            // Who connected and whether they were answered, as it changes.
            link.server.$guests
                .sink { guests in
                    note("guests", guests.map { ["name": $0.name, "isBeingAnswered": $0.isBeingAnswered] })
                    if guests.contains(where: \.isBeingAnswered) { note("answeredSomeone", true) }
                }
                .store(in: &watchers)
            link.server.$state
                .sink { state in
                    note("state", String(describing: state))
                    // Where it can be reached without Bonjour.
                    Task {
                        if let port = link.server.listeningPort { note("port", Int(port)) }
                        note("tag", DeviceLinkCrypto.tag(forDeviceId: link.store.deviceId))
                    }
                }
                .store(in: &watchers)
            link.server.$isHiddenFromOtherDevices
                .sink { note("hiddenFromOtherDevices", $0) }
                .store(in: &watchers)
        }
        if let code = environment["AIG_LINK_PAIR_CODE"] {
            if let name = environment["AIG_LINK_NAME"] { link.store.deviceName = name }
            link.setForDebugging(asking: true)
            note("role", "asking")
            if let parts = environment["AIG_LINK_ENDPOINT"]?.split(separator: ":"), parts.count == 2,
               let port = NWEndpoint.Port(String(parts[0])) {
                note("discovery", "fixed address, no Bonjour")
                link.client.useFixedDevice(DeviceLinkNearbyDevice(
                    name: environment["AIG_LINK_PEER"] ?? "Serving device", tag: String(parts[1]),
                    endpoint: .hostPort(host: "127.0.0.1", port: port)))
            } else {
                note("discovery", "Bonjour")
            }
            Task {
                await pairAndAsk(
                    link, code: code, peerName: environment["AIG_LINK_PEER"],
                    question: environment["AIG_LINK_ASK"], chatQuestion: environment["AIG_LINK_CHAT_ASK"])
                note("done", true)
            }
        }
    }

    private static func pairAndAsk(_ link: DeviceLink, code: String, peerName: String?, question: String?, chatQuestion: String?) async {
        // Bonjour takes a moment, and the serving copy may still be launching.
        var device: DeviceLinkNearbyDevice?
        let deadline = Date().addingTimeInterval(40)
        while device == nil, Date() < deadline {
            device = link.client.nearby.first { peerName == nil || $0.name == peerName }
            if device == nil { try? await Task.sleep(for: .milliseconds(300)) }
        }
        guard let device else {
            note("error", "no serving device found on the network")
            return
        }
        note("found", device.name)

        var peer = link.client.servingPeers.first { DeviceLinkCrypto.tag(forDeviceId: $0.deviceId) == device.tag }
        if peer == nil {
            do {
                peer = try await link.client.pair(with: device, code: code)
                note("paired", true)
            } catch {
                note("error", "pairing failed: \(error.localizedDescription)")
                return
            }
        } else {
            note("paired", "already")
        }
        guard let peerId = peer?.id else { return }

        // The models arrive with the other device's first message.
        var model: AIModel?
        let modelsBy = Date().addingTimeInterval(15)
        while model == nil, Date() < modelsBy {
            model = link.store.peer(id: peerId).flatMap { link.client.models(of: $0).first }
            if model == nil { try? await Task.sleep(for: .milliseconds(200)) }
        }
        guard let model else {
            note("error", "the serving device offered no model")
            return
        }
        note("model", model.name)
        note("models", link.store.peer(id: peerId)?.models.map(\.name) ?? [])

        let engine = EngineHost.shared.engine
        engine.select(model)
        guard let question else { return }

        var snapshots = 0
        var answer = ""
        do {
            try await engine.startConversation(model: model, history: [], instructions: "You are a helpful assistant.")
            for try await snapshot in engine.respondStream(model: model, prompt: question, image: nil) {
                snapshots += 1
                answer = snapshot
                if snapshots == 1 { note("firstSnapshot", snapshot) }
            }
            note("engineFinished", true)
        } catch {
            note("engineError", error.localizedDescription)
        }
        note("engineSnapshots", snapshots)
        note("engineAnswer", answer)
        if let interruption = link.client.interruption {
            note("interruption", [
                "device": interruption.deviceName, "message": interruption.message,
                "keptPartialAnswer": interruption.keptPartialAnswer,
            ])
            note("localFallback", engine.localFallbackModel?.name ?? "none on this Simulator")
        }

        guard let chatQuestion else { return }
        // Once more, as a person would: typed into the chat and sent.
        let ready = Date().addingTimeInterval(30)
        while AppState.shared?.isInitialized != true, Date() < ready {
            try? await Task.sleep(for: .milliseconds(300))
        }
        guard let appState = AppState.shared, appState.isInitialized else {
            note("chatError", "the chat never became ready")
            return
        }
        engine.resetSessions()
        let chat = appState.chatViewModel
        if chat.appState == nil { chat.appState = appState }
        chat.inputText = chatQuestion
        await chat.sendMessage()
        let last = chat.messages.last
        note("chatAnswer", last?.content ?? "")
        note("chatAnswerRole", last?.role.rawValue ?? "")
        note("chatAnswerModel", last?.modelName ?? "")
        note("chatError", chat.errorBanner?.message ?? "")
        note("chatSelectedModel", engine.selectedModel.name)
        #if targetEnvironment(simulator)
        // "none" is the proof that the model on this device was not asked.
        note("chatPromptSentToThisDevicesOwnModel", engine.lastSimulatorPrompt ?? "none")
        #endif
    }

    private static func note(_ key: String, _ value: Any) {
        report[key] = value
        guard let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: directory.appendingPathComponent("device-link-test.json"), options: .atomic)
    }
}
#endif
