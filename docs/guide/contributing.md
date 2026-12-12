# Contributing

## Running it locally

You need Linux with systemd, Python 3, `rsync`, a C compiler (the tests build
Lua 5.1) and World of Warcraft: Forever installed.

```sh
git clone https://github.com/WolffM/hadoku-tradewinds
cd hadoku-tradewinds
TRADEWINDS_WOW_DIR="/path/to/World of Warcraft/_forever_" tools/install.sh --timer
```

`tools/install.sh` is also how a change reaches the game: it copies
`Tradewinds/` into `Interface/AddOns` and runs the updater once. Type `/reload`
in game afterwards. A change to the `.toc` needs the game restarted. The game
path is remembered in `~/.config/tradewinds/wow_dir`.

| Command                            | What it does                                              |
| ---------------------------------- | --------------------------------------------------------- |
| `tools/install.sh`                 | Copy the addon into the game, fetch prices once           |
| `tools/install.sh --timer`         | The same, and install the two-minute systemd user timer   |
| `tools/install.sh --no-timer`      | Remove the timer                                          |
| `tools/update_prices.py --force`   | Fetch every tracked house again now                       |
| `tools/build_sources.py`           | Rebuild `tools/recipe_sources.lua` from AllTheThings      |
| `tests/run_tests.sh`               | Every test, the installed copy's data included            |
| `tests/run_tests.sh --fixture-only`| The tests that need no installed game: what CI runs       |

## Architecture

An addon cannot open a connection, so everything it knows arrives as Lua files
that a program outside the game writes.

```mermaid
flowchart LR
  umbral[Umbral Market API] -->|one request per house per scan| updater[tools/update_prices.py]
  saved[SavedVariables: houses my characters use] --> updater
  att[AllTheThings database] --> sources[tools/build_sources.py]
  wago[wago.tools name tables] --> sources
  sources --> list[tools/recipe_sources.lua]
  list --> updater
  updater --> data[Data/Prices.lua, Recipes.lua, Sources.lua]
  data -->|login or /reload| addon[Tradewinds addon]
  addon --> saved
  player[Player: the Linux line, or Tradewinds prices in the Start menu] --> updater
  timer[Optional: systemd timer every 2 min, or the exe's watcher, while the game runs] --> updater
```

The addon records which auction houses its characters use in its saved
variables. The updater reads that, fetches those houses and the Blackwater of
each, and writes three files into the installed addon's `Data/` folder. The
game reads them at login and on `/reload`.

