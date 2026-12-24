//
//  QuotedSpans.swift
//  AIGoodbye
//
//  What a line of an answer has in quotation marks, with quotes inside
//  quotes kept apart.
//
//  The app's own answers quote a name inside a sentence that is quoted
//  again when it is checked or sorted by source: „Du sagst,
//  „Igel-the-Lotti-Rocker“ ist dein Künstlername.“ A pattern that reads
//  from the first „ to the next “ takes „Du sagst, „Igel-the-Lotti-Rocker“
//  for one quote and the rest for none. The marks are read here as what
//  they are: „ opens, “ closes what „ opened and opens otherwise, ” and
//  » and 」 close.
//

import Foundation

nonisolated enum QuotedSpans {

    /// One quoted passage of a text.
    struct Span: Equatable {
        /// From the opening mark to the closing one, both included.
        let outer: Range<String.Index>
        /// What stands between the marks.
        let inner: Range<String.Index>
        /// 0 for a quote of the text itself, 1 for a quote inside it.
        let depth: Int
    }

    /// Every quoted passage of `text`, in the order the quotes open. A
    /// quote ends with its line: no answer of the app's quotes across one.
    static func spans(in text: String) -> [Span] {
        var result: [(open: String.Index, opener: Character, depth: Int, close: String.Index?)] = []
        var stack: [Int] = []
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            defer { index = text.index(after: index) }
            if character.isNewline {
                stack.removeAll()
                continue
            }
            let top = stack.last.map { result[$0].opener }
            func open() {
                result.append((index, character, stack.count, nil))
                stack.append(result.count - 1)
            }
            func close() {
                guard let last = stack.popLast() else { return }
                result[last].close = index
            }
            switch character {
            case "„", "«", "「", "『":
                open()
            case "‘":
                // Korean answers quote a name in single marks. Only after
                // a space or at the start: not an apostrophe typed the
                // wrong way round.
                if index == text.startIndex || !text[text.index(before: index)].isLetter { open() }
            case "’":
                if top == "‘" { close() }
            case "“":
                // German closes with the mark English opens with.
                if top == "„" { close() } else { open() }
            case "”":
                if top == "“" || top == "„" { close() }
            case "»":
                if top == "«" { close() }
            case "」":
                if top == "「" { close() }
            case "』":
                if top == "『" { close() }
            case "\"":
                if top == "\"" || top == "„" { close() } else { open() }
            default:
                break
            }
        }
        return result.compactMap { entry in
            guard let close = entry.close else { return nil }
            let start = text.index(after: entry.open)
            guard start < close else { return nil }
            return Span(outer: entry.open..<text.index(after: close), inner: start..<close, depth: entry.depth)
        }
    }

    /// The passages `text` quotes itself, not the ones quoted inside them,
    /// without the spaces French puts inside its marks.
    static func outermost(in text: String) -> [String] {
        spans(in: text).filter { $0.depth == 0 }
            .map { String(text[$0.inner]).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The innermost quote that holds all of `range`, if one does.
    static func innermost(around range: Range<String.Index>, in text: String) -> Span? {
        spans(in: text)
            .filter { $0.inner.lowerBound <= range.lowerBound && range.upperBound <= $0.inner.upperBound }
            .max { $0.depth < $1.depth }
    }
}
