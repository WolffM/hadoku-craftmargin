-- The Disenchant tab, under plain Lua 5.1: what disenchanting gear is expected to give,
-- worked against hand-made numbers, then the page that shows it.
-- Usage: lua tests/test_disenchant.lua <addon dir> <fixture dir>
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

-- Gear: name, quality, class (2 weapon, 4 armor), subclass, item level.
-- 700 armor and 701 weapon, uncommon, 38; 702 rare 58; 703 epic 45; 704 uncommon armor the
-- game forbids; 705 common armor; 706 an epic under 40. 707 is in no data: the game tells.
local ns = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		local items = Tradewinds_Recipes.items
		items[700] = { "Chain Vest", 2, 4, 3, 38 }
		items[701] = { "Iron Sword", 2, 2, 7, 38 }
		items[702] = { "Blue Ring", 3, 4, 0, 58 }
		items[703] = { "Purple Cloak", 4, 4, 1, 45 }
		items[704] = { "Officer's Cape", 2, 4, 1, 30 }
		items[705] = { "Grey Shirt", 1, 4, 1, 20 }
		items[706] = { "Old Epic", 4, 4, 1, 35 }
		items[708] = { "Leather Cap", 2, 4, 2, 38 }
		items[10940] = { "Strange Dust", 1, 7, 12 }
		items[10939] = { "Greater Magic Essence", 2, 7, 12 }
		items[10978] = { "Small Glimmering Shard", 2, 7, 12 }
		items[11137] = { "Vision Dust", 1, 7, 12 }
		items[11135] = { "Greater Mystic Essence", 2, 7, 12 }
		items[11139] = { "Large Glowing Shard", 3, 7, 12 }
		items[11177] = { "Small Radiant Shard", 3, 7, 12 }
		items[14344] = { "Large Brilliant Shard", 3, 7, 12 }
		items[20725] = { "Nexus Crystal", 4, 7, 12 }
		Tradewinds_Recipes.suffixes[501] = "of the Bear"
	elseif name == "Sources.lua" then
		Tradewinds_Sources.noDisenchant = { [704] = true }
	end
end)
-- id:market:lowest:median:listed:sold per day. Vision Dust usually goes for 8c, under today's
-- 10c. Small Radiant Shard has none listed, only a price of the past.
local house = Tradewinds_Prices.houses["us-rppvp-alliance"]
house.data = "11137:1000:900:1000:500:90;11135:2000:2000:2000:50:9;11139:4000:4000:4000:5:2;14344:10000:10000:10000:9:3;"
	.. "20725:100000:100000:100000:1:1;10940:100:100:100:999:99;"
	.. "700:1200:1100:1200:2:0.5;701:3000:3000:3000:1:0.2;702:9000:9000:9000:1:0.1;703:9000:9000:9000:1:0.1;"
	.. "704:10:10:10:1:1;705:10:10:10:1:1;706:10:10:10:1:1"
house.variants = "700-501:500:500:500:1:0.5"
house.past = "11177:3000:3000:3000:30:1"
house.usual = "11137:800:14:0"
-- At Blackwater: 701 and 703 cheaper than at home, 702 dearer, 708 only there.
Tradewinds_Prices.houses["us-rppvp-neutral"].data = "701:2000:2000:2000:4:1;702:12000:12000:12000:1:0.1;"
	.. "703:7000:7000:7000:2:0.3;708:500:500:500:1:1"
TradewindsDB = { options = { duration = 0 } } -- the sums below are after the 5% cut only
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Disenchant, options = ns.Disenchant, ns.db.options

local function List(filter)
	local found, waiting = Disenchant:List({ source = filter.source or "buy", gain = filter.gain ~= false,
		canDisenchant = filter.canDisenchant or false, search = filter.search or "" })
	ns.Market:Sort(found, "gain", true)
	return found, waiting
end
local function Keys(found)
	local keys = {}
	for index, entry in ipairs(found) do keys[index] = tostring(entry.key) end
	return table.concat(keys, " ")
end
local function Find(found, key)
	for _, entry in ipairs(found) do
		if entry.key == key then return entry end
	end
end

