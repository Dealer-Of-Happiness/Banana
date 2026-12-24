//
//  ChatViewModel+Details.swift
//  AIGoodbye
//
//  What the chat says about an answer besides its text: what it rests on
//  (the chips under it), who wrote it and how fast (the details sheet and
//  the optional speed beside the time), and two things that can go wrong
//  around it: a model that did not fit, and a document that could not be
//  read.
//

import SwiftUI

// MARK: - Source chips

/// One chip under an answer. The remembered facts share a chip ("Used 2
/// memories"); every other source has its own.
struct SourceChip: Identifiable, Equatable {
    enum Content: Equatable {
        case memories([String])
        case source(SourceReference)
    }

    let id: String
    let content: Content
    /// What the chip says.
    let title: String
    let symbol: String
    /// What VoiceOver adds in front of the title, so "lease.pdf, page 3"
    /// is heard as a source and not as a file to open.
    let spokenKind: String

    var kind: SourceReference.Kind {
        switch content {
        case .memories: return .memory
        case .source(let source): return source.kind
        }
    }
}

/// What the details sheet shows for one message. Plain values, taken
/// from the message once: the sheet outlives a regenerate or a branch
/// switch that replaces the message underneath it.
struct MessageDetails: Identifiable, Equatable {
    let id: UUID
    var isAnswer: Bool
    var date: Date
    /// The model that wrote the answer; nil when the app answered itself
    /// or the message was saved before 4.0.
    var modelName: String?
    /// Which part of the app answered, in words; nil for the model's.
    var answeredBy: String?
    var stats: GenerationStats?
    /// "2 of 3" for an answer with versions.
    var version: String?
    var attachmentNames: [String]
    var sourceCount: Int
    /// What "Copy as Markdown" puts on the clipboard.
    var markdown: String
}

extension ChatViewModel {

    // MARK: - Sources

    /// The chips for an answer's sources, in the order the answer got
    /// them, the same source never twice.
    nonisolated static func sourceChips(for sources: [SourceReference]) -> [SourceChip] {
        var chips: [SourceChip] = []
        var seen = Set<String>()
        let memories = sources.filter { $0.kind == .memory }.map(\.title)
        var memoriesPlaced = false
        for source in sources {
            if source.kind == .memory {
                guard !memoriesPlaced else { continue }
                memoriesPlaced = true
                chips.append(SourceChip(
                    id: "memories", content: .memories(memories),
                    title: memories.count == 1
                        ? L10n.text("Used 1 memory") : L10n.text("Used \(memories.count) memories"),
                    symbol: "brain.head.profile", spokenKind: ""))
                continue
            }
            // The same passage of the same document cited twice is one chip.
            // And two exchanges from the same earlier chat are one chip
            // for that chat.
            let key = source.kind == .chat
                ? [source.kind.rawValue, source.conversationId?.uuidString ?? source.title].joined(separator: "|")
                : [source.kind.rawValue, source.documentId?.uuidString ?? "", source.title,
                   source.quote ?? "", source.url?.absoluteString ?? ""].joined(separator: "|")
            guard seen.insert(key).inserted else { continue }
            chips.append(SourceChip(
                id: source.id.uuidString, content: .source(source),
                title: chipTitle(for: source), symbol: symbol(for: source), spokenKind: spokenKind(for: source.kind)))
        }
        return chips
    }

    nonisolated static func chipTitle(for source: SourceReference) -> String {
        switch source.kind {
        case .document:
            let name = source.title.isEmpty ? L10n.text("Document") : source.title
            if let page = source.quoteLocation?.page { return name + " · " + L10n.text("Page \(page)") }
            return name
        case .web:
            if !source.title.isEmpty { return source.title }
            return source.url?.host() ?? L10n.text("Web page")
        case .tool:
            return toolName(source.title)
        case .project:
            return source.title.isEmpty ? L10n.text("Project") : source.title
        case .picture:
            return source.title.isEmpty ? L10n.text("Picture") : source.title
        case .app:
            return source.title.isEmpty ? "AiGoodbye" : source.title
        case .memory:
            return source.title
        case .chat:
            // The earlier chat by its name: where the answer's facts
            // come from when they are in no document and no memory.
            return source.title.isEmpty ? L10n.text("Earlier chat") : L10n.text("Earlier chat: \(source.title)")
        }
    }

    /// A tool source is stored under the tool's stable name
    /// (`ToolResult.Tool`); anything else is shown as it is.
    nonisolated static func toolName(_ stored: String) -> String {
        switch ToolResult.Tool(rawValue: stored) {
        case .calculator: return L10n.text("Calculator")
        case .dates: return L10n.text("Date calculation")
        case .units: return L10n.text("Unit conversion")
        case .none: return stored.isEmpty ? L10n.text("Calculation") : stored
        }
    }

