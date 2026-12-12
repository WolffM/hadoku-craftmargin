-- Tradewinds' own Shopping and Selling pages at the auction house, under plain Lua 5.1: made
-- only without Auctionator, shown over the game's frame and given back to it, a shopping
-- list searched one item after another and bought from, and bag items priced and posted.
-- Usage: lua tests/test_auction.lua <addon dir> <fixture dir>
local addonDir, dataDir = arg[1], arg[2]
package.path = arg[0]:match("^(.*)/[^/]*$") .. "/?.lua;" .. package.path
local Stub = require("wow_stub")

local failures, checks = 0, 0
local function eq(actual, expected, label)
	checks = checks + 1
	if actual ~= expected then
		failures = failures + 1
		io.stderr:write(("FAIL %s: got %s, expected %s\n"):format(label, tostring(actual), tostring(expected)))
	end
end

local ns = Stub.LoadAddon(addonDir, dataDir)
-- Usual prices in the Alliance house: Herb A 250, Oil O 410.
Tradewinds_Prices.houses["us-rppvp-alliance"].usual = "100:250:14:0;103:410:14:0"
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")

local function Printed()
	return Stub.printed[#Stub.printed]
end
local function LastSent()
	return Stub.sent[#Stub.sent]
end
local function Key(itemID)
	return C_AuctionHouse.MakeItemKey(itemID)
end
-- Moves the clock on by `seconds` for what runs inside `run`.
local function Later(seconds, run)
	local now = os.time
	rawset(_G, "time", function() return now() + seconds end)
	run()
	rawset(_G, "time", now)
end
local function Click(button, mouse)
	button.scripts.OnClick(button, mouse or "LeftButton")
end
-- A list's rows as "cell | cell | ...".
local function Rows(box)
	local lines = {}
	for index, row in ipairs(box.rows or {}) do
		local cells = {}
		for column, cell in ipairs(row.cells) do cells[column] = (cell.text or ""):gsub("|cff808080%-|r", "-") end
		lines[index] = table.concat(cells, " | ")
	end
	return table.concat(lines, " / ")
end

-- Away from the auction house, right-click shopping fills the list and searches nothing.
eq(ns.Shopping:Open("Tradewinds"), false, "the Shopping page opens only at the auction house")
local made, searching, whose = ns.SetShoppingList({ { "Herb A", 20, 100 }, { "Oil O", 2 }, { "strange" } })
eq(tostring(made) .. " " .. tostring(searching) .. " [" .. whose .. "]", "true false []", "the list is Tradewinds' own")
local list = ns.db.shopping.lists.Tradewinds
eq(#list .. " " .. tostring(list[2].itemID) .. " " .. tostring(list[3].itemID), "3 103 nil",
	"Oil O is known by name to the data, \"strange\" is not: a search as typed")

-- The game's auction house, as far as the pages use it. It loads when it is first opened.
AuctionHouseFrame = Stub.NewWidget("Frame")
AuctionHouseFrame.AuctionsTab = Stub.NewWidget("Button")
-- The game's tabs, Buy, Sell and Auctions, its last.
AuctionHouseFrame.Tabs = { Stub.NewWidget("Button"), Stub.NewWidget("Button"), AuctionHouseFrame.AuctionsTab }
AuctionHouseFrame.BuyDialog = Stub.NewWidget("Frame")
function AuctionHouseFrame:StartCommoditiesPurchase() end
function AuctionHouseFrame:SetDisplayMode(mode) self.mode = mode end
-- A bag item right-clicked: the game's sell frame takes it.
function AuctionHouseFrame:SetPostItem() self:SetDisplayMode("sell") end
-- The dialog the game shows when a post needs confirming; its own Accept confirms its own post.
StaticPopupDialogs.AUCTION_HOUSE_POST_WARNING = { OnAccept = function() end, OnHide = function() end }
Stub.npcFaction = "Alliance"

-- With Auctionator, its own tabs serve: Tradewinds makes none.
Stub.UseAuctionator()
Stub.Fire("ADDON_LOADED", "Blizzard_AuctionHouseUI")
Stub.Fire("AUCTION_HOUSE_SHOW")
eq(rawget(_G, "TradewindsAuctionFrame"), nil, "with Auctionator loaded, no pages of Tradewinds' own")
Stub.Fire("AUCTION_HOUSE_CLOSED")
rawset(_G, "Auctionator", nil)

Stub.Fire("AUCTION_HOUSE_SHOW")
local page = TradewindsAuctionFrame
local shoppingTab = Stub.FindByTemplate("AuctionHouseFrameTabTemplate", 1)
local sellingTab = Stub.FindByTemplate("AuctionHouseFrameTabTemplate", 2)
local cancellingTab = Stub.FindByTemplate("AuctionHouseFrameTabTemplate", 3)
eq(shoppingTab.text .. " " .. sellingTab.text .. " " .. cancellingTab.text, "Shopping Selling Cancelling",
	"three tabs after the game's own")
local function Anchor(tab)
	local point = tab.points[1]
	return ("%s %s %s %d %d"):format(point[1], point[2] == AuctionHouseFrame.AuctionsTab and "Auctions"
		or point[2] == shoppingTab and "Shopping" or "?", point[3], point[4], point[5])
end
eq(Anchor(shoppingTab) .. " / " .. Anchor(sellingTab), "TOPLEFT Auctions TOPRIGHT 3 0 / TOPLEFT Shopping TOPRIGHT 3 0",
	"each follows the last, 3 apart, as the game anchors its own tabs, none on another")
eq(table.concat(cancellingTab.resized, " "), "Cancelling 20 70",
	"each is sized to its word once it has it, as the game sizes its own tabs")
eq(page:IsShown(), false, "the auction house opens on the game's own frame")
Click(shoppingTab)
eq(page:IsShown() and shoppingTab.selected and not sellingTab.selected, true, "a click on Shopping shows it")
AuctionHouseFrame:SetDisplayMode("buy")
eq(page:IsShown() or shoppingTab.selected, false, "the game's own tabs take the frame back")
Click(page.CloseButton)
eq(LastSent(), "close", "the page's close button closes the auction house")

------------------------------------------------------------------------
-- Shopping
------------------------------------------------------------------------
local entryBox = Stub.FindByTemplate("WowScrollBoxList", 1)
local lotBox = Stub.FindByTemplate("WowScrollBoxList", 2)
-- Whether a shown text of the page reads this.
local function Says(text)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text == text and frame.shown and frame.session == Stub.session then
			return true
		end
	end
	return false
end
local function Marked(box)
	local marks = {}
	for index, row in ipairs(box.rows or {}) do marks[index] = row.Selected.shown and "x" or "." end
	return table.concat(marks)
end

-- Right-click shopping with the auction house open opens the page on the list, its first
-- entry chosen, and asks the house for it by name.
Stub.sent = {}
made, searching = ns.SetShoppingList({ { "Herb A", 20, 100 }, { "Oil O", 2 }, { "strange" } })
eq(tostring(searching) .. " " .. tostring(page:IsShown()), "true true", "the page opens and searches")
eq(Rows(entryBox), "Herb A | 20 / Oil O | 2 / strange | -", "the list on the left, the count wanted beside each")
eq(LastSent(), "browse Herb A", "the first chosen, asked for by name")
eq(Says("Searching..."), true, "the listings say so until the answer")

-- What the house has for "Herb A": Herb A, and Item 101, whose name has it too. The data
-- knows Herb A's id: its listings.
Stub.browseResults = {
	{ itemKey = Key(100), minPrice = 190, totalQuantity = 40, containsOwnerItem = false },
	{ itemKey = Key(101), minPrice = 50, totalQuantity = 3, containsOwnerItem = false },
}
Stub.Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(LastSent(), "search 100", "its listings asked for")
Stub.commodityResults[100] = { { 10, 150 }, { 5, 160, true }, { 30, 200 } }
Stub.commodityTotal[100] = 45
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
eq(Rows(lotBox), "Item 100 | 1.5s | 10 | No | 15s / Item 100 | 1.6s | 5 | Yes | 8s / Item 100 | 2s | 30 | No | 60s",
	"its listings on the right: the item as the house names it, each, units, whether yours, all of the row")
-- Beside the button, the game's buy frame's Quantity, Unit Price and Total Price: the first
-- of the page's labels so called, each with its amount the text made after it.
local buyButton, quantityBox, priceValues = nil, nil, {}
for index, frame in ipairs(Stub.frames) do
	if frame.template == "UIPanelButtonTemplate" and frame.text == "Buy" and not buyButton then buyButton = frame end
	if frame.template == "InputBoxTemplate" and frame.text == "20" then quantityBox = frame end
	if frame.kind == "FontString" and #priceValues < 3
		and frame.text == ({ "Quantity", "Unit Price", "Total Price" })[#priceValues + 1] then
		priceValues[#priceValues + 1] = Stub.frames[index + 1]
	end
end
-- "Button | Quantity | Unit Price | Total Price", the button's state in brackets when off.
local function Buying()
	local parts = { buyButton.text .. (buyButton:IsEnabled() and "" or " (off)") }
	parts[2] = priceValues[1].shown and priceValues[1].text or quantityBox:GetText()
	parts[3], parts[4] = priceValues[2].text, priceValues[3].text
	return (table.concat(parts, " | "):gsub("|c%x%x%x%x%x%x%x%x(.-)|r", "%1"))
end
-- 20 wanted: 10 at 150, then not the 5 that are yours, then 10 at 200: 1500 + 2000 = 3500,
-- 175 each.
eq(Buying(), "Buy | 20 | 0g 1s 75c | 0g 35s 0c", "what the 20 the list wants cost, beside the button")
eq(Marked(lotBox), "x.x", "and the listings they come from are marked")
-- One click: the house's price asked, and paid when it is what was shown.
Click(buyButton)
eq(LastSent() .. " " .. Buying(), "start 100 20 Buy (off) | 20 | 0g 1s 75c | 0g 35s 0c",
	"a click asks the house for the price")
Stub.Fire("COMMODITY_PRICE_UPDATED", 175, 3500)
eq(LastSent(), "confirm 100 20", "and pays it at once")
Stub.Fire("COMMODITY_PURCHASE_SUCCEEDED")
eq(Printed(), "|cffffd100Tradewinds|r bought 20 Herb A for 0g 35s 0c.", "says so")
eq(LastSent(), "search 100", "and looks again at what is left")

-- Fewer wanted: the button follows the units typed. The price rose before the click: the
-- new one shows, and a second click pays it.
Stub.commodityResults[100] = { { 50, 600 } }
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
quantityBox:SetText("10")
quantityBox.scripts.OnTextChanged(quantityBox, true)
eq(Buying(), "Buy | 10 | 0g 6s 0c | 0g 60s 0c", "the units typed, at once")
Click(buyButton)
Stub.Fire("COMMODITY_PRICE_UPDATED", 650, 6500)
eq(LastSent() .. " " .. Buying(), "start 100 10 Buy | 10 | 0g 6s 50c | 0g 65s 0c",
	"a price above the one shown is not paid: it shows")
eq(Says("The price rose: click Buy again to pay it."), true, "and why")
Click(buyButton)
eq(LastSent(), "confirm 100 10", "the second click pays it")
Stub.Fire("COMMODITY_PURCHASE_SUCCEEDED")
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
quantityBox:SetText("60")
quantityBox.scripts.OnTextChanged(quantityBox, true)
eq(Buying(), "Buy (off) | 60 | - | Too few up", "more than are up cannot be bought")

-- Oil O, asked for while the server takes no message: it goes once it does. None is up.
Stub.throttled = true
Click(entryBox.rows[2])
eq(LastSent(), "search 100", "the server takes no message yet: it waits")
Stub.throttled = false
Stub.Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
eq(LastSent(), "browse Oil O", "and goes once it does")
Stub.browseResults = { { itemKey = Key(104), minPrice = 3000, totalQuantity = 3, containsOwnerItem = false } }
Stub.Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(Says("None up now.") and not buyButton:IsEnabled(), true, "nothing of it: none up, nothing to buy")

-- "strange": no answer comes; after 10 seconds it is given up.
Click(entryBox.rows[3])
eq(LastSent(), "browse strange", "a name the data does not know, as typed")
Stub.RunTimers()
eq(Says("Searching..."), true, "a while is not too long")
Later(10, Stub.RunTimers)
eq(tostring(Says("None up now.")) .. " " .. tostring(Says("No answer from the auction house.")), "true true",
	"ten seconds is")

-- The search box: everything the house finds for a name is listed on the left, in place of
-- the list, to choose from.
local searchBox = Stub.FindByTemplate("SearchBoxTemplate")
searchBox:SetText(" Herb ")
searchBox.scripts.OnEnterPressed(searchBox)
eq(LastSent(), "browse Herb", "Enter searches the house for the name typed")
Stub.browseResults = {
	{ itemKey = Key(100), minPrice = 600, totalQuantity = 50, containsOwnerItem = false },
	{ itemKey = Key(101), minPrice = 50, totalQuantity = 3, containsOwnerItem = false },
}
Stub.Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(Rows(entryBox), "Item 100 | - / Item 101 | -", "every item the house found for it, on the left")
eq(Says("2 items found") and Says("Choose an item on the left."), true, "how many, and none chosen yet")
Click(entryBox.rows[1])
eq(LastSent() .. " " .. quantityBox:GetText(), "search 100 1", "one chosen: its listings, one unit to buy")
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
Click(entryBox.rows[1], "RightButton")
eq(ns.db.shopping.lists.Tradewinds[4].itemID .. " " .. Printed(), "100 |cffffd100Tradewinds|r Item 100 added to Tradewinds.",
	"right-click puts what was found on the list")
searchBox:SetText("")
searchBox.scripts.OnTextChanged(searchBox, true)
eq(Rows(entryBox), "Herb A | 20 / Item 100 | - / Oil O | 2 / strange | -", "the search cleared, the list is back")

-- An item, not a commodity, is bought one auction at a time.
Stub.isItem[555] = true
ns.Shopping:SetList("Gear", { { "Recipe: Elixir E" } })
eq(ns.db.shopping.lists.Gear[1].itemID, 555, "the data knows its id by its name")
ns.Shopping:Open("Gear")
Stub.browseResults = { { itemKey = Key(555), minPrice = 7000, totalQuantity = 3, containsOwnerItem = true } }
Stub.Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(LastSent(), "search 555", "its auctions asked for")
Stub.itemResults[555] = { { 7, 1, 9000 }, { 8, 1, 7000, true }, { 9, 2, nil } }
Stub.Fire("ITEM_SEARCH_RESULTS_UPDATED", Key(555))
eq(Rows(lotBox), "Item 555 | 70s | 1 | Yes | 70s / Item 555 | 90s | 1 | No | 90s / Item 555 | - | 2 | No | -",
	"its auctions, cheapest first, a bid without a buyout last")
eq(Buying(), "Buyout (off) | - | - | -", "nothing to buy until one is chosen")
Click(lotBox.rows[1])
eq(Buying(), "Buyout (off) | 1 | 0g 70s 0c | 0g 70s 0c", "not your own")
Click(lotBox.rows[2])
eq(Marked(lotBox), ".x.", "the auction chosen is marked")
Click(buyButton)
eq(LastSent(), "bid 7 9000", "buying out another's, in one click")
Stub.Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 7)
eq(Printed(), "|cffffd100Tradewinds|r bought 1 Recipe: Elixir E for 0g 90s 0c.", "and says so")

-- Lists: typed in, taken off, made and dropped.
local addBox
for _, frame in ipairs(Stub.frames) do
	if frame.template == "InputBoxTemplate" and frame.scripts.OnEnterPressed then addBox = frame end
end
addBox:SetText("Oil O x5")
addBox.scripts.OnEnterPressed(addBox)
eq(Rows(entryBox), "Oil O | 5 / Recipe: Elixir E | -", "a name typed with a count")
eq(ns.db.shopping.lists.Gear[2].itemID, 103, "known to the data by its name")
Click(entryBox.rows[1], "RightButton")
eq(Rows(entryBox), "Recipe: Elixir E | -", "right-click takes an entry off")
local listMenu = Stub.FindByTemplate("WowStyle1DropdownTemplate", 1):GenerateMenu()
local labels = {}
for _, element in ipairs(listMenu.elements) do labels[#labels + 1] = element.text end
eq(table.concat(labels, ", "), "Gear, Tradewinds, New list..., Delete this list", "every list, and what can be done")
listMenu.elements[4].onClick()
eq(ns.db.shopping.lists.Gear == nil and ns.db.shopping.current, "Tradewinds", "deleting a list shows the first left")

------------------------------------------------------------------------
-- Selling
------------------------------------------------------------------------
-- The bags: 25 Herb A in two stacks, 3 Oil O, a bound Cloth C, Empty Vials the house takes
-- no auction of, and an item that is not a commodity.
Stub.containers[0] = {
	Stub.Slot(100, 20), Stub.Slot(103, 3), Stub.Slot(100, 5), Stub.Slot(108, 1, true), Stub.Slot(3371, 2), false,
	Stub.Slot(555, 1),
}
Stub.unsellable[3371] = true
Stub.commodityDeposit[100], Stub.commodityDeposit[103], Stub.commodityDeposit[555] = 4, 2, 30
local bagBox = Stub.FindByTemplate("WowScrollBoxList", 3)
local listingBox = Stub.FindByTemplate("WowScrollBoxList", 4)
local priceBox = TradewindsSellPrice
local postButton
for _, frame in ipairs(Stub.frames) do
	if frame.template == "UIPanelButtonTemplate" and frame.text == "Post" then postButton = frame end
end
-- The table under the listings, "label value" a line, the empty lines left out.
local function SellInfo()
	local lines = {}
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and rawget(frame, "valueText") and (frame.text or "") ~= "" then
			lines[#lines + 1] = frame.text .. " " .. frame.valueText.text
		end
	end
	return table.concat(lines, " / ")
end

Stub.sent = {}
-- Ten of the Herb A were bought here for 1000 in all: 100 each.
table.insert(ns.db.history.events, { t = os.time() - 86400, who = Stub.character.guid, kind = "bought", key = 100,
	name = "Herb A", count = 10, price = 1000, from = "Alliance Auction House" })
Stub.Fire("BAG_UPDATE_DELAYED") -- Holdings reads the bags, which the history's held lots go by
Stub.RunTimers()
Click(sellingTab)
-- Priced in the Alliance house, with what shopping saw there since its price file: Herb A's
-- last search 600, the recipe's browse 7000. 600 x 25 = 15000, 7000 x 1, Oil O 500 x 3 = 1500.
eq(Rows(bagBox), "Herb A | 25 | 6s | 1.5g / Recipe: Elixir E | 1 | 70s | 70s / Oil O | 3 | 5s | 15s",
	"what the bags hold that can be sold, dearest first")
eq(LastSent(), "search 100", "the dearest is chosen, and what is up for it asked as a buyer asks, as the game's sell frame does")
eq(Stub.separateOwnerItems, false, "yours in the row of their price, not a row an auction")
local function Says(text)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text == text and frame.shown then return true end
	end
	return false
end
eq(tostring(Says("Searching...")) .. " " .. tostring(Says("None up now.")), "true false",
	"until the house answers, it says so, not that none is up")
eq(MoneyInputFrame_GetCopper(priceBox), 250, "until the answer, its usual price here")
Stub.RunTimers() -- the money box's own change, a frame later, is not a price typed in

-- Herb A: a copper under the cheapest that is not yours.
Stub.commodityResults[100] = { { 10, 150 }, { 5, 160, true }, { 30, 200 } }
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
eq(Rows(listingBox), "1.5s | 10 | No | 15s / 1.6s | 5 | Yes | 8s / 2s | 30 | No | 60s",
	"what is up for it: each, units, whether it is yours, all of the row")
eq(MoneyInputFrame_GetCopper(priceBox), 149, "149, under 150")
-- 25 units: deposit 4 x 25 = 100; total 149 x 25 = 3725, less 5% = 3538.75; the ten with a cost
-- cost 1000, the rest nothing: a profit of 2538.75; 149 / 250 - 1 = -40.4%.
eq(SellInfo(), "Deposit 0g 1s 0c / Total Price 0g 37s 25c / Cost 0g 10s 0c / Profit 0g 25s 39c / Usual 0g 2s 50c / vs usual -40%",
	"a table: the game's deposit and total price, what the units cost, the total after the cut less that, and the price against its usual")
Stub.TypeMoney(priceBox, 155)
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
eq(MoneyInputFrame_GetCopper(priceBox), 155, "a price typed in stays")
local maxButton
for _, frame in ipairs(Stub.frames) do
	if frame.template == "UIPanelButtonTemplate" and frame.text == "Max" then maxButton = frame end
end
local sellQuantity = TradewindsSellPrice and nil
for _, frame in ipairs(Stub.frames) do
	if frame.template == "InputBoxTemplate" and frame.text == "25" then sellQuantity = frame end
end
eq(tostring(maxButton:IsEnabled()), "false", "all 25 are the quantity: Max is off")
sellQuantity:SetText("10")
sellQuantity.scripts.OnTextChanged(sellQuantity, true)
eq(tostring(maxButton:IsEnabled()), "true", "fewer: on")
Click(maxButton)
eq(sellQuantity:GetText() .. " " .. tostring(maxButton:IsEnabled()), "25 false", "and it sets all, and is off again")
local durationMenu = Stub.FindByTemplate("WowStyle1DropdownTemplate", 2):GenerateMenu()
durationMenu.elements[2].setSelected()
eq(ns.db.selling.duration, 2, "8 hours, remembered")

-- The house wants the post confirmed: the game's own dialog asks, and its Accept confirms ours.
Stub.confirmPost = true
Click(postButton)
eq(Stub.posts[#Stub.posts], "PostCommodity 100 2 25 - 155", "every unit in the bags, for 8 hours")
eq(postButton.text .. " " .. tostring(postButton:IsEnabled()), "Posting... false", "one post at a time")
StaticPopupDialogs.AUCTION_HOUSE_POST_WARNING.OnAccept()
StaticPopupDialogs.AUCTION_HOUSE_POST_WARNING.OnHide()
eq(Stub.posts[#Stub.posts], "ConfirmPostCommodity 100 2 25 - 155", "accepted, the same post is confirmed")
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 2)
eq(Printed(), "|cffffd100Tradewinds|r posted 25 Herb A at 0g 1s 55c each.", "the house made it")
local posts = #Stub.posts
Click(postButton)
StaticPopupDialogs.AUCTION_HOUSE_POST_WARNING.OnHide()
eq(#Stub.posts .. " " .. postButton.text .. " " .. tostring(postButton:IsEnabled()), (posts + 1) .. " Post true",
	"turned down, nothing is confirmed and the page can post again")
Stub.confirmPost = false

-- A post the house refuses makes nothing: the page lets go of it after a while.
Click(postButton)
Stub.RunTimers()
eq(postButton.text, "Posting...", "a moment is not too long")
Later(10, Stub.RunTimers)
eq(postButton.text .. " " .. tostring(postButton:IsEnabled()), "Post true", "ten seconds is")
Click(postButton)
Stub.Fire("AUCTION_HOUSE_SHOW_ERROR", 1)
eq(postButton.text, "Post", "and an error from the house lets go at once")
-- 25 at 155 for 8 hours: a deposit of 100 copper.
Stub.money = 99
posts = #Stub.posts
Click(postButton)
eq(#Stub.posts .. " " .. Printed(), posts .. " |cffffd100Tradewinds|r the deposit is 0g 1s 0c: more than you have.",
	"a deposit you cannot pay is not sent")
Stub.money = 1000000

-- Sold out of Herb A: the next is chosen.
Stub.containers[0][1], Stub.containers[0][3] = false, false
Stub.Fire("BAG_UPDATE_DELAYED")
eq(LastSent(), "search 555", "the item gone from the bags, the next is chosen")
-- Gear the game asks for by its sell search, across item levels, as its own sell frame does.
Stub.isEquipment[555] = true
Stub.Fire("BAG_UPDATE_DELAYED")
Click(bagBox.rows[1])
eq(LastSent() .. " " .. tostring(Stub.separateOwnerItems), "sell 555 false", "gear goes by the sell search, yours not apart")
Stub.isEquipment[555] = nil
Click(bagBox.rows[1])
Stub.itemResults[555] = { { 1, 1, 5000 }, { 2, 1, 4000, true }, { 3, 1, nil } }
Stub.Fire("ITEM_SEARCH_RESULTS_UPDATED", Key(555))
eq(Rows(listingBox), "40s | 1 | Yes | 40s / 50s | 1 | No | 50s", "a bid alone sets no price to beat")
eq(MoneyInputFrame_GetCopper(priceBox), 4000, "the cheapest is yours: its price, not under it")
-- 4000 less 5%: 3800; Recipe: Elixir E has no usual price.
eq(SellInfo(), "Deposit 0g 0s 30c / Total Price 0g 40s 0c / Profit 0g 38s 0c", "with no cost known and no usual price, the deposit and the profit")
Click(listingBox.rows[2])
eq(MoneyInputFrame_GetCopper(priceBox), 4999, "a click on another's listing asks a copper under it")
Click(postButton)
eq(Stub.posts[#Stub.posts], "PostItem 555 2 1 - 4999", "an item, not a commodity: one auction a copy")
Stub.containers[0][7] = false
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 3)
eq(Printed(), "|cffffd100Tradewinds|r posted 1 Recipe: Elixir E at 0g 49s 99c each.", "made")
eq(Rows(bagBox), "Oil O | 3 | 5s | 15s", "gone from the bags")
eq(LastSent(), "search 103", "and the next chosen")

-- Where the house takes no copper, prices go a silver under.
Stub.noCopper = true
Stub.commodityResults[103] = { { 3, 450 } }
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 103)
eq(MoneyInputFrame_GetCopper(priceBox), 400, "450 less a silver, rounded down to silver: 400")
Stub.noCopper = false
-- Nothing up: its usual price.
Stub.commodityResults[103] = {}
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 103)
eq(MoneyInputFrame_GetCopper(priceBox), 410, "none up for Oil O: its usual 410")

-- A bag item right-clicked while Selling shows goes to the game's sell frame, and comes back.
Stub.containers[0][1] = Stub.Slot(100, 20)
AuctionHouseFrame:SetPostItem(ItemLocation:CreateFromBagAndSlot(0, 1))
eq(tostring(page:IsShown()) .. " " .. LastSent(), "true search 100", "Selling takes it back and chooses it")
AuctionHouseFrame:SetDisplayMode("sell")
Stub.frameTime = 2
AuctionHouseFrame:SetPostItem(ItemLocation:CreateFromBagAndSlot(0, 2))
eq(page:IsShown(), false, "on the game's own sell frame, it stays there")

------------------------------------------------------------------------
-- Cancelling
------------------------------------------------------------------------
-- Up now: 10 Herb A at 150, 2 Cloth C at 300, the recipe (not a commodity) at 5000, and
-- 3 Oil O at 400 that sold. A commodity's buyout is one unit's.
Stub.owned = {
	{ auctionID = 11, itemKey = Key(100), quantity = 10, status = 0, timeLeftSeconds = 5000, buyoutAmount = 150 },
	{ auctionID = 12, itemKey = Key(108), quantity = 2, status = 0, timeLeft = 2, buyoutAmount = 300 },
	{ auctionID = 13, itemKey = Key(555), quantity = 1, status = 0, timeLeft = 3, buyoutAmount = 5000 },
	{ auctionID = 14, itemKey = Key(103), quantity = 3, status = 1, buyoutAmount = 400 },
}
local auctionBox = Stub.FindByTemplate("WowScrollBoxList", 5)
local function Named(text)
	for _, frame in ipairs(Stub.frames) do
		if frame.template == "UIPanelButtonTemplate" and frame.text and frame.text:find(text, 1, true) == 1 then return frame end
	end
end
local checkPrices, cancelOne, cancelUndercut = Named("Check prices"), Named("Cancel"), Named("Cancel undercut")
eq(tostring(checkPrices.points[1][2] == cancelUndercut) .. " " .. tostring(cancelUndercut.points[1][2] == cancelOne), "true true",
	"Check prices sits at the bottom, beside Cancel undercut and Cancel")
Stub.sent = {}
Click(cancellingTab)
eq(LastSent(), "owned", "the page asks for your auctions")
Stub.Fire("OWNED_AUCTIONS_UPDATED")
-- 5000 seconds left: 2h; band 2 is at most 12 hours, band 3 at most 48.
eq(Rows(auctionBox), "Oil O | 3 | 4s | - | [sold] | - / Cloth C | 2 | 3s | - | - | <12h / Herb A | 10 | 1.5s | - | - | 2h / "
	.. "Recipe: Elixir E | 1 | 50s | - | - | <48h", "each auction, unchecked ones by name")
eq(cancelUndercut.text .. " " .. tostring(cancelUndercut:IsEnabled()), "Cancel undercut (0) false", "nothing undercut yet")

Click(checkPrices)
eq(LastSent(), "search 100", "Check prices searches each item, once")
-- Herb A: your 10 at 150, and 20 of another's at 140.
Stub.commodityResults[100] = { { 10, 150, true }, { 20, 140 } }
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
eq(LastSent(), "search 108", "then the next")
Stub.commodityResults[108] = { { 2, 300, true } }
Stub.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 108)
Stub.itemResults[555] = { { 1, 1, 5000, true }, { 2, 1, 6000 } }
Stub.Fire("ITEM_SEARCH_RESULTS_UPDATED", Key(555))
eq(Rows(auctionBox), "Herb A | 10 | 1.5s | 1.4s | undercut | 2h / Cloth C | 2 | 3s | - | lowest | <12h / "
	.. "Recipe: Elixir E | 1 | 50s | 60s | lowest | <48h / Oil O | 3 | 4s | - | [sold] | -",
	"undercut first: only Herb A has a cheaper one up that is not yours")
eq(cancelUndercut.text .. " " .. tostring(cancelUndercut:IsEnabled()), "Cancel undercut (1) true", "one to cancel")
Click(cancelUndercut)
eq(LastSent() .. " " .. tostring(cancelUndercut:IsEnabled()), "cancel auction 11 false", "a click cancels it, one at a time")
table.remove(Stub.owned, 1)
Stub.Fire("AUCTION_CANCELED", 11)
eq(Printed(), "|cffffd100Tradewinds|r cancelled 10 Herb A.", "and says so")
eq(LastSent(), "owned", "then reads your auctions again")
Stub.Fire("OWNED_AUCTIONS_UPDATED")
eq(cancelUndercut.text, "Cancel undercut (0)", "nothing left undercut")

Stub.cancelCost[13] = 250
Click(auctionBox.rows[2])
eq(cancelOne.text .. " " .. tostring(cancelOne:IsEnabled()), "Cancel (0g 2s 50c) true", "what cancelling the one chosen costs")
Click(cancelOne)
eq(LastSent(), "cancel auction 13", "Cancel takes down the one chosen")
Stub.Fire("AUCTION_HOUSE_SHOW_ERROR", 1)
eq(cancelOne:IsEnabled(), true, "an error from the house lets go of it")
Click(auctionBox.rows[3])
eq(cancelOne:IsEnabled(), false, "a sold auction cannot be cancelled")
local popupsBefore = #Stub.popups
Click(auctionBox.rows[3], "RightButton")
eq(#Stub.popups, popupsBefore, "right-click gives no page")
eq(Stub.printed[#Stub.printed]:match("shopping list.*: Oil O$") ~= nil, true, "but shops for the item: " .. Stub.printed[#Stub.printed])

Stub.Fire("AUCTION_HOUSE_CLOSED")
eq(sellingTab:GetParent():IsShown(), false, "the tabs go with the auction house")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
