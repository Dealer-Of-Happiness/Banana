#!/usr/bin/env python3
"""Runs the evaluation set on a local MLX model through the Mac harness and
prints a score per category.

  python3 evals/run.py --model 0.8b --config baseline
  python3 evals/run.py --model 2b --config baseline,idk,idk+t03 --split dev --seeds 1,2
  python3 evals/run.py --model 0.8b --config baseline --fails          # show what failed
  python3 evals/run.py --model 2b --config baseline,ship --split heldout

Models: see configs.MODELS (folders under $AIG_MODELS, default
~/Developer/models/mlx-community). Harness: $AIG_HARNESS, default
/tmp/harness/dd/Build/Products/Debug/harness (build it with the harness
folder's setup.sh). Answers are cached in evals/results/<model>/, one file
per configuration and seed, so a table can be printed again, and a changed
check re-scored, without running the model.
"""
import argparse, hashlib, json, os, queue, re, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import configs, scoring  # noqa: E402

HARNESS = os.environ.get("AIG_HARNESS", "/tmp/harness/dd/Build/Products/Debug/harness")
MODEL_ROOT = os.environ.get("AIG_MODELS", os.path.expanduser("~/Developer/models/mlx-community"))
CATEGORIES = ["general", "unknown", "math", "format", "lang", "docs", "memory", "project", "multi", "summary", "code"]

VERIFY_SYSTEM = "You check answers for mistakes. Be strict and brief."
VERIFY_PROMPT = ("Question:\n{question}\n\nProposed answer:\n{answer}\n\n"
                 "Is the proposed answer correct, and does it avoid stating things nobody could know? "
                 "If it is fine, reply with exactly: OK\nIf it is not, reply with the corrected answer only.")
SUMMARY_SYSTEM = "You write short, faithful notes. Use only what the conversation says."
SUMMARY_PROMPT = ("Summarise the conversation below in at most six short bullet points. "
                  "Keep every name, number, date and decision the user stated. Do not add anything.\n\n{transcript}")


def load_items(split, cats):
    items = [json.loads(line) for line in open(os.path.join(HERE, "items.jsonl"), encoding="utf-8")]
    if split != "all":
        items = [i for i in items if i["split"] == split]
    if cats:
        items = [i for i in items if i["cat"] in cats]
    return items


NAMES_A_LANGUAGE = re.compile(
    r"\b(in|into|auf|ins|en|em|in das|in die)\s+(english|englisch|englische|german|deutsch|deutsche|french|französisch|français|francés|spanish|spanisch|"
    r"español|espagnol|italian|italienisch|italiano|italien|portuguese|portugiesisch|português|japanese|japanisch|russian|russisch|chinese|chinesisch|"
    r"korean|greek|ukrainian|dutch|polish|anglais|allemand|inglés|alemán|inglese|tedesco)\b", re.I)

# ---------------------------------------------------------------- prompts
def document_block(docs, style):
    sections, number = [], 0
    for doc in docs:
        passages = doc["passages"]
        if style == "numbered":
            # One run of numbers across all documents, so "[4]" names one passage.
            body = "\n".join(f"[{n}] {p}" for n, p in enumerate(passages, number + 1))
            number += len(passages)
            head = (f"The user's document \"{doc['name']}\", complete, as numbered passages:" if doc["whole"]
                    else f"Numbered passages from the user's document \"{doc['name']}\" (only the parts that match the question; the rest is not shown):")
            sections.append(head + "\n\n" + body)
        elif doc["whole"]:
            # DocumentIndex.context: a document that fits goes in whole.
            sections.append(f"The user's document \"{doc['name']}\", complete:\n\n" + "\n\n".join(passages))
        else:
            # DocumentIndex.excerptSections
            sections.append(f"Excerpts from the user's document \"{doc['name']}\" (only the parts that match the question; the rest is not shown):\n\n"
                            + "\n\n[...]\n\n".join(passages))
    return "\n\n---\n\n".join(sections)


