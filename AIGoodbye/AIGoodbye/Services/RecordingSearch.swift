//
//  RecordingSearch.swift
//  AIGoodbye
//
//  Finding things in recordings: a search over every title, transcript and
//  summary, and "Ask your recordings", which answers a question from all
//  transcripts at once and shows the passages the answer rests on.
//
//  Asking reuses what document questions already use: `DocumentIndex` cuts
//  the transcripts into passages and ranks them against the question, the
//  best ones are handed to the model with the lead that was measured to
//  work for documents (`evals/RESULTS.md`), and the app does what it can
//  do exactly. When no passage matches, the app says so itself instead of
//  letting a small model guess; the sources are listed by the app from the
//  passages it picked, never by the model; and numbers in the answer that
//  are in none of those passages are pointed out underneath it.
//

import Foundation

nonisolated enum RecordingSearch {

    /// What search and asking need of a recording. Plain values, so the
    /// work can run off the main actor.
    struct Entry: Identifiable, Equatable, Sendable {
        var id: UUID
        var title: String
        var createdAt: Date
        var transcript: String
        var summary: String
        var segments: [TranscriptSegment]

        init(id: UUID, title: String, createdAt: Date, transcript: String,
             summary: String = "", segments: [TranscriptSegment] = []) {
            self.id = id
            self.title = title
            self.createdAt = createdAt
            self.transcript = transcript
            self.summary = summary
            self.segments = segments
        }
    }

    enum Field: Equatable, Sendable { case title, summary, transcript }

    struct Hit: Identifiable, Equatable, Sendable {
        /// The recording's id.
        var id: UUID
        /// Where the words were found first: the title, else the
        /// transcript, else the summary.
        var field: Field
        /// The text around the first match, for the result row. Nil when
        /// the title alone matched.
        var snippet: String?
    }

    /// Recordings that contain every word of `query` somewhere in their
    /// title, transcript or summary, in the order given. Upper and lower
    /// case and accents make no difference ("uber" finds "über").
    static func search(_ query: String, in entries: [Entry]) -> [Hit] {
        let words = terms(of: query)
        guard !words.isEmpty else { return entries.map { Hit(id: $0.id, field: .title, snippet: nil) } }
        let phrase = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        var hits: [Hit] = []
        for entry in entries {
            let title = folded(entry.title)
            let transcript = folded(entry.transcript)
            let summary = folded(entry.summary)
            guard words.allSatisfy({ title.contains($0) || transcript.contains($0) || summary.contains($0) }) else {
                continue
            }
            // The row shows the passage, so the body is looked at before
            // the title: "budget" in the title says less than the sentence
            // it was said in.
            if let snippet = snippet(of: entry.transcript, phrase: phrase, words: words) {
                hits.append(Hit(id: entry.id, field: .transcript, snippet: snippet))
            } else if let snippet = snippet(of: entry.summary, phrase: phrase, words: words) {
                hits.append(Hit(id: entry.id, field: .summary, snippet: snippet))
            } else {
                hits.append(Hit(id: entry.id, field: .title, snippet: nil))
            }
        }
        return hits
    }

    /// The words of a query, folded for comparison.
    static func terms(of query: String) -> [String] {
        folded(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// Lower case, without accents, in the app's language.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: L10n.locale)
    }

    /// About a line of `text` around the first place the query is found
    /// (the whole phrase if it is there, otherwise its first word that is).
    static func snippet(of text: String, phrase: String, words: [String], radius: Int = 70) -> String? {
        guard !text.isEmpty else { return nil }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        var found = phrase.isEmpty ? nil : text.range(of: phrase, options: options, locale: L10n.locale)
        if found == nil {
            for word in words {
                if let range = text.range(of: word, options: options, locale: L10n.locale) {
                    found = range
                    break
                }
            }
        }
        guard let match = found else { return nil }
        var start = text.index(match.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        var end = text.index(match.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        // Whole words at both ends.
        if start > text.startIndex, let space = text[start..<match.lowerBound].firstIndex(where: { $0.isWhitespace }) {
            start = text.index(after: space)
        }
        if end < text.endIndex, let space = text[match.upperBound..<end].lastIndex(where: { $0.isWhitespace }) {
            end = space
        }
        let middle = text[start..<end]
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return (start > text.startIndex ? "…" : "") + middle + (end < text.endIndex ? "…" : "")
    }
}

extension Recording {
    /// This recording as search and "Ask your recordings" see it.
    var searchEntry: RecordingSearch.Entry {
        RecordingSearch.Entry(id: id, title: title, createdAt: createdAt, transcript: transcript,
                              summary: summary ?? "", segments: segments ?? [])
    }
}

// MARK: - Ask your recordings

nonisolated enum RecordingAsk {

    /// A passage an answer rests on, as shown under it.
    struct Source: Identifiable, Equatable, Sendable {
        var id: String { "\(recordingId.uuidString)-\(position)" }
        var recordingId: UUID
        var title: String
        var createdAt: Date
        /// The sentences of the passage that bear on the question, word for
        /// word as they are in the transcript.
        var quote: String
        /// Where in the audio the quote begins, when the recording has
        /// word times.
        var time: TimeInterval?
        /// The passage's place in its transcript (for a stable order).
        var position: Int
    }

    /// The passages picked for a question, and the text the model is given.
    struct Material: Equatable, Sendable {
        var context: String
        var sources: [Source]
    }

    struct Answer: Equatable, Sendable {
        var text: String
        var sources: [Source]
        /// The app wrote this itself (nothing was found); no model ran.
        var answeredByApp: Bool
        /// Numbers in the answer that are in none of the passages.
        var unsupported: [String]
    }

    enum AskError: LocalizedError, Equatable {
        case engineBusy
        case modelNotDownloaded(String)

        var errorDescription: String? {
            switch self {
            case .engineBusy:
                return L10n.text("The AI is busy with another task. Try again in a moment.")
            case .modelNotDownloaded(let name):
                return L10n.text("Answering needs the \(name) model. Download it from the chat screen first.")
            }
        }
    }

    /// The system prompt. The summarizer's, for the same reason: the
    /// assistant's own introduces the app and its developer, and a small
    /// model then answers about them instead of the recordings.
    static func instructions(language: AppLanguage?) -> String {
        var text = """
        You answer questions about the user's recordings from excerpts of their transcripts. \
        Use only what the excerpts say. Never add names, places, dates or numbers that are not in them. \
        Be brief.
        """
        if let language, language != .automatic { text += " Write in \(language.englishName)." }
        return text
    }

    /// The lead in front of the question, word for word the one measured
    /// for documents: with it the small models said "the document does not
    /// say" instead of inventing (absent answers 64% to 100% on the 2B).
    static let lead = "Answer from the document text above. If the answer is not in it, say that the document does not say."

    /// The name a recording goes by in front of the model, and the key a
    /// picked passage is traced back with.
    static func label(for entry: RecordingSearch.Entry) -> String {
        let title = entry.title.replacingOccurrences(of: "\"", with: "'")
        return "recording \(title) (\(entry.createdAt.aigFormatted(date: .abbreviated, time: .shortened)))"
    }

    /// The passages of all transcripts that match the question, best first
    /// within `budget` weighted characters, or nil when none does.
    static func material(for question: String, in entries: [RecordingSearch.Entry],
                         budget: Int = 4500, topK: Int = 6) async -> Material? {
        var chunks: [DocumentChunk] = []
        var owners: [String: RecordingSearch.Entry] = [:]
        for (index, entry) in entries.enumerated() where !entry.transcript.isEmpty {
            // Two recordings with the same title in the same minute still
            // need names of their own.
            var name = label(for: entry)
            if owners[name] != nil { name += " [\(index + 1)]" }
            owners[name] = entry
            chunks += DocumentIndex.chunk(entry.transcript, documentName: name)
        }
        guard !chunks.isEmpty else { return nil }
        // Like a library document: only passages that really share words
        // with the question, never "the opening of something" as a guess.
        let ranked = await DocumentIndex.shared.rank(chunks: chunks, question: question, topK: topK, requireMatch: true)
        var picked: [DocumentChunk] = []
        var used = 0
        for chunk in ranked {
            let cost = MLXService.weightedLength(of: chunk.text)
            if used + cost > budget { break }
            picked.append(chunk)
            used += cost
        }
        guard !picked.isEmpty else { return nil }
        let questionTokens = DocumentIndex.tokens(of: question)
        let sources = picked.compactMap { chunk -> Source? in
            guard let entry = owners[chunk.documentName] else { return nil }
            let quote = bestQuote(in: chunk.text, for: questionTokens)
            return Source(recordingId: entry.id, title: entry.title, createdAt: entry.createdAt,
                          quote: quote, time: time(of: quote, in: entry.segments), position: chunk.position)
        }
        return Material(context: DocumentIndex.excerptSections(picked).joined(separator: "\n\n---\n\n"),
                        sources: sources)
    }

    /// What the model is asked: the passages, the lead, the question.
    static func prompt(question: String, material: Material) -> String {
        "\(material.context)\n\n\(lead)\n\(question)"
    }

    /// The part of a passage to quote under the answer: the sentence that
    /// shares the most with the question, with its neighbour while there is
    /// room. Always text of the transcript itself.
    static func bestQuote(in passage: String, for questionTokens: Set<String>, limit: Int = 260) -> String {
        // A passage may carry the name of its section in front (see
        // `DocumentIndex.chunk`); that is not something anybody said.
        var body = passage
        if body.hasPrefix("[Section: "), let end = body.firstIndex(of: "\n") {
            body = String(body[body.index(after: end)...])
        }
        let sentences = sentences(in: body)
        guard sentences.count > 1 else { return clipped(body, to: limit) }
        var best = 0
        var bestScore = -1
        for (index, sentence) in sentences.enumerated() {
            let score = DocumentIndex.tokens(of: sentence).intersection(questionTokens)
                .reduce(0) { $0 + $1.count }
            if score > bestScore {
                bestScore = score
                best = index
            }
        }
        var quote = sentences[best]
        var next = best + 1
        while next < sentences.count, quote.count + sentences[next].count + 1 <= limit {
            quote += " " + sentences[next]
            next += 1
        }
        return clipped(quote, to: limit)
    }

    static func sentences(in text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        let enders: Set<Character> = [".", "!", "?", "。", "！", "？", "\n"]
        for character in text {
            current.append(character)
            if enders.contains(character) {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { sentences.append(trimmed) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { sentences.append(tail) }
        return sentences
    }

    private static func clipped(_ text: String, to limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let cut = trimmed.prefix(limit)
        let end = cut.lastIndex(where: { $0.isWhitespace }) ?? cut.endIndex
        return String(cut[..<end]) + "…"
    }

    /// When the quote was said: the start of the timed piece its first
    /// words are in.
    static func time(of quote: String, in segments: [TranscriptSegment]) -> TimeInterval? {
        let opening = quote.split(separator: " ").prefix(4).joined(separator: " ")
        guard opening.count >= 8 else { return nil }
        return segments.first { $0.text.contains(opening) }?.start
            ?? segments.first { opening.hasPrefix($0.text.suffix(min($0.text.count, opening.count))) }?.start
    }

    /// Numbers in `answer` that occur neither in the passages nor in the
    /// question: the one kind of invention that can be found exactly. A
    /// single digit is let through (lists, "2 people").
    static func unsupportedNumbers(in answer: String, context: String, question: String) -> [String] {
        let known = Set(numbers(in: context).map(\.digits) + numbers(in: question).map(\.digits))
        var seen = Set<String>()
        var missing: [String] = []
        for number in numbers(in: answer) where number.digits.count >= 2 {
            guard !known.contains(number.digits), !seen.contains(number.digits) else { continue }
            // "3200" for "3.200" or "3,200" is the same number.
            seen.insert(number.digits)
            missing.append(number.written)
        }
        return missing
    }

    /// Runs of digits, with the separators people write inside numbers.
    static func numbers(in text: String) -> [(written: String, digits: String)] {
        var result: [(String, String)] = []
        var current = ""
        func close() {
            let written = current.trimmingCharacters(in: CharacterSet(charactersIn: ".,:'"))
            let digits = written.filter(\.isNumber)
            if !digits.isEmpty { result.append((written, digits)) }
            current = ""
        }
        for character in text {
            if character.isNumber {
                current.append(character)
            } else if ".,:'".contains(character), !current.isEmpty {
                current.append(character)
            } else if !current.isEmpty {
                close()
            }
        }
        if !current.isEmpty { close() }
        return result
    }

    /// The language the app's own sentences and the model's answer are in.
    static func replyLanguage(appLanguage: AppLanguage) -> AppLanguage {
        if appLanguage != .automatic { return appLanguage }
        return L10n.deviceLanguageCode.flatMap(RecordingSummarizer.language(forCode:)) ?? .english
    }

    /// Answer `question` from the transcripts in `entries`.
    @MainActor
    static func answer(question: String, in entries: [RecordingSearch.Entry],
                       engine: ChatEngine, appLanguage: AppLanguage) async throws -> Answer {
        let language = replyLanguage(appLanguage: appLanguage)
        let phrases = Phrases.for(language)
        guard entries.contains(where: { !$0.transcript.isEmpty }) else {
            return Answer(text: phrases.noTranscripts, sources: [], answeredByApp: true, unsupported: [])
        }
        guard let material = await material(for: question, in: entries) else {
            // Nothing to answer from. Said by the app: handed nothing, a
            // small model answers anyway.
            return Answer(text: phrases.nothingFound, sources: [], answeredByApp: true, unsupported: [])
        }
        try Task.checkCancellation()

        let model: AIModel
        #if targetEnvironment(simulator)
        // No model can be downloaded in the Simulator, where the engine
        // answers every on-device request with a canned echo. Any on-device
        // model reaches it, so the screen can be walked through there.
        model = (try? engine.route(hasImage: false, requiresDownloaded: false)) ?? AIModel.recommendedDownloadModel
        #else
        do {
            // Never start a download from here: the chat screen owns that
            // (consent, progress, Wi-Fi), as for summaries.
            model = try engine.route(hasImage: false, requiresDownloaded: true)
        } catch let error as ChatEngine.RouteError {
            switch error {
            case .needsDownloadConsent(let missing), .visionNeedsDownloadedModel(let missing):
                throw AskError.modelNotDownloaded(missing.name)
            case .nothingAvailable:
                throw error
            }
        }
        #endif
        // Only one utility may own the engine (see `RecordingSummarizer`).
        guard engine.claimUtility() else { throw AskError.engineBusy }
        defer { engine.releaseUtility() }

        let request = prompt(question: question, material: material)
        try await engine.startCleanSession(model: model, instructions: instructions(language: language))
        var text = ""
        let blocksCJK = ScriptGuard.blocksCJK(replyLanguage: language, prompt: request, hasImage: false)
        let blocksCyrillic = ScriptGuard.blocksCyrillic(replyLanguage: language, prompt: request, hasImage: false)
        for try await snapshot in engine.respondStream(model: model, prompt: request, image: nil,
                                                       blocksCJK: blocksCJK, blocksCyrillic: blocksCyrillic) {
            text = snapshot
        }
        try Task.checkCancellation()
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let unsupported = unsupportedNumbers(in: text, context: material.context, question: question)
        return Answer(text: text, sources: material.sources, answeredByApp: false, unsupported: unsupported)
    }
}

// MARK: - The app's own sentences

nonisolated extension RecordingAsk {

    /// What the app says itself when asked about recordings, in every app
    /// language.
    struct Phrases: Sendable {
        /// No recording has a transcript yet.
        let noTranscripts: String
        /// No passage of any transcript matches the question.
        let nothingFound: String
        /// In front of the numbers that are in no quoted passage.
        let notInPassages: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            switch language {
            case .german:
                return Phrases(
                    noTranscripts: "Es gibt noch keine Aufnahme mit Transkript, in der ich suchen könnte.",
                    nothingFound: "Dazu habe ich in deinen Aufnahmen nichts gefunden. Versuch es mit einem Wort, das in der Aufnahme gefallen ist.",
                    notInPassages: "Steht in keiner der zitierten Stellen, bitte prüfen:"
                )
            case .french:
                return Phrases(
                    noTranscripts: "Aucun enregistrement n'a encore de transcription dans laquelle chercher.",
                    nothingFound: "Je n'ai rien trouvé à ce sujet dans vos enregistrements. Essayez avec un mot qui a été prononcé dans l'enregistrement.",
                    notInPassages: "Absent des passages cités, à vérifier :"
                )
            case .spanish:
                return Phrases(
                    noTranscripts: "Todavía no hay ninguna grabación con transcripción en la que buscar.",
                    nothingFound: "No he encontrado nada sobre esto en tus grabaciones. Prueba con una palabra que se haya dicho en la grabación.",
                    notInPassages: "No aparece en los pasajes citados, compruébalo:"
                )
            case .italian:
                return Phrases(
                    noTranscripts: "Non c'è ancora nessuna registrazione con una trascrizione in cui cercare.",
                    nothingFound: "Non ho trovato nulla al riguardo nelle tue registrazioni. Prova con una parola che è stata detta nella registrazione.",
                    notInPassages: "Non compare nei passaggi citati, da verificare:"
                )
            case .portuguese:
                return Phrases(
                    noTranscripts: "Ainda não há nenhuma gravação com transcrição para pesquisar.",
                    nothingFound: "Não encontrei nada sobre isso nas suas gravações. Tente com uma palavra que foi dita na gravação.",
                    notInPassages: "Não aparece nos trechos citados, confira:"
                )
            case .russian:
                return Phrases(
                    noTranscripts: "Пока нет ни одной записи с расшифровкой, в которой можно искать.",
                    nothingFound: "В ваших записях я ничего об этом не нашёл. Попробуйте слово, которое прозвучало в записи.",
                    notInPassages: "Этого нет в приведённых отрывках, проверьте:"
                )
            case .ukrainian:
                return Phrases(
                    noTranscripts: "Поки що немає жодного запису з розшифровкою, у якій можна шукати.",
                    nothingFound: "У ваших записах я нічого про це не знайшов. Спробуйте слово, яке прозвучало в записі.",
                    notInPassages: "Цього немає в наведених уривках, перевірте:"
                )
            case .greek:
                return Phrases(
                    noTranscripts: "Δεν υπάρχει ακόμη ηχογράφηση με απομαγνητοφώνηση για αναζήτηση.",
                    nothingFound: "Δεν βρήκα τίποτα σχετικό στις ηχογραφήσεις σου. Δοκίμασε με μια λέξη που ειπώθηκε στην ηχογράφηση.",
                    notInPassages: "Δεν υπάρχει στα αποσπάσματα που παρατίθενται, έλεγξέ το:"
                )
            case .japanese:
                return Phrases(
                    noTranscripts: "検索できる文字起こし付きの録音がまだありません。",
                    nothingFound: "録音の中にこれについての内容は見つかりませんでした。録音の中で実際に話された言葉で試してみてください。",
                    notInPassages: "引用した箇所にはありません。確認してください:"
                )
            case .korean:
                return Phrases(
                    noTranscripts: "검색할 수 있는 전사문이 있는 녹음이 아직 없어요.",
                    nothingFound: "녹음에서 이에 대한 내용을 찾지 못했어요. 녹음에서 실제로 나온 단어로 다시 시도해 보세요.",
                    notInPassages: "인용한 부분에 없는 내용이에요. 확인해 주세요:"
                )
            case .mandarin:
                return Phrases(
                    noTranscripts: "还没有带转写文字的录音可供搜索。",
                    nothingFound: "我在你的录音里没有找到相关内容。试试用录音中说过的词来问。",
                    notInPassages: "引用的片段中没有这些内容，请核对："
                )
            case .traditionalChinese:
                return Phrases(
                    noTranscripts: "還沒有附逐字稿的錄音可以搜尋。",
                    nothingFound: "我在你的錄音裡找不到相關的內容。試試用錄音中實際說過的字詞來問。",
                    notInPassages: "引用的段落中沒有這些內容，請確認："
                )
            case .cantonese:
                return Phrases(
                    noTranscripts: "仲未有附帶逐字稿嘅錄音可以搜尋。",
                    nothingFound: "我喺你嘅錄音入面搵唔到相關內容。試下用錄音入面講過嘅字詞嚟問。",
                    notInPassages: "引用嘅片段入面冇呢啲內容，請核對："
                )
            case .english, .automatic:
                return Phrases(
                    noTranscripts: "There is no recording with a transcript to search yet.",
                    nothingFound: "I found nothing about this in your recordings. Try a word that was said in the recording.",
                    notInPassages: "Not in any of the quoted passages, please check:"
                )
            }
        }
    }
}
