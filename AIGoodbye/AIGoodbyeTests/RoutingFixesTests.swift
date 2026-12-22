//
//  RoutingFixesTests.swift
//  AIGoodbyeTests
//
//  The seven messages that went to the wrong place until 4.0 (they stood
//  in `AnswerRoutingTests.knownMisroutes`), each with the pattern that was
//  fixed for it and the look-alikes that must not follow it. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct RoutingFixesTests {

    // MARK: - The time, asked politely

    @Test func theTimeIsGivenAlsoWhenAskedForInARequest() {
        for question in [
            "Sag mir bitte, wie spät es ist", "Kannst du mir sagen, wie spät es ist?", "Weißt du, wie viel Uhr es ist?",
            "Sag mir, welcher Tag heute ist.", "Kannst du mir bitte sagen, welches Datum wir heute haben?",
            "Can you tell me what time it is?", "Could you please tell me what day it is today?", "Tell me what time it is, please",
            "Do you know what year it is?", "Tell me the time",
        ] {
            #expect(DocumentAnswers.asksForToday(question), "\(question)")
        }
        // A request with the words in it is not a question for the clock.
        for question in [
            "Sag mir bitte, wie spät es in Tokio ist, wenn es hier 9 Uhr ist", "Tell me what time works best for a meeting",
            "Can you tell me what time it is in New York when it is noon in Lindau?", "Sag mir, wie spät es war, als der Zug abfuhr",
            "Can you tell me a story?",
        ] {
            #expect(!DocumentAnswers.asksForToday(question), "\(question)")
        }
    }

    // MARK: - The assistant's name

    @Test func theAssistantsNameIsAQuestionAboutTheAssistant() {
        for question in ["Wie heißt du?", "Wie heisst du eigentlich?", "What's your name?", "What is your name, please?",
                         "Comment t'appelles-tu ?", "¿Cómo te llamas?", "Come ti chiami?", "Как тебя зовут?", "你叫什么名字？"] {
            #expect(AppFacts.selfTopic(of: question) == .about, "\(question)")
        }
        // Somebody else's name is not.
        for question in ["Wie heißt die Hauptstadt von Kenia?", "What's your name for this kind of pasta?",
                         "Wie heißt du auf Japanisch geschrieben, wenn dein Name Mara ist?"] {
            #expect(AppFacts.selfTopic(of: question) != .about, "\(question)")
        }
    }

    // MARK: - Kenya, as it is written in Taiwan

    @Test func aCountryIsFoundInEitherChineseWriting() {
        for question in ["肯亞喺邊個洲？", "肯尼亞喺邊個洲？"] {
            #expect(Places.answer(for: question, language: .cantonese, knownNames: []) != nil, "\(question)")
        }
        #expect(Places.answer(for: "肯尼亚在哪个大洲？", language: .mandarin, knownNames: []) != nil)
        #expect(Places.answer(for: "肯亞在哪個大洲？", language: .mandarin, knownNames: []) != nil)
    }

    // MARK: - A birth date in a sentence

    @Test func aBirthDateWithThePlaceBetweenIsCompared() throws {
        let right = "Jonas von Halden wurde am 14.03.1981 in Lindau geboren."
        let checked = try #require(DocumentCheck.answer(
            for: "Stimmen diese Angaben?", previousAnswer: right, source: PipelineFixtures.cv, language: .german))
        #expect(checked.contains(DocumentCheck.Phrases.for(.german).right))
        #expect(checked.contains("14.03.1981"))
        #expect(checked.hasSuffix(DocumentCheck.Phrases.for(.german).footer))
        // A wrong one is called wrong, with the document's date.
        let wrong = "Jonas von Halden wurde am 14.03.1982 in Weil am Rhein geboren."
        let found = try #require(DocumentCheck.answer(
            for: "Stimmen diese Angaben?", previousAnswer: wrong, source: PipelineFixtures.cv, language: .german))
        #expect(found.contains(DocumentCheck.Phrases.for(.german).wrong))
        #expect(found.contains("1981"))
        // A date that is not a birth date stays one: nothing to compare,
        // and a question that only asks whether it is right is the model's.
        #expect(DocumentCheck.answer(
            for: "Stimmen diese Angaben?", previousAnswer: "Der Lebenslauf wurde am 14.03.1981 in Lindau unterschrieben.",
            source: PipelineFixtures.cv, language: .german) == nil)
    }
}
