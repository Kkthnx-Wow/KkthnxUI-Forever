-- Combat text alerts (CombatText/Alerts.lua): combat state, the low health
-- warning driven by a curve, cooldown ready once. Pins secret cooldown reads and
-- the stop/start of the feature.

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

local health, healthMax = 100, 100
-- A stand-in for the game's curve: straight lines between its points.
env.C_CurveUtil = {
	CreateCurve = function()
		local points = {}
		return {
			SetType = function() end,
			AddPoint = function(_, x, y)
				points[#points + 1] = { x, y }
			end,
			At = function(_, x)
				for i = 2, #points do
					local from, to = points[i - 1], points[i]
					if x <= to[1] then
						return from[2] + (to[2] - from[2]) * (x - from[1]) / (to[1] - from[1])
					end
				end
				return points[#points][2]
			end,
		}
	end,
}
env.Enum = env.Enum or {}
env.Enum.LuaCurveType = { Linear = 0 }
env.UnitHealthPercent = function(_, _, curve)
	return curve:At(health / healthMax)
end

local dead = false
env.UnitIsDeadOrGhost = function()
	return dead
end

local cooldown = { startTime = 0, duration = 0 }
env.C_Spell = env.C_Spell or {}
env.C_Spell.GetSpellCooldown = function()
	return cooldown
end
env.C_Spell.GetSpellName = function(id)
	return "Spell" .. id
end
env.C_Spell.GetSpellTexture = function()
	return 135812
end
env.C_SpellBook = env.C_SpellBook or {}
env.C_SpellBook.IsSpellKnown = function()
	return true
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/CombatText/Core.lua")
sandbox:load("Modules/CombatText/Engine.lua")
local poll = {}
sandbox.K.NewTicker = function(frame, _, fn)
	poll.frame, poll.fn = frame, fn
end
sandbox:load("Modules/CombatText/Alerts.lua")
local Module = sandbox:module("CombatText")
local C = env.KkthnxUI[2]
K = env.KkthnxUI[1]

C.CombatText.Enable = true
C.CombatText.CombatState = true
C.CombatText.LowHealth = true
C.CombatText.LowHealthPercent = 35
C.CombatText.CooldownAlerts = true
C.CombatText.CooldownList = "12345"
C.QoL = C.QoL or {}
C.QoL.CombatAlert = false
Module:Apply()

local function count()
	return #Module.Areas.Alerts.active
end
local function last()
	local a = Module.Areas.Alerts.active
	return a[#a].msg
end
local function reset()
	Module:ClearAreas()
end

-- Combat state.
reset()
sandbox:fire("PLAYER_REGEN_DISABLED")
check(count() == 1 and last().text == "+Combat" and last().color == K.Colors.accent, "enter combat")
reset()
sandbox:fire("PLAYER_REGEN_ENABLED")
check(count() == 1 and last().text == "-Combat", "leave combat")
-- Dying ends combat too; "-Combat" over a corpse says nothing useful.
reset()
dead = true
sandbox:fire("PLAYER_REGEN_ENABLED")
check(count() == 0, "no -Combat when combat ends by dying")
dead = false
reset()
C.QoL.CombatAlert = true
sandbox:fire("PLAYER_REGEN_DISABLED")
check(count() == 0, "QoL combat alert takes precedence")
C.QoL.CombatAlert = false
C.CombatText.CombatState = false
sandbox:fire("PLAYER_REGEN_DISABLED")
check(count() == 0, "combat state option off")
C.CombatText.CombatState = true

-- Low health. The value is secret, so the warning is drawn all the time and its
-- alpha comes from a curve over the health.
reset()
local warning = Module.LowHealthText
check(warning and warning:GetText() == "Low Health", "the warning is built")
local function lowHealth()
	sandbox:fire("UNIT_HEALTH", "player")
	return warning:IsShown() and warning:GetAlpha() or 0
end
health = 30
check(lowHealth() == 1, "shown below the threshold")
health = 35
check(lowHealth() == 0, "gone at the threshold")
health = 34
check(lowHealth() == 1 and count() == 0, "back below it, without a line of its own")
C.CombatText.LowHealthPercent = 20
Module:Apply()
check(lowHealth() == 0, "a new threshold is used at once")
C.CombatText.LowHealthPercent = 35
Module:Apply()
check(lowHealth() == 1, "and the old one again")
dead = true
check(lowHealth() == 0, "not over a corpse")
dead = false
check(lowHealth() == 1, "back when alive and still low")
C.CombatText.LowHealth = false
Module:Apply()
check(lowHealth() == 0, "low health option off")
C.CombatText.LowHealth = true
C.CombatText.Enable = false
Module:Apply()
check(not warning:IsShown(), "hidden when the module stops")
C.CombatText.Enable = true
Module:Apply()
health = 100
check(lowHealth() == 0, "full health shows nothing")
Module:PreviewLowHealth()
check(warning:IsShown() and warning:GetAlpha() == 1, "the Test button shows it at full health")
sandbox.clock = sandbox.clock + 5
sandbox:runTimers()
check(warning:GetAlpha() == 0, "for a moment only")

-- Cooldown ready.
reset()
cooldown = { startTime = 10, duration = 30 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 0, "cooling: nothing yet")
cooldown = { startTime = 0, duration = 0 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1 and last().text == "Spell12345 Ready" and last().icon == 135812 and last().color == K.Colors.accent, "ready fires once")
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1, "no second ready")
reset()
cooldown = { startTime = 10, duration = 1.5 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 0, duration = 0 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 0, "global cooldown alone is not a cooldown")
reset()
cooldown = { startTime = 10, duration = 30 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = SECRET, duration = SECRET }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 0, duration = 0 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1 and #sandbox.errors == 0, "secret read skips that time, ready later")
reset()
C.CombatText.CooldownList = "99999"
Module:RefreshCooldownList()
cooldown = { startTime = 10, duration = 30 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
env.C_SpellBook.IsSpellKnown = function()
	return false
end
sandbox:fire("SPELLS_CHANGED")
cooldown = { startTime = 0, duration = 0 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 0, "unknown spell never alerts")
env.C_SpellBook.IsSpellKnown = function()
	return true
end
C.CombatText.CooldownList = "12345"
Module:RefreshCooldownList()

-- Ready while the global cooldown runs.
reset()
cooldown = { startTime = 10, duration = 30 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 50, duration = 1.5 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1, "ready once when the global cooldown shows instead of 0")

-- In combat the duration is secret for the whole fight; isActive and isOnGCD
-- are documented as never secret, so they carry the rule.
reset()
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 0, "secret duration, cooling: nothing yet")
cooldown = { startTime = SECRET, duration = SECRET, isActive = false, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1 and last().text == "Spell12345 Ready", "secret duration: ready once when no longer active")
reset()
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = true }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1, "secret duration: ready when only the global cooldown is left")
reset()
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = true }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = SECRET, duration = SECRET, isActive = false, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 0 and #sandbox.errors == 0, "secret duration: the global cooldown alone is not a cooldown")

