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
            marked: "“{quote}” ({mark})."),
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
            marked: "„{quote}“ ({mark})."),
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
            marked: "« {quote} » ({mark})."),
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
            marked: "«{quote}» ({mark})."),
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
            marked: "«{quote}» ({mark})."),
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
            marked: "“{quote}” ({mark})."),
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
            marked: "«{quote}» ({mark})."),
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
            marked: "«{quote}» ({mark})."),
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
            marked: "«{quote}» ({mark})."),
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
            marked: "「{quote}」（{mark}）。"),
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
            marked: "‘{quote}’ ({mark})."),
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
            marked: "“{quote}”（{mark}）。"),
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
            marked: "「{quote}」（{mark}）。"),
    ]
}