-- What disenchanting gives -------------------------------------------------------------
-- Each material after the 5% cut: Vision Dust at the usual 800, 760; Greater Mystic 1900; Large
-- Glowing 3800; Large Brilliant 9500; Nexus 95000; Small Radiant at its price of the past, 2850.
-- 700, armor 36-40: 75% Vision Dust x1-2, 20% Greater Mystic x1-2, 5% Large Glowing.
--   .75 x 1.5 x 760 + .2 x 1.5 x 1900 + .05 x 3800 = 855 + 570 + 190 = 1615.
-- 701, a weapon: the dust and essence odds swapped. .2 x 1.5 x 760 + .75 x 1.5 x 1900 + 190 = 2555.5.
-- 702, rare 56 and up: .995 x 9500 + .005 x 95000 = 9927.5. 703, epic 41-45: 3 Small Radiant, 8550.
-- 708, armor like 700, is listed only at Blackwater.
-- Each is bought in the cheaper house: 701 at Blackwater for 2000, 703 there for 7000.
local all, waiting = List({ gain = false })
eq(waiting, false, "nothing to wait for")
eq(Keys(all), "703 700-501 708 702 701 700", "gear in either house that can be disenchanted, the best gain first")
local vest, sword, ring, cloak = Find(all, 700), Find(all, 701), Find(all, 702), Find(all, 703)
eq(vest.value, 1615, "uncommon armor: mostly dust")
eq(sword.value, 2555.5, "an uncommon weapon: mostly essence")
eq(ring.value, 9927.5, "rare: a shard, and a Nexus Crystal one time in 200")
eq(cloak.value, 8550, "epic: 2 to 4 shards, at a price of the past when none is listed")
eq(vest.level .. " " .. vest.skill .. " " .. sword.skill .. " " .. ring.skill .. " " .. cloak.skill, "38 100 100 200 125",
	"item level, and the Enchanting each needs")
eq(vest.price .. " " .. vest.gain .. " " .. vest.where .. " " .. tostring(vest.away), "1200 415 home nil",
	"listed only at home: bought there, at market value")
eq(vest.margin, 415 / 1200, "margin on the price")
eq(sword.home .. " " .. sword.away .. " " .. sword.where .. " " .. sword.price .. " " .. sword.gain .. " " .. sword.units,
	"3000 2000 away 2000 555.5 4", "in both: bought in the cheaper, with its listed units")
eq(ring.where .. " " .. ring.price, "home 9000", "dearer at Blackwater: bought at home")
eq(Find(all, 708).where .. " " .. Find(all, 708).gain, "away 1115", "listed only at Blackwater")
eq(Find(all, "700-501").value .. " " .. Find(all, "700-501").gain, "1615 1115", "a suffix gives what its item does")
eq(Keys(List({})), "703 700-501 708 702 701 700", "only a gain: here, all of them")
options.basis = 2
eq(Find(List({}), 700).price, 1100, "the price basis applies: the lowest buyout")
options.basis = 1

-- Skill ---------------------------------------------------------------------------------
Stub.professions = { 333 }
Stub.professionRank[333] = 150
eq(Disenchant:Skill(), 150, "the character's Enchanting")
eq(Keys(List({ gain = false, canDisenchant = true })), "703 700-501 708 701 700", "only what 150 Enchanting can disenchant")
eq(Keys(List({ search = "ring" })), "702", "search")

-- What the account holds ---------------------------------------------------------------
-- 700 sells at home for 1200 after the 5% cut, 1140: 475 less than its disenchant. 702 sells
-- at home for 8550, at Blackwater for 12000 after its 15% cut, 10200: the better sale, 272.5
-- more than its disenchant. 707 the game has to load: a weapon of 20 gives 20% Strange Dust
-- x2-3 (95 each), 75% Greater Magic Essence and 5% Small Glimmering Shard, neither priced:
-- 47.5. No house lists it; a vendor pays 30.
TradewindsDB.holdings.characters["Player-91-0000000B"] = { name = "Tiptoe", surname = "Battlehammer",
	house = "us-rppvp-alliance", bank = { [702] = 2, [707] = 1 }, bags = { [700] = 1 } }
