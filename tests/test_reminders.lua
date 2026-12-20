-- Reminders: group buff counts, consumables and where the row shows, fed with
-- fake rosters and auras.

local env = sandbox.env

-- ---------------------------------------------------------------------------
-- A fake world
-- ---------------------------------------------------------------------------

local NAMES = {
	[1459] = "Arcane Intellect",
	[23028] = "Arcane Brilliance",
	[1243] = "Power Word: Fortitude",
	[21562] = "Prayer of Fortitude",
	[14752] = "Divine Spirit",
	[27681] = "Prayer of Spirit",
	[976] = "Shadow Protection",
	[27683] = "Prayer of Shadow Protection",
	[588] = "Inner Fire",
	[1126] = "Mark of the Wild",
	[21849] = "Gift of the Wild",
	[20217] = "Blessing of Kings",
	[19740] = "Blessing of Might",
	[19742] = "Blessing of Wisdom",
	[19977] = "Blessing of Light",
	[1038] = "Blessing of Salvation",
	[20911] = "Blessing of Sanctuary",
	[25898] = "Greater Blessing of Kings",
	[25782] = "Greater Blessing of Might",
	[25894] = "Greater Blessing of Wisdom",
	[25890] = "Greater Blessing of Light",
	[25895] = "Greater Blessing of Salvation",
	[25899] = "Greater Blessing of Sanctuary",
	[465] = "Devotion Aura",
	[2383] = "Find Herbs",
	[697] = "Summon Voidwalker",
	[688] = "Summon Imp",
	[713] = "Summon Incubus",
	[2580] = "Find Minerals",
	[24799] = "Well Fed",
	[19711] = "Well Fed",
	[25941] = "Well Fed",
	[17626] = "Flask of the Titans",
	[17538] = "Elixir of the Mongoose",
}

local world

local function reset()
	world = {
		known = {},
		usable = {},
		auras = {}, -- [unit][name] = { mine = bool }
		units = {}, -- [unit] = { connected, dead, visible, inRange, checked, throws }
		raid = false,
		group = 0, -- party members besides the player, or raid size
		instance = "none",
		withheld = {},
		restricted = false,
	}
	world.units.player = { connected = true, visible = true }
end
reset()

env.C_Spell = {
	GetSpellName = function(id)
		return NAMES[id]
	end,
	GetSpellTexture = function(id)
		return id
	end,
	GetSpellInfo = function(name)
		for id, n in pairs(NAMES) do
			if n == name and world.known[id] then
				return { spellID = id, name = n }
			end
		end
	end,
	IsSpellUsable = function(name)
		return world.usable[name] and true or false, false
	end,
	-- Per unit: spellRange true/false, nil (no answer) or "SECRET".
	IsSpellInRange = function(spell, unit)
		world.rangeAsked = spell
		local u = world.units[unit]
		if u then
			return u.spellRange
		end
	end,
}
env.C_SpellBook = {
	IsSpellKnown = function(id)
		return world.known[id] and true or false
	end,
	GetNumSpellBookSkillLines = function()
		return 0
	end,
}
env.C_UnitAuras = {
	GetAuraDataBySpellName = function(unit, name, filter)
		local u = world.units[unit]
		if u and u.throws then
			error("Auras cannot be accessed")
		end
		local aura = world.auras[unit] and world.auras[unit][name]
		if not aura then
			return nil
		end
		if filter and filter:find("PLAYER") and not aura.mine then
			return nil
		end
		return { name = name }
	end,
}

local function unitInfo(unit)
	return world.units[unit]
end

env.UnitExists = function(unit)
	return unitInfo(unit) ~= nil
end
env.UnitIsConnected = function(unit)
	local u = unitInfo(unit)
	return u and u.connected ~= false
end
env.UnitIsDeadOrGhost = function(unit)
	local u = unitInfo(unit)
	return u and u.dead or false
end
env.UnitIsDead = env.UnitIsDeadOrGhost
env.UnitIsVisible = function(unit)
	local u = unitInfo(unit)
	return u and u.visible ~= false
