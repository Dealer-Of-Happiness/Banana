//
//  RecordingStoreTests.swift
//  AIGoodbyeTests
//
//  The recordings library on disk: saving, loading, renaming, deleting,
//  reading what earlier versions wrote, and getting an interrupted
//  recording back. Each test has a folder and settings of its own.
//  Invented names and content.
//

import AVFoundation
import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct RecordingStoreTests {

    // MARK: - Support

    struct WriteRefused: Error {}

    /// A folder and a settings domain of one test. Not isolated to an actor
    /// so that both can be removed when the test lets go of it.
    nonisolated final class Sandbox: @unchecked Sendable {
        let directory: URL
        let defaults: UserDefaults
        let suite: String
        var removedLibraryDocuments: [UUID] = []

        init() {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("aig-recording-tests-\(UUID().uuidString)", isDirectory: true)
            suite = "aig-recording-tests-\(UUID().uuidString)"
            defaults = UserDefaults(suiteName: suite)!
        }

        deinit {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }

        @MainActor
        func store() -> RecordingStore {
            RecordingStore(directory: directory, defaults: defaults) { [weak self] id in
                self?.removedLibraryDocuments.append(id)
            }
        }

        func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

        func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }

        func write(_ text: String, to name: String) throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url(name))
        }

        func names() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
        }
    }

    static func recording(_ title: String, at seconds: TimeInterval = 0, transcript: String = "Wir treffen uns am Dienstag in Lindau.",
                          audio: String? = nil) -> Recording {
        Recording(title: title, createdAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds), duration: 62,
                  transcript: transcript, summary: nil, audioFileName: audio, languageCode: "de")
    }

    /// A second of a tone as an AAC stream, the way the recorder captures.
    /// `cutShort` drops the last bytes, as a crash in the middle of a packet does.
    static func writeCapture(to url: URL, seconds: Double = 1.0, cutShort: Bool = false) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 1, interleaved: false))
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let frames = AVAudioFrameCount(44_100 * seconds)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
            buffer.frameLength = frames
            let samples = try #require(buffer.floatChannelData?[0])
            for index in 0..<Int(frames) {
                samples[index] = Float(sin(Double(index) * 2 * .pi * 440 / 44_100) * 0.3)
            }
            try file.write(from: buffer)
        }
        if cutShort {
            let data = try Data(contentsOf: url)
            try data.dropLast(37).write(to: url)
        }
    }

    // MARK: - Save and load

    @Test func whatIsAddedIsThereAfterARestartNewestFirst() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        #expect(store.recordings.isEmpty)
        #expect(store.add(Self.recording("Erstes Treffen", at: 0)))
        #expect(store.add(Self.recording("Zweites Treffen", at: 3600)))

        let reopened = sandbox.store()
        #expect(reopened.recordings.map(\.title) == ["Zweites Treffen", "Erstes Treffen"])
        #expect(reopened.recordings.first?.transcript == "Wir treffen uns am Dienstag in Lindau.")
        #expect(reopened.problem == nil)
        #expect(reopened.storageError == nil)
    }

    @Test func addingTheSameRecordingTwiceKeepsOneRow() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        let recording = Self.recording("Budget")
        #expect(store.add(recording))
        #expect(store.add(recording))
        #expect(store.recordings.count == 1)
        #expect(sandbox.store().recordings.count == 1)
    }

    @Test func aRecordingThatCouldNotBeWrittenIsNotShown() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        store.writeFile = { _, _ in throw WriteRefused() }
        #expect(!store.add(Self.recording("Budget")))
        #expect(store.recordings.isEmpty)
        #expect(store.problem == .saveFailed)
        #expect(store.storageError != nil)

        // The retry works once the disk does, and clears the message.
        store.writeFile = { data, url in try data.write(to: url, options: .atomic) }
        #expect(store.add(Self.recording("Budget")))
        #expect(store.problem == nil)
        #expect(store.storageError == nil)
    }

    @Test func settingsAreKept() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        #expect(!store.keepsAudio)
        store.keepsAudio = true
        store.customVocabulary = ["Jonas von Halden", "Igel-the-Lotti-Rocker"]
        let reopened = sandbox.store()
        #expect(reopened.keepsAudio)
        #expect(reopened.customVocabulary == ["Jonas von Halden", "Igel-the-Lotti-Rocker"])
    }

    @Test func theFolderIsExcludedFromBackups() throws {
        let sandbox = Sandbox()
        _ = sandbox.store()
        let values = try sandbox.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    // MARK: - Rename and modify

    @Test func renamingIsKeptAndAnEmptyTitleIsRefused() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        let recording = Self.recording("Sieben Wörter aus dem Anfang der Aufnahme")
        store.add(recording)
        #expect(store.rename(id: recording.id, to: "  Sommerfest Planung \n"))
        #expect(store.recordings.first?.title == "Sommerfest Planung")
        #expect(!store.rename(id: recording.id, to: "   "))
        #expect(!store.rename(id: UUID(), to: "Niemand"))
        #expect(sandbox.store().recordings.first?.title == "Sommerfest Planung")
    }

    @Test func aRenameThatCouldNotBeWrittenIsUndone() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        let recording = Self.recording("Alt")
        store.add(recording)
        store.writeFile = { _, _ in throw WriteRefused() }
        #expect(!store.rename(id: recording.id, to: "Neu"))
        #expect(store.recordings.first?.title == "Alt")
        #expect(store.problem == .saveFailed)
        #expect(sandbox.store().recordings.first?.title == "Alt")
    }

    @Test func modifyChangesTheStoredCopyAndNeverTheId() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        let recording = Self.recording("Budget")
        store.add(recording)
        // A rename lands while a summary is being written elsewhere.
        store.rename(id: recording.id, to: "Budget im Mai")
        #expect(store.modify(id: recording.id) { stored in
            stored.summary = "## Zusammenfassung\nDas Budget wurde besprochen."
            stored.id = UUID()
        })
        let stored = store.recordings.first
        #expect(stored?.id == recording.id)
        #expect(stored?.title == "Budget im Mai")
        #expect(stored?.summary?.contains("Budget") == true)
        #expect(!store.modify(id: UUID()) { $0.title = "x" })
    }

    @Test func issuesAndTimedPiecesSurviveARestart() {
        let sandbox = Sandbox()
        let store = sandbox.store()
        var recording = Self.recording("Interview", transcript: "", audio: "A.m4a")
        recording.issue = .transcriptionFailed
        recording.segments = [TranscriptSegment(start: 0.5, end: 2.25, text: "Guten Morgen, Mara.")]
        try? sandbox.write("audio", to: "A.m4a")
        store.add(recording)
        let reopened = sandbox.store().recordings.first
        #expect(reopened?.issue == .transcriptionFailed)
        #expect(reopened?.segments == recording.segments)
        // A code written by a later version is kept, and reads as "no issue".
        store.modify(id: recording.id) { $0.issueCode = "somethingNewer" }
        #expect(sandbox.store().recordings.first?.issue == nil)
        #expect(sandbox.store().recordings.first?.issueCode == "somethingNewer")
    }

    // MARK: - Delete

    @Test func deletingRemovesTheAudioAndTheLibraryCopy() throws {
        let sandbox = Sandbox()
        let store = sandbox.store()
        let libraryId = UUID()
        var recording = Self.recording("Sprechstunde", audio: "B.m4a")
        recording.libraryDocumentId = libraryId
        try sandbox.write("audio", to: "B.m4a")
        let other = Self.recording("Bleibt", at: 60, audio: "C.m4a")
        try sandbox.write("audio", to: "C.m4a")
        store.add(recording)
        store.add(other)

        #expect(store.delete(recording))
        #expect(store.recordings.map(\.title) == ["Bleibt"])
        #expect(!sandbox.exists("B.m4a"))
        #expect(sandbox.exists("C.m4a"))
        #expect(sandbox.removedLibraryDocuments == [libraryId])
        #expect(sandbox.store().recordings.map(\.title) == ["Bleibt"])
        // Deleting it again changes nothing.
        #expect(!store.delete(recording))
    }

    @Test func aDeleteThatCouldNotBeWrittenKeepsEverything() throws {
        let sandbox = Sandbox()
        let store = sandbox.store()
        let recording = Self.recording("Sprechstunde", audio: "B.m4a")
        try sandbox.write("audio", to: "B.m4a")
        store.add(recording)
        store.writeFile = { _, _ in throw WriteRefused() }

        // The other way round the audio was gone and the recording came
        // back at the next launch without it.
        #expect(!store.delete(recording))
        #expect(store.recordings.count == 1)
        #expect(sandbox.exists("B.m4a"))
        #expect(sandbox.removedLibraryDocuments.isEmpty)
        #expect(store.problem == .saveFailed)
        #expect(sandbox.store().recordings.count == 1)
    }

    @Test func deleteAllRemovesEveryFileOfEveryRecording() throws {
        let sandbox = Sandbox()
        let store = sandbox.store()
        for (index, name) in ["D.m4a", "E.aac"].enumerated() {
            try sandbox.write("audio", to: name)
            store.add(Self.recording("Aufnahme \(index)", at: Double(index), audio: name))
        }
        try sandbox.write("[]", to: "recordings.damaged-1.json")
        #expect(store.deleteAll())
        #expect(store.recordings.isEmpty)
        #expect(sandbox.names() == ["recordings.json"])
        #expect(sandbox.store().recordings.isEmpty)
    }

    // MARK: - What earlier versions wrote

    /// `recordings.json` exactly as 3.6 wrote it: no timed pieces, no issue.
    static let libraryFrom36 = """
    [{"id":"11111111-2222-4333-8444-555555555555","title":"Umzug nach Lindau","createdAt":788918400,"duration":754.5,\
    "transcript":"Der Mietvertrag ist in Ordnung. Die Kaution beträgt 3200 Euro.","summary":"## Zusammenfassung\\nDer Umzug wurde geplant.",\
    "audioFileName":"AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a","languageCode":"de","libraryDocumentId":"99999999-8888-4777-8666-555555555555"},\
    {"id":"22222222-2222-4333-8444-555555555555","title":"Kurze Notiz","createdAt":788922000,"duration":12,\
    "transcript":"Milch kaufen.","languageCode":"de-DE"}]
    """

    @Test func aLibraryFromBeforeFourPointZeroLoadsUnchanged() throws {
        let sandbox = Sandbox()
        try sandbox.write(Self.libraryFrom36, to: "recordings.json")
        try sandbox.write("audio", to: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a")

        let store = sandbox.store()
        #expect(store.problem == nil)
        #expect(store.unreadableCount == 0)
        #expect(store.recordings.map(\.title) == ["Kurze Notiz", "Umzug nach Lindau"])
        let move = try #require(store.recordings.last)
        #expect(move.id == UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        #expect(move.duration == 754.5)
        #expect(move.transcript.contains("3200 Euro"))
        #expect(move.summary?.hasPrefix("## Zusammenfassung") == true)
        #expect(move.audioFileName == "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(move.libraryDocumentId == UUID(uuidString: "99999999-8888-4777-8666-555555555555"))
        #expect(move.segments == nil)
        #expect(move.issue == nil)
        #expect(store.recordings.first?.summary == nil)
        // Its audio is an `.m4a` and stays one, where it is.
        #expect(sandbox.exists("AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a"))

        // The first change rewrites the file; nothing of the old entries is lost.
        #expect(store.rename(id: move.id, to: "Umzug"))
        let reopened = sandbox.store()
        #expect(reopened.recordings.count == 2)
        #expect(reopened.recordings.last?.title == "Umzug")
        #expect(reopened.recordings.last?.transcript == move.transcript)
        #expect(reopened.recordings.last?.libraryDocumentId == move.libraryDocumentId)
    }

    @Test func aCheckpointFromBeforeFourPointZeroIsOffered() throws {
        let sandbox = Sandbox()
        // As 3.6 wrote it (and, before that, without "keepAudio").
        try sandbox.write("""
        {"id":"33333333-2222-4333-8444-555555555555","startedAt":788918400,"transcript":"Dann fangen wir an.",\
        "duration":95,"audioFileName":"CCCCCCCC-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a","languageCode":"de"}
        """, to: "in-progress.json")
        try sandbox.write("audio", to: "CCCCCCCC-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a")

        let store = sandbox.store()
        let pending = try #require(store.pendingCheckpoint)
        #expect(pending.transcript == "Dann fangen wir an.")
        #expect(pending.keepAudio == nil)
        // Its audio is not "unreferenced".
        #expect(sandbox.exists("CCCCCCCC-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a"))

        #expect(store.recoverPendingCheckpoint(title: "Wiederhergestellt"))
        let recovered = try #require(store.recordings.first)
        #expect(recovered.id == UUID(uuidString: "33333333-2222-4333-8444-555555555555"))
        #expect(recovered.transcript == "Dann fangen wir an.")
        // No flag means "keep": the safe direction.
        #expect(recovered.audioFileName == "CCCCCCCC-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(!sandbox.exists("in-progress.json"))
        #expect(store.pendingCheckpoint == nil)
    }

    // MARK: - A library that cannot be read

    @Test func anUnreadableLibraryIsNeverTreatedAsEmpty() throws {
        let sandbox = Sandbox()
        try sandbox.write("{ this is not the library", to: "recordings.json")
        try sandbox.write("audio", to: "F.m4a")

        let store = sandbox.store()
        #expect(store.problem == .unreadable)
        #expect(store.storageError != nil)
        #expect(store.recordings.isEmpty)
        // Nothing is written, nothing is deleted.
        #expect(!store.add(Self.recording("Neu")))
        #expect(!store.deleteAll())
        #expect(sandbox.exists("F.m4a"))
        #expect(try String(contentsOf: sandbox.url("recordings.json"), encoding: .utf8) == "{ this is not the library")
        #expect(!store.reload())

        // Readable again (as after the first unlock): one call, no restart.
        try sandbox.write(Self.libraryFrom36, to: "recordings.json")
        try sandbox.write("audio", to: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(store.reload())
        #expect(store.problem == nil)
        #expect(store.recordings.count == 2)
        // Only now is unreferenced audio swept.
        #expect(!sandbox.exists("F.m4a"))
        #expect(sandbox.exists("AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a"))
    }

    @Test func oneDamagedEntryDoesNotTakeTheOthersWithIt() throws {
        let sandbox = Sandbox()
        // The second entry has lost its transcript and its duration.
        try sandbox.write("""
        [{"id":"11111111-2222-4333-8444-555555555555","title":"Gut","createdAt":788918400,"duration":10,\
        "transcript":"Alles da.","languageCode":"de"},\
        {"id":"22222222-2222-4333-8444-555555555555","title":"Beschädigt","createdAt":788918500,\
        "audioFileName":"DDDDDDDD-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a","languageCode":"de"}]
        """, to: "recordings.json")
        try sandbox.write("audio", to: "DDDDDDDD-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a")

        let store = sandbox.store()
        #expect(store.problem == nil)
        #expect(store.recordings.map(\.title) == ["Gut"])
        #expect(store.unreadableCount == 1)
        // The file as it was is kept, and so is the audio only it names.
        let copies = sandbox.names().filter { $0.hasPrefix("recordings.damaged-") }
        #expect(copies.count == 1)
        let kept = try String(contentsOf: sandbox.url(copies[0]), encoding: .utf8)
        #expect(kept.contains("Beschädigt"))
        #expect(sandbox.exists("DDDDDDDD-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a"))
        // The readable recordings can be used as usual.
        #expect(store.rename(id: store.recordings[0].id, to: "Immer noch gut"))
    }

    // MARK: - Audio nobody refers to

    @Test func unreferencedAudioIsRemovedAndReferencedAudioIsNot() throws {
        let sandbox = Sandbox()
        let first = sandbox.store()
        try sandbox.write("audio", to: "G.m4a")
        first.add(Self.recording("Mit Ton", audio: "G.m4a"))
        try sandbox.write("audio", to: "H.m4a")
        try sandbox.write("audio", to: "I.aac")
        try sandbox.write("notes", to: "readme.txt")

        _ = sandbox.store()
        #expect(sandbox.exists("G.m4a"))
        #expect(!sandbox.exists("H.m4a"))
        #expect(!sandbox.exists("I.aac"))
        #expect(sandbox.exists("readme.txt"))
    }

    // MARK: - An interrupted recording

    static func checkpoint(audio: String?, transcript: String = "Dann fangen wir an. Heute geht es um das Sommerfest.",
                           keepAudio: Bool? = true, stopped: Bool? = nil) -> RecordingCheckpoint {
        RecordingCheckpoint(
            id: UUID(uuidString: "44444444-2222-4333-8444-555555555555")!,
            startedAt: Date(timeIntervalSince1970: 1_800_000_000), transcript: transcript, duration: 0.4,
            audioFileName: audio, languageCode: "de", keepAudio: keepAudio,
            segments: transcript.isEmpty ? nil : [TranscriptSegment(start: 0.1, end: 0.9, text: "Dann fangen wir an.")],
            transcriptionStopped: stopped
        )
    }

    @Test func aRecordingCutOffByACrashComesBackWithItsWordsAndPlayableAudio() throws {
        let sandbox = Sandbox()
        let recorder = sandbox.store()
        let capture = "EEEEEEEE-BBBB-4CCC-8DDD-EEEEEEEEEEEE.aac"
        // The app dies: the capture ends in half a packet and was never closed.
        try Self.writeCapture(to: sandbox.url(capture), seconds: 1.0, cutShort: true)
        #expect(recorder.writeCheckpoint(Self.checkpoint(audio: capture)))

        // Next launch.
        let store = sandbox.store()
        let pending = try #require(store.pendingCheckpoint)
        #expect(pending.audioFileName == capture)
        #expect(sandbox.exists(capture))
        #expect(store.recordings.isEmpty)

        #expect(store.recoverPendingCheckpoint(title: "Sommerfest"))
        let recovered = try #require(store.recordings.first)
        #expect(recovered.id == pending.id)
        #expect(recovered.title == "Sommerfest")
        #expect(recovered.transcript == pending.transcript)
        #expect(recovered.segments == pending.segments)
        #expect(recovered.createdAt == pending.startedAt)
        #expect(recovered.issue == nil)
        // The audio is an ordinary file now, with the length of what was said.
        let audio = try #require(recovered.audioFileName)
        #expect(audio == "EEEEEEEE-BBBB-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        let length = try #require(RecordingAudio.duration(of: sandbox.url(audio)))
        #expect(length > 0.8 && length < 1.2)
        // The snapshot's own length was older than the audio.
        #expect(abs(recovered.duration - length) < 0.001)
        #expect(!sandbox.exists(capture))
        #expect(!sandbox.exists("in-progress.json"))
        #expect(store.pendingCheckpoint == nil)

        // And it is all still there after another restart.
        let again = sandbox.store()
        #expect(again.pendingCheckpoint == nil)
        #expect(again.recordings.first?.audioFileName == audio)
        #expect(sandbox.exists(audio))
    }

    @Test func recoveryHonoursKeepTheAudioOff() throws {
        let sandbox = Sandbox()
        let capture = "FFFFFFFF-BBBB-4CCC-8DDD-EEEEEEEEEEEE.aac"
        // The recorder's store is there before the capture is: a store that
        // starts up removes audio nothing refers to.
        let recorder = sandbox.store()
        try Self.writeCapture(to: sandbox.url(capture))
        recorder.writeCheckpoint(Self.checkpoint(audio: capture, keepAudio: false))

        let store = sandbox.store()
        #expect(sandbox.exists(capture))
        #expect(store.recoverPendingCheckpoint(title: "Notiz"))
        // The words are safe, so the audio the user did not want is gone.
        #expect(store.recordings.first?.audioFileName == nil)
        #expect(store.recordings.first?.transcript.isEmpty == false)
        #expect(sandbox.names() == ["recordings.json"])
    }

    @Test func recoveryKeepsAudioThatIsTheOnlyRecord() throws {
        // No words at all: the audio stays whatever the preference said,
        // and the recording says it can be transcribed again.
        let silent = Sandbox()
        let silentRecorder = silent.store()
        try Self.writeCapture(to: silent.url("AAAAAAAA-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"))
        silentRecorder.writeCheckpoint(Self.checkpoint(audio: "AAAAAAAA-0000-4CCC-8DDD-EEEEEEEEEEEE.aac", transcript: "", keepAudio: false))
        let first = silent.store()
        #expect(first.recoverPendingCheckpoint(title: "Ohne Worte"))
        #expect(first.recordings.first?.audioFileName == "AAAAAAAA-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(first.recordings.first?.issue == .transcriptionFailed)

        // Recognition had stopped: the transcript ends early.
        let partial = Sandbox()
        let partialRecorder = partial.store()
        try Self.writeCapture(to: partial.url("BBBBBBBB-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"))
        partialRecorder.writeCheckpoint(Self.checkpoint(audio: "BBBBBBBB-0000-4CCC-8DDD-EEEEEEEEEEEE.aac", keepAudio: false, stopped: true))
        let second = partial.store()
        #expect(second.recoverPendingCheckpoint(title: "Halb"))
        #expect(second.recordings.first?.audioFileName == "BBBBBBBB-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(second.recordings.first?.issue == .transcriptionIncomplete)
    }

    @Test func aRecoveryThatCannotBeSavedLeavesEverythingForLater() throws {
        let sandbox = Sandbox()
        let capture = "CCCCCCCC-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"
        let recorder = sandbox.store()
        try Self.writeCapture(to: sandbox.url(capture))
        recorder.writeCheckpoint(Self.checkpoint(audio: capture, keepAudio: false))

        let store = sandbox.store()
        store.writeFile = { _, _ in throw WriteRefused() }
        #expect(!store.recoverPendingCheckpoint(title: "Später"))
        #expect(store.recordings.isEmpty)
        #expect(store.pendingCheckpoint != nil)
        #expect(sandbox.exists("in-progress.json"))
        // Not even the unwanted audio goes before the words are safe.
        #expect(sandbox.exists(capture))

        store.writeFile = { data, url in try data.write(to: url, options: .atomic) }
        #expect(store.recoverPendingCheckpoint(title: "Später"))
        #expect(store.recordings.first?.title == "Später")
        #expect(!sandbox.exists("in-progress.json"))
    }

    @Test func discardingAnInterruptedRecordingDeletesAllOfIt() throws {
        let sandbox = Sandbox()
        let capture = "DDDDDDDD-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"
        let recorder = sandbox.store()
        try Self.writeCapture(to: sandbox.url(capture))
        recorder.writeCheckpoint(Self.checkpoint(audio: capture))
        let store = sandbox.store()
        #expect(store.pendingCheckpoint != nil)
        #expect(sandbox.exists(capture))
        store.discardPendingCheckpoint()
        #expect(store.pendingCheckpoint == nil)
        #expect(sandbox.names().isEmpty)
    }

    @Test func aCheckpointWithNothingInItIsDropped() throws {
        let sandbox = Sandbox()
        sandbox.store().writeCheckpoint(Self.checkpoint(audio: nil, transcript: ""))
        #expect(sandbox.exists("in-progress.json"))
        let store = sandbox.store()
        #expect(store.pendingCheckpoint == nil)
        #expect(!sandbox.exists("in-progress.json"))
    }

    @Test func aNewRecordingSavesTheInterruptedOneBeforeTakingItsPlace() throws {
        let sandbox = Sandbox()
        sandbox.store().writeCheckpoint(Self.checkpoint(audio: nil))
        let store = sandbox.store()
        #expect(store.pendingCheckpoint != nil)

        // "Decide later", then a new recording starts and writes its own snapshot.
        var next = Self.checkpoint(audio: nil, transcript: "Eine kurze Notiz.")
        next.id = UUID()
        #expect(store.writeCheckpoint(next))
        #expect(store.pendingCheckpoint == nil)
        #expect(store.recordings.count == 1)
        #expect(store.recordings.first?.transcript.contains("Sommerfest") == true)
        // The file now holds the new recording's snapshot.
        let onDisk = try JSONDecoder().decode(RecordingCheckpoint.self, from: Data(contentsOf: sandbox.url("in-progress.json")))
        #expect(onDisk.id == next.id)

        // Finishing the new one clears only its own snapshot.
        store.clearCheckpoint(id: next.id)
        #expect(!sandbox.exists("in-progress.json"))
    }

    @Test func aSnapshotIsNotWrittenOverAnInterruptedRecordingThatCannotBeSaved() throws {
        let sandbox = Sandbox()
        sandbox.store().writeCheckpoint(Self.checkpoint(audio: nil))
        let store = sandbox.store()
        var failLibrary = true
        store.writeFile = { data, url in
            if failLibrary, url.lastPathComponent == "recordings.json" { throw WriteRefused() }
            try data.write(to: url, options: .atomic)
        }
        var next = Self.checkpoint(audio: nil, transcript: "Zehn Sekunden.")
        next.id = UUID()
        // A three-hour meeting that survived a crash is not destroyed by a
        // ten-second note.
        #expect(!store.writeCheckpoint(next))
        let onDisk = try JSONDecoder().decode(RecordingCheckpoint.self, from: Data(contentsOf: sandbox.url("in-progress.json")))
        #expect(onDisk.transcript.contains("Sommerfest"))
        // Clearing with another id leaves it alone too.
        store.clearCheckpoint(id: next.id)
        #expect(sandbox.exists("in-progress.json"))
        failLibrary = false
        #expect(store.writeCheckpoint(next))
        #expect(store.recordings.count == 1)
    }

    @Test func aDamagedCheckpointStillGivesItsAudioBack() throws {
        let sandbox = Sandbox()
        let capture = "EEEEEEEE-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"
        try Self.writeCapture(to: sandbox.url(capture))
        // Cut off in the middle of the transcript: not valid JSON any more.
        try sandbox.write("""
        {"id":"44444444-2222-4333-8444-555555555555","startedAt":788918400,"audioFileName":"\(capture)","transcript":"Dann fangen wi
        """, to: "in-progress.json")

        let store = sandbox.store()
        #expect(store.pendingCheckpoint == nil)
        let recovered = try #require(store.recordings.first)
        #expect(recovered.audioFileName == "EEEEEEEE-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(recovered.issue == .transcriptionFailed)
        #expect(recovered.transcript.isEmpty)
        #expect(recovered.duration > 0.8)
        #expect(sandbox.exists("EEEEEEEE-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a"))
        #expect(!sandbox.exists("in-progress.json"))
    }

    @Test func aCheckpointNamingTheCaptureFindsTheFinishedAudio() throws {
        let sandbox = Sandbox()
        // The app stopped after the audio was finished and before the
        // checkpoint was told its new name.
        let recorder = sandbox.store()
        try Self.writeCapture(to: sandbox.url("FFFFFFFF-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"))
        #expect(RecordingAudio.finishCapture(named: "FFFFFFFF-0000-4CCC-8DDD-EEEEEEEEEEEE.aac", in: sandbox.directory)
                == "FFFFFFFF-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        recorder.writeCheckpoint(Self.checkpoint(audio: "FFFFFFFF-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"))

        let store = sandbox.store()
        #expect(store.pendingCheckpoint?.audioFileName == "FFFFFFFF-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(sandbox.exists("FFFFFFFF-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a"))
        #expect(store.recoverPendingCheckpoint(title: "Fertig"))
        #expect(store.recordings.first?.audioFileName == "FFFFFFFF-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
    }

    @Test func aCaptureLeftInTheLibraryIsFinishedAtTheNextLaunch() throws {
        let sandbox = Sandbox()
        let capture = "ABABABAB-0000-4CCC-8DDD-EEEEEEEEEEEE.aac"
        let earlier = sandbox.store()
        try Self.writeCapture(to: sandbox.url(capture))
        earlier.add(Self.recording("Rohfassung", audio: capture))

        let store = sandbox.store()
        #expect(store.recordings.first?.audioFileName == "ABABABAB-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
        #expect(!sandbox.exists(capture))
        #expect(sandbox.store().recordings.first?.audioFileName == "ABABABAB-0000-4CCC-8DDD-EEEEEEEEEEEE.m4a")
    }
}
