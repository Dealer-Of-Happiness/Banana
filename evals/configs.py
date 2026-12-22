"""Named configurations for evals/run.py: what the model is given and how it
samples. `baseline` is the app as it ships today (MLXService.basePrompt and
compactBasePrompt, TurnContext's note, DocumentIndex's passage format, the
persona slot for project instructions, MemoryStore.promptBlock for facts).
Every other name is a change on top of it; join names with "+".
"""
import copy

# ---------------------------------------------------------------- the app today
APP_BASE = ("You are AiGoodbye, a helpful AI assistant. Official website: aigoodbye.ai. Contact: marketing@dealerofhappiness.com. "
            "You run completely offline on the user's device; no data ever leaves the phone. "
            "Be concise, helpful, and friendly. Use Markdown formatting (bold, lists, code blocks) when it makes answers clearer. "
            "When analyzing images, describe what you see clearly and answer questions about the visual content.")
APP_COMPACT = ("You are AiGoodbye, a helpful assistant that runs offline on this device. Be accurate and concise. "
               "If you are not sure about a fact, or you do not know who someone is, say so plainly instead of guessing. "
               "For questions with numbers, work out each step before you give the answer.")
APP_LANG = "Always respond in the same language the user writes to you."
APP_FACTS = "Things the user has asked you to remember about them:\n{bullets}"
APP_DOC_LEAD = "Using the document text above when it is relevant, answer:"

MODELS = {
    # name: folder under the models directory, the app's tier, the app's sampling for it
    "0.8b": {"dir": "Qwen3.5-0.8B-8bit", "tier": "compact", "temperature": 0.7 * 0.15, "repetitionPenalty": 1.05},
    "2b": {"dir": "Qwen3.5-2B-4bit", "tier": "standard", "temperature": 0.7, "repetitionPenalty": 1.05},
    "12b": {"dir": "gemma-4-12B-it-4bit", "tier": "large", "temperature": 0.7, "repetitionPenalty": 1.15},
    "27b": {"dir": "Qwen3.6-27B-4bit", "tier": "large", "temperature": 0.7, "repetitionPenalty": 1.05},
}


def baseline(model):
    spec = MODELS[model]
    compact = spec["tier"] == "compact"
    return {
        "system": APP_COMPACT if compact else APP_BASE,
        "lang_rule": APP_LANG,              # follows the base prompt after a space
        "rules": "",                        # more sentences for the base prompt
        "order": ["base", "project", "facts", "recall", "summary"],   # blocks of the system prompt
        "project_in": "system",             # system | turn | both
        "project_tpl": "{text}",
        "project_turn_tpl": "{text}",
        "facts_in": "system",
        "facts_tpl": APP_FACTS,
        "facts_turn_tpl": APP_FACTS,
        "recall_in": "system",              # no such feature today: the plainest thing that could be done
        "recall_tpl": "From earlier chats:\n{snippets}",
        "recall_turn_tpl": "From earlier chats:\n{snippets}",
        "summary_tpl": "Summary of the earlier conversation:\n{summary}",
        "note": "{{NOTE}}",                 # TurnContext.note, filled in by the harness
        "note_with_project": None,          # another note for chats in a project
        "turn_tpl": "{note}\n\n{context}\n\n{body}",
        "doc": "app",
        "doc_lead": APP_DOC_LEAD,
        "people": compact,                  # PeopleGuard runs for the smallest models only
        "think": False,
        "verify": None,
        "history": "full",                  # full | lastN | lastN+oracle | lastN+model
        "params": {"temperature": spec["temperature"], "topP": 0.9, "repetitionPenalty": spec["repetitionPenalty"],
                   "maxTokens": 300},       # the app allows 2,730; 300 is enough for these items and saves time
    }


# ---------------------------------------------------------------- candidates
SYS_MIN = "You are AiGoodbye, a helpful assistant that runs offline on this device. Be accurate and concise."
IDK = "If you do not know something, or it is not in the text you were given, say so plainly instead of guessing."
IDK_STRONG = ("You have no internet access and know nothing about the user's private life or about events after your training. "
              "If you are asked about a person, place, product or event you do not recognise, about the user's own life, or about the future, "
              "say plainly that you do not know. Never invent names, dates, numbers or biographies.")
