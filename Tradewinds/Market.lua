-- Tradewinds market maths: prices of one auction house, reagent costs, deposit, profit.
local _, ns = ...

local Market = {}
ns.Market = Market

-- Share of the sale the auction house keeps. The faction house's cut and its 8- and 24-hour
-- deposits match what the game charged; the rest are classic's, not yet seen charged.
local CUT = { faction = 0.05, neutral = 0.15 }
-- Deposit as a share of what a vendor pays for the item, by auction length in hours.
-- Kept by the house when the auction expires or is cancelled.
local DEPOSIT_RATE = {
	faction = { [2] = 0.05, [8] = 0.20, [24] = 0.60 },
	neutral = { [2] = 0.25, [8] = 1.00, [24] = 3.00 },
}
Market.DURATIONS = { 2, 8, 24 }
Market.BASIS_LABELS = { "Market value", "Lowest buyout", "Median listing" }

-- Common reagents a vendor sells, copper per unit before reputation discounts.
-- A price seen at a merchant replaces these.
ns.VENDOR_REAGENTS = {
	[3371] = 4, [3372] = 40, [8925] = 500, [18256] = 6000,                         -- vials
	[2320] = 10, [2321] = 100, [4291] = 500, [8343] = 2000, [14341] = 5000,        -- thread
	[2880] = 100, [3466] = 2000, [3857] = 500, [4289] = 50,                        -- flux, coal, salt
	[2324] = 25, [2604] = 50, [6260] = 50, [2605] = 100, [4340] = 350,             -- bleach, dyes
	[4341] = 500, [6261] = 1000, [2325] = 1000, [4342] = 2500, [10290] = 2500,
	[2678] = 2, [2692] = 40, [3713] = 160, [159] = 5, [1179] = 25, [4536] = 5,     -- cooking
	[2596] = 120, [2894] = 50, [6530] = 100,
	[4399] = 200, [4400] = 2000, [10647] = 2000, [10648] = 500,                    -- engineering
	[4470] = 38, [11291] = 4500,                                                   -- wood
}

-- Product categories by item class and subclass, first match wins.
local CATEGORIES = {
	{ "Elixirs", function(class, sub) return class == 0 and sub == 2 end },
	{ "Potions", function(class, sub) return class == 0 and sub == 1 end },
	{ "Flasks", function(class, sub) return class == 0 and sub == 3 end },
	{ "Food", function(class, sub) return class == 0 and sub == 5 end },
	{ "Bandages", function(class, sub) return class == 0 and sub == 7 end },
	{ "Enhancements", function(class, sub) return class == 0 and sub == 6 end },
	{ "Trade goods", function(class) return class == 7 end },
	{ "Weapons", function(class) return class == 2 end },
	{ "Armor", function(class) return class == 4 end },
	{ "Bags", function(class) return class == 1 end },
}
local OTHER = "Other"

-- Umbral Market has the skill needed to learn a recipe only where a recipe item teaches
-- it. For a trainer's recipe the level is AllTheThings', and failing that a guess from
-- the skill at which the recipe turns yellow: 20 below is the most common gap.
local LEARN_BELOW_YELLOW = 20
local trainerLearnAt = Tradewinds_Sources and Tradewinds_Sources.learnAt or {}
-- The recipes the game teaches with the profession, by spell: the skill they come at (1).
-- AllTheThings gives many of them the skill at which they turn yellow.
local starters = Tradewinds_Sources and Tradewinds_Sources.starters or {}
-- The station a recipe is made at, by spell: an Anvil, or one of WoW: Forever's own such as
-- the Fermenter. Shadow Oil and Frost Oil need one, which few crafters can get to.
local stationOf = Tradewinds_Sources and Tradewinds_Sources.stations or {}
-- Seconds before a recipe can be made again, by spell: Transmute: Iron to Gold, an hour.
local cooldownOf = Tradewinds_Sources and Tradewinds_Sources.cooldowns or {}

------------------------------------------------------------------------
-- Recipes
------------------------------------------------------------------------
local data = Tradewinds_Recipes or { professions = {}, recipes = {}, items = {} }
local items = data.items
local suffixes = data.suffixes or {} -- bonus list of a random-suffix variant -> "of the Boar"
Market.professions = data.professions
Market.hasRecipes = #data.recipes > 0

