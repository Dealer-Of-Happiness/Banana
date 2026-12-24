//
//  DocumentSectionsPhrases.swift
//  AIGoodbye
//
//  The sentences of the app's own answers about a document's sections
//  (`DocumentSections`), in every app language.
//

import Foundation

nonisolated extension DocumentSections {

    struct Phrases: Sendable {
        /// A heading as the language quotes it, and between two of them.
        let quote: String
        let separator: String
        /// Before the entries of the sections ("{headings}"), or of lines
        /// picked by their label.
        let list: String
        let listPlain: String
        let first: String
        let last: String
        let periods: String
        let total: String
        let overlap: String
        /// How the lengths were counted.
        let countedYears: String
        let countedMonths: String
        let countedOpen: String
        let given: String
        let missing: String
        let noneGiven: String
        let noneMissing: String
        /// The names of the `Detail`s, in their order.
        let details: [String]
        /// The name when only the title line gives it ("{name}").
        let nameInTitle: String

        func quoted(_ titles: [String]) -> String {
            titles.map { quote.replacingOccurrences(of: "{text}", with: $0) }.joined(separator: separator)
        }

        static func `for`(_ language: AppLanguage) -> Phrases {
            DocumentSections.phrases[language] ?? DocumentSections.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            quote: "“{text}”", separator: ", ",
            list: "The document lists under {headings}:",
            listPlain: "The document says:",
            first: "The earliest entry under {headings}:",
            last: "The most recent entry under {headings}:",
            periods: "The document gives these periods under {headings}:",
            total: "Together: {total}.",
            overlap: "Added up: {sum}. The periods overlap; counting the shared time once, it is {union}.",
            countedYears: "Counted as the difference between the years ({example} is {length}).",
            countedMonths: "Months count with the first and the last month.",
            countedOpen: "“{example}” counts up to today.",
            given: "The document gives these personal details: {list}.",
            missing: "Not in the document's text: {list}.",
            noneGiven: "The document gives none of the usual personal details.",
            noneMissing: "None of the usual personal details is missing from the text.",
            details: ["name", "date of birth", "place of birth", "address", "phone number", "email address",
                      "nationality", "marital status", "driving licence", "languages", "photo"],
            nameInTitle: "name (in the title line: {name})"),
        .german: Phrases(
            quote: "„{text}“", separator: ", ",
            list: "Im Dokument steht unter {headings}:",
            listPlain: "Im Dokument steht:",
            first: "Der früheste Eintrag unter {headings}:",
            last: "Der zeitlich letzte Eintrag unter {headings}:",
            periods: "Unter {headings} stehen im Dokument diese Zeiträume:",
            total: "Zusammen {total}.",
            overlap: "Zusammengezählt {sum}. Die Zeiträume überschneiden sich; ohne doppelt gezählte Zeit sind es {union}.",
            countedYears: "Gezählt als Abstand der Jahreszahlen ({example} sind {length}).",
            countedMonths: "Monatsangaben zählen mit Anfangs- und Endmonat.",
            countedOpen: "„{example}“ zählt bis heute.",
            given: "Im Dokument stehen diese persönlichen Angaben: {list}.",
            missing: "Im Text des Dokuments fehlen: {list}.",
            noneGiven: "Von den üblichen persönlichen Angaben steht keine im Dokument.",
            noneMissing: "Von den üblichen persönlichen Angaben fehlt im Text keine.",
            details: ["Name", "Geburtsdatum", "Geburtsort", "Adresse", "Telefonnummer", "E-Mail-Adresse",
                      "Staatsangehörigkeit", "Familienstand", "Führerschein", "Sprachkenntnisse", "Foto"],
            nameInTitle: "Name (in der Titelzeile: {name})"),
        .french: Phrases(
            quote: "« {text} »", separator: ", ",
            list: "Le document indique sous {headings} :",
            listPlain: "Le document indique :",
            first: "L'entrée la plus ancienne sous {headings} :",
            last: "L'entrée la plus récente sous {headings} :",
            periods: "Le document indique ces périodes sous {headings} :",
            total: "Au total : {total}.",
            overlap: "Additionnées : {sum}. Les périodes se chevauchent ; en comptant une seule fois le temps commun, cela fait {union}.",
            countedYears: "Compté comme l'écart entre les années ({example} : {length}).",
            countedMonths: "Les mois comptent avec le premier et le dernier mois.",
            countedOpen: "« {example} » compte jusqu'à aujourd'hui.",
            given: "Le document indique ces informations personnelles : {list}.",
            missing: "Absent du texte du document : {list}.",
            noneGiven: "Le document n'indique aucune des informations personnelles habituelles.",
            noneMissing: "Aucune des informations personnelles habituelles ne manque dans le texte.",
            details: ["nom", "date de naissance", "lieu de naissance", "adresse", "numéro de téléphone", "adresse e-mail",
                      "nationalité", "situation familiale", "permis de conduire", "langues", "photo"],
            nameInTitle: "nom (dans la ligne de titre : {name})"),
        .spanish: Phrases(
            quote: "«{text}»", separator: ", ",
            list: "El documento indica en {headings}:",
            listPlain: "El documento indica:",
            first: "La entrada más antigua en {headings}:",
            last: "La entrada más reciente en {headings}:",
            periods: "El documento indica estos periodos en {headings}:",
            total: "En total: {total}.",
            overlap: "Sumados: {sum}. Los periodos se solapan; contando una sola vez el tiempo compartido, son {union}.",
            countedYears: "Contado como la diferencia entre los años ({example}: {length}).",
            countedMonths: "Los meses cuentan con el primero y el último.",
            countedOpen: "«{example}» cuenta hasta hoy.",
            given: "El documento indica estos datos personales: {list}.",
            missing: "No figuran en el texto del documento: {list}.",
            noneGiven: "El documento no indica ninguno de los datos personales habituales.",
            noneMissing: "En el texto no falta ninguno de los datos personales habituales.",
            details: ["nombre", "fecha de nacimiento", "lugar de nacimiento", "dirección", "teléfono", "correo electrónico",
                      "nacionalidad", "estado civil", "permiso de conducir", "idiomas", "foto"],
            nameInTitle: "nombre (en la línea del título: {name})"),
        .italian: Phrases(
            quote: "«{text}»", separator: ", ",
            list: "Il documento riporta sotto {headings}:",
            listPlain: "Il documento riporta:",
            first: "La voce più vecchia sotto {headings}:",
            last: "La voce più recente sotto {headings}:",
            periods: "Il documento riporta questi periodi sotto {headings}:",
            total: "In tutto: {total}.",
            overlap: "Sommati: {sum}. I periodi si sovrappongono; contando una volta sola il tempo in comune, sono {union}.",
            countedYears: "Contato come differenza tra gli anni ({example}: {length}).",
            countedMonths: "I mesi contano compresi il primo e l'ultimo.",
            countedOpen: "«{example}» conta fino a oggi.",
            given: "Il documento riporta questi dati personali: {list}.",
            missing: "Non compaiono nel testo del documento: {list}.",
            noneGiven: "Il documento non riporta nessuno dei soliti dati personali.",
            noneMissing: "Nel testo non manca nessuno dei soliti dati personali.",
            details: ["nome", "data di nascita", "luogo di nascita", "indirizzo", "numero di telefono", "indirizzo e-mail",
                      "cittadinanza", "stato civile", "patente di guida", "lingue", "foto"],
            nameInTitle: "nome (nella riga del titolo: {name})"),
        .portuguese: Phrases(
            quote: "“{text}”", separator: ", ",
            list: "O documento indica em {headings}:",
            listPlain: "O documento indica:",
            first: "A entrada mais antiga em {headings}:",
            last: "A entrada mais recente em {headings}:",
            periods: "O documento indica estes períodos em {headings}:",
            total: "No total: {total}.",
            overlap: "Somados: {sum}. Os períodos se sobrepõem; contando uma só vez o tempo em comum, são {union}.",
            countedYears: "Contado como a diferença entre os anos ({example}: {length}).",
            countedMonths: "Os meses contam incluindo o primeiro e o último.",
            countedOpen: "“{example}” conta até hoje.",
            given: "O documento indica estes dados pessoais: {list}.",
            missing: "Não constam no texto do documento: {list}.",
            noneGiven: "O documento não indica nenhum dos dados pessoais habituais.",
            noneMissing: "No texto não falta nenhum dos dados pessoais habituais.",
            details: ["nome", "data de nascimento", "local de nascimento", "endereço", "telefone", "e-mail",
                      "nacionalidade", "estado civil", "carteira de motorista", "idiomas", "foto"],
            nameInTitle: "nome (na linha do título: {name})"),
        .russian: Phrases(
            quote: "«{text}»", separator: ", ",
            list: "В документе в разделе {headings} указано:",
            listPlain: "В документе указано:",
            first: "Самая ранняя запись в разделе {headings}:",
            last: "Самая поздняя запись в разделе {headings}:",
            periods: "В документе в разделе {headings} указаны такие периоды:",
            total: "Всего: {total}.",
            overlap: "Сумма: {sum}. Периоды пересекаются; если общее время считать один раз, получается {union}.",
            countedYears: "Считалось как разница между годами ({example}: {length}).",
            countedMonths: "Месяцы считаются вместе с первым и последним.",
            countedOpen: "«{example}» считается до сегодняшнего дня.",
            given: "В документе есть такие личные данные: {list}.",
            missing: "В тексте документа нет: {list}.",
            noneGiven: "В документе нет ни одного из обычных личных данных.",
            noneMissing: "В тексте документа есть все обычные личные данные.",
            details: ["имя", "дата рождения", "место рождения", "адрес", "номер телефона", "адрес электронной почты",
                      "гражданство", "семейное положение", "водительские права", "языки", "фото"],
            nameInTitle: "имя (в строке заголовка: {name})"),
        .ukrainian: Phrases(
            quote: "«{text}»", separator: ", ",
            list: "У документі в розділі {headings} зазначено:",
            listPlain: "У документі зазначено:",
            first: "Найраніший запис у розділі {headings}:",
            last: "Найпізніший запис у розділі {headings}:",
            periods: "У документі в розділі {headings} зазначено такі періоди:",
            total: "Разом: {total}.",
            overlap: "Сума: {sum}. Періоди перетинаються; якщо спільний час рахувати один раз, виходить {union}.",
            countedYears: "Пораховано як різницю між роками ({example}: {length}).",
            countedMonths: "Місяці рахуються разом із першим і останнім.",
            countedOpen: "«{example}» рахується до сьогодні.",
            given: "У документі є такі особисті дані: {list}.",
            missing: "У тексті документа немає: {list}.",
            noneGiven: "У документі немає жодних звичайних особистих даних.",
            noneMissing: "У тексті документа є всі звичайні особисті дані.",
            details: ["ім'я", "дата народження", "місце народження", "адреса", "номер телефону", "адреса електронної пошти",
                      "громадянство", "сімейний стан", "посвідчення водія", "мови", "фото"],
            nameInTitle: "ім'я (у рядку заголовка: {name})"),
        .greek: Phrases(
            quote: "«{text}»", separator: ", ",
            list: "Το έγγραφο αναφέρει στην ενότητα {headings}:",
            listPlain: "Το έγγραφο αναφέρει:",
            first: "Η παλαιότερη καταχώριση στην ενότητα {headings}:",
            last: "Η πιο πρόσφατη καταχώριση στην ενότητα {headings}:",
            periods: "Το έγγραφο αναφέρει αυτές τις περιόδους στην ενότητα {headings}:",
            total: "Συνολικά: {total}.",
            overlap: "Αθροιστικά: {sum}. Οι περίοδοι επικαλύπτονται, οπότε αν ο κοινός χρόνος μετρηθεί μία φορά, είναι {union}.",
            countedYears: "Υπολογίστηκε ως διαφορά των ετών ({example}: {length}).",
            countedMonths: "Οι μήνες μετρούν μαζί με τον πρώτο και τον τελευταίο.",
            countedOpen: "Το «{example}» μετρά έως σήμερα.",
            given: "Το έγγραφο αναφέρει αυτά τα προσωπικά στοιχεία: {list}.",
            missing: "Δεν υπάρχουν στο κείμενο του εγγράφου: {list}.",
            noneGiven: "Το έγγραφο δεν αναφέρει κανένα από τα συνήθη προσωπικά στοιχεία.",
            noneMissing: "Δεν λείπει από το κείμενο κανένα από τα συνήθη προσωπικά στοιχεία.",
            details: ["όνομα", "ημερομηνία γέννησης", "τόπος γέννησης", "διεύθυνση", "αριθμός τηλεφώνου", "διεύθυνση email",
                      "υπηκοότητα", "οικογενειακή κατάσταση", "δίπλωμα οδήγησης", "γλώσσες", "φωτογραφία"],
            nameInTitle: "όνομα (στη γραμμή τίτλου: {name})"),
        .japanese: Phrases(
            quote: "「{text}」", separator: "、",
            list: "文書の{headings}の項目：",
            listPlain: "文書の記載：",
            first: "{headings}の項目で最も早い記載：",
            last: "{headings}の項目で最も新しい記載：",
            periods: "文書の{headings}の項目にある期間：",
            total: "合計：{total}。",
            overlap: "単純に足すと{sum}。期間が重なっているため、重なりを一度だけ数えると{union}です。",
            countedYears: "年の差として数えています（{example}は{length}）。",
            countedMonths: "月の記載は最初と最後の月を含めて数えています。",
            countedOpen: "「{example}」は今日までとして数えています。",
            given: "文書にある個人情報：{list}。",
            missing: "文書の本文にないもの：{list}。",
            noneGiven: "文書には一般的な個人情報がひとつも書かれていません。",
            noneMissing: "一般的な個人情報はすべて文書の本文に書かれています。",
            details: ["氏名", "生年月日", "出生地", "住所", "電話番号", "メールアドレス",
                      "国籍", "婚姻状況", "運転免許", "語学", "写真"],
            nameInTitle: "氏名（タイトル行：{name}）"),
        .korean: Phrases(
            quote: "‘{text}’", separator: ", ",
            list: "문서의 {headings} 항목:",
            listPlain: "문서에 적힌 내용:",
            first: "{headings} 항목에서 가장 이른 기록:",
            last: "{headings} 항목에서 가장 최근 기록:",
            periods: "문서의 {headings} 항목에 있는 기간:",
            total: "합계: {total}.",
            overlap: "단순 합계는 {sum}입니다. 기간이 겹치므로 겹치는 시간을 한 번만 세면 {union}입니다.",
            countedYears: "연도의 차이로 계산했습니다({example}은(는) {length}).",
            countedMonths: "월 단위 기간은 첫 달과 마지막 달을 포함해 계산했습니다.",
            countedOpen: "‘{example}’은(는) 오늘까지로 계산했습니다.",
            given: "문서에 있는 개인 정보: {list}.",
            missing: "문서 본문에 없는 항목: {list}.",
            noneGiven: "문서에는 일반적인 개인 정보가 하나도 없습니다.",
            noneMissing: "일반적인 개인 정보가 모두 문서 본문에 있습니다.",
            details: ["이름", "생년월일", "출생지", "주소", "전화번호", "이메일 주소",
                      "국적", "혼인 여부", "운전면허", "언어 능력", "사진"],
            nameInTitle: "이름(제목 줄: {name})"),
        .mandarin: Phrases(
            quote: "“{text}”", separator: "、",
            list: "文档中{headings}下列有：",
            listPlain: "文档中写有：",
            first: "{headings}下最早的记录：",
            last: "{headings}下最近的记录：",
            periods: "文档中{headings}下的时间段：",
            total: "合计：{total}。",
            overlap: "直接相加是{sum}。这些时间段有重叠，重叠部分只算一次的话是{union}。",
            countedYears: "按年份之差计算（{example}算作{length}）。",
            countedMonths: "写有月份的时间段，首月和末月都计算在内。",
            countedOpen: "“{example}”算到今天。",
            given: "文档中有这些个人信息：{list}。",
            missing: "文档正文中没有：{list}。",
            noneGiven: "文档中没有任何常见的个人信息。",
            noneMissing: "常见的个人信息文档正文中都有。",
            details: ["姓名", "出生日期", "出生地", "地址", "电话号码", "电子邮箱",
                      "国籍", "婚姻状况", "驾照", "语言能力", "照片"],
            nameInTitle: "姓名（标题行：{name}）"),
        .traditionalChinese: Phrases(
            quote: "「{text}」", separator: "、",
            list: "文件中{headings}下列有：",
            listPlain: "文件中寫著：",
            first: "{headings}下最早的一筆：",
            last: "{headings}下最近的一筆：",
            periods: "文件中{headings}下的期間：",
            total: "合計：{total}。",
            overlap: "直接相加是{sum}。這些期間有重疊，重疊的部分只算一次的話是{union}。",
            countedYears: "以年份相減計算（{example}算作{length}）。",
            countedMonths: "有寫月份的期間，頭尾兩個月都算在內。",
            countedOpen: "「{example}」算到今天。",
            given: "文件中有這些個人資料：{list}。",
            missing: "文件的內文中沒有：{list}。",
            noneGiven: "文件中沒有任何常見的個人資料。",
            noneMissing: "常見的個人資料，文件的內文中都有。",
            details: ["姓名", "出生日期", "出生地", "地址", "電話號碼", "電子郵件地址",
                      "國籍", "婚姻狀況", "駕照", "語言能力", "照片"],
            nameInTitle: "姓名（在標題列：{name}）"),
        .cantonese: Phrases(
            quote: "「{text}」", separator: "、",
            list: "文件入面{headings}下面列咗：",
            listPlain: "文件入面寫咗：",
            first: "{headings}下面最早嘅記錄：",
            last: "{headings}下面最近嘅記錄：",
            periods: "文件入面{headings}下面嘅時段：",
            total: "合共：{total}。",
            overlap: "直接加埋係{sum}。啲時段有重疊，重疊部分淨係計一次嘅話係{union}。",
            countedYears: "按年份之差計（{example}當{length}）。",
            countedMonths: "有寫月份嘅時段，頭尾兩個月都計埋。",
            countedOpen: "「{example}」計到今日。",
            given: "文件入面有呢啲個人資料：{list}。",
            missing: "文件正文冇：{list}。",
            noneGiven: "文件入面一樣常見嘅個人資料都冇。",
            noneMissing: "常見嘅個人資料文件正文全部都有。",
            details: ["姓名", "出生日期", "出生地點", "地址", "電話號碼", "電郵地址",
                      "國籍", "婚姻狀況", "駕駛執照", "語言能力", "相片"],
            nameInTitle: "姓名（標題行：{name}）"),
    ]
}
