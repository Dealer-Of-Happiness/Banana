#!/usr/bin/env python3
"""Is the app completely and correctly localized?

    python3 tools/l10n_check.py            # day to day: pending files count as translated
    python3 tools/l10n_check.py --strict   # before a release: everything must be in a catalog

Exit code 0 and a last line "OK" when nothing is wrong, 1 otherwise. The
unit test L10nCheckTests runs this same script, so a string added without
translations fails the test suite.

WHAT IS CHECKED
===============
1. Every user-facing string literal in the code (SwiftUI Text, Label, Button,
   Toggle, Picker, navigation titles, alerts, accessibility labels,
   L10n.text(...), intent titles and dialogs, the widget's and the share
   extension's strings) has an entry in the catalog of its target.
2. Every entry has all 12 translations, none empty, none left in a state
   other than "translated".
3. Format specifiers match the English ("%@", "%lld", "%1$@", "%.1f", the
   "${applicationName}" of App Shortcuts), plural forms included. A mismatch
   crashes or prints the wrong argument.
4. No em dash or en dash in any language, the English key included.
5. No translation that is still the English text where a real translation
   is expected, none in the wrong script (Latin letters only in Russian,
   Simplified characters in zh-HK, Russian letters in Ukrainian).
6. The glossary's hard rules (tools/l10n_rules.json): folders are called
   projects, the app is free so no price or purchase wording.
7. Info.plist permission texts exist in every language.
Reported without failing: keys no code uses any more (stale), with
--suspects the English literals in view code that never reach the catalog.

WHERE THE LIST OF STRINGS COMES FROM, AND HOW FAR TO TRUST IT
============================================================
Two sources, used together:

a) The compiler's own extraction. Every build writes one .stringsdata file
   per Swift file (build setting SWIFT_EMIT_LOC_STRINGS) with the exact key
   of every literal that becomes a LocalizedStringKey, a
   String.LocalizationValue (so L10n.text) or a LocalizedStringResource,
   including the ones inside the app's own components such as
   DSButton("Save") that no pattern could know about, and with "%lld" or
   "%@" already decided for each interpolation. The check reads them from
   the build folder (--derived-data, or $L10N_DERIVED_DATA, or
   ~/Developer/aig-wt/dd/<worktree>, or Xcode's DerivedData). It is exact
   for the code that was compiled, and only for that:
     - Code behind `#if targetEnvironment(macCatalyst)` or `#if DEBUG` is
       missing from an iPhone build. The Mac menus (App/MacCommands.swift)
       are the big case.
     - Files unchanged since the last build keep their old .stringsdata;
       each entry is therefore verified against the current source line
       and dropped when no literal is there any more.
     - A string that travels through a variable is invisible to it:
       `let title = "General"` shown later with Text(LocalizedStringKey(title))
       or L10n.text(String.LocalizationValue(title)).
     - A literal typed as String and shown with Text(someString) is never
       localized at all, so neither list knows it. --suspects prints the
       candidates; the screenshots are the real test for those.
     - NSLocalizedString("...") is not in it (the share extension uses it).
b) A reader for the Swift sources (l10n_lib.scan_swift). It finds every
   literal that directly follows a call known to localize (Text(, Label(,
   .navigationTitle(, L10n.text(, ...), whatever the platform conditions,
   and it is what keeps working with no build at all. It cannot see through
   the app's own components and it cannot tell %lld from %@, so an
   interpolated literal is accepted when any key of that shape exists.

Measured on release/3.0 when this was written: the compiler listed 1936
strings in the three targets. The source reader alone found 87 percent of
them; the other 238 go through the app's own components and typed results
(`countRow("Added", ...)`, `@Property(title: "Chats")`, a `return "..."`
whose type is LocalizedStringResource). The reader added 52 the compiler did
not list: 35 in the Mac menus, the share extension's NSLocalizedString calls
(the Swift compiler does not extract those at all) and a few behind other
`#if` conditions. So: with a build, the two together are complete for every
literal written at the place where it is shown; without a build, about one
string in eight is not checked. Build before the check that decides a
release.

`xcodebuild -exportLocalizations` gives the same compiler list wrapped in
an .xcloc bundle, but it rebuilds every target first and fails outright on
any build error, so the .stringsdata of the last normal build is used.
"""
from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l10n_lib as L  # noqa: E402

