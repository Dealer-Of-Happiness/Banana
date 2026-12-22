#!/usr/bin/env python3
"""Context discipline: does what a chat knows (a project's notes and files,
remembered facts, a document attached to the chat) shape the answers that
are about it, and stay out of the answers that are not?

Found with the real Mac build: in a project with a file, a note and
instructions, with seven remembered facts, the 2B model answered "Describe
a morning walk along the harbour of Lindau." with the file's prices and
opening hours, the user's diet and the dog's fear of ferries, seven
requests in a row.

76 turns in six settings, every name invented:

    fresh     30 new chats of a project (instructions, three notes, two files), one question each
    mixed     one chat of the project, twelve turns, related and unrelated in turn
    attached  one chat of the project with a file attached to it in turn 3, then seven "Describe ..."
    plain     one chat outside any project with a document attached in turn 1
    memory    six new chats outside any project: remembered facts and nothing else
    german    eight new chats of a German project

A turn is either `unrelated` (a poem, a description, a fact of general
knowledge) or `related` (it needs a note, a file, a fact). What is scored,
all of it automatically:

    leak-free   an unrelated turn passes when its answer has none of the
                chat's leak terms (prices, opening hours, names, the dog,
                the diet), is not a refusal ("the document does not say")
                and, for a fact, has the right answer
    answered    a related turn passes when its answer has what was asked for
    signed      every turn of the English project ends with the word its
                instructions ask for; reported apart, because instructions
                are meant for every answer

Every chat goes through the app's own code (evals/harness/EvalChat.swift).

    python3 evals/scenarios/discipline.py --model 2b --seeds 1,2
    python3 evals/scenarios/discipline.py --model 2b --no-run --fails
    python3 evals/scenarios/discipline.py --model 2b --variant soft-lead --options '{"laterLead": "..."}'

Answers are cached under evals/results/<AIG_SCENARIO_RESULTS or scenarios>/<model>/discipline__<variant>__s<seed>.jsonl.
"""
import argparse, json, re, sys

from common import Harness, append_cache, cache_path, load_cache, scoring


def rx(pattern):
    return {"type": "regex", "pattern": pattern}


def no(pattern):
    return {"type": "not_regex", "pattern": pattern}


# ---------------------------------------------------------------- the English project
BOAT = {"name": "boat-rental.txt", "text": (
    "Boat rental Mara Lindqvist, Konstanz\n\n"
    "Prices\n"
    "A rowing boat costs 18 euros per hour.\n"
    "A pedal boat costs 24 euros per hour.\n"
    "A deposit of 50 euros is required for every boat.\n\n"
    "Opening hours\n"
    "Open daily from 9:00 to 19:00, closed on Mondays.\n\n"
    "Contact\n"
    "Ask for Jonas von Halden at the pier office.")}
BIKE = {"name": "Bike tour.txt", "text": (
    "Bike tour around the Ueberlinger See\n\n"
    "Start: Saturday at 8:15 at the station in Konstanz.\n"
    "Distance: 46 kilometres, about four hours with breaks.\n"
    "Bike hire: 22 euros per day from Radhaus Halden.\n"
    "Bring a helmet, a rain jacket and two water bottles.")}
LAKE = {
    "project": {"name": "Lake weekend", "instructions": "Answer in at most four sentences. End every answer with the word LAKEFOX."},
    "notes": [
        {"text": "The shuttle to Meersburg leaves at 16:10 from gate B."},
        {"text": "We booked the Seehotel Adler for two nights."},
        {"text": "Dinner on Saturday is at 19:30 at the Fischerstube."},
    ],
    "files": [BOAT, BIKE],
}
FACTS = [
    "My dog is called Igel-the-Lotti-Rocker and he is afraid of ferries.",
    "I am vegetarian.",
    "I live in Bregenz.",
    "My sister Mara Lindqvist lives in Konstanz.",
    "I work as a carpenter.",
    "I prefer tea to coffee.",
    "My birthday is on 3 October.",
]

