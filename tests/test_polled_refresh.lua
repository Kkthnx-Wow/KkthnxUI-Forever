-- Target of target and focus target (UnitFrames/Core.lua). oUF only polls them,
-- and in a dungeon the poll cannot tell that the unit changed, as the GUID is
-- secret. So they refresh when you change your target or focus, and when that
-- unit turns to somebody else.
local env = sandbox.env
local K = sandbox:loadCore()
sandbox:setupConfig({})

local refreshed = {}
local oUF = K.oUF or sandbox.ns.oUF or {}
sandbox.ns.oUF, K.oUF = oUF, oUF
oUF.SetActiveStyle = function() end
oUF.Spawn = function(_, unit)
	local frame = env.CreateFrame("Button", nil, env.UIParent)
	frame.PortraitHolder = false
	frame.UpdateAllElements = function()
		refreshed[unit] = (refreshed[unit] or 0) + 1
	end
	return frame
end
K.CreateMover = function() end
local registered = {}
local create = env.CreateFrame
env.CreateFrame = function(...)
	local frame = create(...)
	frame.RegisterEvent = function(_, event)
		registered[#registered + 1] = { frame = frame, event = event }
	end
	frame.RegisterUnitEvent = function(_, event, unit)
		registered[#registered + 1] = { frame = frame, event = event, unit = unit }
	end
	return frame
end
sandbox:load("Modules/UnitFrames/Core.lua")
local Module = sandbox:module("UnitFrames")
local C = env.KkthnxUI[2]

local function fire(event, unit)
	for _, r in ipairs(registered) do
		if r.event == event and (not r.unit or r.unit == unit) then
			r.frame:GetScript("OnEvent")(r.frame, event, unit)
		end
	end
end

for _, def in ipairs({ { "targettarget", "TargetOfTarget", "PLAYER_TARGET_CHANGED", "target" }, { "focustarget", "FocusTarget", "PLAYER_FOCUS_CHANGED", "focus" } }) do
	local unit, key, changed, owner = unpack(def)
	registered = {}
	C.Unitframe[key].Enable = true
	Module:SpawnUnit({ unit = unit, key = key, style = "Small", mover = key .. "Frame", point = { "CENTER", "UIParent", "CENTER", 0, 0 } })
	refreshed[unit] = 0
	fire(changed)
	check(refreshed[unit] == 1, unit .. " refreshes when you change your " .. owner)
	fire("UNIT_TARGET", owner)
	check(refreshed[unit] == 2, unit .. " refreshes when your " .. owner .. " turns to somebody else")
	fire("UNIT_TARGET", "nameplate3")
	check(refreshed[unit] == 2, unit .. " leaves other units' targets alone")
end
