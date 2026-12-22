-- Death log: recap copying and formatting, the five-death ring buffer, the
-- capture flow on PLAYER_DEAD, secret fields, and silence in chat.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Misc.DeathLog = true

local env = sandbox.env
local lines = {}
env.print = function(s)
	lines[#lines + 1] = tostring(s)
end
env.ChatAllowed = function()
	return true
end
env.DEFAULT_CHAT_FRAME = {
	AddMessage = function(_, s)
		lines[#lines + 1] = s
	end,
}
env.UISpecialFrames = {}
env.time = function()
	return 1765550000
end
env.GetRealZoneText = function()
	return "Elwynn Forest"
end
local dead = false
env.UnitIsDeadOrGhost = function()
	return dead
end
-- The game's death popup, a reused frame that can later carry another popup.
local deathDialog = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
deathDialog.GetBottom = function()
	return 800
end
deathDialog.GetEffectiveScale = function()
	return 1
end
env.UIParent.GetEffectiveScale = function()
	return 0.8
end
local deathPopup = false
env.StaticPopup_Visible = function(which)
	if which == "DEATH" and deathPopup then
		return "StaticPopup1", deathDialog
	end
	return nil
end
env.C_Spell = {
	GetSpellName = function(id)
		return ({ [133] = "Fireball" })[id]
	end,
	GetSpellTexture = function()
		return 135812
	end,
	GetSchoolString = function(school)
		return school == 20 and "Frostfire" or nil
	end,
}

-- Secrets: a table wrapper stands in for a secret value in the fake client.
local SECRET = setmetatable({}, { __tostring = function()
	return "<secret>"
end })
env.issecretvalue = function(v)
	return v == SECRET
end
K.IsSecret = env.issecretvalue

-- The recap the fake client hands out, newest first like the game's.
local recapEvents, recapMax, hasRecap = {}, 1000, true
env.C_DeathRecap = {
	HasRecapEvents = function()
		return hasRecap
	end,
	GetRecapEvents = function()
		return recapEvents
	end,
	GetRecapMaxHealth = function()
		return recapMax
	end,
}

-- Skinning reaches into template children the fake frames do not have.
for _, fn in ipairs({ "SkinButton", "SkinCloseButton", "SkinScrollBar", "CreateGradientBackground", "CreateBorder", "CreateBackground", "SetFont" }) do
	K[fn] = function() end
end

K.GUI = { SetupStateButton = function() end, HookStateButton = function() end, PaintStateButton = function() end }

sandbox:load("Modules/Misc/DeathLog.lua")
local DL = sandbox:module("DeathLog")
check(DL ~= nil, "the DeathLog module exists")

-- ---------------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------------

check(DL.FormatNumber(5) == "5", "small number as is")
check(DL.FormatNumber(1234) == "1,234", "thousands grouped")
check(DL.FormatNumber(1234567) == "1,234,567", "millions grouped")
check(DL.FormatNumber(-1234) == "-1,234", "negative grouped")
check(DL.FormatNumber(999.6) == "1,000", "rounded before grouping")

check(DL.FormatAgo(0) == "Death", "the killing moment reads Death")
check(DL.FormatAgo(2.44) == "-2.4s", "seconds before death, one decimal")
check(DL.FormatAgo(nil) == "", "no timestamp, no time")

local name, r = DL.SchoolInfo(4)
check(name == "Fire" and r == 1, "fire school named and coloured")
check(DL.SchoolInfo(20) == "Frostfire", "a mixed school asks the game")
check(DL.SchoolInfo(nil) == nil, "no school, nothing")

-- ---------------------------------------------------------------------------
-- BuildRecord
-- ---------------------------------------------------------------------------

local raw = {
	{ event = "SPELL_DAMAGE", timestamp = 110.0, spellId = 133, spellName = "Fireball", sourceName = "Kobold Geomancer", amount = 260, overkill = 60, school = 4, currentHP = 0 },
	{ event = "SWING_DAMAGE", timestamp = 108.5, sourceName = "Hogger", amount = 120, school = 1, currentHP = 200, critical = true },
	{ event = "SPELL_HEAL", timestamp = 107.0, spellId = 2050, spellName = "Lesser Heal", sourceName = "Priestly", amount = 150, school = 2, currentHP = 320 },
	{ event = "ENVIRONMENTAL_DAMAGE", timestamp = 105.0, environmentalType = "Falling", amount = 90, absorbed = 10, school = 1, currentHP = 170 },
	{ event = "SPELL_DAMAGE", timestamp = 104.0, spellId = 133, sourceName = "Hidden Caster", hideCaster = true, amount = 30, resisted = 15, blocked = 5, school = 4, currentHP = 260 },
}
local rec = DL.BuildRecord(raw, 1000, 1765550000, "Elwynn Forest")
check(rec ~= nil and #rec.events == 5, "every event copied")
local e1, e2, e3, e4, e5 = rec.events[1], rec.events[2], rec.events[3], rec.events[4], rec.events[5]
check(e1.killingBlow == true and not e2.killingBlow, "the newest damage is the killing blow")
check(rec.killer == e1, "the record names its killer")
check(e1.ago == 0 and math.abs(e2.ago - 1.5) < 1e-9, "time before death from the newest timestamp")
check(e1.big == true, "the biggest hit is highlighted")
check(e2.big ~= true, "a 12% hit is not highlighted")
check(e2.ability == "Melee" and e2.icon ~= nil, "a swing reads as Melee")
check(e3.kind == "heal" and DL.FormatAmount(e3) == "+150", "a heal shows as a plus")
check(DL.FormatAmount(e1) == "-260", "damage shows as a minus")
check(e4.ability == "Falling" and e4.source == nil, "environment damage named from its type")
check(e5.source == nil, "a hidden caster is not shown")
check(e5.ability == "Fireball", "a missing spell name comes from the spell id")
check(DL.FormatHealth(e2) == "20%", "health along the way as a percent")
check(DL.FormatHealth(e1) == "0%", "zero health at death")
check(DL.FormatDetails(e1) == "Fire, 60 overkill", "school and overkill")
check(DL.FormatDetails(e2) == "Physical, Critical", "crit marked")
check(DL.FormatDetails(e4) == "Physical, 10 absorbed", "absorb listed")
check(DL.FormatDetails(e5) == "Fire, 15 resisted, 5 blocked", "resist and block listed")
check(DL.FormatDetails(e3) == "", "a heal lists no school")
check(DL.FormatHeadline(rec) == "Killed by Kobold Geomancer (Fireball)", "headline names source and ability")
check(rec.partial == false, "a plain recap is not partial")

-- A recap without max health still lists the hits, with raw health.
local noMax = DL.BuildRecord({ { event = "SWING_DAMAGE", timestamp = 5, amount = 50, currentHP = 0 } }, 0)
check(noMax and noMax.events[1].hpPct == nil and DL.FormatHealth(noMax.events[1]) == "0", "no max health, raw health")
check(noMax.events[1].big == true, "a lone hit is the biggest")
check(DL.FormatHeadline(noMax) == "Killed by Melee", "no source, the ability alone")

check(DL.BuildRecord({}, 1000) == nil, "an empty recap gives nothing")
check(DL.BuildRecord(nil, 1000) == nil, "no recap gives nothing")
check(DL.FormatHeadline(nil) == "Cause unknown", "no record, cause unknown")

-- Secret fields are dropped and the record marked partial.
local secretRec = DL.BuildRecord({ { event = "SPELL_DAMAGE", timestamp = 9, spellId = 133, sourceName = SECRET, amount = SECRET, currentHP = 10 } }, SECRET)
check(secretRec ~= nil and secretRec.partial == true, "a secret field marks the record partial")
check(secretRec.events[1].source == nil and secretRec.events[1].amount == nil, "secret fields are not kept")
check(secretRec.maxHealth == nil, "a secret max health is dropped")
check(DL.FormatAmount(secretRec.events[1]) == "?", "an unknown amount reads ?")

-- ---------------------------------------------------------------------------
-- Ring buffer
-- ---------------------------------------------------------------------------

DL.deaths = {}
for i = 1, 7 do
	DL:Push(DL.BuildRecord({ { event = "SWING_DAMAGE", timestamp = i, amount = i * 10 } }, 100, i))
end
check(#DL.deaths == 5, "only the last five deaths are kept")
check(DL.deaths[1].time == 7 and DL.deaths[5].time == 3, "newest first, oldest dropped")
check(DL:Push(DL.BuildRecord({ { event = "SWING_DAMAGE", timestamp = 7, amount = 70 } }, 100, 7)) == false, "the same recap twice is stored once")
check(#DL.deaths == 5, "still five")
DL.deaths[1].partial = true
check(DL:Push(DL.BuildRecord({ { event = "SWING_DAMAGE", timestamp = 8, amount = 80 } }, 100, 8), true) == true and DL.deaths[1].time == 8 and #DL.deaths == 5, "a second read replaces a partial record")
check(DL:Push(nil) == false, "nothing to push")

-- ---------------------------------------------------------------------------
-- Capture flow
-- ---------------------------------------------------------------------------

DL.deaths = {}
DL:OnEnable()
check(type(env.SlashCmdList.KKUI_DEATHLOG) == "function", "/kkdeath registered")

recapEvents = raw
dead = true
sandbox:fire("PLAYER_DEAD")
check(#DL.deaths == 1, "PLAYER_DEAD records the recap")
check(DL.deaths[1].zone == "Elwynn Forest", "the zone is kept")
check(DL.deathButton ~= nil and DL.deathButton:IsShown(), "the death button shows while dead")
local point, rel, relPoint, _, y = DL.deathButton:GetPoint(1)
check(point == "TOP" and rel == env.UIParent and relPoint == "TOP" and y == -170, "no death popup, the button sits top centre")

-- With the popup: placed under it, but anchored to UIParent, not to the reused frame.
deathPopup = true
deathDialog:Show()
DL:PlaceDeathButton()
point, rel, relPoint, _, y = DL.deathButton:GetPoint(1)
check(rel == env.UIParent and relPoint == "BOTTOM" and y == 800 * 1 / 0.8 - 6, "under the death popup, anchored to UIParent")
check(DL.deathButton:GetNumPoints() == 1, "one anchor only")
-- The popup closes (and its frame may show an invite next): the button moves to its own spot.
deathPopup = false
deathDialog:Hide()
local onHide = deathDialog:GetScript("OnHide")
check(type(onHide) == "function", "the popup's hide is watched")
onHide(deathDialog)
point, rel, relPoint, _, y = DL.deathButton:GetPoint(1)
check(rel == env.UIParent and relPoint == "TOP" and y == -170, "popup gone, the button moves back top centre")
DL:PlaceDeathButton()
DL:PlaceDeathButton()
deathPopup = true
deathDialog:Show()
DL:PlaceDeathButton()
DL:PlaceDeathButton()
deathPopup = false

-- Not filled in yet: retried on a timer.
hasRecap = false
recapEvents = { { event = "SWING_DAMAGE", timestamp = 300, amount = 999, currentHP = 0 } }
sandbox:fire("PLAYER_DEAD")
check(#DL.deaths == 1, "an empty recap waits")
hasRecap = true
sandbox:runTimers()
check(#DL.deaths == 2 and DL.deaths[1].killer.amount == 999, "the retry records it")

-- A second death right after: the game still hands out the recap of the first.
sandbox:fire("PLAYER_DEAD")
check(#DL.deaths == 2, "the old recap is not taken for the new death")
recapEvents = { { event = "SWING_DAMAGE", timestamp = 350, amount = 111, currentHP = 0 } }
sandbox:runTimers()
check(#DL.deaths == 3 and DL.deaths[1].killer.amount == 111, "the new one is recorded once it is there")
table.remove(DL.deaths, 1)

-- Secret in combat: kept partial, then read again after combat.
recapEvents = { { event = "SWING_DAMAGE", timestamp = 400, sourceName = SECRET, amount = 77, currentHP = 0 } }
sandbox:fire("PLAYER_DEAD")
check(#DL.deaths == 3 and DL.deaths[1].partial, "a secret recap is stored partial")
recapEvents = { { event = "SWING_DAMAGE", timestamp = 400, sourceName = "Defias Thug", amount = 77, currentHP = 0 } }
sandbox:fire("PLAYER_REGEN_ENABLED")
check(#DL.deaths == 3 and not DL.deaths[1].partial and DL.deaths[1].killer.source == "Defias Thug", "after combat the full recap replaces it")

-- Secret in combat, and not there yet right when it ends.
local kept = #DL.deaths
recapEvents = { { event = "SWING_DAMAGE", timestamp = 450, sourceName = SECRET, amount = 88, currentHP = 0 } }
sandbox:fire("PLAYER_DEAD")
check(DL.deaths[1].partial, "the next one is partial too")
hasRecap = false
sandbox:fire("PLAYER_REGEN_ENABLED")
recapEvents = { { event = "SWING_DAMAGE", timestamp = 450, sourceName = "Hogger", amount = 88, currentHP = 0 } }
hasRecap = true
sandbox:runTimers()
check(#DL.deaths == kept + 1 and not DL.deaths[1].partial and DL.deaths[1].killer.source == "Hogger", "the recap is asked for again and replaces the partial one")
table.remove(DL.deaths, 1)

-- A death the game kept no recap for must not offer the one before it.
local older = #DL.deaths
DL:HideDeathButton()
hasRecap = false
sandbox:fire("PLAYER_DEAD")
sandbox:runTimers()
check(#DL.deaths == older and not DL.deathButton:IsShown(), "no recap, no button that opens an older death")
hasRecap = true
DL:ShowDeathButton()

-- Released and then back alive.
sandbox:fire("PLAYER_ALIVE")
check(DL.deathButton:IsShown(), "a ghost keeps the button")
dead = false
sandbox:fire("PLAYER_UNGHOST")
check(not DL.deathButton:IsShown(), "alive again, the button goes")

-- The window: opens from the command, closes when a fight starts.
env.SlashCmdList.KKUI_DEATHLOG("")
check(DL.frame ~= nil and DL.frame:IsShown(), "/kkdeath opens the window")
check(DL.frame.headline:GetText() == "Killed by Defias Thug (Melee)", "the window shows the newest death")
check(DL.frame.rows[1] and DL.frame.rows[1].amount:GetText() == "-77", "the killing blow row")
sandbox:fire("PLAYER_REGEN_DISABLED")
check(not DL.frame:IsShown(), "entering combat closes the window")

-- Turned off: no more recording.
C.Misc.DeathLog = false
DL:ApplySettings()
dead = true
sandbox:fire("PLAYER_DEAD")
check(#DL.deaths == 3, "off, deaths are not recorded")
env.SlashCmdList.KKUI_DEATHLOG("")
check(#lines == 1 and lines[1]:find("off", 1, true), "the command says it is off, one line")
K.ToggleDeathLog()
check(#lines == 2 and lines[2]:find("off", 1, true), "/kk deaths (K.ToggleDeathLog) says it is off too")
check(not DL.frame:IsShown(), "off, the window stays shut")
C.Misc.DeathLog = true
DL:ApplySettings()

-- Chat stays quiet through every event path.
local before = #lines
sandbox:fire("PLAYER_DEAD")
sandbox:runTimers()
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:fire("PLAYER_ALIVE")
check(#lines == before, "a death prints nothing to chat")
check(#sandbox.errors == 0, "no errors raised: " .. tostring(sandbox.errors[1]))
