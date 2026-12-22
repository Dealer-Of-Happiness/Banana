//
//  RecordingSearchTests.swift
//  AIGoodbyeTests
//
//  Searching recordings and asking them: which recordings a query finds and
//  what the row shows, which passages a question picks and what is quoted
//  under the answer, what the app says itself, and the checks on numbers.
//  Also the timed pieces subtitles are made of. Invented names and content.
//

import Foundation
import Testing
@testable import AIGoodbye

struct RecordingSearchTests {

    static let move = RecordingSearch.Entry(
        id: UUID(uuidString: "11111111-0000-4000-8000-000000000001")!,
        title: "Umzug nach Lindau",
        createdAt: Date(timeIntervalSince1970: 1_797_000_000),
        transcript: """
        Guten Morgen, Mara. Hast du die Unterlagen für den Umzug schon durchgesehen? Ja, gestern Abend. \
        Der Mietvertrag ist in Ordnung, aber die Kaution ist höher als besprochen. Die Kaution beträgt 3200 Euro. \
        Den Transporter holen wir am Samstag um acht Uhr beim Verleih in Konstanz ab.
        """,
        summary: "## Zusammenfassung\nMara und Jonas planen den Umzug.",
        segments: [
            TranscriptSegment(start: 0.4, end: 5.2, text: "Guten Morgen, Mara. Hast du die Unterlagen für den Umzug schon durchgesehen?"),
            TranscriptSegment(start: 14.1, end: 17.0, text: "Die Kaution beträgt 3200 Euro."),
            TranscriptSegment(start: 17.6, end: 23.0, text: "Den Transporter holen wir am Samstag um acht Uhr beim Verleih in Konstanz ab."),
        ]
    )

    static let party = RecordingSearch.Entry(
        id: UUID(uuidString: "11111111-0000-4000-8000-000000000002")!,
        title: "Sommerfest",
        createdAt: Date(timeIntervalSince1970: 1_797_100_000),
        transcript: """
        Heute geht es um das Sommerfest des Rudervereins. Der Wirt kann für hundertzwanzig Personen kochen. \
        Das Essen kostet 18 Euro pro Person. Die Band aus Bregenz hat abgesagt, Jonas sucht bis Mittwoch einen Ersatz.
        """,
        summary: "## Kernpunkte\n- Das Zelt steht am Freitag."
    )

    static let noWords = RecordingSearch.Entry(
        id: UUID(uuidString: "11111111-0000-4000-8000-000000000003")!,
        title: "Aufnahme ohne Worte", createdAt: Date(timeIntervalSince1970: 1_797_200_000), transcript: ""
    )

    static let all = [move, party, noWords]

    // MARK: - Search

    @Test func everyWordOfTheQueryMustBeSomewhereInTheRecording() {
        #expect(RecordingSearch.search("kaution", in: Self.all).map(\.id) == [Self.move.id])
        // Words from different fields of the same recording.
        #expect(RecordingSearch.search("sommerfest zelt wirt", in: Self.all).map(\.id) == [Self.party.id])
        // One word in each of two recordings is a match for neither.
        #expect(RecordingSearch.search("kaution wirt", in: Self.all).isEmpty)
        #expect(RecordingSearch.search("jonas", in: Self.all).map(\.id) == [Self.move.id, Self.party.id])
        #expect(RecordingSearch.search("Flughafen", in: Self.all).isEmpty)
        // An empty query is every recording, in the order given.
        #expect(RecordingSearch.search("   ", in: Self.all).map(\.id) == Self.all.map(\.id))
    }

    @Test func caseAndAccentsMakeNoDifference() {
        #expect(RecordingSearch.search("HOHER als", in: Self.all).map(\.id) == [Self.move.id])
        #expect(RecordingSearch.search("fur den umzug", in: Self.all).map(\.id) == [Self.move.id])
        #expect(RecordingSearch.search("Ohne WORTE", in: Self.all).map(\.id) == [Self.noWords.id])
    }

    @Test func theRowShowsThePassageAroundTheMatch() throws {
        let hit = try #require(RecordingSearch.search("Kaution beträgt", in: Self.all).first)
        #expect(hit.field == .transcript)
        let snippet = try #require(hit.snippet)
        #expect(snippet.contains("Die Kaution beträgt 3200 Euro."))
        #expect(snippet.hasPrefix("…") && snippet.hasSuffix("…"))
        #expect(snippet.count < 200)
        // The passage is text of the transcript, cut at whole words.
        let inner = snippet.trimmingCharacters(in: CharacterSet(charactersIn: "…"))
        #expect(Self.move.transcript.contains(inner))

        // Found only in the summary, then only in the title.
        let summaryHit = try #require(RecordingSearch.search("zelt", in: Self.all).first)
        #expect(summaryHit.field == .summary)
        #expect(summaryHit.snippet?.contains("Das Zelt steht am Freitag.") == true)
        let titleHit = try #require(RecordingSearch.search("lindau", in: Self.all).first)
        #expect(titleHit.field == .title)
        #expect(titleHit.snippet == nil)
        // A match at the very start has no leading ellipsis.
        #expect(RecordingSearch.search("guten morgen", in: Self.all).first?.snippet?.hasPrefix("Guten Morgen") == true)
    }

