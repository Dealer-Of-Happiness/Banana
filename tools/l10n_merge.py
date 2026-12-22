#!/usr/bin/env python3
"""Merge the pending translations into the String Catalogs.

THE FINAL RUN AFTER A WAVE (read this first)
============================================
Every engineer leaves new strings in `l10n-pending/<branch>.json` instead of
editing the catalogs. After the branches of a wave are merged into the
release branch (this wave: feat/design-a, feat/design-b, feat/design-c,
feat/design-d and feat/mac-polish, so the files are `feat-design-a.json`,
`feat-design-b.json`, `feat-design-c.json`, `feat-design-d.json`,
`feat-mac-polish.json` and their `.share-extension` / `.infoplist` /
`.widgets` variants), run from the repository root:

    python3 tools/l10n_merge.py            # 1. merge; prints what it did
    python3 tools/l10n_check.py --strict   # 2. prove the app is complete
    python3 tools/l10n_phrases.py          # 3. the chat phrase tables

That is all when each of the three prints "OK". Build once before step 2 when you can
(any `xcodebuild build` of the scheme): the check then also reads the
compiler's own list of strings, which is exact. Without a build it falls
back to reading the Swift sources, which misses a few (see l10n_check.py).

When step 1 prints CONFLICT lines, nothing was overwritten. Decide, then:

    python3 tools/l10n_merge.py --take-pending            # the new files win over the catalog
    python3 tools/l10n_merge.py --prefer feat-design-b    # this file wins where two files disagree
    (or edit the pending JSON so the files agree, and run again)

When step 1 prints PROBLEM lines (a missing language, a broken "%@"), fix
the pending file it names and run again. Files that merged completely move
to `l10n-pending/merged/`; a file with an open conflict or problem stays
where it is, with everything that was fine in it already merged. Running
twice changes nothing the second time.

When step 2 lists strings under "in the code, in no catalog", an engineer
forgot them: add them to a new `l10n-pending/<name>.json` with all 12
languages (terms and tone: docs-internal/GLOSSARY.md) and start again at
step 1. Its "glossary terms" warnings name translations that do not use
the product's word for something: read them, they are few.

Useful extras:
    python3 tools/test_l10n_tools.py   the tools' own tests, on copies of the catalogs
    --dry-run            show what would happen, write nothing
    --remove "English"   delete a key no code uses any more (repeatable)
    --no-translate "K"   mark a key as not to be translated (a pure "%@")

WHAT A PENDING FILE LOOKS LIKE
==============================
    {
      "Delete this project?": {"de": "...", "fr": "...", ... all 12 ...},
      "%lld of %@ used": {"de": "%1$lld von %2$@ belegt", ...},
      "%lld chats": {"de": {"one": "%lld Chat", "other": "%lld Chats"},
                     "ru": {"one": "...", "few": "...", "many": "...", "other": "..."},
                     "ja": "%lld件のチャット",
                     "en": {"one": "%lld chat", "other": "%lld chats"}, ...}
    }

The key is the English text exactly as the catalog key the code produces:
Swift's `\\(name)` is `%@` for text and `%lld` for an Int. Languages are de,
el, es, fr, it, ja, ko, pt-BR, ru, uk, zh-HK, zh-Hans. A value that is an
object of plural categories is stored as the catalog's plural variation
(one/other; Russian and Ukrainian need one/few/many/other; Japanese, Korean
and Chinese only other). "en" is optional: give it for an English plural, or
in an `.infoplist` file where the key is a name such as
NSCameraUsageDescription.

Which catalog a file goes to is decided by its name:
    <branch>.json                     AIGoodbye/AIGoodbye/Localizable.xcstrings
    <branch>.infoplist.json           AIGoodbye/AIGoodbye/InfoPlist.xcstrings
    <branch>.appshortcuts.json        AIGoodbye/AIGoodbye/AppShortcuts.xcstrings
    <branch>.share-extension.json     AIGoodbye/AiGoodbyeShare/Localizable.xcstrings
    <branch>.share-infoplist.json     AIGoodbye/AiGoodbyeShare/InfoPlist.xcstrings
    <branch>.widgets.json             AIGoodbye/AiGoodbyeWidgets/Localizable.xcstrings
A string that another target's Swift shows as well is copied into that
target's catalog too (the app's file into the widgets' or the share
extension's catalog and the other way round): a target cannot read another
target's catalog, and the engineer writing a Live Activity label rarely
knows that. The merge prints a note for each.

WHAT THE MERGE GUARANTEES
=========================
- An existing translation is never replaced silently. Same text: nothing
  happens. Different text: CONFLICT, the catalog keeps its own until you
  pass --take-pending.
- Two pending files that translate the same English differently: CONFLICT,
  neither is used for that language until --prefer names the winner.
- Format specifiers are compared with the English ("%@", "%lld", "%1$@",
  "%.1f"). A translation that swaps two differently typed arguments without
  numbering them is numbered for you ("%@ ... %lld" -> "%2$@ ... %1$lld")
  and reported; anything else that does not match is a PROBLEM and is not
  merged, because a "%@" that receives a number crashes the app.
- Merged entries are stored with state "translated", in the shape Xcode
  writes, without reordering the rest of the catalog.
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


def collect(files, report: Report):
    """-> {catalog id: {key: {lang: [(file name, value)]}}}"""
    wanted = defaultdict(lambda: defaultdict(lambda: defaultdict(list)))
    for path in files:
        name = path.name
        cid = L.catalog_for_pending(name)
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as error:
            report.problem([name], f"{name}: cannot be read as JSON ({error})")
            continue
        if not isinstance(data, dict):
            report.problem([name], f"{name}: the top level must be an object of English text -> translations")
            continue
        for key, translations in data.items():
            if not isinstance(translations, dict):
                report.problem([name], f'{name}: "{short(key, 50)}": expected an object of languages')
                continue
            english = translations.get(L.SOURCE_LANG)
            missing = [l for l in L.LANGS if l not in translations]
            if missing:
                report.problem([name], f'{name}: "{short(key, 50)}": no translation for {", ".join(missing)}')
            for lang, value in translations.items():
                if lang != L.SOURCE_LANG and lang not in L.LANGS:
                    report.problem([name], f'{name}: "{short(key, 50)}": unknown language "{lang}"')
                    continue
                if lang == L.SOURCE_LANG and value == key:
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
                current, state = cat.value(key, lang)
                if current is None or (isinstance(current, str) and not current.strip()):
                    pass
                elif current == value:
                    if state != "translated":
                        cat.set(key, lang, value)
                        touched = True
                    else:
                        report.same += 1
                    continue
                elif state != "translated" and lang != L.SOURCE_LANG:
                    pass  # an untranslated placeholder Xcode left: fill it
                elif not take_pending:
                    report.conflict(names, f'CONFLICT {cid} [{lang}] "{short(key, 40)}": catalog has '
                                           f'"{short(current, 45)}", {", ".join(names)} has "{short(value, 45)}"')
                    continue
                else:
                    report.notes.append(f'replaced {cid} [{lang}] "{short(key, 40)}": "{short(current, 40)}" -> "{short(value, 40)}"')
                cat.set(key, lang, value)
                report.added[cid] += 1
                touched = True
            if is_new and touched:
                report.new_keys[cid] += 1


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
        description="Merge l10n-pending/*.json into the String Catalogs. "
                    "The instructions are at the top of this file.")
    parser.add_argument("files", nargs="*", help="pending files to merge (default: every l10n-pending/*.json)")
    parser.add_argument("--dry-run", action="store_true", help="write nothing")
    parser.add_argument("--take-pending", action="store_true",
                        help="where a pending file differs from the catalog, the pending file wins")
    parser.add_argument("--prefer", action="append", default=[], metavar="FILE",
                        help="where two pending files disagree, this one wins (repeatable, first match wins)")
    parser.add_argument("--remove", action="append", default=[], metavar="KEY",
                        help="delete this key from the app's catalog (a string no code uses any more)")
    parser.add_argument("--no-translate", action="append", default=[], metavar="KEY",
                        help="mark this key of the app's catalog as not to be translated")
    parser.add_argument("--keep-files", action="store_true", help="do not move merged files to merged/")
    args = parser.parse_args(argv)

    prefer = [p if p.endswith(".json") else p + ".json" for p in args.prefer]
    files = [Path(f) for f in args.files] if args.files else sorted(L.PENDING_DIR.glob("*.json"))
    report = Report()
    catalogs = {cid: L.Catalog(cid) for cid, path in L.CATALOGS.items() if path.exists()}

    wanted = collect(files, report)
    for cid in list(wanted):
        if cid not in catalogs:
            names = sorted({n for k in wanted[cid].values() for o in k.values() for n, _ in o})
            report.problem(names, f"{', '.join(names)}: the catalog {L.CATALOGS[cid]} does not exist")
            del wanted[cid]
    shared_copies(wanted, catalogs, report)
    apply(wanted, catalogs, report, args.take_pending, prefer)

    app = catalogs["app"]
    for key in args.remove:
        if app.strings.pop(key, None) is not None:
            report.notes.append(f'removed "{short(key, 60)}"')
        else:
            report.notes.append(f'--remove: not in the catalog: "{short(key, 60)}"')
    for key in args.no_translate:
        app.strings[key] = {"shouldTranslate": False}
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
