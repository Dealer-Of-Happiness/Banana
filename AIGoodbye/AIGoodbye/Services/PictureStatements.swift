//
//  PictureStatements.swift
//  AIGoodbye
//
//  Two more answers about a picture the app gives itself: the name in a
//  logo, and the source of each statement of the answer before.
//
//  "Welcher Name steht im Logo? Berücksichtige auch Wörter, die auf zwei
//  Zeilen verteilt sind." went to the smallest model, which answered about
//  the PDF in the same chat ("Das Dokument enthält keine Logos"). The text
//  recognition reads a logo's words as short lines, "Ai" over "goodbye";
//  put together they make a name the app knows.
//
//  "Ordne jede deiner Aussagen eindeutig einer Quelle zu: Screenshot, meine
//  Nachrichten, Dokument oder Sprachmodell." got one sentence about the
//  whole answer; each statement gets its own source now.
//

import Foundation

nonisolated extension PictureAnswers {

    // MARK: - The name in a logo

    /// "Welcher Name steht im Logo?", "Was steht im Logo?", "What name is
    /// in the logo?".
    static func asksForLogoName(_ question: String) -> Bool {
        question.lowercased().range(of: #"\blogo\w*\b|ロゴ|로고|标志|標誌|商标|商標"#, options: .regularExpression) != nil
            && question.lowercased().range(of: #"\b(welche[rnms]?|was|what|which|quel\w*|qué|cuál|quale|qual|какое|что|яке|що|ποιο|τι)\b|何|무엇|什么|什麼|咩"#,
                                           options: .regularExpression) != nil
    }

    /// Words a logo shows: consecutive short lines whose letters together
    /// make a name the app knows (its own, or one of `knownNames`); else
    /// the short lines themselves.
    static func logoAnswer(_ text: String, knownNames: [String], language: AppLanguage) -> String {
        let p = Phrases.for(language)
        let l = LogoPhrases.for(language)
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let names = ["AiGoodbye"] + knownNames
        func compact(_ s: String) -> String { fold(s).replacingOccurrences(of: " ", with: "") }
        var found: [String] = []
        for start in lines.indices {
            for length in 2...3 where start + length <= lines.count {
                let parts = Array(lines[start..<(start + length)])
                guard parts.allSatisfy({ (1...14).contains($0.count) && $0.contains(where: \.isLetter) }) else { continue }
                let joined = compact(parts.joined())
                if let name = names.first(where: { compact($0) == joined }), !found.contains(name) {
                    found.append(name)
                    let quoted = parts.map(p.quote).joined(separator: " + ")
                    return l.joined.replacingOccurrences(of: "{parts}", with: quoted)
                        .replacingOccurrences(of: "{name}", with: p.quote(name)) + "\n\n" + p.readByApp
                }
            }
        }
        let short = lines.filter { (2...14).contains($0.count) && $0.contains(where: \.isLetter) }.prefix(8)
        guard !short.isEmpty else { return l.nothing + "\n\n" + p.readByApp }
        return l.shortLines.replacingOccurrences(of: "{lines}", with: short.map(p.quote).joined(separator: ", "))
            + "\n\n" + p.readByApp
    }

    // MARK: - Each statement's source

    /// "Ordne jede deiner Aussagen einer Quelle zu", "each statement".
    static func asksForEachStatement(_ question: String) -> Bool {
        question.lowercased().range(of: #"\b(jede[rnms]?|alle|sämtliche|einzeln)\b.*\b(aussage\w*|angabe\w*|information\w*|behauptung\w*|satz|sätze)\b|\b(each|every)\b.*\b(statement|claim|sentence|piece of information|detail)s?\b|\bchaque\b.*\b(affirmation|information)|\bcada\b.*\b(afirmación|información|afirmação|informação)|\bogni\b.*\b(affermazione|informazione)|\bкажд\w*\b.*\b(утвержден|сведен)|\bкожн\w*\b.*\b(твердженн|відомост)|\bκάθε\b.*\b(δήλωση|πληροφορία)|それぞれの|각 진술|每一句|每句|每個說法|每个说法|每一項|每一项|每個敘述"#,
                                    options: .regularExpression) != nil
    }

    /// Whether the question asks about all earlier answers ("deiner
    /// bisherigen Antworten"), not just the last.
    static func asksAboutAllAnswers(_ question: String) -> Bool {
        question.lowercased().range(of: #"\b(bisherigen|bisher|allen?|früheren|vorherigen) antworten\b|\b(all|previous|earlier) (of your |the |your )?answers\b|\bevery answer\b|\btoutes (tes|les|vos) réponses|\btodas (tus|las) respuestas|\btutte le (tue )?risposte|\btodas as (suas )?respostas|\bвсех (твоих |предыдущих )?ответ|\bвсе (твои |предыдущие )?ответы|\bвсіх (твоїх |попередніх )?відповід|\b(всі|усі) (твої |попередні )?відповіді|\bόλες τις (προηγούμενες )?απαντήσεις|これまでの回答|すべての回答|全ての回答|이전 답변들|모든 답변|之前的所有回答|之前所有的回答|先前的所有回答|所有回答|之前所有嘅回答"#,
                                    options: .regularExpression) != nil
    }

    /// The answers, statement by statement (lines, or sentences of a
    /// paragraph), each with one source and what it rests on. How a
    /// source is decided is `StatementSources`; this is the form of the
    /// call from before 4.0.1, for a caller that knows the answers' texts
    /// only: an answer is the app's own when it ends with the line that
    /// says so.
    static func statementsAnswer(answers: [String], question: String, userText: String,
                                 documentText: String?, pictureText: String?, language: AppLanguage) -> String {
        let chat = answers.enumerated().map { index, text in
            StatementSources.Answer(number: index + 1, text: text,
                                    byApp: text.components(separatedBy: "\n").contains { AppClaims.claimsTheApp($0) })
        }
        return StatementSources.answer(
            sorted: chat, chat: chat, all: asksAboutAllAnswers(question),
            material: StatementSources.Material(userMessages: userMessages(in: userText, before: question),
                                                documentText: documentText, pictureText: pictureText),
            language: language)
    }

    /// What the user wrote before `question`, message by message as far as
    /// the lines of `userText` tell, without attachment labels.
    static func userMessages(in userText: String, before question: String) -> [String] {
        userText.replacingOccurrences(of: question, with: "").components(separatedBy: "\n")
            .map { DocumentAnswers.withoutAttachmentLabel($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The statements of an answer: its lines, a long line in sentences;
    /// without the app's own closing lines and lines that only lead into
    /// a list.
    static func statements(in answer: String) -> [String] {
        var result: [String] = []
        for line in answer.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "•-*·"))
                .trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 3, !AppClaims.claimsTheApp(trimmed), !trimmed.hasSuffix(":"), !trimmed.hasSuffix("：") else { continue }
            result += (trimmed.count > 160 ? sentences(of: trimmed) : [trimmed]).filter { $0.count >= 3 }
        }
        return result
    }

    /// The sentences of a long line. A full stop inside quotation marks
    /// ends none: a quoted line of a document stays with the sentence
    /// that quotes it. Nor does "9. Mai" or "geb." (`DocumentCheck`).
    static func sentences(of line: String) -> [String] {
        let characters = Array(line)
        var quoted = Set<Int>()
        for span in QuotedSpans.spans(in: line) where span.depth == 0 {
            let lower = line.distance(from: line.startIndex, to: span.outer.lowerBound)
            let upper = line.distance(from: line.startIndex, to: span.outer.upperBound)
            quoted.formUnion(lower..<upper)
        }
        var result: [String] = []
        var current = ""
        for index in characters.indices {
            current.append(characters[index])
            if quoted.contains(index) {
                // A quoted sentence ends the one that quotes it when the
                // next begins after its closing mark.
                guard !quoted.contains(index + 1), index > 0, ".!?。！？".contains(characters[index - 1]),
                      index + 2 < characters.count, characters[index + 1] == " ", characters[index + 2].isUppercase
                else { continue }
            } else {
                guard !";；".contains(characters[index]), DocumentCheck.endsSentence(characters, at: index) else { continue }
            }
            result.append(current)
            current = ""
        }
        result.append(current)
        return result.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    struct LogoPhrases: Sendable {
        let joined: String
        let shortLines: String
        let nothing: String

        static func `for`(_ language: AppLanguage) -> LogoPhrases {
            PictureAnswers.logoPhrases[language] ?? PictureAnswers.logoPhrases[.english]!
        }
    }

    struct StatementPhrases: Sendable {
        let intro: String
        let screenshot: String
        let messages: String
        let document: String
        let model: String
        let app: String
        let modelNote: String
        let appNote: String
        let answerLabel: String
        let appLists: String
        let basisPicture: String
        let basisDocument: String
        let basisMessages: String
        let basisNone: String

        static func `for`(_ language: AppLanguage) -> StatementPhrases {
            PictureAnswers.statementPhrases[language] ?? PictureAnswers.statementPhrases[.english]!
        }
    }
}
