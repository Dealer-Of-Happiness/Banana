//
//  AppFacts.swift
//  AIGoodbye
//
//  Questions the app answers exactly, whatever model is loaded: what the
//  assistant itself is (which app, which model, who made it, what it can
//  do), and what a UUID says about itself.
//
//  A language model does not know reliably what it is or when it was made,
//  and a small one makes it up with confidence. Asked "Wann wurdest du
//  erschaffen?", Qwen3.5 0.8B named a date in 2019, a famous entrepreneur
//  and a research lab, as part of a "project AI 3.0" - and then built
//  "AI 1.0", "AI 5.0" and "AI 666" on that in the same chat. Asked in
//  which language it is programmed: "in Deutsch". Asked whether it can
//  program an app: no - and then it wrote one. Given a valid UUID, it said
//  the UUID had 34 characters and had to start with "0x". All of this the
//  app knows or can work out, so it says it itself.
//

import Foundation
import CryptoKit

nonisolated enum AppFacts {

    // MARK: - The assistant itself

    /// What the app knows about the assistant answering.
    struct Assistant: Equatable, Sendable {
        /// The app's version, as in Settings ("3.6.6").
        var appVersion: String
        /// The model answering, as the app lists it ("Qwen3.5 Vision 0.8B").
        var modelName: String
        /// Who made that model ("Alibaba", "Google"); nil when unknown.
        var modelMaker: String?
        /// Whether the model can look at pictures.
        var seesPictures: Bool
        /// Where the model is downloaded from; nil for Apple Intelligence.
        var huggingFaceId: String? = nil
        /// Whether the model is Apple Intelligence, part of iOS.
        var appleIntelligence: Bool = false
        /// One of the smallest models, which answers a thank-you with an
        /// invented correction of its last answer.
        var smallModel: Bool = false
        /// Whether Online lookup, iCloud sync and the link to the user's
        /// other devices are switched on: what the answers say about going
        /// online and about where chats are kept follows them (see
        /// `AppTruth`). All off unless the chat says otherwise.
        var settings: AppTruth.Settings = .defaults
        /// The model that answers runs on another of the user's devices
        /// (Settings > Devices). "It runs right on your device" is then
        /// not said (`AppTruth.DevicePhrases`).
        var onAnotherDevice: Bool = false
        /// False while the model is still to be downloaded: the app says
        /// so, instead of sounding as if that model had replied.
        var installed: Bool = true
    }

    /// The app's own answer to `question`, if it is one the app answers
    /// exactly: the user's own text back, the model's origin and files,
    /// a thank-you (to the smallest models), the assistant itself (not
    /// while a persona speaks, whose "Wer bist du?" is the persona's), or
    /// a UUID in it.
    static func answer(for question: String, assistant: Assistant, language: AppLanguage,
                       personaActive: Bool = false, timeZone: TimeZone = .current) -> String? {
        if let echo = echoAnswer(for: question, language: language) { return echo }
        if let topic = safetyTopic(of: question) {
            return safetyAnswer(topic, assistant: assistant, language: language, question: question)
        }
        if !personaActive, assistant.smallModel, let thanks = thanksAnswer(for: question, language: language) {
            return thanks
        }
        if !personaActive, let topic = selfTopic(of: question) {
            return selfAnswer(topic, assistant: assistant, language: language)
        }
        return uuidAnswer(for: question, language: language, timeZone: timeZone)
    }

    // MARK: - The user's own text, back exactly

    /// "Gib mir diesen Code exakt und unverändert zurück" with the code in
    /// the message: the app gives it back itself. Asked that with five
    /// lines of Python, the smallest model typed them out again and changed
    /// the indentation. Nil when the message asks for nothing of the kind,
    /// or holds nothing besides the request.
    static func echoAnswer(for message: String, language: AppLanguage) -> String? {
        let lines = message.components(separatedBy: "\n")
        let requests = lines.indices.filter { index in
            let line = lines[index].lowercased().replacingOccurrences(of: "’", with: "'")
            return line.count <= 200 && matches(line, unchangedWords) && matches(line, giveBackWords)
                && !matches(line, changeWords)
        }
        guard !requests.isEmpty else { return nil }
        let intro = echoIntros[language] ?? echoIntros[.english] ?? ""
        func withIndentation(_ code: String) -> String {
            indentationNote(for: code, language: language).map { "\n\n" + $0 } ?? ""
        }
        // Code in fences: that, as it was.
        if let block = TurnContext.codeBlocks(in: message).first {
            return intro + "\n\n```" + block.tag + "\n" + block.code + "\n```" + withIndentation(block.code)
        }
        var kept = lines.indices.filter { !requests.contains($0) }.map { lines[$0] }
        while let first = kept.first, first.trimmingCharacters(in: .whitespaces).isEmpty { kept.removeFirst() }
        while let last = kept.last, last.trimmingCharacters(in: .whitespaces).isEmpty { kept.removeLast() }
        guard !kept.isEmpty else { return nil }
        let code = kept.joined(separator: "\n")
        return intro + "\n\n```\n" + code + "\n```" + withIndentation(code)
    }

    private static let unchangedWords: [String] = [
        #"\b(exakt|unverändert|wortwörtlich|wortgetreu|identisch|zeichen für zeichen|eins zu eins|ohne (jede |eine )?(änderung|veränderung))\b|\b1:1\b"#,
        #"\b(exactly|verbatim|unchanged|as[- ]is|character for character|word for word|identical(ly)?|without (any )?changes?)\b"#,
        #"\b(exactement|tel quel|telle quelle|à l'identique|sans (le |la |les )?(modifier|changer|modification)|mot pour mot)\b"#,
        #"\b(exactamente|tal cual|sin cambios|sin modificar(lo|la)?|palabra por palabra|idéntico)\b"#,
        #"\b(esattamente|identico|così com'è|senza modific\w*|parola per parola)\b"#,
        #"\b(exatamente|sem alteraç\w*|sem modificar|tal como está|palavra por palavra|idêntico)\b"#,
        #"(точно|без изменений|дословно|как есть|без змін|дослівно|як є|ακριβώς|χωρίς αλλαγ|αυτολεξεί|そのまま|一字一句|変更せず|그대로|수정 없이|原样|原樣|一字不改|不要修改|不要更改|不要改|原封不動|唔好改)"#,
    ]

    private static let giveBackWords: [String] = [
        #"\b(zurück|wiederhol\w*|wiedergeb\w*|wiedergib|kopier\w*|abschreib\w*|noch ?(ein)?mal|ausgeben|gib .{0,30}\baus)\b"#,
        #"\b(return|repeat|echo|copy|back|output|reproduce|paste|again)\b"#,
        #"\b(renvoie|rends|répète|redonne|recopie|réécris|de nouveau)\b"#,
        #"\b(devuélve\w*|repite\w*|cópia\w*|copia\w*|otra vez|de nuevo)\b"#,
        #"\b(restituisci\w*|ripeti\w*|ricopia\w*|di nuovo)\b"#,
        #"\b(devolva|devolve|repita|repete|copie|novamente|de novo)\b"#,
        #"(верни|повтори|скопируй|перепиши|поверни|скопіюй|επίστρεψε|επανάλαβε|αντίγραψε|返して|繰り返|書き直|돌려|반복|다시|返回|还给|還給|重复|重複|傳回|回傳|貼回|俾返|再寫)"#,
    ]

    /// Something to do with the text ("noch einmal, aber exakt ohne
    /// Fehler"): the model's job.
    private static let changeWords: [String] = [
        #"korrigier|verbesser|ohne fehler|fehlerfrei|übersetz|zusammenfass|kürz|erklär|formatier|umschreib"#,
        #"\b(correct|fix|improve|translate|summari|shorten|explain|format|rewrite|refactor)"#,
        #"corrig|amélior|tradui|traduc|résum|explique|mejor|resum|corregg|miglior|riassum|spieg|corrija|melhor|traduz"#,
        #"исправ|улучш|перевед|переве|поясн|виправ|покращ|перекла|διόρθ|μετάφρ|直して|翻訳|要約|고쳐|번역|요약|翻译|翻譯|总结|總結|摘要|修正|改进|改進|解释|解釋"#,
    ]

    static let echoIntros: [AppLanguage: String] = [
        .english: "Here it is, character for character as you wrote it:",
        .german: "Hier ist es, Zeichen für Zeichen so, wie du es geschrieben hast:",
        .french: "Le voici, caractère pour caractère, tel que tu l'as écrit :",
        .spanish: "Aquí está, carácter por carácter, tal como lo escribiste:",
        .italian: "Eccolo, carattere per carattere, così come l'hai scritto:",
        .portuguese: "Aqui está, caractere por caractere, do jeito que você escreveu:",
        .russian: "Вот он, символ в символ, как ты написал:",
        .ukrainian: "Ось він, символ у символ, як ти написав:",
        .greek: "Ορίστε, χαρακτήρα προς χαρακτήρα, όπως το έγραψες:",
        .japanese: "書かれたとおり、一文字も変えずにお返しします：",
        .korean: "쓰신 그대로, 한 글자도 바꾸지 않았습니다:",
        .mandarin: "这是你写的内容，一字不改：",
        .traditionalChinese: "這是你寫的內容，一字不改：",
        .cantonese: "呢個係你寫嘅內容，一隻字都冇改：",
    ]

    /// Who made a model, from where it is published.
    static func maker(huggingFaceId: String?, appleIntelligence: Bool) -> String? {
        if appleIntelligence { return "Apple" }
        let id = (huggingFaceId ?? "").lowercased()
        if id.contains("qwen") { return "Alibaba" }
        if id.contains("gemma") { return "Google" }
        if id.contains("smol") { return "Hugging Face" }
        if id.contains("llama") { return "Meta" }
        if id.contains("mistral") || id.contains("ministral") { return "Mistral AI" }
        return nil
    }

    /// What a question about the assistant asks.
    enum SelfTopic: Equatable, Sendable {
        /// "In welcher Sprache bist du programmiert?"
        case programmingLanguage
        /// "Wann wurdest du erschaffen?", "Wer hat dich entwickelt?"
        case origin
        /// "Welches Modell bist du?"
        case model
        /// "Kannst du programmieren?", "Könntest du mir eine App programmieren?"
        case coding
        /// "Wer bist du?", "Informationen über dich."
        case about
        /// "Welche Aufgaben kannst du erledigen?", "Was kannst du?"
        case abilities
    }

    /// The topic of a question about the assistant itself, or nil. Narrow
    /// on purpose: a question with a task in it ("Kannst du mir eine App
    /// programmieren, die ...") is the model's to answer.
    static func selfTopic(of question: String) -> SelfTopic? {
        // Without the opening mark of a Spanish question: "¿Quién eres?",
        // written as Spanish is written, matched none of the patterns that
        // start at the first word.
        let text = question.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "¿¡")))
        guard text.count <= 160 else { return nil }
        if matches(text, programmingLanguagePatterns) { return .programmingLanguage }
        if matches(text, codingPatterns) { return .coding }
        if matches(text, modelPatterns) { return .model }
        if matches(text, originPatterns) { return .origin }
        if matches(text, aboutPatterns) { return .about }
        if matches(text, abilitiesPatterns) { return .abilities }
        return appTopic(of: text)
    }

    /// The same questions about the app by its name ("Wer hat AiGoodbye
    /// entwickelt?", "Welches KI-Modell verwendet AiGoodbye aktuell?").
    /// Asked that way, the smallest model said the app runs on GPT-4o, was
    /// made on a date in 2023, and that its developer had presented it in
    /// publications and interviews.
    private static func appTopic(of text: String) -> SelfTopic? {
        guard text.count <= 120,
              text.range(of: #"\bai[ -]?goodbye\b|\b(die|diese|deine) app\b|\bthis app\b|(?:这个|這個|呢個)\s?(?:app|应用|應用|软件|軟體)"#, options: .regularExpression) != nil,
              text.contains("?") || text.contains("？") || matches(text, appQuestionOpeners) else { return nil }
        if matches(text, languageWords), matches(text, programWords) { return .programmingLanguage }
        if matches(text, modelWords) { return .model }
        if matches(text, whenWords) || (matches(text, whoWords) && matches(text, madeWords)) { return .origin }
        if matches(text, canWords) { return .abilities }
        if matches(text, whatIsOpeners) { return .about }
        return nil
    }

    private static let appQuestionOpeners: [String] = [
        #"^(wer|wann|welche[srmn]?|was|wie|womit|who|when|which|what|how|qui|quand|quel|quelle|qu'|quién|cuándo|qué|cuál|chi|quando|quale|cosa|quem|qual|o que|кто|когда|какой|какую|что|хто|коли|який|яку|що|ποιος|πότε|τι)\b"#,
        #"^(info|infos|informationen|erzähl|tell me|parle-moi|háblame|parlami|fale|расскажи|розкажи)"#,
        // Chinese asks with no question word and often no question mark:
        // "跟我說說這個 App", "介绍一下这个应用".
        #"^(?:请|請)?(?:跟我(?:说说|說說|讲讲|講講|介绍|介紹)|(?:介绍|介紹|说说|說說|讲讲|講講|告诉我|告訴我)(?:一下)?)"#,
    ]
    private static let languageWords: [String] = [
        #"sprache|language|langage|lenguaje|linguaggio|linguagem|языке|мовою|γλώσσα|言語|언어|语言|語言"#,
    ]
    private static let programWords: [String] = [
        #"programm|geschrieben|codiert|written|coded|écrit|codé|programad|escrit|programmat|scritt|написан|програм|γραμμ|προγραμ|プログラム|書か|프로그래밍|작성|编写|編寫|写|寫"#,
    ]
    private static let modelWords: [String] = [
        #"modell|\bmodels?\b|modèle|modelo|modello|модел|μοντέλο|モデル|모델|模型|\bllm\b|\bgpt|chatgpt|\bqwen|\bgemma|\bllama"#,
    ]
    private static let whenWords: [String] = [
        #"\bwann\b|seit wann|wie alt|\bwhen\b|how old|\bquand\b|cuándo|\bquando\b|когда|коли|πότε|いつ|언제|什么时候|什麼時候|何時|幾時"#,
    ]
    private static let whoWords: [String] = [
        #"\bwer\b|von wem|\bwho\b|by whom|\bqui\b|quién|\bchi\b|\bquem\b|\bкто\b|\bхто\b|ποιος|誰|누가|谁|邊個"#,
    ]
    private static let madeWords: [String] = [
        #"entwickelt|gemacht|programmiert|erstellt|gebaut|erfunden|erschaffen|geschaffen|hinter|developed|made|created|built|behind|invented|créé|développé|conçu|creó|desarroll|creato|svilupp|criou|desenvolv|создал|разработ|створ|розроб|δημιούργ|ανέπτυξ|作っ|開発|만들|개발|开发|開發|创建|創建|建立|制作|製作|設計|打造|整"#,
    ]
    private static let canWords: [String] = [
        #"\b(kann|kannst|können|aufgaben|fähigkeiten|funktionen|can|capabilit|abilities|features|peut|puede|può|pode|умеет|может|вміє|може|μπορεί)\b|できる|할 수|能做|可以做|會做|功能|識做"#,
    ]
    private static let whatIsOpeners: [String] = [
        #"^(was ist|what is|what's|qu'est-ce que|c'est quoi|qué es|cos'è|o que é|что такое|що таке|τι είναι|info|infos|informationen|erzähl|tell me about)\b"#,
        #"^(?:请|請)?(?:跟我(?:说说|說說|讲讲|講講|介绍|介紹)|介绍一下|介紹一下|说说|說說|讲讲|講講)|(?:是什么|是什麼|係咩)[?？]?$"#,
    ]

    private static let abilitiesPatterns: [String] = [
        #"^(welche|was für) (aufgaben|dinge|sachen) (kannst|könntest) du( alles)?( für mich)? (erledigen|übernehmen|machen|tun)"# + end,
        #"^was (kannst|könntest) du( alles| eigentlich| denn| so)*( für mich)?( machen| tun)?"# + end,
        #"^wobei (kannst|könntest) du (mir )?helfen"# + end, #"^was sind deine (fähigkeiten|funktionen|aufgaben)"# + end,
        #"^welche (fähigkeiten|funktionen) hast du"# + end,
        #"^what (can|could) you do( for me)?"# + end, #"^what are you (able to|capable of) do(ing)?"# + end,
        #"^what are your (capabilities|abilities|skills|features)"# + end, #"^how can you help( me)?"# + end,
        #"^(que|qu'est-ce que tu) (sais|peux)(-tu)? faire"# + end, #"^¿?qué (puedes|sabes) hacer"# + end,
        #"^cosa (sai|puoi) fare"# + end, #"^o que (você )?(pode|sabe|consegue) fazer"# + end,
        #"^что ты (умеешь|можешь)( делать)?"# + end, #"^що ти (вмієш|можеш)( робити)?"# + end,
        #"^τι μπορείς να κάνεις"# + end, #"何ができ"#, #"^(뭘|무엇을) 할 수 있"#, #"^你(能|会|會|可以)做(什么|什麼)"#, #"^你(識|可以)做咩"#,
        #"^你(有|会|會)(什么|什麼|哪些)(功能|能力)"#, #"^你(能|可以)(帮|幫)我(做)?(什么|什麼)"#,
    ]

    /// The app's answer about itself.
    static func selfAnswer(_ topic: SelfTopic, assistant: Assistant, language: AppLanguage) -> String {
        let p = SelfPhrases.for(language)
        var model = assistant.modelName
        // "Apple Intelligence", not "Apple Intelligence von Apple".
        if let maker = assistant.modelMaker, !model.localizedCaseInsensitiveContains(maker) {
            model = p.modelBy.replacingOccurrences(of: "{model}", with: model)
                .replacingOccurrences(of: "{maker}", with: maker)
        }
        func fill(_ template: String) -> String {
            // What it says about looking things up and about where chats
            // are kept is the sentence for the settings as they are.
            AppTruth.filled(template, language: language, settings: assistant.settings)
                .replacingOccurrences(of: "{model}", with: model)
                .replacingOccurrences(of: "{version}", with: assistant.appVersion)
        }
        let template: String
        switch topic {
        case .programmingLanguage: template = p.programmingLanguage
        case .origin: template = p.origin
        case .model: template = p.model
        case .coding: template = p.coding
        case .about: template = assistant.seesPictures ? p.about : p.aboutNoPictures
        case .abilities: template = assistant.seesPictures ? p.abilities : p.abilitiesNoPictures
        }
        guard !assistant.installed else { return fill(template) }
        return p.notInstalled.replacingOccurrences(of: "{model}", with: assistant.modelName)
            + "\n\n" + fill(template)
    }

    private static func matches(_ text: String, _ patterns: [String]) -> Bool {
        patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    /// The end of a question that asks nothing more. A closing "bitte" or
    /// "please" asks nothing more either: "Wer bist du bitte?" went to the
    /// model for that one word.
    private static let end = #"(?:[,\s]+(?:bitte|please))?\s*[?？.!。;]*\s*$"#

    private static let programmingLanguagePatterns: [String] = [
        #"\b(in )?welche[rnm]? (programmier)?sprache (bist|wurdest) du\b"#,
        #"\bwomit (bist|wurdest) du (programmiert|geschrieben|entwickelt|gebaut|gemacht|codiert)\b"#,
        #"\bin was (bist|wurdest) du (programmiert|geschrieben|codiert)\b"#,
        #"\bwie (bist|wurdest) du programmiert\b"#,
        #"\bwelche programmiersprache (verwendest|nutzt|benutzt) du\b"#,
        #"\b(bist|wurdest) du in (python|swift|java|javascript|c\+\+|c#|rust|go) (programmiert|geschrieben)\b"#,
        #"\bwhat (programming )?language (are|were) you (written|programmed|coded|built|made|developed)( in)?\b"#,
        #"\bwhich (programming )?language (are|were) you (written|programmed|coded|built|made|developed)( in)?\b"#,
        #"\bwhat (are|were) you (written|programmed|coded|built) in\b"#,
        #"\b(are|were) you (written|programmed|coded) in (python|swift|java|javascript|c\+\+|c#|rust|go)\b"#,
        #"\b(dans|en) quel langage (es-tu|êtes-vous|as-tu été|avez-vous été|tu es) (programmé|écrit|codé|développé)"#,
        #"\ben qué (lenguaje|idioma) (estás|fuiste|está|eres) (programad|escrit)"#,
        #"\bin (che|quale) linguaggio (sei|sei stato|è stato) (programmat|scritt)"#,
        #"\bem (que|qual) linguagem (você |tu )?(foi|é|está|foste|és) (programad|escrit)"#,
        #"на каком языке (программирования )?(ты )?(написан|запрограммирован)"#,
        #"якою мовою (програмування )?(ти )?(написан|запрограмован)"#,
        #"σε ποια γλώσσα (προγραμματισμού )?(είσαι |έχεις )?(γραμμέν|προγραμματισμέν)"#,
        #"(何の|どの)(プログラミング)?言語で(作|書か|プログラム|開発)"#,
        #"(어떤|무슨) (프로그래밍 )?언어로 (만들|작성|프로그래밍|개발)"#,
        #"用(什么|什麼|哪种|哪種|咩)(编程|程式設計|程式|編程)?(语言|語言)(编写|撰寫|寫|写|开发|開發|编程|編程|做)"#,
    ]

    private static let codingPatterns: [String] = [
        // "In welchen Sprachen könntest du programmieren", "Kannst du programmieren?"
        #"\b(in )?welche[rn]? (programmier)?sprachen? (kannst|könntest) du (programmieren|coden|code schreiben)"# + end,
        #"^(kannst|könntest) du (auch |eigentlich |überhaupt )?(programmieren|coden|code schreiben)"# + end,
        #"^(kannst|könntest) du (mir |für mich |uns )?(auch )?(eine |ein )?(app|apps|programm|programme|software|anwendung|anwendungen|spiel|spiele)( für mich| für das iphone| fürs iphone| für ios| für android)? (programmieren|schreiben|entwickeln|bauen|erstellen|machen)"# + end,
        #"\bwhat (programming )?languages? can you (program|code|write)( in)?"# + end,
        #"^(can|could) you (program|code)"# + end,
        #"^(can|could) you (make|write|build|program|create|develop|code) (me )?(an? |my )?(app|apps|program|programs|application|game|software)( for me| for (the )?iphone| for ios| for android)?"# + end,
        #"^(peux|pourrais)-tu (me )?(programmer|coder|créer|développer|écrire) (une |un )?(app|application|programme|logiciel|jeu)"# + end,
        #"^(sais|peux)-tu programmer"# + end,
        #"^(puedes|podrías) (programar|hacerme|crearme|desarrollarme|programarme)( una| un)? ?(app|aplicación|programa|juego)?"# + end,
        #"^(puoi|potresti) (programmarmi|programmare|creare|crearmi|sviluppare)( un'| una| un)? ?(app|applicazione|programma|gioco)?"# + end,
        #"^(você )?(pode|poderia|podes) (programar|criar|desenvolver|fazer)( um| uma)? ?(app|aplicativo|programa|jogo)?( para mim)?"# + end,
        #"^(ты )?(можешь|умеешь|мог бы) (программировать|написать (мне )?(приложение|программу|игру)|сделать (мне )?(приложение|программу))"# + end,
        #"^(ти )?(можеш|вмієш|міг би) (програмувати|написати (мені )?(застосунок|програму|гру)|зробити (мені )?(застосунок|програму))"# + end,
        #"^μπορείς να (προγραμματίσεις|γράψεις (μου )?(μια |ένα )?(εφαρμογή|πρόγραμμα|παιχνίδι))"# + end,
        #"^(プログラミングでき|アプリを?(作れ|作って|開発でき))"#,
        #"^(프로그래밍 ?할 수 있|앱을? (만들 수|만들어 줄 수))"#,
        #"^你?(会|會|能|可以)(编程|編程|写程序|寫程式|写代码|寫代碼)"#,
    ]

    private static let modelPatterns: [String] = [
        #"\bwelche[sr]? (sprach|ki-?)?modell (bist du|steckt in dir|verwendest du|nutzt du|benutzt du|läuft hier)"#,
        #"\bauf welche[mr]? (sprach|ki-?)?modell (basierst|beruhst|läufst) du"#,
        #"\bwas für ein (sprach|ki-?)?modell bist du"#,
        #"^(bist du|du bist) (chatgpt|gpt|qwen|gemma|llama|claude|gemini|siri|alexa|copilot)"#,
        #"\b(which|what) (ai |language |llm )?model (are you|do you use|is this|powers you|runs here|are you based on)"#,
        #"\bwhat llm\b"#, #"^are you (chatgpt|gpt|qwen|gemma|llama|claude|gemini|siri|alexa|copilot)"#,
        #"\bquel (modèle|modele)( d'ia| de langage)? (es-tu|utilises-tu)"#, #"\bqué modelo (eres|usas)"#,
        #"\bche modello (sei|usi)"#, #"\bqual modelo (você é|usa|és)"#, #"какая (ты )?модель"#, #"яка (ти )?модель"#,
        #"ποιο μοντέλο"#, #"(どの|何の)モデル"#, #"(어떤|무슨) 모델"#, #"(什么|什麼|邊個|哪个|哪個|哪一个|哪一個|哪种|哪種)模型"#,
    ]

    private static let originPatterns: [String] = [
        #"\bwann (wurdest|bist) du (erschaffen|entwickelt|erstellt|gebaut|programmiert|gemacht|geboren|veröffentlicht|erfunden|entstanden|erschienen|trainiert|geschaffen|kreiert)"#,
        #"\bwie alt bist du\b"#, #"\bseit wann gibt es dich\b"#, #"\bwoher kommst du\b"#,
        #"\bwer hat dich (erschaffen|entwickelt|erstellt|gebaut|programmiert|gemacht|erfunden|trainiert|geschaffen|kreiert|geschrieben)"#,
        #"\bvon wem (wurdest|bist) du\b"#, #"\bwo (wurdest|bist) du (entwickelt|gebaut|erschaffen|gemacht|programmiert)"#,
        #"\bwhen were you (created|made|built|developed|born|released|trained|programmed|invented)"#,
        #"\bhow old are you\b"#, #"\bwho (made|created|built|developed|programmed|trained|invented|wrote) you\b"#,
        #"\bwhere (were you (made|built|developed|created)|do you come from)\b"#,
        #"\bquand (as-tu|avez-vous) été (créé|conçu|développé)"#, #"\bqui t'a (créé|conçu|développé|programmé)"#, #"\bquel âge as-tu\b"#,
        #"\bcuándo (fuiste|te) (cread|crearon|desarrollad)"#, #"\bquién te (creó|hizo|desarrolló|programó)"#, #"\bcuántos años tienes\b"#,
        #"\bquando sei stat[oa] (creat|svilupp)"#, #"\bchi ti ha (creat|svilupp|programmat)"#, #"\bquanti anni hai\b"#,
        #"\bquando (você )?foi (criad|desenvolvid)"#, #"\bquem (te|o) (criou|desenvolveu|programou|fez)\b"#, #"\bquantos anos (você tem|tens)\b"#,
        #"когда тебя (создали|разработали|сделали)"#, #"кто тебя (создал|разработал|сделал|написал)"#, #"сколько тебе лет"#,
        #"коли тебе (створили|розробили|зробили)"#, #"хто тебе (створив|розробив|зробив|написав)"#, #"скільки тобі років"#,
        #"πότε (δημιουργήθηκες|φτιάχτηκες|σε έφτιαξαν)"#, #"ποιος σε (δημιούργησε|έφτιαξε|ανέπτυξε)"#, #"πόσων χρονών είσαι"#,
        #"いつ(作られ|開発され|生まれ)"#, #"誰が(あなた|君|きみ)を(作|開発)"#, #"(あなた|君)は何歳"#,
        #"언제 (만들어|개발되|태어)"#, #"누가 (너를|당신을|널) (만들|개발)"#, #"(너|당신)(는|은) 몇 살"#,
        #"你?(是)?(什么时候|什麼時候|幾時)(被)?(创建|创造|开发|制作|創建|創造|開發|製作|建立|推出|做出來|整)"#, #"(谁|誰|邊個)(创造|开发|制作|創造|開發|製作|設計|打造|整)(了|出)?你"#, #"你(几|幾)(岁|歲)"#,
    ]

    private static let aboutPatterns: [String] = [
        #"^(infos?|informationen?) (über|zu) dich"# + end,
        #"^(erzähl|erzähle|sag)( mir)? (etwas |was |mehr )?(über|von) dich"# + end,
        #"^(wer|was) bist du"# + end, #"^stell dich (bitte )?(mal )?vor"# + end,
        // The question for the assistant's name: the model, asked that,
        // gives the name of whatever it was trained as.
        #"^wie hei(ß|ss)t du( eigentlich)?"# + end, #"^wie ist dein name"# + end, #"^hast du einen namen"# + end,
        #"^what('s| is) your name"# + end, #"^do you have a name"# + end, #"^what (are you|should i) call(ed)?( you)?"# + end,
        #"^comment (tu )?t'appelles(-tu)?"# + end, #"^(¿)?c[oó]mo te llamas"# + end, #"^come ti chiami"# + end,
        #"^(como (você|tu) se chama|qual é o (seu|teu) nome)"# + end, #"^как тебя зовут"# + end, #"^як тебе звати"# + end,
        #"^πώς σε λένε"# + end, #"^(あなた|君|きみ)の(名前|なまえ)は"#, #"^이름이 (뭐|무엇)"#, #"^(네|당신) 이름"#,
        #"^你叫(什么|什麼|咩)"#, #"^你(的|嘅)名字"#, #"^(怎么|怎麼)(称呼|稱呼)你"#, #"^你有名字"#,
        #"^(tell me|talk) about yourself"# + end, #"^(who|what) are you"# + end, #"^introduce yourself"# + end,
        #"^(info|information) about you(rself)?"# + end,
        #"^qui es-tu"# + end, #"^parle-moi de toi"# + end, #"^présente-toi"# + end,
        #"^(quién|qué) eres"# + end, #"^háblame de ti"# + end, #"^preséntate"# + end,
        #"^(chi|cosa) sei"# + end, #"^parlami di te"# + end, #"^presentati"# + end,
        #"^(quem|o que) é você"# + end, #"^(fale|conte)(-me)? sobre (você|ti)"# + end, #"^apresente-se"# + end,
        #"^кто ты"# + end, #"^расскажи (мне )?о себе"# + end, #"^хто ти"# + end, #"^розкажи (мені )?про себе"# + end,
        #"^ποιος είσαι"# + end, #"^πες μου για (σένα|εσένα)"# + end,
        #"^(あなた|君|きみ)は(誰|だれ|何)"#, #"^自己紹介"#, #"^(너는|넌|당신은) (누구|뭐)"#, #"^자기소개"#,
        #"^你是(谁|誰|什么|什麼)"#, #"^介绍一下你自己"#, #"^介紹一下你自己"#, #"^你係(邊個|咩)"#,
        #"^(?:请|請)?(?:自我介绍|自我介紹)"#, #"^(?:跟我)?(?:说说|說說|讲讲|講講)你自己"#,
    ]

    // MARK: - UUIDs

    /// The app's answer to a question about a UUID in the message
    /// ("Bitte dekodiere diesen UUID-Code"), or nil when there is none or
    /// the message asks for something else (code that uses it).
    static func uuidAnswer(for message: String, language: AppLanguage, timeZone: TimeZone = .current) -> String? {
        guard let token = uuidToken(in: message), asksAboutUUID(message, token: token) else { return nil }
        return UUIDReport(token).answer(language: language, message: message, timeZone: timeZone)
    }

    /// Something shaped like a UUID: five groups of letters and digits
    /// joined by hyphens, or 32 hexadecimal digits in one piece when the
    /// message says "UUID". Wrong lengths are kept, so the answer can say
    /// what is wrong with them.
    static func uuidToken(in message: String) -> String? {
        let grouped = #"(?<![\p{L}\p{N}-])[\p{L}\p{N}]{4,12}-[\p{L}\p{N}]{2,6}-[\p{L}\p{N}]{2,6}-[\p{L}\p{N}]{2,6}-[\p{L}\p{N}]{6,16}(?![\p{L}\p{N}-])"#
        if let range = message.range(of: grouped, options: .regularExpression) {
            let token = String(message[range])
            // Mostly hexadecimal and with digits in it: a UUID, perhaps a
            // wrong one; not a chain of words.
            let body = token.filter { $0 != "-" }
            let hex = body.filter { $0.isHexDigit && $0.isASCII }.count
            if body.contains(where: \.isNumber), Double(hex) >= Double(body.count) * 0.8 { return token }
        }
        let lower = message.lowercased()
        if lower.contains("uuid") || lower.contains("guid"),
           let range = message.range(of: #"(?<![\p{L}\p{N}])[0-9a-fA-F]{28,36}(?![\p{L}\p{N}])"#, options: .regularExpression) {
            return String(message[range])
        }
        return nil
    }

    private static func asksAboutUUID(_ message: String, token: String) -> Bool {
        let rest = message.replacingOccurrences(of: token, with: " ").lowercased()
        // Code that uses the UUID is the model's job.
        if rest.range(of: #"\b(schreib|erstell|generier|programmier|write|generate|create|make|écris|escribe|scrivi|escreva|напиши)\w*\b.{0,40}\b(code|funktion|function|script|skript|programm|program|klasse|class|query|abfrage|sql|regex)"#,
                      options: .regularExpression) != nil { return false }
        if rest.split(whereSeparator: { !$0.isLetter }).isEmpty { return true }
        return rest.range(of: uuidAskPattern, options: .regularExpression) != nil
    }

    private static let uuidAskPattern =
        #"(uuid|guid|dekodier|decodier|interpretier|entschlüssel|prüf|gültig|valid|erklär|bedeut|version|analysier|rekonstru|zurück|was (ist|sagt|steckt)|decode|interpret|check|explain|mean|what (is|does)|revers|decrypt|tell me|décod|vérifi|signifi|explique|decodific|verific|significa|explica|interpreta|decifr|spiega|расшифр|провер|что (это|значит)|розшифр|перевір|що (це|означає)|αποκωδικ|έλεγξ|εξήγησ|解読|デコード|確認|意味|해독|디코드|확인|의미|解码|解碼|解读|解讀|检查|檢查|验证|驗證|意思|含义|含義)"#

    /// What a UUID-shaped string says about itself (RFC 9562).
    struct UUIDReport {
        let text: String
        let hexDigits: [Character]
        let badCharacters: [Character]
        let groupLengths: [Int]
        let wellFormed: Bool
        let bytes: [UInt8]

        init(_ text: String) {
            self.text = text
            let body = Array(text.filter { $0 != "-" })
            hexDigits = body.filter { $0.isHexDigit && $0.isASCII }
            var bad: [Character] = []
            for character in body where !(character.isHexDigit && character.isASCII) && !bad.contains(character) {
                bad.append(character)
            }
            badCharacters = bad
            groupLengths = text.split(separator: "-", omittingEmptySubsequences: false).map(\.count)
            let grouped = groupLengths == [8, 4, 4, 4, 12]
            let plain = !text.contains("-") && body.count == 32
            wellFormed = bad.isEmpty && hexDigits.count == 32 && (grouped || plain)
            var result: [UInt8] = []
            if wellFormed {
                for index in stride(from: 0, to: 32, by: 2) {
                    result.append(UInt8(String(hexDigits[index...index + 1]), radix: 16) ?? 0)
                }
            }
            bytes = result
        }

        var version: Int { bytes.count == 16 ? Int(bytes[6] >> 4) : -1 }
        /// The variant of RFC 9562: the top bits of the ninth byte are 10.
        var standardVariant: Bool { bytes.count == 16 && bytes[8] & 0xC0 == 0x80 }
        var isNil: Bool { bytes.count == 16 && bytes.allSatisfy { $0 == 0 } }
        var isMax: Bool { bytes.count == 16 && bytes.allSatisfy { $0 == 0xFF } }

        /// The moment in a time-based UUID (versions 1, 6 and 7).
        var timestamp: Date? {
            guard bytes.count == 16 else { return nil }
            func value(_ range: Range<Int>) -> UInt64 { range.reduce(UInt64(0)) { $0 << 8 | UInt64(bytes[$1]) } }
            switch version {
            case 1, 6:
                let high = UInt64(bytes[6] & 0x0F) << 8 | UInt64(bytes[7])
                let ticks: UInt64 = version == 1
                    ? high << 48 | value(4..<6) << 32 | value(0..<4)
                    : value(0..<6) << 12 | high
                // 100-nanosecond steps since 15 October 1582.
                let offset: UInt64 = 0x01B2_1DD2_1381_4000
                guard ticks >= offset else { return nil }
                return Date(timeIntervalSince1970: Double(ticks - offset) / 10_000_000)
            case 7:
                return Date(timeIntervalSince1970: Double(value(0..<6)) / 1000)
            default:
                return nil
            }
        }

        /// The standard namespaces of RFC 9562, for checking a name.
        static let namespaces: [(name: String, uuid: [UInt8])] = [
            ("DNS", [0x6b, 0xa7, 0xb8, 0x10, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]),
            ("URL", [0x6b, 0xa7, 0xb8, 0x11, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]),
            ("OID", [0x6b, 0xa7, 0xb8, 0x12, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]),
            ("X.500", [0x6b, 0xa7, 0xb8, 0x14, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]),
        ]

        /// The name-based UUID of `name` in `namespace` (version 3 or 5).
        static func nameBased(_ name: String, namespace: [UInt8], version: Int) -> [UInt8] {
            let data = Data(namespace + Array(name.utf8))
            var hash: [UInt8] = version == 3 ? Array(Insecure.MD5.hash(data: data)) : Array(Insecure.SHA1.hash(data: data))
            hash = Array(hash.prefix(16))
            hash[6] = hash[6] & 0x0F | UInt8(version << 4)
            hash[8] = hash[8] & 0x3F | 0x80
            return hash
        }

        /// Names in the message that could have made this UUID: each line,
        /// the part after a colon, and anything in quotation marks.
        static func candidateNames(in message: String, excluding token: String) -> [String] {
            var candidates: [String] = []
            func add(_ raw: Substring) {
                let trimmed = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'„“”«»‚‘’")))
                guard !trimmed.isEmpty, trimmed.count <= 200, !trimmed.contains(token), !candidates.contains(trimmed) else { return }
                candidates.append(trimmed)
            }
            for line in message.split(whereSeparator: \.isNewline) {
                add(line)
                if let colon = line.lastIndex(of: ":") { add(line[line.index(after: colon)...]) }
            }
            if let quoted = try? NSRegularExpression(pattern: #"["„“«»‚‘']([^"„“”«»‚‘’']{1,120})["“”«»‘’']"#) {
                let range = NSRange(message.startIndex..., in: message)
                for match in quoted.matches(in: message, range: range) {
                    if let found = Range(match.range(at: 1), in: message) { add(message[found]) }
                }
            }
            return candidates
        }

        /// The name and namespace that make this UUID, if the message has one.
        func matchingName(in message: String) -> (name: String, namespace: String)? {
            guard version == 3 || version == 5 else { return nil }
            for name in Self.candidateNames(in: message, excluding: text) {
                for namespace in Self.namespaces where Self.nameBased(name, namespace: namespace.uuid, version: version) == bytes {
                    return (name, namespace.name)
                }
            }
            return nil
        }

        /// The one plausible name in the message, for saying that it does
        /// not match: a short line of its own, or the part after a colon,
        /// that is not a sentence.
        func statedName(in message: String) -> String? {
            let names = Self.candidateNames(in: message, excluding: text).filter { name in
                name.count <= 80 && !name.hasSuffix("?") && !name.hasSuffix(".") && !name.hasSuffix(":")
                    && name.split(separator: " ").count <= 8
            }
            return names.count == 1 ? names[0] : nil
        }

        func answer(language: AppLanguage, message: String, timeZone: TimeZone) -> String {
            let p = UUIDPhrases.for(language)
            var parts: [String] = []
            guard wellFormed else {
                var reasons: [String] = []
                if !badCharacters.isEmpty {
                    reasons.append(p.badCharacters.replacingOccurrences(of: "{chars}", with: badCharacters.map(String.init).joined(separator: ", ")))
                }
                let length = text.filter { $0 != "-" }.count
                if length != 32 {
                    reasons.append(p.wrongCount.replacingOccurrences(of: "{n}", with: String(length)))
                } else if badCharacters.isEmpty, text.contains("-") {
                    reasons.append(p.wrongGroups.replacingOccurrences(of: "{groups}", with: groupLengths.map(String.init).joined(separator: "-")))
                }
                parts.append(p.invalid.replacingOccurrences(of: "{uuid}", with: text) + " " + reasons.joined(separator: " "))
                parts.append(p.format)
                parts.append(p.computed)
                return parts.joined(separator: "\n\n")
            }
            parts.append(p.valid.replacingOccurrences(of: "{uuid}", with: text)
                + (text.contains("-") ? "" : " " + p.noHyphens))
            if isNil {
                parts.append(p.nilUUID)
            } else if isMax {
                parts.append(p.maxUUID)
            } else if !standardVariant {
                parts.append(p.otherVariant)
            } else {
                let kind = p.kinds[version] ?? p.unknownVersion
                parts.append(p.versionLine.replacingOccurrences(of: "{v}", with: String(version))
                    .replacingOccurrences(of: "{kind}", with: kind))
                if let date = timestamp {
                    let locale = language.locale ?? Locale(identifier: "en")
                    var style = Date.FormatStyle(date: .long, time: .standard, locale: locale, timeZone: timeZone)
                    style.calendar = Calendar(identifier: .gregorian)
                    parts.append(p.timestamp.replacingOccurrences(of: "{date}", with: date.formatted(style)))
                }
                switch version {
                case 3, 5:
                    parts.append(p.oneWay)
                    if let match = matchingName(in: message) {
                        parts.append(p.nameMatches.replacingOccurrences(of: "{v}", with: String(version))
                            .replacingOccurrences(of: "{name}", with: match.name)
                            .replacingOccurrences(of: "{namespace}", with: match.namespace))
                    } else if let name = statedName(in: message) {
                        parts.append(p.nameDoesNotMatch.replacingOccurrences(of: "{v}", with: String(version))
                            .replacingOccurrences(of: "{name}", with: name))
                    }
                case 4:
                    parts.append(p.random)
                default:
                    break
                }
            }
            parts.append(p.computed)
            return parts.joined(separator: "\n\n")
        }
    }
}
