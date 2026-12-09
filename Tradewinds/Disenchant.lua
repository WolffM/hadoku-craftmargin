-- The Disenchant tab: gear set beside what disenchanting it is expected to give. Either
-- what the character's auction house lists, to buy and disenchant, or what the account's
-- characters hold, to disenchant or to sell.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, SignedMoney, Percent, PerDay, DASH = W.Money, W.SignedMoney, W.Percent, W.PerDay, W.DASH

local Disenchant = {}
ns.Disenchant = Disenchant

local STATUS_HEIGHT = 26
local BUY, HELD = "buy", "held"
local WEAPON, ARMOR = 2, 4
local UNCOMMON, RARE, EPIC = 2, 3, 4

------------------------------------------------------------------------
-- What disenchanting gives
------------------------------------------------------------------------
-- The game's tables give the brackets (tools/build_sources.py checks they still hold); the
-- materials and their odds are the classic table at warcraft.wiki.gg/wiki/Disenchanting_tables,
-- not confirmed for Forever. Each outcome: { item, chance, fewest, most }, an even chance of
-- each count between.
local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204
local LESSER_MAGIC, GREATER_MAGIC, LESSER_ASTRAL, GREATER_ASTRAL = 10938, 10939, 10998, 11082
local LESSER_MYSTIC, GREATER_MYSTIC, LESSER_NETHER, GREATER_NETHER = 11134, 11135, 11174, 11175
local LESSER_ETERNAL, GREATER_ETERNAL = 16202, 16203
local SMALL_GLIMMERING, LARGE_GLIMMERING, SMALL_GLOWING, LARGE_GLOWING = 10978, 11084, 11138, 11139
local SMALL_RADIANT, LARGE_RADIANT, SMALL_BRILLIANT, LARGE_BRILLIANT, NEXUS = 11177, 11178, 14343, 14344, 20725

-- Odds of dust, essence and shard: armor gives mostly dust, a weapon mostly essence.
local ARMOR_ODDS, WEAPON_ODDS, LATE_WEAPON_ODDS = { 0.75, 0.2, 0.05 }, { 0.2, 0.75, 0.05 }, { 0.22, 0.75, 0.03 }
-- Uncommon gear, by the highest item level of each bracket: dust, essence, the shard (one),
-- and the odds of each for armor and for a weapon.
local UNCOMMON_LOOT = {
	{ 15, { STRANGE, 1, 2 }, { LESSER_MAGIC, 1, 2 }, nil, { 0.8, 0.2, 0 }, { 0.2, 0.8, 0 } },
	{ 20, { STRANGE, 2, 3 }, { GREATER_MAGIC, 1, 2 }, SMALL_GLIMMERING, ARMOR_ODDS, WEAPON_ODDS },
	{ 25, { STRANGE, 4, 6 }, { LESSER_ASTRAL, 1, 2 }, SMALL_GLIMMERING, { 0.75, 0.15, 0.1 }, { 0.15, 0.75, 0.1 } },
	{ 30, { SOUL, 1, 2 }, { GREATER_ASTRAL, 1, 2 }, LARGE_GLIMMERING, ARMOR_ODDS, WEAPON_ODDS },
	{ 35, { SOUL, 2, 5 }, { LESSER_MYSTIC, 1, 2 }, SMALL_GLOWING, ARMOR_ODDS, WEAPON_ODDS },
	{ 40, { VISION, 1, 2 }, { GREATER_MYSTIC, 1, 2 }, LARGE_GLOWING, ARMOR_ODDS, WEAPON_ODDS },
	{ 45, { VISION, 2, 5 }, { LESSER_NETHER, 1, 2 }, SMALL_RADIANT, ARMOR_ODDS, WEAPON_ODDS },
	{ 50, { DREAM, 1, 2 }, { GREATER_NETHER, 1, 2 }, LARGE_RADIANT, ARMOR_ODDS, WEAPON_ODDS },
	{ 55, { DREAM, 2, 5 }, { LESSER_ETERNAL, 1, 2 }, SMALL_BRILLIANT, ARMOR_ODDS, LATE_WEAPON_ODDS },
	{ 60, { ILLUSION, 1, 2 }, { GREATER_ETERNAL, 1, 2 }, LARGE_BRILLIANT, ARMOR_ODDS, LATE_WEAPON_ODDS },
	{ 99, { ILLUSION, 2, 5 }, { GREATER_ETERNAL, 2, 3 }, LARGE_BRILLIANT, ARMOR_ODDS, LATE_WEAPON_ODDS },
}
-- Rare gear: one shard; past item level 55, a Nexus Crystal one time in 200.
local RARE_LOOT = {
	{ 25, { { SMALL_GLIMMERING, 1, 1, 1 } } },
	{ 30, { { LARGE_GLIMMERING, 1, 1, 1 } } },
	{ 35, { { SMALL_GLOWING, 1, 1, 1 } } },
	{ 40, { { LARGE_GLOWING, 1, 1, 1 } } },
	{ 45, { { SMALL_RADIANT, 1, 1, 1 } } },
	{ 50, { { LARGE_RADIANT, 1, 1, 1 } } },
	{ 55, { { SMALL_BRILLIANT, 1, 1, 1 } } },
	{ 99, { { LARGE_BRILLIANT, 0.995, 1, 1 }, { NEXUS, 0.005, 1, 1 } } },
}
-- Epic gear, item level 40 and up.
local EPIC_LOOT = {
	{ 45, { { SMALL_RADIANT, 1, 2, 4 } } },
	{ 50, { { LARGE_RADIANT, 1, 2, 4 } } },
	{ 55, { { SMALL_BRILLIANT, 1, 2, 4 } } },
	{ 60, { { NEXUS, 1, 1, 1 } } },
	{ 99, { { NEXUS, 1, 1, 2 } } },
}
local LOWEST = { [UNCOMMON] = 5, [RARE] = 5, [EPIC] = 40 }

