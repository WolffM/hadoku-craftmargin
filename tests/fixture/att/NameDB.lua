-- A cut-down copy of the shape of AllTheThings' db/Camelot/NameDB.lua, for tests.
local localize = function(t, data) for k,v in pairs(data) do t[k] = v end end
local appName, _, a = ...
local L = _.L
_.HeaderConstants = {
	OUTDOOR_ZONES = -732,
	QUESTS = -45,
	VENDORS = -58,
	WORLD_DROPS = -698,
	ZONE_DROPS = -63,
}
localize(L.HEADER_NAMES, {
	[-45] = TRACKER_HEADER_QUESTS,
	[-58] = TUTORIAL_TITLE20,
	[-63] = ZONE.." "..BATTLE_PET_SOURCE_1,
	[-388] = C_Map.GetAreaInfo(1769),
	[-808] = "Trade Logistics",
})
local ObjectNames = {
	[500] = "Matrix Punchograph",
}
_.ObjectNames = ObjectNames
