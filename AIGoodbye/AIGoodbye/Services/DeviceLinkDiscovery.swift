//
//  DeviceLinkDiscovery.swift
//  AIGoodbye
//
//  Finding each other on the local network: the serving device advertises
//  a Bonjour service of the app's own, the asking device browses for it.
//
//  Neither runs unless its switch in Devices is on. iOS asks for the
//  Local Network permission the first time either starts, and not before.
//
//  What the advertisement says is public to everyone on the network: the
//  name the user gave the device in Devices, and a short tag. The tag is
//  a hash of the installation's id; it lets a paired device recognise
//  this one after a rename, and tells a stranger nothing.
//

import Foundation
import Network
import os

/// What Bonjour and the listener report, for the day a pairing "just does
/// not find the Mac". Names of devices are public on the network anyway;
/// nothing of a chat is ever logged here.
nonisolated enum DeviceLinkLog {
    static let discovery = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "DeviceLink")
}

/// A serving device seen on the local network.
nonisolated struct DeviceLinkNearbyDevice: Identifiable, Equatable, Sendable {
    /// The Bonjour instance name: what the other device calls itself.
    var name: String
    /// See `DeviceLinkCrypto.tag(forDeviceId:)`.
    var tag: String?
    var endpoint: NWEndpoint

    var id: String { (tag ?? "") + "|" + name }
}

/// Whether Bonjour is telling us the user said no to "find devices on
/// your local network". Nothing can be advertised or found then, and
/// only the Settings app can change it, so the screen has to say so.
nonisolated enum DeviceLinkPermission {
    /// `kDNSServiceErr_PolicyDenied`.
    private static let policyDenied: Int32 = -65570

    static func isDenied(_ error: NWError) -> Bool {
        if case .dns(let code) = error { return code == policyDenied }
        return false
    }
}

// MARK: - Advertising (the serving device)

@MainActor
final class DeviceLinkListener {

    enum State: Equatable {
        case starting
        case ready
        case failed
    }

    var onConnection: ((NWConnection) -> Void)?
    var onState: ((State) -> Void)?
    /// Bonjour has taken (true) or dropped (false) the advertisement. A
    /// listener can be "ready" and still invisible: when the system
    /// refuses the app the local network, the registration simply never
    /// arrives and nothing reports an error.
    var onAdvertised: ((Bool) -> Void)?

    private var listener: NWListener?

    /// The port this device listens on, once it does.
    var port: UInt16? { listener?.port?.rawValue }

    func start(name: String, tag: String) {
        stop()
        let listener: NWListener
        do {
            listener = try NWListener(using: DeviceLinkSocket.parameters)
        } catch {
            onState?(.failed)
            return
        }
        var record = NWTXTRecord()
        record["tag"] = tag
        record["v"] = String(DeviceLinkProtocol.version)
        listener.service = NWListener.Service(
            name: name, type: DeviceLinkProtocol.serviceType,
            domain: DeviceLinkProtocol.serviceDomain, txtRecord: record)
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor [weak self] in
                guard let self, self.listener != nil else {
                    connection.cancel()
                    return
                }
                self.onConnection?(connection)
            }
        }
        listener.serviceRegistrationUpdateHandler = { [weak self] change in
            let isAdvertised: Bool
            switch change {
            case .add(let endpoint):
                DeviceLinkLog.discovery.info("Advertising as \(String(describing: endpoint), privacy: .public)")
                isAdvertised = true
            case .remove(let endpoint):
                DeviceLinkLog.discovery.info("No longer advertising \(String(describing: endpoint), privacy: .public)")
                isAdvertised = false
            @unknown default:
                return
            }
            Task { @MainActor [weak self] in
                guard let self, self.listener != nil else { return }
                self.onAdvertised?(isAdvertised)
            }
        }
        listener.stateUpdateHandler = { [weak self] state in
            DeviceLinkLog.discovery.info("Listener: \(String(describing: state), privacy: .public)")
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready: self.onState?(.ready)
                case .failed, .cancelled: self.onState?(.failed)
                case .waiting(let error) where DeviceLinkPermission.isDenied(error):
                    self.onState?(.failed)
                // Waiting otherwise: the network is not there yet (Wi-Fi
                // off). The listener resumes by itself when it is.
                default: self.onState?(.starting)
                }
            }
        }
        self.listener = listener
        onState?(.starting)
        listener.start(queue: .main)
    }

    func stop() {
        guard let listener else { return }
        self.listener = nil
        // The handlers go first: a cancelled listener reports "cancelled",
        // which must not read as a failure of the one started next.
        listener.stateUpdateHandler = nil
        listener.newConnectionHandler = nil
        listener.serviceRegistrationUpdateHandler = nil
        listener.cancel()
    }

    var isRunning: Bool { listener != nil }
}

// MARK: - Browsing (the asking device)

@MainActor
final class DeviceLinkBrowser {

    var onChange: (([DeviceLinkNearbyDevice]) -> Void)?
    /// The Local Network permission was refused (true), or browsing
    /// works after all (false).
    var onDenied: ((Bool) -> Void)?
    /// This device's own tag, so it does not list itself when it serves too.
    var ownTag: String?

    private var browser: NWBrowser?

    var isRunning: Bool { browser != nil }

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: DeviceLinkProtocol.serviceType, domain: DeviceLinkProtocol.serviceDomain),
            using: DeviceLinkSocket.parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let devices = Self.devices(from: results)
            DeviceLinkLog.discovery.info("Browser sees \(devices.count) device(s)")
            Task { @MainActor [weak self] in
                guard let self, self.browser != nil else { return }
                self.onChange?(devices.filter { $0.tag == nil || $0.tag != self.ownTag })
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            DeviceLinkLog.discovery.info("Browser: \(String(describing: state), privacy: .public)")
            Task { @MainActor [weak self] in
                guard let self, self.browser != nil else { return }
                switch state {
                case .waiting(let error): self.onDenied?(DeviceLinkPermission.isDenied(error))
                case .ready: self.onDenied?(false)
                default: break
                }
                if case .failed = state {
                    // Bonjour was restarted under us (it happens after the
                    // network changes): look again from scratch.
                    self.stop()
                    self.onChange?([])
                    self.start()
                }
            }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    func stop() {
        guard let browser else { return }
        self.browser = nil
        browser.browseResultsChangedHandler = nil
        browser.stateUpdateHandler = nil
        browser.cancel()
    }

    nonisolated private static func devices(from results: Set<NWBrowser.Result>) -> [DeviceLinkNearbyDevice] {
        results.compactMap { result -> DeviceLinkNearbyDevice? in
            guard case .service(let name, _, _, _) = result.endpoint else { return nil }
            var tag: String?
            if case .bonjour(let record) = result.metadata { tag = record["tag"] }
            return DeviceLinkNearbyDevice(
                name: DeviceLinkStore.cleanName(name), tag: tag.map { String($0.prefix(32)) }, endpoint: result.endpoint)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
