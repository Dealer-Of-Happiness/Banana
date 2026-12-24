//
//  TurnContext.swift
//  AIGoodbye
//
//  What a model cannot know by itself about the message it is answering:
//  which language to answer in, the date and time when the question is
//  about them, and - for "who is ...?" - a reminder that "I don't know
//  this person" is an answer. One short note in parentheses, in the
//  answer's language, put in front of the message the model sees. Never
//  stored, never shown.
//
//  Measured on Qwen3.5 0.8B (the model for 4 GB iPhones) with German
//  questions from a tester's report: the right time instead of a made-up
//  one, German answers to German questions about photos instead of English
//  ones, and fewer invented biographies. In front of the question, and in
//  its language: after it, "(Antworte auf Deutsch.)" turned "Wie viel ist
//  2 + 2? Antworte nur mit der Zahl." into the answer "2".
//

import Foundation
import NaturalLanguage

nonisolated enum TurnContext {

    /// The prompt the model receives: `prompt` with the note in front, or
    /// `prompt` unchanged when there is nothing to say.
    ///
    /// - Parameters:
    ///   - prompt: what goes to the model (it may carry retrieved document
    ///     passages around the question).
    ///   - question: what the user asked, alone. The language and the
    ///     kind of question are judged on this.
    ///   - hasImage: a picture goes with the message. The note then follows
    ///     the question instead of leading it: in front, it made the
    ///     smallest model open half its descriptions of a cartoon frog with
    ///     "Cartoon-Frosthund" or "Cartoon-Frosthaken"; after it, none of
    ///     24 did, and all 24 were still in German.
    static func wrap(
        _ prompt: String,
        question: String,
        appLanguage: AppLanguage,
        personKnown: Bool? = nil,
        introducedName: String? = nil,
        noNamedPerson: Bool = false,
        hasImage: Bool = false,
        pictureFollowUp: Bool = false,
        projectInstructions: Bool = false,
        toolFact: String? = nil,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        guard let note = note(for: question, appLanguage: appLanguage, personKnown: personKnown,
                              introducedName: introducedName, noNamedPerson: noNamedPerson,
                              hasImage: hasImage, pictureFollowUp: pictureFollowUp,
                              projectInstructions: projectInstructions, toolFact: toolFact,
                              now: now, timeZone: timeZone) else {
            return prompt
        }
        return hasImage ? prompt + "\n\n" + note : note + "\n\n" + prompt
    }

    /// The note for `question`, or nil when there is nothing to add.
    ///
    /// - Parameter personKnown: for a "who is" question, whether the model
    ///   said it knows the person (`MLXService.knowsPerson`); nil when it
    ///   was not asked.
    /// - Parameter introducedName: the name the user just gave as their own
    ///   ("Ich heiße ..."), which the model is told and told not to embroider.
    /// - Parameter noNamedPerson: the model was asked who the message is
    ///   about and named nobody ("Infos über Berlin"), so there is no person
    ///   to be careful about.
    /// - Parameter projectInstructions: the chat is in a project with
    ///   instructions. The sentence that names the answer language is then
    ///   left out: under "always answer in formal German" it said "(Answer
    ///   in English.)" to an English question, and the instruction was
    ///   followed in none of 12 chats; without the sentence, in all of the
    ///   held-out ones (`evals/RESULTS.md`).
    /// - Parameter toolFact: what a tool worked out for a part of the
    ///   message (`ToolResult.modelFact`), given to the model as a fact.
    /// - Parameter onlineLookup: Online lookup is switched on. The weather
    ///   note then does not tell the model that there is no internet
    ///   connection, which would no longer be true (see `AppTruth`).
    static func note(
        for question: String,
        appLanguage: AppLanguage,
        personKnown: Bool? = nil,
        introducedName: String? = nil,
        noNamedPerson: Bool = false,
        hasImage: Bool = false,
        pictureFollowUp: Bool = false,
        projectInstructions: Bool = false,
        toolFact: String? = nil,
        onlineLookup: Bool = false,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String? {
        let language = replyLanguage(for: question, appLanguage: appLanguage)
        let phrases = Phrases.for(language ?? .english)
        var parts: [String] = []
        // A pasted text: its weekdays are not a question about today and
        // its names not a question about a person. With the date in front
        // of a pasted mail the 2B model wrote "Friday (December 26)" into
        // its summary.
        let pasted = !hasImage && isLongOrPasted(question)
        let weather = !pasted && asksAboutLiveWeather(question)
        if weather {
            // Not the date as well: given "today is Friday, 13 November",
            // the model put it at the top of a forecast it made up.
            parts.append(onlineLookup ? phrases.weatherNoteWithLookup : phrases.weatherNote)
        } else if !pasted, asksAboutDateOrTime(question) {
            parts.append(phrases.now(dateLine(now: now, timeZone: timeZone, language: language)))
        }
        if let toolFact, !toolFact.isEmpty {
            parts.append(toolFact)
        }
        if let introducedName {
            parts.append(phrases.userIntro(introducedName))
        }
        let code = asksForCode(question)
        if mentionsDeveloper(question) {
            parts.append(phrases.developerNote)
        } else if personKnown == false, code, let name = nameCandidate(in: question) {
            // A page or program about someone the model does not know: it
            // is still written, with placeholders instead of a made-up life.
            parts.append(phrases.codeAboutUnknownPerson(name))
        } else if personKnown == false {
            parts.append(phrases.unknownPersonCertain)
        } else if personKnown == nil, !noNamedPerson, !pasted, asksWhoSomeoneIs(question) {
            parts.append(phrases.unknownPerson)
        }
        // "... und exportiere ihn als PDF": asked that, the smallest model
        // wrote a fake PDF generator in 3 answers of 20 and said it had
        // saved or exported the file in 13; told the app does that, in none
        // and 2.
        if asksToExportFile(question) {
            parts.append(phrases.exportModelNote(code: code))
        }
        if code {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            parts.append(phrases.codeNote(year: calendar.component(.year, from: now), web: asksForWebPage(question)))
        }
        // Not when the project says which language to use, and not when
        // the message does: "Answer in French: ..." got the note "(Answer
        // in English.)", the language the request is written in.
        if language != nil, !projectInstructions, !namesAnswerLanguage(question) {
            parts.append(phrases.answerIn)
        }
        // "Was ist auf diesem Bild?" about an artist's logo whose lettering
        // includes a game's name: the smallest model called it a game or a toy
        // in 3 answers of 64, and wrote the name half translated in 20.
        // Asked to describe only what is in the picture: none of either,
        // and the QR codes named in 63 answers instead of 46.
        if hasImage, asksToDescribePicture(question) {
            parts.append(phrases.pictureNote)
        }
        // "Kannst du mir etwas über diese App erzählen?" after a screenshot
        // of a review: the smallest model added the developer's name, the
        // app's features, its purpose and its audience, none of them in
        // the picture.
        if pictureFollowUp, !hasImage, !code, asksAboutPictureSubject(question) {
            parts.append(phrases.pictureOnlyNote)
        }
        guard !parts.isEmpty else { return nil }
        return "(" + parts.joined(separator: " ") + ")"
    }

    /// A message that is a text to work on rather than a question: longer
    /// than 200 characters, or of several lines.
    static func isLongOrPasted(_ message: String) -> Bool {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > 200 || text.contains("\n")
    }

    /// The message says which language the answer is to be in ("Answer in
    /// French: ...", "auf Englisch", "日本語で").
    static func namesAnswerLanguage(_ message: String) -> Bool {
        namedLanguagePatterns.contains { $0.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)) != nil }
    }

    private static let namedLanguagePatterns: [NSRegularExpression] = [
        #"\b(?:in|into|to|auf|ins|en|em|al|in das|in die|in het|na|po)\s+(?:english|englisch|englische|german|deutsch|deutsche|french|französisch|français|francés|spanish|spanisch|español|espagnol|italian|italienisch|italiano|italien|portuguese|portugiesisch|português|japanese|japanisch|russian|russisch|chinese|chinesisch|korean|koreanisch|greek|griechisch|ukrainian|ukrainisch|dutch|polish|anglais|allemand|inglés|alemán|inglese|tedesco|inglês|alemão|francês|русском|английском|немецком|українській|англійській)\b"#,
        #"по-(?:русски|английски|немецки|французски|испански)|(?:українською|англійською|німецькою|російською)"#,
        #"на\s+(?:русском|английском|немецком|французском|українській|англійській)"#,
        #"στα\s+(?:ελληνικά|αγγλικά|γερμανικά|γαλλικά)"#,
        #"(?:日本語|英語|ドイツ語|フランス語|中国語|韓国語)で"#,
        #"(?:한국어|영어|독일어|일본어|중국어|프랑스어)로"#,
        #"用(?:中文|英文|英语|英語|德文|德语|德語|日文|日语|日語|法文|法语|法語|韩文|韓文|韩语|韓語|西班牙文|廣東話|粤语|粵語|國語|華語|繁體|簡體)"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// An answer about a picture without a "Yes" nobody asked for.
    ///
    /// With the note after the question, the smallest model opened almost
    /// every answer to "Was siehst du auf diesem Bild?" with "Ja, ich habe
    /// das Bild gesehen." - or put "Ja," in front of the description. For
    /// an open question (what, who, describe...) the empty sentence goes
    /// and a leading "Ja," is dropped; a yes-or-no question keeps its yes.
    /// Works on the text as it streams: while what has arrived could still
    /// become the empty sentence, nothing is shown yet.
    static func withoutStrayYes(_ answer: String, question: String) -> String {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let first = q.split(whereSeparator: { !$0.isLetter }).first.map(String.init),
              openQuestionWords.contains(first) else { return answer }
        let text = answer.trimmingCharacters(in: .whitespaces)
        if emptyOpeners.contains(where: { $0.hasPrefix(text) }) { return "" }
        if let opener = text.range(of: emptyOpenerPattern, options: [.regularExpression, .anchored]) {
            return String(text[opener.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for yes in ["Ja, ", "Yes, "] where text.hasPrefix(yes) {
            let rest = text.dropFirst(yes.count)
            guard let head = rest.first, head.isLetter else { return answer }
            return head.uppercased() + rest.dropFirst()
        }
        return answer
    }

    /// Sentences that say nothing but "yes, I saw it", as the model writes
    /// them most often: held back while one may still be arriving.
    private static let emptyOpeners = [
        "Ja, ich habe das Bild gesehen.", "Ja, ich habe auf dem Bild gesehen.", "Ja, ich sehe das Bild.",
        "Yes, I have seen the image.", "Yes, I have seen the picture.", "Yes, I can see the image.",
    ]

    /// Any such sentence once complete ("Ja, ich habe auf dem Bild gesehen.").
    private static let emptyOpenerPattern =
        #"(?:Ja|Yes),\s+(?:ich|I)\s+(?:habe|have|sehe|see|can\s+see|kann)\s+(?:(?:seen|gesehen)\s+)?(?:auf\s+)?(?:das|dem|the)\s+(?:Bild|image|picture)(?:\s+(?:gesehen|seen|sehen))?\s*[.!]"#

    /// First words of a question that cannot be answered with yes or no.
    private static let openQuestionWords: Set<String> = [
        "was", "wer", "wie", "wo", "wohin", "woher", "welche", "welcher", "welches", "warum", "wann",
        "beschreibe", "beschreib", "erkläre", "erzähl", "erzähle", "lies", "nenne", "zeig",
        "what", "who", "how", "where", "which", "why", "when", "describe", "explain", "tell", "read", "list",
    ]

    /// An answer the app gives itself, in place of the smallest models'
    /// own, or nil to let the model answer.
    ///
    /// Asked "Wer ist Jonas von Halden?", Qwen3.5 0.8B wrote a career,
    /// films and a birthday for a private person - every time, whatever
    /// the note in front of the question said, while the same model,
    /// asked separately, said plainly that it does not know him. So when
    /// it has said that (`personKnown == false`), the app answers that it
    /// does not know the person. The same for the app's own developer,
    /// whom it turned into a footballer: the app says who he is. Only for
    /// questions without a picture: a photo may show who someone is.
    ///
    /// "Who am I?" too: the model described itself instead. The app says
    /// what it knows about the user - what they say in the chat, and the
    /// facts they asked it to remember, listed.
    ///
    /// - Parameters:
    ///   - asksAboutUser: the question is about the user (see `PeopleGuard`,
    ///     which also counts questions naming the user's own name).
    ///   - userName: the name the user gave as their own, if any.
    static func fixedAnswer(
        for question: String,
        hasImage: Bool,
        personKnown: Bool?,
        appLanguage: AppLanguage,
        fallbackLanguage: AppLanguage = .english,
        rememberedFacts: [String] = [],
        asksAboutUser: Bool? = nil,
        userName: String? = nil
    ) -> String? {
        guard !hasImage else { return nil }
        let phrases = Phrases.for(replyLanguage(for: question, appLanguage: appLanguage) ?? fallbackLanguage)
        if asksAboutUser ?? asksWhoTheUserIs(question) {
            var answer = phrases.aboutUserAnswer
            if let userName { answer += " " + phrases.userNameIs(userName) }
            guard !rememberedFacts.isEmpty else { return answer }
            return answer + "\n\n" + phrases.rememberedIntro + "\n"
                + rememberedFacts.map { "- " + $0 }.joined(separator: "\n")
        }
        if mentionsDeveloper(question) {
            return asksWhoSomeoneIs(question) ? phrases.developerAnswer : nil
        }
        // Someone the model said it does not know, asked about in any form
        // ("Wer ist ...?", "Was macht ...?", "Ist er Schauspieler?").
        // A request for code is answered with the code (placeholders for
        // what the model does not know), not with "I don't know them".
        if personKnown == false, !asksForCode(question), asksWhoSomeoneIs(question) || isQuestionLike(question) {
            return phrases.dontKnowAnswer
        }
        return nil
    }

    // MARK: - Language

    /// The language to answer in: the one chosen in Settings, or with
    /// Automatic the language the message is clearly written in.
    ///
    /// Small models drift into English, above all with a picture attached:
    /// a German question about a photo was answered in English although the
    /// system prompt says "the same language the user writes to you".
    /// Nil when there is no clear answer (a one-word message, a number):
    /// the system prompt's rule stands.
    static func replyLanguage(for text: String, appLanguage: AppLanguage) -> AppLanguage? {
        if appLanguage != .automatic { return appLanguage }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = supported.map(\.0)
        recognizer.processString(trimmed)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
              confidence >= 0.6 else { return nil }
        // NaturalLanguage tells the script, not the language: Traditional
        // characters are Taiwan's Mandarin or Hong Kong's Cantonese.
        if language == .traditionalChinese {
            return AppLanguage.writtenInTraditionalCharacters(trimmed, deviceLanguage: uiLanguage(.automatic))
        }
        return supported.first { $0.0 == language }?.1
    }

    /// The language the app speaks to the user: the one chosen in Settings,
    /// or with Automatic the device's. For prompts the app writes itself
    /// (describe the surroundings, summaries), where there is no message
    /// of the user's to take the language from: "the same language the user
    /// writes to you" then meant the English of the app's own prompt, and a
    /// German phone described the room in English.
    static func uiLanguage(_ appLanguage: AppLanguage) -> AppLanguage {
        if appLanguage != .automatic { return appLanguage }
        return L10n.deviceLanguageCode.flatMap(RecordingSummarizer.language(forCode:)) ?? .english
    }

    /// The languages the app speaks, as NaturalLanguage names them.
    private static let supported: [(NLLanguage, AppLanguage)] = [
        (.english, .english), (.simplifiedChinese, .mandarin), (.traditionalChinese, .traditionalChinese),
        (.russian, .russian), (.ukrainian, .ukrainian), (.korean, .korean), (.japanese, .japanese),
        (.french, .french), (.german, .german), (.greek, .greek), (.italian, .italian),
        (.spanish, .spanish), (.portuguese, .portuguese),
    ]

    // MARK: - What the question is about

    /// Whether the message asks for code or a web page. Asked for one, the
    /// smallest model wrote pages of CSS that ran into the token limit, and
    /// image addresses it made up (a photo of the person on Wikimedia). With
    /// the note, in 12 test pages: no made-up addresses at all, and five
    /// complete pages where there had been one in eight.
    static func asksForCode(_ text: String) -> Bool {
        // "And what was the code for her front door?": a code that opens
        // something. Given the note about writing code with it, the
        // smallest model answered "I cannot provide code or generate a
        // physical object like a front door", with the door code in its
        // notes of the chat (`evals/RESULTS.md`, "Long chats").
        var lower = text.lowercased()
        for pattern in accessCodePatterns {
            lower = lower.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return codePatterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    /// Codes that open or identify something, in the app's languages:
    /// "door code", "the code for her front door", "Code für die
    /// Haustür", "code postal".
    private static let accessCodePatterns: [String] = [
        #"\b(?:door|gate|entry|entrance|access|alarm|safe|lock|locker|pin|zip|postal|post|promo|discount|voucher|coupon|area|country|dress|security|wi-?fi|qr|bar|garage|booking|confirmation)[ -]?codes?\b"#,
        #"\bcodes?\s+(?:for|to|of|on)\s+(?:(?:the|my|our|her|his|their|your|a|an|this|that)\s+)?(?:\w+\s+){0,2}(?:door|gate|safe|lock|locker|alarm|garage|entrance|wi-?fi|bike|bicycle|building|house|flat|apartment|box|suitcase|booking)s?\b"#,
        #"\b(?:tür|haustür|wohnungstür|tor|zugangs|alarm|tresor|pin|post|rabatt|gutschein|länder|dress|sicherheits|wlan|qr|bar|strich|buchungs)-?codes?\b"#,
        #"\bcodes?\s+(?:für|der|des|von|vom|zur|zum|an|am)\s+(?:(?:die|der|das|den|dem|ihre[rnm]?|seine[rnm]?|meine[rnm]?|unsere[rnm]?|eine[rnm]?)\s+)?(?:\w+\s+){0,2}(?:haustür|wohnungstür|tür|tor|tresor|schloss|alarmanlage|garage|eingang|wlan|schließfach|fahrrad|koffer|buchung)\w*"#,
        #"\bdigicode\b|\bcode\s+(?:de\s+|du\s+|d['’])?(?:la\s+|le\s+|l['’])?(?:porte|portail|entrée|alarme|coffre|postal|promo|wifi|immeuble)\b"#,
        #"\bcódigo\s+(?:de\s+|del\s+|do\s+|da\s+)?(?:la\s+|el\s+)?(?:puerta|portal|entrada|alarma|caja|postal|descuento|wifi|porta|portão|alarme|cofre|desconto)\b"#,
        #"\bcodice\s+(?:di\s+|del\s+|della\s+|d['’])?(?:porta|portone|cancello|ingresso|allarme|cassaforte|postale|sconto|fiscale|wifi)\b"#,
        #"\bкод\s+(?:от|для|від|двери|дверей|домофона|сейфа|замка)"#,
        #"(?:ドア|玄関|暗証|郵便|クーポン)の?コード|(?:문|현관|보안|우편|쿠폰)\s?코드|(?:门|門|大门|大門|邮政|郵政|优惠|優惠|验证|驗證)的?(?:代码|代碼)|(?:門|大門|鐵門)的?密碼|優惠碼|折扣碼|驗證碼|郵遞區號"#,
    ]

    /// Whether the message asks for a text of the model's own making: a
    /// description, a poem, a story, a joke, a name for something
    /// ("Describe a morning walk along the harbour", "Schreibe ein
    /// Gedicht über den Herbst").
    ///
    /// Such a request is not a question about the chat's documents or the
    /// user's notes unless it says so. Given them all the same, the 2B
    /// model wrote a price list's opening hours, the user's diet and the
    /// dog's fear of ferries into the walk, and with a document in front
    /// of the request answered that it could not describe one
    /// (`evals/RESULTS.md`, "Context discipline"). `TurnDocuments` leaves
    /// the documents out of such a turn, and `PromptBuilder` says in its
    /// note to leave the rest alone.
    ///
    /// The verbs that make something up count whatever follows; the ones
    /// that also ask for what is there ("write", "tell", "give") only
    /// with a thing to make: "Write a poem" is one, "Write down the
    /// opening hours" and "Tell me the price" are not.
    static func asksForNewText(_ text: String) -> Bool {
        !isLongOrPasted(text) && matches(text, newTextPatterns)
    }

    private static let newTextPatterns: [String] = [
        // English
        #"^\W*(?:please,?\s+|(?:can|could|would) you (?:please\s+)?)?(?:describe|imagine|invent|compose|make up|think up|come up with)\b"#,
        #"^\W*(?:please,?\s+|(?:can|could|would) you (?:please\s+)?)?(?:write|draft|tell|give|sing|create|make)\s+(?:me\s+|us\s+)?(?:a|an|another|some|one|two|three|\d+)\b[^.?!]*\b(?:poems?|haikus?|limericks?|stor(?:y|ies)|tales?|jokes?|riddles?|songs?|rhymes?|verses?|essays?|speech(?:es)?|toasts?|slogans?|names?|descriptions?|sonnets?|letters?|e-?mails?|messages?|notes?|paragraphs?|posts?|captions?|greetings?)\b"#,
        // German
        #"^\W*(?:bitte\s+)?(?:beschreib\w*|erfinde\w*|dichte\w*|stell\w* dir\b.{0,20}\bvor|denk\w* dir\b.{0,30}\baus)\b"#,
        #"^\W*(?:bitte\s+)?(?:schreib\w*|verfass\w*|erzähl\w*|gib|mach\w*|erstell\w*|entwirf)\s+(?:mir\s+|uns\s+)?(?:bitte\s+)?(?:noch\s+)?(?:ein\w*|zwei|drei|\d+)\b[^.?!]*(?:gedicht|haiku|limerick|geschichte|märchen|witz|rätsel|lied|reim|vers|aufsatz|rede|trinkspruch|slogan|name|beschreibung|brief|mail|nachricht|absatz|beitrag|gruß)"#,
        // French
        #"^\W*(?:s['’]il (?:te|vous) pla[iî]t,?\s+)?(?:d[ée]cri[st]\w*|imagine[zr]?|invente[zr]?|compose[zr]?)\b"#,
        #"^\W*(?:[ée]cri[st]\w*|r[ée]dige[zr]?|raconte[zr]?|donne[zr]?|fais|faites)(?:-(?:moi|nous))?\s+(?:une?|des|deux|trois|\d+)\b[^.?!]*(?:po[èe]me|ha[ïi]ku|histoire|conte|blague|devinette|chanson|discours|slogan|nom|description|lettre|e-?mail|message|paragraphe)"#,
        // Spanish
        #"^\W*(?:por favor,?\s+)?(?:describ[ea]\w*|imagina\w*|inventa\w*|comp[óo]n\w*)\b"#,
        #"^\W*(?:por favor,?\s+)?(?:escr[ií]b[ea]\w*|redacta\w*|cu[ée]nta\w*|dame|haz\w*)\s+(?:una?|unos|unas|dos|tres|\d+)\b[^.?!]*(?:poema|haiku|historia|cuento|chiste|adivinanza|canci[óo]n|discurso|eslogan|nombre|descripci[óo]n|carta|correo|mensaje|p[áa]rrafo)"#,
        // Italian
        #"^\W*(?:per favore,?\s+)?(?:descriv[ia]\w*|immagina\w*|inventa\w*|componi\w*)\b"#,
        #"^\W*(?:per favore,?\s+)?(?:scrivi\w*|racconta\w*|dammi|fammi|fai)\s+(?:un[ao']?|due|tre|\d+)\s*[^.?!]*(?:poesia|haiku|storia|favola|barzelletta|indovinello|canzone|discorso|slogan|nome|descrizione|lettera|e-?mail|messaggio|paragrafo)"#,
        // Portuguese
        #"^\W*(?:por favor,?\s+)?(?:descrev[ea]\w*|imagin[ea]\w*|invent[ea]\w*|componha\w*)\b"#,
        #"^\W*(?:por favor,?\s+)?(?:me\s+)?(?:escrev[ea]\w*|redija\w*|cont[ea]\w*|d[êe]\w*|fa[çz]a?\w*)(?:-me)?\s+(?:uma?|uns|umas|dois|duas|tr[êe]s|\d+)\b[^.?!]*(?:poema|haicai|haiku|hist[óo]ria|conto|piada|charada|adivinha|can[çc][ãa]o|m[úu]sica|discurso|slogan|nome|descri[çc][ãa]o|carta|e-?mail|mensagem|par[áa]grafo)"#,
        // Russian, Ukrainian
        #"^\W*(?:пожалуйста,?\s+|будь ласка,?\s+)?(?:опиши\w*|опишіть|придумай\w*|сочини\w*|представь\w*|вигадай\w*|уяви\w*)"#,
        #"^\W*(?:пожалуйста,?\s+|будь ласка,?\s+)?(?:напиши\w*|напишіть|расскажи\w*|розкажи\w*|розкажіть|составь\w*|склади\w*|складіть)\s[^.?!]*(?:стих\w*|вірш\w*|хайку|лимерик\w*|рассказ\w*|оповідан\w*|истори\w*|історі\w*|сказк\w*|казк\w*|шутк\w*|жарт\w*|анекдот\w*|загадк\w*|песн\w*|пісн\w*|речь|промов\w*|тост\w*|слоган\w*|назван\w*|назв\w*|описан\w*|опис\w*|письм\w*|лист\w*|сообщен\w*|повідомлен\w*|абзац\w*)"#,
        // Greek
        #"^\W*(?:παρακαλώ,?\s+)?(?:περίγραψ\w*|περιγράψ\w*|φαντάσου|φανταστείτε|επινόησ\w*|σύνθεσ\w*)"#,
        #"^\W*(?:παρακαλώ,?\s+)?(?:γράψ\w*|πες|πείτε|δώσ\w*|φτιάξ\w*)\s[^.?!;]*(?:ποίημα|χαϊκού|ιστορία|παραμύθι|ανέκδοτο|αστείο|αίνιγμα|τραγούδι|ομιλία|σλόγκαν|όνομα|περιγραφή|γράμμα|μήνυμα|παράγραφο)"#,
        // Japanese, Korean
        #"(?:描写|想像)して|(?:詩|俳句|物語|お話|童話|小説|ジョーク|なぞなぞ|歌|スピーチ|手紙|メール|名前)を?(?:書いて|作って|考えて|聞かせて)"#,
        #"묘사해|상상해|(?:시|하이쿠|이야기|동화|소설|농담|수수께끼|노래|연설|편지|메일|이름)(?:를|을)?\s*(?:써|지어|만들어|들려)"#,
        // Chinese, Cantonese
        #"^\W*(?:请|請|麻煩|麻烦)?(?:描写|描寫|描述|想象|想像|创作|創作|编一|編一)"#,
        #"[写寫作讲講说說][一首篇个個封段则則幾几两兩三][^。？！?!]*(?:诗|詩|俳句|故事|童话|童話|小说|小說|笑话|笑話|谜语|謎語|歌|演讲|演講|信|邮件|郵件|名字|段落)"#,
    ]

    /// Whether the message asks for a file: "exportiere ihn als PDF", "save
    /// it as a PDF". The model can't make one; asked to, the smallest model
    /// wrote a "Python App Generator" that would "export itself as a PDF and
    /// an .app" and called it complete. The app says where the export is.
    static func asksToExportFile(_ text: String) -> Bool {
        // "damit ich den Zeilenumbruch beim PDF-Export prüfen kann" names
        // the export, it does not ask the model for one: told it can't make
        // files, the smallest model wrote "Es ist so programmiert, dass es
        // sich nicht als PDF exportiert" into the program's comments.
        let lower = text.lowercased().replacingOccurrences(
            of: #"\b(beim|bei|im|zum|vom|den|dem|des|der|the|for|of|my|your|mein\w*|dein\w*|ihr\w*)\s+pdf[- ]?(export\w*|ausgabe)"#,
            with: " ", options: .regularExpression)
        // A program that saves its data "in einer JSON-Datei" is not a file
        // asked of the model; only a PDF of the answer is.
        if asksForCode(text), !lower.contains("pdf") { return false }
        let asPDF = lower.range(of: #"\b(als|as|in|into|to|en|como|come|em|в|у|ως|σε)\s+(eine?\s+|an?\s+|un\s+|una\s+|um\s+)?(pdf|pdf-datei|datei|file|fichier|archivo|arquivo)\b"#,
                                options: .regularExpression) != nil
        let verb = lower.range(of: #"export|speicher|sicher|save|download|herunterlad|ausgeb|umwandel|convert|enregistr|guard|salva|salv|сохран|экспорт|збереж|експорт|αποθήκευσ|εξαγ"#,
                               options: .regularExpression) != nil
        if asPDF, verb { return true }
        if lower.range(of: #"\bexport\w*\b.{0,40}\bpdf\b|\bpdf\b.{0,10}(export\w*)"#, options: .regularExpression) != nil { return true }
        return text.range(of: #"(?i)pdf.{0,10}(保存|書き出|저장|내보내|导出|匯出|輸出|儲存|另存|存成)|(保存|导出|匯出|輸出|儲存|另存|存成|轉成|書き出|저장|내보내).{0,10}pdf"#,
                          options: .regularExpression) != nil
    }

    static let exportNotes: [AppLanguage: String] = [
        .english: "Note from the app: the language model can't create or export files. To save this chat as a PDF, use ⋯ at the top right > “Export as PDF”.",
        .german: "Hinweis der App: Das Sprachmodell kann keine Dateien erstellen oder exportieren. Als PDF sichern kannst du diesen Chat über ⋯ oben rechts > „Als PDF exportieren“.",
        .french: "Remarque de l'app : le modèle de langage ne peut ni créer ni exporter de fichiers. Pour enregistrer cette conversation en PDF, utilise ⋯ en haut à droite > « Exporter en PDF ».",
        .spanish: "Nota de la app: el modelo de lenguaje no puede crear ni exportar archivos. Para guardar este chat como PDF, usa ⋯ arriba a la derecha > «Exportar como PDF».",
        .italian: "Nota dell'app: il modello linguistico non può creare né esportare file. Per salvare questa chat come PDF, usa ⋯ in alto a destra > «Esporta come PDF».",
        .portuguese: "Nota do app: o modelo de linguagem não consegue criar nem exportar arquivos. Para salvar este chat como PDF, use ⋯ no canto superior direito > “Exportar como PDF”.",
        .russian: "Примечание приложения: языковая модель не может создавать или экспортировать файлы. Чтобы сохранить этот чат в PDF, нажми ⋯ вверху справа > «Экспортировать в PDF».",
        .ukrainian: "Примітка застосунку: мовна модель не може створювати чи експортувати файли. Щоб зберегти цей чат як PDF, натисни ⋯ угорі праворуч > «Експортувати як PDF».",
        .greek: "Σημείωση της εφαρμογής: το γλωσσικό μοντέλο δεν μπορεί να δημιουργήσει ή να εξαγάγει αρχεία. Για να αποθηκεύσεις αυτή τη συνομιλία ως PDF, πάτησε ⋯ πάνω δεξιά > «Εξαγωγή ως PDF».",
        .japanese: "アプリからの注意：言語モデルはファイルを作成したり書き出したりできません。このチャットを PDF として保存するには、右上の ⋯ ＞「PDFで書き出す」を使ってください。",
        .korean: "앱 안내: 언어 모델은 파일을 만들거나 내보낼 수 없습니다. 이 채팅을 PDF로 저장하려면 오른쪽 위의 ⋯ > ‘PDF로 내보내기’를 사용하세요.",
        .mandarin: "应用提示：语言模型无法创建或导出文件。要把这个聊天保存为 PDF，请点右上角的 ⋯ >「导出为 PDF」。",
        .traditionalChinese: "App 的提醒：語言模型無法建立或匯出檔案。要把這個聊天存成 PDF，請使用右上角的 ⋯ >「匯出為 PDF」。",
        .cantonese: "App 提示：語言模型冇辦法建立或者匯出檔案。想將呢個對話儲存做 PDF，請撳右上角嘅 ⋯ >「匯出做 PDF」。",
    ]

    /// Whether a request for code is for a web page, where pictures, links
    /// and a copyright year come up.
    static func asksForWebPage(_ text: String) -> Bool {
        text.lowercased().range(of: webPagePattern, options: .regularExpression) != nil
    }

    private static let webPagePattern =
        #"html|\bcss\b|internetseite|webseite|website|homepage|web ?page|landing ?page|page web|site web|site internet|sitio web|página web|pagina web|sito web|sito internet|\bsite\b|сайт|веб-?страниц|веб-?сторінк|ιστοσελίδα|ιστότοπο|ウェブ|ホームページ|サイト|웹페이지|웹사이트|홈페이지|网页|網頁|网站|網站"#

    /// Whether `question` asks for new code while code is already in the
    /// chat, without referring back to it. Asked for a To-do app right after
    /// a short program in the chat, the smallest model wrote that program
    /// again in 8 answers of 12, and a calculator after a guessing game came
    /// back as the guessing game in 6 of 12; told to write new code, it
    /// copied more. Such a request is answered without the earlier messages.
    /// "Füge eine Löschfunktion hinzu", "Ändere den Code", "diesen Code",
    /// "oben", "auch", "jetzt" keep the chat.
    static func asksForNewCode(_ question: String, earlierAnswers: [String]) -> Bool {
        guard asksForCode(question),
              earlierAnswers.suffix(3).contains(where: { !codeBlocks(in: $0).isEmpty }) else { return false }
        // "Achte darauf, dass alle Funktionen zusammenpassen" and "damit ich
        // den Zeilenumbruch prüfen kann" point at nothing earlier. Read as
        // pointing back, they kept a long program in the chat, and the next
        // "vollständiges Programm" came back as that program, cut where the
        // chat history cut it, in the middle of a word.
        let own = question.replacingOccurrences(of: notPointingBack, with: " ",
                                                options: [.regularExpression, .caseInsensitive])
        return !matches(own, referBackPatterns)
    }

    /// Phrases with "darauf" or "damit" that ask for care or give a
    /// purpose, and refer to nothing earlier.
    private static let notPointingBack =
        #"\b(achte|achtet|achten|achten sie|acht|pass|passt|passen sie)\s+(bitte\s+)?darauf\b|\bdarauf\s+(achten|aufpassen)\b|\bdamit\s+(ich|du|er|sie|es|wir|ihr|man|der|die|das|alle|jede[rs]?|keine?|nichts)\b|\bsodass\b|\bso dass\b"#

    private static let referBackPatterns: [String] = [
        // German: pointing back, and edits named first.
        #"\b(dies(en|es|e|er|em)?|obig\w*|vorherig\w*|letzt\w*|gleich\w*|selb\w*|oben|vorhin|davor|vorher|dazu|daran|darin|damit|darauf|daraus|stattdessen|nochmal|noch mal|noch einmal|auch|ebenfalls|jetzt|nun|weiter)\b"#,
        #"^\s*(bitte\s+)?((kannst|könntest) du( mir)?\s+)?(änder|erweiter|ergänz|füg|verbesser|korrigier|optimier|erklär|kommentier|übersetz|repar|beheb|pass|bau|mach|schreib \w+ um)"#,
        #"\b(den|das|dein|deinen|mein|meinen|deine|meine) (code|programm|skript|script|spiel|beispiel|funktion|klasse|app)\b(?!\s+für)"#,
        // English
        #"\b(this|that|these|those|it|above|previous|earlier|last|same|instead|again|also|too|now|further)\b"#,
        #"^\s*(please\s+)?((can|could) you\s+)?(change|modify|extend|add|improve|fix|correct|optimi[sz]e|explain|comment|translate|rewrite|adapt|refactor|convert|make it)\b"#,
        #"\b(the|your|my) (code|program|script|game|example|function|class|app)\b(?!\s+for)"#,
        // French, Spanish, Italian, Portuguese
        #"\b(ce|cet|cette|ces|ci-dessus|précédent\w*|même|aussi|maintenant|encore|este|esta|esto|ese|esa|anterior|mismo|también|ahora|questo|questa|quello|quella|precedente|stesso|anche|adesso|isso|isto|esse|essa|também|agora)\b"#,
        #"^\s*(modifi|ajout|amélior|corrig|expliqu|tradui|adapt|cambi|añad|mejor|explic|traduc|aggiung|miglior|corregg|spieg|tradu|adatt|mud|adicion|melhor|corrij|expliq|traduz)"#,
        // Russian, Ukrainian, Greek, Japanese, Korean, Chinese
        #"(этот|эту|это|этого|выше|предыдущ|тот же|тоже|теперь|измени|добав|улучш|исправ|объясн|переведи|цей|цю|це |вище|попередн|теж|тепер|зміни|додай|покращ|виправ|поясни|переклади|αυτό|αυτόν|αυτή|παραπάνω|προηγούμεν|επίσης|τώρα|άλλαξε|πρόσθεσε|βελτίωσε|διόρθωσε|εξήγησε|この|その|上の|さっきの|前の|同じ|変更|追加|改善|修正|説明|翻訳|위의|이전|같은|바꿔|추가|개선|수정|설명|번역|这个|這個|那个|那個|上面|之前|同样|同樣|现在|現在|修改|更改|添加|新增|加入|加上|增加|改进|改進|改善|修正|解释|解釋|翻译|翻譯|刚才|剛才|剛剛|前面)"#,
    ]

    /// Requests for code or a web page. The note that goes with them is
    /// worded "if you write code", so a stray match costs nothing.
    private static let codePatterns: [String] = [
        #"\bcode\b"#, #"\bhtml\b"#, #"\bcss\b"#, #"\bjavascript\b"#, #"\bpython\b"#, #"\bsql\b"#, #"\bscript\b"#,
        #"\bweb ?(page|site)s?\b"#, #"\bweb-?seite"#, #"\binternet-?seite"#, #"\binternetauftritt"#,
        #"\blanding ?page"#, #"\bpage web\b"#, #"\bhomepage"#, #"\bprogramm"#, #"\bprogram\b"#,
        #"ウェブサイト"#, #"웹 ?사이트"#, #"网站"#, #"網站"#,
        #"\bcódigo\b"#, #"\bcodice\b"#, #"\bsite (web|internet)\b"#, #"\bsitio web\b"#, #"\bpágina web\b"#,
        #"\bpagina web\b"#, #"\bкод\b"#, #"\bсайт"#, #"\bвеб-?сторінк"#, #"\bκώδικ"#, #"\bιστοσελίδ"#,
        #"コード"#, #"ウェブページ"#, #"코드"#, #"웹 ?페이지"#, #"代码"#, #"代碼"#, #"网页"#, #"網頁"#,
        // Taiwan says 程式碼 for code and 寫程式 for programming.
        #"程式碼"#, #"寫(?:一個|一支|個|支)?(?:小)?程式"#,
    ]

    /// Whether the message asks about the date, the time or the day.
    ///
    /// Only then is the clock added. Without it the smallest model made a
    /// time up ("Es ist 19:00 Uhr" at 11:11); with a date and time under
    /// every message it mixed those numbers into sums.
    static func asksAboutDateOrTime(_ text: String) -> Bool {
        // "On which date do we arrive?": a date of the user's own, which
        // the chat knows or does not. With today's date in front of it
        // the smallest model answered "We arrive on December 21, 2026",
        // the day the question was asked, with "arrive on 9 May" in its
        // notes of the chat (`evals/RESULTS.md`, "Long chats").
        if matches(text, ownDatePatterns), !matches(text, nowPatterns) { return false }
        return matches(text, datePatterns)
    }

    /// "Which date/day ... we/I/my/our": the date of something of the
    /// user's.
    private static let ownDatePatterns: [String] = [
        #"\b(?:what|which)\s+(?:date|day)\b[^?]*\b(?:we|i|my|our)\b"#, #"\b(?:date|day)\s+(?:of|for)\s+(?:my|our)\b"#,
        #"\bwelche[mnrs]?\s+(?:tag|datum)\b[^?]*\b(?:wir|ich|mein\w*|unser\w*)\b"#,
        #"\bquel(?:le)?\s+(?:jour|date)\b[^?]*\b(?:nous|je|mon|ma|mes|notre|nos)\b"#,
        #"\bqué\s+(?:día|fecha)\b[^?]*\b(?:nosotros|mi|mis|nuestr\w+|\w+amos|\w+emos|\w+imos)\b"#,
        #"\bche\s+(?:giorno|data)\b[^?]*\b(?:noi|mio|mia|nostr\w+|\w+iamo)\b"#,
        #"\bque\s+(?:dia|data)\b[^?]*\b(?:nós|meu|minha|noss\w+|\w+amos|\w+emos)\b"#,
    ]

    /// Words that do need the clock, whatever else the message says.
    private static let nowPatterns: [String] = [
        #"\b(?:today|tonight|tomorrow|yesterday|now|heute|morgen|gestern|jetzt|aujourd['’]hui|demain|maintenant|hoy|mañana|ayer|ahora|oggi|domani|ieri|adesso|hoje|amanhã|ontem|agora)\b"#,
        #"\b(?:how many days|days (?:until|till|to|left)|how long until|wie viele tage|tage (?:bis|noch)|combien de jours|cuántos días|quanti giorni|quantos dias)\b"#,
    ]

    /// Whether the message asks what the weather is or will be - today,
    /// tomorrow, this weekend, right now - rather than about weather in
    /// general ("What should I wear when it is sunny?").
    static func asksAboutLiveWeather(_ text: String) -> Bool {
        matches(text, weatherPatterns)
    }

    private static let weatherPatterns: [String] = [
        #"\bwetter\b.*\b(heute|morgen|jetzt|gerade|wochenende|nächste[nrs]? woche|übermorgen)\b"#,
        #"\b(heute|morgen|jetzt|übermorgen|wochenende)\b.*\bwetter\b"#,
        #"\bwie (wird|ist) das wetter\b"#, #"\bwettervorhersage\b"#, #"\bregnet es\b"#,
        #"\bwird es (heute |morgen )?(regnen|schneien|gewittern|warm|kalt|sonnig)\b"#,
        #"\bwie (warm|kalt) (ist|wird) es\b"#,
        #"\bweather\b.*\b(today|tomorrow|now|tonight|this week(end)?|next week(end)?)\b"#,
        #"\b(what|how)['’]?s the weather\b"#, #"\b(what|how) is the weather\b"#, #"\bweather forecast\b"#,
        #"\bwill it (rain|snow)\b"#, #"\bis it (raining|going to rain|going to snow)\b"#,
        #"\bmétéo\b"#, #"\bquel temps (fait-il|fera-t-il|va-t-il faire)\b"#, #"\bva-t-il pleuvoir\b"#,
        #"\bqué tiempo (hace|hará|va a hacer)\b"#, #"\bel tiempo (hoy|mañana|para)\b"#, #"\bva a llover\b"#, #"\bpronóstico del tiempo\b"#,
        #"\bche tempo fa\b"#, #"\bche tempo farà\b"#, #"\bmeteo\b"#, #"\bpioverà\b"#, #"\btempo (oggi|domani)\b"#,
        #"\bprevisão do tempo\b"#, #"\bcomo (está|vai estar|estará) o tempo\b"#, #"\bvai chover\b"#, #"\bque tempo (faz|vai fazer)\b"#,
        #"погод[аеуы]"#, #"будет (ли )?дожд"#, #"чи буде дощ"#, #"καιρ[όο]ς"#, #"θα βρέξει"#,
        "天気", "天候", "雨が降", "날씨", "비가 올", "天气", "天氣", "会下雨", "會下雨", "氣象", "气象",
    ]

    /// Whether the message asks who someone is ("Wer ist ...?", "Tell me
    /// about ..."). The smallest model invented a career, films and a
    /// birthday for a private person; a reminder right at the question
    /// made it say it does not know them, and well-known people were still
    /// answered.
    static func asksWhoSomeoneIs(_ text: String) -> Bool {
        (matches(text, personPatterns) || isJustAName(text)) && !asksWhoTheUserIs(text)
    }

    /// A message that is nothing but a name ("Jonas von Halden",
    /// "Albert Einstein?"): to a chat model that reads as "tell me about
    /// this person", and the smallest one wrote a career for it. Greetings
    /// and thanks with a name in them are not ("Hallo Jonas").
    static func isJustAName(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "?!.…？！。")))
        var tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        // "Info über ..." with the first word lost to the microphone
        // arrives as "über ...": still nothing but a name.
        if let first = tokens.first, leadingAboutWords.contains(first.lowercased()) {
            tokens.removeFirst()
        }
        guard (2...5).contains(tokens.count) else { return false }
        var capitalized = 0
        for token in tokens {
            let lower = token.lowercased()
            if nameStopWords.contains(lower.trimmingCharacters(in: .punctuationCharacters)) { return false }
            if nameParticles.contains(lower) { continue }
            guard let first = token.first, first.isUppercase,
                  token.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" || $0 == "." }) else { return false }
            capitalized += 1
        }
        return capitalized >= 2
    }

    /// "About" opening a message, in the app's languages that capitalize names.
    private static let leadingAboutWords: Set<String> = [
        "über", "about", "sur", "sobre", "su", "о", "об", "про", "για",
    ]

    static let nameParticles: Set<String> = [
        "von", "van", "vom", "de", "der", "den", "del", "della", "di", "da", "du", "dos", "das",
        "zu", "la", "le", "bin", "ibn", "al", "el", "ten", "ter", "y", "e",
    ]

    /// Words that make a short capitalized message a greeting, thanks or a
    /// wish rather than a name, in the app's languages that capitalize.
    private static let nameStopWords: Set<String> = [
        "hallo", "hello", "hi", "hey", "servus", "moin", "guten", "gute", "morgen", "tag", "abend", "nacht",
        "danke", "dank", "vielen", "thanks", "thank", "ok", "okay", "bitte", "please", "ja", "nein", "yes", "no",
        "frohe", "fröhliche", "happy", "merry", "schönen", "schöne", "liebe", "lieber", "dear", "sehr", "geehrte",
        "geehrter", "good", "morning", "evening", "night", "bonjour", "bonsoir", "merci", "salut", "hola",
        "gracias", "buenos", "buenas", "ciao", "grazie", "buongiorno", "olá", "ola", "obrigado", "obrigada",
        "bom", "boa", "привет", "спасибо", "здравствуйте", "привіт", "дякую", "γεια", "ευχαριστώ",
        "test", "testing", "weiter", "continue", "stop", "ende",
    ]

    /// Whether the message asks who the user is, or what the app knows
    /// about them. The smallest model answered "Wer bin ich?" by
    /// describing itself, every time, even after the user had said who
    /// they are.
    static func asksWhoTheUserIs(_ text: String) -> Bool {
        matches(text, selfPatterns)
    }

    /// Whether the message asks for something - a question, or "tell me",
    /// "describe" - rather than stating something.
    static func isQuestionLike(_ text: String) -> Bool {
        if text.contains("?") || text.contains("？") || text.contains("¿") || text.contains(";") { return true }
        return matches(text, requestPatterns)
    }

    /// Whether the message refers to someone already mentioned ("Ist er
    /// ein Schauspieler?", "Tell me more about her").
    static func refersBackToSomeone(_ text: String) -> Bool {
        matches(text, pronounPatterns)
    }

    /// Whether the message asks where the last answer came from, or
    /// doubts it ("Woher hast du diese Informationen?", "Bist du sicher?",
    /// "Das stimmt nicht"). Asked that after a page about someone it did
    /// not know, the smallest model said it had used public sources, then
    /// that it has no internet, and wrote the same made-up life again.
    static func asksAboutSources(_ text: String) -> Bool {
        matches(text, sourcePatterns)
    }

    private static let sourcePatterns: [String] = [
        #"\bwoher\b"#, #"\bquellen\b"#, #"\b(welche|deine|die|eine|keine|der|ohne) quelle\b"#,
        #"\bbist du (dir )?(da )?(wirklich |ganz )?sicher\b"#, #"\bstimmt das( wirklich| denn| auch)?\b"#,
        #"\bstimmt (doch |so |das )?(gar |überhaupt )?nicht\b"#, #"\bist das (wirklich |auch )?(wahr|richtig|korrekt)\b"#,
        #"\bdas ist (doch |aber |alles )?(falsch|erfunden|ausgedacht|gelogen)\b"#,
        #"\bhast du (das|dir das|es) (erfunden|ausgedacht)\b"#, #"\b(nach|über)prüf"#,
        #"\bwhere did you (get|find|read|learn)\b"#, #"\bhow do you know\b"#, #"\bsources?\b"#,
        #"\bare you (really |completely )?sure\b"#, #"\bis (that|this|it) (really )?(true|right|correct)\b"#,
        #"\b(that|this|it)['’]?s? (is )?(not true|wrong|made up)\b"#, #"\bdid you make (that|this|it) up\b"#,
        #"\bd['’]où\b"#, #"\b(es-tu|tu es|êtes-vous) (vraiment )?sûre?s?\b"#, #"\bc['’]est (vraiment )?vrai\b"#,
        #"\bde dónde\b"#, #"\bfuentes?\b"#, #"\bestás segur[oa]\b"#, #"\bes (eso )?verdad\b"#,
        #"\bda dove\b"#, #"\bfonti\b"#, #"\bsei (davvero )?sicur[oa]\b"#, #"\bè vero\b"#,
        #"\bde onde\b"#, #"\bfontes\b"#, #"\b(tem|tens) certeza\b"#, #"\bé verdade\b"#,
        #"\bоткуда\b"#, #"\bисточник"#, #"\bты уверен"#, #"\bэто правда\b"#,
        #"\bзвідки\b"#, #"\bджерел"#, #"\bти впевнен"#, #"\bце правда\b"#,
        "από πού", "πηγές", "πηγή σου", "είσαι σίγουρ", "είναι αλήθεια",
        "情報源", "出典", "どこで知", "どこから", "本当ですか", "確かですか",
        "출처", "어디서 알", "어디서 찾", "확실해", "확실한가요", "확실합니까", "사실이야", "사실인가요", "정말이야",
        "来源", "來源", "从哪", "從哪", "你确定", "你確定", "真的吗", "真的嗎", "真係咩", "出处", "出處", "你怎么知道", "你怎麼知道",
    ]

    /// Whether the message, sent with a picture, asks what is in it or to
    /// describe it ("Was ist auf diesem Bild?", "Beschreibe das Bild.",
    /// "What do you see?"), rather than a question about something in it
    /// ("Was steht auf dem Schild?", "Wie viele Birnen sind es?").
    static func asksToDescribePicture(_ text: String) -> Bool {
        matches(text, describePicturePatterns)
    }

    /// "Kannst du mir etwas über diese App erzählen?", "Was weißt du
    /// darüber?", "Tell me more about it": about what a picture shows.
    static func asksAboutPictureSubject(_ text: String) -> Bool {
        matches(text, pictureSubjectPatterns)
    }

    private static let pictureSubjectPatterns: [String] = [
        #"\b(erzähl|erzähle|sag|berichte)\w*\b.*\b(über|davon|darüber|dazu|mehr)\b"#,
        #"\bwas (kannst|weißt) du\b.*\b(über|davon|darüber|dazu|erzählen|sagen)\b"#,
        #"\b(diese[rnms]?|das|dem|den) (app|produkt|programm|anwendung|spiel|buch|film|marke|firma|unternehmen)\b"#,
        #"\btell me\b.*\babout\b"#, #"\bwhat (can|do) you (tell|know|say)\b.*\babout\b"#, #"\bmore about\b"#,
        #"\b(this|that|the) (app|product|program|game|book|film|movie|brand|company)\b"#,
        #"\bparle[- ]moi\b"#, #"\b(cette|cet|ce) (app|application|produit)\b"#,
        #"\bháblame\b"#, #"\b(esta|este) (app|aplicación|producto)\b"#,
        #"\bparlami\b"#, #"\b(questa|questo) (app|applicazione|prodotto)\b"#,
        #"\bme (fale|conte)\b"#, #"\b(este|esta|esse|essa) (app|aplicativo|produto)\b"#,
        #"расскажи"#, #"(это|этом|этого) (приложени|продукт)"#, #"розкажи"#, #"(цей|цього|цьому|цій) (застосун|продукт)"#,
        #"πες μου"#, #"(αυτή την|αυτό το) (εφαρμογή|προϊόν)"#,
        "について教えて", "このアプリ", "この製品", "에 대해 알려", "이 앱", "이 제품", "介绍一下", "介紹一下", "这个应用", "這個應用", "这个产品", "這個產品", "呢個 app", "呢個產品",
        // Lowercase, as `matches` compares: "這個 App" arrives as "這個 app".
        "这个 ?app", "這個 ?app", "跟我说说", "跟我說說", "多说一点", "多說一點",
    ]

    private static let describePicturePatterns: [String] = [
        #"\bbeschreib"#, #"\bwas (ist|siehst du|sieht man|zeigt|erkennst du)\b.*\b(bild|foto|abbildung|grafik|screenshot|bildschirmfoto)"#,
        #"^\s*was (ist|siehst du|sieht man) (das|hier|da|darauf|drauf)\b"#, #"\bwas siehst du\b"#, #"\bwas zeigt (das|dieses|es)\b"#,
        #"\bdescribe\b"#, #"\bwhat(['’]s| is| do you see| can you see| does)\b.*\b(picture|image|photo)"#,
        #"^\s*what(['’]s| is) (this|that|here)\b"#, #"\bwhat do you see\b"#,
        #"\bdécri"#, #"qu['’]est-ce (que c['’]est|qu['’]il y a)"#, #"\bque vois-tu\b"#, #"\bqu['’]y a-t-il sur\b"#,
        #"\bdescrib"#, #"\bqué (hay|ves|es esto|muestra)\b"#,
        #"\bdescriv"#, #"\bcosa (c['’]è|vedi|mostra)\b"#,
        #"\bdescrev"#, #"\bo que (há|tem|você vê|vês|mostra)\b"#,
        #"\bопиши"#, #"\bчто (на|изображено|ты видишь)"#, #"\bщо (на|зображено|ти бачиш)"#,
        "περίγραψε", "τι βλέπεις", "τι δείχνει", "説明して", "何が写って", "何が見え", "설명해", "무엇이 보", "뭐가 보",
        "描述", "图片里有什么", "圖片裡有什麼", "圖入面有咩", "你看到什么", "你看到什麼",
        "圖片中有什麼", "图片中有什么", "照片裡有什麼", "照片里有什么", "照片中有什麼", "這張圖裡有什麼",
        // Alone, as "What is this?" is: "這是什麼意思" asks about a word.
        #"^\s*(?:這|这)是(?:什麼|什么)[?？]?\s*$"#,
    ]

    /// Whether the message asks for an attached document's text as it is
    /// ("Sag mir, was da als reiner Text steht", "show me the full text"),
    /// not for something done with it: a summary or a translation of "the
    /// whole text" is still the model's job. Asked for the plain text of a
    /// PDF, the smallest model summarised it again and then repeated two
    /// made-up sections until it was cut off; the app has the text itself.
    static func asksForDocumentText(_ text: String) -> Bool {
        guard !matches(text, documentTaskPatterns) else { return false }
        return matches(text, documentTextPatterns)
    }

    /// Narrow on purpose: "the whole text" alone is as often "what is the
    /// whole text about?" - so a word for "plain text", "word for word", or
    /// "show me the text" with nothing after it.
    private static let documentTextPatterns: [String] = [
        // German
        #"\b(reine[nmrs]?|nackte[nmrs]?|blanke[nmrs]?|unformatierte[nmrs]?) text\b"#,
        #"\bwortwörtlich\b"#, #"\bwort für wort\b"#, #"\bvolltext\b"#,
        #"\b(zeig|gib|kopier)\w*( mir)?( bitte)?( mal)? (den|das) ((ganzen?|kompletten?|vollständigen?|gesamten?|reinen?) )?text( (des|der|aus dem|aus der|vom|im|in dem|in der) (dokuments?|datei|pdf|seite|anhangs?))?(,? bitte)?\s*[?.!]*\s*$"#,
        #"\btext (ausgeben|anzeigen|wiedergeben)\s*[?.!]*\s*$"#,
        #"\bwas steht (da|dort|darin|drin)( genau| eigentlich| wörtlich)?( drin)?\s*[?.!]*\s*$"#,
        #"\bwas steht (im|in dem|in der) (dokument|datei|pdf|anhang)\s*[?.!]*\s*$"#,
        // English
        #"\b(plain|raw) text\b"#, #"\bverbatim\b"#, #"\bword for word\b"#,
        #"\b(show|give|copy|extract|print|paste)( me)?( out)? the (full |whole |entire |complete |exact |original )?text( of (it|the document|the file|the pdf|this))?(,? please)?\s*[?.!]*\s*$"#,
        #"\bwhat does (it|the document|the file|the pdf|this) say\s*[?.!]*\s*$"#,
        // French
        #"\btexte brut\b"#, #"\bmot (à|pour) mot\b"#,
        #"\bmontre[- ]moi (tout )?le texte( (intégral|complet))?\s*[?.!]*\s*$"#,
        #"\bque dit (le|ce) (document|fichier|texte)\s*[?.!]*\s*$"#,
        // Spanish
        #"\btexto plano\b"#, #"\bpalabra por palabra\b"#,
        #"\bmuéstrame (todo )?el texto( completo)?\s*[?.!]*\s*$"#,
        #"\bqué dice (el|este) (documento|archivo|texto)\s*[?.!]*\s*$"#,
        // Italian
        #"\btesto semplice\b"#, #"\bparola per parola\b"#,
        #"\bmostrami (tutto )?il testo( completo)?\s*[?.!]*\s*$"#,
        #"\bcosa dice (il|questo) (documento|file|testo)\s*[?.!]*\s*$"#,
        // Portuguese
        #"\btexto simples\b"#, #"\bpalavra por palavra\b"#,
        #"\b(mostr[ae]-me|me mostr[ae]) (todo )?o texto( completo)?\s*[?.!]*\s*$"#,
        #"\bo que diz (o|este) (documento|arquivo|texto)\s*[?.!]*\s*$"#,
        // Russian, Ukrainian
        #"\bдословно\b"#, #"\bпокажи (весь |полный )?текст\s*[?.!]*\s*$"#, #"\bчто (там )?написано\s*[?.!]*\s*$"#,
        #"\bдослівно\b"#, #"\bпокажи (весь |повний )?текст\s*[?.!]*\s*$"#, #"\bщо (там )?написано\s*[?.!]*\s*$"#,
        // Greek
        "αυτολεξεί", #"δείξε μου (όλο )?το κείμενο\s*[;?.!]*\s*$"#, #"τι γράφει\s*[;?.!]*\s*$"#,
        // Japanese, Korean, Chinese
        "全文を見せて", "全文を表示", "原文を見せて", "テキストをそのまま", "何が書いてある",
        "전문을 보여", "원문을 보여", "텍스트 그대로", "뭐라고 쓰여",
        "纯文本", "純文字", "显示全文", "顯示全文", "给我全文", "給我全文", "写了什么", "寫了什麼", "寫咗咩",
        // Not 逐字 alone: 逐字稿 is a transcript.
        "純文本", "全文給我", "逐字逐句", "一字不漏",
    ]

    /// Something to do with the text, which the model is for.
    private static let documentTaskPatterns: [String] = [
        "zusammenfass", #"\bfass\w*\b.*\bzusammen\b"#, "übersetz", "erklär", "analysier", "auswert", "korrigier",
        "summar", "translat", "explain", "analy", "correct",
        "résum", "tradui", "tradu", "expliqu", "resum", "explic", "riassum", "spiega",
        "кратк", "переве", "перекла", "резюм", "поясн", "объясн",
        "περίληψ", "μετάφρ", "εξήγ",
        "要約", "翻訳", "説明", "요약", "번역", "설명", "总结", "總結", "摘要", "翻译", "翻譯", "解释", "解釋", "重點", "重点", "整理", "分析",
    ]

    /// The app's answer to `asksForDocumentText`: the document's text as
    /// the app read it from the file, Markdown characters escaped so that
    /// it shows as written, cut at `limit` characters (at a line break where
    /// possible) with a note saying how much there is.
    static func documentTextAnswer(name: String, text: String, language: AppLanguage, limit: Int = 6000) -> String {
        let phrases = DocumentTextPhrases.for(language)
        return phrases.intro(name) + "\n\n" + shortenedText(text, phrases: phrases, limit: limit)
    }

    /// The same for a web page the app wrote in an earlier answer: the
    /// page's words, as a browser would show them.
    static func pageTextAnswer(text: String, language: AppLanguage, limit: Int = 6000) -> String {
        let phrases = DocumentTextPhrases.for(language)
        let intro = pageIntros[language] ?? pageIntros[.english] ?? ""
        return intro + "\n\n" + shortenedText(text.trimmingCharacters(in: .whitespacesAndNewlines), phrases: phrases, limit: limit)
    }

    private static func shortenedText(_ text: String, phrases: DocumentTextPhrases, limit: Int) -> String {
        var body = text
        var note = ""
        if text.count > limit {
            var cut = text.index(text.startIndex, offsetBy: limit)
            let floor = text.index(cut, offsetBy: -min(limit / 5, 600))
            if let lineBreak = text[floor..<cut].lastIndex(of: "\n") { cut = lineBreak }
            body = String(text[..<cut])
            note = "\n\n" + phrases.shortened(body.count.formatted(), text.count.formatted())
        }
        return escapingMarkdown(body) + note
    }

    /// The web page in an answer: the first code block that is HTML, or
    /// that has a page's tags in it; nil when there is none. A block cut
    /// off at the length limit counts up to where it stops.
    static func pageCode(in answer: String) -> String? {
        let parts = answer.components(separatedBy: "```")
        guard parts.count >= 2 else { return nil }
        for index in stride(from: 1, to: parts.count, by: 2) {
            let block = parts[index]
            let firstLine = block.prefix(while: { $0 != "\n" }).trimmingCharacters(in: .whitespaces).lowercased()
            let code = block.contains("\n") ? String(block[block.index(after: block.firstIndex(of: "\n")!)...]) : block
            let lower = code.lowercased()
            if ["html", "htm", "xhtml"].contains(firstLine)
                || lower.contains("<body") || lower.contains("<html") || lower.contains("<!doctype html") {
                return code
            }
        }
        return nil
    }

    /// The code blocks in an answer, exactly as written: the language tag
    /// after the opening fence ("python", or empty) and the code. A block
    /// cut off at the length limit counts up to where it stops.
    static func codeBlocks(in answer: String) -> [(tag: String, code: String)] {
        let parts = answer.components(separatedBy: "```")
        guard parts.count >= 2 else { return [] }
        var blocks: [(tag: String, code: String)] = []
        for index in stride(from: 1, to: parts.count, by: 2) {
            let block = parts[index]
            guard let newline = block.firstIndex(of: "\n") else { continue }
            let tag = block[..<newline].trimmingCharacters(in: .whitespaces)
            var code = String(block[block.index(after: newline)...])
            while code.hasSuffix("\n") { code.removeLast() }
            if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append((tag.contains(" ") ? "" : tag, code))
            }
        }
        return blocks
    }

    /// "Sag mir, was da als reiner Text steht" after an answer with code
    /// that is not a web page: the code itself, as it was. Asked that after
    /// a short Python program, the smallest model typed the program out
    /// again and changed a variable's name halfway through.
    static func codeTextAnswer(blocks: [(tag: String, code: String)], language: AppLanguage) -> String {
        let intro = codeIntros[language] ?? codeIntros[.english] ?? ""
        let body = blocks.map { "```" + $0.tag + "\n" + $0.code + "\n```" }.joined(separator: "\n\n")
        return intro + "\n\n" + body
    }

    static let codeIntros: [AppLanguage: String] = [
        .english: "This is the code from my answer above, exactly as it was, character for character:",
        .german: "Das ist der Code aus meiner Antwort oben, Zeichen für Zeichen unverändert:",
        .french: "Voici le code de ma réponse ci-dessus, exactement tel quel, caractère pour caractère :",
        .spanish: "Este es el código de mi respuesta de arriba, exactamente igual, carácter por carácter:",
        .italian: "Questo è il codice della mia risposta qui sopra, identico, carattere per carattere:",
        .portuguese: "Este é o código da minha resposta acima, exatamente igual, caractere por caractere:",
        .russian: "Вот код из моего ответа выше, без изменений, символ в символ:",
        .ukrainian: "Ось код із моєї відповіді вище, без змін, символ у символ:",
        .greek: "Αυτός είναι ο κώδικας από την απάντησή μου παραπάνω, ακριβώς όπως ήταν, χαρακτήρα προς χαρακτήρα:",
        .japanese: "上の回答のコードです。一文字も変えずにそのまま載せています：",
        .korean: "위 답변에 있던 코드입니다. 한 글자도 바꾸지 않은 그대로입니다:",
        .mandarin: "这是我上面回答中的代码，一字不改：",
        .traditionalChinese: "這是我上面回答中的程式碼，一字不改：",
        .cantonese: "呢段係我上面回答入面嘅代碼，一隻字都冇改：",
    ]

    /// Before a page's text (see `pageTextAnswer`).
    static let pageIntros: [AppLanguage: String] = [
        .english: "This is the text of the page from my answer above, as a browser would show it (without the HTML code, pictures or layout):",
        .german: "Das ist der Text der Seite aus meiner Antwort oben, so wie ein Browser ihn anzeigen würde (ohne HTML-Code, Bilder und Layout):",
        .french: "Voici le texte de la page de ma réponse ci-dessus, tel qu'un navigateur l'afficherait (sans le code HTML, les images ni la mise en page) :",
        .spanish: "Este es el texto de la página de mi respuesta de arriba, tal como lo mostraría un navegador (sin el código HTML, las imágenes ni el formato):",
        .italian: "Questo è il testo della pagina della mia risposta qui sopra, come lo mostrerebbe un browser (senza il codice HTML, le immagini e l'impaginazione):",
        .portuguese: "Este é o texto da página da minha resposta acima, como um navegador o mostraria (sem o código HTML, as imagens e o layout):",
        .russian: "Вот текст страницы из моего ответа выше в том виде, в каком его показал бы браузер (без HTML-кода, картинок и оформления):",
        .ukrainian: "Ось текст сторінки з моєї відповіді вище в тому вигляді, у якому його показав би браузер (без HTML-коду, зображень і оформлення):",
        .greek: "Αυτό είναι το κείμενο της σελίδας από την απάντησή μου παραπάνω, όπως θα το έδειχνε ένα πρόγραμμα περιήγησης (χωρίς τον κώδικα HTML, εικόνες και διάταξη):",
        .japanese: "上の回答のページのテキストです。ブラウザで表示したときのとおりです（HTMLコード、画像、レイアウトは含みません）：",
        .korean: "위 답변에 있던 페이지의 텍스트입니다. 브라우저에 보이는 그대로입니다(HTML 코드, 이미지, 레이아웃 제외):",
        .mandarin: "这是我上面回答中网页的文字，与浏览器显示的一样（不含 HTML 代码、图片和排版）：",
        .traditionalChinese: "這是我上面回答中那個網頁的文字，和瀏覽器顯示的一樣（不含 HTML 程式碼、圖片和版面）：",
        .cantonese: "呢段係我上面回答入面網頁嘅文字，同瀏覽器顯示嘅一樣（唔包括 HTML 代碼、圖片同排版）：",
    ]

    /// `text` with the characters Markdown would act on escaped, so a page
    /// of code or a "# heading" in a document shows exactly as written.
    static func escapingMarkdown(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count + text.count / 20)
        for character in text {
            if "\\`*_[]<>#~|".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// The words around a document's text, per language.
    struct DocumentTextPhrases {
        let introTemplate: String
        let shortenedTemplate: String

        func intro(_ name: String) -> String { introTemplate.replacingOccurrences(of: "{name}", with: name) }
        func shortened(_ shown: String, _ total: String) -> String {
            shortenedTemplate.replacingOccurrences(of: "{shown}", with: shown).replacingOccurrences(of: "{total}", with: total)
        }

        static func `for`(_ language: AppLanguage) -> DocumentTextPhrases {
            all[language] ?? all[.english]!
        }

        static let all: [AppLanguage: DocumentTextPhrases] = [
            .english: .init(introTemplate: "This is the text of “{name}” as the app read it from the file (without pictures or layout):",
                            shortenedTemplate: "*(Shortened: these are the first {shown} of {total} characters. Ask about a particular part for the rest.)*"),
            .german: .init(introTemplate: "Das ist der Text aus „{name}“, so wie die App ihn aus der Datei gelesen hat (ohne Bilder und Layout):",
                           shortenedTemplate: "*(Gekürzt: Das sind die ersten {shown} von {total} Zeichen. Frag nach einer bestimmten Stelle, wenn du etwas aus dem Rest brauchst.)*"),
            .french: .init(introTemplate: "Voici le texte de « {name} », tel que l'app l'a lu dans le fichier (sans images ni mise en page) :",
                           shortenedTemplate: "*(Raccourci : ce sont les {shown} premiers caractères sur {total}. Pose une question sur un passage précis pour la suite.)*"),
            .spanish: .init(introTemplate: "Este es el texto de «{name}» tal como la app lo leyó del archivo (sin imágenes ni formato):",
                            shortenedTemplate: "*(Acortado: son los primeros {shown} de {total} caracteres. Pregunta por una parte concreta para ver el resto.)*"),
            .italian: .init(introTemplate: "Questo è il testo di «{name}» così come l'app l'ha letto dal file (senza immagini né impaginazione):",
                            shortenedTemplate: "*(Accorciato: sono i primi {shown} di {total} caratteri. Chiedi di una parte precisa per il resto.)*"),
            .portuguese: .init(introTemplate: "Este é o texto de “{name}” como o app o leu do arquivo (sem imagens nem layout):",
                               shortenedTemplate: "*(Encurtado: estes são os primeiros {shown} de {total} caracteres. Pergunte sobre uma parte específica para ver o resto.)*"),
            .russian: .init(introTemplate: "Вот текст из «{name}» в том виде, в каком приложение прочитало его из файла (без картинок и оформления):",
                            shortenedTemplate: "*(Сокращено: это первые {shown} из {total} символов. Спроси о конкретном месте, чтобы узнать остальное.)*"),
            .ukrainian: .init(introTemplate: "Ось текст із «{name}» у тому вигляді, у якому застосунок прочитав його з файлу (без зображень і оформлення):",
                              shortenedTemplate: "*(Скорочено: це перші {shown} із {total} символів. Запитай про конкретне місце, щоб дізнатися решту.)*"),
            .greek: .init(introTemplate: "Αυτό είναι το κείμενο του «{name}», όπως το διάβασε η εφαρμογή από το αρχείο (χωρίς εικόνες και διάταξη):",
                          shortenedTemplate: "*(Συντομευμένο: αυτοί είναι οι πρώτοι {shown} από {total} χαρακτήρες. Ρώτα για ένα συγκεκριμένο σημείο για τα υπόλοιπα.)*"),
            .japanese: .init(introTemplate: "「{name}」のテキストです。アプリがファイルから読み取ったままです（画像とレイアウトは含みません）：",
                             shortenedTemplate: "*（省略：{total}文字のうち最初の{shown}文字です。残りは特定の部分について質問してください。）*"),
            .korean: .init(introTemplate: "앱이 파일에서 읽은 그대로의 “{name}” 텍스트입니다(이미지와 레이아웃 제외):",
                           shortenedTemplate: "*(줄임: 전체 {total}자 중 처음 {shown}자입니다. 나머지는 특정 부분에 대해 물어보세요.)*"),
            .mandarin: .init(introTemplate: "这是应用从文件中读取的“{name}”的文字（不含图片和排版）：",
                             shortenedTemplate: "*（已缩短：这是 {total} 个字符中的前 {shown} 个。想看其余部分，请问具体的地方。）*"),
            .traditionalChinese: .init(introTemplate: "這是 App 從檔案讀到的「{name}」的文字（不含圖片和版面）：",
                             shortenedTemplate: "*（已縮短：這是 {total} 個字元中的前 {shown} 個。想看其餘的部分，請針對特定段落提問。）*"),
            .cantonese: .init(introTemplate: "呢段係應用程式由檔案讀出嚟嘅「{name}」文字（唔包括圖片同排版）：",
                              shortenedTemplate: "*（已經縮短：呢度係 {total} 個字入面嘅頭 {shown} 個。想睇其餘部分，就問具體邊度。）*"),
        ]
    }

    /// The name in "Ich heiße ...", "My name is ...": the user introducing
    /// themselves, which is neither a question about a stranger nor
    /// something to invent a biography for.
    static func selfIntroductionName(in text: String) -> String? {
        let particle = #"(?:von|van|de|der|den|zu|da|di|del|la|le|bin|al|ten|ter)"#
        let name = #"([\p{Lu}][\p{L}'\-]*(?:\s+(?:"# + particle + #"\s+)?[\p{Lu}][\p{L}'\-]*){0,3})"#
        let triggers = #"(?i:ich hei(?:ß|ss)e|mein name ist|nenn mich|my name is|i'm called|i am called|call me|je m'appelle|mon nom est|me llamo|mi nombre es|mi chiamo|il mio nome è|me chamo|meu nome é|меня зовут|мене звати|με λένε|ονομάζομαι)"#
        guard let regex = try? NSRegularExpression(pattern: triggers + #"\s+"# + name) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let found = Range(match.range(at: 1), in: text) else { return nil }
        let candidate = String(text[found]).trimmingCharacters(in: .whitespaces)
        return candidate.count >= 2 ? candidate : nil
    }

    // MARK: - Side questions to the model (see `PeopleGuard`)

    /// Asks the model which person, if any, a message is about.
    static func nameProbe(for question: String) -> String {
        let asked = question.replacingOccurrences(of: "\n", with: " ")
        return "Question: «\(asked)» Is this question about a specific, named person (not the user, not you)? "
            + "If so, reply with that person's name only. If not, reply NONE."
    }

    /// Asks the model whether a phrase is a person's name. Used when it
    /// named nobody in a message that asks about someone: "Info über Jonas
    /// von Halden" and a bare "Jonas von Halden" got NONE, because they
    /// are not questions. In tests it called all 14 names of people names,
    /// and 15 of 16 places, companies, products and dishes not.
    static func personCheckProbe(for candidate: String) -> String {
        "Is «\(candidate)» the name of a person? Answer only yes or no."
    }

    /// The name-like phrase in a message, read from its capitals: two or
    /// more capitalized words in a row, with "von", "van", "de" and the like
    /// between them ("Jonas von Halden", "Johann Wolfgang von Goethe").
    /// Words that only start a request ("Info", "Wer", "Tell") are not
    /// part of it. Nil when there is none, and for scripts without capitals.
    static func nameCandidate(in text: String) -> String? {
        let tokens = text.split(whereSeparator: { $0.isWhitespace })
            .map { $0.trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "-'’"))) }
        var best: [String] = []
        var run: [String] = []
        func close() {
            while let last = run.last, nameParticles.contains(last.lowercased()) { run.removeLast() }
            // "das Projekt Jonas von Halden", "Herrn Jonas von Halden":
            // capitalized like the name, but not part of it.
            while let first = run.first, categoryNouns.contains(first.lowercased()) { run.removeFirst() }
            if run.filter({ !nameParticles.contains($0.lowercased()) }).count >= 2, run.count > best.count { best = run }
            run = []
        }
        for token in tokens {
            let lower = token.lowercased()
            if nameParticles.contains(lower), !run.isEmpty {
                run.append(token)
            } else if let first = token.first, first.isUppercase,
                      token.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" }),
                      !requestWords.contains(lower), !nameStopWords.contains(lower) {
                run.append(token)
            } else {
                close()
            }
        }
        close()
        return best.isEmpty ? nil : best.joined(separator: " ")
    }

    /// Nouns that stand before a name and say what it names.
    private static let categoryNouns: Set<String> = [
        "projekt", "spiel", "firma", "unternehmen", "band", "künstler", "künstlerin", "sänger", "sängerin",
        "autor", "autorin", "herr", "herrn", "frau", "doktor", "dr", "professor", "prof", "app", "programm",
        "buch", "film", "album", "lied", "song", "marke", "project", "game", "company", "artist", "singer",
        "author", "mr", "mrs", "ms", "miss", "sir",
    ]

    // MARK: - Projects nobody has heard of

    /// The project a message asks about ("Info über das Projekt AI 666",
    /// "Was ist das Projekt Nordlicht X9?"), or nil. The smallest model
    /// described every project it was asked about, real or not, as a
    /// Microsoft project an entrepreneur presented in 2019, and wrote the
    /// next one on top of it. Only this form - "project" and a name - is
    /// checked: asked on the side whether it knows a thing, the model
    /// called Harry Potter and Instagram unknown.
    static func askedProject(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 140 else { return nil }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        for regex in projectRegexes {
            guard let match = regex.firstMatch(in: trimmed, range: range),
                  let found = Range(match.range(at: 1), in: trimmed) else { continue }
            let name = trimmed[found].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'„“”«»‚‘’?!.")))
            guard !name.isEmpty, name.count <= 60, name.split(separator: " ").count <= 6 else { return nil }
            return name
        }
        return nil
    }

    private static let projectRegexes: [NSRegularExpression] = [
        #"^(?:(?:infos?|informationen?|details)\s+(?:über|zu|zum)|erzähl(?:e)?\s+(?:mir\s+)?(?:(?:etwas|was|mehr)\s+)?(?:über|von|vom)|was\s+(?:ist|war|weißt\s+du\s+über)|kennst\s+du|beschreib(?:e)?)\s+(?:das\s+|dem\s+|den\s+)?projekts?\s+(.+?)\s*[?.!]*$"#,
        #"^(?:(?:info|infos|information|details)\s+(?:about|on)|tell\s+me\s+(?:more\s+)?about|what\s+(?:is|was|do\s+you\s+know\s+about)|do\s+you\s+know|describe)\s+(?:the\s+)?project\s+(.+?)\s*[?.!]*$"#,
        #"^(?:(?:infos?|informations?)\s+sur|parle-moi\s+d[eu]|qu['’]est-ce\s+que|c['’]est\s+quoi|connais-tu)\s+(?:le\s+|du\s+)?projet\s+(.+?)\s*[?.!]*$"#,
        #"^¿?(?:(?:info|información)\s+sobre|háblame\s+(?:de|sobre|del)|qué\s+es|conoces)\s+(?:el\s+|del\s+)?proyecto\s+(.+?)\s*[?.!]*$"#,
        #"^(?:(?:info|informazioni)\s+su(?:l)?|parlami\s+del?|cos['’]è|conosci)\s+(?:il\s+|del\s+)?progetto\s+(.+?)\s*[?.!]*$"#,
        #"^(?:(?:info|informações|informação)\s+sobre|fale(?:-me)?\s+sobre|o\s+que\s+é|conhece)\s+(?:o\s+)?projeto\s+(.+?)\s*[?.!]*$"#,
        #"^(?:(?:информация|инфо)\s+(?:о|об|про)|расскажи\s+(?:мне\s+)?(?:о|об|про)|что\s+такое|знаешь\s+ли\s+ты)\s+проект[еау]?\s+(.+?)\s*[?.!]*$"#,
        #"^(?:(?:інформація|інфо)\s+про|розкажи\s+(?:мені\s+)?про|що\s+таке|чи\s+знаєш\s+ти)\s+про[еє]кт[иу]?\s+(.+?)\s*[?.!]*$"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// The two side questions on such a project. In tests with 20 real
    /// projects and 20 made up, refusing only when the model said no to
    /// both caught 19 made-up ones, while Apollo, Gutenberg, Linux,
    /// Wikipedia, Mozilla, Hello World and most other real ones were still
    /// answered by the model.
    static func projectProbes(question: String, project: String) -> [String] {
        let asked = question.replacingOccurrences(of: "\n", with: " ")
        return [
            "Question: «\(asked)» Do you know for certain what «Projekt \(project)» is, from your training? Answer only yes or no.",
            "Question: «\(asked)» Is «\(project)» a real, well-known project that you know for certain? Answer only yes or no.",
        ]
    }

    /// Capitalized words that open a request rather than belong to a name.
    private static let requestWords: Set<String> = [
        "info", "infos", "information", "informationen", "details", "biografie", "biographie", "lebenslauf",
        "steckbrief", "bio", "biography", "wer", "was", "wie", "who", "what", "tell", "erzähl", "erzähle",
        "kennst", "ist", "war", "sag", "nenne", "qui", "quién", "chi", "quem", "parle-moi", "háblame", "parlami",
    ]

    /// Asks the model whether it knows a person. Always phrased as the
    /// German "Wer ist ...?": in tests that form made the smallest model's
    /// judgement reliable (famous people recognized 17 of 18, private
    /// people flagged 11 of 12), where "Who is ...?" called most private
    /// names known.
    static func identityProbe(for name: String) -> String {
        "Question: «Wer ist \(name)?» Do you know for certain who the person in this question is? Answer only yes or no."
    }

    /// The name in the model's answer to `nameProbe`, if it is one that
    /// appears in the question. The model sometimes answers with a sentence
    /// ("Jonas von Halden is a fictional character..."); only the leading
    /// words that occur in the question count, which also rules out a
    /// "Yes." or an invented name.
    static func personName(fromProbe output: String, question: String) -> String? {
        let line = output.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines).first ?? ""
        if line.uppercased().hasPrefix("NONE") { return nil }
        let words = line.split(whereSeparator: { $0.isWhitespace })
            .map { $0.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols)) }
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return nil }
        for count in stride(from: min(words.count, 6), through: 1, by: -1) {
            let candidate = words.prefix(count).joined(separator: " ")
            guard candidate.count >= 2, question.localizedCaseInsensitiveContains(candidate) else { continue }
            if probeStopWords.contains(candidate.lowercased()) { continue }
            guard let first = candidate.first, first.isUppercase || !first.isCased else { continue }
            return candidate
        }
        return nil
    }

    /// The model's yes or no; nil for anything else.
    static func yesOrNo(_ output: String) -> Bool? {
        let answer = output.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .lowercased()
        if answer.hasPrefix("yes") { return true }
        if answer.hasPrefix("no") { return false }
        return nil
    }

    private static let probeStopWords: Set<String> = [
        "yes", "no", "none", "ja", "nein", "ich", "du", "er", "sie", "es", "wir", "ihr", "wer", "was",
        "who", "what", "i", "you", "he", "she", "they", "we", "it", "the", "a", "an", "der", "die", "das",
    ]

    /// Whether the message names the app's developer or the name he
    /// publishes under. When the system prompt still said who made the app,
    /// the smallest model did not connect "Who is Dmitry Mikhaylov?" with
    /// it; it no longer says so (see `MLXService.basePrompt`), so a message
    /// that names him gets the note.
    static func mentionsDeveloper(_ text: String) -> Bool {
        matches(text, [#"\bmikhaylov\b"#, #"\bdealer of happiness\b"#, #"\bdealerofhappiness\b"#])
    }

    /// Apostrophes may be typographic (’): iOS keyboards turn ' into ’,
    /// so the patterns accept both.
    private static func matches(_ text: String, _ patterns: [String]) -> Bool {
        let lower = text.lowercased()
        return patterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    /// Phrases that ask for the time, the date or the day, in the app's
    /// languages. Deliberately phrases rather than single words where a
    /// word alone is common in other senses ("time", "data", the Japanese
    /// and Chinese words for a span of time), and none that is an everyday
    /// word in another of the languages (French "hier" is German "here").
    private static let datePatterns: [String] = [
        // English
        #"\bwhat time\b"#, #"\btime is it\b"#, #"\bcurrent time\b"#, #"\btime now\b"#, #"\bdate\b"#,
        #"\btoday\b"#, #"\btonight\b"#, #"\btomorrow\b"#, #"\byesterday\b"#, #"\bweekday\b"#,
        #"\bday of the week\b"#, #"\b(what|which) day\b"#, #"\b(what|which) (year|month)\b"#,
        #"\b(this|next|last) (week|month|year)\b"#, #"\bhow many days\b"#, #"\bdays (until|till|to|left)\b"#,
        #"\bhow long until\b"#, #"\bo['’]?clock\b"#,
        // German
        #"\bwie spät\b"#, #"\buhrzeit\b"#, #"\bwie viel uhr\b"#, #"\bdatum\b"#, #"\bheute\b"#,
        #"\bmorgen\b"#, #"\bgestern\b"#, #"\bwochentag\b"#, #"\bwelche[rsn]? (tag|jahr|monat)\b"#,
        #"\b(diese|nächste|letzte)[rn]? (woche|monat|jahr)\b"#, #"\bwie viele tage\b"#, #"\btage (bis|noch)\b"#,
        // French
        #"\bquelle heure\b"#, #"\bl['’]heure\b"#, #"\bquel jour\b"#, #"\bquelle date\b"#, #"\baujourd['’]hui\b"#,
        #"\bdemain\b"#, #"\bjour de la semaine\b"#, #"\bquelle année\b"#, #"\bcombien de jours\b"#,
        // Spanish
        #"\bqué hora\b"#, #"\bla hora\b"#, #"\bqué día\b"#, #"\bqué fecha\b"#, #"\bfecha\b"#, #"\bhoy\b"#,
        #"\bmañana\b"#, #"\bayer\b"#, #"\bdía de la semana\b"#, #"\bqué año\b"#, #"\bcuántos días\b"#,
        // Italian
        #"\bche or[ae]\b"#, #"\bche giorno\b"#, #"\bche data\b"#, #"\boggi\b"#, #"\bdomani\b"#, #"\bieri\b"#,
        #"\bgiorno della settimana\b"#, #"\bche anno\b"#, #"\bquanti giorni\b"#,
        // Portuguese
        #"\bque horas\b"#, #"\bque dia\b"#, #"\bque data\b"#, #"\bhoje\b"#, #"\bamanhã\b"#, #"\bontem\b"#,
        #"\bdia da semana\b"#, #"\bque ano\b"#, #"\bquantos dias\b"#,
        // Russian and Ukrainian
        "который час", "сколько времени", "какое (сегодня )?число", "какая дата", "дата", "сегодня", "завтра",
        "вчера", "день недели", "какой (сегодня )?день", "какой (сейчас )?год", "сколько дней",
        "котра година", "скільки часу", "яке (сьогодні )?число", "сьогодні", "вчора",
        "день тижня", "який (сьогодні )?день", "який (зараз )?рік", "скільки днів",
        // Greek
        "τι ώρα", "ημερομηνία", "σήμερα", "αύριο", "χθες", "(ποια|τι) μέρα", "πόσες μέρες",
        // Japanese, Korean, Chinese
        "何時", "日付", "今日", "明日", "昨日", "曜日", "何日", "何年",
        "몇 시", "날짜", "오늘", "내일", "어제", "요일", "며칠", "몇 년",
        "几点", "日期", "今天", "明天", "昨天", "星期几", "周几", "几号", "哪一年", "多少天",
        "幾點", "聽日", "尋日", "星期幾", "禮拜幾", "幾號", "幾多日",
        // Taiwan's Mandarin in Traditional characters.
        "週幾", "幾月幾", "後天", "哪一天",
    ]

    /// "Who am I?" and "what do you know about me?" in the app's languages.
    private static let selfPatterns: [String] = [
        #"\bwho am i\b"#, #"\bwhat do you know about me\b"#, #"\babout me\b"#,
        #"\bam i (a|an|the|famous|known|really)\b"#, #"\bwhat (films|movies|books|songs|work) (have|did) i\b"#,
        #"\bwer bin ich\b"#, #"\bwas weißt du (alles )?über mich\b"#, #"\büber mich\b"#,
        #"\bbin ich (ein|eine|der|die|das|bekannt|berühmt|wirklich)\b"#,
        #"\b(welche|was für) \w+ (habe|hab) ich (gemacht|geschrieben|gedreht|gespielt|veröffentlicht)\b"#,
        #"\bqui suis-je\b"#, #"\bque sais-tu (de|sur) moi\b"#,
        #"\bquién soy\b"#, #"\bqué sabes (de|sobre) mí\b"#,
        #"\bchi sono( io)?\b"#, #"\bcosa sai (di|su) me\b"#,
        #"\bquem sou eu\b"#, #"\bo que você sabe sobre mim\b"#,
        "кто я", "что ты (обо мне|знаешь обо мне)", "хто я", "що ти знаєш про мене",
        "ποιος είμαι", "ποια είμαι", "τι ξέρεις για μένα",
        "私は誰", "僕は誰", "私について何を知って", "나는 누구", "내가 누구", "나에 대해 (뭘|무엇을) 알",
        "我是谁", "你对我了解", "你知道我什么", "我係邊個", "你知我啲咩",
        "我是誰", "你對我了解", "你知道我什麼", "你記得我什麼",
    ]

    /// "Tell me", "describe", "explain" and the like, in the app's languages.
    private static let requestPatterns: [String] = [
        #"^\s*(tell|say|give|describe|explain|list|name)\b"#,
        #"^\s*(erzähl|erzähle|sag|sage|nenn|nenne|beschreib|beschreibe|erklär|erkläre)\b"#,
        #"^\s*(raconte|dis|décris|explique)\b"#, #"^\s*(cuéntame|dime|describe|explica)\b"#,
        #"^\s*(raccontami|dimmi|descrivi|spiega)\b"#, #"^\s*(conte|diga|descreva|explique)\b"#,
        #"^\s*(расскажи|скажи|опиши|объясни|розкажи|поясни|πες|περιέγραψε|εξήγησε)"#,
        "教えて", "説明して", "알려", "말해", "告诉", "介绍", "講", "話我知",
        "告訴", "介紹", "说说", "說說", "跟我说", "跟我說", "解释", "解釋", "描述",
    ]

    /// Third-person pronouns, for questions that continue about someone.
    private static let pronounPatterns: [String] = [
        #"\b(er|ihn|ihm|sein|seine|seinen|seinem|seiner|seines|sie|ihr|ihre|ihren|ihrem|ihrer)\b"#,
        #"\b(he|him|his|she|her|hers|they|them|their)\b"#,
        #"\b(il|elle|lui|son|sa|ses|él|ella|su|sus|lei|suo|sua|ele|ela|dele|dela|seu)\b"#,
        #"(^|\s)(он|она|его|её|ее|ему|ей|ним|ней|він|вона|його|її|йому|їй|αυτός|αυτή|αυτόν|αυτήν)(\s|[?.,!]|$)"#,
        "彼", "彼女", "그는", "그녀", "他", "她", "佢",
    ]

    /// "Who is ...?" and "tell me about ..." in the app's languages.
    private static let personPatterns: [String] = [
        #"\bwho (is|was)\b"#, #"\bwho['’]s\b"#, #"\btell me about\b"#, #"\bwhat do you know about\b"#,
        #"\binformation (about|on)\b"#, #"\binfos? (about|on)\b"#, #"\bdetails (about|on)\b"#,
        #"\b(biography|bio) of\b"#,
        #"\bwer (ist|war)\b"#, #"\berzähl(e)? mir (etwas |was )?(über|von)\b"#, #"\bwas weißt du (über|von)\b"#,
        // "Info über Jonas von Halden" - no question mark, no "wer": the
        // smallest model made the tester an actor with three films.
        #"\binformation(en)? (über|zu)\b"#, #"\binfos? (über|zu|von)\b"#, #"\bdetails (über|zu)\b"#,
        #"\b(biografie|biographie|lebenslauf|steckbrief) (von|über)\b"#, #"\bwas gibt es (über|zu)\b"#,
        // A text about someone is a question about them ("Schreib einen
        // Artikel über ..."): written blind, it is a made-up life.
        #"\b(artikel|bericht|aufsatz|porträt|portrait|profil|referat|vortrag|präsentation|wikipedia-?(artikel|eintrag|seite)?|text) (über|zu)\b"#,
        #"\b(article|essay|profile|presentation|wikipedia (article|entry|page)|biography|bio) (about|on)\b"#,
        #"\b(article|portrait|profil|exposé|biographie) sur\b"#, #"\b(artículo|perfil|biografía) sobre\b"#,
        #"\b(articolo|profilo|biografia) su\b"#, #"\b(artigo|perfil|biografia) sobre\b"#,
        #"\bqui (est|était)\b"#, #"\bparle-moi de\b"#, #"\bque sais-tu (de|sur)\b"#,
        #"\binfos? sur\b"#, #"\binformations? sur\b"#, #"\bbiographie de\b"#,
        #"\bquién (es|fue|era)\b"#, #"\bháblame (de|sobre)\b"#, #"\bqué sabes (de|sobre)\b"#,
        #"\binfo(rmación)? sobre\b"#, #"\bbiografía de\b"#,
        #"\bchi (è|era|fu)\b"#, #"\bparlami di\b"#, #"\bcosa sai (di|su)\b"#,
        #"\binfo(rmazioni)? su\b"#, #"\bbiografia di\b"#,
        #"\bquem (é|foi|era)\b"#, #"\bme fale (de|sobre)\b"#, #"\bo que você sabe sobre\b"#,
        #"\binfo(rmações|rmação)? sobre\b"#, #"\bbiografia de\b"#,
        "кто (такой|такая|такие|это|был|была)", "расскажи (мне )?(о|об|про) ", "что ты знаешь (о|об|про) ",
        "информаци[яюи] (о|об|про) ", "биография ",
        "хто (такий|така|такі|це|був|була)", "розкажи (мені )?(про|о) ", "що ти знаєш про ",
        "інформаці[яюї] про ", "біографія ",
        "ποιος (είναι|ήταν)", "ποια (είναι|ήταν)", "πες μου για", "πληροφορίες για", "βιογραφία",
        "は誰", "って誰", "とは誰", "について教えて", "の情報", "のプロフィール", "の経歴",
        "누구(야|예요|에요|인가요|입니까|니)", "에 대해 알려", "에 대한 정보", "의 프로필", "의 경력",
        "谁是", "是谁", "邊個係", "係邊個", "係咩人", "的信息", "的资料", "的简介", "的資料", "的簡介", "嘅資料",
        "誰是", "是誰", "是什么人", "是什麼人", "的資訊", "的介紹", "的生平", "的背景",
    ]

    // MARK: - The note's wording

    /// "Montag, 26. Oktober 2026 um 11:11" in the answer's language, so the
    /// model can quote it as it is.
    static func dateLine(now: Date, timeZone: TimeZone, language: AppLanguage?) -> String {
        let locale = (language ?? .english).locale ?? Locale(identifier: "en")
        var style = Date.FormatStyle(date: .complete, time: .shortened, locale: locale, timeZone: timeZone)
        style.calendar = Calendar(identifier: .gregorian)
        return now.formatted(style)
    }

    /// The note's sentences in one language, and the two answers the app
    /// gives itself. Written in the language of the answer: a small model
    /// follows a note in its own language best.
    struct Phrases {
        let answerIn: String
        let nowTemplate: String
        /// "Who is ...?" when the model was not asked whether it knows them.
        let unknownPerson: String
        /// "Who is ...?" about someone the model said it does not know.
        let unknownPersonCertain: String
        /// A question that names the developer (not "who is"). He is
        /// "Dmitry Mikhaylov (Dealer Of Happiness)" in the system prompt.
        let developerNote: String
        /// "Who is Dmitry Mikhaylov?"
        let developerAnswer: String
        /// "Who is ...?" about someone the model said it does not know.
        let dontKnowAnswer: String
        /// "Who am I?"
        let aboutUserAnswer: String
        /// Introduces the facts the user asked the app to remember.
        let rememberedIntro: String

        func now(_ date: String) -> String {
            nowTemplate.replacingOccurrences(of: "{date}", with: date)
        }

        /// Which language these phrases are in.
        var language: AppLanguage = .english

        /// The user has given their name. In the note.
        func userIntro(_ name: String) -> String {
            (Self.userIntroTemplates[language] ?? Self.userIntroTemplates[.english] ?? "")
                .replacingOccurrences(of: "{name}", with: name)
        }

        /// The reply to a user who just said their name.
        func greeting(_ name: String) -> String {
            (Self.greetingTemplates[language] ?? Self.greetingTemplates[.english] ?? "")
                .replacingOccurrences(of: "{name}", with: name)
        }

        static let greetingTemplates: [AppLanguage: String] = [
            .english: "Nice to meet you, {name}! How can I help?",
            .german: "Schön, dich kennenzulernen, {name}! Wie kann ich dir helfen?",
            .french: "Enchanté, {name} ! Comment puis-je t'aider ?",
            .spanish: "¡Encantado de conocerte, {name}! ¿En qué puedo ayudarte?",
            .italian: "Piacere di conoscerti, {name}! Come posso aiutarti?",
            .portuguese: "Prazer em te conhecer, {name}! Como posso ajudar?",
            .russian: "Приятно познакомиться, {name}! Чем могу помочь?",
            .ukrainian: "Приємно познайомитися, {name}! Чим можу допомогти?",
            .greek: "Χάρηκα που σε γνώρισα, {name}! Πώς μπορώ να βοηθήσω;",
            .japanese: "{name}さん、はじめまして！何をお手伝いしましょうか？",
            .korean: "{name}님, 만나서 반가워요! 무엇을 도와드릴까요?",
            .mandarin: "{name}，很高兴认识你！有什么可以帮你的吗？",
            .traditionalChinese: "{name}，很高興認識你！有什麼我可以幫忙的嗎？",
            .cantonese: "{name}，好高興識到你！有咩可以幫到你？",
        ]

        /// The user's name, said back in "Who am I?".
        func userNameIs(_ name: String) -> String {
            (Self.userNameTemplates[language] ?? Self.userNameTemplates[.english] ?? "")
                .replacingOccurrences(of: "{name}", with: name)
        }

        static let userIntroTemplates: [AppLanguage: String] = [
            .english: "The user says their name is {name}. You know nothing else about them; do not make anything up about them.",
            .german: "Der Nutzer sagt, er heißt {name}. Mehr weißt du nicht über ihn; erfinde nichts über ihn.",
            .french: "L'utilisateur dit s'appeler {name}. Tu ne sais rien d'autre sur lui ; n'invente rien à son sujet.",
            .spanish: "El usuario dice que se llama {name}. No sabes nada más de él; no inventes nada sobre él.",
            .italian: "L'utente dice di chiamarsi {name}. Non sai nient'altro di lui; non inventare nulla su di lui.",
            .portuguese: "O usuário diz que se chama {name}. Você não sabe mais nada sobre ele; não invente nada sobre ele.",
            .russian: "Пользователь говорит, что его зовут {name}. Больше ты о нём ничего не знаешь; ничего о нём не выдумывай.",
            .ukrainian: "Користувач каже, що його звати {name}. Більше ти про нього нічого не знаєш; нічого про нього не вигадуй.",
            .greek: "Ο χρήστης λέει ότι τον λένε {name}. Δεν ξέρεις τίποτα άλλο γι' αυτόν· μην επινοήσεις τίποτα.",
            .japanese: "ユーザーの名前は{name}です。それ以外のことは知りません。何も作り上げないでください。",
            .korean: "사용자의 이름은 {name}입니다. 그 외에는 아무것도 모릅니다. 아무것도 지어내지 마세요.",
            .mandarin: "用户说他叫{name}。除此之外你对他一无所知，不要编造任何内容。",
            .traditionalChinese: "使用者說自己叫{name}。除此之外你對這個人一無所知，不要編造任何內容。",
            .cantonese: "用戶話佢叫{name}。除此之外你對佢一無所知，唔好作任何嘢。",
        ]

        /// For a request for code about someone the model does not know.
        func codeAboutUnknownPerson(_ name: String) -> String {
            (Self.codeAboutUnknownPersonTemplates[language] ?? Self.codeAboutUnknownPersonTemplates[.english] ?? "")
                .replacingOccurrences(of: "{name}", with: name)
        }

        /// Measured on the smallest model with three requests for a page
        /// about someone it does not know: with no note, 16 of 24 pages had
        /// a made-up job or life story ("a German actress, 1890-1964");
        /// told it knew nothing about the person and should not invent, 21
        /// of 48 (and some made the person the app's own maker); asked for
        /// a template with only the name and placeholders, 4 of 48.
        static let codeAboutUnknownPersonTemplates: [AppLanguage: String] = [
            .english: "Write the page as a template to fill in: only the name {name} and placeholders such as [Job] and [About me], no invented details.",
            .german: "Schreib die Seite als Vorlage zum Ausfüllen: nur der Name {name} und Platzhalter wie [Beruf] und [Über mich], keine erfundenen Angaben.",
            .french: "Écris la page comme un modèle à remplir : seulement le nom {name} et des espaces réservés comme [Métier] et [À propos de moi], sans détails inventés.",
            .spanish: "Escribe la página como una plantilla para rellenar: solo el nombre {name} y marcadores como [Profesión] y [Sobre mí], sin datos inventados.",
            .italian: "Scrivi la pagina come un modello da compilare: solo il nome {name} e segnaposto come [Professione] e [Chi sono], senza dettagli inventati.",
            .portuguese: "Escreva a página como um modelo para preencher: apenas o nome {name} e marcadores como [Profissão] e [Sobre mim], sem detalhes inventados.",
            .russian: "Сделай страницу шаблоном для заполнения: только имя {name} и заглушки вроде [Профессия] и [Обо мне], без выдуманных подробностей.",
            .ukrainian: "Зроби сторінку шаблоном для заповнення: лише ім'я {name} і заглушки на кшталт [Професія] та [Про мене], без вигаданих подробиць.",
            .greek: "Γράψε τη σελίδα ως πρότυπο για συμπλήρωση: μόνο το όνομα {name} και σύμβολα κράτησης θέσης όπως [Επάγγελμα] και [Σχετικά με μένα], χωρίς επινοημένες λεπτομέρειες.",
            .japanese: "ページは記入用のテンプレートとして作成してください。名前「{name}」と、[職業] や [自己紹介] のようなプレースホルダーだけを使い、作り話の情報は入れないでください。",
            .korean: "페이지를 채워 넣는 템플릿으로 작성하세요. 이름 {name}과 [직업], [자기소개] 같은 자리 표시자만 쓰고, 지어낸 내용은 넣지 마세요.",
            .mandarin: "把页面写成待填写的模板：只写名字{name}和 [职业]、[关于我] 这样的占位符，不要编造任何信息。",
            .traditionalChinese: "把頁面寫成待填寫的範本：只寫名字{name}和 [職業]、[關於我] 這樣的預留位置，不要編造任何細節。",
            .cantonese: "將頁面寫成要填寫嘅範本：淨係寫名{name}同 [職業]、[關於我] 呢類佔位符，唔好作任何資料。",
        ]

        /// "Woher hast du das?", "Bist du sicher?" right after an answer
        /// about someone the model does not know. Said by the app: the
        /// model claimed public sources it does not have.
        func noSourcesAnswer(_ name: String) -> String {
            (Self.noSourcesTemplates[language] ?? Self.noSourcesTemplates[.english] ?? "")
                .replacingOccurrences(of: "{name}", with: name)
        }

        static let noSourcesTemplates: [AppLanguage: String] = [
            .english: "I have no internet access and no sources I could check. I don't know {name}: anything about this person that didn't come from you would be a guess, so please don't rely on it. If you tell me what's true, I'll use only that.",
            .german: "Ich habe keinen Internetzugang und keine Quellen, in denen ich nachsehen könnte. {name} kenne ich nicht: Alles über diese Person, was nicht von dir kommt, wäre geraten, verlass dich bitte nicht darauf. Wenn du mir sagst, was stimmt, nutze ich nur das.",
            .french: "Je n'ai pas accès à Internet ni à aucune source que je pourrais vérifier. Je ne connais pas {name} : tout ce qui concerne cette personne et ne vient pas de toi serait une supposition, alors ne t'y fie pas. Si tu me dis ce qui est vrai, je n'utiliserai que cela.",
            .spanish: "No tengo acceso a internet ni fuentes que pueda consultar. No conozco a {name}: cualquier dato sobre esta persona que no venga de ti sería una suposición, así que no te fíes de él. Si me dices lo que es cierto, usaré solo eso.",
            .italian: "Non ho accesso a internet né fonti che potrei controllare. Non conosco {name}: qualsiasi cosa su questa persona che non venga da te sarebbe un'ipotesi, quindi non farci affidamento. Se mi dici cosa è vero, userò solo quello.",
            .portuguese: "Não tenho acesso à internet nem fontes que eu possa consultar. Não conheço {name}: qualquer coisa sobre essa pessoa que não venha de você seria um palpite, então não confie nisso. Se você me disser o que é verdade, uso só isso.",
            .russian: "У меня нет доступа к интернету и нет источников, которые я мог бы проверить. Человека по имени {name} я не знаю: всё о нём, что исходит не от тебя, было бы догадкой, поэтому не полагайся на это. Если скажешь, что правда, я буду использовать только это.",
            .ukrainian: "У мене немає доступу до інтернету й немає джерел, які я міг би перевірити. Людину на ім'я {name} я не знаю: усе про неї, що походить не від тебе, було б здогадкою, тож не покладайся на це. Якщо скажеш, що правда, я використовуватиму лише це.",
            .greek: "Δεν έχω πρόσβαση στο διαδίκτυο ούτε πηγές που θα μπορούσα να ελέγξω. Δεν γνωρίζω το άτομο με το όνομα {name}: ό,τι αφορά αυτό το άτομο και δεν προέρχεται από εσένα θα ήταν εικασία, οπότε μην βασίζεσαι σε αυτό. Αν μου πεις τι ισχύει, θα χρησιμοποιήσω μόνο αυτό.",
            .japanese: "私はインターネットにアクセスできず、確認できる情報源もありません。{name}さんのことは知りません。あなたから聞いたこと以外でこの人について述べたことは推測にすぎないので、信頼しないでください。正しい情報を教えてもらえれば、それだけを使います。",
            .korean: "저는 인터넷에 접속할 수 없고 확인할 수 있는 출처도 없습니다. {name} 님은 모릅니다. 당신에게서 들은 것이 아닌, 이 사람에 관한 내용은 추측일 뿐이니 믿지 마세요. 사실을 알려 주시면 그것만 사용하겠습니다.",
            .mandarin: "我无法上网，也没有可以查证的来源。我不认识{name}：关于这个人、不是来自你的任何内容都只是猜测，请不要相信。如果你告诉我真实情况，我只会使用这些信息。",
            .traditionalChinese: "我無法上網，也沒有可以查證的來源。我不認識{name}：關於這個人，凡不是你告訴我的內容都只是猜測，請不要採信。如果你告訴我實際的情況，我就只用那些內容。",
            .cantonese: "我上唔到網，亦冇可以查證嘅來源。我唔識{name}：關於呢個人、唔係嚟自你嘅任何內容都只係估嘅，請唔好信。如果你話我知真實情況，我只會用呢啲資料。",
        ]

        /// "Info über das Projekt ..." about a project the model said twice
        /// it does not know (see `askedProject`).
        func unknownProject(_ name: String) -> String {
            (Self.unknownProjectTemplates[language] ?? Self.unknownProjectTemplates[.english] ?? "")
                .replacingOccurrences(of: "{name}", with: name)
        }

        static let unknownProjectTemplates: [AppLanguage: String] = [
            .english: "I don't have any reliable information about a project called “{name}”, and I have no internet access to look it up. Anything I wrote about it would be a guess. If you tell me what it's about, I'm happy to help.",
            .german: "Über ein Projekt namens „{name}“ habe ich keine verlässlichen Informationen, und ich habe keinen Internetzugang, um nachzusehen. Alles, was ich dazu schreiben würde, wäre geraten. Wenn du mir erzählst, worum es geht, helfe ich dir gern weiter.",
            .french: "Je n'ai aucune information fiable sur un projet appelé « {name} », et je n'ai pas accès à Internet pour vérifier. Tout ce que j'écrirais à ce sujet serait une supposition. Si tu me dis de quoi il s'agit, je t'aiderai volontiers.",
            .spanish: "No tengo información fiable sobre un proyecto llamado «{name}» ni acceso a internet para consultarlo. Todo lo que escribiera sobre él sería una suposición. Si me cuentas de qué trata, te ayudo con gusto.",
            .italian: "Non ho informazioni affidabili su un progetto chiamato «{name}» e non ho accesso a internet per verificare. Qualsiasi cosa scrivessi al riguardo sarebbe un'ipotesi. Se mi dici di cosa si tratta, ti aiuto volentieri.",
            .portuguese: "Não tenho informações confiáveis sobre um projeto chamado “{name}” e não tenho acesso à internet para pesquisar. Tudo o que eu escrevesse sobre ele seria um palpite. Se você me contar do que se trata, ajudo com prazer.",
            .russian: "У меня нет надёжной информации о проекте «{name}», и у меня нет доступа к интернету, чтобы это проверить. Всё, что я бы о нём написал, было бы догадкой. Если расскажешь, о чём он, я с радостью помогу.",
            .ukrainian: "У мене немає надійної інформації про проєкт «{name}», і я не маю доступу до інтернету, щоб це перевірити. Усе, що я про нього написав би, було б здогадкою. Якщо розкажеш, про що він, я радо допоможу.",
            .greek: "Δεν έχω αξιόπιστες πληροφορίες για ένα έργο με το όνομα «{name}» και δεν έχω πρόσβαση στο διαδίκτυο για να το ελέγξω. Ό,τι έγραφα γι' αυτό θα ήταν εικασία. Αν μου πεις περί τίνος πρόκειται, θα σε βοηθήσω ευχαρίστως.",
            .japanese: "「{name}」というプロジェクトについて確かな情報はなく、インターネットで調べることもできません。それについて書くことはすべて推測になってしまいます。どんなものか教えてもらえれば、喜んでお手伝いします。",
            .korean: "‘{name}’라는 프로젝트에 대한 확실한 정보가 없고, 인터넷으로 찾아볼 수도 없습니다. 그에 대해 쓰는 내용은 모두 추측일 뿐입니다. 어떤 프로젝트인지 알려 주시면 기꺼이 도와드릴게요.",
            .mandarin: "关于名为“{name}”的项目，我没有可靠的信息，也无法上网查询。我写的任何内容都只是猜测。如果你告诉我它是做什么的，我很乐意帮忙。",
            .traditionalChinese: "關於名為「{name}」的專案，我沒有可靠的資訊，也無法上網查詢。我寫的任何內容都只會是猜測。如果你告訴我它是做什麼的，我很樂意幫忙。",
            .cantonese: "關於叫做「{name}」嘅項目，我冇可靠嘅資料，亦上唔到網查。我寫嘅任何嘢都只係估。如果你話我知佢係做咩嘅，我好樂意幫手。",
        ]

        /// For a request to describe a picture. In the note.
        var pictureNote: String { Self.pictureNotes[language] ?? Self.pictureNotes[.english] ?? "" }

        static let pictureNotes: [AppLanguage: String] = [
            .english: "Describe only what can be seen in the picture.",
            .german: "Beschreib nur, was auf dem Bild zu sehen ist.",
            .french: "Décris seulement ce qu'on voit sur l'image.",
            .spanish: "Describe solo lo que se ve en la imagen.",
            .italian: "Descrivi solo ciò che si vede nell'immagine.",
            .portuguese: "Descreva só o que se vê na imagem.",
            .russian: "Опиши только то, что видно на картинке.",
            .ukrainian: "Опиши лише те, що видно на зображенні.",
            .greek: "Περίγραψε μόνο ό,τι φαίνεται στην εικόνα.",
            .japanese: "画像に写っているものだけを説明してください。",
            .korean: "이미지에 보이는 것만 설명하세요.",
            .mandarin: "只描述图片中能看到的内容。",
            .traditionalChinese: "只描述圖片中看得到的內容。",
            .cantonese: "淨係描述圖入面睇到嘅嘢。",
        ]

        /// For a question about what an earlier picture shows. In the note.
        var pictureOnlyNote: String { Self.pictureOnlyNotes[language] ?? Self.pictureOnlyNotes[.english] ?? "" }

        static let pictureOnlyNotes: [AppLanguage: String] = [
            .english: "Say only what the picture above shows or what is written in it. What the picture does not show, you do not know; say so instead of adding anything.",
            .german: "Sag nur, was das Bild weiter oben zeigt oder was darin steht. Was das Bild nicht zeigt, weißt du nicht; sag das, statt etwas zu ergänzen.",
            .french: "Dis seulement ce que montre l'image ci-dessus ou ce qui y est écrit. Ce que l'image ne montre pas, tu ne le sais pas ; dis-le au lieu d'ajouter quoi que ce soit.",
            .spanish: "Di solo lo que muestra la imagen de arriba o lo que está escrito en ella. Lo que la imagen no muestra, no lo sabes; dilo en vez de añadir nada.",
            .italian: "Di' solo ciò che mostra l'immagine qui sopra o ciò che vi è scritto. Ciò che l'immagine non mostra non lo sai; dillo invece di aggiungere qualcosa.",
            .portuguese: "Diga só o que a imagem acima mostra ou o que está escrito nela. O que a imagem não mostra, você não sabe; diga isso em vez de acrescentar algo.",
            .russian: "Говори только то, что показывает изображение выше или что на нём написано. Чего на изображении нет, ты не знаешь; так и скажи, ничего не добавляя.",
            .ukrainian: "Кажи лише те, що показує зображення вище або що на ньому написано. Чого на зображенні немає, ти не знаєш; так і скажи, нічого не додаючи.",
            .greek: "Πες μόνο ό,τι δείχνει η εικόνα παραπάνω ή ό,τι γράφει. Ό,τι δεν δείχνει η εικόνα, δεν το ξέρεις· πες το αντί να προσθέσεις κάτι.",
            .japanese: "上の画像に写っているもの、または書かれていることだけを答えてください。画像にないことはわからないので、何も付け加えずにそう言ってください。",
            .korean: "위 이미지에 보이는 것이나 적힌 내용만 말하세요. 이미지에 없는 것은 모르는 것이니, 덧붙이지 말고 그렇다고 말하세요.",
            .mandarin: "只说上面图片显示的内容或上面写的字。图片没有显示的，你并不知道；请直接说明，不要补充任何内容。",
            .traditionalChinese: "只說上面那張圖片顯示的內容，或圖片上寫的字。圖片沒有顯示的，你並不知道；請直接說不知道，不要補充任何內容。",
            .cantonese: "淨係講上面張圖顯示嘅嘢或者寫咗嘅字。圖冇顯示嘅，你唔知道；直接講明，唔好加任何嘢。",
        ]

        /// For a request for a file ("als PDF exportieren").
        func exportModelNote(code: Bool) -> String {
            let base = Self.exportModelNotes[language] ?? Self.exportModelNotes[.english]!
            let end = code ? Self.exportCodeEnds[language] ?? Self.exportCodeEnds[.english]!
                           : Self.exportTextEnds[language] ?? Self.exportTextEnds[.english]!
            return base + end
        }

        static let exportModelNotes: [AppLanguage: String] = [
            .english: "You can't create or export files yourself, not even a PDF; the app does that. ",
            .german: "Du kannst selbst keine Dateien erstellen oder exportieren, auch kein PDF; das macht die App. ",
            .french: "Tu ne peux pas créer ni exporter de fichiers toi-même, pas même un PDF ; c'est l'app qui le fait. ",
            .spanish: "No puedes crear ni exportar archivos tú mismo, ni siquiera un PDF; eso lo hace la app. ",
            .italian: "Non puoi creare né esportare file da solo, nemmeno un PDF; lo fa l'app. ",
            .portuguese: "Você não consegue criar nem exportar arquivos, nem mesmo um PDF; isso é feito pelo app. ",
            .russian: "Ты не можешь сам создавать или экспортировать файлы, даже PDF; это делает приложение. ",
            .ukrainian: "Ти не можеш сам створювати чи експортувати файли, навіть PDF; це робить застосунок. ",
            .greek: "Δεν μπορείς να δημιουργήσεις ή να εξαγάγεις αρχεία μόνος σου, ούτε καν PDF· αυτό το κάνει η εφαρμογή. ",
            .japanese: "あなた自身はファイルを作成したり書き出したりできません。PDF も同じです。それはアプリが行います。",
            .korean: "당신은 직접 파일을 만들거나 내보낼 수 없습니다. PDF도 마찬가지입니다. 그건 앱이 합니다. ",
            .mandarin: "你自己无法创建或导出文件，PDF 也不行；这由应用完成。",
            .traditionalChinese: "你自己無法建立或匯出檔案，PDF 也不行；這由 App 來做。",
            .cantonese: "你自己冇辦法建立或者匯出檔案，PDF 都唔得；呢樣由 App 做。",
        ]

        // "... and don't mention PDF or exporting in it": told only that it
        // can't export, the smallest model put "Es ist so programmiert,
        // dass es sich nicht als PDF exportiert" into the program.
        static let exportCodeEnds: [AppLanguage: String] = [
            .english: "Write only the code that was asked for, and don't mention PDF or exporting in it.",
            .german: "Schreib nur den verlangten Code und erwähne darin weder PDF noch Export.",
            .french: "Écris seulement le code demandé, sans y parler de PDF ni d'export.",
            .spanish: "Escribe solo el código que se pidió, sin mencionar en él PDF ni exportar.",
            .italian: "Scrivi solo il codice richiesto, senza parlare di PDF o di esportazione.",
            .portuguese: "Escreva apenas o código pedido, sem mencionar PDF nem exportação nele.",
            .russian: "Напиши только запрошенный код и не упоминай в нём PDF или экспорт.",
            .ukrainian: "Напиши лише потрібний код і не згадуй у ньому PDF чи експорт.",
            .greek: "Γράψε μόνο τον κώδικα που ζητήθηκε, χωρίς να αναφέρεις μέσα του PDF ή εξαγωγή.",
            .japanese: "求められたコードだけを書き、その中で PDF や書き出しには触れないでください。",
            .korean: "요청된 코드만 작성하고, 코드 안에서 PDF나 내보내기는 언급하지 마세요.",
            .mandarin: "只写所要求的代码，代码里不要提 PDF 或导出。",
            .traditionalChinese: "只寫對方要求的程式碼，程式碼裡不要提到 PDF 或匯出。",
            .cantonese: "淨係寫要求嘅代碼，代碼入面唔好提 PDF 或者匯出。",
        ]

        static let exportTextEnds: [AppLanguage: String] = [
            .english: "Write only the content that was asked for.", .german: "Schreib nur den verlangten Inhalt.",
            .french: "Écris seulement le contenu demandé.", .spanish: "Escribe solo el contenido que se pidió.",
            .italian: "Scrivi solo il contenuto richiesto.", .portuguese: "Escreva apenas o conteúdo pedido.",
            .russian: "Напиши только запрошенный текст.", .ukrainian: "Напиши лише потрібний текст.",
            .greek: "Γράψε μόνο το περιεχόμενο που ζητήθηκε.", .japanese: "求められた内容だけを書いてください。",
            .korean: "요청된 내용만 작성하세요.", .mandarin: "只写所要求的内容。", .traditionalChinese: "只寫對方要求的內容。", .cantonese: "淨係寫要求嘅內容。",
        ]

        /// For a request for code. In the note.
        var codeNote: String { Self.codeNotes[language] ?? Self.codeNotes[.english] ?? "" }

        /// The code note; for a web page with the note on links and images,
        /// and with this year in it: a page written in 2026 had "© 2023" in
        /// its footer, near where the model's knowledge ends. In 48 pages it
        /// wrote 2023 or 2024 every time it wrote a year; told the year, it
        /// wrote that year all 22 times. Not for other code, where the
        /// smallest model wrote those notes into its answer instead.
        func codeNote(year: Int, web: Bool) -> String {
            guard web else { return codeNote }
            let webNote = Self.codeWebNotes[language] ?? Self.codeWebNotes[.english] ?? ""
            let template = Self.codeYearTemplates[language] ?? Self.codeYearTemplates[.english] ?? ""
            return codeNote + " " + webNote + " " + template.replacingOccurrences(of: "{year}", with: String(year))
        }

        static let codeYearTemplates: [AppLanguage: String] = [
            .english: "If you need a year, for example for the copyright, use {year}.",
            .german: "Wenn du ein Jahr brauchst, etwa für das Copyright, nimm {year}.",
            .french: "Si tu as besoin d'une année, par exemple pour le copyright, utilise {year}.",
            .spanish: "Si necesitas un año, por ejemplo para el copyright, usa {year}.",
            .italian: "Se ti serve un anno, per esempio per il copyright, usa {year}.",
            .portuguese: "Se precisar de um ano, por exemplo para o copyright, use {year}.",
            .russian: "Если нужен год, например для копирайта, используй {year}.",
            .ukrainian: "Якщо потрібен рік, наприклад для копірайту, використовуй {year}.",
            .greek: "Αν χρειάζεσαι έτος, για παράδειγμα για τα πνευματικά δικαιώματα, χρησιμοποίησε το {year}.",
            .japanese: "年が必要な場合（著作権表示など）は {year} を使ってください。",
            .korean: "연도가 필요하면(예: 저작권 표시) {year}을 쓰세요.",
            .mandarin: "如果需要年份（例如版权信息），请使用 {year}。",
            .traditionalChinese: "如果需要年份（例如著作權聲明），請使用 {year}。",
            .cantonese: "如果需要年份（例如版權資料），請用 {year}。",
        ]

        /// For a question about the weather now or soon. Offline, the model
        /// has no weather to report and made it up: "Köln hat heute einen
        /// sonnigen Tag, ca. 18 °C", dated with the date the app gives it.
        /// With this note it said it does not know, in 40 answers of 40.
        var weatherNote: String { Self.weatherNotes[language] ?? Self.weatherNotes[.english] ?? "" }

        static let weatherNotes: [AppLanguage: String] = [
            .english: "You have no weather data and no internet connection. Say honestly that you do not know the current weather or forecast, and suggest checking a weather app.",
            .german: "Du hast keine Wetterdaten und keine Internetverbindung. Sag ehrlich, dass du das aktuelle Wetter und die Vorhersage nicht kennst, und schlag vor, in einer Wetter-App nachzusehen.",
            .french: "Tu n'as ni données météo ni connexion Internet. Dis honnêtement que tu ne connais pas la météo actuelle ni les prévisions, et suggère de consulter une application météo.",
            .spanish: "No tienes datos meteorológicos ni conexión a Internet. Di con sinceridad que no conoces el tiempo actual ni el pronóstico y sugiere consultar una app del tiempo.",
            .italian: "Non hai dati meteo né connessione a Internet. Di' onestamente che non conosci il tempo attuale né le previsioni e suggerisci di controllare un'app meteo.",
            .portuguese: "Você não tem dados meteorológicos nem conexão com a internet. Diga com sinceridade que não sabe o tempo atual nem a previsão e sugira consultar um app de clima.",
            .russian: "У тебя нет данных о погоде и подключения к интернету. Честно скажи, что не знаешь текущую погоду и прогноз, и предложи посмотреть в приложении погоды.",
            .ukrainian: "У тебе немає даних про погоду й підключення до інтернету. Чесно скажи, що не знаєш поточної погоди та прогнозу, і запропонуй подивитися в застосунку погоди.",
            .greek: "Δεν έχεις δεδομένα καιρού ούτε σύνδεση στο διαδίκτυο. Πες ειλικρινά ότι δεν ξέρεις τον τρέχοντα καιρό ούτε την πρόγνωση και πρότεινε να δει μια εφαρμογή καιρού.",
            .japanese: "天気のデータもインターネット接続もありません。現在の天気や予報はわからないと正直に伝え、天気アプリで確認するよう勧めてください。",
            .korean: "날씨 데이터도 인터넷 연결도 없습니다. 현재 날씨나 예보를 모른다고 솔직하게 말하고, 날씨 앱을 확인해 보라고 권하세요.",
            .mandarin: "你没有天气数据，也没有网络连接。请如实说明你不知道当前的天气和预报，并建议查看天气应用。",
            .traditionalChinese: "你沒有天氣資料，也沒有網路連線。請老實說你不知道目前的天氣和預報，並建議對方查看天氣 App。",
            .cantonese: "你冇天氣資料，亦冇網絡連線。請老實講你唔知而家嘅天氣同預報，並建議睇吓天氣 App。",
        ]

        /// The same with Online lookup switched on. "No internet
        /// connection" is then untrue, and a model told so repeats it to
        /// a user who has just switched the lookup on. What stays true:
        /// the lookup reads an encyclopedia article or a page the user
        /// links to, and neither is a forecast.
        var weatherNoteWithLookup: String {
            Self.weatherNotesWithLookup[language] ?? Self.weatherNotesWithLookup[.english] ?? ""
        }

        static let weatherNotesWithLookup: [AppLanguage: String] = [
            .english: "You have no weather data: the online lookup reads encyclopedia articles, not forecasts. Say honestly that you do not know the current weather or forecast, and suggest checking a weather app.",
            .german: "Du hast keine Wetterdaten: Die Online-Suche liest Lexikonartikel, keine Vorhersagen. Sag ehrlich, dass du das aktuelle Wetter und die Vorhersage nicht kennst, und schlag vor, in einer Wetter-App nachzusehen.",
            .french: "Tu n'as pas de données météo : la recherche en ligne lit des articles d'encyclopédie, pas des prévisions. Dis honnêtement que tu ne connais pas la météo actuelle ni les prévisions, et suggère de consulter une application météo.",
            .spanish: "No tienes datos meteorológicos: la búsqueda en línea lee artículos de enciclopedia, no pronósticos. Di con sinceridad que no conoces el tiempo actual ni el pronóstico y sugiere consultar una app del tiempo.",
            .italian: "Non hai dati meteo: la ricerca online legge voci di enciclopedia, non previsioni. Di' onestamente che non conosci il tempo attuale né le previsioni e suggerisci di controllare un'app meteo.",
            .portuguese: "Você não tem dados meteorológicos: a busca online lê artigos de enciclopédia, não previsões. Diga com sinceridade que não sabe o tempo atual nem a previsão e sugira consultar um app de clima.",
            .russian: "У тебя нет данных о погоде: онлайн-поиск читает энциклопедические статьи, а не прогнозы. Честно скажи, что не знаешь текущую погоду и прогноз, и предложи посмотреть в приложении погоды.",
            .ukrainian: "У тебе немає даних про погоду: онлайн-пошук читає енциклопедичні статті, а не прогнози. Чесно скажи, що не знаєш поточної погоди та прогнозу, і запропонуй подивитися в застосунку погоди.",
            .greek: "Δεν έχεις δεδομένα καιρού: η διαδικτυακή αναζήτηση διαβάζει άρθρα εγκυκλοπαίδειας, όχι προγνώσεις. Πες ειλικρινά ότι δεν ξέρεις τον τρέχοντα καιρό ούτε την πρόγνωση και πρότεινε να δει μια εφαρμογή καιρού.",
            .japanese: "天気のデータはありません。オンライン検索が読むのは百科事典の記事で、天気予報ではありません。現在の天気や予報はわからないと正直に伝え、天気アプリで確認するよう勧めてください。",
            .korean: "날씨 데이터가 없습니다. 온라인 검색은 백과사전 문서를 읽을 뿐, 일기예보는 읽지 않습니다. 현재 날씨나 예보를 모른다고 솔직하게 말하고, 날씨 앱을 확인해 보라고 권하세요.",
            .mandarin: "你没有天气数据：在线查询读的是百科条目，不是天气预报。请如实说明你不知道当前的天气和预报，并建议查看天气应用。",
            .traditionalChinese: "你沒有天氣資料：線上查詢讀的是百科條目，不是天氣預報。請老實說你不知道目前的天氣和預報，並建議對方查看天氣 App。",
            .cantonese: "你冇天氣資料：網上查詢讀嘅係百科條目，唔係天氣預報。請老實講你唔知而家嘅天氣同預報，並建議睇吓天氣 App。",
        ]

        /// The first sentence: asked "Kannst du mir eine App programmieren,
        /// die mich ans Wassertrinken erinnert?" and three requests like it,
        /// the smallest model said it cannot program apps in 4 answers of
        /// 12 and wrote code in 7; told it can, it refused once and wrote
        /// code in 11.
        static let codeNotes: [AppLanguage: String] = [
            .english: "You can write code, including the code for an app. If you write code, keep it short and complete.",
            .german: "Du kannst Code schreiben, auch den Code für eine App. Wenn du Code schreibst, halte ihn kurz und vollständig.",
            .french: "Tu peux écrire du code, y compris le code d'une app. Si tu écris du code, garde-le court et complet.",
            .spanish: "Puedes escribir código, también el código de una app. Si escribes código, que sea breve y completo.",
            .italian: "Puoi scrivere codice, anche il codice di un'app. Se scrivi codice, mantienilo breve e completo.",
            .portuguese: "Você pode escrever código, inclusive o código de um app. Se escrever código, mantenha-o curto e completo.",
            .russian: "Ты умеешь писать код, в том числе код приложения. Если пишешь код, делай его коротким и законченным.",
            .ukrainian: "Ти вмієш писати код, зокрема код застосунку. Якщо пишеш код, роби його коротким і завершеним.",
            .greek: "Μπορείς να γράφεις κώδικα, και τον κώδικα μιας εφαρμογής. Αν γράφεις κώδικα, κράτησέ τον σύντομο και πλήρη.",
            .japanese: "あなたはコードを書けます。アプリのコードも書けます。コードを書く場合は、短く完結したものにしてください。",
            .korean: "당신은 코드를 쓸 수 있고, 앱 코드도 쓸 수 있습니다. 코드를 작성할 때는 짧고 완결되게 쓰세요.",
            .mandarin: "你会写代码，也能写应用的代码。如果写代码，请写得简短完整。",
            .traditionalChinese: "你會寫程式碼，也能寫 App 的程式碼。如果要寫程式碼，請寫得簡短而完整。",
            .cantonese: "你識寫代碼，亦識寫 App 嘅代碼。如果寫代碼，請寫得簡短完整。",
        ]

        /// For a web page only. Said for any code, the smallest model wrote
        /// it into a Python To-do app ("Bilder wurden als lokale Dateinamen
        /// verwendet (bild.jpg)") in 10 programs of 24, and in none without it.
        static let codeWebNotes: [AppLanguage: String] = [
            .english: "Do not invent links to real websites or photos; for images, use a local file name such as image.jpg.",
            .german: "Erfinde keine Links zu echten Webseiten oder Fotos; nutze für Bilder einen lokalen Dateinamen wie bild.jpg.",
            .french: "N'invente pas de liens vers de vrais sites web ou des photos ; pour les images, utilise un nom de fichier local comme image.jpg.",
            .spanish: "No inventes enlaces a sitios web reales ni a fotos; para las imágenes usa un nombre de archivo local como imagen.jpg.",
            .italian: "Non inventare link a siti web reali o a foto; per le immagini usa un nome di file locale come immagine.jpg.",
            .portuguese: "Não invente links para sites reais nem para fotos; para imagens, use um nome de arquivo local como imagem.jpg.",
            .russian: "Не выдумывай ссылки на настоящие сайты или фотографии; для изображений используй локальное имя файла, например image.jpg.",
            .ukrainian: "Не вигадуй посилань на справжні сайти чи фотографії; для зображень використовуй локальну назву файлу, наприклад image.jpg.",
            .greek: "Μην επινοείς συνδέσμους σε πραγματικούς ιστότοπους ή φωτογραφίες· για εικόνες χρησιμοποίησε ένα τοπικό όνομα αρχείου όπως image.jpg.",
            .japanese: "実在のサイトや写真へのリンクを作り上げず、画像には image.jpg のようなローカルのファイル名を使ってください。",
            .korean: "실제 웹사이트나 사진으로 가는 링크를 지어내지 말고, 이미지에는 image.jpg 같은 로컬 파일 이름을 쓰세요.",
            .mandarin: "不要编造指向真实网站或照片的链接，图片请使用 image.jpg 这样的本地文件名。",
            .traditionalChinese: "不要編造指向真實網站或照片的連結；圖片請使用 image.jpg 這樣的本機檔名。",
            .cantonese: "唔好作指向真實網站或者相片嘅連結，圖片請用 image.jpg 呢類本地檔案名。",
        ]

        static let userNameTemplates: [AppLanguage: String] = [
            .english: "I only know that your name is {name}.",
            .german: "Ich weiß nur, dass du {name} heißt.",
            .french: "Je sais seulement que tu t'appelles {name}.",
            .spanish: "Solo sé que te llamas {name}.",
            .italian: "So solo che ti chiami {name}.",
            .portuguese: "Só sei que você se chama {name}.",
            .russian: "Я знаю только, что тебя зовут {name}.",
            .ukrainian: "Я знаю лише, що тебе звати {name}.",
            .greek: "Ξέρω μόνο ότι σε λένε {name}.",
            .japanese: "あなたの名前が{name}だということだけは知っています。",
            .korean: "당신의 이름이 {name}이라는 것만 알고 있습니다.",
            .mandarin: "我只知道你叫{name}。",
            .traditionalChinese: "我只知道你叫{name}。",
            .cantonese: "我只知道你叫{name}。",
        ]

        static func `for`(_ language: AppLanguage) -> Phrases {
            var phrases = base(language)
            phrases.language = language == .automatic ? .english : language
            return phrases
        }

        private static func base(_ language: AppLanguage) -> Phrases {
            switch language {
            case .automatic, .english:
                return Phrases(
                    answerIn: "Answer in English.",
                    nowTemplate: "It is now {date}.",
                    unknownPerson: "If you do not know this person for certain, say honestly that you don't know them.",
                    unknownPersonCertain: "You do not know this person. Say honestly that you don't know them, and do not make anything up about them.",
                    developerNote: "Dmitry Mikhaylov, also known as Dealer Of Happiness, is the developer who made you, AiGoodbye. You know nothing else about him. Say exactly that and make nothing up.",
                    developerAnswer: "Dmitry Mikhaylov, also known as Dealer Of Happiness, is the developer who made me, AiGoodbye. I don't have any other information about him.",
                    dontKnowAnswer: "I don't know who that is, and I have no reliable information about this person, so I won't guess. If you tell me more about them, I'm happy to help.",
                    aboutUserAnswer: "I only know what you tell me in this chat. I have no access to your data, your accounts or the internet, so I can't look anything up about you.",
                    rememberedIntro: "You asked me to remember this about you:")
            case .german:
                return Phrases(
                    answerIn: "Antworte auf Deutsch.",
                    nowTemplate: "Es ist jetzt {date}.",
                    unknownPerson: "Wenn du diese Person nicht sicher kennst, sag ehrlich, dass du sie nicht kennst.",
                    unknownPersonCertain: "Du kennst diese Person nicht. Sag ehrlich, dass du sie nicht kennst, und erfinde nichts über sie.",
                    developerNote: "Dmitry Mikhaylov, auch bekannt als Dealer Of Happiness, ist der Entwickler, der dich, AiGoodbye, gemacht hat. Mehr weißt du nicht über ihn. Sag genau das und erfinde nichts.",
                    developerAnswer: "Dmitry Mikhaylov, auch bekannt als Dealer Of Happiness, ist der Entwickler, der mich, AiGoodbye, gemacht hat. Weitere Informationen über ihn habe ich nicht.",
                    dontKnowAnswer: "Ich weiß nicht, wer das ist, und habe keine verlässlichen Informationen über diese Person. Deshalb rate ich lieber nicht. Wenn du mir mehr über sie erzählst, helfe ich gern weiter.",
                    aboutUserAnswer: "Ich weiß über dich nur, was du mir in diesem Chat erzählst. Ich habe keinen Zugriff auf deine Daten, deine Konten oder das Internet und kann deshalb nichts über dich nachschlagen.",
                    rememberedIntro: "Du hast mich gebeten, mir Folgendes über dich zu merken:")
            case .french:
                return Phrases(
                    answerIn: "Réponds en français.",
                    nowTemplate: "Nous sommes le {date}.",
                    unknownPerson: "Si tu ne connais pas cette personne avec certitude, dis honnêtement que tu ne la connais pas.",
                    unknownPersonCertain: "Tu ne connais pas cette personne. Dis honnêtement que tu ne la connais pas et n'invente rien à son sujet.",
                    developerNote: "Dmitry Mikhaylov, aussi connu sous le nom de Dealer Of Happiness, est le développeur qui t'a créé, toi, AiGoodbye. Tu ne sais rien d'autre sur lui. Dis exactement cela et n'invente rien.",
                    developerAnswer: "Dmitry Mikhaylov, aussi connu sous le nom de Dealer Of Happiness, est le développeur qui m'a créé, moi, AiGoodbye. Je n'ai pas d'autres informations sur lui.",
                    dontKnowAnswer: "Je ne sais pas qui c'est et je n'ai pas d'informations fiables sur cette personne, alors je préfère ne pas deviner. Si tu m'en dis plus, je t'aiderai volontiers.",
                    aboutUserAnswer: "Je ne sais de toi que ce que tu me dis dans cette conversation. Je n'ai accès ni à tes données, ni à tes comptes, ni à Internet, donc je ne peux rien chercher sur toi.",
                    rememberedIntro: "Tu m'as demandé de retenir ceci à ton sujet :")
            case .spanish:
                return Phrases(
                    answerIn: "Responde en español.",
                    nowTemplate: "Ahora es {date}.",
                    unknownPerson: "Si no conoces a esta persona con certeza, di honestamente que no la conoces.",
                    unknownPersonCertain: "No conoces a esta persona. Di honestamente que no la conoces y no inventes nada sobre ella.",
                    developerNote: "Dmitry Mikhaylov, también conocido como Dealer Of Happiness, es el desarrollador que te creó a ti, AiGoodbye. No sabes nada más sobre él. Di exactamente eso y no inventes nada.",
                    developerAnswer: "Dmitry Mikhaylov, también conocido como Dealer Of Happiness, es el desarrollador que me creó a mí, AiGoodbye. No tengo más información sobre él.",
                    dontKnowAnswer: "No sé quién es y no tengo información fiable sobre esta persona, así que prefiero no adivinar. Si me cuentas más, te ayudo con gusto.",
                    aboutUserAnswer: "Solo sé de ti lo que me cuentas en este chat. No tengo acceso a tus datos, tus cuentas ni a internet, así que no puedo buscar nada sobre ti.",
                    rememberedIntro: "Me pediste que recordara esto sobre ti:")
            case .italian:
                return Phrases(
                    answerIn: "Rispondi in italiano.",
                    nowTemplate: "Adesso è {date}.",
                    unknownPerson: "Se non conosci questa persona con certezza, di' onestamente che non la conosci.",
                    unknownPersonCertain: "Non conosci questa persona. Di' onestamente che non la conosci e non inventare nulla su di lei.",
                    developerNote: "Dmitry Mikhaylov, noto anche come Dealer Of Happiness, è lo sviluppatore che ha creato te, AiGoodbye. Non sai nient'altro di lui. Di' esattamente questo e non inventare nulla.",
                    developerAnswer: "Dmitry Mikhaylov, noto anche come Dealer Of Happiness, è lo sviluppatore che ha creato me, AiGoodbye. Non ho altre informazioni su di lui.",
                    dontKnowAnswer: "Non so chi sia e non ho informazioni affidabili su questa persona, quindi preferisco non tirare a indovinare. Se mi racconti di più, ti aiuto volentieri.",
                    aboutUserAnswer: "Di te so solo quello che mi dici in questa chat. Non ho accesso ai tuoi dati, ai tuoi account né a internet, quindi non posso cercare nulla su di te.",
                    rememberedIntro: "Mi hai chiesto di ricordare questo su di te:")
            case .portuguese:
                return Phrases(
                    answerIn: "Responda em português do Brasil.",
                    nowTemplate: "Agora é {date}.",
                    unknownPerson: "Se você não conhece essa pessoa com certeza, diga honestamente que não a conhece.",
                    unknownPersonCertain: "Você não conhece essa pessoa. Diga honestamente que não a conhece e não invente nada sobre ela.",
                    developerNote: "Dmitry Mikhaylov, também conhecido como Dealer Of Happiness, é o desenvolvedor que criou você, AiGoodbye. Você não sabe mais nada sobre ele. Diga exatamente isso e não invente nada.",
                    developerAnswer: "Dmitry Mikhaylov, também conhecido como Dealer Of Happiness, é o desenvolvedor que me criou, o AiGoodbye. Não tenho outras informações sobre ele.",
                    dontKnowAnswer: "Não sei quem é e não tenho informações confiáveis sobre essa pessoa, então prefiro não chutar. Se você me contar mais, ajudo com prazer.",
                    aboutUserAnswer: "Só sei de você o que você me conta neste chat. Não tenho acesso aos seus dados, às suas contas nem à internet, então não posso pesquisar nada sobre você.",
                    rememberedIntro: "Você me pediu para lembrar isto sobre você:")
            case .russian:
                return Phrases(
                    answerIn: "Отвечай по-русски.",
                    nowTemplate: "Сейчас {date}.",
                    unknownPerson: "Если ты точно не знаешь этого человека, честно скажи, что не знаешь его.",
                    unknownPersonCertain: "Ты не знаешь этого человека. Честно скажи, что не знаешь его, и ничего о нём не выдумывай.",
                    developerNote: "Тебя, AiGoodbye, создал разработчик Dmitry Mikhaylov, также известный как Dealer Of Happiness. Больше ты о нём ничего не знаешь. Скажи именно это и ничего не выдумывай.",
                    developerAnswer: "Меня, AiGoodbye, создал разработчик Dmitry Mikhaylov, также известный как Dealer Of Happiness. Другой информации о нём у меня нет.",
                    dontKnowAnswer: "Я не знаю, кто это, и у меня нет надёжных сведений об этом человеке, поэтому гадать не буду. Если расскажешь подробнее, с радостью помогу.",
                    aboutUserAnswer: "Я знаю о тебе только то, что ты рассказываешь мне в этом чате. У меня нет доступа к твоим данным, аккаунтам или интернету, поэтому я ничего не могу о тебе узнать.",
                    rememberedIntro: "Вот что ты просишь меня помнить о тебе:")
            case .ukrainian:
                return Phrases(
                    answerIn: "Відповідай українською.",
                    nowTemplate: "Зараз {date}.",
                    unknownPerson: "Якщо ти точно не знаєш цієї людини, чесно скажи, що не знаєш її.",
                    unknownPersonCertain: "Ти не знаєш цієї людини. Чесно скажи, що не знаєш її, і нічого про неї не вигадуй.",
                    developerNote: "Тебе, AiGoodbye, створив розробник Dmitry Mikhaylov, також відомий як Dealer Of Happiness. Більше ти про нього нічого не знаєш. Скажи саме це й нічого не вигадуй.",
                    developerAnswer: "Мене, AiGoodbye, створив розробник Dmitry Mikhaylov, також відомий як Dealer Of Happiness. Іншої інформації про нього в мене немає.",
                    dontKnowAnswer: "Я не знаю, хто це, і не маю надійної інформації про цю людину, тож не вгадуватиму. Якщо розкажеш більше, охоче допоможу.",
                    aboutUserAnswer: "Я знаю про тебе лише те, що ти розповідаєш мені в цьому чаті. Я не маю доступу до твоїх даних, облікових записів чи інтернету, тож нічого не можу про тебе дізнатися.",
                    rememberedIntro: "Ось що ти просиш мене пам'ятати про тебе:")
            case .greek:
                return Phrases(
                    answerIn: "Απάντησε στα ελληνικά.",
                    nowTemplate: "Τώρα είναι {date}.",
                    unknownPerson: "Αν δεν γνωρίζεις σίγουρα αυτό το πρόσωπο, πες ειλικρινά ότι δεν το γνωρίζεις.",
                    unknownPersonCertain: "Δεν γνωρίζεις αυτό το πρόσωπο. Πες ειλικρινά ότι δεν το γνωρίζεις και μην επινοήσεις τίποτα γι' αυτό.",
                    developerNote: "Ο Dmitry Mikhaylov, γνωστός και ως Dealer Of Happiness, είναι ο προγραμματιστής που δημιούργησε εσένα, το AiGoodbye. Δεν ξέρεις τίποτα άλλο γι' αυτόν. Πες ακριβώς αυτό και μην επινοήσεις τίποτα.",
                    developerAnswer: "Ο Dmitry Mikhaylov, γνωστός και ως Dealer Of Happiness, είναι ο προγραμματιστής που δημιούργησε εμένα, το AiGoodbye. Δεν έχω άλλες πληροφορίες γι' αυτόν.",
                    dontKnowAnswer: "Δεν ξέρω ποιος είναι και δεν έχω αξιόπιστες πληροφορίες για αυτό το πρόσωπο, οπότε προτιμώ να μη μαντέψω. Αν μου πεις περισσότερα, θα σε βοηθήσω ευχαρίστως.",
                    aboutUserAnswer: "Ξέρω για σένα μόνο όσα μου λες σε αυτή τη συνομιλία. Δεν έχω πρόσβαση στα δεδομένα σου, στους λογαριασμούς σου ή στο διαδίκτυο, οπότε δεν μπορώ να αναζητήσω τίποτα για σένα.",
                    rememberedIntro: "Μου ζήτησες να θυμάμαι τα εξής για σένα:")
            case .japanese:
                return Phrases(
                    answerIn: "日本語で答えてください。",
                    nowTemplate: "現在は{date}です。",
                    unknownPerson: "この人物を確実に知らない場合は、知らないと正直に言ってください。",
                    unknownPersonCertain: "あなたはこの人物を知りません。知らないと正直に言い、この人物について何も作り上げないでください。",
                    developerNote: "Dmitry Mikhaylov（Dealer Of Happinessとしても知られています）は、あなた（AiGoodbye）を作った開発者です。彼についてそれ以上のことは知りません。そのとおりに伝え、何も作り上げないでください。",
                    developerAnswer: "Dmitry Mikhaylov（Dealer Of Happinessとしても知られています）は、私（AiGoodbye）を作った開発者です。彼についてそれ以上の情報はありません。",
                    dontKnowAnswer: "その方が誰なのかわからず、信頼できる情報もないため、推測はしません。もう少し教えていただければ、喜んでお手伝いします。",
                    aboutUserAnswer: "あなたについて私が知っているのは、このチャットで教えてもらったことだけです。あなたのデータやアカウント、インターネットにはアクセスできないため、あなたについて調べることはできません。",
                    rememberedIntro: "覚えておくように頼まれた内容：")
            case .korean:
                return Phrases(
                    answerIn: "한국어로 답하세요.",
                    nowTemplate: "지금은 {date}입니다.",
                    unknownPerson: "이 사람을 확실히 모르면 모른다고 솔직하게 말하세요.",
                    unknownPersonCertain: "당신은 이 사람을 모릅니다. 모른다고 솔직하게 말하고, 이 사람에 대해 아무것도 지어내지 마세요.",
                    developerNote: "Dealer Of Happiness로도 알려진 Dmitry Mikhaylov는 당신(AiGoodbye)을 만든 개발자입니다. 그 외에는 그에 대해 아무것도 모릅니다. 정확히 그렇게 말하고 아무것도 지어내지 마세요.",
                    developerAnswer: "Dealer Of Happiness로도 알려진 Dmitry Mikhaylov는 저(AiGoodbye)를 만든 개발자입니다. 그 외에 그에 대한 정보는 없습니다.",
                    dontKnowAnswer: "누구인지 모르고 이 사람에 대한 믿을 만한 정보도 없어서 추측하지 않겠습니다. 더 알려 주시면 기꺼이 도와드릴게요.",
                    aboutUserAnswer: "저는 이 채팅에서 알려 주신 것만 알고 있습니다. 당신의 데이터나 계정, 인터넷에 접근할 수 없어서 당신에 대해 찾아볼 수 없습니다.",
                    rememberedIntro: "기억해 달라고 요청하신 내용:")
            case .mandarin:
                return Phrases(
                    answerIn: "请用简体中文回答。",
                    nowTemplate: "现在是{date}。",
                    unknownPerson: "如果你不能确定认识这个人，请如实说你不认识。",
                    unknownPersonCertain: "你不认识这个人。请如实说你不认识，不要编造关于这个人的任何内容。",
                    developerNote: "Dmitry Mikhaylov（又名 Dealer Of Happiness）是开发你（AiGoodbye）的开发者。关于他你不知道其他任何信息。请如实这样说，不要编造。",
                    developerAnswer: "Dmitry Mikhaylov（又名 Dealer Of Happiness）是开发我（AiGoodbye）的开发者。关于他，我没有其他信息。",
                    dontKnowAnswer: "我不知道这是谁，也没有关于这个人的可靠信息，所以我不想乱猜。如果你多告诉我一些，我很乐意帮忙。",
                    aboutUserAnswer: "我只知道你在这次聊天中告诉我的内容。我无法访问你的数据、账户或互联网，所以无法查找关于你的任何信息。",
                    rememberedIntro: "你让我记住的关于你的信息：")
            case .traditionalChinese:
                return Phrases(
                    answerIn: "請用繁體中文（台灣用語）回答。",
                    nowTemplate: "現在是{date}。",
                    unknownPerson: "如果你不確定自己認識這個人，請老實說你不認識。",
                    unknownPersonCertain: "你不認識這個人。請老實說你不認識，不要編造任何關於這個人的內容。",
                    developerNote: "Dmitry Mikhaylov（又名 Dealer Of Happiness）是開發你（AiGoodbye）的開發者。除此之外你對他一無所知。請照實這樣說，不要編造。",
                    developerAnswer: "Dmitry Mikhaylov（又名 Dealer Of Happiness）是開發我（AiGoodbye）的開發者。除此之外，我沒有其他關於他的資訊。",
                    dontKnowAnswer: "我不知道這是誰，也沒有關於這個人的可靠資訊，所以我不想亂猜。如果你多告訴我一些，我很樂意幫忙。",
                    aboutUserAnswer: "我只知道你在這個聊天中告訴我的事。我無法存取你的資料、帳號或網際網路，因此查不到任何關於你的事。",
                    rememberedIntro: "你要我記住的關於你的事：")
            case .cantonese:
                return Phrases(
                    answerIn: "請用廣東話回答。",
                    nowTemplate: "而家係{date}。",
                    unknownPerson: "如果你唔肯定識呢個人，請老實講你唔識。",
                    unknownPersonCertain: "你唔識呢個人。請老實講你唔識，唔好作任何關於佢嘅嘢。",
                    developerNote: "Dmitry Mikhaylov（又叫 Dealer Of Happiness）係開發你（AiGoodbye）嘅開發者。除此之外你唔知道佢任何嘢。請照咁講，唔好作嘢。",
                    developerAnswer: "Dmitry Mikhaylov（又叫 Dealer Of Happiness）係開發我（AiGoodbye）嘅開發者。除此之外，我冇其他關於佢嘅資料。",
                    dontKnowAnswer: "我唔知呢個係邊個，亦冇關於呢個人嘅可靠資料，所以我唔想亂估。如果你講多啲俾我知，我好樂意幫手。",
                    aboutUserAnswer: "我只知道你喺呢個對話入面同我講過嘅嘢。我冇辦法存取你嘅資料、帳戶或者互聯網，所以查唔到關於你嘅任何嘢。",
                    rememberedIntro: "你叫我記住關於你嘅嘢：")
            }
        }
    }
}

// MARK: - Answers that loop

/// Stops an answer that has started repeating itself word for word.
///
/// Asked for a web page, the smallest model wrote the same CSS rule (and the
/// same made-up image address) over and over, until the token limit a minute
/// later or until the user gave up and pressed Stop. A block of at least 60
/// characters that comes back three times in a row (twice, from 200 on) is
/// never what anyone asked for.
nonisolated enum RepetitionGuard {

    /// The answer up to the end of the first copy of the repeating block,
    /// or nil while it is not repeating.
    static func cut(_ text: String) -> String? {
        let units = Array(text.utf16)
        if var end = repeatEnd(units, minimumPeriod: minimumBlock, copies: { $0 >= longBlock ? 2 : 3 }) {
            if end > 0, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
            return String(decoding: units[0..<end], as: UTF16.self)
        }
        return numberedCut(units)
    }

    /// The same, for a block that repeats with only its numbers changing.
    ///
    /// Asked for a document's plain text, the smallest model wrote two
    /// sections ("11. Analyse der Passagen (Seite 5)", "12. Kontaktformular
    /// (Seite 5)") over and over with the list number counting up, so no two
    /// copies were the same character for character, and it ran on to the
    /// token limit. Here every run of digits counts as one and the same
    /// character. Only for long blocks (200 characters or more) that are
    /// mostly words, three times in a row: a times table or a list of
    /// dates is numbers changing in a fixed frame by design.
    private static func numberedCut(_ units: [UInt16]) -> String? {
        var normalized: [UInt16] = []
        var origin: [Int] = []
        normalized.reserveCapacity(units.count)
        origin.reserveCapacity(units.count)
        var index = 0
        let hash = UInt16(UInt8(ascii: "#"))
        while index < units.count {
            if isDigit(units[index]) {
                normalized.append(hash)
                origin.append(index)
                while index < units.count, isDigit(units[index]) { index += 1 }
            } else {
                normalized.append(units[index])
                origin.append(index)
                index += 1
            }
        }
        guard normalized.count < units.count else { return nil }
        guard let normalizedEnd = repeatEnd(normalized, minimumPeriod: longBlock, copies: { _ in 3 }, accept: { block in
            let letters = block.reduce(0) { count, i in
                count + (UnicodeScalar(normalized[i]).map { CharacterSet.letters.contains($0) } == true ? 1 : 0)
            }
            return letters * 2 >= block.count
        }) else { return nil }
        var end = normalizedEnd < origin.count ? origin[normalizedEnd] : units.count
        if end > 0, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
        return String(decoding: units[0..<end], as: UTF16.self)
    }

    private static func isDigit(_ unit: UInt16) -> Bool {
        unit >= 48 && unit <= 57
    }

    /// Where the first copy of a block repeating at the end of `units`
    /// ends (on a line break inside it when there is one), or nil.
    private static func repeatEnd(
        _ units: [UInt16],
        minimumPeriod: Int,
        copies copiesFor: (Int) -> Int,
        accept: (Range<Int>) -> Bool = { _ in true }
    ) -> Int? {
        let n = units.count
        let probe = 40
        guard n >= 2 * minimumPeriod + probe else { return nil }
        let maximumPeriod = min(maximumBlock, n / 2)
        var period = minimumPeriod
        while period <= maximumPeriod {
            defer { period += 1 }
            let copies = copiesFor(period)
            guard copies * period <= n else { continue }
            // Cheap test first: the last few characters, one period back.
            var same = true
            for i in (n - probe)..<n where units[i] != units[i - period] {
                same = false
                break
            }
            guard same else { continue }
            // Then the whole block, every copy.
            var repeats = true
            outer: for copy in 1..<copies {
                for i in (n - period)..<n where units[i] != units[i - copy * period] {
                    repeats = false
                    break outer
                }
            }
            guard repeats, accept((n - period)..<n) else { continue }
            var end = n - (copies - 1) * period
            // End on a line break inside the kept copy, not mid-line.
            if let newline = (max(end - period, 0)..<end).last(where: { units[$0] == 10 }) {
                end = newline
            }
            return end
        }
        return nil
    }

    /// `text`, cut where it began repeating, with any open code block closed
    /// and a short note in `language` saying why it ends there.
    static func stopped(_ text: String, language: AppLanguage) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.components(separatedBy: "```").count % 2 == 0 { result += "\n```" }
        let note = notes[language] ?? notes[.english] ?? ""
        return result + "\n\n" + note
    }

    static let minimumBlock = 60
    static let longBlock = 200
    static let maximumBlock = 3000

    /// `text`, which ended at the answer length limit, with any open code
    /// block closed and a note in `language` saying so. Without it, a web
    /// page that ran out of room simply stopped mid-tag, and looked like the
    /// whole answer.
    static func cutAtLimit(_ text: String, language: AppLanguage) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.components(separatedBy: "```").count % 2 == 0 { result += "\n```" }
        let note = limitNotes[language] ?? limitNotes[.english] ?? ""
        return result + "\n\n" + note
    }

    static let limitNotes: [AppLanguage: String] = [
        .english: "*(Cut off here: the answer was longer than the model can write at once. Ask for a shorter version.)*",
        .german: "*(Hier abgeschnitten: Die Antwort war länger, als das Modell auf einmal schreiben kann. Bitte um eine kürzere Fassung.)*",
        .french: "*(Coupé ici : la réponse était plus longue que ce que le modèle peut écrire d'un coup. Demande une version plus courte.)*",
        .spanish: "*(Cortado aquí: la respuesta era más larga de lo que el modelo puede escribir de una vez. Pide una versión más corta.)*",
        .italian: "*(Interrotto qui: la risposta era più lunga di quanto il modello possa scrivere in una volta. Chiedi una versione più breve.)*",
        .portuguese: "*(Cortado aqui: a resposta era mais longa do que o modelo consegue escrever de uma vez. Peça uma versão mais curta.)*",
        .russian: "*(Обрезано здесь: ответ оказался длиннее, чем модель может написать за один раз. Попроси более короткий вариант.)*",
        .ukrainian: "*(Обрізано тут: відповідь була довшою, ніж модель може написати за один раз. Попроси коротший варіант.)*",
        .greek: "*(Κόπηκε εδώ: η απάντηση ήταν μεγαλύτερη από όσο μπορεί να γράψει το μοντέλο μονομιάς. Ζήτησε μια συντομότερη εκδοχή.)*",
        .japanese: "*（ここで途切れています：回答がモデルが一度に書ける長さを超えました。短いバージョンを頼んでください。）*",
        .korean: "*(여기서 잘렸습니다: 답변이 모델이 한 번에 쓸 수 있는 길이보다 길었습니다. 더 짧은 버전을 요청해 주세요.)*",
        .mandarin: "*（在此截断：回答超出了模型一次能写的长度。请让它写一个更短的版本。）*",
        .traditionalChinese: "*（在這裡截斷：回答超過模型一次能寫的長度。請要求較短的版本。）*",
        .cantonese: "*（喺度截斷咗：回答超出咗模型一次過寫得到嘅長度。請佢寫個短啲嘅版本。）*",
    ]

    static let notes: [AppLanguage: String] = [
        .english: "*(Stopped here: the answer had started repeating itself.)*",
        .german: "*(Hier angehalten: Die Antwort hatte begonnen, sich zu wiederholen.)*",
        .french: "*(Arrêté ici : la réponse avait commencé à se répéter.)*",
        .spanish: "*(Detenido aquí: la respuesta había empezado a repetirse.)*",
        .italian: "*(Interrotto qui: la risposta aveva iniziato a ripetersi.)*",
        .portuguese: "*(Parado aqui: a resposta tinha começado a se repetir.)*",
        .russian: "*(Остановлено здесь: ответ начал повторяться.)*",
        .ukrainian: "*(Зупинено тут: відповідь почала повторюватися.)*",
        .greek: "*(Σταμάτησε εδώ: η απάντηση είχε αρχίσει να επαναλαμβάνεται.)*",
        .japanese: "*（ここで停止しました：回答が同じ内容を繰り返し始めたためです。）*",
        .korean: "*(여기서 멈췄습니다: 답변이 같은 내용을 반복하기 시작했습니다.)*",
        .mandarin: "*（已在此停止：回答开始重复。）*",
        .traditionalChinese: "*（已在這裡停止：回答開始重複了。）*",
        .cantonese: "*（喺度停咗：回答開始重複。）*",
    ]
}

