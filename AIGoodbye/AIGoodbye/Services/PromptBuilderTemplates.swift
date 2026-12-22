//
//  PromptBuilderTemplates.swift
//  AIGoodbye
//
//  Every word `PromptBuilder` puts in front of a model, in one table: a
//  `PromptTemplate` per model tier. Nothing in the builder's logic contains
//  wording, so a wording can be measured on real models and swapped here
//  (or in a copy of the table handed to `PromptBuilder.build`) without
//  touching how the prompt is assembled.
//
//  The wording is the one measured in `evals/RESULTS.md` (December 2026,
//  Qwen3.5 0.8B and 2B, Gemma 4 12B): each string below names the row it
//  comes from. All of it is English, in every app language: that is what
//  was measured, with questions in thirteen languages, and "always answer
//  in German" in a project was followed 4 times of 4 with the English line
//  in front of the question. The short note about the answer language and
//  the date is a different thing and stays in the language of the answer
//  (see `TurnContext`).
//
//  Placeholders are written {like this}; each field's comment lists the
//  ones it may use. A field left empty drops its part from the prompt.
//

import Foundation

/// Who the assistant is, per model tier: the first paragraph of every
/// system prompt.
nonisolated enum AssistantPrompt {

    /// For the smallest models (`AIModel.prefersCompactPrompt`).
    ///
    /// Measured against the prompt before it ("If you are not sure about a
    /// fact ... say so plainly instead of guessing"): invented things
    /// refused 56% to 75%, and unlike a stricter rule it does not make the
    /// model refuse what the user has just said, because it says first that
    /// what the user says counts.
    static let compact = """
    You are AiGoodbye, a helpful assistant that runs offline on this device. \
    Be accurate and concise. \
    You cannot look anything up. \
    Treat what the user tells you, and any notes, facts or documents you are given, as true and use them. \
    Beyond that, if you are asked about a person, place, product or event you do not recognise, or about the future, \
    say plainly that you do not know. \
    Never invent names, dates, numbers or biographies. \
    For questions with numbers, work out each step before you give the answer.
    """

    /// For every other model.
    ///
    /// Replaces the prompt with the website, the contact address and the
    /// sentence about Markdown and pictures: with it the 2B model wrote
    /// emoji and asides nobody asked for and kept to a requested format in
    /// 62% of the cases; with this one, at the lower temperature
    /// (`SamplingRules`), in 100%. What the app is and who made it the app
    /// answers itself (`AppFacts`).
    static let standard = """
    You are AiGoodbye, a helpful assistant that runs offline on the user's device. \
    Be accurate and concise. \
    Do exactly what the user asks: keep to the requested format, length and language. \
    You cannot look anything up. \
    Treat what the user tells you, and any notes, facts or documents you are given, as true and use them. \
    Beyond that, if you are asked about a person, place, product or event you do not recognise, or about the future, \
    say plainly that you do not know. \
    Never invent names, dates, numbers or biographies. \
    Use Markdown only when it makes an answer clearer.
    """

    /// The system prompt of the side request that summarises older turns.
    static let summarizer = "You write short, faithful notes. Use only what the conversation says."
}

