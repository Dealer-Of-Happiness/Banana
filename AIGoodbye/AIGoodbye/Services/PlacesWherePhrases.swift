//
//  PlacesWherePhrases.swift
//  AIGoodbye
//
//  The sentences `Places` writes for "Wo liegt ...?", "In welchem
//  Bundesland liegt ...?" and "Liegt ... in ...?", and the questions and
//  claims it recognizes, in every app language.
//
//  Russian and Ukrainian put a country or a Land in the locative case after
//  "в" ("в Испании"), which Foundation does not give for countries, so
//  there, as in French, Italian, Portuguese and Greek, these answers are
//  labels: "Мальорка: Испания (Европа)."
//

import Foundation

nonisolated extension Places {

    struct Locating: Sendable {
        enum Style: Sendable {
            /// German, English, Spanish: "liegt in Spanien".
            case preposition
            /// "Majorque : Espagne (Europe)."
            case label
            /// Chinese, Japanese, Korean: the bigger place first, "ドイツのバイエルン州".
            case eastAsian
        }

        let style: Style
        /// Before a place in English and Spanish: "in ", "en ". German has
        /// its own (`locative`).
        let preposition: String
        /// "{place} {verb} {at}."
        let statement: String
        /// Between the bigger and the smaller place in Chinese, Japanese
        /// and Korean.
        let joiner: String
        /// Before the sentence: "Ja, ", "Nein, "; after a question with
        /// "nicht": "Doch, ", "Nein, ". Empty where a yes or no to a
        /// negative question would be unclear (Japanese "いいえ" means yes
        /// to it): the sentence alone answers.
        let yes: String
        let no: String
        let yesToNot: String
        let noToNot: String
        /// "{place} {verb} {at}, nicht {wrong}."
        let correction: String
        /// "{place} ist selbst ein Bundesland ({country})."
        let ownRegion: String
        /// "Das {place}, das ich kenne, liegt {at}.": the town the app knows,
        /// when there may be another of its name.
        let onlyKnown: String
        /// "{name} ist ein Name und kein Ort ..."
        let notAPlace: String

        static func `for`(_ language: AppLanguage) -> Locating {
            Places.locatings[language] ?? Places.locatings[.english]!
        }
    }

    static let locatings: [AppLanguage: Locating] = [
        .german: Locating(
            style: .preposition, preposition: "in ", statement: "{place} {verb} {at}.", joiner: "",
            yes: "Ja, ", no: "Nein, ", yesToNot: "Doch, ", noToNot: "Nein, ",
            correction: "{place} {verb} {at}, nicht {wrong}.",
            ownRegion: "{place} ist selbst ein Bundesland ({country}).",
            onlyKnown: "Das {place}, das ich kenne, liegt {at}.",
            notAPlace: "{name} ist ein Name und kein Ort, den ich kenne. Einen Kontinent oder ein Land kann ich dafür nicht nennen."),
        .english: Locating(
            style: .preposition, preposition: "in ", statement: "{place} {verb} {at}.", joiner: "",
            yes: "Yes, ", no: "No, ", yesToNot: "Yes, ", noToNot: "No, ",
            correction: "{place} {verb} {at}, not {wrong}.",
            ownRegion: "{place} is a state of its own ({country}).",
            onlyKnown: "The {place} I know is {at}.",
            notAPlace: "{name} is a name, not a place I know, so I can't give a continent or country for it."),
        .spanish: Locating(
            style: .preposition, preposition: "en ", statement: "{place} {verb} {at}.", joiner: "",
            yes: "Sí, ", no: "No, ", yesToNot: "Sí, ", noToNot: "No, ",
            correction: "{place} {verb} {at}, no {wrong}.",
            ownRegion: "{place} es un estado federado propio ({country}).",
            onlyKnown: "El {place} que conozco está {at}.",
            notAPlace: "{name} es un nombre, no un lugar que yo conozca, así que no puedo indicar un continente ni un país."),
        .french: Locating(
            style: .label, preposition: "", statement: "{place} : {at}.", joiner: "",
            yes: "Oui, ", no: "Non, ", yesToNot: "Si, ", noToNot: "Non, ",
            correction: "{place} : {at}, pas {wrong}.",
            ownRegion: "{place} : un Land à part entière ({country}).",
            onlyKnown: "{place}, la ville que je connais : {at}.",
            notAPlace: "{name} est un nom, pas un lieu que je connais ; je ne peux donc indiquer ni continent ni pays."),
        .italian: Locating(
            style: .label, preposition: "", statement: "{place}: {at}.", joiner: "",
            yes: "Sì, ", no: "No, ", yesToNot: "Sì, ", noToNot: "No, ",
            correction: "{place}: {at}, non {wrong}.",
            ownRegion: "{place}: un Land a sé ({country}).",
            onlyKnown: "{place}, la città che conosco: {at}.",
            notAPlace: "{name} è un nome, non un luogo che conosco, quindi non posso indicare né un continente né un paese."),
        .portuguese: Locating(
            style: .label, preposition: "", statement: "{place}: {at}.", joiner: "",
            yes: "Sim, ", no: "Não, ", yesToNot: "Sim, ", noToNot: "Não, ",
            correction: "{place}: {at}, não {wrong}.",
            ownRegion: "{place}: um estado federado próprio ({country}).",
            onlyKnown: "{place}, a cidade que conheço: {at}.",
            notAPlace: "{name} é um nome, não um lugar que eu conheça, então não posso indicar um continente nem um país."),
        .russian: Locating(
            style: .label, preposition: "", statement: "{place}: {at}.", joiner: "",
            yes: "Да, ", no: "Нет, ", yesToNot: "", noToNot: "",
            correction: "{place}: {at}, а не {wrong}.",
            ownRegion: "{place}: отдельная федеральная земля ({country}).",
            onlyKnown: "Известный мне город {place}: {at}.",
            notAPlace: "{name}: это имя, а не известное мне место, поэтому континент или страну я назвать не могу."),
        .ukrainian: Locating(
            style: .label, preposition: "", statement: "{place}: {at}.", joiner: "",
            yes: "Так, ", no: "Ні, ", yesToNot: "", noToNot: "",
            correction: "{place}: {at}, а не {wrong}.",
            ownRegion: "{place}: окрема федеральна земля ({country}).",
            onlyKnown: "Відоме мені місто {place}: {at}.",
            notAPlace: "{name}: це імʼя, а не відоме мені місце, тому континент чи країну я назвати не можу."),
        .greek: Locating(
            style: .label, preposition: "", statement: "{place}: {at}.", joiner: "",
            yes: "Ναι, ", no: "Όχι, ", yesToNot: "", noToNot: "",
            correction: "{place}: {at}, όχι {wrong}.",
            ownRegion: "{place}: ομόσπονδο κρατίδιο ({country}).",
            onlyKnown: "Η πόλη {place} που γνωρίζω: {at}.",
            notAPlace: "{name}: είναι όνομα και όχι τόπος που γνωρίζω, οπότε δεν μπορώ να πω ήπειρο ή χώρα."),
        .japanese: Locating(
            style: .eastAsian, preposition: "", statement: "{place}は{at}にあります。", joiner: "の",
            yes: "はい、", no: "いいえ、", yesToNot: "", noToNot: "",
            correction: "{place}は{wrong}ではなく、{at}にあります。",
            ownRegion: "{place}はそれ自体が{country}の州です。",
            onlyKnown: "私が知っている{place}は{at}にあります。",
            notAPlace: "{name}は名前で、私が知っている場所ではありません。そのため、大陸や国は答えられません。"),
        // {은는} and {이가} take the form the word before them needs.
        .korean: Locating(
            style: .eastAsian, preposition: "", statement: "{place}{은는} {at}에 있습니다.", joiner: " ",
            yes: "네, ", no: "아니요, ", yesToNot: "", noToNot: "",
            correction: "{place}{은는} {wrong}{이가} 아니라 {at}에 있습니다.",
            ownRegion: "{place}{은는} 그 자체로 {country}의 주입니다.",
            onlyKnown: "제가 아는 {place}{은는} {at}에 있습니다.",
            notAPlace: "{name}{은는} 이름이며 제가 아는 장소가 아닙니다. 그래서 대륙이나 나라를 알려 드릴 수 없습니다."),
        .mandarin: Locating(
            style: .eastAsian, preposition: "", statement: "{place}位于{at}。", joiner: "",
            yes: "是的，", no: "不，", yesToNot: "", noToNot: "",
            correction: "{place}位于{at}，而不是{wrong}。",
            ownRegion: "{place}本身就是{country}的一个州。",
            onlyKnown: "我所知道的{place}位于{at}。",
            notAPlace: "{name}是一个名字，不是我知道的地方，所以我无法给出它所在的大洲或国家。"),
        .traditionalChinese: Locating(
            style: .eastAsian, preposition: "", statement: "{place}位於{at}。", joiner: "",
            yes: "是的，", no: "不，", yesToNot: "", noToNot: "",
            correction: "{place}位於{at}，而不是{wrong}。",
            ownRegion: "{place}本身就是{country}的一個邦。",
            onlyKnown: "我所知道的{place}位於{at}。",
            notAPlace: "{name}是一個名字，不是我知道的地方，所以我沒辦法說出它在哪一洲或哪個國家。"),
        .cantonese: Locating(
            style: .eastAsian, preposition: "", statement: "{place}喺{at}。", joiner: "",
            yes: "係，", no: "唔係，", yesToNot: "", noToNot: "",
            correction: "{place}喺{at}，唔係{wrong}。",
            ownRegion: "{place}本身就係{country}嘅一個州。",
            onlyKnown: "我知道嘅{place}喺{at}。",
            notAPlace: "{name}係一個名，唔係我識嘅地方，所以我講唔到佢喺邊個洲或者國家。"),
    ]
}

