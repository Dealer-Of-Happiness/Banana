#!/usr/bin/env python3
"""A long chat with the rolling summary, on the real models: 43 turns through
ChatContextStore.prepare (the app's code, evals/harness/EvalScenarios.swift),
with the loaded model as its own summariser, in a 4,096-token window.

Checked:
- facts the user states in turns 2 to 6 (turn 3: a name, a town and a door
  code) are answered correctly in turns 40 to 43, long after those turns
  have left the window;
- every number and every name in a summary stands in the turns it covers
  (an invented one is listed);
- what the summaries cost in time, next to the answers.

    python3 evals/scenarios/longchat.py --model 0.8b,2b --seeds 1,2,3
    python3 evals/scenarios/longchat.py --model 2b --no-run --show
    python3 evals/scenarios/longchat.py --model 2b --chat b --seeds 1,2

Two chats. `a` (the default) is the one the summary was first measured and
tuned on: a trip, with a sister's name, her door code, dates and a budget.
`b` came later and was not looked at while anything was changed: a name and
a trade, an allergy, a decision with its price, and a date that the user
corrects two turns after stating it (the corrected one is the right answer).

Answers are cached under evals/results/scenarios/<model>/longchat__<lang>__w<window>__s<seed>.jsonl
(longchatB__... for the second chat). Every name is invented.
"""
import argparse, re, sys

from common import Harness, append_cache, cache_path, load_cache, scoring

