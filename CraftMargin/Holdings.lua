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
-- What the house would know a bag slot's item by: its id, or for a random-suffix variant
-- "item-bonus list". The bonus lists are the fields after the thirteenth of an item link.
local function SlotKey(info)
	local payload = info.hyperlink and info.hyperlink:match("|Hitem:([^|]+)|h")
	if payload then
		local fields = {}
		for field in (payload .. ":"):gmatch("([^:]*):") do
			fields[#fields + 1] = field
		end
		local bonus = fields[13] == "1" and tonumber(fields[14])
		if bonus and Market:IsSuffix(bonus) then
			return ("%d-%d"):format(info.itemID, bonus)
		end
	end
	return info.itemID
end

-- Adds what a bag or bank tab holds to `items`: key -> units. What is bound to the
-- character cannot be sold, so it is left out.
local function CountContainer(bag, items)
	for slot = 1, C_Container.GetContainerNumSlots(bag) do
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if info and info.itemID and not info.isBound then
			local key = SlotKey(info)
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

-- What the characters of this character's house hold, each item once, that passes the
-- filter. Returns nil when the house has no prices in the data file. The second value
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

	local entries = {}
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
	{ key = "name", label = "Item", width = 140, left = true },
	{ key = "holder", label = "Held by", width = 84,
		tip = "Who holds it. Point at the row for how many each holds, and whether in the bank or in bags." },
	{ key = "held", label = "Held", width = 48,
		tip = "Units held by all of them together. What is bound to a character is left out: it cannot be sold." },
	{ key = "price", label = "Price", width = 80,
		tip = "Market value of one unit in your auction house now: the average of the cheapest 15% of units listed." },
	{ key = "usual", label = "Usual", width = 80,
		tip = "What it usually goes for there: the middle one of its daily market values over the last 14 days, today left out.\n\nNone for an item listed on fewer than 5 of those days, nor for gear with a random suffix." },
	{ key = "above", label = "vs usual", width = 62,
		tip = "How far the price now is above (+) or below (-) the usual one." },
	{ key = "trend", label = "Trend", width = 76,
		tip = "Which way the price has been going, in percent a week, when its daily market values of the last 14 days moved steadily one way. \"none\" when they did not: up one day and down the next is no trend.\n\nWhat falls steadily is worth less the longer you hold it. Needs 7 days with a listing." },
	{ key = "value", label = "Value", width = 84, tip = "All you hold at the price now, before the house's cut." },
	{ key = "extra", label = "Extra", width = 84,
		tip = "What selling all of it now would bring over selling it at the usual price: units held times the difference." },
	{ key = "sold", label = "Sold/day", width = 56,
		tip = function()
			return Market:SoldPerDayTip(HomeLabel(), Holdings:House())
		end },
	{ key = "listed", label = "Listed", width = 56, tip = "Units listed in your auction house at the last scan." },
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
	cells[4]:SetText(Money(entry.price))
	cells[5]:SetText(Money(entry.usual))
	cells[6]:SetText(Above(entry.above))
	cells[7]:SetText(Trend(entry.trend))
	cells[8]:SetText(Money(entry.value))
	cells[9]:SetText(SignedMoney(entry.extra))
	cells[10]:SetText(PerDay(entry.sold))
	cells[11]:SetText(entry.price and FormatLargeNumber(entry.listed) or DASH)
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
			GameTooltip_AddDisabledLine(GameTooltip, ("That bank was last seen %s ago."):format(Days(age)))
		end
	end
	if not entry.price then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddNormalLine(GameTooltip, ("None listed in the %s auction house now."):format(HomeLabel()), true)
	elseif entry.usualDays then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddDisabledLine(GameTooltip, ("Usual price from %d of the last 14 days."):format(entry.usualDays))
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

local function Build(frame)
	page = CreateFrame("Frame", nil, frame)
	page:SetAllPoints()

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
			"Shows only what the character you are playing holds. Untick it to see every character that sells in this auction house, and the account's bank.")
	end)
	ownOnly:SetScript("OnLeave", GameTooltip_Hide)

	local options = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT")
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	list = W.CreateList({
		parent = page, inset = inset, columns = COLUMNS, sortKey = "extra",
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
		onSort = function()
			UI:Refresh(true)
		end,
	})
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

local OPEN_A_BANK = "CraftMargin can only read a bank while it is open:\nvisit the bank once on each character, and again after moving things in or out."

local function Message(entries, summary)
	if not Holdings:House() then
		return "This character has no faction yet, so it has no auction house to price its holdings in."
	elseif not entries then
		return ("No auction prices for %s · %s yet.\nType /reload so the price updater learns about this auction house,\nwait for its next run (up to ten minutes), then /reload again.")
			:format(ns.RealmsLabel(), HomeLabel())
	elseif #entries > 0 then
		return nil
	elseif summary.banks == 0 then
		return "No bank seen yet.\n" .. OPEN_A_BANK
	end
	return "Nothing matches.\nClear the search, or loosen the filters under Options."
end

local function UpdateStatus(summary)
	local houseKey = Holdings:House()
	local house = houseKey and Market:House(houseKey)
	if not house then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	UI.SetStatus(("%s · %s   |   %d |4character:characters;, %d |4bank:banks; seen   |   %s"):format(
		ns.RealmsLabel(), HomeLabel(), summary.characters, summary.banks, UI.PricesAge(house)))
end

function Holdings:Refresh(resetScroll)
	local filter = ns.db.options.holdings
	local entries, summary = self:List({
		aboveUsual = filter.aboveUsual, falling = filter.falling, sellsDaily = filter.sellsDaily, bags = filter.bags,
		unpriced = filter.unpriced, ownOnly = filter.ownOnly, search = search,
	})
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus(summary)
	list:SetMessage(Message(entries, summary))
end
