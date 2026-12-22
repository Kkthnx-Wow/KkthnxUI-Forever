-- The glow around a nameplate castbar: red for a cast aimed at you, purple for a
-- spell the game calls important. Both answers can be secret and must reach
-- SetAlphaFromBoolean untouched. Covers stop, reuse, retarget and options off.
local env = sandbox.env

-- Secret booleans. Any use other than passing them on throws.
local function Secret(real)
	local function no()
		error("secret value read")
	end
	return setmetatable({ real = real }, { __tostring = no, __concat = no, __eq = no, __lt = no, __add = no })
end
local reals = {}
local SECRET_YES, SECRET_NO, SECRET_ID = Secret(true), Secret(false), Secret(1)
reals[SECRET_YES], reals[SECRET_NO], reals[SECRET_ID] = true, false, 1
-- Lua cannot catch a truth test on a table, so this makes plain false a secret:
-- code that tests before asking issecretvalue then takes the wrong branch.
local falseIsSecret = false
env.issecretvalue = function(v)
	if v == false then
		return falseIsSecret
	end
	return type(v) == "table" and reals[v] ~= nil
end

local PARTS = {}
for _, key in ipairs({
	"Castbar", "IconHolder", "Shield", "Text", "Time", "TargetText", "KKUI_Shadow", "KKUI_Background", "ForceUpdate",
	"MinionBadge",
}) do
	PARTS[key] = true
end
sandbox.frameIndexNil = {}
sandbox.frameIndex = function(_, key)
	if PARTS[key] then
		return sandbox.frameIndexNil
	end
end

local aimed, important = false, {}
local aimedAsked, importantAsked = 0, 0
env.PlayerIsSpellTarget = function(unit)
	check(unit == "nameplate1", "asked for the plate's own unit")
	aimedAsked = aimedAsked + 1
	return aimed
end
env.C_Spell = { IsSpellImportant = function(id)
	importantAsked = importantAsked + 1
	return important[id]
end }
env.UnitName = function()
	return nil
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local db = C.Nameplate
check(db.CastOnYou == true and db.CastImportant == true, "both are on by default")
K.oUF = { objects = {}, Tags = { Methods = {}, Events = {} }, colors = { class = {}, reaction = {} } }
K.ColorCastBar = function() end

sandbox:load("Modules/Nameplates/Core.lua")
sandbox:load("Modules/Nameplates/Castbar.lua")
local NP = sandbox:module("Nameplates")

-- Every alpha the glow is given is kept as the plain number the game would show.
local function Track(object)
	if rawget(object, "tracked") then
		return object
	end
	rawset(object, "tracked", true)
	rawset(object, "alpha", 1)
	object.SetAlpha = function(self, a)
		rawset(self, "alpha", a)
	end
	object.SetAlphaFromBoolean = function(self, value, yes, no)
		check(value ~= nil, "never handed nil")
		local real = value
		if type(value) == "table" then
			real = reals[value]
		end
		rawset(self, "alpha", real and yes or no)
	end
	return object
end
local made = 0
local create = env.CreateFrame
local function CountingCreate(kind, name, parent, ...)
	local frame = create(kind, name, parent, ...)
	local texture = frame.CreateTexture
	frame.CreateTexture = function(self, ...)
		return Track(texture(self, ...))
	end
	made = made + 1
	return Track(frame)
end
-- Castbar.lua keeps its own copy of CreateFrame, so load it again with this one.
env.CreateFrame = CountingCreate
sandbox:load("Modules/Nameplates/Castbar.lua")

local function NewCast()
	local plate = sandbox.newFrame(sandbox, "Button")
	plate.isNamePlate, plate.unit, plate.__unit = true, "nameplate1", "nameplate1"
	plate.Health = sandbox.newFrame(sandbox, "StatusBar", nil, plate)
	NP.BuildCastbar(plate)
	local cast = plate.Castbar
	cast.__owner = plate
	made = 0
	return cast, plate
end

-- What the player sees, through the ring, its holder and the bar.
local function Seen(cast, key)
	local glow = cast[key]
	if not glow or not glow:IsShown() then
		return 0
	end
	return glow.alpha * glow.__ring.alpha
