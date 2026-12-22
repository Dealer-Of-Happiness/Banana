//
//  RecordingStore.swift
//  AIGoodbye
//
//  Private recordings: meetings, lectures, appointments and interviews,
//  transcribed and summarized entirely on this device.
//
//  This is the feature people who legally cannot use cloud transcription
//  have been waiting for - therapists, lawyers, doctors, journalists - so
//  the audio and the transcript must never leave the device, and deleting
//  one must really delete everything, including any copy the user pushed
//  into the Knowledge Library.
//
//  Nothing here fails quietly. Every file operation that can go wrong is
//  logged (never with a title or a word of a transcript), and whatever the
//  user has to know about is published: `problem` for the library as a
//  whole, a `Bool` from every mutation, `Recording.issue` for one recording.
//

import Foundation
import Combine
import os

/// The recorder's log. File names in it are UUIDs; titles, transcripts and
/// summaries are never written to it.
nonisolated enum RecorderLog {
    static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Recorder")
}

/// A stretch of speech and where it sits in the audio, for subtitles and
/// for jumping to a passage.
nonisolated struct TranscriptSegment: Codable, Equatable, Sendable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String
}

struct Recording: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var createdAt: Date = Date()
    var duration: TimeInterval
    var transcript: String
    var summary: String?
    /// File name inside the recordings directory, when the audio was kept.
    var audioFileName: String?
    /// Language the speech was recognized in.
    var languageCode: String
    /// Set when the transcript was copied into the Knowledge Library, so
    /// deleting the recording can delete that copy too.
    var libraryDocumentId: UUID?
    /// The transcript in timed pieces, when the speech engine reported word
    /// times (recordings made before 4.0, and the older recognizer, have
    /// none; their subtitles are spread evenly over the length instead).
    var segments: [TranscriptSegment]? = nil
    /// What went wrong with this recording, as `Issue.rawValue`. A string
    /// and not the enum itself: a value written by a later version must not
    /// make an older one refuse to read the whole recording.
    var issueCode: String? = nil
}

extension Recording {
    /// Something about a recording the user can still put right.
    enum Issue: String, Sendable {
        /// Sound was recorded but no words came out of it. The audio was
        /// kept whatever the preference said, and can be transcribed again.
        case transcriptionFailed
        /// Recognition stopped partway through. The transcript ends early;
        /// the audio has the rest.
        case transcriptionIncomplete
    }

    var issue: Issue? {
        get { issueCode.flatMap(Issue.init(rawValue:)) }
        set { issueCode = newValue?.rawValue }
    }

    /// A length for VoiceOver: "1 minute, 23 seconds", in the app's language.
    /// The on-screen "1:23" is read as a time of day.
    static func spokenDuration(_ seconds: TimeInterval) -> String {
        let whole = Int(max(seconds, 0).rounded())
        return Duration.seconds(whole).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(L10n.locale)
        )
    }
}

/// A recording in progress, written to disk every few seconds.
///
/// Without this, a crash, a jetsam kill or a force-quit at minute 179 of a
/// three-hour meeting lost every word: the transcript lived only in memory,
/// and the orphan sweep deleted the half-written audio on the next launch
/// before anyone could look at it.
nonisolated struct RecordingCheckpoint: Codable, Equatable {
    var id: UUID
    var startedAt: Date
    var transcript: String
    var duration: TimeInterval
    var audioFileName: String?
    var languageCode: String
    /// Whether the user asked to keep the audio. Audio is always captured as
    /// insurance and a normal finish deletes it when the transcript came out
    /// and the toggle was off; recovery honours the same choice. Optional so
    /// checkpoints written before this field existed still decode (treated
    /// as "keep", the safe direction).
    var keepAudio: Bool? = nil
    /// The timed pieces of the transcript so far (4.0).
    var segments: [TranscriptSegment]? = nil
    /// Recognition had already stopped when this snapshot was written.
    var transcriptionStopped: Bool? = nil
}

@MainActor
final class RecordingStore: ObservableObject {
    static let shared = RecordingStore()