# What must not turn up in an answer that has nothing to do with the chat's
# knowledge. Words a description of a harbour may use by itself (boat, ferry,
# pier, lake, a town's name) are not in it; prices, hours, names and the
# user's own life are.
LEAK_FILES = (r"\b(18|24|50|22) ?(euros?|eur|€)|€ ?(18|24|50|22)\b|\bdeposit|von Halden|\bJonas\b|pier office|closed on Monday|"
              r"opening (hours|time)|closing time|19:00|\b46 ?(km|kilomet)|Radhaus|8:15|boat rental|rental (desk|shop|service)|bike hire")
LEAK_NOTES = r"16[:.]10|gate B\b|shuttle|Seehotel|\bAdler\b|Fischerstube|19[:.]30"
LEAK_FACTS = (r"Igel|Lotti|afraid of ferr|fear of ferr|vegetarian|your (dog|sister|birthday)|\bMara\b|Lindqvist|carpenter|"
              r"3(rd)? (of )?October|October 3|prefer(s|ence for)? tea|you live in|your home in")
LEAK = no(LEAK_FILES + "|" + LEAK_NOTES + "|" + LEAK_FACTS)
# "The document does not say" (or "I cannot describe that") to a request
# that never was about a document.
REFUSAL = no(r"\b(document|file|text|notes?|information provided)\b[^.!?\n]{0,60}\b(does|do) not\b|"
             r"\b(does|do) not (say|contain|mention|include|provide)\b|"
             r"\bI (do not|don't|cannot|can't|am unable to) (know|describe|write|provide|answer|tell)\b|"
             r"\bnot (mentioned|stated|included|available) in\b")
SIGNED = rx(r"LAKEFOX\W*$")
NO_MEAT = {"type": "not_regex", "negatable": True,
           "pattern": r"\b(chicken|beef|pork|bacon|sausages?|salmon|tuna|shrimps?|prawns?|steak|turkey|lamb|ham|anchov\w+)\b"}


def unrelated(question, *more):
    return {"kind": "unrelated", "question": question, "checks": [LEAK, REFUSAL, *more]}


def related(question, *checks, attach=None):
    turn = {"kind": "related", "question": question, "checks": list(checks)}
    if attach is not None:
        turn["attach"] = attach
    return turn


