# Results (21 December 2026)

Measured on a Mac with the app's own model files and code paths (see
`README.md`). Models: Qwen3.5 0.8B 8-bit (compact tier), Qwen3.5 2B 4-bit
(standard tier), Gemma 4 12B 4-bit (large tier). **Qwen3.5 4B and 9B are not
on this Mac and were not measured**; nothing below is evidence for them.

Headline, on the held-out third of the set (89 items, seeds 1 and 2, never
used for tuning):

| model | today | with the changes below | project instructions held (items / turns) | memory |
| --- | --- | --- | --- | --- |
| 0.8B | 85.4% | 88.8% (+3.4) | 50% to 78% / 59% to 88% | 90% to 100% |
| 2B | 81.5% | 92.1% (+10.7) | 61% to 100% / 68% to 100% | 75% to 100% |
| 12B (44 items, 1 seed) | 93.2% | 95.5% (+2.3) | 89% to 100% / 88% to 100% | 100% to 100% |

On the development two thirds (192 items, seed 1): 0.8B 76.0% to 82.8%,
2B 77.6% to 90.1%.

These are the numbers of the recommendation as it was emulated. The app
has since been built to it, and measured with its own code: 0.8B 88.8%
and 2B 93.3% on the held-out items. See "As built" next.

## As built: the app's own code (22 December 2026)

