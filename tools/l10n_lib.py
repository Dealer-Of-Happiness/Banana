#!/usr/bin/env python3
"""Shared pieces of the localization tools (l10n_merge.py, l10n_check.py,
l10n_phrases.py).

Why a library: the merge and the check must agree on what a format
specifier is, how a catalog entry is shaped and which catalog a string
belongs to. The helper scripts used before 4.0 each had their own copy, and
a translation the merge accepted could still crash at run time (a "%@" fed
an integer) without any check noticing.

Nothing here needs a third-party package: plain Python 3.9 or newer.
"""
from __future__ import annotations

import bisect
import glob
import json
import os
import re
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
APP_DIR = REPO / "AIGoodbye"
PENDING_DIR = REPO / "l10n-pending"
MERGED_DIR = PENDING_DIR / "merged"

SOURCE_LANG = "en"
# The 12 translations every string needs. English is the source language.
LANGS = ["de", "el", "es", "fr", "it", "ja", "ko", "pt-BR", "ru", "uk", "zh-HK", "zh-Hans"]

CATALOGS = {
    "app": APP_DIR / "AIGoodbye" / "Localizable.xcstrings",
    "app-infoplist": APP_DIR / "AIGoodbye" / "InfoPlist.xcstrings",
    "app-shortcuts": APP_DIR / "AIGoodbye" / "AppShortcuts.xcstrings",
    "share": APP_DIR / "AiGoodbyeShare" / "Localizable.xcstrings",
    "share-infoplist": APP_DIR / "AiGoodbyeShare" / "InfoPlist.xcstrings",
    "widgets": APP_DIR / "AiGoodbyeWidgets" / "Localizable.xcstrings",
}

# Pending file name -> catalog. The first suffix that matches wins, so the
# longer ones come first. A plain "<branch>.json" is the app's catalog.
PENDING_SUFFIXES = [
    (".share-extension.infoplist.json", "share-infoplist"),
    (".share-infoplist.json", "share-infoplist"),
    (".share-extension.json", "share"),
    (".share.json", "share"),
    (".widgets.json", "widgets"),
    (".widget.json", "widgets"),
    (".infoplist.json", "app-infoplist"),
    (".appshortcuts.json", "app-shortcuts"),
    (".json", "app"),
]

# Where each target's Swift lives, and which catalog its "Localizable" table is.
TARGETS = {
    "app": {"sources": APP_DIR / "AIGoodbye", "build": "AIGoodbye", "catalog": "app"},
    "widgets": {"sources": APP_DIR / "AiGoodbyeWidgets", "build": "AiGoodbyeWidgets", "catalog": "widgets"},
    "share": {"sources": APP_DIR / "AiGoodbyeShare", "build": "AiGoodbyeShare", "catalog": "share"},
}
TABLE_CATALOG = {
    ("app", "Localizable"): "app",
    ("app", "AppShortcuts"): "app-shortcuts",
    ("app", "InfoPlist"): "app-infoplist",
    ("widgets", "Localizable"): "widgets",
    ("share", "Localizable"): "share",
    ("share", "InfoPlist"): "share-infoplist",
}

# CLDR plural categories a language needs when a string varies by number.
# (French, Spanish, Italian and Portuguese also know "many" for millions; the
# app never shows such counts, so it is accepted but not required.)
PLURAL_CATEGORIES = ["zero", "one", "two", "few", "many", "other"]
PLURAL_REQUIRED = {
    "ru": ["one", "few", "many", "other"],
    "uk": ["one", "few", "many", "other"],
    "ja": ["other"], "ko": ["other"], "zh-Hans": ["other"], "zh-HK": ["other"],
}
PLURAL_DEFAULT = ["one", "other"]


def plural_required(lang: str) -> list[str]:
    return PLURAL_REQUIRED.get(lang, PLURAL_DEFAULT)


def catalog_for_pending(name: str) -> str | None:
    for suffix, catalog in PENDING_SUFFIXES:
        if name.endswith(suffix):
            return catalog
    return None


# ---------------------------------------------------------------- catalogs

