//
//  OnlineLookupPhrases.swift
//  AIGoodbye
//
//  The words of the online lookup in every app language: the prompt that
//  ties the model to the text that was found, the line naming the source,
//  and what the chat says when a lookup did not work (`OnlineLookup`,
//  `LinkReader`).
//

import Foundation

nonisolated extension OnlineLookup {

    struct Phrases: Sendable {
        /// The prompt: answer from `{text}` only, and say so when the
        /// answer is not in it.
        let grounded: String
        let fromWikipedia: String
        let fromPage: String
        let sourceWikipedia: String
        let sourcePage: String
        let wikipediaLicence: String
        let off: String
        let nothingToLookUp: String
        let notFound: String
        let unreachable: String
        let refused: String
        let tooLarge: String
        let notAPage: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            OnlineLookup.phrases[language] ?? OnlineLookup.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            grounded: "Answer the question using only the text below, which comes from {origin}. If the text does not contain the answer, say that the text does not say, and add nothing from your own knowledge.\n\nText:\n{text}\n\nQuestion: {question}",
            fromWikipedia: "the Wikipedia article “{title}”",
            fromPage: "the web page “{title}”",
            sourceWikipedia: "Source: Wikipedia, “{title}” ({url}).",
            sourcePage: "Source: “{title}” ({url}).",
            wikipediaLicence: "Text from Wikipedia, licence CC BY-SA 4.0.",
            off: "Online lookup is switched off, so the app did not look anything up. You can turn it on in Settings.",
            nothingToLookUp: "The app found nothing in the question that it could look up.",
            notFound: "Wikipedia has no article that fits.",
            unreachable: "The app could not reach the site. Check the connection and try again.",
            refused: "The app does not open this link: it only reads public web pages over http or https, never addresses on this device or the local network.",
            tooLarge: "The page is too large for the app to read.",
            notAPage: "The link does not lead to a web page the app can read (it may be a PDF or a picture)."),
        .german: Phrases(
            grounded: "Beantworte die Frage nur mit dem folgenden Text. Er stammt aus {origin}. Wenn die Antwort nicht im Text steht, sag, dass sie dort nicht steht, und ergänze nichts aus eigenem Wissen.\n\nText:\n{text}\n\nFrage: {question}",
            fromWikipedia: "dem Wikipedia-Artikel „{title}“",
            fromPage: "der Webseite „{title}“",
            sourceWikipedia: "Quelle: Wikipedia, „{title}“ ({url}).",
            sourcePage: "Quelle: „{title}“ ({url}).",
            wikipediaLicence: "Text aus Wikipedia, Lizenz CC BY-SA 4.0.",
            off: "Die Online-Suche ist ausgeschaltet, deshalb hat die App nichts nachgeschlagen. Du kannst sie in den Einstellungen einschalten.",
            nothingToLookUp: "Die App hat in der Frage nichts gefunden, was sie nachschlagen könnte.",
            notFound: "Wikipedia hat dazu keinen passenden Artikel.",
            unreachable: "Die App konnte die Seite nicht erreichen. Prüfe die Verbindung und versuch es noch einmal.",
            refused: "Diesen Link öffnet die App nicht: Sie liest nur öffentliche Webseiten über http oder https, keine Adressen auf diesem Gerät oder im lokalen Netz.",
            tooLarge: "Die Seite ist zu groß, um sie in der App zu lesen.",
            notAPage: "Der Link führt zu keiner Webseite, die die App lesen kann (vielleicht zu einem PDF oder einem Bild)."),
        .french: Phrases(
            grounded: "Réponds à la question uniquement à partir du texte ci-dessous, qui vient de {origin}. Si la réponse ne figure pas dans le texte, dis qu'elle n'y figure pas et n'ajoute rien de tes propres connaissances.\n\nTexte :\n{text}\n\nQuestion : {question}",
            fromWikipedia: "l'article Wikipédia « {title} »",
            fromPage: "la page web « {title} »",
            sourceWikipedia: "Source : Wikipédia, « {title} » ({url}).",
            sourcePage: "Source : « {title} » ({url}).",
            wikipediaLicence: "Texte de Wikipédia, licence CC BY-SA 4.0.",
            off: "La recherche en ligne est désactivée, l'app n'a donc rien recherché. Tu peux l'activer dans les réglages.",
            nothingToLookUp: "L'app n'a rien trouvé dans la question qu'elle pourrait rechercher.",
            notFound: "Wikipédia n'a pas d'article qui corresponde.",
            unreachable: "L'app n'a pas pu joindre le site. Vérifie la connexion et réessaie.",
            refused: "L'app n'ouvre pas ce lien : elle ne lit que des pages web publiques en http ou https, jamais des adresses sur cet appareil ou sur le réseau local.",
            tooLarge: "La page est trop volumineuse pour que l'app la lise.",
            notAPage: "Le lien ne mène pas à une page web que l'app peut lire (c'est peut-être un PDF ou une image)."),
        .spanish: Phrases(
            grounded: "Responde a la pregunta usando solo el texto siguiente, que procede de {origin}. Si la respuesta no está en el texto, di que no está y no añadas nada de tu propio conocimiento.\n\nTexto:\n{text}\n\nPregunta: {question}",
            fromWikipedia: "el artículo de Wikipedia «{title}»",
            fromPage: "la página web «{title}»",
            sourceWikipedia: "Fuente: Wikipedia, «{title}» ({url}).",
            sourcePage: "Fuente: «{title}» ({url}).",
            wikipediaLicence: "Texto de Wikipedia, licencia CC BY-SA 4.0.",
            off: "La búsqueda en línea está desactivada, así que la app no ha buscado nada. Puedes activarla en Ajustes.",
            nothingToLookUp: "La app no ha encontrado en la pregunta nada que pueda buscar.",
            notFound: "Wikipedia no tiene un artículo que encaje.",
            unreachable: "La app no ha podido conectar con el sitio. Comprueba la conexión e inténtalo de nuevo.",
            refused: "La app no abre este enlace: solo lee páginas web públicas por http o https, nunca direcciones de este dispositivo o de la red local.",
            tooLarge: "La página es demasiado grande para que la app la lea.",
            notAPage: "El enlace no lleva a una página web que la app pueda leer (puede ser un PDF o una imagen)."),
        .italian: Phrases(
            grounded: "Rispondi alla domanda usando solo il testo qui sotto, che proviene da {origin}. Se la risposta non è nel testo, di' che non c'è e non aggiungere nulla di tuo.\n\nTesto:\n{text}\n\nDomanda: {question}",
            fromWikipedia: "la voce di Wikipedia «{title}»",
            fromPage: "la pagina web «{title}»",
            sourceWikipedia: "Fonte: Wikipedia, «{title}» ({url}).",
            sourcePage: "Fonte: «{title}» ({url}).",
            wikipediaLicence: "Testo da Wikipedia, licenza CC BY-SA 4.0.",
            off: "La ricerca online è disattivata, quindi l'app non ha cercato nulla. Puoi attivarla nelle Impostazioni.",
            nothingToLookUp: "L'app non ha trovato nella domanda nulla da cercare.",
            notFound: "Wikipedia non ha una voce adatta.",
            unreachable: "L'app non è riuscita a raggiungere il sito. Controlla la connessione e riprova.",
            refused: "L'app non apre questo link: legge solo pagine web pubbliche via http o https, mai indirizzi su questo dispositivo o sulla rete locale.",
            tooLarge: "La pagina è troppo grande perché l'app possa leggerla.",
            notAPage: "Il link non porta a una pagina web che l'app può leggere (forse è un PDF o un'immagine)."),
        .portuguese: Phrases(
            grounded: "Responda à pergunta usando apenas o texto abaixo, que vem de {origin}. Se a resposta não estiver no texto, diga que não está e não acrescente nada do seu próprio conhecimento.\n\nTexto:\n{text}\n\nPergunta: {question}",
            fromWikipedia: "o artigo da Wikipédia “{title}”",
            fromPage: "a página “{title}”",
            sourceWikipedia: "Fonte: Wikipédia, “{title}” ({url}).",
            sourcePage: "Fonte: “{title}” ({url}).",
            wikipediaLicence: "Texto da Wikipédia, licença CC BY-SA 4.0.",
            off: "A busca online está desativada, por isso o app não pesquisou nada. Você pode ativá-la nos Ajustes.",
            nothingToLookUp: "O app não encontrou na pergunta nada que pudesse pesquisar.",
            notFound: "A Wikipédia não tem um artigo que corresponda.",
            unreachable: "O app não conseguiu acessar o site. Verifique a conexão e tente de novo.",
            refused: "O app não abre este link: ele só lê páginas públicas por http ou https, nunca endereços neste aparelho ou na rede local.",
            tooLarge: "A página é grande demais para o app ler.",
            notAPage: "O link não leva a uma página que o app consiga ler (pode ser um PDF ou uma imagem)."),
        .russian: Phrases(
            grounded: "Ответь на вопрос, используя только текст ниже. Он взят из источника: {origin}. Если ответа в тексте нет, скажи, что в тексте этого нет, и ничего не добавляй от себя.\n\nТекст:\n{text}\n\nВопрос: {question}",
            fromWikipedia: "статья Википедии «{title}»",
            fromPage: "веб-страница «{title}»",
            sourceWikipedia: "Источник: Википедия, «{title}» ({url}).",
            sourcePage: "Источник: «{title}» ({url}).",
            wikipediaLicence: "Текст из Википедии, лицензия CC BY-SA 4.0.",
            off: "Поиск в интернете выключен, поэтому приложение ничего не искало. Его можно включить в настройках.",
            nothingToLookUp: "Приложение не нашло в вопросе ничего, что можно было бы найти в интернете.",
            notFound: "В Википедии нет подходящей статьи.",
            unreachable: "Приложению не удалось открыть сайт. Проверь соединение и попробуй ещё раз.",
            refused: "Приложение не открывает эту ссылку: оно читает только общедоступные веб-страницы по http или https и никогда адреса на этом устройстве или в локальной сети.",
            tooLarge: "Страница слишком большая, приложение не может её прочитать.",
            notAPage: "Ссылка ведёт не на веб-страницу, которую приложение может прочитать (возможно, это PDF или изображение)."),
        .ukrainian: Phrases(
            grounded: "Дай відповідь на питання, використовуючи лише текст нижче. Його взято з джерела: {origin}. Якщо відповіді в тексті немає, скажи, що в тексті цього немає, і нічого не додавай від себе.\n\nТекст:\n{text}\n\nПитання: {question}",
            fromWikipedia: "стаття Вікіпедії «{title}»",
            fromPage: "вебсторінка «{title}»",
            sourceWikipedia: "Джерело: Вікіпедія, «{title}» ({url}).",
            sourcePage: "Джерело: «{title}» ({url}).",
            wikipediaLicence: "Текст із Вікіпедії, ліцензія CC BY-SA 4.0.",
            off: "Пошук в інтернеті вимкнено, тому застосунок нічого не шукав. Його можна ввімкнути в налаштуваннях.",
            nothingToLookUp: "Застосунок не знайшов у питанні нічого, що можна було б пошукати.",
            notFound: "У Вікіпедії немає відповідної статті.",
            unreachable: "Застосунку не вдалося відкрити сайт. Перевір з'єднання і спробуй ще раз.",
            refused: "Застосунок не відкриває це посилання: він читає лише загальнодоступні вебсторінки через http або https і ніколи адреси на цьому пристрої чи в локальній мережі.",
            tooLarge: "Сторінка завелика, застосунок не може її прочитати.",
            notAPage: "Посилання веде не на вебсторінку, яку застосунок може прочитати (можливо, це PDF або зображення)."),
        .greek: Phrases(
            grounded: "Απάντησε στην ερώτηση χρησιμοποιώντας μόνο το παρακάτω κείμενο. Προέρχεται από: {origin}. Αν η απάντηση δεν υπάρχει στο κείμενο, πες ότι δεν υπάρχει και μην προσθέσεις τίποτα από δικές σου γνώσεις.\n\nΚείμενο:\n{text}\n\nΕρώτηση: {question}",
            fromWikipedia: "το λήμμα της Βικιπαίδειας «{title}»",
            fromPage: "η ιστοσελίδα «{title}»",
            sourceWikipedia: "Πηγή: Βικιπαίδεια, «{title}» ({url}).",
            sourcePage: "Πηγή: «{title}» ({url}).",
            wikipediaLicence: "Κείμενο από τη Βικιπαίδεια, άδεια CC BY-SA 4.0.",
            off: "Η διαδικτυακή αναζήτηση είναι απενεργοποιημένη, οπότε η εφαρμογή δεν αναζήτησε τίποτα. Μπορείς να την ενεργοποιήσεις στις Ρυθμίσεις.",
            nothingToLookUp: "Η εφαρμογή δεν βρήκε στην ερώτηση κάτι που να μπορεί να αναζητήσει.",
            notFound: "Η Βικιπαίδεια δεν έχει λήμμα που να ταιριάζει.",
            unreachable: "Η εφαρμογή δεν μπόρεσε να φτάσει στον ιστότοπο. Έλεγξε τη σύνδεση και δοκίμασε ξανά.",
            refused: "Η εφαρμογή δεν ανοίγει αυτόν τον σύνδεσμο: διαβάζει μόνο δημόσιες ιστοσελίδες μέσω http ή https, ποτέ διευθύνσεις σε αυτή τη συσκευή ή στο τοπικό δίκτυο.",
            tooLarge: "Η σελίδα είναι πολύ μεγάλη για να τη διαβάσει η εφαρμογή.",
            notAPage: "Ο σύνδεσμος δεν οδηγεί σε ιστοσελίδα που μπορεί να διαβάσει η εφαρμογή (ίσως είναι PDF ή εικόνα)."),
        .japanese: Phrases(
            grounded: "次の文章だけを使って質問に答えてください。文章の出典は{origin}です。答えが文章に書かれていない場合は、書かれていないと伝え、自分の知識から何も付け加えないでください。\n\n文章：\n{text}\n\n質問：{question}",
            fromWikipedia: "ウィキペディアの記事「{title}」",
            fromPage: "ウェブページ「{title}」",
            sourceWikipedia: "出典：ウィキペディア「{title}」（{url}）。",
            sourcePage: "出典：「{title}」（{url}）。",
            wikipediaLicence: "文章はウィキペディアより。ライセンス：CC BY-SA 4.0。",
            off: "オンライン検索はオフになっているため、アプリは何も調べていません。設定でオンにできます。",
            nothingToLookUp: "質問の中に、アプリが調べられるものが見つかりませんでした。",
            notFound: "ウィキペディアに該当する記事がありません。",
            unreachable: "サイトに接続できませんでした。接続を確認して、もう一度お試しください。",
            refused: "アプリはこのリンクを開きません。読むのは http または https の公開ウェブページだけで、このデバイスやローカルネットワーク上のアドレスは開きません。",
            tooLarge: "ページが大きすぎて、アプリでは読めません。",
            notAPage: "リンク先は、アプリが読めるウェブページではありません（PDFや画像かもしれません）。"),
        .korean: Phrases(
            grounded: "아래 글만 사용해서 질문에 답하세요. 글의 출처는 {origin}입니다. 답이 글에 없으면 글에 없다고 말하고, 자신의 지식에서 아무것도 덧붙이지 마세요.\n\n글:\n{text}\n\n질문: {question}",
            fromWikipedia: "위키백과 문서 ‘{title}’",
            fromPage: "웹 페이지 ‘{title}’",
            sourceWikipedia: "출처: 위키백과 ‘{title}’ ({url}).",
            sourcePage: "출처: ‘{title}’ ({url}).",
            wikipediaLicence: "글은 위키백과에서 가져왔으며 라이선스는 CC BY-SA 4.0입니다.",
            off: "온라인 검색이 꺼져 있어서 앱이 아무것도 찾아보지 않았습니다. 설정에서 켤 수 있습니다.",
            nothingToLookUp: "질문에서 앱이 찾아볼 수 있는 것을 찾지 못했습니다.",
            notFound: "위키백과에 맞는 문서가 없습니다.",
            unreachable: "앱이 사이트에 연결하지 못했습니다. 연결을 확인하고 다시 시도하세요.",
            refused: "앱은 이 링크를 열지 않습니다. http 또는 https의 공개 웹 페이지만 읽으며, 이 기기나 로컬 네트워크의 주소는 열지 않습니다.",
            tooLarge: "페이지가 너무 커서 앱이 읽을 수 없습니다.",
            notAPage: "이 링크는 앱이 읽을 수 있는 웹 페이지가 아닙니다(PDF나 이미지일 수 있습니다)."),
        .mandarin: Phrases(
            grounded: "请只根据下面的文字回答问题。这段文字来自{origin}。如果文字里没有答案，请说明文字里没有，不要补充你自己的知识。\n\n文字：\n{text}\n\n问题：{question}",
            fromWikipedia: "维基百科条目“{title}”",
            fromPage: "网页“{title}”",
            sourceWikipedia: "来源：维基百科“{title}”（{url}）。",
            sourcePage: "来源：“{title}”（{url}）。",
            wikipediaLicence: "文字来自维基百科，许可协议：CC BY-SA 4.0。",
            off: "在线查询已关闭，所以应用没有查询任何内容。你可以在设置中打开它。",
            nothingToLookUp: "应用在问题中没有找到可以查询的内容。",
            notFound: "维基百科没有合适的条目。",
            unreachable: "应用无法连接该网站。请检查网络后再试一次。",
            refused: "应用不会打开这个链接：它只读取通过 http 或 https 访问的公开网页，不会打开本设备或本地网络上的地址。",
            tooLarge: "页面太大，应用无法读取。",
            notAPage: "这个链接指向的不是应用能读取的网页（可能是 PDF 或图片）。"),
        .traditionalChinese: Phrases(
            grounded: "請只根據下面的文字回答問題。這段文字來自{origin}。如果文字裡沒有答案，請說明文字裡沒有提到，不要補充你自己的知識。\n\n文字：\n{text}\n\n問題：{question}",
            fromWikipedia: "維基百科條目「{title}」",
            fromPage: "網頁「{title}」",
            sourceWikipedia: "來源：維基百科「{title}」（{url}）。",
            sourcePage: "來源：「{title}」（{url}）。",
            wikipediaLicence: "文字取自維基百科，授權條款：CC BY-SA 4.0。",
            off: "線上查詢已關閉，所以 App 沒有查詢任何內容。你可以在「設定」中開啟。",
            nothingToLookUp: "App 在問題中找不到可以查詢的內容。",
            notFound: "維基百科沒有符合的條目。",
            unreachable: "App 連不上這個網站。請檢查連線後再試一次。",
            refused: "App 不會打開這個連結：它只讀取透過 http 或 https 存取的公開網頁，絕不讀取這部裝置或區域網路上的位址。",
            tooLarge: "這個頁面太大，App 無法讀取。",
            notAPage: "這個連結通往的不是 App 能讀取的網頁（可能是 PDF 或圖片）。"),
        .cantonese: Phrases(
            grounded: "請只根據下面嘅文字答問題。呢段文字嚟自{origin}。如果文字入面冇答案，就講明文字入面冇，唔好加你自己嘅知識。\n\n文字：\n{text}\n\n問題：{question}",
            fromWikipedia: "維基百科條目「{title}」",
            fromPage: "網頁「{title}」",
            sourceWikipedia: "來源：維基百科「{title}」（{url}）。",
            sourcePage: "來源：「{title}」（{url}）。",
            wikipediaLicence: "文字嚟自維基百科，授權條款：CC BY-SA 4.0。",
            off: "網上查詢已經關閉，所以個app冇查任何嘢。你可以喺設定入面開返。",
            nothingToLookUp: "個app喺問題入面搵唔到可以查嘅嘢。",
            notFound: "維基百科冇啱嘅條目。",
            unreachable: "個app連唔到個網站。請檢查網絡再試多次。",
            refused: "個app唔會開呢條連結：佢只會讀經 http 或者 https 嘅公開網頁，唔會開呢部機或者本地網絡上面嘅地址。",
            tooLarge: "個網頁太大，個app讀唔到。",
            notAPage: "呢條連結指向嘅唔係個app讀到嘅網頁（可能係 PDF 或者圖片）。"),
    ]
}
