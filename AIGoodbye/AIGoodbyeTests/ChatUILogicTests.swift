//
//  ChatUILogicTests.swift
//  AIGoodbyeTests
//
//  The chat screen's own logic, without a screen: what a pasted or dropped
//  item is, where a message stands among its versions, what an edit is
//  stored as, the chips under an answer, where a quoted passage stands in
//  a document, and how an answer's details are worded. Invented names.
//

import Foundation
import Testing
import UniformTypeIdentifiers
@testable import AIGoodbye

@MainActor
struct ChatUILogicTests {

    // MARK: - Paste and drop

    @Test func aPhotoIsAPictureEvenWhenItAlsoOffersAFile() {
        #expect(ChatViewModel.attachableKind(of: ["public.jpeg", "public.file-url"], hasFileName: true) == .image)
        #expect(ChatViewModel.attachableKind(of: ["public.heic"], hasFileName: false) == .image)
    }

    @Test func aPDFAndATextFileAreDocuments() {
        #expect(ChatViewModel.attachableKind(of: ["com.adobe.pdf"], hasFileName: true)
            == .document(typeIdentifier: "com.adobe.pdf"))
        #expect(ChatViewModel.attachableKind(of: ["public.plain-text"], hasFileName: true)
            == .document(typeIdentifier: "public.plain-text"))
        #expect(ChatViewModel.attachableKind(of: ["public.json"], hasFileName: true)
            == .document(typeIdentifier: "public.json"))
    }

    @Test func aDraggedSelectionOfTextIsTextNotAFile() {
        // The same type as a .txt file; only a file comes with a name.
        #expect(ChatViewModel.attachableKind(of: ["public.utf8-plain-text"], hasFileName: false) == .text)
        #expect(ChatViewModel.attachableKind(of: ["public.plain-text", "public.file-url"], hasFileName: false)
            == .document(typeIdentifier: "public.plain-text"))
    }

    @Test func aBareFileURLIsReadByItsExtensionAndAVideoIsNothing() {
        #expect(ChatViewModel.attachableKind(of: ["public.file-url"], hasFileName: false)
            == .document(typeIdentifier: "public.file-url"))
        #expect(ChatViewModel.attachableKind(of: ["public.mpeg-4"], hasFileName: true) == nil)
        #expect(ChatViewModel.attachableKind(of: [], hasFileName: false) == nil)
        // A web link is not a file.
        #expect(ChatViewModel.attachableKind(of: ["public.url"], hasFileName: false) == nil)
    }

    @Test func aDroppedFileKeepsItsNameAndGetsItsExtension() {
        let source = URL(fileURLWithPath: "/tmp/x/CFNetworkDownload_abc.pdf")
        #expect(ChatViewModel.fileName(suggested: "Lease Lindau", source: source) == "Lease Lindau.pdf")
        #expect(ChatViewModel.fileName(suggested: "Lease Lindau.PDF", source: source) == "Lease Lindau.PDF")
        #expect(ChatViewModel.fileName(suggested: nil, source: source) == "CFNetworkDownload_abc.pdf")
        #expect(ChatViewModel.fileName(suggested: "  ", source: source) == "CFNetworkDownload_abc.pdf")
        // A name must not walk out of the folder it is copied into.
        #expect(ChatViewModel.fileName(suggested: "a/b", source: source) == "a-b.pdf")
        #expect(ChatViewModel.isImageFile(URL(fileURLWithPath: "/tmp/photo.HEIC")))
        #expect(!ChatViewModel.isImageFile(URL(fileURLWithPath: "/tmp/notes.txt")))
    }

    @Test func theLimitIsSaidWithHowManyWereLeftOut() {
        #expect(ChatViewModel.limitMessage(leftOut: 1).contains("\(ChatViewModel.maxAttachments)"))
        #expect(ChatViewModel.limitMessage(leftOut: 1).contains("One was left out"))
        #expect(ChatViewModel.limitMessage(leftOut: 3).contains("3 were left out"))
    }

    // MARK: - Versions

    @Test func theVersionOnScreenIsCountedInTheOrderTheVersionsWereWritten() {
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        let t1 = t0.addingTimeInterval(60)
        let t2 = t0.addingTimeInterval(120)
        // The newest is on screen: third of three.
        #expect(ChatViewModel.position(of: t2, among: [t0, t1]) == VersionPosition(index: 2, count: 3))
        // The first is on screen again.
        #expect(ChatViewModel.position(of: t0, among: [t1, t2]) == VersionPosition(index: 0, count: 3))
        #expect(ChatViewModel.position(of: t1, among: [t0, t2]) == VersionPosition(index: 1, count: 3))
        #expect(ChatViewModel.position(of: t0, among: []) == VersionPosition(index: 0, count: 1))
    }

    @Test func aVersionNumberFindsItsArchivedBranch() {
        // Shown is version 1 of [a, SHOWN, b]: archived = [a, b].
        #expect(ChatViewModel.archivedIndex(forVersion: 0, shownIndex: 1) == 0)
        #expect(ChatViewModel.archivedIndex(forVersion: 2, shownIndex: 1) == 1)
        #expect(ChatViewModel.archivedIndex(forVersion: 1, shownIndex: 1) == nil)
        #expect(ChatViewModel.archivedIndex(forVersion: -1, shownIndex: 0) == nil)
        // Shown is the last of three.
        #expect(ChatViewModel.archivedIndex(forVersion: 1, shownIndex: 2) == 1)
    }

    @Test func aVersionPositionKnowsItsEndsAndItsLabel() {
        let first = VersionPosition(index: 0, count: 3)
        #expect(!first.hasPrevious && first.hasNext)
        let last = VersionPosition(index: 2, count: 3)
        #expect(last.hasPrevious && !last.hasNext)
        #expect(last.label == "3 of 3")
    }

    // MARK: - Editing

    @Test func anEditedDocumentQuestionKeepsItsFilePrefix() {
        #expect(ChatViewModel.editedContent(
            original: "[Lease Lindau.pdf] When does it end?", isDocument: true, newText: "Who is the landlord?")
            == "[Lease Lindau.pdf] Who is the landlord?")
        #expect(ChatViewModel.editedContent(original: "Hello", isDocument: false, newText: "Hello there") == "Hello there")
        // Brackets the user typed are not a file name.
        #expect(ChatViewModel.editedContent(original: "[draft] Hello", isDocument: false, newText: "Hi") == "Hi")
    }

    @Test func theComposerGetsAMessagesWordsWithoutTheStoredPrefix() {
        let document = Message(
            role: .user, content: "[Lease Lindau.pdf] When does it end?",
            attachments: [MessageAttachment(id: UUID(), type: .document, name: "Lease Lindau.pdf")])
        #expect(ChatViewModel.hasDocument(document))
        #expect(ChatViewModel.editableText(of: document) == "When does it end?")
        // A picture and a document: the pair says "image", the list knows better.
        let both = Message(
            role: .user, content: "[Lease Lindau.pdf] Compare them",
            attachments: [
                MessageAttachment(id: UUID(), type: .image),
                MessageAttachment(id: UUID(), type: .document, name: "Lease Lindau.pdf")
            ])
        #expect(both.attachmentType == .image)
        #expect(ChatViewModel.editableText(of: both) == "Compare them")
        let plain = Message(role: .user, content: "[sic] A plain message")
        #expect(ChatViewModel.editableText(of: plain) == "[sic] A plain message")
        // Saved before 4.0: the type alone.
        let old = Message(role: .user, content: "[cv.pdf] Summarize", attachmentType: .document)
        #expect(ChatViewModel.editableText(of: old) == "Summarize")
    }

    // MARK: - Chips

    @Test func memoriesShareAChipAndEverySourceAppearsOnce() {
        let documentId = UUID()
        let passage = SourceReference(
            kind: .document, title: "Lease Lindau.pdf", documentId: documentId, quote: "ends on 28 February 2029",
            quoteLocation: .init(page: 2))
        let sources = [
            SourceReference(kind: .memory, title: "I am moving to Lindau."),
            passage,
            SourceReference(kind: .memory, title: "I prefer short answers."),
            // The same passage cited again, under another id.
            SourceReference(
                kind: .document, title: "Lease Lindau.pdf", documentId: documentId, quote: "ends on 28 February 2029",
                quoteLocation: .init(page: 2)),
            SourceReference(kind: .tool, title: "calculator", quote: "3 × 890"),
            SourceReference(kind: .project, title: "Move to Lindau"),
            SourceReference(kind: .web, title: "", url: URL(string: "https://en.wikipedia.org/wiki/Lindau"))
        ]
        let chips = ChatViewModel.sourceChips(for: sources)
        #expect(chips.map(\.kind) == [.memory, .document, .tool, .project, .web])
        #expect(chips[0].content == .memories(["I am moving to Lindau.", "I prefer short answers."]))
        #expect(chips[0].title == "Used 2 memories")
        #expect(chips[1].title == "Lease Lindau.pdf · Page 2")
        #expect(chips[1].content == .source(passage))
        #expect(chips[2].title == "Calculator")
        #expect(chips[3].title == "Move to Lindau")
        #expect(chips[4].title == "en.wikipedia.org")
        #expect(Set(chips.map(\.id)).count == chips.count)
        #expect(ChatViewModel.sourceChips(for: []).isEmpty)
        #expect(ChatViewModel.sourceChips(for: [SourceReference(kind: .memory, title: "One fact")]).first?.title
            == "Used 1 memory")
    }

    @Test func twoPassagesOfOneDocumentAreTwoChips() {
        let documentId = UUID()
        let chips = ChatViewModel.sourceChips(for: [
            SourceReference(kind: .document, title: "Lease.pdf", documentId: documentId, quote: "The rent is 890 euros."),
            SourceReference(kind: .document, title: "Lease.pdf", documentId: documentId, quote: "Notice is three months.")
        ])
        #expect(chips.count == 2)
    }

    @Test func aToolChipIsNamedInWordsAndAnUnknownToolKeepsItsName() {
        #expect(ChatViewModel.toolName("calculator") == "Calculator")
        #expect(ChatViewModel.toolName("dates") == "Date calculation")
        #expect(ChatViewModel.toolName("units") == "Unit conversion")
        #expect(ChatViewModel.toolName("currency") == "currency")
        #expect(ChatViewModel.toolName("") == "Calculation")
        #expect(ChatViewModel.symbol(for: SourceReference(kind: .tool, title: "dates")) == "calendar")
        for kind in SourceReference.Kind.allCases {
            #expect(!ChatViewModel.spokenKind(for: kind).isEmpty)
            #expect(!ChatViewModel.symbol(for: SourceReference(kind: kind, title: "x")).isEmpty)
            #expect(!ChatViewModel.chipTitle(for: SourceReference(kind: kind, title: "")).isEmpty || kind == .memory)
        }
    }

    // MARK: - The quoted passage

    nonisolated static let lease = """
    [Page 1]
    Tenancy agreement between Mara Lindqvist and Jonas von Halden.

    [Page 2]
    The tenancy begins on 1 March 2027 and ends on
    28 February 2029. The monthly rent is 890 euros.

    [Page 3]
    Either party may give notice with three months.
    """

    private func found(_ source: SourceReference, in text: String = lease) -> String? {
        ChatViewModel.passageRange(of: source, in: text).map { String(text[$0]) }
    }

    @Test func theStoredPositionIsUsedWhileTheTextThereIsStillTheQuote() throws {
        let quote = "The monthly rent is 890 euros."
        let start = try #require(Self.lease.range(of: quote)).lowerBound
        // In characters, as `SourceReference.Location` counts.
        let offset = Self.lease.distance(from: Self.lease.startIndex, to: start)
        let source = SourceReference(
            kind: .document, title: "Lease.pdf", quote: quote,
            quoteLocation: .init(page: 2, offset: offset, length: quote.count))
        #expect(found(source) == quote)
        // A position without a quote is taken as it is.
        let bare = SourceReference(kind: .document, title: "Lease.pdf", quoteLocation: .init(offset: offset, length: 11))
        #expect(found(bare) == "The monthly")
    }

    @Test func aShiftedDocumentIsSearchedForTheQuote() {
        let quote = "The monthly rent is 890 euros."
        // The stored position points somewhere else now.
        let source = SourceReference(
            kind: .document, title: "Lease.pdf", quote: quote, quoteLocation: .init(offset: 3, length: quote.count))
        #expect(found(source) == quote)
        // Case and accents do not matter.
        #expect(found(SourceReference(kind: .document, title: "", quote: "THE MONTHLY RENT IS 890 EUROS.")) == quote)
    }

    @Test func aQuoteTakenAcrossALineBreakIsStillFound() {
        let source = SourceReference(
            kind: .document, title: "Lease.pdf", quote: "ends on 28 February 2029.")
        #expect(found(source) == "ends on\n28 February 2029.")
    }

    @Test func aQuoteThatWasShortenedIsFoundByItsOpeningWords() {
        let source = SourceReference(
            kind: .document, title: "Lease.pdf",
            quote: "The tenancy begins on 1 March 2027 and ends on 28 February 2029 unless agreed otherwise in writing.")
        #expect(found(source)?.hasPrefix("The tenancy begins on 1 March 2027") == true)
    }

    @Test func withNoQuoteThePageIsFoundAndWithNothingNothing() {
        let page = SourceReference(kind: .document, title: "Lease.pdf", quoteLocation: .init(page: 3))
        #expect(found(page) == "[Page 3]")
        #expect(found(SourceReference(kind: .document, title: "Lease.pdf", quote: "No such sentence anywhere.")) == nil)
        #expect(found(SourceReference(kind: .document, title: "Lease.pdf")) == nil)
        // Past the end of the text: not a crash, not a match.
        let beyond = SourceReference(kind: .document, title: "", quoteLocation: .init(offset: 100_000, length: 5))
        #expect(found(beyond) == nil)
        #expect(found(SourceReference(kind: .document, title: "", quote: "anything"), in: "") == nil)
    }

    @Test func theSameSentenceOnTwoPagesIsFoundOnTheCitedOne() throws {
        let text = "[Page 1]\nSigned in Lindau.\n\n[Page 2]\nSigned in Lindau.\n"
        let source = SourceReference(
            kind: .document, title: "", quote: "Signed in Lindau.", quoteLocation: .init(page: 2))
        let range = try #require(ChatViewModel.passageRange(of: source, in: text))
        let secondPage = try #require(text.range(of: "[Page 2]"))
        #expect(range.lowerBound > secondPage.lowerBound)
        #expect(ChatViewModel.pageRange(7, in: text) == nil)
    }

    // MARK: - Details

    @Test func speedIsWordedByItsUnit() {
        let tokens = GenerationStats(duration: 6, rate: 23.4, unit: .tokens, count: 140)
        #expect(ChatViewModel.speedText(tokens) == "23 tokens per second")
        #expect(ChatViewModel.shortSpeedText(tokens) == "23 tok/s")
        let characters = GenerationStats(duration: 6, rate: 118.2, unit: .characters)
        #expect(ChatViewModel.speedText(characters) == "118 characters per second")
        #expect(ChatViewModel.shortSpeedText(characters) == "118 char/s")
        // Below ten, one decimal tells slow from very slow.
        #expect(ChatViewModel.rateText(4.56).hasPrefix("4"))
        #expect(ChatViewModel.rateText(4.56).count == 3)
        #expect(ChatViewModel.rateText(-3) == ChatViewModel.rateText(0))
        #expect(!ChatViewModel.secondsText(1.44).isEmpty)
        #expect(ChatViewModel.secondsText(1.44).contains("1"))
        #expect(ChatViewModel.secondsText(125).contains("2"))
    }

    @Test func everyAppAnswerHasANameForThePartThatWroteIt() {
        for kind in AppAnswer.Kind.allCases {
            let text = ChatViewModel.answeredByText(kind.rawValue)
            #expect(text?.isEmpty == false, "\(kind.rawValue)")
        }
        #expect(ChatViewModel.answeredByText(nil) == nil)
        #expect(ChatViewModel.answeredByText("") == nil)
        // From a newer version: still "the app".
        #expect(ChatViewModel.answeredByText("somethingNew") == "The app itself")
        #expect(ChatViewModel.answeredByText(AppAnswer.Kind.tool.rawValue) == "The app's calculator")
    }

    @Test func anAnswersDetailsAreItsOwn() {
        let answer = Message(role: .assistant, content: "**Lindau** is on Lake Constance.")
        answer.modelName = "Qwen3.5 2B"
        answer.generationStats = GenerationStats(duration: 4, rate: 20, unit: .tokens, count: 80, secondsToFirstWord: 1.5)
        answer.sources = [SourceReference(kind: .memory, title: "I am moving to Lindau.")]
        let details = ChatViewModel.details(for: answer)
        #expect(details.isAnswer)
        #expect(details.modelName == "Qwen3.5 2B")
        #expect(details.answeredBy == nil)
        #expect(details.stats?.secondsToFirstWord == 1.5)
        #expect(details.sourceCount == 1)
        #expect(details.version == nil)
        // Markdown stays Markdown.
        #expect(details.markdown == "**Lindau** is on Lake Constance.")

        let byApp = Message(role: .assistant, content: "3 × 890 = 2,670.")
        byApp.answeredBy = AppAnswer.Kind.tool.rawValue
        byApp.modelName = "Qwen3.5 2B"
        let appDetails = ChatViewModel.details(for: byApp)
        #expect(appDetails.answeredBy == "The app's calculator")
        // The model did not write it, whatever was loaded at the time.
        #expect(appDetails.modelName == nil)
    }

    @Test func aUsersMessageHasNoSpeedAndCopiesWithoutItsPrefix() {
        let message = Message(
            role: .user, content: "[Lease Lindau.pdf] When does it end?",
            attachments: [
                MessageAttachment(id: UUID(), type: .image),
                MessageAttachment(id: UUID(), type: .document, name: "Lease Lindau.pdf")
            ])
        let details = ChatViewModel.details(for: message)
        #expect(!details.isAnswer)
        #expect(details.stats == nil && details.modelName == nil && details.answeredBy == nil)
        #expect(details.attachmentNames == ["Picture", "Lease Lindau.pdf"])
        #expect(details.markdown == "When does it end?")
    }

    @Test func anAnswerWithVersionsSaysWhichOneIsShown() {
        let answer = Message(role: .assistant, content: "Second")
        answer.variants = [AnswerVariant(text: "First"), AnswerVariant(text: "Second")]
        answer.selectedVariantIndex = 1
        #expect(ChatViewModel.variantPosition(of: answer) == VersionPosition(index: 1, count: 2))
        #expect(ChatViewModel.details(for: answer).version == "2 of 2")
        #expect(ChatViewModel.variantPosition(of: Message(role: .assistant, content: "Only")) == nil)
        #expect(ChatViewModel.variantPosition(of: Message(role: .user, content: "Mine")) == nil)
    }

    @Test func statisticsSavedBeforeTheFirstWordWasMeasuredStillRead() throws {
        let old = Data(#"{"duration":6.2,"rate":23.4,"unit":"tokens","count":145}"#.utf8)
        let stats = try JSONDecoder().decode(GenerationStats.self, from: old)
        #expect(stats.secondsToFirstWord == nil)
        #expect(stats.count == 145)
        let new = try JSONDecoder().decode(
            GenerationStats.self,
            from: JSONEncoder().encode(GenerationStats(duration: 1, rate: 2, unit: .tokens, secondsToFirstWord: 0.8)))
        #expect(new.secondsToFirstWord == 0.8)
    }

    @Test func aSmallerModelIsOfferedOnlyUnderTheFailureItAnswers() {
        let failure = ChatEngine.LoadFailure(modelId: "big", message: "It needs more memory.", smallerModelId: "small")
        #expect(ChatViewModel.smallerModelId(forBanner: "It needs more memory.", failure: failure) == "small")
        // Another error on screen, or none: no offer.
        #expect(ChatViewModel.smallerModelId(forBanner: "No answer was produced.", failure: failure) == nil)
        #expect(ChatViewModel.smallerModelId(forBanner: nil, failure: failure) == nil)
        #expect(ChatViewModel.smallerModelId(forBanner: "It needs more memory.", failure: nil) == nil)
        // A failure with nothing smaller to offer.
        let last = ChatEngine.LoadFailure(modelId: "smallest", message: "It needs more memory.", smallerModelId: nil)
        #expect(ChatViewModel.smallerModelId(forBanner: "It needs more memory.", failure: last) == nil)
    }

    // MARK: - The bubble

    @Test func picturesAreLaidOutWithoutAnOrphanRow() {
        #expect(MessageAttachmentsView.columnCount(for: 1) == 1)
        #expect(MessageAttachmentsView.columnCount(for: 2) == 2)
        #expect(MessageAttachmentsView.columnCount(for: 3) == 3)
        #expect(MessageAttachmentsView.columnCount(for: 4) == 2)
        #expect(MessageAttachmentsView.columnCount(for: 5) == 3)
        #expect(MessageAttachmentsView.columnCount(for: 6) == 3)
    }

    @Test func voiceOverHearsHowManyAttachmentsAMessageHas() {
        #expect(MessageBubble.spokenAttachments(pictures: 0, documents: 0).isEmpty)
        #expect(MessageBubble.spokenAttachments(pictures: 1, documents: 0) == ", with image")
        #expect(MessageBubble.spokenAttachments(pictures: 0, documents: 1) == ", with document")
        #expect(MessageBubble.spokenAttachments(pictures: 3, documents: 0) == ", with 3 images")
        #expect(MessageBubble.spokenAttachments(pictures: 0, documents: 2) == ", with 2 documents")
        #expect(MessageBubble.spokenAttachments(pictures: 3, documents: 2) == ", with 5 attachments")
    }

    @Test func theTypingDotsSwellOneAfterTheOtherAndStandStillWithReduceMotion() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        // Half size at the start of a cycle, full size half a cycle on.
        #expect(abs(TypingIndicator.dotScale(at: start, index: 0, still: false) - 0.5) < 0.001)
        #expect(abs(TypingIndicator.dotScale(at: start.addingTimeInterval(0.6), index: 0, still: false) - 1) < 0.001)
        // The second dot is a fifth of a second behind the first.
        #expect(abs(TypingIndicator.dotScale(at: start.addingTimeInterval(0.2), index: 1, still: false) - 0.5) < 0.001)
        for step in 0..<40 {
            let scale = TypingIndicator.dotScale(at: start.addingTimeInterval(Double(step) * 0.07), index: step % 3, still: false)
            #expect(scale >= 0.5 - 0.001 && scale <= 1 + 0.001)
            #expect(TypingIndicator.dotScale(at: start.addingTimeInterval(Double(step) * 0.07), index: step % 3, still: true) == 0.5)
        }
    }

    @Test func aMessagesDocumentsAreReadFromTheListAndFromTheOldPair() {
        let id = UUID()
        let new = Message(
            role: .user, content: "[a.pdf] Q",
            attachments: [MessageAttachment(id: UUID(), type: .image), MessageAttachment(id: id, type: .document, name: "a.pdf")])
        #expect(MessageBubble.documents(of: new).map(\.fileId) == [id])
        let old = Message(role: .user, content: "[cv.pdf] Summarize", attachmentType: .document)
        let documents = MessageBubble.documents(of: old)
        #expect(documents.map(\.name) == ["cv.pdf"])
        // Nothing to open: the old message never recorded which file.
        #expect(documents.first?.hasFileId == false)
        #expect(MessageBubble.documents(of: Message(role: .user, content: "Hello")).isEmpty)
    }

    // MARK: - Settings

    @Test func answerSpeedIsOffUntilSwitchedOnAndOffAgainAfterAReset() {
        let defaults = UserDefaults.standard
        let before = defaults.object(forKey: SettingsManager.showAnswerSpeedKey)
        defer {
            if let before {
                defaults.set(before, forKey: SettingsManager.showAnswerSpeedKey)
            } else {
                defaults.removeObject(forKey: SettingsManager.showAnswerSpeedKey)
            }
        }
        defaults.removeObject(forKey: SettingsManager.showAnswerSpeedKey)
        #expect(!defaults.bool(forKey: SettingsManager.showAnswerSpeedKey))
        let settings = EngineHost.shared.settings
        settings.showAnswerSpeed = true
        #expect(defaults.bool(forKey: SettingsManager.showAnswerSpeedKey))
        settings.showAnswerSpeed = false
        #expect(!defaults.bool(forKey: SettingsManager.showAnswerSpeedKey))
    }
}
