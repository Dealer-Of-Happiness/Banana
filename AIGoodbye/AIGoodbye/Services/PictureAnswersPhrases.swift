//
//  PictureAnswersPhrases.swift
//  AIGoodbye
//
//  The sentences of `PictureAnswers`, in every app language.
//

import Foundation

nonisolated extension PictureAnswers {

    struct Phrases: Sendable {
        let textIntro: String
        let symbolsNote: String
        let readByApp: String
        /// "{name}" in the language's quotation marks.
        let quoteTemplate: String
        let inPictureTemplate: String
        let inDocumentTemplate: String
        let inMessagesTemplate: String
        let inChatTemplate: String
        /// Not in the picture's text (or, without a picture, the messages).
        let notInPicture: String
        let notInMessages: String
        /// What the developer's name in an answer came from.
        let developerReason: String
        let addedReason: String
        let fromApp: String

        func quote(_ name: String) -> String { quoteTemplate.replacingOccurrences(of: "{name}", with: name) }
        func inPicture(_ q: String) -> String { inPictureTemplate.replacingOccurrences(of: "{name}", with: q) }
        func inDocument(_ q: String) -> String { inDocumentTemplate.replacingOccurrences(of: "{name}", with: q) }
        func inMessages(_ q: String) -> String { inMessagesTemplate.replacingOccurrences(of: "{name}", with: q) }
        func inChat(_ q: String) -> String { inChatTemplate.replacingOccurrences(of: "{name}", with: q) }
        func developer(_ q: String, picture: Bool) -> String {
            (picture ? notInPicture : notInMessages).replacingOccurrences(of: "{name}", with: q) + " " + developerReason
        }
        func added(_ q: String, picture: Bool) -> String {
            (picture ? notInPicture : notInMessages).replacingOccurrences(of: "{name}", with: q) + " " + addedReason
        }

        static func `for`(_ language: AppLanguage) -> Phrases {
            PictureAnswers.phrases[language] ?? PictureAnswers.phrases[.english]!
        }
    }

    /// Before the app's own words about itself, when a picture in the chat
    /// shows AiGoodbye and the user asks about "this app".
    static let ownAppIntros: [AppLanguage: String] = [
        .english: "The picture is about AiGoodbye, this app. What follows is not from the picture; the app tells you about itself:",
        .german: "Im Bild geht es um AiGoodbye, also um diese App. Das Folgende steht nicht im Bild; die App sagt es dir selbst:",
        .french: "L'image parle d'AiGoodbye, cette app. Ce qui suit ne vient pas de l'image ; l'app te le dit elle-même :",
        .spanish: "La imagen trata de AiGoodbye, esta app. Lo siguiente no está en la imagen; te lo dice la propia app:",
        .italian: "L'immagine riguarda AiGoodbye, questa app. Quanto segue non è nell'immagine; te lo dice l'app stessa:",
        .portuguese: "A imagem é sobre o AiGoodbye, este app. O que vem a seguir não está na imagem; é o próprio app que diz:",
        .russian: "На изображении речь об AiGoodbye, то есть об этом приложении. Дальше не из изображения, это говорит само приложение:",
        .ukrainian: "На зображенні йдеться про AiGoodbye, тобто про цей застосунок. Далі не із зображення, це каже сам застосунок:",
        .greek: "Η εικόνα αφορά το AiGoodbye, αυτή την εφαρμογή. Τα παρακάτω δεν είναι από την εικόνα· σ' τα λέει η ίδια η εφαρμογή:",
        .japanese: "画像はこのアプリ、AiGoodbyeについてのものです。以下は画像の内容ではなく、アプリ自身による説明です：",
        .korean: "이미지는 이 앱, AiGoodbye에 관한 것입니다. 아래 내용은 이미지가 아니라 앱이 직접 알려 드리는 것입니다:",
        .mandarin: "图片讲的是 AiGoodbye，也就是这个应用。以下内容不是来自图片，而是应用自己的介绍：",
        .traditionalChinese: "這張圖片和 AiGoodbye 有關，也就是這個 App。以下內容不是來自圖片，而是 App 對自己的介紹：",
        .cantonese: "張圖講緊 AiGoodbye，即係呢個 App。以下內容唔係嚟自張圖，而係 App 自己嘅介紹：",
    ]

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            textIntro: "The picture says, as your device's text recognition read it:",
            symbolsNote: "Stars, symbols and images are not text and are left out here.",
            readByApp: "The app read this text itself, not the language model.",
            quoteTemplate: "\"{name}\"",
            inPictureTemplate: "{name} is in the picture; the text recognition reads it there.",
            inDocumentTemplate: "{name} is in the document in this chat.",
            inMessagesTemplate: "{name} is in one of your messages.",
            inChatTemplate: "{name} appeared earlier in this chat.",
            notInPicture: "{name} is neither in the picture's text nor in your messages.",
            notInMessages: "{name} is neither in your messages nor in a document.",
            developerReason: "It is the name of AiGoodbye's developer: the language model knew it from the details about the app it used to get with every conversation, and wrongly put it into the answer. The language model no longer gets that detail.",
            addedReason: "The language model added it on its own, from its training or made up; don't rely on it.",
            fromApp: "This answer comes from the app itself, not from the language model."
        ),
        .german: Phrases(
            textIntro: "Im Bild steht, so wie die Texterkennung deines Geräts es gelesen hat:",
            symbolsNote: "Sterne, Symbole und Bilder sind keine Schrift und fehlen hier.",
            readByApp: "Diesen Text hat die App selbst gelesen, nicht das Sprachmodell.",
            quoteTemplate: "„{name}“",
            inPictureTemplate: "{name} steht im Bild; die Texterkennung liest es dort.",
            inDocumentTemplate: "{name} steht im Dokument in diesem Chat.",
            inMessagesTemplate: "{name} steht in einer deiner Nachrichten.",
            inChatTemplate: "{name} stand weiter oben in diesem Chat.",
            notInPicture: "{name} steht weder im Text des Bildes noch in deinen Nachrichten.",
            notInMessages: "{name} steht weder in deinen Nachrichten noch in einem Dokument.",
            developerReason: "Das ist der Name des Entwicklers von AiGoodbye: Das Sprachmodell kannte ihn aus den Angaben über die App, die es bisher zu jeder Unterhaltung bekam, und hat ihn fälschlich in die Antwort übernommen. Diese Angabe bekommt das Sprachmodell nicht mehr.",
            addedReason: "Das Sprachmodell hat das selbst ergänzt, aus seinem Training oder ausgedacht; verlass dich nicht darauf.",
            fromApp: "Diese Antwort gibt dir die App selbst, nicht das Sprachmodell."
        ),
        .french: Phrases(
            textIntro: "L'image dit, tel que la reconnaissance de texte de ton appareil l'a lu :",
            symbolsNote: "Les étoiles, symboles et images ne sont pas du texte et ne figurent pas ici.",
            readByApp: "C'est l'app qui a lu ce texte, pas le modèle de langage.",
            quoteTemplate: "« {name} »",
            inPictureTemplate: "{name} figure dans l'image ; la reconnaissance de texte le lit là.",
            inDocumentTemplate: "{name} figure dans le document de cette conversation.",
            inMessagesTemplate: "{name} figure dans un de tes messages.",
            inChatTemplate: "{name} apparaissait plus haut dans cette conversation.",
            notInPicture: "{name} ne figure ni dans le texte de l'image ni dans tes messages.",
            notInMessages: "{name} ne figure ni dans tes messages ni dans un document.",
            developerReason: "C'est le nom du développeur d'AiGoodbye : le modèle de langage le connaissait par les informations sur l'app qu'il recevait jusqu'ici à chaque conversation, et l'a mis à tort dans la réponse. Le modèle de langage ne reçoit plus cette information.",
            addedReason: "Le modèle de langage l'a ajouté de lui-même, d'après son entraînement ou inventé ; ne t'y fie pas.",
            fromApp: "Cette réponse vient de l'app elle-même, pas du modèle de langage."
        ),
        .spanish: Phrases(
            textIntro: "La imagen dice, tal como lo leyó el reconocimiento de texto de tu dispositivo:",
            symbolsNote: "Las estrellas, los símbolos y las imágenes no son texto y no aparecen aquí.",
            readByApp: "Este texto lo leyó la app, no el modelo de lenguaje.",
            quoteTemplate: "«{name}»",
            inPictureTemplate: "{name} está en la imagen; el reconocimiento de texto lo lee ahí.",
            inDocumentTemplate: "{name} está en el documento de este chat.",
            inMessagesTemplate: "{name} está en uno de tus mensajes.",
            inChatTemplate: "{name} apareció antes en este chat.",
            notInPicture: "{name} no está ni en el texto de la imagen ni en tus mensajes.",
            notInMessages: "{name} no está ni en tus mensajes ni en un documento.",
            developerReason: "Es el nombre del desarrollador de AiGoodbye: el modelo de lenguaje lo conocía por los datos sobre la app que recibía hasta ahora en cada conversación, y lo puso por error en la respuesta. El modelo de lenguaje ya no recibe ese dato.",
            addedReason: "El modelo de lenguaje lo añadió por su cuenta, de su entrenamiento o inventado; no te fíes de ello.",
            fromApp: "Esta respuesta viene de la propia app, no del modelo de lenguaje."
        ),
        .italian: Phrases(
            textIntro: "Nell'immagine c'è scritto, come l'ha letto il riconoscimento del testo del tuo dispositivo:",
            symbolsNote: "Stelle, simboli e immagini non sono testo e qui mancano.",
            readByApp: "Questo testo l'ha letto l'app, non il modello linguistico.",
            quoteTemplate: "«{name}»",
            inPictureTemplate: "{name} è nell'immagine; il riconoscimento del testo lo legge lì.",
            inDocumentTemplate: "{name} è nel documento di questa chat.",
            inMessagesTemplate: "{name} è in uno dei tuoi messaggi.",
            inChatTemplate: "{name} compariva più sopra in questa chat.",
            notInPicture: "{name} non è né nel testo dell'immagine né nei tuoi messaggi.",
            notInMessages: "{name} non è né nei tuoi messaggi né in un documento.",
            developerReason: "È il nome dello sviluppatore di AiGoodbye: il modello linguistico lo conosceva dalle informazioni sull'app che finora riceveva a ogni conversazione, e l'ha messo per errore nella risposta. Il modello linguistico non riceve più questa informazione.",
            addedReason: "Il modello linguistico l'ha aggiunto da sé, dal suo addestramento o inventato; non fidarti.",
            fromApp: "Questa risposta viene dall'app stessa, non dal modello linguistico."
        ),
        .portuguese: Phrases(
            textIntro: "Na imagem está escrito, como o reconhecimento de texto do seu aparelho leu:",
            symbolsNote: "Estrelas, símbolos e imagens não são texto e não aparecem aqui.",
            readByApp: "Este texto foi lido pelo próprio app, não pelo modelo de linguagem.",
            quoteTemplate: "\"{name}\"",
            inPictureTemplate: "{name} está na imagem; o reconhecimento de texto lê isso lá.",
            inDocumentTemplate: "{name} está no documento desta conversa.",
            inMessagesTemplate: "{name} está em uma das suas mensagens.",
            inChatTemplate: "{name} apareceu antes nesta conversa.",
            notInPicture: "{name} não está nem no texto da imagem nem nas suas mensagens.",
            notInMessages: "{name} não está nem nas suas mensagens nem em um documento.",
            developerReason: "É o nome do desenvolvedor do AiGoodbye: o modelo de linguagem o conhecia pelas informações sobre o app que recebia até agora em cada conversa, e o colocou por engano na resposta. O modelo de linguagem não recebe mais essa informação.",
            addedReason: "O modelo de linguagem acrescentou isso por conta própria, do treinamento ou inventado; não confie nisso.",
            fromApp: "Esta resposta vem do próprio app, não do modelo de linguagem."
        ),
        .russian: Phrases(
            textIntro: "На изображении написано, как это прочитало распознавание текста на устройстве:",
            symbolsNote: "Звёзды, значки и картинки не являются текстом, их здесь нет.",
            readByApp: "Этот текст прочитало само приложение, а не языковая модель.",
            quoteTemplate: "«{name}»",
            inPictureTemplate: "{name} есть на изображении; распознавание текста читает это там.",
            inDocumentTemplate: "{name} есть в документе этого чата.",
            inMessagesTemplate: "{name} есть в одном из твоих сообщений.",
            inChatTemplate: "{name} встречалось выше в этом чате.",
            notInPicture: "{name} нет ни в тексте изображения, ни в твоих сообщениях.",
            notInMessages: "{name} нет ни в твоих сообщениях, ни в документе.",
            developerReason: "Это имя разработчика AiGoodbye: языковая модель знала его из сведений о приложении, которые раньше получала в каждом разговоре, и по ошибке вставила его в ответ. Теперь языковая модель этих сведений не получает.",
            addedReason: "Языковая модель добавила это сама, из своего обучения или выдумала; не полагайся на это.",
            fromApp: "Этот ответ даёт само приложение, а не языковая модель."
        ),
        .ukrainian: Phrases(
            textIntro: "На зображенні написано, як це прочитало розпізнавання тексту на пристрої:",
            symbolsNote: "Зірки, значки й картинки не є текстом, тут їх немає.",
            readByApp: "Цей текст прочитав сам застосунок, а не мовна модель.",
            quoteTemplate: "«{name}»",
            inPictureTemplate: "{name} є на зображенні; розпізнавання тексту читає це там.",
            inDocumentTemplate: "{name} є в документі цього чату.",
            inMessagesTemplate: "{name} є в одному з твоїх повідомлень.",
            inChatTemplate: "{name} траплялося вище в цьому чаті.",
            notInPicture: "{name} немає ні в тексті зображення, ні в твоїх повідомленнях.",
            notInMessages: "{name} немає ні в твоїх повідомленнях, ні в документі.",
            developerReason: "Це ім'я розробника AiGoodbye: мовна модель знала його з відомостей про застосунок, які досі отримувала в кожній розмові, і помилково вставила його у відповідь. Тепер мовна модель цих відомостей не отримує.",
            addedReason: "Мовна модель додала це сама, зі свого навчання або вигадала; не покладайся на це.",
            fromApp: "Цю відповідь дає сам застосунок, а не мовна модель."
        ),
        .greek: Phrases(
            textIntro: "Στην εικόνα γράφει, όπως το διάβασε η αναγνώριση κειμένου της συσκευής σου:",
            symbolsNote: "Τα αστέρια, τα σύμβολα και οι εικόνες δεν είναι κείμενο και λείπουν εδώ.",
            readByApp: "Αυτό το κείμενο το διάβασε η ίδια η εφαρμογή, όχι το γλωσσικό μοντέλο.",
            quoteTemplate: "«{name}»",
            inPictureTemplate: "Το {name} υπάρχει στην εικόνα· η αναγνώριση κειμένου το διαβάζει εκεί.",
            inDocumentTemplate: "Το {name} υπάρχει στο έγγραφο αυτής της συζήτησης.",
            inMessagesTemplate: "Το {name} υπάρχει σε ένα από τα μηνύματά σου.",
            inChatTemplate: "Το {name} εμφανίστηκε πιο πάνω σε αυτή τη συζήτηση.",
            notInPicture: "Το {name} δεν υπάρχει ούτε στο κείμενο της εικόνας ούτε στα μηνύματά σου.",
            notInMessages: "Το {name} δεν υπάρχει ούτε στα μηνύματά σου ούτε σε κάποιο έγγραφο.",
            developerReason: "Είναι το όνομα του δημιουργού του AiGoodbye: το γλωσσικό μοντέλο το ήξερε από τις πληροφορίες για την εφαρμογή που έπαιρνε μέχρι τώρα σε κάθε συζήτηση, και το έβαλε λάθος στην απάντηση. Το γλωσσικό μοντέλο δεν παίρνει πια αυτή την πληροφορία.",
            addedReason: "Το γλωσσικό μοντέλο το πρόσθεσε μόνο του, από την εκπαίδευσή του ή το επινόησε· μη βασίζεσαι σε αυτό.",
            fromApp: "Αυτή την απάντηση τη δίνει η ίδια η εφαρμογή, όχι το γλωσσικό μοντέλο."
        ),
        .japanese: Phrases(
            textIntro: "画像には次のように書かれています（デバイスの文字認識が読み取ったとおり）：",
            symbolsNote: "星、記号、画像は文字ではないため、ここには含まれません。",
            readByApp: "この文字は言語モデルではなく、アプリ自身が読み取りました。",
            quoteTemplate: "「{name}」",
            inPictureTemplate: "{name}は画像の中にあります。文字認識がそこで読み取っています。",
            inDocumentTemplate: "{name}はこのチャットの書類にあります。",
            inMessagesTemplate: "{name}はあなたのメッセージの中にあります。",
            inChatTemplate: "{name}はこのチャットの前のほうに出てきました。",
            notInPicture: "{name}は画像の文字にも、あなたのメッセージにもありません。",
            notInMessages: "{name}はあなたのメッセージにも、書類にもありません。",
            developerReason: "これはAiGoodbyeの開発者の名前です。言語モデルは、これまで会話ごとに受け取っていたアプリについての情報からこの名前を知っていて、誤って回答に入れました。今は言語モデルにこの情報を渡していません。",
            addedReason: "言語モデルが学習内容から、または作り話として自分で付け加えたものです。信用しないでください。",
            fromApp: "この回答は言語モデルではなく、アプリ自身によるものです。"
        ),
        .korean: Phrases(
            textIntro: "이미지에는 기기의 텍스트 인식이 읽은 그대로 다음과 같이 적혀 있습니다:",
            symbolsNote: "별, 기호, 그림은 글자가 아니어서 여기에는 없습니다.",
            readByApp: "이 텍스트는 언어 모델이 아니라 앱이 직접 읽었습니다.",
            quoteTemplate: "'{name}'",
            inPictureTemplate: "{name}은(는) 이미지에 있습니다. 텍스트 인식이 거기서 읽습니다.",
            inDocumentTemplate: "{name}은(는) 이 채팅의 문서에 있습니다.",
            inMessagesTemplate: "{name}은(는) 보내신 메시지 중에 있습니다.",
            inChatTemplate: "{name}은(는) 이 채팅의 앞부분에 나왔습니다.",
            notInPicture: "{name}은(는) 이미지의 텍스트에도, 보내신 메시지에도 없습니다.",
            notInMessages: "{name}은(는) 보내신 메시지에도, 문서에도 없습니다.",
            developerReason: "AiGoodbye 개발자의 이름입니다. 언어 모델은 지금까지 대화마다 받던 앱 정보에서 이 이름을 알고 있었고, 실수로 답변에 넣었습니다. 이제 언어 모델은 이 정보를 받지 않습니다.",
            addedReason: "언어 모델이 학습한 내용에서 가져오거나 지어내서 스스로 덧붙인 것입니다. 믿지 마세요.",
            fromApp: "이 답변은 언어 모델이 아니라 앱이 직접 드리는 것입니다."
        ),
        .mandarin: Phrases(
            textIntro: "图片中写着（按设备的文字识别读取的原样）：",
            symbolsNote: "星星、符号和图片不是文字，这里没有列出。",
            readByApp: "这段文字是应用自己读取的，不是语言模型。",
            quoteTemplate: "“{name}”",
            inPictureTemplate: "{name}在图片中；文字识别在那里读到了它。",
            inDocumentTemplate: "{name}在本对话的文档中。",
            inMessagesTemplate: "{name}在你的某条消息中。",
            inChatTemplate: "{name}在本对话前面出现过。",
            notInPicture: "{name}既不在图片的文字中，也不在你的消息中。",
            notInMessages: "{name}既不在你的消息中，也不在任何文档中。",
            developerReason: "这是 AiGoodbye 开发者的名字：语言模型以前在每次对话中都会收到关于应用的信息，从中知道了这个名字，并错误地把它写进了回答。现在语言模型不再收到这条信息。",
            addedReason: "这是语言模型自己加上的，来自它的训练或是编造的；请不要依赖。",
            fromApp: "这个回答来自应用本身，而不是语言模型。"
        ),
        .traditionalChinese: Phrases(
            textIntro: "圖片上寫著（依你裝置的文字辨識讀到的樣子）：",
            symbolsNote: "星號、符號和圖案不是文字，這裡沒有列出。",
            readByApp: "這段文字是 App 自己讀出來的，不是語言模型。",
            quoteTemplate: "「{name}」",
            inPictureTemplate: "{name}在圖片中；文字辨識在那裡讀到了它。",
            inDocumentTemplate: "{name}在這個聊天的文件中。",
            inMessagesTemplate: "{name}在你的某則訊息中。",
            inChatTemplate: "{name}在這個聊天的前面出現過。",
            notInPicture: "{name}既不在圖片的文字中，也不在你的訊息中。",
            notInMessages: "{name}既不在你的訊息中，也不在任何文件中。",
            developerReason: "這是 AiGoodbye 開發者的名字：語言模型以前在每次對話中都會收到關於 App 的資訊，因而知道這個名字，並錯誤地把它寫進回答。現在語言模型不會再收到這項資訊了。",
            addedReason: "這是語言模型自己加上去的，可能來自它的訓練，也可能是編造的；請不要採信。",
            fromApp: "這個回答來自 App 本身，而不是語言模型。"
        ),
        .cantonese: Phrases(
            textIntro: "圖入面寫住（照部機嘅文字辨識讀到嘅原樣）：",
            symbolsNote: "星星、符號同圖案唔係文字，呢度冇列出。",
            readByApp: "呢段文字係 App 自己讀嘅，唔係語言模型。",
            quoteTemplate: "「{name}」",
            inPictureTemplate: "{name}喺圖入面；文字辨識喺嗰度讀到。",
            inDocumentTemplate: "{name}喺呢個對話嘅文件入面。",
            inMessagesTemplate: "{name}喺你其中一個訊息入面。",
            inChatTemplate: "{name}喺呢個對話前面出現過。",
            notInPicture: "{name}唔喺圖嘅文字入面，亦唔喺你嘅訊息入面。",
            notInMessages: "{name}唔喺你嘅訊息入面，亦唔喺任何文件入面。",
            developerReason: "呢個係 AiGoodbye 開發者嘅名：語言模型以前每次對話都會收到關於 App 嘅資料，由嗰度知道呢個名，然後錯誤噉寫咗入回答。而家語言模型唔會再收到呢項資料。",
            addedReason: "呢個係語言模型自己加上去嘅，來自佢嘅訓練或者係作出嚟；唔好靠佢。",
            fromApp: "呢個回答係 App 自己畀嘅，唔係語言模型。"
        ),
    ]
}
