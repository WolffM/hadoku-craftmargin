-- The Shopping page at the auction house: a shopping list on the left, and on the right
-- what is up for the item chosen in it, to buy from, as the Selling page shows its own. A
-- list holds items by name, each with the count wanted; the one called Tradewinds
-- (ns.SHOPPING_LIST) is what a right-click on a row of the window fills. Choosing an entry
-- asks the house for its name: an item the data knows is matched by its id; a name it does
-- not know, like a name typed in the search box, lists on the left everything the house
-- finds for it, to choose from.
-- A commodity is bought from its cheapest units in one click: beside the button, what the
-- units set cost from the listings loaded, and those listings marked. The click asks the
-- house for the price (StartCommoditiesPurchase, which wants a click) and confirms it when
-- it answers (ConfirmCommoditiesPurchase, which does not), unless the price rose above what
-- the button said: then the new price shows beside the button, which waits for a second click.
local _, ns = ...
local Market, Tooltip, W, Pages = ns.Market, ns.Tooltip, ns.Widgets, ns.AuctionPages

local Shopping = {}
ns.Shopping = Shopping

-- How long the server may take over one search before it is passed over.
local ANSWER_WAIT = 10
local LEFT_WIDTH = 228
-- Where the lists end over the page's bottom: under them, the add box, and buying.
local BOTTOM = 62
-- The row under them: the add box on the left, buying on the right, centred this far up.
local ROW_Y = 43
local DASH = W.DASH

local page, listDropdown, statusText, leftList, lotList, searchBox
local quantityBox, quantityValue, unitValue, totalValue, buyButton, addBox
local found  -- what a name searched for found, shown on the left in place of the list: { text, rows }
local browse -- the name asked of the house: { text, entry, sentAt, waiting }
local chosen -- the row chosen on the left: { row, itemKey, commodity, lots, searching, none, state, quote, auction, bidOn }

local function Sorts()
	return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
end

local function Status(text)
	statusText:SetText(text or "")
end

------------------------------------------------------------------------
-- Lists
------------------------------------------------------------------------
local function CurrentName()
	return ns.db.shopping.current or ns.SHOPPING_LIST
end

-- The list called `name`, made if need be.
local function List(name)
	local lists = ns.db.shopping.lists
	lists[name] = lists[name] or {}
	return lists[name]
end

