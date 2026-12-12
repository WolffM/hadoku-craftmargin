-- The Crafting tab's Advance page: the cheapest way to level a profession at today's
-- prices. A craft gives a point for sure while its recipe is orange; from yellow to grey
-- the chance falls evenly to nothing, the classic rule. Each point costs a craft's
-- reagents over that chance, and a recipe an item teaches costs the item once.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, ShortMoney, DASH = W.Money, W.ShortMoney, W.DASH

local Advance = {}
ns.Advance = Advance

local MAX_SKILL = 300
local STATUS_HEIGHT = 26
-- What a skill point no priced recipe gives costs the search, so it takes one only when
-- nothing else reaches past it.
local GAP = 1e12
-- A hundredth of a copper a craft: of two ways that cost the same, the one with fewer crafts.
local TIE = 0.01
-- A copper a step: of two ways within a copper, the one with fewer changes of recipe.
local STEP = 1
local NO_RECIPE = "No usable recipe"
local LEARN_LABEL = { auction = "AH", vendor = "Vendor", craft = "Crafted" }

------------------------------------------------------------------------
-- The plan
------------------------------------------------------------------------
-- Chance a craft of the recipe at this skill gives a point: 0 before it can be learned and
-- from grey on, 1 while orange, then falling evenly from yellow to grey.
function Advance.Chance(recipe, skill)
	if skill < recipe.learnAt or skill >= recipe.grey then
		return 0
	end
	if skill < recipe.yellow then
		return 1
	end
	return (recipe.grey - skill) / (recipe.grey - recipe.yellow)
end
local Chance = Advance.Chance

-- Whether this character knows a recipe: seen in its profession window, or crafted.
local function KnownHere(spell)
	return spell ~= nil and ((ns.db.known[UnitGUID("player")] or {})[spell] or ns.IsRecipeKnown(spell))
end

-- Reagents of one craft with some reagents at a price of their own (priced: item -> copper
-- a unit), the rest at the cheapest way to them; nil when one has no price.
local function CostWith(recipe, priced)
	local total = 0
	for _, reagent in ipairs(recipe.reagents) do
		local unit = priced[reagent[1]] or Market:UnitCost(reagent[1], recipe.profession, 0)
		if not unit then
			return nil
		end
		total = total + unit * reagent[2]
	end
	return total
end

local function UsesAny(recipe, priced)
	for _, reagent in ipairs(recipe.reagents) do
		if priced[reagent[1]] then
			return true
		end
	end
	return false
end

-- The recipes of a profession the plan may use: { recipe, each = reagents of one craft,
-- buy = the same all bought, learn = what learning it costs, known, taught = its recipe
-- item as Market:RecipeItem gives it, usual = reagents of one craft at their usual prices }.
-- priced, if given, sets the price of some reagents (the ones held). Left out: a recipe with
-- a cooldown, one without a price, one an item teaches that is not for sale (or, with
-- buyRecipes off, any of those), and with learnedOnly, any the character does not know. A
-- trainer's fee is not known, so it costs nothing here.
function Advance:Candidates(profession, options, priced)
	local found = {}
	for _, recipe in ipairs(Market:ProfessionRecipes(profession)) do
		if recipe.learnAt and recipe.yellow and recipe.grey and not recipe.cooldown then
			local buy = Market:CraftCost(recipe)
			local each = buy
			if priced and UsesAny(recipe, priced) then
				each = CostWith(recipe, priced)
			end
			local known = KnownHere(recipe.spell)
			local taught = each and not known and Market:RecipeItem(recipe)
			local usable = each and (known or not options.learnedOnly
				and (not taught or options.buyRecipes and taught.price ~= nil))
			if usable then
				found[#found + 1] = { recipe = recipe, each = each, buy = buy, known = known, taught = taught or nil,
					learn = taught and taught.price or 0, usual = Market:CraftCost(recipe, true) }
			end
		end
	end
	return found
end

