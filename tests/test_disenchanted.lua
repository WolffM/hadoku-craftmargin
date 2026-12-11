-- Disenchants in the history, under plain Lua 5.1: noted as they are cast, with what the
-- loot window held after, then replayed in the Trades view: what the gear cost goes on
-- what it gave.
-- Usage: lua tests/test_disenchanted.lua <addon dir> <fixture dir>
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

-- 700 Chain Vest, uncommon armor of level 38, with a suffix 501; 701 Iron Sword, the same
-- as a weapon; 710 Linen, not gear. Vision Dust and Greater Mystic Essence are what they give.
local ns = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		local items = Tradewinds_Recipes.items
		items[700] = { "Chain Vest", 2, 4, 3, 38 }
		items[701] = { "Iron Sword", 2, 2, 7, 38 }
		items[710] = { "Linen", 1, 7, 5 }
		items[11137] = { "Vision Dust", 1, 7, 12 }
		items[11135] = { "Greater Mystic Essence", 2, 7, 12 }
		Tradewinds_Recipes.suffixes[501] = "of the Bear"
	end
end)
-- Vision Dust 1000 and the essence 2000 at home; the essence usually 2000 as well.
local house = Tradewinds_Prices.houses["us-rppvp-alliance"]
house.data = "11137:1000:1000:1000:500:90;11135:2000:2000:2000:50:9"
house.usual = "11135:2000:14:0"

local now = os.time()
local KYTHE, TIPTOE = "Player-91-0000000A", "Player-91-0000000B"
local HOUSE, BLACKWATER = "Alliance Auction House", "Blackwater Auction House"
-- Tiptoe bought the vest at Blackwater for 30s and mailed it on for 30c; Kythe bought the
-- sword at home for 20s. Tiptoe keeps the essence the vest will give.
TradewindsDB = {
	holdings = { characters = {
		[TIPTOE] = { name = "Tiptoe", surname = "Battlehammer", house = "us-rppvp-alliance", bags = { [11135] = 1 } },
	} },
	history = { events = {
		{ t = now - 3 * 86400, who = TIPTOE, kind = "bought", key = "700-501", name = "Chain Vest of the Bear", count = 1,
			price = 3000, from = BLACKWATER },
		{ t = now - 3 * 86400, who = TIPTOE, kind = "mailed", key = "700-501", name = "Chain Vest of the Bear", count = 1,
			postage = 30, to = "Kythe" },
		{ t = now - 2 * 86400, who = KYTHE, kind = "bought", key = 701, name = "Iron Sword", count = 1, price = 2000, from = HOUSE },
		-- Linen mailed with 10g, noted before the gold was left out of the postage.
		{ t = now - 2 * 86400, who = KYTHE, kind = "mailed", key = 710, name = "Linen", count = 20, postage = 100030,
			to = "Tiptoe" },
	} },
	postage = 100030,
}
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local events = ns.db.history.events
eq(events[4].postage .. " " .. ns.db.postage, "30 30",
	"postage that counted gold sent along goes back to the smallest noted, and so does the tab's")
table.remove(events, 4)

local function Locked(slot)
	slot.isLocked = true
	return slot
end

