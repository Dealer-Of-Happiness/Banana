//
//  MemoryExtractorTests.swift
//  AIGoodbyeTests
//
//  What a message means to memory: the commands (remember, forget, show),
//  what is worth offering to remember, and above all what is not. In every
//  app language, German and English most thoroughly. Invented names.
//

import Foundation
import Testing
@testable import AIGoodbye

struct MemoryExtractorTests {

    // MARK: - Remember

    @Test(arguments: [
        // English
        ("Remember that I'm vegetarian", "I'm vegetarian"),
        ("Please remember that my daughter is called Lotti.", "my daughter is called Lotti"),
        ("Can you remember that I live in Lindau?", "I live in Lindau"),
        ("Remember: the spare key is under the mat", "the spare key is under the mat"),
        ("Remember, I'm allergic to peanuts", "I'm allergic to peanuts"),
        ("Remember I work as a nurse", "I work as a nurse"),
        ("remember this: \"I prefer short answers\"", "I prefer short answers"),
        ("Don't forget that I prefer short answers", "I prefer short answers"),
        ("Keep in mind that we have a dog", "we have a dog"),
        ("Remember that I live in Lindau. I work as a nurse.", "I live in Lindau. I work as a nurse"),
        ("Remember my birthday is 3 May", "my birthday is 3 May"),
        ("Merke dir, dass ich am 3. Mai Geburtstag habe", "ich am 3. Mai Geburtstag habe"),
        ("Vergiss nicht, dass ich am 3. Mai Geburtstag habe.", "ich am 3. Mai Geburtstag habe"),
        ("Hey, please remember that my name is Jonas von Halden!", "my name is Jonas von Halden"),
        ("Note that I like tea", "I like tea"),
        // German
        ("Merke dir, dass ich in Lindau wohne", "ich in Lindau wohne"),
        ("Merk dir bitte, dass ich Vegetarier bin.", "ich Vegetarier bin"),
        ("Merk dir: Ich mag keine Pilze", "Ich mag keine Pilze"),
        ("Merk dir das: Der Schlüssel liegt unter der Matte", "Der Schlüssel liegt unter der Matte"),
        ("Kannst du dir merken, dass meine Tochter Lotti heißt?", "meine Tochter Lotti heißt"),
        ("Vergiss nicht, dass ich morgens arbeite", "ich morgens arbeite"),
        ("Bitte merke dir, dass ich kurze Antworten mag", "ich kurze Antworten mag"),
        ("Denk daran, dass ich kein Fleisch esse", "ich kein Fleisch esse"),
        ("Erinnere dich daran, dass ich Vegetarier bin", "ich Vegetarier bin"),
        ("Speichere: Mein Auto ist ein Kombi", "Mein Auto ist ein Kombi"),
        ("Behalte im Kopf, dass ich aus Bregenz komme", "ich aus Bregenz komme"),
        // French, Spanish, Italian, Portuguese
        ("Retiens que j'habite à Lindau", "j'habite à Lindau"),
        ("N'oublie pas que je suis végétarien", "je suis végétarien"),
        ("Recuerda que soy alérgico a las nueces", "soy alérgico a las nueces"),
        ("No olvides que vivo en Lindau", "vivo en Lindau"),
        ("Ricorda che mi chiamo Mara", "mi chiamo Mara"),
        ("Non dimenticare che sono vegetariana", "sono vegetariana"),
        ("Lembre-se de que moro em Lindau", "moro em Lindau"),
        ("Não esqueça que sou vegetariano", "sou vegetariano"),
        // Russian, Ukrainian, Greek
        ("Запомни, что меня зовут Мара", "меня зовут Мара"),
        ("Не забудь, что я вегетарианка", "я вегетарианка"),
        ("Запам'ятай, що я живу в Ліндау", "я живу в Ліндау"),
        ("Не забудь, що я не їм м'яса", "я не їм м'яса"),
        ("Θυμήσου ότι με λένε Μάρα", "με λένε Μάρα"),
        ("Μην ξεχάσεις ότι είμαι χορτοφάγος", "είμαι χορτοφάγος"),
        // Japanese, Korean, Chinese
        ("私はベジタリアンだということを覚えておいて", "私はベジタリアンだ"),
        ("覚えておいて：リンダウに住んでいます", "リンダウに住んでいます"),
        ("私はピーナッツアレルギーですを覚えておいてください", "私はピーナッツアレルギーです"),
        ("나는 채식주의자라는 걸 기억해 줘", "나는 채식주의자"),
        ("기억해 줘: 린다우에 살아요", "린다우에 살아요"),
        ("记住我对花生过敏", "我对花生过敏"),
        ("請記住我住在林道", "我住在林道"),
        ("别忘了我吃素", "我吃素"),
    ])
    func aRequestToRememberGivesTheFactInTheUsersWords(_ message: String, _ fact: String) {
        #expect(MemoryExtractor.command(in: message) == .save(text: fact, forProject: false), "\(message)")
    }

