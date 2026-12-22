-- Nameplate extras (Modules/Nameplates/Extras.lua): totem and minion
-- classification, totem element colours, and the range fade decision.

local env = sandbox.env

-- A stand-in for a secret value. Set before the core loads, which keeps its
-- own reference to issecretvalue.
local SECRET = setmetatable({}, { __tostring = function()
	return "<secret>"
end })
env.issecretvalue = function(v)
	return v == SECRET
end

local SPELL_NAMES = {
	[3599] = "Searing Totem",
	[8190] = "Magma Totem",
	[8227] = "Flametongue Totem",
	[8181] = "Frost Resistance Totem",
	[8071] = "Stoneskin Totem",
	[2484] = "Earthbind Totem",
	[5730] = "Stoneclaw Totem",
	[8075] = "Strength of Earth Totem",
	[8143] = "Tremor Totem",
	[5394] = "Healing Stream Totem",
	[5675] = "Mana Spring Totem",
	[16190] = "Mana Tide Totem",
	[8166] = "Poison Cleansing Totem",
	[8170] = "Disease Cleansing Totem",
	[8184] = "Fire Resistance Totem",
	[8177] = "Grounding Totem",
	[8512] = "Windfury Totem",
	[8835] = "Grace of Air Totem",
	[10595] = "Nature Resistance Totem",
	[15107] = "Windwall Totem",
	[6495] = "Sentry Totem",
}

local rangeAnswers = {}
local interactAnswer
env.C_Spell = {
	GetSpellName = function(id)
		return SPELL_NAMES[id]
	end,
	GetSpellTexture = function()
		return 136040
	end,
	IsSpellInRange = function(id)
		return rangeAnswers[id]
	end,
}
env.C_SpellBook = {
	IsSpellKnown = function()
		return true
	end,
}
env.CheckInteractDistance = function()
	return interactAnswer
end

-- Captured as locals when Extras.lua loads, so they are set up first.
local tickers = 0
local live
env.C_Timer = {
	NewTicker = function()
		tickers = tickers + 1
		live = { Cancel = function(self)
			self.cancelled = true
		end }
		return live
	end,
	After = function() end,
}
local attackableByUnit = {}
env.UnitCanAttack = function(_, unit)
	return attackableByUnit[unit]
