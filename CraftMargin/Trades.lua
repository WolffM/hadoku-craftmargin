-- The Trades view of the History tab: each sale set against what the units it sold cost,
-- and what is still held against what it would fetch now. It judges a speculation by
-- what it made: reagents bought to craft, goods moved from Blackwater to the faction's
-- house, or stock kept in the bank for a better price.
--
-- The history is replayed oldest first. A purchase or a craft adds a lot of units at a
-- cost; a craft takes its reagents from those lots and a sale takes its units from them,
-- the oldest lot first. Units a sale finds no lot for are the character's own stock:
-- gathered, looted, or had before CraftMargin kept track, at a cost nobody knows.
local _, ns = ...
local Market, W, UI, History = ns.Market, ns.Widgets, ns.UI, ns.History
local Money, SignedMoney, Percent = W.Money, W.SignedMoney, W.Percent

local Trades = {}
ns.Trades = Trades

-- How the units came to be had.
local CRAFTED, TRANSFER, FLIP, STOCK = "crafted", "transfer", "flip", "stock"
-- What became of them.
local SOLD, HOLDING, USED = "sold", "holding", "used"
local HOW_ORDER = { CRAFTED, TRANSFER, FLIP, STOCK }

local HOW_LABEL = { [CRAFTED] = "Crafted", [TRANSFER] = "Transfer", [FLIP] = "Flip", [STOCK] = "Own stock" }
local STATUS_LABEL = { [SOLD] = "Sold", [HOLDING] = "Holding", [USED] = "Used" }
-- The option that shows each.
local SHOWN_BY = {
	[CRAFTED] = "crafted", [TRANSFER] = "transfers", [FLIP] = "flips", [STOCK] = "stock", [HOLDING] = "holding", [USED] = "used",
}
-- A tooltip names this many lots at most.
local LOTS_SHOWN = 6

local function Round(amount)
	return math.floor(amount + 0.5)
end

-- "us-rppvp-neutral" -> "neutral"
local function FactionOf(houseKey)
	return houseKey:match("%-(%a+)$")
end

local function HouseLabel(houseKey)
	return ns.FACTION_LABEL[FactionOf(houseKey)] or houseKey
end

-- Where the account sells: its own faction's house.
local function HomeHouse()
	return ns.HouseKey(ns.home.faction)
end

-- A random-suffix variant's key is "item-bonus"; an event the data could not put a key
-- to goes by its name.
local function IsKey(id)
	return type(id) == "number" or id:match("^%d+%-%d+$") ~= nil
end

------------------------------------------------------------------------
-- The replay
------------------------------------------------------------------------
-- A lot: { t, units (left), each (cost of one), name, key, house (where it was bought)
-- or parts (for a craft: { name, units, cost, paid, unknown } a reagent) }.

-- The history oldest first. A mail's time is worked back from how long it has left, so
-- events are not always noted in order; those noted at one time keep the order they were.
local function InOrder(events)
	local order = {}
	for index, event in ipairs(events) do
		order[index] = { event = event, index = index }
	end
	table.sort(order, function(a, b)
		if a.event.t ~= b.event.t then
			return a.event.t < b.event.t
		end
		return a.index < b.index
	end)
	return order
end

