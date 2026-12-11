-- The Twink tab: a shopping list for a character kept at a level cap. For a class and a
-- cap it finds, among what is for sale in the character's house and at Blackwater, the
-- best gear for each slot by its stats, how much better it is than what the character
-- wears, and the strongest consumables the cap allows.
local _, ns = ...
local Market, W, UI = ns.Market, ns.Widgets, ns.UI
local Money, PerDay, DASH, ShortMoney = W.Money, W.PerDay, W.DASH, W.ShortMoney

local Twink = {}
ns.Twink = Twink

local STATUS_HEIGHT = 26
local CONSUMABLE, WEAPON, ARMOR = 0, 2, 4
local GEAR, CONSUMABLES = "gear", "consumables"
local HOME, AWAY = "home", "away"
local DPS = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"
local ARMOR_STAT = "RESISTANCE0_NAME"

------------------------------------------------------------------------
-- Who can wear what
-- The classic rules: armor and weapon subclasses each class can use. Mail for hunters and
-- shamans and plate for warriors and paladins come at level 40.
------------------------------------------------------------------------
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASS_LABEL = {
	WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
	SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}

local function Set(list)
	local set = {}
	for _, value in ipairs(list) do
		set[value] = true
	end
	return set
end

-- Armor: 0 miscellaneous (neck, finger, trinket, held), 1 cloth, 2 leather, 3 mail,
-- 4 plate, 6 shield, 7 libram, 8 idol, 9 totem. Weapons: 0 and 1 axes, 2 bows, 3 guns,
-- 4 and 5 maces, 6 polearms, 7 and 8 swords, 10 staves, 13 fist, 15 daggers, 16 thrown,
-- 18 crossbows, 19 wands; the first of each pair one-handed.
local CAN_WEAR = {
	WARRIOR = { armor = Set({ 0, 1, 2, 3, 4, 6 }), weapons = Set({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }) },
	PALADIN = { armor = Set({ 0, 1, 2, 3, 4, 6, 7 }), weapons = Set({ 0, 1, 4, 5, 6, 7, 8 }) },
	HUNTER = { armor = Set({ 0, 1, 2, 3 }), weapons = Set({ 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }) },
	ROGUE = { armor = Set({ 0, 1, 2 }), weapons = Set({ 2, 3, 4, 7, 13, 15, 16, 18 }) },
	PRIEST = { armor = Set({ 0, 1 }), weapons = Set({ 4, 10, 15, 19 }) },
	SHAMAN = { armor = Set({ 0, 1, 2, 3, 6, 9 }), weapons = Set({ 0, 1, 4, 5, 10, 13, 15 }) },
	MAGE = { armor = Set({ 0, 1 }), weapons = Set({ 7, 10, 15, 19 }) },
	WARLOCK = { armor = Set({ 0, 1 }), weapons = Set({ 7, 10, 15, 19 }) },
	DRUID = { armor = Set({ 0, 1, 2, 8 }), weapons = Set({ 4, 5, 10, 13, 15 }) },
}
local ARMOR_AT_40 = { HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 }
local RANGED_WEAPONS, WANDS = Set({ 2, 3, 16, 18 }), Set({ 19 })
-- Cloth, leather, mail, plate and shields: armor worth wearing for its armor alone.
local BODY_ARMOR = Set({ 1, 2, 3, 4, 6 })

local function CanWear(class, cap, itemClass, subclass)
	local can = CAN_WEAR[class]
	if itemClass == ARMOR then
		return can.armor[subclass] == true and not (ARMOR_AT_40[class] == subclass and cap < 40)
	end
	return itemClass == WEAPON and can.weapons[subclass] == true
end