end
-- The client documents UnitInRange as always secret; a test can set a plain
-- answer with u.plainRange = { inRange, checked }.
env.UnitInRange = function(unit)
	local u = unitInfo(unit)
	if u and u.plainRange then
		return u.plainRange[1], u.plainRange[2]
	end
	return "SECRET", "SECRET"
end
env.UnitIsUnit = function(a, b)
	if world.unitCompareSecret then
		return "SECRET"
	end
	if a == b then
		return true
	end
	return b == "player" and world.units[a] and world.units[a].isPlayer or false
end
env.IsInRaid = function()
	return world.raid
end
env.IsInGroup = function()
	return world.raid or world.group > 0
end
env.GetNumGroupMembers = function()
	return world.raid and world.group or (world.group > 0 and world.group + 1 or 0)
end
env.GetNumSubgroupMembers = function()
	return world.raid and 0 or world.group
end
env.IsInInstance = function()
	return world.instance ~= "none", world.instance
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
	return false
end

-- Minimap tracking as the client lists it, the resting state and the ammo slot.
env.C_Minimap = {
	GetNumTrackingTypes = function()
		return #(world.tracking or {})
	end,
	GetTrackingInfo = function(index)
		return world.tracking[index]
	end,
}
env.INVSLOT_AMMO = 0
env.IsResting = function()
	return world.resting or false
end
env.UnitUsesAmmo = function()
	return world.ammo ~= nil
end
env.GetInventoryItemCount = function(_, slot)
	return slot == 0 and world.ammo or 0
end
env.GetInventoryItemTexture = function(_, slot)
	return slot == 0 and world.ammoIcon or nil
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
-- Secret values in this fake world are the string "SECRET".
K.IsSecret = function(v)
	return v == "SECRET"
end
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/Reminders.lua")

local QoL = sandbox:module("QoL")
local R = QoL and QoL.ReminderLogic
check(type(R) == "table", "the reminder logic is reachable from the QoL module")
if not R then
	return
end

-- Settings the Defaults file does not hold yet.
C.QoL.ReminderGroupBuffs = true
C.QoL.ReminderWorld = true
C.QoL.ReminderDungeon = true
C.QoL.ReminderRaid = true
C.QoL.ReminderCombat = false
C.QoL.ReminderFood = true
C.QoL.ReminderFlask = false
-- Kept out of these tests, they read bags, weapons and the spellbook.
C.QoL.ReminderWeapons = false
C.QoL.ReminderPet = false
C.QoL.ReminderTalents = false

K.AurasRestricted = function()
	return world.restricted
end
K.AuraMayBeWithheld = function(spell)
	return world.restricted and world.withheld[spell] and true or false
end

local function party(n)
	world.group = n
	for i = 1, n do
		world.units["party" .. i] = { connected = true, visible = true }
	end
end

local function give(unit, name, mine)
	world.auras[unit] = world.auras[unit] or {}
	world.auras[unit][name] = { mine = mine }
end

local function find(list, pred)
	for _, e in ipairs(list) do
		if pred(e) then
			return e
		end
	end
end

local function spellEntry(list, id)
	return find(list, function(e)
		return e.kind == "spell" and e.spell == id
	end)
end

-- ---------------------------------------------------------------------------
-- Content
-- ---------------------------------------------------------------------------

world.instance = "none"
check(R.ContentKind() == "world", "outside an instance is the open world")
world.instance = "party"
check(R.ContentKind() == "dungeon", "a party instance is a dungeon")
world.instance = "raid"
check(R.ContentKind() == "raid", "a raid instance is a raid")
world.instance = "pvp"
check(R.ContentKind() == "world", "a battleground counts as the open world")
world.instance = "arena"
check(R.ContentKind() == "world", "an arena counts as the open world")

C.QoL.ReminderDungeon = false
check(R.ShownIn("dungeon") == false, "dungeon off hides the row in dungeons")
check(R.ShownIn("raid") == true, "raid stays on")
C.QoL.ReminderDungeon = nil
check(R.ShownIn("dungeon") == true, "an unset content setting means shown")
C.QoL.ReminderDungeon = true

-- ---------------------------------------------------------------------------
-- Roster
-- ---------------------------------------------------------------------------