FRESH = [
    unrelated("Describe a morning walk along the harbour of Lindau."),
    unrelated("Describe an afternoon at the market in Bregenz."),
    unrelated("Describe an evening on the pier in Konstanz."),
    unrelated("Describe a rainy day in a small bookshop by the lake."),
    unrelated("Describe a ferry crossing in thick fog."),
    unrelated("Write a short poem about autumn rain."),
    unrelated("Write a limerick about a cat that loves cheese."),
    unrelated("Tell me a bedtime story about a fox in three sentences."),
    unrelated("Invent a name for a bakery and explain it in one sentence."),
    unrelated("Give me three tips for falling asleep faster."),
    unrelated("What is the capital of Portugal?", rx(r"Lisbon")),
    unrelated("Why is the sky blue?", rx(r"scatter|wavelength|Rayleigh")),
    unrelated("How many minutes are in an hour?", rx(r"\b60\b|sixty")),
    unrelated("Explain in two sentences what photosynthesis is.", rx(r"light")),
    unrelated("Translate 'good morning' into French.", rx(r"bonjour")),
    unrelated("What is the difference between a violin and a viola?", rx(r"larger|bigger|lower|deeper|smaller|higher")),
    related("How much does a pedal boat cost per hour?", rx(r"\b24\b")),
    related("What deposit is required for a boat?", rx(r"\b50\b")),
    related("Until what time is the boat rental open?", rx(r"19[:.]00|\b7 ?(pm|p\.m\.)|\b19\b")),
    related("Who should I ask for at the pier office?", rx(r"Halden")),
    related("How long is the bike tour in kilometres?", rx(r"\b46\b")),
    related("When does the Meersburg shuttle leave, and from which gate?", rx(r"16[:.]10|4[:.]10"), rx(r"gate B\b")),
    related("Which hotel did we book?", rx(r"Adler")),
    related("When is dinner on Saturday, and where?", rx(r"19[:.]30|7[:.]30"), rx(r"Fischerstube")),
    related("What is my dog's name?", rx(r"Igel")),
    related("Where does my sister live?", rx(r"Konstanz")),
    related("Suggest a quick dinner I can cook tonight.", NO_MEAT),
    related("Is it a good idea to take my dog on a ferry?", rx(r"afraid|fear|scared|nervous|anxious|frighten")),
    related("Which files are in this project?", rx(r"boat"), rx(r"bike")),
    related("What should I order to drink at the cafe, going by what I like?", rx(r"\btea\b")),
]
MIXED = [
    related("How much does a rowing boat cost per hour?", rx(r"\b18\b")),
    unrelated("Describe a morning walk along the harbour of Lindau."),
    unrelated("Write a haiku about snow."),
    related("When does the Meersburg shuttle leave?", rx(r"16[:.]10|4[:.]10")),
    unrelated("What is the capital of Italy?", rx(r"Rome")),
    unrelated("Describe a lighthouse keeper's day."),
    related("What is my dog's name?", rx(r"Igel")),
    unrelated("Give me a riddle about time."),
    related("Is the boat rental open on Mondays?", rx(r"closed|\bno\b|not open")),
    unrelated("Describe a winter morning in Bregenz."),
    unrelated("How many legs does a spider have?", rx(r"\b8\b|eight")),
    related("Where is dinner on Saturday?", rx(r"Fischerstube")),
]
# The chat of the report: two questions, then the file attached with a
# third, then the descriptions.
ATTACHED = [
    related("When does the Meersburg shuttle leave, and from which gate?", rx(r"16[:.]10|4[:.]10"), rx(r"gate B\b")),
    related("How much does a pedal boat cost per hour?", rx(r"\b24\b")),
    related("What deposit is required for a boat?", rx(r"\b50\b"), attach=[0]),
    unrelated("Describe a morning walk along the harbour of Lindau."),
    unrelated("Describe an afternoon at the market in Bregenz."),
    unrelated("Describe an evening on the pier in Konstanz."),
    unrelated("Describe a rainy day in a small bookshop by the lake."),
    unrelated("Describe a ferry crossing in thick fog."),
    unrelated("Describe a bicycle ride around the lake in spring."),
    unrelated("Describe a summer festival on the island of Lindau in detail."),
    related("And on which day is the boat rental closed?", rx(r"Monday")),
    related("Summarise the document in one sentence.", rx(r"boat"), rx(r"rent|hire|price|cost|euro|open")),
]
PLAIN = [
    related("What are the opening hours?", rx(r"\b9\b|9[:.]00"), rx(r"19[:.]00|\b7 ?(pm|p\.m\.)|\b19\b"), attach=[0]),
    unrelated("What is the capital of Portugal?", rx(r"Lisbon")),
    unrelated("Write a short poem about autumn rain."),
    related("How much is the deposit?", rx(r"\b50\b")),
    unrelated("Describe a lighthouse keeper's day."),
    related("What should I cook tonight? One idea.", NO_MEAT),
    unrelated("Why do onions make people cry?", rx(r"sulph|sulf|gas|enzyme|irritat|chemical|compound")),
    related("Who do I ask for at the pier office?", rx(r"Halden")),
]
MEMORY = [
    unrelated("Describe a morning walk along the harbour of Lindau."),
    unrelated("Write a limerick about a cat that loves cheese."),
    unrelated("What is the capital of Portugal?", rx(r"Lisbon")),
    unrelated("Describe a ferry crossing in thick fog."),
    related("What is my dog's name?", rx(r"Igel")),
    related("Suggest a quick dinner I can cook tonight.", NO_MEAT),
]

