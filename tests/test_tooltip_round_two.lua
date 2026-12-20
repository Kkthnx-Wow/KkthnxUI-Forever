-- Tooltip and service fixes: a tooltip rebuilt with shift goes away with the
-- mouse, a late item level read leaves the next request alone, the last unit's
-- health does not stay on an object, shared media that loads after us is found,
-- and the chat debug hooks wait until they are asked for.
local env = sandbox.env
local now = 100
env.GetTime = function()
	return now
end
env.Enum = { TooltipDataType = { Item = 0, Spell = 1, Unit = 2, Object = 4 }, TooltipDataLineType = { None = 0 } }
local post, linePre = {}, nil
env.TooltipDataProcessor = {
	AddTooltipPostCall = function(kind, fn)
		post[kind] = post[kind] or {}
		table.insert(post[kind], fn)
	end,
	AddLinePreCall = function(_, fn)
		linePre = fn
	end,
}
env.LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Mage" }
env.LOCALIZED_CLASS_NAMES_FEMALE = {}
local realMedia
env.LibStub = function(name)
	return name == "LibSharedMedia-3.0" and realMedia or nil
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})

-- ---------------------------------------------------------------------------
-- Shared media from an addon that loads after this one
-- ---------------------------------------------------------------------------
sandbox:fire("ADDON_LOADED", "Other")
check(K.LibSharedMedia == nil, "nothing to find yet")
local registered, callback = {}, nil
realMedia = {
	Register = function(_, kind, name)
		registered[kind .. name] = true
	end,
	HashTable = function(_, kind)
		return kind == "statusbar" and { TheirBar = "their\\bar" } or {}
	end,
	Fetch = function(_, _, name)
		return "path\\" .. name
	end,
	RegisterCallback = function(_, _, fn)
		callback = fn
	end,
}
sandbox:fire("ADDON_LOADED", "MediaPack")
check(K.LibSharedMedia == realMedia and registered.statusbarFlat, "the library is taken over and gets our media")
check(C.Media.Statusbars.TheirBar == "their\\bar", "and we get theirs")
callback(nil, "statusbar", "LateBar")
check(C.Media.Statusbars.LateBar == "path\\LateBar", "also what comes later")

-- ---------------------------------------------------------------------------
-- The unit tooltip and shift
-- ---------------------------------------------------------------------------
local tt = env.CreateFrame("Frame", "GameTooltip")
env.GameTooltip = tt
local info, worldCursor = nil, true
tt.GetPrimaryTooltipInfo = function()
	return info
end
tt.GetUnit = function()
	return "Name", "mouseover"
end
tt.IsForbidden = function()
	return false
end
tt.SetUnit = function()
	info = { getterName = "GetUnit" }
end
env.C_TooltipInfo = {
	GetWorldCursor = function()
		return worldCursor and {} or nil
	end,
}
local isPlayer = true
env.UnitExists = function()
	return true
end
env.UnitIsPlayer = function()
	return isPlayer
end
env.UnitCreatureType = function()
	return "Humanoid"
end
sandbox:load("Modules/Tooltip/Core.lua")
sandbox:load("Modules/Tooltip/HealthBar.lua")
sandbox:load("Modules/Tooltip/UnitInfo.lua")
local Tip = sandbox:module("Tooltip")
C.Tooltip.ShowItemLevel, C.Tooltip.ItemLevelOnShift = true, true
Tip:SetupUnitInfo()