| Path                         | What it is                                                                     |
| ---------------------------- | ------------------------------------------------------------------------------ |
| `Tradewinds/Core.lua`       | Saved variables, which house is yours, vendor prices, names asked of the game  |
| `Tradewinds/Market.lua`     | Prices per house, reagent costs, cut and deposit, the list of recipes          |
| `Tradewinds/Widgets.lua`    | Number formatting and the sortable list every tab is built from                |
| `Tradewinds/UI.lua`         | The window, its tabs (two optional), the crafting page and the breakdown, the options page |
| `Tradewinds/Transfer.lua`   | The Blackwater page: the comparison and its list                               |
| `Tradewinds/Holdings.lua`   | The Holdings page: reading bags and banks, and the list against usual prices   |
| `Tradewinds/History.lua`    | The History page: listings as posted, crafts as made, the rest from the mail   |
| `Tradewinds/Trades.lua`     | The History page's Trades view: the history replayed into sales against cost   |
| `Tradewinds/Speculation.lua` | The Speculation page: cheap reagents of dear goods, their room and volume     |
| `Tradewinds/Advance.lua`    | The Crafting tab's Advance page: the cheapest way up a profession, step by step |
| `Tradewinds/Writs.lua`      | The Writs page: each Craftsman's Writ, its price and what filling it costs     |
| `Tradewinds/Crates.lua`     | The Crates page: each Waylaid Crate, its cheapest fill, its cost per Favor     |
| `Tradewinds/Disenchant.lua` | The Disenchant page: what disenchanting gives by quality and item level, against price |
| `Tradewinds/Twink.lua`      | The Twink page: gear a class can wear under a level cap, scored from the game's stats, and consumables |
| `Tradewinds/Tooltip.lua`    | Auction price (scan or seen live) in item tooltips; the Buy Now warning                  |
| `Tradewinds/Scan.lua`       | The full scan: every auction of the open house at once, priced as the scans do, into what was seen |
| `Tradewinds/Auction.lua`    | The Shopping, Selling and Cancelling tabs at the auction house, without Auctionator: their tabs and the page over the game's |
| `Tradewinds/Shopping.lua`   | The Shopping page: lists, searched one item at a time, and buying from the listings |
| `Tradewinds/Selling.lua`    | The Selling page: bag items, what is up for one, its price, and posting it     |
| `Tradewinds/Cancelling.lua` | The Cancelling page: your auctions, which are undercut, and cancelling them    |
| `Tradewinds/MinimapButton.lua` | The optional minimap button and the entry in the minimap's addon list: open the window or the options page |
| `tools/update_prices.py`     | Fetches houses and recipes, counts sales per house, writes `Data/*.lua`        |
| `tools/windows_updater.py`   | `TradewindsUpdater.exe`: finds the game, installs the addon, runs the addon's `Updater/update_prices.py` and shows what it fetched; optionally a logon task that fetches while the game runs |
| `tools/tradewinds_install.py` | Installs or updates the addon from the newest release and fetches once; the exe's install, and on Linux the one-line install, with `--auto` for its timer |
| `tools/build_sources.py`     | Recipe sources and Craftsman's Writs from AllTheThings, stations from the game's tables, crate fills checked against them, gear the game never disenchants, its disenchant brackets checked; writes `tools/recipe_sources.lua` |
| `tools/crate_fills.json`     | What fills each Waylaid Crate, from the guides; the game holds only the counts |
| `tools/att_extract.lua`      | Runs the AllTheThings database under Lua 5.1 inside a stand-in environment     |
| `tools/items_seed.json`      | Names of items no auction house lists, so reagents still have a name           |
| `tests/wow_stub.lua`         | A stand-in for the game's API that the Lua tests load the addon into           |

The updater keeps its state under `~/.cache/tradewinds` (on Windows
`%LOCALAPPDATA%\Tradewinds\cache`): the last answer per
house, and per house a week of how many units of each item left between two
snapshots in a row. Sold per day is worked out from that when `Prices.lua` is
written; `track_sales`, `add_scan` and `sold_per_day` in the updater are the whole
method. A snapshot is a publish, placed at when Umbral Market read it, or one of the
player's full scans, which `Scan.lua` saves as units per item in the saved variables
(`unitScans`) and the updater reads out of them (`saved_unit_scans`). The last 12
hours of snapshots are kept, so a scan saved only after the next publish still
splits the hour it was in: what left and was listed again within the hour then
counts. When new scans are all there is, the updater counts them and writes
`Prices.lua` from its cache, asking Umbral Market nothing.
It also keeps, per house, the price every item had at its last listing within
a week (`remember_prices`). Per faction house it keeps what every item usually
goes for (`usual_prices`, from the daily history) and how often it spiked
(`spike_prices`, from the same history). It also keeps what each item went for
week by week (`weekly_prices`), past the history's 30 days (`remember_weeks`). Every scan of a faction house adds to
its hourly ceilings (`track_ceilings`). Asked with `--archive-days N`, as
`tools/install.sh` does for 90 days, it also keeps every hourly answer whole in
`archive/<house>/<UTC day>/<hour>.json.gz` (`archive_snapshot`, read back with
`read_archive`), about 3 MB a day for two houses, so prices can be looked at
hour by hour past the seven days Umbral Market answers for one item. The
archive stays on the machine: Umbral Market's terms keep price data out of the
repository.

`Prices.lua` holds three lists per house, which `house_data` writes: the items
listed now, the random-suffix variants listed now, and prices of the past for
what only the house it is compared with has listed. Recipes are costed in the
first list only. The Blackwater page reads all three. A fourth list, `usual`,
holds the usual prices the Holdings page compares with, a fifth, `spikes`,
the spike days the Speculation page and item tooltips show, with how many were
gone the next day, and a sixth, `ceilings`, what the
hourly scans saw spike.

