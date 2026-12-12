-- Runs Tradewinds against the data files the updater wrote, under plain Lua 5.1.
-- Usage: lua tests/test_real_data.lua <addon dir> <data dir> [dump file]
-- With a dump file, writes "house<TAB>item<TAB>market<TAB>lowest<TAB>median" for every
-- price the addon parsed, to compare against the API's own answer.
local addonDir, dataDir, dumpPath = arg[1], arg[2], arg[3]
package.path = arg[0]:match("^(.*)/[^/]*$") .. "/?.lua;" .. package.path
local Stub = require("wow_stub")

-- The stub captures print(), which is the addon's chat output; reports go to stdout.
local function say(text)
	io.write(text, "\n")
end

local failures = 0
local function check(ok, label)
	if not ok then
		failures = failures + 1
		io.stderr:write("FAIL " .. label .. "\n")
	end
end

-- Every item sells to a vendor for 1s here; the deposit maths has its own fixture test.
Stub.sellPrice = setmetatable({}, { __index = function() return 100 end })

local ns = Stub.LoadAddon(addonDir, dataDir)
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Market, options = ns.Market, ns.db.options

check(Market.hasRecipes, "recipes loaded")
check(next(Tradewinds_Prices.houses) ~= nil, "at least one auction house in Prices.lua")

local dump = dumpPath and assert(io.open(dumpPath, "w"))
local houseCount = 0
for key, house in pairs(Tradewinds_Prices.houses) do
	houseCount = houseCount + 1
	check(Market:LoadHouse(key), key .. " loads")
	local parsed = 0
	for itemID in house.data:gmatch("(%d+):[^;]*") do
		parsed = parsed + 1
		local values = {}
		for basis = 1, 3 do
			options.basis = basis
			values[basis] = Market:AuctionPrice(tonumber(itemID))
		end
		check(values[1] ~= nil, key .. " item " .. itemID .. " has a market value")
		if dump then
			dump:write(("%s\t%s\t%s\t%s\t%s\n"):format(key, itemID, tostring(values[1]), tostring(values[2]), tostring(values[3])))
		end
	end
	options.basis = 1
	check(parsed == house.n, ("%s: parsed %d prices, file says %d"):format(key, parsed, house.n))

	local priced, total = 0, 0
	for profession in pairs(Market.professions) do
		options.hideUnpriced = false
		for _, entry in ipairs(Market:List(profession, { search = "" })) do
			total = total + 1
			if entry.profit then
				priced = priced + 1
				local expected = entry.gross - entry.cut - entry.cost -- the deposit comes back on a sale
				check(math.abs(entry.profit - expected) < 1e-6, key .. " " .. entry.name .. ": profit adds up")
				check(entry.cost > 0, key .. " " .. entry.name .. ": reagents cost something")
			end
		end
		options.hideUnpriced = true
	end
	say(("%-20s %5d prices, %4d of %4d recipes priced"):format(key, parsed, priced, total))
end
if dump then
	dump:close()
end

