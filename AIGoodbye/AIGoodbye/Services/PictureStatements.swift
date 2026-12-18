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
        question.lowercased().range(of: #"\b(jede[rnms]?|alle|sämtliche|einzeln)\b.*\b(aussage\w*|angabe\w*|information\w*|behauptung\w*|satz|sätze)\b|\b(each|every)\b.*\b(statement|claim|sentence|piece of information|detail)s?\b|\bchaque\b.*\b(affirmation|information)|\bcada\b.*\b(afirmación|información|afirmação|informação)|\bogni\b.*\b(affermazione|informazione)|\bкажд\w*\b.*\b(утвержден|сведен)|\bкожн\w*\b.*\b(твердженн|відомост)|\bκάθε\b.*\b(δήλωση|πληροφορία)|それぞれの|각 진술|每一句|每句|每個說法|每个说法"#,
                                    options: .regularExpression) != nil
    }

    /// The answer before, statement by statement (lines, or sentences of a
    /// paragraph), each with where its names and numbers are written.
    /// Statements with nothing the app can look up are the model's.
    static func statementsAnswer(previousAnswer: String, question: String, userText: String,
                                 documentText: String?, pictureText: String?, language: AppLanguage) -> String {
        let p = Phrases.for(language)
        let s = StatementPhrases.for(language)
        let earlierUser = userText.replacingOccurrences(of: question, with: "")
        let ownAnswer = previousAnswer.components(separatedBy: "\n").contains { AppClaims.claimsTheApp($0) }
        var statements: [String] = []
        for line in previousAnswer.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "•-*·"))
                .trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 3, !AppClaims.claimsTheApp(trimmed) else { continue }
            // A paragraph in sentences, a list item as it is.
            let parts = trimmed.count > 160
                ? trimmed.components(separatedBy: ". ").map { $0.hasSuffix(".") ? $0 : $0 + "." }
                : [trimmed]
            statements += parts.filter { $0.count >= 3 }
        }
        var lines: [String] = []
        for statement in statements.prefix(10) {
            let shown = statement.count > 90 ? String(statement.prefix(88)) + "…" : statement
            let items = checkableItems(in: statement)
            let label: String
            if ownAnswer {
                label = s.app
            } else if items.contains(where: { item in pictureText.map { occurrence(of: item, in: $0) != nil } ?? false }) {
                label = s.screenshot
            } else if items.contains(where: { item in documentText.map { occurrence(of: item, in: $0) != nil } ?? false }) {
                label = s.document
            } else if items.contains(where: { occurrence(of: $0, in: earlierUser) != nil }) {
                label = s.messages
            } else {
                label = s.model
            }
            lines.append("• " + p.quote(shown) + ": " + label)
        }
        guard !lines.isEmpty else { return SourcePhrases.for(language).nothingToCheck
            .replacingOccurrences(of: "{where}", with: SourcePhrases.for(language).wherePicture) + "\n\n" + p.fromApp }
        return s.intro + "\n" + lines.joined(separator: "\n") + "\n\n" + (ownAnswer ? s.appNote : s.modelNote) + "\n\n" + p.fromApp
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

        static func `for`(_ language: AppLanguage) -> StatementPhrases {
            PictureAnswers.statementPhrases[language] ?? PictureAnswers.statementPhrases[.english]!
        }
    }
}
