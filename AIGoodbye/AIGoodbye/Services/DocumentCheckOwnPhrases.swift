//
//  DocumentCheckOwnPhrases.swift
//  AIGoodbye
//
//  The sentences of the app's check of its own answer against the document
//  (`DocumentCheck.OwnAnswerCheck`), and of the name in the document's title
//  line, in every app language. The model had said a name in the title line
//  stood under „Schulbildung“.
//

import Foundation

nonisolated extension DocumentCheck {

    struct OwnPhrases: Sendable {
        /// Before the findings about the app's own last answer.
        let ownAnswerChecked: String
        /// A passage the document has, with its line, or as a line of its own.
        let quotedFound: String
        let quotedFoundWhole: String
        let quotedMissing: String
        /// The subject of the answer is no name: words of the question.
        let notAName: String
        /// „{quote}“ is the name „{name}“ with a word of the question.
        let nameWithExtra: String
        /// A name said to stand under a heading that is in the title line.
        let titleNotUnder: String
        /// After "Im Dokument steht eine Angabe zu: Name.".
        let nameInTitle: String

        static func `for`(_ language: AppLanguage) -> OwnPhrases {
            DocumentCheck.ownPhrases[language] ?? DocumentCheck.ownPhrases[.english]!
        }
    }

    static let ownPhrases: [AppLanguage: OwnPhrases] = [
        .english: OwnPhrases(
            ownAnswerChecked: "The last answer was the app's own, not the language model's. I compared its details with the document:",
            quotedFound: "“{quote}” is in the document as written: “{line}”",
            quotedFoundWhole: "“{quote}” is in the document as written.",
            quotedMissing: "“{quote}” is not in the document.",
            notAName: "“{name}” is no name and is not in the document; the answer took words of the question for a name.",
            nameWithExtra: "Wrong: „{quote}“ is not a name in the document. The name is „{name}“; the words after it came from the question.",
            titleNotUnder: "“{name}” is in the title line, not under “{heading}”.",
            nameInTitle: "The name is in the title line: “{name}”."),
        .german: OwnPhrases(
            ownAnswerChecked: "Die letzte Antwort hat die App selbst gegeben, nicht das Sprachmodell. Ich habe ihre Angaben mit dem Dokument verglichen:",
            quotedFound: "„{quote}“ steht so im Dokument: „{line}“",
            quotedFoundWhole: "„{quote}“ steht so im Dokument.",
            quotedMissing: "„{quote}“ steht nicht im Dokument.",
            notAName: "„{name}“ ist kein Name und steht nicht im Dokument; die Antwort hat Wörter aus der Frage für einen Namen gehalten.",
            nameWithExtra: "Stimmt nicht: „{quote}“ ist kein Name aus dem Dokument. Der Name lautet „{name}“; die Wörter danach stammen aus der Frage.",
            titleNotUnder: "„{name}“ steht in der Titelzeile, nicht unter „{heading}“.",
            nameInTitle: "Der Name steht in der Titelzeile: „{name}“."),
        .french: OwnPhrases(
            ownAnswerChecked: "La dernière réponse venait de l'app elle-même, pas du modèle de langage. J'ai comparé ses informations avec le document :",
            quotedFound: "« {quote} » figure tel quel dans le document : « {line} »",
            quotedFoundWhole: "« {quote} » figure tel quel dans le document.",
            quotedMissing: "« {quote} » ne figure pas dans le document.",
            notAName: "« {name} » n'est pas un nom et ne figure pas dans le document ; la réponse a pris des mots de la question pour un nom.",
            nameWithExtra: "Faux : « {quote} » n'est pas un nom du document. Le nom est « {name} » ; les mots qui suivent viennent de la question.",
            titleNotUnder: "« {name} » figure dans la ligne de titre, pas sous « {heading} ».",
            nameInTitle: "Le nom figure dans la ligne de titre : « {name} »."),
        .spanish: OwnPhrases(
            ownAnswerChecked: "La última respuesta la dio la propia app, no el modelo de lenguaje. He comparado sus datos con el documento:",
            quotedFound: "«{quote}» figura así en el documento: «{line}»",
            quotedFoundWhole: "«{quote}» figura así en el documento.",
            quotedMissing: "«{quote}» no figura en el documento.",
            notAName: "«{name}» no es un nombre y no figura en el documento; la respuesta tomó palabras de la pregunta por un nombre.",
            nameWithExtra: "Incorrecto: «{quote}» no es un nombre del documento. El nombre es «{name}»; las palabras siguientes venían de la pregunta.",
            titleNotUnder: "«{name}» figura en la línea del título, no en «{heading}».",
            nameInTitle: "El nombre figura en la línea del título: «{name}»."),
        .italian: OwnPhrases(
            ownAnswerChecked: "L'ultima risposta l'ha data l'app stessa, non il modello linguistico. Ho confrontato i suoi dati con il documento:",
            quotedFound: "«{quote}» è scritto così nel documento: «{line}»",
            quotedFoundWhole: "«{quote}» è scritto così nel documento.",
            quotedMissing: "«{quote}» non è nel documento.",
            notAName: "«{name}» non è un nome e non è nel documento; la risposta ha preso parole della domanda per un nome.",
            nameWithExtra: "Errato: «{quote}» non è un nome del documento. Il nome è «{name}»; le parole successive venivano dalla domanda.",
            titleNotUnder: "«{name}» è nella riga del titolo, non sotto «{heading}».",
            nameInTitle: "Il nome è nella riga del titolo: «{name}»."),
        .portuguese: OwnPhrases(
            ownAnswerChecked: "A última resposta foi dada pelo próprio app, não pelo modelo de linguagem. Comparei os dados dela com o documento:",
            quotedFound: "“{quote}” consta assim no documento: “{line}”",
            quotedFoundWhole: "“{quote}” consta assim no documento.",
            quotedMissing: "“{quote}” não consta no documento.",
            notAName: "“{name}” não é um nome e não consta no documento; a resposta tomou palavras da pergunta por um nome.",
            nameWithExtra: "Incorreto: \"{quote}\" não é um nome do documento. O nome é \"{name}\"; as palavras seguintes vieram da pergunta.",
            titleNotUnder: "“{name}” está na linha do título, não em “{heading}”.",
            nameInTitle: "O nome está na linha do título: “{name}”."),
        .russian: OwnPhrases(
            ownAnswerChecked: "Последний ответ дало само приложение, а не языковая модель. Его сведения сверены с документом:",
            quotedFound: "«{quote}» есть в документе в таком виде: «{line}»",
            quotedFoundWhole: "«{quote}» есть в документе в таком виде.",
            quotedMissing: "«{quote}» в документе нет.",
            notAName: "«{name}» не является именем, и в документе этого нет; ответ принял слова из вопроса за имя.",
            nameWithExtra: "Неверно: «{quote}» не имя из документа. Имя: «{name}»; слова после него взяты из вопроса.",
            titleNotUnder: "«{name}» стоит в строке заголовка, а не в разделе «{heading}».",
            nameInTitle: "Имя стоит в строке заголовка: «{name}»."),
        .ukrainian: OwnPhrases(
            ownAnswerChecked: "Останню відповідь дав сам застосунок, а не мовна модель. Її відомості звірено з документом:",
            quotedFound: "«{quote}» є в документі в такому вигляді: «{line}»",
            quotedFoundWhole: "«{quote}» є в документі в такому вигляді.",
            quotedMissing: "«{quote}» у документі немає.",
            notAName: "«{name}» не є ім'ям, і в документі цього немає; відповідь сприйняла слова з питання за ім'я.",
            nameWithExtra: "Неправильно: «{quote}» не ім'я з документа. Ім'я: «{name}»; слова після нього взято із запитання.",
            titleNotUnder: "«{name}» стоїть у рядку заголовка, а не в розділі «{heading}».",
            nameInTitle: "Ім'я стоїть у рядку заголовка: «{name}»."),
        .greek: OwnPhrases(
            ownAnswerChecked: "Την τελευταία απάντηση την έδωσε η ίδια η εφαρμογή, όχι το γλωσσικό μοντέλο. Σύγκρινα τα στοιχεία της με το έγγραφο:",
            quotedFound: "Το «{quote}» υπάρχει έτσι στο έγγραφο: «{line}»",
            quotedFoundWhole: "Το «{quote}» υπάρχει έτσι στο έγγραφο.",
            quotedMissing: "Το «{quote}» δεν υπάρχει στο έγγραφο.",
            notAName: "Το «{name}» δεν είναι όνομα και δεν υπάρχει στο έγγραφο· η απάντηση πήρε λέξεις της ερώτησης για όνομα.",
            nameWithExtra: "Λάθος: το «{quote}» δεν είναι όνομα του εγγράφου. Το όνομα είναι «{name}»· οι λέξεις μετά προέρχονταν από την ερώτηση.",
            titleNotUnder: "Το «{name}» βρίσκεται στη γραμμή τίτλου, όχι στην ενότητα «{heading}».",
            nameInTitle: "Το όνομα βρίσκεται στη γραμμή τίτλου: «{name}»."),
        .japanese: OwnPhrases(
            ownAnswerChecked: "前の回答は言語モデルではなく、アプリ自身が出したものです。その内容を文書と照合しました：",
            quotedFound: "「{quote}」は文書にそのまま書かれています：「{line}」",
            quotedFoundWhole: "「{quote}」は文書にそのまま書かれています。",
            quotedMissing: "「{quote}」は文書にありません。",
            notAName: "「{name}」は名前ではなく、文書にもありません。回答は質問の言葉を名前と取り違えました。",
            nameWithExtra: "誤り：「{quote}」は書類にある名前ではありません。名前は「{name}」で、その後の語は質問から取られたものです。",
            titleNotUnder: "「{name}」はタイトル行にあり、「{heading}」の項目ではありません。",
            nameInTitle: "名前はタイトル行にあります：「{name}」。"),
        .korean: OwnPhrases(
            ownAnswerChecked: "이전 답변은 언어 모델이 아니라 앱이 직접 한 것입니다. 그 내용을 문서와 대조했습니다:",
            quotedFound: "‘{quote}’: 문서에 그대로 있습니다. ‘{line}’",
            quotedFoundWhole: "‘{quote}’: 문서에 그대로 있습니다.",
            quotedMissing: "‘{quote}’: 문서에 없습니다.",
            notAName: "‘{name}’은(는) 이름이 아니며 문서에도 없습니다. 답변이 질문의 단어를 이름으로 잘못 받아들였습니다.",
            nameWithExtra: "틀림: '{quote}'은(는) 문서에 있는 이름이 아닙니다. 이름은 '{name}'이며, 그 뒤의 단어는 질문에서 온 것입니다.",
            titleNotUnder: "‘{name}’은(는) 제목 줄에 있으며, ‘{heading}’ 항목에 있지 않습니다.",
            nameInTitle: "이름은 제목 줄에 있습니다: ‘{name}’."),
        .mandarin: OwnPhrases(
            ownAnswerChecked: "上一个回答是应用自己给出的，不是语言模型。我把其中的内容与文档核对了一遍：",
            quotedFound: "“{quote}”在文档中原样出现：“{line}”",
            quotedFoundWhole: "“{quote}”在文档中原样出现。",
            quotedMissing: "文档中没有“{quote}”。",
            notAName: "“{name}”不是名字，文档中也没有；回答把问题里的词当成了名字。",
            nameWithExtra: "不对：“{quote}”不是文档中的名字。名字是“{name}”；后面的词来自提问。",
            titleNotUnder: "“{name}”在标题行中，不在“{heading}”下。",
            nameInTitle: "名字在标题行中：“{name}”。"),
        .traditionalChinese: OwnPhrases(
            ownAnswerChecked: "上一個回答是 App 自己給的，不是語言模型。我把其中的內容和文件比對過了：",
            quotedFound: "「{quote}」在文件中原文如此：「{line}」",
            quotedFoundWhole: "「{quote}」在文件中原文如此。",
            quotedMissing: "文件中沒有「{quote}」。",
            notAName: "「{name}」不是名字，文件中也沒有；回答把問題裡的字詞當成了名字。",
            nameWithExtra: "不對：「{quote}」不是文件中的名字。名字是「{name}」；後面的字詞來自問題。",
            titleNotUnder: "「{name}」在標題列，不在「{heading}」下。",
            nameInTitle: "名字在標題列：「{name}」。"),
        .cantonese: OwnPhrases(
            ownAnswerChecked: "上一個答案係個app自己俾嘅，唔係語言模型。我將入面嘅內容同文件核對咗一次：",
            quotedFound: "「{quote}」喺文件入面原樣出現：「{line}」",
            quotedFoundWhole: "「{quote}」喺文件入面原樣出現。",
            quotedMissing: "文件入面冇「{quote}」。",
            notAName: "「{name}」唔係名，文件入面都冇；答案將問題入面嘅字當咗做名。",
            nameWithExtra: "唔啱：「{quote}」唔係文件入面嘅名。個名係「{name}」；後面啲字係嚟自問題。",
            titleNotUnder: "「{name}」喺標題行，唔喺「{heading}」下面。",
            nameInTitle: "個名喺標題行：「{name}」。"),
    ]
}