What a character holds lives in the addon's saved variables, never in the
updater, under the character's GUID: Forever has no realm names, only a surname
per character. `Holdings.lua` reads bags on every change, and a bank only between the
game's `BANKFRAME_OPENED` and `BANKFRAME_CLOSED`, because a closed bank reads
as empty.

The auction history lives there too, as a list of events. `History.lua` notes a
listing when the house confirms a post, and a sale, a purchase or a returned
auction when its money or items leave the mailbox after being asked for. Mail
is counted by kind, not followed: several auctions of one item at one price
leave mails that cannot be told apart. A mail settles the listing it can have
come from: an expired auction's mail the one whose length ran out when it was
sent, a sale's one up then at its price, and only after those the oldest still
open. Taken oldest first alone, a listing never heard of again took what came of
later ones and left those up. A craft is noted from
`UNIT_SPELLCAST_SUCCEEDED` for a spell the recipe data knows, with what each
reagent would have cost to buy at that moment. A sale to a vendor is noted from the merchant's buyback list
(`GetBuybackItemInfo`), what is new on it since it was last read; that list as
last read is saved per character, so a `/reload` notes nothing twice. A Waylaid Crate filled is noted
from its Stock Crate spell, which names neither the crate nor the goods. The
crate is the one in the bags whose use (`C_Item.GetItemSpell`) is the spell sent
(`UNIT_SPELLCAST_SENT`). The goods are what of its fills the bags hold fewer of
once the cast is done.

`Trades.lua` stores nothing. It replays the events oldest first: a purchase or a
craft adds a lot of units at a cost, and a craft or a sale takes units off the
oldest lots of the item, goods into a crate off the newest. Units a sale finds
no lot for are own stock, at an unknown cost. What is left of the lots is held, up to what the last seen bags,
banks and open listings have; the rest counts as used.

`Tooltip.lua` adds its lines through `TooltipDataProcessor` and watches the
auction house with `hooksecurefunc` on `AuctionHouseFrame:StartCommoditiesPurchase`,
after the game's own code has run. Its warning is a tooltip frame of its own,
anchored to the Buy Now dialog. Nothing of the game's purchase code is replaced
or written to, so an addon cannot taint it.

`Auction.lua` follows the same rule. Its tabs and page are frames of its own,
anchored to the game's auction house, never written into it. It hooks the game's
`SetDisplayMode` to step aside when one of the game's tabs is clicked, and
`SetPostItem` to take a bag item back for Selling. `Shopping.lua`,
`Selling.lua` and `Cancelling.lua` call `C_AuctionHouse` directly, from their own buttons, as the
game's frames do. When a post needs confirming, the game's own dialog asks;
`Selling.lua` hooks its `OnAccept` to confirm its own post. The recipes a character knows are
kept in `TradewindsDB.known`, by character GUID.

Two rules shape the code more than any other. The price source's terms allow
one whole-house request per house per hourly scan and no loops over single
items, so nothing may be built on a per-item call. A request answered with a
gateway error (502, 503 or 504) got no data, so it is asked again after a pause,
at most twice. And the game client here is
its own branch: interface 16001, the retail interface code with a classic
ruleset. Check a frame template or an API function in the `forever` branch of
[Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source) before using it.
[AGENTS.md](../../AGENTS.md) has the rest.

## Tests and gates

```sh
tests/run_tests.sh
```

It runs four things, in order:

1. The syntax of every Lua file.
2. The addon under Lua 5.1 against a hand-made fixture (`tests/test_addon.lua`,
   `tests/test_transfer.lua`, `tests/test_holdings.lua`,
   `tests/test_history.lua`, `tests/test_trades.lua`, `tests/test_tooltip.lua`,
   `tests/test_scan.lua`, `tests/test_speculation.lua`, `tests/test_writs.lua`,
   `tests/test_crates.lua`, `tests/test_disenchant.lua`, `tests/test_disenchanted.lua`,
   `tests/test_stocked.lua`, `tests/test_vendored.lua`, `tests/test_twink.lua`,
   `tests/test_advance.lua`).
