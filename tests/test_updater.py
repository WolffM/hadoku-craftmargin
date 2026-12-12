"""Unit tests for tools/update_prices.py: what it reads from the game folder and
what it writes for the addon. Network answers are canned here; the real API path
is covered by running the updater and tests/test_real_data.lua on its output."""

import contextlib
import importlib.util
import io
import sys
import tempfile
import threading
import unittest
import urllib.error
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("update_prices", ROOT / "tools" / "update_prices.py")
update_prices = importlib.util.module_from_spec(spec)
spec.loader.exec_module(update_prices)

NOW = 1_800_000_000

SAVED_VARIABLES = f"""
TradewindsDB = {{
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
            (saved / "Tradewinds.lua").write_text(SAVED_VARIABLES)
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


class Fetching(unittest.TestCase):
    """Against a real HTTP server on this machine that answers with the given statuses in turn."""

    def serve(self, statuses):
        answers = list(statuses)

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                body = b'{"ok": true}'
                self.send_response(answers.pop(0))
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        server = HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        pauses = update_prices.RETRY_PAUSES
        update_prices.RETRY_PAUSES = (0, 0)
        self.addCleanup(setattr, update_prices, "RETRY_PAUSES", pauses)
        return f"http://127.0.0.1:{server.server_port}/items", answers

    def test_a_gateway_error_is_asked_again(self):
        url, answers = self.serve([502, 200])
        said = io.StringIO()
        with contextlib.redirect_stderr(said):
            self.assertEqual(update_prices.get_json(url), {"ok": True})
        self.assertEqual(answers, [])
        self.assertIn("502 Bad Gateway, asking again", said.getvalue())

    def test_a_gateway_error_is_given_up_on_after_three_asks(self):
        url, answers = self.serve([503, 503, 503, 200])
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(urllib.error.HTTPError) as caught:
            update_prices.get_json(url)
        caught.exception.close()
        self.assertEqual(caught.exception.code, 503)
        self.assertEqual(answers, [200])

    def test_other_errors_are_not_asked_again(self):
        url, answers = self.serve([404, 200])
        with self.assertRaises(urllib.error.HTTPError) as caught:
            update_prices.get_json(url)
        caught.exception.close()
        self.assertEqual(caught.exception.code, 404)
        self.assertEqual(answers, [200])


class Schedule(unittest.TestCase):
    def test_next_scan_is_due_an_hour_after_the_last_read(self):
        # Published on the hour, read by Umbral Market 23 minutes later.
        house = {"ts": NOW, "scanned": NOW + 23 * 60}
        self.assertEqual(update_prices.next_scan_due(house), NOW + 82 * 60)
        self.assertEqual(update_prices.next_scan_due({"ts": NOW, "scanned": None}), NOW + 59 * 60)


class Archive(unittest.TestCase):
    def test_each_publish_is_kept_once_and_old_days_go(self):
        with tempfile.TemporaryDirectory() as folder:
            archive = Path(folder) / "archive"
            # NOW is 2027-01-15 08:00 UTC; an hour later, and ten days before.
            first = {"ts": NOW, "scanned": NOW + 1700, "rows": [[10, "", 120, 100, 110, 40, 3.5, 0.2, 130]]}
            later = {"ts": NOW + 3600, "scanned": NOW + 5300, "rows": [[10, "", 125, 105, 110, 35, 3.5, 0.2, 130]]}
            old = {"ts": NOW - 10 * 86400, "scanned": None, "rows": []}
            for house in (old, first, later):
                update_prices.archive_snapshot(archive, "us-rppvp-alliance", house)
            update_prices.archive_snapshot(archive, "us-rppvp-alliance", {**first, "rows": []})
            self.assertTrue((archive / "us-rppvp-alliance" / "2027-01-15" / "08.json.gz").exists())
            kept = list(update_prices.read_archive(archive, "us-rppvp-alliance"))
            self.assertEqual([snapshot["ts"] for snapshot in kept], [NOW - 10 * 86400, NOW, NOW + 3600],
                             "oldest first, one each")
            self.assertEqual(kept[1]["rows"], first["rows"], "a publish already kept is not written again")
            self.assertEqual(kept[1]["fields"], list(update_prices.HOUSE_FIELDS))
            self.assertEqual(kept[1]["scanned"], NOW + 1700)
            update_prices.prune_archive(archive, NOW, 7)
            self.assertEqual([snapshot["ts"] for snapshot in update_prices.read_archive(archive, "us-rppvp-alliance")],
                             [NOW, NOW + 3600], "days past the kept ones go")
            self.assertEqual(list(archive.glob("*/*/*.tmp")), [], "nothing half written is left")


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
        self.assertIn("Tradewinds_Sources = {", built)


class Rendering(unittest.TestCase):
    def test_strings_are_escaped_for_lua(self):
        self.assertEqual(update_prices.lua_string('Bob\'s "Best" \\ Brew'), '"Bob\'s \\"Best\\" \\\\ Brew"')

    def test_numbers_are_compact(self):
        self.assertEqual(update_prices.compact(None), "")
        self.assertEqual(update_prices.compact(120), "120")
        self.assertEqual(update_prices.compact(196.236), "196.24")
        self.assertEqual(update_prices.compact(5.0), "5")

    def test_weekly_prices(self):
        # Days since 1970: 20402 is Monday 2025-11-10, 20408 the Sunday after, 20409 the next Monday.
        day = 86400
        history = {"fields": ["minp", "mkt", "med", "qty"], "days": [20402 * day, 20404 * day, 20408 * day, 20409 * day],
                   "items": {"10": [[90, 100, 100, 4], [95, 120, 120, 6], [99, 300, 300, 2], [80, 90, 90, 10]],
                             "11": [None, None, None, [5, 0, 5, 1]]}}
        self.assertEqual(update_prices.week_of(20408), 20402)
        self.assertEqual(update_prices.week_of(20409), 20409)
        weekly = update_prices.weekly_prices(history)
        self.assertEqual(weekly, {"10": {20402: [120, 100, 300, 4, 3], 20409: [90, 90, 90, 10, 1]}},
                         "the middle of each week's days, low, high, units on an average day; no price, no week")
        # A later answer: the week it shares replaces the one kept, the older one stays.
        record = update_prices.remember_weeks({}, weekly)
        record = update_prices.remember_weeks(record, {"10": {20409: [95, 90, 100, 8, 3], 20423: [70, 70, 70, 9, 1]}})
        self.assertEqual(record["items"]["10"], {"20402": [120, 100, 300, 4, 3], "20409": [95, 90, 100, 8, 3],
                                                 "20423": [70, 70, 70, 9, 1]})
        self.assertEqual(update_prices.render_weeks(record), "10:20402:120,100,300,4,3|95,90,100,8,3||70,70,70,9,1",
                         "oldest first, a week without a price left empty")
        # Past WEEKS_KEPT weeks the oldest go.
        far = 20402 + 7 * update_prices.WEEKS_KEPT
        self.assertNotIn("20402", update_prices.remember_weeks(record, {"10": {far: [1, 1, 1, 1, 1]}})["items"]["10"])
        self.assertEqual(update_prices.remember_weeks({"v": 0, "items": {"9": {}}}, {})["items"], {},
                         "an old version's weeks are dropped")

    def test_house_keeps_every_item_and_variant(self):
        answer = {
            "ts": 100, "scanned": 101, "house": 123,
            "fields": ["id", "bkey", "sfx", "name", "q", "cls", "sub", "ilvl", "req", "inv", "minp", "mkt", "med",
                       "qty", "sold_per_day", "sale_rate", "avg_sale"],
            "rows": [
                [10, "", "", "Herb", 1, 7, 9, 25, 0, 0, 180, 200, 220, 50, 30.004, 0.5, 150],
                [13, "501", "of the Bear", "Axe", 2, 2, 0, 31, 26, 13, 70, 80, 90, 1, 4, 0.5, 60],
                [13, "502", "of the Boar", "Axe", 2, 2, 0, 31, 26, 13, 75, 85, 95, 2, 4, 0.5, 60],
                [13, "501:77", "of the Bear", "Axe", 2, 2, 0, 31, 26, 13, 1, 1, 1, 1, 1, 1, 1],  # not one bonus list
                [11, "", "", "Sword", 3, 2, 7, 40, 35, 13, 5, 5, 5, 5, 5, 1, 4],
                [12, "", "", "Potion", 1, 0, 1, 15, 5, 0, None, 900, None, 0, None, None, None],
            ],
        }
        update_prices.get_json = lambda url: answer
        meta, suffixes = {}, {}
        house = update_prices.fetch_house("us", "E", "alliance", meta, suffixes)
        self.assertEqual(house["rows"], [
            [10, "", 200, 180, 220, 50, 30.004, 0.5, 150],
            [13, "501", 80, 70, 90, 1, 4, 0.5, 60],
            [13, "502", 85, 75, 95, 2, 4, 0.5, 60],
            [11, "", 5, 5, 5, 5, 5, 1, 4],
            [12, "", 900, None, None, 0, None, None, None],
        ])
        self.assertEqual(meta, {"10": ["Herb", 1, 7, 9, 25, 0, 0], "13": ["Axe", 2, 2, 0, 31, 26, 13],
                                "11": ["Sword", 3, 2, 7, 40, 35, 13], "12": ["Potion", 1, 0, 1, 15, 5, 0]})
        self.assertEqual(suffixes, {"501": "of the Bear", "502": "of the Boar"})
        self.assertEqual(update_prices.house_items({"a": house, "b": {"rows": []}}), {10, 11, 12, 13})
        self.assertEqual([update_prices.row_key(row) for row in house["rows"]], ["10", "13-501", "13-502", "11", "12"])
        # Sales are counted per item: TSM's figures do not tell an item's variants apart.
        self.assertEqual(update_prices.units_listed(house["rows"]), {"10": 50, "13": 3, "11": 5, "12": 0})

        # Not watched yet: a faction's house shows TSM's regional figure, Blackwater its share.
        # A faction's house alone has nothing to compare its variants with, so they stay out.
        house["scale"] = 1
        self.assertEqual(update_prices.house_data("us-pve-alliance", {"us-pve-alliance": house}, {}, {}),
                         ("10:200:180:220:50:30;11:5:5:5:5:5;12:900:::0:", "", ""))
        house["scale"] = 0.1
        self.assertEqual(update_prices.house_data("us-pve-neutral", {"us-pve-neutral": house}, {}, {}),
                         ("10:200:180:220:50:3;11:5:5:5:5:0.5;12:900:::0:",
                          "13-501:80:70:90:1:0.4;13-502:85:75:95:2:0.4", ""))

    def test_a_house_is_given_prices_for_what_only_the_other_lists(self):
        hour = 3600
        now = 500 * hour

        def house(rows):
            return {"ts": now, "scale": 1, "rows": rows}

        # id, bonus list, market value, lowest, median, units, TSM sold per day, sale rate, average sale
        alliance = house([
            [10, "", 200, 180, 220, 50, 30, 0.5, 150],   # in both houses
            [14, "", 400, 390, 410, 2, 8, 0.5, 300],     # Blackwater had it nine hours ago
            [15, "", 500, 490, 510, 1, 6, 0.5, 450],     # Blackwater never had it
            [13, "501", 80, 70, 90, 1, 4, 0.5, 60],      # Blackwater has this variant
            [13, "503", 82, 72, 92, 1, 4, 0.5, 60],      # Blackwater had this one a day ago
            [13, "504", 84, 74, 94, 1, 4, 0.5, 60],      # Blackwater never had this one
        ])
        neutral = house([
            [10, "", 260, 250, 270, 4, 30, 0.5, 150],
            [16, "", 900, 890, 910, 1, 2, 0.5, 700],     # Alliance had it three hours ago
            [17, "", 50, 50, 50, 1, 1, 0.5, 40],         # Alliance never had it
            [18, "", 60, 60, 60, 1, None, None, None],   # nor this, and TSM knows nothing of it
            [13, "501", 120, 110, 130, 1, 4, 0.5, 60],
            [13, "502", 125, 115, 135, 1, 4, 0.5, 60],   # Alliance never had this variant
        ])
        neutral["scale"] = 0.1
        houses = {"us-pve-alliance": alliance, "us-pve-neutral": neutral}
        seen = {
            "us-pve-alliance": {"16": [now - 3 * hour, 800, 790, 810]},
            "us-pve-neutral": {"14": [now - 9 * hour, 600, 590, 610], "13-503": [now - 24 * hour, 140, 130, 150]},
        }

        data, variants, past = update_prices.house_data("us-pve-alliance", houses, {}, seen)
        self.assertEqual(data, "10:200:180:220:50:30;14:400:390:410:2:8;15:500:490:510:1:6")
        self.assertEqual(variants, "13-501:80:70:90:1:4;13-503:82:72:92:1:4")
        # 16 at its last price here; 17 and the variant at TSM's average; 18 has neither.
        self.assertEqual(past, "16:800:790:810:3:2;17:40:40:40::1;13-502:60:60:60::4")

        data, variants, past = update_prices.house_data("us-pve-neutral", houses, {}, seen)
        self.assertEqual(data, "10:260:250:270:4:3;16:900:890:910:1:0.2;17:50:50:50:1:0.1;18:60:60:60:1:")
        self.assertEqual(variants, "13-501:120:110:130:1:0.4;13-502:125:115:135:1:0.4")
        # Blackwater is too small for a regional price to say anything: only what it had.
        self.assertEqual(past, "14:600:590:610:9:0.8;13-503:140:130:150:24:0.4")

        self.assertEqual(update_prices.compared_with("us-pve-neutral", houses), ["us-pve-alliance"])
        self.assertEqual(update_prices.compared_with("us-pve-alliance", houses), ["us-pve-neutral"])
        self.assertEqual(update_prices.compared_with("us-pve-horde", {"us-pvp-neutral": neutral}), [])

    def test_usual_price_is_the_middle_of_two_weeks_of_days(self):
        day = 86400
        today = 200 * day
        days = [today - (20 - index) * day for index in range(21)]  # 20 full days, then today

        def history(values):
            """One item listed at these market values, None for a day without a listing."""
            return {"ts": today + 5 * 3600, "days": days, "fields": ["minp", "mkt", "med", "qty"],
                    "items": {"10": [value and [value - 1, value, value + 1, 3] for value in values]}}

        # Fourteen full days count: a spike to 900 among 30 to 41 in no order, with 36
        # twice in the middle. Today's 5000 and the 1s of the six days before the window
        # do not.
        values = [1] * 6 + [36, 900, 31, 41, 33, 39, 35, 36, 30, 38, 32, 40, 34, 37] + [5000]
        self.assertEqual(update_prices.usual_prices(history(values)), {"10": [36, 14, 0]})
        # Listed on five of the fourteen days is enough: 10, 20, 30, 40, 50.
        values = [1] * 6 + [None] * 9 + [10, 20, 30, 40, 50] + [None]
        self.assertEqual(update_prices.usual_prices(history(values)), {"10": [30, 5, None]})  # too few for a trend
        # Four is not.
        values = [1] * 6 + [None] * 10 + [20, 30, 40, 50] + [7]
        self.assertEqual(update_prices.usual_prices(history(values)), {})

    def test_a_spike_is_a_dear_day_with_the_usual_supply(self):
        day = 86400
        today = 200 * day
        days = [today - (20 - index) * day for index in range(21)]  # 20 full days, then today
        quiet = [[40, 50, 50, 100]] * 20  # 50c with 100 listed: the usual price is 50, 100 listed

        def history(items):
            return {"ts": today + 5 * 3600, "days": days, "fields": ["minp", "mkt", "med", "qty"], "items": items}

        # Item 10: 160 with 40 listed (a spike: at least 150, and 25 is a quarter of 100);
        # 400 with 24 listed (too few: leftovers); 140 with 100 (under three times 50);
        # today's half day at 900 with 80 listed counts too.
        spiky = list(quiet)
        spiky[3], spiky[8], spiky[12] = [150, 160, 170, 40], [390, 400, 410, 24], [130, 140, 150, 100]
        spiky = spiky + [[800, 900, 950, 80]]
        # Item 11 never spikes; item 12 has no usual price (listed on four days). Item 13
        # spikes two days running, to 200 then 300, and is back at 50 the day after.
        lasting = list(quiet) + [[40, 50, 50, 100]]
        lasting[5], lasting[6] = [190, 200, 210, 100], [290, 300, 310, 100]
        items = {"10": spiky, "11": quiet + [[40, 50, 50, 100]], "12": [None] * 16 + [[1, 500, 1, 100]] * 4 + [None],
                 "13": lasting}
        usual = update_prices.usual_prices(history(items))
        self.assertEqual(usual["10"][0], 50)
        self.assertNotIn("12", usual)
        # Of 160 and 900 the lower counts: one wild day of two does not set the price. Item
        # 10's spike of day 3 was gone on day 4; today's has no day after it yet. Item 13's
        # first spike lasted into the second, which was gone the day after.
        spikes = {"10": [100, 2, 160, 900, 1, 1], "13": [100, 2, 200, 300, 2, 1]}
        self.assertEqual(update_prices.spike_prices(history(items), usual), spikes)
        # Kept with the usual prices, and replaced by the next answer's.
        record = update_prices.remember_usual({}, usual, today, update_prices.spike_prices(history(items), usual))
        self.assertEqual(record["spikes"], spikes)
        self.assertEqual(update_prices.remember_usual(record, usual, today + day)["spikes"], {})

    def test_usual_prices_outlast_a_day_without_a_listing(self):
        day = 86400
        start = 300 * day
        record = update_prices.remember_usual({}, {"10": [36, 14, -8], "11": [500, 6, None]}, start)
        self.assertEqual(record, {"v": update_prices.USUAL_VERSION, "fetched": start, "spikes": {},
                                  "items": {"10": [36, 14, -8, 300], "11": [500, 6, None, 300]}})
        # The next answer has no item 11: nobody lists it now. It keeps its usual price.
        record = update_prices.remember_usual(record, {"10": [38, 14, 0]}, start + day)
        self.assertEqual(record["items"], {"10": [38, 14, 0, 301], "11": [500, 6, None, 300]})
        # Until the days it came from have left the window.
        later = start + update_prices.USUAL_WINDOW_DAYS * day
        self.assertEqual(update_prices.remember_usual(record, {}, later)["items"], {"10": [38, 14, 0, 301]})
        # What an older version of the updater kept is not carried on.
        old = {"fetched": start, "items": {"12": [9, 9, 300]}}
        self.assertEqual(update_prices.remember_usual(old, {"10": [38, 14, 0]}, start)["items"], {"10": [38, 14, 0, 300]})

    def test_a_trend_needs_days_that_agree(self):
        trend = update_prices.steady_trend
        days = range(14)
        # A tenth off every day: 0.9 ** 7 is 0.478, so 52% down a week.
        self.assertEqual(trend([(day, 100000 * 0.9 ** day) for day in days]), -52)
        # Two percent up every day: 1.02 ** 7 is 1.149.
        self.assertEqual(trend([(day, 100000 * 1.02 ** day) for day in days]), 15)
        # The same fall seen every other day only: seven days agree just as well, and the
        # pace is still per day of the calendar.
        self.assertEqual(trend([(day, 100000 * 0.9 ** day) for day in days if day % 2 == 0]), -52)
        # One wild day changes neither the verdict nor the pace.
        spiked = [(day, 100000 * 0.9 ** day * (30 if day == 6 else 1)) for day in days]
        self.assertEqual(trend(spiked), -52)
        # Up one day and down the next is no trend, however big the swings.
        self.assertEqual(trend([(day, 100 + 50 * (day % 2)) for day in days]), 0)
        # Asking prices of thousands of gold falling to silver: never all of the price.
        self.assertEqual(trend([(day, 4200200 * 0.3 ** day) for day in days]), -99)
        # Nor is a price that does not move.
        self.assertEqual(trend([(day, 500) for day in days]), 0)
        # Six days are too few to say.
        self.assertIsNone(trend([(day, 100 - day) for day in range(6)]))
        # Fourteen days make 91 pairs. Eight days falling and then six rising above them
        # all is 28 pairs down and 63 up, 35 apart: chance does that too easily. With the
        # first two days swapped it is 27 down and 64 up, 37 apart, which is just enough.
        ranks = [8, 7, 6, 5, 4, 3, 2, 1, 9, 10, 11, 12, 13, 14]
        self.assertEqual(trend([(day, 100 + 10 * rank) for day, rank in enumerate(ranks)]), 0)
        ranks[0], ranks[1] = ranks[1], ranks[0]
        self.assertGreater(trend([(day, 100 + 10 * rank) for day, rank in enumerate(ranks)]), 0)

    def test_history_is_asked_for_a_few_times_a_day(self):
        hour = 3600
        usual = {"us-pve-alliance": {"v": update_prices.USUAL_VERSION, "fetched": NOW - 5 * hour, "items": {}},
                 "us-pvp-alliance": {"fetched": NOW, "items": {}}}  # kept by an older version
        self.assertFalse(update_prices.history_due("us-pve-alliance", usual, NOW))
        self.assertTrue(update_prices.history_due("us-pve-alliance", usual, NOW + hour))
        self.assertTrue(update_prices.history_due("us-pve-horde", usual, NOW))     # never asked for
        self.assertTrue(update_prices.history_due("us-pvp-alliance", usual, NOW))  # asked for again
        self.assertFalse(update_prices.history_due("us-pve-neutral", usual, NOW))  # Blackwater: never

    def test_prices_are_remembered_for_a_week(self):
        day = 86400
        start = 100 * day
        seen = update_prices.remember_prices({}, start, [[10, "", 200, 180, 220, 5, 1, 1, 1],
                                                         [13, "501", 80, 70, 90, 1, 1, 1, 1]])
        self.assertEqual(seen, {"10": [start, 200, 180, 220], "13-501": [start, 80, 70, 90]})
        # Three days on item 10 is listed again, at another price; the variant is not.
        seen = update_prices.remember_prices(seen, start + 3 * day, [[10, "", 300, 280, 320, 5, 1, 1, 1]])
        self.assertEqual(seen, {"10": [start + 3 * day, 300, 280, 320], "13-501": [start, 80, 70, 90]})
        # A week after its last listing the variant is forgotten.
        later = start + update_prices.PRICE_MEMORY_DAYS * day
        self.assertEqual(update_prices.remember_prices(seen, later, []), {"10": [start + 3 * day, 300, 280, 320]})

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

    def test_a_full_scan_between_publishes_splits_their_hour(self):
        hour, day = 3600, 86400
        start = 100 * day
        # Two publishes read at :29 of their hours. Item 10 has 50 up at both, so the hour
        # between them counts nothing left: 20 were bought and 20 more listed, netted away.
        record = update_prices.track_sales({}, start, {"10": 50}, start + 1740)
        record = update_prices.track_sales(record, start + hour, {"10": 50}, start + hour + 1740)
        self.assertEqual(update_prices.watched(record), (1, {}))
        # A full scan ten minutes after the first read saw 30: the 20 bought count now. The
        # hour is the scan's 600 seconds and the next pair's 3000: 1 hour, as before.
        self.assertTrue(update_prices.add_scan(record, start + 2340, {"10": 30}))
        self.assertEqual(update_prices.watched(record), (1, {"10": 20}))
        self.assertEqual(update_prices.own_scans(record), 1)
        # The same scan again, from the other account's file, or one older than every
        # snapshot kept, changes nothing.
        self.assertFalse(update_prices.add_scan(record, start + 2340, {"10": 0}))
        self.assertFalse(update_prices.add_scan(record, start, {"10": 0}))
        self.assertEqual(update_prices.watched(record), (1, {"10": 20}))

    def test_a_full_scan_before_the_next_publish_and_across_a_missed_hour(self):
        hour, day = 3600, 86400
        start = 100 * day
        # A scan half an hour after a read, before the next publish: 50 to 40 to 35 counts
        # 10 and 5 over 1800 seconds and the 1800 after.
        record = update_prices.track_sales({}, start, {"10": 50}, start + 1740)
        self.assertTrue(update_prices.add_scan(record, start + 3540, {"10": 40}))
        record = update_prices.track_sales(record, start + hour, {"10": 35}, start + hour + 1740)
        self.assertEqual(update_prices.watched(record), (1, {"10": 15}))
        # The publish after is missed: two hours between reads count nothing...
        record = update_prices.track_sales(record, start + 3 * hour, {"10": 20}, start + 3 * hour + 1740)
        self.assertEqual(update_prices.watched(record), (1, {"10": 15}))
        # ...until a scan in the middle bridges them: 3600 seconds each side, 35 to 30 to 20.
        self.assertTrue(update_prices.add_scan(record, start + 2 * hour + 1740, {"10": 30}))
        self.assertEqual(update_prices.watched(record), (3, {"10": 30}))
        # Snapshots past twelve hours go, so a scan that old can no longer be placed.
        later = start + 16 * hour
        record = update_prices.track_sales(record, later, {"10": 20}, later + 1740)
        self.assertEqual([snap["t"] for snap in record["snaps"]], [later + 1740])
        self.assertFalse(update_prices.add_scan(record, start + 2 * hour, {"10": 0}))

    def test_a_record_from_before_snapshots_keeps_counting(self):
        record = {"ts": 7200, "qty": {"10": 50}, "days": {"0": {"hours": 5, "left": {"10": 9}}}}
        record = update_prices.track_sales(record, 10800, {"10": 45}, 12540)
        self.assertEqual(update_prices.watched(record), (6, {"10": 14}))
        self.assertNotIn("qty", record)

    def test_full_scans_are_read_from_saved_variables(self):
        with tempfile.TemporaryDirectory() as folder:
            for account in ("ONE", "TWO"):
                saved = Path(folder) / "WTF" / "Account" / account / "SavedVariables"
                saved.mkdir(parents=True)
                (saved / "Tradewinds.lua").write_text(SAVED_VARIABLES.replace(
                    '["options"]', '["unitScans"] = {\n"us-rppvp-alliance 1700 10:30,82800:4,11:2", -- [1]\n'
                    '"us-rppvp-neutral 900 12:1", -- [2]\n},\n["options"]'))
            scans = update_prices.saved_unit_scans(Path(folder))
        # Oldest first, once each though two files hold them, and caged pets left out.
        self.assertEqual(scans, [("us-rppvp-neutral", 900, {"12": 1}), ("us-rppvp-alliance", 1700, {"10": 30, "11": 2})])

    def test_hourly_ceilings_keep_what_a_day_averages_away(self):
        hour, day = 3600, 86400
        start = 100 * day

        def rows(*items):
            """[id, lowest buyout, units] as a publish's rows; 13 is a suffixed variant."""
            return [[item, "", lowest + 10, lowest, lowest + 20, units, 1, 0.5, lowest] for item, lowest, units in items] \
                + [[13, "501", 90, 80, 95, 9, 1, 0.5, 80]]

        track = update_prices.track_ceilings
        record = track({}, start + 10 * hour, rows((10, 30, 1000), (11, 500, 50), (12, 40, 1000)))
        self.assertEqual(update_prices.ceilings(record), {"10": [30, 0], "11": [500, 0], "12": [40, 0]})
        # An hour on, 10 costs 3250 at its cheapest: 100 left while it cost 30. One of 11
        # left: too few to count. 15 of 12's 1000: under 2% of them.
        record = track(record, start + 11 * hour, rows((10, 3250, 900), (11, 500, 49), (12, 40, 985)))
        self.assertEqual(update_prices.ceilings(record), {"10": [3250, 30], "11": [500, 0], "12": [40, 0]})
        # Another hour: 100 more of 10 left while it cost 3250; 11 is gone, all 49 of it.
        record = track(record, start + 12 * hour, rows((10, 1349, 800), (12, 40, 985)))
        self.assertEqual(update_prices.ceilings(record), {"10": [3250, 3250], "11": [500, 500], "12": [40, 0]})
        # The same publish again changes nothing, and after a gap nothing is compared.
        record = track(record, start + 12 * hour, rows((10, 1, 1)))
        record = track(record, start + 15 * hour, rows((10, 9000, 10), (12, 40, 985)))
        self.assertEqual(update_prices.ceilings(record), {"10": [9000, 3250], "11": [500, 500], "12": [40, 0]})
        # The variant is not kept: a spike of one suffix says nothing of the item.
        self.assertNotIn("13", update_prices.ceilings(record))
        # A month on, the old days are gone.
        later = start + update_prices.CEILING_DAYS * day
        record = track(record, later, rows((10, 50, 10)))
        self.assertEqual(update_prices.ceilings(record), {"10": [50, 0]})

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
                 "rows": [[10, "", 200, 180, 220, 50, 100, 0.5, 190], [13, "501", 80, 70, 90, 1, 4, 0.5, 60]]}
        sales = {"us-rppvp-alliance": {"ts": 7200, "qty": {"10": 50},
                                       "days": {"0": {"hours": 24, "left": {"10": 300}}}}}
        usual = {"us-rppvp-alliance": {"v": update_prices.USUAL_VERSION, "fetched": 7000,
                                       "items": {"10": [180, 12, -23, 0], "9": [40, 5, None, 0], "8": [7, 9, 0, 0]},
                                       "spikes": {"10": [50, 2, 700, 900, 1, 1], "8": [1200, 6, 30, 307, 5, 2]}}}
        text = update_prices.render_prices({"us-rppvp-alliance": house}, sales, {}, usual, 7500)
        self.assertIn("n = 1, watched = 24, scans = 0,", text)  # n counts what is in data
        self.assertIn('data = "10:200:180:220:50:125",', text)
        self.assertIn('variants = "",', text)
        self.assertIn('past = "",', text)
        # Whether listed now or not; with the trend, 0 for none, empty for too few days.
        self.assertIn('usual = "8:7:9:0;9:40:5:;10:180:12:-23",', text)
        # Units usually listed, spike days, the middle spike-day price, the highest, spike
        # days with a day after them, and those the next day did not spike.
        self.assertIn('spikes = "8:1200:6:30:307:5:2;10:50:2:700:900:1:1",', text)
        self.assertIn('ceilings = "",', text)  # none tracked
        self.assertIn('weeks = "" },', text)
        # Hourly ceilings for what reached three times its usual price: 9 (130 against 40)
        # and 10 (900 against 180), not 8 (20 against 7); with the price units left at.
        ceiling = {"us-rppvp-alliance": {"days": {"0": {"10": [900, 700], "8": [20, 0], "9": [130, 0]}}}}
        text = update_prices.render_prices({"us-rppvp-alliance": house}, sales, {}, usual, 7500, ceiling=ceiling)
        self.assertIn('ceilings = "9:130:0;10:900:700",', text)
        weeks = {"us-rppvp-alliance": {"v": 1, "items": {"10": {"20402": [120, 100, 300, 4, 3]}}}}
        text = update_prices.render_prices({"us-rppvp-alliance": house}, sales, {}, usual, 7500, weeks=weeks)
        self.assertIn('weeks = "10:20402:120,100,300,4,3" },', text)
        text = update_prices.render_prices({"us-rppvp-alliance": house}, {}, {}, {}, 7500)
        self.assertIn("watched = 0,", text)
        self.assertIn('usual = "",', text)
        self.assertIn('spikes = "",', text)
        self.assertNotIn("bundled", text)
        # A release's copy says it is one.
        text = update_prices.render_prices({"us-rppvp-alliance": house}, {}, {}, {}, 7500, bundled=True)
        self.assertIn("bundled = true,", text)

    def test_recipes_file_lists_products_reagents_and_items(self):
        recipes = {
            "professions": {"alchemy": "Alchemy"},
            "recipes": [{
                "name": "Potion", "profession": "alchemy", "product": 12, "qty": 1,
                "reagents": [[10, 2]], "spell": 77, "skill": None, "yellow": 60, "grey": 90, "taught_by": [],
            }],
        }
        text = update_prices.render_recipes(recipes, {"10": ["Herb", 1, 7, 9, 25], "12": ["Potion", 1, 0, 1],
                                                      "13": ["Axe", 2, 2, 0, 31, 26, 13], "14": ["Cap", 2, 4, 1, None, 9, 1]},
                                            {"502": "of the Boar", "77": "of the Bear"}, {10, 12, 13, 14}, NOW)
        self.assertIn('{"Potion","alchemy",12,1,{{10,2}},77,nil,60,90,nil},', text)
        self.assertIn('[10]={"Herb",1,7,9,25},', text)
        self.assertIn('[12]={"Potion",1,0,1},', text)  # an item the seed knows, without its level
        self.assertIn('[13]={"Axe",2,2,0,31,26,13},', text)  # with its required level and inventory type
        self.assertIn('[14]={"Cap",2,4,1,nil,9,1},', text)  # nil holds the place of what is not known
        self.assertIn('suffixes = {\n  [77]="of the Bear",\n  [502]="of the Boar",\n},', text)
        self.assertIn("Data by Umbral Market", text)

        recipes["recipes"][0].update(skill=50, taught_by=[900, 901])
        text = update_prices.render_recipes(recipes, {}, {}, {10, 12}, NOW)
        self.assertIn('{"Potion","alchemy",12,1,{{10,2}},77,50,60,90,{900,901}},', text)
        # The items that teach a recipe are priced too, so the updater keeps them.
        self.assertEqual(update_prices.recipe_items(recipes["recipes"]), {10, 12, 900, 901})


