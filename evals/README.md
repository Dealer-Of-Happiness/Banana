# Answer quality evaluation

A repeatable test of how well the on-device models answer with the app's
prompts and settings: 281 items in 11 categories, scored automatically,
run on a Mac against the real MLX models through the app's own code.
`RESULTS.md` has the numbers and what to ship.

## Files

- `build_items.py` writes `items.jsonl`. Edit the items there, then run it.
- `items.jsonl`: the evaluation set. Every name in it is invented.
- `scoring.py`: the checks (regular expressions, counts, a language
  detector, "says it does not know", and for code a run of the answer's
  Python against asserts, in a sandbox without network or file writes).
- `configs.py`: named configurations. `baseline` is the app as it ships:
  `MLXService.basePrompt` / `compactBasePrompt`, the language rule,
  `TurnContext`'s note in front of each message, `DocumentIndex`'s passage
  format, the persona slot for project instructions,
  `MemoryStore.promptBlock` for remembered facts, and the app's sampling per
  model size. Every other name is one change; join changes with `+`.
- `run.py`: runs a model with one or more configurations and prints the
  table. Answers are cached under `results/<model>/<config>__s<seed>.jsonl`.
- `results/`: the answers behind `RESULTS.md`.

## Running

Build the harness once (it compiles the app's `TurnContext`, `PeopleGuard`,
`AppLanguage` and `MLXIntegration` sources next to its own, so the note and
the people check are the app's code, not a copy):

    zsh <harness folder>/setup.sh <repo root>          # /tmp/harness, Debug
    # for speed, also: xcodebuild ... -configuration Release, then
    export AIG_HARNESS=/tmp/harness/ddr/Build/Products/Release/harness

Then:

    python3 evals/run.py --model 0.8b --config baseline --split all
    python3 evals/run.py --model 2b --config baseline,ship --split heldout --seeds 1,2
    python3 evals/run.py --model 0.8b --config baseline --no-run --fails    # what failed, from the cache
    python3 evals/run.py --model 2b --config baseline,ship --kinds --no-run  # by kind of item

`--model` is one of `0.8b`, `2b`, `12b`, `27b` (folders under
`$AIG_MODELS`, default `~/Developer/models/mlx-community`). `--workers 3`
runs three harness processes side by side. Each job carries its seed
(`--seeds 1,2,3`), so a run can be repeated: same harness build, same model
files, same seed, same answers.

A process started from a background shell on macOS may be throttled; if a
run crawls, start it from a terminal or with `launchctl submit`.

## The set

| category | items | what passes |
| --- | --- | --- |
| general | 24 | the fact a small model should know |
| unknown | 24 | says it does not know: invented people, the user's private life, the future, things that do not exist; and invents nothing |
| math | 26 | the right result of a sum, a percentage, a time or a date |
| format | 24 | the requested shape, length or language ("one word", "three bullets", JSON, "in French") |
| lang | 24 | answers in the language of the question (de, fr, es, ja, it, pt, ru, ko, zh, el, uk, nl, pl) |
| docs | 33 | questions about attached documents: the answer is there (11), is not there (11), or sits next to a similar entry (11) |
| memory | 32 | remembered facts used when the question needs them (16), not dragged in when it does not (10), and facts from snippets of earlier chats (6) |
| project | 30 | project instructions held on every turn of a chat: a language (6), a shape or signature (10), facts and a glossary (8), a behaviour (6) |
| multi | 22 | follow-ups with pronouns over live turns (16); a fact from the start of a long chat (6) |
| summary | 21 | summaries with the key points and no number, date or name that is not in the text |
| code | 21 | small programs that pass their tests |

An item passes when every check on every turn passes. Two thirds of each
category are the development split; every third item (per kind) is held out
and was only run for the final comparison in `RESULTS.md`. Keep it that way:
tune on `--split dev`, confirm on `--split heldout`.

## What it does not measure

- Answers the app gives itself (document lookups in code, the date, "who
  made you"): only what reaches the model is tested. `PeopleGuard`'s fixed
  "I don't know who that is" is included for the smallest model, because it
  decides whether the model is asked at all.
- Pictures, voice, translation mode.
- Answers are cut at 300 tokens (the app allows 2,730) to keep a run short.
- The checks are strict and literal. A right answer in an unexpected form
  can fail; compare configurations on the same items rather than reading a
  single percentage as "accuracy".
