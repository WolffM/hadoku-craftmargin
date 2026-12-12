-- A full scan of the auction house that is open: every auction in it at once
-- (C_AuctionHouse.ReplicateItems, as Auctionator's full scan asks for it), valued the way the
-- hourly scans value a house and kept as prices seen there (Tooltip:SeenAll), so every tab
-- prices with it until a newer price file. An item the house's rows list and the scan found
-- none of to buy out is gone from them. Random-suffix variants and pets are left out, as
-- they are from the rest of what is seen at the auction house.
local _, ns = ...
local Market, Tooltip = ns.Market, ns.Tooltip

local Scan = {}
ns.Scan = Scan

-- The server answers one full scan in 15 minutes, whoever asks for it: Tradewinds or
-- Auctionator. A second within that brings nothing.
local COOLDOWN = 15 * 60
-- How long the server's answer may take before the scan is given up.
local ANSWER_WAIT = 120
-- Auctions read a frame, so that the game does not stall on a house of tens of thousands.
local BATCH = 500
-- How long the items the client has not loaded may take; what is still unloaded then is
-- left as the price file has it.
local LOAD_WAIT = 20
-- Each scan's units listed are kept for the updater, which counts the units that left
-- between them and the hourly scans into sold per day; it keeps 12 hours of scans, as this.
local UNITS_KEPT = 12 * 3600
local UNITS_MAX = 12
-- Caged battle pets: Umbral Market's scans list none, so they could only seem to leave.
local PET_CAGE = 82800

local run -- the scan under way: { house, state, ... }, or nil
local button, ticking

-- When the last full scan was asked for, by Tradewinds or by Auctionator.
local function LastAsked()
	local theirs = Auctionator and Auctionator.SavedState and Auctionator.SavedState.TimeOfLastReplicateScan
	return math.max(ns.db.fullScanAt or 0, tonumber(theirs) or 0)
end

-- Seconds until the server answers another full scan; 0 when it would now.
function Scan:Wait()
	return math.max(0, LastAsked() + COOLDOWN - time())
end

local Update
function Update()
	if not button then
		return
	end
	local wait = Scan:Wait()
	if run then
		button:SetText(run.state == "asked" and "Scanning..." or "Reading...")
		button:Disable()
	elseif wait > 0 then
		button:SetText(("Full scan %dm"):format(math.ceil(wait / 60)))
		button:Disable()
		if not ticking then
			-- Counts down the minutes while the auction house stays open.
			ticking = true
			C_Timer.After(30, function()
				ticking = false
				if button:IsShown() then
					Update()
				end
			end)
		end
	else
		button:SetText("Full scan")
		button:Enable()
	end
end

-- The units of each item a scan found to buy out, as { unit price, units } lots. A stack's
-- unit price is rounded down: a full scan of Blackwater on 2026-12-11, 47 minutes after
-- Umbral Market's, matched its market value for 879 of 919 items, and where the units
-- listed had not changed ours was a copper higher, never lower, while it rounded.
local function Add(found, itemID, link, count, buyout)
	if count and count > 0 and buyout and buyout > 0 then
		local key = Market:LinkKey(itemID, link)
		found[key] = found[key] or {}
		table.insert(found[key], { math.floor(buyout / count), count })
	end
end

-- What a scan found, as prices seen: market value, cheapest unit, units listed and the
-- unit price half of them are under. Plain items only, and none with an auction left
-- unloaded, which would price it on part of what is listed; the items the house's rows
-- list and the scan found none of, as none listed.
local function Seen(found, unsure, house)
	local now, seenItems, priced = time(), {}, 0
	for key, lots in pairs(found) do
		if type(key) == "number" and not unsure[key] then
			table.sort(lots, function(a, b) return a[1] < b[1] end)
			local total = 0
			for _, lot in ipairs(lots) do
				total = total + lot[2]
			end
			local median, counted = nil, 0
			for _, lot in ipairs(lots) do
				counted = counted + lot[2]
				if counted * 2 >= total then
					median = lot[1]
					break
				end
			end
			seenItems[key] = { now, Market.MarketValue(lots, total), lots[1][1], total, median }
			priced = priced + 1
		end
	end
	local gone = 0
	for key in pairs(Market:HousePrices(house) or {}) do
		if type(key) == "number" and not found[key] and not unsure[key] then
			seenItems[key] = { now, 0 }
			gone = gone + 1
		end
	end
	return seenItems, priced, gone
end

-- Saves the units of every item the scan found to buy out, all its variants together as
-- the hourly scans count them, as "<house> <when> id:units,id:units,...". The updater reads
-- these lines out of the saved variables; the newest UNITS_MAX of the last UNITS_KEPT stay.
local function KeepUnits()
	local parts = {}
	for itemID, units in pairs(run.units) do
		parts[#parts + 1] = itemID .. ":" .. units
	end
	local kept, oldest = {}, time() - UNITS_KEPT
	for _, line in ipairs(ns.db.unitScans) do
		local when = tonumber(line:match("^%S+ (%d+) "))
		if when and when > oldest then
			kept[#kept + 1] = line
		end
	end
	kept[#kept + 1] = ("%s %d %s"):format(run.house, run.answeredAt, table.concat(parts, ","))
	while #kept > UNITS_MAX do
		table.remove(kept, 1)
	end
	ns.db.unitScans = kept
end

local function Finish()
	local seenItems, priced, gone = Seen(run.found, run.unsure, run.house)
	Tooltip:SeenAll(run.house, seenItems)
	KeepUnits()
	ns.db.fullScans[run.house] = time()
	local unloaded = 0
	for _ in pairs(run.unsure) do
		unloaded = unloaded + 1
	end
	ns.Print(("full scan of %s auctions: %s items priced, %s gone%s."):format(FormatLargeNumber(run.count),
		FormatLargeNumber(priced), FormatLargeNumber(gone),
		unloaded > 0 and (", %d not loaded, left as they were"):format(unloaded) or ""))
	run = nil
	Update()
end

local function GiveUp(why)
	ns.Print("full scan stopped: " .. why)
	run = nil
	Update()
end

-- An auction whose item the client has loaded: its link tells a variant from the item.
local function ReadAuction(index)
	local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID, hasAllInfo =
		C_AuctionHouse.GetReplicateItemInfo(index)
	if not itemID then
		return
	end
	-- Units are counted by item, which the client knows before it has loaded the item.
	if itemID ~= PET_CAGE and count and count > 0 and buyout and buyout > 0 then
		run.units[itemID] = (run.units[itemID] or 0) + count
	end
	local link = hasAllInfo and C_AuctionHouse.GetReplicateItemLink(index)
	if link then
		Add(run.found, itemID, link, count, buyout)
	else
		run.waiting[itemID] = run.waiting[itemID] or {}
		table.insert(run.waiting[itemID], index)
	end
end

-- Once read, the auctions of items still loading wait for them, a while.
local function AwaitItems()
	if next(run.waiting) == nil then
		Finish()
		return
	end
	run.state, run.loadUntil = "loading", time() + LOAD_WAIT
	for itemID in pairs(run.waiting) do
		C_Item.RequestLoadItemDataByID(itemID)
	end
	local this = run
	local function Check()
		if run ~= this or run.state ~= "loading" then
			return
		end
		if time() < run.loadUntil then
			C_Timer.After(1, Check)
			return
		end
		for itemID in pairs(run.waiting) do
			run.unsure[itemID] = true
		end
		run.waiting = {}
		Finish()
	end
	C_Timer.After(1, Check)
end

local function ReadBatch()
	local this = run
	C_Timer.After(0, function()
		if run ~= this then
			return
		end
		local last = math.min(run.next + BATCH, run.count) - 1
		for index = run.next, last do
			ReadAuction(index)
		end
		run.next = last + 1
		if run.next < run.count then
			ReadBatch()
		else
			AwaitItems()
		end
	end)
end

local events = CreateFrame("Frame")

-- Asks the server for every auction of the house whose auction house is open.
function Scan:Start()
	local house = Tooltip:OpenHouse()
	if not house then
		ns.Print("a full scan needs the auction house open.")
	elseif run then
		ns.Print("a full scan is under way.")
	elseif self:Wait() > 0 then
		ns.Print(("the server allows one full scan in 15 minutes: the next in %d min."):format(
			math.ceil(self:Wait() / 60)))
	else
		ns.db.fullScanAt = time()
		run = { house = house, state = "asked", found = {}, waiting = {}, unsure = {}, units = {}, count = 0,
			next = 0, askedAt = time() }
		events:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
		C_AuctionHouse.ReplicateItems()
		local this = run
		local function Check()
			if run == this and run.state == "asked" then
				if time() - run.askedAt >= ANSWER_WAIT then
					GiveUp("the server sent nothing.")
				else
					C_Timer.After(5, Check)
				end
			end
		end
		C_Timer.After(5, Check)
	end
	Update()
end

events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
events:RegisterEvent("ADDON_LOADED")
-- The first argument: the item loaded, or the addon.
events:SetScript("OnEvent", function(_, event, itemID)
	if event == "REPLICATE_ITEM_LIST_UPDATE" then
		events:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
		if run and run.state == "asked" then
			run.state, run.count = "reading", C_AuctionHouse.GetNumReplicateItems()
			run.answeredAt = time() -- the moment the units are of
			Update()
			ReadBatch()
		end
	elseif event == "ITEM_DATA_LOAD_RESULT" then
		local indexes = run and run.waiting[itemID]
		if indexes then
			run.waiting[itemID] = nil
			for _, index in ipairs(indexes) do
				local _, _, count, _, _, _, _, _, _, buyout = C_AuctionHouse.GetReplicateItemInfo(index)
				local link = C_AuctionHouse.GetReplicateItemLink(index)
				if link then
					Add(run.found, itemID, link, count, buyout)
				else
					run.unsure[itemID] = true
				end
			end
			if run.state == "loading" and next(run.waiting) == nil then
				Finish()
			end
		end
	elseif event == "AUCTION_HOUSE_SHOW" or (event == "ADDON_LOADED" and itemID == "Blizzard_AuctionHouseUI") then
		if Tooltip:OpenHouse() then
			Scan:ShowButton()
		end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		if run then
			GiveUp("the auction house closed before it was read.")
		end
		if button then
			button:Hide()
		end
	end
end)

-- A button of Tradewinds' own under the auction house's bottom right corner: nothing is
-- written into the game's frame. The auction house is the game's own addon, loaded the
-- first time it opens, so the button is made then.
function Scan:ShowButton()
	if not AuctionHouseFrame then
		return
	end
	if not button then
		button = CreateFrame("Button", "TradewindsFullScanButton", UIParent, "UIPanelButtonTemplate")
		button:SetSize(130, 22)
		button:SetPoint("TOPRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", 0, -2)
		button:SetMotionScriptsWhileDisabled(true)
		button:SetScript("OnClick", function()
			Scan:Start()
		end)
		button:SetScript("OnEnter", function(self)
			ns.Widgets.ShowTip(self, "Tradewinds full scan",
				"Every auction in this house at once, priced as the hourly scans are, for every tab "
					.. "until the next price file. The server allows one full scan in 15 minutes.")
		end)
		button:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
	end
	button:Show()
	Update()
end
