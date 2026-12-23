//
//  DeviceLinkStore.swift
//  AIGoodbye
//
//  Which devices this one is paired with, and the key for each.
//
//  The list (names, when, which models were offered last) is ordinary
//  settings data. The keys are in the Keychain, on this device only: they
//  are not part of an iCloud Keychain and do not travel in a backup, so a
//  pairing restored onto another phone is a name without a key, and is
//  dropped. Pairing again takes ten seconds; a copied key would let a
//  device nobody paired talk to the Mac.
//

import Foundation
import CryptoKit
import Security
import UIKit
import Combine

/// A device this one is paired with.
nonisolated struct DeviceLinkPeer: Codable, Equatable, Identifiable, Sendable {

    nonisolated enum Role: String, Codable, Sendable {
        /// It answers for this device: this device typed its code.
        case serves
        /// This device answers for it: it typed this device's code.
        case asks
    }

    /// The pairing's id, as hex. The same on both devices.
    var id: String
    var deviceId: String
    var name: String
    var role: Role
    var pairedAt: Date
    var lastConnected: Date?
    /// What it offered when it was last connected (a serving device).
    var models: [DeviceLinkModelInfo] = []

    var pairingId: Data {
        var bytes = Data()
        var index = id.startIndex
        while let next = id.index(index, offsetBy: 2, limitedBy: id.endIndex), index < id.endIndex {
            if let byte = UInt8(id[index..<next], radix: 16) { bytes.append(byte) }
            index = next
        }
        return bytes
    }
}

// MARK: - Keys

nonisolated protocol DeviceLinkKeyStoring: Sendable {
    func key(id: String) -> SymmetricKey?
    func save(_ key: SymmetricKey, id: String) -> Bool
    func delete(id: String)
}

nonisolated struct DeviceLinkKeychain: DeviceLinkKeyStoring {
    static let service = "com.aigoodbye.devicelink"

    private func query(id: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: id,
        ]
    }

    func key(id: String) -> SymmetricKey? {
        var query = query(id: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    func save(_ key: SymmetricKey, id: String) -> Bool {
        var attributes = query(id: id)
        attributes[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        // Readable once the device has been unlocked after a restart, so
        // a Mac that shares its models keeps doing so with its screen
        // locked; and on this device only.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemDelete(query(id: id) as CFDictionary)
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    func delete(id: String) {
        SecItemDelete(query(id: id) as CFDictionary)
    }
}

/// Keys kept in memory, for the tests.
nonisolated final class DeviceLinkMemoryKeys: DeviceLinkKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: SymmetricKey] = [:]

    func key(id: String) -> SymmetricKey? {
        lock.withLock { keys[id] }
    }

    func save(_ key: SymmetricKey, id: String) -> Bool {
        lock.withLock { keys[id] = key }
        return true
    }

    func delete(id: String) {
        lock.withLock { keys[id] = nil }
    }
}

// MARK: - The list

@MainActor
final class DeviceLinkStore: ObservableObject {

    @Published private(set) var peers: [DeviceLinkPeer]
    /// How this device introduces itself to the others. Editable in
    /// Devices: iOS no longer tells apps the name from Settings.
    @Published var deviceName: String {
        didSet { defaults.set(deviceName, forKey: Self.nameKey) }
    }
    /// Stays the same for the life of the installation. Not secret.
    let deviceId: String
    let keys: any DeviceLinkKeyStoring

    private let defaults: UserDefaults

    private static let peersKey = "deviceLinkPeers"
    private static let idKey = "deviceLinkDeviceId"
    private static let nameKey = "deviceLinkDeviceName"
    /// A constant; `cleanName` reads it from any thread.
    nonisolated static let maxNameCharacters = 40

    init(defaults: UserDefaults = .standard, keys: any DeviceLinkKeyStoring = DeviceLinkKeychain()) {
        self.defaults = defaults
        self.keys = keys
        if let stored = defaults.string(forKey: Self.idKey) {
            deviceId = stored
        } else {
            deviceId = UUID().uuidString
            defaults.set(deviceId, forKey: Self.idKey)
        }
        deviceName = defaults.string(forKey: Self.nameKey) ?? Self.defaultName
        let stored = defaults.data(forKey: Self.peersKey)
            .flatMap { try? JSONDecoder().decode([DeviceLinkPeer].self, from: $0) } ?? []
        // A pairing without its key (a backup restored onto another
        // device) cannot connect to anything.
        peers = stored.filter { keys.key(id: $0.id) != nil }
        if peers.count != stored.count { save() }
    }

    private static var defaultName: String {
        if ProcessInfo.processInfo.isiOSAppOnMac { return "Mac" }
        let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "AiGoodbye" : name
    }

    /// A name as it arrives from another device: trimmed, one line, short.
    nonisolated static func cleanName(_ raw: String) -> String {
        let oneLine = raw.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(oneLine.prefix(maxNameCharacters))
    }

    private func save() {
        if let data = try? JSONEncoder().encode(peers) {
            defaults.set(data, forKey: Self.peersKey)
        }
    }

    func peer(id: String) -> DeviceLinkPeer? {
        peers.first { $0.id == id }
    }

    func key(for pairingId: Data) -> SymmetricKey? {
        let id = DeviceLinkCrypto.hex(pairingId)
        guard peers.contains(where: { $0.id == id }) else { return nil }
        return keys.key(id: id)
    }

    /// Keeps a new pairing. Pairing with the same device in the same role
    /// again replaces the old one, so a device appears once.
    @discardableResult
    func add(_ peer: DeviceLinkPeer, key: SymmetricKey) -> Bool {
        guard keys.save(key, id: peer.id) else { return false }
        for old in peers where old.deviceId == peer.deviceId && old.role == peer.role && old.id != peer.id {
            keys.delete(id: old.id)
        }
        peers.removeAll { $0.id == peer.id || ($0.deviceId == peer.deviceId && $0.role == peer.role) }
        peers.append(peer)
        save()
        return true
    }

    func remove(id: String) {
        keys.delete(id: id)
        peers.removeAll { $0.id == id }
        save()
    }

    func update(id: String, name: String? = nil, models: [DeviceLinkModelInfo]? = nil, connected: Date? = nil) {
        guard let index = peers.firstIndex(where: { $0.id == id }) else { return }
        var peer = peers[index]
        if let name {
            let clean = Self.cleanName(name)
            if !clean.isEmpty { peer.name = clean }
        }
        if let models { peer.models = Array(models.prefix(50)) }
        if let connected { peer.lastConnected = connected }
        guard peer != peers[index] else { return }
        peers[index] = peer
        save()
    }
}
