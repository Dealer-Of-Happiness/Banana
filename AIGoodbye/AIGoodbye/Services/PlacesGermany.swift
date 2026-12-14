//
//  PlacesGermany.swift
//  AIGoodbye
//
//  The Bundesland of every German town and of every Austrian town, for
//  `Places`.
//
//  Asked "Wo ist Emmerich am Rhein?", the smallest model answered
//  "Emmerich liegt im Bundesland Baden-Württemberg, Deutschland." (it is in
//  Nordrhein-Westfalen), and asked again "Ist Emmerich am Rhein nicht in
//  Nordrhein Westfalen?", it made the town a part of Düsseldorf and said it
//  does not belong to Nordrhein-Westfalen. Which Land a town is in does not
//  change, so the app answers that itself and marks an answer that puts a
//  town in the wrong one.
//
//  The towns are every municipality with town rights: the 2,057 German ones
//  in the German Wikipedia's "Liste der Städte in Deutschland" (as of
//  28 January 2025) and the 205 Austrian ones in its "Liste der Städte in
//  Österreich", by their official names ("Emmerich am Rhein", "Halle
//  (Saale)"). `townHomonyms` and `townsSpelledExactly` come from comparing
//  those names with every German and Austrian municipality in Wikidata
//  (Amtlicher Gemeindeschlüssel, Gemeindekennziffer).
//
//  Swiss cantons are not in the table yet.
//

import Foundation