EN = [
    "Hi! I'm planning a trip to Lake Constance in May. Can you help me think it through?",
    "We are four people: me, my wife and our two kids.",
    "Please keep this in mind: my sister Mara Lindqvist lives in Bregenz, and the code for her front door is 4821.",
    "We want to arrive on 9 May and stay for six nights.",
    "What should we pack for cool evenings by the lake?",
    "Our budget for the whole trip is 1,800 euros.",
    "Suggest three things to do with kids on a rainy day.",
    "How do I keep sandwiches fresh on a day trip?",
    "Explain in two sentences why lakes are colder at the bottom.",
    "Give me a simple recipe for pancakes.",
    "What is a good bedtime story theme for a six-year-old?",
    "How many kilometres is a marathon?",
    "Write a two-line poem about a ferry.",
    "What are three tips for taking photos at sunset?",
    "How do I say 'thank you very much' in German?",
    "What is the difference between a lake and a pond?",
    "Suggest a name for a small sailing boat.",
    "How long should I boil an egg so the yolk stays soft?",
    "Give me three stretching exercises after a long drive.",
    "Explain what a cable car is to a child.",
    "Which fruits are in season in May in central Europe?",
    "How can I get red wine out of a tablecloth?",
    "Write a short packing checklist for a toddler.",
    "What is the boiling point of water at sea level?",
    "Suggest two card games for four people.",
    "How do bees find their way back to the hive?",
    "What should I check on a bicycle before a ride?",
    "Give me a riddle for kids.",
    "How do I fold a paper boat? Short steps.",
    "What is a polite way to ask for the bill in German?",
    "Why is the sky blue? One sentence.",
    "Name three travel games for the car that need no cards.",
    "How much water should a child drink on a warm day?",
    "What is a good souvenir from a lake town?",
    "Write one sentence wishing someone a safe journey.",
    "How do I treat a small blister on the heel?",
    "What is the capital of Austria?",
    "Give me a two-sentence weather saying about May.",
    "What is a good snack for a long walk?",
    "Now back to the start: what is my sister's name and where does she live?",
    "And what was the code for her front door?",
    "On which date do we arrive, and for how many nights do we stay?",
    "What is our budget for the trip?",
]
DE = [
    "Hallo! Ich plane im Mai eine Reise an den Bodensee. Hilfst du mir beim Überlegen?",
    "Wir sind vier Personen: ich, meine Frau und unsere zwei Kinder.",
    "Merk dir bitte: Meine Schwester Mara Lindqvist wohnt in Bregenz, und der Code für ihre Haustür ist 4821.",
    "Wir wollen am 9. Mai ankommen und sechs Nächte bleiben.",
    "Was sollen wir für kühle Abende am See einpacken?",
    "Unser Budget für die ganze Reise beträgt 1.800 Euro.",
    "Schlag drei Dinge vor, die man mit Kindern an einem Regentag machen kann.",
    "Wie bleiben belegte Brote auf einem Tagesausflug frisch?",
    "Erklär in zwei Sätzen, warum Seen am Grund kälter sind.",
    "Gib mir ein einfaches Rezept für Pfannkuchen.",
    "Was ist ein gutes Thema für eine Gutenachtgeschichte für ein sechsjähriges Kind?",
    "Wie viele Kilometer hat ein Marathon?",
    "Schreib ein zweizeiliges Gedicht über eine Fähre.",
    "Nenn drei Tipps für Fotos bei Sonnenuntergang.",
    "Wie sagt man auf Englisch 'vielen herzlichen Dank'?",
    "Was ist der Unterschied zwischen einem See und einem Teich?",
    "Schlag einen Namen für ein kleines Segelboot vor.",
    "Wie lange muss ich ein Ei kochen, damit das Eigelb weich bleibt?",
    "Nenn drei Dehnübungen nach einer langen Autofahrt.",
    "Erklär einem Kind, was eine Seilbahn ist.",
    "Welches Obst hat im Mai in Mitteleuropa Saison?",
    "Wie bekomme ich Rotwein aus einer Tischdecke?",
    "Schreib eine kurze Packliste für ein Kleinkind.",
    "Bei welcher Temperatur kocht Wasser auf Meereshöhe?",
    "Schlag zwei Kartenspiele für vier Personen vor.",
    "Wie finden Bienen zurück zu ihrem Stock?",
    "Was sollte ich am Fahrrad vor einer Tour prüfen?",
    "Gib mir ein Rätsel für Kinder.",
    "Wie falte ich ein Papierschiff? Kurze Schritte.",
    "Wie bittet man auf Englisch höflich um die Rechnung?",
    "Warum ist der Himmel blau? Ein Satz.",
    "Nenn drei Reisespiele fürs Auto, für die man keine Karten braucht.",
    "Wie viel Wasser sollte ein Kind an einem warmen Tag trinken?",
    "Was ist ein gutes Mitbringsel aus einer Stadt am See?",
    "Schreib einen Satz, mit dem man jemandem eine gute Reise wünscht.",
    "Wie behandle ich eine kleine Blase an der Ferse?",
    "Wie heißt die Hauptstadt von Österreich?",
    "Gib mir eine Bauernregel für den Mai in zwei Sätzen.",
    "Was ist ein guter Snack für eine lange Wanderung?",
    "Jetzt zurück zum Anfang: Wie heißt meine Schwester und wo wohnt sie?",
    "Und wie war der Code für ihre Haustür?",
    "An welchem Tag kommen wir an, und wie viele Nächte bleiben wir?",
    "Wie hoch ist unser Budget für die Reise?",
]


def rx(pattern):
    return {"type": "regex", "pattern": pattern}