-- What the account holds of a profession's reagents, in this character's house: item ->
-- { units, sell = what selling one nets (its auction price after the cut, else what a
-- vendor pays, else nothing), buy = what one costs to get, or nil }. ownOnly: only what this
-- character's bags and bank hold.
function Advance:Held(profession, ownOnly)
	local houseKey = ns.Holdings:House()
	local found = {}
	if not houseKey then
		return found
	end
	local reagents = {}
	for _, recipe in ipairs(Market:ProfessionRecipes(profession)) do
		for _, reagent in ipairs(recipe.reagents) do
			reagents[reagent[1]] = true
		end
	end
	local cut = Market:Cut()
	local all = ns.Holdings:Held(houseKey)
	if ownOnly then
		-- This character's bags and bank alone.
		local record = ns.db.holdings.characters[UnitGUID("player")] or {}
		all = {}
		for _, items in ipairs({ record.bags or {}, record.bank or {} }) do
			for key, units in pairs(items) do
				all[key] = (all[key] or 0) + units
			end
		end
	end
	for key, units in pairs(all) do
		if reagents[key] and units > 0 then
			local price = Market:AuctionPrice(key)
			local sell = price and price * (1 - cut) or ns.GetVendorSellPrice(key) or 0
			found[key] = { units = units, sell = sell, buy = Market:UnitCost(key, profession, 0) }
		end
	end
	return found
end

-- Units of each reagent the steps take, for the crafts expected.
local function Needs(steps)
	local need = {}
	for _, step in ipairs(steps) do
		if step.candidate then
			for _, reagent in ipairs(step.candidate.recipe.reagents) do
				need[reagent[1]] = (need[reagent[1]] or 0) + reagent[2] * step.crafts
			end
		end
	end
	return need
end

