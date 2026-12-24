//
//  PlacesPhrases.swift
//  AIGoodbye
//
//  The sentences `Places` writes, and the questions and claims it
//  recognizes, in every app language.
//
//  French, Italian, Portuguese and Greek put an article before most
//  country names ("la France", "la Germania", "a Alemanha", "η Γερμανία"),
//  which the app cannot know for every place, so in those languages the
//  answer is a short label ("Majorque : Europe (Espagne).") instead of a
//  sentence with a wrong article.
//

import Foundation

nonisolated extension Places {

    struct Phrases: Sendable {
        /// In the order of `Area`: the 7 continents, then "America" and
        /// "Australia" as words.
        let names: [String]
        /// After "в" in Russian and Ukrainian; empty elsewhere.
        let locatives: [String]
        let and: String
        /// "{place} {verb} in {where}{country}."
        let statement: String
        /// "{place} {verb} in {where}, not in {wrong}."
        let correction: String
        /// The note after a wrong sentence: "{place} {verb} in {where}."
        let mark: String
        let singular: String
        let plural: String
        /// " ({name})"
        let countryNote: String
        let stop: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            Places.phrases[language] ?? Places.phrases[.english]!
        }

        func name(_ area: Area, locative: Bool) -> String {
            let forms = locative && !locatives.isEmpty ? locatives : names
            return forms[area.rawValue]
        }

        func list(_ areas: [Area], locative: Bool) -> String {
            areas.map { name($0, locative: locative) }.joined(separator: and)
        }

        func fill(_ template: String, place: Name, areas: [Area], wrong: Area? = nil, country: String? = nil) -> String {
            Places.finished(fillRaw(template, place: place, areas: areas, wrong: wrong, country: country))
        }

        /// `fill` without the capital at the start, for after "Ja, ": "Ja,
        /// die Schweiz liegt in Europa."
        func fillRaw(_ template: String, place: Name, areas: [Area], wrong: Area? = nil, country: String? = nil) -> String {
            template
                .replacingOccurrences(of: "{place}", with: place.text)
                .replacingOccurrences(of: "{verb}", with: place.plural ? plural : singular)
                .replacingOccurrences(of: "{where}", with: list(areas, locative: true))
                .replacingOccurrences(of: "{wrong}", with: wrong.map { name($0, locative: true) } ?? "")
                .replacingOccurrences(of: "{country}",
                                      with: country.map { countryNote.replacingOccurrences(of: "{name}", with: $0) } ?? "")
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            names: ["Europe", "Asia", "Africa", "North America", "South America", "Oceania", "Antarctica", "America", "Australia"],
            locatives: [], and: " and ",
            statement: "{place} {verb} in {where}{country}.",
            correction: "{place} {verb} in {where}, not in {wrong}.",
            mark: "{place} {verb} in {where}.",
            singular: "is", plural: "are", countryNote: " ({name})", stop: "."),
        .german: Phrases(
            names: ["Europa", "Asien", "Afrika", "Nordamerika", "Südamerika", "Ozeanien", "Antarktika", "Amerika", "Australien"],
            locatives: [], and: " und ",
            statement: "{place} {verb} in {where}{country}.",
            correction: "{place} {verb} in {where}, nicht in {wrong}.",
            mark: "{place} {verb} in {where}.",
            singular: "liegt", plural: "liegen", countryNote: " ({name})", stop: "."),
        .spanish: Phrases(
            names: ["Europa", "Asia", "África", "América del Norte", "América del Sur", "Oceanía", "Antártida", "América", "Australia"],
            locatives: [], and: " y ",
            statement: "{place} {verb} en {where}{country}.",
            correction: "{place} {verb} en {where}, no en {wrong}.",
            mark: "{place} {verb} en {where}.",
            singular: "está", plural: "están", countryNote: " ({name})", stop: "."),
        .russian: Phrases(
            names: ["Европа", "Азия", "Африка", "Северная Америка", "Южная Америка", "Океания", "Антарктида", "Америка", "Австралия"],
            locatives: ["Европе", "Азии", "Африке", "Северной Америке", "Южной Америке", "Океании", "Антарктиде", "Америке", "Австралии"],
            and: " и ",
            statement: "{place} {verb} в {where}{country}.",
            correction: "{place} {verb} в {where}, а не в {wrong}.",
            mark: "{place} {verb} в {where}.",
            singular: "находится", plural: "находятся", countryNote: " ({name})", stop: "."),
        .ukrainian: Phrases(
            names: ["Європа", "Азія", "Африка", "Північна Америка", "Південна Америка", "Океанія", "Антарктида", "Америка", "Австралія"],
            locatives: ["Європі", "Азії", "Африці", "Північній Америці", "Південній Америці", "Океанії", "Антарктиді", "Америці", "Австралії"],
            and: " та ",
            statement: "{place} {verb} в {where}{country}.",
            correction: "{place} {verb} в {where}, а не в {wrong}.",
            mark: "{place} {verb} в {where}.",
            singular: "знаходиться", plural: "знаходяться", countryNote: " ({name})", stop: "."),
        .french: Phrases(
            names: ["Europe", "Asie", "Afrique", "Amérique du Nord", "Amérique du Sud", "Océanie", "Antarctique", "Amérique", "Australie"],
            locatives: [], and: " et ",
            statement: "{place} : {where}{country}.",
            correction: "{place} : {where}, pas {wrong}.",
            mark: "{place} : {where}.",
            singular: "", plural: "", countryNote: " ({name})", stop: "."),
        .italian: Phrases(
            names: ["Europa", "Asia", "Africa", "America del Nord", "America del Sud", "Oceania", "Antartide", "America", "Australia"],
            locatives: [], and: " e ",
            statement: "{place}: {where}{country}.",
            correction: "{place}: {where}, non {wrong}.",
            mark: "{place}: {where}.",
            singular: "", plural: "", countryNote: " ({name})", stop: "."),
        .portuguese: Phrases(
            names: ["Europa", "Ásia", "África", "América do Norte", "América do Sul", "Oceania", "Antártida", "América", "Austrália"],
            locatives: [], and: " e ",
            statement: "{place}: {where}{country}.",
            correction: "{place}: {where}, não {wrong}.",
            mark: "{place}: {where}.",
            singular: "", plural: "", countryNote: " ({name})", stop: "."),
        .greek: Phrases(
            names: ["Ευρώπη", "Ασία", "Αφρική", "Βόρεια Αμερική", "Νότια Αμερική", "Ωκεανία", "Ανταρκτική", "Αμερική", "Αυστραλία"],
            locatives: [], and: " και ",
            statement: "{place}: {where}{country}.",
            correction: "{place}: {where}, όχι {wrong}.",
            mark: "{place}: {where}.",
            singular: "", plural: "", countryNote: " ({name})", stop: "."),
        .japanese: Phrases(
            names: ["ヨーロッパ", "アジア", "アフリカ", "北アメリカ", "南アメリカ", "オセアニア", "南極大陸", "アメリカ大陸", "オーストラリア"],
            locatives: [], and: "と",
            statement: "{place}は{where}{country}にあります。",
            correction: "{place}は{wrong}ではなく、{where}にあります。",
            mark: "{place}は{where}にあります。",
            singular: "", plural: "", countryNote: "（{name}）", stop: "。"),
        // {은는}, {이가} and {과와} take the form the word before them needs.
        .korean: Phrases(
            names: ["유럽", "아시아", "아프리카", "북아메리카", "남아메리카", "오세아니아", "남극", "아메리카", "오스트레일리아"],
            locatives: [], and: "{과와} ",
            statement: "{place}{은는} {where}{country}에 있습니다.",
            correction: "{place}{은는} {wrong}{이가} 아니라 {where}에 있습니다.",
            mark: "{place}{은는} {where}에 있습니다.",
            singular: "", plural: "", countryNote: "({name})", stop: "."),
        .mandarin: Phrases(
            names: ["欧洲", "亚洲", "非洲", "北美洲", "南美洲", "大洋洲", "南极洲", "美洲", "澳大利亚"],
            locatives: [], and: "和",
            statement: "{place}位于{where}{country}。",
            correction: "{place}位于{where}，而不是{wrong}。",
            mark: "{place}位于{where}。",
            singular: "", plural: "", countryNote: "（{name}）", stop: "。"),
        .traditionalChinese: Phrases(
            names: ["歐洲", "亞洲", "非洲", "北美洲", "南美洲", "大洋洲", "南極洲", "美洲", "澳洲"],
            locatives: [], and: "和",
            statement: "{place}位於{where}{country}。",
            correction: "{place}位於{where}，而不是{wrong}。",
            mark: "{place}位於{where}。",
            singular: "", plural: "", countryNote: "（{name}）", stop: "。"),
        .cantonese: Phrases(
            names: ["歐洲", "亞洲", "非洲", "北美洲", "南美洲", "大洋洲", "南極洲", "美洲", "澳洲"],
            locatives: [], and: "同",
            statement: "{place}喺{where}{country}。",
            correction: "{place}喺{where}，唔係{wrong}。",
            mark: "{place}喺{where}。",
            singular: "", plural: "", countryNote: "（{name}）", stop: "。"),
    ]

    // MARK: - What the app recognizes

    /// Regular expressions on text as `Places.fold` writes it: lower case,
    /// and Latin and Greek letters without accents ("gehört" is "gehort",
    /// "βρίσκεται" is "βρισκεται"). PLACE and CONT stand for the place and
    /// the continent a claim names.
    enum Patterns {

        /// "Auf welchem Kontinent liegt", "What continent is", "どの大陸".
        static let continentQuestion = any([
            #"\b(?:auf|in) welchem (?:kontinent|erdteil)(?: (?:liegt|liegen|befindet sich|befinden sich|ist|sind))?\b"#,
            #"\b(?:welcher|welchem|zu welchem) (?:kontinent|erdteil)(?: (?:ist|sind|gehort|gehoren|liegt|liegen|zahlt))?\b"#,
            #"\b(?:liegt|liegen|ist|sind|gehort|gehoren|befindet sich|befinden sich) (?:auf|in|zu) welchem (?:kontinent|erdteil)\b"#,
            #"\b(?:on|in) (?:what|which) continent(?: (?:is|are|does|do))?\b"#,
            #"\b(?:what|which) continent(?: (?:is|are|does|do))?\b"#,
            #"\bwhat(?: is|'s) the continent of\b"#,
            #"\b(?:sur|dans|en|a) quel continent(?: (?:se trouve|se trouvent|se situe|se situent|est|sont))?\b"#,
            #"\bquel(?: est le)? continent(?: (?:de|du|des))?\b"#,
            #"\b(?:en|a|de) (?:que|cual) continente(?: (?:esta|estan|se encuentra|se encuentran|queda|quedan|se ubica|se situa|pertenece|pertenecen|es|son))?\b"#,
            #"\b(?:que|cual es el) continente(?: (?:es|son|de))?\b"#,
            #"\b(?:in|su|a|di) (?:quale|che) continente(?: (?:si trova|si trovano|e|sono|sta|appartiene|appartengono))?\b"#,
            #"\b(?:quale|che) continente(?: e)?\b"#,
            #"\b(?:em|a|de|no) (?:que|qual) continente(?: (?:fica|ficam|esta|estao|se encontra|se encontram|se localiza|pertence|pertencem|e))?\b"#,
            #"\b(?:qual e o|que|qual) continente(?: (?:da|do|de|das|dos))?\b"#,
            #"на каком (?:континенте|материке)(?: (?:находится|находятся|расположен[аоы]?|лежит|лежат))?"#,
            #"(?:к какому|какому) (?:континенту|материку)(?: (?:относится|относятся|принадлежит|принадлежат))?"#,
            #"в какой части света(?: (?:находится|находятся|расположен[аоы]?))?"#,
            #"какой (?:континент|материк)"#,
            #"на якому (?:континенті|материку)(?: (?:знаходиться|знаходяться|розташован[аоеі]?|розташовані|лежить|лежать))?"#,
            #"(?:до якого|якому) (?:континенту|материка)(?: (?:належить|належать|відноситься|відносяться))?"#,
            #"(?:в|у) якій частині світу(?: (?:знаходиться|знаходяться))?"#,
            #"який (?:континент|материк)"#,
            #"(?:σε|στην) ποια ηπειρο(?: (?:βρισκεται|βρισκονται|ειναι|ανηκει|ανηκουν))?"#,
            #"ποια(?:σ)? ηπειρο(?:σ|υ)?(?: (?:ειναι|ανηκει))?"#,
            #"(?:どの|何|なに|どこの)大陸(?:に(?:ある|あります|位置|属|含まれ)\p{Hiragana}*)?"#,
            #"(?:어느|어떤|무슨) ?대륙(?:에)?(?: ?(?:있|위치|속)\p{Hangul}*)?"#,
            #"(?:位于|位於|在|属于|屬於|係喺|系喺|喺)?(?:哪个|哪個|哪一个|哪一個|哪一|什么|什麼|边个|邊個|边|邊|哪)(?:大洲|洲|大陆|大陸)"#,
        ])

        /// "In welchem Land liegt", "In which country is", "どの国".
        static let countryQuestion = any([
            #"\bin welchem land(?: (?:liegt|liegen|befindet sich|befinden sich|ist|sind))?\b"#,
            #"\bzu welchem land(?: (?:gehort|gehoren))?\b"#,
            #"\b(?:liegt|liegen|ist|sind|gehort|gehoren) (?:in|zu) welchem land\b"#,
            #"\b(?:in|of) (?:what|which) country(?: (?:is|are|does|do))?\b"#,
            #"\b(?:what|which) country(?: (?:is|are|does|do))?\b"#,
            #"\b(?:dans|en|a|de) quel pays(?: (?:se trouve|se trouvent|se situe|est|sont|appartient))?\b"#,
            #"\b(?:en|a|de) (?:que|cual) pais(?: (?:esta|estan|se encuentra|queda|pertenece|es))?\b"#,
            #"\b(?:in|a|di) (?:quale|che) (?:paese|nazione|stato)(?: (?:si trova|si trovano|e|appartiene))?\b"#,
            #"\b(?:em|a|de) (?:que|qual) pais(?: (?:fica|ficam|esta|estao|se encontra|pertence|e))?\b"#,
            #"в какой стране(?: (?:находится|находятся|расположен[аоы]?))?"#,
            #"(?:к какой|какой) стране (?:относится|принадлежит)"#,
            #"(?:в|у) якій країні(?: (?:знаходиться|знаходяться|розташован[аоеі]?|розташовані))?"#,
            #"σε ποια χωρα(?: (?:βρισκεται|βρισκονται|ειναι|ανηκει))?"#,
            #"(?:どの|何|なに|どこの)国(?:に(?:ある|あります|位置|属)\p{Hiragana}*)?"#,
            #"(?:어느|어떤|무슨) ?나라(?:에)?(?: ?(?:있|위치|속)\p{Hangul}*)?"#,
            #"(?:位于|位於|在|属于|屬於|喺)?(?:哪个|哪個|哪一个|哪一個|哪一|什么|什麼|边个|邊個|边|邊|哪)(?:国家|國家|国|國)"#,
        ])

        /// "Antworte nur mit dem Kontinent", "just the continent", "一言で".
        static let onlyContinent = any([
            #"\bnur (?:mit )?(?:dem |den |einem |der )?(?:kontinent|erdteil|kontinentnamen|namen des kontinents)\b"#,
            #"\b(?:only|just)(?: (?:with|give|say|name|answer|reply|respond|the|me))* (?:continent|continent name|name of the continent)\b"#,
            #"\b(?:answer|reply|respond)(?: only| just)? with(?: only| just)?(?: the)? continent\b"#,
            #"\b(?:seulement|uniquement|juste)(?: (?:par|avec|le|nom du))* continent\b"#,
            #"\b(?:solo|solamente|unicamente|soltanto)(?: (?:con|el|il|nombre del|nome del))* continente\b"#,
            #"\b(?:apenas|somente|so)(?: (?:com|o|nome do))* continente\b"#,
            #"только (?:континент|материк|название (?:континента|материка))"#,
            #"(?:лише|тільки) (?:континент|материк|назву (?:континенту|материка))"#,
            #"μονο (?:την |με την |το ονομα τησ )?ηπειρο"#,
            #"大陸(?:名)?(?:だけ|のみ)"#,
            #"대륙(?: ?이름)?만"#,
            #"只(?:要|需|用|回答|答|说|說|写|寫|讲|講|给出|給出|告訴我)?(?:大洲|洲名|大陆|大陸|洲)"#,
            #"\b(?:in |mit )?(?:einem|1) wort\b|\b(?:in )?(?:one|a single) word\b|\ben un (?:seul )?mot\b|\ben una (?:sola )?palabra\b|\bin una (?:sola )?parola\b|\b(?:em|numa|com uma) (?:so )?palavra\b|одним словом|με μια λεξη|一言で|一語で|한 단어로|一个词|一個詞|一个字|一個字"#,
        ])

        /// "Nur das Land", "just the country".
        static let onlyCountry = any([
            #"\bnur (?:mit )?(?:dem |den |das )?(?:land|landernamen|namen des landes)\b"#,
            #"\b(?:only|just)(?: (?:with|give|say|name|the|me))* (?:country|country name|name of the country)\b"#,
            #"\b(?:seulement|uniquement|juste)(?: (?:par|avec|le|nom du))* pays\b"#,
            #"\b(?:solo|solamente|unicamente|soltanto)(?: (?:con|el|il|nombre del|nome del))* (?:pais|paese|stato)\b"#,
            #"\b(?:apenas|somente|so)(?: (?:com|o|nome do))* pais\b"#,
            #"только (?:страну|название страны)"#,
            #"(?:лише|тільки) (?:країну|назву країни)"#,
            #"μονο (?:τη |με τη )?χωρα"#,
            #"国(?:名)?(?:だけ|のみ)"#,
            #"(?:나라|국가)(?: ?이름)?만"#,
            #"只(?:要|需|用|回答|答|说|說|写|寫|讲|講|給出|告訴我)?(?:国家|國家|国名|國名)"#,
        ])

        /// Words around the question and in a short instruction after it
        /// ("Antworte nur mit dem Kontinent."), in words written with spaces.
        static let fillerWords = "^(?:" + """
            die|der|das|den|dem|des|denn|eigentlich|genau|bitte|danke|insel|stadt|land|staat|region|liegt|liegen|\
            befindet|befinden|sich|ist|sind|gehort|gehoren|zahlt|zahlen|zu|zum|in|im|auf|mal|nochmal|ungefahr|\
            geografisch|geographisch|also|antworte|antwort|antworten|gib|nenne|nenn|sag|sage|schreib|\
            schreibe|mir|nur|kurz|knapp|einfach|und|hallo|hi|hey|frage|eine|einer|ein|du|weisst|weißt|wissen|\
            kannst|sagen|know|sais|sabes|sai|знаешь|знаєш|\
            the|a|an|is|are|on|of|located|situated|found|part|belong|belongs|to|does|do|lie|lies|island|city|\
            country|state|exactly|actually|again|please|geographically|thanks|thank|you|answer|reply|respond|give|\
            tell|name|say|write|me|just|only|briefly|short|hello|question|\
            le|la|les|l|se|trouve|trouvent|situe|situee|situes|situees|situent|est|sont|ile|ville|pays|de|d|du|\
            t|il|elle|ils|elles|donc|exactement|appartient|appartiennent|en|sur|dans|au|merci|svp|stp|s|vous|plait|\
            te|qu|ce|que|c|reponds|repondez|reponse|donne|dis|ecris|moi|seulement|uniquement|juste|par|\
            bonjour|salut|el|los|las|esta|estan|encuentra|encuentran|ubica|ubican|situa|situan|ubicado|ubicada|\
            situado|situada|queda|quedan|es|son|isla|ciudad|pais|del|exactamente|pertenece|pertenecen|al|por|favor|\
            gracias|responde|contesta|dime|da|solo|solamente|unicamente|hola|lo|i|gli|si|trova|trovano|e|sta|\
            stanno|isola|citta|paese|di|della|dello|esattamente|appartiene|appartengono|alla|per|grazie|situato|\
            situata|rispondi|dimmi|dai|soltanto|ciao|o|os|as|fica|ficam|estao|encontram|localiza|localizado|\
            localizada|sao|ilha|cidade|da|do|em|exatamente|pertence|pertencem|ao|obrigado|obrigada|responda|diga|\
            apenas|somente|so|ola|oi|\
            находится|находятся|расположен|расположена|расположено|расположены|лежит|лежат|остров|город|страна|\
            это|же|именно|пожалуйста|спасибо|относится|относятся|к|принадлежит|принадлежат|в|на|а|и|ответь|\
            ответьте|напиши|назови|скажи|только|коротко|кратко|привет|знаходиться|знаходяться|розташований|\
            розташована|розташоване|розташовані|лежить|лежать|острів|місто|країна|це|ж|саме|будь|ласка|дякую|\
            належить|належать|до|у|відповідай|відповідь|назви|лише|тільки|привіт|\
            η|ο|το|οι|τα|βρισκεται|βρισκονται|ειναι|ανηκει|ανηκουν|νησι|πολη|χωρα|ακριβωσ|παρακαλω|ευχαριστω|σε|\
            στην|στη|στο|στον|απαντησε|απαντηστε|πεσ|γραψε|μονο|συντομα|γεια|\
            은|는|이|가|섬|도시|나라|에|있나요|있습니까|있어요|있니|있지|있을까요|있어|위치해|위치하나요|위치합니까|\
            위치해요|속하나요|속합니까|속해요|있나|입니까|인가요|정확히|알려줘|알려주세요|요|대답해|대답해줘|\
            대답해주세요|만|로|으로|안녕하세요
            """ + ")$"

        /// The same for Chinese and Japanese, written without spaces.
        static let fillerRun = "^(?:" + """
            は|が|って|の|一体|いったい|ですか|か|でしょうか|島|にあります|にある|ある|あります|に|位置して|います|\
            いますか|している|属して|する|含まれ|ます|です|だ|ね|よ|かな|教えて|ください|下さい|を|とは|都市|国|\
            答えて|回答して|だけ|で|こんにちは|\
            位于|位於|在|属于|屬於|是|吗|嗎|呢|呀|啊|喺|係|系|岛|島|城市|国家|國家|的|请问|請問|请|請|告诉我|\
            告訴我|一个|一個|上|里|裡|内|內|回答|答|说|說|写|寫|讲|講|一下|你好|您好|只
            """ + ")+$"

        /// A claim that a place is on a continent, as the sentence's whole
        /// content: "Mallorca liegt im Südamerika", "Kontinent: Südamerika
        /// (Mallorca)", "マヨルカ島は南アメリカにあります". A place and a
        /// continent in one sentence for any other reason ("Sushi aus Japan
        /// ist in Europa beliebt") is not one.
        static let claim = any([
            // German
            #"^(?:(?:die|der|das) )?(?:(?:insel|stadt|hauptstadt|metropole|inselgruppe|region|land) )?PLACE (?:liegt|liegen|befindet sich|befinden sich|ist|sind|gehort|gehoren|zahlt|zahlen)(?: (?:geografisch|geographisch|eigentlich|also|tatsachlich|auch|ebenfalls|ganz|vollstandig|komplett|naturlich|bekanntlich|namlich|ubrigens))? (?:in|im|auf|zu|zum)(?: dem)?(?: (?:kontinent|erdteil))? CONT$"#,
            #"^(?:(?:die|der|das) )?PLACE (?:ist|sind) (?:ein|eine|einer|einem)(?: [\p{L}-]+)? [\p{L}-]*(?:insel|inseln|inselgruppe|stadt|land|staat|region|metropole) (?:in|im|auf) CONT$"#,
            #"^(?:(?:die|der|das) )?PLACE (?:ist|sind|gehort|gehoren) (?:ein )?teil (?:von|des kontinents) CONT$"#,
            #"^(?:in|im|auf) CONT (?:liegt|liegen|befindet sich|befinden sich) (?:(?:die|der|das) )?PLACE$"#,
            // English
            #"^(?:the )?(?:(?:island|city|town|country|state|region) of )?PLACE (?:is|are|lies|lie|sits|sit)(?: (?:geographically|actually|entirely|also|therefore|technically|physically|still|located|situated|found|wholly))? (?:in|on|within)(?: the)?(?: continent of)? CONT$"#,
            #"^(?:the )?PLACE (?:belongs|belong) to(?: the continent of)? CONT$"#,
            #"^(?:the )?PLACE (?:is|are) (?:a )?part of(?: the continent of)? CONT$"#,
            #"^(?:the )?PLACE (?:is|are) (?:a|an)(?: [\p{L}-]+){0,2} (?:island|islands|city|town|capital|country|nation|state|region|archipelago|metropolis|port) (?:in|on|of) CONT$"#,
            #"^(?:the )?PLACE(?:'s|')? continent is CONT$"#,
            // French
            #"^(?:(?:la|le|les) |l')?PLACE (?:est|sont|se trouve|se trouvent|se situe|se situent)(?: (?:geographiquement|en fait|aussi|egalement|bien|entierement|situee?s?|localisee?s?))? (?:en|sur|dans) (?:le continent |l'|la |le )?CONT$"#,
            #"^(?:(?:la|le|les) |l')?PLACE (?:fait|font) partie (?:de l'|de la |du |de |des )CONT$"#,
            #"^(?:(?:la|le|les) |l')?PLACE (?:appartient|appartiennent) (?:a l'|a la |au |a )CONT$"#,
            #"^(?:(?:la|le|les) |l')?PLACE (?:est|sont) (?:une?|la|le|l')(?: ?[\p{L}-]+){0,2} (?:ile|iles|ville|capitale|pays|etat|region|archipel|metropole|cite)(?: [\p{L}-]+)? (?:en |sur |dans |d'|de l'|du |de )CONT$"#,
            // Spanish
            #"^(?:(?:el|la|los|las) )?PLACE (?:esta|estan|se encuentra|se encuentran|se ubica|se ubican|se situa|se situan|queda|quedan|se localiza|se localizan|se halla|se hallan)(?: (?:geograficamente|en realidad|tambien|completamente|ubicad[oa]s?|situad[oa]s?|localizad[oa]s?))? en(?: el continente(?: de)?| la)? CONT$"#,
            #"^(?:(?:el|la|los|las) )?PLACE (?:pertenece|pertenecen) a(?:l continente(?: de)?)? CONT$"#,
            #"^(?:(?:el|la|los|las) )?PLACE (?:forma|forman|es|son) parte de CONT$"#,
            #"^(?:(?:el|la|los|las) )?PLACE (?:es|son) (?:una?|la|el)(?: [\p{L}-]+){0,2} (?:isla|islas|ciudad|capital|pais|estado|region|archipielago|metropoli|metropolis)(?: [\p{L}-]+)? (?:en|de) CONT$"#,
            // Italian
            #"^(?:(?:il|lo|la|i|gli|le) |l')?PLACE (?:e|sono|si trova|si trovano|si situa|si situano|sta|stanno)(?: (?:geograficamente|in realta|anche|interamente|situat[oaie]|collocat[oaie]))? (?:in |nel |nella |nell'|negli |nei |a )(?:continente )?CONT$"#,
            #"^(?:(?:il|lo|la|i|gli|le) |l')?PLACE (?:fa|fanno) parte (?:dell'|della |del |di )CONT$"#,
            #"^(?:(?:il|lo|la|i|gli|le) |l')?PLACE (?:appartiene|appartengono) (?:all'|alla |al |a )CONT$"#,
            #"^(?:(?:il|lo|la|i|gli|le) |l')?PLACE (?:e|sono) (?:un|una|un')(?: ?[\p{L}-]+){0,2} (?:isola|isole|citta|capitale|paese|stato|regione|arcipelago|metropoli)(?: [\p{L}-]+)? (?:in |nel |nella |nell'|del |della |dell'|di )CONT$"#,
            // Portuguese
            #"^(?:(?:o|a|os|as) )?PLACE (?:fica|ficam|esta|estao|se encontra|se encontram|encontra-se|encontram-se|se localiza|se localizam|localiza-se|localizam-se|se situa|situa-se)(?: (?:geograficamente|na verdade|tambem|localizad[oa]s?|situad[oa]s?))? (?:na|no|em|nas|nos)(?: continente(?: da| do| de)?)? CONT$"#,
            #"^(?:(?:o|a|os|as) )?PLACE (?:faz|fazem) parte (?:da|do|de) CONT$"#,
            #"^(?:(?:o|a|os|as) )?PLACE (?:pertence|pertencem) (?:a|ao) CONT$"#,
            #"^(?:(?:o|a|os|as) )?PLACE (?:e|sao) (?:uma?|a|o)(?: [\p{L}-]+){0,2} (?:ilha|ilhas|cidade|capital|pais|estado|regiao|arquipelago|metropole)(?: [\p{L}-]+)? (?:na|no|em|da|do|de) CONT$"#,
            // Russian
            #"^PLACE (?:находится|находятся|расположен[аоы]?|лежит|лежат)(?: (?:географически|на самом деле|также|тоже|полностью))? (?:в|во|на)(?: (?:континенте|материке))? CONT$"#,
            #"^PLACE (?:относится|относятся) к(?: (?:континенту|материку))? CONT$"#,
            #"^PLACE (?:входит|входят) в(?: состав)? CONT$"#,
            #"^PLACE (?:является|являются) частью CONT$"#,
            #"^PLACE(?: ?[\x{2014}\x{2013}-])? (?:это )?(?:остров|город|страна|столица|государство|регион|архипелаг|мегаполис)(?: [\p{L}-]+)? (?:в|на) CONT$"#,
            // Ukrainian
            #"^PLACE (?:знаходиться|знаходяться|розташован[аоеі]?|розташовані|лежить|лежать)(?: (?:географічно|насправді|також|теж|повністю))? (?:в|у|на)(?: (?:континенті|материку))? CONT$"#,
            #"^PLACE (?:належить|належать) до(?: (?:континенту|материка))? CONT$"#,
            #"^PLACE (?:входить|входять) до(?: складу)? CONT$"#,
            #"^PLACE (?:є )?частиною CONT$"#,
            #"^PLACE(?: ?[\x{2014}\x{2013}-])? (?:це )?(?:острів|місто|країна|столиця|держава|регіон|архіпелаг)(?: [\p{L}-]+)? (?:в|у|на) CONT$"#,
            // Greek
            #"^(?:(?:η|ο|το|οι|τα) )?PLACE (?:βρισκεται|βρισκονται|ανηκει|ανηκουν|ειναι)(?: (?:γεωγραφικα|στην πραγματικοτητα|επισησ))? (?:σε |στην |στη |στο |στον |στισ |στα )(?:ηπειρο )?CONT$"#,
            #"^(?:(?:η|ο|το|οι|τα) )?PLACE ειναι (?:ενα|μια)(?: [\p{L}-]+)? (?:νησι|νησια|πολη|πρωτευουσα|χωρα|κρατοσ|περιοχη|αρχιπελαγοσ)(?: [\p{L}-]+)? (?:στην |στη |στο |στον |τησ |του )CONT$"#,
            // Japanese
            #"^PLACE(?:は|が|って)、?(?:地理的に(?:は)?|実は|実際には)?CONT(?:大陸)?(?:に(?:あります|ある|位置しています|位置する|位置します|位置している|属しています|属する|属します|属している|含まれます|含まれる)|の(?:国|島|都市|一部)(?:です|である|だ)?|です|である|だ)(?:よ|ね)?$"#,
            // Korean
            #"^PLACE(?:은|는|이|가)? ?(?:지리적으로 )?CONT(?: ?대륙)?(?:에 ?(?:있습니다|있어요|있다|있음|위치합니다|위치해 있습니다|위치해 있다|위치한다|위치해요|위치하고 있습니다|속합니다|속해 있습니다|속한다|속해요)|의 (?:섬|도시|나라|국가|일부)(?:입니다|이다|이에요|예요)?|입니다|이다)$"#,
            // Chinese
            #"^PLACE(?:岛|島)?(?:位于|位於|在|属于|屬於|处于|處於|地处|地處|坐落于|坐落於|坐落在|喺|係喺|系喺|是)(?:在)?CONT(?:大陆|大陸)?(?:的(?:一个|一個|一部分|一部份)?(?:岛屿|島嶼|岛|島|城市|国家|國家|地区|地區|部分|部份)?|上|内|內|地区|地區)?$"#,
            // Labels, as in a summary: "Kontinent: Südamerika (Mallorca)".
            #"^(?:kontinent|erdteil|continent|continente|континент|материк|ηπειροσ|大陸|대륙|大洲|所在大洲|所属大洲|所屬大洲|所在洲)(?: (?:von|of|de|du|des|di|del|da|do|для))? ?(?:PLACE)? ?[:：] ?CONT(?: ?[(（]PLACE[)）])?$"#,
            #"^PLACE ?[:：] ?CONT$"#,
            #"^PLACE ?[(（]CONT[)）]$"#,
            #"^PLACE (?:[\x{2013}\x{2014}-]|->|\x{2192}) CONT$"#,
        ])
        .replacingOccurrences(of: "PLACE", with: #"\x{E000}"#)
        .replacingOccurrences(of: "CONT", with: #"\x{E001}"#)

        /// "nicht", "not", "ではなく": a sentence that says where a place is
        /// not is no claim to check.
        static let negation =
            #"(?<!\p{L})(?:nicht|kein|keine|keinem|keinen|keiner|niemals|nie|not|never|isn't|aren't|isnt|arent|ne|pas|non|nao|nem|nunca|jamais|не|ни|нет|ні|ніколи|никогда|δεν|οχι|μην)(?!\p{L})|n't|ない|ません|ではなく|じゃない|아니|않|없|不是|不在|并非|並非|不属于|不屬於|唔係|唔喺|冇"#

        private static func any(_ patterns: [String]) -> String {
            patterns.map { "(?:" + $0 + ")" }.joined(separator: "|")
        }
    }
}
