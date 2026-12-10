# Tradewinds

[![Download Tradewinds](https://img.shields.io/github/v/release/WolffM/hadoku-tradewinds?label=Download&style=for-the-badge)](https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/Tradewinds.zip)

**Guide:** [overview](docs/guide/index.md) · [features](docs/guide/features.md) · [contributing](docs/guide/contributing.md) · [history](docs/guide/history.md) · [trivia](docs/guide/trivia.md)

A World of Warcraft: Forever addon for the trades a player makes at the auction
house: what is worth crafting, what is worth carrying from Blackwater, what in
the bank is worth selling today, and afterwards, whether each of those paid off.
The first tab shows, for every recipe of a profession, the reagent cost, the sale price, the auction deposit,
the profit, the margin and how fast it sells. A second tab compares your
faction's auction house with Blackwater, the neutral one, item by item. A third
lists what your characters hold in banks and bags and marks what is selling
above its usual price. A fourth keeps what you listed, sold, bought and
crafted, and sets each sale against what it cost you. Type `/tw` in game.

Auction prices are **Data by [Umbral Market](https://umbralmarket.com/forever)**.
Where recipe items come from is from the
[AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) database. See
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Install

An addon cannot reach the web, so Tradewinds is two parts: the addon, and an
updater that runs beside the game and hands it prices.

**Download** above fetches the newest release's zip
([all releases](https://github.com/WolffM/hadoku-tradewinds/releases)). It is
the addon with the prices of every house as they were on the day it was built:
unzip it into `_forever_/Interface/AddOns`, so that the folder
`Interface/AddOns/Tradewinds` holds `Tradewinds.toc`, and restart the game. The window says how old the
prices are. For fresh ones, run the updater.

On Windows, download
[TradewindsUpdater.exe](https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/TradewindsUpdater.exe)
and double-click it once. It finds the game (or asks where `_forever_` is),
fetches prices, and checks for new ones every 5 minutes from then on. If Windows
warns about an unknown publisher: **More info**, **Run anyway**. Double-click it
again to remove it. Type `/reload` in game to load new prices.

On Linux:

```sh
git clone https://github.com/WolffM/hadoku-tradewinds
cd hadoku-tradewinds
TRADEWINDS_WOW_DIR="/path/to/World of Warcraft/_forever_" tools/install.sh --timer
```

This copies `Tradewinds/` into the game's `Interface/AddOns`, fetches prices
once and enables a systemd user timer that keeps them fresh. The game path is
remembered, so later runs are just `tools/install.sh`. Restart the game after
the first install so it finds the addon; after that `/reload` picks up new
prices.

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
