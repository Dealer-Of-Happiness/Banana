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
    }

    /// The app's own answer to `question`, if it is one the app answers
    /// exactly: about the assistant itself (not while a persona speaks,
    /// whose "Wer bist du?" is the persona's), or about a UUID in it.
    static func answer(for question: String, assistant: Assistant, language: AppLanguage,
                       personaActive: Bool = false, timeZone: TimeZone = .current) -> String? {
        if !personaActive, let topic = selfTopic(of: question) {
            return selfAnswer(topic, assistant: assistant, language: language)
        }
        return uuidAnswer(for: question, language: language, timeZone: timeZone)
    }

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
    }

    /// The topic of a question about the assistant itself, or nil. Narrow
    /// on purpose: a question with a task in it ("Kannst du mir eine App
    /// programmieren, die ...") is the model's to answer.
    static func selfTopic(of question: String) -> SelfTopic? {
        let text = question.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 160 else { return nil }
        if matches(text, programmingLanguagePatterns) { return .programmingLanguage }
        if matches(text, codingPatterns) { return .coding }
        if matches(text, modelPatterns) { return .model }
        if matches(text, originPatterns) { return .origin }
        if matches(text, aboutPatterns) { return .about }
        return nil
    }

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
            template.replacingOccurrences(of: "{model}", with: model)
                .replacingOccurrences(of: "{version}", with: assistant.appVersion)
        }
        switch topic {
        case .programmingLanguage: return fill(p.programmingLanguage)
        case .origin: return fill(p.origin)
        case .model: return fill(p.model)
        case .coding: return fill(p.coding)
        case .about: return fill(assistant.seesPictures ? p.about : p.aboutNoPictures)
        }
    }

    private static func matches(_ text: String, _ patterns: [String]) -> Bool {
        patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    private static let end = #"\s*[?？.!。;]*\s*$"#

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
        #"用(什么|什麼|咩)(编程|程式|編程)?(语言|語言)(编写|寫|写|开发|開發|编程|編程)"#,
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
        #"^你?(会|會|能|可以)(编程|編程|写程序|寫程式)"#,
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
        #"ποιο μοντέλο"#, #"(どの|何の)モデル"#, #"(어떤|무슨) 모델"#, #"(什么|什麼|邊個|哪个|哪個)模型"#,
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
        #"你?(是)?(什么时候|什麼時候|幾時)(被)?(创建|创造|开发|制作|創建|創造|開發|製作|整)"#, #"(谁|誰|邊個)(创造|开发|制作|創造|開發|製作|整)(了)?你"#, #"你(几|幾)(岁|歲)"#,
    ]

    private static let aboutPatterns: [String] = [
        #"^(infos?|informationen?) (über|zu) dich"# + end,
        #"^(erzähl|erzähle|sag)( mir)? (etwas |was |mehr )?(über|von) dich"# + end,
        #"^(wer|was) bist du"# + end, #"^stell dich (bitte )?(mal )?vor"# + end,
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
        #"(uuid|guid|dekodier|decodier|interpretier|entschlüssel|prüf|gültig|valid|erklär|bedeut|version|analysier|rekonstru|zurück|was (ist|sagt|steckt)|decode|interpret|check|explain|mean|what (is|does)|revers|decrypt|tell me|décod|vérifi|signifi|explique|decodific|verific|significa|explica|interpreta|decifr|spiega|расшифр|провер|что (это|значит)|розшифр|перевір|що (це|означає)|αποκωδικ|έλεγξ|εξήγησ|解読|デコード|確認|意味|해독|디코드|확인|의미|解码|解碼|检查|檢查|意思|含义|含義)"#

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
