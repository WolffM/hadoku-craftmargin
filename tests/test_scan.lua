-- Tradewinds' own full scan of the auction house, under plain Lua 5.1: asking the server,
-- reading every auction in batches, waiting on items the client has not loaded, valuing
-- each item as the hourly scans do, and what goes into the house's rows.
-- Usage: lua tests/test_scan.lua <addon dir> <fixture dir>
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

local ALLIANCE = "us-rppvp-alliance"
local ns = Stub.LoadAddon(addonDir, dataDir)
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Market, Scan = ns.Market, ns.Scan

local function Printed()
	return Stub.printed[#Stub.printed]
end
local function Row(itemID)
	local row = Market:HousePrices(ALLIANCE)[itemID]
	return row and table.concat({ row[1] or "", row[2] or "", row[3] or "", row[4] or "" }, " ")
end
-- Moves the clock on by `seconds` for what runs inside `run`.
local function Later(seconds, run)
	local now = os.time
	rawset(_G, "time", function() return now() + seconds end)
	run()
	rawset(_G, "time", now)
end

SlashCmdList.TRADEWINDS("scan")
eq(Printed(), "|cffffd100Tradewinds|r a full scan needs the auction house open.", "/tw scan away from the auction house")

-- The game's auction house loads when it is first opened.
AuctionHouseFrame = { BuyDialog = Stub.NewWidget("Frame") }
function AuctionHouseFrame:StartCommoditiesPurchase() end
Stub.Fire("ADDON_LOADED", "Blizzard_AuctionHouseUI")
Stub.npcFaction = "Alliance"
Stub.Fire("AUCTION_HOUSE_SHOW")
local button = TradewindsFullScanButton
eq(button and button:IsShown(), true, "a Full scan button by the auction house")
eq(button:GetText() .. " " .. tostring(button:IsEnabled()), "Full scan true", "ready to click")

-- The house as the server sends it, from index 0. The Alliance rows of the fixture: 100,
-- 3371, 102, 103, 104, 105, 107, 108, 555.
Stub.replicate = {
	{ 100, 10, 2000 }, { 100, 5, 1500 }, { 100, 5, 500 }, -- 200 x10, 300 x5, 100 x5
	{ 103, 1, 0 }, { 103, 4, 2000 }, -- a bid with no buyout; 500 x4
	{ 104, 1, 9000, 501 }, -- Elixir E "of the Boar": a variant, not the item
	{ 108, 2, 60, loaded = false }, -- not loaded yet: 30 x2 once it is
	{ 555, 1, 7000, loaded = false }, { 555, 1, 7000 }, -- one of two never loads
	{ 777, 3, 30 }, -- an item the price file does not have: 10 x3
	{ 2934, 2, 1115 }, { 2934, 1, 560 }, -- 557.5 x2 rounds down to 557; 560
}
for _ = 1, 1100 do
	table.insert(Stub.replicate, { 3371, 1, 12 }) -- 1,100 Empty Vials, one at a time: three batches
end

-- A scan of thirteen hours ago, past the twelve the updater can still place.
ns.db.unitScans = { ALLIANCE .. " " .. (time() - 13 * 3600) .. " 100:1" }
button.scripts.OnClick(button)
eq(Stub.replicateAsked, 1, "the click asks the server for every auction")
eq(button:GetText() .. " " .. tostring(button:IsEnabled()), "Scanning... false", "and the button says so")
SlashCmdList.TRADEWINDS("scan")
eq(Printed(), "|cffffd100Tradewinds|r a full scan is under way.", "a second ask waits for the first")
eq(Stub.replicateAsked, 1, "and asks the server nothing")

Stub.Fire("REPLICATE_ITEM_LIST_UPDATE")
eq(button:GetText(), "Reading...", "the server answered")
Stub.RunTimers()
eq(ns.db.live[ALLIANCE], nil, "500 auctions a frame: 1,112 take three")
Stub.RunTimers()
Stub.RunTimers()
eq(ns.db.live[ALLIANCE], nil, "read, it waits for the items the client had not loaded")
Stub.replicate[7].loaded = nil
Stub.Fire("ITEM_DATA_LOAD_RESULT", 108, true)
eq(ns.db.live[ALLIANCE], nil, "Cloth C loaded; item 555 still not")
Stub.RunTimers()
eq(ns.db.live[ALLIANCE], nil, "the wait is 20 seconds")
Later(21, Stub.RunTimers)
eq(Printed(), "|cffffd100Tradewinds|r full scan of 1112 auctions: 6 items priced, 4 gone, 1 not loaded, left as they were.",
	"what the scan did: 100, 103, 108, 777 and 3371 priced; 102, 104, 105 and 107 none listed; 555 unloaded")

-- Herb A: 20 units, cheapest first 100 x5, 200 x10, 300 x5. The cheapest 15% is 3 units,
-- all at 100: market value 100, lowest 100; the 10th of 20 units is in the 200s: median 200.
eq(Row(100), "100 100 200 20", "Herb A: market value, lowest, median and units of the scan")
eq(Market:HousePrices(ALLIANCE)[100][5], 30, "sold per day stays the price file's")
-- Oil O: the bid has no buyout; 4 at 500.
eq(Row(103), "500 500 500 4", "an auction with no buyout cannot be bought out: left out")
eq(Row(108), "30 30 30 2", "Cloth C, once loaded: a stack's buyout over its units")
eq(Row(777), "10 10 10 3", "an item the price file did not have gets a row")
-- 3 units: the cheapest 15% is 1, at 557; the 2nd of 3 is in the stack too.
eq(Row(2934), "557 557 557 3", "a stack's unit price is rounded down, as Umbral Market's are")
eq(Row(3371), "12 12 12 1100", "1,100 Empty Vials over three batches")
eq(Row(104), nil, "Elixir E had only a variant listed: none of the item itself")
eq(Row(102), nil, "an item the scan found none of is gone from the rows")
eq(ns.db.live[ALLIANCE]["104-501"], nil, "variants are left out")
eq(Row(555), "6000 5900 6100 2", "an item with an auction that never loaded keeps the price file's row")
eq(ns.db.live[ALLIANCE][555], nil, "and nothing is noted for it")
eq(ns.UI.PricesAge(Tradewinds_Prices.houses[ALLIANCE]):match(" · %d+ seen"), " · 10 seen",
	"the status line counts the prices the scan saw, none listed included")
-- Every item's units are kept for the updater, by item: what had no buyout left out, a
-- variant counted with its item, and what never loaded counted too, as its id and units
-- are known without it. 100: 10 + 5 + 5; 103: 4 (the bid left out); 104: 1, the Boar;
-- 108: 2; 555: 1 + 1; 777: 3; 2934: 2 + 1; 3371: 1,100 vials.
eq(#ns.db.unitScans, 1, "the scan's units are kept, and one older than 12 hours let go")
local house, when, list = ns.db.unitScans[1]:match("^(%S+) (%d+) (.*)$")
local units = {}
for item, count in list:gmatch("(%d+):(%d+)") do units[#units + 1] = item .. "=" .. count end
table.sort(units)
eq(house .. " " .. table.concat(units, " "), ALLIANCE .. " 100=20 103=4 104=1 108=2 2934=3 3371=1100 555=2 777=3",
	"as units per item, for the updater to count what left")
eq(tonumber(when) <= ns.db.fullScans[ALLIANCE], true, "taken when the server answered")
local scannedAt = ns.db.fullScans[ALLIANCE]
eq(ns.UI.PricesAge(Tradewinds_Prices.houses[ALLIANCE]):match("^Prices ([^(]*) %("), date("%H:%M", scannedAt) .. " full scan",
	"and its prices are from the full scan, newer than the price file's")
eq(ns.UI.PricesAge(Tradewinds_Prices.houses["us-rppvp-neutral"]):find("full scan", 1, true), nil, "of that house only")

-- The server answers one full scan in 15 minutes.
eq(button:GetText() .. " " .. tostring(button:IsEnabled()), "Full scan 15m false", "the button counts down")
SlashCmdList.TRADEWINDS("scan")
eq(Printed(), "|cffffd100Tradewinds|r the server allows one full scan in 15 minutes: the next in 15 min.",
	"/tw scan says when the next can be")
eq(Stub.replicateAsked, 1, "and asks nothing")
Later(14 * 60 + 1, function()
	Stub.RunTimers()
	eq(button:GetText(), "Full scan 1m", "with a minute to go")
end)
Later(15 * 60, function()
	Stub.RunTimers()
	eq(button:GetText() .. " " .. tostring(button:IsEnabled()), "Full scan true", "and ready again after 15")
end)

-- Auctionator's full scan takes the server's 15 minutes as well.
ns.db.fullScanAt = nil
rawset(_G, "Auctionator", { SavedState = { TimeOfLastReplicateScan = os.time() - 60 } })
Stub.Fire("AUCTION_HOUSE_SHOW")
eq(button:GetText(), "Full scan 14m", "a full scan by Auctionator a minute ago")
ns.db.fullScans[ALLIANCE] = nil
Stub.Fire("AUCTION_HOUSE_CLOSED")
eq(ns.db.fullScans[ALLIANCE], nil, "asked before the auction house opened, it may be of another house")
Stub.Fire("AUCTION_HOUSE_SHOW")
Auctionator.SavedState.TimeOfLastReplicateScan = os.time()
Stub.Fire("AUCTION_HOUSE_CLOSED")
eq(ns.db.fullScans[ALLIANCE], os.time(), "asked while it was open, its prices are of this house")
ns.db.fullScans[ALLIANCE] = scannedAt
Stub.Fire("AUCTION_HOUSE_SHOW")
rawset(_G, "Auctionator", nil)

-- A run cut short changes nothing.
Stub.Fire("AUCTION_HOUSE_SHOW")
local before = Row(100)
button.scripts.OnClick(button)
Stub.Fire("AUCTION_HOUSE_CLOSED")
eq(Printed(), "|cffffd100Tradewinds|r full scan stopped: the auction house closed before it was read.",
	"closing the auction house stops the scan")
eq(button:IsShown(), false, "and the button goes with it")
Stub.Fire("REPLICATE_ITEM_LIST_UPDATE")
Stub.RunTimers()
eq(Row(100), before, "an answer after that is not read")

ns.db.fullScanAt = nil
Stub.Fire("AUCTION_HOUSE_SHOW")
button.scripts.OnClick(button)
Stub.RunTimers()
eq(button:GetText(), "Scanning...", "waiting on the server")
Later(121, Stub.RunTimers)
eq(Printed(), "|cffffd100Tradewinds|r full scan stopped: the server sent nothing.", "two minutes without an answer")
eq(button:GetText() .. " " .. tostring(button:IsEnabled()), "Full scan 13m false",
	"the ask still counts against the 15 minutes, two of them gone")
Stub.Fire("AUCTION_HOUSE_CLOSED")

-- After a /reload, what the scan saw still prices every tab, none listed included.
ns = Stub.LoadAddon(addonDir, dataDir)
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
Market = ns.Market
eq(Row(100), "100 100 200 20", "the scan's prices outlast a /reload")
eq(Row(102), nil, "and so does none listed")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
