-- Tradewinds: which trades are worth making in WoW: Forever.
-- Core: saved settings, which auction house this character uses, game lookups.
local ADDON, ns = ...

ns.CREDIT = "Data by Umbral Market"
ns.HOME = "https://umbralmarket.com/forever"
ns.SOURCES_CREDIT = "Recipe sources from AllTheThings"

BINDING_HEADER_TRADEWINDS = "Tradewinds"
BINDING_NAME_TRADEWINDS_TOGGLE = "Show or hide Tradewinds"

local OPTION_DEFAULTS = {
	basis = 1,              -- 1 market value, 2 lowest buyout, 3 median listing
	duration = 24,          -- auction length in hours for the deposit; 0 leaves the deposit out
	craftReagents = true,   -- cost a reagent as crafted when that is cheaper than buying it
	hideUnpriced = true,
	sellsDaily = false,     -- only recipes whose product sells at least once a day
	knownOnly = false,
	auctionHouse = "auto",  -- auto (this character's faction), alliance, horde, neutral
	itemTooltip = true,     -- an item's usual price and what crafting it costs, in its tooltip
	buyWarning = true,      -- warn in the auction house before buying far above either
	writsTab = false,       -- the Writs & Crates tab, switched on under Options > AddOns or by /tw writs
	twinkTab = false,       -- the Twink tab, likewise, or by /tw twink
	minimapButton = false,  -- a button on the minimap's edge, likewise, or by /tw minimap
	minimapAngle = 225,     -- where on the edge, in degrees counterclockwise from its right
}

-- The Blackwater tab's own.
local TRANSFER_DEFAULTS = {
	direction = "away", -- any, home (buy in the character's house) or away (buy at Blackwater)
	profitable = true,
	sellsDaily = false, -- only what sells at least once a day in the house it is to be sold in
	unlisted = true,    -- also what the house it is to be sold in has none of right now
}

-- The Holdings tab's own.
local SPECULATION_DEFAULTS = {
	cheaperThan = 1000, -- copper: only reagents that usually go for less; 0 for any price
	notYet = false,     -- only what is not spiking now
	wave = false,       -- only reagents of what is spiking now
	craftable = false,  -- only what a character of the account knows a recipe for
	busy = true,        -- only what crafters use 100 or more of a day
	room = true,        -- only what crafters can pay twice the usual price for; else any rise
}

-- The Writs tab's own; with no tier, every tier shows.
local WRITS_DEFAULTS = {
	notDone = true,     -- leave out what this character has done
	listed = false,     -- only writs on the auction house now
}

-- The Crates tab's own; with no tier, every tier shows.
local CRATES_DEFAULTS = {
	listed = false,     -- only crates on the auction house now
}

-- The Disenchant tab's own.
local DISENCHANT_DEFAULTS = {
	source = "buy",        -- "buy": what the house lists; "held": what the account's characters hold
	gain = true,           -- only what disenchanting gains on
	canDisenchant = false, -- only what the character's Enchanting allows
}

-- The Twink tab's own. class, role and cap stay nil until chosen: the character's
-- class, its usual role, and the bracket of its level.
local TWINK_DEFAULTS = {
	view = "gear",    -- "gear", or "consumables"
	bestOnly = true,  -- only the best of each slot, or of each kind of consumable
	upgrades = false, -- only what scores above what the character wears
	professions = true, -- gear that needs a profession only when the character played has it, at that skill
}

-- The Crafting tab's Advance page: which recipes the cheapest way up may use.
local ADVANCE_DEFAULTS = {
	learnedOnly = false, -- only what the character knows
	buyRecipes = true,   -- also recipes taught by an item, counting the item's price
	useHoldings = false, -- the account's own reagents, at what selling them would net
	holdingsOwnOnly = false, -- of them, only this character's bags and bank
}

local HOLDINGS_DEFAULTS = {
	aboveUsual = false, -- only what is priced above its usual price
	falling = false,    -- only what has been falling steadily
	sellsDaily = false,
	bags = true,        -- count what is in bags too, not only in banks
	unpriced = false,   -- also what nobody is selling right now
	ownOnly = false,    -- only what the character played holds, not the others' nor the account's
}

local REGION_BY_ID = { [1] = "us", [3] = "eu" }
local RULESET_LABEL = { pve = "PvE", pvp = "PvP", rp = "Roleplay", rppvp = "Roleplay PvP" }
local FACTION_LABEL = { alliance = "Alliance", horde = "Horde", neutral = "Blackwater" }
ns.FACTION_LABEL = FACTION_LABEL

-- Skill line of each profession, to find the ones this character has.
local PROFESSION_BY_SKILL_LINE = {
	[171] = "alchemy", [164] = "blacksmithing", [185] = "cooking", [333] = "enchanting",
	[202] = "engineering", [129] = "first-aid", [356] = "fishing", [182] = "herbalism",
	[165] = "leatherworking", [186] = "mining", [393] = "skinning", [197] = "tailoring",
}

function ns.Print(text)
	print("|cffffd100Tradewinds|r " .. text)
end

------------------------------------------------------------------------
-- Which auction house
------------------------------------------------------------------------
-- Forever groups auction houses by region and realm ruleset, with one house
-- each for Alliance, Horde and the neutral Blackwater.
local function IsRuleActive(name)
	local rule = Enum and Enum.GameRule and Enum.GameRule[name]
	return rule ~= nil and C_GameRules.IsGameRuleActive(rule)
end

local function DetectHome()
	local region = REGION_BY_ID[GetCurrentRegion()] or (GetCVar("portal") or ""):lower()
	local pvp, rp = IsRuleActive("PvPRuleset"), IsRuleActive("RPRuleset")
	local ruleset = (pvp and rp and "rppvp") or (pvp and "pvp") or (rp and "rp") or "pve"
	local faction = (UnitFactionGroup("player") or ""):lower()
	if not FACTION_LABEL[faction] then
		faction = "neutral"
	end
	return { region = region, ruleset = ruleset, faction = faction }
end

-- "A" or "H": whose vendors and quests the character can use.
function ns.PlayerSide()
	local faction = UnitFactionGroup("player")
	return (faction == "Alliance" and "A") or (faction == "Horde" and "H") or nil
end

-- An NPC's name. The client has no table of them: it asks the server through a tooltip,
-- so the first call for an NPC returns nil and TOOLTIP_DATA_UPDATE follows. The second
-- value says whether an answer is still to come.
local NAME_ATTEMPTS = 5
local nameAttempts = {}
function ns.NPCName(npcID)
	local known = ns.db.npcNames[npcID]
	if known then
		return known, false
	end
	local attempts = nameAttempts[npcID] or 0
	if not C_TooltipInfo or attempts >= NAME_ATTEMPTS then
		return nil, false
	end
	nameAttempts[npcID] = attempts + 1
	local data = C_TooltipInfo.GetHyperlink(("unit:Creature-0-0-0-0-%d-0000000000"):format(npcID))
	local name = data and data.lines and data.lines[1] and data.lines[1].leftText
	if not name or (issecretvalue and issecretvalue(name)) or name == "" or name == RETRIEVING_DATA or name == UNKNOWN then
		return nil, true
	end
	ns.db.npcNames[npcID] = name
	return name, false
end

-- A quest's title; nil with true while the game is fetching it (QUEST_DATA_LOAD_RESULT follows).
local questsRequested = {}
function ns.QuestTitle(questID)
	local title = C_QuestLog.GetTitleForQuestID(questID)
	if title and title ~= "" then
		return title, false
	end
	if questsRequested[questID] then
		return nil, false
	end
	questsRequested[questID] = true
	C_QuestLog.RequestLoadQuestByID(questID)
	return nil, true
end

-- Whether the character has a standing with a faction: 4 Neutral to 8 Exalted. nil when
-- the game does not say, as for the other side's factions.
function ns.HasStanding(factionID, standing)
	local data = C_Reputation.GetFactionDataByID(factionID)
	if not data then
		return nil
	end
	return data.reaction >= standing
end

function ns.CurrencyHeld(currencyID)
	local info = C_CurrencyInfo.GetCurrencyInfo(currencyID)
	return info and info.quantity
end

function ns.ActiveFaction()
	local choice = ns.db.options.auctionHouse
	return choice == "auto" and ns.home.faction or choice
end

-- The key of one of this realm's three houses: "us-rppvp-alliance".
function ns.HouseKey(faction)
	return ("%s-%s-%s"):format(ns.home.region, ns.home.ruleset, faction)
end

function ns.ActiveHouseKey()
	return ns.HouseKey(ns.ActiveFaction())
end

-- "US · Roleplay PvP": the realms that share this character's auction houses.
function ns.RealmsLabel()
	return ("%s · %s"):format(ns.home.region:upper(), RULESET_LABEL[ns.home.ruleset] or ns.home.ruleset)
end

function ns.ActiveHouseLabel()
	return ("%s · %s"):format(ns.RealmsLabel(), FACTION_LABEL[ns.ActiveFaction()])
end

-- The price updater reads these keys from SavedVariables to know which houses to fetch:
-- the character's own and the one recipes are costed in. Blackwater comes with either.
function ns.RememberActiveHouse()
	ns.db.houses[ns.ActiveHouseKey()] = time()
	ns.db.houses[ns.HouseKey(ns.home.faction)] = time()
end

------------------------------------------------------------------------
-- Game lookups
------------------------------------------------------------------------
-- What a vendor pays for an item; the auction deposit is a share of it.
-- Returns nil while the client is still loading the item.
local sellPriceThisSession = {}
function ns.GetVendorSellPrice(itemID)
	local price = sellPriceThisSession[itemID]
	if price then
		return price
	end
	price = select(11, C_Item.GetItemInfo(itemID))
	if price then
		sellPriceThisSession[itemID] = price
		ns.db.vendorSell[itemID] = price
		return price
	end
	C_Item.RequestLoadItemDataByID(itemID)
	return ns.db.vendorSell[itemID]
end

-- What a vendor charges for a reagent or a recipe, per unit: seen at a merchant by this
-- addon or by Auctionator, else the usual price of the common vendor reagents.
function ns.GetVendorBuyPrice(itemID)
	local seen = ns.db.vendorBuy[itemID]
	if seen then
		return seen
	end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and api.GetVendorPriceByItemID then
		local ok, price = pcall(api.GetVendorPriceByItemID, ADDON, itemID)
		if ok and type(price) == "number" and price > 0 then
			return price
		end
	end
	return ns.VENDOR_REAGENTS[itemID]
end

-- The shopping list that right-clicking a row in the window fills: Auctionator's of this
-- name, or Tradewinds' own where Auctionator is not loaded.
ns.SHOPPING_LIST = "Tradewinds"

-- Auctionator's shopping list API, when one new enough for these calls is loaded.
local function AuctionatorShopping()
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	return api and api.CreateShoppingList and api.ConvertToSearchString and api or nil
end

-- Whether right-clicking a row has a shopping list to fill, the option aside: Auctionator's,
-- or Tradewinds' own Shopping page, which is there only without Auctionator.
function ns.HasShoppingList()
	return AuctionatorShopping() ~= nil or ns.AuctionPages:Wanted()
end

-- Makes the shopping list ns.SHOPPING_LIST hold just these items: wanted = { { name, count,
-- item id }, ... }, count nil when any amount will do, the id optional. Whatever the list
-- held before is cleared. Returns whether it made the list, whether a search started, and
-- whose list it is ("Auctionator's ", or "" for Tradewinds' own).
-- In Auctionator each is an exact search by name; with the auction house open, its
-- Shopping tab opens and searches them at once (MultiSearchAdvanced, which Auctionator
-- allows only then), as its own temporary list. Tradewinds' own Shopping page opens and
-- searches its list the same way.
function ns.SetShoppingList(wanted)
	if not ns.HasShoppingList() then
		return false
	end
	local api = AuctionatorShopping()
	if not api then
		ns.Shopping:SetList(ns.SHOPPING_LIST, wanted)
		return true, ns.Shopping:Open(ns.SHOPPING_LIST), ""
	end
	local terms, strings = {}, {}
	for index, want in ipairs(wanted) do
		terms[index] = { searchString = want[1], isExact = true, quantity = want[2] }
		strings[index] = api.ConvertToSearchString(ADDON, terms[index])
	end
	-- Auctionator replaces a list of the same name.
	api.CreateShoppingList(ADDON, ns.SHOPPING_LIST, strings)
	if api.MultiSearchAdvanced and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
		api.MultiSearchAdvanced(ADDON, terms)
		return true, true, "Auctionator's "
	end
	return true, false, "Auctionator's "
end

local function RecordMerchantPrices()
	for index = 1, GetMerchantNumItems() do
		local itemID = GetMerchantItemID(index)
		local isRecipe = itemID and ns.Market:IsRecipeItem(itemID)
		local info = itemID and (isRecipe or ns.Market:IsReagent(itemID)) and C_MerchantFrame.GetItemInfo(index)
		-- Limited-supply stock is not a dependable source of reagents, but a recipe is bought once.
		if info and info.price > 0 and not info.hasExtendedCost and (isRecipe or info.numAvailable == -1) then
			ns.db.vendorBuy[itemID] = info.price / math.max(1, info.stackCount)
		end
	end
end

function ns.IsRecipeKnown(spellID)
	if not spellID then
		return false
	end
	local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spellID)
	if ok and info and info.learned then
		return true
	end
	return C_SpellBook.IsSpellKnown(spellID)
end

-- The game says which recipes a character knows only while its profession window is open,
-- so each recipe a character is seen to know is remembered, for the auction house and for
-- its other characters: those its window listed as learned, those it learned since, and
-- those it crafted.
function ns.NoteKnownRecipe(spellID, who)
	who = who or UnitGUID("player")
	local known = ns.db.known[who] or {}
	ns.db.known[who] = known
	known[spellID] = true
end

-- The names of the account's characters who know a recipe, this character first.
function ns.WhoKnows(spellID)
	local me, names = UnitGUID("player"), {}
	if (ns.db.known[me] or {})[spellID] or ns.IsRecipeKnown(spellID) then
		names[1] = UnitName("player")
	end
	for who, known in pairs(ns.db.known) do
		local character = ns.db.holdings.characters[who]
		if who ~= me and known[spellID] and character and character.name then
			names[#names + 1] = character.name
		end
	end
	return names
end

-- Profession keys this character has, primary professions first.
function ns.PlayerProfessions()
	local found = {}
	-- A character without a profession in a slot gets nil there, so count the slots.
	local slots = { GetProfessions() }
	for slot = 1, select("#", GetProfessions()) do
		local index = slots[slot]
		local key = index and PROFESSION_BY_SKILL_LINE[select(7, GetProfessionInfo(index))]
		if key then
			found[#found + 1] = key
		end
	end
	return found
end

-- The character's skill in a profession, or nil without it.
function ns.ProfessionSkill(wanted)
	local slots = { GetProfessions() }
	for slot = 1, select("#", GetProfessions()) do
		local index = slots[slot]
		if index then
			local _, _, rank, _, _, _, skillLine = GetProfessionInfo(index)
			if PROFESSION_BY_SKILL_LINE[skillLine] == wanted then
				return rank
			end
		end
	end
end

-- The History tab's own.
local HISTORY_DEFAULTS = {
	view = "trades",  -- "trades", or "events" for every event as it was noted
	days = 30,        -- how far back to show; 0 for all there is
	ownOnly = false,  -- only what the character played listed, sold, bought and crafted
	listings = true,
	sales = true,
	purchases = true,
	returns = true,   -- auctions that expired or were cancelled
	crafts = true,
	disenchants = true,
	mail = true,      -- postage of mail with goods in it
}

-- The History tab's Trades view: which ways of coming by an item to show, and whether
-- to show what is still held and what was used.
local TRADES_DEFAULTS = {
	crafted = true,
	disenchanted = true, -- what disenchanting gave
	transfers = true, -- bought in one house, sold in another
	flips = true,     -- bought and sold in the same house
	stock = true,     -- sold from stock whose cost is not known
	holding = true,
	used = true,
}

------------------------------------------------------------------------
-- Startup
------------------------------------------------------------------------
local function FillDefaults(options, defaults)
	for key, value in pairs(defaults) do
		if options[key] == nil then
			options[key] = value
		end
	end
	return options
end

local function InitSavedVariables()
	TradewindsDB = TradewindsDB or {}
	TradewindsCharDB = TradewindsCharDB or {}
	local db = TradewindsDB
	db.watch = nil -- the price updater's old notice list
	if db.options then
		db.options.shoppingList = nil -- right-click's switch: it always shops now
	end
	db.live = db.live or {} -- house key -> item id -> { when, price } seen at the auction house
	db.fullScans = db.fullScans or {} -- house key -> when its last full scan was read, ours or Auctionator's
	db.unitScans = db.unitScans or {} -- "<house> <when> id:units,..." of our full scans, for the updater
	db.options = db.options or {}
	FillDefaults(db.options, OPTION_DEFAULTS)
	db.options.hiddenColumns = db.options.hiddenColumns or {} -- column key -> true when switched off
	db.options.recipeSource = db.options.recipeSource or {} -- profession -> its Source filter's key
	-- The Blackwater tab: which way to trade, what to leave out, and its hidden columns.
	db.options.transfer = FillDefaults(db.options.transfer or {}, TRANSFER_DEFAULTS)
	-- It started at "any" until 2026-12-11, when buying at Blackwater became the default:
	-- once, a saved "any" moves to it too.
	if not db.options.transfer.awayDefault then
		if db.options.transfer.direction == "any" then
			db.options.transfer.direction = "away"
		end
		db.options.transfer.awayDefault = true
	end
	db.options.hiddenTransferColumns = db.options.hiddenTransferColumns or {}
	-- The Holdings tab: what to leave out, and its hidden columns.
	db.options.holdings = FillDefaults(db.options.holdings or {}, HOLDINGS_DEFAULTS)
	db.options.hiddenHoldingsColumns = db.options.hiddenHoldingsColumns or {}
	db.options.hiddenWeekColumns = db.options.hiddenWeekColumns or {} -- the Holdings tab's week-by-week pane
	-- The Speculation tab: what to leave out, and its hidden columns. The Spikes tab it
	-- grew out of kept its own; those settings no longer mean anything.
	db.options.speculation = FillDefaults(db.options.speculation or {}, SPECULATION_DEFAULTS)
	db.options.hiddenSpeculationColumns = db.options.hiddenSpeculationColumns or {}
	db.options.spikes, db.options.hiddenSpikesColumns = nil, nil
	-- The Writs tab: what to leave out, and its hidden columns.
	db.options.writs = FillDefaults(db.options.writs or {}, WRITS_DEFAULTS)
	db.options.hiddenWritsColumns = db.options.hiddenWritsColumns or {}
	-- The Crates tab: what to leave out, and its hidden columns.
	db.options.crates = FillDefaults(db.options.crates or {}, CRATES_DEFAULTS)
	db.options.hiddenCratesColumns = db.options.hiddenCratesColumns or {}
	-- The Disenchant tab: where from, what to leave out, and its hidden columns.
	db.options.disenchant = FillDefaults(db.options.disenchant or {}, DISENCHANT_DEFAULTS)
	db.options.hiddenDisenchantColumns = db.options.hiddenDisenchantColumns or {}
	-- The Crafting tab's Advance page: which recipes, and its hidden columns.
	db.options.advance = FillDefaults(db.options.advance or {}, ADVANCE_DEFAULTS)
	db.options.hiddenAdvanceColumns = db.options.hiddenAdvanceColumns or {}
	-- The Twink tab: for whom, at what level, what to show, and its hidden columns.
	db.options.twink = FillDefaults(db.options.twink or {}, TWINK_DEFAULTS)
	db.options.hiddenTwinkColumns = db.options.hiddenTwinkColumns or {}
	-- The History tab: how far back, what to leave out, and its hidden columns.
	db.options.history = FillDefaults(db.options.history or {}, HISTORY_DEFAULTS)
	db.options.hiddenHistoryColumns = db.options.hiddenHistoryColumns or {}
	db.options.trades = FillDefaults(db.options.trades or {}, TRADES_DEFAULTS)
	db.options.hiddenTradesColumns = db.options.hiddenTradesColumns or {}
	db.overrides = nil                   -- the player's own prices, which reagents no longer take
	db.vendorBuy = db.vendorBuy or {}    -- item -> price per unit seen at a merchant
	db.vendorSell = db.vendorSell or {}  -- item -> what a vendor pays for it
	db.houses = db.houses or {}          -- house key -> last time a character used it
	db.npcNames = db.npcNames or {}      -- NPC id -> name, as the game gave it
	-- What each character was last seen to hold, and the bank the account shares.
	db.holdings = db.holdings or {}
	db.holdings.characters = db.holdings.characters or {}
	-- What the characters listed, sold and bought at auction, and crafted, oldest first.
	db.history = db.history or {}
	db.history.events = db.history.events or {}
	db.history.buyback = db.history.buyback or {} -- character -> its merchant buyback list as last read
	db.known = db.known or {}            -- character GUID -> recipe spell -> true, as seen known
	-- The Shopping page's lists, without Auctionator: name -> { { name, count, itemID } }.
	db.shopping = db.shopping or {}
	db.shopping.lists = db.shopping.lists or {}
	-- The Selling page's own: duration, the auction length chosen, 1 to 3 for Market.DURATIONS.
	db.selling = db.selling or {}
	ns.db = db
	for _, event in ipairs(db.history.events) do
		if event.kind == "crafted" and event.who and event.spell then
			ns.NoteKnownRecipe(event.spell, event.who)
		end
	end
	ns.char = TradewindsCharDB
	ns.char.maxSkill = ns.char.maxSkill or {} -- profession -> skill limit typed into the window
	ns.char.advanceTo = ns.char.advanceTo or {} -- profession -> the skill the Advance page plans up to
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("TOOLTIP_DATA_UPDATE")
events:RegisterEvent("QUEST_DATA_LOAD_RESULT")
events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
events:RegisterEvent("TRADE_SKILL_CLOSE")
events:RegisterEvent("NEW_RECIPE_LEARNED")
-- The list updates again with every craft; the recipes it holds are read once a window.
local recipesRead = false
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			-- The price file is read with the addon: how old its prices were then.
			ns.loadedAt = time()
			InitSavedVariables()
		end
	elseif event == "PLAYER_LOGIN" then
		ns.home = DetectHome()
		ns.RememberActiveHouse()
		ns.Market:LoadHouse(ns.ActiveHouseKey())
		ns.Holdings:Watch()
		ns.History:Watch()
		ns.UI:RegisterSettings()
		ns.MinimapButton:Update()
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		ns.UI:OnItemLoaded(arg1)
		ns.UI:OnNameLoaded()
	elseif event == "TOOLTIP_DATA_UPDATE" or event == "QUEST_DATA_LOAD_RESULT" then
		ns.UI:OnNameLoaded()
	elseif event == "TRADE_SKILL_LIST_UPDATE" then
		if not recipesRead then
			recipesRead = true
			ns.Market:NoteKnownRecipes()
		end
	elseif event == "TRADE_SKILL_CLOSE" then
		recipesRead = false
	elseif event == "NEW_RECIPE_LEARNED" then
		ns.NoteKnownRecipe(arg1)
	else
		RecordMerchantPrices()
	end
end)

function Tradewinds_Toggle()
	ns.UI:Toggle()
end

SLASH_TRADEWINDS1, SLASH_TRADEWINDS2 = "/tradewinds", "/tw"
SlashCmdList.TRADEWINDS = function(message)
	local wanted = message:lower():match("^%s*(.-)%s*$")
	if wanted == "" then
		ns.UI:Toggle()
		return
	end
	if wanted == "bw" or wanted == "blackwater" then
		ns.UI:OpenBlackwater()
		return
	end
	if wanted == "bank" or wanted == "holdings" then
		ns.UI:OpenHoldings()
		return
	end
	if wanted == "history" or wanted == "sales" then
		ns.UI:OpenHistory()
		return
	end
	if wanted == "spec" or wanted == "speculation" or wanted == "spikes" then
		ns.UI:OpenSpeculation()
		return
	end
	if wanted == "writs" or wanted == "writ" then
		ns.UI:OpenWrits()
		return
	end
	if wanted == "crates" or wanted == "crate" then
		ns.UI:OpenCrates()
		return
	end
	if wanted == "advance" or wanted == "level" then
		ns.UI:OpenAdvance()
		return
	end
	if wanted == "de" or wanted == "disenchant" then
		ns.UI:OpenDisenchant()
		return
	end
	if wanted == "twink" then
		ns.UI:OpenTwink()
		return
	end
	if wanted == "minimap" then
		ns.MinimapButton:SetShown(not ns.db.options.minimapButton)
		ns.Print(ns.db.options.minimapButton and "minimap button on." or "minimap button off.")
		return
	end
	if wanted == "scan" then
		ns.Scan:Start()
		return
	end
	for key, name in pairs(ns.Market.professions) do
		if key:find(wanted, 1, true) or name:lower():find(wanted, 1, true) then
			ns.UI:Open(key)
			return
		end
	end
	ns.Print("no profession matches \"" .. wanted .. "\". Type /tw to open the window.")
end