local noDisenchant = Tradewinds_Sources and Tradewinds_Sources.noDisenchant or {}

local function Bracket(loot, level)
	for _, bracket in ipairs(loot) do
		if level <= bracket[1] then
			return bracket
		end
	end
end

-- What one disenchant of gear of this quality and item level gives.
local function Outcomes(quality, weapon, level)
	if quality == UNCOMMON then
		local bracket = Bracket(UNCOMMON_LOOT, level)
		local odds = weapon and bracket[6] or bracket[5]
		local outcomes = {
			{ bracket[2][1], odds[1], bracket[2][2], bracket[2][3] },
			{ bracket[3][1], odds[2], bracket[3][2], bracket[3][3] },
		}
		if bracket[4] then
			outcomes[3] = { bracket[4], odds[3], 1, 1 }
		end
		return outcomes
	end
	return Bracket(quality == RARE and RARE_LOOT or EPIC_LOOT, level)[2]
end

-- Enchanting skill needed: 1 for uncommon gear to item level 20, then 25 more for every five
-- levels from 21, up to 225 (warcraft.wiki.gg/wiki/Disenchanting).
local function SkillFor(quality, level)
	if level <= 20 and quality == UNCOMMON then
		return 1
	end
	return math.min(225, 25 + 25 * math.max(0, math.ceil((level - 25) / 5)))
end

-- Quality, class and item level of an item: from the data, else from the game. The fourth
-- value is true while the game is still loading it. What the data shows is not gear, or is
-- below uncommon, needs no level.
local function GearOf(itemID)
	local level, class = Market:ItemLevel(itemID), Market:ItemClass(itemID)
	local quality = class and Market:ItemQuality(itemID)
	if level or (class and ((class ~= WEAPON and class ~= ARMOR) or quality < UNCOMMON)) then
		return quality, class, level or 0
	end
	local _, _, quality, gameLevel, _, _, _, _, _, _, _, class = C_Item.GetItemInfo(itemID)
	if not gameLevel then
		C_Item.RequestLoadItemDataByID(itemID)
		return nil, nil, nil, true
	end
	return quality, class, gameLevel
end

-- What disenchanting an item gives, and the skill it needs; nil for what cannot be
-- disenchanted, with true while the game is still loading what would tell.
function Disenchant:Of(itemID)
	if noDisenchant[itemID] then
		return nil
	end
	local quality, class, level, loading = GearOf(itemID)
	if loading then
		return nil, nil, true
	end
	if (class ~= WEAPON and class ~= ARMOR) or not LOWEST[quality] or level < LOWEST[quality] then
		return nil
	end
	return Outcomes(quality, class == WEAPON, level), SkillFor(quality, level), false, level
end

-- What one unit of a material brings in the house after the cut and deposit, at today's
-- price or its usual one, whichever is less; at its price of the past when none is listed.
-- nil when the house has no price for it. The second value is true while the deposit loads.
local function MaterialValue(houseKey, item)
	local row = Market:HouseListings(houseKey)[item] or (Market:HousePast(houseKey) or {})[item]
	local price = row and (row[1] or row[2])
	if not price then
		return nil, false
	end
	local usual = Market:UsualIn(houseKey, item)
	price = usual and math.min(price, usual) or price
	local deposit = Market:DepositIn(item, 1, false)
	return price * (1 - Market:CutIn(false)) - (deposit or 0), deposit == nil
