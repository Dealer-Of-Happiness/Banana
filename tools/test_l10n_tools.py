#!/usr/bin/env python3
"""Tests of the localization tools, on copies of the real catalogs.

    python3 tools/test_l10n_tools.py

The merge is the one step that writes into the catalogs every translation
lives in, so what it promises is tried here on a copy: nothing is replaced
silently, a second run changes nothing, plurals and format specifiers are
stored the way Xcode stores them.
"""
from __future__ import annotations

import io
import json
import shutil
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l10n_lib as L  # noqa: E402
import l10n_merge  # noqa: E402

ALL = {lang: None for lang in L.LANGS}


def entry(text_by_lang: dict | str) -> dict:
    """A complete entry: the same text for every language unless given."""
    if isinstance(text_by_lang, str):
        return {lang: f"{text_by_lang} [{lang}]" for lang in L.LANGS}
    base = {lang: f"x [{lang}]" for lang in L.LANGS}
    base.update(text_by_lang)
    return base


class MergeTests(unittest.TestCase):

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="l10n-test-"))
        self.saved = (dict(L.CATALOGS), L.PENDING_DIR, L.MERGED_DIR)
        for cid, path in self.saved[0].items():
            copy = self.tmp / f"{cid}.xcstrings"
            shutil.copy(path, copy)
            L.CATALOGS[cid] = copy
        L.PENDING_DIR = self.tmp / "pending"
        L.MERGED_DIR = L.PENDING_DIR / "merged"
        L.PENDING_DIR.mkdir()

    def tearDown(self):
        L.CATALOGS.clear()
        L.CATALOGS.update(self.saved[0])
        L.PENDING_DIR, L.MERGED_DIR = self.saved[1], self.saved[2]
        shutil.rmtree(self.tmp, ignore_errors=True)

    def pending(self, name: str, data: dict):
        (L.PENDING_DIR / name).write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")

    def merge(self, *args) -> tuple[int, str]:
        out = io.StringIO()
        with redirect_stdout(out):
            status = l10n_merge.main(list(args))
        return status, out.getvalue()

    def value(self, cid, key, lang):
        return L.Catalog(cid).value(key, lang)

    # -- the plain case

    def test_new_strings_are_merged_marked_translated_and_the_file_moves(self):
        self.pending("feat-a.json", {"Zebra crossing ahead": entry("Zebra")})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Zebra crossing ahead", "de"), ("Zebra [de]", "translated"))
        self.assertFalse((L.PENDING_DIR / "feat-a.json").exists())
        self.assertTrue((L.MERGED_DIR / "feat-a.json").exists())

    def test_a_second_run_changes_nothing(self):
        self.pending("feat-a.json", {"Zebra crossing ahead": entry("Zebra")})
        self.merge()
        before = L.CATALOGS["app"].read_text(encoding="utf-8")
        shutil.copy(L.MERGED_DIR / "feat-a.json", L.PENDING_DIR / "feat-a.json")
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertIn("merged 0 translations", out)
        self.assertEqual(before, L.CATALOGS["app"].read_text(encoding="utf-8"))
        # The second delivery of the same name does not overwrite the first.
        self.assertTrue((L.MERGED_DIR / "feat-a-2.json").exists())

    def test_the_rest_of_the_catalog_is_left_exactly_as_it_was(self):
        before = json.loads(self.saved[0]["app"].read_text(encoding="utf-8"))["strings"]
        self.pending("feat-a.json", {"Zebra crossing ahead": entry("Zebra")})
        self.merge()
        after = json.loads(L.CATALOGS["app"].read_text(encoding="utf-8"))["strings"]
        self.assertEqual(list(after)[:len(before)], list(before))
        for key, value in before.items():
            self.assertEqual(after[key], value)

    # -- conflicts

    def test_an_existing_translation_is_not_replaced_silently(self):
        key = "Cancel"
        old, _ = self.value("app", key, "de")
        self.pending("feat-a.json", {key: entry({"de": "Lieber nicht"})})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("CONFLICT app [de]", out)
        self.assertEqual(self.value("app", key, "de")[0], old)
        self.assertTrue((L.PENDING_DIR / "feat-a.json").exists(), "a file with an open conflict stays")

    def test_take_pending_replaces_and_says_so(self):
        key = "Cancel"
        self.pending("feat-a.json", {key: {lang: self.value("app", key, lang)[0] for lang in L.LANGS} | {"de": "Lieber nicht"}})
        status, out = self.merge("--take-pending")
        self.assertEqual(status, 0, out)
        self.assertIn("replaced app [de]", out)
        self.assertEqual(self.value("app", key, "de")[0], "Lieber nicht")

    def test_two_files_that_disagree_are_a_conflict_until_one_is_preferred(self):
        self.pending("feat-a.json", {"Zebra": entry({"de": "Zebra"})})
        self.pending("feat-b.json", {"Zebra": entry({"de": "Streifenpferd"})})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("the files disagree", out)
        self.assertEqual(self.value("app", "Zebra", "de"), (None, None))
        self.assertEqual(self.value("app", "Zebra", "fr")[0], "x [fr]", "what they agree on is merged")
        status, out = self.merge("--prefer", "feat-b")
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Zebra", "de")[0], "Streifenpferd")

    # -- format specifiers and plurals

    def test_swapped_arguments_of_different_types_are_numbered(self):
        self.pending("feat-a.json", {'%lld chats mention "%@"': entry({"de": "„%@“ kommt in %lld Chats vor"})
                                     | {lang: '%lld "%@"' for lang in L.LANGS if lang != "de"}})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", '%lld chats mention "%@"', "de")[0], "„%2$@“ kommt in %1$lld Chats vor")
        self.assertIn("numbered the arguments", out)

    def test_a_wrong_specifier_is_refused(self):
        self.pending("feat-a.json", {"%lld pages left": {lang: "%lld" for lang in L.LANGS} | {"de": "%@ Seiten übrig"}})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("PROBLEM", out)
        self.assertEqual(self.value("app", "%lld pages left", "de"), (None, None))
        self.assertEqual(self.value("app", "%lld pages left", "fr")[0], "%lld")

    def test_plurals_are_stored_as_the_catalog_stores_them(self):
        key = "%lld zebras"
        data = {lang: "%lld" for lang in L.LANGS}
        data["de"] = {"one": "%lld Zebra", "other": "%lld Zebras"}
        data["ru"] = {"one": "%lld зебра", "few": "%lld зебры", "many": "%lld зебр", "other": "%lld зебры"}
        data["en"] = {"one": "%lld zebra", "other": "%lld zebras"}
        self.pending("feat-a.json", {key: data})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        stored = json.loads(L.CATALOGS["app"].read_text(encoding="utf-8"))["strings"][key]["localizations"]
        self.assertEqual(stored["de"], {"variations": {"plural": {
            "one": {"stringUnit": {"state": "translated", "value": "%lld Zebra"}},
            "other": {"stringUnit": {"state": "translated", "value": "%lld Zebras"}}}}})
        self.assertEqual(sorted(stored["ru"]["variations"]["plural"]), ["few", "many", "one", "other"])
        self.assertEqual(stored["ja"], {"stringUnit": {"state": "translated", "value": "%lld"}})
        self.assertIn("en", stored)

    def test_a_russian_plural_without_few_is_refused(self):
        data = {lang: "%lld" for lang in L.LANGS}
        data["ru"] = {"one": "%lld зебра", "other": "%lld зебр"}
        self.pending("feat-a.json", {"%lld zebras": data})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("the plural lacks few, many", out)

    def test_a_missing_language_is_reported_and_the_rest_merged(self):
        data = entry("Zebra")
        del data["el"]
        self.pending("feat-a.json", {"Zebra": data})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("no translation for el", out)
        self.assertEqual(self.value("app", "Zebra", "de")[0], "Zebra [de]")

    # -- the right catalog

    def test_the_file_name_chooses_the_catalog(self):
        self.pending("feat-a.share-extension.json", {"Zebra share": entry("S")})
        self.pending("feat-a.widgets.json", {"Zebra widget": entry("W")})
        self.pending("feat-a.infoplist.json", {"NSZebraUsageDescription": entry("P") | {"en": "Zebras are counted."}})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("share", "Zebra share", "ja")[0], "S [ja]")
        self.assertEqual(self.value("widgets", "Zebra widget", "ja")[0], "W [ja]")
        self.assertEqual(self.value("app-infoplist", "NSZebraUsageDescription", "en")[0], "Zebras are counted.")
        self.assertEqual(self.value("app", "Zebra share", "ja"), (None, None))


