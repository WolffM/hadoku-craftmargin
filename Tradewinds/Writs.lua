-- The Writs tab: what each Craftsman's Writ costs to fill. A writ is a crafting order: it
-- starts a quest to take one crafted item (200 for ammunition) to a customer, for
-- reputation with the supply faction and a little gold. Since the hotfixes of 2026-12-08
-- every writ can be done once per character, and three of them complete "Special
-- Deliveries" for 4000 reputation. The tab sets the writ's price beside the price of what it
-- asks for, bought or crafted, and what the two come to for each thousand reputation.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, DASH = W.Money, W.DASH

local Writs = {}
ns.Writs = Writs

-- writ item -> { item, count, quest, npc, place, tier }, from AllTheThings (Sources.lua).
local writs = Tradewinds_Sources and Tradewinds_Sources.writs or {}

local STATUS_HEIGHT = 26
local TIERS = { "Journeyman", "Expert", "Artisan" }
-- What a writ's quest rewards, by tier, as the hotfix notes of 2026-12-08 give it: the
-- reputation, and the most gold ("up to").
local REWARD = {
	Journeyman = { rep = 175, gold = 10000 },
	Expert = { rep = 225, gold = 25000 },
	Artisan = { rep = 300, gold = 60000 },
}
-- "Special Deliveries" asks for this many writs.
local SPECIAL_DELIVERIES = 3

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- What one unit costs to buy in the house now: its cheapest buyout, else its market value.
local function BuyPrice(listings, itemID)
	local row = listings[itemID]
	return row and (row[2] or row[1])
end

-- What one unit costs to make, by its cheapest recipe, with reagents at what a vendor asks
-- or their cheapest buyout: { each, recipe }, or nil when no recipe has every price.
local function MakeCost(listings, itemID)
	local best
	for _, recipe in ipairs(Market:RecipesMaking(itemID)) do
		local total = 0
		for _, reagent in ipairs(recipe.reagents) do
			local price = ns.GetVendorBuyPrice(reagent[1]) or BuyPrice(listings, reagent[1])
			if not price then
				total = nil
				break
			end
			total = total + price * reagent[2]
		end
		if total and (not best or total / recipe.made < best.each) then
			best = { each = total / recipe.made, recipe = recipe }
		end
	end
	return best
end

local function Done(questID)
	return C_QuestLog.IsQuestFlaggedCompleted ~= nil and C_QuestLog.IsQuestFlaggedCompleted(questID) == true
end

