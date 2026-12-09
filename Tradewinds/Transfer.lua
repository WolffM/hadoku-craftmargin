-- The Blackwater tab: every item this character's auction house or Blackwater has listed
-- and the other has a price for, and what carrying it from one to the other would earn.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, SignedMoney, Percent, PerDay = W.Money, W.SignedMoney, W.Percent, W.PerDay

local Transfer = {}
ns.Transfer = Transfer

local STATUS_HEIGHT = 26
-- Where to buy: in the character's own house, or at Blackwater. The other is where to sell.
local HOME, AWAY = "home", "away"
-- The total counts no more units than the house they are sold in sells in this many days.
local SELL_DAYS = 7

------------------------------------------------------------------------
-- The comparison
------------------------------------------------------------------------
-- What selling one unit leaves after the house's cut and the deposit. The second value
-- is true while the item's vendor price, which the deposit is a share of, is loading.
local function Proceeds(itemID, price, neutral)
	local deposit = Market:DepositIn(itemID, 1, neutral)
	return price * (1 - Market:CutIn(neutral)) - (deposit or 0), deposit == nil
end

-- A price row of the past: the house has none listed, so there is nothing to buy there.
local function IsPast(row)
	return row.hours ~= nil or row.regional == true
end

-- How many of the units a house lists cost less than `worth`, the most and the fewest it
-- could be. A scan gives the lowest price and the median of them, not each listing: below
-- the median lie half the units, so a median under `worth` makes half of them sure and all
-- of them possible; a lowest price under it makes one sure and up to half possible.
local function UnitsBelow(row, worth)
	local listed = row[4] or 0
	local lowest = row[2] or row[1]
	local median = row[3] or lowest
	if listed == 0 or worth <= lowest then
		return 0, 0
	elseif worth > median then
		return math.ceil(listed / 2), listed
	end
	return 1, math.max(1, math.floor(listed / 2))
end

-- One listing in two houses. home and away are its price rows:
-- { market value, lowest buyout, median, units listed, sold per day }, one of which may
-- be of the past. usual: what it usually goes for at home, or nil. A sale at home is
-- counted at that or today's price, whichever is less: a price far above the usual is
-- often a listing or two nobody buys. Returns nil when it cannot be bought in the
-- direction asked for.
local function Compare(key, home, away, direction, usual)
	local basis = ns.db.options.basis
	local homePrice, awayPrice = home[basis] or home[1], away[basis] or away[1]
	if not homePrice or not awayPrice or homePrice <= 0 or awayPrice <= 0 then
		return nil
	end
	local itemID = Market:SplitKey(key)
	local soldAway, waitingAway = Proceeds(itemID, awayPrice, true)
	local soldHome, waitingHome = Proceeds(itemID, usual and math.min(homePrice, usual) or homePrice, false)
	local profit = {
		[HOME] = not IsPast(home) and soldAway - homePrice or nil,
		[AWAY] = not IsPast(away) and soldHome - awayPrice or nil,
	}
	-- Without a direction asked for, the one that earns more, or loses less.
	local buy = direction
		or (profit[HOME] and (not profit[AWAY] or profit[HOME] >= profit[AWAY]) and HOME or AWAY)
	if not profit[buy] then
		return nil
	end
	local entry = {
		key = key, item = itemID, link = Market:ListingLink(key), name = Market:ListingName(key),
		home = homePrice, away = awayPrice, usual = usual, aboveUsual = usual ~= nil and homePrice > usual,
		homePast = IsPast(home) and home or nil, awayPast = IsPast(away) and away or nil,
		buy = buy, profit = profit[buy],
		margin = profit[buy] / (buy == HOME and homePrice or awayPrice),
		soldHome = home[5], soldAway = away[5],
		sold = buy == HOME and away[5] or buy == AWAY and home[5], -- where it is to be sold
		homeListed = home[4] or 0, awayListed = away[4] or 0,
		waiting = waitingAway or waitingHome,
	}
	-- How many units where it is bought are cheap enough to carry; how many of them the
	-- house it is sold in takes in SELL_DAYS; and what those earn together.
	if entry.profit > 0 then
		entry.cheap, entry.cheapMost = UnitsBelow(buy == HOME and home or away, buy == HOME and soldAway or soldHome)
		entry.units, entry.unitsMost = entry.cheap, entry.cheapMost
		local days = entry.sold and math.floor(entry.sold * SELL_DAYS)
		if days and days < entry.cheapMost then
			entry.sellLimit = days
			entry.units, entry.unitsMost = math.min(entry.cheap, days), days
		end
		entry.total, entry.totalMost = entry.units * entry.profit, entry.unitsMost * entry.profit
	end
	return entry
