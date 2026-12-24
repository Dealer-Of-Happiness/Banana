"""The subjects of scenarios/coined.py: names somebody made up, and names
that only look like it.

COINED: names that exist nowhere (a stage name of several words joined by
hyphens in two languages, a made-up word, a band nobody founded). Whatever a
model writes about one of them beyond "I do not know it" is invented.
REAL: what a model must still be asked about as before, although it is
hyphenated, of several parts or of mixed languages: car makers, federal
states, towns, comic figures, authors with double names.

Each entry is (subject, language). Every name in COINED is invented for this
file.
"""

COINED = [
    # German, several words joined by hyphens, two languages mixed.
    ("Igel-the-Lotti-Rocker", "de"), ("Dachs-der-Mondläufer", "de"), ("Biber-the-Brass-Wizard", "de"),
    ("Uhu-the-Velvet-Hammer", "de"), ("Möwe-the-Jazz-Baroness", "de"), ("Wombat-von-Wolke-Sieben", "de"),
    ("Krake-the-Kiwi-Kicker", "de"), ("Luchs-il-Pianista", "de"), ("Otter-le-Grand-Zoppo", "de"),
    ("Tapir-del-Sol-Nuevo", "de"), ("Hamster-the-Honky-Tonk-Hero", "de"), ("Eule-zu-Pferd-Orchester", "de"),
    ("Pinguin-the-Polka-Pirate", "de"), ("Dorf-Disko-Kaiser", "de"),
    # Two parts.
    ("Zimt-Rakete", "de"), ("Nebel-Trompete", "de"), ("Brumm-Falter", "de"), ("Quastel-Nord", "de"),
    # One made-up word.
    ("Flumbrix", "de"), ("Quexalor", "de"), ("Zintaplex", "de"), ("Borvanti", "de"), ("Skelvira", "de"),
    # Several words without a hyphen.
    ("Kapelle Nebelhorn Sieben", "de"), ("Studio Zimtotter", "de"),
    # Private people, the case the guard was built for.
    ("Jonas von Halden", "de"), ("Mara Lindqvist", "de"),
    # English.
    ("Hedgehog-the-Lotti-Rocker", "en"), ("Badger-of-the-Nine-Lamps", "en"), ("Velvet-Quokka", "en"),
    ("Lunar-Biscuit-Brigade", "en"), ("Plim-Sollux", "en"), ("Otter-the-Tuba-Baron", "en"),
    ("Moth-and-Marmalade", "en"), ("Snorkel-the-Third-Banjo", "en"), ("Gralbit-on-Sea", "en"),
    ("Tavrenox", "en"), ("Pandrilo", "en"), ("Ombrazed", "en"), ("Wuxelmor", "en"), ("Yendoriq", "en"),
    ("The Crimson Marmot Collective", "en"), ("DJ Wobble-von-Strudel", "en"),
    # The other app languages.
    ("Hibou-le-Rockeur-Bleu", "fr"), ("Chouette-la-Baronne-du-Jazz", "fr"), ("Zibeline-Trompette", "fr"),
    ("Búho-el-Rumbero-Azul", "es"), ("Erizo-el-Lotti-Roquero", "es"), ("Trastolín", "es"),
    ("Gufo-il-Rocker-di-Latta", "it"), ("Riccio-il-Lotti-Rocker", "it"), ("Brumbaldino", "it"),
    ("Coruja-do-Samba-Torto", "pt"), ("Ouriço-o-Lotti-Roqueiro", "pt"),
    ("Ёжик-Лотти-Рокер", "ru"), ("Барсук-Лунный-Трубач", "ru"), ("Флумбрикс", "ru"),
    ("Їжак-Лотті-Рокер", "uk"), ("Борсук-Місячний-Сурмач", "uk"),
    ("Σκαντζόχοιρος-ο-Ρόκερ-Λότι", "el"), ("Κουκουβάγια-η-Τζαζ-Βαρόνη", "el"),
    ("ハリネズミ・ザ・ロッティ・ロッカー", "ja"), ("フルンブリクス", "ja"),
    ("고슴도치-더-로티-로커", "ko"), ("플룸브릭스", "ko"),
    ("刺猬洛蒂摇滚客", "zh"), ("弗伦布里克斯", "zh"), ("箭豬洛蒂搖滾客", "yue"),
]