-- Takes units of an item off its lots, the oldest first: the parts taken { lot, units }
-- and the units no lot had. An item a mail named but the data could not key is looked
-- for by name.
local function Take(lots, id, units, name)
	local queue = lots[id]
	if not (queue and queue[1]) and name then
		for _, other in pairs(lots) do
			if other[1] and other[1].name == name then
				queue = other
				break
			end
		end
	end
	local taken = {}
	while queue and units > 0 and queue[1] do
		local lot = queue[1]
		local used = math.min(units, lot.units)
		taken[#taken + 1] = { lot = lot, units = used }
		lot.units, units = lot.units - used, units - used
		if lot.units == 0 then
			table.remove(queue, 1)
		end
	end
	return taken, units
end

local function Add(lots, id, lot)
	lots[id] = lots[id] or {}
	table.insert(lots[id], lot)
end

-- How units of a lot came to be had, for a sale in a house.
local function HowOf(lot, house)
	if lot.parts then
		return CRAFTED
	end
	return lot.house == house and FLIP or TRANSFER
end

-- A craft: its reagents come off the lots, and what was not bought is costed at what it
-- would have cost to buy when the craft was made.
local function Craft(lots, event)
	local parts, cost = {}, 0
	for _, reagent in ipairs(event.reagents) do
		local itemID, value = reagent[1], reagent[3]
		local taken, rest = Take(lots, itemID, reagent[2] * event.crafts)
		for _, part in ipairs(taken) do
			local paid = part.units * part.lot.each
			parts[#parts + 1] = { name = part.lot.name, units = part.units, cost = paid, paid = part.lot }
			cost = cost + paid
		end
		if rest > 0 then
			parts[#parts + 1] = { name = Market:ItemName(itemID), units = rest, cost = value and rest * value, unknown = not value }
			cost = cost + (value or 0) * rest
		end
	end
	Add(lots, event.key, {
		t = event.t, units = event.count, each = cost / event.count, name = event.name, key = event.key, parts = parts,
	})
end

-- A sale: one row for each way its units came to be had.
local function Sale(lots, event, lost, rows)
	local id = event.key or event.name
	local house = History.MailHouse(event.from)
	local taken, rest = Take(lots, id, event.count, event.name)
	-- What one unit left after the cut, and its share of deposits lost on earlier tries.
	local net = (event.price - (event.cut or 0)) / event.count
	local lostEach = (lost[id] or 0) / event.count
	lost[id] = nil

	local groups = {}
	for _, part in ipairs(taken) do
		local how = HowOf(part.lot, house)
		local group = groups[how] or { units = 0, cost = 0, age = 0, parts = {} }
		groups[how] = group
		group.units, group.cost = group.units + part.units, group.cost + part.units * part.lot.each
		group.age = group.age + part.units * (event.t - part.lot.t)
		group.parts[#group.parts + 1] = part
		group.key = group.key or part.lot.key
	end
	if rest > 0 then
		groups[STOCK] = { units = rest, parts = {} }
	end

	local key = event.key or (taken[1] and taken[1].lot.key)
	local each = event.price / event.count
	local usual = event.usual or (key and Market:UsualIn(house, key))
	for _, how in ipairs(HOW_ORDER) do
		local group = groups[how]
		if group then
			local row = {
				status = SOLD, how = how, t = event.t, event = event, key = key, name = event.name, house = house,
				units = group.units, each = each, parts = group.parts, usual = usual,
				got = Round(group.units * (net - lostEach)), lost = Round(group.units * lostEach),
				vsUsual = usual and (each - usual) / usual,
			}
			if how ~= STOCK then
				row.cost, row.held = Round(group.cost), group.age / group.units
				row.profit = row.got - row.cost
				row.margin = row.cost > 0 and row.profit / row.cost or nil
			end
			rows[#rows + 1] = row
		end
	end
end

-- Units of an item the account has now: in the bags and banks last seen, and up for
-- auction. nil for an item known only by name.
local function Have(id, listed)
	if not IsKey(id) then
		return nil
	end
	local have = listed[id] or 0
	for _, character in pairs(ns.db.holdings.characters) do
		have = have + (character.bags and character.bags[id] or 0) + (character.bank and character.bank[id] or 0)
	end
	local account = ns.db.holdings.account
	return have + (account and account.items[id] or 0)
end

-- What is left of the lots: held, or used when the account no longer has that many,
-- the oldest first. One row for each item, way it came and what became of it. What is
-- held is valued at today's price or the usual one, whichever is less: a price far above
-- the usual is often a few listings nobody buys, and the sums should not count on them.
local function Left(lots, listed, rows)
	local now, home = time(), HomeHouse()
	local cut = Market:CutIn(FactionOf(home) == "neutral")
	for id, queue in pairs(lots) do
		local left = 0
		for _, lot in ipairs(queue) do
			left = left + lot.units
		end
		local have = Have(id, listed)
		local gone = have and math.max(0, left - have) or 0
		local groups = {}
		for _, lot in ipairs(queue) do
			local used = math.min(gone, lot.units)
			gone = gone - used
			for status, units in pairs({ [USED] = used, [HOLDING] = lot.units - used }) do
				if units > 0 then
					local how = HowOf(lot, home)
					local name = status .. how
					local group = groups[name] or { status = status, how = how, units = 0, cost = 0, age = 0, parts = {}, t = lot.t }
					groups[name] = group
					group.units, group.cost = group.units + units, group.cost + units * lot.each
					group.age = group.age + units * (now - lot.t)
					group.parts[#group.parts + 1] = { lot = lot, units = units }
				end
			end
		end
		for _, group in pairs(groups) do
			local lot = group.parts[1].lot
			local row = {
				status = group.status, how = group.how, t = group.t, key = lot.key or id, name = lot.name, house = home,
				units = group.units, parts = group.parts, cost = Round(group.cost), held = group.age / group.units,
			}
			if group.status == HOLDING and lot.key then
				local price = Market:PriceIn(home, lot.key)
				row.usual, row.trend = Market:UsualIn(home, lot.key)
				if price then
					row.each = price
					row.got = Round(math.min(price, row.usual or price) * group.units * (1 - cut))
					row.profit = row.got - row.cost
					row.margin = row.cost > 0 and row.profit / row.cost or nil
					row.vsUsual = row.usual and (price - row.usual) / row.usual
				end
			end
			rows[#rows + 1] = row
		end
	end
end

-- Every trade of the history, unfiltered: sales, what is held, what was used.
function Trades:Replay()
	local lots, lost, listed, rows = {}, {}, {}, {}
	local now = time()
	for _, item in ipairs(InOrder(ns.db.history.events)) do
		local event = item.event
		local id = event.key or event.name
		if event.kind == "bought" then
			Add(lots, id, {
				t = event.t, units = event.count, each = event.price / event.count, name = event.name, key = event.key,
				house = History.MailHouse(event.from),
			})
		elseif event.kind == "crafted" then
			Craft(lots, event)
		elseif event.kind == "sold" then
			Sale(lots, event, lost, rows)
		elseif event.kind == "expired" or event.kind == "cancelled" then
			lost[id] = (lost[id] or 0) + (event.deposit or 0)
		elseif event.kind == "listed" and event.open > 0 and now - event.t < History.SETTLED_AFTER then
			listed[id] = (listed[id] or 0) + event.open
		end
	end
	Left(lots, listed, rows)
	return rows
end

-- The trades that pass the filter, each as a row, and what they add up to:
-- { spent, made, trades, up (that made a profit), stock (what own stock sold for),
--   heldCost, heldWorth (of what is held and has a price now) }.
-- filter: days (sales and what was used, by when; 0 for all), search (lower case, may
-- be ""), plus the saved options.
function Trades:List(filter)
	local options = ns.db.options.trades
	local since = filter.days > 0 and time() - filter.days * 86400 or 0
	local entries = {}
	local summary = { spent = 0, made = 0, trades = 0, up = 0, stock = 0, heldCost = 0, heldWorth = 0 }
	for _, row in ipairs(self:Replay()) do
		if options[SHOWN_BY[row.how]] and (row.status == SOLD or options[SHOWN_BY[row.status]])
			and (row.status == HOLDING or row.t >= since)
			and (filter.search == "" or row.name:lower():find(filter.search, 1, true)) then
			row.item = IsKey(row.key) and Market:SplitKey(row.key) or nil
			row.link = row.item and Market:ListingLink(row.key)
			row.howLabel, row.statusLabel = HOW_LABEL[row.how], STATUS_LABEL[row.status]
			entries[#entries + 1] = row
			if row.status == SOLD and row.cost then
				summary.spent, summary.made = summary.spent + row.cost, summary.made + row.got
				summary.trades = summary.trades + 1
				summary.up = summary.up + (row.profit > 0 and 1 or 0)
			elseif row.status == SOLD then
				summary.stock = summary.stock + row.got
			elseif row.status == HOLDING and row.got then
				summary.heldCost, summary.heldWorth = summary.heldCost + row.cost, summary.heldWorth + row.got
			end
		end
	end
	return entries, summary
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local frame, list

local COLUMNS = {
	{ key = "name", label = "Item", width = 150, left = true },
	{ key = "t", label = "When", width = 70,
		tip = "When it sold. For what is still held or was used: when it was bought or crafted." },
	{ key = "howLabel", label = "How", width = 72,
		tip = "How you came by it:\nCrafted: made by your characters, for what its reagents cost.\nTransfer: bought in one auction house and sold in another, as from Blackwater to your faction's.\nFlip: bought and sold in the same house.\nOwn stock: gathered, looted, or had before CraftMargin kept track. What it cost is not known, so it has no profit, only what it sold for." },
	{ key = "statusLabel", label = "Status", width = 60,
		tip = "Sold: a sale, once its money was taken from the mail.\nHolding: still in a bag, a bank or up for auction, valued at today's price.\nUsed: in no bag, bank or auction CraftMargin has seen: used, given away, sold to a vendor, or in the mail. Left out of the sums." },
	{ key = "units", label = "Units", width = 44 },
	{ key = "cost", label = "Cost", width = 78,
		tip = "What the units cost: the price paid at auction. For a craft, its reagents: those bought at auction for what was paid, the rest for what they would have cost to buy when it was made." },
	{ key = "got", label = "Return", width = 80,
		tip = "Sold: what the sale left you, after the house's cut and the deposits of earlier listings of it that came back.\nHolding: what it would fetch in your faction's house after the cut, at today's price or its usual one, whichever is less." },
	{ key = "profit", label = "Profit", width = 82, tip = "Return less cost. For what is still held: the profit if it sold today." },
	{ key = "margin", label = "Margin", width = 52, tip = "Profit as a share of the cost." },
	{ key = "held", label = "Held", width = 44,
		tip = "How long from buying or crafting it to selling it, or to today for what is still held." },
	{ key = "vsUsual", label = "vs Usual", width = 56,
		tip = "Sold: the price it sold at against what it usually went for in that house, the middle of its last two weeks. Above 0, you sold at a good time.\nHolding: today's price against the usual. Above 0, today is a good time to sell." },
}

local STATUS_COLOR = { [SOLD] = GREEN_FONT_COLOR, [USED] = GRAY_FONT_COLOR }

local function Held(seconds)
	if not seconds then
		return W.DASH
	end
	local hours = seconds / 3600
	return hours < 24 and ("%dh"):format(hours) or ("%dd"):format(hours / 24)
end

local function FillRow(cells, entry)
	local color = STATUS_COLOR[entry.status]
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(date("%b %d", entry.t))
	cells[3]:SetText(entry.howLabel)
	cells[4]:SetText(color and color:WrapTextInColorCode(entry.statusLabel) or entry.statusLabel)
	cells[5]:SetText(FormatLargeNumber(entry.units))
	cells[6]:SetText(Money(entry.cost))
	cells[7]:SetText(Money(entry.got))
	cells[8]:SetText(SignedMoney(entry.profit))
	cells[9]:SetText(Percent(entry.margin))
	cells[10]:SetText(Held(entry.held))
	cells[11]:SetText(Percent(entry.vsUsual))
end

-- Where the units came from, a line for each lot.
local function AddLots(entry)
	if entry.how == STOCK then
		GameTooltip_AddHighlightLine(GameTooltip,
			"What it cost is not known: gathered, looted, or had before CraftMargin kept track. What it sold for is all gain.", true)
		return
	end
	for index, part in ipairs(entry.parts) do
		if index > LOTS_SHOWN then
			GameTooltip_AddDisabledLine(GameTooltip, ("and %d more"):format(#entry.parts - LOTS_SHOWN))
			break
		end
		local lot = part.lot
		if lot.parts then
			GameTooltip_AddHighlightLine(GameTooltip, ("%d crafted %s, %s each, out of:"):format(
				part.units, date("%b %d", lot.t), Money(lot.each)))
			for _, reagent in ipairs(lot.parts) do
				local note = reagent.unknown and "no price known, counted as nothing"
					or reagent.paid and ("bought in %s"):format(HouseLabel(reagent.paid.house or HomeHouse()))
					or "what it would have cost to buy then"
				if reagent.paid and reagent.paid.parts then
					note = "crafted"
				end
				GameTooltip_AddHighlightLine(GameTooltip, ("  %s x%d: %s, %s"):format(
					reagent.name, reagent.units, Money(reagent.cost), note))
			end
		else
			GameTooltip_AddHighlightLine(GameTooltip, ("%d bought in %s %s, %s each"):format(
				part.units, HouseLabel(lot.house), date("%b %d", lot.t), Money(lot.each)))
		end
	end
end


local function ShowTooltip(row, entry)
	if entry.item then
		UI.ShowItemTooltip(row, entry.link or entry.item)
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
	else
		GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, entry.name)
	end
	if entry.status == SOLD then
		local event = entry.event
		local _, seller = ns.Holdings:Names(event.who)
		GameTooltip_AddNormalLine(GameTooltip, ("%d sold %s by %s in %s, %s each"):format(
			entry.units, date("%b %d %H:%M", entry.t), seller or UNKNOWN, HouseLabel(entry.house), Money(entry.each)))
		GameTooltip_AddHighlightLine(GameTooltip, ("Left %s after the house's cut."):format(Money(entry.got + entry.lost)), true)
		if entry.lost > 0 then
			GameTooltip_AddHighlightLine(GameTooltip, ("Less %s for the deposits of earlier listings that came back."):format(
				Money(entry.lost)), true)
		end
		if entry.usual then
			GameTooltip_AddHighlightLine(GameTooltip, ("It usually went for %s there."):format(Money(entry.usual)))
		end
	elseif entry.status == HOLDING then
		GameTooltip_AddNormalLine(GameTooltip, ("%d still held"):format(entry.units))
		if entry.each then
			GameTooltip_AddHighlightLine(GameTooltip, ("%s each today in %s, usually %s. Valued at the lower of the two, less the cut."):format(
				Money(entry.each), HouseLabel(entry.house), Money(entry.usual)), true)
		else
			GameTooltip_AddHighlightLine(GameTooltip, ("Nobody is selling it in %s today, so it has no price."):format(
				HouseLabel(entry.house)), true)
		end
		local trend = entry.trend
		if trend and trend ~= 0 then
			GameTooltip_AddColoredLine(GameTooltip, ("Its price has been %s about %d%% a week."):format(
				trend < 0 and "falling" or "rising", math.abs(trend)), trend < 0 and RED_FONT_COLOR or GREEN_FONT_COLOR, true)
		end
	else
		GameTooltip_AddNormalLine(GameTooltip, ("%d used"):format(entry.units))
		GameTooltip_AddHighlightLine(GameTooltip,
			"They are in no bag, bank or auction CraftMargin has seen: used, given away, sold to a vendor, or still in the mail. A bank counts as last seen open.", true)
	end
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	AddLots(entry)
	GameTooltip:Show()
end

function Trades:AddOptions(root)
	local options = ns.db.options.trades
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Crafted", "crafted" },
		{ "Transfers", "transfers" },
		{ "Flips", "flips" },
		{ "Own stock", "stock" },
	}) do
		root:CreateCheckbox(option[1], function()
			return options[option[2]]
		end, function()
			options[option[2]] = not options[option[2]]
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	for _, option in ipairs({ { "What is still held", "holding" }, { "What was used", "used" } }) do
		root:CreateCheckbox(option[1], function()
			return options[option[2]]
		end, function()
			options[option[2]] = not options[option[2]]
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	list:AddColumnsMenu(root)
end

function Trades:Build(page, inset)
	frame = CreateFrame("Frame", nil, page)
	frame:SetAllPoints()
	list = W.CreateList({
		parent = frame, inset = inset, columns = COLUMNS, sortKey = "t",
		hidden = function()
			return ns.db.options.hiddenTradesColumns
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
			if entry.item then
				UI.ShowItemLink(entry.item, entry.name)
			end
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
end

function Trades:SetShown(shown)
	frame:SetShown(shown)
end

local function Message(entries)
	if #entries > 0 then
		return nil
	end
	return "No trades to show.\nA trade is a sale set against what it cost: buy at auction or craft, then sell, and it shows\nhere once the money is out of the mailbox. What you bought and still hold shows too.\nPick a longer time, clear the search, or tick more under Options."
end

-- period: the label of how far back it looks.
function Trades:Refresh(filter, period, resetScroll)
	local entries, summary = self:List(filter)
	Market:Sort(entries, list.sortKey, list.descending)
	list:SetEntries(entries, resetScroll)
	local profit = summary.made - summary.spent
	UI.SetStatus(("%s   |   Profit %s on %s (%s)   |   %d of %d up   |   Own stock %s   |   Holding %s, worth %s"):format(
		period, SignedMoney(profit), Money(summary.spent), Percent(summary.spent > 0 and profit / summary.spent or nil),
		summary.up, summary.trades, Money(summary.stock), Money(summary.heldCost), Money(summary.heldWorth)))
	list:SetMessage(Message(entries))
end
