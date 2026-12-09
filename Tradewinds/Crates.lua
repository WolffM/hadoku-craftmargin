-- The Crates tab: the cheapest way to fill each Waylaid Crate. A crate is filled with any one
-- of the goods it lists, then handed to Marcy Baker or Dokimi for Merchant's Favor and a
-- little silver; what it is filled with does not change the pay. A filled crate gives no
-- reputation of its own, but "You're Hired!" (since the hotfixes of 2026-12-08) asks for
-- three of them and gives 3000. The tab sets each crate's price beside its cheapest fill.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, DASH = W.Money, W.DASH

local Crates = {}
ns.Crates = Crates

-- crate item -> { tier, gathered, fills = { { item, count }, ... } } (Sources.lua).
local crates = Tradewinds_Sources and Tradewinds_Sources.crates or {}

local STATUS_HEIGHT = 26
local TIERS = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local TIER_ORDER = { Apprentice = 1, Journeyman = 2, Expert = 3, Artisan = 4 }
-- What a filled crate pays, by tier, from timesaver.gg (checked 2026-12-01): Merchant's
-- Favor and copper, a crate of crafted goods twice one of gathered. Nobody has published the
-- silver of an Artisan crate, and its Favor comes from players' reports.
local PAY = {
	Apprentice = { favor = 5, copper = 250 },
	Journeyman = { favor = 10, copper = 500 },
	Expert = { favor = 15, copper = 750 },
	Artisan = { favor = 20, unconfirmed = true },
}
-- "You're Hired!": three stocked crates for 3000 reputation, once per character. Its quest
-- for the Alliance and for the Horde.
local HIRED_CRATES, HIRED_REP = 3, 3000
local HIRED_QUESTS = { 100360, 100361 }

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- What `count` of an item cost in the house now, at its market value: { item, count, cost,
-- listed, short (fewer listed than it takes) }.
local function Fill(listings, itemID, count)
	local row = listings[itemID]
	local each = row and (row[1] or row[2])
	local listed = row and row[4] or 0
	return { item = itemID, count = count, cost = each and each * count, listed = listed, short = listed < count }
end

local function HiredDone()
	for _, quest in ipairs(HIRED_QUESTS) do
		if C_QuestLog.IsQuestFlaggedCompleted ~= nil and C_QuestLog.IsQuestFlaggedCompleted(quest) then
			return true
		end
	end
	return false
end

