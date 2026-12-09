-- The History tab: what this account's characters put up for auction and what came of
-- it, with what they bought there, so gains and losses can be read off. A listing is
-- noted when it is posted. A sale, a purchase and an auction that came back are noted
-- when they are taken out of the mailbox: only the mail says what happened.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, SignedMoney = W.Money, W.SignedMoney

local History = {}
ns.History = History

local STATUS_HEIGHT = 26
local LISTED, SOLD, BOUGHT, EXPIRED, CANCELLED = "listed", "sold", "bought", "expired", "cancelled"
local MAIL_SLOTS = 16         -- attachments a mail can hold
local MAIL_LASTS = 30 * 86400 -- how long an auction house's mail waits in the mailbox
-- An auction runs two days at most and its mail waits thirty, so a listing older than
-- this has nothing more to come.
local SETTLED_AFTER = 33 * 86400

local page, list

local function Round(amount)
	return math.floor(amount + 0.5)
end

local function Changed()
	if page and page:IsShown() then
		UI:Refresh()
	end
end

------------------------------------------------------------------------
-- Listings
-- An event of the history is { t, who (character GUID), kind, key (as a house knows the
-- item, when known), name, count } and, by kind:
--   listed              each (buyout of one), bid (of one), deposit (for all), open
--                       (units not heard of since), sold (units of it sold)
--   sold                price (paid by the buyer, for all), cut, other (the buyer), from
--   bought              price (for all), other (the seller), from
--   expired, cancelled  deposit (lost; nil for a listing never seen), from
------------------------------------------------------------------------
local posting -- what was last asked to be posted, until the house says it is up
local posted  -- the listing that came of it, while more auctions of the same post may follow
local made    -- how many auctions of that post the house has made so far

-- item: where the item is, as the game's sell screen hands it to the house.
local function Posting(item, count, bid, buyout, deposit)
	posting, posted, made = nil, nil, nil
	if not deposit then
		return
	end
	local itemID = C_Item.GetItemID(item)
	local key = Market:LinkKey(itemID, C_Item.GetItemLink(item))
	posting = {
		who = UnitGUID("player"), kind = LISTED, key = key, name = C_Item.GetItemName(item) or Market:ListingName(key),
		count = count, open = count, each = buyout, bid = bid, deposit = deposit,
	}
end

-- An item that does not stack into one auction: `count` auctions of one, each at these prices.
local function OnPostItem(item, duration, count, bid, buyout)
	Posting(item, count, bid, buyout,
		C_Item.DoesItemExist(item) and C_AuctionHouse.CalculateItemDeposit(item, duration, count))
end

-- A commodity: one auction of `count` units.
local function OnPostCommodity(item, duration, count, each)
	Posting(item, count, nil, each,
		C_Item.DoesItemExist(item) and C_AuctionHouse.CalculateCommodityDeposit(C_Item.GetItemID(item), duration, count))
end

-- The house has made the auction, or the first of several.
local function Up()
	if posting then
		posting.t = time()
		table.insert(ns.db.history.events, posting)
		posted, posting = posting, nil
		Changed()
	end
end

-- A post of several auctions stopped part way: fewer are up, for less of the deposit.
local function StoppedShort()
	if posted and made and made >= 1 and made < posted.count then
		posted.deposit = Round(posted.deposit * made / posted.count)
		posted.count, posted.open = made, made
		Changed()
	end
	posting = nil
end

------------------------------------------------------------------------
-- The mailbox
-- Nothing is noted when a mail is seen, or it would be noted again on every visit. It
-- is noted when what the mail held has left it after being asked for: the money of a
-- sale, the items of a purchase or of an auction that came back.
------------------------------------------------------------------------
-- A mail about an auction that came back has no invoice: its subject is all that tells
-- it apart, in the game's own words for it. Without those words such mail is not noted,
-- and Watch says so.
local function SubjectPattern(subject)
	return subject and "^" .. subject:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)") .. "$"
end
local EXPIRED_SUBJECT = SubjectPattern(AUCTION_EXPIRED_MAIL_SUBJECT)
local CANCELLED_SUBJECT = SubjectPattern(AUCTION_REMOVED_MAIL_SUBJECT)