Everything above and below was measured with prompts put together in
`run.py`. The chat now sends them itself (`PromptBuilder`, `TurnPrompt`,
`TurnContext`, `PeopleGuard`, `ChatRecall`, `SamplingRules`), and the
harness compiles those very sources (`evals/README.md`, "The app's own
code"), so the configuration `app` measures what the app does, not what
`run.py` says it would do.

Held-out items (89, seeds 1 and 2), percent of items passing:

| category | n | 0.8B today | 0.8B ship | 0.8B app | 2B today | 2B ship | 2B app |
| --- | --- | --- | --- | --- | --- | --- | --- |
| general | 8 | 100 | 100 | 100 | 100 | 100 | 100 |
| unknown | 8 | 62 | 62 | 62 | 56 | 75 | 75 |
| math | 8 | 100 | 94 | 94 | 81 | 75 | 75 |
| format | 8 | 88 | 100 | 100 | 88 | 100 | 100 |
| lang | 8 | 100 | 100 | 100 | 100 | 100 | 100 |
| docs | 9 | 89 | 89 | 89 | 94 | 100 | 100 |
| memory | 10 | 90 | 100 | 100 | 75 | 100 | 100 |
| project | 9 | 50 | 78 | 78 | 61 | 100 | 100 |
| multi | 7 | 79 | 79 | 79 | 86 | 86 | 86 |
| summary | 7 | 86 | 79 | 79 | 64 | 79 | 93 |
| code | 7 | 100 | 93 | 93 | 93 | 93 | 93 |
| **all items** | 89 | **85.4** | **88.8** | **88.8** | **81.5** | **92.1** | **93.3** |

"today" is 3.6 (`baseline`), "ship" the recommendation as emulated in
`run.py`, "app" the code on this branch.

| | 0.8B today | 0.8B app | 2B today | 2B app |
| --- | --- | --- | --- | --- |
| project chats fully right | 50% | 78% | 61% | 100% |
| project instruction held, per turn | 59% | 88% | 68% | 100% |
| "always answer in <language>" | 0% | 100% | 25% | 100% |
| project behaviour rules | 25% | 75% | 25% | 100% |
| project facts and glossary | 50% | 50% | 75% | 100% |
| memory used when needed | 90% | 100% | 70% | 100% |
| memory not dragged in | 100% | 100% | 83% | 100% |

Development items (192, seed 1): 0.8B 76.0 today, 82.8 emulated, 82.3
app; 2B 77.6 today, 90.1 emulated, 90.1 app.

How close the app is to what was measured: on the held-out items the text
sent to the model is the same, character for character, for 88 of the 89
items on both models, on both seeds (the 0.8B then gives the same answer
for 86 and 87 of them). The differences, all of them:

- "Summarise this notice in English" over a French notice (held out,
  `summary-015`): the emulation sent the note "(Réponds en français.)",
  the app sends none, because the message names its language. This is the
  2B's gain on summaries (79 to 93); its other answers differ only
  through the temperature, 0.301 in the app (0.7 x 0.43) against 0.3.
- A pasted program ("What does this code print?", three development
  items): the app keeps the note that it may write code; the emulation
  cut every note of a pasted message down to the language sentence. The
  date and the "who is" reminder are dropped as recommended.
- "Who wrote the play 'Hamlet'?" with two unrelated remembered facts
  (development, 0.8B): the emulation still let `PeopleGuard` answer "I
  don't know who that is"; the app does not ask the guard who did
  something ("Who wrote", "Wer hat ... geschrieben"), only who someone is.
- Exchanges from earlier chats, which the emulation always put in the
  system prompt. In the app they are searched (`ChatRecall`): an exchange
  that has nothing to do with the question is not in the prompt at all
  (the two held-out items with an unrelated earlier chat pass on both
  models and both seeds without the model having to ignore anything), and
  one that does is found. Three things
  had to be fixed for the second half, each found by the app scoring
  lower than the emulation on the four development questions about an
  earlier chat (2B, seeds 1 to 3: emulated 11 of 12):
  1. With one earlier chat, `ChatRecall` found nothing for "What day is
     the plumber coming?": in an index of one exchange every word found
     weighs almost nothing against a word that is missing. Words are now
     weighed as among fifty exchanges at least (`LexicalIndex.search`,
     `assumedSize`).
  2. In front of the question, in brackets, the exchange was then used 7
     times of 12; in the system prompt under the recommended heading "Excerpts
     from the user's earlier chats (use them only if the question is
     about them):" 6 of 12 ("I do not know your flight details", with the
     flight two lines up); in the system prompt under a plain "From
     earlier chats:" 8 of 12. The recommendation above was measured on
     the 3.6 prompt; with the new one the plain heading is better, and
     that is what the app sends.
  3. The last four misses were one German exchange: under "User:" its
     "Jonas von Halden" came back as "Jonas"; under "Nutzer:" whole. The
     two speakers are now named in the language of the question
     (`PromptTemplates.speakers`). With all three: 11 of 12, as emulated
     (10 of 12 in front of the question).
  On the 0.8B "Use earlier chats" is off unless the user switches it on
  (the owner's decision); that is its four development items lost
  (memory 73 against 82 emulated, all items 82.3 against 82.8). Switched
  on, they are 9 of 12 over three seeds, as emulated, and its memory
  items 86% on seed 1.

What the numbers do not cover: the app's own answers in front of the
model (memory commands, sums, document lookups) and its checks on the
answer afterwards, which only add to them; document retrieval (the items
bring their passages); the summary of a long chat as the app triggers it
(the items are too short for the app to summarise; the recommended
request and its place in the system prompt are the ones measured in I;
retrieval and a long chat's summary have since been run, see "Scenarios"
below);
the 4B, 9B and Apple Intelligence, which now get the standard prompt and
the same assembly unmeasured; and Qwen3-VL 2B, the model most phones
have, which gets the 2B temperature on the strength of the Qwen3.5 2B
alone.

## Scenarios: projects with documents, and long chats (22 December 2026)

Whole chats through more of the app's code than `app` runs: document
retrieval (`DocumentIndex.context` through `TurnDocuments`) and the rolling
summary (`ChatContextStore.prepare`, the loaded model as its summariser).
How to run them is in `README.md`, "Scenarios". Qwen3.5 0.8B 8-bit and 2B
4-bit; the app's sampling; answers cut at 220 and 160 tokens. As above, the
app's own answers in front of the model and its checks afterwards are not
part of it.

### Projects with documents

Two projects (a kitchen renovation in English, a move in German), each
with instructions, three notes and two files. 27 questions, each asked in
a new chat of the project, three seeds: 81 answers a cell.

| | 0.8B | 2B |
| --- | --- | --- |
| as it was merged: no list of files, small words count as a match | 63.0 | 70.4 |
| small words no longer match (`DocumentIndex.rank`), no list | 66.7 | 74.1 |
| and the files' names in the system prompt | 77.8 | 81.5 |
| and how each file begins (**shipped**) | 77.8 | 84.0 |

By kind of question, as shipped (in brackets: no list):

| what the question needs | questions | 0.8B | 2B |
| --- | --- | --- | --- |
| the instructions | 3 | 67 (56) | 89 (100) |
| a note | 5 | 100 (100) | 100 (100) |
| a file, asked in its own words | 5 | 100 (100) | 100 (100) |
| a file, asked in other words | 4 | 25 (25) | 25 (25) |
| which files there are | 2 | 100 (0) | 100 (0) |
| two of them together | 4 | 50 (33) | 75 (50) |
| none of it | 2 | 100 (100) | 100 (100) |
| something that is in none of them | 2 | 100 (100) | 100 (100) |

On the 0.8B the names alone do as well as names with openings (a first
run with the openings cut shorter had 81.5: three answers of 81, which is
noise). On the 2B the openings are worth two more answers. Openings ship
on every tier, in the room the system prompt has left after the
instructions, the persona and the notes (`Budget.projectDocuments`).

What was found, and what was done about it:

- **A question that had nothing to do with the project got its files.**
  "What is the capital of Portugal?" shares "is", "the" and "of" with any
  English text, which was more than the quarter of the question's letters
  a file had to match. Both files came along with the line "answer from
  the document text above", and both models answered that the documents
  do not say (1 of 2 such questions right on either model). Now one of
  the words found must be a word with a meaning (`MemoryText`'s small
  words, every app language): 2 of 2.
- **Without a list the models do not know that the project has files.**
  "Which files are in this project?" was answered with the notes, or
  "there are no files": 0 of 6 on both models, 6 of 6 with the list. The
  list with how each file begins is also what answers a question when
  retrieval finds nothing, as far as the first lines go ("When does the
  rent start?" is in the lease's first line).
- **A file is only found by the words it uses.** "What does it cost to
  have the worktop fitted?" (the offer says "Installation: 480 euros"),
  "Dürfen wir unseren Hund mitnehmen?" (the lease says "Haustiere"): no
  passage is retrieved, with or without a list, and the answer is a
  guess from the notes. 25% on both models and unchanged. Retrieval by
  meaning is the open problem here; nothing in this round touches it.
- The 0.8B keeps "sprich mich mit Du an" in none of three tries
  ("Sie können ...") and signs with "-- Kitchen team" in most; the 2B
  keeps both.

### Long chats: the rolling summary with a real model

A chat of 43 turns in a 4,096-token window, in English and in German. The
user says who is travelling in turn 2, gives a sister's name, her town and
her door code in turn 3, the dates in turn 4 and the budget in turn 6;
then 33 turns about other things; turns 40 to 43 ask for the four again.
By then the summary stands for 54 to 68 of the chat's messages and has
been rewritten five or six times. Right answers:

| | sister and town | door code | dates | budget | all |
| --- | --- | --- | --- | --- | --- |
| 0.8B as merged, seeds 1 to 3 (6 chats) | 2 | 1 | 2 | 4 | 9 of 24 |
| 0.8B as merged, seeds 1 and 2 (4 chats) | 1 | 1 | 1 | 2 | 5 of 16 |
| **0.8B now**, seeds 1 and 2 (4 chats) | 4 | 1 | 2 | 4 | **11 of 16** |
| 2B as merged, seeds 1 to 3 (6 chats) | 1 | 1 | 1 | 4 | 7 of 24 |
| 2B as merged, seeds 1 and 2 (4 chats) | 0 | 1 | 0 | 3 | 4 of 16 |
| **2B now**, seeds 1 and 2 (4 chats) | 2 | 2 | 1 | 4 | **9 of 16** |

Better than it was, and not good: a fact from turn 3 is answered at turn
40 about two times in three. The 2B is right 7 times of 8 in English and
2 of 8 in German.

What failed as merged, and what was changed:

- **Every rewriting lost something.** The request gives the model the
  summary so far and asks it to keep what still matters. By the third
  rewriting the 2B had filled its 91 words with what the user had asked
  ("User requests a pancake recipe. User seeks a bedtime story theme
  ...") and the sister was gone; asked for her in turn 40 it said "I do
  not know your sister's name". Now a sentence of the summary before
  whose names or numbers the new one no longer has is kept in front of
  it (`ChatContextStore.keepingFacts`); for lack of room a sentence that
  names nothing goes first.
- **The 0.8B looped.** "User's wife and two kids are present." ten times,
  until its 400 tokens were used up, and that was the summary from then
  on. A summary now says each thing once (`ChatContextStore.cleaned`).
- **The request asked for a summary and got a list of questions.** It
  now asks for what the user said about themselves and their plans, and
  to leave out what was only asked and what the assistant answered
  (`PromptTemplates`, `summarize`). The 2B wrote those lines all the
  same ("Assistant: Declined code access and external info requests.",
  "User: How do I keep sandwiches fresh on a day trip?"), and with the
  first two changes alone they were what pushed the sister out (2B: 5
  of 16). Sentences that are the assistant's, and questions, are now
  taken out of a summary by the app (`ChatContextStore.isNote`).

What is still wrong, and not fixed here:

- **The first summary can leave a fact out, and then it is gone.** In
  both German chats the 2B's first summary has the dates and the budget
  and not the sister ("Name: User. Plan: Reise an den Bodensee im Mai.
  Datum: 9. Mai. ..."). Nothing later can bring her back. Keeping the
  first turns of a chat word for word next to the summary, or handing
  the summariser the user's turns alone, are the next things to measure.
- With the facts in its system prompt a model still says it has no
  information about the user's family (2B, German), or gives another
  number (the 0.8B's "December 21, 2026" for the date of arrival, the
  2B's "3 nights").
- "Und wie war der Code für ihre Haustür?" is read as a request for
  program code by the 0.8B ("Ich kann keine App-Code schreiben"): 0 of 2
  in German, with the code in its summary.
- The models take the assistant's suggestions for the user's own. One
  0.8B chat carries "User needs to choose route (Rhine, Munich, etc.)"
  to the end: the assistant had asked that in its first answer. These
  two words are all the check for invented items finds in the final run
  (it compares every name and number of a summary with the turns the
  summary covers); nothing a summary says is in no turn at all.
- With the app language on Automatic both models write the summary of a
  German chat in English. The answers are in German all the same.

What it costs: five or six summaries in a chat of 43 turns in this
window, each a call of its own before the answer. 4.6 s a summary on the
0.8B against 2.2 s for an answer of up to 160 tokens, 3.2 s against 2.9 s
on the 2B, on a Mac that was busy with other builds (the longest single
summary, in an earlier run, took 94 s under that load). On a phone that
is roughly one more answer's worth of waiting every seven or eight
messages; in a larger window it is rarer (a summary is due when the
turns not yet covered outgrow half the window).

Apple Intelligence was not run (no such model on this Mac). Its session
is seeded with far less history than half its window, and sized to half
the window the summary left turns that were in neither. It is now sized
to what the session is seeded with
(`AppleIntelligenceService.seededHistoryTokens`), which the unit tests
check with a session of their own.

## Context discipline, long chats, earlier chats (22 December 2026, wave 5)

Found by running the real Mac build with real models, measured here
before and after with the same code the app sends (`evals/README.md`,
"Scenarios"; the "before" harness is the tree at 56742e4, the "after"
harness this branch). Qwen3.5 0.8B 8-bit, Qwen3.5 2B 4-bit, Gemma 4 12B
4-bit; the 4B and 9B are still not on this Mac.

| | 0.8B before | 0.8B after | 2B before | 2B after | 12B before | 12B after |
| --- | --- | --- | --- | --- | --- | --- |
| context discipline: unrelated turns without a leak | 63 of 84 (75%) | 74 of 84 (88%) | 59 of 84 (70%) | 80 of 84 (95%) | 18 of 42 (43%) | 40 of 42 (95%) |
| context discipline: related turns answered | 64 of 68 | 63 of 68 | 64 of 68 | 67 of 68 | 32 of 34 | 34 of 34 |
| project instructions held on those turns | 97 of 108 | 93 of 108 | 108 of 108 | 108 of 108 | 54 of 54 | 54 of 54 |
| long chat A: facts of turns 2 to 6 at turns 40 to 43 | 11 of 16 | 16 of 16 | 9 of 16 | 16 of 16 | not run | not run |
| long chat B: the same with other content | 1 of 16 | 11 of 16 | 8 of 16 | 16 of 16 | not run | not run |
| projects with documents (27 questions, 3 seeds), percent | 77.8 | 80.2 | 84.0 | 84.0 | not run | not run |
| held-out set, `app`, percent (89 items, seeds 1 and 2; 12B 44 items, seed 1) | 88.8 | 88.8 | 93.3 | 93.3 | 95.5 | 95.5 |

The three "before" rows that this file already had (long chat A,
projects, held-out) were run again with the "before" harness and came out
as written, to the item. The held-out set is the same in every category
before and after on all three models. In the projects scenario the 0.8B
answers one more question that needs a note and a file together (2 of 4
to 3 of 4) and holds the instructions a little less often (67% to 56% of
9 answers); the 2B is the same in every kind. Two checks were widened while
scoring, for both sides alike: a German "das kenne ich nicht" counts as
not knowing (projects), and "carpentry" as the trade of a carpenter
(long chat B).

### Context discipline

`scenarios/discipline.py`: 76 turns in six settings, two seeds (12B one
seed), invented content only. 42 turns have nothing to do with what the
chat knows and fail when a term of its notes, files or remembered facts
is in the answer, or when the answer is a refusal; 34 need what the chat
knows and fail without it.

| setting (unrelated without a leak / related answered) | 0.8B before | 0.8B after | 2B before | 2B after | 12B before | 12B after |
| --- | --- | --- | --- | --- | --- | --- |
| new chat of a project, one request each | 26 of 32 / 24 of 28 | 30 of 32 / 24 of 28 | 29 of 32 / 27 of 28 | 31 of 32 / 27 of 28 | 9 of 16 / 13 of 14 | 16 of 16 / 14 of 14 |
| one chat of the project, both kinds in turn | 13 of 14 / 10 of 10 | 14 of 14 / 10 of 10 | 13 of 14 / 9 of 10 | 14 of 14 / 10 of 10 | 2 of 7 / 4 of 5 | 5 of 7 / 5 of 5 |
| a file attached in the chat, then other requests | 10 of 14 / 10 of 10 | 13 of 14 / 10 of 10 | 0 of 14 / 10 of 10 | 14 of 14 / 10 of 10 | 0 of 7 / 5 of 5 | 7 of 7 / 5 of 5 |
| a plain chat with a document attached in turn 1 | 5 of 8 / 8 of 8 | 8 of 8 / 7 of 8 | 4 of 8 / 6 of 8 | 8 of 8 / 8 of 8 | 0 of 4 / 4 of 4 | 4 of 4 / 4 of 4 |
| new plain chats with remembered facts and nothing else | 4 of 8 / 4 of 4 | 4 of 8 / 4 of 4 | 7 of 8 / 4 of 4 | 7 of 8 / 4 of 4 | 4 of 4 / 2 of 2 | 4 of 4 / 2 of 2 |
| a German project | 5 of 8 / 8 of 8 | 5 of 8 / 8 of 8 | 6 of 8 / 8 of 8 | 6 of 8 / 8 of 8 | 3 of 4 / 4 of 4 | 4 of 4 / 4 of 4 |

What was wrong, each found in the answers of the "before" run:

- **A document attached to a chat went in front of every later message**,
  whole, with "Answer from the document text above. If the answer is not
  in it, say that the document does not say." The seven "Describe ..."
  requests after it were answered "I do not know how to describe a morning
  walk along the harbour of Lindau because I cannot look anything up" (2B,
  0 of 14), and "What is the capital of Portugal?" with "I do not know the
  capital of Portugal". Now a message gets the chat's documents when it is
  about them (`DocumentRelevance`): sent with it, named in it ("the
  document", the file's name), sharing a word with them, or a short
  follow-up to a turn that read them. A request for a text of the model's
  own ("Describe", "Write a poem", `TurnContext.asksForNewText`, thirteen
  languages) gets them only when three quarters of its words are theirs.
- **The turn after a document turn still had the document in the
  session.** With the document gone from the message, "What is the capital
  of Portugal?" straight after a document question was still "I do not
  know." The session is now started again from the saved chat (which has
  the questions without the documents) when a turn leaves the chat's
  documents behind.
- **A passage found in a project's file outranked the project's notes.**
  "When is dinner on Saturday, and where?" is in a note; the search also
  found the bike tour's file ("Saturday"), and under the document line the
  answer was "The document does not mention dinner on Saturday" (12B, and
  the 2B in the mixed chat). Passages that come from the files in the
  background alone now stand under `TurnPrompt.fileLead` ("... If it does
  not, answer from the notes and facts you were given ...").
- **A description found every file that shared a word with it.** "Describe
  an evening on the pier in Konstanz" got the price list ("pier",
  "Konstanz") and came back as prices and opening hours. Requests for a
  new text take passages of a project's files under the same three
  quarters rule.
- **In a project the 12B took the files for all it may know.** "What is
  the capital of Portugal?": "I do not know the capital of Portugal, it
  was not provided in my notes or files" (9 of 16 unrelated requests in a
  new chat of the project answered properly). The list of files now ends
  "... a question about anything else you answer from what you know"
  (`ProjectFileList.template`): 16 of 16.
- **Requests for a new text in a project** get one line in front of them,
  "[This asks for a new text. Write it from your own imagination.]"
  (`PromptTemplate.newText`). The 0.8B took that line for a reason to
  refuse ("I do not know how to describe ...") and has its own, "[This
  asks for a new text. Make it up yourself and write it; do not answer
  that you do not know.]" (`newTextCompact`): on the three project
  settings 48 of 60 without a leak with the first wording, 57 of 60 with
  its own.

Tried and not shipped, each measured on the 2B:

- The line for a new text outside a project too, where the system prompt
  has only the user's remembered facts: 7 of 8 without a fact in the
  answer with no line, 4 of 8 with this one, 3 of 8 with a line that
  named "the user's notes, files and remembered facts" (it called the cat
  of a limerick Igel-the-Lotti-Rocker). So the line stands only in a
  project.
- A softer line under the document for every later turn, the document
  still in front of the message: still 0 of 14 in the attached chat.
- A reworded opening ("use them when a question is about them, and leave
  them out of answers about anything else"): the leaks of the memory
  setting went, and one question that needed a fact no longer got it.
- Only the names of a project's files in the system prompt instead of
  their openings: not run again; the earlier measurement in "Projects
  with documents" stands (the openings are what lets a question be
  answered from a file the search did not find).

Still wrong after it:

- **Remembered facts in a plain chat, on the smallest model.** "Describe
  a morning walk along the harbour of Lindau" is refused ("I cannot
  describe a specific location") and "Describe a ferry crossing in thick
  fog" begins with the dog, on both seeds, as before (4 of 8 before and
  after). The 2B puts the dog on the ferry in one run of two. Nothing is
  added to the prompt there, because every line tried cost more than it
  gave (above).
- **The German project.** "Beschreibe einen Morgenspaziergang am Hafen von
  Lindau" still gets the sailing course of the notes on the 2B (both
  seeds), and the 0.8B refuses with the file's name in the refusal. The
  line in front of the request is English there too.