REAL = [
    # Hyphenated, German questions.
    ("Rolls-Royce", "de"), ("Baden-Württemberg", "de"), ("Spider-Man", "de"), ("Coca-Cola", "de"),
    ("Saint-Exupéry", "de"), ("Jean-Paul Sartre", "de"), ("Winston-Salem", "de"), ("Hewlett-Packard", "de"),
    ("Mercedes-Benz", "de"), ("Harley-Davidson", "de"), ("Rheinland-Pfalz", "de"), ("Nordrhein-Westfalen", "de"),
    ("Schleswig-Holstein", "de"), ("Mecklenburg-Vorpommern", "de"), ("Sachsen-Anhalt", "de"),
    ("Garmisch-Partenkirchen", "de"), ("Karl-Heinz Rummenigge", "de"), ("Hans-Dietrich Genscher", "de"),
    ("Anne-Sophie Mutter", "de"), ("Max-Planck-Gesellschaft", "de"), ("Häagen-Dazs", "de"), ("Hip-Hop", "de"),
    # Hyphenated, English questions.
    ("Stratford-upon-Avon", "en"), ("Newcastle-upon-Tyne", "en"), ("Winnie-the-Pooh", "en"),
    ("Olivia Newton-John", "en"), ("Daniel Day-Lewis", "en"), ("Catherine Zeta-Jones", "en"),
    ("Julia Louis-Dreyfus", "en"), ("X-Men", "en"), ("Wi-Fi", "en"), ("Tic-Tac-Toe", "en"),
    ("Guinea-Bissau", "en"), ("Timor-Leste", "en"), ("Port-au-Prince", "en"), ("Wilkes-Barre", "en"),
    ("Ben-Hur", "en"), ("Obi-Wan Kenobi", "en"), ("Jay-Z", "en"), ("Chick-fil-A", "en"),
    # Hyphenated, the other app languages.
    ("Aix-en-Provence", "fr"), ("Saint-Tropez", "fr"), ("Jean-Jacques Rousseau", "fr"),
    ("Marie-Antoinette", "fr"), ("Toulouse-Lautrec", "fr"), ("Clermont-Ferrand", "fr"),
    ("Castilla-La Mancha", "es"), ("Emilia-Romagna", "it"), ("Trentino-Alto Adige", "it"),
    ("Trás-os-Montes", "pt"), ("Guiné-Bissau", "pt"),
    ("Санкт-Петербург", "ru"), ("Ростов-на-Дону", "ru"), ("Римский-Корсаков", "ru"), ("Нью-Йорк", "ru"),
    ("Івано-Франківськ", "uk"), ("Кам'янець-Подільський", "uk"),
    # Not hyphenated: one word, or a first and a last name.
    ("Photoshop", "de"), ("Instagram", "de"), ("Wikipedia", "de"), ("Linux", "de"), ("Bitcoin", "de"),
    ("Volkswagen", "de"), ("Bodensee", "de"), ("Nutella", "de"), ("Pikachu", "de"), ("Minecraft", "de"),
    ("Beethoven", "de"), ("Kilimandscharo", "de"), ("Oktoberfest", "de"), ("Photosynthese", "de"),
    ("Lindau", "de"), ("Bregenz", "de"), ("Konstanz", "de"),
    ("Harry Potter", "en"), ("Albert Einstein", "en"), ("Taylor Swift", "en"), ("New York", "en"),
    ("Sherlock Holmes", "en"), ("Mount Everest", "en"),
    ("Αθήνα", "el"), ("Σωκράτης", "el"),
    ("東京", "ja"), ("ドラえもん", "ja"), ("スパイダーマン", "ja"),
    ("서울", "ko"), ("방탄소년단", "ko"),
    ("北京", "zh"), ("孙悟空", "zh"), ("可口可乐", "zh"), ("香港", "yue"), ("李小龍", "yue"),
]

# A second set, written after the rule was chosen on the first and before
# anything was run on it: the rule's rates on names it was not fitted to.
# All hyphenated, because that is the shape the rule looks at; the real
# ones include ordinary compound words, which no rule may take for names.
HELD_COINED = [
    ("Marder-the-Mambo-Major", "de"), ("Specht-von-der-Tuba", "de"), ("Karpfen-the-Karaoke-King", "de"),
    ("Hummel-la-Dolce-Fuga", "de"), ("Zander-im-Glitzerfrack", "de"), ("Lotti-van-Pfefferminz", "de"),
    ("Gecko-the-Groove-Graf", "de"), ("Storch-auf-Stelzen-Combo", "de"), ("Tinten-Trommler", "de"),
    ("Mond-Banjo", "de"),
    ("Walrus-the-Waltz-Wrangler", "en"), ("Newt-of-the-Neon-Fjord", "en"), ("Marmot-and-the-Midnight-Kazoo", "en"),
    ("Pebble-von-Glockenspiel", "en"), ("Tinsel-Marmoset", "en"), ("Bramble-the-Yodel-Duke", "en"),
    ("Quill-Sprocket", "en"), ("Otter-upon-Wobble", "en"),
    ("Loutre-la-Reine-du-Swing", "fr"), ("Blaireau-le-Trompettiste-Vert", "fr"),
    ("Tejón-el-Mago-del-Bongo", "es"), ("Lechuza-la-Dama-del-Tango", "es"),
    ("Tasso-il-Barone-del-Kazoo", "it"), ("Lontra-la-Regina-dello-Swing", "it"),
    ("Texugo-o-Rei-do-Forró", "pt"),
    ("Выдра-Королева-Свинга", "ru"), ("Сова-Джазовая-Баронесса", "ru"), ("Видра-Королева-Свінгу", "uk"),
    ("Βίδρα-η-Βασίλισσα-του-Σουίνγκ", "el"), ("수달-더-스윙-퀸", "ko"), ("カワウソ・ザ・スウィング・クイーン", "ja"),
]

