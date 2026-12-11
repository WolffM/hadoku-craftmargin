-- The Speculation tab, under plain Lua 5.1: the list worked against hand-made numbers, then
-- the page that shows it.
-- Usage: lua tests/test_speculation.lua <addon dir> <fixture dir>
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
-- What a vendor pays. A day's listing costs 60% of it: 3c for Herb A, 7.2c for Oil O.
Stub.sellPrice = { [100] = 5, [103] = 12, [106] = 2 }
-- Kythe knows Oil O: one Herb A makes two.
Stub.known = { [9002] = true }

local ns = Stub.LoadAddon(addonDir, dataDir)
-- The fixture's recipes: Herb A goes into Potion P (2 and a vial), Oil O (1 makes 2), Batch
-- B (1 makes 5) and Rare R; Oil O into Elixir E (2 and a vial) and Cloth C (1); reagent 106
-- into Mystery M. Oil O and Elixir E are Fire Oil and Elixir of Holy Power in small.
-- id:market:lowest:median:listed:sold per day, and id:usual:days:trend.
local houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "100:18:17:19:2000:900;102:300:300:300:30:5;103:50:48:52:1300:800;"
	.. "104:39000:38000:40000:150:190;105:100:100:100:40:2;106:38:37:39:300:60;107:200:200:200:80:30;"
	.. "108:40:40:40:3000:500;3371:5:5:5:500:50"
houses["us-rppvp-alliance"].usual = "100:20:14:0;102:300:14:0;103:55:14:0;104:6500:14:0;105:100:14:0;106:40:14:0;"
	.. "107:200:14:0;108:40:14:0;3371:5:14:0"
-- Oil O spiked on six days; five had a day after them, and four of those were gone by it.
houses["us-rppvp-alliance"].spikes = "103:1200:6:250:300:5:4"
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Speculation, options = ns.Speculation, ns.db.options

local function List(filter)
	local found, counted = Speculation:List({
		cheaperThan = filter.cheaperThan or 1000, notYet = filter.notYet or false, wave = filter.wave or false,
		craftable = filter.craftable or false, busy = filter.busy ~= false, room = filter.room, type = filter.type,
		search = filter.search or "",
	})
	ns.Market:Sort(found, "canPay", true)
	return found, counted
end
local function Items(found)
	local ids = {}
	for index, entry in ipairs(found) do ids[index] = entry.item end
	return table.concat(ids, " ")
end

