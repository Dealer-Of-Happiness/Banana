#!/usr/bin/env python3
"""Apply key renames to the String Catalogs.

A `l10n-pending/<branch>.renames.json` file is `{"Old English key": "New
English key"}`: the wording in the code changed (usually only its
capitals) and the translations stay as they are. This moves each entry to
its new key, keeps every translation, and moves the file to
`l10n-pending/merged/`. A file named `*.widgets.renames.json` goes to the
widgets' catalog, `*.share-extension.renames.json` to the share
extension's; every other file to the app's.

Run it BEFORE tools/l10n_merge.py:

    python3 tools/l10n_renames.py
"""
import json
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PENDING = ROOT / "l10n-pending"
CATALOGS = {
    "app": ROOT / "AIGoodbye/AIGoodbye/Localizable.xcstrings",
    "widgets": ROOT / "AIGoodbye/AiGoodbyeWidgets/Localizable.xcstrings",
    "share-extension": ROOT / "AIGoodbye/AiGoodbyeShare/Localizable.xcstrings",
}


def target(name: str) -> str:
    for kind in ("widgets", "share-extension"):
        if name.endswith(f".{kind}.renames.json"):
            return kind
    return "app"


def main() -> int:
    files = sorted(PENDING.glob("*.renames.json"))
    if not files:
        print("OK: no rename files")
        return 0
    loaded = {}
    for file in files:
        kind = target(file.name)
        path = CATALOGS[kind]
        if kind not in loaded:
            loaded[kind] = json.loads(path.read_text(encoding="utf-8"))
        strings = loaded[kind]["strings"]
        moved = kept = missing = 0
        for old, new in json.loads(file.read_text(encoding="utf-8")).items():
            if old == new:
                continue
            if old in strings and new not in strings:
                entry = strings.pop(old)
                # The source text changed with the key.
                entry.get("localizations", {}).pop("en", None)
                strings[new] = entry
                moved += 1
            elif old in strings and new in strings:
                # Both exist: the new key keeps what it has and takes
                # whatever only the old one had.
                have = strings[new].setdefault("localizations", {})
                for language, value in strings.pop(old).get("localizations", {}).items():
                    if language != "en":
                        have.setdefault(language, value)
                kept += 1
            elif new not in strings:
                print(f"MISSING {file.name}: neither \"{old}\" nor \"{new}\" is in the {kind} catalog")
                missing += 1
        print(f"{file.name}: {moved} moved, {kept} merged into an existing key, {missing} missing")
        if not missing:
            (PENDING / "merged").mkdir(exist_ok=True)
            shutil.move(str(file), str(PENDING / "merged" / file.name))
    for kind, catalog in loaded.items():
        raw = CATALOGS[kind].read_text(encoding="utf-8")
        text = json.dumps(catalog, ensure_ascii=False, indent=2)
        CATALOGS[kind].write_text(text + "\n" if raw.endswith("\n") else text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
