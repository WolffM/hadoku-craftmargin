# Tradewinds

What changed for players, newest first. The full guide is at
[github.com/WolffM/hadoku-tradewinds](https://github.com/WolffM/hadoku-tradewinds/blob/main/docs/guide/features.md).

## Unreleased

- **Crafting** has two pages, chosen at its top: **Profit**, the recipe list as
  before, and **Advance**, new, or `/tw advance`: the cheapest way to raise a
  profession from your skill to the one you choose, at today's prices. It lists
  which recipe to make at each step, how many crafts, the chance of a point, and
  what it costs, buying a recipe item only where that pays, and how the
  reagents stand against their usual prices, so you can tell a dear time to
  level from a cheap one. The recipes that come with a profession count from
  skill 1. **Use holdings** crafts with your characters' own mats where that
  beats selling them, and leaves them off the shopping list; a Yours column
  says how many each step uses, and a step splits where they run out. **Your
  mats** lists the ones the plan uses and which bag, bank or character has them;
  an option keeps it to the character you are on. Right-click a step, or click Shop all, to put what it needs on the
  shopping list.
- **Shopping, Selling and Cancelling tabs** at the auction house sit side by
  side after the game's own, a little apart as its tabs are, each as wide as
  its name, instead of stacked on one another.
- **Cancelling:** Check prices sits at the bottom beside Cancel undercut and
  Cancel, with its progress to its left.
- **Selling:** what is up for an item shows again: the page asks the house as
  the game's own sell frame does, where it found nothing for goods such as
  Bruiseweed, and says "Searching..." until the answer comes. It lists one row
  a price, with a Yours column saying whether any of it is yours. Beside the price, a
  table: deposit and total price, as the game's Sell tab words them, what the
  units cost where History knows it, profit, the usual price, and yours against
  it. Unit Price, Quantity and Duration are named as the game names them.
- **Selling:** clicking an item sets the price under the cheapest listing found
  once the house answers; the usual price it showed meanwhile no longer stuck
  as if typed. Max is off when the quantity is already all you can post.
- **Item tooltips:** Tradewinds' line reads "Auction".
- **Updater:** counting a full scan of yours no longer writes houses none of your
  characters use into the price file, with their items unnamed.
- **Shopping** is laid out as Selling is: your list on the left, and what is up
  for the item chosen in it on the right, the biggest table on the page, with
  the item, each price, units, whether it is yours, and total. A search box at the top
  finds any name, its items listed on the left to choose from. Under the
  listings, on the row of the list's Add box, set the quantity and its unit and
  total price show before the Buy button, and the listings it buys from are
  marked: one click buys, unless the price rose meanwhile.

## v3.2.1

- **Holdings:** Price is the market value, the average of the cheapest 15% of
  units listed, and its header now says so. Point at a row for the cheapest
  unit and the median beside it: when few units are cheap, dearer listings
  count into the market value and lift it well above the cheapest.

## v3.2.0

- **Right-click a reagent in a recipe's breakdown** (Crafting tab) to put it on
  the shopping list, as many as one craft takes. Right-click the recipe item
  there to shop for the recipe itself.
- **Your own prices are gone.** Right-click in the breakdown no longer sets a
  price of your own for a reagent; reagents are costed at the auction house, a
  vendor or by crafting them.

## v3.1.0

- **Shopping, Selling and Cancelling at the auction house, without Auctionator.**
  Three new tabs after Auctions. Shopping keeps lists of what to buy, searches
  them and buys from the cheapest listings, with each item's usual price beside
  it. Selling lists what your bags can sell, prices it a copper under the
  cheapest listing and posts it. Cancelling lists your auctions, checks which
  have been undercut, and takes them down one click each. With Auctionator
  installed they stay hidden and Auctionator's own tabs serve.
- **Right-click shopping works without Auctionator.** Right-click a row to put it
  on Tradewinds' own shopping list; at the auction house it opens Shopping and
  searches it. Right-click always shops, on every tab, Holdings and History
  included; it no longer gives the item's Umbral Market page, and its switch
  under Options is gone.
- **Minimap button.** Tick "Show a minimap button" under Options › AddOns ›
  Tradewinds, or type `/tw minimap`. Click it to open or close the window,
  right-click for the options, drag it to move it round the minimap.
  Tradewinds is also in the minimap's list of addons, with or without the button.
- **The price updater no longer runs in the background.** It fetches when you
  run it: on Windows, open **Tradewinds prices** from the Start menu (download
  TradewindsUpdater.exe again and double-click it once to get it); on Linux, run
  the install line again. To have it fetch on its own, tick **Fetch prices on
  its own while WoW: Forever runs** in its window, or add `--auto` to the Linux
  line: it then fetches only while the game is open. Set up to fetch on its own
  before? Run the new updater once (on Windows, double-click the new download)
  and it keeps doing so, now only while the game runs.
- **The Blackwater tab starts on buying at Blackwater**, selling in your
  faction's house. The dropdown at its top still turns it round, or shows
  whichever way earns more.
- **Your full scans count into Sold per day.** Each full scan notes how many of
  every item are listed, and the updater counts what left between it and the
  hourly scans around it, catching sales that a single hourly count misses.
  Scans reach the updater when you `/reload` or log out. Hover Sold/day to see
  how many of yours are counted.
- **Get the updater** at the bottom of the window can be clicked: it says what
  to do and gives the install page's address to copy. Prices over three hours
  old say **Update prices**, clicked the same way.

## v3.0.0

- **New tab order:** Holdings, History, Crafting, Blackwater, Speculation,
  Disenchant. **Writs & Crates** (now one tab, with Writs and Crates at its top)
  and **Twink** are off until you tick them under Options › AddOns › Tradewinds,
  or type `/tw writs`, `/tw crates` or `/tw twink`.
- **Roomier lists.** Money shows in its largest coin to one decimal (12.3g,
  45.6s, 78c), and the room goes to item names. Column headers fit their label
  and sort arrow.
- **Crafting:** the reagent breakdown opens only when you click a recipe, and a
  second click closes it. The columns now run money first, then Yours,
  Sold/listed, Sold/day and Listed, with Skill and Station last.
- **Blackwater:** one Profit column, the profit on every unit worth carrying,
  with what each unit earns in the row's tooltip. Sold and Listed became one
  Sold/listed ratio per house, coloured like Crafting's.
- **History:** click a way of trading in the table under the list (Crafting,
  Blackwater flip and so on) to list it alone; click again for all. Own stock,
  what you gathered or looted, has its own row, with its sales as gain less the
  deposits and postage lost on it. Tooltips break a trade's profit down by kind.
  The bottom line adds Listed, what your listings up would bring.
- **Holdings:** lost deposits fold into Gain, with the amount in the tooltip.
- **Shopping lists:** at the auction house, a right-click opens Auctionator's
  Shopping tab and searches the list straight away.
- **Prices:** after a full scan, yours or Auctionator's, the bottom line gives
  the scan's time. The line is shorter and never runs under the credit.

## v2.5.0

- **Full scan.** A **Full scan** button under the auction house, or `/tw scan`,
  prices every item of the house you are at in one go, the way the hourly scans
  do, and every tab uses it at once. What it finds none of leaves the lists. The
  server allows one full scan every 15 minutes, Auctionator's included.
- **Deposits.** Profits no longer count the deposit: the auction house gives it
  back when the item sells. A deposit lost to an expired or cancelled listing is
  now its own Lost column in Trades and Holdings, taken off the profit.
- **History.** A returned or sold auction settles the listing it came from, not
  the oldest one open. Selling to a vendor and stocking a Waylaid Crate are
  noted, so their goods no longer cost later sales.
- **Speculation** is now about buying low and waiting for a spike: it opens
  sorted by Peak, what a reagent's spikes bring, with Held, Yours, vs usual and
  Spikes beside it. The wave moved under Options.
- **Holdings** opens sorted by how far above its usual price each item sells
  today; the Extra column is gone.
- Shorter tooltips that add only what the row does not show.

## v2.4.0

- **One step to install.** On Windows, `TradewindsUpdater.exe` now installs the
  addon as well as fresh prices, and updates the addon when you run it again. On
  Linux, one command does the same:
  `curl -fsSL https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/tradewinds-install.py | python3 -`

## v2.3.0

- **Windows:** `TradewindsUpdater.exe`, on the release page, keeps prices
  fresh. Run it once and it checks every five minutes while you are logged in.
  It needs no Python and no admin rights; run it again to remove it.
- **Prices seen at the auction house**, from your searches and from
  Auctionator's scans, now price every tab, not only tooltips. One Auctionator
  full scan makes the prices the addon shipped with current.
- **Speculation tab:** cheap reagents of dear goods, how far their price could
  rise and how much of them is used.
- **Writs tab:** each Craftsman's Writ beside the price of the item that fills
  it, and what that comes to for a thousand reputation.
- **Crates tab:** the cheapest fill of each Waylaid Crate, and its cost per
  Merchant's Favor.
- **Disenchant tab:** gear in either auction house or your banks against what
  disenchanting it should give.
- **Twink tab:** the best gear and consumables for sale for a class held at a
  level cap.
- **Item tooltips** show the auction price against the usual one. With
  Auctionator, this takes the place of its Auction line.
- **Buy Now** warns before you buy a stack at twice its usual price or more,
  or well above what crafting it costs you.
- **Auctionator:** right-click a row to put it on a Tradewinds shopping list.
  Without Auctionator, its switch in Options is hidden and right-click gives
  the item's Umbral Market page.
- **Crafting:** the station a recipe is made at, a filter for where a recipe
  is learned, and a Yours column with what your characters have listed.
- **Blackwater:** total profit across the units listed, and mail postage
  counted in each flip.
- **Holdings:** what held items cost you, the gain from selling them now, and
  each item's price week by week.
- **History:** a breakdown by way of trading, and disenchants noted with the
  gear's cost carried to the materials.
- The bottom line says when the next scan is late.
- Shorter tips and messages throughout.

## v2.2.0

- Renamed from CraftMargin to Tradewinds. The window opens with `/tw`.
- The price updater asks again after a gateway error.

## v2.1.0

- First release: the **Crafting**, **Blackwater**, **Holdings** and
  **History** tabs.
- An Options › AddOns page that opens the window and credits the data.
- The zip carries the prices of every auction house as they were when it was
  built.