end
local function Red(cast)
	return Seen(cast, "__aimedGlow")
end
local function Purple(cast)
	return Seen(cast, "__importantGlow")
end

-- ---------------------------------------------------------------------------
-- Plain answers
-- ---------------------------------------------------------------------------

local cast, plate = NewCast()
important[10], important[20], important[SECRET_ID] = false, true, SECRET_YES
cast:PostCastStart("nameplate1", 10, false)
check(made == 0, "an ordinary cast builds nothing")

cast:PostCastStart("nameplate1", 20, false)
check(Purple(cast) == 1 and Red(cast) == 0 and made == 1, "an important spell glows purple")

aimed = true
cast:PostCastStart("nameplate1", 10, false)
check(Red(cast) == 1 and Purple(cast) == 0, "a cast at you glows red")
cast:PostCastStart("nameplate1", 20, false)
check(Red(cast) == 1 and Purple(cast) == 0, "red wins when it is both")
check(made == 2, "each glow is built once")

-- ---------------------------------------------------------------------------
-- Secret answers
-- ---------------------------------------------------------------------------

cast, plate = NewCast()
for _, case in ipairs({
	{ SECRET_YES, SECRET_YES, 1, 0 },
	{ SECRET_YES, SECRET_NO, 1, 0 },
	{ SECRET_NO, SECRET_YES, 0, 1 },
	{ SECRET_NO, SECRET_NO, 0, 0 },
}) do
	aimed, important[SECRET_ID] = case[1], case[2]
	cast:PostCastStart("nameplate1", SECRET_ID, SECRET_NO)
	check(Red(cast) == case[3] and Purple(cast) == case[4], "secret answers show the right glow")
end
check(made == 2, "and reuse the same two frames")

falseIsSecret = true
local other = NewCast()
aimed, important[10] = false, false
other:PostCastStart("nameplate1", 10, false)
check(other.__aimedGlow and other.__importantGlow, "a secret no is handed on, not tested")
check(Red(other) == 0 and Purple(other) == 0, "and shows nothing")
falseIsSecret = false

-- ---------------------------------------------------------------------------
-- The caster changes target
-- ---------------------------------------------------------------------------

aimed, important[SECRET_ID] = SECRET_NO, SECRET_YES
cast:PostCastStart("nameplate1", SECRET_ID, false)
local before = importantAsked
aimed = SECRET_YES
NP.UpdateAimedGlow(cast, "nameplate1")
check(Red(cast) == 1 and Purple(cast) == 0, "turning to you brings the red glow")
aimed = SECRET_NO
NP.UpdateAimedGlow(cast, "nameplate1")
check(Red(cast) == 0 and Purple(cast) == 1, "turning away gives the purple one back")
check(importantAsked == before, "the spell itself is not asked about again")

-- ---------------------------------------------------------------------------
-- Stop, failure and reuse
-- ---------------------------------------------------------------------------

for _, name in ipairs({ "PostCastStop", "PostCastFail", "PostCastInterrupted" }) do
	for _, target in ipairs({ SECRET_YES, SECRET_NO }) do
		aimed = target
		cast:PostCastStart("nameplate1", SECRET_ID, false)
		check(Red(cast) + Purple(cast) == 1, "lit before " .. name)
		cast[name](cast, "nameplate1", SECRET_ID)
		check(Red(cast) == 0 and Purple(cast) == 0, name .. " clears both")
	end
end

aimed = SECRET_YES
cast:PostCastStart("nameplate1", SECRET_ID, false)
aimed = false
cast:PostCastStart("nameplate1", 10, false)
check(Red(cast) == 0 and Purple(cast) == 0, "the next unit's plain cast carries nothing over")
cast:PostCastStart("nameplate1", 20, false)
check(Purple(cast) == 1, "a readable no lets the purple glow through again")
check(cast.__aimedGlow:GetParent() == cast and cast.__importantGlow:GetParent() == cast, "both hide with the bar")

