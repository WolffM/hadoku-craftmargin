# Tradewinds (hadoku-tradewinds)

A World of Warcraft: Forever addon that shows which trades are worth making
(crafting, carrying goods between a faction's auction house and Blackwater,
selling from the bank) and what they earned, plus the updater that feeds it prices from outside the game. What it does for a player is
in [docs/guide/features.md](docs/guide/features.md); how the parts fit is in
[docs/guide/contributing.md](docs/guide/contributing.md). This file is what an
agent needs that those do not say.

## Layout

| Path                        | What it is                                                                 |
| --------------------------- | -------------------------------------------------------------------------- |
| `Tradewinds/`              | The addon, exactly as it sits in the game's `Interface/AddOns`             |
| `Tradewinds/Data/`         | Not in the repo: written into the installed copy by the updater            |
| `tools/update_prices.py`    | The updater: fetches houses, counts sales, writes `Data/*.lua`             |
| `tools/build_sources.py`    | Rebuilds `tools/recipe_sources.lua` from AllTheThings and wago.tools       |
| `tools/install.sh`          | Copies the addon into the game, runs the updater, manages the systemd timer (the developer's, always on) |
| `tools/windows_updater.py`  | `TradewindsUpdater.exe`: installs the addon, fetches on demand; optionally a watcher that fetches while the game runs |
| `tools/tradewinds_install.py` | Installs the newest release; the exe's install, and the Linux one-line install (`curl … \| python3 -`) |
| `tests/`                    | Lua 5.1 tests behind a stand-in for the game's API, and Python unit tests  |

## Rules that are easy to break

- **Verify every template and API against the client's own source before using
  it.** Forever is interface 16001, build 1.60.1, game type "camelot": the
  retail (Mainline) UI code with a classic ruleset. Its FrameXML is the
  `forever` branch of `github.com/Gethe/wow-ui-source`. Clone it and grep; a
  template that exists in retail or in Classic may not exist here, and the tests
  cannot tell, because `tests/wow_stub.lua` accepts any template name.
- **The stub checks logic, not looks.** Nothing in this repo can show how the
  window draws. Say so when reporting a UI change; never claim a layout works.
- **Touch the game's own frames only with `hooksecurefunc` and `HookScript`.**
  Replacing a method or writing a field of a Blizzard frame taints it, and the
  auction house's purchase code then stops working. `Tooltip.lua` anchors a
  frame of its own to the Buy Now dialog instead of writing into it.
- **Umbral Market's terms are part of the design.** One whole-house request per
  house per hourly scan, never a loop over `/item/{id}` or `/history/{id}`; a
  User-Agent that names the tool; the "Data by Umbral Market" credit visible in
  the window; no price data committed to the repo. A handful of per-item calls
  to investigate something is fine; a feature built on them is not.
- **The addon cannot reach the web.** Anything it needs from outside arrives as
  a Lua file in `Data/`, read at login and on `/reload`.
- **Sold per day is an estimate with a stated basis.** It is counted per house
  from units leaving between two scans in a row, times TSM's regional sale rate,
  and leans on the regional figure until a house has been watched
  (`track_sales`, `sold_per_day` in the updater). Do not present it as a sales
  count. The player's full scans count too (`add_scan`): `Scan.lua` saves each
  one's units per item in `TradewindsDB.unitScans`, and the updater places it
  among 12 hours of snapshots by when each was taken, Umbral Market's by when it
  read the house (`scanned`, not the hour's label). On 2026-12-11 units changed on
  59% of items over an hour but on 5.5% between Umbral's 14:29 read and a full
  scan at 14:30, so the read is when its units were listed. A scan splitting that
  hour counted 69,193 units leaving against 66,768. Seen in the stub and on a copy
  of the cache only; not yet with a scan saved in the game.
- **Only a listing can be bought.** `Prices.lua` also carries prices of the
  past (`past`: an item's last listing in a house, or TSM's regional average
  sale price) so the Blackwater page can compare what one house has none of.
  They stand on the selling side only and show grey. Never cost a recipe in
  one, and never offer one as a place to buy.
- **A random-suffix variant is its item plus one bonus list** (`306-12725`,
  "of the Boar"). The key is checked against the game's `ItemBonus` table; the
  item string built from it (`Market:ListingLink`) is not yet seen working in
  the game.
- **A bank is read only while it is open.** Closed, its tabs read as empty and
  a scan would wipe what was seen. `Holdings.lua` reads it between
  `BANKFRAME_OPENED` and `BANKFRAME_CLOSED`; the bank here is the tabbed one
  (`C_Bank.FetchPurchasedBankTabData`), not Classic's slots and bank bags.
- **The usual price is a median of daily market values, today left out**
  (`usual_prices`). The trend beside it is shown only when a Mann-Kendall test
  says the days agree on a direction (`steady_trend`); never show a rate for a
  price that merely differs between two dates. It comes from the house's daily history, a second
  whole-house request, asked for every six hours and not with every scan.
- **Prices seen at the auction house overlay the price file** (`ns.db.live`,
  `Market:SeenAll`): Tradewinds' own commodity searches, browses and full scan,
  and every `Auctionator.Database:SetPrice` (hooked with `hooksecurefunc` once
  the auction house opens), tagged with the house whose auctioneer is open. They
  change the rows in place, so every tab prices with them, and are kept until a
  price file newer than them. Gear keys (`g:`) are left out. Seen working only in
  the stub: how long a full scan's 10,000 or so calls take with the hook is not
  yet seen.
- **Selling asks what is up as the game's sell frame does** (`QueryItem` in
  `Blizzard_AuctionHouseFrame.lua`): `SendSearchQuery` for anything but gear,
  `SendSellSearchQuery` only for equipment, neither with the owner's items apart.
  The sell search for everything found nothing up for Bruiseweed in the game on
  2026-12-12, and with the owner's items apart filled the list with your own.
- **The full scan is `C_AuctionHouse.ReplicateItems`, read as Auctionator 358
  reads it on Forever** (`Scan.lua`): indexes from 0, a buyout for the whole
  stack, a link only once the item is loaded. A price of 0 seen is "none
  listed": the row goes, since only a listing can be bought. The server's limit
  of one in 15 minutes is retail's, kept by Auctionator for Forever too
  (`TimeOfLastReplicateScan`, which counts here as well); unseen in this client.
  Seen working in the game once, at Blackwater on 2026-12-11: 982 items read within
  the minute, and of the 874 that Umbral Market's scan an hour before also priced, 839
  had the same cheapest unit and the units listed matched. Two of the rest (Basilisk
  Brain, Scroll: VOCE WELL) read 1s for as many units as Umbral's 2g and 30s: new
  listings or a misread, not yet told apart. A faction house's scan is not yet seen.
- **The auction history notes mail when it is collected, never when it is
  seen** (`History.lua`), or every visit to the mailbox would note it again.
  What was asked for out of a mail (`Attempt`) and is then gone from the inbox
  (`Reconcile`) was collected; asking alone is not, since full bags leave the
  mail as it was. The posting and mail paths are checked against the client's
  interface code and the stub only, not yet seen working in the game.
- **Deposit and cut rates are the classic ruleset's**: 5% cut (15% at
  Blackwater); deposit 5%, 20%, 60% of the vendor price for 2, 8, 24 hours, five
  times that at Blackwater. In the Alliance house the cut, the 8- and the 24-hour
  deposit match about 230 sales and 300 listings the history noted by 2026-12-10
  (the game's own `CalculateItemDeposit` and invoice `cut`). The 2-hour deposit
  and Blackwater's rates are unseen: nothing has been listed there.
- **Disenchant results are the classic table; only its odds are untested.** The
  brackets are the game's (`ItemDisenchantLoot`; `build_sources.py` stops when
  they change); the materials and odds in `Disenchant.lua` are warcraft.wiki.gg's
  classic table. Its materials and amounts matched all 21 disenchants (five
  brackets) noted by 2026-12-10, too few to test the odds. wago.tools'
  `ItemSparse` for Forever lacks most old items, so the no-disenchant flag it gives is a list of what cannot be, never of what can;
  item level comes from Umbral Market's `ilvl`, or from the game. How History
  notes a disenchant is unverified too. The first way, spell 13262 and its target
  the gear the game locks in the bags, noted nothing in game on 2026-12-09. Now the
  spell is also known by its name (`C_Spell.GetSpellName`), and the target is the
  gear the bags hold fewer of after the cast; the materials are read from the loot
  window within 10 seconds. `TradewindsDB.disenchantTrace` keeps the last 40 steps
  of what was seen: read it in the saved file when a disenchant goes unnoted, and
  drop the trace once disenchants are seen noted.