class Main(unittest.TestCase):
    """main() on a cache already current: what it writes without asking Umbral Market."""

    def test_a_full_scan_of_yours_rewrites_only_your_houses(self):
        hour = 3600
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            wow, out, cache = root / "_forever_", root / "out", root / "cache"
            saved = wow / "WTF" / "Account" / "ONE" / "SavedVariables"
            saved.mkdir(parents=True)
            # A character in the RP-PvP Alliance house, and a full scan of it since its last read.
            (saved / "Tradewinds.lua").write_text(SAVED_VARIABLES.replace(
                '["options"]', f'["unitScans"] = {{\n"us-rppvp-alliance {NOW - 1200} 10:30", -- [1]\n}},\n["options"]'))
            cache.mkdir()
            out.mkdir()
            (out / "Prices.lua").write_text("-- before\n")
            (out / "Recipes.lua").write_text("-- before\n")
            # Every house read half an hour ago, so none is due; among them one of nobody's
            # here, as a run for every house of the region leaves in the cache.
            def house(ruleset, faction):
                return {"v": update_prices.CACHE_VERSION, "region": "us", "ruleset": ruleset, "label": ruleset,
                        "faction": faction, "house": 1, "ts": NOW - hour, "scanned": NOW - 1800,
                        "fetched": NOW - 1800, "scale": 1, "rows": [[10, "", 200, 180, 220, 50, 100, 0.5, 190]]}
            houses = {"us-rppvp-alliance": house("rppvp", "alliance"), "us-rppvp-neutral": house("rppvp", "neutral"),
                      "us-pve-horde": house("pve", "horde")}
            sales = {"us-rppvp-alliance": update_prices.track_sales({}, NOW - hour, {"10": 50}, NOW - 1800)}
            usual = {"us-rppvp-alliance": {"v": update_prices.USUAL_VERSION, "fetched": NOW - 60,
                                           "items": {}, "spikes": {}}}
            for name, value in (("houses-us.json", houses), ("sales-us.json", sales), ("usual-us.json", usual),
                                ("recipes.json", {"fetched": NOW - 60, "professions": {}, "recipes": []})):
                (cache / name).write_text(update_prices.json.dumps(value))

            def no_network(url):
                raise AssertionError(f"asked {url}")
            saved_state = (update_prices.CACHE_DIR, update_prices.get_json, update_prices.time.time, sys.argv)
            update_prices.CACHE_DIR, update_prices.get_json = cache, no_network
            update_prices.time.time = lambda: NOW
            sys.argv = ["update_prices.py", "--wow-dir", str(wow), "--out", str(out)]
            try:
                with contextlib.redirect_stdout(io.StringIO()) as said:
                    code = update_prices.main()
            finally:
                update_prices.CACHE_DIR, update_prices.get_json, update_prices.time.time, sys.argv = saved_state
            self.assertEqual(code, 0)
            self.assertIn("1 full scan of yours counted", said.getvalue())
            prices = (out / "Prices.lua").read_text()
            self.assertIn('["us-rppvp-alliance"] = {', prices)
            self.assertIn('["us-rppvp-neutral"] = {', prices)
            # Its items have no names in Recipes.lua, which only a fetch writes.
            self.assertNotIn("us-pve-horde", prices)
            self.assertEqual((out / "Recipes.lua").read_text(), "-- before\n")


if __name__ == "__main__":
    sys.exit(unittest.main())
