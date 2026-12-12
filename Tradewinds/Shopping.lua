-- The Shopping page at the auction house: a search box for any name, as the game's Buy tab
-- has, and lists of what to buy, searched one item after another, with each one's cheapest
-- unit against its usual price. A row chosen lists what is up for it, to buy from. A list holds items by name, each with the count wanted; the
-- one called Tradewinds (ns.SHOPPING_LIST) is what a right-click on a row of the window
-- fills. An item the data knows is matched by its id; a name it does not know is searched
-- as typed, and every item the house finds for it is a row.
local _, ns = ...
local Market, Tooltip, W, Pages = ns.Market, ns.Tooltip, ns.Widgets, ns.AuctionPages

local Shopping = {}
ns.Shopping = Shopping

-- How long the server may take over one search before it is passed over.
local ANSWER_WAIT = 10
local BUY_HEIGHT = 150
local LEFT_WIDTH = 228
local LOTS_WIDTH = 300
local DASH = W.DASH

local page, listDropdown, statusText, entryList, resultList, lotList
local nameText, quantityLabel, quantityBox, buyButton, infoText, addBox, searchBox
local search -- the search under way: { entries, index, rows, sentAt, waiting, typed }
local rows = {} -- the results shown
local chosen -- the result row chosen: { row, commodity, lots, state, quote, auction, bidOn }

local function Sorts()
	return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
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
		Shopping:ShowList()
	end
end

-- Opens the Shopping page on a list and searches it; false away from the auction house.
function Shopping:Open(name)
	ns.db.shopping.current = name
	if not Pages:Show(Pages.SHOPPING) then
		return false
	end
	self:Search()
	return true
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

local function Status(text)
	statusText:SetText(text or "")
end

------------------------------------------------------------------------
-- What is listed
------------------------------------------------------------------------
local function OpenHouse()
	return Tooltip:OpenHouse()
end

local function KeyName(itemKey)
	local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
	return info and info.itemName or Market:ItemName(itemKey.itemID)
end

-- A row of what the house has for an entry.
local function ResultRow(entry, result)
	local itemID = result.itemKey.itemID
	local usual = Market:UsualIn(OpenHouse(), itemID)
	return {
		entry = entry, itemKey = result.itemKey, itemID = itemID, name = KeyName(result.itemKey), price = result.minPrice,
		listed = result.totalQuantity, usual = usual, mine = result.containsOwnerItem,
	}
end

-- What a search found for an entry it was meant for: for an item, that item alone.
local function Matches(entry, result)
	if entry.itemID then
		return result.itemKey.itemID == entry.itemID
	end
	return result.itemKey.battlePetSpeciesID == 0
end

-- "-12%" in green, "+35%" in red: buying under the usual price is the good side.
local function Versus(share)
	return W.SignedPercent(share, true)
end

local function RowValue(row, key)
	if key == "name" then
		return row.name:lower()
	elseif key == "count" then
		return row.entry.count
	elseif key == "listed" then
		return row.listed
	elseif key == "price" then
		return row.price
	elseif key == "usual" then
		return row.usual
	elseif key == "versus" then
		return row.price and row.usual and row.usual > 0 and row.price / row.usual - 1 or nil
	end
end

local function ShowRows()
	local shown = {}
	for index, row in ipairs(rows) do
		shown[index] = row
	end
	W.Sort(resultList, shown, RowValue)
	resultList:SetEntries(shown)
	resultList:SetMessage(#shown == 0 and not search and "Search for an item, or pick a list and press Search list."
		or nil)
end

local Send