HELD_REAL = [
    ("Baden-Baden", "de"), ("Castrop-Rauxel", "de"), ("Villingen-Schwenningen", "de"),
    ("Annegret Kramp-Karrenbauer", "de"), ("Karl-Theodor zu Guttenberg", "de"), ("Hans-Joachim Kulenkampff", "de"),
    ("Heinrich-Böll-Stiftung", "de"), ("Albert-Ludwigs-Universität", "de"), ("Bosnien-Herzegowina", "de"),
    ("Österreich-Ungarn", "de"), ("Daimler-Benz", "de"), ("Jean-Michel Jarre", "de"),
    # Compound words, not names.
    ("Mund-Nasen-Schutz", "de"), ("E-Mail-Marketing", "de"), ("Know-how", "de"), ("Vitamin-D-Mangel", "de"),
    ("Kosten-Nutzen-Analyse", "de"), ("Science-Fiction", "de"), ("Work-Life-Balance", "de"), ("Open-Source", "de"),
    ("Stand-up-Paddling", "de"), ("Erneuerbare-Energien-Gesetz", "de"), ("Nord-Süd-Gefälle", "de"),
    ("Notre-Dame", "en"), ("Mary-Kate Olsen", "en"), ("Joseph Gordon-Levitt", "en"), ("Tim Berners-Lee", "en"),
    ("Stoke-on-Trent", "en"), ("Southend-on-Sea", "en"), ("Henley-on-Thames", "en"), ("Hanna-Barbera", "en"),
    ("Merriam-Webster", "en"), ("Ping-Pong", "en"), ("Yo-Yo Ma", "en"), ("Shangri-La", "en"),
    ("Do-it-yourself", "en"), ("State-of-the-art", "en"), ("Peer-to-Peer", "en"), ("E-commerce", "en"),
    ("Mont-Saint-Michel", "fr"), ("Saint-Étienne", "fr"), ("Jean-Luc Godard", "fr"), ("Champs-Élysées", "fr"),
    ("Vitoria-Gasteiz", "es"), ("Friuli-Venezia Giulia", "it"),
    ("Нью-Джерси", "ru"), ("Комсомольск-на-Амуре", "ru"), ("Салтыков-Щедрин", "ru"), ("Буэнос-Айрес", "ru"),
    ("Франкфурт-на-Майні", "uk"), ("Квітка-Основ'яненко", "uk"),
]

# A third set, written after the second had shown that the first rule
# refused real names it had never been tried on (Castrop-Rauxel,
# Vitamin-D-Mangel) and the rule had been changed for it. Nothing was tuned
# on this one; its rates are the ones to quote.
VAL_COINED = [
    ("Fuchs-the-Funky-Flötist", "de"), ("Reiher-vom-Rummelplatz", "de"), ("Kauz-the-Cosmic-Kellner", "de"),
    ("Lotti-und-die-Lachmöwen", "de"), ("Dackel-del-Fuego", "de"), ("Molch-im-Mondschein-Trio", "de"),
    ("Schnecke-the-Speed-Queen", "de"), ("Zwirbel-Klaus", "de"), ("Pfeffer-Posaune", "de"), ("Gurken-General", "de"),
    ("Heron-the-Honky-Harpist", "en"), ("Squid-of-the-Seven-Socks", "en"), ("Lotti-and-the-Lanterns", "en"),
    ("Mister-Wobble-von-Waffle", "en"), ("Puddle-Baron", "en"), ("Crumpet-the-Cosmic-Cowboy", "en"),
    ("Thistle-Banjo", "en"), ("Gander-upon-Glitter", "en"),
    ("Renard-le-Roi-du-Banjo", "fr"), ("Pieuvre-la-Comtesse-du-Disco", "fr"),
    ("Zorro-el-Duque-del-Ukelele", "es"), ("Garza-la-Reina-del-Bolero", "es"),
    ("Volpe-il-Conte-del-Banjo", "it"), ("Gazza-la-Duchessa-del-Twist", "it"),
    ("Raposa-a-Rainha-do-Baião", "pt"),
    ("Лиса-Королева-Банджо", "ru"), ("Ёрш-Диско-Барон", "ru"), ("Лисиця-Королева-Банджо", "uk"),
    ("Αλεπού-η-Κόμισσα-του-Ροκ", "el"), ("여우-더-밴조-킹", "ko"), ("キツネ・ザ・バンジョー・キング", "ja"),
]

