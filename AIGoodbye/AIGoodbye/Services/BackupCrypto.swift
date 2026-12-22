//
//  BackupCrypto.swift
//  AIGoodbye
//
//  The encrypted file a backup is written to and read from.
//
//  The passphrase becomes a key with PBKDF2-HMAC-SHA256 (a salt of the
//  file's own and enough rounds that guessing passphrases is slow). The
//  contents are sealed with AES-256-GCM one megabyte at a time, so a backup
//  of several gigabytes of recordings is written and read without ever
//  being in memory as a whole. Every piece is sealed together with its
//  number, with the header, and with whether it is the last one: a piece
//  that was changed, moved, or cut off the end fails to open.
//
//  Layout of the file:
//
//      "AIGOODBK"                         8 bytes
//      format version                     2 bytes, big endian
//      length of the header               4 bytes, big endian
//      header                             JSON (BackupHeader)
//      pieces, each:
//          length of the sealed bytes     4 bytes, big endian
//          sealed bytes
//          authentication tag             16 bytes
//
//  Nothing here knows what a backup contains; BackupArchive does.
//

import Foundation
import CryptoKit
import CommonCrypto
import Security

// MARK: - Errors

/// Why a backup could not be written, read or restored, worded for the user.
nonisolated enum BackupError: LocalizedError, Equatable {
    /// The passphrase does not open this file.
    case wrongPassphrase
    /// The file ends before the backup does.
    case truncated
    /// The file was changed after it was written.
    case damaged
    /// Not a backup of this app at all.
    case notABackup
    /// Written by a later version of the app; carries that version.
    case newerVersion(String)
    case passphraseTooShort
    case notEnoughSpace
    case cannotRead
    case cannotWrite
    /// A restore stopped halfway and the earlier data was put back.
    case restoreFailedDataPutBack
    /// A restore stopped halfway and putting the earlier data back failed
    /// too; the safety copy is still on the device.
    case restoreFailedSafetyCopyKept
    /// Another backup or restore is running.
    case busy

    var errorDescription: String? {
        switch self {
        case .wrongPassphrase:
            return L10n.text("That passphrase doesn't open this backup. Check for typos and try again.")
        case .truncated:
            return L10n.text("This backup file is incomplete: it ends before the backup does. It may not have finished copying. Nothing was changed.")
        case .damaged:
            return L10n.text("This backup file is damaged and can't be restored. Nothing was changed.")
        case .notABackup:
            return L10n.text("This file is not an AiGoodbye backup.")
        case .newerVersion(let version):
            return L10n.text("This backup was made by a newer version of AiGoodbye (\(version)). Update the app, then restore it.")
        case .passphraseTooShort:
            return L10n.text("Use a passphrase of at least \(String(BackupPassphrase.minimumLength)) characters.")
        case .notEnoughSpace:
            return L10n.text("There isn't enough free space on this device for that. Free up some storage and try again.")
        case .cannotRead:
            return L10n.text("The backup file couldn't be read. Nothing was changed.")
        case .cannotWrite:
            return L10n.text("The backup couldn't be written. The device may be out of space.")
        case .restoreFailedDataPutBack:
            return L10n.text("The restore couldn't be finished, so everything was put back the way it was. Nothing was lost.")
        case .restoreFailedSafetyCopyKept:
            return L10n.text("The restore couldn't be finished. A safety copy of your earlier data is kept on this device and will be put back the next time the app starts.")
        case .busy:
            return L10n.text("A backup or restore is already running.")
        }
    }
}

// MARK: - Passphrase

nonisolated enum BackupPassphrase {
    /// Short enough to be typed on a phone, long enough that the slow key
    /// derivation makes guessing it expensive.
    static let minimumLength = 8

    static func isAcceptable(_ passphrase: String) -> Bool {
        passphrase.count >= minimumLength
    }

    /// The bytes the key is derived from. Composed form: "é" typed as one
    /// character on one keyboard and as "e" plus an accent on another must
    /// be the same passphrase.
    static func bytes(of passphrase: String) -> [UInt8] {
        Array(passphrase.precomposedStringWithCanonicalMapping.utf8)
    }
}

// MARK: - Key derivation