    // MARK: - Ask: the passages

    @Test func aQuestionPicksThePassagesOfTheRightRecording() async throws {
        let material = try #require(await RecordingAsk.material(for: "Wie hoch ist die Kaution?", in: Self.all))
        let first = try #require(material.sources.first)
        #expect(first.recordingId == Self.move.id)
        #expect(first.title == "Umzug nach Lindau")
        #expect(first.createdAt == Self.move.createdAt)
        // The quote is the transcript's own words, and the sentence asked about.
        #expect(Self.move.transcript.contains(first.quote.trimmingCharacters(in: CharacterSet(charactersIn: "…"))))
        #expect(first.quote.contains("Kaution"))
        // What the model is given names the recording and holds the passage.
        #expect(material.context.contains("recording Umzug nach Lindau ("))
        #expect(material.context.contains("Die Kaution beträgt 3200 Euro."))
        #expect(!material.context.contains("Sommerfest des Rudervereins"))
    }

    @Test func aQuestionAboutSomethingNeverSaidPicksNothing() async {
        #expect(await RecordingAsk.material(for: "Flughafen Parkplatz Zürich?", in: Self.all) == nil)
        #expect(await RecordingAsk.material(for: "Kaution", in: [Self.noWords]) == nil)
        #expect(await RecordingAsk.material(for: "Kaution", in: []) == nil)
    }

    @Test func recordingsWithTheSameTitleAndMinuteStayApart() async throws {
        var twin = Self.move
        twin.id = UUID()
        twin.transcript = "Die Kaution für die Garage beträgt 450 Euro."
        let material = try #require(await RecordingAsk.material(for: "Kaution Garage", in: [Self.move, twin]))
        #expect(material.sources.contains { $0.recordingId == twin.id && $0.quote.contains("450") })
        #expect(Set(material.sources.map(\.recordingId)).isSubset(of: [Self.move.id, twin.id]))
    }