// MARK: - What the app recognizes

/// On text as `Places.fold` writes it, like the patterns in
/// PlacesPhrases.swift. PLACE, LAND and COUNTRY stand for the names in a
/// question or claim.
nonisolated extension Places.Patterns {

    /// "Wo liegt", "Where is", "Où se trouve", "どこ". The rest of the
    /// sentence has to be the place and words like "liegt", "eigentlich".
    static let whereQuestion = anyOf([
        #"\bwo\b"#,
        #"\bwhere(?:'s)?\b"#,
        #"\bou (?:se (?:trouve|trouvent|situe|situent)|est|sont)\b"#,
        #"\b(?:se trouve|se situe|est) ou\b"#,
        #"\b(?:en )?donde\b"#,
        #"\bdove\b|\bdov'e\b"#,
        #"\bonde\b"#,
        #"(?<!\p{L})где(?!\p{L})"#,
        #"(?<!\p{L})де(?!\p{L})"#,
        #"(?<!\p{L})που (?:βρισκεται|βρισκονται|ειναι)(?!\p{L})"#,
        #"どこ(?:に|で)?"#,
        #"어디(?:에|에요|예요|야|인가요|입니까)?"#,
        #"(?:在|位于|位於|喺)?(?:哪里|哪裡|哪儿|哪兒|什么地方|什麼地方|边度|邊度)"#,
    ])

    /// "In welchem Bundesland liegt", "Which state is", "どの州".
    static let regionQuestion = anyOf([
        #"\b(?:in|zu|aus) welche[mns]? (?:bundesland|kanton|freistaat)\b"#,
        #"\bwelche[mns]? (?:bundesland|kanton|freistaat)\b"#,
        #"\b(?:in |of )?(?:what|which) (?:german |austrian )?(?:federal )?(?:state|bundesland)\b"#,
        #"\b(?:dans|en) quel (?:land|etat federe|etat)\b"#,
        #"\b(?:en|a|de) (?:que|cual) (?:estado federado|estado|land)\b"#,
        #"\b(?:in|a|di) (?:quale|che) (?:land|stato federato|regione)\b"#,
        #"\b(?:em|a|de) (?:que|qual) (?:estado|land)\b"#,
        #"в какой (?:федеральной )?земле"#,
        #"(?:в|у) якій (?:федеральній )?землі"#,
        #"σε ποιο (?:ομοσπονδο )?κρατιδιο"#,
        #"(?:どの|何|なに)州"#,
        #"(?:어느|어떤|무슨) ?주(?=에|\s|$|[?？])"#,
        #"(?:位于|位於|在|属于|屬於|喺)?(?:哪个|哪個|哪一个|哪一個|哪一|什么|什麼|边个|邊個|哪)(?:联邦州|聯邦州|州|邦)"#,
    ])

    /// "Nur das Bundesland", "just the state".
    static let onlyRegion = anyOf([
        #"\bnur (?:mit )?(?:dem |das |den )?(?:bundesland|namen des bundeslandes|kanton)\b"#,
        #"\b(?:only|just)(?: (?:with|give|say|name|the|me))* (?:state|state name|name of the state)\b"#,
    ])

    /// "liegt", "lies", "se trouve": verbs for where a place is, not where
    /// a person is ("Wo ist Achim?"). A question with a continent, a
    /// country or a Land asks for a place too.
    static let placeVerb = anyOf([
        #"\b(?:liegt|liegen|befindet|befinden|gehort|gehoren)\b"#,
        #"\b(?:lies|lie|located|situated|belong|belongs)\b"#,
        #"\b(?:se trouve|se trouvent|se situe|se situent|situee?s?|appartient)\b"#,
        #"\b(?:queda|quedan|se encuentra|se ubica|ubicad[oa]|situad[oa]|pertenece)\b"#,
        #"\b(?:si trova|si trovano|situat[oa]|appartiene)\b"#,
        #"\b(?:fica|ficam|se encontra|localizad[oa]|pertence)\b"#,
        #"(?:находится|расположен|лежит|относится|знаходиться|розташован|належить|βρισκεται|ανηκει)"#,
        #"\b(?:kontinent|erdteil|continent|continente|bundesland|kanton|land|country|state|pays|pais|paese)\b"#,
        #"(?<!\p{L})(?:континент|материк|стран|країн|ηπειρ|χωρα)|大陸|대륙|大洲|洲|国|國|州|邦"#,
    ])

    /// Everything a sentence may hold besides the place and filler words.
    static let questionParts = [continentQuestion, countryQuestion, regionQuestion, whereQuestion, onlyContinent,
                                onlyCountry, onlyRegion]

    /// "Hallo,", "Und", "Also": before a yes or no question.
    static let questionLead =
        #"^(?:(?:hallo|hi|hey|ok|okay|und|also|aber|sag mal|frage|so|and|but|alors|et|mais|pero|y|ma|mas|bitte|please)[,:!]? )+"#

    /// "是不是", "喺唔喺": either way, not "not".
    static let eitherWay = #"是不是|在不在|是否|喺唔喺|係唔係|係咪|系咪|位不位于|位不位於"#

    /// "Liegt PLACE in LAND?", "Is PLACE in LAND?", as the whole question,
    /// without its question mark. LAND is a continent, a country or a Land.
    static let yesNo = anyOf([
        // German
        #"^(?:liegt|liegen|ist|sind|befindet sich|befinden sich)(?: (?:denn|eigentlich|wirklich|auch|tatsachlich|etwa|nun))* (?:(?:die|der|das) )?(?:(?:stadt|insel|gemeinde|ort|region) )?PLACE(?: (?:denn|eigentlich|wirklich|auch|tatsachlich|etwa|nun))*(?: nicht| nicht mehr)?(?: (?:wirklich|eigentlich))? (?:in|im|auf)(?: (?:der|dem|den))?(?: (?:bundesland|freistaat|land|kanton|kontinent|erdteil|staat))? LAND$"#,
        #"^(?:gehort|gehoren)(?: (?:denn|eigentlich|wirklich|auch|tatsachlich|etwa|nun))* (?:(?:die|der|das) )?(?:(?:stadt|insel|gemeinde|ort|region) )?PLACE(?: (?:denn|eigentlich|wirklich|auch|tatsachlich|etwa|nun))*(?: nicht| nicht mehr)? (?:zu|zum|zur)(?: (?:der|dem|den))?(?: (?:bundesland|freistaat|land|kanton|kontinent|erdteil|staat))? LAND$"#,
        #"^(?:ist|sind) (?:(?:die|der|das) )?PLACE(?: (?:denn|eigentlich|wirklich|auch|etwa))*(?: nicht| kein)? (?:ein )?teil (?:von|des|der)(?: (?:bundeslandes|landes|kontinents))? LAND$"#,
        #"^(?:(?:die|der|das) )?PLACE (?:liegt|liegen|ist|sind|befindet sich|befinden sich)(?: (?:denn|eigentlich|wirklich|also))?(?: nicht)? (?:in|im|auf)(?: (?:der|dem|den))?(?: (?:bundesland|freistaat|land|kanton|kontinent))? LAND$"#,
        #"^(?:(?:die|der|das) )?PLACE (?:gehort|gehoren)(?: (?:denn|eigentlich|wirklich|also))?(?: nicht)? (?:zu|zum|zur)(?: (?:bundesland|freistaat|land|kanton|kontinent))? LAND$"#,
        // English
        #"^(?:is|are|isn't|aren't|isnt|arent) (?:the )?(?:(?:town|city|island|country|state|region) of )?PLACE(?: (?:really|actually|also|still))?(?: not)?(?: (?:located|situated|found))? (?:in|on|within|part of)(?: the)?(?: (?:state|country|continent|federal state) of)? LAND$"#,
        #"^(?:does|do|doesn't|don't|doesnt|dont) (?:the )?PLACE(?: not)?(?: (?:really|actually))? (?:belong to|lie in|lie on)(?: the)?(?: (?:state|country|continent) of)? LAND$"#,
        // French
        #"^(?:est-ce que |est-ce qu')?(?:(?:la ville de|l'ile de) )?(?:(?:le|la|les) |l')?PLACE (?:se trouve|se trouvent|se situe|est|sont|ne se trouve pas|n'est pas|ne se situe pas|se trouve-t-il|se trouve-t-elle|est-il|est-elle|se situe-t-il|se situe-t-elle|fait partie|fait-il partie|fait-elle partie|ne fait pas partie)(?: (?:bien|vraiment))? (?:en|au|aux|dans|sur|de|du|des|a) (?:(?:le|la|les) |l')?(?:(?:land|continent|pays) (?:de |du |de la |d'))?LAND$"#,
        // Spanish
        #"^(?:esta|estan|queda|quedan|se encuentra|se encuentran|se ubica) (?:(?:el|la|los|las) )?PLACE (?:en|dentro de) (?:(?:el|la) )?(?:(?:estado|continente|pais) (?:de )?)?LAND$"#,
        #"^(?:(?:el|la|los|las) )?PLACE (?:esta|estan|queda|quedan|se encuentra|se encuentran|se ubica|no esta|no estan|no queda|no se encuentra|no se ubica)(?: realmente)? en (?:(?:el|la) )?(?:(?:estado|continente|pais) (?:de )?)?LAND$"#,
        #"^(?:(?:el|la|los|las) )?PLACE (?:pertenece|pertenecen|no pertenece|no pertenecen) (?:a|al|a la) (?:(?:estado|continente|pais) (?:de )?)?LAND$"#,
        // Italian
        #"^(?:(?:il|lo|la|i|gli|le) |l')?PLACE (?:si trova|si trovano|e|sono|sta|stanno|non si trova|non si trovano|non e|non sono|non sta) (?:in |nel |nella |nell'|negli |nei |a )(?:(?:land|continente|paese) (?:di |del |della |dell'))?LAND$"#,
        #"^(?:(?:il|lo|la|i|gli|le) |l')?PLACE (?:fa|non fa) parte (?:di |del |della |dell')LAND$"#,
        // Portuguese
        #"^(?:(?:o|a|os|as) )?PLACE (?:fica|ficam|esta|estao|se encontra|se encontram|e|sao|nao fica|nao esta|nao se encontra|nao e) (?:em|na|no|nas|nos) (?:(?:estado|continente|pais) (?:de |da |do ))?LAND$"#,
        #"^(?:fica|esta) (?:(?:o|a) )?PLACE (?:em|na|no) LAND$"#,
        // Russian
        #"^(?:(?:находится|находятся|расположен[аоы]?|лежит) ли )?PLACE(?: не)?(?: (?:находится|находятся|расположен[аоы]?|лежит))?(?: ли)? (?:в|во|на) LAND$"#,
        #"^(?:разве|неужели) PLACE(?: не)?(?: (?:находится|находятся|расположен[аоы]?))? (?:в|во|на) LAND$"#,
        #"^(?:(?:относится|принадлежит) ли PLACE|PLACE (?:не )?(?:относится|принадлежит)) к LAND$"#,
        // Ukrainian
        #"^(?:чи )?PLACE(?: не)?(?: (?:знаходиться|знаходяться|розташован[аоеі]?|розташовані))? (?:в|у|на) LAND$"#,
        #"^(?:чи )?(?:знаходиться|знаходяться) PLACE (?:в|у|на) LAND$"#,
        #"^(?:чи )?PLACE (?:не )?належить до LAND$"#,
        // Greek
        #"^(?:(?:η|ο|το|οι|τα) )?PLACE (?:δεν )?(?:βρισκεται|βρισκονται|ειναι|ανηκει|ανηκουν) (?:στην |στη |στο |στον |στις |στα |σε |στ')?LAND$"#,
        #"^(?:βρισκεται|βρισκονται|ειναι|ανηκει) (?:(?:η|ο|το|οι|τα) )?PLACE (?:στην |στη |στο |στον |στις |στα |σε |στ')?LAND$"#,
        // Japanese
        #"^PLACE(?:は|って|が)、?LAND(?:に)(?:あります|ある|あるん|位置して(?:います|いる)?|位置します|属して(?:います|いる)?|属します|含まれます|含まれる)(?:か|の|んですか|でしょうか)?$"#,
        #"^PLACE(?:は|って)、?LAND(?:の(?:都市|町|島|一部|国))(?:です|でしょう)?(?:か)?$"#,
        // Korean
        #"^PLACE(?:은|는|이|가)? ?LAND(?: ?대륙)?에 ?(?:있나요|있습니까|있어요|있니|있어|있지|있죠|위치하나요|위치합니까|위치해 ?있나요|위치해요|속하나요|속합니까|속해 ?있나요|속해요)$"#,
        // Chinese
        #"^PLACE(?:位于|位於|在|属于|屬於|是在|是位于|是位於|是不是在|是否在|是否位于|是否位於|在不在|是不是位于|是不是位於|是不是属于|是不是屬於)LAND(?:吗|嗎|吧|呢)?$"#,
        #"^PLACE(?:係咪喺|系咪喺|喺唔喺|係唔係喺|係咪|喺|係喺)LAND(?:度)?(?:呀|啊|嗎|吗|㗎|嘅)?$"#,
    ])

    /// "Es gehört nicht zu ...": the town of the sentence before.
    static let pronounSubject = #"^(?:es|die stadt|der ort|it|the town|the city)(?= )"#

    /// A sentence that puts PLACE in LAND, optionally with its COUNTRY:
    /// "Emmerich liegt im Bundesland Baden-Württemberg, Deutschland".
    static let regionClaim = anyOf([
        // German
        #"^(?:(?:die stadt|die gemeinde|der ort) )?PLACE (?:liegt|befindet sich|gehort)(?: (?:geografisch|eigentlich|ubrigens|auch|ebenfalls|heute|ganz))? (?:in|im|zu|zum)(?: (?:deutschen |osterreichischen )?(?:bundesland|freistaat|land))? LAND(?:,? (?:in )?COUNTRY| \(COUNTRY\))?$"#,
        #"^(?:(?:die stadt|die gemeinde) )?PLACE (?:ist|war) (?:eine|ein)(?: [\p{L}-]+){0,2} (?:stadt|kleinstadt|gro(?:ß|ss)stadt|mittelstadt|kreisstadt|hansestadt|gemeinde|ort|kurstadt|universitatsstadt) (?:in|im)(?: (?:deutschen |osterreichischen )?(?:bundesland|freistaat))? LAND(?:,? (?:in )?COUNTRY| \(COUNTRY\))?$"#,
        #"^(?:(?:die stadt|die gemeinde) )?PLACE (?:ist|liegt) im (?:deutschen |osterreichischen )?(?:bundesland|freistaat) LAND(?:,? (?:in )?COUNTRY| \(COUNTRY\))?$"#,
        #"^(?:im|in)(?: (?:bundesland|freistaat))? LAND (?:liegt|befindet sich) (?:die stadt )?PLACE$"#,
        #"^(?:bundesland|freistaat) (?:von )?PLACE ?: ?LAND$"#,
        // English
        #"^(?:the (?:town|city) of )?PLACE (?:is|lies)(?: (?:located|situated))? in(?: the)?(?: (?:german |austrian )?(?:state|federal state) of)? LAND(?:,? COUNTRY| \(COUNTRY\))?$"#,
        #"^(?:the (?:town|city) of )?PLACE is (?:a|an)(?: [\p{L}-]+){0,2} (?:town|city|municipality) in(?: the)?(?: (?:german |austrian )?(?:state|federal state) of)? LAND(?:,? COUNTRY| \(COUNTRY\))?$"#,
        #"^PLACE belongs to(?: the (?:german |austrian )?(?:state|federal state) of)? LAND$"#,
        // French
        #"^(?:la ville de )?PLACE (?:est|se trouve|se situe)(?: situee?)? (?:en |au |dans le |dans la |dans l')(?:land (?:de |du |de la |d'))?LAND(?:,? (?:en )?COUNTRY| \(COUNTRY\))?$"#,
        // Spanish
        #"^PLACE (?:esta|se encuentra|se ubica|queda)(?: situad[oa]| ubicad[oa])? en (?:el |la )?(?:estado (?:federado )?(?:de |del ))?LAND(?:,? COUNTRY| \(COUNTRY\))?$"#,
        // Italian
        #"^PLACE (?:si trova|e|sta)(?: situat[oa])? (?:in |nel |nella |nell')(?:land (?:del |della |dell'|di ))?LAND(?:,? (?:in )?COUNTRY| \(COUNTRY\))?$"#,
        // Portuguese
        #"^PLACE (?:fica|esta|se encontra|localiza-se)(?: localizad[oa]| situad[oa])? (?:em|na|no)(?: estado (?:de|da|do))? LAND(?:,? COUNTRY| \(COUNTRY\))?$"#,
        // Russian and Ukrainian
        #"^PLACE (?:находится|расположен[аоы]?) (?:в|во) (?:федеральной )?(?:земле )?LAND(?:,? COUNTRY| \(COUNTRY\))?$"#,
        #"^PLACE (?:знаходиться|розташован[аоеі]?|розташовані) (?:в|у) (?:федеральній )?(?:землі )?LAND(?:,? COUNTRY| \(COUNTRY\))?$"#,
        // Greek
        #"^(?:(?:η|ο|το) )?PLACE (?:βρισκεται|ειναι) (?:στην |στη |στο |στον |σε )(?:κρατιδιο )?LAND(?:,? COUNTRY| \(COUNTRY\))?$"#,
        // Japanese, Korean, Chinese
        #"^PLACE(?:は|が)、?(?:COUNTRY(?:の|・))?LAND(?:に(?:あります|ある|位置しています|位置する|位置します)|の(?:都市|町)(?:です|である)?)$"#,
        #"^PLACE(?:은|는|이|가)? ?(?:COUNTRY )?LAND(?:에 ?(?:있습니다|있다|있어요|위치합니다|위치해 ?있습니다|위치한다|위치해요)|의 (?:도시|마을)(?:입니다|이다)?)$"#,
        #"^PLACE(?:位于|位於|在|属于|屬於|地处|地處|坐落于|坐落於|喺|係喺)(?:COUNTRY)?LAND(?:的(?:一座|一个|一個)?(?:城市|城镇|城鎮))?$"#,
        #"^PLACE是(?:COUNTRY)?LAND的(?:一座|一个|一個)?(?:城市|城镇|城鎮)$"#,
    ])

    /// A sentence that says PLACE is not in LAND, its own Land: "Emmerich
    /// am Rhein gehört nicht zu Nordrhein-Westfalen."
    static let regionDenied = anyOf([
        #"^(?:(?:die stadt|die gemeinde|der ort) )?PLACE (?:liegt|befindet sich|gehort|ist)(?: (?:aber|jedoch|eigentlich|also|ubrigens|heute))? nicht(?: mehr)? (?:in|im|zu|zum)(?: (?:deutschen |osterreichischen )?(?:bundesland|freistaat|land))? LAND(?:,? (?:in )?COUNTRY| \(COUNTRY\))?$"#,
        #"^(?:(?:die stadt|die gemeinde) )?PLACE (?:ist|gehort)(?: aber)? kein teil (?:von|des bundeslandes) LAND$"#,
        #"^(?:the (?:town|city) of )?PLACE (?:is not|isn't|does not lie|doesn't lie)(?: (?:located|situated))? in(?: the)?(?: (?:state|federal state) of)? LAND(?:,? COUNTRY)?$"#,
        #"^PLACE (?:does not|doesn't) belong to(?: the (?:state|federal state) of)? LAND$"#,
        #"^PLACE (?:is not|isn't) (?:a )?part of(?: the (?:state|federal state) of)? LAND$"#,
    ])

    private static func anyOf(_ patterns: [String]) -> String {
        patterns.map { "(?:" + $0 + ")" }.joined(separator: "|")
            .replacingOccurrences(of: "PLACE", with: #"\x{E000}"#)
            .replacingOccurrences(of: "LAND", with: #"\x{E001}"#)
            .replacingOccurrences(of: "COUNTRY", with: #"\x{E002}"#)
    }
}
