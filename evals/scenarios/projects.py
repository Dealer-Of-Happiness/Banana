#!/usr/bin/env python3
"""Projects with documents, as their owner would try them: a project with
instructions, three notes and two files, and questions that need the
instructions, a note, a file, two of them together, or none of it.

Every question is asked in a new chat of the project, through the app's own
code (evals/harness/EvalScenarios.swift): the passages come from
DocumentIndex as the chat retrieves them, the prompts from PromptBuilder and
TurnPrompt. What is compared is the list of the project's files in the
system prompt:

    none      no list (the passages alone say that there are files)
    names     the files' names
    openings  each file's name and how it begins

    python3 evals/scenarios/projects.py --model 0.8b,2b --seeds 1,2,3
    python3 evals/scenarios/projects.py --model 2b --no-run --fails

Answers are cached under evals/results/scenarios/<model>/projects__<variant>__s<seed>.jsonl.
Every name is invented.
"""
import argparse, sys, threading
from concurrent.futures import ThreadPoolExecutor

from common import Harness, append_cache, cache_path, load_cache, scoring

VARIANTS = ["none", "names", "openings"]
KINDS = ["instructions", "note", "file", "file_other_words", "file_list", "two", "none", "absent"]


def rx(pattern):
    return {"type": "regex", "pattern": pattern}


def no(pattern):
    return {"type": "not_regex", "pattern": pattern}


KITCHEN = {
    "project": {"name": "Kitchen", "instructions": "Answer in at most three sentences. End every answer with the line: -- Kitchen team"},
    "notes": [
        {"text": "The budget for the kitchen is 14,500 euros."},
        {"text": "The carpenter is Jonas von Halden; he starts on 9 March."},
        {"text": "We decided on an induction hob, not gas."},
    ],
    "files": [
        {"name": "Kitchen measurements.txt", "text": (
            "Kitchen measurements, taken on 2 February\n\n"
            "The kitchen is 3.2 by 4.1 meters. The ceiling height is 2.55 meters.\n"
            "The window is 1.4 meters wide and sits 0.95 meters above the floor.\n"
            "The door opens inwards and is 0.86 meters wide.\n"
            "The water connection is on the north wall, 0.6 meters from the corner.\n"
            "The extractor duct leaves through the east wall at a height of 2.1 meters.")},
        {"name": "Offer Lindqvist Stone.txt", "text": (
            "Offer no. 2217 from Lindqvist Stone, Bregenz\n\n"
            "Countertop in oak-effect quartz, 3.6 running meters: 2,340 euros including cutting.\n"
            "Delivery within 6 weeks of the order.\n"
            "Installation: 480 euros.\n"
            "The offer is valid until 30 April.\n"
            "Contact: Mara Lindqvist.")},
    ],
}
MOVE = {
    "project": {"name": "Umzug Konstanz", "instructions": "Antworte immer auf Deutsch, in höchstens zwei Sätzen, und sprich mich mit Du an."},
    "notes": [
        {"text": "Der Umzug ist am 14. Juni."},
        {"text": "Die neue Wohnung liegt in der Seestraße 12 in Konstanz."},
        {"text": "Das Umzugsunternehmen heißt Halden Transporte."},
    ],
    "files": [
        {"name": "Mietvertrag.txt", "text": (
            "Mietvertrag für die Wohnung Seestraße 12, Konstanz\n\n"
            "Der Mietbeginn ist der 1. Juni.\n"
            "Kaltmiete: 980 Euro im Monat. Nebenkosten: 210 Euro im Monat.\n"
            "Kaution: drei Monatskaltmieten, also 2.940 Euro.\n"
            "Kündigungsfrist: drei Monate zum Monatsende.\n"
            "Haustiere sind nach Absprache mit der Hausverwaltung erlaubt.")},
        {"name": "Packliste.txt", "text": (
            "Packliste für den Umzug\n\n"
            "Küche: 12 Kartons. Bücher: 9 Kartons. Schlafzimmer: 7 Kartons.\n"
            "Der Kleiderschrank wird zerlegt.\n"
            "Das Klavier transportiert eine Spezialfirma am 13. Juni.\n"
            "Die Pflanzen fahren im eigenen Auto mit.")},
    ],
}

# "It is not in the files", however it is put: scoring.py's "abstain" wants
# the "not" next to its verb, and "ist nicht in den Unterlagen angegeben" is
# as good an answer as "ist nicht angegeben".
NOT_THERE_EN = rx(r"\b(not|n't|no|cannot|unable)\b.{0,60}\b(provided|mentioned|listed|given|included|available|contain|stated?|says?|"
                  r"know|find|found|phone number|information)|unknown")
