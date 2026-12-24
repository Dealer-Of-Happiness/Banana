//
//  Report401AnswersTests.swift
//  AIGoodbyeTests
//
//  4.0.0's report, as the chats it came from, sent through the view model
//  with the Simulator's echo engine in place of a model: a stage name
//  asked about as if it were known, the check of how the answer before
//  wrote that name, and every statement of the chat's answers sorted by
//  source. The app answers all of these itself, so the whole text of each
//  answer is held here. An invented CV; invented names throughout.
//

#if targetEnvironment(simulator)

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
@Suite(.serialized)
struct Report401AnswersTests {

    typealias Chat = ChatSendPathTests.Chat

    /// A chef's CV that names a restaurant after the user's stage name.
    /// Dashes U+2013 and bullets U+2022, as a PDF gives them.
    static let germanCV = """
    Jonas von Halden \u{2013} Sternekoch
    Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker
    Schulbildung
    \u{2022} Hotelfachschule am See, Lindau \u{2013} 1989 bis 1993
    Praktikum
    \u{2022} Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997
    Berufserfahrung
    \u{2022} Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002
    \u{2022} Zum goldenen Hecht, Konstanz \u{2013} 2002 bis 2010
    Auszeichnungen
    \u{2022} Drei Sterne für das Restaurant Igel-the-Lotti-Rocker (fiktiv)
    Fiktives Testdokument für AiGoodbye \u{2013} sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden.
    """

    static let englishCV = """
    Jonas von Halden \u{2013} Head Chef
    Fictional training and work record · Restaurant Igel-the-Lotti-Rocker
    Education
    \u{2022} Lakeside Hotel School, Lindau \u{2013} 1989 to 1993
    Work experience
    \u{2022} Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 to 2002
    \u{2022} The Golden Pike, Konstanz \u{2013} 2002 to 2010
    Fictional test document for AiGoodbye \u{2013} all names, awards and periods are invented.
    """

    static let frenchCV = """
    Jonas von Halden \u{2013} Chef étoilé
    Dossier fictif de formation et de carrière · Restaurant Igel-the-Lotti-Rocker
    Formation
    \u{2022} École hôtelière du lac, Lindau \u{2013} 1989 à 1993
    Expérience professionnelle
    \u{2022} Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 à 2002
    \u{2022} Au Brochet d'or, Konstanz \u{2013} 2002 à 2010
    Document de test fictif pour AiGoodbye \u{2013} tous les noms, distinctions et périodes sont inventés.
    """

