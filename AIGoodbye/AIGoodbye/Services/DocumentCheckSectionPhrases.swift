//
//  DocumentCheckSectionPhrases.swift
//  AIGoodbye
//
//  The sentences of the app's check of all earlier answers, and of the
//  checks that came with it (totals, schooling given as work, details
//  called missing), in every app language (see `DocumentCheck`).
//

import Foundation

nonisolated extension DocumentCheck {

    struct SectionPhrases: Sendable {
        let introAll: String
        /// Before the findings of one earlier answer ("{number}").
        let answerLabel: String
        let ownAnswers: String
        let nothingFound: String
        let total: String
        let span: String
        let schoolAsWork: String
        /// After a wrong period that is another entry's.
        let periodOf: String
        let missingWrong: String
        let missingRight: String
        let detailGiven: String
        /// A statement with the mark `DocumentFacts.marked` gives it.
        let marked: String
        /// An explicit check of an answer with nothing the app can compare.
        let nothingChecked: String
        /// A check of the app's own answer from the document, or of its check.
        let ownAnswer: String
        let ownCheck: String
        /// A name called real (or made up), with the document's line that
        /// its names are made up.
        let invented: String
        /// A name said to stand under a heading it is not under.
        let notUnder: String

        static func `for`(_ language: AppLanguage) -> SectionPhrases {
            DocumentCheck.sectionPhrases[language] ?? DocumentCheck.sectionPhrases[.english]!
        }
    }

    static let sectionPhrases: [AppLanguage: SectionPhrases] = [
        .english: SectionPhrases(
            introAll: "I compared the earlier answers with the document:",
            answerLabel: "Answer {number}:",
            ownAnswers: "Answers the app took straight from the document: {numbers}.",
            nothingFound: "The app found nothing in the earlier answers that it can compare with the document itself.",
            total: "“{quote}”. According to the document, {total} in all ({periods}).",
            span: "“{quote}”. Under {headings}, the document runs from {from} to {to}.",
            schoolAsWork: "{subject}: listed in the document under “{heading}”, not as a workplace.",
            periodOf: "{claimed} is the period of {other} in the document.",
            missingWrong: "“{quote}”. The document does give: {entries}.",
            missingRight: "“{quote}”. The document indeed has nothing on it.",
            detailGiven: "“{quote}”. The document does give: {details}.",
            marked: "“{quote}” ({mark}).",
            nothingChecked: "In this answer the app found nothing it can compare with the document; what the language model writes beyond that is not in the document as such.",
            ownAnswer: "The last answer was taken or worked out from the document by the app itself, not by the language model; it shows what the document says.",
            ownCheck: "The last answer already was the app's comparison with the document.",
            invented: "“{quote}”. The document says: “{line}”",
            notUnder: "“{name}” is not under “{heading}” in the document, but under {headings}."),
        .german: SectionPhrases(
            introAll: "Ich habe die bisherigen Antworten mit dem Dokument verglichen:",
            answerLabel: "Antwort {number}:",
            ownAnswers: "Antworten, die die App selbst aus dem Dokument genommen hat: {numbers}.",
            nothingFound: "In den bisherigen Antworten hat die App nichts gefunden, das sie selbst mit dem Dokument vergleichen kann.",
            total: "„{quote}“. Laut Dokument zusammen {total} ({periods}).",
            span: "„{quote}“. Unter {headings} reicht das Dokument von {from} bis {to}.",
            schoolAsWork: "{subject}: steht im Dokument unter „{heading}“, nicht als Arbeitsstelle.",
            periodOf: "{claimed} steht im Dokument bei {other}.",
            missingWrong: "„{quote}“. Im Dokument steht dazu: {entries}.",
            missingRight: "„{quote}“. Dazu steht im Dokument tatsächlich nichts.",
            detailGiven: "„{quote}“. Im Dokument steht eine Angabe zu: {details}.",
            marked: "„{quote}“ ({mark}).",
            nothingChecked: "In dieser Antwort fand die App keine Angaben, die sie mit dem Dokument abgleichen kann; was das Sprachmodell darüber hinaus schreibt, steht so nicht im Dokument.",
            ownAnswer: "Die letzte Antwort hat die App selbst aus dem Dokument genommen oder berechnet, nicht das Sprachmodell; sie gibt wieder, was im Dokument steht.",
            ownCheck: "Die letzte Antwort war schon der Abgleich der App mit dem Dokument.",
            invented: "„{quote}“. Im Dokument steht dazu: „{line}“",
            notUnder: "„{name}“ steht im Dokument nicht unter „{heading}“, sondern unter {headings}."),
        .french: SectionPhrases(
            introAll: "J'ai comparé les réponses précédentes avec le document :",
            answerLabel: "Réponse {number} :",
            ownAnswers: "Réponses que l'app a tirées elle-même du document : {numbers}.",
            nothingFound: "Dans les réponses précédentes, l'app n'a rien trouvé qu'elle puisse comparer elle-même avec le document.",
            total: "« {quote} ». D'après le document, {total} au total ({periods}).",
            span: "« {quote} ». Sous {headings}, le document va de {from} à {to}.",
            schoolAsWork: "{subject} : figure dans le document sous « {heading} », pas comme lieu de travail.",
            periodOf: "Dans le document, {claimed} est la période de {other}.",
            missingWrong: "« {quote} ». Le document indique pourtant : {entries}.",
            missingRight: "« {quote} ». Le document ne dit effectivement rien à ce sujet.",
            detailGiven: "« {quote} ». Le document indique pourtant : {details}.",
            marked: "« {quote} » ({mark}).",
            nothingChecked: "Dans cette réponse, l'app n'a rien trouvé qu'elle puisse comparer avec le document ; ce que le modèle de langage écrit en plus ne figure pas tel quel dans le document.",
            ownAnswer: "La dernière réponse a été tirée ou calculée du document par l'app elle-même, pas par le modèle de langage ; elle reprend ce que dit le document.",
            ownCheck: "La dernière réponse était déjà la comparaison de l'app avec le document.",
            invented: "« {quote} ». Le document indique : « {line} »",
            notUnder: "« {name} » ne figure pas sous « {heading} » dans le document, mais sous {headings}."),
        .spanish: SectionPhrases(
            introAll: "He comparado las respuestas anteriores con el documento:",
            answerLabel: "Respuesta {number}:",
            ownAnswers: "Respuestas que la app tomó directamente del documento: {numbers}.",
            nothingFound: "En las respuestas anteriores, la app no ha encontrado nada que pueda comparar por sí misma con el documento.",
            total: "«{quote}». Según el documento, {total} en total ({periods}).",
            span: "«{quote}». En {headings}, el documento va de {from} a {to}.",
            schoolAsWork: "{subject}: en el documento figura en «{heading}», no como lugar de trabajo.",
            periodOf: "En el documento, {claimed} es el periodo de {other}.",
            missingWrong: "«{quote}». El documento sí indica: {entries}.",
            missingRight: "«{quote}». El documento, en efecto, no dice nada al respecto.",
            detailGiven: "«{quote}». El documento sí indica: {details}.",
            marked: "«{quote}» ({mark}).",
            nothingChecked: "En esta respuesta, la app no encontró nada que pueda comparar con el documento; lo que el modelo de lenguaje escribe además no figura así en el documento.",
            ownAnswer: "La última respuesta la tomó o calculó la propia app a partir del documento, no el modelo de lenguaje; recoge lo que dice el documento.",
            ownCheck: "La última respuesta ya era la comparación de la app con el documento.",
            invented: "«{quote}». El documento dice: «{line}»",
            notUnder: "«{name}» no figura en «{heading}» en el documento, sino en {headings}."),
        .italian: SectionPhrases(
            introAll: "Ho confrontato le risposte precedenti con il documento:",
            answerLabel: "Risposta {number}:",
            ownAnswers: "Risposte che l'app ha preso direttamente dal documento: {numbers}.",
            nothingFound: "Nelle risposte precedenti l'app non ha trovato nulla che possa confrontare da sola con il documento.",
            total: "«{quote}». Secondo il documento, {total} in tutto ({periods}).",
            span: "«{quote}». Sotto {headings}, il documento va dal {from} al {to}.",
            schoolAsWork: "{subject}: nel documento è sotto «{heading}», non come posto di lavoro.",
            periodOf: "Nel documento, {claimed} è il periodo di {other}.",
            missingWrong: "«{quote}». Il documento invece riporta: {entries}.",
            missingRight: "«{quote}». In effetti il documento non dice nulla in proposito.",
            detailGiven: "«{quote}». Il documento invece riporta: {details}.",
            marked: "«{quote}» ({mark}).",
            nothingChecked: "In questa risposta l'app non ha trovato nulla da confrontare con il documento; ciò che il modello linguistico scrive in più non è scritto così nel documento.",
            ownAnswer: "L'ultima risposta l'ha presa o calcolata dal documento l'app stessa, non il modello linguistico; riporta ciò che dice il documento.",
            ownCheck: "L'ultima risposta era già il confronto dell'app con il documento.",
            invented: "«{quote}». Il documento dice: «{line}»",
            notUnder: "Nel documento «{name}» non è sotto «{heading}», ma sotto {headings}."),
        .portuguese: SectionPhrases(
            introAll: "Comparei as respostas anteriores com o documento:",
            answerLabel: "Resposta {number}:",
            ownAnswers: "Respostas que o app tirou diretamente do documento: {numbers}.",
            nothingFound: "Nas respostas anteriores, o app não encontrou nada que possa comparar sozinho com o documento.",
            total: "“{quote}”. Segundo o documento, {total} no total ({periods}).",
            span: "“{quote}”. Em {headings}, o documento vai de {from} a {to}.",
            schoolAsWork: "{subject}: no documento está em “{heading}”, não como local de trabalho.",
            periodOf: "No documento, {claimed} é o período de {other}.",
            missingWrong: "“{quote}”. O documento indica, sim: {entries}.",
            missingRight: "“{quote}”. De fato, o documento não diz nada sobre isso.",
            detailGiven: "“{quote}”. O documento indica, sim: {details}.",
            marked: "“{quote}” ({mark}).",
            nothingChecked: "Nesta resposta, o app não encontrou nada que possa comparar com o documento; o que o modelo de linguagem escreve além disso não consta assim no documento.",
            ownAnswer: "A última resposta foi tirada ou calculada do documento pelo próprio app, não pelo modelo de linguagem; ela reproduz o que diz o documento.",
            ownCheck: "A última resposta já era a comparação do app com o documento.",
            invented: "“{quote}”. O documento diz: “{line}”",
            notUnder: "No documento, “{name}” não está em “{heading}”, mas em {headings}."),
        .russian: SectionPhrases(
            introAll: "Предыдущие ответы сверены с документом:",
            answerLabel: "Ответ {number}:",
            ownAnswers: "Ответы, которые приложение взяло прямо из документа: {numbers}.",
            nothingFound: "В предыдущих ответах приложение не нашло ничего, что могло бы само сверить с документом.",
            total: "«{quote}». По документу всего {total} ({periods}).",
            span: "«{quote}». В разделе {headings} документ охватывает период с {from} по {to}.",
            schoolAsWork: "{subject}: в документе в разделе «{heading}», а не как место работы.",
            periodOf: "В документе {claimed} относится к записи «{other}».",
            missingWrong: "«{quote}». В документе это есть: {entries}.",
            missingRight: "«{quote}». В документе об этом действительно ничего нет.",
            detailGiven: "«{quote}». В документе это есть: {details}.",
            marked: "«{quote}» ({mark}).",
            nothingChecked: "В этом ответе приложение не нашло ничего, что можно сверить с документом; того, что языковая модель пишет сверх этого, в документе в таком виде нет.",
            ownAnswer: "Последний ответ приложение само взяло или рассчитало по документу, а не языковая модель; он передаёт то, что сказано в документе.",
            ownCheck: "Последний ответ уже был сверкой приложения с документом.",
            invented: "«{quote}». В документе сказано: «{line}»",
            notUnder: "В документе «{name}» не в разделе «{heading}», а в разделе {headings}."),
        .ukrainian: SectionPhrases(
            introAll: "Попередні відповіді звірено з документом:",
            answerLabel: "Відповідь {number}:",
            ownAnswers: "Відповіді, які застосунок узяв прямо з документа: {numbers}.",
            nothingFound: "У попередніх відповідях застосунок не знайшов нічого, що міг би сам звірити з документом.",
            total: "«{quote}». За документом разом {total} ({periods}).",
            span: "«{quote}». У розділі {headings} документ охоплює період з {from} по {to}.",
            schoolAsWork: "{subject}: у документі в розділі «{heading}», а не як місце роботи.",
            periodOf: "У документі {claimed} стосується запису «{other}».",
            missingWrong: "«{quote}». У документі це є: {entries}.",
            missingRight: "«{quote}». У документі про це справді нічого немає.",
            detailGiven: "«{quote}». У документі це є: {details}.",
            marked: "«{quote}» ({mark}).",
            nothingChecked: "У цій відповіді застосунок не знайшов нічого, що можна звірити з документом; того, що мовна модель пише понад це, у документі в такому вигляді немає.",
            ownAnswer: "Останню відповідь застосунок сам узяв або обчислив за документом, а не мовна модель; вона передає те, що сказано в документі.",
            ownCheck: "Остання відповідь уже була звіркою застосунку з документом.",
            invented: "«{quote}». У документі сказано: «{line}»",
            notUnder: "У документі «{name}» не в розділі «{heading}», а в розділі {headings}."),
        .greek: SectionPhrases(
            introAll: "Σύγκρινα τις προηγούμενες απαντήσεις με το έγγραφο:",
            answerLabel: "Απάντηση {number}:",
            ownAnswers: "Απαντήσεις που η εφαρμογή πήρε απευθείας από το έγγραφο: {numbers}.",
            nothingFound: "Στις προηγούμενες απαντήσεις η εφαρμογή δεν βρήκε τίποτα που να μπορεί να συγκρίνει μόνη της με το έγγραφο.",
            total: "«{quote}». Σύμφωνα με το έγγραφο, συνολικά {total} ({periods}).",
            span: "«{quote}». Στην ενότητα {headings} το έγγραφο καλύπτει από το {from} έως το {to}.",
            schoolAsWork: "{subject}: στο έγγραφο βρίσκεται στην ενότητα «{heading}», όχι ως χώρος εργασίας.",
            periodOf: "Στο έγγραφο, το {claimed} είναι η περίοδος του «{other}».",
            missingWrong: "«{quote}». Το έγγραφο όμως αναφέρει: {entries}.",
            missingRight: "«{quote}». Πράγματι, το έγγραφο δεν αναφέρει τίποτα σχετικά.",
            detailGiven: "«{quote}». Το έγγραφο όμως αναφέρει: {details}.",
            marked: "«{quote}» ({mark}).",
            nothingChecked: "Σε αυτή την απάντηση η εφαρμογή δεν βρήκε τίποτα που να μπορεί να συγκρίνει με το έγγραφο· όσα γράφει επιπλέον το γλωσσικό μοντέλο δεν υπάρχουν έτσι στο έγγραφο.",
            ownAnswer: "Την τελευταία απάντηση την πήρε ή την υπολόγισε η ίδια η εφαρμογή από το έγγραφο, όχι το γλωσσικό μοντέλο· αποδίδει ό,τι λέει το έγγραφο.",
            ownCheck: "Η τελευταία απάντηση ήταν ήδη η σύγκριση της εφαρμογής με το έγγραφο.",
            invented: "«{quote}». Το έγγραφο λέει: «{line}»",
            notUnder: "Στο έγγραφο το «{name}» δεν βρίσκεται στην ενότητα «{heading}», αλλά στην ενότητα {headings}."),
        .japanese: SectionPhrases(
            introAll: "これまでの回答を文書と照合しました：",
            answerLabel: "回答{number}：",
            ownAnswers: "アプリが文書から直接取った回答：{numbers}。",
            nothingFound: "これまでの回答には、アプリが自分で文書と照合できる内容はありませんでした。",
            total: "「{quote}」。文書によると合計{total}です（{periods}）。",
            span: "「{quote}」。文書の{headings}の項目は{from}から{to}までです。",
            schoolAsWork: "{subject}：文書では「{heading}」の項目にあり、勤務先ではありません。",
            periodOf: "文書では、{claimed}は「{other}」の期間です。",
            missingWrong: "「{quote}」。文書には記載があります：{entries}。",
            missingRight: "「{quote}」。文書には確かにその記載はありません。",
            detailGiven: "「{quote}」。文書には記載があります：{details}。",
            marked: "「{quote}」（{mark}）。",
            nothingChecked: "この回答には、アプリが文書と照合できる内容がありませんでした。言語モデルがそれ以外に書いていることは、そのままの形では文書にありません。",
            ownAnswer: "前の回答は、言語モデルではなくアプリ自身が文書から取り出したか計算したもので、文書の内容をそのまま示しています。",
            ownCheck: "前の回答は、すでにアプリによる文書との照合でした。",
            invented: "「{quote}」。文書には次のように書かれています：「{line}」",
            notUnder: "文書では「{name}」は「{heading}」の項目ではなく、{headings}の項目にあります。"),
        .korean: SectionPhrases(
            introAll: "이전 답변들을 문서와 대조했습니다:",
            answerLabel: "답변 {number}:",
            ownAnswers: "앱이 문서에서 직접 가져온 답변: {numbers}.",
            nothingFound: "이전 답변에서 앱이 직접 문서와 대조할 수 있는 내용을 찾지 못했습니다.",
            total: "‘{quote}’. 문서에 따르면 합계 {total}입니다({periods}).",
            span: "‘{quote}’. 문서의 {headings} 항목은 {from}부터 {to}까지입니다.",
            schoolAsWork: "{subject}: 문서에서는 ‘{heading}’ 항목에 있으며, 근무지가 아닙니다.",
            periodOf: "문서에서 {claimed}은(는) ‘{other}’의 기간입니다.",
            missingWrong: "‘{quote}’. 문서에는 다음이 적혀 있습니다: {entries}.",
            missingRight: "‘{quote}’. 문서에는 실제로 그 내용이 없습니다.",
            detailGiven: "‘{quote}’. 문서에는 다음이 적혀 있습니다: {details}.",
            marked: "‘{quote}’ ({mark}).",
            nothingChecked: "이 답변에서 앱이 문서와 대조할 수 있는 내용을 찾지 못했습니다. 언어 모델이 그 밖에 쓴 내용은 문서에 그대로 있지 않습니다.",
            ownAnswer: "이전 답변은 언어 모델이 아니라 앱이 문서에서 직접 가져오거나 계산한 것으로, 문서의 내용을 그대로 보여 줍니다.",
            ownCheck: "이전 답변은 이미 앱이 문서와 대조한 결과였습니다.",
            invented: "‘{quote}’. 문서에는 이렇게 적혀 있습니다: ‘{line}’",
            notUnder: "문서에서 ‘{name}’은(는) ‘{heading}’ 항목이 아니라 {headings} 항목에 있습니다."),
        .mandarin: SectionPhrases(
            introAll: "我把之前的回答与文档核对了一遍：",
            answerLabel: "回答{number}：",
            ownAnswers: "应用直接从文档中取出的回答：{numbers}。",
            nothingFound: "在之前的回答中，应用没有找到可以自行与文档核对的内容。",
            total: "“{quote}”。按文档合计{total}（{periods}）。",
            span: "“{quote}”。文档中{headings}下的时间是从{from}到{to}。",
            schoolAsWork: "{subject}：文档中列在“{heading}”下，不是工作单位。",
            periodOf: "文档中，{claimed}是“{other}”的时间段。",
            missingWrong: "“{quote}”。文档中其实写有：{entries}。",
            missingRight: "“{quote}”。文档中确实没有这方面的内容。",
            detailGiven: "“{quote}”。文档中其实写有：{details}。",
            marked: "“{quote}”（{mark}）。",
            nothingChecked: "在这个回答中，应用没有找到可以与文档核对的内容；语言模型另外写的内容，文档中并没有这样写。",
            ownAnswer: "上一个回答是应用自己从文档中取出或算出的，不是语言模型；它反映的是文档中的内容。",
            ownCheck: "上一个回答已经是应用与文档的核对结果。",
            invented: "“{quote}”。文档中写的是：“{line}”",
            notUnder: "文档中“{name}”不在“{heading}”下，而在{headings}下。"),
        .traditionalChinese: SectionPhrases(
            introAll: "我把先前的回答和文件比對過了：",
            answerLabel: "回答{number}：",
            ownAnswers: "App 直接從文件取出的回答：{numbers}。",
            nothingFound: "在先前的回答中，App 沒有找到可以自行和文件比對的內容。",
            total: "「{quote}」。依文件計算，合計{total}（{periods}）。",
            span: "「{quote}」。文件中{headings}下的期間是從{from}到{to}。",
            schoolAsWork: "{subject}：文件中列在「{heading}」下，不是工作地點。",
            periodOf: "在文件中，{claimed}是「{other}」的期間。",
            missingWrong: "「{quote}」。文件中其實有寫：{entries}。",
            missingRight: "「{quote}」。文件中確實沒有這方面的內容。",
            detailGiven: "「{quote}」。文件中其實有寫：{details}。",
            marked: "「{quote}」（{mark}）。",
            nothingChecked: "在這個回答中，App 沒有找到可以和文件比對的內容；語言模型另外寫的部分，文件中並沒有這樣寫。",
            ownAnswer: "上一個回答是 App 自己從文件取出或算出來的，不是語言模型；它呈現的是文件的內容。",
            ownCheck: "上一個回答已經是 App 和文件比對的結果。",
            invented: "「{quote}」。文件中寫的是：「{line}」",
            notUnder: "在文件中，「{name}」不在「{heading}」下，而是在{headings}下。"),
        .cantonese: SectionPhrases(
            introAll: "我將之前嘅答案同文件核對咗一次：",
            answerLabel: "答案{number}：",
            ownAnswers: "個app直接由文件攞嘅答案：{numbers}。",
            nothingFound: "喺之前嘅答案入面，個app搵唔到可以自己同文件核對嘅內容。",
            total: "「{quote}」。按文件合共{total}（{periods}）。",
            span: "「{quote}」。文件入面{headings}下面嘅時間係由{from}到{to}。",
            schoolAsWork: "{subject}：文件入面列喺「{heading}」下面，唔係工作地方。",
            periodOf: "文件入面，{claimed}係「{other}」嘅時段。",
            missingWrong: "「{quote}」。文件入面其實有寫：{entries}。",
            missingRight: "「{quote}」。文件入面的確冇呢方面嘅內容。",
            detailGiven: "「{quote}」。文件入面其實有寫：{details}。",
            marked: "「{quote}」（{mark}）。",
            nothingChecked: "喺呢個答案入面，個app搵唔到可以同文件核對嘅內容；語言模型另外寫嘅嘢，文件入面冇咁寫。",
            ownAnswer: "上一個答案係個app自己由文件攞出嚟或者計出嚟，唔係語言模型；佢反映嘅係文件入面嘅內容。",
            ownCheck: "上一個答案已經係個app同文件核對嘅結果。",
            invented: "「{quote}」。文件入面寫住：「{line}」",
            notUnder: "文件入面「{name}」唔喺「{heading}」下面，而係喺{headings}下面。"),
    ]
}