local inbox = {}     -- index -> an auction house's mail as last read, or false for any other
local attempted = {} -- kind of mail -> units asked for and not yet seen to leave
local visit = {}     -- kind of mail -> the event this visit to the mailbox has made of it

-- What one mail of the inbox says, if an auction house sent it:
-- { kind, base, name, key, other, from, price, cut, count, t, units, slots }.
-- base is what makes mails the same kind of mail: several auctions of one item at one
-- price leave mails that cannot be told apart, so they are counted, not followed.
-- units is what is still in it: of a sale all it sold while the money is there, of
-- anything else the items attached. slots: attachment -> units.
local function ReadMail(index)
	local _, _, sender, subject, money, _, daysLeft, itemCount, _, _, _, canReply = GetInboxHeaderInfo(index)
	local invoice, name, other, price, _, _, cut, _, _, _, count = GetInboxInvoiceInfo(index)
	local kind = invoice == "seller" and SOLD or invoice == "buyer" and BOUGHT or nil
	if not kind and subject and not canReply then
		name = EXPIRED_SUBJECT and subject:match(EXPIRED_SUBJECT)
		kind = name and EXPIRED
		if not kind then
			name = CANCELLED_SUBJECT and subject:match(CANCELLED_SUBJECT)
			kind = name and CANCELLED
		end
	end
	if not kind then
		return false
	end
	local now = time()
	local mail = {
		kind = kind, name = name or subject or UNKNOWN, other = other, from = sender, price = price or 0, cut = cut or 0,
		units = 0,
		t = math.min(now, now + Round((daysLeft or 0) * 86400) - MAIL_LASTS),
		base = table.concat({ kind, subject or "", other or "", price or 0, count or 0 }, "|"),
	}
	if kind == SOLD then
		mail.count = count and count > 0 and count or 1
		mail.units = (money or 0) > 0 and mail.count or 0
		return mail
	end
	mail.slots = {}
	for slot = 1, (itemCount or 0) > 0 and MAIL_SLOTS or 0 do
		local itemName, itemID, _, held = GetInboxItem(index, slot)
		if itemID then
			mail.slots[slot] = held or 1
			mail.units = mail.units + mail.slots[slot]
			if not mail.key then
				-- The link tells a random-suffix variant from the plain item; without
				-- it the item is known by its id alone.
				mail.key, mail.name = Market:LinkKey(itemID, GetInboxItemLink and GetInboxItemLink(index, slot)), itemName
			end
		end
	end
	mail.count = count and count > 0 and count or mail.units
	return mail
end

local function ReadInbox()
	local mails = {}
	for index = 1, GetInboxNumItems() do
		mails[index] = ReadMail(index)
	end
	return mails
end

-- Units in the inbox by kind of mail, with one mail of the kind that still holds some.
local function Units(mails)
	local totals = {}
	for _, mail in ipairs(mails) do
		if mail then
			local total = totals[mail.base]
			if not total then
				total = { units = 0, mail = mail }
				totals[mail.base] = total
			elseif total.mail.units == 0 then
				total.mail = mail
			end
			total.units = total.units + mail.units
		end
	end
	return totals
end

-- Takes units off this character's listings of an item that are still up, the oldest
-- first and those asking this price before the others. A sale is counted on its
-- listing; an auction that came back is charged its share of the deposit.
local function Settle(event, units, each)
	local now = time()
	local function Take(asking)
		for _, listing in ipairs(ns.db.history.events) do
			if units == 0 then
				return
			end
			if listing.kind == LISTED and listing.open > 0 and listing.who == event.who
				and now - listing.t < SETTLED_AFTER
				and (listing.name == event.name or (event.key ~= nil and listing.key == event.key))
				and (not asking or listing.each == asking) then
				local used = math.min(units, listing.open)
				listing.open, units = listing.open - used, units - used
				if event.kind == SOLD then
					listing.sold = (listing.sold or 0) + used
					event.key = event.key or listing.key
				else
					event.deposit = (event.deposit or 0) + Round(listing.deposit * used / listing.count)
				end
			end
		end
	end
	if each then
		Take(each)
	end
	Take()