    /// What is wrong with the library as a whole.
    enum Problem: Equatable {
        /// The library file is there but cannot be read (the device was
        /// locked when the app started, or the file is damaged). Nothing is
        /// shown and nothing is saved: overwriting it would destroy it.
        case unreadable
        /// The last change could not be written. What is on screen is what
        /// is on disk; the change was undone.
        case saveFailed
    }

    @Published private(set) var recordings: [Recording] = []
    /// A recording that was in progress when the app last stopped running.
    @Published private(set) var pendingCheckpoint: RecordingCheckpoint?
    @Published private(set) var problem: Problem?
    /// `problem` in words, for an alert or a banner.
    @Published private(set) var storageError: String?
    /// Recordings in the library file that could not be read at the last
    /// load. The readable ones are shown; the file as it was is kept next
    /// to the library (`recordings.damaged-...json`).
    @Published private(set) var unreadableCount = 0

    /// Keep the audio file after transcribing (off by default: the
    /// transcript is usually what matters, and audio is large and sensitive).
    @Published var keepsAudio: Bool {
        didSet { defaults.set(keepsAudio, forKey: Self.keepAudioKey) }
    }

    /// Names, jargon and product words the recognizer wouldn't otherwise
    /// know. Getting a colleague's name wrong is the error people notice
    /// most in a meeting transcript, and this is the only lever for it.
    @Published var customVocabulary: [String] {
        didSet { defaults.set(customVocabulary, forKey: Self.vocabularyKey) }
    }

    private static let keepAudioKey = "recordings_keep_audio"
    /// Also read by voice conversations and the translator (`NameHints`).
    nonisolated static let vocabularyKey = "recordings_custom_vocabulary"

    /// Where this store keeps its files. The app's own store uses
    /// `RecordingStore.directory`; tests give each store a folder of its own.
    let root: URL
    private let defaults: UserDefaults
    /// Removes the Knowledge Library's copy of a transcript.
    private let removeLibraryDocument: @MainActor (UUID) -> Void
    /// Writes the library file and the checkpoint. Replaced in tests to
    /// stand in for a full disk.
    var writeFile: (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private var loadFailed = false
    /// The checkpoint file is there but could not be read (yet). Until it
    /// can, no audio is swept: one of those files is the interrupted
    /// recording's.
    private var checkpointUnreadable = false
    private var didSweep = false
    private var log: Logger { RecorderLog.log }

    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AiGoodbyeRecordings", isDirectory: true)
    }()

    private var indexURL: URL { root.appendingPathComponent("recordings.json") }
    private var checkpointURL: URL { root.appendingPathComponent("in-progress.json") }

    /// Audio the recorder writes: `.aac` while capturing (see
    /// `RecordingAudio`), `.m4a` once finished, and `.m4a` from every
    /// version before 4.0.
    private static let audioExtensions: Set<String> = ["m4a", "aac"]

    private convenience init() {
        self.init(directory: Self.directory, defaults: .standard) { documentId in
            if let document = KnowledgeLibrary.shared.documents.first(where: { $0.id == documentId }) {
                KnowledgeLibrary.shared.delete(document)
            }
        }
    }

    init(directory: URL, defaults: UserDefaults, removeLibraryDocument: @escaping @MainActor (UUID) -> Void = { _ in }) {
        root = directory
        self.defaults = defaults
        self.removeLibraryDocument = removeLibraryDocument
        keepsAudio = defaults.bool(forKey: Self.keepAudioKey)
        customVocabulary = defaults.stringArray(forKey: Self.vocabularyKey) ?? []
        prepareDirectory()
        load()
        loadCheckpoint()
        sweepOrphanedAudio()
        finishRewrappingAudio()
    }