class Catalog:
    """One .xcstrings file, kept byte-stable: same key order, same indent,
    same trailing newline as found, so a merge shows only what it changed."""

    def __init__(self, cid: str, path: Path | None = None):
        self.id = cid
        self.path = Path(path) if path else CATALOGS[cid]
        self.raw = self.path.read_text(encoding="utf-8")
        self.data = json.loads(self.raw)
        self.strings: dict = self.data["strings"]

    def dumps(self) -> str:
        text = json.dumps(self.data, ensure_ascii=False, indent=2)
        return text + "\n" if self.raw.endswith("\n") else text

    def changed(self) -> bool:
        return self.dumps() != self.raw

    def save(self) -> bool:
        text = self.dumps()
        if text == self.raw:
            return False
        tmp = self.path.with_suffix(".xcstrings.tmp")
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, self.path)  # never leaves a half-written catalog
        self.raw = text
        return True

    def translatable(self, key: str) -> bool:
        return self.strings.get(key, {}).get("shouldTranslate", True) is not False

    def value(self, key: str, lang: str):
        """The stored translation: a str, a {plural category: str} dict, or
        None when there is none. Second result is the review state."""
        loc = self.strings.get(key, {}).get("localizations", {}).get(lang)
        return decode(loc) if loc else (None, None)

    def set(self, key: str, lang: str, value) -> None:
        entry = self.strings.setdefault(key, {})
        locs = entry.setdefault("localizations", {})
        locs[lang] = encode(value)
        # Languages stay in code order, as Xcode writes them.
        entry["localizations"] = {l: locs[l] for l in sorted(locs)}


def unit(value: str) -> dict:
    return {"stringUnit": {"state": "translated", "value": value}}


def encode(value) -> dict:
    if isinstance(value, str):
        return unit(value)
    return {"variations": {"plural": {c: unit(value[c]) for c in sorted(value)}}}


def decode(loc: dict):
    if "stringUnit" in loc:
        su = loc["stringUnit"]
        return su.get("value"), su.get("state")
    plural = loc.get("variations", {}).get("plural")
    if plural:
        values = {c: v.get("stringUnit", {}).get("value") for c, v in plural.items()}
        states = {v.get("stringUnit", {}).get("state") for v in plural.values()}
        return values, ("translated" if states == {"translated"} else "new")
    return None, None  # a shape these tools do not write (device variations)


def forms(value) -> list[tuple[str, str]]:
    """Every text of a translation with a label: one for a plain string, one
    per category for a plural."""
    if isinstance(value, str):
        return [("", value)]
    if isinstance(value, dict):
        return [(c, v) for c, v in value.items() if isinstance(v, str)]
    return []


# ------------------------------------------------------- format specifiers

_SPEC = re.compile(
    r"%%|%(?:(\d+)\$)?([-+0#]*\d*(?:\.\d+)?(?:lld|llu|lli|ld|lu|li|lf|d|i|u|@|f|g|e|s|c|x|X|a))"
)
_SHORTCUT_TOKEN = re.compile(r"\$\{[A-Za-z_][A-Za-z0-9_]*\}")


def specifiers(text: str):
    """-> ({argument position: conversion}, problem or None).

    "%@ of %lld" gives {1: "@", 2: "lld"}; "%2$lld von %1$@" gives the same
    after sorting. "%%" is a literal percent sign and no argument.
    """
    args: dict[int, str] = {}
    auto = 0
    explicit = implicit = False
    for m in _SPEC.finditer(text):
        if m.group(0) == "%%":
            continue
        if m.group(1):
            explicit = True
            pos = int(m.group(1))
        else:
            implicit = True
            auto += 1
            pos = auto
        conv = m.group(2)
        if pos in args and args[pos] != conv:
            return args, f"argument {pos} is used as %{args[pos]} and as %{conv}"
        args[pos] = conv
    if explicit and implicit:
        return args, "mixes numbered (%1$@) and unnumbered (%@) specifiers"
    return args, None


def specifier_problem(key_text: str, value: str, partial_ok: bool = False) -> str | None:
    """Why `value` cannot stand in for `key_text` at run time, or None.

    A mismatch is not cosmetic: "%@" formatted with an integer crashes.
    `partial_ok` is for plural forms, which may leave the number out
    ("One page") but must not invent or retype an argument.
    """
    want, _ = specifiers(key_text)
    got, problem = specifiers(value)
    if problem:
        return problem
    for pos, conv in got.items():
        if pos not in want:
            return f"has %{conv} as argument {pos}, the English has {len(want)} argument(s)"
        if want[pos] != conv:
            return f"argument {pos} is %{conv}, the English has %{want[pos]}"
    if not partial_ok and set(got) != set(want):
        missing = ", ".join(f"%{want[p]} (argument {p})" for p in sorted(set(want) - set(got)))
        return f"leaves out {missing}"
    if sorted(_SHORTCUT_TOKEN.findall(key_text)) != sorted(_SHORTCUT_TOKEN.findall(value)):
        return "the ${...} placeholders differ from the English"
    return None


