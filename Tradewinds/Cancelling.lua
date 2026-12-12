-- The Cancelling page at the auction house: the character's own auctions, each against the
-- cheapest unit of its item up now that is not theirs, so that what was undercut can be taken
-- down and posted again. Check prices searches each item in turn, one search an item. A
-- cancel is one click an auction, as the house asks; History notes it from the mail.
-- A commodity's buyout in the list of one's own auctions is taken as the price of one unit,
-- as retail has it, and an item's as the whole auction's: unseen in this client.
local _, ns = ...
local Market, W, Pages = ns.Market, ns.Widgets, ns.AuctionPages

local Cancelling = {}
ns.Cancelling = Cancelling

-- How long the server may take over one search before it is passed over.
local ANSWER_WAIT = 10
local DASH = W.DASH

local page, list, statusText, checkButton, cancelButton, undercutButton
local auctions = {}  -- the character's auctions, as last read
local cheapest = {}  -- item key text -> the cheapest unit up that is not yours; false: none is
local check          -- the price check under way: { keys, index, sentAt, waiting }
local selectedID     -- the auction chosen
local cancelling     -- the auction asked to be cancelled, until the house answers

local function Sorts()
	return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
end

local function KeyText(key)
	return ("%d:%d:%d"):format(key.itemID, key.itemLevel or 0, key.itemSuffix or 0)
end

------------------------------------------------------------------------
-- The auctions
------------------------------------------------------------------------
-- "sold", "undercut", "lowest", or nil until its item's price is checked.
local function Standing(auction)
	if auction.sold then
		return "sold"
	end
	local other = cheapest[KeyText(auction.itemKey)]
	if other == nil or not auction.each then
		return nil
	end
	return (other == false or auction.each <= other) and "lowest" or "undercut"
end

local STANDING_TEXT = {
	sold = GRAY_FONT_COLOR:WrapTextInColorCode("sold"),
	undercut = RED_FONT_COLOR:WrapTextInColorCode("undercut"),
	lowest = GREEN_FONT_COLOR:WrapTextInColorCode("lowest"),
}

-- "<2h": the most the band of an auction's time left can be.
local function TimeLeft(auction)
	local seconds = auction.timeLeftSeconds
	if not seconds and auction.timeLeft then
		local _, most = C_AuctionHouse.GetTimeLeftBandInfo(auction.timeLeft)
		seconds = most
	end
	if not seconds then
		return DASH
	end
	local text = seconds >= 3600 and ("%dh"):format(math.ceil(seconds / 3600)) or ("%dm"):format(math.ceil(seconds / 60))
	return auction.timeLeftSeconds and text or "<" .. text
end

local function Find(auctionID)
	for _, auction in ipairs(auctions) do
		if auction.id == auctionID then
			return auction
		end
	end
end

