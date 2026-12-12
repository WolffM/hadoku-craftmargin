-- Tradewinds window, built from the same templates as the game's own auction house.
local _, ns = ...
local Market, W = ns.Market, ns.Widgets
local Money, SignedMoney, Percent, PerDay, ShortMoney, ShortSignedMoney = W.Money, W.SignedMoney, W.Percent, W.PerDay, W.ShortMoney, W.ShortSignedMoney
local ColoredItemName, DASH = W.ColoredItemName, W.DASH
local HandleItemModifiedClick = W.HandleItemModifiedClick

local UI = {}
ns.UI = UI

local DETAIL_HEIGHT = 190
local STATUS_HEIGHT = 26
local MAX_REAGENT_LINES = 8
local STALE_AFTER = 3 * 3600
-- Umbral Market has a new scan about an hour after its last one, and the updater
-- looks every two minutes: by then the newer prices are on disk, waiting for /reload.
local SCAN_INTERVAL = 3600
local UPDATER_INTERVAL = 120
local ALL_CATEGORIES = "*"
-- The status line's nudges toward the price updater; clicked, each says what to do and
-- gives the address of the install page, as the addon cannot open a browser.
local UPDATER_PAGE = "https://github.com/WolffM/hadoku-tradewinds#install"
local GET_UPDATER = "Get the updater"
local OLD_PRICES = "Update prices"
local UPDATER_HELP = {
	[GET_UPDATER] = "These prices came with the addon.\n\nFor today's, install the price updater, then /reload."
		.. " Run it again whenever you want newer prices.\n\nHow to install it:",
	[OLD_PRICES] = "These prices were over three hours old when the game loaded them.\n\nFor newer ones, run"
		.. " the price updater (on Windows: Tradewinds prices, in the Start menu), then /reload.\n\nNot installed yet?",
}
local LINK_COLOR = "|cff66bbff"

local COLUMNS = {
	{ key = "name", label = "Recipe", width = 288, left = true },
	{ key = "cost", label = "Reagents", width = 60,
		tip = "Cheapest reagents: auction, vendor or crafted." },
	{ key = "sell", label = "Sale price", width = 60,
		tip = "Auction price of one. Basis under Options." },
	{ key = "deposit", label = "Deposit", width = 60,
		tip = "Listing fee for one craft, back when it sells." },
	{ key = "profit", label = "Profit", width = 64,
		tip = "Per craft: sale after cut, less reagents." },
	{ key = "margin", label = "Margin", width = 58, tip = "Profit over reagent cost." },
	{ key = "yours", label = "Yours", width = 48,
		tip = "Units your characters have up in this house: listed, and not yet seen sold or back by mail." },
	{ key = "turnover", label = "Sold/listed", width = 66,
		tip = "Sold a day per unit listed. Over 1 sells within a day.\n\nColour: rank in this profession, grey to orange." },
	{ key = "sold", label = "Sold/day", width = 64,
		tip = function()
			return Market:SoldPerDayTip(ns.FACTION_LABEL[ns.ActiveFaction()], ns.ActiveHouseKey())
		end },
	{ key = "listed", label = "Listed", width = 56, tip = "Units listed at the last scan." },
	{ key = "skill", label = "Skill", width = 40,
		tip = "Skill needed to learn it." },
	{ key = "station", label = "Station", width = 90,
		tip = "Where it's made, if anywhere." },
}
local LIST_WIDTH = 0
for _, column in ipairs(COLUMNS) do
	LIST_WIDTH = LIST_WIDTH + column.width
end
local FRAME_WIDTH = LIST_WIDTH + W.SCROLLBAR_SPACE + 14
local FRAME_HEIGHT = 610

local SOURCE_LABEL = {
	auction = "AH", vendor = "Vendor", craft = "Crafted", yours = "Yours",
}

local state = {
	profession = nil,
	category = nil,       -- nil shows every category
	search = "",
	maxSkill = nil,       -- hide recipes that need more skill than this to learn
	selected = nil,       -- the selected recipe
}

-- The pages of the window; ns.char.tab keeps the one last open, so their numbers stay as
-- they were saved. Each has a tab under the window but Writs and Crates, which share one
-- and are chosen by the tabs at its top.
local TAB_CRAFTING, TAB_BLACKWATER, TAB_HOLDINGS, TAB_HISTORY, TAB_SPECULATION, TAB_WRITS, TAB_CRATES, TAB_DISENCHANT,
	TAB_TWINK = 1, 2, 3, 4, 5, 6, 7, 8, 9
-- The tabs under the window, left to right: label (false for Blackwater's, named by the
-- game), its page (nil for the shared one), and the option that shows it, if it can be hidden.
local TABS = {
	{ "Holdings", TAB_HOLDINGS },
	{ "History", TAB_HISTORY },
	{ "Crafting", TAB_CRAFTING },
	{ false, TAB_BLACKWATER },
	{ "Speculation", TAB_SPECULATION },
	{ "Disenchant", TAB_DISENCHANT },
	{ "Writs & Crates", nil, "writsTab" },
	{ "Twink", TAB_TWINK, "twinkTab" },
}
local SHARED_TAB = 7
-- page -> its tab under the window.
local BUTTON_OF = { [TAB_WRITS] = SHARED_TAB, [TAB_CRATES] = SHARED_TAB }
for index, tab in ipairs(TABS) do
	if tab[2] then
		BUTTON_OF[tab[2]] = index
	end
end
local SHARED_PAGES = { TAB_WRITS, TAB_CRATES }
local SHARED_LABELS = { "Writs", "Crates" }
-- craftPage holds everything of the crafting tab, craftList its recipe list.
local frame, craftPage, craftList, statusText, updaterButton, detail
local professionDropdown, categoryDropdown, maxSkillBox
local list = {}
local awaitingItems, refreshQueued = false, false
-- NPC, quest and item names in the breakdown that the game is still fetching.
local awaitingNames, namesQueued = false, false

------------------------------------------------------------------------
-- Formatting
------------------------------------------------------------------------
-- The item quality whose colour a percentile (0 to 1) is shown in: the bands players
-- know from combat log rankings.
local function PercentileQuality(percentile)
	return (percentile >= 0.95 and 5) or (percentile >= 0.75 and 4) or (percentile >= 0.5 and 3)
		or (percentile >= 0.25 and 2) or 0
end
UI.PercentileQuality = PercentileQuality

-- Sold per day over listed: two decimals below 1, where the differences matter.
local function Ratio(ratio, percentile)
	if not ratio then
		return DASH
	end
	local text = ratio >= 10 and FormatLargeNumber(math.floor(ratio + 0.5))
		or (ratio >= 1 and "%.1f" or "%.2f"):format(ratio)
	return ITEM_QUALITY_COLORS[PercentileQuality(percentile)].color:WrapTextInColorCode(text)
end
UI.Ratio = Ratio

