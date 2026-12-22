-- Review fixes in the unit frames: the name colour tag with a secret player
-- flag, the aura watch walk on a unit whose auras cannot be read, group members
-- left to the game's range event instead of the poll, and the power tick not
-- listening to power updates while its spark is off.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local env = sandbox.env

local SECRET = setmetatable({}, { __tostring = function()
	return "<secret>"
end })
env.issecretvalue = function(v)
	return v == SECRET
end
K.IsSecret = env.issecretvalue

-- A stand-in oUF with what the files below touch while loading.
local elements = {}
K.oUF = {
	Tags = { Methods = {}, Events = {} },
	colors = { class = {}, reaction = {} },
	AddElement = function(_, name, path)
		elements[name] = path
	end,
}

-- Unit API the tag and the range check read, set before loading since the
-- files keep their own locals.
local unitIsPlayer, unitClassCalls = false, 0
env.UnitIsConnected = function()
	return true
end
env.UnitIsPlayer = function()
	return unitIsPlayer
end
env.UnitInPartyIsAI = function()
	return false
end
env.UnitClass = function()
	unitClassCalls = unitClassCalls + 1
	return "Warrior", "WARRIOR"
end

local inRangeCalls, inRangeAnswer = 0, true
env.UnitExists = function()
	return true
end
env.UnitIsUnit = function()
	return false
end
env.UnitPlayerOrPetInParty = function()
	return true
end
env.UnitPlayerOrPetInRaid = function()
	return false
end
env.UnitInRange = function()
	inRangeCalls = inRangeCalls + 1
	return inRangeAnswer, true
end
env.UnitCanAttack = function()
	return false
end
env.UnitCanAssist = function()
	return false
end
env.C_Spell = {
	IsSpellInRange = function()
		return nil
	end,
	GetSpellName = function()
		return nil
	end,
}
env.C_SpellBook = {
	IsSpellKnown = function()
		return false
	end,
}
local pollFn
env.C_Timer.NewTicker = function(_, fn)
	pollFn = fn
	return { Cancel = function() end }
end
env.C_UnitAuras = {
	GetAuraDataByIndex = function() end,
}

env.canaccesstable = function()
	return true
end

sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/Tags.lua")
sandbox:load("Modules/UnitFrames/Elements/AuraWatch.lua")
sandbox:load("Modules/UnitFrames/Elements/Range.lua")
env.UnitPowerType = function()
	return 0, "MANA"
end
sandbox:load("Modules/UnitFrames/Elements/PowerTick.lua")
local Module = sandbox:module("UnitFrames")

-- ---------------------------------------------------------------------------
-- Name colour tag
-- ---------------------------------------------------------------------------
C.Unitframe.NameColor = true
C.Unitframe.HealthColor = "Dark"
local tag = K.oUF.Tags.Methods["kkui:namecolor"]
unitIsPlayer = SECRET
local result = tag("target")
check(result == "", "a secret player flag gives no colour, got " .. tostring(result))
check(unitClassCalls == 0, "a secret player flag is never branched on")

-- ---------------------------------------------------------------------------
-- Aura watch
-- ---------------------------------------------------------------------------
local auraWatch = elements.AuraWatch
check(type(auraWatch) == "function", "the aura watch element is registered")

