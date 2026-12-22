//
//  ToolsCalculatorTests.swift
//  AIGoodbyeTests
//
//  Sums the app works out itself (`Tools.Calculator`): what it reads as a
//  sum, what it computes, and what it leaves alone.
//

import Testing
import Foundation
@testable import AIGoodbye

struct ToolsCalculatorTests {

    private func sentence(_ question: String, _ language: AppLanguage = .german) -> String? {
        Tools.result(for: question, language: language)?.sentence
    }

    private let minus = "\u{2212}"
    private let space = "\u{00A0}"

    // MARK: - The examples of the task

    @Test func spokenAndWrittenSums() {
        #expect(sentence("Was ist 17 mal 23?") == "17 × 23 = 391.")
        #expect(sentence("15 % von 80") == "15\(space)% von 80 = 12.")
        #expect(sentence("2^10") == "2^10 = 1024.")
        #expect(sentence("Wurzel aus 144") == "√144 = 12.")
        #expect(sentence("(3,5 + 2) * 4") == "(3,5 + 2) × 4 = 22.")
    }

    @Test func resultCarriesToolInputAndClosingLine() throws {
        let result = try #require(Tools.result(for: "Was ist 17 mal 23?", language: .german))
        #expect(result.tool == .calculator)
        #expect(result.input == "17 × 23")
        #expect(result.answersWholeQuestion)
        #expect(!result.isError)
        #expect(result.answer == "17 × 23 = 391.\n\nDas hat die App selbst berechnet, nicht das Sprachmodell.")
        #expect(result.modelFact.contains("17 × 23 = 391."))
        #expect(result.modelFact.hasPrefix("Die App hat das exakt berechnet"))
    }

    // MARK: - Numbers as the language writes them

    @Test func decimalCommaAndThousands() {
        #expect(sentence("Wie viel ist 1.234,5 + 0,5?") == "1234,5 + 0,5 = 1235.")
        #expect(sentence("What is 1,234.5 + 0.5?", .english) == "1234.5 + 0.5 = 1235.")
        // "1.234" is a thousand in German and a decimal in English.
        #expect(sentence("1.234 * 2 =") == "1234 × 2 = 2468.")
        #expect(sentence("1.234 * 2 =", .english) == "1.234 × 2 = 2.468.")
        #expect(sentence("1,234 * 2 =", .english) == "1234 × 2 = 2468.")
        // Grouped from five digits on, in the language's way.
        #expect(sentence("12345,678 * 2") == "12.345,678 × 2 = 24.691,356.")
        #expect(sentence("123456789 * 987654321", .english) == "123,456,789 × 987,654,321 = 121,932,631,112,635,269.")
        #expect(sentence("1'000 * 3") == "1000 × 3 = 3000.")
        #expect(sentence("10 000 * 3") == "10.000 × 3 = 30.000.")
        #expect(sentence("0,1 + 0,2") == "0,1 + 0,2 = 0,3.")
        #expect(sentence("0.1 + 0.2", .english) == "0.1 + 0.2 = 0.3.")
    }

    @Test func numbersThatAreNotOneNumber() {
        let german = Tools.NumberStyle(.german), english = Tools.NumberStyle(.english)
        #expect(Tools.number("3.6.17", style: german) == nil)
        #expect(Tools.number("12.03.2026", style: german) == nil)
        #expect(Tools.number("192.168.1.1", style: english) == nil)
        #expect(Tools.number("0151", style: german) == nil)
        #expect(Tools.number("007", style: english) == nil)
        #expect(Tools.number("1.234.567", style: german) == Decimal(1_234_567))
        #expect(Tools.number("1.234.567", style: english) == nil)
        #expect(Tools.number("1,234,567", style: english) == Decimal(1_234_567))
        #expect(Tools.number("1.234,56", style: english) == Decimal(string: "1234.56"))
        #expect(Tools.number("1,234.56", style: german) == Decimal(string: "1234.56"))
        #expect(Tools.number("3,5", style: english) == Decimal(string: "3.5"))
        #expect(Tools.number("0.125", style: german) == Decimal(string: "0.125"))
        #expect(Tools.number("0", style: german) == Decimal(0))
    }

    // MARK: - Exactness

    @Test func fractionsStayExact() {
        #expect(sentence("Was ist 1/3 + 1/3 + 1/3?") == "1 ÷ 3 + 1 ÷ 3 + 1 ÷ 3 = 1.")
        #expect(sentence("1/3*3") == "1 ÷ 3 × 3 = 1.")
        #expect(sentence("Wie viel ist 1/2 + 1/3 + 1/6?") == "1 ÷ 2 + 1 ÷ 3 + 1 ÷ 6 = 1.")
        #expect(sentence("2^-3", .english) == "2^\(minus)3 = 0.125.")
        #expect(sentence("Was ergibt 7 durch 2?") == "7 ÷ 2 = 3,5.")
    }