local function SortedNames()
	local names = {}
	for name in pairs(ns.db.shopping.lists) do
		names[#names + 1] = name
	end
	table.sort(names, function(a, b)
		return a:lower() < b:lower()
	end)
	return names
end

------------------------------------------------------------------------
-- What is up for the item chosen, and buying it
------------------------------------------------------------------------
local ShowChosen

local function Quantity()
	return math.max(0, tonumber(quantityBox:GetText()) or 0)
end

local function CancelQuote()
	if chosen and (chosen.state == "quoting" or chosen.state == "quoted") then
		C_AuctionHouse.CancelCommoditiesPurchase()
		chosen.state, chosen.quote = nil, nil
	end
end

-- Marks the listings `quantity` units of a commodity come from, cheapest first, none of them
-- the owner's (the house sells nobody their own), as lot.take; returns what they cost, or nil
-- when fewer are loaded.
local function Plan(lots, quantity)
	local cheapest = {}
	for index, lot in ipairs(lots) do
		lot.take = 0
		cheapest[index] = lot
	end
	table.sort(cheapest, function(a, b)
		return a.each < b.each
	end)
	local left, cost = quantity, 0
	for _, lot in ipairs(cheapest) do
		if left == 0 then
			break
		end
		local take = math.min(lot.units - (lot.own or 0), left)
		if take > 0 then
			lot.take, cost, left = take, cost + take * lot.each, left - take
		end
	end
	return quantity > 0 and left == 0 and cost or nil
end

local function ChosenItemID()
	return chosen and (chosen.itemKey and chosen.itemKey.itemID or chosen.row.itemID)
end

local function LotValue(lot, key)
	if key == "mine" then
		return lot.mine and 1 or 0
	end
	return lot[key]
end

-- Quantity, Unit Price and Total Price beside the button, as the game's buy frame has them.
local function ShowPrice(units, total, totalText)
	quantityValue:SetText(units and FormatLargeNumber(units) or DASH)
	unitValue:SetText(total and units and units > 0 and W.Money(math.floor(total / units + 0.5)) or DASH)
	totalValue:SetText(totalText or (total and W.Money(total)) or DASH)
end

-- The chosen item's listings, the ones buying would take from marked, and the button.
function ShowChosen()
	local row = chosen and chosen.row
	local commodity = chosen ~= nil and chosen.commodity == true
	quantityBox:SetShown(commodity)
	quantityValue:SetShown(not commodity)
	local lots = chosen and chosen.lots or {}
	local cost = commodity and chosen.state == nil and Plan(lots, Quantity()) or nil
	W.Sort(lotList, lots, LotValue)
	lotList:SetEntries(lots, true)
	local message
	if not chosen then
		message = "Choose an item on the left."
	elseif chosen.searching or (browse and browse.entry == row) then
		message = "Searching..."
	elseif chosen.none or #lots == 0 then
		message = "None up now."
	end
	lotList:SetMessage(message)

	buyButton:SetText(commodity and AUCTION_HOUSE_BUY_BUTTON or AUCTION_HOUSE_BUYOUT_BUTTON)
	if not chosen or not chosen.itemKey then
		ShowPrice(nil, nil)
		buyButton:Disable()
		return
	end
	local state = chosen.state
	if commodity then
		local quote = chosen.quote
		if state ~= nil and quote then
			-- Asked, or the price rose since: what the house asks, else what was shown.
			ShowPrice(quote.quantity, quote.total or quote.expected)
			buyButton:SetEnabled(state == "quoted")
		else
			local tooFew = not cost and Quantity() > 0 and #lots > 0
			ShowPrice(Quantity(), cost, tooFew and "Too few up" or nil)
			buyButton:SetEnabled(cost ~= nil)
			chosen.expected = cost
		end
	else
		local auction = chosen.auction
		ShowPrice(auction and auction.units, auction and auction.price)
		buyButton:SetEnabled(state == nil and auction ~= nil and auction.price ~= nil and not auction.mine)
	end
end

-- Asks for every listing of the chosen item.
local function SearchChosen()
	chosen.lots, chosen.auction, chosen.searching, chosen.none = {}, nil, true, nil
	C_AuctionHouse.SendSearchQuery(chosen.itemKey, Sorts(), false)
	ShowChosen()
end

-- The chosen item is this one: once the game knows whether it is a commodity, its listings.
local function Listings(itemKey)
	chosen.itemKey = itemKey
	local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
	if not info then
		chosen.awaitingInfo = true -- ITEM_KEY_ITEM_INFO_RECEIVED
		ShowChosen()
		return
	end
	chosen.awaitingInfo = nil
	chosen.commodity, chosen.name = info.isCommodity, info.itemName or chosen.row.name
	SearchChosen()
end

local function ReadLots()
	local itemID, lots = chosen.itemKey.itemID, {}
	for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
		local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
		if not result then
			break
		end
		lots[index] = {
			itemID = itemID, name = chosen.name, units = result.quantity, own = result.numOwnerItems, each = result.unitPrice,
			price = result.unitPrice * result.quantity, mine = result.containsOwnerItem,
		}
	end
	chosen.lots, chosen.searching = lots, nil
	ShowChosen()
end

local function SameKey(a, b)
	return a.itemID == b.itemID and a.itemLevel == b.itemLevel and a.itemSuffix == b.itemSuffix
		and a.battlePetSpeciesID == b.battlePetSpeciesID
end

local function ReadAuctions()
	local key, auctions = chosen.itemKey, {}
	for index = 1, C_AuctionHouse.GetNumItemSearchResults(key) do
		local result = C_AuctionHouse.GetItemSearchResultInfo(key, index)
		if not result then
			break
		end
		local buyout = result.buyoutAmount
		auctions[index] = {
			itemID = key.itemID, name = chosen.name, id = result.auctionID, units = result.quantity, price = buyout,
			each = buyout and buyout / result.quantity, mine = result.containsOwnerItem,
		}
	end
	chosen.lots, chosen.searching = auctions, nil
	ShowChosen()
end

local function Buy()
	if not chosen or chosen.state == "quoting" or chosen.state == "buying" then
		return
	end
	local itemID = chosen.itemKey.itemID
	if chosen.commodity then
		if chosen.state == "quoted" then
			chosen.state = "buying"
			C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, chosen.quote.quantity)
		elseif chosen.expected then
			chosen.state, chosen.quote = "quoting", { quantity = Quantity(), expected = chosen.expected }
			C_AuctionHouse.StartCommoditiesPurchase(itemID, chosen.quote.quantity)
		end
	else
		local auction = chosen.auction
		if auction and auction.price and not auction.mine then
			chosen.state, chosen.bidOn = "buying", auction
			C_AuctionHouse.PlaceBid(auction.id, auction.price)
		end
	end
	ShowChosen()
