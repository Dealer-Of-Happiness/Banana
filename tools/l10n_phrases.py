#!/usr/bin/env python3
"""Check the phrase tables in Swift: the sentences the app itself writes into
a chat (Services/*Phrases.swift and every other `[AppLanguage: ...]` table).

    python3 tools/l10n_phrases.py
    python3 tools/l10n_phrases.py --missing traditionalChinese

They are not in the String Catalogs, because an answer is written in the
language of the conversation, not in the language of the interface. A table
that lacks a language does not fail to compile: the lookup falls back to
English, and a Greek user gets an English sentence in the middle of a Greek
chat. This script reads the sources and reports

- every `[AppLanguage: ...]` table that lacks one of the 14 languages
  (English and the 13 others; `--missing traditionalChinese` lists only the
  tables that lack that one, by file, line and name, for the engineer who
  writes it),
- every field whose placeholders ("{name}", "%@") differ from the English
  entry of the same table: a sentence that lost its "{date}" prints no date,
- every em dash or en dash in a string of those files,
- in the Traditional Chinese (Taiwan) entries, the same hard rules the
  catalogs are held to (tools/l10n_rules.json): no Cantonese wording, no
  Simplified character, no mainland term, full-width punctuation.

The unit test L10nCheckTests runs this script as well.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l10n_lib as L  # noqa: E402

CASES = ["english", "mandarin", "cantonese", "traditionalChinese", "russian", "ukrainian", "korean", "japanese",
         "french", "german", "greek", "italian", "spanish", "portuguese"]
TABLE = re.compile(r"(?:static\s+)?(?:let|var)\s+(\w+)\s*:\s*\[\s*([\w.]+\s*:\s*\[\s*)?AppLanguage\s*:\s*[^=\n]+=\s*\[")
# Tables that are deliberately partial, with the reason.
PARTIAL_OK = {
    # Only the languages whose sentence about a country starts with the
    # country and so needs its article or a plural verb. The others use
    # "{place}: {where}" and need neither.
    "PlacesData.swift:countrySubjects",
}


def table_body(src: str, start: int) -> str:
    """The text of the dictionary literal whose "[" is at src[start]."""
    depth, i, n = 0, start, len(src)
    while i < n:
        c = src[i]
        if c == '"' or (c == "#" and re.match(r'#+"', src[i:i + 6])):
            _, i = L._read_string(src, i)
            continue
        if c == "/" and src.startswith("//", i):
            i = src.find("\n", i)
            continue
        depth += (c == "[") - (c == "]")
        i += 1
        if depth == 0:
            break
    return src[start:i]


# "{verb}" is only in the languages whose sentence about a place starts with
# the place and has a verb that agrees with it ("liegt"/"liegen"); the
# others write "{place}: {where}".
OPTIONAL = {"{verb}"}
PLACEHOLDER = re.compile(r"\{[A-Za-z][A-Za-z0-9]*\}|%(?:\d+\$)?(?:@|lld|ld|d)")
LABEL = re.compile(r"(\w+)\s*:\s*(?:\[\s*)?\Z")


def language_entries(body: str) -> dict[str, str]:
    """-> {language case: the source of its entry}"""
    marks = top_level_languages(body, positions=True)
    out = {}
    for index, (name, at) in enumerate(marks):
        end = marks[index + 1][1] if index + 1 < len(marks) else len(body)
        out[name] = body[at:end]
    return out


def placeholders_by_field(entry: str) -> dict[str, set[str]]:
    """The placeholders of each labelled string of one language's entry:
    {"valid": {"{uuid}"}, ...}. Strings without a label (a bare String
    entry, the items of an array) are collected under "" or the array's
    label."""
    fields: dict[str, set[str]] = {}
    label = ""
    for lit in L.scan_source(entry):
        m = LABEL.search(lit.context)
        if m:
            label = m.group(1)
        text = "".join(v for kind, v in lit.segments if kind == "text")
        fields.setdefault(label, set()).update(PLACEHOLDER.findall(text))
    return fields


def placeholder_problems(name: str, body: str, where: str) -> list[str]:
    entries = language_entries(body)
    english = entries.get("english")
    if english is None:
        return []
    reference = placeholders_by_field(english)
    problems = []
    for language, entry in entries.items():
        if language == "english":
            continue
        own = placeholders_by_field(entry)
        for field, wanted in reference.items():
            if field not in own or own[field] == wanted:
                continue
            missing = sorted(wanted - own[field] - OPTIONAL)
            extra = sorted(own[field] - wanted - OPTIONAL)
            if not missing and not extra:
                continue
            detail = "; ".join(x for x in (f"lacks {' '.join(missing)}" if missing else "",
                                           f"adds {' '.join(extra)}" if extra else "") if x)
            problems.append(f"{where} {name} .{language} {field or '(text)'}: {detail}")
    return problems


SWITCH_CASE = re.compile(r"case\s+\.(\w+)\s*:")
NEXT_CASE = re.compile(r"\n\s*(?:case\s+[.\w]|default\s*:)")


def variant_problems(text_of: dict[str, str], where: str, rules: dict) -> list[str]:
    """The hard rules of a catalog language, applied to the entry of the
    AppLanguage case that writes it (L.PHRASE_RULES). An answer the app
    writes into a chat in Taipei must not say 喺 or 軟件 any more than a
    button may. `text_of` is {language case: the source of its entry}."""
    problems = []
    for case, lang in L.PHRASE_RULES.items():
        entry = text_of.get(case)
        if not entry:
            continue
        for lit in L.scan_source(entry):
            text = "".join(v for kind, v in lit.segments if kind == "text")
            # An English instruction to the model that names the language
            # in passing ("... (繁體中文，台灣用語) ...") is not Chinese text.
            if len(re.findall(r"[A-Za-z]", text)) > 2 * len(re.findall(r"[\u4E00-\u9FFF]", text)):
                continue
            simplified = L.SIMPLIFIED.search(text)
            if simplified:
                problems.append(f'{where} .{case}: a Simplified Chinese character "{simplified.group(0)}": {text[:60]}')
            for why, found in L.banned_hits(text, lang, rules):
                problems.append(f'{where} .{case}: {why} ("{found}"): {text[:60]}')
    return problems


def switch_entries(src: str) -> list[tuple[int, dict[str, str]]]:
    """Sentences that sit in a `switch language` and not in a table
    (`case .traditionalChinese: return Phrases(...)`): -> [(line, {case:
    source up to the next case})] for the cases the rules know."""
    found = []
    for m in SWITCH_CASE.finditer(src):
        if m.group(1) not in L.PHRASE_RULES:
            continue
        end = NEXT_CASE.search(src, m.end())
        found.append((src.count("\n", 0, m.start()) + 1, {m.group(1): src[m.end():end.start() if end else len(src)]}))
    return found


def top_level_languages(body: str, positions: bool = False) -> list:
    """`.german:` keys at the first nesting level of a dictionary literal."""
    found, depth, i, n = [], 0, 0, len(body)
    while i < n:
        c = body[i]
        if c == '"' or (c == "#" and re.match(r'#+"', body[i:i + 6])):
            _, i = L._read_string(body, i)
            continue
        if c == "/" and body.startswith("//", i):
            i = body.find("\n", i)
            continue
        if c in "[(":
            depth += 1
        elif c in "])":
            depth -= 1
        elif c == "." and depth == 1:
            m = re.match(r"\.(\w+)\s*:", body[i:])
            if m and m.group(1) in CASES + ["automatic"]:
                found.append((m.group(1), i) if positions else m.group(1))
                i += m.end()
                continue
        i += 1
    return found


def main(argv=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    # --missing <case>: only the tables that lack that language, one per
    # line, for whoever writes it after a merge brought new tables.
    only = argv[argv.index("--missing") + 1] if "--missing" in argv and argv.index("--missing") + 1 < len(argv) else None
    if only is not None and only not in CASES:
        print(f"unknown language case {only}; one of: {', '.join(CASES)}")
        return 2
    rules_path = Path(__file__).resolve().parent / "l10n_rules.json"
    rules = json.loads(rules_path.read_text(encoding="utf-8")) if rules_path.exists() else {}
    problems = []
    lacking = []
    tables = 0
    for path in L.swift_files(L.APP_DIR / "AIGoodbye"):
        src = Path(path).read_text(encoding="utf-8")
        rel = Path(path).relative_to(L.APP_DIR)
        for m in TABLE.finditer(src):
            name = m.group(1)
            body = table_body(src, m.end() - 1)
            nested = m.group(2) is not None
            line = src.count("\n", 0, m.start()) + 1
            if nested:
                # [Something: [AppLanguage: String]]: check each inner table.
                for inner in re.finditer(r"\.\w+\s*:\s*\[", body):
                    inner_body = table_body(body, inner.end() - 1)
                    languages = top_level_languages(inner_body)
                    if not languages:
                        continue
                    tables += 1
                    missing = [c for c in CASES if c not in languages]
                    at = line + body.count("\n", 0, inner.start())
                    inner_name = name + inner.group(0).split(':')[0].strip()
                    if missing and f"{rel.name}:{name}" not in PARTIAL_OK:
                        problems.append(f"{rel}:{at} {inner_name}: no {', '.join(missing)}")
                        if only in missing:
                            lacking.append(f"{rel}:{at} {inner_name}")
                    problems.extend(variant_problems(language_entries(inner_body), f"{rel}:{at} {inner_name}", rules))
                continue
            languages = top_level_languages(body)
            if not languages:
                continue
            tables += 1
            missing = [c for c in CASES if c not in languages]
            if missing and f"{rel.name}:{name}" not in PARTIAL_OK:
                problems.append(f"{rel}:{line} {name}: no {', '.join(missing)}")
                if only in missing:
                    lacking.append(f"{rel}:{line} {name}")
            if f"{rel.name}:{name}" not in PARTIAL_OK:
                problems.extend(placeholder_problems(name, body, f"{rel}:{line}"))
            problems.extend(variant_problems(language_entries(body), f"{rel}:{line} {name}", rules))
        for at, entry in switch_entries(src):
            problems.extend(variant_problems(entry, f"{rel}:{at} switch", rules))
        if "Phrases" in rel.name or TABLE.search(src):
            for lit in L.scan_swift(path):
                text = "".join(v for kind, v in lit.segments if kind == "text")
                # A dash between words. (A dash inside a character class of a
                # pattern that reads documents is not a phrase.)
                dash = L.dash_in(text) if re.search(r"\w\s?[\u2013\u2014]\s?\w|[^\[\-]\s[\u2013\u2014]\s", text) else None
                if dash:
                    problems.append(f"{rel}:{lit.line} {dash} in a phrase: {text[:70]}")
    if only is not None:
        for line in lacking:
            print(line)
        print(f"{len(lacking)} of {tables} phrase tables lack .{only}")
        return 1 if lacking else 0
    for line in problems:
        print("PROBLEM", line)
    print(f"{tables} phrase tables read")
    if problems:
        print(f"FAILED: {len(problems)} problem(s)")
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