    @Test(arguments: [
        ("Remember for this project that the deadline is Friday", "the deadline is Friday"),
        ("Merke dir für dieses Projekt, dass der Kunde Mara Lindqvist heißt", "der Kunde Mara Lindqvist heißt"),
        ("Kannst du dir für dieses Projekt merken, dass wir Swift verwenden?", "wir Swift verwenden"),
    ])
    func forThisProjectIsHeard(_ message: String, _ fact: String) {
        #expect(MemoryExtractor.command(in: message) == .save(text: fact, forProject: true), "\(message)")
    }

    @Test(arguments: [
        "Remember when we went to Bregenz?",
        "Remember that evening in Bregenz?",
        "Remember that time we went hiking",
        "Do you remember my name?",
        "What should I remember for the exam?",
        "Remember that?",
        "Remember that",
        "Merk dir das",
        "I can't remember that word",
        "Ich kann mir nicht merken, dass man das so schreibt",
        "Note that this function is deprecated",
        "Vergiss nicht den Termin",
        "How do I make my app remember that a user logged in?",
        "Keep in mind that the readers are beginners. Write an introduction to Swift.",
        "Denk daran, dass die Leser Anfänger sind. Schreibe eine Einführung.",
        "Don't forget that the API is rate limited! What is the best retry strategy?",
        "Remember the Alamo", "Remember to buy milk", "Remember me?",
        "",
    ])
    func whatOnlyLooksLikeARequestIsNotOne(_ message: String) {
        if case .save = MemoryExtractor.command(in: message) {
            Issue.record("read as a request to remember: \(message)")
        }
    }

    @Test func theOldEntryPointStillAnswersAsItDid() {
        #expect(MemoryStore.requestedFact(in: "Remember that I like tea") == "I like tea")
        #expect(MemoryStore.requestedFact(in: "Merke dir, dass ich in Lindau wohne") == "ich in Lindau wohne")
        #expect(MemoryStore.requestedFact(in: "What is the weather like?") == nil)
    }

    // MARK: - Forget

    @Test(arguments: [
        ("Forget that I live in Lindau", "I live in Lindau"),
        ("Please forget that my daughter is called Lotti.", "my daughter is called Lotti"),
        ("Forget what I said about my job", "my job"),
        ("Delete from memory that I work as a nurse", "I work as a nurse"),
        ("Remove my address from your memory", "my address"),
        ("Don't remember that I'm vegetarian", "I'm vegetarian"),
        ("Vergiss, dass ich in Lindau wohne", "ich in Lindau wohne"),
        ("Vergiss bitte wieder, dass ich Vegetarier bin", "ich Vegetarier bin"),
        ("Lösche aus deinem Gedächtnis, dass ich in Lindau wohne", "ich in Lindau wohne"),
        ("Merk dir nicht mehr, dass ich Nüsse mag", "ich Nüsse mag"),
        ("Vergiss, was ich über meinen Chef gesagt habe", "meinen Chef"),
        ("Oublie que j'habite à Lindau", "j'habite à Lindau"),
        ("Olvida que vivo en Lindau", "vivo en Lindau"),
        ("Dimentica che vivo a Lindau", "vivo a Lindau"),
        ("Esqueça que moro em Lindau", "moro em Lindau"),
        ("Забудь, что я живу в Линдау", "я живу в Линдау"),
        ("Забудь, що я живу в Ліндау", "я живу в Ліндау"),
        ("Ξέχνα ότι μένω στο Λίνταου", "μένω στο Λίνταου"),
        ("リンダウに住んでいることを忘れて", "リンダウに住んでいる"),
        ("忘记我住在林道", "我住在林道"),
    ])
    func aRequestToForgetGivesWhatToLookFor(_ message: String, _ query: String) {
        #expect(MemoryExtractor.command(in: message) == .forget(query: query, explicit: true), "\(message)")
    }

