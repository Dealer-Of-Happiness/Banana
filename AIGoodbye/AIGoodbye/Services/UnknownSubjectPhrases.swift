//
//  UnknownSubjectPhrases.swift
//  AIGoodbye
//
//  What the app says about a name nobody knows (`UnknownSubject`), in
//  every app language. Siblings of `TurnContext`'s answer about a person
//  the model does not know: as short, as plain, and no lecture.
//

import Foundation

nonisolated extension UnknownSubject {

    struct Phrases: Sendable {
        /// "{name}" in the language's quotation marks.
        let quote: String
        /// A made-up name the app has nothing about.
        let unknown: String
        /// The name is in the user's word list.
        let listed: String
        /// The user said it is their stage name, or their name.
        let saidStage: String
        let saidName: String
        /// What else the user said about it; "{notes}" are their sentences.
        let said: String
        /// After what the app does know.
        let nothingMore: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            UnknownSubject.phrases[language] ?? UnknownSubject.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            quote: "“{name}”",
            unknown: "I don't know {name}, and I have no reliable information about it, so I won't guess. If you tell me more about it, I'm happy to help.",
            listed: "{name} is in your word list as a name.",
            saidStage: "You told me that {name} is your stage name.",
            saidName: "You told me that {name} is your name.",
            said: "This is what I have from you about it: {notes}",
            nothingMore: "I know nothing else about it, and I'd rather not guess. If you tell me more, I'm happy to help."),
        .german: Phrases(
            quote: "„{name}“",
            unknown: "Ich kenne {name} nicht und habe keine verlässlichen Informationen dazu. Deshalb rate ich lieber nicht. Wenn du mir mehr darüber erzählst, helfe ich gern weiter.",
            listed: "{name} steht in deiner Wortliste als Name.",
            saidStage: "Du hast mir gesagt, dass {name} dein Künstlername ist.",
            saidName: "Du hast mir gesagt, dass {name} dein Name ist.",
            said: "Von dir weiß ich dazu: {notes}",
            nothingMore: "Mehr weiß ich darüber nicht, und raten möchte ich nicht. Wenn du mir mehr erzählst, helfe ich gern weiter."),
        .french: Phrases(
            quote: "« {name} »",
            unknown: "Je ne connais pas {name} et je n'ai pas d'informations fiables à ce sujet, alors je préfère ne pas deviner. Si tu m'en dis plus, je t'aiderai volontiers.",
            listed: "{name} figure dans ta liste de mots comme nom.",
            saidStage: "Tu m'as dit que {name} est ton nom d'artiste.",
            saidName: "Tu m'as dit que {name} est ton nom.",
            said: "Voici ce que je tiens de toi à ce sujet : {notes}",
            nothingMore: "Je n'en sais pas plus, et je préfère ne pas deviner. Si tu m'en dis plus, je t'aiderai volontiers."),
        .spanish: Phrases(
            quote: "«{name}»",
            unknown: "No conozco {name} y no tengo información fiable al respecto, así que prefiero no adivinar. Si me cuentas más, te ayudo con gusto.",
            listed: "{name} está en tu lista de palabras como nombre.",
            saidStage: "Me dijiste que {name} es tu nombre artístico.",
            saidName: "Me dijiste que {name} es tu nombre.",
            said: "Esto es lo que sé por ti al respecto: {notes}",
            nothingMore: "No sé nada más al respecto y prefiero no adivinar. Si me cuentas más, te ayudo con gusto."),
        .italian: Phrases(
            quote: "«{name}»",
            unknown: "Non conosco {name} e non ho informazioni affidabili al riguardo, quindi preferisco non tirare a indovinare. Se mi racconti di più, ti aiuto volentieri.",
            listed: "{name} è nel tuo elenco di parole come nome.",
            saidStage: "Mi hai detto che {name} è il tuo nome d'arte.",
            saidName: "Mi hai detto che {name} è il tuo nome.",
            said: "Ecco che cosa so da te al riguardo: {notes}",
            nothingMore: "Non so altro al riguardo e preferisco non tirare a indovinare. Se mi racconti di più, ti aiuto volentieri."),
        .portuguese: Phrases(
            quote: "“{name}”",
            unknown: "Não conheço {name} e não tenho informações confiáveis sobre isso, então prefiro não chutar. Se você me contar mais, ajudo com prazer.",
            listed: "{name} está na sua lista de palavras como nome.",
            saidStage: "Você me disse que {name} é o seu nome artístico.",
            saidName: "Você me disse que {name} é o seu nome.",
            said: "É isto que eu sei por você sobre isso: {notes}",
            nothingMore: "Não sei mais nada sobre isso e prefiro não chutar. Se você me contar mais, ajudo com prazer."),
        .russian: Phrases(
            quote: "«{name}»",
            unknown: "Я не знаю, что такое {name}, и у меня нет надёжных сведений об этом, поэтому гадать не буду. Если расскажешь подробнее, с радостью помогу.",
            listed: "{name} есть в твоём списке слов как имя.",
            saidStage: "По твоим словам, {name} это твой псевдоним.",
            saidName: "По твоим словам, {name} это твоё имя.",
            said: "Вот что я знаю об этом от тебя: {notes}",
            nothingMore: "Больше я об этом ничего не знаю и гадать не буду. Если расскажешь подробнее, с радостью помогу."),
        .ukrainian: Phrases(
            quote: "«{name}»",
            unknown: "Я не знаю, що таке {name}, і не маю надійної інформації про це, тож не вгадуватиму. Якщо розкажеш більше, охоче допоможу.",
            listed: "{name} є у твоєму списку слів як ім'я.",
            saidStage: "За твоїми словами, {name} це твій псевдонім.",
            saidName: "За твоїми словами, {name} це твоє ім'я.",
            said: "Ось що я знаю про це від тебе: {notes}",
            nothingMore: "Більше я про це нічого не знаю і не вгадуватиму. Якщо розкажеш більше, охоче допоможу."),
        .greek: Phrases(
            quote: "«{name}»",
            unknown: "Δεν γνωρίζω το {name} και δεν έχω αξιόπιστες πληροφορίες γι' αυτό, οπότε προτιμώ να μη μαντέψω. Αν μου πεις περισσότερα, θα σε βοηθήσω ευχαρίστως.",
            listed: "Το {name} υπάρχει στη λίστα λέξεών σου ως όνομα.",
            saidStage: "Μου έχεις πει ότι το {name} είναι το καλλιτεχνικό σου όνομα.",
            saidName: "Μου έχεις πει ότι το {name} είναι το όνομά σου.",
            said: "Αυτό ξέρω από εσένα γι' αυτό: {notes}",
            nothingMore: "Δεν ξέρω κάτι άλλο γι' αυτό και προτιμώ να μη μαντέψω. Αν μου πεις περισσότερα, θα σε βοηθήσω ευχαρίστως."),
        .japanese: Phrases(
            quote: "「{name}」",
            unknown: "{name}のことは知らず、信頼できる情報もないため、推測はしません。もう少し教えていただければ、喜んでお手伝いします。",
            listed: "{name}は単語リストに名前として登録されています。",
            saidStage: "{name}はあなたの芸名だと伺っています。",
            saidName: "{name}はあなたのお名前だと伺っています。",
            said: "これについてあなたから伺っているのは次のとおりです：{notes}",
            nothingMore: "それ以上のことは知らないので、推測はしません。もう少し教えていただければ、喜んでお手伝いします。"),
        .korean: Phrases(
            quote: "‘{name}’",
            unknown: "{name}에 대해서는 알지 못하고 믿을 만한 정보도 없어서 추측하지 않겠습니다. 더 알려 주시면 기꺼이 도와드릴게요.",
            listed: "{name}: 단어 목록에 이름으로 등록되어 있습니다.",
            saidStage: "{name}: 예명이라고 알려 주셨습니다.",
            saidName: "{name}: 이름이라고 알려 주셨습니다.",
            said: "이에 대해 알려 주신 내용은 다음과 같습니다: {notes}",
            nothingMore: "그 밖에는 아는 것이 없어서 추측하지 않겠습니다. 더 알려 주시면 기꺼이 도와드릴게요."),
        .mandarin: Phrases(
            quote: "“{name}”",
            unknown: "我不知道{name}是什么，也没有这方面的可靠信息，所以我不想乱猜。如果你多告诉我一些，我很乐意帮忙。",
            listed: "{name}作为名字在你的词语列表中。",
            saidStage: "你告诉过我，{name}是你的艺名。",
            saidName: "你告诉过我，{name}是你的名字。",
            said: "关于它，你告诉过我这些：{notes}",
            nothingMore: "别的我就不知道了，也不想乱猜。如果你多告诉我一些，我很乐意帮忙。"),
        .traditionalChinese: Phrases(
            quote: "「{name}」",
            unknown: "我不知道{name}是什麼，也沒有這方面的可靠資訊，所以我不想亂猜。如果你多告訴我一些，我很樂意幫忙。",
            listed: "{name}以名字的形式在你的字詞列表中。",
            saidStage: "你告訴過我，{name}是你的藝名。",
            saidName: "你告訴過我，{name}是你的名字。",
            said: "關於它，你告訴過我這些：{notes}",
            nothingMore: "其他的我就不知道了，也不想亂猜。如果你多告訴我一些，我很樂意幫忙。"),
        .cantonese: Phrases(
            quote: "「{name}」",
            unknown: "我唔知{name}係乜，亦都冇呢方面嘅可靠資料，所以我唔想亂估。如果你話多啲畀我知，我好樂意幫手。",
            listed: "{name}以名字身份喺你嘅詞語清單入面。",
            saidStage: "你話過畀我知，{name}係你嘅藝名。",
            saidName: "你話過畀我知，{name}係你嘅名。",
            said: "關於佢，你話過畀我知呢啲：{notes}",
            nothingMore: "其他嘢我就唔知喇，亦都唔想亂估。如果你話多啲畀我知，我好樂意幫手。"),
    ]
}
