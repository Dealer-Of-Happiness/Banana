//
//  MemoryProjectCommandTests.swift
//  AIGoodbyeTests
//
//  "Remember for this project that ..." in every app language. Until 4.0
//  only English and German heard the project; in the other eleven the
//  sentence was taken as a note for every chat, or not as a command at all.
//  Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct MemoryProjectCommandTests {

    @Test(arguments: [
        // French
        ("Retiens pour ce projet que le client s'appelle Mara Lindqvist", "le client s'appelle Mara Lindqvist"),
        ("Retiens dans ce projet : la livraison est vendredi", "la livraison est vendredi"),
        ("N'oublie pas pour ce projet qu'on écrit en Swift", "on écrit en Swift"),
        ("Pour ce projet, retiens que nous utilisons Swift", "nous utilisons Swift"),
        // Spanish
        ("Recuerda para este proyecto que la entrega es el viernes", "la entrega es el viernes"),
        ("Ten en cuenta en este proyecto: el cliente se llama Jonas von Halden", "el cliente se llama Jonas von Halden"),
        ("Para este proyecto, recuerda que usamos Swift", "usamos Swift"),
        // Italian
        ("Ricorda per questo progetto che la consegna è venerdì", "la consegna è venerdì"),
        ("Ricordati in questo progetto: il cliente si chiama Mara Lindqvist", "il cliente si chiama Mara Lindqvist"),
        ("Per questo progetto, ricorda che usiamo Swift", "usiamo Swift"),
        // Portuguese
        ("Lembre-se neste projeto de que a entrega é na sexta", "a entrega é na sexta"),
        ("Lembre para este projeto que o cliente se chama Jonas von Halden", "o cliente se chama Jonas von Halden"),
        ("Para este projeto, lembre-se de que usamos Swift", "usamos Swift"),
        // Russian
        ("Запомни для этого проекта, что срок сдачи в пятницу", "срок сдачи в пятницу"),
        ("Запомни в этом проекте: клиента зовут Мара Линдквист", "клиента зовут Мара Линдквист"),
        ("Для этого проекта запомни, что мы пишем на Swift", "мы пишем на Swift"),
        // Ukrainian
        ("Запам'ятай для цього проєкту, що клієнта звати Мара Ліндквіст", "клієнта звати Мара Ліндквіст"),
        ("Запам’ятай у цьому проєкті: термін здачі в п'ятницю", "термін здачі в п'ятницю"),
        ("У цьому проєкті запам'ятай, що ми пишемо на Swift", "ми пишемо на Swift"),
        // Greek
        ("Θυμήσου για αυτό το έργο ότι η παράδοση είναι την Παρασκευή", "η παράδοση είναι την Παρασκευή"),
        ("Μην ξεχάσεις σε αυτό το έργο: ο πελάτης λέγεται Γιόνας", "ο πελάτης λέγεται Γιόνας"),
        ("Για αυτό το έργο, θυμήσου ότι χρησιμοποιούμε Swift", "χρησιμοποιούμε Swift"),
        // Japanese
        ("このプロジェクト用に覚えておいて：納期は金曜日です", "納期は金曜日です"),
        ("このプロジェクトでは、Swiftを使うということを覚えておいて", "Swiftを使う"),
        ("このプロジェクトのために覚えておいてください：担当はマーラさんです", "担当はマーラさんです"),
        // Korean
        ("이 프로젝트용으로 기억해 줘: 마감은 금요일이야", "마감은 금요일이야"),
        ("이 프로젝트에서는 마감이 금요일이라는 걸 기억해 줘", "마감이 금요일"),
        ("이 프로젝트를 위해 기억해 주세요: 담당자는 마라입니다", "담당자는 마라입니다"),
        // Chinese: Simplified, Traditional, Cantonese
        ("在这个项目里记住：交付日期是周五", "交付日期是周五"),
        ("为这个项目记住：客户叫 Mara Lindqvist", "客户叫 Mara Lindqvist"),
        ("记住，在这个项目里我们用 Swift", "我们用 Swift"),
        ("請在這個項目中記住：星期五交貨", "星期五交貨"),
        ("喺呢個項目入面記住：星期五交貨", "星期五交貨"),
        // English and German with the project named first
        ("For this project, remember that the deadline is Friday", "the deadline is Friday"),
        ("In this project remember: we write Swift", "we write Swift"),
        ("Für dieses Projekt merk dir, dass wir Swift verwenden", "wir Swift verwenden"),
    ])
    func forThisProjectIsHeardInEveryLanguage(_ message: String, _ fact: String) {
        #expect(MemoryExtractor.command(in: message) == .save(text: fact, forProject: true), "\(message)")
    }

    /// The project belongs to what is remembered, not to where: these are
    /// notes for every chat.
    @Test(arguments: [
        ("Recuerda que para este proyecto usamos Swift", "para este proyecto usamos Swift"),
        ("Retiens que j'aime ce projet", "j'aime ce projet"),
        ("Запомни, что в этом проекте я отвечаю за тесты", "в этом проекте я отвечаю за тесты"),
        ("このプロジェクトに参加したことを覚えておいて", "このプロジェクトに参加した"),
        ("记住我对花生过敏", "我对花生过敏"),
        ("Ricorda che mi chiamo Mara", "mi chiamo Mara"),
        ("Lembre-se de que moro em Lindau", "moro em Lindau"),
        ("Θυμήσου ότι με λένε Μάρα", "με λένε Μάρα"),
    ])
    func aNoteThatOnlyMentionsAProjectIsForEveryChat(_ message: String, _ fact: String) {
        #expect(MemoryExtractor.command(in: message) == .save(text: fact, forProject: false), "\(message)")
    }

    @Test(arguments: [
        "For this project, what should I remember?",
        "Pour ce projet, de quoi faut-il se souvenir ?",
        "Для этого проекта нужно что-то запомнить?",
        "このプロジェクトのことを覚えていますか",
    ])
    func aQuestionAboutTheProjectIsNoCommand(_ message: String) {
        #expect(MemoryExtractor.command(in: message) == nil, "\(message)")
    }

    // MARK: - The sentences a screen may quote

    static let facts: [AppLanguage: String] = [
        .english: "the deadline is Friday", .german: "der Abgabetermin am Freitag ist",
        .french: "la livraison est vendredi", .spanish: "la entrega es el viernes",
        .italian: "la consegna è venerdì", .portuguese: "a entrega é na sexta",
        .russian: "срок сдачи в пятницу", .ukrainian: "термін здачі в п'ятницю",
        .greek: "η παράδοση είναι την Παρασκευή", .japanese: "納期は金曜日です",
        .korean: "마감은 금요일이야", .mandarin: "交付日期是周五", .cantonese: "星期五交貨",
        .traditionalChinese: "交件日期是星期五",
    ]

    @Test(arguments: AppLanguage.allCases.filter { $0 != .automatic })
    func theSentenceTheAppAdvertisesIsOneItUnderstands(_ language: AppLanguage) throws {
        let fact = try #require(Self.facts[language])
        #expect(MemoryExtractor.rememberShapes[language] != nil, "\(language) has no sentence of its own")

        let general = MemoryExtractor.rememberRequest(fact, forProject: false, language: language)
        #expect(MemoryExtractor.command(in: general) == .save(text: fact, forProject: false), "\(general)")

        let project = MemoryExtractor.rememberRequest(fact, forProject: true, language: language)
        #expect(MemoryExtractor.command(in: project) == .save(text: fact, forProject: true), "\(project)")
    }

    @Test func theHintFormKeepsTheDots() {
        #expect(MemoryExtractor.rememberRequest("...", forProject: true, language: .german) == "Merk dir für dieses Projekt, dass ...")
        #expect(MemoryExtractor.rememberRequest("...", forProject: false, language: .english) == "Remember that ...")
    }

    @Test func everyPatternCompiles() {
        #expect(MemoryExtractor.brokenPatterns.isEmpty, "\(MemoryExtractor.brokenPatterns)")
    }
}
