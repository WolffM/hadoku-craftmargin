-- The Selling page at the auction house: what the bags hold that can be auctioned, with its
-- price in this house. Pick one, here or by right-clicking it in the bags, to see what is
-- up for it, yours among it as the game's own sell frame shows them (one row a price, with
-- whether any of it is yours), and post it a copper under the cheapest listing that is not yours, or at the
-- price of your own when that is the cheapest (a silver under, where the house takes no
-- copper). Nothing up for it: its usual price here, else the price file's.
-- Posting goes through C_AuctionHouse as the game's own sell frame does, so History notes it
-- the same way. When the game asks to confirm a post, its own dialog asks: accepting it
-- confirms this page's post too (hooksecurefunc on the dialog's OnAccept).
local _, ns = ...
local Market, Tooltip, W, Pages = ns.Market, ns.Tooltip, ns.Widgets, ns.AuctionPages

local Selling = {}
ns.Selling = Selling

local BAG_WIDTH = 330
local COPPER_PER_SILVER = 100
-- How long the house may take to make an auction before the page lets go of the post: a
-- refused post says so in the game's own error line, and makes nothing.
local POST_WAIT = 10

local page, bagList, listingList, nameText, priceBox, quantityBox, maxButton, postButton
local infoRows = {} -- the table under the listings: { label, value } font strings a line
local INFO_LINES = 6
local costs = {}    -- what the held lots of the history cost, by key (Holdings.Costs)
local items = {}    -- what the bags hold to sell, by key: { key, itemID, link, count, location }
local selectedKey   -- the key of the item chosen
local commodity     -- whether it is posted as a commodity: nil while the game has not said
local listings = {} -- what is up for it, cheapest each first
local searching     -- whether what is up for it was asked and the house has yet to answer
-- priceSet is the price this page last put in the box: the box tells of a change a frame
-- after it is set, so a change is typed only when the box holds something else.
local priceTouched, priceSet = false, nil
local posting       -- the post sent, until the house makes it: { name, quantity, price }
local pending       -- a post the game asked to confirm: { commodity, location, duration, quantity, price }

local function OpenHouse()
	return Tooltip:OpenHouse()
end

local function Selected()
	return selectedKey and items[selectedKey]
end

-- 1, 2 or 3: the game's own numbers for the lengths in Market.DURATIONS.
local function Duration()
	if ns.db.selling.duration then
		return ns.db.selling.duration
	end
	for index, hours in ipairs(Market.DURATIONS) do
		if hours == ns.db.options.duration then
			return index
		end
	end
	return #Market.DURATIONS
end

-- The smallest step of a price the house takes.
local function Step()
	return C_AuctionHouse.SupportsCopperValues() and 1 or COPPER_PER_SILVER
end

local function Quantity()
	return math.max(0, tonumber(quantityBox:GetText()) or 0)
end

------------------------------------------------------------------------
-- The bags
------------------------------------------------------------------------
local function ReadBags()
	local found = {}
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and not info.isBound then
				local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
				if C_AuctionHouse.IsSellItemValid(location, false) then
					local key = Market:LinkKey(info.itemID, info.hyperlink)
					local item = found[key]
					if not item then
						item = { key = key, itemID = info.itemID, link = info.hyperlink, count = 0, location = location }
						found[key] = item
					end
					item.count = item.count + info.stackCount
				end
			end
		end
	end
	items = found
end

local function PriceIn(key)
	local prices = Market:HousePrices(OpenHouse())
	local row = prices and prices[key]
	return row and row[1]
end

local function BagValue(item, key)
	if key == "name" then
		return Market:ListingName(item.key):lower()
	elseif key == "count" then
		return item.count
	elseif key == "price" then
		return PriceIn(item.key)
	elseif key == "value" then
		local price = PriceIn(item.key)
		return price and price * item.count
	end
end

