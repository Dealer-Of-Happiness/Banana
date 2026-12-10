//
//  PDFText.swift
//  AIGoodbye
//
//  The text of a PDF page, with each date where the page shows it.
//
//  A CV laid out as a table, the years in their own column, comes out of
//  PDFKit's reading order with all the years of a section in a block
//  after (or before) all its entries: "Pine Ridge Middle School, Eugene /
//  Grundschule am Hafen, Lindau / 1992 - 1993 / 1988 - 1992". Nothing
//  in that text says which years belong to which school, so the model
//  guessed (a period two years too early for the schools), and the app could
//  not check it either. The page itself shows each period on the same
//  line as its entry: those dates are moved back beside their entries,
//  and the rest of PDFKit's text is left as it was.
//

import Foundation
import PDFKit

nonisolated enum PDFText {

    /// How many pages get their dates put back beside their entries. A CV
    /// is a page or two; a long book is read as PDFKit gives it.
    static let maximumLaidOutPages = 40

    /// The text of `page`, with dates moved back beside their entries
    /// (see the file comment).
    static func text(of page: PDFPage, layout: Bool = true) -> String? {
        guard let flowing = page.string else { return nil }
        guard layout else { return flowing }
        return withDatesBesideEntries(flowing, rows: rows(of: page))
    }

    /// The page's text as it is laid out: pieces of text at the same
    /// height, left to right, one row each, from the top.
    static func rows(of page: PDFPage) -> [[String]] {
        guard let all = page.selection(for: page.bounds(for: .mediaBox)) else { return [] }
        struct Piece {
            let text: String
            let box: CGRect
        }
        var pieces: [Piece] = []
        for line in all.selectionsByLine() {
            let text = (line.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            pieces.append(Piece(text: text, box: line.bounds(for: page)))
        }
        pieces.sort { $0.box.midY > $1.box.midY }
        var rows: [[Piece]] = []
        for piece in pieces {
            // Same row: middles closer than half the smaller line height.
            if let first = rows.last?.first,
               abs(first.box.midY - piece.box.midY) < min(first.box.height, piece.box.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text) }
    }

    /// `flowing` with every period that `rows` show beside an entry moved
    /// from its own line to that entry: after it ("Café am Markt,
    /// Ravensburg\t10/10 - 03/15") when the page shows it on the right,
    /// before it when on the left. Anything it cannot place stays put.
    static func withDatesBesideEntries(_ flowing: String, rows: [[String]]) -> String {
        var text = flowing
        var cursor = text.startIndex
        for row in rows where row.count >= 2 {
            let periods = row.indices.filter { isPeriod(row[$0]) }
            guard periods.count == 1, let at = periods.first else { continue }
            let period = row[at]
            let partner: String
            let after: Bool
            if at == row.count - 1 {
                partner = row[at - 1]
                after = true
            } else if at == 0 {
                partner = row[1]
                after = false
            } else {
                continue
            }
            guard !isPeriod(partner), partner.count >= 3 else { continue }
            // The period on a line of its own; already beside its entry
            // otherwise.
            guard let alone = lineRange(of: period, in: text) else { continue }
            var without = text
            without.removeSubrange(alone)
            let removedAt = text.distance(from: text.startIndex, to: alone.lowerBound)
            let removedCount = text.distance(from: alone.lowerBound, to: alone.upperBound)
            // Where the cursor was, in the text without that line.
            var cursorOffset = text.distance(from: text.startIndex, to: cursor)
            if removedAt < cursorOffset { cursorOffset = max(removedAt, cursorOffset - removedCount) }
            let start = without.index(without.startIndex, offsetBy: min(cursorOffset, without.count))
            guard let found = without.range(of: partner, range: start..<without.endIndex)
                    ?? without.range(of: partner) else { continue }
            if after {
                // What follows on the same line becomes a line of its own.
                let rest = without[found.upperBound...]
                let restOfLine = rest.prefix { $0 != "\n" }
                let trimmedRest = restOfLine.drop { $0 == " " || $0 == "\t" }
                let insertion = "\t" + period + (trimmedRest.isEmpty ? "" : "\n")
                let restStart = found.upperBound
                let restEnd = without.index(restStart, offsetBy: restOfLine.count - trimmedRest.count)
                let offset = without.distance(from: without.startIndex, to: restStart)
                without.replaceSubrange(restStart..<restEnd, with: insertion)
                cursor = without.index(without.startIndex, offsetBy: offset + insertion.count)
            } else {
                let lineStart = without[..<found.lowerBound].lastIndex(of: "\n").map { without.index(after: $0) }
                    ?? without.startIndex
                let before = without[lineStart..<found.lowerBound]
                let onlySpace = before.allSatisfy { $0 == " " || $0 == "\t" }
                let insertion = (onlySpace ? "" : "\n") + period + "\t"
                let replaceStart = onlySpace ? lineStart : found.lowerBound
                let offset = without.distance(from: without.startIndex, to: replaceStart)
                without.replaceSubrange(replaceStart..<found.lowerBound, with: insertion)
                cursor = without.index(without.startIndex, offsetBy: offset + insertion.count + partner.count)
            }
            text = without
        }
        return text
    }

    /// Whether `piece` is only a date or a period: "1993 - 1994",
    /// "02/01 – 05/04", "seit 2015", "2019 - heute", "14.03.1981".
    static func isPeriod(_ piece: String) -> Bool {
        guard piece.count <= 40 else { return false }
        let dates = DocumentFacts.dates(in: piece)
        guard !dates.isEmpty else { return false }
        var rest = piece
        for found in dates.reversed() { rest.removeSubrange(found.range) }
        let words = rest.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
        return words.allSatisfy(periodWords.contains)
    }

    /// Words of a period besides its dates.
    private static let periodWords: Set<String> = [
        "seit", "bis", "heute", "jetzt", "dato", "aktuell", "laufend", "von", "ab", "since", "until", "till",
        "to", "today", "present", "now", "current", "ongoing", "from", "depuis", "jusqu", "à", "aujourd", "hui",
        "présent", "desde", "hasta", "hoy", "actualidad", "presente", "dal", "al", "oggi", "dalla", "atual",
        "hoje", "até", "с", "по", "настоящее", "время", "наст", "вр", "теперішній", "час", "από", "έως",
        "σήμερα",
    ]

    /// The range of the line of `text` that holds `piece` and nothing else
    /// (spaces aside), with its line break.
    private static func lineRange(of piece: String, in text: String) -> Range<String.Index>? {
        let wanted = piece.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var start = text.startIndex
        while start < text.endIndex {
            let end = text[start...].firstIndex(of: "\n") ?? text.endIndex
            let line = text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if line == wanted {
                return start..<(end < text.endIndex ? text.index(after: end) : end)
            }
            start = end < text.endIndex ? text.index(after: end) : text.endIndex
        }
        return nil
    }
}
