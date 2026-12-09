-- What Tradewinds knows about an item, shown where the game shows the item: its usual
-- price and what the account's characters would pay to craft it, in its tooltip, and a
-- warning beside the auction house's Buy Now dialog when a stack costs far more than either.
-- Auction prices come from hourly scans, and a buyout and relist at many times the usual
-- price can happen between two of them: the price in the dialog is the live one.
local _, ns = ...
local Market, W = ns.Market, ns.Widgets

local Tooltip = {}
ns.Tooltip = Tooltip

-- Buying is worth a warning at this many percent over what crafting costs, so that a few
-- copper of difference, which time at the profession window may well be worth, says nothing.
local OVER_CRAFT_PERCENT = 10
-- And at this many times the usual price.
local OVER_USUAL = 2

-- How often an item spiked this month in the character's own faction's house, as
-- Market:HouseSpikes has it, or nil.
local function Spikes(itemID)
	local spikes = ns.home and Market:HouseSpikes(ns.HouseKey(ns.home.faction))
	return spikes and spikes[itemID]
end

-- Whether an item's spikes never last: two or more had a day after them, and every one was
-- gone by it. That is a price somebody props up by buying out the cheap units and listing
-- them dear, not one buyers pay: the Green Hills of Stranglethorn pages, in December 2026,
-- fell back the next day on 31 of their 33 spike days, one page at a time. One spike gone
-- the next day says little: 953 of the Alliance house's 4241 items had that, against 273
-- with two or more.
local NEVER_LASTS_AFTER = 2
local function NeverLasts(spike)
	return spike ~= nil and (spike[5] or 0) >= NEVER_LASTS_AFTER and spike[6] == spike[5]
end

-- What an item usually goes for in the character's own faction's house, and that house's name.
local function Usual(itemID)
	if not ns.home then
		return nil
	end
	return Market:UsualIn(ns.HouseKey(ns.home.faction), itemID), ns.FACTION_LABEL[ns.home.faction]
end

-- "You", or the name of another character who knows the recipe.
local function Crafter(who)
	return who[1] == UnitName("player") and "You" or who[1]
end

local function Times(ratio)
	return ratio < 10 and ("%.1f"):format(ratio) or ("%d"):format(ratio)
end

------------------------------------------------------------------------
-- Item tooltips
------------------------------------------------------------------------
-- Lines for an item: its usual price, unless Tradewinds' own window shows the tooltip, and
-- what crafting it costs; or nothing to add.
function Tooltip:ItemLines(itemID, inWindow)
	local lines = {}
	local usual = not inWindow and Usual(itemID)
	if usual then
		lines[#lines + 1] = { "Tradewinds: usually", W.Money(usual) }
	end
	local spike = not inWindow and Spikes(itemID)
	if spike then
		local days = spike[2] == 1 and "1 day" or ("%d days"):format(spike[2])
		local text = (spike[5] or 0) > 0 and ("%s, %d of %d gone the next day"):format(days, spike[6], spike[5]) or days
		lines[#lines + 1] = { "Tradewinds: spiked this month", NeverLasts(spike) and RED_FONT_COLOR:WrapTextInColorCode(text) or text }
	end
	local offer = Market:CraftOffer(itemID)
	if offer then
		local crafter = Crafter(offer.who)
		lines[#lines + 1] = {
			("Tradewinds: %s craft%s it for"):format(crafter == "You" and "you" or crafter, crafter == "You" and "" or "s"),
			GREEN_FONT_COLOR:WrapTextInColorCode(W.Money(offer.each)),
		}
	end
	return lines
end

local function AddItemLines(tooltip, data)
	if not ns.db or not ns.db.options.itemTooltip or (tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip) then
		return
	end
	local itemID = data and data.id
	if not itemID or (issecretvalue and issecretvalue(itemID)) then
		return
	end
	for _, line in ipairs(Tooltip:ItemLines(itemID, ns.UI.inWindow)) do
		tooltip:AddDoubleLine(NORMAL_FONT_COLOR:WrapTextInColorCode(line[1]), HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(line[2]))
	end
end

------------------------------------------------------------------------
-- The Buy Now dialog
------------------------------------------------------------------------
-- What is wrong with buying `quantity` of an item at `unitPrice` each, one line per reason,
-- or none.
function Tooltip:BuyWarnings(itemID, quantity, unitPrice)
	local lines = {}
	if not unitPrice or unitPrice <= 0 then
		return lines
	end
	local offer = Market:CraftOffer(itemID)
	if offer and unitPrice * 100 >= offer.each * (100 + OVER_CRAFT_PERCENT) then
		local crafter = Crafter(offer.who)
		lines[#lines + 1] = ("%s craft%s %s for %s each. Buying %d costs %s more than making them."):format(
			crafter, crafter == "You" and "" or "s", Market:ItemName(itemID), W.Money(offer.each), quantity,
			W.Money((unitPrice - offer.each) * quantity))
	end
	local usual, house = Usual(itemID)
	if usual and usual > 0 and unitPrice >= usual * OVER_USUAL then
		lines[#lines + 1] = ("It usually goes for %s in the %s auction house: this is %s times that."):format(
			W.Money(usual), house, Times(unitPrice / usual))
	end
	-- Bought under its usual price, it is a bargain whatever its spikes do.
	local spike = Spikes(itemID)
	if NeverLasts(spike) and (not usual or unitPrice >= usual) then
		lines[#lines + 1] = ("Its price spiked on %s this month and was back down the next day every time (%d of %d). "
			.. "Buy it to use, not to sell into a spike: a price that never lasts is one somebody props up."):format(
			spike[2] == 1 and "1 day" or ("%d days"):format(spike[2]), spike[6], spike[5])
	end
	return lines
end

-- A tooltip of Tradewinds' own, so that the game's own tooltips cannot take it over.
local warning

local function WarnBeforeBuying(dialog, itemID, quantity, unitPrice)
	warning:Hide()
	if not ns.db.options.buyWarning then
		return
	end
	local lines = Tooltip:BuyWarnings(itemID, quantity, unitPrice)
	if #lines == 0 then
		return
	end
	warning:SetOwner(dialog, "ANCHOR_NONE")
	warning:ClearAllPoints()
	warning:SetPoint("BOTTOM", dialog, "TOP", 0, 6)
	GameTooltip_SetTitle(warning, "Tradewinds")
	for _, line in ipairs(lines) do
		GameTooltip_AddErrorLine(warning, line, true)
	end
	warning:Show()
end

-- The auction house is an addon of the game's own, loaded the first time it is opened.
-- Watching after its Buy Now dialog changes nothing in it: the purchase stays the game's.
local function WatchAuctionHouse()
	if warning or not AuctionHouseFrame then
		return
	end
	warning = CreateFrame("GameTooltip", "TradewindsBuyWarning", UIParent, "GameTooltipTemplate")
	hooksecurefunc(AuctionHouseFrame, "StartCommoditiesPurchase", function(frame, itemID, quantity, unitPrice)
		WarnBeforeBuying(frame.BuyDialog, itemID, quantity, unitPrice)
	end)
	AuctionHouseFrame.BuyDialog:HookScript("OnHide", function()
		warning:Hide()
	end)
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("ADDON_LOADED")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:SetScript("OnEvent", function(_, event, name)
	if event == "PLAYER_LOGIN" then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddItemLines)
		WatchAuctionHouse()
	elseif name == "Blizzard_AuctionHouseUI" then
		WatchAuctionHouse()
	end
end)