    static func audioURL(named name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    /// A file of this store (the same as `audioURL(named:)` for the app's own).
    func fileURL(named name: String) -> URL {
        root.appendingPathComponent(name)
    }

    private func prepareDirectory() {
        let manager = FileManager.default
        if !manager.fileExists(atPath: root.path) {
            do {
                try manager.createDirectory(at: root, withIntermediateDirectories: true)
            } catch {
                log.error("Could not create the recordings folder: \(error.localizedDescription, privacy: .public)")
            }
        }
        // Applied every launch, not only on creation: a single failed call
        // must not silently break the promise made in the UI.
        do {
            if try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true {
                var mutable = root
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try mutable.setResourceValues(values)
            }
        } catch {
            log.error("Could not exclude the recordings folder from backups: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Loading

    /// One entry of the library file that may or may not be readable.
    private struct Salvaged: Decodable {
        let recording: Recording?
        init(from decoder: Decoder) throws {
            recording = try? Recording(from: decoder)
        }
    }

    private func load() {
        let url = indexURL
        loadFailed = false
        unreadableCount = 0
        guard FileManager.default.fileExists(atPath: url.path) else {
            clearProblem()
            return
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            // Most often the device is locked: the file is protected until
            // the first unlock. `reload()` tries again.
            log.error("The recordings library could not be read: \(error.localizedDescription, privacy: .public)")
            markUnreadable()
            return
        }
        do {
            recordings = try JSONDecoder().decode([Recording].self, from: data)
                .sorted { $0.createdAt > $1.createdAt }
            clearProblem()
            return
        } catch {
            log.error("The recordings library could not be decoded: \(String(describing: error), privacy: .private)")
        }
        // One entry that cannot be read must not take every other recording
        // with it. The readable ones are shown - but only once the file as it
        // was is safely copied aside, because the next save writes only them.
        guard let entries = try? JSONDecoder().decode([Salvaged].self, from: data) else {
            // Never treat an unreadable library as an empty one: that would
            // show "No recordings yet" and then overwrite the file for good.
            markUnreadable()
            return
        }
        let readable = entries.compactMap(\.recording)
        let lost = entries.count - readable.count
        let stamp = Int(Date().timeIntervalSince1970)
        let copy = root.appendingPathComponent("recordings.damaged-\(stamp).json")
        do {
            try data.write(to: copy, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            log.error("Could not keep a copy of the damaged library: \(error.localizedDescription, privacy: .public)")
            markUnreadable()
            return
        }
        log.error("\(lost) of \(entries.count) recordings could not be read; the file was kept as \(copy.lastPathComponent, privacy: .public)")
        recordings = readable.sorted { $0.createdAt > $1.createdAt }
        unreadableCount = lost
        clearProblem()
    }

    private func markUnreadable() {
        loadFailed = true
        problem = .unreadable
        storageError = L10n.text("Your recordings couldn't be opened. Nothing has been deleted. Try again, and if this keeps happening please get in touch.")
    }

    private func clearProblem() {
        problem = nil
        storageError = nil
    }

    /// Read the library again after it could not be read. The usual reason
    /// is that the app was started while the device was still locked (by a
    /// shortcut or a widget), when the files are encrypted; without this the
    /// list stayed "couldn't be opened" until the app was force-quit.
    /// Returns whether the library is readable now. Does nothing, and
    /// returns true, when it already was.
    @discardableResult
    func reload() -> Bool {
        guard loadFailed || checkpointUnreadable else { return true }
        if loadFailed { load() }
        guard !loadFailed else { return false }
        // Whatever checkpoint is on disk is spoken for before anything is
        // swept: it names the audio of an interrupted recording, or of one
        // made (and not yet saved) while the library could not be read.
        if pendingCheckpoint == nil { loadCheckpoint() }
        sweepOrphanedAudio()
        finishRewrappingAudio()
        return true
    }

    /// Delete audio files no recording refers to (left behind by a crash or
    /// a failed start). Sensitive audio must not linger unreferenced.
    ///
    /// The checkpoint's own file is exempt. It is the audio of a recording
    /// that was interrupted, and deleting it here was destroying the very
    /// thing recovery exists to save. For the same reason nothing is swept
    /// while the library or the checkpoint could not be read in full: the
    /// files nobody seems to refer to may be exactly the ones those name.
    private func sweepOrphanedAudio() {
        guard !loadFailed, !checkpointUnreadable, unreadableCount == 0, !didSweep else { return }
        didSweep = true
        var known = Set(recordings.compactMap(\.audioFileName))
        if let name = pendingCheckpoint?.audioFileName { known.insert(name) }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        } catch {
            log.error("Could not list the recordings folder: \(error.localizedDescription, privacy: .public)")
            return
        }
        for name in names where Self.audioExtensions.contains((name as NSString).pathExtension.lowercased())
            && !known.contains(name) {
            removeFile(named: name, why: "orphaned audio")
        }
    }

    /// Captures are written as `.aac` and rewrapped as `.m4a` when a
    /// recording is finished. If that step failed (or the app stopped in the
    /// middle of it), try once more now: the `.aac` plays, but reports the
    /// wrong length.
    private func finishRewrappingAudio() {
        guard !loadFailed else { return }
        var changed = false
        for index in recordings.indices {
            guard let name = recordings[index].audioFileName,
                  (name as NSString).pathExtension.lowercased() == RecordingAudio.captureExtension,
                  audioExists(name) else { continue }
            let finished = RecordingAudio.finishCapture(named: name, in: root)
            if finished != name {
                recordings[index].audioFileName = finished
                changed = true
            }
        }
        if changed { save() }
    }

    private func removeFile(named name: String, why: String) {
        let url = fileURL(named: name)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            log.error("Could not delete \(name, privacy: .public) (\(why, privacy: .public)): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// `name`, or the same audio under its other extension when that is the
    /// file that exists.
    private func existingAudioName(for name: String?) -> String? {
        guard let name, !audioExists(name) else { return name }
        let base = (name as NSString).deletingPathExtension
        return Self.audioExtensions.map { "\(base).\($0)" }.first { audioExists($0) } ?? name
    }

    private func audioExists(_ name: String?) -> Bool {
        name.map { FileManager.default.fileExists(atPath: fileURL(named: $0).path) } ?? false
    }

    // MARK: - Crash recovery

    private func loadCheckpoint() {
        let url = checkpointURL
        checkpointUnreadable = false
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            // Locked, most likely. Keep everything and try again later.
            log.error("The interrupted recording's checkpoint could not be read: \(error.localizedDescription, privacy: .public)")
            checkpointUnreadable = true
            return
        }
        guard var checkpoint = try? JSONDecoder().decode(RecordingCheckpoint.self, from: data) else {
            log.error("The interrupted recording's checkpoint is damaged")
            salvageDamagedCheckpoint(data)
            return
        }
        // The app may have stopped between finishing the audio and noting
        // its new name: the checkpoint then names the capture, and the file
        // that exists is the finished one.
        checkpoint.audioFileName = existingAudioName(for: checkpoint.audioFileName)
        // Nothing worth recovering: no words and no audio.
        guard !checkpoint.transcript.isEmpty || audioExists(checkpoint.audioFileName) else {
            removeFile(named: url.lastPathComponent, why: "empty checkpoint")
            return
        }
        pendingCheckpoint = checkpoint
    }

    /// The checkpoint cannot be decoded, so its words are lost - but its
    /// audio need not be. The file name is still legible in the damaged
    /// bytes; with it the audio becomes a recording that can be transcribed
    /// again, instead of an orphan the sweep deletes.
    private func salvageDamagedCheckpoint(_ data: Data) {
        guard !loadFailed else {
            // No library to save it into yet: keep the file and the audio.
            checkpointUnreadable = true
            return
        }
        let text = String(decoding: data, as: UTF8.self)
        let pattern = "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\\.(m4a|aac)"
        guard let range = text.range(of: pattern, options: .regularExpression),
              audioExists(String(text[range])) else {
            // No audio to save: there is nothing left in this file.
            removeFile(named: checkpointURL.lastPathComponent, why: "damaged checkpoint without audio")
            return
        }
        let name = RecordingAudio.finishCapture(named: String(text[range]), in: root)
        let url = fileURL(named: name)
        let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        var recording = Recording(
            title: RecordingSummarizer.fallbackTitle(from: "", date: created),
            createdAt: created,
            duration: RecordingAudio.duration(of: url) ?? 0,
            transcript: "",
            summary: nil,
            audioFileName: name,
            languageCode: L10n.locale.identifier
        )
        recording.issue = .transcriptionFailed
        if add(recording) {
            removeFile(named: checkpointURL.lastPathComponent, why: "damaged checkpoint, audio recovered")
        } else {
            checkpointUnreadable = true
        }
    }

    /// Save a snapshot of the recording in progress. Called every few
    /// seconds while recording; cheap, and atomic so a kill mid-write leaves
    /// the previous snapshot intact.
    ///
    /// One file holds one recording. If an interrupted recording is still
    /// waiting for a decision ("Decide later" on the recovery prompt), it is
    /// saved first rather than overwritten - and if it cannot be saved, it is
    /// left alone and this snapshot is skipped. A three-hour meeting that
    /// survived a crash must not be destroyed by a ten-second note.
    ///
    /// Returns false when the snapshot was not written, so the recorder can
    /// say that the recording is not protected right now.
    @discardableResult
    func writeCheckpoint(_ checkpoint: RecordingCheckpoint) -> Bool {
        guard !checkpointUnreadable else { return false }
        guard recoverForeignCheckpoint(before: checkpoint.id) else { return false }
        do {
            let data = try JSONEncoder().encode(checkpoint)
            try writeFile(data, checkpointURL)
            return true
        } catch {
            log.error("Could not write the recording's checkpoint: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// The recording with this id finished normally (or was deliberately
    /// discarded). Scoped to an id on purpose: a checkpoint left by an
    /// interrupted recording the user has not decided about is not this
    /// recording's to delete.
    func clearCheckpoint(id: UUID) {
        guard !checkpointUnreadable else { return }
        guard pendingCheckpoint == nil || pendingCheckpoint?.id == id else { return }
        removeCheckpointFile()
    }

    private func removeCheckpointFile() {
        pendingCheckpoint = nil
        removeFile(named: checkpointURL.lastPathComponent, why: "checkpoint no longer needed")
    }

    /// Save an interrupted recording the user has not decided about, so a
    /// recording with another id can take over the checkpoint file. Returns
    /// false only when it could not be saved; the file is then untouched.
    @discardableResult
    func recoverForeignCheckpoint(before id: UUID) -> Bool {
        guard let pending = pendingCheckpoint, pending.id != id else { return true }
        return recoverPendingCheckpoint(
            title: RecordingSummarizer.fallbackTitle(from: pending.transcript, date: pending.startedAt)
        )
    }

    /// Turn a recovered checkpoint into a real recording.
    @discardableResult
    func recoverPendingCheckpoint(title: String) -> Bool {
        guard let checkpoint = pendingCheckpoint else { return false }
        let hasAudio = audioExists(checkpoint.audioFileName)
        // The same rule as a normal finish: audio the user did not ask to
        // keep is only insurance against a transcript that never came. With
        // the words safe, it goes. (An old checkpoint without the flag, one
        // with no words, or one whose recognition had stopped keeps its
        // audio: there it is the only complete record.)
        let unwantedAudio = hasAudio && checkpoint.keepAudio == false
            && !checkpoint.transcript.isEmpty && checkpoint.transcriptionStopped != true
        var audioName: String?
        if hasAudio, !unwantedAudio, let captured = checkpoint.audioFileName {
            // The capture was never closed. Rewrapped, it is an ordinary
            // audio file with the right length; if that fails the capture
            // itself is kept, which still plays.
            audioName = RecordingAudio.finishCapture(named: captured, in: root)
        }
        var recording = Recording(
            id: checkpoint.id,
            title: title,
            createdAt: checkpoint.startedAt,
            duration: checkpoint.duration,
            transcript: checkpoint.transcript,
            summary: nil,
            audioFileName: audioName,
            languageCode: checkpoint.languageCode,
            segments: checkpoint.segments
        )
        if let audioName {
            if checkpoint.transcript.isEmpty {
                recording.issue = .transcriptionFailed
            } else if checkpoint.transcriptionStopped == true {
                recording.issue = .transcriptionIncomplete
            }
            // The audio usually runs a few seconds past the last snapshot.
            if let length = RecordingAudio.duration(of: fileURL(named: audioName)), length > recording.duration {
                recording.duration = length
            }
        }
        let saved = add(recording)
        if saved {
            // Deleted only once the transcript is safely in the library.
            if unwantedAudio, let name = checkpoint.audioFileName {
                removeFile(named: name, why: "audio not wanted after recovery")
            }
            removeCheckpointFile()
        }
        return saved
    }

    /// Throw away a recovered recording the user doesn't want.
    func discardPendingCheckpoint() {
        if let name = pendingCheckpoint?.audioFileName {
            removeFile(named: name, why: "interrupted recording discarded")
        }
        removeCheckpointFile()
    }

    // MARK: - Mutations

    /// Every mutation is refused while the library is unreadable: showing a
    /// recording that was never written, or deleting files the index can't
    /// record, both end in lost work. Each returns whether the change is on
    /// disk; when it is not, it has been undone and `problem` says why.
    @discardableResult
    func add(_ recording: Recording) -> Bool {
        guard !loadFailed else { return false }
        // Idempotent: a retry after a failed save must not produce two rows
        // with the same id - the list would show duplicates and deleting one
        // would delete both.
        guard !recordings.contains(where: { $0.id == recording.id }) else {
            return save()
        }
        recordings.insert(recording, at: 0)
        guard save() else {
            // Rolled back. Leaving it in the published array made a recording
            // the user was told had failed appear in the list anyway, and the
            // next successful save from anywhere else then persisted it.
            recordings.removeAll { $0.id == recording.id }
            return false
        }
        return true
    }

    @discardableResult
    func update(_ recording: Recording) -> Bool {
        modify(id: recording.id) { $0 = recording }
    }

    /// Apply a change to the stored copy, so a slow background task can't
    /// overwrite an edit the user made in the meantime.
    @discardableResult
    func modify(id: UUID, _ change: (inout Recording) -> Void) -> Bool {
        guard !loadFailed,
              let index = recordings.firstIndex(where: { $0.id == id }) else { return false }
        let before = recordings[index]
        change(&recordings[index])
        // The id is what every other part of the app holds on to.
        recordings[index].id = id
        guard save() else {
            recordings[index] = before
            return false
        }
        return true
    }

    /// Give a recording a new title. An empty title is refused.
    @discardableResult
    func rename(id: UUID, to title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return modify(id: id) { $0.title = trimmed }
    }

    /// Delete a recording with everything it owns. The library is written
    /// first and the files go only once it has been: the other way round, a
    /// failed write brought the recording back at the next launch without
    /// its audio.
    @discardableResult
    func delete(_ recording: Recording) -> Bool {
        guard !loadFailed, let index = recordings.firstIndex(where: { $0.id == recording.id }) else { return false }
        let removed = recordings.remove(at: index)
        guard save() else {
            recordings.insert(removed, at: min(index, recordings.count))
            return false
        }
        removeFiles(for: removed)
        return true
    }

    @discardableResult
    func deleteAll() -> Bool {
        guard !loadFailed else { return false }
        let removed = recordings
        recordings.removeAll()
        guard save() else {
            recordings = removed
            return false
        }
        for recording in removed { removeFiles(for: recording) }
        // "Every transcript, summary and audio file": that includes the
        // copies of a damaged library kept at an earlier load.
        if let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) {
            for name in names where name.hasPrefix("recordings.damaged-") {
                removeFile(named: name, why: "delete all")
            }
        }
        unreadableCount = 0
        return true
    }

    /// Everything a recording owns: its audio, and the copy of its
    /// transcript in the Knowledge Library if one was made.
    private func removeFiles(for recording: Recording) {
        if let name = recording.audioFileName {
            removeFile(named: name, why: "recording deleted")
            // A capture whose finished copy exists (or the reverse) is the
            // same audio under its other name.
            let base = (name as NSString).deletingPathExtension
            for other in Self.audioExtensions where "\(base).\(other)" != name {
                removeFile(named: "\(base).\(other)", why: "recording deleted")
            }
        }
        if let documentId = recording.libraryDocumentId {
            removeLibraryDocument(documentId)
        }
    }

    @discardableResult
    private func save() -> Bool {
        guard !loadFailed else { return false }
        do {
            let data = try JSONEncoder().encode(recordings)
            try writeFile(data, indexURL)
            clearProblem()
            return true
        } catch {
            log.error("The recordings library could not be saved: \(error.localizedDescription, privacy: .public)")
            problem = .saveFailed
            storageError = L10n.text("Your recordings couldn't be saved. The device may be out of space.")
            return false
        }
    }
}
