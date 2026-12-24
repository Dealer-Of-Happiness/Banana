//
//  TraditionalChineseTests.swift
//  AIGoodbyeTests
//
//  Traditional Chinese for Taiwan (zh-Hant), added in 4.0.1.
//
//  Until then the app's only Traditional Chinese was zh-HK, which is
//  written Cantonese, and an iPhone set to 繁體中文（台灣）fell back to it:
//  a reader in Taipei took 喺, 唔 and 嘅 for mistakes, and the app's own
//  answers to a question in Taiwan's Mandarin came back in Cantonese.
//  These tests hold the pieces that keep the two apart: which device
//  language gets which interface, which language an answer is written in,
//  the patterns that recognise a request in Taiwan's Mandarin, Taiwan's
//  own names for places, and that Cantonese stays what it was.
//

import Foundation
import Testing
@testable import AIGoodbye

struct TraditionalChineseTests {

    /// The localizations of the app, as `knownRegions` lists them.
    static let localizations = ["en", "de", "el", "es", "fr", "it", "ja", "ko", "pt-BR", "ru", "uk", "zh-HK", "zh-Hans", "zh-Hant"]

    private func system(_ preferences: String...) -> String? {
        Bundle.preferredLocalizations(from: Self.localizations, forPreferences: preferences).first
    }

    private func app(_ preferences: String...) -> String? {
        L10n.localization(forPreferences: preferences, available: Self.localizations)
    }

    // MARK: - Which device language gets which interface

    /// The system's own matching, asked directly: nothing of the app's is
    /// in between.
    @Test func theSystemGivesTaiwanTheNewLocalizationAndHongKongItsOwn() {
        for preference in ["zh-Hant-TW", "zh-TW", "zh-Hant", "zh-Hant-US", "zh-Hant-SG"] {
            #expect(system(preference) == "zh-Hant", "\(preference)")
        }
        for preference in ["zh-Hant-HK", "zh-HK", "yue", "yue-Hant", "yue-Hant-HK", "yue-HK"] {
            #expect(system(preference) == "zh-HK", "\(preference)")
        }
        for preference in ["zh-Hans-CN", "zh-CN", "zh-SG", "zh-Hans-SG", "zh-Hans", "zh", "yue-Hans-CN"] {
            #expect(system(preference) == "zh-Hans", "\(preference)")
        }
    }

    /// Macau is the one place where the app decides: the system sends
    /// zh-Hant-MO to zh-HK (Hong Kong is Macau's parent locale in the
    /// Unicode data), and this app's zh-HK is written Cantonese.
    @Test func macauGetsStandardWrittenChineseFromTheApp() {
        #expect(app("zh-Hant-MO") == "zh-Hant")
        #expect(app("zh-MO") == "zh-Hant")
        #expect(app("zh-Hant-MO", "en-MO") == "zh-Hant")
        // Somebody who chose Cantonese gets Cantonese, in Macau too.
        #expect(app("yue-Hant-MO") == system("yue-Hant-MO"))
        #expect(app("yue-Hant-MO") != "zh-Hant")
        // A language before it in the list wins as it always did.
        #expect(app("fr-CA", "zh-Hant-MO") == "fr")
        // Also when the match comes from a later entry of the list: the
        // app has no European Portuguese, so the system goes on to Macau's
        // Chinese (or settles for Brazilian Portuguese, which then stands).
        let afterPortuguese = system("pt-PT", "zh-Hant-MO")
        #expect(app("pt-PT", "zh-Hant-MO") == (afterPortuguese == "zh-HK" ? "zh-Hant" : afterPortuguese))
    }

