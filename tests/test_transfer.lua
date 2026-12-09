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
local houses = CraftMargin_Prices.houses
houses["us-rppvp-alliance"].data = "201:100:90:110:40:5;202:1000:950:1050:3:0.5;203:500:490:510:8:2;204:50:50:50:1:1"
houses["us-rppvp-neutral"].data = "201:300:280:320:2:0.4;202:400:390:410:6:0.1;203:520:500:540:9:2;205:70:70:70:1:1"
Stub.Fire("ADDON_LOADED", "CraftMargin")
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
eq(ore.gap, 2, "Blackwater is 200% dearer")
eq(ore.buy, "home", "so buy at home")
eq(ore.profit, 125, "profit: 300 - 45 cut - 30 deposit - 100")
eq(ore.margin, 1.25, "margin on the 100 paid")
eq(ore.soldHome .. " " .. ore.soldAway, "5 0.4", "sold per day in each house")
eq(ore.sold, 0.4, "what counts is the house it is to be sold in: Blackwater")
eq(ore.homeListed .. " " .. ore.awayListed, "40 2", "units listed in each house")

-- 202: 10s at home, 4s at Blackwater. Sold at home: 1000 - 5% - 12 deposit = 938, less the 400 paid.
local gem = list[1]
eq(gem.gap, -0.6, "Blackwater is 60% cheaper")
eq(gem.buy, "away", "so buy at Blackwater")
eq(gem.profit, 538, "profit: 1000 - 50 cut - 12 deposit - 400")
eq(gem.margin, 538 / 400, "margin on the 400 paid")
eq(gem.sold, 0.5, "to be sold at home, where 0.5 a day sell")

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
SlashCmdList.CRAFTMARGIN("bw")
eq(CraftMarginFrame.shown, true, "/cm bw opens the window")
eq(CraftMarginFrame.selectedTab, 2, "on the Blackwater tab")
eq(ns.char.tab, 2, "which is remembered for the character")
local craftBox, box = Stub.FindByTemplate("WowScrollBoxList", 1), Stub.FindByTemplate("WowScrollBoxList", 2)
eq(craftBox.parent.shown, false, "the crafting page is hidden")
eq(box.parent.shown, true, "the Blackwater page shows")
eq(#box.provider.list, 2, "with the profitable trades")
local cells = {}
for index, cell in ipairs(box.rows[1].cells) do cells[index] = cell.text end
eq(table.concat(cells, " | "), "Item 202 | 0g 10s 0c | 0g 4s 0c | -60% | Blackwater | 0g 5s 38c | 135% | 0.5 | 0.1 | 3 | 6",
	"a row: item, both prices, difference, where to buy, profit, margin, sold and listed in each house")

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
eq(table.concat(headers, ", "), "Item, Alliance, Blackwater, Difference, Buy in, Profit, Margin, Sold (A), Sold (B), Listed (A), Listed (B)",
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
eq(HeaderTip("soldHome"):find("Counted from 30 ", 1, true) ~= nil, true, "and the hours of scans counted")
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
eq(box.rows[1].cells[7].shown, false, "and the column goes")
Element("Margin", Element("Columns")).setSelected()
Element("Lowest buyout").setSelected()
eq(options.basis, 2, "the price basis is the one both tabs share")
eq(box.rows[2].cells[2].text, "0g 0s 90c", "and the list follows it")
Element("Market value").setSelected()

-- Sorting by a header.
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent and frame.column.key == "gap" then
		frame.scripts.OnClick(frame)
	end
end
eq(box.provider.list[1].item, 201, "sorting by difference puts the item dearest at Blackwater first")

-- A vendor price still loading: the deposit is left out until it arrives.
Stub.sellPrice[201] = nil
ns.db.vendorSell[201] = nil
local reloaded = Stub.LoadAddon(addonDir, dataDir) -- a fresh session: nothing cached
houses = CraftMargin_Prices.houses
houses["us-rppvp-alliance"].data = "201:100:90:110:40:5"
houses["us-rppvp-neutral"].data = "201:300:280:320:2:5"
CraftMarginDB = nil
Stub.Fire("ADDON_LOADED", "CraftMargin")
Stub.Fire("PLAYER_LOGIN")
local waiting = reloaded.Transfer:List({ direction = "any", profitable = true, sellsDaily = false, search = "" })[1]
eq(waiting.waiting, true, "an item whose vendor price is loading is marked")
eq(waiting.profit, 155, "and shown without a deposit meanwhile")

SlashCmdList.CRAFTMARGIN("blackwater")
local freshBox = Stub.FindByTemplate("WowScrollBoxList", 4) -- this session's crafting list is the third
eq(freshBox.rows[1].cells[6].text, "0g 1s 55c", "the page shows it that way")
Stub.sellPrice[201] = 10
Stub.Fire("GET_ITEM_INFO_RECEIVED", 201, true)
Stub.RunTimers()
eq(freshBox.rows[1].cells[6].text, "0g 1s 25c", "and takes the deposit off once the vendor price is in")

-- Blackwater missing from the data file.
houses["us-rppvp-neutral"] = nil
reloaded.UI:Refresh()
eq(TextContaining("No auction prices for US · Roleplay PvP · Blackwater yet") ~= nil, true, "the page says which house has no prices")
eq(#freshBox.provider.list, 0, "and lists nothing")
eq(reloaded.Transfer:List({ direction = "any", profitable = true, sellsDaily = false, search = "" }), nil, "no list without Blackwater's prices")
eq(type(reloaded.db.houses["us-rppvp-alliance"]), "number", "the home house is recorded for the updater, which adds Blackwater")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
