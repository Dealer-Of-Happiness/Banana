//
//  ScriptGuard.swift
//  AIGoodbye
//
//  Keeps Chinese, Japanese and Korean characters out of answers meant to be
//  in another language.
//
//  The Qwen models learned a great deal of Chinese, and the smallest one
//  slips into it in the middle of a German or English sentence: a tester
//  asked about the weather in German and got "晴朗" in the middle of the
//  answer. The note asking for German does not stop it: in 96 German
//  answers with it, 6 had Chinese in them ("Das Wetter ist heute晴朗。").
//  What does is taking those characters off the table. While an answer is
//  being written in a language that does not use them, every token that
//  would begin one gets no chance at all, so the model picks its next most
//  likely word - the German one. With that, none of the 96 had any, and
//  the answers were as long as before.
//
//  Never for a reply in Chinese, Japanese or Korean, never when the
//  question or the material it comes with contains such characters or
//  asks about those languages, and never for a picture (a sign in Chinese
//  must still be readable).
//

import Foundation
import MLX
import MLXLMCommon

nonisolated enum ScriptGuard {

    /// Languages written with the characters this keeps out.
    static let cjkLanguages: Set<AppLanguage> = [.mandarin, .cantonese, .traditionalChinese, .japanese, .korean]

    /// Whether an answer in `replyLanguage` to `prompt` should be kept free
    /// of Chinese, Japanese and Korean characters.
    static func blocksCJK(replyLanguage: AppLanguage?, prompt: String, hasImage: Bool) -> Bool {
        guard let replyLanguage, !cjkLanguages.contains(replyLanguage), !hasImage else { return false }
        if prompt.unicodeScalars.contains(where: isCJK) { return false }
        let lower = prompt.lowercased()
        return !cjkLanguageWords.contains { lower.contains($0) }
    }

    /// Words for the languages (and their scripts) in the app's languages:
    /// "how do you write hello in Chinese?" needs the characters.
    static let cjkLanguageWords = [
        "chines", "japan", "korea", "mandarin", "cantones", "kantones", "kanji", "hanzi", "hiragana", "katakana",
        "hangul", "pinyin", "chinois", "japonais", "coréen", "chino", "japonés", "coreano", "cinese", "giappon",
        "chinês", "japonês", "китай", "япон", "корей", "κινέζ", "κινεζ", "ιαπων", "κορε",
    ]

    /// Han ideographs, kana, Hangul, CJK punctuation and the like.
    static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2E80...0x2FDF,   // radicals
             0x3000...0x30FF,   // CJK punctuation, hiragana, katakana
             0x3100...0x31FF,   // bopomofo, Hangul compatibility jamo, katakana extensions
             0x3200...0x9FFF,   // enclosed CJK, compatibility, extension A, unified ideographs
             0xA960...0xA97F, 0xAC00...0xD7FF,   // Hangul
             0xF900...0xFAFF,   // compatibility ideographs
             0x20000...0x3FFFF: // extensions B and later
            return true
        default:
            return false
        }
    }

    // MARK: - Cyrillic

    /// The same for Cyrillic, in answers in any language but Russian and
    /// Ukrainian. Summarising a German document, the smallest model wrote
    /// "Ein Standard-Fорма-Design" (a Russian word, half in Cyrillic) in two
    /// answers of six.
    static func blocksCyrillic(replyLanguage: AppLanguage?, prompt: String, hasImage: Bool) -> Bool {
        guard let replyLanguage, replyLanguage != .russian, replyLanguage != .ukrainian, !hasImage else { return false }
        if prompt.unicodeScalars.contains(where: isCyrillic) { return false }
        let lower = prompt.lowercased()
        return !cyrillicLanguageWords.contains { lower.contains($0) }
    }

    /// Words for the languages written in Cyrillic, and for the script.
    static let cyrillicLanguageWords = [
        "russ", "ukrain", "kyrill", "cyrill", "cyril", "bulgar", "serb", "maked", "maced", "mazedon", "belarus",
        "weißruss", "kasach", "kazakh", "mongol", "russe", "ruso", "russo", "ucrain", "ukrai", "cirill", "cirílic",
        "ρωσ", "ουκραν", "κυριλλ", "ロシア", "ウクライナ", "キリル", "러시아", "우크라이나", "키릴",
        "俄", "烏克蘭", "乌克兰", "西里尔", "西里爾",
    ]

    /// Cyrillic letters, including the supplement and extended blocks.
    static func isCyrillic(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0400...0x052F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F:
            return true
        default:
            return false
        }
    }

    // MARK: - Tokens

    /// The ids of every token whose text contains, or begins, a character
    /// from `isCJK`. Byte-level vocabularies (Qwen) store tokens as bytes
    /// spelled in GPT-2's byte alphabet; a token holding the first byte of
    /// a character in U+3000-U+DFFF can only be the start of one of these
    /// (a UTF-8 lead byte E3 to ED begins nothing else), so it goes too -
    /// otherwise the model could still spell the character a byte at a time.
    static func cjkTokenIds(in tokenizer: any Tokenizer, upTo limit: Int = 400_000) -> [Int] {
        blockedTokenIds(in: tokenizer, upTo: limit).cjk
    }

    /// The CJK ids (see `cjkTokenIds`) and the Cyrillic ones, in one pass
    /// over the vocabulary. A UTF-8 lead byte D0 to D3 begins only a
    /// character in U+0400-U+04FF, so a byte token holding one goes too.
    static func blockedTokenIds(in tokenizer: any Tokenizer, upTo limit: Int = 400_000) -> (cjk: [Int], cyrillic: [Int]) {
        let byteLevel = tokenizer.convertTokenToId("Ġthe") != nil || tokenizer.convertTokenToId("Ġ") != nil
        var cjk: [Int] = []
        var cyrillic: [Int] = []
        var missing = 0
        for id in 0..<limit {
            guard let token = tokenizer.convertIdToToken(id) else {
                missing += 1
                // Past the end of the vocabulary.
                if missing > 20_000, id > 1_000 { break }
                continue
            }
            missing = 0
            let bytes: [UInt8]? = byteLevel ? byteLevelBytes(token) : byteToken(token).map { [$0] }
            if token.unicodeScalars.contains(where: isCJK)
                || bytes?.contains(where: { (0xE3...0xED).contains($0) }) == true {
                cjk.append(id)
            }
            if token.unicodeScalars.contains(where: isCyrillic)
                || bytes?.contains(where: { (0xD0...0xD3).contains($0) }) == true {
                cyrillic.append(id)
            }
        }
        return (cjk, cyrillic)
    }

    /// GPT-2's byte alphabet, reversed: the character a byte-level token
    /// uses for each byte, back to the byte.
    private static let byteForCharacter: [Unicode.Scalar: UInt8] = {
        var printable = Array(33...126) + Array(161...172) + Array(174...255)
        var characters = printable
        var next = 0
        for byte in 0...255 where !printable.contains(byte) {
            printable.append(byte)
            characters.append(256 + next)
            next += 1
        }
        var map: [Unicode.Scalar: UInt8] = [:]
        for (byte, character) in zip(printable, characters) {
            if let scalar = Unicode.Scalar(character) { map[scalar] = UInt8(byte) }
        }
        return map
    }()

    /// A byte-level token's bytes, or nil when it is not spelled in the
    /// byte alphabet (a special token such as "<|im_end|>" still is, so it
    /// simply has no CJK lead byte).
    static func byteLevelBytes(_ token: String) -> [UInt8]? {
        var bytes: [UInt8] = []
        for scalar in token.unicodeScalars {
            guard let byte = byteForCharacter[scalar] else { return nil }
            bytes.append(byte)
        }
        return bytes
    }

    /// SentencePiece's byte tokens ("<0xE6>").
    private static func byteToken(_ token: String) -> UInt8? {
        guard token.count == 6, token.hasPrefix("<0x"), token.hasSuffix(">") else { return nil }
        return UInt8(token.dropFirst(3).dropLast(), radix: 16)
    }
}