-- Every writ, priced in this character's faction's house, that passes the filter; nil when
-- the house has no prices. filter: tier (nil for any), notDone (leave out what this character
-- has done), listed (only writs on the auction house now), search (lower case, may be "").
function Writs:List(filter)
	local houseKey = ns.Holdings:House()
	local listings = houseKey and Market:HouseListings(houseKey)
	if not listings then
		return nil
	end
	local entries = {}
	for writ, order in pairs(writs) do
		local row, item = listings[writ], order.item
		local reward = REWARD[order.tier] or {}
		local entry = {
			key = writ, writ = writ, item = item, count = order.count, quest = order.quest, npc = order.npc,
			place = order.place, tier = order.tier, rep = reward.rep, gold = reward.gold,
			name = Market:ItemName(item), writPrice = row and (row[2] or row[1]), writsListed = row and row[4] or 0,
			itemPrice = BuyPrice(listings, item), itemListed = listings[item] and listings[item][4] or 0,
			done = Done(order.quest) and 1 or nil, -- a number, so the column sorts
		}
		local make = MakeCost(listings, item)
		entry.craft, entry.recipe = make and make.each, make and make.recipe
		local each = entry.itemPrice and entry.craft and math.min(entry.itemPrice, entry.craft) or entry.itemPrice or entry.craft
		entry.fill = each and each * order.count
		entry.total = entry.writPrice and entry.fill and entry.writPrice + entry.fill
		entry.perRep = entry.total and entry.rep and entry.total * 1000 / entry.rep
		if (not filter.tier or entry.tier == filter.tier)
			and (not filter.notDone or not entry.done)
			and (not filter.listed or entry.writPrice ~= nil)
			and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)) then
			entries[#entries + 1] = entry
		end
	end
	return entries
end

-- The writs "Special Deliveries" would take most cheaply: the three with the lowest total
-- that this character has not done, and what they come to; nil if fewer than three have one.
function Writs:Cheapest(entries)
	local open = {}
	for _, entry in ipairs(entries) do
		if entry.total and not entry.done then
			open[#open + 1] = entry
		end
	end
	if #open < SPECIAL_DELIVERIES then
		return nil
	end
	table.sort(open, function(a, b)
		return a.total < b.total
	end)
	local total = 0
	for index = 1, SPECIAL_DELIVERIES do
		total = total + open[index].total
	end
	return total
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list
local search = ""

local COLUMNS = {
	{ key = "name", label = "Writ for", width = 136, left = true },
	{ key = "tier", label = "Tier", width = 70,
		tip = "Journeyman writs need no level, Expert writs level 20, Artisan writs level 35." },
	{ key = "writPrice", label = "Writ", width = 66, tip = "The cheapest writ on your auction house now." },
	{ key = "writsListed", label = "Listed", width = 48, tip = "Writs on the auction house now." },
	{ key = "itemPrice", label = "Item", width = 66, tip = "The cheapest unit of the item the writ asks for, on the auction house now." },
	{ key = "craft", label = "Craft", width = 66,
		tip = "What one costs to make by its cheapest recipe, with the reagents at their cheapest buyout or what a vendor asks." },
	{ key = "fill", label = "Fill", width = 66,
		tip = "What filling the writ costs: the units it asks for, bought or crafted, whichever is cheaper." },
	{ key = "total", label = "Total", width = 70, tip = "The writ and its fill." },
	{ key = "rep", label = "Rep", width = 44, tip = "Reputation the writ's quest gives: 175, 225 or 300 by tier. It also pays up to 1g, 2g 50s or 6g." },
	{ key = "perRep", label = "Per 1k rep", width = 70, tip = "The total for each thousand reputation." },
	{ key = "done", label = "Done", width = 40, tip = "Whether this character has done the writ. Each can be done once." },
	{ key = "place", label = "Turn in", width = 108, tip = "Where the customer is." },
}

local function FillRow(cells, entry)
	local name = W.ColoredItemName(entry.item, entry.name)
	cells[1]:SetText(entry.count > 1 and ("%d x %s"):format(entry.count, name) or name)
	cells[2]:SetText(entry.tier or DASH)
	cells[3]:SetText(Money(entry.writPrice))
	cells[4]:SetText(entry.writsListed > 0 and tostring(entry.writsListed) or DASH)
	cells[5]:SetText(Money(entry.itemPrice))
	cells[6]:SetText(Money(entry.craft))
	cells[7]:SetText(Money(entry.fill))
	cells[8]:SetText(Money(entry.total))
	cells[9]:SetText(entry.rep and tostring(entry.rep) or DASH)
	cells[10]:SetText(Money(entry.perRep))
	cells[11]:SetText(entry.done and GREEN_FONT_COLOR:WrapTextInColorCode("Yes") or "")
	cells[12]:SetText(entry.place or DASH)
end

local function Line(text)
	GameTooltip_AddHighlightLine(GameTooltip, text, true)
end

local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.item)
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	GameTooltip_AddNormalLine(GameTooltip, Market:ItemName(entry.writ))
	Line(entry.writPrice and ("The cheapest of %d on the auction house costs %s."):format(entry.writsListed, Money(entry.writPrice))
		or "None on the auction house now.")
	Line(("It asks for %d %s: %s each on the auction house, %d listed."):format(entry.count, entry.name,
		Money(entry.itemPrice), entry.itemListed))
	if entry.recipe then
		Line(("Made by %s for %s each."):format(entry.recipe.name, Money(entry.craft)))
		local offer = Market:CraftOffer(entry.item)
		if offer then
			Line(("%s can make it."):format(table.concat(offer.who, ", ")))
		end
	end
	local who = entry.npc and ns.NPCName(entry.npc)
	if who or entry.place then
		Line(("Turn it in to %s%s."):format(who or "the customer", entry.place and (" in " .. entry.place) or ""))
	end
	if entry.rep then
		Line(("Rewards %d reputation and up to %s."):format(entry.rep, Money(entry.gold)))
	end
	if entry.done then
		GameTooltip_AddColoredLine(GameTooltip, "This character has done it.", GREEN_FONT_COLOR, true)
	end
	GameTooltip:Show()
end

-- The writ, and its fill as the Fill column costs it: the items themselves when buying them
-- is no dearer than making them, else the reagents to make them.
local function Shopping(entry)
	local wanted = { W.ShoppingItem(entry.writ, 1) }
	if entry.recipe and entry.craft and (not entry.itemPrice or entry.craft < entry.itemPrice) then
		for _, item in ipairs(W.ReagentsToBuy(entry.recipe, math.ceil(entry.count / entry.recipe.made))) do
			wanted[#wanted + 1] = item
		end
	else
		wanted[#wanted + 1] = { entry.name, entry.count }
	end
	return wanted
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.writs
	root:CreateTitle("Tier")
	for _, tier in ipairs({ false, unpack(TIERS) }) do
		root:CreateRadio(tier or "Any tier", function()
			return (filter.tier or false) == tier
		end, function()
			filter.tier = tier or nil
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Only what this character has not done", "notDone" },
		{ "Only writs on the auction house", "listed" },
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

	local searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(200, 20)
	searchBox:SetPoint("TOPLEFT", 76, -32)
	searchBox:HookScript("OnTextChanged", function(self)
		local text = self:GetText():lower()
		if text ~= search then
			search = text
			UI:Refresh(true)
		end
	end)

	local options = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
	options:SetText("Options")
	options:SetPoint("TOPRIGHT", -12, -32)
	options:SetupMenu(BuildOptionsMenu)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT")
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	list = W.CreateList({
		parent = page, inset = inset, columns = COLUMNS, sortKey = "perRep",
		hidden = function()
			return ns.db.options.hiddenWritsColumns
		end,
		item = function(entry)
			return entry.item
		end,
		fill = FillRow,
		tooltip = ShowTooltip,
		rightClick = function(entry)
			UI.ShowItemLink(entry.writ)
		end,
		shop = Shopping,
		onSort = function()
			UI:Refresh(true)
		end,
	})
	-- The cheapest reputation first.
	list.descending = false
end

-- Shows or hides the page inside the window; builds it the first time it is shown.
function Writs:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function Message(entries)
	if not ns.Holdings:House() then
		return "This character has no faction yet, so it has no auction house to watch."
	elseif not next(writs) then
		return "This copy of Tradewinds has no list of Craftsman's Writs."
	elseif not entries then
		return ("No auction prices for %s · %s yet.\nType /reload so the price updater learns about this auction house,\nwait for its next run (up to two minutes), then /reload again.")
			:format(ns.RealmsLabel(), ns.FACTION_LABEL[ns.home.faction])
	elseif #entries == 0 then
		return "Nothing matches.\nClear the search, or loosen the filters under Options."
	end
end

local function UpdateStatus(entries)
	local houseKey = ns.Holdings:House()
	local house = houseKey and Market:House(houseKey)
	if not house or not entries then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	local cheapest = Writs:Cheapest(entries)
	UI.SetStatus(("%s · %s   |   %d |4writ:writs;%s   |   %s"):format(ns.RealmsLabel(), ns.FACTION_LABEL[ns.home.faction],
		#entries, cheapest and ("; the three cheapest not done: %s"):format(Money(cheapest)) or "", UI.PricesAge(house)))
end

function Writs:Refresh(resetScroll)
	local filter = ns.db.options.writs
	local entries = self:List({ tier = filter.tier, notDone = filter.notDone, listed = filter.listed, search = search })
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus(entries)
	list:SetMessage(Message(entries))
end
