-- The Blackwater tab: every item that both this character's auction house and Blackwater
-- have listed, its price in each, and what carrying it from one to the other would earn.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, SignedMoney, Percent, PerDay = W.Money, W.SignedMoney, W.Percent, W.PerDay

local Transfer = {}
ns.Transfer = Transfer

local STATUS_HEIGHT = 26
-- Where to buy: in the character's own house, or at Blackwater. The other is where to sell.
local HOME, AWAY = "home", "away"

------------------------------------------------------------------------
-- The comparison
------------------------------------------------------------------------
-- What selling one unit leaves after the house's cut and the deposit. The second value
-- is true while the item's vendor price, which the deposit is a share of, is loading.
local function Proceeds(itemID, price, neutral)
	local deposit = Market:DepositIn(itemID, 1, neutral)
	return price * (1 - Market:CutIn(neutral)) - (deposit or 0), deposit == nil
end

-- One item in both houses. home and away are its price rows:
-- { market value, lowest buyout, median, units listed, sold per day }.
local function Compare(itemID, home, away, direction)
	local basis = ns.db.options.basis
	local homePrice, awayPrice = home[basis] or home[1], away[basis] or away[1]
	if not homePrice or not awayPrice or homePrice <= 0 or awayPrice <= 0 then
		return nil
	end
	local soldAway, waitingAway = Proceeds(itemID, awayPrice, true)
	local soldHome, waitingHome = Proceeds(itemID, homePrice, false)
	local profit = { [HOME] = soldAway - homePrice, [AWAY] = soldHome - awayPrice }
	-- Without a direction asked for, the one that earns more, or loses less.
	local buy = direction or (profit[HOME] >= profit[AWAY] and HOME or AWAY)
	return {
		item = itemID, name = Market:ItemName(itemID),
		home = homePrice, away = awayPrice,
		gap = (awayPrice - homePrice) / homePrice,
		buy = buy, profit = profit[buy],
		margin = profit[buy] / (buy == HOME and homePrice or awayPrice),
		soldHome = home[5], soldAway = away[5],
		sold = buy == HOME and away[5] or buy == AWAY and home[5], -- where it is to be sold
		homeListed = home[4] or 0, awayListed = away[4] or 0,
		waiting = waitingAway or waitingHome,
	}
end

-- The keys of the two houses compared, or nil for a character without a faction.
function Transfer:Houses()
	if ns.home.faction == "neutral" then
		return nil
	end
	return ns.HouseKey(ns.home.faction), ns.HouseKey("neutral")
end

-- The items both houses have, that pass the filter. Returns nil when a house has no
-- prices in the data file.
-- filter: direction ("any", "home" to buy in the character's house, "away" to buy at
-- Blackwater), profitable, sellsDaily (in the house it is to be sold in), search (lower
-- case, may be "").
function Transfer:List(filter)
	local homeKey, awayKey = self:Houses()
	local home, away = homeKey and Market:HousePrices(homeKey), awayKey and Market:HousePrices(awayKey)
	if not home or not away then
		return nil
	end
	local direction = filter.direction ~= "any" and filter.direction or nil
	local list = {}
	for itemID, awayRow in pairs(away) do
		local entry = home[itemID] and Compare(itemID, home[itemID], awayRow, direction)
		if entry
			and (not filter.profitable or entry.profit > 0)
			and (not filter.sellsDaily or (entry.sold or 0) >= 1)
			and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)) then
			list[#list + 1] = entry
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

local function Columns()
	local home, away = HomeLabel(), ns.FACTION_LABEL.neutral
	local basis = "Choose market value, lowest buyout or median under Options."
	return {
		{ key = "name", label = "Item", width = 168, left = true },
		{ key = "home", label = home, width = 84, tip = ("Price of one unit in the %s auction house. %s"):format(home, basis) },
		{ key = "away", label = away, width = 84, tip = ("Price of one unit at %s. %s"):format(away, basis) },
		{ key = "gap", label = "Difference", width = 66,
			tip = ("How much dearer (+) or cheaper (-) the item is at %s than in the %s auction house."):format(away, home) },
		{ key = "buy", label = "Buy in", width = 74,
			tip = "Where to buy for the profit shown. The other house is where to sell." },
		{ key = "profit", label = "Profit", width = 88,
			tip = ("Per unit: the sale in the other house after its cut (5%%, or 15%% at %s) and the deposit, minus the price where you buy."):format(away) },
		{ key = "margin", label = "Margin", width = 50, tip = "Profit as a share of what you pay." },
		{ key = "soldHome", label = ("Sold (%s)"):format(home:sub(1, 1)), width = 58,
			tip = function()
				return Market:SoldPerDayTip(home, (Transfer:Houses()))
			end },
		{ key = "soldAway", label = ("Sold (%s)"):format(away:sub(1, 1)), width = 58,
			tip = function()
				return Market:SoldPerDayTip(away, (select(2, Transfer:Houses())))
			end },
		{ key = "homeListed", label = ("Listed (%s)"):format(home:sub(1, 1)), width = 60,
			tip = ("Units listed in the %s auction house at the last scan."):format(home) },
		{ key = "awayListed", label = ("Listed (%s)"):format(away:sub(1, 1)), width = 60,
			tip = ("Units listed at %s at the last scan."):format(away) },
	}
end

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(Money(entry.home))
	cells[3]:SetText(Money(entry.away))
	cells[4]:SetText(("%+d%%"):format(entry.gap * 100 + (entry.gap < 0 and -0.5 or 0.5)))
	cells[5]:SetText(entry.buy == HOME and HomeLabel() or ns.FACTION_LABEL.neutral)
	cells[6]:SetText(SignedMoney(entry.profit))
	cells[7]:SetText(Percent(entry.margin))
	cells[8]:SetText(PerDay(entry.soldHome))
	cells[9]:SetText(PerDay(entry.soldAway))
	cells[10]:SetText(FormatLargeNumber(entry.homeListed))
	cells[11]:SetText(FormatLargeNumber(entry.awayListed))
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
		parent = page, inset = inset, columns = Columns(), sortKey = "profit",
		hidden = function()
			return ns.db.options.hiddenTransferColumns
		end,
		item = function(entry)
			return entry.item
		end,
		fill = FillRow,
		tooltip = UI.ShowItemTooltip,
		rightClick = UI.ShowItemLink,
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
	return ("No auction prices for %s · %s yet.\nType /reload so the price updater learns about this auction house,\nwait for its next run (up to ten minutes), then /reload again.")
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
		direction = filter.direction, profitable = filter.profitable, sellsDaily = filter.sellsDaily, search = search,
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