    @Test func everywhereElseTheAppFollowsTheSystem() {
        let preferences = ["zh-Hant-TW", "zh-TW", "zh-Hant", "zh-Hant-US", "zh-Hant-HK", "zh-HK", "yue", "yue-Hant-HK",
                           "zh-Hans-CN", "zh-CN", "zh-SG", "zh-Hans", "zh", "de-AT", "en-GB", "pt-BR", "ja-JP", "uk"]
        for preference in preferences {
            #expect(app(preference) == system(preference), "\(preference)")
        }
        #expect(app("zh-Hant-TW") == "zh-Hant")
        #expect(app("zh-Hant-HK") == "zh-HK")
        #expect(app("zh-Hans-CN") == "zh-Hans")
        // Without the new localization nothing is corrected (an old build).
        let before = Self.localizations.filter { $0 != "zh-Hant" }
        #expect(L10n.localization(forPreferences: ["zh-Hant-MO"], available: before) == "zh-HK")
    }

    /// The built app carries the localization: a catalog entry without
    /// `knownRegions` would compile to nothing.
    @Test func theBuiltAppHasTheLocalization() throws {
        #expect(Bundle.main.localizations.contains("zh-Hant"))
        let path = try #require(Bundle.main.path(forResource: "zh-Hant", ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        #expect(String(localized: "Settings", bundle: bundle) == "設定")
        #expect(String(localized: "Cancel", bundle: bundle) == "取消")
        #expect(String(localized: "Privacy Center", bundle: bundle) == "隱私權中心")
        #expect(String(localized: "New Project", bundle: bundle) == "新專案")
    }

