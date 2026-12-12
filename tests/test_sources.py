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
            found, cls.learned, cls.quests = build_sources.extract(lua, ROOT / "tests" / "fixture" / "att", WANTED, Path(work))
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

    def test_starters_by_spell(self):
        # Linen Bandage (3275) comes with First Aid; Minor Healing Potion (2330) is learnt
        # (AcquireMethod 0), and 9999, though it comes with a profession, is no trainer recipe.
        rows = [{"Spell": "3275", "AcquireMethod": "1", "MinSkillLineRank": "1"},
                {"Spell": "2330", "AcquireMethod": "0", "MinSkillLineRank": "1"},
                {"Spell": "9999", "AcquireMethod": "1", "MinSkillLineRank": "1"}]
        self.assertEqual(build_sources.starters_of(rows, {3275, 2330}), {3275: 1})
        text = build_sources.render(self.items, {}, "abc123", {"forever": "1.60.1.1", "retail": "12.0.0.1"},
                                    1_800_000_000, starters={3275: 1})
        self.assertIn("starters = {\n  [3275]=1,\n},", text)

    def test_cooldowns_by_spell(self):
        # Iron to Gold (11479): an hour. Arcanite (17187): its category's 47 hours. 2330 has
        # none, and 9999 is not a recipe's spell.
        rows = [{"SpellID": "11479", "RecoveryTime": "3600000", "CategoryRecoveryTime": "0"},
                {"SpellID": "17187", "RecoveryTime": "0", "CategoryRecoveryTime": "169200000"},
                {"SpellID": "2330", "RecoveryTime": "0", "CategoryRecoveryTime": "0"},
                {"SpellID": "9999", "RecoveryTime": "3600000", "CategoryRecoveryTime": "0"}]
        self.assertEqual(build_sources.cooldowns_of(rows, {11479, 17187, 2330}), {11479: 3600, 17187: 169200})

    def test_writs(self):
        # Three writs start quests: one Lesser Mana Potion (Journeyman), one Gift of Arthas
        # (Artisan, level 35), 200 Crafted Solid Shot (Expert, level 20). Item 5555 starts a
        # quest too, but it is no writ.
        names = {264013: "Craftsman's Writ: Lesser Mana Potion", 264120: "Craftsman's Writ: Gift of Arthas",
                 264037: "Craftsman's Writ: Crafted Solid Shot", 5555: "A Torn Page"}
        writs = build_sources.writs_of(self.quests, names, NAMES["zone"])
        self.assertEqual(writs, {
            264013: {"item": 3385, "count": 1, "quest": 94213, "npc": 257315, "place": "Redridge Mountains",
                     "tier": "Journeyman"},
            264120: {"item": 9088, "count": 1, "quest": 94320, "npc": 11706, "place": "Redridge Mountains",
                     "tier": "Artisan"},
            264037: {"item": 15997, "count": 200, "quest": 94237, "npc": 262001, "tier": "Expert"},
        })

    def test_crates(self):
        # Crate 500 holds herbs; its Stock Crate spell 7000 lists 20 and 10. Crate 501 holds
        # bars, by spell 7001. Effect 6 is no fill count.
        names = {500: "Waylaid Crate: Apprentice Herbs", 501: "Waylaid Crate: Expert Ingots", 2447: "Peacebloom",
                 785: "Mageroyal", 3860: "Mithril Bar"}
        links = [{"ItemID": "500", "ItemEffectID": "1"}, {"ItemID": "501", "ItemEffectID": "2"}]
        effects = [{"ID": "1", "SpellID": "7000"}, {"ID": "2", "SpellID": "7001"}]
        spell_effects = [
            {"SpellID": "7000", "Effect": "359", "EffectIndex": "0", "EffectBasePointsF": "0"},
            {"SpellID": "7000", "Effect": "3", "EffectIndex": "3", "EffectBasePointsF": "10"},
            {"SpellID": "7000", "Effect": "3", "EffectIndex": "2", "EffectBasePointsF": "20.0"},
            {"SpellID": "7001", "Effect": "3", "EffectIndex": "2", "EffectBasePointsF": "20"},
            {"SpellID": "7001", "Effect": "6", "EffectIndex": "3", "EffectBasePointsF": "5"},
        ]
        fills = {"_about": "notes", "Waylaid Crate: Apprentice Herbs": [["Peacebloom", 20], ["Mageroyal", 10]],
                 "Waylaid Crate: Expert Ingots": [["Mithril Bar", 20]]}
        self.assertEqual(build_sources.crates_of(fills, names, links, effects, spell_effects), {
            500: {"tier": "Apprentice", "gathered": True, "fills": [[2447, 20], [785, 10]]},
            501: {"tier": "Expert", "gathered": False, "fills": [[3860, 20]]},
        })
        # A list the game disagrees with is out of date.
        fills["Waylaid Crate: Expert Ingots"] = [["Mithril Bar", 15]]
        with self.assertRaisesRegex(ValueError, r"Expert Ingots: the game's Stock Crate counts are \[20\]"):
            build_sources.crates_of(fills, names, links, effects, spell_effects)

    def test_gear_that_cannot_be_disenchanted(self):
        loot = [{"Class": str(kind), "Quality": str(quality), "MinLevel": str(low), "MaxLevel": str(high)}
                for kind, quality, low, high in sorted(build_sources.BRACKETS)]
        items = [{"ID": "1", "ClassID": "4"}, {"ID": "2", "ClassID": "2"}, {"ID": "3", "ClassID": "4"},
                 {"ID": "4", "ClassID": "15"}, {"ID": "5", "ClassID": "4"}]
        sparse = [
            {"ID": "1", "OverallQualityID": "2", "Flags_0": str(0x8000 | 1)},  # flagged gear
            {"ID": "2", "OverallQualityID": "4", "Flags_0": str(0x8000)},      # a flagged epic weapon
            {"ID": "3", "OverallQualityID": "2", "Flags_0": "1"},              # not flagged
            {"ID": "4", "OverallQualityID": "2", "Flags_0": str(0x8000)},      # not gear
            {"ID": "5", "OverallQualityID": "1", "Flags_0": str(0x8000)},      # common
        ]
        self.assertEqual(build_sources.no_disenchant_of(items, sparse, loot), [1, 2])
        # Brackets the addon's table was not written for stop the build.
        loot.append({"Class": "4", "Quality": "2", "MinLevel": "100", "MaxLevel": "110"})
        with self.assertRaisesRegex(ValueError, r"ItemDisenchantLoot changed: new \[\(4, 2, 100, 110\)\]"):
            build_sources.no_disenchant_of(items, sparse, loot)
        text = build_sources.render(self.items, {}, "abc123", {"forever": "1.60.1.1", "retail": "12.0.0.1"},
                                    1_800_000_000, no_disenchant=[1, 2])
        self.assertIn("noDisenchant = {\n  [1]=true,[2]=true,\n},", text)

    def test_file_for_the_addon(self):
        text = build_sources.render(self.items, {2330: 55}, "abc123",
                                    {"forever": "1.60.1.1", "retail": "12.0.0.1"}, 1_800_000_000, {3449: "Fermenter"},
                                    {11479: 3600}, {264013: {"item": 3385, "count": 1, "tier": "Journeyman"}})
        self.assertIn("learnAt = {\n  [2330]=55,\n},", text)
        self.assertIn('stations = {\n  [3449]="Fermenter",\n},', text)
        self.assertIn("cooldowns = {\n  [11479]=3600,\n},", text)
        self.assertIn('writs = {\n  [264013]={item=3385,count=1,tier="Journeyman"},\n},', text)
        self.assertIn('[250386]={{how="vendor",npcs={256729},side="A",place="Redridge Mountains",'
                      'cost={{"c",3402,"Merchant\'s Favor",180}},rep={2586,"Azeroth Commerce Authority",6}}},', text)
        self.assertIn('[5000]={{how="vendor",npcs={340},place="Redridge Mountains",limited=true}},', text)
        self.assertIn("AllTheThings", text)
        self.assertIn("MIT License", text)
        self.assertIn("commit abc123", text)


if __name__ == "__main__":
    unittest.main()
