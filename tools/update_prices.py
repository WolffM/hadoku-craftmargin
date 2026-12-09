#!/usr/bin/env python3
"""Fetch WoW: Forever auction prices from Umbral Market and write them as Lua
data files into the CraftMargin addon folder.

A game addon cannot reach the web, so this runs outside the game. The addon
reads the files at login or /reload.

Data by Umbral Market, https://umbralmarket.com/forever
Their rules, which this script keeps: one request per house per publish (about
hourly), whole-house requests instead of per-item ones, a User-Agent that names
the tool, and a visible "Data by Umbral Market" credit wherever prices show.
"""

import argparse
import gzip
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

API = "https://umbralmarket.com/api/forever/v1"
USER_AGENT = "CraftMargin-updater/1.0 (WoW: Forever crafting addon companion)"
CREDIT = "Data by Umbral Market"
HOME = "https://umbralmarket.com/forever"

# Where tools/install.sh remembers the game's _forever_ folder.
WOW_DIR_FILE = (
    Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "craftmargin" / "wow_dir"
)
RECIPES_MAX_AGE = 24 * 3600
# Blizzard publishes each house once an hour and Umbral Market reads it some minutes later,
# at about the same minute every hour. Until an hour after its last read there is nothing
# new to ask for.
PUBLISH_INTERVAL = 3600
RESCAN_INTERVAL = PUBLISH_INTERVAL - 60
# Bump when what is kept per house changes, so cached houses are fetched again.
CACHE_VERSION = 4
# Sold per day is counted per house from the units that leave it between two publishes,
# over this many days.
SALES_WINDOW_DAYS = 7
# Until scans have been watched for a while the count leans on TSM's regional figure,
# which weighs as much as this many days of watching.
PRIOR_DAYS = 1
WANTED_MAX_AGE = 30 * 24 * 3600
FACTIONS = ("alliance", "horde", "neutral")
# The API calls the PvE ruleset "normal"; the addon and Umbral's own file names say "pve".
RULESET_SLUG = {"normal": "pve", "pvp": "pvp", "rp": "rp", "rppvp": "rppvp"}
HOUSE_KEY = re.compile(
    r'\["((?:us|eu)-(?:pve|pvp|rp|rppvp)-(?:alliance|horde|neutral))"\]\s*=\s*(\d+)'
)