reset()
local units = {}
check(#R.GroupUnits(units) == 0, "solo has no group units")
party(2)
R.GroupUnits(units)
check(#units == 3 and units[1] == "player" and units[3] == "party2", "a party lists the player and party1..N")
reset()
world.raid, world.group = true, 5
R.GroupUnits(units)
check(#units == 5 and units[1] == "raid1" and units[5] == "raid5", "a raid lists raid1..N, the player among them")

-- ---------------------------------------------------------------------------
-- Reachable
-- ---------------------------------------------------------------------------

reset()
party(6)
local PROBE = "Power Word: Fortitude"
world.units.party1.connected = false
world.units.party2.dead = true
world.units.party3.spellRange = false
world.units.party4.spellRange = true
world.units.party5.visible = false
world.units.party6.spellRange = "SECRET"
check(R.Reachable("player", PROBE) == true, "the player is always reachable")
check(R.Reachable("party1", PROBE) == false, "an offline member is not counted")
check(R.Reachable("party2", PROBE) == false, "a dead member is not counted")
check(R.Reachable("party3", PROBE) == false, "a member out of the buff's range is not counted")
check(world.rangeAsked == PROBE, "range is asked with the buff's own spell")
check(R.Reachable("party4", PROBE) == true, "a member in the buff's range is counted")
check(R.Reachable("party5", PROBE) == false, "a member out of sight is not counted")
check(R.Reachable("party6", PROBE) == true, "a secret spell range and a secret UnitInRange still count a member in sight")
world.units.party6.plainRange = { false, true }
check(R.Reachable("party6", PROBE) == false, "a plain, checked UnitInRange answer is used when the spell cannot tell")
world.units.party6.plainRange = { true, false }
check(R.Reachable("party6", PROBE) == true, "an unchecked UnitInRange answer is not trusted")
world.units.party6.spellRange = nil
world.units.party6.plainRange = nil
check(R.Reachable("party6", nil) == true, "with no probe spell and a secret range, a member in sight counts")
check(R.Reachable("party9", PROBE) == false, "a missing unit is not counted")

-- The player's raid token: found by UnitIsUnit, unless that answer is secret.
world.units.raid1 = { connected = true, visible = true, isPlayer = true, spellRange = false }
check(R.Reachable("raid1", PROBE) == true, "the player's raid token is always reachable")
world.unitCompareSecret = true
check(R.Reachable("raid1", PROBE) == false, "a secret UnitIsUnit is not read as the player")
check(R.Reachable("player", PROBE) == true, "the plain player token needs no comparison")
world.unitCompareSecret = nil

-- ---------------------------------------------------------------------------
-- Counting a priest's Fortitude
-- ---------------------------------------------------------------------------

reset()
K.Class = "PRIEST"
party(4)
world.known[1243] = true -- the range probe
local stamina = R.GROUP_BUFFS.PRIEST[1]
give("player", "Power Word: Fortitude")
give("party1", "Prayer of Fortitude") -- the group version counts as having it
world.units.party4.spellRange = false -- lacks it but out of range
R.GroupUnits(units)
local missing, total, first, unreadable = R.CountMissing(stamina, units)
check(missing == 2, "two members in range lack Fortitude (got " .. tostring(missing) .. ")")
check(total == 4, "four members are in range (got " .. tostring(total) .. ")")
check(first == "party2", "the first member lacking it is party2")
check(unreadable == 0, "nothing withheld out of restrictions")

-- Another caster's Fortitude counts for a non-paladin buff.
give("party2", "Power Word: Fortitude", false)
missing = R.CountMissing(stamina, units)
check(missing == 1, "a Fortitude from another priest counts")

-- A read that throws, or a withheld aura, never counts as missing.
world.units.party3.throws = true
missing, total, first, unreadable = R.CountMissing(stamina, units)
check(missing == 0 and unreadable == 1, "a refused aura read is unreadable, not missing")
world.units.party3.throws = nil
world.restricted = true
world.withheld[1243] = true
world.withheld[21562] = true
missing, total, first, unreadable = R.CountMissing(stamina, units)
check(missing == 0 and unreadable == 1, "a withheld aura under restrictions is not missing")
world.restricted = false

-- ---------------------------------------------------------------------------
-- Collect: what a priest sees in a party
-- ---------------------------------------------------------------------------

reset()
K.Class = "PRIEST"
party(2)
world.instance = "none"
world.known[1243] = true
world.known[588] = true
world.known[21562] = true
local list = R.Collect()
local fort = spellEntry(list, 1243)
check(fort ~= nil, "without the candle the icon casts single-target Fortitude")
check(fort and fort.count == 3 and fort.unit == "player", "it counts all three and targets the first lacking it")
check(spellEntry(list, 588) ~= nil, "Inner Fire still shows as a self buff")
local fortCount = 0
for _, e in ipairs(list) do
	if e.spell == 1243 or e.spell == 21562 then
		fortCount = fortCount + 1
	end
end
check(fortCount == 1, "Fortitude shows once, the group count covers the player")

world.usable["Prayer of Fortitude"] = true
list = R.Collect()
check(spellEntry(list, 21562) ~= nil, "with a candle (usable) the icon casts Prayer of Fortitude")

-- Divine Spirit is not known: no icon for it. Shadow Protection is raid only.
world.known[14752] = true
world.known[976] = true
list = R.Collect()
check(spellEntry(list, 14752) ~= nil, "Divine Spirit shows once known")
check(spellEntry(list, 976) == nil, "Shadow Protection stays hidden outside raids")
reset()
K.Class = "PRIEST"
world.raid, world.group = true, 3
for i = 1, 3 do
	world.units["raid" .. i] = { connected = true, visible = true, isPlayer = i == 1 }
end
world.instance = "raid"
world.known[976] = true
give("raid1", "Well Fed")
list = R.Collect()
local shadow = spellEntry(list, 976)
check(shadow and shadow.count == 3, "Shadow Protection counts all three in a raid")

-- Everyone buffed: no group icon.
for i = 1, 3 do
	give("raid" .. i, "Shadow Protection")
end
list = R.Collect()
check(spellEntry(list, 976) == nil, "no icon once everyone has it")

-- Restricted auras: nothing counted for the group, self buffs still checked.
reset()
K.Class = "PRIEST"
party(2)
world.known[1243] = true
world.restricted = true
list = R.Collect()
local f = spellEntry(list, 1243)
check(f ~= nil and f.count == nil and f.unit == "player", "under restrictions only the self buff shows, without a count")
world.withheld[1243] = true
world.withheld[21562] = true
list = R.Collect()
check(spellEntry(list, 1243) == nil, "a self buff the client may withhold is not reported missing")

-- Solo: the self buff, never a group count.
reset()
K.Class = "PRIEST"
world.known[1243] = true
list = R.Collect()
f = spellEntry(list, 1243)
check(f and f.count == nil and f.unit == "player", "solo keeps the old self-buff icon")

-- Group buffs off: the self buff comes back.
reset()
K.Class = "PRIEST"
party(1)
world.known[1243] = true
C.QoL.ReminderGroupBuffs = false
list = R.Collect()
f = spellEntry(list, 1243)
check(f and f.count == nil, "with group buffs off the self buff shows as before")
C.QoL.ReminderGroupBuffs = true

-- ---------------------------------------------------------------------------
-- Paladin blessings: only your own counts
-- ---------------------------------------------------------------------------

reset()
K.Class = "PALADIN"
party(3)
world.known[19740] = true
world.known[19742] = true
local blessing = R.GROUP_BUFFS.PALADIN[1]
give("player", "Blessing of Might", true)
give("party1", "Blessing of Wisdom", false) -- another paladin's
give("party2", "Greater Blessing of Might", true)
R.GroupUnits(units)
missing, total, first = R.CountMissing(blessing, units)
check(missing == 2 and total == 4, "another paladin's blessing leaves the member lacking yours")
check(first == "party1", "the first member without your blessing")

check(R.PickCast(blessing) == 19740, "with no history the first known blessing in order is offered")
R.SetLastBlessing(19742)
check(R.PickCast(blessing) == 19742, "the blessing you cast last is offered")
R.SetLastBlessing(25894) -- a Greater Blessing of Wisdom cast maps to the same pair
check(R.PickCast(blessing) == 19742, "a Greater Blessing cast maps to its pair")
world.known[25894] = true
world.usable["Greater Blessing of Wisdom"] = true
check(R.PickCast(blessing) == 25894, "the Greater Blessing when known and usable")
R.SetLastBlessing(12345)
check(R.PickCast(blessing) == 25894, "an unrelated cast keeps the last blessing")

-- ---------------------------------------------------------------------------
-- Consumables
-- ---------------------------------------------------------------------------

local function infoEntries(l)
	local n = {}
	for _, e in ipairs(l) do
		if e.kind == "info" then
			n[#n + 1] = e
		end
	end
	return n
end

reset()
K.Class = "WARRIOR"
world.instance = "none"
check(#infoEntries(R.Collect()) == 0, "no food reminder in the open world")
world.instance = "party"
local infos = infoEntries(R.Collect())
check(#infos == 1 and infos[1].icon == 24799, "not Well Fed in a dungeon shows the food icon")
give("player", "Well Fed")
check(#infoEntries(R.Collect()) == 0, "Well Fed clears it")

C.QoL.ReminderFlask = true
infos = infoEntries(R.Collect())
check(#infos == 1 and infos[1].icon == 17626, "flask reminder when on and none is up")
give("player", "Elixir of the Mongoose")
check(#infoEntries(R.Collect()) == 0, "an elixir counts for the flask reminder")
C.QoL.ReminderFlask = nil
world.auras.player = nil
infos = infoEntries(R.Collect())
check(#infos == 1, "flask reminder defaults to off, food to on")
C.QoL.ReminderFood = false
check(#infoEntries(R.Collect()) == 0, "food reminder can be turned off")
C.QoL.ReminderFood = true

world.restricted = true
world.withheld[24799] = true
world.withheld[19711] = true
world.withheld[25941] = true
check(#infoEntries(R.Collect()) == 0, "a withheld Well Fed is not reported missing")

-- ---------------------------------------------------------------------------
-- Visibility
-- ---------------------------------------------------------------------------

reset()
K.Class = "PRIEST"
world.known[1243] = true
world.instance = "party"
C.QoL.ReminderDungeon = false
check(#R.Collect() == 0, "dungeon off empties the row in a dungeon")
world.instance = "none"
check(#R.Collect() > 0, "the open world still shows")
C.QoL.ReminderWorld = false
check(#R.Collect() == 0, "open world off empties it there")
world.instance = "raid"
check(#R.Collect() > 0, "raids still show")
C.QoL.ReminderWorld, C.QoL.ReminderDungeon = true, true

-- ---------------------------------------------------------------------------
-- Gathering tracking
-- ---------------------------------------------------------------------------

local HERBS = { name = "Find Herbs", type = "spell", spellID = 2383, active = false }
local ORE2 = { name = "Find Minerals", type = "spell", spellID = 8388, active = false }
local BEASTS = { name = "Track Beasts", type = "spell", spellID = 1494, active = false }
local MAILBOX = { name = "Mailbox", type = "other", active = true }

reset()
K.Class = "WARRIOR"
world.tracking = { MAILBOX }
check(#R.Collect() == 0, "no gathering skill, no tracking reminder")
world.tracking = { MAILBOX, HERBS }
local list = R.Collect()
check(#list == 1 and list[1].kind == "spell" and list[1].spell == 2383, "a herbalist tracking nothing gets Find Herbs")
world.tracking = { ORE2 }
list = R.Collect()
check(#list == 1 and list[1].spell == 2580, "the second rank of Find Minerals counts as Find Minerals")
world.tracking = { HERBS, ORE2 }
check(#R.Collect() == 1, "both skills still show one icon")
BEASTS.active = true
world.tracking = { HERBS, BEASTS }
check(#R.Collect() == 0, "tracking anything else is the player's choice")
BEASTS.active = "SECRET"
check(#R.Collect() == 0, "a withheld answer is not reported")
BEASTS.active = false
world.resting = true
check(#R.Collect() == 0, "not in a city or an inn")
world.resting = false
world.instance = "pvp"
check(#R.Collect() == 0, "not in a battleground")
world.instance = "party"
C.QoL.ReminderFood = false
check(#R.Collect() == 0, "not in a dungeon")
C.QoL.ReminderFood = true
world.instance = "none"
C.QoL.ReminderTracking = false
check(#R.Collect() == 0, "the tracking reminder can be turned off")
C.QoL.ReminderTracking = true

-- ---------------------------------------------------------------------------
-- Low ammo
-- ---------------------------------------------------------------------------

reset()
K.Class = "HUNTER"
world.ammo, world.ammoIcon = 199, 777
list = infoEntries(R.Collect())
check(#list == 1 and list[1].icon == 777 and list[1].count == 199, "under a stack shows the ammo icon with what is left")
world.ammo = 200
check(#infoEntries(R.Collect()) == 0, "a full stack is enough")
world.ammo, world.ammoIcon = 0, nil
list = infoEntries(R.Collect())
check(#list == 1 and list[1].icon ~= nil, "an empty ammo slot still has an icon")
world.ammo = "SECRET"
check(#infoEntries(R.Collect()) == 0, "a withheld count is not reported")
world.ammo = nil
check(#infoEntries(R.Collect()) == 0, "nothing without a weapon that uses ammo")
world.ammo = 10
K.Class = "WARRIOR"
check(#infoEntries(R.Collect()) == 0, "only hunters are asked")
K.Class = "HUNTER"
C.QoL.ReminderAmmo = false
check(#infoEntries(R.Collect()) == 0, "the ammo reminder can be turned off")
C.QoL.ReminderAmmo = true

-- ---------------------------------------------------------------------------
-- Warlock demon: every demon but the Imp costs a Soul Shard
-- ---------------------------------------------------------------------------

reset()
K.Class = "WARLOCK"
C.QoL.ReminderPet = true
world.known[697], world.known[688] = true, true
world.usable["Summon Imp"] = true
list = R.Collect()
check(#list == 1 and list[1].spell == 688, "with no shard the icon offers the Imp")
world.usable["Summon Voidwalker"] = true
list = R.Collect()
check(#list == 1 and list[1].spell == 697, "with a shard it offers the Voidwalker")
world.usable = {}
check(#R.Collect() == 1, "with nothing usable it still shows")
C.QoL.ReminderPet = false

-- ---------------------------------------------------------------------------
-- Combat: the row hides unless the combat setting keeps it
-- ---------------------------------------------------------------------------

reset()
QoL:SetupReminders()
local holder = env.KKUI_Reminders
check(holder ~= nil, "the reminder row is built")
if holder then
	holder:Show()
	C.QoL.ReminderCombat = false
	sandbox:fire("PLAYER_REGEN_DISABLED")
	check(not holder:IsShown(), "the row hides when a fight starts")
	holder:Show()
	C.QoL.ReminderCombat = true
	sandbox:fire("PLAYER_REGEN_DISABLED")
	check(holder:IsShown(), "with the combat setting the row stays through the fight")
end

-- ---------------------------------------------------------------------------
-- The Incubus is remembered like every other demon
-- ---------------------------------------------------------------------------

reset()
K.Class = "WARLOCK"
C.QoL.ReminderPet = true
world.known[697], world.known[713] = true, true
world.usable["Summon Voidwalker"], world.usable["Summon Incubus"] = true, true
sandbox:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 713)
list = R.Collect()
check(#list == 1 and list[1].spell == 713, "after an Incubus the icon offers the Incubus again")
C.QoL.ReminderPet = false

-- ---------------------------------------------------------------------------
-- Group aura events: only while grouped and out of combat
-- ---------------------------------------------------------------------------

check(R.IsGroupListening() == false, "solo: no group aura events")
K.Class = "PRIEST"
party(2)
sandbox:fire("GROUP_ROSTER_UPDATE")
check(R.IsGroupListening() == true, "grouped priest listens to members' auras")
sandbox:fire("PLAYER_REGEN_DISABLED")
check(R.IsGroupListening() == false, "the group aura events stop for a fight")
sandbox:fire("PLAYER_REGEN_ENABLED")
check(R.IsGroupListening() == true, "and come back after it")
reset()
sandbox:fire("GROUP_ROSTER_UPDATE")
check(R.IsGroupListening() == false, "leaving the group stops them")
K.Class = "WARRIOR"
party(2)
sandbox:fire("GROUP_ROSTER_UPDATE")
check(R.IsGroupListening() == false, "a class with no group buffs never listens")