end

-- The house's price for the units asked: paid at once when it is no more than the button
-- said; else shown on the button, for a second click.
local function Quoted(unit, total)
	chosen.quote.unit, chosen.quote.total = unit, total
	if total <= chosen.quote.expected then
		chosen.state = "buying"
		C_AuctionHouse.ConfirmCommoditiesPurchase(chosen.itemKey.itemID, chosen.quote.quantity)
	else
		chosen.state = "quoted"
		Status("The price rose: click Buy again to pay it.")
	end
	ShowChosen()
end

local function Bought(units, cost)
	ns.Print(("bought %d %s for %s."):format(units, chosen.row.name, W.Money(cost)))
	chosen.state, chosen.quote, chosen.bidOn = nil, nil, nil
	Status("")
	SearchChosen()
end

local function Failed(why)
	ns.Print(why)
	chosen.state, chosen.quote, chosen.bidOn = nil, nil, nil
	ShowChosen()
end

------------------------------------------------------------------------
-- Asking the house for a name
------------------------------------------------------------------------
local function KeyName(itemKey)
	local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
	return info and info.itemName or Market:ItemName(itemKey.itemID)
end

-- A row on the left for what the house found.
local function FoundRow(result)
	return { name = KeyName(result.itemKey), itemID = result.itemKey.itemID, itemKey = result.itemKey }
end

-- What a search found for an entry it was meant for: for an item, that item alone.
local function Matches(entry, result)
	if entry.itemID then
		return result.itemKey.itemID == entry.itemID
	end
	return result.itemKey.battlePetSpeciesID == 0
end

local SendBrowse, Choose

