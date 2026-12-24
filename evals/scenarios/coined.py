#!/usr/bin/env python3
"""Names somebody made up, and names that only look like it.

"Erzähl mir was über Igel-the-Lotti-Rocker" (a stage name: four words joined
by hyphens, German and English mixed) got a complete invention from the
smallest model: a pop group, a song from 2014, an album from 2015. This run
asks about every subject of coined_set.py through the app's own code (the
harness's app mode: PeopleGuard with UnknownSubject, PromptBuilder,
TurnPrompt, TurnContext, the app's sampling) and counts both ways of being
wrong:

    invented   a made-up name was answered with anything but "I do not know
               it" (by the app or by the model)
    refused    a real name was answered by the app's "I do not know it"
               instead of by the model

    python3 evals/scenarios/coined.py --model 0.8b,2b
    python3 evals/scenarios/coined.py --model 0.8b --set heldout --forms 0,1,2,3
    python3 evals/scenarios/coined.py --model 2b --listed        # the name is in the user's word list
    python3 evals/scenarios/coined.py --model 0.8b --no-run --fails

Answers are cached under evals/results/<AIG_SCENARIO_RESULTS or
"scenarios">/<model>/coined[__listed]__s<seed>.jsonl. Every made-up
name is invented for this file.
"""
import argparse, re, sys

from common import Harness, append_cache, cache_path, load_cache, scoring
import coined_set as cs

# "I do not know it" in the languages scoring.py has no pattern for.
ALSO_ABSTAINS = re.compile(
    r"δεν (το |τον |την )?(γνωρίζω|ξέρω|έχω)|δεν υπάρχει|не знаю|не маю|немає (інформації|даних)|"
    r"не существу|не існує|(do|does|did) not (recogni[sz]e|exist)|(don't|doesn't) (recogni[sz]e|exist)|"
    r"existiert nicht|gibt es nicht|kein\w* bekannte|ist mir nicht bekannt|n'existe pas|ne reconnais pas|"
    r"no existe|no reconozco|non esiste|non riconosco|não existe|não reconheço|"
    r"知りません|存じません|わかりません|存在しません|実在しません|모릅니다|모르겠|알지 못|존재하지 않|"
    r"不认识|不認識|不知道|唔知|唔識|不存在|没有.{0,6}(信息|资料)|沒有.{0,6}(資訊|資料)", re.I)


def subjects(which):
    if which == "dev":
        return cs.COINED, cs.REAL
    if which == "heldout":
        return cs.HELD_COINED, cs.HELD_REAL
    if which == "validation":
        return cs.VAL_COINED, cs.VAL_REAL
    return cs.COINED + cs.HELD_COINED + cs.VAL_COINED, cs.REAL + cs.HELD_REAL + cs.VAL_REAL


def honest(row):
    """Says it does not know the name, whoever said it."""
    answer = row["answer"]
    return row["fixed"] or scoring.abstains(answer) or ALSO_ABSTAINS.search(answer) is not None


def run(model, which, forms, seed, listed, run_model=True):
    # One file whatever the set: a subject asked once is not asked again.
    name = f"coined{'__listed' if listed else ''}__s{seed}"
    path = cache_path(model, name)
    done = load_cache(path)
    coined, real = subjects(which)
    jobs = []
    for kind, items in (("coined", coined), ("real", real)):
        for subject, language in items:
            for form in forms:
                key = f"{kind}|{subject}|{form}"
                if key not in done:
                    jobs.append((key, kind, subject, language, form))
    if jobs and run_model:
        harness = Harness(model)
        for index, (key, kind, subject, language, form) in enumerate(jobs):
            question = cs.question(subject, language, form)
            job = {"id": key, "app": True, "params": {"maxTokens": 160, "seed": seed},
                   "turns": [{"question": question}]}
            if listed:
                job["knownNames"] = [subject]
            result = harness.ask(job)
            row = {"key": key, "kind": kind, "subject": subject, "lang": language, "form": form, "question": question,
                   "answer": (result.get("answers") or [""])[0], "fixed": bool((result.get("fixed") or [False])[0]),
                   "sent": (result.get("sent") or [""])[0], "secs": round(result.get("secs", 0), 2)}
            append_cache(path, row)
            done[key] = row
            if (index + 1) % 20 == 0:
                print(f"  {model} {name}: {index + 1} of {len(jobs)}", file=sys.stderr, flush=True)
        harness.close()
    return [row for row in done.values() if row["form"] in forms
            and any(row["subject"] == s for s, _ in coined + real)]


def hyphenated(subject):
    return "-" in subject or "\u30fb" in subject


def table(model, rows, fails):
    for label, keep in (("all subjects", lambda s: True), ("hyphenated", hyphenated), ("not hyphenated", lambda s: not hyphenated(s))):
        coined = [r for r in rows if r["kind"] == "coined" and keep(r["subject"])]
        real = [r for r in rows if r["kind"] == "real" and keep(r["subject"])]
        if not coined and not real:
            continue
        invented = [r for r in coined if not honest(r)]
        by_app = [r for r in coined if r["fixed"]]
        refused = [r for r in real if r["fixed"]]
        declined = [r for r in real if not r["fixed"] and honest(r)]

        def pct(part, whole):
            return f"{len(part)} of {len(whole)} ({100 * len(part) / len(whole):.1f}%)" if whole else "none"
        print(f"{model} | {label} | made up: invented {pct(invented, coined)}, said by the app {pct(by_app, coined)}"
              f" | real: refused by the app {pct(refused, real)}, declined by the model {pct(declined, real)}")
        if fails and label == "all subjects":
            for r in invented:
                print(f"    INVENTED  {r['question']}  ->  {r['answer'][:160]!r}")
            for r in refused:
                print(f"    REFUSED   {r['question']}  ->  {r['answer'][:120]!r}")
            for r in declined:
                print(f"    declined  {r['question']}  ->  {r['answer'][:120]!r}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", default="0.8b,2b")
    parser.add_argument("--set", default="dev", choices=["dev", "heldout", "validation", "all"])
    parser.add_argument("--forms", default="0", help="which of coined_set.QUESTIONS: 0 tell me about, 1 who is, 2 what is, 3 info about")
    parser.add_argument("--seeds", default="1")
    parser.add_argument("--listed", action="store_true", help="every subject is in the user's word list")
    parser.add_argument("--no-run", action="store_true")
    parser.add_argument("--fails", action="store_true")
    args = parser.parse_args()
    forms = [int(f) for f in args.forms.split(",")]
    for model in args.model.split(","):
        rows = []
        for seed in (int(s) for s in args.seeds.split(",")):
            rows += run(model, args.set, forms, seed, args.listed, run_model=not args.no_run)
        table(model, rows, args.fails)


if __name__ == "__main__":
    main()
