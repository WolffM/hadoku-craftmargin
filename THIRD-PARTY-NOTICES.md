# Third-party notices

CraftMargin's own code is under the MIT License in [LICENSE](LICENSE). It also
carries or reads the work of others, on their terms.

## Umbral Market: auction prices and recipes

Every auction price, and the list of recipes with their reagents, comes from
[Umbral Market](https://umbralmarket.com/forever)'s free API at the time the
updater runs. Nothing of it is stored in this repository except
`tools/items_seed.json`, a list of item names and qualities that lets the addon
name reagents that are not listed in any auction house.

Their terms (<https://umbralmarket.com/forever/developers#terms>) ask for a
visible "Data by Umbral Market" credit wherever the prices show, whole-house
requests about once per hourly scan, a User-Agent that names the tool, and that
the data is not sold or republished as a price feed. The addon shows the credit
at the bottom of its window; `tools/update_prices.py` keeps the rest.

Sold-per-day and sale-rate values in that API are
[TradeSkillMaster](https://tradeskillmaster.com)'s regional figures.

## AllTheThings: where recipe items come from

`tools/recipe_sources.lua` (vendors, currencies, reputations, drops, quests and
the skill at which trainers teach a recipe) is extracted by
`tools/build_sources.py` from the WoW: Forever database of the
[AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) addon. The file
names the commit it was built from. AllTheThings is under this licence:

```
MIT License

Copyright (c) 2026 AllTheThings WoW Addon

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## wago.tools: names of zones, factions and currencies

The names in `tools/recipe_sources.lua` come from the game client's own tables
(`UiMap`, `Map`, `Faction`, `CurrencyTypes`, `JournalInstance`) as published by
[wago.tools](https://wago.tools).

## World of Warcraft

World of Warcraft and its interface code are Blizzard Entertainment's. The addon
uses the game's own frame templates; none of Blizzard's code or art is in this
repository.
