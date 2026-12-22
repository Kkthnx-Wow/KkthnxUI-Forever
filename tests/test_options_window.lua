-- The options window as a whole: every page has a place in the list and an
-- icon, the window builds and opens on the last page, undo puts changes back,
-- and /kk words open a page or a search.

local env = sandbox.env
sandbox:loadCore()
local C = sandbox:setupConfig({})
local K = env.KkthnxUI[1]
env.KkthnxUIDB = env.KkthnxUIDB or {}
-- Read by the undo merge, so it is in place before the files keep a copy.
local now = 100
env.GetTime = function()
	return now
end
for _, file in ipairs({ "Widgets", "ListEditor", "Schema", "State", "Window" }) do
	sandbox:load("Config/GUI/" .. file .. ".lua")
end
local GUI = K.GUI

local function Read(path)
	local f = assert(getfenv(0).io.open(path, "rb"))
	local s = f:read("*a")
	f:close()
	return s
end
local source = Read("Config/GUI/Window.lua"):gsub("\r\n", "\n")
local groups = source:match("local TOP_PAGES.-\nlocal GUI = ")

local byName = {}
for _, page in ipairs(GUI.schema) do
	check(not byName[page.name], "page " .. page.name .. " is listed once")
	byName[page.name] = page
	check(groups:find('"' .. page.name .. '"', 1, true), "page " .. page.name .. " sits in a named group")
	check(GUI.CATEGORY_ICON[page.name], "page " .. page.name .. " has an icon")
	if page.enable then
		check(type(GUI.GetDefault(page.enable)) == "boolean", "page " .. page.name .. "'s main switch is a real on or off setting")
	end
end
for name in groups:gmatch('"(%w+)"') do
	check(byName[name] or name:find("^%u%l+$") and groups:find('L["' .. name .. '"]', 1, true), "the list names a real page, got " .. name)
end

-- Each stored setting is offered on one page only.
local owner = {}
for _, entry in ipairs(GUI.Index()) do
	local path = entry.control.path
	if path then
		local key = table.concat(path, ".")
		check(not owner[key] or owner[key] == entry.control, key .. " has one control, in " .. entry.category.name)
		owner[key] = entry.control
		check(GUI.GetDefault(path) ~= nil, key .. " has a default")
	end
end

-- Undo.
local function Find(...)
	return owner[table.concat({ ... }, ".")]
end
check(GUI.NextUndo() == nil, "nothing to undo at first")
local shake = Find("QoL", "AlertSize")
local before = C.QoL.AlertSize
GUI.ApplyChange(shake, before + 1)
now = now + 5
GUI.ApplyChange(shake, before + 2)
check(GUI.NextUndo() == shake.label, "the last change is next")
GUI.Undo()
check(C.QoL.AlertSize == before + 1, "undo puts back the value before it, got " .. tostring(C.QoL.AlertSize))
GUI.Undo()
check(C.QoL.AlertSize == before, "a second undo steps further back")
check(GUI.NextUndo() == nil, "and then there is nothing left")

-- A drag applies many times and goes back in one press.
now = now + 5
for step = 1, 4 do
	GUI.ApplyChange(shake, before + step)
	now = now + 0.1
end
GUI.Undo()
check(C.QoL.AlertSize == before, "a slider drag is one step, got " .. tostring(C.QoL.AlertSize))

-- So does a page reset.
now = now + 5
GUI.ApplyChange(shake, before + 4)
local sound = Find("QoL", "RareAlertSound")
GUI.ApplyChange(sound, not C.QoL.RareAlertSound)
local changedSound = C.QoL.RareAlertSound
check(GUI.CountChanged(byName.Alerts) == 2, "the page counts its changes, got " .. GUI.CountChanged(byName.Alerts))
check(GUI.ResetCategory(byName.Alerts) == 2 and C.QoL.AlertSize == before, "the reset puts both back")
local _, size = GUI.NextUndo()
check(size == 2, "the reset is one step of two settings")
GUI.Undo()
check(C.QoL.AlertSize == before + 4 and C.QoL.RareAlertSound == changedSound, "undo brings both changes back")
GUI.ResetCategory(byName.Alerts)

-- Setting what is already set leaves no step, and a cancelled edit leaves none.
while GUI.NextUndo() do
	GUI.Undo()
end
now = now + 5
GUI.ApplyChange(shake, C.QoL.AlertSize)
check(GUI.NextUndo() == nil, "an unchanged value is no step")
GUI.ApplyChange(shake, before + 1)
local opened = GUI.BeginEdit()
for step = 2, 3 do
	GUI.ApplyChange(shake, before + step)
	now = now + 5
end
GUI.CancelEdit(shake, opened)
GUI.ApplyChange(shake, before + 1, true)
GUI.Undo()
check(C.QoL.AlertSize == before, "a cancelled edit leaves only the change before it, got " .. tostring(C.QoL.AlertSize))
check(GUI.NextUndo() == nil, "and nothing of its own")

-- Only a drag merges. A box ticked on and off again is two steps.
now = now + 5
local ticked = C.QoL.RareAlertSound
GUI.ApplyChange(sound, not ticked)
GUI.ApplyChange(sound, ticked)
GUI.Undo()
check(C.QoL.RareAlertSound == not ticked, "each tick of a box is its own step")
GUI.Undo()
check(C.QoL.RareAlertSound == ticked and GUI.NextUndo() == nil, "and the next press takes back the other")

-- The scale Auto UI Scale worked out is not a change a page reset takes back.
K:SetConfig({ "General", "AutoScale" }, true)
K:SetConfig({ "General", "UIScale" }, 0.64)
GUI.ResetCategory(byName.General)
check(C.General.UIScale == 0.64, "a page reset leaves the automatic scale alone")

