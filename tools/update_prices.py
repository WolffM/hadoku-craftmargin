#!/usr/bin/env python3
"""Fetch WoW: Forever auction prices from Umbral Market and write them as Lua
data files into the Tradewinds addon folder.

A game addon cannot reach the web, so this runs outside the game. The addon
reads the files at login or /reload.

Data by Umbral Market, https://umbralmarket.com/forever
Their rules, which this script keeps: one request per house per publish (about
hourly), whole-house requests instead of per-item ones, a User-Agent that names
the tool, and a visible "Data by Umbral Market" credit wherever prices show.
The daily price history of a house is a second whole-house request; it is asked
for a few times a day, not with every publish.
"""

import argparse
import gzip
import json
import math
import os
import re
import statistics
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

API = "https://umbralmarket.com/api/forever/v1"
USER_AGENT = "Tradewinds-updater/1.0 (WoW: Forever trading addon companion)"
CREDIT = "Data by Umbral Market"
HOME = "https://umbralmarket.com/forever"

# Where the game's _forever_ folder is remembered (by tools/install.sh, or on Windows by
# TradewindsUpdater.exe) and where the answers are cached.
if os.name == "nt":
    CONFIG_DIR = Path(os.environ["LOCALAPPDATA"]) / "Tradewinds"
    CACHE_DIR = CONFIG_DIR / "cache"
else:
    CONFIG_DIR = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "tradewinds"
    CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "tradewinds"
WOW_DIR_FILE = CONFIG_DIR / "wow_dir"
RECIPES_MAX_AGE = 24 * 3600
# Blizzard publishes each house once an hour and Umbral Market reads it some minutes later,
# at about the same minute every hour. Until an hour after its last read there is nothing
# new to ask for.
PUBLISH_INTERVAL = 3600
RESCAN_INTERVAL = PUBLISH_INTERVAL - 60
# Bump when what is kept per house changes, so cached houses are fetched again.
CACHE_VERSION = 5
# Sold per day is counted per house from the units that leave it between two publishes,
# over this many days.
SALES_WINDOW_DAYS = 7
# The player's own full scans, read out of the addon's saved variables, add snapshots
# between the publishes: those of the last this many hours are kept, Umbral Market's and
# the player's in time order, so that a scan saved after the next publish still finds its
# place. Two snapshots in a row count when no more than SALES_GAP apart.
SNAPSHOT_HOURS = 12
SALES_GAP = 3600 + 300
# Until scans have been watched for a while the count leans on TSM's regional figure,
# which weighs as much as this many days of watching.
PRIOR_DAYS = 1
# An item a house has none of is still compared with the other house, at the price its
# last listing had, for this many days.
PRICE_MEMORY_DAYS = 7
# The usual price of an item in a house is the middle one of its daily market values
# over this many full days. Fewer days with a listing than the minimum make no usual price.
USUAL_WINDOW_DAYS = 14
USUAL_MIN_DAYS = 5
# A trend takes more days than a usual price, and the days have to agree: a Mann-Kendall
# test at this many standard deviations, which one run of days in twenty passes by chance.
TREND_MIN_DAYS = 7
TREND_Z = 1.96
# A spike: a day whose market value is at least this many times the usual price, while
# at least this share of the units usually listed were listed. A day with only a few
# leftover listings says what somebody asks, not what the market pays.
SPIKE_RATIO = 3
SPIKE_SUPPLY_SHARE = 0.25
# Bump when what is kept per item of the history changes, so it is asked for again.
USUAL_VERSION = 5
# Umbral Market's history is a day at a time, so a spike of an hour or two is averaged
# away. Each publish the updater reads is an hour, so it keeps its own: per item and day,
# the dearest the cheapest unit was at any publish, and the dearest it was when units left
# by the next one. Units leave when they are bought, and also when an auction ends or is
# taken down, so only a drop of this many units, or this share of those listed, counts.
CEILING_DAYS = 30
LEFT_MIN_UNITS = 3
LEFT_MIN_SHARE = 0.02
# The weekly prices the Holdings tab shows are kept for this many weeks, past the 30 days
# of history Umbral Market answers with. Bump the version when what a week holds changes.
WEEKS_KEPT = 26
WEEKS_VERSION = 1
# Weeks start on a Monday: day 4 of the epoch (1970-01-01 was a Thursday).
FIRST_MONDAY = 4
# How often the daily history those come from is asked for, per house.
HISTORY_INTERVAL = 6 * 3600
WANTED_MAX_AGE = 30 * 24 * 3600
# A gateway error means Umbral Market's server was out of reach for a moment, not that
# the request was wrong, and it sent no data: such a request is asked again after a
# pause, at most twice. One house failing this way would otherwise sink a release build.
RETRY_STATUS = (502, 503, 504)
RETRY_PAUSES = (15, 45)
FACTIONS = ("alliance", "horde", "neutral")
# The API calls the PvE ruleset "normal"; the addon and Umbral's own file names say "pve".
RULESET_SLUG = {"normal": "pve", "pvp": "pvp", "rp": "rp", "rppvp": "rppvp"}
HOUSE_KEY = re.compile(
    r'\["((?:us|eu)-(?:pve|pvp|rp|rppvp)-(?:alliance|horde|neutral))"\]\s*=\s*(\d+)'
)
# A full scan's units in the saved variables: "<house> <when> id:units,id:units,...".
UNIT_SCAN = re.compile(
    r'"((?:us|eu)-(?:pve|pvp|rp|rppvp)-(?:alliance|horde|neutral)) (\d+) ((?:\d+:\d+,?)*)"'
)
# Caged battle pets: Umbral Market lists none, so a scan's could only seem to leave.
PET_CAGE = "82800"


def get_json(url, timeout=90):
    request = urllib.request.Request(
        url, headers={"User-Agent": USER_AGENT, "Accept-Encoding": "gzip"}
    )
    for pause in (*RETRY_PAUSES, None):
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                body = response.read()
                if response.headers.get("Content-Encoding") == "gzip":
                    body = gzip.decompress(body)
            return json.loads(body)
        except urllib.error.HTTPError as error:
            if error.code not in RETRY_STATUS or pause is None:
                raise
            error.close()
            print(f"{url}: {error.code} {error.reason}, asking again in {pause}s", file=sys.stderr)
            time.sleep(pause)


