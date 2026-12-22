//
//  StoreUpgradeGuard.swift
//  AIGoodbye
//
//  A safety net under the one launch that migrates the conversation store
//  to version 2 of its schema.
//
//  The migration is lightweight and tested against a store written by the
//  real 3.6.17, but the store is every chat a user has. So, once, before the
//  new schema touches it: copy the store files aside, count the rows in the
//  copy, let SwiftData migrate, count again. Equal counts: the copy is
//  deleted on the spot and a marker file remembers that it was checked.
//  Anything else: the copy stays, the user is told, and a later version (or
//  support) has the untouched data to recover from.
//
//  The copy is never kept after a successful check: an app whose promise is
//  that deleted chats are gone must not leave a second copy of them lying
//  around.
//

import Foundation
import SQLite3
import os

nonisolated enum StoreUpgradeGuard {
    private static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "StoreUpgrade")

    /// How many rows of each kind the store holds.
    struct RowCounts: Equatable, Sendable {
        var conversations: Int
        var messages: Int
        var folders: Int
    }

    enum Preparation: Equatable, Sendable {
        /// Already checked, or already at version 2: nothing to do.
        case notNeeded
        /// No store yet (a new install).
        case newStore
        /// The store was copied aside; the counts are nil when the copy
        /// could not be read.
        case backedUp(RowCounts?)
        /// The copy could not be made (no space, most likely). The
        /// migration still runs: it changes the store in one transaction or
        /// not at all, and refusing to open would lock the user out.
        case backupFailed
    }

    /// Written next to the store once its migration has been checked.
    static func markerURL(for store: URL) -> URL {
        store.deletingLastPathComponent()
            .appendingPathComponent(store.lastPathComponent + ".schema2-checked")
    }

    /// Where the copy lives while the migration runs.
    static func backupDirectory(for store: URL) -> URL {
        store.deletingLastPathComponent()
            .appendingPathComponent(store.lastPathComponent + ".before-schema2", isDirectory: true)
    }

    static func backupStoreURL(for store: URL) -> URL {
        backupDirectory(for: store).appendingPathComponent(store.lastPathComponent)
    }

    /// SQLite keeps recent writes in two files beside the store.
    private static let companions = ["", "-wal", "-shm"]

    /// Call before the store is opened with the version 2 schema.
    static func prepare(store: URL) -> Preparation {
        let fm = FileManager.default
        if fm.fileExists(atPath: markerURL(for: store).path) { return .notNeeded }
        guard fm.fileExists(atPath: store.path) else { return .newStore }

        let backup = backupStoreURL(for: store)
        // An earlier launch may have left its copy behind (the migration
        // failed, or the counts differed). That copy is the untouched
        // original: it is never overwritten with a later state.
        if !fm.fileExists(atPath: backup.path) {
            do {
                let directory = backupDirectory(for: store)
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                ConversationManager.excludeFromBackup(directory)
                for suffix in companions {
                    let source = URL(fileURLWithPath: store.path + suffix)
                    guard fm.fileExists(atPath: source.path) else { continue }
                    try fm.copyItem(at: source, to: URL(fileURLWithPath: backup.path + suffix))
                }
            } catch {
                log.error("Could not copy the store aside before migrating: \(String(describing: error), privacy: .public)")
                removeBackup(for: store)
                return .backupFailed
            }
        }

        // Already version 2 (the marker was lost, for instance when only
        // part of the folder was restored): no migration will happen.
        if tableExists("ZCONVERSATIONBRANCH", inStoreAt: backup) {
            removeBackup(for: store)
            markChecked(store: store)
            return .notNeeded
        }
        return .backedUp(rowCounts(inStoreAt: backup))
    }

    /// Call once the store has opened and its rows were counted. Returns
    /// false when rows are missing; the copy is then kept.
    static func finish(store: URL, expected: RowCounts?, actual: RowCounts) -> Bool {
        if let expected, expected != actual {
            log.fault("""
            Row counts changed across the migration. Before: \(expected.conversations) conversations, \
            \(expected.messages) messages, \(expected.folders) folders. After: \(actual.conversations), \
            \(actual.messages), \(actual.folders). The copy of the store is kept.
            """)
            return false
        }
        if let expected {
            log.notice("The store migrated with every row accounted for: \(expected.conversations) conversations, \(expected.messages) messages, \(expected.folders) folders.")
        } else {
            log.notice("The store migrated; its rows could not be counted beforehand, so there was nothing to compare.")
        }
        removeBackup(for: store)
        markChecked(store: store)
        return true
    }

    static func markChecked(store: URL) {
        do {
            try Data().write(to: markerURL(for: store))
        } catch {
            // Harmless: the check simply runs again at the next launch and
            // finds a version 2 store.
            log.error("Could not write the migration marker: \(String(describing: error), privacy: .public)")
        }
    }

    static func hasBackup(for store: URL) -> Bool {
        FileManager.default.fileExists(atPath: backupStoreURL(for: store).path)
    }

    static func removeBackup(for store: URL) {
        let directory = backupDirectory(for: store)
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            log.error("Could not remove the copy of the store: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Reading a store file directly

    /// Row counts straight from the SQLite file, without a model container.
    /// Nil when the file cannot be read as expected.
    static func rowCounts(inStoreAt url: URL) -> RowCounts? {
        guard let conversations = scalar("SELECT COUNT(*) FROM ZCONVERSATION", inStoreAt: url),
              let messages = scalar("SELECT COUNT(*) FROM ZMESSAGE", inStoreAt: url),
              let folders = scalar("SELECT COUNT(*) FROM ZFOLDER", inStoreAt: url) else { return nil }
        return RowCounts(conversations: conversations, messages: messages, folders: folders)
    }

    static func tableExists(_ name: String, inStoreAt url: URL) -> Bool {
        // `name` is one of this file's own constants, never user input.
        scalar("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = '\(name)'", inStoreAt: url) == 1
    }

    /// One number from one statement.
    ///
    /// Opened for reading and writing although nothing is written. The
    /// store is in SQLite's write-ahead mode, and a connection opened
    /// read-only cannot create the index file that mode needs when it is
    /// not already there (a store that was copied or restored as a single
    /// file): it then fails to read anything at all. Read-only is still
    /// tried second, for a file that cannot be opened for writing.
    private static func scalar(_ sql: String, inStoreAt url: URL) -> Int? {
        for flags in [SQLITE_OPEN_READWRITE, SQLITE_OPEN_READONLY] {
            var database: OpaquePointer?
            defer { sqlite3_close(database) }
            guard sqlite3_open_v2(url.path, &database, flags, nil) == SQLITE_OK else { continue }
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW else { continue }
            return Int(sqlite3_column_int64(statement, 0))
        }
        return nil
    }
}