-- Splits the steps where the held mats stop covering them, so each part is all bought or
-- (for each reagent) all held: walking a step point by point, a part ends where a reagent
-- held runs out. Each part gets crafts, held (item -> whole units of the account's it uses,
-- first parts first, for its crafts rounded up), each (reagents of a craft: what is held at
-- its price in held, the rest at what buying it costs) and cost; the recipe item is bought
-- in the first part. A step without a candidate stays as it is.
local function Split(steps, held)
	local left, whole = {}, {}
	for item, mine in pairs(held) do
		left[item], whole[item] = mine.units, mine.units
	end
	local parts = {}
	for _, step in ipairs(steps) do
		local candidate = step.candidate
		if not candidate then
			parts[#parts + 1] = step
		else
			local recipe, part, learn = candidate.recipe, nil, step.learn
			for skill = step.from, step.to - 1 do
				local crafts = 1 / Chance(recipe, skill)
				local covered, used = {}, {}
				for _, reagent in ipairs(recipe.reagents) do
					local item, need = reagent[1], reagent[2] * crafts
					if (left[item] or 0) > 0 then
						covered[#covered + 1] = left[item] >= need - 1e-9 and item or nil
						used[item] = math.min(left[item], need)
						left[item] = left[item] - used[item]
					end
				end
				local key = table.concat(covered, ",")
				if not part or part.key ~= key then
					part = { from = skill, to = skill + 1, candidate = candidate, key = key, crafts = 0, used = {},
						learn = learn }
					learn = 0
					parts[#parts + 1] = part
				end
				part.to, part.crafts = skill + 1, part.crafts + crafts
				for item, units in pairs(used) do
					part.used[item] = (part.used[item] or 0) + units
				end
			end
		end
	end
	for _, part in ipairs(parts) do
		if part.candidate then
			local cost, rounded = 0, math.ceil(part.crafts - 1e-9)
			part.held = {}
			for _, reagent in ipairs(part.candidate.recipe.reagents) do
				local item, need = reagent[1], reagent[2] * part.crafts
				local mine, own = held[item], part.used[item] or 0
				local keep = mine and (mine.buy and math.min(mine.sell, mine.buy) or mine.sell)
				local buy = mine and mine.buy or Market:UnitCost(item, part.candidate.recipe.profession, 0) or keep
				cost = cost + own * (keep or 0) + (need - own) * buy
				if own > 0 and whole[item] > 0 then
					part.held[item] = math.min(whole[item], reagent[2] * rounded)
					whole[item] = whole[item] - part.held[item]
				end
			end
			part.each = cost / part.crafts
			part.cost = cost + part.learn
			part.key, part.used = nil, nil
		end
	end
	return parts
end

-- Crafts expected to take a recipe from one skill to another: one over the chance at each.
local function Crafts(recipe, from, to)
	local crafts = 0
	for skill = from, to - 1 do
		crafts = crafts + 1 / Chance(recipe, skill)
	end
	return crafts
end

-- The cheapest way from one skill to another as the search sees it: { from, to, candidate
-- (false where no priced recipe gives a point) } for each skill point, from the last back.
-- cost[s] is the least that reaches skill s. A candidate's steps end anywhere in its
-- window, so for each one the search keeps the best place to have started it: the least of
-- cost[s] less what its points cost up to s. Every skill point is looked at once per
-- candidate. A recipe in owned costs nothing more to learn.
local function Search(candidates, from, to, owned)
	local cost, start, via = { [from] = 0 }, {}, {}
	local sum, best, bestAt = {}, {}, {}
	for index in ipairs(candidates) do
		sum[index] = 0
	end
	for skill = from, to - 1 do
		local here = cost[skill]
		cost[skill + 1], start[skill + 1], via[skill + 1] = here + GAP, skill, false
		for index, candidate in ipairs(candidates) do
			local chance = Chance(candidate.recipe, skill)
			if chance > 0 then
				if not best[index] or here - sum[index] < best[index] then
					best[index], bestAt[index] = here - sum[index], skill
				end
				sum[index] = sum[index] + (candidate.each + TIE) / chance
				local learn = owned[candidate] and 0 or candidate.learn
				local total = best[index] + learn + STEP + sum[index]
				if total < cost[skill + 1] then
					cost[skill + 1], start[skill + 1], via[skill + 1] = total, bestAt[index], candidate
				end
			end
		end
	end
	return start, via
end

-- The steps the search found, in order: { from, to, candidate (nil where no priced recipe
-- gives a point), crafts expected, learn: the recipe item bought at this step, cost }. A
-- recipe used twice in a row is one step; one used again later is bought only the first time.
local function Steps(start, via, from, to)
	local steps = {}
	local skill = to
	while skill > from do
		local first, candidate = start[skill], via[skill] or nil
		local later = steps[1]
		if later and later.candidate == candidate then
			later.from = first
		else
			table.insert(steps, 1, { from = first, to = skill, candidate = candidate })
		end
		skill = first
	end
	local bought = {}
	for _, step in ipairs(steps) do
		local candidate = step.candidate
		if candidate then
			step.crafts = Crafts(candidate.recipe, step.from, step.to)
			step.learn = not bought[candidate] and candidate.learn or 0
			step.cost = step.crafts * candidate.each + step.learn
			bought[candidate] = true
		end
	end
	return steps
end

-- What some steps cost, the points no recipe gives first: those are worth any price.
local function Cost(steps)
	local missing, total = 0, 0
	for _, step in ipairs(steps) do
		if step.candidate then
			total = total + step.cost
		else
			missing = missing + step.to - step.from
		end
	end
	return missing * GAP + total
end

-- The cheapest way from one skill to another: the steps in order (see Steps). The search
-- counts a recipe's price each time a step begins with it; one used again after another is
-- bought once, so the search runs again with what the plan buys already owned, while that
-- finds a cheaper way.
function Advance:Plan(candidates, from, to)
	local owned = {}
	local function Find()
		local start, via = Search(candidates, from, to, owned)
		return Steps(start, via, from, to)
	end
	local steps = Find()
	for _ = 1, 4 do
		local more = false
		for _, step in ipairs(steps) do
			if step.candidate and step.candidate.learn > 0 and not owned[step.candidate] then
				owned[step.candidate], more = true, true
			end
		end
		if not more then
			break
		end
		local again = Find()
		if Cost(again) >= Cost(steps) then
			break
		end
		steps = again
	end
	return steps
end

-- Today's price against the usual one, as a share: 0.12 for 12% dearer.
local function VsUsual(now, usual)
	return now and usual and usual > 0 and now / usual - 1 or nil
end

-- The cheapest way from one skill to another (Plan's steps). With held (Advance:Held), the
-- account's own reagents count at what selling them would net: using one costs the sale
-- it forgoes, so a recipe takes it only where that beats selling it. Where the plan needs
-- more than is held, the rest is bought: the reagent then costs the average of the two, and
-- the search runs again until that settles. The steps are then split where the held mats
-- run out (Split): each part's held says what of it is the account's.
function Advance:Way(profession, from, to, options, held)
	local priced = {}
	for item, mine in pairs(held or {}) do
		priced[item] = mine.buy and math.min(mine.sell, mine.buy) or mine.sell
	end
	local steps
	for _ = 1, 4 do
		steps = self:Plan(self:Candidates(profession, options, held and priced), from, to)
		if not held then
			return steps
		end
		local need, settled = Needs(steps), true
		for item, mine in pairs(held) do
			local wanted, price = need[item] or 0, priced[item]
			if wanted > mine.units and mine.buy then
				price = (mine.units * math.min(mine.sell, mine.buy) + (wanted - mine.units) * mine.buy) / wanted
			elseif wanted <= mine.units then
				price = mine.buy and math.min(mine.sell, mine.buy) or mine.sell
			end
			if math.abs(price - priced[item]) > 0.01 then
				priced[item], settled = price, false
			end
		end
		if settled then
			break
		end
	end
	return Split(steps, held)
end

-- Rows for the page: each step with what the columns show, and a running total.
function Advance:Entries(steps)
	local entries, total = {}, 0
	for _, step in ipairs(steps) do
		local candidate = step.candidate
		local entry = { step = step, from = step.from, to = step.to }
		if candidate then
			local recipe = candidate.recipe
			total = total + step.cost
			local sell = Market:AuctionPrice(recipe.product)
			entry.recipe, entry.name, entry.station = recipe, recipe.name, recipe.station
			entry.crafts, entry.each, entry.cost, entry.total = step.crafts, step.each or candidate.each, step.cost, total
			entry.yours = 0
			for _, units in pairs(step.held or {}) do
				entry.yours = entry.yours + units
			end
			entry.yours = entry.yours > 0 and entry.yours or nil
			entry.learn = step.learn > 0 and step.learn or nil
			entry.learnFrom = candidate.known and "Known" or recipe.starter and "Starter"
				or candidate.taught and LEARN_LABEL[candidate.taught.source] or "Trainer"
			entry.vsUsual = VsUsual(candidate.buy, candidate.usual)
			entry.chance = Chance(recipe, step.to - 1)
			entry.firstChance = Chance(recipe, step.from)
			entry.sell = sell and sell * recipe.made
		else
			entry.name = NO_RECIPE
		end
		entries[#entries + 1] = entry
	end
	return entries
end

-- What the whole plan costs: copper, crafts, recipes to buy, the skill points no priced
-- recipe gives, and vsUsual: its reagents today against the same crafts at usual prices.
function Advance:Totals(steps)
	local totals = { cost = 0, crafts = 0, recipes = 0, missing = 0, held = 0 }
	local now, usual = 0, 0
	for _, step in ipairs(steps) do
		if step.candidate then
			local buy = step.candidate.buy or step.candidate.each
			now = now + step.crafts * buy
			usual = usual + step.crafts * (step.candidate.usual or buy)
			for _, units in pairs(step.held or {}) do
				totals.held = totals.held + units
			end
			totals.cost = totals.cost + step.cost
			totals.crafts = totals.crafts + step.crafts
			totals.recipes = totals.recipes + (step.learn > 0 and 1 or 0)
		else
			totals.missing = totals.missing + step.to - step.from
		end
	end
	totals.vsUsual = VsUsual(now, usual)
	return totals
end

-- Where the account's units of an item are, in the order to take them: this character's
-- bags, its bank, the account bank, then the other characters of its house, by name, bags
-- before bank. { { place, units }, ... }.
local function Places(itemID, ownOnly)
	local places, me, holdings = {}, UnitGUID("player"), ns.db.holdings
	local function Add(place, items)
		local units = items and items[itemID]
		if units and units > 0 then
			places[#places + 1] = { place, units }
		end
	end
	local mine = holdings.characters[me]
	if mine then
		Add("your bags", mine.bags)
		Add("your bank", mine.bank)
	end
	if ownOnly then
		return places
	end
	Add("account bank", holdings.account and holdings.account.items)
	local houseKey, others = ns.Holdings:House(), {}
	for id, character in pairs(holdings.characters) do
		if id ~= me and character.house == houseKey then
			others[#others + 1] = character
		end
	end
	table.sort(others, function(a, b)
		return a.name < b.name
	end)
	for _, character in ipairs(others) do
		Add(character.name .. "'s bags", character.bags)
		Add(character.name .. "'s bank", character.bank)
	end
	return places
end

-- "your bags 5, Tiptoe's bank 15".
function Advance.WhereText(where)
	local parts = {}
	for index, place in ipairs(where) do
		parts[index] = ("%s %d"):format(place[1], place[2])
	end
	return table.concat(parts, ", ")
end

-- Where to get the account's mats the steps use, the first steps' from the nearest places:
-- each step's where, item -> { { place, units }, ... }, and for the whole plan, in the order
-- first used, { { item, units, where }, ... }. ownOnly: this character's bags and bank alone.
function Advance:Gather(steps, ownOnly)
	local queues, mats = {}, {}
	local function Note(where, place, units)
		local last = where[#where]
		if last and last[1] == place then
			last[2] = last[2] + units
		else
			where[#where + 1] = { place, units }
		end
	end
	for _, step in ipairs(steps) do
		step.where = {}
		local items = {}
		for item in pairs(step.held or {}) do
			items[#items + 1] = item
		end
		table.sort(items)
		for _, item in ipairs(items) do
			if not queues[item] then
				queues[item] = Places(item, ownOnly)
				mats[#mats + 1] = { item = item, units = 0, where = {} }
				queues[item].mat = mats[#mats]
			end
			local left, mat = step.held[item], queues[item].mat
			step.where[item] = {}
			mat.units = mat.units + left
			for _, place in ipairs(queues[item]) do
				local take = math.min(place[2], left)
				if take > 0 then
					place[2], left = place[2] - take, left - take
					Note(step.where[item], place[1], take)
					Note(mat.where, place[1], take)
				end
			end
		end
	end
	return mats
end

-- What to buy for some steps: the reagents not from a vendor, for the crafts rounded up,
-- and the recipe items. { { name, count, item id }, ... } as W.Shop takes them.
function Advance:Shopping(steps)
	local counts, order = {}, {}
	local function Add(itemID, count)
		if not counts[itemID] then
			order[#order + 1] = itemID
		end
		counts[itemID] = (counts[itemID] or 0) + count
	end
	for _, step in ipairs(steps) do
		local candidate = step.candidate
		if candidate then
			if step.learn > 0 then
				Add(candidate.taught.item, 1)
			end
			local crafts = math.ceil(step.crafts - 1e-9)
			for _, reagent in ipairs(candidate.recipe.reagents) do
				local wanted = reagent[2] * crafts - (step.held and step.held[reagent[1]] or 0)
				if wanted > 0 and not ns.GetVendorBuyPrice(reagent[1]) then
					Add(reagent[1], wanted)
				end
			end
		end
	end
	local wanted = {}
	for _, itemID in ipairs(order) do
		wanted[#wanted + 1] = W.ShoppingItem(itemID, counts[itemID])
	end
	return wanted
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list, fromBox, toBox
local entries, steps, mats = {}, {}, {}
local profession -- the one the From box was filled for
local from -- the skill the plan starts at; nil for the character's own

-- 954 in all, the width of the Profit page's list.
local COLUMNS = {
	{ key = "from", label = "Skill", width = 56, tip = "From one skill to the next." },
	{ key = "name", label = "Recipe", width = 246, left = true },
	{ key = "chance", label = "Chance", width = 70,
		tip = "Chance of a point a craft: at the start, and at the last point." },
	{ key = "crafts", label = "Crafts", width = 46, tip = "Crafts expected." },
	{ key = "each", label = "Each", width = 56, tip = "Reagents of one craft." },
	{ key = "vsUsual", label = "vs usual", width = 56,
		tip = "Reagents now against their usual prices. Red: a dear time to level on this." },
	{ key = "yours", label = "Yours", width = 44,
		tip = "Your own mats this step uses (Use holdings). A step splits where they run out." },
	{ key = "learn", label = "Learn", width = 52, tip = "The recipe item, if it must be bought." },
	{ key = "cost", label = "Cost", width = 60, tip = "Crafts times reagents, plus the recipe." },
	{ key = "total", label = "Total", width = 64, tip = "Running total." },
	{ key = "sell", label = "Sells for", width = 58, tip = "Auction price of one craft." },
	{ key = "learnFrom", label = "From", width = 56,
		tip = "Known; Starter, which comes with the profession; Trainer (fee not counted); or where to buy the recipe item." },
	{ key = "station", label = "Station", width = 90, tip = "Where it's made, if anywhere." },
}

local function ChanceText(first, last)
	local function Text(chance)
		return ("%d%%"):format(math.floor(chance * 100 + 0.5))
	end
	if math.abs(first - last) < 0.005 then
		return Text(first)
	end
	return Text(first) .. "-" .. Text(last)
end

local function FillRow(cells, entry)
	cells[1]:SetText(("%d-%d"):format(entry.from, entry.to))
	if not entry.recipe then
		cells[2]:SetText(RED_FONT_COLOR:WrapTextInColorCode(entry.name))
		for index = 3, #cells do
			cells[index]:SetText(index == 3 and "" or DASH)
		end
		return
	end
	local recipe = entry.recipe
	local name = W.ColoredItemName(recipe.product, entry.name)
	cells[2]:SetText(recipe.made > 1 and name .. " x" .. recipe.made or name)
	cells[3]:SetText(ChanceText(entry.firstChance, entry.chance))
	cells[4]:SetText(FormatLargeNumber(math.ceil(entry.crafts - 1e-9)))
	cells[5]:SetText(ShortMoney(entry.each))
	cells[6]:SetText(W.SignedPercent(entry.vsUsual, true))
	cells[7]:SetText(entry.yours and GREEN_FONT_COLOR:WrapTextInColorCode(FormatLargeNumber(entry.yours)) or DASH)
	cells[8]:SetText(ShortMoney(entry.learn))
	cells[9]:SetText(ShortMoney(entry.cost))
	cells[10]:SetText(ShortMoney(entry.total))
	cells[11]:SetText(ShortMoney(entry.sell))
	cells[12]:SetText(entry.learnFrom)
	cells[13]:SetText(entry.station or DASH)
end

local function Line(text)
	GameTooltip_AddHighlightLine(GameTooltip, text, true)
end

local function ShowTooltip(row, entry)
	local step = entry.step
	if not entry.recipe then
		W.ShowTip(row, NO_RECIPE, ("Skill %d to %d: no recipe learnable here has a price for every reagent, or the"
			.. " recipes are not for sale."):format(step.from, step.to))
		return
	end
	local candidate, recipe = step.candidate, entry.recipe
	UI.ShowItemTooltip(row, recipe.product)
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	GameTooltip_AddNormalLine(GameTooltip, ("Skill %d to %d: about %s crafts"):format(step.from, step.to,
		FormatLargeNumber(math.ceil(step.crafts - 1e-9))))
	local crafts = math.ceil(step.crafts - 1e-9)
	for _, reagent in ipairs(Market:Reagents(recipe)) do
		local mine = step.held and step.held[reagent.item]
		Line(("%d x %s: %s each%s"):format(reagent.count * crafts, Market:ItemName(reagent.item),
			reagent.unit and Money(reagent.unit) or "no price", mine and (", %d yours"):format(mine) or ""))
		if mine and step.where and step.where[reagent.item] then
			GameTooltip_AddColoredLine(GameTooltip, "   from " .. Advance.WhereText(step.where[reagent.item]),
				GREEN_FONT_COLOR, true)
		end
	end
	if candidate.usual and candidate.buy then
		Line(("Reagents of a craft: %s now, usually %s"):format(Money(candidate.buy), Money(candidate.usual)))
	end
	if entry.yours then
		Line(("With yours at what they would sell for: %s a craft"):format(Money(entry.each)))
	end
	if candidate.known then
		Line("Recipe: known")
	elseif entry.recipe.starter then
		Line("Recipe: comes with the profession")
	elseif step.learn > 0 then
		Line(("Recipe: %s, %s"):format(Market:ItemName(candidate.taught.item), Money(step.learn)))
	elseif candidate.taught then
		Line(("Recipe: %s, bought for an earlier step"):format(Market:ItemName(candidate.taught.item)))
	else
		Line("Recipe: from a trainer, fee not counted")
	end
	GameTooltip:Show()
end

local function BuildOptionsMenu(_, root)
	local options = ns.db.options
	local function Checkbox(label, owner, key)
		root:CreateCheckbox(label, function()
			return owner[key]
		end, function()
			owner[key] = not owner[key]
			UI:Refresh(true)
		end)
	end
	root:CreateTitle("Recipes")
	Checkbox("Only recipes this character knows", options.advance, "learnedOnly")
	Checkbox("Buy recipe items", options.advance, "buyRecipes")
	Checkbox("Craft reagents when that is cheaper", options, "craftReagents")
	root:CreateDivider()
	root:CreateTitle("Use holdings")
	Checkbox("Only this character's bags and bank", options.advance, "holdingsOwnOnly")
	root:CreateDivider()
	list:AddColumnsMenu(root)
end

-- A box for a skill, with its label before it.
local function SkillBox(label, anchor, x, tip, onChange)
	local text = page:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	if type(anchor) == "number" then
		text:SetPoint("TOPLEFT", anchor, -37)
	else
		text:SetPoint("LEFT", anchor, "RIGHT", x, 0)
	end
	text:SetText(label)
	local box = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	box:SetSize(36, 20)
	box:SetPoint("LEFT", text, "RIGHT", 9, 0)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(3)
	box:HookScript("OnTextChanged", function(self)
		onChange(tonumber(self:GetText()))
	end)
	box:SetScript("OnEnter", function(self)
		W.ShowTip(self, label, tip)
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	return box
end

local function Build(frame)
	page = CreateFrame("Frame", nil, frame)
	page:SetAllPoints()

	fromBox = SkillBox("From", UI.CRAFT_CONTROLS_X, nil, "The skill to start at. Empty: this character's.", function(skill)
		if skill ~= from then
			from = skill
			UI:Refresh(true)
		end
	end)
	toBox = SkillBox("To", fromBox, 16, ("The skill to reach, up to %d."):format(MAX_SKILL), function(skill)
		local key = UI.Profession()
		if key and skill ~= ns.char.advanceTo[key] then
			ns.char.advanceTo[key] = skill
			UI:Refresh(true)
		end
	end)

	local useHoldings = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
	useHoldings:SetSize(24, 24)
	useHoldings:SetPoint("LEFT", toBox, "RIGHT", 12, 0)
	useHoldings.Text:SetText("Use holdings")
	useHoldings:SetChecked(ns.db.options.advance.useHoldings)
	useHoldings:SetScript("OnClick", function(self)
		local checked = self:GetChecked()
		ns.db.options.advance.useHoldings = checked
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		UI:Refresh(true)
	end)
	useHoldings:SetScript("OnEnter", function(self)
		W.ShowTip(self, "Use holdings", "Craft with your characters' mats where that beats selling them: each counts"
			.. " at what it would sell for. Shopping leaves out what you hold.")
	end)
	useHoldings:SetScript("OnLeave", GameTooltip_Hide)

	local options = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)

	local shopAll = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	shopAll:SetSize(80, 22)
	shopAll:SetPoint("RIGHT", options, "LEFT", -10, 0)
	shopAll:SetText("Shop all")
	shopAll:SetScript("OnClick", function()
		W.Shop(Advance:Shopping(steps))
	end)
	shopAll:SetScript("OnEnter", function(self)
		W.ShowTip(self, "Shop all", "Every reagent and recipe item of the plan, on the shopping list.")
	end)
	shopAll:SetScript("OnLeave", GameTooltip_Hide)

	-- The account's mats the plan uses, and where each is: hover, or click for chat.
	local yourMats = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	yourMats:SetSize(80, 22)
	yourMats:SetPoint("RIGHT", shopAll, "LEFT", -6, 0)
	yourMats:SetText("Your mats")
	local function MatLines()
		local lines = {}
		for index, mat in ipairs(mats) do
			lines[index] = ("%d x %s: %s"):format(mat.units, Market:ItemName(mat.item) or ("item " .. mat.item),
				Advance.WhereText(mat.where))
		end
		return lines
	end
	yourMats:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip_SetTitle(GameTooltip, "Your mats")
		local lines = MatLines()
		if #lines == 0 then
			GameTooltip_AddNormalLine(GameTooltip, ns.db.options.advance.useHoldings and "The plan uses none of yours."
				or "Tick Use holdings to craft with your own.", true)
		end
		for _, line in ipairs(lines) do
			GameTooltip_AddHighlightLine(GameTooltip, line, true)
		end
		if #lines > 0 then
			GameTooltip_AddInstructionLine(GameTooltip, "Click to put the list in chat.")
		end
		GameTooltip:Show()
	end)
	yourMats:SetScript("OnLeave", GameTooltip_Hide)
	yourMats:SetScript("OnClick", function()
		local lines = MatLines()
		ns.Print(#lines > 0 and "your mats for this plan:" or "this plan uses none of your mats.")
		for _, line in ipairs(lines) do
			print("  " .. line)
		end
	end)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT")
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	list = W.CreateList({
		parent = page, inset = inset, columns = COLUMNS, sortKey = "from",
		hidden = function()
			return ns.db.options.hiddenAdvanceColumns
		end,
		item = function(entry)
			return entry.recipe and entry.recipe.product
		end,
		fill = FillRow,
		tooltip = ShowTooltip,
		-- What the step needs bought.
		shop = function(entry)
			return Advance:Shopping({ entry.step })
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
	-- The plan in its order.
	list.descending = false
end

function Advance:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

-- The skill to start at: what was typed, else the character's own in the profession.
local function From(key)
	return from or math.max(1, ns.ProfessionSkill(key) or 1)
end

local function To(key)
	return math.min(MAX_SKILL, ns.char.advanceTo[key] or MAX_SKILL)
end

local function Message(key, start, target)
	if not Market.hasRecipes then
		return "No recipe data.\nRun tools/update_prices.py and restart."
	elseif not Market.house then
		return ("No prices for %s yet.\n/reload, wait two minutes, then /reload again."):format(ns.ActiveHouseLabel())
	elseif not key then
		return "Choose a profession."
	elseif start >= target then
		return ("Already at %d.\nRaise To."):format(target)
	end
end

local function UpdateStatus(key, start, target, totals)
	local house = Market.house
	local text = house and ("%s   |   %s"):format(ns.ActiveHouseLabel(), UI.PricesAge(house)) or ns.ActiveHouseLabel()
	if not totals then
		UI.SetStatus(text)
		return
	end
	local plan = ("%s %d-%d: %s, about %s crafts"):format(Market.professions[key] or key, start, target,
		Money(totals.cost), FormatLargeNumber(math.ceil(totals.crafts - 1e-9)))
	if totals.vsUsual then
		plan = plan .. (", reagents %s vs usual"):format(W.SignedPercent(totals.vsUsual, true))
	end
	if totals.recipes > 0 then
		plan = plan .. (", %d |4recipe:recipes; to buy"):format(totals.recipes)
	end
	if totals.held > 0 then
		plan = plan .. (", %s of your mats"):format(FormatLargeNumber(totals.held))
	end
	if totals.missing > 0 then
		plan = plan .. RED_FONT_COLOR:WrapTextInColorCode((", %d |4point:points; without a priced recipe")
			:format(totals.missing))
	end
	UI.SetStatus(("%s   |   %s"):format(plan, text))
end

function Advance:Refresh(resetScroll)
	local key = UI.Profession()
	if key ~= profession then
		-- Another profession starts from the character's skill in it.
		profession, from = key, nil
		fromBox:SetText("")
		local target = key and ns.char.advanceTo[key]
		toBox:SetText(target and tostring(target) or "")
	end
	local start, target = From(key), key and To(key) or MAX_SKILL
	local message = Message(key, start, target)
	steps, entries = {}, {}
	local totals
	if not message then
		local options = ns.db.options.advance
		steps = self:Way(key, start, target, options,
			options.useHoldings and self:Held(key, options.holdingsOwnOnly) or nil)
		mats = options.useHoldings and self:Gather(steps, options.holdingsOwnOnly) or {}
		entries = self:Entries(steps)
		totals = self:Totals(steps)
		Market:Sort(entries, list.sortKey, list.descending)
	end
	list:SetEntries(entries, resetScroll)
	UpdateStatus(key, start, target, totals)
	list:SetMessage(message)
end