-- A client that leaves isOnGCD nil: a global cooldown is told apart by its
-- readable duration, and a secret one changes nothing, so no false Ready.
reset()
cooldown = { startTime = 50, duration = 1.5, isActive = true }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 0, duration = 0, isActive = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 0, "no isOnGCD: a global cooldown read is not a cooldown")
cooldown = { startTime = SECRET, duration = SECRET, isActive = true }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 0, duration = 0, isActive = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 0, "no isOnGCD and a secret duration: no false Ready")
cooldown = { startTime = 10, duration = 30, isActive = true }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 0, duration = 0, isActive = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1, "no isOnGCD: a real cooldown still alerts once")

-- An option change does not forget a running cooldown, and adding a spell to
-- the list keeps the cooldowns already running.
reset()
cooldown = { startTime = 10, duration = 30 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
Module:Refresh()
cooldown = { startTime = 0, duration = 0 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1, "ready after an unrelated option change")
reset()
cooldown = { startTime = 10, duration = 30 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
C.CombatText.CooldownList = "12345, 678"
Module:RefreshCooldownList()
cooldown = { startTime = 0, duration = 0 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1 and last().text == "Spell12345 Ready", "adding a spell keeps the others cooling")
C.CombatText.CooldownList = "12345"
Module:RefreshCooldownList()

-- A listed rank the player outgrew resolves by name.
reset()
local knownIDs = { [200] = true }
env.C_SpellBook.IsSpellKnown = function(id)
	return knownIDs[id] or false
end
env.C_Spell.GetSpellInfo = function()
	return { spellID = 200 }
end
local cooldownIDs = {}
env.C_Spell.GetSpellCooldown = function(id)
	cooldownIDs[id] = true
	return cooldown
end
C.CombatText.CooldownList = "100"
Module:RefreshCooldownList()
cooldown = { startTime = 10, duration = 30 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 0, duration = 0 }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1 and last().text == "Spell200 Ready" and cooldownIDs[200] and not cooldownIDs[100], "higher rank found by name")
env.C_SpellBook.IsSpellKnown = function()
	return true
end
env.C_Spell.GetSpellInfo = nil
C.CombatText.CooldownList = "12345"
Module:RefreshCooldownList()

-- Two listed ranks of one spell: one alert.
reset()
knownIDs = { [200] = true }
env.C_SpellBook.IsSpellKnown = function(id)
	return knownIDs[id] or false
end
env.C_Spell.GetSpellInfo = function()
	return { spellID = 200 }
end
C.CombatText.CooldownList = "100, 200"
Module:RefreshCooldownList()
cooldown = { startTime = 10, duration = 30, isActive = true, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
cooldown = { startTime = 0, duration = 0, isActive = false, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1, "two ranks of one spell alert once")
env.C_SpellBook.IsSpellKnown = function()
	return true
end
env.C_Spell.GetSpellInfo = nil
C.CombatText.CooldownList = "12345"
Module:RefreshCooldownList()

-- A cooldown that ends without an event is found by the poller, which only
-- trusts isActive, since isOnGCD is not reliable outside the event.
reset()
check(not poll.frame:IsShown(), "no polling with nothing cooling")
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(poll.frame:IsShown(), "polling while a spell cools")
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = true }
poll.fn()
check(count() == 0, "a poll does not read isOnGCD")
cooldown = { startTime = 0, duration = 0, isActive = false, isOnGCD = false }
poll.fn()
check(count() == 1 and not poll.frame:IsShown(), "a poll finds it ready, then stops")

-- What ends while the module or the option is off is not announced later.
for _, option in ipairs({ "Enable", "CooldownAlerts" }) do
	reset()
	cooldown = { startTime = 10, duration = 30, isActive = true, isOnGCD = false }
	sandbox:fire("SPELL_UPDATE_COOLDOWN")
	C.CombatText[option] = false
	Module:Apply()
	cooldown = { startTime = 0, duration = 0, isActive = false, isOnGCD = false }
	sandbox:fire("SPELL_UPDATE_COOLDOWN")
	C.CombatText[option] = true
	Module:Apply()
	sandbox:fire("SPELL_UPDATE_COOLDOWN")
	check(count() == 0, "no old Ready after " .. option .. " was off")
end

-- Stopping removes the handlers; starting again registers them once.
reset()
local spawns = 0
local realSpawn = Module.Spawn
Module.Spawn = function(self, ...)
	spawns = spawns + 1
	return realSpawn(self, ...)
end
sandbox:fire("PLAYER_REGEN_DISABLED")
check(spawns == 1, "one spawn while running")
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(poll.frame:IsShown(), "a spell is cooling as combat text goes off")
C.CombatText.Enable = false
Module:Apply()
spawns = 0
cooldown = { startTime = 0, duration = 0, isActive = false, isOnGCD = false }
poll.fn()
check(spawns == 0 and not poll.frame:IsShown(), "no Ready from the poller after stop")
sandbox:fire("PLAYER_REGEN_DISABLED")
health = 10
sandbox:fire("UNIT_HEALTH", "player")
check(spawns == 0, "no spawn after stop")
C.CombatText.Enable = true
Module:Apply()
health = 100
sandbox:fire("UNIT_HEALTH", "player")
sandbox:fire("PLAYER_REGEN_DISABLED")
check(spawns == 1, "exactly one spawn after restart")
Module.Spawn = realSpawn
check(#sandbox.errors == 0, "no errors overall")

-- Unlearned on cooldown: the poller rests. Listed twice: still one alert.
C.CombatText.CooldownList = "12345,12345"
Module:Apply()
reset()
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(poll.frame:IsShown(), "a listed spell is cooling")
cooldown = { startTime = 0, duration = 0, isActive = false, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
check(count() == 1, "a spell listed twice alerts once, got " .. count())
cooldown = { startTime = SECRET, duration = SECRET, isActive = true, isOnGCD = false }
sandbox:fire("SPELL_UPDATE_COOLDOWN")
env.C_SpellBook.IsSpellKnown = function()
	return false
end
sandbox:fire("SPELLS_CHANGED")
poll.fn()
check(not poll.frame:IsShown(), "a spell unlearned on cooldown is not waited for")
check(#sandbox.errors == 0, "no errors at the end")
