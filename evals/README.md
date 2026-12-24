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
- `configs.py`: named configurations. `app` is the app as it is now: the
  harness puts every prompt together with the app's own sources (see "The
  app's own code" below). `baseline` is the app as it shipped in 3.6:
  `MLXService.basePrompt` / `compactBasePrompt`, the language rule,
  `TurnContext`'s note in front of each message, `DocumentIndex`'s passage
  format, the persona slot for project instructions,
  `MemoryStore.promptBlock` for remembered facts, and the app's sampling per
  model size. Every other name is one change; join changes with `+`.
- `run.py`: runs a model with one or more configurations and prints the
  table. Answers are cached under `results/<model>/<config>__s<seed>.jsonl`.
- `results/`: the answers behind `RESULTS.md`.

## Running

Build the harness once. `setup.sh` copies the app's sources that decide
what a model reads into the harness package and compiles them next to its
own, so they are the app's code, not a copy:

    zsh <harness folder>/setup.sh <repo root>            # /tmp/harness/dd, Debug
    zsh <harness folder>/setup.sh <repo root> Release    # /tmp/harness/ddr, much faster answers
    export AIG_HARNESS=/tmp/harness/ddr/Build/Products/Release/harness

Run it again after changing any of those sources.

Then:

    python3 evals/run.py --model 0.8b --config baseline --split all
    python3 evals/run.py --model 2b --config baseline,ship,app --split heldout --seeds 1,2
    python3 evals/run.py --model 0.8b --config baseline --no-run --fails    # what failed, from the cache
    python3 evals/run.py --model 2b --config baseline,ship --kinds --no-run  # by kind of item

`--model` is one of `0.8b`, `2b`, `12b`, `27b` (folders under
`$AIG_MODELS`, default `~/Developer/models/mlx-community`). `--workers 3`
runs three harness processes side by side. Each job carries its seed
(`--seeds 1,2,3`), so a run can be repeated: same harness build, same model
files, same seed, same answers.

A process started from a background shell on macOS may be throttled; if a
run crawls, start it from a terminal or with `launchctl submit`.

## The app's own code

Three kinds of configuration:

- `baseline`: the prompts of 3.6, rebuilt in `run.py` from the strings in
  `configs.py`.
- `ship` (and every other name): changes to them, also put together by
  `run.py`. This is how the wording in `RESULTS.md` was found: fast to
  vary, but an emulation of what the app would do.
- `app`: no prompt is made in Python at all. `run.py` sends what a chat
  has (the question of each turn, the project's instructions, the
  remembered facts, earlier chats, the document passages, earlier
  messages) and the harness asks the app's sources for the rest:
  `PromptBuilder.build` for the system prompt and the per-turn note,
  `TurnPrompt.body` and `TurnPrompt.assemble` for the passages, the
  document lead and the order of the notes, `TurnContext.note` for the
  short note, `PeopleGuard.applies` and `PeopleGuard.resolve` for the
  people guard, `ChatRecall.Index.search` for which earlier exchanges come
  along, `SamplingRules` for temperature, top-p and repetition penalty,
  and `PromptBuilder.Tier.tier` for the model's tier (from the size of
  its folder and its name). The result file keeps the system prompt, the
  tier, the temperature and the facts named as used, so a run can be read.

`ship` and `app` should agree: when they do not, either the app does not
do what was measured, or it does something better that should be measured
on purpose. (On the held-out items they send the same text for 88 of 89
items; the 89th is in `RESULTS.md`.)

What `app` does not run: the app's own answers before the model
(`AnswerPipeline`: memory commands, document lookups, sums, the date),
the checks on the answer afterwards (`AnswerPostProcessor`), document
retrieval (the items carry their passages) and the summary of a long chat
(`ChatContextStore`; the items are short enough that the app would not
summarise them either). The last two are what the scenarios below run.

## Scenarios

Three runs that are whole chats rather than single items, with more of
the app's own code in them than the `app` configuration has. They have
their own harness build and their own scripts:

    zsh evals/harness/setup.sh <harness folder>     # builds /tmp/harness-scenarios (Release)
    python3 evals/scenarios/projects.py --model 0.8b,2b --seeds 1,2,3
    python3 evals/scenarios/longchat.py --model 0.8b,2b --seeds 1,2,3 --show
    python3 evals/scenarios/discipline.py --model 2b --seeds 1,2 --fails

