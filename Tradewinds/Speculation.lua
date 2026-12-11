-- The Speculation tab: cheap reagents that dear goods are made from. Crafters of a dear
-- good can pay far more for a cheap reagent of it than it usually costs, and when the
-- good is in demand they do: on 2026-12-09 Fire Oil, usually 55c, sold for 32s and more,
-- because Elixir of Holy Power is made from it. The tab ranks reagents by how far their
-- price could rise before crafting stops paying, and shows how short their supply is, what
-- buying all of it costs, what keeping a listing up costs, and how often they spiked.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, PerDay, DASH, ShortMoney = W.Money, W.PerDay, W.DASH, W.ShortMoney

local Speculation = {}
ns.Speculation = Speculation

local STATUS_HEIGHT = 26
-- An item is spiking now at this many times its usual price, as the updater counts a
-- spike day; it has not spiked yet below NOT_YET times.
local SPIKING = 3
local NOT_YET = 1.5
-- A product at this many times its usual price makes its reagents part of the wave.
local WAVE = 2
-- A product counts for a wave only when its crafters use at least this share of the
-- reagent's daily use: over 30 days of history, waves from smaller products were followed
-- by a rise no more often than days without one.
local WAVE_SHARE = 0.2
-- A product that sells less than this many a day makes no demand worth counting.
local PRODUCT_SELLS = 1
-- A reagent is listed when crafters could pay at least this many times its price, and at
-- that price would still buy at least MIN_BUYERS a day: a price that two breastplates a day
-- pay is no market to corner.
local MIN_ROOM = 2
local MIN_BUYERS = 10
-- Big volume: crafters use at least this many a day. Speculating on a reagent pays only
-- when a lot of it is bought: a high price on a few units a day is pocket change.
local BIG_VOLUME = 100
-- A faction house keeps 2.5% of what a vendor pays for each hour of an auction, at every
-- auction length: a day's listing costs 60% of it. A listing never costs less than 1c.
local DAY_RATE = 0.60
local LEAST_DEPOSIT = 1
-- Price limits under Options, in copper; 0 for any price.
local CHEAPER_THAN = { 100, 1000, 10000, 0 }

-- Fish the game files as something other than meat: the alchemists' fish are "other trade
-- goods", the rest food or quest items.
local FISH = {
	[6358] = true, [6359] = true, [13422] = true, -- Oily Blackmouth, Firefin Snapper, Stonescale Eel
	[6522] = true, [13755] = true, [13893] = true, [13890] = true, -- Deviate Fish, Winter Squid, Mightfish, Armorfish
}
-- Item types under Options, by the game's item class and subclass, first match wins; the rest
-- are "Gear & other". Metal & Stone splits by whether a recipe makes it: ore and stone are
-- gathered, bars and grinding stones made.
local TYPES = {
	{ "Herbs", function(class, sub) return class == 7 and sub == 9 end },
	{ "Ore & stone", function(class, sub, crafted) return class == 7 and sub == 7 and not crafted end },
	{ "Bars & grinding stones", function(class, sub, crafted) return class == 7 and sub == 7 and crafted end },
	{ "Meat & fish", function(class, sub, _, itemID) return (class == 7 and sub == 8) or FISH[itemID] end },
	{ "Leather & hides", function(class, sub) return class == 7 and sub == 6 end },
	{ "Cloth", function(class, sub) return class == 7 and sub == 5 end },
	{ "Enchanting", function(class, sub) return class == 7 and sub == 12 end },
	{ "Elemental", function(class, sub) return class == 7 and sub == 10 end },
	{ "Engineering parts", function(class, sub) return class == 7 and sub == 1 end },
	{ "Gems, dyes & other", function(class) return class == 7 end },
	{ "Drops & quest items", function(class) return class == 15 or class == 12 end },
	{ "Consumables", function(class) return class == 0 end },
}
local OTHER_TYPE = "Gear & other"