def number_arguments(key_text: str, value: str) -> str | None:
    """Rewrite "%@ ... %lld" as "%2$@ ... %1$lld" when a translation swapped
    the arguments without numbering them and the swap is unambiguous (every
    argument of the English has a different type). Returns None when there is
    nothing to repair or the order cannot be told."""
    want, _ = specifiers(key_text)
    wanted = [want[p] for p in sorted(want)]
    found = [m for m in _SPEC.finditer(value) if m.group(0) != "%%"]
    if any(m.group(1) for m in found):
        return None
    got = [m.group(2) for m in found]
    if got == wanted or sorted(got) != sorted(wanted) or len(set(wanted)) != len(wanted):
        return None
    out, last = [], 0
    for m in found:
        out.append(value[last:m.start()])
        out.append(f"%{wanted.index(m.group(2)) + 1}${m.group(2)}")
        last = m.end()
    out.append(value[last:])
    return "".join(out)


DASHES = {"\u2014": "em dash", "\u2013": "en dash"}


def dash_in(text: str) -> str | None:
    for ch, name in DASHES.items():
        if ch in text:
            return name
    return None


# ------------------------------------------------------ Swift source scan
#
# A small reader for Swift string literals. It is the second opinion beside
# the compiler's own extraction (see load_stringsdata): the compiler only
# sees code it compiled, and the Mac menus sit behind
# `#if targetEnvironment(macCatalyst)`, which an iPhone build never compiles.

_ANY_SPEC = r"%(?:\d+\$)?(?:@|lld|llu|ld|lu|d|u|lf|f)"
_INTERP_SPECIFIER = re.compile(r',\s*specifier:\s*"([^"]+)"\s*$')


class Literal:
    __slots__ = ("path", "line", "col", "segments", "context", "trailer")

    def __init__(self, path, line, col, segments, context, trailer):
        self.path, self.line, self.col = path, line, col
        self.segments = segments      # [("text", str) | ("interp", expression)]
        self.context = context        # the source just before the opening quote
        self.trailer = trailer        # the source just after the closing quote

    @property
    def interpolated(self) -> bool:
        return any(kind == "interp" for kind, _ in self.segments)

    @property
    def text(self) -> str:
        """The literal as a catalog key would spell it; an interpolation whose
        type the reader cannot know shows as %@."""
        if not self.interpolated:
            return "".join(v for _, v in self.segments)
        out = []
        for kind, v in self.segments:
            if kind == "text":
                out.append(v.replace("%", "%%"))
            else:
                m = _INTERP_SPECIFIER.search(v)
                out.append(m.group(1) if m else "%@")
        return "".join(out)

    def key_pattern(self) -> re.Pattern:
        """Matches the catalog keys this literal can turn into: `\\(count)`
        becomes %lld for an Int and %@ for a String, and only the compiler
        knows which."""
        if not self.interpolated:
            return re.compile(re.escape(self.text) + r"\Z")
        out = []
        for kind, v in self.segments:
            if kind == "text":
                out.append(re.escape(v.replace("%", "%%")))
            else:
                m = _INTERP_SPECIFIER.search(v)
                out.append(re.escape(m.group(1)) if m else _ANY_SPEC)
        return re.compile("".join(out) + r"\Z")

    def matches(self, key: str) -> bool:
        if not self.interpolated:
            return key == self.text
        return self.key_pattern().match(key) is not None


_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", '"': '"', "'": "'", "\\": "\\"}


def _read_string(src: str, i: int, nested: list | None = None):
    """Read the literal that starts at src[i] (a quote or the # of a raw
    string). -> (segments, index after the closing delimiter). Literals
    inside an interpolation, as in "\(L10n.text("Page \(n)")): \(body)", are
    appended to `nested` as (start, segments, end)."""
    hashes = 0
    while src[i + hashes] == "#":
        hashes += 1
    j = i + hashes
    triple = src.startswith('"""', j)
    quote = '"""' if triple else '"'
    close = quote + "#" * hashes
    esc = "\\" + "#" * hashes
    j += len(quote)
    segments, buf, n = [], [], len(src)
    while j < n:
        if src.startswith(close, j):
            j += len(close)
            break
        if src.startswith(esc, j):
            k = j + len(esc)
            nxt = src[k] if k < n else ""
            if nxt == "(":
                depth, k, start = 1, k + 1, k + 1
                while k < n and depth:
                    c = src[k]
                    if c == '"' or (c == "#" and re.match(r'#+"', src[k:k + 6])):
                        inner, after = _read_string(src, k, nested)
                        if nested is not None:
                            nested.append((k, inner, after))
                        k = after
                        continue
                    depth += (c == "(") - (c == ")")
                    k += 1
                if buf:
                    segments.append(("text", "".join(buf)))
                    buf = []
                segments.append(("interp", src[start:k - 1].strip()))
                j = k
                continue
            if nxt == "u" and src.startswith("{", k + 1):
                end = src.find("}", k)
                try:
                    buf.append(chr(int(src[k + 2:end], 16)))
                except ValueError:
                    pass
                j = end + 1
                continue
            if nxt == "\n" and triple:  # line continuation
                j = k + 1
                continue
            buf.append(_ESCAPES.get(nxt, nxt))
            j = k + 1
            continue
        if src[j] == "\n" and not triple:
            break  # not a string after all (a stray quote): give up on it
        buf.append(src[j])
        j += 1
    if buf:
        segments.append(("text", "".join(buf)))
    if triple:
        segments = _strip_multiline(segments)
    return segments, j


