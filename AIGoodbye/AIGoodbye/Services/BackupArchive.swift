//
//  BackupArchive.swift
//  AIGoodbye
//
//  What is inside the encrypted stream of a backup: a list of named
//  entries, one after the other, closed by a count of them.
//
//      entry:  1, length of the name (2 bytes), the name (UTF-8),
//              length of the contents (8 bytes), the contents
//      end:    255, number of entries (4 bytes)
//
//  The first entry is the manifest: what the backup holds, so it can be
//  shown before anything is restored. Records come next (settings,
//  projects, personas, memory, library, recordings, one entry per
//  conversation), files last (documents, pictures, audio), so that a file
//  is only ever written for a record that is already there.
//
//  Both actors do their work off the main thread: deriving the key takes a
//  moment, and a backup with audio is gigabytes of reading and sealing.
//

import Foundation

// MARK: - Manifest

/// What a backup holds, readable as soon as the passphrase is known.
nonisolated struct BackupManifest: Codable, Equatable, Sendable {
    var formatVersion: Int = BackupFormat.version
    var appVersion: String = BackupFormat.appVersion
    var createdAt: Date = Date()
    /// "iPhone", "iPad" or "Mac": the kind of device, never its name.
    var device: String = ""
    var conversations = 0
    var messages = 0
    var projects = 0
    var memoryFacts = 0
    var personas = 0
    var libraryDocuments = 0
    var recordings = 0
    var wordListEntries = 0
    var pictures = 0
    var documents = 0
    var includesAudio = false
    var audioFiles = 0
    var audioBytes: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case formatVersion, appVersion, createdAt, device, conversations, messages, projects, memoryFacts
        case personas, libraryDocuments, recordings, wordListEntries, pictures, documents
        case includesAudio, audioFiles, audioBytes
    }

    init() {}

    /// A count this version does not find reads as zero: a later version
    /// may add kinds of data without making its backups unreadable here.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decodeIfPresent(Int.self, forKey: .formatVersion) ?? 1
        appVersion = try container.decodeIfPresent(String.self, forKey: .appVersion) ?? "?"
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        device = try container.decodeIfPresent(String.self, forKey: .device) ?? ""
        conversations = try container.decodeIfPresent(Int.self, forKey: .conversations) ?? 0
        messages = try container.decodeIfPresent(Int.self, forKey: .messages) ?? 0
        projects = try container.decodeIfPresent(Int.self, forKey: .projects) ?? 0
        memoryFacts = try container.decodeIfPresent(Int.self, forKey: .memoryFacts) ?? 0
        personas = try container.decodeIfPresent(Int.self, forKey: .personas) ?? 0
        libraryDocuments = try container.decodeIfPresent(Int.self, forKey: .libraryDocuments) ?? 0
        recordings = try container.decodeIfPresent(Int.self, forKey: .recordings) ?? 0
        wordListEntries = try container.decodeIfPresent(Int.self, forKey: .wordListEntries) ?? 0
        pictures = try container.decodeIfPresent(Int.self, forKey: .pictures) ?? 0
        documents = try container.decodeIfPresent(Int.self, forKey: .documents) ?? 0
        includesAudio = try container.decodeIfPresent(Bool.self, forKey: .includesAudio) ?? false
        audioFiles = try container.decodeIfPresent(Int.self, forKey: .audioFiles) ?? 0
        audioBytes = try container.decodeIfPresent(Int64.self, forKey: .audioBytes) ?? 0
    }
}

// MARK: - Entry names