local function TypeOf(itemID)
	local class, sub = Market:ItemClass(itemID)
	local crafted = #Market:RecipesMaking(itemID) > 0
	for _, kind in ipairs(TYPES) do
		if kind[2](class, sub, crafted, itemID) then
			return kind[1]
		end
	end
	return OTHER_TYPE
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- An item's price now: its cheapest listing, what a buyer pays. The market value runs at
-- twice the cheapest or more on one item-day in seven, when a few dear listings drag it up.
local function Now(row)
	return row and (row[2] or row[1])
end

-- An item's price now as a multiple of its usual one, or nil.
local function Multiple(listings, usual, itemID)
	local now, norm = Now(listings[itemID]), usual[itemID]
	if now and norm and norm[1] > 0 then
		return now / norm[1]
	end
end

-- What a crafter counts one unit of a reagent at: what a vendor sells it for, else its
-- usual price, else its price now; nil when none is known.
local function ReagentPrice(listings, usual, itemID)
	return ns.GetVendorBuyPrice(itemID) or (usual[itemID] and usual[itemID][1])
		or (listings[itemID] and listings[itemID][1])
end

-- Whether `recipe` is how its product gets made, so that what the product sells is demand
-- for its reagents: the cheapest way, with reagents at the prices ReagentPrice gives, among
-- the ways without a cooldown. A recipe with a cooldown counts only when every way has one,
-- and then only when it is the cheapest of them.
-- Transmute: Iron to Gold makes a Gold Bar from a 3s 72c Iron Bar, against 11s 86c of Gold
-- Ore, but only once an hour: Gold Bars still sell for 12s 93c, smelted from ore, and would
-- otherwise all count against Iron Bar.
local function CheapestWay(listings, usual, recipe)
	local ways = Market:RecipesMaking(recipe.product)
	if #ways < 2 then
		return true
	end
	local uncapped = {}
	for _, way in ipairs(ways) do
		if not way.cooldown then
			uncapped[#uncapped + 1] = way
		end
	end
	if #uncapped > 0 then
		if recipe.cooldown then
			return false
		end
		ways = uncapped
	end
	local function UnitCost(way)
		local cost = 0
		for _, reagent in ipairs(way.reagents) do
			local price = ReagentPrice(listings, usual, reagent[1])
			if not price then
				return math.huge
			end
			cost = cost + price * reagent[2]
		end
		return cost / way.made
	end
	local own = UnitCost(recipe)
	for _, way in ipairs(ways) do
		if way ~= recipe and UnitCost(way) < own then
			return false
		end
	end
	return true
end

-- What crafters can pay for one unit of `itemID` as a reagent of `recipe` and still break
-- even, with the product at `productPrice`: the product after the house's cut, less the
-- other reagents, over the units of this one it takes. nil when another reagent has no price.
local function CanPay(listings, usual, recipe, itemID, productPrice, cut)
	local others, count = 0, 0
	for _, reagent in ipairs(recipe.reagents) do
		if reagent[1] == itemID then
			count = count + reagent[2]
		else
			local price = ReagentPrice(listings, usual, reagent[1])
			if not price then
				return nil
			end
			others = others + price * reagent[2]
		end
	end
	return (productPrice * recipe.made * (1 - cut) - others) / count, count
end

-- One recipe that `itemID` goes into, at the item's usual price `price`: { name, product,
-- profession, canPay (at the product's usual price), canPayNow (at its price now), sold
-- (products a day), need (units of the item a day), count (units a craft takes), made,
-- productUsual, productNow, multiple (product now against usual), why }. why says why the use
-- does not count as demand, or is nil when it does: a use counts only when its product sells,
-- when crafting it pays at the item's usual price (nobody turns 6 Thick Leather into a Rugged
-- Leather that sells for less, however many Rugged Leather sell), and when the recipe is the
-- way the product is made.
local function Evaluate(listings, usual, itemID, recipe, cut, price)
	local product = recipe.product
	local norm, row = usual[product], listings[product]
	local count = 0
	for _, reagent in ipairs(recipe.reagents) do
		if reagent[1] == itemID then
			count = count + reagent[2]
		end
	end
	local use = {
		name = Market:KnownItemName(product) or recipe.name, product = product,
		profession = Market.professions[recipe.profession] or recipe.profession,
		sold = row and row[5] or 0, count = count, made = recipe.made,
		productUsual = norm and norm[1], productNow = Now(row), multiple = Multiple(listings, usual, product),
	}
	use.need = use.sold * count / recipe.made
	use.canPay = norm and CanPay(listings, usual, recipe, itemID, norm[1], cut)
	use.canPayNow = use.productNow and CanPay(listings, usual, recipe, itemID, use.productNow, cut)
	if not norm then
		use.why = "No usual price"
	elseif use.sold < PRODUCT_SELLS then
		use.why = "Sells under 1 a day"
	elseif not use.canPay then
		use.why = "A reagent has no price"
	elseif use.canPay < price then
		use.why = "Sells for less than it costs"
	elseif not CheapestWay(listings, usual, recipe) then
		use.why = recipe.cooldown and "Cooldown; made another way" or "Made more cheaply another way"
	end
	return use
