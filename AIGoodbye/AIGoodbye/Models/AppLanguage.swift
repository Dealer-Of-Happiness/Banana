//
//  AppLanguage.swift
//  AIGoodbye
//
//  App-wide language selection. Changing the language switches the UI and
//  also tells the AI which language to respond in.
//

import Foundation

/// Deliberately `nonisolated`: a language choice is read from background work
/// too - prompt building, transcription setup, OCR language lists - and none
/// of it touches UI state.
nonisolated enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case automatic = "auto"
    case english = "en"
    case mandarin = "zh-Hans"
    case cantonese = "zh-HK"
    /// Traditional Chinese in standard written Mandarin with Taiwan's
    /// vocabulary. Until 4.0.1 the only Traditional Chinese was `cantonese`
    /// (zh-HK, written Cantonese), and an iPhone set to 繁體中文（台灣）fell
    /// back to it: 喺, 唔 and 嘅 read as mistakes in Taipei. The raw value is
    /// the localization's name, so `L10n` finds `zh-Hant.lproj` by it.
    case traditionalChinese = "zh-Hant"
    case russian = "ru"
    case ukrainian = "uk"
    case korean = "ko"
    case japanese = "ja"
    case french = "fr"
    case german = "de"
    case greek = "el"
    case italian = "it"
    case spanish = "es"
    case portuguese = "pt-BR"

    var id: String { rawValue }

    /// How the language names itself (shown in the picker; intentionally
    /// not localized so every user can find their own language).
    var displayName: String {
        switch self {
        case .automatic: return L10n.text("Automatic (match device)")
        case .english: return "English"
        case .mandarin: return "简体中文 · Mandarin"
        // The two Traditional Chinese entries name their place, so nobody
        // has to know that "Cantonese" is the Hong Kong one.
        case .cantonese: return "廣東話（香港）"
        case .traditionalChinese: return "繁體中文（台灣）"
        case .russian: return "Русский"
        case .ukrainian: return "Українська"
        case .korean: return "한국어"
        case .japanese: return "日本語"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .greek: return "Ελληνικά"
        case .italian: return "Italiano"
        case .spanish: return "Español"
        case .portuguese: return "Português"
        }
    }

    /// Locale used for the SwiftUI environment when this language is active.
    var locale: Locale? {
        if self == .automatic {
            // The device's language, not the app's cached preference, so
            // Automatic takes effect immediately after an override.
            return L10n.deviceLanguageCode.map { Locale(identifier: $0) }
        }
        return Locale(identifier: rawValue)
    }

    /// The instruction fragment that tells the model which language to answer in.
    /// English name of the language, for prompts sent to the model.
    var englishName: String {
        switch self {
        case .automatic: return "the user's language"
        case .english: return "English"
        case .mandarin: return "Mandarin Chinese (Simplified characters)"
        case .cantonese: return "Cantonese (Traditional characters)"
        case .traditionalChinese: return "Traditional Chinese as used in Taiwan"
        case .russian: return "Russian"
        case .ukrainian: return "Ukrainian"
        case .korean: return "Korean"
        case .japanese: return "Japanese"
        case .french: return "French"
        case .german: return "German"
        case .greek: return "Greek"
        case .italian: return "Italian"
        case .spanish: return "Spanish"
        case .portuguese: return "Brazilian Portuguese"
        }
    }

    var modelInstruction: String {
        switch self {
        case .automatic:
            return "Always respond in the same language the user writes to you."
        case .english:
            return "Always respond in English, unless the user explicitly asks for another language."
        case .mandarin:
            return "Always respond in Mandarin Chinese using Simplified characters (简体中文), unless the user explicitly asks for another language."
        case .cantonese:
            return "Always respond in Cantonese (廣東話) using Traditional Chinese characters, with natural Cantonese vocabulary and grammar, unless the user explicitly asks for another language."
        case .traditionalChinese:
            // "Mandarin" and "Taiwan" both have to be said: asked only for
            // Traditional characters, the small models write Simplified
            // sentences in Traditional characters (软件 becomes 軟件, not 軟體)
            // or drift into Cantonese particles.
            return "Always respond in Traditional Chinese as used in Taiwan (繁體中文，台灣用語): standard written Mandarin in Traditional characters with Taiwan's vocabulary, never Simplified characters and never Cantonese, unless the user explicitly asks for another language."
        case .russian:
            return "Always respond in Russian (русский язык), unless the user explicitly asks for another language."
        case .ukrainian:
            return "Always respond in Ukrainian (українська мова), unless the user explicitly asks for another language."
        case .korean:
            return "Always respond in Korean (한국어), unless the user explicitly asks for another language."
        case .japanese:
            return "Always respond in Japanese (日本語), unless the user explicitly asks for another language."
        case .french:
            return "Always respond in French (français), unless the user explicitly asks for another language."
        case .german:
            return "Always respond in German (Deutsch), unless the user explicitly asks for another language."
        case .greek:
            return "Always respond in Greek (ελληνικά), unless the user explicitly asks for another language."
        case .italian:
            return "Always respond in Italian (italiano), unless the user explicitly asks for another language."
        case .spanish:
            return "Always respond in Spanish (español), unless the user explicitly asks for another language."
        case .portuguese:
            return "Always respond in Brazilian Portuguese (português), unless the user explicitly asks for another language."
        }
    }

    /// Words only written Cantonese has. One of them in a message in
    /// Traditional characters says the writer wants a Cantonese answer;
    /// the characters alone do not, because Taiwan writes Mandarin with
    /// them. 係 counts only as the Cantonese "is": 關係 and 係數 are Mandarin.
    private static let cantoneseWords = try? NSRegularExpression(
        pattern: "[喺嘅咗唔嚟冇啲嗰佢乜咁哋畀嘢咩㗎噉啱搵睇諗]|而家|點解|邊個|邊度|(?<![關干聯維體派譜])係(?![數])")

    /// The language of a message that NaturalLanguage recognised as
    /// Traditional Chinese, for an answer in the same language.
    ///
    /// Until 4.0.1 every such message was taken for Cantonese, the only
    /// Traditional Chinese the app had, and a user in Taipei who asked
    /// 這份文件說了什麼 was answered 文件入面冇咁寫. Now: Cantonese words in
    /// the message mean Cantonese. Without any, a device set to Hong Kong
    /// keeps its Cantonese answers (people there write formal questions in
    /// standard Chinese too), and everybody else gets Taiwan's Mandarin.
    static func writtenInTraditionalCharacters(_ text: String, deviceLanguage: AppLanguage) -> AppLanguage {
        let range = NSRange(text.startIndex..., in: text)
        if cantoneseWords?.firstMatch(in: text, range: range) != nil { return .cantonese }
        return deviceLanguage == .cantonese ? .cantonese : .traditionalChinese
    }

    /// Languages offered in the picker, in display order.
    static var pickerOrder: [AppLanguage] {
        [.automatic, .english, .mandarin, .traditionalChinese, .cantonese, .russian, .ukrainian,
         .korean, .japanese, .french, .german, .greek, .italian, .spanish, .portuguese]
    }
}
