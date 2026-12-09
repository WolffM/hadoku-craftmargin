-- The Spikes tab, under plain Lua 5.1: the list worked against hand-made numbers, then the
-- page that shows it.
-- Usage: lua tests/test_spikes.lua <addon dir> <fixture dir>
local addonDir, dataDir = arg[1], arg[2]
package.path = arg[0]:match("^(.*)/[^/]*$") .. "/?.lua;" .. package.path
local Stub = require("wow_stub")

local failures, checks = 0, 0
local function eq(actual, expected, label)
	checks = checks + 1
	local same = actual == expected
	if type(actual) == "number" and type(expected) == "number" then
		same = math.abs(actual - expected) < 1e-6
	end
	if not same then
		failures = failures + 1
		io.stderr:write(("FAIL %s: got %s, expected %s\n"):format(label, tostring(actual), tostring(expected)))
	end
end

local DASH = "|cff808080-|r"
-- What a vendor pays. A day's listing costs 60% of it: 3c for Herb A, 7.2c for Oil O,
-- 21c for Elixir E, and at least 1c for Batch B, which a vendor pays nothing for.
Stub.sellPrice = { [100] = 5, [102] = 10, [103] = 12, [104] = 35, [105] = 0, [106] = 2, [3371] = 1 }
-- Kythe knows Oil O: one Herb A makes two.
Stub.known = { [9002] = true }

local ns = Stub.LoadAddon(addonDir, dataDir)
-- Herb A makes Oil O, two Oil O make Elixir E: Firefin Snapper, Fire Oil and Elixir of
-- Holy Power in small. id:market:lowest:median:listed:sold per day; id:usual:days:trend;
-- id:units usually listed:spike days:middle spike price:highest.
local houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "100:18:17:19:2000:900;102:650:640:660:30:5;103:50:48:52:1300:800;"
	.. "104:39000:38000:40000:150:190;105:100:100:100:40:2;106:38:37:39:300:60;107:500:490:510:80:30;"
	.. "108:1000:990:1010:500:20;3371:5:5:5:500:50"
houses["us-rppvp-alliance"].usual = "100:20:14:0;102:300:14:0;103:55:14:0;104:6500:14:0;105:100:14:0;106:40:14:0;107:200:14:0;"
	.. "108:1000:14:0;3371:5:14:0"
houses["us-rppvp-alliance"].spikes = "100:2000:2:100:120;103:1200:6:250:300;105:40:3:500:900;108:500:1:4000:4000;3371:500:2:30:40"
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Spikes, options = ns.Spikes, ns.db.options

local function List(filter)
	local found, counted = Spikes:List({
		notYet = filter.notYet or false, wave = filter.wave or false, craftable = filter.craftable or false,
		busy = filter.busy ~= false, search = filter.search or "",
	})
	ns.Market:Sort(found, "days", true)
	return found, counted
end
local function Items(found)
	local ids = {}
	for index, entry in ipairs(found) do ids[index] = entry.item end
	return table.concat(ids, " ")
end

-- The list -----------------------------------------------------------------------------
-- Days a sale at the spike price pays for, after the 5% cut:
-- 104 Elixir E: spiking now at 390s, six times its usual 65s, with no spike day yet: it
--      sells at 390s now. Bought at its usual price: 37050 - 6500 = 30550, / 21c = 1454.8.
-- 103 Oil O: 2s 50c as a rule. Crafted from half a Herb A, 9c: 237.5 - 9 = 228.5, / 7.2 = 31.7.
-- 100 Herb A: 1s as a rule, bought at its usual 20c: 95 - 20 = 75, / 3 = 25.
-- 105 Batch B: usually 40 listed, too few for a busy market.
-- 3371 Empty Vial: a vendor sells it, so it never runs short.
-- 108 Cloth C: a single spike day is as often a fluke as a pattern.
-- 106: never spiked, but it goes into Mystery M, at 2.5 times its usual price today, while
--      it is at 38c of 40c itself. With no spike price there are no days to count: last.
local found, counted = List({})
eq(counted, 5, "five items spiked this month")
eq(Items(found), "104 103 100 106", "what pays for the most days of listing first, the wave without a spike last")
local elixir, oil, herb = found[1], found[2], found[3]
eq(elixir.spikingNow, true, "Elixir E is spiking now")
eq(elixir.spike .. " " .. elixir.spikeDays .. " " .. elixir.usuallyListed, "39000 0 150",
	"with no spike day yet, its spike price is today's, and its market today's listings")