def _strip_multiline(segments):
    """Swift drops the first newline, the last newline and the closing
    delimiter's indentation from a multi-line literal."""
    marks, parts = [], []
    for kind, v in segments:
        if kind == "text":
            parts.append(v)
        else:
            parts.append(f"\x00{len(marks)}\x01")
            marks.append(v)
    whole = "".join(parts)
    lines = whole.split("\n")
    indent = lines[-1] if lines and not lines[-1].strip() else ""
    body = lines[1:-1] if len(lines) >= 2 else lines
    body = [l[len(indent):] if l.startswith(indent) else l.lstrip() for l in body]
    whole = "\n".join(body)
    out = []
    for piece in re.split(r"(\x00\d+\x01)", whole):
        if piece.startswith("\x00"):
            out.append(("interp", marks[int(piece[1:-1])]))
        elif piece:
            out.append(("text", piece))
    return out


def scan_swift(path) -> list[Literal]:
    """Every string literal of a Swift file, comments skipped."""
    return scan_source(Path(path).read_text(encoding="utf-8"), path)


def scan_source(src: str, path="") -> list[Literal]:
    starts = [0]
    for m in re.finditer("\n", src):
        starts.append(m.end())
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if c == "/" and src.startswith("//", i):
            i = src.find("\n", i)
            if i < 0:
                break
            continue
        if c == "/" and src.startswith("/*", i):
            depth, i = 1, i + 2
            while i < n and depth:
                if src.startswith("/*", i):
                    depth, i = depth + 1, i + 2
                elif src.startswith("*/", i):
                    depth, i = depth - 1, i + 2
                else:
                    i += 1
            continue
        if c == "#" and src.startswith("#/", i):  # regex literal: may hold quotes
            end = src.find("/#", i + 2)
            i = end + 2 if end > 0 else i + 2
            continue
        if c == '"' or (c == "#" and re.match(r'#+"', src[i:i + 6])):
            nested: list = []
            segments, end = _read_string(src, i, nested)
            for at, segs, after in [(i, segments, end)] + nested:
                row = bisect.bisect_right(starts, at) - 1
                out.append(Literal(str(path), row + 1, at - starts[row] + 1, segs,
                                   src[max(0, at - 160):at], src[after:after + 40]))
            i = end
            continue
        i += 1
    return out


# Calls whose first string literal SwiftUI (or the app's helper) looks up in
# the catalog. A literal right after one of these is user-facing for certain.
_CALLS = (
    r"(?:\b(?:Text|Label|Button|Toggle|Picker|Section|Menu|Link|TextField|SecureField|"
    r"NavigationLink|DisclosureGroup|ProgressView|LabeledContent|ContentUnavailableView|"
    r"Tab|Stepper|DatePicker|ShareLink|GroupBox|Gauge|CommandMenu|ColorPicker|"
    r"LocalizedStringKey|LocalizedStringResource|IntentDialog|IntentDescription|NSLocalizedString)\("
    r"|\.(?:navigationTitle|navigationSubtitle|alert|confirmationDialog|accessibilityLabel|"
    r"accessibilityHint|accessibilityValue|help|badge)\("
    r"|\bL10n\.text\(|\bString\(localized:|\bAttributedString\(localized:"
    r"|(?:TypeDisplayRepresentation\(name|@Parameter\(title|DisplayRepresentation\(title|"
    r"IntentDialog\(full|categoryName):)"
)
_LOCALIZED_CONTEXTS = [
    re.compile(_CALLS + r"\s*\Z"),
    re.compile(r":\s*LocalizedStringResource\s*=\s*\Z"),
    # Text(done ? "Saved" : "Saving..."): both arms are looked up.
    re.compile(_CALLS + r"\s*[^()\"\n]*\?\s*\Z"),
    re.compile(_CALLS + r"\s*[^()\"\n]*\?\s*\"[^\"\n]*\"\s*:\s*\Z"),
]
_VERBATIM = re.compile(r"\bText\(verbatim:\s*\Z")


