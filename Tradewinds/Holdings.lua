-- The Holdings tab: what this account's characters keep in their banks and bags, each
-- item's price in their auction house now against what it usually goes for there. It is
-- there to answer one question without a walk to every bank: is anything worth listing?
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, SignedMoney, PerDay, DASH = W.Money, W.SignedMoney, W.PerDay, W.DASH

local Holdings = {}
ns.Holdings = Holdings

local STATUS_HEIGHT = 26
local ACCOUNT_BANK = "Account bank"
-- A bank can only be read while it is open, so what is known of one may be old. Past
-- this age the tooltip says so.
local BANK_IS_OLD_AFTER = 24 * 3600

------------------------------------------------------------------------
-- What a character holds
------------------------------------------------------------------------
-- Adds what a bag or bank tab holds to `items`: key -> units. What is bound to the
-- character cannot be sold, so it is left out.
local function CountContainer(bag, items)
	for slot = 1, C_Container.GetContainerNumSlots(bag) do
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if info and info.itemID and not info.isBound then
			local key = Market:LinkKey(info.itemID, info.hyperlink)
			items[key] = (items[key] or 0) + (info.stackCount or 1)
		end
	end
	return items
end

local function CountBank(bankType)
	local items = {}
	for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(bankType) or {}) do
		CountContainer(tab.ID, items)
	end
	return items
end

-- This character's record, kept by its GUID:
-- { name, surname, house (where it sells), bags, bank, bankSeen }.
-- Forever has no realm names. A character has a surname instead, which the game hands
-- out where it would name the realm.
local function Character()
	local characters = ns.db.holdings.characters
	local id, name = UnitGUID("player"), UnitName("player")
	-- The first version kept a character by name and realm, and the realm is empty here.
	local byName = name .. "-" .. GetRealmName()
	if characters[byName] then
		characters[id] = characters[id] or characters[byName]
		characters[byName] = nil
		characters[id].realm, characters[id].label = nil, nil
	end
	local record = characters[id] or {}
	characters[id] = record
	local surname = select(2, UnitFullName("player"))
	record.name, record.surname = name, surname ~= "" and surname or nil
	record.house = Holdings:House()
	return record
end

local page, list, bankOpen, scanQueued

-- Reads this character's bags, and its bank and the account's while the bank is open.
function Holdings:Scan()
	local record = Character()
	record.bags = {}
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
		CountContainer(bag, record.bags)
	end
	if bankOpen then
		record.bank, record.bankSeen = CountBank(Enum.BankType.Character), time()
		if C_Bank.CanViewBank(Enum.BankType.Account) then
			ns.db.holdings.account = { items = CountBank(Enum.BankType.Account), seen = time() }
		end
	end
	if page and page:IsShown() then
		UI:Refresh()
	end
end

-- Bags and bank change a slot at a time; one read shortly after covers them all.
local function QueueScan()
	if scanQueued then
		return
	end
	scanQueued = true
	C_Timer.After(0.2, function()
		scanQueued = false
		Holdings:Scan()
	end)
end

-- Starts keeping track, once the character's auction house is known.
function Holdings:Watch()
	local watcher = CreateFrame("Frame")
	for _, event in ipairs({
		"PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
		"PLAYERBANKSLOTS_CHANGED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED",
	}) do
		watcher:RegisterEvent(event)
	end
	watcher:SetScript("OnEvent", function(_, event)
		if event == "BANKFRAME_OPENED" then
			bankOpen = true
		elseif event == "BANKFRAME_CLOSED" then
			bankOpen = false
			return
		end
		QueueScan()
	end)
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- The key of the house this character sells in, or nil for one without a faction.
function Holdings:House()
	if ns.home.faction == "neutral" then
		return nil
	end
	return ns.HouseKey(ns.home.faction)
end

-- A character's name with its surname, as the game writes the two.
local function FullName(character)
	return character.surname and (character.name .. "-" .. character.surname) or character.name
end

-- What a character seen on this account is called, and its name with the surname; nil
-- for one that was never seen, or was forgotten.
function Holdings:Names(id)
	local character = ns.db.holdings.characters[id]
	if character then
		return character.name, FullName(character)
	end
end