local function Age(seconds)
	if seconds < 90 * 60 then
		return ("%d min"):format(math.max(1, seconds / 60))
	end
	if seconds < 48 * 3600 then
		return ("%d h"):format(seconds / 3600 + 0.5)
	end
	return ("%d days"):format(seconds / 86400 + 0.5)
end

-- Under a crafting row's tooltip: each listing the Yours column counts, by whom, where,
-- how long ago and at what buyout.
function UI.AddYoursLines(itemID)
	local listings = ns.History:UpListings(ns.ActiveHouseKey(), itemID)
	if #listings == 0 then
		return
	end
	local now = time()
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	for _, event in ipairs(listings) do
		local who = ns.Holdings:Names(event.who) or "?"
		GameTooltip_AddColoredDoubleLine(GameTooltip, ("Yours: %s %d/%d, %s"):format(who, event.open, event.count,
			Age(now - event.t)), Money(event.each), NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, false)
	end
	GameTooltip:Show()
end

------------------------------------------------------------------------
-- Popups
------------------------------------------------------------------------
-- "1g 50s", "40c", or a bare number in gold. Returns copper, or nil if it is not a price.
local function ParseMoney(text)
	text = text:lower():gsub(",", "")
	local gold, silver, copper = text:match("([%d.]+)%s*g"), text:match("([%d.]+)%s*s"), text:match("([%d.]+)%s*c")
	if gold or silver or copper then
		return math.floor((tonumber(gold) or 0) * 10000 + (tonumber(silver) or 0) * 100 + (tonumber(copper) or 0) + 0.5)
	end
	local amount = tonumber(text)
	return amount and math.floor(amount * 10000 + 0.5) or nil
end
UI.ParseMoney = ParseMoney

local function ApplyOwnPrice(itemID, text)
	text = text:match("^%s*(.-)%s*$")
	if text == "" then
		ns.db.overrides[itemID] = nil
	else
		local copper = ParseMoney(text)
		if not copper then
			ns.Print("\"" .. text .. "\" is not a price. Try 1g 50s, 40c or 2.5.")
			return
		end
		ns.db.overrides[itemID] = copper
	end
	UI:Refresh()
end

