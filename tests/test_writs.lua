-- The Writs tab, under plain Lua 5.1: what each Craftsman's Writ costs to fill, worked
-- against hand-made numbers, then the page that shows it.
-- Usage: lua tests/test_writs.lua <addon dir> <fixture dir>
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

-- Four writs. 903 asks for a Potion P (Journeyman), 900 an Elixir E (Journeyman), 902 a
-- Cloth C (Expert), 901 twenty Oil O (Artisan): this character has done that one, and
-- nobody lists it.
Stub.npcNames[9200] = "Marcy Baker"
Stub.questsDone[9101] = true
local ns = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		local items = Tradewinds_Recipes.items
		items[900] = { "Craftsman's Writ: Elixir E", 1, 12, 0 }
		items[901] = { "Craftsman's Writ: Oil O", 1, 12, 0 }
		items[902] = { "Craftsman's Writ: Cloth C", 1, 12, 0 }
		items[903] = { "Craftsman's Writ: Potion P", 1, 12, 0 }
	elseif name == "Sources.lua" then
		Tradewinds_Sources.writs = {
			[900] = { item = 104, count = 1, quest = 9100, npc = 9200, place = "Redridge Mountains", tier = "Journeyman" },
			[901] = { item = 103, count = 20, quest = 9101, npc = 9200, place = "Redridge Mountains", tier = "Artisan" },
			[902] = { item = 108, count = 1, quest = 9102, tier = "Expert" },
			[903] = { item = 102, count = 1, quest = 9103, npc = 9200, place = "Redridge Mountains", tier = "Journeyman" },
		}
	end
end)
-- id:market:lowest:median:listed:sold. An Empty Vial (3371) is 4c from a vendor.
Tradewinds_Prices.houses["us-rppvp-alliance"].data = "100:18:17:19:2000:900;102:300:300:300:30:5;103:50:48:52:1300:800;"
	.. "104:39000:38000:40000:150:190;108:40:40:40:3000:500;900:5200:5000:5400:3:1;902:3000:2500:3100:4:1;903:1000:900:1100:2:1"
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Writs, options = ns.Writs, ns.db.options

local function List(filter)
	local found = Writs:List({ tier = filter.tier, notDone = filter.notDone, listed = filter.listed, search = filter.search or "" })
	ns.Market:Sort(found, "perRep", false)
	return found
end
local function Keys(found)
	local keys = {}
	for index, entry in ipairs(found) do keys[index] = entry.writ end
	return table.concat(keys, " ")
end

-- The list ------------------------------------------------------------------------------
-- 903: the writ 9s; a Potion P costs 3s, or 2 Herb A (17c) and a vial (4c) = 38c to make.
--   Total 9s 38c; 938 x 1000 / 175 = 5360 a thousand reputation.
-- 902: the writ 25s; a Cloth C costs 40c, or an Oil O (48c) to make: 40c. Total 25s 40c;
--   2540 x 1000 / 225 = 11288.9.
-- 900: the writ 50s; an Elixir E costs 3g 80s, or 2 Oil O and a vial = 1s to make. Total
--   51s; 5100 x 1000 / 175 = 29142.9.
-- 901: twenty Oil O at 8.5c each to make (a Herb A, 17c, makes two) = 1s 70c; no writ listed.
local all = List({})
eq(Keys(all), "903 902 900 901", "cheapest reputation first; a writ nobody lists last")
local potion, cloth, elixir, oil = all[1], all[2], all[3], all[4]
eq(potion.writPrice .. " " .. potion.itemPrice .. " " .. potion.craft .. " " .. potion.fill .. " " .. potion.total,
	"900 300 38 38 938", "903: writ, item, craft, fill, total")
eq(potion.perRep, 938000 / 175, "903: per thousand reputation")
eq(cloth.fill .. " " .. cloth.total .. " " .. cloth.rep, "40 2540 225", "902: bought beats crafted")
eq(elixir.craft .. " " .. elixir.fill .. " " .. elixir.total, "100 100 5100", "900: crafted beats bought")
eq(oil.fill .. " " .. tostring(oil.total) .. " " .. tostring(oil.done), "170 nil 1", "901: a fill but no writ to buy, and done")
eq(Writs:Cheapest(all), 938 + 2540 + 5100, "the three cheapest not done, for Special Deliveries")

eq(Keys(List({ notDone = true })), "903 902 900", "leaving out what this character has done")
eq(Keys(List({ tier = "Expert" })), "902", "one tier")
eq(Keys(List({ listed = true })), "903 902 900", "only writs on the auction house")
eq(Keys(List({ search = "elixir" })), "900", "search by what the writ asks for")

