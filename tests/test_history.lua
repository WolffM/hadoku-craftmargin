-- The History tab, under plain Lua 5.1: listings noted as they are posted, sales,
-- purchases and returned auctions noted as they leave the mailbox, the list worked
-- against hand-made numbers, then the page that shows it.
-- Usage: lua tests/test_history.lua <addon dir> <fixture dir>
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

local DASH = "|cff808080-|r"
Stub.sellPrice = setmetatable({}, { __index = function() return 10 end })

local ns = Stub.LoadAddon(addonDir, dataDir)
local Market = ns.Market
eq(Market:ItemNamed("Potion P"), 102, "the data knows an item by its name")
eq(Market:ItemNamed("Cloth C of the Boar"), 108, "and the plain item behind a variant's name")
eq(Market:ItemNamed("Strange Thing"), nil, "but not a name it has never seen")
eq(Market:LinkKey(108, Stub.Slot(108, 1, false, 501).hyperlink), "108-501", "a link with a known suffix is a variant")
eq(Market:LinkKey(108, nil), 108, "no link, the plain item")

-- Seen in earlier sessions: Kythe and Tiptoe, a sale of Tiptoe's forty days ago, a
-- listing of Kythe's that old nothing was heard of since, and a sale by a character
-- that was forgotten, of an item the data does not know.
local now = os.time()
local KYTHE, TIPTOE = "Player-91-0000000A", "Player-91-0000000B"
TradewindsDB = {
	holdings = { characters = {
		[KYTHE] = { name = "Kythe", surname = "Fiddlepaw", house = "us-rppvp-alliance" },
		[TIPTOE] = { name = "Tiptoe", surname = "Battlehammer", house = "us-rppvp-alliance" },
	} },
	history = { events = {
		{ t = now - 40 * 86400, who = TIPTOE, kind = "sold", key = 103, name = "Oil O", count = 2, price = 5000, cut = 250, other = "Someone" },
		{ t = now - 40 * 86400, who = KYTHE, kind = "listed", key = 100, name = "Herb A", count = 5, open = 5, each = 150, deposit = 15 },
		{ t = now - 40 * 86400, who = "Player-91-0000000F", kind = "sold", name = "Strange Thing", count = 1, price = 100, cut = 5 },
	} },
}
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
local History, db = ns.History, ns.db
local events = db.history.events
local staleListing = events[2]