-- The house this character would see, the way the window lists it.
Market:LoadHouse(ns.ActiveHouseKey())
if Market.house then
	local list = Market:List("alchemy", { search = "" })
	Market:Sort(list, "profit", true)
	say(("\n%s, Alchemy, top profits (sale / reagents / deposit / profit / sold per day):"):format(ns.ActiveHouseLabel()))
	for index = 1, math.min(8, #list) do
		local e = list[index]
		say(("  %-34s %8.2fg %8.2fg %6.2fg %8.2fg %7.1f"):format(e.name, e.gross / 1e4, e.cost / 1e4,
			e.deposit / 1e4, e.profit / 1e4, e.sold or 0))
	end
	check(#list > 20, "alchemy has priced recipes in the character's house")
end

-- The comparison with Blackwater: everything one house has listed and the other has a
-- price for, losses included, adds up.
local function Rows(text)
	local count = 0
	for _ in (text or ""):gmatch("[^;]+") do
		count = count + 1
	end
	return count
end
local function Size(read)
	local count = 0
	for _ in pairs(read) do
		count = count + 1
	end
	return count
end
local homeKey, awayKey = ns.Transfer:Houses()
if Market:House(homeKey) and Market:House(awayKey) then
	for _, key in ipairs({ homeKey, awayKey }) do
		local house = Market:House(key)
		check(Size(Market:HouseListings(key)) == house.n + Rows(house.variants), key .. ": every variant is read")
		check(Size(Market:HousePast(key)) == Rows(house.past), key .. ": every price of the past is read")
	end
	local home, away = Market:HouseListings(homeKey), Market:HouseListings(awayKey)
	local compared = ns.Transfer:List({ direction = "any", profitable = false, sellsDaily = false, unlisted = true, search = "" })
	local profitable, both, variants, past = 0, 0, 0, 0
	for _, entry in ipairs(compared) do
		local bought = entry.buy == "home" and home or away
		check(bought[entry.key] ~= nil, entry.name .. ": listed in the house it is to be bought in")
		check((entry.homePast == nil) == (home[entry.key] ~= nil), entry.name .. ": a price of the past only where home has none")
		check((entry.awayPast == nil) == (away[entry.key] ~= nil), entry.name .. ": a price of the past only where Blackwater has none")
		check(entry.home > 0 and entry.away > 0, entry.name .. ": both prices are positive")
		if entry.profit > 0 then
			local listed = entry.buy == "home" and entry.homeListed or entry.awayListed
			check(entry.cheap >= 1 and entry.cheap <= entry.cheapMost and entry.cheapMost <= listed,
				entry.name .. ": at least one unit is cheap enough, and no more than are listed")
			check(entry.units <= entry.cheap and entry.unitsMost <= entry.cheapMost, entry.name .. ": sales only ever count fewer")
			check(entry.total == entry.units * entry.profit, entry.name .. ": the total is the units counted times the profit")
		else
			check(entry.total == nil, entry.name .. ": a loss has no total")
		end
		check(not entry.name:match("^Item %d+"), "compared item " .. entry.key .. " has a name")
		check(entry.link == nil or entry.name ~= Market:ItemName(entry.item), "variant " .. entry.key .. " has its suffix in the name")
		profitable = profitable + (entry.profit > 0 and 1 or 0)
		both = both + ((entry.homePast or entry.awayPast) and 0 or 1)
		past = past + ((entry.homePast or entry.awayPast) and 1 or 0)
		variants = variants + (entry.link and 1 or 0)
	end
	check(both > 100, "the two houses share items")
	local listedOnly = ns.Transfer:List({ direction = "any", profitable = false, sellsDaily = false, unlisted = false, search = "" })
	check(#listedOnly == both, "without prices of the past, what both houses have listed is left")
	say(("\n%s against Blackwater: %d compared, %d of them listed in both houses and %d in one; %d are random-suffix variants; %d with a profit one way or the other")
		:format(homeKey, #compared, both, past, variants, profitable))
	Market:Sort(compared, "total", true)
	say("Largest totals (buy in, profit a unit, units sure-possible, total, sold a day where sold):")
	for index = 1, math.min(8, #compared) do
		local entry = compared[index]
		say(("  %-34s %-5s %8.2fs  %3d-%-3d %8.2fs  %s"):format(entry.name:sub(1, 34), entry.buy, entry.profit / 100,
			entry.units, entry.unitsMost, entry.total / 100, tostring(entry.sold)))
	end
	ns.UI:OpenBlackwater()
	check(Stub.FindByTemplate("WowScrollBoxList", 2).provider ~= nil, "the Blackwater page fills its list")
else
	check(false, "no prices for both " .. homeKey .. " and " .. awayKey .. ": run the updater")
end

-- Holdings: a character holding three of everything its house lists is told what each is
-- worth, and for most of it how that compares with the usual price.
if homeKey and Market:House(homeKey) then
	local held, kinds = {}, 0
	for key in pairs(Market:HouseListings(homeKey)) do
		held[key] = 3
		kinds = kinds + 1
	end
	ns.db.holdings.characters["Test-Realm"] = { name = "Test", realm = "Realm", house = homeKey, bank = held, bankSeen = os.time() }
	local holdings = ns.Holdings:List({ aboveUsual = false, sellsDaily = false, bags = true, unpriced = false, search = "" })
	local withUsual, above, falling, rising = 0, 0, 0, 0
	for _, entry in ipairs(holdings) do
		check(entry.held == 3 and entry.value == entry.price * 3, entry.name .. ": value is units times price")
		if entry.usual then
			withUsual = withUsual + 1
			check(entry.usual > 0 and entry.usualDays >= 5 and entry.usualDays <= 14, entry.name .. ": usual price from 5 to 14 days")
			check(math.abs(entry.above - (entry.price - entry.usual) / entry.usual) < 1e-9, entry.name .. ": above usual adds up")
			above = above + (entry.above > 0 and 1 or 0)
			check(entry.trend == nil or (entry.trend > -100 and entry.trend == math.floor(entry.trend)),
				entry.name .. ": a trend is whole percent a week, and never all of the price")
			check(entry.trend ~= nil or entry.usualDays < 7, entry.name .. ": seven days make a trend, or the lack of one")
			falling = falling + ((entry.trend or 0) < 0 and 1 or 0)
			rising = rising + ((entry.trend or 0) > 0 and 1 or 0)
		else
			check(entry.above == nil and entry.trend == nil, entry.name .. ": no verdict without a usual price")
		end
	end
	check(#holdings == kinds, "everything listed that is held has a row")
	check(withUsual > #holdings / 2, "most of what the house lists has a usual price: has the updater fetched the history?")
	check(falling > 0 and rising > 0, "some prices are falling steadily and some rising: has the updater fetched the history?")
	say(("\n%s holdings: %d kinds held, %d with a usual price, %d of those above it; %d falling steadily, %d rising")
		:format(homeKey, #holdings, withUsual, above, falling, rising))
	ns.db.holdings.characters["Test-Realm"] = nil
	ns.UI:OpenHoldings()
	check(Stub.FindByTemplate("WowScrollBoxList", 3).provider ~= nil, "the Holdings page fills its list")
end

-- Speculation: every row adds up, and the page builds.
if homeKey and Market:House(homeKey) then
	local rows, counted = ns.Speculation:List({ cheaperThan = 0, notYet = false, wave = false, craftable = false, busy = false, search = "" })
	check(counted > 0, homeKey .. ": some cheap reagents have room to rise")
	for _, entry in ipairs(rows) do
		check(entry.room >= 2 and entry.buying >= 10, entry.name .. ": its best price is at least twice its usual, to 10 a day or more")
		local need, buying, pays = 0, 0, false
		for _, use in ipairs(entry.uses) do
			check(use.canPay >= entry.usual and use.sold >= 1, entry.name .. ": a use pays at its usual price, and its product sells")
			need = need + use.need
			if use.canPay >= entry.canPay then
				buying = buying + use.need
			end
			pays = pays or use.canPay == entry.canPay
		end
		check(pays and math.abs(need - entry.need) < 1e-6 and math.abs(buying - entry.buying) < 1e-6,
			entry.name .. ": its best price is what a use can pay, and need and buyers add up")
		-- No other price a use can pay earns more a day above the usual one.
		local upside = entry.buying * (entry.canPay - entry.usual)
		for _, use in ipairs(entry.uses) do
			local at = 0
			for _, other in ipairs(entry.uses) do
				if other.canPay >= use.canPay then at = at + other.need end
			end
			check(use.canPay < entry.usual * 2 or at < 10 or at * (use.canPay - entry.usual) <= upside + 1e-3,
				entry.name .. ": no better price than " .. ns.Widgets.Money(entry.canPay))
		end
		check(entry.waveTop == nil or entry.multiple < 1.5, entry.name .. ": a wave reagent has not spiked yet")
		check((entry.peakTimes == nil) == (entry.spike == nil and entry.paid == nil)
			and (entry.peakTimes == nil or entry.peakTimes == math.max(entry.spike or 0, entry.paid or 0) / entry.usual),
			entry.name .. ": its peak is the middle spike day or the dearest hourly sale over its usual price")
		check(not ns.GetVendorBuyPrice(entry.item), entry.name .. ": nothing a vendor sells")
	end
	local big = ns.Speculation:List({ cheaperThan = 1000, notYet = false, wave = false, craftable = false, busy = true, search = "" })
	Market:Sort(big, "peakTimes", true)
	say(("\n%s speculation: %d cheap reagents with room to rise, %d under 10s with big volume"):format(homeKey, counted, #big))
	for index = 1, math.min(10, #big) do
		local entry = big[index]
		say(("  %-26s usual %7.2fs now %5.1fx peak %5.1fx on %2d days room %5.1fx need %6d/day supply %4.1fd held %d"):format(
			entry.name:sub(1, 26), entry.usual / 100, entry.multiple or 0, entry.peakTimes or 0, entry.spikeDays or 0,
			entry.room, entry.need, entry.supply or 0, entry.held or 0))
	end
	ns.UI:OpenSpeculation()
	check(Stub.FindByTemplate("WowScrollBoxList", 5).provider ~= nil, "the Speculation page fills its list") -- after Holdings and its weekly pane
end

-- Where recipe items come from: draw the breakdown and the tooltip of every recipe, so
-- every source in the file is put into words, and count what the file knows.
local KNOWN_HOW = { vendor = true, quest = true, object = true, item = true, mail = true, drop = true, world = true }
local taughtByItem, withSource, sourceCount = 0, 0, 0
for _, sources in pairs(Tradewinds_Sources.items) do
	for _, source in ipairs(sources) do
		sourceCount = sourceCount + 1
		check(KNOWN_HOW[source.how], "source kind " .. tostring(source.how))
		check(not source.rep or FACTION_STANDING_LABEL4 and _G["FACTION_STANDING_LABEL" .. source.rep[3]], "standing " .. tostring(source.rep and source.rep[3]))
	end
end
options.hideUnpriced = false
local taughtButton
for profession in pairs(Market.professions) do
	ns.UI:Open(profession) -- the breakdown shows a recipe of the profession on screen
	for _, entry in ipairs(Market:List(profession, { search = "" })) do
		local taught = Market:RecipeItem(entry.recipe)
		if taught then
			taughtByItem = taughtByItem + 1
			withSource = withSource + (#taught.sources > 0 and 1 or 0)
			ns.UI:Select(entry)
			if not taughtButton then
				for _, widget in ipairs(Stub.frames) do
					if rawget(widget, "sources") then taughtButton = widget end
				end
			end
			taughtButton.scripts.OnEnter(taughtButton)
			check(#taught.sources == 0 or Stub.tooltip[1] == "Where to get it", entry.name .. ": tooltip lists its sources")
		end
	end
end
options.hideUnpriced = true
check(withSource > 1000, "most recipe items have a source")
say(("\n%d sources in the file; %d of %d recipes taught by an item say where it comes from"):format(sourceCount, withSource, taughtByItem))

-- A sale's mail names the item and no more: a name leads to its item, or to none when
-- two items share it, never to another.
local named, shared = 0, 0
for itemID, item in pairs(Tradewinds_Recipes.items) do
	local found = ns.Market:ItemNamed(item[1])
	check(found == nil or found == itemID or Tradewinds_Recipes.items[found][1] == item[1], item[1] .. ": a name leads to an item of that name")
	named = named + (found == itemID and 1 or 0)
	shared = shared + (found == nil and 1 or 0)
end
check(named > shared, "most items have a name of their own")
say(("\nitem names: %d lead to their item, %d are shared"):format(named, shared))

-- The Advance page: the cheapest way from 1 to 300 in every crafting profession. Each step
-- follows the last, buys a recipe item once at most, and the plan takes well under a frame's
-- worth of time to find.
ns.Market:LoadHouse(ns.ActiveHouseKey())
say(("\n%s, cheapest way from 1 to 300 (cost, crafts, recipes to buy, points without a priced recipe):")
	:format(ns.ActiveHouseLabel()))
local professions = {}
for key in pairs(ns.Market.professions) do professions[#professions + 1] = key end
table.sort(professions)
for _, key in ipairs(professions) do
	local started = os.clock()
	local steps = ns.Advance:Plan(ns.Advance:Candidates(key, options.advance), 1, 300)
	local took = os.clock() - started
	local reached, bought, twice = 1, {}, false
	for _, step in ipairs(steps) do
		check(step.from == reached and step.to > step.from, key .. ": each step starts where the last ended")
		reached = step.to
		if step.candidate and step.learn > 0 then
			twice = twice or bought[step.candidate]
			bought[step.candidate] = true
		end
	end
	check(reached == 300, key .. ": the plan reaches 300")
	check(not twice, key .. ": no recipe item is bought twice")
	check(took < 0.2, key .. (": planned in %.3fs"):format(took))
	local totals = ns.Advance:Totals(steps)
	if totals.crafts > 0 then
		say(("  %-16s %9.2fg %6d crafts %3d recipes %3d missing  %d steps"):format(key, totals.cost / 1e4,
			math.ceil(totals.crafts), totals.recipes, totals.missing, #steps))
	end
end

say(("\n%d houses checked, %d failed checks"):format(houseCount, failures))
os.exit(failures == 0 and 0 or 1)