nonisolated enum BackupKDF {
    static let name = "PBKDF2-HMAC-SHA256"
    /// What OWASP recommends for PBKDF2 with SHA-256 (2023): about a third
    /// of a second on a current iPhone, once per backup.
    static let defaultRounds = 600_000
    /// A header asking for fewer rounds than this, or more than the upper
    /// bound, is not one this app wrote: fewer is the safety copy's random
    /// passphrase at most, more would only stall the reader.
    static let acceptedRounds = 1_000...20_000_000
    static let saltLength = 32

    /// The two keys of a file: one seals the contents, the other proves the
    /// passphrase before anything is opened.
    struct Keys {
        let sealing: SymmetricKey
        let check: SymmetricKey
    }

    static func keys(passphrase: String, salt: Data, rounds: Int) throws -> Keys {
        let master = SymmetricKey(data: try derive(passphrase: passphrase, salt: salt, rounds: rounds))
        return Keys(
            sealing: HKDF<SHA256>.deriveKey(
                inputKeyMaterial: master, info: Data("AiGoodbye backup contents".utf8), outputByteCount: 32),
            check: HKDF<SHA256>.deriveKey(
                inputKeyMaterial: master, info: Data("AiGoodbye backup passphrase check".utf8), outputByteCount: 32)
        )
    }

    /// PBKDF2-HMAC-SHA256 itself, 32 bytes out. Apart from `keys` so it can
    /// be held against the published test values.
    static func derive(passphrase: String, salt: Data, rounds: Int) throws -> [UInt8] {
        let password = BackupPassphrase.bytes(of: passphrase).map { CChar(bitPattern: $0) }
        var derived = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { (saltBytes: UnsafeRawBufferPointer) -> Int32 in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                password, password.count,
                saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                UInt32(rounds),
                &derived, derived.count
            )
        }
        guard status == kCCSuccess else { throw BackupError.cannotRead }
        return derived
    }

    /// What the header carries so a wrong passphrase is told apart from a
    /// damaged file before a single piece is opened.
    static func passphraseCheck(_ keys: Keys, salt: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: salt, using: keys.check).prefix(16))
    }
}

// MARK: - Header

/// The readable part at the start of a backup: what is needed to derive the
/// key and nothing about the contents.
nonisolated struct BackupHeader: Codable, Equatable, Sendable {
    var formatVersion: Int
    /// The app version that wrote the file, for the "made by a newer
    /// version" message.
    var appVersion: String
    var createdAt: Date
    var kdf: String
    var rounds: Int
    var salt: Data
    var cipher: String
    /// The most plain bytes one piece holds.
    var pieceSize: Int
    /// The first four bytes of every piece's nonce; the other eight are the
    /// piece's number.
    var noncePrefix: Data
    var passphraseCheck: Data
}