RULES_PATH = Path(__file__).resolve().parent / "l10n_rules.json"
GLOSSARY_PATH = Path(__file__).resolve().parent / "l10n_glossary.json"

LATIN = re.compile(r"[A-Za-zÀ-ÿ]")
SCRIPTS = {
    "ru": re.compile(r"[\u0400-\u04FF]"), "uk": re.compile(r"[\u0400-\u04FF]"),
    "el": re.compile(r"[\u0370-\u03FF\u1F00-\u1FFF]"),
    "ja": re.compile(r"[\u3040-\u30FF\u4E00-\u9FFF]"),
    "ko": re.compile(r"[\uAC00-\uD7AF]"),
    "zh-Hans": re.compile(r"[\u4E00-\u9FFF]"), "zh-HK": re.compile(r"[\u4E00-\u9FFF]"),
}
# Letters that give a wrong language away.
WRONG_LETTERS = {
    "uk": (re.compile(r"[ыэъёЫЭЪЁ]"), "a Russian letter"),
    "ru": (re.compile(r"[іїєґІЇЄҐ]"), "a Ukrainian letter"),
    "zh-HK": (re.compile(r"[这们说设请时间为没关开会话记录机电网页图过还进选择删应无长门问题语译个载对转换创显听读终输档态启动运验证备仅储当后来么让给从发现实际认识别处连结种类围]"),
                 "a Simplified Chinese character"),
    "zh-Hans": (re.compile(r"[這們說設請時間為沒關開會話記錄機電網頁圖過還進選擇刪應無長門問題語譯個載對轉換創顯聽讀寫終輸檔態啟動運驗證備僅儲當後來裡麼讓給從發現實際認識別處連結種類範圍嘅喺唔咗嘢冇]"),
                    "a Traditional or Cantonese character"),
}


class Findings:
    def __init__(self):
        self.errors = defaultdict(list)
        self.warnings = defaultdict(list)
        self.info: list[str] = []

    def error(self, section, line):
        self.errors[section].append(line)

    def warn(self, section, line):
        self.warnings[section].append(line)


def short(text, limit=80):
    text = text if isinstance(text, str) else json.dumps(text, ensure_ascii=False)
    text = text.replace("\n", "\\n")
    return text if len(text) <= limit else text[:limit - 1] + "…"


def load_rules():
    rules = json.loads(RULES_PATH.read_text(encoding="utf-8")) if RULES_PATH.exists() else {}
    if GLOSSARY_PATH.exists():
        rules["glossary"] = json.loads(GLOSSARY_PATH.read_text(encoding="utf-8")).get("terms", [])
    return rules


def strip_fixed(text: str, rules) -> str:
    """The text without what is the same in every language: specifiers,
    numbers, product and format names."""
    text = re.sub(r"%(?:\d+\$)?[-+0#]*\d*(?:\.\d+)?(?:lld|llu|ld|lu|lf|d|u|@|f|s)", " ", text)
    text = re.sub(r"\$\{[A-Za-z_]+\}", " ", text)
    for token in sorted(rules.get("same_in_every_language", []), key=len, reverse=True):
        text = re.sub(r"(?<![A-Za-z])" + re.escape(token) + r"(?![A-Za-z])", " ", text)
    text = re.sub(r"\b[\w.-]+/[\w.-]+\b|\b[\w-]+\.[a-z]{2,4}\b|\S+@\S+", " ", text)  # addresses, model ids
    return text


# ------------------------------------------------------------ the code side

def relocate(path: str | None) -> str | None:
    """A .stringsdata file names its source by the absolute path of the
    checkout that was built. Map it into this checkout."""
    if not path:
        return None
    if os.path.exists(path) and str(Path(path).resolve()).startswith(str(L.REPO)):
        return str(Path(path).resolve())
    marker = "/AIGoodbye/"
    if marker in path:
        candidate = L.APP_DIR / path.split(marker, 1)[1]
        if candidate.exists():
            return str(candidate.resolve())
    return None


