-- Waylaid Crates stocked, under plain Lua 5.1: noted as the crate's spell is cast, with the
-- goods that left the bags, then replayed in the Trades view, where the goods come off the
-- newest lots and later sales are costed with what is left.
-- Usage: lua tests/test_stocked.lua <addon dir> <fixture dir>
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

-- Crate 951 is filled with 2 Bar D, 10 Bar T or 20 Bar H; its use casts spell 7001. Crate
-- 952 is filled with 5 Bar H and casts 7002. Bar T is the Truesilver of December 2026.
local ns = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		local items = Tradewinds_Recipes.items
		items[951] = { "Waylaid Crate: Artisan Ingots", 2, 15, 0 }
		items[952] = { "Waylaid Crate: Expert Ingots", 2, 15, 0 }
		items[110] = { "Bar D", 1, 7, 7 }
		items[111] = { "Bar T", 1, 7, 7 }
		items[112] = { "Bar H", 1, 7, 7 }
	elseif name == "Sources.lua" then
		Tradewinds_Sources.crates = {
			[951] = { tier = "Artisan", gathered = false, fills = { { 110, 2 }, { 111, 10 }, { 112, 20 } } },
			[952] = { tier = "Expert", gathered = false, fills = { { 112, 5 } } },
		}
	end
end)
Stub.itemSpell = { [951] = 7001, [952] = 7002 }

local now = os.time()
local DAY = 86400
local KYTHE = "Player-91-0000000A"
local HOUSE = "Alliance Auction House"
-- Kythe transmuted one Bar T, its reagent worth 12s then, and bought ten at 27s each a day
-- later: the ten are the newest lot.
TradewindsDB = {
	holdings = { characters = {
		[KYTHE] = { name = "Kythe", surname = "Fiddlepaw", house = "us-rppvp-alliance", bags = {} },
	} },
	history = { events = {
		{ t = now - 5 * DAY, last = now - 5 * DAY, who = KYTHE, kind = "crafted", key = 111, name = "Bar T", count = 1, crafts = 1,
			spell = 9999, reagents = { { 113, 1, 1200 } } },
		{ t = now - 4 * DAY, who = KYTHE, kind = "bought", key = 111, name = "Bar T", count = 10, price = 27000, from = HOUSE },
	} },
}
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local events = ns.db.history.events

-- Noting a stocked crate ----------------------------------------------------------------
-- Another spell sent and done notes nothing.
Stub.containers[0] = { Stub.Slot(951, 1), Stub.Slot(111, 11), Stub.Slot(112, 7) }
Stub.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 1234)
Stub.containers[0][2] = Stub.Slot(111, 1)
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 1234)
Stub.Fire("BAG_UPDATE_DELAYED")
eq(#events, 2, "a spell no crate in the bags casts notes nothing")

-- The crate's spell, failed: nothing.
Stub.containers[0] = { Stub.Slot(951, 1), Stub.Slot(111, 11), Stub.Slot(112, 7) }
Stub.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-2", 7001)
Stub.Fire("UNIT_SPELLCAST_FAILED", "player", "Cast-2", 7001)
Stub.containers[0][2] = Stub.Slot(111, 1)
Stub.Fire("BAG_UPDATE_DELAYED")
eq(#events, 2, "a stock that failed notes nothing")

-- Stocked: the crate leaves the bags with ten Bar T before the cast is done, as the game
-- may take them.
Stub.containers[0] = { Stub.Slot(951, 1), Stub.Slot(111, 11), Stub.Slot(112, 7) }
Stub.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-3", 7001)
Stub.containers[0] = { false, Stub.Slot(111, 1), Stub.Slot(112, 7) }
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 7001)
eq(#events, 3, "a stocked crate is noted as it is done")
local stocked = events[3]
eq(stocked.kind .. " " .. stocked.key .. " " .. stocked.count .. " " .. stocked.crate .. " " .. stocked.who,
	"stocked 111 10 951 " .. KYTHE, "with the goods gone from the bags, how many, and the crate")
eq(stocked.name .. " / " .. stocked.crateName, "Bar T / Waylaid Crate: Artisan Ingots", "both by name")
Stub.Fire("BAG_UPDATE_DELAYED")
eq(#events, 3, "and only once")

-- Crate 952, whose goods leave the bags only after the cast is done: noted when they do.
Stub.containers[0] = { Stub.Slot(952, 1), Stub.Slot(112, 7) }
Stub.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-4", 7002)
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-4", 7002)
eq(#events, 3, "not before the goods have left")
Stub.containers[0] = { false, Stub.Slot(112, 2) }
Stub.Fire("BAG_UPDATE_DELAYED")
eq(#events, 4, "noted once the bags change")
eq(events[4].key .. " " .. events[4].count .. " " .. events[4].crate, "112 5 952", "five Bar H into crate 952")

-- Its own History rows: under the crafts option, adding nothing to the sums.
local filter = { days = 0, ownOnly = false, crafts = true, search = "" }
local entries, summary = ns.History:List(filter)
eq(#entries, 3, "the craft and both stocked crates show with the crafts")
eq(summary.gain, 0, "stocking a crate is no change to the gold")
table.remove(events, 4)

-- The Trades view --------------------------------------------------------------------------
-- A Bar T sold at 29s after the crate: 27s 55c after the 5% cut (145c).
events[#events + 1] = { t = now + 60, who = KYTHE, kind = "sold", key = 111, name = "Bar T", count = 1, price = 2900, cut = 145,
	from = HOUSE }
ns.db.options.trades.used = true
local rows = ns.Trades:Replay()
local sold, used = {}, {}
for _, row in ipairs(rows) do
	if row.status == "sold" then sold[#sold + 1] = row end
	if row.status == "used" then used[#used + 1] = row end
end
eq(#used, 1, "the crate's goods are used")
eq(used[1].how .. " " .. used[1].units .. " " .. used[1].cost .. " " .. used[1].crate,
	"flip 10 27000 Waylaid Crate: Artisan Ingots", "off the newest lot: the ten bought at 27s, 2g 70s")
eq(#sold, 1, "one sale")
-- 2755 got against the transmute's 1200: 1555 profit. Oldest first without the crate, it
-- would have been a bought bar at 2700, and a loss of 145.
eq(sold[1].how .. " " .. sold[1].cost .. " " .. sold[1].profit, "crafted 1200 1555",
	"the sale after it is the transmuted bar, not one that went into the crate")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
