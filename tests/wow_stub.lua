-- A small stand-in for the WoW client, enough to load Tradewinds under plain Lua 5.1
-- and drive it: saved variables, events, the frames it builds and their scripts.
-- Reading a global the addon should not rely on is an error, so typos surface.
local Stub = { frames = {}, printed = {}, popups = {}, timers = {}, sellPrice = {}, vendorSeen = {}, tooltipPostCalls = {},
	stackSize = {}, itemInfo = {}, itemStats = {}, inventoryType = {}, itemSpell = {} }

------------------------------------------------------------------------
-- Widgets
------------------------------------------------------------------------
-- Children a Blizzard template gives a frame (parentKey), by name.
local TEMPLATE_CHILDREN = { Inset = true, Text = true, CloseButton = true, NineSlice = true }

local Widget = {}
local methods = {}

local function NewWidget(kind, parent, template)
	local widget = { kind = kind, parent = parent, template = template, scripts = {}, shown = true, children = {},
		session = Stub.session }
	Stub.frames[#Stub.frames + 1] = widget
	return setmetatable(widget, Widget)
end
Stub.NewWidget = NewWidget

function Widget.__index(widget, key)
	if methods[key] then
		return methods[key]
	end
	if type(key) ~= "string" or not key:match("^%u") then
		return nil -- the addon's own fields start lower case, or are set before they are read
	end
	if TEMPLATE_CHILDREN[key] then
		local child = NewWidget("Region", widget)
		rawset(widget, key, child)
		return child
	end
	return function() end -- any other widget method: accepted, does nothing
end

function methods:SetScript(name, handler) self.scripts[name] = handler end
function methods:RegisterEvent(event)
	self.events = self.events or {}
	self.events[event] = true
end
function methods:UnregisterEvent(event)
	if self.events then self.events[event] = nil end
end
function methods:Enable() self.disabled = false end
function methods:Disable() self.disabled = true end
function methods:IsEnabled() return not self.disabled end
function methods:SetEnabled(enabled) self.disabled = not enabled end
function methods:HookScript(name, handler) self.scripts[name] = handler end
function methods:GetScript(name) return self.scripts[name] end
function methods:Show()
	local wasShown = self.shown
	self.shown = true
	if not wasShown and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function methods:Hide()
	local wasShown = self.shown
	self.shown = false
	if wasShown and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:SetShown(shown) if shown then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:SetID(id) self.id = id end
-- Anchors, kept so a test can tell what a widget follows: { point, relativeTo, ... }.
function methods:SetPoint(...) self.points = self.points or {}; self.points[#self.points + 1] = { ... } end
function methods:ClearAllPoints() self.points = {} end
function methods:GetID() return self.id or 0 end
function methods:SetText(text) self.text = text end
function methods:SetTexture(texture) self.texture = texture end
function methods:GetText() return self.text or "" end
function methods:SetChecked(checked) self.checked = checked and true or false end
function methods:GetChecked() return self.checked == true end
function methods:GetParent() return self.parent end
function methods:SetWidth(width) self.width = width end
function methods:SetSize(width, height) self.width, self.height = width, height end
function methods:GetStringWidth() return 100 end
-- 6 a character; a template's label shows the text its button was given.
function methods:GetUnboundedStringWidth()
	return 6 * #(self.text or (self.parent and self.parent.text) or "")
end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
-- Where a frame's centre is on screen, and its scale there; Stub sets them for the minimap.
function methods:GetCenter() return self.centerX, self.centerY end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function methods:CreateTexture() return NewWidget("Texture", self) end
function methods:CreateFontString() return NewWidget("FontString", self) end
function methods:GetFontString()
	self.fontString = self.fontString or NewWidget("FontString", self)
	return self.fontString
end
-- A tooltip other than GameTooltip keeps its own lines, since it was last given an owner.
function methods:SetOwner(owner) self.owner, self.lines = owner, {} end
function methods:AddLine(text) self.lines[#self.lines + 1] = text end
function methods:GetEditBox()
	self.editBox = self.editBox or NewWidget("EditBox", self)
	return self.editBox
end

-- Dropdowns: keep the generator, and build a description the tests can walk.
local function NewMenu()
	local menu = { elements = {} }
	local function Add(kind)
		return function(self, text, a, b, data)
			local element = NewMenu()
			element.kind, element.text, element.data = kind, text, data
			if kind == "button" then
				element.onClick = a
			else
				element.isSelected, element.setSelected = a, b
			end
			self.elements[#self.elements + 1] = element
			return element
		end
	end
	menu.CreateTitle, menu.CreateButton = Add("title"), Add("button")
	menu.CreateRadio, menu.CreateCheckbox = Add("radio"), Add("checkbox")
	function menu:CreateDivider() end
	return menu
end

-- TabSystemTemplate: tabs by label, the selected one, and what a click on one does.
function methods:AddTab(text)
	self.tabLabels = self.tabLabels or {}
	self.tabLabels[#self.tabLabels + 1] = text
	return #self.tabLabels
end
function methods:SetTabSelectedCallback(callback) self.tabSelectedCallback = callback end
function methods:SetTabVisuallySelected(tabID) self.selectedTabID = tabID end
function methods:SetTab(tabID, isUserAction)
	if not self.tabSelectedCallback(tabID, isUserAction) then
		self:SetTabVisuallySelected(tabID)
	end
end

function methods:SetupMenu(generator) self.generator = generator end
function methods:GenerateMenu()
	self.menu = NewMenu()
	self.generator(self, self.menu)
	return self.menu
end

-- Scroll list: draws the first rows the way the real one would.
local VISIBLE_ROWS = 15
function methods:SetDataProvider(provider)
	self.provider = provider
	self.rows = self.rows or {}
	for index = 1, math.min(VISIBLE_ROWS, #provider.list) do
		self.rows[index] = self.rows[index] or NewWidget("Button", self)
		self.view.initializer(self.rows[index], provider.list[index])
	end
	for index = #provider.list + 1, #self.rows do
		self.rows[index] = nil
	end
end
function methods:ForEachFrame(func)
	for _, row in ipairs(self.rows or {}) do func(row) end
end

------------------------------------------------------------------------
-- Globals
------------------------------------------------------------------------
local G = {}

function G.CreateFrame(kind, name, parent, template)
	local frame = NewWidget(kind, parent, template)
	frame.shown = true
	if name then rawset(_G, name, frame) end
	return frame
end
G.UIParent = NewWidget("Frame")
G.UISpecialFrames = {}
G.GameTooltip = NewWidget("GameTooltip")
G.ItemRefTooltip = NewWidget("GameTooltip")
-- GameTooltip keeps the lines added since it was last given an owner in Stub.tooltip.
Stub.tooltip = {}
function G.GameTooltip:SetOwner() Stub.tooltip = {} end
local function AddTooltipLine(tooltip, text)
	if tooltip == G.GameTooltip then
		Stub.tooltip[#Stub.tooltip + 1] = text
	else
		tooltip:AddLine(text)
	end
end
function G.GameTooltip:AddDoubleLine(left, right) AddTooltipLine(self, left .. " " .. right) end
-- What addons asked to add to the tooltips of a kind: Stub.tooltipPostCalls[kind] = { func }.
G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, func)
	Stub.tooltipPostCalls[kind] = Stub.tooltipPostCalls[kind] or {}
	table.insert(Stub.tooltipPostCalls[kind], func)
end }
-- And the item it was last asked to show: an id, or an item string. Showing an item by id
-- runs what addons added to item tooltips, as the game does.
function G.GameTooltip:SetItemByID(itemID)
	Stub.tooltipItem = itemID
	for _, func in ipairs(Stub.tooltipPostCalls[0] or {}) do func(self, { type = 0, id = itemID }) end
end
function G.GameTooltip:SetHyperlink(link) Stub.tooltipItem = link end
-- The item a tooltip shows, as the game's TooltipUtil finds it: the id it was last set to.
G.TooltipUtil = { GetDisplayedItem = function()
	local item = Stub.tooltipItem
	if type(item) == "number" then return "Item " .. item, "item:" .. item, item end
end }
function G.GameTooltip_Hide() end
function G.GameTooltip_AddBlankLineToTooltip() end
G.GameTooltip_SetTitle, G.GameTooltip_AddNormalLine = AddTooltipLine, AddTooltipLine
G.GameTooltip_AddHighlightLine, G.GameTooltip_AddDisabledLine = AddTooltipLine, AddTooltipLine
G.GameTooltip_AddInstructionLine, G.GameTooltip_AddErrorLine = AddTooltipLine, AddTooltipLine
function G.GameTooltip_AddColoredLine(tooltip, text) AddTooltipLine(tooltip, text) end
-- A name and an amount on one line: "name: amount".
function G.GameTooltip_AddColoredDoubleLine(tooltip, left, right) AddTooltipLine(tooltip, left .. ": " .. right) end
-- Options > AddOns. Stub.settings is the category last added: { frame, name }.
-- Stub.openedSettings is the category ID last opened.
G.Settings = {
	RegisterCanvasLayoutCategory = function(frame, name)
		return { frame = frame, name = name, GetID = function() return 1001 end }
	end,
	RegisterAddOnCategory = function(category) Stub.settings = category end,
	OpenToCategory = function(categoryID) Stub.openedSettings = categoryID end,
}
-- A round minimap 140 across, its centre at (1000, 700) on a screen of scale 1; the cursor
-- is wherever Stub.cursor puts it.
G.Minimap = NewWidget("Minimap")
G.Minimap.width, G.Minimap.height, G.Minimap.centerX, G.Minimap.centerY = 140, 140, 1000, 700
Stub.cursor = { 0, 0 }
function G.GetCursorPosition() return Stub.cursor[1], Stub.cursor[2] end

function G.CreateScrollBoxListLinearView()
	local view = {}
	function view:SetElementExtent(extent) self.extent = extent end
	function view:SetElementInitializer(kind, initializer) self.initializer = initializer end
	return view
end
G.ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, _bar, view) box.view = view end }
G.ScrollBoxConstants = { RetainScrollPosition = true }
function G.CreateDataProvider(list) return { list = list } end

function G.PanelTemplates_SetNumTabs(frame, count) frame.numTabs = count end
function G.PanelTemplates_SetTab(frame, tab) frame.selectedTab = tab end

G.StaticPopupDialogs = {}
function G.StaticPopup_Show(which, text, _, data)
	local dialog = NewWidget("Dialog")
	dialog.which, dialog.data, dialog.textArg = which, data, text
	Stub.popups[#Stub.popups + 1] = dialog
	local info = StaticPopupDialogs[which]
	if info.OnShow then info.OnShow(dialog, data) end
	return dialog
end
function G.StaticPopup_StandardEditBoxOnEscapePressed() end

local function Color()
	return { WrapTextInColorCode = function(_, text) return text end }
end
G.RED_FONT_COLOR, G.GREEN_FONT_COLOR, G.ORANGE_FONT_COLOR = Color(), Color(), Color()
G.NORMAL_FONT_COLOR, G.HIGHLIGHT_FONT_COLOR = Color(), Color()
-- Grey is the one colour that says something on its own, so it shows: [text].
G.GRAY_FONT_COLOR = { WrapTextInColorCode = function(_, text) return "[" .. text .. "]" end }
G.ITEM_QUALITY_COLORS = {}
for quality = 0, 7 do G.ITEM_QUALITY_COLORS[quality] = { color = Color() } end
G.ACCEPT, G.CANCEL, G.CLOSE = "Accept", "Cancel", "Close"

-- The coin icons, as letters: the game's are "%d|T...UI-GoldIcon:%d:%d:2:0|t".
G.GOLD_AMOUNT_TEXTURE, G.SILVER_AMOUNT_TEXTURE, G.COPPER_AMOUNT_TEXTURE = "%dg", "%ds", "%dc"
G.GOLD_AMOUNT_SYMBOL, G.SILVER_AMOUNT_SYMBOL, G.COPPER_AMOUNT_SYMBOL = "G", "S", "C"
G.ENABLE_COLORBLIND_MODE = "0"
-- The game's sell frame's labels, as the client's GlobalStrings have them.
G.AUCTION_HOUSE_QUANTITY_LABEL = "Quantity"
G.AUCTION_HOUSE_UNIT_PRICE_LABEL = "Unit Price"
G.AUCTION_HOUSE_TOTAL_PRICE_LABEL = "Total Price"
G.AUCTION_HOUSE_DEPOSIT_LABEL = "Deposit"
G.AUCTION_HOUSE_DURATION_LABEL = "Duration"
G.AUCTION_HOUSE_BUY_BUTTON = "Buy"
G.AUCTION_HOUSE_BUYOUT_BUTTON = "Buyout"
-- Stub.colorblind switches the game's colorblind mode.
G.CVarCallbackRegistry = { GetCVarValueBool = function(_, name) return name == "colorblindMode" and Stub.colorblind == true end }
function G.GetMoneyString(copper)
	return ("%dg %ds %dc"):format(copper / 10000, copper / 100 % 100, copper % 100)
end
function G.FormatLargeNumber(amount) return tostring(amount) end
function G.print(...) Stub.printed[#Stub.printed + 1] = table.concat({ ... }, " ") end
function G.wipe(tbl) for key in pairs(tbl) do tbl[key] = nil end return tbl end
G.time, G.date = os.time, os.date
function G.PlaySound() end
G.SOUNDKIT = setmetatable({}, { __index = function() return 1 end })
-- Set Stub.modifiedClick to click with shift held; the link it puts into chat is kept.
function G.IsModifiedClick() return Stub.modifiedClick == true end
-- Set Stub.controlDown to click with ctrl held.
function G.IsControlKeyDown() return Stub.controlDown == true end
function G.HandleModifiedItemClick(link)
	Stub.chatLink = link
	return true
end
G.SlashCmdList = {}

G.C_Timer = { After = function(_, func) Stub.timers[#Stub.timers + 1] = func end }
G.C_Texture = { GetAtlasInfo = function() return {} end }
G.C_Item = {
	-- An id, an item string or a link. Loaded when it has a vendor price (Stub.sellPrice) or
	-- Stub.itemInfo[id] = { quality, level, class, required level, subclass }.
	GetItemInfo = function(item)
		local itemID = tonumber(item) or tonumber(item:match("item:(%d+)"))
		local info = Stub.itemInfo[itemID]
		local price = Stub.sellPrice[itemID] or (info and 0)
		if price then
			local link = type(item) == "string" and item or ("item:" .. itemID)
			return "Item " .. itemID, "|H" .. link .. "|h", info and info[1] or 1, info and info[2] or 1, info and info[4] or 1, "", "", 1, "",
				1, price, info and info[3], info and info[5]
		end
	end,
	-- Stub.itemStats[link or id]: what the game says an item adds.
	GetItemStats = function(link)
		return Stub.itemStats[link] or Stub.itemStats[tonumber(link:match("item:(%d+)"))]
	end,
	-- Stub.inventoryType[id].
	GetItemInventoryTypeByID = function(itemID) return Stub.inventoryType[itemID] end,
	GetItemIconByID = function() return 134400 end,
	-- Stub.stackSize[item id], 20 when not set; false while it is loading.
	GetItemMaxStackSizeByID = function(itemID)
		local stack = Stub.stackSize[itemID]
		if stack == false then return nil end
		return stack or 20
	end,
	GetItemNameByID = function() return nil end,
	-- Stub.itemSpell[item id]: the spell its use casts.
	GetItemSpell = function(item)
		local spellID = Stub.itemSpell[tonumber(item) or tonumber(item:match("item:(%d+)"))]
		if spellID then
			return "Spell " .. spellID, spellID
		end
	end,
	-- By where the item is: what Stub.Place makes.
	DoesItemExist = function(place) return place.gone ~= true end,
	GetItemID = function(place) return place.itemID end,
	GetItemLink = function(place) return place.link end,
	GetItemName = function(place) return place.name end,
	RequestLoadItemDataByID = function(itemID) Stub.requested = (Stub.requested or 0) + 1 end,
}
G.Enum = {
	GameRule = { PvPRuleset = 1, RPRuleset = 2 }, BankType = { Character = 0, Account = 2 }, TooltipDataType = { Item = 0 },
	AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4, TimeRemaining = 5 },
	ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 }, AuctionStatus = { Active = 0, Sold = 1 },
}
Stub.rules = { [1] = true, [2] = true }
G.C_GameRules = { IsGameRuleActive = function(rule) return Stub.rules[rule] == true end }
function G.GetCurrentRegion() return 1 end
function G.GetCVar() return "US" end
-- Names the server has answered with; anything else is still "Retrieving data".
Stub.npcNames, Stub.questTitles, Stub.reputation, Stub.currency, Stub.questsDone = {}, {}, {}, {}, {}
G.RETRIEVING_DATA, G.UNKNOWN = "Retrieving data", "Unknown"
for standing, label in pairs({ [4] = "Neutral", [5] = "Friendly", [6] = "Honored", [7] = "Revered", [8] = "Exalted" }) do
	G["FACTION_STANDING_LABEL" .. standing] = label
end
G.issecretvalue = function() return false end
-- An item's tooltip: Stub.itemLines[itemID] = { { leftText, rightText }, ... } after its name.
Stub.itemLines = {}
G.ITEM_MIN_LEVEL, G.SPEED = "Requires Level %d", "Speed"
local function ItemTooltip(itemID)
	local lines = { { leftText = "Item " .. itemID } }
	for _, line in ipairs(Stub.itemLines[itemID] or {}) do lines[#lines + 1] = { leftText = line[1], rightText = line[2] } end
	return { lines = lines }
end
G.C_TooltipInfo = {
	GetHyperlink = function(link)
		local itemID = tonumber(link:match("^item:(%d+)"))
		if itemID then return ItemTooltip(itemID) end
		local name = Stub.npcNames[tonumber(link:match("^unit:Creature%-0%-0%-0%-0%-(%d+)%-0000000000$"))]
		return { lines = { { leftText = name or RETRIEVING_DATA } } }
	end,
	GetItemByID = ItemTooltip,
}
G.C_QuestLog = {
	GetTitleForQuestID = function(questID) return Stub.questTitles[questID] end,
	RequestLoadQuestByID = function() end,
	IsQuestFlaggedCompleted = function(questID) return Stub.questsDone[questID] == true end,
}
G.C_Reputation = { GetFactionDataByID = function(factionID)
	return Stub.reputation[factionID] and { reaction = Stub.reputation[factionID] }
end }
G.C_CurrencyInfo = { GetCurrencyInfo = function(currencyID)
	return Stub.currency[currencyID] and { quantity = Stub.currency[currencyID] }
end }
Stub.faction = "Alliance"
-- The auctioneer or other NPC the character is talking to has Stub.npcFaction, nil for none.
function G.UnitFactionGroup(unit)
	if unit == "npc" then return Stub.npcFaction end
	return Stub.faction
end
-- Forever has no realm names: a character has a surname, which UnitFullName returns in
-- the realm's place, and GetRealmName is empty.
Stub.character = { guid = "Player-91-0000000A", name = "Kythe", surname = "Fiddlepaw", class = "PRIEST", level = 60 }
function G.UnitClass() return "Class", Stub.character.class end
function G.UnitLevel() return Stub.character.level end
-- What the character wears: slot -> link.
Stub.equipped = {}
function G.GetInventoryItemLink(_, slot) return Stub.equipped[slot] end
function G.UnitGUID() return Stub.character.guid end
function G.UnitName() return Stub.character.name end
function G.UnitFullName() return Stub.character.name, Stub.character.surname end
function G.GetRealmName() return "" end

-- Bags and bank tabs by container id, each a list of slots: false for an empty one, or
-- what Stub.Slot makes. Stub.bankTabs lists the container ids of a bank type's tabs; a
-- bank type without a list cannot be viewed.
Stub.containers, Stub.bankTabs = {}, {}
-- A merchant's buyback list, the newest last: { link, name, price (of the stack), count }.
Stub.buyback = {}
function G.GetNumBuybackItems() return #Stub.buyback end
function G.GetBuybackItemInfo(index)
	local entry = Stub.buyback[index]
	if entry then return entry.name, 0, entry.price, entry.count, -1, true, false end
end
function G.GetBuybackItemLink(index) return Stub.buyback[index] and Stub.buyback[index].link end
G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
G.C_Container = {
	GetContainerNumSlots = function(bag) return #(Stub.containers[bag] or {}) end,
	GetContainerItemInfo = function(bag, slot) return Stub.containers[bag][slot] or nil end,
}
G.C_Bank = {
	FetchPurchasedBankTabData = function(bankType)
		local tabs = {}
		for index, bag in ipairs(Stub.bankTabs[bankType] or {}) do tabs[index] = { ID = bag } end
		return tabs
	end,
	CanViewBank = function(bankType) return Stub.bankTabs[bankType] ~= nil end,
}
-- The open loot window: { itemID, units } a slot.
Stub.loot = {}
function G.GetNumLootItems() return #Stub.loot end
function G.GetLootSlotLink(slot)
	local itemID = Stub.loot[slot][1]
	return ("|cffffffff|Hitem:%d::::::::60:0::::|h[Item %d]|h|r"):format(itemID, itemID)
end
function G.GetLootSlotInfo(slot) return 0, "Item " .. Stub.loot[slot][1], Stub.loot[slot][2] end
-- A slot's contents as the game describes them. bonus: the one bonus list of a variant.
function Stub.Slot(itemID, count, bound, bonus)
	local link = ("|cffffffff|Hitem:%d::::::::60:0:::%s|h[Item %d]|h|r"):format(itemID, bonus and ("1:" .. bonus) or "", itemID)
	return { itemID = itemID, stackCount = count, isBound = bound == true, hyperlink = link }
end

-- A function called after another, as the game lets an addon listen in on its own.
function G.hooksecurefunc(owner, name, hook)
	if type(owner) ~= "table" then
		owner, name, hook = _G, owner, name
	end
	local original = owner[name]
	rawset(owner, name, function(...)
		local results = { original(...) }
		hook(...)
		return unpack(results)
	end)
end

-- The auction house, as far as posting goes. An item is posted from where it is: a place
-- Stub.Place makes, or one in the bags (ItemLocation). A deposit is so much a unit, whatever
-- the length of the auction. Stub.confirmPost makes a post wait for ConfirmPost, as the game
-- does for some; Stub.posts keeps every post and confirmation asked for.
Stub.commodityDeposit = {}
function Stub.Place(itemID, name, deposit, bonus)
	Stub.commodityDeposit[itemID] = deposit
	return { itemID = itemID, name = name, deposit = deposit, link = Stub.Slot(itemID, 1, false, bonus).hyperlink }
end
-- A post as Stub.posts keeps it: "PostItem 2770 3 20 - 150", the bid "-" when there is none.
local function Posted(kind, place, duration, count, bid, buyout)
	if buyout == nil and kind:match("Commodity$") then bid, buyout = nil, bid end
	Stub.posts[#Stub.posts + 1] = table.concat({ kind, place.itemID or "gone", duration, count, bid or "-", buyout }, " ")
end
Stub.posts = {}
G.C_AuctionHouse = {
	PostItem = function(...) Posted("PostItem", ...) return Stub.confirmPost == true end,
	PostCommodity = function(...) Posted("PostCommodity", ...) return Stub.confirmPost == true end,
	ConfirmPostItem = function(...) Posted("ConfirmPostItem", ...) end,
	ConfirmPostCommodity = function(...) Posted("ConfirmPostCommodity", ...) end,
	CalculateItemDeposit = function(place, _, count) return place.deposit * count end,
	CalculateCommodityDeposit = function(itemID, _, count) return Stub.commodityDeposit[itemID] * count end,
	-- Searching: Stub.commodityResults[item id] lists { quantity, unitPrice }, cheapest first,
	-- and Stub.commodityTotal[item id] the units listed in all, loaded or not; Stub.browseResults
	-- is what a browse shows.
	GetCommoditySearchResultsQuantity = function(itemID)
		return Stub.commodityTotal[itemID] or 0
	end,
	GetNumCommoditySearchResults = function(itemID) return #(Stub.commodityResults[itemID] or {}) end,
	GetCommoditySearchResultInfo = function(itemID, index)
		local result = (Stub.commodityResults[itemID] or {})[index]
		return result and { itemID = itemID, quantity = result[1], unitPrice = result[2], owners = { result[3] and "Kythe" or "Seller" },
			containsOwnerItem = result[3] == true, numOwnerItems = result[3] and result[1] or 0 }
	end,
	GetBrowseResults = function() return Stub.browseResults end,
	-- A full scan: ReplicateItems counts the asking; the test fires REPLICATE_ITEM_LIST_UPDATE
	-- as the server's answer. Stub.replicate lists the auctions from index 0:
	-- { item id, count, buyout of them all, bonus list or nil, loaded = false }. An auction
	-- not loaded has no link and says so, until the test loads it.
	ReplicateItems = function() Stub.replicateAsked = (Stub.replicateAsked or 0) + 1 end,
	GetNumReplicateItems = function() return #Stub.replicate end,
	GetReplicateItemInfo = function(index)
		local auction = Stub.replicate[index + 1]
		local loaded = auction.loaded ~= false
		return loaded and ("Item " .. auction[1]) or nil, nil, auction[2], 1, true, 1, nil, 0, 0, auction[3], 0,
			nil, nil, nil, nil, 0, auction[1], loaded
	end,
	GetReplicateItemLink = function(index)
		local auction = Stub.replicate[index + 1]
		if auction.loaded == false then return nil end
		local item = auction[4] and ("item:%d::::::::::::1:%d"):format(auction[1], auction[4]) or ("item:" .. auction[1])
		return "|cffffffff|H" .. item .. "|h[Item " .. auction[1] .. "]|h|r"
	end,
}
Stub.replicate = {}
Stub.commodityResults, Stub.commodityTotal, Stub.browseResults = {}, {}, {}

-- Searching, buying and selling as Tradewinds' own Shopping and Selling pages do it. What is
-- sent to the server goes into Stub.sent, as "browse Herb A", "search 100", "sell 100",
-- "start 100 20", "confirm 100 20", "cancel", "bid 7 3000"; the test fires the answer.
-- Stub.isItem[item id] makes an item gear-like, one auction each, not a commodity;
-- Stub.isEquipment[item id] makes it gear the game sells by its sell search.
-- Stub.itemResults[item id] lists its auctions: { auction id, quantity, buyout, mine }.
-- Stub.throttled holds messages back until AUCTION_HOUSE_THROTTLED_SYSTEM_READY.
-- Stub.unsellable[item id] is what the house takes no auction of.
Stub.sent, Stub.isItem, Stub.isEquipment, Stub.itemResults, Stub.unsellable = {}, {}, {}, {}, {}
local function Sent(...) Stub.sent[#Stub.sent + 1] = table.concat({ ... }, " ") end
local function Key(itemID) return { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
local function AtPlace(place)
	local slot = place.bag and Stub.containers[place.bag] and Stub.containers[place.bag][place.slot]
	return slot and slot.itemID == place.itemID and slot or nil
end
local AuctionHouse = G.C_AuctionHouse
AuctionHouse.MakeItemKey = Key
function AuctionHouse.GetItemKeyInfo(key)
	return { itemID = key.itemID, itemName = "Item " .. key.itemID, isCommodity = not Stub.isItem[key.itemID],
		isEquipment = Stub.isEquipment[key.itemID] == true }
end
function AuctionHouse.IsThrottledMessageSystemReady() return Stub.throttled ~= true end
function AuctionHouse.SendBrowseQuery(query) Sent("browse", query.searchString) end
-- Stub.separateOwnerItems is what the last search asked: yours one auction a row, or not.
function AuctionHouse.SendSearchQuery(key, _, separateOwnerItems)
	Stub.separateOwnerItems = separateOwnerItems
	Sent("search", key.itemID)
end
function AuctionHouse.SendSellSearchQuery(key, _, separateOwnerItems)
	Stub.separateOwnerItems = separateOwnerItems
	Sent("sell", key.itemID)
end
function AuctionHouse.GetNumItemSearchResults(key) return #(Stub.itemResults[key.itemID] or {}) end
function AuctionHouse.GetItemSearchResultInfo(key, index)
	local auction = (Stub.itemResults[key.itemID] or {})[index]
	return auction and { itemKey = key, auctionID = auction[1], quantity = auction[2], buyoutAmount = auction[3],
		containsOwnerItem = auction[4] == true, owners = { auction[4] and "Kythe" or "Seller" } }
end
function AuctionHouse.StartCommoditiesPurchase(itemID, count) Sent("start", itemID, count) end
function AuctionHouse.ConfirmCommoditiesPurchase(itemID, count) Sent("confirm", itemID, count) end
function AuctionHouse.CancelCommoditiesPurchase() Sent("cancel") end
function AuctionHouse.PlaceBid(auctionID, amount) Sent("bid", auctionID, amount) end
function AuctionHouse.CloseAuctionHouse() Sent("close") end
-- The character's own auctions: Stub.owned lists them as the game gives them
-- (OwnedAuctionInfo); Stub.cancelCost[auction id] is what cancelling one costs.
Stub.owned, Stub.cancelCost = {}, {}
function AuctionHouse.QueryOwnedAuctions() Sent("owned") end
function AuctionHouse.GetOwnedAuctions() return Stub.owned end
function AuctionHouse.CancelAuction(auctionID) Sent("cancel auction", auctionID) end
function AuctionHouse.GetCancelCost(auctionID) return Stub.cancelCost[auctionID] or 0 end
-- The bands of time left, as retail has them: the least and most seconds of each.
local BANDS = { [0] = { 0, 1800 }, [1] = { 1800, 7200 }, [2] = { 7200, 43200 }, [3] = { 43200, 172800 } }
function AuctionHouse.GetTimeLeftBandInfo(band) return BANDS[band][1], BANDS[band][2] end
function AuctionHouse.SupportsCopperValues() return Stub.noCopper ~= true end
function AuctionHouse.IsSellItemValid(place)
	local slot = AtPlace(place)
	return slot ~= nil and not Stub.unsellable[slot.itemID]
end
function AuctionHouse.GetItemKeyFromItem(place) return Key(place.itemID) end
function AuctionHouse.GetItemCommodityStatus(place)
	return Stub.isItem[place.itemID] and Enum.ItemCommodityStatus.Item or Enum.ItemCommodityStatus.Commodity
end
-- What the bags hold of the item: every unit of a commodity, every copy of an item.
function AuctionHouse.GetAvailablePostCount(place)
	local count = 0
	for _, slots in pairs(Stub.containers) do
		for _, slot in ipairs(slots) do
			if slot and slot.itemID == place.itemID then count = count + slot.stackCount end
		end
	end
	return count
end
-- A place in the bags, as the game's ItemLocation gives it: what the slot held when made.
G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
	local held = Stub.containers[bag][slot]
	return { bag = bag, slot = slot, itemID = held.itemID, link = held.hyperlink, name = "Item " .. held.itemID,
		deposit = Stub.commodityDeposit[held.itemID] or 0 }
end }
-- The money input of the game: what was typed is MoneyInputFrame_SetCopper's, until a test
-- types into it with Stub.TypeMoney. Setting it calls its value-changed function later, as
-- the game's does: its boxes' OnTextChanged comes after SetCopper has returned (which is
-- why the game's MoneyInputFrame counts the changes it expects), here at Stub.RunTimers.
function G.MoneyInputFrame_SetCopper(frame, copper)
	local changed = frame.copperValue ~= copper
	frame.copperValue = copper
	if changed and frame.onValueChanged then Stub.timers[#Stub.timers + 1] = frame.onValueChanged end
end
function G.MoneyInputFrame_GetCopper(frame) return frame.copperValue or 0 end
function G.MoneyInputFrame_SetOnValueChangedFunc(frame, func) frame.onValueChanged = func end
function G.MoneyInputFrame_SetCopperShown(frame, shown) frame.copperShown = shown end
function Stub.TypeMoney(frame, copper)
	frame.copperValue = copper
	frame.onValueChanged()
end
function G.PanelTemplates_SelectTab(tab) tab.selected = true end
function G.PanelTemplates_DeselectTab(tab) tab.selected = false end
-- A tab sized to its text: the label it had then and the padding and least width asked for.
function G.PanelTemplates_TabResize(tab, padding, _, minWidth)
	tab.resized = { tab.text, padding, minWidth }
end
-- The game's clock in seconds, the same all through one frame of it.
Stub.frameTime = 1
function G.GetTime() return Stub.frameTime end
Stub.money = 1000000
function G.GetMoney() return Stub.money end

-- The mailbox. Stub.inbox lists the mails, newest first: { sender, subject, money,
-- daysLeft, canReply, invoice = { kind, name, other, bid, deposit, cut, count },
-- items = { [attachment] = { id, name, count, bonus } } }. Taking money or items out asks
-- the server and changes nothing: the test changes Stub.inbox and fires MAIL_INBOX_UPDATE,
-- as the server's answer would.
Stub.inbox = {}
function G.GetInboxNumItems() return #Stub.inbox, #Stub.inbox end
function G.GetInboxHeaderInfo(index)
	local mail = Stub.inbox[index]
	local attached = 0
	for _ in pairs(mail.items or {}) do attached = attached + 1 end
	return nil, nil, mail.sender, mail.subject, mail.money or 0, 0, mail.daysLeft or 30, attached > 0 and attached or nil,
		false, nil, nil, mail.canReply == true
end
function G.GetInboxInvoiceInfo(index)
	local invoice = Stub.inbox[index].invoice
	if invoice then
		return invoice.kind, invoice.name, invoice.other, invoice.bid, invoice.bid, invoice.deposit, invoice.cut, 0, 0, 0,
			invoice.count
	end
end
function G.GetInboxItem(index, attachment)
	local item = (Stub.inbox[index].items or {})[attachment]
	if item then return item.name, item.id, 134400, item.count, 1, true end
end
function G.GetInboxItemLink(index, attachment)
	local item = (Stub.inbox[index].items or {})[attachment]
	return item and Stub.Slot(item.id, item.count, false, item.bonus).hyperlink
end
function G.TakeInboxMoney() end
function G.TakeInboxItem() end
function G.AutoLootMailItem() end
G.C_Mail = { IsCommandPending = function() return Stub.mailPending == true end }
-- Sending: Stub.sendMail = { price (with any gold sent), money (gold sent), items = { [slot] =
-- { id, name, count, bonus } } } is what the send screen holds; SendMail asks the server, and the test fires its answer.
G.ATTACHMENTS_MAX_SEND = 12
Stub.sendMail = { price = 0, items = {} }
function G.GetSendMailItem(slot)
	local item = Stub.sendMail.items[slot]
	if item then return item.name, item.id, 134400, item.count, 1 end
end
function G.GetSendMailItemLink(slot)
	local item = Stub.sendMail.items[slot]
	return item and Stub.Slot(item.id, item.count, false, item.bonus).hyperlink
end
function G.GetSendMailPrice() return Stub.sendMail.price end
function G.GetSendMailMoney() return Stub.sendMail.money or 0 end
function G.SendMail() end
G.AUCTION_EXPIRED_MAIL_SUBJECT, G.AUCTION_REMOVED_MAIL_SUBJECT = "Auction expired: %s", "Auction cancelled: %s"

Stub.professions = {}
function G.GetProfessions() return unpack(Stub.professions, 1, 5) end
-- Stub.professions holds skill lines, which stand for the index too; Stub.professionRank[skill line]
-- is the skill, 1 when not set.
Stub.professionRank = {}
-- Stub.professionName[skill line] is its name.
Stub.professionName = {}
function G.GetProfessionInfo(skillLine)
	return Stub.professionName[skillLine] or "name", 1, Stub.professionRank[skillLine] or 1, 300, 0, 0, skillLine
end
Stub.known = {}
G.C_TradeSkillUI = { GetRecipeInfo = function(spell) return { learned = Stub.known[spell] == true } end }
G.C_SpellBook = { IsSpellKnown = function() return false end }
-- Spell names by number: Stub.spellNames.
Stub.spellNames = { [13262] = "Disenchant" }
G.C_Spell = { GetSpellName = function(spellID) return Stub.spellNames[spellID] end }

Stub.merchant = {}
function G.GetMerchantNumItems() return #Stub.merchant end
function G.GetMerchantItemID(index) return Stub.merchant[index].id end
G.C_MerchantFrame = { GetItemInfo = function(index) return Stub.merchant[index] end }

-- The part of Auctionator's shopping list API (v1) the addon uses, as Auctionator 358 has it:
-- lists of search strings, an exact search quoted, the quantity the last of 14 fields, the tier
-- "#" when not given; a list made under a name it already has replaces it.
-- Stub.shoppingLists[name] holds each list; Stub.UseAuctionator() makes it present.
Stub.shoppingLists = {}
local function ShoppingString(term)
	local query = term.isExact and ('"' .. term.searchString .. '"') or term.searchString
	return query .. ";;;;;;;;;;;#;;" .. tostring(term.quantity ~= 0 and term.quantity or "")
end
-- With withTooltips, its tooltips too: Stub.auctionatorTooltips switches its auction line,
-- which shows Stub.auctionatorPrices[item id], times Stub.auctionatorCount with shift.
Stub.auctionatorTooltips, Stub.auctionatorPrices = true, {}
function Stub.UseAuctionator(withTooltips)
	local Auctionator
	Auctionator = { API = { v1 = {
		ConvertToSearchString = function(_, term) return ShoppingString(term) end,
		CreateShoppingList = function(_, name, strings)
			local copy = {}
			for index, text in ipairs(strings) do copy[index] = text end
			Stub.shoppingLists[name] = copy
		end,
		-- Opens its Shopping tab and searches the terms; an error unless the auction house is open.
		MultiSearchAdvanced = function(caller, terms)
			if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
				error(caller .. ": Auction house is not open")
			end
			local searched = {}
			for index, term in ipairs(terms) do searched[index] = ShoppingString(term) end
			Stub.auctionatorSearch = searched
		end,
	} },
		Config = { Options = { AUCTION_TOOLTIPS = "auction_tooltips" },
			Get = function(option) return option == "auction_tooltips" and Stub.auctionatorTooltips end },
		Locales = { Apply = function(key) return key == "AUCTION" and "Auction" or key end },
		Tooltip = {
			AddAuctionTip = function(tooltipFrame, auctionPrice, countString, cannotAuction)
				if cannotAuction or not Stub.auctionatorTooltips then return end
				tooltipFrame:AddDoubleLine("Auction" .. countString, auctionPrice and ("Auctionator " .. auctionPrice) or "Unknown")
			end,
		},
	}
	-- What Auctionator adds to an item's tooltip, after the game's own lines.
	if withTooltips then
		G.TooltipDataProcessor.AddTooltipPostCall(0, function(tooltip, data)
			local count, price = Stub.auctionatorCount, Stub.auctionatorPrices[data.id]
			Auctionator.Tooltip.AddAuctionTip(tooltip, price and price * (count or 1), count and (" x" .. count) or "", false)
		end)
	end
	rawset(_G, "Auctionator", Auctionator)
end

-- Globals the addon probes for and may find missing.
local OPTIONAL = {
	TradewindsDB = true, TradewindsCharDB = true, Tradewinds_Recipes = true, Tradewinds_Prices = true,
	Auctionator = true, TradewindsFrame = true, AuctionHouseFrame = true,
	AUCTION_EXPIRED_MAIL_SUBJECT = true, AUCTION_REMOVED_MAIL_SUBJECT = true, GetInboxItemLink = true,
	GetMinimapShape = true, TradewindsMinimapButton = true,
}

for name, value in pairs(G) do rawset(_G, name, value) end
setmetatable(_G, {
	__index = function(_, name)
		if OPTIONAL[name] then return nil end
		error("the addon read an undefined global: " .. tostring(name), 2)
	end,
})

------------------------------------------------------------------------
-- Driving the addon
------------------------------------------------------------------------
-- Loads the files the addon's TOC lists, in its order; Data\ files come from dataDir.
-- afterData, if given, is called with each data file's name once it has run, so a test
-- can change the data before the addon reads it.
function Stub.LoadAddon(addonDir, dataDir, afterData)
	local ns = {}
	-- A new session, as after /reload: the frames and tooltip hooks of an earlier load hear
	-- no more events.
	Stub.session = (Stub.session or 0) + 1
	Stub.tooltipPostCalls = {}
	for line in io.lines(addonDir .. "/Tradewinds.toc") do
		line = line:gsub("%s+$", "")
		if line ~= "" and not line:match("^#") then
			local data = line:match("^Data\\(.+)$")
			local chunk, problem = loadfile(data and (dataDir .. "/" .. data) or (addonDir .. "/" .. line))
			if not chunk then error(problem) end
			chunk("Tradewinds", ns)
			if data and afterData then
				afterData(data)
			end
		end
	end
	Stub.ns = ns
	return ns
end

-- An event reaches the frames that registered for it, as in the game.
function Stub.Fire(event, ...)
	for _, frame in ipairs(Stub.frames) do
		if frame.scripts.OnEvent and frame.events and frame.events[event] and frame.session == Stub.session then
			frame.scripts.OnEvent(frame, event, ...)
		end
	end
end

function Stub.RunTimers()
	local due = Stub.timers
	Stub.timers = {}
	for _, func in ipairs(due) do func() end
end

-- First widget made from a template, in creation order.
function Stub.FindByTemplate(template, nth)
	local seen = 0
	for _, frame in ipairs(Stub.frames) do
		if frame.template == template then
			seen = seen + 1
			if seen == (nth or 1) then return frame end
		end
	end
	error("no widget was made from " .. template)
end

-- The widget made from a template whose label reads text, as one finds a tick box by eye.
function Stub.FindByLabel(template, text)
	for _, frame in ipairs(Stub.frames) do
		if frame.template == template and rawget(frame, "Text") and frame.Text.text == text then return frame end
	end
	error(("no %s reads %q"):format(template, text))
end

return Stub
