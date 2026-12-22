//
//  RecordingExporterTests.swift
//  AIGoodbyeTests
//
//  A recording as a Word document, subtitles, Markdown and plain text, and
//  the audio files behind it. The Word document is unpacked again here and
//  every part parsed, so a file Word would refuse fails a test first.
//  Invented names and content.
//

import AVFoundation
import Foundation
import Testing
@testable import AIGoodbye

struct RecordingExporterTests {

    static let transcript = """
    Guten Morgen, Mara. Hast du die Unterlagen für den Umzug nach Lindau schon durchgesehen? Ja, gestern Abend. \
    Die Kaution beträgt 3200 Euro & steht auf Seite <4>.

    Dann rufe ich morgen die Hausverwaltung in Bregenz an. Sie sagte: "Bis Freitag".
    """

    static let summary = """
    ## Zusammenfassung
    Mara und Jonas von Halden planen den Umzug nach Lindau.

    ## Kernpunkte
    - Die Kaution beträgt **3200 Euro**.
    * Der Transporter wird am Samstag abgeholt.

    ## Aufgaben
    - Jonas ruft die Hausverwaltung an.
    """

    static func content(segments: [TranscriptSegment]? = nil, duration: TimeInterval = 3730) -> RecordingExporter.Content {
        RecordingExporter.Content(
            title: "Umzug nach Lindau: Plan / Kosten", createdAt: Date(timeIntervalSince1970: 1_797_000_000),
            duration: duration, transcript: transcript, summary: summary, segments: segments
        )
    }

    static let timed = [
        TranscriptSegment(start: 0.52, end: 5.9, text: "Guten Morgen, Mara. Hast du die Unterlagen für den Umzug nach Lindau schon durchgesehen?"),
        TranscriptSegment(start: 6.4, end: 12.75, text: "Ja, gestern Abend."),
        TranscriptSegment(start: 3725.004, end: 3728.2, text: "Bis Freitag <dann> & tschüss."),
    ]

    // MARK: - ZIP and Word

    /// The entries of a ZIP archive, read from its directory and unpacked.
    static func unzip(_ archive: Data) throws -> [String: Data] {
        let bytes = [UInt8](archive)
        func le16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        func le32(_ at: Int) -> Int { le16(at) | le16(at + 2) << 16 }
        let end = bytes.count - 22
        try #require(end >= 0 && le32(end) == 0x0605_4B50, "end record")
        let count = le16(end + 10)
        var offset = le32(end + 16)
        try #require(offset + le32(end + 12) == end, "the directory ends where the end record starts")
        var entries: [String: Data] = [:]
        for _ in 0..<count {
            try #require(le32(offset) == 0x0201_4B50, "directory entry")
            let method = le16(offset + 10)
            let checksum = UInt32(le32(offset + 16))
            let packed = le32(offset + 20)
            let size = le32(offset + 24)
            let nameLength = le16(offset + 28)
            let local = le32(offset + 42)
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            try #require(le32(local) == 0x0403_4B50, "local header of \(name)")
            #expect(le16(local + 8) == method)
            #expect(le32(local + 18) == packed)
            let start = local + 30 + le16(local + 26) + le16(local + 28)
            let stored = Data(bytes[start..<(start + packed)])
            let data: Data
            switch method {
            case 0: data = stored
            case 8: data = try (stored as NSData).decompressed(using: .zlib) as Data
            default:
                Issue.record("unknown method \(method) for \(name)")
                data = Data()
            }
            #expect(data.count == size, "\(name)")
            #expect(ZipArchive.crc32(data) == checksum, "\(name)")
            entries[name] = data
            offset += 46 + nameLength + le16(offset + 30) + le16(offset + 32)
        }
        return entries
    }

    /// Collects the text of every `w:t` and the style of every paragraph.
    final class WordReader: NSObject, XMLParserDelegate {
        var paragraphs: [(style: String?, text: String)] = []
        private var inText = false
        private var style: String?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "w:p" { style = nil; text = "" }
            if name == "w:pStyle" { style = attributes["w:val"] }
            if name == "w:t" { inText = true }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inText { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "w:t" { inText = false }
            if name == "w:p" { paragraphs.append((style, text)) }
        }
    }

    @Test func theCrcIsTheStandardOne() {
        // The check value every CRC-32 implementation is tested with.
        #expect(ZipArchive.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(ZipArchive.crc32(Data()) == 0)
    }