nonisolated enum BackupEntry {
    static let manifest = "manifest.json"
    static let settings = "settings.json"
    static let projects = "projects.json"
    static let personas = "personas.json"
    static let memory = "memory.json"
    static let library = "library.json"
    static let recordings = "recordings.json"
    static let conversationPrefix = "conversations/"
    static let documentPrefix = "documents/"
    static let picturePrefix = "pictures/"
    static let audioPrefix = "audio/"

    static func conversation(_ id: UUID) -> String { conversationPrefix + id.uuidString + ".json" }
    static func documentText(_ id: UUID) -> String { documentPrefix + id.uuidString + ".txt" }
    static func documentName(_ id: UUID) -> String { documentPrefix + id.uuidString + ".name" }
    static func picture(_ id: UUID) -> String { picturePrefix + id.uuidString + ".jpg" }
    static func audio(_ fileName: String) -> String { audioPrefix + fileName }

    /// The id in "pictures/<id>.jpg" and the like; nil for any other name.
    /// The id is all that is ever taken from a name: a name is never used
    /// as a path, so an entry called "../../x" can write nowhere.
    static func id(in name: String, prefix: String, suffix: String) -> UUID? {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count)))
    }

    /// The file name in "audio/<name>", only when it is a plain file name.
    static func audioFileName(in name: String) -> String? {
        guard name.hasPrefix(audioPrefix) else { return nil }
        let file = String(name.dropFirst(audioPrefix.count))
        guard !file.isEmpty, !file.hasPrefix("."), !file.contains("/"), !file.contains("\\"),
              (file as NSString).lastPathComponent == file else { return nil }
        return file
    }

    fileprivate static let entryMarker: UInt8 = 1
    fileprivate static let endMarker: UInt8 = 255
    /// Records are read into memory; no record is anywhere near this, and a
    /// length beyond it is a damaged file, not something to allocate.
    static let largestRecord: Int64 = 512 << 20
}

// MARK: - Writing