end
local plateByUnit = {}
env.C_NamePlate = {
	GetNamePlateForUnit = function(unit)
		return plateByUnit[unit]
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Nameplate.RangeFade = true
C.Nameplate.RangeFadeAlpha = 0.45
C.Nameplate.ShowPower = false
C.Nameplate.TotemBadges = true
C.Nameplate.MinionBadges = false
C.Nameplate.BadgeSize = 22

sandbox:load("Modules/Nameplates/Core.lua")
sandbox:load("Modules/Nameplates/Extras.lua")
local np = sandbox:module("Nameplates")
check(type(np.ClassifyMinion) == "function", "ClassifyMinion is on the module")

-- ---------------------------------------------------------------------------
-- Totem element from the name
-- ---------------------------------------------------------------------------

local element, spell = np.TotemElement("Searing Totem")
check(element == "fire" and spell == 3599, "Searing Totem is fire, first rank 3599")
check(np.TotemElement("Searing Totem III") == "fire", "a numbered rank name still matches")
check(np.TotemElement("Healing Stream Totem IV") == "water", "Healing Stream is water")
check(np.TotemElement("Mana Tide Totem") == "water", "Mana Tide is water, not caught by Mana Spring")
check(np.TotemElement("Strength of Earth Totem II") == "earth", "Strength of Earth is earth")
check(np.TotemElement("Stoneclaw Totem") == "earth", "Stoneclaw is earth, not mixed up with Stoneskin")
check(np.TotemElement("Fire Resistance Totem") == "water", "Fire Resistance is a water totem")
check(np.TotemElement("Frost Resistance Totem") == "fire", "Frost Resistance is a fire totem")
check(np.TotemElement("Windfury Totem") == "air", "Windfury is air")
check(np.TotemElement("Brain Wash Totem") == nil, "an NPC totem has no element")
check(np.TotemElement("Kobold Vermin") == nil, "an ordinary mob has no element")
check(np.TotemElement(SECRET) == nil, "a secret name gives no element")
check(np.TotemElement(nil) == nil and np.TotemElement("") == nil, "no name gives no element")

-- ---------------------------------------------------------------------------
-- Element colours
-- ---------------------------------------------------------------------------

local colors = np.TOTEM_ELEMENT_COLORS
for _, key in ipairs({ "fire", "earth", "water", "air" }) do
	local col = colors[key]
	local ok = type(col) == "table" and #col == 3
	for i = 1, 3 do
		ok = ok and type(col[i]) == "number" and col[i] >= 0 and col[i] <= 1
	end
	check(ok, key .. " has an RGB colour in 0..1")
end
check(colors.fire[1] > colors.fire[3], "fire is warm (more red than blue)")
check(colors.water[3] > colors.water[1], "water is cool (more blue than red)")
-- Every element a totem can map to has a colour.
for _, name in pairs(SPELL_NAMES) do
	local el = np.TotemElement(name)
	check(el and colors[el] ~= nil, name .. " maps to a coloured element")
end

-- ---------------------------------------------------------------------------
-- Classification
-- ---------------------------------------------------------------------------

local db = { TotemBadges = true, MinionBadges = false }
check(np.ClassifyMinion(11, nil, true, true, false, db) == "totem", "creature type 11 is a totem")
check(np.ClassifyMinion(nil, "fire", nil, true, false, db) == "totem", "a secret type still matches by totem name")
check(np.ClassifyMinion(7, nil, true, true, false, db) == false, "a minion with badges for minions off keeps its plate")
check(np.ClassifyMinion(1, nil, false, true, false, db) == false, "a beast is not a badge")
check(np.ClassifyMinion(11, "fire", true, true, true, db) == false, "a player is never a badge")

local both = { TotemBadges = true, MinionBadges = true }
check(np.ClassifyMinion(1, nil, true, true, false, both) == "minion", "an enemy pet is a minion badge when asked")
check(np.ClassifyMinion(1, nil, true, false, false, both) == false, "a friendly pet keeps its plate")
check(np.ClassifyMinion(1, nil, nil, true, false, both) == false, "an unreadable minion flag is not a badge")
check(np.ClassifyMinion(11, nil, true, false, false, both) == "totem", "a friendly totem is still a totem badge")

local none = { TotemBadges = false, MinionBadges = true }
check(np.ClassifyMinion(11, "air", true, true, false, none) == "minion", "with totem badges off an enemy totem falls to the minion rule")
check(np.ClassifyMinion(11, "air", true, false, false, none) == false, "with totem badges off a friendly totem keeps its plate")

-- ---------------------------------------------------------------------------
-- Range fade decision
-- ---------------------------------------------------------------------------

local RF = np.RangeFadeAlpha
check(RF(false, true, false, 0.45) == 0.45, "enemy out of range fades")
check(RF(true, true, false, 0.45) == 1, "the target never fades")
check(RF(false, true, true, 0.45) == 1, "enemy in range stays full")
check(RF(false, true, nil, 0.45) == 1, "an unanswered check stays full")
check(RF(false, false, false, 0.45) == 1, "a friendly unit never fades")
check(RF(false, nil, false, 0.45) == 1, "an unreadable attackable flag never fades")
check(RF(false, true, false, nil) == 1, "a missing alpha setting is no fade")
check(RF(false, true, false, -0.2) == 0, "alpha is clamped at 0")
check(RF(false, true, false, 3) == 1, "alpha is clamped at 1")

-- ---------------------------------------------------------------------------
-- Range probe
-- ---------------------------------------------------------------------------

local probes = { 133, 116 }
rangeAnswers = { [133] = false, [116] = true }
check(np.ProbeRange("nameplate1", probes) == true, "any probe that reaches means in range")

rangeAnswers = { [133] = false, [116] = false }
interactAnswer = false
check(np.ProbeRange("nameplate1", probes) == false, "every probe saying no means out of range")

interactAnswer = true
check(np.ProbeRange("nameplate1", probes) == true, "inside duel distance counts as in range (melee, dead zone)")
interactAnswer = SECRET
check(np.ProbeRange("nameplate1", probes) == false, "a secret duel answer is ignored")

rangeAnswers = {}
interactAnswer = true
check(np.ProbeRange("nameplate1", probes) == nil, "no probe answering is unknown, even inside duel distance")

rangeAnswers = { [133] = SECRET, [116] = false }
interactAnswer = false
local inRange, secret, hasSecret = np.ProbeRange("nameplate1", probes)
check(inRange == nil and hasSecret == true and secret == SECRET, "a secret answer is handed back with its flag")

local _, _, plainFlag = np.ProbeRange("nameplate1", { 116 })
check(plainFlag == false, "the secret flag is a plain false without a secret")

rangeAnswers = { [133] = SECRET, [116] = true }
local yes, _, flag = np.ProbeRange("nameplate1", probes)
check(yes == true and flag == false, "a readable yes wins over a secret answer")

check(np.ProbeRange("nameplate1", {}) == nil, "no known probes is unknown")

-- ---------------------------------------------------------------------------
-- Known ranks
-- ---------------------------------------------------------------------------

local knownIDs = { [133] = true, [99001] = true }
env.C_SpellBook.IsSpellKnown = function(id)
	return knownIDs[id] == true
end
SPELL_NAMES[116] = "Frostbolt"
env.C_Spell.GetSpellInfo = function(name)
	if name == "Frostbolt" then
		return { spellID = 99001 }
	end
end
check(K.KnownSpell(133) == 133, "a known lowest rank is used as is")
check(K.KnownSpell(116) == 99001, "a rank taught under a new ID is found by name")
check(K.KnownSpell(5143) == nil, "a spell not known at all is dropped")

-- Frames and plates ask the same attacks, and never one that goes off on the next
-- swing, which the game calls in range at any distance.
local realKnown, realClass, form = env.C_SpellBook.IsSpellKnown, K.Class, nil
env.C_SpellBook.IsSpellKnown = function()
	return true
end
env.GetShapeshiftFormID = function()
	return form
end
local function Asks(class, id)
	K.Class = class
	K.ResetHarmProbes()
	for _, probe in ipairs(K.HarmProbes()) do
		if probe == id then
			return true
		end
	end
	return false
end
check(not Asks("WARRIOR", 78) and Asks("WARRIOR", 100), "a warrior is not asked for Heroic Strike")
check(not Asks("HUNTER", 2973) and Asks("HUNTER", 2974), "nor a hunter for Raptor Strike")
check(not Asks("DRUID", 6807) and Asks("DRUID", 5176), "nor a druid for Maul")
form = 5
check(Asks("DRUID", 6795) and not Asks("DRUID", 5176), "a bear is asked for its melee abilities only")
form = nil
env.C_SpellBook.IsSpellKnown, K.Class = realKnown, realClass
K.ResetHarmProbes()

-- ---------------------------------------------------------------------------
-- Polling and the target plate
-- ---------------------------------------------------------------------------

check(np.RangeNeedsPoll(true) == true, "an attackable plate keeps the poll")
check(np.RangeNeedsPoll(nil) == true, "an unreadable plate keeps the poll")
check(np.RangeNeedsPoll(false) == false, "a friendly plate does not need the poll")

local function FakePlate(unit)
	local base = { name = unit .. "-base" }
	local frame = { unit = unit, alpha = 1 }
	function frame:IsVisible()
		return true
	end
	function frame:GetParent()
		return base
	end
	function frame:SetAlpha(a)
		self.alpha = a
	end
	function frame:SetAlphaFromBoolean(_, a)
		self.alpha = a
	end
	return frame, base
end

-- Every probe says no from here on: anything attackable is out of reach.
rangeAnswers = { [133] = false }
interactAnswer = false
local probeList = { 133 }
local realProbe = np.ProbeRange
np.ProbeRange = function(unit)
	return realProbe(unit, probeList)
end

local enemy, enemyBase = FakePlate("nameplate1")
local friend = FakePlate("nameplate2")
attackableByUnit.nameplate1 = true
attackableByUnit.nameplate2 = false

np.OnPlateAdded(enemy)
np.OnPlateAdded(friend)
check(tickers == 1, "a new plate starts one ticker")
np:RefreshRangeFade()
check(enemy.alpha == 0.45, "an enemy out of reach fades")
check(friend.alpha == 1, "a friendly plate stays full")

-- The target's plate appears after the target change: it must still go full.
plateByUnit.target = enemyBase
np:RefreshRangeFade()
check(enemy.alpha == 1, "the target's plate is found on the next pass and stays full")
plateByUnit.target = nil
np:RefreshRangeFade()
check(enemy.alpha == 0.45, "a cleared target fades again")

-- Only friendly plates left: the poll stops.
np.OnPlateRemoved(enemy)
check(enemy.alpha == 1, "a released plate is put back to full")
np:RefreshRangeFade()
check(live and live.cancelled == true, "the ticker stops when no attackable plate is left")

-- The removed plate must not stay the target plate when reused.
plateByUnit.target = enemyBase
np.OnPlateRemoved(enemy)
local other = FakePlate("nameplate3")
attackableByUnit.nameplate3 = true
np.OnPlateAdded(other)
plateByUnit.target = nil
np:RefreshRangeFade()
check(other.alpha == 0.45, "a stale target plate does not keep another plate full")

np.ProbeRange = realProbe

check(#sandbox.errors == 0, "no errors raised while loading or running the extras")