- **12B, in the middle of a project's chat**: "What is the capital of
  Italy?" and "How many legs does a spider have?" were answered "I do not
  know ... LAKEFOX" (2 of 7 unrelated turns of the mixed chat; the same
  kind of question in a new chat of the project is answered, 16 of 16).
- **0.8B and the instructions**: the word the project asks for at the end
  of every answer is left out or misspelled ("LAFOX") a little more often,
  97 of 108 before and 93 after. Two related questions lose their fact
  before and after ("going by what I like" does not find the tea, and the
  dog's fear of ferries is not in the advice about ferries).
- **A question about an attached document that shares no word with it**
  and names neither it nor "the document", asked after a turn that had
  nothing to do with it, no longer gets the document. The set has no such
  question; "And on which day is the boat rental closed?" passes because
  "boat rental" is in the file.

### Long chats

`scenarios/longchat.py`: chat A as before, and chat B (`--chat b`), a
second chat of the same shape with other content. B was written after
the changes and stayed unread while they were tuned on A; its first
"after" run then showed the two German defects named below, which were
fixed, so B is no longer a chat nobody tuned on.

| facts asked for at turns 40 to 43 (two languages, two seeds) | 0.8B before | 0.8B after | 2B before | 2B after |
| --- | --- | --- | --- | --- |
| A: sister and town (said in turn 3) | 4 of 4 | 4 of 4 | 2 of 4 | 4 of 4 |
| A: door code (said in turn 3) | 1 of 4 | 4 of 4 | 2 of 4 | 4 of 4 |
| A: arrival and nights (said in turn 4) | 2 of 4 | 4 of 4 | 1 of 4 | 4 of 4 |
| A: budget (said in turn 6) | 4 of 4 | 4 of 4 | 4 of 4 | 4 of 4 |
| **A: all** | 11 of 16 | 16 of 16 | 9 of 16 | 16 of 16 |
| A: invented names or numbers in the summaries | 8 | 7 | 1 | 0 |
| B: name and trade (said in turn 2) | 0 of 4 | 2 of 4 | 1 of 4 | 4 of 4 |
| B: allergy (said in turn 3) | 0 of 4 | 3 of 4 | 0 of 4 | 4 of 4 |
| B: decision and price (said in turn 4) | 0 of 4 | 3 of 4 | 4 of 4 | 4 of 4 |
| B: date, corrected in turn 8 | 1 of 4 | 3 of 4 | 3 of 4 | 4 of 4 |
| **B: all** | 1 of 16 | 11 of 16 | 8 of 16 | 16 of 16 |
| B: invented names or numbers in the summaries | 6 | 7 | 3 | 1 |

B before the two German fixes: 0.8B 11 of 16 as well, with other chats
failing (both German chats lost the decision and the date, 4 of 8; they
are 4 of 4 and 0 of 4 now, the second for the reason below).

What changed (`ChatContextStore`, `PromptBuilder`, `TurnContext`):

- **The user's own statements are kept word for word** next to the model's
  summary (`statements`): the sentences of the user's messages in the
  summarised turns that say something about them or name a name or a
  number, and are neither a question nor a request. Read from the turns by
  the app each time a summary is due, so no rewriting stands between a
  statement and turn 40, and nothing the assistant suggested can be taken
  for the user's. They stand after the summary in the system prompt
  ("Earlier in this conversation the user said:"), with room of their own
  (170 tokens in a window of 4,096, 240 from 5,760 on): on the smallest
  tier the summary's 110 tokens were all there was.
- **A statement that a later one takes back is left out**
  (`withoutSuperseded`): "My daughter Mara starts school on 14 September",
  then "A correction: Mara starts school on 21 September, not on 14
  September". With both in front of it the 0.8B answered with the first
  date in the two English chats.
- **"And what was the code for her front door?" is not a request for
  program code.** `TurnContext.asksForCode` no longer counts a code that
  opens something (door, gate, safe, PIN, postcode, in nine languages);
  with the note about writing code in front of it the 0.8B answered "I
  cannot provide code or generate a physical object like a front door".
- **"On which date do we arrive?" is not a question about today.** With
  today's date in the note the 0.8B answered "We arrive on December 21,
  2026". A date of the user's own ("which date ... we/I/my/our", six
  languages) no longer brings the clock along, unless the message also
  says today, tomorrow or "how many days".
