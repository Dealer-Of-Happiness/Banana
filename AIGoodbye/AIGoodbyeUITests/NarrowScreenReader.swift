//
//  NarrowScreenReader.swift
//  AIGoodbyeUITests
//
//  Reads a screen the way its user does, for AIGoodbyeNarrowLargeTextTests:
//  the pixels, not the accessibility labels. A label is whole even when
//  the screen shows "Diesen Chat be...", so a test that asks the
//  accessibility tree whether a button says "Diesen Chat behalten" passes
//  on the very screen a tester photographed as broken. Here the picture of
//  the screen is read back with the system's text recognition, and what
//  it finds is compared with the labels.
//

import XCTest
import Vision

/// A line of text as it is drawn, with where it is on the screen (points).
struct SeenLine {
    let text: String
    let frame: CGRect
}

/// What is on the screen: the picture, the lines read from it and every
/// accessibility label.
struct SeenScreen {
    let screenshot: XCUIScreenshot
    let lines: [SeenLine]
    let labels: [String]

    /// Letters and digits only, lower case: what two readings of the
    /// same text have in common.
    static func plain(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// The text before a line's closing ellipsis, when it ends in one
    /// that stands right against a word ("be...", not "Nachricht ...").
    static func cutStem(of line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for ending in ["…", "...", ".."] where trimmed.hasSuffix(ending) {
            let stem = String(trimmed.dropLast(ending.count))
            guard let last = stem.last, last.isLetter || last.isNumber else { return nil }
            return stem
        }
        return nil
    }

    /// Lines that end in "..." where the app's own text does not: a
    /// label cut off by its frame. `allowing` names text that may be cut
    /// (a chat's title in a list is its user's, and one line by design).
    func cutOffLines(allowing: [String] = []) -> [String] {
        let plainLabels = labels.map(Self.plain)
        let allowed = allowing.map(Self.plain)
        return lines.compactMap { line -> String? in
            guard let stem = Self.cutStem(of: line.text) else { return nil }
            let plainStem = Self.plain(stem)
            guard plainStem.count >= 3 else { return nil }
            if allowed.contains(where: { !$0.isEmpty && (plainStem.contains($0) || $0.contains(plainStem)) }) { return nil }
            // The app's own text ends there, ellipsis and all
            // ("Lesen...", "In Projekt bewegen..."): nothing is cut.
            let literal = labels.contains { label in
                let plainLabel = Self.plain(label)
                guard plainLabel.hasSuffix(plainStem) || plainLabel == plainStem else { return false }
                return label.hasSuffix("...") || label.hasSuffix("…")
            }
            if literal { return nil }
            // A label goes on where the screen stops: cut.
            let goesOn = plainLabels.contains { $0.contains(plainStem) && !$0.hasSuffix(plainStem) }
            return goesOn
                ? "\"\(line.text)\" is cut: its label goes on"
                : "\"\(line.text)\" ends in an ellipsis no label has"
        }
    }

    /// A word broken over three lines or more: a line that is one piece
    /// of a word ("terhal-") right under a line that ended in a hyphen.
    func wordsInThreePieces() -> [String] {
        let sorted = lines.sorted { $0.frame.minY < $1.frame.minY }
        var found: [String] = []
        for (index, line) in sorted.enumerated() {
            let text = line.text.trimmingCharacters(in: .whitespaces)
            guard text.hasSuffix("-"), !text.contains(" "), text.count > 2 else { continue }
            // The line above it, in the same column of text.
            let above = sorted[..<index].last {
                abs($0.frame.minX - line.frame.minX) < 12
                    && line.frame.minY - $0.frame.maxY < line.frame.height
                    && line.frame.minY >= $0.frame.minY
            }
            if let above, above.text.trimmingCharacters(in: .whitespaces).hasSuffix("-") {
                found.append("\"\(above.text)\" / \"\(line.text)\"")
            }
        }
        return found
    }

    /// Whether the drawn screen shows this text (in one line or over
    /// several).
    func shows(_ text: String) -> Bool {
        let all = Self.plain(lines.sorted { $0.frame.minY < $1.frame.minY }.map(\.text).joined())
        return all.contains(Self.plain(text))
    }

    /// How much the colour varies inside a part of the screen (0 to 255):
    /// near 0 for a plain surface, large where text or a picture shows.
    func colourRange(in rect: CGRect) -> Int {
        guard let image = screenshot.image.cgImage else { return 0 }
        let scale = CGFloat(image.width) / screenshot.image.size.width
        let pixels = CGRect(
            x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale
        ).integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard pixels.width >= 2, pixels.height >= 2, let crop = image.cropping(to: pixels) else { return 0 }
        let width = crop.width, height = crop.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        var low = [255, 255, 255], high = [0, 0, 0]
        for index in stride(from: 0, to: data.count, by: 4) {
            for channel in 0..<3 {
                let value = Int(data[index + channel])
                low[channel] = min(low[channel], value)
                high[channel] = max(high[channel], value)
            }
        }
        return (0..<3).map { high[$0] - low[$0] }.max() ?? 0
    }
}

extension XCUIApplication {
    /// Photographs the screen and reads it.
    @MainActor
    func seenScreen(languages: [String] = ["de-DE", "en-US"]) -> SeenScreen {
        let shot = XCUIScreen.main.screenshot()
        var lines: [SeenLine] = []
        if let image = shot.image.cgImage {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = languages
            // As drawn: a corrected reading would complete the very
            // words this looks for.
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            let size = shot.image.size
            for observation in request.results ?? [] {
                guard let best = observation.topCandidates(1).first else { continue }
                let box = observation.boundingBox
                lines.append(SeenLine(
                    text: best.string,
                    frame: CGRect(
                        x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                        width: box.width * size.width, height: box.height * size.height)))
            }
        }
        // One snapshot of the whole tree: asking each element for its
        // label takes a round trip apiece.
        var labels: [String] = []
        if let root = try? snapshot() {
            var queue: [XCUIElementSnapshot] = [root]
            while let next = queue.popLast() {
                if !next.label.isEmpty { labels.append(next.label) }
                if let value = next.value as? String, !value.isEmpty { labels.append(value) }
                if let placeholder = next.placeholderValue, !placeholder.isEmpty { labels.append(placeholder) }
                queue.append(contentsOf: next.children)
            }
        }
        return SeenScreen(screenshot: shot, lines: lines, labels: labels)
    }
}