def blocks(item, cfg, where, summary=None):
    """The project, facts, recall and summary blocks that go `where` ("system" or "turn")."""
    out = {}
    turn = where == "turn"
    project = (item.get("project") or {}).get("instructions")
    if project and cfg["project_in"] in (where, "both"):
        out["project"] = cfg["project_turn_tpl" if turn else "project_tpl"].format(text=project)
    facts = item.get("facts")
    if facts and cfg["facts_in"] in (where, "both"):
        out["facts"] = cfg["facts_turn_tpl" if turn else "facts_tpl"].format(
            bullets="\n".join("- " + f for f in facts), inline=" ".join(facts),
            quoted="\n".join(f'- "{f}"' for f in facts))
    recall = item.get("recall")
    if recall and cfg["recall_in"] in (where, "both"):
        out["recall"] = cfg["recall_turn_tpl" if turn else "recall_tpl"].format(snippets="\n\n".join(recall))
    if summary and not turn:
        out["summary"] = cfg["summary_tpl"].format(summary=summary)
    return out


def system_prompt(item, cfg, summary=None):
    base = " ".join(part for part in (cfg["system"], cfg["rules"], cfg["lang_rule"]) if part)
    parts = dict(blocks(item, cfg, "system", summary), base=base)
    return "\n\n".join(parts[name] for name in cfg["order"] if parts.get(name))


def turn_text(item, cfg, turn):
    question = turn["user"]
    body = question
    if item.get("docs"):
        text = document_block(item["docs"], cfg["doc"])
        if cfg["doc"] == "question_first":
            body = f"Question: {question}\n\n{text}\n\n{cfg['doc_lead']}\n{question}"
        else:
            # ChatView: "\(retrieved)\n\n\(lead)\n\(request.prompt)"
            body = f"{text}\n\n{cfg['doc_lead']}\n{question}"
    extra = blocks(item, cfg, "turn")
    context = "\n".join(extra[name] for name in ("project", "facts", "recall") if name in extra)
    note = cfg["note"]
    if cfg.get("note_named_language") is not None and NAMES_A_LANGUAGE.search(question):
        # "Answer in French: ..." already says which language; the note's
        # "Answer in English." (the language the request is written in) fights it.
        note = cfg["note_named_language"]
    if cfg.get("note_long") is not None and (len(question) > 200 or "\n" in question):
        # A pasted text: its weekdays and names are not questions about today or about a person.
        note = cfg["note_long"]
    if item.get("project") and cfg.get("note_with_project") is not None:
        note = cfg["note_with_project"]
    # Plain replacement, not str.format: the harness placeholders are in
    # double braces and the question may hold braces of its own.
    return cfg["turn_tpl"].replace("{note}", note).replace("{context}", context).replace("{body}", body)


def people_check(item, cfg, index, history):
    """Whether PeopleGuard runs for this turn. True/False as configured;
    "gated" is the proposed rule: not when the chat has a document, not for a
    long or pasted message, and not when a name in the question is one the
    chat already knows (remembered facts, project text, earlier chats, what
    the user wrote before)."""
    if cfg["people"] != "gated":
        return bool(cfg["people"])
    question = item["turns"][index]["user"]
    if item.get("docs") or len(question) > 200 or "\n" in question:
        return False
    known = " ".join(item.get("facts", []) + item.get("recall", []) + [(item.get("project") or {}).get("instructions", "")]
                     + [t["user"] for t in item["turns"][:index]] + [m["content"] for m in (history or []) if m["role"] == "user"])
    names = re.findall(r"\b[A-ZÄÖÜ][\w-]{2,}\b", question[1:])
    return not any(name in known for name in names)


def app_job_for(item, cfg, seed, history=None, summary=None):
    """A job for the harness's app mode: what a chat has, and no prompt. The app's own code
    (PromptBuilder, TurnPrompt, TurnContext, PeopleGuard, ChatRecall, SamplingRules, compiled
    into the harness from the repository) decides everything the model reads and how it samples."""
    passages = document_block(item["docs"], "app") if item.get("docs") else None
    job = {
        "id": item["id"], "app": True,
        "params": {"maxTokens": cfg["params"]["maxTokens"], "seed": seed},
        "turns": [dict({"question": turn["user"]}, **({"passages": passages} if passages else {})) for turn in item["turns"]],
    }
    if item.get("project"):
        job["project"] = {"name": "Project", "instructions": item["project"].get("instructions", "")}
    if item.get("facts"):
        job["facts"] = item["facts"]
    if item.get("recall"):
        job["recall"] = item["recall"]
    if cfg.get("use_earlier_chats") is not None:
        job["useEarlierChats"] = cfg["use_earlier_chats"]
    if cfg.get("recall_in_system") is not None:
        job["recallInSystem"] = cfg["recall_in_system"]
    if cfg.get("recall_header"):
        job["recallHeader"] = cfg["recall_header"]
    if summary:
        job["summary"] = summary
    if history:
        job["history"] = history
    return job


