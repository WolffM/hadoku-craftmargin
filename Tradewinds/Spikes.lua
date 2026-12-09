-- The Spikes tab: cheap goods whose price jumps now and then, and what holding them
-- for the next jump costs. An auction only loses its deposit when it does not sell, and
-- for many cheap goods a day's deposit is a few copper, so a listing at the spike price
-- can wait a long time. The tab ranks items by how many days of that one sale pays for.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, SignedMoney, Percent, PerDay, DASH = W.Money, W.SignedMoney, W.Percent, W.PerDay, W.DASH

local Spikes = {}
ns.Spikes = Spikes

local STATUS_HEIGHT = 26
-- An item is spiking now at this many times its usual price, as the updater counts a
-- spike day; it has not spiked yet below NOT_YET times.
local SPIKING = 3
local NOT_YET = 1.5
-- A product at this many times its usual price makes its reagents part of the wave.
local WAVE = 2
-- One spike day is as often a fluke as a pattern: a row needs this many, or to be spiking now.
local MIN_SPIKE_DAYS = 2
-- A busy market: at least this many units usually listed. Fewer, and a spike is a few
-- listings somebody asks too much for.
local BUSY = 100
-- A faction house keeps 2.5% of what a vendor pays for each hour of an auction, at every
-- auction length: a day's listing costs 60% of it. A listing never costs less than 1c.
local DAY_RATE = 0.60
local LEAST_DEPOSIT = 1

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- An item's price now as a multiple of its usual one, or nil.
local function Multiple(listings, usual, itemID)
	local row, norm = listings[itemID], usual[itemID]
	if row and row[1] and norm and norm[1] > 0 then
		return row[1] / norm[1]
	end
end

