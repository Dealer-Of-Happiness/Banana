//
//  DocumentText.swift
//  AIGoodbye
//
//  Reading a text file the way people actually save them.
//
//  `String(contentsOf:encoding: .utf8)` rejects a Russian .txt from Windows
//  (Windows-1251), a Greek one (Windows-1253), Shift-JIS or GB18030 exports,
//  and UTF-16 with a byte-order mark - which is what Notepad and many tools
//  write. For an app shipping in those languages the import then failed
//  with a raw Foundation error. This tries, in order: the encoding the
//  file declares (BOM), Foundation's detector, and the common legacy code
//  pages, before giving up.
//
//  Rich text and web pages are reduced to their words first. Read as plain
//  text they handed the model `{\rtf1\ansi…` control words or a page of
//  tags and scripts, and the user a "document" nobody could ask about.
//

import Foundation
import UIKit

nonisolated enum DocumentText {

    static func read(_ url: URL) throws -> String {
        switch url.pathExtension.lowercased() {
        case "rtf":
            return try attributedText(url, type: .rtf)
        case "rtfd":
            return try attributedText(url, type: .rtfd)
        case "html", "htm", "xhtml":
            return plainText(fromHTML: try readEncoded(url))
        default:
            let text = try readEncoded(url)
            return looksLikeWebPage(text) ? webPageText(text) : text
        }
    }

    /// A web page saved as a text file - the usual way to keep code from a
    /// chat on a phone. Read as text, the summary was about the markup: the
    /// opening of such a page is mostly style rules, and in tests the
    /// smallest model summarised pages like that as "a stylised profile
    /// picture" with an avatar - read into rules for rounded corners, not
    /// anything the page showed. Read as a page, it summarised the words.
    static func looksLikeWebPage(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("<!doctype html") || (lower.contains("<html") && lower.contains("<body"))
    }

    /// The words of a page saved as text, around and inside any Markdown
    /// code fence it came in. When the page has no words at all - cut off
    /// before its body - the text is left as it was rather than lost.
    static func webPageText(_ text: String) -> String {
        let words = plainText(fromHTML: text)
            .replacingOccurrences(of: #"```[\w-]*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? text : words
    }

    // MARK: - Plain text in any common encoding

    private static func readEncoded(_ url: URL) throws -> String {
        var declared = String.Encoding.utf8
        if let text = try? String(contentsOf: url, usedEncoding: &declared) {
            return text
        }

        let data = try Data(contentsOf: url)

        var converted: NSString?
        let detected = NSString.stringEncoding(
            for: data,
            encodingOptions: [.allowLossyKey: false],
            convertedString: &converted,
            usedLossyConversion: nil
        )
        if detected != 0, let converted {
            return converted as String
        }

        let fallbacks: [String.Encoding] = [
            .utf16, .windowsCP1251, .windowsCP1253, .windowsCP1252,
            .shiftJIS, .japaneseEUC, .isoLatin1
        ]
        for encoding in fallbacks {
            if let text = String(data: data, encoding: encoding) {
                return text
            }
        }
        throw CocoaError(.fileReadInapplicableStringEncoding)
    }

    // MARK: - Rich text

    /// RTF and RTFD (a package: text plus attachments) through the system
    /// reader, which is safe off the main thread for these two types.
    private static func attributedText(_ url: URL, type: NSAttributedString.DocumentType) throws -> String {
        let attributed = try NSAttributedString(
            url: url,
            options: [.documentType: type],
            documentAttributes: nil
        )
        // Embedded pictures surface as object-replacement characters, which
        // mean nothing to a language model.
        return attributed.string.replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    // MARK: - HTML

    /// The words of a web page, without WebKit. NSAttributedString's HTML
    /// importer would be the obvious tool, but it must run on the main
    /// thread (elsewhere it waits on the main thread and times out), and
    /// every caller reads documents on a background task so a large file
    /// never freezes the chat.
    static func plainText(fromHTML html: String) -> String {
        var text = html
        // Content that is never displayed.
        text = replacing(#"(?is)<(script|style|head|noscript|template|svg)\b[^>]*>.*?</\1\s*>"#, in: text, with: " ")
        text = replacing(#"(?s)<!--.*?-->"#, in: text, with: " ")
        text = formFields(in: text)
        // Source line breaks mean nothing in HTML; markup decides the layout.
        text = replacing(#"\s+"#, in: text, with: " ")
        text = replacing(#"(?i)<br\s*/?>"#, in: text, with: "\n")
        text = replacing(#"(?i)<li\b[^>]*>"#, in: text, with: "\n• ")
        text = replacing(#"(?i)</(p|div|h[1-6]|tr|ul|ol|table|blockquote|pre|section|article|header|footer|aside|nav|dl|dt|dd|figure|figcaption)\s*>"#, in: text, with: "\n")
        text = replacing(#"(?i)<(p|div|h[1-6]|tr|table|blockquote|pre|section|article|header|footer|hr)\b[^>]*>"#, in: text, with: "\n")
        text = replacing(#"(?i)</t[dh]\s*>"#, in: text, with: "\t")
        // Whatever markup is left carries no text.
        text = replacing(#"<[^>]*>"#, in: text, with: "")
        text = decodeEntities(text)
        // Tidy what the markup left behind: runs of spaces, spaces at line
        // edges, and stacks of empty lines.
        // Tabs are kept: they are what separates table cells.
        text = replacing(#"[ \x{00A0}]+"#, in: text, with: " ")
        text = replacing(#"[ \t]*\n[ \t]*"#, in: text, with: "\n")
        text = replacing(#"\n{3,}"#, in: text, with: "\n\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Form fields as what a reader sees: an empty field is a blank line
    /// ("Beruf: ____"), a filled one its text, a choice the option picked.
    /// With the fields simply dropped, a form's labels ran together: a
    /// page with the fields "Beruf:" and "Über mich:" was summarised as
    /// "Beruf: Über mich". Hints inside empty fields (placeholder text)
    /// are left out, as the reader of the page sees them greyed out.
    static func formFields(in html: String) -> String {
        let blank = " ____ "
        var text = html
        // Lists to choose from: the chosen option, or a blank.
        text = mapping(#"(?is)<select\b[^>]*>(.*?)</select\s*>"#, in: text) { groups in
            let options = groups[1]
            guard let chosen = firstMatch(#"(?is)<option\b[^>]*\bselected\b[^>]*>(.*?)</option\s*>"#, in: options) else {
                return blank
            }
            let label = replacing(#"<[^>]*>"#, in: chosen, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return label.isEmpty ? blank : " " + label + " "
        }
        // Text areas: their text, or a blank.
        text = mapping(#"(?is)<textarea\b[^>]*>(.*?)</textarea\s*>"#, in: text) { groups in
            let content = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
            return content.isEmpty ? blank : " " + content + " "
        }
        // Single fields. Buttons and hidden fields carry nothing to read.
        text = mapping(#"(?is)<input\b([^>]*)>"#, in: text) { groups in
            let attributes = groups[1]
            let type = (attribute("type", in: attributes) ?? "text").lowercased()
            switch type {
            case "hidden", "submit", "button", "reset", "image":
                return " "
            case "checkbox", "radio":
                return attributes.range(of: #"(?i)\bchecked\b"#, options: .regularExpression) != nil ? " ☑ " : " ☐ "
            case "file":
                return blank
            default:
                let value = attribute("value", in: attributes)?.trimmingCharacters(in: .whitespaces) ?? ""
                return value.isEmpty ? blank : " " + value + " "
            }
        }
        return text
    }

    /// The value of `name="..."` (or single quotes) in a tag's attributes.
    private static func attribute(_ name: String, in attributes: String) -> String? {
        firstMatch(#"(?is)\b"# + name + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#, in: attributes, allGroups: true)
    }

    /// The first capture group of the first match (or the first group that
    /// matched, with `allGroups`).
    private static func firstMatch(_ pattern: String, in text: String, allGroups: Bool = false) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        let groups = allGroups ? Array(1..<match.numberOfRanges) : [1]
        for group in groups where match.range(at: group).location != NSNotFound {
            if let range = Range(match.range(at: group), in: text) { return String(text[range]) }
        }
        return nil
    }

    /// `text` with every match of `pattern` replaced by `transform` of its
    /// capture groups (group 0 is the whole match).
    private static func mapping(_ pattern: String, in text: String, _ transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return text }
        var result = text
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: result) else { continue }
            let groups = (0..<match.numberOfRanges).map { index -> String in
                guard match.range(at: index).location != NSNotFound,
                      let range = Range(match.range(at: index), in: result) else { return "" }
                return String(result[range])
            }
            result.replaceSubrange(whole, with: transform(groups))
        }
        return result
    }

    private static func replacing(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: NSRegularExpression.escapedTemplate(for: template)
        )
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "mdash": "—", "ndash": "–", "hellip": "…", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»", "bull": "•",
        "middot": "·", "copy": "©", "reg": "®", "trade": "™", "euro": "€",
        "pound": "£", "yen": "¥", "deg": "°", "times": "×", "shy": ""
    ]

    /// `&amp;`, `&#8217;` and `&#x2019;` back into characters.
    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&"),
              let regex = try? NSRegularExpression(
                pattern: #"&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z][a-zA-Z0-9]{1,31});"#
              ) else { return text }
        let result = NSMutableString(string: text)
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: result.length))
        // Back to front, so earlier ranges stay valid as lengths change.
        for match in matches.reversed() {
            let body = result.substring(with: match.range(at: 1))
            var replacement: String?
            if body.hasPrefix("#x") || body.hasPrefix("#X") {
                if let code = UInt32(body.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(code) {
                    replacement = String(Character(scalar))
                }
            } else if body.hasPrefix("#") {
                if let code = UInt32(body.dropFirst()), let scalar = Unicode.Scalar(code) {
                    replacement = String(Character(scalar))
                }
            } else {
                replacement = namedEntities[body] ?? namedEntities[body.lowercased()]
            }
            if let replacement {
                result.replaceCharacters(in: match.range, with: replacement)
            }
        }
        return result as String
    }
}
