-- The Twink tab, under plain Lua 5.1: the best gear for sale a class can wear under a level
-- cap, scored from its stats and held against what the character wears, and the strongest
-- consumables the cap allows; then the page that shows them.
-- Usage: lua tests/test_twink.lua <addon dir> <fixture dir>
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

-- Items: name, quality, class (0 consumable, 2 weapon, 4 armor), subclass, item level,
-- required level, inventory type.
local ns = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		local items = Tradewinds_Recipes.items
		items[800] = { "Chain Vest", 2, 4, 3, 20, 15, 5 }
		items[801] = { "Leather Tunic", 2, 4, 2, 23, 18, 5 }
		items[802] = { "Plate Chest", 2, 4, 4, 23, 18, 5 }
		items[803] = { "Silk Robe", 2, 4, 1, 30, 25, 20 }
		items[804] = { "Great Axe", 2, 2, 1, 22, 17, 17 }
		items[805] = { "Oak Wand", 2, 2, 19, 20, 15, 26 }
		items[806] = { "Stout Ring", 2, 4, 0, 15, 10, 11 }
		items[807] = { "Strong Ring", 2, 4, 0, 15, 10, 11 }
		items[808] = { "Quick Ring", 2, 4, 0, 15, 10, 11 }
		items[809] = { "Bracers", 2, 4, 2, 17, 12, 9 }
		items[810] = { "Healing Potion", 1, 0, 1, 22, 12, 0 }
		items[811] = { "Greater Healing Potion", 1, 0, 1, 31, 21, 0 }
		items[812] = { "Minor Healing Potion", 1, 0, 1, 5, 1, 0 }
		items[813] = { "Elixir of Might", 1, 0, 2, 12, 2, 0 }
		items[816] = { "Plain Helm", 1, 4, 3, 12, 7, 1 }
		items[817] = { "Plain Mantle", 1, 4, 2, 12, 7, 3 }
		items[818] = { "Dull Ring", 1, 4, 0, 12, 7, 11 }
		items[820] = { "Quick Blade", 2, 2, 7, 18, 13, 13 }
		items[821] = { "Fine Blade", 2, 2, 7, 18, 13, 13 }
		items[822] = { "Heavy Blade", 2, 2, 7, 18, 13, 13 }
		items[823] = { "Dull Blade", 2, 2, 7, 18, 13, 13 }
		items[824] = { "Fire Goggles", 2, 4, 1, 41, 0, 1 }
		items[825] = { "Green Tinted Goggles", 2, 4, 1, 30, 0, 1 }
		Tradewinds_Recipes.suffixes[501] = "of the Bear"
	end
end)
-- id:market:lowest:median:listed:sold per day. 814 and 815 are in no data: the game tells.
local house = Tradewinds_Prices.houses["us-rppvp-alliance"]
house.data = "800:5000:5000:5000:3:1;801:3000:3000:3000:1:1;802:900:900:900:1:1;803:100:100:100:1:1;"
	.. "804:20000:20000:20000:1:0.5;805:700:700:700:1:1;806:400:400:400:1:1;807:300:300:300:1:1;808:200:200:200:1:1;"
	.. "810:50:50:50:20:9;811:90:90:90:20:9;812:10:10:10:40:9;813:30:30:30:5:2;815:1:1:1:1:1;"
	.. "816:150:150:150:2:1;817:120:120:120:2:1;818:90:90:90:2:1"
house.variants = "809-501:1500:1500:1500:2:0.5"
Tradewinds_Prices.houses["us-rppvp-neutral"].data = "800:4000:4000:4000:1:0.2;814:2500:2500:2500:1:0.1"

-- What the game says each adds.
local BEAR = "item:809::::::::::::1:501"
Stub.itemStats = {
	[800] = { ITEM_MOD_STRENGTH_SHORT = 5, ITEM_MOD_STAMINA_SHORT = 4, RESISTANCE0_NAME = 100 },
	[801] = { ITEM_MOD_AGILITY_SHORT = 6, ITEM_MOD_STAMINA_SHORT = 3, RESISTANCE0_NAME = 60 },
	[802] = { ITEM_MOD_STRENGTH_SHORT = 9, RESISTANCE0_NAME = 300 },
	[803] = { ITEM_MOD_INTELLECT_SHORT = 9 },
	[804] = { ITEM_MOD_STRENGTH_SHORT = 4, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 },
	[805] = { ITEM_MOD_INTELLECT_SHORT = 2, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 12 },
	[806] = { ITEM_MOD_STAMINA_SHORT = 3 },
	[807] = { ITEM_MOD_STRENGTH_SHORT = 2 },
	[808] = { ITEM_MOD_AGILITY_SHORT = 1 },
	[BEAR] = { ITEM_MOD_STRENGTH_SHORT = 3, ITEM_MOD_STAMINA_SHORT = 3 },
	[814] = { ITEM_MOD_AGILITY_SHORT = 4 },
	[850] = { ITEM_MOD_STAMINA_SHORT = 1 },
	[851] = { ITEM_MOD_STAMINA_SHORT = 2 },
	-- White gear: a helm with armor only, and a mantle and a ring the game says nothing of.
	[816] = { RESISTANCE0_NAME = 40 },
	[817] = {},
	[818] = {},
}
-- Every item of the data is loaded; 814, uncommon leather gloves of level 20 for level 14,
-- the game knows; 815 it is still loading.
for id = 800, 818 do Stub.itemInfo[id] = { 2, 20, 4 } end
Stub.itemInfo[814], Stub.itemInfo[815] = nil, nil
Stub.itemInfo[814] = { 2, 20, 4, 14, 2 }
Stub.inventoryType[814] = 10

