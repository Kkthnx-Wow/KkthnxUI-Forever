-- The GCD bar opens as a cast starts, not only when the spell goes off, and
-- closes when the cooldown is gone early.
local env = sandbox.env
local now, active, secret = 100, false, false
env.GetTime = function()
	return now
end
local duration = {
	HasSecretValues = function()
		return secret
	end,
	IsActive = function()
		return active
	end,
	GetRemainingDuration = function()
		return 1.5
	end,
}
env.C_Spell = {
	GetSpellCooldownDuration = function()
		return duration
	end,
	GetSpellTexture = function()
		return 1
	end,
}
local timer
env.C_Timer = {
	NewTimer = function(_, fn)
		timer = { fn = fn }
		function timer:Cancel()
			self.cancelled = true
		end
		return timer
	end,
}
env.UnitAffectingCombat = function()
	return false
end
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C = env.KkthnxUI[2]
C.Misc.GCDBar = true
K.CreateMover = function() end

local bar
local create = env.CreateFrame
env.CreateFrame = function(kind, name, ...)
	local frame = create(kind, name, ...)
	if name == "KKUI_GCDBar" then
		bar = frame
		bar.KKUI_Mover = false
	end
	return frame
end
sandbox:load("Modules/Misc/GCDBar.lua")
local GCD = K:GetModule("GCDBar")
GCD.RegisterUnitEvent = function() end
GCD.RegisterEvent = function() end
GCD:OnEnable()
check(bar and not bar:IsShown(), "the bar starts hidden")

active = true
GCD:SPELL_UPDATE_COOLDOWN()
check(not bar:IsShown(), "cooldown chatter alone opens nothing")

GCD:UNIT_SPELLCAST_START(nil, "player", nil, 116)
check(bar:IsShown(), "a cast with the cooldown running opens the bar")

active = false
GCD:SPELL_UPDATE_COOLDOWN()
check(not bar:IsShown() and timer.cancelled, "a cancelled cast closes it")

GCD:UNIT_SPELLCAST_START(nil, "player", nil, 116)
check(not bar:IsShown(), "no cooldown yet, so nothing to show")
active = true
GCD:SPELL_UPDATE_COOLDOWN()
check(bar:IsShown(), "the cooldown arriving just after the start opens it")
timer.fn()
check(not bar:IsShown(), "and it closes on time")

GCD:SPELL_UPDATE_COOLDOWN()
check(not bar:IsShown(), "one cast opens it once")
