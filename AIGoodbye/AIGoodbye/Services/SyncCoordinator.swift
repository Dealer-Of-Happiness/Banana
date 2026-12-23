//
//  SyncCoordinator.swift
//  AIGoodbye
//
//  iCloud sync as the app sees it: whether it can be used here, the switch,
//  when a pass runs, and what to tell the user.
//
//  Off unless the user switches it on. It can only be switched on when the
//  app's iCloud folder is really there; otherwise the switch stays off and
//  the screen says why (not signed in to iCloud, iCloud Drive off, the
//  Simulator).
//
//  A pass runs at launch, when the app comes to the front, a few seconds
//  after something was changed here, when iCloud reports a change in the
//  folder, and on "Sync now". SyncEngine does the work and decides what is
//  safe; this only calls it.
//
//  Also here: `UserDataServices`, the one call the app makes at launch.
//

import Foundation
import Combine
import UIKit
import CryptoKit
import os

@MainActor
final class SyncCoordinator: ObservableObject {
    static let shared = SyncCoordinator()

    nonisolated enum Status: Equatable, Sendable {
        case off
        /// Sync cannot be used on this device right now.
        case unavailable(CloudAvailability)
        case syncing
        case upToDate(Date)
        /// The key has not arrived from iCloud Keychain yet.
        case waitingForKey
        /// iCloud cannot be reached, or is still fetching the folder.
        case waitingForCloud
        /// Another device removed the cloud copy; sync was switched off here.
        case stoppedFromAnotherDevice
        /// A store on this device could not be read, so nothing was sent.
        case localDataUnreadable
        case failed
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var isEnabled: Bool
    /// What the last pass did.
    @Published private(set) var lastReport: SyncEngine.Report?

    nonisolated static let enabledKey = "icloud_sync_enabled"

    private let defaults: UserDefaults
    private let watcher = ICloudFolderWatcher()
    private var stores: UserDataStores?
    private var engine: SyncEngine?
    private var aroundConversationWrite: ((UUID, () -> Bool) -> Bool?)?
    /// Kept for as long as the app runs.
    private var launchWatches = Set<AnyCancellable>()
    /// Kept while sync is on: the stores' changes.
    private var watches = Set<AnyCancellable>()
    private var scheduled: Task<Void, Never>?
    private var isSyncing = false
    private var wantsAnotherPass = false

    /// Quiet time after a change before it is sent: a chat being written
    /// changes many times a minute.
    private static let quietInterval: Duration = .seconds(5)
    /// How soon to look again when something is still on its way.
    private static let retryInterval: Duration = .seconds(45)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    // MARK: - Launch

    /// Called once at launch, when the stores are open.
    ///
    /// - Parameter aroundConversationWrite: how a pass may rewrite a
    ///   conversation (`SyncEngine.aroundConversationWrite`): the app takes
    ///   care of the chat on screen there.
    func attach(stores: UserDataStores, aroundConversationWrite: ((UUID, () -> Bool) -> Bool?)? = nil) {
        self.stores = stores
        self.aroundConversationWrite = aroundConversationWrite
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.schedule(after: .seconds(1)) }
            .store(in: &launchWatches)
        if isEnabled {
            Task { await self.startIfPossible() }
        }
    }

    // MARK: - Availability

    /// Whether the app's iCloud folder can be used on this device now.
    func availability() async -> CloudAvailability {
        #if DEBUG
        if Self.debugFolder != nil { return .available }
        #endif
        return await ICloudDriveTransport.availability()
    }

    // MARK: - The switch

    /// Switch sync on. Returns false, with `status` saying why, when it
    /// cannot be used here; the switch then stays off.
    @discardableResult
    func turnOn() async -> Bool {
        let availability = await availability()
        guard availability == .available, stores != nil else {
            status = .unavailable(availability)
            return false
        }
        isEnabled = true
        defaults.set(true, forKey: Self.enabledKey)
        start()
        await syncNow(fullScan: true)
        return true
    }

