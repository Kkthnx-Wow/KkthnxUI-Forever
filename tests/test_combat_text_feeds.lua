-- Combat text feeds (CombatText/Feeds.lua): UNIT_COMBAT for the player goes to
-- Incoming, for the target to Outgoing. Pins secret values passing through,
-- the option gates, the group rule, no doubling on a self target and the
-- last-cast icon window.

local env = sandbox.env
env.GetCVar = function()
	return "0"
end
env.SetCVar = function()
	return true
end

local SECRET = setmetatable({}, {
	__tostring = function()
		error("secret tostring")
	end,
	__concat = function()
		error("secret concat")
	end,
})
env.issecretvalue = function(v)
	return v == SECRET
end
env.BreakUpLargeNumbers = function(v)
	return v
end
-- Stands in for the game's shortener; marks its output so the tests can see
-- which formatter ran. It takes secrets in the game, so it gets them here.
env.AbbreviateNumbers = function(v)
	if v == SECRET then
		return "short-secret"
	end
	return "short:" .. v
end

local inGroup = false
local selfTarget = false
local friendly = false
local attackable = true
env.UnitCanAttack = function()
	return attackable
end
env.IsInGroup = function()
	return inGroup
end
env.UnitIsUnit = function()
	return selfTarget
end
env.UnitIsFriend = function()
	return friendly
end
env.C_Spell = env.C_Spell or {}
env.C_Spell.GetSpellTexture = function()
	return 135812
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/CombatText/Core.lua")
sandbox:load("Modules/CombatText/Engine.lua")
sandbox:load("Modules/CombatText/Feeds.lua")
local Module = sandbox:module("CombatText")
local C = env.KkthnxUI[2]
K = env.KkthnxUI[1]

C.CombatText.Enable = true
Module:Apply()

local function count(key)
	return #Module.Areas[key].active
end
local function last(key)
	local a = Module.Areas[key].active
	return a[#a].msg
end
local function reset()
	Module:ClearAreas()
	inGroup, selfTarget, friendly, attackable = false, false, false, true
	C.CombatText.IncomingHeals = true
	C.CombatText.OutgoingInGroup = false
	C.CombatText.CritHighlight = false
end

-- Secret values.
reset()
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", SECRET, 4)
check(count("Incoming") == 1, "secret amount spawns one message")
check(last("Incoming").value == SECRET and last("Incoming").fmt == "-%s", "secret value kept under -%s")
reset()
sandbox:fire("UNIT_COMBAT", "player", "WOUND", SECRET, SECRET, SECRET)
check(count("Incoming") == 1 and not last("Incoming").crit, "secret flag and school: not a crit")
reset()
sandbox:fire("UNIT_COMBAT", "player", SECRET, "", 5, 1)
check(count("Incoming") == 0, "secret action skipped")
check(#sandbox.errors == 0, "no errors with secrets")

reset()
sandbox:fire("UNIT_COMBAT", "target", "WOUND", SECRET, SECRET, SECRET)
check(count("Outgoing") == 1, "secret flag and school outgoing spawns")
check(last("Outgoing").color == K.SchoolColors[1] and not last("Outgoing").crit, "secret school is physical, not crit")
check(#sandbox.errors == 0, "no errors with secret outgoing")

-- Incoming routing.
reset()
sandbox:fire("UNIT_COMBAT", "player", "HEAL", "", 7, 2)
check(last("Incoming").fmt == "+%s" and last("Incoming").color == K.Colors.positive, "heal is positive")
reset()
sandbox:fire("UNIT_COMBAT", "player", "DODGE", "", 0, 1)
check(last("Incoming").text == "Dodge" and last("Incoming").color == K.Colors.muted, "dodge is muted text")
check(last("Incoming").fmt == nil, "avoid has no fmt")
reset()
sandbox:fire("UNIT_COMBAT", "player", "ENERGIZE", "", 5, 1)
check(count("Incoming") == 0, "other actions ignored")

-- Options gate.
reset()
C.CombatText.IncomingHeals = false
sandbox:fire("UNIT_COMBAT", "player", "HEAL", "", 7, 2)
check(count("Incoming") == 0, "heals off")

-- Outgoing.
reset()
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(count("Outgoing") == 1 and last("Outgoing").color == K.SchoolColors[4], "solo outgoing uses school colour")
check(last("Outgoing").fmt == "%s", "outgoing fmt")
reset()
inGroup = true
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(count("Outgoing") == 0, "grouped: nothing")
C.CombatText.OutgoingInGroup = true
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(count("Outgoing") == 1, "grouped with the option: shown")

-- A friendly target: its wounds and misses are not ours to show, only heals.
reset()
attackable = false
friendly = true
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
sandbox:fire("UNIT_COMBAT", "target", "DODGE", "", 0, 1)
check(count("Outgoing") == 0, "friendly target: no damage or miss lines")
sandbox:fire("UNIT_COMBAT", "target", "HEAL", "", 7, 2)
check(count("Outgoing") == 1 and last("Outgoing").color == K.Colors.positive, "friendly target: heal still shows")
reset()
attackable = SECRET
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(count("Outgoing") == 0 and #sandbox.errors == 0, "secret attackable reads as not attackable")
reset()
attackable = nil
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(count("Outgoing") == 0, "no answer reads as not attackable")

-- Self target.
reset()
selfTarget = true
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", 9, 1)
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 1)
check(count("Incoming") + count("Outgoing") == 1, "self target not doubled")

-- Crit.
reset()
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "CRITICAL", 9, 4)
check(last("Outgoing").crit == true, "crit flagged")
reset()
C.CombatText.CritHighlight = true
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "CRITICAL", 9, 4)
check(last("Outgoing").color == K.Colors.highlight, "crit highlight colour")

-- Last cast icon.
reset()
sandbox:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 133)
sandbox.clock = sandbox.clock + 0.5
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(last("Outgoing").icon == 135812, "icon within 1s")
sandbox.clock = sandbox.clock + 1
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(last("Outgoing").icon == nil, "icon expired")
sandbox:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 133)
sandbox:fire("PLAYER_SWING")
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(last("Outgoing").icon == nil, "swing clears the icon")

