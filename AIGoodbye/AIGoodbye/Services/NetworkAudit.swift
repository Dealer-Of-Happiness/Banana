//
//  NetworkAudit.swift
//  AIGoodbye
//
//  An honest, verifiable record of every network request this app makes.
//
//  A logging URLProtocol is registered at launch. `canInit` is called by
//  URLSession for every outgoing request; we record it and return false, so
//  the request proceeds normally and nothing is intercepted or modified.
//  That gives the user a real audit trail instead of a marketing promise:
//  if the app ever phoned home, it would show up here.
//
//  The record is kept on the device across launches (90 days of it), so
//  the Privacy Center can say something that can be checked: what left
//  this device in the last 30 days, request by request, with when, where
//  to, what for and how much. Until 3.6 the list lived in memory and was
//  empty again after every launch, which made "No network requests this
//  session" true and worth very little.
//

import Foundation
import Combine
import os

nonisolated struct NetworkEvent: Identifiable, Equatable, Codable, Sendable {
    /// What a request was, for the summary at the top of the Privacy Center.
    nonisolated enum Kind: String, Codable, Sendable {
        /// A model's files, or the listing that goes with fetching them.
        case modelDownload
        /// The few kilobytes that describe a model the user typed in.
        case modelCheck
        /// The lookup the user switched on: a Wikipedia search, or a link
        /// they sent. The only kind that carries words of theirs.
        case onlineLookup
        /// A session with another of the user's own devices on the local
        /// network (`DeviceLink`): a model on one answering for the other.
        /// The question and the answer travel, encrypted, and none of it
        /// goes to the internet.
        case deviceLink
        /// Anything the app cannot explain. There should never be one.
        case other
    }

    var id = UUID()
    let host: String
    let path: String
    let date: Date
    let method: String
    /// Human explanation of what this request was for. Decided when the
    /// request is made, because the same path means different things then:
    /// a file listing is part of a download in progress, or a check of a
    /// model the user typed in.
    let purpose: String
    var kind: Kind = .other
    /// About how many bytes the request itself carried out: its address,
    /// its headers and its body. Small for everything this app sends.
    var bytesSent: Int64?
    /// How many bytes came back, where the app learns it.
    var bytesReceived: Int64?

    /// - Parameter downloadingRepo: the Hugging Face repository a model
    ///   download is fetching right now, if any.
    nonisolated static func purpose(host: String, path: String, downloadingRepo: String?) -> String {
        classify(host: host, path: path, downloadingRepo: downloadingRepo).purpose
    }

    nonisolated static func classify(host: String, path: String, downloadingRepo: String?) -> (purpose: String, kind: Kind) {
        // ModelScope serves the same model files where Hugging Face is
        // blocked (see `ModelPrefetcher.Source`); its CDN is
        // cdn-lfs-cn-*.modelscope.cn.
        let isModelHost = host.contains("huggingface") || host.contains("hf.co")
            || host == "modelscope.cn" || host.hasSuffix(".modelscope.cn")
        guard isModelHost else {
            return (L10n.text("Other"), .other)
        }
        let lowered = path.lowercased()
        let isListing = lowered.contains("/api/models/")
        // Part of a download: the downloader lists the repository's files
        // before fetching them, and fetches config.json like any file. Both
        // used to be logged as "checking a model you asked to add".
        if let repo = downloadingRepo?.lowercased(), lowered.contains("/\(repo)") {
            return (isListing
                ? L10n.text("Listing model files")
                : L10n.text("Downloading AI model files"), .modelDownload)
        }
        // Checking a model the user typed in is a few kilobytes of JSON,
        // not a download; the log should say which one this was.
        if isListing || lowered.hasSuffix("config.json") {
            return (L10n.text("Checking a model you asked to add"), .modelCheck)
        }
        return (L10n.text("Downloading AI model files"), .modelDownload)
    }
}

// MARK: - What the record adds up to

