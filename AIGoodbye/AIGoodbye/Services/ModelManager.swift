//
//  ModelManager.swift
//  AIGoodbye
//
//  Storage management for downloaded models.
//
//  v3.0: models are downloaded by the MLX library into the Hugging Face cache
//  inside the app's Documents folder. This manager knows where they live,
//  whether they are complete, how much space they use, and how to delete them.
//  (The old GGUF background-download machinery is gone.)
//

import Foundation
import Combine
import Hub

@MainActor
final class ModelManager: ObservableObject {
    static let shared = ModelManager()

    /// Bumped whenever installed models change so views refresh.
    @Published private(set) var revision: Int = 0

    private init() {
        sweepLegacyLibraryCache()
        // After `shared` exists: the check asks the models, and they ask
        // `shared` whether they are installed.
        Task { @MainActor [weak self] in self?.verifyInstalledModelsOnce() }
    }

    // MARK: - Locations

    /// Root of the Hugging Face download cache used by the MLX library.
    ///
    /// Excluded from backup: this is up to 6 GB per model of data that can be
    /// downloaded again at any time. Letting it into iCloud backups wastes
    /// the user's quota and violates Apple's Data Storage Guidelines.
    let hubModelsRoot: URL = {
        #if DEBUG
        // Test runs on a Mac can use models already on disk instead of
        // downloading gigabytes again: AIG_MODELS_DIR names a folder
        // called `models` that holds `<owner>/<model>` folders. Debug
        // builds only.
        if let path = ProcessInfo.processInfo.environment["AIG_MODELS_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = documents.appendingPathComponent("huggingface/models", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        ConversationManager.excludeFromBackup(root)
        return root
    }()

    func modelDirectory(for model: AIModel) -> URL? {
        guard let hfId = model.huggingFaceId else { return nil }
        return hubModelsRoot.appendingPathComponent(hfId, isDirectory: true)
    }

    /// The Hub client the loader MUST be given.
    ///
    /// `HubApi` resolves a repository at `<downloadBase>/models/<id>`, and
    /// `hubModelsRoot` is exactly `<Documents>/huggingface/models`, so this
    /// points the library at the files the prefetcher wrote.
    ///
    /// Without it the library uses its own default, which moved to
    /// `Library/Caches` in mlx-swift-lm 2.25.5. The app then reported a model
    /// as downloaded, and the loader - looking in a different folder - quietly
    /// downloaded all 1.8 GB a second time behind "Preparing...", ignoring
    /// the Wi-Fi-only setting and the free-space check, and failed outright
    /// when offline with "Repository not available locally". That is what
    /// "the AI never answers" looked like from the user's side.
    nonisolated var hub: HubApi {
        HubApi(downloadBase: hubModelsRoot.deletingLastPathComponent())
    }

    // MARK: - State

    /// Name of the marker file written once a download is verified complete.
    private static let completeMarkerName = ".aig_download_complete"

    /// Cached answers for `isModelDownloaded` and `downloadedSizeBytes`.
    ///
    /// Both walk the filesystem, and both are reached from SwiftUI view
    /// bodies - `ChatEngine.status` is read on every streamed token, and the
    /// storage screen asks for every model on every render. Without a cache
    /// that is dozens of syscalls a second on the main thread, and for a
    /// model without its completion marker, a full recursive directory walk.
    private var downloadedCache: [String: Bool] = [:]
    private var sizeCache: [String: Int64] = [:]

    private func invalidateCaches() {
        downloadedCache.removeAll()
        sizeCache.removeAll()
        loadedBeforeCache.removeAll()
    }

    func isModelDownloaded(_ model: AIModel) -> Bool {
        if let cached = downloadedCache[model.id] { return cached }
        let result = computeIsModelDownloaded(model)
        downloadedCache[model.id] = result
        return result
    }

    private func computeIsModelDownloaded(_ model: AIModel) -> Bool {
        guard let dir = modelDirectory(for: model) else { return false }
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil
        ) else { return false }
        // A complete model has at least one weights file and a config...
        let hasWeights = contents.contains { $0.pathExtension == "safetensors" }
        let hasConfig = contents.contains { $0.lastPathComponent == "config.json" }
        guard hasWeights && hasConfig else { return false }

        // A built-in model is complete only with every pinned file. The
        // one-time check below deletes a file that differs from the pin;
        // the model must then read as not installed, so its next download
        // fetches that file again (the intact ones are checked and kept).
        if let hfId = model.huggingFaceId,
           let pinned = BuiltInModelManifests.manifest(for: hfId),
           Self.isMissingPinnedFiles(pinned, in: dir) {
            return false
        }

        // ...but a download killed mid-flight can leave exactly that state.
        // Require the completion marker, or (for models downloaded before the
        // marker existed) an on-disk size close to the expected size.
        if FileManager.default.fileExists(
            atPath: dir.appendingPathComponent(Self.completeMarkerName).path
        ) {
            return true
        }
        return downloadedSizeBytes(for: model) >= Int64(Double(model.sizeBytes) * 0.9)
    }

