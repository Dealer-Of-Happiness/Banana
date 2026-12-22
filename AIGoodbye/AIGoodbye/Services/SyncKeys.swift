//
//  SyncKeys.swift
//  AIGoodbye
//
//  The key iCloud sync seals everything with, and the sealing itself.
//
//  The key is 256 random bits made on the first device that switches sync
//  on. It is kept in the iCloud Keychain (a synchronizable Keychain item),
//  which Apple encrypts end to end between the user's own devices. The
//  files in iCloud Drive are sealed with it before they leave the device,
//  so iCloud Drive holds nothing it can read: no text, no titles, not even
//  which file is a conversation and which a remembered fact (file names
//  are keyed hashes).
//
//  A second device finds the key in its Keychain once iCloud Keychain has
//  delivered it. Until then it can do nothing with the files, and says so.
//

import Foundation
import CryptoKit
import Security

// MARK: - The key

nonisolated struct SyncKey: Sendable {
    /// Names the key without giving anything of it away: files and the
    /// folder say which key they were sealed with.
    let id: String
    let key: SymmetricKey

    init(id: String, key: SymmetricKey) {
        self.id = id
        self.key = key
    }

    /// A new random key. Nil only if the system's random source fails.
    static func generate() -> SyncKey? {
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        guard status == errSecSuccess else { return nil }
        return SyncKey(id: id(for: bytes), key: SymmetricKey(data: bytes))
    }

    static func id(for keyBytes: Data) -> String {
        String(RecordDigest.hex(SHA256.hash(data: Data("AiGoodbye sync key id".utf8) + keyBytes)).prefix(16))
    }

    /// Seals file contents.
    var sealing: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("AiGoodbye sync contents".utf8), outputByteCount: 32)
    }

    /// Turns an item's kind and id into a file name.
    var naming: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("AiGoodbye sync names".utf8), outputByteCount: 32)
    }
}

// MARK: - Where the key is kept

nonisolated protocol SyncKeyStoring: Sendable {
    /// The key with this id, or nil when this device does not have it
    /// (yet).
    func key(id: String) -> SymmetricKey?
    func save(_ key: SyncKey) -> Bool
    func delete(id: String)
}