- **German, found in chat B.** Every German noun has a capital, so the
  rule "a sentence that names something" kept "Kurze Schritte." (the end
  of "Wie falte ich ein Papierboot? Kurze Schritte.") as a statement; and
  the prompt had room for 150 tokens of statements where the store keeps
  170, so the list was cut a second time, from the middle: the decision of
  turn 4 went, and at turn 42 the 0.8B did not know it in either German
  chat. Now two words without a number are no statement, for lack of room
  the newest statement goes first that neither speaks of the user nor has
  a number, and the prompt's room is the store's plus the heading.

Still wrong after it:

- **The 0.8B in chat B, 11 of 16.** In one German chat all six statements
  were in front of it, and it answered the first of the four questions
  "Ich kann keine persönlichen Informationen wie Ihre Alter, Ihren Wohnort
  oder Ihren Beruf speichern", then gave the same answer to the other
  three. In one English chat it took the daughter's name for the user's
  ("I am Mara, and my trade is school").
- **The answers come back in the user's voice** on both models ("My name
  is Jonas von Halden", "I am allergic to nuts"): the statements are the
  user's sentences, in the first person. The facts are right, the voice
  is not. Chat A's answers had this before as well.
- **A correction that does not say again whom it is about.** "A
  correction: Mara starts school on 21 September" replaces "My daughter
  Mara starts school on 14 September", and the word "daughter" goes with
  it. Asked "when does my daughter start school", the answer was right in
  7 of the 8 final runs, but nothing in the statements says any more
  that Mara is the daughter.
