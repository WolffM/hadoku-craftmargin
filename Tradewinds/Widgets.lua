-- What both pages of the window are built from: number formatting, and a sortable list
-- made of the same templates as the game's own auction house.
local _, ns = ...
local Market = ns.Market

local W = {}
ns.Widgets = W

W.ROW_HEIGHT = 20
W.HEADER_HEIGHT = 19
W.SCROLLBAR_SPACE = 24
W.DASH = "|cff808080-|r"
local DASH = W.DASH

------------------------------------------------------------------------
-- Formatting
------------------------------------------------------------------------
function W.Money(copper)
	if not copper then
		return DASH
	end
	return GetMoneyString(math.floor(math.abs(copper) + 0.5), true)
end

function W.SignedMoney(copper)
	if not copper then
		return DASH
	end
	if copper < 0 then
		return RED_FONT_COLOR:WrapTextInColorCode("-" .. W.Money(copper))
	end
	return GREEN_FONT_COLOR:WrapTextInColorCode(W.Money(copper))
end

-- The coin icon the game's own money text puts after an amount, or its letter in
-- colorblind mode (GetMoneyString's way).
local function Coin(name)
	if CVarCallbackRegistry:GetCVarValueBool("colorblindMode") or ENABLE_COLORBLIND_MODE == "1" then
		return _G[name .. "_AMOUNT_SYMBOL"]
	end
	return _G[name .. "_AMOUNT_TEXTURE"]:format(0, 0, 0):sub(2)
end

-- An amount in its highest coin with one decimal, for a list's narrow columns: 12.3 gold,
-- 45.6 silver, 78 copper; from 100 of a coin, whole and with thousands separated.
local function Amount(value, coin)
	local text = value >= 99.95 and FormatLargeNumber(math.floor(value + 0.5)) or ("%.1f"):format(value):gsub("%.0$", "")
	return text .. Coin(coin)
end

function W.ShortMoney(copper)
	if not copper then
		return DASH
	end
	copper = math.floor(math.abs(copper) + 0.5)
	if copper >= 9995 then
		return Amount(copper / 10000, "GOLD")
	elseif copper >= 100 then
		return Amount(copper / 100, "SILVER")
	end
	return copper .. Coin("COPPER")
end

function W.ShortSignedMoney(copper)
	if not copper then
		return DASH
	end
	if copper < 0 then
		return RED_FONT_COLOR:WrapTextInColorCode("-" .. W.ShortMoney(copper))
	end
	return GREEN_FONT_COLOR:WrapTextInColorCode(W.ShortMoney(copper))
end

function W.Percent(share)
	if not share then
		return DASH
	end
	local color = share < 0 and RED_FONT_COLOR or GREEN_FONT_COLOR
	return color:WrapTextInColorCode(("%d%%"):format(share * 100 + (share < 0 and -0.5 or 0.5)))
end

-- A change as a signed percent, "+35%" or "-12%": green on the good side, red on the other.
-- Above is good unless lowIsGood (buying under a price, say).
function W.SignedPercent(share, lowIsGood)
	if not share then
		return DASH
	end
	local color = (share < 0) == (lowIsGood == true) and GREEN_FONT_COLOR or RED_FONT_COLOR
	return color:WrapTextInColorCode(("%+d%%"):format(share * 100 + (share < 0 and -0.5 or 0.5)))
end

function W.PerDay(sold)
	if not sold then
		return DASH
	end
	return sold < 10 and ("%.1f"):format(sold) or FormatLargeNumber(math.floor(sold + 0.5))
end

function W.ColoredItemName(itemID, name)
	local quality = ITEM_QUALITY_COLORS[Market:ItemQuality(itemID)] or ITEM_QUALITY_COLORS[1]
	return quality.color:WrapTextInColorCode(name or Market:ItemName(itemID))
end

function W.SetAtlasIfPresent(texture, atlas, useAtlasSize)
	if C_Texture.GetAtlasInfo(atlas) then
		texture:SetAtlas(atlas, useAtlasSize)
		return true
	end
	return false
end

-- Shift-click puts the item's link into chat, as everywhere else in the game.
-- item: an item id, or the item string of a variant; nil for a row whose item is not known.
function W.HandleItemModifiedClick(item)
	if not item or not IsModifiedClick() then
		return false
	end
	local link = select(2, C_Item.GetItemInfo(item))
	return link ~= nil and HandleModifiedItemClick(link)
end

-- What to put on the shopping list for one item: { name, count, item id }, or nil while the
-- game has not loaded its name (it is asked for, so the next click finds it).
function W.ShoppingItem(itemID, count)
	local name = Market:KnownItemName(itemID)
	if not name then
		C_Item.RequestLoadItemDataByID(itemID)
		return nil
	end
	return { name, count, itemID }
end

-- One item to shop for, by its name when the row knows it: { { name, nil, item id } }, or
-- nil while the game has yet to give the name, or for a row that is no item.
function W.ShopItem(itemID, name)
	if name then
		return { { name, nil, itemID } }
	end
	local want = itemID and W.ShoppingItem(itemID)
	return want and { want }
end

-- A row's shopping: makes the shopping list hold what the row needs bought, and says so.
-- wanted: { { name, count, item id }, ... } as W.ShoppingItem gives them; the id may be
-- left out.
function W.Shop(wanted)
	if not wanted or #wanted == 0 then
		return
	end
	if not ns.HasShoppingList() then
		ns.Print("this Auctionator is too old to take a shopping list.")
		return
	end
	local made, searching, whose = ns.SetShoppingList(wanted)
	if not made then
		return
	end
	local names = {}
	for index, want in ipairs(wanted) do
		names[index] = want[2] and ("%s x%d"):format(want[1], want[2]) or want[1]
	end
	ns.Print(("%s%s shopping list%s: %s"):format(whose, ns.SHOPPING_LIST, searching and ", searching" or "",
		table.concat(names, ", ")))
end

-- The reagents of one craft that are bought at the auction house, not from a vendor:
-- { { name, count }, ... }.
function W.ReagentsToBuy(recipe)
	local wanted = {}
	for _, reagent in ipairs(recipe.reagents) do
		if not ns.GetVendorBuyPrice(reagent[1]) then
			wanted[#wanted + 1] = W.ShoppingItem(reagent[1], reagent[2])
		end
	end
	return wanted
end

-- A title and a paragraph above a control.
function W.ShowTip(owner, title, text)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip_SetTitle(GameTooltip, title)
	GameTooltip_AddNormalLine(GameTooltip, text, true)
	GameTooltip:Show()
end

------------------------------------------------------------------------
-- Sortable list
------------------------------------------------------------------------
-- Sorts entries by the list's sort column: value(entry, key) gives a number, a lower-case
-- text, or nil, which goes last whichever way the list runs. Ties go by name.
function W.Sort(list, entries, value)
	local key, descending = list.sortKey, list.descending
	local function Name(entry)
		return value(entry, "name") or ""
	end
	table.sort(entries, function(a, b)
		local x, y = value(a, key), value(b, key)
		if x == y or x == nil and y == nil then
			return Name(a) < Name(b)
		elseif x == nil or y == nil then
			return y == nil
		elseif descending then
			return x > y
		end
		return x < y
	end)
end

local List = {}
List.__index = List

local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Where each column sits: { x, width }, or false for one that is switched off. A column
-- is at least as wide as its header's label and sort arrow (`fit`); the left-aligned text
-- columns share what the others leave, in proportion to their widths.
function List:LayoutColumns()
	local hidden = self.config.hidden()
	local textWidth, textShare, lastText = self.width, 0, nil
	for index, column in ipairs(self.columns) do
		if column.left then
			textShare, lastText = textShare + column.width, index
		elseif not hidden[column.key] then
			textWidth = textWidth - math.max(column.width, self.fit[index] or 0)
		end
	end
	local x, textLeft = 0, textWidth
	for index, column in ipairs(self.columns) do
		if hidden[column.key] and not column.left then
			self.layout[index] = false
		else
			local width
			if index == lastText then
				width = textLeft -- what flooring the others left over too
			elseif column.left then
				width = math.floor(textWidth * column.width / textShare)
				textLeft = textLeft - width
			else
				width = math.max(column.width, self.fit[index] or 0)
			end
			self.layout[index] = { x = x, width = width }
			x = x + width
		end
	end
	self.layoutVersion = self.layoutVersion + 1
end

function List:LayoutRow(row)
	local iconPlaced = false
	for index, column in ipairs(self.columns) do
		local cell, place = row.cells[index], self.layout[index]
		cell:SetShown(place ~= false)
		if place then
			cell:ClearAllPoints()
			if column.left and not iconPlaced then
				-- The icon goes with the first name column, wherever that stands.
				row.Icon:ClearAllPoints()
				row.Icon:SetPoint("LEFT", row, "LEFT", place.x + 4, 0)
				iconPlaced = true
			end
			if column.left then
				cell:SetPoint("LEFT", row, "LEFT", place.x + 26, 0)
				cell:SetWidth(place.width - 30)
			else
				cell:SetPoint("RIGHT", row, "LEFT", place.x + place.width - 8, 0)
				cell:SetWidth(place.width - 8)
			end
		end
	end
	row.layoutVersion = self.layoutVersion
end

-- Puts headers and rows where the columns that are switched on go.
function List:ApplyColumns()
	self:LayoutColumns()
	for index, header in ipairs(self.headers) do
		local place = self.layout[index]
		header:SetShown(place ~= false)
		if place then
			header:ClearAllPoints()
			header:SetPoint("LEFT", header:GetParent(), "LEFT", place.x, 0)
			header:SetWidth(place.width)
		end
	end
	self.scrollBox:ForEachFrame(function(row)
		self:LayoutRow(row)
	end)
end

function List:BuildRow(row)
	local config = self.config
	local stripe = row:CreateTexture(nil, "BACKGROUND")
	stripe:SetAllPoints()
	W.SetAtlasIfPresent(stripe, "auctionhouse-rowstripe-1")

	local highlight = row:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetBlendMode("ADD")
	if not W.SetAtlasIfPresent(highlight, "auctionhouse-ui-row-highlight") then
		highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	end

	row.Selected = row:CreateTexture(nil, "OVERLAY")
	row.Selected:SetAllPoints()
	row.Selected:SetBlendMode("ADD")
	if not W.SetAtlasIfPresent(row.Selected, "auctionhouse-ui-row-select") then
		row.Selected:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
	end
	row.Selected:Hide()

	row.Icon = row:CreateTexture(nil, "ARTWORK")
	row.Icon:SetSize(16, 16)
	row.Icon:SetPoint("LEFT", 4, 0) -- LayoutRow moves it to the name column

	row.cells = {}
	for index, column in ipairs(self.columns) do
		local cell = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		cell:SetWordWrap(false)
		cell:SetJustifyH(column.left and "LEFT" or "RIGHT")
		row.cells[index] = cell
	end

	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnEnter", function(self)
		config.tooltip(self, self.entry)
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	row:SetScript("OnClick", function(self, button)
		local entry = self.entry
		if button == "RightButton" then
			-- Right-click puts what the row asks to buy on the shopping list, unless the list
			-- has a right-click of its own.
			if config.rightClick then
				config.rightClick(entry)
			elseif config.shop then
				W.Shop(config.shop(entry))
			end
		elseif not W.HandleItemModifiedClick(config.link and config.link(entry) or config.item(entry))
			and config.select then
			config.select(entry)
		end
	end)
end

function List:UpdateRowSelection(row)
	local isSelected = self.config.isSelected
	row.Selected:SetShown(isSelected ~= nil and row.entry ~= nil and isSelected(row.entry))
end

function List:InitRow(row, entry)
	if not row.cells then
		self:BuildRow(row)
	end
	if row.layoutVersion ~= self.layoutVersion then
		self:LayoutRow(row) -- a row made, or last used, before a column was switched
	end
	row.entry = entry
	local item = self.config.item(entry)
	local icon = self.config.icon and self.config.icon(entry)
	row.Icon:SetTexture(icon or item and C_Item.GetItemIconByID(item) or UNKNOWN_ICON)
	self.config.fill(row.cells, entry)
	self:UpdateRowSelection(row)
end

function List:UpdateSelection()
	self.scrollBox:ForEachFrame(function(row)
		self:UpdateRowSelection(row)
	end)
end

function List:UpdateHeaders()
	for _, header in ipairs(self.headers) do
		local sorted = header.column.key == self.sortKey
		header.Arrow:SetShown(sorted)
		if sorted then
			-- The auction house flips the same arrow art this way.
			if self.descending then
				header.Arrow:SetTexCoord(0, 1, 0, 1)
			else
				header.Arrow:SetTexCoord(0, 1, 1, 0)
			end
		end
	end
end

-- A click on a header: sort by it, or turn the order round.
function List:SortBy(key)
	if self.sortKey == key then
		self.descending = not self.descending
	else
		self.sortKey = key
		self.descending = key ~= "name"
	end
	self.config.onSort()
end

-- Show these entries, already sorted. Keeps the scroll position unless told to reset it.
function List:SetEntries(entries, resetScroll)
	self.scrollBox:SetDataProvider(CreateDataProvider(entries),
		not resetScroll and ScrollBoxConstants.RetainScrollPosition or nil)
	self:UpdateHeaders()
end

-- A "Columns" submenu with a box for every column but the name, which always shows.
function List:AddColumnsMenu(root)
	local hidden = self.config.hidden()
	local menu = root:CreateButton("Columns")
	for _, column in ipairs(self.columns) do
		if not column.left then
			menu:CreateCheckbox(column.label, function()
				return not hidden[column.key]
			end, function()
				hidden[column.key] = not hidden[column.key] or nil
				self:ApplyColumns()
			end)
		end
	end
end

-- Text over the middle of the list, for when it is empty; nil takes it away.
function List:SetMessage(message)
	self.emptyText:SetShown(message ~= nil)
	self.emptyText:SetText(message or "")
end

-- config:
--   parent     the frame the list belongs to, and is hidden with
--   inset      the inset it fills
--   columns    { key, label, width, left = true for the one name column, tip: a text, or
--              a function returning one for what changes }
--   sortKey    the column sorted by at first
--   hidden     function() returning the set of column keys that are switched off
--   item       function(entry) returning the id of the item a row stands for, or nil
--              where it is known by name only
--   link       function(entry) returning the item string of a row that an id does not
--              say all about, or nil; optional
--   fill       function(cells, entry) writing the row's texts
--   icon       function(entry), a texture for rows that are not items; optional
--   tooltip    function(row, entry), on hover
--   shop       function(entry) returning what a right-click puts on the shopping list, as
--              W.Shop takes it, or nil; optional
--   rightClick function(entry), in place of shopping; optional
--   select     function(entry), on a plain left click; optional
--   isSelected function(entry); optional
--   onSort     function(), after a header changed the order
function W.CreateList(config)
	local list = setmetatable({
		config = config, columns = config.columns, sortKey = config.sortKey, descending = true,
		layout = {}, layoutVersion = 0, headers = {}, width = 0, fit = {},
	}, List)
	for _, column in ipairs(list.columns) do
		list.width = list.width + column.width
	end

	local headerRow = CreateFrame("Frame", nil, config.parent)
	headerRow:SetSize(list.width, W.HEADER_HEIGHT)
	headerRow:SetPoint("TOPLEFT", config.inset, "TOPLEFT", 4, -4)

	for index, column in ipairs(list.columns) do
		local header = CreateFrame("Button", nil, headerRow, "ColumnDisplayButtonShortTemplate")
		header:SetHeight(W.HEADER_HEIGHT)
		header:SetText(column.label)
		header.column = column
		header.Arrow = header:CreateTexture(nil, "OVERLAY")
		if not W.SetAtlasIfPresent(header.Arrow, "auctionhouse-ui-sortarrow", true) then
			header.Arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
			header.Arrow:SetSize(9, 8)
		end
		if column.left then
			header.Arrow:SetPoint("LEFT", header.Text, "RIGHT", 3, 0)
		else
			header.Text:ClearAllPoints()
			header.Text:SetPoint("RIGHT", header, "RIGHT", -8, 0)
			header.Arrow:SetPoint("RIGHT", header.Text, "LEFT", -3, 0)
			-- The arrow sits left of the label: room for both, and 4 to spare at the left.
			list.fit[index] = math.ceil(header.Text:GetUnboundedStringWidth() + 8 + 3
				+ math.max(header.Arrow:GetWidth() or 0, 9) + 4)
		end
		header:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			list:SortBy(column.key)
		end)
		if column.tip then
			header:SetScript("OnEnter", function(self)
				W.ShowTip(self, column.label, type(column.tip) == "function" and column.tip() or column.tip)
			end)
			header:SetScript("OnLeave", GameTooltip_Hide)
		end
		list.headers[index] = header
	end

	list.scrollBox = CreateFrame("Frame", nil, config.parent, "WowScrollBoxList")
	list.scrollBox:SetPoint("TOPLEFT", headerRow, "BOTTOMLEFT", 0, -2)
	list.scrollBox:SetPoint("BOTTOMRIGHT", config.inset, "BOTTOMRIGHT", -W.SCROLLBAR_SPACE, 4)

	local scrollBar = CreateFrame("EventFrame", nil, config.parent, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", list.scrollBox, "TOPRIGHT", 8, -2)
	scrollBar:SetPoint("BOTTOMLEFT", list.scrollBox, "BOTTOMRIGHT", 8, 2)

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(W.ROW_HEIGHT)
	view:SetElementInitializer("Button", function(row, entry)
		list:InitRow(row, entry)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(list.scrollBox, scrollBar, view)
	list:ApplyColumns()

	list.emptyText = config.parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	list.emptyText:SetPoint("CENTER", list.scrollBox, "CENTER", 0, 0)
	list.emptyText:SetWidth(list.width - 120)
	list.emptyText:SetSpacing(4)
	return list
end
