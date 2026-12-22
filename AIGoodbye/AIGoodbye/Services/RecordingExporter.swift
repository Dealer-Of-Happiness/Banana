//
//  RecordingExporter.swift
//  AIGoodbye
//
//  A recording as a file someone else can open: a Word document, Markdown
//  or plain text with the summary and the transcript, and subtitles (SRT,
//  WebVTT) with the time of every passage.
//
//  Everything is written here, by hand, from the recording alone: no
//  library, no template file, nothing fetched. A Word document is a ZIP
//  archive of a few small XML files, and `ZipArchive` below writes exactly
//  that much of the ZIP format.
//

import Foundation
import os

nonisolated enum RecordingExporter {

    /// Written into every export, so a file found later says where it came from.
    static let appName = "AiGoodbye"

    enum Format: String, CaseIterable, Identifiable, Sendable {
        case word, markdown, text, srt, webVTT

        var id: String { rawValue }

        var fileExtension: String {
            switch self {
            case .word: return "docx"
            case .markdown: return "md"
            case .text: return "txt"
            case .srt: return "srt"
            case .webVTT: return "vtt"
            }
        }

        /// Subtitles are made of the transcript alone.
        var needsTranscript: Bool { self == .srt || self == .webVTT }
    }

    /// What an export is made of. Plain values, taken from a `Recording` on
    /// the main actor, so the files can be built anywhere.
    struct Content: Equatable, Sendable {
        var title: String
        var createdAt: Date
        var duration: TimeInterval
        var transcript: String
        var summary: String?
        var segments: [TranscriptSegment]?

        /// The line under the title: when, how long, and which app.
        var byline: String {
            "\(createdAt.aigFormatted(date: .abbreviated, time: .shortened)) · \(durationText(duration)) · \(appName)"
        }
    }

    // MARK: - Files

    /// Write `content` as a file in the temporary folder and return it, or
    /// nil when it could not be written.
    static func file(for content: Content, format: Format) -> URL? {
        let data: Data
        switch format {
        case .word: data = docx(for: content)
        case .markdown: data = Data(markdown(for: content).utf8)
        case .text: data = Data(plainText(for: content).utf8)
        case .srt: data = Data(srt(for: content).utf8)
        case .webVTT: data = Data(webVTT(for: content).utf8)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(fileName(for: content.title) + "." + format.fileExtension)
        do {
            // Previous exports with the same name are replaced, not accumulated.
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            RecorderLog.log.error("An export could not be written: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// A title as a file name: nothing a file system refuses, not too long.
    static func fileName(for title: String) -> String {
        let cleaned = title
            .components(separatedBy: CharacterSet(charactersIn: "/\\?%*|\"<>:").union(.newlines).union(.controlCharacters))
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? L10n.text("Recording") : String(cleaned.prefix(60))
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0).rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    // MARK: - Markdown and plain text

    static func markdown(for content: Content) -> String {
        var out = "# \(content.title)\n\n_\(content.byline)_\n\n"
        if let summary = content.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            out += summary + "\n\n"
        }
        if !content.transcript.isEmpty {
            out += "## " + L10n.text("Transcript") + "\n\n" + content.transcript + "\n"
        }
        return out
    }

    static func plainText(for content: Content) -> String {
        var out = "\(content.title)\n\(content.byline)\n\n"
        if let summary = content.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            for block in blocks(ofMarkdown: summary) {
                switch block {
                case .heading(let text): out += text.uppercased(with: L10n.locale) + "\n"
                case .bullet(let text): out += "- " + text + "\n"
                case .paragraph(let text): out += text + "\n"
                case .gap: out += "\n"
                }
            }
            out += "\n"
        }
        if !content.transcript.isEmpty {
            out += L10n.text("Transcript").uppercased(with: L10n.locale) + "\n\n" + content.transcript + "\n"
        }
        return out
    }

    /// The little Markdown a summary is written in, line by line.
    enum Block: Equatable {
        case heading(String)
        case bullet(String)
        case paragraph(String)
        case gap
    }

    static func blocks(ofMarkdown text: String) -> [Block] {
        var blocks: [Block] = []
        for raw in text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if blocks.last != .gap, !blocks.isEmpty { blocks.append(.gap) }
            } else if line.hasPrefix("#") {
                blocks.append(.heading(plain(String(line.drop(while: { $0 == "#" })))))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                blocks.append(.bullet(plain(String(line.dropFirst(2)))))
            } else {
                blocks.append(.paragraph(plain(line)))
            }
        }
        while blocks.last == .gap { blocks.removeLast() }
        return blocks
    }

    /// A line without its emphasis marks.
    private static func plain(_ line: String) -> String {
        line.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Subtitles

    /// The transcript in timed pieces: the engine's own word times when the
    /// recording has them, otherwise the text spread over the recording's
    /// length in proportion to its letters (`timesAreMeasured` is false).
    static func cues(for content: Content) -> (cues: [TranscriptSegment], timesAreMeasured: Bool) {
        if let segments = content.segments, !segments.isEmpty {
            return (tidied(segments), true)
        }
        let pieces = subtitlePieces(of: content.transcript)
        guard !pieces.isEmpty else { return ([], false) }
        let length = max(content.duration, Double(pieces.count))
        let weights = pieces.map { Double(max($0.count, 1)) }
        let total = weights.reduce(0, +)
        var cues: [TranscriptSegment] = []
        var clock = 0.0
        for (piece, weight) in zip(pieces, weights) {
            let share = length * weight / total
            cues.append(TranscriptSegment(start: clock, end: clock + share, text: piece))
            clock += share
        }
        return (tidied(cues), false)
    }

    /// In order, none ending before it starts, none running into the next.
    private static func tidied(_ segments: [TranscriptSegment]) -> [TranscriptSegment] {
        var cues = segments
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.start.isFinite && $0.end.isFinite }
            .sorted { $0.start < $1.start }
        for index in cues.indices {
            cues[index].start = max(cues[index].start, 0)
            if cues[index].end < cues[index].start + 0.3 { cues[index].end = cues[index].start + 0.3 }
            if index + 1 < cues.count, cues[index].end > cues[index + 1].start {
                cues[index].end = max(cues[index + 1].start, cues[index].start + 0.001)
            }
        }
        return cues
    }

    /// A transcript without times, cut into pieces a subtitle can show.
    static func subtitlePieces(of transcript: String, maxCharacters: Int = 84) -> [String] {
        var pieces: [String] = []
        var current = ""
        func close() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { pieces.append(trimmed) }
            current = ""
        }
        let enders: Set<Character> = [".", "!", "?", "。", "！", "？", "…"]
        for paragraph in transcript.components(separatedBy: .newlines) {
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: true) {
                // A word longer than a whole subtitle (text without spaces,
                // as in Chinese or Japanese) is cut by letters.
                var rest = Substring(word)
                while rest.count > maxCharacters {
                    close()
                    pieces.append(String(rest.prefix(maxCharacters)))
                    rest = rest.dropFirst(maxCharacters)
                }
                if current.count + rest.count + 1 > maxCharacters { close() }
                current += (current.isEmpty ? "" : " ") + rest
                if let last = rest.last, enders.contains(last), current.count >= 24 { close() }
            }
            close()
        }
        return pieces
    }

    /// At most two lines, broken between words near the middle.
    static func wrapped(_ text: String, lineLength: Int = 42) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard flat.count > lineLength else { return flat }
        let middle = flat.index(flat.startIndex, offsetBy: flat.count / 2)
        let before = flat[..<middle].lastIndex(of: " ")
        let after = flat[middle...].firstIndex(of: " ")
        let cut: String.Index?
        switch (before, after) {
        case let (b?, a?):
            cut = flat.distance(from: b, to: middle) <= flat.distance(from: middle, to: a) ? b : a
        default:
            cut = before ?? after
        }
        guard let cut else { return flat }
        return flat[..<cut].trimmingCharacters(in: .whitespaces) + "\n"
            + flat[flat.index(after: cut)...].trimmingCharacters(in: .whitespaces)
    }

    /// "01:02:03,456" (SRT) or "01:02:03.456" (WebVTT).
    static func timestamp(_ seconds: TimeInterval, separator: String) -> String {
        let milliseconds = Int((max(seconds, 0) * 1000).rounded())
        return String(format: "%02d:%02d:%02d%@%03d",
                      milliseconds / 3_600_000, (milliseconds / 60_000) % 60,
                      (milliseconds / 1000) % 60, separator, milliseconds % 1000)
    }

    static func srt(for content: Content) -> String {
        let cues = cues(for: content).cues
        var out = ""
        for (index, cue) in cues.enumerated() {
            out += "\(index + 1)\n"
            out += "\(timestamp(cue.start, separator: ",")) --> \(timestamp(cue.end, separator: ","))\n"
            out += wrapped(cue.text) + "\n\n"
        }
        return out
    }

    static func webVTT(for content: Content) -> String {
        let (cues, measured) = cues(for: content)
        // A title line may not contain "-->" or a line break.
        let title = content.title.replacingOccurrences(of: "-->", with: "->").replacingOccurrences(of: "\n", with: " ")
        var out = "WEBVTT - \(title)\n\n"
        if !measured, !cues.isEmpty {
            out += "NOTE " + L10n.text("The times are approximate: this recording was saved without the time of each word.") + "\n\n"
        }
        for cue in cues {
            out += "\(timestamp(cue.start, separator: ".")) --> \(timestamp(cue.end, separator: "."))\n"
            // "&" and "<" start markup in WebVTT.
            let text = wrapped(cue.text)
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            out += text + "\n\n"
        }
        return out
    }

    // MARK: - Word

    /// A Word document: the title, the byline, the summary with its headings
    /// and bullet points, and the transcript paragraph by paragraph.
    static func docx(for content: Content) -> Data {
        var body = paragraph(content.title, style: "Title")
        body += paragraph(content.byline, style: "Subtitle")
        if let summary = content.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            for block in blocks(ofMarkdown: summary) {
                switch block {
                case .heading(let text): body += paragraph(text, style: "Heading1")
                case .bullet(let text): body += paragraph("• " + text, style: "ListParagraph")
                case .paragraph(let text): body += paragraph(text)
                case .gap: break
                }
            }
        }
        if !content.transcript.isEmpty {
            body += paragraph(L10n.text("Transcript"), style: "Heading1")
            for piece in content.transcript.components(separatedBy: "\n")
                .map({ $0.trimmingCharacters(in: .whitespaces) }) where !piece.isEmpty {
                body += paragraph(piece)
            }
        }
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(body)<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1417" w:right="1417" w:bottom="1134" w:left="1417" w:header="708" w:footer="708" w:gutter="0"/></w:sectPr></w:body></w:document>
        """
        var archive = ZipArchive()
        archive.add("[Content_Types].xml", Data(contentTypes.utf8))
        archive.add("_rels/.rels", Data(packageRelationships.utf8))
        archive.add("docProps/core.xml", Data(coreProperties(for: content).utf8))
        archive.add("word/document.xml", Data(document.utf8))
        archive.add("word/styles.xml", Data(styles.utf8))
        archive.add("word/_rels/document.xml.rels", Data(documentRelationships.utf8))
        return archive.finished()
    }

    private static func paragraph(_ text: String, style: String? = nil) -> String {
        let properties = style.map { "<w:pPr><w:pStyle w:val=\"\($0)\"/></w:pPr>" } ?? ""
        return "<w:p>\(properties)<w:r><w:t xml:space=\"preserve\">\(xmlEscaped(text))</w:t></w:r></w:p>"
    }

    /// Text as XML character data. Control characters XML 1.0 forbids (a
    /// recognizer or a model can emit them) are dropped: one of them makes
    /// Word refuse the whole file.
    static func xmlEscaped(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\t", "\n": out += " "
            default:
                let value = scalar.value
                let forbidden = value < 0x20 || value == 0xFFFE || value == 0xFFFF
                if !forbidden { out.unicodeScalars.append(scalar) }
            }
        }
        return out
    }

    private static let contentTypes = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>
    """

    private static let packageRelationships = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>
    """

    private static let documentRelationships = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>
    """

    private static func coreProperties(for content: Content) -> String {
        let created = ISO8601DateFormatter().string(from: content.createdAt)
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>\(xmlEscaped(content.title))</dc:title><dc:creator>\(xmlEscaped(appName))</dc:creator><dcterms:created xsi:type="dcterms:W3CDTF">\(created)</dcterms:created></cp:coreProperties>
        """
    }

    /// The five styles the document uses. Sizes are half-points, spacing is
    /// twentieths of a point.
    private static let styles = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style><w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:after="80"/></w:pPr><w:rPr><w:b/><w:sz w:val="40"/><w:szCs w:val="40"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Subtitle"><w:name w:val="Subtitle"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:after="320"/></w:pPr><w:rPr><w:color w:val="595959"/><w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="320" w:after="120"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="28"/><w:szCs w:val="28"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:after="80"/><w:ind w:left="360" w:hanging="240"/></w:pPr></w:style></w:styles>
    """
}