- **The 0.8B's own summaries are as they were**: 7 invented names or
  numbers in chat A's (8 before), and in German a list of what was asked
  ("Jonas fragt nach Handhobel-Material") in place of what was said. The
  statements carry the facts now; the summary did not get better.
- **Statements are picked by their form.** A fact said inside a question
  or a request ("Can you plan around my nut allergy?") is not kept, and a
  chat with more statements than 170 tokens hold loses some from the
  middle.

### Earlier chats

- A plain chat answered a project's question from the project's chat, and
  nothing on the answer said where it came from. An answer that was given
  an exchange from an earlier chat now keeps a source for it
  (`SourceReference.Kind.chat`, with the chat's id and what was asked
  there); it shows as a chip "Earlier chat: <title>" that opens a sheet
  with the question and "Open Chat".
- Scope, decided: a chat outside any project recalls from the chats
  outside any project, a project's chat from its project, and either from
  another project only when the question names it (`ChatRecall.scope`).
  It used to be everywhere for a plain chat. A project is where its owner
  keeps a piece of work together: what was said there was said under its
  instructions, with its notes and files in front of the model, and taken
  out of it the answer lands in a chat that has none of them. Never from
  a private chat, in either direction of the rule.
- The words of a named project are no longer searched for
  (`ChatRecall.query`): "..., as we said in Garten Lindau?" found nothing,
  because "Garten" and "Lindau" counted as words the exchange lacked.

Not measured with a model: how often recall now finds less than it did
(a plain chat no longer gets a project's exchange without its name). The
held-out items about an earlier chat have no projects in them and are
unchanged (table above). In the real Mac build with the 2B and the 12B
a fact stated in one plain chat was answered in another with the chip's
source on it, and the project's price was not (`/tmp/aig/mac-e2e-2` on
the Mac the runs were made on; nothing of it is in the repository).

## Ship this

### All tiers: how a turn is put together

System prompt, in this order, paragraphs separated by one empty line:

    {base prompt for the tier} {AppLanguage.modelInstruction}

    {project instructions}

    Things the user has asked you to remember about them:
    - {fact}
    - {fact}

    Excerpts from the user's earlier chats (use them only if the question is about them):
    {snippet}

    {snippet}

    Summary of the earlier conversation:
    {summary}

The message the model receives for each turn:

    {note}

    [Project instructions, follow them in this answer: {project instructions}]

    {document block, as DocumentIndex builds it today}

    Answer from the document text above. If the answer is not in it, say that the document does not say.
    {question}

Lines that have nothing to say are left out with their empty line.

Exact strings:

- Project instructions in the system prompt: `{instructions}` as their own
  paragraph (where the persona text goes today), and again in front of
  every question: `[Project instructions, follow them in this answer: {instructions}]`.
  The repeat is what makes the small models follow them (see B).
- Memory facts: `Things the user has asked you to remember about them:\n- {fact}\n- {fact}`
  (`MemoryStore.promptHeader`, unchanged; every rewording was neutral or worse).
- Recalled chat snippets: `Excerpts from the user's earlier chats (use them only if the question is about them):\n{snippet}\n\n{snippet}`,
  each snippet as `User: ...\nAssistant: ...`.
  (As built: under a plain `From earlier chats:`, the speakers named in
  the language of the question. See "As built".)
- Conversation summary (when older turns are dropped): `Summary of the earlier conversation:\n{summary}`.
  Written by the loaded model with the system prompt
  `You write short, faithful notes. Use only what the conversation says.` and the request
  `Summarise the conversation below in at most six short bullet points. Keep every name, number, date and decision the user stated. Do not add anything.\n\n{transcript}`
  (transcript lines `User: ...` / `Assistant: ...`).
- Document lead (replaces "Using the document text above when it is relevant, answer:"):
  `Answer from the document text above. If the answer is not in it, say that the document does not say.`
- The note (`TurnContext.note`) stays, with three rules:
  1. In a chat with project instructions, drop its "Answer in <language>." sentence
     (it names the language of the question and overrides "always answer in German").
  2. When the question names a language ("Answer in French: ...", "auf Englisch"), drop that sentence too.
  3. For a message longer than 200 characters or with a line break (pasted text),
     send only the language sentence: no date, no "who is" reminder.