def read_json(path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return default


def write_atomic(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + ".tmp")
    temp.write_text(text, encoding="utf-8")
    os.replace(temp, path)


def archive_snapshot(folder, key, house):
    """Keeps one hourly publish of a house, as Umbral Market answered it, in
    folder/<house key>/<UTC day>/<hour>.json.gz: {ts, scanned, fields, rows}. The daily
    history Umbral Market answers with averages the hours of a day away; these keep them.
    Written whole or not at all, and never twice for one publish."""
    day = time.strftime("%Y-%m-%d", time.gmtime(house["ts"]))
    path = folder / key / day / time.strftime("%H.json.gz", time.gmtime(house["ts"]))
    if path.exists():
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    snapshot = {"ts": house["ts"], "scanned": house.get("scanned"), "fields": HOUSE_FIELDS, "rows": house["rows"]}
    temp = path.with_name(path.name + ".tmp")
    temp.write_bytes(gzip.compress(json.dumps(snapshot, separators=(",", ":")).encode("utf-8")))
    os.replace(temp, path)


def prune_archive(folder, now, days):
    """Drops the days of the archive older than `days` days."""
    oldest = time.strftime("%Y-%m-%d", time.gmtime(now - days * 86400))
    for day in folder.glob("*/*"):
        if day.is_dir() and day.name < oldest:
            for file in day.iterdir():
                file.unlink()
            day.rmdir()


def read_archive(folder, key):
    """Every kept publish of a house, oldest first."""
    for path in sorted((folder / key).glob("*/*.json.gz")):
        yield json.loads(gzip.decompress(path.read_bytes()))


def game_is_running():
    """True while the Forever client is up. Not the Battle.net launcher: it may sit in the
    tray all day."""
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            cmdline = (entry / "cmdline").read_bytes()
        except OSError:
            continue
        if b"_forever_" in cmdline and b"Wow.exe" in cmdline:
            return True
    return False


def saved_wow_dir():
    try:
        return WOW_DIR_FILE.read_text(encoding="utf-8").strip() or None
    except FileNotFoundError:
        return None


def detect_region(wow_dir):
    config = wow_dir / "WTF" / "Config.wtf"
    try:
        match = re.search(r'SET portal "(\w+)"', config.read_text(errors="replace"))
    except FileNotFoundError:
        return "us"
    region = match.group(1).lower() if match else "us"
    return region if region in ("us", "eu") else "us"


def wanted_houses(wow_dir, now):
    """House keys the addon recorded for this player's characters, each with the
    Blackwater house of its realms: the addon compares the two."""
    wanted = set()
    for saved in (wow_dir / "WTF" / "Account").glob("*/SavedVariables/Tradewinds.lua"):
        for key, seen in HOUSE_KEY.findall(saved.read_text(errors="replace")):
            if now - int(seen) < WANTED_MAX_AGE:
                wanted.add(key)
                wanted.add(key.rsplit("-", 1)[0] + "-neutral")
    return wanted


def saved_unit_scans(wow_dir):
    """The player's full scans the addon kept: [(house key, when, {item: units})], oldest
    first. One saved line per scan, so the same scan in two accounts' files counts once."""
    found = {}
    for saved in (wow_dir / "WTF" / "Account").glob("*/SavedVariables/Tradewinds.lua"):
        for key, when, units in UNIT_SCAN.findall(saved.read_text(errors="replace")):
            pairs = (part.split(":") for part in units.split(",") if part)
            found[(key, int(when))] = {item: int(count) for item, count in pairs if item != PET_CAGE}
    return [(key, when, units) for (key, when), units in sorted(found.items(), key=lambda kv: kv[0][1])]


def next_scan_due(house):
    """When Umbral Market should have a newer scan of a cached house."""
    return (house.get("scanned") or house["ts"]) + RESCAN_INTERVAL


def install_sources(out_dir):
    """Copies the prebuilt list of where recipe items come from next to the price files."""
    built = Path(__file__).with_name("recipe_sources.lua").read_text(encoding="utf-8")
    target = out_dir / "Sources.lua"
    if not target.exists() or target.read_text(encoding="utf-8") != built:
        write_atomic(target, built)


def lua_string(value):
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ") + '"'


def lua_number(value):
    return "nil" if value is None else str(value)


def compact(value):
    if value is None:
        return ""
    if isinstance(value, float):
        return f"{value:.2f}".rstrip("0").rstrip(".")
    return str(value)


def recipe_items(recipes):
    ids = set()
    for recipe in recipes:
        ids.add(recipe["product"])
        ids.update(item for item, _count in recipe["reagents"])
        ids.update(recipe.get("taught_by") or [])
    return ids


def fetch_recipes(cache_dir, now, force):
    path = cache_dir / "recipes.json"
    cached = read_json(path, None)
    if cached and not force and now - cached["fetched"] < RECIPES_MAX_AGE:
        return cached
    data = get_json(f"{API}/recipes")
    cached = {
        "fetched": now,
        "professions": data["professions"],
        "recipes": [r for r in data["recipes"] if r.get("product")],
    }
    write_atomic(path, json.dumps(cached, separators=(",", ":")))
    return cached


def house_items(houses):
    """Ids of every item priced in any of the houses."""
    return {row[0] for house in houses.values() for row in house["rows"]}


def row_key(row):
    """What the addon knows a row of a house by: the item id, and for a random-suffix
    variant ("of the Bear") the id of its bonus list after it."""
    return f"{row[0]}-{row[1]}" if row[1] else str(row[0])


def units_listed(rows):
    """Units of every item in a scan, its variants counted together: TSM's sales figures,
    which the count of what left is weighed against, are per item too."""
    units = {}
    for row in rows:
        units[str(row[0])] = units.get(str(row[0]), 0) + (row[5] or 0)
    return units


def remember_prices(seen, ts, rows):
    """Notes the prices of a scan, and forgets what was last listed too long ago.
    seen: {row key: [when last listed, market value, lowest buyout, median]}"""
    for row in rows:
        seen[row_key(row)] = [ts, row[2], row[3], row[4]]
    oldest = ts - PRICE_MEMORY_DAYS * 86400
    return {key: price for key, price in seen.items() if price[0] > oldest}


def steady_trend(prices):
    """Which way a price has been going, in percent a week, when its days agree on a
    direction; 0 when they do not; None for too few days to say.
    prices: [(day, price)] in day order.
    The days agree when later ones are dearer, or cheaper, than earlier ones far more
    often than chance would have it (Mann-Kendall). The pace is the middle one of the
    daily changes between every two days (Theil-Sen), so one wild day moves neither."""
    count = len(prices)
    if count < TREND_MIN_DAYS:
        return None
    pairs = [(early, late) for index, early in enumerate(prices) for late in prices[index + 1:]]
    score = sum((late[1] > early[1]) - (late[1] < early[1]) for early, late in pairs)
    deviation = math.sqrt(count * (count - 1) * (2 * count + 5) / 18)
    if abs(score) - 1 < TREND_Z * deviation:
        return 0
    daily = statistics.median(math.log(late[1] / early[1]) / (late[0] - early[0]) for early, late in pairs)
    # A fall of more than 99.5% a week would round to all of the price: it is at least 99.
    return max(-99, round((math.exp(7 * daily) - 1) * 100))


def usual_prices(history):
    """What each item of a house usually goes for, and which way its price is going,
    from the house's daily history: {item id: [usual market value, the days it is from,
    trend]}. Today is left out: it is not over, and it is what the usual price is held
    against."""
    today = history["ts"] // 86400 * 86400
    market = history["fields"].index("mkt")
    window = [index for index, day in enumerate(history["days"]) if day < today][-USUAL_WINDOW_DAYS:]
    usual = {}
    for item, days in history["items"].items():
        prices = [(day, days[index][market]) for day, index in enumerate(window) if days[index]]
        if len(prices) >= USUAL_MIN_DAYS:
            usual[item] = [round(statistics.median(price for _day, price in prices)), len(prices),
                           steady_trend(prices)]
    return usual


def spike_prices(history, usual):
    """How often each item with a usual price spiked over the whole history, today too:
    {item id: [units usually listed, spike days, the middle spike-day market value, the
    highest, spike days with a day after them, those of them the next day did not spike]},
    for the items that spiked at least once. The units usually listed are the middle of
    those listed on the days the usual price is from. Of an even number of spike days the
    lower of the middle two counts, so one wild day of two does not set the price. A spike
    that is gone the next day, time after time, is one somebody props up by buying out the
    cheap units and listing them dear: the Green Hills of Stranglethorn pages, in December
    2026, fell back the next day on 31 of 33 spike days; all items together, on 54%."""
    today = history["ts"] // 86400 * 86400
    market, listed = history["fields"].index("mkt"), history["fields"].index("qty")
    window = [index for index, day in enumerate(history["days"]) if day < today][-USUAL_WINDOW_DAYS:]
    spikes = {}
    for item, days in history["items"].items():
        if item not in usual:
            continue
        normal = statistics.median(days[index][listed] or 0 for index in window if days[index])
        spiked = [bool(day and day[market] and (day[listed] or 0) >= normal * SPIKE_SUPPLY_SHARE
                       and day[market] >= usual[item][0] * SPIKE_RATIO) for day in days]
        high = [day[market] for day, spike in zip(days, spiked) if spike]
        if high:
            after = [index for index in range(len(days) - 1)
                     if spiked[index] and days[index + 1] and days[index + 1][market]]
            spikes[item] = [round(normal), len(high), round(statistics.median_low(high)), max(high),
                            len(after), sum(1 for index in after if not spiked[index + 1])]
    return spikes


def week_of(day):
    """The first day (days since the epoch) of the Monday-to-Sunday week a day is in."""
    return day - (day - FIRST_MONDAY) % 7


def weekly_prices(history):
    """Each item's price week by week, from the house's daily history, this week so far
    too: {item id: {first day of the week: [middle daily market value, lowest, highest,
    units listed on an average day, days with a price]}}."""
    market, listed = history["fields"].index("mkt"), history["fields"].index("qty")
    weekly = {}
    for item, days in history["items"].items():
        by_week = {}
        for day, row in zip(history["days"], days):
            if row and row[market]:
                by_week.setdefault(week_of(day // 86400), []).append(row)
        if by_week:
            weekly[item] = {
                week: [round(statistics.median(row[market] for row in rows)), min(row[market] for row in rows),
                       max(row[market] for row in rows), round(sum(row[listed] or 0 for row in rows) / len(rows)),
                       len(rows)]
                for week, rows in by_week.items()}
    return weekly


def remember_weeks(record, weekly):
    """Adds one answer's weeks to what is kept of a house: a week it has replaces the same
    week kept (it has more of its days), and older weeks stay, up to WEEKS_KEPT of them.
    Weeks are kept under text keys, as JSON has them.
    record: {"v", "items": {item id: {first day of the week: the week}}}"""
    items = record.get("items", {}) if record.get("v") == WEEKS_VERSION else {}
    for item, weeks in weekly.items():
        kept = {**items.get(item, {}), **{str(week): figures for week, figures in weeks.items()}}
        newest = max(int(week) for week in kept)
        items[item] = {week: figures for week, figures in kept.items() if int(week) > newest - 7 * WEEKS_KEPT}
    return {"v": WEEKS_VERSION, "items": items}


def render_weeks(record):
    """One house's weeks for the addon: "id:first week:week|week|...;..." from the item's
    oldest week to its newest, seven days apart; a week with no price is left empty."""
    parts = []
    for item in sorted(record.get("items", {}), key=int):
        weeks = record["items"][item]
        first, last = min(int(week) for week in weeks), max(int(week) for week in weeks)
        parts.append(f"{item}:{first}:" + "|".join(
            ",".join(compact(value) for value in weeks[str(week)]) if str(week) in weeks else ""
            for week in range(first, last + 1, 7)))
    return ";".join(parts)


def remember_usual(record, usual, now, spikes=None):
    """Notes the usual prices of one answer, and its spikes. The history only tells of
    what is listed right now, so an item that is not keeps the usual price it had, for as
    long as the days it came from are still in the window. Spikes are each answer's own.
    record: {"v", "fetched", "items": {item id: [usual market value, days, trend, day it
    was noted]}, "spikes": as spike_prices gives them}"""
    day = now // 86400
    kept = record.get("items", {}) if record.get("v") == USUAL_VERSION else {}
    items = {item: price for item, price in kept.items() if day - price[3] < USUAL_WINDOW_DAYS}
    for item, price in usual.items():
        items[item] = [*price, day]
    return {"v": USUAL_VERSION, "fetched": now, "items": items, "spikes": spikes or {}}


def history_due(key, usual, now):
    """Whether to ask for a house's daily history. Blackwater has none asked for: usual
    prices are for what a character holds, which sells in its faction's house."""
    record = usual.get(key, {})
    fresh = record.get("v") == USUAL_VERSION and now - record["fetched"] < HISTORY_INTERVAL
    return not key.endswith("-neutral") and not fresh


def compared_with(key, houses):
    """Keys of the houses the addon compares a house with: Blackwater for a faction's
    house, the faction houses of the same realms for Blackwater."""
    realms, faction = key.rsplit("-", 1)
    others = ("alliance", "horde") if faction == "neutral" else ("neutral",)
    return [f"{realms}-{other}" for other in others if f"{realms}-{other}" in houses]


def regional_scale(listings, faction):
    """What share of TSM's regional sold-per-day figure to expect in a house before it has
    been watched. A faction's house gets the whole figure: that is what a week of scans of
    one showed. Blackwater gets its size against the two faction houses of its realms."""
    faction_houses = (listings["alliance"] + listings["horde"]) / 2
    if faction != "neutral" or not faction_houses:
        return 1
    return listings["neutral"] / faction_houses


def _left(before, after):
    """Units of each item listed in one snapshot and gone by the next."""
    return {item: units - after.get(item, 0) for item, units in before.items() if units > after.get(item, 0)}


def _pair(a, b):
    """The hours two snapshots in a row stand for and the units that left between them, or
    None when they are too far apart to compare. Two publishes count as the hour between
    them, by their labels, as they always have; a pair with a full scan in it counts its
    own minutes, from when each was taken."""
    if a.get("ts") is not None and b.get("ts") is not None:
        return (1, _left(a["qty"], b["qty"])) if b["ts"] - a["ts"] <= SALES_GAP else None
    return ((b["t"] - a["t"]) / 3600, _left(a["qty"], b["qty"])) if b["t"] - a["t"] <= SALES_GAP else None


def _count(days, later, pair, sign):
    """Adds (sign 1) or takes back (sign -1) one pair, on the day of its later snapshot."""
    key = str((later.get("ts") or later["t"]) // 86400)
    if sign < 0 and key not in days:
        return  # its day has dropped out of the window already
    day = days.setdefault(key, {"hours": 0, "left": {}})
    hours, left = pair
    day["hours"] = round(day["hours"] + sign * hours, 4)
    for item, units in left.items():
        total = day["left"].get(item, 0) + sign * units
        if total > 0:
            day["left"][item] = total
        else:
            day["left"].pop(item, None)


def _insert(record, snap):
    """Puts a snapshot in its place among those kept. One that falls between two snapshots
    in a row splits their pair in two: the units that left and were listed again within
    it, which the pair nets away, then count. False when it cannot be placed: taken already,
    or older than every snapshot kept, as what it would split is let go."""
    snaps = record.setdefault("snaps", [])
    if any(kept["t"] == snap["t"] for kept in snaps) or snaps and snap["t"] < snaps[0]["t"]:
        return False
    days = record.setdefault("days", {})
    place = sum(1 for kept in snaps if kept["t"] < snap["t"])
    before = snaps[place - 1] if place else None
    after = snaps[place] if place < len(snaps) else None
    if before and after:
        old = _pair(before, after)
        if old:
            _count(days, after, old, -1)
    for a, b in ((before, snap), (snap, after)):
        pair = a and b and _pair(a, b)
        if pair:
            _count(days, b, pair, 1)
    snaps.insert(place, snap)
    if snap.get("ts") is None:
        day = days.setdefault(str(snap["t"] // 86400), {"hours": 0, "left": {}})
        day["scans"] = day.get("scans", 0) + 1
    return True


def _forget(record, now_day):
    """Lets go of snapshots past SNAPSHOT_HOURS and days past SALES_WINDOW_DAYS."""
    newest = record["snaps"][-1]["t"]
    record["snaps"] = [snap for snap in record["snaps"] if snap["t"] >= newest - SNAPSHOT_HOURS * 3600]
    oldest = now_day - SALES_WINDOW_DAYS
    record["days"] = {day: seen for day, seen in record.get("days", {}).items() if int(day) > oldest}


def _upgrade(record, scanned=None):
    """A record from before snapshots were kept had only the last publish's units, and
    not when Umbral Market read it: scanned, when the cached house is that publish."""
    if "qty" in record:
        record["snaps"] = [{"t": scanned or record["ts"], "ts": record["ts"], "qty": record.pop("qty")}]
    return record


def track_sales(record, ts, quantities, scanned=None):
    """Adds one publish of a house to the record of what left it: for every item, the
    units listed in the snapshot before that are gone in the next. Only snapshots in a row
    count, and only the last SALES_WINDOW_DAYS days are kept. ts labels the publish's hour;
    scanned is when Umbral Market read it, which is when its units were listed.
    record: {"ts": the last publish's label, "snaps": [{"t", "ts" (a publish's only),
    "qty": {item: units}}], "days": {day: {"hours", "left": {item: units}, "scans"}}}"""
    _upgrade(record)
    previous = record.get("ts")
    if previous is not None and ts <= previous:
        return record
    _insert(record, {"t": scanned or ts, "ts": ts, "qty": quantities})
    record["ts"] = ts
    _forget(record, ts // 86400)
    return record


def add_scan(record, when, quantities):
    """Adds one of the player's full scans of a house, as track_sales adds a publish.
    True when it found its place; a scan already counted, or older than the snapshots
    kept, changes nothing."""
    _upgrade(record)
    if not record.get("snaps") or not _insert(record, {"t": when, "qty": quantities}):
        return False
    _forget(record, record["snaps"][-1]["t"] // 86400)
    return True


def track_ceilings(record, ts, rows):
    """Adds one publish of a house to its hourly price ceilings.
    record: {"ts", "rows": {item: [lowest buyout, units]}, "days": {day: {item: [the
    dearest lowest buyout of the day, the dearest at which units then left, or 0]}}}"""
    previous = record.get("ts")
    if previous is not None and ts <= previous:
        return record
    now = {str(row[0]): [row[3], row[5]] for row in rows if not row[1] and row[3]}
    days = record.setdefault("days", {})
    day = days.setdefault(str(ts // 86400), {})
    for item, (lowest, _units) in now.items():
        seen = day.setdefault(item, [0, 0])
        seen[0] = max(seen[0], lowest)
    if previous is not None and ts - previous <= PUBLISH_INTERVAL + 300:
        before_day = days.setdefault(str(previous // 86400), {})
        for item, (lowest, units) in record.get("rows", {}).items():
            left = units - now.get(item, [0, 0])[1]
            if left >= max(LEFT_MIN_UNITS, units * LEFT_MIN_SHARE):
                seen = before_day.setdefault(item, [lowest, 0])
                seen[1] = max(seen[1], lowest)
    oldest = ts // 86400 - CEILING_DAYS
    record.update(ts=ts, rows=now, days={key: seen for key, seen in days.items() if int(key) > oldest})
    return record


def ceilings(record):
    """{item: [the dearest lowest buyout of any publish, the dearest at which units left]}
    over the days kept."""
    found = {}
    for day in record.get("days", {}).values():
        for item, (lowest, paid) in day.items():
            best = found.setdefault(item, [0, 0])
            best[0], best[1] = max(best[0], lowest), max(best[1], paid)
    return found


def watched(record):
    """Hours of a house's record that count, and the units of each item that left in them."""
    hours, left = 0, {}
    for day in record.get("days", {}).values():
        hours += day["hours"]
        for item, units in day["left"].items():
            left[item] = left.get(item, 0) + units
    return round(hours, 4), left


def own_scans(record):
    """How many of the player's full scans the days kept have counted."""
    return sum(day.get("scans", 0) for day in record.get("days", {}).values())


def sold_per_day(left, hours, regional, sale_rate, scale):
    """Units of an item sold per day in one house. Units that left the house were sold,
    expired or cancelled; TSM's sale rate says what share of auctions end in a sale.
    The regional figure, cut to the house's size, fills in for the hours not watched."""
    if regional is None or sale_rate is None:
        return None
    days = hours / 24
    return (left * sale_rate + regional * scale * PRIOR_DAYS) / (days + PRIOR_DAYS)


# What is kept of every row of a house; the last three are TSM's regional values.
HOUSE_FIELDS = ("id", "bkey", "mkt", "minp", "med", "qty", "sold_per_day", "sale_rate", "avg_sale")


def fetch_house(region, set_key, faction, item_meta, suffixes):
    """Every item of one house, and every random-suffix variant ("of the Bear") of one.
    A variant's key is the id of one bonus list; the addon needs it to be a number."""
    data = get_json(f"{API}/items?region={region}&set={set_key}&faction={faction}")
    col = {name: index for index, name in enumerate(data["fields"])}
    rows = []
    for row in data["rows"]:
        variant = row[col["bkey"]]
        if variant and not variant.isdigit():
            continue
        rows.append([row[col[field]] for field in HOUSE_FIELDS])
        item_meta[str(row[col["id"]])] = [row[col["name"]], row[col["q"]], row[col["cls"]], row[col["sub"]],
                                          row[col["ilvl"]], row[col["req"]], row[col["inv"]]]
        if variant:
            suffixes[variant] = row[col["sfx"]]
    return {"ts": data["ts"], "scanned": data.get("scanned"), "house": data["house"], "rows": rows}


def render_recipes(recipes, item_meta, suffixes, wanted_ids, now):
    out = [
        f"-- {CREDIT}, {HOME}",
        "-- Generated by tools/update_prices.py. Do not edit: it is overwritten.",
        "Tradewinds_Recipes = {",
        f"generated = {now},",
        "professions = {",
    ]
    for key, name in sorted(recipes["professions"].items()):
        out.append(f"  [{lua_string(key)}] = {lua_string(name)},")
    out.append("},")
    out.append("-- name, profession, product, made per craft, reagents {id, count}, spell,")
    out.append("-- skill its recipe item needs, yellow at, grey at, recipe items that teach it")
    out.append("recipes = {")
    for r in sorted(recipes["recipes"], key=lambda r: (r["profession"], r["name"])):
        reagents = ",".join(f"{{{item},{count}}}" for item, count in r["reagents"])
        taught = r.get("taught_by") or []
        taught_by = "{" + ",".join(str(item) for item in taught) + "}" if taught else "nil"
        out.append(
            "  {%s,%s,%d,%d,{%s},%s,%s,%s,%s,%s},"
            % (
                lua_string(r["name"]), lua_string(r["profession"]), r["product"],
                r.get("qty") or 1, reagents, lua_number(r.get("spell")),
                lua_number(r.get("skill")), lua_number(r.get("yellow")),
                lua_number(r.get("grey")), taught_by,
            )
        )
    out.append("},")
    out.append("-- name, quality, item class, item subclass, item level, required level, inventory type")
    out.append("items = {")
    for item in sorted(wanted_ids):
        meta = item_meta.get(str(item))
        if meta:
            # Item level, required level and inventory type when known; nil holds a place.
            extra = list(meta[4:7])
            while extra and extra[-1] is None:
                extra.pop()
            more = "".join(f",{lua_number(value)}" for value in extra)
            out.append(
                f"  [{item}]={{{lua_string(meta[0])},{lua_number(meta[1])},"
                f"{lua_number(meta[2])},{lua_number(meta[3])}{more}}},"
            )
    out.append("},")
    out.append("-- bonus list of a random-suffix variant -> the suffix it adds to the name")
    out.append("suffixes = {")
    for variant in sorted(suffixes, key=int):
        out.append(f"  [{variant}]={lua_string(suffixes[variant])},")
    out.append("},")
    out.append("}")
    return "\n".join(out) + "\n"


def house_data(key, houses, sales, seen):
    """A house as the addon reads it, in three lists of rows:
    data      the items listed now: id:market value:lowest buyout:median:units listed:
              sold per day in this house
    variants  the random-suffix variants listed now, the same with id-bonus list first.
              In a faction's house only those Blackwater has, or had: the others have
              nothing to be compared with.
    past      what a house this one is compared with has listed and this one has not:
              key:market value:lowest buyout:median:hours since its last listing here:
              sold per day here. Without a listing in the days remembered, and in a
              faction's house only, the three prices are TSM's regional average sale
              price and the hours are empty."""
    house = houses[key]
    hours, left = watched(sales.get(key, {}))
    remembered = seen.get(key, {})
    is_neutral = key.endswith("-neutral")

    def entry(*values):
        return ":".join(compact(value) for value in values)

    def sold(row):
        return sold_per_day(left.get(str(row[0]), 0), hours, row[6], row[7], house["scale"])

    others = compared_with(key, houses)
    elsewhere = {}
    for other in others:
        for row in houses[other]["rows"]:
            elsewhere.setdefault(row_key(row), row)
    known_elsewhere = set(elsewhere).union(*(seen.get(other, {}) for other in others))

    data, variants, listed = [], [], set()
    for row in house["rows"]:
        listed.add(row_key(row))
        if not row[1]:
            data.append(entry(row[0], *row[2:6], sold(row)))
        elif is_neutral or row_key(row) in known_elsewhere:
            variants.append(entry(row_key(row), *row[2:6], sold(row)))

    past = []
    for row_id, row in elsewhere.items():
        if row_id in listed:
            continue
        if row_id in remembered:
            last, *prices = remembered[row_id]
            past.append(entry(row_id, *prices, max(1, round((house["ts"] - last) / 3600)), sold(row)))
        elif not is_neutral and row[8]:
            past.append(entry(row_id, row[8], row[8], row[8], None, sold(row)))
    return ";".join(data), ";".join(variants), ";".join(past)


def render_prices(houses, sales, seen, usual, now, bundled=False, ceiling=None, weeks=None):
    out = [
        f"-- {CREDIT}, {HOME}",
        "-- Generated by tools/update_prices.py. Do not edit: it is overwritten.",
        "-- data: id:market value:lowest buyout:median:units listed:sold per day; copper per unit.",
        "-- variants: the same for random-suffix items, with id-bonus list first.",
        "-- past: key:market value:lowest buyout:median:hours since last listed:sold per day, for",
        "--   what only the house this one is compared with has listed now; without the hours,",
        "--   the prices are TradeSkillMaster's regional average sale price.",
        "-- usual: id:usual market value:the days of the last %d it is from:trend. The trend is"
        % USUAL_WINDOW_DAYS,
        "--   percent a week when those days moved steadily one way, 0 when they did not, and",
        "--   empty for fewer than %d days." % TREND_MIN_DAYS,
        "-- spikes: id:units usually listed:days of the history it spiked:the middle spike-day",
        "--   market value:the highest:spike days with a day after them:those the next day did",
        "--   not spike. A spike is a day at %d times the usual price or more, with at least %d%%"
        % (SPIKE_RATIO, round(SPIKE_SUPPLY_SHARE * 100)),
        "--   of the usual units listed.",
        "-- ceilings: id:the dearest the cheapest unit was at any hourly publish of the last %d"
        % CEILING_DAYS,
        "--   days:the dearest it was with units leaving by the next publish, or 0; for what",
        "--   reached %d times its usual price." % SPIKE_RATIO,
        "-- weeks: id:first day of its oldest week (days since 1970, a Monday):weeks from then on,",
        "--   | between, each middle daily market value,lowest,highest,units listed on an average",
        "--   day,days with a price; empty for a week without one. Faction houses only.",
        "-- n: the items in data. watched: the hours of scans sold per day is counted from;",
        "--   scans: how many of them the player's own full scans split or added.",
        "Tradewinds_Prices = {",
        f"generated = {now},",
        *(["bundled = true, -- shipped with a release: the addon says so and how old it is"] if bundled else []),
        f"credit = {lua_string(CREDIT)},",
        f"home = {lua_string(HOME)},",
        "houses = {",
    ]
    for key in sorted(houses):
        h = houses[key]
        data, variants, past = house_data(key, houses, sales, seen)
        out.append(
            f"  [{lua_string(key)}] = {{ region = {lua_string(h['region'])}, "
            f"ruleset = {lua_string(h['ruleset'])}, label = {lua_string(h['label'])}, "
            f"faction = {lua_string(h['faction'])}, house = {h['house']}, ts = {h['ts']}, "
            f"scanned = {lua_number(h['scanned'])}, fetched = {h['fetched']}, "
            f"n = {sum(1 for row in h['rows'] if not row[1])}, "
            f"watched = {round(watched(sales.get(key, {}))[0])}, scans = {own_scans(sales.get(key, {}))},"
        )
        out.append(f"    data = {lua_string(data)},")
        out.append(f"    variants = {lua_string(variants)},")
        out.append(f"    past = {lua_string(past)},")
        usually = usual.get(key, {}).get("items", {})
        out.append("    usual = %s," % lua_string(";".join(
            ":".join(compact(value) for value in (item, *usually[item][:3]))
            for item in sorted(usually, key=int))))
        spiked = usual.get(key, {}).get("spikes", {})
        out.append("    spikes = %s," % lua_string(";".join(
            ":".join(compact(value) for value in (item, *spiked[item]))
            for item in sorted(spiked, key=int))))
        high = ceilings((ceiling or {}).get(key, {}))
        out.append("    ceilings = %s," % lua_string(";".join(
            ":".join(compact(value) for value in (item, *high[item]))
            for item in sorted(high, key=int)
            if item in usually and high[item][0] >= usually[item][0] * SPIKE_RATIO)))
        out.append("    weeks = %s }," % lua_string(render_weeks((weeks or {}).get(key, {}))))
    out.append("},")
    out.append("}")
    return "\n".join(out) + "\n"


def bundle(out_dir):
    """Every house of every region, written for a release of the addon. An addon cannot
    reach the web, so one installed from an addon site starts with these and says how
    old they are until the updater replaces them. One whole-house request per house,
    and one for its history, as Umbral Market's terms ask; nothing is cached."""
    now = int(time.time())
    install_sources(out_dir)
    recipes = get_json(f"{API}/recipes")
    recipes = {"professions": recipes["professions"], "recipes": [r for r in recipes["recipes"] if r.get("product")]}
    item_meta = read_json(Path(__file__).with_name("items_seed.json"), {})
    suffixes = {}
    houses, seen, usual = {}, {}, {}
    for region in ("us", "eu"):
        for s in get_json(f"{API}/houses?region={region}")["sets"]:
            ruleset = RULESET_SLUG.get(s["ruleset"])
            if s["empty"] or not ruleset:
                continue
            for faction in FACTIONS:
                key = f"{region}-{ruleset}-{faction}"
                house = fetch_house(region, s["set"], faction, item_meta, suffixes)
                house.update(region=region, ruleset=ruleset, label=s["label"], faction=faction, fetched=now,
                             scale=regional_scale(s["listings"], faction), v=CACHE_VERSION)
                houses[key] = house
                seen[key] = remember_prices({}, house["ts"], house["rows"])
                if history_due(key, usual, now):
                    history = get_json(f"{API}/history?region={region}&house={house['house']}")
                    prices = usual_prices(history)
                    usual[key] = remember_usual({}, prices, now, spike_prices(history, prices))
    write_atomic(out_dir / "Prices.lua", render_prices(houses, {}, seen, usual, now, bundled=True))
    write_atomic(out_dir / "Recipes.lua", render_recipes(
        recipes, item_meta, suffixes, recipe_items(recipes["recipes"]) | house_items(houses), now))
    print(f"bundled {len(houses)} houses and {len(recipes['recipes'])} recipes -> {out_dir}")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--wow-dir", default=os.environ.get("TRADEWINDS_WOW_DIR") or saved_wow_dir(),
                        help="the _forever_ folder of the WoW install")
    parser.add_argument("--out", help="folder for Recipes.lua, Prices.lua and Sources.lua "
                        "(default: <wow-dir>/Interface/AddOns/Tradewinds/Data)")
    parser.add_argument("--region", choices=("us", "eu"), help="default: from WTF/Config.wtf")
    parser.add_argument("--all-houses", action="store_true",
                        help="fetch every auction house of the region, not only your characters'")
    parser.add_argument("--force", action="store_true", help="refetch even if nothing new was published")
    parser.add_argument("--if-playing", action="store_true",
                        help="do nothing unless WoW: Forever is running (Linux)")
    parser.add_argument("--archive-days", type=int, default=0, metavar="DAYS",
                        help="keep every hourly publish of your houses for DAYS days, "
                        f"in {CACHE_DIR / 'archive'} (about 3 MB a day; default: none)")
    parser.add_argument("--bundle", metavar="DIR",
                        help="write every house of every region to DIR, for a release of the addon")
    args = parser.parse_args()

    if args.bundle:
        return bundle(Path(args.bundle))

    if args.if_playing and not game_is_running():
        return 0

    if not args.wow_dir:
        print("Where is the game? Pass --wow-dir, or run tools/install.sh once.", file=sys.stderr)
        return 2
    wow_dir = Path(args.wow_dir)
    if not wow_dir.is_dir():
        print(f"WoW folder not found: {wow_dir}", file=sys.stderr)
        return 2
    out_dir = Path(args.out) if args.out else wow_dir / "Interface" / "AddOns" / "Tradewinds" / "Data"
    cache_dir = CACHE_DIR
    cache_dir.mkdir(parents=True, exist_ok=True)
    now = int(time.time())
    install_sources(out_dir)
    region = args.region or detect_region(wow_dir)

    houses_path = cache_dir / f"houses-{region}.json"
    houses = read_json(houses_path, {})
    sales_path = cache_dir / f"sales-{region}.json"
    sales = read_json(sales_path, {})
    seen_path = cache_dir / f"seen-{region}.json"
    seen = read_json(seen_path, {})
    usual_path = cache_dir / f"usual-{region}.json"
    usual = read_json(usual_path, {})
    ceilings_path = cache_dir / f"ceilings-{region}.json"
    ceiling = read_json(ceilings_path, {})
    weeks_path = cache_dir / f"weeks-{region}.json"
    weeks = read_json(weeks_path, {})
    prices_file = out_dir / "Prices.lua"
    recipes_file = out_dir / "Recipes.lua"
    recorded = set() if args.all_houses else {
        key for key in wanted_houses(wow_dir, now) if key.startswith(region + "-")
    }
    for key, record in sales.items():
        cached = houses.get(key) or {}
        _upgrade(record, cached.get("scanned") if cached.get("ts") == record.get("ts") else None)
    # The player's full scans saved since the last run, each into the house it was of.
    merged = sum(1 for key, when, units in saved_unit_scans(wow_dir)
                 if key in sales and add_scan(sales[key], when, units))

    # Nothing to ask for until the next publish is due: every house we want is in the
    # cache, none is an hour old, and the files are in place.
    expected = recorded or set(houses)
    current = {key for key, house in houses.items() if house.get("v") == CACHE_VERSION}
    recipes_age = now - read_json(cache_dir / "recipes.json", {"fetched": 0})["fetched"]
    if (not args.force and not args.all_houses and expected and expected <= current
            and now < min(next_scan_due(houses[key]) for key in expected)
            and not any(history_due(key, usual, now) for key in expected)
            and recipes_age < RECIPES_MAX_AGE and prices_file.exists() and recipes_file.exists()):
        due = time.strftime("%H:%M", time.localtime(min(next_scan_due(houses[key]) for key in expected)))
        if merged:
            # Sold per day counted again with the new full scans: nothing to ask for. Only
            # the houses wanted: the cache may hold others, whose items Recipes.lua has no
            # names for, as only a fetch writes it.
            mine = {key: houses[key] for key in expected}
            write_atomic(sales_path, json.dumps(sales, separators=(",", ":")))
            write_atomic(prices_file, render_prices(mine, sales, seen, usual, now, ceiling=ceiling, weeks=weeks))
            print(f"{merged} full {'scan' if merged == 1 else 'scans'} of yours counted into sold per day; "
                  f"the next scan is due around {due}")
            return 0
        print(f"prices are current; the next scan is due around {due}")
        return 0

    recipes = fetch_recipes(cache_dir, now, args.force)
    wanted_ids = recipe_items(recipes["recipes"])

    seed = read_json(Path(__file__).with_name("items_seed.json"), {})
    item_meta = {**seed, **read_json(cache_dir / "items.json", {})}
    suffixes = read_json(cache_dir / "suffixes.json", {})

    sets = [s for s in get_json(f"{API}/houses?region={region}")["sets"] if not s["empty"]]
    available = {}
    for s in sets:
        ruleset = RULESET_SLUG.get(s["ruleset"])
        if not ruleset:
            continue
        for faction in FACTIONS:
            available[f"{region}-{ruleset}-{faction}"] = (s, ruleset, faction)

    recorded &= set(available)
    targets = sorted(recorded or available)

    failed = []
    fetched = []
    for key in targets:
        s, ruleset, faction = available[key]
        published = s["updated"]
        cached = houses.get(key)
        if cached and not args.force and cached.get("v") == CACHE_VERSION and cached["ts"] >= published:
            continue
        try:
            house = fetch_house(region, s["set"], faction, item_meta, suffixes)
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, KeyError) as error:
            failed.append(f"{key}: {error}")
            continue
        house.update(region=region, ruleset=ruleset, label=s["label"], faction=faction, fetched=now,
                     scale=regional_scale(s["listings"], faction), v=CACHE_VERSION)
        houses[key] = house
        if args.archive_days > 0:
            archive_snapshot(cache_dir / "archive", key, house)
        sales[key] = track_sales(sales.get(key, {}), house["ts"], units_listed(house["rows"]), house.get("scanned"))
        seen[key] = remember_prices(seen.get(key, {}), house["ts"], house["rows"])
        if not key.endswith("-neutral"):
            ceiling[key] = track_ceilings(ceiling.get(key, {}), house["ts"], house["rows"])
        fetched.append(key)

    priced = []
    for key in targets:
        if key not in houses or not (history_due(key, usual, now) or args.force and not key.endswith("-neutral")):
            continue
        try:
            history = get_json(f"{API}/history?region={region}&house={houses[key]['house']}")
            prices = usual_prices(history)
            usual[key] = remember_usual(usual.get(key, {}), prices, now, spike_prices(history, prices))
            weeks[key] = remember_weeks(weeks.get(key, {}), weekly_prices(history))
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, KeyError, ValueError) as error:
            failed.append(f"{key} history: {error}")
            continue
        priced.append(key)

    if args.archive_days > 0:
        prune_archive(cache_dir / "archive", now, args.archive_days)

    # Houses the player no longer uses fall out of the addon file.
    dropped = set(houses) - set(targets)
    houses = {key: house for key, house in houses.items() if key in targets}
    sales = {key: record for key, record in sales.items() if key in targets}
    seen = {key: prices for key, prices in seen.items() if key in targets}
    usual = {key: prices for key, prices in usual.items() if key in targets}
    ceiling = {key: record for key, record in ceiling.items() if key in targets}
    weeks = {key: record for key, record in weeks.items() if key in targets}
    # A check that found nothing new rewrites only Prices.lua, for its time of checking
    # ("Scan 17 min late, checked 13:40"); the cache and Recipes.lua are as they were.
    if fetched or priced or merged or dropped or recipes["fetched"] == now or not recipes_file.exists():
        write_atomic(houses_path, json.dumps(houses, separators=(",", ":")))
        write_atomic(sales_path, json.dumps(sales, separators=(",", ":")))
        write_atomic(seen_path, json.dumps(seen, separators=(",", ":")))
        write_atomic(usual_path, json.dumps(usual, separators=(",", ":")))
        write_atomic(ceilings_path, json.dumps(ceiling, separators=(",", ":")))
        write_atomic(weeks_path, json.dumps(weeks, separators=(",", ":")))
        write_atomic(cache_dir / "items.json", json.dumps(item_meta, separators=(",", ":")))
        write_atomic(cache_dir / "suffixes.json", json.dumps(suffixes, separators=(",", ":")))
        write_atomic(recipes_file,
                     render_recipes(recipes, item_meta, suffixes, wanted_ids | house_items(houses), now))
    write_atomic(prices_file, render_prices(houses, sales, seen, usual, now, ceiling=ceiling, weeks=weeks))

    scope = "your characters' houses" if recorded else f"every {region.upper()} house"
    print(f"{scope}: {len(targets)} tracked, {len(fetched)} refreshed"
          + (f" ({', '.join(fetched)})" if fetched else " (nothing new published)")
          + (f"; usual prices of {', '.join(priced)}" if priced else "")
          + (f"; {merged} full {'scan' if merged == 1 else 'scans'} of yours counted" if merged else "")
          + f"; {len(recipes['recipes'])} recipes -> {out_dir}")
    for line in failed:
        print(f"failed: {line}", file=sys.stderr)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
