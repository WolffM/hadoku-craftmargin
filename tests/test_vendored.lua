-- Sales to a vendor, under plain Lua 5.1: noted from the merchant's buyback list as it
-- grows, once across a /reload, taken back when bought back, then replayed in the Trades
-- view as sales with no cut.
-- Usage: lua tests/test_vendored.lua <addon dir> <fixture dir>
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

local function Load()
	local ns = Stub.LoadAddon(addonDir, dataDir, function(name)
		if name == "Recipes.lua" then
			Tradewinds_Recipes.items[120] = { "Page X", 1, 15, 0 }
		end
	end)
	Stub.Fire("ADDON_LOADED", "Tradewinds")
	Stub.Fire("PLAYER_LOGIN")
	return ns
end

local now = os.time()
local DAY = 86400
local KYTHE = "Player-91-0000000A"
local HOUSE = "Alliance Auction House"
-- Kythe bought ten Page X at 1s each, listed them, and they came back: 30c of deposit lost.
TradewindsDB = {
	holdings = { characters = {
		[KYTHE] = { name = "Kythe", surname = "Fiddlepaw", house = "us-rppvp-alliance", bags = { [120] = 2 } },
	} },
	history = { events = {
		{ t = now - 3 * DAY, who = KYTHE, kind = "bought", key = 120, name = "Page X", count = 10, price = 1000, from = HOUSE },
		{ t = now - 3 * DAY + 60, who = KYTHE, kind = "listed", key = 120, name = "Page X", count = 10, open = 0, each = 300,
			deposit = 30, hours = 24 },
		{ t = now - 2 * DAY + 60, who = KYTHE, kind = "expired", key = 120, name = "Page X", count = 10, deposit = 30, from = HOUSE },
	} },
}
local ns = Load()
Stub.Fire("PLAYER_ENTERING_WORLD", true, false)
local function Vendored()
	local found = {}
	for _, event in ipairs(ns.db.history.events) do
		if event.kind == "vendored" then
			found[#found + 1] = ("%s x%d %d"):format(tostring(event.key), event.count, event.price)
		end
	end
	return table.concat(found, ", ")
end
local LINK = "|cffffffff|Hitem:120::::::::60:::::::::|h[Page X]|h|r"

-- Noting a sale ---------------------------------------------------------------------------
Stub.buyback = {}
Stub.Fire("MERCHANT_SHOW")
eq(Vendored(), "", "an empty buyback list notes nothing")
Stub.buyback = { { link = LINK, name = "Page X", price = 200, count = 4 } }
Stub.Fire("MERCHANT_UPDATE")
eq(Vendored(), "120 x4 200", "four pages sold for 2s: what is new on the buyback list")
Stub.Fire("BAG_UPDATE_DELAYED")
eq(Vendored(), "120 x4 200", "read again, it is not noted twice")
Stub.buyback[2] = { link = "|cff9d9d9d|Hitem:121::::::::60:::::::::|h[Broken Tooth]|h|r", name = "Broken Tooth", price = 7, count = 1 }
Stub.Fire("MERCHANT_UPDATE")
eq(Vendored(), "120 x4 200", "junk the history has never seen is left out")
Stub.Fire("MERCHANT_CLOSED")

-- A /reload keeps the buyback list, and Tradewinds what it last read of it.
ns = Load()
Stub.Fire("PLAYER_ENTERING_WORLD", false, true)
Stub.buyback = {}
Stub.Fire("MERCHANT_SHOW")
eq(Vendored(), "120 x4 200", "a list not read yet is not taken for everything bought back")
Stub.buyback = { { link = LINK, name = "Page X", price = 200, count = 4 } }
Stub.Fire("MERCHANT_UPDATE")
eq(Vendored(), "120 x4 200", "after a /reload what was noted is not noted again")
Stub.buyback[2] = { link = LINK, name = "Page X", price = 100, count = 2 }
Stub.Fire("MERCHANT_UPDATE")
eq(Vendored(), "120 x4 200, 120 x2 100", "two more sold")
table.remove(Stub.buyback, 2)
Stub.Fire("MERCHANT_UPDATE")
eq(Vendored(), "120 x4 200", "and bought back: no longer a sale")
Stub.Fire("MERCHANT_CLOSED")

-- A new login empties the buyback list: the same four pages sold again are a new sale.
Stub.Fire("PLAYER_ENTERING_WORLD", true, false)
Stub.buyback = { { link = LINK, name = "Page X", price = 200, count = 4 } }
Stub.Fire("MERCHANT_SHOW")
eq(Vendored(), "120 x4 200, 120 x4 200", "after a logout the same sale is a new one")
Stub.Fire("MERCHANT_CLOSED")

-- The Trades view --------------------------------------------------------------------------
-- The first four: 2s with no cut, less the 30c deposit lost before, less 4 x 1s = -2s 30c.
-- The next four: 2s less 4s = -2s. The two left are held.
local events = ns.db.history.events
events[#events - 1].t, events[#events].t = now - DAY, now - 60
local sales = {}
for _, row in ipairs(ns.Trades:List({ days = 0, search = "" })) do
	sales[#sales + 1] = ("%s %s %d got %d lost %d cost %d profit %d"):format(row.statusLabel, row.status, row.units, row.got or 0,
		row.lost or 0, row.cost or 0, row.profit or 0)
end
table.sort(sales)
eq(table.concat(sales, " / "), "Holding holding 2 got 0 lost 0 cost 200 profit 0 / "
	.. "Vendored sold 4 got 200 lost 0 cost 400 profit -200 / Vendored sold 4 got 200 lost 30 cost 400 profit -230",
	"each sale to a vendor is a sale with no cut, set against what the pages cost")

-- Every event: a sale to a vendor adds to what was sold.
local list, summary = ns.History:List({ days = 0, ownOnly = false, search = "", listings = true, sales = true,
	purchases = true, returns = true, crafts = true, mail = true })
local vendored = 0
for _, entry in ipairs(list) do
	if entry.kind == "vendored" then vendored = vendored + entry.gain end
end
eq(vendored .. " " .. summary.sold .. " " .. summary.gain, "400 400 -630", "sold 4s, less 10s bought and 30c lost")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
