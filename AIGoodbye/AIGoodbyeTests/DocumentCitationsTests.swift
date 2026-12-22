//
//  DocumentCitationsTests.swift
//  AIGoodbyeTests
//
//  The sources kept with a document answer (`DocumentCitations`): the
//  passages the model was given, found again in the document they came
//  from, and quotes, kept only when the words stand in the document.
//  Invented names.
//

import Testing
import Foundation
@testable import AIGoodbye

struct DocumentCitationsTests {

    static let lease = """
    [Page 1]
    Mietvertrag für die Wohnung Seestraße 12, Konstanz

    Der Mietbeginn ist der 1. Juni.
    Kaltmiete: 980 Euro im Monat. Nebenkosten: 210 Euro im Monat.

    [Page 2]
    Kaution: drei Monatskaltmieten, also 2.940 Euro.
    Kündigungsfrist: drei Monate zum Monatsende.
    Haustiere sind nach Absprache mit der Hausverwaltung erlaubt.
    """

    private func documents(_ texts: [(String, String)]) -> [DocumentCitations.Document] {
        texts.map { DocumentCitations.Document(id: UUID(), name: $0.0, text: $0.1) }
    }

    // MARK: - Finding words

    @Test func wordsAreFoundExactlyOrWithOtherSpacingAndNotOtherwise() {
        let text = "Kaltmiete: 980 Euro\nim Monat.   Nebenkosten:\t210 Euro im Monat."
        let searchable = DocumentCitations.Searchable(text)
        // Exactly.
        let exact = searchable.find("Kaltmiete: 980 Euro")
        #expect(exact?.offset == 0 && exact?.length == 19)
        // Across a line break and a run of spaces, as a model writes it out.
        let across = searchable.find("980 Euro im Monat. Nebenkosten: 210 Euro")
        #expect(across != nil)
        if let across {
            // The words kept are the document's own, with its line break.
            #expect(searchable.text(offset: across.offset, length: across.length) == "980 Euro\nim Monat.   Nebenkosten:\t210 Euro")
        }
        // A word changed is a different text.
        #expect(searchable.find("Kaltmiete: 890 Euro") == nil)
        #expect(searchable.find("980 Euro pro Monat") == nil)
        #expect(searchable.find("   ") == nil)
    }

