//
//  DeviceLink.swift
//  AIGoodbye
//
//  "Use your own Mac's big model from your iPhone."
//
//  A phone runs small models; the same person's Mac runs large ones. The
//  link lets a model on one of a user's devices answer for another, over
//  the local network, with no server of anyone's in between:
//
//    DeviceLinkServer   "Share this device's models with my other devices"
//    DeviceLinkClient   "Use models from my other devices"
//
//  Both are off until switched on in Settings > Devices, and nothing
//  listens, advertises or browses before that (so iOS does not ask for
//  the Local Network permission before the user has asked for the
//  feature). Devices are paired once with a code shown on one and typed
//  on the other; after that they find each other by themselves.
//
//  The rest is in the files next to this one: the wire format
//  (`DeviceLinkProtocol`), pairing and encryption (`DeviceLinkCrypto`),
//  the connection (`DeviceLinkChannel`), Bonjour (`DeviceLinkDiscovery`)
//  and the list of paired devices (`DeviceLinkStore`).
//

import Foundation
import Combine
import UIKit

@MainActor
final class DeviceLink: ObservableObject {

    static let shared = DeviceLink()

    let store: DeviceLinkStore
    let server: DeviceLinkServer
    let client: DeviceLinkClient

    /// "Share this device's models with my other devices".
    @Published var isSharing: Bool {
        didSet {
            guard isSharing != oldValue else { return }
            if persists { defaults.set(isSharing, forKey: Self.sharingKey) }
            if isSharing { server.start() } else { server.stop() }
        }
    }

    /// "Use models from my other devices".
    @Published var usesOtherDevices: Bool {
        didSet {
            guard usesOtherDevices != oldValue else { return }
            if persists { defaults.set(usesOtherDevices, forKey: Self.askingKey) }
            if usesOtherDevices { client.start() } else { client.stop() }
        }
    }

    static let sharingKey = "deviceLinkSharing"
    static let askingKey = "deviceLinkAsking"

    private let defaults: UserDefaults
    /// False while a debug launch argument drives the switches, so a test
    /// run does not leave them on for the next launch.
    private var persists = true
    private var cancellables = Set<AnyCancellable>()
    private var isAttached = false

    /// - Parameters: the tests pass their own parts; the app has one of each.
    init(
        defaults: UserDefaults = .standard, store: DeviceLinkStore? = nil,
        server: DeviceLinkServer? = nil, client: DeviceLinkClient? = nil
    ) {
        self.defaults = defaults
        let store = store ?? Self.makeStore(defaults: defaults)
        let audit = DeviceLinkAudit()
        self.store = store
        self.server = server ?? DeviceLinkServer(store: store, audit: audit)
        self.client = client ?? DeviceLinkClient(store: store, audit: audit)
        isSharing = defaults.bool(forKey: Self.sharingKey)
        usesOtherDevices = defaults.bool(forKey: Self.askingKey)

        for publisher in [self.server.objectWillChange, self.client.objectWillChange, store.objectWillChange] {
            publisher
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }
    }

    private static func makeStore(defaults: UserDefaults) -> DeviceLinkStore {
        #if DEBUG
        // The isolated copy of the Mac app (ci_scripts/mac-trial.sh) is
        // signed without the app's identity, and such a copy cannot write
        // to the Keychain: pairing with it succeeded, the key was not
        // kept, and the paired device was never told which models there
        // are. AIG_LINK_MEMORY_KEYS=1 keeps the keys for the length of the
        // launch instead, so the link can be tested in that copy.
        if ProcessInfo.processInfo.environment["AIG_LINK_MEMORY_KEYS"] == "1" {
            return DeviceLinkStore(defaults: defaults, keys: DeviceLinkMemoryKeys())
        }
        #endif
        return DeviceLinkStore(defaults: defaults)
    }

    /// Gives the serving side its engine and starts whatever is switched
    /// on. Called once, by the engine the app runs on.
    func attach(engine: any DeviceLinkEngine) {
        guard !isAttached else { return }
        isAttached = true
        server.engine = engine
        if isSharing { server.start() }
        if usesOtherDevices { client.start() }

        // Back in front: a listener or a browser that iOS stopped while
        // the app was suspended is started again.
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                self?.server.refresh()
                self?.client.refresh()
            }
            .store(in: &cancellables)
        // A model downloaded or deleted: tell whoever is connected what
        // is on offer now.
        ModelManager.shared.objectWillChange
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.server.offeredModelsChanged() }
            .store(in: &cancellables)
        // Renamed in Devices: advertise under the new name.
        store.$deviceName
            .dropFirst()
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.server.refresh() }
            .store(in: &cancellables)

        #if DEBUG
        DeviceLinkDebug.runLaunchHooks(self)
        #endif
    }

    #if DEBUG
    /// Switches both sides as a launch argument asks, without saving it.
    func setForDebugging(sharing: Bool? = nil, asking: Bool? = nil) {
        persists = false
        if let sharing { isSharing = sharing }
        if let asking { usesOtherDevices = asking }
        persists = true
    }
    #endif

    // MARK: Models on other devices

    /// A model on a paired device, by the id the picker stored. None
    /// while "Use models from my other devices" is off: a model that was
    /// selected before the switch was turned off is not asked any more.
    func model(withId id: String) -> AIModel? {
        usesOtherDevices ? client.model(withId: id) : nil
    }

    /// The paired devices whose models the picker lists: only while
    /// "Use models from my other devices" is on.
    var servingDevices: [DeviceLinkPeer] {
        usesOtherDevices ? client.servingPeers : []
    }

    /// Removes a pairing, whichever way round it was.
    func unpair(_ peer: DeviceLinkPeer) {
        switch peer.role {
        case .serves: client.unpair(peer.id)
        case .asks: server.unpair(peer.id)
        }
    }

    // MARK: What to say about it

    /// The words the Devices screen and the Privacy Center share, so the
    /// two cannot say different things.
    enum Explanation {
        static var title: String { L10n.text("Your own devices") }

        static var summary: String {
            L10n.text("A model on one of your devices can answer for another: your Mac's large model, asked from your iPhone.")
        }

        static var offByDefault: String {
            L10n.text("Both switches are off until you turn them on.")
        }

        static var paragraphs: [String] {
            [
                L10n.text("What travels between the two devices: the question as the app prepares it for the model (its instructions, the chat so far, a picture if you attached one) and the answer."),
                L10n.text("It goes straight from one device to the other over your local network, encrypted with a key only your paired devices hold. No server is in between and nothing goes to the internet."),
                L10n.text("The device that answers does not keep the question or the answer, and the other device cannot read its chats, memory, documents or files."),
                offByDefault,
            ]
        }
    }
}
