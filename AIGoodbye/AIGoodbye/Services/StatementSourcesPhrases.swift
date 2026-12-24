//
//  StatementSourcesPhrases.swift
//  AIGoodbye
//
//  The sentences of `StatementSources` that 4.0.1 added, in every app
//  language: the heading for one answer and for all of them, the sources
//  that are none of the four asked for, what decided a line, and the
//  closing explanation of the order of evidence. The names of the four
//  sources and the older reasons are still `PictureAnswers.statementPhrases`.
//

import Foundation

nonisolated extension StatementSources {

    struct Phrases: Sendable {
        let introOne: String
        let introAll: String
        /// "{source}" is one of the three below.
        let noneOfFour: String
        let placeList: String
        let wordList: String
        let appItself: String
        let basisPlaceList: String
        let basisWordList: String
        let basisConclusion: String
        let basisApp: String
        /// "{sentence}" is the user's sentence, in quotation marks.
        let basisSaid: String
        let quoteInDocument: String
        let quoteInPicture: String
        let quoteInMessages: String
        let quoteOfAnswer: String
        let more: String
        let method: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            StatementSources.phrases[language] ?? StatementSources.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            introOne: "Where each statement of the answer before comes from:",
            introAll: "Where each statement of every answer in this chat so far comes from:",
            noneOfFour: "none of the four sources, but {source}",
            placeList: "the app's list of places", wordList: "your word list", appItself: "the app itself",
            basisPlaceList: "the app looked it up in its list of places",
            basisWordList: "the app looked it up in your word list",
            basisConclusion: "the app concluded this from the sources the sentence names",
            basisApp: "compared or counted by the app; it is not written like this in any of the four sources",
            basisSaid: "the sentence restates what you wrote: {sentence}",
            quoteInDocument: "the quote stands word for word in the document",
            quoteInPicture: "the quote stands word for word in the recognized text of the screenshot",
            quoteInMessages: "the quote stands word for word in your messages",
            quoteOfAnswer: "a word-for-word quote from answer {n}",
            more: "{count} more statements did not fit into this answer. Ask about a single answer to get all of its statements.",
            method: "How the app decides, in this order: 1. A sentence the app itself made from its list of places or from your word list is named as that; neither is one of the four sources. 2. A sentence that restates what you wrote counts as your messages, even when its names are also in the document. 3. A word-for-word quote counts as the source it stands in. 4. Otherwise the source that holds most of the sentence's names and numbers decides; when two hold as many, the order is screenshot, document, messages. 5. A sentence with none of that in any source was worded by the language model or, in an answer of the app's own, by the app."),
        .german: Phrases(
            introOne: "Woher die einzelnen Aussagen der vorigen Antwort stammen:",
            introAll: "Woher die einzelnen Aussagen aller bisherigen Antworten in diesem Chat stammen:",
            noneOfFour: "keine der vier Quellen, sondern {source}",
            placeList: "die Ortsliste der App", wordList: "deine Wortliste", appItself: "die App selbst",
            basisPlaceList: "die App hat in ihrer Ortsliste nachgesehen",
            basisWordList: "die App hat in deiner Wortliste nachgesehen",
            basisConclusion: "die App hat das aus den Quellen geschlossen, die der Satz nennt",
            basisApp: "von der App verglichen oder gezählt; so steht es in keiner der vier Quellen",
            basisSaid: "der Satz gibt wieder, was du geschrieben hast: {sentence}",
            quoteInDocument: "das Zitat steht wörtlich im Dokument",
            quoteInPicture: "das Zitat steht wörtlich im erkannten Text des Screenshots",
            quoteInMessages: "das Zitat steht wörtlich in deinen Nachrichten",
            quoteOfAnswer: "wörtliches Zitat aus Antwort {n}",
            more: "{count} weitere Aussagen passen nicht mehr in diese Antwort. Frag nach einer einzelnen Antwort, dann bekommst du alle ihre Aussagen.",
            method: "So ordnet die App zu, in dieser Reihenfolge: 1. Einen Satz, den die App selbst aus ihrer Ortsliste oder aus deiner Wortliste gebildet hat, benennt sie so; beides ist keine der vier Quellen. 2. Ein Satz, der wiedergibt, was du geschrieben hast, zählt zu deinen Nachrichten, auch wenn seine Namen zusätzlich im Dokument stehen. 3. Ein wörtliches Zitat zählt zu der Quelle, in der es steht. 4. Sonst entscheidet, wo die meisten Namen und Zahlen des Satzes stehen; bei Gleichstand gilt die Reihenfolge Screenshot, Dokument, Nachrichten. 5. Steht nichts davon in einer Quelle, hat das Sprachmodell den Satz formuliert oder, bei einer Antwort der App, die App selbst."),
        .french: Phrases(
            introOne: "D'où vient chaque affirmation de la réponse précédente :",
            introAll: "D'où vient chaque affirmation de toutes les réponses de cette discussion jusqu'ici :",
            noneOfFour: "aucune des quatre sources, mais {source}",
            placeList: "la liste de lieux de l'app", wordList: "ta liste de mots", appItself: "l'app elle-même",
            basisPlaceList: "l'app a regardé dans sa liste de lieux",
            basisWordList: "l'app a regardé dans ta liste de mots",
            basisConclusion: "l'app l'a déduit des sources que la phrase nomme",
            basisApp: "comparé ou compté par l'app ; ce n'est écrit ainsi dans aucune des quatre sources",
            basisSaid: "la phrase reprend ce que tu as écrit : {sentence}",
            quoteInDocument: "la citation figure mot pour mot dans le document",
            quoteInPicture: "la citation figure mot pour mot dans le texte reconnu de la capture",
            quoteInMessages: "la citation figure mot pour mot dans tes messages",
            quoteOfAnswer: "citation mot pour mot de la réponse {n}",
            more: "{count} autres affirmations ne tiennent plus dans cette réponse. Demande une seule réponse pour avoir toutes ses affirmations.",
            method: "Voici comment l'app décide, dans cet ordre : 1. Une phrase que l'app a formée elle-même à partir de sa liste de lieux ou de ta liste de mots est désignée ainsi ; aucune des deux n'est l'une des quatre sources. 2. Une phrase qui reprend ce que tu as écrit compte pour tes messages, même si ses noms figurent aussi dans le document. 3. Une citation mot pour mot compte pour la source où elle figure. 4. Sinon, c'est la source qui contient le plus de noms et de chiffres de la phrase qui décide ; à égalité, l'ordre est capture d'écran, document, messages. 5. Une phrase dont rien ne figure dans une source a été formulée par le modèle de langage ou, dans une réponse de l'app, par l'app."),
        .spanish: Phrases(
            introOne: "De dónde viene cada afirmación de la respuesta anterior:",
            introAll: "De dónde viene cada afirmación de todas las respuestas de este chat hasta ahora:",
            noneOfFour: "ninguna de las cuatro fuentes, sino {source}",
            placeList: "la lista de lugares de la app", wordList: "tu lista de palabras", appItself: "la propia app",
            basisPlaceList: "la app lo miró en su lista de lugares",
            basisWordList: "la app lo miró en tu lista de palabras",
            basisConclusion: "la app lo dedujo de las fuentes que nombra la frase",
            basisApp: "comparado o contado por la app; no está escrito así en ninguna de las cuatro fuentes",
            basisSaid: "la frase repite lo que escribiste: {sentence}",
            quoteInDocument: "la cita está palabra por palabra en el documento",
            quoteInPicture: "la cita está palabra por palabra en el texto reconocido de la captura",
            quoteInMessages: "la cita está palabra por palabra en tus mensajes",
            quoteOfAnswer: "cita palabra por palabra de la respuesta {n}",
            more: "{count} afirmaciones más ya no caben en esta respuesta. Pregunta por una sola respuesta para ver todas sus afirmaciones.",
            method: "Así decide la app, en este orden: 1. Una frase que la propia app formó a partir de su lista de lugares o de tu lista de palabras se nombra así; ninguna de las dos es una de las cuatro fuentes. 2. Una frase que repite lo que escribiste cuenta como tus mensajes, aunque sus nombres estén también en el documento. 3. Una cita palabra por palabra cuenta como la fuente en la que está. 4. Si no, decide la fuente que tiene más nombres y cifras de la frase; si empatan, el orden es captura de pantalla, documento, mensajes. 5. Una frase de la que nada está en ninguna fuente la redactó el modelo de lenguaje o, en una respuesta de la app, la app."),
        .italian: Phrases(
            introOne: "Da dove viene ogni affermazione della risposta precedente:",
            introAll: "Da dove viene ogni affermazione di tutte le risposte di questa chat finora:",
            noneOfFour: "nessuna delle quattro fonti, ma {source}",
            placeList: "l'elenco di luoghi dell'app", wordList: "il tuo elenco di parole", appItself: "l'app stessa",
            basisPlaceList: "l'app ha guardato nel suo elenco di luoghi",
            basisWordList: "l'app ha guardato nel tuo elenco di parole",
            basisConclusion: "l'app lo ha dedotto dalle fonti che la frase nomina",
            basisApp: "confrontato o contato dall'app; non è scritto così in nessuna delle quattro fonti",
            basisSaid: "la frase ripete ciò che hai scritto: {sentence}",
            quoteInDocument: "la citazione è parola per parola nel documento",
            quoteInPicture: "la citazione è parola per parola nel testo riconosciuto dello screenshot",
            quoteInMessages: "la citazione è parola per parola nei tuoi messaggi",
            quoteOfAnswer: "citazione parola per parola dalla risposta {n}",
            more: "Altre {count} affermazioni non entrano più in questa risposta. Chiedi di una sola risposta per averle tutte.",
            method: "Ecco come decide l'app, in quest'ordine: 1. Una frase che l'app stessa ha formato dal suo elenco di luoghi o dal tuo elenco di parole viene indicata così; nessuno dei due è una delle quattro fonti. 2. Una frase che ripete ciò che hai scritto conta come i tuoi messaggi, anche se i suoi nomi sono anche nel documento. 3. Una citazione parola per parola conta come la fonte in cui si trova. 4. Altrimenti decide la fonte che contiene più nomi e numeri della frase; a parità, l'ordine è screenshot, documento, messaggi. 5. Una frase di cui nulla si trova in una fonte è stata formulata dal modello linguistico o, in una risposta dell'app, dall'app."),
        .portuguese: Phrases(
            introOne: "De onde vem cada afirmação da resposta anterior:",
            introAll: "De onde vem cada afirmação de todas as respostas desta conversa até agora:",
            noneOfFour: "nenhuma das quatro fontes, e sim {source}",
            placeList: "a lista de lugares do app", wordList: "sua lista de palavras", appItself: "o próprio app",
            basisPlaceList: "o app consultou a lista de lugares dele",
            basisWordList: "o app consultou a sua lista de palavras",
            basisConclusion: "o app concluiu isso a partir das fontes que a frase cita",
            basisApp: "comparado ou contado pelo app; não está escrito assim em nenhuma das quatro fontes",
            basisSaid: "a frase repete o que você escreveu: {sentence}",
            quoteInDocument: "a citação está palavra por palavra no documento",
            quoteInPicture: "a citação está palavra por palavra no texto reconhecido da captura",
            quoteInMessages: "a citação está palavra por palavra nas suas mensagens",
            quoteOfAnswer: "citação palavra por palavra da resposta {n}",
            more: "Mais {count} afirmações não cabem nesta resposta. Pergunte sobre uma única resposta para ver todas as afirmações dela.",
            method: "É assim que o app decide, nesta ordem: 1. Uma frase que o próprio app formou a partir da lista de lugares dele ou da sua lista de palavras é indicada assim; nenhuma das duas é uma das quatro fontes. 2. Uma frase que repete o que você escreveu conta como suas mensagens, mesmo que os nomes dela também estejam no documento. 3. Uma citação palavra por palavra conta como a fonte em que está. 4. Fora isso, decide a fonte que tem mais nomes e números da frase; em caso de empate, a ordem é captura de tela, documento, mensagens. 5. Uma frase da qual nada está em nenhuma fonte foi formulada pelo modelo de linguagem ou, numa resposta do app, pelo app."),
        .russian: Phrases(
            introOne: "Откуда взято каждое утверждение предыдущего ответа:",
            introAll: "Откуда взято каждое утверждение всех ответов в этом чате на данный момент:",
            noneOfFour: "ни один из четырёх источников, а {source}",
            placeList: "список мест приложения", wordList: "твой список слов", appItself: "само приложение",
            basisPlaceList: "приложение посмотрело в своём списке мест",
            basisWordList: "приложение посмотрело в твоём списке слов",
            basisConclusion: "приложение вывело это из источников, которые названы в предложении",
            basisApp: "сравнило или посчитало приложение; в таком виде этого нет ни в одном из четырёх источников",
            basisSaid: "предложение повторяет написанное тобой: {sentence}",
            quoteInDocument: "цитата дословно есть в документе",
            quoteInPicture: "цитата дословно есть в распознанном тексте снимка",
            quoteInMessages: "цитата дословно есть в твоих сообщениях",
            quoteOfAnswer: "дословная цитата из ответа {n}",
            more: "Ещё утверждений, которые не поместились в этот ответ: {count}. Спроси об одном ответе, чтобы получить все его утверждения.",
            method: "Приложение решает так, в этом порядке: 1. Предложение, которое приложение само составило по своему списку мест или по твоему списку слов, так и называется; ни то, ни другое не входит в четыре источника. 2. Предложение, которое повторяет написанное тобой, относится к твоим сообщениям, даже если его имена есть и в документе. 3. Дословная цитата относится к источнику, в котором она стоит. 4. Иначе решает источник, где больше всего имён и чисел предложения; при равенстве порядок такой: снимок экрана, документ, сообщения. 5. Предложение, из которого ничего нет ни в одном источнике, сформулировала языковая модель, а в ответе приложения само приложение."),
        .ukrainian: Phrases(
            introOne: "Звідки кожне твердження попередньої відповіді:",
            introAll: "Звідки кожне твердження всіх відповідей у цьому чаті на цей момент:",
            noneOfFour: "жодне з чотирьох джерел, а {source}",
            placeList: "список місць застосунку", wordList: "твій список слів", appItself: "сам застосунок",
            basisPlaceList: "застосунок подивився у своєму списку місць",
            basisWordList: "застосунок подивився у твоєму списку слів",
            basisConclusion: "застосунок вивів це з джерел, які названо в реченні",
            basisApp: "порівняв або порахував застосунок; у такому вигляді цього немає в жодному з чотирьох джерел",
            basisSaid: "речення повторює написане тобою: {sentence}",
            quoteInDocument: "цитата дослівно є в документі",
            quoteInPicture: "цитата дослівно є в розпізнаному тексті знімка",
            quoteInMessages: "цитата дослівно є у твоїх повідомленнях",
            quoteOfAnswer: "дослівна цитата з відповіді {n}",
            more: "Ще тверджень, які не вмістилися в цю відповідь: {count}. Запитай про одну відповідь, щоб отримати всі її твердження.",
            method: "Застосунок вирішує так, у цьому порядку: 1. Речення, яке застосунок сам склав за своїм списком місць або за твоїм списком слів, так і називається; ні те, ні інше не входить до чотирьох джерел. 2. Речення, яке повторює написане тобою, належить до твоїх повідомлень, навіть якщо його імена є і в документі. 3. Дослівна цитата належить до джерела, в якому вона стоїть. 4. Інакше вирішує джерело, де найбільше імен і чисел речення; за рівності порядок такий: знімок екрана, документ, повідомлення. 5. Речення, з якого нічого немає в жодному джерелі, сформулювала мовна модель, а у відповіді застосунку сам застосунок."),
        .greek: Phrases(
            introOne: "Από πού προέρχεται κάθε δήλωση της προηγούμενης απάντησης:",
            introAll: "Από πού προέρχεται κάθε δήλωση όλων των απαντήσεων αυτής της συνομιλίας μέχρι τώρα:",
            noneOfFour: "καμία από τις τέσσερις πηγές, αλλά {source}",
            placeList: "η λίστα τόπων της εφαρμογής", wordList: "η λίστα λέξεών σου", appItself: "η ίδια η εφαρμογή",
            basisPlaceList: "η εφαρμογή κοίταξε στη λίστα τόπων της",
            basisWordList: "η εφαρμογή κοίταξε στη λίστα λέξεών σου",
            basisConclusion: "η εφαρμογή το συμπέρανε από τις πηγές που αναφέρει η πρόταση",
            basisApp: "το σύγκρινε ή το μέτρησε η εφαρμογή· δεν είναι γραμμένο έτσι σε καμία από τις τέσσερις πηγές",
            basisSaid: "η πρόταση επαναλαμβάνει αυτό που έγραψες: {sentence}",
            quoteInDocument: "το παράθεμα υπάρχει λέξη προς λέξη στο έγγραφο",
            quoteInPicture: "το παράθεμα υπάρχει λέξη προς λέξη στο αναγνωρισμένο κείμενο του στιγμιότυπου",
            quoteInMessages: "το παράθεμα υπάρχει λέξη προς λέξη στα μηνύματά σου",
            quoteOfAnswer: "παράθεμα λέξη προς λέξη από την απάντηση {n}",
            more: "Άλλες {count} δηλώσεις δεν χωρούν σε αυτή την απάντηση. Ρώτα για μία μόνο απάντηση για να πάρεις όλες τις δηλώσεις της.",
            method: "Έτσι αποφασίζει η εφαρμογή, με αυτή τη σειρά: 1. Μια πρόταση που έφτιαξε η ίδια η εφαρμογή από τη λίστα τόπων της ή από τη λίστα λέξεών σου ονομάζεται έτσι· καμία από τις δύο δεν είναι μία από τις τέσσερις πηγές. 2. Μια πρόταση που επαναλαμβάνει αυτό που έγραψες μετρά ως τα μηνύματά σου, ακόμη κι αν τα ονόματά της υπάρχουν και στο έγγραφο. 3. Ένα παράθεμα λέξη προς λέξη μετρά ως η πηγή στην οποία βρίσκεται. 4. Αλλιώς αποφασίζει η πηγή που έχει τα περισσότερα ονόματα και αριθμούς της πρότασης· σε ισοπαλία η σειρά είναι στιγμιότυπο οθόνης, έγγραφο, μηνύματα. 5. Μια πρόταση από την οποία τίποτα δεν υπάρχει σε καμία πηγή τη διατύπωσε το γλωσσικό μοντέλο ή, σε απάντηση της εφαρμογής, η εφαρμογή."),
        .japanese: Phrases(
            introOne: "前の回答の各記述の出どころ：",
            introAll: "このチャットのこれまでのすべての回答について、各記述の出どころ：",
            noneOfFour: "4つの出どころのどれでもなく、{source}",
            placeList: "アプリの地名リスト", wordList: "あなたの単語リスト", appItself: "アプリ自身",
            basisPlaceList: "アプリが自分の地名リストを調べました",
            basisWordList: "アプリがあなたの単語リストを調べました",
            basisConclusion: "その文が挙げる出どころからアプリが導いた結論です",
            basisApp: "アプリが比べたり数えたりした結果で、4つの出どころのどこにもこの形では書かれていません",
            basisSaid: "あなたが書いたことを繰り返しています：{sentence}",
            quoteInDocument: "引用は書類に一字一句そのままあります",
            quoteInPicture: "引用はスクリーンショットの認識文字に一字一句そのままあります",
            quoteInMessages: "引用はあなたのメッセージに一字一句そのままあります",
            quoteOfAnswer: "回答{n}からの一字一句そのままの引用",
            more: "ほかに{count}件の記述はこの回答に入りきりません。回答をひとつ指定すれば、その記述をすべてお見せします。",
            method: "アプリは次の順で判断します。1. アプリ自身が地名リストやあなたの単語リストから作った文は、そのとおりに示します。どちらも4つの出どころには入りません。2. あなたが書いたことを繰り返す文は、名前が書類にもあっても、あなたのメッセージとします。3. 一字一句そのままの引用は、それが書かれている出どころとします。4. それ以外は、文の名前や数字がいちばん多くある出どころとし、同数ならスクリーンショット、書類、メッセージの順です。5. どの出どころにも何もない文は言語モデルが書いたもの、アプリの回答ならアプリが書いたものです。"),
        .korean: Phrases(
            introOne: "이전 답변의 각 진술의 출처:",
            introAll: "이 채팅의 지금까지 모든 답변에 대한 각 진술의 출처:",
            noneOfFour: "네 가지 출처 중 어느 것도 아니고 {source}",
            placeList: "앱의 지명 목록", wordList: "단어 목록", appItself: "앱 자체",
            basisPlaceList: "앱이 자체 지명 목록에서 확인함",
            basisWordList: "앱이 단어 목록에서 확인함",
            basisConclusion: "문장에 나온 출처들로부터 앱이 내린 결론",
            basisApp: "앱이 비교하거나 센 결과이며, 네 가지 출처 어디에도 이런 형태로 적혀 있지 않음",
            basisSaid: "보내신 내용을 다시 말한 문장임: {sentence}",
            quoteInDocument: "인용문이 문서에 글자 그대로 있음",
            quoteInPicture: "인용문이 스크린샷의 인식된 텍스트에 글자 그대로 있음",
            quoteInMessages: "인용문이 보내신 메시지에 글자 그대로 있음",
            quoteOfAnswer: "답변 {n}의 글자 그대로의 인용",
            more: "그 밖의 진술 {count}개는 이 답변에 다 들어가지 않습니다. 답변 하나를 지정해 물으시면 그 진술을 모두 보여 드립니다.",
            method: "앱은 다음 순서로 판단합니다. 1. 앱이 자체 지명 목록이나 단어 목록으로 만든 문장은 그대로 그렇게 표시합니다. 둘 다 네 가지 출처에 들지 않습니다. 2. 보내신 내용을 다시 말한 문장은, 그 이름이 문서에도 있더라도 보내신 메시지로 봅니다. 3. 글자 그대로의 인용은 그것이 적혀 있는 출처로 봅니다. 4. 그 밖에는 문장의 이름과 숫자가 가장 많이 있는 출처로 정하고, 같으면 스크린샷, 문서, 메시지 순입니다. 5. 어느 출처에도 없는 문장은 언어 모델이 쓴 것이며, 앱의 답변이라면 앱이 쓴 것입니다."),
        .mandarin: Phrases(
            introOne: "上一个回答中每句话的来源：",
            introAll: "这个聊天到目前为止所有回答中每句话的来源：",
            noneOfFour: "不属于这四个来源，而是{source}",
            placeList: "应用的地名列表", wordList: "你的词语列表", appItself: "应用本身",
            basisPlaceList: "应用查了自己的地名列表",
            basisWordList: "应用查了你的词语列表",
            basisConclusion: "应用根据这句话提到的来源得出的结论",
            basisApp: "由应用比较或计数得出；四个来源里都没有这样写",
            basisSaid: "这句话复述了你写的内容：{sentence}",
            quoteInDocument: "引文一字不差地出现在文档中",
            quoteInPicture: "引文一字不差地出现在截图的识别文字中",
            quoteInMessages: "引文一字不差地出现在你的消息中",
            quoteOfAnswer: "一字不差地引自回答{n}",
            more: "还有{count}句话放不进这个回答。只问其中一个回答，就能看到它的全部句子。",
            method: "应用按以下顺序判断：1. 应用自己根据地名列表或你的词语列表写出的句子，就照实标明；这两者都不属于四个来源。2. 复述你所写内容的句子算作你的消息，即使其中的名字也出现在文档里。3. 一字不差的引文算作它所在的来源。4. 否则看句中的名字和数字在哪个来源出现得最多；数量相同时，顺序是截图、文档、消息。5. 在任何来源里都找不到的句子是语言模型写的；如果是应用的回答，则是应用写的。"),
        .traditionalChinese: Phrases(
            introOne: "上一則回答中每句話的來源：",
            introAll: "這個聊天到目前為止所有回答中每句話的來源：",
            noneOfFour: "不屬於這四個來源，而是{source}",
            placeList: "App 的地名列表", wordList: "你的字詞列表", appItself: "App 本身",
            basisPlaceList: "App 查了自己的地名列表",
            basisWordList: "App 查了你的字詞列表",
            basisConclusion: "App 根據這句話提到的來源得出的結論",
            basisApp: "由 App 比較或計數得出；四個來源裡都沒有這樣寫",
            basisSaid: "這句話複述了你寫的內容：{sentence}",
            quoteInDocument: "引文一字不差地出現在文件中",
            quoteInPicture: "引文一字不差地出現在截圖的辨識文字中",
            quoteInMessages: "引文一字不差地出現在你的訊息中",
            quoteOfAnswer: "一字不差地引自回答{n}",
            more: "還有{count}句話放不進這則回答。只問其中一則回答，就能看到它的全部句子。",
            method: "App 依照以下順序判斷：1. App 自己根據地名列表或你的字詞列表寫出的句子，就照實標明；這兩者都不屬於四個來源。2. 複述你所寫內容的句子算作你的訊息，即使其中的名字也出現在文件裡。3. 一字不差的引文算作它所在的來源。4. 否則看句中的名字和數字在哪個來源出現得最多；數量相同時，順序是截圖、文件、訊息。5. 在任何來源裡都找不到的句子是語言模型寫的；如果是 App 的回答，則是 App 寫的。"),
        .cantonese: Phrases(
            introOne: "上一個回答每句說話嘅來源：",
            introAll: "呢個對話到而家為止所有回答每句說話嘅來源：",
            noneOfFour: "唔屬於呢四個來源，而係{source}",
            placeList: "App 嘅地名清單", wordList: "你嘅詞語清單", appItself: "App 自己",
            basisPlaceList: "App 查過自己嘅地名清單",
            basisWordList: "App 查過你嘅詞語清單",
            basisConclusion: "App 根據呢句說話提到嘅來源得出嘅結論",
            basisApp: "由 App 比較或者數出嚟；四個來源都冇咁樣寫",
            basisSaid: "呢句說話重複咗你寫嘅內容：{sentence}",
            quoteInDocument: "引文一字不差咁喺文件入面",
            quoteInPicture: "引文一字不差咁喺截圖辨識到嘅文字入面",
            quoteInMessages: "引文一字不差咁喺你嘅訊息入面",
            quoteOfAnswer: "一字不差咁引自回答{n}",
            more: "仲有{count}句說話放唔落呢個回答。淨係問其中一個回答，就可以睇到佢全部句子。",
            method: "App 按以下次序判斷：1. App 自己根據地名清單或者你嘅詞語清單寫出嚟嘅句子，就照實標明；呢兩樣都唔屬於四個來源。2. 重複你所寫內容嘅句子算係你嘅訊息，就算入面嘅名都出現喺文件。3. 一字不差嘅引文算係佢所在嘅來源。4. 其他情況就睇句子入面嘅名同數字喺邊個來源出現得最多；數量一樣嘅話，次序係截圖、文件、訊息。5. 喺任何來源都搵唔到嘅句子係語言模型寫嘅；如果係 App 嘅回答，就係 App 寫嘅。"),
    ]
}
