#!/usr/bin/env python3
"""Merge everything in l10n-pending/ into the String Catalogs.

THE FINAL RUN AFTER A WAVE (read this first)
============================================
Every engineer leaves new strings in `l10n-pending/<branch>...json` instead
of editing the catalogs. This wave (4.0.1) the files are
`fix-401-answers.json` and `fix-401-layout.json` (and any `.mac-variants`,
`.widgets`, `.share-extension`, `.infoplist` files those branches added),
each with the 12 languages the app had when the wave began, plus
`fix-401-taiwan.additions.json` with the 13th, Traditional Chinese for
Taiwan (zh-Hant), for their strings. A string that is in neither is
reported as "no translation for zh-Hant": add it to the additions file.
After the branches are merged into the release branch, from the
repository root:

    1. xcodebuild build-for-testing ...      # the usual build of the scheme, so the
                                             # check reads the compiler's own list of strings
    2. python3 tools/l10n_merge.py           # renames, translations, fixes, Mac wordings,
                                             # removals: everything, in the right order
    3. python3 tools/l10n_check.py --strict  # proves the app is complete; last line "OK"
    4. python3 tools/l10n_phrases.py         # the chat phrase tables; last line "OK"
    5. git add -A AIGoodbye l10n-pending && git commit

One command does step 2; there is no separate rename or Mac-wording script
any more (tools/l10n_renames.py and docs-internal/tools/merge-mac-variants.py
are folded into this file). Run step 3 again after step 2 until it prints
OK: what it lists is exact, and each group says what to do.

What step 2 can answer, and what to do then:

- "CONFLICT ... catalog has X, <file> has Y": the catalog was read and
  corrected string by string in wave 5 (zh-HK, the design wave's strings,
  the glossary's terms), so for a key that EXISTED before, the catalog is
  usually right: run again with `--keep-catalog` (the differences are
  listed as notes, nothing is overwritten). When the engineer really meant
  to reword an existing string, move that entry into a
  `<branch>.fixes.json` file, or run with `--take-pending`.
  Expected this wave: `fix-integration.json` may translate "Read more",
  "Talk out loud" and "Use %@ instead" again, which wave 5 already added.
- "CONFLICT ... the files disagree": two branches translated the same new
  English differently. `--prefer fix-integration` names the winner.
- "PROBLEM <file>: ...": the file is wrong (a missing language, a broken
  "%@", a rename whose old key nobody has). Fix the file it names and run
  again. Everything that was fine in it is merged already; the file stays
  in l10n-pending until it is whole. Running twice changes nothing.
- "note: ... back in the catalog, the code uses it again": a key that wave
  5 removed as unused (118 of them, kept in l10n-pending/removed/) is
  spelled out by the merged code again, so its entry was restored with
  every translation. Nothing to do. If step 3 still lists such a key under
  "in the code, in no catalog", it says so: `--restore "The key"`.

What step 3 can answer:

- "in the code, in no catalog": an engineer forgot a string. Add it with
  all 13 languages to a new `l10n-pending/<name>.json` (terms and tone:
  docs-internal/GLOSSARY.md) and go back to step 2.
- "says tap on a Mac": a new string says "tap" and has no Mac wording, or
  a translation names a touch (tippen, toucher, タップ) and has none. Add
  the Mac wording to a `<name>.mac-variants.json` and go back to step 2.
  Which words count per language is in tools/l10n_rules.json
  (touch_wording), the reasoning in docs-internal/GLOSSARY.md.
- "English differs from the code": an English entry in the catalog shows
  an iPhone something else than the key. Run step 2 with the Mac wordings
  file again; it puts the key back.
- warnings ("glossary terms", "stale keys", "permission texts") do not
  fail the check. Read them: each is one line. A stale key is removed with
  a `<name>.remove.json` file.

Useful extras:
    python3 tools/test_l10n_tools.py   the tools' own tests, on copies of the catalogs
    --dry-run            show what would happen, write nothing
    --keep-catalog       a pending file that differs from the catalog loses, quietly
    --take-pending       a pending file that differs from the catalog wins
    --prefer FILE        this file wins where two files disagree
    --remove "English"   delete a key no code uses any more (repeatable)
    --restore "English"  put a removed key back with the translations it had
    --no-translate "K"   mark a key as not to be translated (a pure "%@")

WHAT THE FILES IN l10n-pending LOOK LIKE
========================================
The last part of the name before ".json" says what the file holds; the part
before that says which catalog (see below). Order of work in one run:
renames, translations (with the additions), fixes, Mac wordings, removals.

<branch>.json: new strings, every one with all 13 languages.
    {
      "Delete this project?": {"de": "...", "fr": "...", ... all 13 ...},
      "%lld of %@ used": {"de": "%1$lld von %2$@ belegt", ...},
      "%lld chats": {"de": {"one": "%lld Chat", "other": "%lld Chats"},
                     "ru": {"one": "...", "few": "...", "many": "...", "other": "..."},
                     "ja": "%lld件のチャット",
                     "en": {"one": "%lld chat", "other": "%lld chats"}, ...}
    }
  The key is the English text exactly as the catalog key the code produces:
  Swift's `\\(name)` is `%@` for text and `%lld` for an Int. Languages are
  de, el, es, fr, it, ja, ko, pt-BR, ru, uk, zh-HK, zh-Hans, zh-Hant. A value
  that is
  an object of plural categories is stored as the catalog's plural
  variation (one/other; Russian and Ukrainian need one/few/many/other;
  Japanese, Korean and Chinese only other). "en" is optional: give it for
  an English plural, or in an `.infoplist` file where the key is a name
  such as NSCameraUsageDescription.

<branch>.renames.json: the English wording changed in the code and the
translations still fit (a capital, a typo, "folders" to "projects" where
every translation said projects already).
    {"Old English key": "New English key"}
  The entry moves to its new key where it stands, with every translation
  and any Mac wording. Refused when the "%@" and "%lld" differ.

<branch>.mac-variants.json: what a Mac shows instead, for a string that
says "tap" or "Managed by iOS". Only the languages that need one.
    {"Tap to talk": {"en": "Click to talk", "de": "Zum Sprechen klicken", "ja": "クリックして話す"}}
  Stored as the catalog's device variation "mac" (a Mac Catalyst app is
  given that variant; checked in the running app). What every other device
  shows stays exactly as it is, and a language that is left out keeps its
  one wording everywhere: Russian "Нажмите" is right for a finger and for
  a mouse. A Mac wording may be a plural object like any translation.

<branch>.fixes.json: a better wording for strings that are translated
already, for the languages named and no others.
    {"Start Recording": {"el": "Έναρξη ηχογράφησης"}}
  Replaces what the catalog has (that is its purpose, so no conflict), and
  leaves a Mac wording alone, with a note to read it again.

<branch>.additions.json: one or more languages for strings whose other
languages are in a translations file of the same run (or in the catalog).
    {"Delete this project?": {"zh-Hant": "要刪除這個專案嗎？"}}
  For a wave in which one engineer owns a language and the others deliver
  the rest: in 4.0.1 the answers and layout branches wrote 12 languages
  and Traditional Chinese for Taiwan (zh-Hant) came in
  `fix-401-taiwan.additions.json`. A translations file is complete when
  every language is in it or in an additions file. Plural objects and the
  catalog suffixes (`.widgets.additions.json`) work as everywhere.

<branch>.remove.json: keys no code uses any more.
    {"Just Chat": "", "Conversations": "the literal left in the code is a log category"}
  Each key is looked for in the Swift sources once more and stays when its
  text is found; a reason says why that literal is no lookup. Removed
  entries are kept in l10n-pending/removed/ and come back by themselves
  when the code looks the text up again.

Which catalog a file goes to:
    <branch>.json                     AIGoodbye/AIGoodbye/Localizable.xcstrings
    <branch>.infoplist.json           AIGoodbye/AIGoodbye/InfoPlist.xcstrings
    <branch>.appshortcuts.json        AIGoodbye/AIGoodbye/AppShortcuts.xcstrings
    <branch>.share-extension.json     AIGoodbye/AiGoodbyeShare/Localizable.xcstrings
    <branch>.share-infoplist.json     AIGoodbye/AiGoodbyeShare/InfoPlist.xcstrings
    <branch>.widgets.json             AIGoodbye/AiGoodbyeWidgets/Localizable.xcstrings
  and the same with a kind in front of ".json":
  `<branch>.widgets.renames.json`, `<branch>.infoplist.fixes.json`.
A string that another target's Swift shows as well is copied into that
target's catalog too (the app's file into the widgets' or the share
extension's catalog and the other way round): a target cannot read another
target's catalog, and the engineer writing a Live Activity label rarely
knows that. The merge prints a note for each.

WHAT THE MERGE GUARANTEES
=========================
- An existing translation is never replaced silently. Same text: nothing
  happens. Different text: CONFLICT, the catalog keeps its own until you
  pass --take-pending (or --keep-catalog to say the catalog is right).
- Two pending files that translate the same English differently: CONFLICT,
  neither is used for that language until --prefer names the winner.
- Format specifiers are compared with the English ("%@", "%lld", "%1$@",
  "%.1f"), in a Mac wording and in every plural form as well. A
  translation that swaps two differently typed arguments without numbering
  them is numbered for you ("%@ ... %lld" -> "%2$@ ... %1$lld") and
  reported; anything else that does not match is a PROBLEM and is not
  merged, because a "%@" that receives a number crashes the app.
- A translation that has a Mac wording keeps it whatever a later file does
  to the wording of the other devices.
- Merged entries are stored with state "translated", in the shape Xcode
  writes, without reordering the rest of the catalog.
- Files that merged completely move to `l10n-pending/merged/`; a file with
  an open conflict or problem stays where it is.
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l10n_lib as L  # noqa: E402


def short(text, limit: int = 70) -> str:
    text = text if isinstance(text, str) else json.dumps(text, ensure_ascii=False)
    text = text.replace("\n", "\\n")
    return text if len(text) <= limit else text[:limit - 1] + "…"


class Report:
    def __init__(self):
        self.conflicts: list[str] = []
        self.problems: list[str] = []
        self.notes: list[str] = []
        self.blocked: set[str] = set()   # pending files that must stay
        self.added = defaultdict(int)    # catalog id -> new translations
        self.new_keys = defaultdict(int)
        self.same = 0
        self.renamed = self.mac = self.removed = self.restored = self.fixed = 0
        self.keep_catalog = False        # --keep-catalog: a difference is noted, not a conflict
        self.kept = 0

    def conflict(self, files, message):
        self.conflicts.append(message)
        self.blocked.update(files)

    def problem(self, files, message):
        self.problems.append(message)
        self.blocked.update(files)


def validate(key: str, lang: str, value, english, report: Report, name: str):
    """-> the value to store (specifiers numbered when that is safe), or
    None when it must not be merged."""
    where = f'{name}: "{short(key, 50)}" [{lang}]'
    if isinstance(value, dict) and "mac" in value:
        report.problem([name], f"{where}: a wording for the Mac goes into a file named "
                               f"<branch>.mac-variants.json, as plain text per language")
        return None
    if isinstance(value, dict):
        unknown = [c for c in value if c not in L.PLURAL_CATEGORIES]
        if unknown or not all(isinstance(v, str) for v in value.values()):
            report.problem([name], f"{where}: a plural needs text for one/few/many/other, found {sorted(value)}")
            return None
        missing = [c for c in L.plural_required(lang) if c not in value]
        if missing:
            report.problem([name], f"{where}: the plural lacks {', '.join(missing)}")
            return None
    elif not isinstance(value, str):
        report.problem([name], f"{where}: expected text, found {type(value).__name__}")
        return None
    out = {} if isinstance(value, dict) else None
    for category, text in L.forms(value):
        if not text.strip():
            report.problem([name], f"{where}: the translation is empty")
            return None
        reference = english if isinstance(english, str) else key
        partial = isinstance(value, dict)
        problem = L.specifier_problem(reference, text, partial_ok=partial)
        if problem:
            numbered = L.number_arguments(reference, text)
            if numbered and not L.specifier_problem(reference, numbered, partial_ok=partial):
                report.notes.append(f"numbered the arguments of {where}: {short(numbered)}")
                text = numbered
            else:
                report.problem([name], f"{where}: {problem}: {short(text)}")
                return None
        if out is None:
            return text
        out[category] = text
    return out


def read_pending(path: Path, report: Report, shape=dict):
    """The JSON of a pending file, or None (reported) when it is not what
    its kind of file holds."""
    name = path.name
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        report.problem([name], f"{name}: cannot be read as JSON ({error})")
        return None
    if not isinstance(data, shape):
        report.problem([name], f"{name}: the top level is not what a {L.pending_kind(name)} file holds "
                               f"(see the top of tools/l10n_merge.py)")
        return None
    return data


def collect(files, report: Report, every_language: bool = True, supplied=None):
    """-> {catalog id: {key: {lang: [(file name, value)]}}}
    `every_language` is off for the Mac wordings, which name only the
    languages that need one. `supplied` is what the additions files hold
    (the same shape as the result): a language found there is not missing
    from a translations file."""
    wanted = defaultdict(lambda: defaultdict(lambda: defaultdict(list)))
    supplied = supplied or {}
    for path in files:
        name = path.name
        cid = L.catalog_for_pending(name)
        data = read_pending(path, report)
        if data is None:
            continue
        for key, translations in data.items():
            if not isinstance(translations, dict):
                report.problem([name], f'{name}: "{short(key, 50)}": expected an object of languages')
                continue
            english = translations.get(L.SOURCE_LANG) if every_language else None
            elsewhere = supplied.get(cid, {}).get(key, {})
            missing = [l for l in L.LANGS if l not in translations and l not in elsewhere] if every_language else []
            if missing:
                report.problem([name], f'{name}: "{short(key, 50)}": no translation for {", ".join(missing)}')
            for lang, value in translations.items():
                if lang != L.SOURCE_LANG and lang not in L.LANGS:
                    report.problem([name], f'{name}: "{short(key, 50)}": unknown language "{lang}"')
                    continue
                if lang == L.SOURCE_LANG and value == key and every_language:
                    continue  # says nothing the key does not say
                checked = validate(key, lang, value, english if lang != L.SOURCE_LANG else None, report, name)
                if checked is not None:
                    wanted[cid][key][lang].append((name, checked))
    return wanted


def shared_copies(wanted, catalogs, report: Report):
    """A string a target shows must be in that target's own catalog: the
    widgets and the share extension cannot read the app's, nor the app
    theirs. Copy what one pending file translates into every other target
    whose Swift uses the same string and whose catalog lacks it (a Live
    Activity label written into the app's file; SharedInbox.swift, which
    three targets compile)."""
    literals = {}
    for target, info in L.TARGETS.items():
        literals[target] = [lit for f in L.target_sources(target) for lit in L.scan_swift(f)
                            if L.localized_context(lit)]
    for source in L.TARGETS.values():
        offered = dict(wanted.get(source["catalog"], {}))
        for target, info in L.TARGETS.items():
            cid = info["catalog"]
            if cid == source["catalog"] or cid not in catalogs:
                continue
            for key, by_lang in offered.items():
                if key in catalogs[cid].strings or key in wanted.get(cid, {}):
                    continue
                if any(lit.matches(key) for lit in literals[target]):
                    for lang, offers in by_lang.items():
                        wanted[cid][key][lang].extend(offers)
                    report.notes.append(f'also into the {target} catalog (its Swift shows it): "{short(key, 60)}"')


def apply(wanted, catalogs, report: Report, take_pending: bool, prefer: list[str]):
    for cid, keys in wanted.items():
        cat = catalogs[cid]
        for key, by_lang in keys.items():
            is_new = key not in cat.strings
            if not is_new and not cat.translatable(key):
                files = sorted({n for offers in by_lang.values() for n, _ in offers})
                report.conflict(files, f'CONFLICT {cid}: "{short(key, 50)}" is marked as not to be translated '
                                       f'in the catalog, but {", ".join(files)} translates it')
                continue
            touched = False
            for lang, offers in by_lang.items():
                distinct = []
                for _, value in offers:
                    if value not in distinct:
                        distinct.append(value)
                names = sorted({n for n, _ in offers})
                value = distinct[0]
                if len(distinct) > 1:
                    winner = next((p for p in prefer if any(n == p for n, _ in offers)), None)
                    if winner is None:
                        detail = "; ".join(f"{n}: {short(v, 40)}" for n, v in offers)
                        report.conflict(names, f'CONFLICT {cid} [{lang}] "{short(key, 40)}": the files disagree ({detail})')
                        continue
                    value = next(v for n, v in offers if n == winner)
                stored, state = cat.value(key, lang)
                # A translation with a Mac wording of its own: the file
                # speaks about what every other device shows, and the Mac's
                # wording stays whatever happens to that.
                current = L.base(stored)
                if current is None or (isinstance(current, str) and not current.strip()):
                    pass
                elif current == value:
                    if state != "translated":
                        cat.set(key, lang, stored)  # stored again, marked translated
                        touched = True
                    else:
                        report.same += 1
                    continue
                elif state != "translated" and lang != L.SOURCE_LANG:
                    pass  # an untranslated placeholder Xcode left: fill it
                elif report.keep_catalog:
                    report.notes.append(f'kept {cid} [{lang}] "{short(key, 40)}": "{short(current, 40)}", '
                                        f'not "{short(value, 40)}" of {", ".join(names)}')
                    report.kept += 1
                    continue
                elif not take_pending:
                    report.conflict(names, f'CONFLICT {cid} [{lang}] "{short(key, 40)}": catalog has '
                                           f'"{short(current, 45)}", {", ".join(names)} has "{short(value, 45)}"')
                    continue
                else:
                    report.notes.append(f'replaced {cid} [{lang}] "{short(key, 40)}": "{short(current, 40)}" -> "{short(value, 40)}"')
                    if isinstance(stored, L.ByDevice):
                        report.notes.append(f'  {cid} [{lang}] "{short(key, 40)}": its Mac wording was kept, read it '
                                            f'again: "{short(stored.get("mac"), 60)}"')
                cat.set(key, lang, L.with_base(stored, value) if stored is not None else value)
                report.added[cid] += 1
                touched = True
            if is_new and touched:
                report.new_keys[cid] += 1


def join_additions(wanted, additions, catalogs, report: Report):
    """`{"English key": {"zh-Hant": "..."}}`: one language for strings whose
    other languages are in a translations file of this run or in the
    catalog already. Joined with them here, so the usual rules apply (same
    text: nothing happens; different text: CONFLICT). A key nobody else
    knows is a mistake in the file."""
    for cid, keys in additions.items():
        cat = catalogs.get(cid)
        for key, by_lang in keys.items():
            if key in wanted.get(cid, {}) or (cat is not None and key in cat.strings):
                for lang, offers in by_lang.items():
                    wanted[cid][key][lang].extend(offers)
                continue
            names = sorted({n for offers in by_lang.values() for n, _ in offers})
            report.problem(names, f'{", ".join(names)}: "{short(key, 50)}" is in no translations file and not in the '
                                  f'{cid} catalog: an additions file only adds a language to a string that has the others')


def apply_renames(files, catalogs, report: Report):
    """`{"Old English key": "New English key"}`: the wording in the code
    changed and the translations still fit. The entry moves to its new key
    where it stands and keeps every translation."""
    for path in files:
        name = path.name
        cid = L.catalog_for_pending(name)
        data = read_pending(path, report)
        if data is None:
            continue
        cat = catalogs.get(cid)
        if cat is None:
            report.problem([name], f"{name}: the catalog {L.CATALOGS[cid]} does not exist")
            continue
        moved = joined = done = 0
        for old, new in data.items():
            if not isinstance(new, str) or old == new:
                continue
            strings = cat.strings
            if old not in strings and new in strings:
                done += 1
                continue
            if old not in strings:
                archived = L.removed_entries().get(cid, {}).get(old)
                if archived is None:
                    report.problem([name], f'{name}: neither "{short(old, 50)}" nor "{short(new, 50)}" is in the '
                                           f'{cid} catalog: the new text needs its 13 translations in a pending file')
                    continue
                # Removed earlier as unused, and now the code has it again
                # under a new wording: the translations are still good.
                strings[old] = archived
                report.notes.append(f'{cid}: brought back for a rename: "{short(old, 60)}"')
            if L.specifiers(old)[0] != L.specifiers(new)[0]:
                report.problem([name], f'{name}: "{short(old, 40)}" -> "{short(new, 40)}": the %@ and %lld differ, '
                                       f'so the translations no longer fit: translate the new text in a pending file')
                continue
            if new in strings:
                # Both exist: the new key keeps what it has and takes
                # whatever only the old one had.
                have = strings[new].setdefault("localizations", {})
                for lang, loc in strings.pop(old).get("localizations", {}).items():
                    if lang != L.SOURCE_LANG:
                        have.setdefault(lang, loc)
                strings[new]["localizations"] = {l: have[l] for l in sorted(have)}
                joined += 1
                continue
            cat.rename(old, new)
            english, _ = cat.value(new, L.SOURCE_LANG)
            if isinstance(english, str):
                # It only repeated the old key (Xcode's numbered copy).
                del cat.strings[new]["localizations"][L.SOURCE_LANG]
            elif english is not None:
                where = f'{cid} [en] "{short(new, 50)}"'
                if isinstance(english, L.ByDevice) and isinstance(L.base(english), str):
                    cat.set(new, L.SOURCE_LANG, L.with_base(english, new))
                    where += f': Mac wording "{short(L.on_mac(english), 50)}"'
                report.notes.append(f"renamed, and the English has forms of its own that still say the old "
                                    f"text: check {where}")
            moved += 1
        report.notes.append(f"{name}: {moved} renamed, {joined} joined with a key that existed, {done} were done already")
        report.renamed += moved + joined


def apply_fixes(files, catalogs, report: Report, prefer: list[str]):
    """`{"English key": {"ko": "..."}}`: a better wording for a string that
    is translated already, for the languages named and no others. It
    replaces what the catalog has, which is the whole point of the file,
    so there is no conflict to report; a key the catalog does not have is
    a mistake in the file."""
    wanted = collect(files, report, every_language=False)
    for cid, keys in list(wanted.items()):
        cat = catalogs.get(cid)
        for key in list(keys):
            if cat is None or key not in cat.strings:
                names = sorted({n for offers in keys[key].values() for n, _ in offers})
                report.problem(names, f'{", ".join(names)}: "{short(key, 50)}" is not in the {cid} catalog: a fixes file '
                                      f'only rewords what is there (new strings go into <branch>.json)')
                del keys[key]
    quiet = Report()
    apply(wanted, catalogs, quiet, take_pending=True, prefer=prefer)
    report.conflicts += quiet.conflicts
    report.blocked |= quiet.blocked
    report.notes += [n for n in quiet.notes if "Mac wording was kept" in n or n.startswith("  ")]
    report.fixed += sum(quiet.added.values())
    report.same += quiet.same


def apply_mac_variants(files, catalogs, report: Report, take_pending: bool):
    """`{"English key": {"en": "...", "de": "..."}}`: what a Mac shows
    instead ("Click to talk"). Stored as the catalog's device variation
    "mac"; what every other device shows stays exactly as it is. A language
    that is left out keeps its one wording on every device."""
    wanted = collect(files, report, every_language=False)
    for cid, keys in wanted.items():
        cat = catalogs.get(cid)
        if cat is None:
            continue
        key_is_english = not (cid.endswith("infoplist") or cid == "app-shortcuts")
        for key, by_lang in keys.items():
            names = sorted({n for offers in by_lang.values() for n, _ in offers})
            if key not in cat.strings:
                report.problem(names, f'{", ".join(names)}: "{short(key, 50)}" is not in the {cid} catalog, '
                                      f'so there is nothing to give a Mac wording to')
                continue
            for lang, offers in by_lang.items():
                files_here = sorted({n for n, _ in offers})
                distinct = []
                for _, value in offers:
                    if value not in distinct:
                        distinct.append(value)
                if len(distinct) > 1:
                    detail = "; ".join(f"{n}: {short(v, 40)}" for n, v in offers)
                    report.conflict(files_here, f'CONFLICT {cid} [{lang} mac] "{short(key, 40)}": the files disagree ({detail})')
                    continue
                mac_value = distinct[0]
                stored, _ = cat.value(key, lang)
                if lang == L.SOURCE_LANG and key_is_english and not isinstance(L.base(stored), dict):
                    # The English an iPhone shows is the key, whatever an
                    # earlier tool left there.
                    stored = L.with_base(stored, key) if stored is not None else key
                if stored is None:
                    report.problem(files_here, f'{", ".join(files_here)}: "{short(key, 50)}" has no {lang} translation '
                                               f'to give a Mac wording to')
                    continue
                current = stored.get("mac") if isinstance(stored, L.ByDevice) else None
                if mac_value == L.base(stored) and current is None:
                    report.notes.append(f'{cid} [{lang}] "{short(key, 40)}": the Mac wording is the wording it has, '
                                        f'nothing stored')
                    report.same += 1
                    continue
                if current is not None and current != mac_value and report.keep_catalog:
                    report.notes.append(f'kept {cid} [{lang} mac] "{short(key, 40)}": "{short(current, 40)}"')
                    report.kept += 1
                    continue
                if current is not None and current != mac_value and not take_pending:
                    report.conflict(files_here, f'CONFLICT {cid} [{lang} mac] "{short(key, 40)}": catalog has '
                                                f'"{short(current, 45)}", {", ".join(files_here)} has "{short(mac_value, 45)}"')
                    continue
                wanted_value = L.with_mac(stored, mac_value)
                if cat.strings[key].get("localizations", {}).get(lang) == L.encode(wanted_value):
                    report.same += 1
                    continue
                if current is not None and current != mac_value:
                    report.notes.append(f'replaced {cid} [{lang} mac] "{short(key, 40)}": "{short(current, 40)}" -> '
                                        f'"{short(mac_value, 40)}"')
                cat.set(key, lang, wanted_value)
                report.mac += 1


# ---- removing keys no code uses any more, and bringing them back

def used_keys(cid: str, keys, sources=None) -> dict:
    """{key: "File.swift:12"} for those of `keys` that a Swift file of a
    target reading this catalog still spells out, anywhere: in a call that
    localizes, in a table that is looked up through a variable, behind
    `#if targetEnvironment(macCatalyst)`. Any literal counts, so that a key
    is only called unused when the text is nowhere in the code. `sources`
    narrows the search to these literals."""
    literals = sources
    if literals is None:
        literals = []
        for target, info in L.TARGETS.items():
            if info["catalog"] == cid or (cid == "app-shortcuts" and target == "app"):
                literals += [lit for f in L.target_sources(target) for lit in L.scan_swift(f)]
    plain, shaped = {}, []
    for lit in literals:
        if lit.interpolated:
            shaped.append(lit)
        else:
            plain.setdefault(lit.text, lit)
    found = {}
    for key in keys:
        lit = plain.get(key) or next((l for l in shaped if l.matches(key) or shortcut_phrase(l) == key), None)
        if lit is not None:
            found[key] = f"{Path(lit.path).name}:{lit.line}"
    return found


def shortcut_phrase(lit) -> str:
    """An App Shortcut phrase as its catalog key spells it:
    "Ask \(.applicationName)" is "Ask ${applicationName}"."""
    return "".join(v if kind == "text" else "${" + v.lstrip("\\.$") + "}" for kind, v in lit.segments)


def apply_removals(files, extra_keys, catalogs, report: Report, force: bool, dry: bool):
    """`{"English key": ""}` (or a plain list): keys no code uses any more.
    Each is looked for in the Swift sources once more and stays when its
    text is found there, unless the file gives the reason why that literal
    is no lookup (`"Conversations": "only the name of a log category"`).
    What is removed is kept, entry and all, in l10n-pending/removed/, and
    comes back by itself when the code uses the text again (bring_back)."""
    requests = defaultdict(list)   # catalog id -> [(key, file name or None, reason)]
    for path in files:
        data = read_pending(path, report, shape=(list, dict))
        if data is None:
            continue
        reasons = data if isinstance(data, dict) else {key: "" for key in data}
        for key, reason in reasons.items():
            requests[L.catalog_for_pending(path.name)].append((key, path.name, reason if isinstance(reason, str) else ""))
    for key in extra_keys:
        requests["app"].append((key, None, ""))
    archive = defaultdict(dict)
    for cid, wanted in requests.items():
        cat = catalogs.get(cid)
        if cat is None:
            continue
        present = [key for key, _, reason in wanted if key in cat.strings and not reason.strip()]
        in_use = {} if force else used_keys(cid, present)
        for key, name, reason in wanted:
            if key not in cat.strings:
                if name is None:
                    report.notes.append(f'--remove: not in the catalog: "{short(key, 60)}"')
                continue
            if key in in_use:
                report.problem([name] if name else [],
                               f'{name or "--remove"}: "{short(key, 60)}" is still in the code ({in_use[key]}): kept. '
                               f'Take it off the list, or say in the file why that literal is no lookup')
                continue
            archive[cid][key] = cat.strings.pop(key)
            report.removed += 1
    if archive and not dry:
        folder = L.removed_dir()
        folder.mkdir(parents=True, exist_ok=True)
        stem = next((n[:-len(".remove.json")] for w in requests.values() for _, n, _ in w if n), "by-hand")
        target, n = folder / f"{stem}.json", 2
        while target.exists():
            target = folder / f"{stem}-{n}.json"
            n += 1
        target.write_text(json.dumps(archive, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        report.notes.append(f"removed entries are kept in l10n-pending/{folder.name}/{target.name}")


def bring_back(catalogs, report: Report, by_hand=()):
    """A key that was removed as unused and that the code looks up again
    (another branch reused "Add" or "Privacy" while it was being removed
    here): its entry goes back into the catalog as it was. "Looks up" is a
    literal in a call that localizes, or a key the compiler listed in the
    last build; `by_hand` are the keys of --restore."""
    removed = L.removed_entries()
    compiled = defaultdict(set)
    derived = L.find_derived_data()
    if derived:
        for item in L.load_stringsdata(derived):
            cid = L.TABLE_CATALOG.get((item["target"], item["table"]))
            if cid:
                compiled[cid].add(item["key"])
    for key in by_hand:
        if not any(key in entries for entries in removed.values()):
            report.problem([], f'--restore: "{short(key, 60)}" is not among the removed keys (l10n-pending/removed/)')
    for cid, entries in removed.items():
        cat = catalogs.get(cid)
        if cat is None:
            continue
        gone = [key for key in entries if key not in cat.strings]
        # Only a literal that is really looked up brings a key back: "Add"
        # as a dictionary key somewhere is no reason.
        looked_up, anywhere = [], []
        for target, info in L.TARGETS.items():
            if info["catalog"] == cid:
                found = [lit for f in L.target_sources(target) for lit in L.scan_swift(f)]
                anywhere += found
                looked_up += [lit for lit in found if L.localized_context(lit)]
        back = used_keys(cid, gone, sources=looked_up)
        # The compiler's list is of the last build, which may be older than
        # the sources: the text has to be in the code today as well.
        for key, where in used_keys(cid, [k for k in gone if k in compiled[cid]], sources=anywhere).items():
            back.setdefault(key, where)
        for key in by_hand:
            if key in gone:
                back[key] = "--restore"
        for key in gone:
            if key in back:
                cat.strings[key] = entries[key]
                report.notes.append(f'{cid}: back in the catalog, the code uses it again ({back[key]}): "{short(key, 60)}"')
                report.restored += 1


def move_merged(files, report: Report, dry: bool):
    moved = []
    for path in files:
        if path.name in report.blocked:
            continue
        target = L.MERGED_DIR / path.name
        n = 2
        while target.exists():  # the same branch delivered a second batch
            target = L.MERGED_DIR / f"{path.stem}-{n}{path.suffix}"
            n += 1
        if not dry:
            L.MERGED_DIR.mkdir(parents=True, exist_ok=True)
            shutil.move(str(path), str(target))
        moved.append(f"{path.name} -> merged/{target.name}")
    return moved


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(
        description="Merge everything in l10n-pending/ into the String Catalogs: key renames, "
                    "translations, Mac wordings, removals. The instructions are at the top of this file.")
    parser.add_argument("files", nargs="*", help="pending files to merge (default: every l10n-pending/*.json)")
    parser.add_argument("--dry-run", action="store_true", help="write nothing")
    parser.add_argument("--take-pending", action="store_true",
                        help="where a pending file differs from the catalog, the pending file wins")
    parser.add_argument("--keep-catalog", action="store_true",
                        help="where a pending file differs from the catalog, the catalog stays and that is no conflict")
    parser.add_argument("--prefer", action="append", default=[], metavar="FILE",
                        help="where two pending files disagree, this one wins (repeatable, first match wins)")
    parser.add_argument("--remove", action="append", default=[], metavar="KEY",
                        help="delete this key from the app's catalog (a string no code uses any more)")
    parser.add_argument("--force", action="store_true",
                        help="remove a key although its text is still somewhere in the Swift sources")
    parser.add_argument("--restore", action="append", default=[], metavar="KEY",
                        help="put a key that was removed as unused back, with the translations it had")
    parser.add_argument("--no-translate", action="append", default=[], metavar="KEY",
                        help="mark this key of the app's catalog as not to be translated")
    parser.add_argument("--keep-files", action="store_true", help="do not move merged files to merged/")
    args = parser.parse_args(argv)

    prefer = [p if p.endswith(".json") else p + ".json" for p in args.prefer]
    files = [Path(f) for f in args.files] if args.files else L.pending_files()
    by_kind = defaultdict(list)
    for path in files:
        by_kind[L.pending_kind(path.name)].append(path)
    report = Report()
    catalogs = {cid: L.Catalog(cid) for cid, path in L.CATALOGS.items() if path.exists()}

    # The order matters. Renames first: a translations file of the same
    # branch speaks about the new keys. Mac wordings after the translations
    # they belong to. Removals last, and then whatever the code uses again
    # comes back.
    apply_renames(by_kind["renames"], catalogs, report)
    additions = collect(by_kind["additions"], report, every_language=False)
    wanted = collect(by_kind["translations"], report, supplied=additions)
    join_additions(wanted, additions, catalogs, report)
    for cid in list(wanted):
        if cid not in catalogs:
            names = sorted({n for k in wanted[cid].values() for o in k.values() for n, _ in o})
            report.problem(names, f"{', '.join(names)}: the catalog {L.CATALOGS[cid]} does not exist")
            del wanted[cid]
    shared_copies(wanted, catalogs, report)
    if args.take_pending and args.keep_catalog:
        parser.error("--take-pending and --keep-catalog say opposite things")
    report.keep_catalog = args.keep_catalog
    apply(wanted, catalogs, report, args.take_pending, prefer)
    apply_fixes(by_kind["fixes"], catalogs, report, prefer)
    apply_mac_variants(by_kind["mac-variants"], catalogs, report, args.take_pending)
    apply_removals(by_kind["remove"], args.remove, catalogs, report, args.force, args.dry_run)
    bring_back(catalogs, report, args.restore)

    app = catalogs["app"]
    for key in args.no_translate:
        app.strings[key] = {"shouldTranslate": False}
        app.data["strings"] = app.strings
        report.notes.append(f'not to be translated: "{short(key, 60)}"')

    written = []
    for cid, cat in catalogs.items():
        if cat.changed():
            try:
                written.append(str(cat.path.relative_to(L.REPO)))
            except ValueError:
                written.append(str(cat.path))
            if not args.dry_run:
                cat.save()
    moved = [] if args.keep_files else move_merged(files, report, args.dry_run)

    for line in report.notes:
        print("note:", line)
    for line in report.problems:
        print("PROBLEM", line)
    for line in report.conflicts:
        print(line)
    prefix = "would merge" if args.dry_run else "merged"
    total = sum(report.added.values())
    detail = ", ".join(f"{cid}: {report.new_keys[cid]} new keys, {n} translations" for cid, n in report.added.items())
    print(f"{prefix} {total} translations from {len(files)} file(s)" + (f" ({detail})" if detail else "")
          + f"; {report.same} were already in the catalogs")
    extras = [(report.renamed, "key(s) renamed"), (report.fixed, "wording(s) corrected"), (report.mac, "Mac wording(s) set"),
              (report.removed, "unused key(s) removed"), (report.restored, "removed key(s) brought back")]
    if any(n for n, _ in extras):
        print(", ".join(f"{n} {what}" for n, what in extras if n))
    for line in written:
        print(("would write " if args.dry_run else "wrote ") + line)
    for line in moved:
        print(("would move " if args.dry_run else "moved ") + line)
    for name in sorted(report.blocked):
        print(f"kept in l10n-pending (open conflict or problem): {name}")
    if report.problems or report.conflicts:
        print(f"NOT DONE: {len(report.conflicts)} conflict(s), {len(report.problems)} problem(s). "
              f"See the top of tools/l10n_merge.py.")
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
