-- Item tooltips and the auction house's Buy Now dialog, under plain Lua 5.1: which
-- recipes the account's characters are known to know, what an item costs them to craft,
-- and the warning before buying far above that or above the usual price.
-- Usage: lua tests/test_tooltip.lua <addon dir> <fixture dir>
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

local ns = Stub.LoadAddon(addonDir, dataDir)
-- Oil O usually goes for 4s 50c in the Alliance house, Herb A for 2s 50c, Cloth C for 40c.
Tradewinds_Prices.houses["us-rppvp-alliance"].usual = "103:450:14:0;100:250:14:0;108:40:14:0"
-- The Alliance house was scanned 40 minutes ago.
local SCANNED = os.time() - 40 * 60
Tradewinds_Prices.houses["us-rppvp-alliance"].ts = SCANNED
-- Cloth C spiked on four days this month, and three had a day after them: all three were
-- gone by it, as with a page of Green Hills of Stranglethorn. Oil O spiked on two, and one
-- of them lasted. Mystery M spiked once and was gone the next day: one says little. The
-- first is what an older updater wrote: no days after.
Tradewinds_Prices.houses["us-rppvp-alliance"].spikes = "100:900:1:800:800;108:3000:4:200:400:3:3;103:1200:2:2000:2500:2:1;"
	.. "107:80:1:900:900:1:1"
Tradewinds_Prices.houses["us-rppvp-alliance"].usual = Tradewinds_Prices.houses["us-rppvp-alliance"].usual .. ";107:300:14:0"

-- Kythe is played. Tiptoe once crafted Oil O, which makes two from one Herb A (2s): 1s each.
local KYTHE, TIPTOE = "Player-91-0000000A", "Player-91-0000000B"
TradewindsDB = {
	holdings = { characters = { [TIPTOE] = { name = "Tiptoe" } } },
	history = { events = {
		{ t = 1000, last = 1000, who = TIPTOE, kind = "crafted", key = 103, name = "Oil O", count = 2, crafts = 1, spell = 9002 },
	} },
}
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Market, Tooltip, options = ns.Market, ns.Tooltip, ns.db.options

local function Lines(lines)
	local texts = {}
	for index, line in ipairs(lines) do
		texts[index] = type(line) == "table" and table.concat(line, " ") or line
	end
	return table.concat(texts, " / ")
end

------------------------------------------------------------------------
-- Who knows what
------------------------------------------------------------------------
eq(ns.db.known[TIPTOE][9002], true, "a character that crafted a recipe knows it")
eq(table.concat(ns.WhoKnows(9002), ","), "Tiptoe", "and is named as knowing it")
eq(#ns.WhoKnows(9003), 0, "a recipe nobody crafted or was seen to learn is known to nobody")

local offer = Market:CraftOffer(103)
eq(offer.each .. " " .. offer.recipe.name .. " " .. offer.who[1], "100 Oil O Tiptoe", "Oil O costs Tiptoe 1s each to craft")
eq(Market:CraftOffer(104), nil, "nobody knows how to make Elixir E")

-- Kythe opens its profession window, which lists Oil O and Potion P as learned. The list
-- is read once a window: what changes while it stays open waits for the next one.
Stub.known[9002], Stub.known[9001] = true, true
Stub.Fire("TRADE_SKILL_LIST_UPDATE")
eq(ns.db.known[KYTHE][9002] and ns.db.known[KYTHE][9001], true, "the profession window says what Kythe knows")
Stub.known[9004] = true
Stub.Fire("TRADE_SKILL_LIST_UPDATE")
eq(ns.db.known[KYTHE][9004], nil, "the list is read once while the window stays open")
Stub.Fire("TRADE_SKILL_CLOSE")
Stub.Fire("TRADE_SKILL_LIST_UPDATE")
eq(ns.db.known[KYTHE][9004], true, "and again the next time it opens")
Stub.known = {}
eq(table.concat(ns.WhoKnows(9002), ","), "Kythe,Tiptoe", "remembered once the window is closed, the one played first")

Stub.Fire("NEW_RECIPE_LEARNED", 9005)
eq(ns.db.known[KYTHE][9005], true, "a recipe just learned is known")
Stub.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 9006)
eq(ns.db.known[KYTHE][9006], true, "and so is one just crafted")

------------------------------------------------------------------------
-- Item tooltips
------------------------------------------------------------------------
eq(Lines(Tooltip:ItemLines(103)), "Tradewinds: auction 0g 5s 0c  +11% / Tradewinds: you craft it for 0g 1s 0c",
	"Oil O's tooltip: 5s at the scan, 11% over a usual 4s 50c, and what Kythe pays to make one")
