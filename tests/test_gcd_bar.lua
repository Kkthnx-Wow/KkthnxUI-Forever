-- The GCD bar opens as a cast starts, not only when the spell goes off, and
-- closes when the cooldown is gone early.
local env = sandbox.env
local now, active, secret = 100, false, false
local began = 100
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
	GetStartTime = function()
		return began
	end,
	GetRemainingDuration = function()
		return 1.5
	end,
}
env.C_Spell = {
	GetSpellCooldownDuration = function()
		return duration
	end,
	GetSpellTexture = function(id)
		return id
	end,
	IsAutoRepeatSpell = function(id)
		return id == 75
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
active, began = true, 102
GCD:SPELL_UPDATE_COOLDOWN()
check(bar:IsShown(), "the cooldown arriving just after the start opens it")
timer.fn()
check(not bar:IsShown(), "and it closes on time")

GCD:SPELL_UPDATE_COOLDOWN()
check(not bar:IsShown(), "one cast opens it once")

-- Auto Shot goes off in the middle of another spell's global cooldown.
began = 200
GCD:UNIT_SPELLCAST_SUCCEEDED(nil, "player", nil, 133)
local seen
env.C_Spell.GetSpellTexture = function(id)
	seen = id
	return id
end
GCD:UNIT_SPELLCAST_SUCCEEDED(nil, "player", nil, 75)
check(seen == nil, "a spell that did not start the running cooldown leaves the icon alone")
began = 201.5
GCD:UNIT_SPELLCAST_SUCCEEDED(nil, "player", nil, 2136)
check(seen == 2136, "the next spell that starts one takes it")

-- The update for the next cooldown can come before that spell's SUCCEEDED.
began = 203
GCD:SPELL_UPDATE_COOLDOWN()
GCD:UNIT_SPELLCAST_SUCCEEDED(nil, "player", nil, 585)
check(seen == 585, "an update in between does not keep the icon on the old spell")

-- An update for an instant's cooldown, Auto Shot, then the instant itself.
began = 205
GCD:SPELL_UPDATE_COOLDOWN()
GCD:UNIT_SPELLCAST_SUCCEEDED(nil, "player", nil, 75)
check(seen == 585, "Auto Shot never takes the icon")
GCD:UNIT_SPELLCAST_SUCCEEDED(nil, "player", nil, 2136)
check(seen == 2136, "and the instant still gets it")

-- A queued cast begins while the cooldown before it is still running.
GCD:UNIT_SPELLCAST_START(nil, "player", nil, 116)
active = false
timer.fn()
check(not bar:IsShown(), "the old cooldown ends")
active, began = true, 207
GCD:SPELL_UPDATE_COOLDOWN()
check(bar:IsShown(), "and the cooldown of the queued cast still opens the bar")
