-- The shaman totem row above the player frame: an empty slot is faded with no
-- fill, a totem down lights its segment, a totem already drawn is not re-armed,
-- the icons follow their setting, and the row fades out with nothing down.

sandbox:loadCore()
sandbox:setupConfig()
local env = sandbox.env

-- slot -> { start, duration, icon }
local totems = {}
env.GetTotemInfo = function(slot)
	local t = totems[slot]
	if t then
		return true, "Totem " .. slot, t[1], t[2], t[3]
	end
	return true, "", 0, 0, nil
end
local armed = 0
env.GetTotemDuration = function(slot)
	local t = totems[slot]
	return {
		HasSecretValues = function()
			return false
		end,
		GetRemainingDuration = function()
			return t and t[2] or 0
		end,
	}
end
env.SHAMAN_TOTEM_PRIORITIES = { 2, 1, 3, 4 }
env.Enum = env.Enum or {}
env.Enum.StatusBarInterpolation = { Immediate = 0 }
env.Enum.StatusBarTimerDirection = { RemainingTime = 1 }
env.C_Timer = {
	NewTimer = function()
		return { Cancel = function() end }
	end,
	After = function() end,
}

sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/Elements/Forever.lua")
local Module = sandbox:module("UnitFrames")
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]
K.Class = "SHAMAN"
C.Unitframe.Player.Totems = true
C.Unitframe.Player.TotemIcons = true

local frame = sandbox.newFrame(sandbox, "Frame", "KKUI_Player", nil)
Module.Build.Totems(frame)
local element = frame.Totems
check(element and #element == 4, "four totem segments")
check(type(element.Override) == "function", "the row drives its own update")

-- Count timer arms on every bar.
for i = 1, 4 do
	element[i].Bar.SetTimerDuration = function()
		armed = armed + 1
	end
end

local function update()
	element.Override(frame, "PLAYER_TOTEM_UPDATE", 1)
end

-- Nothing down: every segment faded, bars hidden, row fading out.
update()
for i = 1, 4 do
	check(element[i]:GetAlpha() == 0.5, "empty segment " .. i .. " is faded")
	check(not element[i].Bar:IsShown(), "empty segment " .. i .. " shows no fill")
end
check(element.holder.target == 0, "the row fades out with no totem down")

-- Earth down (slot 2, the first segment).
totems[2] = { 100, 300, 136023 }
update()
local earth = element[1]
check(earth:GetAlpha() == 1, "the earth segment lights up")
check(earth.Bar:IsShown(), "the earth segment shows its fill")
check(earth.Icon:IsShown(), "its icon shows")
check(element[2]:GetAlpha() == 0.5, "fire stays faded")
check(element.holder.target == 1, "the row shows with a totem down")
check(armed == 1, "the earth bar is armed once")

-- Another event for the same totem does not re-arm it.
update()
check(armed == 1, "a totem already drawn is left alone")

-- Recast: a new start time arms it again.
totems[2] = { 200, 300, 136023 }
update()
check(armed == 2, "a recast totem is armed again")

-- Icons off: the bar stays, the icon goes.
C.Unitframe.Player.TotemIcons = false
update()
check(earth.Bar:IsShown() and not earth.Icon:IsShown(), "Totem Icons off leaves a plain bar")

-- Recalled early: back to empty.
totems[2] = nil
update()
check(earth:GetAlpha() == 0.5 and not earth.Bar:IsShown(), "a recalled totem's segment empties at once")
check(element.holder.target == 0, "the row fades out again")
