//
//  DocumentIndex.swift
//  AIGoodbye
//
//  The document brain: fully offline retrieval over attached documents.
//
//  Whole documents are extracted once, stored on disk, split into
//  overlapping chunks, and scored per question with a two-stage ranker:
//  a fast keyword pass over every chunk (works in every language, zero
//  assets), then Apple's on-device sentence embeddings over only the top
//  candidates. The best chunks become the model's context for that
//  question, so the AI can answer about a 300-page PDF without ever
//  sending a byte anywhere.
//
//  All indexing and ranking runs off the main actor: a large document
//  would otherwise freeze the UI at the exact moment the user hits send.
//

import Foundation
import NaturalLanguage
import os

/// A passage of a document, with its keyword tokens precomputed once.
/// Plain data, deliberately `nonisolated`: it is produced inside the
/// `DocumentIndex` actor and read from background ranking work, so isolating
/// its stored properties to the main actor would force a hop per field.
nonisolated struct DocumentChunk: Sendable {
    let documentName: String
    let text: String
    let position: Int
    let tokens: Set<String>
}

/// Off-main-actor store and ranker. Chunking, embedding and file I/O all
/// happen inside this actor.
actor DocumentIndex {

    static let shared = DocumentIndex()
    private init() {}

    /// Where storage failures go that used to vanish in a `try?`. A
    /// document that cannot be read contributes nothing to an answer, and
    /// without a line here nobody could tell that from a document that
    /// simply did not match the question.
    private static let log = Logger(subsystem: "com.aigoodbye.AIGoodbye", category: "Documents")

    /// Documents whose text is on disk but could not be read (the device
    /// was locked, the file is damaged). Kept so the chat can say which
    /// document an answer had to do without; see `unreadableDocuments`.
    private var unreadable: Set<UUID> = []

    /// The names of the documents among `ids` that could not be read since
    /// the last call, and forgets them: the caller tells the user once.
    func unreadableDocuments(among ids: [UUID]) -> [String] {
        let failed = ids.filter { unreadable.contains($0) }
        unreadable.subtract(failed)
        return failed.map { documentName(for: $0) ?? "document" }
    }

    /// What to tell the user about documents that could not be read, with
    /// the one thing that fixes it.
    nonisolated static func unreadableMessage(names: [String]) -> String {
        let list = names.joined(separator: ", ")
        return L10n.text("This answer could not use \(list): the app couldn't read its saved text. Try again, and if it keeps happening, attach the document once more.")
    }

    /// A document's stored text, or nil when it is gone or unreadable. A
    /// file that is simply not there is the ordinary case of a deleted
    /// document; anything else is logged and remembered.
    private func readText(for id: UUID) -> String? {
        let url = Self.textURL(for: id)
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            unreadable.remove(id)
            return text
        } catch {
            if FileManager.default.fileExists(atPath: url.path) {
                Self.log.error("Document \(id.uuidString, privacy: .public) could not be read: \(error.localizedDescription, privacy: .public)")
                unreadable.insert(id)
            }
            return nil
        }
    }

    /// Deletes one of a document's files, logging anything but "already
    /// gone": a text file that stays behind is a copy of the user's
    /// document the app no longer lists and so can no longer delete.
    private static func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            let ns = error as NSError
            if ns.domain == NSCocoaErrorDomain, ns.code == NSFileNoSuchFileError { return }
            log.error("Could not delete \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Chunk cache, bounded so a session with many documents can't grow
    /// without limit next to a multi-gigabyte model.
    ///
    /// Bounded by total characters rather than document count: a chat can
    /// reference more documents than a count-based cache holds, and then
    /// every single message re-reads and re-chunks all of them from disk.
    private var chunkCache: [UUID: [DocumentChunk]] = [:]
    private var cacheOrder: [UUID] = []
    private var cachedCharacters = 0
    private var nameCache: [UUID: String] = [:]
    private static let maxCachedCharacters = 2_000_000
    /// The words of a document, for `vocabulary(of:)`. A document's text
    /// never changes under its id, so this is worked out once.
    private var vocabularyCache: [UUID: Set<String>] = [:]
    private static let maxCachedVocabularies = 48

    /// Reused embedding models (loading one is expensive). Each is tens of
    /// megabytes, so only a couple are kept.
    private var embeddings: [NLLanguage: NLEmbedding] = [:]
    private var embeddingOrder: [NLLanguage] = []
    private static let maxCachedEmbeddings = 2

    /// Release everything re-creatable. Called on a memory warning, when the
    /// alternative is the system killing the app outright.
    func purgeCaches() {
        vocabularyCache.removeAll()
        chunkCache.removeAll()
        cacheOrder.removeAll()
        cachedCharacters = 0
        embeddings.removeAll()
        embeddingOrder.removeAll()
    }

    // MARK: - Storage

    /// Documents live in Application Support, backed up with the
    /// conversations and library entries that reference them (earlier
    /// versions excluded them, so a restored phone listed documents whose
    /// text was gone).
    static func documentsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("AiGoodbyeDocs", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            } catch {
                // Not thrown from here: `store` fails on the same folder a
                // moment later and tells the user the document was not saved.
                log.error("Documents folder not created: \(error.localizedDescription, privacy: .public)")
            }
        }
        ConversationManager.includeInBackup(dir)
        return dir
    }

    private static func textURL(for id: UUID) -> URL {
        documentsDirectory().appendingPathComponent("\(id.uuidString).txt")
    }

    private static func nameURL(for id: UUID) -> URL {
        documentsDirectory().appendingPathComponent("\(id.uuidString).name")
    }

    /// Store a document's full extracted text. Returns its id. Throws when
    /// the text cannot be written (a full disk): a document that only lived
    /// in the chunk cache worked until the next launch and then silently
    /// contributed nothing.
    func store(name: String, fullText: String) throws -> UUID {
        let id = UUID()
        let textURL = Self.textURL(for: id)
        do {
            try fullText.write(to: textURL, atomically: true, encoding: .utf8)
            try name.write(to: Self.nameURL(for: id), atomically: true, encoding: .utf8)
        } catch {
            Self.log.error("Document \(id.uuidString, privacy: .public) not stored: \(error.localizedDescription, privacy: .public)")
            Self.remove(textURL)
            Self.remove(Self.nameURL(for: id))
            throw error
        }
        // Encrypt at rest while the device is locked.
        do {
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: textURL.path
            )
        } catch {
            // The document is saved and usable; it only has the device's
            // default protection instead of the stronger one.
            Self.log.error("Document \(id.uuidString, privacy: .public) not given complete protection: \(error.localizedDescription, privacy: .public)")
        }
        cache(Self.chunk(fullText, documentName: name), for: id)
        nameCache[id] = name
        return id
    }

    /// Whether a document's text is still on disk.
    func hasDocument(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: Self.textURL(for: id).path)
    }

    func documentName(for id: UUID) -> String? {
        if let cached = nameCache[id] { return cached }
        // Harmless `try?`: a document without a readable name is shown and
        // quoted as "document"; its text is what matters.
        let name = try? String(contentsOf: Self.nameURL(for: id), encoding: .utf8)
        if let name { nameCache[id] = name }
        return name
    }

    func removeDocument(_ id: UUID) {
        if let existing = chunkCache[id] {
            cachedCharacters -= existing.reduce(0) { $0 + $1.text.count }
        }
        chunkCache[id] = nil
        cacheOrder.removeAll { $0 == id }
        nameCache[id] = nil
        vocabularyCache[id] = nil
        unreadable.remove(id)
        Self.remove(Self.textURL(for: id))
        Self.remove(Self.nameURL(for: id))
    }

    /// Delete stored text for documents no longer referenced by any chat.
    ///
    /// Anything written in the last few minutes is spared regardless. The
    /// launch sweep races the share extension's handoff: a document stored
    /// milliseconds earlier isn't attached to any conversation yet, and
    /// deleting it leaves the user looking at a document chip for a file
    /// that no longer exists.
    func removeDocuments(notIn keepIds: Set<UUID>) {
        let dir = Self.documentsDirectory()
        let cutoff = Date().addingTimeInterval(-300)
        let files: [String]
        do {
            files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        } catch {
            // Nothing is deleted then, which is the safe side: orphaned
            // text waits for the next launch's sweep.
            Self.log.error("Documents folder not listed for the sweep: \(error.localizedDescription, privacy: .public)")
            return
        }
        for file in files {
            let base = (file as NSString).deletingPathExtension
            guard let id = UUID(uuidString: base), !keepIds.contains(id) else { continue }
            let url = dir.appendingPathComponent(file)
            // Harmless `try?`: a file that will not say when it was made
            // is treated as old, like every file before this check existed.
            if let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate,
               created > cutoff {
                continue
            }
            removeDocument(id)
        }
    }

    private func cache(_ chunks: [DocumentChunk], for id: UUID) {
        if let existing = chunkCache[id] {
            cachedCharacters -= existing.reduce(0) { $0 + $1.text.count }
        }
        chunkCache[id] = chunks
        cachedCharacters += chunks.reduce(0) { $0 + $1.text.count }
        cacheOrder.removeAll { $0 == id }
        cacheOrder.append(id)
        // Evict by size, and never evict the document just added.
        while cachedCharacters > Self.maxCachedCharacters, cacheOrder.count > 1 {
            let evicted = cacheOrder.removeFirst()
            if let dropped = chunkCache[evicted] {
                cachedCharacters -= dropped.reduce(0) { $0 + $1.text.count }
            }
            chunkCache[evicted] = nil
        }
    }

    private func chunks(for id: UUID) -> [DocumentChunk] {
        if let cached = chunkCache[id] {
            // Refresh recency.
            cacheOrder.removeAll { $0 == id }
            cacheOrder.append(id)
            return cached
        }
        guard let text = readText(for: id) else { return [] }
        let name = documentName(for: id) ?? "document"
        let chunks = Self.chunk(text, documentName: name)
        cache(chunks, for: id)
        return chunks
    }

    // MARK: - What a document is about

    /// The words with a meaning in these documents, reduced the way
    /// `MemoryText.terms` reduces a question's ("prices" and "price" are
    /// one word). For telling whether a message has to do with the
    /// documents at all (`DocumentRelevance`).
    func vocabulary(of ids: [UUID]) -> Set<String> {
        var words = Set<String>()
        for id in ids {
            if let known = vocabularyCache[id] {
                words.formUnion(known)
                continue
            }
            var own = Set<String>()
            for chunk in chunks(for: id) {
                for token in chunk.tokens { own.formUnion(MemoryText.terms(of: token)) }
            }
            if vocabularyCache.count >= Self.maxCachedVocabularies { vocabularyCache.removeAll() }
            vocabularyCache[id] = own
            words.formUnion(own)
        }
        return words
    }

    /// The file names of these documents, without the ones that have none.
    func names(of ids: [UUID]) -> [String] {
        ids.compactMap { documentName(for: $0) }
    }

    // MARK: - Retrieval

    /// The most relevant document passages for a question, formatted as
    /// context for the model. Returns nil when nothing is attached or
    /// nothing matches. Runs entirely off the main actor.
    ///
    /// - Parameters:
    ///   - budget: weighted characters (CJK counted at 2.3x, like the
    ///     session budgets), so a Chinese document cannot blow the model's
    ///     window with "6000 characters" that are 6000 tokens.
    ///   - libraryIds: documents the user keeps switched on in every chat.
    ///     Unlike a document attached to this chat, they are consulted only
    ///     when a passage actually matches the question; otherwise "what's
    ///     the weather like" dragged five thousand characters of a contract
    ///     into every answer.
    func context(for question: String, documentIds: [UUID], libraryIds: Set<UUID> = [], budget: Int = 6000) -> String? {
        let attached = documentIds.filter { !libraryIds.contains($0) }
        var sections: [String] = []
        var used = 0

        // Documents attached to this chat that fit go in whole, as written.
        // Picked passages in order of relevance, each labelled "part 4" or
        // "part 5", came back from the smallest model as a summary of
        // "page 4" and "page 5" of a four-page PDF, and with the beginning
        // missing it could not say what the document actually said.
        var ranked: [DocumentChunk] = []
        if let whole = wholeTexts(of: attached, budget: budget) {
            for document in whole {
                sections.append("The user's document \"\(document.name)\", complete:\n\n\(document.text)")
                used += MLXService.weightedLength(of: document.text)
            }
        } else {
            let attachedChunks = attached.flatMap { chunks(for: $0) }
            if !attachedChunks.isEmpty {
                ranked += rank(chunks: attachedChunks, question: question)
            }
        }
        let libraryChunks = documentIds.filter { libraryIds.contains($0) }.flatMap { chunks(for: $0) }
        if !libraryChunks.isEmpty {
            ranked += rank(chunks: libraryChunks, question: question, requireMatch: true)
        }

        var picked: [DocumentChunk] = []
        for chunk in ranked {
            let cost = MLXService.weightedLength(of: chunk.text)
            if used + cost > budget { break }
            picked.append(chunk)
            used += cost
        }
        sections += Self.excerptSections(picked)
        guard !sections.isEmpty else { return nil }
        return sections.joined(separator: "\n\n---\n\n")
    }

    /// The full text of each document, when together they fit `budget`;
    /// nil when they don't (or there are none).
    private func wholeTexts(of ids: [UUID], budget: Int) -> [(name: String, text: String)]? {
        guard !ids.isEmpty else { return nil }
        var result: [(name: String, text: String)] = []
        var cost = 0
        for id in ids {
            // Cheap check first: a weighted character is at most four bytes
            // of UTF-8, so a file more than four times the budget can't fit.
            let url = Self.textURL(for: id)
            // Harmless `try?`: a size that cannot be read counts as too
            // big, and the document goes through the passage ranking.
            let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? Int.max
            guard bytes <= budget * 4 else { return nil }
            guard let text = fullText(for: id) else { continue }
            cost += MLXService.weightedLength(of: text)
            guard cost <= budget else { return nil }
            result.append((documentName(for: id) ?? "document", text))
        }
        return result.isEmpty ? nil : result
    }

    /// Picked passages grouped by document and put back in the order they
    /// appear in it, marked as excerpts - no part numbers, which read as
    /// page numbers.
    nonisolated static func excerptSections(_ chunks: [DocumentChunk]) -> [String] {
        var order: [String] = []
        var byDocument: [String: [DocumentChunk]] = [:]
        for chunk in chunks {
            if byDocument[chunk.documentName] == nil { order.append(chunk.documentName) }
            byDocument[chunk.documentName, default: []].append(chunk)
        }
        return order.map { name in
            let texts = (byDocument[name] ?? []).sorted { $0.position < $1.position }.map(\.text)
            return "Excerpts from the user's document \"\(name)\" (only the parts that match the question; the rest is not shown):\n\n"
                + texts.joined(separator: "\n\n[...]\n\n")
        }
    }

    /// A document's full extracted text, trimmed; nil when it is gone or
    /// empty.
    func fullText(for id: UUID) -> String? {
        guard let text = readText(for: id) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Chunking

    /// Overlapping chunks of roughly `size` characters, split on sentence
    /// boundaries where possible. Tokens are computed once, here, so
    /// ranking never re-tokenizes the document.
    nonisolated static func chunk(
        _ text: String,
        documentName: String,
        size: Int = 900,
        overlap: Int = 150
    ) -> [DocumentChunk] {
        let cleaned = text.replacingOccurrences(of: "\r", with: "")
        guard cleaned.count > size else {
            let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty
                ? []
                : [DocumentChunk(documentName: documentName, text: trimmed,
                                 position: 0, tokens: tokens(of: trimmed))]
        }

        var chunks: [DocumentChunk] = []
        var start = cleaned.startIndex
        var startOffset = 0
        var position = 0

        // The section each passage is in, named before it: picked for "Wann
        // war ich in den USA?", the passage with the American schools came
        // without its heading "Schul- / Hochschulbildung", and the smallest
        // model said the user had worked there.
        let headings = DocumentFacts.headings(in: cleaned)
        var headingOffsets: [(offset: Int, title: String)] = []
        if headings.count >= 2 {
            var offset = 0
            var next = 0
            for (index, line) in cleaned.components(separatedBy: "\n").enumerated() {
                if next < headings.count, headings[next].line == index {
                    headingOffsets.append((offset, headings[next].title))
                    next += 1
                }
                offset += line.count + 1
            }
        }

        while start < cleaned.endIndex {
            let hardEnd = cleaned.index(start, offsetBy: size, limitedBy: cleaned.endIndex) ?? cleaned.endIndex
            var end = hardEnd
            // Prefer to break at a sentence/paragraph boundary near the end.
            if hardEnd < cleaned.endIndex {
                let windowStart = cleaned.index(hardEnd, offsetBy: -min(200, size / 3), limitedBy: start) ?? start
                if let boundary = cleaned[windowStart..<hardEnd].lastIndex(where: { ".!?\n。！？".contains($0) }) {
                    end = cleaned.index(after: boundary)
                }
            }

            var piece = cleaned[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            let pieceOffset = startOffset + cleaned[start..<end].prefix(while: { $0.isWhitespace || $0.isNewline }).count
            if !piece.isEmpty, let heading = headingOffsets.last(where: { $0.offset <= pieceOffset }),
               !piece.hasPrefix(heading.title) {
                piece = "[Section: \(heading.title)]\n" + piece
            }
            if !piece.isEmpty {
                chunks.append(DocumentChunk(documentName: documentName, text: piece,
                                            position: position, tokens: tokens(of: piece)))
                position += 1
            }

            if end >= cleaned.endIndex { break }
            // Step back by `overlap` for context continuity, but always make
            // forward progress relative to the previous chunk start.
            let stepped = cleaned.index(end, offsetBy: -overlap, limitedBy: start)
            let newStart = (stepped.map { $0 > start } ?? false) ? stepped! : end
            startOffset += cleaned.distance(from: start, to: newStart)
            start = newStart
        }
        return chunks
    }

    // MARK: - Ranking

    /// Two-stage ranking: a cheap keyword pass over every chunk, then
    /// on-device sentence embeddings over only the best candidates (running
    /// an embedding model over hundreds of chunks would take seconds).
    ///
    /// - Parameter requireMatch: return nothing rather than the opening of
    ///   the document when no passage shares a meaningful word with the
    ///   question (library documents, which are on in every chat).
    func rank(chunks: [DocumentChunk], question: String, topK: Int = 6, requireMatch: Bool = false) -> [DocumentChunk] {
        let questionTokens = Self.tokens(of: question)
        guard !questionTokens.isEmpty else { return requireMatch ? [] : Array(chunks.prefix(topK)) }
        let questionWeight = Double(questionTokens.reduce(0) { $0 + $1.count })

        // Stage 1: keyword overlap, weighted by token length.
        var keywordScored: [(chunk: DocumentChunk, score: Double)] = []
        for chunk in chunks where !chunk.tokens.isEmpty {
            let overlap = questionTokens.intersection(chunk.tokens)
            guard !overlap.isEmpty else { continue }
            let score = overlap.reduce(0.0) { $0 + Double($1.count) } / max(questionWeight, 1)
            keywordScored.append((chunk, score))
        }
        if requireMatch {
            // Short, common words ("the", "is", "what") overlap with any
            // passage; demand that a real share of the question's letters
            // is found before a library document is pulled into the answer.
            keywordScored.removeAll { $0.score < 0.25 }
            // And that one of the words found is a word with a meaning:
            // "What is the capital of Portugal?" shares "is", "the" and
            // "of" with any English text, more than a quarter of its
            // letters, and in a project with two files about a kitchen
            // the smallest model then answered "the documents do not
            // say". The small words are `MemoryText`'s, in every app
            // language. A question made of nothing else keeps the rule
            // above.
            let meaningful = questionTokens.filter { !MemoryText.terms(of: $0).isEmpty }
            if !meaningful.isEmpty {
                keywordScored.removeAll { $0.chunk.tokens.isDisjoint(with: meaningful) }
            }
        }
        // Nothing matched by keyword: fall back to the opening of the
        // document so summaries and vague questions still have material.
        guard !keywordScored.isEmpty else { return requireMatch ? [] : Array(chunks.prefix(topK)) }

        keywordScored.sort { $0.score > $1.score }
        let candidates = Array(keywordScored.prefix(30))

        // Stage 2: semantic re-rank of the shortlist only.
        guard let embedding = embedding(for: question),
              let questionVector = embedding.vector(for: question) else {
            return candidates.prefix(topK).map(\.chunk)
        }

        let reranked = candidates.map { candidate -> (chunk: DocumentChunk, score: Double) in
            guard let vector = embedding.vector(for: String(candidate.chunk.text.prefix(512))) else {
                return candidate
            }
            return (candidate.chunk, candidate.score + 0.8 * Self.cosine(questionVector, vector))
        }

        return reranked
            .sorted { $0.score > $1.score }
            .prefix(topK)
            .map(\.chunk)
    }

    /// Cached sentence-embedding model for the question's language. Bounded:
    /// each model is tens of megabytes and they would otherwise accumulate
    /// one per language ever seen, next to a multi-gigabyte model.
    private func embedding(for text: String) -> NLEmbedding? {
        let language = NLLanguageRecognizer.dominantLanguage(for: text) ?? .english
        if let cached = embeddings[language] {
            embeddingOrder.removeAll { $0 == language }
            embeddingOrder.append(language)
            return cached
        }
        guard let model = NLEmbedding.sentenceEmbedding(for: language) else { return nil }
        embeddings[language] = model
        embeddingOrder.append(language)
        while embeddingOrder.count > Self.maxCachedEmbeddings {
            embeddings[embeddingOrder.removeFirst()] = nil
        }
        return model
    }

    nonisolated private static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0, na = 0.0, nb = 0.0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        let denom = (na.squareRoot() * nb.squareRoot())
        return denom > 0 ? dot / denom : 0
    }

    /// Lowercased word tokens, script-aware: CJK characters are kept
    /// individually so overlap works without spaces.
    nonisolated static func tokens(of text: String) -> Set<String> {
        var result = Set<String>()
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let token = text[range].lowercased()
            if token.count >= 2 {
                result.insert(token)
            } else if let scalar = token.unicodeScalars.first,
                      scalar.value >= 0x2E80 {
                // Single CJK character: keep it (they carry word-level meaning).
                result.insert(token)
            }
            return true
        }
        return result
    }
}
