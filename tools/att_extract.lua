-- Reads the AllTheThings database of WoW: Forever (db/Camelot in its repository) and
-- prints where each wanted item is found, one JSON object per line. It also prints the
-- skill at which every recipe is learned, {"spell": id, "learnedAt": level}: the client
-- has that only for recipes an item teaches, not for a trainer's.
--
--   lua att_extract.lua <directory holding Database.xml> <file of item ids>
--
-- The database is Lua that builds a tree: a recipe under a vendor, under a zone, under a
-- heading. It is run here against stand-ins for the addon's own functions, and every
-- wanted item is printed with the chain of entries it sits under. build_sources.py
-- turns those chains into sentences.
local dir, idsFile = arg[1], arg[2]

local function Read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	file:close()
	return (text:gsub("^\239\187\191", "")) -- byte order mark
end

-- Stands in for anything of the addon the database files touch besides its constructors.
local anything = setmetatable({}, {})
do
	local meta = getmetatable(anything)
	meta.__index = function() return anything end
	meta.__newindex = function() end
	meta.__concat = function() return "" end
	-- Helpers such as ResolveQuestData hand their table back.
	meta.__call = function(_, ...)
		for index = 1, select("#", ...) do
			local value = select(index, ...)
			if type(value) == "table" and value ~= anything then
				return value
			end
		end
		return anything
	end
end

local joinable = { __concat = function(a, b)
	return (type(a) == "string" and a or "") .. (type(b) == "string" and b or "")
end }

local addon = {
	L = setmetatable({}, { __index = function(strings, key)
		local value = setmetatable({}, joinable)
		rawset(strings, key, value)
		return value
	end }),
}
setmetatable(addon, { __index = function(self, key)
	local kind = type(key) == "string" and key:match("^Create(.+)")
	if not kind then
		return anything
	end
	-- CreateNPC(id, {...}), CreateItem(id), CreateFilter(id, {...}): the id and the entry.
	local function Create(...)
		local id, node
		for index = 1, select("#", ...) do
			local value = select(index, ...)
			if type(value) == "table" and value ~= anything then
				node = node or value
			elseif id == nil then
				id = value
			end
		end
		node = node or {}
		node.kind, node.id = kind, id
		return node
	end
	rawset(self, key, Create)
	return Create
end })

local categories = {}
function addon.AddEventHandler(event, handler)
	if event == "OnBuildDataCache" then
		handler(categories)
	end
end

-- A game string such as TUTORIAL_TITLE20 reads as its own name; any other global of the
-- game is a stand-in.
local environment = setmetatable({}, { __index = function(_, key)
	local value = _G[key]
	if value ~= nil then
		return value
	end
	if type(key) == "string" and key:match("^[A-Z0-9_]+$") then
		return key
	end
	return anything
end })

for file in Read(dir .. "/Database.xml"):gmatch('<Script file="([^"]+)"') do
	local chunk = assert(loadstring(Read(dir .. "/" .. file), file))
	setfenv(chunk, environment)
	chunk("AllTheThings", addon, {})
end

local wanted = {}
for id in Read(idsFile):gmatch("%d+") do
	wanted[tonumber(id)] = true
end

local headerConstant = {}
for name, id in pairs(addon.HeaderConstants) do
	headerConstant[id] = name
end
local headerNames = addon.L.HEADER_NAMES
local objectNames = addon.ObjectNames

-- JSON ---------------------------------------------------------------------------------
local Encode
local function EncodeString(text)
	return '"' .. text:gsub('[%c"\\]', function(char)
		return ("\\u%04x"):format(char:byte())
	end) .. '"'
end
function Encode(value)
	local kind = type(value)
	if kind == "number" or kind == "boolean" then
		return tostring(value)
	elseif kind == "string" then
		return EncodeString(value)
	elseif kind ~= "table" then
		return "null"
	end
	local parts = {}
	if #value > 0 then
		for index = 1, #value do
			parts[index] = Encode(value[index])
		end
		return "[" .. table.concat(parts, ",") .. "]"
	end
	local keys = {}
	for key in pairs(value) do
		keys[#keys + 1] = tostring(key)
	end
	table.sort(keys)
	for index, key in ipairs(keys) do
		parts[index] = EncodeString(key) .. ":" .. Encode(value[key] == nil and value[tonumber(key)] or value[key])
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

-- The fields that say where, from whom and for what.
local FIELDS = {
	"mapID", "maps", "r", "races", "minReputation", "cost", "crs", "qgs", "providers",
	"isLimited", "u", "e", "lvl", "isRaid", "isDaily", "npcID", "awp", "rwp", "b",
}
local function Describe(node)
	local out = { kind = node.kind, id = node.id }
	for _, field in ipairs(FIELDS) do
		out[field] = node[field]
	end
	-- Where an NPC, object or quest is: coords = { [map] = { {x, y}, ... } }.
	for map in pairs(node.coords or {}) do
		if type(map) == "number" and (not out.map or map < out.map) then
			out.map = map
		end
	end
	if node.kind == "CustomHeader" then
		out.constant = headerConstant[node.id]
		local name = headerNames[node.id]
		out.name = type(name) == "string" and name or nil
	elseif node.kind == "Object" then
		local name = objectNames[node.id]
		out.name = type(name) == "string" and name or nil
	end
	return out
end

local function Walk(node, chain, category)
	if type(node) ~= "table" then
		return
	end
	local here = chain
	if node.kind then
		here = { unpack(chain) }
		here[#here + 1] = Describe(node)
		if node.kind == "Recipe" and node.learnedAt then
			io.write(Encode({ spell = node.id, learnedAt = node.learnedAt }), "\n")
		end
		-- A quest an item starts, such as the one a Craftsman's Writ starts: what it asks for
		-- (cost), who takes it (crs) and where.
		if node.kind == "Quest" and type(node.qss) == "table" then
			io.write(Encode({ quest = node.id, starters = node.qss, cost = node.cost, crs = node.crs,
				lvl = node.lvl, map = Describe(node).map }), "\n")
		end
		local item = node.itemID or (node.kind == "Item" and node.id)
		if item and wanted[item] then
			io.write(Encode({ item = item, category = category, chain = here }), "\n")
		end
	end
	for _, child in ipairs(node.g or node) do
		Walk(child, here, category)
	end
end

local names = {}
for name in pairs(categories) do
	names[#names + 1] = name
end
table.sort(names)
for _, name in ipairs(names) do
	Walk(categories[name], {}, name)
end
