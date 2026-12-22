//
//  SharedInbox.swift
//  AIGoodbye
//
//  Handoff between the share extension / widgets and the main app.
//
//  A share extension gets very little memory - far too little to run a
//  language model - so it never does inference. It writes what the user
//  shared into the App Group container and opens the app, which picks it up
//  here. Nothing is uploaded; the handoff is a file on the same device.
//

import Foundation
import os

enum SharedInbox {

    /// This file is compiled into the app and both extensions, so the log
    /// is its own (nothing of the app's can be reached from here).
    /// Failures that used to vanish in a `try?` end up here; the ones the
    /// user would notice also end up in `lastFailure`.
    private static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "SharedInbox")

    /// Why the last hand-over did not work, for the share sheet to say.
    /// A share that fails used to close the sheet and open nothing: the
    /// user was left guessing whether the app had taken the file.
    enum Failure: Equatable {
        /// The file is larger than the app imports.
        case tooLarge
        /// The shared container could not be reached or written to (the
        /// device is full, or the app group is not set up in this build).
        case notSaved

        /// For the share sheet, which has its own string table.
        var message: String {
            switch self {
            case .tooLarge:
                return NSLocalizedString("This file is larger than 25 MB, which is the most AiGoodbye can take in. Nothing was shared.", comment: "Share sheet error")
            case .notSaved:
                return NSLocalizedString("AiGoodbye couldn't save what you shared. Check that the device has free space, then try again.", comment: "Share sheet error")
            }
        }
    }

    nonisolated(unsafe) private(set) static var lastFailure: Failure?

    static let appGroup = "group.com.aigoodbye.AIGoodbye"
    static let urlScheme = "aigoodbye"

    struct Item: Codable {
        enum Kind: String, Codable { case text, url, file }
        var kind: Kind
        var text: String?
        /// File name inside the shared container (for `.file`).
        var fileName: String?
        var displayName: String?
        var createdAt: Date = Date()
    }

    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    private static var inboxURL: URL? {
        guard let container = containerURL else {
            log.error("The shared container is not available")
            return nil
        }
        let dir = container.appendingPathComponent("Inbox", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            // Not returned as nil: the folder may exist all the same, and
            // the write that follows reports its own failure.
            log.error("Inbox folder not created: \(error.localizedDescription, privacy: .public)")
        }
        return dir
    }

    private static var pendingURL: URL? {
        inboxURL?.appendingPathComponent("pending.json")
    }

    // MARK: - Writing (extension side)

    /// Largest file the app will import; the same cap as its document
    /// picker, applied here so the copy is never made.
    nonisolated static let maxFileBytes: Int64 = 25 * 1024 * 1024

    /// Leaves `item` for the app. False when it could not be written: the
    /// caller must not open the app then, which would open on nothing.
    @discardableResult
    static func write(_ item: Item) -> Bool {
        lastFailure = nil
        guard let pendingURL else {
            lastFailure = .notSaved
            return false
        }
        do {
            try JSONEncoder().encode(item).write(to: pendingURL, options: .atomic)
        } catch {
            log.error("Shared item not written: \(error.localizedDescription, privacy: .public)")
            lastFailure = .notSaved
            return false
        }
        // The shared text itself lives in this file; protect it like the
        // copied files.
        protect(pendingURL)
        return true
    }

    /// Copy a shared file into the group container and return its name.
    static func copyIntoContainer(_ source: URL) -> String? {
        lastFailure = nil
        guard let inboxURL else {
            lastFailure = .notSaved
            return nil
        }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        // Harmless `try?`: a file that will not say its size is copied and
        // read like any other; the app's own import checks it again.
        if let size = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           Int64(size) > maxFileBytes {
            lastFailure = .tooLarge
            return nil
        }

        let name = UUID().uuidString + "-" + source.lastPathComponent
        let destination = inboxURL.appendingPathComponent(name)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
            protect(destination)
            return name
        } catch {
            log.error("Shared file not copied: \(error.localizedDescription, privacy: .public)")
            lastFailure = .notSaved
            return nil
        }
    }

    /// Write raw bytes (a shared image, say) into the group container.
    static func writeIntoContainer(_ data: Data, suggestedName: String) -> String? {
        lastFailure = nil
        guard Int64(data.count) <= maxFileBytes else {
            lastFailure = .tooLarge
            return nil
        }
        guard let inboxURL else {
            lastFailure = .notSaved
            return nil
        }
        let name = UUID().uuidString + "-" + suggestedName
        let destination = inboxURL.appendingPathComponent(name)
        do {
            try data.write(to: destination, options: .atomic)
            protect(destination)
            return name
        } catch {
            log.error("Shared data not written: \(error.localizedDescription, privacy: .public)")
            lastFailure = .notSaved
            return nil
        }
    }

    /// Encrypt handed-over content at rest while the device is locked.
    private static func protect(_ url: URL) {
        do {
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: url.path
            )
        } catch {
            // The hand-over still works; what is lost is the stronger
            // encryption while the device is locked, for the minute the
            // file waits. Worth knowing about, not worth failing a share.
            log.error("Could not protect \(url.lastPathComponent, privacy: .private): \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Reading (app side)

    /// Takes the pending item, if any, and clears it.
    static func takePending() -> Item? {
        // No file is the ordinary case: nothing was shared.
        guard let pendingURL, FileManager.default.fileExists(atPath: pendingURL.path) else { return nil }
        let item: Item?
        do {
            item = try JSONDecoder().decode(Item.self, from: Data(contentsOf: pendingURL))
        } catch {
            // Unreadable (written by a newer version, or cut short): it is
            // removed below all the same, or every launch would trip over it.
            log.error("Pending shared item unreadable: \(error.localizedDescription, privacy: .public)")
            item = nil
        }
        remove(pendingURL)
        return item
    }

    /// Deletes a file of the inbox, logging anything but "already gone".
    private static func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            let ns = error as NSError
            if ns.domain == NSCocoaErrorDomain, ns.code == NSFileNoSuchFileError { return }
            // A copy of the user's file is still lying in the shared
            // container; the daily sweep tries again.
            log.error("Could not remove \(url.lastPathComponent, privacy: .private) from the inbox: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func fileURL(named name: String) -> URL? {
        inboxURL?.appendingPathComponent(name)
    }

    static func cleanUp(fileName: String?) {
        guard let fileName, let url = fileURL(named: fileName) else { return }
        remove(url)
    }

    /// Remove leftovers from shares that were never opened, so copies of the
    /// user's files don't accumulate in the shared container.
    static func sweepStaleFiles(olderThan age: TimeInterval = 60 * 60 * 24) {
        guard let inboxURL else { return }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: inboxURL.path)
        } catch {
            log.error("Inbox not listed for the sweep: \(error.localizedDescription, privacy: .public)")
            return
        }
        let cutoff = Date().addingTimeInterval(-age)
        for name in names where name != "pending.json" {
            let url = inboxURL.appendingPathComponent(name)
            // Harmless `try?`: a file without a readable date counts as
            // old and is removed, which is what a leftover should be.
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified > cutoff { continue }
            remove(url)
        }
    }
}