local reads = {}
local readable
K.GetAuraData = function(_, index, filter)
	reads[#reads + 1] = filter .. index
	return readable(index)
end

local function WatchFrame()
	local element = { corners = {}, watch = { [1] = {} }, filters = { "HELPFUL", "HARMFUL" }, entryFilter = {}, byName = {} }
	return { unit = "raid1", AuraWatch = element }
end

-- The whole unit refuses reads: one try per filter, not forty.
readable = function()
	return nil, true
end
auraWatch(WatchFrame(), "UNIT_AURA", "raid1")
check(#reads == 2, "an unreadable unit is tried once per filter, got " .. #reads)

-- One aura that throws among readable ones does not end the walk.
reads = {}
readable = function(index)
	if index == 2 then
		return nil, true
	elseif index <= 3 then
		return { name = "x" }
	end
end
auraWatch(WatchFrame(), "UNIT_AURA", "raid1")
check(#reads == 8, "a single unreadable aura is stepped over, got " .. #reads)

-- A run of failures past the first aura stops the walk.
reads = {}
readable = function(index)
	if index == 1 then
		return { name = "x" }
	end
	return nil, true
end
auraWatch(WatchFrame(), "UNIT_AURA", "raid1")
check(#reads <= 8, "a run of unreadable auras ends the walk, got " .. #reads)

-- A change that touches no watched aura is not worth reading the unit for.
local watched = WatchFrame()
watched.AuraWatch.watch = { [139] = {} }
watched.AuraWatch.byName = { Renew = 139 }
watched.AuraWatch.entryFilter = { [139] = "HELPFUL" }
-- A corner made ahead of time, since the stand-in frames cannot carry a border.
local corner = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
corner.KKUI_Border = corner:CreateTexture()
for _, part in ipairs({ "Dot", "Icon", "Cooldown", "Count" }) do
	corner[part] = corner:CreateTexture()
end
watched.AuraWatch.corners.TOPLEFT = corner
local renew = { name = "Renew", spellId = 139, auraInstanceID = 7, applications = 0 }
readable = function(index)
	return index == 1 and renew or nil
end
local function Passes(info)
	reads = {}
	auraWatch(watched, "UNIT_AURA", "raid1", info)
	return #reads > 0
end
check(Passes(nil), "an event with no payload reads the unit")
check(watched.AuraWatch.shown[7], "the watched aura is on show")
check(not Passes({ addedAuras = { { name = "Fortitude", spellId = 1243, auraInstanceID = 8 } } }), "an unwatched aura is skipped")
check(not Passes({ updatedAuraInstanceIDs = { 8 }, removedAuraInstanceIDs = { 9 } }), "so are changes to auras not on show")
check(Passes({ updatedAuraInstanceIDs = { 7 } }), "a refresh of the shown aura is read")
check(Passes({ removedAuraInstanceIDs = { 7 } }), "its end is read")
check(Passes({ addedAuras = { renew } }), "a new watched aura is read")
check(Passes({ isFullUpdate = true }), "a full update is read")
local function RenewFrom(source)
	return Passes({ addedAuras = { { name = "Renew", spellId = 139, auraInstanceID = 11, sourceUnit = source } } })
end
check(RenewFrom("raid5"), "someone's copy of an aura watched from anyone is read")
watched.AuraWatch.watch[139].mine = true
env.UnitIsUnit = function(a, b)
	return a == b or (a == "raid2" and b == "player")
end
sandbox:load("Modules/UnitFrames/Elements/AuraWatch.lua")
auraWatch = elements.AuraWatch
check(not RenewFrom("raid5"), "watched from you only, another healer's copy is skipped")
check(RenewFrom("player") and RenewFrom("raid2") and RenewFrom("pet"), "your own is read, under any name for you")
check(RenewFrom(nil) and RenewFrom(SECRET), "and so is one whose caster cannot be told")
check(Passes({ addedAuras = { { name = SECRET, spellId = SECRET, auraInstanceID = 10 } } }), "an unreadable aura is read")
reads = {}
auraWatch(watched, "ForceUpdate", "raid1")
check(#reads > 0, "a forced update is always read")

-- ---------------------------------------------------------------------------
-- Range
-- ---------------------------------------------------------------------------
C.Unitframe.RangeFade = true

local function RangeFrame(unit)
	local frame = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
	frame.unit = unit
	Module.Build.Range(frame)
	return frame
end

local member = RangeFrame("raid3")
local target = RangeFrame("target")
member.Range.Override(member)
target.Range.Override(target)
check(member.Range.__byEvent == true, "a group token with a checked answer is left to the range event")
check(not target.Range.__byEvent, "the target frame is still polled")
check(type(pollFn) == "function", "the poll ticker started")

inRangeCalls = 0
pollFn()
check(inRangeCalls == 1, "the poll only asks for the target, got " .. inRangeCalls)

-- The game's range event still reaches the group member through the override.
inRangeCalls = 0
member.Range.Override(member)
check(inRangeCalls == 1, "the range event still updates a group member")

-- The same with an answer only the game can read.
inRangeAnswer = SECRET
member.Range.Override(member)
target.Range.Override(target)
check(member.Range.__byEvent == true and not target.Range.__byEvent, "a secret answer leaves the target to the poll as well")
inRangeCalls = 0
pollFn()
check(inRangeCalls == 1, "which keeps asking for it, got " .. inRangeCalls)
inRangeAnswer = true

-- ---------------------------------------------------------------------------
-- Power tick
-- ---------------------------------------------------------------------------
C.Unitframe.Player.PowerTick = false
C.Unitframe.Player.FiveSecondRule = true
K.Class = "WARRIOR"
local warrior = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
warrior.AdditionalPower = false
warrior.Power = sandbox.newFrame(sandbox, "StatusBar", nil, warrior)
Module.Build.PowerTick(warrior)
check(type(warrior.Power.PowerTick) ~= "table", "a warrior gets no five second rule")
K.Class = "PRIEST"
local player = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
player.AdditionalPower = false
player.Power = sandbox.newFrame(sandbox, "StatusBar", nil, player)
Module.Build.PowerTick(player)
local tick = player.Power.PowerTick
check(tick ~= nil, "the rule spark builds the tick driver")
if tick then
	check(not tick.driver:IsEventRegistered("UNIT_POWER_FREQUENT"), "power updates are not heard while the tick spark is off")
	check(tick.driver:IsEventRegistered("UNIT_SPELLCAST_SUCCEEDED"), "casts are still heard for the five second rule")
end

C.Unitframe.Player.PowerTick = true
local player2 = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
player2.AdditionalPower = false
player2.Power = sandbox.newFrame(sandbox, "StatusBar", nil, player2)
Module.Build.PowerTick(player2)
check(player2.Power.PowerTick.driver:IsEventRegistered("UNIT_POWER_FREQUENT"), "power updates are heard with the tick spark on")