-- A level 19 warrior wearing a chest of score 0.8 and one ring of 1.6.
Stub.character.class, Stub.character.level = "WARRIOR", 19
Stub.equipped = {
	[5] = "|cffffffff|Hitem:850::::::::19:0::::|h[Old Shirt]|h|r",
	[11] = "|cffffffff|Hitem:851::::::::19:0::::|h[Old Ring]|h|r",
}
Stub.itemInfo[850], Stub.itemInfo[851] = { 1, 10, 4, 5, 1 }, { 1, 10, 4, 5, 0 }
TradewindsDB = {}
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Twink, options = ns.Twink, ns.db.options.twink

local function List(filter)
	local base = Twink:Filter("")
	for key, value in pairs(filter or {}) do base[key] = value end
	local entries, loading, wearing = Twink:List(base)
	table.sort(entries, function(a, b) return a.rank < b.rank end)
	return entries, loading, wearing
end
local function Keys(entries)
	local keys = {}
	for index, entry in ipairs(entries) do keys[index] = tostring(entry.key) end
	return table.concat(keys, " ")
end
local function Find(entries, key)
	for _, entry in ipairs(entries) do
		if entry.key == key then return entry end
	end
end

-- Who for, and at what level ---------------------------------------------------------------
local filter = Twink:Filter("")
eq(filter.class .. " " .. filter.role .. " " .. filter.cap .. " " .. filter.view, "WARRIOR strength 19 gear",
	"the character's class, its usual role, the bracket of its level, gear first")
Stub.character.level = 60
eq(Twink:Filter("").cap, 19, "a character past the brackets shops for 19")
Stub.character.level = 23
eq(Twink:Filter("").cap, 29, "one of 23 for 29")
Stub.character.level = 19

-- Scoring -----------------------------------------------------------------------------------
-- Melee, strength: Strength 1, Stamina 0.8, armor 0.02 a point; melee weapon DPS 7.
local role
local score = Twink:Score({ ITEM_MOD_STRENGTH_SHORT = 5, ITEM_MOD_STAMINA_SHORT = 4, RESISTANCE0_NAME = 100 },
	{ weights = { ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_STAMINA_SHORT = 0.8, RESISTANCE0_NAME = 0.02 },
		melee = 7, ranged = 1, wand = 0 }, 4, 3)
eq(score, 10.2, "a vest: 5 + 3.2 + 2")
local axe, parts = Twink:Score({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 }, { weights = {}, melee = 7, ranged = 1, wand = 3 }, 2, 1)
eq(axe .. " " .. parts[1][1], "70 ITEM_MOD_DAMAGE_PER_SECOND_SHORT", "a melee weapon's damage at the melee weight")
eq((Twink:Score({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 }, { weights = {}, melee = 7, ranged = 1, wand = 3 }, 2, 19)), 30,
	"a wand's at the wand weight")
eq((Twink:Score({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 }, { weights = {}, melee = 7, ranged = 1, wand = 3 }, 4, 6)), 0,
	"armor's never")

-- The gear ------------------------------------------------------------------------------------
-- The vest 10.2 over the tunic 9; plate needs 40 and the robe 25. The axe: 4 + 70 = 74.
-- Rings: Stamina 3 = 2.4 against no second ring, Strength 2 against the worn ring's 1.6.
-- The Bear bracers 3 + 2.4; the gloves from Blackwater, Agility 4 x 0.9. White gear: the
-- helm's 40 armor, 0.8; the mantle scores nothing but is armor, so it stays; the ring goes.
local gear, loading, wearing = List()
eq(Keys(gear), "816 817 800 809-501 814 806 807 804", "the best a warrior of 19 can wear, a slot at a time in the pane's order")
eq(("%g %g"):format(Find(gear, 816).score, Find(gear, 817).score), "0.8 0", "white helm and mantle: the best of their slots")
eq(loading, 1, "one item still loading")
eq(Stub.requested ~= nil, true, "and asked for")
local vest = Find(gear, 800)
eq(("%s %g %g %d %d %s"):format(vest.group, vest.score, vest.upgrade, vest.home, vest.away, vest.where),
	"Chest 10.2 9.4 5000 4000 away", "the vest: its score over the worn chest's 0.8, cheaper at Blackwater")
