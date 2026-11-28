--[[-----------------------------------------------------------------------------
	LibRangeKit-1.0

	Estimates how far a unit is from the player as a band of yards.

	The game never hands out the distance to an enemy. What it does answer is
	"is this unit inside the range of this spell" and "inside this interact
	distance". Each yes gives an upper bound and each no a lower one, so asking
	every probe the player has narrows the distance to a band.

	Where the probes come from:
	  Spells   read from the player's own spellbook, with the range the game
	           reports for each one (talent bonuses included). No hand typed
	           spell list, so nothing goes stale when ranks or talents change.
	  Interact CheckInteractDistance, at the yards listed in INTERACT below.
	           The game does not let addons use it in combat on a unit the
	           player cannot attack, so those checks are skipped there.

	How it avoids wrong answers:
	  A probe that cannot answer (nil, secret, wrong target type) is left out.
	  Spells lie both ways: an on-next-swing attack says yes at any distance,
	  and a spell that only takes party members can say no to anyone else.
	  Spells with the same range form a bucket of up to three, and a bucket
	  whose spells disagree gives no bound. A spell the interact checks or the
	  agreed buckets prove wrong, either way, gets a strike. Three strikes and
	  it is not asked again this session. When nothing settles it, the answer
	  is nil: no band beats a wrong band.

	API
	  Kit.GetRange(unit) -> minYards, maxYards, inMelee, deadZone
	      nil when nothing could answer. maxYards is nil past the longest probe.
	      inMelee is true when the melee bucket reaches. deadZone is true when
	      the unit is known to be inside some probe's minimum range (Auto Shot,
	      Charge).
	  Kit.Answer(spellID) -> true, false or nil from the last GetRange call.
	  Kit.GetProbes("harm" | "help") -> the probe list, longest range first.
	      Read only. Each probe: { id, min, max, melee }.
	  Kit.GetInteract() -> { [index] = yards } in use for this character.
	  Kit.MELEE  the yards a melee probe stands for when it says no.
-----------------------------------------------------------------------------]]

local MAJOR, MINOR = "LibRangeKit-1.0", 1

local Kit = LibStub:NewLibrary(MAJOR, MINOR)
if not Kit then
	return
end

local next = next
local pairs = pairs
local sort = table.sort
local wipe = wipe

local CheckInteractDistance = CheckInteractDistance
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local UnitCanAssist = UnitCanAssist
local UnitCanAttack = UnitCanAttack
local UnitExists = UnitExists
local UnitIsUnit = UnitIsUnit
local UnitRace = UnitRace

local GetSpellInfo = C_Spell.GetSpellInfo
local IsAutoAttackSpell = C_Spell.IsAutoAttackSpell
local IsSpellHarmful = C_Spell.IsSpellHarmful
local IsSpellHelpful = C_Spell.IsSpellHelpful
local IsSpellInRange = C_Spell.IsSpellInRange
local GetNumSpellBookSkillLines = C_SpellBook.GetNumSpellBookSkillLines
local GetSpellBookSkillLineInfo = C_SpellBook.GetSpellBookSkillLineInfo
local GetSpellBookItemInfo = C_SpellBook.GetSpellBookItemInfo

local issecretvalue = issecretvalue or function()
	return false
end

local BANK_PLAYER = Enum.SpellBookSpellBank.Player
local ITEM_SPELL = Enum.SpellBookItemType.Spell

-- A melee attack reports a range of 0 or close to it, and its real reach
-- depends on both units' size. It is sorted as 5 yards, which is what the game
-- lists for melee spells, and reported back as "in melee", never as yards.
local MELEE = 5
Kit.MELEE = MELEE

-- Spells asked per bucket, and strikes before a spell is retired.
local PER_BUCKET = 3
local STRIKES = 3

-- Interact distances, in the same yards as spell ranges. They shrink for the
-- larger races. Index 3 is duel, 4 is follow. Measured on Forever with
-- /kk rangecal, Undead paladin, two runs on 2026-11-28: duel 7.02 and 6.99,
-- follow 26.93 and 26.98, each run good to about 0.1 yd. That is 7 and 27
-- within the noise. Index 2 (trade) and 1 (inspect) gave the same two, so
-- they add nothing. The other races are not measured on Forever yet.
local INTERACT = { [3] = 8, [4] = 28 }
local INTERACT_RACE = {
	Tauren = { [3] = 6, [4] = 25 },
	Scourge = { [3] = 7, [4] = 27 }, -- measured, see above
}

-- ---------------------------------------------------------------------------
-- Probe lists
-- ---------------------------------------------------------------------------

local NONE = {}
local harm, help = {}, {}
local interact -- picked for the player's race on first scan
local strikes = {} -- spellID -> count, kept across rescans for the session
local answers = {} -- spellID -> last answer
local interactIn = {} -- interact index -> last answer
local dirty = true

local function Readable(value)
	return value ~= nil and not issecretvalue(value)
end

-- Longest first, and a plain probe before one of the same reach that has a
-- minimum range. Spells of one bucket end up next to each other.
local function ByRange(a, b)
	if a.max ~= b.max then
		return a.max > b.max
	end
	if a.min ~= b.min then
		return a.min < b.min
	end
	return a.order < b.order