    /// Whether this model has loaded on this device before (the marker below
    /// is written only after a successful load). Used by the memory gate: a
    /// model that has run here keeps its place even if the estimate says it
    /// is close to the limit.
    func hasLoadedBefore(_ model: AIModel) -> Bool {
        if let cached = loadedBeforeCache[model.id] { return cached }
        let result = modelDirectory(for: model).map {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent(Self.completeMarkerName).path)
        } ?? false
        loadedBeforeCache[model.id] = result
        return result
    }

    private var loadedBeforeCache: [String: Bool] = [:]

    /// Record that this model's files are verified complete (called after the
    /// model successfully loads).
    func markDownloadComplete(_ model: AIModel) {
        guard let dir = modelDirectory(for: model) else { return }
        let marker = dir.appendingPathComponent(Self.completeMarkerName)
        try? Data().write(to: marker)
        invalidateCaches()
        revision += 1
    }

    func downloadedSizeBytes(for model: AIModel) -> Int64 {
        if let cached = sizeCache[model.id] { return cached }
        let size = currentSizeOnDisk(for: model)
        sizeCache[model.id] = size
        return size
    }

    /// Uncached, for progress polling during a download. Reading the cached
    /// value there would freeze the progress bar at whatever the size was
    /// when the download started - and then trip the "stalled" warning.
    func currentSizeOnDisk(for model: AIModel) -> Int64 {
        guard let dir = modelDirectory(for: model) else { return 0 }
        return directorySize(dir)
    }

    /// Recompute what is on disk. Call when a download finishes or the
    /// storage screen appears - not from a view body.
    func refreshDiskState() {
        invalidateCaches()
        revision += 1
    }

    var totalDownloadedBytes: Int64 {
        // One directory per repository, not per model: a custom entry that
        // names a built-in's repository (older installs could add one) shares
        // the built-in's folder and must not be counted twice.
        var seenRepos = Set<String>()
        return AIModel.allModels.reduce(0) { total, model in
            guard let hfId = model.huggingFaceId?.lowercased(),
                  seenRepos.insert(hfId).inserted else { return total }
            return total + downloadedSizeBytes(for: model)
        }
    }

    /// "0 bytes" when nothing is installed, never the formatter's default
    /// "Zero KB" - the shared formatter disallows non-numeric output.
    var formattedTotalSize: String {
        AIModel.formattedBytes(totalDownloadedBytes)
    }

    // MARK: - Mutations

    func deleteModel(_ model: AIModel) {
        guard let dir = modelDirectory(for: model) else { return }
        // Before the files go: a transfer the system kept running after the
        // app was killed would otherwise carry on for hours and reinstall
        // what the user just removed. The manifest it needs is in `dir`.
        ModelPrefetcher.cancelBackgroundTransfers(for: model)
        try? FileManager.default.removeItem(at: dir)
        invalidateCaches()
        revision += 1
    }

    // MARK: - Legacy cache sweep

    /// Read from the detached sweep task, so explicitly off the main actor.
    nonisolated private static let legacyCacheSweptKey = "legacyLibraryCacheSwept"

    /// One-time removal of model copies left behind by 3.4.0.
    ///
    /// That version loaded through the library's default `HubApi`, which
    /// mlx-swift-lm (2.25.5 and later, `defaultHubApi`) points at the Caches
    /// directory itself - so its repositories landed in
    /// `Library/Caches/models/<owner>/<repo>`. 3.4.1 moved everything to
    /// `Documents/huggingface/models` and the storage screen only ever sums
    /// that tree, leaving a second, invisible 1-1.8 GB copy on every device
    /// that ran 3.4.0. Never touches Documents. Runs once; a failed removal
    /// is retried on the next launch.
    func sweepLegacyLibraryCache() {
        guard !UserDefaults.standard.bool(forKey: Self.legacyCacheSweptKey) else { return }
        Task.detached(priority: .utility) {
            guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
            let legacyRoot = caches.appendingPathComponent("models", isDirectory: true)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: legacyRoot.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                do {
                    try FileManager.default.removeItem(at: legacyRoot)
                } catch {
                    return
                }
            }
            UserDefaults.standard.set(true, forKey: Self.legacyCacheSweptKey)
        }
    }

    // MARK: - One-time check of installed models

    nonisolated static func verifiedKey(hfId: String, commit: String) -> String {
        "pinnedFilesVerified.\(hfId)@\(commit)"
    }

    /// Whether any of the pinned files is not in `dir`.
    nonisolated static func isMissingPinnedFiles(_ pinned: PinnedModelManifest, in dir: URL) -> Bool {
        pinned.files.contains { !FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.path).path) }
    }

    /// Built-in models installed by 3.6.7 or earlier, when files from
    /// Hugging Face were checked by size only, are checked once against
    /// their pinned SHA-256s, in the background and a little after launch
    /// (so the first model load has the disk to itself). A file that
    /// differs is deleted: the model then shows as not installed (see
    /// `computeIsModelDownloaded`) and its next download fetches that file
    /// again, from the pinned commit, checked. Each model and pin is checked
    /// once; downloads from now on are checked as they arrive.
    func verifyInstalledModelsOnce() {
        #if DEBUG
        // Borrowed models (AIG_MODELS_DIR) are somebody else's files: this
        // check removes what differs from the pin, and must not run on them.
        if ProcessInfo.processInfo.environment["AIG_MODELS_DIR"]?.isEmpty == false { return }
        #endif
        var seen = Set<String>()
        let pending: [(hfId: String, dir: URL, pinned: PinnedModelManifest)] = AIModel.builtInModels.compactMap { model in
            guard let hfId = model.huggingFaceId,
                  seen.insert(hfId.lowercased()).inserted,
                  let pinned = BuiltInModelManifests.manifest(for: hfId),
                  !UserDefaults.standard.bool(forKey: Self.verifiedKey(hfId: hfId, commit: pinned.commit)),
                  let dir = modelDirectory(for: model),
                  isModelDownloaded(model) else { return nil }
            return (hfId, dir, pinned)
        }
        guard !pending.isEmpty else { return }
        Task.detached(priority: .background) {
            try? await Task.sleep(for: .seconds(20))
            var removedAny = false
            for item in pending {
                let mismatched = ModelPrefetcher.mismatchedPinnedFiles(item.pinned, in: item.dir)
                for path in mismatched {
                    try? FileManager.default.removeItem(at: item.dir.appendingPathComponent(path))
                    removedAny = true
                }
                UserDefaults.standard.set(true, forKey: Self.verifiedKey(hfId: item.hfId, commit: item.pinned.commit))
            }
            if removedAny {
                await MainActor.run { ModelManager.shared.refreshDiskState() }
            }
        }
    }

    func noteModelInstalled(_ model: AIModel) {
        invalidateCaches()
        revision += 1
    }

    // MARK: - Helpers

    private func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(
                forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
            )
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total
    }
}