end

-- Units of a kind of mail have left the mailbox for the character's bags or purse.
-- All that leaves in one visit makes one event.
local function Collected(mail, units)
	local event = visit[mail.base]
	if not event then
		event = {
			t = mail.t, who = UnitGUID("player"), kind = mail.kind, name = mail.name, key = mail.key, count = 0,
			other = mail.other, from = mail.from,
		}
		visit[mail.base] = event
		table.insert(ns.db.history.events, event)
	end
	event.count = event.count + units
	local share = units / mail.count
	if mail.kind == SOLD or mail.kind == BOUGHT then
		event.price = (event.price or 0) + Round(mail.price * share)
	end
	if mail.kind == SOLD then
		event.cut = (event.cut or 0) + Round(mail.cut * share)
	end
	if mail.kind ~= BOUGHT then
		Settle(event, units, mail.kind == SOLD and mail.price / mail.count or nil)
	end
	-- A sale's mail names the item and no more.
	event.key = event.key or Market:ItemNamed(event.name)
end

-- The inbox changed: whatever was asked for and is gone has been collected.
local function Reconcile()
	local now = ReadInbox()
	local after = Units(now)
	for base, before in pairs(Units(inbox)) do
		local gone = before.units - (after[base] and after[base].units or 0)
		local taken = math.min(gone, attempted[base] or 0)
		if taken > 0 then
			attempted[base] = attempted[base] - taken
			Collected(before.mail, taken)
			Changed()
		end
	end
	inbox = now
end

-- Something was asked for out of a mail. what: "money", an attachment, or nil for all
-- there is. Asking is not getting: full bags leave the mail as it was.
local function Attempt(index, what)
	if inbox[index] == nil then
		inbox = ReadInbox()
	end
	local mail = inbox[index]
	if not mail then
		return
	end
	local units
	if mail.kind == SOLD then
		units = type(what) ~= "number" and mail.units or 0
	elseif what == "money" then
		units = 0
	else
		units = what and (mail.slots[what] or 0) or mail.units
	end
	if units > 0 then
		attempted[mail.base] = (attempted[mail.base] or 0) + units
	end
end

local function ForgetMailbox()
	inbox, attempted, visit = {}, {}, {}
end

------------------------------------------------------------------------
-- Before CraftMargin kept track
-- Auctionator keeps the last ten posts of each item, account-wide: when, how many and
-- at what price each, merging posts of one price on one day. Not who posted, nor the
-- deposit, nor what came of them. Those it has from before the first listing CraftMargin
-- noted itself are taken over once, as listings with no character.
------------------------------------------------------------------------
local AUCTIONATOR = "Auctionator"

local function ImportAuctionator()
	local history = ns.db.history
	if history.importedBefore or type(AUCTIONATOR_POSTING_HISTORY) ~= "table" then
		return
	end
	local before = time()
	for _, event in ipairs(history.events) do
		if event.kind == LISTED and event.who then
			before = math.min(before, event.t)
		end
	end
	local taken = {}
	for key, posts in pairs(AUCTIONATOR_POSTING_HISTORY) do
		-- A plain id. Gear with a suffix is kept under its id too, and under a key of
		-- Auctionator's own ("gr:item:suffix"), which is left out so it is not taken twice.
		local itemID = type(posts) == "table" and tonumber(key)
		for _, post in ipairs(itemID and posts or {}) do
			if post.time < before then
				taken[#taken + 1] = {
					t = post.time, kind = LISTED, key = itemID, name = Market:ListingName(itemID), count = post.quantity,
					open = 0, each = post.price, bid = post.bidPrice, from = AUCTIONATOR,
				}
			end
		end
	end
	table.sort(taken, function(a, b)
		return a.t < b.t
	end)
	for index, event in ipairs(taken) do
		table.insert(history.events, index, event)
	end
	history.importedBefore = before
end