def gather_code(derived: Path | None, findings: Findings):
    """-> (required, literals)
    required: {catalog id: {key: [where]}} for exact keys, plus
              {catalog id: [(Literal, where)]} under "~" for interpolated
              literals only the source reader saw.
    literals: {target: [Literal]} every string literal, for stale detection.
    """
    literals, by_file = {}, {}
    for target in L.TARGETS:
        literals[target] = []
        for f in L.target_sources(target):
            found = L.scan_swift(f)
            by_file[(target, str(Path(f).resolve()))] = found
            literals[target].extend(found)

    required = defaultdict(lambda: defaultdict(list))
    patterns = defaultdict(list)
    confirmed = set()   # id() of literals the compiler vouched for
    compiled = stale = 0
    if derived:
        for item in L.load_stringsdata(derived):
            cid = L.TABLE_CATALOG.get((item["target"], item["table"]))
            if cid is None:
                continue
            if item["line"] is None or item["table"] == "AppShortcuts":
                # App Shortcut phrases carry no location, or the provider's
                required[cid][item["key"]].append("App Shortcuts")
                compiled += 1
                continue
            src = relocate(item["source"])
            in_file = by_file.get((item["target"], src), []) if src else []
            here = [l for l in in_file if l.line == item["line"]]
            match = next((l for l in here if l.matches(item["key"])), None)
            if match is None:
                # A multi-line call: the literal starts on a later line than
                # the call the compiler reports. Accept the nearest match.
                near = [l for l in in_file if 0 <= l.line - item["line"] <= 3]
                match = next((l for l in near if l.matches(item["key"])), None)
            if match is None:
                stale += 1
                continue
            confirmed.add(id(match))
            compiled += 1
            required[cid][item["key"]].append(f"{Path(src).name}:{match.line}")

    # App Shortcut phrases: the compiler's metadata lists only the first
    # phrase of each shortcut, the catalog needs every one of them.
    for lit in literals.get("app", []):
        if not any(kind == "interp" and v == ".applicationName" for kind, v in lit.segments):
            continue
        key = "".join(v if kind == "text" else "${" + v.lstrip("\\.$") + "}" for kind, v in lit.segments)
        required["app-shortcuts"][key].append(f"{Path(lit.path).name}:{lit.line}")

    reader_total = reader_only = reader_agree = 0
    for target, lits in literals.items():
        cid = L.TARGETS[target]["catalog"]
        for lit in lits:
            if not L.localized_context(lit) or not lit.text.strip():
                continue
            reader_total += 1
            if id(lit) in confirmed:
                reader_agree += 1
                continue
            reader_only += 1
            where = f"{Path(lit.path).name}:{lit.line}"
            if lit.interpolated:
                patterns[cid].append((lit, where))
            else:
                required[cid][lit.text].append(where)

    if derived:
        findings.info.append(
            f"compiler extraction ({derived}): {compiled} strings verified against the sources, "
            f"{stale} outdated entries ignored")
        if compiled:
            findings.info.append(
                f"source reader: {reader_total} literals in known localizing calls; it found "
                f"{reader_agree} of the compiler's {compiled} ({100 * reader_agree // compiled}%) and "
                f"{reader_only} the compiler did not list (code not compiled for this platform, or changed since the build)")
    else:
        findings.info.append(
            "no build folder found: using the source reader only. Strings passed through the app's own "
            "components are NOT checked. Build once, or pass --derived-data, for the exact list.")
        findings.info.append(f"source reader: {reader_total} literals in known localizing calls")
    return required, patterns, literals


# --------------------------------------------------------- the catalog side