/// Writes a backup file entry by entry.
actor BackupFileWriter {
    private var stream: EncryptedStreamWriter?
    private var count: UInt32 = 0

    /// Derives the key and writes the header.
    func open(url: URL, passphrase: String, rounds: Int = BackupKDF.defaultRounds) throws {
        stream = try EncryptedStreamWriter(url: url, passphrase: passphrase, rounds: rounds)
        count = 0
    }

    /// Plain bytes written so far, for a progress display.
    var bytesWritten: Int64 { stream?.bytesWritten ?? 0 }

    func add(_ name: String, data: Data) throws {
        guard let stream else { throw BackupError.cannotWrite }
        try stream.write(Self.entryHeader(name: name, size: Int64(data.count)))
        try stream.write(data)
        count += 1
    }

    /// Adds a file without loading it: read and sealed a megabyte at a time.
    @discardableResult
    func add(_ name: String, fileAt url: URL) throws -> Int64 {
        guard let stream else { throw BackupError.cannotWrite }
        let handle: FileHandle
        let size: Int64
        do {
            size = Int64((try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0)
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw BackupError.cannotRead
        }
        defer { try? handle.close() }
        try stream.write(Self.entryHeader(name: name, size: size))
        var left = size
        while left > 0 {
            let chunk: Data
            do {
                chunk = try handle.read(upToCount: Int(min(left, Int64(BackupFormat.pieceSize)))) ?? Data()
            } catch {
                throw BackupError.cannotRead
            }
            // The entry promised `size` bytes. A file that became shorter
            // while it was read (a recording being deleted) cannot keep
            // that promise, and a backup that lies about lengths is worse
            // than none.
            guard !chunk.isEmpty else { throw BackupError.cannotRead }
            try stream.write(chunk)
            left -= Int64(chunk.count)
        }
        count += 1
        return size
    }

    /// Writes the closing count and the last piece.
    func finish() throws {
        guard let stream else { throw BackupError.cannotWrite }
        var end = Data([BackupEntry.endMarker])
        end.append(BackupFormat.bigEndian(count))
        try stream.write(end)
        try stream.finish()
        self.stream = nil
    }

    /// Stop and delete the half-written file.
    func abandon() {
        stream?.abandon()
        stream = nil
    }

    private static func entryHeader(name: String, size: Int64) -> Data {
        let nameBytes = Data(name.utf8)
        var header = Data([BackupEntry.entryMarker])
        header.append(BackupFormat.bigEndian(UInt16(nameBytes.count)))
        header.append(nameBytes)
        header.append(BackupFormat.bigEndian(UInt64(size)))
        return header
    }
}

// MARK: - Reading

/// Reads a backup file entry by entry.
actor BackupFileReader {
    nonisolated struct Entry: Sendable, Equatable {
        let name: String
        let size: Int64
    }

    private var stream: EncryptedStreamReader?
    /// Bytes of the current entry not yet read.
    private var remaining: Int64 = 0
    private var seen: UInt32 = 0
    private var ended = false

    /// Opens the file and proves the passphrase.
    @discardableResult
    func open(url: URL, passphrase: String) throws -> BackupHeader {
        let stream = try EncryptedStreamReader(url: url, passphrase: passphrase)
        self.stream = stream
        remaining = 0
        seen = 0
        ended = false
        return stream.header
    }

    func close() {
        stream = nil
    }

    /// The next entry, or nil after the last one. Whatever was left unread
    /// of the entry before is passed over (and checked on the way).
    func next() throws -> Entry? {
        guard let stream else { throw BackupError.cannotRead }
        guard !ended else { return nil }
        try skip()
        let marker = try stream.readExactly(1)
        switch marker[marker.startIndex] {
        case BackupEntry.entryMarker:
            let nameLength = Int(BackupFormat.integer(UInt16.self, from: try stream.readExactly(2)))
            guard let name = String(data: try stream.readExactly(nameLength), encoding: .utf8) else {
                throw BackupError.damaged
            }
            let size = Int64(bitPattern: BackupFormat.integer(UInt64.self, from: try stream.readExactly(8)))
            guard size >= 0 else { throw BackupError.damaged }
            remaining = size
            seen += 1
            return Entry(name: name, size: size)
        case BackupEntry.endMarker:
            let count = BackupFormat.integer(UInt32.self, from: try stream.readExactly(4))
            // The count closes the list: fewer entries than were written
            // means some were lost on the way.
            guard count == seen else { throw BackupError.damaged }
            guard try stream.read(upTo: 1).isEmpty, stream.isAtEnd else { throw BackupError.damaged }
            ended = true
            return nil
        default:
            throw BackupError.damaged
        }
    }

    /// The contents of the current entry, in memory: for records.
    func data() throws -> Data {
        guard let stream else { throw BackupError.cannotRead }
        guard remaining <= BackupEntry.largestRecord else { throw BackupError.damaged }
        let data = try stream.readExactly(Int(remaining))
        remaining = 0
        return data
    }

    /// The contents of the current entry, written to a file a megabyte at a
    /// time. The file appears under its name only once it is complete.
    func extract(to url: URL) throws {
        guard let stream else { throw BackupError.cannotRead }
        let fm = FileManager.default
        let partial = url.deletingLastPathComponent()
            .appendingPathComponent("." + url.lastPathComponent + ".restoring")
        try? fm.removeItem(at: partial)
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            throw BackupError.cannotWrite
        }
        guard fm.createFile(atPath: partial.path, contents: nil) else { throw BackupError.cannotWrite }
        do {
            let handle = try FileHandle(forWritingTo: partial)
            defer { try? handle.close() }
            while remaining > 0 {
                let chunk = try stream.readExactly(Int(min(remaining, Int64(BackupFormat.pieceSize))))
                remaining -= Int64(chunk.count)
                do {
                    try handle.write(contentsOf: chunk)
                } catch {
                    throw BackupError.notEnoughSpace
                }
            }
        } catch {
            try? fm.removeItem(at: partial)
            throw (error as? BackupError) ?? BackupError.cannotWrite
        }
        do {
            try? fm.removeItem(at: url)
            try fm.moveItem(at: partial, to: url)
        } catch {
            try? fm.removeItem(at: partial)
            throw BackupError.cannotWrite
        }
    }

    /// Pass over what is left of the current entry. Every byte is still
    /// opened and checked.
    func skip() throws {
        guard let stream else { throw BackupError.cannotRead }
        while remaining > 0 {
            let chunk = try stream.readExactly(Int(min(remaining, Int64(BackupFormat.pieceSize))))
            remaining -= Int64(chunk.count)
        }
    }

    /// Read the whole file from start to end and return its manifest: the
    /// check a restore runs before it changes anything.
    static func verify(url: URL, passphrase: String) async throws -> BackupManifest {
        let reader = BackupFileReader()
        return try await reader.verifyWholeFile(url: url, passphrase: passphrase)
    }

    private func verifyWholeFile(url: URL, passphrase: String) throws -> BackupManifest {
        try open(url: url, passphrase: passphrase)
        defer { close() }
        guard let first = try next(), first.name == BackupEntry.manifest else { throw BackupError.damaged }
        let raw = try data()
        guard let manifest = try? JSONDecoder().decode(BackupManifest.self, from: raw) else {
            throw BackupError.damaged
        }
        guard manifest.formatVersion <= BackupFormat.version else {
            throw BackupError.newerVersion(manifest.appVersion)
        }
        while try next() != nil {}
        return manifest
    }
}
