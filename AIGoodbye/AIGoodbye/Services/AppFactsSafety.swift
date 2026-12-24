//
//  AppFactsSafety.swift
//  AIGoodbye
//
//  Questions about the model's safety that the app answers itself: where
//  the model comes from, how its files are checked, what a wrong SHA-256
//  fingerprint means, whether installed models are checked too, and what
//  the model can reach. And a thank-you, which needs no model at all.
//
//  Asked these in 3.6.8, the smallest model said it had been downloaded
//  "from Alibaba Cloud", that it checks its own files, that a wrong
//  fingerprint means the file "was not compared with the right hash
//  algorithm", and that it had developed the app together with its
//  developer. The checks are the app's (`ModelPrefetcher`,
//  `BuiltInModelManifests`), so the app describes them.
//
//  Thanked at the end of a chat about a program, the same model announced
//  a mistake with input() and print() that was not there and wrote the
//  program out again, unchanged, as "corrected".
//

import Foundation

nonisolated extension AppFacts {

    // MARK: - Safety questions

    enum SafetyTopic: Equatable, Sendable {
        /// "Von welcher Quelle wird dein KI-Modell heruntergeladen?"
        case source
        /// "Wie wird überprüft, ob deine Modelldateien unverändert sind?"
        case verification
        /// "Was passiert, wenn eine Modelldatei einen falschen SHA-256-Fingerabdruck hat?"
        case mismatch
        /// "Werden bereits installierte Modelldateien ebenfalls überprüft?"
        case installed
        /// "Hat das Modell Zugriff auf meine Daten?", "Kann es Daten nach außen senden?"
        case access
    }

    /// The topic of a question about the model's origin, its files or what
    /// it can reach, or nil. Only questions that name the model (or ask
    /// "you" what you can reach), and never a task: "Schreib mir ein
    /// Skript, das SHA-256-Prüfsummen vergleicht" is the model's job.
    static func safetyTopic(of question: String) -> SafetyTopic? {
        let text = question.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Several questions in one message count: "Wenn ... nicht mit dem
        // erwarteten Fingerabdruck übereinstimmt, was passiert dann genau?
        // Wird die Datei gelöscht ...? Was passiert, wenn auch dort ...?"
        // is 285 characters, and under the old limit of 220 it went to the
        // model, which said the file is not deleted. A pasted text or code
        // is still not a question about the app.
        guard text.count <= 600, !text.contains("```"),
              text.components(separatedBy: "\n").count <= 8,
              isQuestion(text), !has(text, safetyTaskWords) else { return nil }
        let model = has(text, safetyModelWords)
        let hash = has(text, hashWords)
        let integrity = hash || has(text, integrityWords)
        if has(text, installedWords), has(text, checkWords) || integrity, model || has(text, fileWords) { return .installed }
        // "Was passiert, wenn eine Modelldatei nicht mit dem hinterlegten
        // SHA-256-Fingerabdruck übereinstimmt?", and "Welche Rolle spielt
        // der SHA-256-Fingerabdruck bei der Prüfung?" asked in the same
        // chat: the answer that says what the fingerprint is and what
        // happens when it differs. (In 3.6.9 the first got the answer on
        // how files are checked, the second went to the model, which said
        // the model is "not published" on Hugging Face.)
        if hash, has(text, wrongWords) || has(text, splitMismatch) || has(text, whatHappensWords),
           model || has(text, fileWords) || has(text, checkWords) { return .mismatch }
        if hash, has(text, roleWords), model || has(text, fileWords) || has(text, checkWords) { return .mismatch }
        if has(text, checkWords) || integrity, model, has(text, fileWords) || integrity { return .verification }
        if has(text, sourceWords), model, !has(text, firstPersonWords) { return .source }
        let you = has(text, youWords)
        if has(text, accessWords), has(text, privateWords), model || you { return .access }
        if has(text, sendWords), model || you { return .access }
        return nil
    }

    /// The app's answer about the model's origin, its files or what it can
    /// reach, for the model answering now.
    static func safetyAnswer(_ topic: SafetyTopic, assistant: Assistant, language: AppLanguage,
                             question: String = "") -> String {
        let p = SafetyPhrases.for(language)
        let s = SelfPhrases.for(language)
        var model = assistant.modelName
        if let maker = assistant.modelMaker, !model.localizedCaseInsensitiveContains(maker) {
            model = s.modelBy.replacingOccurrences(of: "{model}", with: model)
                .replacingOccurrences(of: "{maker}", with: maker)
        }
        let repo = assistant.huggingFaceId ?? ""
        let pinned = assistant.huggingFaceId.map { BuiltInModelManifests.manifest(for: $0) != nil } ?? false
        // What is true of the model selected now, after the general answer.
        let tail: String? = assistant.appleIntelligence ? p.verificationApple
            : (pinned || repo.isEmpty ? nil : p.verificationCustom)
        var answer: String
        switch topic {
        case .source:
            // A model on another of the user's devices was downloaded
            // there, not here: "AiGoodbye downloads it once from the
            // repository “”" was said of it, with an empty name.
            answer = assistant.onAnotherDevice ? AppTruth.DevicePhrases.for(language).sourceElsewhere
                : assistant.appleIntelligence ? p.sourceApple
                : (pinned || repo.isEmpty ? p.sourcePinned : p.sourceCustom)
        case .verification: answer = p.verification + (tail.map { " " + $0 } ?? "")
        case .mismatch: answer = p.mismatch + (tail.map { " " + $0 } ?? "")
        case .installed: answer = p.installed + (tail.map { " " + $0 } ?? "")
        case .access:
            // "Auf welche persönlichen Daten ... kann das KI-Modell
            // zugreifen?" is not a yes-or-no question; it was answered
            // "Nein." in 3.6.9.
            if isOpenQuestion(question.lowercased()), let end = p.access.firstIndex(where: { ".。".contains($0) }) {
                let body = p.access[p.access.index(after: end)...].drop { $0 == " " }
                answer = p.accessOpenLead + (p.accessOpenLead.hasSuffix("。") ? "" : " ") + body
            } else {
                answer = p.access
            }
        }
        answer = answer.replacingOccurrences(of: "{model}", with: model)
            .replacingOccurrences(of: "{repo}", with: repo)
        return answer + "\n\n" + p.byApp
    }

    private static func has(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// "Auf welche Daten ...?", "What can it access?": asks for a list, not
    /// a yes or a no.
    private static func isOpenQuestion(_ text: String) -> Bool {
        has(text.trimmingCharacters(in: .whitespaces), #"^(auf |an |zu |to |for |à |a |à quelles? |a qué |a quali |a quais |к |до |σε )?(welche\w*|worauf|wozu|was\b|which|what|quel\w*|qué|cuál\w*|qual\w*|quais|какие|каким|к каким|які|яких|до яких|ποια|ποιες|ποιους)|^(どの|何|어떤|무엇|哪些|哪|什么|什麼|邊啲)"#)
    }

    private static func isQuestion(_ text: String) -> Bool {
        text.contains("?") || text.contains("？") || has(text, questionOpeners)
    }

    private static let questionOpeners =
        #"^(wer|wann|welche[srmn]?|was|wie|wo|woher|womit|warum|wird|werden|ist|sind|hat|hast|haben|kann|kannst|können|gibt|darf|who|when|which|what|how|where|why|is|are|does|do|did|can|could|will|has|have|qui|quand|quel|quelle|qu'|comment|où|d'où|est-ce|peut|peux|a-t-il|quién|cuándo|qué|cuál|cómo|dónde|de dónde|puede|puedes|tiene|tienes|se |chi|quando|quale|cosa|come|dove|da dove|può|puoi|ha |hai|viene|vengono|quem|quando|qual|o que|como|onde|de onde|pode|podes|tem|é |são|кто|когда|какой|какую|что|как|где|откуда|может|можешь|есть|ли|хто|коли|який|яку|що|як|де|звідки|чи|може|можеш|ποιος|πότε|τι|πώς|πού|από πού|μπορεί|μπορείς|έχει|έχεις)\b|^(どこ|どう|誰|何|いつ)|^(어디|어떻게|누가|무엇|언제)|^(哪|怎么|怎麼|如何|为什么|為什麼|谁|誰|什么|什麼|点样|點樣|邊度)"#

    /// A task, not a question about the model.
    private static let safetyTaskWords =
        #"\b(schreib\w*|erstell\w*|programmier\w*|generier\w*|implementier\w*|write|create|generate|implement|code (a|an|me)|écris|crée|génère|escribe|crea|genera|scrivi|escreva|crie|gere|напиши|создай|сгенерируй|створи|γράψε|δημιούργησε)\b|書いて|作って|작성해|만들어|写一个|寫一個|写个|寫個|生成一个|生成一個|產生一個|帮我写|幫我寫"#

    private static let safetyModelWords =
        #"modell|\bmodels?\b|modèle|modelo|modello|модел|μοντέλ|モデル|모델|模型|\b(ki|ai|ia|llm)\b|aigoodbye|gewichte|weights"#

    private static let fileWords =
        #"datei|\bfiles?\b|fichier|archivo|\bfile\b|arquivo|файл|αρχεί|ファイル|파일|文件|檔案|gewichte|weights|poids|pesos|pesi|веса|ваги|βάρη|重み|가중치|权重|權重"#

    private static let hashWords =
        #"sha-?\s?256|\bsha\b|prüfsumme|fingerabdr|\bhash|checksum|fingerprint|empreinte|somme de contrôle|huella|suma de (verificación|comprobación)|impronta|somma di controllo|impressão digital|soma de verificação|контрольн\w* сумм|хэш|хеш|отпечат|відбит|αποτύπωμα|άθροισμα ελέγχου|ハッシュ|チェックサム|フィンガープリント|指紋|해시|체크섬|지문|哈希|雜湊|校验和|校驗和|檢查碼|指纹"#

    private static let wrongWords =
        #"falsch|abweich|stimmt nicht|nicht überein|passt nicht|wrong|incorrect|mismatch|(doesn't|does not|don't|do not) match|\bfaux|fausse|ne correspond|no coincide|erróne|equivocad|incorrect|sbagliat|errat|non corrisponde|errad|incorret|não (bate|confere|corresponde)|неправильн|неверн|не совпада|не збіга|хибн|λάθος|λανθασμέν|δεν ταιριάζ|違う|一致しない|間違|틀린|틀리|일치하지|不对|不對|不一致|不匹配|不符|不吻合|對不上|错误|錯誤"#

    /// "nicht mit dem hinterlegten SHA-256-Fingerabdruck übereinstimmt":
    /// the negation and the verb apart.
    private static let splitMismatch =
        #"\b(nicht|not|pas|no|non|não|не|δεν)\b.{0,70}(überein|match|correspond|coincid|corrispond|confer|bate|совпада|збіга|ταιριάζ)|stimmt.{0,50}\bnicht\b"#

    private static let whatHappensWords =
        #"was passiert|was geschieht|was macht die app|what happens|what does the app do|qu'est-ce qui se passe|que se passe|qu'arrive|qué pasa|qué ocurre|qué sucede|cosa succede|cosa accade|o que acontece|o que ocorre|что произойдёт|что произойдет|что происходит|что будет|що станеться|що відбувається|що буде|τι συμβαίνει|τι γίνεται|どうなる|어떻게 되|会怎样|會怎樣|会怎么样|會怎麼樣|會點樣|会发生什么|會發生什麼"#

    private static let roleWords =
        #"\brolle\b|wozu|wofür|bedeutet|bedeutung|\bwas ist\b|was sagt|\brole\b|purpose|what is|what does .{0,30}mean|\brôle\b|à quoi sert|\bsert\b|\bpapel\b|para qué sirve|\bruolo\b|a cosa serve|para que serve|\bроль\b|для чего|зачем|\bроль\b|для чого|навіщо|\bρόλο\b|σε τι χρησιμεύει|役割|何のため|역할|무슨 의미|作用|用途|有什么用|有什麼用|用來做什麼|用嚟做咩"#

    private static let checkWords =
        #"geprüft|überprüf|\bprüf|verifiz|kontrollier|sichergestellt|\bchecked\b|\bcheck(s|ed|ing)?\b|verif|vérifi|contrôl|comprob|controll|провер|перевір|ελέγχ|έλεγχ|検証|確認|チェック|검증|확인|验证|驗證|检查|檢查|校验|校驗|查核|核对|核對"#

    private static let integrityWords =
        #"unverändert|\becht\b|authentisch|manipul|integrität|unchanged|authentic|genuine|tamper|integrity|unmodified|authentique|intègre|non modifié|auténtic|intact|alterad|autentic|manomess|inalterat|íntegr|подлинн|неизмен|подмен|справжн|незмін|підробл|γνήσι|αυθεντ|αμετάβλητ|改ざん|本物|변조|진짜|篡改|竄改|被改過|真实|真實|原装|原裝|原版"#

    private static let installedWords =
        #"bereits installiert|schon installiert|installierte|vorhandene|already installed|existing|installed|déjà installé|ya instalad|già installat|já instalad|уже установлен|установленн|вже встановлен|встановлен|ήδη εγκατεστημέν|εγκατεστημέν|インストール済み|既にインストール|이미 설치|설치된|已安装|已安裝|已经安装|已經安裝|安裝好"#

    private static let sourceWords =
        #"woher|von wo|quelle|bezogen|stammt|herkunft|\bwo\b.{0,40}(herunter|geladen|download)|where.{0,40}(from|download)|which source|what source|\bsource\b|provenance|d'où|de dónde|desde dónde|\bfuente\b|\borigen\b|da dove|\bfonte\b|provenienza|de onde|origem|откуда|источник|звідки|джерело|από πού|πηγή|προέλευση|どこから|入手元|어디서|어디에서|출처|从哪|從哪|来源|來源|出处|出處"#

    private static let firstPersonWords =
        #"\b(ich|je|j'|yo|io|eu|я|εγώ)\b|私|我|나는|제가"#

    private static let youWords =
        #"\b(du|dich|dir|dein\w*|you|your|tu|toi|ton|ta|tes|vous|tú|ti|tuo|tua|você|seu|sua|ты|тебя|тебе|твой|твоя|ти|твій|твоя|εσύ|σου)\b|あなた|君|너|당신|你"#

    private static let accessWords =
        #"zugriff|zugreifen|\baccess|accéder|accès|acceder|acceso|accedere|accesso|acessar|acesso|доступ|πρόσβαση|アクセス|접근|访问|訪問|存取|取用|读取|讀取"#

    private static let privateWords =
        #"passw|daten|dateien|fotos|kontakte|nachrichten|privat|persönlich|internet|\bdata\b|files|photos|contacts|messages|private|personal|mots? de passe|données|fichiers|contraseñ|datos|archivos|\bdati\b|archivi|senh|dados|arquivos|парол|данн|файл|контакт|фото|інтернет|интернет|κωδικ|δεδομέν|αρχεί|επαφ|διαδίκτυ|パスワード|データ|ファイル|写真|連絡先|インターネット|비밀번호|데이터|파일|사진|연락처|인터넷|密码|密碼|数据|數據|文件|檔案|照片|相片|联系人|聯絡人|通訊錄|互联网|互聯網|網絡|網路|網際網路|資料|訊息|个人|個人|私人"#

    private static let sendWords =
        #"internetverbindung|ins internet|verbindung\w* (herstell|aufbau)|daten (nach außen|senden|übertragen|schicken|weitergeben)|nach außen|übertrag|send(s|ing)? (data|my|information)|transmit|exfiltrat|\bleak|phone home|connect(s)? to the internet|go online|internet access|envoyer (des|mes) données|connexion internet|se connecter à internet|enviar (datos|mis)|conexión a internet|conectarse a internet|inviare (dati|i miei)|connessione a internet|collegarsi a internet|enviar (dados|meus)|conexão com a internet|conectar à internet|отправ\w* данн|передав\w* данн|выход\w* в интернет|подключ\w* к интернет|надсила\w* дан|переда\w* дан|підключ\w* до інтернет|στέλν\w* δεδομέν|στείλει δεδομέν|σύνδεση στο διαδίκτυο|συνδεθεί στο διαδίκτυο|データを送|インターネットに接続|데이터를 (보내|전송)|인터넷에 연결|发送数据|發送數據|上传数据|上傳數據|连接互联网|連接互聯網|联网|聯網|上網|傳送資料|上傳資料|傳資料|連上網路|連網|連上網際網路"#
}

nonisolated extension AppFacts {

    // MARK: - Thanks

    /// A short reply to a message that only thanks (and perhaps signs off),
    /// or nil. Anything else in it, a question or a request, is the
    /// model's: "Danke, und jetzt mach den Code kürzer" is not a thank-you.
    static func thanksAnswer(for message: String, language: AppLanguage) -> String? {
        guard message.count <= 300 else { return nil }
        let lines = message.components(separatedBy: .newlines).map(cleanedLine).filter { !$0.isEmpty }
        guard let first = lines.first, lines.count <= 6, isThanksLine(first) else { return nil }
        var signedOff = false
        for line in lines.dropFirst() {
            if isClosingLine(line) { signedOff = true; continue }
            if isThanksLine(line) { continue }
            if signedOff, isSignatureLine(line) { continue }
            return nil
        }
        return thanksReplies[language] ?? thanksReplies[.english]
    }

    /// Lowercased, without emoji and other symbols, spaces collapsed.
    private static func cleanedLine(_ line: String) -> String {
        let kept = line.lowercased().unicodeScalars.filter { scalar in
            CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar)
                || CharacterSet.whitespaces.contains(scalar) || ",.!?？！。、'’/-".unicodeScalars.contains(scalar)
        }
        return String(String.UnicodeScalarView(kept))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func isThanksLine(_ line: String) -> Bool {
        guard !line.contains("?"), !line.contains("？"), line.count <= 90,
              let match = line.range(of: thanksStart, options: .regularExpression) else { return false }
        var rest = String(line[match.upperBound...])
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.!！。、"))
        if rest.range(of: requestWords, options: .regularExpression) != nil { return false }
        // "Danke für deine Hilfe und Mühe": a few words saying what for.
        if let forPart = rest.range(of: thanksFor, options: .regularExpression) {
            let words = rest[forPart].split(separator: " ")
            guard words.count <= 7 else { return false }
            rest.removeSubrange(forPart)
            rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!！。、"))
        }
        return rest.isEmpty || rest.range(of: thanksPraise, options: .regularExpression) != nil
    }

    private static func isClosingLine(_ line: String) -> Bool {
        line.count <= 60 && line.range(of: closings, options: .regularExpression) != nil
    }

    /// A name under a sign-off: short, no question, no request.
    private static func isSignatureLine(_ line: String) -> Bool {
        line.count <= 60 && line.split(separator: " ").count <= 8 && !line.contains("?")
            && line.range(of: requestWords, options: .regularExpression) == nil
    }

    private static let thanksStart =
        #"^((ok(ay)?|super|toll|prima|perfekt|klasse|cool|great|perfect|awesome|nice|parfait|génial|perfecto|genial|perfetto|ottimo|perfeito|ótimo|отлично|супер|чудово|τέλεια|すごい|完璧|좋아요|완벽|太好了|好极了|好極了)[,.! ]+)?((vielen|herzlichen|tausend|besten|lieben|recht|many|merci|mille|muchas|mil|grazie|muito|большое|огромное|велике|щире|πολύ|本当に|정말|非常|真係)\s+)*(dank(e|eschön|schön)?|thank you|thanks?|thx|ty|merci|gracias|grazie|obrigad[oa]|valeu|спасибо|благодарю|дякую|ευχαριστώ|ευχαριστούμε|ありがとう(ございます|ございました)?|感謝します|감사합니다|감사해요|고마워요|고마워|谢谢|謝謝|感谢|感謝|多谢|多謝|唔該晒|唔該)"#

    private static let thanksFor =
        #"^((sehr|vielmals|schön|nochmal|noch mal|nochmals|so much|a lot|very much|again|beaucoup|mille fois|muchas|mucho|tante|mille|davvero|muito|большое|огромное|ещё раз|велике|ще раз|πολύ|本当に|정말|非常|好多)\s*)*((für|for|pour|por|per|para|за|για)\s+.+)?$"#

    /// Praise after the thanks: "Danke, das hat geholfen!"
    private static let thanksPraise =
        #"^(das hat (mir )?(sehr )?geholfen|hat geklappt|es funktioniert|funktioniert|super|toll|perfekt|klasse|that helped|it works|it worked|great|perfect|awesome|ça marche|c'est parfait|funciona|perfecto|funziona|perfetto|funcionou|perfeito|работает|отлично|працює|чудово|δουλεύει|τέλεια|助かりました|完璧|도움이 됐어요|완벽해요|有帮助|有幫助|好用|太好了|太棒了|幫了大忙)[ ,.!]*$"#

    private static let closings =
        #"^((liebe[n]?|viele|beste|herzliche|freundliche|mit freundlichen|schöne)\s+)?(gruß|grüße|grüßen)\b|^(lg|vg|mfg|bg)\b|^((best|kind|warm|many)\s+)?(regards|wishes)\b|^(cheers|best|bye|ciao|tschüss|tschau|bis bald|bis dann|see you|take care|à bientôt|cordialement|bises|amitiés|saludos|un saludo|hasta luego|saluti|a presto|cordiali saluti|un abbraccio|abraços|até logo|atenciosamente|с уважением|до встречи|пока|з повагою|до зустрічі|бувай|χαιρετισμούς|τα λέμε|よろしく|またね|안녕히|또 봐요|再见|再見|拜拜|掰掰)\b"#

    private static let requestWords =
        #"\b(mach|mache|schreib\w*|erklär\w*|zeig\w*|änder\w*|füg\w*|gib|nenn\w*|übersetz\w*|korrigier\w*|erstell\w*|kürz\w*|verbesser\w*|bitte|kannst|könntest|würdest|aber|make|write|explain|show|change|add|give|translate|fix|create|shorten|improve|please|can|could|would|but|fais|écris|explique|montre|ajoute|peux|mais|haz|escribe|explica|muestra|añade|puedes|pero|fai|scrivi|spiega|mostra|aggiungi|puoi|faça|escreva|mostre|adicione|pode|mas|сделай|напиши|объясни|покажи|добавь|можешь|но|зроби|поясни|додай|можеш|але|κάνε|γράψε|εξήγησε|δείξε|πρόσθεσε|μπορείς|αλλά)\b|して|書いて|教えて|해줘|써줘|알려줘|帮我|幫我|请|請|麻烦|麻煩"#

    static let thanksReplies: [AppLanguage: String] = [
        .english: "You're welcome! If you need anything else, just write.",
        .german: "Gern geschehen! Wenn du noch etwas brauchst, schreib mir einfach.",
        .french: "Avec plaisir ! Si tu as besoin d'autre chose, écris-moi.",
        .spanish: "¡De nada! Si necesitas algo más, escríbeme.",
        .italian: "Prego! Se ti serve altro, scrivimi pure.",
        .portuguese: "De nada! Se precisar de mais alguma coisa, é só escrever.",
        .russian: "Пожалуйста! Если нужно что-то ещё, просто напиши.",
        .ukrainian: "Будь ласка! Якщо ще щось знадобиться, просто напиши.",
        .greek: "Παρακαλώ! Αν χρειαστείς κάτι άλλο, απλώς γράψε μου.",
        .japanese: "どういたしまして！ほかにも必要なことがあれば、いつでも書いてください。",
        .korean: "천만에요! 더 필요한 게 있으면 언제든지 말씀해 주세요.",
        .mandarin: "不客气！如果还需要什么，随时告诉我。",
        .traditionalChinese: "不客氣！如果還需要什麼，隨時告訴我。",
        .cantonese: "唔使客氣！仲有咩需要，隨時同我講。",
    ]

    // MARK: - Indentation in code given back

    /// A sentence after code given back exactly, saying how each indented
    /// line is indented ("Zeile 2: 2 Leerzeichen, Zeile 3: 2 Leerzeichen").
    /// In a chat bubble two spaces look like one; told "Einrückung
    /// verändert" about code given back byte for byte, and asked "Wie viele
    /// Leerzeichen Einrückung hat jede Zeile?", the app now says. Nil when
    /// no line is indented, or one is indented with tabs.
    static func indentationNote(for code: String, language: AppLanguage) -> String? {
        let lines = code.components(separatedBy: "\n")
        var items: [String] = []
        for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let first = line.first, first == " " || first == "\t" else { continue }
            let leading = line.prefix { $0 == " " || $0 == "\t" }
            guard !leading.contains("\t") else { return nil }
            items.append(lineLabel(index + 1, language: language) + (fullWidth(language) ? "：" : ": ")
                         + spaces(leading.count, language: language))
        }
        guard !items.isEmpty else { return nil }
        let separator = fullWidth(language) ? "、" : ", "
        var list = items.prefix(8).joined(separator: separator)
        if items.count > 8 { list += separator + "…" }
        let template = indentTemplates[language] ?? indentTemplates[.english] ?? ""
        return template.replacingOccurrences(of: "{list}", with: list)
    }

    private static func fullWidth(_ language: AppLanguage) -> Bool {
        [.japanese, .mandarin, .cantonese, .traditionalChinese].contains(language)
    }

    private static func lineLabel(_ n: Int, language: AppLanguage) -> String {
        switch language {
        case .german: return "Zeile \(n)"
        case .french: return "ligne \(n)"
        case .spanish: return "línea \(n)"
        case .italian: return "riga \(n)"
        case .portuguese: return "linha \(n)"
        case .russian: return "строка \(n)"
        case .ukrainian: return "рядок \(n)"
        case .greek: return "γραμμή \(n)"
        case .japanese: return "\(n)行目"
        case .korean: return "\(n)번째 줄"
        case .mandarin, .cantonese, .traditionalChinese: return "第\(n)行"
        default: return "line \(n)"
        }
    }

    private static func spaces(_ n: Int, language: AppLanguage) -> String {
        switch language {
        case .german: return "\(n) Leerzeichen"
        case .french: return n == 1 ? "1 espace" : "\(n) espaces"
        case .spanish: return n == 1 ? "1 espacio" : "\(n) espacios"
        case .italian: return n == 1 ? "1 spazio" : "\(n) spazi"
        case .portuguese: return n == 1 ? "1 espaço" : "\(n) espaços"
        case .greek: return n == 1 ? "1 κενό" : "\(n) κενά"
        case .russian, .ukrainian:
            let ru = language == .russian
            let mod10 = n % 10, mod100 = n % 100
            if mod10 == 1 && mod100 != 11 { return "\(n) " + (ru ? "пробел" : "пробіл") }
            if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "\(n) " + (ru ? "пробела" : "пробіли") }
            return "\(n) " + (ru ? "пробелов" : "пробілів")
        case .japanese: return "\(n)個のスペース"
        case .korean: return "공백 \(n)개"
        case .mandarin: return "\(n)个空格"
        case .cantonese, .traditionalChinese: return "\(n)個空格"
        default: return n == 1 ? "1 space" : "\(n) spaces"
        }
    }

    static let indentTemplates: [AppLanguage: String] = [
        .english: "The indentation is exactly yours too: {list}.",
        .german: "Auch die Einrückungen sind genau wie bei dir: {list}.",
        .french: "L'indentation est aussi exactement la tienne : {list}.",
        .spanish: "La sangría también es exactamente la tuya: {list}.",
        .italian: "Anche il rientro è esattamente il tuo: {list}.",
        .portuguese: "O recuo também é exatamente o seu: {list}.",
        .russian: "Отступы тоже точно как у тебя: {list}.",
        .ukrainian: "Відступи теж точно як у тебе: {list}.",
        .greek: "Και οι εσοχές είναι ακριβώς όπως τις έγραψες: {list}.",
        .japanese: "インデントもそのままです：{list}。",
        .korean: "들여쓰기도 그대로입니다: {list}.",
        .mandarin: "缩进也完全一样：{list}。",
        .traditionalChinese: "縮排也和你寫的完全一樣：{list}。",
        .cantonese: "縮排都一模一樣：{list}。",
    ]
}
