//
//  Limits.swift
//  AIGoodbye
//
//  Every size limit the app applies to text and files handed to it, in one
//  place, with what to tell the user when one of them is reached.
//
//  They used to live where they were applied: `prefix(3500)` in the
//  Summarize shortcut, a 3,000-character guard in Translate, `prefix(900)`
//  wherever Siri speaks. Two of the three cut without a word. A shortcut
//  that summarized a ten-page article returned a confident summary of its
//  first page and a half, and Siri stopped reading an answer in the middle
//  of a sentence as if that were its end. A limit is fine; a silent one is
//  a wrong answer.
//
//  The numbers are what the smallest engine can take: Apple Intelligence
//  has a 4,096-token window for instructions, text and answer together.
//

import Foundation

nonisolated enum Limits {

    // MARK: The numbers

    /// Text the Summarize shortcut reads in one go.
    static let summarizeCharacters = 3_500
    /// Text the Translate shortcut takes: the translation is as long as
    /// the original and both must fit the window, so this one refuses
    /// instead of cutting. A translation that stops halfway reads as
    /// complete.
    static let translateCharacters = 3_000
    /// What Siri reads aloud of an answer.
    static let spokenCharacters = 900
    /// What Siri's card shows of an answer.
    static let snippetCharacters = 1_500
    /// Shared text longer than this becomes a document instead of a
    /// prompt. Matches the Translate cap: well inside the window once
    /// instructions and the answer are counted.
    static let sharedTextCharacters = 3_000
    /// The largest file the app imports (`SharedInbox` applies it in the
    /// share extension, which cannot see this file).
    static let importFileBytes: Int64 = SharedInbox.maxFileBytes

    // MARK: Cutting

    struct Cut: Equatable, Sendable {
        /// The text to use.
        var text: String
        var wasCut: Bool
        /// Characters in the original and in `text`.
        var originalCount: Int
        var keptCount: Int
    }

    /// `text` held to `limit` characters, cut where a reader would cut it:
    /// at the end of a sentence if one ends in the last fifth, else at the
    /// end of a word, else at the limit.
    static func cut(_ text: String, to limit: Int) -> Cut {
        let total = text.count
        guard total > limit, limit > 0 else {
            return Cut(text: text, wasCut: false, originalCount: total, keptCount: total)
        }
        var kept = String(text.prefix(limit))
        let floor = kept.index(kept.startIndex, offsetBy: limit * 4 / 5)
        if let end = kept[floor...].lastIndex(where: { sentenceEnds.contains($0) }) {
            kept = String(kept[...end])
        } else if let space = kept[floor...].lastIndex(where: { $0.isWhitespace }) {
            kept = String(kept[..<space])
        }
        kept = kept.trimmingCharacters(in: .whitespacesAndNewlines)
        return Cut(text: kept, wasCut: true, originalCount: total, keptCount: kept.count)
    }

    private static let sentenceEnds: Set<Character> = [".", "!", "?", "\n", "。", "！", "？"]

    // MARK: What to say

    private static func number(_ value: Int) -> String {
        value.formatted(.number.locale(L10n.locale))
    }

    /// Under a summary of text that was cut: how much of it was read.
    static func summarizedPartNote(_ cut: Cut) -> String? {
        guard cut.wasCut else { return nil }
        return L10n.text("Note: this covers only the first \(number(cut.keptCount)) of \(number(cut.originalCount)) characters. A shortcut can summarize about \(number(summarizeCharacters)) at a time, so split longer text into parts, or open it in AiGoodbye as a document.")
    }

    /// Why Translate refused, with the numbers.
    static func tooLongToTranslateMessage(count: Int) -> String {
        L10n.text("That text has \(number(count)) characters, and a shortcut can translate up to \(number(translateCharacters)) at a time. Nothing was translated. Split it into shorter parts and try again.")
    }

    /// What Siri says: all of a short answer, or the beginning of a long
    /// one, ended at a sentence, followed by a sentence saying there is more.
    static func spoken(_ text: String) -> String {
        let part = cut(text, to: spokenCharacters)
        guard part.wasCut else { return text }
        return part.text + " " + L10n.text("That was the beginning. The full text is in the result.")
    }

    /// What Siri's card shows, and the line under it when it is not all.
    static func snippet(_ text: String) -> (text: String, note: String?) {
        let part = cut(text, to: snippetCharacters)
        guard part.wasCut else { return (text, nil) }
        return (part.text, L10n.text("Shortened here. The full text is in the shortcut's result."))
    }
}