/// The sentence at the top of the Privacy Center, worked out from the
/// record and never claimed beyond it.
nonisolated enum PrivacyVerdict: Equatable, Sendable {
    /// No request at all in the window.
    case nothingLeft
    /// Only model downloads and model checks: nothing of the user's.
    case onlyModels(requests: Int)
    /// The online lookup was used. `lookups` requests carried search words
    /// or a link; `models` others fetched models.
    case lookups(lookups: Int, models: Int)
    /// No lookups, but sessions between the user's own devices on the
    /// local network. `models` other requests fetched models.
    case ownDevices(sessions: Int, models: Int)
    /// A request the app cannot explain is in the record.
    case unexplained(requests: Int)

    static let windowDays = 30

    struct Summary: Equatable, Sendable {
        var verdict: PrivacyVerdict
        /// The days the sentence can speak for: 30, or fewer when the
        /// record is younger than that.
        var days: Int
        /// The record began less than 30 days ago, so the sentence names
        /// the day it began instead of "the last 30 days".
        var since: Date?
        /// Sessions with the user's own devices in those days, whatever
        /// the verdict: next to an online lookup they are not the
        /// verdict, and the sentence still names them.
        var linkSessions: Int = 0
    }

    /// - Parameter recordStart: when this device began keeping the record.
    static func summary(events: [NetworkEvent], recordStart: Date, now: Date) -> Summary {
        let window = TimeInterval(windowDays * 24 * 60 * 60)
        let recent = events.filter { now.timeIntervalSince($0.date) < window && $0.date <= now }
        let age = now.timeIntervalSince(recordStart)
        let coversWindow = age >= window
        let days = coversWindow ? windowDays : max(0, Int(age / (24 * 60 * 60)))

        let unexplained = recent.filter { $0.kind == .other }.count
        let lookups = recent.filter { $0.kind == .onlineLookup }.count
        let models = recent.filter { $0.kind == .modelDownload || $0.kind == .modelCheck }.count
        let linkSessions = recent.filter { $0.kind == .deviceLink }.count
        let verdict: PrivacyVerdict
        if unexplained > 0 {
            verdict = .unexplained(requests: unexplained)
        } else if lookups > 0 {
            verdict = .lookups(lookups: lookups, models: models)
        } else if linkSessions > 0 {
            // Said, not folded into "nothing has left this device": a
            // question did leave it, for the user's own Mac.
            verdict = .ownDevices(sessions: linkSessions, models: models)
        } else if models > 0 {
            verdict = .onlyModels(requests: models)
        } else {
            verdict = .nothingLeft
        }
        return Summary(verdict: verdict, days: days, since: coversWindow ? nil : recordStart, linkSessions: linkSessions)
    }
}

// MARK: - The record

@MainActor
final class NetworkAudit: ObservableObject {
    static let shared = NetworkAudit(file: isHostingUnitTests ? nil : NetworkAudit.defaultFile, defaults: .standard)

    /// The unit tests run inside the app, and some of them make requests
    /// to a stand-in transport (31 "lookups" at example.org in one run).
    /// Those are no part of this device's record: written to disk, they
    /// turned the Privacy Center's headline on the test Simulator into
    /// "31 online lookup requests" for an app nobody had used.
    private static var isHostingUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Newest first.
    @Published private(set) var events: [NetworkEvent] = []
    /// Count since install, so the number survives log trimming.
    @Published private(set) var totalCount: Int
    /// When this device began keeping the record on disk. Before that
    /// (an update from 3.6 or earlier) only `totalCount` is known.
    let recordStart: Date
    /// The repository a model load is fetching, set by `MLXService` for the
    /// length of the load, so its requests are labelled as a download.
    var downloadingRepo: String?

    private static let countKey = "network_audit_total"
    private static let startKey = "network_audit_record_start"
    /// A model download alone is a listing and a handful of files, twice
    /// with their CDN redirects; 500 holds months of ordinary use.
    nonisolated static let maxEvents = 500
    nonisolated static let keepSeconds: TimeInterval = 90 * 24 * 60 * 60