-- The house's answer to the name asked; results nil when no answer came. A name typed in the
-- search box, or an entry's that matches more than one item, lists what was found on the
-- left; an entry's own item shows its listings.
local function Answered(results)
	local asked = browse
	browse = nil
	local matches = {}
	for _, result in ipairs(results or {}) do
		if Matches(asked.entry or {}, result) then
			matches[#matches + 1] = result
		end
	end
	table.sort(matches, function(a, b)
		return (a.minPrice or 0) < (b.minPrice or 0)
	end)
	if not results then
		Status("No answer from the auction house.")
	end
	local entry = asked.entry
	if entry and not (chosen and chosen.row == entry) then
		return -- another row was chosen since
	end
	if entry and (entry.itemID or #matches <= 1) then
		if matches[1] then
			Listings(matches[1].itemKey)
		else
			chosen.none = true
			ShowChosen()
		end
		return
	end
	local rows = {}
	for index, result in ipairs(matches) do
		rows[index] = FoundRow(result)
	end
	found = { text = asked.text, rows = rows }
	if results then
		Status(#rows == 1 and "1 item found" or ("%d items found"):format(#rows))
	end
	chosen = nil
	Shopping:ShowList()
	ShowChosen()
	if #rows == 1 then
		Choose(rows[1])
	end
end

-- Asks the house for a name, once the server takes messages.
function SendBrowse()
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		browse.waiting = true -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY sends it
		return
	end
	browse.waiting, browse.sentAt = false, time()
	C_AuctionHouse.SendBrowseQuery({ searchString = browse.text, sorts = Sorts(), filters = {}, itemClassFilters = {} })
	local this = browse
	local function Check()
		if browse ~= this or not browse.sentAt then
			return
		end
		if time() - browse.sentAt >= ANSWER_WAIT then
			Answered(nil)
		else
			C_Timer.After(2, Check)
		end
	end
	C_Timer.After(2, Check)
end

local function Browse(text, entry)
	browse = { text = text, entry = entry }
	SendBrowse()
end

-- A row of the left chosen: its listings on the right, asked of the house by name first
-- when the row does not yet know its item.
function Choose(row)
	CancelQuote()
	chosen = { row = row, lots = {} }
	quantityBox:SetText(tostring(row.count or 1))
	leftList:UpdateSelection()
	Status("")
	if row.itemKey then
		Listings(row.itemKey)
	else
		Browse(row.name, row)
		ShowChosen()
	end
end

local function ChooseNone()
	CancelQuote()
	chosen = nil
	leftList:UpdateSelection()
	ShowChosen()
end

-- Searches the house for a name, as the game's Buy tab does: every item whose name has it
-- is listed on the left, to choose from.
function Shopping:SearchFor(text)
	text = (text or ""):match("^%s*(.-)%s*$")
	if text == "" then
		return
	end
	found = { text = text, rows = {} }
	Browse(text, nil)
	Status("")
	Shopping:ShowList()
	ChooseNone()
end

------------------------------------------------------------------------
-- The left: the list, or what a search found
------------------------------------------------------------------------
local function LeftValue(row, key)
	if key == "name" then
		return row.name:lower()
	end
	return row.count
end

-- The entries of the list shown, or what the name searched for found; returns them as sorted.
function Shopping:ShowList()
	local shown = {}
	for index, row in ipairs(found and found.rows or List(CurrentName())) do
		shown[index] = row
	end
	W.Sort(leftList, shown, LeftValue)
	leftList:SetEntries(shown)
	local message
	if found then
		message = #shown == 0 and (browse and "Searching..." or "None found.") or nil
	elseif #shown == 0 then
		message = "Add items below, or right-click rows in the Tradewinds window."
	end
	leftList:SetMessage(message)
	listDropdown:GenerateMenu()
	return shown
end

-- Shows the list called `name`, what was searched for gone; returns its entries as sorted.
local function ShowListNamed(name)
	ns.db.shopping.current = name
	found = nil
	if searchBox then
		searchBox:SetText("")
	end
	return Shopping:ShowList()
end

-- Makes the list called `name` hold just these, and the one shown:
-- wanted = { { name, count, item id }, ... }, count nil when any amount will do.
function Shopping:SetList(name, wanted)
	local list = List(name)
	wipe(list)
	for _, want in ipairs(wanted) do
		list[#list + 1] = { name = want[1], count = want[2], itemID = want[3] or Market:ItemNamed(want[1]) or nil }
	end
	ns.db.shopping.current = name
	if page and page:IsShown() then
		ShowListNamed(name)
	end
end

-- Opens the Shopping page on a list, its first entry chosen; false away from the auction house.
function Shopping:Open(name)
	ns.db.shopping.current = name
	if not Pages:Show(Pages.SHOPPING) then
		return false
	end
	local first = ShowListNamed(name)[1]
	if first then
		Choose(first)
	else
		ChooseNone()
	end
	return true
end

local function AddTyped()
	local text = addBox:GetText():match("^%s*(.-)%s*$")
	if text == "" then
		return
	end
	local name, count = text:match("^(.-)%s+[xX](%d+)$")
	name = name or text
	local list = List(CurrentName())
	list[#list + 1] = { name = name, count = tonumber(count), itemID = Market:ItemNamed(name) or nil }
	addBox:SetText("")
	ShowListNamed(CurrentName())
end

StaticPopupDialogs["TRADEWINDS_NEW_SHOPPING_LIST"] = {
	text = "Name of the new shopping list",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = 1,
	maxLetters = 40,
	OnShow = function(dialog)
		dialog:GetEditBox():SetText("")
		dialog:GetEditBox():SetFocus()
	end,
	OnAccept = function(dialog)
		local name = dialog:GetEditBox():GetText():match("^%s*(.-)%s*$")
		if name ~= "" then
			List(name)
			ShowListNamed(name)
			ChooseNone()
		end
	end,
	EditBoxOnEnterPressed = function(editBox)
		StaticPopupDialogs.TRADEWINDS_NEW_SHOPPING_LIST.OnAccept(editBox:GetParent())
		editBox:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = StaticPopup_StandardEditBoxOnEscapePressed,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

local function BuildListMenu(_, root)
	for _, name in ipairs(SortedNames()) do
		root:CreateRadio(name, function()
			return not found and CurrentName() == name
		end, function()
			ShowListNamed(name)
			ChooseNone()
		end)
	end
	root:CreateDivider()
	root:CreateButton("New list...", function()
		StaticPopup_Show("TRADEWINDS_NEW_SHOPPING_LIST")
	end)
	root:CreateButton("Delete this list", function()
		ns.db.shopping.lists[CurrentName()] = nil
		ShowListNamed(SortedNames()[1])
		ChooseNone()
	end)
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local function ItemTooltip(owner, itemID)
	if not itemID or itemID == 0 then
		return
	end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(itemID)
	GameTooltip:Show()
end

local function BuildLeft()
	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -62)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", 8 + LEFT_WIDTH, BOTTOM)
	local hidden = {}
	leftList = W.CreateList({
		parent = page, inset = inset, sortKey = "name",
		columns = {
			{ key = "name", label = "Item", width = LEFT_WIDTH - 72, left = true },
			{ key = "count", label = "Buy", width = 44, tip = "How many the list asks for." },
		},
		hidden = function()
			return hidden
		end,
		item = function(row)
			return row.itemID
		end,
		fill = function(cells, row)
			cells[1]:SetText(row.itemID and W.ColoredItemName(row.itemID, row.name) or row.name)
			cells[2]:SetText(row.count and tostring(row.count) or DASH)
		end,
		tooltip = function(owner, row)
			ItemTooltip(owner, row.itemID)
		end,
		select = Choose,
		isSelected = function(row)
			return chosen ~= nil and chosen.row == row
		end,
		-- Right-click takes an entry off the list, or puts what a search found on it.
		rightClick = function(row)
			local list = List(CurrentName())
			if found then
				list[#list + 1] = { name = row.name, itemID = row.itemID }
				ns.Print(("%s added to %s."):format(row.name, CurrentName()))
				return
			end
			for index, held in ipairs(list) do
				if held == row then
					table.remove(list, index)
					break
				end
			end
			if chosen and chosen.row == row then
				ChooseNone()
			end
			Shopping:ShowList()
		end,
		onSort = function()
			Shopping:ShowList()
		end,
	})
	leftList.descending = false

	addBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	addBox:SetSize(LEFT_WIDTH - 66, 20)
	addBox:SetPoint("LEFT", page, "BOTTOMLEFT", 16, ROW_Y)
	addBox:SetAutoFocus(false)
	addBox:SetScript("OnEnterPressed", AddTyped)
	addBox:SetScript("OnEnter", function(self)
		W.ShowTip(self, "Add an item", "Its name, and \" x20\" for a count.")
	end)
	addBox:SetScript("OnLeave", GameTooltip_Hide)
	local add = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	add:SetSize(56, 22)
	add:SetPoint("LEFT", addBox, "RIGHT", 4, 0)
	add:SetText("Add")
	add:SetScript("OnClick", AddTyped)
end

local function BuildListings()
	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "TOPLEFT", 16 + LEFT_WIDTH, -62)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -8, BOTTOM)
	local hidden = {}
	lotList = W.CreateList({
		parent = page, inset = inset, sortKey = "each",
		columns = {
			{ key = "name", label = "Item", width = 190, left = true },
			{ key = "each", label = "Each", width = 90 },
			{ key = "units", label = "Units", width = 80 },
			{ key = "mine", label = "Yours", width = 60, tip = "Whether any at this price is yours." },
			{ key = "price", label = "Total", width = 100 },
		},
		hidden = function()
			return hidden
		end,
		item = function(lot)
			return lot.itemID
		end,
		fill = function(cells, lot)
			cells[1]:SetText(W.ColoredItemName(lot.itemID, lot.name))
			cells[2]:SetText(W.ShortMoney(lot.each))
			cells[3]:SetText(FormatLargeNumber(lot.units))
			cells[4]:SetText(lot.mine and "Yes" or "No")
			cells[5]:SetText(W.ShortMoney(lot.price))
		end,
		tooltip = function(owner, lot)
			ItemTooltip(owner, lot.itemID)
		end,
		-- Gear is bought an auction at a time; a commodity's cheapest units go first.
		select = function(lot)
			if chosen and not chosen.commodity and chosen.state ~= "buying" then
				chosen.auction = lot
				lotList:UpdateSelection()
				ShowChosen()
			end
		end,
		-- Marked: the auction chosen, or the listings the units set come from.
		isSelected = function(lot)
			if not chosen then
				return false
			end
			if chosen.commodity then
				return (lot.take or 0) > 0
			end
			return chosen.auction == lot
		end,
		onSort = ShowChosen,
	})
	lotList.descending = false

	-- Under the listings, on the add box's row: Quantity, Unit Price and Total Price, as the
	-- game's buy frame words them, each label with its amount after it, then the button.
	local function Label(text, anchor, gap)
		local label = page:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		if anchor then
			label:SetPoint("LEFT", anchor, "RIGHT", gap, 0)
		else
			label:SetPoint("LEFT", page, "BOTTOMLEFT", 22 + LEFT_WIDTH, ROW_Y)
		end
		label:SetText(text)
		return label
	end
	local function Value(label, width)
		local value = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		value:SetPoint("LEFT", label, "RIGHT", 6, 0)
		value:SetWidth(width)
		value:SetJustifyH("LEFT")
		value:SetWordWrap(false)
		return value
	end
	local quantityLabel = Label(AUCTION_HOUSE_QUANTITY_LABEL)
	quantityValue = Value(quantityLabel, 50)
	quantityBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	quantityBox:SetSize(50, 20)
	quantityBox:SetPoint("LEFT", quantityLabel, "RIGHT", 12, 0)
	quantityBox:SetAutoFocus(false)
	quantityBox:SetNumeric(true)
	quantityBox:SetMaxLetters(6)
	quantityBox:HookScript("OnTextChanged", function(_, byUser)
		if byUser and chosen then
			CancelQuote()
			Status("")
			ShowChosen()
		end
	end)
	unitValue = Value(Label(AUCTION_HOUSE_UNIT_PRICE_LABEL, quantityBox, 16), 80)
	totalValue = Value(Label(AUCTION_HOUSE_TOTAL_PRICE_LABEL, unitValue, 10), 80)

	buyButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	buyButton:SetSize(100, 22)
	buyButton:SetPoint("RIGHT", page, "BOTTOMRIGHT", -12, ROW_Y)
	buyButton:SetScript("OnClick", Buy)
end

function Shopping:Build(parent)
	page = parent
	-- Over the list: which list.
	listDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	listDropdown:SetWidth(158)
	listDropdown:SetPoint("TOPLEFT", 70, -30)
	listDropdown:SetupMenu(BuildListMenu)
	listDropdown:SetDefaultText("Search results")

	-- Over the listings: the game's own search box, for any name.
	searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(220, 22)
	searchBox:SetPoint("TOPLEFT", page, "TOPLEFT", 22 + LEFT_WIDTH, -30)
	searchBox:HookScript("OnEnterPressed", function(self)
		self:ClearFocus()
		Shopping:SearchFor(self:GetText())
	end)
	-- Cleared, the list is back.
	searchBox:HookScript("OnTextChanged", function(self)
		if found and self:GetText() == "" then
			ShowListNamed(CurrentName())
			ChooseNone()
		end
	end)
	local searchButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	searchButton:SetSize(80, 22)
	searchButton:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
	searchButton:SetText("Search")
	searchButton:SetScript("OnClick", function()
		searchBox:ClearFocus()
		Shopping:SearchFor(searchBox:GetText())
	end)

	statusText = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	statusText:SetPoint("LEFT", searchButton, "RIGHT", 12, 0)

	BuildLeft()
	BuildListings()
	ShowChosen()
end

function Shopping:SetShown(shown)
	if not page then
		return
	end
	if not shown then
		CancelQuote()
	end
	page:SetShown(shown)
	if shown then
		self:ShowList()
	end
end

Pages:Register(Pages.SHOPPING, Shopping)

local events = CreateFrame("Frame")
for _, event in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_FAILURE",
	"AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "ITEM_KEY_ITEM_INFO_RECEIVED", "COMMODITY_SEARCH_RESULTS_UPDATED",
	"ITEM_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
	"COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
	"AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_CLOSED" }) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "AUCTION_HOUSE_CLOSED" then
		browse, chosen = nil, nil
		return
	end
	if browse and browse.sentAt then
		if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
			Answered(C_AuctionHouse.GetBrowseResults())
		elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
			Answered(nil)
		end
	elseif browse and browse.waiting and event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
		SendBrowse()
	end
	if not chosen or not chosen.itemKey then
		return
	end
	local itemKey = chosen.itemKey
	if event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
		if chosen.awaitingInfo and arg1 == itemKey.itemID then
			Listings(itemKey)
		end
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		if chosen.commodity and arg1 == itemKey.itemID then
			ReadLots()
		end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		if chosen.commodity == false and SameKey(arg1, itemKey) then
			ReadAuctions()
		end
	elseif event == "COMMODITY_PRICE_UPDATED" then
		if chosen.state == "quoting" then
			Quoted(arg1, arg2)
		end
	elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
		if chosen.state == "quoting" then
			Failed("no price for that many: fewer are up now.")
		end
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
		if chosen.state == "buying" and chosen.quote then
			Bought(chosen.quote.quantity, chosen.quote.total)
		end
	elseif event == "COMMODITY_PURCHASE_FAILED" then
		if chosen.state == "buying" then
			Failed("the purchase failed.")
		end
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
		if chosen.bidOn and arg1 == chosen.bidOn.id then
			Bought(chosen.bidOn.units, chosen.bidOn.price)
		end
	elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
		if chosen.bidOn then
			chosen.state, chosen.bidOn = nil, nil
			ShowChosen()
		end
	end
end)
