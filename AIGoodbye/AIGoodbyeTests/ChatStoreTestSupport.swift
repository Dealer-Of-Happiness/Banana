//
//  ChatStoreTestSupport.swift
//  AIGoodbyeTests
//
//  Shared by the conversation store tests: a manager that touches nothing
//  of the host app's (its own images folder, its own UserDefaults, a store
//  in memory or in a temporary folder), and the store written by the real
//  3.6.17.
//

import Foundation
import SQLite3
import SwiftData
import Testing
@testable import AIGoodbye

/// One manager and the places it keeps things, removed again afterwards.
@MainActor
final class ManagerHarness {
    let manager: ConversationManager
    let directory: URL
    let images: URL
    let defaults: UserDefaults
    private let suiteName: String

    init(directory: URL? = nil) {
        let root = directory ?? ManagerHarness.temporaryDirectory()
        self.directory = root
        images = root.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        suiteName = "aig.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        // The Keychain clean-up is the host app's business; one test turns
        // it back on for itself.
        defaults.set(true, forKey: "didRemoveFolderLockKeychainItems")
        manager = ConversationManager(imagesDirectory: images, defaults: defaults)
    }

    static func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("aig-store-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    var storeURL: URL { directory.appendingPathComponent("default.store") }

    /// A second manager on the same files, as the next launch would be.
    func relaunched() -> ManagerHarness {
        ManagerHarness(directory: directory)
    }

    func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }

    /// An image file as the chat would have written it.
    @discardableResult
    func writeImage(_ id: UUID = UUID()) -> UUID {
        #expect(manager.writeImageData(Data([0xFF, 0xD8, 0xFF, 0xD9]), for: id))
        return id
    }

    func imageExists(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: manager.imageURL(for: id).path)
    }
}

/// Runs `body` with a fresh manager on a store in memory.
@MainActor
func withManager(_ body: (ManagerHarness) async throws -> Void) async rethrows {
    let harness = ManagerHarness()
    defer { harness.cleanUp() }
    await harness.manager.initialize(inMemory: true)
    try await body(harness)
}

// MARK: - The 3.6.17 store

/// A store written by the 3.6.17 build itself (release/3.0 at 1b8f63a, its
/// own model classes, opened the way its ConversationManager opens it), and
/// a manifest of every value that was put into it. Both come from
/// StoreFixtureGenerator, a test run once in that tree.
enum ReleasedStore {
    private final class Marker {}

    struct Missing: Error, CustomStringConvertible {
        let description: String
    }

    static func resource(_ name: String, _ ext: String) throws -> URL {
        guard let url = Bundle(for: Marker.self).url(forResource: name, withExtension: ext) else {
            throw Missing(description: "\(name).\(ext) is not in the test bundle")
        }
        return url
    }

    /// A private copy of the 3.6.17 store, where a manager can open it.
    static func copy(to storeURL: URL) throws {
        try FileManager.default.createDirectory(
            at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try FileManager.default.copyItem(at: try resource("store-3.6.17", "sqlite"), to: storeURL)
    }

    struct Manifest {
        let folders: [[String: Any]]
        let conversations: [[String: Any]]
        let messages: [[String: Any]]
    }

    static func manifest() throws -> Manifest {
        let data = try Data(contentsOf: try resource("store-3.6.17-manifest", "json"))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return Manifest(
            folders: try #require(root["folders"] as? [[String: Any]]),
            conversations: try #require(root["conversations"] as? [[String: Any]]),
            messages: try #require(root["messages"] as? [[String: Any]])
        )
    }
}

// MARK: - Looking into a store file

/// Opened for reading and writing even to read: see StoreUpgradeGuard.scalar.
enum StoreFile {
    /// Run one statement against a store file no container has open.
    static func execute(_ sql: String, at url: URL) -> Bool {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return false }
        return sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK
    }

    /// How many rows a table holds; nil when it cannot be read.
    static func rowCount(of table: String, at url: URL) -> Int? {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return nil }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, "SELECT COUNT(*) FROM \(table)", -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return Int(sqlite3_column_int64(statement, 0))
    }

    /// The column names of a table.
    static func columns(of table: String, at url: URL) -> [String] {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return [] }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, "PRAGMA table_info(\(table))", -1, &statement, nil) == SQLITE_OK else {
            return []
        }
        var names: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 1) { names.append(String(cString: text)) }
        }
        return names
    }
}