3. The Python unit tests of the updater and of the sources tooling.
4. The addon against the data files of the installed copy
   (`tests/test_real_data.lua`).

The last one fails when the addon is not installed. `--fixture-only` leaves it
out, and is what `.github/workflows/ci.yml` runs on every push and pull request.

Expected numbers in the fixture tests are worked by hand, with the sum in a
comment beside each. The stand-in for the game's API accepts any template name
and draws nothing, so the tests cover what the addon computes and which widgets
it fills, not how the window looks. That needs the game.

## Releasing

A tag `v*` runs `.github/workflows/release.yml`. The
[BigWigs packager](https://github.com/BigWigsMods/packager) builds a zip from
`Tradewinds/` as `.pkgmeta` describes and attaches it to a GitHub release, with
the version taken from the tag. The same zip is attached again as
`Tradewinds.zip`, which the README's Download button links through
`releases/latest/download`. Once the TOC has a `## X-Curse-Project-ID`, it
uploads to CurseForge too, with the token in the repo's `CURSEFORGE_API_TOKEN`
secret. That secret is kept equal to the hadoku vault's item of the same name:
replace it through the vault's `rotate-secret CURSEFORGE_API_TOKEN`, never by
hand.

Before tagging, add the version's section to `CHANGELOG.md`, in words for
players. `.pkgmeta` names it as the changelog, so CurseForge and the GitHub
release show it instead of the commit log. The CurseForge page itself (summary,
description, logo, categories) does not come from a release: it is kept in
`docs/curseforge/` and pasted into the project's settings by hand. The
description is written to outlast releases, so a release's news goes in the
changelog and the page stays as it is.

An addon cannot reach the web, so the zip carries data of its own.
`tools/update_prices.py --bundle` writes every house of both regions into
`Tradewinds/Data`, and the whole test suite runs against it. The data is then
staged in git, because the packager leaves out untracked files. Umbral
Market's terms invite this. The addon marks such prices as shipped with it and
says how old they are until the updater on the player's machine replaces them.

The zip carries the updater too: `update_prices.py`, `recipe_sources.lua` and
`items_seed.json` are copied into `Tradewinds/Updater` and staged the same way.
On Windows, `TradewindsUpdater.exe` runs that copy, so the updater a player runs
always writes what their version of the addon reads. The exe is built with
PyInstaller on a Windows runner (the `updater` job), with `update_prices.py`
frozen in as a module: its imports are then in the exe, and it stands in when an
addon has no `Updater/`. The job tries the exe against a fake `_forever_`. It
sets it up (no task, a Start menu entry), runs it by hand and opens its window.
A stand-in `Wow.exe` is the game: the job turns on the task and sees its watcher
fetch while that game runs, then sets up again while the watcher holds the exe.
Last it runs the frozen copy and removes it all. A tag attaches it to the release as
`TradewindsUpdater.exe`, which the README links through `releases/latest/download`.

Both installers are `tools/tradewinds_install.py`. It reads `release.json`, which
the packager attaches, for the newest version, and installs `Tradewinds.zip` when
the addon is missing or older. It refuses a zip holding anything but a
`Tradewinds` folder and its TOC. The `Data/` already installed stays, since
the updater wrote it; a fresh install's first fetch is forced, as the zip's prices
are the release day's. A TOC version that is not a release (`@project-version@`)
marks a copy from the source, which is left alone. On Linux it is one file run
from the release as `curl … | python3 -`, so it imports only the standard library.
A tag attaches it as `tradewinds-install.py`. The release job runs it on the zip
just built, into a fake `_forever_`. The `updater` job has the exe install the
newest release into an empty one.

To see the zip without releasing anything, run the workflow by hand
(`gh workflow run release.yml`): it builds the zip, keeps it as the run's
artifact and publishes nothing; the exe is kept beside it.

## Trivia

The AllTheThings database is not data but a program: Lua files that call
constructors. `tools/att_extract.lua` runs it in an environment where every
unknown ALL_CAPS global simply reads as its own name, which is enough for the
whole database to load without the game (`75c59a1`).