local function Finish()
	local found = 0
	for _, row in ipairs(search.rows) do
		if row.price then
			found = found + 1
		end
	end
	if search.typed then
		Status(found == 1 and "1 item found" or ("%d items found"):format(found))
	else
		Status(("%d of %d listed"):format(found, #search.rows))
	end
	search = nil
	ShowRows()
end

-- The server's answer to the entry searched: its rows, or one saying none is listed.
-- results nil: no answer came.
local function Collect(results)
	local entry = search.entries[search.index]
	local found = false
	for _, result in ipairs(results or {}) do
		if Matches(entry, result) then
			found = true
			table.insert(search.rows, ResultRow(entry, result))
		end
	end
	if not found then
		table.insert(search.rows, {
			entry = entry, itemID = entry.itemID, name = entry.itemID and Market:ItemName(entry.itemID) or entry.name,
			listed = results and 0 or nil, usual = entry.itemID and Market:UsualIn(OpenHouse(), entry.itemID),
		})
	end
	search.sentAt = nil
	rows = search.rows
	search.index = search.index + 1
	if search.index > #search.entries then
		Finish()
	else
		ShowRows()
		Send()
	end
end

-- Asks for the entry next in turn, once the server takes messages.
function Send()
	local entry = search.entries[search.index]
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		search.waiting = true -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY sends it
		return
	end
	search.waiting = false
	search.sentAt = time()
	Status(search.typed and "Searching..." or ("Searching %d of %d..."):format(search.index, #search.entries))
	C_AuctionHouse.SendBrowseQuery({ searchString = entry.name, sorts = Sorts(), filters = {}, itemClassFilters = {} })
	local this, index = search, search.index
	local function Check()
		if search ~= this or search.index ~= index or not search.sentAt then
			return
		end
		if time() - search.sentAt >= ANSWER_WAIT then
			Collect(nil)
		else
			C_Timer.After(2, Check)
		end
	end
	C_Timer.After(2, Check)
end

local CancelQuote, ShowChosen

-- Searches entries one after another; typed, one name typed in the search box.
local function Start(entries, typed)
	CancelQuote()
	chosen, rows = nil, {}
	if #entries == 0 then
		search = nil
		Status("This list is empty.")
	else
		search = { entries = entries, index = 1, rows = {}, typed = typed }
		Send()
	end
	ShowRows()
	ShowChosen()
end

-- Searches every entry of the list shown.
function Shopping:Search()
	local entries = {}
	for index, entry in ipairs(List(CurrentName())) do
		entries[index] = entry
	end
	Start(entries, false)
end

-- Searches the house for a name, as the game's Buy tab does: every item whose name has it is
-- a row, not only the one the data knows by that name.
function Shopping:SearchFor(text)
	text = (text or ""):match("^%s*(.-)%s*$")
	if text ~= "" then
		Start({ { name = text } }, true)
	end
end

------------------------------------------------------------------------
-- Buying
------------------------------------------------------------------------
function CancelQuote()
	if chosen and chosen.state == "quoting" or chosen and chosen.state == "quoted" then
		C_AuctionHouse.CancelCommoditiesPurchase()
		chosen.state, chosen.quote = nil, nil
	end
end

local function Quantity()
	return math.max(0, tonumber(quantityBox:GetText()) or 0)
end

-- What `quantity` units of a commodity cost from its cheapest lots, as loaded; nil when
-- fewer are loaded. The house sells nobody their own.
local function Estimate(lots, quantity)
	local cheapest = {}
	for index, lot in ipairs(lots) do
		cheapest[index] = lot
	end
	table.sort(cheapest, function(a, b)
		return a.each < b.each
	end)
	local left, cost = quantity, 0
	for _, lot in ipairs(cheapest) do
		local units = lot.units - (lot.own or 0)
		if units > 0 then
			local take = math.min(units, left)
			cost, left = cost + take * lot.each, left - take
			if left == 0 then
				return cost
			end
		end
	end
end

local function Warnings(itemID, quantity, unitPrice)
	if not ns.db.options.buyWarning or not unitPrice then
		return ""
	end
	local lines = Tooltip:BuyWarnings(itemID, quantity, unitPrice)
	return #lines > 0 and "\n" .. RED_FONT_COLOR:WrapTextInColorCode(table.concat(lines, "\n")) or ""
end

local function LotValue(lot, key)
	if key == "name" or key == "seller" then
		return lot.seller:lower()
	end
	return lot[key]
end

-- The chosen row's listings, and what buying from them would take.
function ShowChosen()
	local row = chosen and chosen.row
	if chosen then
		W.Sort(lotList, chosen.lots, LotValue)
	end
	lotList:SetEntries(chosen and chosen.lots or {}, true)
	lotList:SetMessage(row and not row.itemKey and "None listed." or nil)
	nameText:SetText(row and W.ColoredItemName(row.itemID or 0, row.name) or "Choose an item above.")
	local commodity = chosen ~= nil and chosen.commodity == true
	quantityLabel:SetShown(commodity)
	quantityBox:SetShown(commodity)
	buyButton:SetShown(row ~= nil and row.itemKey ~= nil)
	if not row or not row.itemKey then
		infoText:SetText("")
		return
	end
	local state = chosen.state
	if commodity then
		local quantity = Quantity()
		if state == "quoting" then
			buyButton:SetText("Getting price...")
			buyButton:Disable()
			infoText:SetText("")
		elseif state == "quoted" then
			buyButton:SetText("Buy for " .. W.Money(chosen.quote.total))
			buyButton:Enable()
			infoText:SetText(("%d at %s each"):format(chosen.quote.quantity, W.Money(chosen.quote.unit))
				.. Warnings(row.itemID, chosen.quote.quantity, chosen.quote.unit))
		elseif state == "buying" then
			buyButton:SetText("Buying...")
			buyButton:Disable()
		else
			buyButton:SetText("Buy")
			buyButton:SetEnabled(quantity > 0)
			local cost = quantity > 0 and Estimate(chosen.lots, quantity)
			infoText:SetText(cost and ("About %s, %s each"):format(W.Money(cost), W.Money(cost / quantity))
				.. Warnings(row.itemID, quantity, cost / quantity) or "")
		end
	else
		local auction = chosen.auction
		if state == "buying" then
			buyButton:SetText("Buying...")
			buyButton:Disable()
		elseif auction and auction.price then
			buyButton:SetText("Buy out " .. W.Money(auction.price))
			buyButton:SetEnabled(not auction.mine)
		else
			buyButton:SetText("Buy out")
			buyButton:Disable()
		end
		infoText:SetText(auction and auction.price and Warnings(row.itemID, auction.units, auction.each):gsub("^\n", "")
			or "Choose a listing.")
	end
end

-- Asks for every listing of the chosen item.
local function SearchChosen()
	chosen.lots, chosen.auction = {}, nil
	C_AuctionHouse.SendSearchQuery(chosen.row.itemKey, Sorts(), false)
	ShowChosen()
end

local function Choose(row)
	CancelQuote()
	chosen = { row = row, lots = {} }
	quantityBox:SetText(tostring(row.entry.count or 1))
	resultList:UpdateSelection()
	if row.itemKey then
		local info = C_AuctionHouse.GetItemKeyInfo(row.itemKey)
		if info then
			chosen.commodity = info.isCommodity
			SearchChosen()
			return
		end
		chosen.awaitingInfo = true -- ITEM_KEY_ITEM_INFO_RECEIVED
	end
	ShowChosen()
end

local function ReadLots()
	local itemID, lots = chosen.row.itemID, {}
	for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
		local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
		if not result then
			break
		end
		lots[index] = {
			itemID = itemID, seller = result.containsOwnerItem and "Yours" or result.owners[1] or "", units = result.quantity,
			own = result.numOwnerItems, each = result.unitPrice, price = result.unitPrice * result.quantity,
		}
	end
	chosen.lots = lots
	ShowChosen()
end

local function SameKey(a, b)
	return a.itemID == b.itemID and a.itemLevel == b.itemLevel and a.itemSuffix == b.itemSuffix
		and a.battlePetSpeciesID == b.battlePetSpeciesID
end

local function ReadAuctions()
	local key, auctions = chosen.row.itemKey, {}
	for index = 1, C_AuctionHouse.GetNumItemSearchResults(key) do
		local result = C_AuctionHouse.GetItemSearchResultInfo(key, index)
		if not result then
			break
		end
		local buyout = result.buyoutAmount
		auctions[index] = {
			itemID = key.itemID, id = result.auctionID, seller = result.containsOwnerItem and "Yours" or result.owners[1] or "",
			units = result.quantity, price = buyout, each = buyout and buyout / result.quantity, mine = result.containsOwnerItem,
		}
	end
	chosen.lots = auctions
	ShowChosen()
end

local function Buy()
	if not chosen or chosen.state == "quoting" or chosen.state == "buying" then
		return
	end
	local itemID = chosen.row.itemID
	if chosen.commodity then
		if chosen.state == "quoted" then
			chosen.state = "buying"
			C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, chosen.quote.quantity)
		elseif Quantity() > 0 then
			chosen.state, chosen.quote = "quoting", { quantity = Quantity() }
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

local function Bought(units, cost)
	ns.Print(("bought %d %s for %s."):format(units, chosen.row.name, W.Money(cost)))
	chosen.state, chosen.quote, chosen.bidOn = nil, nil, nil
	SearchChosen()
end

local function Failed(why)
	ns.Print(why)
	chosen.state, chosen.quote, chosen.bidOn = nil, nil, nil
	ShowChosen()
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
-- The entries of the list shown.
function Shopping:ShowList()
	local shown = {}
	for index, entry in ipairs(List(CurrentName())) do
		shown[index] = entry
	end
	W.Sort(entryList, shown, function(entry, key)
		if key == "name" then
			return entry.name:lower()
		end
		return entry.count
	end)
	entryList:SetEntries(shown)
	entryList:SetMessage(#shown == 0 and "Add items below, or right-click rows in the Tradewinds window." or nil)
	listDropdown:GenerateMenu()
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
	Shopping:ShowList()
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
			ns.db.shopping.current = name
			Shopping:ShowList()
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
			return CurrentName() == name
		end, function()
			ns.db.shopping.current = name
			Shopping:ShowList()
		end)
	end
	root:CreateDivider()
	root:CreateButton("New list...", function()
		StaticPopup_Show("TRADEWINDS_NEW_SHOPPING_LIST")
	end)
	root:CreateButton("Delete this list", function()
		ns.db.shopping.lists[CurrentName()] = nil
		ns.db.shopping.current = SortedNames()[1]
		Shopping:ShowList()
	end)
end

local function ItemTooltip(owner, itemID)
	if not itemID or itemID == 0 then
		return
	end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(itemID)
	GameTooltip:Show()
end

local function BuildEntries()
	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -62)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", 8 + LEFT_WIDTH, 58)
	local hidden = {}
	entryList = W.CreateList({
		parent = page, inset = inset, sortKey = "name",
		columns = {
			{ key = "name", label = "Item", width = LEFT_WIDTH - 72, left = true },
			{ key = "count", label = "Buy", width = 44, tip = "How many the list asks for." },
		},
		hidden = function()
			return hidden
		end,
		item = function(entry)
			return entry.itemID
		end,
		fill = function(cells, entry)
			cells[1]:SetText(entry.itemID and W.ColoredItemName(entry.itemID, entry.name) or entry.name)
			cells[2]:SetText(entry.count and tostring(entry.count) or DASH)
		end,
		tooltip = function(row, entry)
			ItemTooltip(row, entry.itemID)
		end,
		-- Right-click takes an entry off the list.
		rightClick = function(entry)
			local list = List(CurrentName())
			for index, held in ipairs(list) do
				if held == entry then
					table.remove(list, index)
					break
				end
			end
			Shopping:ShowList()
		end,
		onSort = function()
			Shopping:ShowList()
		end,
	})
	entryList.descending = false

	addBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	addBox:SetSize(LEFT_WIDTH - 66, 20)
	addBox:SetPoint("TOPLEFT", inset, "BOTTOMLEFT", 8, -4)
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

local function BuildResults()
	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "TOPLEFT", 16 + LEFT_WIDTH, -62)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -8, 58 + BUY_HEIGHT)
	local hidden = {}
	resultList = W.CreateList({
		parent = page, inset = inset, sortKey = "versus",
		columns = {
			{ key = "name", label = "Item", width = 224, left = true },
			{ key = "count", label = "Buy", width = 40, tip = "How many the list asks for." },
			{ key = "listed", label = "Listed", width = 56 },
			{ key = "price", label = "Price", width = 64, tip = "Cheapest unit up now." },
			{ key = "usual", label = "Usual", width = 64, tip = "Its usual price in this house." },
			{ key = "versus", label = "vs usual", width = 64 },
		},
		hidden = function()
			return hidden
		end,
		item = function(row)
			return row.itemID
		end,
		fill = function(cells, row)
			cells[1]:SetText(row.itemID and W.ColoredItemName(row.itemID, row.name) or row.name)
			cells[2]:SetText(row.entry.count and tostring(row.entry.count) or DASH)
			cells[3]:SetText(row.listed and FormatLargeNumber(row.listed) or DASH)
			cells[4]:SetText(row.price and W.ShortMoney(row.price) or GRAY_FONT_COLOR:WrapTextInColorCode("none"))
			cells[5]:SetText(W.ShortMoney(row.usual))
			cells[6]:SetText(Versus(RowValue(row, "versus")))
		end,
		tooltip = function(row, entry)
			ItemTooltip(row, entry.itemID)
		end,
		select = Choose,
		isSelected = function(row)
			return chosen ~= nil and chosen.row == row
		end,
		onSort = ShowRows,
	})
	resultList.descending = false
