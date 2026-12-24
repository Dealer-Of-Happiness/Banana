//
//  NameCheckPhrases.swift
//  AIGoodbye
//
//  The sentences of the app's own answer about a name (`NameCheck`), in
//  every app language.
//

import Foundation

nonisolated extension NameCheck {

    struct Phrases: Sendable {
        let lead: String
        /// "{where}" is `Places.whereStatement`.
        let place: String
        let notPlace: String
        let listed: String
        let notListed: String
        let inDocument: String
        let inDocumentUnder: String
        let notInDocument: String
        let more: String
        /// The document's own line that its names are made up.
        let invented: String
        let stageUnknown: String
        let notRealDocument: String
        let notRealApp: String
        let footerDocument: String
        let footerApp: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            NameCheck.phrases[language] ?? NameCheck.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            lead: "What the app knows about “{name}”:",
            place: "“{name}” is in the app's list of places: {where}",
            notPlace: "“{name}” is not in the app's list of places.",
            listed: "“{name}” is in your word list as a name.",
            notListed: "“{name}” is not in your word list.",
            inDocument: "In the document: “{text}”",
            inDocumentUnder: "In the document under “{heading}”: “{text}”",
            notInDocument: "“{name}” does not appear in the document.",
            more: "{count} more mentions in the document.",
            invented: "The document itself says: “{line}”",
            stageUnknown: "Whether “{name}” is your stage name, the app can't know unless you say so.",
            notRealDocument: "Neither the document nor the app's list of places says that “{name}” is a real place.",
            notRealApp: "The app's list of places does not say that “{name}” is a real place.",
            footerDocument: "These details come straight from the document and the app, not from the language model.",
            footerApp: "These details come straight from the app, not from the language model."),
        .german: Phrases(
            lead: "Was die App über „{name}“ weiß:",
            place: "„{name}“ steht in der Ortsliste der App: {where}",
            notPlace: "In der Ortsliste der App steht „{name}“ nicht.",
            listed: "„{name}“ steht in deiner Wortliste als Name.",
            notListed: "In deiner Wortliste steht „{name}“ nicht.",
            inDocument: "Im Dokument: „{text}“",
            inDocumentUnder: "Im Dokument unter „{heading}“: „{text}“",
            notInDocument: "Im Dokument kommt „{name}“ nicht vor.",
            more: "Im Dokument noch {count} weitere Stellen.",
            invented: "Das Dokument sagt selbst: „{line}“",
            stageUnknown: "Ob „{name}“ dein Künstlername ist, kann die App nicht wissen, solange du es nicht sagst.",
            notRealDocument: "Dass „{name}“ ein realer Ort ist, steht weder im Dokument noch in der Ortsliste der App.",
            notRealApp: "Dass „{name}“ ein realer Ort ist, steht nicht in der Ortsliste der App.",
            footerDocument: "Diese Angaben stammen direkt aus dem Dokument und der App, nicht vom Sprachmodell.",
            footerApp: "Diese Angaben stammen direkt aus der App, nicht vom Sprachmodell."),
        .french: Phrases(
            lead: "Ce que l'app sait de « {name} » :",
            place: "« {name} » figure dans la liste des lieux de l'app : {where}",
            notPlace: "« {name} » ne figure pas dans la liste des lieux de l'app.",
            listed: "« {name} » figure comme nom dans votre liste de mots.",
            notListed: "« {name} » ne figure pas dans votre liste de mots.",
            inDocument: "Dans le document : « {text} »",
            inDocumentUnder: "Dans le document, sous « {heading} » : « {text} »",
            notInDocument: "« {name} » n'apparaît pas dans le document.",
            more: "Et {count} autres mentions dans le document.",
            invented: "Le document dit lui-même : « {line} »",
            stageUnknown: "L'app ne peut pas savoir si « {name} » est votre nom d'artiste, sauf si vous le dites.",
            notRealDocument: "Ni le document ni la liste des lieux de l'app n'indiquent que « {name} » est un lieu réel.",
            notRealApp: "La liste des lieux de l'app n'indique pas que « {name} » est un lieu réel.",
            footerDocument: "Ces informations viennent directement du document et de l'app, pas du modèle de langage.",
            footerApp: "Ces informations viennent directement de l'app, pas du modèle de langage."),
        .spanish: Phrases(
            lead: "Lo que la app sabe de «{name}»:",
            place: "«{name}» está en la lista de lugares de la app: {where}",
            notPlace: "«{name}» no está en la lista de lugares de la app.",
            listed: "«{name}» está en tu lista de palabras como nombre.",
            notListed: "«{name}» no está en tu lista de palabras.",
            inDocument: "En el documento: «{text}»",
            inDocumentUnder: "En el documento, en «{heading}»: «{text}»",
            notInDocument: "«{name}» no aparece en el documento.",
            more: "Y {count} menciones más en el documento.",
            invented: "El propio documento dice: «{line}»",
            stageUnknown: "Si «{name}» es tu nombre artístico, la app no puede saberlo a menos que lo digas.",
            notRealDocument: "Ni el documento ni la lista de lugares de la app dicen que «{name}» sea un lugar real.",
            notRealApp: "La lista de lugares de la app no dice que «{name}» sea un lugar real.",
            footerDocument: "Estos datos vienen directamente del documento y de la app, no del modelo de lenguaje.",
            footerApp: "Estos datos vienen directamente de la app, no del modelo de lenguaje."),
        .italian: Phrases(
            lead: "Cosa sa l'app di «{name}»:",
            place: "«{name}» è nell'elenco dei luoghi dell'app: {where}",
            notPlace: "«{name}» non è nell'elenco dei luoghi dell'app.",
            listed: "«{name}» è nel tuo elenco di parole come nome.",
            notListed: "«{name}» non è nel tuo elenco di parole.",
            inDocument: "Nel documento: «{text}»",
            inDocumentUnder: "Nel documento, sotto «{heading}»: «{text}»",
            notInDocument: "«{name}» non compare nel documento.",
            more: "E altre {count} menzioni nel documento.",
            invented: "Il documento stesso dice: «{line}»",
            stageUnknown: "Se «{name}» sia il tuo nome d'arte, l'app non può saperlo finché non lo dici tu.",
            notRealDocument: "Né il documento né l'elenco dei luoghi dell'app dicono che «{name}» sia un luogo reale.",
            notRealApp: "L'elenco dei luoghi dell'app non dice che «{name}» sia un luogo reale.",
            footerDocument: "Questi dati vengono direttamente dal documento e dall'app, non dal modello linguistico.",
            footerApp: "Questi dati vengono direttamente dall'app, non dal modello linguistico."),
        .portuguese: Phrases(
            lead: "O que o app sabe sobre “{name}”:",
            place: "“{name}” está na lista de lugares do app: {where}",
            notPlace: "“{name}” não está na lista de lugares do app.",
            listed: "“{name}” está na sua lista de palavras como nome.",
            notListed: "“{name}” não está na sua lista de palavras.",
            inDocument: "No documento: “{text}”",
            inDocumentUnder: "No documento, em “{heading}”: “{text}”",
            notInDocument: "“{name}” não aparece no documento.",
            more: "E mais {count} menções no documento.",
            invented: "O próprio documento diz: “{line}”",
            stageUnknown: "Se “{name}” é o seu nome artístico, o app não tem como saber, a menos que você diga.",
            notRealDocument: "Nem o documento nem a lista de lugares do app dizem que “{name}” seja um lugar real.",
            notRealApp: "A lista de lugares do app não diz que “{name}” seja um lugar real.",
            footerDocument: "Estes dados vêm diretamente do documento e do app, não do modelo de linguagem.",
            footerApp: "Estes dados vêm diretamente do app, não do modelo de linguagem."),
        .russian: Phrases(
            lead: "Что приложение знает о «{name}»:",
            place: "«{name}» есть в списке мест приложения: {where}",
            notPlace: "«{name}» нет в списке мест приложения.",
            listed: "«{name}» есть в вашем списке слов как имя.",
            notListed: "«{name}» нет в вашем списке слов.",
            inDocument: "В документе: «{text}»",
            inDocumentUnder: "В документе в разделе «{heading}»: «{text}»",
            notInDocument: "«{name}» в документе не встречается.",
            more: "И ещё упоминаний в документе: {count}.",
            invented: "В самом документе сказано: «{line}»",
            stageUnknown: "Ваш ли это творческий псевдоним, «{name}», приложение знать не может, пока вы этого не скажете.",
            notRealDocument: "Ни в документе, ни в списке мест приложения не сказано, что «{name}» является реальным местом.",
            notRealApp: "В списке мест приложения не сказано, что «{name}» является реальным местом.",
            footerDocument: "Эти сведения взяты прямо из документа и приложения, а не из языковой модели.",
            footerApp: "Эти сведения взяты прямо из приложения, а не из языковой модели."),
        .ukrainian: Phrases(
            lead: "Що застосунок знає про «{name}»:",
            place: "«{name}» є в списку місць застосунку: {where}",
            notPlace: "«{name}» немає в списку місць застосунку.",
            listed: "«{name}» є у вашому списку слів як ім'я.",
            notListed: "«{name}» немає у вашому списку слів.",
            inDocument: "У документі: «{text}»",
            inDocumentUnder: "У документі в розділі «{heading}»: «{text}»",
            notInDocument: "«{name}» у документі не трапляється.",
            more: "І ще згадок у документі: {count}.",
            invented: "У самому документі сказано: «{line}»",
            stageUnknown: "Чи «{name}» ваш творчий псевдонім, застосунок знати не може, доки ви цього не скажете.",
            notRealDocument: "Ні в документі, ні в списку місць застосунку не сказано, що «{name}» є реальним місцем.",
            notRealApp: "У списку місць застосунку не сказано, що «{name}» є реальним місцем.",
            footerDocument: "Ці відомості взято прямо з документа й застосунку, а не з мовної моделі.",
            footerApp: "Ці відомості взято прямо із застосунку, а не з мовної моделі."),
        .greek: Phrases(
            lead: "Τι γνωρίζει η εφαρμογή για «{name}»:",
            place: "Το «{name}» υπάρχει στη λίστα τόπων της εφαρμογής: {where}",
            notPlace: "Το «{name}» δεν υπάρχει στη λίστα τόπων της εφαρμογής.",
            listed: "Το «{name}» υπάρχει στη λίστα λέξεών σου ως όνομα.",
            notListed: "Το «{name}» δεν υπάρχει στη λίστα λέξεών σου.",
            inDocument: "Στο έγγραφο: «{text}»",
            inDocumentUnder: "Στο έγγραφο, στην ενότητα «{heading}»: «{text}»",
            notInDocument: "Το «{name}» δεν εμφανίζεται στο έγγραφο.",
            more: "Και άλλες {count} αναφορές στο έγγραφο.",
            invented: "Το ίδιο το έγγραφο λέει: «{line}»",
            stageUnknown: "Αν το «{name}» είναι το καλλιτεχνικό σου όνομα, η εφαρμογή δεν μπορεί να το ξέρει, αν δεν το πεις εσύ.",
            notRealDocument: "Ούτε το έγγραφο ούτε η λίστα τόπων της εφαρμογής λένε ότι το «{name}» είναι πραγματικός τόπος.",
            notRealApp: "Η λίστα τόπων της εφαρμογής δεν λέει ότι το «{name}» είναι πραγματικός τόπος.",
            footerDocument: "Αυτά τα στοιχεία προέρχονται απευθείας από το έγγραφο και την εφαρμογή, όχι από το γλωσσικό μοντέλο.",
            footerApp: "Αυτά τα στοιχεία προέρχονται απευθείας από την εφαρμογή, όχι από το γλωσσικό μοντέλο."),
        .japanese: Phrases(
            lead: "「{name}」についてアプリが知っていること：",
            place: "「{name}」はアプリの地名リストにあります：{where}",
            notPlace: "「{name}」はアプリの地名リストにありません。",
            listed: "「{name}」は単語リストに名前として登録されています。",
            notListed: "「{name}」は単語リストにありません。",
            inDocument: "文書内：「{text}」",
            inDocumentUnder: "文書の「{heading}」の項目：「{text}」",
            notInDocument: "「{name}」は文書に出てきません。",
            more: "文書内にほかに{count}か所あります。",
            invented: "文書自体にこう書かれています：「{line}」",
            stageUnknown: "「{name}」があなたの芸名かどうかは、あなたが言わない限りアプリにはわかりません。",
            notRealDocument: "「{name}」が実在する場所だとは、文書にもアプリの地名リストにも書かれていません。",
            notRealApp: "「{name}」が実在する場所だとは、アプリの地名リストには書かれていません。",
            footerDocument: "これらの情報は言語モデルではなく、文書とアプリから直接取ったものです。",
            footerApp: "これらの情報は言語モデルではなく、アプリから直接取ったものです。"),
        .korean: Phrases(
            lead: "앱이 ‘{name}’에 대해 아는 것:",
            place: "‘{name}’: 앱의 지명 목록에 있습니다. {where}",
            notPlace: "‘{name}’: 앱의 지명 목록에 없습니다.",
            listed: "‘{name}’: 단어 목록에 이름으로 등록되어 있습니다.",
            notListed: "‘{name}’: 단어 목록에 없습니다.",
            inDocument: "문서: ‘{text}’",
            inDocumentUnder: "문서의 ‘{heading}’ 항목: ‘{text}’",
            notInDocument: "‘{name}’: 문서에 나오지 않습니다.",
            more: "문서에 {count}곳이 더 있습니다.",
            invented: "문서 자체에 이렇게 적혀 있습니다: ‘{line}’",
            stageUnknown: "‘{name}’이(가) 당신의 예명인지는 직접 말하지 않는 한 앱이 알 수 없습니다.",
            notRealDocument: "‘{name}’이(가) 실제 장소라는 내용은 문서에도 앱의 지명 목록에도 없습니다.",
            notRealApp: "‘{name}’이(가) 실제 장소라는 내용은 앱의 지명 목록에 없습니다.",
            footerDocument: "이 정보는 언어 모델이 아니라 문서와 앱에서 직접 가져온 것입니다.",
            footerApp: "이 정보는 언어 모델이 아니라 앱에서 직접 가져온 것입니다."),
        .mandarin: Phrases(
            lead: "应用对“{name}”的了解：",
            place: "“{name}”在应用的地名列表中：{where}",
            notPlace: "“{name}”不在应用的地名列表中。",
            listed: "“{name}”作为名字在你的词语列表中。",
            notListed: "“{name}”不在你的词语列表中。",
            inDocument: "文档中：“{text}”",
            inDocumentUnder: "文档中“{heading}”下：“{text}”",
            notInDocument: "文档中没有出现“{name}”。",
            more: "文档中还有{count}处。",
            invented: "文档本身写道：“{line}”",
            stageUnknown: "“{name}”是不是你的艺名，除非你说出来，应用无从得知。",
            notRealDocument: "文档和应用的地名列表都没有说“{name}”是一个真实的地方。",
            notRealApp: "应用的地名列表没有说“{name}”是一个真实的地方。",
            footerDocument: "这些信息直接来自文档和应用，不是来自语言模型。",
            footerApp: "这些信息直接来自应用，不是来自语言模型。"),
        .traditionalChinese: Phrases(
            lead: "App 對「{name}」的了解：",
            place: "「{name}」在 App 的地名列表中：{where}",
            notPlace: "「{name}」不在 App 的地名列表中。",
            listed: "「{name}」以名字的身分列在你的字詞列表中。",
            notListed: "「{name}」不在你的字詞列表中。",
            inDocument: "文件中：「{text}」",
            inDocumentUnder: "文件中「{heading}」下：「{text}」",
            notInDocument: "文件中沒有出現「{name}」。",
            more: "文件中還有{count}處提到。",
            invented: "文件本身寫著：「{line}」",
            stageUnknown: "「{name}」是不是你的藝名，除非你自己說，否則 App 無從得知。",
            notRealDocument: "文件和 App 的地名列表都沒有說「{name}」是真實存在的地方。",
            notRealApp: "App 的地名列表沒有說「{name}」是真實存在的地方。",
            footerDocument: "這些內容直接來自文件和 App，不是來自語言模型。",
            footerApp: "這些內容直接來自 App，不是來自語言模型。"),
        .cantonese: Phrases(
            lead: "個app對「{name}」所知嘅：",
            place: "「{name}」喺個app嘅地名清單入面：{where}",
            notPlace: "「{name}」唔喺個app嘅地名清單入面。",
            listed: "「{name}」以名字身份喺你嘅詞語清單入面。",
            notListed: "「{name}」唔喺你嘅詞語清單入面。",
            inDocument: "文件入面：「{text}」",
            inDocumentUnder: "文件入面「{heading}」下面：「{text}」",
            notInDocument: "文件入面冇出現「{name}」。",
            more: "文件入面仲有{count}處。",
            invented: "文件本身寫住：「{line}」",
            stageUnknown: "「{name}」係唔係你嘅藝名，除非你講，否則個app冇辦法知道。",
            notRealDocument: "文件同個app嘅地名清單都冇講「{name}」係一個真實嘅地方。",
            notRealApp: "個app嘅地名清單冇講「{name}」係一個真實嘅地方。",
            footerDocument: "呢啲資料直接嚟自文件同個app，唔係嚟自語言模型。",
            footerApp: "呢啲資料直接嚟自個app，唔係嚟自語言模型。"),
    ]
}
