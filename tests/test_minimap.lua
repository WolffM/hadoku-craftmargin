-- The minimap button, under plain Lua 5.1: off until ticked, where it sits on the edge,
-- dragging it round, its clicks, and /tw minimap; and the entry in the minimap's addon list.
-- Usage: lua tests/test_minimap.lua <addon dir> <fixture dir>
local addonDir, dataDir = arg[1], arg[2]
package.path = arg[0]:match("^(.*)/[^/]*$") .. "/?.lua;" .. package.path
local Stub = require("wow_stub")

local failures, checks = 0, 0
local function eq(actual, expected, label)
	checks = checks + 1
	local same = actual == expected
	if type(actual) == "number" and type(expected) == "number" then
		same = math.abs(actual - expected) < 1e-6
	end
	if not same then
		failures = failures + 1
		io.stderr:write(("FAIL %s: got %s, expected %s\n"):format(label, tostring(actual), tostring(expected)))
	end
end

local ns = Stub.LoadAddon(addonDir, dataDir)
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")

eq(rawget(_G, "TradewindsMinimapButton"), nil, "no button until it is asked for")

local switch
for _, frame in ipairs(Stub.frames) do
	if frame.template == "UICheckButtonTemplate" and rawget(frame, "option") == "minimapButton" then switch = frame end
end
eq(switch.Text.text, "Show a minimap button", "the options page has a switch for it")
switch.scripts.OnShow(switch)
eq(switch:GetChecked(), false, "unticked at first")

-- The stub's minimap is 140 across, so the button's centre sits 70 + 5 from the map's.
-- At 225 degrees, the bottom left: 75 * cos(225) = 75 * sin(225) = -53.033.
switch:SetChecked(true)
switch.scripts.OnClick(switch)
local button = TradewindsMinimapButton
local point = button.points[1]
eq(("%s %s %.3f %.3f"):format(point[1], tostring(point[2] == Minimap), point[4], point[5]), "CENTER true -53.033 -53.033",
	"ticked, the button sits on the map's edge at the bottom left")
eq(button.shown and ns.db.options.minimapButton, true, "and shows")

-- Dragged with the cursor 200 above the map's centre (1000, 700): straight up, 90 degrees.
Stub.cursor = { 1000, 900 }
button.scripts.OnDragStart(button)
button.scripts.OnUpdate(button)
point = button.points[1]
eq(("%.0f %.3f %.3f"):format(ns.db.options.minimapAngle, point[4], point[5]), "90 0.000 75.000", "dragging moves it round the edge")
button.scripts.OnDragStop(button)
eq(button.scripts.OnUpdate, nil, "and dropping it stops it following")

button.scripts.OnClick(button, "LeftButton")
eq(TradewindsFrame.shown, true, "a click opens the window")
button.scripts.OnClick(button, "LeftButton")
eq(TradewindsFrame.shown, false, "and another closes it")
button.scripts.OnClick(button, "RightButton")
eq(Stub.openedSettings, 1001, "a right-click opens Tradewinds' options page")

button.scripts.OnEnter(button)
eq(table.concat(Stub.tooltip, " / "), "Tradewinds / Click: open. Right-click: options. Drag: move.", "its tooltip says so")

-- A map made square follows the square's edge: at 225 degrees the corner, (-75, -75).
rawset(_G, "GetMinimapShape", function() return "SQUARE" end)
local x, y = ns.MinimapButton.Offset(225)
eq(("%.3f %.3f"):format(x, y), "-75.000 -75.000", "on a square map, the corner")
x, y = ns.MinimapButton.Offset(0)
eq(("%.3f %.3f"):format(x, y), "75.000 0.000", "and the middle of a side")
rawset(_G, "GetMinimapShape", nil)

SlashCmdList.TRADEWINDS("minimap")
eq(tostring(button.shown) .. " " .. tostring(ns.db.options.minimapButton), "false false", "/tw minimap hides it")
eq(Stub.printed[#Stub.printed], "|cffffd100Tradewinds|r minimap button off.", "and says so")
SlashCmdList.TRADEWINDS("minimap")
eq(tostring(button.shown) .. " " .. tostring(ns.db.options.minimapButton), "true true", "and shows it again")

-- The addon list's entry: the game calls the globals the TOC names, with the addon's name first.
local named = {}
for line in io.lines(addonDir .. "/Tradewinds.toc") do
	local field, value = line:match("^## (AddonCompartmentFunc%a*): (%S+)")
	if field then named[field] = value end
end
eq(("%s %s %s"):format(named.AddonCompartmentFunc, named.AddonCompartmentFuncOnEnter, named.AddonCompartmentFuncOnLeave),
	"Tradewinds_OnAddonCompartmentClick Tradewinds_OnAddonCompartmentEnter Tradewinds_OnAddonCompartmentLeave",
	"the TOC puts Tradewinds in the addon list")
Stub.openedSettings = nil
_G[named.AddonCompartmentFunc]("Tradewinds", "LeftButton")
eq(TradewindsFrame.shown, true, "its entry opens the window")
_G[named.AddonCompartmentFunc]("Tradewinds", "LeftButton")
eq(TradewindsFrame.shown, false, "and closes it")
_G[named.AddonCompartmentFunc]("Tradewinds", "RightButton")
eq(Stub.openedSettings, 1001, "a right-click opens the options page")
_G[named.AddonCompartmentFuncOnEnter]("Tradewinds", Stub.NewWidget("Button"))
eq(table.concat(Stub.tooltip, " / "), "Tradewinds / Click: open. Right-click: options.", "its tooltip has no dragging")
_G[named.AddonCompartmentFuncOnLeave]("Tradewinds", Stub.NewWidget("Button"))

-- After /reload it is back where it was dragged.
ns = Stub.LoadAddon(addonDir, dataDir)
Stub.Fire("ADDON_LOADED", "Tradewinds")
Stub.Fire("PLAYER_LOGIN")
point = TradewindsMinimapButton.points[1]
eq(("%s %.3f %.3f"):format(tostring(TradewindsMinimapButton ~= button), point[4], point[5]), "true 0.000 75.000",
	"after /reload it is built again, where it was left")

io.write(("%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