nonisolated enum BackupFormat {
    static let magic = Data("AIGOODBK".utf8)
    /// Raised when a file written by this version could not be read by an
    /// earlier one.
    static let version = 1
    static let cipher = "AES-256-GCM"
    static let pieceSize = 1 << 20
    static let tagLength = 16
    /// A header is a few hundred bytes; anything much larger is not ours.
    static let maximumHeaderLength = 64 * 1024
    static let fileExtension = "aigbackup"

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    static func nonce(prefix: Data, piece: UInt64) throws -> AES.GCM.Nonce {
        var bytes = prefix
        withUnsafeBytes(of: piece.bigEndian) { bytes.append(contentsOf: $0) }
        return try AES.GCM.Nonce(data: bytes)
    }

    /// Sealed with every piece: the header as written, the piece's number
    /// and whether it is the last. A piece from another file, out of order,
    /// or passed off as the end does not open.
    static func authenticated(headerDigest: Data, piece: UInt64, isLast: Bool) -> Data {
        var bytes = headerDigest
        withUnsafeBytes(of: piece.bigEndian) { bytes.append(contentsOf: $0) }
        bytes.append(isLast ? 1 : 0)
        return bytes
    }

    static func bigEndian(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    static func bigEndian(_ value: UInt16) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    static func bigEndian(_ value: UInt64) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    static func integer<T: FixedWidthInteger>(_ type: T.Type, from data: Data) -> T {
        var value: T = 0
        for byte in data.prefix(MemoryLayout<T>.size) { value = (value << 8) | T(byte) }
        return value
    }
}

// MARK: - Writing

/// Writes one encrypted file, piece by piece. Not safe to share between
/// threads: the actor that owns it (BackupFileWriter) is what makes it so.
nonisolated final class EncryptedStreamWriter {
    private let handle: FileHandle
    private let url: URL
    private let key: SymmetricKey
    private let header: BackupHeader
    private let headerDigest: Data
    private var buffer = Data()
    private var piece: UInt64 = 0
    private var finished = false

    /// How many plain bytes have been handed in so far.
    private(set) var bytesWritten: Int64 = 0

    /// - Parameter rounds: `BackupKDF.defaultRounds` for a passphrase a
    ///   person chose. The safety copy made before a restore uses a random
    ///   passphrase of 256 bits, which needs no slowing down.
    init(
        url: URL,
        passphrase: String,
        rounds: Int = BackupKDF.defaultRounds,
        appVersion: String = BackupFormat.appVersion,
        pieceSize: Int = BackupFormat.pieceSize,
        now: Date = Date()
    ) throws {
        var salt = Data(count: BackupKDF.saltLength)
        var prefix = Data(count: 4)
        let saltStatus = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        let prefixStatus = prefix.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        guard saltStatus == errSecSuccess, prefixStatus == errSecSuccess else { throw BackupError.cannotWrite }

        let keys = try BackupKDF.keys(passphrase: passphrase, salt: salt, rounds: rounds)
        let header = BackupHeader(
            formatVersion: BackupFormat.version,
            appVersion: appVersion,
            createdAt: now,
            kdf: BackupKDF.name,
            rounds: rounds,
            salt: salt,
            cipher: BackupFormat.cipher,
            pieceSize: pieceSize,
            noncePrefix: prefix,
            passphraseCheck: BackupKDF.passphraseCheck(keys, salt: salt)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let headerJSON = try encoder.encode(header)
        var start = BackupFormat.magic
        start.append(BackupFormat.bigEndian(UInt16(BackupFormat.version)))
        start.append(BackupFormat.bigEndian(UInt32(headerJSON.count)))
        start.append(headerJSON)

        let fm = FileManager.default
        try? fm.removeItem(at: url)
        guard fm.createFile(atPath: url.path, contents: nil) else { throw BackupError.cannotWrite }
        let opened: FileHandle
        do {
            opened = try FileHandle(forWritingTo: url)
            try opened.write(contentsOf: start)
        } catch {
            try? fm.removeItem(at: url)
            throw BackupError.cannotWrite
        }
        self.handle = opened
        self.url = url
        self.key = keys.sealing
        self.header = header
        self.headerDigest = Data(SHA256.hash(data: start))
    }

    func write(_ data: Data) throws {
        guard !finished else { throw BackupError.cannotWrite }
        buffer.append(data)
        bytesWritten += Int64(data.count)
        while buffer.count >= header.pieceSize {
            try seal(buffer.prefix(header.pieceSize), isLast: false)
            buffer.removeSubrange(buffer.startIndex..<buffer.startIndex + header.pieceSize)
        }
    }

    /// Seals what is left as the last piece. A file without one is, to the
    /// reader, a file that was cut short.
    func finish() throws {
        guard !finished else { return }
        try seal(buffer, isLast: true)
        buffer.removeAll()
        finished = true
        do {
            try handle.synchronize()
            try handle.close()
        } catch {
            throw BackupError.cannotWrite
        }
    }

    /// Give up and leave no half-written file behind.
    func abandon() {
        try? handle.close()
        try? FileManager.default.removeItem(at: url)
        finished = true
    }

    private func seal(_ plain: Data, isLast: Bool) throws {
        do {
            let box = try AES.GCM.seal(
                plain, using: key,
                nonce: try BackupFormat.nonce(prefix: header.noncePrefix, piece: piece),
                authenticating: BackupFormat.authenticated(headerDigest: headerDigest, piece: piece, isLast: isLast)
            )
            var out = BackupFormat.bigEndian(UInt32(box.ciphertext.count))
            out.append(box.ciphertext)
            out.append(box.tag)
            try handle.write(contentsOf: out)
            piece += 1
        } catch {
            throw BackupError.cannotWrite
        }
    }
}

// MARK: - Reading

/// Reads one encrypted file, piece by piece, checking each as it goes.
nonisolated final class EncryptedStreamReader {
    let header: BackupHeader
    private let handle: FileHandle
    private let key: SymmetricKey
    private let headerDigest: Data
    private var piece: UInt64 = 0
    private var current = Data()
    private var offset = 0
    private var sawLastPiece = false

    /// The header of a file, without a passphrase: enough to say whether it
    /// is a backup, and of which version.
    static func header(of url: URL) throws -> BackupHeader {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw BackupError.cannotRead
        }
        defer { try? handle.close() }
        return try readHeader(from: handle).header
    }

    private static func readHeader(from handle: FileHandle) throws -> (header: BackupHeader, digest: Data) {
        let fixedLength = BackupFormat.magic.count + 2 + 4
        let fixed = try read(fixedLength, from: handle)
        // A file too short to hold the magic is no backup; one that starts
        // like a backup and then stops was cut short.
        guard fixed.count >= BackupFormat.magic.count else { throw BackupError.notABackup }
        guard fixed.prefix(BackupFormat.magic.count) == BackupFormat.magic else { throw BackupError.notABackup }
        guard fixed.count == fixedLength else { throw BackupError.truncated }
        let version = Int(BackupFormat.integer(UInt16.self, from: fixed.dropFirst(BackupFormat.magic.count).prefix(2)))
        let length = Int(BackupFormat.integer(UInt32.self, from: fixed.suffix(4)))
        guard length > 0, length <= BackupFormat.maximumHeaderLength else { throw BackupError.damaged }
        let json = try read(length, from: handle)
        guard json.count == length else { throw BackupError.truncated }

        if version > BackupFormat.version {
            // A later format may have a header this version cannot decode
            // in full; its app version is all the message needs.
            let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any]
            throw BackupError.newerVersion(object?["appVersion"] as? String ?? "?")
        }
        guard let header = try? JSONDecoder().decode(BackupHeader.self, from: json) else { throw BackupError.damaged }
        guard header.kdf == BackupKDF.name, header.cipher == BackupFormat.cipher,
              BackupKDF.acceptedRounds.contains(header.rounds),
              header.noncePrefix.count == 4, !header.salt.isEmpty,
              header.pieceSize > 0, header.pieceSize <= 64 << 20 else { throw BackupError.damaged }
        return (header, Data(SHA256.hash(data: fixed + json)))
    }

    private static func read(_ count: Int, from handle: FileHandle) throws -> Data {
        do {
            return try handle.read(upToCount: count) ?? Data()
        } catch {
            throw BackupError.cannotRead
        }
    }

    /// Opens the file and proves the passphrase. Throws `wrongPassphrase`
    /// before any of the contents are touched.
    init(url: URL, passphrase: String) throws {
        let opened: FileHandle
        do {
            opened = try FileHandle(forReadingFrom: url)
        } catch {
            throw BackupError.cannotRead
        }
        do {
            let (header, digest) = try Self.readHeader(from: opened)
            let keys = try BackupKDF.keys(passphrase: passphrase, salt: header.salt, rounds: header.rounds)
            guard BackupKDF.passphraseCheck(keys, salt: header.salt) == header.passphraseCheck else {
                throw BackupError.wrongPassphrase
            }
            self.header = header
            self.headerDigest = digest
            self.key = keys.sealing
            self.handle = opened
        } catch {
            try? opened.close()
            throw error
        }
    }

    deinit {
        try? handle.close()
    }

    /// True once every byte of the backup has been handed out.
    var isAtEnd: Bool {
        offset >= current.count && sawLastPiece
    }

    /// The next `count` bytes; fewer only when the backup ends first.
    func read(upTo count: Int) throws -> Data {
        var out = Data()
        out.reserveCapacity(min(count, header.pieceSize))
        while out.count < count {
            if offset >= current.count {
                guard !sawLastPiece else { break }
                try openNextPiece()
                continue
            }
            let take = min(count - out.count, current.count - offset)
            let start = current.startIndex + offset
            out.append(current[start..<start + take])
            offset += take
        }
        return out
    }

    /// Exactly `count` bytes. A backup that ends inside them was built
    /// wrongly or cut short.
    func readExactly(_ count: Int) throws -> Data {
        let data = try read(upTo: count)
        guard data.count == count else { throw BackupError.truncated }
        return data
    }

    private func openNextPiece() throws {
        let lengthBytes = try Self.read(4, from: handle)
        // The file ends where a piece should begin, and the last piece has
        // not been seen: the end is missing.
        guard lengthBytes.count == 4 else { throw BackupError.truncated }
        let length = Int(BackupFormat.integer(UInt32.self, from: lengthBytes))
        guard length <= header.pieceSize else { throw BackupError.damaged }
        let sealed = try Self.read(length + BackupFormat.tagLength, from: handle)
        guard sealed.count == length + BackupFormat.tagLength else { throw BackupError.truncated }
        let ciphertext = sealed.prefix(length)
        let tag = sealed.suffix(BackupFormat.tagLength)

        // Whether a piece is the last is part of what it was sealed with,
        // so it is found by trying: as a middle piece first, then as the
        // end. A piece that opens as neither was changed.
        for isLast in [false, true] {
            guard let nonce = try? BackupFormat.nonce(prefix: header.noncePrefix, piece: piece),
                  let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag),
                  let plain = try? AES.GCM.open(
                      box, using: key,
                      authenticating: BackupFormat.authenticated(headerDigest: headerDigest, piece: piece, isLast: isLast)
                  ) else { continue }
            current = plain
            offset = 0
            piece += 1
            sawLastPiece = isLast
            if isLast {
                // Nothing may follow the end.
                let extra = try Self.read(1, from: handle)
                guard extra.isEmpty else { throw BackupError.damaged }
            }
            return
        }
        throw BackupError.damaged
    }
}