end

local function BuildBuy()
	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", page, "BOTTOMLEFT", 16 + LEFT_WIDTH, 54 + BUY_HEIGHT)
	inset:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", 16 + LEFT_WIDTH + LOTS_WIDTH, 30)
	local hidden = {}
	lotList = W.CreateList({
		parent = page, inset = inset, sortKey = "each",
		columns = {
			{ key = "seller", label = "Seller", width = 110, left = true },
			{ key = "units", label = "Units", width = 50 },
			{ key = "each", label = "Each", width = 56 },
			{ key = "price", label = "Price", width = 60 },
		},
		hidden = function()
			return hidden
		end,
		item = function(lot)
			return lot.itemID
		end,
		fill = function(cells, lot)
			cells[1]:SetText(lot.seller)
			cells[2]:SetText(FormatLargeNumber(lot.units))
			cells[3]:SetText(W.ShortMoney(lot.each))
			cells[4]:SetText(W.ShortMoney(lot.price))
		end,
		tooltip = function() end,
		-- Only an item's own auctions are bought one by one; a commodity's cheapest go first.
		select = function(lot)
			if chosen and not chosen.commodity and chosen.state ~= "buying" then
				chosen.auction = lot
				lotList:UpdateSelection()
				ShowChosen()
			end
		end,
		isSelected = function(lot)
			return chosen ~= nil and chosen.auction == lot
		end,
		onSort = ShowChosen,
	})
	lotList.descending = false

	-- What to buy, at the right of the listings.
	nameText = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	nameText:SetPoint("TOPLEFT", inset, "TOPRIGHT", 14, -8)
	nameText:SetWidth(220)
	nameText:SetJustifyH("LEFT")
	nameText:SetWordWrap(false)

	quantityLabel = page:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	quantityLabel:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 0, -12)
	quantityLabel:SetText("Units")
	quantityBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	quantityBox:SetSize(60, 20)
	quantityBox:SetPoint("LEFT", quantityLabel, "RIGHT", 10, 0)
	quantityBox:SetAutoFocus(false)
	quantityBox:SetNumeric(true)
	quantityBox:SetMaxLetters(6)
	quantityBox:HookScript("OnTextChanged", function(_, byUser)
		if byUser and chosen then
			CancelQuote()
			ShowChosen()
		end
	end)

	buyButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	buyButton:SetSize(200, 22)
	buyButton:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 0, -38)
	buyButton:SetMotionScriptsWhileDisabled(true)
	buyButton:SetScript("OnClick", Buy)

	infoText = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	infoText:SetPoint("TOPLEFT", buyButton, "BOTTOMLEFT", 0, -6)
	infoText:SetWidth(220)
	infoText:SetJustifyH("LEFT")
	infoText:SetJustifyV("TOP")
