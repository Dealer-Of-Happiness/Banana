//
//  FileTranscriber.swift
//  AIGoodbye
//
//  Speech to text for audio that is already recorded.
//
//  A recording can end up with sound and no words: the recognizer reported
//  itself ready and produced nothing, it stopped halfway, or the app was
//  killed before a single word was saved. The audio is always kept in those
//  cases - and until now that was the end of it. This turns the kept audio
//  into a transcript afterwards ("Try again" on the recording), with the
//  same two engines as live recognition and, like them, without a byte
//  leaving the device.
//

import Foundation
// `@preconcurrency`: an `AVAudioFile` is handed to the speech engine, which
// reads it on its own executor; nothing else touches it meanwhile.
@preconcurrency import AVFoundation
import CoreMedia
import Speech
import os

nonisolated enum FileTranscriber {

    struct Output: Equatable, Sendable {
        var text: String
        var segments: [TranscriptSegment]
    }

    enum Failure: LocalizedError, Equatable {
        /// The audio file is missing or cannot be opened.
        case unreadableAudio
        /// This language has no offline recognizer on this device (or the
        /// user has turned speech recognition off for the app).
        case noEngine
        /// The engine ran and heard no words.
        case nothingRecognized
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableAudio:
                return L10n.text("The audio for this recording is missing.")
            case .noEngine:
                return FileTranscriber.recognitionDenied
                    ? L10n.text("Speech recognition is turned off for AiGoodbye. You can turn it on in the Settings app, then try again.")
                    : L10n.text("Offline transcription isn't available for this language on this device. The audio is kept.")
            case .nothingRecognized:
                return L10n.text("No words could be recognized in this audio. It is kept, and you can try again.")
            case .failed:
                return L10n.text("The audio couldn't be transcribed right now. It is kept, and you can try again.")
            }
        }
    }

    /// The user said no to the older recognizer (the modern one needs no
    /// permission of its own).
    fileprivate static var recognitionDenied: Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .denied, .restricted: return true
        default: return false
        }
    }

    /// Transcribe an audio file. `progress` reports 0...1 as the engine
    /// works through it (the modern engine only; the older one reports once,
    /// at the end).
    @MainActor
    static func transcribe(
        audio url: URL,
        locale: Locale,
        vocabulary: [String] = [],
        progress: @escaping @MainActor (Double) -> Void = { _ in }
    ) async throws -> Output {
        guard FileManager.default.fileExists(atPath: url.path),
              let length = RecordingAudio.duration(of: url), length > 0 else {
            throw Failure.unreadableAudio
        }
        var output: Output?
        if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            do {
                output = try await analyze(url: url, locale: supported, length: length,
                                           vocabulary: vocabulary, progress: progress)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Fall through to the older recognizer, as live recording does.
                RecorderLog.log.error("File transcription with the modern engine failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        if output == nil {
            output = try await recognizeLegacy(url: url, locale: locale, vocabulary: vocabulary)
        }
        try Task.checkCancellation()
        guard var result = output, !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.nothingRecognized
        }
        // The same repair the live transcript gets: names from the user's
        // word list, put right where the recognizer got them nearly right.
        let names = NameHints.savedVocabulary()
        result.text = NameHints.mendAll(result.text, using: names)
        result.segments = result.segments.map {
            TranscriptSegment(start: $0.start, end: $0.end, text: NameHints.mendAll($0.text, using: names))
        }
        progress(1)
        return result
    }

    // MARK: - SpeechAnalyzer

    @MainActor
    private static func analyze(
        url: URL, locale: Locale, length: TimeInterval, vocabulary: [String],
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> Output {
        let module = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: [.audioTimeRange]
        )
        // As for a live recording: reserved, so the system keeps the speech
        // model for this app (best effort; the limit is small and shared).
        do {
            _ = try await AssetInventory.reserve(locale: locale)
        } catch {
            RecorderLog.log.info("Speech model reservation was not granted: \(error.localizedDescription, privacy: .public)")
        }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [module])
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings = [.general: vocabulary]
            do {
                try await analyzer.setContext(context)
            } catch {
                RecorderLog.log.error("The word list was not accepted by the speech engine: \(error.localizedDescription, privacy: .public)")
            }
        }
        let file = try AVAudioFile(forReading: url)

        // Every result is final here (no partial results are asked for), so
        // the transcript is simply the results in order.
        let collector = Task { () throws -> Output in
            var text = ""
            var segments: [TranscriptSegment] = []
            var lastEnd: TimeInterval?
            for try await result in module.results {
                let piece = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !piece.isEmpty else { continue }
                let words = Transcriber.timedWords(of: result.text)
                // A real pause is a new paragraph, as in a live recording.
                let paused = words.first.flatMap { first in lastEnd.map { first.start - $0 > 2.0 } } ?? false
                text = Transcriber.joining(text, piece, separator: paused ? "\n\n" : " ")
                segments.append(contentsOf: Transcriber.cues(from: words))
                if let end = words.last?.end {
                    lastEnd = end
                    let fraction = min(max(end / length, 0), 1)
                    await MainActor.run { progress(fraction) }
                }
            }
            return Output(text: text, segments: segments)
        }
        return try await withTaskCancellationHandler {
            do {
                try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
                return try await collector.value
            } catch {
                collector.cancel()
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            collector.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    // MARK: - SFSpeechRecognizer

    /// Resumes a continuation at most once: the recognizer may call back
    /// with a final result and then again with an error.
    private nonisolated final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Output, Error>?
        private var task: SFSpeechRecognitionTask?
        private var cancelled = false

        func arm(_ continuation: CheckedContinuation<Output, Error>) {
            lock.lock(); self.continuation = continuation; lock.unlock()
        }

        func hold(_ task: SFSpeechRecognitionTask) {
            lock.lock()
            self.task = task
            let cancelNow = cancelled
            lock.unlock()
            if cancelNow { task.cancel() }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let task = self.task
            lock.unlock()
            task?.cancel()
            finish(.failure(CancellationError()))
        }

        func finish(_ result: Result<Output, Error>) {
            lock.lock()
            let continuation = self.continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume(with: result)
        }
    }

    @MainActor
    private static func recognizeLegacy(url: URL, locale: Locale, vocabulary: [String]) async throws -> Output {
        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition,
              await Transcriber.legacyRecognitionAuthorized() else {
            throw Failure.noEngine
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        if !vocabulary.isEmpty { request.contextualStrings = vocabulary }

        let once = Once()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                once.arm(continuation)
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result, result.isFinal {
                        let transcription = result.bestTranscription
                        let words = transcription.segments.map {
                            Transcriber.TimedWord(text: $0.substring, start: $0.timestamp,
                                                  end: $0.timestamp + $0.duration)
                        }
                        once.finish(.success(Output(text: transcription.formattedString,
                                                    segments: Transcriber.cues(from: words))))
                    } else if let error {
                        once.finish(.failure(Failure.failed(error.localizedDescription)))
                    }
                }
                once.hold(task)
            }
        } onCancel: {
            once.cancel()
        }
    }
}