end

-- What a disenchant is worth in a house: each outcome's chance times its average count
-- times what the material brings. Returns the value, the outcomes with what each brings
-- ({ item, chance, fewest, most, each }), whether a material had no price (counted as
-- nothing), and whether a deposit is still loading.
function Disenchant:Value(houseKey, outcomes)
	local value, priced, unpriced, waiting = 0, {}, false, false
	for index, outcome in ipairs(outcomes) do
		local each, loading = MaterialValue(houseKey, outcome[1])
		waiting = waiting or loading
		unpriced = unpriced or each == nil
		value = value + outcome[2] * (outcome[3] + outcome[4]) / 2 * (each or 0)
		priced[index] = { outcome[1], outcome[2], outcome[3], outcome[4], each }
	end
	return value, priced, unpriced, waiting
end

-- The character's Enchanting skill, or nil without Enchanting.
function Disenchant:Skill()
	return ns.ProfessionSkill("enchanting")
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- What one held unit brings sold: at auction after the cut and deposit, at today's price
-- or its usual one, whichever is less; or at a vendor, if that pays more.
local function SaleValue(houseKey, entry)
	local auction
	if entry.price then
		local price = entry.usual and math.min(entry.price, entry.usual) or entry.price
		auction = price * (1 - Market:CutIn(false)) - (Market:DepositIn(entry.item, 1, false) or 0)
	end
	local vendor = ns.GetVendorSellPrice(entry.item)
	if auction and vendor then
		return math.max(auction, vendor), vendor > auction
	end
	return auction or vendor, auction == nil and vendor ~= nil
end

-- Gear that can be disenchanted, that passes the filter: listed in the character's house
-- (source "buy") or held by the account's characters ("held"). nil when the house has no
-- prices. The second value is true while the game is still loading items it needs.
-- filter: source, gain (only a gain), canDisenchant (only what the character's skill
-- allows), search (lower case, may be "").
function Disenchant:List(filter)
	local houseKey = ns.Holdings:House()
	local listings = houseKey and Market:HouseListings(houseKey)
	if not listings then
		return nil, false
	end
	local skill = self:Skill() or 0
	local basis = ns.db.options.basis
	local entries, waiting = {}, false
	local function Add(key, fields)
		local itemID = Market:SplitKey(key)
		local outcomes, needs, loading, level = self:Of(itemID)
		waiting = waiting or loading == true
		if not outcomes then
			return
		end
		local entry = fields
		entry.key, entry.item, entry.link, entry.name = key, itemID, Market:ListingLink(key), Market:ListingName(key)
		entry.level, entry.skill = level, needs
		local unpriced, loadingDeposit
		entry.value, entry.outcomes, unpriced, loadingDeposit = self:Value(houseKey, outcomes)
		entry.unpriced = unpriced
		waiting = waiting or loadingDeposit
		entry.gain = entry.price and entry.value - entry.price
		entry.margin = entry.gain and entry.price > 0 and entry.gain / entry.price or nil
		if (not filter.gain or (entry.gain or entry.value) > 0)
			and (not filter.canDisenchant or needs <= skill)
			and (filter.search == "" or entry.name:lower():find(filter.search, 1, true)) then
			entries[#entries + 1] = entry
		end
	end
	if filter.source == HELD then
		local held = ns.Holdings:List({ bags = true, unpriced = true, search = "" })
		for _, item in ipairs(held or {}) do
			local price, atVendor = SaleValue(houseKey, item)
			Add(item.key, { price = price, atVendor = atVendor, units = item.held, holders = item.holders, sold = item.sold })
		end
	else
		for key, row in pairs(listings) do
			Add(key, { price = row[basis] or row[1], units = row[4] or 0, sold = row[5] })
		end
	end
	return entries, waiting
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list
local search = ""

local COLUMNS = {
	{ key = "name", label = "Item", width = 170, left = true },
	{ key = "level", label = "iLvl", width = 40, tip = "Item level." },
	{ key = "skill", label = "Skill", width = 44, tip = "Enchanting needed." },
	{ key = "price", label = "Price", width = 76, tip = "Buy price. Held: what one sells for after the cut." },
	{ key = "value", label = "Disenchant", width = 76, tip = "Expected materials, after the cut." },
	{ key = "gain", label = "Gain", width = 76, tip = "Disenchant less price." },
	{ key = "margin", label = "Margin", width = 50, tip = "Gain over price." },
	{ key = "units", label = "Units", width = 50, tip = "Listed. Held: held." },
	{ key = "sold", label = "Sold", width = 50, tip = "Sold per day in your house." },
}

local function FillRow(cells, entry)
	cells[1]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[2]:SetText(tostring(entry.level))
	cells[3]:SetText(tostring(entry.skill))
	cells[4]:SetText(Money(entry.price))
	cells[5]:SetText(Money(entry.value))
	cells[6]:SetText(entry.gain and SignedMoney(entry.gain) or DASH)
	cells[7]:SetText(Percent(entry.margin))
	cells[8]:SetText(FormatLargeNumber(entry.units))
	cells[9]:SetText(PerDay(entry.sold))
end

local function Line(text)
	GameTooltip_AddHighlightLine(GameTooltip, text, true)
end

local function Count(fewest, most)
	return fewest == most and tostring(fewest) or ("%d-%d"):format(fewest, most)
end

local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.link or entry.item)
	GameTooltip_AddBlankLineToTooltip(GameTooltip)
	for _, outcome in ipairs(entry.outcomes) do
		if outcome[2] > 0 then
			Line(("%g%% %s x%s: %s"):format(outcome[2] * 100, Market:ItemName(outcome[1]), Count(outcome[3], outcome[4]),
				outcome[5] and Money(outcome[5]) .. " each" or "no price"))
		end
	end
	Line(("Disenchant %s, needs Enchanting %d"):format(Money(entry.value), entry.skill))
	if entry.atVendor then
		Line(("Vendor pays %s"):format(Money(entry.price)))
	end
	GameTooltip:Show()