// MARK: - ZIP

/// Just enough of the ZIP format for an Office document: entries one after
/// the other, a directory of them, and an end record. Entries are deflated
/// when that makes them smaller (a long transcript shrinks to a third).
nonisolated struct ZipArchive {
    private var data = Data()
    private var directory = Data()
    private var count: UInt16 = 0

    mutating func add(_ name: String, _ contents: Data) {
        let nameBytes = Array(name.utf8)
        let checksum = Self.crc32(contents)
        // `NSData.compressed(using: .zlib)` writes a raw deflate stream,
        // which is what a ZIP entry holds.
        var stored = contents
        var method: UInt16 = 0
        if contents.count > 64,
           let deflated = try? (contents as NSData).compressed(using: .zlib) as Data,
           deflated.count < contents.count {
            stored = deflated
            method = 8
        }
        let offset = UInt32(data.count)

        var header = Data()
        header.append(le32: 0x0403_4B50)                 // local file header
        header.append(le16: 20)                          // version needed
        header.append(le16: 0x0800)                      // names are UTF-8
        header.append(le16: method)
        header.append(le16: 0)                           // time
        header.append(le16: 0x0021)                      // date: 1 January 1980
        header.append(le32: checksum)
        header.append(le32: UInt32(stored.count))
        header.append(le32: UInt32(contents.count))
        header.append(le16: UInt16(nameBytes.count))
        header.append(le16: 0)                           // extra field
        data.append(header)
        data.append(contentsOf: nameBytes)
        data.append(stored)

        directory.append(le32: 0x0201_4B50)              // directory entry
        directory.append(le16: 20)                       // version made by
        directory.append(le16: 20)                       // version needed
        directory.append(le16: 0x0800)
        directory.append(le16: method)
        directory.append(le16: 0)
        directory.append(le16: 0x0021)
        directory.append(le32: checksum)
        directory.append(le32: UInt32(stored.count))
        directory.append(le32: UInt32(contents.count))
        directory.append(le16: UInt16(nameBytes.count))
        directory.append(le16: 0)                        // extra field
        directory.append(le16: 0)                        // comment
        directory.append(le16: 0)                        // disk number
        directory.append(le16: 0)                        // internal attributes
        directory.append(le32: 0)                        // external attributes
        directory.append(le32: offset)
        directory.append(contentsOf: nameBytes)
        count += 1
    }

    func finished() -> Data {
        var out = data
        let directoryOffset = UInt32(out.count)
        out.append(directory)
        out.append(le32: 0x0605_4B50)                    // end of directory
        out.append(le16: 0)
        out.append(le16: 0)
        out.append(le16: count)
        out.append(le16: count)
        out.append(le32: UInt32(directory.count))
        out.append(le32: directoryOffset)
        out.append(le16: 0)                              // comment
        return out
    }

    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
        return value
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private nonisolated extension Data {
    mutating func append(le16 value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func append(le32 value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8(value >> 24))
    }
}

extension Recording {
    /// This recording as the plain values an export is made of.
    var exportContent: RecordingExporter.Content {
        RecordingExporter.Content(title: title, createdAt: createdAt, duration: duration,
                                  transcript: transcript, summary: summary, segments: segments)
    }
}