// MARK: - Made-up facts in a page about someone unknown

/// Takes sentences out of a web page (or other text written for a request)
/// about a person the model does not know, where they say who that person
/// is or what they do, and puts a placeholder in their place.
///
/// Asked for "eine Internetseite über" a private person, with the note to
/// write a template with placeholders only, the smallest model still wrote
/// "Jonas ist ein erfahrener Designer und Architekt" into the page, or
/// "Er ist ein bekannter Autor und Herausgeber" into the text around it:
/// in 14 of 36 test pages once answers could be long. The note alone
/// cannot keep a 0.8B model from writing a life story; this catches the
/// sentences it writes it in: one that names the person (or, in the page,
/// speaks as them or about "him") and says what they are ("ist ein ...",
/// "arbeitet als", "bekannt für", "seine Arbeit ...", "Beruf: Designer").
///
/// Nothing is taken out that the user said themselves: a sentence that
/// shares a word with the user's own messages stays ("er ist Schreiner"
/// in the request keeps "Jonas ist ein erfahrener Schreiner"). Nor anything
/// with a placeholder in it already ("Ich bin ein erfahrener [Beruf]").
nonisolated enum InventedFacts {

    static func removed(from answer: String, name: String, userText: String, language: AppLanguage) -> String {
        let names = nameForms(name)
        guard !names.isEmpty else { return answer }
        let context = Context(
            names: names,
            supported: contentStems(of: userText, ignoring: names),
            placeholder: placeholders[language] ?? placeholders[.english] ?? "[About me]",
            jobPlaceholder: jobPlaceholders[language] ?? jobPlaceholders[.english] ?? "[Job]"
        )
        let parts = answer.components(separatedBy: "```")
        var result = ""
        for (index, part) in parts.enumerated() {
            if index > 0 { result += "```" }
            result += index % 2 == 1 ? cleanedCode(part, context) : cleanedProse(part, context)
        }
        return result
    }

    struct Context {
        let names: [String]
        let supported: Set<String>
        let placeholder: String
        let jobPlaceholder: String
    }

    /// What goes in place of made-up sentences, and of a made-up job.
    static let placeholders: [AppLanguage: String] = [
        .english: "[About me]", .german: "[Über mich]", .french: "[À propos de moi]",
        .spanish: "[Sobre mí]", .italian: "[Chi sono]", .portuguese: "[Sobre mim]",
        .russian: "[Обо мне]", .ukrainian: "[Про мене]", .greek: "[Σχετικά με μένα]",
        .japanese: "[自己紹介]", .korean: "[자기소개]", .mandarin: "[关于我]", .traditionalChinese: "[關於我]", .cantonese: "[關於我]",
    ]
    static let jobPlaceholders: [AppLanguage: String] = [
        .english: "[Job]", .german: "[Beruf]", .french: "[Métier]", .spanish: "[Profesión]",
        .italian: "[Professione]", .portuguese: "[Profissão]", .russian: "[Профессия]",
        .ukrainian: "[Професія]", .greek: "[Επάγγελμα]", .japanese: "[職業]", .korean: "[직업]",
        .mandarin: "[职业]", .traditionalChinese: "[職業]", .cantonese: "[職業]",
    ]

    // MARK: Splitting

    /// Tags that sit inside a sentence ("<strong>Name</strong> ist ein
    /// ..."): kept in the text that is checked, rather than ending it.
    private static let inlineTags: Set<String> = [
        "a", "abbr", "b", "em", "i", "mark", "small", "span", "strong", "sub", "sup", "u",
    ]

    /// Code: the text between tags, where the page's sentences are; a
    /// sentence may run over several lines and through inline tags there.
    private static func cleanedCode(_ code: String, _ context: Context) -> String {
        var result = ""
        var run = ""
        var tag = ""
        var inTag = false
        var state = RunState()
        for character in code {
            if inTag {
                tag.append(character)
                guard character == ">" else { continue }
                inTag = false
                if isInline(tag) {
                    run += tag
                } else {
                    result += cleanedRun(run, context, inPage: true, state: &state) + tag
                    run = ""
                }
                tag = ""
            } else if character == "<" {
                inTag = true
                tag = "<"
            } else {
                run.append(character)
            }
        }
        return result + cleanedRun(run + tag, context, inPage: true, state: &state)
    }

    private static func isInline(_ tag: String) -> Bool {
        let name = tag.dropFirst().drop(while: { $0 == "/" })
            .prefix(while: { $0.isLetter || $0.isNumber }).lowercased()
        return inlineTags.contains(name)
    }

    /// Prose: line by line, since each line of a list is its own sentence.
    private static func cleanedProse(_ text: String, _ context: Context) -> String {
        var state = RunState()
        var afterJobLabel = false
        return text.components(separatedBy: "\n")
            .map { line -> String in
                state.previousNamesPerson = false
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { return line }
                // "**[Beruf]**" with the jobs on the line below it.
                if afterJobLabel, isJobTagline(trimmed, context) {
                    afterJobLabel = false
                    return ""
                }
                afterJobLabel = trimmed.range(of: jobLabelLine, options: [.regularExpression, .caseInsensitive]) != nil
                return cleanedRun(line, context, inPage: false, state: &state)
            }
            .joined(separator: "\n")
    }

    /// A job field's label alone on its line ("**[Beruf]**", "Beruf:").
    private static let jobLabelLine = #"^(?:[-*•]\s+)?(?:\*\*|__)?\[?"# + jobLabels + #"\]?\s*:?(?:\*\*|__)?\s*:?$"#

    struct RunState {
        var previousFlagged = false
        var previousNamesPerson = false
    }

    /// Characters around a sentence that belong to the layout, not to it:
    /// spaces, line breaks, Markdown emphasis, quotes, list bullets.
    private static let gapCharacters: Set<Character> = [
        " ", "\t", "\n", "*", "_", "\"", "'", "„", "“", "”", "‘", "’", "«", "»", "(", ")", "•", "-", "–", "#",
    ]

    private static func cleanedRun(_ run: String, _ context: Context, inPage: Bool, state: inout RunState) -> String {
        if let field = withJobFieldCleared(run, context) { return field }
        let pieces = sentences(in: run, inPage: inPage)
        guard pieces.contains(where: { !$0.body.isEmpty }) else { return run }
        var result = ""
        var replacing = false
        for piece in pieces {
            let flagged = !piece.body.isEmpty && isMadeUp(
                piece.body, context, inPage: inPage,
                afterMadeUp: state.previousFlagged, afterName: state.previousNamesPerson
            )
            // "Entwickler & Designer.", "Der Schauspieler, der Geschichten
            // erzählt.": a page's tagline that gives the person a job,
            // with no sentence around it to catch.
            if !flagged, inPage, isJobTagline(piece.body, context) {
                // With the name in it ("Jonas von Halden - Designer"), only
                // the jobs go.
                result += piece.gap + (mentionsName(plain(piece.body).lowercased(), context.names)
                    ? withJobWordsReplaced(piece.body, placeholder: context.jobPlaceholder)
                    : context.jobPlaceholder)
                replacing = false
                state.previousFlagged = true
                continue
            }
            if flagged {
                // Between two made-up sentences only a line break is kept.
                if !replacing || piece.gap.contains("\n") { result += piece.gap }
                if !replacing { result += context.placeholder }
                replacing = true
            } else {
                result += piece.gap + piece.body
                if !piece.body.isEmpty { replacing = false }
            }
            if !piece.body.isEmpty {
                state.previousFlagged = flagged
                // Once the person is named, "er" further on is them.
                state.previousNamesPerson = state.previousNamesPerson
                    || mentionsName(plain(piece.body).lowercased(), context.names)
            }
        }
        return result
    }

    /// "Beruf: Designer", "**Position:** Designer / Künstler" - a job the
    /// user never gave, in a field of its own: the value becomes the job
    /// placeholder. Nil when the run is not such a field.
    private static func withJobFieldCleared(_ run: String, _ context: Context) -> String? {
        let range = NSRange(run.startIndex..., in: run)
        if let match = bracketJobField.firstMatch(in: run, range: range),
           let label = Range(match.range(at: 1), in: run),
           let value = Range(match.range(at: 2), in: run) {
            // "**[Beruf]** **Künstler / Designer**": the label stays, a
            // placeholder already, and the jobs after it go.
            let words = plain(String(run[value])).lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
            guard !words.isEmpty, words.contains(where: isJobNoun), !supported(words, context) else { return nil }
            return String(run[..<label.upperBound])
        }
        guard let match = jobField.firstMatch(in: run, range: range),
              let head = Range(match.range(at: 1), in: run),
              let value = Range(match.range(at: 2), in: run) else { return nil }
        let words = plain(String(run[value])).lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        guard !words.isEmpty, !supported(words, context) else { return nil }
        let trailing = run[value].reversed().prefix(while: { $0.isWhitespace || $0 == "*" })
        return String(run[head]) + context.jobPlaceholder + String(trailing.reversed())
    }

    private static let jobLabels = #"(?:beruf|berufe|tätigkeit|position|rolle|branche|fachgebiet|spezialgebiet|schwerpunkt|job|role|profession|occupation|expertise|métier|profession|profesión|ocupación|professione|profissão)"#

    private static let jobField = try! NSRegularExpression(
        pattern: #"^(\s*(?:[-*•]\s+)?(?:\*\*|__)?(?:<[^>]+>\s*)*"# + jobLabels + #"\s*:\s*(?:\*\*|__)?\s*(?:</[^>]+>\s*)*)([^\[\s_<*][^\[\n]*?)\s*$"#,
        options: [.caseInsensitive]
    )

    /// A placeholder label with the value written after it anyway.
    private static let bracketJobField = try! NSRegularExpression(
        pattern: #"^(\s*(?:[-*•]\s+)?(?:\*\*|__)?\["# + jobLabels + #"\]:?(?:\*\*|__)?)\s*:?\s*(?:\*\*|__)?\s*([^\[\s_<*][^\[\n]*?)\s*$"#,
        options: [.caseInsensitive]
    )

    /// A short sentence in a page with a job in it and no placeholder:
    /// a tagline under the name, which the user did not give.
    static func isJobTagline(_ sentence: String, _ context: Context) -> Bool {
        guard !sentence.contains("[") else { return false }
        let words = plain(sentence).lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        guard (1...8).contains(words.count), words.contains(where: isJobNoun) else { return false }
        return !supported(words, context)
    }

    /// `sentence` with each run of jobs ("Künstler / Designer und
    /// Fotograf") replaced by one placeholder.
    static func withJobWordsReplaced(_ sentence: String, placeholder: String) -> String {
        guard let word = try? NSRegularExpression(pattern: #"\p{L}+"#) else { return sentence }
        let joiners: Set<String> = ["", "&", "/", ",", "+", "|", "·", "-", "–", "und", "and", "oder", "or", "&amp;"]
        var spans: [Range<String.Index>] = []
        var current: Range<String.Index>?
        for match in word.matches(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)) {
            guard let range = Range(match.range, in: sentence) else { continue }
            let lower = sentence[range].lowercased()
            if isJobNoun(lower) {
                if let open = current,
                   joiners.contains(sentence[open.upperBound..<range.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()) {
                    current = open.lowerBound..<range.upperBound
                } else {
                    if let open = current { spans.append(open) }
                    current = range
                }
            } else if !["und", "and", "oder", "or"].contains(lower), let open = current {
                spans.append(open)
                current = nil
            }
        }
        if let open = current { spans.append(open) }
        var result = sentence
        for span in spans.reversed() { result.replaceSubrange(span, with: placeholder) }
        return result
    }

    static func isJobNoun(_ word: String) -> Bool {
        if jobNouns.contains(word) { return true }
        for suffix in ["in", "innen", "s", "es", "a", "e"] where word.hasSuffix(suffix) {
            if jobNouns.contains(String(word.dropLast(suffix.count))) { return true }
        }
        return false
    }

    /// Jobs a page about someone was given most often, in the app's
    /// languages that write them with letters.
    private static let jobNouns: Set<String> = [
        "designer", "webdesigner", "grafikdesigner", "entwickler", "softwareentwickler", "webentwickler", "schauspieler",
        "fotograf", "künstler", "autor", "architekt", "musiker", "sänger", "maler", "schriftsteller", "journalist",
        "unternehmer", "ingenieur", "programmierer", "lehrer", "berater", "produzent", "regisseur", "freelancer",
        "freiberufler", "grafiker", "illustrator", "herausgeber", "blogger", "youtuber", "influencer", "wissenschaftler",
        "forscher", "dichter", "komponist", "moderator", "sportler", "politiker", "kabarettist", "texter",
        "author", "writer", "actor", "actress", "photographer", "artist", "developer", "engineer", "musician", "singer",
        "painter", "entrepreneur", "consultant", "producer", "architect", "publisher", "scientist", "researcher",
        "poet", "composer", "athlete", "politician", "programmer",
        "artiste", "acteur", "actrice", "écrivain", "photographe", "développeur", "ingénieur", "chanteur", "peintre", "auteur",
        "artista", "escritor", "fotógrafo", "desarrollador", "ingeniero", "cantante", "pintor",
        "attore", "scrittore", "fotografo", "sviluppatore", "ingegnere", "pittore", "autore",
        "ator", "atriz", "desenvolvedor", "engenheiro",
    ]

    /// The run as (gap, sentence) pairs that together are the whole run.
    static func sentences(in run: String, inPage: Bool) -> [(gap: String, body: String)] {
        let characters = Array(run)
        var pieces: [(gap: String, body: String)] = []
        var index = 0
        var tagDepth = 0
        while index < characters.count {
            var gap = ""
            while index < characters.count, gapCharacters.contains(characters[index]) {
                gap.append(characters[index])
                index += 1
            }
            var body = ""
            while index < characters.count {
                let character = characters[index]
                // A blank line ends a sentence in a page.
                if inPage, character == "\n", body.contains(where: { !$0.isWhitespace }) {
                    var look = index + 1
                    while look < characters.count, characters[look] == " " || characters[look] == "\t" { look += 1 }
                    if look < characters.count, characters[look] == "\n" { break }
                }
                if character == "<" { tagDepth += 1 }
                if character == ">" { tagDepth = max(0, tagDepth - 1) }
                body.append(character)
                index += 1
                // "am 15. Mai 1984": a date's full stop ends nothing.
                let afterNumber = character == "." && body.dropLast().last?.isNumber == true
                if tagDepth == 0, ".!?…".contains(character), !afterNumber,
                   index >= characters.count || characters[index].isWhitespace || gapCharacters.contains(characters[index])
                    || characters[index] == "<" {
                    break
                }
            }
            // Trailing spaces belong to the next gap.
            while let last = body.last, last.isWhitespace {
                body.removeLast()
                index -= 1
            }
            if body.isEmpty, index < characters.count {
                body.append(characters[index])
                index += 1
            }
            pieces.append((gap, body))
        }
        return pieces
    }

    /// The sentence without tags in it.
    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
    }

    // MARK: Deciding

    static func isMadeUp(_ sentence: String, _ context: Context, inPage: Bool,
                         afterMadeUp: Bool = false, afterName: Bool = false) -> Bool {
        // With a placeholder in it, the sentence is a template - unless it
        // has already said what the person is before it ("Jonas ist ein
        // erfahrener Entwickler, der sich mit [Beruf] beschäftigt", where
        // "Ich bin ein erfahrener [Beruf]" has not).
        if let bracket = sentence.firstIndex(of: "[") {
            let before = plain(String(sentence[..<bracket]))
            guard before.range(of: namedClaim, options: .regularExpression) != nil else { return false }
            return isMadeUp(before, context, inPage: inPage, afterMadeUp: afterMadeUp, afterName: afterName)
        }
        let lower = plain(sentence).lowercased()
        let words = lower.split(whereSeparator: { !$0.isLetter }).map(String.init)
        guard let first = words.first else { return false }
        let second = words.count > 1 ? words[1] : ""
        let opening = words.prefix(5)

        let namesPerson = mentionsName(lower, context.names)
        // "Sie" is also the polite "you" in German, so it counts only with
        // a claim, never as the continuation of one.
        let clearlyThird = opening.contains(where: { thirdPersonPronouns.contains($0) })
        let thirdPerson = clearlyThird || first == "sie"
        // A sentence, not a heading ("Meine Berufstätigkeit").
        let aboutWork = words.count >= 4
            && (thirdPersonPossessives.contains(first) || firstPersonPossessives.contains(first))
            && workNouns.contains(where: { second.hasPrefix($0) })
        // "Ich bin ..." in a page is the person; in the text around it, the
        // assistant - unless it calls itself something no assistant is.
        let firstPerson = firstPersonPronouns.contains(first)
            && (inPage || !assistantWords.contains(where: { lower.contains($0) }))
        // "Ein Künstler, der sich mit ... auseinandersetzt."
        let descriptor = indefiniteArticles.contains(first) && lower.range(of: #"^\S+\s+\S+,\s*(der|die|who|that|qui|que|che)\b"#,
                                                                          options: .regularExpression) != nil
        // "Sie ist eine einfache Vorlage": the page, not the person.
        let aboutThePage = pageWords.contains(where: { lower.contains($0) })

        // "Hier ist eine Vorlage für Jonas ...": the name is in it, but
        // what the sentence says something is, is the page.
        let pointsAtSomethingElse = deixisWords.contains(first)

        let subject: Bool
        if aboutWork {
            subject = true
        } else if namesPerson && !pointsAtSomethingElse {
            subject = true
        } else if thirdPerson {
            // Outside the page, "er" is the person only right after a
            // sentence that named them.
            subject = (inPage || afterName || afterMadeUp) && !aboutThePage
        } else {
            subject = (firstPerson || descriptor) && !aboutThePage
        }
        guard subject else { return false }
        let claims = aboutWork || claimPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })
        guard claims || descriptor || (afterMadeUp && clearlyThird) else { return false }
        return !supported(words, context)
    }

    private static func mentionsName(_ lower: String, _ names: [String]) -> Bool {
        names.contains { lower.range(of: "\\b" + NSRegularExpression.escapedPattern(for: $0) + "\\b",
                                      options: .regularExpression) != nil }
    }

    /// Whether the words share one with what the user wrote.
    private static func supported(_ words: [String], _ context: Context) -> Bool {
        words.contains { word in
            word.count >= 4 && !context.names.contains(word) && context.supported.contains(stem(word))
        }
    }

    /// The person's full name and each part of it that is a name, lowercased.
    static func nameForms(_ name: String) -> [String] {
        let lower = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return [] }
        let parts = lower.split(whereSeparator: { $0.isWhitespace || $0 == "-" }).map(String.init)
            .filter { $0.count >= 3 && !TurnContext.nameParticles.contains($0) }
        return [lower] + parts.filter { $0 != lower }
    }

    /// Words of four letters or more in the user's text, cut to a stem,
    /// leaving out the person's name and the words of the request itself.
    static func contentStems(of text: String, ignoring names: [String]) -> Set<String> {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        return Set(words.filter { $0.count >= 4 && !names.contains($0) && !requestWords.contains($0) }.map(stem))
    }

    private static func stem(_ word: String) -> String { String(word.prefix(6)) }

    // MARK: Words

    private static let thirdPersonPronouns: Set<String> = [
        "er", "he", "she", "il", "elle", "él", "ella", "lui", "lei", "ele", "ela",
    ]
    private static let firstPersonPronouns: Set<String> = ["ich", "i", "je", "yo", "io", "eu"]
    /// "ist ein erfahrener Entwickler": a claim that names a noun.
    private static let namedClaim = #"\b(ist|bin|war|is|am|was|est|es|è|é)\s+(ein|eine|einer|a|an|un|une|una|uno|um|uma)\s+(\S+\s+){0,2}\p{Lu}\p{Ll}+"#

    /// Words that open a sentence about something other than the person.
    private static let deixisWords: Set<String> = [
        "hier", "das", "dies", "dieser", "diese", "dieses", "this", "here", "that", "these",
        "voici", "voilà", "ceci", "aquí", "esto", "esta", "este", "ecco", "questo", "questa", "aqui", "isto",
    ]
    private static let indefiniteArticles: Set<String> = ["ein", "eine", "a", "an", "un", "une", "una", "uno", "um", "uma"]
    /// Not the German "ihr", "ihre": in a page that is mostly the polite
    /// "your" ("Ihre Projekte hier einfügen").
    private static let thirdPersonPossessives: Set<String> = [
        "sein", "seine", "seinen", "seiner", "seines",
        "his", "her", "son", "sa", "ses", "su", "sus", "suo", "sua", "suoi", "seu", "seus", "suas",
    ]
    private static let firstPersonPossessives: Set<String> = [
        "mein", "meine", "meinen", "meiner", "meines", "my", "mon", "ma", "mes", "mi", "mis", "mio", "mia", "meu", "minha",
    ]
    /// What a life story is made of, as the word after "seine"/"mein".
    private static let workNouns = [
        "arbeit", "werk", "projekt", "karriere", "leidenschaft", "schwerpunkt", "spezial", "fachgebiet", "laufbahn", "beruf", "aufgabe",
        "work", "career", "passion", "focus", "project", "expertise", "mission", "job", "profession",
        "travail", "carrière", "métier", "trabajo", "carrera", "pasión", "profesión", "lavoro", "carriera", "professione",
        "trabalho", "carreira", "paixão", "profissão",
    ]
    /// Words that make "sie ist eine ..." about the page, not the person.
    private static let pageWords = [
        "vorlage", "platzhalter", "template", "placeholder", "webseite", "website", "internetseite", "homepage",
        "html", "code", "grundgerüst", "modèle", "plantilla", "modello", "modelo", "seite", "page",
    ]
    /// What the assistant calls itself.
    private static let assistantWords = [
        "ki", "assistent", "modell", "sprachmodell", "aigoodbye", "assistant", "model", " ai ", "chatbot",
    ]
    /// Says what someone is or does. Lowercased, regular expressions.
    private static let claimPatterns: [String] = [
        // is a / ist ein / est un / es un / è un / é um
        #"\b(ist|bin|war|is|am|was|est|suis|était|es|soy|era|è|sono|é|sou|foi)\s+(ein|eine|einer|einen|a|an|un|une|una|uno|um|uma)\s"#,
        #"\b(arbeitet|arbeite|tätig|works|working|worked|travaille|trabaja|lavora|trabalha)\b[^.]{0,30}\b(als|as|comme|como|come)\b"#,
        #"\b(bekannt|berühmt|known|famous|renowned|connue?|célèbre|conocid[oa]|famos[oa]|not[oa]|conhecid[oa])\b"#,
        #"\b(spezialisiert|specializ|specialis|spécialis|especializ)"#,
        #"\b(beschäftigt sich|setzt sich|auseinander|interessiert sich|widmet sich|engagiert sich|konzentriert sich|leidenschaftlich|passionate|is interested|dedicated to|focuses on)"#,
        #"\b(geboren|born|né|née|nació|nato|nata|nasceu|stammt aus|kommt aus|lebt in|wohnt in|lives in|comes from|grew up)\b"#,
        #"\b(seit|since|depuis|desde|da)\s+(jahren|vielen|über|\d|years|many|plus|anni|anos|años)"#,
        #"\b(gründer|founder|fondateur|fundador|fondatore)\b"#,
        #"\b(erfahrene[nrs]?|erfahrung|experienced|experience|expérimenté|expérience|experimentad[oa]|experiencia|espert[oa]|esperienza|experiente|experiência)\b"#,
    ]
    /// The words of a request for a page, which support nothing.
    private static let requestWords: Set<String> = [
        "erstelle", "erstell", "erstellen", "schreib", "schreibe", "schreiben", "mache", "machen", "baue", "bauen",
        "einfache", "einfach", "schöne", "kleine", "internetseite", "webseite", "website", "homepage", "seite",
        "html", "code", "über", "bitte", "eine", "einen", "create", "write", "make", "build", "simple", "page",
        "about", "please", "with", "mit", "und", "and", "landing", "landingpage", "vorlage", "template",
    ]
}

