-- Move Blizzard windows: the pure helpers behind Ctrl + wheel sizing (session
-- only, nothing saved) and the Shift + right click reset.

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Misc.MoveFrames = true
C.Misc.MoveFramesScale = true

local env = sandbox.env
-- The module keeps its own reference to IsControlKeyDown, so fake it first.
local ctrl = false
env.IsControlKeyDown = function()
	return ctrl
end
sandbox:load("Modules/Misc/MoveFrames.lua")
local M = sandbox:module("MoveFrames")
check(type(M) == "table" and type(M.NextScale) == "function", "MoveFrames module exposes its helpers")

-- Wheel steps

local function near(a, b)
	return math.abs(a - b) < 1e-9
end

check(near(M.NextScale(1, 1), 1.05) and near(M.NextScale(1, -1), 0.95), "one notch is one step either way")
check(near(M.NextScale(0.83, 1), 0.9) and near(M.NextScale(0.83, -1), 0.8), "a fit-to-screen scale lands on the step grid")
check(near(M.NextScale(1.5, 1), 1.5) and near(M.NextScale(1.48, 1), 1.5), "never past the largest size")
check(near(M.NextScale(0.5, -1), 0.5) and near(M.NextScale(0.52, -1), 0.5), "never under the smallest size")
check(near(M.NextScale(nil, 1), 1.05) and near(M.NextScale(0, -1), 0.95), "no scale reads as Blizzard's own size")
check(near(M.NextScale(1, 3), 1.05), "a fast wheel still moves one step per notch")

-- Corners after a rescale

local corner = M.ScreenCorner(100, 700, 0.8)
check(corner and near(corner[1], 80) and near(corner[2], 560), "corner in screen units")
local x, y = M.CornerOffsets(corner, 1.0)
check(near(x, 80) and near(y, 560), "offsets at a new scale keep the same screen corner")
x, y = M.CornerOffsets(corner, 0.8)
check(near(x, 100) and near(y, 700), "and come back at the old scale")
check(M.ScreenCorner(nil, 700, 1) == nil and M.ScreenCorner(1, 2, 0) == nil, "a frame with no position has no corner")

-- Whose anchor

local UIParent = env.UIParent
check(M.IsOwnAnchor("TOPLEFT", UIParent, "BOTTOMLEFT", 80, 560, { 80, 560 }), "the anchor we set is ours")
check(M.IsOwnAnchor("TOPLEFT", UIParent, "BOTTOMLEFT", 80.05, 560, { 80, 560 }), "rounding in the client does not make it Blizzard's")
check(not M.IsOwnAnchor("TOPLEFT", UIParent, "TOPLEFT", 16, -116, { 80, 560 }), "the panel layout's anchor is Blizzard's")
check(not M.IsOwnAnchor("TOPLEFT", UIParent, "BOTTOMLEFT", 300, 400, { 80, 560 }), "the same kind of anchor elsewhere is not ours")
check(not M.IsOwnAnchor("TOPLEFT", UIParent, "BOTTOMLEFT", 80, 560, nil), "never anchored by us, never ours")

-- Frame paths

local window = sandbox.newFrame(sandbox, "Frame", "KKTestWindow", UIParent)
window.Header = sandbox.newFrame(sandbox, "Frame", nil, window)
env.KKTestWindow = window
check(M.Resolve("KKTestWindow") == window, "a global window by name")
check(M.Resolve("KKTestWindow.Header") == window.Header, "a child by key path")
check(M.Resolve("KKTestWindow.Missing") == nil, "a missing key gives nothing")
env.KKNotAFrame = { foo = 1 }
check(M.Resolve("KKNotAFrame") == nil, "a table that is not a frame gives nothing")

-- Ctrl + wheel capture

local function wheelFrame(name, script)
	local f = sandbox.newFrame(sandbox, "Frame", name, UIParent)
	f.wheel = false
	f.EnableMouseWheel = function(self, on)
		self.wheel = on and true or false
	end
	f.IsMouseWheelEnabled = function(self)
		return self.wheel
	end
	if script then
		f:SetScript("OnMouseWheel", script)
	end
	env[name] = f
	return f
end

local addonList = wheelFrame("AddonList")
local calendar = wheelFrame("CalendarFrame", function() end)
local character = wheelFrame("CharacterFrame")
local paperDoll = wheelFrame("PaperDollFrame")
paperDoll.GetParent = function()
	return character
end

check(M.WantsWheel(addonList) and not M.WantsWheel(calendar), "a window with its own wheel script is left alone")

C.Misc.MoveFramesWorldMap = false
M:OnEnable()
check(M.WheelState(addonList) == "pending" and M.WheelState(calendar) == false, "listed windows wait for Ctrl, the calendar is skipped")
check(M.WheelState(paperDoll) == "pending", "a full size child takes part too")
check(not addonList.wheel and not paperDoll.wheel and not calendar.wheel, "no wheel taken before Ctrl")

ctrl = true
sandbox:fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
check(addonList.wheel and paperDoll.wheel and M.WheelState(addonList) == "hooked", "Ctrl down takes the wheel and hooks the script once")
check(not calendar.wheel, "the calendar keeps its own wheel")

ctrl = false
sandbox:fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
check(not addonList.wheel and not paperDoll.wheel, "Ctrl up gives the plain wheel back")

sandbox:fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(not addonList.wheel, "other modifiers do nothing")

-- In combat a protected window is not touched; the rest still are.
addonList.IsProtected = function()
	return true
end
sandbox.inCombat = true
ctrl = true
sandbox:fire("MODIFIER_STATE_CHANGED", "RCTRL", 1)
check(not addonList.wheel and paperDoll.wheel, "a protected window keeps the wheel off in combat")
ctrl = false
sandbox:fire("MODIFIER_STATE_CHANGED", "RCTRL", 0)
sandbox.inCombat = false
check(not paperDoll.wheel, "and the others let go on Ctrl up")
