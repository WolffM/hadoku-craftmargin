-- Runs Tradewinds against tests/fixture under plain Lua 5.1.
-- Usage: lua tests/test_addon.lua <addon dir> <fixture dir>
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

-- What a vendor pays, for the deposit.
Stub.sellPrice = { [102] = 40, [104] = 100, [105] = 10, [103] = 20, [107] = 5, [108] = 300 }

local ns = Stub.LoadAddon(addonDir, dataDir)
Stub.Fire("ADDON_LOADED", "SomeOtherAddon")
eq(ns.db, nil, "another addon loading does not set up the database")
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")

local Market, options = ns.Market, ns.db.options
local function Entry(name, profession)
	for _, entry in ipairs(Market:List(profession or "alchemy", { search = "" })) do
		if entry.name == name then
			return entry
		end
	end
end

-- Which auction house ------------------------------------------------------
eq(ns.ActiveHouseKey(), "us-rppvp-alliance", "house from region, both rulesets and faction")
eq(type(ns.db.houses["us-rppvp-alliance"]), "number", "house is recorded for the updater")
eq(Market.house.house, 123, "prices of that house are loaded")

-- Profit --------------------------------------------------------------------
local potion = Entry("Potion P")
eq(potion.cost, 2 * 200 + 4, "reagents: herbs from the auction house, the vial from a vendor")
eq(potion.sell, 1000, "sale price is the market value")
eq(potion.cut, 50, "faction house keeps 5%")
eq(potion.deposit, 24, "24h deposit is 60% of the vendor price")
-- The deposit comes back on a sale: it is shown, never taken off.
eq(potion.profit, 1000 - 50 - 404, "profit is sale minus cut and reagents")
eq(potion.margin, 546 / 404, "margin is profit over reagent cost")
eq(potion.sold, 5.5, "sold per day")
eq(potion.listed, 10, "units listed")

local batch = Entry("Batch B")
eq(batch.gross, 500, "a craft that makes five sells five")
eq(batch.deposit, 30, "deposit covers all five")
eq(batch.profit, 500 - 25 - 200, "profit of a craft that makes five")

-- Reagents crafted with the same profession ----------------------------------
local elixir = Entry("Elixir E")
eq(elixir.cost, 2 * 100 + 4, "oil is cheaper crafted (one herb makes two) than bought")
local reagents = Market:Reagents(elixir.recipe)
eq(reagents[1].source, "craft", "the breakdown says the oil is crafted")
eq(reagents[2].source, "vendor", "the breakdown says the vial is from a vendor")
eq(reagents[2].unit, 4, "vendor price beats the auction house's 11")
eq(Entry("Cloth C", "tailoring").cost, 500, "another profession's recipe is not used to craft a reagent")

options.craftReagents = false
eq(Entry("Elixir E").cost, 2 * 500 + 4, "with crafting off the oil is bought")
options.craftReagents = true

-- Missing prices ----------------------------------------------------------------
eq(Entry("Mystery M"), nil, "a recipe with an unpriced reagent is hidden")
eq(Entry("Rare R"), nil, "a recipe whose product is not listed is hidden")
options.hideUnpriced = false
eq(Entry("Mystery M").cost, nil, "shown on request, without a cost")
eq(Entry("Mystery M").profit, nil, "and without a profit")
eq(Entry("Rare R").listed, 0, "an unlisted product shows zero listed")
options.hideUnpriced = true

-- Options ---------------------------------------------------------------------------
options.basis = 2
eq(Entry("Potion P").sell, 900, "lowest buyout as the sale price")
eq(Entry("Potion P").cost, 2 * 180 + 4, "and as the reagent price")
options.basis = 1

options.duration = 2
eq(Entry("Potion P").deposit, 2, "2h deposit is 5% of the vendor price")
options.duration = 8
eq(Entry("Potion P").deposit, 8, "8h deposit is 20%")
options.duration = 0
eq(Entry("Potion P").profit, 1000 - 50 - 404, "the deposit can be left out")
options.duration = 24

options.sellsDaily = true
eq(Entry("Potion P") ~= nil, true, "sells daily: 5.5 a day stays")
eq(Entry("Batch B"), nil, "sells daily: 0.4 a day goes")
options.sellsDaily = false

options.knownOnly = true
eq(Entry("Potion P"), nil, "known only: an unknown recipe goes")
Stub.known[9001] = true
eq(Entry("Potion P") ~= nil, true, "known only: a known recipe stays")
options.knownOnly = false

-- The player's own prices and merchants ------------------------------------------------
ns.db.overrides[100] = 50
eq(Entry("Potion P").cost, 2 * 50 + 4, "the player's own price wins")
ns.db.overrides[100] = nil

