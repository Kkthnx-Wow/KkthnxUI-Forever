-- A new spell rank takes the place of the highest one on the bars, and a lower
-- rank kept there on purpose stays, in whatever order two new ranks come in.

local env = sandbox.env

local ranks = { [101] = 1, [104] = 4, [105] = 5, [106] = 6 }
local slots, cursor = {}, nil
local loaded = true

env.C_Spell = {
	GetSpellName = function(id)
		return ranks[id] and "Heal" or "Other"
	end,
	GetSpellSubtext = function(id)
		if id == 105 and not loaded then
			return ""
		end
		return ranks[id] and "Rank " .. ranks[id] or ""
	end,
	PickupSpell = function(id)
		cursor = id
	end,
}
env.C_SpellBook = {
	IsSpellKnown = function()
		return true
	end,
}
env.GetActionInfo = function(slot)
	if slots[slot] then
		return "spell", slots[slot]
	end
end
env.GetCursorInfo = function()
	return cursor and "spell" or nil
end
env.PlaceAction = function(slot)
	slots[slot], cursor = cursor, slots[slot]
end
env.ClearCursor = function()
	cursor = nil
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/ActionBars/Core.lua")
sandbox:load("Modules/ActionBars/RankUpgrade.lua")
C.ActionBar.AutoUpgradeRanks = true
K:GetModule("ActionBars"):SetupRankUpgrade()

local function Learn(...)
	for _, id in ipairs({ ... }) do
		sandbox:fire("LEARNED_SPELL_IN_SKILL_LINE", id, 1, false)
	end
	sandbox:fire("SPELLS_CHANGED")
end

slots = { 104, 101 }
Learn(105)
check(slots[1] == 105 and slots[2] == 101, "the highest rank is replaced, the kept one stays")

slots = { 104, 101 }
Learn(106)
Learn(105)
check(slots[1] == 106 and slots[2] == 101, "a lower new rank after a higher one changes nothing")

slots, loaded = { 104, 101 }, false
Learn(105, 106)
loaded = true
sandbox:runTimers()
check(slots[1] == 106 and slots[2] == 101, "nor does one whose text came late")

slots = { 105, 101 }
Learn(105)
check(slots[1] == 105 and slots[2] == 101, "a rank the game placed itself leaves the kept one alone")

slots = { 104, 101, 105 }
Learn(105)
check(slots[1] == 105 and slots[2] == 101, "put in a slot of its own, the rank below it still goes")

-- The spell events come in bursts, long before the text has loaded.
slots, loaded = { 104, 101 }, false
Learn(105)
for _ = 1, 10 do
	sandbox:fire("SPELLS_CHANGED")
end
loaded = true
sandbox:fire("SPELL_TEXT_UPDATE", 105)
check(slots[1] == 105 and slots[2] == 101, "a burst of events does not use up the tries")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