- **A stocked Waylaid Crate is noted from its Stock Crate spell, unseen in the game.**
  The crate is the one in the bags whose `C_Item.GetItemSpell` is the spell sent; the
  goods are what of its fills the bags hold fewer of after the cast (`History.lua`). Both
  APIs are in the client's interface code; that the cast goes through
  `UNIT_SPELLCAST_SENT` with the crate still in the bags is unverified. Trades takes the
  goods off the newest lots: on 2026-12-09 thirty Truesilver Bars bought for three
  Artisan Ingots crates were charged to the transmuted bars sold after them.
- **A sale to a vendor is read off the merchant's buyback list, unseen in the game.**
  `History.lua` reads `GetNumBuybackItems`, `GetBuybackItemInfo` and `GetBuybackItemLink`
  (the client's own `MerchantFrame.lua` uses them) on `MERCHANT_SHOW`, `MERCHANT_UPDATE`
  and bag changes while the merchant is open; what is new on it was sold, what went while
  nothing came was bought back. The list as last read is saved per character and dropped
  at an initial login (`PLAYER_ENTERING_WORLD`), as the game empties it then. That the
  list is filled by `MERCHANT_SHOW`, and that its price is the whole stack's, is unverified.
- **No profit counts a deposit on a sale.** The house gives it back when the auction sells:
  Crafting, Blackwater and Disenchant take only the cut off; a deposit costs only through
  the listings that expired or were cancelled, the History tab's Lost. The user chose this
  on 2026-12-11.
- **The Twink tab's rules are classic and its weights a guess, unverified in this
  client.** Who wears what is the classic proficiency table in `Twink.lua`. The
  client's `SkillRaceClassInfo` cannot confirm it: it carries retail rows (one-hand
  axes for rogues, polearms for druids, allied-race masks); the stat
  names are the client's `ITEM_MOD_*_SHORT` global strings (wago.tools `GlobalStrings`),
  but which of them `C_Item.GetItemStats` returns for Forever's items is not yet seen.
  Required level and weapon speed are read from `C_TooltipInfo` lines by the client's
  `ITEM_MIN_LEVEL`, `ITEM_MIN_SKILL` and `SPEED` strings: the user saw Fire Goggles ask level 36 in game
  where the item table and Umbral say 0; that the tooltip data carries it is unverified.
