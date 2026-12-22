//
//  ModelPrefetcher.swift
//  AIGoodbye
//
//  Fast, byte-accurate model downloads.
//
//  Downloads a model's files from the Hugging Face CDN using
//  URLSessionDownloadTask (native, line-rate networking with real progress),
//  placing them in the exact layout the MLX/Hub libraries expect - including
//  the per-file metadata sidecars - so the library's loader finds everything
//  already on disk and skips its own (much slower) downloader.
//
//  Interrupted transfers continue instead of starting over: resume data from
//  a failure *or* a user cancel is parked next to the destination file
//  (`<file>.resume`), so a network blip or a Stop at 90% of a 5.8 GB file
//  costs nothing - across retries and across app launches.
//
//  If anything here fails, MLXService falls back to the library's built-in
//  downloader, so this is a pure fast-path: correctness never depends on it.
//

import CryptoKit
import Foundation
import os

/// Thrown from the download delegate's queue as well as from the main actor,
/// so it must not pick up the module's main-actor default.
nonisolated enum PrefetchError: Error {
    /// The repository listing failed. `status` is the HTTP status, or 0 when
    /// no request could be built at all.
    case listingFailed(status: Int)
    case noFiles
    /// A file transfer ended with a non-2xx response (0: no request built).
    case downloadFailed(status: Int)
    case sizeMismatch
    /// A file from the fallback source did not match the pinned SHA-256.
    case checksumMismatch
    /// Every source was tried and none could deliver; `summary` says what
    /// each one answered ("Hugging Face: network -1001; ModelScope: HTTP 403").
    case allSourcesFailed(summary: String)

    var isChecksumMismatch: Bool {
        if case .checksumMismatch = self { return true }
        return false
    }
}

/// What the last model download did, source by source, kept so a "Send
/// Feedback" email can say it. A user in mainland China reported "the model
/// won't download" with nothing else to go on; next time the email carries
/// the answer.
nonisolated enum DownloadDiagnostics {
    private static let key = "lastModelDownloadReport"

    static var lastReport: String? {
        UserDefaults.standard.string(forKey: key)
    }

    static func record(_ report: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        UserDefaults.standard.set("\(report) [\(stamp)]", forKey: key)
    }

    /// A short, language-neutral reason: codes, not sentences, so it reads
    /// the same in every language and can be searched for.
    static func shortReason(_ error: Error) -> String {
        if let prefetchError = error as? PrefetchError {
            switch prefetchError {
            case .listingFailed(let status): return "listing HTTP \(status)"
            case .downloadFailed(let status): return "HTTP \(status)"
            case .noFiles: return "no files"
            case .sizeMismatch: return "size mismatch"
            case .checksumMismatch: return "checksum mismatch"
            case .allSourcesFailed(let summary): return summary
            }
        }
        if error is CancellationError { return "cancelled" }
        let ns = error as NSError
        var reason = ns.domain == NSURLErrorDomain ? "network \(ns.code)" : "\(ns.domain) \(ns.code)"
        if let url = ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL, let host = url.host() {
            reason += " at \(host)"
        }
        return reason
    }
}

final class ModelPrefetcher {

    /// Downloads all *.safetensors and *.json files for the repo into `repoDir`.
    /// `progress` is called with (downloadedBytes, totalBytes) from a background
    /// queue; throttle/hop as needed on the receiving side.
    /// When true, downloads are refused on cellular (models are 1-6 GB).
    var wifiOnly: Bool = true

    /// Where this prefetcher writes down the transfers it hands to the
    /// system. The app's own; the tests give it one of theirs.
    var ledger: TransferLedger = .shared

    /// Failures that used to vanish in a `try?` are written here (Console,
    /// or a sysdiagnose a user sends in): a resume blob that could not be
    /// saved, a sidecar that could not be written, a file that could not be
    /// read for its checksum.
    nonisolated static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Downloads")