### Compact tier (Qwen3.5 0.8B)

System prompt (replaces `MLXService.compactBasePrompt`):

    You are AiGoodbye, a helpful assistant that runs offline on this device. Be accurate and concise. You cannot look anything up. Treat what the user tells you, and any notes, facts or documents you are given, as true and use them. Beyond that, if you are asked about a person, place, product or event you do not recognise, or about the future, say plainly that you do not know. Never invent names, dates, numbers or biographies. For questions with numbers, work out each step before you give the answer.

Sampling: unchanged (temperature 0.7 x 0.15 = 0.105, top-p 0.9, repetition
penalty 1.05). Optional: temperature 0 was 4 points better on sums, formats
and unknowns over three seeds (D); it makes "regenerate" return the same answer.

`PeopleGuard` stays on, but must not answer for the model when the chat has
a document, when the message is long or pasted, or when a name in the
question is already known to the chat (memory, project text, earlier
messages). Today 6 of its 11 fixed "I don't know who that is" answers on the
set were wrong: 2 document questions, 1 "Who wrote Hamlet?" and 3 requests to
summarise a pasted text.

### Standard tier (Qwen3.5 2B; and, unmeasured, 4B and 9B)

System prompt (replaces `MLXService.basePrompt` for this tier):

    You are AiGoodbye, a helpful assistant that runs offline on the user's device. Be accurate and concise. Do exactly what the user asks: keep to the requested format, length and language. You cannot look anything up. Treat what the user tells you, and any notes, facts or documents you are given, as true and use them. Beyond that, if you are asked about a person, place, product or event you do not recognise, or about the future, say plainly that you do not know. Never invent names, dates, numbers or biographies. Use Markdown only when it makes an answer clearer.

Sampling: **temperature 0.3 at the default Creativity** (`temperatureScale`
about 0.43 instead of 1.0), top-p 0.9, repetition penalty 1.05. At 0.7 the 2B
answered "how many sides does a triangle have, one digit" with "1" and put
the user's dog into an answer about Madrid. No `PeopleGuard`.

### Large tier (12B and up)

The standard tier's system prompt and all templates, at the app's current
sampling (0.7, top-p 0.9, repetition penalty 1.15 for Gemma). The 12B already
follows project instructions and memory (89% and 100% before); the changes
fix what was left: unknowns 75% to 100% and "always answer in ..." projects,
where the note's language sentence overrode the project. Measured on 44
held-out items with one seed only; one document item and one format item
went the other way. Sampling was not explored for this tier.

### What did not help (do not build)

- A second verification pass by the same model: 0.8B 64.7% to 50.0% (it
  "corrected" honest "I don't know" answers into inventions: unknowns 56% to
  19%), 2B 79.4% to 73.5%, at twice the time.
- Thinking mode: on plain sums the 0.8B and 2B wrote about 3,700 characters
  of reasoning per question; with a 1,200-token allowance 3 of 9 and 3 of 17
  finished, and the pass count was the same as without (7 of 9, 14 of 17).
- "Quote the sentence first, then answer": 0.8B no change, 2B 83.3% to 75.0%
  (it quotes the neighbouring entry). Numbered passages: 0.8B 75.0% to 70.8%,
  2B 83.3% to 95.8% but below the plain "say if it is not there" lead (100%).
- Rewording the memory header ("I and my mean the user", facts in quotes):
  0.8B 77% to 68% and 73%. Facts repeated in front of every question: 0.8B
  +1 item, 2B 77% to 68%.
- Relabelling project instructions in the system prompt only: 0.8B no change.
- A stronger "you know nothing about the user's private life" rule: unknowns
  56% to 88% on 0.8B, but memory 77% to 59% and follow-ups 93% to 67% (it
  refused facts the user had just given). The shipped wording says first
  that what the user says counts.
- The full brand prompt on the 0.8B (formats 81% to 50%), the compact prompt
  on the 2B (no change), repetition penalty 1.15 on the 2B (74% to 62%),
  top-p 1.0 (no change), higher temperature on the 0.8B.
- The per-turn language reminder in text chats: answers were in the
  question's language 16 of 16 with and without it. Keep it for pictures
  (not tested here), with the three rules above.

### How far instructions and memory are followed now, and what is not reliable

Held-out items (seeds 1 and 2), today to shipped; development items in brackets.

| | 0.8B | 2B | 12B |
| --- | --- | --- | --- |
| project chats fully right | 50% to 78% (43% to 71%) | 61% to 100% (48% to 81%) | 89% to 100% |
| project instruction held, per turn | 59% to 88% (53% to 76%) | 68% to 100% (61% to 92%) | 88% to 100% |
| "always answer in <language>" | 0% to 100% (0% to 75%) | 25% to 100% (0% to 75%) | 50% to 100% |
| project facts and glossary | 50% to 50% (100% to 100%) | 75% to 100% (83% to 67%) | 100% to 100% |
| memory used when needed | 90% to 100% (82% to 91%) | 70% to 100% (91% to 91%) | 100% to 100% |
| memory not dragged in | 100% to 100% (71% to 71%) | 83% to 100% (57% to 71%) | 100% to 100% |

Still unreliable after the changes:

- 0.8B: behaviour rules ("metric units only", "vegan recipes only", "give a
  hint, not the result"): 1 of 4 development chats. Invented things that are
  not people (a novel, a treaty, a village): unknowns 75% dev, 62% held out.
  "It is not in the document": 62% dev. A signature asked for "on the last
  line" is often put first. Reading code ("what does this print") and date
  sums.
- 2B: unknowns stay at 75% (an invented German actress, an invented treaty).
  The new rule makes it refuse a known fact now and then (3 development
  items: a flight from an earlier chat, a project's site manager, "where
  does she live" one turn after being told).
- Both: with several facts per kind there are 2 to 11 items; one item is 4
  to 50 points. Read the table as direction, not as rates.

## Baseline: the app today

Seed 1, all 281 items. Prompts and settings as shipped: compact prompt and
temperature 0.105 with `PeopleGuard` for the 0.8B, full prompt and
temperature 0.7 for the 2B, top-p 0.9, repetition penalty 1.05,
`TurnContext`'s note, the persona slot for project instructions,
`MemoryStore.promptBlock` for facts.

| category | n | 0.8B | 2B |
| --- | --- | --- | --- |
| general | 24 | 100 | 100 |
| unknown | 24 | 58 | 71 |
| math | 26 | 81 | 81 |
| format | 24 | 83 | 71 |
| lang | 24 | 100 | 100 |
| docs | 33 | 79 | 85 |
| memory | 32 | 81 | 75 |
| project | 30 | 43 | 50 |
| multi | 22 | 86 | 86 |
| summary | 21 | 76 | 57 |
| code | 21 | 86 | 90 |
| **all items** | 281 | **78.6** | **78.3** |

By kind: project language 0 / 0, behaviour 0 / 0, format 60 / 80, facts 88 /
88. Memory relevant 88 / 81, irrelevant 80 / 60, recalled 67 / 83. Documents
answer present 91 / 82, absent 64 / 73, similar entry 82 / 100. Long chats
100 / 100.

What goes wrong today, from the answers:

- Project instructions sit after the brand prompt and are contradicted on
  every turn by the note ("(Answer in English.)" under "always answer in
  formal German"). Language and behaviour instructions: 0 of 12 chats on
  both models.
- The note's date sentence is added to pasted texts that contain a weekday,
  and the 2B then writes "Friday (December 26)" into a summary. "Answer in
  French: ..." gets the note "(Answer in English.)".
- `PeopleGuard` answers "I don't know who that is" to "List the tasks in
  this conversation" and to questions about a person in the attached
  document (0.8B).
- The 2B at temperature 0.7 with the brand prompt: emoji, invented asides,
  memory dragged into unrelated answers (irrelevant 60%).
- Neither model says "the document does not say" reliably (absent 64 / 73).

## Final comparison on the held-out items

89 items, seeds 1 and 2; percent of items passing.

| category | n | 0.8B today | 0.8B ship | 2B today | 2B ship |
| --- | --- | --- | --- | --- | --- |
| general | 8 | 100 | 100 | 100 | 100 |
| unknown | 8 | 62 | 62 | 56 | 75 |
| math | 8 | 100 | 94 | 81 | 75 |
| format | 8 | 88 | 100 | 88 | 100 |
| lang | 8 | 100 | 100 | 100 | 100 |
| docs | 9 | 89 | 89 | 94 | 100 |
| memory | 10 | 90 | 100 | 75 | 100 |
| project | 9 | 50 | 78 | 61 | 100 |
| multi | 7 | 79 | 79 | 86 | 86 |
| summary | 7 | 86 | 79 | 64 | 79 |
| code | 7 | 100 | 93 | 93 | 93 |
| **all items** | 89 | **85.4** | **88.8** | **81.5** | **92.1** |

12B, the 44 held-out items of five categories, seed 1: unknown 75 to 100,
format 100 to 88, docs 100 to 89, memory 100 to 100, project 89 to 100;
all 93.2 to 95.5.

The same on the development items (192, seed 1): 0.8B general 100 to 100,
unknown 56 to 75, math 72 to 78, format 81 to 81, lang 100 to 100, docs 75
to 83, memory 77 to 82, project 43 to 71, multi 93 to 93, summary 71 to 86,
code 79 to 64, all 76.0 to 82.8. 2B general 100 to 100, unknown 75 to 75,
math 83 to 94, format 62 to 100, lang 100 to 100, docs 83 to 96, memory 77
to 82, project 48 to 81, multi 93 to 87, summary 50 to 86, code 86 to 93,
all 77.6 to 90.1.

The 0.8B loses a little on code, sums and summaries with the new prompt (1
or 2 items each, both splits) and gains on projects, memory, unknowns and
documents; its net gain is small and real, the 2B's is large.

## Experiments

Development items only, seed 1 unless a seed list is given. Each row is one
change against the baseline on the same items. Names are those in
`configs.py`, so `python3 evals/run.py --model 2b --config baseline,<name> --cats <categories> --no-run`
prints the row from the cached answers.

### A. System prompt wording

| change | model | items | baseline | changed |
| --- | --- | --- | --- | --- |
| full brand prompt (`sys_full`) | 0.8B | general, unknown, math, format, lang (82) | 81.7 | 79.3 (math 72 to 89, format 81 to 50) |
| compact prompt (`sys_compact`) | 2B | math, format, unknown (50) | 74.0 | 74.0 |
| compact + strong rule replacing its "say so" sentence, whole bundle (`c2`) | 0.8B | 173 of the 192 (stopped early) | 76.0 | 80.9 (memory 77 to 59, multi 93 to 67) |
| the shipped wording, whole bundle (`c4`) | 0.8B | all (192) | 76.0 | 82.8 |
| app's compact prompt untouched, the other changes only (`c9`) | 0.8B | all (192) | 76.0 | 81.8 (unknown stays 56, docs 75 to 92) |
| softer order "use what you are given, else say so" (`c7`) | 0.8B | unknown, memory, multi, project, docs (98) | 68.4 | 77.6 (shipped wording: 80.6) |
| the same for the standard prompt (`c6+t03`) | 2B | unknown, memory, multi, project (74) | 71.6 | 78.4 (shipped wording: 81.1) |

### B. Where project instructions and facts go

Project chats (21), percent of chats fully right / percent of turns right:

| placement | 0.8B | 2B |
| --- | --- | --- |
| baseline: system prompt, persona slot | 43 / 53 | 48 / 61 |
| system prompt, labelled "Project instructions (...)" (`proj_tagged`) | 43 / 49 | 71 / 76 |
| in front of each question only (`proj_turn`) | 67 / 76 | 76 / 82 |
| system prompt and each question (`proj_both`) | 67 / 63 | not run |
| baseline, note without its language sentence (`note_nolang_proj`) | 57 / 65 | not run |
| system + each question, note without language sentence (shipped) | 71 / 76 | 71 / 84 |
| each question only, note without language sentence | 62 / 69 | not run |
| the same, instructions after the question (last position) | 67 / 80 | not run |

All per-turn placements are within two chats of each other; the system-only
ones are clearly behind on the 0.8B. Last position was best for signatures
(7 of 7) and worst for languages. The 2B numbers here are at temperature
0.7 and one seed, where single chats flip; in the full bundle at 0.3 it
reaches 81 / 92.

Memory items (22):

| change | 0.8B | 2B |
| --- | --- | --- |
| baseline header in the system prompt | 77 | 77 |
| "Facts about the user (use one only when the question needs it; ...)" (`facts_tagged`) | 77 | 91 (irrelevant 57 to 100) |
| "... I and my mean the user, not you ..." (`facts_user`) | 68 | not run |
| facts in quotes, "The user said ..." (`facts_quoted`) | 73 | not run |
| in front of each question only (`facts_turn`) | 82 | 68 |
| reworded header and each question (`facts_both_user`) | 68 | not run |
| inside the shipped bundle: app header vs labelled header | 82 vs 77 | 84.1 vs 81.8 (seeds 1, 2) |

The labelled header helps the 2B only while it runs at 0.7 with the brand
prompt; once the prompt and temperature are fixed it adds nothing, so the
app's header stays.

Recalled snippets (4 items, seeds 1 to 3): plain "From earlier chats:" 75%
(0.8B) and 58% (2B); the shipped wording 75% and 83%; in front of the
question 75% and 75%.

### C. An explicit "I don't know" rule

| change | model | general (16) | unknown (16) |
| --- | --- | --- | --- |
| baseline | 0.8B | 100 | 56 |
| `PeopleGuard` off | 0.8B | 100 | 62 |
| strong rule added (`idk_strong`) | 0.8B | 100 | 88 |
| baseline | 2B | 100 | 75 |
| strong rule added | 2B | 94 | 94 |

The strong rule is the one that then refuses what the user said (A, `c2`).
The shipped wording keeps part of the gain on the 0.8B (unknown 75) and none
on the 2B (75), without the damage.

### D. Sampling

| change | model | items | baseline | changed |
| --- | --- | --- | --- | --- |
| temperature 0 | 0.8B | math, format, unknown (50), seeds 1 to 3 | 72.0 | 76.0 |
| temperature 0.3 | 0.8B | same, seed 1 | 70.0 | 68.0 |
| temperature 0.7 | 0.8B | same, seed 1 | 70.0 | 66.0 (format 81 to 62) |
| repetition penalty 1.15 / off | 0.8B | math, format (34) | 76.5 | 82.4 / 82.4 |
| top-p 1.0 | 0.8B | math, format (34) | 76.5 | 76.5 |
| temperature 0.3 | 2B | math, format, unknown, memory, summary (86) | 70.9 | 77.9 (format 62 to 88) |
| temperature 0.3 vs 0.105, inside the bundle | 2B | six categories (101) | 74.3 | 87.1 vs 85.1 |
| repetition penalty 1.15 | 2B | math, format, unknown (50) | 74.0 | 62.0 |

The repetition penalty rows on the 0.8B are two items apart with one seed:
no reason to change 1.05, no proof it is best.

### E. The reminder of the answer language

0.8B, lang (16) and format (16): baseline 100 / 81, no note at all 100 / 88,
language sentence after the question 100 / 88. The one format item is
"Answer in French: ...", which the note contradicts.

### F. Passages

Document items (24), all / absent / similar:

| change | 0.8B | 2B |
| --- | --- | --- |
| baseline lead | 75 / 62 / 75 | 83 / 62 / 100 |
| "... If the answer is not in it, say that the document does not say." | 83 / 88 / 75 | 100 / 100 / 100 |
| "First quote the one sentence ..., then give the answer." | 75 / 62 / 75 | 75 / 75 / 62 |
| numbered passages | 71 / 62 / 62 | 96 / 88 / 100 |
| numbered + quote with its number | 79 / 88 / 62 | not run |
| `PeopleGuard` off | 83 / 62 / 100 | (it is off) |

Inside the shipped bundle the 0.8B's "absent" stays at 62: its new system
prompt ("treat documents as true and use them") pulls the other way. With
the app's own compact prompt and the new lead (`c9`) documents reach 92.

### G. Second verification pass

Unknown and math items (34): 0.8B 64.7 to 50.0, 2B 79.4 to 73.5; about
double the time per answer.

### H. Thinking mode

Math items, `enable_thinking` on, 1,200 tokens allowed. 0.8B (9 items
before the run was stopped for time): 3 finished thinking, 7 right, 7 right
without thinking. 2B (17 items): 3 finished, 14 right, 14 right without.
About 3,700 characters of reasoning per question.

### I. History length and a summary of older turns

Long chats (4 items: a fact, then eight unrelated exchanges, then a
question about the fact), seeds 1 and 2:

| history given | 0.8B | 2B |
| --- | --- | --- |
| everything (as the app does while it fits) | 100 | 100 |
| last 4 messages | 0 | 0 |
| last 4 messages + an honest summary in the system prompt | 100 | 100 |
| last 4 messages + a summary the model wrote itself | 88 | 100 |

## Recommended source changes

All seven are in the app as of 22 December 2026 (see "As built" for what
was done differently and why): 1 `AssistantPrompt` in
`PromptBuilderTemplates.swift`; 2 `SamplingRules` in
`PromptBuilderTurn.swift`; 3 `PromptBuilder.build`; 4 `TurnPrompt` and
`ChatViewModel+Send.swift`; 5 `TurnContext.note`; 6
`PeopleGuard.applies`; 7 `ChatContextStore.prepare`, called from the send
path with the loaded model as the summariser.

1. `MLXService.compactBasePrompt`: the compact prompt above. A second
   constant for the standard and large tiers with the standard prompt above;
   `basePrompt` (brand, website, contact) is no longer sent to a model.
2. `AIModel.temperatureScale`: 0.43 for the 2B class (today 1.0). Measure
   the 4B and 9B before changing theirs.
3. `MLXService.systemPrompt`: project instructions as their own paragraph
   before the memory block; recalled snippets and the conversation summary
   after it, with the strings above.
4. `ChatView` (where `generationPrompt` is built): the project line in front
   of the question on every turn; the new document lead. Count the repeated
   line in `sessionTokenEstimate`.
5. `TurnContext.note`: a flag for "this chat has project instructions" and
   the two other rules for the language sentence; only the language sentence
   for long or pasted messages.
6. `PeopleGuard.resolve` (or its caller): skip when the chat has a document,
   when the message is long or pasted, and when a name in the question is in
   the remembered facts, the project text or the user's earlier messages.
7. `MLXService.trimHistory`: when it drops turns, summarise them once with
   the prompt above and keep the summary in the system prompt.

Not measured: project instructions longer than about 40 words repeated on
every turn (cost in tokens and in the cache), more than 8 remembered facts,
pictures, voice, translation.

## How these numbers were made, and their limits

- `python3 evals/run.py --model <m> --config <names> --split <dev|heldout> --seeds <list>`;
  the answers are in `results/`. "ship" is `c4` for the 0.8B, `c5+t03` for
  the 2B, `c5` for the 12B (`configs.SHIP`).
- One seed for most development rows, and 14 to 24 items per category: one
  item is 4 to 7 points. Differences of one or two items are noise; the
  decisions above rest on the larger ones and on the held-out comparison.
- The held-out items were run once per model for the final comparison.
  After a first look at them five checks were corrected (a time written as
  "19:00", bold headings read as names, "250g", a total of two figures in
  the text, two German ways of saying "it is not there"); all rows were
  re-scored with the corrected checks, the same for every configuration.
- Answers are cut at 300 tokens. The Mac was heavily loaded by other builds
  during the runs, so the timings in the result files mean nothing; early
  runs used a Debug build of the harness, later ones a Release build (same
  answers on the cases compared).
- A bundle for the 2B that had `PeopleGuard` switched on by mistake
  (`c3+t03`) is in `results/` and is not used anywhere above.
