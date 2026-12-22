//
//  SyncTransport.swift
//  AIGoodbye
//
//  Where sync keeps its files: a flat folder of small encrypted files, one
//  per item. The engine (SyncEngine) only ever lists, reads, writes and
//  deletes whole files by name, so the folder can be anything that does
//  those four things:
//
//  - ICloudDriveTransport: the app's own iCloud Drive container, read and
//    written through file coordination, watched with NSMetadataQuery.
//  - LocalFolderTransport: a plain folder. What the tests use as "the
//    cloud" between two stores standing in for two devices.
//
//  A transport knows nothing of keys or contents; what it stores is sealed
//  before it gets here.
//

import Foundation

// MARK: - Protocol

/// One file in the sync folder.
nonisolated struct SyncRemoteFile: Sendable, Equatable {
    var name: String
    /// Different whenever the contents are: the engine reads a file again
    /// only when this has changed.
    var version: String
    /// False while the file is announced but its contents have not arrived
    /// on this device yet.
    var isAvailable: Bool
}

nonisolated enum SyncTransportError: Error, Equatable {
    /// The folder cannot be reached right now (offline, signed out).
    case unavailable
    case fileMissing
    case failed(String)
}

nonisolated protocol SyncTransport: Sendable {
    func list() async throws -> [SyncRemoteFile]
    func read(_ name: String) async throws -> Data
    /// Replaces the file as a whole: a reader sees the old contents or the
    /// new, never half of either. Returns the new version.
    @discardableResult
    func write(_ data: Data, to name: String) async throws -> String
    /// Deleting a file that is not there is not an error.
    func delete(_ name: String) async throws
}

nonisolated enum SyncFileVersion {
    /// Modification time to the nanosecond, and size: two writes of equal
    /// length in the same millisecond must still be told apart.
    static func of(_ url: URL) -> String? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        return "\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)-\(info.st_size)"
    }
}

// MARK: - A plain folder

/// A folder on disk as the sync folder. Used by the tests, and by debug
/// builds to try sync between two simulators (SyncCoordinator).
actor LocalFolderTransport: SyncTransport {
    let folder: URL

    init(folder: URL) {
        self.folder = folder
    }

    private func prepare() throws {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw SyncTransportError.unavailable
        }
    }

    func list() async throws -> [SyncRemoteFile] {
        try prepare()
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch {
            throw SyncTransportError.unavailable
        }
        return names.compactMap { name in
            // Hidden files are writes in progress.
            guard !name.hasPrefix("."),
                  let version = SyncFileVersion.of(folder.appendingPathComponent(name)) else { return nil }
            return SyncRemoteFile(name: name, version: version, isAvailable: true)
        }
    }

    func read(_ name: String) async throws -> Data {
        let url = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { throw SyncTransportError.fileMissing }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw SyncTransportError.failed(error.localizedDescription)
        }
    }

    @discardableResult
    func write(_ data: Data, to name: String) async throws -> String {
        try prepare()
        let url = folder.appendingPathComponent(name)
        let partial = folder.appendingPathComponent("." + name + "." + UUID().uuidString)
        do {
            try data.write(to: partial)
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: partial)
            } else {
                try FileManager.default.moveItem(at: partial, to: url)
            }
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw SyncTransportError.failed(error.localizedDescription)
        }
        guard let version = SyncFileVersion.of(url) else { throw SyncTransportError.failed("no version") }
        return version
    }

    func delete(_ name: String) async throws {
        let url = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw SyncTransportError.failed(error.localizedDescription)
        }
    }
}

// MARK: - iCloud Drive

/// Whether the app's iCloud folder can be used, and if not, why.
nonisolated enum CloudAvailability: Equatable, Sendable {
    case available
    /// Nobody is signed in to iCloud on this device (always the case in
    /// the Simulator unless an account was added to it).
    case notSignedIn
    /// Signed in, but the app's container is not there: iCloud Drive is
    /// switched off, or for this app, or the build lacks the entitlement.
    case containerUnavailable
}