local function Undercut()
	local found = {}
	for _, auction in ipairs(auctions) do
		if Standing(auction) == "undercut" then
			found[#found + 1] = auction
		end
	end
	return found
end

local function AuctionValue(auction, key)
	if key == "name" then
		return auction.name:lower()
	elseif key == "standing" then
		local standing = Standing(auction)
		return standing == "undercut" and 1 or standing == "lowest" and 2 or standing == "sold" and 3 or nil
	elseif key == "cheapest" then
		return cheapest[KeyText(auction.itemKey)] or nil
	elseif key == "time" then
		return auction.timeLeftSeconds or auction.timeLeft
	end
	return auction[key]
end

local function UpdateButtons()
	local auction = selectedID and Find(selectedID)
	local cost = auction and not auction.sold and C_AuctionHouse.GetCancelCost(auction.id)
	cancelButton:SetText(cost and cost > 0 and ("Cancel (%s)"):format(W.Money(cost)) or "Cancel")
	cancelButton:SetEnabled(auction ~= nil and not auction.sold and not cancelling)
	local undercut = #Undercut()
	undercutButton:SetText(("Cancel undercut (%d)"):format(undercut))
	undercutButton:SetEnabled(undercut > 0 and not cancelling)
	checkButton:SetEnabled(check == nil and #auctions > 0)
end

local function ShowAuctions()
	local shown = {}
	for index, auction in ipairs(auctions) do
		shown[index] = auction
	end
	W.Sort(list, shown, AuctionValue)
	list:SetEntries(shown)
	list:SetMessage(#shown == 0 and "You have nothing up in this house." or nil)
	UpdateButtons()
end

local function ReadOwned()
	auctions = {}
	for _, info in ipairs(C_AuctionHouse.GetOwnedAuctions()) do
		local key = info.itemKey
		local keyInfo = C_AuctionHouse.GetItemKeyInfo(key)
		local buyout = info.buyoutAmount
		auctions[#auctions + 1] = {
			id = info.auctionID, itemKey = key, itemID = key.itemID, link = info.itemLink,
			name = Market:ListingName(Market:LinkKey(key.itemID, info.itemLink)), units = info.quantity,
			sold = info.status == Enum.AuctionStatus.Sold, timeLeftSeconds = info.timeLeftSeconds, timeLeft = info.timeLeft,
			each = buyout and (keyInfo and keyInfo.isCommodity and buyout or buyout / info.quantity),
		}
	end
	if selectedID and not Find(selectedID) then
		selectedID = nil
	end
	ShowAuctions()
end

local function Query()
	C_AuctionHouse.QueryOwnedAuctions(Sorts())
end

------------------------------------------------------------------------
-- Checking prices
------------------------------------------------------------------------
local function Status(text)
	statusText:SetText(text or "")
end

local Send

local function Finish()
	check = nil
	local undercut = #Undercut()
	Status(undercut > 0 and ("%d undercut"):format(undercut) or "None undercut")
	ShowAuctions()
end

-- What the server answered for the item checked: the cheapest unit that is not yours, or
-- false when all that is up is yours; nil, no answer.
local function Collect(other)
	local key = check.keys[check.index]
	if other ~= nil then
		cheapest[KeyText(key)] = other
	end
	check.sentAt = nil
	check.index = check.index + 1
	if check.index > #check.keys then
		Finish()
	else
		ShowAuctions()
		Send()
	end
end

function Send()
	local key = check.keys[check.index]
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		check.waiting = true -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY sends it
		return
	end
	check.waiting = false
	check.sentAt = time()
	Status(("Checking %d of %d..."):format(check.index, #check.keys))
	C_AuctionHouse.SendSearchQuery(key, Sorts(), true)
	local this, index = check, check.index
	local function Wait()
		if check ~= this or check.index ~= index or not check.sentAt then
			return
		end
		if time() - check.sentAt >= ANSWER_WAIT then
			Collect(nil)
		else
			C_Timer.After(2, Wait)
		end
	end
	C_Timer.After(2, Wait)
end

-- Searches every item the character has up, once each.
function Cancelling:Check()
	local keys, seen = {}, {}
	for _, auction in ipairs(auctions) do
		local text = KeyText(auction.itemKey)
		if not auction.sold and not seen[text] then
			seen[text] = true
			keys[#keys + 1] = auction.itemKey
		end
	end
	if #keys == 0 then
		return
	end
	check = { keys = keys, index = 1 }
	Send()
	UpdateButtons()
end

local function CommodityOther(itemID)
	local best = false
	for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
		local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
		if not result then
			break
		end
		if result.quantity - result.numOwnerItems > 0 and (not best or result.unitPrice < best) then
			best = result.unitPrice
		end
	end
	return best
end

local function ItemOther(key)
	local best = false
	for index = 1, C_AuctionHouse.GetNumItemSearchResults(key) do
		local result = C_AuctionHouse.GetItemSearchResultInfo(key, index)
		if not result then
			break
		end
		if result.buyoutAmount and not result.containsOwnerItem then
			local each = result.buyoutAmount / result.quantity
			if not best or each < best then
				best = each
			end
		end
	end
	return best
end

------------------------------------------------------------------------
-- Cancelling
------------------------------------------------------------------------
local function Cancel(auction)
	if not auction or auction.sold or cancelling then
		return
	end
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		ns.Print("the auction house is busy: cancel again in a moment.")
		return
	end
	cancelling = auction
	C_AuctionHouse.CancelAuction(auction.id)
	UpdateButtons()
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local function Button(text, width)
	local button = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetText(text)
	button:SetMotionScriptsWhileDisabled(true)
	return button
end

function Cancelling:Build(parent)
	page = parent
	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -62)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -8, 58)
	local hidden = {}
	list = W.CreateList({
		parent = page, inset = inset, sortKey = "standing",
		columns = {
			{ key = "name", label = "Item", width = 380, left = true },
			{ key = "units", label = "Units", width = 56 },
			{ key = "each", label = "Each", width = 70, tip = "Your price for one." },
			{ key = "cheapest", label = "Cheapest", width = 70, tip = "Cheapest one up that is not yours, when checked." },
			{ key = "standing", label = "Status", width = 84 },
			{ key = "time", label = "Time left", width = 72 },
		},
		hidden = function()
			return hidden
		end,
		item = function(auction)
			return auction.itemID
		end,
		link = function(auction)
			return auction.link
		end,
		fill = function(cells, auction)
			cells[1]:SetText(W.ColoredItemName(auction.itemID, auction.name))
			cells[2]:SetText(FormatLargeNumber(auction.units))
			cells[3]:SetText(W.ShortMoney(auction.each))
			cells[4]:SetText(W.ShortMoney(AuctionValue(auction, "cheapest")))
			cells[5]:SetText(STANDING_TEXT[Standing(auction)] or DASH)
			cells[6]:SetText(TimeLeft(auction))
		end,
		tooltip = function(row, auction)
			GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
			if auction.link then
				GameTooltip:SetHyperlink(auction.link)
			else
				GameTooltip:SetItemByID(auction.itemID)
			end
			GameTooltip:Show()
		end,
		shop = function(auction)
			return W.ShopItem(auction.itemID, auction.name)
		end,
		select = function(auction)
			selectedID = auction.id
			list:UpdateSelection()
			UpdateButtons()
		end,
		isSelected = function(auction)
			return auction.id == selectedID
		end,
		onSort = ShowAuctions,
	})
	list.descending = false

	-- The buttons in a row at the bottom right, in the order they are used: check, then cancel.
	cancelButton = Button("Cancel", 150)
	cancelButton:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -12, 30)
	cancelButton:SetScript("OnClick", function()
		Cancel(selectedID and Find(selectedID))
	end)
	-- One undercut auction a click: the house takes a cancel only from a click.
	undercutButton = Button("Cancel undercut", 170)
	undercutButton:SetPoint("RIGHT", cancelButton, "LEFT", -8, 0)
	undercutButton:SetScript("OnClick", function()
		Cancel(Undercut()[1])
	end)
	checkButton = Button("Check prices", 120)
	checkButton:SetPoint("RIGHT", undercutButton, "LEFT", -8, 0)
	checkButton:SetScript("OnClick", function()
		Cancelling:Check()
	end)
	statusText = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	statusText:SetPoint("RIGHT", checkButton, "LEFT", -12, 0)
	statusText:SetJustifyH("RIGHT")
end

function Cancelling:SetShown(shown)
	if not page then
		return
	end
	page:SetShown(shown)
	if shown then
		ShowAuctions()
		Query()
	end
end

Pages:Register(Pages.CANCELLING, Cancelling)

local events = CreateFrame("Frame")
for _, event in ipairs({ "OWNED_AUCTIONS_UPDATED", "AUCTION_CANCELED", "AUCTION_HOUSE_SHOW_ERROR",
	"AUCTION_HOUSE_AUCTION_CREATED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
	"AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "ITEM_KEY_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_CLOSED" }) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "AUCTION_HOUSE_CLOSED" then
		check, cancelling = nil, nil
		return
	end
	if check then
		local key = check.keys[check.index]
		if check.sentAt and event == "COMMODITY_SEARCH_RESULTS_UPDATED" and arg1 == key.itemID then
			Collect(CommodityOther(arg1))
		elseif check.sentAt and event == "ITEM_SEARCH_RESULTS_UPDATED" and KeyText(arg1) == KeyText(key) then
			Collect(ItemOther(arg1))
		elseif check.waiting and event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
			Send()
		end
	end
	if not page or not page:IsShown() then
		return
	end
	if event == "OWNED_AUCTIONS_UPDATED" or event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
		ReadOwned()
	elseif event == "AUCTION_CANCELED" then
		local auction = cancelling
		cancelling = nil
		if auction and auction.id == arg1 then
			ns.Print(("cancelled %d %s."):format(auction.units, auction.name))
		end
		Query()
		UpdateButtons()
	elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
		if cancelling then
			cancelling = nil
			UpdateButtons()
		end
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		Query()
	end
end)