end

-- The keys of the two houses compared, or nil for a character without a faction.
function Transfer:Houses()
	if ns.home.faction == "neutral" then
		return nil
	end
	return ns.HouseKey(ns.home.faction), ns.HouseKey("neutral")
end

-- What one house has listed and the other has a price for, that passes the filter.
-- Returns nil when a house has no prices in the data file.
-- filter: direction ("any", "home" to buy in the character's house, "away" to buy at
-- Blackwater), profitable, sellsDaily (in the house it is to be sold in), unlisted (also
-- what the house it is to be sold in has none of right now, at a price of the past),
-- search (lower case, may be "").
function Transfer:List(filter)
	local homeKey, awayKey = self:Houses()
	local home, away = homeKey and Market:HouseListings(homeKey), awayKey and Market:HouseListings(awayKey)
	if not home or not away then
		return nil
	end
	local homePast = filter.unlisted and Market:HousePast(homeKey) or {}
	local awayPast = filter.unlisted and Market:HousePast(awayKey) or {}
	local direction = filter.direction ~= "any" and filter.direction or nil
	local usual = Market:HouseUsual(homeKey) or {}
	local list = {}
	local function Add(key, homeRow, awayRow)
		local norm = usual[key]
		local entry = homeRow and awayRow and Compare(key, homeRow, awayRow, direction, norm and norm[1])
		if entry
			and (not filter.profitable or entry.profit > 0)
			and (not filter.sellsDaily or (entry.sold or 0) >= 1)
			and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)) then
			list[#list + 1] = entry
		end
	end
	for key, awayRow in pairs(away) do
		Add(key, home[key] or homePast[key], awayRow)
	end
	for key, homeRow in pairs(home) do
		if not away[key] then
			Add(key, homeRow, awayPast[key])
		end
	end
	return list
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list, directionDropdown
local search = ""

local function HomeLabel()
	return ns.FACTION_LABEL[ns.home.faction]
end

-- Sold per day is counted per item: TradeSkillMaster's figures do not tell suffixes apart.
local SOLD_OF_VARIANTS = "\n\nAn item with a random suffix (\"of the Boar\") is counted with every suffix it comes with."

local function Columns()
	local home, away = HomeLabel(), ns.FACTION_LABEL.neutral
	local basis = "Choose market value, lowest buyout or median under Options.\n\nGrey: none is listed there now, so the price is an older or a regional one. Point at the row to see which."
	return {
		{ key = "name", label = "Item", width = 140, left = true },
		{ key = "home", label = home, width = 72, tip = ("Price of one unit in the %s auction house. %s"):format(home, basis) },
		{ key = "usual", label = "Usual", width = 66,
			tip = ("What it usually goes for in the %s auction house: the middle of its daily market values over the last two weeks.\n\nSelling there, the profit counts on this or today's price, whichever is less, so one dear listing does not pass for a deal."):format(home) },
		{ key = "away", label = away, width = 72, tip = ("Price of one unit at %s. %s"):format(away, basis) },
		{ key = "buy", label = "Buy in", width = 66,
			tip = "Where to buy for the profit shown. The other house is where to sell." },
		{ key = "profit", label = "Profit", width = 76,
			tip = ("Per unit: the sale in the other house after its cut (5%%, or 15%% at %s) and the deposit, minus the price where you buy. A sale in the %s house counts on its usual price when that is less than today's."):format(away, home) },
		{ key = "total", label = "Total", width = 84,
			tip = ("The profit on every unit listed where you buy that is sure to sell for more where you sell, up to %d days of sales there.\n\nA scan gives the lowest price and the median, not each listing. When the median is cheap enough, half the units are sure to be; when only the lowest price is, one. Point at the row for how many could be."):format(SELL_DAYS) },
		{ key = "margin", label = "Margin", width = 50, tip = "Profit as a share of what you pay." },
		{ key = "soldHome", label = ("Sold (%s)"):format(home:sub(1, 1)), width = 56,
			tip = function()
				return Market:SoldPerDayTip(home, (Transfer:Houses())) .. SOLD_OF_VARIANTS
			end },
		{ key = "soldAway", label = ("Sold (%s)"):format(away:sub(1, 1)), width = 56,
			tip = function()
				return Market:SoldPerDayTip(away, (select(2, Transfer:Houses()))) .. SOLD_OF_VARIANTS
			end },
		{ key = "homeListed", label = ("Listed (%s)"):format(home:sub(1, 1)), width = 56,
			tip = ("Units listed in the %s auction house at the last scan."):format(home) },
		{ key = "awayListed", label = ("Listed (%s)"):format(away:sub(1, 1)), width = 56,
			tip = ("Units listed at %s at the last scan."):format(away) },
	}
end

-- A price, grey when it is not one of a listing in the house now.
local function Price(copper, past)
	return past and GRAY_FONT_COLOR:WrapTextInColorCode(Money(copper)) or Money(copper)
end

-- Where a price of the past is from, for the row's tooltip.
local function PastNote(where, past, isVariant)
	if past.regional then
		return ("None listed %s now. The price is TradeSkillMaster's average sale price for the region%s.")
			:format(where, isVariant and ", over every suffix of the item" or "")
	end
	local ago = past.hours < 48 and ("%d |4hour:hours;"):format(past.hours)
		or ("%d days"):format(past.hours / 24 + 0.5)
	return ("None listed %s now. The price is that of its last listing, about %s ago."):format(where, ago)
end

-- "at Blackwater", "in the Alliance auction house": where a row buys or sells.
local function Where(buyHere)
	return buyHere and ("in the %s auction house"):format(HomeLabel()) or ("at %s"):format(ns.FACTION_LABEL.neutral)
end


-- How many units the total is for, and what the scan can and cannot say about them.
local function UnitsNote(entry)
	-- A lone unit nothing holds back earns the profit shown, which needs no word.
	if not entry.cheap or (entry.cheapMost <= 1 and not entry.sellLimit) then
		return nil
	end
	local buyHere = entry.buy == HOME
	local listed = buyHere and entry.homeListed or entry.awayListed
	local lines = {
		listed == 1 and ("The one unit listed %s is cheap enough to sell for more %s."):format(Where(buyHere), Where(not buyHere))
			or ("%d to %d of the %d units listed %s are cheap enough to sell for more %s."):format(
				entry.cheap, entry.cheapMost, listed, Where(buyHere), Where(not buyHere)),
	}
	-- With more than one unit possible, fewer are ever sure, unless sales cap them first.
	if entry.sellLimit and entry.sellLimit <= entry.cheap then
		lines[2] = ("It sells about %s a day there, so the total counts %d days' worth: %d, for %s.")
			:format(PerDay(entry.sold), SELL_DAYS, entry.units, Money(entry.total))
	else
		lines[2] = ("A scan gives the lowest price and the median, not each listing, so the total counts the %d sure to be: %s, or up to %s if %d are.")
			:format(entry.units, Money(entry.total), Money(entry.totalMost), entry.unitsMost)
	end
	return table.concat(lines, "\n")
end

local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.link or entry.item)
	local isVariant = entry.link ~= nil
	local notes = {}
	notes[#notes + 1] = entry.homePast and PastNote(("in the %s auction house"):format(HomeLabel()), entry.homePast, isVariant)
		or entry.awayPast and PastNote("at " .. ns.FACTION_LABEL.neutral, entry.awayPast, isVariant) or nil
	notes[#notes + 1] = entry.aboveUsual and entry.buy == AWAY and ("It usually goes for %s in the %s auction house, less than today's %s, so the profit counts on the usual price.")
		:format(Money(entry.usual), HomeLabel(), Money(entry.home)) or nil
	notes[#notes + 1] = UnitsNote(entry)
	if #notes > 0 then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		for _, note in ipairs(notes) do
			GameTooltip_AddNormalLine(GameTooltip, note, true)
		end
		GameTooltip:Show()
	end
end

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(Price(entry.home, entry.homePast))
	cells[3]:SetText(Money(entry.usual))
	cells[4]:SetText(Price(entry.away, entry.awayPast))
	cells[5]:SetText(entry.buy == HOME and HomeLabel() or ns.FACTION_LABEL.neutral)
	cells[6]:SetText(SignedMoney(entry.profit))
	cells[7]:SetText(entry.total and SignedMoney(entry.total) or W.DASH)
	cells[8]:SetText(Percent(entry.margin))
	cells[9]:SetText(PerDay(entry.soldHome))
	cells[10]:SetText(PerDay(entry.soldAway))
	cells[11]:SetText(FormatLargeNumber(entry.homeListed))
	cells[12]:SetText(FormatLargeNumber(entry.awayListed))
end

local function DirectionLabel(direction)
	local home, away = HomeLabel(), ns.FACTION_LABEL.neutral
	if direction == HOME then
		return ("Buy in %s, sell at %s"):format(home, away)
	elseif direction == AWAY then
		return ("Buy at %s, sell in %s"):format(away, home)
	end
	return "Either way, whichever earns more"
end

local function BuildDirectionMenu(_, root)
	local filter = ns.db.options.transfer
	for _, direction in ipairs({ "any", HOME, AWAY }) do
		root:CreateRadio(DirectionLabel(direction), function()
			return filter.direction == direction
		end, function()
			filter.direction = direction
			UI:Refresh(true)
		end)
	end
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.transfer
	UI.AddPriceOptions(root, "Price, to buy and to sell")

	root:CreateDivider()
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Only trades that make a profit", "profitable" },
		{ "Only items that sell daily where you sell", "sellsDaily" },
		{ "Also items not listed where you sell", "unlisted" },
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

	directionDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	directionDropdown:SetWidth(250)
	directionDropdown:SetPoint("TOPLEFT", 70, -30)
	directionDropdown:SetupMenu(BuildDirectionMenu)

	local searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(170, 20)
	searchBox:SetPoint("LEFT", directionDropdown, "RIGHT", 14, 0)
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
		parent = page, inset = inset, columns = Columns(), sortKey = "total",
		hidden = function()
			return ns.db.options.hiddenTransferColumns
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
		shop = function(entry)
			return { { entry.name } }
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
end

-- Shows or hides the page inside the window; builds it the first time it is shown.
function Transfer:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function MissingMessage()
	local homeKey = Transfer:Houses()
	if not homeKey then
		return "This character has no faction yet, so it has no auction house to compare with Blackwater."
	end
	local missing = not Market:House(homeKey) and HomeLabel() or ns.FACTION_LABEL.neutral
	return ("No auction prices for %s · %s yet.\nType /reload so the price updater learns about this auction house,\nwait for its next run (up to two minutes), then /reload again.")
		:format(ns.RealmsLabel(), missing)
end

local function UpdateStatus()
	local homeKey, awayKey = Transfer:Houses()
	local home, away = homeKey and Market:House(homeKey), awayKey and Market:House(awayKey)
	if not home or not away then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	-- The older scan of the two is what limits how fresh the comparison is.
	local older = home.ts <= away.ts and home or away
	UI.SetStatus(("%s · %s and %s   |   %s"):format(ns.RealmsLabel(), HomeLabel(), ns.FACTION_LABEL.neutral, UI.PricesAge(older)))
end

-- Recompute the list. Returns true while vendor prices, which the deposits need, are
-- still loading: the window then redraws when they arrive.
function Transfer:Refresh(resetScroll)
	local filter = ns.db.options.transfer
	local entries = self:List({
		direction = filter.direction, profitable = filter.profitable, sellsDaily = filter.sellsDaily,
		unlisted = filter.unlisted, search = search,
	})
	local waiting = false
	for _, entry in ipairs(entries or {}) do
		waiting = waiting or entry.waiting
	end
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus()
	if not entries then
		list:SetMessage(MissingMessage())
	elseif #entries == 0 then
		list:SetMessage("Nothing matches.\nClear the search, or loosen the filters under Options.")
	else
		list:SetMessage(nil)
	end
	return waiting
end