-- Stopping removes the handlers; starting again registers them once.
reset()
local spawns = 0
local realSpawn = Module.Spawn
Module.Spawn = function(self, ...)
	spawns = spawns + 1
	return realSpawn(self, ...)
end
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", 9, 1)
check(spawns == 1, "one spawn while running")
C.CombatText.Enable = false
Module:Apply()
spawns = 0
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", 9, 1)
check(spawns == 0, "no spawn after stop")
C.CombatText.Enable = true
Module:Apply()
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", 9, 1)
check(spawns == 1, "exactly one spawn after restart")
Module.Spawn = realSpawn
check(#sandbox.errors == 0, "no errors overall")

-- Short Numbers: off by default, the full number; on, the game's shortener,
-- which also takes a secret amount.
reset()
check(C.CombatText.ShortNumbers == false, "short numbers off by default")
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", 12345, 1)
check(last("Incoming").value == 12345, "off: the full number")
C.CombatText.ShortNumbers = true
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", 12345, 1)
check(type(last("Incoming").value) == "string" and last("Incoming").value:find("^short"), "on: the shortened number")
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", SECRET, 1)
check(last("Outgoing").value == "short-secret", "on: a secret amount is shortened too")
C.CombatText.ShortNumbers = false
check(#sandbox.errors == 0, "no errors in the short number checks")

-- A hit that was absorbed, blocked or resisted arrives as damage with a flag. In
-- full it is zero and only the word shows, in part the number stands before it.
env.C_StringUtil = {
	TruncateWhenZero = function(v)
		return v == SECRET and "900" or v == 0 and "" or tostring(v)
	end,
	WrapString = function(text, prefix, suffix)
		return text == "" and "" or prefix .. text .. suffix
	end,
}
local function shown(key)
	local msg = last(key)
	return string.format(msg.fmt, msg.value)
end
C.CombatText.ShortNumbers = false
for flag, word in pairs({ ABSORB = "Absorb", BLOCK = "Block", RESIST = "Resist" }) do
	reset()
	sandbox:fire("UNIT_COMBAT", "player", "WOUND", flag, 0, 1)
	sandbox:fire("UNIT_COMBAT", "target", "WOUND", flag, 0, 4)
	check(shown("Incoming") == word and shown("Outgoing") == word, flag .. " in full shows the word")
	sandbox:fire("UNIT_COMBAT", "player", "WOUND", flag, 120, 1)
	sandbox:fire("UNIT_COMBAT", "target", "WOUND", flag, 120, 4)
	check(shown("Incoming") == "-120 " .. word and shown("Outgoing") == "120 " .. word, flag .. " in part shows both")
end
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "ABSORB", SECRET, 1)
check(shown("Incoming") == "-900 Absorb", "a secret amount works too")
C.CombatText.IncomingDamage = false
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "ABSORB", 120, 1)
check(shown("Incoming") == "Absorb", "no number with Incoming Damage off")
C.CombatText.IncomingDamage = true
C.CombatText.IncomingAvoids = false
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "ABSORB", 120, 1)
check(shown("Incoming") == "-120 ", "no word with Misses and Dodges off")
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "ABSORB", 0, 1)
check(shown("Incoming") == "", "and no lone zero for a hit that was soaked in full")
reset()
sandbox:fire("UNIT_COMBAT", "player", "DODGE", "", 0, 1)
check(count("Incoming") == 0, "Misses and Dodges off hides a dodge")
C.CombatText.IncomingAvoids = true
C.CombatText.IncomingDamage = false
sandbox:fire("UNIT_COMBAT", "player", "WOUND", "", 9, 1)
check(count("Incoming") == 0, "Incoming Damage off hides a hit")
C.CombatText.IncomingDamage = true
C.CombatText.Outgoing = false
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(count("Outgoing") == 0, "Show Outgoing off hides a hit")
C.CombatText.Outgoing = true
C.CombatText.SchoolColors = false
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(last("Outgoing").color == K.Colors.text, "Color by School off uses the text color")
C.CombatText.SchoolColors = true

-- A secret spell ID still gives its icon, which is secret as well.
reset()
env.C_Spell.GetSpellTexture = function(id)
	return id == SECRET and SECRET or 135812
end
sandbox:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", SECRET)
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(last("Outgoing").icon == SECRET, "secret spell: the icon is passed on")
check(Module.Areas.Outgoing.active[1].icon:IsShown(), "and shown")

-- While unit comparison is secret the target counts as someone else.
reset()
selfTarget = SECRET
sandbox:fire("UNIT_COMBAT", "target", "WOUND", "", 9, 4)
check(count("Outgoing") == 1, "secret self check: shown as outgoing")
check(#sandbox.errors == 0, "no errors in the added checks")
