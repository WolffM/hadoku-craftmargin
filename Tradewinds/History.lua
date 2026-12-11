-- The History tab: what this account's characters put up for auction and what came of
-- it, with what they bought there, crafted, disenchanted and stocked crates with. A listing
-- is noted when it is posted, a craft, a disenchant or a stocked crate when it is made. A sale, a purchase and an auction that came back are
-- noted when they are taken out of the mailbox: only the mail says what happened.
-- Trades.lua reads these events as trades: each sale against what its units cost.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, SignedMoney, ShortMoney, ShortSignedMoney = W.Money, W.SignedMoney, W.ShortMoney, W.ShortSignedMoney

local History = {}
ns.History = History

local STATUS_HEIGHT = 26
local LISTED, SOLD, BOUGHT, EXPIRED, CANCELLED, CRAFTED = "listed", "sold", "bought", "expired", "cancelled", "crafted"
local MAILED, DISENCHANTED, STOCKED, VENDORED = "mailed", "disenchanted", "stocked", "vendored"
local MAIL_SLOTS = 16         -- attachments a mail can hold
local MAIL_LASTS = 30 * 86400 -- how long an auction house's mail waits in the mailbox
-- An auction runs two days at most and its mail waits thirty, so a listing older than
-- this has nothing more to come.
local SETTLED_AFTER = 33 * 86400
History.SETTLED_AFTER = SETTLED_AFTER
-- Crafts of one recipe by one character this close together make one event.
local CRAFTS_RUN_TOGETHER = 60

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
--                       (units not heard of since), sold (units of it sold), house
--                       (faction of the house, nil before it was noted), hours (its length)
--   sold                price (paid by the buyer, for all), cut, other (the buyer), from
--   bought              price (for all), other (the seller), from
--   expired, cancelled  deposit (lost; nil for a listing never seen), from
--   sold                also usual (what one usually went for in that house, then)
--   crafted             crafts, spell, last (when the last of them was made), reagents:
--                       { item, units a craft, what one would have cost to buy then }
--   mailed              postage (this attachment's share of what the mail cost), to
--   disenchanted        got: { item, units, what one would have cost to buy then } a
--                       material it gave; nil when its loot was not seen
--   stocked             crate (the Waylaid Crate's item id), crateName: the goods a crate
--                       was filled with, gone from the bags; inferred (true when the event
--                       was added to the history afterwards, from what was bought)
------------------------------------------------------------------------
local posting -- what was last asked to be posted, until the house says it is up
local posted  -- the listing that came of it, while more auctions of the same post may follow
local made    -- how many auctions of that post the house has made so far

-- item: where the item is, as the game's sell screen hands it to the house. duration: the
-- game's 1, 2 or 3 for the lengths a house offers. The auctioneer's faction is the house's;
-- Blackwater's belong to none.
local function Posting(item, count, bid, buyout, deposit, duration)
	posting, posted, made = nil, nil, nil
	if not deposit then
		return
	end
	local itemID = C_Item.GetItemID(item)
	local key = Market:LinkKey(itemID, C_Item.GetItemLink(item))
	local faction = (UnitFactionGroup("npc") or ""):lower()
	posting = {
		who = UnitGUID("player"), kind = LISTED, key = key, name = C_Item.GetItemName(item) or Market:ListingName(key),
		count = count, open = count, each = buyout, bid = bid, deposit = deposit,
		house = ns.FACTION_LABEL[faction] and faction or "neutral", hours = Market.DURATIONS[duration],
	}
end

-- An item that does not stack into one auction: `count` auctions of one, each at these prices.
local function OnPostItem(item, duration, count, bid, buyout)
	Posting(item, count, bid, buyout,
		C_Item.DoesItemExist(item) and C_AuctionHouse.CalculateItemDeposit(item, duration, count), duration)
end

-- A commodity: one auction of `count` units.
local function OnPostCommodity(item, duration, count, each)
	Posting(item, count, nil, each,
		C_Item.DoesItemExist(item) and C_AuctionHouse.CalculateCommodityDeposit(C_Item.GetItemID(item), duration, count),
		duration)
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
-- Mail sent: its postage is a cost of the goods it carries, as when a Blackwater flip
-- hands them to another character.
------------------------------------------------------------------------
local sending -- a mail with attachments on its way, until the server takes or refuses it

local function OnSendMail(recipient)
	sending = nil
	local items = {}
	for index = 1, ATTACHMENTS_MAX_SEND do
		local name, itemID, _, count = GetSendMailItem(index)
		if itemID then
			items[#items + 1] = { key = Market:LinkKey(itemID, GetSendMailItemLink(index)), name = name, count = count }
		end
	end
	if #items > 0 then
		-- The game's price of a mail counts the gold sent with it; the postage is the rest.
		sending = { items = items, price = GetSendMailPrice() - (GetSendMailMoney() or 0), to = recipient }
	end
end

-- The server took the mail: each attachment carries its share of the postage, and that
-- share is what the Blackwater tab counts on from here on.
local function Sent()
	local mail = sending
	sending = nil
	if not mail or mail.price <= 0 then
		return
	end
	local share = mail.price / #mail.items
	ns.db.postage = share
	for _, item in ipairs(mail.items) do
		table.insert(ns.db.history.events, {
			t = time(), who = UnitGUID("player"), kind = MAILED, key = item.key, name = item.name, count = item.count,
			postage = share, to = mail.to,
		})
	end
	Changed()
end

------------------------------------------------------------------------
-- Crafts
------------------------------------------------------------------------
-- What a reagent would have cost to buy: at a vendor or in the character's own auction
-- house, whichever is less; nil when neither has it.
local function ReagentValue(itemID)
	local vendor = ns.GetVendorBuyPrice(itemID)
	local auction = Market:PriceIn(ns.HouseKey(ns.home.faction), itemID)
	if vendor and auction then
		return math.min(vendor, auction)
	end
	return vendor or auction
end

local function OnSpellcast(unit, spellID)
	if unit ~= "player" or (issecretvalue and issecretvalue(spellID)) then
		return
	end
	local recipe = Market:RecipeOfSpell(spellID)
	if not recipe then
		return
	end
	ns.NoteKnownRecipe(spellID)
	local events, now, who = ns.db.history.events, time(), UnitGUID("player")
	local last = events[#events]
	if last and last.kind == CRAFTED and last.who == who and last.spell == spellID
		and now - last.last <= CRAFTS_RUN_TOGETHER then
		last.crafts, last.count, last.last = last.crafts + 1, last.count + recipe.made, now
	else
		local reagents = {}
		for index, reagent in ipairs(recipe.reagents) do
			reagents[index] = { reagent[1], reagent[2], ReagentValue(reagent[1]) }
		end
		events[#events + 1] = {
			t = now, last = now, who = who, kind = CRAFTED, key = recipe.product, name = Market:ItemName(recipe.product),
			count = recipe.made, crafts = 1, spell = spellID, reagents = reagents,
		}
	end
	Changed()
end

------------------------------------------------------------------------
-- Disenchants
-- The spell names no item. The one it is cast on is the gear the game locks in the bags
-- while it casts; what it gave is what the loot window holds right after.
------------------------------------------------------------------------
local DISENCHANT = 13262       -- the spell
local LOOT_COMES_WITHIN = 10   -- seconds from a disenchant to its loot window
local TRACE_KEPT = 40          -- lines of the disenchant trace kept in the saved file
local before                   -- the disenchantable gear in the bags as a disenchant began
local aimed                    -- the gear the game locked for it, when it did: { key, name }
local pending                  -- a disenchant done whose gear is not known yet: { t, before, got }
local looting                  -- the last disenchant's event, until its loot is read

-- A short record of casts and loot windows in the saved file, so a disenchant that was not
-- noted can be traced afterwards.
local function Trace(text)
	local trace = ns.db.disenchantTrace or {}
	ns.db.disenchantTrace = trace
	trace[#trace + 1] = date("%H:%M:%S ") .. text
	while #trace > TRACE_KEPT do
		table.remove(trace, 1)
	end
end

-- The spell by its number, or by its name should Forever's cast carry another number.
local function SpellName(spellID)
	local spells = rawget(_G, "C_Spell")
	return spells and spells.GetSpellName and spellID and spells.GetSpellName(spellID) or nil
end
local function IsDisenchant(spellID)
	if spellID == DISENCHANT then
		return true
	end
	local name = SpellName(spellID)
	return name ~= nil and name == SpellName(DISENCHANT)
end

-- The gear in the bags that could be disenchanted: key -> { count, name }, and the gear of
-- it the game has locked.
local function BagGear()
	local gear, locked = {}, nil
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID then
				local outcomes, _, loading = ns.Disenchant:Of(info.itemID)
				if outcomes or loading then
					-- The link names a variant with its suffix.
					local key = Market:LinkKey(info.itemID, info.hyperlink)
					local name = info.hyperlink and info.hyperlink:match("|h%[(.-)%]|h")
						or info.itemName or Market:ItemName(info.itemID)
					local held = gear[key] or { count = 0, name = name }
					held.count = held.count + (info.stackCount or 1)
					gear[key] = held
					if info.isLocked and not locked then
						locked = { key = key, name = name }
					end
				end
			end
		end
	end
	return gear, locked
end

-- The gear of `then` the bags hold fewer of now: { key, name }, or nil.
local function Gone(gearThen)
	local now = BagGear()
	for key, held in pairs(gearThen or {}) do
		if (now[key] and now[key].count or 0) < held.count then
			return { key = key, name = held.name }
		end
	end
end

local function Noted(gear, t, got)
	local events = ns.db.history.events
	looting = { t = t, who = UnitGUID("player"), kind = DISENCHANTED, key = gear.key, name = gear.name, count = 1, got = got }
	events[#events + 1] = looting
	if got then
		looting = nil
	end
	Trace("noted " .. gear.name .. (got and " with its loot" or ""))
	Changed()
end

local function OnDisenchant(event)
	if event == "UNIT_SPELLCAST_START" then
		-- A new disenchant: the loot of one before it that never showed is not coming.
		looting, pending = nil, nil
		before, aimed = BagGear()
		Trace(("cast begins, %s locked"):format(aimed and aimed.name or "nothing"))
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local gear = aimed or Gone(before)
		if gear then
			Noted(gear, time())
		elseif before then
			pending = { t = time(), before = before }
			Trace("cast done, the gear not yet known")
		else
			Trace("cast done, its start not seen")
		end
		before, aimed = nil, nil
	else
		Trace(event:sub(16):lower())
		before, aimed = nil, nil
	end
end

-- The game locked an item: the gear a disenchant is on, when it was not locked yet as
-- the cast began.
local function OnItemLocked()
	if before and not aimed then
		aimed = select(2, BagGear())
	end
end

-- The bags changed or a loot window opened: a disenchant whose gear was not known yet is
-- noted once its gear has left the bags.
local function Resolve()
	if not pending then
		return
	end
	if time() - pending.t > LOOT_COMES_WITHIN then
		Trace("gave up: no gear left the bags")
		pending = nil
		return
	end
	local gear = Gone(pending.before)
	if gear then
		local done = pending
		pending = nil
		Noted(gear, done.t, done.got)
	end
end

-- A loot window: what the last disenchant gave, when it came right after.
local function OnLoot()
	Resolve()
	local target = looting or pending
	if not target or target.got or time() - target.t > LOOT_COMES_WITHIN then
		return
	end
	local got = {}
	for slot = 1, GetNumLootItems() do
		local link = GetLootSlotLink(slot)
		local itemID = link and tonumber(link:match("|Hitem:(%d+)"))
		if itemID then
			local _, _, units = GetLootSlotInfo(slot)
			got[#got + 1] = { itemID, units or 1, ReagentValue(itemID) }
		end
	end
	if got[1] then
		target.got = got
		Trace(("loot of %d kinds read"):format(#got))
		if target == looting then
			looting = nil
			Changed()
		end
	end
end

------------------------------------------------------------------------
-- Stocked crates
-- A Waylaid Crate is filled by using it, then clicking the goods: its Stock Crate spell,
-- one spell for each crate, which names neither. The crate is the one in the bags whose use
-- is the spell cast (C_Item.GetItemSpell), looked for as the cast is sent, while the crate
-- is still there. The goods are what of its fills the bags hold fewer of after the cast.
------------------------------------------------------------------------
local STOCK_COMES_WITHIN = 10 -- seconds from the cast to the goods leaving the bags
local stocking                -- a crate's cast: { cast, crate, fills, before, t (once done) }

-- The bag counts of some items: item id -> units.
local function BagCounts(items)
	local held = {}
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID and items[info.itemID] then
				held[info.itemID] = (held[info.itemID] or 0) + (info.stackCount or 1)
			end
		end
	end
	return held
end

-- The crate in the bags whose use is a spell, and what fills it; nil for any other spell.
local function CrateOf(spellID)
	local crates = Tradewinds_Sources and Tradewinds_Sources.crates
	if not crates then
		return nil
	end
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local crate = info and info.itemID and crates[info.itemID]
			if crate and select(2, C_Item.GetItemSpell(info.itemID)) == spellID then
				return info.itemID, crate.fills
			end
		end
	end
end

-- The goods gone from the bags since the cast was sent, once they are: noted, and the cast
-- forgotten. Of several fills gone, the one gone by as many units as the crate takes.
local function Stocked()
	local wanted = {}
	for _, fill in ipairs(stocking.fills) do
		wanted[fill[1]] = fill[2]
	end
	local now, goods, gone = BagCounts(wanted), nil, 0
	for item, count in pairs(stocking.before) do
		local less = count - (now[item] or 0)
		if less > 0 and (not goods or less == wanted[item] and gone ~= wanted[goods]) then
			goods, gone = item, less
		end
	end
	if not goods then
		return
	end
	local events = ns.db.history.events
	events[#events + 1] = {
		t = stocking.t, who = UnitGUID("player"), kind = STOCKED, key = goods, name = Market:ItemName(goods), count = gone,
		crate = stocking.crate, crateName = Market:ItemName(stocking.crate),
	}
	stocking = nil
	Changed()
end

local function OnStockCast(event, castGUID, spellID)
	if event == "UNIT_SPELLCAST_SENT" then
		local crate, fills = CrateOf(spellID)
		stocking = nil
		if crate then
			local wanted = {}
			for _, fill in ipairs(fills) do
				wanted[fill[1]] = true
			end
			stocking = { cast = castGUID, crate = crate, fills = fills, before = BagCounts(wanted) }
		end
	elseif stocking and not stocking.t and stocking.cast == castGUID then
		if event == "UNIT_SPELLCAST_SUCCEEDED" then
			stocking.t = time()
			Stocked()
		else
			stocking = nil
		end
	end
end

-- The bags changed: a crate stocked whose goods were still in the bags as it was done.
local function ResolveStock()
	if stocking and stocking.t then
		if time() - stocking.t > STOCK_COMES_WITHIN then
			stocking = nil
		else
			Stocked()
		end
	end
end

------------------------------------------------------------------------
-- Vendors
-- A merchant's buyback list holds what the character last sold to vendors, up to 12, the
-- newest last. It lasts the session: a /reload keeps it, a logout empties it. What is on
-- it and was not when last read was sold; what went while nothing new came was bought
-- back. The list as last read is saved by character, so a /reload notes nothing twice,
-- and forgotten at login. Only items the history has seen before are noted, so grey junk
-- stays out.
------------------------------------------------------------------------
local merchantOpen = false

local function ReadBuyback()
	local list = {}
	for index = 1, GetNumBuybackItems() do
		local name, _, price, count = GetBuybackItemInfo(index)
		local link = GetBuybackItemLink(index)
		local itemID = link and tonumber(link:match("item:(%d+)"))
		if name and itemID and price then
			list[#list + 1] = { key = Market:LinkKey(itemID, link), name = name, count = count or 1, price = price }
		end
	end
	return list
end

local function Same(a, b)
	return a.key == b.key and a.count == b.count and a.price == b.price
end

-- Removes from `from` the entries `list` holds too, one for one; returns the rest.
local function Without(list, from)
	local rest, used = {}, {}
	for _, entry in ipairs(list) do
		local found = false
		for index, other in ipairs(from) do
			if not used[index] and Same(entry, other) then
				used[index], found = true, true
				break
			end
		end
		if not found then
			rest[#rest + 1] = entry
		end
	end
	return rest
end

-- Whether the history has an event of the item, or one that gave it.
local function Known(key)
	for _, event in ipairs(ns.db.history.events) do
		if event.key == key then
			return true
		end
		for _, item in ipairs(event.got or {}) do
			if item[1] == key then
				return true
			end
		end
	end
	return false
end

local function ReadVendor()
	local who, saved = UnitGUID("player"), ns.db.history.buyback
	local before, now = saved[who] or {}, ReadBuyback()
	if #now == 0 and #before > 0 then
		return -- not read yet, more likely than everything bought back
	end
	local sold, gone = Without(now, before), Without(before, now)
	local events = ns.db.history.events
	for _, entry in ipairs(sold) do
		if Known(entry.key) then
			events[#events + 1] = { t = time(), who = who, kind = VENDORED, key = entry.key, name = entry.name,
				count = entry.count, price = entry.price }
		end
	end
	if #sold == 0 then
		for _, entry in ipairs(gone) do
			for index = #events, 1, -1 do
				local event = events[index]
				if event.kind == VENDORED and event.who == who and Same(event, entry) then
					table.remove(events, index)
					break
				end
			end
		end
	end
	saved[who] = now
	if #sold > 0 or #gone > 0 then
		Changed()
	end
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

-- The key of the house an auction house's mail came from, by the name it signs with:
-- the character's own when the name does not say.
function History.MailHouse(from)
	local faction = from and ((from:find("Blackwater") and "neutral") or (from:find("Horde") and "horde")
		or (from:find("Alliance") and "alliance"))
	return ns.HouseKey(faction or ns.home.faction)
end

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

-- How far apart the end of a listing and the mail of its expired auction may be.
local ENDS_WITHIN = 15 * 60

-- When a listing's length runs out. One noted before lengths were is taken for the longest.
local function Ends(listing)
	return listing.t + (listing.hours or Market.DURATIONS[#Market.DURATIONS]) * 3600
end

-- Takes units off this character's listings of an item that are still up. A mail comes of
-- a listing that was up when it was sent (sent: the mail's time): an expired auction's of
-- one whose length ran out then, a sale's of one asking its price. Those go first, the
-- oldest first; then any listing up when the mail was sent; then any still open. A listing
-- whose units were never heard of again would otherwise take what came of later ones, and
-- leave those up. A sale is counted on its listing; an auction that came back is charged
-- its share of the deposit.
local function Settle(event, units, each, sent)
	local now = time()
	local function UpWhenSent(listing)
		return listing.t <= sent + ENDS_WITHIN and Ends(listing) + ENDS_WITHIN >= sent
	end
	local function Take(fits)
		for _, listing in ipairs(ns.db.history.events) do
			if units == 0 then
				return
			end
			if listing.kind == LISTED and listing.open > 0 and listing.who == event.who
				and now - listing.t < SETTLED_AFTER
				and (listing.name == event.name or (event.key ~= nil and listing.key == event.key))
				and fits(listing) then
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
	if event.kind == EXPIRED then
		Take(function(listing)
			return math.abs(Ends(listing) - sent) <= ENDS_WITHIN
		end)
	elseif each then
		Take(function(listing)
			return listing.each == each and UpWhenSent(listing)
		end)
		Take(function(listing)
			return listing.each == each
		end)
	end
	Take(UpWhenSent)
	Take(function()
		return true
	end)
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
		Settle(event, units, mail.kind == SOLD and mail.price / mail.count or nil, mail.t)
	end
	-- A sale's mail names the item and no more.
	event.key = event.key or Market:ItemNamed(event.name)
	if mail.kind == SOLD and event.key and not event.usual then
		event.usual = Market:UsualIn(History.MailHouse(event.from), event.key)
	end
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

-- One version took Auctionator's posting history over as listings. It says nothing of
-- a deposit or of what came of a post, so no fee or gain could be read off: those rows
-- are dropped.
local function DropAuctionatorListings()
	local history = ns.db.history
	local kept = {}
	for _, event in ipairs(history.events) do
		if event.from ~= "Auctionator" then
			kept[#kept + 1] = event
		end
	end
	history.events, history.importedBefore = kept, nil
end

-- Postage noted before it left out gold sent along with the goods is far above what any
-- other mail cost: such a share goes back to the smallest share noted, and so does the
-- postage the Blackwater tab counts on.
local POSTAGE_FAR_ABOVE = 10
local function RepairPostage()
	local least
	for _, event in ipairs(ns.db.history.events) do
		if event.kind == MAILED and event.postage > 0 and (not least or event.postage < least) then
			least = event.postage
		end
	end
	if not least then
		return
	end
	for _, event in ipairs(ns.db.history.events) do
		if event.kind == MAILED and event.postage > least * POSTAGE_FAR_ABOVE then
			event.postage = least
		end
	end
	if ns.db.postage and ns.db.postage > least * POSTAGE_FAR_ABOVE then
		ns.db.postage = least
	end
end

-- What the account has up in a house, as far as is known: itemID -> units. A listing counts
-- until its units are heard of again (sold, expired, cancelled) or its length runs out. One
-- noted before houses and lengths were is taken as the character's own house, for the
-- longest length.
local function IsUp(event, houseKey, now)
	local longest = Market.DURATIONS[#Market.DURATIONS]
	return event.kind == LISTED and event.key ~= nil and event.open > 0 and now - event.t < (event.hours or longest) * 3600
		and ns.HouseKey(event.house or ns.home.faction) == houseKey
end

function History:Up(houseKey)
	local now, up = time(), {}
	for _, event in ipairs(ns.db.history.events) do
		if IsUp(event, houseKey, now) then
			local itemID = Market:SplitKey(event.key)
			up[itemID] = (up[itemID] or 0) + event.open
		end
	end
	return up
end

-- The listings of one item that History:Up counts, the newest first.
function History:UpListings(houseKey, itemID)
	local now, found = time(), {}
	for _, event in ipairs(ns.db.history.events) do
		if IsUp(event, houseKey, now) and Market:SplitKey(event.key) == itemID then
			table.insert(found, 1, event)
		end
	end
	return found
end

-- What every listing still up, in both houses, would bring at its price after the house's
-- cut. A name search narrows it to the items it finds.
function History:UpWorth(search)
	local now, worth = time(), 0
	for _, event in ipairs(ns.db.history.events) do
		local faction = event.house or ns.home.faction
		if event.each and IsUp(event, ns.HouseKey(faction), now)
			and (not search or search == "" or (event.name or ""):lower():find(search, 1, true)) then
			worth = worth + event.open * event.each * (1 - Market:CutIn(faction == "neutral"))
		end
	end
	return worth
end

-- Starts keeping track.
function History:Watch()
	RepairPostage()
	DropAuctionatorListings()
	if not (EXPIRED_SUBJECT and CANCELLED_SUBJECT) then
		ns.Print("can't read returned-auction mail here, so expired and cancelled auctions won't be noted.")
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
	hooksecurefunc("SendMail", OnSendMail)

	local watcher = CreateFrame("Frame")
	for _, event in ipairs({
		"AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE",
		"AUCTION_MULTISELL_FAILURE", "AUCTION_HOUSE_CLOSED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
		"UNIT_SPELLCAST_SUCCEEDED", "MAIL_SEND_SUCCESS", "MAIL_FAILED",
		"UNIT_SPELLCAST_START", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED", "ITEM_LOCK_CHANGED",
		"UNIT_SPELLCAST_SENT",
		"LOOT_READY", "LOOT_OPENED", "BAG_UPDATE_DELAYED",
		"MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "PLAYER_ENTERING_WORLD",
	}) do
		watcher:RegisterEvent(event)
	end
	-- A cast's payload is unit, cast, spell; UNIT_SPELLCAST_SENT's is unit, target, cast, spell.
	watcher:SetScript("OnEvent", function(_, event, created, second, spellID, fourth)
		if event == "UNIT_SPELLCAST_SENT" then
			if created == "player" and not (issecretvalue and issecretvalue(fourth)) then
				OnStockCast(event, spellID, fourth)
			end
			return
		end
		if event:find("^UNIT_SPELLCAST_") and created == "player" and not (issecretvalue and issecretvalue(spellID)) then
			OnStockCast(event, second, spellID)
		end
		if event:find("^UNIT_SPELLCAST_") and created == "player" and IsDisenchant(spellID) then
			OnDisenchant(event)
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			OnSpellcast(created, spellID)
		elseif event:find("^UNIT_SPELLCAST_") then
			return
		elseif event == "ITEM_LOCK_CHANGED" then
			OnItemLocked()
		elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
			OnLoot()
		elseif event == "BAG_UPDATE_DELAYED" then
			Resolve()
			ResolveStock()
			if merchantOpen then
				ReadVendor()
			end
		elseif event == "PLAYER_ENTERING_WORLD" then
			if created then
				ns.db.history.buyback[UnitGUID("player")] = nil
			end
		elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
			merchantOpen = true
			ReadVendor()
		elseif event == "MERCHANT_CLOSED" then
			merchantOpen = false
		elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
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
		elseif event == "MAIL_SEND_SUCCESS" then
			Sent()
		elseif event == "MAIL_FAILED" then
			sending = nil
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
local VIEWS = { { "trades", "Trades" }, { "events", "Every event" } }
local PERIODS = { { 1, "Last 24 hours" }, { 7, "Last 7 days" }, { 30, "Last 30 days" }, { 0, "All time" } }
local KIND_LABEL = {
	[LISTED] = "Listed", [SOLD] = "Sold", [BOUGHT] = "Bought", [EXPIRED] = "Expired", [CANCELLED] = "Cancelled", [CRAFTED] = "Crafted",
	[MAILED] = "Mailed", [DISENCHANTED] = "Disenchanted", [STOCKED] = "Stocked", [VENDORED] = "Vendored",
}
-- The option that shows each kind of event.
local SHOWN_BY = {
	[LISTED] = "listings", [SOLD] = "sales", [BOUGHT] = "purchases", [EXPIRED] = "returns", [CANCELLED] = "returns", [CRAFTED] = "crafts",
	[MAILED] = "mail", [DISENCHANTED] = "disenchants", [STOCKED] = "crafts", [VENDORED] = "sales",
}

-- The events that pass the filter, each as a row, and what they add up to:
-- { sold, cut, lost (deposits), bought, postage, gain }.
-- filter: days (0 for all), ownOnly (only the character played), listings, sales,
-- purchases, returns (expired and cancelled), crafts (stocked crates too), mail,
-- disenchants, search (lower case, may be ""). A craft, a disenchant or a stocked crate adds
-- nothing to the sums: the Trades view sets it against what came of it.
function History:List(filter)
	local since = filter.days > 0 and time() - filter.days * 86400 or 0
	local own = UnitGUID("player")
	local entries, summary = {}, { sold = 0, cut = 0, lost = 0, bought = 0, postage = 0 }
	for _, event in ipairs(ns.db.history.events) do
		if event.t >= since and filter[SHOWN_BY[event.kind]] and (not filter.ownOnly or event.who == own)
			and (filter.search == "" or event.name:lower():find(filter.search, 1, true)) then
			local name, fullName = ns.Holdings:Names(event.who)
			local entry = {
				event = event, t = event.t, kind = event.kind, name = event.name, count = event.count,
				item = event.key and Market:SplitKey(event.key), link = event.key and Market:ListingLink(event.key),
				who = name or UNKNOWN, fullName = fullName or UNKNOWN,
			}
			if event.kind == LISTED then
				entry.each = event.each or event.bid
				entry.total = entry.each and entry.each * event.count
				entry.fee = event.deposit
			elseif event.kind == SOLD then
				entry.each, entry.total, entry.fee = event.price / event.count, event.price, event.cut
				entry.gain = event.price - event.cut
				summary.sold, summary.cut = summary.sold + event.price, summary.cut + event.cut
			elseif event.kind == VENDORED then
				entry.each, entry.total, entry.gain = event.price / event.count, event.price, event.price
				summary.sold = summary.sold + event.price
			elseif event.kind == BOUGHT then
				entry.each, entry.total, entry.gain = event.price / event.count, event.price, -event.price
				summary.bought = summary.bought + event.price
			elseif event.kind == MAILED then
				entry.fee, entry.gain = event.postage, -event.postage
				summary.postage = summary.postage + event.postage
			elseif event.kind ~= CRAFTED and event.kind ~= DISENCHANTED and event.kind ~= STOCKED then
				entry.fee, entry.gain = event.deposit, event.deposit and -event.deposit
				summary.lost = summary.lost + (event.deposit or 0)
			end
			entries[#entries + 1] = entry
		end
	end
	summary.gain = summary.sold - summary.cut - summary.lost - summary.bought - summary.postage
	return entries, summary
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local search = ""

local COLUMNS = {
	{ key = "name", label = "Item", width = 256, left = true },
	{ key = "t", label = "When", width = 96,
		tip = "When listed, or when its mail arrived." },
	{ key = "kind", label = "What", width = 72,
		tip = "Listed, Sold, Vendored, Bought, Expired, Cancelled, Crafted, Disenchanted, Stocked (a crate) or Mailed. Auction mail is noted when you open it." },
	{ key = "who", label = "By", width = 84, tip = "The character." },
	{ key = "count", label = "Units", width = 48 },
	{ key = "each", label = "Each", width = 60,
		tip = "Price of one." },
	{ key = "total", label = "Total", width = 60, tip = "Price of all, before the cut." },
	{ key = "fee", label = "Fee", width = 60,
		tip = "Cut of a sale, a lost deposit, or postage. For a listing, the deposit paid." },
	{ key = "gain", label = "Gain", width = 64,
		tip = "Change to your gold." },
}

local KIND_COLOR = { [LISTED] = GRAY_FONT_COLOR, [CRAFTED] = GRAY_FONT_COLOR, [DISENCHANTED] = GRAY_FONT_COLOR, [STOCKED] = GRAY_FONT_COLOR, [SOLD] = GREEN_FONT_COLOR, [VENDORED] = GREEN_FONT_COLOR, [EXPIRED] = RED_FONT_COLOR, [CANCELLED] = RED_FONT_COLOR }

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
	cells[6]:SetText(ShortMoney(entry.each))
	cells[7]:SetText(ShortMoney(entry.total))
	cells[8]:SetText(ShortMoney(entry.fee))
	cells[9]:SetText(ShortSignedMoney(entry.gain))
end

-- The item, then what the columns have no room for.
-- A tooltip line of a name and an amount, the amount on the right.
local function Pair(left, right)
	GameTooltip_AddColoredDoubleLine(GameTooltip, left, right, HIGHLIGHT_FONT_COLOR, HIGHLIGHT_FONT_COLOR, false)
end

-- Only what the row does not show already.
local function ShowTooltip(row, entry)
	local event = entry.event
	if entry.item then
		UI.ShowItemTooltip(row, entry.link or entry.item)
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
	else
		GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, entry.name)
	end
	if event.kind == LISTED then
		GameTooltip_AddHighlightLine(GameTooltip, ("%d sold, %d back, %d up"):format(event.sold or 0,
			event.count - event.open - (event.sold or 0), event.open))
	elseif event.kind == SOLD then
		Pair("Buyer", event.other or "several")
	elseif event.kind == BOUGHT then
		Pair("Seller", event.other or "several")
	elseif event.kind == CRAFTED then
		for _, reagent in ipairs(event.reagents) do
			local units = reagent[2] * event.crafts
			Pair(("%s x%d"):format(Market:ItemName(reagent[1]), units),
				reagent[3] and SignedMoney(-Round(units * reagent[3])) or W.DASH)
		end
	elseif event.kind == DISENCHANTED then
		for _, item in ipairs(event.got or {}) do
			Pair(("%s x%d"):format(Market:ItemName(item[1]), item[2]), Money(Round(item[2] * item[3])))
		end
		if not event.got then
			GameTooltip_AddDisabledLine(GameTooltip, "Not seen")
		end
	elseif event.kind == STOCKED then
		GameTooltip_AddHighlightLine(GameTooltip, event.crateName or Market:ItemName(event.crate))
		if event.inferred then
			GameTooltip_AddDisabledLine(GameTooltip, "Added by hand")
		end
	elseif event.kind == MAILED then
		Pair("To", event.to or UNKNOWN)
	elseif not event.deposit then
		GameTooltip_AddDisabledLine(GameTooltip, "Deposit unknown")
	end
	if event.from then
		GameTooltip_AddDisabledLine(GameTooltip, event.from)
	end
	GameTooltip:Show()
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

local function BuildViewMenu(_, root)
	local filter = ns.db.options.history
	for _, view in ipairs(VIEWS) do
		root:CreateRadio(view[2], function()
			return filter.view == view[1]
		end, function()
			filter.view = view[1]
			UI:Refresh(true)
		end)
	end
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.history
	if filter.view == "trades" then
		ns.Trades:AddOptions(root)
		return
	end
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Listings", "listings" },
		{ "Sales", "sales" },
		{ "Purchases", "purchases" },
		{ "Auctions that came back", "returns" },
		{ "Crafts and crates", "crafts" },
		{ "Disenchants", "disenchants" },
		{ "Mail postage", "mail" },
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

local eventsFrame, ownOnly, viewDropdown

local function Build(frame)
	page = CreateFrame("Frame", nil, frame)
	page:SetAllPoints()

	viewDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	viewDropdown:SetWidth(120)
	viewDropdown:SetPoint("TOPLEFT", 70, -30)
	viewDropdown:SetupMenu(BuildViewMenu)

	local periodDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	periodDropdown:SetWidth(130)
	periodDropdown:SetPoint("LEFT", viewDropdown, "RIGHT", 10, 0)
	periodDropdown:SetupMenu(BuildPeriodMenu)

	local searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(150, 20)
	searchBox:SetPoint("LEFT", periodDropdown, "RIGHT", 14, 0)
	searchBox:HookScript("OnTextChanged", function(self)
		local text = self:GetText():lower()
		if text ~= search then
			search = text
			UI:Refresh(true)
		end
	end)

	ownOnly = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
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
			"Untick for the whole account.")
	end)
	ownOnly:SetScript("OnLeave", GameTooltip_Hide)

	local options = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT")
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT + ns.Trades.BREAKDOWN_HEIGHT + 4)

	local breakdownInset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	breakdownInset:SetPoint("TOPLEFT", inset, "BOTTOMLEFT", 0, -4)
	breakdownInset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	eventsFrame = CreateFrame("Frame", nil, page)
	eventsFrame:SetAllPoints()
	list = W.CreateList({
		parent = eventsFrame, inset = inset, columns = COLUMNS, sortKey = "t",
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
	ns.Trades:Build(page, inset)
	ns.Trades:BuildBreakdown(page, breakdownInset)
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
		return "Nothing noted yet.\nListings and crafts are noted as you make them; sales and returns when you open the mail."
	end
	return "Nothing matches.\nPick a longer time, clear the search or tick more Options."
end

function History:Refresh(resetScroll)
	local filter = ns.db.options.history
	local trades = filter.view == "trades"
	viewDropdown:GenerateMenu() -- a click in the breakdown can open the Trades view
	eventsFrame:SetShown(not trades)
	ownOnly:SetShown(not trades)
	ns.Trades:SetShown(trades)
	ns.Trades:RefreshBreakdown({ days = filter.days, search = search })
	if trades then
		ns.Trades:Refresh({ days = filter.days, search = search }, resetScroll)
		return
	end
	local entries, summary = self:List({
		days = filter.days, ownOnly = filter.ownOnly, listings = filter.listings, sales = filter.sales,
		purchases = filter.purchases, returns = filter.returns, crafts = filter.crafts, mail = filter.mail, search = search,
	})
	Market:Sort(entries, list.sortKey, list.descending)
	list:SetEntries(entries, resetScroll)
	UI.SetStatus(("Sold %s   |   Bought %s   |   Gain %s"):format(Money(summary.sold), Money(summary.bought),
		SignedMoney(summary.gain)))
	list:SetMessage(Message(entries))
end
