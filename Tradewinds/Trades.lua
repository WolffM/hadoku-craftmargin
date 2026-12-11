-- The Trades view of the History tab: each sale set against what the units it sold cost,
-- and what is still held against what it would fetch now. It judges a speculation by
-- what it made: reagents bought to craft, gear bought to disenchant, goods moved from
-- Blackwater to the faction's house, or stock kept in the bank for a better price.
--
-- The history is replayed oldest first. A purchase or a craft adds a lot of units at a
-- cost; a craft takes its reagents from those lots, a disenchant its gear, and a sale
-- takes its units from them, the oldest lot first. Units a sale finds no lot for are the character's own stock:
-- gathered, looted, or had before Tradewinds kept track, at a cost nobody knows. Goods a
-- Waylaid Crate was stocked with come off the newest lots: they are mostly bought to fill
-- it, right before.
--
-- A deposit lost when a listing expires or is cancelled waits for the item's next sale,
-- which is charged it. What no sale has made up for yet goes on what is held of the item,
-- or else on what was used of it: every lost deposit is in some row, and in the profit.
local _, ns = ...
local Market, W, UI, History = ns.Market, ns.Widgets, ns.UI, ns.History
local Money, SignedMoney, Percent = W.Money, W.SignedMoney, W.Percent

local Trades = {}
ns.Trades = Trades

-- How the units came to be had.
local CRAFTED, DISENCHANTED, TRANSFER, FLIP, STOCK = "crafted", "disenchanted", "transfer", "flip", "stock"
-- What became of them.
local SOLD, HOLDING, USED = "sold", "holding", "used"
local HOW_ORDER = { CRAFTED, DISENCHANTED, TRANSFER, FLIP, STOCK }