-- The products of recipes an item is a reagent of that are spiking now: { name, multiple },
-- the most spiked first.
local function Wave(listings, usual, itemID)
	local found, seen = {}, {}
	for _, recipe in ipairs(Market:RecipesUsing(itemID)) do
		local product = recipe.product
		local multiple = not seen[product] and Multiple(listings, usual, product)
		seen[product] = true
		if multiple and multiple >= WAVE then
			found[#found + 1] = { name = Market:KnownItemName(product) or recipe.name, multiple = multiple }
		end
	end
	table.sort(found, function(a, b)
		return a.multiple > b.multiple
	end)
	return found
end

-- What spiked in this character's house this month, is spiking now, or goes into what is
-- spiking now while it has not moved yet; what spiked pays at its spike price. Returns nil
-- when the house has no prices; the second value counts the items that spiked. filter: notYet (only what is under 1.5 times its usual price now), wave
-- (only reagents of what is spiking now), craftable (only what a character of the account
-- can craft), busy (only items with 100 units or more usually listed), search (lower case).
function Spikes:List(filter)
	local houseKey = ns.Holdings:House()
	local listings = houseKey and Market:HouseListings(houseKey)
	if not listings then
		return nil
	end
	local usual, spiked = Market:HouseUsual(houseKey), Market:HouseSpikes(houseKey)
	local ceilings = Market:HouseCeilings(houseKey)
	local candidates, counted = {}, 0
	for itemID, spike in pairs(spiked) do
		candidates[itemID] = spike[2] >= MIN_SPIKE_DAYS or nil
		counted = counted + 1
	end
	-- Units that left at a spike price in an hour the daily history averaged away.
	for itemID, ceiling in pairs(ceilings) do
		local norm = usual[itemID]
		if ceiling[2] and norm and ceiling[2] >= norm[1] * SPIKING then
			counted = counted + (spiked[itemID] and 0 or 1)
			candidates[itemID] = true
		end
	end
	local waves = {}
	for itemID in pairs(usual) do
		local multiple = Multiple(listings, usual, itemID)
		if multiple and multiple >= SPIKING then
			candidates[itemID] = true
		elseif multiple and multiple < NOT_YET then
			waves[itemID] = Wave(listings, usual, itemID)
			candidates[itemID] = candidates[itemID] or (waves[itemID][1] ~= nil or nil)
		end
	end

	local cut = Market:CutIn(false)
	local entries = {}
	for itemID in pairs(candidates) do
		local norm, row, spike, ceiling = usual[itemID], listings[itemID], spiked[itemID], ceilings[itemID]
		-- What a vendor sells never runs short, so it cannot spike for long.
		if norm and not ns.GetVendorBuyPrice(itemID) then
			local now = row and row[1]
			local multiple = Multiple(listings, usual, itemID)
			local spikingNow = multiple ~= nil and multiple >= SPIKING
			local entry = {
				key = itemID, item = itemID, name = Market:ItemName(itemID),
				usual = norm[1], now = now, multiple = multiple,
				spikeDays = spike and spike[2] or 0,
				-- Spiking now with no spike day yet, today's price is the spike. Without either,
				-- it is in the wave alone, and there is no spike price to count on.
				spike = spike and spike[3] or (ceiling and ceiling[2]) or (spikingNow and now or nil),
				peak = math.max(spike and spike[4] or 0, ceiling and ceiling[2] or 0, spikingNow and now or 0),
				hourHigh = ceiling and ceiling[1], paid = ceiling and ceiling[2],
				usuallyListed = spike and spike[1] or (row and row[4]),
				listed = row and row[4] or 0, sold = row and row[5],
				spikingNow = spikingNow,
				cost = norm[1], how = "buy",
			}
			local offer = Market:CraftOffer(itemID)
			if offer and offer.each < entry.cost then
				entry.cost, entry.how, entry.who = offer.each, "craft", offer.who
			end
			entry.peak = entry.peak > 0 and entry.peak or nil
			entry.wave = waves[itemID] or {}
			entry.waveTop = entry.wave[1] and entry.wave[1].multiple
			entry.profit = entry.spike and entry.spike * (1 - cut) - entry.cost
			entry.margin = entry.profit and entry.cost > 0 and entry.profit / entry.cost or nil
			local sells = ns.GetVendorSellPrice(itemID)
			if sells then
				entry.vendor = sells
				entry.deposit = math.max(sells * DAY_RATE, LEAST_DEPOSIT)
				entry.days = entry.profit and entry.profit / entry.deposit
			else
				entry.waiting = true
			end
			if (entry.profit == nil or entry.profit > 0)
				and (not filter.notYet or (multiple ~= nil and multiple < NOT_YET))
				and (not filter.wave or entry.waveTop ~= nil)
				and (not filter.craftable or offer ~= nil)
				and (not filter.busy or (entry.usuallyListed or 0) >= BUSY)
				and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)) then
				entries[#entries + 1] = entry
			end
		end
	end
	return entries, counted
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list
local search = ""

local function HomeLabel()
	return ns.FACTION_LABEL[ns.home.faction]
end

local COLUMNS = {
	{ key = "name", label = "Item", width = 152, left = true },
	{ key = "usual", label = "Usual", width = 62,
		tip = "What it usually goes for in your auction house: the middle one of its daily market values over the last 14 days." },
	{ key = "now", label = "Now", width = 62,
		tip = "Its market value now. Green: spiking now, at three times its usual price or more." },
	{ key = "spike", label = "Spike", width = 62,
		tip = "What it goes for on a spike day: the middle of its spike days this month. A spike day is a day whose market value is three times the usual price or more, with at least a quarter of the usual units listed." },
	{ key = "peak", label = "Peak", width = 62,
		tip = "The dearest it has been this month: its dearest spike day, or the dearest an hourly scan saw units leave at, or today's price, whichever is highest." },
	{ key = "spikeDays", label = "Spikes", width = 44, tip = "How many days of the last month it spiked." },
	{ key = "cost", label = "Cost", width = 62,
		tip = "What one costs you: crafted by a recipe one of your characters knows, when that is cheaper, or bought at its usual price." },
	{ key = "deposit", label = "Deposit", width = 58,
		tip = "What keeping one listed for a day costs: 60% of what a vendor pays for it, whatever the auction length. The house keeps it only when the auction does not sell." },
	{ key = "margin", label = "Margin", width = 64,
		tip = "Profit of one sale at the spike price, after the house's cut, as a share of the cost." },
	{ key = "days", label = "Days", width = 62,
		tip = "How many days of keeping one listed a single sale at the spike price pays for: the cheaper a listing and the dearer the spike, the longer you can wait for it." },
	{ key = "listed", label = "Listed", width = 54, tip = "Units listed in your auction house at the last scan." },
	{ key = "sold", label = "Sold/day", width = 54,
		tip = function()
			return Market:SoldPerDayTip(HomeLabel(), ns.Holdings:House())
		end },
	{ key = "waveTop", label = "Wave", width = 52,
		tip = "Something it is a reagent of is spiking now, at two times its usual price or more, while it is still under one and a half times its own. Fire Oil fits the pattern: a cheap reagent of Elixir of Holy Power, which spiked with it. The most spiked product's multiple; point at the row for all of them." },
}

local function Times(multiple)
	return ("%.1fx"):format(multiple)
end

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(Money(entry.usual))
	local now = Money(entry.now)
	cells[3]:SetText(entry.spikingNow and GREEN_FONT_COLOR:WrapTextInColorCode(now) or now)
	cells[4]:SetText(Money(entry.spike))
	cells[5]:SetText(Money(entry.peak))
	cells[6]:SetText(entry.spikeDays > 0 and tostring(entry.spikeDays) or DASH)
	cells[7]:SetText(Money(entry.cost))
	cells[8]:SetText(Money(entry.deposit))
	cells[9]:SetText(Percent(entry.margin))
	cells[10]:SetText(entry.days and FormatLargeNumber(math.floor(entry.days)) or DASH)
	cells[11]:SetText(FormatLargeNumber(entry.listed))
	cells[12]:SetText(PerDay(entry.sold))
	cells[13]:SetText(entry.waveTop and GREEN_FONT_COLOR:WrapTextInColorCode(Times(entry.waveTop)) or DASH)
end

local function Line(text)
	GameTooltip_AddHighlightLine(GameTooltip, text, true)
end

local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.item)
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	if entry.spikeDays > 0 then
		Line(("Spiked on %d |4day:days; of the last month: to %s as a rule, %s at most. About %s are usually listed."):format(
			entry.spikeDays, Money(entry.spike), Money(entry.peak), FormatLargeNumber(entry.usuallyListed or 0)))
	end
	if entry.hourHigh then
		Line(entry.paid
			and ("At the hourly scans: the cheapest reached %s, and units left while it cost %s."):format(Money(entry.hourHigh), Money(entry.paid))
			or ("At the hourly scans: the cheapest reached %s, but no units left at that price."):format(Money(entry.hourHigh)))
	end
	if entry.spikingNow then
		GameTooltip_AddColoredLine(GameTooltip, ("Spiking now: %s, %s its usual price."):format(Money(entry.now), Times(entry.multiple)),
			GREEN_FONT_COLOR, true)
	elseif not entry.now then
		Line(("None listed in the %s auction house now."):format(HomeLabel()))
	end
	-- What crafting it costs, the item's own tooltip already says.
	if entry.how == "buy" then
		Line(("Bought at its usual price: %s."):format(Money(entry.cost)))
	end
	if entry.waiting then
		Line("Its vendor price is still loading, so the deposit is not known yet.")
	else
		local deposit = entry.vendor * DAY_RATE < LEAST_DEPOSIT
			and ("A listing costs at least %s, however little a vendor pays."):format(Money(LEAST_DEPOSIT))
			or ("A day's listing costs %s a unit, 60%% of the %s a vendor pays."):format(Money(entry.deposit), Money(entry.vendor))
		if entry.days then
			deposit = deposit .. (" One sale at the spike price pays for %s days of it."):format(FormatLargeNumber(math.floor(entry.days)))
		else
			deposit = deposit .. " It has not spiked this month, so there is no spike price to weigh that against."
		end
		Line(deposit)
	end
	if entry.waveTop then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddNormalLine(GameTooltip, ("A reagent of what is spiking now, while it is at %s its own usual price:"):format(
			Times(entry.multiple)), true)
		for _, product in ipairs(entry.wave) do
			Line(("%s: %s its usual price"):format(product.name, Times(product.multiple)))
		end
	end
	GameTooltip:Show()
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.spikes
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Only what has not spiked yet", "notYet" },
		{ "Only reagents of what is spiking now", "wave" },
		{ "Only what you can craft", "craftable" },
		{ "Only busy markets (100 or more usually listed)", "busy" },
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
		parent = page, inset = inset, columns = COLUMNS, sortKey = "days",
		hidden = function()
			return ns.db.options.hiddenSpikesColumns
		end,
		item = function(entry)
			return entry.item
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
function Spikes:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function Message(entries)
	local houseKey = ns.Holdings:House()
	if not houseKey then
		return "This character has no faction yet, so it has no auction house to watch."
	elseif not entries then
		return ("No auction prices for %s · %s yet.\nType /reload so the price updater learns about this auction house,\nwait for its next run (up to two minutes), then /reload again.")
			:format(ns.RealmsLabel(), HomeLabel())
	elseif not Market:House(houseKey).spikes then
		return "These prices come from an older price updater, without spikes.\nUpdate Tradewinds' updater, wait for its next run, then /reload."
	elseif #entries == 0 then
		return "Nothing matches.\nClear the search, or loosen the filters under Options."
	end
end

local function UpdateStatus(counted)
	local houseKey = ns.Holdings:House()
	local house = houseKey and Market:House(houseKey)
	if not house then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	UI.SetStatus(("%s · %s   |   %s |4item:items; spiked this month   |   %s"):format(
		ns.RealmsLabel(), HomeLabel(), FormatLargeNumber(counted or 0), UI.PricesAge(house)))
end

-- Returns whether a vendor price is still loading, so the window redraws when it arrives.
function Spikes:Refresh(resetScroll)
	local filter = ns.db.options.spikes
	local entries, counted = self:List({
		notYet = filter.notYet, wave = filter.wave, craftable = filter.craftable, busy = filter.busy, search = search,
	})
	local waiting = false
	for _, entry in ipairs(entries or {}) do
		waiting = waiting or entry.waiting == true
	end
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus(counted)
	list:SetMessage(Message(entries))
	return waiting
end