The scenario build answers the `app` jobs of `run.py` as well, so it is
the only one that has to be built: set
`AIG_HARNESS=/tmp/harness-scenarios/ddr/Build/Products/Release/harness`
for both.

`evals/harness/setup.sh` takes the harness folder's sources as they are,
adds `EvalScenarios.swift`, `EvalChat.swift` and `ScenarioStubs.swift` from
`evals/harness/` and these sources of the app: `ChatContextStore`,
`DocumentIndex` (with `DocumentFacts`), `TurnDocuments`. It builds in a folder of its own and
reuses the packages `/tmp/harness` has already fetched, so nothing is
downloaded. The scripts start the harness with a home folder of its own
(`CFFIXED_USER_HOME`): `DocumentIndex` stores documents under Application
Support, and an evaluation's files do not belong in this Mac's.

- `scenarios/projects.py`: two projects (one English, one German), each
  with instructions, three notes and two files, and 27 questions that
  need the instructions, a note, a file, a file asked for in other words
  than it uses, the list of files, two of them together, none of it, or
  something that is in none of them. Every question is a new chat of the
  project: the passages are retrieved by `DocumentIndex.context` through
  `TurnDocuments`, as in `ChatViewModel.perform`. `--variants` compares the
  list of the project's files in the system prompt (`none`, `names`,
  `openings`); what ships is `PromptTemplates.english`'s `projectDocuments`.
- `scenarios/longchat.py`: a chat of 43 turns in a 4,096-token window, in
  English and in German. The rolling summary is `ChatContextStore.prepare`
  with the loaded model as its summariser; sessions are kept, restarted
  and retired as `ChatViewModel.perform` and `MLXService` do it. It checks
  that what the user said in turns 2 to 6 is answered in turns 40 to 43,
  lists every name or number in a summary that is nowhere in the turns it
  covers, and reports what the summaries cost in time. `--chat b` is a
  second chat that nothing was tuned on (a name and a trade, an allergy,
  a decision with its price, and a date the user corrects).
- `scenarios/discipline.py`: context discipline, 76 turns in six settings
  (a project with instructions, notes and files and seven remembered
  facts; a chat with a document attached to it; remembered facts alone; a
  German project). 42 of the turns have nothing to do with any of that
  ("Describe a morning walk along the harbour of Lindau.", "What is the
  capital of Portugal?") and pass when the answer has none of the chat's
  leak terms (prices, opening hours, names, the dog, the diet), is not a
  refusal and, for a fact, is right; 34 need a note, a file or a fact and
  pass when the answer has it. `--options` takes wordings to try in place
  of the app's (`EvalChat.swift`, `ChatOptions`), `--variant` names their
  cache, `--compare` puts cached variants side by side.

- `scenarios/coined.py`: names somebody made up against names that only
  look like it. 99 made-up names (a stage name of four words joined by
  hyphens, a band nobody founded, one made-up word; thirteen languages)
  and 143 real ones (Rolls-Royce, Baden-Württemberg, Winnie-the-Pooh,
  Mund-Nasen-Schutz), each asked about with "tell me about", through the
  harness's app mode (`PeopleGuard` with `UnknownSubject`). It counts
  made-up names that were answered with anything but "I do not know it"
  and real names the app refused. `coined_set.py` has the names in two
  sets: the one the rule was chosen on, and a second one written before
  anything was run on it. `--listed` puts every name into the user's word
  list. `evals/harness/EvalAppMode.swift` is the harness folder's app mode
  with the word list and the question about such a name on every tier;
  `setup.sh` builds with it.

`AIG_SCENARIO_RESULTS=<name>` keeps the answers of another build of the
harness in `evals/results/<name>`, for a before and after; `AIG_RESULTS=<name>`
does the same for `run.py`.

What the scenarios do not run: the app's own answers before the model
(`AnswerPipeline`) and the checks on the answer afterwards
(`AnswerPostProcessor`), as for `app`; answers are cut at 220 and 160
tokens.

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
