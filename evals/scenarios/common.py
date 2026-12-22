"""Shared by the scenario runs (projects.py, longchat.py): the harness process,
the models, and where answers are cached.

The harness is the one built by evals/harness/setup.sh (it has the scenario
jobs): AIG_HARNESS, default /tmp/harness-scenarios/ddr/Build/Products/Release/harness.
"""
import json, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
EVALS = os.path.dirname(HERE)
sys.path.insert(0, EVALS)
import configs, scoring  # noqa: E402,F401

HARNESS = os.environ.get("AIG_HARNESS", "/tmp/harness-scenarios/ddr/Build/Products/Release/harness")
MODEL_ROOT = os.environ.get("AIG_MODELS", os.path.expanduser("~/Developer/models/mlx-community"))
# AIG_SCENARIO_RESULTS names another folder under evals/results, to keep the
# answers of two builds of the harness apart ("before" and "after" a change).
RESULTS = os.path.join(EVALS, "results", os.environ.get("AIG_SCENARIO_RESULTS", "scenarios"))


class Harness:
    """One harness process with a model loaded; a JSON job in, a JSON result out."""

    def __init__(self, model):
        path = os.path.join(MODEL_ROOT, configs.MODELS[model]["dir"])
        if not os.path.isdir(path):
            sys.exit(f"model folder not found: {path}")
        if not os.path.exists(HARNESS):
            sys.exit(f"harness not built: {HARNESS} (zsh evals/harness/setup.sh <harness folder>)")
        self.log = open(f"/tmp/aig-scenario-{model}-{os.getpid()}-{id(self)}.err", "w")
        # A home of its own: the app's DocumentIndex keeps documents under
        # Application Support, and an evaluation's files have no business in
        # the real one of this Mac.
        self.home = tempfile.mkdtemp(prefix="aig-scenario-home-")
        env = dict(os.environ, SERVE="1", CFFIXED_USER_HOME=self.home)
        self.process = subprocess.Popen([HARNESS, path, "vlm"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=self.log, text=True, encoding="utf-8", env=env)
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

    def close(self):
        self.process.stdin.close()
        self.process.wait(timeout=60)


def cache_path(model, name):
    folder = os.path.join(RESULTS, model)
    os.makedirs(folder, exist_ok=True)
    return os.path.join(folder, name + ".jsonl")


def load_cache(path):
    done = {}
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            if line.strip():
                row = json.loads(line)
                done[row["key"]] = row
    return done


def append_cache(path, row):
    with open(path, "a", encoding="utf-8") as out:
        out.write(json.dumps(row, ensure_ascii=False) + "\n")