end

function Shopping:Build(parent)
	page = parent
	-- Over the lists: which list, and searching it.
	listDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	listDropdown:SetWidth(130)
	listDropdown:SetPoint("TOPLEFT", 70, -30)
	listDropdown:SetupMenu(BuildListMenu)

	local listButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	listButton:SetSize(90, 22)
	listButton:SetPoint("LEFT", listDropdown, "RIGHT", 6, 0)
	listButton:SetText("Search list")
	listButton:SetScript("OnClick", function()
		Shopping:Search()
	end)

	-- Over the results: the game's own search box, for any name.
	searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(200, 22)
	searchBox:SetPoint("LEFT", listButton, "RIGHT", 16, 0)
	searchBox:HookScript("OnEnterPressed", function(self)
		self:ClearFocus()
		Shopping:SearchFor(self:GetText())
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

	BuildEntries()
	BuildResults()
	BuildBuy()
	ShowRows()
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
		search, chosen = nil, nil
		return
	end
	if search and search.sentAt then
		if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
			Collect(C_AuctionHouse.GetBrowseResults())
		elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
			Collect(nil)
		end
	elseif search and search.waiting and event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
		Send()
	end
	if not chosen then
		return
	end
	local row = chosen.row
	if event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
		if chosen.awaitingInfo and arg1 == row.itemID then
			chosen.awaitingInfo = nil
			Choose(row)
		end
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		if chosen.commodity and arg1 == row.itemID then
			ReadLots()
		end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		if chosen.commodity == false and SameKey(arg1, row.itemKey) then
			ReadAuctions()
		end
	elseif event == "COMMODITY_PRICE_UPDATED" then
		if chosen.state == "quoting" then
			chosen.state, chosen.quote.unit, chosen.quote.total = "quoted", arg1, arg2
			ShowChosen()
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