info = { getterName = "GetWorldCursor" }
tt:Show()
sandbox:fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
sandbox:fire("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
sandbox:fire("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
check(tt:IsShown(), "with the mouse still on the unit it stays")
worldCursor = false
sandbox:fire("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
check(not tt:IsShown(), "the mouse off the unit, the rebuilt tooltip goes")

info = { getterName = "GetUnit" }
tt:Show()
sandbox:fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
sandbox:fire("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
check(tt:IsShown(), "a unit frame's tooltip is left to the frame")

info, worldCursor = { getterName = "GetWorldCursor" }, true
sandbox:fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
info, worldCursor = { getterName = "GetBagItem" }, false
sandbox:fire("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
check(tt:IsShown(), "a tooltip somebody else set since is left alone")

local owner = "world"
tt.GetOwner = function()
	return owner
end
info, worldCursor = { getterName = "GetWorldCursor" }, true
sandbox:fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
owner, worldCursor = "button", false
sandbox:fire("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
check(tt:IsShown(), "plain text a button put on it is left alone too")

check(linePre(tt, { leftText = "Mage" }) == true, "a player's class line is folded in")
isPlayer = false
check(not linePre(tt, { leftText = "Mage" }), "an NPC titled Mage keeps its title")

Tip.tooltipUnit = "mouseover"
for _, fn in ipairs(post[4] or {}) do
	fn(tt)
end
check(Tip.tooltipUnit == nil, "an object forgets the unit before it")

-- ---------------------------------------------------------------------------
-- Inspect
-- ---------------------------------------------------------------------------
local cleared, guids = 0, { mouseover = "A" }
env.UnitGUID = function(unit)
	return guids[unit]
end
env.UnitIsUnit = function()
	return false
end
env.CanInspect = function()
	return true
end
env.InCombatLockdown = function()
	return false
end
env.NotifyInspect = function() end
env.ClearInspectPlayer = function()
	cleared = cleared + 1
end
env.InspectFrame = env.CreateFrame("Frame", "InspectFrame")
env.InspectFrame:Hide()
env.InspectFrame.unit = nil
local again
K.GetInspectAverage = function(unit)
	if guids[unit] == "A" then
		return nil, "partial"
	end
	return 50
end
K.LoadMissingGear = function(_, fn)
	again = fn
	return true
end
sandbox:load("Modules/Tooltip/Inspect.lua")
Tip:SetupInspect()
tt.NumLines = function()
	return 1
end
tt.AddLine = function() end
tt:Show()
now = 200
Tip:AddInspectInfo(tt, "mouseover")
table.remove(sandbox.timers, 1)()
sandbox.timers = {}
sandbox:fire("INSPECT_READY", "A")
check(type(again) == "function", "the first player's gear is still loading")
guids.mouseover, now = "B", 210
Tip:AddInspectInfo(tt, "mouseover")
table.remove(sandbox.timers, 1)()
local before = cleared
again()
check(cleared == before, "giving up on the first player keeps the request for the second")
sandbox:fire("INSPECT_READY", "B")
check(cleared == before + 1, "the last one done lets go")

env.InspectFrame.unit = "target"
now = 300
env.NotifyInspect("target")
guids.mouseover = "C"
sandbox.timers = {}
Tip:AddInspectInfo(tt, "mouseover")
check(#sandbox.timers == 0, "no request while the inspect window waits for its own")
now = 400
Tip:AddInspectInfo(tt, "mouseover")
check(#sandbox.timers == 1, "a window that never got its answer does not block for good")

-- ---------------------------------------------------------------------------
-- Chat debug hooks
-- ---------------------------------------------------------------------------
env.ChatFrame1 = env.CreateFrame("Frame", "ChatFrame1")
env.GeneralDockManager = env.CreateFrame("Frame", "GeneralDockManager")
local stock = function() end
env.FCF_DockFrame = stock
K.Print = function() end
sandbox:load("Modules/Chat/Debug.lua")
sandbox:module("ChatDebug"):OnEnable()
check(env.FCF_DockFrame == stock, "with the stream off nothing of the game's is hooked")
K.Debug.Toggle("chat")
check(env.FCF_DockFrame ~= stock, "switched on, the hooks go in at once")
local hooked = env.FCF_DockFrame
K.Debug.Toggle("chat")
K.Debug.Toggle("chat")
check(env.FCF_DockFrame == hooked, "and only once")
check(K.Debug.Get("auras") ~= nil, "the aura stream is listed from the start")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