-- The page ------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("writs")
eq(TradewindsFrame.selectedTab, 6, "/tw writs opens the sixth tab")
local box
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" then box = frame end
end
eq(#box.provider.list, 3, "what this character has done is left out at first")
local cells = {}
for index, cell in ipairs(box.rows[1].cells) do cells[index] = cell.text end
eq(table.concat(cells, " | "), "Potion P | Journeyman | 0g 9s 0c | 2 | 0g 3s 0c | 0g 0s 38c | 0g 0s 38c | 0g 9s 38c | 175 | "
	.. "0g 53s 60c |  | Redridge Mountains", "a row: item, tier, writ, listed, item, craft, fill, total, rep, per 1k, done, place")
local status
for _, frame in ipairs(Stub.frames) do
	if frame.kind == "FontString" and frame.text and frame.text:find("the three cheapest not done", 1, true) then status = frame.text end
end
eq(status ~= nil and status:find("the three cheapest not done: 0g 85s 78c", 1, true) ~= nil, true,
	"the status line says what Special Deliveries costs")
box.rows[1].scripts.OnEnter(box.rows[1])
local tip = table.concat(Stub.tooltip, " / ")
eq(tip:find("It asks for 1 Potion P: 0g 3s 0c each on the auction house, 30 listed.", 1, true) ~= nil, true, "the tooltip: what it asks for")
eq(tip:find("Made by Potion P for 0g 0s 38c each.", 1, true) ~= nil, true, "what making it costs")
eq(tip:find("Turn it in to Marcy Baker in Redridge Mountains.", 1, true) ~= nil, true, "and where it goes")
eq(tip:find("Rewards 175 reputation and up to 1g 0s 0c.", 1, true) ~= nil, true, "and what it pays")

local menu
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowStyle1FilterDropdownTemplate" then menu = frame end
end
for _, element in ipairs(menu:GenerateMenu().elements) do
	if element.text == "Only what this character has not done" then element.setSelected() end
end
eq(tostring(options.writs.notDone) .. " " .. #box.provider.list, "false 4", "showing what was done too")

-- Clicking a row puts the writ and its fill on Auctionator's shopping list ---------------
local function Click(index)
	box.rows[index].scripts.OnClick(box.rows[index], "LeftButton")
end
local function Shopping()
	return table.concat(Stub.shoppingLists.Tradewinds or {}, " / ")
end
Click(1)
eq(Shopping(), "", "without Auctionator, a click puts nothing anywhere")
Stub.UseAuctionator()
local printed = #Stub.printed
Click(1)
-- 903 asks for one Potion P: the item itself, though crafting it would be cheaper.
eq(Shopping(), [["Craftsman's Writ: Potion P";;;;;;;;;;;#;;1 / "Potion P";;;;;;;;;;;#;;1]],
	"the writ and the item it asks for")
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r on Auctionator's Tradewinds shopping list: "
	.. "Craftsman's Writ: Potion P x1, Potion P x1", "and says so in chat")
Click(2)
eq(Shopping(), [["Craftsman's Writ: Potion P";;;;;;;;;;;#;;1 / "Potion P";;;;;;;;;;;#;;1 / ]]
	.. [["Craftsman's Writ: Cloth C";;;;;;;;;;;#;;1 / "Cloth C";;;;;;;;;;;#;;1]], "another row adds to the list")
printed = #Stub.printed
Click(1)
eq(#Stub.printed .. " " .. #Stub.shoppingLists.Tradewinds, printed .. " 4", "the same row again changes nothing, and says nothing")
-- 901 asks for twenty Oil O.
Click(4)
eq(Shopping(), [["Craftsman's Writ: Potion P";;;;;;;;;;;#;;1 / "Potion P";;;;;;;;;;;#;;1 / ]]
	.. [["Craftsman's Writ: Cloth C";;;;;;;;;;;#;;1 / "Cloth C";;;;;;;;;;;#;;1 / ]]
	.. [["Craftsman's Writ: Oil O";;;;;;;;;;;#;;1 / "Oil O";;;;;;;;;;;#;;20]], "with the count it asks for")
-- The Crafting tab's Elixir E takes two Oil O a craft: clicking it gives the Oil O line that count.
local W = ns.Widgets
W.Shop(W.ReagentsToBuy(ns.Market:RecipesMaking(104)[1]))
eq(Stub.shoppingLists.Tradewinds[6], [["Oil O";;;;;;;;;;;#;;2]], "an item already on the list takes the new count")
Stub.shoppingLists.Tradewinds = nil
options.shoppingList = false
Click(1)
eq(Shopping(), "", "switched off under Options, a click puts nothing on the list")
options.shoppingList = true
Stub.modifiedClick = true
Click(1)
Stub.modifiedClick = false
eq(Shopping(), "", "and a shift-click links the item instead")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
