//
//  PromptBuilderTemplates.swift
//  AIGoodbye
//
//  Every word `PromptBuilder` puts in front of a model, in one table: a
//  `PromptTemplate` per model tier and language. Nothing in the builder's
//  logic contains wording, so a wording can be measured on real models and
//  swapped here (or in a copy of the table handed to `PromptBuilder.build`)
//  without touching how the prompt is assembled.
//
//  Placeholders are written {like this}; each field's comment lists the
//  ones it may use. A field left empty drops its part from the prompt.
//
//  The system prompt is English in every language, as it has always been
//  (`MLXService.basePrompt` plus the sentence that names the answer
//  language). The note that goes with a message is in the language of the
//  answer: measured on the smallest model, a short note in the question's
//  language next to the question is followed far better than a system
//  prompt (see `TurnContext`).
//

import Foundation

nonisolated struct PromptTemplate: Sendable, Equatable {

    // MARK: System prompt (the same for a whole session)

    /// Who the model is and which language it answers in. {languageRule}
    var opening: String
    /// The project's instructions. {project} {instructions}
    var projectInstructions: String
    /// The project's documents. {documents}
    var projectDocuments: String
    /// Above the pinned global facts.
    var pinnedHeader: String
    /// Above the project's pinned facts. {project}
    var projectPinnedHeader: String
    /// One pinned fact. {fact}
    var pinnedLine: String

    // MARK: Turn note (changes with every message)

    /// Before and after the whole note.
    var noteOpen: String
    var noteClose: String
    /// Between the note's parts.
    var noteSeparator: String
    /// Put after a part that does not end in a mark of its own; "" for none.
    var noteSentenceEnd: String
    /// The smallest models forget the system prompt, so they get the
    /// project's instructions again in one line. {project} {instructions}
    var projectReminder: String
    /// Facts about the user picked for this message. {facts}
    var facts: String
    /// The project's facts picked for this message. {project} {facts}
    var projectFacts: String
    /// One fact in the note, and what stands between two. {fact}
    var noteFactLine: String
    var noteFactSeparator: String
    /// The summary of the part of the conversation that no longer fits. {summary}
    var summary: String
    /// Exchanges from earlier chats. {exchanges}
    var recall: String
    /// One of them, and what stands between two. {title} {date} {question} {answer}
    var recallLine: String
    var recallSeparator: String

    // MARK: Prompts the app sends by itself

    /// Asks for the summary of older turns. {words} {languageRule} {previous} {transcript}
    var summarize: String
    /// Fills {previous} when there already is a summary. {summary}
    var summarizePrevious: String
    /// Asks which facts from a chat are worth remembering.
    /// {count} {languageRule} {known} {transcript}
    var memoryReview: String
    /// Fills {known} when facts are already saved. {facts}
    var memoryReviewKnown: String
    /// One turn in {transcript}. {text}
    var transcriptUser: String
    var transcriptAssistant: String
    /// {languageRule} of the two prompts above, for a chosen language and
    /// for Automatic. {language}
    var writeIn: String
    var writeInSameLanguage: String

    /// `text` with each {key} replaced by its value.
    static func fill(_ text: String, _ values: [String: String]) -> String {
        var result = text
        for (key, value) in values {
            result = result.replacingOccurrences(of: "{" + key + "}", with: value)
        }
        return result
    }
}