end

local function SameBucket(a, b)
	return a.max == b.max and a.min == b.min
end

local function AddSpell(spellID, seen, scratch)
	if seen[spellID] or (strikes[spellID] or 0) >= STRIKES then
		return
	end
	seen[spellID] = true
	local info = GetSpellInfo(spellID)
	if not info then
		return
	end
	local minRange, maxRange = info.minRange, info.maxRange
	if not Readable(minRange) or not Readable(maxRange) then
		return
	end
	-- The melee auto attack answers like an on-next-swing attack. Hunter Auto
	-- Shot and wand Shoot are ranged auto attacks and stay.
	if IsAutoAttackSpell(spellID) then
		return
	end

	local kind
	if IsSpellHarmful(spellID) then
		kind = "harm"
	elseif maxRange > 0 and IsSpellHelpful(spellID) then
		-- A helpful spell with no range is self only.
		kind = "help"
	else
		return
	end

	local melee = maxRange <= MELEE
	scratch[#scratch + 1] = {
		id = spellID,
		kind = kind,
		min = melee and 0 or minRange,
		max = melee and MELEE or maxRange,
		melee = melee,
		order = #scratch,
	}
end

-- Copy the sorted probes into list, at most PER_BUCKET per bucket.
local function Fill(list, sorted, kind)
	local last, count
	for i = 1, #sorted do
		local probe = sorted[i]
		if probe.kind == kind then
			if last and SameBucket(last, probe) then
				count = count + 1
			else
				last, count = probe, 1
			end
			if count <= PER_BUCKET then
				list[#list + 1] = probe
			end
		end
	end
end

local function Scan()
	dirty = false
	wipe(harm)
	wipe(help)
	wipe(answers)

	if not interact then
		local _, raceFile = UnitRace("player")
		interact = INTERACT_RACE[raceFile] or INTERACT
	end

	local seen, scratch = {}, {}
	for line = 1, GetNumSpellBookSkillLines() do
		local lineInfo = GetSpellBookSkillLineInfo(line)
		-- The guild line holds guild perks, and an off spec line spells that
		-- cannot be cast right now.
		if lineInfo and not lineInfo.isGuild and not lineInfo.offSpecID then
			local first = lineInfo.itemIndexOffset + 1
			for slot = first, first + lineInfo.numSpellBookItems - 1 do
				local item = GetSpellBookItemInfo(slot, BANK_PLAYER)
				if item and item.itemType == ITEM_SPELL and item.spellID and not item.isPassive and not item.isOffSpec then
					AddSpell(item.spellID, seen, scratch)
				end
			end
		end
	end
	sort(scratch, ByRange)
	Fill(harm, scratch, "harm")
	Fill(help, scratch, "help")
end

-- ---------------------------------------------------------------------------
-- Range
-- ---------------------------------------------------------------------------

-- Ask every probe once. Resolving a contradiction only reads these answers,
-- it never calls the game again.
local function Ask(list, unit)
	for i = 1, #list do
		local id = list[i].id
		local result = IsSpellInRange(id, unit)
		if Readable(result) then
			answers[id] = result and true or false
		end
	end
end

local function AskInteract(unit, allowed)
	for index in pairs(interact) do
		local result
		if allowed then
			result = CheckInteractDistance(unit, index)
		end
		if Readable(result) then
			interactIn[index] = result and true or false
		else
			interactIn[index] = nil
		end
	end
end

-- The bucket starting at list[i]: yes when every spell that answered said
-- yes, no when every one said no, nil when none answered or they disagree.
-- Spells lie both ways (an on-next-swing attack says yes anywhere, a spell
-- that only takes party members says no to anyone else), so a split bucket
-- gives no bound at all. Also returns the index after the bucket and whether
-- it was split.
local function Verdict(list, i)
	local head = list[i]
	local sawYes, sawNo = false, false
	local j = i
	while j <= #list and SameBucket(head, list[j]) do
		local result = answers[list[j].id]
		if result == true then
			sawYes = true
		elseif result == false then
			sawNo = true
		end
		j = j + 1
	end
	if sawYes and sawNo then
		return nil, j, true
	end
	if sawYes then
		return true, j, false
	elseif sawNo then
		return false, j, false
	end
	return nil, j, false
end

-- Bounds from interact and the agreed plain buckets, and where each came
-- from. Interact checks are measured (/kk rangecal) and trusted over spells,
-- so an equal bound from both counts as interact.
local function Bounds(list)
	local lo, hi = 0, nil
	local loFromInteract, hiFromInteract = false, false
	for index, yards in pairs(interact) do
		local result = interactIn[index]
		if result == true then
			if not hi or yards < hi then
				hi, hiFromInteract = yards, true
			end
		elseif result == false and yards >= lo then
			lo, loFromInteract = yards, true
		end
	end

	local i = 1
	while i <= #list do
		local probe = list[i]
		local verdict, j = Verdict(list, i)
		if probe.min == 0 and verdict ~= nil then
			if verdict then
				if not hi or probe.max < hi then
					hi, hiFromInteract = probe.max, false
				end
			elseif probe.max > lo then
				lo, loFromInteract = probe.max, false
			end
		end
		i = j
	end
	return lo, hi, loFromInteract, hiFromInteract
end

local function Strike(id)
	answers[id] = nil
	strikes[id] = (strikes[id] or 0) + 1
	if strikes[id] >= STRIKES then
		dirty = true
	end
end

-- Drop every plain spell that cannot be right given the bounds: a yes from a
-- spell shorter than lo, or a no from a spell that reaches hi. Each one gets
-- a strike. Returns whether any was dropped.
local function StrikeLiars(list, lo, hi, checkYes, checkNo)
	local struck = false
	for i = 1, #list do
		local probe = list[i]
		local result = answers[probe.id]
		if probe.min == 0 and result ~= nil then
			if (checkYes and result and probe.max < lo) or (checkNo and not result and hi and probe.max >= hi) then
				Strike(probe.id)
				struck = true
			end
		end
	end
	return struck
end

-- Settle the plain bounds. While they cross, the side resting on spells
-- gives way to the side resting on interact: a measured interact no proves
-- the short yeses wrong, a measured interact yes proves the long noes wrong.
-- With spells on both sides, the shortest yes goes, since an on-next-swing
-- attack is the liar seen in game. Nil when nothing settles it. Each pass
-- drops at least one answer, so this ends within #list passes.
local function Settle(list)
	local lo, hi, loFromInteract, hiFromInteract = Bounds(list)
	while hi and hi <= lo do
		local struck
		if loFromInteract then
			struck = StrikeLiars(list, lo + 0.001, hi, true, false)
		elseif hiFromInteract then
			struck = StrikeLiars(list, lo, hi, false, true)
		else
			-- The shortest yes among the plain spells.
			local shortest
			for i = 1, #list do
				local probe = list[i]
				if probe.min == 0 and answers[probe.id] and (not shortest or probe.max < shortest.max) then
					shortest = probe
				end
			end
			if shortest and shortest.max <= lo then
				for i = 1, #list do
					local probe = list[i]
					if probe.min == 0 and answers[probe.id] and probe.max == shortest.max then
						Strike(probe.id)
					end
				end
				struck = true
			end
		end
		if not struck then
			return nil
		end
		lo, hi, loFromInteract, hiFromInteract = Bounds(list)
	end

	-- Bounds agree. A split bucket gave nothing, but the bounds may now prove
	-- which side of it lied. Those get a strike, and the bucket counts again
	-- if what is left agrees.
	if StrikeLiars(list, lo, hi, true, true) then
		lo, hi = Bounds(list)
		if hi and hi <= lo then
			return nil
		end
	end
	return lo, hi
end

local function HasAnswer()
	if next(answers) then
		return true
	end
	for _, result in pairs(interactIn) do
		if result ~= nil then
			return true
		end
	end
	return false
end

function Kit.GetRange(unit)
	if dirty then
		Scan()
	end
	wipe(answers)
	if not UnitExists(unit) or UnitIsUnit(unit, "player") then
		return nil
	end

	local canAttack = UnitCanAttack("player", unit)
	if not Readable(canAttack) then
		canAttack = false
	end
	local list = NONE
	if canAttack then
		list = harm
	else
		local canAssist = UnitCanAssist("player", unit)
		if Readable(canAssist) and canAssist then
			list = help
		end
	end

	Ask(list, unit)
	AskInteract(unit, canAttack or not InCombatLockdown())

	local lo, hi = Settle(list)
	if lo == nil then
		return nil
	end

	-- Buckets with a minimum range. Yes puts the unit between the two ranges.
	-- No means too close or too far, and the plain bounds decide which.
	local deadZone = false
	local i = 1
	while i <= #list do
		local probe = list[i]
		local verdict, j = Verdict(list, i)
		if probe.min > 0 and verdict ~= nil then
			if verdict then
				if probe.min > lo then
					lo = probe.min
				end
				if not hi or probe.max < hi then
					hi = probe.max
				end
			elseif hi and hi <= probe.max then
				-- Known to be inside its reach, so inside its minimum.
				deadZone = true
				if hi > probe.min then
					hi = probe.min
				end
			elseif lo >= probe.min and probe.max > lo then
				lo = probe.max
			end
		end
		i = j
	end

	if not HasAnswer() or (hi and hi < lo) then
		return nil
	end
	-- Only the melee bucket reaches down to MELEE.
	return lo, hi, (hi ~= nil and hi <= MELEE), deadZone
end

function Kit.Answer(spellID)
	return answers[spellID]
end

function Kit.GetProbes(kind)
	if dirty then
		Scan()
	end
	return kind == "help" and help or harm
end

function Kit.GetInteract()
	if dirty then
		Scan()
	end
	return interact
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

-- A changed spellbook is only read again when the next range is asked for, so
-- the many SPELLS_CHANGED events at login cost nothing.
Kit.frame = Kit.frame or CreateFrame("Frame")
Kit.frame:UnregisterAllEvents()
Kit.frame:RegisterEvent("SPELLS_CHANGED")
Kit.frame:SetScript("OnEvent", function()
	dirty = true
end)
