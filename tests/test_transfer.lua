-- The Blackwater tab, under plain Lua 5.1: the comparison of two auction houses against
-- hand-worked numbers, then the page that shows it.
-- Usage: lua tests/test_transfer.lua <addon dir> <fixture dir>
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

-- What a vendor pays. A 24 hour auction costs 60% of it in a faction's house and three
-- times it at Blackwater; the house keeps 5% and 15% of a sale.
Stub.sellPrice = { [201] = 10, [202] = 20, [203] = 4 }

local ns = Stub.LoadAddon(addonDir, dataDir)
-- id:market:lowest:median:listed:sold per day. 204 and 205 are in one house only.
local houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "201:100:90:110:40:5;202:1000:950:1050:3:0.5;203:500:490:510:8:2;204:50:50:50:1:1"
houses["us-rppvp-neutral"].data = "201:300:280:320:2:0.4;202:400:390:410:6:0.1;203:520:500:540:9:2;205:70:70:70:1:1"
-- 202 usually goes for 9s at home, less than today's 10s.
houses["us-rppvp-alliance"].usual = "202:900:14:0"
Stub.Fire("ADDON_LOADED", "Tradewinds")
-- The sums below leave postage out (none sent at 0c); it has checks of its own at the end.
TradewindsDB.postage = 0
Stub.Fire("PLAYER_LOGIN")
local Transfer, options = ns.Transfer, ns.db.options

local function List(filter)
	local list = Transfer:List({
		direction = filter.direction or "any", profitable = filter.profitable ~= false,
		sellsDaily = filter.sellsDaily or false, search = filter.search or "",
	})
	ns.Market:Sort(list, "profit", true)
	return list
end
local function Items(list)
	local ids = {}
	for index, entry in ipairs(list) do ids[index] = entry.item end
	return table.concat(ids, " ")
end

-- The comparison ---------------------------------------------------------------------------
eq(table.concat({ Transfer:Houses() }, " "), "us-rppvp-alliance us-rppvp-neutral", "the character's house against Blackwater")
local list = List({})
eq(Items(list), "202 201", "items in both houses that earn something, the best first")

-- 201: 1s at home, 3s at Blackwater. Sold there: 300 - 15% - 30 deposit = 225, less the 100 paid.
local ore = list[2]
eq(ore.home .. " " .. ore.away, "100 300", "both prices")
eq(ore.buy, "home", "so buy at home")
eq(ore.profit, 125, "profit: 300 - 45 cut - 30 deposit - 100")
eq(ore.margin, 1.25, "margin on the 100 paid")
eq(ore.soldHome .. " " .. ore.soldAway, "5 0.4", "sold per day in each house")
eq(ore.sold, 0.4, "what counts is the house it is to be sold in: Blackwater")
eq(ore.homeListed .. " " .. ore.awayListed, "40 2", "units listed in each house")
-- One brings 225 at Blackwater, above home's median of 110: half of home's 40 are sure to
-- cost less, and all may. But Blackwater sells 0.4 a day, a week's worth of 2: 2 x 125.
eq(ore.cheap .. " " .. ore.cheapMost, "20 40", "half of what home lists is sure to be cheap enough, all of it may be")
eq(ore.sellLimit .. " " .. ore.units .. " " .. ore.total, "2 2 250", "but Blackwater takes a week's worth of 2: 2 x 125")