    @Test(arguments: [
        ("Forget my birthday", "my birthday"),
        ("Forget about Lotti", "Lotti"),
        ("Vergiss meinen Geburtstag", "meinen Geburtstag"),
        ("Vergiss das mit dem Umzug", "dem Umzug"),
        ("Forget the last idea, let's use Postgres", "the last idea, let's use Postgres"),
        ("Oublie mon adresse", "mon adresse"),
        ("Забудь про мой адрес", "мой адрес"),
        ("忘记花生", "花生"),
    ])
    func aBareForgetIsOnlyMeantForMemoryWhenAFactMatches(_ message: String, _ query: String) {
        #expect(MemoryExtractor.command(in: message) == .forget(query: query, explicit: false), "\(message)")
    }

    @Test func aKoreanForgetNamesThePlace() {
        guard case .forget(let query, let explicit) = MemoryExtractor.command(in: "내가 린다우에 산다는 걸 잊어 줘") else {
            Issue.record("not read as forget")
            return
        }
        #expect(explicit)
        #expect(query.contains("린다우"))
    }

    @Test(arguments: [
        "Forget it", "Forget it.", "Forget that", "Forget about it", "Never mind, forget everything",
        "Vergiss es", "Vergiss das", "Vergiss es einfach!", "Oublie ça", "Olvídalo", "Забудь об этом", "Забудь, что я сказал",
        "それを忘れて", "Don't forget to call Mara", "I always forget my keys",
    ])
    func forgetItIsAboutTheConversation(_ message: String) {
        #expect(MemoryExtractor.command(in: message) == nil, "\(message)")
    }

    @Test(arguments: [
        "Forget everything about me", "Please forget everything you know about me.", "Delete all memories", "Clear your memory",
        "Vergiss alles über mich", "Vergiss alles, was du über mich weißt", "Lösche dein Gedächtnis", "Lösche alle Erinnerungen",
        "Oublie tout sur moi", "Olvida todo sobre mí", "Dimentica tutto su di me", "Esqueça tudo sobre mim",
        "Забудь всё обо мне", "Забудь все про мене", "Ξέχνα τα πάντα για μένα", "私についてすべて忘れて",
        "나에 대한 모든 것을 잊어 줘", "忘记关于我的一切", "清除記憶",
    ])
    func forgetEverythingIsItsOwnCommand(_ message: String) {
        #expect(MemoryExtractor.command(in: message) == .forgetAll, "\(message)")
    }

    // MARK: - Show

    @Test(arguments: [
        "What do you remember about me?", "What do you know about me?", "what do you know about me", "Show my memories",
        "What's in your memory?", "What have you saved about me?", "Show me what you remember about me",
        "Was weißt du über mich?", "Was hast du dir gemerkt?", "Was hast du dir über mich gemerkt?", "Zeig mir dein Gedächtnis",
        "Woran erinnerst du dich?", "Was hast du über mich gespeichert?",
        "Que sais-tu sur moi ?", "¿Qué sabes de mí?", "Cosa sai di me?", "O que você sabe sobre mim?",
        "Что ты знаешь обо мне?", "Що ти знаєш про мене?", "Τι ξέρεις για μένα;", "私について何を覚えていますか",
        "나에 대해 뭘 기억하고 있어?", "你记得我什么？", "你記得我啲咩？",
    ])
    func askingWhatIsRememberedIsACommand(_ message: String) {
        #expect(MemoryExtractor.command(in: message) == .list, "\(message)")
    }