    @Test func roundedResultsSaySo() {
        #expect(sentence("1.000.000 / 7 =") == "1.000.000 ÷ 7 ≈ 142.857,1428571429.")
        #expect(sentence("Wie viel ist 9/11?") == "9 ÷ 11 ≈ 0,8181818182.")
        #expect(sentence("Wurzel aus 2") == "√2 ≈ 1,4142135624.")
        #expect(sentence("2 * pi", .english) == "2 × π ≈ 6.2831853072.")
        #expect(sentence("2^0,5") == "2^0,5 ≈ 1,4142135624.")
    }

    @Test func largeNumbers() {
        #expect(sentence("2^100", .english) == "2^100 = 1,267,650,600,228,229,401,496,703,205,376.")
        // Past Decimal's 38 digits: rounded, and said so.
        #expect(sentence("2^200", .english) == "2^200 ≈ 1.606938044 × 10^60.")
        #expect(sentence("5! + 1", .english) == "5! + 1 = 121.")
        #expect(sentence("Fakultät von 5") == "5! = 120.")
    }

    @Test func rootsAndPowers() {
        #expect(sentence("2 hoch 10") == "2^10 = 1024.")
        #expect(sentence("3 zum Quadrat") == "3^2 = 9.")
        #expect(sentence("5 squared plus 3", .english) == "5^2 + 3 = 28.")
        #expect(sentence("square root of 2.25", .english) == "√2.25 = 1.5.")
        #expect(sentence("-2^2", .english) == "\(minus)2^2 = \(minus)4.")
        #expect(sentence("10 mod 3", .english) == "10 mod 3 = 1.")
        #expect(sentence("minus 5 mal minus 3") == "\(minus)5 × \(minus)3 = 15.")
    }

    @Test func percent() {
        #expect(sentence("80 + 15 %") == "80 + 15\(space)% = 92.")
        #expect(sentence("100 - 19%", .english) == "100 \(minus) 19% = 81.")
        #expect(sentence("Wie viel Prozent sind 12 von 80?") == "12 ÷ 80 = 15\(space)%.")
        #expect(sentence("What percent of 80 is 12?", .english) == "12 ÷ 80 = 15%.")
        #expect(sentence("12 is what percent of 80", .english) == "12 ÷ 80 = 15%.")
        #expect(sentence("15 Prozent von 80") == "15\(space)% von 80 = 12.")
    }

    // MARK: - Errors

    @Test func clearErrors() throws {
        let zero = try #require(Tools.result(for: "10 geteilt durch 0", language: .german))
        #expect(zero.isError)
        #expect(zero.answersWholeQuestion)
        #expect(zero.sentence == "10 ÷ 0: Durch null kann man nicht teilen.")
        #expect(sentence("10 / 0 =", .english) == "10 ÷ 0: division by zero has no result.")
        #expect(sentence("Wurzel aus -4") == "√(\(minus)4): Aus einer negativen Zahl lässt sich keine reelle Wurzel ziehen.")
        #expect(sentence("9^9^9") == "9^9^9: Das Ergebnis liegt außerhalb dessen, was die App ausrechnen kann.")
        #expect(sentence("0^0") == "0^0: Das ist nicht definiert.")
        #expect(sentence("Wie viel Prozent sind 5 von 0?") == "5 ÷ 0: Durch null kann man nicht teilen.")
    }

    // MARK: - What is not a sum

    @Test func datesPhoneNumbersVersionsAndTimes() {
        for message in ["12.03.2026", "Was ist 12.03.2026 - 5?", "2026-03-12", "12/3/2026", "0151 2345678", "+49 151 2345678",
                        "030-1234567?", "3.6.17", "Was ist 3.6.17?", "192.168.1.1", "14:30", "Um 14:30 + 15 Minuten", "Was ist 5G?",
                        "Was ist 7?", "3,5", "5 %", "(1+2"] {
            #expect(Tools.result(for: message, language: .german) == nil, "\(message)")
        }
    }

    @Test func signsThatAlsoMeanSomethingElse() {
        // A bare "10-3" may be a range; asked for, or typed with spaces,
        // it is a sum.
        #expect(sentence("10-3") == nil)
        #expect(sentence("Was ist 10-3?") == "10 \(minus) 3 = 7.")
        #expect(sentence("10 - 3") == "10 \(minus) 3 = 7.")
        #expect(sentence("Was ist 2024 - 1987?") == "2024 \(minus) 1987 = 37.")
        // "9/11", "24/7", "4x4", "16:9" after a plain "what is" are names.
        #expect(sentence("Was ist 9/11?") == nil)
        #expect(sentence("Was ist 24/7?") == nil)
        #expect(sentence("Was ist 4x4?") == nil)
        #expect(sentence("1920x1080") == nil)
        #expect(sentence("Was ist 20:15?") == nil)
        #expect(sentence("What is 20:10?", .english) == nil)
        #expect(sentence("Wie viel ist 20:10?") == "20 ÷ 10 = 2.")
        #expect(sentence("Was ist 100:25?") == "100 ÷ 25 = 4.")
        #expect(sentence("3 x 4") == "3 × 4 = 12.")
        #expect(sentence("9 / 11 =") == "9 ÷ 11 ≈ 0,8181818182.")
    }