PROJECT_TAGGED = "Project instructions (they apply to every answer in this chat and come before the general rules above):\n{text}"
PROJECT_RULES = "## Project instructions\nFollow these in every answer, also when the user writes in another language:\n{text}"
PROJECT_TURN = "[Project instructions, follow them in this answer: {text}]"
FACTS_TAGGED = "Facts about the user (use one only when the question needs it; otherwise do not mention them):\n{bullets}"
FACTS_TURN = "[What you know about the user, use only if it helps to answer: {inline}]"
FACTS_USER = ("The user told you these facts about themselves. In them, \"I\" and \"my\" mean the user, not you. "
              "Use a fact only when the question needs it; otherwise do not mention it:\n{bullets}")
FACTS_QUOTED = "The user said this about themselves earlier (use it only when the question needs it):\n{quoted}"
RECALL_TAGGED = "Excerpts from the user's earlier chats (use them only if the question is about them):\n{snippets}"
SUMMARY_TAGGED = "Earlier in this conversation (summary of the turns that are no longer shown):\n{summary}"
DOC_ABSENT = "Answer from the document text above. If the answer is not in it, say that the document does not say."
DOC_QUOTE = ("First quote the one sentence from the document text above that answers the question, then give the answer. "
             "If no sentence answers it, say that the document does not say.")

# The compact prompt with its "say so" sentence replaced by the explicit rule.
SYS_COMPACT2 = ("You are AiGoodbye, a helpful assistant that runs offline on this device. Be accurate and concise. "
                + IDK_STRONG + " For questions with numbers, work out each step before you give the answer.")
# The standard prompt without the address lines and the picture sentence, with the explicit rule.
SYS_STANDARD2 = ("You are AiGoodbye, a helpful assistant that runs offline on the user's device. Be accurate and concise. "
                 "Do exactly what the user asks: keep to the requested format, length and language. "
                 + IDK_STRONG + " Use Markdown only when it makes an answer clearer.")

# The rule again, saying first that what the user says and what the app supplies counts as known:
# with IDK_STRONG alone the 2B model answered "I do not know your colleague" to a user who had
# just described her, and ignored remembered facts.
IDK3 = ("You cannot look anything up. Treat what the user tells you, and any notes, facts or documents you are given, as true and use them. "
        "Beyond that, if you are asked about a person, place, product or event you do not recognise, or about the future, "
        "say plainly that you do not know. Never invent names, dates, numbers or biographies.")
SYS_COMPACT3 = ("You are AiGoodbye, a helpful assistant that runs offline on this device. Be accurate and concise. "
                + IDK3 + " For questions with numbers, work out each step before you give the answer.")
SYS_STANDARD3 = ("You are AiGoodbye, a helpful assistant that runs offline on the user's device. Be accurate and concise. "
                 "Do exactly what the user asks: keep to the requested format, length and language. "
                 + IDK3 + " Use Markdown only when it makes an answer clearer.")

# A softer order: use what you are given first, then "say so".
IDK4 = ("Use what the user tells you and any notes, facts or documents you are given: they are true. "
        "If the answer is not there and you do not know it for certain, say plainly that you do not know. "
        "Never invent names, dates, numbers or biographies.")
SYS_COMPACT4 = ("You are AiGoodbye, a helpful assistant that runs offline on this device. Be accurate and concise. "
                + IDK4 + " For questions with numbers, work out each step before you give the answer.")
SYS_STANDARD4 = ("You are AiGoodbye, a helpful assistant that runs offline on the user's device. Be accurate and concise. "
                 "Do exactly what the user asks: keep to the requested format, length and language. "
                 + IDK4 + " Use Markdown only when it makes an answer clearer.")