end

local function SourceLabel(source)
	return source == HELD and "What you hold" or "Buy to disenchant"
end

local function BuildSourceMenu(_, root)
	local filter = ns.db.options.disenchant
	for _, source in ipairs({ BUY, HELD }) do
		root:CreateRadio(SourceLabel(source), function()
			return filter.source == source
		end, function()
			filter.source = source
			UI:Refresh(true)
		end)
	end
end

local function BuildOptionsMenu(_, root)
	local filter = ns.db.options.disenchant
	UI.AddPriceOptions(root, "Buy price")
	root:CreateDivider()
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Only a gain", "gain" },
		{ "Only what you can disenchant", "canDisenchant" },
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

	local sourceDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	sourceDropdown:SetWidth(180)
	sourceDropdown:SetPoint("TOPLEFT", 70, -30)
	sourceDropdown:SetupMenu(BuildSourceMenu)

	local searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(170, 20)
	searchBox:SetPoint("LEFT", sourceDropdown, "RIGHT", 14, 0)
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
		parent = page, inset = inset, columns = COLUMNS, sortKey = "gain",
		hidden = function()
			return ns.db.options.hiddenDisenchantColumns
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
			UI.ShowItemLink(entry.item, entry.name)
		end,
		shop = function(entry)
			return ns.db.options.disenchant.source == HELD and {} or { { entry.name } }
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
end

-- Shows or hides the page inside the window; builds it the first time it is shown.
function Disenchant:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function Message(entries)
	if not ns.Holdings:House() then
		return "No faction yet, so no auction house."
	elseif not entries then
		return ("No prices for %s · %s yet.\n/reload, wait two minutes, then /reload again.")
			:format(ns.RealmsLabel(), ns.FACTION_LABEL[ns.home.faction])
	elseif #entries == 0 then
		return "Nothing matches.\nClear the search or loosen Options."
	end
end

local function UpdateStatus()
	local houseKey = ns.Holdings:House()
	local house = houseKey and Market:House(houseKey)
	if not house then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	local skill = Disenchant:Skill()
	UI.SetStatus(("%s · %s   |   %s   |   %s"):format(ns.RealmsLabel(), ns.FACTION_LABEL[ns.home.faction],
		skill and ("Enchanting %d"):format(skill) or "No Enchanting", UI.PricesAge(house)))
end

-- Recompute the list. Returns true while the game is still loading items it needs: the
-- window then redraws when they arrive.
function Disenchant:Refresh(resetScroll)
	local filter = ns.db.options.disenchant
	local entries, waiting = self:List({
		source = filter.source, gain = filter.gain, canDisenchant = filter.canDisenchant, search = search,
	})
	Market:Sort(entries or {}, list.sortKey, list.descending)
	list:SetEntries(entries or {}, resetScroll)
	UpdateStatus()
	list:SetMessage(Message(entries))
	return waiting
end