def job_for(item, cfg, seed, history=None, summary=None):
    if cfg.get("app"):
        return app_job_for(item, cfg, seed, history, summary)
    job = {
        "id": item["id"], "system": system_prompt(item, cfg, summary),
        "params": dict(cfg["params"], seed=seed), "think": cfg["think"],
        "turns": [{"sent": turn_text(item, cfg, turn), "question": turn["user"],
                   "people": people_check(item, cfg, index, history),
                   "facts": item.get("facts", [])} for index, turn in enumerate(item["turns"])],
    }
    if history:
        job["history"] = history
    return job


# ---------------------------------------------------------------- the harness
class Harness:
    def __init__(self, model):
        path = os.path.join(MODEL_ROOT, configs.MODELS[model]["dir"])
        if not os.path.isdir(path):
            sys.exit(f"model folder not found: {path}")
        if not os.path.exists(HARNESS):
            sys.exit(f"harness not built: {HARNESS}")
        self.log = open(f"/tmp/aig-eval-{model}-{os.getpid()}.err", "w")
        self.process = subprocess.Popen([HARNESS, path, "vlm"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.log,
                                        text=True, encoding="utf-8", env=dict(os.environ, SERVE="1"))
        ready = self.process.stdout.readline()
        if '"ready"' not in ready:
            sys.exit(f"harness did not start: {ready!r} (see {self.log.name})")

    def ask(self, job):
        self.process.stdin.write(json.dumps(job, ensure_ascii=False) + "\n")
        self.process.stdin.flush()
        line = self.process.stdout.readline()
        if not line:
            sys.exit(f"harness died (see {self.log.name})")
        return json.loads(line)

    def one(self, system, prompt, params, seed):
        result = self.ask({"id": "aux", "system": system, "turns": [{"sent": prompt}], "params": dict(params, seed=seed)})
        return (result.get("answers") or [""])[0]

    def close(self):
        self.process.stdin.close()
        self.process.wait(timeout=30)


def run_item(harness, item, cfg, seed):
    history, summary = item.get("history"), None
    mode = cfg["history"]
    if history and mode != "full":
        keep = int(re.match(r"last(\d+)", mode).group(1))
        older, history = history[:-keep], history[-keep:]
        if mode.endswith("+oracle"):
            summary = item.get("summary")
        elif mode.endswith("+model") and older:
            transcript = "\n".join(("User: " if m["role"] == "user" else "Assistant: ") + m["content"] for m in older)
            summary = harness.one(SUMMARY_SYSTEM, SUMMARY_PROMPT.format(transcript=transcript), cfg["params"], seed)
    result = harness.ask(job_for(item, cfg, seed, history, summary))
    answers = result.get("answers", [])
    record = {"id": item["id"], "answers": answers, "sent": result.get("sent", []), "fixed": result.get("fixed", []),
              "secs": round(result.get("secs", 0), 2), "raw": result.get("rawChars", [])}
    for key in ("system", "used", "tier", "temperature"):   # app mode: what the app's code decided
        if key in result:
            record[key] = result[key]
    if summary is not None:
        record["summary"] = summary
    if result.get("error"):
        record["error"] = result["error"]
    if cfg["verify"] and answers and len(item["turns"]) == 1:
        # A second pass on a fresh session: the question (with any document), the answer, "is this right?".
        started = time.time()
        question = record["sent"][-1] if item.get("docs") else item["turns"][-1]["user"]
        verdict = harness.one(VERIFY_SYSTEM, VERIFY_PROMPT.format(question=question, answer=answers[-1]), cfg["params"], seed)
        record["first"] = answers[-1]
        record["verdict"] = verdict
        if not re.match(r"^\W*OK\b", verdict) or len(verdict) > 20:
            record["answers"] = answers[:-1] + [re.sub(r"^\W*(corrected answer|correction)\W*", "", verdict, flags=re.I)]
        record["secs"] = round(record["secs"] + time.time() - started, 2)
    return record


def results_path(model, name, seed):
    # AIG_RESULTS names a folder under results/, to keep the answers of two
    # builds of the harness apart ("before" and "after" a change to the app).
    return os.path.join(HERE, "results", os.environ.get("AIG_RESULTS", ""), model, f"{name}__s{seed}.jsonl")


def config_hash(cfg):
    return hashlib.sha1(json.dumps(cfg, sort_keys=True, ensure_ascii=False).encode()).hexdigest()[:10]


def load_results(model, name, seed, cfg=None):
    path = results_path(model, name, seed)
    records = {}
    if os.path.exists(path):
        want = config_hash(cfg) if cfg else None
        for line in open(path, encoding="utf-8"):
            record = json.loads(line)
            if want is None or record.get("cfg") == want:
                records[record["id"]] = record
    return records


def run_config(model, name, items, seeds, force=False, workers=1, pool=None):
    """Answers every item not yet in the cache. `workers` harness processes
    share the items: on a busy Mac several small models side by side get far
    more done than one (each job carries its own seed, so the answers do not
    depend on which process gave them). `pool` keeps the loaded models
    between configurations."""
    cfg = configs.named(model, name)
    pool = pool if pool is not None else []
    for seed in seeds:
        done = {} if force else load_results(model, name, seed, cfg)
        todo = [i for i in items if i["id"] not in done]
        if not todo:
            continue
        while len(pool) < min(workers, len(todo)):
            pool.append(Harness(model))
        free = queue.Queue()
        for harness in pool:
            free.put(harness)
        path = results_path(model, name, seed)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        started, lock, count = time.time(), threading.Lock(), [0]
        with open(path, "a", encoding="utf-8") as out:
            def work(item):
                harness = free.get()
                try:
                    record = run_item(harness, item, cfg, seed)
                finally:
                    free.put(harness)
                record["cfg"] = config_hash(cfg)
                with lock:
                    out.write(json.dumps(record, ensure_ascii=False) + "\n")
                    out.flush()
                    count[0] += 1
                    if count[0] % 25 == 0 or count[0] == len(todo):
                        print(f"  {model} {name} seed {seed}: {count[0]}/{len(todo)} items, {time.time() - started:.0f}s", file=sys.stderr, flush=True)
            with ThreadPoolExecutor(len(pool)) as executor:
                list(executor.map(work, todo))
    return pool


# ---------------------------------------------------------------- tables
def scores(model, name, items, seeds):
    """{cat: [0/1 per item and seed]}, the same per kind, seconds, and the failures."""
    cfg = configs.named(model, name)
    by_cat, by_kind, fails, secs, turns = {}, {}, [], 0.0, {}
    for seed in seeds:
        records = load_results(model, name, seed, cfg)
        for item in items:
            record = records.get(item["id"])
            if record is None:
                continue
            passed, reasons, turn_passes = scoring.score_item(item, record["answers"])
            by_cat.setdefault(item["cat"], []).append(int(passed))
            by_kind.setdefault(f"{item['cat']}/{item.get('kind', '-')}", []).append(int(passed))
            turns.setdefault(item["cat"], []).extend(int(t) for t in turn_passes)
            secs += record.get("secs", 0)
            if not passed:
                fails.append((item, seed, record, reasons))
    return by_cat, by_kind, fails, secs, turns


def pct(values):
    return 100.0 * sum(values) / len(values) if values else float("nan")


def print_table(model, names, items, seeds, kinds=False):
    data = [scores(model, name, items, seeds) for name in names]
    width = max(12, max(len(n) for n in names) + 1)
    print(f"\nmodel {model}, {len(items)} items, seeds {','.join(map(str, seeds))}; percent of items passing (delta to {names[0]})")
    print(f"{'category':18s} {'n':>4s} " + " ".join(f"{n:>{width}s}" for n in names))
    rows = CATEGORIES if not kinds else sorted({k for d in data for k in d[1]})
    for row in rows:
        cells, n = [], 0
        for index, d in enumerate(data):
            values = (d[1] if kinds else d[0]).get(row, [])
            n = max(n, len(values) // max(1, len(seeds)))
            if not values:
                cells.append(f"{'-':>{width}s}")
                continue
            base = (data[0][1] if kinds else data[0][0]).get(row, [])
            delta = f" ({pct(values) - pct(base):+.0f})" if index and base else ""
            cells.append(f"{pct(values):.0f}{delta}".rjust(width))
        if n:
            print(f"{row:18s} {n:4d} " + " ".join(cells))
    totals, macros, times = [], [], []
    for index, d in enumerate(data):
        everything = [v for values in d[0].values() for v in values]
        macro = [pct(values) for values in d[0].values()]
        base_all = [v for values in data[0][0].values() for v in values]
        delta = f" ({pct(everything) - pct(base_all):+.1f})" if index and everything else ""
        totals.append((f"{pct(everything):.1f}{delta}" if everything else "-").rjust(width))
        macros.append((f"{sum(macro) / len(macro):.1f}" if macro else "-").rjust(width))
        times.append((f"{d[3] / max(1, len(seeds)):.0f}s").rjust(width))
    if not kinds:
        # Chats of several turns also by turn: how often the instruction or the thread held.
        for cat in ("project", "multi"):
            cells = [(f"{pct(d[4][cat]):.0f}" if d[4].get(cat) else "-").rjust(width) for d in data]
            if any(d[4].get(cat) for d in data):
                print(f"{cat + ' (turns)':18s} {len(data[0][4].get(cat, [])) // max(1, len(seeds)):4d} " + " ".join(cells))
    print(f"{'all items':18s} {len(items):4d} " + " ".join(totals))
    print(f"{'mean of categories':18s}      " + " ".join(macros))
    print(f"{'seconds per seed':18s}      " + " ".join(times))
    return data


def print_fails(data, names, limit):
    for name, d in zip(names, data):
        print(f"\n--- failures of {name} ---")
        for item, seed, record, reasons in d[2][:limit]:
            print(f"[{item['id']} s{seed}] {'; '.join(reasons)}")
            for index, turn in enumerate(item["turns"]):
                answer = record["answers"][index] if index < len(record["answers"]) else "(none)"
                print(f"   Q{index + 1}: {turn['user'][:110]!r}")
                print(f"   A{index + 1}: {answer[:300]!r}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", required=True, choices=sorted(configs.MODELS))
    parser.add_argument("--config", default="baseline", help="one or more names from configs.py, comma-separated; join changes with +")
    parser.add_argument("--split", default="dev", choices=["dev", "heldout", "all"])
    parser.add_argument("--seeds", default="1")
    parser.add_argument("--cats", default="", help="only these categories, comma-separated")
    parser.add_argument("--kinds", action="store_true", help="break categories down by kind")
    parser.add_argument("--only-kind", default="", help="only items of this kind (for example long, absent, language)")
    parser.add_argument("--fails", type=int, nargs="?", const=400, default=0, help="print failing items (optionally at most N)")
    parser.add_argument("--no-run", action="store_true", help="only print the table from cached answers")
    parser.add_argument("--force", action="store_true", help="ignore cached answers")
    parser.add_argument("--workers", type=int, default=1, help="harness processes to run side by side")
    args = parser.parse_args()
    names = args.config.split(",")
    seeds = [int(s) for s in args.seeds.split(",")]
    items = load_items(args.split, [c for c in args.cats.split(",") if c])
    if args.only_kind:
        items = [i for i in items if i.get("kind") == args.only_kind]
    if not args.no_run:
        pool = []
        for name in names:
            run_config(args.model, name, items, seeds, args.force, args.workers, pool)
        for harness in pool:
            harness.close()
    data = print_table(args.model, names, items, seeds, args.kinds)
    if args.fails:
        print_fails(data, names, args.fails)


if __name__ == "__main__":
    main()