StaticPopupDialogs["TRADEWINDS_OWN_PRICE"] = {
	text = "Your price for one %s\n\n1g 50s, 40c or 2.5 (gold). Empty resets it.",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = 1,
	maxLetters = 24,
	OnShow = function(dialog, itemID)
		local own = ns.db.overrides[itemID]
		local editBox = dialog:GetEditBox()
		editBox:SetText(own and ("%dg %ds %dc"):format(own / 10000, own / 100 % 100, own % 100) or "")
		editBox:SetFocus()
		editBox:HighlightText()
	end,
	OnAccept = function(dialog, itemID)
		ApplyOwnPrice(itemID, dialog:GetEditBox():GetText())
	end,
	EditBoxOnEnterPressed = function(editBox, itemID)
		ApplyOwnPrice(itemID, editBox:GetText())
		editBox:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = StaticPopup_StandardEditBoxOnEscapePressed,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

StaticPopupDialogs["TRADEWINDS_COPY_LINK"] = {
	text = "%s\n\nPress Ctrl+C to copy the address.",
	button1 = CLOSE,
	hasEditBox = 1,
	editBoxWidth = 320,
	OnShow = function(dialog, url)
		local editBox = dialog:GetEditBox()
		editBox:SetText(url)
		editBox:SetFocus()
		editBox:HighlightText()
	end,
	EditBoxOnEnterPressed = StaticPopup_StandardEditBoxOnEscapePressed,
	EditBoxOnEscapePressed = StaticPopup_StandardEditBoxOnEscapePressed,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

-- name: what to call the item, when it is more than the item's own name.
local function ShowItemLink(itemID, name)
	StaticPopup_Show("TRADEWINDS_COPY_LINK", (name or Market:ItemName(itemID)) .. " on Umbral Market", nil,
		ns.ITEM_URL:format(itemID))
end
UI.ShowItemLink = ShowItemLink


------------------------------------------------------------------------
-- Where a recipe item comes from, in words
------------------------------------------------------------------------
local SIDE_LABEL = { A = "Alliance", H = "Horde" }
local GREY = "|cff808080%s|r"

local function NPCNames(npcs)
	local names = {}
	for _, npcID in ipairs(npcs or {}) do
		local name, pending = ns.NPCName(npcID)
		names[#names + 1] = name
		awaitingNames = awaitingNames or pending
	end
	return #names > 0 and table.concat(names, ", ") or nil
end

local function LoadedItemName(itemID)
	local name = Market:KnownItemName(itemID)
	if not name then
		C_Item.RequestLoadItemDataByID(itemID)
		awaitingNames = true
	end
	return name
end

-- "Sold by Kendor Kabonka, Stormwind City", "Drops in Tanaris", "World drop".
local function SourceText(source)
	local who, place = NPCNames(source.npcs), source.place
	local text
	if source.how == "vendor" then
		if who then
			text = "Sold by " .. who .. (place and ", " .. place or "")
		elseif source.common then
			text = "Sold by trade supply vendors"
		else
			text = place and "Sold by a vendor in " .. place or "Sold by a vendor"
		end
		if source.limited then
			text = text .. " (limited stock)"
		end
	elseif source.how == "quest" then
		local title, pending = ns.QuestTitle(source.quest)
		awaitingNames = awaitingNames or pending
		if title then
			text = "Quest: " .. title .. (place and ", " .. place or "")
		else
			text = place and "Quest reward in " .. place or "Quest reward"
		end
	elseif source.how == "drop" then
		if who then
			text = "Drops from " .. who .. (place and ", " .. place or "")
		else
			text = place and "Drops in " .. place or "Drops from creatures"
		end
	elseif source.how == "world" then
		text = "World drop"
	elseif source.how == "object" then
		if source.name then
			text = "From " .. source.name .. (place and ", " .. place or "")
		else
			text = place and "From a chest in " .. place or "From a chest"
		end
	elseif source.how == "item" then
		text = "Found in " .. (LoadedItemName(source.item) or "another item")
	else
		text = "Sent by mail"
	end
	if source.event then
		text = ("%s (%s)"):format(text, source.event)
	end
	local side = ns.PlayerSide()
	if source.side and side and source.side ~= side then
		text = SIDE_LABEL[source.side] .. ": " .. text
	end
	return text
end

-- What a vendor wants besides gold: "180 Merchant's Favor (you have 95)".
local function CostText(source)
	local parts = {}
	for _, cost in ipairs(source.cost or {}) do
		if cost[1] == "c" then
			local held = ns.CurrencyHeld(cost[2])
			parts[#parts + 1] = ("%s %s"):format(FormatLargeNumber(cost[4]), cost[3])
				.. (held and " " .. GREY:format(("(you have %s)"):format(FormatLargeNumber(held))) or "")
		else
			parts[#parts + 1] = ("%d x %s"):format(cost[3], LoadedItemName(cost[2]) or "an item")
		end
	end
	return #parts > 0 and table.concat(parts, " + ") or nil
end

-- "Honored with Azeroth Commerce Authority": green when the character has it, red when not.
local function ReputationText(source)
	if not source.rep then
		return nil
	end
	local faction, name, standing = unpack(source.rep)
	local text = ("%s with %s"):format(_G["FACTION_STANDING_LABEL" .. standing], name)
	local has = ns.HasStanding(faction, standing)
	if has == nil then
		return text
	end
	return (has and GREEN_FONT_COLOR or RED_FONT_COLOR):WrapTextInColorCode(text)
end

-- item: an item id, or the item string of a variant.
local function ShowItemTooltip(owner, item, hint, sources)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	-- Every tab shows the usual price in its own words, so the item's own tooltip leaves it out.
	UI.inWindow = true
	if type(item) == "string" then
		GameTooltip:SetHyperlink(item)
	else
		GameTooltip:SetItemByID(item)
	end
	UI.inWindow = false
	if sources and #sources > 0 then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddNormalLine(GameTooltip, "Where to get it")
		for _, source in ipairs(sources) do
			GameTooltip_AddHighlightLine(GameTooltip, SourceText(source), true)
			local cost, reputation = CostText(source), ReputationText(source)
			if cost then
				GameTooltip_AddHighlightLine(GameTooltip, cost, true, 10)
			end
			if reputation then
				GameTooltip_AddHighlightLine(GameTooltip, reputation, true, 10)
			end
		end
		GameTooltip_AddDisabledLine(GameTooltip, ns.SOURCES_CREDIT)
	end
	if hint then
		GameTooltip_AddInstructionLine(GameTooltip, hint)
	end
	GameTooltip:Show()
end
UI.ShowItemTooltip = ShowItemTooltip

------------------------------------------------------------------------
-- Recipe list
------------------------------------------------------------------------
local function FillRow(cells, entry)
	local recipe = entry.recipe
	local name = ColoredItemName(recipe.product, entry.name)
	if recipe.made > 1 then
		name = name .. " x" .. recipe.made
	end
	cells[1]:SetText(name)
	cells[2]:SetText(ShortMoney(entry.cost))
	cells[3]:SetText(ShortMoney(entry.sell))
	cells[4]:SetText(ShortMoney(entry.deposit))
	cells[5]:SetText(ShortSignedMoney(entry.profit))
	cells[6]:SetText(Percent(entry.margin))
	cells[7]:SetText(entry.yours and FormatLargeNumber(entry.yours) or DASH)
	cells[8]:SetText(Ratio(entry.turnover, entry.turnoverPercentile))
	cells[9]:SetText(PerDay(entry.sold))
	cells[10]:SetText(FormatLargeNumber(entry.listed))
	cells[11]:SetText(entry.skill and tostring(entry.skill) or DASH)
	cells[12]:SetText(entry.station or DASH)
end

local function BuildList(inset)
	craftList = W.CreateList({
		parent = craftPage, inset = inset, columns = COLUMNS, sortKey = "profit",
		hidden = function()
			return ns.db.options.hiddenColumns
		end,
		item = function(entry)
			return entry.recipe.product
		end,
		fill = FillRow,
		tooltip = function(row, entry)
			ShowItemTooltip(row, entry.recipe.product)
			UI.AddYoursLines(entry.recipe.product)
		end,
		rightClick = function(entry)
			ShowItemLink(entry.recipe.product)
		end,
		-- The reagents of one craft.
		shop = function(entry)
			return W.ReagentsToBuy(entry.recipe)
		end,
		select = function(entry)
			UI:Select(entry)
		end,
		isSelected = function(entry)
			return entry.recipe == state.selected
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
end

------------------------------------------------------------------------
-- Breakdown of the selected recipe
------------------------------------------------------------------------
-- A button that stands for an item whose price the player can replace: hover for the
-- tooltip, shift-click to link it, right-click to set a price. Expects button.item.
local function MakeItemButton(button)
	button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnEnter", function(self)
		ShowItemTooltip(self, self.item, "Right-click to set your own price", self.sources)
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			StaticPopup_Show("TRADEWINDS_OWN_PRICE", Market:ItemName(self.item), nil, self.item)
		else
			HandleItemModifiedClick(self.item)
		end
	end)
end

local function BuildReagentLine(parent, index)
	local line = CreateFrame("Button", nil, parent)
	line:SetSize(386, 16)
	line:SetPoint("TOPLEFT", parent, "TOPLEFT", 252, -30 - (index - 1) * 16)
	MakeItemButton(line)

	line.Icon = line:CreateTexture(nil, "ARTWORK")
	line.Icon:SetSize(14, 14)
	line.Icon:SetPoint("LEFT", 0, 0)

	local function Text(justify, x, width, font)
		local text = line:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
		text:SetJustifyH(justify)
		text:SetWordWrap(false)
		text:SetWidth(width)
		if justify == "LEFT" then
			text:SetPoint("LEFT", line, "LEFT", x, 0)
		else
			text:SetPoint("RIGHT", line, "LEFT", x, 0)
		end
		return text
	end
	line.Name = Text("LEFT", 18, 162)
	line.Unit = Text("RIGHT", 258, 76)
	line.Total = Text("RIGHT", 336, 76)
	line.Source = Text("LEFT", 342, 44, "GameFontDisableSmall")
	return line
end

local function BuildDetail(inset)
	detail = CreateFrame("Frame", nil, craftPage)
	detail:SetAllPoints(inset)
	detail.inset = inset

	detail.Body = CreateFrame("Frame", nil, detail)
	detail.Body:SetAllPoints()
	local body = detail.Body

	body.Icon = body:CreateTexture(nil, "ARTWORK")
	body.Icon:SetSize(40, 40)
	body.Icon:SetPoint("TOPLEFT", 12, -12)

	body.Name = body:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	body.Name:SetPoint("TOPLEFT", body.Icon, "TOPRIGHT", 10, 0)
	body.Name:SetWidth(176)
	body.Name:SetJustifyH("LEFT")
	body.Name:SetMaxLines(2)

	body.Info = body:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	body.Info:SetPoint("TOPLEFT", 12, -60)
	body.Info:SetWidth(226)
	body.Info:SetJustifyH("LEFT")
	body.Info:SetJustifyV("TOP")
	body.Info:SetSpacing(4)

	-- The item that teaches the recipe, what it costs and where it comes from.
	body.Taught = CreateFrame("Button", nil, body)
	body.Taught:SetSize(226, 16)
	body.Taught:SetPoint("TOPLEFT", body.Info, "BOTTOMLEFT", 0, -8)
	MakeItemButton(body.Taught)
	body.Taught.Icon = body.Taught:CreateTexture(nil, "ARTWORK")
	body.Taught.Icon:SetSize(14, 14)
	body.Taught.Icon:SetPoint("LEFT", 0, 0)
	body.Taught.Name = body.Taught:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	body.Taught.Name:SetPoint("LEFT", 18, 0)
	body.Taught.Name:SetWidth(206)
	body.Taught.Name:SetJustifyH("LEFT")
	body.Taught.Name:SetWordWrap(false)
	body.Taught.Price = body.Taught:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	body.Taught.Price:SetPoint("TOPLEFT", body.Taught, "BOTTOMLEFT", 0, -3)
	body.Taught.Price:SetWidth(226)
	body.Taught.Price:SetJustifyH("LEFT")
	body.Taught.Price:SetJustifyV("TOP")
	body.Taught.Price:SetSpacing(3)
	body.Taught.Price:SetMaxLines(5)

	local function Divider(x)
		local line = body:CreateTexture(nil, "ARTWORK")
		line:SetColorTexture(1, 1, 1, 0.08)
		line:SetSize(1, DETAIL_HEIGHT - 20)
		line:SetPoint("TOPLEFT", x, -10)
	end
	Divider(244)
	Divider(720)

	local reagentsTitle = body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	reagentsTitle:SetPoint("TOPLEFT", 252, -12)
	reagentsTitle:SetText("Reagents")
	local function ColumnTitle(text, x)
		local title = body:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
		title:SetPoint("TOPRIGHT", body, "TOPLEFT", 252 + x, -14)
		title:SetText(text)
	end
	ColumnTitle("Each", 258)
	ColumnTitle("Total", 336)

	body.Reagents = {}
	for index = 1, MAX_REAGENT_LINES do
		body.Reagents[index] = BuildReagentLine(body, index)
	end

	-- The sum on the right: sale, what comes off it, and what is left. From 660, clear of
	-- the reagent lines (252 + 386), to 868: room for "House cut 5%" beside a whole amount.
	body.Summary = {}
	local labels = { "sale", "cut", "reagents", "profit", "margin" }
	local y = -14
	for _, key in ipairs(labels) do
		local strong = key == "profit"
		if strong then
			local rule = body:CreateTexture(nil, "ARTWORK")
			rule:SetColorTexture(1, 1, 1, 0.15)
			rule:SetSize(208, 1)
			rule:SetPoint("TOPLEFT", 660, y - 2)
			y = y - 8
		end
		local label = body:CreateFontString(nil, "ARTWORK", strong and "GameFontNormal" or "GameFontNormalSmall")
		label:SetPoint("TOPLEFT", 660, y)
		local value = body:CreateFontString(nil, "ARTWORK", strong and "GameFontHighlight" or "GameFontHighlightSmall")
		value:SetPoint("TOPRIGHT", body, "TOPLEFT", 868, y)
		body.Summary[key] = { label = label, value = value }
		y = y - (strong and 22 or 19)
	end
end

-- The recipe item: its name, what it costs, how many crafts pay for it, and where it
-- comes from. The tooltip lists every source; the panel has room for the first.
local function UpdateRecipeItem(button, taught, entry)
	button:SetShown(taught ~= nil)
	if not taught then
		return
	end
	button.item, button.sources = taught.item, taught.sources
	button.Icon:SetTexture(C_Item.GetItemIconByID(taught.item))
	local name = Market:KnownItemName(taught.item)
	if not name then
		-- Not on the auction house, so the data has no name for it: ask the game.
		C_Item.RequestLoadItemDataByID(taught.item)
		awaitingItems = true
	end
	button.Name:SetText(ColoredItemName(taught.item, name or "Recipe"))

	local source = taught.sources[1]
	local lines = {}
	if not taught.price then
		lines[1] = source and CostText(source) or GREY:format("Not on the auction house")
	elseif taught.source == "auction" then
		lines[1] = ("%s  |cff808080AH · %s listed|r"):format(Money(taught.price), FormatLargeNumber(taught.listed))
	else
		lines[1] = ("%s  |cff808080%s|r"):format(Money(taught.price), SOURCE_LABEL[taught.source])
	end
	if taught.price and entry.profit and entry.profit > 0 then
		local crafts = math.ceil(taught.price / entry.profit)
		lines[2] = crafts == 1 and "Pays for itself in 1 craft" or ("Pays for itself in %s crafts"):format(FormatLargeNumber(crafts))
	end
	if source then
		lines[#lines + 1] = SourceText(source)
		lines[#lines + 1] = ReputationText(source)
	end
	if #taught.sources > 1 then
		lines[#lines + 1] = GREY:format(("+%d more: hover for all"):format(#taught.sources - 1))
	end
	button.Price:SetText(table.concat(lines, "\n"))
end

local function UpdateDetail()
	local entry
	for _, candidate in ipairs(list) do
		if candidate.recipe == state.selected then
			entry = candidate
			break
		end
	end
	awaitingNames = false
	-- The list fills the page, or makes room for the breakdown while a recipe is chosen.
	frame.Inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT + (entry and DETAIL_HEIGHT + 4 or 0))
	detail.inset:SetShown(entry ~= nil)
	detail:SetShown(entry ~= nil)
	detail.Body:SetShown(entry ~= nil)
	if not entry then
		return
	end

	local body, recipe = detail.Body, entry.recipe
	body.Icon:SetTexture(C_Item.GetItemIconByID(recipe.product))
	body.Name:SetText(ColoredItemName(recipe.product, entry.name))

	local info = {}
	local profession = Market.professions[recipe.profession] or recipe.profession
	info[#info + 1] = recipe.made > 1 and ("%s · makes %d"):format(profession, recipe.made) or profession
	if recipe.yellow and recipe.grey then
		info[#info + 1] = ("Learn at %d, yellow at %d, grey at %d"):format(recipe.learnAt, recipe.yellow, recipe.grey)
	end
	if recipe.station then
		info[#info + 1] = ("Made at: %s"):format(recipe.station)
	end
	if recipe.cooldown then
		local hours = recipe.cooldown / 3600
		info[#info + 1] = hours < 48 and ("Cooldown: %d |4hour:hours;"):format(math.floor(hours + 0.5))
			or ("Cooldown: %d days"):format(math.floor(hours / 24 + 0.5))
	end
	local taught = Market:RecipeItem(recipe)
	if not taught then
		info[#info + 1] = "Taught by a trainer"
	end
	body.Info:SetText(table.concat(info, "\n"))
	UpdateRecipeItem(body.Taught, taught, entry)

	local reagents = Market:Reagents(recipe)
	for index, line in ipairs(body.Reagents) do
		local reagent = reagents[index]
		line:SetShown(reagent ~= nil)
		if reagent then
			line.item = reagent.item
			line.Icon:SetTexture(C_Item.GetItemIconByID(reagent.item))
			line.Name:SetText(("%d x %s"):format(reagent.count, ColoredItemName(reagent.item)))
			line.Unit:SetText(Money(reagent.unit))
			line.Total:SetText(Money(reagent.total))
			line.Source:SetText(SOURCE_LABEL[reagent.source] or RED_FONT_COLOR:WrapTextInColorCode("No price"))
		end
	end

	local summary = body.Summary
	summary.sale.label:SetText(recipe.made > 1 and ("Sale x%d"):format(recipe.made) or "Sale")
	summary.sale.value:SetText(Money(entry.gross))
	summary.cut.label:SetText(("House cut %d%%"):format(Market:Cut() * 100 + 0.5))
	summary.cut.value:SetText(entry.cut and "-" .. Money(entry.cut) or DASH)
	summary.reagents.label:SetText("Reagents")
	summary.reagents.value:SetText(entry.cost and "-" .. Money(entry.cost) or DASH)
	summary.profit.label:SetText("Profit")
	summary.profit.value:SetText(SignedMoney(entry.profit))
	summary.margin.label:SetText("Margin")
	summary.margin.value:SetText(Percent(entry.margin))
end

-- A click on a recipe opens its breakdown; a click on the same one closes it.
function UI:Select(entry)
	state.selected = state.selected ~= entry.recipe and entry.recipe or nil
	craftList:UpdateSelection()
	UpdateDetail()
end

------------------------------------------------------------------------
-- Controls
------------------------------------------------------------------------
-- Each profession keeps its own skill limit, per character.
local function SetProfession(key)
	state.profession = key
	state.category = nil
	state.selected = nil
	state.maxSkill = ns.char.maxSkill[key]
	ns.char.profession = key
	maxSkillBox:SetText(state.maxSkill and tostring(state.maxSkill) or "")
	categoryDropdown:GenerateMenu()
	UI:Refresh(true)
end

local function BuildProfessionMenu(_, root)
	local function Add(key)
		root:CreateRadio(Market.professions[key], function(value)
			return state.profession == value
		end, SetProfession, key)
	end
	local mine, isMine = ns.PlayerProfessions(), {}
	if #mine > 0 then
		root:CreateTitle("Your professions")
		for _, key in ipairs(mine) do
			if Market.professions[key] then
				isMine[key] = true
				Add(key)
			end
		end
		root:CreateDivider()
		root:CreateTitle("Other professions")
	end
	local others = {}
	for key in pairs(Market.professions) do
		if not isMine[key] then
			others[#others + 1] = key
		end
	end
	table.sort(others, function(a, b)
		return Market.professions[a] < Market.professions[b]
	end)
	for _, key in ipairs(others) do
		Add(key)
	end
end

local function BuildCategoryMenu(_, root)
	local categories, total = Market:Categories(state.profession)
	local function IsSelected(value)
		return (state.category or ALL_CATEGORIES) == value
	end
	local function Choose(value)
		state.category = value ~= ALL_CATEGORIES and value or nil
		UI:Refresh(true)
	end
	root:CreateRadio(("All (%d)"):format(total), IsSelected, Choose, ALL_CATEGORIES)
	for _, category in ipairs(categories) do
		root:CreateRadio(("%s (%d)"):format(category.name, category.count), IsSelected, Choose, category.name)
	end
end

-- Puts headers and rows where the columns switched on under Options go.
function UI:ApplyColumns()
	craftList:ApplyColumns()
end

-- The choices both tabs share: which auction price counts, and the auction length the
-- deposit is worked out for.
function UI.AddPriceOptions(root, priceTitle)
	local options = ns.db.options
	local function Radio(label, key, value)
		root:CreateRadio(label, function()
			return options[key] == value
		end, function()
			options[key] = value
			UI:Refresh()
		end)
	end
	root:CreateTitle(priceTitle)
	for index, label in ipairs(Market.BASIS_LABELS) do
		Radio(label, "basis", index)
	end

	root:CreateDivider()
	root:CreateTitle("Auction length, for the deposit")
	for _, hours in ipairs(Market.DURATIONS) do
		Radio(("%d hours"):format(hours), "duration", hours)
	end
	Radio("Leave the deposit out", "duration", 0)
end

local function BuildOptionsMenu(_, root)
	local options = ns.db.options
	local function Checkbox(label, key)
		root:CreateCheckbox(label, function()
			return options[key]
		end, function()
			options[key] = not options[key]
			UI:Refresh(true)
		end)
	end

	local sources = options.recipeSource
	local sourceMenu = root:CreateButton("Recipe source")
	local function Source(label, key)
		sourceMenu:CreateRadio(label, function()
			return sources[state.profession] == key
		end, function()
			sources[state.profession] = key
			UI:Refresh(true)
		end)
	end
	Source("Any", nil)
	for _, choice in ipairs(state.profession and Market:SourceChoices(state.profession) or {}) do
		Source(("%s (%d)"):format(choice.label, choice.count), choice.key)
	end

	root:CreateDivider()
	UI.AddPriceOptions(root, "Sale price")

	root:CreateDivider()
	root:CreateTitle("Auction house")
	local function House(label, value)
		root:CreateRadio(label, function()
			return options.auctionHouse == value
		end, function()
			options.auctionHouse = value
			ns.RememberActiveHouse()
			Market:LoadHouse(ns.ActiveHouseKey())
			UI:Refresh(true)
		end)
	end
	House(("Yours (%s)"):format(ns.FACTION_LABEL[ns.home.faction]), "auto")
	for _, faction in ipairs({ "alliance", "horde", "neutral" }) do
		if faction ~= ns.home.faction then
			House(ns.FACTION_LABEL[faction], faction)
		end
	end

	root:CreateDivider()
	root:CreateTitle("Show")
	Checkbox("Only items that sell daily", "sellsDaily")
	Checkbox("Hide recipes without prices", "hideUnpriced")
	Checkbox("Craft reagents when that is cheaper", "craftReagents")

	root:CreateDivider()
	root:CreateTitle("Outside this window")
	Checkbox("Prices in item tooltips", "itemTooltip")
	Checkbox("Warn before overpaying", "buyWarning")
	if ns.HasShoppingList() then
		Checkbox("Right-click fills shopping list", "shoppingList")
	end

	root:CreateDivider()
	craftList:AddColumnsMenu(root)

	if next(ns.db.overrides) then
		root:CreateDivider()
		root:CreateButton("Clear my own prices", function()
			wipe(ns.db.overrides)
			UI:Refresh()
		end)
	end
end

local function BuildControls()
	professionDropdown = CreateFrame("DropdownButton", nil, craftPage, "WowStyle1DropdownTemplate")
	professionDropdown:SetWidth(150)
	professionDropdown:SetPoint("TOPLEFT", 70, -30)
	professionDropdown:SetupMenu(BuildProfessionMenu)

	categoryDropdown = CreateFrame("DropdownButton", nil, craftPage, "WowStyle1DropdownTemplate")
	categoryDropdown:SetWidth(130)
	categoryDropdown:SetPoint("LEFT", professionDropdown, "RIGHT", 8, 0)
	categoryDropdown:SetupMenu(BuildCategoryMenu)

	local search = CreateFrame("EditBox", nil, craftPage, "SearchBoxTemplate")
	search:SetSize(150, 20)
	search:SetPoint("LEFT", categoryDropdown, "RIGHT", 14, 0)
	search:HookScript("OnTextChanged", function(self)
		local text = self:GetText():lower()
		if text ~= state.search then
			state.search = text
			UI:Refresh(true)
		end
	end)

	local maxSkillLabel = craftPage:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	maxSkillLabel:SetPoint("LEFT", search, "RIGHT", 12, 0)
	maxSkillLabel:SetText("Max skill")

	maxSkillBox = CreateFrame("EditBox", nil, craftPage, "InputBoxTemplate")
	maxSkillBox:SetSize(36, 20)
	maxSkillBox:SetPoint("LEFT", maxSkillLabel, "RIGHT", 9, 0)
	maxSkillBox:SetAutoFocus(false)
	maxSkillBox:SetNumeric(true)
	maxSkillBox:SetMaxLetters(3)
	maxSkillBox:SetText(state.maxSkill and tostring(state.maxSkill) or "")
	maxSkillBox:HookScript("OnTextChanged", function(self)
		local limit = tonumber(self:GetText())
		if limit ~= state.maxSkill then
			state.maxSkill = limit
			ns.char.maxSkill[state.profession] = limit
			UI:Refresh(true)
		end
	end)
	maxSkillBox:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip_SetTitle(GameTooltip, "Max skill")
		GameTooltip_AddNormalLine(GameTooltip, "Hide recipes above this skill. Empty shows all.", true)
		GameTooltip:Show()
	end)
	maxSkillBox:SetScript("OnLeave", GameTooltip_Hide)

	local learnedOnly = CreateFrame("CheckButton", nil, craftPage, "UICheckButtonTemplate")
	learnedOnly:SetSize(24, 24)
	learnedOnly:SetPoint("LEFT", maxSkillBox, "RIGHT", 8, 0)
	learnedOnly.Text:SetText("Learned only")
	learnedOnly:SetChecked(ns.db.options.knownOnly)
	learnedOnly:SetScript("OnClick", function(self)
		local checked = self:GetChecked()
		ns.db.options.knownOnly = checked
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		UI:Refresh(true)
	end)
	learnedOnly:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip_SetTitle(GameTooltip, "Learned only")
		GameTooltip_AddNormalLine(GameTooltip, "Only recipes this character knows.", true)
		GameTooltip:Show()
	end)
	learnedOnly:SetScript("OnLeave", GameTooltip_Hide)

	local options = CreateFrame("DropdownButton", nil, craftPage, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)
end

local function BuildStatusBar()
	-- Umbral Market asks for a visible credit wherever its prices are shown.
	local credit = CreateFrame("Button", nil, frame)
	credit:SetPoint("BOTTOMRIGHT", -12, 5)
	credit:SetNormalFontObject("GameFontHighlightSmall")
	credit:SetText(LINK_COLOR .. ns.CREDIT .. "|r")
	credit:SetSize(credit:GetFontString():GetStringWidth() + 4, 16)

	-- The status line stops short of the credit: one too long for the room is cut, never
	-- drawn under it.
	statusText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	statusText:SetPoint("BOTTOMLEFT", 12, 9)
	statusText:SetPoint("RIGHT", credit, "LEFT", -12, 0)
	statusText:SetJustifyH("LEFT")
	statusText:SetWordWrap(false)
	credit:SetScript("OnClick", function()
		StaticPopup_Show("TRADEWINDS_COPY_LINK", "Auction prices: " .. ns.CREDIT, nil, ns.HOME)
	end)
	credit:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip_SetTitle(GameTooltip, ns.CREDIT)
		GameTooltip_AddNormalLine(GameTooltip, "umbralmarket.com/forever\nClick for the address.", true)
		GameTooltip:Show()
	end)
	credit:SetScript("OnLeave", GameTooltip_Hide)

	-- Over the status line, while it nudges toward the updater: UI.SetStatus shows it.
	updaterButton = CreateFrame("Button", nil, frame)
	updaterButton:SetAllPoints(statusText)
	updaterButton:Hide()
	updaterButton:SetScript("OnClick", function(self)
		StaticPopup_Show("TRADEWINDS_COPY_LINK", UPDATER_HELP[self.nudge], nil, UPDATER_PAGE)
	end)
	updaterButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip_SetTitle(GameTooltip, self.nudge)
		GameTooltip_AddNormalLine(GameTooltip, "Click for how.", true)
		GameTooltip:Show()
	end)
	updaterButton:SetScript("OnLeave", GameTooltip_Hide)
end

-- "Prices 14:00 (70 min) · next 15:27", with a nudge once newer
-- prices should be on disk. A file written after the next scan was due, with that scan
-- not in it, means the scan is late: a /reload then gives nothing new. Prices already
-- old when the game read them mean the updater has not run since; prices that grew old
-- during play only mean newer ones wait for a /reload.
-- " · 1,204 seen": how many of a house's prices were seen at its auction house, by
-- Tradewinds or Auctionator, since its price file's scan.
local function KeyOf(house)
	for key, candidate in pairs(Tradewinds_Prices.houses) do
		if candidate == house then
			return key
		end
	end
end

local function SeenSince(house)
	local key = KeyOf(house)
	local count = 0
	for _, seen in pairs(key and ns.db.live[key] or {}) do
		count = count + (seen[1] > house.ts and 1 or 0)
	end
	return count > 0 and (" · %s seen"):format(FormatLargeNumber(count)) or ""
end

-- The newest prices of a house: its price file's scan, or a full scan at its auction house
-- since, ours or Auctionator's. "14:00", or "14:52 full scan".
local function Newest(house, fileWhen)
	local key = KeyOf(house)
	local scanned = key and ns.db.fullScans[key]
	if scanned and scanned > house.ts then
		return ("%s full scan"):format(date("%H:%M", scanned)), scanned
	end
	return fileWhen, house.ts
end

function UI.PricesAge(house)
	local now = time()
	local nextScan = (house.scanned or house.ts) + SCAN_INTERVAL
	if Tradewinds_Prices.bundled then
		-- Installed from an addon site, with the prices of its release.
		local when, at = Newest(house, date("%b %d", house.ts) .. ", bundled")
		return ("Prices %s (%s)%s"):format(when, Age(now - at), SeenSince(house))
			.. ORANGE_FONT_COLOR:WrapTextInColorCode("  " .. GET_UPDATER)
	end
	local when, at = Newest(house, date("%H:%M", house.ts))
	local text = ("Prices %s (%s)%s"):format(when, Age(now - at), SeenSince(house))
	if (ns.loadedAt or now) - house.ts > STALE_AFTER then
		return text .. ORANGE_FONT_COLOR:WrapTextInColorCode("  " .. OLD_PRICES)
	elseif now > nextScan + UPDATER_INTERVAL then
		local checked = Tradewinds_Prices.generated
		if checked and checked > nextScan then
			return text .. ORANGE_FONT_COLOR:WrapTextInColorCode(("  Scan %d min late, checked %s")
				:format((now - nextScan) / 60, date("%H:%M", checked)))
		end
		return text .. GREEN_FONT_COLOR:WrapTextInColorCode("  Newer: /reload")
	end
	return text .. (" · next %s"):format(date("%H:%M", nextScan + UPDATER_INTERVAL / 2))
end

-- The line at the bottom left of the window; each tab writes its own. One that nudges
-- toward the updater can be clicked.
function UI.SetStatus(text)
	statusText:SetText(text)
	updaterButton.nudge = text:find(GET_UPDATER, 1, true) and GET_UPDATER
		or text:find(OLD_PRICES, 1, true) and OLD_PRICES or nil
	updaterButton:SetShown(updaterButton.nudge ~= nil)
end

-- "Source: Friendly with Azeroth Commerce Authority", while the Source filter is on.
local function SourceLabel()
	local key = state.profession and ns.db.options.recipeSource[state.profession]
	if not key then
		return nil
	end
	for _, choice in ipairs(Market:SourceChoices(state.profession)) do
		if choice.key == key then
			return "Source: " .. choice.label
		end
	end
	return "Source: none of this profession"
end

local function UpdateStatus()
	local house = Market.house
	local text = house and ("%s   |   %s"):format(ns.ActiveHouseLabel(), UI.PricesAge(house)) or ns.ActiveHouseLabel()
	local source = SourceLabel()
	UI.SetStatus(source and ("%s   |   %s"):format(source, text) or text)
end

local function EmptyMessage()
	if not Market.hasRecipes then
		return "No recipe data.\nRun tools/update_prices.py and restart."
	end
	if not Market.house then
		return ("No prices for %s yet.\n/reload, wait two minutes, then /reload again.")
			:format(ns.ActiveHouseLabel())
	end
	if #list == 0 then
		return ns.db.options.knownOnly and "No learned recipe matches.\nUntick \"Learned only\"."
			or "No recipe matches.\nTry another category, clear the search or loosen Options."
	end
	return nil
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------
local function DefaultProfession()
	if Market.professions[ns.char.profession] then
		return ns.char.profession
	end
	for _, key in ipairs(ns.PlayerProfessions()) do
		if select(2, Market:Categories(key)) > 0 then
			return key
		end
	end
	return Market.professions.alchemy and "alchemy" or next(Market.professions)
end

-- Whether a page's tab is shown: every one but those switched off under Options > AddOns.
local function TabShown(page)
	local option = BUTTON_OF[page] and TABS[BUTTON_OF[page]][3]
	return BUTTON_OF[page] ~= nil and (not option or ns.db.options[option])
end

-- The tab the character last had open, if it is still shown.
local function CurrentTab()
	local tab = ns.char.tab
	return TabShown(tab) and tab or TAB_CRAFTING
end

-- The tabs under the window, as on the auction house, and those at the top of the tab Writs
-- and Crates share, as the spellbook's. That tab opens on whichever of the two was last open.
local sharedTabs, tabButtons

-- Shows the tabs switched on, each after the last shown, as PanelTemplates_AnchorTabs
-- places them all.
local function PlaceTabs()
	local previous
	for index, button in ipairs(tabButtons) do
		local option = TABS[index][3]
		local shown = not option or ns.db.options[option]
		button:SetShown(shown)
		if shown then
			button:ClearAllPoints()
			if previous then
				button:SetPoint("TOPLEFT", previous, "TOPRIGHT", 3, 0)
			else
				button:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, 2)
			end
			previous = button
		end
	end
end

local function BuildTabs()
	tabButtons = {}
	for index, info in ipairs(TABS) do
		local tab = CreateFrame("Button", nil, frame, "PanelTabButtonTemplate")
		tab:SetID(index)
		tab:SetText(info[1] or ns.FACTION_LABEL.neutral)
		tab:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			UI:SelectTab(info[2] or ns.char.sharedTab or SHARED_PAGES[1])
		end)
		tabButtons[index] = tab
	end
	PanelTemplates_SetNumTabs(frame, #TABS)
	PlaceTabs()

	sharedTabs = CreateFrame("Frame", nil, frame, "TabSystemTemplate")
	sharedTabs:SetPoint("TOPLEFT", 300, -26)
	sharedTabs:SetTabSelectedCallback(function(tabID)
		UI:SelectTab(SHARED_PAGES[tabID])
		return true -- SelectTab marks it
	end)
	for _, label in ipairs(SHARED_LABELS) do
		sharedTabs:AddTab(label)
	end
end

local function Build()
	frame = CreateFrame("Frame", "TradewindsFrame", UIParent, "ButtonFrameTemplate")
	frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
	local position = ns.db.position
	if position then
		frame:SetPoint(position[1], UIParent, position[2], position[3], position[4])
	else
		frame:SetPoint("CENTER", 0, 20)
	end
	frame:SetTitle("Tradewinds")
	frame:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Coin_02")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relativePoint, x, y = self:GetPoint()
		ns.db.position = { point, relativePoint, x, y }
	end)
	frame:Hide()
	table.insert(UISpecialFrames, "TradewindsFrame")

	craftPage = CreateFrame("Frame", nil, frame)
	craftPage:SetAllPoints()
	frame.Inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT + DETAIL_HEIGHT + 4)
	local detailInset = CreateFrame("Frame", nil, craftPage, "InsetFrameTemplate")
	detailInset:SetPoint("TOPLEFT", frame.Inset, "BOTTOMLEFT", 0, -4)
	detailInset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	state.profession = DefaultProfession()
	state.maxSkill = ns.char.maxSkill[state.profession]
	BuildControls()
	BuildList(frame.Inset)
	BuildDetail(detailInset)
	BuildStatusBar()
	BuildTabs()

	frame:SetScript("OnShow", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		UI:SelectTab(CurrentTab())
	end)
	frame:SetScript("OnHide", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
	end)
end

-- Shows one tab's page: crafting profits, the comparison with Blackwater, what the
-- account's characters hold, or what they listed, sold and bought.
function UI:SelectTab(tab)
	ns.char.tab = tab
	PanelTemplates_SetTab(frame, BUTTON_OF[tab])
	sharedTabs:SetShown(BUTTON_OF[tab] == SHARED_TAB)
	for index, page in ipairs(SHARED_PAGES) do
		if page == tab then
			ns.char.sharedTab = tab
			sharedTabs:SetTabVisuallySelected(index)
		end
	end
	craftPage:SetShown(tab == TAB_CRAFTING)
	frame.Inset:SetShown(tab == TAB_CRAFTING)
	ns.Transfer:SetShown(tab == TAB_BLACKWATER, frame)
	ns.Holdings:SetShown(tab == TAB_HOLDINGS, frame)
	ns.History:SetShown(tab == TAB_HISTORY, frame)
	ns.Speculation:SetShown(tab == TAB_SPECULATION, frame)
	ns.Writs:SetShown(tab == TAB_WRITS, frame)
	ns.Crates:SetShown(tab == TAB_CRATES, frame)
	ns.Disenchant:SetShown(tab == TAB_DISENCHANT, frame)
	ns.Twink:SetShown(tab == TAB_TWINK, frame)
	UI:Refresh(true)
end

-- Recompute the list on show. Keeps the scroll position unless the contents changed shape.
function UI:Refresh(resetScroll)
	if not frame or not frame:IsShown() then
		return
	end
	if CurrentTab() == TAB_BLACKWATER then
		awaitingItems = ns.Transfer:Refresh(resetScroll)
		return
	elseif CurrentTab() == TAB_HOLDINGS then
		awaitingItems = false
		ns.Holdings:Refresh(resetScroll)
		return
	elseif CurrentTab() == TAB_HISTORY then
		awaitingItems = false
		ns.History:Refresh(resetScroll)
		return
	elseif CurrentTab() == TAB_SPECULATION then
		awaitingItems = ns.Speculation:Refresh(resetScroll)
		return
	elseif CurrentTab() == TAB_WRITS then
		awaitingItems = false
		ns.Writs:Refresh(resetScroll)
		return
	elseif CurrentTab() == TAB_CRATES then
		awaitingItems = false
		ns.Crates:Refresh(resetScroll)
		return
	elseif CurrentTab() == TAB_DISENCHANT then
		awaitingItems = ns.Disenchant:Refresh(resetScroll)
		return
	elseif CurrentTab() == TAB_TWINK then
		awaitingItems = ns.Twink:Refresh(resetScroll)
		return
	end
	list = state.profession and Market:List(state.profession, state) or {}
	Market:Sort(list, craftList.sortKey, craftList.descending)

	awaitingItems = false
	if ns.db.options.duration > 0 then
		for _, entry in ipairs(list) do
			if entry.deposit == nil then
				awaitingItems = true
				break
			end
		end
	end

	craftList:SetEntries(list, resetScroll)
	UpdateDetail()
	UpdateStatus()
	craftList:SetMessage(EmptyMessage())
end

-- Vendor prices arrive a moment after they are first asked for; redraw once they are in.
-- A name the breakdown was waiting for has arrived: redraw the breakdown alone.
function UI:OnNameLoaded()
	if not awaitingNames or namesQueued or not frame or not frame:IsShown() then
		return
	end
	namesQueued = true
	C_Timer.After(0.3, function()
		namesQueued = false
		UpdateDetail()
	end)
end

function UI:OnItemLoaded()
	if not awaitingItems or refreshQueued or not frame or not frame:IsShown() then
		return
	end
	refreshQueued = true
	C_Timer.After(0.3, function()
		refreshQueued = false
		UI:Refresh()
	end)
end

function UI:Open(profession)
	if not frame then
		Build()
	end
	if profession and profession ~= state.profession then
		SetProfession(profession)
		professionDropdown:GenerateMenu()
	end
	if profession then
		ns.char.tab = TAB_CRAFTING
	end
	if frame:IsShown() then
		UI:SelectTab(CurrentTab())
	else
		frame:Show()
	end
end

-- Shows or hides the tab of an optional page (option: "writsTab" or "twinkTab"). A page
-- whose tab goes while it is open gives way to Crafting.
function UI:SetTabShown(option, shown)
	ns.db.options[option] = shown
	if frame then
		PlaceTabs()
		if frame:IsShown() then
			UI:SelectTab(CurrentTab())
		end
	end
end

-- Opens the window on one page; asked for by name, a page whose tab is off gets it back.
local function OpenTab(tab)
	if not frame then
		Build()
	end
	local option = TABS[BUTTON_OF[tab]][3]
	if option and not ns.db.options[option] then
		UI:SetTabShown(option, true)
	end
	ns.char.tab = tab
	if frame:IsShown() then
		UI:SelectTab(tab)
	else
		frame:Show()
	end
end

function UI:OpenBlackwater()
	OpenTab(TAB_BLACKWATER)
end

function UI:OpenHoldings()
	OpenTab(TAB_HOLDINGS)
end

function UI:OpenHistory()
	OpenTab(TAB_HISTORY)
end

function UI:OpenSpeculation()
	OpenTab(TAB_SPECULATION)
end

function UI:OpenWrits()
	OpenTab(TAB_WRITS)
end

function UI:OpenCrates()
	OpenTab(TAB_CRATES)
end

function UI:OpenDisenchant()
	OpenTab(TAB_DISENCHANT)
end

function UI:OpenTwink()
	OpenTab(TAB_TWINK)
end

function UI:Toggle()
	if frame and frame:IsShown() then
		frame:Hide()
	else
		UI:Open()
	end
end

local settingsCategory -- Tradewinds' page under Options > AddOns, once registered

-- A page under Options > AddOns: what the addon is, how to open it, and whose data it
-- shows. Umbral Market asks for its credit in an addon's options panel too.
function UI:RegisterSettings()
	local panel = CreateFrame("Frame")
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Tradewinds")

	local about = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	about:SetWidth(560)
	about:SetJustifyH("LEFT")
	about:SetText("What is worth crafting, what is worth carrying from Blackwater, what in your banks is worth selling, what your trades made, which cheap reagents of dear goods to speculate on, what is worth disenchanting, and what to buy a twink. Type /tw to open it, or bind a key to it under Key Bindings.")

	local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	open:SetSize(160, 24)
	open:SetPoint("TOPLEFT", about, "BOTTOMLEFT", 0, -12)
	open:SetText("Open Tradewinds")
	open:SetScript("OnClick", function()
		UI:Open()
	end)

	local credits = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	credits:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -20)
	credits:SetWidth(560)
	credits:SetJustifyH("LEFT")
	credits:SetText(("Auction prices and recipes: %s, %s\nWhere recipe items come from: the AllTheThings database."):format(
		ns.CREDIT, ns.HOME))

	-- What only some players want, off until switched on here: a tick box for each.
	local previous = credits
	local function Switch(option, label, apply)
		local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		check:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", previous == credits and -4 or 0, previous == credits and -16 or 0)
		check.Text:SetFontObject("GameFontHighlight")
		check.Text:SetText(label)
		check:SetScript("OnShow", function(self)
			self:SetChecked(ns.db.options[option])
		end)
		check:SetScript("OnClick", function(self)
			apply(self:GetChecked())
		end)
		check.option = option
		previous = check
	end
	for _, tab in ipairs(TABS) do
		if tab[3] then
			Switch(tab[3], ("Show the %s tab"):format(tab[1]), function(shown)
				UI:SetTabShown(tab[3], shown)
			end)
		end
	end
	Switch("minimapButton", "Show a minimap button", function(shown)
		ns.MinimapButton:SetShown(shown)
	end)

	settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, "Tradewinds")
	Settings.RegisterAddOnCategory(settingsCategory)
end

-- Opens Options > AddOns on Tradewinds' page.
function UI:OpenSettings()
	Settings.OpenToCategory(settingsCategory:GetID())
end
