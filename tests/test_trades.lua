-- The History tab's Trades view, under plain Lua 5.1: crafts noted as they are made,
-- then the history replayed into trades and worked against hand-made numbers, then the
-- page that shows them.
-- Usage: lua tests/test_trades.lua <addon dir> <fixture dir>
local addonDir, dataDir = arg[1], arg[2]
package.path = arg[0]:match("^(.*)/[^/]*$") .. "/?.lua;" .. package.path
local Stub = require("wow_stub")

local failures, checks = 0, 0
local function eq(actual, expected, label)
	checks = checks + 1
	if actual ~= expected then
		failures = failures + 1
		io.stderr:write(("FAIL %s: got %s, expected %s\n"):format(label, tostring(actual), tostring(expected)))
	end
end

local ns = Stub.LoadAddon(addonDir, dataDir)
-- What Herb A and Potion P usually go for in the Alliance house, and Potion P falling 8% a week.
Tradewinds_Prices.houses["us-rppvp-alliance"].usual = "100:250:14:0;102:900:14:-8"

-- Kythe holds one Potion P in its bags and one Cloth C in its bank. The history so far,
-- by Tiptoe: ten Herb A bought at Blackwater, four sold at home after a listing of them
-- expired; one Oil O bought at home and three sold, two of them from stock bought nowhere;
-- two Cloth C bought at Blackwater.
local now = os.time()
local DAY = 86400
local KYTHE, TIPTOE = "Player-91-0000000A", "Player-91-0000000B"
local HOUSE, BLACKWATER = "Alliance Auction House", "Blackwater Auction House"
TradewindsDB = {
	vendorBuy = { [3371] = 4 },
	holdings = { characters = {
		[KYTHE] = { name = "Kythe", surname = "Fiddlepaw", house = "us-rppvp-alliance", bags = { [102] = 1 }, bank = { [108] = 1 } },
		[TIPTOE] = { name = "Tiptoe", surname = "Battlehammer", house = "us-rppvp-alliance", bags = {} },
	} },
	history = { events = {
		{ t = now - 10 * DAY, who = TIPTOE, kind = "bought", key = 100, name = "Herb A", count = 10, price = 1000, from = BLACKWATER },
		{ t = now - 8 * DAY, who = TIPTOE, kind = "bought", key = 103, name = "Oil O", count = 1, price = 400, from = HOUSE },
		{ t = now - 6 * DAY, who = TIPTOE, kind = "expired", key = 100, name = "Herb A", count = 4, deposit = 30, from = HOUSE },
		{ t = now - 5 * DAY, who = TIPTOE, kind = "sold", key = 100, name = "Herb A", count = 4, price = 1200, cut = 60, usual = 250, from = HOUSE },
		{ t = now - 3 * DAY, who = TIPTOE, kind = "bought", key = 108, name = "Cloth C", count = 2, price = 3000, from = BLACKWATER },
		{ t = now - 2 * DAY, who = TIPTOE, kind = "sold", key = 103, name = "Oil O", count = 3, price = 1500, cut = 75, from = HOUSE },
	} },
}
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Trades, db = ns.Trades, ns.db
local events = db.history.events

------------------------------------------------------------------------
-- Crafts
------------------------------------------------------------------------
-- Potion P: two Herb A and an Empty Vial a craft. Three made in a row are one event.
for _ = 1, 3 do
	Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 9001)