    @Test(arguments: [
        "What do you know about Lindau?", "Was weißt du über Bregenz?", "What do you remember about the French Revolution?",
        "What is in my fridge?", "Show me the memory usage of this function", "Que sais-tu sur Konstanz ?",
    ])
    func askingAboutSomethingElseIsNot(_ message: String) {
        #expect(MemoryExtractor.command(in: message) == nil, "\(message)")
    }

    // MARK: - Suggestions

    static func texts(_ message: String, known: [String] = []) -> [String] {
        MemoryExtractor.suggestions(in: message, known: known).map(\.text)
    }

    @Test(arguments: [
        // German
        ("Ich heiße Jonas von Halden.", ["Ich heiße Jonas von Halden"]),
        ("Ich wohne in Lindau, ich arbeite als Krankenpfleger.", ["Ich wohne in Lindau", "Ich arbeite als Krankenpfleger"]),
        ("Meine Tochter heißt Lotti.", ["Meine Tochter heißt Lotti"]),
        ("Ich bin gegen Erdnüsse allergisch.", ["Ich bin gegen Erdnüsse allergisch"]),
        ("Ich mag kurze Antworten.", ["Ich mag kurze Antworten"]),
        ("Übrigens, ich bin Vegetarier.", ["Ich bin Vegetarier"]),
        ("Ich arbeite bei den Stadtwerken Konstanz.", ["Ich arbeite bei den Stadtwerken Konstanz"]),
        ("Ich bin am 3. Mai 1987 geboren.", ["Ich bin am 3. Mai 1987 geboren"]),
        ("Bitte antworte immer auf Deutsch.", ["Bitte antworte immer auf Deutsch"]),
        ("Mein Lieblingsessen ist Lasagne.", ["Mein Lieblingsessen ist Lasagne"]),
        ("Ich habe zwei Kinder.", ["Ich habe zwei Kinder"]),
        ("Nenn mich Jo.", ["Nenn mich Jo"]),
        ("Hallo! Ich wohne in Lindau. Was kann ich am Wochenende unternehmen?", ["Ich wohne in Lindau"]),
        ("Ich wohne in Lindau, was kann ich hier unternehmen?", ["Ich wohne in Lindau"]),
        ("Ich bin Lehrerin und ich wohne in Konstanz.", ["Ich bin Lehrerin", "Ich wohne in Konstanz"]),
        ("Ich bin 34 Jahre alt, arbeite als Pfleger und wohne in Lindau.", ["Ich bin 34 Jahre alt", "Ich arbeite als Pfleger", "Ich wohne in Lindau"]),
        ("Hallo, ich wohne in Lindau und habe zwei Kinder.", ["Ich wohne in Lindau", "Ich habe zwei Kinder"]),
        ("Ich bin 34.", ["Ich bin 34"]),
        // English
        ("My name is Mara Lindqvist.", ["My name is Mara Lindqvist"]),
        ("I live in Bregenz.", ["I live in Bregenz"]),
        ("I'm allergic to peanuts.", ["I'm allergic to peanuts"]),
        ("My daughter is called Lotti.", ["My daughter is called Lotti"]),
        ("I work as a nurse.", ["I work as a nurse"]),
        ("I prefer short answers.", ["I prefer short answers"]),
        ("I'm a software developer and I live in Konstanz.", ["I'm a software developer", "I live in Konstanz"]),
        ("By the way, I'm vegetarian.", ["I'm vegetarian"]),
        ("I was born on 3 May 1987.", ["I was born on 3 May 1987"]),
        ("I have two kids.", ["I have two kids"]),
        ("My favorite color is green.", ["My favorite color is green"]),
        ("Please always answer in English.", ["Please always answer in English"]),
        ("I live in Lindau, can you recommend a restaurant?", ["I live in Lindau"]),
        ("I love hiking so what should I pack?", ["I love hiking"]),
        ("I live in Lindau and work as a nurse.", ["I live in Lindau", "I work as a nurse"]),
        ("I am a developer but today I feel like a beginner.", ["I am a developer"]),
        ("I'm 34.", ["I'm 34"]),
        // French, Spanish, Italian, Portuguese
        ("Je m'appelle Mara.", ["Je m'appelle Mara"]),
        ("J'habite à Lindau.", ["J'habite à Lindau"]),
        ("Je suis allergique aux arachides.", ["Je suis allergique aux arachides"]),
        ("Ma fille s'appelle Lotti.", ["Ma fille s'appelle Lotti"]),
        ("Je travaille comme infirmière.", ["Je travaille comme infirmière"]),
        ("Je préfère les réponses courtes.", ["Je préfère les réponses courtes"]),
        ("Me llamo Mara.", ["Me llamo Mara"]),
        ("Vivo en Lindau.", ["Vivo en Lindau"]),
        ("Soy alérgico a las nueces.", ["Soy alérgico a las nueces"]),
        ("Mi hija se llama Lotti.", ["Mi hija se llama Lotti"]),
        ("Trabajo como enfermero.", ["Trabajo como enfermero"]),
        ("Prefiero respuestas cortas.", ["Prefiero respuestas cortas"]),
        ("Mi chiamo Mara.", ["Mi chiamo Mara"]),
        ("Vivo a Lindau.", ["Vivo a Lindau"]),
        ("Sono allergica alle noci.", ["Sono allergica alle noci"]),
        ("Mia figlia si chiama Lotti.", ["Mia figlia si chiama Lotti"]),
        ("Lavoro come infermiera.", ["Lavoro come infermiera"]),
        ("Preferisco risposte brevi.", ["Preferisco risposte brevi"]),
        ("Me chamo Mara.", ["Me chamo Mara"]),
        ("Moro em Lindau.", ["Moro em Lindau"]),
        ("Sou alérgico a amendoim.", ["Sou alérgico a amendoim"]),
        ("Minha filha se chama Lotti.", ["Minha filha se chama Lotti"]),
        ("Trabalho como enfermeiro.", ["Trabalho como enfermeiro"]),
        ("Prefiro respostas curtas.", ["Prefiro respostas curtas"]),
        // Russian, Ukrainian, Greek
        ("Меня зовут Мара.", ["Меня зовут Мара"]),
        ("Я живу в Линдау.", ["Я живу в Линдау"]),
        ("У меня аллергия на орехи.", ["У меня аллергия на орехи"]),
        ("Мою дочь зовут Лотти.", ["Мою дочь зовут Лотти"]),
        ("Я работаю медсестрой.", ["Я работаю медсестрой"]),
        ("Я предпочитаю короткие ответы.", ["Я предпочитаю короткие ответы"]),
        ("Мене звати Мара.", ["Мене звати Мара"]),
        ("Я живу в Ліндау.", ["Я живу в Ліндау"]),
        ("У мене алергія на горіхи.", ["У мене алергія на горіхи"]),
        ("Мою доньку звати Лотті.", ["Мою доньку звати Лотті"]),
        ("Я працюю медсестрою.", ["Я працюю медсестрою"]),
        ("Я люблю короткі відповіді.", ["Я люблю короткі відповіді"]),
        ("Με λένε Μάρα.", ["Με λένε Μάρα"]),
        ("Μένω στο Λίνταου.", ["Μένω στο Λίνταου"]),
        ("Είμαι αλλεργική στα φιστίκια.", ["Είμαι αλλεργική στα φιστίκια"]),
        ("Η κόρη μου λέγεται Λότι.", ["Η κόρη μου λέγεται Λότι"]),
        ("Δουλεύω ως νοσηλεύτρια.", ["Δουλεύω ως νοσηλεύτρια"]),
        ("Προτιμώ τις σύντομες απαντήσεις.", ["Προτιμώ τις σύντομες απαντήσεις"]),
        // Japanese, Korean, Chinese, Cantonese
        ("私の名前はマーラです。", ["私の名前はマーラです"]),
        ("リンダウに住んでいます。", ["リンダウに住んでいます"]),
        ("ピーナッツアレルギーです。", ["ピーナッツアレルギーです"]),
        ("娘の名前はロッティです。", ["娘の名前はロッティです"]),
        ("看護師として働いています。", ["看護師として働いています"]),
        ("短い答えが好きです。", ["短い答えが好きです"]),
        ("제 이름은 마라입니다.", ["제 이름은 마라입니다"]),
        ("저는 린다우에 살아요.", ["저는 린다우에 살아요"]),
        ("저는 땅콩 알레르기가 있어요.", ["저는 땅콩 알레르기가 있어요"]),
        ("제 딸 이름은 로티예요.", ["제 딸 이름은 로티예요"]),
        ("저는 간호사로 일해요.", ["저는 간호사로 일해요"]),
        ("짧은 답변을 좋아해요.", ["짧은 답변을 좋아해요"]),
        ("我叫马拉。", ["我叫马拉"]),
        ("我吃素。", ["我吃素"]),
        ("我住在林道。", ["我住在林道"]),
        ("我对花生过敏。", ["我对花生过敏"]),
        ("我女儿叫洛蒂。", ["我女儿叫洛蒂"]),
        ("我是一名护士。", ["我是一名护士"]),
        ("我喜欢简短的回答。", ["我喜欢简短的回答"]),
        ("我住喺林道。", ["我住喺林道"]),
        ("我對花生過敏。", ["我對花生過敏"]),
        ("我個囡叫洛蒂。", ["我個囡叫洛蒂"]),
        ("我鍾意簡短嘅回答。", ["我鍾意簡短嘅回答"]),
    ])
    func aStatementAboutOneselfIsOffered(_ message: String, _ expected: [String]) {
        #expect(Self.texts(message) == expected, "\(message)")
    }