-- The characters that sell in a house, or of them only the one played, in name order:
-- { record, label }. The label is the name a character goes by here: its own, with the
-- surname when two share it.
local function Characters(houseKey, ownOnly)
	local found, sharing = {}, {}
	local own = UnitGUID("player")
	for id, character in pairs(ns.db.holdings.characters) do
		if character.house == houseKey and (not ownOnly or id == own) then
			found[#found + 1] = { record = character }
			sharing[character.name] = (sharing[character.name] or 0) + 1
		end
	end
	table.sort(found, function(a, b)
		return FullName(a.record) < FullName(b.record)
	end)
	for _, holder in ipairs(found) do
		holder.label = sharing[holder.record.name] > 1 and FullName(holder.record) or holder.record.name
		holder.bankSeen = holder.record.bankSeen
	end
	return found
end

-- What the held lots of the auction history cost, by item: { units, cost, lost }. Only
-- what was bought or crafted since Tradewinds has a cost; mail postage is part of it. Lost
-- is the deposits lost listing the item that no sale has made up for yet.
local function Costs()
	local costs = {}
	for _, row in ipairs(ns.Trades:Replay()) do
		if row.status == "holding" then
			local paid = costs[row.key] or { units = 0, cost = 0, lost = 0 }
			if row.cost then
				paid.units, paid.cost = paid.units + row.units, paid.cost + row.cost
			end
			paid.lost = paid.lost + (row.lost or 0)
			costs[row.key] = paid
		end
	end
	return costs
end

-- What the characters of this character's house hold, each item once, that passes the
-- filter. Each has, for the units the history knows the cost of, what one cost on average
-- (paid) and what selling them now at today's price, after the cut, gains over that and
-- the deposits lost listing it (lost), which no sale has made up for yet. Returns nil when the house has no prices in the data file. The second value
-- counts the characters and the banks seen.
-- filter: aboveUsual, falling (only what has been falling steadily), sellsDaily, bags
-- (count bags too), unpriced (also what nobody is selling now), ownOnly (only the
-- character played), search (lower case, may be "").
function Holdings:List(filter)
	local houseKey = self:House()
	local listings = houseKey and Market:HouseListings(houseKey)
	if not listings then
		return nil
	end
	local usual = Market:HouseUsual(houseKey)

	local held, order = {}, {}
	local function Add(holder, where, items)
		for key, units in pairs(items or {}) do
			local item = held[key]
			if not item then
				item = { units = 0, holders = {} }
				held[key] = item
				order[#order + 1] = key
			end
			local last = item.holders[#item.holders]
			if not last or last.holder ~= holder then
				last = { holder = holder, bank = 0, bags = 0 }
				item.holders[#item.holders + 1] = last
			end
			last[where] = last[where] + units
			item.units = item.units + units
		end
	end

	local characters = Characters(houseKey, filter.ownOnly)
	local summary = { characters = #characters, banks = 0 }
	for _, holder in ipairs(characters) do
		summary.banks = summary.banks + (holder.record.bank and 1 or 0)
		Add(holder, "bank", holder.record.bank)
		if filter.bags then
			Add(holder, "bags", holder.record.bags)
		end
	end
	local account = ns.db.holdings.account
	if account and not filter.ownOnly then
		Add({ label = ACCOUNT_BANK, bankSeen = account.seen }, "bank", account.items)
	end

	local entries, costs = {}, Costs()
	local cut = Market:CutIn(false)
	for _, key in ipairs(order) do
		local item, row = held[key], listings[key]
		local itemID = Market:SplitKey(key)
		local price, norm = row and row[1], usual[key]
		local entry = {
			key = key, item = itemID, link = Market:ListingLink(key), name = Market:ListingName(key),
			held = item.units, holders = item.holders,
			holder = #item.holders == 1 and item.holders[1].holder.label or ("%d holders"):format(#item.holders),
			price = price, usual = norm and norm[1], usualDays = norm and norm[2], trend = norm and norm[3],
			value = price and price * item.units,
			sold = row and row[5], listed = row and row[4] or 0,
		}
		if price and entry.usual then
			entry.above = (price - entry.usual) / entry.usual
			entry.extra = (price - entry.usual) * item.units
		end
		local paid = costs[key]
		if paid and paid.lost > 0 then
			entry.lost = paid.lost
		end
		if paid and paid.units > 0 then
			entry.costUnits, entry.paid = math.min(paid.units, item.units), paid.cost / paid.units
			entry.cost = entry.costUnits * entry.paid
			entry.gain = price and entry.costUnits * (price * (1 - cut) - entry.paid) - (entry.lost or 0)
		end
		if (filter.unpriced or price)
			and (not filter.aboveUsual or (entry.above or 0) > 0)
			and (not filter.falling or (entry.trend or 0) < 0)
			and (not filter.sellsDaily or (entry.sold or 0) >= 1)
			and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)) then
			entries[#entries + 1] = entry
		end
	end
	return entries, summary
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local search = ""

local function HomeLabel()
	return ns.FACTION_LABEL[ns.home.faction]
end

local COLUMNS = {
	{ key = "name", label = "Item", width = 116, left = true },
	{ key = "holder", label = "Held by", width = 70,
		tip = "Who holds it. Point at the row for details." },
	{ key = "held", label = "Held", width = 42,
		tip = "Units held; bound items left out." },
	{ key = "paid", label = "Paid", width = 72,
		tip = "Average cost of one, where History knows it." },
	{ key = "price", label = "Price", width = 72,
		tip = "Market value now in your house." },
	{ key = "usual", label = "Usual", width = 72,
		tip = "14-day median. None for rare listings or random-suffix gear." },
	{ key = "above", label = "vs usual", width = 56,
		tip = "Now against usual." },
	{ key = "trend", label = "Trend", width = 62,
		tip = "Steady change, % a week, over 14 days. Needs 7 days of listings." },
	{ key = "lost", label = "Lost", width = 56,
		tip = "Deposits lost listing it that no sale has made up for yet." },
	{ key = "gain", label = "Gain", width = 80,
		tip = "Selling what has a cost now, after the cut, less its cost and lost deposits." },
	{ key = "value", label = "Value", width = 76, tip = "All held, at today's price, before the cut." },
	{ key = "extra", label = "Extra", width = 76,
		tip = "Selling now against selling at usual." },
	{ key = "sold", label = "Sold/day", width = 54,
		tip = function()
			return Market:SoldPerDayTip(HomeLabel(), Holdings:House())
		end },
	{ key = "listed", label = "Listed", width = 50, tip = "Units listed at the last scan." },
}

local function Above(share)
	if not share then
		return DASH
	end
	local color = share < 0 and RED_FONT_COLOR or GREEN_FONT_COLOR
	return color:WrapTextInColorCode(("%+d%%"):format(share * 100 + (share < 0 and -0.5 or 0.5)))
end

local function Trend(weekly)
	if not weekly then
		return DASH
	elseif weekly == 0 then
		return GRAY_FONT_COLOR:WrapTextInColorCode("none")
	end
	return (weekly < 0 and RED_FONT_COLOR or GREEN_FONT_COLOR):WrapTextInColorCode(("%+d%%/wk"):format(weekly))
end

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(entry.holder)
	cells[3]:SetText(FormatLargeNumber(entry.held))
	cells[4]:SetText(Money(entry.paid))
	cells[5]:SetText(Money(entry.price))
	cells[6]:SetText(Money(entry.usual))
	cells[7]:SetText(Above(entry.above))
	cells[8]:SetText(Trend(entry.trend))
	cells[9]:SetText(ns.Trades.Lost(entry.lost))
	cells[10]:SetText(SignedMoney(entry.gain))
	cells[11]:SetText(Money(entry.value))
	cells[12]:SetText(SignedMoney(entry.extra))
	cells[13]:SetText(PerDay(entry.sold))
	cells[14]:SetText(entry.price and FormatLargeNumber(entry.listed) or DASH)
end

local function Days(seconds)
	return ("%d |4day:days;"):format(math.max(1, seconds / 86400 + 0.5))
end

-- Who holds how many of an item and where, and how old the news of a bank is.
local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.link or entry.item)
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	GameTooltip_AddNormalLine(GameTooltip, "Held by")
	for _, held in ipairs(entry.holders) do
		local parts = {}
		if held.bank > 0 then
			parts[#parts + 1] = held.holder.label == ACCOUNT_BANK and tostring(held.bank) or ("%d in the bank"):format(held.bank)
		end
		if held.bags > 0 then
			parts[#parts + 1] = ("%d in bags"):format(held.bags)
		end
		GameTooltip_AddHighlightLine(GameTooltip, ("%s: %s"):format(held.holder.label, table.concat(parts, ", ")))
		local age = held.bank > 0 and held.holder.bankSeen and time() - held.holder.bankSeen
		if age and age > BANK_IS_OLD_AFTER then
			GameTooltip_AddDisabledLine(GameTooltip, ("Bank seen %s ago"):format(Days(age)))
		end
	end
	if entry.paid then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddHighlightLine(GameTooltip, ("Paid %s for %d, %s each"):format(Money(entry.cost), entry.costUnits,
			Money(entry.paid)))
		if entry.costUnits < entry.held then
			GameTooltip_AddDisabledLine(GameTooltip, ("%d of unknown cost"):format(entry.held - entry.costUnits))
		end
	end
	if entry.lost then
		GameTooltip_AddColoredLine(GameTooltip, ("%s in deposits lost on listings no sale has made up for"):format(
			Money(entry.lost)), RED_FONT_COLOR, true)
	end
	if not entry.price then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddNormalLine(GameTooltip, "None listed now.", true)
	elseif entry.usualDays then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddDisabledLine(GameTooltip, ("Usual from %d of 14 days"):format(entry.usualDays))
	end
	GameTooltip:Show()
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.holdings
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Only what is above its usual price", "aboveUsual" },
		{ "Only what has been falling steadily", "falling" },
		{ "Only items that sell daily", "sellsDaily" },
		{ "Bags too, not only banks", "bags" },
		{ "Also what nobody is selling now", "unpriced" },
	}) do
		root:CreateCheckbox(option[1], function()
			return filter[option[2]]
		end, function()
			filter[option[2]] = not filter[option[2]]
			UI:Refresh(true)
		end)
	end

	root:CreateDivider()
	list:AddColumnsMenu(root)

	-- A character that was deleted or renamed stays until it is forgotten here. One that
	-- still plays is back the next time it logs in.
	local characters = ns.db.holdings.characters
	local ids = {}
	for id in pairs(characters) do
		ids[#ids + 1] = id
	end
	table.sort(ids, function(a, b)
		return FullName(characters[a]) < FullName(characters[b])
	end)
	if #ids > 0 then
		root:CreateDivider()
		local forget = root:CreateButton("Forget a character")
		for _, id in ipairs(ids) do
			forget:CreateButton(FullName(characters[id]), function()
				characters[id] = nil
				UI:Refresh(true)
			end)
		end
	end
end

------------------------------------------------------------------------
-- Week by week: a pane under the list for the item clicked
------------------------------------------------------------------------
local WEEK_ROWS = 6
local TITLE_HEIGHT = 20
local PANE_HEIGHT = TITLE_HEIGHT + 4 + W.HEADER_HEIGHT + 2 + WEEK_ROWS * W.ROW_HEIGHT + 6
local selected -- the row whose weeks show, or nil
local window, listInset, pane, paneTitle, weekList

local WEEK_COLUMNS = {
	{ key = "start", label = "Week of", width = 120, left = true },
	{ key = "median", label = "Price", width = 80, tip = "Middle of the week's daily market values." },
	{ key = "change", label = "Change", width = 64, tip = "Against the week before." },
	{ key = "low", label = "Low", width = 80, tip = "Lowest daily market value." },
	{ key = "high", label = "High", width = 80, tip = "Highest daily market value." },
	{ key = "listed", label = "Listed", width = 60, tip = "Units listed on an average day." },
	{ key = "days", label = "Days", width = 44, tip = "Days with a price." },
}

-- The weeks of an item, each with its change from the week before that had a price.
function Holdings:Weeks(itemID)
	local weeks = Market:Weeks(self:House(), itemID) or {}
	local now, previous = time(), nil
	for _, week in ipairs(weeks) do
		week.name = date("!%b %d", week.start) .. (week.start + 7 * 86400 > now and ", so far" or "")
		if week.median then
			week.change = previous and (week.median - previous) / previous or nil
			previous = week.median
		end
	end
	return weeks
end

local function FillWeekRow(cells, week)
	cells[1]:SetText(week.name)
	cells[2]:SetText(Money(week.median))
	cells[3]:SetText(Above(week.change))
	cells[4]:SetText(Money(week.low))
	cells[5]:SetText(Money(week.high))
	cells[6]:SetText(week.listed and FormatLargeNumber(week.listed) or DASH)
	cells[7]:SetText(week.days and tostring(week.days) or DASH)
end

local function ShowWeeks()
	if not selected then
		return
	end
	paneTitle:SetText(("%s, week by week in %s"):format(W.ColoredItemName(selected.item, selected.name), HomeLabel()))
	local weeks = Holdings:Weeks(selected.item)
	Market:Sort(weeks, weekList.sortKey, weekList.descending)
	weekList:SetEntries(weeks, true)
	weekList:SetMessage(#weeks == 0 and "No weekly prices yet: they come with the price history, every 6 hours." or nil)
end

-- The list fills the page, or makes room for the pane while a row is chosen.
local function Place()
	listInset:ClearAllPoints()
	listInset:SetPoint("TOPLEFT", window.Inset, "TOPLEFT")
	listInset:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -6, STATUS_HEIGHT + (selected and PANE_HEIGHT + 4 or 0))
	pane:SetShown(selected ~= nil)
end

-- A click on a row opens its weeks; a click on the same row closes them.
local function Select(entry)
	selected = (not selected or selected.key ~= entry.key) and entry or nil
	Place()
	ShowWeeks()
	list:UpdateSelection()
end

local function BuildPane()
	pane = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	pane:SetPoint("TOPLEFT", listInset, "BOTTOMLEFT", 0, -4)
	pane:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -6, STATUS_HEIGHT)
	paneTitle = pane:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	paneTitle:SetPoint("TOPLEFT", 10, -6)
	local area = CreateFrame("Frame", nil, pane)
	area:SetPoint("TOPLEFT", 0, -TITLE_HEIGHT)
	area:SetPoint("BOTTOMRIGHT")
	weekList = W.CreateList({
		parent = pane, inset = area, columns = WEEK_COLUMNS, sortKey = "start",
		hidden = function()
			return ns.db.options.hiddenWeekColumns
		end,
		item = function()
			return selected and selected.item
		end,
		fill = FillWeekRow,
		tooltip = function() end,
		rightClick = function() end,
		onSort = ShowWeeks,
	})
	pane:Hide()
end

local function Build(frame)
	page = CreateFrame("Frame", nil, frame)
	page:SetAllPoints()
	window = frame

	local searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(200, 20)
	searchBox:SetPoint("TOPLEFT", 76, -32)
	searchBox:HookScript("OnTextChanged", function(self)
		local text = self:GetText():lower()
		if text ~= search then
			search = text
			UI:Refresh(true)
		end
	end)

	local ownOnly = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
	ownOnly:SetSize(24, 24)
	ownOnly:SetPoint("LEFT", searchBox, "RIGHT", 12, 0)
	ownOnly.Text:SetText("This character only")
	ownOnly:SetChecked(ns.db.options.holdings.ownOnly)
	ownOnly:SetScript("OnClick", function(self)
		local checked = self:GetChecked()
		ns.db.options.holdings.ownOnly = checked
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		UI:Refresh(true)
	end)
	ownOnly:SetScript("OnEnter", function(self)
		W.ShowTip(self, "This character only",
			"Untick for every character and the account bank.")
	end)
	ownOnly:SetScript("OnLeave", GameTooltip_Hide)

	local options = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)

	listInset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")

	list = W.CreateList({
		parent = page, inset = listInset, columns = COLUMNS, sortKey = "extra",
		hidden = function()
			return ns.db.options.hiddenHoldingsColumns
		end,
		item = function(entry)
			return entry.item
		end,
		link = function(entry)
			return entry.link
		end,
		fill = FillRow,
		tooltip = ShowTooltip,
		rightClick = function(entry)
			UI.ShowItemLink(entry.item, entry.name)
		end,
		select = Select,
		isSelected = function(entry)
			return selected ~= nil and entry.key == selected.key
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
	BuildPane()
	Place()
end

-- Shows or hides the page inside the window; builds it the first time it is shown.
function Holdings:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local OPEN_A_BANK = "Open each character's bank once to read it."

local function Message(entries, summary)
	if not Holdings:House() then
		return "No faction yet, so no auction house."
	elseif not entries then
		return ("No prices for %s · %s yet.\n/reload, wait two minutes, then /reload again.")
			:format(ns.RealmsLabel(), HomeLabel())
	elseif #entries > 0 then
		return nil
	elseif summary.banks == 0 then
		return "No bank seen yet.\n" .. OPEN_A_BANK
	end
	return "Nothing matches.\nClear the search or loosen Options."
end

-- What the rows shown cost, of what has a cost and a price, what selling it now gains,
-- and the deposits lost listing them, of every row shown.
function Holdings:Totals(entries)
	local cost, gain, lost = 0, 0, 0
	for _, entry in ipairs(entries) do
		if entry.gain then
			cost, gain = cost + entry.cost, gain + entry.gain
		end
		lost = lost + (entry.lost or 0)
	end
	return cost, gain, lost
end

local function UpdateStatus(entries, summary)
	local houseKey = Holdings:House()
	local house = houseKey and Market:House(houseKey)
	if not house or not entries then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	local cost, gain, lost = Holdings:Totals(entries)
	UI.SetStatus(("%s · %s   |   %d |4character:characters;, %d |4bank:banks; seen   |   Paid %s, gain %s   |   Deposits lost %s   |   %s"):format(
		ns.RealmsLabel(), HomeLabel(), summary.characters, summary.banks, Money(cost), SignedMoney(gain), Money(lost),
		UI.PricesAge(house)))
end

function Holdings:Refresh(resetScroll)
	local filter = ns.db.options.holdings
	local entries, summary = self:List({
		aboveUsual = filter.aboveUsual, falling = filter.falling, sellsDaily = filter.sellsDaily, bags = filter.bags,
		unpriced = filter.unpriced, ownOnly = filter.ownOnly, search = search,
	})
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus(entries, summary)
	list:SetMessage(Message(entries, summary))
	ShowWeeks()
end
