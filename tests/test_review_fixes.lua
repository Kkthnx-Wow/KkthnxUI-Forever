-- Smaller fixes that share one login: the pull countdown (Misc/PullCountdown.lua)
-- and which debuffs a frame shows by reaction (UnitFrames/Elements/Auras.lua).

local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})

-- Pull countdown

local said, tick, inCombat = {}, nil, false
env.IsInGroup = function()
	return true
end
env.UnitAffectingCombat = function()
	return inCombat
end
env.UnitName = function()
	return nil
end
env.C_ChatInfo = {
	SendChatMessage = function(text)
		said[#said + 1] = text
	end,
}
env.C_Timer.NewTicker = function(_, fn)
	tick = fn
	return {
		Cancel = function()
			tick = nil
		end,
	}
end
K.GroupChannel = function()
	return "PARTY"
end
K.ChatLocked = function()
	return false
end
C.PullCountdown.Enable = true
sandbox:load("Modules/Misc/PullCountdown.lua")
local Pull = sandbox:module("PullCountdown")

Pull:Start("30")
local steps = 0
while tick and steps < 60 do
	tick()
	steps = steps + 1
end
check(steps == 30, "30 seconds are counted, got " .. steps)
check(table.concat(said, "|", 2) == "20..|10..|5..|4..|3..|2..|1..|" .. env.KkthnxUI[3]["Pull!"], "only the tens and the last five are posted, got " .. table.concat(said, "|", 2))

said = {}
Pull:Start("10")
tick()
inCombat = true
tick()
check(tick == nil and #said == 1, "a fight that starts early ends it without a word")

-- Debuffs by reaction

K.oUF = {}
sandbox:load("Modules/UnitFrames/Core.lua")
local filters, hostile = {}, true
K.CreateAuraContainer = function(_, opts)
	return { __kkuiOpts = opts, SetUnit = function() end }
end
K.SetAuraFilter = function(_, key, filter)
	filters[key] = filter
end
local element
K.oUF.AddElement = function(_, name, update, enable)
	if name == "KKUIAuras" then
		element = { update = update, enable = enable }
	end
end
env.UnitCanAttack = function()
	return hostile
end
sandbox:load("Modules/UnitFrames/Elements/Auras.lua")
local Frames = sandbox:module("UnitFrames")
C.Unitframe.Auras.OnlyPlayerDebuffs = true
local handlers = {}
local frame = {
	unit = "target",
	RegisterEvent = function(_, event, fn)
		handlers[event] = fn
	end,
}
Frames.Build.Auras(frame, { Width = 220, Debuffs = true, Buffs = true })
element.enable(frame)
element.update(frame)
check(filters.debuffs == "HARMFUL|PLAYER", "an enemy shows only your debuffs")
check(filters.buffs == "HELPFUL", "every buff shows")
hostile = false
handlers.UNIT_FLAGS(frame, "UNIT_FLAGS", "focus")
check(filters.debuffs == "HARMFUL|PLAYER", "another unit's change is not ours")
handlers.UNIT_FLAGS(frame, "UNIT_FLAGS", "target")
check(filters.debuffs == "HARMFUL", "a friend shows them all")
check(handlers.UNIT_FACTION, "and a unit that changes sides is noticed")
C.Unitframe.Auras.OnlyPlayerDebuffs = false
hostile = true
element.update(frame)
check(filters.debuffs == "HARMFUL", "with the option off everything shows")

-- The filters of a single frame.
frame.__kkuiKey = "Target"
local function Shows(debuffs, buffs, label)
	element.update(frame)
	check(filters.debuffs == debuffs and filters.buffs == buffs, label .. ", got " .. tostring(filters.debuffs) .. " and " .. tostring(filters.buffs))
end
local target = C.Unitframe.Target
Shows("HARMFUL", "HELPFUL", "a new profile shows everything")
target.BuffFilter, target.EnemyBuffFilter, target.DebuffFilter, target.EnemyDebuffFilter = "Castable", "Dispel", "Dispel", "Mine"
Shows("HARMFUL|PLAYER", "HELPFUL|RAID_PLAYER_DISPELLABLE", "an enemy uses the two for enemies")
hostile = false
Shows("HARMFUL|RAID_PLAYER_DISPELLABLE", "HELPFUL|RAID", "a friend the two for friends")
hostile = true
C.Unitframe.Auras.OnlyPlayerDebuffs = true
target.EnemyDebuffFilter = "All"
Shows("HARMFUL", "HELPFUL|RAID_PLAYER_DISPELLABLE", "All beats Only My Debuffs")
target.EnemyDebuffFilter = "nonsense"
Shows("HARMFUL", "HELPFUL|RAID_PLAYER_DISPELLABLE", "an unknown value cuts nothing")
check(Frames.EnemyDebuffFilter({ EnemyDebuffFilter = "Default" }) == "HARMFUL|PLAYER", "Follow General follows it")
C.Unitframe.Auras.OnlyPlayerDebuffs = false

-- The group rows: one group with everything, or the dispels and the boss ones.
local rows
K.CreateAuraContainer = function(_, opts)
	rows = #opts.slots
	return { __kkuiOpts = opts }
end
local function Rows(key, mode, shared)
	C.Unitframe[key].GroupDebuffFilter, C.Unitframe.GroupDispelOnly = mode, shared
	local member = { __kkuiKey = key, Health = {} }
	if key == "Raid" then
		Frames.Build.RaidDebuffs(member, 3, 16)
	else
		Frames.Build.GroupDebuffs(member, 3, 20)
	end
	return rows
end
for _, key in ipairs({ "Party", "Raid", "Pet" }) do
	check(Rows(key, "Default", true) == 2 and Rows(key, "Default", false) == 1, key .. " follows the shared setting")
	check(Rows(key, "All", true) == 1 and Rows(key, "Dispel", false) == 2, key .. " can have its own")
end
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))

-- Escape (Core/Dialog.lua)

local fighting = false
env.InCombatLockdown = function()
	return fighting
end
sandbox:load("Core/Dialog.lua")
local keyPanel = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
local passes, listens
keyPanel.SetPropagateKeyboardInput = function(_, on)
	assert(not fighting, "refused in a fight")
	passes = on
end
keyPanel.EnableKeyboard = function(_, on)
	listens = on
end
K.TakeEscape(keyPanel, function() end)
keyPanel:Show()
keyPanel:GetScript("OnKeyDown")(keyPanel, "ESCAPE")
check(passes == false, "Escape itself does not reach the game")
sandbox:runTimers()
check(passes == true and listens == true, "the next key does, with the panel still open")
keyPanel:GetScript("OnKeyDown")(keyPanel, "ESCAPE")
fighting = true
sandbox:runTimers()
check(listens == false, "a fight that starts right then gets the keyboard")