- **The Shopping, Selling and Cancelling tabs stand in for Auctionator's, and only
  without it** (`Auction.lua`, `Shopping.lua`, `Selling.lua`, `Cancelling.lua`). With Auctionator loaded they are
  not made, and right-click shopping fills Auctionator's list as before. They are
  frames of Tradewinds' own over the game's auction house: `hooksecurefunc` on its
  `SetDisplayMode` and `SetPostItem`, and on the post-confirm dialog's `OnAccept`,
  is all they touch of it. Buying and posting call `C_AuctionHouse` from their own
  buttons, as the game's frames do. Checked against the client's interface code and
  the stub only: not yet seen in the game, nor whether Forever's house takes copper
  (`SupportsCopperValues`). Cancelling reads an owned commodity's `buyoutAmount` as one
  unit's price and an item's as the whole auction's, as retail does; unseen here.
- **Nothing of a player's runs in the background unless asked.** Players do not want
  a process running all day (the user, 2026-12-11). Both installers fetch once and
  leave nothing scheduled; fetching on its own is opt-in (`--auto` on Linux, the
  window's box on Windows) and does nothing unless the game itself runs, not the
  Battle.net launcher. On Windows that is one watcher started at logon, never a
  repeating task: each start of the one-file exe unpacks all of it. The game is
  told by `Wow.exe` in the saved `_forever_` folder; the watcher, the window and the
  Start menu entry are tried on a Windows runner only, never seen on a player's PC.
- **The Windows exe runs the updater the addon carries** (`Tradewinds/Updater`,
  staged into the release zip, never committed). It has only the Python modules
  `update_prices.py` imported when the exe was built: a new import, even from the
  standard library, fails in every exe built before it. Keep the updater's imports
  as they are, or tell players to download the exe again.
- **`tradewinds_install.py` runs as one file piped into a player's `python3`.**
  Standard library only, nothing read from beside it, no syntax past the Python 3
  an older distribution ships. It never replaces a copy whose TOC version is not a
  release, and it keeps the installed `Data/`. It does not update the addon on its
  own; the user chose that on 2026-12-10, as a running game would load half a release.
- **The Advance page's chance of a point is the classic rule, unseen in Forever**
  (`Advance.Chance`): certain while orange, then falling evenly from yellow (1) to
  grey (0), the bounds Umbral Market gives. Where it may start is `recipe.learnAt`,
  which for a trainer's recipe is AllTheThings' level: on 2026-12-12 that equalled
  the yellow skill for 144 of 401 trainer recipes (Bolt of Linen Cloth 25, Rough
  Sharpening Stone 15). The 30 of them the game's `SkillLineAbility` has with
  `AcquireMethod` 1 come with the profession, at its `MinSkillLineRank` (1):
  `build_sources.py` writes them as `starters`, and they count from there. For the
  rest `MinSkillLineRank` is 1 too and says nothing; the trainer window
  (`GetTrainerServiceSkillReq`) would. The
  search (`Advance:Plan`) charges a recipe item each time a step begins with it,
  then searches again with what it bought owned, so an item is paid for once.
- **Downloaded databases are untrusted input.** `build_sources.py` runs the
  AllTheThings database as Lua inside a stand-in environment
  (`tools/att_extract.lua`); keep downloads in the cache directory and run
  Python that reads them with `-I`.

## Tests

```sh
tests/run_tests.sh                  # everything; needs the addon installed for the last part
tests/run_tests.sh --fixture-only   # what CI runs
```

Expected values in `tests/test_addon.lua`, `tests/test_transfer.lua`,
`tests/test_holdings.lua`, `tests/test_history.lua`, `tests/test_trades.lua`,
`tests/test_tooltip.lua`, `tests/test_scan.lua`, `tests/test_speculation.lua`,
`tests/test_writs.lua`, `tests/test_crates.lua`, `tests/test_disenchant.lua`,
`tests/test_disenchanted.lua`, `tests/test_stocked.lua`, `tests/test_vendored.lua`, `tests/test_twink.lua`,
`tests/test_auction.lua`, `tests/test_minimap.lua` and `tests/test_advance.lua` are
worked by hand from `tests/fixture/`; a comment beside each says how. When a
number changes on purpose, redo the sum in the comment, not just the value.

## The guide

`docs/guide/` is how this repo explains itself and `docs/guide/wiki.yml` is its
page on the hadoku wiki. A feature added, renamed or removed changes the guide
in the same commit.

## Releasing

A tag `v*` runs `.github/workflows/release.yml`: the BigWigs packager builds the
zip from `Tradewinds/` (`.pkgmeta`) and attaches it to a GitHub release, also
as `Tradewinds.zip` for the README's Download button. The
zip carries `Data/` for every house of both regions, written by
`tools/update_prices.py --bundle` in the job and staged so the packager keeps it,
and `Updater/`, the updater and the files it reads, staged the same way; never
commit either. A tag also attaches `tradewinds-install.py`. The `updater` job builds `TradewindsUpdater.exe` on windows-latest,
tries it there and attaches it to the release. `gh workflow run release.yml`
builds a trial zip and exe as artifacts and publishes nothing.
Before a tag, add its section to `CHANGELOG.md`, in words for players: the
packager uploads that file as the changelog (`manual-changelog`), never the
commit log. The CurseForge page is `docs/curseforge/`, pasted in by hand: its
description outlasts releases (no counts, versions or commands), so a release
never needs it pasted again.
