# CraftMargin

A World of Warcraft: Forever addon that shows what is worth crafting. For every
recipe of a profession it lists the reagent cost, the sale price, the auction
deposit, the profit per craft, the margin, how many sell per day and how many
are listed. Type `/cm` in game.

A second tab, **Blackwater**, compares your faction's auction house with the
neutral one item by item: the price in each, where to buy, and what carrying it
across earns after the cut and the deposit. `/cm bw` opens it.

Auction prices are **Data by [Umbral Market](https://umbralmarket.com/forever)**.
Where recipe items come from is from the
[AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) database (MIT License).

## Install

```sh
tools/install.sh --timer
```

This copies `CraftMargin/` into the game's `Interface/AddOns` folder, fetches
prices once, and enables a systemd user timer that keeps them fresh. Restart the
game client after the first install so it finds the new addon.

`tools/install.sh` without `--timer` only copies and fetches once.
`tools/install.sh --no-timer` removes the timer.

The first time, say where the game is; it is remembered after that:

```sh
CRAFTMARGIN_WOW_DIR="/path/to/World of Warcraft/_forever_" tools/install.sh --timer
```

## How prices reach the game

An addon cannot reach the web, so `tools/update_prices.py` runs outside the game
and writes two Lua files into the installed addon's `Data/` folder. The game
reads them at login and on `/reload`.

- `Recipes.lua`: every recipe with its reagents, refetched once a day.
- `Prices.lua`: market value, lowest buyout, median, units listed and sales per
  day for every reagent and crafted item, per auction house.

The timer runs the updater every 10 minutes, whether or not the game is on. It
asks Umbral Market for a house only when a new scan has been published. Blizzard publishes on the hour and Umbral Market has the
scan about 25 minutes later, so prices in game are between half an hour and an
hour and a half old. Type `/reload` in game to pick up a new scan; the bottom of
the window shows how old the prices are and when the next scan is due.

Forever has one auction house per region, realm ruleset and faction (plus the
neutral Blackwater). The addon works out yours from the region, the realm's
PvP and RP rules and your character's faction, and records it in its saved
variables. The updater reads that and fetches only the houses your characters
use, plus Blackwater for the same realms. Before the addon has run once, it
fetches every house of your region.

## What the numbers mean

- **Reagents**: the cheapest way to get each reagent: the auction house, a
  vendor, or crafting it with the same profession. Vendor prices come from
  merchants you have visited, with the usual prices of common vendor reagents
  (vials, thread, flux, dyes) as a fallback. Right-click a reagent in the
  breakdown to set your own price, for example for materials you farm.
- **Deposit**: a share of what a vendor pays for the item, by auction length:
  5%, 20% and 60% for 2, 8 and 24 hours, five times that at Blackwater.
- **Profit**: sale price times the amount made, minus the house's cut (5%, or
  15% at Blackwater), minus the deposit, minus the reagents.
- **Margin**: profit as a share of the reagent cost.
- **Sold/day**: units sold per day in this auction house; see
  [Sold per day](#sold-per-day).
- **Skill**: the profession skill needed to learn the recipe. Umbral Market has
  it for recipes an item teaches; for a trainer's it is AllTheThings' level, and
  failing that a guess of 20 below the skill at which the recipe turns yellow.
- **Sold/listed**: sold per day divided by the units listed now. Above 1, what is
  listed sells within a day; well below 1, the market is crowded. Its colour is
  where it stands among the profession's recipes: grey for the bottom quarter,
  then green, blue, purple, and orange for the top 5%.

Sale price basis, auction length, which auction house, and the filters are under
**Options** in the window, and so is **Columns**, which switches any column but
the recipe's name on or off. **Max skill** and **Learned only** at the top narrow
the list to what a character can learn, or has learned.

## The Blackwater tab

Every item listed in both your faction's house and Blackwater, with:

- **the price in each** and the **difference** (how much dearer or cheaper
  Blackwater is);
- **Buy in**: the house to buy in for the profit shown; the other is where to sell;
- **Profit** per unit: the sale after that house's cut (5%, or 15% at Blackwater)
  and the deposit, minus the price where you buy; and the **margin** on that price;
- **Sold** per day and units **listed**, each for both houses. The "sells daily"
  filter looks at the house you would sell in.

The dropdown fixes the direction, or leaves it to whichever earns more. Options
has the price basis and auction length it shares with the crafting tab, filters
for profitable trades and items that sell daily, and its own columns. Both
prices are the chosen basis, so a single cheap or overpriced listing can make a
trade look better than it is: check the units listed.

The updater fetches Blackwater along with every house your characters use, and
keeps every item of a house, not only crafting materials.

## Sold per day

The price source's own figure is TradeSkillMaster's average for one auction
house of the region: the same number for every house, which is far too high for
Blackwater. So the updater counts per house instead. Each hourly scan, the units
of an item that are gone since the scan before were sold, expired or cancelled;
times TSM's sale rate (the share of auctions that end in a sale) that is the
units sold. It keeps a week of this.

Until it has watched a house for a while it leans on the regional figure, which
weighs as much as one day of watching; Blackwater's is cut to its size against
the two faction houses. Hover the column for how many hours have been counted.
It is still an estimate: something bought and relisted within the hour is
missed, and the sale rate is a regional value.

Counting needs scans in a row, so the timer runs whether or not the game is on:
one request per house per hourly scan.

## Where a recipe comes from

The breakdown of a recipe names the item that teaches it, what that item costs
and where to get it: the vendor and zone, the currency and reputation it needs
(green or red by your standing), the creature or dungeon that drops it, or the
quest. Hover the recipe item for every source, the other faction's included.

That list is `tools/recipe_sources.lua`, which the updater copies to
`Data/Sources.lua`. Rebuild it when AllTheThings has new data:

```sh
tools/build_sources.py
```

It runs the AllTheThings database of Forever through `tools/att_extract.lua`
under Lua 5.1 and takes zone, faction and currency names from the game's tables
on wago.tools. The client has no table of NPC names, so the addon asks the game
for a vendor's name the first time it shows one and remembers the answer.

## Tests

```sh
tests/run_tests.sh
```

Runs the addon under Lua 5.1 against a hand-computed fixture and against the
installed data files, the updater's unit tests, and the sources tooling against
a cut-down AllTheThings database. Lua 5.1 is built under
`~/.cache/craftmargin` on first use. The window itself is exercised through a
stand-in for the game's frame API (`tests/wow_stub.lua`), which checks the
addon's own logic but cannot show how it looks: that needs the game.