-- The list -----------------------------------------------------------------------------
-- 103 Oil O, usually 55c. Elixir E usually sells for 65s and 190 a day, from 2 Oil O and a
-- 4c vial: crafters can pay (6500 x 0.95 - 4) / 2 = 3085.5 an Oil O, 56 times its price,
-- and use 380 a day. Cloth C sells 500 a day, but at 40c it is worth less than the Oil O
-- it is made from: nobody makes it, so it makes no demand. Sold at 3085.5, Elixir E's crafters
-- still buy all 380: upside 380 x 3030.5 = 1151590.
-- 100 Herb A, usually 20c: Batch B pays 100 x 5 x 0.95 = 475 (0.4 a day), Potion P
-- (300 x 0.95 - 4) / 2 = 140.5 (10 a day), Oil O 55 x 2 x 0.95 = 104.5 (400 a day). Rare R
-- has no price. Need 410.4. One price for all: at 475 only Batch B's crafters buy, 0.4 x 455 =
-- 182 a day; at 140.5 Potion P's too, 10.4 x 120.5 = 1253.2; at 104.5 everyone, 410.4 x 84.5 =
-- 34678.8. The best price is Oil O's, though Batch B pays four times as much a unit.
-- 106: Mystery M pays 190, but crafters use only 30 a day: too little volume.
-- 3371 Empty Vial: a vendor sells it, so it never runs short.
local found, counted = List({})
eq(counted, 3, "three reagents have room to rise")
eq(Items(found), "103 100", "what crafters can pay the most for first")
local oil, herb = found[1], found[2]
eq(oil.bestName .. " " .. oil.canPay .. " " .. oil.room, "Elixir E 3085.5 " .. 3085.5 / 55, "Oil O: its best use, what crafters can pay, and the room")
eq(#oil.uses, 1, "a use that loses money is no use")
eq(oil.need .. " " .. oil.buying, "380 380", "Oil O's need, all of it bought at the best price")
eq(oil.supply, 1300 / 380, "the 1300 listed cover three and a half days")
eq(oil.buyAll, 65000, "buying all 1300 at 50c")
eq(oil.canPayNow, (38000 * 0.95 - 4) / 2, "with Elixir E's cheapest at 380s today, crafters can pay 180s")
eq(oil.waveTop, 38000 / 6500, "Elixir E's cheapest is 5.8 times its usual price while Oil O is not: the wave")
eq(oil.craftCost .. " " .. oil.crafters[1], "9 Kythe", "Kythe crafts Oil O for half a Herb A")
-- Oil O's spikes: the middle spike day 2s 50c, against a usual 55c. Its highest, 3s, is not
-- it: a market value is what was listed, not what sold.
eq(oil.peakTimes, 250 / 55, "Oil O spikes to 4.5 times its usual price")
eq(herb.peakTimes == nil and herb.spikeDays == nil, true, "Herb A never spiked")
-- 12c a vendor pays, at 60% for a day: 7.2c, rounded down as the game does.
eq(oil.deposit .. " " .. oil.spikeDays, "7 6", "a day's listing costs 7c; it spiked on six days")
eq(herb.bestName .. " " .. herb.canPay .. " " .. herb.room, "Oil O 104.5 5.225",
	"Herb A's best price is the one that sells the most gold a day, not what pays the most a unit")
eq(herb.need .. " " .. herb.buying, "410.4 410.4", "its need, and what sells at that price")
eq(herb.uses[1].name .. ", " .. herb.uses[3].name, "Oil O, Batch B", "its uses, the most used first")
eq(herb.waveTop, nil, "nothing Herb A goes into is spiking")
-- Batch B at ten times its usual price: its crafters use 0.4 Herb A a day of some 410, too
-- small a share to make a wave. Oil O at 2.5 times, nearly all of Herb A's use, does.
local alliance = ns.Market:HouseListings("us-rppvp-alliance")
local function HerbWave()
	for _, entry in ipairs((List({ busy = false, cheaperThan = 0 }))) do
		if entry.item == 100 then return entry.waveTop end
	end
end
local batch, oilRow = alliance[105], alliance[103]
alliance[105] = { 1000, 1000, 1000, 40, 2 }
eq(HerbWave(), nil, "a spiking product with a sliver of the reagent's use is no wave")
alliance[105], alliance[103] = batch, { 140, 138, 140, 1300, 800 }
eq(HerbWave(), 138 / 55, "one with most of its use is, at its cheapest listing over its usual price")
alliance[103] = oilRow

-- 106 pays 1s 90c, between Oil O's 30s 86c and Herb A's 1s 4c.
eq(Items(List({ busy = false })), "103 106 100", "without the volume limit, 106 too")
-- Were 106 usually 1s 20c, Mystery M's crafters could pay about 1s 90c: room under twice.
local usual106 = ns.Market:HouseUsual("us-rppvp-alliance")[106]
usual106[1] = 120
eq(Items(List({ busy = false, cheaperThan = 0 })), "103 100", "under twice the usual price: not listed")
local narrow = Items(List({ busy = false, cheaperThan = 0, room = false }))
eq(narrow:find("106", 1, true) ~= nil, true, "with the doubling not asked, any room above the usual lists it")
usual106[1] = 40
eq(Items(List({ cheaperThan = 30 })), "100", "cheaper than 30c: Herb A only")
eq(Items(List({ cheaperThan = 0 })), "103 100", "any price")
eq(Items(List({ wave = true })), "103", "only reagents of what is spiking now")
eq(Items(List({ craftable = true })), "103", "only what a character can craft")
eq(Items(List({ search = "elixir" })), "103", "search finds a reagent by its best use too")
eq(Items(List({ notYet = true })), "103 100", "neither has spiked yet")
eq(herb.type .. ", " .. oil.type, "Herbs, Gems, dyes & other", "item types from the game's classes")
eq(Items(List({ type = "Herbs" })), "100", "only herbs")

-- What you hold and have listed: Kythe keeps 40 Oil O in the bank and 5 in its bags, the
-- account bank 10 more: 55. 12 of a listing of 20 are still up.
ns.db.holdings.characters["Player-91-00000001"] = { name = "Kythe", house = "us-rppvp-alliance", bank = { [103] = 40 }, bags = { [103] = 5 } }
ns.db.holdings.account = { items = { [103] = 10 } }
table.insert(ns.db.history.events, { t = time(), kind = "listed", key = 103, name = "Oil O", count = 20, open = 12, hours = 24 })
local mine = List({})
eq(mine[1].held .. " " .. mine[1].yours, "55 12", "Oil O held and listed")
eq(mine[2].held == nil and mine[2].yours == nil, true, "none of Herb A")

-- The page ------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("spec")
eq(TradewindsFrame.selectedTab, 5, "/tw spec opens the fifth tab")
local box
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" then box = frame end
end
eq(#box.provider.list, 2, "the page lists both")
local cells = {}
for index, cell in ipairs(box.rows[1].cells) do cells[index] = cell.text end
-- Now 48c against a usual 55c: 0.873 of it, 13% under.
eq(table.concat(cells, " | "), "Oil O | 55 | 12 | 0g 0s 55c | 0g 0s 48c | -13% | 4.5x | 6 | 0g 30s 86c | 56.1x | 380 | 3.4d | 6g 50s 0c | 0g 0s 7c",
	"a row: item, held, yours, usual, now, against usual, peak, spike days, can pay, room, need, supply, buy all, deposit")
box.rows[1].scripts.OnEnter(box.rows[1])
local tip = table.concat(Stub.tooltip, " / ")
-- The stub leaves the game's plural codes as they are.
eq(tip, "Used in / "
	.. "Elixir E (x2): 190 a day, pays 0g 30s 86c, 1g 80s 48c now (5.8x) / "
	.. "At 0g 30s 86c: 380 a day / "
	.. "Need 380 a day; 1300 listed (3.4 |4day:days;) / "
	.. "Buy all: 6g 50s 0c / "
	.. "Deposit: 0g 0s 7c a day / "
	.. "Spiked 6 |4day:days; this month: usually 0g 2s 50c, peak 0g 3s 0c / "
	.. "4 of 5 spikes gone the next day",
	"the tooltip: its uses, what sells at the best price, how short the supply is, what buying it all costs, the deposit against a sale, its spikes")

local headers = {}
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent then
		headers[#headers + 1] = frame.column.label
	end
end
eq(table.concat(headers, ", "), "Made from it, Profession, Takes, Makes, Usual, Now, Sold/day, Can pay, Need/day, Counted, "
	.. "Item, Held, Yours, Usual, Now, vs usual, Peak, Spikes, Can pay, Room, Need/day, Supply, Buy all, Deposit",
	"its columns: the recipes of the selected item, then the list")

-- The recipes panel under the list: empty until a reagent is clicked.
local recipeBox
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" and frame.parent == box.parent and frame ~= box then recipeBox = frame end
end
eq(#recipeBox.provider.list, 0, "no recipes before a reagent is clicked")
box.rows[1].scripts.OnClick(box.rows[1], "LeftButton")
local function RecipeRow(index)
	local texts = {}
	for i, cell in ipairs(recipeBox.rows[index].cells) do texts[i] = cell.text end
	return table.concat(texts, " | ")
end
eq(#recipeBox.provider.list, 2, "clicking Oil O lists the two recipes it goes into")
-- Elixir E: 2 a craft, 190 sold a day, crafters can pay 3085.5. Cloth C: 1 a craft, 500 a day,
-- but 40c x 0.95 = 38c is less than the 55c Oil O costs.
eq(RecipeRow(1), "Elixir E | Alchemy | 2 | 1 | 0g 65s 0c | 3g 80s 0c | 190 | 0g 30s 86c | 380 | Yes", "the recipe that counts")
eq(RecipeRow(2), "Cloth C | Tailoring | 1 | 1 | 0g 0s 40c | 0g 0s 40c | 500 | 0g 0s 38c | 500 | [Sells for less than it costs]",
	"and the one that does not, with why")
eq(box.rows[1].Selected.shown and not box.rows[2].Selected.shown, true, "the clicked reagent is marked, and only it")

local menu
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowStyle1FilterDropdownTemplate" then menu = frame end -- this tab's is the last made
end
local generated = menu:GenerateMenu()
local radio
for _, element in ipairs(generated.elements) do
	if element.text == "Cheaper than 0g 1s 0c" then radio = element end
end
eq(radio ~= nil, true, "Options offers price limits")
radio.setSelected()
eq(options.speculation.cheaperThan, 100, "choosing one is remembered")
eq(#box.provider.list, 2, "both are cheaper than 1s")
local typeMenu
for _, element in ipairs(menu:GenerateMenu().elements) do
	if element.text == "Type" then typeMenu = element end
end
local herbs
for _, element in ipairs(typeMenu.elements) do
	if element.text == "Herbs" then herbs = element end
end
eq(typeMenu.elements[1].text .. ", " .. #typeMenu.elements, "Any type, 14", "Options offers every type, and any")
herbs.setSelected()
eq(options.speculation.type .. " " .. #box.provider.list, "Herbs 1", "choosing herbs lists Herb A only")
typeMenu.elements[1].setSelected()
eq(options.speculation.type == nil and #box.provider.list == 2, true, "and any type lists both again")

-- Hourly ceilings: what the daily history averages away ----------------------------------
-- An hourly scan saw Oil O's cheapest reach 4s, and units leave while it cost 3s.
houses["us-rppvp-alliance"].ceilings = "103:400:300"
local hourly = Stub.LoadAddon(addonDir, dataDir)
Tradewinds_Prices.houses = houses
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local ceiled = hourly.Speculation:List({ cheaperThan = 1000, notYet = false, wave = false, craftable = false, busy = true, search = "" })
hourly.Market:Sort(ceiled, "canPay", true)
eq(ceiled[1].hourHigh .. " " .. ceiled[1].paid, "400 300", "the hourly ceilings are read")
eq(ceiled[1].peakTimes, 300 / 55, "a sale within the hour at 3s, over the middle spike day's 2s 50c, is the peak")
SlashCmdList.TRADEWINDS("spec")
local hourBox
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" then hourBox = frame end
end
hourBox.rows[1].scripts.OnEnter(hourBox.rows[1])
eq(table.concat(Stub.tooltip, " / "):find("Hourly high 0g 4s 0c; sold at 0g 3s 0c", 1, true) ~= nil,
	true, "and the tooltip tells what they saw")

-- A product made two ways counts only toward the cheaper -------------------------------------
-- Transmute O makes one Oil O from one of reagent 106, at 40c; Oil O's own recipe makes two
-- from one Herb A, at 10c each. Crafters make Oil O from Herb A, so 106 gets no use from it.
local twoWays = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		table.insert(Tradewinds_Recipes.recipes, { "Transmute O", "alchemy", 103, 1, { { 106, 1 } }, 9010, nil, 60, 90, nil })
	elseif name == "Sources.lua" then
		Tradewinds_Sources.cooldowns = {} -- the fixture gives Oil O's own recipe one
	end
end)
Tradewinds_Prices.houses = houses
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
eq(#twoWays.Market:RecipesMaking(103), 2, "Oil O is made two ways")
local everything = twoWays.Speculation:List({ cheaperThan = 0, notYet = false, wave = false, craftable = false, busy = false, search = "" })
local uses = {}
for _, entry in ipairs(everything) do
	local names = {}
	for _, use in ipairs(entry.uses) do names[#names + 1] = use.name end
	uses[entry.item] = table.concat(names, ", ")
end
eq(uses[106], "Mystery M", "reagent 106: no use as Oil O, which is cheaper made from Herb A")
eq(uses[100], "Oil O, Potion P, Batch B", "Herb A keeps Oil O")

-- Transmute E makes an Elixir E from one Cloth C (40c), far cheaper than two Oil O and a
-- vial (114c). Without a cooldown it is how Elixir E gets made: Cloth C gains the use, and
-- Oil O loses it. With a cooldown of an hour, Elixir E is still made from Oil O.
local function UsesWithTransmute(cooldown)
	local loaded = Stub.LoadAddon(addonDir, dataDir, function(name)
		if name == "Recipes.lua" then
			table.insert(Tradewinds_Recipes.recipes, { "Transmute E", "alchemy", 104, 1, { { 108, 1 } }, 9010, nil, 60, 90, nil })
		elseif name == "Sources.lua" then
			Tradewinds_Sources.cooldowns = { [9010] = cooldown }
		end
	end)
	Tradewinds_Prices.houses = houses
	TradewindsDB = nil
	Stub.Fire("ADDON_LOADED", "Tradewinds")
	Stub.Fire("PLAYER_LOGIN")
	local found = {}
	for _, entry in ipairs(loaded.Speculation:List({ cheaperThan = 0, notYet = false, wave = false, craftable = false, busy = false, search = "" })) do
		local names = {}
		for _, use in ipairs(entry.uses) do names[#names + 1] = use.name end
		found[entry.item] = table.concat(names, ", ")
	end
	return found, loaded
end
local free = UsesWithTransmute(nil)
eq(free[108], "Elixir E", "without a cooldown the transmute makes Elixir E, from Cloth C")
eq(free[103], nil, "and Oil O makes none, so it has no room left")
local capped, loaded = UsesWithTransmute(3600)
eq(loaded.Market:RecipeOfSpell(9010).cooldown, 3600, "the transmute's cooldown is read")
eq(capped[108], nil, "with a cooldown of an hour, Cloth C gets no use from it")
eq(capped[103], "Elixir E", "and Elixir E is made from Oil O")


-- Both ways of making Oil O with a cooldown, as Essence of Earth is made from Essence of
-- Fire or Living Essence: only the cheaper, Herb A's at 10c an oil against 106's 40c,
-- counts. Each counted toward every product its way makes, before.
local bothCapped = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		table.insert(Tradewinds_Recipes.recipes, { "Transmute O", "alchemy", 103, 1, { { 106, 1 } }, 9010, nil, 60, 90, nil })
	elseif name == "Sources.lua" then
		Tradewinds_Sources.cooldowns[9010] = 3600
	end
end)
Tradewinds_Prices.houses = houses
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
eq(bothCapped.Market:RecipeOfSpell(9002).cooldown ~= nil and bothCapped.Market:RecipeOfSpell(9010).cooldown ~= nil, true,
	"both ways have a cooldown")
local cappedUses = {}
for _, entry in ipairs(bothCapped.Speculation:List({ cheaperThan = 0, notYet = false, wave = false, craftable = false, busy = false, search = "" })) do
	local names = {}
	for _, use in ipairs(entry.uses) do names[#names + 1] = use.name end
	cappedUses[entry.item] = table.concat(names, ", ")
end
eq(cappedUses[106], "Mystery M", "reagent 106: no use as Oil O, the dearer of two capped ways")
eq(cappedUses[100], "Oil O, Potion P, Batch B", "Herb A keeps Oil O")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
