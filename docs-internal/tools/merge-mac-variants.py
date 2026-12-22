#!/usr/bin/env python3
"""Gives strings a wording of their own on the Mac.

    merge-mac-variants.py <Localizable.xcstrings> <variants.json> [--check]

The Mac app (Mac Catalyst) shows the same strings as the iPhone app, and
some of them say "tap", "Managed by iOS" and the like. A string catalog
can vary a string by device, and a Mac Catalyst app is given the "mac"
variant (checked in the running app). So the Mac's wording needs no code:
this writes it into the catalog as the "mac" device variation of the
string, and leaves what every other device shows exactly as it was.

The variants file is shaped like the other pending translation files,
with "en" as well: {"English key": {"en": "...", "de": "...", ...}}. A
language that is left out keeps its one wording everywhere (in Russian
"Нажмите" is right for a finger and for a mouse).

Run it after the pending translations have been merged: a key that is not
in the catalog yet, or a language the key has no translation for, is
reported and skipped. Running it twice changes nothing. With --check
nothing is written and the exit code says whether anything would be.
"""
import json
import sys


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def main():
    arguments = [a for a in sys.argv[1:] if a != "--check"]
    check = "--check" in sys.argv
    if len(arguments) != 2:
        print(__doc__)
        return 2
    catalog_path, variants_path = arguments
    with open(catalog_path, encoding="utf-8") as file:
        catalog = json.load(file)
    with open(variants_path, encoding="utf-8") as file:
        variants = json.load(file)

    strings = catalog["strings"]
    source = catalog.get("sourceLanguage", "en")
    changed, skipped = 0, []
    for key, wording in variants.items():
        entry = strings.get(key)
        if entry is None:
            skipped.append(f"{key!r}: not in the catalog")
            continue
        localizations = entry.setdefault("localizations", {})
        for language, mac_value in wording.items():
            existing = localizations.get(language)
            if existing is None:
                if language != source:
                    skipped.append(f"{key!r}: no {language} translation")
                    continue
                # The source language has no entry of its own: its text
                # is the key.
                other = unit(key)
            elif "stringUnit" in existing:
                other = {"stringUnit": dict(existing["stringUnit"])}
            elif "device" in existing.get("variations", {}):
                other = existing["variations"]["device"].get("other")
                if other is None:
                    skipped.append(f"{key!r}: {language} varies by device without an 'other'")
                    continue
            else:
                skipped.append(f"{key!r}: {language} already varies by something else")
                continue
            wanted = {"variations": {"device": {"mac": unit(mac_value), "other": other}}}
            if existing != wanted:
                localizations[language] = wanted
                changed += 1

    for line in skipped:
        print("skipped", line)
    print(f"{changed} wording(s) {'would be ' if check else ''}set for the Mac")
    if check:
        return 1 if changed else 0
    if changed:
        # The layout the catalog is kept in, so the diff is only what
        # changed.
        text = json.dumps(catalog, ensure_ascii=False, indent=2)
        with open(catalog_path, "w", encoding="utf-8") as file:
            file.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