def get_json(url, timeout=90):
    request = urllib.request.Request(
        url, headers={"User-Agent": USER_AGENT, "Accept-Encoding": "gzip"}
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        body = response.read()
        if response.headers.get("Content-Encoding") == "gzip":
            body = gzip.decompress(body)
    return json.loads(body)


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


def game_is_running():
    """True while the Forever client or the Battle.net launcher is up."""
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            cmdline = (entry / "cmdline").read_bytes()
        except OSError:
            continue
        if b"Battle.net" in cmdline or (b"_forever_" in cmdline and b"Wow.exe" in cmdline):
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
    for saved in (wow_dir / "WTF" / "Account").glob("*/SavedVariables/CraftMargin.lua"):
        for key, seen in HOUSE_KEY.findall(saved.read_text(errors="replace")):
            if now - int(seen) < WANTED_MAX_AGE:
                wanted.add(key)
                wanted.add(key.rsplit("-", 1)[0] + "-neutral")
    return wanted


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


def regional_scale(listings, faction):
    """What share of TSM's regional sold-per-day figure to expect in a house before it has
    been watched. A faction's house gets the whole figure: that is what a week of scans of
    one showed. Blackwater gets its size against the two faction houses of its realms."""
    faction_houses = (listings["alliance"] + listings["horde"]) / 2
    if faction != "neutral" or not faction_houses:
        return 1
    return listings["neutral"] / faction_houses


def track_sales(record, ts, quantities):
    """Adds one publish of a house to the record of what left it: for every item, the
    units listed in the publish before that are gone now. Only two publishes in a row
    count, and only the last SALES_WINDOW_DAYS days are kept.
    record: {"ts", "qty": {item: units}, "days": {day: {"hours", "left": {item: units}}}}"""
    previous = record.get("ts")
    if previous is not None and ts <= previous:
        return record
    days = record.setdefault("days", {})
    if previous is not None and ts - previous <= PUBLISH_INTERVAL + 300:
        day = days.setdefault(str(ts // 86400), {"hours": 0, "left": {}})
        day["hours"] += 1
        for item, before in record["qty"].items():
            gone = before - quantities.get(item, 0)
            if gone > 0:
                day["left"][item] = day["left"].get(item, 0) + gone
    oldest = ts // 86400 - SALES_WINDOW_DAYS
    record.update(ts=ts, qty=quantities,
                  days={day: seen for day, seen in days.items() if int(day) > oldest})
    return record


def watched(record):
    """Hours of a house's record that count, and the units of each item that left in them."""
    hours, left = 0, {}
    for day in record.get("days", {}).values():
        hours += day["hours"]
        for item, units in day["left"].items():
            left[item] = left.get(item, 0) + units
    return hours, left


def sold_per_day(left, hours, regional, sale_rate, scale):
    """Units of an item sold per day in one house. Units that left the house were sold,
    expired or cancelled; TSM's sale rate says what share of auctions end in a sale.
    The regional figure, cut to the house's size, fills in for the hours not watched."""
    if regional is None or sale_rate is None:
        return None
    days = hours / 24
    return (left * sale_rate + regional * scale * PRIOR_DAYS) / (days + PRIOR_DAYS)


# What is kept of every item of a house; the last two are TSM's regional values.
HOUSE_FIELDS = ("id", "mkt", "minp", "med", "qty", "sold_per_day", "sale_rate")


def fetch_house(region, set_key, faction, item_meta):
    """Every item of one house but the random-suffix variants ("of the Bear")."""
    data = get_json(f"{API}/items?region={region}&set={set_key}&faction={faction}")
    col = {name: index for index, name in enumerate(data["fields"])}
    rows = []
    for row in data["rows"]:
        item = row[col["id"]]
        if row[col["bkey"]]:
            continue
        rows.append([row[col[field]] for field in HOUSE_FIELDS])
        item_meta[str(item)] = [row[col["name"]], row[col["q"]], row[col["cls"]], row[col["sub"]]]
    return {"ts": data["ts"], "scanned": data.get("scanned"), "house": data["house"], "rows": rows}


def render_recipes(recipes, item_meta, wanted_ids, now):
    out = [
        f"-- {CREDIT}, {HOME}",
        "-- Generated by tools/update_prices.py. Do not edit: it is overwritten.",
        "CraftMargin_Recipes = {",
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
    out.append("-- name, quality, item class, item subclass")
    out.append("items = {")
    for item in sorted(wanted_ids):
        meta = item_meta.get(str(item))
        if meta:
            out.append(
                f"  [{item}]={{{lua_string(meta[0])},{lua_number(meta[1])},"
                f"{lua_number(meta[2])},{lua_number(meta[3])}}},"
            )
    out.append("},")
    out.append("}")
    return "\n".join(out) + "\n"


def house_data(house, record):
    """A house's items as the addon reads them: id:market value:lowest buyout:median:
    units listed:sold per day in this house."""
    hours, left = watched(record)
    entries = []
    for item, market, lowest, median, listed, regional, sale_rate in house["rows"]:
        sold = sold_per_day(left.get(str(item), 0), hours, regional, sale_rate, house["scale"])
        entries.append(":".join(compact(value) for value in (item, market, lowest, median, listed, sold)))
    return ";".join(entries)


def render_prices(houses, sales, now):
    out = [
        f"-- {CREDIT}, {HOME}",
        "-- Generated by tools/update_prices.py. Do not edit: it is overwritten.",
        "-- data: id:market value:lowest buyout:median:units listed:sold per day; copper per unit.",
        "-- watched: the hours of scans the sold per day of a house is counted from.",
        "CraftMargin_Prices = {",
        f"generated = {now},",
        f"credit = {lua_string(CREDIT)},",
        f"home = {lua_string(HOME)},",
        "houses = {",
    ]
    for key in sorted(houses):
        h = houses[key]
        out.append(
            f"  [{lua_string(key)}] = {{ region = {lua_string(h['region'])}, "
            f"ruleset = {lua_string(h['ruleset'])}, label = {lua_string(h['label'])}, "
            f"faction = {lua_string(h['faction'])}, house = {h['house']}, ts = {h['ts']}, "
            f"scanned = {lua_number(h['scanned'])}, fetched = {h['fetched']}, n = {len(h['rows'])}, "
            f"watched = {watched(sales.get(key, {}))[0]},"
        )
        out.append(f"    data = {lua_string(house_data(h, sales.get(key, {})))} }},")
    out.append("},")
    out.append("}")
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--wow-dir", default=os.environ.get("CRAFTMARGIN_WOW_DIR") or saved_wow_dir(),
                        help="the _forever_ folder of the WoW install")
    parser.add_argument("--out", help="folder for Recipes.lua, Prices.lua and Sources.lua "
                        "(default: <wow-dir>/Interface/AddOns/CraftMargin/Data)")
    parser.add_argument("--region", choices=("us", "eu"), help="default: from WTF/Config.wtf")
    parser.add_argument("--all-houses", action="store_true",
                        help="fetch every auction house of the region, not only your characters'")
    parser.add_argument("--force", action="store_true", help="refetch even if nothing new was published")
    parser.add_argument("--if-playing", action="store_true",
                        help="do nothing unless WoW: Forever or Battle.net is running")
    args = parser.parse_args()

    if args.if_playing and not game_is_running():
        return 0

    if not args.wow_dir:
        print("Where is the game? Pass --wow-dir, or run tools/install.sh once.", file=sys.stderr)
        return 2
    wow_dir = Path(args.wow_dir)
    if not wow_dir.is_dir():
        print(f"WoW folder not found: {wow_dir}", file=sys.stderr)
        return 2
    out_dir = Path(args.out) if args.out else wow_dir / "Interface" / "AddOns" / "CraftMargin" / "Data"
    cache_dir = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "craftmargin"
    cache_dir.mkdir(parents=True, exist_ok=True)
    now = int(time.time())
    install_sources(out_dir)
    region = args.region or detect_region(wow_dir)

    houses_path = cache_dir / f"houses-{region}.json"
    houses = read_json(houses_path, {})
    sales_path = cache_dir / f"sales-{region}.json"
    sales = read_json(sales_path, {})
    prices_file = out_dir / "Prices.lua"
    recipes_file = out_dir / "Recipes.lua"
    recorded = set() if args.all_houses else {
        key for key in wanted_houses(wow_dir, now) if key.startswith(region + "-")
    }

    # Nothing to ask for until the next publish is due: every house we want is in the
    # cache, none is an hour old, and the files are in place.
    expected = recorded or set(houses)
    current = {key for key, house in houses.items() if house.get("v") == CACHE_VERSION}
    recipes_age = now - read_json(cache_dir / "recipes.json", {"fetched": 0})["fetched"]
    if (not args.force and not args.all_houses and expected and expected <= current
            and now < min(next_scan_due(houses[key]) for key in expected)
            and recipes_age < RECIPES_MAX_AGE and prices_file.exists() and recipes_file.exists()):
        due = time.strftime("%H:%M", time.localtime(min(next_scan_due(houses[key]) for key in expected)))
        print(f"prices are current; the next scan is due around {due}")
        return 0

    recipes = fetch_recipes(cache_dir, now, args.force)
    wanted_ids = recipe_items(recipes["recipes"])

    seed = read_json(Path(__file__).with_name("items_seed.json"), {})
    item_meta = {**seed, **read_json(cache_dir / "items.json", {})}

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
            house = fetch_house(region, s["set"], faction, item_meta)
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, KeyError) as error:
            failed.append(f"{key}: {error}")
            continue
        house.update(region=region, ruleset=ruleset, label=s["label"], faction=faction, fetched=now,
                     scale=regional_scale(s["listings"], faction), v=CACHE_VERSION)
        houses[key] = house
        sales[key] = track_sales(sales.get(key, {}), house["ts"],
                                 {str(row[0]): row[4] or 0 for row in house["rows"]})
        fetched.append(key)

    # Houses the player no longer uses fall out of the addon file.
    houses = {key: house for key, house in houses.items() if key in targets}
    sales = {key: record for key, record in sales.items() if key in targets}
    write_atomic(houses_path, json.dumps(houses, separators=(",", ":")))
    write_atomic(sales_path, json.dumps(sales, separators=(",", ":")))
    write_atomic(cache_dir / "items.json", json.dumps(item_meta, separators=(",", ":")))

    write_atomic(prices_file, render_prices(houses, sales, now))
    write_atomic(recipes_file, render_recipes(recipes, item_meta, wanted_ids | house_items(houses), now))

    scope = "your characters' houses" if recorded else f"every {region.upper()} house"
    print(f"{scope}: {len(targets)} tracked, {len(fetched)} refreshed"
          + (f" ({', '.join(fetched)})" if fetched else " (nothing new published)")
          + f"; {len(recipes['recipes'])} recipes -> {out_dir}")
    for line in failed:
        print(f"failed: {line}", file=sys.stderr)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