    nonisolated static func symbol(for source: SourceReference) -> String {
        switch source.kind {
        case .document: return documentSymbol(for: source.title)
        case .picture: return "photo"
        case .web: return "globe"
        case .tool:
            switch ToolResult.Tool(rawValue: source.title) {
            case .dates: return "calendar"
            case .units: return "ruler"
            default: return "function"
            }
        case .memory: return "brain.head.profile"
        case .project: return "folder"
        case .app: return "app.badge.checkmark"
        case .chat: return "clock.arrow.circlepath"
        }
    }

    nonisolated static func spokenKind(for kind: SourceReference.Kind) -> String {
        switch kind {
        case .document: return L10n.text("Source, document")
        case .picture: return L10n.text("Source, picture")
        case .web: return L10n.text("Source, web page")
        case .tool: return L10n.text("Source, worked out by the app")
        case .memory: return L10n.text("Source, memory")
        case .project: return L10n.text("Source, project")
        case .app: return L10n.text("Source, the app")
        case .chat: return L10n.text("Source, earlier chat")
        }
    }

    /// Where a source's quote stands in the document's stored text.
    ///
    /// The stored position is used when the text there still is the
    /// quote; a document attached again, or read by a newer version of
    /// the reader, may have shifted, and then the words are looked for:
    /// exactly, then with any run of white space matching any other (a
    /// quote taken across a line break), then by its opening words. With
    /// no quote at all, a page number still finds the page.
    nonisolated static func passageRange(of source: SourceReference, in text: String) -> Range<String.Index>? {
        let quote = source.quote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let offset = source.quoteLocation?.offset, let length = source.quoteLocation?.length,
           offset >= 0, length > 0,
           let start = text.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex),
           let end = text.index(start, offsetBy: length, limitedBy: text.endIndex) {
            let stored = start..<end
            if quote.isEmpty || squeezed(String(text[stored])) == squeezed(quote) { return stored }
        }
        if !quote.isEmpty {
            let page = source.quoteLocation?.page.flatMap { pageRange($0, in: text) }
            // On its page first: the same sentence can stand on several.
            for scope in [page, text.startIndex..<text.endIndex].compactMap({ $0 }) {
                if let found = text.range(of: quote, options: [.caseInsensitive, .diacriticInsensitive], range: scope) {
                    return found
                }
                if let found = flexibleRange(of: quote, in: text, range: scope) { return found }
            }
            let opening = quote.split(whereSeparator: \.isWhitespace).prefix(8).joined(separator: " ")
            if opening.count >= 16, opening.count < quote.count,
               let found = flexibleRange(of: opening, in: text, range: text.startIndex..<text.endIndex) {
                return found
            }
        }
        if let page = source.quoteLocation?.page, let whole = pageRange(page, in: text) {
            // The page's heading line: somewhere to scroll to.
            let lineEnd = text[whole].firstIndex(of: "\n") ?? whole.upperBound
            return whole.lowerBound..<lineEnd
        }
        return nil
    }

    /// Lower case, every run of white space one space.
    nonisolated static func squeezed(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private nonisolated static func flexibleRange(
        of quote: String, in text: String, range: Range<String.Index>
    ) -> Range<String.Index>? {
        let words = quote.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty else { return nil }
        return text.range(
            of: words.joined(separator: #"\s+"#), options: [.regularExpression, .caseInsensitive], range: range)
    }

    /// The part of a PDF's stored text that is page `page`: the reader
    /// writes "[Page 3]" in front of each page (`extractTextFromPDF`).
    nonisolated static func pageRange(_ page: Int, in text: String) -> Range<String.Index>? {
        guard let marker = text.range(of: "[Page \(page)]") else { return nil }
        let next = text.range(of: "[Page \(page + 1)]", range: marker.upperBound..<text.endIndex)
        return marker.lowerBound..<(next?.lowerBound ?? text.endIndex)
    }

    // MARK: - Details

    /// How fast an answer was written, in words: "23 tokens per second".
    nonisolated static func speedText(_ stats: GenerationStats) -> String {
        let rate = rateText(stats.rate)
        switch stats.unit {
        case .tokens: return L10n.text("\(rate) tokens per second")
        case .characters: return L10n.text("\(rate) characters per second")
        }
    }

    /// The same beside the time under an answer, where there is room for
    /// a few characters: "23 tok/s".
    nonisolated static func shortSpeedText(_ stats: GenerationStats) -> String {
        let rate = rateText(stats.rate)
        switch stats.unit {
        case .tokens: return L10n.text("\(rate) tok/s")
        case .characters: return L10n.text("\(rate) char/s")
        }
    }

    /// One decimal below ten, where it tells a slow model from a very
    /// slow one; whole numbers above.
    nonisolated static func rateText(_ rate: Double) -> String {
        let value = max(0, rate)
        return value < 10
            ? value.formatted(.number.precision(.fractionLength(1)).locale(L10n.locale))
            : value.formatted(.number.precision(.fractionLength(0)).locale(L10n.locale))
    }

    /// "1.4 s", "12 s", "2 min 5 s".
    nonisolated static func secondsText(_ seconds: TimeInterval) -> String {
        let value = max(0, seconds)
        if value < 10 {
            return Duration.milliseconds(Int64((value * 10).rounded()) * 100)
                .formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1))
                    .locale(L10n.locale))
        }
        return Duration.seconds(Int64(value.rounded()))
            .formatted(.units(allowed: [.minutes, .seconds], width: .narrow).locale(L10n.locale))
    }

    /// Which part of the app wrote an answer, in words, from the name its
    /// responder stored (`AppAnswer.Kind`). A name this version does not
    /// know (an answer synced from a newer one) is still "the app".
    nonisolated static func answeredByText(_ stored: String?) -> String? {
        guard let stored, !stored.isEmpty else { return nil }
        switch AppAnswer.Kind(rawValue: stored) {
        case .memory:
            return L10n.text("The app's memory")
        case .documentText, .documentCheck, .documentAnswer:
            return L10n.text("The app, from your document")
        case .logoName, .textPresence, .pictureText, .shownText, .statements:
            return L10n.text("The app, from the text in your picture")
        case .pageText, .codeText, .sources, .selfCheck:
            return L10n.text("The app, from this chat")
        case .developer, .ownApp, .appFacts:
            return L10n.text("The app, about itself")
        case .nameCheck, .places:
            return L10n.text("The app's own reference data")
        case .tool:
            return L10n.text("The app's calculator")
        case .today:
            return L10n.text("The app's clock")
        case .people:
            return L10n.text("The app, because the model does not know this person")
        case .lookup:
            return L10n.text("The app's online lookup")
        case .none:
            return L10n.text("The app itself")
        }
    }

    /// The details of one message as they are now.
    nonisolated static func details(for message: Message) -> MessageDetails {
        let isAnswer = message.role == .assistant
        return MessageDetails(
            id: message.id,
            isAnswer: isAnswer,
            date: message.timestamp,
            modelName: isAnswer && message.answeredBy == nil ? message.modelName : nil,
            answeredBy: isAnswer ? answeredByText(message.answeredBy) : nil,
            stats: isAnswer ? message.generationStats : nil,
            version: variantPosition(of: message)?.label,
            attachmentNames: message.attachments.map { attachment in
                attachment.type == .image ? L10n.text("Picture") : attachment.name
            },
            sourceCount: isAnswer ? message.sources.count : 0,
            markdown: markdown(of: message)
        )
    }

    /// A message as Markdown: an answer is Markdown already; the user's
    /// words go as they were typed, without the stored "[file] " prefix.
    nonisolated static func markdown(of message: Message) -> String {
        message.role == .assistant ? message.content : editableText(of: message)
    }

    // MARK: - A model that did not fit

    /// The smaller model to offer in the error banner: only while the
    /// banner shows the very failure the engine recorded (a model that
    /// did not fit in memory), never under an unrelated error.
    var smallerModelOffer: AIModel? {
        #if DEBUG
        // For a screenshot of the button (see `ChatUITestContent`).
        if let staged = ChatUITestContent.smallerModelOffer(forBanner: errorBanner?.message) { return staged }
        #endif
        return Self.smallerModelId(forBanner: errorBanner?.message, failure: appState?.engine.lastLoadFailure)
            .flatMap { AIModel.model(withId: $0) }
    }

    /// The model to offer under a banner that says `message`, given the
    /// engine's record of the last failed load.
    nonisolated static func smallerModelId(forBanner message: String?, failure: ChatEngine.LoadFailure?) -> String? {
        guard let message, let failure, failure.message == message else { return nil }
        return failure.smallerModelId
    }

    /// "Use a smaller model": switch, and ask the question again.
    func useSmallerModel(_ model: AIModel) {
        guard !isGenerating, let appState else { return }
        appState.engine.switchToSmallerModel(model)
        if lastRequest != nil {
            retryLastRequest()
        } else {
            errorBanner = nil
        }
    }

    // MARK: - Documents that could not be read

    /// After an answer: were any of the chat's documents unreadable for
    /// it (the device was locked, a file is damaged)? Said once, under
    /// the chat, with the one thing that fixes it. Without it the answer
    /// simply did not know the document, with no sign of why.
    func checkUnreadableDocuments() async {
        guard let appState, let conversation = appState.currentConversation,
              conversation.id == currentConversationId else { return }
        let chat = conversation.id
        let ids = conversation.attachedDocumentIds
            + KnowledgeLibrary.shared.activeDocumentIds
            + ProjectStore.shared.documentIds(for: conversation.folderId)
        guard !ids.isEmpty else { return }
        let names = await DocumentIndex.shared.unreadableDocuments(among: ids)
        guard !names.isEmpty, currentConversationId == chat else { return }
        let message = DocumentIndex.unreadableMessage(names: names)
        composer.documentWarning = message
        Self.announce(message)
    }
}
