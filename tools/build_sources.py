#!/usr/bin/env python3
"""Builds tools/recipe_sources.lua: where each recipe item comes from, and the skill
at which a trainer teaches each recipe.

Umbral Market says what a recipe item costs on the auction house but not where else to
get it. The AllTheThings addon (MIT licence) keeps a database of WoW: Forever that does:
which vendor sells it, for what currency and at what reputation, or what drops it. This
reads that database with tools/att_extract.lua and writes the answer per recipe item.
The names of zones, factions and currencies come from the game's own tables on
wago.tools. NPC names are not in the client; the addon asks the game for them.

Run it when AllTheThings has new data; update_prices.py copies the result to the addon.
It needs a Lua 5.1 interpreter: tests/run_tests.sh builds one.
"""
import argparse
import csv
import gzip
import io
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

import update_prices

ATT_REPO = "ATTWoWAddon/AllTheThings"
ATT_HOME = f"https://github.com/{ATT_REPO}"
ATT_DATABASE = "db/Camelot"  # Blizzard's internal name for WoW: Forever
WAGO = "https://wago.tools"
USER_AGENT = "Tradewinds-sources/1.0 (WoW: Forever trading addon companion)"

HORDE, ALLIANCE = 1, 2  # AllTheThings' "r" field
SIDE = {HORDE: "H", ALLIANCE: "A"}
# Reputation above Neutral 0 -> the game's standing number (FACTION_STANDING_LABEL4..8).
STANDING = {0: 4, 3000: 5, 9000: 6, 21000: 7, 42000: 8}
HOW_ORDER = ("vendor", "quest", "object", "item", "mail", "drop", "world")
MAX_NPCS = 3
MAX_SOURCES = 8
# In AllTheThings a dungeon is numbered by the retail Dungeon Journal, and a dungeon new in
# Forever, which that journal lacks, by its map.
FIRST_FOREVER_MAP = 1000


