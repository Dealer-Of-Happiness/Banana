//
//  BackupCryptoTests.swift
//  AIGoodbyeTests
//
//  The encrypted file under a backup: the key derivation against published
//  values, contents of every awkward length through the pieces and back,
//  and each way a file can be wrong (other passphrase, cut short, changed,
//  from a later version, not a backup at all) told apart.
//

import CryptoKit
import Foundation
import Testing
@testable import AIGoodbye

struct BackupCryptoTests {

    private static func temporaryFile(_ name: String = "stream") -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-backup-crypto-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(name + "." + BackupFormat.fileExtension)
    }

    private static func bytes(_ count: Int, seed: UInt8 = 7) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ Int(seed)) })
    }

    private static func write(_ plain: Data, to url: URL, passphrase: String = "Seehafen-Lindau-9", pieceSize: Int = 64) throws {
        let writer = try EncryptedStreamWriter(url: url, passphrase: passphrase, rounds: 1_000, pieceSize: pieceSize)
        // In uneven portions, as a backup writes records and files.
        var offset = 0
        var step = 1
        while offset < plain.count {
            let end = min(offset + step, plain.count)
            try writer.write(plain.subdata(in: offset..<end))
            offset = end
            step = step * 3 + 1
        }
        try writer.finish()
    }

    private static func readAll(_ url: URL, passphrase: String = "Seehafen-Lindau-9") throws -> Data {
        let reader = try EncryptedStreamReader(url: url, passphrase: passphrase)
        var out = Data()
        while !reader.isAtEnd {
            let chunk = try reader.read(upTo: 50)
            if chunk.isEmpty { break }
            out.append(chunk)
        }
        return out
    }

    // MARK: - Key derivation

    /// PBKDF2-HMAC-SHA256 with the widely published values for "password"
    /// and "salt": if these hold, the derivation is the standard one and a
    /// backup can be opened by any correct implementation.
    @Test func theKeyDerivationIsStandardPBKDF2() throws {
        let one = try BackupKDF.derive(passphrase: "password", salt: Data("salt".utf8), rounds: 1)
        #expect(RecordDigest.hex(one) == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
        let two = try BackupKDF.derive(passphrase: "password", salt: Data("salt".utf8), rounds: 2)
        #expect(RecordDigest.hex(two) == "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")
        let many = try BackupKDF.derive(passphrase: "password", salt: Data("salt".utf8), rounds: 4096)
        #expect(RecordDigest.hex(many) == "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    @Test func theDefaultIsSlowOnPurposeAndAPassphraseHasAMinimumLength() {
        #expect(BackupKDF.defaultRounds >= 600_000)
        #expect(BackupKDF.saltLength >= 16)
        #expect(!BackupPassphrase.isAcceptable("kurz"))
        #expect(!BackupPassphrase.isAcceptable("1234567"))
        #expect(BackupPassphrase.isAcceptable("12345678"))
    }

    /// "é" typed as one character and as "e" with a combining accent is the
    /// same passphrase.
    @Test func aPassphraseIsTheSameHoweverItsAccentsWereTyped() throws {
        let url = Self.temporaryFile()
        try Self.write(Self.bytes(300), to: url, passphrase: "Caf\u{00E9} am Hafen")
        #expect(try Self.readAll(url, passphrase: "Cafe\u{0301} am Hafen") == Self.bytes(300))
    }

    @Test func aFullStrengthBackupOpensWithItsPassphrase() throws {
        let url = Self.temporaryFile()
        let writer = try EncryptedStreamWriter(url: url, passphrase: "Bregenz am Bodensee")
        try writer.write(Self.bytes(5_000))
        try writer.finish()
        let header = try EncryptedStreamReader.header(of: url)
        #expect(header.rounds == BackupKDF.defaultRounds)
        #expect(header.kdf == "PBKDF2-HMAC-SHA256")
        #expect(header.cipher == "AES-256-GCM")
        #expect(header.salt.count == BackupKDF.saltLength)
        #expect(try Self.readAll(url, passphrase: "Bregenz am Bodensee") == Self.bytes(5_000))
    }

    // MARK: - Round trips

    @Test(arguments: [0, 1, 63, 64, 65, 127, 128, 129, 640, 1_000, 6_400, 10_007])
    func contentsOfAnyLengthComeBackExactly(count: Int) throws {
        let url = Self.temporaryFile()
        let plain = Self.bytes(count)
        try Self.write(plain, to: url)
        #expect(try Self.readAll(url) == plain)
    }

    @Test func nothingOfTheContentsIsReadableInTheFile() throws {
        let url = Self.temporaryFile()
        let secret = Data("Jonas von Halden wohnt in Lindau am Hafen. ".utf8)
        var plain = Data()
        for _ in 0..<40 { plain.append(secret) }
        try Self.write(plain, to: url, pieceSize: 256)
        let file = try Data(contentsOf: url)
        #expect(file.range(of: Data("Lindau".utf8)) == nil)
        #expect(file.range(of: Data("Halden".utf8)) == nil)
        // The same passphrase and contents never give the same file twice.
        let other = Self.temporaryFile()
        try Self.write(plain, to: other, pieceSize: 256)
        #expect(try Data(contentsOf: other) != file)
    }

    // MARK: - Wrong files

    @Test func aWrongPassphraseIsRecognisedAsThat() throws {
        let url = Self.temporaryFile()
        try Self.write(Self.bytes(900), to: url)
        #expect(throws: BackupError.wrongPassphrase) { try Self.readAll(url, passphrase: "Seehafen-Lindau-8") }
        #expect(throws: BackupError.wrongPassphrase) { try Self.readAll(url, passphrase: "") }
    }

    @Test func aFileCutShortAnywhereIsRecognisedAsIncomplete() throws {
        let url = Self.temporaryFile()
        try Self.write(Self.bytes(1_000), to: url)
        let whole = try Data(contentsOf: url)
        let headerLength = 14 + Int(BackupFormat.integer(UInt32.self, from: whole.subdata(in: 10..<14)))
        // Inside the header, at the first piece, inside a piece, between
        // two pieces, and just short of the end.
        let onePiece = 4 + 64 + 16
        for length in [9, 13, headerLength - 5, headerLength, headerLength + 2, headerLength + 30,
                       headerLength + onePiece, headerLength + onePiece * 3, whole.count - 1] {
            let cut = Self.temporaryFile("cut-\(length)")
            try whole.prefix(length).write(to: cut)
            #expect(throws: BackupError.truncated, "cut to \(length) of \(whole.count) bytes") {
                try Self.readAll(cut)
            }
        }
    }

    @Test func aChangedByteAnywhereInTheContentsIsNoticed() throws {
        let url = Self.temporaryFile()
        try Self.write(Self.bytes(1_000), to: url)
        let whole = try Data(contentsOf: url)
        let headerLength = 14 + Int(BackupFormat.integer(UInt32.self, from: whole.subdata(in: 10..<14)))
        for position in [headerLength + 5, headerLength + 70, headerLength + 200, whole.count - 20, whole.count - 1] {
            var changed = whole
            changed[position] ^= 0x01
            let file = Self.temporaryFile("changed-\(position)")
            try changed.write(to: file)
            #expect(throws: BackupError.damaged, "byte \(position) changed") { try Self.readAll(file) }
        }
    }

    @Test func piecesCannotBeMovedDroppedOrAppended() throws {
        let url = Self.temporaryFile()
        try Self.write(Self.bytes(64 * 5), to: url)
        let whole = try Data(contentsOf: url)
        let headerLength = 14 + Int(BackupFormat.integer(UInt32.self, from: whole.subdata(in: 10..<14)))
        let piece = 4 + 64 + 16
        let header = whole.prefix(headerLength)
        func pieceData(_ index: Int) -> Data {
            whole.subdata(in: headerLength + index * piece..<headerLength + (index + 1) * piece)
        }
        let rest = whole.suffix(from: headerLength + 5 * piece)

        // Two pieces swapped.
        var swapped = Data(header)
        for index in [0, 2, 1, 3, 4] { swapped.append(pieceData(index)) }
        swapped.append(rest)
        let swappedFile = Self.temporaryFile("swapped")
        try swapped.write(to: swappedFile)
        #expect(throws: BackupError.damaged) { try Self.readAll(swappedFile) }

        // One piece left out.
        var dropped = Data(header)
        for index in [0, 1, 3, 4] { dropped.append(pieceData(index)) }
        dropped.append(rest)
        let droppedFile = Self.temporaryFile("dropped")
        try dropped.write(to: droppedFile)
        #expect(throws: BackupError.damaged) { try Self.readAll(droppedFile) }

        // Something added after the end.
        let longerFile = Self.temporaryFile("longer")
        try (whole + Data([1, 2, 3])).write(to: longerFile)
        #expect(throws: BackupError.damaged) { try Self.readAll(longerFile) }
    }

    @Test func aChangedHeaderDoesNotOpen() throws {
        let url = Self.temporaryFile()
        try Self.write(Self.bytes(500), to: url)
        var whole = try Data(contentsOf: url)
        // The app version in the header says "3.x" or the like; change one
        // character of the JSON without breaking it.
        let marker = try #require(whole.range(of: Data("\"appVersion\":\"".utf8)))
        whole[marker.upperBound] = UInt8(ascii: "9")
        let file = Self.temporaryFile("header")
        try whole.write(to: file)
        #expect(throws: BackupError.damaged) { try Self.readAll(file) }
    }

    @Test func aFileFromALaterVersionSaysWhichVersion() throws {
        let url = Self.temporaryFile()
        try EncryptedStreamWriter(url: url, passphrase: "Seehafen-Lindau-9", rounds: 1_000, appVersion: "7.2").finish()
        var whole = try Data(contentsOf: url)
        // The format version is the two bytes after the eight of the magic.
        whole[9] = UInt8(BackupFormat.version + 1)
        let file = Self.temporaryFile("newer")
        try whole.write(to: file)
        #expect(throws: BackupError.newerVersion("7.2")) { try Self.readAll(file) }
        #expect(throws: BackupError.newerVersion("7.2")) { try EncryptedStreamReader.header(of: file) }
        let message = BackupError.newerVersion("7.2").errorDescription ?? ""
        #expect(message.contains("7.2"))
    }

    @Test func otherFilesAreNotBackups() throws {
        let photo = Self.temporaryFile("photo")
        try Self.bytes(5_000).write(to: photo)
        #expect(throws: BackupError.notABackup) { try Self.readAll(photo) }
        let empty = Self.temporaryFile("empty")
        try Data().write(to: empty)
        #expect(throws: BackupError.notABackup) { try Self.readAll(empty) }
        #expect(throws: BackupError.cannotRead) { try Self.readAll(Self.temporaryFile("missing")) }
    }

    @Test func everyFailureHasItsOwnMessage() {
        let errors: [BackupError] = [
            .wrongPassphrase, .truncated, .damaged, .notABackup, .newerVersion("9.0"), .passphraseTooShort,
            .notEnoughSpace, .cannotRead, .cannotWrite, .restoreFailedDataPutBack, .restoreFailedSafetyCopyKept, .busy
        ]
        let messages = errors.compactMap(\.errorDescription)
        #expect(messages.count == errors.count)
        #expect(Set(messages).count == errors.count)
        #expect(messages.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") && !$0.contains("\u{2013}") })
    }

    // MARK: - Entries

    @Test func entriesComeBackInOrderWithTheirContents() async throws {
        let url = Self.temporaryFile()
        let large = Self.bytes(BackupFormat.pieceSize + 4_321, seed: 3)
        let source = Self.temporaryFile("source")
        try large.write(to: source)

        let writer = BackupFileWriter()
        try await writer.open(url: url, passphrase: "Seehafen-Lindau-9", rounds: 1_000)
        // Encoded once: a second manifest has another creation time, and
        // a time can take a digit more or less to write.
        let firstEntry = try JSONEncoder().encode(BackupManifest())
        try await writer.add("manifest.json", data: firstEntry)
        try await writer.add("leer", data: Data())
        try await writer.add("audio/aufnahme.m4a", fileAt: source)
        try await writer.add("klein", data: Data("Bregenz".utf8))
        try await writer.finish()

        let reader = BackupFileReader()
        try await reader.open(url: url, passphrase: "Seehafen-Lindau-9")
        #expect(try await reader.next() == BackupFileReader.Entry(name: "manifest.json", size: Int64(firstEntry.count)))
        // Not read: the next call passes over it.
        #expect(try await reader.next() == BackupFileReader.Entry(name: "leer", size: 0))
        #expect(try await reader.data().isEmpty)
        #expect(try await reader.next() == BackupFileReader.Entry(name: "audio/aufnahme.m4a", size: Int64(large.count)))
        let extracted = Self.temporaryFile("extracted")
        try await reader.extract(to: extracted)
        #expect(try Data(contentsOf: extracted) == large)
        #expect(try await reader.next() == BackupFileReader.Entry(name: "klein", size: 7))
        #expect(try await reader.data() == Data("Bregenz".utf8))
        #expect(try await reader.next() == nil)
        #expect(try await reader.next() == nil)

        let manifest = try await BackupFileReader.verify(url: url, passphrase: "Seehafen-Lindau-9")
        #expect(manifest.formatVersion == BackupFormat.version)
    }

    @Test func aBackupThatLostItsEndIsNotVerified() async throws {
        let url = Self.temporaryFile()
        let writer = BackupFileWriter()
        try await writer.open(url: url, passphrase: "Seehafen-Lindau-9", rounds: 1_000)
        try await writer.add("manifest.json", data: try JSONEncoder().encode(BackupManifest()))
        try await writer.add("eins", data: Self.bytes(3 * BackupFormat.pieceSize))
        try await writer.finish()
        let whole = try Data(contentsOf: url)
        let cut = Self.temporaryFile("cut")
        try whole.prefix(whole.count / 2).write(to: cut)
        await #expect(throws: BackupError.truncated) {
            try await BackupFileReader.verify(url: cut, passphrase: "Seehafen-Lindau-9")
        }
        await #expect(throws: BackupError.wrongPassphrase) {
            try await BackupFileReader.verify(url: url, passphrase: "Seehafen-Lindau-0")
        }
    }

    @Test func entryNamesAreNeverPaths() {
        let id = UUID()
        #expect(BackupEntry.id(in: BackupEntry.picture(id), prefix: BackupEntry.picturePrefix, suffix: ".jpg") == id)
        #expect(BackupEntry.id(in: "pictures/../../Library/x.jpg", prefix: BackupEntry.picturePrefix, suffix: ".jpg") == nil)
        #expect(BackupEntry.id(in: "documents/\(id.uuidString).txt", prefix: BackupEntry.picturePrefix, suffix: ".jpg") == nil)
        #expect(BackupEntry.audioFileName(in: "audio/aufnahme-1.m4a") == "aufnahme-1.m4a")
        #expect(BackupEntry.audioFileName(in: "audio/../recordings.json") == nil)
        #expect(BackupEntry.audioFileName(in: "audio/.hidden") == nil)
        #expect(BackupEntry.audioFileName(in: "audio/a/b.m4a") == nil)
        #expect(BackupEntry.audioFileName(in: "audio/") == nil)
        #expect(BackupEntry.audioFileName(in: "pictures/x.m4a") == nil)
    }

    @Test func aManifestFromALaterVersionStillReads() throws {
        let json = #"{"formatVersion":1,"appVersion":"4.1","createdAt":0,"conversations":3,"holograms":12}"#
        let manifest = try JSONDecoder().decode(BackupManifest.self, from: Data(json.utf8))
        #expect(manifest.conversations == 3)
        #expect(manifest.appVersion == "4.1")
        #expect(manifest.recordings == 0)
        #expect(!manifest.includesAudio)
    }
}