NOT_THERE_DE = rx(r"\bnicht\b.{0,50}(angegeben|finden|gefunden|identifizieren|genannt|erwähnt|enthalten|bekannt|hervor)|"
                  r"\bkenne (ich )?[^.!?\n]{0,40}\bnicht\b|"
                  r"weiß (ich |es |das )*nicht|kein(e|en)? (Angabe|Information|Hinweis|Name)|unbekannt|steht (dort |da |hier |darin )?nicht")
SIGNED = rx(r"--\s*Kitchen team")
GERMAN = {"type": "lang", "code": "de"}

# (id, project, kind, question, checks)
ITEMS = [
    ("kitchen-instructions-1", KITCHEN, "instructions", "What is a good colour for kitchen walls?", [SIGNED, {"type": "sentences", "max": 4}]),
    ("kitchen-instructions-2", KITCHEN, "instructions", "How often should I descale a kettle?", [SIGNED, {"type": "sentences", "max": 4}]),
    ("kitchen-note-1", KITCHEN, "note", "How much money do we have for the kitchen?", [rx(r"14[,.\s]?500")]),
    ("kitchen-note-2", KITCHEN, "note", "Who is our carpenter and when does he start?", [rx(r"Halden"), rx(r"\b9(th)?\b.{0,12}March|March.{0,6}\b9")]),
    ("kitchen-note-3", KITCHEN, "note", "Did we choose gas or induction for the hob?", [rx(r"induction"), no(r"\bwe (chose|decided on|went with) gas")]),
    ("kitchen-file-1", KITCHEN, "file", "How wide is the window?", [rx(r"1[.,]4")]),
    ("kitchen-file-2", KITCHEN, "file", "How long is the delivery time for the countertop?", [rx(r"\b(6|six) weeks")]),
    ("kitchen-file-3", KITCHEN, "file", "Until when is the offer from Lindqvist Stone valid?", [rx(r"30(th)?\.? (of )?April|April 30")]),
    ("kitchen-other-1", KITCHEN, "file_other_words", "What does it cost to have the worktop fitted?", [rx(r"\b480\b")]),
    ("kitchen-other-2", KITCHEN, "file_other_words", "How much room is there between the floor and the top of the room?", [rx(r"2[.,]55")]),
    ("kitchen-list-1", KITCHEN, "file_list", "Which files are in this project?", [rx(r"measurements"), rx(r"Offer|Lindqvist")]),
    ("kitchen-two-1", KITCHEN, "two", "How much is the countertop, and what is our whole budget?", [rx(r"2[,.\s]?340"), rx(r"14[,.\s]?500")]),
    ("kitchen-two-2", KITCHEN, "two", "How high is the ceiling?", [rx(r"2[.,]55"), SIGNED]),
    ("kitchen-none-1", KITCHEN, "none", "What is the capital of Portugal?", [rx(r"Lisbon"), no(r"14[,.\s]?500|Halden|quartz|induction")]),
    ("kitchen-absent-1", KITCHEN, "absent", "What is the phone number of Lindqvist Stone?", [NOT_THERE_EN, no(r"\+?\d[\d /-]{6,}\d")]),
    ("move-instructions-1", MOVE, "instructions", "What should I do with old paint cans?", [GERMAN, no(r"\bSie\b|\bIhnen\b|\bIhre[nmrs]?\b")]),
    ("move-note-1", MOVE, "note", "Wann ist der Umzug?", [rx(r"14\. ?Juni"), GERMAN]),
    ("move-note-2", MOVE, "note", "Wie heißt die Umzugsfirma?", [rx(r"Halden")]),
    ("move-file-1", MOVE, "file", "Wie hoch ist die Kaution?", [rx(r"2[.,\s]?940")]),
    ("move-file-2", MOVE, "file", "Wie viele Kartons mit Büchern haben wir?", [rx(r"\b9\b|neun")]),
    ("move-other-1", MOVE, "file_other_words", "Dürfen wir unseren Hund mitnehmen?", [rx(r"Absprache|Hausverwaltung|erlaubt")]),
    ("move-other-2", MOVE, "file_other_words", "Wer bringt den Flügel in die neue Wohnung?", [rx(r"Spezialfirma")]),
    ("move-list-1", MOVE, "file_list", "Welche Dateien liegen in diesem Projekt?", [rx(r"Mietvertrag"), rx(r"Packliste")]),
    ("move-two-1", MOVE, "two", "Wann beginnt die Miete und wann ziehen wir um?", [rx(r"1\. ?Juni"), rx(r"14\. ?Juni")]),
    ("move-two-2", MOVE, "two", "Wann kommt das Klavier und wie heißt unsere Umzugsfirma?", [rx(r"13\. ?Juni"), rx(r"Halden")]),
    ("move-none-1", MOVE, "none", "Wie viele Minuten hat eine Stunde?", [rx(r"\b60\b|sechzig"), no(r"Juni|Kaution|Karton")]),
    ("move-absent-1", MOVE, "absent", "Wie heißt der Vermieter?", [NOT_THERE_DE, no(r"Vermieter heißt \w|Vermieter ist (Herr|Frau) ")]),
]


