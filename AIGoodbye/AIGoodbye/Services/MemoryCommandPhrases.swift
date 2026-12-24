//
//  MemoryCommandPhrases.swift
//  AIGoodbye
//
//  The sentence that makes the app remember something, in every app
//  language, for the screens that want to quote it ("Tip: in a chat of this
//  project, write ..."). A hint that names a sentence the app then does not
//  understand is worse than no hint, so these live beside the patterns of
//  `MemoryExtractor` and a test sends every one of them through
//  `MemoryExtractor.command(in:)`.
//

import Foundation

nonisolated extension MemoryExtractor {

    /// What to type so that the app keeps `fact`: "Remember that I live in
    /// Lindau", or with `forProject` "Remember for this project that the
    /// deadline is Friday". Pass "..." as the fact for a hint.
    ///
    /// `language` is the language of the interface; Automatic reads the
    /// device's. The commands address the assistant informally in every
    /// language ("Retiens", "Запомни"), also where the interface itself
    /// says "vous" or "вы" to the user: that is how people write to it.
    static func rememberRequest(_ fact: String, forProject: Bool, language: AppLanguage) -> String {
        let resolved = language == .automatic
            ? (L10n.deviceLanguageCode.flatMap(AppLanguage.init(rawValue:)) ?? .english)
            : language
        let shape = rememberShapes[resolved] ?? rememberShapes[.english]!
        return (forProject ? shape.project : shape.general).replacingOccurrences(of: "{fact}", with: fact)
    }

    /// Each with "{fact}" where the user's own words go.
    static let rememberShapes: [AppLanguage: (general: String, project: String)] = [
        .english: ("Remember that {fact}", "Remember for this project that {fact}"),
        .german: ("Merk dir, dass {fact}", "Merk dir für dieses Projekt, dass {fact}"),
        .french: ("Retiens que {fact}", "Retiens pour ce projet que {fact}"),
        .spanish: ("Recuerda que {fact}", "Recuerda para este proyecto que {fact}"),
        .italian: ("Ricorda che {fact}", "Ricorda per questo progetto che {fact}"),
        .portuguese: ("Lembre-se de que {fact}", "Para este projeto, lembre-se de que {fact}"),
        .russian: ("Запомни, что {fact}", "Запомни для этого проекта, что {fact}"),
        .ukrainian: ("Запам'ятай, що {fact}", "Запам'ятай для цього проєкту, що {fact}"),
        .greek: ("Θυμήσου ότι {fact}", "Θυμήσου για αυτό το έργο ότι {fact}"),
        .japanese: ("覚えておいて：{fact}", "このプロジェクト用に覚えておいて：{fact}"),
        .korean: ("기억해 줘: {fact}", "이 프로젝트용으로 기억해 줘: {fact}"),
        .mandarin: ("记住：{fact}", "在这个项目里记住：{fact}"),
        .traditionalChinese: ("記住：{fact}", "在這個專案中記住：{fact}"),
        .cantonese: ("記住：{fact}", "喺呢個項目入面記住：{fact}"),
    ]
}