end

-- The uses of an item as a reagent that count, as Evaluate gives them, the most used first;
-- the units crafters use a day; and the best price to sell it at, or nil when no use can pay
-- minRoom (MIN_ROOM, or 1 for any rise) times its usual price to at least MIN_BUYERS a day.
-- A seller sets one price, and at a price only the crafters who can pay it still buy. So the
-- best price is the one that earns the most a day above the usual price: it times the units
-- a day bought by the crafters of every product that can pay it. A dear product that sells
-- twice a day sets the price only when selling to its crafters alone beats selling far more
-- for less. best = { price, buying (units a day at that price), upside (gold a day above the
-- usual price), use (the use whose crafters buy the most at that price) }.
local function Uses(listings, usual, itemID, cut, minRoom)
	local uses, need = {}, 0
	local price = usual[itemID][1]
	for _, recipe in ipairs(Market:RecipesUsing(itemID)) do
		local use = Evaluate(listings, usual, itemID, recipe, cut, price)
		if not use.why then
			uses[#uses + 1] = use
			need = need + use.need
		end
	end
	table.sort(uses, function(a, b)
		return a.canPay > b.canPay
	end)
	local best, buying = nil, 0
	for _, use in ipairs(uses) do
		buying = buying + use.need
		local upside = buying * (use.canPay - price)
		if use.canPay >= price * minRoom and use.canPay > price and buying >= MIN_BUYERS and (not best or upside > best.upside) then
			best = { price = use.canPay, buying = buying, upside = upside }
		end
	end
	table.sort(uses, function(a, b)
		return a.need > b.need
	end)
	if best then
		for _, use in ipairs(uses) do
			if use.canPay >= best.price then
				best.use = use
				break
			end
		end
	end
	return uses, need, best
end

-- Every recipe an item goes into, in this character's house, as Evaluate gives them, those
-- that do not count too; nil when the house has no prices or no usual price for the item.
function Speculation:Recipes(itemID)
	local houseKey = ns.Holdings:House()
	local listings = houseKey and Market:HouseListings(houseKey)
	local norm = listings and Market:HouseUsual(houseKey)[itemID]
	if not norm then
		return nil
	end
	local usual, cut, found = Market:HouseUsual(houseKey), Market:CutIn(false), {}
	for _, recipe in ipairs(Market:RecipesUsing(itemID)) do
		found[#found + 1] = Evaluate(listings, usual, itemID, recipe, cut, norm[1])
	end
	return found
end

-- Cheap reagents of what sells, in this character's house, that pass the filter. Returns
-- nil when the house has no prices; the second value counts the reagents before filtering.
-- filter: cheaperThan (copper, 0 for any), notYet (only what is under 1.5 times its usual
-- price now), wave (only reagents of what is spiking now), craftable (only what a character
-- of the account can craft), busy (only what crafters use 100 or more of a day), room (false
-- also lists what crafters can pay under twice the usual price for, if above it), type (one
-- of the item types under Options, or nil for any), search (lower case, may be "").
function Speculation:List(filter)
	local houseKey = ns.Holdings:House()
	local listings = houseKey and Market:HouseListings(houseKey)
	if not listings then
		return nil
	end
	local usual = Market:HouseUsual(houseKey)
	local spiked, ceilings = Market:HouseSpikes(houseKey), Market:HouseCeilings(houseKey)
	local held, up = ns.Holdings:Held(houseKey), ns.History:Up(houseKey)
	local cut = Market:CutIn(false)
	local entries, counted = {}, 0
	for itemID, norm in pairs(usual) do
		-- What a vendor sells never runs short, so it cannot be cornered.
		if Market:IsReagent(itemID) and not ns.GetVendorBuyPrice(itemID) then
			local uses, need, best = Uses(listings, usual, itemID, cut, filter.room == false and 1 or MIN_ROOM)
			if best then
				counted = counted + 1
				local row, spike, ceiling = listings[itemID], spiked[itemID], ceilings[itemID]
				local multiple = Multiple(listings, usual, itemID)
				local entry = {
					key = itemID, item = itemID, name = Market:ItemName(itemID), type = TypeOf(itemID),
					usual = norm[1], now = Now(row), multiple = multiple,
					spikingNow = multiple ~= nil and multiple >= SPIKING,
					listed = row and row[4] or 0, sold = row and row[5],
					uses = uses, bestName = best.use.name, canPay = best.price, room = best.price / norm[1],
					need = need, buying = best.buying, held = held[itemID], yours = up[itemID],
					spikeDays = spike and spike[2], spike = spike and spike[3], peak = spike and spike[4],
					spikesAfter = spike and spike[5], spikesGone = spike and spike[6],
					hourHigh = ceiling and ceiling[1], paid = ceiling and ceiling[2],
				}
				-- What a spike brings: the middle spike day's market value, or the dearest units
				-- left at within an hour if that is more. Not the highest spike day: a market
				-- value is what is listed, not what sold, and Grave Moss, usually 5s 42c, had a
				-- day at 41g while the dearest it sold for in an hour was 24s.
				local peak = math.max(entry.spike or 0, entry.paid or 0)
				entry.peakTimes = peak > 0 and peak / norm[1] or nil
				entry.supply = need > 0 and entry.listed / need or nil
				entry.buyAll = row and row[1] and row[1] * entry.listed
				for _, use in ipairs(uses) do
					entry.canPayNow = math.max(entry.canPayNow or 0, use.canPayNow or 0)
					if multiple and multiple < NOT_YET and use.multiple and use.multiple >= WAVE
						and need > 0 and use.need / need >= WAVE_SHARE then
						entry.waveTop = math.max(entry.waveTop or 0, use.multiple)
					end
				end
				local offer = Market:CraftOffer(itemID)
				if offer then
					entry.craftCost, entry.crafters = offer.each, offer.who
				end
				local sells = ns.GetVendorSellPrice(itemID)
				if sells then
					entry.vendor = sells
					entry.deposit = math.max(math.floor(sells * DAY_RATE), LEAST_DEPOSIT)
				else
					entry.waiting = true
				end
				if (filter.cheaperThan == 0 or norm[1] < filter.cheaperThan)
					and (not filter.notYet or (multiple ~= nil and multiple < NOT_YET))
					and (not filter.wave or entry.waveTop ~= nil)
					and (not filter.craftable or offer ~= nil)
					and (not filter.busy or need >= BIG_VOLUME)
					and (not filter.type or entry.type == filter.type)
					and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)
						or entry.bestName:lower():find(filter.search, 1, true)) then
					entries[#entries + 1] = entry
				end
			end
		end
	end
	return entries, counted
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list, recipeList
local search = ""
local selected -- the item whose recipes show below the list
-- Room under the list for the recipes of the selected item: a header and six rows.
local DETAIL_HEIGHT = 156

local function HomeLabel()
	return ns.FACTION_LABEL[ns.home.faction]
end

local COLUMNS = {
	{ key = "name", label = "Item", width = 220, left = true },
	{ key = "held", label = "Held", width = 44,
		tip = "Units your characters hold: banks, bags, account bank." },
	{ key = "yours", label = "Yours", width = 44,
		tip = "Units you have listed now." },
	{ key = "usual", label = "Usual", width = 60,
		tip = "Median daily market value, last 14 days." },
	{ key = "now", label = "Now", width = 60,
		tip = "Cheapest listed now. Green: 3x usual or more." },
	{ key = "multiple", label = "vs usual", width = 56,
		tip = "Now against usual. Below 0: cheap today." },
	{ key = "peakTimes", label = "Peak", width = 50,
		tip = "A spike over usual: the middle spike day, or the dearest hourly sale." },
	{ key = "spikeDays", label = "Spikes", width = 46,
		tip = "Days this month at 3x usual or more." },
	{ key = "canPay", label = "Can pay", width = 60,
		tip = "Best price to sell at: most gold a day, at 2x usual or more and 10+ a day." },
	{ key = "room", label = "Room", width = 50,
		tip = "Can pay over usual price." },
	{ key = "need", label = "Need/day", width = 56,
		tip = "Units a day crafters use, over crafts that pay." },
	{ key = "supply", label = "Supply", width = 54,
		tip = "Days of need that today's listings cover." },
	{ key = "buyAll", label = "Buy all", width = 60,
		tip = "Cost of every unit listed now." },
	{ key = "deposit", label = "Deposit", width = 56,
		tip = "A day's listing, per unit." },
}

local function Times(multiple)
	return multiple and ("%.1fx"):format(multiple) or DASH
end

-- Now against usual as a percent: "-60%" is cheap today.
local function VsUsual(multiple)
	if not multiple then
		return DASH
	end
	local share = multiple - 1
	local color = share < 0 and GREEN_FONT_COLOR or RED_FONT_COLOR
	return color:WrapTextInColorCode(("%+d%%"):format(share * 100 + (share < 0 and -0.5 or 0.5)))
end

local function Count(units)
	return units and units > 0 and FormatLargeNumber(units) or DASH
end

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(Count(entry.held))
	cells[3]:SetText(Count(entry.yours))
	cells[4]:SetText(ShortMoney(entry.usual))
	cells[5]:SetText(entry.spikingNow and GREEN_FONT_COLOR:WrapTextInColorCode(ShortMoney(entry.now)) or ShortMoney(entry.now))
	cells[6]:SetText(VsUsual(entry.multiple))
	cells[7]:SetText(Times(entry.peakTimes))
	cells[8]:SetText(entry.spikeDays and tostring(entry.spikeDays) or DASH)
	cells[9]:SetText(ShortMoney(entry.canPay))
	cells[10]:SetText(Times(entry.room))
	cells[11]:SetText(PerDay(entry.need))
	cells[12]:SetText(entry.supply and ("%.1fd"):format(entry.supply) or DASH)
	cells[13]:SetText(ShortMoney(entry.buyAll))
	cells[14]:SetText(entry.waiting and DASH or ShortMoney(entry.deposit))
end

local function Line(text)
	GameTooltip_AddHighlightLine(GameTooltip, text, true)
end

-- At most this many uses in the tooltip.
local MAX_USES = 6

local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.item)
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	GameTooltip_AddNormalLine(GameTooltip, "Used in")
	for index, use in ipairs(entry.uses) do
		if index > MAX_USES then
			Line(("and %d more"):format(#entry.uses - MAX_USES))
			break
		end
		Line(("%s (x%d): %s a day, pays %s%s"):format(use.name, use.count, PerDay(use.sold),
			Money(use.canPay),
			use.multiple and use.multiple >= WAVE and (", %s now (%s)"):format(Money(use.canPayNow), Times(use.multiple)) or ""))
	end
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	Line(("At %s: %s a day"):format(Money(entry.canPay), PerDay(entry.buying)))
	if entry.need > 0 then
		Line(("Need %s a day; %s listed (%.1f |4day:days;)"):format(
			PerDay(entry.need), FormatLargeNumber(entry.listed), entry.supply))
	end
	if entry.buyAll then
		Line(("Buy all: %s"):format(Money(entry.buyAll)))
	end
	-- What crafting it costs, the item's own tooltip already says.
	if entry.waiting then
		Line("Deposit: loading")
	else
		Line(("Deposit: %s a day"):format(Money(entry.deposit)))
	end
	if entry.spikeDays then
		Line(("Spiked %d |4day:days; this month: usually %s, peak %s"):format(
			entry.spikeDays, Money(entry.spike), Money(entry.peak)))
		if (entry.spikesAfter or 0) > 0 then
			Line(("%d of %d spikes gone the next day"):format(entry.spikesGone, entry.spikesAfter))
		end
	end
	if entry.hourHigh then
		Line(entry.paid
			and ("Hourly high %s; sold at %s"):format(Money(entry.hourHigh), Money(entry.paid))
			or ("Hourly high %s; none sold there"):format(Money(entry.hourHigh)))
	end
	if entry.spikingNow then
		GameTooltip_AddColoredLine(GameTooltip, ("Spiking: %s (%s)"):format(Money(entry.now), Times(entry.multiple)),
			GREEN_FONT_COLOR, true)
	elseif not entry.now then
		Line("None listed now.")
	end
	GameTooltip:Show()
end

local function CheaperLabel(copper)
	return copper == 0 and "Any price" or ("Cheaper than %s"):format(Money(copper))
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.speculation
	root:CreateTitle("Usual price")
	for _, copper in ipairs(CHEAPER_THAN) do
		root:CreateRadio(CheaperLabel(copper), function()
			return filter.cheaperThan == copper
		end, function()
			filter.cheaperThan = copper
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Only what has not spiked yet", "notYet" },
		{ "Only reagents of spiking goods", "wave" },
		{ "Only what you can craft", "craftable" },
		{ "Only big volume (100+ a day)", "busy" },
		{ "Only room to double the price", "room" },
	}) do
		root:CreateCheckbox(option[1], function()
			return filter[option[2]]
		end, function()
			filter[option[2]] = not filter[option[2]]
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	local types = root:CreateButton("Type")
	local kinds = { false }
	for _, kind in ipairs(TYPES) do
		kinds[#kinds + 1] = kind[1]
	end
	kinds[#kinds + 1] = OTHER_TYPE
	for _, kind in ipairs(kinds) do
		types:CreateRadio(kind or "Any type", function()
			return (filter.type or false) == kind
		end, function()
			filter.type = kind or nil
			UI:Refresh(true)
		end)
	end
	list:AddColumnsMenu(root)
end

-- The recipes the selected item goes into ---------------------------------------------------
local RECIPE_COLUMNS = {
	{ key = "name", label = "Made from it", width = 222, left = true },
	{ key = "profession", label = "Profession", width = 84 },
	{ key = "count", label = "Takes", width = 44, tip = "Units of the item one craft takes." },
	{ key = "made", label = "Makes", width = 44, tip = "Products one craft makes." },
	{ key = "productUsual", label = "Usual", width = 60, tip = "What the product usually goes for." },
	{ key = "productNow", label = "Now", width = 60,
		tip = "Product's market value now. Green: 2x usual or more." },
	{ key = "sold", label = "Sold/day", width = 60, tip = "Products sold a day." },
	{ key = "canPay", label = "Can pay", width = 60,
		tip = "Most a crafter can pay for one and break even." },
	{ key = "need", label = "Need/day", width = 60, tip = "Units a day crafters use for it." },
	{ key = "why", label = "Counted", width = 190,
		tip = "Whether it counts, or why not." },
}

local function FillRecipeRow(cells, use)
	cells[1]:SetText(W.ColoredItemName(use.product, use.name))
	cells[2]:SetText(use.profession)
	cells[3]:SetText(tostring(use.count))
	cells[4]:SetText(tostring(use.made))
	cells[5]:SetText(ShortMoney(use.productUsual))
	cells[6]:SetText(use.multiple and use.multiple >= WAVE and GREEN_FONT_COLOR:WrapTextInColorCode(ShortMoney(use.productNow))
		or ShortMoney(use.productNow))
	cells[7]:SetText(PerDay(use.sold))
	cells[8]:SetText(use.canPay and ShortMoney(math.max(use.canPay, 0)) or DASH)
	cells[9]:SetText(PerDay(use.need))
	cells[10]:SetText(use.why and GRAY_FONT_COLOR:WrapTextInColorCode(use.why) or "Yes")
end

local function ShowRecipeTooltip(row, use)
	UI.ShowItemTooltip(row, use.product)
	if use.canPayNow and use.multiple and use.multiple >= WAVE then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		GameTooltip_AddColoredLine(GameTooltip, ("At today's price (%s): pays %s"):format(
			Times(use.multiple), Money(use.canPayNow)), GREEN_FONT_COLOR, true)
	end
	GameTooltip:Show()
end

local function RefreshRecipes()
	local uses = selected and Speculation:Recipes(selected) or {}
	Market:Sort(uses, recipeList.sortKey, recipeList.descending)
	recipeList:SetEntries(uses, true)
	recipeList:SetMessage(not selected and "Click a reagent above to see the recipes made from it." or nil)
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
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT + DETAIL_HEIGHT + 4)

	local detailInset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	detailInset:SetPoint("TOPLEFT", inset, "BOTTOMLEFT", 0, -4)
	detailInset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)
	local noHidden = {}
	recipeList = W.CreateList({
		parent = page, inset = detailInset, columns = RECIPE_COLUMNS, sortKey = "canPay",
		hidden = function()
			return noHidden
		end,
		item = function(use)
			return use.product
		end,
		fill = FillRecipeRow,
		tooltip = ShowRecipeTooltip,
		rightClick = function(use)
			UI.ShowItemLink(use.product, use.name)
		end,
		onSort = RefreshRecipes,
	})

	list = W.CreateList({
		parent = page, inset = inset, columns = COLUMNS, sortKey = "peakTimes",
		hidden = function()
			return ns.db.options.hiddenSpeculationColumns
		end,
		item = function(entry)
			return entry.item
		end,
		fill = FillRow,
		tooltip = ShowTooltip,
		rightClick = function(entry)
			UI.ShowItemLink(entry.item, entry.name)
		end,
		shop = function(entry)
			return { { entry.name } }
		end,
		select = function(entry)
			selected = entry.item
			list:UpdateSelection()
			RefreshRecipes()
		end,
		isSelected = function(entry)
			return entry.item == selected
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
end

-- Shows or hides the page inside the window; builds it the first time it is shown.
function Speculation:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function Message(entries)
	if not ns.Holdings:House() then
		return "No faction yet, so no auction house."
	elseif not entries then
		return ("No prices for %s · %s yet.\n/reload, wait two minutes, then /reload again.")
			:format(ns.RealmsLabel(), HomeLabel())
	elseif #entries == 0 then
		return "Nothing matches.\nClear the search or loosen Options."
	end
end

local function UpdateStatus(counted)
	local houseKey = ns.Holdings:House()
	local house = houseKey and Market:House(houseKey)
	if not house then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	UI.SetStatus(("%s · %s   |   %s |4reagent:reagents; with room to rise   |   %s"):format(
		ns.RealmsLabel(), HomeLabel(), FormatLargeNumber(counted or 0), UI.PricesAge(house)))
end

-- Returns whether a vendor price is still loading, so the window redraws when it arrives.
function Speculation:Refresh(resetScroll)
	local filter = ns.db.options.speculation
	local entries, counted = self:List({
		cheaperThan = filter.cheaperThan, notYet = filter.notYet, wave = filter.wave, craftable = filter.craftable,
		busy = filter.busy, room = filter.room, type = filter.type, search = search,
	})
	local waiting = false
	for _, entry in ipairs(entries or {}) do
		waiting = waiting or entry.waiting == true
	end
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus(counted)
	list:SetMessage(Message(entries))
	RefreshRecipes()
	return waiting
end