    @Test func theWordDocumentIsAValidPackageOfWellFormedParts() throws {
        let entries = try Self.unzip(RecordingExporter.docx(for: Self.content()))
        #expect(Set(entries.keys) == [
            "[Content_Types].xml", "_rels/.rels", "docProps/core.xml",
            "word/document.xml", "word/styles.xml", "word/_rels/document.xml.rels",
        ])
        for (name, data) in entries {
            let parser = XMLParser(data: data)
            #expect(parser.parse(), "\(name): \(String(describing: parser.parserError))")
        }
        let types = String(decoding: try #require(entries["[Content_Types].xml"]), as: UTF8.self)
        #expect(types.contains("wordprocessingml.document.main+xml"))
        let relationships = String(decoding: try #require(entries["_rels/.rels"]), as: UTF8.self)
        #expect(relationships.contains("Target=\"word/document.xml\""))
    }

    @Test func theWordDocumentSaysWhatTheRecordingSays() throws {
        let entries = try Self.unzip(RecordingExporter.docx(for: Self.content()))
        let reader = WordReader()
        let parser = XMLParser(data: try #require(entries["word/document.xml"]))
        parser.delegate = reader
        #expect(parser.parse())

        let texts = reader.paragraphs.map(\.text)
        #expect(reader.paragraphs.first?.style == "Title")
        #expect(texts.first == "Umzug nach Lindau: Plan / Kosten")
        #expect(reader.paragraphs[1].style == "Subtitle")
        #expect(texts[1].contains("1:02:10") && texts[1].contains("AiGoodbye"))
        // The summary's headings, sentences and bullet points, without marks.
        let headings = reader.paragraphs.filter { $0.style == "Heading1" }.map(\.text)
        #expect(headings == ["Zusammenfassung", "Kernpunkte", "Aufgaben", L10n.text("Transcript")])
        #expect(texts.contains("• Die Kaution beträgt 3200 Euro."))
        #expect(texts.contains("• Der Transporter wird am Samstag abgeholt."))
        // The transcript paragraph by paragraph, with every character that
        // means something to XML intact.
        #expect(texts.contains { $0.hasSuffix("Die Kaution beträgt 3200 Euro & steht auf Seite <4>.") })
        #expect(texts.last == "Dann rufe ich morgen die Hausverwaltung in Bregenz an. Sie sagte: \"Bis Freitag\".")
        // Every style used is defined.
        let styles = String(decoding: try #require(entries["word/styles.xml"]), as: UTF8.self)
        for style in Set(reader.paragraphs.compactMap(\.style)) {
            #expect(styles.contains("w:styleId=\"\(style)\""), "\(style)")
        }
    }

    @Test func charactersXmlForbidsNeverReachTheDocument() throws {
        #expect(RecordingExporter.xmlEscaped("a\u{0B}b\u{00}c\u{1F}d\u{FFFE}e") == "abcde")
        #expect(RecordingExporter.xmlEscaped("Tom & \"Mara\" <3>\tx\ny") == "Tom &amp; &quot;Mara&quot; &lt;3&gt; x y")
        var content = Self.content()
        content.title = "Besprechung\u{0C} 会議 🎙"
        content.transcript = "Erste Zeile\u{01}.\n\n会議は火曜日です。"
        let entries = try Self.unzip(RecordingExporter.docx(for: content))
        for name in ["word/document.xml", "docProps/core.xml"] {
            let parser = XMLParser(data: try #require(entries[name]))
            #expect(parser.parse(), "\(name)")
        }
        let document = String(decoding: try #require(entries["word/document.xml"]), as: UTF8.self)
        #expect(document.contains("会議は火曜日です。"))
        #expect(document.contains("Besprechung 会議 🎙"))
    }

    @Test func aRecordingWithoutSummaryOrWordsStillExports() throws {
        var content = Self.content()
        content.summary = nil
        content.transcript = ""
        let entries = try Self.unzip(RecordingExporter.docx(for: content))
        #expect(XMLParser(data: try #require(entries["word/document.xml"])).parse())
        #expect(RecordingExporter.srt(for: content).isEmpty)
        #expect(RecordingExporter.webVTT(for: content).hasPrefix("WEBVTT"))
        #expect(RecordingExporter.plainText(for: content).hasPrefix("Umzug nach Lindau: Plan / Kosten\n"))
    }

    // MARK: - Subtitles

    @Test func srtNumbersEveryCueAndWritesTimesWithAComma() {
        let srt = RecordingExporter.srt(for: Self.content(segments: Self.timed))
        let blocks = srt.components(separatedBy: "\n\n").filter { !$0.isEmpty }
        #expect(blocks.count == 3)
        let first = blocks[0].components(separatedBy: "\n")
        #expect(first[0] == "1")
        #expect(first[1] == "00:00:00,520 --> 00:00:05,900")
        // Two lines at most, nothing lost.
        #expect(first.count == 4)
        #expect(first[2...].joined(separator: " ") == Self.timed[0].text)
        #expect(first[2].count <= 50 && first[3].count <= 50)
        let last = blocks[2].components(separatedBy: "\n")
        #expect(last[0] == "3")
        #expect(last[1] == "01:02:05,004 --> 01:02:08,200")
        #expect(last[2] == "Bis Freitag <dann> & tschüss.")
    }

    @Test func webVttHasItsHeaderDotsInTimesAndEscapedMarkup() {
        let vtt = RecordingExporter.webVTT(for: Self.content(segments: Self.timed))
        #expect(vtt.hasPrefix("WEBVTT - Umzug nach Lindau: Plan / Kosten\n\n"))
        #expect(vtt.contains("00:00:06.400 --> 00:00:12.750\nJa, gestern Abend.\n"))
        #expect(vtt.contains("01:02:05.004 --> 01:02:08.200\nBis Freitag &lt;dann&gt; &amp; tschüss.\n"))
        #expect(!vtt.contains("NOTE"))
        var arrow = Self.content(segments: Self.timed)
        arrow.title = "A --> B\nzweite Zeile"
        #expect(RecordingExporter.webVTT(for: arrow).hasPrefix("WEBVTT - A -> B zweite Zeile\n\n"))
    }

    @Test func aRecordingWithoutWordTimesGetsEvenlySpreadCuesAndSaysSo() {
        let content = Self.content(segments: nil, duration: 60)
        let (cues, measured) = RecordingExporter.cues(for: content)
        #expect(!measured)
        #expect(cues.count >= 3)
        #expect(cues.first?.start == 0)
        #expect(abs((cues.last?.end ?? 0) - 60) < 0.01)
        for (cue, next) in zip(cues, cues.dropFirst()) {
            #expect(cue.end > cue.start)
            #expect(cue.end <= next.start + 0.0001)
        }
        // Every word of the transcript is in a cue, in order.
        let words = Self.transcript.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        #expect(cues.flatMap { $0.text.split(separator: " ").map(String.init) } == words)
        #expect(RecordingExporter.webVTT(for: content).contains("\nNOTE "))
    }

    @Test func cuesAreInOrderAndNeverOverlap() {
        let messy = [
            TranscriptSegment(start: 10, end: 9, text: "endet vor dem Anfang"),
            TranscriptSegment(start: 2, end: 12, text: "läuft in die nächste hinein"),
            TranscriptSegment(start: 20, end: 21, text: "   "),
            TranscriptSegment(start: -1, end: 1, text: "beginnt vor null"),
        ]
        let cues = RecordingExporter.cues(for: Self.content(segments: messy)).cues
        #expect(cues.map(\.text) == ["beginnt vor null", "läuft in die nächste hinein", "endet vor dem Anfang"])
        #expect(cues[0].start == 0)
        #expect(cues[1].end == 10)
        #expect(cues[2].end > cues[2].start)
    }

    @Test func timestampsAndWrapping() {
        #expect(RecordingExporter.timestamp(0, separator: ",") == "00:00:00,000")
        #expect(RecordingExporter.timestamp(3599.9996, separator: ".") == "01:00:00.000")
        #expect(RecordingExporter.timestamp(14_400.25, separator: ".") == "04:00:00.250")
        #expect(RecordingExporter.timestamp(-3, separator: ",") == "00:00:00,000")
        #expect(RecordingExporter.wrapped("Kurz.") == "Kurz.")
        let long = "Der Transporter wird am Samstag um acht Uhr in Konstanz abgeholt."
        let lines = RecordingExporter.wrapped(long).components(separatedBy: "\n")
        #expect(lines.count == 2)
        #expect(lines.joined(separator: " ") == long)
        #expect(abs(lines[0].count - lines[1].count) < 14)
        // Text without spaces is cut by letters into pieces that fit.
        let pieces = RecordingExporter.subtitlePieces(of: String(repeating: "会議は火曜日です。", count: 30), maxCharacters: 40)
        #expect(pieces.allSatisfy { $0.count <= 40 })
        #expect(pieces.joined() == String(repeating: "会議は火曜日です。", count: 30))
    }

    // MARK: - Text and files

    @Test func markdownAndPlainTextCarryTitleSummaryAndTranscript() {
        let markdown = RecordingExporter.markdown(for: Self.content())
        #expect(markdown.hasPrefix("# Umzug nach Lindau: Plan / Kosten\n\n_"))
        #expect(markdown.contains("## Kernpunkte\n- Die Kaution beträgt **3200 Euro**."))
        #expect(markdown.contains("## " + L10n.text("Transcript") + "\n\nGuten Morgen, Mara."))
        let text = RecordingExporter.plainText(for: Self.content())
        #expect(text.contains("\nKERNPUNKTE\n- Die Kaution beträgt 3200 Euro.\n- Der Transporter wird am Samstag abgeholt.\n"))
        #expect(!text.contains("#") && !text.contains("**"))
        #expect(text.hasSuffix("Sie sagte: \"Bis Freitag\".\n"))
        // No dashes that are not hyphens in what the app writes around the text.
        for output in [markdown, text] {
            let own = output.replacingOccurrences(of: Self.transcript, with: "")
            #expect(!own.contains("—") && !own.contains("–"))
        }
    }

    @Test func fileNamesAreSafeAndEveryFormatIsWritten() throws {
        #expect(RecordingExporter.fileName(for: "Umzug nach Lindau: Plan / Kosten") == "Umzug nach Lindau- Plan - Kosten")
        #expect(RecordingExporter.fileName(for: "  ..  ") == L10n.text("Recording"))
        #expect(RecordingExporter.fileName(for: String(repeating: "ä", count: 200)).count == 60)
        #expect(RecordingExporter.fileName(for: "Zeile\nzwei") == "Zeile-zwei")
        for format in RecordingExporter.Format.allCases {
            let url = try #require(RecordingExporter.file(for: Self.content(segments: Self.timed), format: format))
            defer { try? FileManager.default.removeItem(at: url) }
            #expect(url.pathExtension == format.fileExtension)
            #expect(url.deletingPathExtension().lastPathComponent == "Umzug nach Lindau- Plan - Kosten")
            let size = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
            #expect(size > 100)
        }
        // Written twice, there is still one file.
        let again = try #require(RecordingExporter.file(for: Self.content(), format: .text))
        #expect(FileManager.default.fileExists(atPath: again.path))
        try? FileManager.default.removeItem(at: again)
    }
}

// MARK: - The audio files

struct RecordingAudioTests {

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aig-audio-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func aCaptureCutOffMidPacketBecomesAnOrdinaryAudioFile() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let capture = folder.appendingPathComponent("capture.aac")
        try await MainActor.run { try RecordingStoreTests.writeCapture(to: capture, seconds: 2.0, cutShort: true) }

        let finished = folder.appendingPathComponent("finished.m4a")
        let packets = try RecordingAudio.rewrap(from: capture, to: finished)
        // 1024 samples a packet at 44.1 kHz: about 86 for two seconds.
        #expect(packets > 80 && packets < 95)
        let length = try #require(RecordingAudio.duration(of: finished))
        #expect(length > 1.85 && length < 2.15)
        // A player opens it and agrees about the length.
        let player = try AVAudioPlayer(contentsOf: finished)
        #expect(abs(player.duration - length) < 0.01)
        // And the sound in it is the sound that was recorded, not silence.
        let file = try AVAudioFile(forReading: finished)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44_100))
        try file.read(into: buffer, frameCount: 44_100)
        let samples = try #require(buffer.floatChannelData?[0])
        let peak = (0..<Int(buffer.frameLength)).map { abs(samples[$0]) }.max() ?? 0
        #expect(peak > 0.1)
    }

    @Test func finishingACaptureRenamesItAndRemovesTheStream() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let capture = folder.appendingPathComponent("A1.aac")
        try await MainActor.run { try RecordingStoreTests.writeCapture(to: capture) }
        #expect(RecordingAudio.finishCapture(named: "A1.aac", in: folder) == "A1.m4a")
        #expect(!FileManager.default.fileExists(atPath: capture.path))
        #expect(RecordingAudio.duration(of: folder.appendingPathComponent("A1.m4a")) != nil)
        // Finished audio is left as it is.
        #expect(RecordingAudio.finishCapture(named: "A1.m4a", in: folder) == "A1.m4a")
    }

    @Test func aCaptureThatCannotBeReadIsKeptAsItIs() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let broken = folder.appendingPathComponent("B2.aac")
        try Data("this is not audio".utf8).write(to: broken)
        // Never deleted, never renamed: whatever is in it is all there is.
        #expect(RecordingAudio.finishCapture(named: "B2.aac", in: folder) == "B2.aac")
        #expect(FileManager.default.fileExists(atPath: broken.path))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("B2.m4a").path))
        #expect(RecordingAudio.duration(of: broken) == nil)
        #expect(RecordingAudio.duration(of: folder.appendingPathComponent("missing.m4a")) == nil)
    }
}
