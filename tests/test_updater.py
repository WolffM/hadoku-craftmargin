"""Unit tests for tools/update_prices.py: what it reads from the game folder and
what it writes for the addon. Network answers are canned here; the real API path
is covered by running the updater and tests/test_real_data.lua on its output."""

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("update_prices", ROOT / "tools" / "update_prices.py")
update_prices = importlib.util.module_from_spec(spec)
spec.loader.exec_module(update_prices)

NOW = 1_800_000_000

SAVED_VARIABLES = f"""
CraftMarginDB = {{
["houses"] = {{
["us-rppvp-alliance"] = {NOW - 60},
["us-rppvp-neutral"] = {NOW - 40 * 24 * 3600},
["eu-pve-horde"] = {NOW - 3600},
}},
["options"] = {{
["auctionHouse"] = "auto",
}},
}}
"""


class WantedHouses(unittest.TestCase):
    def test_reads_recent_houses_from_saved_variables(self):
        with tempfile.TemporaryDirectory() as folder:
            saved = Path(folder) / "WTF" / "Account" / "SOMEONE" / "SavedVariables"
            saved.mkdir(parents=True)
            (saved / "CraftMargin.lua").write_text(SAVED_VARIABLES)
            wanted = update_prices.wanted_houses(Path(folder), NOW)
        # A house brings the Blackwater house of its realms along. The neutral house itself
        # was last used 40 days ago, so it would no longer be fetched on its own account.
        self.assertEqual(wanted, {"us-rppvp-alliance", "us-rppvp-neutral", "eu-pve-horde", "eu-pve-neutral"})

    def test_no_saved_variables_means_no_recorded_houses(self):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "WTF" / "Account").mkdir(parents=True)
            self.assertEqual(update_prices.wanted_houses(Path(folder), NOW), set())

    def test_region_comes_from_the_portal_setting(self):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "WTF").mkdir()
            (Path(folder) / "WTF" / "Config.wtf").write_text('SET textLocale "enUS"\nSET portal "EU"\n')
            self.assertEqual(update_prices.detect_region(Path(folder)), "eu")
            self.assertEqual(update_prices.detect_region(Path(folder) / "missing"), "us")


class Schedule(unittest.TestCase):
    def test_next_scan_is_due_an_hour_after_the_last_read(self):
        # Published on the hour, read by Umbral Market 23 minutes later.
        house = {"ts": NOW, "scanned": NOW + 23 * 60}
        self.assertEqual(update_prices.next_scan_due(house), NOW + 82 * 60)
        self.assertEqual(update_prices.next_scan_due({"ts": NOW, "scanned": None}), NOW + 59 * 60)


class SourcesFile(unittest.TestCase):
    def test_prebuilt_sources_are_copied_next_to_the_prices(self):
        built = (ROOT / "tools" / "recipe_sources.lua").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory() as out:
            target = Path(out) / "Data" / "Sources.lua"
            update_prices.install_sources(target.parent)
            self.assertEqual(target.read_text(encoding="utf-8"), built)
            target.write_text("stale", encoding="utf-8")
            update_prices.install_sources(target.parent)
            self.assertEqual(target.read_text(encoding="utf-8"), built)
        self.assertIn("CraftMargin_Sources = {", built)


