//
//  PlacesData.swift
//  AIGoodbye
//
//  The tables behind `Places`: the continent of every country, well-known
//  islands, regions and cities with their names in the app languages, and
//  the words the languages use for the continents.
//
//  Left out on purpose, because the map and the state put them on
//  different continents: Greenland, Hawaii, the Canary Islands, French
//  Guiana, Réunion and the other overseas parts of European states. Also
//  left out: names that are also something else nearby on the map, such
//  as Georgia (a country and a US state) or Granada (a city in Spain and
//  Grenada in Spanish).
//

import Foundation

nonisolated extension Places {

    /// A continent, or a word a sentence may use for one: "Amerika" names
    /// both Americas, "Australien" the continent the app calls Oceania.
    enum Area: Int, CaseIterable, Sendable {
        case europe, asia, africa, northAmerica, southAmerica, oceania, antarctica
        case america, australia

        /// The continents the word stands for.
        var covers: Set<Area> {
            switch self {
            case .america: return [.northAmerica, .southAmerica]
            case .australia: return [.oceania]
            default: return [self]
            }
        }
    }

    /// How a language names a place at the start of a sentence ("die
    /// Azoren"), and whether the verb after it is plural.
    struct Name: Sendable, Equatable {
        let text: String
        let plural: Bool
    }

    struct Place: Sendable {
        /// The ISO 3166 code of a country; the German name of anything else.
        let id: String
        /// The country it is in; nil for a country, or a region across
        /// borders (Borneo, Patagonien).
        let country: String?
        /// The continents the app names for it, in this order.
        let areas: [Area]
        /// Continents a sentence may name for it without being wrong:
        /// `areas`, and others with a reason (Madeira sits on the African
        /// plate, Memphis is also the old capital of Egypt).
        let accepted: Set<Area>
        /// As a sentence starts with it.
        let names: [AppLanguage: Name]
        /// Without an article: "(Vereinigte Staaten)".
        let bare: [AppLanguage: String]
        /// The Land it is in ("DE-NW"), or is: Bayern, and Berlin, a city
        /// and a Land. Nil when the table does not know it, as for
        /// "Frankfurt", which is two towns in two Länder.
        var region: String? = nil
        /// A Land itself, not only in one.
        var isRegion = false
        /// One of the 2,262 towns of `townLists`, not a well-known city:
        /// another town abroad may have its name (there is a Bocholt in
        /// Belgium), so the app does not say it is in no other country.
        var isTown = false

        func name(_ language: AppLanguage) -> Name {
            names[language] ?? names[.english] ?? names[.german] ?? Name(text: id, plural: false)
        }

        /// Without an article, for a label or after another name:
        /// "Nordrhein-Westfalen, Deutschland".
        func bareName(_ language: AppLanguage) -> String {
            bare[language] ?? bare[.english] ?? name(language).text
        }
    }

    /// The order of the 13 names in a `Spot`.
    static let fieldOrder: [AppLanguage] = [.german, .english, .french, .spanish, .italian, .portuguese,
                                            .russian, .ukrainian, .greek, .japanese, .korean, .mandarin, .cantonese]

    /// What Taiwan calls a place of `spots`, `townSpots` or `regionInfos`,
    /// by the first field of its `names` exactly as it stands there, where
    /// that is not the name in the last field (Hong Kong's). A place that
    /// is not listed has one Traditional Chinese name for both: 柏林, 東京.
    ///
    /// A fourteenth field in every row would have said the same with 190
    /// more edits. The differences are of three kinds: Taiwan's own
    /// transliterations (雪梨 for Sydney, 舊金山 where Hong Kong says
    /// 三藩市, 杜塞道夫, 德勒斯登), the mainland's forms that Hong Kong
    /// shares (撒丁島 is 薩丁尼亞島), and 邦 where the others say 州 for a
    /// German or Austrian Land.
    static let taiwanNames: [String: String] = [
        "Mallorca": "馬約卡島", "Sardinien": "薩丁尼亞島", "Ibiza": "伊比薩島", "die^Azoren+": "亞速群島",
        "Tasmanien": "塔斯馬尼亞", "Sansibar": "尚吉巴", "Capri": "卡布里島", "Wales": "威爾斯",
        "die^Toskana": "托斯卡尼", "Kalifornien": "加州", "Texas": "德州", "Skandinavien": "斯堪地那維亞",
        "Reykjavík": "雷克雅維克", "Barcelona": "巴塞隆納", "Sevilla": "塞維亞", "Belgrad": "貝爾格勒",
        "Karatschi": "喀拉蚩", "Doha": "杜哈", "Riad": "利雅德", "Nairobi": "奈洛比",
        "Johannesburg": "約翰尼斯堡", "Casablanca": "卡薩布蘭加", "Addis Abeba": "阿迪斯阿貝巴", "Dakar": "達卡",
        "Kinshasa": "金夏沙", "Daressalam": "三蘭港", "Luanda": "魯安達", "San Francisco": "舊金山",
        "Memphis": "曼非斯", "Menlo Park": "門洛公園", "Houston": "休士頓", "New Orleans": "紐奧良",
        "Montreal": "蒙特婁", "Havanna": "哈瓦那", "Caracas": "卡拉卡斯", "Montevideo": "蒙特維多",
        "Sydney": "雪梨",
        "Düsseldorf": "杜塞道夫", "Stuttgart": "斯圖加特", "Dresden": "德勒斯登", "Graz": "格拉茲", "Linz": "林茲",
        "Baden-Württemberg": "巴登-符騰堡邦", "Bayern": "巴伐利亞邦", "Brandenburg": "布蘭登堡邦", "Hessen": "黑森邦",
        "Mecklenburg-Vorpommern": "梅克倫堡-前波美拉尼亞邦", "Niedersachsen": "下薩克森邦",
        "Nordrhein-Westfalen": "北萊茵-西發利亞邦", "Rheinland-Pfalz": "萊茵蘭-普法茲邦", "das^Saarland": "薩爾蘭邦",
        "Sachsen": "薩克森邦", "Sachsen-Anhalt": "薩克森-安哈特邦", "Schleswig-Holstein": "什勒斯維希-霍爾斯坦邦",
        "Thüringen": "圖林根邦", "das^Burgenland": "布爾根蘭邦", "Kärnten": "克恩頓邦", "Niederösterreich": "下奧地利邦",
        "Oberösterreich": "上奧地利邦", "die^Steiermark": "施泰爾馬克邦", "Tirol": "提洛邦", "Vorarlberg": "福拉爾貝格邦",
    ]

    // MARK: - Countries

    /// Continents by ISO 3166 region code. Names come from Foundation, in
    /// every app language.
    static let countryAreas: [String: [Area]] = {
        let rows: [(Area, String)] = [
            (.europe, "AD AL AT AX BA BE BG BY CH CZ DE DK EE ES FI FO FR GB GI GR HR HU IE IS IT LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS SE SI SK SM UA VA XK"),
            (.asia, "AE AF AM BD BH BN BT CN HK ID IL IN IQ IR JO JP KG KH KP KR KW LA LB LK MM MN MO MV MY NP OM PH PK PS QA SA SG SY TH TJ TL TM TW UZ VN YE"),
            (.africa, "AO BF BI BJ BW CD CF CG CI CM CV DJ DZ EH ER ET GA GH GM GN GQ GW KE KM LR LS LY MA MG ML MR MU MW MZ NA NE NG RW SC SD SL SN SO SS ST SZ TD TG TN TZ UG ZA ZM ZW"),
            (.northAmerica, "AG BB BS BZ CA CR CU DM DO GD GT HN HT JM KN LC MX NI PA PR SV TT US VC"),
            (.southAmerica, "AR BO BR CL CO EC GY PE PY SR UY VE"),
            (.oceania, "AU FJ FM KI MH NR NZ PG PW SB TO TV VU WS"),
        ]
        var table: [String: [Area]] = [:]
        for (area, codes) in rows {
            for code in codes.split(separator: " ") { table[String(code)] = [area] }
        }
        // On two continents. Cyprus is in Asia on the map and in Europe in
        // every other sense; the app names both rather than pick one.
        for code in ["RU", "TR", "GE", "AZ", "CY"] { table[code] = [.europe, .asia] }
        table["KZ"] = [.asia, .europe]
        table["EG"] = [.africa, .asia]
        return table
    }()

    /// Continents also said of a country with reason, which the app does
    /// not mark: Armenia counts as Europe in many lists, Indonesia and East
    /// Timor reach into Oceania, Trinidad lies on South America's shelf.
    static let countryAlso: [String: Set<Area>] = [
        "AM": [.europe], "ID": [.oceania], "TL": [.oceania], "TT": [.southAmerica],
    ]

    /// Names Foundation gives that do not read well in a sentence.
    static let countryDisplay: [String: [AppLanguage: String]] = [
        // Foundation says "China mainland", which nobody asks about.
        "CN": [.german: "China", .english: "China", .french: "Chine", .spanish: "China", .italian: "Cina",
               .portuguese: "China", .russian: "Китай", .ukrainian: "Китай", .greek: "Κίνα", .japanese: "中国",
               .korean: "중국", .mandarin: "中国", .cantonese: "中國", .traditionalChinese: "中國"],
        "PS": [.german: "Palästina", .english: "Palestine", .french: "Palestine", .spanish: "Palestina",
               .italian: "Palestina", .portuguese: "Palestina", .russian: "Палестина", .ukrainian: "Палестина",
               .greek: "Παλαιστίνη", .japanese: "パレスチナ", .korean: "팔레스타인", .mandarin: "巴勒斯坦",
               .cantonese: "巴勒斯坦", .traditionalChinese: "巴勒斯坦"],
        "CD": [.english: "Democratic Republic of the Congo", .japanese: "コンゴ民主共和国"],
        "CG": [.english: "Republic of the Congo", .japanese: "コンゴ共和国"],
    ]

    /// How a sentence starts with a country where the language needs an
    /// article or a plural verb: "Die Schweiz liegt", "The Netherlands is",
    /// "США находятся". "^" ends the article, "+" asks for a plural verb.
    static let countrySubjects: [AppLanguage: String] = [
        .german: """
            AE=die^Vereinigten Arabischen Emirate+, AX=die^Ålandinseln+, BS=die^Bahamas+, \
            CD=die^Demokratische Republik Kongo, CF=die^Zentralafrikanische Republik, CG=die^Republik Kongo, \
            CH=die^Schweiz, DO=die^Dominikanische Republik, EH=die^Westsahara, FO=die^Färöer+, \
            GB=das^Vereinigte Königreich, IQ=der^Irak, IR=der^Iran, KM=die^Komoren+, LB=der^Libanon, \
            MD=die^Republik Moldau, MH=die^Marshallinseln+, MN=die^Mongolei, MV=die^Malediven+, NE=der^Niger, \
            NL=die^Niederlande+, PH=die^Philippinen+, SB=die^Salomonen+, SC=die^Seychellen+, SD=der^Sudan, \
            SK=die^Slowakei, SN=der^Senegal, SS=der^Südsudan, TD=der^Tschad, TR=die^Türkei, UA=die^Ukraine, \
            US=die^Vereinigten Staaten+, VA=die^Vatikanstadt, YE=der^Jemen
            """,
        .english: """
            AE=the^United Arab Emirates, AX=the^Åland Islands+, BS=the^Bahamas, \
            CD=the^Democratic Republic of the Congo, CF=the^Central African Republic, CG=the^Republic of the Congo, \
            DO=the^Dominican Republic, FO=the^Faroe Islands+, GB=the^United Kingdom, GM=the^Gambia, \
            MH=the^Marshall Islands, MV=the^Maldives, NL=the^Netherlands, PH=the^Philippines, \
            SB=the^Solomon Islands, US=the^United States
            """,
        .spanish: """
            AE=los^Emiratos Árabes Unidos+, AX=las^Islas Aland+, BS=las^Bahamas+, \
            CD=la^República Democrática del Congo, CF=la^República Centroafricana, DO=la^República Dominicana, \
            FO=las^Islas Feroe+, GB=el^Reino Unido, MH=las^Islas Marshall+, NL=los^Países Bajos+, \
            SB=las^Islas Salomón+
            """,
        .russian: """
            AE=ОАЭ+, AX=Аландские острова+, BS=Багамы+, FO=Фарерские острова+, KM=Коморы+, \
            MH=Маршалловы Острова+, MV=Мальдивы+, NL=Нидерланды+, PH=Филиппины+, SB=Соломоновы Острова+, \
            SC=Сейшельские Острова+, US=США+
            """,
        .ukrainian: """
            AE=Обʼєднані Арабські Емірати+, AX=Аландські острови+, BS=Багамські Острови+, \
            FO=Фарерські острови+, KM=Комори+, MH=Маршаллові Острови+, MV=Мальдіви+, NL=Нідерланди+, \
            PH=Філіппіни+, SB=Соломонові Острови+, SC=Сейшельські Острови+, US=США+
            """,
    ]

    /// More names a text may use for a country.
    static let countryAliases: [String: String] = [
        "AE": "UAE, VAE, Объединённые Арабские Эмираты, ОАЕ, 阿联酋, 阿聯酋",
        "AX": "Åland, Aland",
        "BA": "Bosnia and Herzegovina, Bosnien-Herzegowina, Bosnien, Bosnia, Bosnie, Bósnia, Босния, Боснія",
        "BN": "Brunei",
        "BY": "Weißrussland, Weissrussland",
        "CD": """
            Demokratische Republik Kongo, DR Kongo, Democratic Republic of the Congo, DR Congo, \
            République démocratique du Congo, RD Congo, Repubblica Democratica del Congo, \
            República Democrática do Congo, Демократическая Республика Конго, ДР Конго, \
            Демократична Республіка Конго, 콩고 민주 공화국, 刚果民主共和国, 剛果民主共和國
            """,
        "CG": """
            Republik Kongo, Republic of the Congo, République du Congo, República del Congo, \
            Repubblica del Congo, Республика Конго, Республіка Конго, 콩고 공화국, 刚果共和国, 剛果共和國
            """,
        "CI": "Elfenbeinküste, Ivory Coast, Costa de Marfil, Costa d'Avorio, Costa do Marfim",
        "CN": "Volksrepublik China, People's Republic of China, Китайская Народная Республика, КНР, 中华人民共和国, 中華人民共和國",
        "CV": "Kapverden, Kap Verde",
        "CZ": """
            Tschechische Republik, Czech Republic, République tchèque, República Checa, Repubblica Ceca, \
            República Tcheca, Чешская Республика
            """,
        "FO": "Färöer-Inseln, Färöerinseln, Faroes",
        "GB": """
            UK, U.K., Great Britain, Britain, Großbritannien, Grossbritannien, Grande-Bretagne, Gran Bretaña, \
            Gran Bretagna, Grã-Bretanha, Британия, Μεγάλη Βρετανία, Βρετανία, 大不列颠, 大不列顛
            """,
        "KG": "Kirgistan, Kirgisien",
        "KP": "Северная Корея, 北韩, 北朝鲜",
        "KR": "Южная Корея, 한국, 남한, 韓國, 南韩",
        "MD": "Moldawien, Молдавия",
        "MK": "Mazedonien",
        "MM": "Burma, Birma, Birmania, Birmanie, Birmânia, Бирма, Бірма, Βιρμανία, ビルマ",
        "NL": "Niederlanden",
        "RU": "Russische Föderation, Russian Federation, Российская Федерация",
        "SA": "Saudi Arabien",
        "SZ": "Swasiland, Swaziland, Suazilandia, Свазиленд, Свазіленд, スワジランド",
        "TL": "Osttimor, East Timor, Східний Тимор",
        "TR": "Turkey, 터키",
        "TW": "臺灣",
        "US": """
            USA, U.S.A., U.S., US, United States of America, Vereinigte Staaten von Amerika, \
            Vereinigten Staaten, Estados Unidos de América, EE. UU., EE.UU., EEUU, États-Unis d'Amérique, \
            Stati Uniti d'America, Estados Unidos da América, EUA, Соединённые Штаты, США, \
            Сполучені Штати Америки, ΗΠΑ, Ηνωμένες Πολιτείες Αμερικής, アメリカ, 米国, 美利坚合众国, 美利堅合眾國
            """,
        "VA": "Vatikan, Vatican, Vaticano, Vatikanstaat",
        "VN": "Viet Nam",
        "ZA": "ЮАР, Южная Африка, ПАР, Південна Африка, 남아공, 남아프리카 공화국, 南アフリカ共和国",
    ]

    /// Names that also mean something else on another continent, never
    /// matched: Georgia (the US state), Granada (Spain, and Grenada in
    /// Spanish), Salvador (Bahia), Jersey (New Jersey), the Greek word for
    /// Ecuador (also the equator), Dominique (a first name).
    static let excludedNames: Set<String> = [
        "Georgia", "Géorgie", "Geórgia", "Γεωργία", "ジョージア", "조지아",
        "Granada", "Grenade", "Salvador", "Сальвадор", "Ισημερινός", "Dominique", "Jersey", "Guernsey",
    ]

    /// Names that are also ordinary words somewhere (the turkey, china,
    /// "island" in English, "того" in Russian): in a message typed all in
    /// lower case they do not count.
    static let commonWords: Set<String> = [
        "island", "turkey", "china", "chad", "jordan", "guinea", "chile", "chili", "peru", "cuba", "malta",
        "mali", "monaco", "togo", "того", "чад", "niger", "panama", "lima", "la paz", "roma", "rom", "mosca",
        "madera", "madeira", "manila", "havana", "habana", "meca", "gales", "wales", "seul", "capri", "sumatra",
        "holland", "tonga", "israel", "colonia",
    ]

    // MARK: - Islands, regions and cities

    /// A place that is not a country. `names` holds 13 names in the order
    /// of `fieldOrder` (German first); an empty one is the German name, "~"
    /// shows a name without matching it (Milan is also a first name), "^"
    /// ends an article and "+" asks for a plural verb.
    struct Spot: Sendable {
        let country: String?
        let names: String
        let also: String
        let areas: [Area]?
        let accept: [Area]
    }

    private static func spot(_ country: String?, _ names: String, also: String = "", areas: [Area]? = nil,
                             accept: [Area] = []) -> Spot {
        Spot(country: country, names: names, also: also, areas: areas, accept: accept)
    }

    static let spots: [Spot] = [
        // Islands and regions.
        spot("ES", "Mallorca|Mallorca|Majorque|Mallorca|Maiorca|Maiorca|Мальорка|Мальорка|Μαγιόρκα|マヨルカ島|마요르카섬|马略卡岛|馬略卡島",
             also: "Majorca, Майорка, Μαλιόρκα, マヨルカ, 마요르카, 마요르카 섬, 马略卡, 馬略卡"),
        spot("IT", "Sizilien|Sicily|Sicile|Sicilia|Sicilia|Sicília|Сицилия|Сицилія|Σικελία|シチリア島|시칠리아섬|西西里岛|西西里島",
             also: "シチリア, 시칠리아, 시칠리아 섬, 西西里"),
        spot("GR", "Kreta|Crete|Crète|Creta|Creta|Creta|Крит|Крит|Κρήτη|クレタ島|크레타섬|克里特岛|克里特島",
             also: "クレタ, 크레타, 크레타 섬, 克里特"),
        spot("IT", "Sardinien|Sardinia|Sardaigne|Cerdeña|Sardegna|Sardenha|Сардиния|Сардинія|Σαρδηνία|サルデーニャ島|사르데냐섬|撒丁岛|撒丁島",
             also: "サルデーニャ, 사르데냐, 사르데냐 섬"),
        spot("FR", "Korsika|Corsica|Corse|Córcega|Corsica|Córsega|Корсика|Корсика|Κορσική|コルシカ島|코르시카섬|科西嘉岛|科西嘉島",
             also: "コルシカ, 코르시카, 코르시카 섬, 科西嘉"),
        spot("ES", "Ibiza||||||Ибица|Ібіца|Ίμπιζα|イビサ島|이비사섬|伊维萨岛|伊維薩島",
             also: "Eivissa, イビサ, 이비사, 伊维萨, 伊維薩"),
        spot("ES", "Menorca|Menorca|Minorque|Menorca|Minorca|Menorca|Менорка|Менорка|Μενόρκα|メノルカ島|메노르카섬|梅诺卡岛|梅諾卡島",
             also: "Minorca, メノルカ, 메노르카, 梅诺卡, 梅諾卡"),
        spot("PT", "Madeira|Madeira|Madère|Madeira|Madera|Madeira|Мадейра|Мадейра|Μαδέρα|マデイラ島|마데이라섬|马德拉岛|馬德拉島",
             also: "マデイラ, 마데이라", accept: [.africa]),
        spot("PT", "die^Azoren+|the^Azores+|Açores+|las^Azores+|Azzorre+|Açores+|Азорские острова+|Азорські острови+|Αζόρες+|アゾレス諸島|아조레스 제도|亚速尔群岛|亞速爾群島",
             also: "Azoren, Azores, アゾレス, 아조레스", accept: [.northAmerica, .africa]),
        spot("ID", "Bali||||||Бали|Балі|Μπαλί|バリ島|발리섬|巴厘岛|峇里島",
             also: "발리, 巴厘", areas: [.asia]),
        spot("AU", "Tasmanien|Tasmania|Tasmanie|Tasmania|Tasmania|Tasmânia|Тасмания|Тасманія|Τασμανία|タスマニア|태즈메이니아|塔斯马尼亚|塔斯曼尼亞",
             also: "塔斯馬尼亞"),
        spot("TZ", "Sansibar|Zanzibar|Zanzibar|Zanzíbar|Zanzibar|Zanzibar|Занзибар|Занзібар|Ζανζιβάρη|ザンジバル|잔지바르|桑给巴尔|桑給巴爾",
             also: "Zanzibar, ザンジバル島, 잔지바르섬"),
        spot("IT", "Capri||||||Капри|Капрі|Κάπρι|カプリ島|카프리섬|卡普里岛|卡普里島"),
        spot("GR", "Santorini|Santorini|Santorin|Santorini|Santorini|Santorini|Санторини|Санторіні|Σαντορίνη|サントリーニ島|산토리니섬|圣托里尼岛|聖托里尼島",
             also: "Santorin, サントリーニ, 산토리니, 圣托里尼, 聖托里尼"),
        spot("ID", "Sumatra||||||Суматра|Суматра|Σουμάτρα|スマトラ島|수마트라섬|苏门答腊岛|蘇門答臘島",
             also: "スマトラ, 수마트라, 苏门答腊, 蘇門答臘", areas: [.asia]),
        spot(nil, "Borneo|Borneo|Bornéo|Borneo|Borneo|Bornéu|Калимантан|Калімантан|Βόρνεο|ボルネオ島|보르네오섬|婆罗洲|婆羅洲",
             also: "Борнео, ボルネオ, 보르네오", areas: [.asia]),
        spot("JP", "Hokkaido||||||Хоккайдо|Хоккайдо|Χοκάιντο|北海道|홋카이도|北海道|北海道"),
        spot("JP", "Okinawa||||||Окинава|Окінава|Οκινάουα|沖縄|오키나와|冲绳|沖繩",
             also: "沖縄県, 冲绳岛, 沖繩島"),
        spot("GB", "England|England|Angleterre|Inglaterra|Inghilterra|Inglaterra|Англия|Англія|Αγγλία|イングランド|잉글랜드|英格兰|英格蘭"),
        spot("GB", "Schottland|Scotland|Écosse|Escocia|Scozia|Escócia|Шотландия|Шотландія|Σκωτία|スコットランド|스코틀랜드|苏格兰|蘇格蘭"),
        spot("GB", "Wales|Wales|pays de Galles|Gales|Galles|País de Gales|Уэльс|Уельс|Ουαλία|ウェールズ|웨일스|威尔士|威爾士"),
        spot("NL", "Holland|Holland|~Hollande|Holanda|Olanda|Holanda|Голландия|Голландія|Ολλανδία|オランダ|홀란드|荷兰|荷蘭"),
        // Bayern and the other Länder are in `regionInfos`.
        spot("IT", "die^Toskana|Tuscany|Toscane|la^Toscana|Toscana|Toscana|Тоскана|Тоскана|Τοσκάνη|トスカーナ|토스카나|托斯卡纳|托斯卡納",
             also: "Toscana, トスカーナ州, 토스카나주"),
        spot("US", "Kalifornien|California|Californie|California|California|Califórnia|Калифорния|Каліфорнія|Καλιφόρνια|カリフォルニア|캘리포니아|加利福尼亚|加利福尼亞",
             also: "カリフォルニア州, 캘리포니아주, 加州, 加利福尼亚州, 加利福尼亞州"),
        spot("US", "Texas||||||Техас|Техас|Τέξας|テキサス|텍사스|得克萨斯|德克薩斯",
             also: "テキサス州, 텍사스주, 得克萨斯州"),
        // Florida is also a town in Uruguay and one in Cuba.
        spot("US", "Florida|||||Flórida|Флорида|Флорида|Φλόριντα|フロリダ|플로리다|佛罗里达|佛羅里達",
             also: "フロリダ州, 플로리다주, 佛罗里达州", accept: [.southAmerica]),
        spot("US", "Alaska|||||Alasca|Аляска|Аляска|Αλάσκα|アラスカ|알래스카|阿拉斯加|阿拉斯加",
             also: "アラスカ州, 알래스카주, 阿拉斯加州"),
        spot("RU", "Sibirien|Siberia|Sibérie|Siberia|Siberia|Sibéria|Сибирь|Сибір|Σιβηρία|シベリア|시베리아|西伯利亚|西伯利亞",
             areas: [.asia]),
        spot(nil, "Patagonien|Patagonia|Patagonie|la^Patagonia|Patagonia|Patagônia|Патагония|Патагонія|Παταγονία|パタゴニア|파타고니아|巴塔哥尼亚|巴塔哥尼亞",
             also: "Patagonia", areas: [.southAmerica]),
        spot(nil, "Skandinavien|Scandinavia|Scandinavie|Escandinavia|Scandinavia|Escandinávia|Скандинавия|Скандинавія|Σκανδιναβία|スカンジナビア|스칸디나비아|斯堪的纳维亚|斯堪的納維亞",
             areas: [.europe]),

        // Cities in Europe.
        spot("DE", "Berlin||||Berlino|Berlim|Берлин|Берлін|Βερολίνο|ベルリン|베를린|柏林|柏林"),
        spot("DE", "Hamburg||Hambourg|Hamburgo|Amburgo|Hamburgo|Гамбург|Гамбург|Αμβούργο|ハンブルク|함부르크|汉堡|漢堡"),
        spot("DE", "München|Munich|Munich|Múnich|Monaco di Baviera|Munique|Мюнхен|Мюнхен|Μόναχο|ミュンヘン|뮌헨|慕尼黑|慕尼黑",
             also: "Muenchen"),
        // "Frankfurt" alone may be Frankfurt (Oder) too: in Germany, but in
        // no one Land. "Frankfurt am Main" is a town of `townLists`.
        spot("DE", "Frankfurt||Francfort|Fráncfort|Francoforte|Frankfurt|Франкфурт-на-Майне|Франкфурт-на-Майні|Φρανκφούρτη|フランクフルト|프랑크푸르트|法兰克福|法蘭克福",
             also: "Франкфурт"),
        spot("AT", "Wien|Vienna|Vienne|Viena|Vienna|Viena|Вена|Відень|Βιέννη|ウィーン|빈|维也纳|維也納",
             also: "비엔나"),
        spot("CH", "Zürich|Zurich|Zurich|Zúrich|Zurigo|Zurique|Цюрих|Цюрих|Ζυρίχη|チューリッヒ|취리히|苏黎世|蘇黎世",
             also: "Zuerich"),
        spot("CH", "Genf|Geneva|Genève|Ginebra|Ginevra|Genebra|Женева|Женева|Γενεύη|ジュネーヴ|제네바|日内瓦|日內瓦",
             also: "ジュネーブ"),
        spot("FR", "Paris||||Parigi|Paris|Париж|Париж|Παρίσι|パリ|파리|巴黎|巴黎"),
        spot("GB", "London||Londres|Londres|Londra|Londres|Лондон|Лондон|Λονδίνο|ロンドン|런던|伦敦|倫敦"),
        spot("GB", "Edinburgh||Édimbourg|Edimburgo|Edimburgo|Edimburgo|Эдинбург|Единбург|Εδιμβούργο|エディンバラ|에든버러|爱丁堡|愛丁堡"),
        spot("IE", "Dublin||||Dublino|Dublin|Дублин|Дублін|Δουβλίνο|ダブリン|더블린|都柏林|都柏林"),
        spot("NL", "Amsterdam|||Ámsterdam||Amsterdã|Амстердам|Амстердам|Άμστερνταμ|アムステルダム|암스테르담|阿姆斯特丹|阿姆斯特丹"),
        spot("BE", "Brüssel|Brussels|Bruxelles|Bruselas|Bruxelles|Bruxelas|Брюссель|Брюссель|Βρυξέλλες|ブリュッセル|브뤼셀|布鲁塞尔|布魯塞爾"),
        spot("DK", "Kopenhagen|Copenhagen|Copenhague|Copenhague|Copenaghen|Copenhague|Копенгаген|Копенгаген|Κοπεγχάγη|コペンハーゲン|코펜하겐|哥本哈根|哥本哈根"),
        spot("SE", "Stockholm|||Estocolmo|Stoccolma|Estocolmo|Стокгольм|Стокгольм|Στοκχόλμη|ストックホルム|스톡홀름|斯德哥尔摩|斯德哥爾摩"),
        spot("NO", "Oslo||||||Осло|Осло|Όσλο|オスロ|오슬로|奥斯陆|奧斯陸"),
        spot("FI", "Helsinki|||||Helsinque|Хельсинки|Гельсінкі|Ελσίνκι|ヘルシンキ|헬싱키|赫尔辛基|赫爾辛基"),
        spot("IS", "Reykjavík|Reykjavik|Reykjavik|Reikiavik|Reykjavík|Reykjavík|Рейкьявик|Рейкʼявік|Ρέικιαβικ|レイキャビク|레이캬비크|雷克雅未克|雷克雅未克"),
        spot("PL", "Warschau|Warsaw|Varsovie|Varsovia|Varsavia|Varsóvia|Варшава|Варшава|Βαρσοβία|ワルシャワ|바르샤바|华沙|華沙"),
        spot("CZ", "Prag|Prague|Prague|Praga|Praga|Praga|Прага|Прага|Πράγα|プラハ|프라하|布拉格|布拉格"),
        spot("HU", "Budapest|||||Budapeste|Будапешт|Будапешт|Βουδαπέστη|ブダペスト|부다페스트|布达佩斯|布達佩斯"),
        spot("IT", "Rom|Rome|Rome|Roma|Roma|Roma|Рим|Рим|Ρώμη|ローマ|로마|罗马|羅馬"),
        spot("IT", "Mailand|~Milan|~Milan|Milán|Milano|Milão|~Милан|~Мілан|Μιλάνο|ミラノ|밀라노|米兰|米蘭"),
        spot("IT", "Venedig|~Venice|Venise|Venecia|Venezia|Veneza|Венеция|Венеція|Βενετία|ヴェネツィア|베네치아|威尼斯|威尼斯",
             also: "ベネチア"),
        spot("IT", "Neapel|~Naples|~Naples|Nápoles|Napoli|Nápoles|Неаполь|Неаполь|Νάπολη|ナポリ|나폴리|那不勒斯|拿坡里"),
        spot("IT", "Florenz|~Florence|~Florence|~Florencia|Firenze|~Florença|Флоренция|Флоренція|Φλωρεντία|フィレンツェ|피렌체|佛罗伦萨|佛羅倫斯"),
        spot("ES", "Madrid|||||Madri|Мадрид|Мадрид|Μαδρίτη|マドリード|마드리드|马德里|馬德里",
             also: "マドリッド"),
        spot("ES", "Barcelona||Barcelone|Barcelona|Barcellona|Barcelona|Барселона|Барселона|Βαρκελώνη|バルセロナ|바르셀로나|巴塞罗那|巴塞隆拿"),
        spot("ES", "Sevilla|Seville|Séville|Sevilla|Siviglia|Sevilha|Севилья|Севілья|Σεβίλλη|セビリア|세비야|塞维利亚|塞維利亞"),
        spot("PT", "Lissabon|Lisbon|Lisbonne|Lisboa|Lisbona|Lisboa|Лиссабон|Лісабон|Λισαβόνα|リスボン|리스본|里斯本|里斯本"),
        // Athens is also a university town in Georgia (US).
        spot("GR", "Athen|Athens|Athènes|Atenas|Atene|Atenas|Афины+|Афіни+|Αθήνα|アテネ|아테네|雅典|雅典",
             accept: [.northAmerica]),
        spot("TR", "Istanbul|||Estambul|Istanbul|Istambul|Стамбул|Стамбул|Κωνσταντινούπολη|イスタンブール|이스탄불|伊斯坦布尔|伊斯坦堡",
             also: "İstanbul, Ιστανμπούλ"),
        spot("RU", "Moskau|Moscow|Moscou|Moscú|Mosca|Moscou|Москва|Москва|Μόσχα|モスクワ|모스크바|莫斯科|莫斯科",
             areas: [.europe]),
        // There is a St. Petersburg in Florida.
        spot("RU", "Sankt Petersburg|Saint Petersburg|Saint-Pétersbourg|San Petersburgo|San Pietroburgo|São Petersburgo|Санкт-Петербург|Санкт-Петербург|Αγία Πετρούπολη|サンクトペテルブルク|상트페테르부르크|圣彼得堡|聖彼得堡",
             also: "St. Petersburg, St Petersburg, Petersburg, Петербург", areas: [.europe], accept: [.northAmerica]),
        spot("UA", "Kiew|Kyiv|Kyiv|Kiev|Kiev|Kiev|Киев|Київ|Κίεβο|キーウ|키이우|基辅|基輔",
             also: "Kyjiw, Kijew, キエフ, 키예프"),
        spot("RO", "Bukarest|Bucharest|Bucarest|Bucarest|Bucarest|Bucareste|Бухарест|Бухарест|Βουκουρέστι|ブカレスト|부쿠레슈티|布加勒斯特|布加勒斯特"),
        spot("RS", "Belgrad|Belgrade|Belgrade|Belgrado|Belgrado|Belgrado|Белград|Белград|Βελιγράδι|ベオグラード|베오그라드|贝尔格莱德|貝爾格萊德"),

        // Cities in Asia.
        spot("JP", "Tokio|Tokyo|Tokyo|Tokio|Tokyo|Tóquio|Токио|Токіо|Τόκιο|東京|도쿄|东京|東京",
             also: "Tokyo, 東京都"),
        spot("JP", "Osaka||||||Осака|Осака|Οσάκα|大阪|오사카|大阪|大阪"),
        spot("JP", "Kyoto|||Kioto|Kyoto|Quioto|Киото|Кіото|Κιότο|京都|교토|京都|京都"),
        spot("JP", "Hiroshima||||||Хиросима|Хіросіма|Χιροσίμα|広島|히로시마|广岛|廣島"),
        spot("CN", "Peking|Beijing|Pékin|Pekín|Pechino|Pequim|Пекин|Пекін|Πεκίνο|北京|베이징|北京|北京",
             also: "Beijing"),
        spot("CN", "Shanghai|||Shanghái|Shanghai|Xangai|Шанхай|Шанхай|Σανγκάη|上海|상하이|上海|上海"),
        spot("KR", "Seoul||Séoul|Seúl|Seul|Seul|Сеул|Сеул|Σεούλ|ソウル|서울|首尔|首爾"),
        spot("TH", "Bangkok||||||Бангкок|Бангкок|Μπανγκόκ|バンコク|방콕|曼谷|曼谷"),
        spot("ID", "Jakarta|||Yakarta|Giacarta|Jacarta|Джакарта|Джакарта|Τζακάρτα|ジャカルタ|자카르타|雅加达|雅加達",
             areas: [.asia]),
        spot("PH", "Manila||Manille|Manila|Manila|Manila|Манила|Маніла|Μανίλα|マニラ|마닐라|马尼拉|馬尼拉"),
        spot("VN", "Hanoi||Hanoï|Hanói|Hanoi|Hanói|Ханой|Ханой|Ανόι|ハノイ|하노이|河内|河內"),
        spot("IN", "Mumbai|||Bombay||Mumbai|Мумбаи|Мумбаї|Βομβάη|ムンバイ|뭄바이|孟买|孟買",
             also: "Bombay, Mumbái"),
        spot("IN", "Neu-Delhi|New Delhi|New Delhi|Nueva Delhi|Nuova Delhi|Nova Délhi|Нью-Дели|Нью-Делі|Νέο Δελχί|ニューデリー|뉴델리|新德里|新德里",
             also: "Delhi, Dehli, Дели, Делі, Δελχί, デリー, 델리, 德里"),
        spot("PK", "Karatschi|Karachi|Karachi|Karachi|Karachi|Karachi|Карачи|Карачі|Καράτσι|カラチ|카라치|卡拉奇|卡拉奇"),
        spot("AE", "Dubai||Dubaï|Dubái|Dubai|Dubai|Дубай|Дубай|Ντουμπάι|ドバイ|두바이|迪拜|杜拜"),
        spot("AE", "Abu Dhabi||Abou Dabi|Abu Dabi|Abu Dhabi|Abu Dhabi|Абу-Даби|Абу-Дабі|Άμπου Ντάμπι|アブダビ|아부다비|阿布扎比|阿布達比",
             also: "Abu-Dhabi"),
        spot("QA", "Doha||||||Доха|Доха|Ντόχα|ドーハ|도하|多哈|多哈"),
        spot("SA", "Riad|Riyadh|Riyad|Riad|Riad|Riad|Эр-Рияд|Ер-Ріяд|Ριάντ|リヤド|리야드|利雅得|利雅得",
             also: "Riyadh, Riyad, Рияд, Ріяд"),
        spot("SA", "Mekka|~Mecca|La Mecque|La Meca|La Mecca|Meca|Мекка|Мекка|Μέκκα|メッカ|~메카|麦加|麥加"),
        spot("IR", "Teheran|Tehran|Téhéran|Teherán|Teheran|Teerã|Тегеран|Тегеран|Τεχεράνη|テヘラン|테헤란|德黑兰|德黑蘭",
             also: "Tehran"),
        spot("IQ", "Bagdad|Baghdad|Bagdad|Bagdad|Baghdad|Bagdá|Багдад|Багдад|Βαγδάτη|バグダッド|바그다드|巴格达|巴格達"),
        spot("IL", "Tel Aviv||||||Тель-Авив|Тель-Авів|Τελ Αβίβ|テルアビブ|텔아비브|特拉维夫|特拉維夫",
             also: "Tel-Aviv"),
        spot("TW", "Taipeh|Taipei|Taipei|Taipéi|Taipei|Taipé|Тайбэй|Тайбей|Ταϊπέι|台北|타이베이|台北|台北",
             also: "Taipei, 臺北"),
        spot("NP", "Kathmandu|||Katmandú|Katmandu|Katmandu|Катманду|Катманду|Κατμαντού|カトマンズ|카트만두|加德满都|加德滿都"),
        spot("AF", "Kabul||Kaboul|Kabul|Kabul|Cabul|Кабул|Кабул|Καμπούλ|カブール|카불|喀布尔|喀布爾"),
        spot("MY", "Kuala Lumpur||||||Куала-Лумпур|Куала-Лумпур|Κουάλα Λουμπούρ|クアラルンプール|쿠알라룸푸르|吉隆坡|吉隆坡"),
        spot("KZ", "Almaty||||||Алматы|Алмати|Αλμάτι|アルマトイ|알마티|阿拉木图|阿拉木圖",
             also: "Alma-Ata, Алма-Ата", areas: [.asia]),
        spot("MN", "Ulaanbaatar|||Ulán Bator|Ulan Bator|Ulan Bator|Улан-Батор|Улан-Батор|Ουλάν Μπατόρ|ウランバートル|울란바토르|乌兰巴托|烏蘭巴托",
             also: "Ulan Bator, Ulan-Bator, Oulan-Bator"),

        // Cities in Africa.
        spot("EG", "Kairo|Cairo|le^Caire|El Cairo|Il Cairo|o^Cairo|Каир|Каїр|Κάιρο|カイロ|카이로|开罗|開羅",
             also: "Cairo", areas: [.africa]),
        spot("KE", "Nairobi|||||Nairóbi|Найроби|Найробі|Ναϊρόμπι|ナイロビ|나이로비|内罗毕|內羅畢"),
        spot("ZA", "Kapstadt|Cape Town|Le Cap|Ciudad del Cabo|Città del Capo|Cidade do Cabo|Кейптаун|Кейптаун|Κέιπ Τάουν|ケープタウン|케이프타운|开普敦|開普敦"),
        spot("ZA", "Johannesburg|||||Joanesburgo|Йоханнесбург|Йоганнесбург|Γιοχάνεσμπουργκ|ヨハネスブルグ|요하네스버그|约翰内斯堡|約翰內斯堡"),
        spot("MA", "Casablanca||||||Касабланка|Касабланка|Καζαμπλάνκα|カサブランカ|카사블랑카|卡萨布兰卡|卡薩布蘭卡"),
        spot("MA", "Marrakesch|Marrakesh|Marrakech|Marrakech|Marrakech|Marrakech|Марракеш|Марракеш|Μαρακές|マラケシュ|마라케시|马拉喀什|馬拉喀什",
             also: "Marrakech, Marrakesh"),
        spot("ET", "Addis Abeba|Addis Ababa|Addis-Abeba|Adís Abeba|Addis Abeba|Adis Abeba|Аддис-Абеба|Аддис-Абеба|Αντίς Αμπέμπα|アディスアベバ|아디스아바바|亚的斯亚贝巴|亞的斯亞貝巴"),
        spot("SN", "Dakar|||||Dacar|Дакар|Дакар|Ντακάρ|ダカール|다카르|达喀尔|達喀爾"),
        spot("GH", "Accra|||Acra|Accra|Acra|Аккра|Аккра|~Άκρα|アクラ|아크라|阿克拉|阿克拉"),
        spot("CD", "Kinshasa|||Kinsasa|Kinshasa|Kinshasa|Киншаса|Кіншаса|Κινσάσα|キンシャサ|킨샤사|金沙萨|金沙薩"),
        spot("DZ", "Algier|Algiers|Alger|Argel|Algeri|Argel|~Алжир|~Алжир|Αλγέρι|アルジェ|알제|阿尔及尔|阿爾及爾"),
        spot("TN", "Tunis|||~Túnez|Tunisi|Túnis|~Тунис|~Туніс|Τύνιδα|チュニス|튀니스|~突尼斯|~突尼斯"),
        spot("TZ", "Daressalam|Dar es Salaam|Dar es Salaam|Dar es-Salam|Dar es Salaam|Dar es Salaam|Дар-эс-Салам|Дар-ес-Салам|Νταρ ες Σαλάμ|ダルエスサラーム|다르에스살람|达累斯萨拉姆|達累斯薩拉姆",
             also: "Dar es Salaam, Dar-es-Salaam"),
        spot("AO", "Luanda||||||Луанда|Луанда|Λουάντα|ルアンダ|루안다|罗安达|羅安達"),
        spot("ML", "Timbuktu|Timbuktu|Tombouctou|Tombuctú|Timbuctù|Tombuctu|Тимбукту|Тімбукту|Τιμπουκτού|トンブクトゥ|팀북투|廷巴克图|廷巴克圖"),

        // Cities in North America.
        spot("US", "New York|||Nueva York||Nova York|Нью-Йорк|Нью-Йорк|Νέα Υόρκη|ニューヨーク|뉴욕|纽约|紐約",
             also: "New York City, NYC, Nova Iorque"),
        spot("US", "Los Angeles|||Los Ángeles||Los Angeles|Лос-Анджелес|Лос-Анджелес|Λος Άντζελες|ロサンゼルス|로스앤젤레스|洛杉矶|洛杉磯",
             also: "ロサンジェルス"),
        spot("US", "Chicago||||||Чикаго|Чикаго|Σικάγο|シカゴ|시카고|芝加哥|芝加哥"),
        // Several towns in Latin America are called San Francisco.
        spot("US", "San Francisco|||||~São Francisco|Сан-Франциско|Сан-Франциско|Σαν Φρανσίσκο|サンフランシスコ|샌프란시스코|旧金山|三藩市",
             also: "舊金山", accept: [.southAmerica]),
        // And there is a Boston in England.
        spot("US", "Boston||||||Бостон|Бостон|Βοστώνη|ボストン|보스턴|波士顿|波士頓", accept: [.europe]),
        spot("US", "Miami||||||Майами|Маямі|Μαϊάμι|マイアミ|마이애미|迈阿密|邁阿密"),
        spot("US", "Las Vegas||||||Лас-Вегас|Лас-Вегас|Λας Βέγκας|ラスベガス|라스베이거스|拉斯维加斯|拉斯維加斯"),
        spot("US", "Seattle||||||Сиэтл|Сієтл|Σιάτλ|シアトル|시애틀|西雅图|西雅圖"),
        // Memphis was also the capital of ancient Egypt.
        spot("US", "Memphis|||||Mênfis|Мемфис|Мемфіс|Μέμφις|メンフィス|멤피스|孟菲斯|孟菲斯", accept: [.africa]),
        spot("US", "Menlo Park||||||Менло-Парк|Менло-Парк|Μένλο Παρκ|メンローパーク|멘로파크|门洛帕克|門洛帕克"),
        spot("US", "Cupertino||||||Купертино|Купертіно|Κουπερτίνο|クパチーノ|쿠퍼티노|库比蒂诺|庫比蒂諾"),
        spot("US", "Houston||||||Хьюстон|Хʼюстон|Χιούστον|ヒューストン|휴스턴|休斯敦|侯斯頓"),
        spot("US", "New Orleans||la^Nouvelle-Orléans|Nueva Orleans|New Orleans|Nova Orleans|Новый Орлеан|Новий Орлеан|Νέα Ορλεάνη|ニューオーリンズ|뉴올리언스|新奥尔良|新奧爾良",
             also: "Nouvelle-Orléans"),
        spot("US", "Philadelphia|||Filadelfia|Filadelfia|Filadélfia|Филадельфия|Філадельфія|Φιλαδέλφεια|フィラデルフィア|필라델피아|费城|費城"),
        spot("US", "Atlanta||||||Атланта|Атланта|Ατλάντα|アトランタ|애틀랜타|亚特兰大|亞特蘭大"),
        spot("CA", "Toronto||||||Торонто|Торонто|Τορόντο|トロント|토론토|多伦多|多倫多"),
        spot("CA", "Vancouver||||||Ванкувер|Ванкувер|Βανκούβερ|バンクーバー|밴쿠버|温哥华|溫哥華"),
        spot("CA", "Montreal||Montréal|Montreal|Montréal|Montreal|Монреаль|Монреаль|Μόντρεαλ|モントリオール|몬트리올|蒙特利尔|蒙特利爾",
             also: "Montréal"),
        spot("CA", "Ottawa||||||Оттава|Оттава|Οτάβα|オタワ|오타와|渥太华|渥太華"),
        spot("MX", "Mexiko-Stadt|Mexico City|Mexico|Ciudad de México|Città del Messico|Cidade do México|Мехико|Мехіко|Πόλη του Μεξικού|メキシコシティ|멕시코시티|墨西哥城|墨西哥城"),
        spot("MX", "Cancún|Cancun|Cancún|Cancún|Cancún|Cancún|Канкун|Канкун|Κανκούν|カンクン|칸쿤|坎昆|坎昆"),
        spot("CU", "Havanna|Havana|la^Havane|La Habana|L'Avana|Havana|Гавана|Гавана|Αβάνα|ハバナ|아바나|哈瓦那|夏灣拿",
             also: "Habana, Havane"),

        // Cities in South America.
        spot("BR", "Rio de Janeiro|||Río de Janeiro|||Рио-де-Жанейро|Ріо-де-Жанейро|Ρίο ντε Τζανέιρο|リオデジャネイロ|리우데자네이루|里约热内卢|里約熱內盧"),
        spot("BR", "São Paulo||||~San Paolo||Сан-Паулу|Сан-Паулу|Σάο Πάολο|サンパウロ|상파울루|~圣保罗|~聖保羅",
             also: "Sao Paulo"),
        spot("BR", "Brasília|Brasília|Brasilia|Brasilia|Brasilia|Brasília|Бразилиа|Бразиліа|Μπραζίλια|ブラジリア|브라질리아|巴西利亚|巴西利亞"),
        spot("AR", "Buenos Aires||||||Буэнос-Айрес|Буенос-Айрес|Μπουένος Άιρες|ブエノスアイレス|부에노스아이레스|布宜诺斯艾利斯|布宜諾斯艾利斯"),
        spot("PE", "Lima||||||Лима|Ліма|Λίμα|リマ|리마|利马|利馬"),
        spot("CO", "Bogotá|Bogotá|Bogota|Bogotá|Bogotà|Bogotá|Богота|Богота|Μπογκοτά|ボゴタ|보고타|波哥大|波哥大"),
        spot("CO", "Medellín||||||Медельин|Медельїн|Μεντεγίν|メデジン|메데인|麦德林|麥德林"),
        spot("VE", "Caracas||||||Каракас|Каракас|Καράκας|カラカス|카라카스|加拉加斯|加拉加斯"),
        spot("EC", "Quito||||||Кито|Кіто|Κίτο|キト|키토|基多|基多"),
        spot("UY", "Montevideo|||||Montevidéu|Монтевидео|Монтевідео|Μοντεβιδέο|モンテビデオ|몬테비데오|蒙得维的亚|蒙得維的亞"),
        // Santiago alone is also Santiago de Compostela, and 圣地亚哥 is San Diego.
        spot("CL", "Santiago de Chile|Santiago de Chile|Santiago du Chili|Santiago de Chile|Santiago del Cile|Santiago do Chile|~Сантьяго|~Сантьяго|~Σαντιάγο|~サンティアゴ|~산티아고|~圣地亚哥|~聖地牙哥"),
        // La Paz is also the capital of Baja California Sur.
        spot("BO", "La Paz||||||Ла-Пас|Ла-Пас|Λα Παζ|ラパス|라파스|拉巴斯|拉巴斯", accept: [.northAmerica]),

        // Cities in Oceania.
        spot("AU", "Sydney||||||Сидней|Сідней|Σίδνεϊ|シドニー|시드니|悉尼|悉尼"),
        spot("AU", "Melbourne||||||Мельбурн|Мельбурн|Μελβούρνη|メルボルン|멜버른|墨尔本|墨爾本"),
        spot("AU", "Brisbane||||||Брисбен|Брисбен|Μπρισμπέιν|ブリスベン|브리즈번|布里斯班|布里斯本"),
        spot("AU", "Canberra|||||Camberra|Канберра|Канберра|Καμπέρα|キャンベラ|캔버라|堪培拉|坎培拉"),
        // Outside Latin script, Auckland is spelled like Oakland.
        spot("NZ", "Auckland||||||~Окленд|~Окленд|Ώκλαντ|~オークランド|~오클랜드|~奥克兰|~奧克蘭"),
    ]

    // MARK: - Continents

    /// The words for the continents, as texts write them, in every case
    /// Russian and Ukrainian put them in.
    static let areaWords: [(Area, String)] = [
        (.europe, """
            Europa, Europe, Европа, Европе, Европы, Европу, Европой, Європа, Європі, Європи, Європу, Європою, \
            Ευρώπη, Ευρώπης, ヨーロッパ, 欧州, 歐州, 유럽, 欧洲, 歐洲, \
            Westeuropa, Osteuropa, Nordeuropa, Südeuropa, Mitteleuropa, Südosteuropa, Zentraleuropa
            """),
        (.asia, """
            Asien, Asia, Asie, Ásia, Азия, Азии, Азию, Азией, Азія, Азії, Азію, Азією, Ασία, Ασίας, \
            アジア, 아시아, 亚洲, 亞洲, Ostasien, Südostasien, Südasien, Westasien, Zentralasien, Vorderasien, Kleinasien
            """),
        (.africa, """
            Afrika, Africa, Afrique, África, Африка, Африке, Африки, Африку, Африкой, Африці, Африкою, \
            Αφρική, Αφρικής, アフリカ, アフリカ大陸, 아프리카, 非洲, Nordafrika, Westafrika, Ostafrika, Zentralafrika
            """),
        (.northAmerica, """
            Nordamerika, Nord-Amerika, North America, Amérique du Nord, América del Norte, Norteamérica, \
            Nord America, Nordamerica, America del Nord, America settentrionale, América do Norte, \
            Северная Америка, Северной Америке, Северной Америки, Северную Америку, Северной Америкой, \
            Північна Америка, Північній Америці, Північної Америки, Північну Америку, Північною Америкою, \
            Βόρεια Αμερική, Βόρειας Αμερικής, 北アメリカ, 北アメリカ大陸, 北米, 북아메리카, 북미, 北美洲, 北美
            """),
        (.southAmerica, """
            Südamerika, Süd-Amerika, South America, Amérique du Sud, América del Sur, Sudamérica, Suramérica, \
            Sud America, America del Sud, America meridionale, América do Sul, \
            Южная Америка, Южной Америке, Южной Америки, Южную Америку, Южной Америкой, \
            Південна Америка, Південній Америці, Південної Америки, Південну Америку, Південною Америкою, \
            Νότια Αμερική, Νότιας Αμερικής, 南アメリカ, 南アメリカ大陸, 南米, 남아메리카, 남미, 南美洲, 南美
            """),
        (.oceania, """
            Ozeanien, Oceania, Océanie, Oceanía, Океания, Океании, Океанию, Океанія, Океанії, Океанію, \
            Ωκεανία, Ωκεανίας, オセアニア, 오세아니아, 大洋洲, Australien und Ozeanien, Australien/Ozeanien, \
            Australia and Oceania, Australia/Oceania, Australia y Oceanía, Australie et Océanie, \
            Австралия и Океания, Австралии и Океании, Австралія та Океанія, Австралії та Океанії, \
            オーストラリア大陸, 오스트레일리아 대륙
            """),
        (.antarctica, """
            Antarktis, Antarktika, Antarctica, Antarctique, Antártida, Antártica, Antartide, \
            Антарктида, Антарктиде, Антарктиды, Антарктика, Антарктиці, Антарктиді, Антарктиди, \
            Ανταρκτική, Ανταρκτικής, Ανταρκτίδα, 南極大陸, 南極, 남극 대륙, 남극대륙, 남극, 南极洲, 南極洲, 南极
            """),
        (.america, """
            Amerika, America, Amérique, América, Америка, Америке, Америки, Америку, Америкой, Америці, \
            Америкою, Αμερική, Αμερικής, アメリカ大陸, 아메리카, 아메리카 대륙, 美洲, \
            Americas, Amerikas, Amériques, Américas, Americhe
            """),
    ]

    /// Names that contain a continent's or a country's name but are
    /// neither: a sentence with one of them is not checked. "Latin America"
    /// is not one continent, New Guinea is not Guinea, New South Wales and
    /// New England are not in Britain.
    static let blockerWords = """
        Lateinamerika, Mittelamerika, Zentralamerika, Latin America, Central America, Middle America, \
        Amérique latine, Amérique centrale, América Latina, Latinoamérica, Hispanoamérica, Iberoamérica, \
        América Central, Centroamérica, America centrale, Centroamerica, \
        Латинская Америка, Латинской Америке, Латинской Америки, Центральная Америка, Центральной Америке, \
        Центральной Америки, Латинська Америка, Латинській Америці, Латинської Америки, Центральна Америка, \
        Центральній Америці, Центральної Америки, Λατινική Αμερική, Λατινικής Αμερικής, Κεντρική Αμερική, \
        Κεντρικής Αμερικής, ラテンアメリカ, 中南米, 中米, 中央アメリカ, 라틴아메리카, 라틴 아메리카, 중앙아메리카, \
        중미, 拉丁美洲, 拉美, 中美洲, \
        New Guinea, Nouvelle-Guinée, Nueva Guinea, Nuova Guinea, Nova Guiné, Новая Гвинея, Новой Гвинее, \
        Нова Гвінея, Новій Гвінеї, Νέα Γουινέα, ニューギニア, 뉴기니, 新几内亚, 新幾內亞, 新畿內亞, \
        New Mexico, Nouveau-Mexique, Nuevo México, Nuovo Messico, Novo México, Нью-Мексико, Нью-Мексіко, \
        Νέο Μεξικό, ニューメキシコ, 뉴멕시코, 新墨西哥, \
        New South Wales, Nouvelle-Galles du Sud, Nueva Gales del Sur, Nuovo Galles del Sud, Nova Gales do Sul, \
        Новый Южный Уэльс, Новий Південний Уельс, Νέα Νότια Ουαλία, ニューサウスウェールズ, 뉴사우스웨일스, \
        新南威尔士, 新南威爾士, \
        New England, Nouvelle-Angleterre, Nueva Inglaterra, Nuova Inghilterra, Nova Inglaterra, Новая Англия, \
        Нова Англія, Νέα Αγγλία, ニューイングランド, 뉴잉글랜드, 新英格兰, 新英格蘭, \
        Rhode Island, Long Island, Guinea pig, Guinea pigs
        """

    /// Korean endings that may follow a name ("마요르카는", "유럽에").
    static let koreanParticles: Set<String> = [
        "은", "는", "이", "가", "을", "를", "에", "에서", "에는", "에서는", "의", "로", "으로", "와", "과", "도",
        "만", "까지", "부터", "이다", "입니다", "인가요", "이에요", "예요", "에요", "이야", "야", "에도", "와는",
    ]

    /// Characters after a Chinese or Japanese name that make it something
    /// else: 日本語 is a language, 中国人 a person, 印度洋 an ocean.
    static let hanSuffixes: Set<Character> = [
        "語", "语", "人", "系", "風", "风", "式", "製", "制", "産", "产", "料", "菜", "軍", "军", "隊", "队",
        "洋", "籍", "裔", "文", "字", "航", "銀", "银", "史", "政", "党", "黨", "帝", "王",
    ]
}