eq(Lines(Tooltip:ItemLines(103, true)), "Tradewinds: you craft it for 0g 1s 0c", "in Tradewinds' own window, only the craft")
eq(Lines(Tooltip:ItemLines(100)), "Tradewinds: auction 0g 2s 0c  -20%", "Herb A is below its usual price, and nobody's to craft")
eq(Lines(Tooltip:ItemLines(108)), "Tradewinds: auction 0g 20s 0c  +4900%", "Cloth C, at 20s against a usual 40c")
eq(Lines(Tooltip:ItemLines(106)), "", "reagent 106 is not listed")
local homePrices = ns.Market:HousePrices(ns.HouseKey(ns.home.faction))
local herbNow = homePrices[100]
homePrices[100] = nil
eq(Lines(Tooltip:ItemLines(100)), "", "none listed now: nothing to compare")
homePrices[100] = herbNow

GameTooltip:SetOwner(UIParent)
GameTooltip:SetItemByID(103)
eq(table.concat(Stub.tooltip, " / "),
	"Tradewinds: auction 0g 5s 0c  +11% / Tradewinds: you craft it for 0g 1s 0c",
	"the lines reach the game's item tooltip")
GameTooltip:SetOwner(UIParent)
ns.UI.ShowItemTooltip(UIParent, 103)
eq(table.concat(Stub.tooltip, " / "), "Tradewinds: you craft it for 0g 1s 0c", "and the window's tooltips without the usual price")
options.itemTooltip = false
GameTooltip:SetOwner(UIParent)
GameTooltip:SetItemByID(103)
eq(#Stub.tooltip, 0, "unless switched off")
options.itemTooltip = true

ns.db.known[KYTHE] = nil
eq(Lines(Tooltip:ItemLines(103, true)), "Tradewinds: Tiptoe crafts it for 0g 1s 0c", "another character's recipe is named")
ns.NoteKnownRecipe(9002)

-- At the auction house: what the character sees there is newer than the scan.
Stub.npcFaction = "Alliance"
Stub.Fire("AUCTION_HOUSE_SHOW")
Stub.browseResults = {
	{ itemKey = { itemID = 100, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 300, totalQuantity = 9 },
	{ itemKey = { itemID = 104, itemLevel = 0, itemSuffix = 7, battlePetSpeciesID = 0 }, minPrice = 999, totalQuantity = 1 },
}
Stub.Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(Lines(Tooltip:ItemLines(100)), "Tradewinds: auction 0g 3s 0c  +20%", "a browse: the cheapest Herb A")
eq(ns.db.live["us-rppvp-alliance"][104], nil, "a variant with a suffix is not the item")
-- 40 Oil O listed; the cheapest 15% is 6 units: 4 at 400 and 2 at 600, 467 on average.
Stub.commodityTotal[103] = 40
Stub.commodityResults[103] = { { 4, 400 }, { 10, 600 }, { 26, 900 } }
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 103)
eq(Lines(Tooltip:ItemLines(103)), "Tradewinds: auction 0g 4s 67c  +4% / Tradewinds: you craft it for 0g 1s 0c",
	"a commodity search: the market value of what is listed, as the scans work it out")
Stub.commodityTotal[103], Stub.commodityResults[103] = 400, { { 4, 400 } }
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 103)
eq(Tooltip:Latest(103), 400, "with fewer units loaded than the share, the cheapest stands in")
Stub.Fire("AUCTION_HOUSE_CLOSED")
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 108)
eq(ns.db.live["us-rppvp-alliance"][108], nil, "nothing is noted with the auction house closed")
-- Blackwater's auctioneers belong to no faction: what is seen there is Blackwater's.
Stub.npcFaction = nil
Stub.Fire("AUCTION_HOUSE_SHOW")
Stub.browseResults = { { itemKey = { itemID = 108, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 7, totalQuantity = 2 } }
Stub.Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
Stub.Fire("AUCTION_HOUSE_CLOSED")
eq(ns.db.live["us-rppvp-neutral"][108][2], 7, "Blackwater's price is kept as Blackwater's")
eq(Tooltip:Latest(108), 2000, "and the tooltip, of the character's own house, keeps the scan's")
-- A scan newer than what was seen wins again, and at login what it outdated is forgotten.
local seenHerb = ns.db.live["us-rppvp-alliance"][100]
seenHerb[1] = SCANNED - 60
eq(Tooltip:Latest(100), 200, "a scan after the browse wins")
Stub.Fire("PLAYER_LOGIN")
eq(ns.db.live["us-rppvp-alliance"][100], nil, "and what it outdated is forgotten at login")
eq(ns.db.live["us-rppvp-alliance"][103] ~= nil, true, "what is newer than the scan is kept")
ns.db.live["us-rppvp-alliance"] = nil

------------------------------------------------------------------------
-- The Buy Now dialog
------------------------------------------------------------------------
eq(Lines(Tooltip:BuyWarnings(103, 30, 4850)),
	"You craft Oil O for 0g 1s 0c each: buying 30 costs 14g 25s 0c more. / "
		.. "Usually 0g 4s 50c in Alliance: this is 10x that.",
	"30 Oil O at 48s 50c each: far above both")
eq(Lines(Tooltip:BuyWarnings(103, 5, 105)), "", "5% over the craft and below the usual price says nothing")
eq(Lines(Tooltip:BuyWarnings(103, 5, 110)), "You craft Oil O for 0g 1s 0c each: buying 5 costs 0g 0s 50c more.",
	"10% over the craft is worth a word")
eq(Lines(Tooltip:BuyWarnings(100, 4, 600)), "Usually 0g 2s 50c in Alliance: this is 2.4x that.",
	"Herb A at more than twice its usual price")
eq(Lines(Tooltip:BuyWarnings(100, 4, 499)), "", "and under twice it is fine, spike or none")
eq(Lines(Tooltip:BuyWarnings(103, 5, 105)), "", "Oil O's spikes do last, some of the time")
eq(Lines(Tooltip:BuyWarnings(108, 9, 60)), "Spiked on 4 days this month, back down the next day every time (3 of 3): likely propped up.",
	"9 Cloth C at 1.5 times its usual price: its spikes never last")
eq(Lines(Tooltip:BuyWarnings(108, 9, 40)) ~= "", true, "at its usual price, too")
eq(Lines(Tooltip:BuyWarnings(108, 9, 39)), "", "under it, a bargain")
eq(Lines(Tooltip:BuyWarnings(107, 9, 400)), "", "one spike gone the next day is no warning")

-- The game's auction house loads when it is first opened.
AuctionHouseFrame = { BuyDialog = Stub.NewWidget("Frame") }
function AuctionHouseFrame:StartCommoditiesPurchase(itemID, quantity, unitPrice, totalPrice)
	self.started = { itemID, quantity, unitPrice, totalPrice }
end
Stub.Fire("ADDON_LOADED", "Blizzard_AuctionHouseUI")
local warning = TradewindsBuyWarning

AuctionHouseFrame:StartCommoditiesPurchase(103, 30, 4850, 145500)
eq(table.concat(AuctionHouseFrame.started, " "), "103 30 4850 145500", "the purchase still goes the game's way")
eq(warning:IsShown() and warning.owner == AuctionHouseFrame.BuyDialog, true, "a warning beside the Buy Now dialog")
eq(warning.lines[1], "Tradewinds", "titled")
eq(#warning.lines, 3, "with both reasons")

AuctionHouseFrame.BuyDialog:Hide()
eq(warning:IsShown(), false, "it goes when the dialog does")

AuctionHouseFrame.BuyDialog:Show()
AuctionHouseFrame:StartCommoditiesPurchase(103, 5, 105, 525)
eq(warning:IsShown(), false, "no warning at a fair price")

options.buyWarning = false
AuctionHouseFrame:StartCommoditiesPurchase(103, 30, 4850, 145500)
eq(warning:IsShown(), false, "nor when switched off")
options.buyWarning = true

------------------------------------------------------------------------
-- With Auctionator: its "Auction" line shows Tradewinds' price
------------------------------------------------------------------------
-- After a /reload with Auctionator loaded, as Tradewinds' optional dependency it loads first.
ns = Stub.LoadAddon(addonDir, dataDir, function(file)
	if file == "Prices.lua" then
		Tradewinds_Prices.houses["us-rppvp-alliance"].usual = "103:450:14:0;100:250:14:0;108:40:14:0"
		Tradewinds_Prices.houses["us-rppvp-alliance"].ts = SCANNED
	end
end)
Stub.UseAuctionator(true)
Stub.auctionatorPrices[103], Stub.auctionatorPrices[106] = 300, 77
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local function ItemTooltip(itemID)
	GameTooltip:SetOwner(UIParent)
	GameTooltip:SetItemByID(itemID)
	return table.concat(Stub.tooltip, " / ")
end
eq(ItemTooltip(103), "Auction 0g 5s 0c  +11% / Tradewinds: you craft it for 0g 1s 0c",
	"Auctionator's line shows Tradewinds' price and how far it is from the usual, and there is no second one")
eq(ItemTooltip(106), "Auction Auctionator 77", "what Tradewinds cannot price keeps Auctionator's own")
Stub.auctionatorCount = 20
eq(ItemTooltip(103), "Auction x20 1g 0s 0c  +11% / Tradewinds: you craft it for 0g 1s 0c",
	"with shift, for the stack; the percentage is still per unit")
Stub.auctionatorCount = nil
ns.db.live["us-rppvp-alliance"] = { [103] = { os.time(), 600 } }
eq(ItemTooltip(103):match("^[^/]*"), "Auction 0g 6s 0c  +33% ", "a price seen since the scan is the newer one")
ns.db.live["us-rppvp-alliance"] = nil
Stub.auctionatorTooltips = false
eq(ItemTooltip(103), "Tradewinds: auction 0g 5s 0c  +11% / Tradewinds: you craft it for 0g 1s 0c",
	"with Auctionator's auction line switched off, Tradewinds shows its own")
Stub.auctionatorTooltips = true
ns.db.options.itemTooltip = false
eq(ItemTooltip(103), "Auction Auctionator 300", "and with Tradewinds' tooltips off, Auctionator's line is its own again")
ns.db.options.itemTooltip = true

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