nonisolated struct PromptTemplates: Sendable, Equatable {

    private var entries: [PromptBuilder.Tier: [AppLanguage: PromptTemplate]]

    /// The template for a tier and the language of the note. A language
    /// without an entry of its own (Automatic) reads the English one.
    func template(tier: PromptBuilder.Tier, language: AppLanguage) -> PromptTemplate {
        entries[tier]?[language] ?? entries[tier]?[.english] ?? Self.english(tier)
    }

    /// The table with one entry replaced: for trying a wording.
    func replacing(tier: PromptBuilder.Tier, language: AppLanguage, with template: PromptTemplate) -> PromptTemplates {
        var copy = self
        copy.entries[tier, default: [:]][language] = template
        return copy
    }

    /// The table with one entry changed in place.
    func updating(tier: PromptBuilder.Tier, language: AppLanguage, _ change: (inout PromptTemplate) -> Void) -> PromptTemplates {
        var template = template(tier: tier, language: language)
        change(&template)
        return replacing(tier: tier, language: language, with: template)
    }

    /// What the app ships with.
    static let standard: PromptTemplates = {
        var entries: [PromptBuilder.Tier: [AppLanguage: PromptTemplate]] = [:]
        for tier in PromptBuilder.Tier.allCases {
            for (language, words) in noteWords {
                var template = english(tier)
                words.apply(to: &template, compact: tier == .compact)
                entries[tier, default: [:]][language] = template
            }
        }
        return PromptTemplates(entries: entries)
    }()

    // MARK: - The English template of each tier

    private static func english(_ tier: PromptBuilder.Tier) -> PromptTemplate {
        var template = PromptTemplate(
            opening: MLXService.basePrompt + " {languageRule}",
            projectInstructions: "This chat belongs to the user's project \"{project}\". These are the user's instructions for this project, and you follow them:\n{instructions}",
            projectDocuments: "Documents in this project: {documents}. When a passage from them fits a question, the app puts it in front of the question.",
            pinnedHeader: MemoryStore.promptHeader,
            projectPinnedHeader: "Things to keep in mind for the project \"{project}\":",
            pinnedLine: "- {fact}",
            noteOpen: "[", noteClose: "]", noteSeparator: "\n", noteSentenceEnd: "",
            projectReminder: "",
            facts: "", projectFacts: "", noteFactLine: "- {fact}", noteFactSeparator: "\n",
            summary: "", recall: "", recallLine: "", recallSeparator: "\n",
            summarize: """
                Summarize the conversation below so that it can be continued later. Keep what the user wants, the facts and \
                names the user gave, what was decided and what is still open. Leave out greetings and anything that is settled. \
                At most {words} words, plain sentences, no heading and no list. {languageRule}

                {previous}Conversation:
                {transcript}

                Summary:
                """,
            summarizePrevious: "Summary of what came before (keep what still matters):\n{summary}\n\n",
            memoryReview: """
                From the conversation below, list what is worth remembering about the user for later conversations: their name, \
                where they live, their work, the people close to them, lasting preferences. Only what the user said about \
                themselves. Nothing about health, religion, politics, sexuality or money, and nothing that matters only today. \
                One fact per line, each line starting with "- ", at most {count} lines. If there is nothing, answer only NONE. \
                {languageRule}

                {known}Conversation:
                {transcript}

                Facts:
                """,
            memoryReviewKnown: "Already remembered, do not list again:\n{facts}\n\n",
            transcriptUser: "User: {text}",
            transcriptAssistant: "Assistant: {text}",
            writeIn: "Write in {language}.",
            writeInSameLanguage: "Write in the language the user writes in."
        )
        if tier == .compact {
            // The smallest models: the short opening that was measured for
            // them, no line about documents, and prompts of a few lines.
            template.opening = MLXService.compactBasePrompt + " {languageRule}"
            template.projectInstructions = "Project \"{project}\". Follow these instructions from the user:\n{instructions}"
            template.projectDocuments = ""
            template.noteOpen = "("
            template.noteClose = ")"
            template.noteSeparator = " "
            template.noteSentenceEnd = "."
            template.noteFactSeparator = "; "
            template.recallSeparator = " "
            template.summarize = """
                Summarize this conversation in at most {words} words: what the user wants, the facts and names they gave, \
                what was decided. Plain sentences only. {languageRule}

                {previous}{transcript}

                Summary:
                """
            template.summarizePrevious = "Before that: {summary}\n\n"
            template.memoryReview = """
                List facts about the user from this conversation that are worth remembering later: name, home, work, family, \
                lasting preferences. Not health, religion, politics, sexuality or money. One per line, starting with "- ", \
                at most {count}. If there are none, answer NONE. {languageRule}

                {known}{transcript}

                Facts:
                """
            template.memoryReviewKnown = "Already known: {facts}\n\n"
        }
        return template
    }

    // MARK: - The note's words, per language

    private struct NoteWords: Sendable {
        /// First line of the note for the larger models.
        let intro: String
        let about: String
        /// {project}
        let projectFacts: String
        /// {project} {instructions}
        let reminder: String
        /// {summary}
        let summary: String
        let recall: String
        /// {title} {date} {question} {answer}
        let recallLine: String
        /// How this language quotes: {fact}
        let quoted: String
        let colon: String
        let sentenceEnd: String

        func apply(to template: inout PromptTemplate, compact: Bool) {
            template.projectReminder = compact ? reminder : ""
            template.summary = summary
            template.recallLine = recallLine
            if compact {
                // One line in brackets, the facts in quotation marks so
                // that "I" in them is not read as the model.
                template.facts = about + colon + "{facts}"
                template.projectFacts = projectFacts + colon + "{facts}"
                template.noteFactLine = quoted
                template.recall = recall + colon + "{exchanges}"
                template.noteSentenceEnd = sentenceEnd
            } else {
                template.noteOpen = "[" + intro + "]\n"
                template.noteClose = ""
                template.facts = about + colon.trimmingCharacters(in: .whitespaces) + "\n{facts}"
                template.projectFacts = projectFacts + colon.trimmingCharacters(in: .whitespaces) + "\n{facts}"
                template.recall = recall + colon.trimmingCharacters(in: .whitespaces) + "\n{exchanges}"
                template.recallLine = "- " + recallLine
            }
        }
    }

    private static let noteWords: [AppLanguage: NoteWords] = [
        .english: NoteWords(
            intro: "Background from the app for this message. Use it where it helps and do not repeat it.",
            about: "What the user has told the app about themselves",
            projectFacts: "Notes for the project “{project}”",
            reminder: "Rule for the project “{project}”: {instructions}",
            summary: "Earlier in this conversation: {summary}",
            recall: "From earlier chats",
            recallLine: "“{title}” ({date}): the user asked “{question}”; the answer was “{answer}”",
            quoted: "“{fact}”", colon: ": ", sentenceEnd: "."),
        .german: NoteWords(
            intro: "Hintergrund von der App zu dieser Nachricht. Nutze ihn, wo er hilft, und wiederhole ihn nicht.",
            about: "Das hat der Nutzer der App über sich gesagt",
            projectFacts: "Notizen zum Projekt „{project}“",
            reminder: "Regel für das Projekt „{project}“: {instructions}",
            summary: "Früher in diesem Gespräch: {summary}",
            recall: "Aus früheren Chats",
            recallLine: "„{title}“ ({date}): Der Nutzer fragte „{question}“, die Antwort war „{answer}“",
            quoted: "„{fact}“", colon: ": ", sentenceEnd: "."),
        .french: NoteWords(
            intro: "Contexte fourni par l'app pour ce message. Sers-t'en là où il aide, sans le répéter.",
            about: "Ce que l'utilisateur a dit de lui à l'app",
            projectFacts: "Notes pour le projet « {project} »",
            reminder: "Règle pour le projet « {project} » : {instructions}",
            summary: "Plus tôt dans cette conversation : {summary}",
            recall: "Dans des discussions précédentes",
            recallLine: "« {title} » ({date}) : l'utilisateur a demandé « {question} » ; la réponse était « {answer} »",
            quoted: "« {fact} »", colon: " : ", sentenceEnd: "."),
        .spanish: NoteWords(
            intro: "Contexto de la app para este mensaje. Úsalo donde ayude y no lo repitas.",
            about: "Lo que el usuario le ha contado a la app sobre sí mismo",
            projectFacts: "Notas del proyecto «{project}»",
            reminder: "Regla del proyecto «{project}»: {instructions}",
            summary: "Antes en esta conversación: {summary}",
            recall: "De chats anteriores",
            recallLine: "«{title}» ({date}): el usuario preguntó «{question}»; la respuesta fue «{answer}»",
            quoted: "«{fact}»", colon: ": ", sentenceEnd: "."),
        .italian: NoteWords(
            intro: "Contesto fornito dall'app per questo messaggio. Usalo dove serve e non ripeterlo.",
            about: "Ciò che l'utente ha detto di sé all'app",
            projectFacts: "Note per il progetto «{project}»",
            reminder: "Regola per il progetto «{project}»: {instructions}",
            summary: "Prima in questa conversazione: {summary}",
            recall: "Da chat precedenti",
            recallLine: "«{title}» ({date}): l'utente ha chiesto «{question}»; la risposta è stata «{answer}»",
            quoted: "«{fact}»", colon: ": ", sentenceEnd: "."),
        .portuguese: NoteWords(
            intro: "Contexto do app para esta mensagem. Use onde ajudar e não o repita.",
            about: "O que o usuário contou ao app sobre si",
            projectFacts: "Notas do projeto “{project}”",
            reminder: "Regra do projeto “{project}”: {instructions}",
            summary: "Antes nesta conversa: {summary}",
            recall: "De conversas anteriores",
            recallLine: "“{title}” ({date}): o usuário perguntou “{question}”; a resposta foi “{answer}”",
            quoted: "“{fact}”", colon: ": ", sentenceEnd: "."),
        .russian: NoteWords(
            intro: "Справка от приложения к этому сообщению. Используй её там, где она помогает, и не повторяй её.",
            about: "Что пользователь рассказал приложению о себе",
            projectFacts: "Заметки к проекту «{project}»",
            reminder: "Правило проекта «{project}»: {instructions}",
            summary: "Ранее в этом разговоре: {summary}",
            recall: "Из прошлых чатов",
            recallLine: "«{title}» ({date}): пользователь спросил «{question}»; ответ был «{answer}»",
            quoted: "«{fact}»", colon: ": ", sentenceEnd: "."),
        .ukrainian: NoteWords(
            intro: "Довідка від застосунку до цього повідомлення. Використовуй її там, де вона допомагає, і не повторюй її.",
            about: "Що користувач розповів застосунку про себе",
            projectFacts: "Нотатки до проєкту «{project}»",
            reminder: "Правило проєкту «{project}»: {instructions}",
            summary: "Раніше в цій розмові: {summary}",
            recall: "З попередніх чатів",
            recallLine: "«{title}» ({date}): користувач запитав «{question}»; відповідь була «{answer}»",
            quoted: "«{fact}»", colon: ": ", sentenceEnd: "."),
        .greek: NoteWords(
            intro: "Πληροφορίες από την εφαρμογή για αυτό το μήνυμα. Χρησιμοποίησέ τες όπου βοηθούν και μην τις επαναλαμβάνεις.",
            about: "Τι έχει πει ο χρήστης στην εφαρμογή για τον εαυτό του",
            projectFacts: "Σημειώσεις για το έργο «{project}»",
            reminder: "Κανόνας για το έργο «{project}»: {instructions}",
            summary: "Νωρίτερα σε αυτή τη συζήτηση: {summary}",
            recall: "Από προηγούμενες συνομιλίες",
            recallLine: "«{title}» ({date}): ο χρήστης ρώτησε «{question}» και η απάντηση ήταν «{answer}»",
            quoted: "«{fact}»", colon: ": ", sentenceEnd: "."),
        .japanese: NoteWords(
            intro: "このメッセージについてアプリからの補足です。役立つところで使い、そのまま繰り返さないでください。",
            about: "ユーザーがアプリに伝えた自分のこと",
            projectFacts: "プロジェクト「{project}」のメモ",
            reminder: "プロジェクト「{project}」のルール：{instructions}",
            summary: "この会話のこれまで：{summary}",
            recall: "以前のチャットから",
            recallLine: "「{title}」（{date}）：ユーザーの質問は「{question}」、回答は「{answer}」",
            quoted: "「{fact}」", colon: "：", sentenceEnd: "。"),
        .korean: NoteWords(
            intro: "이 메시지에 대해 앱이 알려 주는 배경입니다. 도움이 되는 곳에만 쓰고 그대로 반복하지 마세요.",
            about: "사용자가 앱에 알려 준 자신에 대한 내용",
            projectFacts: "프로젝트 “{project}” 메모",
            reminder: "프로젝트 “{project}” 규칙: {instructions}",
            summary: "이 대화의 앞부분: {summary}",
            recall: "이전 채팅에서",
            recallLine: "“{title}” ({date}): 사용자의 질문은 “{question}”, 답변은 “{answer}”",
            quoted: "“{fact}”", colon: ": ", sentenceEnd: "."),
        .mandarin: NoteWords(
            intro: "以下是应用为这条消息提供的背景。有帮助时使用，不要照搬复述。",
            about: "用户告诉过应用的关于自己的事",
            projectFacts: "项目“{project}”的备注",
            reminder: "项目“{project}”的规则：{instructions}",
            summary: "本次对话此前的内容：{summary}",
            recall: "来自以前的聊天",
            recallLine: "“{title}”（{date}）：用户问“{question}”，回答是“{answer}”",
            quoted: "“{fact}”", colon: "：", sentenceEnd: "。"),
        .cantonese: NoteWords(
            intro: "以下係應用程式為呢個訊息提供嘅背景。有幫助先用，唔好照搬重複。",
            about: "用戶同應用程式講過關於自己嘅事",
            projectFacts: "項目「{project}」嘅備註",
            reminder: "項目「{project}」嘅規則：{instructions}",
            summary: "今次對話之前嘅內容：{summary}",
            recall: "嚟自之前嘅對話",
            recallLine: "「{title}」（{date}）：用戶問「{question}」，回答係「{answer}」",
            quoted: "「{fact}」", colon: "：", sentenceEnd: "。"),
    ]
}
