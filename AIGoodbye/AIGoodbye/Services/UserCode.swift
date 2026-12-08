//
//  UserCode.swift
//  AIGoodbye
//
//  Code typed or pasted into a message, shown as code.
//
//  In a chat bubble the user's text is set in the system font, where two
//  spaces at the start of a line look like one. A tester sent Python
//  indented with two spaces, asked for it back exactly, and twice reported
//  that the indentation had changed from one space to two: the app had
//  given back what it got, character for character (two spaces in his
//  message and in the answer, in both exported PDFs), but only the answer
//  was in a monospaced font. Lines of code in the user's own messages are
//  now monospaced too, in the bubble and in the exports.
//

import Foundation

nonisolated enum UserCode {

    /// The indices of the lines of `text` that are code: runs of at least
    /// two code-like lines (blank lines inside a run are kept with it).
    /// Nothing when the text already has its own ``` fences.
    static func codeLineIndices(in text: String) -> Set<Int> {
        guard !text.contains("```") else { return [] }
        let lines = text.components(separatedBy: "\n")
        var result = Set<Int>()
        var run: [Int] = []
        var codeCount = 0
        var blanks = 0
        func close() {
            if codeCount >= 2 { run.forEach { result.insert($0) } }
            run = []; codeCount = 0; blanks = 0
        }
        for (index, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !run.isEmpty { blanks += 1 }
                continue
            }
            if isCodeLine(line) {
                // Blank lines between two lines of code belong to it.
                if !run.isEmpty, blanks > 0, let last = run.last {
                    run.append(contentsOf: (last + 1)..<index)
                }
                blanks = 0
                run.append(index)
                codeCount += 1
            } else {
                close()
            }
        }
        close()
        return result
    }

    /// `text` with its runs of code in ``` fences, for the Markdown and PDF
    /// exports; unchanged when it has none.
    static func fenced(_ text: String) -> String {
        let code = codeLineIndices(in: text)
        guard !code.isEmpty else { return text }
        let lines = text.components(separatedBy: "\n")
        var out: [String] = []
        var open = false
        for (index, line) in lines.enumerated() {
            if code.contains(index), !open { out.append("```"); open = true }
            if !code.contains(index), open { out.append("```"); open = false }
            out.append(line)
        }
        if open { out.append("```") }
        return out.joined(separator: "\n")
    }

    static func isCodeLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        if line.first == " " || line.first == "\t" { return true }
        func has(_ pattern: String) -> Bool { trimmed.range(of: pattern, options: .regularExpression) != nil }
        if has(#"^(import|from)\s+[\w.]+(\s+import\s+[\w.*, ]+)?\s*$"#) { return true }
        // A sentence is not code: "If you can, write it shorter."
        if has(#"[.?!]$"#), !has(#"[)\]}"']\s*[.;]?$"#) { return false }
        // A keyword with code punctuation: "def hallo():", "for x in y:".
        if has(#"^(def|class|for|while|if|elif|else|try|except|finally|with|return|print|function|const|let|var|func|struct|enum|public|private|package|using|namespace|switch|case)\b"#),
           has(#"[:(){}=;<\[]"#) { return true }
        return has(codeLinePattern)
    }

    private static let codeLinePattern =
        #"^(#include|#!|SELECT |INSERT |UPDATE |CREATE )|^[A-Za-z_][\w.\[\]]*\s*(=|\+=|-=)\s*\S|^[A-Za-z_][\w.]*\(.*\)\s*;?$|^<[A-Za-z!/]|^[})\]];?$|[{;]$"#
}