Stub.merchant = {
	{ id = 100, price = 500, stackCount = 5, numAvailable = -1, hasExtendedCost = false },
	{ id = 3371, price = 15, stackCount = 5, numAvailable = -1, hasExtendedCost = false },
	{ id = 103, price = 1, stackCount = 1, numAvailable = 3, hasExtendedCost = false },
	{ id = 999, price = 1, stackCount = 1, numAvailable = -1, hasExtendedCost = false },
}
Stub.Fire("MERCHANT_SHOW")
eq(ns.db.vendorBuy[100], 100, "a merchant's price is recorded per unit")
eq(ns.db.vendorBuy[3371], 3, "and replaces the built-in vendor price")
eq(ns.db.vendorBuy[103], nil, "limited-supply stock is ignored")
eq(ns.db.vendorBuy[999], nil, "items no recipe uses are ignored")
eq(Entry("Potion P").cost, 2 * 100 + 3, "merchant prices are used when cheaper")
ns.db.vendorBuy = {}

-- The item that teaches a recipe ---------------------------------------------------------
eq(Market:RecipeItem(Entry("Potion P").recipe), nil, "a trainer recipe has no recipe item")
local taught = Market:RecipeItem(Entry("Elixir E").recipe)
eq(taught.item, 555, "of two recipe items, the one for sale is shown")
eq(taught.price, 6000, "at its auction price")
eq(taught.source, "auction", "from the auction house")
eq(taught.listed, 2, "with the number listed")
Stub.merchant = { { id = 556, price = 3000, stackCount = 1, numAvailable = 1, hasExtendedCost = false } }
Stub.Fire("MERCHANT_SHOW")
eq(ns.db.vendorBuy[556], 3000, "a recipe in limited stock at a merchant is still recorded")
taught = Market:RecipeItem(Entry("Elixir E").recipe)
eq(taught.item .. taught.source, "556vendor", "and wins when it is cheaper than the auction house")
ns.db.vendorBuy = {}
options.auctionHouse = "neutral"
Market:LoadHouse(ns.ActiveHouseKey())
taught = Market:RecipeItem(elixir.recipe)
eq(taught.item, 556, "with no price anywhere the first recipe item is named")
eq(taught.price, nil, "without a price")
options.auctionHouse = "auto"
Market:LoadHouse(ns.ActiveHouseKey())

-- Blackwater -------------------------------------------------------------------------------
options.auctionHouse = "neutral"
ns.RememberActiveHouse()
eq(Market:LoadHouse(ns.ActiveHouseKey()), true, "the neutral house loads")
eq(type(ns.db.houses["us-rppvp-neutral"]), "number", "and is recorded for the updater")
potion = Entry("Potion P")
eq(potion.cut, 150, "Blackwater keeps 15%")
eq(potion.deposit, 120, "Blackwater's 24h deposit is 300% of the vendor price")
eq(potion.profit, 1000 - 150 - 404, "profit at Blackwater")
options.auctionHouse = "horde"
eq(Market:LoadHouse(ns.ActiveHouseKey()), false, "a house without data does not load")
eq(Entry("Potion P"), nil, "and prices nothing")
options.auctionHouse = "auto"
Market:LoadHouse(ns.ActiveHouseKey())

-- Deposit while the vendor price is still loading ---------------------------------------------
Stub.sellPrice[102] = nil
local fresh = Stub.LoadAddon(addonDir, dataDir)
TradewindsDB = nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
potion = nil
for _, entry in ipairs(fresh.Market:List("alchemy", { search = "" })) do
	if entry.name == "Potion P" then potion = entry end
end
eq(potion.deposit, nil, "deposit is unknown until the item loads")
eq(potion.profit, 1000 - 50 - 404, "profit counts no deposit meanwhile")
eq(Stub.requested > 0, true, "and the item is asked for")
Stub.sellPrice[102] = 40
ns, Market, options = fresh, fresh.Market, fresh.db.options