/// The blocked token ids of one loaded model, and the masks built from them.
nonisolated final class CJKTokenMask: @unchecked Sendable {
    let ids: [Int]
    private var masks: [Int: MLXArray] = [:]
    private let lock = NSLock()

    init(ids: [Int]) {
        self.ids = ids
    }

    /// 0 for every token, minus infinity for the blocked ones, `size` long
    /// (the model's output can be wider than its vocabulary).
    func mask(size: Int) -> MLXArray {
        lock.lock()
        defer { lock.unlock() }
        if let mask = masks[size] { return mask }
        let mask = MLXArray(Self.values(ids: ids, size: size))
        masks[size] = mask
        return mask
    }

    /// The mask's numbers.
    static func values(ids: [Int], size: Int) -> [Float] {
        var values = [Float](repeating: 0, count: size)
        for id in ids where id >= 0 && id < size { values[id] = -Float.infinity }
        return values
    }
}

/// Takes the blocked tokens out of every step of one answer.
nonisolated struct CJKBlockingProcessor: LogitProcessor {
    let tokens: CJKTokenMask

    mutating func prompt(_ prompt: MLXArray) {}

    func process(logits: MLXArray) -> MLXArray {
        logits + tokens.mask(size: logits.dim(-1)).asType(logits.dtype)
    }

    mutating func didSample(token: MLXArray) {}
}