-- ---------------------------------------------------------------------------
-- Options
-- ---------------------------------------------------------------------------

local forced = 0
cast.ForceUpdate = function(self)
	forced = forced + 1
	self:PostCastStart("nameplate1", SECRET_ID, false)
end
cast.IsVisible = function()
	return true
end
aimed, important[SECRET_ID] = SECRET_YES, SECRET_YES
NP.ConfigureCastbar(plate, db)
check(forced == 0, "other options leave a running cast alone")
db.CastOnYou = false
NP.ConfigureCastbar(plate, db)
check(forced == 1 and Red(cast) == 0 and Purple(cast) == 1, "red off: the purple glow shows by itself, at once")
db.CastImportant = false
aimedAsked, importantAsked = 0, 0
NP.ConfigureCastbar(plate, db)
check(Red(cast) == 0 and Purple(cast) == 0, "both off: no glow")
check(aimedAsked == 0 and importantAsked == 0, "and the game is not asked")
db.CastOnYou = true
NP.ConfigureCastbar(plate, db)
check(Red(cast) == 1 and Purple(cast) == 0, "back on during a cast")
cast:PostCastFail("nameplate1", SECRET_ID)
forced, db.CastImportant = 0, true
NP.ConfigureCastbar(plate, db)
check(forced == 0, "a failed cast held on screen is left alone")

db.CastOnYou, db.CastImportant = false, false
other = NewCast()
other:PostCastStart("nameplate1", SECRET_ID, false)
check(made == 0, "with both off nothing is built")

-- ---------------------------------------------------------------------------
-- The event behind it, on a whole plate
-- ---------------------------------------------------------------------------

env.AuraUtil = { AuraFilters = { CrowdControl = "CROWD_CONTROL", Dispellable = "DISPELLABLE" } }
env.C_UnitAuras = { AddPrivateAuraAnchor = function() end }
env.IsInInstance = function()
	return false
end
for _, key in ipairs({
	"Health", "HealthText", "ExecuteTint", "ExecuteMark", "Name", "NameStrip", "NameHover", "NameSelect", "NameShadow",
	"GuildName", "Classification", "QuestIcon", "QuestCount", "QuestHolder", "ClassIcon", "PrivateAuras", "KKUI_Debuffs",
	"KKUI_Buffs", "KKUI_CrowdControl", "KKUIAuras", "Power", "TargetArrows", "PostUpdate", "RaidTargetIndicator",
}) do
	PARTS[key] = true
end
K.oUF.RegisterStyle = function() end
sandbox:load("Modules/Nameplates/Quest.lua")
sandbox:load("Modules/Nameplates/Auras.lua")
sandbox:load("Modules/Nameplates/Style.lua")

local function StyledPlate()
	local styled = sandbox.newFrame(sandbox, "Button")
	styled.isNamePlate, styled.unit = true, "nameplate1"
	styled.Tag = function() end
	local handlers = {}
	styled.RegisterEvent = function(_, event, fn)
		handlers[event] = fn
	end
	NP.Style(styled)
	return styled, handlers
end

db.CastOnYou, db.CastImportant, db.CastTarget, db.ThreatHealthColor = true, true, false, false
local styled, handlers = StyledPlate()
check(handlers.UNIT_TARGET, "the plate listens for a new target without the target line too")
aimed, important[SECRET_ID] = SECRET_NO, SECRET_YES
styled.Castbar:PostCastStart("nameplate1", SECRET_ID, false)
styled.Castbar:Show()
aimed = SECRET_YES
handlers.UNIT_TARGET(styled, "UNIT_TARGET", "nameplate1")
check(Red(styled.Castbar) == 1 and Purple(styled.Castbar) == 0, "and turns the glow red mid-cast")
styled.Castbar:PostCastFail("nameplate1", SECRET_ID)
handlers.UNIT_TARGET(styled, "UNIT_TARGET", "nameplate1")
check(Red(styled.Castbar) == 0, "but not on a failed cast still on screen")

db.CastOnYou = false
styled, handlers = StyledPlate()
check(not handlers.UNIT_TARGET, "with nothing to follow, no event")
