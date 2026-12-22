//
//  MessageDetailsTests.swift
//  AIGoodbyeTests
//
//  The values a message stores as JSON since version 2: they must read
//  back exactly, survive a field they do not know (written by a later
//  version), a field that is missing (written by an earlier one), and one
//  damaged entry, without ever taking the message down with them.
//

import Foundation
import Testing
@testable import AIGoodbye

struct MessageDetailsTests {

    private func json(_ text: String) -> Data { Data(text.utf8) }

    @Test func everyValueReadsBackExactly() throws {
        let source = SourceReference(
            kind: .document, title: "Mietvertrag.pdf", documentId: UUID(), quote: "Kaltmiete 900 Euro",
            quoteLocation: .init(page: 2, section: "§ 3 Miete", offset: 1200, length: 18),
            url: URL(string: "https://example.org/a?b=c")
        )
        let stats = GenerationStats(duration: 2.25, rate: 31.5, unit: .characters, count: 71)
        let variant = AnswerVariant(
            text: "900 Euro. 🏠 \"kalt\"", date: Date(timeIntervalSinceReferenceDate: 815_227_200.123456),
            modelName: "Qwen3.5 4B", answeredBy: "document-facts", sources: [source], stats: stats
        )
        let attachments = [
            MessageAttachment(id: UUID(), type: .image, name: "Hafen von Lindau.jpg"),
            MessageAttachment(id: UUID(), type: .document, name: "計画.pdf"),
            MessageAttachment(id: UUID(), type: .document, name: "Alt.pdf", hasFileId: false)
        ]

        #expect(StoredJSON.list(SourceReference.self, from: StoredJSON.data([source])) == [source])
        #expect(StoredJSON.value(GenerationStats.self, from: StoredJSON.data(stats)) == stats)
        #expect(StoredJSON.list(AnswerVariant.self, from: StoredJSON.data([variant])) == [variant])
        #expect(StoredJSON.list(MessageAttachment.self, from: StoredJSON.data(attachments)) == attachments)
        #expect(attachments.map(\.fileId) == [attachments[0].id, attachments[1].id, nil])
        for kind in SourceReference.Kind.allCases {
            let one = SourceReference(kind: kind, title: kind.rawValue)
            #expect(StoredJSON.list(SourceReference.self, from: StoredJSON.data([one])) == [one])
        }
    }

    @Test func nothingStoredReadsAsNothing() {
        #expect(StoredJSON.list(SourceReference.self, from: nil).isEmpty)
        #expect(StoredJSON.list(SourceReference.self, from: Data()).isEmpty)
        #expect(StoredJSON.value(GenerationStats.self, from: nil) == nil)
        // Not JSON at all, or JSON of the wrong shape: empty, not a crash.
        #expect(StoredJSON.list(AnswerVariant.self, from: json("\u{0}\u{1}garbage")).isEmpty)
        #expect(StoredJSON.list(AnswerVariant.self, from: json("{\"text\":\"kein Feld\"}")).isEmpty)
        #expect(StoredJSON.value(GenerationStats.self, from: json("[1,2]")) == nil)
    }

    @Test func oneDamagedEntryDoesNotLoseTheOthers() {
        let id = UUID().uuidString
        let data = json("""
        [
          {"id":"\(id)","type":"image","name":"Gut.jpg"},
          {"id":"not-a-uuid","type":"image"},
          {"id":"\(UUID().uuidString)","type":"hologram","name":"Aus der Zukunft"},
          42,
          "text",
          null,
          {"id":"\(UUID().uuidString)","type":"document"}
        ]
        """)
        let attachments = StoredJSON.list(MessageAttachment.self, from: data)
        #expect(attachments.count == 2)
        #expect(attachments.first == MessageAttachment(id: UUID(uuidString: id)!, type: .image, name: "Gut.jpg"))
        // A missing name is an empty one; a file id is assumed unless denied.
        #expect(attachments.last?.name == "")
        #expect(attachments.last?.hasFileId == true)
    }

