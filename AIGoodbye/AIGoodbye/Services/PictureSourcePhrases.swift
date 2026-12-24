//
//  PictureSourcePhrases.swift
//  AIGoodbye
//
//  The sentences of `PictureAnswers` about where an answer's names and
//  numbers came from, and whether a word is in a picture, in every app
//  language.
//

import Foundation

nonisolated extension PictureAnswers {

    struct SourcePhrases: Sendable {
        /// "{where}" in `rest` and `nothingToCheck`.
        let wherePicture: String
        let whereDocument: String
        let whereMessages: String
        let fromPicture: String
        let fromDocument: String
        let fromMessages: String
        let fromChat: String
        let fromNowhere: String
        let rest: String
        let nothingToCheck: String
        let textFound: String
        let textNotFound: String
        let missingNote: String

        static func `for`(_ language: AppLanguage) -> SourcePhrases {
            PictureAnswers.sourcePhrases[language] ?? PictureAnswers.sourcePhrases[.english]!
        }
    }

    static let sourcePhrases: [AppLanguage: SourcePhrases] = [
        .english: SourcePhrases(
            wherePicture: "in the picture", whereDocument: "in the document", whereMessages: "in your messages",
            fromPicture: "In the picture's text:", fromDocument: "In the document:", fromMessages: "In your messages:",
            fromChat: "In earlier answers in this chat:", fromNowhere: "In none of these, so added by the language model:",
            rest: "Everything else in that answer is the language model's own wording and conclusions; it is not written like that {where}.",
            nothingToCheck: "That answer names no names or numbers the app could look up. It is the language model's own wording and conclusions; it is not written like that {where}.",
            textFound: "Yes, {item} is in the picture's text.",
            textNotFound: "No, {item} is not in the picture's text.",
            missingNote: "What is not in the picture the app cannot list without guessing. Ask about something specific, and the app tells you whether it is written in the picture."
        ),
        .german: SourcePhrases(
            wherePicture: "im Bild", whereDocument: "im Dokument", whereMessages: "in deinen Nachrichten",
            fromPicture: "Aus dem Text des Bildes:", fromDocument: "Aus dem Dokument:", fromMessages: "Aus deinen Nachrichten:",
            fromChat: "Aus früheren Antworten in diesem Chat:", fromNowhere: "In keiner dieser Quellen, also vom Sprachmodell ergänzt:",
            rest: "Alles Übrige in dieser Antwort hat das Sprachmodell selbst formuliert oder geschlossen; so steht es nicht {where}.",
            nothingToCheck: "Diese Antwort nennt keine Namen oder Zahlen, die die App nachprüfen könnte. Sie ist vom Sprachmodell formuliert und geschlossen; so steht es nicht {where}.",
            textFound: "Ja, {item} steht im Text des Bildes.",
            textNotFound: "Nein, {item} steht nicht im Text des Bildes.",
            missingNote: "Was nicht im Bild steht, kann die App nicht aufzählen, ohne zu raten. Frag gezielt nach einer Angabe, dann sagt sie dir, ob sie im Bild steht."
        ),
        .french: SourcePhrases(
            wherePicture: "dans l'image", whereDocument: "dans le document", whereMessages: "dans tes messages",
            fromPicture: "Dans le texte de l'image :", fromDocument: "Dans le document :", fromMessages: "Dans tes messages :",
            fromChat: "Dans des réponses précédentes de cette conversation :", fromNowhere: "Dans aucune de ces sources, donc ajouté par le modèle de langage :",
            rest: "Tout le reste de cette réponse est formulé ou déduit par le modèle de langage ; ce n'est pas écrit ainsi {where}.",
            nothingToCheck: "Cette réponse ne cite aucun nom ni chiffre que l'app pourrait vérifier. Elle est formulée et déduite par le modèle de langage ; ce n'est pas écrit ainsi {where}.",
            textFound: "Oui, {item} figure dans le texte de l'image.",
            textNotFound: "Non, {item} ne figure pas dans le texte de l'image.",
            missingNote: "Ce qui n'est pas dans l'image, l'app ne peut pas l'énumérer sans deviner. Demande une information précise, et elle te dira si elle figure dans l'image."
        ),
        .spanish: SourcePhrases(
            wherePicture: "en la imagen", whereDocument: "en el documento", whereMessages: "en tus mensajes",
            fromPicture: "En el texto de la imagen:", fromDocument: "En el documento:", fromMessages: "En tus mensajes:",
            fromChat: "En respuestas anteriores de este chat:", fromNowhere: "En ninguna de estas fuentes, así que lo añadió el modelo de lenguaje:",
            rest: "Todo lo demás de esa respuesta lo redactó o dedujo el modelo de lenguaje; no está escrito así {where}.",
            nothingToCheck: "Esa respuesta no nombra nombres ni cifras que la app pueda comprobar. La redactó y dedujo el modelo de lenguaje; no está escrito así {where}.",
            textFound: "Sí, {item} está en el texto de la imagen.",
            textNotFound: "No, {item} no está en el texto de la imagen.",
            missingNote: "Lo que no está en la imagen, la app no puede enumerarlo sin adivinar. Pregunta por un dato concreto y te dirá si está escrito en la imagen."
        ),
        .italian: SourcePhrases(
            wherePicture: "nell'immagine", whereDocument: "nel documento", whereMessages: "nei tuoi messaggi",
            fromPicture: "Nel testo dell'immagine:", fromDocument: "Nel documento:", fromMessages: "Nei tuoi messaggi:",
            fromChat: "In risposte precedenti di questa chat:", fromNowhere: "In nessuna di queste fonti, quindi aggiunto dal modello linguistico:",
            rest: "Tutto il resto di quella risposta l'ha formulato o dedotto il modello linguistico; non è scritto così {where}.",
            nothingToCheck: "Quella risposta non contiene nomi o numeri che l'app possa verificare. L'ha formulata e dedotta il modello linguistico; non è scritto così {where}.",
            textFound: "Sì, {item} è nel testo dell'immagine.",
            textNotFound: "No, {item} non è nel testo dell'immagine.",
            missingNote: "Ciò che non è nell'immagine l'app non può elencarlo senza tirare a indovinare. Chiedi un dato preciso e ti dirà se è scritto nell'immagine."
        ),
        .portuguese: SourcePhrases(
            wherePicture: "na imagem", whereDocument: "no documento", whereMessages: "nas suas mensagens",
            fromPicture: "No texto da imagem:", fromDocument: "No documento:", fromMessages: "Nas suas mensagens:",
            fromChat: "Em respostas anteriores desta conversa:", fromNowhere: "Em nenhuma dessas fontes, então foi acrescentado pelo modelo de linguagem:",
            rest: "Todo o resto dessa resposta foi formulado ou deduzido pelo modelo de linguagem; não está escrito assim {where}.",
            nothingToCheck: "Essa resposta não cita nomes nem números que o app possa conferir. Ela foi formulada e deduzida pelo modelo de linguagem; não está escrito assim {where}.",
            textFound: "Sim, {item} está no texto da imagem.",
            textNotFound: "Não, {item} não está no texto da imagem.",
            missingNote: "O que não está na imagem o app não consegue listar sem adivinhar. Pergunte por uma informação específica, e ele diz se ela está escrita na imagem."
        ),
        .russian: SourcePhrases(
            wherePicture: "на изображении", whereDocument: "в документе", whereMessages: "в твоих сообщениях",
            fromPicture: "Из текста изображения:", fromDocument: "Из документа:", fromMessages: "Из твоих сообщений:",
            fromChat: "Из прежних ответов в этом чате:", fromNowhere: "Ни в одном из этих источников, значит, добавила языковая модель:",
            rest: "Всё остальное в этом ответе языковая модель сформулировала или вывела сама; так это не написано {where}.",
            nothingToCheck: "В этом ответе нет имён или чисел, которые приложение могло бы проверить. Его сформулировала и вывела языковая модель; так это не написано {where}.",
            textFound: "Да, {item} есть в тексте изображения.",
            textNotFound: "Нет, {item} нет в тексте изображения.",
            missingNote: "Чего нет на изображении, приложение не может перечислить, не гадая. Спроси о конкретной детали, и оно скажет, написана ли она на изображении."
        ),
        .ukrainian: SourcePhrases(
            wherePicture: "на зображенні", whereDocument: "в документі", whereMessages: "у твоїх повідомленнях",
            fromPicture: "З тексту зображення:", fromDocument: "З документа:", fromMessages: "З твоїх повідомлень:",
            fromChat: "З попередніх відповідей у цьому чаті:", fromNowhere: "У жодному з цих джерел, отже, додала мовна модель:",
            rest: "Усе інше в цій відповіді мовна модель сформулювала або вивела сама; так це не написано {where}.",
            nothingToCheck: "У цій відповіді немає імен чи чисел, які застосунок міг би перевірити. Її сформулювала й вивела мовна модель; так це не написано {where}.",
            textFound: "Так, {item} є в тексті зображення.",
            textNotFound: "Ні, {item} немає в тексті зображення.",
            missingNote: "Чого немає на зображенні, застосунок не може перелічити, не вгадуючи. Запитай про конкретну деталь, і він скаже, чи вона написана на зображенні."
        ),
        .greek: SourcePhrases(
            wherePicture: "στην εικόνα", whereDocument: "στο έγγραφο", whereMessages: "στα μηνύματά σου",
            fromPicture: "Από το κείμενο της εικόνας:", fromDocument: "Από το έγγραφο:", fromMessages: "Από τα μηνύματά σου:",
            fromChat: "Από προηγούμενες απαντήσεις σε αυτή τη συζήτηση:", fromNowhere: "Σε καμία από αυτές τις πηγές, άρα το πρόσθεσε το γλωσσικό μοντέλο:",
            rest: "Όλα τα υπόλοιπα σε αυτή την απάντηση τα διατύπωσε ή τα συμπέρανε το γλωσσικό μοντέλο· δεν γράφονται έτσι {where}.",
            nothingToCheck: "Αυτή η απάντηση δεν αναφέρει ονόματα ή αριθμούς που μπορεί να ελέγξει η εφαρμογή. Τη διατύπωσε και τη συμπέρανε το γλωσσικό μοντέλο· δεν γράφεται έτσι {where}.",
            textFound: "Ναι, το {item} υπάρχει στο κείμενο της εικόνας.",
            textNotFound: "Όχι, το {item} δεν υπάρχει στο κείμενο της εικόνας.",
            missingNote: "Ό,τι δεν υπάρχει στην εικόνα, η εφαρμογή δεν μπορεί να το απαριθμήσει χωρίς να μαντέψει. Ρώτα για κάτι συγκεκριμένο και θα σου πει αν γράφεται στην εικόνα."
        ),
        .japanese: SourcePhrases(
            wherePicture: "画像", whereDocument: "書類", whereMessages: "あなたのメッセージ",
            fromPicture: "画像の文字から：", fromDocument: "書類から：", fromMessages: "あなたのメッセージから：",
            fromChat: "このチャットの以前の回答から：", fromNowhere: "どこにもなく、言語モデルが付け加えたもの：",
            rest: "その回答のそれ以外の部分は、言語モデルが自分で書いたり推測したりしたもので、{where}にそのようには書かれていません。",
            nothingToCheck: "その回答には、アプリが確かめられる名前や数字がありません。言語モデルが書いて推測したもので、{where}にそのようには書かれていません。",
            textFound: "はい、{item}は画像の文字の中にあります。",
            textNotFound: "いいえ、{item}は画像の文字の中にありません。",
            missingNote: "画像にないものを、アプリは推測せずに挙げることはできません。具体的な項目を尋ねれば、それが画像に書かれているかどうかを答えます。"
        ),
        .korean: SourcePhrases(
            wherePicture: "이미지에", whereDocument: "문서에", whereMessages: "보내신 메시지에",
            fromPicture: "이미지의 텍스트에서:", fromDocument: "문서에서:", fromMessages: "보내신 메시지에서:",
            fromChat: "이 채팅의 이전 답변에서:", fromNowhere: "어디에도 없어 언어 모델이 덧붙인 것:",
            rest: "그 답변의 나머지는 언어 모델이 직접 쓰거나 추론한 것이며, {where} 그렇게 적혀 있지 않습니다.",
            nothingToCheck: "그 답변에는 앱이 확인할 수 있는 이름이나 숫자가 없습니다. 언어 모델이 쓰고 추론한 것이며, {where} 그렇게 적혀 있지 않습니다.",
            textFound: "네, {item}은(는) 이미지의 텍스트에 있습니다.",
            textNotFound: "아니요, {item}은(는) 이미지의 텍스트에 없습니다.",
            missingNote: "이미지에 없는 것은 앱이 추측하지 않고는 나열할 수 없습니다. 구체적인 항목을 물으시면 그것이 이미지에 적혀 있는지 알려 드립니다."
        ),
        .mandarin: SourcePhrases(
            wherePicture: "图片中", whereDocument: "文档中", whereMessages: "你的消息中",
            fromPicture: "来自图片中的文字：", fromDocument: "来自文档：", fromMessages: "来自你的消息：",
            fromChat: "来自本对话之前的回答：", fromNowhere: "不在以上任何来源中，因此是语言模型补充的：",
            rest: "那个回答的其余部分是语言模型自己的措辞和推断，{where}并没有这样写。",
            nothingToCheck: "那个回答没有提到应用可以核对的名字或数字。它是语言模型的措辞和推断，{where}并没有这样写。",
            textFound: "是的，{item}在图片的文字中。",
            textNotFound: "不，{item}不在图片的文字中。",
            missingNote: "图片中没有的内容，应用无法不靠猜测地列出。请询问具体的一项，应用会告诉你它是否写在图片中。"
        ),
        .traditionalChinese: SourcePhrases(
            wherePicture: "圖片中", whereDocument: "文件中", whereMessages: "你的訊息中",
            fromPicture: "出自圖片中的文字：", fromDocument: "出自文件：", fromMessages: "出自你的訊息：",
            fromChat: "出自這個聊天先前的回答：", fromNowhere: "以上來源都沒有，因此是語言模型自己加的：",
            rest: "那個回答的其他部分是語言模型自己的措辭和推論，{where}並沒有這樣寫。",
            nothingToCheck: "那個回答沒有提到 App 可以查對的名字或數字。它是語言模型自己的措辭和推論，{where}並沒有這樣寫。",
            textFound: "是的，{item}在圖片的文字中。",
            textNotFound: "不，{item}不在圖片的文字中。",
            missingNote: "圖片中沒有的東西，App 沒辦法不靠猜測就列出來。請問具體的一項，App 會告訴你圖片上有沒有寫。"
        ),
        .cantonese: SourcePhrases(
            wherePicture: "圖入面", whereDocument: "文件入面", whereMessages: "你嘅訊息入面",
            fromPicture: "嚟自圖入面嘅文字：", fromDocument: "嚟自文件：", fromMessages: "嚟自你嘅訊息：",
            fromChat: "嚟自呢個對話之前嘅回答：", fromNowhere: "唔喺以上任何來源，即係語言模型自己加嘅：",
            rest: "嗰個回答其餘部分係語言模型自己嘅講法同推斷，{where}冇噉寫。",
            nothingToCheck: "嗰個回答冇提到 App 可以核對嘅名或者數字。佢係語言模型嘅講法同推斷，{where}冇噉寫。",
            textFound: "係，{item}喺圖嘅文字入面。",
            textNotFound: "唔係，{item}唔喺圖嘅文字入面。",
            missingNote: "圖入面冇嘅嘢，App 唔靠估係列唔出嚟。問一項具體嘅嘢，App 會話你知佢有冇寫喺圖入面。"
        ),
    ]
}