local HOW_LABEL = { [CRAFTED] = "Crafted", [DISENCHANTED] = "Disenchanted", [TRANSFER] = "Blackwater", [FLIP] = "Speculation", [STOCK] = "Own stock" }
-- The ways of trading the History tab sums up at its bottom. A transfer is between
-- Blackwater and a faction house: the factions cannot trade with each other directly.
local METHODS = {
	{ how = CRAFTED, name = "Crafting", icon = "Interface\\Icons\\Trade_BlackSmithing",
		about = "Crafted, then sold." },
	{ how = TRANSFER, name = "Blackwater flip", icon = "Interface\\Icons\\INV_Misc_Coin_02",
		about = "Bought in one house, sold in the other." },
	{ how = FLIP, name = "Speculation flip", icon = "Interface\\Icons\\INV_Misc_Coin_01",
		about = "Bought and sold in the same house." },
	{ how = DISENCHANTED, name = "Disenchanting", icon = "Interface\\Icons\\INV_Enchant_Disenchant",
		about = "Gear bought and disenchanted, then what it gave sold." },
}
local STATUS_LABEL = { [SOLD] = "Sold", [HOLDING] = "Holding", [USED] = "Used" }
-- The option that shows each.
local SHOWN_BY = {
	[CRAFTED] = "crafted", [DISENCHANTED] = "disenchanted", [TRANSFER] = "transfers", [FLIP] = "flips", [STOCK] = "stock", [HOLDING] = "holding", [USED] = "used",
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
-- or parts (for a craft: { name, units, cost, paid, unknown } a reagent) or from (for
-- what a disenchant gave: the gear's { lot, units } taken) }.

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

-- The lots of an item, the oldest first. An item a mail named but the data could not key
-- is looked for by name.
local function Queue(lots, id, name)
	local queue = lots[id]
	if not (queue and queue[1]) and name then
		for _, other in pairs(lots) do
			if other[1] and other[1].name == name then
				return other
			end
		end
	end
	return queue
end

-- Takes units of an item off its lots, the oldest first or, with newest, the newest
-- first: the parts taken { lot, units } and the units no lot had.
local function Take(lots, id, units, name, newest)
	local queue = Queue(lots, id, name)
	local taken = {}
	while queue and units > 0 and queue[1] do
		local index = newest and #queue or 1
		local lot = queue[index]
		local used = math.min(units, lot.units)
		taken[#taken + 1] = { lot = lot, units = used }
		lot.units, units = lot.units - used, units - used
		if lot.units == 0 then
			table.remove(queue, index)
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
	elseif lot.from then
		return DISENCHANTED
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

-- A disenchant: the gear comes off its lots, and what it cost goes on what it gave,
-- shared by what each was worth then (by units when none had a price). Gear no lot had
-- was the character's own, and so is what it gave: its cost is not known.
local function Disenchanted(lots, event)
	local taken = Take(lots, event.key or event.name, event.count, event.name)
	if not (taken[1] and event.got) then
		return
	end
	local cost, worth, units = 0, 0, 0
	for _, part in ipairs(taken) do
		cost = cost + part.units * part.lot.each
	end
	for _, item in ipairs(event.got) do
		worth, units = worth + item[2] * (item[3] or 0), units + item[2]
	end
	for _, item in ipairs(event.got) do
		local share = worth > 0 and item[2] * (item[3] or 0) / worth or item[2] / units
		Add(lots, item[1], {
			t = event.t, units = item[2], each = cost * share / item[2], name = Market:ItemName(item[1]), key = item[1],
			from = taken,
		})
	end
end

-- Mail sent with units in it: its postage goes on what those units cost, the oldest lots
-- first, as a sale would take them. A lot only partly mailed is split, the mailed part
-- first, so the rest does not carry postage it never paid. Units no lot has (own stock)
-- carry it nowhere.
local function Mailed(lots, event)
	local queue = Queue(lots, event.key or event.name, event.name) or {}
	local each, units, index = event.postage / event.count, event.count, 1
	while units > 0 and queue[index] do
		local lot = queue[index]
		if lot.units > units then
			local rest = {}
			for field, value in pairs(lot) do rest[field] = value end
			rest.units, lot.units = lot.units - units, units
			table.insert(queue, index + 1, rest)
		end
		lot.each = lot.each + each
		lot.postage = (lot.postage or 0) + each * lot.units
		units, index = units - lot.units, index + 1
	end
end

-- A crate stocked: its goods come off the lots, the newest first, and are used: one row for
-- each way they came to be had. Goods no lot had were own stock, of no known cost.
local function Stocked(lots, event, rows)
	local taken = Take(lots, event.key or event.name, event.count, event.name, true)
	local groups = {}
	for _, part in ipairs(taken) do
		local how = HowOf(part.lot, HomeHouse())
		local group = groups[how] or { units = 0, cost = 0, age = 0, parts = {} }
		groups[how] = group
		group.units, group.cost = group.units + part.units, group.cost + part.units * part.lot.each
		group.age = group.age + part.units * (event.t - part.lot.t)
		group.parts[#group.parts + 1] = part
	end
	for _, how in ipairs(HOW_ORDER) do
		local group = groups[how]
		if group then
			local lot = group.parts[1].lot
			rows[#rows + 1] = {
				status = USED, how = how, t = event.t, event = event, key = lot.key or event.key, name = event.name,
				house = HomeHouse(), units = group.units, parts = group.parts, cost = Round(group.cost),
				held = group.age / group.units, crate = event.crateName,
			}
		end
	end
end

-- A sale: one row for each way its units came to be had.
local function Sale(lots, event, lost, rows)
	local id = event.key or event.name
	local house = History.MailHouse(event.from)
	local taken, rest = Take(lots, id, event.count, event.name)
	-- What one unit left after the cut, and its share of deposits lost on earlier tries.
	local net = (event.price - (event.cut or 0)) / event.count
	local lostEach = (lost[id] and lost[id].amount or 0) / event.count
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
				got = Round(group.units * net), lost = Round(group.units * lostEach),
				vsUsual = usual and (each - usual) / usual,
			}
			if how ~= STOCK then
				row.cost, row.held = Round(group.cost), group.age / group.units
				row.profit = row.got - row.lost - row.cost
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

-- Shares out a lost deposit over rows by their units, the last taking what rounding left.
local function ShareLost(amount, rows)
	local units = 0
	for _, row in ipairs(rows) do
		units = units + row.units
	end
	for index, row in ipairs(rows) do
		local share = index == #rows and amount or Round(amount * row.units / units)
		row.lost, amount = share, amount - share
		if row.got and row.cost then
			row.profit = row.got - share - row.cost
			row.margin = row.cost > 0 and row.profit / row.cost or nil
		end
	end
end

-- What is left of the lots: held, or used when the account no longer has that many,
-- the oldest first. One row for each item, way it came and what became of it. What is
-- held is valued at today's price or the usual one, whichever is less: a price far above
-- the usual is often a few listings nobody buys, and the sums should not count on them.
-- Deposits lost since the item last sold go on what is held of it, or else on what was
-- used, and are taken out of lost.
local function Left(lots, listed, lost, rows)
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
		local names, made = {}, { [HOLDING] = {}, [USED] = {} }
		for name in pairs(groups) do
			names[#names + 1] = name
		end
		table.sort(names)
		for _, name in ipairs(names) do
			local group = groups[name]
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
			table.insert(made[group.status], row)
		end
		local losing = #made[HOLDING] > 0 and made[HOLDING] or made[USED]
		if lost[id] and #losing > 0 then
			ShareLost(lost[id].amount, losing)
			lost[id] = nil
		end
	end
end

-- Deposits lost on an item no lot is left of: own stock, held or gone. One row each.
local function LostOnStock(lost, listed, rows)
	local home = HomeHouse()
	local cut = Market:CutIn(FactionOf(home) == "neutral")
	for id, loss in pairs(lost) do
		local have = Have(id, listed) or 0
		local row = {
			status = have > 0 and HOLDING or USED, how = STOCK, t = loss.t, key = id, name = loss.name, house = home,
			units = have > 0 and have or loss.units, parts = {}, lost = loss.amount,
		}
		if have > 0 then
			local price = Market:PriceIn(home, id)
			row.usual, row.trend = Market:UsualIn(home, id)
			if price then
				row.each = price
				row.got = Round(math.min(price, row.usual or price) * have * (1 - cut))
				row.vsUsual = row.usual and (price - row.usual) / row.usual
			end
		end
		rows[#rows + 1] = row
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
		elseif event.kind == "mailed" then
			Mailed(lots, event)
		elseif event.kind == "disenchanted" then
			Disenchanted(lots, event)
		elseif event.kind == "stocked" then
			Stocked(lots, event, rows)
		elseif event.kind == "sold" then
			Sale(lots, event, lost, rows)
		elseif (event.kind == "expired" or event.kind == "cancelled") and (event.deposit or 0) > 0 then
			local loss = lost[id] or { amount = 0 }
			loss.amount, loss.t, loss.name, loss.units = loss.amount + event.deposit, event.t, event.name, event.count
			lost[id] = loss
		elseif event.kind == "listed" and event.open > 0 and now - event.t < History.SETTLED_AFTER then
			listed[id] = (listed[id] or 0) + event.open
		end
	end
	Left(lots, listed, lost, rows)
	LostOnStock(lost, listed, rows)
	return rows
end

-- The trades that pass the filter, each as a row, and what they add up to:
-- { spent, made (after the cut), trades, up (that made a profit), lost (deposits, of every
--   row shown), profit (made less spent and lost), stock (what own stock sold for),
--   heldCost, heldWorth (of what is held and has a cost and a price now) }.
-- filter: days (sales and what was used, by when; 0 for all), search (lower case, may
-- be ""), plus the saved options.
function Trades:List(filter)
	local options = ns.db.options.trades
	local since = filter.days > 0 and time() - filter.days * 86400 or 0
	local entries = {}
	local summary = { spent = 0, made = 0, trades = 0, up = 0, lost = 0, stock = 0, heldCost = 0, heldWorth = 0 }
	for _, row in ipairs(self:Replay()) do
		if options[SHOWN_BY[row.how]] and (row.status == SOLD or options[SHOWN_BY[row.status]])
			and (row.status == HOLDING or row.t >= since)
			and (filter.search == "" or row.name:lower():find(filter.search, 1, true)) then
			row.item = IsKey(row.key) and Market:SplitKey(row.key) or nil
			row.link = row.item and Market:ListingLink(row.key)
			row.howLabel, row.statusLabel = HOW_LABEL[row.how], STATUS_LABEL[row.status]
			entries[#entries + 1] = row
			summary.lost = summary.lost + (row.lost or 0)
			if row.status == SOLD and row.cost then
				summary.spent, summary.made = summary.spent + row.cost, summary.made + row.got
				summary.trades = summary.trades + 1
				summary.up = summary.up + (row.profit > 0 and 1 or 0)
			elseif row.status == SOLD then
				summary.stock = summary.stock + row.got
			elseif row.status == HOLDING and row.got and row.cost then
				summary.heldCost, summary.heldWorth = summary.heldCost + row.cost, summary.heldWorth + row.got
			end
		end
	end
	summary.profit = summary.made - summary.spent - summary.lost
	return entries, summary
end

-- Each way of trading, summed up: { how, name, icon, about, sales, up, cost, got, lost,
-- profit, margin, heldCost, heldWorth }, in the order of METHODS. Sales count when their
-- cost is known; what is held counts when it has a price now. Lost deposits count from
-- every row of the period, as List counts them, and come off the profit. filter: days and search, as List
-- takes them; the options of what to show leave it be, so it always tells them all.
function Trades:Breakdown(filter)
	local since = filter.days > 0 and time() - filter.days * 86400 or 0
	local sums, byHow = {}, {}
	for _, method in ipairs(METHODS) do
		local sum = { how = method.how, name = method.name, icon = method.icon, about = method.about,
			sales = 0, up = 0, cost = 0, got = 0, lost = 0, heldCost = 0, heldWorth = 0 }
		sums[#sums + 1], byHow[method.how] = sum, sum
	end
	for _, row in ipairs(self:Replay()) do
		local sum = byHow[row.how]
		if sum and (filter.search == "" or row.name:lower():find(filter.search, 1, true)) then
			if row.lost and (row.status == HOLDING or row.t >= since) then
				sum.lost = sum.lost + row.lost
			end
			if row.status == SOLD and row.cost and row.t >= since then
				sum.sales, sum.up = sum.sales + 1, sum.up + (row.profit > 0 and 1 or 0)
				sum.cost, sum.got = sum.cost + row.cost, sum.got + row.got
			elseif row.status == HOLDING and row.got then
				sum.heldCost, sum.heldWorth = sum.heldCost + row.cost, sum.heldWorth + row.got
			end
		end
	end
	for _, sum in ipairs(sums) do
		sum.profit = sum.got - sum.lost - sum.cost
		sum.margin = sum.cost > 0 and sum.profit / sum.cost or nil
	end
	return sums
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local frame, list

local COLUMNS = {
	{ key = "name", label = "Item", width = 150, left = true },
	{ key = "t", label = "When", width = 70,
		tip = "When sold; for what is held or used, when bought or crafted." },
	{ key = "howLabel", label = "How", width = 72,
		tip = "Crafted, Disenchanted, Blackwater (between houses), Speculation (same house) or Own stock (cost unknown)." },
	{ key = "statusLabel", label = "Status", width = 60,
		tip = "Sold, Holding (valued today) or Used (gone, or into a crate; only its lost deposits count)." },
	{ key = "units", label = "Units", width = 44 },
	{ key = "cost", label = "Cost", width = 78,
		tip = "Price paid, or a craft's reagents." },
	{ key = "got", label = "Return", width = 80,
		tip = "Sold: after the cut. Holding: worth today, after the cut." },
	{ key = "lost", label = "Lost", width = 64,
		tip = "Deposits lost on listings that expired or were cancelled. Sold: since the last sale. Held or used: not yet made up by a sale." },
	{ key = "profit", label = "Profit", width = 82, tip = "Return less lost deposits and cost." },
	{ key = "margin", label = "Margin", width = 52, tip = "Profit over cost." },
	{ key = "held", label = "Held", width = 44,
		tip = "Time from buying to selling, or to today." },
	{ key = "vsUsual", label = "vs Usual", width = 56,
		tip = "Price against its usual. Above 0 is a good time." },
}

local STATUS_COLOR = { [SOLD] = GREEN_FONT_COLOR, [USED] = GRAY_FONT_COLOR }

local function Held(seconds)
	if not seconds then
		return W.DASH
	end
	local hours = seconds / 3600
	return hours < 24 and ("%dh"):format(hours) or ("%dd"):format(hours / 24)
end

-- A lost deposit, in red; a dash for none.
local function Lost(copper)
	if not copper or copper == 0 then
		return W.DASH
	end
	return RED_FONT_COLOR:WrapTextInColorCode(Money(copper))
end
Trades.Lost = Lost

local function FillRow(cells, entry)
	local color = STATUS_COLOR[entry.status]
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(date("%b %d", entry.t))
	cells[3]:SetText(entry.howLabel)
	cells[4]:SetText(color and color:WrapTextInColorCode(entry.statusLabel) or entry.statusLabel)
	cells[5]:SetText(FormatLargeNumber(entry.units))
	cells[6]:SetText(Money(entry.cost))
	cells[7]:SetText(Money(entry.got))
	cells[8]:SetText(Lost(entry.lost))
	cells[9]:SetText(SignedMoney(entry.profit))
	cells[10]:SetText(Percent(entry.margin))
	cells[11]:SetText(Held(entry.held))
	cells[12]:SetText(Percent(entry.vsUsual))
end

-- " with postage", for a lot whose cost counts what mailing it cost.
local function WithPostage(lot)
	return (lot.postage or 0) > 0 and " with postage" or ""
end

-- Where the units came from, a line for each lot.
local function AddLots(entry)
	if entry.how == STOCK then
		GameTooltip_AddHighlightLine(GameTooltip,
			"Cost unknown: gathered, looted or older than Tradewinds.", true)
		return
	end
	for index, part in ipairs(entry.parts) do
		if index > LOTS_SHOWN then
			GameTooltip_AddDisabledLine(GameTooltip, ("and %d more"):format(#entry.parts - LOTS_SHOWN))
			break
		end
		local lot = part.lot
		if lot.parts then
			GameTooltip_AddHighlightLine(GameTooltip, ("%d crafted %s, %s each%s, out of:"):format(
				part.units, date("%b %d", lot.t), Money(lot.each), WithPostage(lot)))
			for _, reagent in ipairs(lot.parts) do
				local note = reagent.unknown and "no price, counted as 0"
					or reagent.paid and ("bought in %s"):format(HouseLabel(reagent.paid.house or HomeHouse()))
					or "at its price then"
				if reagent.paid and reagent.paid.parts then
					note = "crafted"
				elseif reagent.paid and reagent.paid.from then
					note = "disenchanted"
				end
				GameTooltip_AddHighlightLine(GameTooltip, ("  %s x%d: %s, %s"):format(
					reagent.name, reagent.units, Money(reagent.cost), note))
			end
		elseif lot.from then
			GameTooltip_AddHighlightLine(GameTooltip, ("%d from disenchanting %s, %s each%s, out of:"):format(
				part.units, date("%b %d", lot.t), Money(lot.each), WithPostage(lot)))
			for _, gear in ipairs(lot.from) do
				GameTooltip_AddHighlightLine(GameTooltip, ("  %s: %s, %s"):format(gear.lot.name,
					Money(gear.units * gear.lot.each),
					gear.lot.parts and "crafted" or ("bought in %s"):format(HouseLabel(gear.lot.house or HomeHouse()))))
			end
		else
			GameTooltip_AddHighlightLine(GameTooltip, ("%d bought in %s %s, %s each%s"):format(
				part.units, HouseLabel(lot.house), date("%b %d", lot.t), Money(lot.each), WithPostage(lot)))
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
		GameTooltip_AddHighlightLine(GameTooltip, ("%s after the cut"):format(Money(entry.got)), true)
		if entry.lost > 0 then
			GameTooltip_AddHighlightLine(GameTooltip, ("Less %s lost deposits"):format(
				Money(entry.lost)), true)
		end
		if entry.usual then
			GameTooltip_AddHighlightLine(GameTooltip, ("Usual: %s"):format(Money(entry.usual)))
		end
	elseif entry.status == HOLDING then
		GameTooltip_AddNormalLine(GameTooltip, ("%d still held"):format(entry.units))
		if entry.each then
			GameTooltip_AddHighlightLine(GameTooltip, ("%s each today in %s, usual %s"):format(
				Money(entry.each), HouseLabel(entry.house), Money(entry.usual)), true)
		else
			GameTooltip_AddHighlightLine(GameTooltip, ("None listed in %s today"):format(
				HouseLabel(entry.house)), true)
		end
		local trend = entry.trend
		if trend and trend ~= 0 then
			GameTooltip_AddColoredLine(GameTooltip, ("Price %s about %d%% a week"):format(
				trend < 0 and "falling" or "rising", math.abs(trend)), trend < 0 and RED_FONT_COLOR or GREEN_FONT_COLOR, true)
		end
	elseif entry.crate then
		GameTooltip_AddNormalLine(GameTooltip, ("%d into %s, %s"):format(entry.units, entry.crate, date("%b %d %H:%M", entry.t)))
	else
		GameTooltip_AddNormalLine(GameTooltip, ("%d used"):format(entry.units))
		GameTooltip_AddHighlightLine(GameTooltip,
			"Not in any bag, bank or auction seen.", true)
	end
	if entry.status ~= SOLD and (entry.lost or 0) > 0 then
		GameTooltip_AddColoredLine(GameTooltip, ("%s in deposits lost on listings no sale has made up for"):format(
			Money(entry.lost)), RED_FONT_COLOR, true)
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
		{ "Disenchanted", "disenchanted" },
		{ "Blackwater flips", "transfers" },
		{ "Speculation flips", "flips" },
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

------------------------------------------------------------------------
-- The breakdown under the list, by way of trading
------------------------------------------------------------------------
local breakdown
local BREAKDOWN_COLUMNS = {
	{ key = "name", label = "Method", width = 224, left = true },
	{ key = "sales", label = "Sales", width = 56, tip = "Sales with a known cost." },
	{ key = "up", label = "Up", width = 56, tip = "Sales that made a profit." },
	{ key = "cost", label = "Cost", width = 100 },
	{ key = "got", label = "Return", width = 100, tip = "After the cut." },
	{ key = "lost", label = "Lost", width = 72, tip = "Deposits lost on listings, of what sold in the period and what is held." },
	{ key = "profit", label = "Profit", width = 100, tip = "Return less lost deposits and cost." },
	{ key = "margin", label = "Margin", width = 64, tip = "Profit over cost." },
	{ key = "heldWorth", label = "Holding", width = 100, tip = "Unsold, worth today after the cut." },
}
Trades.BREAKDOWN_HEIGHT = 4 + W.HEADER_HEIGHT + 2 + #METHODS * W.ROW_HEIGHT + 6

local function FillBreakdownRow(cells, sum)
	cells[1]:SetText(sum.name)
	cells[2]:SetText(FormatLargeNumber(sum.sales))
	cells[3]:SetText(FormatLargeNumber(sum.up))
	cells[4]:SetText(Money(sum.cost))
	cells[5]:SetText(Money(sum.got))
	cells[6]:SetText(Lost(sum.lost))
	cells[7]:SetText(SignedMoney(sum.profit))
	cells[8]:SetText(Percent(sum.margin))
	cells[9]:SetText(Money(sum.heldWorth))
end

local function ShowBreakdownTooltip(row, sum)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip_SetTitle(GameTooltip, sum.name)
	GameTooltip_AddNormalLine(GameTooltip, sum.about)
	if sum.heldCost > 0 then
		GameTooltip_AddHighlightLine(GameTooltip, ("Holding: cost %s, worth %s"):format(Money(sum.heldCost), Money(sum.heldWorth)))
	end
	GameTooltip:Show()
end

local lastBreakdown
local function ShowBreakdown()
	local sums = Trades:Breakdown(lastBreakdown)
	if breakdown.sortKey then
		Market:Sort(sums, breakdown.sortKey, breakdown.descending)
	end
	breakdown:SetEntries(sums)
end

-- The History tab builds it under its list, for both of its views.
function Trades:BuildBreakdown(page, inset)
	local noHidden = {}
	breakdown = W.CreateList({
		parent = page, inset = inset, columns = BREAKDOWN_COLUMNS,
		hidden = function()
			return noHidden
		end,
		item = function()
			return nil
		end,
		icon = function(sum)
			return sum.icon
		end,
		fill = FillBreakdownRow,
		tooltip = ShowBreakdownTooltip,
		rightClick = function() end,
		onSort = ShowBreakdown,
	})
end

-- filter: days and search.
function Trades:RefreshBreakdown(filter)
	lastBreakdown = filter
	ShowBreakdown()
end

function Trades:SetShown(shown)
	frame:SetShown(shown)
end

local function Message(entries)
	if #entries > 0 then
		return nil
	end
	return "No trades to show.\nBuy or craft, then sell: it shows once the money is out of the mail.\nOr pick a longer time, clear the search or tick more Options."
end

-- period: the label of how far back it looks.
function Trades:Refresh(filter, period, resetScroll)
	local entries, summary = self:List(filter)
	Market:Sort(entries, list.sortKey, list.descending)
	list:SetEntries(entries, resetScroll)
	local profit = summary.profit
	UI.SetStatus(("%s   |   Profit %s on %s (%s)   |   %d of %d up   |   Deposits lost %s   |   Own stock %s   |   Holding %s, worth %s"):format(
		period, SignedMoney(profit), Money(summary.spent), Percent(summary.spent > 0 and profit / summary.spent or nil),
		summary.up, summary.trades, Money(summary.lost), Money(summary.stock), Money(summary.heldCost), Money(summary.heldWorth)))
	list:SetMessage(Message(entries))
end