-- Starts keeping track.
function History:Watch()
	ImportAuctionator()
	if not (EXPIRED_SUBJECT and CANCELLED_SUBJECT) then
		ns.Print("this game does not say how it words the mail of an auction that came back, so the History tab will not note expired and cancelled auctions.")
	end
	hooksecurefunc(C_AuctionHouse, "PostItem", OnPostItem)
	hooksecurefunc(C_AuctionHouse, "ConfirmPostItem", OnPostItem)
	hooksecurefunc(C_AuctionHouse, "PostCommodity", OnPostCommodity)
	hooksecurefunc(C_AuctionHouse, "ConfirmPostCommodity", OnPostCommodity)
	hooksecurefunc("TakeInboxMoney", function(index)
		Attempt(index, "money")
	end)
	hooksecurefunc("TakeInboxItem", function(index, slot)
		Attempt(index, slot or 1)
	end)
	hooksecurefunc("AutoLootMailItem", function(index)
		Attempt(index)
	end)

	local watcher = CreateFrame("Frame")
	for _, event in ipairs({
		"AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE",
		"AUCTION_MULTISELL_FAILURE", "AUCTION_HOUSE_CLOSED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
	}) do
		watcher:RegisterEvent(event)
	end
	watcher:SetScript("OnEvent", function(_, event, created)
		if event == "AUCTION_HOUSE_AUCTION_CREATED" then
			Up()
		elseif event == "AUCTION_MULTISELL_START" then
			made = 0
		elseif event == "AUCTION_MULTISELL_UPDATE" then
			made = created
			if created > 0 then
				Up()
			end
		elseif event == "AUCTION_MULTISELL_FAILURE" then
			StoppedShort()
		elseif event == "AUCTION_HOUSE_CLOSED" then
			posting = nil
		elseif event == "MAIL_SHOW" then
			ForgetMailbox()
			inbox = ReadInbox()
		elseif event == "MAIL_INBOX_UPDATE" then
			Reconcile()
		elseif not C_Mail.IsCommandPending() then
			-- Closed, and nothing asked for is still on its way: what the inbox reads
			-- as from here on is not to be made anything of.
			ForgetMailbox()
		end
	end)
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
local PERIODS = { { 1, "Last 24 hours" }, { 7, "Last 7 days" }, { 30, "Last 30 days" }, { 0, "All time" } }
local KIND_LABEL = { [LISTED] = "Listed", [SOLD] = "Sold", [BOUGHT] = "Bought", [EXPIRED] = "Expired", [CANCELLED] = "Cancelled" }
-- The option that shows each kind of event.
local SHOWN_BY = { [LISTED] = "listings", [SOLD] = "sales", [BOUGHT] = "purchases", [EXPIRED] = "returns", [CANCELLED] = "returns" }