end
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "target", "Cast-2", 9001)
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 1234)
eq(#events, 7, "crafts of one recipe in a row are one event; another's cast and a spell that crafts nothing are none")
local craft = events[7]
eq(("%s %s %s x%d crafts %d by %s"):format(craft.kind, craft.key, craft.name, craft.count, craft.crafts, craft.who),
	"crafted 102 Potion P x3 crafts 3 by " .. KYTHE, "a craft: what was made and by whom")
-- Herb A is worth 200 at auction and sold by no vendor; the vial 11 at auction, 4 at a vendor.
eq(("%d x%d at %d, %d x%d at %d"):format(craft.reagents[1][1], craft.reagents[1][2], craft.reagents[1][3],
	craft.reagents[2][1], craft.reagents[2][2], craft.reagents[2][3]),
	"100 x2 at 200, 3371 x1 at 4", "with each reagent at what it would have cost to buy then, the cheaper way")

-- Two of the potions sold at home: the sale's mail, its money taken.
Stub.inbox = { {
	sender = HOUSE, subject = "Auction successful: Potion P", money = 2280, daysLeft = 30,
	invoice = { kind = "seller", name = "Potion P", other = "Buyer", bid = 2400, deposit = 0, cut = 120, count = 2 },
} }
Stub.Fire("MAIL_SHOW")
TakeInboxMoney(1)
Stub.inbox[1].money = 0
Stub.Fire("MAIL_INBOX_UPDATE")
Stub.Fire("MAIL_CLOSED")
local potionSale = events[8]
eq(("%s %s x%d usual %s"):format(potionSale.kind, potionSale.name, potionSale.count, tostring(potionSale.usual)),
	"sold Potion P x2 usual 900", "a sale keeps what the item usually went for in that house then")

------------------------------------------------------------------------
-- The replay
------------------------------------------------------------------------
local function Line(row)
	local parts = { row.name, row.status, row.how, "x" .. row.units }
	for _, field in ipairs({ "cost", "got", "lost", "profit" }) do
		if row[field] ~= nil and row[field] ~= 0 then
			parts[#parts + 1] = field .. " " .. row[field]
		end
	end
	if row.held then
		parts[#parts + 1] = ("held %dd"):format(math.floor(row.held / DAY + 0.5))
	end
	if row.margin then
		parts[#parts + 1] = ("margin %d%%"):format(math.floor(row.margin * 100 + 0.5))
	end
	if row.vsUsual then
		parts[#parts + 1] = ("vs usual %d%%"):format(math.floor(row.vsUsual * 100 + 0.5))
	end
	return table.concat(parts, " ")
end
local function Lines(rows)
	local lines = {}
	for index, row in ipairs(rows) do
		lines[index] = Line(row)
	end
	table.sort(lines)
	return lines
end
local function Find(rows, start)
	for _, line in ipairs(Lines(rows)) do
		if line:sub(1, #start) == start then
			return line
		end
	end
end

local rows = Trades:Replay()
eq(#rows, 7, "every trade, held lot and used lot")
-- Herb A: four of the ten at 100, sold at 300 less a 5% cut: 1140; less the 30 lost when they
-- expired and the 400 they cost: 710.
eq(Find(rows, "Herb A"), "Herb A sold transfer x4 cost 400 got 1140 lost 30 profit 710 held 5d margin 178% vs usual 20%",
	"bought at Blackwater, sold at home: a transfer, charged the deposit an earlier try lost")
-- Four of the ten Herb A mailed to another character for 30c: those four carry it.
table.insert(events, 3, { t = now - 9 * DAY, who = TIPTOE, kind = "mailed", key = 100, name = "Herb A", count = 4, postage = 30, to = "Kythe" })
local mailedRows = Trades:Replay()
eq(Find(mailedRows, "Herb A"), "Herb A sold transfer x4 cost 430 got 1140 lost 30 profit 680 held 5d margin 158% vs usual 20%",
	"the postage is part of what a Blackwater flip cost")
eq(Find(mailedRows, "Potion P sold"), "Potion P sold crafted x2 cost 408 got 2280 profit 1872 held 0d margin 459% vs usual 33%",
	"and only of the units mailed: the potions' Herb A carry none")
table.remove(events, 3)
-- Oil O: one of the three was bought at home, at 400; the other two nobody knows the cost of.
eq(Find(rows, "Oil O sold flip"), "Oil O sold flip x1 cost 400 got 475 profit 75 held 6d margin 19%",
	"bought and sold in one house: a flip")
eq(Find(rows, "Oil O sold stock"), "Oil O sold stock x2 got 950", "the rest from own stock: what it sold for, no cost, no profit")
-- Five Oil O mailed for 50c, 10 each: the one bought carries 10 into its cost; the four of
-- own stock carry 40, the two sold 20 of it, lost on their sale, the two not sold the rest.
table.insert(events, { t = now - 5 * DAY, who = TIPTOE, kind = "mailed", key = 103, name = "Oil O", count = 5, postage = 50, to = "Kythe" })
local oilRows = Trades:Replay()
eq(Find(oilRows, "Oil O sold flip"), "Oil O sold flip x1 cost 410 got 475 profit 65 held 6d margin 16%",
	"postage on what was bought is part of its cost")
eq(Find(oilRows, "Oil O sold stock"), "Oil O sold stock x2 got 950 lost 20", "own stock's share of it is lost on its sale")
eq(Find(oilRows, "Oil O used stock"), "Oil O used stock x2 lost 20", "and the share of what is not sold, lost on its own")
for _, row in ipairs(oilRows) do
	if row.name == "Oil O" and row.how == "stock" then
		eq(("%s %s"):format(row.postage, row.deposits), "20 0", "own stock's Lost: postage, kept apart from deposits")
	elseif row.name == "Oil O" then
		eq(("%s %s"):format(row.parts[1].each, row.parts[1].mail), "410 10", "a lot's cost, the postage in it apart")
	end
end
table.remove(events)
-- Potion P: three crafts took the six Herb A left at 100 each and three vials at 4: 612, 204 a potion.
eq(Find(rows, "Potion P sold"), "Potion P sold crafted x2 cost 408 got 2280 profit 1872 held 0d margin 459% vs usual 33%",
	"crafted and sold: its reagents at what was paid for them, or would have cost then")
eq(Find(rows, "Potion P holding"), "Potion P holding crafted x1 cost 204 got 855 profit 651 held 0d margin 319% vs usual 11%",
	"the potion still held: today's 1000 is above its usual 900, so worth the usual less the cut")
-- Cloth C: two bought, one in Kythe's bank. The older is the one used.
eq(Find(rows, "Cloth C holding"), "Cloth C holding transfer x1 cost 1500 got 1900 profit 400 held 3d margin 27%",
	"one still held, worth today's price at home")
eq(Find(rows, "Cloth C used"), "Cloth C used transfer x1 cost 1500 held 3d", "the one the account no longer has was used")

local potionHeld
for _, row in ipairs(rows) do
	if row.name == "Potion P" and row.status == "holding" then potionHeld = row end
end
eq(potionHeld.trend, -8, "a held item's trend comes with it")

-- Up for auction counts as held.
table.insert(events, { t = now - 3600, who = KYTHE, kind = "listed", key = 108, name = "Cloth C", count = 1, open = 1, each = 2500, deposit = 10 })
eq(Find(Trades:Replay(), "Cloth C holding"), "Cloth C holding transfer x2 cost 3000 got 3800 profit 800 held 3d margin 27%",
	"an auction still up is held, not used")
table.remove(events)

-- Deposits lost since an item last sold wait on what is held of it, or else on what was
-- used, so the sums count them before a sale does. A Cloth C listing lost 50; an Oil O
-- listing lost 20 after the last of it sold; Tiptoe holds three Elixir E of unknown cost,
-- a listing of which lost 15.
table.insert(events, { t = now - DAY, who = KYTHE, kind = "expired", key = 108, name = "Cloth C", count = 1, deposit = 50, from = HOUSE })
table.insert(events, { t = now - DAY, who = TIPTOE, kind = "expired", key = 103, name = "Oil O", count = 1, deposit = 20, from = HOUSE })
table.insert(events, { t = now - DAY, who = TIPTOE, kind = "cancelled", key = 104, name = "Elixir E", count = 3, deposit = 15, from = HOUSE })
db.holdings.characters[TIPTOE].bags[104] = 3
local lostRows = Trades:Replay()
-- Cloth C held: worth 1900, less the 50 and its 1500 cost: 350, 23% of the cost.
eq(Find(lostRows, "Cloth C holding"), "Cloth C holding transfer x1 cost 1500 got 1900 lost 50 profit 350 held 3d margin 23%",
	"a deposit lost on what is still held goes on it")
eq(Find(lostRows, "Cloth C used"), "Cloth C used transfer x1 cost 1500 held 3d", "not on what of it was used")
eq(Find(lostRows, "Oil O used"), "Oil O used stock x1 lost 20", "nothing left of it: a row of its own, gone")
-- Elixir E: 3000 today, no usual, less the 5% cut: 8550 for three.
eq(Find(lostRows, "Elixir E"), "Elixir E holding stock x3 got 8550 lost 15", "held, of unknown cost: a row of own stock")
local lostEntries, lostSummary = Trades:List({ days = 0, search = "" })
-- 30 + 50 + 20 + 15 lost. Made 1140 + 475 + 2280 after the cut, on a cost of 1208: 2687,
-- less the 115: 2572. Elixir E has no cost, so it is not in what is held.
eq(("%d lost %d profit %d held %d worth %d"):format(#lostEntries, lostSummary.lost, lostSummary.profit,
	lostSummary.heldCost, lostSummary.heldWorth), "9 lost 115 profit 2572 held 1704 worth 2755",
	"every lost deposit counts in the profit")
-- Blackwater flips: the Herb A sale's 30 and the held Cloth C's 50: 1140 - 80 - 400.
eq(Trades:Breakdown({ days = 0, search = "" })[2].lost .. " " .. Trades:Breakdown({ days = 0, search = "" })[2].profit,
	"80 660", "and in each way of trading's")
-- Own stock: the 2 Oil O of no cost sold for 950 after the cut, all gain, less the Oil O's
-- 20 and the Elixir E's 15 lost: 915. The breakdown's profits add up to the 2572 above
-- and that 950.
local stockSum = Trades:Breakdown({ days = 0, search = "" })[5]
eq(stockSum.name .. " " .. stockSum.sales .. " " .. stockSum.got .. " " .. stockSum.lost .. " " .. stockSum.profit,
	"Own stock 1 950 35 915", "own stock: its sales all gain, less its lost deposits")
local profits = 0
for _, sum in ipairs(Trades:Breakdown({ days = 0, search = "" })) do profits = profits + sum.profit end
eq(profits, lostSummary.profit + lostSummary.stock, "so the rows add up to the profit and own stock's sales, every lost deposit in them")
for _ = 1, 3 do table.remove(events) end
db.holdings.characters[TIPTOE].bags[104] = nil

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
local function List(days, search)
	local entries, summary = Trades:List({ days = days or 0, search = search or "" })
	return #entries, ("spent %d made %d trades %d up %d lost %d stock %d held %d worth %d"):format(summary.spent, summary.made,
		summary.trades, summary.up, summary.lost, summary.stock, summary.heldCost, summary.heldWorth)
end
local count, summary = List()
eq(count .. " " .. summary, "7 spent 1208 made 3895 trades 3 up 3 lost 30 stock 950 held 1704 worth 2755", "all time")
local function Breakdown(days, search)
	local parts = {}
	for _, sum in ipairs(Trades:Breakdown({ days = days or 0, search = search or "" })) do
		parts[#parts + 1] = ("%s %d up %d cost %d got %d lost %d profit %d held %d worth %d"):format(sum.name, sum.sales, sum.up,
			sum.cost, sum.got, sum.lost, sum.profit, sum.heldCost, sum.heldWorth)
	end
	return table.concat(parts, " / ")
end
eq(Breakdown(), "Crafting 1 up 1 cost 408 got 2280 lost 0 profit 1872 held 204 worth 855 / "
	.. "Blackwater flip 1 up 1 cost 400 got 1140 lost 30 profit 710 held 1500 worth 1900 / "
	.. "Speculation flip 1 up 1 cost 400 got 475 lost 0 profit 75 held 0 worth 0 / "
	.. "Disenchanting 0 up 0 cost 0 got 0 lost 0 profit 0 held 0 worth 0 / "
	.. "Own stock 1 up 1 cost 0 got 950 lost 0 profit 950 held 0 worth 0",
	"the breakdown: each way of trading on its own; own stock has no cost, so its sales are all gain")
eq(Breakdown(1), "Crafting 1 up 1 cost 408 got 2280 lost 0 profit 1872 held 204 worth 855 / "
	.. "Blackwater flip 0 up 0 cost 0 got 0 lost 0 profit 0 held 1500 worth 1900 / "
	.. "Speculation flip 0 up 0 cost 0 got 0 lost 0 profit 0 held 0 worth 0 / "
	.. "Disenchanting 0 up 0 cost 0 got 0 lost 0 profit 0 held 0 worth 0 / "
	.. "Own stock 0 up 0 cost 0 got 0 lost 0 profit 0 held 0 worth 0", "the last day's sales, and all that is held")
local _, stockOnly = Trades:List({ days = 0, search = "", how = "stock" })
eq(stockOnly.profit, 950, "own stock alone: its sales are its profit, as its row says")
eq(Breakdown(0, "cloth"):match("Blackwater flip [^/]*"), "Blackwater flip 0 up 0 cost 0 got 0 lost 0 profit 0 held 1500 worth 1900 ",
	"search by name")
count = List(1)
eq(count, 3, "the last day: its sale, and all that is still held")
count = List(0, "cloth")
eq(count, 2, "search by name")
local options = db.options.trades
options.crafted = false
eq(Breakdown():match("^Crafting 1 "), "Crafting 1 ", "the options of what to show leave the breakdown be")
count, summary = List()
eq(count .. " " .. summary, "5 spent 800 made 1615 trades 2 up 2 lost 30 stock 950 held 1500 worth 1900", "without the crafts")
options.crafted, options.used, options.holding = true, false, false
count = List()
eq(count, 4, "sales alone")
options.used, options.holding = true, true

-- A trade that lost: Oil O bought at 400 sells for less.
table.insert(events, { t = now - 1, who = TIPTOE, kind = "bought", key = 103, name = "Oil O", count = 1, price = 400, from = HOUSE })
table.insert(events, { t = now, who = TIPTOE, kind = "sold", key = 103, name = "Oil O", count = 1, price = 300, cut = 15, from = HOUSE })
count, summary = List()
eq(summary, "spent 1608 made 4180 trades 4 up 3 lost 30 stock 950 held 1704 worth 2755", "a loss counts as a trade not up")
table.remove(events)
table.remove(events)

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("history")
eq(TradewindsFrame.selectedTab .. " " .. db.options.history.view, "2 trades", "the History tab opens on the trades")
local box = Stub.FindByTemplate("WowScrollBoxList", 3) -- after the crafting list and the event list
eq(#box.provider.list, 7, "the page lists them")

local headers = {}
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent then
		headers[#headers + 1] = frame.text
	end
end
eq(table.concat(headers, ", "), "Item, When, How, Status, Units, Cost, Return, Lost, Profit, Margin, Held, vs Usual", "the columns")

local function Cells(index)
	local cells = {}
	for column, cell in ipairs(box.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
local function RowOf(name, status)
	for index, entry in ipairs(box.provider.list) do
		if entry.name == name and entry.status == status then return index end
	end
end
local herb = RowOf("Herb A", "sold")
eq(Cells(herb), ("Herb A | %s | Blackwater | Sold | 4 | 4s | 11.4s | 30c | 7.1s | 178%% | 5d | 20%%"):format(
	os.date("%b %d", now - 5 * DAY)), "a row: item, when, how, status, units, cost, return, lost, profit, margin, held, vs usual")
local stock = RowOf("Oil O", "sold")
if box.provider.list[stock].how ~= "stock" then stock = stock + 1 end
eq(Cells(stock):match("Own stock .*"), "Own stock | Sold | 2 | |cff808080-|r | 9.5s | |cff808080-|r | |cff808080-|r | |cff808080-|r | |cff808080-|r | |cff808080-|r",
	"own stock: what it sold for, nothing else known")

local function RowTip(index)
	box.rows[index].scripts.OnEnter(box.rows[index])
	return table.concat(Stub.tooltip, " / ")
end
-- Its price, then where its profit came from: 4 Herb A sold at 300, 1200; the 5% cut, 60; the
-- 400 they cost; the 30 deposit lost: 1200 - 60 - 400 - 30 = 710.
eq(RowTip(herb), "Each: 0g 3s 0c / Usual: 0g 2s 50c / Sold at auction: 0g 12s 0c / Auction cut: -0g 0s 60c"
	.. " / Bought: -0g 4s 0c / Deposits lost: -0g 0s 30c / Profit: 0g 7s 10c", "a sale's tooltip: the price, then its money by kind")
-- Two of the craft's three potions, its 6 herbs (6s) and 3 vials (12c) shared two thirds each:
-- 2400 sold, 120 cut, 400 and 8: 1872.
eq(RowTip(RowOf("Potion P", "sold")):match("Herb A.*"), "Herb A: -0g 4s 0c / Empty Vial: -0g 0s 8c / Profit: 0g 18s 72c",
	"a craft's: what went into it, each reagent by name")
-- The one still held: a third of each; worth 1000 less the 5% cut, 950, or its usual 900 less
-- the cut, 855, the less of the two; less 204: 651.
eq(RowTip(RowOf("Potion P", "holding")), "Today: 0g 10s 0c / Usual: 0g 9s 0c / Trend: -8%/wk"
	.. " / Worth today, after the cut: 0g 8s 55c / Herb A: -0g 2s 0c / Empty Vial: -0g 0s 4c / Profit: 0g 6s 51c",
	"a held lot's: today's price and the trend, then what it would bring")
-- Own stock: 2 Oil O of the 3 sold for 1500, 1000, less two thirds of the 75 cut: 950.
eq(RowTip(stock):match("Sold.*"), "Sold at auction: 0g 10s 0c / Auction cut: -0g 0s 50c / Cost: |cff808080-|r / Profit: 0g 9s 50c",
	"own stock's: no cost known, so what it brought is its profit")

local function TextContaining(pattern)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find(pattern, 1, true) then
			return frame.text
		end
	end
end
eq(TextContaining("Profit 0g 26s 57c (220%)   |   Holding 0g 27s 55c   |   Listed 0g 0s 0c") ~= nil,
	true, "the status line adds up the trades; the deposits lost are in the table under the list")
-- Listings up: 3 of 5 Cloth C at 9s 50c in the faction's house, 9s 2c after its 5% cut each;
-- 2 Oil O at 1s at Blackwater, 85c after its 15%: 2707.5 + 170 = 2877.5, 28s 77c. A listing
-- past its 24 hours, and one all sold, add nothing.
local upEvents = {
	{ t = now - 3600, who = KYTHE, kind = "listed", key = 108, name = "Cloth C", count = 5, open = 3, each = 950, hours = 24, house = "alliance" },
	{ t = now - 3600, who = KYTHE, kind = "listed", key = 103, name = "Oil O", count = 2, open = 2, each = 100, hours = 24, house = "neutral" },
	{ t = now - 2 * DAY, who = KYTHE, kind = "listed", key = 103, name = "Oil O", count = 4, open = 4, each = 100, hours = 24, house = "alliance" },
	{ t = now - 3600, who = KYTHE, kind = "listed", key = 104, name = "Elixir E", count = 1, open = 0, each = 3000, hours = 24, house = "alliance" },
}
for _, event in ipairs(upEvents) do table.insert(events, event) end
eq(ns.History:UpWorth(""), 2877.5, "what the listings up would bring, after each house's cut")
eq(ns.History:UpWorth("cloth"), 2707.5, "narrowed by the search")
for _ = 1, #upEvents do table.remove(events) end

-- The breakdown under the list: a row for each way of trading.
local breakdownBox = Stub.FindByTemplate("WowScrollBoxList", 4)
local function BreakdownCells(index)
	local cells = {}
	for column, cell in ipairs(breakdownBox.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
eq(#breakdownBox.provider.list, 5, "four ways of trading, and own stock")
eq(BreakdownCells(1), "Crafting | 1 | 1 | 4.1s | 22.8s | |cff808080-|r | 18.7s | 459% | 8.6s",
	"a row: method, sales, up, cost, return, lost, profit, margin, holding")
eq(BreakdownCells(2):match("^[^|]*"), "Blackwater flip ", "then Blackwater")
eq(BreakdownCells(3):match("^[^|]*"), "Speculation flip ", "then speculation")
local DASH = "|cff808080-|r"
-- The 2 Oil O of no cost, 9s 50c after the cut, nothing lost: 9s 50c gained.
eq(BreakdownCells(5), ("Own stock | 1 | 1 | %s | 9.5s | %s | 9.5s | %s | %s"):format(DASH, DASH, DASH, DASH),
	"own stock last: its sales and return, no cost or margin")
breakdownBox.rows[2].scripts.OnEnter(breakdownBox.rows[2])
-- Herb A's sale, as its row's tooltip has it: 710.
eq(table.concat(Stub.tooltip, " / "), "Blackwater flip / Bought in one house, sold in the other. / Sold at auction: 0g 12s 0c"
	.. " / Auction cut: -0g 0s 60c / Bought: -0g 4s 0c / Deposits lost: -0g 0s 30c / Profit: 0g 7s 10c"
	.. " / Held, cost: 0g 15s 0c / Held, worth: 0g 19s 0c",
	"its tooltip: what it is, its money by kind, and what is still held")
-- The two potions sold: their Herb A were bought, 400; their vials not, valued at 4: 8.
breakdownBox.rows[1].scripts.OnEnter(breakdownBox.rows[1])
eq(table.concat(Stub.tooltip, " / "):match("Reagents.*"), "Reagents bought or made: -0g 4s 0c / Reagents of your own: -0g 0s 8c"
	.. " / Profit: 0g 18s 72c / Held, cost: 0g 2s 4c / Held, worth: 0g 8s 55c", "crafting's: its reagents as bought and of your own")
eq(breakdownBox.rows[1].Icon.texture, "Interface\\Icons\\Trade_BlackSmithing", "with an icon of its own")

-- Every event, from the view dropdown: the crafts are there too.
local function Element(text, menu)
	for _, element in ipairs(menu.elements) do
		if element.text == text then return element end
	end
end
local views = Stub.FindByTemplate("WowStyle1DropdownTemplate", 3):GenerateMenu()
Element("Every event", views).setSelected()
local eventBox = Stub.FindByTemplate("WowScrollBoxList", 2)
eq(db.options.history.view .. " " .. #eventBox.provider.list, "events 8", "every event, the craft among them")
eq(#breakdownBox.provider.list, 5, "the breakdown shows there too")

-- A click on a way of trading shows it alone, and opens the Trades view to do it.
breakdownBox.rows[1].scripts.OnClick(breakdownBox.rows[1], "LeftButton")
local hows = {}
for _, entry in ipairs(box.provider.list) do hows[entry.howLabel] = true end
eq(db.options.history.view .. " " .. #box.provider.list .. " " .. next(hows) .. " " .. tostring(next(hows, next(hows))),
	"trades 2 Crafted nil", "clicking Crafting shows the trades view with its two rows alone")
eq(breakdownBox.rows[1].Selected.shown and not breakdownBox.rows[2].Selected.shown, true, "and marks it")
-- The crafted sale's 1872 and the batch held, with nothing lost: the Profit is the craft's alone.
eq(TextContaining("Crafting only   |   Profit 0g 18s 72c") ~= nil, true, "the bottom line says so and sums it alone")
eq(#breakdownBox.provider.list, 5, "the breakdown still has every way")
breakdownBox.rows[1].scripts.OnClick(breakdownBox.rows[1], "LeftButton")
eq(#box.provider.list .. " " .. tostring(breakdownBox.rows[1].Selected.shown), "7 false", "a second click shows them all again")
Element("Trades", views).setSelected()

-- A craft a while after the last of a run is a new event.
craft.last = now - 120
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-4", 9001)
eq(#events .. " " .. craft.crafts, "9 3", "a craft long after the last is a new event")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