-- 202: 10s at home, 4s at Blackwater, usually 9s at home. Sold at home at the lower
-- usual price: 900 - 5% - 12 deposit = 843, less the 400 paid.
local gem = list[1]
eq(gem.buy, "away", "so buy at Blackwater")
eq(gem.usual .. " " .. tostring(gem.aboveUsual), "900 true", "today's price at home is above the usual")
eq(gem.profit, 443, "profit at the usual price: 900 - 45 cut - 12 deposit - 400")
eq(gem.margin, 443 / 400, "margin on the 400 paid")
eq(tostring(gem.atUsual), "true", "3 listed and 0.5 sold a day: not a busy market, so the usual counts")
-- Were home selling 20 a day of 30 listed, today's 10s would hold: 1000 - 5% - 12 - 400.
local gemAtHome = ns.Market:HouseListings("us-rppvp-alliance")[202]
gemAtHome[4], gemAtHome[5] = 30, 20
local busy = List({ search = "202" })[1]
eq(tostring(busy.atUsual) .. " " .. busy.profit, "false 538", "in a busy market today's price counts")
gemAtHome[4], gemAtHome[5] = 61, 20
eq(List({ search = "202" })[1].profit, 443, "but not when it lists more than three days of sales")
gemAtHome[4], gemAtHome[5] = 3, 0.5
eq(gem.sold, 0.5, "to be sold at home, where 0.5 a day sell")
-- 843 at home is above Blackwater's median of 410: 3 of its 6 are sure, all 6 may be. Home
-- sells 0.5 a day, so a week's worth is 3: 3 x 443.
eq(gem.cheap .. " " .. gem.cheapMost .. " " .. gem.sellLimit .. " " .. gem.units .. " " .. gem.total, "3 6 3 3 1329",
	"a week of home's sales takes the 3 sure to be cheap enough")

-- 203: 5s against 5s 20c. Neither way pays: home to Blackwater 442 - 12 - 500 = -70,
-- Blackwater to home 475 - 2 - 520 = -47.
eq(Items(List({ profitable = false })), "202 201 203", "with losses shown, every shared item is listed")
local dust = List({ profitable = false })[3]
eq(dust.buy .. " " .. dust.profit, "away -47", "of two losses the smaller one is shown")

eq(Items(List({ direction = "home" })), "201", "buying at home only: what is dearer at Blackwater")
eq(Items(List({ direction = "away" })), "202", "buying at Blackwater only: what is dearer at home")
eq(List({ direction = "home", profitable = false })[3].profit, -720, "a fixed direction shows its own result: 340 - 60 - 1000")
eq(Items(List({ sellsDaily = true })), "", "selling daily: neither sells one a day where it is to be sold")
eq(Items(List({ sellsDaily = true, profitable = false })), "203", "the one that does sells at a loss")
eq(Items(List({ sellsDaily = true, profitable = false, direction = "away" })), "203 201",
	"bought at Blackwater, 201 sells five a day at home (at a loss of 211, behind 203's 47)")
eq(Items(List({ search = "202" })), "202", "search by name")

options.basis = 2 -- lowest buyout: 90 at home, 280 at Blackwater
eq(List({})[2].profit, 280 * 0.85 - 30 - 90, "the price basis applies to both houses")
options.basis = 1
options.duration = 0
eq(List({})[2].profit, 155, "without a deposit: 255 - 100")
options.duration = 24