-- An event in one line: kind, item, name, units, then what it has of the rest.
local function Describe(event)
	local parts = { event.kind, tostring(event.key), event.name, "x" .. event.count }
	for _, field in ipairs({ "open", "sold", "each", "bid", "price", "cut", "deposit", "other" }) do
		if event[field] ~= nil then
			parts[#parts + 1] = field .. " " .. tostring(event[field])
		end
	end
	return table.concat(parts, " ")
end

------------------------------------------------------------------------
-- Listings
------------------------------------------------------------------------
-- A commodity: one auction of forty at 150 each, deposit 3 a unit.
local herb = Stub.Place(100, "Herb A", 3)
Stub.npcFaction = "Alliance"
C_AuctionHouse.PostCommodity(herb, 2, 40, 150)
eq(#events, 3, "asking to post is not yet a listing")
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9001)
local herbListing = events[4]
eq(Describe(herbListing), "listed 100 Herb A x40 open 40 each 150 deposit 120", "a listing is noted once the house has it")
eq(herbListing.who .. " " .. tostring(math.abs(herbListing.t - os.time()) <= 2), KYTHE .. " true", "by whom and when")
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9002)
eq(#events, 4, "the house saying so again makes no second listing")
eq(herbListing.house .. " " .. herbListing.hours, "alliance 8", "in the auctioneer's house, for the second length: 8 hours")
local ALLIANCE, BLACKWATER = ns.HouseKey("alliance"), ns.HouseKey("neutral")
eq(tostring(History:Up(ALLIANCE)[100]) .. " " .. tostring(History:Up(BLACKWATER)[100]), "40 nil", "up in the Alliance house only")
herbListing.t = herbListing.t - 9 * 3600
eq(History:Up(ALLIANCE)[100], nil, "after its 8 hours it is up no more, heard of or not")
herbListing.t = herbListing.t + 9 * 3600
Stub.npcFaction = nil

-- A post the game wants confirmed, and that is not.
Stub.confirmPost = true
local potion = Stub.Place(102, "Potion P", 10)
C_AuctionHouse.PostItem(potion, 1, 3, 400, 500)
Stub.Fire("AUCTION_HOUSE_CLOSED")
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9003)
eq(#events, 4, "a post that was never confirmed is no listing")

-- Confirmed: three auctions of one, bid 400 and buyout 500 each, deposit 10 each. The
-- post stops after the second.
C_AuctionHouse.PostItem(potion, 1, 3, 400, 500)
C_AuctionHouse.ConfirmPostItem(potion, 1, 3, 400, 500)
Stub.confirmPost = false
Stub.Fire("AUCTION_MULTISELL_START", 3)
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9004)
Stub.Fire("AUCTION_MULTISELL_UPDATE", 1, 3)
local potionListing = events[5]
eq(Describe(potionListing), "listed 102 Potion P x3 open 3 each 500 bid 400 deposit 30", "several auctions of one item make one listing")
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9005)
Stub.Fire("AUCTION_MULTISELL_UPDATE", 2, 3)
Stub.Fire("AUCTION_MULTISELL_FAILURE")
eq(Describe(potionListing), "listed 102 Potion P x2 open 2 each 500 bid 400 deposit 20", "a post that stops part way lists what went up")
eq(#events, 5, "and stays one listing")

-- The same when the game tells of the auctions only through the count of a post.
local oil = Stub.Place(103, "Oil O", 2)
C_AuctionHouse.PostItem(oil, 1, 2, nil, 700)
Stub.Fire("AUCTION_MULTISELL_START", 2)
Stub.Fire("AUCTION_MULTISELL_UPDATE", 0, 2)
eq(#events, 5, "none made yet, none listed")
Stub.Fire("AUCTION_MULTISELL_UPDATE", 1, 2)
Stub.Fire("AUCTION_MULTISELL_UPDATE", 2, 2)
local oilListing = events[6]
eq(Describe(oilListing), "listed 103 Oil O x2 open 2 each 700 deposit 4", "the count of a post is word enough")

-- A random-suffix variant, and an item that is gone by the time it is looked at.
local boar = Stub.Place(108, "Cloth C of the Boar", 25, 501)
C_AuctionHouse.PostItem(boar, 1, 1, nil, 90000)
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9008)
local boarListing = events[7]
eq(Describe(boarListing), "listed 108-501 Cloth C of the Boar x1 open 1 each 90000 deposit 25", "a variant is listed as the variant")
C_AuctionHouse.PostItem({ gone = true }, 1, 1, nil, 5)
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9009)
eq(#events, 7, "nothing is made of an item that is no longer there")

------------------------------------------------------------------------
-- The mailbox
------------------------------------------------------------------------
local HOUSE = "Alliance Auction House"
-- The money in a sale's mail: the price and the deposit back, less the cut.
local function Sale(name, other, bid, cut, deposit, count, daysLeft)
	return {
		sender = HOUSE, subject = "Auction successful: " .. name, money = bid + deposit - cut, daysLeft = daysLeft,
		invoice = { kind = "seller", name = name, other = other, bid = bid, deposit = deposit, cut = cut, count = count },
	}
end
local function Returned(subject, id, name, count, bonus)
	return { sender = HOUSE, subject = subject .. name, items = { { id = id, name = name, count = count, bonus = bonus } } }
end

local function Update()
	Stub.Fire("MAIL_INBOX_UPDATE")
end

Stub.inbox = {
	-- Two auctions of 20 Herb A each, sold to one buyer at 150 a unit: mails that cannot
	-- be told apart. They arrived twelve hours ago.
	Sale("Herb A", "Buyer", 3000, 150, 60, 20, 29.5),
	Sale("Herb A", "Buyer", 3000, 150, 60, 20, 29.5),
	-- A player's mail that only looks like the house's.
	{ sender = "Rando", subject = "Auction expired: Herb A", money = 5, canReply = true,
		items = { { id = 100, name = "Herb A", count = 7 } } },
	Returned("Auction expired: ", 102, "Potion P", 1),
	-- Thirty Oil O bought for 900, in two stacks.
	{ sender = HOUSE, subject = "Auction won: Oil O",
		invoice = { kind = "buyer", name = "Oil O", other = "Seller", bid = 900, count = 30 },
		items = { { id = 103, name = "Oil O", count = 20 }, { id = 103, name = "Oil O", count = 10 } } },
	Returned("Auction cancelled: ", 108, "Cloth C of the Boar", 1, 501),
	-- Sold for an item that was listed before any of this was kept, to several buyers.
	Sale("Elixir E", nil, 1000, 50, 0, 1),
	-- A sale whose money is still on its way.
	{ sender = HOUSE, subject = "Sale pending: Herb A", invoice = { kind = "seller_temp_invoice", name = "Herb A", bid = 3000 } },
}
Stub.Fire("MAIL_SHOW")
Update()
eq(#events, 7, "nothing is noted for mail that is only seen")

-- The inbox reads as empty for a moment, with nothing asked for.
local mails = Stub.inbox
Stub.inbox = {}
Update()
Stub.inbox = mails
Update()
eq(#events, 7, "nor for mail that goes away unasked")

-- The money of the first sale.
TakeInboxMoney(1)
eq(#events, 7, "asking for the money is not yet having it")
Stub.inbox[1].money = 0
Update()
local herbSale = events[8]
eq(Describe(herbSale), "sold 100 Herb A x20 price 3000 cut 150 other Buyer", "a sale is noted when its money is taken")
eq(herbSale.who .. " " .. tostring(math.abs(herbSale.t - (os.time() - 43200)) <= 2) .. " " .. herbSale.from,
	KYTHE .. " true " .. HOUSE, "by whom, when its mail arrived, and which house sent it")
eq(Describe(herbListing), "listed 100 Herb A x40 open 20 sold 20 each 150 deposit 120", "and counted on the listing it came of")
eq(staleListing.open, 5, "a listing too old to have anything coming is left alone")

-- Its twin, taken with everything a mail holds; both mails are gone after.
AutoLootMailItem(2)
table.remove(Stub.inbox, 2)
table.remove(Stub.inbox, 1)
Update()
eq(Describe(herbSale), "sold 100 Herb A x40 price 6000 cut 300 other Buyer", "what is taken in one visit adds up to one sale")
eq(#events .. " " .. herbListing.open .. " " .. herbListing.sold, "8 0 40", "and the listing is sold out")

-- The player's mail.
AutoLootMailItem(1)
table.remove(Stub.inbox, 1)
Update()
eq(#events, 8, "a player's mail is none of the house's, whatever its subject")

-- The expired auction, with bags too full to take it: the mail stays as it was. The
-- mailbox is closed and opened again, and then there is room.
TakeInboxItem(1, 1)
Update()
eq(#events, 8, "asking with full bags notes nothing")
Stub.Fire("MAIL_CLOSED")
Stub.Fire("MAIL_SHOW")
Update()
TakeInboxItem(1, 1)
table.remove(Stub.inbox, 1)
Update()
local expired = events[9]
eq(Describe(expired), "expired 102 Potion P x1 deposit 10", "an auction that came back costs its share of the deposit")
eq(#events .. " " .. potionListing.open, "9 1", "once, and one of the listing is still out")

-- The purchase: two stacks that leave the mail one after the other.
AutoLootMailItem(1)
Stub.inbox[1].items[1] = nil
Update()
local bought = events[10]
eq(Describe(bought), "bought 103 Oil O x20 price 600 other Seller", "a purchase is noted as its items are taken, at its share of the price")
Stub.inbox[1].items[2] = nil
Update()
eq(Describe(bought), "bought 103 Oil O x30 price 900 other Seller", "until all of it is")
table.remove(Stub.inbox, 1)
Update()
eq(#events .. " " .. oilListing.open, "10 2", "one purchase, and no listing is touched by it")

-- The cancelled variant.
TakeInboxItem(1, 1)
table.remove(Stub.inbox, 1)
Update()
eq(Describe(events[11]), "cancelled 108-501 Cloth C of the Boar x1 deposit 25", "a cancelled auction loses its deposit, and a variant stays one")
eq(boarListing.open, 0, "its listing is done")

-- The sale of what was never seen listed, then the mail of a sale still pending.
TakeInboxMoney(1)
Stub.inbox[1].money = 0
Update()
eq(Describe(events[12]), "sold 104 Elixir E x1 price 1000 cut 50", "a sale without a listing is known by the item's name")
AutoLootMailItem(2)
Update()
eq(#events, 12, "a sale still pending is no sale yet")

-- Walking away: two more sales that cannot be told apart, the money of one asked for,
-- and the mailbox closed before the server answers. The inbox reads as empty after.
Stub.inbox = { Sale("Herb A", "Buyer", 1000, 50, 0, 5), Sale("Herb A", "Buyer", 1000, 50, 0, 5) }
Update()
TakeInboxMoney(1)
Stub.mailPending = true
Stub.Fire("MAIL_CLOSED")
Stub.inbox = {}
Stub.mailPending = false
Update()
eq(Describe(events[13]), "sold 100 Herb A x5 price 1000 cut 50 other Buyer", "money asked for before leaving is still noted")
eq(#events, 13, "and no more than was asked for")
Stub.Fire("MAIL_CLOSED")

-- An auction that came back of an item never seen listed.
Stub.inbox = { Returned("Auction expired: ", 105, "Batch B", 4) }
Stub.Fire("MAIL_SHOW")
Update()
AutoLootMailItem(1)
Stub.inbox = {}
Update()
eq(Describe(events[14]), "expired 105 Batch B x4", "without its listing, the deposit lost is not known")
Stub.Fire("MAIL_CLOSED")
Update()
eq(#events, 14, "nothing is made of a closed mailbox")

-- A listing whose units were never heard of again, 30 hours old, and a newer one of the
-- same item whose 24 hours ran out an hour ago: what comes back is the newer one's. Taken
-- oldest first, the stale listing would be charged and the newer one left up.
local before = #events
local stale = { t = now - 30 * 3600, who = KYTHE, kind = "listed", key = 107, name = "Mystery M", count = 2, open = 2, each = 700, deposit = 40 }
local ended = { t = now - 25 * 3600, who = KYTHE, kind = "listed", key = 107, name = "Mystery M", count = 3, open = 3, each = 800, deposit = 90, hours = 24 }
local up = { t = now - 2 * 3600, who = KYTHE, kind = "listed", key = 107, name = "Mystery M", count = 2, open = 2, each = 700, deposit = 40, hours = 24 }
table.insert(events, stale)
table.insert(events, ended)
table.insert(events, up)
local back = Returned("Auction expired: ", 107, "Mystery M", 3)
back.daysLeft = 30 - 1 / 24
Stub.inbox = { back, Sale("Mystery M", "Buyer", 1400, 70, 40, 2, 30 - 1 / 144) }
Stub.Fire("MAIL_SHOW")
Update()
AutoLootMailItem(1)
TakeInboxMoney(2)
Stub.inbox = {}
Update()
Stub.Fire("MAIL_CLOSED")
local came
for index = before + 4, #events do
	if events[index].kind == "expired" then came = events[index] end
end
eq(("%d %d %d %s %s"):format(stale.open, ended.open, up.open, tostring(up.sold), tostring(came.deposit)), "2 0 0 2 90",
	"an expired auction settles the listing that ran out when its mail came, a sale one up at its price")
for _ = before + 1, #events do
	table.remove(events)
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- Times that put the events of this session in one order: the newest is the last.
for index = 4, #events do
	events[index].t = now - (#events - index + 1) * 60
end

local function List(filter)
	local list, summary = History:List({
		days = filter.days or 30, ownOnly = filter.ownOnly or false, search = filter.search or "",
		listings = filter.listings ~= false, sales = filter.sales ~= false,
		purchases = filter.purchases ~= false, returns = filter.returns ~= false,
	})
	return list, ("sold %d cut %d lost %d bought %d gain %d"):format(summary.sold, summary.cut, summary.lost, summary.bought, summary.gain)
end

-- The last thirty days: sales of 6000, 1000 and 1000, cuts of 300, 50 and 50, deposits
-- of 10 and 25 lost, 900 spent. 8000 - 400 - 35 - 900 = 6665.
local list, summary = List({})
eq(#list .. " " .. summary, "11 sold 8000 cut 400 lost 35 bought 900 gain 6665", "the last thirty days, and what they add up to")
local function Entry(event)
	for _, entry in ipairs(list) do
		if entry.event == event then return entry end
	end
end
local function Row(entry)
	return ("%s %s x%d each %s total %s fee %s gain %s"):format(entry.kind, entry.who, entry.count,
		tostring(entry.each), tostring(entry.total), tostring(entry.fee), tostring(entry.gain))
end
eq(Row(Entry(herbSale)), "sold Kythe x40 each 150 total 6000 fee 300 gain 5700", "a sale: the price less the cut")
eq(Row(Entry(bought)), "bought Kythe x30 each 30 total 900 fee nil gain -900", "a purchase: its price, lost")
eq(Row(Entry(expired)), "expired Kythe x1 each nil total nil fee 10 gain -10", "an auction that came back: its deposit, lost")
eq(Row(Entry(events[14])), "expired Kythe x4 each nil total nil fee nil gain nil", "or nothing known")
eq(Row(Entry(potionListing)), "listed Kythe x2 each 500 total 1000 fee 20 gain nil", "a listing: what was asked and paid, no gain yet")
eq(Entry(herbSale).item .. " " .. tostring(Entry(herbSale).link), "100 nil", "a plain item goes by its id")
eq(Entry(events[11]).item .. " " .. Entry(events[11]).link, "108 item:108::::::::::::1:501", "a variant by its item string")

-- All time: with Tiptoe's 5000 less 250 and the forgotten character's 100 less 5.
list, summary = List({ days = 0 })
eq(#list .. " " .. summary, "14 sold 13100 cut 655 lost 35 bought 900 gain 11510", "all time")
eq(Entry(events[3]).who .. " " .. tostring(Entry(events[3]).item), "Unknown nil", "a forgotten character and an unknown item still show")
list, summary = List({ days = 0, ownOnly = true })
eq(#list .. " " .. summary, "12 sold 8000 cut 400 lost 35 bought 900 gain 6665", "this character only")
list = List({ days = 1 })
eq(#list, 11, "the last day")
events[4].t = now - 2 * 86400
list = List({ days = 1 })
eq(#list, 10, "leaves out what is older")
events[4].t = now - 11 * 60

list, summary = List({ listings = false, purchases = false, returns = false })
eq(#list .. " " .. summary, "3 sold 8000 cut 400 lost 0 bought 0 gain 7600", "sales alone")
list, summary = List({ sales = false, purchases = false, returns = false })
eq(#list .. " " .. summary, "4 sold 0 cut 0 lost 0 bought 0 gain 0", "listings alone gain nothing")
list, summary = List({ listings = false, sales = false, returns = false })
eq(#list .. " " .. summary, "1 sold 0 cut 0 lost 0 bought 900 gain -900", "purchases alone")
list, summary = List({ listings = false, sales = false, purchases = false })
eq(#list .. " " .. summary, "3 sold 0 cut 0 lost 35 bought 0 gain -35", "auctions that came back alone")
list = List({ search = "herb" })
eq(#list, 3, "search by name")

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
eq(db.options.history.view, "trades", "the page opens on the trades")
db.options.history.view = "events"
SlashCmdList.TRADEWINDS("history")
eq(TradewindsFrame:IsShown(), true, "/tw history opens the window")
eq(TradewindsFrame.selectedTab .. " of " .. TradewindsFrame.numTabs, "4 of 9", "on the History tab, the fourth of nine")

local box = Stub.FindByTemplate("WowScrollBoxList", 2) -- the crafting list is the first
eq(#box.provider.list, 11, "the page lists the last thirty days")

local function Cells(index)
	local cells = {}
	for column, cell in ipairs(box.rows[index].cells) do cells[column] = cell.text end
	return table.concat(cells, " | ")
end
local function When(event)
	return os.date("%b %d %H:%M", event.t)
end
-- Newest first: the expired Batch B, the two sales, the cancelled cloth, the purchase.
eq(Cells(1), ("Batch B | %s | Expired | Kythe | 4 | %s | %s | %s | %s"):format(When(events[14]), DASH, DASH, DASH, DASH),
	"a row: item, when, what, who, units, each, total, fee, gain")
eq(Cells(5), ("Oil O | %s | Bought | Kythe | 30 | 0g 0s 30c | 0g 9s 0c | %s | -0g 9s 0c"):format(When(bought), DASH), "a purchase")
eq(Cells(7), ("Herb A | %s | Sold | Kythe | 40 | 0g 1s 50c | 0g 60s 0c | 0g 3s 0c | 0g 57s 0c"):format(When(herbSale)), "a sale")
eq(Cells(11), ("Herb A | %s | [Listed] | Kythe | 40 | 0g 1s 50c | 0g 60s 0c | 0g 1s 20c | %s"):format(When(herbListing), DASH),
	"a listing, in grey")

local headers = {}
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent then
		headers[#headers + 1] = frame.text
	end
end
eq(table.concat(headers, ", "), "Item, When, What, By, Units, Each, Total, Fee, Gain", "the columns")

local function RowTip(index)
	box.rows[index].scripts.OnEnter(box.rows[index])
	return table.concat(Stub.tooltip, " / ")
end
eq(RowTip(11), ("Listed by Kythe-Fiddlepaw, %s / Deposit 0g 1s 20c, refunded on sale / Of 40: 40 sold, 0 back, 0 unknown")
	:format(When(herbListing)), "a listing's tooltip says what became of it")
eq(Stub.tooltipItem, 100, "under the item's own tooltip")
eq(RowTip(10):match("Of .*"), "Of 2: 0 sold, 1 back, 1 unknown", "also when it is not over")
eq(RowTip(7), ("Sold by Kythe-Fiddlepaw, %s / To Buyer / 0g 60s 0c less 0g 3s 0c cut / %s"):format(When(herbSale), HOUSE),
	"a sale's: to whom, and through which house")
eq(RowTip(3):match("/ (To [^/]+) /"), "To several buyers", "a sale no one buyer made")
eq(RowTip(5):match("/ (From [^/]+) /"), "From Seller", "a purchase's: from whom")
eq(RowTip(4):match("/ ([^/]+) / [^/]+$"), "Deposit lost: 0g 0s 25c", "a cancelled auction's: the deposit")
eq(Stub.tooltipItem, "item:108::::::::::::1:501", "shown as the variant it was")
eq(RowTip(1):match("/ ([^/]+) / [^/]+$"), "Deposit unknown: listed before Tradewinds.",
	"and what is not known is said")

local function TextContaining(pattern)
	for _, frame in ipairs(Stub.frames) do
		if frame.kind == "FontString" and frame.text and frame.text:find(pattern, 1, true) then
			return frame.text
		end
	end
end
eq(TextContaining("Last 30 days   |   Sold 0g 80s 0c   |   Cut 0g 4s 0c   |   Deposits lost 0g 0s 35c   |   Bought 0g 9s 0c   |   Postage 0g 0s 0c   |   Gain 0g 66s 65c") ~= nil,
	true, "the status line adds up what is shown")

-- The time shown, at the top.
local options = db.options.history
local function Element(text, menu)
	for _, element in ipairs(menu.elements) do
		if element.text == text then return element end
	end
end
-- The crafting page has two dropdowns; this page's view comes before its time.
local views = Stub.FindByTemplate("WowStyle1DropdownTemplate", 3):GenerateMenu()
eq(Element("Every event", views).isSelected(), true, "the view is every event")
local periods = Stub.FindByTemplate("WowStyle1DropdownTemplate", 4):GenerateMenu()
eq(Element("Last 30 days", periods).isSelected(), true, "thirty days to begin with")
Element("All time", periods).setSelected()
eq(options.days .. " " .. #box.provider.list, "0 14", "all time shows everything")
eq(TextContaining("All time   |   Sold 1g 31s 0c") ~= nil, true, "and adds it up")
-- The oldest: the forgotten character's sale of an item the data does not know.
eq(Cells(14), "Strange Thing | " .. When(events[3]) .. " | Sold | Unknown | 1 | 0g 1s 0c | 0g 1s 0c | 0g 0s 5c | 0g 0s 95c",
	"an item known by name only has a row all the same")
Stub.tooltipItem = nil
eq(RowTip(14), ("Strange Thing / Sold by Unknown, %s / To several buyers / 0g 1s 0c less 0g 0s 5c cut"):format(When(events[3])),
	"and a tooltip of its own")
eq(Stub.tooltipItem, nil, "that asks the game for no item")
Stub.modifiedClick = true
box.rows[14].scripts.OnClick(box.rows[14], "LeftButton")
box.rows[14].scripts.OnClick(box.rows[14], "RightButton")
eq(tostring(Stub.chatLink) .. " " .. #Stub.popups, "nil 0", "nor is there a link of it to give")
-- The row above it is Tiptoe's old sale of Oil O: of the same minute, and earlier by name.
box.rows[13].scripts.OnClick(box.rows[13], "LeftButton")
eq(Stub.chatLink, "|Hitem:103|h", "a known item's link goes into chat on shift-click")
Stub.modifiedClick = false

-- This character only, and the kinds under Options.
local ownOnly = Stub.FindByTemplate("UICheckButtonTemplate", 2) -- the crafting page has the first
eq(ownOnly.Text.text, "This character only", "a tick box sits at the top")
ownOnly:SetChecked(true)
ownOnly.scripts.OnClick(ownOnly)
eq(tostring(options.ownOnly) .. " " .. #box.provider.list, "true 12", "ticked, the other characters are left out")
ownOnly:SetChecked(false)
ownOnly.scripts.OnClick(ownOnly)

local menu = Stub.FindByTemplate("WowStyle1FilterDropdownTemplate", 2):GenerateMenu()
Element("Listings", menu).setSelected()
eq(tostring(options.listings) .. " " .. #box.provider.list, "false 9", "listings can be left out")
Element("Sales", menu).setSelected()
Element("Purchases", menu).setSelected()
eq(#box.provider.list, 3, "down to the auctions that came back")
Element("Auctions that came back", menu).setSelected()
eq(TextContaining("Nothing matches.") ~= nil, true, "and to nothing, which the page says")
for _, label in ipairs({ "Listings", "Sales", "Purchases", "Auctions that came back" }) do
	Element(label, menu).setSelected()
end
eq(#box.provider.list, 14, "ticked again, all are back")
eq(Element("Columns", menu) ~= nil, true, "columns can be switched off as on the other tabs")

-- Sorted by gain: the best sale first; turned round, the worst loss.
for _, frame in ipairs(Stub.frames) do
	if frame.template == "ColumnDisplayButtonShortTemplate" and frame.parent.parent == box.parent and frame.column.key == "gain" then
		frame.scripts.OnClick(frame)
		eq(box.provider.list[1].event, herbSale, "sorting by gain puts the best sale first")
		frame.scripts.OnClick(frame)
		eq(box.provider.list[1].event, bought, "and again, the worst loss")
	end
end

-- What happens while the page is open shows at once.
C_AuctionHouse.PostCommodity(herb, 2, 10, 160)
Stub.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9010)
eq(#box.provider.list, 15, "the open page follows a new listing")

-- Nothing noted at all.
db.history.events = {}
ns.UI:Refresh()
eq(TextContaining("Nothing noted yet.") ~= nil, true, "an empty history says how it fills")

-- A game that lacks its own words for the mail of an auction that came back: the addon
-- still loads, and says what it cannot note.
local function Printed(text)
	for _, line in ipairs(Stub.printed) do
		if line:find(text, 1, true) then return true end
	end
	return false
end
eq(Printed("will not note expired"), false, "nothing to say while the game has the words")

-- Another session, with rows one version took over from Auctionator's posting history.
rawset(_G, "AUCTION_EXPIRED_MAIL_SUBJECT", nil)
TradewindsDB = { history = { importedBefore = now - 86400, events = {
	{ t = now - 20 * 86400, kind = "listed", key = 102, name = "Potion P", count = 2, open = 0, each = 480, from = "Auctionator" },
	{ t = now - 10 * 86400, who = KYTHE, kind = "listed", key = 100, name = "Herb A", count = 5, open = 0, each = 150, deposit = 15 },
	{ t = now - 9 * 86400, kind = "listed", key = 108, name = "Cloth C", count = 1, open = 0, each = 90000, from = "Auctionator" },
} } }
local final = Stub.LoadAddon(addonDir, dataDir)
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
eq(Printed("expired and cancelled auctions won't be noted"), true, "without the words, it loads and says so")
local kept = TradewindsDB.history.events
eq(#kept .. " " .. Describe(kept[1]) .. " " .. tostring(TradewindsDB.history.importedBefore),
	"1 listed 100 Herb A x5 open 0 each 150 deposit 15 nil", "rows taken over from Auctionator are dropped, the rest kept")

-- Mail sent with goods in it: each attachment carries its share of the postage.
Stub.sendMail = { price = 60, items = {
	[1] = { id = 100, name = "Herb A", count = 20 },
	[3] = { id = 108, name = "Cloth C", count = 5 },
} }
SendMail("Tiptoe", "herbs", "")
eq(#kept, 1, "nothing is noted until the server takes the mail")
Stub.Fire("MAIL_SEND_SUCCESS")
local function Mailed(event)
	return ("%s %s %s x%d postage %s to %s"):format(event.kind, tostring(event.key), event.name, event.count,
		tostring(event.postage), tostring(event.to))
end
eq(#kept .. " " .. Mailed(kept[2]) .. " / " .. Mailed(kept[3]),
	"3 mailed 100 Herb A x20 postage 30 to Tiptoe / mailed 108 Cloth C x5 postage 30 to Tiptoe",
	"taken: a mailed event for each attachment, with half the 60c postage")
eq(TradewindsDB.postage, 30, "and the Blackwater tab counts on 30c an attachment from here on")
-- With 10g sent along, the game's price of the mail counts the gold; the postage is the rest.
Stub.sendMail = { price = 100030, money = 100000, items = { [1] = { id = 100, name = "Herb A", count = 5 } } }
SendMail("Tiptoe", "herbs and gold", "")
Stub.Fire("MAIL_SEND_SUCCESS")
eq(kept[4].postage .. " " .. TradewindsDB.postage, "30 30", "gold sent along is not postage")
table.remove(kept, 4)
Stub.sendMail = { price = 30, items = { [1] = { id = 100, name = "Herb A", count = 5 } } }
SendMail("Nobody", "herbs", "")
Stub.Fire("MAIL_FAILED")
Stub.Fire("MAIL_SEND_SUCCESS")
eq(#kept, 3, "a mail the server refused is not noted")
Stub.sendMail = { price = 30, items = {} }
SendMail("Tiptoe", "hello", "")
Stub.Fire("MAIL_SEND_SUCCESS")
eq(#kept, 3, "nor a letter with no goods in it")
local mailList, mailSummary = final.History:List({ days = 0, ownOnly = false, search = "", listings = true, sales = true,
	purchases = true, returns = true, crafts = true, mail = true })
local herbMail
for _, entry in ipairs(mailList) do
	if entry.kind == "mailed" and entry.name == "Herb A" then herbMail = entry end
end
eq(herbMail.fee .. " " .. herbMail.gain .. " " .. mailSummary.postage .. " " .. mailSummary.gain, "30 -30 60 -60",
	"in the list: the postage is its fee, and a loss")
mailList = final.History:List({ days = 0, ownOnly = false, search = "", listings = true, sales = true,
	purchases = true, returns = true, crafts = true, mail = false })
eq(#mailList, 1, "Options can leave mail out")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
