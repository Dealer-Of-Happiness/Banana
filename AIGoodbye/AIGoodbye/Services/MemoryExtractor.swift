//
//  MemoryExtractor.swift
//  AIGoodbye
//
//  Reads a message for what it means to memory. No model involved: a rule
//  either fits or it does not, the same way every time.
//
//  - `command(in:)`: the user tells the app to remember, to forget, or to
//    show what it remembers. The chat acts on these itself and answers with
//    `MemoryAnswers`, instead of letting a model reply "I'll remember that"
//    and remember nothing.
//  - `suggestions(in:)`: something in a normal message that is worth
//    offering to remember ("Ich wohne in Lindau"). Only ever offered; the
//    user confirms. Not offered: questions, hypotheticals, quoted or pasted
//    text, stories and role play, things that are true only today, and
//    what a careful product does not store unasked (health, religion,
//    politics, sexuality, money). Those are saved only by an explicit
//    "remember that ...".
//  - `candidates(fromModelAnswer:)`: reads the model's answer to "what is
//    worth remembering from this chat?" (`PromptTemplate.memoryReview`)
//    into a list the user can tick.
//

import Foundation

nonisolated enum MemoryExtractor {

    // MARK: - Commands

    enum Command: Equatable, Sendable {
        /// "Remember that ...": `text` is what to save, in the user's
        /// words. `forProject` when they said "for this project".
        case save(text: String, forProject: Bool)
        /// "Forget that ...". Pass `query` to `MemoryStore.forget(matching:)`.
        ///
        /// `explicit` is false for a bare "forget X" / "vergiss X", which
        /// people also say about the conversation ("forget the last
        /// idea"): then act only when a fact matches, and otherwise let the
        /// model answer the message.
        case forget(query: String, explicit: Bool)
        /// "Forget everything about me". Ask before doing it.
        case forgetAll
        /// "What do you remember about me?"
        case list
    }

    /// The memory command `message` is, or nil for a normal message.
    static func command(in message: String) -> Command? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 400, !text.contains("\n\n") else { return nil }
        let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: " .!?。！？;;"))
        let range = NSRange(bare.startIndex..., in: bare)

        if bare.count <= 110 {
            if listPatterns.contains(where: { $0.firstMatch(in: bare, range: range) != nil }) { return .list }
            if forgetAllPatterns.contains(where: { $0.firstMatch(in: bare, range: range) != nil }) { return .forgetAll }
        }
        if let query = firstCapture(of: explicitForgetPatterns, in: bare), !forgetIdioms.contains(MemoryText.normalized(query)) {
            return .forget(query: query, explicit: true)
        }
        if let saved = save(in: text) { return saved }
        if bare.count <= 80, !bare.contains(where: { ".!?。！？".contains($0) }),
           let query = firstCapture(of: looseForgetPatterns, in: bare),
           !forgetIdioms.contains(MemoryText.normalized(query)) {
            return .forget(query: query, explicit: false)
        }
        return nil
    }

    private static func save(in text: String) -> Command? {
        // "Remember that evening in Bregenz?" asks; only "Can you remember
        // that ...?" is a request that ends in a question mark.
        if text.hasSuffix("?") || text.hasSuffix("？") {
            let polite = #"^(?:can|could|would|will|kannst|könntest|würdest|peux|puedes|puoi|pode)\b"#
            guard text.range(of: polite, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        }
        let range = NSRange(text.startIndex..., in: text)
        for pattern in savePatterns {
            guard let match = pattern.firstMatch(in: text, range: range),
                  let captured = Range(match.range(withName: "f"), in: text) else { continue }
            let fact = tidyFact(String(text[captured]))
            guard fact.count >= 2 else { return nil }
            // "Keep in mind that the readers are beginners. Write an
            // introduction." sets the scene for a request; it does not ask
            // for anything to be kept. Said alone, the same words do.
            if text.range(of: contextTrigger, options: [.regularExpression, .caseInsensitive]) != nil,
               fact.range(of: #"(?<!\d)[.!?。！？]\s*\S"#, options: .regularExpression) != nil {
                return nil
            }
            let project = match.range(withName: "p")
            return .save(text: fact, forProject: project.location != NSNotFound && project.length > 0)
        }
        // The phrases 3.x knew, some of which have no pattern above. Not
        // for "remember ...": the pattern above knows "remember that time
        // we ..." from a request, and the old prefix list does not.
        if text.range(of: #"^remember\b"#, options: [.regularExpression, .caseInsensitive]) == nil,
           let fact = MemoryStore.requestedFact(in: text).map(tidyFact), fact.count >= 2 {
            return .save(text: fact, forProject: false)
        }
        return nil
    }

    /// Ways of asking to remember that are just as often a way of giving
    /// context for what follows.
    private static let contextTrigger = #"^(?:\p{L}+[,]?\s+)?(?:keep\s+in\s+mind|don['’]?t\s+forget|do\s+not\s+forget|never\s+forget|denk(?:e)?\s+(?:bitte\s+)?(?:immer\s+)?daran|erinner(?:e)?\s+dich|behalt(?:e)?\s|vergiss\s+(?:bitte\s+)?nicht|vergess(?:e)?\s+(?:bitte\s+)?nicht|n['’]oublie\s+pas|ten\s+en\s+cuenta|no\s+olvides|tieni\s+a\s+mente|non\s+dimenticare|não\s+(?:se\s+)?esqueça|tenha\s+em\s+mente|не\s+забудь|не\s+забывай|не\s+забувай|имей\s+в\s+виду|май\s+на\s+увазі|μην\s+ξεχ|别忘了|別忘了|不要忘记|不要忘記|记得|記得)"#

    private static func firstCapture(of patterns: [NSRegularExpression], in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        for pattern in patterns {
            guard let match = pattern.firstMatch(in: text, range: range),
                  let captured = Range(match.range(withName: "f"), in: text) else { continue }
            let value = tidyFact(String(text[captured]))
            if value.count >= 2 { return value }
        }
        return nil
    }

    /// What was said, without the quotation marks or the full stop it came in.
    private static func tidyFact(_ raw: String) -> String {
        var fact = MemoryText.oneLine(raw)
        fact = fact.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”„«»「」『』"))
        while let last = fact.last, ".!。！".contains(last) { fact.removeLast() }
        return fact.trimmingCharacters(in: .whitespaces)
    }

    private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }

    /// Patterns of the tables below that did not compile. Empty; a test
    /// checks, because a broken pattern is only a phrase that never works.
    static var brokenPatterns: [String] {
        (saveSources + explicitForgetSources + looseForgetSources + forgetAllSources + listSources)
            .filter { (try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])) == nil }
    }

    // The fact is the group "f"; "p" is "for this project" when it was said.

    private static let savePatterns = compile(saveSources)
    private static let saveSources: [String] = [
        // English
        #"^(?:(?:hey|ok|okay|so|and|also)[,]?\s+)?(?:please\s+)?(?:can\s+you\s+|could\s+you\s+|would\s+you\s+)?(?:please\s+)?remember\s*(?<p>(?:for|in)\s+this\s+project\s*)?(?:,?\s*that\s+(?!time\b|one\b|thing\b|conversation\b|chat\b|day\b|night\b|you\b|when\b)|this\s*[:,]\s*|[:,]\s*)(?<f>.+?)\??$"#,
        #"^(?:please\s+)?remember\s+(?<f>(?:i|i['’]m|i['’]ve|my|we|our)\s.+)$"#,
        #"^(?:please\s+)?(?:keep\s+in\s+mind|don['’]?t\s+forget|do\s+not\s+forget|never\s+forget|make\s+a\s+note|memori[sz]e|save\s+(?:to|in)\s+(?:your\s+)?memory|add\s+to\s+(?:your\s+)?memory|store\s+in\s+(?:your\s+)?memory)\s*(?<p>(?:for|in)\s+this\s+project\s*)?(?:,?\s*that\s+|[:,]\s*)(?<f>.+)$"#,
        // German
        #"^(?:(?:hey|ok|okay|also|und)[,]?\s+)?(?:bitte\s+)?(?:merk(?:e)?|notier(?:e)?|speicher(?:e)?)\s+dir\s*(?:bitte\s*)?(?:mal\s*)?(?<p>(?:für|in)\s+dies(?:es|em)\s+projekt\s*)?(?:(?:das|folgendes)\s*[:,]\s*|,?\s*dass\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?:bitte\s+)?(?:kannst|könntest|würdest)\s+du\s+dir\s+(?:bitte\s+)?(?:mal\s+)?(?<p>(?:für|in)\s+dies(?:es|em)\s+projekt\s*)?merken\s*,?\s*dass\s+(?<f>.+?)\??$"#,
        #"^(?:bitte\s+)?(?:vergiss|vergess(?:e)?)\s+(?:bitte\s+)?nicht\s*,?\s*dass\s+(?<f>.+)$"#,
        #"^(?:bitte\s+)?(?:speicher(?:e)?|notier(?:e)?)\s*(?:bitte\s*)?(?:im\s+gedächtnis\s*)?(?:,?\s*dass\s+|:\s*)(?<f>.+)$"#,
        #"^(?:bitte\s+)?behalt(?:e)?\s+(?:bitte\s+)?(?:im\s+kopf|im\s+gedächtnis|im\s+hinterkopf)\s*,?\s*dass\s+(?<f>.+)$"#,
        #"^(?:bitte\s+)?(?:denk(?:e)?|erinner(?:e)?\s+dich)\s+(?:bitte\s+)?(?:immer\s+)?daran\s*,?\s*dass\s+(?<f>.+)$"#,
        #"^(?:für\s+dein\s+gedächtnis|fürs\s+gedächtnis|zum\s+merken)\s*[:,]\s*(?<f>.+)$"#,
        // French
        #"^(?:s['’]il\s+te\s+pla[iî]t,?\s+)?(?:retiens|souviens-toi|rappelle-toi|mémorise|n['’]oublie\s+pas)\s*(?<p>(?:pour|dans)\s+ce\s+projet\s*)?(?:,?\s*que\s+|,?\s*qu['’]|[:,]\s*)(?<f>.+)$"#,
        // Spanish
        #"^(?:por\s+favor,?\s+)?(?:recuerda|acuérdate\s+de|memoriza|ten\s+en\s+cuenta|no\s+olvides|guarda\s+en\s+(?:tu\s+)?memoria)\s*(?<p>(?:para|en)\s+este\s+proyecto\s*)?(?:,?\s*que\s+|[:,]\s*)(?<f>.+)$"#,
        // Italian
        #"^(?:per\s+favore,?\s+)?(?:ricorda(?:ti)?|memorizza|tieni\s+a\s+mente|non\s+dimenticare)\s*(?<p>(?:per|in)\s+questo\s+progetto\s*)?(?:,?\s*che\s+|[:,]\s*)(?<f>.+)$"#,
        // Portuguese
        #"^(?:por\s+favor,?\s+)?(?:lembre(?:-se)?(?:\s+de)?|memorize|não\s+(?:se\s+)?esqueça(?:\s+de)?|tenha\s+em\s+mente)\s*(?<p>(?:para\s+este|neste)\s+projeto\s*)?(?:,?\s*(?:de\s+)?que\s+|[:,]\s*)(?<f>.+)$"#,
        // Russian
        #"^(?:пожалуйста,?\s+)?(?:запомни|не\s+забудь|не\s+забывай|имей\s+в\s+виду)\s*(?<p>(?:для\s+этого\s+проекта|в\s+этом\s+проекте)\s*)?(?:,?\s*(?:что|що)\s+|[:,]\s*)(?<f>.+)$"#,
        // Ukrainian
        #"^(?:будь\s+ласка,?\s+)?(?:запам['’ʼ]ятай|не\s+забудь|не\s+забувай|май\s+на\s+увазі)\s*(?<p>(?:для\s+цього\s+про[єе]кту|[ву]\s+цьому\s+про[єе]кті)\s*)?(?:,?\s*що\s+|[:,]\s*)(?<f>.+)$"#,
        // Greek
        #"^(?:σε\s+παρακαλώ,?\s+)?(?:θυμήσου|να\s+θυμάσαι|μην\s+ξεχάσεις|μην\s+ξεχνάς|κράτα\s+στη\s+μνήμη\s+σου)\s*(?<p>(?:για\s+αυτό|γι['’]\s*αυτό|σε\s+αυτό|σ['’]\s*αυτό)\s+το\s+έργο\s*)?(?:,?\s*ότι\s+|,?\s*πως\s+|[:,]\s*)(?<f>.+)$"#,
        // Japanese: at the start with a colon, or at the end of the sentence.
        #"^(?<p>このプロジェクト(?:(?:用に|のために|では)[、,]?|で[、,])\s*)?(?:覚えておいて|覚えて|記憶して|メモして)(?:ください|ね)?[:：、,]\s*(?<f>.+)$"#,
        #"^(?<p>このプロジェクト(?:(?:用に|のために|では)[、,]?|で[、,])\s*)?(?<f>.+?)(?:ということ|こと|って)?を?(?:覚えておいて|覚えていて|覚えて|記憶して|忘れないで)(?:ください|ね|くれ)?$"#,
        // Korean
        #"^(?<p>이\s*프로젝트(?:(?:에서는|용으로|를\s*위해)[,]?|에서,)\s*)?(?:기억해\s*(?:줘|주세요)?|기억해\s*둬|메모해\s*(?:줘|주세요)?)[:：,]\s*(?<f>.+)$"#,
        #"^(?<p>이\s*프로젝트(?:(?:에서는|용으로|를\s*위해)[,]?|에서,)\s*)?(?<f>.+?)(?:(?:이)?라는|다는)\s*(?:걸|것을|거)\s*(?:기억해\s*(?:줘|주세요|둬)?|잊지\s*마(?:세요)?)$"#,
        // Chinese
        // (Simplified, Traditional and Cantonese; "in this project" comes
        // before the verb or right after it.)
        #"^(?:请|請)?(?<p>(?:在|喺|为|為)(?:这个|這個|呢個)(?:项目|項目|專案)(?:里面|裡面|里|裡|中|入面|度)?[,，]?\s*)(?:请|請)?(?:帮我|幫我)?(?:记住|記住|記下來|記下|記低|记得|記得|别忘了|別忘了|不要忘记|不要忘記|唔好唔記得)[:：,，]?\s*(?<f>.+)$"#,
        #"^(?:请|請)?(?:帮我|幫我)?(?:记住|記住|記下來|記下|記低|记得|記得|别忘了|別忘了|不要忘记|不要忘記|唔好唔記得)[:：,，]?\s*(?<p>(?:在|喺|为|為)(?:这个|這個|呢個)(?:项目|項目|專案)(?:里面|裡面|里|裡|中|入面|度)?[,，:：]?\s*)?(?<f>.+)$"#,
        // "For this project, remember that ...": the project named first.
        // English and German know it after the verb (above); said first it is
        // the usual order in the other languages too.
        #"^(?<p>(?:for|in)\s+this\s+project)[,:]?\s+(?:please\s+)?(?:remember|keep\s+in\s+mind|don['’]?t\s+forget|note)\s*(?:,?\s*that\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>(?:für|in)\s+dies(?:es|em)\s+projekt)[,:]?\s+(?:bitte\s+)?(?:merk(?:e)?|notier(?:e)?|speicher(?:e)?)\s+dir\s*(?:bitte\s*)?(?:,?\s*dass\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>(?:pour|dans)\s+ce\s+projet)[,:]?\s+(?:retiens|souviens-toi|rappelle-toi|mémorise|n['’]oublie\s+pas)\s*(?:,?\s*que\s+|,?\s*qu['’]|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>(?:para|en)\s+este\s+proyecto)[,:]?\s+(?:recuerda|memoriza|ten\s+en\s+cuenta|no\s+olvides)\s*(?:,?\s*que\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>(?:per|in)\s+questo\s+progetto)[,:]?\s+(?:ricorda(?:ti)?|memorizza|tieni\s+a\s+mente|non\s+dimenticare)\s*(?:,?\s*che\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>(?:para\s+este|neste)\s+projeto)[,:]?\s+(?:lembre(?:-se)?(?:\s+de)?|memorize|não\s+(?:se\s+)?esqueça(?:\s+de)?|tenha\s+em\s+mente)\s*(?:,?\s*(?:de\s+)?que\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>для\s+этого\s+проекта|в\s+этом\s+проекте)[,:]?\s+(?:запомни|не\s+забудь|не\s+забывай|имей\s+в\s+виду)\s*(?:,?\s*что\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>для\s+цього\s+про[єе]кту|[ву]\s+цьому\s+про[єе]кті)[,:]?\s+(?:запам['’ʼ]ятай|не\s+забудь|не\s+забувай|май\s+на\s+увазі)\s*(?:,?\s*що\s+|[:,]\s*)(?<f>.+)$"#,
        #"^(?<p>(?:για\s+αυτό|γι['’]\s*αυτό|σε\s+αυτό|σ['’]\s*αυτό)\s+το\s+έργο)[,:]?\s+(?:θυμήσου|να\s+θυμάσαι|μην\s+ξεχάσεις|μην\s+ξεχνάς)\s*(?:,?\s*ότι\s+|,?\s*πως\s+|[:,]\s*)(?<f>.+)$"#,
    ]

    private static let explicitForgetPatterns = compile(explicitForgetSources)
    private static let explicitForgetSources: [String] = [
        // English
        #"^(?:please\s+|you\s+can\s+|now\s+)?forget\s+that\s+(?<f>(?:i|i['’]\p{L}+|my|we|our|he|she|they)\s.+)$"#,
        #"^(?:please\s+)?(?:don['’]?t|do\s+not|stop)\s+remember(?:ing)?\s+(?:that\s+)?(?<f>.+)$"#,
        #"^(?:please\s+)?forget\s+what\s+i\s+(?:said|told\s+you)\s+about\s+(?<f>.+)$"#,
        #"^(?:please\s+)?(?:delete|remove|erase)\s+from\s+(?:your\s+)?memory\s*[:,]?\s*(?:that\s+)?(?<f>.+)$"#,
        #"^(?:please\s+)?(?:delete|remove|erase)\s+(?:the|your)\s+memor(?:y|ies)\s+(?:about|of|that)\s+(?<f>.+)$"#,
        #"^(?:please\s+)?(?:delete|remove|erase)\s+(?<f>.+?)\s+from\s+(?:your\s+)?memory$"#,
        // German
        #"^(?:bitte\s+)?vergiss\s*(?:bitte\s*)?(?:wieder\s*)?,?\s*dass\s+(?<f>.+)$"#,
        #"^(?:bitte\s+)?merk(?:e)?\s+dir\s+(?:bitte\s+)?(?:das\s+)?nicht\s+(?:mehr|länger)\s*,?\s*dass\s+(?<f>.+)$"#,
        #"^(?:bitte\s+)?vergiss\s*(?:bitte\s*)?(?:wieder\s*)?,?\s*was\s+ich\s+(?:dir\s+)?(?:über|zu|von)\s+(?<f>.+?)\s+(?:gesagt|erzählt|geschrieben)\s+habe$"#,
        #"^(?:bitte\s+)?(?:lösche?|entferne?|streiche?)\s+(?:bitte\s+)?aus\s+(?:deinem|dem)\s+(?:gedächtnis|speicher)\s*[,:]?\s*(?:dass\s+)?(?<f>.+)$"#,
        #"^(?:bitte\s+)?(?:lösche?|entferne?|streiche?)\s+(?:bitte\s+)?(?<f>.+?)\s+aus\s+(?:deinem|dem)\s+(?:gedächtnis|speicher)$"#,
        // French, Spanish, Italian, Portuguese
        #"^(?:s['’]il\s+te\s+pla[iî]t,?\s+)?oublie\s+(?:que\s+|qu['’])(?<f>.+)$"#,
        #"^(?:por\s+favor,?\s+)?olvida\s+que\s+(?<f>.+)$"#,
        #"^(?:per\s+favore,?\s+)?dimentica\s+che\s+(?<f>.+)$"#,
        #"^(?:por\s+favor,?\s+)?esque[çc]a\s+que\s+(?<f>.+)$"#,
        // Russian, Ukrainian, Greek
        #"^(?:пожалуйста,?\s+)?забудь,?\s+что\s+(?<f>.+)$"#,
        #"^(?:будь\s+ласка,?\s+)?забудь,?\s+що\s+(?<f>.+)$"#,
        #"^(?:σε\s+παρακαλώ,?\s+)?ξέχνα\s+(?:ότι|πως)\s+(?<f>.+)$"#,
        // Japanese, Korean, Chinese
        #"^(?<f>.+?)(?:という)?ことを?忘れて(?:ください|ね|くれ)?$"#,
        #"^(?<f>.+?)(?:(?:이)?라는|다는)\s*(?:걸|것을|거)\s*잊어\s*(?:줘|주세요|버려)?$"#,
        #"^(?:请|請)?(?:忘记|忘記|忘掉|不要再记住|不要再記住|别再记住|別再記住|唔好再記住)[:：,，]?\s*(?<f>我.+)$"#,
    ]

    private static let looseForgetPatterns = compile(looseForgetSources)
    private static let looseForgetSources: [String] = [
        #"^(?:please\s+)?forget\s+(?:about\s+)?(?<f>.+)$"#,
        #"^(?:bitte\s+)?vergiss\s+(?!nicht\b)(?:bitte\s+)?(?:wieder\s+)?(?:das\s+mit\s+)?(?<f>.+)$"#,
        #"^oublie\s+(?<f>.+)$"#,
        #"^olv[ií]da(?:te\s+de)?\s+(?<f>.+)$"#,
        #"^dimentica(?:ti\s+di)?\s+(?<f>.+)$"#,
        #"^esque[çc]a\s+(?<f>.+)$"#,
        #"^забудь\s+(?:про\s+|об?\s+)?(?<f>.+)$"#,
        #"^ξέχνα\s+(?<f>.+)$"#,
        #"^(?<f>.+?)を忘れて(?:ください|ね|くれ)?$"#,
        #"^(?<f>.+?)(?:을|를|은|는)?\s*잊어\s*(?:줘|주세요|버려)?$"#,
        #"^(?:请|請)?(?:忘记|忘記|忘掉)[:：,，]?\s*(?<f>.+)$"#,
    ]

    /// "Forget it": said about the conversation, never about memory.
    /// Normalised (`MemoryText.normalized`).
    private static let forgetIdioms: Set<String> = Set([
        "it", "that", "this", "about it", "about that", "everything", "all that", "what i said", "what i just said",
        "es", "das", "das wieder", "es einfach", "es wieder", "alles", "das alles", "was ich gesagt habe",
        "ça", "ca", "cela", "tout", "ça va", "lo", "eso", "todo", "esto", "questo", "tutto", "isso", "tudo",
        "это", "этом", "этим", "про это", "все", "об этом", "я сказал", "я сказала", "я говорил", "я говорила", "я написал", "я написала",
        "це", "про це", "я сказав", "я сказала", "я казав", "я казала", "το", "αυτό", "τα πάντα", "είπα",
        "それ", "あれ", "これ", "今の", "全部", "그거", "그건", "이거", "됐어", "它", "这个", "這個", "那个", "那個", "吧", "了", "佢",
    ].map(MemoryText.normalized))

    private static let forgetAllPatterns = compile(forgetAllSources)
    private static let forgetAllSources: [String] = [
        #"^(?:please\s+)?(?:forget|delete|erase|clear|wipe)\s+(?:everything|all)(?:\s+(?:that\s+)?you\s+(?:know|remember|have\s+saved))?\s+about\s+me$"#,
        #"^(?:please\s+)?(?:forget|delete|erase|clear|wipe)\s+(?:all\s+(?:of\s+)?)?(?:your|my|the)\s+(?:whole\s+|entire\s+)?memor(?:y|ies)$"#,
        #"^(?:please\s+)?(?:delete|erase|clear|wipe)\s+all\s+(?:saved\s+|stored\s+)?(?:facts|memories)(?:\s+about\s+me)?$"#,
        #"^(?:bitte\s+)?vergiss\s+(?:bitte\s+)?alles\s*,?\s*(?:was\s+du\s+)?über\s+mich(?:\s+wei(?:ß|ss)t)?$"#,
        #"^(?:bitte\s+)?(?:lösche?|leere?)\s+(?:bitte\s+)?(?:dein|das|mein)\s+(?:ganzes\s+|gesamtes\s+|komplettes\s+)?gedächtnis$"#,
        #"^(?:bitte\s+)?lösche?\s+(?:bitte\s+)?alle\s+(?:erinnerungen|gespeicherten\s+fakten|fakten)(?:\s+über\s+mich)?$"#,
        #"^oublie\s+tout\s+(?:ce\s+que\s+tu\s+sais\s+)?(?:sur\s+moi|à\s+mon\s+sujet)$"#, #"^efface\s+(?:toute\s+)?(?:ta|la)\s+mémoire$"#,
        #"^olvida\s+todo\s+(?:lo\s+que\s+sabes\s+)?sobre\s+mí$"#, #"^borra\s+(?:toda\s+)?(?:tu|la)\s+memoria$"#,
        #"^dimentica\s+tutto\s+(?:quello\s+che\s+sai\s+)?su\s+di\s+me$"#, #"^cancella\s+(?:tutta\s+)?la\s+(?:tua\s+)?memoria$"#,
        #"^esque[çc]a\s+tudo\s+(?:o\s+que\s+(?:você\s+)?sabe\s+)?sobre\s+mim$"#, #"^apague\s+(?:toda\s+)?(?:a\s+)?(?:sua\s+)?memória$"#,
        #"^забудь\s+вс[её]\s*,?\s*(?:что\s+(?:ты\s+)?знаешь\s+)?обо?\s+мне$"#, #"^(?:очисти|сотри|удали)\s+(?:всю\s+)?(?:свою\s+)?память$"#,
        #"^забудь\s+все\s*,?\s*(?:що\s+(?:ти\s+)?знаєш\s+)?про\s+мене$"#, #"^(?:очисти|зітри|видали)\s+(?:всю\s+)?(?:свою\s+)?пам['’ʼ]ять$"#,
        #"^ξέχνα\s+τα\s+πάντα\s+για\s+(?:ε)?μένα$"#, #"^(?:σβήσε|διάγραψε)\s+(?:όλη\s+)?τη\s+μνήμη(?:\s+σου)?$"#,
        #"^(?:私について(?:の)?)?(?:すべて|全部|全て)を?忘れて(?:ください)?$"#, #"^(?:メモリ|記憶)を(?:すべて|全部)?(?:消して|消去して|削除して|クリアして)(?:ください)?$"#,
        #"^(?:나|저)에\s*대한\s*(?:모든\s*것|전부|다)(?:을|를)?\s*잊어\s*(?:줘|주세요)?$"#, #"^(?:메모리|기억)(?:을|를)?\s*(?:전부\s*|모두\s*)?(?:지워|삭제해|비워)\s*(?:줘|주세요)?$"#,
        #"^(?:请|請)?(?:忘记|忘記|忘掉)(?:关于|關於)我的(?:一切|所有(?:事情|事|内容|內容|資料)?)$"#, #"^(?:请|請)?(?:清空|清除|删除|刪除)(?:你的|所有)?(?:记忆|記憶)$"#,
    ]

    private static let listPatterns = compile(listSources)
    private static let listSources: [String] = [
        // English
        #"^(?:so\s+|and\s+|ok(?:ay)?,?\s+)?what\s+(?:do|did)\s+you\s+(?:remember|know|have\s+saved|have\s+stored)\s+about\s+me(?:\s+so\s+far)?$"#,
        #"^what(?:['’]s|\s+is)\s+(?:saved\s+|stored\s+)?in\s+(?:your|my|the)\s+memory$"#,
        #"^what\s+do\s+you\s+have\s+in\s+(?:your\s+)?memory(?:\s+about\s+me)?$"#,
        #"^(?:please\s+)?(?:show|list|tell)\s+(?:me\s+)?(?:all\s+)?(?:your|my|the)\s+(?:saved\s+)?memor(?:y|ies)$"#,
        #"^(?:please\s+)?(?:show|list|tell)\s+me\s+(?:everything|what)\s+you\s+(?:remember|know)\s+about\s+me$"#,
        #"^what\s+have\s+you\s+(?:remembered|saved|stored|memori[sz]ed)(?:\s+about\s+me)?$"#,
        #"^what\s+did\s+i\s+(?:ask|tell)\s+you\s+to\s+remember$"#,
        // German
        #"^(?:und\s+|also\s+)?was\s+wei(?:ß|ss)t\s+du\s+(?:alles\s+|bisher\s+|schon\s+)?über\s+mich$"#,
        #"^was\s+hast\s+du\s+dir\s+(?:alles\s+|bisher\s+)?(?:über\s+mich\s+|von\s+mir\s+)?gemerkt$"#,
        #"^woran\s+erinnerst\s+du\s+dich(?:\s+(?:über\s+mich|von\s+mir|bei\s+mir))?$"#,
        #"^was\s+(?:steht|ist)\s+(?:alles\s+)?in\s+deinem\s+gedächtnis$"#,
        #"^(?:bitte\s+)?zeig(?:e)?\s+(?:mir\s+)?(?:bitte\s+)?(?:(?:dein|mein|das)\s+gedächtnis|(?:deine|meine|die|alle)\s+erinnerungen)$"#,
        #"^was\s+hast\s+du\s+(?:alles\s+|bisher\s+)?(?:über\s+mich\s+)?gespeichert$"#,
        #"^was\s+merkst\s+du\s+dir\s+über\s+mich$"#,
        #"^welche\s+(?:fakten|erinnerungen|infos|informationen)\s+hast\s+du\s+(?:über\s+mich\s+)?(?:gespeichert|gemerkt)$"#,
        // French
        #"^que\s+(?:sais|retiens)-tu\s+(?:sur|de)\s+moi$"#,
        #"^qu['’]est-ce\s+que\s+tu\s+(?:sais|retiens|as\s+retenu)\s+(?:sur|de)\s+moi$"#,
        #"^de\s+quoi\s+te\s+souviens-tu(?:\s+(?:sur\s+moi|à\s+mon\s+sujet))?$"#,
        #"^montre(?:-moi)?\s+(?:ta|ma|la)\s+mémoire$"#, #"^qu['’]as-tu\s+(?:retenu|mémorisé)(?:\s+sur\s+moi)?$"#,
        // Spanish
        #"^¿?qué\s+(?:sabes|recuerdas)\s+(?:de|sobre)\s+mí$"#, #"^¿?qué\s+tienes\s+(?:guardado\s+)?en\s+(?:tu\s+|la\s+)?memoria$"#,
        #"^muéstrame\s+(?:tu|mi|la)\s+memoria$"#, #"^¿?qué\s+has\s+(?:guardado|memorizado)(?:\s+sobre\s+mí)?$"#,
        // Italian
        #"^(?:che\s+)?cosa\s+(?:sai|ricordi)\s+(?:di|su\s+di)\s+me$"#, #"^(?:che\s+)?cosa\s+hai\s+(?:in\s+memoria|memorizzato|salvato)(?:\s+su\s+di\s+me)?$"#,
        #"^mostrami\s+la\s+(?:tua\s+)?memoria$"#,
        // Portuguese
        #"^o\s+que\s+(?:você\s+|voce\s+)?(?:sabe|lembra)\s+(?:sobre|de)\s+mim$"#, #"^o\s+que\s+(?:você\s+|voce\s+)?(?:tem|guardou)\s+(?:na|em)\s+(?:sua\s+)?memória$"#,
        #"^mostre\s+(?:a\s+)?(?:sua\s+|minha\s+)?memória$"#, #"^do\s+que\s+(?:você\s+)?se\s+lembra\s+sobre\s+mim$"#,
        // Russian
        #"^что\s+ты\s+(?:знаешь|помнишь)\s+(?:обо|о|про)\s+мн[ея]$"#, #"^что\s+(?:у\s+тебя\s+)?(?:сохранено\s+)?в\s+(?:твоей\s+)?памяти$"#,
        #"^покажи\s+(?:свою\s+|мою\s+)?память$"#, #"^что\s+ты\s+(?:запомнил|запомнила|сохранил|сохранила)(?:\s+обо\s+мне)?$"#,
        // Ukrainian
        #"^що\s+ти\s+(?:знаєш|пам['’ʼ]ятаєш)\s+про\s+мене$"#, #"^що\s+(?:в\s+тебе\s+)?(?:збережено\s+)?(?:в|у)\s+(?:твоїй\s+)?пам['’ʼ]яті$"#,
        #"^покажи\s+(?:свою\s+|мою\s+)?пам['’ʼ]ять$"#, #"^що\s+ти\s+(?:запам['’ʼ]ятав|запам['’ʼ]ятала|зберіг|зберегла)(?:\s+про\s+мене)?$"#,
        // Greek
        #"^τι\s+(?:ξέρεις|θυμάσαι)\s+για\s+(?:ε)?μένα$"#, #"^τι\s+(?:έχεις|υπάρχει)\s+στη\s+μνήμη(?:\s+σου)?$"#,
        #"^δείξε(?:\s+μου)?\s+τη\s+μνήμη(?:\s+σου)?$"#, #"^τι\s+έχεις\s+(?:αποθηκεύσει|κρατήσει)\s+για\s+(?:ε)?μένα$"#,
        // Japanese
        #"^(?:私|僕|わたし|ぼく)(?:について|のこと(?:を|で)?)(?:何を)?(?:覚えて(?:い)?ますか|覚えて(?:い)?る|知って(?:い)?ますか|知って(?:い)?る)$"#,
        #"^(?:私について)?何を覚えて(?:い)?(?:ますか|る|るの)$"#,
        #"^(?:メモリ|記憶)(?:を|の内容を)(?:見せて|表示して|教えて)(?:ください)?$"#, #"^(?:メモリ|記憶)に何が(?:あります|保存されています)か$"#,
        // Korean
        #"^(?:나|저)에\s*대해\s*(?:뭘|무엇을|뭐)\s*(?:기억|알고)\s*(?:하고\s*있어|해|있어|하고\s*있나요|있나요|하나요|하니)$"#,
        #"^(?:메모리|기억)(?:을|를)?\s*보여\s*(?:줘|주세요)$"#, #"^(?:메모리|기억)에\s*(?:뭐가|무엇이)\s*(?:있어|있나요|저장되어\s*있어|저장되어\s*있나요)$"#,
        // Chinese
        #"^你(?:还|還)?(?:记得|記得|知道)(?:关于|關於)?我(?:的)?(?:什么|什麼|哪些事|些什么|些什麼|啲咩|乜嘢)$"#,
        #"^你(?:对|對)我(?:有什么|有什麼)?(?:了解|知道|记得|記得)(?:些)?(?:什么|什麼|多少)?$"#,
        #"^(?:请|請)?(?:显示|顯示|查看|睇下|给我看|給我看|让我看|讓我看|列出)(?:你的|我的)?(?:记忆|記憶)$"#, #"^(?:你的)?(?:记忆|記憶)(?:里|裡|入面)有(?:什么|什麼|咩)$"#,
        #"^你記得我啲咩$"#,
    ]

    // MARK: - Suggestions

    /// A fact the app offers to remember.
    struct Suggestion: Equatable, Sendable, Identifiable {
        /// What would be saved: the user's own clause.
        let text: String
        let category: MemoryFact.Category
        /// The single thing it is about (`MemoryRules.Match.slotKey`), when
        /// saving it would replace an earlier fact.
        let slotKey: String?

        var id: String { text }
    }

    /// At most this many from one message: a message is not an interview.
    static let maxSuggestions = 3

    /// What in `message` is worth offering to remember. Empty for most
    /// messages.
    ///
    /// - Parameter known: facts already saved; what says the same again is
    ///   not offered.
    static func suggestions(in message: String, known: [String] = []) -> [Suggestion] {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        // A long message or one of many lines is something pasted (a mail,
        // a document, a chat log), and "I" in it is whoever wrote that.
        guard !text.isEmpty, text.count <= 600 else { return [] }
        guard text.split(whereSeparator: \.isNewline).filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count <= 6 else { return [] }
        guard command(in: text) == nil else { return [] }
        let folded = MemoryText.fold(text)
        guard !matches(folded, frameMarkers) else { return [] }

        let knownKeys = Set(known.map(MemoryText.normalized))
        var seen = Set<String>()
        var result: [Suggestion] = []
        for sentence in sentences(of: withoutQuotedMaterial(text)) {
            let asked = isQuestion(sentence)
            let parts = clauses(of: sentence)
            for (position, clause) in parts.enumerated() {
                // "I live in Lindau, can you recommend a restaurant?" ends
                // in a question mark and still states something: the part
                // before the request. "I live in Lindau?" states nothing.
                if asked, !clause.wasCut, position == parts.count - 1 { continue }
                let candidate = tidyClause(clause.text)
                guard isFactSized(candidate), !speakerLabel(candidate) else { continue }
                guard let match = MemoryRules.match(candidate, includingThirdPerson: false) else { continue }
                let foldedClause = MemoryText.fold(candidate)
                guard !matches(foldedClause, hypotheticalMarkers), !matches(foldedClause, passingMarkers) else { continue }
                // "Ich heiße nicht ...": a denial fills no slot.
                if match.slotKey != nil, matches(foldedClause, negationMarkers) { continue }
                guard sensitiveCategory(of: candidate) == nil else { continue }
                let key = MemoryText.normalized(candidate)
                guard !knownKeys.contains(key), seen.insert(key).inserted else { continue }
                result.append(Suggestion(text: candidate, category: match.category, slotKey: match.slotKey))
                if result.count == maxSuggestions { return result }
            }
        }
        return result
    }

    private static func matches(_ folded: String, _ patterns: [NSRegularExpression]) -> Bool {
        let range = NSRange(folded.startIndex..., in: folded)
        return patterns.contains { $0.firstMatch(in: folded, range: range) != nil }
    }

    /// Long enough to say something, short enough to be one statement.
    private static func isFactSized(_ text: String) -> Bool {
        let hasCJK = text.unicodeScalars.contains { $0.value >= 0x2E80 }
        return text.count >= (hasCJK ? 3 : 5) && text.count <= 160
    }

    /// "Sherlock: I live in Baker Street": a line of dialogue.
    private static func speakerLabel(_ clause: String) -> Bool {
        clause.range(of: #"^[\p{L}][\p{L} .'-]{0,24}:\s"#, options: .regularExpression) != nil
    }

    /// The message without what the user is showing rather than saying:
    /// code blocks, quoted lines, text in quotation marks, the "[File.pdf]"
    /// the app puts in front of a question about a document.
    static func withoutQuotedMaterial(_ text: String) -> String {
        var result = text
        let patterns = [
            #"```[\s\S]*?(?:```|$)"#, #"`[^`\n]*`"#, #"(?m)^\s*>.*$"#, #"^\s*\[[^\]\n]{1,80}\]\s*"#,
            #""[^"\n]*""#, #"“[^”\n]*”"#, #"„[^“”\n]*[“”]"#, #"«[^»\n]*»"#, #"‹[^›\n]*›"#, #"「[^」\n]*」"#, #"『[^』\n]*』"#,
            #"(?<![\p{L}\p{N}])‘[^’\n]*’"#, #"(?<![\p{L}\p{N}])'[^'\n]*'(?![\p{L}])"#,
        ]
        for pattern in patterns {
            result = result.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return result
    }

    /// Sentences, each still with its closing mark. A full stop after a
    /// digit is a date ("am 3. Mai"), not an end.
    static func sentences(of text: String) -> [String] {
        let marked = text
            .replacingOccurrences(of: #"(?<=[.!?;;])(?<!\d\.)\s+"#, with: "\u{1F}", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=[。！？])"#, with: "\u{1F}", options: .regularExpression)
            .replacingOccurrences(of: #"\n+"#, with: "\u{1F}", options: .regularExpression)
        return marked.split(separator: "\u{1F}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func isQuestion(_ sentence: String) -> Bool {
        let trimmed = sentence.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("?") || trimmed.hasSuffix("？") || trimmed.hasPrefix("¿") { return true }
        // Greek asks with a semicolon.
        if trimmed.hasSuffix(";") || trimmed.hasSuffix(";") {
            return trimmed.unicodeScalars.contains { (0x0370...0x03FF).contains($0.value) }
        }
        return trimmed.range(of: #"(?:ですか|ますか|でしょうか|かな|吗|嗎|呢|么|麼|咩|습니까|나요|까요|을까|ㄹ까)[。.]?$"#, options: .regularExpression) != nil
    }

    /// The statements in a sentence: split where a new one about the
    /// speaker begins ("Ich heiße Jonas und ich wohne in Lindau"), and cut
    /// where the sentence turns to the request ("..., can you suggest ...").
    ///
    /// `wasCut` says that a request was cut off the clause.
    static func clauses(of sentence: String) -> [(text: String, wasCut: Bool)] {
        var sentence = sentence
        // "Ich bin 34, arbeite als Pfleger und wohne in Lindau": three
        // statements with one "ich". Each gets its own, so that each is a
        // fact of its own and a later "Ich wohne in Bregenz" replaces the
        // home town and not the age and the job with it.
        if sentence.range(of: #"^\W*(?:\p{L}+[,!]?\s+){0,2}ich\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            sentence = sentence.replacingOccurrences(of: elidedGerman, with: "\u{1F}ich ", options: [.regularExpression, .caseInsensitive])
        } else if sentence.range(of: #"^\W*(?:\p{L}+[,!]?\s+){0,2}i(?:\b|['’])"#, options: [.regularExpression, .caseInsensitive]) != nil {
            sentence = sentence.replacingOccurrences(of: elidedEnglish, with: "\u{1F}I ", options: [.regularExpression, .caseInsensitive])
        }
        let marked = sentence
            .replacingOccurrences(of: clauseBreak, with: "\u{1F}", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"[，,、]\s*(?=我|私|僕|저는|나는|제\s|내\s)"#, with: "\u{1F}", options: .regularExpression)
        return marked.split(separator: "\u{1F}").map { part in
            let whole = String(part)
            let cut = whole.replacingOccurrences(of: clauseTail, with: "", options: [.regularExpression, .caseInsensitive])
            return (cut, cut.count < whole.count)
        }
    }

    /// A comma or "und" in front of a verb in the first person whose "ich"
    /// was said once at the start of the sentence, and the same for English.
    private static let elidedGerman = #"(?:\s*,\s*(?:und\s+)?|\s+und\s+)(?=(?:arbeite|wohne|lebe|hei(?:ß|ss)e|bin|habe|komme|stamme|mag|liebe|spreche|studiere|esse|trinke)\b)"#
    private static let elidedEnglish = #"(?:\s*,\s*(?:and\s+)?|\s+and\s+)(?=(?:work|live|have|come|love|prefer|speak|study|eat|hate)\b)"#

    /// A comma, a semicolon or "and" in front of a word that starts a
    /// statement about the speaker.
    private static let clauseBreak = #"(?:\s*[,;]\s*(?:(?:and|und|et|y|e|и|і|й|та|και)\s+)?|\s+(?:and|und|et|y|e|и|і|й|та|και)\s+)(?=(?:i|ich|my|mein|meine|je|mon|ma|mes|yo|mi|mis|me|io|eu|meu|minha|я|меня|мне|мене|мені|у\s+меня|у\s+мене|мо[йяёюеє]|мій|είμαι|μένω|δουλεύω|με\s+λένε|vivo|trabajo|soy|tengo|abito|lavoro|sono|ho|moro|trabalho|sou|tenho)\b|i['’]|j['’])"#

    /// From where a sentence stops being about the speaker.
    private static let clauseTail = #"(?:,?\s+(?:so|because|but|which\s+is\s+why|deshalb|darum|daher|weil|aber|denn)\s+.*|,?\s+(?:and|und)\s+(?:can|could|would|what|how|do|please|need|want|kannst|könntest|was|wie|brauche|suche|möchte|will|hätte)\b.*|[,:]\s*(?:can|could|would|will|what|which|where|how|please|do\s+you|is\s+there|kannst|könntest|kennst|was|welche[rsnm]?|wo|wie|bitte|gibt\s+es|hast\s+du)\b.*)$"#

    /// A clause as it would be saved: no greeting in front, no closing
    /// mark, first letter capital.
    private static func tidyClause(_ clause: String) -> String {
        var text = MemoryText.oneLine(clause)
        text = text.replacingOccurrences(of: clauseLead, with: "", options: [.regularExpression, .caseInsensitive])
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " .!,;:。！，、…"))
        guard let first = text.first else { return "" }
        return first.uppercased() + text.dropFirst()
    }

    private static let clauseLead = #"^(?:(?:hi|hello|hey|hallo|hej|servus|moin|salut|bonjour|hola|ciao|ol[aá]|привет|привіт|γεια|übrigens|uebrigens|btw|by\s+the\s+way|fyi|also|and|und|so|well|ok(?:ay)?|ps|p\.s\.|zur\s+info|oh|ach|au\s+fait|por\s+cierto|a\s+proposito|aliás|кстати|до\s+речі)[,:!.]?\s+)+"#

    /// Patterns for folded text. The pattern is folded the same way, which
    /// also lowers its escapes: write them lower case (`\b`, `\w`, `\s`)
    /// and never `\S`, `\W`, `\B` or `\D` in these tables.
    private static func folded(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: MemoryText.fold($0)) }
    }

    /// Anywhere in the message, these make all of it something other than
    /// the user talking about themselves: a text to work on, a story, a
    /// game of pretend, a thought experiment. Matched on folded text.
    private static let frameMarkers = folded([
        // A text to translate, correct, rewrite or continue.
        #"\b(?:translate|translation|proofread|rewrite|rephrase|paraphrase|summari[sz]e|correct\s+(?:this|the|my)|how\s+do\s+(?:you|i)\s+say|what\s+does\s+.+\s+mean)\b"#,
        #"\b(?:übersetz\w*|korrigier\w*|formulier\w*|umschreib\w*|fass\w*\s+.*zusammen|zusammenfass\w*|wie\s+sagt\s+man|was\s+(?:heißt|bedeutet))\b"#,
        #"\b(?:tradui\w*|corrige\w*|reformule\w*|résume\w*|traduc\w*|traduz\w*|tradurre|traduci\w*|correggi\w*|riassum\w*|resum\w*)\b"#,
        #"(?:перевед\w*|переклад\w*|исправ\w*|виправ\w*|перефразир\w*|μετάφρασ\w*|διόρθωσ\w*|翻訳|訳して|添削|번역|翻译|翻譯|改写|改寫|润色|潤飾|校对|校對)"#,
        #"\b(?:write|draft|compose)\s+(?:me\s+)?(?:a|an|the|some)\b"#, #"\b(?:schreib\w*|verfass\w*|entwirf)\s+(?:mir\s+)?(?:eine?n?|den|die|das)\b"#,
        #"\b(?:subject|betreff|from|von|to|an)\s*:\s"#, #"\b(?:dear\s+\p{Lu}?\w+|sehr\s+geehrte\w*|liebe[rs]?\s+(?:herr|frau)|kind\s+regards|best\s+regards|mit\s+freundlichen\s+grüßen|viele\s+grüße)\b"#,
        // A story, a character, a game of pretend.
        #"\b(?:story|stories|novel|fiction|fictional|fanfic\w*|character|protagonist|narrator|screenplay|script|poem|lyrics|dialogue|role[\s-]?play\w*|pretend\w*|act\s+as|play\s+the\s+role|you\s+are\s+now|in\s+the\s+(?:book|film|movie|game|series|show))\b"#,
        #"\b(?:geschichte|roman|romanfigur|fiktiv\w*|erfunden\w*|figur|charakter|protagonist\w*|erzähler\w*|drehbuch|gedicht|songtext|dialog|rollenspiel\w*|tu\s+so|spiel\w*\s+die\s+rolle|du\s+bist\s+jetzt|im\s+(?:buch|film|spiel)|in\s+der\s+serie)\b"#,
        #"\b(?:histoire|personnage|jeu\s+de\s+rôle|fais\s+semblant|historia|personaje|juego\s+de\s+rol|finge|storia|personaggio|gioco\s+di\s+ruolo|fingi|história|personagem|finja)\b"#,
        #"(?:рассказ|персонаж|ролев\w*|притворись|оповідання|рольов\w*|вдавай|ιστορία|χαρακτήρας|παιχνίδι\s+ρόλων|物語|小説|キャラクター|ロールプレイ|なりきって|のふりをして|이야기|소설|캐릭터|역할극|인 척|故事|小说|小說|角色|扮演|假装|假裝)"#,
        // A thought experiment.
        #"\b(?:imagine|suppose|supposing|let['’]?s\s+say|let['’]?s\s+assume|assume\s+(?:that|i)|what\s+if|hypothetical\w*|for\s+example|for\s+instance|e\.g\.)\b"#,
        #"\b(?:angenommen|stell\s+dir\s+vor|stellen\s+wir\s+uns\s+vor|nehmen\s+wir\s+an|sagen\s+wir|was\s+wäre|hypothetisch\w*|zum\s+beispiel|beispielsweise|z\.\s?b\.)\b"#,
        #"\b(?:imaginons|supposons|admettons|par\s+exemple|supongamos|imagina|por\s+ejemplo|immagina|supponiamo|per\s+esempio|suponha|imagine\s+que|por\s+exemplo)\b"#,
        #"(?:представь|допустим|предположим|например|уяви|припустимо|наприклад|φαντάσου|ας\s+πούμε|για\s+παράδειγμα|もし|仮に|例えば|たとえば|만약|가정|예를\s*들어|如果|假如|假设|假設|比如|例如)"#,
    ])

    /// In a clause: said as a wish or a condition, not as a fact.
    private static let hypotheticalMarkers = folded([
        #"\b(?:if|would|wish|were\s+to|as\s+if|as\s+though|might|maybe|perhaps|used\s+to|going\s+to|want\s+to|plan\s+to|planning\s+to|thinking\s+(?:of|about))\b"#,
        #"\b(?:wenn|falls|wäre|würde|hätte|könnte|wünschte|als\s+ob|vielleicht|eventuell|früher|überlege|plane|habe\s+vor)\b"#,
        #"\b(?:si\s+j|si\s+je|j['’]aimerais|je\s+voudrais|serais|aurais|peut-être|si\s+yo|sería|tendría|quisiera|me\s+gustaría|quizás?|tal\s+vez)\b"#,
        #"\b(?:se\s+io|sarei|avrei|vorrei|mi\s+piacerebbe|forse|se\s+eu|seria|teria|queria|gostaria|talvez)\b"#,
        #"(?:\bесли\b|\bбы\b|хотел[а]?\s+бы|может\s+быть|\bякщо\b|\bякби\b|\bби\b|можливо|\bαν\b|θα\s+ήθελα|θα\s+ήμουν|ίσως|だったら|なら|かもしれ|たい(?:です)?$|다면|고\s*싶|일지도|要是|也许|也許|或许|或許|說不定|可能|想要?去)"#,
    ])

    /// In a clause: true today, not worth keeping ("I work from home
    /// today", "I prefer the second option").
    private static let passingMarkers = folded([
        #"\b(?:today|tonight|tomorrow|yesterday|right\s+now|at\s+the\s+moment|this\s+(?:morning|afternoon|evening|week|weekend|month)|next\s+(?:week|month)|last\s+(?:night|week))\b"#,
        #"\b(?:heute|morgen|gestern|gerade|im\s+moment|momentan|diese\s+woche|dieses\s+wochenende|diesen\s+monat|nächste\s+woche|letzte\s+woche|heute\s+abend)\b"#,
        #"\b(?:aujourd['’]hui|demain|ce\s+soir|cette\s+semaine|hoy|mañana|esta\s+noche|esta\s+semana|oggi|domani|stasera|questa\s+settimana|hoje|amanhã|esta\s+noite)\b"#,
        #"(?:сегодня|завтра|вчера|сейчас|на\s+этой\s+неделе|сьогодні|вчора|зараз|цього\s+тижня|σήμερα|αύριο|χθες|今日|明日|昨日|今週|오늘|내일|어제|지금|이번\s*주|今天|明天|昨天|聽日|琴日|这周|這週|這周|本周|本週|这个星期|這個星期|這個禮拜|這禮拜|呢個星期)"#,
        #"\b(?:first|second|third|last|former|latter|other)\s+(?:one|option|version|answer|idea|suggestion|variant)\b|\boption\s+[a-d1-9]\b"#,
        #"\b(?:erste|zweite|dritte|letzte|andere)[nrs]?\s+(?:option|variante|version|antwort|idee|vorschlag)\b|\bvariante\s+[a-d1-9]\b"#,
    ])

    private static let negationMarkers = folded([
        #"\b(?:not|never|no\s+longer|nicht|nie|niemals|kein\w*|ne\s+\w+\s+pas|n['’]\w+\s+pas|jamais|no|nunca|ya\s+no|non|não|не|ніколи|никогда|δεν|ποτέ)\b|n['’]t\b"#,
        #"(?:ではない|じゃない|ません|ない(?:です)?$|아니|않|不是|不在|不叫|没有|沒有|唔係|唔喺)"#,
    ])

    // MARK: - What is not stored unasked

    enum Sensitive: String, Sendable, CaseIterable {
        case health, religion, politics, sexuality, finances
    }

    /// The kind of sensitive information `text` touches, or nil.
    ///
    /// Used to keep such statements out of the suggestions; an explicit
    /// "remember that ..." still saves them, because then the user asked.
    /// Errs towards finding too much: a suggestion not made costs the user
    /// one typed sentence, a health condition offered for storage costs
    /// trust. Allergies and diets are not on the list on purpose: they are
    /// what an assistant is most often told so that it can take them into
    /// account.
    static func sensitiveCategory(of text: String) -> Sensitive? {
        let folded = MemoryText.fold(text)
        let words = folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        for category in Sensitive.allCases {
            guard let table = sensitiveTable[category] else { continue }
            if words.contains(where: { word in table.words.contains(word) || table.prefixes.contains { word.hasPrefix($0) } }) {
                return category
            }
            if table.phrases.contains(where: { folded.contains($0) }) { return category }
        }
        if folded.range(of: attractionPattern, options: .regularExpression) != nil { return .sexuality }
        if folded.range(of: #"[€$£¥₽₴₩]\s?\d|\d\s?(?:€|eur\b|euro|usd\b|dollar|chf\b|franken|pfund|rubel|руб|грн|円|元|원)"#, options: .regularExpression) != nil {
            return .finances
        }
        return nil
    }

    /// "I prefer men": no word of it is on a list. Folded.
    private static let attractionPattern = #"\b(?:prefer|like|love|into|attracted\s+to|date|dating|stehe\s+auf|mag|liebe|bevorzuge)\s+(?:men|women|guys|girls|boys|manner|frauen|jungs|madchen)\b"#

    private struct SensitiveWords: Sendable {
        /// Whole words.
        let words: Set<String>
        /// Starts of words ("diabet" for diabetes, Diabetiker, diabético).
        let prefixes: [String]
        /// Anywhere in the text: phrases, and words of languages written
        /// without spaces.
        let phrases: [String]

        init(words: String, prefixes: String, phrases: [String]) {
            self.words = Set(words.split(separator: " ").map { MemoryText.fold(String($0)) })
            self.prefixes = prefixes.split(separator: " ").map { MemoryText.fold(String($0)) }
            self.phrases = phrases.map(MemoryText.fold)
        }
    }

    private static let sensitiveTable: [Sensitive: SensitiveWords] = [
        .health: SensitiveWords(
            words: "hiv aids adhs adhd ptsd ptbs ms krank sick ill krebs cancer tumor tumour stroke rak рак sida vih enceinte incinta grávida έγκυος enfermo enferma",
            prefixes: """
                diabet depress antidepress krebskr tumor autis epilep schwanger pregnan therap medikament medication \
                tablette bipolar schizo angstst anxiety panik panic burnout sucht süchtig addict alkoholiker alcoholic \
                erkrank krankheit illness disease diagnos behinder disab migrän migrain insulin chemo psych demenz \
                dement herzinf schlaganf sclerosis sklerose arthrit rheuma asthma operation surgery operier unfruchtbar \
                infertil fehlgeburt miscarr abtreib abortion suizid suicid selbstmord essstör anorex bulim übergewicht \
                obes blutdruck hypertens cholesterin maladie malade médicament handicap dépress enfermedad \
                medicamento discapacidad embaraz malattia malat farmac disabil doença doente remédio deficiên \
                болезн болен больн болею лекарств инвалид беремен депресс диабет опухол хвороб хвор ліки інвалід \
                вагітн депрес діабет пухлин ασθένεια άρρωστ φάρμακ αναπηρ κατάθλιψ διαβήτ καρκίν
                """,
            phrases: ["mental health", "blood pressure", "heart attack", "in treatment", "in behandlung", "im krankenhaus",
                      "in hospital", "in the hospital", "糖尿病", "うつ", "鬱", "がん", "癌", "妊娠", "病気", "治療", "障害", "診断",
                      "당뇨", "우울", "임신", "질병", "치료", "장애", "진단", "抑郁", "抑鬱", "憂鬱", "怀孕", "懷孕", "疾病", "生病", "治疗", "治療",
                      "残疾", "殘疾", "身心障礙", "诊断", "診斷", "服药", "服藥", "吃藥", "有病"]),
        .religion: SensitiveWords(
            words: """
                christ christen christin christlich christianity christentum jew jews jude juden jüdin jüdisch jewish \
                god gott allah bibel bible koran quran church kirche moschee mosque kosher koscher halal ramadan pray \
                bete beten gläubig sikh imam priest priester pfarrer rabbi dieu église iglesia dios chiesa \
                dio igreja deus бог церковь церква θεός εκκλησία
                """,
            prefixes: """
                relig muslim moslem islam kathol cathol protestant evangel orthodox hindu buddh atheis agnost synagog \
                konfession musulm chréti cristian católic ortodox мусульм христиан православ католи иуде буддис \
                атеис религи релігі християн χριστιαν μουσουλμ ορθόδοξ θρησκ
                """,
            phrases: ["a christian", "is christian", "am christian", "bin christ", "ist christ", "キリスト教", "イスラム", "仏教", "宗教", "無神論", "기독교", "이슬람", "불교", "종교", "교회", "基督", "伊斯兰", "伊斯蘭",
                      "穆斯林", "佛教", "天主教", "回教", "道教", "宗教", "信仰", "教堂", "教會", "教会"]),
        .politics: SensitiveWords(
            words: """
                cdu csu spd afd fdp vote voted voting wähle gewählt wahlen election elections democrat democrats \
                republican republicans tory tories labour gewerkschaft brexit party
                """,
            prefixes: """
                polit partei parteimit vote voting conservat konservativ liberal sozialis socialis kommunis communis nationalis \
                faschis fascis anarchis left-wing right-wing linksextrem rechtsextrem populis syndicat sindicat \
                политик партия партии партію политич політи выбор вибор голосу πολιτικ κόμμα εκλογ ψηφίζ
                """,
            phrases: ["left wing", "right wing", "trade union", "political party", "政治", "選挙", "政党", "投票", "정치", "선거", "정당",
                      "투표", "选举", "選舉", "政党", "政黨", "党员", "黨員", "黨籍"]),
        .sexuality: SensitiveWords(
            words: "gay schwul lesbe lesbisch lesbian trans queer sex lgbt lgbtq lgbtqia nonbinary outing гей лесбиянка γκέι",
            prefixes: """
                homosex heterosex bisex asex pansex transgender transsex sexual sexuell sexuel nicht-binär non-binary \
                intersex гомосекс бисекс трансгенд сексуал ομοφυλόφιλ σεξουαλ
                """,
            phrases: ["coming out", "same-sex", "same sex", "ゲイ", "レズ", "同性愛", "バイセクシ", "トランスジェンダー", "性的",
                      "게이", "레즈", "동성애", "양성애", "트랜스젠더", "同性恋", "同性戀", "双性恋", "雙性戀", "跨性别", "跨性別", "性取向", "性傾向", "出櫃"]),
        .finances: SensitiveWords(
            words: """
                salary gehalt lohn wage wages income einkommen debt debts schulden loan loans kredit darlehen iban \
                mortgage hypothek broke pleite bankrupt insolvent vermögen savings ersparnisse erspartes \
                salaire dette dettes salario sueldo deuda deudas stipendio debito debiti salário dívida dívidas \
                зарплата зарплату долг долги кредит іпотека борг борги μισθός χρέος χρέη
                """,
            prefixes: "verdien earn kontostand insolven bankrott hypothe gehalts invest aktien зарабатыва заробля",
            phrases: ["bank account", "net worth", "credit card", "kreditkarte", "bankkonto", "auf dem konto", "per month", "im monat",
                      "a year", "im jahr", "給料", "年収", "借金", "ローン", "貯金", "월급", "연봉", "빚", "대출", "저축", "工资", "工資",
                      "薪水", "收入", "欠债", "欠債", "负债", "負債", "贷款", "貸款", "房貸", "存款", "月薪", "年薪", "人工"]),
    ]

    // MARK: - The model's list

    /// Reads the model's answer to `PromptTemplate.memoryReview` into
    /// candidate facts. Tolerant: bullets, numbers, bold, a JSON list, an
    /// introduction line, "NONE", a reasoning block in front.
    ///
    /// - Parameters:
    ///   - known: facts already saved, which are not offered again.
    ///   - limit: at most this many; a model that lists twenty things has
    ///     stopped choosing.
    static func candidates(fromModelAnswer answer: String, known: [String] = [], limit: Int = 6) -> [Suggestion] {
        var text = answer
        if let close = text.range(of: "</think>", options: .backwards) { text = String(text[close.upperBound...]) }
        text = text.replacingOccurrences(of: #"```\w*"#, with: "", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        var lines: [String]
        if text.hasPrefix("["), let data = text.data(using: .utf8), let list = try? JSONDecoder().decode([String].self, from: data) {
            lines = list
        } else {
            // "1. ... 2. ..." on one line is a list too.
            lines = text
                .replacingOccurrences(of: #"\s+(?=\d{1,2}[.)]\s+\p{L})"#, with: "\n", options: .regularExpression)
                .split(whereSeparator: \.isNewline).map(String.init)
        }

        let knownKeys = Set(known.map(MemoryText.normalized))
        var seen = Set<String>()
        var result: [Suggestion] = []
        for raw in lines {
            var line = raw.trimmingCharacters(in: .whitespaces)
            line = line.replacingOccurrences(of: #"^(?:[-*•·‣▪◦]+|\d{1,2}[.)]|\[[ xX]?\])\s*"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"\*\*|__|`"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^(?:fact|fakt|memory|note|merke|notiz)\s*\d*\s*[:：]\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”„«»「」『』*_"))
            guard !line.isEmpty, !line.hasSuffix(":"), !line.hasSuffix("："), !isQuestion(line) else { continue }
            let key = MemoryText.normalized(line)
            guard !nothingWords.contains(key) else { continue }
            let hasCJK = line.unicodeScalars.contains { $0.value >= 0x2E80 }
            guard line.count >= (hasCJK ? 3 : 6), line.count <= 200 else { continue }
            guard line.range(of: metaLine, options: [.regularExpression, .caseInsensitive]) == nil else { continue }
            guard sensitiveCategory(of: line) == nil else { continue }
            guard !knownKeys.contains(key), seen.insert(key).inserted else { continue }
            let fact = MemoryStore.cleaned(line)
            let match = MemoryRules.match(fact)
            result.append(Suggestion(text: fact, category: match?.category ?? .other, slotKey: match?.slotKey))
            if result.count == limit { break }
        }
        return result
    }

    /// How a model says there is nothing. Normalised.
    private static let nothingWords: Set<String> = Set([
        "none", "nothing", "n/a", "no facts", "no new facts", "nothing to remember", "keine", "nichts", "keine fakten",
        "nichts zu merken", "aucun", "rien", "ninguno", "nada", "nessuno", "niente", "nenhum", "ничего", "нет", "нічого",
        "немає", "τίποτα", "κανένα", "なし", "ありません", "特になし", "없음", "없습니다", "无", "無", "没有", "沒有",
    ].map(MemoryText.normalized))

    /// A line about the list rather than of it.
    private static let metaLine = #"^(?:here\s+(?:are|is)|sure\b|okay\b|certainly|of\s+course|the\s+following|these\s+are|based\s+on|i\s+(?:found|would|suggest|think|can)|hier\s+(?:sind|ist)|gerne\b|klar\b|natürlich\b|folgende|basierend|ich\s+(?:würde|schlage|habe|kann))"#
}
