//
//  MarkdownBlocks.swift
//  AIGoodbye
//
//  Splits an answer into the blocks `MarkdownText` draws: paragraphs,
//  headings, lists, quotes, tables, rules and fenced code. Line by line
//  and forgiving, because it reads what small models write, and reads it
//  while it is still being written: a table whose second row has not
//  arrived yet, a code fence that is not closed.
//
//  Before 4.0 only code blocks were blocks. Everything else was one
//  attributed string per paragraph, with "•" put in front of list lines:
//  a wrapped item continued under its bullet, a heading was a bold line,
//  ">" was printed as it stood, and a table was shown as its source,
//  pipes and dashes wrapped in the middle of a row.
//
//  Pure, so every case can be tested without a view.
//

import Foundation

nonisolated enum MarkdownBlocks {

    static func parse(_ content: String) -> [MarkdownText.Block] {
        var result: [MarkdownText.Block] = []
        var paragraph: [String] = []
        var items: [MarkdownText.ListItem] = []
        /// The indents of the list items that enclose the current one.
        var indents: [Int] = []
        var quote: [String] = []
        var code: [String] = []
        var codeLanguage: String?
        var inCode = false
        /// Only blank lines since the last list: the next item carries on
        /// that list ("1. A", an empty line, "2. B" is one list).
        var listMayContinue = false

        func flushParagraph() {
            let text = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { result.append(.text(text)) }
            paragraph = []
        }
        func flushList() {
            guard !items.isEmpty else { return }
            if listMayContinue, case .list(let earlier) = result.last {
                result[result.count - 1] = .list(earlier + items)
            } else {
                result.append(.list(items))
            }
            items = []
        }
        func flushQuote() {
            let text = quote.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { result.append(.quote(text)) }
            quote = []
        }
        func flushAll() {
            flushParagraph()
            flushList()
            flushQuote()
        }

        let lines = content.components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            index += 1

            if trimmed.hasPrefix("```") {
                if inCode {
                    result.append(.code(code.joined(separator: "\n"), language: codeLanguage))
                    code = []
                    codeLanguage = nil
                    inCode = false
                } else {
                    flushAll()
                    listMayContinue = false
                    indents = []
                    let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    codeLanguage = language.isEmpty ? nil : language
                    inCode = true
                }
                continue
            }
            if inCode {
                code.append(line)
                continue
            }

            if trimmed.isEmpty {
                // A blank line ends a paragraph. Each paragraph is its own
                // block and so its own cache key: while an answer streams,
                // only the growing last paragraph is parsed again, not the
                // whole answer on every token. (The view's spacing stands
                // in for the blank line.)
                let endsList = !items.isEmpty
                flushAll()
                if endsList { listMayContinue = true }
                continue
            }

            if let item = listItem(line, indents: &indents) {
                flushParagraph()
                flushQuote()
                items.append(item)
                continue
            }
            // An indented line directly under a list item is the rest of
            // that item. A line that is not indented ends the list: models
            // put the next bold heading straight under a list's last item.
            if !items.isEmpty, line.hasPrefix("  ") || line.hasPrefix("\t") {
                items[items.count - 1].text += "\n" + trimmed
                continue
            }
            flushList()
            listMayContinue = false
            indents = []

            if let heading = heading(trimmed) {
                flushAll()
                result.append(heading)
            } else if isRule(trimmed) {
                flushAll()
                result.append(.rule)
            } else if index < lines.count, hasCellBreak(trimmed), let alignments = separatorRow(lines[index]) {
                flushAll()
                let header = cells(of: trimmed)
                index += 1
                var rows: [[String]] = []
                while index < lines.count {
                    let row = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !row.isEmpty, hasCellBreak(row) else { break }
                    rows.append(fitted(cells(of: row), to: header.count))
                    index += 1
                }
                result.append(.table(MarkdownText.Table(
                    header: header,
                    alignments: fitted(alignments, to: header.count, with: .leading),
                    rows: rows)))
            } else if trimmed.hasPrefix(">") {
                flushParagraph()
                var text = trimmed.dropFirst()
                if text.hasPrefix(" ") { text = text.dropFirst() }
                quote.append(String(text))
            } else {
                flushQuote()
                paragraph.append(line)
            }
        }

        // Unclosed code fence (streaming in progress): show what we have.
        if inCode {
            result.append(.code(code.joined(separator: "\n"), language: codeLanguage))
        } else {
            flushAll()
        }
        return result
    }

    // MARK: - Lines

    /// "# Title" to "###### Title", without the closing hashes some
    /// models add.
    static func heading(_ trimmed: String) -> MarkdownText.Block? {
        guard let match = trimmed.prefixMatch(of: #/^(#{1,6})\s+/#) else { return nil }
        var text = String(trimmed[match.range.upperBound...])
        while text.hasSuffix("#") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return .heading(level: match.output.1.count, text: text)
    }

    /// "---", "***", "___" or "- - -" alone on a line.
    static func isRule(_ trimmed: String) -> Bool {
        let marks = trimmed.filter { $0 != " " }
        guard marks.count >= 3, let first = marks.first, "-*_".contains(first) else { return false }
        return marks.allSatisfy { $0 == first }
    }

    /// A bullet ("- ", "* ", "+ ", "• ") or a numbered item ("1. ", "2) "),
    /// with its level worked out from how far it is indented compared to
    /// the items around it: models nest by two, three or four spaces.
    static func listItem(_ line: String, indents: inout [Int]) -> MarkdownText.ListItem? {
        guard !isRule(line.trimmingCharacters(in: .whitespaces)) else { return nil }
        let marker: String
        let text: String
        let indent: Int
        if let match = line.wholeMatch(of: #/^(\s*)[-*+•]\s+(.+)$/#) {
            indent = width(of: match.output.1)
            marker = ""
            text = String(match.output.2)
        } else if let match = line.wholeMatch(of: #/^(\s*)(\d{1,3})[.)]\s+(.+)$/#) {
            indent = width(of: match.output.1)
            marker = String(match.output.2) + "."
            text = String(match.output.3)
        } else {
            return nil
        }
        while let last = indents.last, last > indent { indents.removeLast() }
        if indents.last.map({ $0 < indent }) ?? true { indents.append(indent) }
        let level = min(indents.count - 1, 4)
        // A filled bullet for a list, a hollow one for a list inside it.
        let bullet = level.isMultiple(of: 2) ? "\u{2022}" : "\u{25E6}"
        return MarkdownText.ListItem(
            marker: marker.isEmpty ? bullet : marker, level: level,
            text: text.trimmingCharacters(in: .whitespaces))
    }

    private static func width(of indent: Substring) -> Int {
        indent.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
    }

    // MARK: - Tables

    /// Whether the line has a "|" that separates cells: one that is not
    /// escaped. (`TurnContext.escapingMarkdown` writes "\|" for a bar
    /// that is part of a document's text.)
    static func hasCellBreak(_ line: String) -> Bool {
        var escaped = false
        for character in line {
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                return true
            }
        }
        return false
    }

    /// The cells of a row, without the bars at its ends.
    static func cells(of line: String) -> [String] {
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in line.trimmingCharacters(in: .whitespaces) {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                // Kept: the inline parser turns "\|" into a bar.
                current.append(character)
                escaped = true
            } else if character == "|" {
                cells.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        cells.append(current)
        if cells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeFirst() }
        if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The row under a table's header ("|---|:--:|--:|") as the columns'
    /// alignments; nil for any other line. It needs a bar: "---" alone is
    /// a rule.
    static func separatorRow(_ line: String) -> [MarkdownText.Table.Alignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return nil }
        var alignments: [MarkdownText.Table.Alignment] = []
        for cell in cells(of: trimmed) {
            guard cell.wholeMatch(of: #/:?-+:?/#) != nil else { return nil }
            switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
            case (true, true): alignments.append(.center)
            case (false, true): alignments.append(.trailing)
            default: alignments.append(.leading)
            }
        }
        return alignments.isEmpty ? nil : alignments
    }

    private static func fitted(_ row: [String], to count: Int) -> [String] {
        fitted(row, to: count, with: "")
    }

    /// A row with as many cells as the header: a model's table is short
    /// of a cell or has one too many now and then.
    private static func fitted<Element>(_ row: [Element], to count: Int, with filler: Element) -> [Element] {
        row.count >= count ? Array(row.prefix(count)) : row + Array(repeating: filler, count: count - row.count)
    }
}
