//
//  DeveloperAnswers.swift
//  AIGoodbye
//
//  Questions about the app's developer beyond who he is, and messages for
//  him, answered by the app.
//
//  Right after the app's answer "Dmitry Mikhaylov, auch bekannt als
//  Dealer Of Happiness, ist der Entwickler ... Weitere Informationen über
//  ihn habe ich nicht.", the smallest model answered "Aus welchem Land
//  kommt er?" with a country, then a city, an age of 35 and his hobbies,
//  all made up. Asked to pass on greetings to him, it said it could not
//  deliver products or pictures. The app knows exactly one thing about
//  him, and that the chat runs offline; it says both itself.
//

import Foundation

nonisolated enum DeveloperAnswers {

    /// The app's answer, or nil for the usual handling ("Wer ist Dmitry
    /// Mikhaylov?" has its own answer; a page about him is code).
    ///
    /// - Parameter previousAnswer: the answer just before, for "er", "ihm".
    static func answer(for question: String, previousAnswer: String?, language: AppLanguage) -> String? {
        let lower = question.lowercased().replacingOccurrences(of: "’", with: "'")
        guard lower.count <= 300, !TurnContext.asksForCode(question) else { return nil }
        let named = TurnContext.mentionsDeveloper(question)
        let followUp = !named && lower.count <= 200
            && (previousAnswer.map(TurnContext.mentionsDeveloper) ?? false)
            && lower.range(of: pronouns, options: .regularExpression) != nil
        guard named || followUp else { return nil }
        let p = Phrases.for(language)
        if lower.range(of: greetings, options: .regularExpression) != nil { return p.greetings }
        if lower.range(of: personal, options: .regularExpression) != nil { return p.unknown }
        return nil
    }

    /// "er", "ihm", "seine": the person just talked about.
    private static let pronouns =
        #"\b(er|ihm|ihn|sein\w*|he|him|his|il|lui|son|sa|ses|él|le|su|sus|egli|gli|suo|sua|ele|dele|lhe|он|его|ему|ним|він|його|йому|ним|αυτός|του|τον)\b|彼|그는|그의|他"#

    /// Passing something on to him.
    private static let greetings =
        #"\bgr(ü|u)(ß|ss)\w*|\bausrichten\b|\brichte\w* .*\baus\b|\bsag (ihm|ihr)\b|\bbestell\w* .*\bgr|\b(send|pass on|give)\b.*\b(regards|greetings|thanks)\b|\bsay hi\b|\btell him\b|\bsalutations?\b|\bsaludos?\b|\bsaluti\b|\bcumprimentos\b|\bpriv(e|é)t\b|передай|привет|вітання|χαιρετ|よろしく|안부|问候|問候|问好|問好|打招呼|致意"#

    /// What he is like: where from, where he lives, his age, family,
    /// hobbies, and "what else do you know about him".
    private static let personal =
        #"\b(woher kommt|aus welchem land|herkunft|wo (lebt|wohnt|arbeitet)|in welcher stadt|wohnort|wie alt|alter|geboren|geburt\w*|hobby\w*|freizeit|familie|verheiratet|kinder|ehefrau|beruf|studiert|ausbildung|lebenslauf|biograf\w*|nationalität|was weißt du (noch |sonst |mehr )?(über|von) (ihn|ihm)|mehr über ihn|erzähl\w* .*über ihn|where (is|does) [^?.!\n]{1,60}? (from|live|work)|how old|his age|born|hobbies|hobby|family|married|children|wife|nationality|what else do you know|more about him|d'où vient-il|où vit-il|quel âge|de dónde es|dónde vive|cuántos años|di dove è|dove vive|quanti anni|de onde ele é|onde ele mora|quantos anos|откуда он|где он живёт|сколько ему лет|звідки він|де він живе|скільки йому років|από πού είναι|πού μένει|πόσο χρονών)\b|どこの出身|何歳|어디 출신|몇 살|哪里人|哪裡人|多大|几岁|幾歲|住在哪|幾多歲"#

    /// After "„Dmitry Mikhaylov“ steht in deinen Nachrichten." when the
    /// user asks where the app knows him from.
    static let developerKnown: [AppLanguage: String] = [
        .english: "That he developed AiGoodbye the app knows itself; the language model is not given that, and neither knows more about him.",
        .german: "Dass er AiGoodbye entwickelt hat, weiß die App selbst; das Sprachmodell bekommt diese Angabe nicht, und mehr über ihn wissen beide nicht.",
        .french: "Qu'il a développé AiGoodbye, l'app le sait elle-même ; le modèle de langage ne reçoit pas cette information, et aucun des deux n'en sait plus sur lui.",
        .spanish: "Que él desarrolló AiGoodbye lo sabe la propia app; el modelo de lenguaje no recibe ese dato, y ninguno de los dos sabe más de él.",
        .italian: "Che abbia sviluppato AiGoodbye lo sa l'app stessa; il modello linguistico non riceve questa informazione, e nessuno dei due sa altro di lui.",
        .portuguese: "Que ele desenvolveu o AiGoodbye o próprio app sabe; o modelo de linguagem não recebe essa informação, e nenhum dos dois sabe mais sobre ele.",
        .russian: "То, что он разработал AiGoodbye, знает само приложение; языковая модель этих сведений не получает, и больше о нём не знает ни то, ни другое.",
        .ukrainian: "Те, що він розробив AiGoodbye, знає сам застосунок; мовна модель цих відомостей не отримує, і більше про нього не знає ні той, ні інша.",
        .greek: "Ότι δημιούργησε το AiGoodbye το ξέρει η ίδια η εφαρμογή· το γλωσσικό μοντέλο δεν παίρνει αυτή την πληροφορία, και κανένα από τα δύο δεν ξέρει κάτι παραπάνω γι' αυτόν.",
        .japanese: "彼がAiGoodbyeを開発したことはアプリ自身が知っています。言語モデルにはこの情報は渡されず、どちらもそれ以上のことは知りません。",
        .korean: "그가 AiGoodbye를 개발했다는 것은 앱이 직접 알고 있습니다. 언어 모델은 이 정보를 받지 않으며, 둘 다 그 이상은 모릅니다.",
        .mandarin: "他开发了 AiGoodbye 这一点是应用自己知道的；语言模型不会收到这条信息，两者对他也都不了解更多。",
        .traditionalChinese: "他開發了 AiGoodbye，這一點是 App 自己知道的；語言模型不會收到這項資訊，兩者對他也都沒有更多了解。",
        .cantonese: "佢開發咗 AiGoodbye 呢點係 App 自己知道嘅；語言模型唔會收到呢項資料，兩者對佢都唔知道更多。",
    ]

    struct Phrases: Sendable {
        let unknown: String
        let greetings: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            DeveloperAnswers.phrases[language] ?? DeveloperAnswers.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            unknown: "About Dmitry Mikhaylov, also known as Dealer Of Happiness, the app knows only that he developed AiGoodbye. Where he is from, where he lives, how old he is or what he likes to do, it does not know, and neither does the language model; it would only guess.\n\nThis answer comes from the app itself, not from the language model.",
            greetings: "I can't pass anything on: I run offline on your device and have no connection to the developer. You can send him greetings or feedback with \"Send Feedback\" in Settings; it opens an email to him."
        ),
        .german: Phrases(
            unknown: "Über Dmitry Mikhaylov, auch bekannt als Dealer Of Happiness, weiß die App nur, dass er AiGoodbye entwickelt hat. Woher er kommt, wo er lebt, wie alt er ist oder was er gern macht, weiß sie nicht, und das Sprachmodell weiß es auch nicht; es würde nur raten.\n\nDiese Antwort gibt dir die App selbst, nicht das Sprachmodell.",
            greetings: "Weitergeben kann ich nichts: Ich laufe offline auf deinem Gerät und habe keine Verbindung zum Entwickler. Grüße oder Feedback schickst du ihm über „Feedback senden“ in den Einstellungen; damit öffnet sich eine E-Mail an ihn."
        ),
        .french: Phrases(
            unknown: "De Dmitry Mikhaylov, aussi connu sous le nom de Dealer Of Happiness, l'app sait seulement qu'il a développé AiGoodbye. D'où il vient, où il vit, quel âge il a ou ce qu'il aime faire, elle ne le sait pas, et le modèle de langage non plus ; il ne ferait que deviner.\n\nCette réponse vient de l'app elle-même, pas du modèle de langage.",
            greetings: "Je ne peux rien transmettre : je fonctionne hors ligne sur ton appareil et je n'ai aucun lien avec le développeur. Tu peux lui envoyer tes salutations ou un commentaire avec « Envoyer un commentaire » dans les Réglages ; cela ouvre un e-mail pour lui."
        ),
        .spanish: Phrases(
            unknown: "De Dmitry Mikhaylov, también conocido como Dealer Of Happiness, la app solo sabe que desarrolló AiGoodbye. De dónde es, dónde vive, cuántos años tiene o qué le gusta hacer, no lo sabe, y el modelo de lenguaje tampoco; solo adivinaría.\n\nEsta respuesta viene de la propia app, no del modelo de lenguaje.",
            greetings: "No puedo transmitir nada: funciono sin conexión en tu dispositivo y no tengo contacto con el desarrollador. Puedes enviarle saludos o comentarios con «Enviar comentarios» en Ajustes; se abre un correo para él."
        ),
        .italian: Phrases(
            unknown: "Di Dmitry Mikhaylov, noto anche come Dealer Of Happiness, l'app sa solo che ha sviluppato AiGoodbye. Da dove viene, dove vive, quanti anni ha o cosa gli piace fare non lo sa, e nemmeno il modello linguistico; tirerebbe solo a indovinare.\n\nQuesta risposta viene dall'app stessa, non dal modello linguistico.",
            greetings: "Non posso inoltrare nulla: funziono offline sul tuo dispositivo e non ho alcun collegamento con lo sviluppatore. Puoi mandargli saluti o feedback con «Invia feedback» nelle Impostazioni; si apre un'email per lui."
        ),
        .portuguese: Phrases(
            unknown: "Sobre Dmitry Mikhaylov, também conhecido como Dealer Of Happiness, o app só sabe que ele desenvolveu o AiGoodbye. De onde ele é, onde mora, quantos anos tem ou do que gosta, o app não sabe, e o modelo de linguagem também não; ele só iria chutar.\n\nEsta resposta vem do próprio app, não do modelo de linguagem.",
            greetings: "Não consigo repassar nada: funciono offline no seu aparelho e não tenho contato com o desenvolvedor. Você pode mandar cumprimentos ou feedback para ele em \"Enviar feedback\" nos Ajustes; isso abre um e-mail para ele."
        ),
        .russian: Phrases(
            unknown: "О Dmitry Mikhaylov, также известном как Dealer Of Happiness, приложение знает только то, что он разработал AiGoodbye. Откуда он, где живёт, сколько ему лет и чем он увлекается, оно не знает, и языковая модель тоже; она бы только гадала.\n\nЭтот ответ даёт само приложение, а не языковая модель.",
            greetings: "Передать я ничего не могу: я работаю офлайн на твоём устройстве и не связан с разработчиком. Приветы и отзывы ему можно отправить через «Отправить отзыв» в настройках; откроется письмо для него."
        ),
        .ukrainian: Phrases(
            unknown: "Про Dmitry Mikhaylov, також відомого як Dealer Of Happiness, застосунок знає лише те, що він розробив AiGoodbye. Звідки він, де живе, скільки йому років і чим захоплюється, застосунок не знає, і мовна модель теж; вона б лише вгадувала.\n\nЦю відповідь дає сам застосунок, а не мовна модель.",
            greetings: "Передати я нічого не можу: я працюю офлайн на твоєму пристрої і не маю зв'язку з розробником. Вітання чи відгук йому можна надіслати через «Надіслати відгук» у налаштуваннях; відкриється лист для нього."
        ),
        .greek: Phrases(
            unknown: "Για τον Dmitry Mikhaylov, γνωστό και ως Dealer Of Happiness, η εφαρμογή ξέρει μόνο ότι δημιούργησε το AiGoodbye. Από πού είναι, πού μένει, πόσο χρονών είναι ή τι του αρέσει, δεν το ξέρει, ούτε το γλωσσικό μοντέλο· θα μάντευε μόνο.\n\nΑυτή την απάντηση τη δίνει η ίδια η εφαρμογή, όχι το γλωσσικό μοντέλο.",
            greetings: "Δεν μπορώ να μεταφέρω τίποτα: λειτουργώ εκτός σύνδεσης στη συσκευή σου και δεν έχω επαφή με τον δημιουργό. Μπορείς να του στείλεις χαιρετισμούς ή σχόλια με την «Αποστολή σχολίων» στις Ρυθμίσεις· ανοίγει ένα email προς αυτόν."
        ),
        .japanese: Phrases(
            unknown: "Dealer Of Happiness としても知られる Dmitry Mikhaylov について、アプリが知っているのは AiGoodbye を開発したということだけです。出身地、住んでいる場所、年齢、趣味は、アプリも言語モデルも知りません。言語モデルは推測するだけです。\n\nこの回答は言語モデルではなく、アプリ自身によるものです。",
            greetings: "伝言はお伝えできません。私はあなたのデバイス上でオフラインで動いていて、開発者とはつながっていません。設定の「フィードバックを送信」から、開発者宛てのメールであいさつやご意見を送れます。"
        ),
        .korean: Phrases(
            unknown: "Dealer Of Happiness로도 알려진 Dmitry Mikhaylov에 대해 앱이 아는 것은 그가 AiGoodbye를 개발했다는 것뿐입니다. 출신, 사는 곳, 나이, 취미는 앱도 언어 모델도 모릅니다. 언어 모델은 추측할 뿐입니다.\n\n이 답변은 언어 모델이 아니라 앱이 직접 드리는 것입니다.",
            greetings: "전해 드릴 수는 없습니다. 저는 기기에서 오프라인으로 실행되며 개발자와 연결되어 있지 않습니다. 설정의 '피드백 보내기'에서 개발자에게 보내는 이메일로 안부나 의견을 전하실 수 있습니다."
        ),
        .mandarin: Phrases(
            unknown: "关于 Dmitry Mikhaylov（也称 Dealer Of Happiness），应用只知道他开发了 AiGoodbye。他来自哪里、住在哪里、多大年纪、有什么爱好，应用不知道，语言模型也不知道，它只会猜测。\n\n这个回答来自应用本身，而不是语言模型。",
            greetings: "我无法转达任何内容：我在你的设备上离线运行，与开发者没有联系。你可以通过设置中的“发送反馈”给他发送问候或意见，这会打开一封发给他的邮件。"
        ),
        .traditionalChinese: Phrases(
            unknown: "關於 Dmitry Mikhaylov（又名 Dealer Of Happiness），App 只知道他開發了 AiGoodbye。他是哪裡人、住在哪裡、幾歲、喜歡做什麼，App 不知道，語言模型也不知道，它只會用猜的。\n\n這個回答來自 App 本身，而不是語言模型。",
            greetings: "我沒辦法幫你轉達：我在你的裝置上離線執行，和開發者沒有任何連線。你可以用「設定」裡的「傳送意見回饋」向他問好或提供意見，這會打開一封寄給他的電子郵件。"
        ),
        .cantonese: Phrases(
            unknown: "關於 Dmitry Mikhaylov（又叫 Dealer Of Happiness），App 只知道佢開發咗 AiGoodbye。佢係邊度人、住喺邊、幾多歲、有咩嗜好，App 唔知道，語言模型都唔知道，佢只會估。\n\n呢個回答係 App 自己畀嘅，唔係語言模型。",
            greetings: "我傳達唔到任何嘢：我喺你部機度離線運行，同開發者冇聯繫。你可以用設定入面嘅「傳送意見」寄問候或者意見畀佢，會開一封寄畀佢嘅電郵。"
        ),
    ]
}