/// The screen a Control Center control, the Action Button or an
/// open-the-app intent asked for, handed to the app through App Group
/// defaults. A control's action is an intent, and that intent may run in
/// the widget extension rather than the app, so a shared value is the one
/// channel both sides see. Lives here because this file is compiled into
/// the app and both extensions.
///
/// Route names are the deep-link hosts: "voice", "camera", "translate",
/// "describe", "recorder", "new".
enum WidgetLaunchBridge {
    private static let key = "launch_route"
    /// Written by the voice-only control in 3.5 and earlier. An update
    /// replaces app and extension together, so this can only be a tap made
    /// just before the update; it is honoured once and then gone.
    private static let legacyVoiceKey = "launch_into_voice"

    static func requestLaunch(route: String) {
        UserDefaults(suiteName: SharedInbox.appGroup)?.set(route, forKey: key)
    }

    /// Takes the requested route, if any, and clears it.
    static func consumeLaunchRoute() -> String? {
        guard let defaults = UserDefaults(suiteName: SharedInbox.appGroup) else { return nil }
        if let route = defaults.string(forKey: key) {
            defaults.removeObject(forKey: key)
            return route
        }
        if defaults.bool(forKey: legacyVoiceKey) {
            defaults.removeObject(forKey: legacyVoiceKey)
            return "voice"
        }
        return nil
    }
}
