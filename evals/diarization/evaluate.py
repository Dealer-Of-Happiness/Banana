#!/usr/bin/env python3
"""Score diarization output against the synthetic ground truth.

Usage: evaluate.py AUDIO_DIR OUT_DIR
Reads OUT_DIR/<name>.<variant>.json (fluidaudiocli lseend --output) and
AUDIO_DIR/<name>.truth.json. Prints, per file and variant:
  speakers found (with at least 1 s of speech) vs. real,
  DER (missed + false alarm + wrong speaker, over real speech time, no collar),
  the share of real speech time given to the right speaker,
  and the share of turns whose majority label is the right speaker.
"""
import glob, itertools, json, os, sys

AUDIO, OUT = sys.argv[1], sys.argv[2]
STEP = 0.01


def frames(segments, key_s, key_e, key_spk, total):
    n = int(total / STEP) + 1
    grid = [set() for _ in range(n)]
    for s in segments:
        a, b = int(s[key_s] / STEP), int(s[key_e] / STEP)
        for i in range(max(a, 0), min(b, n)):
            grid[i].add(s[key_spk])
    return grid


rows = []
for path in sorted(glob.glob(os.path.join(OUT, "*.json"))):
    base = os.path.basename(path)[:-5]
    name, variant = base.rsplit(".", 1)
    truth = json.load(open(os.path.join(AUDIO, name + ".truth.json")))["turns"]
    pred = json.load(open(path))
    total = max(pred["durationSeconds"], truth[-1]["end"]) + 0.5
    tg = frames(truth, "start", "end", "speaker", total)
    pg = frames(pred["segments"], "startTimeSeconds", "endTimeSeconds", "speakerIndex", total)

    activity = {}
    for s in pred["segments"]:
        activity[s["speakerIndex"]] = activity.get(s["speakerIndex"], 0) + s["durationSeconds"]
    found = sorted(k for k, v in activity.items() if v >= 1.0)
    real = sorted({t["speaker"] for t in truth})

    # Best one-to-one mapping of predicted to real speakers.
    best = None
    preds = sorted(activity)
    slots = preds + [None] * max(0, len(real) - len(preds))
    for perm in itertools.permutations(slots, len(real)):
        mapping = {p: r for p, r in zip(perm, real) if p is not None}
        correct = sum(1 for t, p in zip(tg, pg) if t and any(mapping.get(x) in t for x in p))
        if best is None or correct > best[0]:
            best = (correct, mapping)
    correct, mapping = best

    speech = sum(1 for t in tg if t)
    missed = sum(1 for t, p in zip(tg, pg) if t and not p)
    false_alarm = sum(1 for t, p in zip(tg, pg) if not t and p)
    confusion = sum(1 for t, p in zip(tg, pg) if t and p and not any(mapping.get(x) in t for x in p))
    der = (missed + false_alarm + confusion) / speech

    turns_right = 0
    wrong_turns = []
    for index, t in enumerate(truth):
        votes = {}
        for i in range(int(t["start"] / STEP), int(t["end"] / STEP)):
            for x in pg[i]:
                votes[x] = votes.get(x, 0) + 1
        label = max(votes, key=votes.get) if votes else None
        if mapping.get(label) == t["speaker"]:
            turns_right += 1
        else:
            wrong_turns.append((index, t["speaker"], round(t["end"] - t["start"], 1)))
    rows.append((name, variant, len(found), len(real), der, correct / speech, turns_right, len(truth), wrong_turns))

print(f"{'file':<11}{'variant':<10}{'spk found/real':<16}{'DER':<8}{'time right':<12}{'turns right':<13}wrong turns (index, speaker, seconds)")
for name, variant, found, real, der, right, tr, tn, wrong in rows:
    print(f"{name:<11}{variant:<10}{str(found) + '/' + str(real):<16}{der * 100:5.1f}%  {right * 100:5.1f}%      {tr}/{tn:<10} {wrong}")