    /// Every string an iPhone in Taipei shows, read once more in the built
    /// app: no Cantonese word and no Simplified character got through.
    /// (`tools/l10n_check.py` reads the catalogs with the full rule list.)
    @Test func theCompiledStringsAreNeitherCantoneseNorSimplified() throws {
        let url = try #require(Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil,
                                               localization: "zh-Hant"))
        let table = try #require(NSDictionary(contentsOf: url) as? [String: Any])
        #expect(table.count > 1000)
        let cantonese = try NSRegularExpression(pattern: "[喺嘅咗唔嚟冇啲嗰佢乜咁哋畀嘢咩㗎]|而家|點解|邊個")
        let simplified = try NSRegularExpression(pattern: "[这们说设请时间为没关开会话记录机电网页图过还进选择删应无长门问题语译个载对转换创显听读终输]")
        for (key, value) in table {
            guard let text = value as? String else { continue }
            let range = NSRange(text.startIndex..., in: text)
            #expect(cantonese.firstMatch(in: text, range: range) == nil, "Cantonese in \"\(key)\": \(text)")
            #expect(simplified.firstMatch(in: text, range: range) == nil, "Simplified in \"\(key)\": \(text)")
        }
    }

    // MARK: - The language list

    @Test func thePickerTellsTheTwoTraditionalChineseApart() {
        #expect(AppLanguage(rawValue: "zh-Hant") == .traditionalChinese)
        #expect(AppLanguage.traditionalChinese.displayName == "繁體中文（台灣）")
        #expect(AppLanguage.cantonese.displayName == "廣東話（香港）")
        #expect(AppLanguage.pickerOrder.count == AppLanguage.allCases.count)
        #expect(Set(AppLanguage.pickerOrder) == Set(AppLanguage.allCases))
        #expect(AppLanguage.allCases.filter { $0 != .automatic }.count == 14)
    }

    @Test func theModelIsToldTaiwansMandarinAndNotOnlyTheScript() {
        let instruction = AppLanguage.traditionalChinese.modelInstruction
        #expect(instruction.contains("Taiwan"))
        #expect(instruction.contains("Traditional"))
        #expect(instruction.contains("never Cantonese"))
        #expect(AppLanguage.traditionalChinese.englishName.contains("Taiwan"))
        #expect(TurnContext.Phrases.for(.traditionalChinese).answerIn == "請用繁體中文（台灣用語）回答。")
    }

    @Test @MainActor func speechIsTaiwansMandarin() {
        #expect(VoiceService.speechCode(for: .traditionalChinese).hasPrefix("zh"))
        #expect(!VoiceService.speechCode(for: .traditionalChinese).contains("Hant"))
        #expect(VoiceService.voiceLocale(for: .traditionalChinese).identifier == "zh-TW")
        #expect(VoiceService.spokenLanguage(for: .traditionalChinese) == .traditionalChinese)
        let codes = TextRecognizer.languages(for: .traditionalChinese).map(\.minimalIdentifier)
        #expect(codes.first?.hasPrefix("zh") == true)
        #expect(codes.contains { $0.hasPrefix("en") })
    }

    /// A recording's language code, a device preference, a speech locale:
    /// all go through this, and it splits Chinese three ways as the
    /// interface does.
    @Test func languageCodesNameTheRightChinese() {
        let expected: [(String, AppLanguage)] = [
            ("zh-Hant", .traditionalChinese), ("zh-TW", .traditionalChinese), ("zh_TW", .traditionalChinese),
            ("zh-Hant-TW", .traditionalChinese), ("zh-Hant-MO", .traditionalChinese), ("zh-MO", .traditionalChinese),
            ("zh-Hant-US", .traditionalChinese),
            ("zh-HK", .cantonese), ("zh-Hant-HK", .cantonese), ("yue", .cantonese), ("yue-Hant-HK", .cantonese),
            ("zh-Hans", .mandarin), ("zh-CN", .mandarin), ("zh-Hans-CN", .mandarin), ("zh-SG", .mandarin), ("zh", .mandarin),
        ]
        for (code, language) in expected {
            #expect(RecordingSummarizer.language(forCode: code) == language, "\(code)")
        }
    }

    @Test func theOtherPlacesThatNameALanguageKnowIt() {
        #expect(OnlineLookup.edition(for: .traditionalChinese).variant == "zh-tw")
        #expect(OnlineLookup.edition(for: .traditionalChinese).host == "zh.wikipedia.org")
        #expect(TranslationLanguage(rawValue: "zh-Hant")?.appLanguage == .traditionalChinese)
        for language in AppLanguage.allCases where language != .automatic {
            #expect(TranslationLanguage(rawValue: language.rawValue) != nil, "\(language) cannot be translated into from Shortcuts")
        }
        #expect(ScriptGuard.cjkLanguages.contains(.traditionalChinese))
        #expect(PromptTemplates.speakers(in: .traditionalChinese).user == "使用者")
    }

    @Test func datesAndNumbersAreWrittenAsInTaiwan() {
        let locale = L10n.makeLocale(languageCode: "zh-Hant", region: Locale.Region("TW"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9))!
        var style = Date.FormatStyle(date: .complete, time: .omitted, locale: locale)
        style.timeZone = calendar.timeZone
        let written = date.formatted(style)
        #expect(written.contains("2026年12月25日"), "\(written)")
        #expect(written.contains("星期五"), "\(written)")
        #expect(1234567.89.formatted(.number.locale(locale)) == "1,234,567.89")
        // The same in the app's own answers.
        #expect(Tools.NumberStyle(.traditionalChinese).decimalComma == false)
    }

    // MARK: - The language of an answer

    @Test func traditionalCharactersAreCantoneseOnlyWithCantoneseWords() {
        let taipei = "這份文件說了什麼"
        let hongKong = "呢份文件講咗啲咩"
        #expect(AppLanguage.writtenInTraditionalCharacters(taipei, deviceLanguage: .english) == .traditionalChinese)
        #expect(AppLanguage.writtenInTraditionalCharacters(taipei, deviceLanguage: .traditionalChinese) == .traditionalChinese)
        #expect(AppLanguage.writtenInTraditionalCharacters(hongKong, deviceLanguage: .english) == .cantonese)
        #expect(AppLanguage.writtenInTraditionalCharacters(hongKong, deviceLanguage: .traditionalChinese) == .cantonese)
        // A device set to Hong Kong keeps its Cantonese answers, also for
        // a question written in standard Chinese.
        #expect(AppLanguage.writtenInTraditionalCharacters(taipei, deviceLanguage: .cantonese) == .cantonese)
        // 係 inside a Mandarin word is no Cantonese.
        #expect(AppLanguage.writtenInTraditionalCharacters("我們的關係很好，這個係數是多少", deviceLanguage: .english) == .traditionalChinese)
        #expect(AppLanguage.writtenInTraditionalCharacters("佢係我朋友", deviceLanguage: .english) == .cantonese)
    }

    /// The chosen language always wins: somebody who picked Cantonese is
    /// answered in Cantonese whatever they type, as before.
    @Test func aChosenLanguageIsNotSecondGuessed() {
        #expect(TurnContext.replyLanguage(for: "請問這份文件說了什麼？", appLanguage: .cantonese) == .cantonese)
        #expect(TurnContext.replyLanguage(for: "呢份文件講咗啲咩呀？", appLanguage: .traditionalChinese) == .traditionalChinese)
        #expect(TurnContext.replyLanguage(for: "請問這份文件說了什麼？", appLanguage: .mandarin) == .mandarin)
    }

    // MARK: - Requests in Taiwan's Mandarin go where their twins go

    private func route(_ message: String, _ language: AppLanguage, in scene: AnswerRoutingTests.Scene = .plain) async -> AnswerRoutingTests.Route {
        await AnswerRoutingTests.route(.init(message, language, .model, in: scene))
    }

    @Test func aSumIsWorkedOutByTheAppAsInEnglishAndSimplified() async {
        let english = await route("What is 17 times 23?", .english)
        let simplified = await route("17 乘以 23 是多少", .mandarin)
        let taiwan = await route("17 乘以 23 是多少", .traditionalChinese)
        #expect(english == .app(.tool))
        #expect(simplified == english)
        #expect(taiwan == english)
        #expect(Tools.result(for: "17 乘以 23 是多少", language: .traditionalChinese)?.sentence == "17 × 23 = 391。")
        #expect(Tools.result(for: "17乘以23等於多少？", language: .traditionalChinese)?.sentence == "17 × 23 = 391。")
    }

    @Test func aQuestionAboutTheAppIsAnsweredByTheAppAsInEnglishAndSimplified() async {
        let english = await route("Tell me about this app", .english)
        let simplified = await route("跟我说说这个应用", .mandarin)
        let taiwan = await route("跟我說說這個 App", .traditionalChinese)
        #expect(english == .app(.appFacts))
        #expect(simplified == english)
        #expect(taiwan == english)
        #expect(AppFacts.selfTopic(of: "跟我說說這個 App") == .about)
        #expect(AppFacts.selfTopic(of: "跟我说说这个应用") == .about)
        #expect(AppFacts.selfTopic(of: "這個 App 有什麼功能？") == .abilities)
        #expect(AppFacts.selfTopic(of: "你是用什麼程式語言寫的？") == .programmingLanguage)
        #expect(AppFacts.selfTopic(of: "你會寫程式嗎") == .coding)
        // Another app's name is not this app.
        #expect(AppFacts.selfTopic(of: "跟我說說台北的天氣") == nil)
    }

    @Test func aQuestionAboutADocumentTakesTheSameWayInAllThree() async {
        for scene in [AnswerRoutingTests.Scene.document, .plain] {
            let english = await route("What does this document say?", .english, in: scene)
            let simplified = await route("这份文档说了什么", .mandarin, in: scene)
            let taiwan = await route("這份文件說了什麼", .traditionalChinese, in: scene)
            #expect(simplified == english, "\(scene)")
            #expect(taiwan == english, "\(scene)")
        }
        // The plain text of the document is the app's to give, in all three.
        let english = await route("Show me the full text", .english, in: .document)
        let simplified = await route("显示全文", .mandarin, in: .document)
        let taiwan = await route("顯示全文", .traditionalChinese, in: .document)
        #expect(english == .app(.documentText))
        #expect(simplified == english)
        #expect(taiwan == english)
    }

    @Test func rememberIsUnderstoodAsInEnglishAndSimplified() {
        #expect(MemoryExtractor.command(in: "Remember that I am vegetarian") == .save(text: "I am vegetarian", forProject: false))
        #expect(MemoryExtractor.command(in: "记住我吃素") == .save(text: "我吃素", forProject: false))
        #expect(MemoryExtractor.command(in: "記住我吃素") == .save(text: "我吃素", forProject: false))
        #expect(MemoryExtractor.command(in: "記住：我吃素") == .save(text: "我吃素", forProject: false))
        // "Project" is 專案 in Taiwan, and the sentence a screen quotes says so.
        #expect(MemoryExtractor.rememberRequest("我吃素", forProject: true, language: .traditionalChinese) == "在這個專案中記住：我吃素")
        #expect(MemoryExtractor.command(in: "在這個專案中記住：我吃素") == .save(text: "我吃素", forProject: true))
        #expect(MemoryExtractor.command(in: "記住在這個專案裡，廚房是 3 公尺乘 4 公尺") == .save(text: "廚房是 3 公尺乘 4 公尺", forProject: true))
    }

    // MARK: - The app's own answers read as written in Taipei

    @Test func placesCarryTaiwansNames() {
        #expect(Places.answer(for: "慕尼黑在哪裡？", language: .traditionalChinese) == "慕尼黑位於德國巴伐利亞邦（歐洲）。")
        #expect(Places.answer(for: "肯亞在哪一洲？", language: .traditionalChinese) == "肯亞位於非洲。")
        #expect(Places.answer(for: "雪梨在哪個洲？", language: .traditionalChinese)?.hasPrefix("雪梨位於大洋洲") == true)
        #expect(Places.answer(for: "舊金山在哪個洲？", language: .traditionalChinese)?.hasPrefix("舊金山位於北美洲") == true)
        // Hong Kong keeps its own.
        #expect(Places.answer(for: "慕尼黑喺邊度？", language: .cantonese) == "慕尼黑喺德國巴伐利亞州（歐洲）。")
    }

    /// The table of Taiwan's names is keyed by the first field of a row:
    /// a key that matches no row would silently name nothing.
    @Test func everyTaiwanNameBelongsToAPlaceOfTheTables() {
        let firstFields = Set((Places.spots + Places.townSpots).map { $0.names.components(separatedBy: "|")[0] }
            + Places.regionInfos.map { $0.names.components(separatedBy: "|")[0] })
        for key in Places.taiwanNames.keys {
            #expect(firstFields.contains(key), "\(key)")
        }
        // 加州 and 德州 are states of the USA; a German or Austrian Land is a 邦.
        for info in Places.regionInfos {
            guard let name = Places.taiwanNames[info.names.components(separatedBy: "|")[0]] else { continue }
            #expect(name.hasSuffix("邦") && !name.contains("州"), "\(name)")
        }
    }

    @Test func theSentencesTheAppWritesItselfAreThere() {
        let own = AppFacts.SelfPhrases.for(.traditionalChinese)
        #expect(own.about.contains("AI 助理"))
        #expect(own.coding.contains("程式碼"))
        #expect(MemoryAnswers.Phrases.for(.traditionalChinese).savedToProject.contains("專案"))
        #expect(TurnContext.exportNotes[.traditionalChinese]?.contains("匯出為 PDF") == true)
    }

    // MARK: - Cantonese stays what it was

    @Test @MainActor func cantoneseIsUntouched() {
        #expect(AppLanguage.cantonese.rawValue == "zh-HK")
        #expect(AppLanguage.cantonese.modelInstruction.contains("Cantonese (廣東話)"))
        #expect(AppLanguage.cantonese.englishName == "Cantonese (Traditional characters)")
        #expect(VoiceService.speechCode(for: .cantonese).hasPrefix("zh-HK") || VoiceService.speechCode(for: .cantonese).hasPrefix("zh"))
        #expect(VoiceService.voiceLocale(for: .cantonese).identifier == "zh-HK")
        #expect(OnlineLookup.edition(for: .cantonese).variant == "zh-hk")
        #expect(TurnContext.Phrases.for(.cantonese).answerIn == "請用廣東話回答。")
        #expect(AppFacts.SelfPhrases.for(.cantonese).about.contains("喺你部機"))
        #expect(Tools.result(for: "17乘以23係幾多", language: .cantonese)?.sentence == "17 × 23 = 391。")
        #expect(PromptTemplates.speakers(in: .cantonese).user == "用戶")
    }
}