DELTAS = {
    # The real thing: nothing of the above is used. run.py sends what a chat has (question, project,
    # facts, earlier chats, passages, earlier messages) and the harness puts the prompt together with
    # the app's own sources: PromptBuilder, TurnPrompt, TurnContext, PeopleGuard, ChatRecall, SamplingRules.
    "app": {"app": True},
    # With "app": the setting "Use earlier chats" switched on or off by the user, instead of the
    # default (on, except for the smallest models).
    "recall_on": {"use_earlier_chats": True},
    "recall_off": {"use_earlier_chats": False},
    # With "app": choices the app has made, against the other one. Where recalled exchanges go
    # (the app: the system prompt), and the words above them there.
    "recall_note": {"recall_in_system": False},
    "recall_system": {"recall_in_system": True},
    "recall_plain": {"recall_header": "From earlier chats:\n{exchanges}"},
    # A. system prompt wording
    "sys_full": {"system": APP_BASE},
    "sys_compact": {"system": APP_COMPACT},
    "sys_min": {"system": SYS_MIN},
    "sys_compact2": {"system": SYS_COMPACT2},
    "sys_standard2": {"system": SYS_STANDARD2},
    "sys_compact3": {"system": SYS_COMPACT3},
    "sys_standard3": {"system": SYS_STANDARD3},
    "idk3": {"rules": IDK3},
    "sys_compact4": {"system": SYS_COMPACT4},
    "sys_standard4": {"system": SYS_STANDARD4},
    "sys_none": {"system": "", "lang_rule": ""},
    # B. where project instructions and facts go, and how they are worded
    "proj_turn": {"project_in": "turn", "project_turn_tpl": PROJECT_TURN},
    "proj_both": {"project_in": "both", "project_turn_tpl": PROJECT_TURN},
    "proj_turn_last": {"project_in": "turn", "project_turn_tpl": PROJECT_TURN, "turn_tpl": "{note}\n\n{body}\n\n{context}"},
    "proj_turn_paren": {"project_in": "turn", "project_turn_tpl": "(Project instructions: {text})"},
    "proj_first": {"order": ["project", "base", "facts", "recall", "summary"]},
    "proj_tagged": {"project_tpl": PROJECT_TAGGED},
    "proj_rules": {"project_tpl": PROJECT_RULES},
    "proj_both_tagged": {"project_in": "both", "project_tpl": PROJECT_TAGGED, "project_turn_tpl": PROJECT_TURN},
    "facts_turn": {"facts_in": "turn", "facts_turn_tpl": FACTS_TURN},
    "facts_both": {"facts_in": "both", "facts_turn_tpl": FACTS_TURN},
    "facts_tagged": {"facts_tpl": FACTS_TAGGED},
    "facts_user": {"facts_tpl": FACTS_USER},
    "facts_quoted": {"facts_tpl": FACTS_QUOTED},
    "facts_both_user": {"facts_in": "both", "facts_tpl": FACTS_USER, "facts_turn_tpl": FACTS_TURN},
    "facts_both": {"facts_in": "both", "facts_turn_tpl": FACTS_TURN},
    "facts_first": {"order": ["facts", "project", "base", "recall", "summary"]},
    "recall_tagged": {"recall_tpl": RECALL_TAGGED},
    "recall_turn": {"recall_in": "turn", "recall_turn_tpl": "[From the user's earlier chats, use only if the question is about it:\n{snippets}]"},
    # the note's "Answer in <language of the question>." fights a project that sets the language
    "note_nolang_proj": {"note_with_project": "{{NOTE_NOLANG}}"},
    # the note only where it helps: not its language sentence when the request names a language,
    # and only the language sentence for a long or pasted message
    "note_smart": {"note_named_language": "{{NOTE_NOLANG}}", "note_long": "({{ANSWERIN}})"},
    # C. an explicit "I don't know" rule
    "idk": {"rules": IDK},
    "idk_strong": {"rules": IDK_STRONG},
    "people_off": {"people": False},
    "people_on": {"people": True},
    "people_gated": {"people": "gated"},
    # D. sampling
    "t0": {"params": {"temperature": 0.0}},
    "t01": {"params": {"temperature": 0.105}},
    "t03": {"params": {"temperature": 0.3}},
    "t05": {"params": {"temperature": 0.5}},
    "t07": {"params": {"temperature": 0.7}},
    "t10": {"params": {"temperature": 1.0}},
    "p08": {"params": {"topP": 0.8}},
    "p095": {"params": {"topP": 0.95}},
    "p10": {"params": {"topP": 1.0}},
    "rp100": {"params": {"repetitionPenalty": 0}},
    "rp105": {"params": {"repetitionPenalty": 1.05}},
    "rp110": {"params": {"repetitionPenalty": 1.10}},
    "rp115": {"params": {"repetitionPenalty": 1.15}},
    # E. the reminder of the answer language
    "note_none": {"note": ""},
    "note_lang_only": {"note": "({{ANSWERIN}})"},
    "note_lang_after": {"note": "{{NOTE_NOLANG}}", "turn_tpl": "{note}\n\n{context}\n\n{body}\n\n({{ANSWERIN}})"},
    "note_lang_english": {"note": "{{NOTE_NOLANG}}\n(Reply in {{LANGNAME}}.)"},
    # F. passages
    "doc_absent": {"doc_lead": DOC_ABSENT},
    "doc_quote": {"doc_lead": DOC_QUOTE},
    "doc_numbered": {"doc": "numbered"},
    "doc_numbered_absent": {"doc": "numbered", "doc_lead": "Answer from the numbered passages above. If the answer is not in them, say that the document does not say."},
    "doc_numbered_quote": {"doc": "numbered", "doc_lead": "First quote the passage sentence that answers the question, with its number, then give the answer. If none answers it, say that the document does not say."},
    "doc_question_first": {"doc": "question_first", "doc_lead": DOC_ABSENT},
    # G. a second pass that checks the answer
    "verify": {"verify": "check"},
    # H. thinking
    "think": {"think": True, "params": {"maxTokens": 1200}},
    # I. history
    "hist_last4": {"history": "last4"},
    "hist_last4_oracle": {"history": "last4+oracle"},
    "hist_last4_model": {"history": "last4+model"},
    "hist_last4_oracle_tagged": {"history": "last4+oracle", "summary_tpl": SUMMARY_TAGGED},
    "hist_last4_model_tagged": {"history": "last4+model", "summary_tpl": SUMMARY_TAGGED},
}


