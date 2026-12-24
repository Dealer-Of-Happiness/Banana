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
        question.lowercased().range(of: #"\b(bisherigen|bisher|allen?|früheren|vorherigen) antworten\b|\b(all|previous|earlier) (of your )?answers\b|\btoutes tes réponses|\btodas tus respuestas|\btutte le tue risposte|\btodas as suas respostas|\bвсех (твоих )?ответ|\bвсіх (твоїх )?відповід|\bόλες τις απαντήσεις|これまでの回答|이전 답변들|之前的所有回答|之前所有的回答|先前的所有回答|之前所有嘅回答"#,
                                    options: .regularExpression) != nil
    }

    /// The answers, statement by statement (lines, or sentences of a
    /// paragraph), each with one source and what it rests on: a name or
    /// number of it read in the screenshot, written in the document or in
    /// the user's messages; the app's place list or word list; or none of
    /// these, the language model. Asked about "deiner bisherigen
    /// Antworten", the app used to sort only the last one and cut its one
    /// statement off inside a quote.
    static func statementsAnswer(answers: [String], question: String, userText: String,
                                 documentText: String?, pictureText: String?, language: AppLanguage) -> String {
        let p = Phrases.for(language)
        let s = StatementPhrases.for(language)
        let earlierUser = userText.replacingOccurrences(of: question, with: "")
        var lines: [String] = []
        for (index, answer) in answers.enumerated() {
            let ownAnswer = answer.components(separatedBy: "\n").contains { AppClaims.claimsTheApp($0) }
            for statement in statements(in: answer).prefix(8) {
                let items = checkableItems(in: statement)
                let label: String
                if let item = items.first(where: { item in pictureText.map { occurrence(of: item, in: $0) != nil } ?? false }) {
                    label = s.screenshot + " (" + s.basisPicture.replacingOccurrences(of: "{item}", with: p.quote(item)) + ")"
                } else if let item = items.first(where: { item in documentText.map { occurrence(of: item, in: $0) != nil } ?? false }) {
                    label = s.document + " (" + s.basisDocument.replacingOccurrences(of: "{item}", with: p.quote(item)) + ")"
                } else if let item = items.first(where: { occurrence(of: $0, in: earlierUser) != nil }) {
                    label = s.messages + " (" + s.basisMessages.replacingOccurrences(of: "{item}", with: p.quote(item)) + ")"
                } else if ownAnswer, statement.lowercased().range(of: #"ortsliste|ortsverzeichnis|wortliste|place list|word list|liste de lieux|liste de mots|lista de lugares|lista de palabras|elenco di luoghi|elenco di parole|lista de lugares|lista de palavras|список мест|список слов|список місць|список слів|λίστα τόπων|λίστα λέξεων|地名リスト|単語リスト|장소 목록|단어 목록|地点列表|词汇表|地點列表|詞彙表|地名列表|字詞列表"#, options: .regularExpression) != nil {
                    label = s.appLists
                } else if ownAnswer {
                    label = s.app
                } else {
                    label = s.model + " (" + s.basisNone + ")"
                }
                let prefix = answers.count > 1 ? s.answerLabel.replacingOccurrences(of: "{n}", with: String(index + 1)) + ": " : ""
                lines.append("• " + prefix + p.quote(shortened(statement)) + " → " + label)
            }
        }
        guard !lines.isEmpty else {
            return SourcePhrases.for(language).nothingToCheck
                .replacingOccurrences(of: "{where}", with: SourcePhrases.for(language).wherePicture) + "\n\n" + p.fromApp
        }
        return s.intro + "\n" + lines.prefix(24).joined(separator: "\n") + "\n\n" + s.modelNote + "\n\n" + p.fromApp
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
            let parts = trimmed.count > 160
                ? trimmed.components(separatedBy: ". ").map { $0.hasSuffix(".") ? $0 : $0 + "." }
                : [trimmed]
            result += parts.filter { $0.count >= 3 }
        }
        return result
    }

    /// At most 140 characters, cut between words, a quote left open closed.
    private static func shortened(_ statement: String) -> String {
        guard statement.count > 140 else { return statement }
        var cut = String(statement.prefix(140))
        if let space = cut.lastIndex(of: " ") { cut = String(cut[..<space]) }
        cut += " …"
        let opening = cut.filter { "„“«「".contains($0) }.count
        let closing = cut.filter { "“”»」".contains($0) }.count
        if cut.contains("„"), opening > closing { cut += "“" }
        return cut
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
