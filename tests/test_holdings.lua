-- The Holdings tab, under plain Lua 5.1: what is read from bags and banks, the list
-- worked against hand-made numbers, then the page that shows it.
-- Usage: lua tests/test_holdings.lua <addon dir> <fixture dir>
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

local DASH = "|cff808080-|r"
local Slot = Stub.Slot
Stub.sellPrice = setmetatable({}, { __index = function() return 10 end })

local ns = Stub.LoadAddon(addonDir, dataDir)
-- id:market:lowest:median:listed:sold per day, and id:usual market value:days it is
-- from:trend in percent a week (0 for none, empty for too few days to say).
-- 405 has a usual price but nobody lists it now; 408 is known to nobody.
local houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "401:1841:1825:1849:370:777;402:25:24:26:9000:5000;403:5000:5000:5000:3:0.4;404:300:300:300:10:2"
houses["us-rppvp-alliance"].variants = "406-501:800:800:800:1:4"
houses["us-rppvp-alliance"].usual = "401:266:14:0;402:27:14:-23;404:300:9:12;405:700:6:"
-- 401 week by week, from three weeks before this one: 300, then 330, a week without a
-- price, and 270 so far this week.
local today = math.floor(os.time() / 86400)
local thisWeek = today - (today - 4) % 7 -- days since 1970 of this week's Monday
houses["us-rppvp-alliance"].weeks = ("401:%d:300,250,400,350,7|330,300,360,370,7||270,260,280,360,2"):format(thisWeek - 21)

-- Two characters seen in earlier sessions: one that sells in the same house, whose bank
-- was last open three days ago, and one of the other faction.
local now = os.time()
TradewindsDB = { holdings = { characters = {
	["Player-91-0000000B"] = { name = "Tiptoe", surname = "Battlehammer", house = "us-rppvp-alliance",
		bank = { [401] = 10, [404] = 50 }, bags = { [404] = 5 }, bankSeen = now - 3 * 86400 },
	["Player-91-0000000C"] = { name = "Hordie", surname = "Longtooth", house = "us-rppvp-horde",
		bank = { [401] = 999 }, bags = {}, bankSeen = now },
	-- Kythe as the first version kept it: by name and an empty realm, with a label that
	-- should never have been saved.
	["Kythe-"] = { name = "Kythe", realm = "", label = "Kythe", house = "us-rppvp-alliance",
		bank = { [499] = 1 }, bankSeen = now - 86400 },
} },
	-- Tiptoe bought 30 of 401 at 15s each, and mailed ten of them on for 30c. A listing of
	-- 401 expired and lost its 1s 20c deposit; one of 403, which has no cost, lost 40c.
	history = { events = {
		{ t = now - 5 * 86400, who = "Player-91-0000000B", kind = "bought", key = 401, name = "Item 401", count = 30,
			price = 45000, from = "Alliance Auction House" },
		{ t = now - 4 * 86400, who = "Player-91-0000000B", kind = "mailed", key = 401, name = "Item 401", count = 10,
			postage = 30, to = "Kythe" },
		{ t = now - 3 * 86400, who = "Player-91-0000000B", kind = "expired", key = 401, name = "Item 401", count = 10,
			deposit = 120, from = "Alliance Auction House" },
		{ t = now - 2 * 86400, who = "Player-91-0000000A", kind = "expired", key = 403, name = "Item 403", count = 2,
			deposit = 40, from = "Alliance Auction House" },
	} },
}
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local Holdings, db = ns.Holdings, ns.db

-- Kythe's bags: two stacks of 402 in two bags, and a bound item that cannot be sold.
Stub.containers[0] = { Slot(401, 20), false, Slot(402, 120), Slot(407, 1, true) }
Stub.containers[1] = { Slot(402, 80) }
-- Kythe's bank, in two tabs, and the bank the account shares.
Stub.containers[6] = { Slot(401, 40), Slot(403, 2), false, Slot(405, 10) }
Stub.containers[7] = { Slot(406, 1, false, 501), Slot(408, 3) }
Stub.containers[13] = { Slot(402, 100) }
Stub.bankTabs[Enum.BankType.Character] = { 6, 7 }
Stub.bankTabs[Enum.BankType.Account] = { 13 }