-- Every crate, priced in this character's faction's house, that passes the filter; nil when
-- the house has no prices. Each crate's fill is the cheapest of its ways that has enough
-- listed, else the cheapest. filter: tier (nil for any), listed (only crates on the auction
-- house now), search (lower case, may be "").
function Crates:List(filter)
	local houseKey = ns.Holdings:House()
	local listings = houseKey and Market:HouseListings(houseKey)
	if not listings then
		return nil
	end
	local entries = {}
	for crate, info in pairs(crates) do
		local row, pay = listings[crate], PAY[info.tier] or {}
		local double = info.gathered and 1 or 2
		local entry = {
			key = crate, item = crate, name = (Market:ItemName(crate):gsub("^Waylaid Crate: ", "")), tier = info.tier,
			tierIndex = TIER_ORDER[info.tier], cratePrice = row and (row[2] or row[1]), cratesListed = row and row[4] or 0,
			favor = pay.favor and pay.favor * double, copper = pay.copper and pay.copper * double,
			unconfirmed = pay.unconfirmed, fills = {},
		}
		for _, way in ipairs(info.fills) do
			local fill = Fill(listings, way[1], way[2])
			entry.fills[#entry.fills + 1] = fill
			local better = fill.cost and (not entry.fill or (entry.fill.short and not fill.short)
				or (entry.fill.short == fill.short and fill.cost < entry.fill.cost))
			if better then
				entry.fill = fill
			end
		end
		table.sort(entry.fills, function(a, b)
			return (a.cost or math.huge) < (b.cost or math.huge)
		end)
		entry.fillName = entry.fill and Market:ItemName(entry.fill.item)
		entry.fillCost = entry.fill and entry.fill.cost
		entry.total = entry.cratePrice and entry.fillCost and entry.cratePrice + entry.fillCost
		entry.perFavor = entry.total and entry.favor and entry.total / entry.favor
		if (not filter.tier or entry.tier == filter.tier)
			and (not filter.listed or entry.cratePrice ~= nil)
			and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)
				or (entry.fillName or ""):lower():find(filter.search, 1, true)) then
			entries[#entries + 1] = entry
		end
	end
	return entries
end

-- What the three cheapest crates come to, crate and fill: the cheapest way through "You're
-- Hired!". A crate can be bought more than once, so the cheapest one may count three times,
-- as far as there are crates listed. nil when fewer than three can be bought.
function Crates:Cheapest(entries)
	local open = {}
	for _, entry in ipairs(entries) do
		if entry.total then
			open[#open + 1] = entry
		end
	end
	table.sort(open, function(a, b)
		return a.total < b.total
	end)
	local total, left = 0, HIRED_CRATES
	for _, entry in ipairs(open) do
		local take = math.min(left, entry.cratesListed)
		total, left = total + take * entry.total, left - take
		if left == 0 then
			return total
		end
	end
	return nil
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list
local search = ""

local COLUMNS = {
	{ key = "name", label = "Crate", width = 150, left = true },
	{ key = "tierIndex", label = "Tier", width = 70,
		tip = "Apprentice and Journeyman crates need level 10, Expert level 20, Artisan level 35." },
	{ key = "cratePrice", label = "Crate", width = 66, tip = "The cheapest empty crate on your auction house now." },
	{ key = "cratesListed", label = "Listed", width = 48, tip = "Empty crates on the auction house now." },
	{ key = "fillName", label = "Cheapest fill", width = 150, left = true,
		tip = "The cheapest of the goods it can be filled with, at their market value, with enough of them listed. Point at the row for every way to fill it." },
	{ key = "fillCost", label = "Fill", width = 66, tip = "What the cheapest fill costs: the units it takes, at their market value now." },
	{ key = "total", label = "Total", width = 70, tip = "The crate and its fill." },
	{ key = "favor", label = "Favor", width = 46,
		tip = "Merchant's Favor a filled crate pays: 5, 10, 15 or 20 by tier, twice that for crafted goods (Fabrics, Ingots, Parts). Artisan figures are players' reports." },
	{ key = "perFavor", label = "Per Favor", width = 66, tip = "The total for each Merchant's Favor." },
}

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(entry.tier)
	cells[3]:SetText(Money(entry.cratePrice))
	cells[4]:SetText(entry.cratesListed > 0 and tostring(entry.cratesListed) or DASH)
	local fill = entry.fill
	local text = fill and ("%d x %s"):format(fill.count, entry.fillName) or DASH
	cells[5]:SetText(fill and fill.short and RED_FONT_COLOR:WrapTextInColorCode(text) or text)
	cells[6]:SetText(Money(entry.fillCost))
	cells[7]:SetText(Money(entry.total))
	cells[8]:SetText(entry.favor and tostring(entry.favor) or DASH)
	cells[9]:SetText(Money(entry.perFavor))
end

local function Line(text)
	GameTooltip_AddHighlightLine(GameTooltip, text, true)
end

local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.item)
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	Line(entry.cratePrice and ("The cheapest of %d empty crates on the auction house costs %s."):format(entry.cratesListed, Money(entry.cratePrice))
		or "No empty crates on the auction house now.")
	GameTooltip_AddNormalLine(GameTooltip, "Fill it with any one of")
	for _, fill in ipairs(entry.fills) do
		local text = ("%d %s: %s, %d listed"):format(fill.count, Market:ItemName(fill.item), Money(fill.cost), fill.listed)
		if fill.short then
			GameTooltip_AddColoredLine(GameTooltip, text .. ", too few", RED_FONT_COLOR, true)
		else
			Line(text)
		end
	end
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	if entry.favor then
		Line(("Pays %d Merchant's Favor%s%s, whatever fills it."):format(entry.favor,
			entry.copper and (" and " .. Money(entry.copper)) or "", entry.unconfirmed and " (as players report it)" or ""))
	end
	Line("A filled crate gives no reputation of its own; \"You're Hired!\" asks for three of any tier.")
	GameTooltip:Show()
end

-- The empty crate, and its cheapest fill.
local function Shopping(entry)
	local wanted = { W.ShoppingItem(entry.item, 1) }
	if entry.fill then
		wanted[#wanted + 1] = W.ShoppingItem(entry.fill.item, entry.fill.count)
	end
	return wanted
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.crates
	root:CreateTitle("Tier")
	for _, tier in ipairs({ false, unpack(TIERS) }) do
		root:CreateRadio(tier or "Any tier", function()
			return (filter.tier or false) == tier
		end, function()
			filter.tier = tier or nil
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	root:CreateTitle("Show")
	root:CreateCheckbox("Only crates on the auction house", function()
		return filter.listed
	end, function()
		filter.listed = not filter.listed
		UI:Refresh(true)
	end)
	root:CreateDivider()
	list:AddColumnsMenu(root)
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

	local options = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT")
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	list = W.CreateList({
		parent = page, inset = inset, columns = COLUMNS, sortKey = "perFavor",
		hidden = function()
			return ns.db.options.hiddenCratesColumns
		end,
		item = function(entry)
			return entry.item
		end,
		fill = FillRow,
		tooltip = ShowTooltip,
		rightClick = function(entry)
			UI.ShowItemLink(entry.item)
		end,
		shop = Shopping,
		onSort = function()
			UI:Refresh(true)
		end,
	})
	-- The cheapest Favor first.
	list.descending = false
end

-- Shows or hides the page inside the window; builds it the first time it is shown.
function Crates:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function Message(entries)
	if not ns.Holdings:House() then
		return "This character has no faction yet, so it has no auction house to watch."
	elseif not next(crates) then
		return "This copy of Tradewinds has no list of Waylaid Crates."
	elseif not entries then
		return ("No auction prices for %s · %s yet.\nType /reload so the price updater learns about this auction house,\nwait for its next run (up to two minutes), then /reload again.")
			:format(ns.RealmsLabel(), ns.FACTION_LABEL[ns.home.faction])
	elseif #entries == 0 then
		return "Nothing matches.\nClear the search, or loosen the filters under Options."
	end
end

local function UpdateStatus(entries)
	local houseKey = ns.Holdings:House()
	local house = houseKey and Market:House(houseKey)
	if not house or not entries then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	local hired
	if HiredDone() then
		hired = "You're Hired! is done on this character"
	else
		local cheapest = Crates:Cheapest(entries)
		hired = cheapest and ("You're Hired! (%d rep): the three cheapest crates come to %s"):format(HIRED_REP, Money(cheapest))
			or "fewer than three crates to buy"
	end
	UI.SetStatus(("%s · %s   |   %s   |   %s"):format(ns.RealmsLabel(), ns.FACTION_LABEL[ns.home.faction], hired,
		UI.PricesAge(house)))
end

function Crates:Refresh(resetScroll)
	local filter = ns.db.options.crates
	local entries = self:List({ tier = filter.tier, listed = filter.listed, search = search })
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus(entries)
	list:SetMessage(Message(entries))
end