-- Sorting, filters, categories -------------------------------------------------------------------
options.hideUnpriced = false
local list = Market:List("alchemy", { search = "" })
Market:Sort(list, "profit", true)
eq(list[1].name, "Elixir E", "highest profit first")
eq(list[#list].profit, nil, "recipes without a profit go last, descending")
Market:Sort(list, "profit", false)
eq(list[1].name, "Batch B", "lowest profit first")
eq(list[#list].profit, nil, "recipes without a profit go last, ascending")
Market:Sort(list, "name", false)
eq(list[1].name, "Batch B", "by name")
options.hideUnpriced = true

eq(#Market:List("alchemy", { search = "potion" }), 1, "search matches the name, case folded")
eq(#Market:List("alchemy", { search = "", category = "Elixirs" }), 1, "category filter")

-- Skill needed to learn: from the recipe item, else the trainer level in the sources
-- file, else 20 below yellow.
local function Listed(name, maxSkill)
	for _, entry in ipairs(Market:List("alchemy", { search = "", maxSkill = maxSkill })) do
		if entry.name == name then return true end
	end
	return false
end
eq(Listed("Elixir E", 149), false, "max skill 149 hides a recipe whose item needs 150")
eq(Listed("Elixir E", 150), true, "max skill 150 shows it")
eq(Listed("Potion P", 39), false, "a trainer recipe that turns yellow at 60 is taken to need 40")
eq(Listed("Potion P", 40), true, "and shows from 40")
eq(Listed("Elixir E", nil), true, "no limit shows everything")
eq(Entry("Oil O").skill, 55, "a trainer recipe with a known level uses it, not the guess of 40")
local categories, total = Market:Categories("alchemy")
eq(total, 6, "recipe count of a profession")
eq(categories[1].name .. categories[2].name, "ElixirsPotions", "categories come in display order")
eq(categories[#categories].name, "Other", "products without item data fall under Other")

-- Money typed by the player --------------------------------------------------------------------------
local Parse = ns.UI.ParseMoney
eq(Parse("1g 50s"), 15000, "gold and silver")
eq(Parse("40c"), 40, "copper")
eq(Parse("2s5c"), 205, "no spaces")
eq(Parse("2.5"), 25000, "a bare number is gold")
eq(Parse("1,200g"), 12000000, "thousands separator")
eq(Parse("cheap"), nil, "words are not a price")

-- Window ---------------------------------------------------------------------------------------------------
Stub.professions = { nil, 171 } -- only the second slot holds a profession: Alchemy
eq(ns.PlayerProfessions()[1], "alchemy", "a profession in the second slot is found")

Tradewinds_Toggle()
local scrollBox = Stub.FindByTemplate("WowScrollBoxList")
eq(#scrollBox.provider.list, 4, "the window opens on the character's profession, priced recipes only")
eq(scrollBox.rows[1].entry.name, "Elixir E", "sorted by profit, highest first")
eq(scrollBox.rows[1].cells[5].text, "26.5s", "profit cell: 3000 sale - 150 cut - 204 reagents")
eq(scrollBox.rows[1].cells[6].text, "1297%", "margin cell: 2646 over 204")
eq(scrollBox.rows[1].cells[8].text, "0.33", "sold/listed cell: 1.0 a day over 3 listed")
eq(scrollBox.rows[1].cells[7].text, "|cff808080-|r", "yours: none up")
table.insert(ns.db.history.events, { t = os.time() - 3600, who = "Player-1-1", kind = "listed", key = 104, name = "Elixir E",
	count = 3, open = 2, each = 3000, deposit = 60, house = "alliance", hours = 24 })
ns.UI:Refresh()
eq(scrollBox.rows[1].cells[7].text, "2", "yours: 2 of 3 listed an hour ago not yet heard of")
scrollBox.rows[1].scripts.OnEnter(scrollBox.rows[1])
local yoursLine
for _, line in ipairs(Stub.tooltip) do if tostring(line):find("^Yours:") then yoursLine = line end end
eq(yoursLine, "Yours: ? 2/3, 60 min: 0g 30s 0c", "pointing at it says whose, how many, how long ago and at what")
table.remove(ns.db.history.events)
ns.UI:Refresh()
eq(scrollBox.rows[1].cells[11].text, "150", "skill cell: the recipe item needs 150")
eq(scrollBox.rows[1].cells[12].text, "|cff808080-|r", "station cell: Elixir E is made anywhere")
for _, listRow in ipairs(scrollBox.rows) do
	if listRow.entry.name == "Oil O" then
		eq(listRow.cells[12].text, "Fermenter", "Oil O is made at a Fermenter")
	end
end
eq(Entry("Potion P").skill, 40, "a trainer recipe's skill is the estimate")
eq(scrollBox.rows[2].cells[11].text, tostring(scrollBox.rows[2].entry.skill), "the skill cell is a plain number")

-- Sold/listed stands among the profession's recipes: Batch B 0.01, Oil O 2/7, Elixir E 1/3,
-- Potion P 0.55; Mystery M and Rare R have none.
eq(Entry("Batch B").turnoverPercentile, 0, "the lowest sold/listed is percentile 0")
eq(Entry("Oil O").turnoverPercentile, 1 / 3, "the second of four is a third of the way")
eq(Entry("Elixir E").turnoverPercentile, 2 / 3, "the third is two thirds")
eq(Entry("Potion P").turnoverPercentile, 1, "the highest is percentile 1")
eq(Market:TurnoverPercentile("alchemy", nil), nil, "no sold/listed, no percentile")
local Quality = ns.UI.PercentileQuality
eq(table.concat({ Quality(0), Quality(0.24), Quality(0.25), Quality(0.5), Quality(0.75), Quality(0.94), Quality(0.95), Quality(1) }, " "),
	"0 0 2 3 4 4 5 5", "percentile bands: grey, green, blue, purple, orange")
eq(Entry("Elixir E").turnover, 1 / 3, "turnover is sold per day over units listed")
eq(Entry("Potion P").turnover, Entry("Potion P").sold / Entry("Potion P").listed, "for every priced recipe")

local headers = {}
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" then headers[#headers + 1] = frame end
end
eq(#headers, 12, "one header per column")

-- Columns can be switched off under Options; the recipe name takes their room.
local function ColumnBox(label)
	local menu = Stub.FindByTemplate("WowStyle1FilterDropdownTemplate"):GenerateMenu()
	for _, element in ipairs(menu.elements) do
		if element.text == "Columns" then
			for _, box in ipairs(element.elements) do
				if box.text == label then return box end
			end
		end
	end
end
local function Header(label)
	for _, header in ipairs(headers) do
		if header.column.label == label then return header end
	end
end
eq(ColumnBox("Recipe"), nil, "the recipe name cannot be switched off")
eq(ColumnBox("Deposit").isSelected(), true, "a column starts switched on")
-- A header is at least as wide as its label and sort arrow: at the stub's 6 a character,
-- 6 per character + 8 right of the label + 3 + a 9 arrow + 4 to spare. Nine are short of
-- that and take it from the recipe name: Skill 14, Reagents 12, Sale price 24, Deposit 6,
-- Margin 2, Sold/day 8, Listed 4, Yours 6, Sold/listed 24, 100 in all, so the recipe column
-- starts at 288 - 100 = 188. Deposit, 66 with its arrow, gives that back when switched off.
for _, header in ipairs(headers) do
	if not header.column.left then
		eq(header.width >= 6 * #header.column.label + 24, true, header.column.label .. ": label and arrow fit")
	end
end
eq(Header("Recipe").width, 188, "the recipe column starts at its own width, less what the headers took")
ColumnBox("Deposit").setSelected()
eq(options.hiddenColumns.deposit, true, "switching Deposit off is remembered")
eq(Header("Deposit").shown, false, "its header goes")
eq(scrollBox.rows[1].cells[4].shown, false, "and its cells")
eq(Header("Recipe").width, 188 + 66, "the recipe name takes the room")
eq(scrollBox.rows[1].cells[1].width, 188 + 66 - 30, "in the rows too")
ColumnBox("Deposit").setSelected()
eq(options.hiddenColumns.deposit, nil, "switching it back on")
eq(Header("Deposit").shown and scrollBox.rows[1].cells[4].shown, true, "brings header and cells back")
eq(Header("Recipe").width, 188, "and the recipe column to its width")
headers[1].scripts.OnClick(headers[1])
eq(scrollBox.rows[1].entry.name, "Batch B", "clicking Recipe sorts by name")
headers[1].scripts.OnClick(headers[1])
eq(scrollBox.rows[1].entry.name, "Potion P", "clicking again reverses")
for _, header in ipairs(headers) do
	if header.scripts.OnEnter then header.scripts.OnEnter(header) end
end

local breakdown
for _, frame in ipairs(Stub.frames) do
	if rawget(frame, "Summary") and rawget(frame, "Reagents") then breakdown = frame.parent end
end
eq(breakdown.inset.shown, false, "with no recipe chosen, the list has the window: no breakdown pane")
local row = scrollBox.rows[1]
row.scripts.OnEnter(row)
row.scripts.OnClick(row, "LeftButton")
eq(row.Selected.shown, true, "clicking a row selects it")
eq(scrollBox.rows[2].Selected.shown, false, "and only it")
eq(breakdown.inset.shown and breakdown.shown, true, "and opens its breakdown")
row.scripts.OnClick(row, "LeftButton")
eq(row.Selected.shown or breakdown.inset.shown, false, "clicking it again closes it")
row.scripts.OnClick(row, "LeftButton")
local popupCount = #Stub.popups
row.scripts.OnClick(row, "RightButton")
-- Potion P takes two Herb A and an Empty Vial; a vendor sells the vial.
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r Tradewinds shopping list: Herb A x2", "without Auctionator, right-click fills Tradewinds' own shopping list")
eq(#Stub.popups, popupCount, "and offers no page")
Stub.controlDown = true
row.scripts.OnClick(row, "RightButton")
Stub.controlDown = false
eq(Stub.popups[#Stub.popups].data, "https://umbralmarket.com/forever/item/102", "ctrl-right-click offers the item's Umbral Market page")

-- The breakdown lists the reagents; right-click one to set a price.
local line
for _, frame in ipairs(Stub.frames) do
	if frame.kind == "Button" and frame.item == 100 and frame.shown then line = frame end
end
eq(line.Total.text, "0g 4s 0c", "reagent line shows the total for two herbs")
line.scripts.OnEnter(line)
line.scripts.OnClick(line, "RightButton")
local popup = Stub.popups[#Stub.popups]
eq(popup.which, "TRADEWINDS_OWN_PRICE", "right-clicking a reagent asks for a price")
popup:GetEditBox():SetText("1s")
StaticPopupDialogs.TRADEWINDS_OWN_PRICE.OnAccept(popup, popup.data)
eq(ns.db.overrides[100], 100, "the typed price is stored")
eq(scrollBox.rows[1].cells[2].text, "2s", "and the list recosts with it")
popup:GetEditBox():SetText("")
StaticPopupDialogs.TRADEWINDS_OWN_PRICE.EditBoxOnEnterPressed(popup:GetEditBox(), popup.data)
eq(ns.db.overrides[100], nil, "an empty price clears it")
popup:GetEditBox():SetText("lots")
StaticPopupDialogs.TRADEWINDS_OWN_PRICE.OnAccept(popup, popup.data)
eq(ns.db.overrides[100], nil, "nonsense is refused")
eq(Stub.printed[#Stub.printed]:find("not a price") ~= nil, true, "and explained")

-- The breakdown shows what the recipe item costs and how soon it pays for itself.
local function TextContaining(pattern)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find(pattern, 1, true) then
			return frame.text
		end
	end
end
eq(TextContaining("Taught by a trainer") ~= nil, true, "a trainer recipe says so")
local function OptionsHas(label)
	for _, element in ipairs(Stub.FindByTemplate("WowStyle1FilterDropdownTemplate"):GenerateMenu().elements) do
		if element.text == label then return true end
	end
	return false
end
local SHOPPING_BOX = "Right-click fills shopping list"
eq(OptionsHas(SHOPPING_BOX), true, "without Auctionator, Options switches Tradewinds' own shopping list")
-- An Auctionator too old to make search strings: right-click gives the Umbral Market page.
rawset(_G, "Auctionator", { API = { v1 = { CreateShoppingList = function() error("not to be called") end } } })
local popupsBefore = #Stub.popups
for _, listRow in ipairs(scrollBox.rows) do
	if listRow.entry.name == "Elixir E" then listRow.scripts.OnClick(listRow, "RightButton") end
end
eq(#Stub.popups == popupsBefore + 1 and Stub.popups[#Stub.popups].which, "TRADEWINDS_COPY_LINK",
	"an Auctionator without the calls it needs is passed over")
eq(OptionsHas(SHOPPING_BOX), false, "and gets no switch: its own pages stand aside for Tradewinds'")
Stub.UseAuctionator()
eq(OptionsHas(SHOPPING_BOX), true, "with Auctionator, the switch is there")
for _, listRow in ipairs(scrollBox.rows) do
	if listRow.entry.name == "Elixir E" then
		listRow.scripts.OnClick(listRow, "LeftButton")
		eq(Stub.shoppingLists.Tradewinds, nil, "clicking a recipe shows its breakdown, and shops for nothing")
		listRow.scripts.OnClick(listRow, "RightButton")
	end
end
-- Elixir E takes two Oil O and an Empty Vial; a vendor sells the vial.
eq(table.concat(Stub.shoppingLists.Tradewinds, " / "), [["Oil O";;;;;;;;;;;#;;2]],
	"right-clicking it puts the reagents of one craft on Auctionator's shopping list")
eq(Stub.auctionatorSearch, nil, "away from the auction house, nothing is searched")
-- At the auction house, Auctionator's Shopping tab opens on them and searches.
rawset(_G, "AuctionHouseFrame", CreateFrame("Frame"))
AuctionHouseFrame:Show()
for _, listRow in ipairs(scrollBox.rows) do
	if listRow.entry.name == "Elixir E" then listRow.scripts.OnClick(listRow, "RightButton") end
end
eq(table.concat(Stub.auctionatorSearch or {}, " / "), [["Oil O";;;;;;;;;;;#;;2]],
	"at the auction house, Auctionator searches them at once")
rawset(_G, "AuctionHouseFrame", nil)
Stub.auctionatorSearch = nil
rawset(_G, "Auctionator", nil)
-- 6000 for the recipe, 2586 profit a craft: three crafts.
-- Its Alliance vendor comes first for an Alliance character; the game has not named him yet.
eq(TextContaining("Pays for itself"), table.concat({
	"0g 60s 0c  |cff808080AH · 2 listed|r",
	"Pays for itself in 3 crafts",
	"Sold by a vendor in Redridge Mountains",
	"Honored with Azeroth Commerce Authority",
	"|cff808080+3 more: hover for all|r",
}, "\n"), "recipe price, payback, where it is sold and the standing it needs")
eq(TextContaining("Learn at"), "Alchemy\nLearn at 150, yellow at 170, grey at 190", "skill needed to learn it")
for _, listRow in ipairs(scrollBox.rows) do
	if listRow.entry.name == "Oil O" then listRow.scripts.OnClick(listRow, "LeftButton") end
end
eq(TextContaining("Made at") ~= nil and TextContaining("Made at"):find("Made at: Fermenter", 1, true) ~= nil, true,
	"the breakdown says where a recipe is made")
eq(TextContaining("Cooldown") ~= nil and TextContaining("Cooldown"):find("Cooldown: 1 |4hour:hours;", 1, true) ~= nil, true,
	"and how long before it can be made again")
for _, listRow in ipairs(scrollBox.rows) do
	if listRow.entry.name == "Elixir E" then listRow.scripts.OnClick(listRow, "LeftButton") end
end

-- The vendor's name arrives from the server and is kept.
Stub.npcNames[9000] = "Thalia Amberhide"
Stub.Fire("TOOLTIP_DATA_UPDATE")
Stub.RunTimers()
eq(TextContaining("Sold by Thalia Amberhide, Redridge Mountains") ~= nil, true, "the vendor is named once the game knows")
eq(ns.db.npcNames[9000], "Thalia Amberhide", "and the name is saved")
eq(ns.HasStanding(2586, 6), nil, "a standing the game does not report is unknown")
Stub.reputation[2586] = 5
eq(ns.HasStanding(2586, 6), false, "Friendly is short of Honored")
Stub.reputation[2586] = 6
eq(ns.HasStanding(2586, 6), true, "Honored is enough")

-- The tooltip lists every source, the other faction's last.
local taughtButton
for _, frame in ipairs(Stub.frames) do
	if rawget(frame, "sources") then taughtButton = frame end
end
Stub.currency[3402] = 95
taughtButton.scripts.OnEnter(taughtButton)
eq(table.concat(Stub.tooltip, " | "), table.concat({
	"Where to get it",
	"Sold by Thalia Amberhide, Redridge Mountains",
	"180 Merchant's Favor |cff808080(you have 95)|r",
	"Honored with Azeroth Commerce Authority",
	"Drops in Scholomance",
	"World drop",
	"Horde: Sold by a vendor in The Barrens",
	"180 Merchant's Favor |cff808080(you have 95)|r",
	"Honored with Durotar Supply and Logistics",
	"Recipe sources from AllTheThings",
	"Right-click to set your own price",
}, " | "), "the tooltip says where to get the recipe")
Stub.faction = "Horde"
eq(Market:Sources(555)[1].side, "H", "a Horde character sees the Horde vendor first")
Stub.faction = "Alliance"
eq(#Market:Sources(999), 0, "an item the database does not know has no sources")

-- With no price in gold, what the vendor wants instead is the price.
options.auctionHouse = "neutral"
Market:LoadHouse(ns.ActiveHouseKey())
options.hideUnpriced = false
ns.UI:Refresh()
eq(TextContaining("limited stock"), "60 x Oil O\nSold by a vendor in Desolace (limited stock)\n|cff808080+1 more: hover for all|r", "an item cost stands in for the price")
Stub.questTitles[77] = "A Gift for Greatfather Winter"
taughtButton.scripts.OnEnter(taughtButton)
eq(Stub.tooltip[4], "Quest: A Gift for Greatfather Winter, Ironforge (Feast of Winter Veil)", "a quest is named, with its holiday")
options.auctionHouse, options.hideUnpriced = "auto", true
Market:LoadHouse(ns.ActiveHouseKey())
ns.UI:Refresh()

-- The "Learned only" box at the top.
local learnedOnly
for _, frame in ipairs(Stub.frames) do
	if frame.template == "UICheckButtonTemplate" and not rawget(frame, "option") then learnedOnly = frame end
end
eq(learnedOnly.Text.text, "Learned only", "the checkbox is labelled")
learnedOnly:SetChecked(true)
learnedOnly.scripts.OnClick(learnedOnly)
eq(options.knownOnly, true, "ticking it sets the option")
eq(#scrollBox.provider.list, 1, "and leaves the one recipe the character has learned")
eq(scrollBox.provider.list[1].name, "Potion P", "which is Potion P")
learnedOnly:SetChecked(false)
learnedOnly.scripts.OnClick(learnedOnly)
eq(#scrollBox.provider.list, 4, "unticking it brings the rest back")

-- Options > Recipe source: how a recipe is learned, and the reputation it needs.
local function SourceChoice(text)
	local menu = Stub.FindByTemplate("WowStyle1FilterDropdownTemplate"):GenerateMenu()
	for _, element in ipairs(menu.elements) do
		if element.text == "Recipe source" then
			if not text then return element end
			for _, choice in ipairs(element.elements) do
				if choice.text:find(text, 1, true) == 1 then return choice end
			end
		end
	end
end
local function ListedNames()
	local listed = {}
	for _, entry in ipairs(scrollBox.provider.list) do listed[#listed + 1] = entry.name end
	table.sort(listed)
	return table.concat(listed, ",")
end
local labels = {}
for _, choice in ipairs(SourceChoice().elements) do labels[#labels + 1] = choice.text end
eq(table.concat(labels, " | "), "Any | Trainer (5) | Vendor (1) | Drop (1) | World drop (1) | Quest (1) | Honored with Azeroth Commerce Authority (1)",
	"the choices: how this profession's recipes are learned, then the reputations, of this character's faction only")
SourceChoice("Honored with Azeroth Commerce Authority").setSelected()
eq(options.recipeSource.alchemy, "rep:2586:6", "choosing one saves it for this profession")
eq(ListedNames(), "Elixir E", "and lists only the recipes that need that standing")
eq(SourceChoice("Honored with Azeroth Commerce Authority").isSelected(), true, "the menu marks it")
eq(TextContaining("Source: Honored with Azeroth Commerce Authority") ~= nil, true, "the status line says the filter is on")
SourceChoice("Trainer").setSelected()
eq(ListedNames(), "Batch B,Oil O,Potion P", "trainer recipes alone")
SlashCmdList.TRADEWINDS("tailoring")
eq(#scrollBox.provider.list, 1, "another profession keeps its own source filter")
SlashCmdList.TRADEWINDS("alchemy")
Stub.faction = "Horde"
eq(Market:SourceKeys(Market:RecipeOfSpell(9003))["rep:2587:6"], true, "a Horde character needs the Horde reputation")
eq(Market:SourceKeys(Market:RecipeOfSpell(9003))["rep:2586:6"], nil, "and not the Alliance one")
Stub.faction = "Alliance"
SourceChoice("Any").setSelected()
eq(options.recipeSource.alchemy, nil, "Any takes the filter off")
eq(#scrollBox.provider.list, 4, "and brings every recipe back")

-- The max skill box filters the list, and each profession remembers its own limit.
local skillBox = Stub.FindByTemplate("InputBoxTemplate")
skillBox:SetText("100")
skillBox.scripts.OnTextChanged(skillBox)
local names = {}
for _, entry in ipairs(scrollBox.provider.list) do names[#names + 1] = entry.name end
table.sort(names)
eq(table.concat(names, ","), "Batch B,Oil O,Potion P", "max skill 100 drops the recipe that needs 150")
eq(ns.char.maxSkill.alchemy, 100, "the limit is saved for this profession")
SlashCmdList.TRADEWINDS("tailoring")
eq(skillBox.text, "", "another profession starts without a limit")
eq(#scrollBox.provider.list, 1, "and lists its recipes")
SlashCmdList.TRADEWINDS("alchemy")
eq(skillBox.text, "100", "coming back restores the limit")
eq(#scrollBox.provider.list, 3, "and applies it")
skillBox.scripts.OnEnter(skillBox)
skillBox:SetText("")
skillBox.scripts.OnTextChanged(skillBox)
eq(ns.char.maxSkill.alchemy, nil, "emptying the box removes the limit")
eq(#scrollBox.provider.list, 4, "and everything is back")
for _, listRow in ipairs(scrollBox.rows) do
	if listRow.entry.name == "Potion P" then listRow.scripts.OnClick(listRow, "LeftButton") end
end
eq(TextContaining("Learn at 40, yellow at 60") ~= nil, true, "a trainer recipe shows its best-guess level plainly")

-- The status line says how old the prices are and what to expect next.
local house = Tradewinds_Prices.houses["us-rppvp-alliance"]
local function StatusAt(minutesSincePublish)
	house.ts = os.time() - minutesSincePublish * 60
	house.scanned = house.ts + 23 * 60 -- Umbral Market reads a scan about 23 minutes after the hour
	ns.UI:Refresh()
	return TextContaining("Prices ")
end
eq(StatusAt(70):find("(70 min) · next ", 1, true) ~= nil, true, "70 minutes old: the next scan is still to come")
eq(StatusAt(70):find("/reload", 1, true), nil, "so no reload is suggested yet")
local generated = Tradewinds_Prices.generated
Tradewinds_Prices.generated = os.time() - 40 * 60
eq(StatusAt(100):find("Newer: /reload", 1, true) ~= nil, true,
	"100 minutes old, the file written before the next scan was due: newer prices are on disk")
Tradewinds_Prices.generated = os.time() - 60
-- Read 23 minutes after it was made, so the next was due 83 minutes after: 17 minutes ago.
eq(StatusAt(100):find("Scan 17 min late, checked " .. date("%H:%M", os.time() - 60), 1, true) ~= nil, true,
	"but the updater looked since and found no newer scan: how late it is, and /reload gives nothing")
Tradewinds_Prices.generated = generated
-- The button over the status line while it nudges toward the updater.
local function UpdaterButton()
	for _, candidate in ipairs(Stub.frames) do
		if candidate.kind == "Button" and candidate.shown and candidate.nudge then return candidate end
	end
end
eq(UpdaterButton(), nil, "a status line with no nudge cannot be clicked")
eq(StatusAt(200):find("Updater not running?", 1, true) ~= nil, true,
	"over three hours old when the game read them: the updater looks stopped")
local nudge = UpdaterButton()
eq(nudge and nudge.nudge, "Updater not running?", "the nudge can be clicked")
popupsBefore = #Stub.popups
nudge.scripts.OnClick(nudge)
eq(#Stub.popups == popupsBefore + 1 and Stub.popups[#Stub.popups].data,
	"https://github.com/WolffM/hadoku-tradewinds#install", "and gives the install page's address")
eq(Stub.popups[#Stub.popups].textArg:find("looks stopped", 1, true) ~= nil, true, "saying the updater looks stopped")
local loadedAt = ns.loadedAt
ns.loadedAt = os.time() - 180 * 60
eq(StatusAt(200):find("Newer: /reload", 1, true) ~= nil, true,
	"20 minutes old when read three hours ago: they aged during play, and newer ones wait for a /reload")
ns.loadedAt = loadedAt
-- Prices that came with a release say so, and point at the updater.
Tradewinds_Prices.bundled = true
eq(StatusAt(3 * 24 * 60):find(", bundled (3 days)  Get the updater", 1, true) ~= nil,
	true, "prices shipped with the addon")
nudge = UpdaterButton()
eq(nudge and nudge.nudge, "Get the updater", "the nudge can be clicked")
nudge.scripts.OnClick(nudge)
eq(Stub.popups[#Stub.popups].data, "https://github.com/WolffM/hadoku-tradewinds#install",
	"for the install page's address")
eq(Stub.popups[#Stub.popups].textArg:find("came with the addon", 1, true) ~= nil, true,
	"saying where these prices came from")
Tradewinds_Prices.bundled = nil
StatusAt(30)
eq(UpdaterButton(), nil, "fresh prices: nothing to click")

-- Every menu entry can be read and chosen without error.
local function Walk(menu)
	for _, element in ipairs(menu.elements) do
		if element.isSelected then
			element.isSelected(element.data)
			element.setSelected(element.data)
		elseif element.onClick then
			element.onClick()
		end
		Walk(element)
	end
end
for _, template in ipairs({ "WowStyle1DropdownTemplate", "WowStyle1FilterDropdownTemplate" }) do
	local nth = 1
	while pcall(Stub.FindByTemplate, template, nth) do
		Walk(Stub.FindByTemplate(template, nth):GenerateMenu())
		nth = nth + 1
	end
end

-- Menus left odd settings behind; put the ones under test back.
for key, value in pairs({ basis = 1, duration = 24, hideUnpriced = true, sellsDaily = false,
	knownOnly = false, craftReagents = true, auctionHouse = "auto" }) do
	options[key] = value
end
wipe(options.hiddenColumns)
ns.UI:ApplyColumns()
Market:LoadHouse(ns.ActiveHouseKey())
SlashCmdList.TRADEWINDS("tailor")
eq(scrollBox.provider.list[1].name, "Cloth C", "/tw tailor switches profession")
eq(ns.char.profession, "tailoring", "and remembers it for the character")
SlashCmdList.TRADEWINDS("basketweaving")
eq(Stub.printed[#Stub.printed]:find("no profession matches") ~= nil, true, "an unknown profession is reported")

local search = Stub.FindByTemplate("SearchBoxTemplate")
search:SetText("zzz")
search.scripts.OnTextChanged(search)
eq(#scrollBox.provider.list, 0, "searching filters the list")
search:SetText("")
search.scripts.OnTextChanged(search)

-- A vendor price that arrives late redraws the list once.
Stub.sellPrice[108] = nil
SlashCmdList.TRADEWINDS("alchemy")
Stub.sellPrice[104] = nil
local reloaded = Stub.LoadAddon(addonDir, dataDir)
TradewindsDB, TradewindsFrame = { watch = "100h,103ch" }, nil
Stub.Fire("ADDON_LOADED", "Tradewinds")
eq(TradewindsDB.watch, nil, "the old notice list of the price updater is dropped")
Stub.Fire("PLAYER_LOGIN")
Tradewinds_Toggle()
local box
for _, frame in ipairs(Stub.frames) do
	if frame.template == "WowScrollBoxList" then box = frame end
end
eq(box.rows[1].cells[4].text:find("-", 1, true) ~= nil, true, "deposit shows a dash while the item loads")
Stub.sellPrice[104] = 100
Stub.Fire("GET_ITEM_INFO_RECEIVED", 104, true)
Stub.Fire("GET_ITEM_INFO_RECEIVED", 104, true)
eq(#Stub.timers, 1, "several arrivals queue one redraw")
Stub.RunTimers()
eq(box.rows[1].cells[4].text, "60c", "the deposit appears once the item has loaded")

Tradewinds_Toggle()
eq(TradewindsFrame.shown, false, "toggling again closes the window")

-- Options > AddOns has a page of its own, with the credits and a way in.
eq(Stub.settings and Stub.settings.name, "Tradewinds", "the addon has a page under Options > AddOns")
local credited, openButton = false, nil
for _, widget in ipairs(Stub.frames) do
	if widget.parent == Stub.settings.frame then
		credited = credited or (widget.text or ""):find("Data by Umbral Market, https://umbralmarket.com/forever", 1, true) ~= nil
		if widget.text == "Open Tradewinds" then openButton = widget end
	end
end
eq(credited, true, "which credits Umbral Market, as its terms ask")
openButton.scripts.OnClick(openButton)
eq(TradewindsFrame.shown, true, "and opens the window")

-- print() is the addon's chat output, which the stub captures; report on stdout.
io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
