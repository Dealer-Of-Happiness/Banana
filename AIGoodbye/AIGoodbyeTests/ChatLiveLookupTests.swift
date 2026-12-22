//
//  ChatLiveLookupTests.swift
//  AIGoodbyeTests
//
//  The one test here talks to wikipedia.org for real: a German and an
//  English question sent through the chat with the globe on, from the
//  question to the source kept with the answer. Opt-in
//  (TEST_RUNNER_AIG_LIVE_LOOKUP=1), so a normal run never touches the
//  network. A switch of its own, not the one of the model downloads
//  (AIG_NETWORK_TESTS): asking Wikipedia two questions must not start a
//  download of gigabytes.
//
//    TEST_RUNNER_AIG_LIVE_LOOKUP=1 xcodebuild test-without-building ... \
//        -only-testing:AIGoodbyeTests/ChatLiveLookupTests
//

#if targetEnvironment(simulator)

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["AIG_LIVE_LOOKUP"] == "1"), .serialized)
struct ChatLiveLookupTests {

    @Test func aGermanAndAnEnglishQuestionAreAnsweredFromWikipedia() async throws {
        let chat = await ChatSendPathTests.Chat()
        defer { chat.restore() }
        // The switch on for this chat alone; the app's own setting is
        // not touched. The transport is the app's: the real network.
        let name = "aig-live-lookup-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        OnlineLookup.setEnabled(true, in: defaults)
        chat.viewModel.switches = defaults

        try chat.newChat()
        chat.viewModel.lookUpNextMessage = true
        await chat.send("Wer war Johann Sebastian Bach?")
        let german = try #require(chat.answers.last)
        let germanSource = try #require(german.sources.first { $0.kind == .web }, "no source: \(german.content)")
        #expect(germanSource.url?.host() == "de.wikipedia.org")
        #expect(germanSource.title.contains("Bach"))
        #expect((germanSource.quote ?? "").count > 40)
        // The model was sent the article's own words, and the answer
        // names its source.
        let germanPrompt = chat.appState.engine.lastSimulatorPrompt ?? ""
        #expect(germanPrompt.contains(String((germanSource.quote ?? "").prefix(40))))
        #expect(germanPrompt.contains("Wer war Johann Sebastian Bach?"))
        #expect(german.content.contains("de.wikipedia.org"))
        print("LIVE LOOKUP de: \(germanSource.title) | \(germanSource.url?.absoluteString ?? "") | \((germanSource.quote ?? "").prefix(120))")

        try chat.newChat()
        chat.viewModel.lookUpNextMessage = true
        await chat.send("What is the Eiffel Tower?")
        let english = try #require(chat.answers.last)
        let englishSource = try #require(english.sources.first { $0.kind == .web }, "no source: \(english.content)")
        #expect(englishSource.url?.host() == "en.wikipedia.org")
        #expect(englishSource.title.contains("Eiffel"))
        let englishPrompt = chat.appState.engine.lastSimulatorPrompt ?? ""
        #expect(englishPrompt.contains(String((englishSource.quote ?? "").prefix(40))))
        #expect(english.content.contains("en.wikipedia.org"))
        print("LIVE LOOKUP en: \(englishSource.title) | \(englishSource.url?.absoluteString ?? "") | \((englishSource.quote ?? "").prefix(120))")
    }
}

#endif
