-- Tradewinds: a button on the minimap's edge that opens the window. Off until ticked under
-- Options > AddOns, or by /tw minimap. Click opens or closes the window, right-click the
-- options page; dragging moves it round the edge, and where it stays is saved. The entry in
-- the minimap's addon list (the TOC's AddonCompartmentFunc) is always there and clicks alike.
local _, ns = ...

local Button = {}
ns.MinimapButton = Button

local ICON = "Interface\\Icons\\INV_Misc_Coin_02" -- the TOC's IconTexture
local START_ANGLE = 225 -- degrees from the map's right, counterclockwise: bottom left
local OUTSIDE = 5 -- how far beyond the map's edge the button's centre sits

local button

-- A click on the button or the addon list's entry: the window, or with the right button the options.
local function Click(mouseButton)
	if mouseButton == "RightButton" then
		ns.UI:OpenSettings()
	else
		ns.UI:Toggle()
	end
end

local function ShowTooltip(owner, hint)
	GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
	GameTooltip_SetTitle(GameTooltip, "Tradewinds")
	GameTooltip_AddInstructionLine(GameTooltip, hint)
	GameTooltip:Show()
end

-- Where on the edge the button sits for an angle, from the map's centre. A map some other
-- addon made square (it says so through GetMinimapShape) has its edge followed instead.
local function Offset(angle)
	local x, y = math.cos(math.rad(angle)), math.sin(math.rad(angle))
	local halfWidth = Minimap:GetWidth() / 2 + OUTSIDE
	local halfHeight = Minimap:GetHeight() / 2 + OUTSIDE
	local shape = rawget(_G, "GetMinimapShape")
	if shape and shape() ~= "ROUND" then
		local reach = math.max(math.abs(x), math.abs(y))
		x, y = x / reach, y / reach
	end
	return x * halfWidth, y * halfHeight
end
Button.Offset = Offset

local function Place()
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", Offset(ns.db.options.minimapAngle))
end

-- While dragged, the button follows the cursor's direction from the map's centre.
local function Follow()
	local centreX, centreY = Minimap:GetCenter()
	local cursorX, cursorY = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	local angle = math.deg(math.atan2(cursorY / scale - centreY, cursorX / scale - centreX))
	ns.db.options.minimapAngle = angle % 360
	Place()
end

local function Build()
	button = CreateFrame("Button", "TradewindsMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetPoint("TOPLEFT", 7, -5)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	icon:SetPoint("TOPLEFT", 7, -6)
	button.icon = icon

	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")

	-- Pressed, the icon sinks a pixel, as the game's own minimap buttons do.
	button:SetScript("OnMouseDown", function()
		icon:SetPoint("TOPLEFT", 8, -7)
	end)
	button:SetScript("OnMouseUp", function()
		icon:SetPoint("TOPLEFT", 7, -6)
	end)
	button:SetScript("OnClick", function(_, mouseButton)
		Click(mouseButton)
	end)
	button:SetScript("OnDragStart", function(self)
		self:LockHighlight()
		GameTooltip:Hide()
		self:SetScript("OnUpdate", Follow)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnlockHighlight()
		icon:SetPoint("TOPLEFT", 7, -6)
	end)
	button:SetScript("OnEnter", function(self)
		ShowTooltip(self, "Click: open. Right-click: options. Drag: move.")
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

-- Shows the button when ticked and hides it when not; built only once it is first wanted.
function Button:Update()
	if not ns.db.options.minimapButton then
		if button then
			button:Hide()
		end
		return
	end
	if not button then
		Build()
	end
	Place()
	button:Show()
end

function Button:SetShown(shown)
	ns.db.options.minimapButton = shown
	Button:Update()
end

-- The addon list's entry. The game calls these by the names the TOC gives, with the addon's
-- name first, then the mouse button clicked or the menu line pointed at.
function Tradewinds_OnAddonCompartmentClick(_, mouseButton)
	Click(mouseButton)
end

function Tradewinds_OnAddonCompartmentEnter(_, line)
	ShowTooltip(line, "Click: open. Right-click: options.")
end

function Tradewinds_OnAddonCompartmentLeave()
	GameTooltip:Hide()
end
