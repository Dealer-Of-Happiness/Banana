//
//  NameCheckVerdictPhrases.swift
//  AIGoodbye
//
//  The first lines of the app's answer about a name (`NameCheck`) when the
//  user says what the name is ("Igel-the-Lotti-Rocker ist mein
//  Künstlername.") or asks whether it is provably a real place, in every
//  app language. The app had answered with "kann die App nicht wissen,
//  solange du es nicht sagst" right after the user said it.
//

import Foundation

nonisolated extension NameCheck {

    struct Verdict: Sendable {
        /// What the user says the name is, repeated as theirs.
        let statedStageName: String
        let statedName: String
        /// No to "Ist es nachweislich ein realer Ort?", with and without a
        /// document in the chat.
        let notRealDocument: String
        let notRealApp: String

        static func `for`(_ language: AppLanguage) -> Verdict {
            NameCheck.verdicts[language] ?? NameCheck.verdicts[.english]!
        }
    }

    static let verdicts: [AppLanguage: Verdict] = [
        .english: Verdict(
            statedStageName: "You say “{name}” is your stage name.",
            statedName: "You say “{name}” is your name.",
            notRealDocument: "No, nothing shows that “{name}” is a real place: not the app's list of places, not your word list and not the document.",
            notRealApp: "No, nothing shows that “{name}” is a real place: not the app's list of places and not your word list."),
        .german: Verdict(
            statedStageName: "Du sagst, „{name}“ ist dein Künstlername.",
            statedName: "Du sagst, „{name}“ ist dein Name.",
            notRealDocument: "Nein, nichts zeigt, dass „{name}“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste noch das Dokument.",
            notRealApp: "Nein, nichts zeigt, dass „{name}“ ein realer Ort ist: weder die Ortsliste der App noch deine Wortliste."),
        .french: Verdict(
            statedStageName: "Vous dites que « {name} » est votre nom d'artiste.",
            statedName: "Vous dites que « {name} » est votre nom.",
            notRealDocument: "Non, rien ne montre que « {name} » soit un lieu réel : ni la liste des lieux de l'app, ni votre liste de mots, ni le document.",
            notRealApp: "Non, rien ne montre que « {name} » soit un lieu réel : ni la liste des lieux de l'app ni votre liste de mots."),
        .spanish: Verdict(
            statedStageName: "Dices que «{name}» es tu nombre artístico.",
            statedName: "Dices que «{name}» es tu nombre.",
            notRealDocument: "No, nada indica que «{name}» sea un lugar real: ni la lista de lugares de la app, ni tu lista de palabras, ni el documento.",
            notRealApp: "No, nada indica que «{name}» sea un lugar real: ni la lista de lugares de la app ni tu lista de palabras."),
        .italian: Verdict(
            statedStageName: "Dici che «{name}» è il tuo nome d'arte.",
            statedName: "Dici che «{name}» è il tuo nome.",
            notRealDocument: "No, niente mostra che «{name}» sia un luogo reale: né l'elenco dei luoghi dell'app, né il tuo elenco di parole, né il documento.",
            notRealApp: "No, niente mostra che «{name}» sia un luogo reale: né l'elenco dei luoghi dell'app né il tuo elenco di parole."),
        .portuguese: Verdict(
            statedStageName: "Você diz que “{name}” é o seu nome artístico.",
            statedName: "Você diz que “{name}” é o seu nome.",
            notRealDocument: "Não, nada mostra que “{name}” seja um lugar real: nem a lista de lugares do app, nem a sua lista de palavras, nem o documento.",
            notRealApp: "Não, nada mostra que “{name}” seja um lugar real: nem a lista de lugares do app nem a sua lista de palavras."),
        .russian: Verdict(
            statedStageName: "Вы говорите, что «{name}» является вашим творческим псевдонимом.",
            statedName: "Вы говорите, что «{name}» является вашим именем.",
            notRealDocument: "Нет, ничто не показывает, что «{name}» является реальным местом: ни список мест приложения, ни ваш список слов, ни документ.",
            notRealApp: "Нет, ничто не показывает, что «{name}» является реальным местом: ни список мест приложения, ни ваш список слов."),
        .ukrainian: Verdict(
            statedStageName: "Ви кажете, що «{name}» є вашим творчим псевдонімом.",
            statedName: "Ви кажете, що «{name}» є вашим ім'ям.",
            notRealDocument: "Ні, ніщо не показує, що «{name}» є реальним місцем: ні список місць застосунку, ні ваш список слів, ні документ.",
            notRealApp: "Ні, ніщо не показує, що «{name}» є реальним місцем: ні список місць застосунку, ні ваш список слів."),
        .greek: Verdict(
            statedStageName: "Λες ότι το «{name}» είναι το καλλιτεχνικό σου όνομα.",
            statedName: "Λες ότι το «{name}» είναι το όνομά σου.",
            notRealDocument: "Όχι, τίποτα δεν δείχνει ότι το «{name}» είναι πραγματικός τόπος: ούτε η λίστα τόπων της εφαρμογής, ούτε η λίστα λέξεών σου, ούτε το έγγραφο.",
            notRealApp: "Όχι, τίποτα δεν δείχνει ότι το «{name}» είναι πραγματικός τόπος: ούτε η λίστα τόπων της εφαρμογής ούτε η λίστα λέξεών σου."),
        .japanese: Verdict(
            statedStageName: "「{name}」はあなたの芸名とのことです。",
            statedName: "「{name}」はあなたの名前とのことです。",
            notRealDocument: "いいえ。「{name}」が実在する場所だと示すものは、アプリの地名リストにも、単語リストにも、文書にもありません。",
            notRealApp: "いいえ。「{name}」が実在する場所だと示すものは、アプリの地名リストにも単語リストにもありません。"),
        .korean: Verdict(
            statedStageName: "‘{name}’이(가) 당신의 예명이라고 하셨습니다.",
            statedName: "‘{name}’이(가) 당신의 이름이라고 하셨습니다.",
            notRealDocument: "아니요. ‘{name}’이(가) 실제 장소라는 근거는 앱의 지명 목록에도, 단어 목록에도, 문서에도 없습니다.",
            notRealApp: "아니요. ‘{name}’이(가) 실제 장소라는 근거는 앱의 지명 목록에도 단어 목록에도 없습니다."),
        .mandarin: Verdict(
            statedStageName: "你说“{name}”是你的艺名。",
            statedName: "你说“{name}”是你的名字。",
            notRealDocument: "不是。没有任何依据表明“{name}”是一个真实的地方：应用的地名列表、你的词语列表和文档中都没有。",
            notRealApp: "不是。没有任何依据表明“{name}”是一个真实的地方：应用的地名列表和你的词语列表中都没有。"),
        .traditionalChinese: Verdict(
            statedStageName: "你說「{name}」是你的藝名。",
            statedName: "你說「{name}」是你的名字。",
            notRealDocument: "不是。沒有任何依據顯示「{name}」是真實存在的地方：App 的地名列表、你的字詞列表和文件中都沒有。",
            notRealApp: "不是。沒有任何依據顯示「{name}」是真實存在的地方：App 的地名列表和你的字詞列表中都沒有。"),
        .cantonese: Verdict(
            statedStageName: "你話「{name}」係你嘅藝名。",
            statedName: "你話「{name}」係你嘅名。",
            notRealDocument: "唔係。冇任何根據顯示「{name}」係一個真實嘅地方：個app嘅地名清單、你嘅詞語清單同文件都冇。",
            notRealApp: "唔係。冇任何根據顯示「{name}」係一個真實嘅地方：個app嘅地名清單同你嘅詞語清單都冇。"),
    ]
}