-- Turned off, the scale on screen is kept for the reload.
local auto
for _, control in ipairs(byName.General.controls) do
	if control.path and control.path[2] == "AutoScale" then
		auto = control
	end
end
K.ActiveProfile.General.UIScale = nil
C.General.UIScale = 0.5333
GUI.ApplyChange(auto, false)
check(K.ActiveProfile.General.UIScale == 0.5333, "turning Auto UI Scale off saves the scale on screen")
K.ActiveProfile.General.UIScale = K.Pixel.BestScale()
GUI.ApplyChange(auto, true)
check(K.ActiveProfile.General.UIScale == nil, "turning it on again forgets a scale that was only the automatic one")
GUI.ApplyChange(auto, true)
K.ActiveProfile.General.UIScale = 0.9
C.General.UIScale = 0.5333
GUI.ApplyChange(auto, false)
check(C.General.UIScale == 0.9 and K.ActiveProfile.General.UIScale == 0.9, "one set by hand before is shown and kept")
GUI.ApplyChange(auto, true)
while GUI.NextUndo() do
	GUI.Undo()
end

-- ---------------------------------------------------------------------------
-- The window, with the whole addon logged in
-- ---------------------------------------------------------------------------

local WoWAPI = getfenv(0).require("wowapi")
local game = getfenv(0).require("sandbox").new(sandbox.loadList)
local function Drain()
	for _ = 1, 2000 do
		local fn = game.timers and table.remove(game.timers, 1)
		if not fn then
			return
		end
		fn()
	end
end
WoWAPI.install(game, { class = "WARRIOR" })
for _, path in ipairs(game.loadList) do
	game:load(path)
end
game.env.KkthnxUIDB = nil
game:fire("ADDON_LOADED", "KkthnxUI", false)
Drain()
WoWAPI.setLoggedIn(game)
game:fire("PLAYER_LOGIN")
Drain()
game:fire("PLAYER_ENTERING_WORLD", true, false)
Drain()

GUI = game.ns[1].GUI
-- The two buttons over the page are made once, with the window.
local pageButtons, skinButton = {}, game.ns[1].SkinButton
game.ns[1].SkinButton = function(button, ...)
	local text = button:GetText()
	if text == "Undo" or text == "Reset Page" then
		pageButtons[text] = pageButtons[text] or button
	end
	return skinButton(button, ...)
end
local function Saved()
	return game.env.KkthnxUIDB.gui
end
check(GUI.OpenTo("zzzz nothing") == false, "a word nothing matches opens nothing")
check(GUI.window == nil, "and builds nothing")
check(GUI.OpenTo("Questing") == true, "a page name opens the window")
check(GUI.window and GUI.window:IsShown(), "which is now showing")
check(Saved().page == "Questing", "on that page, which is remembered")
check(GUI.OpenTo("castbar height") == true, "any other words search")
for _, page in ipairs(GUI.schema) do
	local ok, err = pcall(GUI.SelectPage, page.name)
	check(ok, "page " .. page.name .. " builds: " .. tostring(err))
	Drain()
	for text, button in pairs(pageButtons) do
		check(button:IsShown() == (page.controls ~= nil), text .. " shows only on a page with settings, not so on " .. page.name)
	end
end
check(pageButtons["Undo"] and pageButtons["Reset Page"], "both page buttons were checked")
game.ns[1].ToggleConfigGUI()
check(not GUI.window:IsShown(), "the toggle closes it")

-- ---------------------------------------------------------------------------
-- The tooltip of a control in a side panel
-- ---------------------------------------------------------------------------
-- A side panel is a child of the window but stands beside it. Its tooltips were
-- placed beside the window, which put them over the panel's own controls.

do
	local env = game.env
	local function At(frame, left, right)
		rawset(frame, "GetLeft", function()
			return left
		end)
		rawset(frame, "GetRight", function()
			return right
		end)
		rawset(frame, "GetEffectiveScale", function()
			return 1
		end)
	end
	local tip = env.GameTooltip
	rawset(tip, "GetWidth", function()
		return 230
	end)
	rawset(tip, "GetEffectiveScale", function()
		return 1
	end)

	local function Hover(parent, left)
		local row = env.CreateFrame("Frame", nil, parent)
		At(row, left, left + 250)
		GUI.AttachTooltip(row, { label = "Width", tooltip = "A setting." })
		row:GetScript("OnEnter")(row)
		local point, relative, relativePoint, x = tip:GetPoint(tip:GetNumPoints())
		check(relative == row, "the tooltip hangs on the row")
		-- The side of the tooltip that faces the controls, on the screen.
		return point, (relativePoint == "TOPRIGHT" and left + 250 or left) + x
	end

	At(GUI.window, 100, 900)
	local panel = GUI.CreateExtraGUI("TooltipTest", "Test", function() end)
	At(panel, 908, 1228)

	At(env.UIParent, 0, 1920)
	local point, edge = Hover(panel, 930)
	check(point == "TOPLEFT" and edge == 1234, "with room it stands right of the side panel, got " .. tostring(point) .. " " .. tostring(edge))
	point, edge = Hover(GUI.window, 130)
	check(point == "TOPLEFT" and edge == 906, "a control on the page itself still has it right of the window")

	At(env.UIParent, 0, 1400)
	point, edge = Hover(panel, 930)
	check(point == "TOPRIGHT" and edge == 902, "without room it stands left of the side panel, got " .. tostring(point) .. " " .. tostring(edge))
end