/// The app's iCloud Drive container. The files live outside its Documents
/// folder, so they never show up in the Files app: they are sealed items
/// with opaque names, of no use to anyone browsing.
actor ICloudDriveTransport: SyncTransport {
    static let containerIdentifier = "iCloud.com.aigoodbye.AIGoodbye"
    private static let folderName = "Sync"
    private var folder: URL?
    private let watcher: ICloudFolderWatcher

    /// - Parameter watcher: the running query over the container. Its
    ///   first results are what says which files exist in iCloud at all,
    ///   downloaded or not.
    init(watcher: ICloudFolderWatcher) {
        self.watcher = watcher
    }

    static func availability() async -> CloudAvailability {
        guard FileManager.default.ubiquityIdentityToken != nil else { return .notSignedIn }
        // Not on the main thread: finding the container can take a while
        // the first time.
        let container = await Task.detached(priority: .utility) {
            FileManager.default.url(forUbiquityContainerIdentifier: containerIdentifier)
        }.value
        return container == nil ? .containerUnavailable : .available
    }

    private func resolvedFolder() throws -> URL {
        // Signing out of iCloud while the app runs takes the folder away.
        guard FileManager.default.ubiquityIdentityToken != nil else {
            folder = nil
            throw SyncTransportError.unavailable
        }
        if let folder { return folder }
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: Self.containerIdentifier) else {
            throw SyncTransportError.unavailable
        }
        let url = container.appendingPathComponent(Self.folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            var coordinationError: NSError?
            var failure: Error?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [], error: &coordinationError) { actual in
                do {
                    try FileManager.default.createDirectory(at: actual, withIntermediateDirectories: true)
                } catch {
                    failure = error
                }
            }
            if let error = coordinationError ?? failure {
                throw SyncTransportError.failed(error.localizedDescription)
            }
        }
        folder = url
        return url
    }

    func list() async throws -> [SyncRemoteFile] {
        let folder = try resolvedFolder()
        // Until the query has looked once, an empty folder may only mean
        // that iCloud has not told this device yet what is in it. Taking
        // that for "nothing there" would make a second device start a
        // folder (and a key) of its own.
        guard let announced = await watcher.announcedItems() else { throw SyncTransportError.unavailable }
        let folderPath = folder.resolvingSymlinksInPath().path
        var files: [SyncRemoteFile] = []
        var listed = Set<String>()
        for item in announced where item.url.deletingLastPathComponent().resolvingSymlinksInPath().path == folderPath {
            let name = item.url.lastPathComponent
            guard !name.hasPrefix("."), listed.insert(name).inserted else { continue }
            if item.isDownloaded, let version = SyncFileVersion.of(item.url) {
                files.append(SyncRemoteFile(name: name, version: version, isAvailable: true))
            } else {
                try? FileManager.default.startDownloadingUbiquitousItem(at: item.url)
                files.append(SyncRemoteFile(name: name, version: "", isAvailable: false))
            }
        }

        // And what is on disk that the query has not caught up with: a
        // file this device wrote a moment ago.
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.ubiquitousItemDownloadingStatusKey, .isRegularFileKey],
                options: [])
        } catch {
            throw SyncTransportError.failed(error.localizedDescription)
        }
        for url in urls {
            let name = url.lastPathComponent
            // A file iCloud knows of and has not downloaded shows up either
            // as a placeholder ".name.icloud" or under its own name without
            // contents, depending on the system version. Either way: ask
            // for it, and tell the engine it is on its way.
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                guard listed.insert(real).inserted else { continue }
                try? FileManager.default.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(real))
                files.append(SyncRemoteFile(name: real, version: "", isAvailable: false))
                continue
            }
            guard !name.hasPrefix("."), listed.insert(name).inserted else { continue }
            let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .isRegularFileKey])
            guard values?.isRegularFile != false else { continue }
            if values?.ubiquitousItemDownloadingStatus == .notDownloaded {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                files.append(SyncRemoteFile(name: name, version: "", isAvailable: false))
                continue
            }
            guard let version = SyncFileVersion.of(url) else { continue }
            files.append(SyncRemoteFile(name: name, version: version, isAvailable: true))
        }
        return files
    }

    func read(_ name: String) async throws -> Data {
        let url = try resolvedFolder().appendingPathComponent(name)
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { actual in
            result = Result { try Data(contentsOf: actual) }
        }
        if let coordinationError { throw SyncTransportError.failed(coordinationError.localizedDescription) }
        // Two devices that wrote this file at the same moment leave iCloud
        // with two versions of it: one becomes the file, the other is put
        // aside as a conflict. The engine sees from the file itself that
        // this happened (it does not say it replaced what this device
        // wrote) and joins it with what this device still holds. So the
        // version put aside is not needed, and would stay in iCloud for
        // good if it were not marked as dealt with.
        if let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty {
            for version in conflicts { version.isResolved = true }
            try? NSFileVersion.removeOtherVersionsOfItem(at: url)
        }
        switch result {
        case .success(let data):
            return data
        case .failure(let error as CocoaError) where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile:
            throw SyncTransportError.fileMissing
        case .failure(let error):
            throw SyncTransportError.failed(error.localizedDescription)
        case nil:
            throw SyncTransportError.failed("not coordinated")
        }
    }

    @discardableResult
    func write(_ data: Data, to name: String) async throws -> String {
        let url = try resolvedFolder().appendingPathComponent(name)
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { actual in
            do {
                try data.write(to: actual, options: .atomic)
            } catch {
                failure = error
            }
        }
        if let error = coordinationError ?? failure {
            throw SyncTransportError.failed(error.localizedDescription)
        }
        guard let version = SyncFileVersion.of(url) else { throw SyncTransportError.failed("no version") }
        return version
    }

    func delete(_ name: String) async throws {
        let url = try resolvedFolder().appendingPathComponent(name)
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { actual in
            do {
                try FileManager.default.removeItem(at: actual)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                // Already gone is what was asked for.
            } catch {
                failure = error
            }
        }
        if let error = coordinationError ?? failure {
            throw SyncTransportError.failed(error.localizedDescription)
        }
    }
}

