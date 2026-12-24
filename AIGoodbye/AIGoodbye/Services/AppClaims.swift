//
//  AppClaims.swift
//  AIGoodbye
//
//  The app's own answers end with a line saying the app, not the language
//  model, gave them. With such answers earlier in the chat, the smallest
//  model copied the line under its own answer: asked about a logo in a
//  screenshot, it wrote that "the document contains no logos" and closed
//  with "Diese Angaben stammen direkt aus dem Dokument und der App, nicht
//  vom Sprachmodell." A model's answer never carries that line; it is
//  taken out.
//

import Foundation

nonisolated enum AppClaims {

    /// `answer` without lines that say the app, not the language model,
    /// gave it.
    static func removed(from answer: String) -> String {
        var lines = answer.components(separatedBy: "\n")
        var changed = false
        lines.removeAll { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed.count <= 220, claimsTheApp(trimmed) else { return false }
            changed = true
            return true
        }
        guard changed else { return answer }
        return lines.joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether a line says the app, and not the language model, gave the
    /// answer, in any app language.
    static func claimsTheApp(_ line: String) -> Bool {
        let lower = line.lowercased()
        return lower.range(of: pattern, options: .regularExpression) != nil
    }

    private static let pattern =
        #"nicht (vom|das|dem) sprachmodell|not (from |by )?the language model|pas (du|le|par le) modèle de langage|no (del|el|por el) modelo de lenguaje|non (dal|il) modello linguistico|não (do|o|pelo) modelo de linguagem|(а )?не (из )?(языковая модель|языковой модели)|(а )?не (з )?(мовна модель|мовної моделі)|όχι (από )?το γλωσσικό μοντέλο|言語モデルではなく|언어 모델이 아니라|而不是语言模型|不是(来自)?语言模型|而不是語言模型|不是(來自)?語言模型|唔係(嚟自)?語言模型"#
}