    private static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "NetworkAudit")

    private let file: URL?
    private let defaults: UserDefaults
    private var saveTask: Task<Void, Never>?

    /// - Parameter file: where the record is kept; nil keeps it in memory
    ///   only (tests).
    init(file: URL?, defaults: UserDefaults, now: Date = Date()) {
        self.file = file
        self.defaults = defaults
        totalCount = defaults.integer(forKey: Self.countKey)
        if let stored = defaults.object(forKey: Self.startKey) as? Date {
            recordStart = stored
        } else {
            recordStart = now
            defaults.set(now, forKey: Self.startKey)
        }
        events = Self.trimmed(Self.load(from: file), now: now)
    }

    /// In Application Support, and left out of backups: a restored phone
    /// starts its own record rather than showing another device's.
    static var defaultFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AiGoodbyePrivacy", isDirectory: true)
            .appendingPathComponent("network-log.json")
    }

    /// Install the observer. Safe to call once at launch.
    static func begin() {
        URLProtocol.registerClass(LoggingURLProtocol.self)
    }

    /// Add the observer to a session configuration the app creates itself.
    /// A globally registered URLProtocol is only consulted by the shared
    /// session, so every configuration we build must opt in explicitly.
    nonisolated static func observe(_ configuration: URLSessionConfiguration) {
        var classes = configuration.protocolClasses ?? []
        classes.insert(LoggingURLProtocol.self, at: 0)
        configuration.protocolClasses = classes
    }

    /// Log a request we are about to make on a session that a URLProtocol
    /// cannot observe. Background sessions ignore `protocolClasses` entirely,
    /// and model downloads run on one - so without this the single most
    /// important entry would be missing from the log the Privacy Center
    /// presents as complete.
    nonisolated static func note(_ url: URL, method: String = "GET") {
        Task { @MainActor in
            var request = URLRequest(url: url)
            request.httpMethod = method
            shared.record(request)
        }
    }

    /// Log the files the library's own downloader is about to fetch.
    ///
    /// swift-transformers transfers file bodies on a private `URLSession` of
    /// its own, which neither the registered URLProtocol nor `note(_:)` sees.
    /// Whenever the app hands a download to it, call this with the file URLs
    /// first, or the Privacy Center shows "No network requests" while
    /// gigabytes move - the opposite of what the screen promises.
    nonisolated static func noteLibraryDownload(files: [URL]) {
        guard !files.isEmpty else { return }
        Task { @MainActor in
            for url in files {
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                shared.record(request)
            }
        }
    }

    /// Say how much came back for a request already in the log. Called
    /// where the app learns it: when a model file has landed, when a
    /// listing or a looked-up page has been read.
    nonisolated static func noteReceived(_ bytes: Int64, from url: URL) {
        Task { @MainActor in shared.setReceived(bytes, for: url) }
    }

    /// Say on a request what it is for and what it carries, for the log.
    ///
    /// The online lookup the user can switch on (`OnlineLookup`,
    /// `LinkReader`) talks to hosts the app cannot know in advance (the
    /// site of a link) and sends words the user should be able to read
    /// back (what was searched for). Neither can be told from the host
    /// and path alone, so the request states it. The note travels with the
    /// request inside the app only; it is not a header and never leaves
    /// the device.
    ///
    /// - Parameter withholdingPath: for a lookup made from a private chat.
    ///   The log is a file, and a private chat leaves nothing in a file:
    ///   the request is listed (something went to this host, now), but
    ///   not what was asked for, which is in the address after the host
    ///   ("/wiki/..."). `purpose` must not say it either
    ///   (`privateLookupPurpose`).
    nonisolated static func describe(_ request: inout URLRequest, as purpose: String, withholdingPath: Bool = false) {
        guard let marked = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return }
        URLProtocol.setProperty(purpose, forKey: statedPurposeKey, in: marked)
        if withholdingPath { URLProtocol.setProperty(true, forKey: withheldPathKey, in: marked) }
        request = marked as URLRequest
    }

    /// What the log says about a lookup made from a private chat.
    nonisolated static var privateLookupPurpose: String {
        L10n.text("Online lookup from a private chat. What was looked up is not kept.")
    }

    nonisolated private static let withheldPathKey = "AIGoodbyeWithheldPath"

    /// What `describe` said about a request, if anything.
    nonisolated static func statedPurpose(of request: URLRequest) -> String? {
        URLProtocol.property(forKey: statedPurposeKey, in: request) as? String
    }

    nonisolated private static let statedPurposeKey = "AIGoodbyeStatedPurpose"

    /// About what a request carries out of the device: the request line,
    /// its headers and its body. The system adds a few headers of its own
    /// (the app's name and version, accepted encodings) that are not
    /// visible here, so this is a floor, and the screen says "about".
    nonisolated static func approximateBytesSent(_ request: URLRequest) -> Int64 {
        var bytes = (request.httpMethod ?? "GET").utf8.count + 1
        bytes += request.url?.absoluteString.utf8.count ?? 0
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            bytes += name.utf8.count + value.utf8.count + 4
        }
        bytes += request.httpBody?.count ?? 0
        return Int64(bytes)
    }

    func record(_ request: URLRequest, now: Date = Date()) {
        guard let url = request.url, let host = url.host() else { return }
        // From a private chat: the host, and nothing of the address
        // after it (`describe`).
        let withheld = URLProtocol.property(forKey: Self.withheldPathKey, in: request) as? Bool ?? false
        let path = withheld || url.path().isEmpty ? "/" : url.path()
        // Only the online lookup states its purpose, and only it carries
        // anything the user wrote.
        let stated = Self.statedPurpose(of: request)
        let classified = NetworkEvent.classify(host: host, path: path, downloadingRepo: downloadingRepo)
        let event = NetworkEvent(
            host: host,
            path: path,
            date: now,
            method: request.httpMethod ?? "GET",
            purpose: stated ?? classified.purpose,
            kind: stated != nil ? .onlineLookup : classified.kind,
            bytesSent: Self.approximateBytesSent(request)
        )
        events.insert(event, at: 0)
        events = Self.trimmed(events, now: now)
        totalCount += 1
        defaults.set(totalCount, forKey: Self.countKey)
        scheduleSave()
    }

    /// A session with another of the user's own devices began (see
    /// `DeviceLink`). Kept in the same record as the internet requests
    /// and marked as what it is: the local network, between the user's
    /// own devices. Returns the entry's id, for the sizes that follow.
    @discardableResult
    func recordLinkSession(peerName: String, serving: Bool, now: Date = Date()) -> UUID {
        let event = NetworkEvent(
            host: peerName.isEmpty ? L10n.text("Your other device") : peerName,
            path: "/",
            date: now,
            method: "LINK",
            purpose: serving
                ? L10n.text("Your local network: a model on this device answered for your other device. The questions and the answers travelled, encrypted.")
                : L10n.text("Your local network: a model on your other device answered for this one. The questions and the answers travelled, encrypted."),
            kind: .deviceLink,
            bytesSent: 0,
            bytesReceived: 0
        )
        events.insert(event, at: 0)
        events = Self.trimmed(events, now: now)
        totalCount += 1
        defaults.set(totalCount, forKey: Self.countKey)
        scheduleSave()
        return event.id
    }

    /// How much a link session has carried so far, both ways.
    func updateLinkSession(_ id: UUID, sent: Int64, received: Int64) {
        guard let index = events.firstIndex(where: { $0.id == id }) else { return }
        events[index].bytesSent = sent
        events[index].bytesReceived = received
        scheduleSave()
    }

    /// The newest request to `url` that has no size yet gets one.
    func setReceived(_ bytes: Int64, for url: URL) {
        guard let host = url.host() else { return }
        let path = url.path().isEmpty ? "/" : url.path()
        guard let index = events.firstIndex(where: {
            $0.host == host && $0.path == path && $0.bytesReceived == nil
        }) else { return }
        events[index].bytesReceived = bytes
        scheduleSave()
    }

    /// Empties the list on screen and on disk. The count since install
    /// stays: clearing the list must not be a way to make it say "nothing".
    func clearLog() {
        events.removeAll()
        scheduleSave()
    }

    // MARK: Storage

    nonisolated static func trimmed(_ events: [NetworkEvent], now: Date) -> [NetworkEvent] {
        var kept = events.filter { now.timeIntervalSince($0.date) < keepSeconds }
        if kept.count > maxEvents { kept.removeLast(kept.count - maxEvents) }
        return kept
    }

    private static func load(from file: URL?) -> [NetworkEvent] {
        guard let file, let data = FileManager.default.contents(atPath: file.path) else { return [] }
        do {
            return try JSONDecoder().decode([NetworkEvent].self, from: data)
        } catch {
            // The record starts again rather than showing nothing forever;
            // the count since install is kept apart and still stands.
            log.error("Network record unreadable, starting a new one: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// A moment after the last change, so a download's burst of requests
    /// is one write.
    private func scheduleSave() {
        guard file != nil else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            // Harmless `try?`: a cancelled wait means a newer save is due.
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes the record at once. Also called when the app leaves the
    /// foreground, where a pending write might never get its turn.
    func saveNow() {
        guard let file else { return }
        saveTask?.cancel()
        saveTask = nil
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try JSONEncoder().encode(events).write(to: file, options: .atomic)
            ConversationManager.excludeFromBackup(file.deletingLastPathComponent())
        } catch {
            Self.log.error("Network record not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Observes requests without handling them. Returning false from `canInit`
/// means URLSession continues exactly as it would have; this class never
/// sees the response body and never modifies traffic.
final class LoggingURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        Task { @MainActor in
            NetworkAudit.shared.record(request)
        }
        return false
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}
