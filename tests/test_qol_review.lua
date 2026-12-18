-- QoL review fixes, part one: the Reminders group refresh does no needless
-- work (names, known spells, restriction checks, secure attribute writes), and
-- a rare held during a fight is not announced if it died in it.

local env = sandbox.env

-- ---------------------------------------------------------------------------
-- A fake world for both features
-- ---------------------------------------------------------------------------

local NAMES = {
	[1243] = "Power Word: Fortitude",
	[21562] = "Prayer of Fortitude",
	[588] = "Inner Fire",
	[14752] = "Divine Spirit",
	[27681] = "Prayer of Spirit",
	[976] = "Shadow Protection",
	[27683] = "Prayer of Shadow Protection",
}

local calls = { name = 0, known = 0, restricted = 0, withheld = 0 }
local world = {
	known = {},
	usable = {},
	auras = {},
	units = { player = {} },
	group = 0,
	combat = false,
}

env.C_Spell = {
	GetSpellName = function(id)
		calls.name = calls.name + 1
		return NAMES[id]
	end,
	GetSpellTexture = function(id)
		return id
	end,
	GetSpellInfo = function()
		return nil
	end,
	IsSpellUsable = function(name)
		return world.usable[name] and true or false, false
	end,
	IsSpellInRange = function()
		return true
	end,
}
env.C_SpellBook = {
	IsSpellKnown = function(id)
		calls.known = calls.known + 1
		return world.known[id] and true or false
	end,
	GetNumSpellBookSkillLines = function()
		return 0
	end,
}
env.C_UnitAuras = {
	GetAuraDataBySpellName = function(unit, name)
		local auras = world.auras[unit]
		return auras and auras[name] and { name = name } or nil
	end,
}
env.UnitExists = function(unit)
	return world.units[unit] ~= nil
end
env.UnitIsConnected = function()
	return true
end
env.UnitIsDeadOrGhost = function()
	return false
end
env.UnitIsVisible = function()
	return true
end
env.UnitInRange = function()
	return true, true
end
env.UnitIsUnit = function(a, b)
	return a == b
end
env.IsInRaid = function()
	return false
end
env.IsInGroup = function()
	return world.group > 0
end
env.GetNumGroupMembers = function()
	return world.group > 0 and world.group + 1 or 0
end
env.GetNumSubgroupMembers = function()
	return world.group
end
env.IsInInstance = function()
	return false, "none"
end
env.IsMounted = function()
	return false
end
env.UnitOnTaxi = function()
	return false
end
env.GetInventoryItemID = function()
	return nil
end
env.InCombatLockdown = function()
	return world.combat
end

-- Rare alert: units, vignettes and what was announced.
local rares = { units = {}, vignettes = {} }
env.UnitClassification = function(unit)
	local u = rares.units[unit]
	return u and u.class
end
env.UnitGUID = function(unit)
	local u = rares.units[unit]
	return u and u.guid
end
env.UnitName = function(unit)
	local u = rares.units[unit]
	return u and u.name
end
env.UnitLevel = function(unit)
	local u = rares.units[unit]
	return u and u.level or 60
end
env.UnitIsDead = function(unit)
	local u = rares.units[unit]
	return u and u.dead or false
end
env.UnitCanAttack = function()
	return true
end
env.UnitTokenFromGUID = function()
	return nil
