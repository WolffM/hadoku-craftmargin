-- The Crafting tab's Advance page, under plain Lua 5.1: the cheapest way up a profession,
-- worked against hand-made numbers, then the page that shows it.
-- Usage: lua tests/test_advance.lua <addon dir> <fixture dir>
local addonDir, dataDir = arg[1], arg[2]
package.path = arg[0]:match("^(.*)/[^/]*$") .. "/?.lua;" .. package.path
local Stub = require("wow_stub")

local failures, checks = 0, 0
local function eq(actual, expected, label)
	checks = checks + 1
	local same = actual == expected
	if type(actual) == "number" and type(expected) == "number" then
		same = math.abs(actual - expected) < 1e-6
	end
	if not same then
		failures = failures + 1
		io.stderr:write(("FAIL %s: got %s, expected %s\n"):format(label, tostring(actual), tostring(expected)))
	end
end

-- Cooking, six recipes. Meat (700) 10c, Fruit (702) 5c, Fish (703) 8c, Water (705) 1c;
-- Spice (704) has no price.
--   Stew S: a Meat. Comes with the profession, at 1, though the trainer data says 10 as
--   AllTheThings does for such recipes; yellow at 10, grey at 20.
--   Roast R: a Fish. Learnt at 10, yellow at 30, grey at 40.
--   Pie P: a Fruit. Its recipe item (710) is 1s at auction and needs 15; yellow 25, grey 45.
--   Soup U: a Water. Learnt at 30, yellow at 32, grey at 34: cheap, in the middle of Pie's run.
--   Tea T: a Fruit, orange to 50, but on a cooldown: never in a plan.
--   Cake C: a Spice, no price: never in a plan.
-- The character's Cooking (185) is 1.
Stub.professions = { 185 }
local ns = Stub.LoadAddon(addonDir, dataDir, function(name)
	if name == "Recipes.lua" then
		Tradewinds_Recipes.professions.cooking = "Cooking"
		local recipes, items = Tradewinds_Recipes.recipes, Tradewinds_Recipes.items
		recipes[#recipes + 1] = { "Stew S", "cooking", 720, 1, { { 700, 1 } }, 9101, nil, 10, 20, nil }
		recipes[#recipes + 1] = { "Roast R", "cooking", 721, 1, { { 703, 1 } }, 9102, nil, 30, 40, nil }
		recipes[#recipes + 1] = { "Pie P", "cooking", 722, 1, { { 702, 1 } }, 9103, 15, 25, 45, { 710 } }
		recipes[#recipes + 1] = { "Tea T", "cooking", 723, 1, { { 702, 1 } }, 9104, nil, 50, 60, nil }
		recipes[#recipes + 1] = { "Cake C", "cooking", 724, 1, { { 704, 1 } }, 9105, nil, 10, 20, nil }
		recipes[#recipes + 1] = { "Soup U", "cooking", 725, 1, { { 705, 1 } }, 9106, nil, 32, 34, nil }
		items[700] = { "Meat", 1, 7, 8 }
		items[702] = { "Fruit", 1, 7, 8 }
		items[703] = { "Fish", 1, 7, 8 }
		items[704] = { "Spice", 1, 7, 8 }
		items[705] = { "Water", 1, 7, 8 }
		items[710] = { "Recipe: Pie P", 1, 9, 5 }
		items[720] = { "Stew S", 1, 0, 5 }
		items[721] = { "Roast R", 1, 0, 5 }
		items[722] = { "Pie P", 1, 0, 5 }
	elseif name == "Sources.lua" then
		Tradewinds_Sources.learnAt = Tradewinds_Sources.learnAt or {}
		Tradewinds_Sources.learnAt[9101], Tradewinds_Sources.learnAt[9102], Tradewinds_Sources.learnAt[9104] = 10, 10, 1
		Tradewinds_Sources.starters = { [9101] = 1 }
		Tradewinds_Sources.learnAt[9105], Tradewinds_Sources.learnAt[9106] = 1, 30
		Tradewinds_Sources.cooldowns = Tradewinds_Sources.cooldowns or {}
		Tradewinds_Sources.cooldowns[9104] = 86400
	end
end)
local house = Tradewinds_Prices.houses["us-rppvp-alliance"]
house.data = house.data .. ";700:10:10:10:500:100;702:5:5:5:500:100;703:8:8:8:500:100;705:1:1:1:500:100;710:100:100:100:2:0.1"
	.. ";720:30:30:30:20:5;722:12:12:12:20:5"
-- Usually Meat goes for 10c, as now, and Fruit for 4c, a fifth below now; Fish and Water
-- have no usual price, so they count at today's.
house.usual = "700:10:14:0;702:4:14:0"
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Advance, options = ns.Advance, ns.db.options

-- The chance of a point ------------------------------------------------------------------
local roast = ns.Market:RecipeOfSpell(9102)
eq(Advance.Chance(roast, 9), 0, "not learnt yet below 10")
eq(Advance.Chance(roast, 29), 1, "orange below yellow")
eq(Advance.Chance(roast, 30), 1, "yellow at 30: (40 - 30) / (40 - 30)")
eq(Advance.Chance(roast, 35), 0.5, "halfway from yellow to grey: (40 - 35) / 10")
eq(Advance.Chance(roast, 40), 0, "nothing from grey on")
local stew = ns.Market:RecipeOfSpell(9101)
eq(stew.learnAt .. " " .. tostring(stew.starter), "1 true", "a recipe that comes with the profession is there from 1")

-- The plan --------------------------------------------------------------------------------
local function Plan(from, to)
	return Advance:Plan(Advance:Candidates("cooking", options.advance), from, to)
end
local function Steps(steps)
	local parts = {}
	for index, step in ipairs(steps) do
		parts[index] = ("%d-%d %s"):format(step.from, step.to, step.candidate and step.candidate.recipe.name or "none")
	end
	return table.concat(parts, ", ")
end

-- A point costs a craft's reagents over its chance. Stew 10c a point to 19 (chance 1 at 10),
-- then 100 / (20 - k); Roast 8c a point from 10 to 29, then 80 / (40 - k); Pie 5c a point
-- from 15 to 24, then 100 / (45 - k), and 1s to learn; Soup 1c a point at 30-32, 2c at 33.
-- 1-9: Stew alone. From 10 Roast's 8 beats Stew's 10. From 15 Pie's 5 beats Roast's 8,
--   and stays below it at every point to 39 (100 / (45 - k) < 80 / (40 - k) from 20 on):
--   its 1s buys a saving of 3c a point on 15 points and more after. At 30-33 Soup's 5c in
--   all beats Pie's 100/15 + 100/14 + 100/13 + 100/12 = 29.835c. 40-44 only Pie gives a
--   point; 45-49 nothing does.
-- Counting the recipe each time Pie begins a step, Pie on through 30-33 (24.835c dearer) beats
-- buying it twice (1s); with Pie bought, the search runs again and takes Soup between.
local steps = Plan(1, 50)
eq(Steps(steps), "1-10 Stew S, 10-15 Roast R, 15-30 Pie P, 30-34 Soup U, 34-45 Pie P, 45-50 none",
	"Stew, Roast, Pie, Soup, Pie again, then a gap")
-- Stew 1-10: 9 points at chance 1, 9 crafts, 90c. Roast 10-15: 5 crafts, 40c.
-- Pie 15-30: 10 crafts at chance 1 (15-24), then 20 / (45 - k) for 25-29: 20 x (1/20 + 1/19 +
--   1/18 + 1/17 + 1/16) = 5.590214; 15.590214 crafts, x 5c + 100c = 177.951070.
-- Soup 30-34: chance 1 at 30-32, (34 - 33) / 2 at 33: 5 crafts, 5c.
-- Pie 34-45: 20 x (1/11 + ... + 1/1) = 20 x 3.019877345 = 60.397547 crafts x 5c, nothing to learn.
local pieFirst = 10 + 20 * (1 / 20 + 1 / 19 + 1 / 18 + 1 / 17 + 1 / 16)
local pieAgain = 20 * 3.0198773448773446
eq(steps[1].crafts .. " " .. steps[1].cost, "9 90", "Stew: 9 crafts, 90c")
eq(steps[2].crafts .. " " .. steps[2].cost, "5 40", "Roast: 5 crafts, 40c")
eq(steps[3].crafts, pieFirst, "Pie: crafts expected")
eq(steps[3].cost .. " " .. steps[3].learn, 5 * pieFirst + 100 .. " 100", "Pie: crafts times 5c, and the recipe")
eq(steps[4].crafts .. " " .. steps[4].cost, "5 5", "Soup: 5 crafts, 5c")
eq(steps[5].cost .. " " .. steps[5].learn, 5 * pieAgain .. " 0", "Pie again: the recipe is not bought twice")
local totals = Advance:Totals(steps)
eq(totals.cost, 90 + 40 + 5 * pieFirst + 100 + 5 + 5 * pieAgain, "the whole plan's cost: 614.938802")
eq(totals.recipes .. " " .. totals.missing, "1 5", "one recipe to buy, five points without a recipe")
-- Reagents now: 90 + 40 + 5 x 15.590214 + 5 + 5 x 60.397547 = 514.938802; at usual prices
-- Pie's Fruit is 4c: 90 + 40 + 4 x 15.590214 + 5 + 4 x 60.397547 = 438.951044.
eq(totals.vsUsual, (90 + 40 + 5 * pieFirst + 5 + 5 * pieAgain) / (90 + 40 + 4 * pieFirst + 5 + 4 * pieAgain) - 1,
	"the plan's reagents against their usual prices: 17% dearer")

-- Without buying recipe items, Roast takes 10-30 (20 crafts, 160c), Soup 30-34, Roast again
-- 34-40: 10 x (1/6 + 1/5 + 1/4 + 1/3 + 1/2 + 1) = 24.5 crafts x 8c = 196c.
options.advance.buyRecipes = false
steps = Plan(1, 50)
eq(Steps(steps), "1-10 Stew S, 10-30 Roast R, 30-34 Soup U, 34-40 Roast R, 40-50 none", "without Pie, Roast to its grey")
eq(steps[2].cost .. " " .. steps[4].cost, "160 196", "Roast: 20 crafts, then 24.5")
options.advance.buyRecipes = true

-- A recipe the character knows costs nothing to learn: the same steps, 1s less.
Stub.known[9103] = true
steps = Plan(1, 50)
eq(steps[3].cost, 5 * pieFirst, "Pie, known: no recipe to buy")
eq(Advance:Totals(steps).recipes, 0, "nothing to buy")
-- Only what the character knows: Pie alone, learnt at 15.
options.advance.learnedOnly = true
eq(Steps(Plan(1, 50)), "1-15 none, 15-45 Pie P, 45-50 none", "only what is known")
options.advance.learnedOnly = false
Stub.known[9103] = nil

-- Starting part way: from 30, Soup, then Pie: 100/11 + ... + 100/6 = 73.66c and its 1s, against
-- Roast's 80/6 + ... + 80/1 = 196c.
eq(Steps(Plan(30, 40)), "30-34 Soup U, 34-40 Pie P", "from 30 to 40")

-- What to buy: the reagents for each step's crafts rounded up, and the recipe item once.
-- Stew 9 Meat, Roast 5 Fish, Pie 16 + 61 Fruit and its recipe, Soup 5 Water.
local wanted = Advance:Shopping(Plan(1, 50))
local parts = {}
for index, want in ipairs(wanted) do parts[index] = want[1] .. " x" .. want[2] end
eq(table.concat(parts, ", "), "Meat x9, Fish x5, Recipe: Pie P x1, Fruit x77, Water x5", "the shopping for the whole plan")

-- Using what the account holds -------------------------------------------------------------
-- Kythe holds 40 Spice, which nobody lists and a vendor pays 1c for, and 20 Fruit, 5c now:
-- 4.75c after the 5% cut. Each counts at what selling it would net.
Stub.sellPrice[704] = 1
ns.db.holdings.characters["Player-91-0000000A"] = { name = "Kythe", house = "us-rppvp-alliance",
	bags = { [704] = 40, [702] = 20 }, bank = {} }
local held = Advance:Held("cooking")
eq(held[704].units .. " " .. held[704].sell .. " " .. tostring(held[704].buy), "40 1 nil", "Spice: held, a vendor's 1c, not for sale")
eq(held[702].units .. " " .. held[702].sell .. " " .. held[702].buy, "20 4.75 5", "Fruit: held, 4.75c sold, 5c bought")
-- Cake, a Spice a craft at 1c, now beats Stew's 10c: 1c a point to 9, then 10 / (20 - k), below
-- Pie's 4.75c up to 17 (10 / 3); at 18 Pie's is less. Cake 1-18: 9 + 10 x (1/10 + ... + 1/3)
-- = 23.289683 crafts, within the 40 Spice. Pie then wants 12.590214 + 60.397547 = 72.987761
-- Fruit, 20 held at 4.75c and 52.987761 bought at 5c: 4.931495c a Fruit on average, which
-- leaves the steps as they were.
-- Then the steps split where the Fruit held runs out. Pie 18-30 takes 12.590214 of the 20;
-- Pie again 20 / (45 - k) a point from 34: 1.818182, 2, 2.222222 leave 1.369382, short of the
-- 2.5 that 37 takes. So 34-37 is on the Fruit held, 37-45 bought (with the last 1.37 held).
steps = Advance:Way("cooking", 1, 50, options.advance, held)
eq(Steps(steps), "1-18 Cake C, 18-30 Pie P, 30-34 Soup U, 34-37 Pie P, 37-45 Pie P, 45-50 none",
	"Cake on the Spice held; Pie again split where the Fruit held runs out")
local cake = 9 + 10 * (1 / 10 + 1 / 9 + 1 / 8 + 1 / 7 + 1 / 6 + 1 / 5 + 1 / 4 + 1 / 3)
local pie18 = 7 + 20 * (1 / 20 + 1 / 19 + 1 / 18 + 1 / 17 + 1 / 16)
local pie34 = 20 / 11 + 20 / 10 + 20 / 9
local pie37 = 20 * 3.0198773448773446 - pie34
local last = 20 - pie18 - pie34
eq(steps[1].cost, cake, "Cake: 23.29 crafts at 1c")
eq(steps[2].cost, pie18 * 4.75 + 100, "Pie: all on Fruit held, at the 4.75c it would sell for, and the recipe")
eq(steps[4].crafts .. " " .. steps[4].cost, pie34 .. " " .. pie34 * 4.75, "Pie 34-37: on Fruit held")
eq(steps[5].cost, last * 4.75 + (pie37 - last) * 5, "Pie 37-45: the last 1.37 held, the rest bought at 5c")
-- What each step takes of the holdings, for its crafts rounded up: Cake 24 Spice, Pie 13
-- Fruit, Pie again the other 7.
eq(steps[1].held[704] .. " " .. steps[2].held[702] .. " " .. steps[4].held[702] .. " " .. tostring(next(steps[5].held)),
	"24 13 7 nil", "the held units, first steps first: 34-37 takes the last 7 whole")
eq(Advance:Totals(steps).held, 44, "44 of the account's mats")
wanted = Advance:Shopping(steps)
parts = {}
for index, want in ipairs(wanted) do parts[index] = want[1] .. " x" .. want[2] end
eq(table.concat(parts, ", "), "Recipe: Pie P x1, Water x5, Fruit x55", "shopping leaves out what is held: 55 Fruit for 37-45")
-- A held mat worth more sold than used stays: 40 Meat, 9.5c after the cut, make Stew 9.5c a
-- point, dearer than Roast's 8c from 10. Stew takes 9 of them, for 1-10, and no more.
ns.db.holdings.characters["Player-91-0000000A"].bags = { [700] = 40 }
steps = Advance:Way("cooking", 1, 15, options.advance, Advance:Held("cooking"))
eq(Steps(steps) .. " " .. steps[1].held[700] .. " " .. tostring(next(steps[2].held)), "1-10 Stew S, 10-15 Roast R 9 nil",
	"Meat that sells for more than it saves past 10 stays unused")
ns.db.holdings.characters["Player-91-0000000A"] = nil

-- Where the mats are: 5 Fruit in Kythe's bags, 15 in Tiptoe's bank, the 40 Spice in the
-- account bank. The plan takes the nearest first: Pie 18-30's 13 Fruit are Kythe's 5 and 8 of
-- Tiptoe's, Pie 34-37's 7 the rest of Tiptoe's.
ns.db.holdings.characters["Player-91-0000000A"] = { name = "Kythe", house = "us-rppvp-alliance", bags = { [702] = 5 }, bank = {} }
ns.db.holdings.characters["Player-91-0000000B"] = { name = "Tiptoe", house = "us-rppvp-alliance", bags = {}, bank = { [702] = 15 } }
ns.db.holdings.account = { items = { [704] = 40 } }
steps = Advance:Way("cooking", 1, 50, options.advance, Advance:Held("cooking"))
local mats = Advance:Gather(steps)
local lines = {}
for index, mat in ipairs(mats) do lines[index] = mat.units .. " " .. mat.item .. ": " .. Advance.WhereText(mat.where) end
eq(table.concat(lines, " / "), "24 704: account bank 24 / 20 702: your bags 5, Tiptoe's bank 15",
	"your mats, in the order the plan uses them, and where each is")
eq(Advance.WhereText(steps[2].where[702]) .. " / " .. Advance.WhereText(steps[4].where[702]),
	"your bags 5, Tiptoe's bank 8 / Tiptoe's bank 7", "each step's, nearest first")
-- Only this character's bags and bank: Kythe's 5 Fruit, not Tiptoe's nor the account bank's
-- Spice. Without Spice, the steps of the first plan; Pie's first 5 points (chance 1) on the 5 held.
held = Advance:Held("cooking", true)
eq(held[702].units .. " " .. tostring(held[704]), "5 nil", "only Kythe's own")
steps = Advance:Way("cooking", 1, 50, options.advance, held)
mats = Advance:Gather(steps, true)
eq(Steps(steps) .. " / " .. #mats .. " " .. mats[1].units .. " " .. Advance.WhereText(mats[1].where),
	"1-10 Stew S, 10-15 Roast R, 15-20 Pie P, 20-30 Pie P, 30-34 Soup U, 34-45 Pie P, 45-50 none / 1 5 your bags 5",
	"Pie 15-20 on Kythe's 5 Fruit, then bought")
ns.db.holdings.characters["Player-91-0000000A"], ns.db.holdings.characters["Player-91-0000000B"] = nil, nil
ns.db.holdings.account = nil

-- The page (the game makes "|4recipe:recipes;" one or the other; the stub leaves it be) -------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("cooking")
SlashCmdList.TRADEWINDS("advance")
eq(ns.char.tab .. " " .. TradewindsFrame.selectedTab, "10 3", "/tw advance opens Advance, under the Crafting tab")
local modes = Stub.FindByTemplate("TabSystemTemplate", 1)
eq(table.concat(modes.tabLabels, " ") .. " " .. modes.selectedTabID .. " " .. tostring(modes.shown),
	"Profit Advance 2 true", "at its top, Profit and Advance, on Advance")
local box
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" then box = frame end
end
local function Row(index)
	local cells = {}
	for i, cell in ipairs(box.rows[index].cells) do cells[i] = cell.text end
	return table.concat(cells, " | ")
end
eq(#box.provider.list, 6, "from the character's skill, 1, to 300: Stew, Roast, Pie, Soup, Pie, then nothing")
-- Pie 15-30: chance 1 at 15, (45 - 29) / 20 at 29; 177.95c; 90 + 40 + 177.95 = 307.95c so far.
-- Fruit now 5c, usually 4c: +25%.
eq(Row(3), "15-30 | Pie P | 100%-80% | 16 | 5c | +25% | |cff808080-|r | 1s | 1.8s | 3.1s | 12c | AH | |cff808080-|r",
	"a row: skill, recipe, chance, crafts, each, vs usual, yours, learn, cost, total, sells for, from, station")
eq(box.rows[1].cells[12].text, "Starter", "Stew comes with the profession")
-- The item's icon stands at the name column, after Skill (56 wide), not over Skill.
eq(box.rows[1].Icon.points[1][4], 56 + 4, "the icon sits by the recipe's name")
eq(box.rows[5].cells[1].text .. " " .. box.rows[5].cells[8].text, "34-45 |cff808080-|r", "Pie again: nothing to learn")
local status
for _, frame in ipairs(Stub.frames) do
	if frame.kind == "FontString" and frame.text and frame.text:find("Cooking 1-300", 1, true) then status = frame.text end
end
eq(status ~= nil and status:find("Cooking 1-300: 0g 6s 15c, about 95 crafts, reagents +17% vs usual, 1 |4recipe:recipes; to buy", 1, true) ~= nil, true,
	"the status line: what the whole way costs")
eq(status ~= nil and status:find("255 |4point:points; without a priced recipe", 1, true) ~= nil, true,
	"and how much of it no recipe gives")

box.rows[3].scripts.OnEnter(box.rows[3])
local tip = table.concat(Stub.tooltip, " / ")
eq(tip:find("Skill 15 to 30: about 16 crafts", 1, true) ~= nil, true, "the tooltip: the step")
eq(tip:find("16 x Fruit: 0g 0s 5c each", 1, true) ~= nil, true, "its reagents for every craft")
eq(tip:find("Reagents of a craft: 0g 0s 5c now, usually 0g 0s 4c", 1, true) ~= nil, true, "against their usual price")
eq(tip:find("Recipe: Recipe: Pie P, 0g 1s 0c", 1, true) ~= nil, true, "and the recipe to buy")
box.rows[5].scripts.OnEnter(box.rows[5])
tip = table.concat(Stub.tooltip, " / ")
eq(tip:find("Recipe: Recipe: Pie P, bought for an earlier step", 1, true) ~= nil, true, "Pie again: bought before")

-- Right-click: the step's reagents and recipe.
box.rows[3].scripts.OnClick(box.rows[3], "RightButton")
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r Tradewinds shopping list: Recipe: Pie P x1, Fruit x16",
	"right-click shops for the step")

-- Profit, at the top, goes back to the recipe list, under the same tab; the tab remembers.
modes:SetTab(1, true)
eq(ns.char.tab .. " " .. TradewindsFrame.selectedTab .. " " .. modes.selectedTabID, "1 3 1", "Profit")
local tabs = {}
for _, frame in ipairs(Stub.frames) do
	if frame.template == "PanelTabButtonTemplate" then tabs[frame:GetID()] = frame end
end
modes:SetTab(2, true)
tabs[1].scripts.OnClick(tabs[1])
eq(tostring(modes.shown), "false", "another tab hides Profit and Advance")
tabs[3].scripts.OnClick(tabs[3])
eq(ns.char.tab .. " " .. modes.selectedTabID .. " " .. tostring(modes.shown), "10 2 true", "and Crafting opens on Advance again")

-- Use holdings, beside To: the plan takes the account's mats, and the bottom line says how many.
ns.db.holdings.characters["Player-91-0000000A"] = { name = "Kythe", house = "us-rppvp-alliance",
	bags = { [704] = 40, [702] = 20 }, bank = {} }
local useHoldings = Stub.FindByLabel("UICheckButtonTemplate", "Use holdings")
useHoldings:SetChecked(true)
useHoldings.scripts.OnClick(useHoldings)
status = nil
for _, frame in ipairs(Stub.frames) do
	if frame.kind == "FontString" and frame.text and frame.text:find("Cooking 1-300", 1, true) then status = frame.text end
end
eq(tostring(options.advance.useHoldings) .. " " .. box.rows[1].cells[2].text .. " " .. tostring(status:find("44 of your mats", 1, true) ~= nil),
	"true Cake C true", "ticked, Cake comes first, on 44 of the account's mats")
eq(box.rows[1].cells[7].text .. " / " .. box.rows[4].cells[1].text .. " " .. box.rows[4].cells[7].text .. " / "
	.. box.rows[5].cells[1].text .. " " .. box.rows[5].cells[7].text, "24 / 34-37 7 / 37-45 |cff808080-|r",
	"Yours: Cake's 24 Spice; Pie again in two, on 7 Fruit held, then bought")
local yourMats
for _, frame in ipairs(Stub.frames) do
	if frame.template == "UIPanelButtonTemplate" and frame:GetText() == "Your mats" then yourMats = frame end
end
yourMats.scripts.OnEnter(yourMats)
eq(table.concat(Stub.tooltip, " / "):find("24 x Spice: your bags 24 / 20 x Fruit: your bags 20", 1, true) ~= nil, true,
	"Your mats, hovered: what of yours the plan uses, and where")
yourMats.scripts.OnClick(yourMats)
eq(Stub.printed[#Stub.printed], "  20 x Fruit: your bags 20", "clicked, the list in chat")
box.rows[2].scripts.OnEnter(box.rows[2])
eq(table.concat(Stub.tooltip, " / "):find("13 x Fruit: 0g 0s 5c each, 13 yours /    from your bags 13", 1, true) ~= nil, true,
	"a step's tooltip says where its mats are")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
