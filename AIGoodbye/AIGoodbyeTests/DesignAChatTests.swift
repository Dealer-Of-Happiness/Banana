//
//  DesignAChatTests.swift
//  AIGoodbyeTests
//
//  The chat's polish pass, where it is logic and not looks: which
//  messages get a time above them, how the chat length is worded, how
//  long the wait for an answer's first word was, and the note about the
//  weather with Online lookup on.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct DesignAChatTests {

    // MARK: - Times in the transcript

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
    }

    @Test func theTimeStandsAboveTheFirstMessageOfADayAndAfterAPause() {
        let ids = (0..<6).map { _ in UUID() }
        let times = [
            Self.date(1, 9, 0), Self.date(1, 9, 1),     // an exchange
            Self.date(1, 9, 40),                        // 39 minutes later: same group
            Self.date(1, 11, 0),                        // more than an hour: a new one
            Self.date(1, 23, 50), Self.date(2, 0, 5)    // 15 minutes, but the next day
        ]
        let headed = TranscriptTimes.headed(Array(zip(ids, times)).map { (id: $0.0, time: $0.1) }, calendar: Self.calendar)
        #expect(headed == [ids[0], ids[3], ids[4], ids[5]])
        #expect(TranscriptTimes.headed([], calendar: Self.calendar).isEmpty)
    }

    @Test func theTimeIsNamedByHowLongAgoItWas() {
        let now = Self.date(10, 12)
        let today = TranscriptTimes.text(for: Self.date(10, 9, 41), now: now, calendar: Self.calendar)
        let thisWeek = TranscriptTimes.text(for: Self.date(8, 9, 41), now: now, calendar: Self.calendar)
        let earlier = TranscriptTimes.text(for: Self.date(1, 9, 41), now: now, calendar: Self.calendar)
        #expect(today.contains("41"))
        // The others say more than the time.
        #expect(thisWeek.count > today.count)
        #expect(earlier.count > today.count)
        #expect(earlier != thisWeek)
    }

    // MARK: - Chat length

    @Test func theChatLengthIsAShareInStepsOfFive() {
        #expect(ContextMeterSheet.roundedShare(of: ContextMeter(used: 1638, available: 4096)) == 0.4)
        #expect(ContextMeterSheet.roundedShare(of: ContextMeter(used: 5000, available: 4096)) == 1)
        // A little is not nothing, and nothing is nothing.
        #expect(ContextMeterSheet.roundedShare(of: ContextMeter(used: 20, available: 8192)) == 0.05)
        #expect(ContextMeterSheet.roundedShare(of: ContextMeter(used: 0, available: 8192)) == 0)
        // An engine that names no window: no share to show.
        #expect(ContextMeterSheet.roundedShare(of: ContextMeter(used: 0, available: 0)) == 0)
    }

    // MARK: - Time to first word

    @Test func theWaitForTheFirstWordIsKeptWithEitherMeasurement() {
        let engine = GenerationStats(duration: 4, rate: 20, unit: .tokens, count: 80)
        let counted = ChatViewModel.generationStats(
            engine: engine, characters: 500, elapsed: .seconds(4), firstWordAfter: .milliseconds(1500))
        #expect(counted?.secondsToFirstWord == 1.5)
        #expect(counted?.unit == .tokens)
        let measured = ChatViewModel.generationStats(
            engine: nil, characters: 500, elapsed: .seconds(4), firstWordAfter: .milliseconds(2500))
        #expect(measured?.secondsToFirstWord == 2.5)
        #expect(measured?.unit == .characters)
        // Not measured (a download came first): the row is left out.
        #expect(ChatViewModel.generationStats(engine: engine, characters: 500, elapsed: .seconds(4))?.secondsToFirstWord == nil)
        // What the engine measured itself is not overwritten.
        var own = engine
        own.secondsToFirstWord = 0.8
        #expect(ChatViewModel.generationStats(
            engine: own, characters: 1, elapsed: nil, firstWordAfter: .seconds(9))?.secondsToFirstWord == 0.8)
    }

    // MARK: - The weather note

    @Test func theWeatherNoteDoesNotDenyTheInternetWhileOnlineLookupIsOn() throws {
        let question = "What's the weather in Lindau today?"
        let offline = try #require(TurnContext.note(for: question, appLanguage: .english))
        let withLookup = try #require(TurnContext.note(for: question, appLanguage: .english, onlineLookup: true))
        #expect(offline.contains("no internet connection"))
        #expect(!withLookup.contains("no internet connection"))
        // Either way the model is told to say that it does not know.
        for note in [offline, withLookup] {
            #expect(note.contains("no weather data"))
            #expect(note.contains("weather app"))
        }
        let german = try #require(TurnContext.note(for: "Wie wird das Wetter morgen in Lindau?", appLanguage: .german, onlineLookup: true))
        #expect(!german.contains("keine Internetverbindung"))
        #expect(german.contains("keine Wetterdaten"))
    }

    @Test func theWeatherNoteHasBothFormsInEveryLanguage() {
        #expect(TurnContext.Phrases.weatherNotesWithLookup.count == TurnContext.Phrases.weatherNotes.count)
        for (language, note) in TurnContext.Phrases.weatherNotesWithLookup {
            #expect(!note.isEmpty)
            #expect(note != TurnContext.Phrases.weatherNotes[language], "\(language)")
        }
    }

    @Test func theTurnPromptPassesTheSwitchOn() {
        var input = PromptBuilder.Input(
            question: "What's the weather in Lindau today?", appLanguage: .english, tier: .standard, windowTokens: 8192)
        input.onlineLookup = true
        let on = TurnPrompt.assemble(
            body: input.question, question: input.question, appLanguage: .english,
            built: PromptBuilder.build(input), onlineLookup: true)
        let off = TurnPrompt.assemble(
            body: input.question, question: input.question, appLanguage: .english, built: PromptBuilder.build(input))
        #expect(!on.contains("no internet connection"))
        #expect(off.contains("no internet connection"))
    }
}