/// The iCloud Keychain: a generic password marked synchronizable, which
/// the system carries to the user's other devices end to end encrypted.
nonisolated struct KeychainSyncKeys: SyncKeyStoring {
    static let service = "com.aigoodbye.AIGoodbye.sync-key"

    private func query(id: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: id,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any
        ]
    }

    func key(id: String) -> SymmetricKey? {
        var query = query(id: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    func save(_ key: SyncKey) -> Bool {
        var attributes = query(id: key.id)
        attributes[kSecValueData as String] = key.key.withUnsafeBytes { Data($0) }
        // A synchronizable item cannot be "this device only"; after first
        // unlock, so a sync started in the background can still read it.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemDelete(query(id: key.id) as CFDictionary)
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    func delete(id: String) {
        SecItemDelete(query(id: id) as CFDictionary)
    }
}

// MARK: - What is sealed

/// The kinds of item sync carries.
nonisolated enum SyncKind: String, Codable, Sendable, CaseIterable {
    case persona, project, memory, library, conversation
    /// The stored files records refer to.
    case picture, document

    var isFile: Bool { self == .picture || self == .document }

    /// The order records are written back in: what others refer to first
    /// (a project names a persona, a chat sits in a project).
    static let records: [SyncKind] = [.persona, .project, .memory, .library, .conversation]
}

nonisolated struct SyncItemID: Hashable, Codable, Sendable {
    var kind: SyncKind
    var id: UUID
}

/// A document's stored text with its name, as one sealed file.
nonisolated struct SyncDocumentFile: Codable, Sendable {
    var name: String
    var text: String
}

nonisolated enum SyncEnvelopeError: Error, Equatable {
    /// Not a file this app sealed.
    case notOurs
    /// Sealed with a key this device does not have.
    case unknownKey(String)
    /// Changed, cut short, or put under another name.
    case damaged
    /// Written by a later version in a form this one cannot read.
    case newerVersion
}

/// One sealed file: who it is (kind, id), when it was last changed, whether
/// it marks a deletion, and the contents.
///
///     "AIGSYNC1", length of the key id (1 byte), key id,
///     nonce (12 bytes), sealed bytes, tag (16 bytes)
///
/// Sealed inside: length of the description (4 bytes), the description
/// (JSON), the contents. The file's name and the key id are sealed with it,
/// so a file copied over another one's name does not open.
nonisolated enum SyncEnvelope {
    static let magic = Data("AIGSYNC1".utf8)
    static let version = 1
    static let recordSuffix = ".aigsync"
    static let fileSuffix = ".aigfile"
    /// Plain files beside the sealed ones.
    static let keyInfoName = "keyinfo.json"
    static let resetName = "reset.json"

    nonisolated struct Meta: Codable, Sendable, Equatable {
        var v: Int = SyncEnvelope.version
        var kind: String
        var id: UUID
        var modifiedAt: Date
        /// True for the marker left where an item was deleted.
        var deleted: Bool = false
        /// The fingerprint of the version this one replaced in the folder,
        /// as its writer knew it; nil for a first upload. A reader whose
        /// own last upload is not what this was written over knows that
        /// the two were written side by side, and joins them instead of
        /// taking this one for the successor of its own.
        var replaced: String?
    }

    /// Which key the folder is sealed with. Readable by anyone and worth
    /// nothing without the key.
    nonisolated struct KeyInfo: Codable, Sendable, Equatable {
        var keyId: String
        var createdAt: Date
    }

    /// Left in the folder when a device removed the cloud copy: the other
    /// devices stop syncing instead of filling the folder again.
    nonisolated struct Reset: Codable, Sendable, Equatable {
        var id: String
        var at: Date
    }

    /// The file an item is kept in. A keyed hash: without the key, a name
    /// says neither what kind of item it is nor which.
    static func name(for item: SyncItemID, key: SyncKey) -> String {
        let code = HMAC<SHA256>.authenticationCode(
            for: Data((item.kind.rawValue + ":" + item.id.uuidString).utf8), using: key.naming)
        return RecordDigest.hex(code.prefix(20)) + (item.kind.isFile ? fileSuffix : recordSuffix)
    }

    static func seal(_ meta: Meta, contents: Data, name: String, key: SyncKey) throws -> Data {
        let metaData = try JSONEncoder().encode(meta)
        var plain = BackupFormat.bigEndian(UInt32(metaData.count))
        plain.append(metaData)
        plain.append(contents)
        let keyId = Data(key.id.utf8)
        var out = magic
        out.append(UInt8(keyId.count))
        out.append(keyId)
        let box = try AES.GCM.seal(plain, using: key.sealing, authenticating: out + Data(name.utf8))
        out.append(contentsOf: box.nonce)
        out.append(box.ciphertext)
        out.append(box.tag)
        return out
    }

    /// The id of the key a file says it was sealed with.
    static func keyId(of data: Data) -> String? {
        guard data.count > magic.count + 1, data.prefix(magic.count) == magic else { return nil }
        let length = Int(data[data.startIndex + magic.count])
        let start = data.startIndex + magic.count + 1
        guard data.count >= magic.count + 1 + length else { return nil }
        return String(data: data[start..<start + length], encoding: .utf8)
    }

    static func open(_ data: Data, name: String, key: SyncKey) throws -> (meta: Meta, contents: Data) {
        guard let keyId = keyId(of: data) else { throw SyncEnvelopeError.notOurs }
        guard keyId == key.id else { throw SyncEnvelopeError.unknownKey(keyId) }
        let headerLength = magic.count + 1 + Data(keyId.utf8).count
        let header = data.prefix(headerLength)
        let rest = data.dropFirst(headerLength)
        guard rest.count >= 12 + 16 else { throw SyncEnvelopeError.damaged }
        let plain: Data
        do {
            let box = try AES.GCM.SealedBox(
                nonce: try AES.GCM.Nonce(data: rest.prefix(12)),
                ciphertext: rest.dropFirst(12).dropLast(16),
                tag: rest.suffix(16))
            plain = try AES.GCM.open(box, using: key.sealing, authenticating: Data(header) + Data(name.utf8))
        } catch {
            throw SyncEnvelopeError.damaged
        }
        guard plain.count >= 4 else { throw SyncEnvelopeError.damaged }
        let metaLength = Int(BackupFormat.integer(UInt32.self, from: plain.prefix(4)))
        guard plain.count >= 4 + metaLength else { throw SyncEnvelopeError.damaged }
        let metaData = plain.dropFirst(4).prefix(metaLength)
        // The version first, on its own: a later version's description may
        // not decode as this one's.
        let object = try? JSONSerialization.jsonObject(with: metaData) as? [String: Any]
        if let written = object?["v"] as? Int, written > version { throw SyncEnvelopeError.newerVersion }
        guard let meta = try? JSONDecoder().decode(Meta.self, from: metaData) else { throw SyncEnvelopeError.damaged }
        return (meta, Data(plain.dropFirst(4 + metaLength)))
    }
}