eq(("%g %g"):format(Find(gear, 806).upgrade, Find(gear, 807).upgrade), "2.4 0.4",
	"the best ring is held against the empty finger, the next against the worn ring")
eq(("%g %g"):format(Find(gear, 804).score, Find(gear, 804).upgrade), "74 74", "the axe against empty hands")
eq(("%g %s %d"):format(Find(gear, "809-501").score, Find(gear, "809-501").name, Find(gear, "809-501").price),
	"5.4 Bracers of the Bear 1500", "a variant by its own stats and price")
eq(("%g %s %d"):format(Find(gear, 814).score, Find(gear, 814).group, Find(gear, 814).req), "3.6 Hands 14",
	"an item in no data, from what the game says")
eq(wearing[5].score, 0.8, "what is worn is scored too")
eq(Twink:Total(gear), 150 + 120 + 4000 + 1500 + 2500 + 400 + 300 + 20000, "and what it all costs")

eq(Keys((List({ bestOnly = false }))), "816 817 800 801 809-501 814 806 807 808 804", "everything, not only the best")
eq(Keys((List({ search = "ring" }))), "806 807", "search")
Stub.itemStats[850] = { ITEM_MOD_STRENGTH_SHORT = 20 }
eq(Keys((List({ upgrades = true }))), "816 809-501 814 806 807 804",
	"only upgrades: the vest is not one on a chest of 20, nor a mantle of 0 on bare shoulders")
Stub.itemStats[850] = { ITEM_MOD_STAMINA_SHORT = 1 }

-- Another class: a mage shops for a caster, and what this warrior wears is not counted.
gear, loading, wearing = List({ class = "MAGE", role = "caster" })
eq(Keys(gear), "806 805", "cloth and a wand: the robe needs 25; rings with nothing a caster wants are left out")
eq(Keys((List({ cap = 6 }))), "", "at 6, nothing: the helm and mantle need 7")
eq(("%g %s %s"):format(Find(gear, 805).score, tostring(Find(gear, 805).upgrade), tostring(wearing)), "37.2 nil false",
	"the wand: Intellect 2 x 0.6 and 12 DPS x 3; no upgrade for another class")
eq(Keys((List({ cap = 29, class = "MAGE", role = "caster" }))), "803 806 805", "at 29 the robe too")
eq(Keys((List({ cap = 40 }))):find("802", 1, true) ~= nil, true, "plate for a warrior at 40")

-- Consumables -----------------------------------------------------------------------------------
eq(Keys((List({ view = "consumables" }))), "810 812 813", "potions, the strongest first, then elixirs; the greater potion needs 21")
eq(Find((List({ view = "consumables" })), 810).group, "Potion", "by kind")