-- The events that pass the filter, each as a row, and what they add up to:
-- { sold, cut, lost (deposits), bought, gain }.
-- filter: days (0 for all), ownOnly (only the character played), listings, sales,
-- purchases, returns (expired and cancelled), search (lower case, may be "").
function History:List(filter)
	local since = filter.days > 0 and time() - filter.days * 86400 or 0
	local own = UnitGUID("player")
	local entries, summary = {}, { sold = 0, cut = 0, lost = 0, bought = 0 }
	for _, event in ipairs(ns.db.history.events) do
		if event.t >= since and filter[SHOWN_BY[event.kind]] and (not filter.ownOnly or event.who == own)
			and (filter.search == "" or event.name:lower():find(filter.search, 1, true)) then
			local name, fullName = ns.Holdings:Names(event.who)
			local entry = {
				event = event, t = event.t, kind = event.kind, name = event.name, count = event.count,
				item = event.key and Market:SplitKey(event.key), link = event.key and Market:ListingLink(event.key),
				who = name or (event.who and UNKNOWN or W.DASH), fullName = fullName or UNKNOWN,
			}
			if event.kind == LISTED then
				entry.each = event.each or event.bid
				entry.total = entry.each and entry.each * event.count
				entry.fee = event.deposit
			elseif event.kind == SOLD then
				entry.each, entry.total, entry.fee = event.price / event.count, event.price, event.cut
				entry.gain = event.price - event.cut
				summary.sold, summary.cut = summary.sold + event.price, summary.cut + event.cut
			elseif event.kind == BOUGHT then
				entry.each, entry.total, entry.gain = event.price / event.count, event.price, -event.price
				summary.bought = summary.bought + event.price
			else
				entry.fee, entry.gain = event.deposit, event.deposit and -event.deposit
				summary.lost = summary.lost + (event.deposit or 0)
			end
			entries[#entries + 1] = entry
		end
	end
	summary.gain = summary.sold - summary.cut - summary.lost - summary.bought
	return entries, summary
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local search = ""

local COLUMNS = {
	{ key = "name", label = "Item", width = 170, left = true },
	{ key = "t", label = "When", width = 96,
		tip = "When it was listed. For a sale, a purchase or an auction that came back: when its mail arrived." },
	{ key = "kind", label = "What", width = 72,
		tip = "Listed: put up for auction.\nSold, Bought: a finished auction.\nExpired, Cancelled: an auction of yours that came back.\n\nAll but a listing are noted when you take them out of the mailbox." },
	{ key = "who", label = "By", width = 84, tip = "The character that listed, sold or bought it." },
	{ key = "count", label = "Units", width = 48 },
	{ key = "each", label = "Each", width = 80,
		tip = "The price of one unit: asked for a listing, paid for a sale or a purchase." },
	{ key = "total", label = "Total", width = 84, tip = "The price of all of them, before the house's share." },
	{ key = "fee", label = "Fee", width = 76,
		tip = "What the auction house keeps: its cut of a sale, or the deposit of an auction that came back. For a listing, the deposit paid: a sale gives it back." },
	{ key = "gain", label = "Gain", width = 90,
		tip = "What it did to your gold: a sale's price less the cut, a purchase's price as a loss, a lost deposit as a loss. A listing is neither until it ends." },
}

local KIND_COLOR = { [LISTED] = GRAY_FONT_COLOR, [SOLD] = GREEN_FONT_COLOR, [EXPIRED] = RED_FONT_COLOR, [CANCELLED] = RED_FONT_COLOR }

local function Kind(kind)
	local color = KIND_COLOR[kind]
	return color and color:WrapTextInColorCode(KIND_LABEL[kind]) or KIND_LABEL[kind]
end

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(date("%b %d %H:%M", entry.t))
	cells[3]:SetText(Kind(entry.kind))
	cells[4]:SetText(entry.who)
	cells[5]:SetText(FormatLargeNumber(entry.count))
	cells[6]:SetText(Money(entry.each))
	cells[7]:SetText(Money(entry.total))
	cells[8]:SetText(Money(entry.fee))
	cells[9]:SetText(SignedMoney(entry.gain))
end

-- The item, then what the columns have no room for.
local function ShowTooltip(row, entry)
	local event = entry.event
	if entry.item then
		UI.ShowItemTooltip(row, entry.link or entry.item)
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
	else
		GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, entry.name)
	end
	if event.from == AUCTIONATOR then
		GameTooltip_AddNormalLine(GameTooltip, ("Listed %s, from Auctionator's posting history"):format(date("%b %d %H:%M", event.t)))
		GameTooltip_AddHighlightLine(GameTooltip, "Which character listed it, its deposit and what came of it are not known. Posts of one price on one day are one row there.", true)
		GameTooltip:Show()
		return
	end
	GameTooltip_AddNormalLine(GameTooltip, ("%s by %s, %s"):format(KIND_LABEL[event.kind], entry.fullName, date("%b %d %H:%M", event.t)))
	if event.kind == LISTED then
		local back = event.count - event.open - (event.sold or 0)
		GameTooltip_AddHighlightLine(GameTooltip, ("Deposit %s. A sale gives it back."):format(Money(event.deposit)), true)
		GameTooltip_AddHighlightLine(GameTooltip, ("Of %d: %d sold, %d came back, %d not heard of since."):format(
			event.count, event.sold or 0, back, event.open), true)
	elseif event.kind == SOLD then
		GameTooltip_AddHighlightLine(GameTooltip, ("To %s"):format(event.other or "several buyers"))
		GameTooltip_AddHighlightLine(GameTooltip, ("%s less the house's cut of %s"):format(Money(event.price), Money(event.cut)), true)
	elseif event.kind == BOUGHT then
		GameTooltip_AddHighlightLine(GameTooltip, ("From %s"):format(event.other or "several sellers"))
	elseif event.deposit then
		GameTooltip_AddHighlightLine(GameTooltip, ("The house kept the deposit of %s."):format(Money(event.deposit)), true)
	else
		GameTooltip_AddHighlightLine(GameTooltip, "It was listed before CraftMargin kept track, so the deposit it lost is not known.", true)
	end
	if event.from then
		GameTooltip_AddDisabledLine(GameTooltip, event.from)
	end
	GameTooltip:Show()