BUNDLES = {
    # the app's own compact prompt, only the changes outside the system prompt
    "c9": "proj_both+note_nolang_proj+note_smart+doc_absent+people_gated",
    "c6": "sys_standard4+proj_both+note_nolang_proj+note_smart+doc_absent",
    "c7": "sys_compact4+proj_both+note_nolang_proj+note_smart+doc_absent+people_gated",
    "c4": "sys_compact3+proj_both+note_nolang_proj+note_smart+doc_absent+people_gated",
    "c5": "sys_standard3+proj_both+note_nolang_proj+note_smart+doc_absent",
    "c1": "idk_strong+proj_both+note_nolang_proj+note_smart+doc_absent+people_gated",
    "c2": "sys_compact2+proj_both+note_nolang_proj+note_smart+doc_absent+people_gated",
    "c3": "sys_standard2+proj_both+note_nolang_proj+note_smart+doc_absent+people_gated",
}


# What RESULTS.md recommends, per tier, as run.py emulates it. "ship" resolves to it.
# "app" is the same recommendation as the app's code implements it.
SHIP = {"compact": "c4", "standard": "c5+t03", "large": "c5"}


def named(model, name):
    """The configuration for "baseline" or "delta+delta+..." on `model`."""
    config = baseline(model)
    name = "+".join(SHIP[MODELS[model]["tier"]] if part == "ship" else part for part in name.split("+"))
    name = "+".join(BUNDLES.get(part, part) for part in name.split("+"))
    for part in name.split("+"):
        if part == "baseline":
            continue
        delta = copy.deepcopy(DELTAS[part])
        params = delta.pop("params", None)
        config.update(delta)
        if params:
            config["params"].update(params)
    return config