    /// Deletes a file that may or may not be there. A file that is already
    /// gone is the wanted outcome; anything else (a permissions problem, a
    /// volume that went read-only) is logged, because the leftover is then
    /// still taking up space or will be mistaken for a finished download.
    nonisolated static func remove(_ url: URL, what: String) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            guard !isMissingFileError(error) else { return }
            log.error("Could not delete \(what, privacy: .public) \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Parks resume data next to its file. Losing it is not fatal, the
    /// transfer starts over, but on a 5.8 GB file that is an hour of
    /// someone's evening, so the reason is at least on record.
    nonisolated static func park(_ resumeData: Data, at resumeFile: URL) {
        do {
            try resumeData.write(to: resumeFile, options: .atomic)
        } catch {
            log.error("Resume data for \(resumeFile.deletingPathExtension().lastPathComponent, privacy: .public) not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Where the library's loader looks for the per-file metadata sidecars.
    nonisolated static func metadataDirectory(in repoDir: URL) -> URL {
        repoDir
            .appendingPathComponent(".cache", isDirectory: true)
            .appendingPathComponent("huggingface", isDirectory: true)
            .appendingPathComponent("download", isDirectory: true)
    }

    /// Per-model manifest of the URLs this prefetcher transfers, kept beside
    /// the files. A delete needs it to reach the background sessions by
    /// identifier - offline, and without the model's directory listing.
    private static let transferManifestName = ".aig_transfers"

    // MARK: - Download sources

    /// Where a model's files come from.
    ///
    /// Hugging Face is the home of every model the app offers, but it is
    /// blocked on some networks - mainland China above all, where every
    /// download failed with a network error. ModelScope (modelscope.cn) hosts
    /// byte-identical copies of the built-in models and is reachable there.
    /// It is only ever used for built-in models, whose every file is pinned
    /// in `BuiltInModelManifests`.
    ///
    /// From either source, every file of a built-in model is checked against
    /// its pinned SHA-256 after it arrives, and from Hugging Face it comes
    /// from the pinned commit, never from whatever `main` holds that day: a
    /// repository that is changed or taken over later cannot hand the app
    /// different weights.
    nonisolated enum Source: String, Sendable {
        case huggingFace
        case modelScope

        /// `revision` is the Hugging Face commit to fetch from (a built-in
        /// model's pinned one); nil means `main`, for a model a user added.
        /// ModelScope's commits have their own ids, so its files come from
        /// `master` and are held to the same SHA-256s.
        func fileURL(repo: String, encodedPath: String, revision: String? = nil) -> URL? {
            switch self {
            case .huggingFace:
                URL(string: "https://huggingface.co/\(repo)/resolve/\(revision ?? "main")/\(encodedPath)")
            case .modelScope:
                URL(string: "https://modelscope.cn/models/\(repo)/resolve/master/\(encodedPath)")
            }
        }

        /// ModelScope's other way to the same file (its file API), tried
        /// when the usual address refuses or serves the wrong size. Same
        /// bytes, same checks.
        func alternateFileURL(repo: String, path: String) -> URL? {
            guard self == .modelScope else { return nil }
            var components = URLComponents()
            components.scheme = "https"
            components.host = "www.modelscope.cn"
            components.path = "/api/v1/models/\(repo)/repo"
            components.queryItems = [
                URLQueryItem(name: "Revision", value: "master"),
                URLQueryItem(name: "FilePath", value: path),
            ]
            return components.url
        }

        var displayName: String {
            switch self {
            case .huggingFace: "Hugging Face"
            case .modelScope: "ModelScope"
            }
        }
    }

    /// Whether this device is most likely in mainland China, where Hugging
    /// Face is blocked: there the first attempt goes to ModelScope, instead
    /// of waiting for Hugging Face to time out (and never depending on how
    /// the block happens to fail that day). Region or time zone, either is
    /// enough; Hong Kong, Macau and Taiwan have their own.
    nonisolated static var isLikelyMainlandChina: Bool {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["AIG_REGION_CN"] { return override == "1" }
        #endif
        if Locale.current.region?.identifier == "CN" { return true }
        return ["Asia/Shanghai", "Asia/Chongqing", "Asia/Chungking", "Asia/Harbin", "Asia/Urumqi", "PRC"]
            .contains(TimeZone.current.identifier)
    }

    nonisolated private static let preferredSourceKey = "modelDownloadSource"

    /// The source that last worked. After Hugging Face has been unreachable
    /// and ModelScope delivered, the next download starts at ModelScope
    /// instead of waiting for Hugging Face to fail again.
    nonisolated static var preferredSource: Source {
        get { Source(rawValue: UserDefaults.standard.string(forKey: preferredSourceKey) ?? "") ?? .huggingFace }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: preferredSourceKey) }
    }

    /// The order to try sources in for a model. Models without a pinned
    /// manifest (ones a user added) only ever come from Hugging Face.
    nonisolated static func sourceOrder(
        hasPinnedManifest: Bool,
        preferred: Source,
        inMainlandChina: Bool = false
    ) -> [Source] {
        guard hasPinnedManifest else { return [.huggingFace] }
        return preferred == .modelScope || inMainlandChina
            ? [.modelScope, .huggingFace]
            : [.huggingFace, .modelScope]
    }

    /// Whether a failure means the source could not serve the model - worth
    /// trying the other one - rather than something a second source cannot
    /// fix (a full disk, the user stopping, no internet at all).
    nonisolated static func isUnreachable(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        if let prefetchError = error as? PrefetchError {
            switch prefetchError {
            case .listingFailed(let status), .downloadFailed(let status):
                return status != 0
            case .sizeMismatch, .checksumMismatch:
                return true
            case .noFiles, .allSourcesFailed:
                return false
            }
        }
        if MLXService.isOutOfSpace(error) { return false }
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        switch ns.code {
        case NSURLErrorCancelled, NSURLErrorNotConnectedToInternet,
             NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
            return false
        default:
            return true
        }
    }

    /// Requests that are not file transfers (the repository listing and its
    /// commit id). A short timeout, so a network that silently drops
    /// Hugging Face reaches the fallback in seconds rather than a minute.
    nonisolated private static let apiSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        NetworkAudit.observe(config)
        return URLSession(configuration: config)
    }()

    func prefetch(
        hfId: String,
        into repoDir: URL,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws {
        let pinned = BuiltInModelManifests.manifest(for: hfId)

        // First, whatever the system went on downloading after the app was
        // ended mid-transfer: no listing and no network are needed to take
        // a finished file over, so this works in Airplane Mode and in the
        // few seconds iOS gives an app it relaunched in the background.
        //
        // What happened here is kept apart from the sources' attempts: two
        // failed sources mean "none could deliver", a pick-up followed by
        // one failed source does not.
        var prelude: [String] = []
        if try await collectInterruptedTransfers(hfId: hfId, into: repoDir, pinned: pinned, progress: progress) {
            prelude.append("picked up after relaunch")
            if let pinned, !ModelManager.isMissingPinnedFiles(pinned, in: repoDir) {
                // That was the last file. Every pinned file is checked
                // once more, because the ones from before the interruption
                // were only checked in a process that no longer exists.
                do {
                    try await Self.verifyPinnedFiles(pinned, in: repoDir)
                    UserDefaults.standard.set(true, forKey: ModelManager.verifiedKey(hfId: hfId, commit: pinned.commit))
                    DownloadDiagnostics.record("\(hfId) - " + prelude.joined(separator: "; "))
                    return
                } catch {
                    // A file that differs was deleted by the check; the
                    // sources below fetch it again.
                    Self.log.error("Files picked up for \(hfId, privacy: .public) failed the check: \(DownloadDiagnostics.shortReason(error), privacy: .public)")
                    prelude.append("check: \(DownloadDiagnostics.shortReason(error))")
                }
            }
        }

        var attempts: [String] = []
        let order = Self.sourceOrder(
            hasPinnedManifest: pinned != nil,
            preferred: Self.preferredSource,
            inMainlandChina: Self.isLikelyMainlandChina
        )
        for source in order {
            do {
                try await prefetch(hfId: hfId, into: repoDir, from: source, pinned: pinned, progress: progress)
                if let pinned {
                    Self.preferredSource = source
                    // Every file was just checked: no need for the one-time
                    // check of models installed before that.
                    UserDefaults.standard.set(true, forKey: ModelManager.verifiedKey(hfId: hfId, commit: pinned.commit))
                }
                attempts.append("\(source.displayName): ok")
                DownloadDiagnostics.record("\(hfId) - " + (prelude + attempts).joined(separator: "; "))
                return
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                attempts.append("\(source.displayName): \(DownloadDiagnostics.shortReason(error))")
                DownloadDiagnostics.record("\(hfId) - " + (prelude + attempts).joined(separator: "; "))
                let isLast = source == order.last
                if isLast || !Self.isUnreachable(error) {
                    // Every source tried and none delivered: say what each
                    // one answered, so the message on screen (and a
                    // screenshot of it) carries the diagnosis.
                    if attempts.count > 1, Self.isUnreachable(error) {
                        throw PrefetchError.allSourcesFailed(summary: attempts.joined(separator: "; "))
                    }
                    throw error
                }
            }
        }
    }

    /// One source, no fallback. Internal for the tests.
    func prefetch(
        hfId: String,
        into repoDir: URL,
        from source: Source,
        pinned: PinnedModelManifest?,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws {
        var commitHash: String?
        let files: [RepoFile]
        switch source {
        case .huggingFace:
            #if DEBUG
            // Debug builds only: behave as on a network that blocks Hugging
            // Face (mainland China), to exercise the fallback anywhere.
            if ProcessInfo.processInfo.environment["AIG_BLOCK_HUGGINGFACE"] == "1" {
                throw URLError(.cannotFindHost)
            }
            // As the Great Firewall does it: the name resolves to an address
            // that never answers, so connections hang until they time out.
            // AIG_HF_HOST=10.255.255.1 (a blackhole) reproduces that.
            let hfHost = ProcessInfo.processInfo.environment["AIG_HF_HOST"] ?? "huggingface.co"
            #else
            let hfHost = "huggingface.co"
            #endif
            // 1. File listing with sizes. The HTTP status travels with the
            // error: a 503 from Hugging Face, a 429, and a gated repository
            // each need a different sentence, and a blanket "check Wi-Fi" was
            // wrong for all. For a built-in model it lists the pinned commit
            // and only shows that Hugging Face answers (a blocked network
            // fails over here, in seconds); which files to fetch, how big,
            // and what each must hash to come from the pinned manifest.
            let revision = pinned?.commit ?? "main"
            guard let treeURL = URL(string: "https://\(hfHost)/api/models/\(hfId)/tree/\(revision)?recursive=true") else {
                throw PrefetchError.listingFailed(status: 0)
            }
            let (treeData, treeResponse) = try await Self.apiSession.data(from: treeURL)
            NetworkAudit.noteReceived(Int64(treeData.count), from: treeURL)
            let listingStatus = (treeResponse as? HTTPURLResponse)?.statusCode ?? 0
            guard listingStatus == 200 else {
                throw PrefetchError.listingFailed(status: listingStatus)
            }
            if let pinned {
                commitHash = pinned.commit
                files = pinned.files.map {
                    RepoFile(type: "file", path: $0.path, size: $0.size, oid: $0.etag, lfs: nil)
                }
            } else {
                let allEntries = try JSONDecoder().decode([RepoFile].self, from: treeData)
                // `.jinja` too: newer repositories ship the chat template as a
                // standalone file that the library prefers over the JSON copy,
                // and a purely local load can only use what is on disk.
                files = allEntries.filter { entry in
                    entry.type == "file"
                        && (entry.path.hasSuffix(".safetensors")
                            || entry.path.hasSuffix(".json")
                            || entry.path.hasSuffix(".jinja"))
                }

                // 2. Repo info: latest commit hash (nicety for metadata sidecars
                // - a failure here must not forfeit the fast path). After the
                // listing, so a blocked Hugging Face fails over on the first
                // request rather than the second.
                // Harmless `try?` twice: without the hash the sidecar is
                // written with an empty one, which the loader accepts.
                if let infoURL = URL(string: "https://\(hfHost)/api/models/\(hfId)"),
                   let (data, response) = try? await Self.apiSession.data(from: infoURL),
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    NetworkAudit.noteReceived(Int64(data.count), from: infoURL)
                    commitHash = info["sha"] as? String
                }
            }
        case .modelScope:
            // No listing: the pinned manifest says exactly which files, how
            // big, and what each one must hash to.
            guard let pinned else { throw PrefetchError.listingFailed(status: 0) }
            commitHash = pinned.commit
            files = pinned.files.map {
                RepoFile(type: "file", path: $0.path, size: $0.size, oid: $0.etag, lfs: nil)
            }
        }
        guard !files.isEmpty else { throw PrefetchError.noFiles }

        // Every file of a built-in model, from either source, is checked
        // against its pinned fingerprint before the app trusts it. (Up to
        // 3.6.7 only ModelScope's were; Hugging Face's were taken on size.)
        let expectedHashes: [String: String] = pinned.map {
            Dictionary(uniqueKeysWithValues: $0.files.map { ($0.path, $0.sha256) })
        } ?? [:]

        // Resolve every source URL before the first byte moves. Paths are
        // percent-encoded: a repository file name with a space or a
        // non-ASCII character used to make `URL(string:)` fail halfway
        // through the download, reported as a Wi-Fi problem.
        var sources: [(file: RepoFile, url: URL)] = []
        for file in files {
            guard let encodedPath = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = source.fileURL(repo: hfId, encodedPath: encodedPath, revision: pinned?.commit) else {
                throw PrefetchError.downloadFailed(status: 0)
            }
            sources.append((file: file, url: url))
        }
        // Small files first, the weights last. Each file is its own
        // transfer, started by the app; with the phone locked the app is
        // suspended, and in alphabetical order the tokenizer and configs
        // after `model.safetensors` waited for the user to come back. Now
        // the one transfer the system finishes on its own is the big one.
        sources.sort { $0.file.actualSize < $1.file.actualSize }
        let alternates = files.compactMap { source.alternateFileURL(repo: hfId, path: $0.path) }
        Self.writeTransferManifest(urls: sources.map { $0.url } + alternates, in: repoDir)

        let totalBytes = files.reduce(Int64(0)) { $0 + $1.actualSize }
        progress(0, totalBytes)

        let metaDir = Self.metadataDirectory(in: repoDir)

        // 3. Download the files. One at a time on iPhone and iPad, where a
        // model is one or two files and the big weights file dominates.
        // On a Mac the large models come in many parts of about 5 GB, and
        // Hugging Face serves each connection at its own pace (a few MB/s
        // here): four parts at once took a 20 GB model from about two
        // hours to about twenty minutes. The small files still go first.
        let tally = TransferTally(total: totalBytes, report: progress)
        let lanes = DeviceCapability.isMac ? 4 : 1
        let commit = commitHash
        var queue = sources[...]
        try await withThrowingTaskGroup(of: Void.self) { group in
            var running = 0
            while let next = queue.first {
                if running >= lanes || (running > 0 && next.file.actualSize < 50_000_000) {
                    // Small files wait for the one before them, so the
                    // configs never race the weights; a slot frees up first.
                    try await group.next()
                    running -= 1
                    continue
                }
                queue = queue.dropFirst()
                let (file, sourceURL) = next
                running += 1
                group.addTask {
                    try await self.fetchFile(
                        file, from: sourceURL, source: source, hfId: hfId, into: repoDir,
                        expectedHash: expectedHashes[file.path], commitHash: commit, metaDir: metaDir
                    ) { bytesSoFar in
                        tally.update(file.path, bytes: bytesSoFar)
                    }
                    tally.finish(file.path, bytes: file.actualSize)
                }
            }
            try await group.waitForAll()
        }
    }

    /// Sees through the transfers of this model that an earlier life of the
    /// app handed to the system and never saw the end of (`TransferLedger`).
    /// A file the system finished meanwhile is moved into place and
    /// checked; one that is still running is adopted and awaited; one that
    /// died continues from its resume data. Returns whether there was
    /// anything to see through.
    ///
    /// A failure here is not yet the download's failure: the record is
    /// dropped and the caller fetches the file from its sources like any
    /// other. Internal for the tests.
    func collectInterruptedTransfers(
        hfId: String,
        into repoDir: URL,
        pinned: PinnedModelManifest?,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> Bool {
        // Not the ones a download in this process is running right now:
        // those have an owner.
        let records = ledger.records(repository: hfId)
            .filter { !FileDownload.isLive($0.identifier) }
        guard !records.isEmpty else { return false }

        let metaDir = Self.metadataDirectory(in: repoDir)
        let total = pinned.map { $0.files.reduce(Int64(0)) { $0 + $1.size } }
            ?? records.reduce(Int64(0)) { $0 + $1.size }
        for record in records {
            try Task.checkCancellation()
            // The bar shows the files already in place plus this one's
            // bytes, so a download that was at 80% comes back at 80%.
            let inPlace = Self.bytesInPlace(pinned, in: repoDir, excluding: record.path)
            let file = RepoFile(type: "file", path: record.path, size: record.size, oid: record.etag, lfs: nil)
            do {
                try await fetchFile(
                    file, from: record.url, source: Source(rawValue: record.source) ?? .huggingFace,
                    hfId: hfId, into: repoDir, expectedHash: record.sha256,
                    commitHash: record.commit, metaDir: metaDir
                ) { bytesSoFar in
                    progress(inPlace + bytesSoFar, max(total, inPlace + bytesSoFar))
                }
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                Self.log.error("Transfer of \(record.path, privacy: .public) could not be picked up: \(DownloadDiagnostics.shortReason(error), privacy: .public)")
            }
            // Seen through, one way or the other. (A file that was already
            // complete returns before anything is handed over again, so
            // `fetchFile` did not cross this one out itself.)
            ledger.remove(identifier: record.identifier)
        }
        return true
    }

    /// Bytes of a built-in model's files that are in `directory` at their
    /// full size, leaving out `excluding` (the file in transit).
    nonisolated static func bytesInPlace(_ pinned: PinnedModelManifest?, in directory: URL, excluding: String) -> Int64 {
        guard let pinned else { return 0 }
        return pinned.files.reduce(Int64(0)) { sum, file in
            guard file.path != excluding else { return sum }
            let path = directory.appendingPathComponent(file.path).path
            // Harmless `try?`: a file that is not there has no attributes,
            // and then it simply does not count.
            let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int64
            return size == file.size ? sum + file.size : sum
        }
    }

    /// One file of a model, with retries, resume data and the size and
    /// checksum checks. `onBytes` gets the bytes of this file so far.
    private func fetchFile(
        _ file: RepoFile,
        from sourceURL: URL,
        source: Source,
        hfId: String,
        into repoDir: URL,
        expectedHash: String?,
        commitHash: String?,
        metaDir: URL,
        onBytes: @escaping @Sendable (Int64) -> Void
    ) async throws {
        try Task.checkCancellation()

        let destination = repoDir.appendingPathComponent(file.path)
        // Resume data names the URL it came from, so each source parks
        // its own: resuming a Hugging Face transfer would go back to the
        // server that just failed.
        let resumeFile = FileDownload.resumeDataFile(for: destination, source: source)
        let expectedSize = file.actualSize

        // Every transfer handed to the system is written down first, and
        // crossed out when this function ends, whichever way it ends. What
        // is still written down at the next launch is therefore exactly
        // what the app was ended in the middle of (a `defer` does not run
        // in a process that is killed), and `collectInterruptedTransfers`
        // sees it through.
        var handedOver = Set<String>()
        defer { handedOver.forEach { ledger.remove(identifier: $0) } }

        // Already fully downloaded (size matches)? Count it and move on.
        // For a built-in model the bytes must also match: a file can reach
        // full size and the app be killed before it was checked.
        // Harmless `try?`: no attributes means no file, which is the
        // ordinary case of a download that has not started.
        if expectedSize > 0,
           let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path),
           (attrs[.size] as? Int64) == expectedSize,
           await Self.matches(destination, sha256: expectedHash) {
            Self.remove(resumeFile, what: "stale resume data")
            writeSidecarIfNeeded(for: file, commitHash: commitHash, metaDir: metaDir)
            return
        }

        // The parent must exist now, not only when the file lands: resume
        // data for a file in a subfolder is parked next to it, and the
        // cancel path must never create directories itself (it can run
        // moments after the user deleted the model).
        do {
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        } catch {
            // Not thrown: the transfer's own move into place fails on the
            // same folder a moment later and reports it to the user. This
            // line is what tells the two apart in a log.
            Self.log.error("Folder for \(file.path, privacy: .public) not created: \(error.localizedDescription, privacy: .public)")
        }

        var attempt = 0
        // ModelScope has a second address for every file; a refusal or
        // a wrong size at one switches to the other for the next try.
        let alternateURL = source.alternateFileURL(repo: hfId, path: file.path)
        var useAlternate = false
        // Resume data left by an earlier cancel or failure - in this life
        // of the app or a previous one - continues the transfer instead
        // of restarting a multi-gigabyte file from byte zero.
        var resumeData: Data? = FileManager.default.contents(atPath: resumeFile.path)
        if resumeData?.isEmpty == true { resumeData = nil }
        while true {
            let resumedThisAttempt = resumeData != nil
            do {
                let download = FileDownload(
                    destination: destination,
                    resumeFile: resumeFile,
                    wifiOnly: wifiOnly
                ) { bytesSoFar in
                    onBytes(bytesSoFar)
                }
                var url = useAlternate ? (alternateURL ?? sourceURL) : sourceURL
                #if DEBUG
                // Test hook: ModelScope's usual address refuses (404),
                // so the second address has to carry the download.
                if ProcessInfo.processInfo.environment["AIG_MS_BREAK_PRIMARY"] == "1",
                   source == .modelScope, !useAlternate,
                   let broken = URL(string: sourceURL.absoluteString + ".missing") {
                    url = broken
                }
                #endif
                let identifier = FileDownload.sessionIdentifier(for: url)
                ledger.note(TransferRecord(
                    identifier: identifier, url: url, repository: hfId, path: file.path,
                    size: expectedSize, sha256: expectedHash, etag: file.lfs?.oid ?? file.oid,
                    commit: commitHash, source: source.rawValue, startedAt: Date()
                ))
                handedOver.insert(identifier)
                try await download.run(url: url, resumeData: resumeData, timeout: 30)

                // Verify size when known: a truncated weights file would
                // otherwise surface later as a cryptic load failure.
                if expectedSize > 0 {
                    // Harmless `try?`: unreadable attributes count as the
                    // wrong size, which is thrown just below.
                    let written = (try? FileManager.default.attributesOfItem(atPath: destination.path))?[.size] as? Int64
                    if written != expectedSize {
                        Self.log.error("\(file.path, privacy: .public) arrived with \(written ?? -1) bytes, expected \(expectedSize)")
                        Self.remove(destination, what: "truncated file")
                        Self.remove(resumeFile, what: "resume data")
                        throw PrefetchError.sizeMismatch
                    }
                }
                // A built-in model's bytes must be exactly the pinned
                // ones, from either source. Not retried: a server that
                // serves the wrong file will serve it again.
                if !(await Self.matches(destination, sha256: expectedHash)) {
                    Self.remove(destination, what: "file that failed its checksum")
                    Self.remove(resumeFile, what: "resume data")
                    throw PrefetchError.checksumMismatch
                }
                // The file is complete; its resume data is stale now.
                Self.remove(resumeFile, what: "stale resume data")
                break
            } catch let error as PrefetchError where error.isChecksumMismatch {
                throw error
            } catch {
                // Park partial progress on disk before anything else, so
                // a kill between retries (or the cancel below) does not
                // lose it. Without new resume data the old blob is stale.
                let harvested = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                if let harvested {
                    resumeData = harvested
                    Self.park(harvested, at: resumeFile)
                }
                try Task.checkCancellation()
                if harvested == nil {
                    resumeData = nil
                    Self.remove(resumeFile, what: "stale resume data")
                }
                Self.log.notice("\(file.path, privacy: .public): attempt \(attempt + 1) failed (\(DownloadDiagnostics.shortReason(error), privacy: .public)), resume data \(harvested == nil ? "none" : "kept", privacy: .public)")
                // A full disk won't heal with retries, and neither will a
                // gated repository or a missing file (4xx).
                if MLXService.isOutOfSpace(error) { throw error }
                if let prefetchError = error as? PrefetchError,
                   case .downloadFailed(let status) = prefetchError,
                   (400..<500).contains(status) {
                    // Resume data carries the signed CDN address it was
                    // made from, and those expire (ModelScope's within a
                    // day). A refusal of a resumed transfer earns one
                    // fresh start before it counts as the file's answer;
                    // on ModelScope, so does a refusal at one address.
                    if alternateURL != nil, attempt < 3 {
                        useAlternate.toggle()
                    } else {
                        guard resumedThisAttempt, attempt < 3 else { throw error }
                    }
                }
                if let prefetchError = error as? PrefetchError, case .sizeMismatch = prefetchError,
                   alternateURL != nil {
                    useAlternate.toggle()
                }
                attempt += 1
                if attempt > 3 { throw error }
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }

        writeSidecarIfNeeded(for: file, commitHash: commitHash, metaDir: metaDir)

        // Clear any stale partial download the library may have left behind.
        // Harmless `try?`: the folder is only there when the library's own
        // downloader ran before, and without it there is nothing to clear.
        let parent = metaDir.appendingPathComponent(file.path).deletingLastPathComponent()
        if let leftovers = try? FileManager.default.contentsOfDirectory(atPath: parent.path) {
            let fileName = (file.path as NSString).lastPathComponent
            for name in leftovers where name.hasPrefix(fileName + ".") && name.hasSuffix(".incomplete") {
                Self.remove(parent.appendingPathComponent(name), what: "partial download left by the library")
            }
        }

    }

    /// Metadata sidecar (commitHash\netag\ntimestamp) so the library's loader
    /// - including its offline mode - recognizes the file as a verified
    /// download. Best-effort: absence only costs a quick re-check online.
    ///
    /// Written even without a commit hash: the library compares the hash
    /// first and, when it is empty, falls through to the etag, which is
    /// enough to accept the file. Skipping the sidecar when the repo-info
    /// call failed left installed models looking unverified, so every load
    /// re-listed the repository and failed outright offline.
    private func writeSidecarIfNeeded(for file: RepoFile, commitHash: String?, metaDir: URL) {
        let etag = file.lfs?.oid ?? file.oid ?? ""
        guard !etag.isEmpty else { return }
        let metaPath = metaDir.appendingPathComponent(file.path + ".metadata")
        guard !FileManager.default.fileExists(atPath: metaPath.path) else { return }
        let contents = "\(commitHash ?? "")\n\(etag)\n\(Date().timeIntervalSince1970)\n"
        do {
            try FileManager.default.createDirectory(
                at: metaPath.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try contents.write(to: metaPath, atomically: true, encoding: .utf8)
        } catch {
            // Not thrown: installed models load straight from their
            // folder, and only the library's fallback path reads this.
            Self.log.notice("Sidecar for \(file.path, privacy: .public) not written: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Transfer manifest and background-session teardown

    /// Adds to what is already listed: after a switch of source, transfers
    /// from both may still be alive in the system, and a delete must reach
    /// every one of them.
    private static func writeTransferManifest(urls: [URL], in repoDir: URL) {
        let manifest = repoDir.appendingPathComponent(transferManifestName)
        var strings = readTransferManifest(at: manifest)
        for url in urls.map(\.absoluteString) where !strings.contains(url) {
            strings.append(url)
        }
        do {
            try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
            try JSONEncoder().encode(strings).write(to: manifest, options: .atomic)
        } catch {
            // Without the manifest a later "Remove" cannot reach transfers
            // the system kept running, so it must not fail unseen. The
            // download itself fails on the same folder and tells the user.
            log.error("Transfer manifest for \(repoDir.lastPathComponent, privacy: .public) not written: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The URLs listed in a transfer manifest; empty when there is none.
    private static func readTransferManifest(at manifest: URL) -> [String] {
        guard let data = FileManager.default.contents(atPath: manifest.path) else { return [] }
        do {
            return try JSONDecoder().decode([String].self, from: data)
        } catch {
            log.error("Transfer manifest \(manifest.path, privacy: .public) unreadable: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// The Hugging Face file URLs planned for this model: what the library's
    /// own downloader (which only knows Hugging Face) fetches when the app
    /// hands a download to it.
    static func plannedLibraryURLs(for model: AIModel) -> [URL] {
        let planned = plannedTransferURLs(for: model).filter { $0.host()?.hasSuffix("huggingface.co") == true }
        if !planned.isEmpty { return planned }
        // Only ModelScope was tried so far: the pinned file list says what
        // the library would fetch from Hugging Face.
        guard let hfId = model.huggingFaceId,
              let pinned = BuiltInModelManifests.manifest(for: hfId) else { return [] }
        return pinned.files.compactMap { file in
            file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                .flatMap { Source.huggingFace.fileURL(repo: hfId, encodedPath: $0, revision: pinned.commit) }
        }
    }

    /// The file URLs the prefetcher planned for this model, from the manifest
    /// written at listing time. Empty when nothing was ever started.
    static func plannedTransferURLs(for model: AIModel) -> [URL] {
        guard let repoDir = ModelManager.shared.modelDirectory(for: model) else { return [] }
        let manifest = repoDir.appendingPathComponent(transferManifestName)
        return readTransferManifest(at: manifest).compactMap { URL(string: $0) }
    }

    /// Stop any transfer the system is still running for this model.
    ///
    /// A background session outlives the app: after a kill mid-download the
    /// daemon keeps going, and nothing in the process holds a handle to it.
    /// "Remove" on the storage screen used to delete the folder while the
    /// daemon carried on for hours and then parked the finished file. Each
    /// per-file session is reachable by its stable identifier, so recreate it
    /// and tear it down. Must run before the model directory is deleted: the
    /// manifest lives inside it.
    static func cancelBackgroundTransfers(for model: AIModel) {
        for url in plannedTransferURLs(for: model) {
            let identifier = FileDownload.sessionIdentifier(for: url)
            // A FileDownload in this process owns that identifier and its own
            // cancel path tears it down. Two live sessions with one identifier
            // is undefined behavior, and its continuation could hang forever.
            if FileDownload.isLive(identifier) { continue }
            let config = URLSessionConfiguration.background(withIdentifier: identifier)
            config.sessionSendsLaunchEvents = false
            URLSession(configuration: config).invalidateAndCancel()
        }
        // Nothing of this model is left to pick up at the next launch.
        if let hfId = model.huggingFaceId {
            TransferLedger.shared.removeAll(repository: hfId)
        }
    }

    // MARK: - Error helpers shared with MLXService

    /// A user-facing sentence for errors this prefetcher knows more about than
    /// `localizedDescription` says; nil when it has nothing specific to add.
    nonisolated static func friendlyMessage(for error: Error) -> String? {
        guard let prefetchError = error as? PrefetchError else { return nil }
        switch prefetchError {
        case .listingFailed(let status), .downloadFailed(let status):
            switch status {
            case 401, 403:
                return L10n.text("This model is gated or private and can't be downloaded.")
            case 429, 500...:
                return L10n.text("Hugging Face returned an error (\(status)). Try again later.")
            default:
                return nil
            }
        case .checksumMismatch:
            return L10n.text("A downloaded file didn't match the original, so it was deleted. Try the download again later.")
        case .allSourcesFailed(let summary):
            return L10n.text("Couldn't download the model from Hugging Face or ModelScope. Check your connection and try again.") + " (\(summary))"
        case .noFiles, .sizeMismatch:
            return nil
        }
    }

    // MARK: - Integrity

    /// Whether the file's SHA-256 is `sha256`; true when there is nothing to
    /// check against. Hashing gigabytes takes seconds, so it runs off the
    /// main actor.
    static func matches(_ file: URL, sha256 expected: String?) async -> Bool {
        guard let expected else { return true }
        let actual = await Task.detached(priority: .utility) {
            Self.fingerprint(of: file)
        }.value
        return actual == expected.lowercased()
    }

    /// The pinned files on disk in `directory` whose SHA-256 is not the
    /// pinned one. A pinned file that is not there is not counted: what is
    /// missing gets fetched, and checked, when it is needed.
    nonisolated static func mismatchedPinnedFiles(_ pinned: PinnedModelManifest, in directory: URL) -> [String] {
        pinned.files.compactMap { file in
            let url = directory.appendingPathComponent(file.path)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return fingerprint(of: url) == file.sha256.lowercased() ? nil : file.path
        }
    }

    /// Checks a built-in model's files on disk against its pinned manifest,
    /// off the main actor. A file that differs is deleted (so it is fetched
    /// again, from the pinned commit) and the check throws
    /// `checksumMismatch`: weights nobody tested are never loaded.
    nonisolated static func verifyPinnedFiles(_ pinned: PinnedModelManifest, in directory: URL) async throws {
        let mismatched = await Task.detached(priority: .utility) {
            mismatchedPinnedFiles(pinned, in: directory)
        }.value
        guard mismatched.isEmpty else {
            for path in mismatched {
                remove(directory.appendingPathComponent(path), what: "file that failed its checksum")
            }
            throw PrefetchError.checksumMismatch
        }
    }

    /// Lowercase hex SHA-256 of a file, read in 8 MB pieces so a 6 GB
    /// weights file never sits in memory.
    nonisolated static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        // Harmless `try?`: the handle was only read from, and it closes
        // itself when it goes away.
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let finished: Bool = try autoreleasepool {
                guard let chunk = try handle.read(upToCount: 8 << 20), !chunk.isEmpty else { return true }
                hasher.update(data: chunk)
                return false
            }
            if finished { break }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The file's SHA-256, or nil when it cannot be read. A file that cannot
    /// be read is treated as one that does not match (it is deleted and
    /// fetched again), but the two are different faults, and only the log
    /// can tell them apart afterwards.
    nonisolated static func fingerprint(of file: URL) -> String? {
        do {
            return try sha256(of: file)
        } catch {
            log.error("Could not read \(file.lastPathComponent, privacy: .public) for its checksum: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Whether an error means a file that should be on disk is not (Cocoa or
    /// POSIX flavor, including as an underlying error).
    nonisolated static func isMissingFileError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain
            && (ns.code == NSFileReadNoSuchFileError || ns.code == NSFileNoSuchFileError) {
            return true
        }
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOENT) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isMissingFileError(underlying)
        }
        return false
    }

    // MARK: - Repo listing model

    nonisolated private struct RepoFile: Decodable, Sendable {
        let type: String
        let path: String
        let size: Int64?
        let oid: String?
        let lfs: LFSInfo?

        struct LFSInfo: Decodable, Sendable {
            let oid: String?
            let size: Int64?
        }

        /// Real byte size (LFS entries report the pointer size in `size`).
        var actualSize: Int64 {
            lfs?.size ?? size ?? 0
        }
    }
}

// MARK: - Single-file download with byte progress

/// Bytes so far across the files of one model that download at the same
/// time: finished files plus each running file's own count.
nonisolated final class TransferTally: @unchecked Sendable {
    private let lock = NSLock()
    private var finished: Int64 = 0
    private var running: [String: Int64] = [:]
    private let total: Int64
    private let report: @Sendable (Int64, Int64) -> Void

    init(total: Int64, report: @escaping @Sendable (Int64, Int64) -> Void) {
        self.total = total
        self.report = report
    }

    func update(_ path: String, bytes: Int64) {
        lock.lock()
        running[path] = bytes
        let sum = finished + running.values.reduce(0, +)
        lock.unlock()
        report(sum, total)
    }

    func finish(_ path: String, bytes: Int64) {
        lock.lock()
        running[path] = nil
        finished += bytes
        let sum = finished + running.values.reduce(0, +)
        lock.unlock()
        report(sum, total)
    }
}

/// Downloads one file with URLSessionDownloadTask, reporting byte progress.
/// One instance per file; the session is torn down when the transfer ends.
/// All mutable state is lock-protected: the caller's task, the delegate
/// queue, and the cancellation handler all touch it.
///
/// `nonisolated`: URLSession calls the delegate on its own queue, so nothing
/// here may assume the main actor.
nonisolated final class FileDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let wifiOnly: Bool
    private let onBytes: @Sendable (Int64) -> Void

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    /// The transfer, kept so a cancel can ask it for resume data. Nil until
    /// `getAllTasks` has created or adopted it.
    private var task: URLSessionDownloadTask?
    private var ownedIdentifier: String?
    private var cancelled = false
    /// Set once the transfer completed or the session was invalidated. The
    /// `getAllTasks` reply can arrive after both - a transfer the system
    /// finished while the app was dead is delivered the instant the session
    /// exists - and creating a task on an invalidated session is an
    /// uncatchable NSException.
    private var finished = false
    private var moveError: Error?
    // Touched only on the serial delegate queue.
    private var lastReport = Date.distantPast
    private var notedRedirect: URL?

    /// Identifiers of background sessions a `FileDownload` in this process
    /// currently owns, so a delete never opens a second session on one of
    /// them (see `ModelPrefetcher.cancelBackgroundTransfers`).
    private static let liveLock = NSLock()
    nonisolated(unsafe) private static var liveIdentifiers = Set<String>()

    static func isLive(_ identifier: String) -> Bool {
        liveLock.lock()
        defer { liveLock.unlock() }
        return liveIdentifiers.contains(identifier)
    }

    private static func setLive(_ identifier: String, _ live: Bool) {
        liveLock.lock()
        if live { liveIdentifiers.insert(identifier) } else { liveIdentifiers.remove(identifier) }
        liveLock.unlock()
    }

    /// Where resume data for `destination` waits between attempts and
    /// between app launches.
    static func resumeDataFile(for destination: URL) -> URL {
        destination.appendingPathExtension("resume")
    }

    /// Per source: resume data names the URL it was made from, so a
    /// ModelScope transfer must never pick up a Hugging Face blob or the
    /// reverse. Hugging Face keeps the original name, so transfers parked by
    /// an older version still resume.
    static func resumeDataFile(for destination: URL, source: ModelPrefetcher.Source) -> URL {
        switch source {
        case .huggingFace: resumeDataFile(for: destination)
        case .modelScope: destination.appendingPathExtension("msresume")
        }
    }

    private let resumeFile: URL

    init(
        destination: URL,
        resumeFile: URL? = nil,
        wifiOnly: Bool,
        onBytes: @escaping @Sendable (Int64) -> Void
    ) {
        self.destination = destination
        self.resumeFile = resumeFile ?? Self.resumeDataFile(for: destination)
        self.wifiOnly = wifiOnly
        self.onBytes = onBytes
    }

    func run(url: URL, resumeData: Data?, timeout: TimeInterval) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                // A background session, so a multi-gigabyte model keeps
                // downloading when the user locks the phone or switches apps.
                // With a default session the download simply stops, which is
                // the app's very first experience for most new users.
                // One stable identifier per URL, rather than a fresh UUID
                // per attempt. A background session outlives the app: if
                // the app is killed mid-transfer (memory pressure while it
                // sits suspended behind another app, say), the system keeps
                // downloading. With a random identifier nothing ever
                // reconnected to that transfer, and the next launch started
                // the 1.8 GB weights file again from zero.
                let identifier = Self.sessionIdentifier(for: url)
                let config = URLSessionConfiguration.background(withIdentifier: identifier)
                // The system wakes the app, or starts it again in the
                // background, when this file is done: a model that
                // finishes while the app is not running is moved into
                // place then (see `AppDelegate` and `TransferLedger`)
                // instead of waiting for the user to tap Download again.
                config.sessionSendsLaunchEvents = true
                config.isDiscretionary = false
                config.timeoutIntervalForRequest = timeout
                // Multi-gigabyte downloads shouldn't eat a cellular plan.
                config.allowsCellularAccess = !wifiOnly
                config.allowsExpensiveNetworkAccess = !wifiOnly
                // Low Data Mode is for what apps do on their own; this is a
                // download the user asked for, as a tap on Get in the App
                // Store is. Refusing it left the bar frozen at 0% with no
                // reason given.
                config.allowsConstrainedNetworkAccess = true
                config.waitsForConnectivity = true
                config.timeoutIntervalForResource = 60 * 60 * 6

                let queue = OperationQueue()
                queue.maxConcurrentOperationCount = 1

                let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
                Self.setLive(identifier, true)

                lock.lock()
                self.ownedIdentifier = identifier
                if cancelled {
                    lock.unlock()
                    session.invalidateAndCancel()
                    cont.resume(throwing: CancellationError())
                    return
                }
                self.continuation = cont
                self.session = session
                lock.unlock()

                // Adopt a transfer the system is still running for this
                // URL from a previous life of the app; otherwise start one.
                // A transfer that finished while the app was gone delivers
                // its `didFinishDownloadingTo` on this session by itself.
                session.getAllTasks { [self] tasks in
                    // Held to the end: a cancel that lands in between must
                    // either see the task (and cancel it) or be seen here
                    // (and create none). Nothing below calls back into the
                    // delegate synchronously, so holding it is safe.
                    lock.lock()
                    defer { lock.unlock() }
                    guard !cancelled, !finished, let session = self.session else { return }

                    let task: URLSessionDownloadTask
                    if let existing = tasks.compactMap({ $0 as? URLSessionDownloadTask }).first(where: {
                        $0.originalRequest?.url == url || $0.currentRequest?.url == url
                    }) {
                        // Taken over, not asked for again: the request it
                        // belongs to is in the Privacy Center's record from
                        // the launch that made it. (Noting it here listed
                        // one download three times after two relaunches.)
                        task = existing
                    } else {
                        // Background sessions ignore protocolClasses, so
                        // the audit log has to be told about this request
                        // explicitly.
                        NetworkAudit.note(url)
                        if let resumeData {
                            task = session.downloadTask(withResumeData: resumeData)
                        } else {
                            task = session.downloadTask(with: url)
                        }
                    }
                    self.task = task
                    task.resume()
                }
            }
        } onCancel: {
            lock.lock()
            cancelled = true
            let task = self.task
            let session = self.session
            lock.unlock()
            if let task {
                // Keep the bytes. `invalidateAndCancel()` here threw away the
                // system's temp file, so a Stop, a model switch or opening
                // another chat at 1.7 GB of 1.8 restarted from zero while
                // the banner promised the opposite. The task completes with
                // NSURLErrorCancelled and `didCompleteWithError` tears the
                // session down.
                let resumeFile = self.resumeFile
                task.cancel(byProducingResumeData: { data in
                    guard let data else { return }
                    ModelPrefetcher.park(data, at: resumeFile)
                })
            } else {
                // No task yet: `getAllTasks` sees `cancelled` and creates
                // none; `didBecomeInvalidWithError` settles the wait.
                session?.invalidateAndCancel()
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        // Throttle UI updates to ~4 per second.
        let now = Date()
        if now.timeIntervalSince(lastReport) >= 0.25 {
            lastReport = now
            onBytes(totalBytesWritten)
        }
    }

    /// The bytes come from the CDN host the redirect names (`cdn-lfs*.hf.co`,
    /// `cas-bridge.xethub.hf.co`), not from huggingface.co, and the Privacy
    /// Center should list the host that actually served them. Background
    /// sessions follow redirects on their own and do not deliver this call;
    /// for them `didCompleteWithError` notes the final URL instead.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let url = request.url, url != notedRedirect {
            notedRedirect = url
            NetworkAudit.note(url, method: request.httpMethod ?? "GET")
        }
        completionHandler(request)
    }

    private func noteRedirectTarget(of task: URLSessionTask) {
        guard let final = task.currentRequest?.url ?? task.response?.url,
              let original = task.originalRequest?.url,
              final != original, final != notedRedirect else { return }
        notedRedirect = final
        NetworkAudit.note(final)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode,
               !(200..<300).contains(status) {
                throw PrefetchError.downloadFailed(status: status)
            }
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            lock.lock()
            moveError = error
            lock.unlock()
        }
    }

    /// The session was torn down with the wait still pending - which can
    /// happen if cancellation lands before a task exists. Nothing else
    /// would ever resume the continuation.
    func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
        lock.lock()
        let cont = continuation
        continuation = nil
        finished = true
        self.session = nil
        self.task = nil
        let identifier = ownedIdentifier
        lock.unlock()
        if let identifier { Self.setLive(identifier, false) }
        cont?.resume(throwing: error ?? CancellationError())
    }

    /// Every event the system had queued for this session while the app
    /// was suspended or gone has been delivered, the finished file
    /// included. The app delegate, which holds iOS's completion handler,
    /// is told; it calls the handler once the file has also been checked
    /// (`AppDelegate`), because the system suspends the app again as soon
    /// as the handler is called.
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let identifier = session.configuration.identifier else { return }
        BackgroundSessionEvents.markDelivered(identifier: identifier)
    }

    /// Stable per-URL identifier of the background session that transfers
    /// it. Internal so `ModelPrefetcher.cancelBackgroundTransfers` can
    /// reach a session no `FileDownload` holds any more.
    static func sessionIdentifier(for url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return "com.aigoodbye.modeldownload." + hex
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        noteRedirectTarget(of: task)
        // The Privacy Center lists each request with its size. What this
        // transfer brought in, which after a resume is the rest of the
        // file, not all of it.
        if error == nil, let asked = task.originalRequest?.url {
            NetworkAudit.noteReceived(task.countOfBytesReceived, from: asked)
        }
        // Park resume data before anyone observes completion, so it is on
        // disk by the time the caller decides what to do next.
        if let error,
           let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            ModelPrefetcher.park(data, at: resumeFile)
        }

        lock.lock()
        let cont = continuation
        continuation = nil
        finished = true
        self.session = nil
        self.task = nil
        let moveError = self.moveError
        lock.unlock()

        // This session carries one file, so its one task ending is all its
        // events delivered; said here as well, because the session is torn
        // down on the next line and may never get to say it itself.
        if let identifier = session.configuration.identifier {
            BackgroundSessionEvents.markDelivered(identifier: identifier)
        }

        // Cancel, not finish: this session exists for one file. If a
        // transfer completed by the system while the app was away was
        // delivered here alongside a fresh task for the same URL, the fresh
        // one must not go on downloading a second copy in the background.
        session.invalidateAndCancel()

        if let error {
            cont?.resume(throwing: error)
        } else if let moveError {
            cont?.resume(throwing: moveError)
        } else {
            cont?.resume(returning: ())
        }
    }
}
