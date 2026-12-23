--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/RankUpgrade.lua
	Purpose:
		When a new rank of a spell is learned, swaps it into the action slots that
		hold the highest lower rank of it. Slots are only touched out of combat,
		so a rank learned mid-fight waits until combat ends. Slots the game
		upgraded itself are left alone.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("ActionBars")

local C_Spell = C_Spell
local C_SpellBook = C_SpellBook
local ClearCursor = ClearCursor
local GetActionInfo = GetActionInfo
local GetCursorInfo = GetCursorInfo
local InCombatLockdown = InCombatLockdown
local IsSpellKnown = C_SpellBook.IsSpellKnown
local PickupSpell = C_Spell.PickupSpell
local PlaceAction = PlaceAction
local issecretvalue = issecretvalue
local next = next
local tonumber = tonumber

-- Main bar pages, the multibars and the form bonus bars all sit below this.
-- Slots past what the client has report no action.
local LAST_SLOT = 252
local MAX_RETRIES = 3

-- New spell IDs waiting for a safe moment, with the number of retries.
local pending = {}

local function RankOf(spellID)
	local subtext = C_Spell.GetSpellSubtext(spellID)
	-- Empty until the spell data has loaded. The rank is the number in "Rank 3",
	-- which keeps it independent of the client language.
	return subtext and tonumber(subtext:match("%d+")) or nil
end

-- The rank of this spell sitting in the slot, if there is one. The second return
-- is true when it is the same spell but its rank has not loaded yet.
local function SlotRank(slot, newID, name)
	local actionType, id = GetActionInfo(slot)
	if actionType ~= "spell" or (issecretvalue and issecretvalue(id)) or not id then
		return nil
	end
	if id ~= newID and C_Spell.GetSpellName(id) ~= name then
		return nil
	end
	local rank = RankOf(id)
	return rank, rank == nil
end

-- Returns true when the spell was fully handled and can leave the queue. On the
-- last try a slot that still has no readable rank is passed over.
local function UpgradeSlots(newID, isLastTry)
	if not IsSpellKnown(newID) then
		return true
	end

	local name = C_Spell.GetSpellName(newID)
	local newRank = RankOf(newID)
	if not name or not newRank then
		return false
	end

	-- Only the highest lower rank on the bars is replaced. Anything below it was
	-- kept there on purpose, such as a downrank heal. Two ranks learned at once
	-- can come in either order, so nothing is replaced once a higher rank than
	-- this is there.
	local best, onBars = 0, false
	for slot = 1, LAST_SLOT do
		local rank, isUnread = SlotRank(slot, newID, name)
		if isUnread and not isLastTry then
			return false
		end
		if rank then
			if rank > newRank then
				return true
			elseif rank == newRank then
				onBars = true
			elseif rank > best then
				best = rank
			end
		end
	end
	-- With this rank on the bars already, only the one right below it is old.
	if best == 0 or (onBars and best < newRank - 1) then
		return true
	end

	for slot = 1, LAST_SLOT do
		if SlotRank(slot, newID, name) == best then
			PickupSpell(newID)
			if GetCursorInfo() == "spell" then
				-- Placing swaps the old rank onto the cursor, which we drop.
				PlaceAction(slot)
			end
			ClearCursor()
		end
	end
	return true
end

local function QueueRetry()
	K.Coalesce("RankUpgrade.Retry", 1, function()
		Module:ProcessRankUpgrades()
	end)
end

-- Tries are only counted by the timer, which calls without an event. The spell
-- events come in bursts and would use up all tries before the ranks have loaded.
function Module:ProcessRankUpgrades(event)
	if not next(pending) or InCombatLockdown() then
		return
	end
	-- Never clobber something the player is holding.
	if GetCursorInfo() then
		QueueRetry()
		return
	end

	local retry = false
	for spellID, tries in next, pending do
		local isLastTry = not event and tries >= MAX_RETRIES
		if UpgradeSlots(spellID, isLastTry) or isLastTry then
			pending[spellID] = nil
		else
			if not event then
				pending[spellID] = tries + 1
			end
			retry = true
		end
	end
	if retry then
		QueueRetry()
	end
end

function Module:SetupRankUpgrade()
	if C.ActionBar.AutoUpgradeRanks == false then
		return
	end

	self:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE", function(_, _, spellID)
		if spellID then
			pending[spellID] = 0
		end
	end)
	-- Fires at the end of the frame the spell was learned in, once the spell
	-- data and spellbook are settled.
	self:RegisterEvent("SPELLS_CHANGED", "ProcessRankUpgrades")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "ProcessRankUpgrades")
	self:RegisterEvent("SPELL_TEXT_UPDATE", "ProcessRankUpgrades")
end