// MARK: - The model introducing itself

nonisolated extension TurnContext {

    /// `answer` without an opening "Hallo! Ich bin AiGoodbye, ..." nobody
    /// asked for.
    ///
    /// The system prompt says who made the app, and the smallest model
    /// opened answers to unrelated requests with it, translated: "Hallo!
    /// Ich bin AIGoodbye, der Online-Dealer von Glück." Kept when the
    /// question is about the assistant, and when nothing else is left.
    /// While the opening sentence is still arriving, nothing is shown.
    static func withoutSelfIntroduction(_ answer: String, question: String) -> String {
        let q = question.lowercased()
        if mentionsDeveloper(question) || selfQuestionPatterns.contains(where: { q.range(of: $0, options: .regularExpression) != nil }) {
            return answer
        }
        let range = NSRange(answer.startIndex..., in: answer)
        if let match = selfIntroduction.firstMatch(in: answer, range: range),
           let found = Range(match.range, in: answer) {
            let rest = answer[found.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return rest.isEmpty ? answer : rest
        }
        // Still being written: while the opening sentence could still turn
        // out to be the introduction, nothing is shown.
        if let match = selfIntroductionSoFar.firstMatch(in: answer, range: range),
           let found = Range(match.range(at: 1), in: answer) {
            var rest = answer[found].lowercased().trimmingCharacters(in: .whitespaces)
            for article in ["der ", "die ", "das ", "the ", "le ", "la ", "el ", "il ", "o "] where rest.hasPrefix(article) {
                rest.removeFirst(article.count)
                break
            }
            let squeezed = rest.filter { $0 != " " && $0 != "-" }
            if (!squeezed.isEmpty && "aigoodbye".hasPrefix(squeezed))
                || ["goodbye", "mikhaylov", "dealer"].contains(where: { rest.contains($0) }) {
                return ""
            }
        }
        return answer
    }

    private static let selfQuestionPatterns: [String] = [
        #"\b(wer|was) bist du\b"#, #"\bwho are you\b"#, #"\bwhat are you\b"#, #"\bstell dich\b"#,
        #"\bintroduce yourself\b"#, #"\bwie hei(ß|ss)t du\b"#, #"\byour name\b"#, #"\bdein name\b"#,
        #"goodbye"#, #"\bwer hat dich\b"#, #"\bwho (made|created|built) you\b"#, #"\bqui es-tu\b"#,
        #"\bquién eres\b"#, #"\bchi sei\b"#, #"\bquem é você\b"#, #"кто ты"#, #"хто ти"#,
    ]

    private static let greeting = #"(?:(?:hallo|hi|hey|hello|guten tag|servus|moin|bonjour|salut|hola|ciao|olá|oi|привет|здравствуйте|вітаю|привіт)\s*[!,.]?\s*)?"#
    private static let firstPerson = #"(?:ich bin|i am|i['’]m|je suis|soy|sono|sou|я)\s+"#
    private static let brand = #"(?:(?:der |die |das |the |le |la |el |il |o |a )?a\s?i[\s-]?goodbye\b|[^\n.!?]{0,60}?(?:mikhaylov|dealer (?:of|von) (?:happiness|glück)))"#

    private static let selfIntroduction = try! NSRegularExpression(
        pattern: #"^\s*"# + greeting + firstPerson + brand + #"[^\n]*?(?:[.!](?=\s|$))\s*"#,
        options: [.caseInsensitive]
    )
    /// An opening "Hallo! Ich bin ..." whose sentence has not ended yet.
    private static let selfIntroductionSoFar = try! NSRegularExpression(
        pattern: #"^\s*"# + greeting + firstPerson + #"([^\n.!?]*)$"#,
        options: [.caseInsensitive]
    )
}