def check_entry(cat: L.Catalog, key: str, rules, findings: Findings, with_english: bool):
    entry = cat.strings[key]
    tag = cat.id
    locs = entry.get("localizations", {})
    english, _ = cat.value(key, L.SOURCE_LANG)
    reference = english if isinstance(english, str) else key
    if isinstance(english, dict):
        reference = english.get("other") or key
    if L.dash_in(key) and not with_english:
        findings.error("dashes", f'{tag} [en] "{short(key)}": {L.dash_in(key)} in the English key (change it in the code)')
    if with_english:
        if english is None:
            findings.error("missing translations", f'{tag} "{short(key)}": no English text')
        elif L.dash_in(json.dumps(english, ensure_ascii=False)):
            findings.error("dashes", f'{tag} [en] "{short(key)}": has a dash')
    core = strip_fixed(reference, rules)
    has_words = LATIN.search(core) is not None
    words = len(re.findall(r"[A-Za-zÀ-ÿ']{2,}", core))
    identical_ok = rules.get("identical_ok", {}).get(key, [])
    for lang in L.LANGS:
        value, state = cat.value(key, lang)
        if value is None:
            findings.error("missing translations", f'{tag} [{lang}] "{short(key)}"')
            continue
        if state != "translated":
            findings.error("not marked translated", f'{tag} [{lang}] "{short(key)}": state {state}')
        if isinstance(value, dict):
            lacking = [c for c in L.plural_required(lang) if c not in value]
            if lacking:
                findings.error("plural forms", f'{tag} [{lang}] "{short(key)}": lacks {", ".join(lacking)}')
        for category, text in L.forms(value):
            label = f'{tag} [{lang}{" " + category if category else ""}] "{short(key, 60)}"'
            if not isinstance(text, str) or not text.strip():
                findings.error("empty translations", label)
                continue
            problem = L.specifier_problem(reference, text, partial_ok=isinstance(value, dict))
            if problem:
                findings.error("format specifiers", f"{label}: {problem}: {short(text, 70)}")
            dash = L.dash_in(text)
            if dash:
                findings.error("dashes", f"{label}: {dash}: {short(text, 70)}")
            if text != text.strip() and reference == reference.strip():
                findings.error("stray spaces", f"{label}: leading or trailing space: {short(text, 60)!r}")
            if reference.endswith("...") != text.rstrip().endswith(("...", "…", "⋯")) and reference.endswith("..."):
                pass  # languages may end an in-progress label differently; not an error
            if not has_words or lang in identical_ok or "*" in identical_ok:
                continue
            script = SCRIPTS.get(lang)
            remainder = strip_fixed(text, rules)
            if script:
                if not script.search(text) and LATIN.search(remainder):
                    findings.error("still English", f"{label}: no {lang} script: {short(text, 70)}")
            elif text == reference and words >= 3:
                findings.error("still English", f"{label}: identical to the English")
            wrong = WRONG_LETTERS.get(lang)
            if wrong:
                hit = next(iter(wrong[0].findall(text)), None)
                if hit:
                    findings.error("wrong script", f'{label}: {wrong[1]} "{hit}": {short(text, 60)}')
            for rule in rules.get("banned", []):
                if lang not in rule.get("langs", [lang]):
                    continue
                if not re.search(rule["pattern"], text, re.IGNORECASE):
                    continue
                unless = rule.get("unless_english")
                if unless and re.search(unless, reference, re.IGNORECASE):
                    continue
                findings.error("glossary rules", f'{label}: {rule["why"]}: {short(text, 70)}')
    for term in rules.get("glossary", []):
        if not re.search(term["english"], reference, re.IGNORECASE):
            continue
        if term.get("unless_english") and re.search(term["unless_english"], reference, re.IGNORECASE):
            continue
        if key in term.get("except", []):
            continue
        for lang, pattern in term["expect"].items():
            value, _ = cat.value(key, lang)
            texts = [t for _, t in L.forms(value)]
            if texts and not any(re.search(pattern, t, re.IGNORECASE) for t in texts):
                findings.warn("glossary terms",
                              f'{tag} [{lang}] {term["term"]}: "{short(key, 50)}": {short(texts[0], 90)}')
    for rule in rules.get("banned_english", []):
        if re.search(rule["pattern"], reference, re.IGNORECASE):
            known = rules.get("english_wording_known", {}).get(key)
            if known:
                findings.warn("English wording (decided or reported, change in the code)", f'"{short(key)}": {known}')
            else:
                findings.error("glossary rules", f'{tag} [en] "{short(key)}": {rule["why"]}')


