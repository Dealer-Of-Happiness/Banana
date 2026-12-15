//
//  DocumentAnswersPhrases.swift
//  AIGoodbye
//
//  The sentences of the answers the app gives from a document itself
//  (`DocumentAnswers`, `DocumentLookup`), in every app language.
//

import Foundation

nonisolated extension DocumentAnswers {

    struct Phrases: Sendable {
        /// How a year is written inside the sentences ("1987", "1987年").
        let year: String
        let birth: String
        let today: String
        let onDate: String
        let inYear: String
        let wholeYear: String
        let span: String
        let beforeBirth: String
        let birthYear: String
        let needsDate: String
        let computed: String
        let aboutSubject: String
        let forYear: String
        let nothingForYear: String
        let future: String
        let under: String
        let fromDocument: String
        /// "Was steht im Dokument über X?" when X is nowhere in it.
        let nothingAbout: String

        func yearLabel(_ value: Int) -> String {
            year.replacingOccurrences(of: "{year}", with: String(value))
        }

        static func `for`(_ language: AppLanguage) -> Phrases {
            DocumentAnswers.phrases[language] ?? DocumentAnswers.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            year: "{year}",
            birth: "The document gives {birth} as the date of birth.",
            today: "Today is {today}, so that is {age} years.",
            onDate: "On {date}: {age} years old.",
            inYear: "In {year}: {before} years old until {dayBefore}, {after} from {birthday}.",
            wholeYear: "In {year}: {age} years old.",
            span: "From {from} to {to}: {min} to {max} years old.",
            beforeBirth: "{when} is before the date of birth.",
            birthYear: "{year} is the year of birth.",
            needsDate: "Ask with a date or a year, and the app works out the age.",
            computed: "The app worked this out from the document itself, not the language model.",
            aboutSubject: "The document says this about “{subject}”:",
            forYear: "The document lists for {year}:",
            nothingForYear: "The document has no entry for {year}.",
            future: "{year} is in the future.",
            under: "under “{heading}”",
            fromDocument: "These details come straight from the document, not from the language model.",
            nothingAbout: "The document says nothing about “{subject}”."),
        .german: Phrases(
            year: "{year}",
            birth: "Im Dokument steht als Geburtsdatum der {birth}.",
            today: "Heute ist der {today}, das sind {age} Jahre.",
            onDate: "Am {date}: {age} Jahre.",
            inYear: "Im Jahr {year}: bis zum {dayBefore} {before} Jahre, ab dem {birthday} {after} Jahre.",
            wholeYear: "Im Jahr {year}: {age} Jahre.",
            span: "Von {from} bis {to}: {min} bis {max} Jahre.",
            beforeBirth: "{when} liegt vor dem Geburtsdatum.",
            birthYear: "{year} ist das Geburtsjahr.",
            needsDate: "Mit einem Datum oder Jahr in der Frage rechnet die App das Alter aus.",
            computed: "Das hat die App selbst aus dem Dokument berechnet, nicht das Sprachmodell.",
            aboutSubject: "Im Dokument steht zu „{subject}“:",
            forYear: "Im Dokument steht für {year}:",
            nothingForYear: "Für {year} steht im Dokument kein Eintrag.",
            future: "{year} liegt in der Zukunft.",
            under: "unter „{heading}“",
            fromDocument: "Diese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell.",
            nothingAbout: "Im Dokument steht zu „{subject}“ nichts."),
        .french: Phrases(
            year: "{year}",
            birth: "Le document indique comme date de naissance le {birth}.",
            today: "Nous sommes le {today}, cela fait donc {age} ans.",
            onDate: "Le {date} : {age} ans.",
            inYear: "En {year} : {before} ans jusqu'au {dayBefore}, {after} ans à partir du {birthday}.",
            wholeYear: "En {year} : {age} ans.",
            span: "De {from} à {to} : de {min} à {max} ans.",
            beforeBirth: "{when} est antérieur à la date de naissance.",
            birthYear: "{year} est l'année de naissance.",
            needsDate: "Avec une date ou une année dans la question, l'app calcule l'âge.",
            computed: "L'app a calculé cela elle-même à partir du document, pas le modèle de langage.",
            aboutSubject: "Voici ce que le document indique pour « {subject} » :",
            forYear: "Le document indique pour {year} :",
            nothingForYear: "Le document ne contient aucune entrée pour {year}.",
            future: "{year} est dans le futur.",
            under: "sous « {heading} »",
            fromDocument: "Ces informations viennent directement du document, pas du modèle de langage.",
            nothingAbout: "Le document ne dit rien sur « {subject} »."),
        .spanish: Phrases(
            year: "{year}",
            birth: "El documento indica como fecha de nacimiento el {birth}.",
            today: "Hoy es {today}, así que son {age} años.",
            onDate: "El {date}: {age} años.",
            inYear: "En {year}: {before} años hasta el {dayBefore}, {after} años desde el {birthday}.",
            wholeYear: "En {year}: {age} años.",
            span: "De {from} a {to}: de {min} a {max} años.",
            beforeBirth: "{when} es anterior a la fecha de nacimiento.",
            birthYear: "{year} es el año de nacimiento.",
            needsDate: "Con una fecha o un año en la pregunta, la app calcula la edad.",
            computed: "Esto lo ha calculado la propia app a partir del documento, no el modelo de lenguaje.",
            aboutSubject: "El documento dice esto sobre «{subject}»:",
            forYear: "El documento indica para {year}:",
            nothingForYear: "El documento no tiene ninguna entrada para {year}.",
            future: "{year} está en el futuro.",
            under: "en «{heading}»",
            fromDocument: "Estos datos vienen directamente del documento, no del modelo de lenguaje.",
            nothingAbout: "El documento no dice nada sobre «{subject}»."),
        .italian: Phrases(
            year: "{year}",
            birth: "Nel documento la data di nascita è il {birth}.",
            today: "Oggi è il {today}, quindi sono {age} anni.",
            onDate: "Il {date}: {age} anni.",
            inYear: "Nel {year}: {before} anni fino al {dayBefore}, {after} anni dal {birthday}.",
            wholeYear: "Nel {year}: {age} anni.",
            span: "Dal {from} al {to}: da {min} a {max} anni.",
            beforeBirth: "{when} è prima della data di nascita.",
            birthYear: "Il {year} è l'anno di nascita.",
            needsDate: "Con una data o un anno nella domanda, l'app calcola l'età.",
            computed: "L'ha calcolato l'app stessa dal documento, non il modello linguistico.",
            aboutSubject: "Ecco cosa dice il documento su «{subject}»:",
            forYear: "Il documento riporta per il {year}:",
            nothingForYear: "Il documento non ha voci per il {year}.",
            future: "Il {year} è nel futuro.",
            under: "sotto «{heading}»",
            fromDocument: "Questi dati vengono direttamente dal documento, non dal modello linguistico.",
            nothingAbout: "Il documento non dice nulla su «{subject}»."),
        .portuguese: Phrases(
            year: "{year}",
            birth: "O documento indica como data de nascimento {birth}.",
            today: "Hoje é {today}, portanto são {age} anos.",
            onDate: "Em {date}: {age} anos.",
            inYear: "Em {year}: {before} anos até {dayBefore}, {after} anos a partir de {birthday}.",
            wholeYear: "Em {year}: {age} anos.",
            span: "De {from} a {to}: de {min} a {max} anos.",
            beforeBirth: "{when} é anterior à data de nascimento.",
            birthYear: "{year} é o ano de nascimento.",
            needsDate: "Com uma data ou um ano na pergunta, o app calcula a idade.",
            computed: "O próprio app calculou isto a partir do documento, não o modelo de linguagem.",
            aboutSubject: "O documento diz isto sobre “{subject}”:",
            forYear: "O documento indica para {year}:",
            nothingForYear: "O documento não tem nenhuma entrada para {year}.",
            future: "{year} está no futuro.",
            under: "em “{heading}”",
            fromDocument: "Estes dados vêm diretamente do documento, não do modelo de linguagem.",
            nothingAbout: "O documento não diz nada sobre “{subject}”."),
        .russian: Phrases(
            year: "{year}",
            birth: "В документе указана дата рождения: {birth}.",
            today: "Сегодня {today}, полных лет: {age}.",
            onDate: "На {date} полных лет: {age}.",
            inYear: "В {year} году: до {dayBefore} полных лет {before}, с {birthday} полных лет {after}.",
            wholeYear: "В {year} году полных лет: {age}.",
            span: "С {from} по {to}: от {min} до {max} лет.",
            beforeBirth: "{when}: это раньше даты рождения.",
            birthYear: "Год рождения: {year}.",
            needsDate: "Если в вопросе есть дата или год, приложение рассчитает возраст.",
            computed: "Это рассчитало само приложение по документу, а не языковая модель.",
            aboutSubject: "В документе о «{subject}» сказано:",
            forYear: "В документе за {year} год указано:",
            nothingForYear: "В документе нет записей за {year} год.",
            future: "{year} год ещё не наступил.",
            under: "в разделе «{heading}»",
            fromDocument: "Эти сведения взяты прямо из документа, а не из языковой модели.",
            nothingAbout: "В документе о «{subject}» ничего не сказано."),
        .ukrainian: Phrases(
            year: "{year}",
            birth: "У документі зазначено дату народження: {birth}.",
            today: "Сьогодні {today}, повних років: {age}.",
            onDate: "На {date} повних років: {age}.",
            inYear: "У {year} році: до {dayBefore} повних років {before}, з {birthday} повних років {after}.",
            wholeYear: "У {year} році повних років: {age}.",
            span: "З {from} по {to}: від {min} до {max} років.",
            beforeBirth: "{when}: це раніше за дату народження.",
            birthYear: "Рік народження: {year}.",
            needsDate: "Якщо в питанні є дата або рік, застосунок обчислить вік.",
            computed: "Це обчислив сам застосунок за документом, а не мовна модель.",
            aboutSubject: "У документі про «{subject}» сказано:",
            forYear: "У документі за {year} рік зазначено:",
            nothingForYear: "У документі немає записів за {year} рік.",
            future: "{year} рік ще не настав.",
            under: "у розділі «{heading}»",
            fromDocument: "Ці відомості взято прямо з документа, а не з мовної моделі.",
            nothingAbout: "У документі про «{subject}» нічого не сказано."),
        .greek: Phrases(
            year: "{year}",
            birth: "Στο έγγραφο η ημερομηνία γέννησης είναι {birth}.",
            today: "Σήμερα είναι {today}, άρα η ηλικία είναι {age} ετών.",
            onDate: "Στις {date}: {age} ετών.",
            inYear: "Το {year}: {before} ετών έως τις {dayBefore}, {after} ετών από τις {birthday}.",
            wholeYear: "Το {year}: {age} ετών.",
            span: "Από το {from} έως το {to}: από {min} έως {max} ετών.",
            beforeBirth: "{when}: πριν από την ημερομηνία γέννησης.",
            birthYear: "Το {year} είναι το έτος γέννησης.",
            needsDate: "Με μια ημερομηνία ή ένα έτος στην ερώτηση, η εφαρμογή υπολογίζει την ηλικία.",
            computed: "Αυτό το υπολόγισε η ίδια η εφαρμογή από το έγγραφο, όχι το γλωσσικό μοντέλο.",
            aboutSubject: "Το έγγραφο αναφέρει για «{subject}»:",
            forYear: "Το έγγραφο αναφέρει για το {year}:",
            nothingForYear: "Το έγγραφο δεν έχει καμία καταχώριση για το {year}.",
            future: "Το {year} είναι στο μέλλον.",
            under: "στην ενότητα «{heading}»",
            fromDocument: "Αυτά τα στοιχεία προέρχονται απευθείας από το έγγραφο, όχι από το γλωσσικό μοντέλο.",
            nothingAbout: "Το έγγραφο δεν αναφέρει τίποτα για «{subject}»."),
        .japanese: Phrases(
            year: "{year}年",
            birth: "文書には生年月日として{birth}と書かれています。",
            today: "今日は{today}なので、{age}歳です。",
            onDate: "{date}時点：{age}歳。",
            inYear: "{year}：{dayBefore}までは{before}歳、{birthday}からは{after}歳。",
            wholeYear: "{year}：{age}歳。",
            span: "{from}から{to}まで：{min}歳から{max}歳。",
            beforeBirth: "{when}は生年月日より前です。",
            birthYear: "{year}は生まれた年です。",
            needsDate: "質問に日付か年を入れると、アプリが年齢を計算します。",
            computed: "これは言語モデルではなく、アプリ自身が文書から計算しました。",
            aboutSubject: "文書には「{subject}」について次のように書かれています：",
            forYear: "文書の{year}の記載：",
            nothingForYear: "文書には{year}の記載がありません。",
            future: "{year}はまだ来ていません。",
            under: "「{heading}」の項目",
            fromDocument: "これらの情報は言語モデルではなく、文書から直接取ったものです。",
            nothingAbout: "文書には「{subject}」についての記載はありません。"),
        .korean: Phrases(
            year: "{year}년",
            birth: "문서에는 생년월일이 {birth}로 적혀 있습니다.",
            today: "오늘은 {today}이므로 만 {age}세입니다.",
            onDate: "{date} 기준: 만 {age}세.",
            inYear: "{year}: {dayBefore}까지 만 {before}세, {birthday}부터 만 {after}세.",
            wholeYear: "{year}: 만 {age}세.",
            span: "{from}부터 {to}까지: 만 {min}세에서 {max}세.",
            beforeBirth: "{when}은(는) 생년월일 이전입니다.",
            birthYear: "{year}은(는) 태어난 해입니다.",
            needsDate: "질문에 날짜나 연도를 넣으면 앱이 나이를 계산합니다.",
            computed: "이 내용은 언어 모델이 아니라 앱이 문서에서 직접 계산했습니다.",
            aboutSubject: "문서에는 ‘{subject}’에 대해 다음과 같이 적혀 있습니다:",
            forYear: "문서의 {year} 항목:",
            nothingForYear: "문서에는 {year} 항목이 없습니다.",
            future: "{year}은(는) 아직 오지 않았습니다.",
            under: "‘{heading}’ 항목",
            fromDocument: "이 정보는 언어 모델이 아니라 문서에서 직접 가져온 것입니다.",
            nothingAbout: "문서에는 ‘{subject}’에 대한 내용이 없습니다."),
        .mandarin: Phrases(
            year: "{year}年",
            birth: "文档中写的出生日期是{birth}。",
            today: "今天是{today}，所以是{age}岁。",
            onDate: "{date}：{age}岁。",
            inYear: "{year}：到{dayBefore}为止{before}岁，从{birthday}起{after}岁。",
            wholeYear: "{year}：{age}岁。",
            span: "{from}至{to}：{min}岁到{max}岁。",
            beforeBirth: "{when}早于出生日期。",
            birthYear: "{year}是出生年份。",
            needsDate: "在问题中写上日期或年份，应用就会计算年龄。",
            computed: "这是应用自己根据文档算出的，不是语言模型。",
            aboutSubject: "文档中关于“{subject}”的内容：",
            forYear: "文档中{year}的记录：",
            nothingForYear: "文档中没有{year}的记录。",
            future: "{year}还没有到来。",
            under: "列在“{heading}”下",
            fromDocument: "这些信息直接来自文档，不是来自语言模型。",
            nothingAbout: "文档中没有关于“{subject}”的内容。"),
        .cantonese: Phrases(
            year: "{year}年",
            birth: "文件入面寫嘅出生日期係{birth}。",
            today: "今日係{today}，即係{age}歲。",
            onDate: "{date}：{age}歲。",
            inYear: "{year}：到{dayBefore}為止{before}歲，由{birthday}起{after}歲。",
            wholeYear: "{year}：{age}歲。",
            span: "{from}至{to}：{min}歲到{max}歲。",
            beforeBirth: "{when}早過出生日期。",
            birthYear: "{year}係出生年份。",
            needsDate: "喺問題入面寫低日期或者年份，個app就會計年齡。",
            computed: "呢個係個app自己根據文件計出嚟，唔係語言模型。",
            aboutSubject: "文件入面關於「{subject}」嘅內容：",
            forYear: "文件入面{year}嘅記錄：",
            nothingForYear: "文件入面冇{year}嘅記錄。",
            future: "{year}仲未到。",
            under: "列喺「{heading}」下面",
            fromDocument: "呢啲資料直接嚟自文件，唔係嚟自語言模型。",
            nothingAbout: "文件入面冇關於「{subject}」嘅內容。"),
    ]
}
