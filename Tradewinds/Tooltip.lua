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
------------------------------------------------------------------------
-- Prices seen at the auction house
------------------------------------------------------------------------
-- What the character saw at the auction house itself, newer than the hourly scan until the
-- next one: ns.db.live[house key][item id] = { when, price, lowest, units, median }, which
-- every tab prices with (Market:HousePrices). A commodity search lists the units cheapest
-- first, so its price is the scans' market value (Market.MarketValue), as is a full scan's
-- (Scan.lua). A browse shows only the cheapest of each item, which stands in, as it does for
-- what Auctionator notes: its full scan, its searches and its sell tab.
-- Kept while newer than the house's price file: a week, so that a full scan still beats
-- the days-old prices a release carries.
local LIVE_KEEP = 7 * 86400
-- Auctionator notes the cheapest unit of a search Tradewinds has just valued: that leaves
-- the value as it was.
local SAME_SEARCH = 10
local openHouse -- the key of the house whose auction house window is open
local refreshQueued

-- The key of the house whose auction house window is open, or nil.
function Tooltip:OpenHouse()
	return openHouse
end

-- Prices seen at a house's auction house, item id -> { when, price, lowest, units, median }.
function Tooltip:SeenAll(key, seenItems)
	local live = ns.db.live
	live[key] = live[key] or {}
	for itemID, seen in pairs(seenItems) do
		live[key][itemID] = seen
	end
	Market:SeenAll(key, seenItems)
	if not refreshQueued then
		refreshQueued = true
		C_Timer.After(1, function()
			refreshQueued = false
			ns.UI:Refresh()
		end)
	end
end

local function Seen(itemID, price, lowest, units)
	if openHouse and price and price > 0 then
		Tooltip:SeenAll(openHouse, { [itemID] = { time(), price, lowest or price, units } })
	end
end

-- The market value of a commodity search, its cheapest unit and the units listed.
local function CommodityValue(itemID)
	local total = C_AuctionHouse.GetCommoditySearchResultsQuantity(itemID)
	if not total or total <= 0 then
		return nil
	end
	local lots = {}
	for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
		local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
		if not result then
			break
		end
		lots[index] = { result.unitPrice, result.quantity }
	end
	local lowest = lots[1] and lots[1][1]
	-- Fewer units loaded than the share: only the cheapest is sure.
	return Market.MarketValue(lots, total) or lowest, lowest, total
end

local function SeenBrowse(results)
	for _, result in ipairs(results or {}) do
		local key = result.itemKey
		if key.itemSuffix == 0 and key.battlePetSpeciesID == 0 then
			Seen(key.itemID, result.minPrice, result.minPrice, result.totalQuantity)
		end
	end
end

-- Every price Auctionator keeps passes through its database's SetPrice: the cheapest unit
-- of an item, with the units listed when a scan counted them. Its keys of plain items are
-- the item id; gear (g:) and pets (p:) are left out. Auctionator makes the database at
-- login, so it is watched once the auction house opens.
local watchedDatabase
local function WatchAuctionator()
	local database = Auctionator and Auctionator.Database
	if not database or database == watchedDatabase or type(database.SetPrice) ~= "function" then
		return
	end
	watchedDatabase = database
	hooksecurefunc(database, "SetPrice", function(_, dbKey, price, available)
		local itemID = tonumber(dbKey)
		local seen = itemID and openHouse and ns.db.live[openHouse] and ns.db.live[openHouse][itemID]
		if seen and seen[2] > 0 and time() - seen[1] < SAME_SEARCH then
			seen[3], seen[4] = price, available or seen[4]
			Market:Seen(openHouse, itemID, seen)
		elseif itemID then
			Seen(itemID, price, price, available)
		end
	end)
end

-- When Auctionator last asked for a full scan, or 0.
local function AuctionatorScanAt()
	local saved = Auctionator and Auctionator.SavedState
	return tonumber(saved and saved.TimeOfLastReplicateScan) or 0
end

-- An auctioneer of a faction keeps that faction's house; Blackwater's belong to none. A
-- full scan Auctionator asked for while it was open was of that house: its prices came
-- through SetPrice.
local openedAt
local function OnLiveEvent(event, arg1)
	if event == "AUCTION_HOUSE_SHOW" then
		local faction = (UnitFactionGroup("npc") or ""):lower()
		openHouse, openedAt = ns.HouseKey(ns.FACTION_LABEL[faction] and faction or "neutral"), time()
		WatchAuctionator()
	elseif event == "AUCTION_HOUSE_CLOSED" then
		local theirs = AuctionatorScanAt()
		if openHouse and theirs >= openedAt and theirs > (ns.db.fullScans[openHouse] or 0) then
			ns.db.fullScans[openHouse] = theirs
		end
		openHouse = nil
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		Seen(arg1, CommodityValue(arg1))
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
		SeenBrowse(C_AuctionHouse.GetBrowseResults())
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		SeenBrowse(arg1)
	end
end