    @Test func thePromptIsThePassagesTheMeasuredLeadAndTheQuestion() async throws {
        let material = try #require(await RecordingAsk.material(for: "Wann holen wir den Transporter?", in: Self.all))
        let prompt = RecordingAsk.prompt(question: "Wann holen wir den Transporter?", material: material)
        #expect(prompt.hasPrefix("Excerpts from the user's document \"recording Umzug nach Lindau ("))
        #expect(prompt.hasSuffix("""
        Answer from the document text above. If the answer is not in it, say that the document does not say.
        Wann holen wir den Transporter?
        """))
        let system = RecordingAsk.instructions(language: .german)
        #expect(system.contains("Use only what the excerpts say"))
        #expect(system.hasSuffix("Write in German."))
        #expect(!RecordingAsk.instructions(language: nil).contains("Write in"))
        #expect(!system.contains("AiGoodbye"))
    }

    @Test func theQuoteIsTheSentenceThatAnswers() {
        let passage = "[Section: Kosten]\nDer Wirt kann kochen. Das Essen kostet 18 Euro pro Person. Die Band hat abgesagt."
        let tokens = DocumentIndex.tokens(of: "Was kostet das Essen pro Person?")
        let quote = RecordingAsk.bestQuote(in: passage, for: tokens)
        #expect(quote.hasPrefix("Das Essen kostet 18 Euro pro Person."))
        #expect(!quote.contains("[Section"))
        // Clipped at a word, with an ellipsis, when the sentence is very long.
        let long = String(repeating: "Das Essen kostet achtzehn Euro und ", count: 20)
        let clipped = RecordingAsk.bestQuote(in: long, for: tokens, limit: 80)
        #expect(clipped.count <= 81 && clipped.hasSuffix("…") && !clipped.hasSuffix(" …"))
    }

    @Test func aQuoteKnowsWhenItWasSaid() {
        #expect(RecordingAsk.time(of: "Die Kaution beträgt 3200 Euro. Den Transporter holen wir", in: Self.move.segments) == 14.1)
        #expect(RecordingAsk.time(of: "Das wurde nie gesagt, wirklich nie.", in: Self.move.segments) == nil)
        #expect(RecordingAsk.time(of: "Die Kaution beträgt 3200 Euro.", in: []) == nil)
    }

    // MARK: - Ask: the checks

    @Test func numbersThatAreInNoPassageArePointedOut() {
        let context = "Die Kaution beträgt 3.200 Euro. Abholung um 8 Uhr am 14.03."
        #expect(RecordingAsk.unsupportedNumbers(in: "Die Kaution beträgt 3200 Euro.", context: context, question: "").isEmpty)
        #expect(RecordingAsk.unsupportedNumbers(in: "Am 14.03. um 8 Uhr.", context: context, question: "").isEmpty)
        #expect(RecordingAsk.unsupportedNumbers(in: "Die Kaution beträgt 2800 Euro, fällig am 15.03.",
                                                context: context, question: "") == ["2800", "15.03"])
        // A number from the question is not an invention, a single digit is let through.
        #expect(RecordingAsk.unsupportedNumbers(in: "2024 waren es 3 Personen.", context: context,
                                                question: "Was war 2024?").isEmpty)
        // Said once, however often it is repeated.
        #expect(RecordingAsk.unsupportedNumbers(in: "450 Euro, also 450.", context: context, question: "") == ["450"])
        #expect(RecordingAsk.numbers(in: "Um 8:30 Uhr, 1'000 Stück, 3,5 %.").map(\.digits) == ["830", "1000", "35"])
    }

    @Test func aSummaryWithANumberTheTranscriptNeverSaidGetsANote() {
        let transcript = "Wir haben 62000 von 80000 Euro ausgegeben. Die neue Kollegin beginnt am 1. März."
        let faithful = "## Zusammenfassung\nVon 80000 Euro sind 62000 ausgegeben.\n\n## Aufgaben\n- Keine"
        #expect(RecordingSummarizer.checked(summary: faithful + "\n", against: transcript) == faithful)
        let invented = "## Zusammenfassung\nVon 80000 Euro sind 62000 ausgegeben, 18500 bleiben bis zum 15. April."
        let checked = RecordingSummarizer.checked(summary: invented, against: transcript)
        #expect(checked.hasPrefix(invented + "\n\n_"))
        #expect(checked.hasSuffix("18500, 15_"))
        #expect(RecordingSummarizer.checked(summary: "  ", against: transcript).isEmpty)
    }

    @Test func theAppsOwnSentencesExistInEveryLanguage() {
        for language in AppLanguage.allCases {
            let phrases = RecordingAsk.Phrases.for(language)
            for text in [phrases.noTranscripts, phrases.nothingFound, phrases.notInPassages] {
                #expect(text.count > 8, "\(language)")
                #expect(!text.contains("—") && !text.contains("–"), "\(language): \(text)")
            }
        }
        // Each language has its own, not the English ones.
        let english = RecordingAsk.Phrases.for(.english).nothingFound
        for language in AppLanguage.allCases where language != .english && language != .automatic {
            #expect(RecordingAsk.Phrases.for(language).nothingFound != english, "\(language)")
        }
        #expect(RecordingAsk.replyLanguage(appLanguage: .japanese) == .japanese)
        #expect(RecordingAsk.replyLanguage(appLanguage: .automatic) != .automatic)
    }
}

// MARK: - Timed pieces

struct TranscriptCueTests {

    static func words(_ text: String, from start: TimeInterval = 0, each: TimeInterval = 0.4) -> [Transcriber.TimedWord] {
        text.split(separator: " ").enumerated().map { index, word in
            Transcriber.TimedWord(text: (index == 0 ? "" : " ") + word,
                                  start: start + Double(index) * each, end: start + Double(index + 1) * each)
        }
    }

    @Test func wordsBecomePiecesASubtitleCanShow() {
        let text = "Guten Morgen, Mara. Hast du die Unterlagen für den Umzug nach Lindau schon durchgesehen? Ja, gestern Abend habe ich alles gelesen und nichts Auffälliges gefunden."
        let cues = Transcriber.cues(from: Self.words(text, from: 2))
        #expect(cues.count >= 3)
        // Nothing lost, nothing doubled, in order.
        #expect(cues.map(\.text).joined(separator: " ") == text)
        for cue in cues {
            #expect(cue.text.count <= 84)
            #expect(cue.end - cue.start <= 7.0001)
            #expect(cue.end > cue.start)
        }
        for (cue, next) in zip(cues, cues.dropFirst()) { #expect(cue.end <= next.start + 0.0001) }
        #expect(cues.first?.start == 2)
        // A piece ends with its sentence when one ends in reach.
        #expect(cues.contains { $0.text.hasSuffix("durchgesehen?") })
    }

    @Test func piecesWithoutSpacesOfTheirOwnAreSpacedAndSlowSpeechIsCut() {
        // The older recognizer reports bare words.
        let bare = ["Die", "Kaution", "beträgt", "3200", "Euro", "."].enumerated().map { index, word in
            Transcriber.TimedWord(text: word, start: Double(index), end: Double(index) + 0.5)
        }
        #expect(Transcriber.cues(from: bare).map(\.text) == ["Die Kaution beträgt 3200 Euro."])
        // Eight seconds between two words: two pieces, not one of nine seconds.
        let slow = [
            Transcriber.TimedWord(text: "Moment", start: 0, end: 0.6),
            Transcriber.TimedWord(text: " bitte", start: 8.5, end: 9.0),
        ]
        #expect(Transcriber.cues(from: slow).map(\.text) == ["Moment", "bitte"])
        #expect(Transcriber.cues(from: []).isEmpty)
        #expect(Transcriber.cues(from: [Transcriber.TimedWord(text: "  ", start: 0, end: 1)]).isEmpty)
    }
}