-- Noting disenchants ----------------------------------------------------------------------
-- The vest is locked as the cast begins; so is a stack of linen, which is not gear.
Stub.containers[0] = { Locked(Stub.Slot(710, 20)), Locked(Stub.Slot(700, 1, false, 501)), Stub.Slot(701, 1) }
Stub.Fire("UNIT_SPELLCAST_START", "player", "Cast-1", 13262)
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 13262)
eq(#events, 4, "a disenchant is noted as it is cast")
local vest = events[4]
eq(vest.kind .. " " .. vest.key .. " " .. vest.name .. " " .. vest.count .. " " .. vest.who,
	"disenchanted 700-501 Item 700 1 " .. KYTHE, "on the gear locked in the bags, its variant kept")
eq(vest.got, nil, "what it gave is not known until the loot window opens")
Stub.loot = { { 11137, 2 }, { 11135, 1 } }
Stub.Fire("LOOT_READY", false)
eq(vest.got and #vest.got, 2, "the loot window says what it gave")
eq(vest.got[1][1] .. " x" .. vest.got[1][2] .. " at " .. vest.got[1][3] .. ", " .. vest.got[2][1] .. " x" .. vest.got[2][2]
	.. " at " .. vest.got[2][3], "11137 x2 at 1000, 11135 x1 at 2000", "each material, with what one was worth then")
Stub.loot = { { 710, 5 } }
Stub.Fire("LOOT_OPENED", false)
eq(vest.got[1][1], 11137, "a later loot window is not taken for it")
eq(#events, 4, "nor noted itself")

-- The sword: locked only after the cast began. Its loot is never seen.
Stub.containers[0] = { Stub.Slot(710, 20), Stub.Slot(701, 1) }
Stub.Fire("UNIT_SPELLCAST_START", "player", "Cast-2", 13262)
Stub.containers[0][2].isLocked = true
Stub.Fire("ITEM_LOCK_CHANGED", 0, 2)
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 13262)
eq(#events, 5, "gear locked during the cast is what it is on")
eq(events[5].key, 701, "the sword")

-- Casts that come to nothing.
Stub.Fire("UNIT_SPELLCAST_START", "player", "Cast-3", 13262)
Stub.Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-3", 13262)
Stub.containers[0] = { Locked(Stub.Slot(710, 20)) }
Stub.Fire("UNIT_SPELLCAST_START", "player", "Cast-4", 13262)
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-4", 13262)
Stub.containers[0] = { Locked(Stub.Slot(701, 1)) }
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "target", "Cast-5", 13262)
eq(#events, 5, "an interrupted cast, one on no gear, and another's are not noted")

-- Two of the dust sold at home for 24s, 1s 20c cut.
events[#events + 1] = { t = now, who = KYTHE, kind = "sold", key = 11137, name = "Vision Dust", count = 2, price = 2400,
	cut = 120, from = HOUSE }

-- The replay ------------------------------------------------------------------------------
-- The vest cost 3030 with postage. What it gave was worth 4000: the dust 2000 of it, the
-- essence 2000. So each carries half the cost, 1515.
local function Row(status, key)
	for _, row in ipairs(ns.Trades:Replay()) do
		if row.status == status and row.key == key then return row end
	end
end
local sold = Row("sold", 11137)
eq(sold.how .. " " .. sold.units .. " " .. sold.cost .. " " .. sold.got .. " " .. sold.profit,
	"disenchanted 2 1515 2280 765", "the dust sold carries its share of the vest's cost")
local held = Row("holding", 11135)
eq(held.how .. " " .. held.units .. " " .. held.cost .. " " .. held.got, "disenchanted 1 1515 1900",
	"the essence still held carries the rest, worth 1900 after the cut")
eq(Row("used", "700-501"), nil, "the vest is not taken as used")
eq(Row("used", 701), nil, "nor the sword, though what it gave was not seen")

local sums = {}
for _, sum in ipairs(ns.Trades:Breakdown({ days = 0, search = "" })) do
	sums[#sums + 1] = sum.name
	if sum.name == "Disenchanting" then
		eq(sum.sales .. " " .. sum.cost .. " " .. sum.got .. " " .. sum.heldCost .. " " .. sum.heldWorth,
			"1 1515 2280 1515 1900", "the breakdown sums disenchanting up")
	end
end
eq(table.concat(sums, ", "), "Crafting, Blackwater flip, Speculation flip, Disenchanting, Own stock", "a fourth way of trading, then own stock")

-- Gear of the character's own: what it gave has no cost either.
events[#events + 1] = { t = now + 1, who = KYTHE, kind = "disenchanted", key = 701, name = "Iron Sword", count = 1,
	got = { { 11137, 3, 1000 } } }
events[#events + 1] = { t = now + 2, who = KYTHE, kind = "sold", key = 11137, name = "Vision Dust", count = 3, price = 3000,
	cut = 150, from = HOUSE }
local stock = nil
for _, row in ipairs(ns.Trades:Replay()) do
	if row.status == "sold" and row.key == 11137 and row.t == now + 2 then stock = row end
end
eq(stock and stock.how, "stock", "dust from gear of unknown cost is own stock")

-- The events view -------------------------------------------------------------------------
local filter = { days = 0, ownOnly = false, listings = true, sales = true, purchases = true, returns = true,
	crafts = true, mail = true, disenchants = true, search = "" }
local entries, summary = ns.History:List(filter)
local shown = 0
for _, entry in ipairs(entries) do
	if entry.kind == "disenchanted" then
		shown = shown + 1
		eq(entry.gain, nil, "a disenchant changes no gold")
	end
end
eq(shown, 3, "the events view lists disenchants")
filter.disenchants = false
local hidden = 0
for _, entry in ipairs((ns.History:List(filter))) do
	if entry.kind == "disenchanted" then hidden = hidden + 1 end
end
eq(hidden, 0, "unless asked not to")
eq(summary.gain, 2400 - 120 + 3000 - 150 - 3000 - 2000 - 30, "the sums count only gold that moved")

-- A disenchant where the game locks nothing, cast under another number of the same name: the
-- sword is known only once it has left the bags, after the loot window has opened.
Stub.spellNames[99999] = "Disenchant"
local before = #events
Stub.containers[0] = { Stub.Slot(701, 1), Stub.Slot(710, 20) }
Stub.Fire("UNIT_SPELLCAST_START", "player", "Cast-6", 99999)
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-6", 99999)
eq(#events, before, "nothing locked and the sword still in the bags: not noted yet")
Stub.loot = { { 11137, 3 } }
Stub.Fire("LOOT_READY", false)
eq(#events, before, "the loot window opens while the sword is still there")
Stub.containers[0] = { Stub.Slot(710, 20) }
Stub.Fire("BAG_UPDATE_DELAYED")
local sword = events[#events]
eq(#events .. " " .. sword.kind .. " " .. sword.key .. " " .. (sword.got and sword.got[1][1] .. " x" .. sword.got[1][2] or "none"),
	(before + 1) .. " disenchanted 701 11137 x3", "once it has gone it is noted, with the loot read before")
Stub.Fire("BAG_UPDATE_DELAYED")
eq(#events, before + 1, "and only once")
local trace = ns.db.disenchantTrace
eq(trace and trace[#trace]:match("noted .*$"), "noted Item 701 with its loot", "the trace says what happened")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