local recipes = {}
local recipesByProduct = {}
local recipesByReagent = {}
local recipeBySpell = {}
local reagentItems = {}
local recipeItems = {} -- the items that teach a recipe
local sources = Tradewinds_Sources and Tradewinds_Sources.items or {} -- recipe item -> where it comes from

local function CategoryOf(itemID)
	local item = items[itemID]
	if item then
		for _, category in ipairs(CATEGORIES) do
			if category[2](item[3], item[4]) then
				return category[1]
			end
		end
	end
	return OTHER
end

for index, row in ipairs(data.recipes) do
	local recipe = {
		name = row[1], profession = row[2], product = row[3], made = row[4], reagents = row[5],
		spell = row[6], skill = row[7], yellow = row[8], grey = row[9], taughtBy = row[10],
		category = CategoryOf(row[3]),
	}
	recipe.station = recipe.spell and stationOf[recipe.spell]
	recipe.cooldown = recipe.spell and cooldownOf[recipe.spell]
	recipe.starter = recipe.spell ~= nil and starters[recipe.spell] ~= nil
	recipe.learnAt = recipe.spell and starters[recipe.spell] or recipe.skill or trainerLearnAt[recipe.spell]
		or (recipe.yellow and math.max(1, recipe.yellow - LEARN_BELOW_YELLOW))
	recipes[index] = recipe
	if recipe.spell then
		recipeBySpell[recipe.spell] = recipe
	end
	recipesByProduct[recipe.product] = recipesByProduct[recipe.product] or {}
	table.insert(recipesByProduct[recipe.product], recipe)
	for _, reagent in ipairs(recipe.reagents) do
		reagentItems[reagent[1]] = true
		recipesByReagent[reagent[1]] = recipesByReagent[reagent[1]] or {}
		table.insert(recipesByReagent[reagent[1]], recipe)
	end
	for _, itemID in ipairs(recipe.taughtBy or {}) do
		recipeItems[itemID] = true
	end
end

function Market:IsReagent(itemID)
	return reagentItems[itemID] == true
end

-- The recipes an item is a reagent of.
function Market:RecipesUsing(itemID)
	return recipesByReagent[itemID] or {}
end

function Market:RecipesMaking(itemID)
	return recipesByProduct[itemID] or {}
end

function Market:IsRecipeItem(itemID)
	return recipeItems[itemID] == true
end

-- The item's name from the data or from the game; nil while the game has not loaded it.
function Market:KnownItemName(itemID)
	local item = items[itemID]
	return item and item[1] or C_Item.GetItemNameByID(itemID)
end

function Market:ItemName(itemID)
	return self:KnownItemName(itemID) or ("Item " .. itemID)
end

-- The game's item class and subclass, as the data has them; nil for an item it lacks.
function Market:ItemClass(itemID)
	local item = items[itemID]
	if item then
		return item[3], item[4]
	end
end

-- The item level the data has for an item; nil for an item it lacks.
function Market:ItemLevel(itemID)
	local item = items[itemID]
	return item and item[5]
end

-- The level an item needs to be used, and its inventory type (Enum.InventoryType), from the
-- data; nil for what the data does not say.
function Market:ItemReq(itemID)
	local item = items[itemID]
	return item and item[6]
end

function Market:ItemSlot(itemID)
	local item = items[itemID]
	return item and item[7]
end

function Market:ItemQuality(itemID)
	local item = items[itemID]
	return item and item[2] or 1
end

-- A house knows what it lists by key: an item's id, or for a random-suffix variant
-- ("of the Boar") the text "item-bonus list". Returns the item, and the bonus list if any.
function Market:SplitKey(key)
	if type(key) == "number" then
		return key
	end
	local itemID, bonus = key:match("^(%d+)-(%d+)$")
	return tonumber(itemID), tonumber(bonus)
end

-- Whether a bonus list is one of the random suffixes the data knows.
function Market:IsSuffix(bonus)
	return suffixes[bonus] ~= nil
end

