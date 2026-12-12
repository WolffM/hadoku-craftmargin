# Tradewinds

[![Install for Windows](https://img.shields.io/github/v/release/WolffM/hadoku-tradewinds?label=Install%20for%20Windows&style=for-the-badge)](https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/TradewindsUpdater.exe)
[![Download zip](https://img.shields.io/github/v/release/WolffM/hadoku-tradewinds?label=Download%20zip&style=for-the-badge)](https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/Tradewinds.zip)

**Guide:** [overview](docs/guide/index.md) · [features](docs/guide/features.md) · [contributing](docs/guide/contributing.md) · [history](docs/guide/history.md) · [trivia](docs/guide/trivia.md)

A World of Warcraft: Forever addon for the trades a player makes at the auction
house: what is worth crafting, what is worth carrying from Blackwater, what in
the bank is worth selling today, and afterwards, whether each of those paid off.
Holdings lists what your characters hold in banks and bags and marks what is
selling above its usual price. History keeps what you listed, sold, bought and
crafted, and sets each sale against what it cost you. Crafting shows, for every
recipe of a profession, the reagent cost, the sale price, the profit, the margin
and how fast it sells. Blackwater compares your faction's auction house with the
neutral one, item by item. Type `/tw` in game.

Auction prices are **Data by [Umbral Market](https://umbralmarket.com/forever)**.
Where recipe items come from is from the
[AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) database. See
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Install

An addon cannot reach the web, so Tradewinds is two parts: the addon, and an
updater that fetches prices for it. One step installs both. The updater runs
when you run it; nothing runs in the background unless you ask for it.

**Windows:** download
[TradewindsUpdater.exe](https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/TradewindsUpdater.exe)
and double-click it. It finds the game (or asks where `_forever_` is), installs
the addon and fetches prices. If Windows warns about an unknown publisher:
**More info**, **Run anyway**. Restart the game if it was running. For newer
prices later, open **Tradewinds prices** from the Start menu. Its window has a
box to fetch them on its own while the game runs, and **Remove**. Double-click
the downloaded exe again to update the addon.

**Linux:** with Python 3, paste this into a terminal:

```sh
curl -fsSL https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/tradewinds-install.py | python3 -
```

It finds the game in Wine, Lutris, Steam (Proton) and Bottles prefixes, installs
the addon and fetches prices. If it cannot tell where the game is, it says so:
add `--wow-dir "/path/to/_forever_"` after `python3 -`. Run the same line again
for newer prices; it also updates the addon. Add `--auto` to fetch them on
their own every 2 minutes while the game runs (a systemd user timer);
`--remove` stops that.

Type `/reload` in game to load new prices.

**By hand:** **Download zip** above is the newest release
([all releases](https://github.com/WolffM/hadoku-tradewinds/releases)), with the
prices of every house as they were on the day it was built. Unzip it into
`_forever_/Interface/AddOns`, so that the folder `Interface/AddOns/Tradewinds`
holds `Tradewinds.toc`, and restart the game. The window says how old the prices
are.

**From the source**, to work on it:

```sh
git clone https://github.com/WolffM/hadoku-tradewinds
cd hadoku-tradewinds
TRADEWINDS_WOW_DIR="/path/to/World of Warcraft/_forever_" tools/install.sh --timer
```

This copies `Tradewinds/` into the game's `Interface/AddOns`, fetches prices
once and enables a systemd user timer that keeps them fresh. The game path is
remembered, so later runs are just `tools/install.sh`. The installers above
leave a copy from the source as it is.

| Command                      | What it does                                      |
| ---------------------------- | ------------------------------------------------- |
| `tools/install.sh`           | Copy the addon into the game and fetch prices once |
| `tools/install.sh --timer`   | The same, and keep prices fresh with a timer      |
| `tools/install.sh --no-timer`| Remove the timer                                  |
| `tests/run_tests.sh`         | Run every test                                    |

What each number means and how to use the window is in
[features.md](docs/guide/features.md); how the parts fit together is in
[contributing.md](docs/guide/contributing.md).

## Licence

MIT, see [LICENSE](LICENSE). Data and databases it reads keep their own terms.