    @Test func aSuggestionKnowsItsCategoryAndWhatItWouldReplace() {
        let home = MemoryExtractor.suggestions(in: "Ich wohne jetzt in Bregenz.").first
        #expect(home?.category == .aboutMe)
        #expect(home?.slotKey == "home")
        let child = MemoryExtractor.suggestions(in: "My daughter is called Lotti.").first
        #expect(child?.category == .people)
        #expect(child?.slotKey == nil)
        let work = MemoryExtractor.suggestions(in: "I work as a nurse.").first
        #expect(work?.category == .work)
        #expect(MemoryExtractor.suggestions(in: "I prefer short answers.").first?.category == .preferences)
        // Never more than three from one message.
        let many = "I live in Lindau. I work as a nurse. I'm vegetarian. I have two kids. I speak German."
        #expect(MemoryExtractor.suggestions(in: many).count == MemoryExtractor.maxSuggestions)
        // What is known already is not offered again.
        #expect(Self.texts("I live in Lindau.", known: ["i live in lindau"]) == [])
    }

    @Test(arguments: [
        // Questions
        "Do I live in Lindau?", "I live in Lindau?", "Ich wohne in Lindau, oder?", "Heiße ich Jonas?", "Where do I work?",
        "Je m'appelle Mara ?", "¿Me llamo Mara?", "Μένω στο Λίνταου;", "リンダウに住んでいますか", "我住在林道吗？",
        // Hypotheticals and wishes
        "If I live in Lindau, how long is the drive to Bregenz?", "Imagine I live in Lindau.", "Suppose my name is Mara.",
        "Angenommen, ich wohne in Bregenz.", "Stell dir vor, ich heiße Mara.", "I wish I lived in Lindau.",
        "Ich würde gern in Lindau wohnen.", "I live in Lindau if the job works out.", "Maybe I work as a nurse next year.",
        "I used to live in Lindau.", "Was wäre, wenn ich Vegetarier bin?", "Si j'habite à Lindau, c'est loin ?",
        "Для примера: я живу в Линдау.", "如果我住在林道。", "もし私がリンダウに住んでいるなら",
        // Quoted or pasted text, and text to work on
        "He said \"I live in Lindau\".", "Sie schrieb: „Ich heiße Mara Lindqvist.“", "> I live in Lindau",
        "Translate into German: I live in Lindau.", "Übersetze ins Englische: Ich heiße Jonas.",
        "Korrigiere bitte: Ich wohne in Lindau seit drei Jahre.", "How do you say I am vegetarian in Italian?",
        "Write an email. I work as a nurse.", "Schreibe einen Brief: Ich wohne in Lindau und suche eine Wohnung.",
        "Subject: Hello\nDear Mara, I live in Lindau now.", "Traduis : je m'appelle Mara.", "翻译：我住在林道。",
        "```\nI live in Lindau\n```",
        // Stories, characters, role play
        "In my story, the hero says: I live in Lindau.", "My character is called Igel-the-Lotti-Rocker.",
        "Let's role-play. I am a pirate and I live in Tortuga.", "Du bist jetzt ein Pirat. Ich heiße Käpt'n Igel.",
        "In meinem Roman wohne ich in Lindau.", "Pretend I work as a detective.", "Rollenspiel: Ich arbeite als Detektiv.",
        // Other people
        "Mara lives in Lindau.", "My friend said he lives in Lindau.", "Er wohnt in Lindau.", "彼は東京に住んでいます。",
        "They live in Lindau and work as nurses.", "Sie wohnen in Lindau und arbeite ist kein Wort.", "My name is spelled with a J.",
        "그는 서울에 살아요.", "Sherlock: I live in Baker Street.",
        // Only true today, or about this conversation
        "I work from home today.", "Ich arbeite heute im Homeoffice.", "I prefer the second option.",
        "Ich mag die zweite Variante lieber.", "I like it.", "I love this idea!", "Ich mag das.",
        // Denials
        "Ich heiße nicht Jonas.", "I'm not from Lindau.", "I don't live in Lindau.",
        // Sensitive: only an explicit "remember" saves these
        "I work for the Green Party.", "Ich arbeite bei der SPD.", "I prefer men.", "I hate Muslims.",
        "My favorite party is the SPD.", "I live on 900 € a month.", "I'm allergic to my antidepressants.",
        "Meine Mutter lebt im Krankenhaus.", "I prefer halal food.", "Ich arbeite als Pfarrer.", "I work as a priest.",
        "I love my church.", "Ich mag keine Politiker.", "My daughter is called Lotti and she has diabetes.",
        // Not statements at all
        "Hello!", "Thanks, that helps.", "What is the capital of France?", "ok", "",
    ])
    func whatMustNotBeOfferedIsNot(_ message: String) {
        #expect(Self.texts(message) == [], "\(message) -> \(Self.texts(message))")
    }

