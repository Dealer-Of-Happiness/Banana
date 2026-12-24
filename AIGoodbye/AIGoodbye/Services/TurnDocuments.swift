//
//  TurnDocuments.swift
//  AIGoodbye
//
//  Which documents a chat's turn may read and how the passages for a
//  question are found in them. Apart from `LiveTurn` (TurnPromptLive.swift)
//  because it needs nothing of the app but `DocumentIndex`: the Mac
//  evaluation harness compiles this file and searches a project's files
//  with it, as the chat does (`evals/README.md`, "Scenarios").
//
//  Also here: whether a message has to do with the chat's documents at all
//  (`DocumentRelevance`). A document attached to a chat used to go in front
//  of every later message, whole, with the line "Answer from the document
//  text above. If the answer is not in it, say that the document does not
//  say." Measured with a price list attached (`evals/RESULTS.md`, "Context
//  discipline"): asked to describe a morning walk, the 2B model answered
//  that it could not describe one, seven requests in a row (in the app it
//  had written the prices and opening hours into the walk); asked for the
//  capital of Portugal, it said it did not know.
//

import Foundation

/// How a message stands to the documents attached to its chat.
nonisolated enum DocumentRelevance: String, Sendable, Equatable {
    /// A document came with this message, or the message speaks of one
    /// ("the document", "the PDF", a file's name).
    case asked
    /// The message has words of the documents in it.
    case matches
    /// It has none, but follows a turn that read the documents and speaks
    /// of "it", "there" or of the user: "And who do I ask?".
    case followUp
    /// It has nothing to do with them, and they are left out of the turn.
    case unrelated

    var readsDocuments: Bool { self != .unrelated }

    /// The share of a request's words a document must have before a
    /// request for a text of the model's own is taken to be about it.
    /// "Describe an evening on the pier in Konstanz" has two of its three
    /// words in a boat rental's price list and is not about it; "Describe
    /// the prices" has all of them.
    static let newTextCoverage = 0.75

    /// - Parameters:
    ///   - vocabulary: the documents' words (`DocumentIndex.vocabulary`).
    ///   - names: the documents' file names.
    ///   - sentWithMessage: a document was attached with this message.
    ///   - afterDocumentTurn: the turn before read the documents.
    static func of(
        _ message: String,
        vocabulary: Set<String>,
        names: [String] = [],
        sentWithMessage: Bool = false,
        afterDocumentTurn: Bool = false
    ) -> DocumentRelevance {
        if sentWithMessage || speaksOfDocument(message, names: names) { return .asked }
        let words = Set(MemoryText.terms(of: message)).subtracting(Self.requestVerbs)
        // Nothing but small words: "And why?", "Wie viel ist das?". About
        // the documents when the turn before was.
        guard !words.isEmpty else { return afterDocumentTurn ? .followUp : .unrelated }
        let found = words.filter { word in vocabulary.contains(word) || vocabulary.contains { MemoryText.related($0, word) } }
        if TurnContext.asksForNewText(message) {
            return Double(found.count) / Double(words.count) >= newTextCoverage ? .matches : .unrelated
        }
        if !found.isEmpty { return .matches }
        // No word in common. A document says things in its own words
        // ("Installation: 480 euros" for what fitting costs), so right
        // after a turn about it a short question that points at something
        // ("it", "there") or is about the user still gets it.
        if afterDocumentTurn, words.count <= 6, pointsAtSomething(message) || MemorySelector.mentionsSelf(message) {
            return .followUp
        }
        return .unrelated
    }

    /// Whether a request for a text of the model's own ("Describe ...",
    /// "Write a poem ...") is about the documents with this vocabulary;
    /// true for every other kind of message. For the documents in the
    /// background of a chat (a project's files, the library), which are
    /// searched by their words: a description of an evening on the pier
    /// found the passages of every file with "pier" in it, and came back
    /// as a list of prices.
    static func newTextIsAbout(_ message: String, vocabulary: Set<String>, names: [String] = []) -> Bool {
        guard TurnContext.asksForNewText(message) else { return true }
        return of(message, vocabulary: vocabulary, names: names) != .unrelated
    }

    /// "The document", "the PDF", "the file", "on page 3", or one of the
    /// files by its name.
    static func speaksOfDocument(_ message: String, names: [String]) -> Bool {
        let lower = message.lowercased()
        if lower.range(of: documentWords, options: .regularExpression) != nil { return true }
        let plain = MemoryText.fold(message)
        for name in names {
            // The name without its extension: "boat-rental" for
            // "boat-rental.txt". A short name names nothing ("a.txt").
            let stem = MemoryText.fold((name as NSString).deletingPathExtension)
            if stem.count >= 4, plain.contains(stem) { return true }
        }
        return false
    }

    /// Words that name a document or a place in one, in the app's
    /// languages.
    private static let documentWords =
        #"\b(document\w*|pdf|file|files|attachment\w*|cv|resume|résumé|contract|lease|invoice|text above|"#
        + #"page \d+|section \d+|paragraph|clause|chapter|"#
        + #"dokument\w*|datei\w*|anhang|lebenslauf|vertrag\w*|rechnung|seite \d+|abschnitt|absatz|kapitel|"#
        + #"documento\w*|fichier\w*|pièce jointe|contrat|facture|archivo\w*|adjunto|contrato|factura|allegato|contratto|fattura|"#
        + #"arquivo\w*|anexo|fatura|página \d+|pagina \d+|"#
        + #"документ\w*|файл\w*|вложени\w*|договор\w*|страниц\w*|έγγραφο\w*|αρχείο\w*|σελίδα)\b"#
        + #"|書類|ファイル|文書|添付|ページ|문서|파일|첨부|페이지|文档|文件|附件|合同|文檔|檔案|合約|契約|履歷|報告|簡報|第.{1,3}[页頁]"#

    /// "It", "that", "there": words that point at something said before.
    private static func pointsAtSomething(_ message: String) -> Bool {
        if message.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) {
            return ["それ", "これ", "あれ", "そこ", "그것", "이것", "거기", "它", "这", "那", "這", "嗰", "呢"].contains { message.contains($0) }
        }
        let words = MemoryText.fold(message).split(whereSeparator: { !$0.isLetter }).map(String.init)
        return words.contains { pointers.contains($0) }
    }

    /// Folded.
    private static let pointers: Set<String> = Set("""
        it its this that these those there they them here \
        es das dies diese dieser dieses dort da darin dazu davon dafür damit \
        ce cela ça ceci il elle ils elles y là \
        eso esto ese esa ahí allí ello \
        esso questo quello ciò lì \
        isso isto esse essa aí ali ele ela \
        это этот эта эти там оно они \
        це цей ця ці там воно вони \
        αυτό αυτή αυτά εκεί
        """.split(whereSeparator: { $0.isWhitespace }).map { MemoryText.fold(String($0)) })

    /// The verbs of a request, as `MemoryText.terms` leaves them: they say
    /// what to do, not what about, and count neither for nor against a
    /// document.
    private static let requestVerbs: Set<String> = Set(
        ["describe", "write", "explain", "summarise", "summarize", "list", "give", "show", "name",
         "beschreibe", "schreibe", "schreib", "erkläre", "nenne", "zeige",
         "décris", "écris", "explique", "donne", "montre",
         "escribe", "explica", "muestra", "descrivi", "scrivi", "spiega", "mostra",
         "descreva", "escreva", "mostre",
         "опиши", "напиши", "объясни", "покажи", "поясни", "περίγραψε", "γράψε", "εξήγησε"]
            .flatMap { MemoryText.terms(of: $0) })
}

