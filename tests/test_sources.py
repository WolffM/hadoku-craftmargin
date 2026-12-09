"""Tests for tools/build_sources.py and tools/att_extract.lua: a cut-down AllTheThings
database goes through the real extractor under Lua 5.1, and what comes out is checked."""

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
spec = importlib.util.spec_from_file_location("build_sources", ROOT / "tools" / "build_sources.py")
build_sources = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build_sources)

NAMES = {
    "zone": {1433: "Redridge Mountains"},
    "map": {},
    "journal": {231: "Gnomeregan"},
    "faction": {2586: "Azeroth Commerce Authority"},
    "currency": {3402: "Merchant's Favor"},
}
WANTED = {250386, 5000, 13494, 728, 14639, 14640, 2406, 7000, 123456}


class Sources(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        lua = build_sources.find_lua()
        assert lua, "no Lua 5.1: tests/run_tests.sh builds one"
        with tempfile.TemporaryDirectory() as work:
            found, cls.learned = build_sources.extract(lua, ROOT / "tests" / "fixture" / "att", WANTED, Path(work))
        cls.items = build_sources.sources_by_item(found, NAMES)

    def test_only_wanted_items_with_a_source_are_kept(self):
        # 999999 is not wanted, 123456 is not in the database, 7000 was removed from the game.
        self.assertEqual(set(self.items), {250386, 5000, 13494, 728, 14639, 14640, 2406})

    def test_vendor_with_currency_and_reputation(self):
        self.assertEqual(self.items[250386], [{
            "how": "vendor", "npcs": [256729], "side": "A", "place": "Redridge Mountains",
            "cost": [["c", 3402, "Merchant's Favor", 180]],
            "rep": [2586, "Azeroth Commerce Authority", 6],
        }])

    def test_vendor_with_limited_stock(self):
        self.assertEqual(self.items[5000], [
            {"how": "vendor", "npcs": [340], "place": "Redridge Mountains", "limited": True}])

    def test_zone_drop_names_at_most_three_creatures(self):
        self.assertEqual(self.items[13494], [
            {"how": "drop", "npcs": [9262, 9264, 9265], "place": "Redridge Mountains"}])

    def test_quest_reward(self):
        self.assertEqual(self.items[728], [
            {"how": "quest", "quest": 38, "npcs": [235], "side": "A", "place": "Redridge Mountains"}])

    def test_dungeon_object_and_boss(self):
        self.assertEqual(self.items[14639], [
            {"how": "object", "name": "Matrix Punchograph", "place": "Gnomeregan", "cost": [["i", 9280, 1]]}])
        self.assertEqual(self.items[14640], [{"how": "drop", "npcs": [7800], "place": "Gnomeregan"}])

    def test_world_drop(self):
        self.assertEqual(self.items[2406], [{"how": "world"}])

    def test_learn_levels_by_spell(self):
        # 1250799 is taught by an item and still listed; 2330 is listed twice; 2331 has no level.
        self.assertEqual(self.learned, {1250799: 275, 2330: 55})

    def test_stations_by_spell(self):
        # Shadow Oil (3449) is made at the Fermenter, Copper Chain Belt (2661) at an Anvil;
        # 9999 is not a recipe's spell, and 2330 needs no station.
        requirements = [{"SpellID": "3449", "RequiresSpellFocus": "1001"}, {"SpellID": "2661", "RequiresSpellFocus": "1"},
                        {"SpellID": "9999", "RequiresSpellFocus": "1"}, {"SpellID": "2330", "RequiresSpellFocus": "0"}]
        focus = [{"ID": "1", "Name_lang": "Anvil"}, {"ID": "1001", "Name_lang": "Fermenter"}]
        self.assertEqual(build_sources.stations_of(requirements, focus, {3449, 2661, 2330}),
                         {3449: "Fermenter", 2661: "Anvil"})

    def test_cooldowns_by_spell(self):
        # Iron to Gold (11479): an hour. Arcanite (17187): its category's 47 hours. 2330 has
        # none, and 9999 is not a recipe's spell.
        rows = [{"SpellID": "11479", "RecoveryTime": "3600000", "CategoryRecoveryTime": "0"},
                {"SpellID": "17187", "RecoveryTime": "0", "CategoryRecoveryTime": "169200000"},
                {"SpellID": "2330", "RecoveryTime": "0", "CategoryRecoveryTime": "0"},
                {"SpellID": "9999", "RecoveryTime": "3600000", "CategoryRecoveryTime": "0"}]
        self.assertEqual(build_sources.cooldowns_of(rows, {11479, 17187, 2330}), {11479: 3600, 17187: 169200})

    def test_file_for_the_addon(self):
        text = build_sources.render(self.items, {2330: 55}, "abc123",
                                    {"forever": "1.60.1.1", "retail": "12.0.0.1"}, 1_800_000_000, {3449: "Fermenter"},
                                    {11479: 3600})
        self.assertIn("learnAt = {\n  [2330]=55,\n},", text)
        self.assertIn('stations = {\n  [3449]="Fermenter",\n},', text)
        self.assertIn("cooldowns = {\n  [11479]=3600,\n},", text)
        self.assertIn('[250386]={{how="vendor",npcs={256729},side="A",place="Redridge Mountains",'
                      'cost={{"c",3402,"Merchant\'s Favor",180}},rep={2586,"Azeroth Commerce Authority",6}}},', text)
        self.assertIn('[5000]={{how="vendor",npcs={340},place="Redridge Mountains",limited=true}},', text)
        self.assertIn("AllTheThings", text)
        self.assertIn("MIT License", text)
        self.assertIn("commit abc123", text)


if __name__ == "__main__":
    unittest.main()
