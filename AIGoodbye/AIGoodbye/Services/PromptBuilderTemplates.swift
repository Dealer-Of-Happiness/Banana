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

    /// `prompt` for a chat with Online lookup switched on (off, it is
    /// unchanged, and is the wording that was measured). The model itself
    /// can never look anything up; with the switch on the app does it for
    /// the user and puts the text in the message. "You cannot look
    /// anything up" was then no longer the whole truth, and a model told
    /// so may say of a page it has just been given that it cannot open it.
    static func opening(_ prompt: String, onlineLookup: Bool) -> String {
        guard onlineLookup else { return prompt }
        return prompt.replacingOccurrences(of: offlineSentence, with: onlineSentence)
    }

    static let offlineSentence = "You cannot look anything up."
    static let onlineSentence =
        "You cannot look anything up yourself. When the app has looked something up for the user, the text is in the message, and you answer from it."

    /// The system prompt of the side request that summarises older turns.
    static let summarizer = "You write short, faithful notes. Use only what the conversation says."
}

/// The list of a project's files in the system prompt: its wording and
/// what stands for a file in it. Whether it is sent at all is the shipped
/// template's `projectDocuments` (see `PromptTemplates.english`), decided
/// by the measurement in `evals/RESULTS.md` ("Projects with documents").
nonisolated enum ProjectFileList {

    /// {documents} is a line for each file: its name and how it begins.
    ///
    /// The second half of the bracket is for the larger models. With the
    /// list as it was ("... is given with the question):") the 12B model
    /// took a project with files for all it was allowed to know: "What is
    /// the capital of Portugal?" in such a project came back as "I do not
    /// know the capital of Portugal, it was not provided in my notes or
    /// files" (`evals/RESULTS.md`, "Context discipline": 9 of 16
    /// unrelated requests answered properly, 16 of 16 with this wording).
    static let template =
        "Files in this project (the part of a file that fits a question is given with the question; "
        + "a question about anything else you answer from what you know):\n{documents}"

    /// How a file begins, for its line in the list: its first lines of
    /// text as one line, without the page marks of a PDF, cut at a word.
    static func opening(of text: String, characters: Int = 160) -> String {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("[Page ") }
        var result = ""
        for line in lines {
            let next = result.isEmpty ? line : result + " " + line
            if next.count > characters {
                if result.isEmpty {
                    let cut = String(line.prefix(characters))
                    result = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? cut
                }
                break
            }
            result = next
        }
        return result
    }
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
    /// What the user said in that part, word for word, and one of the
    /// statements. {statements} {statement}
    var said: String
    var saidLine: String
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
    /// In front of a request for a text of the model's own ("Describe
    /// ...", "Write a poem ...", `TurnContext.asksForNewText`) in a
    /// project's chat, when the request is not about any of the facts
    /// the chat has. "" for none.
    var newTextNote: String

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

    /// The shipped `newTextNote`. It does not name what to leave out:
    /// a line that said "leave the user's notes, files and remembered
    /// facts out of it" was followed less often than this one (2B, 46
    /// requests in a project: 45 against 46 without a leak), and outside
    /// a project it brought the facts in.
    static let newText = "[This asks for a new text. Write it from your own imagination.]"

    /// The same for the smallest models, which took a description of a
    /// place for a question about a place they do not recognise ("I
    /// cannot describe a specific location like Lindau because I do not
    /// recognize it as a real place", and then the same for every
    /// request after it). 0.8B, 60 requests in a project: 48 answered
    /// properly with the line above, 57 with this one.
    static let newTextCompact =
        "[This asks for a new text. Make it up yourself and write it; do not answer that you do not know.]"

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
        case .traditionalChinese: return ("使用者", "助理")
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
            // The project's files, each with how it begins. The passages
            // of a file come with the question they fit
            // (`DocumentIndex.context`); without this list a model did
            // not know that there were files at all ("Which files are in
            // this project?": "There are no files"). Measured on a
            // project with two files and three notes, 27 questions, three
            // seeds (`evals/RESULTS.md`, "Projects with documents"):
            // answers right 67% without a list, 78% with the names and
            // 78% with names and openings on the 0.8B; 74%, 81% and 84%
            // on the 2B.
            projectDocuments: ProjectFileList.template,
            // `MemoryStore.promptHeader`, unchanged: every rewording was
            // neutral or worse ("B. Memory items").
            pinnedHeader: MemoryStore.promptHeader,
            projectPinnedHeader: "Things the user has asked you to remember for this project:",
            pinnedLine: "- {fact}",
            // In the system prompt, last: with it the fact from the start
            // of a long chat was found 88% (0.8B) and 100% (2B) of the
            // time, without it never ("I. History length").
            summary: "Summary of the earlier conversation:\n{summary}",
            // The user's own sentences from the turns the summary stands
            // for (`ChatContextStore.statements`), after the summary: on a
            // chat of 43 turns the facts of turns 2 to 6 were answered at
            // turn 40 far more often with them than with the summary
            // alone (`evals/RESULTS.md`, "Long chats").
            said: "Earlier in this conversation the user said:\n{statements}",
            saidLine: "- {statement}",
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
            // Measured on 76 turns in and outside a project with notes,
            // files and seven remembered facts (`evals/RESULTS.md`,
            // "Context discipline").
            newTextNote: tier == .compact ? PromptTemplate.newTextCompact : PromptTemplate.newText,
            // What the user stated, not what was asked. The request
            // before it ("Summarise the conversation below in at most six
            // short bullet points. Keep every name, number, date and
            // decision the user stated.") was measured on one summary of
            // a short chat. On a chat of 43 turns, rewritten five times
            // (`evals/RESULTS.md`, "Long chats"), both models filled the
            // words they had with a list of the questions asked ("User
            // requests a pancake recipe") and by the third rewriting had
            // dropped the sister's name the user gave in turn 3.
            summarize: """
                Note what the user said about themselves and their plans in the conversation below, in at most six short \
                bullet points: every name, number, date and decision the user stated. Leave out questions the user only \
                asked and what the assistant answered. Do not add anything. At most {words} words. {languageRule}

                {previous}{transcript}
                """,
            // What the notes so far say and the new ones do not is kept
            // by the app (`ChatContextStore.keepingFacts`), so the model
            // need not write them out again.
            summarizePrevious: "Notes so far (they still matter):\n{summary}\n\n",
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