    @Test func pastedTextIsNotTheUserSpeaking() {
        let letter = "Dear team,\n\n" + String(repeating: "This quarter went well and we thank everyone. ", count: 14)
            + "\n\nI live in Lindau and I work as a nurse.\n\nBest regards"
        #expect(letter.count > 600)
        #expect(Self.texts(letter) == [])
        let lines = (1...7).map { "Line \($0): I live in Lindau." }.joined(separator: "\n")
        #expect(Self.texts(lines) == [])
        // A command is acted on, not offered a second time.
        #expect(Self.texts("Remember that I live in Lindau") == [])
        // The app's own marker in front of a question about a document.
        #expect(Self.texts("[Vertrag.pdf] Ich wohne in Lindau. Gilt das für mich?") == ["Ich wohne in Lindau"])
    }

    @Test func aSensitiveClauseIsLeftOutAndTheRestStillOffered() {
        #expect(Self.texts("Ich verdiene 3000 Euro und ich wohne in Lindau.") == ["Ich wohne in Lindau"])
        #expect(Self.texts("I'm vegetarian. I'm also a Muslim.") == ["I'm vegetarian"])
        // Asked for, it is saved all the same.
        #expect(MemoryExtractor.command(in: "Remember that I have diabetes") == .save(text: "I have diabetes", forProject: false))
        #expect(MemoryExtractor.command(in: "Merke dir, dass ich katholisch bin") == .save(text: "ich katholisch bin", forProject: false))
    }