    @Test func aPlaceHasItsPageAndItsSection() {
        let deposit = Self.lease.range(of: "Kaution")!
        let offset = Self.lease.distance(from: Self.lease.startIndex, to: deposit.lowerBound)
        let location = DocumentCitations.location(offset: offset, length: 7, in: Self.lease)
        #expect(location.page == 2)
        #expect(location.offset == offset && location.length == 7)
        let rent = Self.lease.range(of: "Kaltmiete")!
        #expect(DocumentCitations.location(
            offset: Self.lease.distance(from: Self.lease.startIndex, to: rent.lowerBound), length: 9, in: Self.lease).page == 1)
        // A text without page marks has no page.
        #expect(DocumentCitations.location(offset: 3, length: 4, in: "Ein Text ohne Seiten.").page == nil)

        // The heading a line stands under, as `DocumentFacts` finds them.
        let cv = PipelineFixtures.cv
        let job = cv.range(of: "Café am Markt")!
        let section = DocumentCitations.location(offset: cv.distance(from: cv.startIndex, to: job.lowerBound), length: 13, in: cv).section
        #expect(section == "Berufserfahrung")
    }

    // MARK: - Passages

    @Test func thePassagesOfAPromptAreFoundInTheirDocuments() {
        // A document long enough to be cut into passages, as the chat's
        // retrieval cuts it, and two of them picked for a question.
        let paragraphs = (1...12).map { "Absatz \($0): Die Lieferung Nummer \($0) kam am \($0). März in Bregenz an und wurde von Mara Lindqvist geprüft. " + String(repeating: "Die Ware war vollständig und unbeschädigt. ", count: 4) }
        let text = paragraphs.joined(separator: "\n\n")
        let chunks = DocumentIndex.chunk(text, documentName: "Lieferungen.txt")
        #expect(chunks.count >= 3)
        let picked = [chunks[2], chunks[0]]
        let retrieved = DocumentIndex.excerptSections(picked).joined(separator: DocumentCitations.documentSeparator)
        #expect(retrieved.contains(DocumentCitations.excerptSeparator))

        let docs = documents([("Andere Datei.txt", "Etwas ganz anderes."), ("Lieferungen.txt", text)])
        let spans = DocumentCitations.passages(
            in: retrieved, documents: docs.map { DocumentCitations.Searchable($0.text) }, names: docs.map(\.name))
        #expect(spans.count == 2)
        let all = Array(text)
        for span in spans {
            #expect(span.document == 1)
            let words = String(all[span.offset..<span.end])
            #expect(picked.contains { DocumentCitations.withoutSectionLabel($0.text) == words })
        }

        // A document given whole is one passage: all of it.
        let whole = "The user's document \"Mietvertrag.pdf\", complete:\n\n" + Self.lease
        let lease = documents([("Mietvertrag.pdf", Self.lease)])
        let one = DocumentCitations.passages(in: whole, documents: [DocumentCitations.Searchable(Self.lease)], names: lease.map(\.name))
        #expect(one == [DocumentCitations.Span(document: 0, offset: 0, length: Self.lease.count)])
        // What is in no document is nobody's passage.
        #expect(DocumentCitations.passages(in: "Excerpts from the user's document \"X\":\n\nNichts davon steht irgendwo.",
                                           documents: [DocumentCitations.Searchable(Self.lease)], names: ["Mietvertrag.pdf"]).isEmpty)
    }

    // MARK: - Quotes

    @Test func aQuoteIsKeptOnlyWhenItsWordsAreInTheDocument() {
        let docs = documents([("Mietvertrag.pdf", Self.lease)])
        let retrieved = "The user's document \"Mietvertrag.pdf\", complete:\n\n" + Self.lease
        // The model quotes the lease, with its own line breaks.
        let honest = "Im Vertrag steht: „Haustiere sind nach Absprache mit der\nHausverwaltung erlaubt.“ Du darfst also fragen."
        let sources = DocumentCitations.sources(retrieved: retrieved, answer: honest, answeredByApp: false, documents: docs)
        #expect(sources.count == 1)
        let source = sources[0]
        #expect(source.kind == .document && source.title == "Mietvertrag.pdf" && source.documentId == docs[0].id)
        #expect(source.passage?.offset == 0 && source.passage?.length == Self.lease.count)
        #expect(source.quote == "Haustiere sind nach Absprache mit der Hausverwaltung erlaubt.")
        #expect(source.quoteLocation?.page == 2)
        // The location is where the words really stand.
        let all = Array(Self.lease)
        if let location = source.quoteLocation, let offset = location.offset, let length = location.length {
            #expect(String(all[offset..<(offset + length)]) == source.quote)
        } else {
            Issue.record("The quote has no location")
        }

        // The model puts words in quotation marks that the lease does not
        // say: the document is still the source, but there is no quote.
        let invented = "Im Vertrag steht: „Hunde und Katzen sind grundsätzlich verboten.“"
        let without = DocumentCitations.sources(retrieved: retrieved, answer: invented, answeredByApp: false, documents: docs)
        #expect(without.count == 1)
        #expect(without[0].quote == nil && without[0].quoteLocation == nil)
        #expect(without[0].passage != nil)

        // A sentence of the document repeated word for word counts as a
        // quote, a short phrase that could stand anywhere does not.
        let verbatim = "Kündigungsfrist: drei Monate zum Monatsende."
        #expect(DocumentCitations.sources(retrieved: retrieved, answer: verbatim, answeredByApp: false, documents: docs).first?.quote
            == "Kündigungsfrist: drei Monate zum Monatsende.")
        #expect(DocumentCitations.sources(retrieved: retrieved, answer: "Das sind 980 Euro.", answeredByApp: false, documents: docs)
            .allSatisfy { $0.quote == nil })
    }

    @Test func quotationMarksOfEveryKindAndMarkdownQuotesAreRead() {
        let found = DocumentCitations.quotedTexts(in: """
        He wrote "the offer is valid until 30 April" and «la entrega tarda seis semanas», also 「納期は注文から六週間です」.
        > Delivery within 6 weeks of the order.
        A "word" alone is no quote.
        """)
        #expect(found.contains("the offer is valid until 30 April"))
        #expect(found.contains("la entrega tarda seis semanas"))
        #expect(found.contains("納期は注文から六週間です"))
        #expect(found.contains("Delivery within 6 weeks of the order."))
        #expect(!found.contains("word"))
    }

    @Test func anAnswerTheAppLookedUpGetsTheLinesItRestsOn() {
        let cv = PipelineFixtures.cv
        let docs = documents([("Lebenslauf.pdf", cv)])
        // The age answer states the birth date in words; the document
        // writes it as 14.03.1981.
        let answer = DocumentAnswers.answer(for: "Wie alt bin ich?", source: cv, language: .german,
                                            today: PipelineFixtures.now, timeZone: PipelineFixtures.berlin)
        let text = try? #require(answer)
        guard let text else { return }
        let sources = DocumentCitations.sources(retrieved: nil, answer: text, answeredByApp: true, documents: docs)
        #expect(sources.count == 1)
        #expect(sources.first?.quote == "Geburtsdatum: 14.03.1981")
        #expect(sources.first?.documentId == docs[0].id)
        #expect(sources.first?.passage == nil)
        if let offset = sources.first?.quoteLocation?.offset {
            #expect(String(Array(cv)[offset..<(offset + 24)]) == "Geburtsdatum: 14.03.1981")
        }
        #expect(sources.first?.quoteLocation?.section == "Persönliche Daten")

        // An answer that lists the document's own entries quotes them.
        let listed = "Deine Stationen:\n- Café am Markt, Ravensburg\t10/10 - 03/15\n- Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada"
        let entries = DocumentCitations.sources(retrieved: nil, answer: listed, answeredByApp: true, documents: docs).compactMap(\.quote)
        #expect(entries.contains { $0.hasPrefix("Café am Markt, Ravensburg") })
        #expect(entries.contains { $0.contains("Harbour Beans") })

        // Nothing of the document in the answer: the document itself is
        // the source, without a quote that would have to be made up.
        let plain = DocumentCitations.sources(retrieved: nil, answer: "Das steht dort nicht.", answeredByApp: true, documents: docs)
        #expect(plain.count == 1 && plain[0].quote == nil && plain[0].documentId == docs[0].id)
        // And a model's answer with nothing of it has no document source
        // at all when no passage was given.
        #expect(DocumentCitations.sources(retrieved: nil, answer: "Das steht dort nicht.", answeredByApp: false, documents: docs).isEmpty)
    }

    @Test func noMoreThanAFewQuotesAndNoneLongerThanTheLimit() {
        let lines = (1...12).map { "Eintrag Nummer \($0): Lieferung nach Lindau am \($0). Mai, geprüft und abgelegt." }
        let text = lines.joined(separator: "\n")
        let docs = documents([("Liste.txt", text)])
        let answer = lines.map { "- " + $0 }.joined(separator: "\n")
        let sources = DocumentCitations.sources(retrieved: nil, answer: answer, answeredByApp: true, documents: docs)
        #expect(sources.count == DocumentCitations.maxQuotes)
        let long = String(repeating: "Ein sehr langer Satz ohne Ende und ohne Punkt und mit vielen Wörtern ", count: 12)
        let longDocs = documents([("Lang.txt", long)])
        let quoted = DocumentCitations.sources(retrieved: nil, answer: "„" + long.prefix(590) + "“", answeredByApp: false, documents: longDocs)
        #expect((quoted.first?.quote?.count ?? 0) == DocumentCitations.maxQuoteLength)
        #expect(quoted.first?.quoteLocation?.length == DocumentCitations.maxQuoteLength)
    }

    // MARK: - Stored

    @Test func aSourceKeepsItsPassageAndAnOlderOneReadsWithout() throws {
        let source = SourceReference(
            kind: .document, title: "Mietvertrag.pdf", documentId: UUID(), quote: "Kaution",
            quoteLocation: .init(page: 2, offset: 140, length: 7), passage: .init(page: 1, section: "Miete", offset: 0, length: 300))
        let data = try JSONEncoder().encode([source])
        let back = try JSONDecoder().decode([SourceReference].self, from: data)
        #expect(back == [source])
        #expect(back[0].passage?.section == "Miete")
        // As answers saved before there were passages.
        let old = #"[{"id":"\#(UUID().uuidString)","kind":"document","title":"Alt.pdf"}]"#
        let decoded = try JSONDecoder().decode([SourceReference].self, from: Data(old.utf8))
        #expect(decoded[0].passage == nil && decoded[0].quote == nil && decoded[0].title == "Alt.pdf")
    }

    @Test func theAppsDocumentAnswersAreTheOnesThatGetDocumentSources() {
        #expect(AppAnswer.Kind.documentAnswer.restsOnDocument)
        #expect(AppAnswer.Kind.documentCheck.restsOnDocument)
        #expect(AppAnswer.Kind.documentText.restsOnDocument)
        #expect(!AppAnswer.Kind.tool.restsOnDocument)
        #expect(!AppAnswer.Kind.memory.restsOnDocument)
        #expect(!AppAnswer.Kind.pageText.restsOnDocument)
    }

    // MARK: - With the stored documents

    @Test func thePassagesTheChatRetrievesAreFoundInTheStoredDocument() async throws {
        let id = try await DocumentIndex.shared.store(name: "Mietvertrag Seestraße.txt", fullText: "\n" + Self.lease + "\n\n")
        let documents = TurnDocuments(project: [id])
        let question = "Wie hoch ist die Kaution laut Mietvertrag?"
        let retrieved = await documents.passages(for: question, windowTokens: 8192)
        let passages = try #require(retrieved)
        // Which documents the prompt drew on is read from the passages.
        #expect(await DocumentCitations.ids(of: [UUID(), id], namedIn: passages) == [id])
        let sources = await DocumentCitations.sources(
            retrieved: passages, answer: "Die Kaution beträgt 2.940 Euro.", answeredByApp: false, documentIds: [id])
        #expect(sources.count == 1)
        #expect(sources.first?.documentId == id)
        #expect(sources.first?.title == "Mietvertrag Seestraße.txt")
        // Positions are in the text a reader of the document is shown.
        let shown = try #require(await DocumentIndex.shared.fullText(for: id))
        let passage = try #require(sources.first?.passage)
        let offset = try #require(passage.offset), length = try #require(passage.length)
        #expect(String(Array(shown)[offset..<(offset + length)]).contains("Kaution: drei Monatskaltmieten"))
        await DocumentIndex.shared.removeDocument(id)
        // A document that is gone gives no source.
        #expect(await DocumentCitations.sources(retrieved: passages, answer: "x", answeredByApp: false, documentIds: [id]).isEmpty)
    }

    // MARK: - What retrieval takes for a match

    @Test func aQuestionThatSharesOnlySmallWordsWithAFilePullsNothingIn() async throws {
        let id = try await DocumentIndex.shared.store(
            name: "Kitchen measurements.txt",
            fullText: "The kitchen is 3.2 by 4.1 meters. The height of the ceiling is 2.55 meters. The window is 1.4 meters wide.")
        let documents = TurnDocuments(project: [id])
        // "is", "the" and "of" are in every English text.
        #expect(await documents.passages(for: "What is the capital of Portugal?", windowTokens: 8192) == nil)
        #expect(await documents.passages(for: "How wide is the window?", windowTokens: 8192)?.contains("1.4 meters") == true)
        await DocumentIndex.shared.removeDocument(id)
    }

    @Test func theDocumentsOfATurnAreSearchedInAFixedOrder() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let documents = TurnDocuments(attached: [b, a], library: [c, a], project: [d, c, b])
        #expect(documents.searchable == [b, a, c, d])
        #expect(documents.background == [c, d])
        #expect(documents.projectOnly == [d])
        #expect(documents.attachedHere == [b, a])
        #expect(TurnDocuments.passageBudget(windowTokens: 4096) == 3072)
        #expect(TurnDocuments.passageBudget(windowTokens: 32768) == 12000)
        #expect(TurnDocuments().searchable.isEmpty)
    }
}