nonisolated extension Places {

    /// A German or Austrian Land. `names` holds 13 names in the order of
    /// `fieldOrder`, as in a `Spot`; `also` adds other ways a text writes
    /// it, including the Russian and Ukrainian forms after "в" ("в Баварии").
    struct RegionInfo: Sendable {
        let code: String
        let names: String
        let also: String

        /// "DE" for "DE-NW".
        var country: String { String(code.prefix(2)) }
    }

    static let regionInfos: [RegionInfo] = [
        RegionInfo(code: "DE-BW", names: "Baden-Württemberg|Baden-Württemberg|Bade-Wurtemberg|Baden-Wurtemberg|Baden-Württemberg|Baden-Württemberg|Баден-Вюртемберг|Баден-Вюртемберг|Βάδη-Βυρτεμβέργη|バーデン＝ヴュルテンベルク州|바덴뷔르템베르크주|巴登-符腾堡州|巴登-符騰堡州",
                   also: "Baden-Wuerttemberg, BaWü, Bade-Vurtemberga, Баден-Вюртемберге, Баден-Вюртемберзі, バーデン＝ヴュルテンベルク, バーデン・ヴュルテンベルク州, 바덴뷔르템베르크, 巴登-符腾堡, 巴登符腾堡州"),
        RegionInfo(code: "DE-BY", names: "Bayern|Bavaria|Bavière|Baviera|Baviera|Baviera|Бавария|Баварія|Βαυαρία|バイエルン州|바이에른주|巴伐利亚州|巴伐利亞州",
                   also: "Freistaat Bayern, Баварии, Баварії, バイエルン, 바이에른, 巴伐利亚, 巴伐利亞"),
        RegionInfo(code: "DE-BE", names: "Berlin||||Berlino|Berlim|Берлин|Берлін|Βερολίνο|ベルリン|베를린|柏林|柏林",
                   also: "Берлине, Берліні, ベルリン州, 베를린주"),
        RegionInfo(code: "DE-BB", names: "Brandenburg||Brandebourg|Brandeburgo|Brandeburgo|Brandemburgo|Бранденбург|Бранденбург|Βρανδεμβούργο|ブランデンブルク州|브란덴부르크주|勃兰登堡州|勃蘭登堡州",
                   also: "Бранденбурге, Бранденбурзі, ブランデンブルク, 브란덴부르크, 勃兰登堡, 勃蘭登堡"),
        RegionInfo(code: "DE-HB", names: "Bremen||Brême|Bremen|Brema|Bremen|Бремен|Бремен|Βρέμη|ブレーメン|브레멘|不来梅|不來梅",
                   also: "Freie Hansestadt Bremen, Бремене, Бремені, ブレーメン州, 브레멘주, 不来梅州, 不來梅州"),
        RegionInfo(code: "DE-HH", names: "Hamburg||Hambourg|Hamburgo|Amburgo|Hamburgo|Гамбург|Гамбург|Αμβούργο|ハンブルク|함부르크|汉堡|漢堡",
                   also: "Freie und Hansestadt Hamburg, Гамбурге, Гамбурзі, ハンブルク州, 함부르크주"),
        RegionInfo(code: "DE-HE", names: "Hessen|Hesse|Hesse|Hesse|Assia|Hesse|Гессен|Гессен|Έσση|ヘッセン州|헤센주|黑森州|黑森州",
                   also: "Гессене, Гессені, ヘッセン, 헤센, 黑森"),
        RegionInfo(code: "DE-MV", names: "Mecklenburg-Vorpommern|Mecklenburg-Western Pomerania|Mecklembourg-Poméranie-Occidentale|Mecklemburgo-Pomerania Occidental|Meclemburgo-Pomerania Anteriore|Meclemburgo-Pomerânia Ocidental|Мекленбург-Передняя Померания|Мекленбург-Передня Померанія|Μεκλεμβούργο-Δυτική Πομερανία|メクレンブルク＝フォアポンメルン州|메클렌부르크포어포메른주|梅克伦堡-前波莫瑞州|梅克倫堡-前波莫瑞州",
                   also: "Meck-Pomm, Мекленбурге-Передней Померании, Мекленбурзі-Передній Померанії, メクレンブルク＝フォアポンメルン, 메클렌부르크포어포메른, 梅克伦堡-前波莫瑞"),
        RegionInfo(code: "DE-NI", names: "Niedersachsen|Lower Saxony|Basse-Saxe|Baja Sajonia|Bassa Sassonia|Baixa Saxônia|Нижняя Саксония|Нижня Саксонія|Κάτω Σαξονία|ニーダーザクセン州|니더작센주|下萨克森州|下薩克森州",
                   also: "Baixa Saxónia, Нижней Саксонии, Нижній Саксонії, ニーダーザクセン, 니더작센, 下萨克森, 下薩克森"),
        RegionInfo(code: "DE-NW", names: "Nordrhein-Westfalen|North Rhine-Westphalia|Rhénanie-du-Nord-Westphalie|Renania del Norte-Westfalia|Renania Settentrionale-Vestfalia|Renânia do Norte-Vestfália|Северный Рейн-Вестфалия|Північний Рейн-Вестфалія|Βόρεια Ρηνανία-Βεστφαλία|ノルトライン＝ヴェストファーレン州|노르트라인베스트팔렌주|北莱茵-威斯特法伦州|北萊茵-威斯特法倫州",
                   also: "NRW, Northrhine-Westphalia, Renania del Nord-Westfalia, Северном Рейне-Вестфалии, Північному Рейні-Вестфалії, ノルトライン・ヴェストファーレン州, ノルトライン＝ヴェストファーレン, 노르트라인베스트팔렌, 北莱茵-威斯特法伦, 北威州"),
        RegionInfo(code: "DE-RP", names: "Rheinland-Pfalz|Rhineland-Palatinate|Rhénanie-Palatinat|Renania-Palatinado|Renania-Palatinato|Renânia-Palatinado|Рейнланд-Пфальц|Рейнланд-Пфальц|Ρηνανία-Παλατινάτο|ラインラント＝プファルツ州|라인란트팔츠주|莱茵兰-普法尔茨州|萊茵蘭-普法爾茨州",
                   also: "Рейнланд-Пфальце, Рейнланд-Пфальці, ラインラント＝プファルツ, 라인란트팔츠, 莱茵兰-普法尔茨"),
        RegionInfo(code: "DE-SL", names: "das^Saarland|Saarland|la^Sarre|el^Sarre|Saarland|Sarre|Саар|Саар|Σάαρλαντ|ザールラント州|자를란트주|萨尔州|薩爾州",
                   also: "Саарланд, Сааре, Саарланде, Саарі, Саарланді, ザールラント, 자를란트, 萨尔兰州, 薩爾蘭州"),
        RegionInfo(code: "DE-SN", names: "Sachsen|Saxony|Saxe|Sajonia|Sassonia|Saxônia|Саксония|Саксонія|Σαξονία|ザクセン州|작센주|萨克森州|薩克森州",
                   also: "Freistaat Sachsen, Saxónia, Саксонии, Саксонії, ザクセン, 작센, 萨克森, 薩克森"),
        RegionInfo(code: "DE-ST", names: "Sachsen-Anhalt|Saxony-Anhalt|Saxe-Anhalt|Sajonia-Anhalt|Sassonia-Anhalt|Saxônia-Anhalt|Саксония-Анхальт|Саксонія-Ангальт|Σαξονία-Άνχαλτ|ザクセン＝アンハルト州|작센안할트주|萨克森-安哈尔特州|薩克森-安哈爾特州",
                   also: "Саксонии-Анхальт, Саксонії-Ангальт, ザクセン＝アンハルト, 작센안할트, 萨克森-安哈尔特"),
        RegionInfo(code: "DE-SH", names: "Schleswig-Holstein|Schleswig-Holstein|Schleswig-Holstein|Schleswig-Holstein|Schleswig-Holstein|Schleswig-Holstein|Шлезвиг-Гольштейн|Шлезвіг-Гольштейн|Σλέσβιχ-Χολστάιν|シュレースヴィヒ＝ホルシュタイン州|슐레스비히홀슈타인주|石勒苏益格-荷尔斯泰因州|石勒蘇益格-荷爾斯泰因州",
                   also: "Шлезвиг-Гольштейне, Шлезвіг-Гольштейні, シュレースヴィヒ＝ホルシュタイン, 슐레스비히홀슈타인, 石勒苏益格-荷尔斯泰因"),
        RegionInfo(code: "DE-TH", names: "Thüringen|Thuringia|Thuringe|Turingia|Turingia|Turíngia|Тюрингия|Тюрингія|Θουριγγία|テューリンゲン州|튀링겐주|图林根州|圖林根州",
                   also: "Freistaat Thüringen, Thueringen, Тюрингии, Тюрингії, テューリンゲン, 튀링겐, 图林根, 圖林根"),
        RegionInfo(code: "AT-1", names: "das^Burgenland|Burgenland|Burgenland|Burgenland|Burgenland|Burgenland|Бургенланд|Бургенланд|Μπούργκενλαντ|ブルゲンラント州|부르겐란트주|布尔根兰州|布爾根蘭州",
                   also: "Бургенланде, Бургенланді, ブルゲンラント, 부르겐란트, 布尔根兰"),
        RegionInfo(code: "AT-2", names: "Kärnten|Carinthia|Carinthie|Carintia|Carinzia|Caríntia|Каринтия|Каринтія|Καρινθία|ケルンテン州|케른텐주|克恩顿州|克恩頓州",
                   also: "Kaernten, Каринтии, Каринтії, ケルンテン, 케른텐, 克恩顿"),
        RegionInfo(code: "AT-3", names: "Niederösterreich|Lower Austria|Basse-Autriche|Baja Austria|Bassa Austria|Baixa Áustria|Нижняя Австрия|Нижня Австрія|Κάτω Αυστρία|ニーダーエスターライヒ州|니더외스터라이히주|下奥地利州|下奧地利州",
                   also: "Niederoesterreich, Нижней Австрии, Нижній Австрії, ニーダーエスターライヒ, 니더외스터라이히, 下奥地利"),
        RegionInfo(code: "AT-4", names: "Oberösterreich|Upper Austria|Haute-Autriche|Alta Austria|Alta Austria|Alta Áustria|Верхняя Австрия|Верхня Австрія|Άνω Αυστρία|オーバーエスターライヒ州|오버외스터라이히주|上奥地利州|上奧地利州",
                   also: "Oberoesterreich, Верхней Австрии, Верхній Австрії, オーバーエスターライヒ, 오버외스터라이히, 上奥地利"),
        RegionInfo(code: "AT-5", names: "Salzburg||Salzbourg|Salzburgo|Salisburgo|Salzburgo|Зальцбург|Зальцбург|Σάλτσμπουργκ|ザルツブルク|잘츠부르크|萨尔茨堡|薩爾斯堡",
                   also: "Land Salzburg, Salisburghese, Зальцбурге, Зальцбурзі, ザルツブルク州, 잘츠부르크주, 萨尔茨堡州, 薩爾茨堡"),
        RegionInfo(code: "AT-6", names: "die^Steiermark|Styria|Styrie|Estiria|Stiria|Estíria|Штирия|Штирія|Στυρία|シュタイアーマルク州|슈타이어마르크주|施蒂利亚州|施蒂利亞州",
                   also: "Штирии, Штирії, シュタイアーマルク, 슈타이어마르크, 施蒂利亚"),
        RegionInfo(code: "AT-7", names: "Tirol|Tyrol|Tyrol|Tirol|Tirolo|Tirol|Тироль|Тіроль|Τιρόλο|チロル州|티롤주|蒂罗尔州|蒂羅爾州",
                   also: "Тироле, Тіролі, チロル, 티롤, 蒂罗尔"),
        RegionInfo(code: "AT-8", names: "Vorarlberg||||||Форарльберг|Форарльберг|Φοραρλβέργη|フォアアールベルク州|포어아를베르크주|福拉尔贝格州|福拉爾貝格州",
                   also: "Форарльберге, Форарльберзі, フォアアールベルク, 포어아를베르크, 福拉尔贝格"),
        RegionInfo(code: "AT-9", names: "Wien|Vienna|Vienne|Viena|Vienna|Viena|Вена|Відень|Βιέννη|ウィーン|빈|维也纳|維也納",
                   also: "Вене, Відні"),
    ]

    /// Names that contain a Land's name but are another place: South Tyrol
    /// is in Italy. A sentence with one of them is not checked.
    static let regionBlockers = """
        South Tyrol, Tyrol du Sud, Tirol du Sud, Tirol del Sur, Tirolo del Sud, Tirol do Sul, Южный Тироль, \
        Південний Тироль, Νότιο Τιρόλο, 南チロル, 남티롤, 南蒂罗尔, 南蒂羅爾
        """

    // MARK: - Towns

    /// Big towns with their names in every app language, as `spots`. Their
    /// Land comes from `townLists` by the German name.
    static let townSpots: [Spot] = [
        // "Colonia" is also a department of Uruguay and the word for colony.
        Spot(country: "DE", names: "Köln|Cologne|Cologne|~Colonia|~Colonia|~Colônia|Кёльн|Кельн|Κολωνία|ケルン|쾰른|科隆|科隆",
             also: "Koeln", areas: nil, accept: []),
        Spot(country: "DE", names: "Düsseldorf||||||Дюссельдорф|Дюссельдорф|Ντίσελντορφ|デュッセルドルフ|뒤셀도르프|杜塞尔多夫|杜塞爾多夫",
             also: "Duesseldorf", areas: nil, accept: []),
        Spot(country: "DE", names: "Stuttgart||||Stoccarda||Штутгарт|Штутгарт|Στουτγάρδη|シュトゥットガルト|슈투트가르트|斯图加特|史特加",
             also: "斯圖加特", areas: nil, accept: []),
        Spot(country: "DE", names: "Dresden||Dresde|Dresde|Dresda||Дрезден|Дрезден|Δρέσδη|ドレスデン|드레스덴|德累斯顿|德累斯頓",
             also: "", areas: nil, accept: []),
        Spot(country: "DE", names: "Leipzig||||Lipsia||Лейпциг|Лейпциг|Λειψία|ライプツィヒ|라이프치히|莱比锡|萊比錫",
             also: "", areas: nil, accept: []),
        // There is a Hanover in New Hampshire.
        Spot(country: "DE", names: "Hannover|~Hanover|Hanovre|Hannover|Hannover|Hanôver|Ганновер|Ганновер|Ανόβερο|ハノーファー|하노버|汉诺威|漢諾威",
             also: "", areas: nil, accept: []),
        Spot(country: "DE", names: "Nürnberg|Nuremberg|Nuremberg|Núremberg|Norimberga|Nuremberg|Нюрнберг|Нюрнберг|Νυρεμβέργη|ニュルンベルク|뉘른베르크|纽伦堡|紐倫堡",
             also: "Nuernberg", areas: nil, accept: []),
        Spot(country: "DE", names: "Heidelberg||||||Гейдельберг|Гейдельберг|Χαϊδελβέργη|ハイデルベルク|하이델베르크|海德堡|海德堡",
             also: "", areas: nil, accept: []),
        Spot(country: "AT", names: "Graz||||||Грац|Грац|Γκρατς|グラーツ|그라츠|格拉茨|格拉茨",
             also: "", areas: nil, accept: []),
        Spot(country: "AT", names: "Linz||||||Линц|Лінц|Λιντς|リンツ|린츠|林茨|林茨",
             also: "", areas: nil, accept: []),
        Spot(country: "AT", names: "Innsbruck||||||Инсбрук|Інсбрук|Ίνσμπρουκ|インスブルック|인스브루크|因斯布鲁克|因斯布魯克",
             also: "", areas: nil, accept: []),
    ]

    /// Other ways to write a town's official name.
    static let townAliases: [String: String] = [
        "Wittenberg": "Lutherstadt Wittenberg",
        "Eisleben": "Lutherstadt Eisleben",
        "Hann. Münden": "Hannoversch Münden",
        "Rottenburg a.d.Laaber": "Rottenburg an der Laaber",
        "Bernstadt a. d. Eigen": "Bernstadt auf dem Eigen",
        "Frankfurt (Oder)": "Frankfurt an der Oder",
        "Halle (Saale)": "Halle an der Saale",
        "Lindau (Bodensee)": "Lindau am Bodensee",
        "Waren (Müritz)": "Waren an der Müritz",
        "Mühlhausen/Thüringen": "Mühlhausen in Thüringen",
        "Weißwasser/O.L.": "Weißwasser/Oberlausitz",
        "Zwettl-Niederösterreich": "Zwettl",
        "Hermagor-Pressegger See": "Hermagor",
    ]

    /// Names of towns, or the short forms of their names, that the app
    /// leaves to the model, because a reader may well mean another place:
    /// - another place abroad: Bergen (Norway), Laufen and Cham
    ///   (Switzerland), Tessin (the canton of Ticino in German), Marne (the
    ///   French river), Soest (the Netherlands), Munster (the province of
    ///   Ireland), Nassau (the Bahamas), Seeland (Zealand), Marlow
    ///   (England), Straßburg (Strasbourg), Haag ("Den Haag"), Altdorf
    ///   (Uri), Königsberg (Kaliningrad), Weißenburg (Wissembourg), Freiburg
    ///   (Fribourg), Neuenburg (Neuchâtel), Rheinfelden and Laufenburg
    ///   (Switzerland), Limburg (the Dutch and Belgian provinces), Baden (the
    ///   region, and Baden in Switzerland);
    /// - a bigger place of the same name: Usedom (the island, partly Polish),
    ///   Schleswig (the old duchy, partly Danish), Linden (in Hannover),
    ///   Wilhelmsburg (in Hamburg), St. Johann (in Tirol), Gmünd (Schwäbisch
    ///   Gmünd and two in Austria);
    /// - two towns, of which the one with the plain official name is not the
    ///   one people mean: Naumburg (Saale), Monheim am Rhein, Landsberg am
    ///   Lech, Steinheim, Eisenberg, Erbach, Coswig, Kirchberg;
    /// - an ordinary word: Stein, Burg, Rust, Horn, Vils (a river), and the
    ///   short forms Weil, Waren, Lauf, Zeil, Wetter, Kirchen, Hall, Ried.
    static let townsLeftOut: Set<String> = [
        "Bergen", "Laufen", "Cham", "Tessin", "Marne", "Soest", "Munster", "Nassau", "Seeland", "Marlow",
        "Straßburg", "Haag", "Altdorf", "Königsberg", "Weißenburg", "Freiburg", "Neuenburg", "Rheinfelden",
        "Laufenburg", "Limburg", "Baden", "Usedom", "Schleswig", "Linden", "Wilhelmsburg", "St. Johann", "Gmünd",
        "Naumburg", "Monheim", "Landsberg", "Steinheim", "Eisenberg", "Erbach", "Coswig", "Kirchberg", "Stein",
        "Burg", "Rust", "Horn", "Vils", "Weil", "Waren", "Lauf", "Zeil", "Wetter", "Kirchen", "Hall", "Ried",
    ]

    /// Towns whose names are also ordinary words or first names ("Essen",
    /// "Regen", "Achim"). They count in a question only with a capital and
    /// never in a sentence the app checks: "Achim ist in Asien" is about a
    /// man.
    static let townWords: Set<String> = [
        "Essen", "Hof", "Lage", "Leer", "Norden", "Regen", "Rain", "Haar", "Bogen", "Speicher", "Schlitz", "Senden",
        "Siegen", "Singen", "Langen", "Leimen", "Engen", "Enger", "Erlangen", "Kamen", "Datteln", "Treuen", "Wehr",
        "Werben", "Wissen", "Mengen", "Spalt", "Springe", "Süßen", "Tann", "Forst", "Weiden", "Werder", "Buchen",
        "Brake", "Celle", "Peine", "Stade", "Worms", "Trieben", "Eisenerz", "Achim", "Heide", "Barth", "Roth",
        "Diez", "Melle", "Werther", "Spielberg", "Löhne", "Bünde", "Lohne",
    ]

    // MARK: - From Wikipedia and Wikidata

    /// The official names of the towns by Land, "|" between names.
    static let townLists: [(region: String, names: String)] = [
        // 316
        ("DE-BW", """
            Aach|Aalen|Achern|Adelsheim|Aichtal|Albstadt|Alpirsbach|Altensteig|Asperg|Aulendorf|Backnang|\
            Bad Buchau|Bad Dürrheim|Bad Friedrichshall|Bad Herrenalb|Bad Krozingen|Bad Liebenzell|\
            Bad Mergentheim|Bad Rappenau|Bad Saulgau|Bad Säckingen|Bad Schussenried|Bad Teinach-Zavelstein|\
            Bad Urach|Bad Waldsee|Bad Wildbad|Bad Wimpfen|Bad Wurzach|Baden-Baden|Balingen|Beilstein|Besigheim|\
            Biberach an der Riß|Bietigheim-Bissingen|Blaubeuren|Blaustein|Blumberg|Bonndorf im Schwarzwald|\
            Bopfingen|Boxberg|Böblingen|Bönnigheim|Brackenheim|Bräunlingen|Breisach am Rhein|Bretten|Bruchsal|\
            Buchen (Odenwald)|Burladingen|Bühl|Calw|Crailsheim|Creglingen|Dietenheim|Ditzingen|Donaueschingen|\
            Donzdorf|Dornhan|Dornstetten|Eberbach|Ebersbach an der Fils|Ehingen (Donau)|Eislingen/Fils|\
            Ellwangen (Jagst)|Elzach|Emmendingen|Endingen am Kaiserstuhl|Engen|Eppelheim|Eppingen|Erbach|\
            Esslingen am Neckar|Ettenheim|Ettlingen|Fellbach|Filderstadt|Forchtenberg|Freiberg am Neckar|\
            Freiburg im Breisgau|Freudenberg|Freudenstadt|Fridingen an der Donau|Friedrichshafen|\
            Furtwangen im Schwarzwald|Gaggenau|Gaildorf|Gammertingen|Geisingen|Geislingen|\
            Geislingen an der Steige|Gengenbach|Gerabronn|Gerlingen|Gernsbach|Giengen an der Brenz|Göppingen|\
            Großbottwar|Grünsfeld|Gundelsheim|Güglingen|Haigerloch|Haiterbach|Haslach im Kinzigtal|Hausach|\
            Hayingen|Hechingen|Heidelberg|Heidenheim an der Brenz|Heilbronn|Heimsheim|Heitersheim|Hemsbach|\
            Herbolzheim|Herbrechtingen|Herrenberg|Hettingen|Heubach|Hockenheim|Holzgerlingen|Horb am Neckar|\
            Hornberg|Hüfingen|Ilshofen|Ingelfingen|Isny im Allgäu|Kandern|Karlsruhe|Kehl|Kenzingen|\
            Kirchberg an der Jagst|Kirchheim unter Teck|Knittlingen|Konstanz|Korntal-Münchingen|Kornwestheim|\
            Kraichtal|Krautheim|Kuppenheim|Külsheim|Künzelsau|Ladenburg|Lahr/Schwarzwald|Laichingen|Langenau|\
            Langenburg|Lauchheim|Lauda-Königshofen|Laufenburg (Baden)|Lauffen am Neckar|Laupheim|Lauterstein|\
            Leimen|Leinfelden-Echterdingen|Leingarten|Leonberg|Leutkirch im Allgäu|Lichtenau|Lorch|Löffingen|\
            Lörrach|Löwenstein|Ludwigsburg|Mahlberg|Mannheim|Marbach am Neckar|Markdorf|Markgröningen|\
            Maulbronn|Meersburg|Mengen|Metzingen|Meßkirch|Meßstetten|Mosbach|Möckmühl|Mössingen|Munderkingen|\
            Murrhardt|Mühlacker|Mühlheim an der Donau|Müllheim im Markgräflerland|Münsingen|Nagold|\
            Neckarbischofsheim|Neckargemünd|Neckarsulm|Neresheim|Neubulach|Neudenau|Neuenburg am Rhein|\
            Neuenbürg|Neuenstadt am Kocher|Neuenstein|Neuffen|Niedernhall|Niederstetten|Niederstotzingen|\
            Nürtingen|Oberderdingen|Oberkirch|Oberkochen|Oberndorf am Neckar|Oberriexingen|Ochsenhausen|\
            Offenburg|Oppenau|Osterburken|Ostfildern|Owen|Öhringen|Östringen|Pforzheim|Pfullendorf|Pfullingen|\
            Philippsburg|Plochingen|Radolfzell am Bodensee|Rastatt|Rauenberg|Ravensburg|Ravenstein|\
            Remseck am Neckar|Renchen|Renningen|Reutlingen|Rheinau|Rheinfelden (Baden)|Rheinstetten|Riedlingen|\
            Rosenfeld|Rottenburg am Neckar|Rottweil|Rutesheim|Sachsenheim|Scheer|Schelklingen|Schiltach|\
            Schopfheim|Schorndorf|Schömberg|Schönau|Schönau im Schwarzwald|Schramberg|Schriesheim|Schrozberg|\
            Schwaigern|Schwäbisch Gmünd|Schwäbisch Hall|Schwetzingen|Sigmaringen|Sindelfingen|\
            Singen (Hohentwiel)|Sinsheim|Spaichingen|St. Blasien|St. Georgen im Schwarzwald|\
            Staufen im Breisgau|Steinheim an der Murr|Stockach|Stutensee|Stuttgart|Stühlingen|Sulz am Neckar|\
            Sulzburg|Süßen|Tamm|Tauberbischofsheim|Tengen|Tettnang|Titisee-Neustadt|Todtnau|\
            Triberg im Schwarzwald|Trochtelfingen|Trossingen|Tuttlingen|Tübingen|Uhingen|Ulm|Überlingen|\
            Vaihingen an der Enz|Vellberg|Veringenstadt|Villingen-Schwenningen|Vogtsburg im Kaiserstuhl|\
            Vöhrenbach|Waghäusel|Waiblingen|Waibstadt|Waldenbuch|Waldenburg|Waldkirch|Waldshut-Tiengen|\
            Walldorf|Walldürn|Wangen im Allgäu|Wehr|Weikersheim|Weil am Rhein|Weil der Stadt|\
            Weilheim an der Teck|Weingarten|Weinheim|Weinsberg|Weinstadt|Welzheim|Wendlingen am Neckar|\
            Wernau (Neckar)|Wertheim|Widdern|Wiesensteig|Wiesloch|Wildberg|Winnenden|Wolfach|\
            Zell am Harmersbach|Zell im Wiesental
            """),
        // 318
        ("DE-BY", """
            Abenberg|Abensberg|Aichach|Altdorf bei Nürnberg|Altötting|Alzenau|Amberg|Amorbach|Ansbach|Arnstein|\
            Arzberg|Aschaffenburg|Aub|Auerbach in der Oberpfalz|Augsburg|Bad Aibling|\
            Bad Berneck im Fichtelgebirge|Bad Brückenau|Bad Griesbach im Rottal|Bad Kissingen|\
            Bad Königshofen im Grabfeld|Bad Kötzting|Bad Neustadt an der Saale|Bad Reichenhall|Bad Rodach|\
            Bad Staffelstein|Bad Tölz|Bad Weißenstadt|Bad Windsheim|Bad Wörishofen|Baiersdorf|Bamberg|Baunach|\
            Bayreuth|Bärnau|Beilngries|Berching|Betzenstein|Bischofsheim in der Rhön|Bobingen|Bogen|Buchloe|\
            Burgau|Burgbernheim|Burghausen|Burgkunstadt|Burglengenfeld|Cham|Coburg|Creußen|Dachau|Deggendorf|\
            Dettelbach|Dietfurt an der Altmühl|Dillingen an der Donau|Dingolfing|Dinkelsbühl|Donauwörth|Dorfen|\
            Ebermannstadt|Ebern|Ebersberg|Eggenfelden|Eibelstadt|Eichstätt|Ellingen|Eltmann|Erbendorf|Erding|\
            Erlangen|Erlenbach am Main|Eschenbach in der Oberpfalz|Feuchtwangen|Fladungen|Forchheim|\
            Freilassing|Freising|Freystadt|Freyung|Friedberg|Furth im Wald|Fürstenfeldbruck|Fürth|Füssen|\
            Garching bei München|Gefrees|Geiselhöring|Geisenfeld|Gemünden am Main|Geretsried|Germering|\
            Gerolzhofen|Gersthofen|Goldkronach|Grafenau|Grafenwöhr|Grafing bei München|Gräfenberg|Greding|\
            Gundelfingen an der Donau|Gunzenhausen|Günzburg|Haar|Hallstadt|Hammelburg|Harburg (Schwaben)|\
            Hauzenberg|Haßfurt|Heideck|Heilsbronn|Helmbrechts|Hemau|Herrieden|Hersbruck|Herzogenaurach|\
            Hilpoltstein|Hirschau|Hof|Hofheim in Unterfranken|Hohenberg an der Eger|Hollfeld|\
            Höchstadt an der Aisch|Höchstädt an der Donau|Ichenhausen|Illertissen|Immenstadt im Allgäu|\
            Ingolstadt|Iphofen|Karlstadt|Kaufbeuren|Kelheim|Kemnath|Kempten (Allgäu)|Kirchenlamitz|Kitzingen|\
            Klingenberg am Main|Kolbermoor|Königsberg in Bayern|Königsbrunn|Kronach|Krumbach (Schwaben)|\
            Kulmbach|Kupferberg|Landau an der Isar|Landsberg am Lech|Landshut|Langenzenn|Lauf an der Pegnitz|\
            Laufen|Lauingen (Donau)|Leipheim|Leutershausen|Lichtenberg|Lichtenfels|Lindau (Bodensee)|\
            Lindenberg im Allgäu|Lohr am Main|Ludwigsstadt|Mainbernheim|Mainburg|Marktbreit|Marktheidenfeld|\
            Marktleuthen|Marktoberdorf|Marktredwitz|Marktsteft|Maxhütte-Haidhof|Mellrichstadt|Memmingen|\
            Merkendorf|Miesbach|Miltenberg|Mindelheim|Mitterteich|Monheim|Moosburg an der Isar|Mühldorf am Inn|\
            Münchberg|München|Münnerstadt|Nabburg|Naila|Neu-Ulm|Neuburg an der Donau|Neumarkt in der Oberpfalz|\
            Neumarkt-Sankt Veit|Neunburg vorm Wald|Neuötting|Neusäß|Neustadt am Kulm|Neustadt an der Aisch|\
            Neustadt an der Donau|Neustadt an der Waldnaab|Neustadt bei Coburg|Neutraubling|Nittenau|\
            Nördlingen|Nürnberg|Oberasbach|Obernburg am Main|Oberviechtach|Ochsenfurt|Oettingen in Bayern|\
            Olching|Ornbau|Osterhofen|Ostheim vor der Rhön|Pappenheim|Parsberg|Passau|Pegnitz|Penzberg|\
            Pfaffenhofen an der Ilm|Pfarrkirchen|Pfreimd|Plattling|Pleystein|Pocking|Pottenstein|Pressath|\
            Prichsenstadt|Puchheim|Rain|Regen|Regensburg|Rehau|Riedenburg|Rieneck|Roding|Rosenheim|Roth|\
            Rothenburg ob der Tauber|Rothenfels|Rottenburg a.d.Laaber|Rödental|Röthenbach an der Pegnitz|\
            Röttingen|Rötz|Schauenstein|Scheinfeld|Scheßlitz|Schillingsfürst|Schlüsselfeld|Schnaittenbach|\
            Schongau|Schönsee|Schönwald|Schrobenhausen|Schwabach|Schwabmünchen|Schwandorf|\
            Schwarzenbach am Wald|Schwarzenbach an der Saale|Schweinfurt|Selb|Selbitz|Senden|Seßlach|\
            Simbach am Inn|Sonthofen|Spalt|Stadtbergen|Stadtprozelten|Stadtsteinach|Starnberg|Stein|Straubing|\
            Sulzbach-Rosenberg|Tegernsee|Teublitz|Teuschnitz|Thannhausen|Tirschenreuth|Tittmoning|\
            Töging am Inn|Traunreut|Traunstein|Treuchtlingen|Trostberg|Uffenheim|Unterschleißheim|Velburg|\
            Velden|Viechtach|Vilsbiburg|Vilseck|Vilshofen an der Donau|Vohburg an der Donau|Vohenstrauß|\
            Volkach|Vöhringen|Waischenfeld|Waldershof|Waldkirchen|Waldkraiburg|Waldmünchen|Waldsassen|\
            Wallenfels|Wasserburg am Inn|Wassertrüdingen|Weiden in der Oberpfalz|Weilheim in Oberbayern|\
            Weismain|Weißenburg in Bayern|Weißenhorn|Wemding|Wertingen|Windischeschenbach|Windsbach|\
            Wolframs-Eschenbach|Wolfratshausen|Wörth am Main|Wörth an der Donau|Wunsiedel|Würzburg|\
            Zeil am Main|Zirndorf|Zwiesel
            """),
        // 1
        ("DE-BE", """
            Berlin
            """),
        // 113
        ("DE-BB", """
            Altlandsberg|Angermünde|Bad Belzig|Bad Freienwalde (Oder)|Bad Liebenwerda|Bad Wilsnack|Baruth/Mark|\
            Beelitz|Beeskow|Bernau bei Berlin|Biesenthal|Brandenburg an der Havel|Brück|Brüssow|\
            Buckow (Märkische Schweiz)|Calau|Cottbus|Dahme/Mark|Doberlug-Kirchhain|Döbern|Drebkau|Eberswalde|\
            Eisenhüttenstadt|Elsterwerda|Erkner|Falkenberg/Elster|Falkensee|Finsterwalde|Forst (Lausitz)|\
            Frankfurt (Oder)|Friedland|Friesack|Fürstenberg/Havel|Fürstenwalde/Spree|Gartz (Oder)|Golßen|\
            Gransee|Großräschen|Guben|Havelsee|Hennigsdorf|Herzberg (Elster)|Hohen Neuendorf|Joachimsthal|\
            Jüterbog|Ketzin/Havel|Königs Wusterhausen|Kremmen|Kyritz|Lauchhammer|Lebus|Lenzen (Elbe)|\
            Liebenwalde|Lieberose|Lindow (Mark)|Luckau|Luckenwalde|Ludwigsfelde|Lübben (Spreewald)|\
            Lübbenau/Spreewald|Lychen|Märkisch Buchholz|Meyenburg|Mittenwalde|Mühlberg/Elbe|Müllrose|\
            Müncheberg|Nauen|Neuruppin|Neustadt (Dosse)|Niemegk|Oderberg|Oranienburg|Ortrand|Peitz|Perleberg|\
            Potsdam|Premnitz|Prenzlau|Pritzwalk|Putlitz|Rathenow|Rheinsberg|Rhinow|Ruhland|Schlieben|\
            Schönewalde|Schwarzheide|Schwedt/Oder|Seelow|Senftenberg|Sonnewalde|Spremberg|Storkow (Mark)|\
            Strausberg|Teltow|Templin|Teupitz|Trebbin|Treuenbrietzen|Uebigau-Wahrenbrück|Velten|\
            Vetschau/Spreewald|Welzow|Werder (Havel)|Werneuchen|Wildau|Wittenberge|Wittstock/Dosse|Wriezen|\
            Zehdenick|Ziesar|Zossen
            """),
        // 2
        ("DE-HB", """
            Bremen|Bremerhaven
            """),
        // 1
        ("DE-HH", """
            Hamburg
            """),
        // 191
        ("DE-HE", """
            Allendorf (Lumda)|Alsfeld|Amöneburg|Aßlar|Babenhausen|Bad Arolsen|Bad Camberg|Bad Hersfeld|\
            Bad Homburg vor der Höhe|Bad Karlshafen|Bad König|Bad Nauheim|Bad Orb|Bad Schwalbach|\
            Bad Soden am Taunus|Bad Soden-Salmünster|Bad Sooden-Allendorf|Bad Vilbel|Bad Wildungen|\
            Battenberg (Eder)|Baunatal|Bebra|Bensheim|Biedenkopf|Borken (Hessen)|Braunfels|Breuberg|Bruchköbel|\
            Butzbach|Büdingen|Bürstadt|Darmstadt|Dieburg|Diemelstadt|Dietzenbach|Dillenburg|Dreieich|\
            Eltville am Rhein|Eppstein|Erbach (Odenwald)|Erlensee|Eschborn|Eschwege|Felsberg|Florstadt|\
            Flörsheim am Main|Frankenau|Frankenberg (Eder)|Frankfurt am Main|Friedberg (Hessen)|Friedrichsdorf|\
            Fritzlar|Fulda|Gedern|Geisenheim|Gelnhausen|Gemünden (Wohra)|Gernsheim|Gersfeld (Rhön)|Gießen|\
            Ginsheim-Gustavsburg|Gladenbach|Grebenau|Grebenstein|Griesheim|Groß-Bieberau|Groß-Gerau|\
            Groß-Umstadt|Großalmerode|Grünberg|Gudensberg|Hadamar|Haiger|Hanau|Hattersheim am Main|\
            Hatzfeld (Eder)|Heppenheim (Bergstraße)|Herborn|Herbstein|Heringen (Werra)|Hessisch Lichtenau|\
            Heusenstamm|Hirschhorn (Neckar)|Hochheim am Main|Hofgeismar|Hofheim am Taunus|Homberg (Efze)|\
            Homberg (Ohm)|Hungen|Hünfeld|Idstein|Immenhausen|Karben|Kassel|Kelkheim (Taunus)|Kelsterbach|\
            Kirchhain|Kirtorf|Korbach|Königstein im Taunus|Kronberg im Taunus|Lampertheim|Langen|Langenselbold|\
            Laubach|Lauterbach|Leun|Lich|Lichtenfels|Liebenau|Limburg an der Lahn|Linden|Lindenfels|Lollar|\
            Lorch|Lorsch|Maintal|Marburg|Melsungen|Michelstadt|Mörfelden-Walldorf|Mühlheim am Main|Münzenberg|\
            Naumburg|Neckarsteinach|Neu-Anspach|Neu-Isenburg|Neukirchen|Neustadt (Hessen)|Nidda|Niddatal|\
            Nidderau|Niedenstein|Ober-Ramstadt|Obertshausen|Oberursel (Taunus)|Oberzent|Oestrich-Winkel|\
            Offenbach am Main|Ortenberg|Pfungstadt|Pohlheim|Raunheim|Rauschenberg|Reichelsheim (Wetterau)|\
            Reinheim|Riedstadt|Rodgau|Romrod|Rosbach vor der Höhe|Rosenthal|Rotenburg an der Fulda|Rödermark|\
            Runkel|Rüdesheim am Rhein|Rüsselsheim am Main|Schlitz|Schlüchtern|Schotten|Schwalbach am Taunus|\
            Schwalmstadt|Schwarzenborn|Seligenstadt|Solms|Sontra|Spangenberg|Stadtallendorf|Staufenberg|\
            Steinau an der Straße|Steinbach (Taunus)|Tann (Rhön)|Taunusstein|Trendelburg|Ulrichstein|Usingen|\
            Vellmar|Viernheim|Volkmarsen|Waldeck|Waldkappel|Wanfried|Wächtersbach|Weilburg|Weiterstadt|\
            Wetter (Hessen)|Wetzlar|Wiesbaden|Witzenhausen|Wolfhagen|Zierenberg|Zwingenberg
            """),
        // 84
        ("DE-MV", """
            Altentreptow|Anklam|Bad Doberan|Bad Sülze|Barth|Bergen auf Rügen|Boizenburg/Elbe|Brüel|\
            Burg Stargard|Bützow|Crivitz|Dargun|Dassow|Demmin|Dömitz|Eggesin|Franzburg|Friedland|Gadebusch|\
            Garz/Rügen|Gnoien|Goldberg|Grabow|Greifswald|Grevesmühlen|Grimmen|Güstrow|Gützkow|Hagenow|Jarmen|\
            Klütz|Krakow am See|Kröpelin|Kühlungsborn|Laage|Lassan|Loitz|Ludwigslust|Lübtheen|Lübz|Malchin|\
            Malchow|Marlow|Mirow|Neubrandenburg|Neubukow|Neukalen|Neukloster|Neustadt-Glewe|Neustrelitz|\
            Parchim|Pasewalk|Penkun|Penzlin|Plau am See|Putbus|Rehna|Rerik|Ribnitz-Damgarten|Richtenberg|\
            Rostock|Röbel/Müritz|Sassnitz|Schönberg|Schwaan|Schwerin|Stavenhagen|Sternberg|Stralsund|\
            Strasburg (Uckermark)|Tessin|Teterow|Torgelow|Tribsees|Ueckermünde|Usedom|Waren (Müritz)|Warin|\
            Wesenberg|Wismar|Wittenburg|Woldegk|Wolgast|Zarrentin am Schaalsee
            """),
        // 159
        ("DE-NI", """
            Achim|Alfeld (Leine)|Aurich|Bad Bentheim|Bad Bevensen|Bad Fallingbostel|Bad Gandersheim|\
            Bad Harzburg|Bad Iburg|Bad Lauterberg im Harz|Bad Münder am Deister|Bad Nenndorf|Bad Pyrmont|\
            Bad Sachsa|Bad Salzdetfurth|Barsinghausen|Bassum|Bergen|Bersenbrück|Bleckede|Bockenem|Bodenwerder|\
            Borkum|Brake (Unterweser)|Bramsche|Braunlage|Braunschweig|Bremervörde|Buchholz in der Nordheide|\
            Burgdorf|Burgwedel|Buxtehude|Bückeburg|Celle|Clausthal-Zellerfeld|Cloppenburg|Cuxhaven|Damme|\
            Dannenberg (Elbe)|Dassel|Delmenhorst|Diepholz|Dinklage|Dissen am Teutoburger Wald|Dransfeld|\
            Duderstadt|Einbeck|Elsfleth|Elze|Emden|Eschershausen|Esens|Freren|Friesoythe|Fürstenau|Garbsen|\
            Geestland|Gehrden|Georgsmarienhütte|Gifhorn|Goslar|Göttingen|Gronau (Leine)|Hameln|Hann. Münden|\
            Hannover|Hardegsen|Haren (Ems)|Haselünne|Helmstedt|Hemmingen|Hemmoor|Herzberg am Harz|\
            Hessisch Oldendorf|Hildesheim|Hitzacker (Elbe)|Holzminden|Hoya|Jever|Königslutter am Elm|Laatzen|\
            Langelsheim|Langenhagen|Leer (Ostfriesland)|Lehrte|Lingen (Ems)|Lohne (Oldenburg)|Löningen|\
            Lüchow (Wendland)|Lüneburg|Melle|Meppen|Moringen|Munster|Neuenhaus|Neustadt am Rübenberge|\
            Nienburg/Weser|Norden|Nordenham|Norderney|Nordhorn|Northeim|Obernkirchen|Oldenburg (Oldb)|\
            Osnabrück|Osterholz-Scharmbeck|Osterode am Harz|Otterndorf|Papenburg|Pattensen|Peine|Quakenbrück|\
            Rehburg-Loccum|Rethem (Aller)|Rinteln|Rodenberg|Ronnenberg|Rotenburg (Wümme)|Sachsenhagen|\
            Salzgitter|Sarstedt|Schnackenburg|Schneverdingen|Schortens|Schöningen|Schöppenstedt|Schüttorf|\
            Seelze|Seesen|Sehnde|Soltau|Springe|Stade|Stadthagen|Stadtoldendorf|Sulingen|Syke|Twistringen|\
            Uelzen|Uslar|Varel|Vechta|Verden (Aller)|Visselhövede|Walsrode|Weener|Werlte|Westerstede|Wiesmoor|\
            Wildeshausen|Wilhelmshaven|Winsen (Luhe)|Wittingen|Wittmund|Wolfenbüttel|Wolfsburg|Wunstorf|\
            Wustrow (Wendland)|Zeven
            """),
        // 272
        ("DE-NW", """
            Aachen|Ahaus|Ahlen|Alsdorf|Altena|Arnsberg|Attendorn|Bad Berleburg|Bad Driburg|Bad Honnef|\
            Bad Laasphe|Bad Lippspringe|Bad Münstereifel|Bad Oeynhausen|Bad Salzuflen|Bad Wünnenberg|\
            Baesweiler|Balve|Barntrup|Beckum|Bedburg|Bergheim|Bergisch Gladbach|Bergkamen|Bergneustadt|\
            Beverungen|Bielefeld|Billerbeck|Blomberg|Bocholt|Bochum|Bonn|Borgentreich|Borgholzhausen|Borken|\
            Bornheim|Bottrop|Brakel|Breckerfeld|Brilon|Brühl|Burscheid|Bünde|Büren|Castrop-Rauxel|Coesfeld|\
            Datteln|Delbrück|Detmold|Dinslaken|Dormagen|Dorsten|Dortmund|Drensteinfurt|Drolshagen|Duisburg|\
            Dülmen|Düren|Düsseldorf|Elsdorf|Emmerich am Rhein|Emsdetten|Enger|Ennepetal|Ennigerloh|Erftstadt|\
            Erkelenz|Erkrath|Erwitte|Eschweiler|Espelkamp|Essen|Euskirchen|Frechen|Freudenberg|\
            Fröndenberg/Ruhr|Geilenkirchen|Geldern|Gelsenkirchen|Gescher|Geseke|Gevelsberg|Gladbeck|Goch|\
            Greven|Grevenbroich|Gronau (Westf.)|Gummersbach|Gütersloh|Haan|Hagen|Halle (Westf.)|Hallenberg|\
            Haltern am See|Halver|Hamm|Hamminkeln|Harsewinkel|Hattingen|Heiligenhaus|Heimbach|Heinsberg|Hemer|\
            Hennef (Sieg)|Herdecke|Herford|Herne|Herten|Herzogenrath|Hilchenbach|Hilden|Horn-Bad Meinberg|\
            Horstmar|Hörstel|Höxter|Hückelhoven|Hückeswagen|Hürth|Ibbenbüren|Iserlohn|Isselburg|Jüchen|Jülich|\
            Kaarst|Kalkar|Kamen|Kamp-Lintfort|Kempen|Kerpen|Kevelaer|Kierspe|Kleve|Korschenbroich|Köln|\
            Königswinter|Krefeld|Kreuztal|Lage|Langenfeld (Rheinland)|Leichlingen (Rheinland)|Lemgo|Lengerich|\
            Lennestadt|Leverkusen|Lichtenau|Linnich|Lippstadt|Lohmar|Löhne|Lübbecke|Lüdenscheid|Lüdinghausen|\
            Lügde|Lünen|Marienmünster|Marl|Marsberg|Mechernich|Meckenheim|Medebach|Meerbusch|Meinerzhagen|\
            Menden (Sauerland)|Meschede|Mettmann|Minden|Moers|Monheim am Rhein|Monschau|Mönchengladbach|\
            Mülheim an der Ruhr|Münster|Netphen|Nettetal|Neuenrade|Neukirchen-Vluyn|Neuss|Nideggen|\
            Niederkassel|Nieheim|Oberhausen|Ochtrup|Oelde|Oer-Erkenschwick|Oerlinghausen|Olfen|Olpe|Olsberg|\
            Overath|Paderborn|Petershagen|Plettenberg|Porta Westfalica|Preußisch Oldendorf|Pulheim|\
            Radevormwald|Rahden|Ratingen|Recklinghausen|Rees|Remscheid|Rheda-Wiedenbrück|Rhede|Rheinbach|\
            Rheinberg|Rheine|Rietberg|Rösrath|Rüthen|Salzkotten|Sankt Augustin|Sassenberg|\
            Schieder-Schwalenberg|Schleiden|Schloß Holte-Stukenbrock|Schmallenberg|Schwelm|Schwerte|Selm|\
            Sendenhorst|Siegburg|Siegen|Soest|Solingen|Spenge|Sprockhövel|Stadtlohn|Steinfurt|Steinheim|\
            Stolberg (Rheinland)|Straelen|Sundern (Sauerland)|Tecklenburg|Telgte|Tönisvorst|Troisdorf|Unna|\
            Übach-Palenberg|Velbert|Velen|Verl|Versmold|Viersen|Vlotho|Voerde (Niederrhein)|Vreden|Waldbröl|\
            Waltrop|Warburg|Warendorf|Warstein|Wassenberg|Wegberg|Werdohl|Werl|Wermelskirchen|Werne|\
            Werther (Westf.)|Wesel|Wesseling|Wetter (Ruhr)|Wiehl|Willebadessen|Willich|Winterberg|Wipperfürth|\
            Witten|Wuppertal|Wülfrath|Würselen|Xanten|Zülpich
            """),
        // 130
        ("DE-RP", """
            Adenau|Altenkirchen (Westerwald)|Alzey|Andernach|Annweiler am Trifels|Bacharach|Bad Bergzabern|\
            Bad Breisig|Bad Dürkheim|Bad Ems|Bad Hönningen|Bad Kreuznach|Bad Marienberg (Westerwald)|\
            Bad Neuenahr-Ahrweiler|Bad Sobernheim|Baumholder|Bendorf|Bernkastel-Kues|Betzdorf|Bingen am Rhein|\
            Birkenfeld|Bitburg|Boppard|Braubach|Cochem|Daaden|Dahn|Daun|Deidesheim|Dierdorf|Diez|Edenkoben|\
            Eisenberg (Pfalz)|Emmelshausen|Frankenthal (Pfalz)|Freinsheim|Gau-Algesheim|Germersheim|Gerolstein|\
            Grünstadt|Hachenburg|Hagenbach|Herdorf|Hermeskeil|Hillesheim|Hornbach|Höhr-Grenzhausen|\
            Idar-Oberstein|Ingelheim am Rhein|Kaisersesch|Kaiserslautern|Kandel|Kastellaun|Katzenelnbogen|Kaub|\
            Kirchberg (Hunsrück)|Kirchen (Sieg)|Kirchheimbolanden|Kirn|Koblenz|Konz|Kusel|Kyllburg|Lahnstein|\
            Lambrecht (Pfalz)|Landau in der Pfalz|Landstuhl|Lauterecken|Linz am Rhein|Ludwigshafen am Rhein|\
            Mainz|Manderscheid|Mayen|Meisenheim|Mendig|Montabaur|Mülheim-Kärlich|Münstermaifeld|Nassau|\
            Nastätten|Neuerburg|Neustadt an der Weinstraße|Neuwied|Nieder-Olm|Nierstein|Obermoschel|Oberwesel|\
            Oppenheim|Osthofen|Otterberg|Pirmasens|Polch|Prüm|Ramstein-Miesenbach|Ransbach-Baumbach|Remagen|\
            Rennerod|Rheinböllen|Rhens|Rockenhausen|Rodalben|Saarburg|Sankt Goar|Sankt Goarshausen|\
            Schifferstadt|Schweich|Selters (Westerwald)|Simmern/Hunsrück|Sinzig|Speicher|Speyer|Stromberg|\
            Traben-Trarbach|Trier|Ulmen|Unkel|Vallendar|Wachenheim an der Weinstraße|Waldmohr|Weißenthurm|\
            Westerburg|Wirges|Wissen|Wittlich|Wolfstein|Worms|Wörrstadt|Wörth am Rhein|Zell (Mosel)|Zweibrücken
            """),
        // 17
        ("DE-SL", """
            Bexbach|Blieskastel|Dillingen/Saar|Friedrichsthal|Homburg|Lebach|Merzig|Neunkirchen|Ottweiler|\
            Püttlingen|Saarbrücken|Saarlouis|St. Ingbert|St. Wendel|Sulzbach/Saar|Völklingen|Wadern
            """),
        // 169
        ("DE-SN", """
            Adorf/Vogtl.|Altenberg|Annaberg-Buchholz|Aue-Bad Schlema|Auerbach/Vogtl.|Augustusburg|Bad Düben|\
            Bad Elster|Bad Gottleuba-Berggießhübel|Bad Lausick|Bad Muskau|Bad Schandau|Bautzen|\
            Belgern-Schildau|Bernsdorf|Bernstadt a. d. Eigen|Bischofswerda|Borna|Böhlen|Brand-Erbisdorf|\
            Brandis|Burgstädt|Chemnitz|Colditz|Coswig|Crimmitschau|Dahlen|Delitzsch|Dippoldiswalde|Dohna|\
            Dommitzsch|Döbeln|Dresden|Ebersbach-Neugersdorf|Ehrenfriedersdorf|Eibenstock|Eilenburg|Elsterberg|\
            Elstra|Elterlein|Falkenstein/Vogtl.|Flöha|Frankenberg/Sachsen|Frauenstein|Freiberg|Freital|\
            Frohburg|Geithain|Geringswalde|Geyer|Glashütte|Glauchau|Görlitz|Grimma|Groitzsch|Großenhain|\
            Großröhrsdorf|Großschirma|Gröditz|Grünhain-Beierfeld|Hainichen|Hartenstein|Hartha|Heidenau|\
            Herrnhut|Hohenstein-Ernstthal|Hohnstein|Hoyerswerda|Johanngeorgenstadt|Jöhstadt|Kamenz|Kirchberg|\
            Kitzscher|Klingenthal|Königsbrück|Königstein (Sächsische Schweiz)|Lauta|Lauter-Bernsbach|Leipzig|\
            Leisnig|Lengenfeld|Lichtenstein/Sa.|Liebstadt|Limbach-Oberfrohna|Lommatzsch|Löbau|Lößnitz|Lugau|\
            Lunzenau|Marienberg|Markkleeberg|Markneukirchen|Markranstädt|Meerane|Meißen|Mittweida|Mügeln|\
            Naunhof|Netzschkau|Neusalza-Spremberg|Neustadt in Sachsen|Niesky|Nossen|Oberlungwitz|\
            Oberwiesenthal|Oederan|Oelsnitz/Erzgeb.|Oelsnitz/Vogtl.|Olbernhau|Oschatz|Ostritz|Pausa-Mühltroff|\
            Pegau|Penig|Pirna|Plauen|Pockau-Lengefeld|Pulsnitz|Rabenau|Radeberg|Radebeul|Radeburg|\
            Regis-Breitingen|Reichenbach im Vogtland|Reichenbach/O.L.|Riesa|Rochlitz|Rodewisch|Rothenburg/O.L.|\
            Roßwein|Rötha|Sayda|Scheibenberg|Schirgiswalde-Kirschau|Schkeuditz|Schlettau|Schneeberg|\
            Schöneck/Vogtl.|Schwarzenberg/Erzgeb.|Sebnitz|Seifhennersdorf|Stadt Wehlen|Stollberg/Erzgeb.|\
            Stolpen|Strehla|Taucha|Thalheim/Erzgeb.|Tharandt|Thum|Torgau|Trebsen/Mulde|Treuen|Waldenburg|\
            Waldheim|Weißenberg|Weißwasser/O.L.|Werdau|Wildenfels|Wilkau-Haßlau|Wilsdruff|Wilthen|Wittichenau|\
            Wolkenstein|Wurzen|Zittau|Zschopau|Zwenkau|Zwickau|Zwönitz
            """),
        // 104
        ("DE-ST", """
            Aken (Elbe)|Allstedt|Alsleben (Saale)|Annaburg|Arendsee (Altmark)|Arneburg|Arnstein|Aschersleben|\
            Bad Bibra|Bad Dürrenberg|Bad Lauchstädt|Bad Schmiedeberg|Ballenstedt|Barby|Bernburg (Saale)|\
            Bismark (Altmark)|Bitterfeld-Wolfen|Blankenburg (Harz)|Braunsbedra|Burg|Calbe (Saale)|\
            Coswig (Anhalt)|Dessau-Roßlau|Eckartsberga|Egeln|Eisleben|Falkenstein/Harz|Freyburg (Unstrut)|\
            Gardelegen|Genthin|Gerbstedt|Gommern|Gräfenhainichen|Gröningen|Güsten|Halberstadt|Haldensleben|\
            Halle (Saale)|Harzgerode|Havelberg|Hecklingen|Hettstedt|Hohenmölsen|Ilsenburg (Harz)|Jerichow|\
            Jessen (Elster)|Kalbe (Milde)|Kelbra (Kyffhäuser)|Kemberg|Klötze|Könnern|Köthen (Anhalt)|\
            Kroppenstedt|Landsberg|Laucha an der Unstrut|Leuna|Lützen|Magdeburg|Mansfeld|Merseburg|Möckern|\
            Mücheln (Geiseltal)|Naumburg (Saale)|Nebra (Unstrut)|Nienburg (Saale)|Oberharz am Brocken|\
            Oebisfelde-Weferlingen|Oranienbaum-Wörlitz|Oschersleben (Bode)|Osterburg (Altmark)|Osterfeld|\
            Osterwieck|Quedlinburg|Querfurt|Raguhn-Jeßnitz|Salzwedel|Sandau (Elbe)|Sandersdorf-Brehna|\
            Sangerhausen|Schönebeck (Elbe)|Schraplau|Schwanebeck|Seehausen (Altmark)|Seeland|Staßfurt|Stendal|\
            Stößen|Südliches Anhalt|Tangerhütte|Tangermünde|Teuchern|Thale|Wanzleben-Börde|Wegeleben|\
            Weißenfels|Werben (Elbe)|Wernigerode|Wettin-Löbejün|Wittenberg|Wolmirstedt|Zahna-Elster|Zeitz|\
            Zerbst/Anhalt|Zörbig
            """),
        // 63
        ("DE-SH", """
            Ahrensburg|Arnis|Bad Bramstedt|Bad Oldesloe|Bad Schwartau|Bad Segeberg|Bargteheide|Barmstedt|\
            Bredstedt|Brunsbüttel|Büdelsdorf|Eckernförde|Elmshorn|Eutin|Fehmarn|Flensburg|Friedrichstadt|\
            Garding|Geesthacht|Glinde|Glücksburg (Ostsee)|Glückstadt|Heide|Heiligenhafen|Husum|Itzehoe|\
            Kaltenkirchen|Kappeln|Kellinghusen|Kiel|Krempe|Lauenburg/Elbe|Lübeck|Lütjenburg|Marne|Meldorf|\
            Mölln|Neumünster|Neustadt in Holstein|Niebüll|Norderstedt|Nortorf|Oldenburg in Holstein|Pinneberg|\
            Plön|Preetz|Quickborn|Ratzeburg|Reinbek|Reinfeld (Holstein)|Rendsburg|Schenefeld|Schleswig|\
            Schwarzenbek|Schwentinental|Tornesch|Tönning|Uetersen|Wahlstedt|Wedel|Wesselburen|Wilster|\
            Wyk auf Föhr
            """),
        // 117
        ("DE-TH", """
            Altenburg|Amt Creuzburg|An der Schmücke|Apolda|Arnstadt|Artern|Auma-Weidatal|Bad Berka|\
            Bad Blankenburg|Bad Frankenhausen/Kyffhäuser|Bad Köstritz|Bad Langensalza|Bad Liebenstein|\
            Bad Lobenstein|Bad Salzungen|Bad Sulza|Bad Tennstedt|Berga-Wünschendorf|Blankenhain|Bleicherode|\
            Brotterode-Trusetal|Bürgel|Clingen|Dingelstädt|Dornburg-Camburg|Ebeleben|Eisenach|Eisenberg|\
            Eisfeld|Ellrich|Erfurt|Friedrichroda|Gebesee|Gefell|Geisa|Gera|Gotha|Gößnitz|Gräfenthal|Greiz|\
            Greußen|Großbreitenbach|Heilbad Heiligenstadt|Heldburg|Heringen/Helme|Hermsdorf|Hildburghausen|\
            Hirschberg|Hohenleuben|Ilmenau|Jena|Kahla|Kaltennordheim|Kölleda|Königsee|Kranichfeld|Lauscha|\
            Lehesten|Leinefelde-Worbis|Leutenberg|Lucka|Magdala|Meiningen|Meuselwitz|Mühlhausen/Thüringen|\
            Münchenbernsdorf|Neuhaus am Rennweg|Neumark|Neustadt an der Orla|Nordhausen|\
            Nottertal-Heilinger Höhen|Oberhof|Ohrdruf|Orlamünde|Plaue|Pößneck|Ranis|Rastenberg|Ronneburg|\
            Roßleben-Wiehe|Römhild|Rudolstadt|Ruhla|Saalburg-Ebersdorf|Saalfeld/Saale|Schalkau|Schkölen|\
            Schleiz|Schleusingen|Schmalkalden|Schmölln|Schwarzatal|Sondershausen|Sonneberg|Sömmerda|Stadtilm|\
            Stadtroda|Steinach|Steinbach-Hallenberg|Suhl|Tambach-Dietharz|Tanna|Themar|Treffurt|Triptis|\
            Ummerstadt|Vacha|Waltershausen|Wasungen|Weida|Weimar|Weißensee|Werra-Suhl-Tal|Wurzbach|\
            Zella-Mehlis|Zeulenroda-Triebes|Ziegenrück
            """),
        // 13
        ("AT-1", """
            Eisenstadt|Frauenkirchen|Güssing|Jennersdorf|Mattersburg|Neufeld an der Leitha|Neusiedl am See|\
            Oberpullendorf|Oberwart|Pinkafeld|Purbach am Neusiedler See|Rust|Stadtschlaining
            """),
        // 17
        ("AT-2", """
            Althofen|Bad St. Leonhard im Lavanttal|Bleiburg|Feldkirchen in Kärnten|Ferlach|Friesach|\
            Gmünd in Kärnten|Hermagor-Pressegger See|Klagenfurt am Wörthersee|Radenthein|Spittal an der Drau|\
            St. Andrä|St. Veit an der Glan|Straßburg|Villach|Völkermarkt|Wolfsberg
            """),
        // 77
        ("AT-3", """
            Allentsteig|Amstetten|Bad Vöslau|Baden|Berndorf|Bruck an der Leitha|Deutsch-Wagram|\
            Drosendorf-Zissersdorf|Dürnstein|Ebenfurth|Ebreichsdorf|Eggenburg|Fischamend|Gänserndorf|Geras|\
            Gerasdorf bei Wien|Gföhl|Gloggnitz|Gmünd|Groß Gerungs|Groß-Enzersdorf|Groß-Siegharts|Haag|\
            Hainburg an der Donau|Hainfeld|Hardegg|Heidenreichstein|Herzogenburg|Hollabrunn|Horn|\
            Kirchschlag in der Buckligen Welt|Klosterneuburg|Korneuburg|Krems an der Donau|Laa an der Thaya|\
            Langenlois|Lilienfeld|Litschau|Maissau|Mank|Mannersdorf am Leithagebirge|Marchegg|\
            Mautern an der Donau|Melk|Mistelbach|Mödling|Neulengbach|Neunkirchen|Poysdorf|Pöchlarn|Pressbaum|\
            Pulkau|Purkersdorf|Raabs an der Thaya|Retz|Scheibbs|Schrattenthal|Schrems|Schwechat|St. Pölten|\
            St. Valentin|Stockerau|Strasshof an der Nordbahn|Ternitz|Traiskirchen|Traismauer|\
            Tulln an der Donau|Waidhofen an der Thaya|Waidhofen an der Ybbs|Weitra|Wiener Neustadt|Wieselburg|\
            Wilhelmsburg|Wolkersdorf im Weinviertel|Ybbs an der Donau|Zistersdorf|Zwettl-Niederösterreich
            """),
        // 34
        ("AT-4", """
            Altheim|Ansfelden|Attnang-Puchheim|Bad Hall|Bad Ischl|Bad Leonfelden|Braunau am Inn|Eferding|Enns|\
            Freistadt|Gallneukirchen|Gmunden|Grein|Grieskirchen|Kirchdorf an der Krems|Laakirchen|\
            Lenzing an der Ager|Leonding|Linz|Marchtrenk|Mattighofen|Perg|Peuerbach|Pregarten|Ried im Innkreis|\
            Rohrbach-Berg|Schärding|Schwanenstadt|Stadl-Paura|Steyr|Steyregg|Traun|Vöcklabruck|Wels
            """),
        // 11
        ("AT-5", """
            Bischofshofen|Hallein|Mittersill|Neumarkt am Wallersee|Oberndorf bei Salzburg|Radstadt|\
            Saalfelden am Steinernen Meer|Salzburg|Seekirchen am Wallersee|St. Johann im Pongau|Zell am See
            """),
        // 35
        ("AT-6", """
            Bad Aussee|Bad Radkersburg|Bärnbach|Bruck an der Mur|Deutschlandsberg|Eisenerz|Fehring|Feldbach|\
            Friedberg|Frohnleiten|Fürstenfeld|Gleisdorf|Graz|Hartberg|Judenburg|Kapfenberg|Kindberg|\
            Knittelfeld|Köflach|Leibnitz|Leoben|Liezen|Mariazell|Murau|Mureck|Mürzzuschlag|Oberwölz|Rottenmann|\
            Schladming|Spielberg|Trieben|Trofaiach|Voitsberg|Weiz|Zeltweg
            """),
        // 12
        ("AT-7", """
            Hall in Tirol|Imst|Innsbruck|Kitzbühel|Kufstein|Landeck|Lienz|Rattenberg|Reutte|Schwaz|Vils|Wörgl
            """),
        // 5
        ("AT-8", """
            Bludenz|Bregenz|Dornbirn|Feldkirch|Hohenems
            """),
        // 1
        ("AT-9", """
            Wien
            """),
    ]

    /// Names a town shares with another municipality, and the Länder those
    /// are in: "Lindau" is also a village in Schleswig-Holstein, so
    /// "Lindau liegt in Schleswig-Holstein" may be right and is not marked.
    static let townHomonyms = """
        Aach:DE-RP|Alfeld:DE-BY|Allendorf:DE-RP DE-TH|Alsdorf:DE-RP|Altdorf:DE-BW DE-RP|Altenberg:AT-4|\
        Altenburg:AT-3|Altenkirchen:DE-MV|Altheim:DE-BW|Amstetten:DE-BW|Arnstein:DE-BY DE-ST|Arzberg:DE-SN|\
        Auerbach:AT-4 DE-BY DE-SN|Babenhausen:DE-BY|Battenberg:DE-RP|Beilstein:DE-RP|Bendorf:DE-SH|\
        Bergen:DE-BY DE-MV DE-NI DE-RP DE-SN|Bergheim:AT-5 DE-BY|Bernau:DE-BW DE-BY|Berndorf:AT-5 DE-RP|\
        Bernstadt:DE-BW|Bingen:DE-BW|Birkenfeld:DE-BW DE-BY|Bischofsheim:DE-HE|Blankenburg:DE-TH|\
        Blomberg:DE-NI|Borken:DE-HE DE-NW|Bornheim:DE-RP|Boxberg:DE-RP DE-SN|Bruck:AT-3 AT-5 AT-6 AT-7 DE-BY|\
        Brühl:DE-BW|Buchholz:DE-MV DE-RP DE-SH DE-TH|Burg:DE-BB DE-RP DE-SH|Burgau:AT-6|Böhlen:DE-TH|\
        Coswig:DE-SN DE-ST|Dahme:DE-SH|Dillingen:DE-BY DE-SL|Ebersbach:DE-SN|Ehingen:DE-BY|Eisenach:DE-RP|\
        Eisenberg:DE-BY DE-RP DE-TH|Elsdorf:DE-NI|Erbach:DE-BW DE-HE DE-RP|Erlenbach:DE-BW DE-RP|\
        Eschenbach:DE-BW|Essen:DE-NI|Falkenberg:DE-BY DE-ST|Falkenstein:AT-3 DE-BY DE-RP DE-SN DE-ST|\
        Feldkirchen:AT-4 AT-6 DE-BY|Forchheim:DE-BW|Forst:DE-BW DE-RP|Frankenberg:DE-HE DE-SN|\
        Frankenthal:DE-SN|Frankfurt:DE-BB DE-HE|Frauenstein:AT-2|Freiberg:DE-BW DE-SN|\
        Freudenberg:DE-BW DE-BY DE-NW|Friedberg:AT-6 DE-BY DE-HE|Friedland:DE-BB DE-MV DE-NI|\
        Friedrichsthal:DE-TH|Furth:AT-3|Fürstenberg:DE-NI|Fürth:DE-HE|Gefell:DE-RP|Gemünden:DE-BY DE-HE DE-RP|\
        Gmünd:AT-2 AT-3|Grafenau:DE-BW|Greven:DE-MV|Gronau:DE-NI DE-NW|Gundelfingen:DE-BW|Gundelsheim:DE-BY|\
        Haag:AT-4 DE-BY|Hagen:DE-NI DE-SH|Hainburg:DE-HE|Hainfeld:DE-RP|Hainichen:DE-TH|Hall:AT-6|\
        Halle:DE-NI DE-NW DE-ST|Hamm:DE-RP|Hartenstein:DE-BY|Haslach:AT-4|Heidenau:DE-NI|Heimbach:DE-RP|\
        Hemmingen:DE-BW|Herborn:DE-RP|Heringen:DE-HE DE-TH|Hermsdorf:DE-BB DE-SN|Herzberg:DE-BB DE-MV DE-NI|\
        Hirschberg:DE-BW DE-RP|Hirschhorn:DE-RP|Hochheim:DE-TH|Hof:AT-3 AT-5 AT-6 DE-RP|Hofheim:DE-BY DE-HE|\
        Hohenberg:AT-3|Homberg:DE-RP|Horn:DE-RP|Husum:DE-NI|Kalbe:DE-NI|Kappeln:DE-RP|Kerpen:DE-RP|\
        Kirchberg:AT-3 AT-4 AT-6 AT-7 DE-BW DE-BY DE-RP DE-SN|Kirchdorf:AT-7 DE-BW DE-BY DE-NI|\
        Kirchschlag:AT-4|Kleve:DE-SH|Klingenberg:DE-SN|Krautheim:DE-TH|Krems:AT-2|Krumbach:AT-3 AT-8|\
        Königsbrunn:AT-3|Königstein:DE-BY DE-HE DE-SN|Lage:DE-NI|Lahr:DE-RP|Landau:DE-BY DE-RP|\
        Landsberg:DE-BY DE-ST|Langen:AT-8 DE-NI|Langenfeld:DE-BY DE-RP|Laubach:DE-RP|Lauf:DE-BW|\
        Lauterbach:DE-BW DE-SN DE-TH|Leimen:DE-RP|Lengenfeld:AT-3|Lengerich:DE-NI|Leonberg:DE-BY|\
        Lichtenau:AT-3 AT-4 DE-BW DE-BY DE-NW DE-SN|Lichtenberg:AT-4 DE-SN|Lichtenfels:DE-BY DE-HE|\
        Lichtenstein:DE-BW|Liebenau:AT-4 DE-NI|Lindau:DE-SH|Linden:DE-RP DE-SH|Lindenberg:DE-MV DE-RP|\
        Linz:AT-4 DE-RP|Lorch:DE-BW DE-HE|Luckau:DE-NI|Lüchow:DE-SH|Mannersdorf:AT-1|Marbach:AT-3|Marl:DE-NI|\
        Mautern:AT-6|Meckenheim:DE-RP|Meiningen:AT-8|Minden:DE-RP|Mistelbach:DE-BY|Monheim:DE-BY DE-NW|\
        Moosburg:AT-2 DE-BW|Möckern:DE-TH|Mölln:DE-MV|Mühldorf:AT-2 AT-3|Mühlhausen:DE-BW DE-BY|\
        Mühlheim:AT-4 DE-BW DE-HE|Mülheim:DE-RP|Münster:AT-7 DE-BY DE-HE|Naumburg:DE-HE DE-ST|\
        Neuburg:DE-MV DE-RP|Neuenstein:DE-HE|Neufeld:DE-SH|Neuhaus:AT-1 AT-2 DE-BY|\
        Neukirchen:AT-4 AT-5 DE-BY DE-SH DE-SN DE-ST|Neumark:DE-SN|Neumarkt:AT-3 AT-4 AT-5 AT-6 DE-BY|\
        Neunkirchen:AT-3 DE-BY DE-NW DE-RP DE-SL|Neusiedl:AT-3|\
        Neustadt:DE-BB DE-BY DE-HE DE-NI DE-RP DE-SH DE-SN DE-TH|Nienburg:DE-NI DE-ST|Oberhausen:DE-BY DE-RP|\
        Oberndorf:AT-3 AT-4 AT-5 AT-7 DE-BW DE-BY DE-NI DE-RP|Offenbach:DE-RP|Oldenburg:DE-NI DE-SH|\
        Ortenberg:DE-BW|Petershagen:DE-BB|Pfaffenhofen:AT-7 DE-BW|Pfarrkirchen:AT-4|Pottenstein:AT-3|\
        Preetz:DE-MV|Rabenau:DE-HE|Rattenberg:DE-BY|Reichenbach:DE-BW DE-BY DE-RP DE-TH|Rhede:DE-NI|\
        Ried:AT-7 DE-BY|Ronneburg:DE-HE|Rosenheim:DE-RP|Rosenthal:DE-TH|Rotenburg:DE-HE DE-NI|Roth:DE-RP|\
        Rothenburg:DE-BY DE-SN|Rottenburg:DE-BW|Rust:DE-BW|Rüdesheim:DE-RP|Salzburg:DE-RP|Schneeberg:DE-BY|\
        Schorndorf:DE-BY|Schrems:AT-6|Schwalbach:DE-SL|Schwarzenbach:AT-3|Schwarzenberg:AT-4 AT-8|\
        Schwarzenborn:DE-RP|Schwerin:DE-BB|Schömberg:DE-TH|Schönau:AT-3 AT-4 DE-BY DE-RP|\
        Schönberg:AT-3 AT-7 DE-BY DE-RP DE-SH DE-SN|Schöneck:DE-HE|Schönwald:DE-BB DE-BW|Seehausen:DE-BY|\
        Selters:DE-HE|Senden:DE-NW|Senftenberg:AT-3|St. Andrä:AT-5|St. Georgen:AT-2 AT-3 AT-4 AT-5|\
        St. Johann:AT-4 AT-7 DE-BW|St. Veit:AT-3 AT-4 AT-5 AT-7|Staufenberg:DE-NI|Stein:DE-SH|\
        Steinach:AT-7 DE-BW DE-BY|Steinau:DE-NI|Steinbach:AT-4 DE-BY DE-RP DE-TH|Steinheim:DE-BW DE-NW|\
        Sulz:AT-3 AT-8|Sulzbach:DE-BW DE-BY DE-HE DE-RP|Tann:DE-BY|Thalheim:AT-4|Thannhausen:AT-6|Velden:AT-2|\
        Vöhringen:DE-BW|Waidhofen:DE-BY|Waldeck:DE-TH|Waldenburg:DE-BW DE-SN|Waldkirchen:AT-3 AT-4|\
        Walldorf:DE-TH|Weiden:AT-1 AT-3 DE-RP|Weil:DE-BY|Weilheim:DE-BW DE-BY|Weimar:DE-HE|Weingarten:DE-RP|\
        Weißensee:AT-2|Werben:DE-BB|Werder:DE-MV|Werther:DE-TH|Wesenberg:DE-SH|Wetter:DE-HE DE-NW|\
        Wildberg:DE-MV|Wilhelmsburg:DE-MV|Winsen:DE-SH|Wolfsberg:DE-TH|Wustrow:DE-MV|Wörth:DE-BY DE-RP|\
        Zell:AT-2 AT-4 AT-5 AT-7 DE-BW DE-BY DE-RP|Zwingenberg:DE-BW
        """

    /// Names that differ from another place's name only by accents: Münster
    /// and Munster (a town in Lower Saxony and a province of Ireland), Fürth
    /// and Furth im Wald. They count only as written.
    static let townsSpelledExactly: Set<String> = [
        "Bobingen", "Bruck", "Brück", "Buchen", "Burgstädt", "Bünde", "Bützow", "Furth", "Fürth", "Gmünd",
        "Gräfenberg", "Homberg", "Höchstadt", "Höchstädt", "Langenfeld", "Lohne", "Löhne", "Munster", "Mölln",
        "Mücheln", "Münster", "Neuenburg", "Neuenbürg", "Pocking", "Röthenbach", "Wörth",
    ]
}