def localized_context(lit: Literal) -> bool:
    if _VERBATIM.search(lit.context):
        return False
    return any(rx.search(lit.context) for rx in _LOCALIZED_CONTEXTS)


def swift_files(root) -> list[str]:
    return sorted(glob.glob(str(Path(root) / "**" / "*.swift"), recursive=True))


def _shared_sources() -> dict[str, list[str]]:
    """Swift files a target compiles although they live in another target's
    folder (SharedInbox.swift sits in the app's Services and is also built
    into the share extension and the widgets). Read from the project file:
    the folders are synchronized groups, so only these exceptions are listed
    there one by one."""
    try:
        text = (APP_DIR / "AIGoodbye.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
    except OSError:
        return {}
    ident = r"[0-9A-Z]{24}"
    refs = dict(re.findall(rf"({ident}) /\* [^*]*? \*/ = \{{isa = PBXFileReference;[^}}]*?path = \"?([^;\"]+\.swift)\"?;", text))
    build_files = dict(re.findall(rf"({ident}) /\* [^*]*? \*/ = \{{isa = PBXBuildFile; fileRef = ({ident})", text))
    phases = {}
    for m in re.finditer(rf"({ident}) /\* Sources \*/ = \{{\s*isa = PBXSourcesBuildPhase;.*?files = \((.*?)\);", text, re.S):
        phases[m.group(1)] = re.findall(ident, m.group(2))
    out: dict[str, list[str]] = {}
    for m in re.finditer(r"isa = PBXNativeTarget;.*?buildPhases = \((.*?)\);.*?\bname = \"?([^;\"]+)\"?;", text, re.S):
        target = next((t for t, info in TARGETS.items() if info["build"] == m.group(2)), None)
        if not target:
            continue
        for phase in re.findall(ident, m.group(1)):
            for build_file in phases.get(phase, []):
                path = refs.get(build_files.get(build_file, ""))
                if path and (APP_DIR / path).exists():
                    out.setdefault(target, []).append(str(APP_DIR / path))
    return out


def target_sources(target: str) -> list[str]:
    """Every Swift file compiled into a target."""
    own = swift_files(TARGETS[target]["sources"])
    return own + [p for p in _shared_sources().get(target, []) if p not in own]


# ----------------------------------------------- the compiler's extraction

def find_derived_data(explicit: str | None = None) -> Path | None:
    """The build folder whose .stringsdata files to read: the one given, the
    one in L10N_DERIVED_DATA, this worktree's (~/Developer/aig-wt/dd/<name>),
    or Xcode's default."""
    candidates = [explicit, os.environ.get("L10N_DERIVED_DATA"),
                  str(REPO.parent / "dd" / REPO.name), str(APP_DIR / "DerivedData")]
    candidates += sorted(glob.glob(os.path.expanduser(
        "~/Library/Developer/Xcode/DerivedData/AIGoodbye-*")), key=os.path.getmtime, reverse=True)
    for c in candidates:
        if c and glob.glob(os.path.join(c, "Build", "Intermediates.noindex", "AIGoodbye.build")):
            return Path(c)
    return None


def load_stringsdata(derived: Path):
    """What the Swift compiler itself extracted (SWIFT_EMIT_LOC_STRINGS):
    -> [{target, table, key, source, line, col}]. Every configuration and
    architecture found is read, so a Mac Catalyst build in the same folder
    adds the Mac-only strings."""
    items = []
    base = derived / "Build" / "Intermediates.noindex" / "AIGoodbye.build"
    for target, info in TARGETS.items():
        pattern = str(base / "*" / f"{info['build']}.build" / "Objects-normal" / "*" / "*.stringsdata")
        for f in glob.glob(pattern):
            try:
                data = json.loads(Path(f).read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            for table, rows in data.get("tables", {}).items():
                for row in rows:
                    loc = row.get("location") or {}
                    items.append({
                        "target": target, "table": table, "key": row["key"],
                        "source": data.get("source"), "line": loc.get("startingLine"),
                        "col": loc.get("startingColumn"),
                    })
    return items