-- The trend of 405, which shows only with what nobody is selling.
local function TrendOfUnlisted()
	for _, entry in ipairs((ns.Holdings:List({ bags = true, unpriced = true, search = "" }))) do
		if entry.key == 405 then return tostring(entry.trend) end
	end
end

local function Counts(items)
	local parts = {}
	for key, units in pairs(items or {}) do parts[#parts + 1] = key .. "=" .. units end
	table.sort(parts)
	return table.concat(parts, " ")
end

-- Reading bags and banks ------------------------------------------------------------------
Stub.Fire("PLAYER_ENTERING_WORLD")
Stub.Fire("BAG_UPDATE_DELAYED")
Stub.Fire("BAG_UPDATE_DELAYED")
eq(#Stub.timers, 1, "a burst of bag events makes one read")
Stub.RunTimers()
local kythe = db.holdings.characters["Player-91-0000000A"]
eq(Counts(kythe.bags), "401=20 402=200", "bags are read: stacks added up, the bound item left out")
eq(kythe.name .. " " .. kythe.surname, "Kythe Fiddlepaw", "under the character's GUID, with its name and surname")
eq(kythe.house, "us-rppvp-alliance", "and the house the character sells in")
eq(db.holdings.characters["Kythe-"], nil, "a record kept by name is taken over")
eq(Counts(kythe.bank) .. " " .. tostring(kythe.realm) .. " " .. tostring(kythe.label), "499=1 nil nil", "with what it held, less what it should not have")
eq(db.holdings.account, nil, "the account's bank is not read while the bank is closed")
kythe.bank, kythe.bankSeen = nil, nil
Stub.Fire("BAG_UPDATE_DELAYED")
Stub.RunTimers()
eq(kythe.bank, nil, "nor is the character's own")

Stub.Fire("BANKFRAME_OPENED")
Stub.RunTimers()
eq(Counts(kythe.bank), "401=40 403=2 405=10 406-501=1 408=3", "an open bank is read, every tab, a variant by its suffix")
eq(Counts(db.holdings.account.items), "402=100", "and the account's bank with it")
eq(kythe.bankSeen ~= nil and kythe.bankSeen >= now, true, "with the time it was seen")
eq(Counts(kythe.bags), "401=20 402=200", "reading again does not add to what was counted")

-- Closed, the bank reads as empty; what was seen stays.
Stub.Fire("BANKFRAME_CLOSED")
eq(#Stub.timers, 0, "closing the bank reads nothing")
local bankTab = Stub.containers[6]
Stub.containers[6] = {}
Stub.Fire("BAG_UPDATE_DELAYED")
Stub.RunTimers()
eq(Counts(kythe.bank), "401=40 403=2 405=10 406-501=1 408=3", "a closed bank keeps what was last seen in it")
Stub.containers[6] = bankTab

-- The list ----------------------------------------------------------------------------------
local function List(filter)
	local list, summary = Holdings:List({
		aboveUsual = filter.aboveUsual or false, falling = filter.falling or false, sellsDaily = filter.sellsDaily or false,
		bags = filter.bags ~= false, unpriced = filter.unpriced or false, ownOnly = filter.ownOnly or false,
		search = filter.search or "",
	})
	ns.Market:Sort(list, "above", true)
	local keys = {}
	for index, entry in ipairs(list) do keys[index] = entry.key end
	return table.concat(keys, " "), list, summary
end

-- 401: 40 + 20 with Kythe, 10 with Tiptoe; 18s 41c against a usual 2s 66c: 1575 / 266 above
-- 404: 50 + 5 with Tiptoe; 3s against a usual 3s: 0 above
-- 402: 200 with Kythe, 100 in the account bank; 25c against a usual 27c: -2 / 27 below
-- 403 and the variant have a price but no usual one; they follow in name order.
local keys, list, summary = List({})
eq(keys, "401 404 402 403 406-501", "everything held that has a price, the most above its usual first")
eq(summary.characters .. " " .. summary.banks, "2 2", "from the two characters of this house, both banks seen")

local potion = list[1]
eq(potion.held, 70, "units of every holder together")
eq(potion.price .. " " .. potion.usual .. " " .. potion.usualDays, "1841 266 14", "price now, usual price, the days it is from")
eq(potion.above, 1575 / 266, "how far above the usual price")
eq(potion.value, 1841 * 70, "value at the price now")
eq(potion.sold .. " " .. potion.listed, "777 370", "sold per day and units listed")
eq(potion.holder, "2 holders", "two hold it")
eq(potion.holders[1].holder.label .. " " .. potion.holders[1].bank .. " " .. potion.holders[1].bags, "Kythe 40 20", "one in bank and bags")
eq(potion.holders[2].holder.label .. " " .. potion.holders[2].bank .. " " .. potion.holders[2].bags, "Tiptoe 10 0", "the other in the bank")

eq(list[2].holder .. " " .. list[2].held .. " " .. list[2].above, "Tiptoe 55 0", "at its usual price, nothing above it")
eq(list[3].held .. " " .. list[3].above, "300 " .. -2 / 27, "below it, a share under it")
eq(list[3].holders[2].holder.label, "Account bank", "the account's bank is a holder of its own")
eq(list[4].above == nil and list[4].value == 10000, true, "without a usual price there is a value but no verdict")
eq(list[5].name .. " " .. tostring(list[5].link), "Item 406 of the Boar item:406::::::::::::1:501", "a variant is priced as its own listing")

eq(List({ aboveUsual = true }), "401", "above usual only")
eq(list[1].trend .. " " .. list[2].trend .. " " .. list[3].trend .. " " .. tostring(list[4].trend), "0 12 -23 nil",
	"the trend: none, rising, falling, and unknown without a usual price")
eq(TrendOfUnlisted(), "nil", "or with too few days to say")
eq(List({ falling = true }), "402", "falling steadily only")
eq(List({ sellsDaily = true }), "401 404 402 406-501", "selling daily leaves out what sells 0.4 a day")
local withoutBags, banksOnly = List({ bags = false })
eq(withoutBags, "401 404 402 403 406-501", "banks only: the same items here")
eq(banksOnly[1].held .. " " .. banksOnly[1].value, "50 92050", "but fewer of them: 40 + 10, value 1841 * 50")
eq(banksOnly[3].held .. " " .. banksOnly[3].holder, "100 Account bank", "and 402 only in the account's bank")
local withUnpriced, everything = List({ unpriced = true })
eq(withUnpriced, "401 404 402 403 405 406-501 408", "what nobody sells now can be shown too")
eq(everything[5].price == nil and everything[5].usual == 700 and everything[5].value == nil, true, "with its usual price, if it has one")
eq(List({ search = "boar" }), "406-501", "search by name")
-- Kythe alone: 60 of 401, value 1841 * 60; the 200 of 402 in its bags, value 25 * 200.
local ownKeys, own, ownSummary = List({ ownOnly = true })
eq(ownKeys, "401 402 403 406-501", "this character only: without what only Tiptoe holds")
eq(own[1].held .. " " .. own[1].value .. " " .. own[1].holder, "60 110460 Kythe", "and without Tiptoe's share of the rest")
eq(own[2].held .. " " .. own[2].value .. " " .. own[2].holder, "200 5000 Kythe", "nor the account's bank")
eq(ownSummary.characters .. " " .. ownSummary.banks, "1 1", "one character, one bank")

-- The page ------------------------------------------------------------------------------
SlashCmdList.TRADEWINDS("bank")
eq(TradewindsFrame.shown, true, "/tw bank opens the window")
eq(TradewindsFrame.selectedTab, 1, "on the Holdings tab, the first")
eq(TradewindsFrame.numTabs, 8, "the third of eight")
eq(ns.char.tab, 3, "which is remembered for the character")
local box = Stub.FindByTemplate("WowScrollBoxList", 2) -- the crafting list is the first
eq(Stub.FindByTemplate("WowScrollBoxList", 1).parent.shown, false, "the crafting page is hidden")
eq(#box.provider.list, 5, "the page lists what is held")

local function Cells(index)
	local cells = {}
	for column, cell in ipairs(box.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
-- 401: 30 of the 70 have a cost, 45030 with the postage, 1501 each. Sold now at 1841 less
-- the 5% cut, 1748.95 each: 52468.5, 7438.5 over the cost, less the 120 deposit lost: a
-- gain of 7318.5, shown as 73.2s. The 1s 20c lost is in the tooltip.
eq(Cells(1), "Item 401 | 2 holders | 70 | 15s | 18.4s | 2.7s | +592% | [none] | 73.2s | 12.9g | 777 | 370",
	"a row: item, holder, units, paid, price, usual, how far above, trend, gain, value, sold, listed")
eq(Cells(2):match("%+0%% | ([^|]+) |"), "+12%/wk", "a price rising steadily")
local paid
for _, entry in ipairs((Holdings:List({ bags = true, search = "" }))) do
	if entry.key == 401 then paid = entry end
end
eq(paid.costUnits .. " " .. paid.cost .. " " .. paid.paid .. " " .. paid.lost .. " " .. paid.gain, "30 45030 1501 120 7318.5",
	"what has a cost: how many, what they cost with the postage, each, the deposit lost, and the gain selling now")
eq(Cells(3), "Item 402 | 2 holders | 300 | " .. DASH .. " | 25c | 27c | -7% | -23%/wk | " .. DASH .. " | 75s | 5000 | 9000",
	"a row below its usual price, and falling steadily")
-- 403 has no cost, so no gain; its lost deposit is in the tooltip.
eq(Cells(4), ("Item 403 | Kythe | 2 | %s | 50s | %s | %s | %s | %s | 1g | 0.4 | 3"):format(DASH, DASH, DASH, DASH, DASH), "a row without a usual price, a deposit lost on it")

local headers = {}
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent then
		headers[#headers + 1] = frame.column.label
	end
end
eq(table.concat(headers, ", "), "Item, Held by, Held, Paid, Price, Usual, vs usual, Trend, Gain, Value, Sold/day, Listed", "the columns")

local function RowTip(index)
	box.rows[index].scripts.OnEnter(box.rows[index])
	return table.concat(Stub.tooltip, " / ")
end
-- 401's row in the price file: market value 1841, cheapest 1825, median 1849.
eq(RowTip(1), "Kythe: 40 bank, 20 bags / Tiptoe: 10 bank / Bank seen 3 |4day:days; ago / Deposits lost: 0g 1s 20c / 40 of unknown cost"
	.. " / Cheapest: 0g 18s 25c / Median: 0g 18s 49c / Usual from 14 of 14 days",
	"the tooltip says who holds how many and where, how old the news of a bank is, the deposits lost, which Gain took off,"
	.. " and the cheapest unit and the median beside the market value")
eq(Stub.tooltipItem, 401, "under the item's own tooltip")
eq(RowTip(4):find("Deposits lost: 0g 0s 40c", 1, true) ~= nil, true, "an item with no cost says its lost deposit there too")
eq(RowTip(3), "Kythe: 200 bags / Account bank: 100 / Cheapest: 0g 0s 24c / Median: 0g 0s 26c / Usual from 14 of 14 days",
	"the account's bank is named")
eq(RowTip(5), "Kythe: 1 bank / Cheapest: 0g 8s 0c / Median: 0g 8s 0c", "a variant has no usual price to speak of")
eq(Stub.tooltipItem, "item:406::::::::::::1:501", "and shows as the variant")

-- Right-click shops for the row's item, as on every tab, and gives no page.
local popupsBefore = #Stub.popups
box.rows[1].scripts.OnClick(box.rows[1], "RightButton")
eq(#Stub.popups, popupsBefore, "right-click gives no page")
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r Tradewinds shopping list: " .. box.rows[1].entry.name,
	"it puts the row's item on the shopping list")

-- Week by week ------------------------------------------------------------------------
local weekBox = Stub.FindByTemplate("WowScrollBoxList", 3) -- the pane's list, after the page's own
local pane = weekBox.parent
eq(pane.shown, false, "no pane until a row is clicked")
box.rows[1].scripts.OnClick(box.rows[1], "LeftButton")
eq(pane.shown, true, "a click on a row opens its weeks below the list")
eq(box.rows[1].Selected.shown, true, "and marks the row")
local function WeekRow(index)
	local cells = {}
	for column, cell in ipairs(weekBox.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
local function Monday(weeksBack)
	return os.date("!%b %d", (thisWeek - 7 * weeksBack) * 86400)
end
eq(#weekBox.provider.list, 4, "every week since the first, one without a price too")
eq(WeekRow(1), Monday(0) .. ", so far | 2.7s | -18% | 2.6s | 2.8s | 360 | 2",
	"the newest first: this week so far, against the last week with a price (330)")
eq(WeekRow(2), ("%s | %s | %s | %s | %s | %s | %s"):format(Monday(1), DASH, DASH, DASH, DASH, DASH, DASH), "a week without a price")
eq(WeekRow(3), Monday(2) .. " | 3.3s | +10% | 3s | 3.6s | 370 | 7",
	"a week: middle daily price, change, low, high, units listed on an average day, days")
eq(WeekRow(4), Monday(3) .. " | 3s | " .. DASH .. " | 2.5s | 4s | 350 | 7", "the first week has nothing to change from")
local title
for _, frame in ipairs(Stub.frames) do
	if frame.kind == "FontString" and frame.text and frame.text:find("week by week", 1, true) then title = frame.text end
end
eq(title, "Item 401, week by week in Alliance", "the pane names the item and the house")
box.rows[3].scripts.OnClick(box.rows[3], "LeftButton")
eq(tostring(pane.shown) .. " " .. #weekBox.provider.list, "true 0", "another row: its weeks, here none")
eq(weekBox.parent == pane and box.rows[1].Selected.shown, false, "and only it is marked")
box.rows[3].scripts.OnClick(box.rows[3], "LeftButton")
eq(pane.shown, false, "a second click on the same row closes the pane")

local function TextContaining(pattern)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find(pattern, 1, true) then
			return frame.text
		end
	end
end
eq(TextContaining("US · Roleplay PvP · Alliance   |   2 |4character:characters;, 2 |4bank:banks; seen   |   Prices ") ~= nil, true,
	"the status line says whose holdings these are and how many banks were seen")

-- What changes in the bags shows at once.
Stub.containers[0][1] = Slot(401, 25)
Stub.Fire("BAG_UPDATE_DELAYED")
Stub.RunTimers()
eq(box.rows[1].cells[3].text, "75", "the open page follows the bags")
Stub.containers[0][1] = Slot(401, 20)
Stub.Fire("BAG_UPDATE_DELAYED")
Stub.RunTimers()

-- The toggle at the top.
local options = ns.db.options
local ownOnly = Stub.FindByLabel("UICheckButtonTemplate", "This character only")
eq(ownOnly.Text.text, "This character only", "a tick box sits at the top")
ownOnly:SetChecked(true)
ownOnly.scripts.OnClick(ownOnly)
eq(options.holdings.ownOnly, true, "ticking it is remembered")
eq(#box.provider.list .. " " .. box.rows[1].cells[3].text .. " " .. box.rows[1].cells[2].text, "4 60 Kythe", "and leaves this character's holdings")
eq(TextContaining("1 |4character:characters;, 1 |4bank:banks; seen") ~= nil, true, "which the status line follows")
ownOnly:SetChecked(false)
ownOnly.scripts.OnClick(ownOnly)
eq(#box.provider.list, 5, "unticked, everyone's are back")

-- Options.
local menu = Stub.FindByTemplate("WowStyle1FilterDropdownTemplate", 2):GenerateMenu()
local function Element(text, within)
	for _, element in ipairs((within or menu).elements) do
		if element.text == text then return element end
	end
end
Element("Only what is above its usual price").setSelected()
eq(options.holdings.aboveUsual, true, "an option is remembered")
eq(#box.provider.list, 1, "and narrows the list")
Element("Only what is above its usual price").setSelected()
Element("Only what has been falling steadily").setSelected()
eq(#box.provider.list .. " " .. box.rows[1].cells[1].text, "1 Item 402", "what is falling steadily can be picked out")
Element("Only what has been falling steadily").setSelected()
-- Sorted by trend, rising first; turned round, what falls is at the top.
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent and frame.column.key == "trend" then
		frame.scripts.OnClick(frame)
		eq(box.provider.list[1].key, 404, "sorting by trend puts what rises first")
		frame.scripts.OnClick(frame)
		eq(box.provider.list[1].key .. " " .. box.provider.list[2].key, "402 401", "and again, what falls, then what has no trend")
	end
end
-- Back to the first order, most above its usual price first.
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent and frame.column.key == "above" then
		frame.scripts.OnClick(frame)
	end
end
Element("Also what nobody is selling now").setSelected()
eq(#box.provider.list, 7, "what nobody sells is shown on request")
eq(Cells(5), ("Item 405 | Kythe | 10 | %s | %s | 7s | %s | %s | %s | %s | %s | %s"):format(DASH, DASH, DASH, DASH, DASH, DASH, DASH, DASH),
	"with its usual price and nothing else")
eq(RowTip(5), "Kythe: 10 bank / None listed", "and the tooltip says why")
Element("Also what nobody is selling now").setSelected()
Element("Bags too, not only banks").setSelected()
eq(box.rows[1].cells[3].text, "50", "bags can be left out")
Element("Bags too, not only banks").setSelected()
Element("Value", Element("Columns")).setSelected()
eq(options.hiddenHoldingsColumns.value, true, "the tab has its own hidden columns")
eq(options.hiddenColumns.value, nil, "apart from the crafting tab's")
Element("Value", Element("Columns")).setSelected()

local forget = Element("Forget a character")
local names = {}
for index, element in ipairs(forget.elements) do names[index] = element.text end
eq(table.concat(names, ", "), "Hordie-Longtooth, Kythe-Fiddlepaw, Tiptoe-Battlehammer", "every character seen can be forgotten, by its full name")
Element("Tiptoe-Battlehammer", forget).onClick()
eq(db.holdings.characters["Player-91-0000000B"], nil, "forgetting removes the character")
eq(box.rows[1].cells[3].text .. " " .. box.rows[1].cells[2].text, "60 Kythe", "and what it held from the list")

-- Sorting by a header.
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent and frame.column.key == "value" then
		frame.scripts.OnClick(frame)
	end
end
eq(box.provider.list[1].key .. " " .. box.provider.list[2].key, "401 403", "sorting by value: 60 potions, then two of 403 at 50s")

-- A character with nothing seen ---------------------------------------------------------------
Stub.containers, Stub.bankTabs = {}, {}
Stub.character = { guid = "Player-91-0000000D", name = "Kythe" } -- no surname: the game gives none
local fresh = Stub.LoadAddon(addonDir, dataDir)
houses = Tradewinds_Prices.houses
houses["us-rppvp-alliance"].data = "401:1841:1825:1849:370:777"
TradewindsDB = { holdings = { characters = {
	["Player-91-0000000A"] = { name = "Kythe", surname = "Fiddlepaw", house = "us-rppvp-alliance", bags = { [401] = 3 } },
} } }
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
Stub.Fire("PLAYER_ENTERING_WORLD")
Stub.RunTimers()
SlashCmdList.TRADEWINDS("holdings")
local freshBox = Stub.FindByTemplate("WowScrollBoxList", 5) -- after the first session's three
eq(#freshBox.provider.list, 1, "a character with empty bags still sees what the others hold")
eq(freshBox.rows[1].cells[2].text, "Kythe-Fiddlepaw", "two characters of one name are told apart by surname")
eq(fresh.db.holdings.characters["Player-91-0000000D"].surname, nil, "a character without a surname is kept without one")
eq(TextContaining("2 |4character:characters;, 0 |4bank:banks; seen") ~= nil, true, "and that no bank was seen yet")

fresh.db.holdings.characters["Player-91-0000000A"] = nil
fresh.UI:Refresh()
eq(#freshBox.provider.list, 0, "with nothing held the list is empty")
eq(TextContaining("No bank seen yet.") ~= nil, true, "and the page says to open a bank")

-- The house missing from the data file, then a character without a faction.
Tradewinds_Prices.houses["us-rppvp-alliance"] = nil
fresh.UI:Refresh()
eq(TextContaining("No prices for US · Roleplay PvP · Alliance yet") ~= nil, true, "the page says which house has no prices")
eq(fresh.Holdings:List({ bags = true, search = "" }), nil, "no list without the house's prices")
fresh.home.faction = "neutral"
fresh.UI:Refresh()
eq(TextContaining("No faction yet, so no auction house.") ~= nil, true, "a character without a faction is told so")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
