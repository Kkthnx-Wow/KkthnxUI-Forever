-- Combat text core (CombatText/Core.lua): turning the module on hands the
-- game's own floating combat text over (three CVars are zeroed and the player's
-- values kept), turning it off puts them back, and none of that happens in
-- combat. Also pins the school colour lookup.

local env = sandbox.env

local cvars = {
	enableFloatingCombatText = "1",
	floatingCombatTextCombatDamage_v2 = "1",
	floatingCombatTextCombatHealing_v2 = "0",
}
local setThrows = false
local refused
local writes = {}
env.GetCVar = function(name)
	return cvars[name]
end
env.SetCVar = function(name, value)
	if setThrows then
		error("SetCVar refused")
	end
	-- Refused without saying so.
	if name == refused then
		return
	end
	writes[#writes + 1] = name
	cvars[name] = tostring(value)
	return true
end

-- Counts the secret checks, so K.IsReadable can be seen to ask first.
local secretCalls = 0
env.issecretvalue = function()
	secretCalls = secretCalls + 1
	return false
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/CombatText/Core.lua")
sandbox:load("Modules/CombatText/Engine.lua")
local Module = sandbox:module("CombatText")
local C = env.KkthnxUI[2]

check(C.CombatText.Enable == false, "off by default")
check(C.CombatText.FontSize == 18 and C.CombatText.CritScale == 1.5, "size defaults")
check(C.CombatText.IncomingStyle == "ARC" and C.CombatText.AlertStyle == "STRAIGHT", "style defaults")
check(C.CombatText.LowHealthPercent == 35 and C.CombatText.CooldownList == "", "alert defaults")
check(Module:IsRunning() == false, "not running while off")

C.CombatText.Enable = true
Module:Apply()
check(Module:IsRunning() == true, "running once enabled")
check(cvars.enableFloatingCombatText == "0", "overhead text zeroed")
check(cvars.floatingCombatTextCombatDamage_v2 == "0", "damage numbers zeroed")
check(cvars.floatingCombatTextCombatHealing_v2 == "0", "heal numbers zeroed")
local saved = K.DB.combatTextRestore
check(saved and saved.enableFloatingCombatText == "1" and saved.floatingCombatTextCombatDamage_v2 == "1" and saved.floatingCombatTextCombatHealing_v2 == "0", "old values kept")

Module:Apply()
check(K.DB.combatTextRestore == saved, "second apply keeps the first saved values")
check(saved.enableFloatingCombatText == "1", "saved values not overwritten by our zero")

C.CombatText.Enable = false
Module:Apply()
check(Module:IsRunning() == false, "stopped once disabled")
check(cvars.enableFloatingCombatText == "1" and cvars.floatingCombatTextCombatDamage_v2 == "1" and cvars.floatingCombatTextCombatHealing_v2 == "0", "disable restores")
check(K.DB.combatTextRestore == nil, "restore table cleared")

-- In combat the CVars wait for the fight to end.
sandbox.inCombat = true
C.CombatText.Enable = true
Module:Apply()
check(cvars.enableFloatingCombatText == "1", "in combat the cvars are untouched")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(cvars.enableFloatingCombatText == "0" and cvars.floatingCombatTextCombatDamage_v2 == "0", "zeroed after combat")

-- Turning it off mid-fight: the module stops at once, the CVars come back after.
sandbox.inCombat = true
C.CombatText.Enable = false
Module:Apply()
check(Module:IsRunning() == false, "stops at once in combat")
check(cvars.enableFloatingCombatText == "0", "cvars wait for the fight to end")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(cvars.enableFloatingCombatText == "1" and K.DB.combatTextRestore == nil, "restored after combat")

-- School colours.
check(K.SchoolColor(4) == K.SchoolColors[4], "exact school")
check(K.SchoolColor(5) == K.SchoolColors[4], "fire plus physical is fire")
check(K.SchoolColor(nil) == K.SchoolColors[1], "nil is physical")
check(K.SchoolColor(1) == K.SchoolColors[1], "physical")
check(K.SchoolColors[1] == K.Colors.text, "physical uses the text token")
check(K.SchoolColor(96) == K.SchoolColors[32], "lowest set school wins")
for _, mask in ipairs({ 2, 4, 8, 16, 32, 64 }) do
	check(type(K.SchoolColors[mask]) == "table" and #K.SchoolColors[mask] == 3, "colour for school " .. mask)
end

-- The Test button: sample lines in all three areas, nothing thrown.
local errorsBefore = #sandbox.errors
C.CombatText.Enable = true
Module:Apply()
check(type(Module.Test) == "function", "Module:Test exists")
Module:Test()
for _, key in ipairs({ "Incoming", "Outgoing", "Alerts" }) do
	check(#Module.Areas[key].active >= 1, "test shows a line in " .. key)
end
check(#Module.Areas.Incoming.active >= 3, "test shows damage, heal and a dodge")
check(#Module.Areas.Outgoing.active >= 2, "test shows a hit and a crit")
check(#sandbox.errors == errorsBefore, "test raises no errors")
C.CombatText.Enable = false
Module:Apply()
Module:Test()
check(#sandbox.errors == errorsBefore, "test while off is harmless")

-- The options page: every CombatText control is new in 1.1.18, applies live and
-- needs no reload.
K.GUI = K.GUI or {}
sandbox:load("Config/GUI/Schema.lua")
local page
for _, cat in ipairs(K.GUI.schema) do
	if cat.name == "CombatText" then
		page = cat
	end
end
check(page ~= nil, "schema page exists")
local SUB_SWITCH = { LowHealthPercent = "LowHealth", CooldownList = "CooldownAlerts" }
local controls, enableOk = 0, false
for _, ctl in ipairs(page and page.controls or {}) do
	if ctl.path then
		controls = controls + 1
		check(ctl.path[1] == "CombatText", "path root " .. tostring(ctl.label))
		check(ctl.since == "1.1.18", "since on " .. tostring(ctl.label))
		check(not ctl.reload, "no reload on " .. tostring(ctl.label))
		check(type(ctl.apply) == "function", "live apply on " .. tostring(ctl.label))
		if ctl.path[2] ~= "Enable" then
			-- The threshold and the spell list hang off their own switch, which
			-- itself depends on Enable.
			local parent = SUB_SWITCH[ctl.path[2]] or "Enable"
			check(ctl.dependsOn and ctl.dependsOn[1] == "CombatText" and ctl.dependsOn[2] == parent, "depends on " .. parent .. ": " .. tostring(ctl.label))
		else
			enableOk = true
		end
		check(C.CombatText[ctl.path[2]] ~= nil, "default exists for " .. tostring(ctl.path[2]))
	elseif ctl.kind == "button" then
		check(ctl.since == "1.1.18" and type(ctl.onClick) == "function", "test button")
	end
end
check(controls >= 18 and enableOk, "page holds every option")

-- K.IsReadable asks whether a value is secret before it compares it with nil.
local calls = secretCalls
check(K.IsReadable(nil) == false, "nil is not readable")
check(secretCalls == calls + 1, "IsReadable checks for a secret before comparing with nil")
check(K.IsReadable(5) == true and K.IsReadable(false) == true, "plain values are readable")

-- A restore set left from another session (turned off in a fight, then a
-- reload; or an alt with the module off on the same account) is put back
-- even though the module never runs.
check(not Module:IsRunning(), "module off before the leftover check")
cvars.enableFloatingCombatText = "0"
cvars.floatingCombatTextCombatDamage_v2 = "0"
cvars.floatingCombatTextCombatHealing_v2 = "0"
K.DB.combatTextRestore = { enableFloatingCombatText = "1", floatingCombatTextCombatDamage_v2 = "1", floatingCombatTextCombatHealing_v2 = "1" }
Module:OnEnable()
check(cvars.enableFloatingCombatText == "1" and cvars.floatingCombatTextCombatDamage_v2 == "1" and cvars.floatingCombatTextCombatHealing_v2 == "1", "leftover restore put back while off")
check(K.DB.combatTextRestore == nil, "leftover restore cleared")

cvars.enableFloatingCombatText = "0"
K.DB.combatTextRestore = { enableFloatingCombatText = "1" }
sandbox.inCombat = true
Module:Apply()
check(cvars.enableFloatingCombatText == "0", "leftover waits for the fight to end")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(cvars.enableFloatingCombatText == "1" and K.DB.combatTextRestore == nil, "leftover put back after the fight")

-- A value the player changed while the module ran is theirs: only our zeros
-- are undone.
cvars.enableFloatingCombatText = "1"
cvars.floatingCombatTextCombatDamage_v2 = "0"
cvars.floatingCombatTextCombatHealing_v2 = "1"
C.CombatText.Enable = true
Module:Apply()
check(K.DB.combatTextRestore.floatingCombatTextCombatDamage_v2 == "0", "saved the damage numbers off")
cvars.floatingCombatTextCombatDamage_v2 = "1"
C.CombatText.Enable = false
Module:Apply()
check(cvars.floatingCombatTextCombatDamage_v2 == "1", "the player's own change wins over the saved value")
check(cvars.enableFloatingCombatText == "1" and cvars.floatingCombatTextCombatHealing_v2 == "1", "our zeros undone")
check(K.DB.combatTextRestore == nil, "restore cleared after the player's change")

-- A refused SetCVar: the module still starts with its features, and the saved
-- set stays until it can be written back.
local fed = false
local realFeeds = Module.SetupFeeds
Module.SetupFeeds = function()
	fed = true
end
setThrows = true
C.CombatText.Enable = true
local ok = pcall(Module.Apply, Module)
check(ok, "a refused SetCVar does not break Apply")
check(Module:IsRunning() and fed, "running with its feeds even when a CVar write fails")
setThrows = false
C.CombatText.Enable = false
Module:Apply()
Module.SetupFeeds = realFeeds

C.CombatText.Enable = true
Module:Apply()
check(cvars.enableFloatingCombatText == "0", "zeroed again")
setThrows = true
C.CombatText.Enable = false
ok = pcall(Module.Apply, Module)
check(ok and not Module:IsRunning(), "a refused restore does not break Apply")
check(K.DB.combatTextRestore ~= nil, "restore kept while the writes are refused")
setThrows = false
Module:Apply()
check(cvars.enableFloatingCombatText == "1" and K.DB.combatTextRestore == nil, "restored once the writes go through")
check(#sandbox.errors == 0, "no errors in the restore checks")

-- The player turns the game's own text back on (Options, or another addon)
-- while ours runs: it is switched off again so nothing shows twice, and the
-- new value becomes the one put back when ours is turned off.
C.CombatText.Enable = true
Module:Apply()
check(cvars.enableFloatingCombatText == "0", "running before the guard checks")
cvars.floatingCombatTextCombatDamage_v2 = "1"
sandbox:fire("CVAR_UPDATE", "FLOATINGCOMBATTEXTCOMBATDAMAGE_V2", "1")
check(cvars.floatingCombatTextCombatDamage_v2 == "0", "turned back off while running")
check(K.DB.combatTextRestore and K.DB.combatTextRestore.floatingCombatTextCombatDamage_v2 == "1", "the player's new value is kept for later")
writes = {}
sandbox:fire("CVAR_UPDATE", "floatingCombatTextCombatDamage_v2", "0")
sandbox:fire("CVAR_UPDATE", "uiScale", "1")
check(#writes == 0, "our own zero and other settings are left alone")

cvars.enableFloatingCombatText = "1"
sandbox.inCombat = true
sandbox:fire("CVAR_UPDATE", "enableFloatingCombatText", "1")
check(cvars.enableFloatingCombatText == "1", "in a fight the change waits")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(cvars.enableFloatingCombatText == "0", "turned off once the fight ends")

C.CombatText.Enable = false
Module:Apply()
check(cvars.floatingCombatTextCombatDamage_v2 == "1", "the value set while running comes back")
writes = {}
sandbox:fire("CVAR_UPDATE", "enableFloatingCombatText", "1")
check(#writes == 0, "nothing is watched while the module is off")
check(#sandbox.errors == 0, "no errors in the guard checks")

-- One refused write on the way out: the values that did come back are saved
-- again at the next start instead of being lost to our zeros.
local ALL = { "enableFloatingCombatText", "floatingCombatTextCombatDamage_v2", "floatingCombatTextCombatHealing_v2" }
local function setAll(value)
	for _, name in ipairs(ALL) do
		cvars[name] = value
	end
end
local function all(value)
	for _, name in ipairs(ALL) do
		if cvars[name] ~= value then
			return false
		end
	end
	return true
end
local function enable(on)
	C.CombatText.Enable = on
	Module:Apply()
end
setAll("1")
enable(true)
check(all("0"), "all off while running")
refused = "enableFloatingCombatText"
enable(false)
check(cvars.enableFloatingCombatText == "0" and K.DB.combatTextRestore.enableFloatingCombatText == "1", "a silently refused value stays saved")
refused = nil
enable(true)
enable(false)
check(all("1") and K.DB.combatTextRestore == nil, "every value comes back after a refused write")

-- Two of the CVars are shared by every account on the computer, so logging out
-- gives them back, and the next login takes them again.
enable(true)
sandbox:fire("PLAYER_LOGOUT")
check(all("1"), "logging out puts the game's text back")
check(K.DB.combatTextRestore and K.DB.combatTextRestore.enableFloatingCombatText == "1", "the saved values are kept in case the write is lost")
sandbox:fire("CVAR_UPDATE", "enableFloatingCombatText", "1")
check(all("1"), "our own write on the way out is not undone")
check(#sandbox.errors == 0, "no errors in the added checks")
