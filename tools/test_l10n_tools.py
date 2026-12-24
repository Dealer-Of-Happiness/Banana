#!/usr/bin/env python3
"""Tests of the localization tools, on copies of the real catalogs.

    python3 tools/test_l10n_tools.py

The merge is the one step that writes into the catalogs every translation
lives in, so what it promises is tried here on a copy: nothing is replaced
silently, a second run changes nothing, plurals and format specifiers are
stored the way Xcode stores them, a Mac wording survives whatever a later
file does, and one run takes every kind of pending file. The check's rules
for device variations and for touch wording on a Mac are tried on small
catalogs made here.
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
import l10n_check  # noqa: E402
import l10n_merge  # noqa: E402

ALL = {lang: None for lang in L.LANGS}


def entry(text_by_lang: dict | str) -> dict:
    """A complete entry: the same text for every language unless given."""
    if isinstance(text_by_lang, str):
        return {lang: f"{text_by_lang} [{lang}]" for lang in L.LANGS}
    base = {lang: f"x [{lang}]" for lang in L.LANGS}
    base.update(text_by_lang)
    return base


class Sandbox(unittest.TestCase):
    """Copies of the real catalogs and an empty l10n-pending, for one test."""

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

    def stored(self, cid, key, lang):
        """The entry as the catalog file has it."""
        strings = json.loads(L.CATALOGS[cid].read_text(encoding="utf-8"))["strings"]
        return strings.get(key, {}).get("localizations", {}).get(lang)

    def pending(self, name: str, data: dict):
        (L.PENDING_DIR / name).write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")

    def merge(self, *args) -> tuple[int, str]:
        out = io.StringIO()
        with redirect_stdout(out):
            status = l10n_merge.main(list(args))
        return status, out.getvalue()

    def value(self, cid, key, lang):
        return L.Catalog(cid).value(key, lang)


class MergeTests(Sandbox):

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


class OneCommandTests(Sandbox):
    """Everything a wave leaves in l10n-pending goes in with one run: key
    renames, translations, better wordings, Mac wordings, removals."""

    # -- Mac wordings (*.mac-variants.json)

    def mac(self, key="Cancel", **wordings):
        self.pending("feat-a.mac-variants.json", {key: wordings})

    def test_a_mac_wording_is_stored_as_the_device_variation_and_the_rest_stays(self):
        before_fr = self.stored("app", "Cancel", "fr")
        german, _ = self.value("app", "Cancel", "de")
        self.mac(en="Click Cancel", de="Klick auf Abbrechen")
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.stored("app", "Cancel", "de"), {"variations": {"device": {
            "mac": {"stringUnit": {"state": "translated", "value": "Klick auf Abbrechen"}},
            "other": {"stringUnit": {"state": "translated", "value": german}}}}})
        # The English every other device shows is the key itself.
        self.assertEqual(self.value("app", "Cancel", "en")[0], {"mac": "Click Cancel", "other": "Cancel"})
        self.assertEqual(self.stored("app", "Cancel", "fr"), before_fr, "a language that is left out keeps its one wording")
        self.assertTrue((L.MERGED_DIR / "feat-a.mac-variants.json").exists())

    def test_a_mac_wording_twice_changes_nothing(self):
        self.mac(en="Click Cancel", de="Klick auf Abbrechen")
        self.merge()
        before = L.CATALOGS["app"].read_text(encoding="utf-8")
        self.mac(en="Click Cancel", de="Klick auf Abbrechen")
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(before, L.CATALOGS["app"].read_text(encoding="utf-8"))

    def test_an_english_iphone_wording_an_older_tool_got_wrong_is_put_right(self):
        # merge-mac-variants.py once left the Mac wording for every device.
        cat = L.Catalog("app")
        cat.set("Cancel", "en", L.ByDevice(mac="Click Cancel", other="Click Cancel"))
        cat.save()
        self.mac(en="Click Cancel")
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Cancel", "en")[0], {"mac": "Click Cancel", "other": "Cancel"})

    def test_a_different_mac_wording_is_a_conflict_until_the_file_may_win(self):
        self.mac(de="Klick auf Abbrechen")
        self.merge()
        self.mac(de="Abbrechen anklicken")
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("CONFLICT app [de mac]", out)
        self.assertEqual(L.on_mac(self.value("app", "Cancel", "de")[0]), "Klick auf Abbrechen")
        status, out = self.merge("--take-pending")
        self.assertEqual(status, 0, out)
        self.assertEqual(L.on_mac(self.value("app", "Cancel", "de")[0]), "Abbrechen anklicken")

    def test_a_mac_wording_for_a_key_or_language_that_is_not_there_is_a_problem(self):
        self.mac(key="Zebra never merged", de="Zebra")
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("nothing to give a Mac wording to", out)

    def test_a_mac_wording_is_checked_like_any_translation(self):
        key = next(k for k in L.Catalog("app").strings if k.count("%@") == 1 and "%lld" not in k)
        self.mac(key=key, de="Kein Platzhalter")
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("PROBLEM", out)
        self.assertNotIsInstance(self.value("app", key, "de")[0], L.ByDevice)

    def test_a_mac_wording_may_be_a_plural(self):
        key = "%lld zebras"
        data = {lang: "%lld" for lang in L.LANGS}
        data["de"] = {"one": "%lld Zebra", "other": "%lld Zebras"}
        self.pending("feat-a.json", {key: data})
        self.mac(key=key, de={"one": "%lld Zebra am Mac", "other": "%lld Zebras am Mac"})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        value, state = self.value("app", key, "de")
        self.assertEqual(state, "translated")
        self.assertEqual(value, {"mac": {"one": "%lld Zebra am Mac", "other": "%lld Zebras am Mac"},
                                 "other": {"one": "%lld Zebra", "other": "%lld Zebras"}})
        self.assertEqual(self.stored("app", key, "de")["variations"]["device"]["mac"]["variations"]["plural"]["one"],
                         {"stringUnit": {"state": "translated", "value": "%lld Zebra am Mac"}})

    def test_a_translation_with_a_mac_wording_keeps_it_through_a_later_merge(self):
        german, _ = self.value("app", "Cancel", "de")
        self.mac(de="Klick auf Abbrechen")
        self.merge()
        same = {lang: L.base(self.value("app", "Cancel", lang)[0]) for lang in L.LANGS}
        self.pending("feat-b.json", {"Cancel": same})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertIn("merged 0 translations", out)
        self.pending("feat-c.json", {"Cancel": same | {"de": "Lieber nicht"}})
        status, out = self.merge()
        self.assertEqual(status, 1, "the iPhone wording differs: a conflict as for any string")
        self.assertEqual(self.value("app", "Cancel", "de")[0], {"mac": "Klick auf Abbrechen", "other": german})
        status, out = self.merge("--take-pending")
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Cancel", "de")[0], {"mac": "Klick auf Abbrechen", "other": "Lieber nicht"})
        self.assertIn("Mac wording was kept", out)

    def test_keep_catalog_leaves_a_difference_alone_without_a_conflict(self):
        old, _ = self.value("app", "Cancel", "de")
        self.pending("feat-a.json", {"Cancel": {lang: self.value("app", "Cancel", lang)[0] for lang in L.LANGS} | {"de": "Lieber nicht"}})
        status, out = self.merge("--keep-catalog")
        self.assertEqual(status, 0, out)
        self.assertIn("kept app [de]", out)
        self.assertEqual(self.value("app", "Cancel", "de")[0], old)

    # -- better wordings (*.fixes.json)

    def test_a_fix_rewords_the_languages_it_names_and_no_others(self):
        french = self.stored("app", "Cancel", "fr")
        self.mac(de="Klick auf Abbrechen")
        self.pending("feat-a.fixes.json", {"Cancel": {"de": "Lieber nicht"}})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Cancel", "de")[0], {"mac": "Klick auf Abbrechen", "other": "Lieber nicht"})
        self.assertEqual(self.stored("app", "Cancel", "fr"), french)
        self.assertIn("1 wording(s) corrected", out)

    def test_a_fix_for_a_key_that_is_not_there_is_a_problem(self):
        self.pending("feat-a.fixes.json", {"Zebra never merged": {"de": "Zebra"}})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("only rewords what is there", out)
        self.assertNotIn("Zebra never merged", L.Catalog("app").strings)

    # -- key renames (*.renames.json)

    def test_a_rename_moves_the_entry_where_it_stands_with_every_translation(self):
        cat = L.Catalog("app")
        position = list(cat.strings).index("Cancel")
        before = {lang: cat.value("Cancel", lang) for lang in L.LANGS}
        self.pending("feat-a.renames.json", {"Cancel": "Cancel It"})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        after = L.Catalog("app")
        self.assertNotIn("Cancel", after.strings)
        self.assertEqual(list(after.strings).index("Cancel It"), position)
        self.assertEqual({lang: after.value("Cancel It", lang) for lang in L.LANGS}, before)
        # A second delivery of the same rename finds it done.
        self.pending("feat-a.renames.json", {"Cancel": "Cancel It"})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertIn("1 were done already", out)

    def test_a_rename_keeps_a_mac_wording_and_moves_the_english_with_the_key(self):
        self.mac(en="Click Cancel", de="Klick auf Abbrechen")
        self.merge()
        self.pending("feat-a.renames.json", {"Cancel": "Cancel It"})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Cancel It", "en")[0], {"mac": "Click Cancel", "other": "Cancel It"})
        self.assertEqual(L.on_mac(self.value("app", "Cancel It", "de")[0]), "Klick auf Abbrechen")
        self.assertIn("check app [en]", out, "the Mac's English still says the old text: somebody has to look")

    def test_a_rename_that_changes_the_arguments_is_refused(self):
        key = next(k for k in L.Catalog("app").strings if k.count("%@") == 1 and "%lld" not in k)
        self.pending("feat-a.renames.json", {key: key.replace("%@", "%lld")})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("no longer fit", out)
        self.assertIn(key, L.Catalog("app").strings)

    def test_a_rename_of_a_key_nobody_has_is_a_problem(self):
        self.pending("feat-a.renames.json", {"Zebra never merged": "Zebra still not"})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("needs its 13 translations", out)

    def test_the_file_name_chooses_the_catalog_for_every_kind(self):
        self.assertEqual(L.pending_kind("fix-x.widgets.renames.json"), "renames")
        self.assertEqual(L.catalog_for_pending("fix-x.widgets.renames.json"), "widgets")
        self.assertEqual(L.catalog_for_pending("fix-x.share-extension.mac-variants.json"), "share")
        self.assertEqual(L.catalog_for_pending("fix-x.infoplist.fixes.json"), "app-infoplist")
        self.assertEqual(L.catalog_for_pending("fix-x.remove.json"), "app")
        self.assertEqual(L.pending_kind("fix-x.json"), "translations")

    # -- removals (*.remove.json) and what brings a key back

    def unused_key(self):
        """A key in the catalog that no Swift file spells out."""
        cat = L.Catalog("app")
        cat.strings["Zebra nobody shows"] = {"localizations": {lang: L.unit(f"Zebra [{lang}]") for lang in L.LANGS}}
        cat.save()
        return "Zebra nobody shows"

    def test_an_unused_key_is_removed_and_its_entry_kept_aside(self):
        key = self.unused_key()
        self.pending("feat-a.remove.json", {key: ""})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertNotIn(key, L.Catalog("app").strings)
        self.assertEqual(L.removed_entries()["app"][key]["localizations"]["de"], L.unit("Zebra [de]"))
        # ... and --restore puts it back as it was.
        status, out = self.merge("--restore", key)
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", key, "de"), ("Zebra [de]", "translated"))

    def test_a_key_the_code_still_spells_out_is_not_removed(self):
        self.pending("feat-a.remove.json", ["Cancel"])
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("is still in the code", out)
        self.assertIn("Cancel", L.Catalog("app").strings)

    def test_a_removed_key_the_code_looks_up_comes_back_by_itself(self):
        # "Cancel" with a reason is removed whatever the sources say, and
        # the same run sees Button("Cancel") in the code and restores it:
        # what another branch reused is never lost.
        before = self.stored("app", "Cancel", "ja")
        self.pending("feat-a.remove.json", {"Cancel": "pretending that nothing looks it up"})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertIn("back in the catalog", out)
        self.assertEqual(self.stored("app", "Cancel", "ja"), before)

    def test_a_removed_key_comes_back_for_a_rename(self):
        key = self.unused_key()
        self.pending("feat-a.remove.json", [key])
        self.merge()
        self.pending("feat-b.renames.json", {key: "Zebra somebody shows"})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Zebra somebody shows", "ko"), ("Zebra [ko]", "translated"))

    # -- all of it at once

    def test_one_run_takes_every_kind_of_file_in_the_right_order(self):
        key = self.unused_key()
        self.pending("fix-a.renames.json", {"Cancel": "Cancel It"})
        self.pending("fix-a.json", {"Zebra crossing ahead": entry("Zebra")})
        self.pending("fix-a.fixes.json", {"Cancel It": {"de": "Lieber nicht"}})          # speaks of the new key
        self.pending("fix-a.mac-variants.json", {"Zebra crossing ahead": {"en": "Zebra crossing, click", "de": "Zebra, klick"},
                                                 "Cancel It": {"de": "Klick auf Lieber nicht"}})
        self.pending("fix-a.remove.json", [key])
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        cat = L.Catalog("app")
        self.assertEqual(cat.value("Cancel It", "de")[0], {"mac": "Klick auf Lieber nicht", "other": "Lieber nicht"})
        self.assertEqual(cat.value("Zebra crossing ahead", "de")[0], {"mac": "Zebra, klick", "other": "Zebra [de]"})
        self.assertEqual(cat.value("Zebra crossing ahead", "en")[0], {"mac": "Zebra crossing, click", "other": "Zebra crossing ahead"})
        self.assertNotIn(key, cat.strings)
        self.assertEqual(sorted(p.name for p in L.PENDING_DIR.glob("*.json")), [], "every file moved to merged/")
        before = L.CATALOGS["app"].read_text(encoding="utf-8")
        status, out = self.merge()
        self.assertEqual(before, L.CATALOGS["app"].read_text(encoding="utf-8"))


class DeviceVariationTests(unittest.TestCase):
    """The library reads and writes what Xcode calls "vary by device"."""

    MAC = {"variations": {"device": {
        "mac": {"stringUnit": {"state": "translated", "value": "Zum Sprechen klicken"}},
        "other": {"stringUnit": {"state": "translated", "value": "Zum Sprechen tippen"}}}}}
    MAC_PLURAL = {"variations": {"device": {
        "mac": {"variations": {"plural": {
            "one": {"stringUnit": {"state": "translated", "value": "%lld Klick"}},
            "other": {"stringUnit": {"state": "translated", "value": "%lld Klicks"}}}}},
        "other": {"stringUnit": {"state": "translated", "value": "%lld Mal tippen"}}}}}

    def test_read_and_written_back_unchanged(self):
        for shape in (self.MAC, self.MAC_PLURAL):
            value, state = L.decode(shape)
            self.assertIsInstance(value, L.ByDevice)
            self.assertEqual(state, "translated")
            self.assertEqual(L.encode(value), shape)

    def test_every_wording_is_listed_for_the_checks(self):
        value, _ = L.decode(self.MAC_PLURAL)
        self.assertEqual(L.texts(value), [("mac one", "%lld Klick", True), ("mac other", "%lld Klicks", True),
                                          ("other", "%lld Mal tippen", False)])
        self.assertEqual(L.base(value), "%lld Mal tippen")
        self.assertEqual(L.on_mac(value), {"one": "%lld Klick", "other": "%lld Klicks"})
        self.assertEqual(L.on_mac("Abbrechen"), "Abbrechen", "one wording is the Mac's too")

    def test_one_untranslated_variant_makes_the_whole_translation_untranslated(self):
        shape = json.loads(json.dumps(self.MAC))
        shape["variations"]["device"]["mac"]["stringUnit"]["state"] = "new"
        self.assertEqual(L.decode(shape)[1], "new")

    def test_every_device_variation_of_the_real_catalogs_is_read(self):
        seen = 0
        for cid, path in L.CATALOGS.items():
            for key, item in L.Catalog(cid).strings.items():
                for lang, loc in item.get("localizations", {}).items():
                    if "device" in loc.get("variations", {}):
                        seen += 1
                        value, _ = L.decode(loc)
                        self.assertTrue(all(isinstance(t, str) and t for _, t in L.forms(value)), (cid, key, lang))
                        self.assertEqual(L.encode(value), loc, (cid, key, lang))
        self.assertGreater(seen, 100, "the catalog has Mac wordings; if none are found the reader is broken")


class CheckTests(unittest.TestCase):
    """What l10n_check.py says about one entry, on a catalog made here."""

    RULES = l10n_check.load_rules()

    def findings(self, key: str, localizations: dict, cid: str = "app") -> dict:
        tmp = Path(tempfile.mkdtemp(prefix="l10n-check-")) / "Localizable.xcstrings"
        # A filler in each language's own script, with the key's arguments.
        words = {"de": "Öffnen", "el": "Άνοιγμα", "es": "Abrir", "fr": "Ouvrir", "it": "Apri", "ja": "開く", "ko": "열기",
                 "pt-BR": "Abrir", "ru": "Открыть", "uk": "Відкрити", "zh-HK": "開啟", "zh-Hans": "打开", "zh-Hant": "打開"}
        arguments = "".join(" %" + conv for _, conv in sorted(L.specifiers(key)[0].items()))
        complete = {lang: L.unit(words[lang] + arguments) for lang in L.LANGS}
        complete.update({lang: L.encode(value) for lang, value in localizations.items()})
        tmp.write_text(json.dumps({"sourceLanguage": "en", "strings": {key: {"localizations": complete}}, "version": "1.0"},
                                  ensure_ascii=False), encoding="utf-8")
        found = l10n_check.Findings()
        l10n_check.check_entry(L.Catalog(cid, tmp), key, self.RULES, found, with_english=False)
        shutil.rmtree(tmp.parent, ignore_errors=True)
        return {section: lines for section, lines in found.errors.items()}

    def test_a_complete_entry_with_mac_wordings_passes(self):
        self.assertEqual(self.findings("Tap to open", {
            "en": L.ByDevice(mac="Click to open", other="Tap to open"),
            "de": L.ByDevice(mac="Zum Öffnen klicken", other="Zum Öffnen tippen"),
            "ru": "Нажмите, чтобы открыть"}), {})

    def test_each_variant_has_its_specifiers_checked(self):
        errors = self.findings("Tap %@ to open", {
            "en": L.ByDevice(mac="Click %@ to open", other="Tap %@ to open"),
            "de": L.ByDevice(mac="Zum Öffnen klicken", other="Zum Öffnen auf %@ tippen")})
        self.assertIn("format specifiers", errors)
        self.assertIn("[de mac]", errors["format specifiers"][0])

    def test_each_variant_has_its_dashes_checked(self):
        errors = self.findings("Tap to open", {
            "en": L.ByDevice(mac="Click to open", other="Tap to open"),
            "de": L.ByDevice(mac="Klicken " + chr(0x2014) + " öffnen", other="Zum Öffnen tippen")})
        self.assertIn("dashes", errors)

    def test_a_plural_inside_a_variant_needs_its_categories(self):
        errors = self.findings("%lld taps", {
            "en": L.ByDevice(mac={"one": "%lld click", "other": "%lld clicks"}, other={"one": "%lld tap", "other": "%lld taps"}),
            "ru": L.ByDevice(mac={"one": "%lld щелчок", "other": "%lld щелчков"}, other="%lld нажатий")})
        self.assertIn("plural forms", errors)
        self.assertIn("[ru mac]", errors["plural forms"][0])
        self.assertIn("few, many", errors["plural forms"][0])

    def test_a_variation_without_an_other_leaves_the_iphone_without_text(self):
        errors = self.findings("Open it", {"de": L.ByDevice(mac="Öffnen")})
        self.assertIn("device variations", errors)

    def test_the_english_an_iphone_shows_must_be_the_key(self):
        errors = self.findings("Tap to open", {"en": L.ByDevice(mac="Click to open", other="Click to open")})
        self.assertIn("English differs from the code", errors)

    def test_tap_in_english_needs_a_mac_wording(self):
        errors = self.findings("Tap to open", {"de": "Öffnen"})
        self.assertIn("says tap on a Mac", errors)
        self.assertIn("[en]", errors["says tap on a Mac"][0])

    def test_a_language_without_a_mac_wording_must_not_name_a_touch(self):
        english = L.ByDevice(mac="Click to open", other="Tap to open")
        errors = self.findings("Tap to open", {"en": english, "de": "Zum Öffnen tippen"})
        self.assertIn("says tap on a Mac", errors)
        self.assertIn("[de]", errors["says tap on a Mac"][0])
        # Russian "Нажмите" is right for a finger and for a mouse.
        self.assertEqual(self.findings("Tap to open", {"en": english, "ru": "Нажмите, чтобы открыть"}), {})

    def test_the_widgets_and_the_share_extension_are_not_on_a_mac(self):
        self.assertEqual(self.findings("Tap to open", {"de": "Zum Öffnen tippen"}, cid="widgets"), {})

    def test_the_touch_words_of_each_language(self):
        def touch(lang, text):
            return l10n_check.touch_word(text, lang, self.RULES) is not None
        for lang, text in [("en", "Tap Try Again"), ("en", "Double-tap to edit"), ("de", "Tippe auf „Senden“"),
                           ("de", "Zum Sprechen tippen"), ("de", "Doppeltippen zum Bearbeiten"), ("fr", "Touchez pour parler"),
                           ("es", "Toca Reintentar"), ("es", "Toca dos veces"), ("it", "Tocca per parlare"),
                           ("pt-BR", "Toque em Tentar novamente"), ("ru", "Коснитесь дважды"), ("uk", "Торкніться двічі"),
                           ("el", "Άγγιξε τον κύκλο"), ("ja", "タップして話す"), ("ko", "탭하여 말하기"),
                           ("zh-Hans", "轻点重试"), ("zh-HK", "點一下配對"), ("zh-Hant", "點一下再試一次"),
                           ("zh-Hant", "點兩下即可編輯")]:
            self.assertTrue(touch(lang, text), f"{lang}: {text}")
        for lang, text in [("en", "Click Try Again"), ("de", "Tippe eine Frage zum Ausprobieren"), ("de", "Klicke auf „Senden“"),
                           ("fr", "Appuyez sur la touche Entrée"), ("es", "El archivo original no se toca"),
                           ("it", "Tocco da laureato"), ("pt-BR", "quando o toque está desligado"), ("ru", "Нажмите «Повторить»"),
                           ("uk", "Натисніть «Повторити»"), ("el", "Πάτησε για ομιλία"), ("ja", "クリックして話す"),
                           ("ko", "‘계속’을 눌러 이어가세요"), ("ko", "탭 막대"), ("zh-Hans", "点按重试"), ("zh-HK", "撳一下再試"), ("zh-Hant", "按一下再試一次"),
                           ("zh-Hant", "選擇「再試一次」")]:
            self.assertFalse(touch(lang, text), f"{lang}: {text}")


class TraditionalChineseTests(CheckTests):
    """zh-Hant is written Mandarin with Taiwan's words: what is right in
    zh-HK (written Cantonese) or in zh-Hans (the mainland's terms) is a
    mistake there, and the check has to say so."""

    def hits(self, text: str, english: str = "") -> list[str]:
        return [found for _, found in L.banned_hits(text, "zh-Hant", self.RULES, english)]

    def test_cantonese_words_are_refused(self):
        for text in ["喺呢部裝置上", "儲存唔到", "你嘅資料", "刪除咗", "而家開始", "佢開發咗 App", "呢個係你寫嘅內容"]:
            self.assertTrue(self.hits(text), text)
        # 係 inside a Mandarin word is not the Cantonese "is".
        for text in ["這和設定沒有關係", "係數是多少", "聯絡我們"]:
            self.assertEqual(self.hits(text), [], text)

    def test_mainland_and_hong_kong_terms_are_refused_with_taiwans_word(self):
        for text, word in [("軟件更新", "軟件"), ("檢查網絡連線", "網絡"), ("默認模型", "默認"), ("打開設置", "設置"),
                           ("用戶名稱", "用戶"), ("關閉屏幕", "屏幕"), ("圖片質量", "質量"), ("傳送信息", "信息"),
                           ("播放視頻", "視頻"), ("不收集數據", "數據"), ("語音識別", "語音識別"), ("在線查詢", "在線"),
                           ("相片質素", "質素"), ("互聯網", "互聯網"), ("添加模型", "添加"), ("免提模式", "免提")]:
            self.assertIn(word, self.hits(text), text)
            why = next(why for why, found in L.banned_hits(text, "zh-Hant", self.RULES) if found == word)
            self.assertIn("Taiwan says", why)
        # Taiwan's own words, and the two look-alikes that are right.
        for text in ["軟體更新", "檢查網路連線", "預設模型", "打開設定", "使用者名稱", "圖片品質", "傳送訊息", "語音辨識",
                     "會使用行動數據", "在線上查詢", "識別碼", "不收集資料", "支援 30 多種語言"]:
            self.assertEqual(self.hits(text), [], text)

    def test_the_same_words_are_fine_where_they_belong(self):
        self.assertEqual([f for _, f in L.banned_hits("喺呢部裝置上", "zh-HK", self.RULES)], [])
        self.assertEqual([f for _, f in L.banned_hits("软件更新", "zh-Hans", self.RULES)], [])

    def test_punctuation_is_full_width_and_quotes_are_corner_brackets(self):
        for text in ["好的,謝謝", "問題:答案", "版本 1.0 (測試版)", '他說"好"', "正在載入...", "請稍候(約 1 分鐘)"]:
            self.assertTrue(self.hits(text), text)
        for text in ["版本 %1$@（%2$@）", "%@ token/秒", "Wi-Fi 快的話約需 %1$@，連線慢的話最多 %2$@。", "打開「設定」App",
                     "正在載入…", "100% 在裝置上", "Qwen3.5 2B（4-bit）。"]:
            self.assertEqual(self.hits(text), [], text)
        self.assertIn("您", self.hits("請您稍候"))

    def test_simplified_characters_are_found_in_both_traditional_languages(self):
        for lang in ("zh-Hant", "zh-HK"):
            errors = self.findings("Open the settings", {lang: "打开设置"})
            self.assertIn("wrong script", errors, lang)
        self.assertIsNone(L.SIMPLIFIED.search("打開設定，檢查系統的網路連線與螢幕顯示。台北、公里、面板、划算"))

    def test_a_file_is_not_a_document_and_data_is_not_shuju(self):
        errors = self.findings("Add PDF or text files", {"zh-Hant": "加入 PDF 或文字文件"})
        self.assertIn("glossary rules", errors)
        self.assertIn("檔案", errors["glossary rules"][0])
        self.assertEqual(self.findings("Add PDF or text files", {"zh-Hant": "加入 PDF 或文字檔"}), {})
        self.assertEqual(self.findings("No data is arriving", {"zh-Hant": "沒有資料傳入"}), {})
        self.assertIn("glossary rules", self.findings("No data is arriving", {"zh-Hant": "沒有東西傳入"}))
        self.assertEqual(self.findings("This large download will use mobile data", {"zh-Hant": "這次下載會使用行動數據"}), {})

    def test_the_whole_entry_is_checked_like_any_language(self):
        errors = self.findings("Open the settings", {"zh-Hant": "喺設定入面打開"})
        self.assertIn("glossary rules", errors)
        self.assertIn("[zh-Hant]", errors["glossary rules"][0])
        self.assertEqual(self.findings("Open the settings", {"zh-Hant": "打開設定"}), {})


class AdditionsTests(Sandbox):
    """One engineer owns a language, the others deliver the rest (4.0.1:
    zh-Hant came in an additions file)."""

    def twelve(self, text: str) -> dict:
        return {lang: f"{text} [{lang}]" for lang in L.LANGS if lang != "zh-Hant"}

    def merge(self, *args):
        out = io.StringIO()
        with redirect_stdout(out):
            status = l10n_merge.main(list(args))
        return status, out.getvalue()

    def test_a_file_without_the_new_language_says_which_one_is_missing(self):
        self.pending("feat-a.json", {"Zebra crossing ahead": self.twelve("Zebra")})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("no translation for zh-Hant", out)

    def test_an_additions_file_completes_it(self):
        self.pending("feat-a.json", {"Zebra crossing ahead": self.twelve("Zebra")})
        self.pending("fix-taiwan.additions.json", {"Zebra crossing ahead": {"zh-Hant": "前方有斑馬線"}})
        status, out = self.merge()
        self.assertEqual(status, 0, out)
        self.assertEqual(self.value("app", "Zebra crossing ahead", "zh-Hant"), ("前方有斑馬線", "translated"))
        self.assertEqual(self.value("app", "Zebra crossing ahead", "de"), ("Zebra [de]", "translated"))
        self.assertFalse((L.PENDING_DIR / "fix-taiwan.additions.json").exists())

    def test_an_addition_to_a_key_nobody_has_is_a_mistake_in_the_file(self):
        self.pending("fix-taiwan.additions.json", {"Zebra nobody translated": {"zh-Hant": "斑馬"}})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("is in no translations file", out)

    def test_an_addition_never_replaces_what_the_catalog_has(self):
        old, _ = self.value("app", "Cancel", "zh-Hant")
        self.pending("fix-taiwan.additions.json", {"Cancel": {"zh-Hant": "不要"}})
        status, out = self.merge()
        self.assertEqual(status, 1)
        self.assertIn("CONFLICT app [zh-Hant]", out)
        self.assertEqual(self.value("app", "Cancel", "zh-Hant")[0], old)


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

    def test_a_literal_that_is_never_looked_up_does_not_keep_a_key_alive(self):
        source = '''
        static let log = Logger(subsystem: "com.example", category: "Conversations")
        Button { } label: { Text(verbatim: "Delete everything") }
        let title = "General"
        Image(systemName: "Add")
        '''
        kept = [lit.text for lit in L.scan_source(source) if not L.never_looked_up(lit)]
        self.assertEqual(kept, ["General"])

    def test_an_interpolation_matches_either_type(self):
        lit = next(l for l in L.scan_source('Text("Used \\(count) memories")'))
        self.assertTrue(lit.matches("Used %lld memories"))
        self.assertTrue(lit.matches("Used %@ memories"))
        self.assertFalse(lit.matches("Used memories"))


if __name__ == "__main__":
    unittest.main(verbosity=1)