local held
held, waiting = List({ source = "held", gain = false })
eq(Keys(held) .. " " .. tostring(waiting), "700 702 true", "held gear; one item still loading")
Stub.itemInfo[707] = { 2, 20, 2 }
Stub.sellPrice[707] = 30
held, waiting = List({ source = "held", gain = false })
eq(Keys(held) .. " " .. tostring(waiting), "700 707 702 false", "and once the game has it")
eq(Find(held, 700).where .. " " .. Find(held, 700).price .. " " .. Find(held, 700).gain, "home 1140 475",
	"held: what one sells for at home after the cut")
local ring = Find(held, 702)
eq(ring.home .. " " .. ring.away .. " " .. ring.where .. " " .. ring.price .. " " .. ring.gain .. " " .. ring.units,
	"8550 10200 away 10200 -272.5 2", "the better sale of the two houses, after each one's cut")
local loose = Find(held, 707)
eq(loose.value .. " " .. loose.price .. " " .. loose.where .. " " .. tostring(loose.unpriced), "47.5 30 vendor true",
	"no auction price: a vendor's; materials without a price count as nothing")
-- A listing's deposit comes back when it sells: with 24 hour auctions and vendor prices for
-- the gear and its materials, nothing changes.
options.duration = 24
Stub.sellPrice[700], Stub.sellPrice[702], Stub.sellPrice[11137], Stub.sellPrice[11135] = 300, 2000, 50, 100
held = List({ source = "held", gain = false })
eq(Find(held, 700).gain .. " " .. Find(held, 702).gain .. " " .. Find(held, 707).value, "475 -272.5 47.5",
	"no deposit comes off what gear or its materials bring")
options.duration = 0
Stub.sellPrice[700], Stub.sellPrice[702], Stub.sellPrice[11137], Stub.sellPrice[11135] = nil, nil, nil, nil

-- The page ------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("de")
eq(TradewindsFrame.selectedTab, 7, "/tw de opens the seventh tab")
local box = Stub.FindByTemplate("WowScrollBoxList", 2) -- after the crafting tab's
local function Row(index)
	local cells = {}
	for column, cell in ipairs(box.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
eq(Row(1), "Purple Cloak | 45 | 125 | [0g 90s 0c] | 0g 70s 0c | Blackwater | 0g 85s 50c | 0g 15s 50c | 22% | 2 | 0.3",
	"a row: item, level, skill, price in each house (grey: not the one used), the cheaper, disenchant, gain, margin, listed, sold")
eq(Row(4), "Blue Ring | 58 | 200 | 0g 90s 0c | [1g 20s 0c] | Alliance | 0g 99s 28c | 0g 9s 28c | 10% | 1 | 0.1",
	"bought at home when Blackwater is dearer")
box.rows[4].scripts.OnEnter(box.rows[4])
local tip = table.concat(Stub.tooltip, " / ")
eq(tip:find("99.5% Large Brilliant Shard x1: 0g 95s 0c each / 0.5% Nexus Crystal x1: 9g 50s 0c each", 1, true) ~= nil, true,
	"the tooltip: each material, its odds and what one brings")
eq(tip:find("Disenchant 0g 99s 28c, needs Enchanting 200", 1, true) ~= nil, true, "and what it comes to")
local function Status()
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find("Alliance and Blackwater   |   Enchanting 150", 1, true) then return frame.text end
	end
end
eq(Status() ~= nil, true, "the status line: the character's Enchanting")

-- Gear the game has not loaded yet: the page says it is reading it, not that nothing matches.
TradewindsDB.holdings.characters["Player-91-0000000B"].bank[709] = 1
local _, loadingWait, loadingItems = Disenchant:List({ source = "held", gain = false, canDisenchant = false, search = "" })
eq(tostring(loadingWait) .. " " .. loadingItems, "true 1", "how many items the game is still loading")
options.disenchant.source, options.disenchant.canDisenchant = "held", true
Stub.professionRank[333] = 0 -- nothing passes
ns.UI:Refresh()
local function Shown(pattern)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find(pattern, 1, true) then return frame.text end
	end
end
eq(Shown("Reading 1 items from the game...") ~= nil, true, "an empty list while items load says so")
eq(Shown("|   Reading 1 items") ~= nil, true, "and the bottom line counts them")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
