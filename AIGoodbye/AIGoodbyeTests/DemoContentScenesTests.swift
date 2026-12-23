//
//  DemoContentScenesTests.swift
//  AIGoodbyeTests
//
//  The sample texts of the store screenshots (DemoContentScenes.swift,
//  debug builds only): a screenshot in any of the app's languages must
//  not fall back to English, and the passage viewer can only mark the
//  sentence the answer quotes if it stands in the lease word for word.
//

import Foundation
import Testing
@testable import AIGoodbye

#if DEBUG
struct DemoContentScenesTests {
    private let languages = ["en", "de", "fr", "es", "it", "pt-BR", "ru", "uk", "el", "ja", "ko", "zh-Hans", "zh-Hant"]

    @Test func everyLanguageHasItsOwnScenes() {
        let english = DemoScenes.all["en"]
        #expect(english != nil)
        for language in languages {
            let scenes = DemoScenes.all[language]
            #expect(scenes != nil, "no scenes for \(language)")
            #expect(DemoStrings.all[language] != nil, "no sample chats for \(language)")
            guard let scenes, let english, language != "en" else { continue }
            #expect(scenes.dinnerAnswer != english.dinnerAnswer, "\(language) shows the English answer")
            #expect(scenes.project != english.project, "\(language) shows the English project name")
            #expect(scenes.translateMine != english.translateMine, "\(language) shows the English sentence")
        }
        #expect(DemoScenes.all.count == languages.count)
    }

    @Test func theAnswerQuotesTheLeaseWordForWord() {
        for (language, scenes) in DemoScenes.all {
            #expect(scenes.leaseText.contains(scenes.leaseQuote), "\(language)")
            #expect(scenes.moveAnswer.contains(scenes.leaseQuote), "\(language)")
            #expect(scenes.memory.count == 2 && scenes.notes.count == 2, "\(language)")
        }
    }

    @Test func noDashesInTheNewSampleTexts() {
        let dashes = CharacterSet(charactersIn: "\u{2012}\u{2013}\u{2014}\u{2015}")
        for (language, scenes) in DemoScenes.all {
            let texts = scenes.memory + scenes.notes + [
                scenes.dinnerQuestion, scenes.dinnerAnswer, scenes.project, scenes.instructions,
                scenes.leaseText, scenes.rulesText, scenes.moveQuestion, scenes.moveAnswer,
                scenes.checklistQuestion, scenes.checklistAnswer, scenes.translateMine, scenes.translateTheirs,
            ]
            for text in texts {
                #expect(text.rangeOfCharacter(from: dashes) == nil, "\(language): \(text.prefix(40))")
            }
        }
    }
}
#endif