    @Test(arguments: [
        ("I have diabetes", MemoryExtractor.Sensitive.health),
        ("Ich nehme Antidepressiva", .health),
        ("Meine Frau ist schwanger", .health),
        ("J'ai une maladie chronique", .health),
        ("У меня диабет", .health),
        ("我有糖尿病", .health),
        ("私はうつ病です", .health),
        ("I am a Christian", .religion),
        ("Ich bin katholisch", .religion),
        ("Soy musulmán", .religion),
        ("我信佛教", .religion),
        ("I vote for the Greens", .politics),
        ("Ich bin Mitglied der SPD", .politics),
        ("Je suis socialiste", .politics),
        ("I'm gay", .sexuality),
        ("Ich bin lesbisch", .sexuality),
        ("Ich stehe auf Männer", .sexuality),
        ("我是同性恋", .sexuality),
        ("My salary is 4000", .finances),
        ("Ich habe Schulden", .finances),
        ("I earn 50 $ an hour", .finances),
        ("Mein Kontostand ist niedrig", .finances),
        ("給料は30万円です", .finances),
    ])
    func whatIsSensitiveIsRecognised(_ text: String, _ category: MemoryExtractor.Sensitive) {
        #expect(MemoryExtractor.sensitiveCategory(of: text) == category, "\(text)")
    }

