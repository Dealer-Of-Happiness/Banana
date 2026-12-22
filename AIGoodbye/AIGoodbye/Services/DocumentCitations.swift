//
//  DocumentCitations.swift
//  AIGoodbye
//
//  Where a document answer comes from, to be kept with it
//  (`Message.sources`), so the chat can show a citation that opens the
//  document at the place: which document, which passage of it the model
//  was given, and, where the answer quotes the document or the app looked
//  the answer up itself, the exact words and where they stand.
//
//  Everything here is checked against the document's own text. A passage
//  is kept only where it was found in the document it is said to come
//  from, and a quote only when the words are there (exactly, or with
//  other line breaks and spacing, as a PDF's text has them). What a model
//  puts in quotation marks without it being in the document is not a
//  quote and is not stored as one: a citation that opens the document on
//  words that are not there would be worse than none.
//
//  Positions are in characters of `DocumentIndex.fullText(for:)`, the
//  text a reader of the document is shown.
//
//  Plain in, plain out, no store: it runs off the main actor and is
//  tested with texts.
//

import Foundation

nonisolated enum DocumentCitations {

    /// A document the turn could read.
    struct Document: Sendable, Equatable {
        var id: UUID
        var name: String
        /// `DocumentIndex.fullText(for:)`.
        var text: String

        init(id: UUID, name: String, text: String) {
            self.id = id
            self.name = name
            self.text = text
        }
    }

    /// A stretch of one of the documents.
    struct Span: Sendable, Equatable, Hashable {
        /// Index into the documents given.
        var document: Int
        var offset: Int
        var length: Int

        var end: Int { offset + length }
        func contains(_ other: Span) -> Bool {
            document == other.document && offset <= other.offset && other.end <= end
        }
        func overlaps(_ other: Span) -> Bool {
            document == other.document && offset < other.end && other.offset < end
        }
    }

    /// At most this many quotes are kept with one answer.
    static let maxQuotes = 5
    /// A quote longer than this is cut to its beginning: the citation
    /// points at the place, it does not repeat the document.
    static let maxQuoteLength = 400

    // MARK: - Text that can be searched

    /// A document's text with every run of whitespace as one space, and
    /// for each of its characters the position it has in the original:
    /// "exactly, or with other line breaks and spacing".
    struct Searchable: Sendable {
        let original: [Character]
        let flat: String
        /// For each character of `flat`, its index in `original`.
        let origin: [Int]

        init(_ text: String) {
            original = Array(text)
            var characters: [Character] = []
            var positions: [Int] = []
            characters.reserveCapacity(original.count)
            positions.reserveCapacity(original.count)
            var pendingSpace = false
            for (index, character) in original.enumerated() {
                if character.isWhitespace || character.isNewline {
                    pendingSpace = !characters.isEmpty
                    continue
                }
                if pendingSpace {
                    characters.append(" ")
                    // The space stands for the run that ends here.
                    positions.append(index - 1)
                    pendingSpace = false
                }
                characters.append(character)
                positions.append(index)
            }
            flat = String(characters)
            origin = positions
        }

        /// Where `needle` stands in the original, or nil when it does not.
        func find(_ needle: String) -> (offset: Int, length: Int)? {
            let wanted = Searchable.flattened(needle)
            guard !wanted.isEmpty, let range = flat.range(of: wanted) else { return nil }
            let lower = flat.distance(from: flat.startIndex, to: range.lowerBound)
            let upper = flat.distance(from: flat.startIndex, to: range.upperBound)
            guard lower < upper, upper <= origin.count else { return nil }
            let start = origin[lower]
            let end = origin[upper - 1] + 1
            return (start, end - start)
        }

        /// The original's own words at a position.
        func text(offset: Int, length: Int) -> String {
            guard offset >= 0, length > 0, offset + length <= original.count else { return "" }
            return String(original[offset..<(offset + length)])
        }

        static func flattened(_ text: String) -> String {
            text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        }
    }

    // MARK: - Where a position is

    /// The page and the section of a position in a document's text: the
    /// last "[Page N]" mark in front of it (a PDF's text carries one per
    /// page, see `ChatViewModel.extractPDFText`) and the last heading
    /// (`DocumentFacts.headings`).
    static func location(offset: Int, length: Int, in text: String) -> SourceReference.Location {
        var location = SourceReference.Location(offset: offset, length: length)
        let characters = Array(text)
        let before = String(characters[..<min(max(0, offset + 1), characters.count)])
        if let regex = try? NSRegularExpression(pattern: #"(?m)^\[Page (\d+)\]"#) {
            let ns = before as NSString
            if let last = regex.matches(in: before, range: NSRange(location: 0, length: ns.length)).last {
                location.page = Int(ns.substring(with: last.range(at: 1)))
            }
        }
        let headings = DocumentFacts.headings(in: text)
        if !headings.isEmpty {
            // The line the position is on.
            let line = before.reduce(0) { $1 == "\n" ? $0 + 1 : $0 }
            location.section = headings.last(where: { $0.line <= line })?.title
        }
        return location
    }

    // MARK: - Passages

    /// Between two documents in what `DocumentIndex.context` returns, and
    /// between two excerpts of one.
    static let documentSeparator = "\n\n---\n\n"
    static let excerptSeparator = "\n\n[...]\n\n"

    /// The stretches of the documents that `retrieved` (the passages
    /// `DocumentIndex.context` put in the prompt) is made of. A piece that
    /// is in none of the documents (the line that introduces a document, a
    /// "[Section: ...]" label) is nobody's passage and is left out.
    static func passages(in retrieved: String, documents: [Searchable], names: [String]) -> [Span] {
        var spans: [Span] = []
        func locate(_ piece: String, preferring preferred: Int?) -> Span? {
            let text = withoutSectionLabel(piece)
            guard Searchable.flattened(text).count >= 2 else { return nil }
            let order = (preferred.map { [$0] } ?? []) + documents.indices.filter { $0 != preferred }
            for index in order {
                if let found = documents[index].find(text) {
                    return Span(document: index, offset: found.offset, length: found.length)
                }
            }
            return nil
        }
        for section in retrieved.components(separatedBy: documentSeparator) {
            // The first paragraph says which document follows.
            var header = ""
            var rest = section
            if let cut = section.range(of: "\n\n") {
                header = String(section[..<cut.lowerBound])
                rest = String(section[cut.upperBound...])
            }
            let named = names.indices.filter { !names[$0].isEmpty && header.contains("\"" + names[$0] + "\"") }
                .max { names[$0].count < names[$1].count }
            // Whole first (a document given complete), then excerpt by
            // excerpt; a section without a header (a document that has
            // the separator in its own text) as it stands.
            if let whole = locate(rest, preferring: named) {
                spans.append(whole)
                continue
            }
            var found = false
            for piece in rest.components(separatedBy: excerptSeparator) {
                if let span = locate(piece, preferring: named) {
                    spans.append(span)
                    found = true
                }
            }
            if !found, let whole = locate(section, preferring: named) { spans.append(whole) }
        }
        var seen = Set<Span>()
        return spans.filter { seen.insert($0).inserted }
    }

    /// A passage without the "[Section: ...]" line `DocumentIndex.chunk`
    /// puts in front of it.
    static func withoutSectionLabel(_ piece: String) -> String {
        let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("[Section: "), let end = trimmed.firstIndex(of: "\n") else { return trimmed }
        return String(trimmed[trimmed.index(after: end)...])
    }

    // MARK: - Quotes

    /// What an answer puts in quotation marks or in a Markdown quote: the
    /// candidates for a quote of the document. Short ones are left out (a
    /// single quoted word is a name or a term, found anywhere).
    static func quotedTexts(in answer: String) -> [String] {
        var found: [String] = []
        let marks = #"["“”„«»「」『』‹›]"#
        let patterns = [
            // Across a line break too: a model wraps what it quotes.
            #"["“„«»「『‹]([^"“”„«»「」『』‹›]{4,600})["”“»«」』›]"#,
            #"(?m)^\s*>\s?(.{4,600})$"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = answer as NSString
            for match in regex.matches(in: answer, range: NSRange(location: 0, length: ns.length)) {
                let text = ns.substring(with: match.range(at: 1))
                    .replacingOccurrences(of: marks, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if isLongEnough(text, words: 3, characters: 12) { found.append(text) }
            }
        }
        return found
    }

    /// The sentences and lines of an answer, without list marks and
    /// Markdown emphasis: what may stand in the document word for word.
    static func statements(in answer: String) -> [String] {
        var result: [String] = []
        for raw in answer.components(separatedBy: .newlines) {
            let line = raw
                .replacingOccurrences(of: #"^\s*(?:[-*•+>]|\d+[.)])\s+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\*\*|__|`"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            result.append(line)
            // And its sentences, when it has more than one.
            let sentences = line.components(separatedBy: CharacterSet(charactersIn: ".!?。！？"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if sentences.count > 1 { result.append(contentsOf: sentences) }
        }
        return result
    }

    /// Enough to be a quote: `words` words and `characters` characters, or
    /// in a script without spaces a third of the characters.
    static func isLongEnough(_ text: String, words: Int, characters: Int) -> Bool {
        let flat = Searchable.flattened(text)
        if flat.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) { return flat.count >= max(4, characters / 3) }
        return flat.count >= characters && flat.split(separator: " ").count >= words
    }

    /// The quotes of an answer that are in the documents, in the order of
    /// the answer.
    ///
    /// - Parameters:
    ///   - answeredByApp: the app looked the answer up itself. Its lines
    ///     are the document's own entries more often than not, and the
    ///     dates it states are found in the document as it writes them
    ///     ("14.03.1981" for "March 14, 1981").
    static func quotes(in answer: String, documents: [Searchable], answeredByApp: Bool) -> [Span] {
        var spans: [Span] = []
        func add(_ text: String) {
            for (index, document) in documents.enumerated() {
                guard let found = document.find(text) else { continue }
                let span = Span(document: index, offset: found.offset, length: found.length)
                if !spans.contains(where: { $0.contains(span) }) {
                    spans.removeAll { span.contains($0) }
                    spans.append(span)
                }
                return
            }
        }
        for text in quotedTexts(in: answer) { add(text) }
        // Word for word without quotation marks: a whole sentence of the
        // document (from a model), a whole entry of it (from the app).
        for text in statements(in: answer).prefix(60)
        where isLongEnough(text, words: answeredByApp ? 2 : 5, characters: answeredByApp ? 8 : 30) {
            add(text)
        }
        if answeredByApp {
            for span in dateEvidence(for: answer, documents: documents) where !spans.contains(where: { $0.overlaps(span) }) {
                spans.append(span)
            }
        }
        return Array(spans.prefix(maxQuotes))
    }

    /// For each full date an answer states, the line of a document that
    /// gives that date, however the document writes it.
    static func dateEvidence(for answer: String, documents: [Searchable]) -> [Span] {
        let wanted = Set(DocumentFacts.dates(in: answer).map(\.key).filter { $0.day != nil })
        guard !wanted.isEmpty else { return [] }
        var spans: [Span] = []
        var open = wanted
        for (index, document) in documents.enumerated() {
            var offset = 0
            for line in String(document.original).components(separatedBy: "\n") {
                defer { offset += line.count + 1 }
                guard !open.isEmpty else { break }
                let keys = Set(DocumentFacts.dates(in: line).map(\.key))
                let hit = open.intersection(keys)
                guard !hit.isEmpty else { continue }
                open.subtract(hit)
                let leading = line.prefix(while: { $0.isWhitespace }).count
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                spans.append(Span(document: index, offset: offset + leading, length: trimmed.count))
            }
        }
        return spans
    }

    // MARK: - The sources of an answer

    /// What a document answer rests on, for `Message.sources`.
    ///
    /// One source for each passage of a document the model was given
    /// (`passage` says where it stands), carrying a quote when the answer
    /// quotes that passage; and one for each quote from elsewhere in a
    /// document (an answer the app looked up in the whole text).
    ///
    /// - Parameters:
    ///   - retrieved: the passages in this turn's prompt, when there were
    ///     any (`DocumentIndex.context`).
    ///   - answer: the answer as shown.
    ///   - answeredByApp: one of the app's own document answers.
    ///   - documents: the documents the turn could read, whole.
    static func sources(
        retrieved: String?,
        answer: String,
        answeredByApp: Bool,
        documents: [Document]
    ) -> [SourceReference] {
        guard !documents.isEmpty else { return [] }
        let searchable = documents.map { Searchable($0.text) }
        let passages = retrieved.map { self.passages(in: $0, documents: searchable, names: documents.map(\.name)) } ?? []
        var quotes = self.quotes(in: answer, documents: searchable, answeredByApp: answeredByApp)

        func location(_ span: Span) -> SourceReference.Location {
            self.location(offset: span.offset, length: span.length, in: documents[span.document].text)
        }
        func words(_ span: Span) -> (text: String, location: SourceReference.Location) {
            let length = min(span.length, maxQuoteLength)
            let short = Span(document: span.document, offset: span.offset, length: length)
            return (searchable[span.document].text(offset: span.offset, length: length), location(short))
        }

        var result: [SourceReference] = []
        for passage in passages {
            let document = documents[passage.document]
            var source = SourceReference(kind: .document, title: document.name, documentId: document.id, passage: location(passage))
            // The first quote that stands in this passage goes with it.
            // Not for a document given whole: there the passage is all of
            // it, and every quote would land on the one source.
            let isWhole = passage.length >= searchable[passage.document].original.count - 2 && quotes.count > 1
            if !isWhole, let index = quotes.firstIndex(where: { passage.contains($0) }) {
                let quote = words(quotes.remove(at: index))
                source.quote = quote.text
                source.quoteLocation = quote.location
            }
            result.append(source)
        }
        for span in quotes {
            let document = documents[span.document]
            let quote = words(span)
            result.append(SourceReference(
                kind: .document, title: document.name, documentId: document.id,
                quote: quote.text, quoteLocation: quote.location,
                passage: passages.first(where: { $0.contains(span) }).map(location)))
        }
        // An answer the app looked up without one of the document's own
        // lines in it (an age worked out from two dates the document
        // writes differently): the documents themselves are the source.
        if result.isEmpty, answeredByApp {
            result = documents.prefix(3).map { SourceReference(kind: .document, title: $0.name, documentId: $0.id) }
        }
        return result
    }

    // MARK: - From the stored documents

    /// The documents among `ids` that `retrieved` names (every one of
    /// them when it is nil), in the order given. A name in the passages'
    /// own lines is what says which documents a prompt drew on.
    static func ids(of ids: [UUID], namedIn retrieved: String?) async -> [UUID] {
        var result: [UUID] = []
        for id in ids {
            guard let retrieved else {
                result.append(id)
                continue
            }
            let name = await DocumentIndex.shared.documentName(for: id) ?? "document"
            if retrieved.contains("\"" + name + "\"") { result.append(id) }
        }
        return result
    }

    /// `sources(retrieved:answer:answeredByApp:documents:)` over the
    /// stored documents `ids`, read and searched off the main actor: a
    /// long PDF is hundreds of thousands of characters.
    static func sources(
        retrieved: String?,
        answer: String,
        answeredByApp: Bool,
        documentIds ids: [UUID]
    ) async -> [SourceReference] {
        var documents: [Document] = []
        for id in await self.ids(of: ids, namedIn: retrieved) {
            guard let text = await DocumentIndex.shared.fullText(for: id) else { continue }
            let name = await DocumentIndex.shared.documentName(for: id) ?? "document"
            documents.append(Document(id: id, name: name, text: text))
        }
        guard !documents.isEmpty else { return [] }
        let found = documents
        return await Task.detached(priority: .userInitiated) {
            sources(retrieved: retrieved, answer: answer, answeredByApp: answeredByApp, documents: found)
        }.value
    }
}

extension AppAnswer.Kind {
    /// The app's own answers that are read out of the chat's documents:
    /// they get the document, and the lines they rest on, as sources.
    nonisolated var restsOnDocument: Bool {
        self == .documentText || self == .documentCheck || self == .documentAnswer
    }
}