def download(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept-Encoding": "gzip"})
    with urllib.request.urlopen(request, timeout=180) as response:
        body = response.read()
        if response.headers.get("Content-Encoding") == "gzip":
            body = gzip.decompress(body)
    return body


def cached(path, url):
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        temp = path.with_name(path.name + ".tmp")
        temp.write_bytes(download(url))
        os.replace(temp, path)
    return path


def fetch_database(cache_dir):
    """The AllTheThings database at its newest commit; returns (folder, commit)."""
    commit = json.loads(download(f"https://api.github.com/repos/{ATT_REPO}/commits/master"))["sha"]
    folder = cache_dir / "att" / commit
    raw = f"https://raw.githubusercontent.com/{ATT_REPO}/{commit}/{ATT_DATABASE}"
    index = cached(folder / "Database.xml", f"{raw}/Database.xml").read_text(encoding="utf-8-sig")
    for line in index.splitlines():
        if '<Script file="' in line:
            name = line.split('<Script file="')[1].split('"')[0]
            cached(folder / name, f"{raw}/{name}")
    return folder, commit


def wago_table(cache_dir, name, build):
    """One of the game's tables, as rows of column -> text."""
    path = cached(cache_dir / "wago" / build / f"{name}.csv", f"{WAGO}/db2/{name}/csv?build={build}")
    return list(csv.DictReader(io.StringIO(path.read_text(encoding="utf-8"))))


def fetch_names(cache_dir):
    """Names by id from the game's tables; returns (names, the builds they are from)."""
    builds = json.loads(download(f"{WAGO}/api/builds"))
    forever, retail = builds["wowf"][0]["version"], builds["wow"][0]["version"]

    def table(name, build):
        return wago_table(cache_dir, name, build)

    names = {
        # Type 3 and up: a zone or a city, not a continent.
        "zone": {int(r["ID"]): r["Name_lang"] for r in table("UiMap", forever) if int(r["Type"]) >= 3},
        "map": {int(r["ID"]): r["MapName_lang"] for r in table("Map", forever)},
        "faction": {int(r["ID"]): r["Name_lang"] for r in table("Faction", forever)},
        "currency": {int(r["ID"]): r["Name_lang"] for r in table("CurrencyTypes", forever)},
        # Retail splits Dire Maul and Stratholme into wings: "Stratholme - Main Gate".
        "journal": {int(r["ID"]): r["Name_lang"].split(" - ")[0] for r in table("JournalInstance", retail)},
    }
    return names, {"forever": forever, "retail": retail}


def stations_of(requirements, focus_objects, spells):
    """The station each recipe needs, by spell: an Anvil, a Forge, or one of WoW: Forever's
    own such as the Fermenter. requirements: rows of SpellCastingRequirements; focus_objects:
    rows of SpellFocusObject; spells: the recipes' spells. Recipes needing none are left out."""
    names = {int(row["ID"]): row["Name_lang"] for row in focus_objects}
    stations = {}
    for row in requirements:
        spell, focus = int(row["SpellID"]), int(row["RequiresSpellFocus"] or 0)
        if spell in spells and focus in names:
            stations[spell] = names[focus]
    return stations


def starters_of(abilities, spells):
    """The recipes the game teaches with the profession, by spell: skill -> the skill they
    come at. abilities: rows of SkillLineAbility, where AcquireMethod 1 is learned on reaching
    the skill (MinSkillLineRank, 1 for all of them): Linen Bandage, Smelt Copper, Rough
    Sharpening Stone. spells: the trainer recipes' spells."""
    return {int(row["Spell"]): int(row["MinSkillLineRank"]) for row in abilities
            if row["AcquireMethod"] == "1" and int(row["Spell"]) in spells}


def cooldowns_of(cooldowns, spells):
    """The cooldown of each recipe that has one, in seconds, by spell: Transmute: Iron to
    Gold can be made once an hour, Arcanite once in about two days. cooldowns: rows of
    SpellCooldowns; spells: the recipes' spells."""
    found = {}
    for row in cooldowns:
        spell = int(row["SpellID"])
        milliseconds = max(int(row["RecoveryTime"] or 0), int(row["CategoryRecoveryTime"] or 0))
        if spell in spells and milliseconds > 0:
            found[spell] = max(found.get(spell, 0), milliseconds // 1000)
    return found


def extract(lua, database, item_ids, work_dir):
    """Runs att_extract.lua; returns one dict per place an item is found, the skill at which
    each recipe is learned, by spell, and the quests items start."""
    ids_file = work_dir / "recipe_items.txt"
    ids_file.parent.mkdir(parents=True, exist_ok=True)
    ids_file.write_text("\n".join(str(item) for item in sorted(item_ids)), encoding="utf-8")
    script = Path(__file__).with_name("att_extract.lua")
    result = subprocess.run([lua, str(script), str(database), str(ids_file)],
                            check=True, capture_output=True, text=True)
    found, learned, quests = [], {}, []
    for line in result.stdout.splitlines():
        entry = json.loads(line)
        if "quest" in entry:
            quests.append(entry)
        elif "spell" in entry:
            # Listed in several places, a recipe has one level; take the lowest if they differ.
            learned[entry["spell"]] = min(entry["learnedAt"], learned.get(entry["spell"], entry["learnedAt"]))
        else:
            found.append(entry)
    return found, learned, quests


WRIT = "Craftsman's Writ: "
# A writ's tier is the level its quest needs: Journeyman writs none, Expert 20, Artisan 35.
WRIT_TIERS = {None: "Journeyman", 20: "Expert", 35: "Artisan"}


def writs_of(quests, item_names, zone_names):
    """What each Craftsman's Writ asks for: {writ item: {"item", "count", "quest", "npc",
    "place", "tier"}}. A writ starts a quest that takes one crafted item (200 for ammunition)
    to a customer. quests: as extract gives them; item_names: item id -> name, to tell a
    writ by its name; zone_names: map id -> zone."""
    writs = {}
    for quest in quests:
        cost = [entry for entry in quest.get("cost") or [] if entry[0] == "i"]
        for starter in quest["starters"]:
            if not item_names.get(starter, "").startswith(WRIT) or len(cost) != 1:
                continue
            writ = {"item": cost[0][1], "count": cost[0][2], "quest": quest["quest"],
                    "npc": (quest.get("crs") or [None])[0], "place": zone_names.get(quest.get("map")),
                    "tier": WRIT_TIERS.get(quest.get("lvl"))}
            writs[starter] = {key: value for key, value in writ.items() if value is not None}
    return writs


def place_of(chain, names):
    """The zone or dungeon nearest to the item in its chain."""
    for node in reversed(chain):
        if node["kind"] == "Instance":
            # Its own name, not the zone its entrance is in.
            table = names["journal"] if node["id"] < FIRST_FOREVER_MAP else names["map"]
            if node["id"] in table:
                return table[node["id"]]
            continue
        # A heading such as Timbermaw Hold lists the zones it spans.
        for map_id in [node.get("map")] + (node.get("maps") or [] if node["kind"] == "CustomHeader" else []):
            if map_id in names["zone"]:
                return names["zone"][map_id]
        if node["kind"] == "Map":
            name = names["zone"].get(node["id"]) or names["map"].get(node["id"])
            if name:
                return name
    return None


def classify(found, names):
    """One place an item is found -> a source for the addon, or None when it tells nothing."""
    chain = found["chain"]
    leaf, parents = chain[-1], chain[:-1]
    # u: never in the game, or removed from it.
    if any(node.get("u") for node in chain) or found["category"] == "Craftables":
        return None
    headers = {node.get("constant") or node.get("name") for node in parents if node["kind"] == "CustomHeader"}

    def nearest(kind):
        return next((node for node in reversed(parents) if node["kind"] == kind), None)

    npc, quest, encounter, thing = nearest("NPC"), nearest("Quest"), nearest("Encounter"), nearest("Object")
    container = nearest("Item")
    common = next((node for node in parents if node.get("constant") == "COMMON_VENDOR_ITEMS"), None)
    priced = leaf.get("cost") or leaf.get("minReputation") or (npc and (npc.get("cost") or npc.get("minReputation")))

    source = {}
    seller = None
    if quest:
        source["how"] = "quest"
        source["quest"] = quest["id"]
        source["npcs"] = (quest.get("qgs") or [])[:1]
    elif common:
        source["how"] = "vendor"
        source["common"] = True
        source["npcs"] = (common.get("crs") or [])[:MAX_NPCS]
    elif npc and ("VENDORS" in headers or priced):
        source["how"] = "vendor"
        source["npcs"] = [npc["id"]]
        seller = npc
    elif thing:
        source["how"] = "object"
        source["name"] = thing.get("name")
        seller = thing
    elif "MINIMAP_TRACKING_MAILBOX" in headers:
        source["how"] = "mail"
    elif encounter or npc:
        source["how"] = "drop"
        boss = npc["id"] if npc else encounter.get("npcID")
        source["npcs"] = [boss] if boss else (encounter.get("crs") or [])[:MAX_NPCS]
    elif "ZONE_DROPS" in headers or leaf.get("crs"):
        source["how"] = "drop"
        source["npcs"] = (leaf.get("crs") or [])[:MAX_NPCS]
    elif "TREASURES" in headers:
        source["how"] = "object"
    elif found["category"] == "WorldDrops":
        source["how"] = "world"
    elif container:
        source["how"] = "item"
        source["item"] = container["id"]
    else:
        return None

    side = next((node["r"] for node in reversed(chain) if node.get("r") in SIDE), None)
    if side:
        source["side"] = SIDE[side]
    place = place_of(chain, names)
    if place:
        source["place"] = place
    event = next((node.get("name") for node in reversed(parents)
                  if node["kind"] == "CustomHeader" and node.get("e") and node.get("constant", "").endswith("_HEADER")), None)
    if event:
        source["event"] = event

    if source["how"] in ("vendor", "object"):
        cost = []
        for kind, what, count in leaf.get("cost") or (seller or {}).get("cost") or []:
            if kind == "c" and what in names["currency"]:
                cost.append(["c", what, names["currency"][what], count])
            elif kind == "i":
                cost.append(["i", what, count])
        if cost:
            source["cost"] = cost
    reputation = leaf.get("minReputation") or (seller or quest or {}).get("minReputation")
    if reputation:
        faction, standing = reputation
        source["rep"] = [faction, names["faction"][faction], STANDING[standing]]
    if leaf.get("isLimited"):
        source["limited"] = True
    return {key: value for key, value in source.items() if value not in (None, [])}


def sources_by_item(found_list, names):
    items = {}
    for found in found_list:
        source = classify(found, names)
        if source and source not in items.setdefault(found["item"], []):
            items[found["item"]].append(source)
    for item, sources in items.items():
        sources.sort(key=lambda s: (HOW_ORDER.index(s["how"]), s.get("side", ""), s.get("place", "")))
        del sources[MAX_SOURCES:]
    return {item: sources for item, sources in items.items() if sources}


def lua_value(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, str):
        return update_prices.lua_string(value)
    if isinstance(value, dict):
        return "{" + ",".join(f"{key}={lua_value(item)}" for key, item in value.items()) + "}"
    return "{" + ",".join(lua_value(item) for item in value) + "}"


CRATE_FILLS = Path(__file__).with_name("crate_fills.json")
CRATE_TIERS = ("Apprentice", "Journeyman", "Expert", "Artisan")
# Crates of what is gathered pay half the Merchant's Favor of those of what is crafted.
GATHERED = ("Herbs", "Ore", "Textiles", "Curiosities")
DUMMY_EFFECT = "3"


def crates_of(fills, item_names, links, item_effects, spell_effects):
    """What fills each Waylaid Crate: {crate item: {"tier", "gathered", "fills": [[item, count],
    ...]}}. fills: crate name -> [[item name, count], ...], as crate_fills.json has them;
    item_names: item id -> name; links, item_effects, spell_effects: rows of the game's
    ItemXItemEffect, ItemEffect and SpellEffect. A crate's use is its Stock Crate spell, which
    lists one count for each way to fill it but not the item: the counts must match the list's,
    in order, or the list is out of date and this raises ValueError."""
    ids = {}
    for item, name in item_names.items():
        ids.setdefault(name, []).append(item)

    def item_named(name):
        found = ids.get(name, [])
        if len(found) != 1:
            raise ValueError(f"{len(found)} items are named {name!r}")
        return found[0]

    spell_of_effect = {int(row["ID"]): int(row["SpellID"]) for row in item_effects}
    spell_of_item = {int(row["ItemID"]): spell_of_effect.get(int(row["ItemEffectID"])) for row in links}
    counts = {}
    for row in spell_effects:
        if row["Effect"] == DUMMY_EFFECT:
            counts.setdefault(int(row["SpellID"]), []).append((int(row["EffectIndex"]), round(float(row["EffectBasePointsF"]))))
    crates = {}
    for name, options in fills.items():
        if name.startswith("_"):
            continue
        crate = item_named(name)
        listed = [count for _, count in sorted(counts.get(spell_of_item.get(crate), []))]
        if listed != [count for _, count in options]:
            raise ValueError(f"{name}: the game's Stock Crate counts are {listed}, crate_fills.json says "
                             f"{[count for _, count in options]}")
        kind = name.split()[-1]
        crates[crate] = {"tier": next(tier for tier in CRATE_TIERS if tier in name.split()),
                         "gathered": kind in GATHERED,
                         "fills": [[item_named(item), count] for item, count in options]}
    return crates


NO_DISENCHANT = 0x8000  # Flags_0 of ItemSparse
WEAPON, ARMOR = 2, 4
# The disenchant brackets the addon's table of results is written for (Disenchant.lua):
# (class, quality, lowest item level, highest), as the game's ItemDisenchantLoot has them.
BRACKETS = {(kind, 2, low, high) for kind in (WEAPON, ARMOR) for low, high in
            ((5, 15), (16, 20), (21, 25), (26, 30), (31, 35), (36, 40), (41, 45), (46, 50), (51, 55),
             (56, 60), (61, 99))}
BRACKETS |= {(kind, 3, low, high) for kind, _, low, high in BRACKETS}
BRACKETS |= {(kind, 4, low, high) for kind in (WEAPON, ARMOR) for low, high in
             ((40, 45), (46, 50), (51, 55), (56, 60), (61, 99))}


def no_disenchant_of(items, sparse, loot):
    """Gear of a disenchantable quality that the game's flags say cannot be disenchanted.
    The game's tables lack most old items, so this is what is known not to be, never a
    list of what is. Fails when the game's brackets are not the ones the addon knows."""
    brackets = {(int(r["Class"]), int(r["Quality"]), int(r["MinLevel"]), int(r["MaxLevel"])) for r in loot}
    if brackets != BRACKETS:
        raise ValueError(f"ItemDisenchantLoot changed: new {sorted(brackets - BRACKETS)}, "
                         f"gone {sorted(BRACKETS - brackets)}; update Disenchant.lua and BRACKETS")
    item_class = {int(r["ID"]): int(r["ClassID"]) for r in items}
    return sorted(int(row["ID"]) for row in sparse
                  if item_class.get(int(row["ID"])) in (WEAPON, ARMOR) and int(row["OverallQualityID"]) in (2, 3, 4)
                  and int(row["Flags_0"]) & NO_DISENCHANT)


def render(items, learn_at, commit, builds, now, stations=None, cooldowns=None, writs=None, crates=None,
           no_disenchant=None, starters=None):
    out = [
        f"-- Where recipe items come from. From the AllTheThings database, {ATT_HOME}",
        "-- (MIT License, Copyright (c) 2026 AllTheThings WoW Addon),",
        f"-- commit {commit}. Names from the game's tables on wago.tools:",
        f"-- WoW: Forever {builds['forever']}, retail {builds['retail']} for the old dungeons.",
        "-- Generated by tools/build_sources.py. Do not edit: it is overwritten.",
        "Tradewinds_Sources = {",
        f"generated = {int(now)},",
        'credit = "Recipe sources from AllTheThings",',
        f"home = {lua_value(ATT_HOME)},",
        "-- how: vendor, quest, object, item, mail, drop or world. side: A or H when only one",
        "-- faction can use it. npcs: who sells, gives or drops it. cost: {\"c\", currency id, name,",
        "-- amount} or {\"i\", item id, amount}. rep: {faction id, name, standing 4 to 8}.",
        "items = {",
    ]
    for item in sorted(items):
        out.append(f"  [{item}]={lua_value(items[item])},")
    out += ["},", "-- Trainer recipes: spell -> profession skill needed to learn it.", "learnAt = {"]
    out += [f"  [{spell}]={learn_at[spell]}," for spell in sorted(learn_at)]
    out += ["},", "-- Recipes the game teaches with the profession: spell -> the skill they come at, from",
            "-- the game's tables.", "starters = {"]
    out += [f"  [{spell}]={skill}," for spell, skill in sorted((starters or {}).items())]
    out += ["},", "-- Recipes made at a station: spell -> the station, from the game's tables.", "stations = {"]
    out += [f"  [{spell}]={lua_value(name)}," for spell, name in sorted((stations or {}).items())]
    out += ["},", "-- Recipes with a cooldown: spell -> seconds, from the game's tables.", "cooldowns = {"]
    out += [f"  [{spell}]={seconds}," for spell, seconds in sorted((cooldowns or {}).items())]
    out += ["},", "-- Craftsman's Writs: writ item -> the item and count its quest asks for, the quest, the",
            "-- customer (an NPC), where they are, and the tier.", "writs = {"]
    out += [f"  [{writ}]={lua_value(fields)}," for writ, fields in sorted((writs or {}).items())]
    out += ["},", "-- Waylaid Crates: crate item -> its tier, whether it holds what is gathered, and the",
            "-- ways to fill it, any one of them: { item, count }.", "crates = {"]
    out += [f"  [{crate}]={lua_value(fields)}," for crate, fields in sorted((crates or {}).items())]
    out += ["},", "-- Gear the game's flags say cannot be disenchanted.", "noDisenchant = {"]
    ids = list(no_disenchant or [])
    out += ["  " + ",".join(f"[{item}]=true" for item in ids[i:i + 10]) + "," for i in range(0, len(ids), 10)]
    out += ["},", "}", ""]
    return "\n".join(out)


def find_lua():
    built = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "tradewinds/lua-5.1.5/src/lua"
    return shutil.which("lua5.1") or (str(built) if built.exists() else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--lua", default=find_lua(), help="a Lua 5.1 interpreter")
    parser.add_argument("--out", default=str(Path(__file__).with_name("recipe_sources.lua")))
    args = parser.parse_args()
    if not args.lua:
        sys.exit("No Lua 5.1 found: run tests/run_tests.sh once to build one, or pass --lua.")

    now = time.time()
    cache_dir = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "tradewinds"
    recipes = update_prices.fetch_recipes(cache_dir, now, False)["recipes"]
    item_ids = {item for recipe in recipes for item in recipe.get("taught_by") or []}

    database, commit = fetch_database(cache_dir)
    names, builds = fetch_names(cache_dir)
    found, learned, quests = extract(args.lua, database, item_ids, cache_dir / "att")
    items = sources_by_item(found, names)
    # Umbral Market has the level of every recipe an item teaches; only the trainer's are missing.
    trainer_spells = {recipe["spell"] for recipe in recipes if not recipe.get("taught_by")}
    learn_at = {spell: level for spell, level in learned.items() if spell in trainer_spells}
    spells = {recipe["spell"] for recipe in recipes}
    stations = stations_of(wago_table(cache_dir, "SpellCastingRequirements", builds["forever"]),
                           wago_table(cache_dir, "SpellFocusObject", builds["forever"]), spells)
    cooldowns = cooldowns_of(wago_table(cache_dir, "SpellCooldowns", builds["forever"]), spells)
    starters = starters_of(wago_table(cache_dir, "SkillLineAbility", builds["forever"]), trainer_spells)
    # Writs are told by name, from the item names the price updater keeps.
    item_names = {int(item): meta[0] for item, meta in update_prices.read_json(cache_dir / "items.json", {}).items() if meta}
    writs = writs_of(quests, item_names, names["zone"])
    crates = crates_of(json.loads(CRATE_FILLS.read_text(encoding="utf-8")), item_names,
                       wago_table(cache_dir, "ItemXItemEffect", builds["forever"]),
                       wago_table(cache_dir, "ItemEffect", builds["forever"]),
                       wago_table(cache_dir, "SpellEffect", builds["forever"]))
    no_disenchant = no_disenchant_of(wago_table(cache_dir, "Item", builds["forever"]),
                                   wago_table(cache_dir, "ItemSparse", builds["forever"]),
                                   wago_table(cache_dir, "ItemDisenchantLoot", builds["forever"]))
    update_prices.write_atomic(Path(args.out),
                               render(items, learn_at, commit, builds, now, stations, cooldowns, writs, crates,
                                      no_disenchant, starters))

    kinds = {}
    for sources in items.values():
        kinds[sources[0]["how"]] = kinds.get(sources[0]["how"], 0) + 1
    summary = ", ".join(f"{count} {how}" for how, count in sorted(kinds.items(), key=lambda kv: -kv[1]))
    print(f"{len(items)} of {len(item_ids)} recipe items have a source ({summary}); "
          f"learn level for {len(learn_at)} of {len(trainer_spells)} trainer recipes, "
          f"{len(starters)} of them come with the profession; "
          f"{len(stations)} of {len(recipes)} recipes need a station, {len(cooldowns)} have a cooldown; "
          f"{len(writs)} Craftsman's Writs, {len(crates)} Waylaid Crates, "
          f"{len(no_disenchant)} items that cannot be disenchanted -> {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