-- The page ----------------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("twink")
eq(TradewindsFrame.selectedTab .. " " .. tostring(ns.db.options.twinkTab), "8 true", "/tw twink opens the eighth tab, and switches it on")
local box
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" then box = frame end
end
eq(#box.provider.list, 8, "the page lists the gear")
local function Row(index)
	local cells = {}
	for column, cell in ipairs(box.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
eq(Row(3), "Chest | Chain Vest | 15 | 10 | |cff808080-|r | +9 | [50s] | 40s | Blackwater | 1 | 0.2",
	"a row: slot, item, level needed, score, upgrade, each house's price (grey: not the cheaper), where, listed, sold")
box.rows[3].scripts.OnEnter(box.rows[3])
local tip = table.concat(Stub.tooltip, " / ")
eq(tip:find("Score 10: ", 1, true) ~= nil and tip:find("Worn there: 1", 1, true) ~= nil, true,
	"the tooltip: the score's sum and what is worn there")
local function StatusText()
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find("Level 19 Warrior", 1, true) then return frame.text end
	end
end
eq(StatusText() and StatusText():find("Level 19 Warrior, melee, strength, against what you wear   |   All 2g 89s 70c", 1, true) ~= nil,
	true, "the status line: for whom, and what it all costs")

local capBox
for _, frame in ipairs(Stub.frames) do
	if frame.template == "InputBoxTemplate" then capBox = frame end
end
capBox:SetText("10")
capBox.scripts.OnTextChanged(capBox, true)
eq(options.cap, 10, "the level as it is typed")
eq(StatusText() == nil, true, "and the list follows it")
local status10
for _, frame in ipairs(Stub.frames) do
	if frame.kind == "FontString" and frame.text and frame.text:find("Level 10 Warrior", 1, true) then status10 = frame.text end
end
eq(status10 ~= nil, true, "at 10")
eq(#box.provider.list, 4, "only what 10 allows: the white helm and mantle, and the two rings of 10")
capBox:SetText("")
capBox.scripts.OnTextChanged(capBox, true)
eq(options.cap, nil, "an empty box: back to the bracket")

-- One-hand swords: damage per second 10 at 1.5, 11 at 2.0 with Strength, 9.5 at 2.8, and 7 at
-- 3.0, under 85% of the best 11. The best, then the fastest and slowest near the top.
for id, sword in pairs({ [820] = { 10, "1.50" }, [821] = { 11, "2.00" }, [822] = { 9.5, "2.80" }, [823] = { 7, "3.00" } }) do
	Stub.itemStats[id] = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = sword[1], ITEM_MOD_STRENGTH_SHORT = id == 821 and 2 or nil }
	Stub.itemLines[id] = { { "10 - 20 Damage", "Speed " .. sword[2] } }
end
-- Goggles the data says need no level, which the game's tooltip says need 36.
local alliance = ns.Market:HouseListings("us-rppvp-alliance")
for id = 820, 824 do
	alliance[id] = { 1000, 1000, 1000, 1, 1 }
	Stub.itemInfo[id] = { 2, 18, 2 }
end
Stub.itemStats[824] = { ITEM_MOD_STAMINA_SHORT = 20 }
Stub.itemLines[824] = { { "Requires Level 36" } }
eq(Keys((List({ search = "goggles" }))), "", "the level the tooltip asks, not the data's 0: none at 19")
local goggles = Find((List({ search = "goggles", cap = 40 })), 824)
eq(goggles and goggles.req, 36, "at 40 they are there, needing 36")

local swords = List({ search = "blade" })
local paced = {}
for index, entry in ipairs(swords) do paced[index] = ("%s %s %.2f"):format(entry.key, tostring(entry.pace), entry.speed) end
eq(table.concat(paced, ", "), "821 nil 2.00, 820 fast 1.50, 822 slow 2.80",
	"the best sword, the fastest and the slowest near the top; the 7 is too far below")
eq(#(List({ search = "blade", bestOnly = false })), 4, "not only the best: all four")

-- Goggles for engineers of 150: shown only to one, unless the professions are not asked.
Stub.itemInfo[825] = { 2, 18, 4 }
Stub.itemStats[825] = { ITEM_MOD_STAMINA_SHORT = 30 }
Stub.itemLines[825] = { { "Requires Engineering (150)" } }
alliance[825] = { 1000, 1000, 1000, 1, 1 }
local function Goggles(filter)
	local entry = Find((List(filter)), 825)
	return entry and "shown" or "hidden"
end
eq(Goggles({ search = "tinted" }), "hidden", "no engineering: the goggles are not for this character")
Stub.professions, Stub.professionName[202], Stub.professionRank[202] = { 202 }, "Engineering", 140
eq(Goggles({ search = "tinted" }), "hidden", "an engineer of 140 is short of 150")
Stub.professionRank[202] = 150
eq(Goggles({ search = "tinted" }), "shown", "an engineer of 150 can wear them")
Stub.professions = {}
eq(Goggles({ search = "tinted", professions = false }), "shown", "with professions not asked, they are shown to anyone")

-- The Shopping list button fills a list, or says why it cannot, rather than doing nothing.
local shopButton
for _, frame in ipairs(Stub.frames) do
	if frame.template == "UIPanelButtonTemplate" and frame.text == "Shopping list" then shopButton = frame end
end
shopButton.scripts.OnClick(shopButton)
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r Tradewinds shopping list: Plain Helm, Plain Mantle, Chain Vest, "
	.. "Bracers of the Bear, Item 814, Stout Ring, Strong Ring, Great Axe",
	"without Auctionator, the button fills Tradewinds' own list with every row shown")
eq(#ns.db.shopping.lists.Tradewinds, 8, "one entry a row")
rawset(_G, "Auctionator", { API = { v1 = {} } })
shopButton.scripts.OnClick(shopButton)
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r this Auctionator is too old to take a shopping list.",
	"an Auctionator too old for the calls says so: its own pages stand aside for Tradewinds'")
Stub.UseAuctionator()
ns.db.options.shoppingList = false
shopButton.scripts.OnClick(shopButton)
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r shopping lists are off under Options in the Crafting tab.",
	"with it switched off, the button says where to switch it on")
ns.db.options.shoppingList = true
rawset(_G, "Auctionator", nil)

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