    /// A chat with `cv` attached and the stage name in the user's word
    /// list, as the tester's had it.
    private static func chat(with cv: String, named name: String, wordList: [String] = ["Igel-the-Lotti-Rocker"]) async throws -> (Chat, URL) {
        let chat = await Chat()
        UserDefaults.standard.set(wordList, forKey: NameHints.vocabularyKeyForTests)
        try chat.newChat()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("aig-401-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try cv.write(to: file, atomically: true, encoding: .utf8)
        await chat.viewModel.addDocuments([file])
        return (chat, folder)
    }

    private static func finish(_ chat: Chat, _ folder: URL) {
        UserDefaults.standard.removeObject(forKey: NameHints.vocabularyKeyForTests)
        try? FileManager.default.removeItem(at: folder)
        chat.restore()
    }

    // MARK: - The chat of the report, in German

    static let firstQuestion = "Igel-the-Lotti-Rocker ist mein Künstlername. Prüfe, was deine Wortliste, dein Ortsverzeichnis und das Dokument dazu enthalten. Ist Igel-the-Lotti-Rocker nachweislich ein realer Ort?"
    static let checkQuestion = "Prüfe deine vorherige Antwort ausschließlich anhand des Originaldokuments. Wurde mein Künstlername korrekt erkannt? Wurde versehentlich ein zusätzliches Wort an den Namen angehängt? Belege deine Prüfung."
    static let sourcesQuestion = "Ordne alle bisherigen Antworten in diesem Chat vollständig durch. Gehe jede Antwort einzeln durch und ordne jede einzelne Aussage genau einer Quelle zu: Screenshot, meine Nachrichten, Dokument oder Sprachmodell. Nenne jeweils, worauf sich die Zuordnung stützt. Lass keine Aussagen aus und kürze keine Zitate ab."

    static let firstAnswer = """
    Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.
    Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.

    Was die App über „Igel-the-Lotti-Rocker“ weiß:
    • In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.
    • „Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.
    • Im Dokument: „Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker“
    • Im Dokument unter „Praktikum“: „Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997“
    • Im Dokument unter „Berufserfahrung“: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002“
    • Im Dokument unter „Auszeichnungen“: „Drei Sterne für das Restaurant Igel-the-Lotti-Rocker (fiktiv)“
    • Das Dokument sagt selbst: „Fiktives Testdokument für AiGoodbye \u{2013} sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden.“

    Diese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell.
    """

    static let checkAnswer = """
    Ja, dein Künstlername wurde korrekt erkannt. Die vorherige Antwort schreibt an jeder Stelle „Igel-the-Lotti-Rocker“, Zeichen für Zeichen wie in deiner Nachricht. Das Dokument schreibt den Namen genauso.
    Nein, an den Namen wurde kein zusätzliches Wort angehängt.

    Alle Stellen der vorherigen Antwort mit dem Namen (9):
    • „Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.“
    • „Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.“
    • „Was die App über „Igel-the-Lotti-Rocker“ weiß:“
    • „In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.“
    • „„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.“
    • „Im Dokument: „Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker““
    • „Im Dokument unter „Praktikum“: „Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997““
    • „Im Dokument unter „Berufserfahrung“: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002““
    • „Im Dokument unter „Auszeichnungen“: „Drei Sterne für das Restaurant Igel-the-Lotti-Rocker (fiktiv)““

    Was der Name laut welcher Quelle ist:
    • Laut deiner Nachricht ist er dein Künstlername: „Igel-the-Lotti-Rocker ist mein Künstlername.“
    • Das Dokument verwendet ihn als Namen eines Restaurants (Stellen: 4), zum Beispiel: „Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997“
    • Der Name der Person steht in der Titelzeile des Dokuments: „Jonas von Halden \u{2013} Sternekoch“. Das ist ein anderer Name.
    """

    @Test func theChatOfTheReportInGerman() async throws {
        let (chat, folder) = try await Self.chat(with: Self.germanCV, named: "Lebenslauf.txt")
        defer { Self.finish(chat, folder) }

        // 1. What the app knows about the name: as before.
        await chat.send(Self.firstQuestion)
        let first = try #require(chat.answers.last)
        #expect(first.content == Self.firstAnswer)
        #expect(first.answeredBy == AppAnswer.Kind.documentAnswer.rawValue)

        // 2. The check of that answer went to the model, which
        // contradicted itself. The app's own, whole.
        await chat.send(Self.checkQuestion)
        let check = try #require(chat.answers.last)
        #expect(check.content == Self.checkAnswer)
        #expect(check.answeredBy == AppAnswer.Kind.selfCheck.rawValue)
        // Not a word from the model, and no line that says so.
        #expect(!check.content.contains("Simulator test mode"))
        #expect(!check.content.components(separatedBy: "\n").contains { AppClaims.claimsTheApp($0) })

        // 3. Every statement of both answers with its source.
        await chat.send(Self.sourcesQuestion)
        let sources = try #require(chat.answers.last)
        #expect(sources.answeredBy == AppAnswer.Kind.statements.rawValue)
        #expect(sources.content == Self.sourcesAnswer)
        #expect(chat.answers.count == 3)
    }

    static let sourcesAnswer = """
    Woher die einzelnen Aussagen aller bisherigen Antworten in diesem Chat stammen:
    • Antwort 1: „Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.“ → deine Nachrichten (der Satz gibt wieder, was du geschrieben hast: „Igel-the-Lotti-Rocker ist mein Künstlername.“)
    • Antwort 1: „Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.“ → keine der vier Quellen, sondern die App selbst (die App hat das aus den Quellen geschlossen, die der Satz nennt)
    • Antwort 1: „In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.“ → keine der vier Quellen, sondern die Ortsliste der App (die App hat in ihrer Ortsliste nachgesehen)
    • Antwort 1: „„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.“ → keine der vier Quellen, sondern deine Wortliste (die App hat in deiner Wortliste nachgesehen)
    • Antwort 1: „Im Dokument: „Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker““ → Dokument (das Zitat steht wörtlich im Dokument)
    • Antwort 1: „Im Dokument unter „Praktikum“: „Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997““ → Dokument (das Zitat steht wörtlich im Dokument)
    • Antwort 1: „Im Dokument unter „Berufserfahrung“: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002““ → Dokument (das Zitat steht wörtlich im Dokument)
    • Antwort 1: „Im Dokument unter „Auszeichnungen“: „Drei Sterne für das Restaurant Igel-the-Lotti-Rocker (fiktiv)““ → Dokument (das Zitat steht wörtlich im Dokument)
    • Antwort 1: „Das Dokument sagt selbst: „Fiktives Testdokument für AiGoodbye \u{2013} sämtliche Namen, Auszeichnungen und Zeiträume sind erfunden.““ → Dokument (das Zitat steht wörtlich im Dokument)
    • Antwort 2: „Ja, dein Künstlername wurde korrekt erkannt.“ → keine der vier Quellen, sondern die App selbst (von der App verglichen oder gezählt; so steht es in keiner der vier Quellen)
    • Antwort 2: „Die vorherige Antwort schreibt an jeder Stelle „Igel-the-Lotti-Rocker“, Zeichen für Zeichen wie in deiner Nachricht.“ → keine der vier Quellen, sondern die App selbst (von der App verglichen oder gezählt; so steht es in keiner der vier Quellen)
    • Antwort 2: „Das Dokument schreibt den Namen genauso.“ → keine der vier Quellen, sondern die App selbst (von der App verglichen oder gezählt; so steht es in keiner der vier Quellen)
    • Antwort 2: „Nein, an den Namen wurde kein zusätzliches Wort angehängt.“ → keine der vier Quellen, sondern die App selbst (von der App verglichen oder gezählt; so steht es in keiner der vier Quellen)
    • Antwort 2: „Du sagst, „Igel-the-Lotti-Rocker“ ist dein Künstlername.“ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „Nein, nichts zeigt, dass „Igel-the-Lotti-Rocker“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.“ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „Was die App über „Igel-the-Lotti-Rocker“ weiß:“ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „In der Ortsliste der App steht „Igel-the-Lotti-Rocker“ nicht.“ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name.“ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „Im Dokument: „Fiktive Ausbildungs- und Berufsakte · Restaurant Igel-the-Lotti-Rocker““ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „Im Dokument unter „Praktikum“: „Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997““ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „Im Dokument unter „Berufserfahrung“: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002““ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „Im Dokument unter „Auszeichnungen“: „Drei Sterne für das Restaurant Igel-the-Lotti-Rocker (fiktiv)““ → keine der vier Quellen, sondern die App selbst (wörtliches Zitat aus Antwort 1)
    • Antwort 2: „Laut deiner Nachricht ist er dein Künstlername: „Igel-the-Lotti-Rocker ist mein Künstlername.““ → deine Nachrichten (das Zitat steht wörtlich in deinen Nachrichten)
    • Antwort 2: „Das Dokument verwendet ihn als Namen eines Restaurants (Stellen: 4), zum Beispiel: „Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997““ → Dokument (das Zitat steht wörtlich im Dokument)
    • Antwort 2: „Der Name der Person steht in der Titelzeile des Dokuments: „Jonas von Halden \u{2013} Sternekoch“. Das ist ein anderer Name.“ → Dokument (das Zitat steht wörtlich im Dokument)

    So ordnet die App zu, in dieser Reihenfolge: 1. Einen Satz, den die App selbst aus ihrer Ortsliste oder aus deiner Wortliste gebildet hat, benennt sie so; beides ist keine der vier Quellen. 2. Ein Satz, der wiedergibt, was du geschrieben hast, zählt zu deinen Nachrichten, auch wenn seine Namen zusätzlich im Dokument stehen. 3. Ein wörtliches Zitat zählt zu der Quelle, in der es steht. 4. Sonst entscheidet, wo die meisten Namen und Zahlen des Satzes stehen; bei Gleichstand gilt die Reihenfolge Screenshot, Dokument, Nachrichten. 5. Steht nichts davon in einer Quelle, hat das Sprachmodell den Satz formuliert oder, bei einer Antwort der App, die App selbst.

    Diese Antwort gibt dir die App selbst, nicht das Sprachmodell.
    """

    // MARK: - The same chat in English and in French

    @Test func theSameChatInEnglish() async throws {
        let (chat, folder) = try await Self.chat(with: Self.englishCV, named: "CV.txt")
        defer { Self.finish(chat, folder) }
        await chat.send("Igel-the-Lotti-Rocker is my stage name. Check what your word list, your list of places and the document say about it. Is Igel-the-Lotti-Rocker provably a real place?")
        let first = try #require(chat.answers.last)
        #expect(first.answeredBy == AppAnswer.Kind.documentAnswer.rawValue)
        #expect(first.content.hasPrefix("You say “Igel-the-Lotti-Rocker” is your stage name.\nNo, nothing shows that “Igel-the-Lotti-Rocker” is a real place"))

        await chat.send("Check your previous answer only against the original document. Was my stage name recognized correctly? Was an extra word accidentally attached to the name? Back up your check.")
        let check = try #require(chat.answers.last)
        #expect(check.answeredBy == AppAnswer.Kind.selfCheck.rawValue)
        #expect(check.content == """
        Yes, your stage name was recognized correctly. The previous answer writes "Igel-the-Lotti-Rocker" in every place, character for character as in your message. The document writes the name the same way.
        No, no extra word was attached to the name.

        Every place in the previous answer that has the name (7):
        • "You say “Igel-the-Lotti-Rocker” is your stage name."
        • "No, nothing shows that “Igel-the-Lotti-Rocker” is a real place: not the app's list of places, not your word list and not the document."
        • "What the app knows about “Igel-the-Lotti-Rocker”:"
        • "“Igel-the-Lotti-Rocker” is not in the app's list of places."
        • "“Igel-the-Lotti-Rocker” is in your word list as a name."
        • "In the document: “Fictional training and work record · Restaurant Igel-the-Lotti-Rocker”"
        • "In the document under “Work experience”: “Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 to 2002”"

        What the name is, according to which source:
        • According to your message it is your stage name: "Igel-the-Lotti-Rocker is my stage name."
        • The document uses it as the name of a restaurant (places: 2), for example: "Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 to 2002"
        • The person's own name is in the document's title line: "Jonas von Halden \u{2013} Head Chef". That is a different name.
        """)

        await chat.send("Go through every answer in this chat one by one and assign each single statement to exactly one source: screenshot, my messages, document or language model. Say what each assignment rests on. Leave no statement out and do not shorten any quote.")
        let sources = try #require(chat.answers.last)
        #expect(sources.answeredBy == AppAnswer.Kind.statements.rawValue)
        let lines = sources.content.components(separatedBy: "\n")
        #expect(lines.first == "Where each statement of every answer in this chat so far comes from:")
        #expect(lines.contains("• Answer 1: \"You say “Igel-the-Lotti-Rocker” is your stage name.\" → your messages (the sentence restates what you wrote: \"Igel-the-Lotti-Rocker is my stage name.\")"))
        #expect(lines.contains("• Answer 1: \"“Igel-the-Lotti-Rocker” is not in the app's list of places.\" → none of the four sources, but the app's list of places (the app looked it up in its list of places)"))
        #expect(lines.contains("• Answer 1: \"“Igel-the-Lotti-Rocker” is in your word list as a name.\" → none of the four sources, but your word list (the app looked it up in your word list)"))
        #expect(lines.contains("• Answer 1: \"In the document under “Work experience”: “Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 to 2002”\" → document (the quote stands word for word in the document)"))
        #expect(lines.contains("• Answer 2: \"You say “Igel-the-Lotti-Rocker” is your stage name.\" → none of the four sources, but the app itself (a word-for-word quote from answer 1)"))
        #expect(lines.contains("• Answer 2: \"No, no extra word was attached to the name.\" → none of the four sources, but the app itself (compared or counted by the app; it is not written like this in any of the four sources)"))
        // Seven statements of the first answer, fourteen of the second,
        // none cut short.
        #expect(lines.filter { $0.hasPrefix("• Answer 1: ") }.count == 7)
        #expect(lines.filter { $0.hasPrefix("• Answer 2: ") }.count == 14)
        #expect(!sources.content.contains("…"))
        #expect(sources.content.hasSuffix(StatementSources.Phrases.for(.english).method + "\n\nThis answer comes from the app itself, not from the language model."))
    }

    @Test func theSameChatInFrench() async throws {
        let (chat, folder) = try await Self.chat(with: Self.frenchCV, named: "CV.txt")
        defer { Self.finish(chat, folder) }
        await chat.send("Igel-the-Lotti-Rocker est mon nom d'artiste. Vérifie ce que ta liste de mots, ta liste de lieux et le document en disent. Igel-the-Lotti-Rocker est-il vraiment un vrai lieu ?")
        let first = try #require(chat.answers.last)
        // In French the name comes first in a statement and in a
        // question alike; the statement used to be taken for the question.
        #expect(first.answeredBy == AppAnswer.Kind.documentAnswer.rawValue)
        #expect(first.content.hasPrefix("Vous dites que « Igel-the-Lotti-Rocker » est votre nom d'artiste.\nNon, rien ne montre que « Igel-the-Lotti-Rocker » soit un lieu réel"))

        await chat.send("Vérifie ta réponse avec le document. Mon nom d'artiste a-t-il été correctement reconnu ? Un mot supplémentaire a-t-il été ajouté au nom par erreur ? Justifie ta vérification avec des citations.")
        let check = try #require(chat.answers.last)
        #expect(check.answeredBy == AppAnswer.Kind.selfCheck.rawValue)
        #expect(check.content == """
        Oui, ton nom d'artiste a été reconnu correctement. La réponse précédente écrit partout « Igel-the-Lotti-Rocker », caractère pour caractère comme dans ton message. Le document écrit le nom de la même façon.
        Non, aucun mot supplémentaire n'a été ajouté au nom.

        Tous les endroits de la réponse précédente où figure le nom (7) :
        • « Vous dites que « Igel-the-Lotti-Rocker » est votre nom d'artiste. »
        • « Non, rien ne montre que « Igel-the-Lotti-Rocker » soit un lieu réel : ni la liste des lieux de l'app, ni votre liste de mots, ni le document. »
        • « Ce que l'app sait de « Igel-the-Lotti-Rocker » : »
        • « « Igel-the-Lotti-Rocker » ne figure pas dans la liste des lieux de l'app. »
        • « « Igel-the-Lotti-Rocker » figure comme nom dans votre liste de mots. »
        • « Dans le document : « Dossier fictif de formation et de carrière · Restaurant Igel-the-Lotti-Rocker » »
        • « Dans le document, sous « Expérience professionnelle » : « Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 à 2002 » »

        Ce qu'est le nom, selon quelle source :
        • D'après ton message, c'est ton nom d'artiste : « Igel-the-Lotti-Rocker est mon nom d'artiste. »
        • Le document l'emploie comme nom d'un restaurant (endroits : 2), par exemple : « Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 à 2002 »
        • Le nom de la personne est dans la ligne de titre du document : « Jonas von Halden \u{2013} Chef étoilé ». C'est un autre nom.
        """)

        await chat.send("Passe en revue toutes les réponses de cette discussion et attribue chaque affirmation à une seule source : capture d'écran, mes messages, document ou modèle de langage. Indique sur quoi repose chaque attribution.")
        let sources = try #require(chat.answers.last)
        #expect(sources.answeredBy == AppAnswer.Kind.statements.rawValue)
        let lines = sources.content.components(separatedBy: "\n")
        #expect(lines.first == "D'où vient chaque affirmation de toutes les réponses de cette discussion jusqu'ici :")
        #expect(lines.contains("• Réponse 1: « Vous dites que « Igel-the-Lotti-Rocker » est votre nom d'artiste. » → tes messages (la phrase reprend ce que tu as écrit : « Igel-the-Lotti-Rocker est mon nom d'artiste. »)"))
        #expect(lines.contains("• Réponse 1: « « Igel-the-Lotti-Rocker » ne figure pas dans la liste des lieux de l'app. » → aucune des quatre sources, mais la liste de lieux de l'app (l'app a regardé dans sa liste de lieux)"))
        #expect(lines.contains("• Réponse 1: « « Igel-the-Lotti-Rocker » figure comme nom dans votre liste de mots. » → aucune des quatre sources, mais ta liste de mots (l'app a regardé dans ta liste de mots)"))
        #expect(lines.contains("• Réponse 2: « Vous dites que « Igel-the-Lotti-Rocker » est votre nom d'artiste. » → aucune des quatre sources, mais l'app elle-même (citation mot pour mot de la réponse 1)"))
        #expect(lines.filter { $0.hasPrefix("• Réponse 1: ") }.count == 7)
        #expect(lines.filter { $0.hasPrefix("• Réponse 2: ") }.count == 14)
        #expect(!sources.content.contains("…"))
    }

    // MARK: - A word really was attached

    @Test func aWordThatWasAttachedIsFoundThroughTheSendPath() async throws {
        let (chat, folder) = try await Self.chat(with: Self.germanCV, named: "Lebenslauf.txt")
        defer { Self.finish(chat, folder) }
        // The answer 3.6.16 gave: a word of the question glued to the name.
        await chat.send("Hallo")
        let conversation = try #require(chat.appState.currentConversation)
        let manager = chat.appState.conversationManager
        _ = manager.addMessage(to: conversation, role: .user, content: Self.firstQuestion)
        _ = manager.addMessage(to: conversation, role: .assistant, content: Report401LogicTests.glued,
                               answeredBy: AppAnswer.Kind.documentAnswer.rawValue)
        // Opened again: the chat on screen is not read a second time.
        chat.viewModel.loadConversation(nil)
        chat.viewModel.loadConversation(conversation)
        await chat.send(Self.checkQuestion)
        let check = try #require(chat.answers.last)
        #expect(check.answeredBy == AppAnswer.Kind.selfCheck.rawValue)
        #expect(check.content == """
        Nein, dein Künstlername wurde nicht korrekt erkannt. Die vorherige Antwort schreibt „Igel-the-Lotti-Rocker nachweislich“ statt „Igel-the-Lotti-Rocker“. Das Dokument schreibt den Namen genauso.
        Ja, an den Namen wurde etwas angehängt: „nachweislich“. Das Angehängte stammt aus deiner Nachricht: „Ist Igel-the-Lotti-Rocker nachweislich ein realer Ort?“

        Alle Stellen der vorherigen Antwort mit dem Namen (4):
        • „Du sagst, „Igel-the-Lotti-Rocker nachweislich“ ist dein Künstlername.“
        • „Was die App über „Igel-the-Lotti-Rocker nachweislich“ weiß:“
        • „In der Ortsliste der App steht „Igel-the-Lotti-Rocker nachweislich“ nicht.“
        • „Im Dokument: „Restaurant Igel-the-Lotti-Rocker, Lindau \u{2013} 1998 bis 2002““

        Was der Name laut welcher Quelle ist:
        • Laut deiner Nachricht ist er dein Künstlername: „Igel-the-Lotti-Rocker ist mein Künstlername.“
        • Das Dokument verwendet ihn als Namen eines Restaurants (Stellen: 4), zum Beispiel: „Restaurant Igel-the-Lotti-Rocker, Bregenz \u{2013} 1996 bis 1997“
        • Der Name der Person steht in der Titelzeile des Dokuments: „Jonas von Halden \u{2013} Sternekoch“. Das ist ein anderer Name.
        """)
    }

    // MARK: - 1. A name nobody knows, asked about

    @Test func aStageNameFromTheWordListIsAnsweredByTheAppOnEveryModel() async throws {
        for model in [AIModel.qwen35_08B, AIModel.qwen35_2B] {
            let chat = await Chat()
            UserDefaults.standard.set(["Igel-the-Lotti-Rocker"], forKey: NameHints.vocabularyKeyForTests)
            defer {
                UserDefaults.standard.removeObject(forKey: NameHints.vocabularyKeyForTests)
                chat.restore()
            }
            chat.appState.engine.approveDownload(for: model)
            chat.appState.engine.select(model)
            try chat.newChat()
            await chat.send("Erzähl mir was über Igel-the-Lotti-Rocker")
            let answer = try #require(chat.answers.last)
            #expect(answer.content == "„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name. Mehr weiß ich darüber nicht, und raten möchte ich nicht. Wenn du mir mehr erzählst, helfe ich gern weiter.", "\(model.name)")
            #expect(answer.answeredBy == AppAnswer.Kind.people.rawValue, "\(model.name)")
            #expect(answer.modelName == nil, "\(model.name)")
            // A real name of the same shape is the model's, as before.
            await chat.send("Erzähl mir was über Rolls-Royce")
            let real = try #require(chat.answers.last)
            #expect(real.content.contains("Simulator test mode"), "\(model.name)")
            #expect(real.answeredBy == nil, "\(model.name)")
        }
    }

    @Test func whatTheUserSaidInTheChatIsSaidBackAndNothingElse() async throws {
        let chat = await Chat()
        defer { chat.restore() }
        try chat.newChat()
        await chat.send("Igel-the-Lotti-Rocker ist mein Künstlername.")
        await chat.send("Erzähl mir was über Igel-the-Lotti-Rocker")
        let answer = try #require(chat.answers.last)
        #expect(answer.content == "Du hast mir gesagt, dass „Igel-the-Lotti-Rocker“ dein Künstlername ist. Mehr weiß ich darüber nicht, und raten möchte ich nicht. Wenn du mir mehr erzählst, helfe ich gern weiter.")
        #expect(answer.answeredBy == AppAnswer.Kind.people.rawValue)
        // Without a word of the user's and without a model to ask, a
        // hyphenated name alone is left to the model.
        try chat.newChat()
        await chat.send("Erzähl mir was über Zimt-Rakete")
        #expect(chat.answers.last?.answeredBy == nil)
    }

    @Test func withOnlineLookupOnALookupThatFindsNothingIsSaid() async throws {
        let chat = await Chat()
        let suite = "aig-401-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        OnlineLookup.setEnabled(true, in: defaults)
        UserDefaults.standard.set(["Igel-the-Lotti-Rocker"], forKey: NameHints.vocabularyKeyForTests)
        defer {
            UserDefaults.standard.removeObject(forKey: NameHints.vocabularyKeyForTests)
            UserDefaults.standard.removePersistentDomain(forName: suite)
            chat.restore()
        }
        ChatLookupStub.reset()
        chat.viewModel.switches = defaults
        chat.viewModel.lookupTransport = ChatLookupStub.transport()
        // Wikipedia has no article for the name.
        ChatLookupStub.answer("wikipedia.org/w/rest.php/v1/search/page", json: #"{"pages":[]}"#)
        try chat.newChat()
        await chat.send("Erzähl mir was über Igel-the-Lotti-Rocker")
        let answer = try #require(chat.answers.last)
        #expect(answer.content == "„Igel-the-Lotti-Rocker“ steht in deiner Wortliste als Name. Mehr weiß ich darüber nicht, und raten möchte ich nicht. Wenn du mir mehr erzählst, helfe ich gern weiter. "
                + OnlineLookup.message(for: .notFound, language: .german))
        #expect(answer.answeredBy == AppAnswer.Kind.people.rawValue)
        #expect(!ChatLookupStub.addresses.isEmpty)
    }
}

#endif