-- What was seen before the house's last scan, or a day ago, says nothing new.
local function ForgetOldSeen()
	local now = time()
	for key, items in pairs(ns.db.live) do
		local house = Market:House(key)
		for itemID, seen in pairs(items) do
			if now - seen[1] > LIVE_KEEP or (house and seen[1] <= house.ts) then
				items[itemID] = nil
			end
		end
		if next(items) == nil then
			ns.db.live[key] = nil
		end
	end
end

-- An item's price in the character's own faction's house and when it was true: the market
-- value at the last scan, or what the character saw there since. Nil when the newer of the
-- two has none listed: a price of 0 seen is a full scan that found none.
function Tooltip:Latest(itemID)
	if not ns.home then
		return nil
	end
	local key = ns.HouseKey(ns.home.faction)
	local house, prices = Market:House(key), Market:HousePrices(key)
	local seen = ns.db.live[key] and ns.db.live[key][itemID]
	if seen and (not house or seen[1] > house.ts) then
		return seen[2] > 0 and seen[2] or nil, seen[1]
	end
	local row = prices and prices[itemID]
	return row and row[1], house and house.ts
end

-- "+35%" in green, "-12%" in red.
local function VersusUsual(share)
	local color = share < 0 and RED_FONT_COLOR or GREEN_FONT_COLOR
	return color:WrapTextInColorCode(("%+d%%"):format(share * 100 + (share < 0 and -0.5 or 0.5)))
end

-- "1g 20s  +35%": the price of `count` (1 when nil), and how far one is from its usual
-- price when that is known.
local function PriceText(itemID, price, count)
	local usual = Usual(itemID)
	return W.Money(price * (count or 1)) .. (usual and usual > 0 and "  " .. VersusUsual((price - usual) / usual) or "")
end

------------------------------------------------------------------------
-- Auctionator's "Auction" line
------------------------------------------------------------------------
-- Where Auctionator shows auction prices in tooltips, its line shows Tradewinds' newer price
-- instead, and Tradewinds adds none of its own. Auctionator draws that line through
-- Auctionator.Tooltip.AddAuctionTip, looked up in its table each time, so swapping that one
-- function is enough. What Tradewinds cannot price keeps Auctionator's own line.
local tookOver = false

local function AuctionatorShowsPrices()
	return tookOver and Auctionator.Config.Get(Auctionator.Config.Options.AUCTION_TOOLTIPS) == true
end

local function TakeOverAuctionatorLine()
	local tip = Auctionator and Auctionator.Tooltip
	if tookOver or not tip or not tip.AddAuctionTip or not Auctionator.Config or not TooltipUtil then
		return
	end
	local original = tip.AddAuctionTip
	tip.AddAuctionTip = function(tooltipFrame, auctionPrice, countString, cannotAuction)
		local _, _, itemID = TooltipUtil.GetDisplayedItem(tooltipFrame)
		local price = not cannotAuction and itemID and ns.db.options.itemTooltip and Tooltip:Latest(itemID)
		if not price or not AuctionatorShowsPrices() then
			return original(tooltipFrame, auctionPrice, countString, cannotAuction)
		end
		-- With shift, Auctionator prices the whole stack: " x20" after its label.
		local count = tonumber((countString or ""):match(" x(%d+)")) or 1
		tooltipFrame:AddDoubleLine(Auctionator.Locales.Apply("AUCTION") .. (countString or ""),
			HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(PriceText(itemID, price, count)))
	end
	tookOver = true
end

-- Lines for an item: its auction price, the newer of the scan's and what was seen, against
-- its usual one, unless Tradewinds' own window shows the tooltip or Auctionator's line
-- shows it. Or nothing to add.
function Tooltip:ItemLines(itemID, inWindow)
	local lines = {}
	local price = not inWindow and not AuctionatorShowsPrices() and self:Latest(itemID)
	if price then
		lines[#lines + 1] = { "Tradewinds: auction", PriceText(itemID, price) }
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
		lines[#lines + 1] = ("%s craft%s %s for %s each: buying %d costs %s more."):format(
			crafter, crafter == "You" and "" or "s", Market:ItemName(itemID), W.Money(offer.each), quantity,
			W.Money((unitPrice - offer.each) * quantity))
	end
	local usual, house = Usual(itemID)
	if usual and usual > 0 and unitPrice >= usual * OVER_USUAL then
		lines[#lines + 1] = ("Usually %s in %s: this is %sx that."):format(
			W.Money(usual), house, Times(unitPrice / usual))
	end
	-- Bought under its usual price, it is a bargain whatever its spikes do.
	local spike = Spikes(itemID)
	if NeverLasts(spike) and (not usual or unitPrice >= usual) then
		lines[#lines + 1] = ("Spiked on %s this month, back down the next day every time (%d of %d): likely propped up."):format(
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
for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_SEARCH_RESULTS_UPDATED",
	"AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" }) do
	watcher:RegisterEvent(event)
end
watcher:SetScript("OnEvent", function(_, event, name)
	if event == "PLAYER_LOGIN" then
		ForgetOldSeen()
		TakeOverAuctionatorLine()
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddItemLines)
		WatchAuctionHouse()
	elseif event == "ADDON_LOADED" then
		if name == "Blizzard_AuctionHouseUI" then
			WatchAuctionHouse()
		end
	else
		OnLiveEvent(event, name)
	end
end)
