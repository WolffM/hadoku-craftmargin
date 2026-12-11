**Which trades are worth making, and what did they earn?** Tradewinds puts
World of Warcraft: Forever's auction prices beside your recipes, your banks and
Blackwater, then keeps score of what you sold. Type `/tw`.

**Data by [Umbral Market](https://umbralmarket.com/forever).**

## Nine tabs

- **Crafting**: every recipe of a profession with reagent cost, sale price,
  deposit, profit, margin and how fast it sells. It also shows where each
  recipe is learned.
- **Blackwater**: your faction's auction house against the neutral one, item by
  item, and what carrying each across earns after cut, deposit and postage.
- **Holdings**: what your characters keep in banks and bags, and which of it is
  selling above its usual price today.
- **History**: what you listed, sold, bought and crafted, with each sale set
  against what it cost you.
- **Speculation**: cheap reagents of dear goods, how far their price could rise
  and how much of them is used.
- **Writs**: each Craftsman's Writ beside the price of the item that fills it,
  per thousand reputation.
- **Crates**: the cheapest fill of each Waylaid Crate, per Merchant's Favor.
- **Disenchant**: gear against what disenchanting it should give.
- **Twink**: the best gear and consumables for sale for a class held at a
  level cap.

Item tooltips show the auction price against the usual one. The Buy Now dialog
warns before you pay twice the usual price, or well over what crafting the item
costs you. With [Auctionator](https://www.curseforge.com/wow/addons/auctionator),
right-click a row to put it on a shopping list.

## About the prices

An addon cannot reach the web. Each release carries the prices of every auction
house as they were on the day it was built, and the window says how old they
are. That is enough for a first look, but not for trading. Three ways to fresh
prices:

- **Hourly, on Windows:** download
  [TradewindsUpdater.exe](https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/TradewindsUpdater.exe)
  and run it once. It finds your game, then fetches each new auction scan in
  the background; `/reload` picks it up. If Windows warns of an unknown
  publisher: **More info**, **Run anyway**. Run it again to remove it. On Linux:
  `curl -fsSL https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/tradewinds-install.py | python3 -`
- **Full scan:** the **Full scan** button by the auction house, or `/tw scan`,
  prices every item of the house you are at, once every 15 minutes.
- **With Auctionator:** every price Auctionator notes, from its full scan, its
  searches or its sell tab, replaces the older one in every tab at once.

## Links

- [What every number means](https://github.com/WolffM/hadoku-tradewinds/blob/main/docs/guide/features.md)
- [Issues and requests](https://github.com/WolffM/hadoku-tradewinds/issues)

## Credits

Auction prices and recipes: [Umbral Market](https://umbralmarket.com/forever).
Sold-per-day figures within it are
[TradeSkillMaster](https://tradeskillmaster.com)'s regional rates. Where recipes
come from: the [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings)
database. MIT licence.