def check_infoplist(findings: Findings, catalogs):
    """Every permission text a target declares must be in its InfoPlist
    catalog, or the system asks in English."""
    project = (L.APP_DIR / "AIGoodbye.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
    declared = {"app-infoplist": set(re.findall(r"INFOPLIST_KEY_(NS\w+UsageDescription)", project))}
    for cid, plist in (("app-infoplist", L.APP_DIR / "AIGoodbye" / "Info.plist"),
                       ("share-infoplist", L.APP_DIR / "AiGoodbyeShare" / "Info.plist")):
        if plist.exists():
            try:
                with open(plist, "rb") as handle:
                    keys = plistlib.load(handle)
            except Exception:
                continue
            declared.setdefault(cid, set()).update(k for k in keys if k.endswith("UsageDescription"))
    for cid, keys in declared.items():
        cat = catalogs.get(cid)
        if not cat:
            continue
        for key in sorted(keys):
            if key not in cat.strings:
                findings.warn("permission texts", f"{cid}: {key} is declared for a target but has no localized entry "
                                                  f"(fine if only the widget or share extension declares it)")


def looks_like_ui(text: str) -> bool:
    if len(text) < 4 or len(text) > 160 or "\n" in text:
        return False
    if not re.match(r"[A-Z][a-z]", text) or re.search(r"[_/\\{}<>=]|\.(swift|json|png|md)\b", text):
        return False
    return " " in text.strip()


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Localization completeness check. Details at the top of this file.")
    parser.add_argument("--strict", action="store_true",
                        help="strings waiting in l10n-pending/*.json do not count as translated")
    parser.add_argument("--derived-data", help="build folder to read the compiler's .stringsdata from")
    parser.add_argument("--no-compiler", action="store_true", help="ignore any build folder, read the sources only")
    parser.add_argument("--suspects", action="store_true",
                        help="also list English literals in view code that reach no catalog")
    parser.add_argument("--all", action="store_true", help="print every line of every section (default: 40 each)")
    parser.add_argument("--json", metavar="FILE", help="also write the findings as JSON")
    args = parser.parse_args(argv)

    rules = load_rules()
    findings = Findings()
    catalogs = {cid: L.Catalog(cid) for cid, path in L.CATALOGS.items() if path.exists()}
    derived = None if args.no_compiler else L.find_derived_data(args.derived_data)
    required, patterns, literals = gather_code(derived, findings)

    pending: dict[str, dict] = defaultdict(dict)
    pending_files = sorted(L.PENDING_DIR.glob("*.json"))
    for path in pending_files:
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except ValueError as error:
            findings.error("pending files", f"{path.name}: not valid JSON ({error})")
            continue
        cid = L.catalog_for_pending(path.name)
        for key, tr in data.items():
            if isinstance(tr, dict) and all(l in tr for l in L.LANGS):
                pending[cid][key] = path.name
    if pending_files:
        findings.info.append(f"{len(pending_files)} file(s) wait in l10n-pending: run tools/l10n_merge.py")

    # 1. every string of the code is in its catalog
    waiting = 0
    for cid, keys in required.items():
        cat = catalogs.get(cid)
        for key, where in keys.items():
            if cat and key in cat.strings:
                continue
            if not LATIN.search(strip_fixed(key, rules)):
                continue  # "%@", "%lld / %lld": nothing to translate
            place = ", ".join(sorted(set(where))[:3])
            if key in pending.get(cid, {}) or (cid in ("widgets", "share") and key in pending.get("app", {})):
                waiting += 1
                if args.strict:
                    findings.error("in the code, only in a pending file",
                                   f'{cid} "{short(key)}" ({place}): in {pending[cid].get(key) or pending["app"][key]}')
                continue
            findings.error("in the code, in no catalog", f'{cid} "{short(key)}" ({place})')
    for cid, lits in patterns.items():
        cat = catalogs.get(cid)
        for lit, where in lits:
            if not LATIN.search(strip_fixed(lit.text, rules)):
                continue
            pool = list(cat.strings) if cat else []
            pool_pending = list(pending.get(cid, {}))
            if any(lit.matches(k) for k in pool):
                continue
            if any(lit.matches(k) for k in pool_pending):
                waiting += 1
                if args.strict:
                    findings.error("in the code, only in a pending file", f'{cid} "{short(lit.text)}" ({where})')
                continue
            findings.error("in the code, in no catalog",
                           f'{cid} "{short(lit.text)}" ({where}; each %@ may be %lld, the reader cannot tell)')
    if waiting and not args.strict:
        findings.info.append(f"{waiting} string(s) of the code are translated in pending files only (fine until release)")

    # 2-6. every entry of every catalog
    for cid, cat in catalogs.items():
        with_english = cid.endswith("infoplist") or cid == "app-shortcuts"
        for key in cat.strings:
            if cat.translatable(key):
                if "localizations" not in cat.strings[key]:
                    for lang in L.LANGS:
                        findings.error("missing translations", f'{cid} [{lang}] "{short(key)}"')
                    continue
                check_entry(cat, key, rules, findings, with_english)
    check_infoplist(findings, catalogs)

    # stale keys: in a catalog, used by no code
    for target, info in L.TARGETS.items():
        cid = info["catalog"]
        cat = catalogs.get(cid)
        if not cat:
            continue
        plain = {l.text for l in literals[target] if not l.interpolated}
        shaped = [l for l in literals[target] if l.interpolated]
        direct = set(required.get(cid, {}))
        by_variable = 0
        for key in cat.strings:
            if key in direct or not cat.translatable(key):
                continue
            if key in plain or any(l.matches(key) for l in shaped):
                by_variable += 1
                continue
            findings.warn("stale keys (no code uses them)", f'{cid} "{short(key, 100)}"')
        if by_variable:
            findings.info.append(f"{cid}: {by_variable} keys are looked up through a variable (the literal is in the code, "
                                 f"not inside a localizing call)")
    shortcuts = catalogs.get("app-shortcuts")
    if shortcuts and required.get("app-shortcuts"):
        for key in shortcuts.strings:
            if key not in required["app-shortcuts"]:
                findings.warn("stale keys (no code uses them)", f'app-shortcuts "{short(key, 100)}"')

    if args.suspects:
        app = catalogs["app"]
        known = set(required.get("app", {})) | set(app.strings)
        for lit in literals["app"]:
            rel = os.path.relpath(lit.path, L.APP_DIR)
            if lit.interpolated or "/Views/" not in "/" + rel and "/App/" not in "/" + rel:
                continue
            if L.localized_context(lit) or lit.text in known or not looks_like_ui(lit.text):
                continue
            if re.search(r"(print|Logger|log|assert\w*|fatalError|precondition\w*|systemName|systemImage|forKey|named|"
                         r"identifier|accessibilityIdentifier|verbatim|DSLog|os_log)[:(]\s*\Z", lit.context):
                continue
            findings.warn("suspects (English in view code, never looked up)", f'{rel}:{lit.line} "{short(lit.text)}"')

    limit = None if args.all else 40
    for line in findings.info:
        print("info:", line)
    for title, store in (("WARNING", findings.warnings), ("ERROR", findings.errors)):
        for section, lines in store.items():
            print(f"\n{title}: {section}: {len(lines)}")
            for line in lines[:limit]:
                print("  " + line)
            if limit and len(lines) > limit:
                print(f"  ... and {len(lines) - limit} more (--all shows them)")
    if args.json:
        Path(args.json).write_text(json.dumps(
            {"errors": findings.errors, "warnings": findings.warnings, "info": findings.info},
            ensure_ascii=False, indent=1), encoding="utf-8")
    total = sum(len(v) for v in findings.errors.values())
    keys = sum(len(c.strings) for c in catalogs.values())
    if total:
        print(f"\nFAILED: {total} problem(s) in {len(findings.errors)} group(s); {keys} keys in {len(catalogs)} catalogs")
        return 1
    print(f"\n{keys} keys in {len(catalogs)} catalogs, {len(L.LANGS)} translations each")
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