------------------------------------------------------------------------
-- Slots
------------------------------------------------------------------------
-- Inventory type -> the slot it is shopped for.
local GROUP_OF = {
	[1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [20] = "Chest", [6] = "Waist", [7] = "Legs",
	[8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Trinket", [16] = "Back",
	[13] = "Main hand", [21] = "Main hand", [17] = "Two-hand", [14] = "Off hand", [22] = "Off hand",
	[23] = "Off hand", [15] = "Ranged", [25] = "Ranged", [26] = "Ranged", [28] = "Ranged",
}
local GROUPS = {
	"Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Finger", "Trinket",
	"Main hand", "Two-hand", "Off hand", "Ranged",
}
local GROUP_ORDER = {}
for index, group in ipairs(GROUPS) do
	GROUP_ORDER[group] = index
end
-- The character's equipment slots each is held against.
local SLOTS_OF = {
	Head = { 1 }, Neck = { 2 }, Shoulder = { 3 }, Back = { 15 }, Chest = { 5 }, Wrist = { 9 }, Hands = { 10 },
	Waist = { 6 }, Legs = { 7 }, Feet = { 8 }, Finger = { 11, 12 }, Trinket = { 13, 14 }, ["Main hand"] = { 16 },
	["Two-hand"] = { 16, 17 }, ["Off hand"] = { 17 }, Ranged = { 18 },
}

-- Consumables: item subclass -> what it is.
local KINDS = {
	[1] = "Potion", [2] = "Elixir", [3] = "Flask", [4] = "Scroll", [5] = "Food", [6] = "Enhancement", [7] = "Bandage",
}
local KIND_ORDER = { Potion = 1, Elixir = 2, Flask = 3, Scroll = 4, Food = 5, Enhancement = 6, Bandage = 7 }
-- How many of each slot, or of each kind of consumable, the best-only list keeps.
local function Keep(group)
	return (group == "Finger" or group == "Trinket") and 2 or KIND_ORDER[group] and 3 or 1
end
-- Weapons: besides the best of a slot, the fastest and the slowest of those whose damage per
-- second is at least this share of the slot's highest.
local NEAR_TOP_DPS = 0.85
local FAST, SLOW = "fast", "slow"

------------------------------------------------------------------------
-- Scoring
-- A rough worth of each stat point for each way of playing, in points of a main stat.
-- Weapon damage per second is worth `melee` points a point on a melee weapon, `ranged`
-- on a bow, gun, crossbow or thrown weapon, and `wand` on a wand.
------------------------------------------------------------------------
local function Weights(list)
	local weights = {}
	for name, weight in pairs(list) do
		weights[name == "ARMOR" and ARMOR_STAT or ("ITEM_MOD_%s_SHORT"):format(name)] = weight
	end
	return weights
end

local ROLES = {
	{ key = "strength", label = "Melee, strength", melee = 7, ranged = 1, wand = 0, weights = Weights({
		STRENGTH = 1, AGILITY = 0.9, STAMINA = 0.8, ATTACK_POWER = 0.5, MELEE_ATTACK_POWER = 0.5,
		CRIT_RATING = 10, CRIT_MELEE_RATING = 10, HIT_RATING = 10, HIT_MELEE_RATING = 10,
		HEALTH = 0.08, DODGE_RATING = 5, PARRY_RATING = 4, DEFENSE_SKILL_RATING = 0.5, ARMOR = 0.02 }) },
	{ key = "agility", label = "Melee, agility", melee = 7, ranged = 1, wand = 0, weights = Weights({
		AGILITY = 1.2, STRENGTH = 0.8, STAMINA = 0.8, ATTACK_POWER = 0.5, MELEE_ATTACK_POWER = 0.5,
		CRIT_RATING = 12, CRIT_MELEE_RATING = 12, HIT_RATING = 12, HIT_MELEE_RATING = 12,
		HEALTH = 0.08, DODGE_RATING = 5, ARMOR = 0.02 }) },
	{ key = "ranged", label = "Ranged", melee = 1, ranged = 10, wand = 0, weights = Weights({
		AGILITY = 1.2, STAMINA = 0.8, INTELLECT = 0.3, RANGED_ATTACK_POWER = 0.5, ATTACK_POWER = 0.4,
		CRIT_RATING = 12, CRIT_RANGED_RATING = 12, HIT_RATING = 12, HIT_RANGED_RATING = 12,
		HEALTH = 0.08, POWER_REGEN0 = 0.5, ARMOR = 0.02 }) },
	{ key = "caster", label = "Caster", melee = 0, ranged = 0, wand = 3, weights = Weights({
		INTELLECT = 0.6, SPIRIT = 0.2, STAMINA = 0.8, SPELL_DAMAGE_DONE = 1, SPELL_POWER = 1,
		FIRE_DAMAGE_DONE = 0.5, FROST_DAMAGE_DONE = 0.5, SHADOW_DAMAGE_DONE = 0.5, ARCANE_DAMAGE_DONE = 0.5,
		NATURE_DAMAGE_DONE = 0.5, HOLY_DAMAGE_DONE = 0.5, SPELL_HEALING_DONE = 0.1,
		CRIT_SPELL_RATING = 10, CRIT_RATING = 8, HIT_SPELL_RATING = 8, HIT_RATING = 4, SPELL_PENETRATION = 0.3,
		POWER_REGEN0 = 1, MANA_REGENERATION = 1, MANA = 0.03, HEALTH = 0.08, ARMOR = 0.01 }) },
	{ key = "healer", label = "Healer", melee = 0, ranged = 0, wand = 1, weights = Weights({
		INTELLECT = 0.7, SPIRIT = 0.4, STAMINA = 0.8, SPELL_HEALING_DONE = 0.6, SPELL_DAMAGE_DONE = 0.6,
		SPELL_POWER = 0.6, CRIT_SPELL_RATING = 8, CRIT_RATING = 6,
		POWER_REGEN0 = 1.5, MANA_REGENERATION = 1.5, MANA = 0.03, HEALTH = 0.08, ARMOR = 0.01 }) },
	{ key = "tank", label = "Tank", melee = 3, ranged = 0.5, wand = 0, weights = Weights({
		STAMINA = 1.2, AGILITY = 0.8, STRENGTH = 0.6, DEFENSE_SKILL_RATING = 1.5, DODGE_RATING = 15,
		PARRY_RATING = 12, BLOCK_RATING = 8, BLOCK_VALUE = 0.3, HIT_RATING = 6, ATTACK_POWER = 0.2,
		HEALTH = 0.12, ARMOR = 0.05 }) },
}
local ROLE_BY_KEY = {}
for _, role in ipairs(ROLES) do
	ROLE_BY_KEY[role.key] = role
end
local DEFAULT_ROLE = {
	WARRIOR = "strength", PALADIN = "strength", SHAMAN = "strength", ROGUE = "agility", DRUID = "agility",
	HUNTER = "ranged", PRIEST = "caster", MAGE = "caster", WARLOCK = "caster",
}

-- An item's worth for a way of playing: the sum of its stats, weighted, and the stats with
-- what each added: { name, value, points }, the largest first.
function Twink:Score(stats, role, itemClass, subclass)
	local score, parts = 0, {}
	for stat, value in pairs(stats) do
		local weight = role.weights[stat]
		if stat == DPS and itemClass == WEAPON then
			weight = WANDS[subclass] and role.wand or RANGED_WEAPONS[subclass] and role.ranged or role.melee
		end
		if weight and weight > 0 and value ~= 0 then
			local points = value * weight
			score = score + points
			parts[#parts + 1] = { stat, value, points }
		end
	end
	table.sort(parts, function(a, b)
		return a[3] > b[3]
	end)
	return score, parts
end

------------------------------------------------------------------------
-- What the game says of an item
------------------------------------------------------------------------
local statsOf = {} -- key -> the game's stats of it, once loaded
local shownOf = {} -- key -> what its tooltip says: { req, speed }

-- An item's class and subclass, required level and inventory type: from the data, else from
-- the game. The fifth value is true while the game is still loading it.
local function InfoOf(itemID, link)
	local itemClass, subclass = Market:ItemClass(itemID)
	local req, inv = Market:ItemReq(itemID), Market:ItemSlot(itemID)
	if itemClass and req and inv then
		return itemClass, subclass, req, inv
	end
	local name, _, _, _, minLevel, _, _, _, _, _, _, gameClass, gameSubclass = C_Item.GetItemInfo(link or itemID)
	if not name then
		C_Item.RequestLoadItemDataByID(itemID)
		return itemClass, subclass, req, inv, true
	end
	return itemClass or gameClass, subclass or gameSubclass, req or minLevel,
		inv or C_Item.GetItemInventoryTypeByID(itemID)
end

-- The game's stats of an item, by its link; nil while the game loads it.
local function StatsOf(key, itemID, link)
	local stats = statsOf[key]
	if stats then
		return stats
	end
	link = link or select(2, C_Item.GetItemInfo(itemID))
	if not link then
		C_Item.RequestLoadItemDataByID(itemID)
		return nil
	end
	stats = C_Item.GetItemStats(link) or {}
	statsOf[key] = stats
	return stats
end

-- What an item's tooltip says that the data may not: the level it requires, which Forever's
-- server sets on gear its item table leaves at 0 (engineers' goggles), and a weapon's speed.
-- At least `known`, the level from the data or the game's item info. nil while loading.
local function MinLevelPattern()
	local text = rawget(_G, "ITEM_MIN_LEVEL") or "Requires Level %d"
	return "^" .. text:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%d", "(%%d+)") .. "$"
end
-- "Requires Engineering (150)": the profession and its skill.
local function SkillPattern()
	local text = rawget(_G, "ITEM_MIN_SKILL") or "Requires %s (%d)"
	return "^" .. text:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
end
local function SpeedPattern()
	return "^" .. (rawget(_G, "SPEED") or "Speed") .. "%s+(%d+[%.,]%d+)$"
end
local function ShownOf(key, itemID, link, known)
	local shown = shownOf[key]
	if shown then
		return shown
	end
	local name, _, _, _, minLevel = C_Item.GetItemInfo(link or itemID)
	if not name then
		C_Item.RequestLoadItemDataByID(itemID)
		return nil
	end
	shown = { req = math.max(known or 0, minLevel or 0) }
	local tooltips = rawget(_G, "C_TooltipInfo")
	local itemLink = link and link:match("item:[%-%d:]+")
	local data = tooltips and (itemLink and tooltips.GetHyperlink(itemLink) or tooltips.GetItemByID(itemID))
	local levelPattern, speedPattern, skillPattern = MinLevelPattern(), SpeedPattern(), SkillPattern()
	for _, line in ipairs(data and data.lines or {}) do
		local level = line.leftText and tonumber(line.leftText:match(levelPattern))
		if level then
			shown.req = math.max(shown.req, level)
		end
		local skill, rank = (line.leftText or ""):match(skillPattern)
		if skill and tonumber(rank) then
			shown.skill, shown.skillRank = skill, tonumber(rank)
		end
		local speed = line.rightText and line.rightText:match(speedPattern)
		if speed then
			shown.speed = tonumber((speed:gsub(",", ".")))
		end
	end
	shownOf[key] = shown
	return shown
end

-- The character played's professions: name -> skill.
local function Skills()
	local skills = {}
	local slots = { GetProfessions() }
	for slot = 1, select("#", GetProfessions()) do
		local index = slots[slot]
		if index then
			local name, _, rank = GetProfessionInfo(index)
			if name then
				skills[name] = rank or 0
			end
		end
	end
	return skills
end

-- What the character wears, slot -> { link, score, name }, scored for a way of playing.
local function Wearing(role)
	local wearing = {}
	for slot = 1, 18 do
		local link = GetInventoryItemLink("player", slot)
		if link then
			local itemID = tonumber(link:match("item:(%d+)"))
			local itemClass, subclass = InfoOf(itemID, link)
			local stats = C_Item.GetItemStats(link) or {}
			wearing[slot] = { link = link, name = link:match("|h%[(.-)%]|h"), score = (Twink:Score(stats, role, itemClass, subclass)) }
		end
	end
	return wearing
end

-- What the slots a group is held against score now, the weakest first; a group of two
-- slots that are worn together (a two-hand weapon against main and off hand) sums them.
local function WornScores(group, wearing)
	local scores = {}
	for _, slot in ipairs(SLOTS_OF[group]) do
		scores[#scores + 1] = wearing[slot] and wearing[slot].score or 0
	end
	if group == "Two-hand" then
		return { scores[1] + scores[2] }
	end
	table.sort(scores)
	return scores
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
-- The character's class, and the bracket a twink of its level plays in: 19, 29 and so on,
-- 19 for a character past them.
function Twink:Defaults()
	local _, class = UnitClass("player")
	local level = UnitLevel("player") or 1
	local cap = level >= 60 and 19 or math.max(19, math.ceil((level + 1) / 10) * 10 - 1)
	return CAN_WEAR[class] and class or "WARRIOR", cap
end

-- The filter the options make: view, class, role, cap, bestOnly, upgrades, search.
function Twink:Filter(search)
	local options = ns.db.options.twink
	local class, cap = self:Defaults()
	class = options.class or class
	return {
		view = options.view, class = class, role = options.role or DEFAULT_ROLE[class], cap = options.cap or cap,
		bestOnly = options.bestOnly, upgrades = options.upgrades, professions = options.professions, search = search or "",
	}
end

-- Whether the character played is the one shopped for: then what it wears counts.
function Twink:ShopsForPlayer(filter)
	return select(2, UnitClass("player")) == filter.class
end

-- What is for sale in the character's house or at Blackwater that passes the filter, each
-- at the cheaper of the two (`where`). Gear: what the class can wear with the level the
-- cap allows, by its score and, for the character played, its gain on what it wears
-- (`upgrade`). Consumables: what the cap allows, the newest first. nil when the house has
-- no prices; the second value is how many items the game is still loading.
function Twink:List(filter)
	local homeKey, awayKey = ns.Transfer:Houses()
	local home = homeKey and Market:HouseListings(homeKey)
	if not home then
		return nil, 0
	end
	local away = awayKey and Market:HouseListings(awayKey) or {}
	local basis = ns.db.options.basis
	local role = ROLE_BY_KEY[filter.role] or ROLES[1]
	local wearing = filter.view == GEAR and self:ShopsForPlayer(filter) and Wearing(role)
	local entries, loading, seen = {}, 0, {}
	local skills = filter.professions and Skills() or {}

	local function Consider(key)
		if seen[key] then
			return
		end
		seen[key] = true
		local itemID = Market:SplitKey(key)
		local known = Market:ItemClass(itemID)
		local wantClass = filter.view == GEAR and { [WEAPON] = true, [ARMOR] = true } or { [CONSUMABLE] = true }
		if known and not wantClass[known] then
			return
		end
		local req = Market:ItemReq(itemID)
		if req and req > filter.cap then
			return
		end
		local link = Market:ListingLink(key)
		local itemClass, subclass, level, inv, waiting = InfoOf(itemID, link)
		if waiting then
			loading = loading + 1
			return
		end
		if not wantClass[itemClass] or (level or 0) > filter.cap then
			return
		end
		local shown = ShownOf(key, itemID, link, level)
		if not shown then
			loading = loading + 1
			return
		end
		level = shown.req
		if level > filter.cap then
			return
		end
		if filter.professions and shown.skill and (skills[shown.skill] or -1) < shown.skillRank then
			return
		end
		local group
		if filter.view == GEAR then
			group = GROUP_OF[inv]
			if not group or not CanWear(filter.class, filter.cap, itemClass, subclass) then
				return
			end
		else
			group = KINDS[subclass]
			if not group then
				return
			end
		end
		local name = Market:ListingName(key)
		if filter.search ~= "" and not name:lower():find(filter.search, 1, true) then
			return
		end
		local homeRow, awayRow = home[key], away[key]
		local entry = {
			key = key, item = itemID, link = link, name = name, group = group, req = level,
			speed = itemClass == WEAPON and shown.speed or nil,
			home = homeRow and (homeRow[basis] or homeRow[1]), away = awayRow and (awayRow[basis] or awayRow[1]),
			level = Market:ItemLevel(itemID) or 0,
		}
		local row
		if entry.home and (not entry.away or entry.home <= entry.away) then
			entry.where, entry.price, row = HOME, entry.home, homeRow
		elseif entry.away then
			entry.where, entry.price, row = AWAY, entry.away, awayRow
		else
			return
		end
		entry.units, entry.sold = row[4] or 0, row[5]
		if filter.view == GEAR then
			local stats = StatsOf(key, itemID, link)
			if not stats then
				loading = loading + 1
				return
			end
			entry.score, entry.parts = self:Score(stats, role, itemClass, subclass)
			entry.dps = itemClass == WEAPON and stats[DPS] or nil
			-- Gear of no quality worth the role still counts when it is armor: a white helm
			-- can be the best a low cap allows, though the game may not count its armor.
			if entry.score <= 0 and not (itemClass == ARMOR and BODY_ARMOR[subclass]) then
				return
			end
		end
		entries[#entries + 1] = entry
	end
	for key in pairs(home) do
		Consider(key)
	end
	for key in pairs(away) do
		Consider(key)
	end

	-- The best of each slot, or kind of consumable: the highest score, or for consumables
	-- the highest item level; the cheaper of two that tie.
	table.sort(entries, function(a, b)
		local ra, rb = a.score or a.level, b.score or b.level
		if ra ~= rb then
			return ra > rb
		end
		return a.price < b.price
	end)
	-- Each weapon slot's fastest and slowest of those near its highest damage per second.
	local topDps, paces = {}, {}
	for _, entry in ipairs(entries) do
		if entry.speed and entry.dps then
			topDps[entry.group] = math.max(topDps[entry.group] or 0, entry.dps)
		end
	end
	for _, entry in ipairs(entries) do
		if entry.speed and entry.dps and entry.dps >= topDps[entry.group] * NEAR_TOP_DPS then
			local pace = paces[entry.group] or {}
			paces[entry.group] = pace
			if not pace.fast or entry.speed < pace.fast.speed then
				pace.fast = entry
			end
			if not pace.slow or entry.speed > pace.slow.speed then
				pace.slow = entry
			end
		end
	end
	for _, pace in pairs(paces) do
		if pace.fast.speed < pace.slow.speed then
			pace.fast.pace, pace.slow.pace = FAST, SLOW
		end
	end
	local kept, counts = {}, {}
	for _, entry in ipairs(entries) do
		local count = (counts[entry.group] or 0) + 1
		counts[entry.group] = count
		if wearing then
			local worn = WornScores(entry.group, wearing)
			-- The best is held against the weakest of what is worn, the next against the next.
			entry.worn = worn[math.min(count, #worn)]
			entry.upgrade = entry.score - entry.worn
		end
		if (not filter.bestOnly or count <= Keep(entry.group) or entry.pace) and (not filter.upgrades or not entry.upgrade or entry.upgrade > 0) then
			-- Slots in the order of the character pane, the best of each first.
			entry.rank = (GROUP_ORDER[entry.group] or KIND_ORDER[entry.group]) * 10000 + count
			kept[#kept + 1] = entry
		end
	end
	return kept, loading, wearing
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
local page, list, capBox
local search = ""
local shown = {} -- the rows on the page

local function HomeLabel()
	return ns.FACTION_LABEL[ns.home.faction]
end

local function Columns()
	local home, away = HomeLabel(), ns.FACTION_LABEL.neutral
	return {
		{ key = "rank", label = "Slot", width = 96,
			tip = "Gear slot, or kind of consumable. Fast and slow: the quickest and slowest weapon near the slot's top damage per second." },
		{ key = "name", label = "Item", width = 202, left = true },
		{ key = "req", label = "Req", width = 36, tip = "Level needed." },
		{ key = "score", label = "Score", width = 56, tip = "Stats weighted for the role. Point at a row for the sum." },
		{ key = "speed", label = "Speed", width = 44, tip = "Seconds between a weapon's swings." },
		{ key = "upgrade", label = "Upgrade", width = 62, tip = "Score over what you wear there." },
		{ key = "home", label = home, width = 60, tip = ("Price in %s."):format(home) },
		{ key = "away", label = away, width = 60, tip = ("Price at %s."):format(away) },
		{ key = "where", label = "Where", width = 70, tip = "The cheaper house." },
		{ key = "units", label = "Listed", width = 46, tip = "Units listed where it is cheaper." },
		{ key = "sold", label = "Sold", width = 46, tip = "Sold per day where it is cheaper." },
	}
end

local function WhereLabel(where)
	return where == HOME and HomeLabel() or where == AWAY and ns.FACTION_LABEL.neutral or DASH
end

-- A price, grey when it is not the cheaper.
local function Price(copper, chosen)
	return (copper and not chosen) and GRAY_FONT_COLOR:WrapTextInColorCode(ShortMoney(copper)) or ShortMoney(copper)
end

local function Points(value)
	return value and ("%d"):format(value + (value < 0 and -0.5 or 0.5)) or DASH
end

local function Signed(value)
	if not value then
		return DASH
	end
	local color = value > 0 and GREEN_FONT_COLOR or value < 0 and RED_FONT_COLOR
	local text = (value > 0 and "+" or "") .. Points(value)
	return color and color:WrapTextInColorCode(text) or text
end

local function FillRow(cells, entry)
	cells[1]:SetText(entry.pace and ("%s, %s"):format(entry.group, entry.pace) or entry.group)
	cells[2]:SetText(W.ColoredItemName(entry.item, entry.name))
	cells[3]:SetText(tostring(entry.req))
	cells[4]:SetText(Points(entry.score))
	cells[5]:SetText(entry.speed and ("%.2f"):format(entry.speed) or DASH)
	cells[6]:SetText(Signed(entry.upgrade))
	cells[7]:SetText(Price(entry.home, entry.where == HOME))
	cells[8]:SetText(Price(entry.away, entry.where == AWAY))
	cells[9]:SetText(WhereLabel(entry.where))
	cells[10]:SetText(FormatLargeNumber(entry.units))
	cells[11]:SetText(PerDay(entry.sold))
end

-- "Strength", from the game's own name for a stat: a global string it may not have.
local function StatName(stat)
	return rawget(_G, stat) or stat
end

local function ShowTooltip(row, entry)
	UI.ShowItemTooltip(row, entry.link or entry.item)
	if entry.parts then
		GameTooltip_AddBlankLineToTooltip(GameTooltip)
		local parts = {}
		for _, part in ipairs(entry.parts) do
			parts[#parts + 1] = ("%s %s: %s"):format(StatName(part[1]), ("%g"):format(part[2]), Points(part[3]))
		end
		GameTooltip_AddHighlightLine(GameTooltip, ("Score %s: %s"):format(Points(entry.score), table.concat(parts, ", ")), true)
		if entry.worn then
			GameTooltip_AddHighlightLine(GameTooltip, ("Worn there: %s"):format(Points(entry.worn)))
		end
	end
	GameTooltip:Show()
end

-- The rows shown, as Auctionator's shopping list takes them.
local function Wanted()
	local wanted = {}
	for _, entry in ipairs(shown) do
		wanted[#wanted + 1] = { entry.name }
	end
	return wanted
end

local function BuildViewMenu(_, root)
	local options = ns.db.options.twink
	for _, view in ipairs({ { GEAR, "Gear" }, { CONSUMABLES, "Consumables" } }) do
		root:CreateRadio(view[2], function()
			return options.view == view[1]
		end, function()
			options.view = view[1]
			UI:Refresh(true)
		end)
	end
end

local function BuildClassMenu(_, root)
	local options = ns.db.options.twink
	for _, class in ipairs(CLASSES) do
		root:CreateRadio(CLASS_LABEL[class], function()
			return Twink:Filter().class == class
		end, function()
			options.class, options.role = class, nil
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	root:CreateTitle("Role")
	for _, role in ipairs(ROLES) do
		root:CreateRadio(role.label, function()
			return Twink:Filter().role == role.key
		end, function()
			options.role = role.key
			UI:Refresh(true)
		end)
	end
end

local function BuildOptionsMenu(_, root)
	local options = ns.db.options.twink
	UI.AddPriceOptions(root, "Buy price")
	root:CreateDivider()
	root:CreateTitle("Show")
	for _, option in ipairs({
		{ "Only the best of each", "bestOnly" },
		{ "Only upgrades on what you wear", "upgrades" },
		{ "Only gear your professions allow", "professions" },
	}) do
		root:CreateCheckbox(option[1], function()
			return options[option[2]]
		end, function()
			options[option[2]] = not options[option[2]]
			UI:Refresh(true)
		end)
	end
	root:CreateDivider()
	list:AddColumnsMenu(root)
end

local function Build(frame)
	page = CreateFrame("Frame", nil, frame)
	page:SetAllPoints()

	local viewDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	viewDropdown:SetWidth(120)
	viewDropdown:SetPoint("TOPLEFT", 70, -30)
	viewDropdown:SetupMenu(BuildViewMenu)

	local classDropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	classDropdown:SetWidth(170)
	classDropdown:SetPoint("LEFT", viewDropdown, "RIGHT", 10, 0)
	classDropdown:SetupMenu(BuildClassMenu)

	local capLabel = page:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	capLabel:SetPoint("LEFT", classDropdown, "RIGHT", 12, 0)
	capLabel:SetText("Level")
	capBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	capBox:SetSize(28, 20)
	capBox:SetPoint("LEFT", capLabel, "RIGHT", 8, 0)
	capBox:SetAutoFocus(false)
	capBox:SetNumeric(true)
	capBox:SetMaxLetters(2)
	capBox:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
	end)
	-- The list follows the level as it is typed; an empty box goes back to the bracket.
	capBox:SetScript("OnTextChanged", function(self, userInput)
		if not userInput then
			return
		end
		local cap = tonumber(self:GetText())
		ns.db.options.twink.cap = cap and cap >= 1 and math.min(cap, 60) or nil
		UI:Refresh(true)
	end)
	capBox:SetScript("OnEditFocusLost", function(self)
		self:SetText(tostring(Twink:Filter().cap))
	end)

	local searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(150, 20)
	searchBox:SetPoint("LEFT", capBox, "RIGHT", 16, 0)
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

	local shop = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	shop:SetText("Shopping list")
	shop:SetSize(110, 22)
	shop:SetPoint("RIGHT", options, "LEFT", -10, 0)
	shop:SetScript("OnClick", function()
		if ns.CanSetShoppingList() then
			W.Shop(Wanted())
		elseif ns.HasAuctionatorShopping() then
			ns.Print("Auctionator shopping lists are off under Options in the Crafting tab.")
		else
			ns.Print("making a shopping list needs Auctionator.")
		end
	end)

	local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT")
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, STATUS_HEIGHT)

	list = W.CreateList({
		parent = page, inset = inset, columns = Columns(), sortKey = "rank",
		hidden = function()
			return ns.db.options.hiddenTwinkColumns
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
			return { { entry.name } }
		end,
		onSort = function()
			UI:Refresh(true)
		end,
	})
	list.descending = false
end

-- Shows or hides the page inside the window; builds it the first time it is shown.
function Twink:SetShown(shown, frame)
	if shown and not page then
		Build(frame)
	end
	if page then
		page:SetShown(shown)
	end
end

local function Message(entries, loading)
	if not ns.Holdings:House() then
		return "No faction yet, so no auction house."
	elseif not entries then
		return ("No prices for %s · %s yet.\n/reload, wait two minutes, then /reload again.")
			:format(ns.RealmsLabel(), ns.FACTION_LABEL[ns.home.faction])
	elseif #entries == 0 and loading > 0 then
		return ("Reading %d items from the game..."):format(loading)
	elseif #entries == 0 then
		return "Nothing matches.\nClear the search or loosen Options."
	end
end

-- What the rows shown cost together, each at the cheaper house.
function Twink:Total(entries)
	local total = 0
	for _, entry in ipairs(entries or {}) do
		total = total + entry.price
	end
	return total
end

local function UpdateStatus(filter, entries, loading, wearing)
	local homeKey, awayKey = ns.Transfer:Houses()
	local home, away = homeKey and Market:House(homeKey), awayKey and Market:House(awayKey)
	if not home then
		UI.SetStatus(ns.RealmsLabel())
		return
	end
	local older = away and away.ts < home.ts and away or home
	local role = ROLE_BY_KEY[filter.role] or ROLES[1]
	UI.SetStatus(("%s · %s and %s   |   Level %d %s, %s%s   |   All %s   |   %s%s"):format(
		ns.RealmsLabel(), HomeLabel(), ns.FACTION_LABEL.neutral, filter.cap, CLASS_LABEL[filter.class], role.label:lower(),
		wearing and ", against what you wear" or "", Money(Twink:Total(entries)), UI.PricesAge(older),
		loading > 0 and ("   |   Reading %d items"):format(loading) or ""))
end

-- Recompute the list. Returns true while the game is still loading items it needs: the
-- window then redraws when they arrive.
function Twink:Refresh(resetScroll)
	local filter = self:Filter(search)
	if capBox and not capBox:HasFocus() then
		capBox:SetText(tostring(filter.cap))
	end
	local entries, loading, wearing = self:List(filter)
	shown = entries or {}
	Market:Sort(shown, list.sortKey, list.descending)
	list:SetEntries(shown, resetScroll)
	UpdateStatus(filter, entries, loading, wearing)
	list:SetMessage(Message(entries, loading))
	return loading > 0
end