    /// Switch sync off. What is on this device stays exactly as it is.
    ///
    /// - Parameter removeCloudCopy: also delete the sealed copy in iCloud.
    ///   The other devices then stop syncing as well and keep their data.
    /// - Returns: false when the cloud copy was to be removed and could
    ///   not be (no connection); sync then stays on, so the user can try
    ///   again instead of believing the copy is gone.
    @discardableResult
    func turnOff(removeCloudCopy: Bool) async -> Bool {
        if removeCloudCopy {
            guard let engine = engine ?? makeEngine() else { return false }
            do {
                try await engine.removeCloudCopy()
            } catch {
                SyncEngine.log.error("The cloud copy could not be removed: \(String(describing: error), privacy: .public)")
                status = .waitingForCloud
                return false
            }
        } else {
            (engine ?? makeEngine())?.forgetState()
        }
        stop()
        isEnabled = false
        defaults.set(false, forKey: Self.enabledKey)
        // The Privacy Center speaks for the last 30 days: sync was on
        // until this moment (`AppTruth.syncedRecently`).
        defaults.set(Date(), forKey: AppTruth.iCloudSyncEndedKey)
        status = .off
        return true
    }

    /// Run a pass now.
    func syncNow(fullScan: Bool = false) async {
        guard isEnabled, let engine else { return }
        guard !isSyncing else {
            wantsAnotherPass = true
            return
        }
        isSyncing = true
        status = .syncing
        beginBackgroundTime()
        let outcome = await engine.syncOnce(fullScan: fullScan)
        endBackgroundTime()
        isSyncing = false
        handle(outcome)
        if wantsAnotherPass, isEnabled {
            wantsAnotherPass = false
            schedule(after: Self.quietInterval)
        }
    }

    // MARK: - Running

    private var backgroundTime = UIBackgroundTaskIdentifier.invalid

    /// Ask the system for a little time to finish a pass when the app is
    /// sent to the background in the middle of one.
    private func beginBackgroundTime() {
        guard backgroundTime == .invalid else { return }
        backgroundTime = UIApplication.shared.beginBackgroundTask(withName: "AiGoodbye sync") { [weak self] in
            // Out of time. The time has to be given back, or the system
            // ends the app; the pass is suspended with the app, and what it
            // had done stays done.
            MainActor.assumeIsolated { self?.endBackgroundTime() }
        }
    }