-- The page ------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("bw")
eq(TradewindsFrame.shown, true, "/tw bw opens the window")
eq(TradewindsFrame.selectedTab, 2, "on the Blackwater tab")
eq(ns.char.tab, 2, "which is remembered for the character")
local craftBox, box = Stub.FindByTemplate("WowScrollBoxList", 1), Stub.FindByTemplate("WowScrollBoxList", 2)
eq(craftBox.parent.shown, false, "the crafting page is hidden")
eq(box.parent.shown, true, "the Blackwater page shows")
eq(#box.provider.list, 2, "with the profitable trades")
local cells = {}
for index, cell in ipairs(box.rows[1].cells) do cells[index] = cell.text end
eq(table.concat(cells, " | "), "Item 202 | 0g 10s 0c | 0g 9s 0c | 0g 4s 0c | Blackwater | 0g 4s 43c | 0g 13s 29c | 111% | 0.5 | 0.1 | 3 | 6",
	"a row, the largest total first: item, both prices with the usual at home, where to buy, profit, total, margin, sold and listed in each house")
box.rows[1].scripts.OnEnter(box.rows[1])
eq(Stub.tooltip[#Stub.tooltip - 1], "Usually 0g 9s 0c in Alliance, under today's 0g 10s 0c: profit uses the usual.",
	"the tooltip says the profit counts on the usual price")
eq(Stub.tooltip[#Stub.tooltip], "3 to 6 of 6 listed at Blackwater are cheap enough to resell in the Alliance auction house.\n"
	.. "Sells 0.5 a day there: total counts 7 days, 3 units, 0g 13s 29c.",
	"and how many units the total is for")
cells = {}
for index, cell in ipairs(box.rows[2].cells) do cells[index] = cell.text end
eq(cells[3], "|cff808080-|r", "an item without a usual price shows none")

local function TextContaining(pattern)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find(pattern, 1, true) then
			return frame.text
		end
	end
end
eq(TextContaining("and Blackwater") ~= nil and TextContaining("and Blackwater"):find("US · Roleplay PvP · Alliance and Blackwater   |   Prices from", 1, true) ~= nil,
	true, "the status line names both houses and the age of the prices")

local headers = {}
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent then
		headers[#headers + 1] = frame.column.label
	end
end
eq(table.concat(headers, ", "), "Item, Alliance, Usual, Blackwater, Buy in, Profit, Total, Margin, Sold (A), Sold (B), Listed (A), Listed (B)",
	"columns are named after the two houses")

-- The tips say what each house's sold per day is counted from.
local function HeaderTip(key)
	for _, frame in ipairs(Stub.frames) do
		if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent and frame.column.key == key then
			frame.scripts.OnEnter(frame)
			return table.concat(Stub.tooltip, " / ")
		end
	end
end
eq(HeaderTip("soldHome"):find("in the Alliance auction house", 1, true) ~= nil, true, "the tip names the house")
eq(HeaderTip("soldHome"):find("From 30 ", 1, true) ~= nil, true, "and the hours of scans counted")
eq(HeaderTip("soldHome"):find("is counted with every suffix it comes with", 1, true) ~= nil, true, "and how suffixes count")
eq(HeaderTip("home"):find("Grey: none listed now", 1, true) ~= nil, true, "a price column's tip explains grey")
eq(HeaderTip("soldAway"):find("Not counted yet", 1, true) ~= nil, true, "or that nothing has been counted")

-- Its menus: direction, and options with their own columns.
local direction = Stub.FindByTemplate("WowStyle1DropdownTemplate", 3):GenerateMenu()
eq(direction.elements[2].text, "Buy in Alliance, sell at Blackwater", "direction menu names the houses")
direction.elements[2].setSelected()
eq(options.transfer.direction, "home", "choosing a direction is remembered")
eq(#box.provider.list, 1, "and narrows the list")
direction.elements[1].setSelected()

local menu = Stub.FindByTemplate("WowStyle1FilterDropdownTemplate", 2):GenerateMenu()
local function Element(text, within)
	for _, element in ipairs((within or menu).elements) do
		if element.text == text then return element end
	end
end
Element("Only trades that make a profit").setSelected()
eq(#box.provider.list, 3, "showing losses lists every shared item")
Element("Only trades that make a profit").setSelected()
Element("Margin", Element("Columns")).setSelected()
eq(options.hiddenTransferColumns.margin, true, "the tab has its own hidden columns")
eq(options.hiddenColumns.margin, nil, "apart from the crafting tab's")
eq(box.rows[1].cells[8].shown, false, "and the column goes")
Element("Margin", Element("Columns")).setSelected()
Element("Lowest buyout").setSelected()
eq(options.basis, 2, "the price basis is the one both tabs share")
eq(box.rows[2].cells[2].text, "0g 0s 90c", "and the list follows it")
Element("Market value").setSelected()

-- Sorting by a header: the list starts by total, largest first, and a second click turns it.
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent and frame.column.key == "total" then
		frame.scripts.OnClick(frame)
	end
end
eq(box.provider.list[1].item, 201, "sorting by total again puts the smallest first")

-- A vendor price still loading: the deposit is left out until it arrives.
Stub.sellPrice[201] = nil
ns.db.vendorSell[201] = nil
local reloaded = Stub.LoadAddon(addonDir, dataDir) -- a fresh session: nothing cached
houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "201:100:90:110:40:5"
houses["us-rppvp-neutral"].data = "201:300:280:320:2:5"
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
TradewindsDB.postage = 0
Stub.Fire("PLAYER_LOGIN")
local waiting = reloaded.Transfer:List({ direction = "any", profitable = true, sellsDaily = false, search = "" })[1]
eq(waiting.waiting, true, "an item whose vendor price is loading is marked")
eq(waiting.profit, 155, "and shown without a deposit meanwhile")

SlashCmdList.TRADEWINDS("blackwater")
local freshBox = Stub.FindByTemplate("WowScrollBoxList", 4) -- this session's crafting list is the third
eq(freshBox.rows[1].cells[6].text, "0g 1s 55c", "the page shows it that way")
Stub.sellPrice[201] = 10
Stub.Fire("GET_ITEM_INFO_RECEIVED", 201, true)
Stub.RunTimers()
eq(freshBox.rows[1].cells[6].text, "0g 1s 25c", "and takes the deposit off once the vendor price is in")

-- Blackwater missing from the data file.
houses["us-rppvp-neutral"] = nil
reloaded.UI:Refresh()
eq(TextContaining("No prices for US · Roleplay PvP · Blackwater yet") ~= nil, true, "the page says which house has no prices")
eq(#freshBox.provider.list, 0, "and lists nothing")
eq(reloaded.Transfer:List({ direction = "any", profitable = true, sellsDaily = false, search = "" }), nil, "no list without Blackwater's prices")
eq(type(reloaded.db.houses["us-rppvp-alliance"]), "number", "the home house is recorded for the updater, which adds Blackwater")

-- Random-suffix variants, and what only one of the two houses has listed ---------------------
-- Every item sells to a vendor for 10c: a deposit of 6c in a faction's house, 30c at Blackwater.
Stub.sellPrice = setmetatable({}, { __index = function() return 10 end })
local third = Stub.LoadAddon(addonDir, dataDir)
houses = Tradewinds_Prices.houses
-- variants: item-bonus list first. past: what the house has none of now, with the hours
-- since its last listing in place of the units; without hours the price is a regional one.
houses["us-rppvp-alliance"].data = "301:1000:1000:1000:5:3;302:400:400:400:2:2"
houses["us-rppvp-alliance"].variants = "306-501:500:500:500:1:4;306-502:800:800:800:1:4"
houses["us-rppvp-alliance"].past = "303:900:880:920:14:2;304:700:700:700::6;306-503:600:600:600:60:1;306-504:90:90:90::1"
houses["us-rppvp-neutral"].data = "301:800:800:800:1:0.2;303:500:500:500:1:0.1;304:650:650:650:2:0.3"
houses["us-rppvp-neutral"].variants = "306-501:200:200:200:1:0.2;306-503:100:100:100:1:0.1;306-504:95:95:95:1:0.1"
houses["us-rppvp-neutral"].past = "302:900:900:900:5:0.1;306-502:2000:2000:2000:3:0.2"
-- Saved before there was anything unlisted to show.
TradewindsDB = { options = { transfer = { direction = "away", profitable = true, sellsDaily = false } } }
Stub.Fire("ADDON_LOADED", "Tradewinds")
TradewindsDB.postage = 0
Stub.Fire("PLAYER_LOGIN")
options = third.db.options
eq(options.transfer.unlisted, true, "an option that is new to a saved set starts at its default")
eq(options.transfer.direction, "away", "and leaves the saved ones alone")
options.transfer.direction = "any"

local function Keys(filter)
	local found = third.Transfer:List({
		direction = filter.direction or "any", profitable = filter.profitable ~= false,
		sellsDaily = filter.sellsDaily or false, unlisted = filter.unlisted ~= false, search = filter.search or "",
	})
	third.Market:Sort(found, "profit", true)
	local keys = {}
	for index, entry in ipairs(found) do keys[index] = entry.key end
	return table.concat(keys, " "), found
end

-- 306-502: 8s at home, last 20s at Blackwater: 2000 - 15% - 30 - 800 = 870
-- 306-503: 1s at Blackwater, last 6s at home:   600 - 5% - 6 - 100  = 464
-- 303:     5s at Blackwater, last 9s at home:   900 - 5% - 6 - 500  = 349
-- 302:     4s at home, last 9s at Blackwater:   900 - 15% - 30 - 400 = 335
-- 306-501: listed in both, 5s and 2s:           500 - 5% - 6 - 200  = 269
-- 301:     listed in both, 10s and 8s:          1000 - 5% - 6 - 800 = 144
-- 304:     6s 50c at Blackwater, 7s regional:   700 - 5% - 6 - 650  = 9
local keys, found = Keys({})
eq(keys, "306-502 306-503 303 302 306-501 301 304", "variants and what one house has none of are compared too")
eq(found[1].item .. " " .. found[1].name, "306 Item 306 of the Bear", "a variant is its item with the suffix in the name")
eq(found[1].link, "item:306::::::::::::1:502", "and the item with its bonus list to the game")
eq(found[1].buy .. " " .. found[1].profit, "home 870", "what Blackwater has none of can only be sold there")
eq(found[1].awayPast.hours, 3, "at the price of its last listing, three hours ago")
eq(found[1].awayListed, 0, "with nothing listed")
eq(found[2].buy .. " " .. found[2].profit, "away 464", "and what home has none of can only be sold at home")
eq(found[2].name, "Item 306", "a suffix the data does not name is left off")
eq(found[6].link, nil, "a plain item needs no more than its id")
eq(found[6].homePast == nil and found[6].awayPast == nil, true, "and listed in both it has no price of the past")
eq(found[7].homePast.regional, true, "never seen at home, an item is priced at the regional average")
eq(found[7].profit, 9, "which a sale is worked out from all the same")

eq(Keys({ unlisted = false }), "306-501 301", "without them only what both houses have listed is left")
eq(Keys({ direction = "away" }), "306-503 303 306-501 301 304", "buying at Blackwater: only what Blackwater has")
eq(Keys({ direction = "home" }), "306-502 302", "buying at home: only what home has")
-- 301: 800 - 15% - 30 - 1000 = -350. 306-501: 200 - 15% - 30 - 500 = -360.
eq(Keys({ direction = "home", profitable = false }), "306-502 302 301 306-501",
	"with losses shown, still nothing that is not listed where it is to be bought")
eq(Keys({ sellsDaily = true }), "306-503 303 306-501 301 304", "selling daily counts the house it is to be sold in, listed there or not")
eq(Keys({ search = "boar" }), "306-501", "search finds a variant by its suffix")

SlashCmdList.TRADEWINDS("bw")
local variantBox = Stub.FindByTemplate("WowScrollBoxList", 6) -- after two sessions' two lists each
eq(#variantBox.provider.list, 7, "the page lists them all")
cells = {}
for index, cell in ipairs(variantBox.rows[1].cells) do cells[index] = cell.text end
eq(table.concat(cells, " | "), "Item 306 of the Bear | 0g 8s 0c | |cff808080-|r | [0g 20s 0c] | Alliance | 0g 8s 70c | 0g 8s 70c | 109% | 4.0 | 0.2 | 1 | 0",
	"a price of the past is grey")
eq(variantBox.rows[2].cells[2].text .. " " .. variantBox.rows[2].cells[4].text, "[0g 6s 0c] 0g 1s 0c", "in whichever house has none listed")

local function RowTip(index)
	variantBox.rows[index].scripts.OnEnter(variantBox.rows[index])
	return table.concat(Stub.tooltip, " / ")
end
eq(RowTip(1), "None listed at Blackwater now: price from 3 |4hour:hours; ago.",
	"the row's tooltip says where a grey price is from")
eq(Stub.tooltipItem, "item:306::::::::::::1:502", "under the variant's own tooltip")
eq(RowTip(2), "None listed in the Alliance auction house now: price from 3 days ago.",
	"60 hours are three days")
-- By total: 306-502 870, 306-503 464, 303 349, 306-501 269, 301 144, 304 9 (of up to 18), 302 0.
-- 304: one brings 659 at home, above Blackwater's median of 650: 1 of its 2 is sure.
eq(RowTip(6), "None listed in the Alliance auction house now: TSM regional average. / "
	.. "1 to 2 of 2 listed at Blackwater are cheap enough to resell in the Alliance auction house.\n"
	.. "Total counts 1 sure units: 0g 0s 9c, up to 0g 0s 18c for 2.",
	"or that it is a regional price, and how many units the total could be for")
eq(RowTip(5), "", "an item listed in both houses, one unit of it, has nothing to add")
eq(Stub.tooltipItem, 301, "and shows by its id")
-- 306-504: 95c at Blackwater against a regional 90c is a loss, so it shows only with losses.
options.transfer.profitable = false
third.UI:Refresh()
eq(variantBox.provider.list[8].key, "306-504", "a variant at a regional price")
variantBox.rows[8].scripts.OnEnter(variantBox.rows[8])
eq(table.concat(Stub.tooltip, " / "),
	"None listed in the Alliance auction house now: TSM regional average, all suffixes.",
	"is told apart: the regional price is the item's, whatever its suffix")
options.transfer.profitable = true
third.UI:Refresh()

variantBox.rows[1].scripts.OnClick(variantBox.rows[1], "RightButton")
eq(Stub.popups[#Stub.popups].textArg .. " " .. Stub.popups[#Stub.popups].data,
	"Item 306 of the Bear on Umbral Market https://umbralmarket.com/forever/item/306", "right-click offers the item's page under the variant's name")
Stub.modifiedClick = true
variantBox.rows[1].scripts.OnClick(variantBox.rows[1], "LeftButton")
eq(Stub.chatLink, "|Hitem:306::::::::::::1:502|h", "shift-click links the variant, not the plain item")
variantBox.rows[5].scripts.OnClick(variantBox.rows[5], "LeftButton")
eq(Stub.chatLink, "|Hitem:301|h", "and a plain item as ever")
Stub.modifiedClick = false

menu = Stub.FindByTemplate("WowStyle1FilterDropdownTemplate", 6):GenerateMenu()
Element("Also items not listed where you sell").setSelected()
eq(options.transfer.unlisted, false, "the option is remembered")
eq(#variantBox.provider.list, 2, "and leaves what both houses have listed")

-- The crafting tab prices recipes in what is listed, never in variants or the past.
third.Market:LoadHouse("us-rppvp-alliance")
eq(third.Market:AuctionPrice(301), 1000, "a listed item has an auction price")
eq(third.Market:AuctionPrice(303), nil, "an item of the past has none")

-- How many units the total counts ---------------------------------------------------------
-- Every item sells to a vendor for 10c, as above. Each sells at home for 10s: 1000 - 5% - 6 = 944.
local fourth = Stub.LoadAddon(addonDir, dataDir)
houses = Tradewinds_Prices.houses
-- id:market:lowest:median:listed:sold per day. At Blackwater:
-- 401: 10 listed, the median 9s, under 944: 5 are sure to cost less, 10 may.
-- 402: 10 listed, only the lowest 5s under 944, the median 20s: 1 is sure, half may.
-- 403: one listed. 404: home sells none a day. 405: 12 listed, home sells 1 a day.
houses["us-rppvp-alliance"].data = "401:1000:1000:1000:5:50;402:1000:1000:1000:5:50;403:1000:1000:1000:5:50;"
	.. "404:1000:1000:1000:5:0;405:1000:1000:1000:5:1"
houses["us-rppvp-neutral"].data = "401:300:200:900:10:1;402:600:500:2000:10:1;403:300:300:300:1:1;"
	.. "404:300:300:300:4:1;405:300:300:300:12:1"
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
TradewindsDB.postage = 0
Stub.Fire("PLAYER_LOGIN")
local counted = fourth.Transfer:List({ direction = "any", profitable = true, sellsDaily = false, search = "" })
fourth.Market:Sort(counted, "total", true)
local function Counted(entry)
	return ("%d %d-%d %d-%d %d-%d"):format(entry.item, entry.cheap, entry.cheapMost, entry.units, entry.unitsMost,
		entry.total, entry.totalMost)
end
-- By total: 405 at 644 a unit, 6 sure of 12 possible, a week of home's sales 7; 401 at 644,
-- 5 sure; 403 at 644, one listed; 402 at 344, 1 sure; 404 at 644, but home takes none.
eq(Counted(counted[1]), "405 6-12 6-7 3864-4508", "a week of sales between the two holds back only the possible")
eq(Counted(counted[2]), "401 5-10 5-10 3220-6440", "a median under what one brings: half sure, all possible")
eq(Counted(counted[3]), "403 1-1 1-1 644-644", "a single listing is the profit shown")
eq(Counted(counted[4]), "402 1-5 1-5 344-1720", "only the lowest price under it: one sure, half possible")
eq(Counted(counted[5]), "404 2-4 0-0 0-0", "a house that sells none takes none, however cheap")

SlashCmdList.TRADEWINDS("bw")
local countBox = Stub.FindByTemplate("WowScrollBoxList", 8) -- after three sessions' two lists each
local function CountTip(index)
	countBox.rows[index].scripts.OnEnter(countBox.rows[index])
	return table.concat(Stub.tooltip, " / ")
end
eq(countBox.rows[2].cells[7].text, "0g 32s 20c", "the Total column counts the units sure to be cheap enough")
eq(CountTip(2), "5 to 10 of 10 listed at Blackwater are cheap enough to resell in the Alliance auction house.\n"
	.. "Total counts 5 sure units: 0g 32s 20c, up to 0g 64s 40c for 10.",
	"and its tooltip says how many more there may be")
eq(CountTip(1), "6 to 12 of 12 listed at Blackwater are cheap enough to resell in the Alliance auction house.\n"
	.. "Total counts 6 sure units: 0g 38s 64c, up to 0g 45s 8c for 7.",
	"no more than a week of sales, even when more may be cheap enough")
eq(CountTip(3), "", "a single listing needs no word")
eq(CountTip(5), "2 to 4 of 4 listed at Blackwater are cheap enough to resell in the Alliance auction house.\n"
	.. "Sells 0.0 a day there: total counts 7 days, 0 units, 0g 0s 0c.",
	"what home does not buy is counted as nothing")

-- Postage ----------------------------------------------------------------------------------
-- Goods carried between the houses go to another character by mail: an attachment's postage,
-- over the stack it can hold, comes off each unit.
local function ProfitOf(itemID)
	for _, entry in ipairs(fourth.Transfer:List({ direction = "any", profitable = false, sellsDaily = false, search = "" })) do
		if entry.item == itemID then return entry end
	end
end
local before = ProfitOf(403).profit
TradewindsDB.postage = nil
eq(before - ProfitOf(403).profit, 1.5, "30c an attachment until a mail says otherwise, over a stack of 20")
Stub.stackSize[403] = 1
eq(before - ProfitOf(403).profit, 30, "an item that does not stack pays it all")
Stub.stackSize[403] = false
eq(ProfitOf(403).waiting, true, "a stack size still loading is waited for")
eq(before - ProfitOf(403).profit, 30, "and counts as one meanwhile")
Stub.stackSize[403] = nil
TradewindsDB.postage = 60
eq(before - ProfitOf(403).profit, 3, "what the account's own mail last cost is what counts")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