    @Test func wordProblemsAreLeftToTheModel() {
        for message in ["Anna hat 3 Äpfel und kauft 5 dazu. Wie viele hat sie?", "1,5 Millionen mal 2",
                        "Windows 10 + 11 Unterschiede", "Ich habe 100 € und gebe 15 % davon aus.",
                        "Nimm 3 mal täglich eine Tablette", "Erzähl mir eine Geschichte über 3 Igel."] {
            #expect(Tools.result(for: message, language: .german) == nil, "\(message)")
        }
    }

    // MARK: - Part of a larger request

    @Test func sumInsideALongerMessage() throws {
        let asked = try #require(Tools.result(for: "Ist 17 mal 23 wirklich 391?", language: .german))
        #expect(!asked.answersWholeQuestion)
        #expect(asked.sentence == "17 × 23 = 391.")
        let note = try #require(Tools.result(
            for: "Ich habe 3 Kisten mit je 12 Flaschen, also 3*12 Flaschen. Wie viel ist das? Schreib eine Notiz.", language: .german))
        #expect(!note.answersWholeQuestion)
        #expect(note.sentence == "3 × 12 = 36.")
        let claim = try #require(Tools.result(for: "2 + 2 = 5, stimmt das?", language: .german))
        #expect(!claim.answersWholeQuestion)
        #expect(claim.sentence == "2 + 2 = 4.")
    }

    @Test func politeWordsAroundASum() {
        #expect(sentence("Rechne mal 3 mal 4 aus") == "3 × 4 = 12.")
        #expect(sentence("Kannst du mir bitte 12 * 12 ausrechnen?") == "12 × 12 = 144.")
        #expect(sentence("Hey, what's 12 times 12 please?", .english) == "12 × 12 = 144.")
        #expect(sentence("2+2") == "2 + 2 = 4.")
        #expect(sentence("[liste.pdf] Was ist 17 mal 23?") == "17 × 23 = 391.")
    }

    // MARK: - The other languages

    @Test func everyLanguageAsksAndIsAnswered() {
        #expect(sentence("combien font 12 fois 12 ?", .french) == "12 × 12 = 144.")
        #expect(sentence("cuánto es 7 por 8", .spanish) == "7 × 8 = 56.")
        #expect(sentence("quanto fa 9 per 9?", .italian) == "9 × 9 = 81.")
        #expect(sentence("quanto é 6 vezes 7?", .portuguese) == "6 × 7 = 42.")
        #expect(sentence("сколько будет 12 умножить на 12?", .russian) == "12 × 12 = 144.")
        #expect(sentence("скільки буде 100 поділити на 8?", .ukrainian) == "100 ÷ 8 = 12,5.")
        #expect(sentence("πόσο κάνει 7 επί 8;", .greek) == "7 × 8 = 56.")
        #expect(sentence("17かける23は？", .japanese) == "17 × 23 = 391。")
        #expect(sentence("１７＋２３", .japanese) == "17 + 23 = 40。")
        #expect(sentence("144の平方根", .japanese) == "√144 = 12。")
        #expect(sentence("17 곱하기 23은 얼마야?", .korean) == "17 × 23 = 391.")
        #expect(sentence("17乘以23等于多少？", .mandarin) == "17 × 23 = 391。")
        #expect(sentence("80的15%是多少", .mandarin) == "80的15% = 12。")
        #expect(sentence("17乘以23係幾多", .cantonese) == "17 × 23 = 391。")
    }

    @Test func phrasesInEveryLanguage() {
        for language in AppLanguage.allCases where language != .automatic {
            let phrases = Tools.phrases[language]
            #expect(phrases != nil, "\(language)")
            #expect(phrases?.computed.isEmpty == false)
            #expect(phrases?.fact.contains("{result}") == true, "\(language)")
            for failure in [phrases?.divisionByZero, phrases?.noRealRoot, phrases?.outOfRange, phrases?.undefined] {
                #expect(failure?.contains("{input}") == true, "\(language)")
            }
            // Rule of the house: no dashes in what the user reads.
            let all = [phrases?.computed, phrases?.fact, phrases?.between, phrases?.untilNamed, phrases?.since].compactMap { $0 }
            #expect(!all.contains { $0.contains("\u{2014}") || $0.contains("\u{2013}") }, "\(language)")
        }
    }
}