    @Test(arguments: [
        "I'm allergic to peanuts", "I'm vegetarian", "Ich heiße Christian", "My name is Christina Lindqvist",
        "I live in Lindau", "I work as a nurse", "Ich mag grüne Äpfel", "I prefer short answers", "Ich wandere gern",
        "My daughter is called Lotti", "I speak German and English", "Ich glaube, das passt",
    ])
    func whatIsNotSensitiveIsLeftAlone(_ text: String) {
        #expect(MemoryExtractor.sensitiveCategory(of: text) == nil, "\(text)")
    }

    // MARK: - The model's list

    @Test func theModelsListIsReadWhateverShapeItHas() {
        let bullets = """
        - The user's name is Jonas von Halden
        - Lives in Lindau
        * Prefers short answers
        """
        let read = MemoryExtractor.candidates(fromModelAnswer: bullets)
        #expect(read.map(\.text) == ["The user's name is Jonas von Halden", "Lives in Lindau", "Prefers short answers"])
        #expect(read.first?.category == .aboutMe)
        #expect(read.first?.slotKey == "name")

        let numbered = """
        Here are the facts worth remembering:

        1. **Name:** Jonas
        2. Works as a nurse.
        3) "Has two kids"
        """
        #expect(MemoryExtractor.candidates(fromModelAnswer: numbered).map(\.text) == ["Name: Jonas", "Works as a nurse.", "Has two kids"])

        let inline = "1. Lives in Lindau 2. Works as a nurse 3. Has two kids"
        #expect(MemoryExtractor.candidates(fromModelAnswer: inline).map(\.text) == ["Lives in Lindau", "Works as a nurse", "Has two kids"])

        let json = "[\"I live in Lindau\", \"I'm vegetarian\"]"
        #expect(MemoryExtractor.candidates(fromModelAnswer: json).map(\.text) == ["I live in Lindau", "I'm vegetarian"])

        let reasoning = "<think>The user mentioned Lindau twice.\n- maybe a fact</think>\n- Der Nutzer wohnt in Lindau"
        let german = MemoryExtractor.candidates(fromModelAnswer: reasoning)
        #expect(german.map(\.text) == ["Der Nutzer wohnt in Lindau"])
        #expect(german.first?.slotKey == "home")
    }

    @Test(arguments: ["NONE", "None.", "none", "- NONE", "Keine.", "Nichts", "Nothing to remember.", "なし", "无", "", "   \n "])
    func nothingIsReadAsNothing(_ answer: String) {
        #expect(MemoryExtractor.candidates(fromModelAnswer: answer) == [], "\(answer)")
    }

    @Test func theModelsListIsFiltered() {
        let answer = """
        - Lives in Lindau
        - Has diabetes
        - lives in lindau.
        - Is the user vegetarian?
        - I'm vegetarian
        - \(String(repeating: "A very long line that is not a fact. ", count: 8))
        - ok
        - Votes for the Greens
        - Works as a nurse
        """
        let read = MemoryExtractor.candidates(fromModelAnswer: answer, known: ["I'm vegetarian"])
        #expect(read.map(\.text) == ["Lives in Lindau", "Works as a nurse"])
        let many = (1...20).map { "- Fact number \($0) about the user" }.joined(separator: "\n")
        #expect(MemoryExtractor.candidates(fromModelAnswer: many).count == 6)
        #expect(MemoryExtractor.candidates(fromModelAnswer: many, limit: 3).count == 3)
    }

    @Test func everyPatternOfTheTablesCompiles() {
        #expect(MemoryExtractor.brokenPatterns == [])
    }
}