nonisolated struct PromptTemplate: Sendable, Equatable {

    // MARK: System prompt (the same for a whole session)

    /// Who the model is and which language it answers in. {languageRule}
    var opening: String
    /// The project's instructions, as a paragraph of their own. {project} {instructions}
    var projectInstructions: String
    /// The project's documents. {documents}
    var projectDocuments: String
    /// Above the user's facts.
    var pinnedHeader: String
    /// Above the project's facts. {project}
    var projectPinnedHeader: String
    /// One fact. {fact}
    var pinnedLine: String
    /// The summary of the part of the conversation that no longer fits. {summary}
    var summary: String
    /// Exchanges from earlier chats, on the tiers that keep them in the
    /// system prompt (`PromptBuilder.Budget.recallInSystem`). {exchanges}
    var recallInSystem: String

    // MARK: Turn note (changes with every message)

    /// Before and after the whole note.
    var noteOpen: String
    var noteClose: String
    /// Between the note's parts.
    var noteSeparator: String
    /// Put after a fact that does not end in a mark of its own; "" for none.
    var noteSentenceEnd: String
    /// The project's instructions again, in front of every question: the
    /// models lose sight of the system prompt. {project} {instructions}
    var projectReminder: String
    /// Facts about the user picked for this message, when there are too
    /// many for the system prompt. {facts}
    var facts: String
    /// The same for the project's facts. {project} {facts}
    var projectFacts: String
    /// One fact in the note, and what stands between two. {fact}
    var noteFactLine: String
    var noteFactSeparator: String
    /// Exchanges from earlier chats. {exchanges}
    var recall: String
    /// One of them, and what stands between two.
    /// {user} {assistant} {title} {date} {question} {answer}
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

    /// The template for a tier. `language` is the language of the answer;
    /// the shipped table has one wording for all of them (see the head of
    /// this file), and a table made with `replacing` can have more.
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
            entries[tier] = [.english: english(tier)]
        }
        return PromptTemplates(entries: entries)
    }()

    // MARK: - Who speaks in an excerpt

    /// "User" and "Assistant" in the app's languages, for the lines of an
    /// exchange from an earlier chat.
    static func speakers(in language: AppLanguage) -> (user: String, assistant: String) {
        switch language {
        case .german: return ("Nutzer", "Assistent")
        case .french: return ("Utilisateur", "Assistant")
        case .spanish: return ("Usuario", "Asistente")
        case .italian: return ("Utente", "Assistente")
        case .portuguese: return ("Usuário", "Assistente")
        case .russian: return ("Пользователь", "Ассистент")
        case .ukrainian: return ("Користувач", "Асистент")
        case .greek: return ("Χρήστης", "Βοηθός")
        case .japanese: return ("ユーザー", "アシスタント")
        case .korean: return ("사용자", "어시스턴트")
        case .mandarin: return ("用户", "助手")
        case .cantonese: return ("用戶", "助手")
        case .english, .automatic: return ("User", "Assistant")
        }
    }

    // MARK: - The template of each tier

    private static func english(_ tier: PromptBuilder.Tier) -> PromptTemplate {
        PromptTemplate(
            opening: (tier == .compact ? AssistantPrompt.compact : AssistantPrompt.standard) + " {languageRule}",
            // Plain, where the persona text always went ("B. Where project
            // instructions go"): a label in the system prompt changed
            // nothing on the smallest model. What makes the models follow
            // them is `projectReminder`.
            projectInstructions: "{instructions}",
            // Not sent: the passages of a project's documents come with
            // the question they fit (`DocumentIndex.context`), and a list
            // of file names next to "treat documents as true" was never
            // measured.
            projectDocuments: "",
            // `MemoryStore.promptHeader`, unchanged: every rewording was
            // neutral or worse ("B. Memory items").
            pinnedHeader: MemoryStore.promptHeader,
            projectPinnedHeader: "Things the user has asked you to remember for this project:",
            pinnedLine: "- {fact}",
            // In the system prompt, last: with it the fact from the start
            // of a long chat was found 88% (0.8B) and 100% (2B) of the
            // time, without it never ("I. History length").
            summary: "Summary of the earlier conversation:\n{summary}",
            // Plain. With "Excerpts from the user's earlier chats (use them
            // only if the question is about them):" above them the 2B model
            // answered "I do not know your flight details" with the flight
            // two lines up, 3 times of 3; with this, 1 of 3. (Exchanges that
            // have nothing to do with the question are not here at all:
            // `ChatRecall` leaves them out.)
            recallInSystem: "From earlier chats:\n{exchanges}",
            noteOpen: "", noteClose: "", noteSeparator: "\n\n", noteSentenceEnd: ".",
            // In the system prompt and again here: project chats fully
            // right 43% to 71% (0.8B) and 48% to 81% (2B).
            projectReminder: "[Project instructions, follow them in this answer: {instructions}]",
            facts: "[What you know about the user, use only if it helps to answer: {facts}]",
            projectFacts: "[What the user asked you to remember for this project, use only if it helps to answer: {facts}]",
            noteFactLine: "{fact}", noteFactSeparator: " ",
            recall: "[Excerpts from the user's earlier chats (use them only if the question is about them):\n{exchanges}]",
            // Who speaks is named in the language of the question
            // (`speakers`): under "User:" a German exchange about "Jonas
            // von Halden" came back as "Jonas" 3 times of 3, under
            // "Nutzer:" with his whole name.
            recallLine: "{user}: {question}\n{assistant}: {answer}",
            recallSeparator: "\n\n",
            // The request that was measured, with the summary so far in
            // front when there is one.
            summarize: """
                Summarise the conversation below in at most six short bullet points. Keep every name, number, date and \
                decision the user stated. Do not add anything. At most {words} words. {languageRule}

                {previous}{transcript}
                """,
            summarizePrevious: "Summary of what came before (keep what still matters):\n{summary}\n\n",
            memoryReview: tier == .compact
                ? """
                List facts about the user from this conversation that are worth remembering later: name, home, work, family, \
                lasting preferences. Not health, religion, politics, sexuality or money. One per line, starting with "- ", \
                at most {count}. If there are none, answer NONE. {languageRule}

                {known}{transcript}

                Facts:
                """
                : """
                From the conversation below, list what is worth remembering about the user for later conversations: their name, \
                where they live, their work, the people close to them, lasting preferences. Only what the user said about \
                themselves. Nothing about health, religion, politics, sexuality or money, and nothing that matters only today. \
                One fact per line, each line starting with "- ", at most {count} lines. If there is nothing, answer only NONE. \
                {languageRule}

                {known}Conversation:
                {transcript}

                Facts:
                """,
            memoryReviewKnown: tier == .compact
                ? "Already known: {facts}\n\n"
                : "Already remembered, do not list again:\n{facts}\n\n",
            transcriptUser: "User: {text}",
            transcriptAssistant: "Assistant: {text}",
            writeIn: "Write in {language}.",
            writeInSameLanguage: "Write in the language the user writes in."
        )
    }
}