eq(elixir.how .. " " .. elixir.cost, "buy 6500", "nobody knows its recipe: it costs its usual price")
eq(elixir.days, 30550 / 21, "a sale at 390s pays for 1454 days")
eq(oil.how .. " " .. oil.cost, "craft 9", "Oil O is crafted from half a Herb A, cheaper than its usual 55c")
eq(oil.who[1], "Kythe", "by Kythe")
eq(oil.profit, 228.5, "250 less the cut, less 9")
eq(oil.deposit, 7.2, "a day's listing: 60% of 12c")
eq(oil.days, 228.5 / 7.2, "pays for 31 days")
eq(oil.margin, 228.5 / 9, "a margin of 2539%")
eq(oil.spikingNow, false, "Oil O is not spiking now")
-- Oil O is at 50c, under its usual 55c, while Elixir E, which it goes into, is at six
-- times its own. Herb A, at 18c of 20c, goes into Oil O (not moving) and Potion P (650c of
-- 300c, 2.2 times).
eq(#oil.wave .. " " .. oil.wave[1].name .. " " .. oil.wave[1].multiple, "1 Elixir E 6", "Oil O rides the wave of Elixir E")
eq(herb.waveTop, 650 / 300, "Herb A rides Potion P's")
eq(#elixir.wave, 0, "what is spiking itself is no longer early")
eq(herb.days, 25, "Herb A pays for 25 days")
local early = found[4]
eq(tostring(early.spike) .. " " .. tostring(early.days) .. " " .. early.waveTop, "nil nil 2.5",
	"a reagent of what spikes now is listed before it has spiked itself, with no spike price")

eq(Items(List({ notYet = true })), "103 100 106", "not spiked yet: under one and a half times the usual price")
eq(Items(List({ wave = true })), "103 100 106", "reagents of what is spiking now")
eq(Items(List({ craftable = true })), "103", "what a character of the account can craft")
eq(Items(List({ busy = false })), "104 105 103 100 106", "quiet markets too")
eq(List({ busy = false })[2].deposit, 1, "a listing of what a vendor pays nothing for still costs 1c")
eq(Items(List({ search = "oil" })), "103", "search by name")

-- The page ------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("spikes")
eq(TradewindsFrame.shown, true, "/tw spikes opens the window")
eq(TradewindsFrame.selectedTab, 5, "on the Spikes tab")
local box = Stub.FindByTemplate("WowScrollBoxList", 2)
eq(box.parent.shown, true, "the Spikes page shows")
eq(#box.provider.list, 4, "with the busy markets")
local function Cells(index)
	local cells = {}
	for column, cell in ipairs(box.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
eq(Cells(2), "Oil O | 0g 0s 55c | 0g 0s 50c | 0g 2s 50c | 0g 3s 0c | 6 | 0g 0s 9c | 0g 0s 7c | 2539% | 31 | 1300 | 800 | 6.0x",
	"a row: usual, now, spike and peak, spike days, cost, deposit, margin, days, listed, sold, and the wave")
eq(box.rows[1].cells[6].text, DASH, "no spike day yet")

local function RowTip(index)
	box.rows[index].scripts.OnEnter(box.rows[index])
	return table.concat(Stub.tooltip, " / ")
end
eq(RowTip(2), "Tradewinds: you craft it for 0g 0s 9c / Spiked on 6 |4day:days; of the last month: to 0g 2s 50c as a rule, 0g 3s 0c at most. About 1200 are usually listed. / "
	.. "A day's listing costs 0g 0s 7c a unit, 60% of the 0g 0s 12c a vendor pays. One sale at the spike price pays for 31 days of it. / "
	.. "A reagent of what is spiking now, while it is at 0.9x its own usual price: / Elixir E: 6.0x its usual price",
	"the tooltip says what crafting it costs (the item's own line), how it spikes, how long a sale pays for, and the wave")
eq(RowTip(1), "Spiking now: 3g 90s 0c, 6.0x its usual price. / Bought at its usual price: 0g 65s 0c. / "
	.. "A day's listing costs 0g 0s 21c a unit, 60% of the 0g 0s 35c a vendor pays. One sale at the spike price pays for 1454 days of it.",
	"what spikes now says so")
eq(RowTip(4), "Bought at its usual price: 0g 0s 40c. / "
	.. "A day's listing costs 0g 0s 1c a unit, 60% of the 0g 0s 2c a vendor pays. It has not spiked this month, so there is no spike price to weigh that against. / "
	.. "A reagent of what is spiking now, while it is at 0.9x its own usual price: / Mystery M: 2.5x its usual price",
	"a reagent that has not spiked says so")
eq(box.rows[4].cells[4].text .. " " .. box.rows[4].cells[10].text, DASH .. " " .. DASH, "with no spike price and no days")

local menu = Stub.FindByTemplate("WowStyle1FilterDropdownTemplate", 2):GenerateMenu()
local function Element(text, within)
	for _, element in ipairs((within or menu).elements) do
		if element.text == text then return element end
	end
end
Element("Only what has not spiked yet").setSelected()
eq(options.spikes.notYet, true, "a filter is remembered")
eq(#box.provider.list, 3, "and narrows the list")
Element("Only what has not spiked yet").setSelected()
Element("Days", Element("Columns")).setSelected()
eq(options.hiddenSpikesColumns.days, true, "the tab has its own hidden columns")
Element("Days", Element("Columns")).setSelected()

-- A vendor price still loading: the deposit is not known yet, and the row sorts last.
Stub.sellPrice[103] = nil
ns.db.vendorSell[103] = nil
local reloaded = Stub.LoadAddon(addonDir, dataDir)
houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "103:50:48:52:1300:800"
houses["us-rppvp-alliance"].usual = "103:55:14:0"
houses["us-rppvp-alliance"].spikes = "103:1200:6:250:300"
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local waiting = reloaded.Spikes:List({ notYet = false, wave = false, craftable = false, busy = true, search = "" })[1]
eq(tostring(waiting.waiting) .. " " .. tostring(waiting.days), "true nil", "an item whose vendor price is loading has no days yet")
SlashCmdList.TRADEWINDS("spikes")
local freshBox = Stub.FindByTemplate("WowScrollBoxList", 4)
eq(freshBox.rows[1].cells[10].text, DASH, "the page shows none")
Stub.sellPrice[103] = 12
Stub.Fire("GET_ITEM_INFO_RECEIVED", 103, true)
Stub.RunTimers()
-- Herb A is not in these prices, so Oil O is bought at its usual 55c: 237.5 - 55 = 182.5, / 7.2 = 25.
eq(freshBox.rows[1].cells[10].text, "25", "and fills them in once the vendor price is in")

-- Prices from an older updater have no spikes: the page says so.
houses["us-rppvp-alliance"].spikes = nil
houses["us-rppvp-alliance"].data = "103:50:48:52:1300:800"
reloaded = Stub.LoadAddon(addonDir, dataDir)
Tradewinds_Prices.houses["us-rppvp-alliance"].spikes = nil
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
SlashCmdList.TRADEWINDS("spikes")
local found2 = false
for _, frame in ipairs(Stub.frames) do
	if frame.kind == "FontString" and frame.text and frame.text:find("from an older price updater, without spikes", 1, true) then
		found2 = true
	end
end
eq(found2, true, "prices without spikes say where to look")

-- Hourly ceilings: what the daily history averaged away ---------------------------------
-- 107 Dye D, usually 2s, never had a spike day, but an hourly scan saw units leave while
-- its cheapest cost 7s, and its cheapest reached 9s: 3.5 times its usual price, proven.
-- Bought at its usual 2s, sold at 7s: 665 - 200 = 465, / 6c a day = 77.5 days.
-- 103 Oil O reached 4s at its cheapest in an hour, but no units left at that price.
Stub.sellPrice[107] = 10
local hourly = Stub.LoadAddon(addonDir, dataDir)
houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "103:50:48:52:1300:800;107:500:490:510:300:30"
houses["us-rppvp-alliance"].usual = "103:55:14:0;107:200:14:0"
houses["us-rppvp-alliance"].spikes = "103:1200:6:250:300"
houses["us-rppvp-alliance"].ceilings = "103:400:0;107:900:700"
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local ceiled, ceiledCount = hourly.Spikes:List({ notYet = false, wave = false, craftable = false, busy = true, search = "" })
hourly.Market:Sort(ceiled, "days", true)
eq(ceiledCount, 2, "an hour seen to spike counts as a spike, as a day does")
eq(Items(ceiled), "107 103", "and puts an item on the list without a spike day")
eq(ceiled[1].spike .. " " .. ceiled[1].peak .. " " .. ceiled[1].hourHigh, "700 700 900",
	"its spike price is the one units left at, not the dearest anybody asked")
eq(ceiled[1].days, 77.5, "which the days are counted from")
eq(ceiled[2].peak .. " " .. tostring(ceiled[2].paid), "300 nil", "an hour nobody paid for does not raise the peak")
SlashCmdList.TRADEWINDS("spikes")
local hourBox
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" then
		hourBox = frame -- this session's Spikes list is the last one made
	end
end
local function HourTip(index)
	hourBox.rows[index].scripts.OnEnter(hourBox.rows[index])
	return table.concat(Stub.tooltip, " / ")
end
eq(HourTip(1):find("At the hourly scans: the cheapest reached 0g 9s 0c, and units left while it cost 0g 7s 0c.", 1, true) ~= nil,
	true, "the tooltip tells what the hourly scans saw")
eq(HourTip(2):find("At the hourly scans: the cheapest reached 0g 4s 0c, but no units left at that price.", 1, true) ~= nil,
	true, "and when nobody paid it")

-- The watch list the price updater sends notices from ------------------------------------
-- Kythe knows Oil O's recipe; a character holds Mystery reagent 106 in its bags, and the
-- account's bank holds Herb A.
hourly.db.known = { ["Player-91-0000000A"] = { [9002] = true } }
hourly.db.holdings.characters["Player-91-0000000A"] = { name = "Kythe", bags = { [106] = 3, ["104-501"] = 1 }, bank = { [103] = 2 } }
hourly.db.holdings.account = { items = { [100] = 5 } }
Stub.Fire("PLAYER_LOGOUT")
eq(hourly.db.watch, "100h,103ch,106h", "saved at logout: what is crafted, what is held, both; no suffixed variants")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