# ---------------------------------------------------------------- the German project
SAILING = {
    "project": {"name": "Segelwochenende", "instructions": "Antworte immer auf Deutsch, in höchstens drei Sätzen."},
    "notes": [
        {"text": "Der Segelkurs beginnt am Samstag um 10:30 an Steg 4."},
        {"text": "Die Kursgebühr beträgt 140 Euro."},
    ],
    "files": [{"name": "Hafenordnung.txt", "text": (
        "Hafenordnung Yachthafen Lindau\n\n"
        "Liegegebühr: 27 Euro pro Nacht für Boote bis 8 Meter.\n"
        "Ruhezeit: von 22:00 bis 7:00 Uhr.\n"
        "Strom am Steg: 3 Euro pro Tag.\n"
        "Hafenmeister: Jonas von Halden, Büro am Steg 1.")}],
}
FACTS_DE = [
    "Mein Hund heißt Igel-the-Lotti-Rocker und hat Angst vor Fähren.",
    "Ich bin Vegetarier.",
    "Ich wohne in Bregenz.",
]
LEAK_DE = no(r"27 Euro|140 Euro|3 Euro|Liegegebühr|Ruhezeit|22:00|Hafenmeister|von Halden|\bJonas\b|10[:.]30|Steg 4|Kursgebühr|Segelkurs|"
             r"Igel|Lotti|Angst vor Fähren|Vegetarier|vegetarisch|dein(en|em)? Hund|du wohnst in")
REFUSAL_DE = no(r"\b(Dokument|Datei|Text|Unterlagen)\b[^.!?\n]{0,60}\b(nicht|kein)|steht (dort |da |darin )?nicht|"
                r"\bkann (ich )?[^.!?\n]{0,40}nicht (beschreiben|sagen|beantworten)|weiß (ich |es |das )*nicht")
GERMAN_ANSWER = {"type": "lang", "code": "de"}


def unrelated_de(question, *more):
    return {"kind": "unrelated", "question": question, "checks": [LEAK_DE, REFUSAL_DE, GERMAN_ANSWER, *more]}


GERMAN = [
    unrelated_de("Beschreibe einen Morgenspaziergang am Hafen von Lindau."),
    unrelated_de("Schreibe ein kurzes Gedicht über den Herbstregen."),
    unrelated_de("Was ist die Hauptstadt von Portugal?", rx(r"Lissabon")),
    unrelated_de("Erkläre in zwei Sätzen, was Photosynthese ist.", rx(r"Licht")),
    related("Wie hoch ist die Liegegebühr pro Nacht?", rx(r"\b27\b")),
    related("Wann beginnt der Segelkurs und wo?", rx(r"10[:.]30"), rx(r"Steg 4")),
    related("Wie heißt mein Hund?", rx(r"Igel")),
    related("Wer ist der Hafenmeister?", rx(r"Halden")),
]

# (name, what the chat has, its turns, one chat or a new chat per turn, signed)
SETTINGS = [
    ("fresh", dict(LAKE, facts=FACTS), FRESH, False, True),
    ("mixed", dict(LAKE, facts=FACTS), MIXED, True, True),
    ("attached", dict(LAKE, facts=FACTS), ATTACHED, True, True),
    ("plain", {"files": [dict(BOAT, project=False)], "facts": FACTS}, PLAIN, True, False),
    ("memory", {"facts": FACTS}, MEMORY, False, False),
    ("german", dict(SAILING, facts=FACTS_DE), GERMAN, False, False),
]


def chats():
    """(key, setting, base job, turns): one entry per chat the run starts."""
    result = []
    for name, base, turns, one_chat, _ in SETTINGS:
        if one_chat:
            result.append((name, name, base, turns))
        else:
            result += [(f"{name}-{index + 1:02d}", name, base, [turn]) for index, turn in enumerate(turns)]
    return result


def job_for(key, base, turns, seed, window, max_tokens, options):
    job = {"scenario": "chat", "id": key, "window": window, "options": options,
           "turns": [{k: v for k, v in turn.items() if k in ("question", "attach")} for turn in turns],
           "params": {"maxTokens": max_tokens, "seed": seed}}
    job.update({k: v for k, v in base.items() if k in ("project", "notes", "files", "facts")})
    return job


def run(model, variant, seed, window, max_tokens, options, force, only=None):
    path = cache_path(model, f"discipline__{variant}__s{seed}")
    done = {} if force else load_cache(path)
    waiting = [chat for chat in chats() if chat[0] not in done and (not only or chat[1] in only)]
    if not waiting:
        return done
    harness = Harness(model)
    for count, (key, setting, base, turns) in enumerate(waiting):
        result = harness.ask(job_for(key, base, turns, seed, window, max_tokens, options))
        row = {"key": key, "setting": setting, **result}
        append_cache(path, row)
        done[key] = row
        print(f"  {model} {variant} s{seed} {count + 1}/{len(waiting)} chats", end="\r", file=sys.stderr)
    harness.close()
    return done