local function ShowBags()
	local shown = {}
	for _, item in pairs(items) do
		shown[#shown + 1] = item
	end
	W.Sort(bagList, shown, BagValue)
	bagList:SetEntries(shown)
	bagList:SetMessage(#shown == 0 and "Nothing in your bags can be auctioned." or nil)
	return shown
end

------------------------------------------------------------------------
-- The item chosen
------------------------------------------------------------------------
-- A step under a listing's price each, or that price when it is yours.
local function Under(listing)
	local step = Step()
	if listing.mine then
		return listing.each
	end
	return math.max(step, math.floor((listing.each - 1) / step) * step)
end

-- What to ask: under the cheapest listing, or its price where one of yours is that cheap.
local function Suggested(item)
	local cheapest
	for _, listing in ipairs(listings) do
		if not cheapest or listing.each < cheapest.each or listing.each == cheapest.each and listing.mine then
			cheapest = listing
		end
	end
	if cheapest then
		return Under(cheapest)
	end
	local step = Step()
	local price = Market:UsualIn(OpenHouse(), item.key) or PriceIn(item.key)
	return price and math.max(step, math.floor(price / step) * step)
end

local function SetPrice(copper)
	priceSet = copper or 0
	MoneyInputFrame_SetCopper(priceBox, priceSet)
end

local function Deposit(item, duration, quantity)
	if quantity <= 0 or commodity == nil or not C_Item.DoesItemExist(item.location) then
		return nil
	end
	if commodity then
		return C_AuctionHouse.CalculateCommodityDeposit(item.itemID, duration, quantity)
	end
	return C_AuctionHouse.CalculateItemDeposit(item.location, duration, quantity)
end

-- What the units to post cost, as the history knows it: the average of its held lots with a
-- cost, for as many units as have one. Gathered or looted units cost nothing, as History's
-- own stock does; nil when the history knows no cost for the item.
local function KnownCost(item, quantity)
	local paid = costs[item.key]
	if not paid or paid.units == 0 then
		return nil
	end
	return math.min(quantity, paid.units) * paid.cost / paid.units
end

local function ShowInfo(lines)
	for index, row in ipairs(infoRows) do
		local line = lines[index]
		row[1]:SetText(line and line[1] or "")
		row[2]:SetText(line and line[2] or "")
	end
end

-- The game's sell frame's Deposit and Total Price, then what the units cost, what the sale
-- makes if it sells (the total after the house's cut, less that cost; deposits lost on
-- earlier listings are not taken off), and the price against its usual, as a table.
local function UpdateInfo()
	local item = Selected()
	if not item then
		postButton:Disable()
		maxButton:Disable()
		ShowInfo({})
		return
	end
	local price, quantity, house = MoneyInputFrame_GetCopper(priceBox), Quantity(), OpenHouse()
	-- Max is off once the quantity is all that can be posted, as the game's sell frame has it.
	maxButton:SetEnabled(C_Item.DoesItemExist(item.location)
		and quantity < C_AuctionHouse.GetAvailablePostCount(item.location))
	local deposit = Deposit(item, Duration(), quantity)
	local houseInfo = house and Market:House(house)
	local cut = Market:CutIn(houseInfo ~= nil and houseInfo.faction == "neutral")
	local cost = KnownCost(item, quantity)
	local lines = {
		{ AUCTION_HOUSE_DEPOSIT_LABEL, W.Money(deposit) },
		{ AUCTION_HOUSE_TOTAL_PRICE_LABEL, W.Money(price * quantity) },
	}
	if cost then
		lines[#lines + 1] = { "Cost", W.Money(cost) }
	end
	lines[#lines + 1] = { "Profit", W.SignedMoney(price * quantity * (1 - cut) - (cost or 0)) }
	local usual = Market:UsualIn(house, item.key)
	if usual and usual > 0 then
		lines[#lines + 1] = { "Usual", W.Money(usual) }
		lines[#lines + 1] = { "vs usual", price > 0 and W.SignedPercent(price / usual - 1) or W.DASH }
	end
	ShowInfo(lines)
	postButton:SetEnabled(not posting and not pending and price > 0 and quantity > 0 and commodity ~= nil)
	postButton:SetText(posting and "Posting..." or "Post")
end

local function ListingValue(listing, key)
	if key == "mine" then
		return listing.mine and 1 or 0
	end
	return listing[key]
end

local function ShowListings()
	W.Sort(listingList, listings, ListingValue)
	listingList:SetEntries(listings, true)
	local item = Selected()
	local message
	if item and commodity ~= nil then
		message = searching and "Searching..." or #listings == 0 and "None up now." or nil
	end
	listingList:SetMessage(message)
	if item and not priceTouched then
		SetPrice(Suggested(item))
	end
	UpdateInfo()
end

local function SameKey(a, b)
	return a.itemID == b.itemID and a.itemLevel == b.itemLevel and a.itemSuffix == b.itemSuffix
		and a.battlePetSpeciesID == b.battlePetSpeciesID
end

local function ReadCommodities(itemID)
	listings, searching = {}, false
	for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
		local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
		if not result then
			break
		end
		listings[index] = {
			itemID = itemID, units = result.quantity, each = result.unitPrice, price = result.unitPrice * result.quantity,
			mine = result.containsOwnerItem,
		}
	end
	ShowListings()
end

local function ReadItems(itemKey)
	listings, searching = {}, false
	for index = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
		local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
		if not result then
			break
		end
		local buyout = result.buyoutAmount
		-- A bid alone sets no price to beat.
		if buyout then
			listings[#listings + 1] = {
				itemID = itemKey.itemID, units = result.quantity, each = buyout / result.quantity, price = buyout,
				mine = result.containsOwnerItem,
			}
		end
	end
	ShowListings()
end

-- Asks what is up for an item as the game's own sell frame asks (QueryItem in
-- Blizzard_AuctionHouseFrame.lua): gear by SendSellSearchQuery, anything else by the search
-- a buyer makes, neither with the owner's items apart, so yours count in the row of their
-- price. The sell search for a commodity found none up for Bruiseweed in the game.
local function Search(item)
	local itemKey = C_AuctionHouse.GetItemKeyFromItem(item.location)
	local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
	local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
	searching = true
	if info and info.isEquipment then
		C_AuctionHouse.SendSellSearchQuery(itemKey, sorts, false)
	else
		C_AuctionHouse.SendSearchQuery(itemKey, sorts, false)
	end
end

-- Shows the item chosen and asks what is up for it.
local function ShowSelected()
	local item = Selected()
	nameText:SetText(item and (W.ColoredItemName(item.itemID, Market:ListingName(item.key)) .. ("  x%d"):format(item.count))
		or "Choose an item from your bags.")
	bagList:UpdateSelection()
	if not item then
		listings, commodity, searching = {}, nil, false
		ShowListings()
		return
	end
	local status = C_AuctionHouse.GetItemCommodityStatus(item.location)
	if status == Enum.ItemCommodityStatus.Commodity then
		commodity = true
	elseif status == Enum.ItemCommodityStatus.Item then
		commodity = false
	else
		commodity = nil
	end
	if commodity == nil then
		C_Item.RequestLoadItemDataByID(item.itemID) -- ITEM_DATA_LOAD_RESULT asks again
	else
		Search(item)
	end
	ShowListings()
end

local function Select(item)
	selectedKey = item and item.key
	costs = item and ns.Holdings.Costs() or {}
	listings, priceTouched = {}, false
	quantityBox:SetText(item and tostring(C_AuctionHouse.GetAvailablePostCount(item.location)) or "")
	ShowSelected()
end

-- An item the game's bags handed to the auction house.
function Selling:SelectLocation(location)
	ReadBags()
	ShowBags()
	local itemID = C_Item.DoesItemExist(location) and C_Item.GetItemID(location)
	if itemID then
		Select(items[Market:LinkKey(itemID, C_Item.GetItemLink(location))])
	end
end

------------------------------------------------------------------------
-- Posting
------------------------------------------------------------------------
local function Post()
	local item = Selected()
	if not item or posting or pending or commodity == nil then
		return
	end
	local price, quantity, duration = MoneyInputFrame_GetCopper(priceBox), Quantity(), Duration()
	if price <= 0 or quantity <= 0 then
		return
	end
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		ns.Print("the auction house is busy: post again in a moment.")
		return
	end
	local deposit = Deposit(item, duration, quantity)
	if deposit and deposit > GetMoney() then
		ns.Print(("the deposit is %s: more than you have."):format(W.Money(deposit)))
		return
	end
	local location = item.location
	local confirm
	if commodity then
		confirm = C_AuctionHouse.PostCommodity(location, duration, quantity, price)
	else
		confirm = C_AuctionHouse.PostItem(location, duration, quantity, nil, price)
	end
	local this = { name = Market:ListingName(item.key), quantity = quantity, price = price, sentAt = time() }
	posting = this
	if confirm then
		pending = { commodity, location, duration, quantity, price }
	end
	local function Check()
		if posting ~= this or pending then
			return
		end
		if time() - this.sentAt >= POST_WAIT then
			posting = nil
			UpdateInfo()
		else
			C_Timer.After(2, Check)
		end
	end
	C_Timer.After(2, Check)
	UpdateInfo()
end

-- The game's own dialog asked to confirm the post, and it was accepted.
local function ConfirmPending()
	if not pending then
		return
	end
	local isCommodity, location, duration, quantity, price = unpack(pending, 1, 5)
	pending = nil
	if posting then
		posting.sentAt = time()
	end
	if isCommodity then
		C_AuctionHouse.ConfirmPostCommodity(location, duration, quantity, price)
	else
		C_AuctionHouse.ConfirmPostItem(location, duration, quantity, nil, price)
	end
end

local function WatchConfirmDialog()
	local dialog = StaticPopupDialogs.AUCTION_HOUSE_POST_WARNING
	if not dialog then
		return
	end
	hooksecurefunc(dialog, "OnAccept", ConfirmPending)
	-- Turned down: the post is off. The game calls OnAccept before it hides the dialog.
	hooksecurefunc(dialog, "OnHide", function()
		if pending then
			pending, posting = nil, nil
			UpdateInfo()
		end
	end)
end

-- The house made the auction, or the first of several.
local function Posted()
	if not posting then
		return
	end
	ns.Print(("posted %d %s at %s each."):format(posting.quantity, posting.name, W.Money(posting.price)))
	posting = nil
	ReadBags()
	local shown = ShowBags()
	if Selected() then
		priceTouched = false
		Select(Selected())
	else
		Select(shown[1])
	end
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local function BuildDurationMenu(_, root)
	for index, hours in ipairs(Market.DURATIONS) do
		root:CreateRadio(("%d hours"):format(hours), function()
			return Duration() == index
		end, function()
			ns.db.selling.duration = index
			UpdateInfo()
		end)
	end
end

local function ItemTooltip(owner, item)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if item.link then
		GameTooltip:SetHyperlink(item.link)
	else
		GameTooltip:SetItemByID(item.itemID)
	end
	GameTooltip:Show()
end

local function BuildBags()
	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -62)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", 8 + BAG_WIDTH, 30)
	local hidden = {}
	bagList = W.CreateList({
		parent = page, inset = inset, sortKey = "value",
		columns = {
			{ key = "name", label = "Item", width = 150, left = true },
			{ key = "count", label = "Units", width = 44 },
			{ key = "price", label = "Price", width = 56, tip = "Its price in this house." },
			{ key = "value", label = "Value", width = 56, tip = "Units times price." },
		},
		hidden = function()
			return hidden
		end,
		item = function(item)
			return item.itemID
		end,
		link = function(item)
			return item.link
		end,
		fill = function(cells, item)
			cells[1]:SetText(W.ColoredItemName(item.itemID, Market:ListingName(item.key)))
			cells[2]:SetText(FormatLargeNumber(item.count))
			cells[3]:SetText(W.ShortMoney(BagValue(item, "price")))
			cells[4]:SetText(W.ShortMoney(BagValue(item, "value")))
		end,
		tooltip = ItemTooltip,
		select = Select,
		isSelected = function(item)
			return item.key == selectedKey
		end,
		onSort = ShowBags,
	})
end

local function BuildItem()
	local left = 16 + BAG_WIDTH
	nameText = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	nameText:SetPoint("TOPLEFT", page, "TOPLEFT", left + 4, -38)
	nameText:SetPoint("RIGHT", page, "RIGHT", -12, 0)
	nameText:SetJustifyH("LEFT")
	nameText:SetWordWrap(false)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "TOPLEFT", left, -62)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -8, 170)
	local hidden = {}
	listingList = W.CreateList({
		parent = page, inset = inset, sortKey = "each",
		columns = {
			{ key = "each", label = "Each", width = 120 },
			{ key = "units", label = "Units", width = 90 },
			{ key = "mine", label = "Yours", width = 80, tip = "Whether any at this price is yours." },
			{ key = "price", label = "Total", width = 110 },
		},
		hidden = function()
			return hidden
		end,
		item = function(listing)
			return listing.itemID
		end,
		fill = function(cells, listing)
			cells[1]:SetText(W.ShortMoney(listing.each))
			cells[2]:SetText(FormatLargeNumber(listing.units))
			cells[3]:SetText(listing.mine and "Yes" or "No")
			cells[4]:SetText(W.ShortMoney(listing.price))
		end,
		tooltip = function() end,
		-- A click on a listing asks its price, less a step unless it is yours.
		select = function(listing)
			priceTouched = true
			SetPrice(Under(listing))
			UpdateInfo()
		end,
		onSort = ShowListings,
	})
	listingList.descending = false

	local priceLabel = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	priceLabel:SetPoint("TOPLEFT", inset, "BOTTOMLEFT", 6, -14)
	priceLabel:SetText(AUCTION_HOUSE_UNIT_PRICE_LABEL)
	priceBox = CreateFrame("Frame", "TradewindsSellPrice", page, "MoneyInputFrameTemplate")
	priceBox:SetPoint("LEFT", priceLabel, "LEFT", 90, 0)
	MoneyInputFrame_SetOnValueChangedFunc(priceBox, function()
		if MoneyInputFrame_GetCopper(priceBox) ~= priceSet then
			priceTouched = true
		end
		UpdateInfo()
	end)

	local quantityLabel = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	quantityLabel:SetPoint("TOPLEFT", priceLabel, "BOTTOMLEFT", 0, -18)
	quantityLabel:SetText(AUCTION_HOUSE_QUANTITY_LABEL)
	quantityBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	quantityBox:SetSize(60, 20)
	quantityBox:SetPoint("LEFT", quantityLabel, "LEFT", 96, 0)
	quantityBox:SetAutoFocus(false)
	quantityBox:SetNumeric(true)
	quantityBox:SetMaxLetters(6)
	quantityBox:HookScript("OnTextChanged", UpdateInfo)
	maxButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	maxButton:SetSize(50, 22)
	maxButton:SetPoint("LEFT", quantityBox, "RIGHT", 6, 0)
	maxButton:SetText("Max")
	maxButton:SetScript("OnClick", function()
		local item = Selected()
		if item then
			quantityBox:SetText(tostring(C_AuctionHouse.GetAvailablePostCount(item.location)))
			UpdateInfo()
		end
	end)

	local durationLabel = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	durationLabel:SetPoint("TOPLEFT", quantityLabel, "BOTTOMLEFT", 0, -20)
	durationLabel:SetText(AUCTION_HOUSE_DURATION_LABEL)
	local durationDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	durationDropdown:SetWidth(110)
	durationDropdown:SetPoint("LEFT", durationLabel, "LEFT", 90, 0)
	durationDropdown:SetupMenu(BuildDurationMenu)

	-- Labels on the left, amounts right aligned at the page's edge, a line each.
	for index = 1, INFO_LINES do
		local y = -10 - (index - 1) * 16
		local label = page:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		label:SetPoint("TOPLEFT", inset, "BOTTOMLEFT", 290, y)
		label:SetJustifyH("LEFT")
		label:SetWordWrap(false)
		local value = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		value:SetPoint("TOPRIGHT", inset, "BOTTOMRIGHT", -6, y)
		value:SetJustifyH("RIGHT")
		value:SetWordWrap(false)
		label.valueText = value
		infoRows[index] = { label, value }
	end

	postButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	postButton:SetSize(140, 26)
	postButton:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -12, 34)
	postButton:SetText("Post")
	postButton:SetScript("OnClick", Post)
end

function Selling:Build(parent)
	page = parent
	BuildBags()
	BuildItem()
	if not C_AuctionHouse.SupportsCopperValues() then
		MoneyInputFrame_SetCopperShown(priceBox, false)
	end
	WatchConfirmDialog()
end

function Selling:SetShown(shown)
	if not page then
		return
	end
	page:SetShown(shown)
	if shown then
		ReadBags()
		local shownItems = ShowBags()
		Select(Selected() or shownItems[1])
	end
end

Pages:Register(Pages.SELLING, Selling)

local events = CreateFrame("Frame")
for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_DATA_LOAD_RESULT",
	"AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_SHOW_ERROR", "BAG_UPDATE_DELAYED",
	"AUCTION_HOUSE_CLOSED" }) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "AUCTION_HOUSE_CLOSED" then
		posting, pending = nil, nil
		return
	end
	if not page or not page:IsShown() then
		return
	end
	local item = Selected()
	if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		if item and commodity and arg1 == item.itemID then
			ReadCommodities(arg1)
		end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		if item and commodity == false and SameKey(arg1, C_AuctionHouse.GetItemKeyFromItem(item.location)) then
			ReadItems(arg1)
		end
	elseif event == "ITEM_DATA_LOAD_RESULT" then
		if item and commodity == nil and arg1 == item.itemID then
			ShowSelected()
		end
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		Posted()
	elseif event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_HOUSE_SHOW_ERROR" then
		posting, pending = nil, nil
		UpdateInfo()
	elseif event == "BAG_UPDATE_DELAYED" then
		-- What was posted or bought moved in the bags; the item chosen stays chosen while
		-- any of it is left, else the next is.
		ReadBags()
		local shown = ShowBags()
		if not posting and item and not Selected() then
			Select(shown[1])
		end
	end
end)