-- The key of an item the game gave a link for: its id, or for a random-suffix variant
-- "item-bonus list". The bonus lists are the fields after the thirteenth of a link.
function Market:LinkKey(itemID, link)
	local payload = link and link:match("|Hitem:([^|]+)|h")
	if payload then
		local fields = {}
		for field in (payload .. ":"):gmatch("([^:]*):") do
			fields[#fields + 1] = field
		end
		local bonus = fields[13] == "1" and tonumber(fields[14])
		if bonus and self:IsSuffix(bonus) then
			return ("%d-%d"):format(itemID, bonus)
		end
	end
	return itemID
end

-- The item the data knows by a name, when it knows just one: an auction house's mail
-- about a sale names the item and no more. For a variant's name, the plain item.
local byName
function Market:ItemNamed(name)
	if not byName then
		byName = {}
		for itemID, item in pairs(items) do
			byName[item[1]] = byName[item[1]] == nil and itemID or false
		end
	end
	if byName[name] == nil then
		for _, suffix in pairs(suffixes) do
			if name:sub(-#suffix - 1) == " " .. suffix then
				return byName[name:sub(1, -#suffix - 2)] or nil
			end
		end
	end
	return byName[name] or nil
end

-- The name a listing goes by: the item's, with a variant's suffix.
function Market:ListingName(key)
	local itemID, bonus = self:SplitKey(key)
	local suffix = bonus and suffixes[bonus]
	return suffix and (self:ItemName(itemID) .. " " .. suffix) or self:ItemName(itemID)
end

-- What the game calls a variant: the item with its one bonus list. nil for a plain item,
-- which its id says all about.
function Market:ListingLink(key)
	local itemID, bonus = self:SplitKey(key)
	return bonus and ("item:%d::::::::::::1:%d"):format(itemID, bonus) or nil
end

-- The recipe a crafting spell casts, or nil for any other spell.
function Market:RecipeOfSpell(spellID)
	return recipeBySpell[spellID]
end

-- Categories that have recipes in a profession, in display order, with their counts.
function Market:Categories(profession)
	local counts, total = {}, 0
	for _, recipe in ipairs(recipes) do
		if recipe.profession == profession then
			counts[recipe.category] = (counts[recipe.category] or 0) + 1
			total = total + 1
		end
	end
	local list = {}
	for _, category in ipairs(CATEGORIES) do
		if counts[category[1]] then
			list[#list + 1] = { name = category[1], count = counts[category[1]] }
		end
	end
	if counts[OTHER] then
		list[#list + 1] = { name = OTHER, count = counts[OTHER] }
	end
	return list, total
end

------------------------------------------------------------------------
-- Prices of one auction house
------------------------------------------------------------------------
local prices = {} -- of the loaded house: item -> { market value, lowest buyout, median, units listed, sold per day }
local parsed = {} -- house key -> its prices, read from the data file once
local listings = {} -- house key -> those and its random-suffix variants, by key
local past = {} -- house key -> what it has none of now but the house it is compared with has
local usual = {} -- house key -> item -> { its usual market value, the days that is from, trend }
local spikes = {} -- house key -> item -> { units usually listed, spike days, middle spike price, highest }
local ceilings = {} -- house key -> item -> { dearest cheapest unit of an hour, dearest with units leaving }
local weekTexts = {} -- house key -> item -> its weeks as the data file has them, read when asked for
local turnovers = {} -- profession -> the sold/listed of its recipes, ascending; of the loaded house

-- How the sold per day of a house comes about, for a column's tip. The price updater
-- counts it; `watched` is the hours of scans it has counted from so far, and `scans` how
-- many of the player's own full scans split or added to them.
function Market:SoldPerDayTip(houseLabel, key)
	local house = self:House(key)
	local hours = house and house.watched or 0
	local basis
	if hours == 0 then
		basis = "Not counted yet: TSM's regional figure."
	elseif (house.scans or 0) > 0 then
		basis = ("From %d |4hour:hours; of scans, %d of your full scans among them, plus TSM's regional figure.")
			:format(hours, house.scans)
	else
		basis = ("From %d |4hour:hours; of scans, plus TSM's regional figure."):format(hours)
	end
	return ("Units sold a day in the %s auction house, from hourly scans.\n\n%s")
		:format(houseLabel, basis)
end

-- What the data file says about a house (when it was scanned and so on), or nil.
function Market:House(key)
	return Tradewinds_Prices and Tradewinds_Prices.houses[key] or nil
end

-- Adds the rows of one list of the data file to `read`:
-- key -> { market value, lowest buyout, median, units listed, sold per day }.
-- A row of the past has no units listed; it says where its price is from instead:
-- hours = since its last listing, or regional = true for TradeSkillMaster's average.
local function ReadRows(text, read, isPast)
	for key, market, lowest, median, fourth, sold in
		(text or ""):gmatch("([%d-]+):(%d*):(%d*):(%d*):(%d*):([%d.]*)") do
		local row = { tonumber(market), tonumber(lowest), tonumber(median), tonumber(fourth), tonumber(sold) }
		if isPast then
			row.hours, row.regional, row[4] = row[4], row[4] == nil, 0
		end
		read[tonumber(key) or key] = row
	end
	return read
end

-- The scans' market value of an item: the average price of the cheapest 15% of the units
-- listed, rounded down as Umbral Market's are. `lots` are { unit price, units }, cheapest
-- first, and `total` the units listed in all; nil when the lots hold fewer units than the
-- share.
local MARKET_SHARE = 0.15
function Market.MarketValue(lots, total)
	local wanted, units, sum = math.max(1, math.ceil(total * MARKET_SHARE)), 0, 0
	for _, lot in ipairs(lots) do
		local take = math.min(lot[2], wanted - units)
		units, sum = units + take, sum + take * lot[1]
		if units >= wanted then
			return math.floor(sum / units)
		end
	end
	return nil
end

-- What was seen at the auction house since the house's scan stands in for the scan's row:
-- ns.db.live[house key][item id] = { when, price, lowest, units, median }. The price is the
-- market value where a commodity search or a full scan gave one, else the cheapest unit, as
-- are the lowest buyout and the units; the median is a full scan's, else the scan's, and sold
-- per day stays the scan's. An item the scan did not have gets a row once the units listed
-- are known. A price of 0 is a full scan that found none listed: the row goes.
local function Overlay(read, house, seenItems)
	for itemID, seen in pairs(seenItems or {}) do
		if seen[1] > house.ts then
			local row = read[itemID]
			if seen[2] == 0 then
				read[itemID] = nil
			elseif row then
				row[1], row[2], row[3], row[4] = seen[2], seen[3] or row[2], seen[5] or row[3], seen[4] or row[4]
			elseif seen[4] then
				read[itemID] = { seen[2], seen[3] or seen[2], seen[5], seen[4] }
			end
		end
	end
end

-- The prices of the items any house in the data file has listed, or nil when it is not
-- there, with what was seen since. Recipes are costed in these.
function Market:HousePrices(key)
	local house = self:House(key)
	if house and not parsed[key] then
		parsed[key] = ReadRows(house.data, {})
		Overlay(parsed[key], house, ns.db and ns.db.live[key])
	end
	return house and parsed[key] or nil
end

-- Prices just seen at the auction house of a house, item id -> seen: into the rows already
-- read.
function Market:SeenAll(key, seenItems)
	local house = self:House(key)
	if house and parsed[key] then
		Overlay(parsed[key], house, seenItems)
		if listings[key] then
			for itemID in pairs(seenItems) do
				listings[key][itemID] = parsed[key][itemID]
			end
		end
	end
end

function Market:Seen(key, itemID, seen)
	self:SeenAll(key, { [itemID] = seen })
end

-- Everything a house has listed, random-suffix variants included, by key.
function Market:HouseListings(key)
	local house = self:House(key)
	if house and not listings[key] then
		local read = {}
		for itemID, row in pairs(self:HousePrices(key)) do
			read[itemID] = row
		end
		listings[key] = ReadRows(house.variants, read)
	end
	return house and listings[key] or nil
end

-- What a house has none of right now while the house it is compared with has, by key,
-- at the price of its last listing or at the regional average. Nothing can be bought at
-- these prices; they say what a sale there may bring.
function Market:HousePast(key)
	local house = self:House(key)
	if house and not past[key] then
		past[key] = ReadRows(house.past, {}, true)
	end
	return house and past[key] or nil
end

-- What each item usually goes for in a house: the middle one of its daily market values
-- over the last two weeks. Only for plain items, and only those listed often enough.
-- With it the trend: percent a week when those days moved steadily one way, 0 when they
-- did not, nil when they are too few to say.
function Market:HouseUsual(key)
	local house = self:House(key)
	if house and not usual[key] then
		local read = {}
		for itemID, price, days, trend in (house.usual or ""):gmatch("(%d+):(%d+):(%d+):?(-?%d*)") do
			read[tonumber(itemID)] = { tonumber(price), tonumber(days), tonumber(trend) }
		end
		usual[key] = read
	end
	return house and usual[key] or nil
end

-- How often each item spiked in a house over the month of daily history the updater
-- reads: itemID -> { units usually listed, spike days, the middle spike-day market value,
-- the highest, spike days with a day after them, those the next day did not spike }. A
-- spike is a day at three times the usual price or more, with at least a quarter of the
-- usual units listed. Only for what spiked at least once. Prices from an updater older than
-- the last two fields leave them nil.
function Market:HouseSpikes(key)
	local house = self:House(key)
	if house and not spikes[key] then
		local read = {}
		for entry in (house.spikes or ""):gmatch("[^;]+") do
			local fields = {}
			for number in entry:gmatch("%d+") do
				fields[#fields + 1] = tonumber(number)
			end
			if #fields >= 5 then
				read[fields[1]] = { unpack(fields, 2) }
			end
		end
		spikes[key] = read
	end
	return house and spikes[key] or nil
end

-- What the hourly publishes the updater read this month say a spike reached, for what got
-- to three times its usual price: itemID -> { the dearest the cheapest unit was, the
-- dearest it was while units left by the next publish (bought, mostly; nil if none did) }.
-- The daily history averages a spike of an hour away; these do not.
function Market:HouseCeilings(key)
	local house = self:House(key)
	if house and not ceilings[key] then
		local read = {}
		for itemID, highest, paid in (house.ceilings or ""):gmatch("(%d+):(%d+):(%d+)") do
			read[tonumber(itemID)] = { tonumber(highest), tonumber(paid) > 0 and tonumber(paid) or nil }
		end
		ceilings[key] = read
	end
	return house and ceilings[key] or nil
end

-- An item's price week by week in a faction's house, oldest first: { start (the Monday, as
-- a time), median (the middle daily market value), low, high, listed (units on an average
-- day), days (with a price) }; a week without a price has only its start. nil for an
-- item without weeks.
function Market:Weeks(houseKey, itemID)
	local house = self:House(houseKey)
	if not house then
		return nil
	end
	if not weekTexts[houseKey] then
		local read = {}
		for item, first, weeks in (house.weeks or ""):gmatch("(%d+):(%d+):([^;]*)") do
			read[tonumber(item)] = { tonumber(first), weeks }
		end
		weekTexts[houseKey] = read
	end
	local text = weekTexts[houseKey][itemID]
	if not text then
		return nil
	end
	local weeks, day = {}, text[1]
	for week in (text[2] .. "|"):gmatch("([^|]*)|") do
		local median, low, high, listed, days = week:match("^([%d.]+),([%d.]+),([%d.]+),([%d.]+),(%d+)$")
		weeks[#weeks + 1] = {
			start = day * 86400, median = tonumber(median), low = tonumber(low), high = tonumber(high),
			listed = tonumber(listed), days = tonumber(days),
		}
		day = day + 7
	end
	return weeks
end

-- An item's market value in a house now, or nil when the house has none listed.
function Market:PriceIn(houseKey, key)
	local listings = houseKey and self:HouseListings(houseKey)
	local row = listings and listings[key]
	return row and row[1] or nil
end

-- What an item usually goes for in a house, and its trend, or nil.
function Market:UsualIn(houseKey, key)
	local usual = houseKey and self:HouseUsual(houseKey)
	local norm = usual and usual[key]
	if norm then
		return norm[1], norm[3]
	end
end

-- Makes a house the one recipes are costed in.
function Market:LoadHouse(key)
	wipe(turnovers)
	self.house = self:House(key)
	prices = self:HousePrices(key) or {}
	return self.house ~= nil
end

function Market:IsNeutral()
	return self.house ~= nil and self.house.faction == "neutral"
end

-- The share of a sale the house keeps: more at Blackwater.
function Market:CutIn(neutral)
	return neutral and CUT.neutral or CUT.faction
end

function Market:Cut()
	return self:CutIn(self:IsNeutral())
end

function Market:AuctionPrice(itemID)
	local price = prices[itemID]
	return price and (price[ns.db.options.basis] or price[1]) or nil
end

-- Postage for one attachment, as the account's own mail last cost; 30c until it has sent one.
local POSTAGE = 30
function Market:Postage()
	return ns.db.postage or POSTAGE
end

-- What mailing one unit costs, sent in full stacks: the postage of an attachment over the
-- item's stack size. The second value is true while the stack size is loading, which
-- counts as one meanwhile.
function Market:PostageEach(itemID)
	local stack = C_Item.GetItemMaxStackSizeByID(itemID)
	return self:Postage() / math.max(1, stack or 1), stack == nil
end

-- Deposit for listing `count` of an item at Blackwater or in a faction's house, or nil
-- while its vendor price is still loading.
function Market:DepositIn(itemID, count, neutral)
	local hours = ns.db.options.duration
	if hours == 0 then
		return 0
	end
	local vendorPays = ns.GetVendorSellPrice(itemID)
	if not vendorPays then
		return nil
	end
	local rate = DEPOSIT_RATE[neutral and "neutral" or "faction"][hours]
	return math.max(1, math.floor(vendorPays * count * rate))
end

function Market:Deposit(itemID, count)
	return self:DepositIn(itemID, count, self:IsNeutral())
end

------------------------------------------------------------------------
-- Costs and profit
------------------------------------------------------------------------
local MAX_CRAFT_DEPTH = 2
local CraftCost

-- What a unit usually goes for in the house prices are from, or now where that is not known.
local function UsualPrice(itemID)
	return Market:UsualIn(ns.ActiveHouseKey(), itemID) or Market:AuctionPrice(itemID)
end

-- Cheapest way to get one unit of a reagent: the auction house, a vendor, or crafting it
-- with the same profession. usual: at the auction house's usual prices, not today's.
-- Returns cost and where it comes from ("auction", "vendor", "craft"), or nil.
function Market:UnitCost(itemID, profession, depth, usual)
	local cost = usual and UsualPrice(itemID) or self:AuctionPrice(itemID)
	local source = cost and "auction" or nil
	local vendor = ns.GetVendorBuyPrice(itemID)
	if vendor and (not cost or vendor <= cost) then
		cost, source = vendor, "vendor"
	end
	if ns.db.options.craftReagents and depth < MAX_CRAFT_DEPTH then
		for _, recipe in ipairs(recipesByProduct[itemID] or {}) do
			if recipe.profession == profession then
				local crafted = CraftCost(recipe, depth + 1, usual)
				if crafted and (not cost or crafted / recipe.made < cost) then
					cost, source = crafted / recipe.made, "craft"
				end
			end
		end
	end
	return cost, source
end

-- Reagent cost of one craft, or nil when a reagent has no price.
function CraftCost(recipe, depth, usual)
	local total = 0
	for _, reagent in ipairs(recipe.reagents) do
		local unit = Market:UnitCost(reagent[1], recipe.profession, depth, usual)
		if not unit then
			return nil
		end
		total = total + unit * reagent[2]
	end
	return total
end

-- Reagent cost of one craft by the cheapest way to each reagent, or nil when one has no price.
-- usual: at the usual prices (see UnitCost).
function Market:CraftCost(recipe, usual)
	return CraftCost(recipe, 0, usual)
end

-- Every recipe of a profession, in the data's order.
function Market:ProfessionRecipes(profession)
	local found = {}
	for _, recipe in ipairs(recipes) do
		if recipe.profession == profession then
			found[#found + 1] = recipe
		end
	end
	return found
end

-- What one of an item costs to make, by the cheapest recipe for it that one of the
-- account's characters knows: { each = copper per unit, recipe, who = names }, or nil
-- when nobody knows one or a reagent has no price.
function Market:CraftOffer(itemID)
	local best
	for _, recipe in ipairs(recipesByProduct[itemID] or {}) do
		local who = ns.WhoKnows(recipe.spell)
		local cost = #who > 0 and CraftCost(recipe, 0)
		if cost and (not best or cost / recipe.made < best.each) then
			best = { each = cost / recipe.made, recipe = recipe, who = who }
		end
	end
	return best
end

-- Remembers which of the recipes this character's open profession window lists as learned.
function Market:NoteKnownRecipes()
	for _, recipe in ipairs(recipes) do
		if recipe.spell then
			local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipe.spell)
			if ok and info and info.learned then
				ns.NoteKnownRecipe(recipe.spell)
			end
		end
	end
end

-- Profit of one craft: the sale after the house's cut, minus the deposit and the reagents.
-- Units sold in a day for each unit listed now: above 1, the stock sells within a day.
local function Turnover(itemID)
	local price = prices[itemID]
	local listed, sold = price and price[4], price and price[5]
	return sold and listed and listed > 0 and sold / listed or nil
end

-- Where a sold/listed stands among the recipes of its profession: 0 for the lowest, 1
-- for the highest.
function Market:TurnoverPercentile(profession, turnover)
	if not turnover then
		return nil
	end
	local sorted = turnovers[profession]
	if not sorted then
		sorted = {}
		for _, recipe in ipairs(recipes) do
			if recipe.profession == profession then
				sorted[#sorted + 1] = Turnover(recipe.product)
			end
		end
		table.sort(sorted)
		turnovers[profession] = sorted
	end
	-- How many are lower: the first position not below this one.
	local low, high = 1, #sorted + 1
	while low < high do
		local middle = math.floor((low + high) / 2)
		if sorted[middle] < turnover then
			low = middle + 1
		else
			high = middle
		end
	end
	return #sorted > 1 and (low - 1) / (#sorted - 1) or 1
end

function Market:Evaluate(recipe)
	local price = prices[recipe.product]
	local cost = CraftCost(recipe, 0)
	local sell = self:AuctionPrice(recipe.product)
	local gross = sell and sell * recipe.made
	local cut = gross and gross * self:Cut()
	local deposit = self:Deposit(recipe.product, recipe.made)
	-- The deposit comes back when the auction sells: it costs only what does not sell.
	local profit = cost and gross and (gross - cut - cost) or nil
	local turnover = Turnover(recipe.product)
	return {
		recipe = recipe, name = recipe.name, skill = recipe.learnAt, station = recipe.station,
		cost = cost, sell = sell, gross = gross, cut = cut, deposit = deposit, profit = profit,
		margin = profit and cost > 0 and profit / cost or nil,
		sold = price and price[5], listed = price and price[4] or 0,
		turnover = turnover, turnoverPercentile = self:TurnoverPercentile(recipe.profession, turnover),
	}
end

-- Where a recipe item comes from, what the character's faction can use first.
function Market:Sources(itemID)
	local side, usable, others = ns.PlayerSide(), {}, {}
	for _, source in ipairs(sources[itemID] or {}) do
		local mine = not source.side or not side or source.side == side
		table.insert(mine and usable or others, source)
	end
	for _, source in ipairs(others) do
		usable[#usable + 1] = source
	end
	return usable
end

-- How a recipe is learned, for the Source filter: the kinds, in the order the menu lists them.
local SOURCE_KINDS = {
	{ "trainer", "Trainer" }, { "vendor", "Vendor" }, { "drop", "Drop" }, { "world", "World drop" },
	{ "quest", "Quest" }, { "object", "Chest" }, { "item", "Container" }, { "mail", "Mail" },
	{ "unknown", "Unknown" },
}

-- The Source filter's keys a recipe passes: "trainer", or the kind of each source of its
-- recipe items, and "rep:<faction id>:<standing>" for each reputation one needs. Sources
-- only the other faction can use are left out.
function Market:SourceKeys(recipe)
	if not recipe.taughtBy then
		return { trainer = true }
	end
	local side, keys = ns.PlayerSide(), {}
	for _, itemID in ipairs(recipe.taughtBy) do
		for _, source in ipairs(sources[itemID] or {}) do
			if not source.side or not side or source.side == side then
				keys[source.how] = true
				if source.rep then
					keys[("rep:%d:%d"):format(source.rep[1], source.rep[3])] = true
				end
			end
		end
	end
	if next(keys) == nil then
		keys.unknown = true
	end
	return keys
end

-- The Source filter's choices for a profession: { key, label, count } for what its recipes
-- have, the kinds first, then each reputation and standing, by faction and standing.
function Market:SourceChoices(profession)
	local counts, reps = {}, {}
	for _, recipe in ipairs(recipes) do
		if recipe.profession == profession then
			for key in pairs(self:SourceKeys(recipe)) do
				counts[key] = (counts[key] or 0) + 1
			end
			for _, itemID in ipairs(recipe.taughtBy or {}) do
				for _, source in ipairs(sources[itemID] or {}) do
					if source.rep then
						reps[("rep:%d:%d"):format(source.rep[1], source.rep[3])] = source.rep
					end
				end
			end
		end
	end
	local choices = {}
	for _, kind in ipairs(SOURCE_KINDS) do
		if counts[kind[1]] then
			choices[#choices + 1] = { key = kind[1], label = kind[2], count = counts[kind[1]] }
		end
	end
	local repChoices = {}
	for key, rep in pairs(reps) do
		if counts[key] then
			repChoices[#repChoices + 1] = { key = key, name = rep[2], standing = rep[3], count = counts[key],
				label = ("%s with %s"):format(_G["FACTION_STANDING_LABEL" .. rep[3]], rep[2]) }
		end
	end
	table.sort(repChoices, function(a, b)
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.standing < b.standing
	end)
	for _, choice in ipairs(repChoices) do
		choices[#choices + 1] = choice
	end
	return choices
end

-- The item that teaches a recipe and the cheapest price for it: the player's own, the
-- auction house, or a vendor. Returns nil for a recipe a trainer teaches; price is nil
-- when the item is not for sale anywhere we know of. sources says where it comes from.
function Market:RecipeItem(recipe)
	if not recipe.taughtBy then
		return nil
	end
	local best = { item = recipe.taughtBy[1] }
	for _, itemID in ipairs(recipe.taughtBy) do
		local price, source = self:UnitCost(itemID, nil, MAX_CRAFT_DEPTH)
		if price and (not best.price or price < best.price) then
			local listing = prices[itemID]
			best = { item = itemID, price = price, source = source, listed = listing and listing[4] or 0 }
		end
	end
	if not best.price then
		-- Of several recipe items without a price, name one we can say something about.
		for _, itemID in ipairs(recipe.taughtBy) do
			if sources[itemID] then
				best.item = itemID
				break
			end
		end
	end
	best.sources = self:Sources(best.item)
	return best
end

-- Evaluated recipes of a profession that pass the filter.
-- filter: category (nil for all), search (lower case, may be ""), maxSkill (nil for no
-- limit on the skill needed to learn the recipe), plus the saved options, the profession's
-- Source filter among them.
function Market:List(profession, filter)
	local options = ns.db.options
	local source = options.recipeSource[profession]
	local up = ns.History:Up(ns.ActiveHouseKey())
	local list = {}
	for _, recipe in ipairs(recipes) do
		if recipe.profession == profession
			and (not filter.category or recipe.category == filter.category)
			and (filter.search == "" or recipe.name:lower():find(filter.search, 1, true))
			and (not filter.maxSkill or (recipe.learnAt or 0) <= filter.maxSkill)
			and (not options.knownOnly or ns.IsRecipeKnown(recipe.spell))
			and (not source or self:SourceKeys(recipe)[source]) then
			local entry = self:Evaluate(recipe)
			entry.yours = up[recipe.product]
			if (entry.profit or not options.hideUnpriced)
				and (not options.sellsDaily or (entry.sold or 0) >= 1) then
				list[#list + 1] = entry
			end
		end
	end
	return list
end

-- Sort in place by a column; entries without a value go last either way.
function Market:Sort(list, key, descending)
	table.sort(list, function(a, b)
		local x, y = a[key], b[key]
		if x == nil or y == nil then
			if x == y then
				return a.name < b.name
			end
			return y == nil
		end
		if x == y then
			return a.name < b.name
		end
		if descending then
			return x > y
		end
		return x < y
	end)
end

-- One line per reagent of a recipe, for the breakdown.
function Market:Reagents(recipe)
	local lines = {}
	for index, reagent in ipairs(recipe.reagents) do
		local unit, source = self:UnitCost(reagent[1], recipe.profession, 0)
		lines[index] = {
			item = reagent[1], count = reagent[2], unit = unit, source = source,
			total = unit and unit * reagent[2] or nil,
		}
	end
	return lines
end