end
env.C_Map = {
	GetBestMapForUnit = function()
		return nil
	end,
	GetMapInfo = function()
		return nil
	end,
}
env.C_VignetteInfo = {
	GetVignetteInfo = function(id)
		return rares.vignettes[id]
	end,
	GetVignettes = function()
		local list = {}
		for id in pairs(rares.vignettes) do
			list[#list + 1] = id
		end
		return list
	end,
	GetVignettePosition = function()
		return nil
	end,
}
env.GetRealmName = function()
	return "Test"
end
env.PlaySound = function() end

env.C_Minimap = {
	GetNumTrackingTypes = function()
		return 0
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.IsSecret = function(v)
	return v == "SECRET"
end
K.AurasRestricted = function()
	calls.restricted = calls.restricted + 1
	return false
end
K.AuraMayBeWithheld = function()
	calls.withheld = calls.withheld + 1
	return false
end
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/Reminders.lua")
sandbox:load("Modules/QoL/RareAlert.lua")

local QoL = sandbox:module("QoL")
local R = QoL and QoL.ReminderLogic
check(type(R) == "table", "the reminder logic is reachable")
if not R then
	return
end

C.QoL.ReminderGroupBuffs = true
C.QoL.ReminderWorld = true
C.QoL.ReminderBuffs = true
C.QoL.ReminderCombat = false
C.QoL.ReminderFood = false
C.QoL.ReminderFlask = false
C.QoL.ReminderWeapons = false
C.QoL.ReminderPet = false
C.QoL.ReminderTalents = false

local function party(n)
	world.group = n
	for i = 1, n do
		world.units["party" .. i] = {}
	end
end

local function give(unit, name)
	world.auras[unit] = world.auras[unit] or {}
	world.auras[unit][name] = true
end

-- ---------------------------------------------------------------------------
-- Reminders: counting a party once costs one restriction check
-- ---------------------------------------------------------------------------

K.Class = "PRIEST"
party(4)
world.known[1243] = true
local stamina = R.GROUP_BUFFS.PRIEST[1]
local units = R.GroupUnits({})
check(#units == 5 and units[5] == "party4", "the party tokens are still the player and party1..4")

calls.restricted, calls.withheld = 0, 0
local missing, total = R.CountMissing(stamina, units)
check(missing == 5 and total == 5, "everyone lacks Fortitude (got " .. tostring(missing) .. " of " .. tostring(total) .. ")")
check(calls.restricted == 1, "auras are asked about restrictions once for the roster, got " .. calls.restricted)
check(calls.withheld == 0, "with auras not restricted no miss asks whether it was withheld, got " .. calls.withheld)

calls.name = 0
R.CountMissing(stamina, units)
check(calls.name == 0, "a second count looks up no spell name again, got " .. calls.name)

-- ---------------------------------------------------------------------------
-- Reminders: known spells are kept until the spellbook changes
-- ---------------------------------------------------------------------------

QoL:SetupReminders()
calls.known = 0
check(R.PickCast(stamina) == 1243, "single Fortitude while the prayer is unknown")
local firstAsk = calls.known
check(firstAsk > 0, "the first pick asks the spellbook")
calls.known = 0
R.PickCast(stamina)
check(calls.known == 0, "a second pick asks the spellbook nothing, got " .. calls.known)

world.known[21562] = true
world.usable["Prayer of Fortitude"] = true
sandbox:fire("SPELLS_CHANGED")
check(R.PickCast(stamina) == 21562, "a spellbook change brings the newly learned prayer in")

-- ---------------------------------------------------------------------------
-- Reminders: an unchanged button keeps its secure attributes
-- ---------------------------------------------------------------------------

world.known[21562] = nil
world.usable["Prayer of Fortitude"] = nil
sandbox:fire("SPELLS_CHANGED")
give("player", "Power Word: Fortitude")
give("party4", "Power Word: Fortitude")
sandbox:runTimers()
sandbox:fire("PLAYER_ENTERING_WORLD")
sandbox:runTimers()

local button = env.KKUI_Reminder1
check(button ~= nil, "the refresh builds a reminder button")
if button then
	local writes = 0
	button.SetAttribute = function()
		writes = writes + 1
	end
	local entry = button.entry
	check(entry and entry.spell == 1243 and entry.unit == "party1" and entry.count == 3, "the button casts Fortitude on party1 for three members")

	sandbox:fire("PLAYER_ENTERING_WORLD")
	sandbox:runTimers()
	check(writes == 0, "a refresh with nothing changed writes no attribute, got " .. writes)

	give("party2", "Power Word: Fortitude")
	sandbox:fire("PLAYER_ENTERING_WORLD")
	sandbox:runTimers()
	check(writes == 0, "only the count changed: no attribute written, got " .. writes)
	check(button.Count:GetText() == 2, "the count shows the two still missing")

	give("party1", "Power Word: Fortitude")
	sandbox:fire("PLAYER_ENTERING_WORLD")
	sandbox:runTimers()
	check(writes > 0, "a new target rewrites the attributes")
	check(button.entry and button.entry.unit == "party3", "the button now aims at party3")

	-- In combat the row is never rebuilt, so nothing is written.
	writes = 0
	world.combat = true
	give("party3", "Power Word: Fortitude")
	sandbox:fire("PLAYER_ENTERING_WORLD")
	sandbox:runTimers()
	check(writes == 0, "nothing is written in combat")
	world.combat = false
end

-- ---------------------------------------------------------------------------
-- Rare alert: a rare held in a fight is only announced if still alive
-- ---------------------------------------------------------------------------

local alerts = 0
QoL.ShowRareCard = function()
	alerts = alerts + 1
end
C.QoL.RareAlertSound = false
C.QoL.RareAlertChat = false
C.QoL.RareSkipGrey = false
QoL:SetupRareAlert()

local function rare(unit, guid, dead)
	rares.units[unit] = { class = "rare", guid = guid, name = "Rare " .. guid, level = 60, dead = dead }
end

local function clearUnits()
	for unit in pairs(rares.units) do
		rares.units[unit] = nil
	end
end

-- Targeted in a fight, then killed: no alert once it ends.
local GUID_A = "Creature-0-1-2-3-1001-0000000001"
world.combat = true
rare("target", GUID_A)
sandbox:fire("PLAYER_TARGET_CHANGED")
check(alerts == 0, "a rare seen in combat is held")
rares.units.target.dead = true
world.combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(alerts == 0, "a held rare that died in the fight is not announced")

-- Targeted in a fight and still alive when it ends: announced.
local GUID_B = "Creature-0-1-2-3-1002-0000000002"
clearUnits()
world.combat = true
rare("target", GUID_B)
sandbox:fire("PLAYER_TARGET_CHANGED")
world.combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(alerts == 1, "a held rare still alive is announced after the fight")

-- Seen on a plate in a fight, then seen dead under the mouse: the hold is dropped.
local GUID_C = "Creature-0-1-2-3-1003-0000000003"
clearUnits()
world.combat = true
rare("nameplate1", GUID_C)
sandbox:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
rares.units.nameplate1 = nil
rare("mouseover", GUID_C, true)
sandbox:fire("UPDATE_MOUSEOVER_UNIT")
-- Alive again on a token would otherwise announce it; the dead sighting wins.
rares.units.mouseover = nil
rare("nameplate2", GUID_C)
world.combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(alerts == 1, "a held rare seen dead later in the fight is not announced")

-- Seen on a plate, then gone from every unit and with no vignette: a corpse.
local GUID_D = "Creature-0-1-2-3-1004-0000000004"
clearUnits()
world.combat = true
rare("nameplate3", GUID_D)
sandbox:fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
rares.units.nameplate3 = nil
world.combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(alerts == 1, "a held rare no longer on any unit or vignette is not announced")

-- Off its plate but alive on the map's vignette: announced.
local GUID_E = "Creature-0-1-2-3-1005-0000000005"
clearUnits()
world.combat = true
rare("nameplate4", GUID_E)
sandbox:fire("NAME_PLATE_UNIT_ADDED", "nameplate4")
rares.units.nameplate4 = nil
rares.vignettes["Vignette-1"] = { objectGUID = GUID_E, isDead = false }
world.combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(alerts == 2, "a held rare alive on a vignette is announced")

-- Its vignette shows it dead: not announced.
local GUID_F = "Creature-0-1-2-3-1006-0000000006"
clearUnits()
world.combat = true
rare("nameplate5", GUID_F)
sandbox:fire("NAME_PLATE_UNIT_ADDED", "nameplate5")
rares.units.nameplate5 = nil
rares.vignettes["Vignette-2"] = { objectGUID = GUID_F, isDead = true }
world.combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(alerts == 2, "a held rare whose vignette is dead is not announced")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