class Rendering(unittest.TestCase):
    def test_strings_are_escaped_for_lua(self):
        self.assertEqual(update_prices.lua_string('Bob\'s "Best" \\ Brew'), '"Bob\'s \\"Best\\" \\\\ Brew"')

    def test_numbers_are_compact(self):
        self.assertEqual(update_prices.compact(None), "")
        self.assertEqual(update_prices.compact(120), "120")
        self.assertEqual(update_prices.compact(196.236), "196.24")
        self.assertEqual(update_prices.compact(5.0), "5")

    def test_house_keeps_every_item_but_variants(self):
        answer = {
            "ts": 100, "scanned": 101, "house": 123,
            "fields": ["id", "bkey", "sfx", "name", "q", "cls", "sub", "minp", "mkt", "med", "qty",
                       "sold_per_day", "sale_rate"],
            "rows": [
                [10, "", "", "Herb", 1, 7, 9, 180, 200, 220, 50, 30.004, 0.5],
                [10, "b1", "of the Bear", "Herb of the Bear", 2, 7, 9, 1, 1, 1, 1, 1, 1],  # a variant
                [11, "", "", "Sword", 3, 2, 7, 5, 5, 5, 5, 5, 1],
                [12, "", "", "Potion", 1, 0, 1, None, 900, None, 0, None, None],
            ],
        }
        update_prices.get_json = lambda url: answer
        meta = {}
        house = update_prices.fetch_house("us", "E", "alliance", meta)
        self.assertEqual(house["rows"], [[10, 200, 180, 220, 50, 30.004, 0.5], [11, 5, 5, 5, 5, 5, 1],
                                         [12, 900, None, None, 0, None, None]])
        self.assertEqual(meta, {"10": ["Herb", 1, 7, 9], "11": ["Sword", 3, 2, 7], "12": ["Potion", 1, 0, 1]})
        self.assertEqual(update_prices.house_items({"a": house, "b": {"rows": []}}), {10, 11, 12})

        # Not watched yet: a faction's house shows TSM's regional figure, Blackwater its share.
        house["scale"] = 1
        self.assertEqual(update_prices.house_data(house, {}), "10:200:180:220:50:30;11:5:5:5:5:5;12:900:::0:")
        house["scale"] = 0.1
        self.assertEqual(update_prices.house_data(house, {}), "10:200:180:220:50:3;11:5:5:5:5:0.5;12:900:::0:")

    def test_blackwater_is_scaled_to_its_size(self):
        listings = {"alliance": 50000, "horde": 70000, "neutral": 3000}
        self.assertEqual(update_prices.regional_scale(listings, "alliance"), 1)
        self.assertEqual(update_prices.regional_scale(listings, "neutral"), 0.05)
        self.assertEqual(update_prices.regional_scale({"alliance": 0, "horde": 0, "neutral": 0}, "neutral"), 1)

    def test_units_leaving_between_publishes_are_counted(self):
        hour, day = 3600, 86400
        start = 100 * day
        record = update_prices.track_sales({}, start, {"10": 50, "11": 5})
        self.assertEqual(update_prices.watched(record), (0, {}))  # one publish says nothing yet

        # An hour on: 20 of item 10 left, item 11 is gone, item 12 is new.
        record = update_prices.track_sales(record, start + hour, {"10": 30, "12": 4})
        self.assertEqual(update_prices.watched(record), (1, {"10": 20, "11": 5}))
        # More listed than before is not a sale; the same publish again changes nothing.
        record = update_prices.track_sales(record, start + 2 * hour, {"10": 90, "12": 4})
        record = update_prices.track_sales(record, start + 2 * hour, {"10": 1})
        self.assertEqual(update_prices.watched(record), (2, {"10": 20, "11": 5}))
        # After a gap the publishes cannot be compared.
        record = update_prices.track_sales(record, start + 5 * hour, {"10": 10, "12": 4})
        self.assertEqual(update_prices.watched(record), (2, {"10": 20, "11": 5}))
        record = update_prices.track_sales(record, start + 6 * hour, {"10": 4, "12": 4})
        self.assertEqual(update_prices.watched(record), (3, {"10": 26, "11": 5}))

        # A week later the old hours have dropped out.
        later = start + (update_prices.SALES_WINDOW_DAYS + 1) * day
        record = update_prices.track_sales(record, later, {"10": 4})
        record = update_prices.track_sales(record, later + hour, {"10": 1})
        self.assertEqual(update_prices.watched(record), (1, {"10": 3}))

    def test_sold_per_day_moves_from_the_regional_figure_to_the_count(self):
        sold = update_prices.sold_per_day
        self.assertEqual(sold(0, 0, 100, 0.5, 1), 100)       # nothing watched: the regional figure
        self.assertEqual(sold(0, 0, 100, 0.5, 0.06), 6)      # cut to Blackwater's size
        # A day watched, 300 units left, half of auctions sell: 150 a day, averaged with the 100.
        self.assertEqual(sold(300, 24, 100, 0.5, 1), 125)
        # A week watched: the count weighs seven times the regional figure.
        self.assertEqual(sold(2100, 168, 100, 0.5, 1), (1050 + 100) / 8)
        self.assertEqual(sold(0, 168, 100, 0.5, 1), 12.5)    # nothing left in a week
        self.assertIsNone(sold(5, 24, None, None, 1))        # an item TSM knows nothing about

    def test_prices_file_says_how_long_each_house_was_watched(self):
        house = {"region": "us", "ruleset": "rppvp", "label": "Roleplay PvP", "faction": "alliance",
                 "house": 123, "ts": 7200, "scanned": 7300, "fetched": 7400, "scale": 1,
                 "rows": [[10, 200, 180, 220, 50, 100, 0.5]]}
        sales = {"us-rppvp-alliance": {"ts": 7200, "qty": {"10": 50},
                                       "days": {"0": {"hours": 24, "left": {"10": 300}}}}}
        text = update_prices.render_prices({"us-rppvp-alliance": house}, sales, 7500)
        self.assertIn("n = 1, watched = 24,", text)
        self.assertIn('data = "10:200:180:220:50:125"', text)
        self.assertIn("watched = 0,", update_prices.render_prices({"us-rppvp-alliance": house}, {}, 7500))

    def test_recipes_file_lists_products_reagents_and_items(self):
        recipes = {
            "professions": {"alchemy": "Alchemy"},
            "recipes": [{
                "name": "Potion", "profession": "alchemy", "product": 12, "qty": 1,
                "reagents": [[10, 2]], "spell": 77, "skill": None, "yellow": 60, "grey": 90, "taught_by": [],
            }],
        }
        text = update_prices.render_recipes(recipes, {"10": ["Herb", 1, 7, 9]}, {10, 12}, NOW)
        self.assertIn('{"Potion","alchemy",12,1,{{10,2}},77,nil,60,90,nil},', text)
        self.assertIn('[10]={"Herb",1,7,9},', text)
        self.assertIn("Data by Umbral Market", text)

        recipes["recipes"][0].update(skill=50, taught_by=[900, 901])
        text = update_prices.render_recipes(recipes, {}, {10, 12}, NOW)
        self.assertIn('{"Potion","alchemy",12,1,{{10,2}},77,50,60,90,{900,901}},', text)
        # The items that teach a recipe are priced too, so the updater keeps them.
        self.assertEqual(update_prices.recipe_items(recipes["recipes"]), {10, 12, 900, 901})


if __name__ == "__main__":
    sys.exit(unittest.main())
