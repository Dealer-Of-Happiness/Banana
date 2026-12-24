//
//  NameHints.swift
//  AIGoodbye
//
//  Names the speech recognizer is likely to mishear, put right from names
//  the conversation already contains or the user has listed.
//
//  The recognizer knows ordinary words, not people or small towns. A tester
//  had the first name of a "... von ..." name heard as an ordinary word
//  (which the translator then translated), and a town "... am Rhein",
//  repeated by the other person in English, heard as two made-up words -
//  right after the translator had shown it in full. Apple's engine for
//  this (SpeechTranscriber) does not take a word list - measured: the same
//  audio gave the same words with and without one - so the words are
//  mended afterwards instead.
//

import Foundation
import NaturalLanguage

enum NameHints {

    /// The small words inside names of people and places: "Anna von Berg",
    /// "Weil am Rhein", "Freiburg im Breisgau", "Rothenburg ob der Tauber".
    nonisolated static let particles = [
        "von der", "von dem", "van der", "van den", "ob der", "an der", "an dem", "auf der",
        "vor der", "in der", "unter der", "de la",
        "von", "van", "vom", "zu", "de", "da", "di", "du", "del", "della", "dos", "das",
        "am", "im", "bei",
    ]

    /// Names with a particle in `text`, in order, each once.
    ///
    /// German capitalises every noun, so "Treffen am Bahnhof" has the shape
    /// of "Weil am Rhein". Where the system's name tagger works for the
    /// language, only stretches it calls a person's or a place's name
    /// count; where it doesn't, none that follows an article ("das Treffen
    /// am Bahnhof").
    nonisolated static func names(in text: String) -> [String] {
        let word = #"\p{Lu}[\p{L}'’\-]+"#
        let particle = "(?:" + particles.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")"
        guard let pattern = try? NSRegularExpression(
            pattern: #"(?:\b(\p{L}+)\s+)?\b("# + word + #"\s+"# + particle + #"\s+"# + word + #")\b"#
        ) else { return [] }
        let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return [] }
        let named = nameRanges(in: text)
        var found: [String] = []
        for match in matches {
            guard let range = Range(match.range(at: 2), in: text) else { continue }
            if let named {
                guard named.contains(where: { $0.overlaps(range) }) else { continue }
            } else if let before = Range(match.range(at: 1), in: text),
                      articles.contains(text[before].lowercased()) {
                continue
            }
            let name = String(text[range])
            if !found.contains(name) { found.append(name) }
        }
        return found
    }

    /// Words before a noun, not before a name.
    nonisolated private static let articles: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "eines",
        "zum", "zur", "beim", "vom", "im", "am", "kein", "keine", "unser", "unsere", "mein", "meine",
        "the", "a", "an", "our", "my", "this", "that",
    ]

    /// Where the language tagger sees names of people, places or
    /// organisations; nil when it has no name model for the text's
    /// language (the Simulator has none at all).
    nonisolated private static func nameRanges(in text: String) -> [Range<String.Index>]? {
        guard let language = NLLanguageRecognizer.dominantLanguage(for: text),
              NLTagger.availableTagSchemes(for: .word, language: language).contains(.nameType) else {
            return nil
        }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var ranges: [Range<String.Index>] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            if let tag, [.personalName, .placeName, .organizationName].contains(tag) {
                ranges.append(range)
            }
            return true
        }
        return ranges
    }

    /// `text` with near-misses of `hints` replaced by the hint.
    ///
    /// Careful on purpose, because a wrong "correction" is worse than none:
    /// only names of two words or more are used; the stretch of text must
    /// contain one of the name's longer words exactly, at the same end of
    /// the name ("Halden" last, "Weil" first), so a name is never pulled
    /// out of thin air; it must be within a few letters of the name; and
    /// it must not just be the name with an ending added ("Anna von Bergs").
    nonisolated static func mend(_ text: String, using hints: [String]) -> String {
        var result = text
        for hint in hints {
            // The name's parts, hyphenated ones included: an artist name
            // written like "Igel-the-Lotti-Rocker" is one word to the eye
            // but four to the recognizer, which heard it as "Igel Loti
            // Rocker" - and as one word it never qualified for mending.
            let hintWords = parts(of: hint)
            guard hintWords.count >= 2 else { continue }
            let target = letters(hint)
            guard target.count >= 8 else { continue }
            if result.range(of: hint, options: .caseInsensitive) != nil { continue }
            let firstAnchor = hintWords.first.flatMap { $0.count >= 4 ? $0.lowercased() : nil }
            let lastAnchor = hintWords.last.flatMap { $0.count >= 4 ? $0.lowercased() : nil }
            guard firstAnchor != nil || lastAnchor != nil else { continue }

            let tokens = wordRanges(in: result)
            // Windows are counted in the text's own words, where a
            // hyphenated stretch is one: from one word (all of a hyphenated
            // name heard as one, or two words run together) to one more
            // than the name has parts.
            let spaced = hint.split(whereSeparator: \.isWhitespace).count
            var best: (range: Range<String.Index>, score: Double)?
            // Up to two words fewer: the recognizer runs a name's small
            // words into their neighbours ("Amrain" for "am Rhein").
            for size in max(1, min(spaced, hintWords.count) - 2)...(hintWords.count + 1) {
                guard size <= tokens.count else { continue }
                for start in 0...(tokens.count - size) {
                    let window = Array(tokens[start..<(start + size)])
                    let span = window.first!.lowerBound..<window.last!.upperBound
                    let piece = String(result[span])
                    // Not across a sentence or a clause.
                    if piece.contains(where: { ".!?;:,".contains($0) }) { continue }
                    // The outer parts, so that a hyphenated word heard
                    // whole still shows the name's first and last part.
                    let first = parts(of: String(result[window.first!])).first?.lowercased() ?? ""
                    let last = parts(of: String(result[window.last!])).last?.lowercased() ?? ""
                    guard anchors(first, firstAnchor) || anchors(last, lastAnchor) else { continue }
                    let heard = letters(piece)
                    // The name with its letters right but split or joined
                    // differently ("Gim born"): the best match there is.
                    if heard == target, piece != hint {
                        best = (span, 2)
                        continue
                    }
                    // An inflected form of the name is the name, said right.
                    if heard.starts(with: target) { continue }
                    let distance = editDistance(heard, target)
                    let score = 1 - Double(distance) / Double(max(heard.count, target.count))
                    let close = distance > 0 && distance <= 4 && score >= 0.7
                    // A long name of three parts or more, heard by the
                    // recognizer for another language: an artist name with
                    // a German first part, said in English, came back with
                    // its first two parts respelled - seven letters off -
                    // but with the name's last word exactly, and its first
                    // and last letters right. Four in ten of the letters
                    // wrong ("from the Rocker" for "Fuchs-the-Lotti-Rocker")
                    // is not close enough.
                    let exactAnchor = (firstAnchor != nil && first == firstAnchor) || (lastAnchor != nil && last == lastAnchor)
                    let loose = distance > 0 && hintWords.count >= 3 && target.count >= 15 && size >= 2
                        && score >= 0.65 && exactAnchor
                        && heard.first == target.first && heard.last == target.last
                    guard close || loose else { continue }
                    if best == nil || score > best!.score { best = (span, score) }
                }
            }
            if let best { result.replaceSubrange(best.range, with: hint) }
        }
        return result
    }

    /// `mend`, sentence by sentence and line by line, for longer text (a
    /// recording's transcript, an answer): `mend` puts one stretch right per
    /// name, and leaves a text alone that has the name right somewhere.
    nonisolated static func mendAll(_ text: String, using hints: [String]) -> String {
        guard !hints.isEmpty, !text.isEmpty else { return text }
        var result = ""
        var current = ""
        for character in text {
            current.append(character)
            if character == "\n" || character == "." || character == "!" || character == "?" {
                result += mend(current, using: hints)
                current = ""
            }
        }
        return result + mend(current, using: hints)
    }

    /// Hints from the conversation so far, newest first, at most `limit`:
    /// the names in each original and each translation.
    nonisolated static func hints(from texts: [String], limit: Int = 24) -> [String] {
        var all: [String] = []
        for text in texts.reversed() {
            for name in names(in: text) where !all.contains(name) {
                all.append(name)
            }
        }
        return Array(all.prefix(limit))
    }

    /// The user's own word list (the recorder's vocabulary): names they
    /// want recognized. Only entries of two words or more can mend a
    /// transcript; all of them go to the recognizer as hints.
    nonisolated static func savedVocabulary() -> [String] {
        // The unit tests run inside the app, on whatever the Simulator's
        // copy of it holds. A word list left there (the UI test that
        // restores a backup brings one) put its names into the prompts
        // `ChatSendPathTests` compares, and they failed on that
        // Simulator until the app was deleted from it.
        // A test that is about a word list brings its own, under a key
        // the app never writes.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return UserDefaults.standard.stringArray(forKey: vocabularyKeyForTests) ?? []
        }
        return UserDefaults.standard.stringArray(forKey: RecordingStore.vocabularyKey) ?? []
    }

    /// Where a unit test puts the word list its chat is to have.
    nonisolated static let vocabularyKeyForTests = "recordings_custom_vocabulary_for_tests"

    // MARK: - Pieces

    /// Whether a word heard at one end of a stretch is the name's word at
    /// that end: the same word, or - for a longer word - the same but for
    /// one letter, with the same first letter. A tester's town, spelled
    /// with a double consonant, came back from the recognizer with a single
    /// one and the rest of the name run together ("Rotenburg obder" for
    /// "Rothenburg ob der Tauber" is the same kind of slip).
    nonisolated private static func anchors(_ heard: String, _ anchor: String?) -> Bool {
        guard let anchor else { return false }
        if heard == anchor { return true }
        guard anchor.count >= 5, heard.first == anchor.first else { return false }
        return editDistance(Array(heard), Array(anchor)) <= 1
    }

    /// A name's parts, split at spaces and hyphens.
    nonisolated static func parts(of text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "‐" || $0 == "‑" })
            .map(String.init)
    }

    /// Lowercased letters only: "Weil am Rhein" -> "weilamrhein".
    nonisolated private static func letters(_ text: String) -> [Character] {
        text.lowercased().filter(\.isLetter).map { $0 }
    }

    nonisolated private static func wordRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            let c = text[index]
            let inWord = c.isLetter || c == "'" || c == "’" || c == "-"
            if inWord, start == nil { start = index }
            if !inWord, let s = start {
                ranges.append(s..<index)
                start = nil
            }
            index = text.index(after: index)
        }
        if let s = start { ranges.append(s..<text.endIndex) }
        return ranges
    }

    nonisolated private static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1,
                                 previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}