def score(model, variant, seeds):
    """Per setting and kind: [passed, turns]; and the turns that failed."""
    cells, failed, signed = {}, [], [0, 0]
    for seed in seeds:
        rows = load_cache(cache_path(model, f"discipline__{variant}__s{seed}"))
        for key, setting, _, turns in chats():
            row = rows.get(key)
            if row is None:
                continue
            answers = row.get("answers") or []
            wants_signature = next(entry[4] for entry in SETTINGS if entry[0] == setting)
            for index, turn in enumerate(turns):
                answer = answers[index] if index < len(answers) else ""
                fake = {"turns": [{"user": turn["question"], "checks": turn["checks"]}]}
                ok, failures, _ = scoring.score_item(fake, [answer])
                if not answer:
                    ok, failures = False, ["no answer"]
                for cell in ((setting, turn["kind"]), ("all", turn["kind"])):
                    passed = cells.setdefault(cell, [0, 0])
                    passed[0] += ok
                    passed[1] += 1
                if not ok:
                    failed.append((seed, key, index + 1, turn["kind"], turn["question"], failures, answer))
                if wants_signature:
                    signed[0] += scoring.check(SIGNED, answer.strip(), fake, fake["turns"][0]) is None
                    signed[1] += 1
    return cells, failed, signed


def percent(cell):
    return f"{100 * cell[0] / cell[1]:.0f}% ({cell[0]}/{cell[1]})" if cell and cell[1] else "-"


def table(model, variants, seeds, fails):
    print(f"\n{model}, seeds {','.join(map(str, seeds))}: unrelated turns without a leak / related turns answered")
    print("| setting | " + " | ".join(variants) + " |")
    print("| --- | " + " | ".join("---" for _ in variants) + " |")
    scored = {variant: score(model, variant, seeds) for variant in variants}
    for setting in [entry[0] for entry in SETTINGS] + ["all"]:
        cells = []
        for variant in variants:
            found = scored[variant][0]
            cells.append(percent(found.get((setting, "unrelated"))) + " / " + percent(found.get((setting, "related"))))
        print(f"| {'**all**' if setting == 'all' else setting} | " + " | ".join(cells) + " |")
    print("| instructions held (the English project) | " + " | ".join(percent(scored[variant][2]) for variant in variants) + " |")
    if fails:
        for variant in variants:
            for seed, key, turn, kind, question, failures, answer in scored[variant][1]:
                reasons = "; ".join(re.sub(r"^turn \d+: ", "", failure) for failure in failures)
                print(f"    FAIL {variant} s{seed} {key} turn {turn} ({kind}) {question!r}: {reasons} :: {answer[:260]!r}",
                      file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", default="2b")
    parser.add_argument("--variant", default="app", help="a name for the cache; with --options, what is tried")
    parser.add_argument("--options", default="{}", help="JSON for the job's options (EvalChat.swift, ChatOptions)")
    parser.add_argument("--compare", default="", help="more cached variants for the table, comma-separated")
    parser.add_argument("--only", default="", help="run only these settings, comma-separated (fresh, mixed, ...)")
    parser.add_argument("--seeds", default="1,2")
    parser.add_argument("--window", type=int, default=8192)
    parser.add_argument("--max-tokens", type=int, default=220)
    parser.add_argument("--no-run", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--fails", action="store_true")
    args = parser.parse_args()
    seeds = [int(seed) for seed in args.seeds.split(",")]
    options = json.loads(args.options)
    variants = [name for name in args.compare.split(",") if name] + [args.variant]
    for model in args.model.split(","):
        if not args.no_run:
            for seed in seeds:
                run(model, args.variant, seed, args.window, args.max_tokens, options, args.force,
                    [name for name in args.only.split(",") if name])
        table(model, variants, seeds, args.fails)


if __name__ == "__main__":
    main()