// MARK: - Watching the iCloud folder

/// Tells when something in the app's iCloud container changed (another
/// device wrote a file, a download finished), and asks iCloud for the
/// contents of files it has only announced.
@MainActor
final class ICloudFolderWatcher {
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var hasGathered = false

    /// Called on the main thread after every change.
    var onChange: (() -> Void)?

    /// A file iCloud knows of in the container.
    nonisolated struct Item: Sendable {
        let url: URL
        /// Its contents are on this device.
        let isDownloaded: Bool
    }

    /// Every file iCloud knows of in the container; nil until the query
    /// has finished looking for the first time (or is not running).
    func announcedItems() -> [Item]? {
        guard let query, hasGathered else { return nil }
        query.disableUpdates()
        defer { query.enableUpdates() }
        var items: [Item] = []
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            items.append(Item(url: url, isDownloaded: status != NSMetadataUbiquitousItemDownloadingStatusNotDownloaded))
        }
        return items
    }

    func start() {
        guard query == nil else { return }
        let query = NSMetadataQuery()
        // The part of the container outside Documents, where the sync
        // folder is.
        query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            let finishedGathering = name == .NSMetadataQueryDidFinishGathering
            observers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if finishedGathering { self?.hasGathered = true }
                    self?.resultsChanged()
                }
            })
        }
        self.query = query
        query.start()
    }

    func stop() {
        query?.stop()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        query = nil
        hasGathered = false
    }

    private func resultsChanged() {
        guard let query else { return }
        query.disableUpdates()
        for case let item as NSMetadataItem in query.results {
            guard let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String,
                  status == NSMetadataUbiquitousItemDownloadingStatusNotDownloaded,
                  let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
        query.enableUpdates()
        onChange?()
    }
}
