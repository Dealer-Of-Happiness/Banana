//
//  ToolsPhrases.swift
//  AIGoodbye
//
//  The sentences of the answers the app works out itself (`Tools`), in
//  every app language. Kept to shapes that need no grammar from the
//  values put into them: a count of days comes from the system already in
//  its plural ("1 Tag", "5 дней"), so no sentence here asks for another
//  case of it, or for a verb that would have to agree with it ("sind es
//  noch 1 Tag").
//

import Foundation

nonisolated extension Tools {

    struct Phrases: Sendable {
        /// The closing line of an answer the app gives itself.
        let computed: String
        /// The result as a fact for the model, when it is part of a
        /// larger request.
        let fact: String
        /// " %" where the language sets a space before the sign.
        let percentSign: String
        let percentOf: String
        let divisionByZero: String
        let noRealRoot: String
        let outOfRange: String
        let undefined: String
        let between: String
        let untilNamed: String
        let untilDate: String
        let isToday: String
        let since: String
        let plus: String
        let minus: String
        let weekdayIs: String
        let weekdayWas: String
        let week: String
        let timeIn: String
        let today: String
        /// Between a name and what is said about it.
        let colon: String
        let open: String
        let close: String

        func percent(_ number: String) -> String { number + percentSign }

        func failure(_ failure: Calculator.Failure) -> String {
            switch failure {
            case .divisionByZero: return divisionByZero
            case .noRealRoot: return noRealRoot
            case .outOfRange: return outOfRange
            case .undefined: return undefined
            }
        }

        static func `for`(_ language: AppLanguage) -> Phrases {
            Tools.phrases[language] ?? Tools.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            computed: "The app worked this out itself, not the language model.",
            fact: "The app has worked this out exactly: {result} Use this result as it is and do not recalculate.",
            percentSign: "%",
            percentOf: "{percent} of {base}",
            divisionByZero: "{input}: division by zero has no result.",
            noRealRoot: "{input}: a negative number has no real square root.",
            outOfRange: "{input}: the result is outside the range the app can work out.",
            undefined: "{input}: this is not defined.",
            between: "From {from} to {to}: {days}.",
            untilNamed: "{name} ({date}) is in {days}.",
            untilDate: "{date} is in {days}.",
            isToday: "{day}: that is today.",
            since: "{days} since {day}.",
            plus: "{base} plus {span}: {result}.",
            minus: "{base} minus {span}: {result}.",
            weekdayIs: "{date} is a {weekday}.",
            weekdayWas: "{date} was a {weekday}.",
            week: "{date} is in week {week} of {year} (ISO 8601).",
            timeIn: "In {place} it is now {time} ({zone}).",
            today: "Today", colon: ": ", open: " (", close: ")"),
        .german: Phrases(
            computed: "Das hat die App selbst berechnet, nicht das Sprachmodell.",
            fact: "Die App hat das exakt berechnet: {result} Übernimm dieses Ergebnis unverändert und rechne nicht selbst nach.",
            percentSign: "\u{00A0}%",
            percentOf: "{percent} von {base}",
            divisionByZero: "{input}: Durch null kann man nicht teilen.",
            noRealRoot: "{input}: Aus einer negativen Zahl lässt sich keine reelle Wurzel ziehen.",
            outOfRange: "{input}: Das Ergebnis liegt außerhalb dessen, was die App ausrechnen kann.",
            undefined: "{input}: Das ist nicht definiert.",
            between: "Vom {from} bis zum {to}: {days}.",
            untilNamed: "Noch {days} bis {name} ({date}).",
            untilDate: "Noch {days} bis zum {date}.",
            isToday: "{day}: Das ist heute.",
            since: "Seit {day}: {days}.",
            plus: "{base} plus {span}: {result}.",
            minus: "{base} minus {span}: {result}.",
            weekdayIs: "Der {date} ist ein {weekday}.",
            weekdayWas: "Der {date} war ein {weekday}.",
            week: "Der {date} liegt in Kalenderwoche {week} des Jahres {year} (ISO 8601).",
            timeIn: "In {place} ist es jetzt {time} ({zone}).",
            today: "Heute", colon: ": ", open: " (", close: ")"),
        .french: Phrases(
            computed: "L'app a calculé cela elle-même, pas le modèle de langage.",
            fact: "L'app a calculé ceci exactement : {result} Reprends ce résultat tel quel et ne recalcule pas.",
            percentSign: "\u{00A0}%",
            percentOf: "{percent} de {base}",
            divisionByZero: "{input} : la division par zéro n'a pas de résultat.",
            noRealRoot: "{input} : un nombre négatif n'a pas de racine carrée réelle.",
            outOfRange: "{input} : le résultat dépasse ce que l'app peut calculer.",
            undefined: "{input} : ce n'est pas défini.",
            between: "Du {from} au {to} : {days}.",
            untilNamed: "{name} ({date}) : dans {days}.",
            untilDate: "Le {date} : dans {days}.",
            isToday: "{day} : c'est aujourd'hui.",
            since: "Depuis {day} : {days}.",
            plus: "{base} plus {span} : {result}.",
            minus: "{base} moins {span} : {result}.",
            weekdayIs: "Le {date} est un {weekday}.",
            weekdayWas: "Le {date} était un {weekday}.",
            week: "Le {date} est dans la semaine {week} de {year} (ISO 8601).",
            timeIn: "{place} : il est maintenant {time} ({zone}).",
            today: "Aujourd'hui", colon: " : ", open: " (", close: ")"),
        .spanish: Phrases(
            computed: "Esto lo ha calculado la propia app, no el modelo de lenguaje.",
            fact: "La app ha calculado esto con exactitud: {result} Usa este resultado tal cual y no vuelvas a calcular.",
            percentSign: "\u{00A0}%",
            percentOf: "{percent} de {base}",
            divisionByZero: "{input}: no se puede dividir entre cero.",
            noRealRoot: "{input}: un número negativo no tiene raíz cuadrada real.",
            outOfRange: "{input}: el resultado queda fuera de lo que la app puede calcular.",
            undefined: "{input}: no está definido.",
            between: "Del {from} al {to}: {days}.",
            untilNamed: "{name} ({date}): dentro de {days}.",
            untilDate: "El {date}: dentro de {days}.",
            isToday: "{day}: es hoy.",
            since: "Desde {day}: {days}.",
            plus: "{base} más {span}: {result}.",
            minus: "{base} menos {span}: {result}.",
            weekdayIs: "El {date} es {weekday}.",
            weekdayWas: "El {date} fue {weekday}.",
            week: "El {date} está en la semana {week} de {year} (ISO 8601).",
            timeIn: "{place}: ahora es {time} ({zone}).",
            today: "Hoy", colon: ": ", open: " (", close: ")"),
        .italian: Phrases(
            computed: "L'ha calcolato l'app stessa, non il modello linguistico.",
            fact: "L'app ha calcolato esattamente: {result} Usa questo risultato così com'è e non ricalcolare.",
            percentSign: "%",
            percentOf: "{percent} di {base}",
            divisionByZero: "{input}: non si può dividere per zero.",
            noRealRoot: "{input}: un numero negativo non ha radice quadrata reale.",
            outOfRange: "{input}: il risultato è fuori da ciò che l'app può calcolare.",
            undefined: "{input}: non è definito.",
            between: "Dal {from} al {to}: {days}.",
            untilNamed: "{name} ({date}): tra {days}.",
            untilDate: "Il {date}: tra {days}.",
            isToday: "{day}: è oggi.",
            since: "Dal {day}: {days}.",
            plus: "{base} più {span}: {result}.",
            minus: "{base} meno {span}: {result}.",
            weekdayIs: "Il {date} è {weekday}.",
            weekdayWas: "Il {date} era {weekday}.",
            week: "Il {date} è nella settimana {week} del {year} (ISO 8601).",
            timeIn: "{place}: adesso è {time} ({zone}).",
            today: "Oggi", colon: ": ", open: " (", close: ")"),
        .portuguese: Phrases(
            computed: "O próprio app calculou isto, não o modelo de linguagem.",
            fact: "O app calculou isto com exatidão: {result} Use este resultado como está e não recalcule.",
            percentSign: "%",
            percentOf: "{percent} de {base}",
            divisionByZero: "{input}: não é possível dividir por zero.",
            noRealRoot: "{input}: um número negativo não tem raiz quadrada real.",
            outOfRange: "{input}: o resultado está fora do que o app consegue calcular.",
            undefined: "{input}: não está definido.",
            between: "De {from} a {to}: {days}.",
            untilNamed: "{name} ({date}): daqui a {days}.",
            untilDate: "{date}: daqui a {days}.",
            isToday: "{day}: é hoje.",
            since: "Desde {day}: {days}.",
            plus: "{base} mais {span}: {result}.",
            minus: "{base} menos {span}: {result}.",
            weekdayIs: "{date}: {weekday}.",
            weekdayWas: "{date}: {weekday}.",
            week: "{date} está na semana {week} de {year} (ISO 8601).",
            timeIn: "{place}: agora é {time} ({zone}).",
            today: "Hoje", colon: ": ", open: " (", close: ")"),
        .russian: Phrases(
            computed: "Это рассчитало само приложение, а не языковая модель.",
            fact: "Приложение точно рассчитало: {result} Используй этот результат как есть и не пересчитывай.",
            percentSign: "\u{00A0}%",
            percentOf: "{percent} от {base}",
            divisionByZero: "{input}: на ноль делить нельзя.",
            noRealRoot: "{input}: у отрицательного числа нет вещественного квадратного корня.",
            outOfRange: "{input}: результат выходит за пределы того, что может вычислить приложение.",
            undefined: "{input}: не определено.",
            between: "С {from} по {to}: {days}.",
            untilNamed: "{name} ({date}): через {days}.",
            untilDate: "{date}: через {days}.",
            isToday: "{day}: это сегодня.",
            since: "С {day} прошло: {days}.",
            plus: "{base} плюс {span}: {result}.",
            minus: "{base} минус {span}: {result}.",
            weekdayIs: "{date}: {weekday}.",
            weekdayWas: "{date}: {weekday}.",
            week: "{date}: {week}-я неделя {year} года (ISO 8601).",
            timeIn: "{place}: сейчас {time} ({zone}).",
            today: "Сегодня", colon: ": ", open: " (", close: ")"),
        .ukrainian: Phrases(
            computed: "Це обчислив сам застосунок, а не мовна модель.",
            fact: "Застосунок точно обчислив: {result} Використай цей результат як є і не перераховуй.",
            percentSign: "\u{00A0}%",
            percentOf: "{percent} від {base}",
            divisionByZero: "{input}: на нуль ділити не можна.",
            noRealRoot: "{input}: від'ємне число не має дійсного квадратного кореня.",
            outOfRange: "{input}: результат виходить за межі того, що може обчислити застосунок.",
            undefined: "{input}: не визначено.",
            between: "З {from} по {to}: {days}.",
            untilNamed: "{name} ({date}): через {days}.",
            untilDate: "{date}: через {days}.",
            isToday: "{day}: це сьогодні.",
            since: "З {day} минуло: {days}.",
            plus: "{base} плюс {span}: {result}.",
            minus: "{base} мінус {span}: {result}.",
            weekdayIs: "{date}: {weekday}.",
            weekdayWas: "{date}: {weekday}.",
            week: "{date}: {week}-й тиждень {year} року (ISO 8601).",
            timeIn: "{place}: зараз {time} ({zone}).",
            today: "Сьогодні", colon: ": ", open: " (", close: ")"),
        .greek: Phrases(
            computed: "Αυτό το υπολόγισε η ίδια η εφαρμογή, όχι το γλωσσικό μοντέλο.",
            fact: "Η εφαρμογή το υπολόγισε με ακρίβεια: {result} Χρησιμοποίησε αυτό το αποτέλεσμα όπως είναι και μην το υπολογίσεις ξανά.",
            percentSign: "%",
            percentOf: "{percent} του {base}",
            divisionByZero: "{input}: η διαίρεση με το μηδέν δεν ορίζεται.",
            noRealRoot: "{input}: ένας αρνητικός αριθμός δεν έχει πραγματική τετραγωνική ρίζα.",
            outOfRange: "{input}: το αποτέλεσμα είναι έξω από όσα μπορεί να υπολογίσει η εφαρμογή.",
            undefined: "{input}: δεν ορίζεται.",
            between: "Από {from} έως {to}: {days}.",
            untilNamed: "{name} ({date}): σε {days}.",
            untilDate: "{date}: σε {days}.",
            isToday: "{day}: είναι σήμερα.",
            since: "Από {day}: {days}.",
            plus: "{base} συν {span}: {result}.",
            minus: "{base} μείον {span}: {result}.",
            weekdayIs: "{date}: {weekday}.",
            weekdayWas: "{date}: {weekday}.",
            week: "{date}: εβδομάδα {week} του {year} (ISO 8601).",
            timeIn: "{place}: τώρα είναι {time} ({zone}).",
            today: "Σήμερα", colon: ": ", open: " (", close: ")"),
        .japanese: Phrases(
            computed: "これは言語モデルではなく、アプリ自身が計算しました。",
            fact: "アプリが正確に計算しました：{result} この結果をそのまま使い、計算し直さないでください。",
            percentSign: "%",
            percentOf: "{base}の{percent}",
            divisionByZero: "{input}：0で割ることはできません。",
            noRealRoot: "{input}：負の数には実数の平方根がありません。",
            outOfRange: "{input}：結果がアプリで計算できる範囲を超えています。",
            undefined: "{input}：定義されていません。",
            between: "{from}から{to}まで：{days}。",
            untilNamed: "{name}（{date}）まであと{days}です。",
            untilDate: "{date}まであと{days}です。",
            isToday: "{day}：今日です。",
            since: "{day}から{days}です。",
            plus: "{base}の{span}後：{result}。",
            minus: "{base}の{span}前：{result}。",
            weekdayIs: "{date}は{weekday}です。",
            weekdayWas: "{date}は{weekday}でした。",
            week: "{date}は{year}年の第{week}週です（ISO 8601）。",
            timeIn: "{place}は今、{time}です（{zone}）。",
            today: "今日", colon: "：", open: "（", close: "）"),
        .korean: Phrases(
            computed: "이 내용은 언어 모델이 아니라 앱이 직접 계산했습니다.",
            fact: "앱이 정확히 계산했습니다: {result} 이 결과를 그대로 사용하고 다시 계산하지 마세요.",
            percentSign: "%",
            percentOf: "{base}의 {percent}",
            divisionByZero: "{input}: 0으로 나눌 수 없습니다.",
            noRealRoot: "{input}: 음수에는 실수 제곱근이 없습니다.",
            outOfRange: "{input}: 결과가 앱이 계산할 수 있는 범위를 벗어납니다.",
            undefined: "{input}: 정의되지 않습니다.",
            between: "{from}부터 {to}까지: {days}.",
            untilNamed: "{name}({date})까지 {days} 남았습니다.",
            untilDate: "{date}까지 {days} 남았습니다.",
            isToday: "{day}: 오늘입니다.",
            since: "{day}부터 {days} 지났습니다.",
            plus: "{base}에서 {span} 후: {result}.",
            minus: "{base}에서 {span} 전: {result}.",
            weekdayIs: "{date}은 {weekday}입니다.",
            weekdayWas: "{date}은 {weekday}이었습니다.",
            week: "{date}은 {year}년 {week}주차입니다(ISO 8601).",
            timeIn: "{place}: 지금 {time}입니다({zone}).",
            today: "오늘", colon: ": ", open: "(", close: ")"),
        .mandarin: Phrases(
            computed: "这是应用自己算出的，不是语言模型。",
            fact: "应用已精确算出：{result}请直接使用这个结果，不要重新计算。",
            percentSign: "%",
            percentOf: "{base}的{percent}",
            divisionByZero: "{input}：不能除以零。",
            noRealRoot: "{input}：负数没有实数平方根。",
            outOfRange: "{input}：结果超出了应用能计算的范围。",
            undefined: "{input}：没有定义。",
            between: "{from}至{to}：{days}。",
            untilNamed: "距离{name}（{date}）还有{days}。",
            untilDate: "距离{date}还有{days}。",
            isToday: "{day}：就是今天。",
            since: "从{day}起已经过了{days}。",
            plus: "{base}加{span}：{result}。",
            minus: "{base}减{span}：{result}。",
            weekdayIs: "{date}是{weekday}。",
            weekdayWas: "{date}是{weekday}。",
            week: "{date}是{year}年第{week}周（ISO 8601）。",
            timeIn: "{place}现在是{time}（{zone}）。",
            today: "今天", colon: "：", open: "（", close: "）"),
        .traditionalChinese: Phrases(
            computed: "這是 App 自己算出來的，不是語言模型。",
            fact: "App 已精確算出：{result}請直接使用這個結果，不要重新計算。",
            percentSign: "%",
            percentOf: "{base}的{percent}",
            divisionByZero: "{input}：除以零沒有結果。",
            noRealRoot: "{input}：負數沒有實數平方根。",
            outOfRange: "{input}：結果超出 App 能計算的範圍。",
            undefined: "{input}：這沒有定義。",
            between: "{from}至{to}：{days}。",
            untilNamed: "距離{name}（{date}）還有{days}。",
            untilDate: "距離{date}還有{days}。",
            isToday: "{day}：就是今天。",
            since: "從{day}起已經過了{days}。",
            plus: "{base}加{span}：{result}。",
            minus: "{base}減{span}：{result}。",
            weekdayIs: "{date}是{weekday}。",
            weekdayWas: "{date}是{weekday}。",
            week: "{date}是{year}年第{week}週（ISO 8601）。",
            timeIn: "{place}現在是{time}（{zone}）。",
            today: "今天", colon: "：", open: "（", close: "）"),
        .cantonese: Phrases(
            computed: "呢個係個app自己計出嚟，唔係語言模型。",
            fact: "個app已經準確計出：{result}請直接用呢個結果，唔好再計過。",
            percentSign: "%",
            percentOf: "{base}嘅{percent}",
            divisionByZero: "{input}：唔可以除以零。",
            noRealRoot: "{input}：負數冇實數平方根。",
            outOfRange: "{input}：結果超出咗個app計到嘅範圍。",
            undefined: "{input}：冇定義。",
            between: "{from}至{to}：{days}。",
            untilNamed: "距離{name}（{date}）仲有{days}。",
            untilDate: "距離{date}仲有{days}。",
            isToday: "{day}：就係今日。",
            since: "由{day}起已經過咗{days}。",
            plus: "{base}加{span}：{result}。",
            minus: "{base}減{span}：{result}。",
            weekdayIs: "{date}係{weekday}。",
            weekdayWas: "{date}係{weekday}。",
            week: "{date}係{year}年第{week}週（ISO 8601）。",
            timeIn: "{place}而家係{time}（{zone}）。",
            today: "今日", colon: "：", open: "（", close: "）"),
    ]

    // MARK: - Named days

    /// The days people count down to. The Orthodox dates are their own
    /// cases: asked in Russian, "до Рождества" is 7 January.
    enum NamedDay: String, CaseIterable, Sendable {
        case christmas, christmasJulian, christmasEve, christmasEveJulian
        case newYear, newYearsEve, easter, easterOrthodox
        case valentines, valentinesBrazil, halloween, yearEnd

        /// Under which name the day is listed.
        fileprivate var nameKey: NamedDay {
            switch self {
            case .christmasJulian: return .christmas
            case .christmasEveJulian: return .christmasEve
            case .easterOrthodox: return .easter
            case .valentinesBrazil: return .valentines
            default: return self
            }
        }

        func name(in language: AppLanguage) -> String {
            let names = Tools.dayNames[nameKey] ?? [:]
            return names[language] ?? names[.english] ?? rawValue
        }
    }

    static let dayNames: [NamedDay: [AppLanguage: String]] = [
        .christmas: [
            .english: "Christmas Day", .german: "Weihnachten", .french: "Noël", .spanish: "Navidad", .italian: "Natale",
            .portuguese: "Natal", .russian: "Рождество", .ukrainian: "Різдво", .greek: "Χριστούγεννα",
            .japanese: "クリスマス", .korean: "크리스마스", .mandarin: "圣诞节", .traditionalChinese: "聖誕節", .cantonese: "聖誕節",
        ],
        .christmasEve: [
            .english: "Christmas Eve", .german: "Heiligabend", .french: "Veille de Noël", .spanish: "Nochebuena",
            .italian: "Vigilia di Natale", .portuguese: "Véspera de Natal", .russian: "Сочельник",
            .ukrainian: "Святвечір", .greek: "Παραμονή Χριστουγέννων", .japanese: "クリスマスイブ",
            .korean: "크리스마스이브", .mandarin: "平安夜", .traditionalChinese: "平安夜", .cantonese: "平安夜",
        ],
        .newYear: [
            .english: "New Year's Day", .german: "Neujahr", .french: "Nouvel An", .spanish: "Año Nuevo",
            .italian: "Capodanno", .portuguese: "Ano-Novo", .russian: "Новый год", .ukrainian: "Новий рік",
            .greek: "Πρωτοχρονιά", .japanese: "元日", .korean: "새해 첫날", .mandarin: "元旦", .traditionalChinese: "元旦", .cantonese: "元旦",
        ],
        .newYearsEve: [
            .english: "New Year's Eve", .german: "Silvester", .french: "Saint-Sylvestre", .spanish: "Nochevieja",
            .italian: "San Silvestro", .portuguese: "Véspera de Ano-Novo", .russian: "Канун Нового года",
            .ukrainian: "Переддень Нового року", .greek: "Παραμονή Πρωτοχρονιάς", .japanese: "大晦日",
            .korean: "새해 전날", .mandarin: "跨年夜", .traditionalChinese: "跨年夜", .cantonese: "除夕",
        ],
        .easter: [
            .english: "Easter Sunday", .german: "Ostersonntag", .french: "Pâques", .spanish: "Domingo de Pascua",
            .italian: "Pasqua", .portuguese: "Páscoa", .russian: "Пасха", .ukrainian: "Великдень", .greek: "Πάσχα",
            .japanese: "イースター", .korean: "부활절", .mandarin: "复活节", .traditionalChinese: "復活節", .cantonese: "復活節",
        ],
        .valentines: [
            .english: "Valentine's Day", .german: "Valentinstag", .french: "Saint-Valentin", .spanish: "San Valentín",
            .italian: "San Valentino", .portuguese: "Dia dos Namorados", .russian: "День святого Валентина",
            .ukrainian: "День святого Валентина", .greek: "Αγίου Βαλεντίνου", .japanese: "バレンタインデー",
            .korean: "밸런타인데이", .mandarin: "情人节", .traditionalChinese: "情人節", .cantonese: "情人節",
        ],
        .halloween: [
            .english: "Halloween", .german: "Halloween", .french: "Halloween", .spanish: "Halloween",
            .italian: "Halloween", .portuguese: "Halloween", .russian: "Хэллоуин", .ukrainian: "Геловін",
            .greek: "Χάλοουιν", .japanese: "ハロウィン", .korean: "핼러윈", .mandarin: "万圣夜", .traditionalChinese: "萬聖節", .cantonese: "萬聖夜",
        ],
        .yearEnd: [
            .english: "The end of the year", .german: "Jahresende", .french: "La fin de l'année", .spanish: "Fin de año",
            .italian: "Fine dell'anno", .portuguese: "Fim do ano", .russian: "Конец года", .ukrainian: "Кінець року",
            .greek: "Τέλος του χρόνου", .japanese: "年末", .korean: "연말", .mandarin: "年底", .traditionalChinese: "年底", .cantonese: "年尾",
        ],
    ]
}