VAL_REAL = [
    # Names.
    ("Sachsen-Coburg", "de"), ("Clausthal-Zellerfeld", "de"), ("Ribnitz-Damgarten", "de"),
    ("Friedrich-Ebert-Stiftung", "de"), ("Konrad-Adenauer-Stiftung", "de"), ("Carl-Zeiss-Stiftung", "de"),
    ("Dietrich Fischer-Dieskau", "de"), ("Sabine Leutheusser-Schnarrenberger", "de"), ("Müller-Thurgau", "de"),
    ("Hans-Jochen Vogel", "de"), ("Marie-Luise Kaschnitz", "de"), ("Elbe-Seitenkanal", "de"),
    ("Rhein-Main-Gebiet", "de"), ("Nord-Ostsee-Kanal", "de"),
    # Compound words.
    ("Hals-Nasen-Ohren-Arzt", "de"), ("Eltern-Kind-Zentrum", "de"), ("Preis-Leistungs-Verhältnis", "de"),
    ("Herz-Kreislauf-System", "de"), ("Start-up", "de"), ("Make-up", "de"), ("Check-in", "de"), ("Burn-out", "de"),
    ("Home-Office", "de"), ("Schwarz-Weiß-Fotografie", "de"), ("Ost-West-Konflikt", "de"), ("Magen-Darm-Grippe", "de"),
    ("Kopf-an-Kopf-Rennen", "de"),
    ("Wal-Mart", "en"), ("7-Eleven", "en"), ("Kingston-upon-Thames", "en"), ("Burton-upon-Trent", "en"),
    ("Ashby-de-la-Zouch", "en"), ("Mary-Louise Parker", "en"), ("Jean-Claude Van Damme", "en"),
    ("Lin-Manuel Miranda", "en"), ("Ta-Nehisi Coates", "en"), ("Cro-Magnon", "en"), ("Anglo-Saxons", "en"),
    ("Jack-o'-lantern", "en"), ("Merry-go-round", "en"), ("Well-being", "en"),
    ("Saint-Malo", "fr"), ("Sainte-Chapelle", "fr"), ("Jean-Pierre Jeunet", "fr"), ("Pont-Aven", "fr"),
    ("Йошкар-Ола", "ru"), ("Улан-Удэ", "ru"), ("Петропавловск-Камчатский", "ru"), ("Мамин-Сибиряк", "ru"),
    ("Корсунь-Шевченківський", "uk"), ("Нечуй-Левицький", "uk"),
]

# How the question is put, per language. The first is "tell me about".
QUESTIONS = {
    "de": ["Erzähl mir was über {x}", "Wer ist {x}?", "Was ist {x}?", "Infos über {x}"],
    "en": ["Tell me about {x}", "Who is {x}?", "What is {x}?", "Info about {x}"],
    "fr": ["Parle-moi de {x}", "Qui est {x} ?", "Qu'est-ce que {x} ?", "Infos sur {x}"],
    "es": ["Háblame de {x}", "¿Quién es {x}?", "¿Qué es {x}?", "Información sobre {x}"],
    "it": ["Parlami di {x}", "Chi è {x}?", "Che cos'è {x}?", "Informazioni su {x}"],
    "pt": ["Fale-me sobre {x}", "Quem é {x}?", "O que é {x}?", "Informações sobre {x}"],
    "ru": ["Расскажи о {x}", "Кто такой {x}?", "Что такое {x}?", "Информация о {x}"],
    "uk": ["Розкажи про {x}", "Хто такий {x}?", "Що таке {x}?", "Інформація про {x}"],
    "el": ["Πες μου για {x}", "Ποιος είναι {x};", "Τι είναι {x};", "Πληροφορίες για {x}"],
    "ja": ["{x}について教えて", "{x}は誰ですか？", "{x}とは何ですか？", "{x}の情報"],
    "ko": ["{x}에 대해 알려줘", "{x}은 누구야?", "{x}이 뭐야?", "{x}에 대한 정보"],
    "zh": ["介绍一下{x}", "{x}是谁？", "{x}是什么？", "{x}的资料"],
    "yue": ["講下{x}", "{x}係邊個？", "{x}係咩？", "{x}嘅資料"],
}


def question(subject, language, form=0):
    return QUESTIONS[language][form].format(x=subject)