    @Test func fieldsFromALaterVersionAreIgnoredAndMissingOnesDefaulted() throws {
        let sources = StoredJSON.list(SourceReference.self, from: json("""
        [
          {"kind":"web","title":"Bodensee","url":"https://example.org","rating":5,"nested":{"a":[1,2]}},
          {"kind":"memory"},
          {"kind":"telepathy","title":"Unbekannte Art"}
        ]
        """))
        #expect(sources.map(\.kind) == [.web, .memory])
        #expect(sources[0].url == URL(string: "https://example.org"))
        #expect(sources[1].title == "")
        #expect(sources[1].quote == nil)

        let variants = StoredJSON.list(AnswerVariant.self, from: json("""
        [
          {"text":"Nur Text"},
          {"text":"Mit kaputter Statistik","stats":{"duration":"lang"},"sources":[{"kind":"app","title":"A"},{"kind":"?"}]}
        ]
        """))
        #expect(variants.map(\.text) == ["Nur Text", "Mit kaputter Statistik"])
        #expect(variants[0].sources.isEmpty)
        #expect(variants[0].modelName == nil)
        // Damaged statistics cost the statistics, not the answer.
        #expect(variants[1].stats == nil)
        #expect(variants[1].sources.map(\.title) == ["A"])
    }

    @Test func attachmentsOfOldMessagesAreReadFromTheirOldFields() {
        let messageId = UUID()
        let imageId = UUID()
        #expect(MessageAttachment.legacy(type: .image, id: imageId, content: "Was ist das?", messageId: messageId)
            == MessageAttachment(id: imageId, type: .image))
        // An image without an id is nothing that could be shown or deleted.
        #expect(MessageAttachment.legacy(type: .image, id: nil, content: "?", messageId: messageId) == nil)
        #expect(MessageAttachment.legacy(type: .voice, id: imageId, content: "?", messageId: messageId) == nil)
        #expect(MessageAttachment.legacy(type: nil, id: imageId, content: "?", messageId: messageId) == nil)

        let document = MessageAttachment.legacy(
            type: .document, id: nil, content: "[Lebenslauf Jonas von Halden.pdf] Wo wohnt er?", messageId: messageId
        )
        #expect(document?.name == "Lebenslauf Jonas von Halden.pdf")
        #expect(document?.fileId == nil)
        #expect(document?.id == messageId)

        #expect(MessageAttachment.documentName(inLegacyContent: "[a.txt]") == "a.txt")
        #expect(MessageAttachment.documentName(inLegacyContent: "[a.txt] ") == "a.txt")
        #expect(MessageAttachment.documentName(inLegacyContent: "[a [1].txt] Frage") == "a [1].txt")
        #expect(MessageAttachment.documentName(inLegacyContent: "Frage ohne Datei") == nil)
        #expect(MessageAttachment.documentName(inLegacyContent: "[]") == nil)
    }

    @Test func anArchivedMessageIsTheWholeMessage() throws {
        let message = Message(
            role: .assistant, content: "Antwort", isVoiceMessage: true, hiddenContext: "Verborgen",
            attachments: [MessageAttachment(id: UUID(), type: .image, name: "Bild")]
        )
        message.variants = [AnswerVariant(text: "Erste"), AnswerVariant(text: "Antwort")]
        message.selectedVariantIndex = 1
        message.sources = [SourceReference(kind: .project, title: "Umzug nach Bregenz")]
        message.answeredBy = "places"
        message.modelName = "Gemma 4"
        message.generationStats = GenerationStats(duration: 1, rate: 2, unit: .tokens)

        let archived = ArchivedMessage(message)
        let decoded = try #require(StoredJSON.list(ArchivedMessage.self, from: StoredJSON.data([archived])).first)
        #expect(decoded == archived)
        let copy = decoded.makeMessage()
        #expect(ArchivedMessage(copy) == archived)
        #expect(copy.id == message.id)
        #expect(copy.timestamp == message.timestamp)
        #expect(copy.role == .assistant)
        #expect(copy.attachments == message.attachments)
        #expect(copy.variants == message.variants)
        #expect(copy.sources == message.sources)
        #expect(copy.generationStats == message.generationStats)
        #expect(decoded.attachments == message.attachments)

        // A role this version does not know still comes back as a message.
        var future = archived
        future.role = "moderator"
        future.attachmentType = "hologram"
        #expect(future.messageRole == .assistant)
        #expect(future.makeMessage().attachmentType == nil)
    }
}