    private func endBackgroundTime() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }

    private func startIfPossible() async {
        let availability = await availability()
        guard availability == .available else {
            // Still switched on: it resumes by itself when iCloud is back
            // (signed in again, iCloud Drive switched on again).
            status = .unavailable(availability)
            return
        }
        start()
        await syncNow()
    }

    private func start() {
        guard engine == nil, let stores else { return }
        engine = makeEngine()

        #if DEBUG
        let usesICloud = Self.debugFolder == nil
        #else
        let usesICloud = true
        #endif
        if usesICloud {
            watcher.onChange = { [weak self] in self?.schedule(after: .seconds(2)) }
            watcher.start()
        }

        // Anything changed here is sent after a short quiet time. A pass
        // that writes into the stores trips these too; the pass that
        // follows finds nothing to do and that is the end of it.
        stores.conversations.objectWillChange
            .sink { [weak self] _ in self?.schedule(after: Self.quietInterval) }
            .store(in: &watches)
        stores.memory.$facts.dropFirst()
            .sink { [weak self] _ in self?.schedule(after: Self.quietInterval) }
            .store(in: &watches)
        stores.projects.changes
            .sink { [weak self] _ in self?.schedule(after: Self.quietInterval) }
            .store(in: &watches)
        stores.personas.$custom.dropFirst()
            .sink { [weak self] _ in self?.schedule(after: Self.quietInterval) }
            .store(in: &watches)
        stores.library.$documents.dropFirst()
            .sink { [weak self] _ in self?.schedule(after: Self.quietInterval) }
            .store(in: &watches)
    }

    private func stop() {
        scheduled?.cancel()
        scheduled = nil
        watcher.stop()
        watcher.onChange = nil
        engine = nil
        watches.removeAll()
    }

    /// Ask for a pass after `delay`. Asking again before it ran moves it:
    /// one pass follows the last change, not one per change.
    func schedule(after delay: Duration) {
        guard isEnabled else { return }
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            if self.engine == nil {
                await self.startIfPossible()
            } else {
                await self.syncNow()
            }
        }
    }

    private func makeEngine() -> SyncEngine? {
        guard let stores else { return nil }
        let state = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AiGoodbyeSync", isDirectory: true)
        let transport: any SyncTransport
        let keys: any SyncKeyStoring
        #if DEBUG
        if let folder = Self.debugFolder {
            transport = LocalFolderTransport(folder: folder)
            keys = DebugFolderSyncKeys(folder: folder.appendingPathExtension("keys"))
        } else {
            transport = ICloudDriveTransport(watcher: watcher)
            keys = KeychainSyncKeys()
        }
        #else
        transport = ICloudDriveTransport(watcher: watcher)
        keys = KeychainSyncKeys()
        #endif
        let engine = SyncEngine(stores: stores, transport: transport, keys: keys, stateDirectory: state)
        engine.aroundConversationWrite = aroundConversationWrite
        return engine
    }

    private func handle(_ outcome: SyncEngine.Outcome) {
        switch outcome {
        case .synced(let report):
            lastReport = report
            status = .upToDate(Date())
            // Something is still on its way, or waits for the user to
            // finish what they are doing in the chat on screen: look again
            // in a while.
            if report.waiting > 0 { schedule(after: Self.retryInterval) }
        case .waitingForKey:
            status = .waitingForKey
            schedule(after: Self.retryInterval)
        case .unavailable:
            status = .waitingForCloud
            schedule(after: Self.retryInterval)
        case .resetElsewhere:
            stop()
            isEnabled = false
            defaults.set(false, forKey: Self.enabledKey)
            defaults.set(Date(), forKey: AppTruth.iCloudSyncEndedKey)
            status = .stoppedFromAnotherDevice
        case .localDataUnreadable:
            status = .localDataUnreadable
        case .failed:
            status = .failed
        }
    }

    // MARK: - Trying sync without iCloud (debug builds)

    #if DEBUG
    /// `AIG_SYNC_FOLDER=/path/to/folder` makes a plain folder the "cloud",
    /// so sync can be tried between two simulators on one Mac, which have
    /// no iCloud account. Compiled out of release builds.
    static var debugFolder: URL? {
        guard let path = ProcessInfo.processInfo.environment["AIG_SYNC_FOLDER"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    #endif
}

#if DEBUG
/// Keeps sync keys as files in a folder: the stand-in for iCloud Keychain
/// when a plain folder stands in for iCloud Drive. Debug builds only.
nonisolated struct DebugFolderSyncKeys: SyncKeyStoring {
    let folder: URL

    private func url(_ id: String) -> URL {
        folder.appendingPathComponent(id + ".key")
    }

    func key(id: String) -> SymmetricKey? {
        guard let data = try? Data(contentsOf: url(id)), data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    func save(_ key: SyncKey) -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try key.key.withUnsafeBytes { Data($0) }.write(to: url(key.id), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func delete(id: String) {
        try? FileManager.default.removeItem(at: url(id))
    }
}
#endif

// MARK: - The app's entry point

/// Backup and sync for the running app.
@MainActor
enum UserDataServices {
    private(set) static var backup: BackupService?

    /// The backup service on the app's own stores.
    static func backup(for appState: AppState) -> BackupService {
        if let backup { return backup }
        let service = BackupService(stores: .live(conversations: appState.conversationManager))
        backup = service
        return service
    }

    /// Called once at launch, after the conversation store is open and
    /// before a conversation is put on screen: puts back the safety copy
    /// of a restore the app was killed in the middle of, and starts iCloud
    /// sync when the user has switched it on.
    static func start(with appState: AppState) async {
        let service = backup(for: appState)
        await service.recoverInterruptedRestore()
        SyncCoordinator.shared.attach(stores: service.stores) { [weak appState] id, write in
            guard let appState, appState.currentConversation?.id == id else { return write() }
            // The chat on screen. A view that still shows a message which
            // is deleted underneath it traps, so the chat is taken off the
            // screen for the write and put back right after, without the
            // user getting a turn in between. Not while they are in the
            // middle of something there: an answer being written, text in
            // the composer, a picture or document waiting to be sent.
            let chat = appState.chatViewModel
            guard !chat.isGenerating, chat.streamingText == nil, chat.inputText.isEmpty,
                  chat.pendingImage == nil, chat.pendingDocumentId == nil, chat.pendingDocumentName == nil,
                  !chat.isRecognizingText else { return nil }
            chat.loadConversation(nil)
            let done = write()
            if let current = appState.currentConversation,
               appState.conversationManager.conversations.contains(where: { $0.id == current.id }) {
                chat.loadConversation(current)
            } else {
                // It was deleted on another device.
                appState.currentConversation = nil
                appState.createNewConversation()
            }
            return done
        }
    }
}