class SpecifierTests(unittest.TestCase):

    def test_positions(self):
        self.assertEqual(L.specifiers("%@ of %lld")[0], {1: "@", 2: "lld"})
        self.assertEqual(L.specifiers("%2$lld von %1$@")[0], {2: "lld", 1: "@"})
        self.assertEqual(L.specifiers("100%% sure")[0], {})

    def test_problems(self):
        self.assertIsNone(L.specifier_problem("%@ of %@", "%2$@ von %1$@"))
        self.assertIsNotNone(L.specifier_problem("%@ of %lld", "%lld von %@"))
        self.assertIsNotNone(L.specifier_problem("%@ left", "übrig"))
        self.assertIsNone(L.specifier_problem("%lld pages", "Eine Seite", partial_ok=True))
        self.assertIsNotNone(L.specifier_problem("Ask ${applicationName}", "Frag ${appName}"))


class SwiftReaderTests(unittest.TestCase):

    def keys(self, source: str) -> list[str]:
        return [lit.text for lit in L.scan_source(source) if L.localized_context(lit)]

    def test_calls_that_localize(self):
        source = '''
        Text("Hello")
        // Text("Commented out")
        Button("Save", role: .cancel) {}
        .navigationTitle("Projects")
        let a = L10n.text("Used \\(count) memories")
        Text(verbatim: "not this")
        Text(done ? "Saved" : "Saving...")
        static let title: LocalizedStringResource = "Open Chat"
        let b = "\\(L10n.text("Page \\(n)")): \\(body)"
        print("not this either")
        '''
        self.assertEqual(self.keys(source), ["Hello", "Save", "Projects", "Used %@ memories", "Saved", "Saving...",
                                             "Open Chat", "Page %@"])

    def test_an_interpolation_matches_either_type(self):
        lit = next(l for l in L.scan_source('Text("Used \\(count) memories")'))
        self.assertTrue(lit.matches("Used %lld memories"))
        self.assertTrue(lit.matches("Used %@ memories"))
        self.assertFalse(lit.matches("Used memories"))


if __name__ == "__main__":
    unittest.main(verbosity=1)