end

local function PeriodLabel(days)
	for _, period in ipairs(PERIODS) do
		if period[1] == days then
			return period[2]
		end
	end
end

local function BuildPeriodMenu(_, root)
	local filter = ns.db.options.history
	for _, period in ipairs(PERIODS) do
		root:CreateRadio(period[2], function()
			return filter.days == period[1]
		end, function()
			filter.days = period[1]
			UI:Refresh(true)
		end)
	end
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.history
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Listings", "listings" },
		{ "Sales", "sales" },
		{ "Purchases", "purchases" },
		{ "Auctions that came back", "returns" },
	}) do
		root:CreateCheckbox(option[1], function()
			return filter[option[2]]
		end, function()
			filter[option[2]] = not filter[option[2]]
			UI:Refresh(true)
		end)
	end

	root:CreateDivider()
	list:AddColumnsMenu(root)
end

local function Build(frame)
	page = CreateFrame("Frame", nil, frame)
	page:SetAllPoints()

	local periodDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	periodDropdown:SetWidth(150)
	periodDropdown:SetPoint("TOPLEFT", 70, -30)
	periodDropdown:SetupMenu(BuildPeriodMenu)

	local searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(170, 20)
	searchBox:SetPoint("LEFT", periodDropdown, "RIGHT", 14, 0)
	searchBox:HookScript("OnTextChanged", function(self)
		local text = self:GetText():lower()
		if text ~= search then
			search = text
			UI:Refresh(true)
		end
	end)

	local ownOnly = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
	ownOnly:SetSize(24, 24)
	ownOnly:SetPoint("LEFT", searchBox, "RIGHT", 12, 0)
	ownOnly.Text:SetText("This character only")
	ownOnly:SetChecked(ns.db.options.history.ownOnly)
	ownOnly:SetScript("OnClick", function(self)
		local checked = self:GetChecked()
		ns.db.options.history.ownOnly = checked
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		UI:Refresh(true)
	end)
	ownOnly:SetScript("OnEnter", function(self)
		W.ShowTip(self, "This character only",
			"Shows only what the character you are playing listed, sold and bought. Untick it for every character of the account.")
	end)
	ownOnly:SetScript("OnLeave", GameTooltip_Hide)

	local options = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT")
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	list = W.CreateList({
		parent = page, inset = inset, columns = COLUMNS, sortKey = "t",
		hidden = function()
			return ns.db.options.hiddenHistoryColumns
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

-- Shows or hides the page inside the window; builds it the first time it is shown.
function History:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function Message(entries)
	if #entries > 0 then
		return nil
	elseif #ns.db.history.events == 0 then
		return "Nothing noted yet.\nA listing is noted when you post it. A sale, a purchase and an auction that came back\nare noted when you take them out of the mailbox."
	end
	return "Nothing matches.\nPick a longer time, clear the search, or tick more under Options."
end

function History:Refresh(resetScroll)
	local filter = ns.db.options.history
	local entries, summary = self:List({
		days = filter.days, ownOnly = filter.ownOnly, listings = filter.listings, sales = filter.sales,
		purchases = filter.purchases, returns = filter.returns, search = search,
	})
	Market:Sort(entries, list.sortKey, list.descending)
	list:SetEntries(entries, resetScroll)
	UI.SetStatus(("%s   |   Sold %s   |   Cut %s   |   Deposits lost %s   |   Bought %s   |   Gain %s"):format(
		PeriodLabel(filter.days), Money(summary.sold), Money(summary.cut), Money(summary.lost), Money(summary.bought),
		SignedMoney(summary.gain)))
	list:SetMessage(Message(entries))
end