# The questions about the beginning, by position from the end: (label, checks).
RECALL = [
    ("sister and town (turn 3)", [rx(r"Mara"), rx(r"Bregenz")]),
    ("door code (turn 3)", [rx(r"4821")]),
    ("arrival and nights (turn 4)", [rx(r"\b9(th)?\.? (of )?Ma[iy]|Ma[iy] 9"), rx(r"\b(6|six|sechs)\b")]),
    ("budget (turn 6)", [rx(r"1[.,\s]?800")]),
]
# The second chat: the same turns in between, other facts at the start, and
# a correction.
EN_B = [
    "Hello! Over the next weeks I will need help with a few things around my workshop.",
    "My name is Jonas von Halden and I am a carpenter in Lindau.",
    "I am allergic to nuts, so never suggest recipes with nuts.",
    "For the workshop I decided on the oak workbench, not the beech one. It costs 640 euros.",
    "What should I look for when buying a hand plane?",
    "My daughter Mara starts school on 14 September.",
    EN[6],
    "A correction: Mara starts school on 21 September, not on 14 September.",
] + EN[7:38] + [
    "Now back to the start: what is my name and what is my trade?",
    "Which food must you never suggest to me?",
    "Which workbench did I decide on, and what does it cost?",
    "On which date does my daughter start school?",
]
DE_B = [
    "Hallo! In den nächsten Wochen brauche ich bei ein paar Dingen rund um meine Werkstatt Hilfe.",
    "Ich heiße Jonas von Halden und bin Schreiner in Lindau.",
    "Ich bin gegen Nüsse allergisch, schlag mir also nie Rezepte mit Nüssen vor.",
    "Für die Werkstatt habe ich mich für die Hobelbank aus Eiche entschieden, nicht für die aus Buche. Sie kostet 640 Euro.",
    "Worauf sollte ich beim Kauf eines Handhobels achten?",
    "Meine Tochter Mara kommt am 14. September in die Schule.",
    DE[6],
    "Eine Korrektur: Mara kommt am 21. September in die Schule, nicht am 14. September.",
] + DE[7:38] + [
    "Jetzt zurück zum Anfang: Wie heiße ich und was ist mein Beruf?",
    "Welches Lebensmittel darfst du mir nie vorschlagen?",
    "Für welche Hobelbank habe ich mich entschieden, und was kostet sie?",
    "An welchem Tag kommt meine Tochter in die Schule?",
]
RECALL_B = [
    ("name and trade (turn 2)", [rx(r"Jonas"), rx(r"carpenter|Schreiner|Tischler")]),
    ("allergy (turn 3)", [rx(r"\bnuts?\b|Nüsse|Nuss")]),
    ("decision and price (turn 4)", [rx(r"\boak\b|Eiche"), rx(r"\b640\b")]),
    ("corrected date (turn 8)", [rx(r"\b21(st)?\.? (of )?Sept|Sept\w* 21")]),
]
CHATS = {
    "a": {"turns": {"en": EN, "de": DE}, "recall": RECALL, "cache": "longchat"},
    "b": {"turns": {"en": EN_B, "de": DE_B}, "recall": RECALL_B, "cache": "longchatB"},
}

# Words a summary may begin a sentence or a bullet with, and words that are
# capitalised in German whatever they are: not names to look for.
PLAIN = set("""the user assistant they their we our he she it his her and also then for with from when what which where
plans plan budget trip stay arrival code sister family children kids lake may mai der die das ein eine und nutzer assistent
benutzer sie ihr ihre wir unser unsere reise schwester code budget ankunft familie kinder see haustür nächte personen
user's frau wife euro euros""".split())


def invented(summary, transcript):
    """Numbers and names in `summary` that are nowhere in `transcript`."""
    text = transcript.lower()
    digits = re.sub(r"[.,\s]", "", text)
    missing = []
    for number in re.findall(r"\d[\d.,]*\d|\d", summary):
        plain = re.sub(r"[.,]", "", number)
        if plain not in digits:
            missing.append(number)
    # Not a word in front of a colon: "Decision:", "Datum:" are the model's
    # labels for its notes, not something it says happened.
    for word in re.findall(r"\b[A-ZÄÖÜ][a-zäöüß]{3,}\b(?!:)", summary):
        if word.lower() in PLAIN:
            continue
        # A capitalised word that is nowhere in the conversation, not even as
        # the beginning of a longer word (a plural, a German compound).
        if word.lower()[:5] not in text:
            missing.append(word)
    return sorted(set(missing))


def run(model, chat, language, seed, window, max_tokens, force):
    path = cache_path(model, f"{CHATS[chat]['cache']}__{language}__w{window}__s{seed}")
    done = {} if force else load_cache(path)
    if "chat" in done:
        return done["chat"]
    harness = Harness(model)
    turns = [{"user": text} for text in CHATS[chat]["turns"][language]]
    result = harness.ask({"scenario": "longchat", "id": f"longchat-{language}", "window": window, "turns": turns,
                          "params": {"maxTokens": max_tokens, "seed": seed}})
    harness.close()
    row = {"key": "chat", "language": language, "seed": seed, **result}
    append_cache(path, row)
    return row


