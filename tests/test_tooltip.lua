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
eq(Lines(Tooltip:ItemLines(103)), "Tradewinds: usually 0g 4s 50c / Tradewinds: spiked this month 2 days, 1 of 2 gone the next day / Tradewinds: you craft it for 0g 1s 0c",
	"Oil O's tooltip: its usual price, and what Kythe pays to make one")
eq(Lines(Tooltip:ItemLines(103, true)), "Tradewinds: you craft it for 0g 1s 0c", "in Tradewinds' own window, only the craft")
eq(Lines(Tooltip:ItemLines(100)), "Tradewinds: usually 0g 2s 50c / Tradewinds: spiked this month 1 day", "Herb A is nobody's to craft")
eq(Lines(Tooltip:ItemLines(108)), "Tradewinds: usually 0g 0s 40c / Tradewinds: spiked this month 4 days, 3 of 3 gone the next day",
	"Cloth C's spikes never last")
eq(Lines(Tooltip:ItemLines(107)), "Tradewinds: usually 0g 3s 0c / Tradewinds: spiked this month 1 day, 1 of 1 gone the next day",
	"Mystery M's one spike")
eq(Lines(Tooltip:ItemLines(106)), "", "reagent 106 has none of it")

GameTooltip:SetOwner(UIParent)
GameTooltip:SetItemByID(103)
eq(table.concat(Stub.tooltip, " / "),
	"Tradewinds: usually 0g 4s 50c / Tradewinds: spiked this month 2 days, 1 of 2 gone the next day / Tradewinds: you craft it for 0g 1s 0c",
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

------------------------------------------------------------------------
-- The Buy Now dialog
------------------------------------------------------------------------
eq(Lines(Tooltip:BuyWarnings(103, 30, 4850)),
	"You craft Oil O for 0g 1s 0c each. Buying 30 costs 14g 25s 0c more than making them. / "
		.. "It usually goes for 0g 4s 50c in the Alliance auction house: this is 10 times that.",
	"30 Oil O at 48s 50c each: far above both")
eq(Lines(Tooltip:BuyWarnings(103, 5, 105)), "", "5% over the craft and below the usual price says nothing")
eq(Lines(Tooltip:BuyWarnings(103, 5, 110)), "You craft Oil O for 0g 1s 0c each. Buying 5 costs 0g 0s 50c more than making them.",
	"10% over the craft is worth a word")
eq(Lines(Tooltip:BuyWarnings(100, 4, 600)), "It usually goes for 0g 2s 50c in the Alliance auction house: this is 2.4 times that.",
	"Herb A at more than twice its usual price")
eq(Lines(Tooltip:BuyWarnings(100, 4, 499)), "", "and under twice it is fine, spike or none")
eq(Lines(Tooltip:BuyWarnings(103, 5, 105)), "", "Oil O's spikes do last, some of the time")
eq(Lines(Tooltip:BuyWarnings(108, 9, 60)), "Its price spiked on 4 days this month and was back down the next day every time (3 of 3). "
	.. "Buy it to use, not to sell into a spike: a price that never lasts is one somebody props up.",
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

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
