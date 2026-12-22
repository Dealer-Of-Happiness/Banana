//
//  AppleIntelligenceService.swift
//  AIGoodbye
//
//  Wrapper around Apple's Foundation Models framework (iOS 26+).
//  Provides instant, no-download, on-device text chat on devices with
//  Apple Intelligence. Used as the "Apple Intelligence" engine option and
//  as the instant fallback while a vision model downloads.
//

import Foundation
import Combine

#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
final class AppleIntelligenceService: ObservableObject {

    enum Availability: Equatable {
        case available
        case unavailable(String)
    }

    @Published private(set) var availability: Availability = .unavailable(
        L10n.text("Apple Intelligence is not available on this device.")
    )

    #if canImport(FoundationModels)
    private var session: LanguageModelSession?
    #endif

    init() {
        refreshAvailability()
    }

    func refreshAvailability() {
        #if DEBUG
        // Test hook: lets the simulator exercise the no-Apple-Intelligence path
        // (iPhone 13-class devices). Launch with AIG_FORCE_NO_AI=1 to activate.
        // Compiled out of release builds entirely.
        if ProcessInfo.processInfo.environment["AIG_FORCE_NO_AI"] == "1" {
            availability = .unavailable(L10n.text("This device doesn't support Apple Intelligence."))
            return
        }
        #endif
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            availability = .available
        case .unavailable(let reason):
            availability = .unavailable(Self.describe(reason))
        @unknown default:
            availability = .unavailable(L10n.text("Apple Intelligence is not available."))
        }
        #endif
    }

    var isAvailable: Bool { availability == .available }

    /// The app language's name when Apple Intelligence cannot answer in it
    /// (it does not speak Russian, Ukrainian or Greek, for example), else
    /// nil. The picker shows it so nobody discovers it from an English
    /// answer or a system error.
    var unsupportedLanguageName: String? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        let locale = L10n.locale
        guard !SystemLanguageModel.default.supportsLocale(locale) else { return nil }
        return Self.languageName(of: locale)
        #else
        return nil
        #endif
    }

    /// A locale's language, named in the app's own language ("Ukrainian").
    nonisolated static func languageName(of locale: Locale) -> String {
        let code = locale.language.languageCode?.identifier ?? locale.identifier
        return L10n.locale.localizedString(forLanguageCode: code) ?? code
    }

    /// Tokens of the 4096-token window given to instructions plus seeded
    /// history, leaving room for a few turns before the session is rebuilt.
    nonisolated static let seedBudgetTokens = 2000
    /// The window Apple Intelligence works in; used by callers that size
    /// retrieved document passages to the backend.
    nonisolated static let contextWindowTokens = 4096
    /// What remembered facts may take of that window: roughly a fifth,
    /// leaving the persona, the seeded history and the answer their room.
    nonisolated static let memoryBudgetTokens = 900

    // MARK: - Session

    /// Start (or restart) a session, optionally seeding condensed history so the
    /// model remembers earlier turns of a reopened conversation.
    func startSession(history: [(role: String, content: String)], instructions baseInstructions: String) {
        #if canImport(FoundationModels)
        guard isAvailable else { return }

        var instructions = baseInstructions
        // The on-device model's window is 4096 tokens for instructions,
        // transcript and answer together. Budget the seeded history by what
        // the instructions already cost (a long persona plus a full memory
        // store is well over a thousand tokens), or a reopened chat fails on
        // its first turn with "too long" and Try Again fails the same way.
        let instructionTokens = MLXService.weightedLength(of: baseInstructions) / 3
        let historyBudget = max(500, Self.seedBudgetTokens - instructionTokens)
        let trimmed = MLXService.trimHistory(history, tokenBudget: historyBudget)
        if !trimmed.isEmpty {
            let transcript = trimmed
                .map { "\($0.role == "user" ? "User" : "Assistant"): \($0.content)" }
                .joined(separator: "\n")
            instructions += "\n\nEarlier in this conversation:\n\(transcript)"
        }

        session = LanguageModelSession(instructions: instructions)
        session?.prewarm()
        #endif
    }

    var hasSession: Bool {
        #if canImport(FoundationModels)
        return session != nil
        #else
        return false
        #endif
    }

    /// Drop the live session. The next conversation turn rebuilds it with
    /// history via startSession — mirrors MLXService.dropSession, so reopened
    /// conversations get their past turns seeded correctly.
    func dropSession() {
        #if canImport(FoundationModels)
        session = nil
        #endif
    }

    // MARK: - Generation

    /// One request outside the chat: its answer, or nil when the model is
    /// unavailable or declined. On a session of its own, so the chat's
    /// transcript is untouched (the summary of a long chat's older turns
    /// is asked for this way, see `ChatContextStore`).
    func complete(_ prompt: String, instructions: String) async -> String? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        let session = LanguageModelSession(instructions: instructions)
        guard let response = try? await session.respond(to: prompt, options: GenerationOptions(temperature: 0)) else {
            return nil
        }
        return response.content
        #else
        return nil
        #endif
    }

    /// Stream a response with snapshot semantics (each event is the full text so far).
    /// Only the newest snapshot is buffered; older ones are superseded anyway.
    ///
    /// - Parameter temperature: the Creativity setting. Passed per request
    ///   because the session outlives a change to the slider.
    func respondStream(prompt: String, temperature: Double) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            #if canImport(FoundationModels)
            guard let session = self.session else {
                continuation.finish(throwing: AppleIntelligenceError.notReady)
                return
            }

            let options = GenerationOptions(temperature: temperature)
            let task = Task {
                do {
                    var lastText = ""
                    let stream = session.streamResponse(to: prompt, options: options)
                    for try await partial in stream {
                        if Task.isCancelled { break }
                        let text = String(describing: partial.content)
                        // Foundation Models streams cumulative snapshots; if a
                        // snapshot ever revises earlier text, trust the newest
                        // snapshot rather than concatenating (which would
                        // duplicate the whole response).
                        lastText = text
                        continuation.yield(lastText)
                    }
                    continuation.finish()
                } catch {
                    // Typed, so the chat can rebuild the session from
                    // trimmed history and retry once instead of blaming
                    // the conversation's length.
                    if let generationError = error as? LanguageModelSession.GenerationError,
                       case .exceededContextWindowSize = generationError {
                        continuation.finish(throwing: AppleIntelligenceError.contextExceeded)
                        return
                    }
                    continuation.finish(throwing: AppleIntelligenceError.generation(Self.friendlyMessage(error)))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
            #else
            continuation.finish(throwing: AppleIntelligenceError.notReady)
            #endif
        }
    }

    // MARK: - Helpers

    #if canImport(FoundationModels)
    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible:
            return L10n.text("This device doesn't support Apple Intelligence.")
        case .appleIntelligenceNotEnabled:
            return L10n.text("Apple Intelligence is turned off. Enable it in Settings to use the built-in model.")
        case .modelNotReady:
            return L10n.text("Apple Intelligence is still preparing on this device. Try again in a few minutes.")
        @unknown default:
            return L10n.text("Apple Intelligence is not available right now.")
        }
    }

    /// The system's own wording for these errors names no next step, so each
    /// case the user can act on gets a sentence that says what to do.
    private static func friendlyMessage(_ error: Error) -> String {
        if let generationError = error as? LanguageModelSession.GenerationError {
            switch generationError {
            case .guardrailViolation, .refusal:
                return L10n.text("Apple Intelligence declined this request. Try rephrasing, or switch to a downloaded model in Settings.")
            case .exceededContextWindowSize:
                return L10n.text("This conversation is too long for Apple Intelligence. Start a new chat or switch to a downloaded model.")
            case .unsupportedLanguageOrLocale:
                let language = languageName(of: L10n.locale)
                return L10n.text("Apple Intelligence doesn't support \(language). Switch to a downloaded model - they answer in 30+ languages.")
            case .rateLimited, .concurrentRequests:
                // Voice mode and a chat answer at once, or a burst of
                // Shortcuts: transient, and Try Again is the right move.
                return L10n.text("Apple Intelligence is busy. Try again in a moment.")
            case .assetsUnavailable:
                return L10n.text("Apple Intelligence is still preparing on this device. Try again in a few minutes.")
            default:
                return error.localizedDescription
            }
        }
        return error.localizedDescription
    }
    #endif
}

enum AppleIntelligenceError: LocalizedError {
    case notReady
    case generation(String)
    /// The session's transcript outgrew the model's window. Recoverable:
    /// drop the session and retry the turn from trimmed history.
    case contextExceeded

    var errorDescription: String? {
        switch self {
        case .notReady:
            return L10n.text("Apple Intelligence isn't ready. Choose a downloaded model in Settings.")
        case .generation(let message):
            return message
        case .contextExceeded:
            return L10n.text("This conversation is too long for Apple Intelligence. Start a new chat or switch to a downloaded model.")
        }
    }
}