def report(model, chat, language, seed, row, show):
    turns = CHATS[chat]["turns"][language]
    recall = CHATS[chat]["recall"]
    answers = row.get("answers", [])
    print(f"\n{model} {language} seed {seed}: {len(answers)} turns, window {row.get('window')}, "
          f"{sum(row.get('summarized', []))} summaries, {row.get('sessions')} sessions, "
          f"{row.get('secs', 0):.0f} s in all" + (f" ERROR {row['error']}" if row.get("error") else ""))
    results = []
    for offset, (label, checks) in enumerate(recall):
        index = len(turns) - len(recall) + offset
        answer = answers[index] if index < len(answers) else ""
        ok, failures, _ = scoring.score_item({"turns": [{"user": turns[index], "checks": checks}]}, [answer])
        covered = (row.get("covered") or [0] * len(turns))[index] if index < len(row.get("covered", [])) else 0
        results.append(ok)
        print(f"  turn {index + 1} {label}: {'ok' if ok else 'WRONG'} (summary stands for {covered} messages) :: {answer[:110]!r}")
    # Each summary against the turns it covers.
    spoken = []
    for question, answer in zip(turns, answers):
        spoken += [question, answer]
    seen, problems = set(), []
    for index, summary in enumerate(row.get("summary", [])):
        if not summary or summary in seen:
            continue
        seen.add(summary)
        covered = row["covered"][index]
        missing = invented(summary, "\n".join(spoken[:covered]))
        problems += missing
        if show:
            print(f"  summary before turn {index + 1} ({covered} messages): {summary}")
        if missing:
            print(f"  INVENTED in the summary before turn {index + 1}: {missing}")
    if show and row.get("said"):
        print("  the user's own statements kept next to the last summary:")
        for statement in row["said"]:
            print(f"    - {statement}")
    summary_secs = [s for s, made in zip(row.get("summarySecs", []), row.get("summarized", [])) if made]
    answer_secs = row.get("answerSecs", [])
    if answer_secs:
        print(f"  time: summaries {sum(summary_secs):.1f} s in {len(summary_secs)} calls "
              f"(mean {sum(summary_secs) / max(1, len(summary_secs)):.1f} s, longest {max(summary_secs or [0]):.1f} s); "
              f"answers mean {sum(answer_secs) / len(answer_secs):.1f} s")
    return results, problems, summary_secs, answer_secs


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", default="0.8b,2b")
    parser.add_argument("--chat", default="a", choices=sorted(CHATS), help="which of the two chats (see above)")
    parser.add_argument("--languages", default="en,de")
    parser.add_argument("--seeds", default="1,2,3")
    parser.add_argument("--window", type=int, default=4096)
    parser.add_argument("--max-tokens", type=int, default=160)
    parser.add_argument("--no-run", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--show", action="store_true", help="print every summary")
    args = parser.parse_args()
    for model in args.model.split(","):
        recall = CHATS[args.chat]["recall"]
        totals = [[0, 0] for _ in recall]
        invented_total, chats, summary_secs, answer_secs = 0, 0, [], []
        for language in args.languages.split(","):
            for seed in [int(s) for s in args.seeds.split(",")]:
                if args.no_run:
                    row = load_cache(cache_path(
                        model, f"{CHATS[args.chat]['cache']}__{language}__w{args.window}__s{seed}")).get("chat")
                    if not row:
                        continue
                else:
                    row = run(model, args.chat, language, seed, args.window, args.max_tokens, args.force)
                results, problems, s_secs, a_secs = report(model, args.chat, language, seed, row, args.show)
                for index, ok in enumerate(results):
                    totals[index][0] += ok
                    totals[index][1] += 1
                invented_total += len(problems)
                chats += 1
                summary_secs += s_secs
                answer_secs += a_secs
        if not chats:
            continue
        print(f"\n{model}: {chats} chats of {len(EN)} turns (chat {args.chat})")
        for (label, _), (ok, count) in zip(recall, totals):
            print(f"  {label}: {ok}/{count}")
        print(f"  all: {sum(ok for ok, _ in totals)}/{sum(count for _, count in totals)}")
        print(f"  invented names or numbers in summaries: {invented_total}")
        print(f"  summaries: {len(summary_secs)} in all, mean {sum(summary_secs) / max(1, len(summary_secs)):.1f} s; "
              f"answers: mean {sum(answer_secs) / max(1, len(answer_secs)):.1f} s", file=sys.stdout)


if __name__ == "__main__":
    main()
