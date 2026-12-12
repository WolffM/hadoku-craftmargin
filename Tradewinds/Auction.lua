-- Tradewinds' own pages of the auction house, Shopping, Selling and Cancelling, for players
-- without Auctionator, whose tabs of those names they stand in for. With Auctionator loaded they are
-- not made at all.
-- Nothing is written into the game's frame: tabs of Tradewinds' own hang after its
-- Auctions tab, and a frame of Tradewinds' own covers the game's while one of them is
-- chosen. Anything that changes what the game's frame shows, a click on one of its tabs
-- among them, takes that frame away again (hooksecurefunc on its SetDisplayMode).
local _, ns = ...
local W = ns.Widgets

local Pages = {}
ns.AuctionPages = Pages

local SHOPPING, SELLING, CANCELLING = "shopping", "selling", "cancelling"
Pages.SHOPPING, Pages.SELLING, Pages.CANCELLING = SHOPPING, SELLING, CANCELLING
local ORDER = { SHOPPING, SELLING, CANCELLING }
local LABELS = { [SHOPPING] = "Shopping", [SELLING] = "Selling", [CANCELLING] = "Cancelling" }
-- The game sizes its own auction house tabs to their text on showing them, with this padding
-- and least width (AuctionHouseFrameTabMixin:OnShow, Blizzard_AuctionHouseTab.lua).
local TAB_PADDING, TAB_MIN_WIDTH = 20, 70
-- And places them a little apart, each after the last: PanelTemplates_SetNumTabs anchors its
-- tabs this way when the auction house loads (PanelTemplates_AnchorTabs), whatever its XML
-- says. Overlapping them by its XML's -15 stacked ours one on another in the game.
local TAB_GAP = 3

local frame, holder, money
local tabs = {}    -- page -> its tab
local modules = {} -- page -> what draws it: { Build(self, parent), SetShown(self, shown) }
local current      -- the page shown, or nil while the game's own frame is
local isOpen = false
-- The page the game's frame last took over from, and when: a bag item right-clicked while
-- Selling showed goes to the game's sell frame first, in the same frame of the game.
local left, leftAt

-- Whether Tradewinds shows pages of its own at the auction house: not beside Auctionator's.
function Pages:Wanted()
	return Auctionator == nil
end

function Pages:Register(page, module)
	modules[page] = module
end

-- The page shown, or nil.
function Pages:Current()
	return current
end

local function UpdateMoney()
	if money then
		money:SetText(W.Money(GetMoney()))
	end
end

-- Takes Tradewinds' page away, leaving the game's own frame as it was.
function Pages:HidePage()
	if not frame then
		return
	end
	current = nil
	for _, tab in pairs(tabs) do
		PanelTemplates_DeselectTab(tab)
	end
	for _, module in pairs(modules) do
		module:SetShown(false)
	end
	frame:Hide()
end

-- Shows one of Tradewinds' pages over the game's frame; false when it cannot be.
function Pages:Show(page)
	if not frame or not isOpen then
		return false
	end
	current = page
	for name, tab in pairs(tabs) do
		if name == page then
			PanelTemplates_SelectTab(tab)
		else
			PanelTemplates_DeselectTab(tab)
		end
	end
	frame:SetTitle("Tradewinds " .. LABELS[page])
	frame:Show()
	for name, module in pairs(modules) do
		if name ~= page then
			module:SetShown(false)
		end
	end
	modules[page]:SetShown(true)
	UpdateMoney()
	return true
end

-- The frame over the game's, the same size, with the credit Umbral Market asks for and
-- the character's money, which it covers.
local function Build()
	frame = CreateFrame("Frame", "TradewindsAuctionFrame", UIParent, "ButtonFrameTemplate")
	frame:SetAllPoints(AuctionHouseFrame)
	frame:SetFrameStrata("HIGH")
	frame:EnableMouse(true)
	frame:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Coin_02")
	frame.Inset:Hide()
	-- Its close button closes the auction house, as the game's own does.
	frame.CloseButton:SetScript("OnClick", function()
		C_AuctionHouse.CloseAuctionHouse()
	end)
	frame:Hide()

	local credit = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	credit:SetPoint("BOTTOMRIGHT", -12, 9)
	credit:SetText(ns.CREDIT)
	money = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	money:SetPoint("BOTTOMLEFT", 14, 9)

	for _, page in ipairs(ORDER) do
		local parent = CreateFrame("Frame", nil, frame)
		parent:SetAllPoints()
		parent:Hide()
		modules[page]:Build(parent)
	end

	-- The tabs live as long as the auction house is open, whichever frame shows.
	holder = CreateFrame("Frame", nil, UIParent)
	holder:SetAllPoints(AuctionHouseFrame)
	holder:SetFrameStrata(AuctionHouseFrame:GetFrameStrata())
	local previous = AuctionHouseFrame.Tabs[#AuctionHouseFrame.Tabs]
	for _, page in ipairs(ORDER) do
		-- The game's own tab template, placed as the game places its tabs.
		local tab = CreateFrame("Button", nil, holder, "AuctionHouseFrameTabTemplate")
		tab:SetText(LABELS[page])
		-- Made inside a frame already shown, the tab hears no OnShow until the auction house
		-- opens again, and stays the template's 10 wide: sized here to its word.
		PanelTemplates_TabResize(tab, TAB_PADDING, nil, TAB_MIN_WIDTH)
		tab:SetPoint("TOPLEFT", previous, "TOPRIGHT", TAB_GAP, 0)
		tab:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			Pages:Show(page)
		end)
		PanelTemplates_DeselectTab(tab)
		tabs[page] = tab
		previous = tab
	end

	hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", function()
		left, leftAt = current, GetTime()
		if current then
			Pages:HidePage()
		end
	end)
	-- A bag item right-clicked while Selling showed: the game's sell frame takes it, and
	-- Selling takes it back.
	hooksecurefunc(AuctionHouseFrame, "SetPostItem", function(_, location)
		local was, at = left, leftAt
		left, leftAt = nil, nil
		if was == SELLING and at == GetTime() and Pages:Show(SELLING) then
			modules[SELLING]:SelectLocation(location)
		end
	end)
end

local function OnOpen()
	-- The game loads its auction house the first time it is opened: the frame may come
	-- after the event.
	if not isOpen or not Pages:Wanted() or not AuctionHouseFrame or not AuctionHouseFrame.AuctionsTab then
		return
	end
	if not frame then
		Build()
	end
	holder:Show()
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_MONEY")
events:SetScript("OnEvent", function(_, event, name)
	if event == "AUCTION_HOUSE_SHOW" then
		isOpen = true
		OnOpen()
	elseif event == "ADDON_LOADED" then
		if name == "Blizzard_AuctionHouseUI" then
			OnOpen()
		end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		isOpen = false
		Pages:HidePage()
		if holder then
			holder:Hide()
		end
	else
		UpdateMoney()
	end
end)