/// The documents a turn may read, and how they are searched.
nonisolated struct TurnDocuments: Sendable, Equatable {
    /// Attached to this chat, in the order they were attached.
    var attached: [UUID]
    /// Switched on in the Knowledge Library, for every chat.
    var library: [UUID]
    /// The files of the chat's project.
    var project: [UUID]

    init(attached: [UUID] = [], library: [UUID] = [], project: [UUID] = []) {
        self.attached = attached
        self.library = library
        self.project = project
    }

    /// Documents that take part in every chat the way the library's do: a
    /// passage comes along when it fits the question. Whole, on every
    /// turn, they would crowd the conversation out of the window ("what's
    /// the weather like" with five thousand characters of a contract in
    /// front).
    var background: Set<UUID> { Set(library + project).subtracting(attached) }

    /// The project's files that are neither attached to the chat nor in
    /// the library.
    var projectOnly: Set<UUID> { Set(project).subtracting(attached).subtracting(library) }

    /// Everything a question is searched in: the chat's documents first,
    /// then the library's, then the project's, each once. In a fixed
    /// order: the passages are part of the prompt, and the same question
    /// must give the same prompt.
    var searchable: [UUID] {
        var seen = Set<UUID>()
        return (attached + library + project).filter { seen.insert($0).inserted }
    }

    /// Documents attached to this chat, not the ones in the background of
    /// every chat.
    var attachedHere: [UUID] { searchable.filter { !background.contains($0) } }

    /// Room for passages, in weighted characters (about three to a
    /// token): a quarter of the window the ROUTED backend has. Apple
    /// Intelligence works in 4,096 tokens for instructions, transcript and
    /// answer together; sizing passages to the Settings context window
    /// (8K to 32K) blew that every second turn.
    static func passageBudget(windowTokens: Int) -> Int {
        min(max(300, windowTokens / 4) * 3, 12000)
    }

    /// What a turn was given to read.
    struct Found: Sendable, Equatable {
        /// For `TurnPrompt.body`: `DocumentIndex.context`.
        var text: String
        /// How the message stands to the chat's own documents; nil in a
        /// chat that has none.
        var attached: DocumentRelevance?
        /// A document attached to this chat is in the text: the next
        /// message may be a follow-up to it.
        var readAttached: Bool { attached?.readsDocuments ?? false }
    }

    /// The document text that goes with `question`, or nil when the
    /// question has nothing to do with any of the documents.
    ///
    /// - The chat's own documents, whole (or their best passages when
    ///   they are long), when the question is about them
    ///   (`DocumentRelevance`): sent with it, named in it, sharing words
    ///   with it, or a follow-up to a turn that read them.
    /// - Passages of the library's and the project's files that share
    ///   words with the question; for a request for a new text ("Describe
    ///   ...") only when most of its words are theirs.
    ///
    /// - Parameters:
    ///   - sentWithMessage: a document was attached with this message.
    ///   - afterDocumentTurn: the turn before read the chat's documents
    ///     (`Found.readAttached` of that turn).
    func find(
        for question: String,
        windowTokens: Int,
        sentWithMessage: Bool = false,
        afterDocumentTurn: Bool = false
    ) async -> Found? {
        let behind = background
        let own = attachedHere
        var ids = searchable
        var relevance: DocumentRelevance?
        if !own.isEmpty {
            let verdict = DocumentRelevance.of(
                question,
                vocabulary: await DocumentIndex.shared.vocabulary(of: own),
                names: await DocumentIndex.shared.names(of: own),
                sentWithMessage: sentWithMessage, afterDocumentTurn: afterDocumentTurn)
            relevance = verdict
            if !verdict.readsDocuments { ids.removeAll { !behind.contains($0) } }
        }
        let others = ids.filter { behind.contains($0) }
        if !others.isEmpty, TurnContext.asksForNewText(question) {
            let about = DocumentRelevance.newTextIsAbout(
                question,
                vocabulary: await DocumentIndex.shared.vocabulary(of: others),
                names: await DocumentIndex.shared.names(of: others))
            if !about { ids.removeAll { behind.contains($0) } }
        }
        guard !ids.isEmpty,
              let text = await DocumentIndex.shared.context(
                for: question, documentIds: ids, libraryIds: behind,
                budget: Self.passageBudget(windowTokens: windowTokens))
        else { return nil }
        return Found(text: text, attached: relevance)
    }

    /// The passages that go with `question` (`find`), or nil when no
    /// document has one that fits.
    func passages(
        for question: String,
        windowTokens: Int,
        sentWithMessage: Bool = false,
        afterDocumentTurn: Bool = false
    ) async -> String? {
        await find(
            for: question, windowTokens: windowTokens, sentWithMessage: sentWithMessage,
            afterDocumentTurn: afterDocumentTurn)?.text
    }
}