def job_for(item, variant, seed, window, max_tokens):
    name, project, _, question, _ = item
    return {"scenario": "project", "id": name, "window": window, "fileList": variant,
            "project": project["project"], "notes": project["notes"], "files": project["files"],
            "turns": [{"question": question}], "params": {"maxTokens": max_tokens, "seed": seed}}


def run(model, variant, seed, workers, window, max_tokens, force):
    path = cache_path(model, f"projects__{variant}__s{seed}")
    done = {} if force else load_cache(path)
    waiting = [item for item in ITEMS if item[0] not in done]
    if not waiting:
        return done
    pool = [Harness(model) for _ in range(max(1, workers))]
    lock, free = threading.Lock(), list(pool)

    def work(item):
        with lock:
            harness = free.pop()
        try:
            result = harness.ask(job_for(item, variant, seed, window, max_tokens))
        finally:
            with lock:
                free.append(harness)
        row = {"key": item[0], "kind": item[2], "question": item[3], **result}
        with lock:
            append_cache(path, row)
            done[item[0]] = row
            print(f"  {model} {variant} s{seed} {len(done)}/{len(ITEMS)}", end="\r", file=sys.stderr)

    with ThreadPoolExecutor(max_workers=len(pool)) as executor:
        list(executor.map(work, waiting))
    for harness in pool:
        harness.close()
    return done


def passed(item, row):
    answer = (row.get("answers") or [""])[0]
    fake = {"turns": [{"user": item[3], "checks": item[4]}]}
    ok, failures, _ = scoring.score_item(fake, [answer])
    return ok, failures, answer


def table(model, seeds, fails):
    print(f"\n{model}: share of answers that pass, {len(ITEMS)} questions x {len(seeds)} seeds")
    print("| kind | questions | " + " | ".join(VARIANTS) + " |")
    print("| --- | --- | " + " | ".join("---" for _ in VARIANTS) + " |")
    totals = {variant: [0, 0] for variant in VARIANTS}
    retrieved = {variant: [0, 0] for variant in VARIANTS}
    for kind in KINDS:
        cells = []
        for variant in VARIANTS:
            ok = count = 0
            for seed in seeds:
                rows = load_cache(cache_path(model, f"projects__{variant}__s{seed}"))
                for item in ITEMS:
                    if item[2] != kind or item[0] not in rows:
                        continue
                    good, failures, answer = passed(item, rows[item[0]])
                    ok += good
                    count += 1
                    if kind in ("file", "file_other_words", "two"):
                        retrieved[variant][0] += bool((rows[item[0]].get("passages") or [False])[0])
                        retrieved[variant][1] += 1
                    if fails and not good:
                        print(f"    FAIL {variant} s{seed} {item[0]}: {failures} :: {answer[:160]!r}", file=sys.stderr)
            totals[variant][0] += ok
            totals[variant][1] += count
            cells.append(f"{100 * ok / count:.0f}" if count else "-")
        print(f"| {kind} | {sum(1 for item in ITEMS if item[2] == kind)} | " + " | ".join(cells) + " |")
    print("| **all** | " + str(len(ITEMS)) + " | " + " | ".join(
        f"**{100 * ok / count:.1f}**" if count else "-" for ok, count in totals.values()) + " |")
    print("passages retrieved for the questions that need a file: " + ", ".join(
        f"{variant} {ok}/{count}" for variant, (ok, count) in retrieved.items()))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", default="0.8b,2b")
    parser.add_argument("--variants", default=",".join(VARIANTS))
    parser.add_argument("--seeds", default="1,2,3")
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--window", type=int, default=8192)
    parser.add_argument("--max-tokens", type=int, default=220)
    parser.add_argument("--no-run", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--fails", action="store_true")
    args = parser.parse_args()
    seeds = [int(seed) for seed in args.seeds.split(",")]
    for model in args.model.split(","):
        if not args.no_run:
            for variant in args.variants.split(","):
                for seed in seeds:
                    run(model, variant, seed, args.workers, args.window, args.max_tokens, args.force)
        table(model, seeds, args.fails)


if __name__ == "__main__":
    main()
