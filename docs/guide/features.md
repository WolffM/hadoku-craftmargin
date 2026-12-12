# Features

Type `/tw` in game to open the window, or bind a key to it under the game's key
bindings, in the AddOns section. Tradewinds also has a page under Options ›
AddOns with a button that opens it, and the credits for its data. A minimap
button is there too, off until ticked on that page or until `/tw minimap`, which
switches it on and off: a click opens or closes the window, a right-click opens
the Options page, and dragging moves it round the minimap's edge. Tradewinds is
also in the minimap's list of addons, which opens it the same way, button or
not. Six tabs sit
under the window: **Holdings**, **History**, **Crafting**, **Blackwater**,
**Speculation** and **Disenchant**. Two more, **Writs & Crates** and **Twink**,
are off until ticked on that Options page, or until asked for by name (`/tw writs`,
`/tw crates`, `/tw twink`), which ticks it. Writs and
Crates share a tab, with tabs of their own at its top to choose between them; it
opens on whichever was last open. Crafting does the same with **Profit** and
**Advance**.
The bottom line says which auction house the prices are from, how old they are
and when the next ones are due. After a full scan at the auction house, by
Tradewinds or Auctionator, it gives the scan's time instead ("Prices 14:30 full
scan"), as that house's prices are from it until a newer price file. The lists show money in its largest coin, to one
decimal: 12.3 gold, 45.6 silver, 78 copper. Outside the window, Tradewinds adds to item
tooltips and to the auction house's Buy Now dialog, and, without Auctionator, two
tabs of its own to the auction house: **Shopping**, **Selling** and **Cancelling** (see
[Shopping and Selling](#shopping-and-selling)).

## Crafting profits

The Crafting tab has two pages, chosen at its top beside the profession:
**Profit**, this one, and **Advance** (see
[Levelling a profession](#levelling-a-profession)). Pick a profession at the top left. The window opens on the one you last looked
at, or on your character's own the first time; `/tw alchemy` opens one by name.
Every recipe is one row:

| Column      | What it is                                                                                   |
| ----------- | -------------------------------------------------------------------------------------------- |
| Recipe      | What the recipe makes, and how many per craft                                                 |
| Reagents    | The cheapest way to get each reagent: the auction house, a vendor, or crafting it yourself    |
| Sale price  | What one craft sells for                                                                      |
| Deposit     | What listing it costs: a share of the item's vendor price, by auction length, back on a sale  |
| Profit      | Sale price, minus the auction house's cut, minus the reagents                                 |
| Margin      | Profit as a share of the reagent cost                                                         |
| Yours       | Units your characters have up there: listed, and not yet sold, expired or cancelled           |
| Sold/listed | Sold per day for each unit listed: above 1, what is listed sells within a day                 |
| Sold/day    | Units sold per day in this auction house (see [Sold per day](#sold-per-day))                  |
| Listed      | Units on the auction house at the last scan                                                   |
| Skill       | The profession skill needed to learn it                                                       |
| Station     | What it is made at, if anything: an Anvil, a Forge, or one of WoW: Forever's own              |

Click a column's header to sort by it; click again to turn the order round.
Click a row for its breakdown at the bottom, and again to close it: the list
has the whole window until a recipe is chosen. The breakdown has each reagent with its price and
where that price comes from, the cut, the station it is made
at, its cooldown if it has one, and the item that teaches the recipe. Shift-click a row to link the item in chat.
Right-click it to put its reagents on the shopping list (see
[Shopping and Selling](#shopping-and-selling)); right-click a reagent in the
breakdown for that reagent alone, as many as one craft takes, or the recipe item for it.

**Options**, at the top right, chooses:

- the sale price: market value (the average of the cheapest listings), lowest
  buyout, or median;
- the auction length the Deposit column is worked out for, or no deposit;
- which auction house: your faction's, or Blackwater.

Vendor prices come from merchants you have visited, with the usual prices of
common vendor reagents (vials, thread, flux, dyes) until then. The cut is 5%, or
15% at Blackwater. The deposit is 5%, 20% or 60% of the vendor price for 2, 8 or
24 hours, and five times that at Blackwater. The house gives it back when the
auction sells, so no profit counts it: what a listing that never sells loses is
in the History tab's Lost.

Yours counts what the History tab has noted you listing, until the sale or the
return shows up in the mail or the auction's length runs out. A sale whose mail
you have not opened still counts. Point at the row to see each of those listings:
who put it up, how many of it are still up, how long ago and at what price.

Sold/listed is coloured by where a recipe stands among the profession's: grey
for the bottom quarter, then green, blue, purple, and orange for the top 5%.

What it does not do: this tab does not post or buy anything, and it does not know what
is in your bags. The faction house's cut and its 8- and 24-hour deposits match
what Forever charged on a few hundred sales and listings; the 2-hour deposit and
Blackwater's rates are the classic game's, not yet seen charged. A recipe's skill is exact where an
item teaches it; for a trainer's recipe it is the AllTheThings database's level,
or failing that a guess of 20 below the skill at which the recipe turns yellow.
The station comes from the game's own tables, but it does not say where one
stands, or whether you can use it: a Fermenter you have not got to is as good as
none.

## Levelling a profession

**Advance**, at the top of the Crafting tab, or `/tw advance`, finds the cheapest
way to raise the profession chosen beside it, at today's prices. **From** is your
character's skill unless you type another; **To** is 300 unless you type
another, remembered per profession.

A craft gives a point for sure while its recipe is orange; from yellow to grey
the chance falls evenly to nothing, the classic game's rule. So each point costs
a craft's reagents over its chance, and a recipe an item teaches costs the item,
once, however often the plan comes back to it. Tradewinds weighs every recipe at
every skill and lists the cheapest way through as steps:

| Column    | What it is                                                                 |
| --------- | -------------------------------------------------------------------------- |
| Skill     | From one skill to the next                                                 |
| Recipe    | What to make                                                               |
| Chance    | The chance of a point a craft, at the first point of the step and the last |
| Crafts    | Crafts expected, rounded up                                                |
| Each      | Reagents of one craft, priced as on Profit                                 |
| vs usual  | Those reagents now against their usual prices: red when dear               |
| Yours     | How many of your own mats the step uses, with Use holdings                 |
| Learn     | The recipe item, where one must be bought                                  |
| Cost      | Crafts times reagents, plus the recipe item                                |
| Total     | Running total                                                              |
| Sells for | What one craft sells for, if you sell what you make                        |
| From      | Known, Starter (comes with the profession), Trainer, or where the recipe item is bought (AH, Vendor) |
| Station   | What it is made at, if anything                                            |

The bottom line gives the whole way's cost and crafts, and its reagents against
the same crafts at their usual prices: "+17% vs usual" says this is a dear time
to level, and waiting may pay. A reagent with no usual price counts at today's.

**Use holdings**, beside To, crafts with the mats your characters in this house
and the account bank hold, as last seen (see [Holdings](#holdings)). Each counts
at what selling it would net: its auction price after the cut, or what a vendor
pays where nobody lists it. So the plan uses one only where crafting with it
beats selling it and buying the way another recipe needs; a mat nobody buys
costs next to nothing and can open a recipe up. Past what you hold, the rest is
bought, and the step splits where your mats run out: "100-107 Bolt of Silk Cloth"
on your Silk Cloth, then "107-116" bought. Each part is priced as it is: your mats
at what they would sell for, the rest at what buying it costs. Point at a step for
how many of each reagent are yours and where they are; the shopping list leaves
those out, and the bottom line says how many of your mats the plan uses.
**Your mats**, beside Shop all, lists them all with where to fetch each: "60 x
Earthroot: Siegfried's bank 60". It takes from the nearest first: your bags,
your bank, the account bank, then your other characters in this house. Click it
to put the list in chat. Under Options, **Only this character's bags and bank**
leaves out the account bank and your other characters. Point at a step for its
reagents in all; right-click it to put them, and its recipe item, on the
shopping list, or click **Shop all** for the whole plan's. A stretch no priced
recipe covers shows in red. Options chooses whether to use only recipes your
character knows, whether to buy recipe items, and whether a reagent you could
craft is costed that way.

What it does not do: Use holdings does not look inside a crafted reagent, so raw
cloth you hold does not lower the price of a bolt the recipe needs. It leaves out a trainer's fee, which the data does not
have, and a recipe with a cooldown. It counts nothing for selling what you make,
nor the next rank a trainer must teach before 75, 150 and 225. The recipes that
come with a profession (Linen Bandage, Smelt Copper, Rough Sharpening Stone) are
there from 1, as the game's own tables say. Another trainer's recipe is
learnable at the level the AllTheThings database gives, which for many is the
skill at which it turns yellow: such a recipe shows no orange stretch. The chance rule is the classic game's, not yet checked against crafts in
Forever.

## Blackwater comparison

The **Blackwater** tab, or `/tw bw`, lists every item that one of your
faction's auction house and Blackwater has listed and the other has a price
for:

| Column               | What it is                                                                      |
| -------------------- | ------------------------------------------------------------------------------- |
| Your faction         | The price of one unit in your faction's auction house                           |
| Usual                | What it usually goes for there: the middle of its last two weeks                |
| Blackwater           | The price of one unit at Blackwater                                             |
| Buy in               | Where to buy for the profit shown; the other house is where to sell             |
| Profit               | On every unit sure to be cheap enough, up to a week of sales: each sold in the other house after cut and postage, minus what you pay. A row's tooltip has what each unit earns |
|                      | A sale in your faction's house counts at its usual price when today's is higher, unless it sells fast |
| Margin               | Profit as a share of what you pay                                               |
| Sold/listed (A/H), (B) | Units sold per day over units listed, in your faction's house and at Blackwater; over 1 sells within a day. Coloured by rank on the page, grey to orange, as on the crafting tab. A row's tooltip has both numbers |

The dropdown at the top fixes the direction: buy in your faction's house and
sell at Blackwater, the other way round (where it starts), or whichever earns
more. Options holds
the price basis and auction length it shares with the crafting tab, a filter
for trades that make a profit, a filter for items that sell at least once a day
in the house you would sell in, and this tab's own columns.

Postage assumes full stacks: one attachment's postage over the item's stack
size. It is 30c an attachment until you send mail with goods in it, then what
your last such mail cost. Gold sent along in a mail is not postage and is left
out.

Gear with a random suffix is compared suffix by suffix: a Knightly Longsword
of the Bandit against the same sword of the Bandit, never against one of the
Whale.

Blackwater is small, so much of what it lists your faction's house has none of
at that moment, and the other way round. Those items are compared too. The
missing price is the one the item's last listing in that house had, which the
updater remembers for a week. Where your faction's house has not listed the
item all week, it is the region's average sale price instead. Such a price
shows in grey, and the row's tooltip says which of the two it is and how old.
You can only buy what is listed, so a grey price is always on the selling
side. "Also items not listed where you sell" under Options switches them off.

The list starts with the largest **Profit**: ten cheap bolts are worth more
than one. A scan gives each house's lowest price and the median of its
listings, not every listing. When what one unit brings where you sell is above
the median, at least half the units listed are cheap enough; when it is above
only the lowest price, at least one is. Profit counts those sure units, and
never more than the house you sell in sells in a week. The row's tooltip gives
the range, from the sure units to every unit that could be cheap enough.

A price far above the usual is often a listing or two nobody buys, so a sale in
your faction's house is counted at the usual price whenever today's is higher.
The exception is a busy market: when the house sells at least one a day and all
it lists within three days, a price that has risen is real, and today's counts.
The row's tooltip says which price it used. Blackwater has no usual price: it is where
you buy, and what is listed there is what you pay.

What it does not do: it does not move anything, and a week of sales is a guess
at what a house will take, not a promise. Selling at Blackwater counts on today's
price there, so one overpriced listing can make that direction look far better
than it is.
A grey price is weaker still: nobody is asking it right now. The regional
average knows no suffixes either, so for suffixed gear it is the average over
every suffix of the item. Check the units listed and the sold per day of the
house you would sell in before carrying anything across. It compares your
faction's house with Blackwater only, not the other faction's.

## Holdings

The **Holdings** tab, or `/tw bank`, saves the walk to every bank. It lists
what your characters hold in their banks and bags, and holds each item's price
in your auction house against what it usually goes for there:

| Column   | What it is                                                                  |
| -------- | --------------------------------------------------------------------------- |
| Held by  | The character that holds it, or how many holders share it                   |
| Held     | Units held by all of them together                                          |
| Paid     | What one cost on average, for the units History knows the cost of           |
| Price    | Market value of one unit in your auction house now: the average of the cheapest 15% of units listed |
| Usual    | The middle one of its daily market values over the last 14 days             |
| vs usual | How far the price now is above (+) or below (-) the usual one               |
| Trend    | Percent a week, when the price has been moving steadily one way             |
| Gain     | Selling the units with a cost now, after the 5% cut, less cost and lost deposits |
| Value    | All you hold at the price now                                               |
| Sold/day | Units sold per day in your auction house                                    |
| Listed   | Units listed there                                                          |

The list opens sorted by vs usual, so what sells furthest above its usual price
today is at the top. Paid and Gain come from the auction history: what was bought or crafted
since Tradewinds was installed, with the postage of mailing it, as the History
tab's Trades view counts it. Gathered, looted or older units have no cost, and
the row's tooltip says how many. Gain also takes off the deposits listings of the
item lost when they expired or were cancelled since it last sold, the same ones
the Trades view puts on what is held; the row's tooltip says how much. Gain is at today's price, where the Trades
view's Holding counts the lower of today's and the usual price. Point at a row to see who holds how many, in the bank or in
bags, and the cheapest unit and the median listed. The market value can sit far above the cheapest unit: when fewer than
15% of the units are cheap, the dearer ones above them count into it. **This character only**, at the top, leaves out what your other
characters and the account's bank hold. Options narrows the list to what is above its usual price or to what
sells daily, leaves bags out, and holds this tab's own columns.

Click a row to open its price week by week in a pane under the list; click it
again to close it. Each week runs Monday to Sunday, newest first, this one so
far:

| Column  | What it is                                               |
| ------- | -------------------------------------------------------- |
| Price   | The middle one of the week's daily market values         |
| Change  | Against the week before that had a price                 |
| Low     | The lowest daily market value of the week                |
| High    | The highest                                              |
| Listed  | Units listed on an average day                           |
| Days    | Days of the week with a price                            |

Umbral Market's daily history goes back 30 days, so about five weeks at first.
The updater keeps every week it has seen, up to 26, so the pane reaches further
back the longer it runs.

The addon can only read a bank while it is open. Visit the bank once on each
character, and again after moving things in or out; bags are read as you play.
The bottom of the window says how many banks it has seen, and a tooltip says
when a bank was last seen if that is more than a day ago. Every character that
sells in the same auction house as the one you are on is counted, and the
account's shared bank with them.

The usual price is a median, so one day of a cornered market does not move it.
Today is left out of it: today is what it is held against.

Trend is there so you do not sit on something that keeps losing value. It
shows a rate only when the last 14 days agree on a direction: later days
cheaper than earlier ones far more often than chance would have it. A price
that jumps up one day and down the next shows "none", however big the jumps.
Click the Trend header twice to bring what is falling to the top, or tick
"Only what has been falling steadily" under Options. Something falling but
above its usual price today is the clearest case to sell.

What it does not do: it lists nothing for you and does not say how many units
the market will take at that price, so check Sold/day and Listed first. Items
bound to a character are left out. An item listed on fewer than 5 of the last
14 days has no usual price, and neither has gear with a random suffix: both
show a price and a value but no verdict. A trend takes 7 days, looks two weeks
back and no further, and says nothing about tomorrow. Characters of the other faction, or on
another kind of realm, are not counted until you log in to one of them. Mail
and what a character wears are not read.

## Auction history

The **History** tab, or `/tw history`, answers one question: were your
speculations worth it? It keeps what your characters list, sell, buy, craft,
disenchant and fill Waylaid Crates with, and the **Trades** view sets each sale against what its units cost you:

| Column   | What it is                                                                   |
| -------- | ---------------------------------------------------------------------------- |
| When     | When it sold; for what is still held, when it was bought or crafted          |
| How      | Crafted, Disenchanted, Blackwater, Speculation or Own stock (below)          |
| Status   | Sold, Vendored, Holding, or Used                                             |
| Units    | How many                                                                     |
| Cost     | What they cost you                                                           |
| Return   | What the sale left after the cut, or what it would fetch now after the cut   |
| Lost     | Deposits lost on listings of it that expired or were cancelled               |
| Profit   | Return less lost deposits and cost                                           |
| Margin   | Profit as a share of the cost                                                |
| Held     | How long from buying or crafting to selling, or to today                     |
| vs Usual | The price against the item's usual one: above 0, it sold at a good time       |

How you came by the units decides what they cost:

- **Crafted**: made by one of your characters. The cost is the reagents: those
  you bought at auction at what you paid, the rest at what they would have cost
  to buy when you crafted, from a vendor or your own house.
- **Disenchanted**: what disenchanting gear gave. The gear's cost, postage
  included, is shared out over the materials by what each was worth then. Gear
  of unknown cost gives materials of unknown cost: own stock.
- **Blackwater**: bought in one auction house and sold in the other, such as from
  Blackwater to your faction's. The cost is what you paid.
- **Speculation**: bought and sold in the same house.
- **Own stock**: gathered, looted, or had before Tradewinds kept track. Nobody
  knows what it cost, so its row shows what it sold for and no profit; its
  tooltip, and its row in the table under the list, count the sale as gain, less
  the deposits and postage lost on it.

Units are matched oldest first, the way they came in. A sale is also charged the
deposits that earlier listings of the item lost when they expired or were
cancelled, since relisting is part of what the trade cost. What no sale has
made up for yet goes on what you still hold of the item, or, if none is left,
on what was used of it; an item of yours with no cost at all gets a row of own
stock for them. So every lost deposit is in some row's Lost, and the
**Profit** at the bottom takes all of them off, held and used included, not
only those of sales. Postage for mailing
units to another character goes on those units' cost, as a Blackwater flip
usually needs; own stock has no cost, so its share is in its Lost, taken with the
units when they sell. What you bought or
crafted and have not sold is **Holding**, valued in your faction's house after
the cut, at today's price or its usual one, whichever is less: a price far
above the usual is often a few listings nobody buys. The tooltip has both, and
the trend. **Used** is what
the account no longer has in any bag, bank or open auction it has seen: drunk,
learned, equipped, vendored before it was noted, or still in the mail. It is left out of the sums,
apart from its lost deposits.
Gear you disenchant is not Used: its cost moves to what it gave. A disenchant is
noted when you cast it: the gear is what your bags hold one fewer of after the
cast, and what it gave is what the loot window holds right after.

Goods you fill a Waylaid Crate with are Used as you fill it, and the row's
tooltip names the crate. They come off what you bought or made **newest
first**, not oldest: goods for a crate are mostly bought to fill it, right
before, and a sale afterwards should not be charged for them. On 2026-12-09
thirty Truesilver Bars bought at 27s went into three Artisan Ingots crates;
until crates were noted, the transmuted bars sold after them were charged 27s
each and showed a loss. A crate is noted when its Stock Crate spell is done,
with the goods of it that left your bags. Fills from before this was noted have
been added to the history by hand where purchases show them; their tooltip
says so.

Under the list, a small table sums up each way of trading: crafting, Blackwater
flips, speculation flips and disenchanting. Each row has its sales, how many made a profit,
cost, return, lost deposits, profit, margin, and what is still held. A fifth row,
own stock, is what was sold with no cost known, gathered, looted or had before
Tradewinds: its sales and their return are all gain, less the deposits lost listing
it and the postage of mailing it, so the table has every lost deposit. Its profit is not in the bottom line's, which
is the profit of what had a cost, unless own stock is clicked to list it alone. It
follows the period and the search, never the options, so all five always show. It stays in the
**Every event** view too. Click a row of it to list that way of trading alone, with the
bottom line summing only it ("Crafting only"); click it again for them all. From
**Every event**, the click opens the trades. Point at one for its money by kind,
down to its profit: sold at auction, sold to vendors, the auction cut, bought,
reagents bought or made, reagents of your own, disenchanted gear, postage and
deposits lost.

Point at a row for its price and its money the same way, down to its profit, with
a craft's reagents each by name. The bottom of the window adds up what is shown: the profit, as a
share of what you spent, and what is still held at what it is worth. Beside them,
Listed is what every listing you have up in either house would bring at its price,
after that house's cut; the search narrows it too. It counts what has no cost, which
Holding leaves out, and prices it at your asking price, not the market's. Options shows or hides each kind of trade, so ticking
only Crafted sums your crafting alone. The dropdown at the top picks how far
back to look; what is still held always shows.

The **Every event** view is the plain record: each listing, sale, sale to a vendor, purchase,
craft, disenchant, stocked crate, auction that came back and mail of goods sent, with the house's cut,
deposits and postage, and the gold each moved. **This character only** leaves
out your other characters there. Its bottom line adds up what was sold, what was
bought and the gain; the gain has the cut, lost deposits and postage taken off.
A row's tooltip adds only what the row does not show: what became of a listing,
who bought or sold, each reagent of a craft.

A listing is noted the moment you post it and a craft the moment it is made.
A sale to a vendor is noted from the merchant's buyback list, while the merchant
is open, and only for an item the history already has, so grey junk stays out.
Bought back, it is taken out again. The buyback list lasts until you log out, so
what you sold before Tradewinds was watching is noted at the next merchant you
open. In the Trades view it is a sale with no cut, **Vendored**. Everything else
is noted when you take it out of the mailbox, because only the mail says what
happened. Mail you have not collected yet is not in the list.

What it does not do: it knows nothing from before it was installed, and nothing
of a character until you log in to it. A craft counts the recipe's usual yield.
Whether units are held is judged from the bags and banks it last saw, so a bank
you have not opened since moving things around reads as it was.

## Speculation

The **Speculation** tab, or `/tw spec`, lists cheap reagents that dear goods
are made from. A crafter of a dear good can pay far more for a cheap reagent of
it than the reagent usually costs, and when the good is in demand, they do. On
2026-12-09 Fire Oil, usually 55c, sold for 32s and more within hours, because
Elixir of Holy Power is made from it. The tab is for buying low and waiting for
a spike: it opens sorted by Peak, what a reagent's spikes bring, and vs usual
tells what is cheap today.

| Column     | What it is                                                                      |
| ---------- | ------------------------------------------------------------------------------- |
| Held       | Units your characters hold, in banks, bags and the account bank                 |
| Yours      | Units you have listed now                                                       |
| Usual      | What it usually goes for in your faction's auction house                        |
| Now        | Its cheapest listing now; green when spiking, at three times the usual or more  |
| vs usual   | How far Now is above (+) or below (-) the usual price                           |
| Peak       | What a spike brings, as a multiple of the usual price (below)                   |
| Spikes     | Days this month it spiked, at three times the usual price or more               |
| Can pay    | The best price to sell it at (see below)                                        |
| Room       | Can pay as a multiple of the usual price: how far it can rise                   |
| Need/day   | Units crafters use a day to keep up with what its products sell                 |
| Supply     | How many days of that need the units listed now would cover                     |
| Buy all    | About what buying every unit listed now would cost                              |
| Deposit    | What keeping one listed for a day costs, rounded down, at least 1c              |

Peak is the higher of two: the middle one of the item's spike days, and the
dearest it sold for within an hour. The daily history averages an hour's spike
away, so the updater keeps the cheapest listing of each hourly scan while units
left by the next one. The highest spike day is left out: a day's market value is
what was listed, not what sold, and Grave Moss, usually 5s 42c, had a day at 41g
while the dearest it sold for within an hour was 24s. Held counts what the
Holdings tab last saw.

What crafters can pay is the product at its usual price, less the auction
house's cut and the other reagents, over the units of this one a craft takes.
Two rules keep the counts honest. A product counts only when it sells at least
once a day: a product nobody buys makes no demand. And a use counts only when
crafting it pays at the reagent's usual price. Six Thick Leather make one Rugged
Leather, which sells thousands a day, but it sells for less than the leather,
so nobody makes it that way. A product made two ways counts only toward the
cheaper of them. A way with a cooldown is left out unless every way has one:
Transmute: Iron to Gold turns a 3s 72c Iron Bar into a 12s 93c Gold Bar, but
only once an hour, so Tradewinds counts Gold Bars toward Gold Ore instead. Made
only by transmutes, as Essence of Earth is from Essence of Fire or Living
Essence, a product counts toward the cheaper of those alone.

**The best price.** A seller sets one price, and at that price only the
crafters who can pay it still buy. A dear product lets its crafters pay a lot,
but if it sells twice a day, so do they. So Can pay is the price that earns the
most a day: the price, less the usual one, times the units a day bought by the
crafters of every product that can pay it. Herb A in the tests shows it. Batch
B's crafters can pay 4s 75c a unit but buy 0.4 a day; Oil O's can pay 1s 4c and
buy 400. The best price is Oil O's, though Batch B pays four times as much a
unit. A reagent is listed when its best price is at least twice its usual one
and still finds at least 10 buyers a day. Untick **Only room to double the
price** under Options to list any reagent crafters can pay more than its usual
price for. Reagents a vendor sells never run short, so they are never listed.
Each recipe's own figures are under the list when you click a reagent.

**The wave**, under Options, is the early signal: a reagent whose products are spiking now, at
twice their usual price or more, while it is still under one and a half times
its own. Only a product whose crafters use a fifth or more of the reagent counts:
a spike in something that takes a sliver of it cannot move its price. Prices
here are the cheapest listing, what a buyer pays, not the market value, which a
few dear listings can drag far above it. Point at a row for every use, with what crafters can pay at today's
price of a spiking product, how short the supply is, the deposit against one
sale, and how often it spiked.

Under **Options**: the usual price to stay under (1s, 10s at first, 1g, or
any), only what has not spiked yet, only reagents of what is spiking now, only
what you can craft, and only big volume, where crafters use 100 or more a day.
That last one is on at first. **Type** narrows the list to one kind of item:
herbs, ore and stone, bars and grinding stones, meat and fish, leather and
hides, cloth, enchanting materials, elementals, engineering parts, gems, dyes
and other trade goods, drops and quest items, consumables, or gear and the
rest. The types follow the game's own item classes; ore is told from bars by
whether a recipe makes it, and the alchemists' fish, which the game files with
other trade goods, count as fish.

**Click a reagent** and the panel under the list shows every recipe it goes
into. For each: the product, its profession, and how many a craft takes and
makes; what the product usually goes for, costs now and sells a day; what
crafters can pay for the reagent and use a day; and whether the recipe counts. A
recipe that does not count says why: its product sells under once a day, it
costs more than it sells for, or the product is made more cheaply another way.

A spike day is a day whose market value was at least three times the usual
price, with at least a quarter of the usual units listed; fewer than that, and
it is a few leftover listings, not a market. Umbral Market's history has one
value a day, the average of its hourly scans, so a spike of an hour or two shows
far weaker than it was: on 2026-12-09 Fire Oil's day counts as 2s 44c. The
updater reads every hourly scan itself, so it keeps what the day hides. Per
item and day it notes the dearest the cheapest unit was, and the dearest it was
while units left before the next scan. A price units left at is one somebody
paid, mostly. The row's tooltip says what the hourly scans saw.

What it does not do: it does not know which classes are played, so which
reagents matter to the specs on your realm is yours to judge. Sold per day of a
product counts every unit that left the house, crafted or not. The hourly
ceilings start when the updater does, so the month behind them fills in over a
month. Units also leave when an auction ends or is taken down, which is why a
drop of fewer than three units, or 2% of those listed, does not count; a price
units left at is still a lead, not a receipt. Room is what crafters could pay,
not what they will: a listing that never sells keeps costing its deposit.
It watches your faction's house only.

## Craftsman's Writs

**Writs**, under the Writs & Crates tab (switched on under Options › AddOns), or `/tw writs`, lists every Craftsman's Writ with what it
costs to fill. A writ is a crafting order: it starts a quest to take one crafted
item (200 for ammunition) to a customer, for reputation with the supply faction
and a little gold. Since the hotfixes of 2026-12-08 each writ can be done once
per character, and three of them complete "Special Deliveries", worth 4000
reputation.

Each row is a writ, priced in your faction's house:

- **Writ for** is the item it asks for, with the count when it is more than one;
- **Tier**: Journeyman writs need no level, Expert writs level 20, Artisan
  writs level 35;
- **Writ** is the cheapest writ listed now, and **Listed** how many there are;
- **Item** is the cheapest unit of what it asks for, and **Craft** what one
  costs to make by its cheapest recipe, with each reagent at its cheapest buyout
  or what a vendor asks;
- **Fill** is the count at the cheaper of the two, and **Total** the writ and
  its fill;
- **Rep** is the reputation the quest gives (175, 225 or 300 by tier), and
  **Per 1k rep** the total for each thousand of it, the column it sorts by at
  first;
- **Done** marks a writ this character has done, and **Turn in** says where the
  customer is.

The tooltip adds who on the account can make the item, the customer's name and
the gold the quest pays (up to 1g, 2g 50s or 6g by tier). The bottom line adds
what the three cheapest writs not yet done come to, which is the cheapest way
through Special Deliveries. Under **Options**: one tier or any, only what this
character has not done (on at first), and only writs on the auction house.

The writs, what each asks for and where it goes come from AllTheThings; a writ
whose item nobody lists and nobody can price has no Fill. Craft counts a
reagent's cheapest listing however few there are, so a fill that leans on one
thin listing can cost more by the time you buy.

## Item tooltips and the auction house

Every item's tooltip, wherever the game shows it, gains its auction price in
your faction's house: "1g 20s +35%". That is the newer of two: the last hourly
scan, or what you saw there yourself since. The percentage is how far one unit
is above (green) or below (red) its usual price. With Auctionator, the price
takes over Auctionator's own "Auction" line, so only one shows; items Tradewinds
has no price for keep Auctionator's. Without it, or with that line switched off
in Auctionator, Tradewinds adds an "Auction" line of its own, which its window leaves out.

What you see at the auction house is noted as you search, and every tab prices
with it, not only tooltips. A commodity search lists every unit, so its price is
worked out as the scans do: the average of the cheapest 15% of units. A browse
shows only the cheapest of each item, which stands in. With Auctionator, every
price it notes counts too: its full scan, its searches, its sell tab. Each gives
the cheapest unit, and a scan the units listed. Run Auctionator's full scan and
every item it saw is newer than the last price file, updater or not. Gear is
left out for now: Auctionator keys it by item level, not by suffix.

**Full scan.** Tradewinds has a full scan of its own: the **Full scan** button
under the auction house's bottom right corner, or `/tw scan` with the auction
house open. It asks the server for every auction in the house at once, then
prices each item as the hourly scans do: the average of the cheapest 15% of
units, the cheapest unit, the middle one and the units listed. An item the
price file lists and the scan found none of is gone from every tab. Only
buyouts count, and random-suffix gear is left out. The server allows one full
scan in 15 minutes, whether Tradewinds or Auctionator asks, so the button
counts the minutes down. Items the game has not loaded yet get 20 seconds,
then keep the price file's price. Closing the auction house before the scan is
read stops it, and nothing changes. A full scan sees only the house you are
at: Blackwater's prices stay the price file's until you scan there. Each full scan
also counts into that house's sold per day (see [Sold per day](#sold-per-day)).

The house is told by its auctioneer: one of a faction keeps that faction's
house, and Blackwater's belong to none. Auctionator itself keeps one price per
realm for both. The bottom of the window counts what was seen since the price
file: **· 1,204 seen**. What a newer price file outdates is forgotten at
login, and anything after a week.

**Spikes that never last.** A seller can prop a price up by buying out the
cheap units and listing them dear. The price looks like a spike, but nobody
pays it, and it is gone the next day. The Green Hills of Stranglethorn pages
did this in December 2026: one page at a time spiked, and 31 of their 33 spike
days fell back the next day. Across the whole house about half of all spikes
did. The Buy Now warning below names such an item.

At the auction house, buying a stack opens the Buy Now dialog, and a warning
appears above it in three cases. One is a price per unit at least 10% over what
crafting the item costs you. One is a price of twice the usual one or more. The
third is an item whose spikes never last, as above, bought at its usual price
or more: bought to resell into a spike, it bets that one spike lasts when none
has. The warning says how much more the stack costs than making it, how many
times the usual price it is, or how the item's spikes went. Auction prices here come from hourly scans,
and between two of them a seller can buy out the cheap listings and relist at
many times the price. The price in the dialog is the live one. The warning
changes nothing about the purchase: Buy Now still buys.

The game says which recipes a character knows only while its profession window
is open. Tradewinds remembers each recipe a character was seen to know: what its
profession window listed as learned, what it learned since, and what it
crafted. Open each crafter's profession window once so all its recipes count.

Both can be switched off under **Options**, in the Crafting tab, under "Outside
this window".

What it does not do: the warning covers stacks bought by quantity, not a single
item such as a piece of gear chosen from a list. An item with no spike record
gets no spike warning, even when a seller props up another item of its set: on
the evening one page was bought, page 24 of the Green Hills had never spiked.
The record is daily, so a spike that rose and fell within one day counts by
the day's average. A recipe a character has
forgotten in the game stays remembered.

## Waylaid Crates

**Crates**, under the Writs & Crates tab, or `/tw crates`, lists the 30 Waylaid Crates with the
cheapest way to fill each. A crate takes any one of the goods it lists, such as
20 Peacebloom or 10 Briarthorn for an Apprentice Herbs crate. Marcy Baker or
Dokimi pays Merchant's Favor and a little silver for it, whatever fills it: 5,
10, 15 or 20 Favor by tier, twice that for crafted goods (Fabrics, Ingots,
Parts). A filled crate gives no reputation of its own. Reputation from crates
comes once: "You're Hired!" asks for three filled crates of any tier and gives
3000, and the bottom line says what the three cheapest come to, or that this
character has done it.

Each row is a crate, priced in your faction's house: the cheapest empty crate
and how many are listed, the cheapest fill at its market value, the two
together, the Favor it pays and the total for each Favor, which it sorts by. A
fill needs its units listed: one with too few is shown in red and loses to one
that can be bought, though dearer. Point at a row for every way to fill it,
cheapest first, with how many of each are listed. Right-click puts the crate and
its fill on the shopping list. Under **Options**: one tier or any, and
only crates on the auction house.

The goods each crate takes come from method.gg and timesaver.gg, since the game
decides them on its servers. The game files do hold how many of each a crate
takes, and the tooling checks every list against them before it ships: they
agree for all 30 crates, and settle that a Journeyman Textiles crate takes 20
Wool Cloth, where the two guides disagree. The Favor is timesaver.gg's; for
Artisan crates it is players' reports, and their silver is unknown. Forged
Delivery Receipts, which turn a crate into reputation from Friendly, are left
out: the guides disagree on what they cost and give.

## Disenchanting

The **Disenchant** tab, or `/tw de`, lists gear that can be disenchanted beside
what disenchanting it is expected to give, priced in your faction's house and
at Blackwater side by side. The dropdown at the top picks the gear: **Buy to
disenchant** lists what either house has up, and **What you hold** lists what
your characters keep in their banks and bags.

| Column               | What it means                                                         |
| -------------------- | --------------------------------------------------------------------- |
| iLvl                 | Item level, which decides the materials                               |
| Skill                | Enchanting needed to disenchant it                                    |
| Alliance (or Horde)  | Its price in your house; for what you hold, what it sells for after the 5% cut |
| Blackwater           | Its price at Blackwater; for what you hold, what it sells for after the 15% cut |
| Where                | The cheaper house to buy in; for what you hold, the better sale, or a vendor if it pays more |
| Disenchant           | Each material's chance, times its average count, times what it sells for |
| Gain                 | Disenchant less the price in the Where house                          |
| Margin               | Gain as a share of that price                                         |
| Units, Sold          | Listed and sold per day where it is cheaper; for what you hold, how many |

The price the gain is not counted from is grey. Materials are counted at what
one sells for in your own house after the cut. That is today's
price or its usual one, whichever is less, or an older price when none is
listed. Gear you hold is counted the same way in each house, but only where it
is listed. Bought at Blackwater, gear needs no mail: the buyer can disenchant it
and carry the materials home. Point at a row for each material, its chance and
what one brings. Under **Options**: the buy price, only gear with a gain, and
only what your character's Enchanting can disenchant. The bottom line shows
that skill. Right-click a row of gear to buy and it goes on the
shopping list.

Until the updater has an item's level from a scan, the tab asks the game, and an
empty list says how many items it is still reading.

What it does not do: the game's own tables give the item-level brackets, and the
tooling stops if they change. The materials and their odds are the classic
table from warcraft.wiki.gg. The materials and amounts matched every disenchant
noted so far, five brackets of them; the odds need many more. The game also
marks some gear as never disenchanted, such as enchanter's wands and PvP rank
rewards; those are left out, but its tables lack most old items, so an odd
piece may still slip through.

## Twinks

The **Twink** tab (switched on under Options › AddOns), or `/tw twink`, is a shopping list for a character kept at a
level cap. Pick a class and a role, and type the cap beside them; the list
follows as you type. It starts at your character's class and the bracket of its
level: 19, 29, and so on, and an empty box goes back to that. The
first dropdown picks **Gear** or **Consumables**.

Gear is what either house has up that the class can wear and the cap allows. Mail
and plate wait for level 40, as they do for hunters, shamans, warriors and
paladins. Each piece gets a score: its stats from the game, weighted for the
role. Weapon damage per second counts for a melee weapon, a bow or a wand,
whichever the role uses. Any quality counts: where nothing green fits the cap, a
white helm or shoulders is the best of its slot, even if the game reports no
stats for it. The level needed is the one on the item's tooltip, which can be
higher than the item table's: Forever asks 36 of Fire Goggles, which the table
leaves at none.

| Column      | What it means                                                       |
| ----------- | ------------------------------------------------------------------- |
| Slot        | Gear slot, or kind of consumable                                    |
| Req         | Level needed                                                        |
| Score       | Stats weighted for the role                                         |
| Speed       | Seconds between a weapon's swings                                   |
| Upgrade     | Score over what your character wears in that slot                   |
| Alliance (or Horde), Blackwater | Its price in each house; the dearer is grey     |
| Where       | The cheaper house                                                   |
| Listed, Sold | Listed and sold per day where it is cheaper                       |

The list keeps the best of each slot: two rings and two trinkets, the better held
against the weaker ring you wear. A two-hand weapon is held against main and off
hand together. Each weapon slot also keeps its fastest and its slowest weapon
of those within 85% of the slot's highest damage per second, marked fast and
slow. Upgrade shows only when the class is your character's own, since
only then is what it wears the twink's. Point at a row for the stats behind the
score. Consumables are the potions, elixirs, flasks, scrolls, food, weapon
stones and oils and bandages the cap allows, the three strongest of each.

**Shopping list** puts every row shown on the shopping list; right-click puts
one. The bottom line says what all the rows cost together. Under **Options**:
the buy price, only the best of each, only upgrades, and only gear your
professions allow. That last one is on at first: gear whose tooltip asks for a
profession, such as engineers' goggles, shows only when the character you are
playing has it at that skill. Turn it off to shop for a twink with other
professions.

What it does not do: the role weights are a rough guide, not a theorycraft, and
the classic rules for who wears what are not yet checked against Forever. A one-hand
weapon is shopped for the main hand only. Until the updater has an item's level
and slot from a scan, the tab asks the game, which reads every listed piece once.

## Shopping and Selling

Right-clicking a row makes the shopping list called **Tradewinds** hold what that
row asks you to buy, and the chat says what is on it. Each right-click clears the
list first, so it always holds one row's shopping:

- **Crafting**: the reagents of one craft, leaving out those a vendor sells;
- **Blackwater** and **Speculation**: the item;
- **Writs**: the writ and the items it asks for, with their count;
- **Crates**: the empty crate and its cheapest fill;
- **Disenchant**: the item, when buying to disenchant;
- **Twink**: the item;
- **Holdings**, **History** and **Cancelling**: the item.

A left-click only selects the row, and shift-click still puts the item's link in
chat.

**With Auctionator**, the list is Auctionator's, an exact search by name with the
count to buy. At the auction house its Shopping tab opens and searches them
straight away, as its own temporary list. Keep a list of your own under another
name: Tradewinds only ever touches the one called Tradewinds. An Auctionator too
old to take a list puts nothing on it, and the chat says so.

**Without Auctionator**, Tradewinds adds three tabs of its own to the auction house,
after its Auctions tab, so you do not need it for shopping, selling or cancelling. They cover
the auction house's own page while chosen; a click on one of the game's tabs
brings that back. With Auctionator loaded they are not there at all, and its own
Shopping, Selling and Cancelling tabs serve.

**Shopping** keeps lists of items to buy on the left, and on the right what is
up for the item chosen in one: each listing's item, price, units, whether it is yours,
and its total. The list called Tradewinds is what right-click fills, and
right-clicking a row at the auction house opens Shopping on it, its first item
chosen. Choose another list, make one or delete one at the top left. Add an item
by typing its name, with " x20" for a count; right-click an entry to take it off.
An item Tradewinds knows is matched by its id; a name it does not know, or one
typed in the search box at the top, lists on the left every item the house finds
for it, to choose from, as the game's Buy tab does; right-click one to put it on
the list, and clear the box for the list again. A commodity is bought from its
cheapest units: set the quantity, and beside **Buy** its unit and total price
show, as in the game's buy frame, and the listings they come from are marked.
One click buys, unless the house's price has risen since: then the new price
shows and a second click pays it. Your own units are never bought. Gear is
bought one auction at a time: click a listing, then **Buyout**.

**Selling** lists what your bags hold that the house takes, with its price here
and its value, the dearest first. Click one, or right-click it in your bags, to
see what is up for it: one row a price, with its units and whether any of it is
yours, as the game's own sell frame lists them. The price starts a copper under the cheapest listing, or
at the price of your own when yours is the cheapest; with nothing up, at its
usual price here, else the price file's. Click a listing to price under it
instead. Set the unit price, quantity (**Max** for all, off when it is already all) and duration, which starts
at the one the Deposit column is worked out for. A table beside them shows, in
the game's words, the deposit and total price, then what the units cost where
History knows it (what you gathered costs nothing), the profit if it sells (the
total after the house's cut, less that cost), the usual price, and how far yours
is from it. **Post**
puts it up. When the game asks you to confirm a post, its own dialog asks, and
accepting it posts. History notes the listing as it does any other.

**Cancelling** lists your auctions in this house: units, your price for one, how
long each has left, and which sold. **Check prices** searches each item once and
sets beside it the cheapest one up that is not yours: **undercut** when that is
cheaper than yours, **lowest** when it is not. Undercut auctions sort first.
**Cancel undercut** takes down the first of them, one auction a click, since the
house takes a cancel only from a click; **Cancel** takes down the one chosen, and
shows what cancelling costs when it does. Post them again from Selling.

What they do not do: bid, or post several items in one go.
These pages are checked against the game's interface code and the stand-in the
tests use, not yet in the game: how they look and whether the house takes
every post and purchase as sent is unseen. Where the house takes no copper,
prices go a silver under instead; whether Forever's does is unseen too.

## Sold per day

The price source's own sales figure is a regional average for one auction
house: the same number for every house. It is far too high for Blackwater,
which is a fraction of the size. So the updater counts per house instead. Each
hourly scan, the units of an item that are gone since the scan before were sold,
expired or cancelled; multiplied by the share of auctions that end in a sale,
that is the units sold. A week of this is kept.

Your own full scans count too. An hour counts only what left between its two
scans, net of what was listed again, so a full scan in the middle of an hour
splits it and catches the units that were bought and replaced within it. One at
14:30 on 2026-12-11 found 3.6% more units leaving in its hour. A scan also joins
two scans the updater could not compare, as when it missed an hour. The updater
reads your scans out of the game's saved file, which the game writes when you
`/reload` or log out, and counts those of the last 12 hours.

Hover the Sold/day header, or either Sold/listed header on the Blackwater tab, to see
how many hours of scans the figure is counted from, and how many of your full
scans are among them.

Until a house has been watched for a while, the figure leans on the regional
average, which weighs as much as one day of watching. For Blackwater the
average is first cut to Blackwater's size against the two faction houses.

What it does not do: it is an estimate, not a count of sales. Something bought
and relisted within the hour is missed, the share of auctions that sell is a
regional value, and hours when the updater did not run are not counted at all.
Gear with a random suffix is counted per item, every suffix together, because
the regional figures it is weighed against are per item too.

## Where a recipe comes from

The breakdown of a recipe names the item that teaches it and what that item
costs on the auction house. It also says where else to get it: the vendor and
the zone, the creature or dungeon that drops it, or the quest that rewards it.
For a vendor it gives the currency and the reputation needed, green or red by
your own standing. And it says how many crafts pay the recipe back. Hover the recipe item for every source,
the other faction's included.

What it does not do: it covers about seven in ten recipe items; the rest have no
source in the database it is built from. A vendor's name appears a moment after
the first time it is shown, because the game has to be asked for it.

## Filters and columns

At the top of the crafting tab:

- the **category** dropdown narrows a profession to one kind of product;
- the **search box** matches recipe names as you type;
- **Max skill** hides recipes that need more skill than the number you enter,
  and is remembered per profession;
- **Learned only** hides recipes your character has not learned.

Under Options, **Recipe source** keeps only the recipes learned one way: from a
trainer, a vendor, a drop, a world drop, a quest, and so on. It also lists every
reputation and standing the profession's recipes need, such as **Friendly with
Azeroth Commerce Authority**, with how many recipes each has. Each profession
keeps its own choice, and the bottom line names it while it is on. It counts
only sources your faction can use. A recipe needing Honored is not listed under
Friendly.

**Show** hides recipes that have no price, hides those that sell
less than once a day, and decides whether a reagent you could craft yourself is
costed that way. **Columns** switches any column but the name on or off; the
name takes the room a hidden column leaves. The Blackwater, Holdings, History,
Speculation, Writs, Crates, Disenchant and Twink tabs each have their own search box and their own
Columns list; the Advance page has its own Columns list.

What it does not do: Learned only knows the character you are logged in on, not
your other characters.

## Fresh prices

The game's auction houses are published about once an hour. The updater runs
when you run it: it fetches a house only when a new scan is out, and writes it
where the addon reads it. Until about an hour after the last scan it asks
Umbral Market nothing at all; after that each run is one small question,
whether a new scan is out. A few times a day it also fetches the daily price
history of your faction's house, which the usual prices and the
spike days come from. Each scan it reads also adds to the hourly ceilings and to
sold per day, which counts only the hours the updater saw both ends of. Run it
now and then and these fill in slowly; let it run while you play and they fill
in as you play.
Type `/reload` in game to pick up a new scan. The bottom of the window says how
old the prices are, and when the next scan is due. Past that time it says
**Newer: /reload**. If the updater has looked since and Umbral
Market had no new scan out, it says how late the scan is instead, and when the
updater last looked: **Scan 17 min late, checked 13:40**. When it will come
is Umbral Market's to say; the updater keeps asking.

Forever has one auction house per region, kind of realm (PvE, PvP, Roleplay,
Roleplay PvP) and faction, plus Blackwater. The addon works out yours from your
character and tells the updater, which fetches only the houses your characters
use and the Blackwater that goes with each.

Installed from a release zip, the addon starts with the prices of every house
as they were when the release was built, and the bottom of the window says how
old they are. They are good for a first look, not for trading: the updater
replaces them with your houses' latest scans. Until it does, the bottom of the
window says **Get the updater**; click it for what to do and the address of
the install steps, ready to copy. Prices already over three hours old when the
game loaded them say **Update prices**, clicked the same way.

On Windows, `TradewindsUpdater.exe` from the release page installs both parts.
Double-clicked, it finds the game and installs the newest release of the addon,
or updates an older one. It copies itself to `%LOCALAPPDATA%\Tradewinds`, adds
**Tradewinds prices** to the Start menu and fetches prices, then shows what it
fetched in a small window. Opening **Tradewinds prices** fetches again. The
window offers a newer release of the addon when one is out, and **Remove**,
which takes away all the updater put there; the addon stays. It needs no Python
and no admin rights. It runs the updater that came with the addon, so updating
the addon updates it too. What it did is in `updater.log` in that folder.

Its box **Fetch prices on its own while WoW: Forever runs** adds a Task
Scheduler task, **Tradewinds prices**, that starts one small process when you
log in to Windows. It looks every two minutes for the game's `Wow.exe` in your
`_forever_` folder and fetches only while the game runs. Untick the box to
remove the task.

On Linux, one command does the same:

```sh
curl -fsSL https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/tradewinds-install.py | python3 -
```

It looks for the game in Wine, Lutris, Steam (Proton) and Bottles prefixes in
your home and on mounted drives. If it finds none or several, it asks for the
folder: `python3 - --wow-dir "/path/to/_forever_"`. Run it again for newer
prices; it also updates the addon when a new release is out. With `--auto` it
adds a systemd user timer that runs the updater every two minutes, which does
nothing unless the game is running; once added, running the line again keeps
it, and `--remove` stops it. Neither updates the addon on its own. An existing
`Data/` folder is kept, as the updater wrote it. A copy installed from the
source is never replaced.

What it does not do: macOS has no installer. The updater itself is plain Python 3
and takes the game folder as `--wow-dir`, so it can be run from a scheduler there.

## Trivia

The Blackwater tab's two Sold/listed columns, one per house, exist because the
first version showed one regional sales figure for both houses, which is far too
high for Blackwater (`75c59a1`).
